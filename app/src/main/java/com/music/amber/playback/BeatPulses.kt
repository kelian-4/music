package com.music.amber.playback

data class BeatPulse(val timeSeconds: Double, val strong: Boolean)

object BeatPulses {
    fun next(downbeats: List<Double>, beatInterval: Double, afterSeconds: Double): BeatPulse? {
        if (downbeats.isEmpty() || beatInterval < 0.2) return null
        val following = downbeats.firstOrNull { it > afterSeconds }
        val previous = downbeats.lastOrNull { it <= afterSeconds }
            ?: return BeatPulse(downbeats.first(), true)
        val beats = ((afterSeconds - previous) / beatInterval).toInt() + 1
        val beat = previous + beats * beatInterval
        return if (following != null && following <= beat + beatInterval / 2) {
            BeatPulse(following, true)
        } else {
            BeatPulse(beat, false)
        }
    }
}
