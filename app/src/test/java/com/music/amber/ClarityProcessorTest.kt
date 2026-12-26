package com.music.amber

import com.music.amber.playback.audio.AudioBlock
import com.music.amber.playback.audio.ClarityProcessor
import com.music.amber.playback.audio.SoundSettings
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.sin

class ClarityProcessorTest {
    private fun tone(amplitude: Float) = AudioBlock().apply {
        reset(4096)
        for (i in 0 until sampleCount) samples[i] = sin((i / 2) * 0.173).toFloat() * amplitude
    }

    @Test
    fun transparentLeavesEverySampleUntouched() {
        val processor = ClarityProcessor { SoundSettings() }.apply { configure(48_000, 2) }
        val block = tone(0.9f)
        val before = block.samples.copyOf()
        processor.process(block)
        assertArrayEquals(before, block.samples, 0f)
    }

    @Test
    fun enhancedChangesTheSignalAndStaysUnderTheCeiling() {
        val processor = ClarityProcessor { SoundSettings(enhanced = true) }.apply { configure(48_000, 2) }
        val block = tone(3f)
        val before = block.samples.copyOf()
        processor.process(block)
        val ceiling = 10f.pow(-0.5f / 20f) + 1e-6f
        assertTrue(block.samples.take(block.sampleCount).all { it.isFinite() && abs(it) <= ceiling })
        assertTrue((0 until block.sampleCount).any { abs(block.samples[it] - before[it]) > 0.05f })
    }
}
