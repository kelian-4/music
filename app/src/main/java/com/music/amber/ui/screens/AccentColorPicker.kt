package com.music.amber.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import com.music.amber.data.settings.AppSettings
import com.music.amber.ui.theme.AccentPresets
import com.music.amber.ui.theme.DefaultAccent

@Composable
internal fun AccentColorPicker(selected: Int?) {
    val color = selected?.let { Color(it) } ?: DefaultAccent
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
        Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            AccentPresets.forEach { preset ->
                val chosen = color.toArgb() == preset.toArgb()
                androidx.compose.foundation.layout.Box(
                    Modifier
                        .size(32.dp)
                        .clip(CircleShape)
                        .background(preset)
                        .border(
                            if (chosen) 3.dp else 0.dp,
                            if (chosen) MaterialTheme.colorScheme.onSurface else Color.Transparent,
                            CircleShape,
                        )
                        .clickable {
                            AppSettings.setAccentColor(if (preset == DefaultAccent) null else preset.toArgb())
                        },
                )
            }
        }
        Slider(
            value = color.red,
            onValueChange = { AppSettings.setAccentColor(color.copy(red = it).toArgb()) },
        )
        Slider(
            value = color.green,
            onValueChange = { AppSettings.setAccentColor(color.copy(green = it).toArgb()) },
        )
        Slider(
            value = color.blue,
            onValueChange = { AppSettings.setAccentColor(color.copy(blue = it).toArgb()) },
        )
    }
}
