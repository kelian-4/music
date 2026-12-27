package com.music.amber.playback

import android.content.Context
import android.content.SharedPreferences
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.log10
import kotlin.math.pow

object AlbumLoudness {
    private val albumOf = ConcurrentHashMap<String, String>()
    private val tracks = ConcurrentHashMap<String, ConcurrentHashMap<String, Double>>()
    private val held = ConcurrentHashMap<String, Double>()

    @Volatile
    private var prefs: SharedPreferences? = null

    fun init(context: Context) {
        val stored = context.getSharedPreferences("album_loudness", Context.MODE_PRIVATE)
        for ((album, value) in stored.all) {
            val entries = (value as? String).orEmpty().split('\n').mapNotNull { line ->
                val db = line.substringAfterLast('\t', "").toDoubleOrNull() ?: return@mapNotNull null
                line.substringBeforeLast('\t') to db
            }
            tracks[album] = ConcurrentHashMap(entries.toMap())
        }
        prefs = stored
    }

    fun register(mediaId: String, album: String?) {
        if (mediaId.isNotBlank() && !album.isNullOrBlank()) albumOf[mediaId] = album
    }

    fun release(mediaId: String) {
        held.remove(mediaId)
    }

    fun loudnessFor(mediaId: String, own: Double): Double {
        held[mediaId]?.let { return it }
        val album = albumOf[mediaId] ?: return own
        val known = tracks.getOrPut(album) { ConcurrentHashMap() }
        if (known.put(mediaId, own) != own) {
            prefs?.edit()?.putString(album, known.entries.joinToString("\n") { "${it.key}\t${it.value}" })?.apply()
        }
        return shared(known.values).also { held[mediaId] = it }
    }

    fun shared(loudnessDb: Collection<Double>): Double =
        10.0 * log10(loudnessDb.sumOf { 10.0.pow(it / 10.0) } / loudnessDb.size)
}
