package com.music.amber

import com.music.amber.playback.EdgeSilence
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EdgeSilenceTest {
    @Test
    fun skipsOnlyTheEdges() {
        assertEquals(3_000L, EdgeSilence.skipTarget(3.0, 90.0, 0, 100_000))
        assertNull(EdgeSilence.skipTarget(3.0, 90.0, 50_000, 100_000))
        assertEquals(100_000L, EdgeSilence.skipTarget(3.0, 90.0, 90_000, 100_000))
        assertNull(EdgeSilence.skipTarget(null, 0.0, 0, 100_000))
        assertNull(EdgeSilence.skipTarget(3.0, 6.0, 0, 100_000))
    }
}
