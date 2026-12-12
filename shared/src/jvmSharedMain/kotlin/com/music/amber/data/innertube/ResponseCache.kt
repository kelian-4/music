package com.music.amber.data.innertube

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import java.io.File

object ResponseCache {
    const val PAGE_FRESH_MILLIS = 10 * 60_000L
    const val PAGE_STALE_MILLIS = 7 * 24 * 3_600_000L
    const val PLAYLIST_STALE_MILLIS = 24 * 3_600_000L
    private const val MAX_ENTRIES = 120
    private const val MAX_TEXT_CHARS = 3_000_000

    @Volatile
    var directory: File? = null

    private val json = Json { ignoreUnknownKeys = true }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun invalidateAll() {
        val root = directory ?: return
        scope.launch {
            runCatching { root.listFiles()?.forEach { it.delete() } }
        }
    }

    internal suspend fun load(
        partition: String,
        kind: String,
        key: String,
        freshMillis: Long,
        staleMillis: Long,
        fetch: suspend () -> JsonObject,
    ): JsonObject {
        val name = kind + "-" + digest("$partition|$kind|$key")
        val stored = withContext(Dispatchers.IO) { read(name) }
        if (stored != null && stored.first <= freshMillis) {
            decode(stored.second)?.let { return it }
        }
        val response = try {
            fetch()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            if (failure is Innertube.NotSignedInException || isAuthRejection(failure)) throw failure
            if (stored != null && stored.first <= staleMillis) {
                decode(stored.second)?.let { return it }
            }
            throw failure
        }
        persist(name, response)
        return response
    }

    private fun isAuthRejection(failure: Exception): Boolean {
        val status = (failure as? io.ktor.client.plugins.ClientRequestException)?.response?.status?.value
        return status == 401 || status == 403
    }

    private fun persist(name: String, response: JsonObject) {
        if (directory == null || response.isEmpty() || response.containsKey("error")) return
        scope.launch {
            val text = response.toString()
            if (text.length <= MAX_TEXT_CHARS) write(name, text)
        }
    }

    private fun read(name: String): Pair<Long, String>? {
        val file = File(directory ?: return null, name)
        if (!file.isFile) return null
        val text = runCatching { file.readText(Charsets.UTF_8) }.getOrNull() ?: return null
        val age = (System.currentTimeMillis() - file.lastModified()).coerceAtLeast(0L)
        return age to text
    }

    private fun write(name: String, text: String) {
        val root = directory ?: return
        runCatching {
            root.mkdirs()
            val temporary = File(root, "$name.tmp")
            temporary.writeText(text, Charsets.UTF_8)
            val target = File(root, name)
            if (!temporary.renameTo(target)) {
                target.delete()
                temporary.renameTo(target)
            }
            prune(root)
        }
    }

    private fun prune(root: File) {
        val files = root.listFiles { file -> file.isFile && !file.name.endsWith(".tmp") } ?: return
        if (files.size <= MAX_ENTRIES) return
        files.sortedBy { it.lastModified() }.take(files.size - MAX_ENTRIES).forEach { it.delete() }
    }

    private fun decode(text: String): JsonObject? =
        runCatching { json.parseToJsonElement(text) as? JsonObject }.getOrNull()

    internal fun digest(text: String): String {
        var hash = -0x340d631b7bdddcdbL
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            hash = (hash xor (byte.toLong() and 0xff)) * 0x100000001b3L
        }
        return java.lang.Long.toHexString(hash).padStart(16, '0')
    }
}
