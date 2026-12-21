package com.music.amber.data

import android.content.Context
import android.net.Uri
import com.music.amber.data.model.Song
import com.music.amber.data.spotify.LocalPlaylist
import com.music.amber.data.spotify.LocalPlaylistStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

object LibraryTransfer {
    const val FORMAT = "amber-library"
    const val VERSION = 1
    private const val MAX_BYTES = 32 * 1024 * 1024
    private val SOURCES = setOf("amber", "appleMusic")

    class InvalidFile : Exception()

    class Imported(val name: String, val songs: List<Song>)

    fun suggestedName(): String =
        "amber-library-" + SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date()) + ".json"

    fun encode(playlists: List<LocalPlaylist>): String {
        val root = JSONObject()
        root.put("format", FORMAT)
        root.put("version", VERSION)
        root.put("exportedAt", System.currentTimeMillis() / 1000.0)
        root.put("source", "amber")
        root.put("library", JSONObject().put("songs", JSONArray()).put("collections", JSONArray()))
        val array = JSONArray()
        for (playlist in playlists) {
            val songs = JSONArray()
            for (song in playlist.songs) {
                if (song.videoId.isBlank() || song.videoId.startsWith("local:") || song.videoId.startsWith("src:")) continue
                val item = JSONObject()
                item.put("videoId", song.videoId)
                item.put("title", song.title)
                item.put("artist", song.artist)
                song.thumbnailUrl?.let { item.put("thumbnailURL", it) }
                song.durationText?.let { item.put("durationText", it) }
                song.albumName?.let { item.put("albumName", it) }
                song.albumId?.let { item.put("albumBrowseId", it) }
                song.artistId?.let { item.put("artistBrowseId", it) }
                if (song.isVideo) item.put("videoThumbnail", true)
                songs.put(item)
            }
            array.put(
                JSONObject()
                    .put("id", UUID.nameUUIDFromBytes(playlist.id.toByteArray()).toString().uppercase(Locale.US))
                    .put("name", playlist.title)
                    .put("songs", songs),
            )
        }
        root.put("playlists", array)
        return root.toString(2).replace("\\/", "/")
    }

    fun decode(text: String): List<Imported> {
        if (text.length > MAX_BYTES) throw InvalidFile()
        val root = try {
            JSONObject(text)
        } catch (_: Exception) {
            throw InvalidFile()
        }
        if (root.optString("format") != FORMAT || root.optInt("version", 0) != VERSION) throw InvalidFile()
        if (root.optString("source") !in SOURCES) throw InvalidFile()
        val playlists = root.optJSONArray("playlists") ?: return emptyList()
        if (playlists.length() > 10_000) throw InvalidFile()
        val result = mutableListOf<Imported>()
        for (index in 0 until playlists.length()) {
            val playlist = playlists.optJSONObject(index) ?: throw InvalidFile()
            val name = playlist.optString("name").trim()
            if (name.isEmpty()) throw InvalidFile()
            val songsArray = playlist.optJSONArray("songs") ?: throw InvalidFile()
            val songs = mutableListOf<Song>()
            for (position in 0 until songsArray.length()) {
                val item = songsArray.optJSONObject(position) ?: throw InvalidFile()
                val videoId = item.optString("videoId")
                if (videoId.isBlank() || videoId.startsWith("local:") || videoId.startsWith("src:")) continue
                songs += Song(
                    videoId = videoId,
                    title = item.optString("title"),
                    artist = item.optString("artist"),
                    thumbnailUrl = item.optString("thumbnailURL").ifBlank { null },
                    durationText = item.optString("durationText").ifBlank { null },
                    artistId = item.optString("artistBrowseId").ifBlank { null },
                    albumId = item.optString("albumBrowseId").ifBlank { null },
                    albumName = item.optString("albumName").ifBlank { null },
                    isVideo = item.optBoolean("videoThumbnail", false),
                )
            }
            result += Imported(name, songs)
        }
        return result
    }

    suspend fun exportTo(context: Context, target: Uri): Result<Int> = withContext(Dispatchers.IO) {
        runCatching {
            val playlists = LocalPlaylistStore.playlists.value
            val text = encode(playlists)
            context.contentResolver.openOutputStream(target, "wt")
                ?.use { it.write(text.toByteArray()) }
                ?: error("Couldn't open that file for writing")
            playlists.size
        }
    }

    suspend fun importFrom(context: Context, source: Uri): Result<Int> = withContext(Dispatchers.IO) {
        runCatching {
            val text = context.contentResolver.openInputStream(source)
                ?.use { it.readBytes().toString(Charsets.UTF_8) }
                ?: error("Couldn't open that file for reading")
            LocalPlaylistStore.importPlaylists(decode(text).map { it.name to it.songs })
        }
    }
}
