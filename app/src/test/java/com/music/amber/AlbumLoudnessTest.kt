package com.music.amber

import com.music.amber.playback.AlbumLoudness
import org.junit.Assert.assertEquals
import org.junit.Test

class AlbumLoudnessTest {
    @Test
    fun albumFigureIsThePowerAverageOfItsTracks() {
        assertEquals(-2.0, AlbumLoudness.shared(listOf(-2.0, -2.0)), 1e-9)
        assertEquals(-2.596, AlbumLoudness.shared(listOf(0.0, -10.0)), 1e-3)
    }

    @Test
    fun aTrackKeepsTheFigureItStartedWith() {
        AlbumLoudness.register("first", "Record")
        AlbumLoudness.register("second", "Record")
        assertEquals(0.0, AlbumLoudness.loudnessFor("first", 0.0), 1e-9)
        assertEquals(-2.596, AlbumLoudness.loudnessFor("second", -10.0), 1e-3)
        assertEquals(0.0, AlbumLoudness.loudnessFor("first", 0.0), 1e-9)
    }
}
