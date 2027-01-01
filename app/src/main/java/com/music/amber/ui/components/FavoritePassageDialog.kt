package com.music.amber.ui.components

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
import androidx.compose.ui.res.stringResource
import com.music.amber.R
import com.music.amber.data.FavoritePassage
import com.music.amber.data.FavoritePassages

@Composable
fun FavoritePassageDialog(videoId: String, title: String, durationMs: Long, onDismiss: () -> Unit) {
    val saved = remember(videoId) { FavoritePassages.all.value[videoId] }
    val length = durationMs.coerceAtLeast(1_000L).toFloat()
    var range by remember(videoId, durationMs) {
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
        title = { Text(stringResource(R.string.favorite_passage)) },
        text = {
            Column {
                Text(title)
                RangeSlider(value = range, onValueChange = { range = it }, valueRange = 0f..length)
                Text("${stamp(range.start)} – ${stamp(range.endInclusive)}")
            }
        },
        confirmButton = {
            TextButton(
                enabled = range.endInclusive - range.start >= 1_000f,
                onClick = {
                    FavoritePassages.set(videoId, FavoritePassage(range.start.toLong(), range.endInclusive.toLong()))
                    onDismiss()
                },
            ) { Text(stringResource(R.string.save_passage)) }
        },
        dismissButton = {
            TextButton(
                onClick = {
                    if (saved != null) FavoritePassages.remove(videoId)
                    onDismiss()
                },
            ) { Text(stringResource(if (saved != null) R.string.remove_passage else R.string.cancel)) }
        },
    )
}
