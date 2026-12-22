package com.music.amber.audio

import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.InnerTubeLogger
import com.metrolist.innertubex.cipher.PlayerConfigRepository
import com.metrolist.innertubex.cipher.RemotePlayerConfigStore
import com.metrolist.innertubex.cipher.YouTubeCipherService
import com.metrolist.innertubex.extraction.AudioQuality
import com.metrolist.innertubex.extraction.ContentHints
import com.metrolist.innertubex.extraction.InnerTubeExtractor
import com.metrolist.innertubex.extraction.StreamResolveException
import com.metrolist.innertubex.extraction.YtConfigParserImpl
import com.metrolist.innertubex.extraction.generateClientPlaybackNonce
import com.metrolist.innertubex.models.YouTubeLocale
import com.music.amber.data.innertube.potoken.BadWebViewException
import com.music.amber.data.innertube.potoken.PoTokenException
import com.music.amber.data.innertube.potoken.PoTokenGenerator
import io.ktor.client.HttpClient
import io.ktor.client.engine.darwin.Darwin
import io.ktor.client.plugins.HttpResponseValidator
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.client.statement.bodyAsText
import io.ktor.http.encodedPath
import io.ktor.serialization.kotlinx.json.json
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import platform.Foundation.NSUserDefaults
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

class ResolvedAudio(
    val url: String,
    val headers: Map<String, String>,
    val bitrate: Int,
    val mimeType: String,
    val profileId: String,
    val rangeChunkSizeBytes: Long,
    val contentLength: Long,
    val itag: Int,
)

class AudioResolution internal constructor(private val job: Job) {
    fun cancel() { job.cancel() }
}

private class ProviderPlayability : AbstractCoroutineContextElement(Key) {
    companion object Key : CoroutineContext.Key<ProviderPlayability>
    val ageCheckRequired = MutableStateFlow(false)

    fun record(body: String) {
        if (!body.contains("desktopLegacyAgeGateReason") && !body.contains("inappropriate for some users")) return
        val response = Json.parseToJsonElement(body) as? JsonObject ?: return
        val playability = response["playabilityStatus"] as? JsonObject ?: return
        val status = (playability["status"] as? JsonPrimitive)?.content ?: return
        val reason = (playability["reason"] as? JsonPrimitive)?.content.orEmpty()
        val gate = (playability["desktopLegacyAgeGateReason"] as? JsonPrimitive)?.content?.toIntOrNull() ?: 0

        if (status == "LOGIN_REQUIRED" &&
            (gate > 0 || reason.equals("This video may be inappropriate for some users.", ignoreCase = true))) {
            ageCheckRequired.value = true
        }
    }
}

class AndroidAudioResolver {
    private val http = HttpClient(Darwin) {
        install(ContentNegotiation) {
            json(Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true })
        }
        install(HttpTimeout) {
            requestTimeoutMillis = 30_000
            connectTimeoutMillis = 15_000
            socketTimeoutMillis = 20_000
        }
        HttpResponseValidator {
            validateResponse { response ->
                val playability = currentCoroutineContext()[ProviderPlayability]
                if (playability != null && !playability.ageCheckRequired.value &&
                    response.call.request.url.encodedPath.endsWith("/youtubei/v1/player") &&
                    response.status.value == 200) {
                    try {

                        playability.record(response.bodyAsText())
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (_: IllegalArgumentException) {   }
                }
            }
        }
        expectSuccess = false
    }
    private val preferences = NSUserDefaults.standardUserDefaults
    private val repository = object : PlayerConfigRepository {
        override val enabled = true
        override val sourceUrl = "https://raw.githubusercontent.com/ZemerTeam/zemer-cipher/master/library/src/main/assets/player_configs.json"
        override val defaultSourceUrl = sourceUrl
        override var cachedJson: String
            get() = preferences.stringForKey("audio_config_json").orEmpty()
            set(value) { preferences.setObject(value, "audio_config_json") }
        override var cachedAtMs: Long
            get() = preferences.integerForKey("audio_config_cached_at")
            set(value) { preferences.setInteger(value, "audio_config_cached_at") }
        override var cachedSourceUrl: String
            get() = preferences.stringForKey("audio_config_source").orEmpty()
            set(value) { preferences.setObject(value, "audio_config_source") }
        override var cachedEtag: String
            get() = preferences.stringForKey("audio_config_etag").orEmpty()
            set(value) { preferences.setObject(value, "audio_config_etag") }
    }
    private val logger = InnerTubeLogger { event ->
        if (preferences.boolForKey("audio_backend_diagnostics")) {
            val fields = event.details.filterKeys { it in setOf(
                "client", "profile", "formatCount", "processedCount", "totalCount", "urlCount",
                "directCount", "elapsedMs", "exceptionType", "status", "signatureTimestamp",
                "visitorDataPresent", "boundedRange",
            ) }
            println("Amber ITX ${event.tag} ${event.message} $fields")
        }
    }
    private val innerTube = InnerTube(http, logger = logger)
    private val config = RemotePlayerConfigStore(http, repository)
    private val cipher = YouTubeCipherService(http, config, logger)
    private var minterFactory: (((NativePoTokenMinter?, String?) -> Unit) -> NativePoTokenCreation)? = null
    private val poTokens = PoTokenGenerator(
        createMinter = {
            suspendCancellableCoroutine { continuation ->
                val factory = minterFactory
                if (factory == null) continuation.resumeWithException(BadWebViewException("Native browser host unavailable"))
                else {
                    val creation = factory { minter, error ->
                        if (!continuation.isActive) minter?.close()
                        else if (minter != null) continuation.resume(minter)
                        else continuation.resumeWithException(PoTokenException(error ?: "Native browser host failed"))
                    }
                    continuation.invokeOnCancellation { creation.cancel() }
                }
            }
        },
        available = { minterFactory != null },
    )
    private val extractor = InnerTubeExtractor(
        configParser = YtConfigParserImpl(http, innerTube, config, logger),
        cipherService = cipher,
        innerTube = innerTube,
        tokenProvider = poTokens.asTokenProvider(),
        logger = logger,
    )
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val mutex = Mutex()
    private var scriptCacheConfigured = false
    private var warming: Job? = null

