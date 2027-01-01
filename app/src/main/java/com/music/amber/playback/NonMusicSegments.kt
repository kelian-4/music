package com.music.amber.playback

import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient
import okhttp3.Request

data class NonMusicRange(val startMs: Long, val endMs: Long)

object NonMusicSegments {
    private val videoIdPattern = Regex("[A-Za-z0-9_-]{11}")

    private val client by lazy {
        OkHttpClient.Builder().callTimeout(10, TimeUnit.SECONDS).build()
    }

    fun isVideoId(id: String): Boolean = videoIdPattern.matches(id)

    fun parse(body: String): List<NonMusicRange> = runCatching {
        Json.parseToJsonElement(body).jsonArray.mapNotNull { entry ->
            val segment = entry.jsonObject["segment"]?.jsonArray ?: return@mapNotNull null
            if (segment.size != 2) return@mapNotNull null
            val start = segment[0].jsonPrimitive.doubleOrNull ?: return@mapNotNull null
            val end = segment[1].jsonPrimitive.doubleOrNull ?: return@mapNotNull null
            if (end > start) NonMusicRange((start * 1000).toLong(), (end * 1000).toLong()) else null
        }
    }.getOrDefault(emptyList())

    fun skipTarget(ranges: List<NonMusicRange>, positionMs: Long, durationMs: Long): Long? {
        if (durationMs <= 0) return null
        val range = ranges.firstOrNull { positionMs >= it.startMs && positionMs < it.endMs - 500 }
            ?: return null
        return range.endMs.coerceAtMost(durationMs)
    }

    suspend fun fetch(videoId: String): List<NonMusicRange>? = withContext(Dispatchers.IO) {
        val url = "https://sponsor.ajay.app/api/skipSegments?videoID=$videoId&category=music_offtopic"
        runCatching {
            client.newCall(Request.Builder().url(url).build()).execute().use { response ->
                when {
                    response.isSuccessful -> parse(response.body.string())
                    response.code == 404 -> emptyList()
                    else -> null
                }
            }
        }.getOrNull()
    }
}
