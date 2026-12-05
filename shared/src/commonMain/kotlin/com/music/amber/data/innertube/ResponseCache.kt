package com.music.amber.data.innertube

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.concurrent.atomics.AtomicLong
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlin.time.TimeSource

internal class StoredResponse(val ageMillis: Long, val text: String)

internal expect fun responseStoreRead(name: String): StoredResponse?

internal expect fun responseStoreWrite(name: String, text: String)

internal expect fun responseStoreClear()

@OptIn(ExperimentalAtomicApi::class)
internal object ResponseCache {
    const val PAGE_FRESH_MILLIS = 10 * 60_000L
    const val FEED_FRESH_MILLIS = 3 * 60_000L
    const val SEARCH_FRESH_MILLIS = 5 * 60_000L
    const val PAGE_STALE_MILLIS = 7 * 24 * 3_600_000L
    const val FEED_STALE_MILLIS = 24 * 3_600_000L
    const val BYPASS_MILLIS = 6_000L
    private const val MAX_TEXT_CHARS = 3_000_000

    private val json = Json { ignoreUnknownKeys = true }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val origin = TimeSource.Monotonic.markNow()
    private val bypassUntil = AtomicLong(0L)

    private fun now(): Long = origin.elapsedNow().inWholeMilliseconds

    fun bypassForNow() {
        bypassUntil.store(now() + BYPASS_MILLIS)
    }

    private fun bypassing(): Boolean = now() < bypassUntil.load()

    fun invalidateAll() {
        scope.launch { responseStoreClear() }
    }

    suspend fun load(
        partition: String,
        kind: String,
        key: String,
        freshMillis: Long,
        staleMillis: Long,
        fetch: suspend () -> JsonObject,
    ): JsonObject {
        val name = fileName(partition, kind, key)
        val stored = withContext(Dispatchers.Default) { responseStoreRead(name) }
        if (stored != null && stored.ageMillis <= freshMillis && !bypassing()) {
            decode(stored.text)?.let { return it }
        }
        val response = try {
            fetch()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            if (failure is Innertube.AuthenticationException || failure is Innertube.NotSignedInException ||
                failure is Innertube.SessionUnavailableException) throw failure
            if (stored != null && stored.ageMillis <= staleMillis) {
                decode(stored.text)?.let { return it }
            }
            throw failure
        }
        persist(name, response)
        return response
    }

    private fun persist(name: String, response: JsonObject) {
        if (response.isEmpty() || response.containsKey("error")) return
        scope.launch {
            val text = response.toString()
            if (text.length <= MAX_TEXT_CHARS) responseStoreWrite(name, text)
        }
    }

    private fun decode(text: String): JsonObject? =
        runCatching { json.parseToJsonElement(text) as? JsonObject }.getOrNull()

    private fun fileName(partition: String, kind: String, key: String): String =
        kind + "-" + digest("$partition|$kind|$key")

    fun digest(text: String): String {
        var hash = 0xcbf29ce484222325uL.toLong()
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor (byte.toLong() and 0xff)) * 0x100000001b3L
        }
        return hash.toULong().toString(16).padStart(16, '0')
    }
}