    fun setPoTokenMinterFactory(factory: (((NativePoTokenMinter?, String?) -> Unit) -> NativePoTokenCreation)?) {
        minterFactory = factory
    }

    fun prewarm(cookie: String?, visitorData: String?, language: String, region: String) {
        warming?.cancel()
        warming = scope.launch {
            delay(2_000)
            try {
                mutex.withLock {
                    configureScriptCache()
                    innerTube.cookie = cookie
                    innerTube.visitorData = visitorData
                    innerTube.locale = YouTubeLocale(gl = region, hl = language)
                }

                extractor.prewarm()
            } catch (cancelled: CancellationException) { throw cancelled }
            catch (_: Exception) {   }
        }
    }

    fun clearSession() {
        warming?.cancel()
        scope.launch { mutex.withLock { poTokens.close() } }
    }

    fun streamRefused() {
        scope.launch { mutex.withLock { cipher.refreshAfterStreamRejection() } }
    }

    private var scriptCacheRead: ((String) -> String?)? = null
    private var scriptCacheWrite: ((String, String?) -> Boolean)? = null

    fun setScriptCacheHost(read: (String) -> String?, write: (String, String?) -> Boolean) {
        scriptCacheRead = read
        scriptCacheWrite = write
    }

    private suspend fun configureScriptCache() {
        if (scriptCacheConfigured) return
        cipher.setPreprocessedPlayerCache(
            read = { key -> scriptCacheRead?.invoke(key) },
            write = { key, value -> scriptCacheWrite?.invoke(key, value); Unit },
        )
        scriptCacheConfigured = true
    }

    fun resolve(
        videoId: String,
        cookie: String?,
        visitorData: String?,
        language: String,
        maxKbps: Int,
        requireM4a: Boolean,
        excludedClients: Set<String>,
        completion: (ResolvedAudio?, String?) -> Unit,
    ): AudioResolution {
        return resolveForLocale(videoId, cookie, visitorData, language, "US", maxKbps,
            requireM4a, false, excludedClients, completion)
    }

    fun resolveForLocale(
        videoId: String,
        cookie: String?,
        visitorData: String?,
        language: String,
        region: String,
        maxKbps: Int,
        requireM4a: Boolean,
        uploaded: Boolean,
        excludedClients: Set<String>,
        completion: (ResolvedAudio?, String?) -> Unit,
    ): AudioResolution {
        val job = scope.launch {
            val playability = ProviderPlayability()
            try {
                val result = mutex.withLock {
                    configureScriptCache()
                    innerTube.cookie = cookie
                    innerTube.visitorData = visitorData
                    innerTube.locale = YouTubeLocale(gl = region, hl = language)
                    suspend fun extract(quality: AudioQuality) = withContext(playability) { extractor.extract(
                        videoId = videoId,
                        hints = ContentHints(isUploaded = true.takeIf { uploaded }).withStreamCapabilities(
                            allowHls = false, allowSabr = false, allowBoundedRange = true,
                        ),
                        excludedClients = excludedClients,
                        audioQuality = quality,
                        clientPlaybackNonce = generateClientPlaybackNonce(),
                    ) }
                    val small = if (requireM4a && maxKbps <= 64) {
                        try {
                            extract(AudioQuality.LOW)?.takeIf {
                                it.sabrBootstrap == null && it.mimeType.orEmpty().contains("mp4")
                            }
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (ignored: Exception) {
                            null
                        }
                    } else null
                    val stream = small ?: extract(
                        when {
                            requireM4a -> AudioQuality.MP4
                            maxKbps <= 64 -> AudioQuality.LOW
                            else -> AudioQuality.AUTO
                        }
                    ) ?: error("No playable stream")
                    check(stream.sabrBootstrap == null)
                    ResolvedAudio(
                        stream.audioUrl, stream.headers, stream.bitrate ?: 0,
                        if (stream.codecs.isNullOrBlank()) stream.mimeType.orEmpty()
                        else "${stream.mimeType.orEmpty()}; codecs=\"${stream.codecs}\"",
                        stream.profileId, stream.rangeChunkSizeBytes, stream.contentLengthBytes ?: 0L, stream.itag,
                    )
                }
                withContext(Dispatchers.Main) { completion(result, null) }
            } catch (cancelled: CancellationException) {
                withContext(kotlinx.coroutines.NonCancellable + Dispatchers.Main) {
                    completion(null, "cancelled")
                }
            } catch (error: StreamResolveException) {
                val reason = if (error.reason == StreamResolveException.Reason.UNAVAILABLE &&
                    playability.ageCheckRequired.value) StreamResolveException.Reason.AGE_RESTRICTED
                else error.reason
                if (preferences.boolForKey("audio_backend_diagnostics")) {
                    val attempts = error.diagnostics?.attempts.orEmpty().joinToString { attempt ->
                        "${attempt.profileId ?: attempt.clientName}:${attempt.outcome}"
                    }
                    println("Amber InnerTubeX $videoId $reason: $attempts")
                }
                withContext(Dispatchers.Main) { completion(null, reason.name) }
            } catch (error: Exception) {

                withContext(Dispatchers.Main) { completion(null, "InnerTubeX could not resolve this track") }
            }
        }
        return AudioResolution(job)
    }
}
