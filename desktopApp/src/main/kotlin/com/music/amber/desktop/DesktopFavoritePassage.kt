package com.music.amber.desktop

import androidx.compose.foundation.layout.Column
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.RangeSlider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.music.amber.data.model.Song

internal data class DesktopPassage(val startMs: Long, val endMs: Long)

internal object DesktopFavoritePassages {
    private val persistence by lazy { DesktopPersistence() }

    fun get(id: String): DesktopPassage? {
        val parts = persistence.string("passage_$id").split(':')
        val start = parts.getOrNull(0)?.toLongOrNull() ?: return null
        val end = parts.getOrNull(1)?.toLongOrNull() ?: return null
        return DesktopPassage(start, end)
    }

    fun set(id: String, passage: DesktopPassage) =
        persistence.saveString("passage_$id", "${passage.startMs}:${passage.endMs}")

    fun remove(id: String) = persistence.saveString("passage_$id", "")
}

@Composable
internal fun DesktopFavoritePassageDialog(song: Song, durationMs: Long, onChanged: () -> Unit, onDismiss: () -> Unit) {
    val saved = remember(song.videoId) { DesktopFavoritePassages.get(song.videoId) }
    val length = durationMs.coerceAtLeast(1_000L).toFloat()
    var range by remember(song.videoId, durationMs) {
        mutableStateOf(
            (saved?.startMs?.toFloat() ?: 0f).coerceIn(0f, length)..(saved?.endMs?.toFloat() ?: length).coerceIn(0f, length),
        )
    }
    fun stamp(value: Float): String {
        val seconds = (value / 1000).toInt()
        return "%d:%02d".format(seconds / 60, seconds % 60)
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(DesktopStrings["favorite_passage", "Favorite passage"]) },
        text = {
            Column {
                Text(song.title)
                RangeSlider(value = range, onValueChange = { range = it }, valueRange = 0f..length)
                Text("${stamp(range.start)} – ${stamp(range.endInclusive)}")
            }
        },
        confirmButton = {
            TextButton(
                enabled = range.endInclusive - range.start >= 1_000f,
                onClick = {
                    DesktopFavoritePassages.set(song.videoId, DesktopPassage(range.start.toLong(), range.endInclusive.toLong()))
                    onChanged()
                    onDismiss()
                },
            ) { Text(DesktopStrings["save_passage", "Save"]) }
        },
        dismissButton = {
            TextButton(
                onClick = {
                    if (saved != null) {
                        DesktopFavoritePassages.remove(song.videoId)
                        onChanged()
                    }
                    onDismiss()
                },
            ) { Text(if (saved != null) DesktopStrings["remove_passage", "Remove"] else DesktopStrings["cancel", "Cancel"]) }
        },
    )
}
