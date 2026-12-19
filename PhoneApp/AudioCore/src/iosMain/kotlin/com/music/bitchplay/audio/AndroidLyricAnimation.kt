package com.music.bitchplay.audio

import com.music.bitchord.data.lyrics.LyricLine
import com.music.bitchord.data.lyrics.LyricWord

class AndroidLyricAnimation(text: String, words: List<LyricWord>) {
    private val line = LyricLine(words.firstOrNull()?.startMs ?: 0, text, words)
    private val growth = com.music.bitchord.data.lyrics.CharGrowth()
    fun sample(positionMs: Long): FloatArray {
        val result = FloatArray(1 + line.text.length * 4)
        result[0] = line.revealedChars(positionMs)
        for (char in line.text.indices) result[1 + char * 4] = 1f
        line.words.forEachIndexed { index, word ->
            val held = line.growingAt(index)?.takeIf { positionMs in it.startMs..it.restsAtMs }
            val lift = line.wordLift(index, positionMs)
            val fall = line.wordFall(index, positionMs)
            val span = line.wordSpans[index]
            for (char in span) {
                if (char !in line.text.indices) continue
                val offset = 1 + char * 4
                if (held == null) {
                    result[offset + 2] = lift
                } else {
                    held.sampleInto(char - span.first, positionMs, growth)
                    result[offset] = growth.scale
                    result[offset + 1] = growth.shift
                    result[offset + 2] = growth.rise * fall
                    result[offset + 3] = growth.bloom
                }
            }
        }
        return result
    }
}
