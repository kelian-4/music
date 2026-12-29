package com.music.amber.ui.components

import androidx.compose.foundation.layout.Column
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.music.amber.R
import com.music.amber.data.settings.AppSettings
import kotlin.math.roundToInt

@Composable
fun AudioEffectsDialog(onDismiss: () -> Unit) {
    val speed by AppSettings.playbackSpeed.collectAsStateWithLifecycle()
    val pitch by AppSettings.playbackPitch.collectAsStateWithLifecycle()
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.speed_and_pitch)) },
        text = {
            Column {
                Text(stringResource(R.string.playback_speed) + " " + speed + "\u00d7")
                Slider(
                    value = speed,
                    onValueChange = { AppSettings.setPlaybackSpeed((it * 4).roundToInt() / 4f) },
                    valueRange = 0.5f..2f,
                    steps = 5,
                )
                Text(stringResource(R.string.playback_pitch) + " " + (if (pitch > 0) "+$pitch" else "$pitch"))
                Slider(
                    value = pitch.toFloat(),
                    onValueChange = { AppSettings.setPlaybackPitch(it.roundToInt()) },
                    valueRange = -12f..12f,
                    steps = 23,
                )
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("OK") }
        },
        dismissButton = {
            TextButton(onClick = {
                AppSettings.setPlaybackSpeed(1f)
                AppSettings.setPlaybackPitch(0)
            }) { Text(stringResource(R.string.reset_audio)) }
        },
    )
}
