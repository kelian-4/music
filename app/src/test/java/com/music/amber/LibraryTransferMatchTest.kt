package com.music.amber

import com.music.amber.data.LibraryTransfer
import com.music.amber.data.model.Song
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LibraryTransferMatchTest {
    private val track = LibraryTransfer.CatalogueTrack("1", "Été (feat. Someone)", "Daft Punk", 200.0)

    private fun song(id: String, title: String, artist: String, duration: String?) =
        Song(videoId = id, title = title, artist = artist, thumbnailUrl = null, durationText = duration)

    @Test
    fun matchesAcrossAccentsAndFeaturing() {
        val match = LibraryTransfer.bestMatch(
            track,
            listOf(song("a", "Other", "Daft Punk", "3:20"), song("b", "Ete", "Daft Punk", "3:22")),
        )
        assertEquals("b", match?.videoId)
    }

    @Test
    fun refusesAnotherArtistOrLength() {
        assertNull(
            LibraryTransfer.bestMatch(
                track,
                listOf(song("a", "Ete", "Somebody", "3:20"), song("b", "Ete", "Daft Punk", "6:00")),
            ),
        )
    }
}
