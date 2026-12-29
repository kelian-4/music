package com.music.amber

import com.music.amber.playback.BeatPulse
import com.music.amber.playback.BeatPulses
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class BeatPulsesTest {
    private val downbeats = listOf(1.0, 3.0)

    @Test
    fun fillsBeatsBetweenDownbeats() {
        assertEquals(BeatPulse(1.0, true), BeatPulses.next(downbeats, 0.5, 0.0))
        assertEquals(BeatPulse(1.5, false), BeatPulses.next(downbeats, 0.5, 1.1))
        assertEquals(BeatPulse(3.0, true), BeatPulses.next(downbeats, 0.5, 2.6))
        assertEquals(BeatPulse(3.5, false), BeatPulses.next(downbeats, 0.5, 3.1))
    }

    @Test
    fun staysSilentWithoutAGrid() {
        assertNull(BeatPulses.next(emptyList(), 0.5, 0.0))
        assertNull(BeatPulses.next(downbeats, 0.0, 0.0))
    }
}
