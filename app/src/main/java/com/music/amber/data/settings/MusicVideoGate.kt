package com.music.amber.data.settings

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

object MusicVideoGate {
    var show by mutableStateOf(false)
    var cellular by mutableStateOf(false)

    fun allows(): Boolean =
        show && (cellular || AppSettings.meteredConnection.value != true)
}
