package com.music.amber

import com.music.amber.playback.NonMusicRange
import com.music.amber.playback.NonMusicSegments
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NonMusicSegmentsTest {
    @Test
    fun parsesSegmentsAndDropsInvalidOnes() {
        val body = """[{"segment":[0.0,12.5]},{"segment":[30,20]},{"segment":[1]}]"""
        assertEquals(listOf(NonMusicRange(0, 12_500)), NonMusicSegments.parse(body))
        assertEquals(emptyList<NonMusicRange>(), NonMusicSegments.parse("Not Found"))
    }

    @Test
    fun skipsOnlyInsideARange() {
        val ranges = listOf(NonMusicRange(10_000, 20_000))
        assertNull(NonMusicSegments.skipTarget(ranges, 9_000, 100_000))
        assertEquals(20_000L, NonMusicSegments.skipTarget(ranges, 10_000, 100_000))
        assertNull(NonMusicSegments.skipTarget(ranges, 19_800, 100_000))
        assertEquals(15_000L, NonMusicSegments.skipTarget(ranges, 12_000, 15_000))
        assertNull(NonMusicSegments.skipTarget(ranges, 12_000, 0))
    }

    @Test
    fun recognisesVideoIds() {
        assertTrue(NonMusicSegments.isVideoId("dQw4w9WgXcQ"))
        assertFalse(NonMusicSegments.isVideoId("content://media/1"))
    }
}
