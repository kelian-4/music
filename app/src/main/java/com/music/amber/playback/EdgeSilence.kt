package com.music.amber.playback

object EdgeSilence {
    fun skipTarget(
        audibleStartSeconds: Double?,
        contentEndSeconds: Double,
        positionMs: Long,
        durationMs: Long,
    ): Long? {
        val start = ((audibleStartSeconds ?: 0.0) * 1000).toLong().coerceAtLeast(0)
        val end = if (contentEndSeconds > 0) {
            (contentEndSeconds * 1000).toLong().coerceAtMost(durationMs)
        } else {
            durationMs
        }
        if (end - start <= 5_000) return null
        return when {
            positionMs < start - 200 -> start
            end < durationMs - 1_000 && positionMs >= end -> durationMs
            else -> null
        }
    }
}
