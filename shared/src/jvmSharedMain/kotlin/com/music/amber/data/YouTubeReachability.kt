package com.music.amber.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import java.net.HttpURLConnection
import java.net.URL

object YouTubeReachability {
    private const val NEUTRAL = "https://www.apple.com/library/test/success.html"
    private const val YOUTUBE = "https://music.youtube.com/"
    private const val MEMORY_MILLIS = 60_000L
    private const val TIMEOUT_MILLIS = 4_000

    @Volatile
    private var remembered: Pair<Long, Boolean>? = null

    suspend fun isBlocked(): Boolean {
        remembered?.let { (at, blocked) ->
            if (System.currentTimeMillis() - at < MEMORY_MILLIS) return blocked
        }
        val blocked = coroutineScope {
            val neutral = async(Dispatchers.IO) { reaches(NEUTRAL) }
            val youtube = async(Dispatchers.IO) { reaches(YOUTUBE) }
            val reachedNeutral = neutral.await()
            val reachedYouTube = youtube.await()
            reachedNeutral && !reachedYouTube
        }
        remembered = System.currentTimeMillis() to blocked
        return blocked
    }

    private fun reaches(address: String): Boolean = try {
        val connection = URL(address).openConnection() as HttpURLConnection
        connection.requestMethod = "HEAD"
        connection.connectTimeout = TIMEOUT_MILLIS
        connection.readTimeout = TIMEOUT_MILLIS
        connection.instanceFollowRedirects = false
        try {
            connection.responseCode
            true
        } finally {
            connection.disconnect()
        }
    } catch (_: Exception) {
        false
    }
}
