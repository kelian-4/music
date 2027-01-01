package com.music.amber.data

import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class FavoritePassage(val startMs: Long, val endMs: Long)

object FavoritePassages {
    private lateinit var prefs: SharedPreferences
    private val _all = MutableStateFlow<Map<String, FavoritePassage>>(emptyMap())
    val all: StateFlow<Map<String, FavoritePassage>> = _all.asStateFlow()

    fun init(context: Context) {
        if (this::prefs.isInitialized) return
        prefs = context.applicationContext.getSharedPreferences("amber_favorite_passages", Context.MODE_PRIVATE)
        _all.value = prefs.all.mapNotNull { (id, value) ->
            val parts = (value as? String)?.split(':') ?: return@mapNotNull null
            val start = parts.getOrNull(0)?.toLongOrNull() ?: return@mapNotNull null
            val end = parts.getOrNull(1)?.toLongOrNull() ?: return@mapNotNull null
            id to FavoritePassage(start, end)
        }.toMap()
    }

    fun set(id: String, passage: FavoritePassage) {
        prefs.edit().putString(id, "${passage.startMs}:${passage.endMs}").apply()
        _all.value = _all.value + (id to passage)
    }

    fun remove(id: String) {
        prefs.edit().remove(id).apply()
        _all.value = _all.value - id
    }
}
