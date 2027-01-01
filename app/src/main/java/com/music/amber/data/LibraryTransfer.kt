package com.music.amber.data

import android.content.Context
import android.net.Uri
import com.music.amber.data.model.SearchFilter
import com.music.amber.data.model.SearchResult
import com.music.amber.data.model.Song
import com.music.amber.data.settings.AppSettings
import com.music.amber.data.spotify.LocalPlaylist
import com.music.amber.data.spotify.LocalPlaylistStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.text.Normalizer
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

    class Imported(val name: String, val songs: List<Song>, val pinned: Boolean = false)

    data class CatalogueTrack(
        val id: String,
        val title: String,
        val artist: String,
        val durationSeconds: Double?,
    )

    class CatalogueList(val name: String, val trackIds: List<String>)

    class Archive(
        val playlists: List<Imported>,
        val librarySongs: List<Song>,
        val favoriteSongs: List<Song>,
        val catalogue: Map<String, CatalogueTrack>,
        val cataloguePlaylists: List<CatalogueList>,
        val catalogueLibrary: List<String>,
        val catalogueFavorites: List<String>,
    )

    class Report(val playlists: Int, val missing: Int)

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

    private fun songFrom(item: JSONObject): Song? {
        val videoId = item.optString("videoId")
        if (videoId.isBlank() || videoId.startsWith("local:") || videoId.startsWith("src:")) return null
        return Song(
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

    private fun JSONArray?.objects(): List<JSONObject> {
        if (this == null) return emptyList()
        if (length() > 100_000) throw InvalidFile()
        return (0 until length()).map { optJSONObject(it) ?: throw InvalidFile() }
    }

    private fun JSONArray?.strings(): List<String> =
        if (this == null) emptyList() else (0 until length()).map { optString(it) }

    fun decode(text: String): Archive {
        if (text.length > MAX_BYTES) throw InvalidFile()
        val root = try {
            JSONObject(text)
        } catch (_: Exception) {
            throw InvalidFile()
        }
        if (root.optString("format") != FORMAT || root.optInt("version", 0) != VERSION) throw InvalidFile()
        if (root.optString("source") !in SOURCES) throw InvalidFile()
        val pins = root.optJSONObject("pins")?.optJSONArray("playlists").strings().map { it.uppercase(Locale.US) }
        val playlists = root.optJSONArray("playlists").objects().map { playlist ->
            val name = playlist.optString("name").trim()
            if (name.isEmpty()) throw InvalidFile()
            val songs = playlist.optJSONArray("songs") ?: throw InvalidFile()
            val id = playlist.optString("id").uppercase(Locale.US)
            Imported(
                name = name,
                songs = songs.objects().mapNotNull(::songFrom),
                pinned = id.isNotEmpty() && pins.any { it.endsWith(id) },
            )
        }
        val library = root.optJSONObject("library")
        val librarySongs = library?.optJSONArray("songs").objects()
            .mapNotNull { record -> record.optJSONObject("song")?.let(::songFrom) }
        val favorites = library?.optJSONObject("favoriteOverrides")
        val tracks = root.optJSONArray("catalogueTracks").objects()
        val catalogue = tracks.map { track ->
            CatalogueTrack(
                id = track.optString("id"),
                title = track.optString("title"),
                artist = track.optString("artist"),
                durationSeconds = track.optDouble("durationSeconds").takeUnless { it.isNaN() },
            )
        }.associateBy { it.id }
        return Archive(
            playlists = playlists,
            librarySongs = librarySongs,
            favoriteSongs = librarySongs.filter { favorites?.optBoolean(it.videoId) == true },
            catalogue = catalogue,
            cataloguePlaylists = root.optJSONArray("cataloguePlaylists").objects().map { playlist ->
                CatalogueList(
                    name = playlist.optString("name").trim().ifEmpty { throw InvalidFile() },
                    trackIds = playlist.optJSONArray("trackIDs").strings(),
                )
            },
            catalogueLibrary = tracks.filter { it.optBoolean("inLibrary", true) }.map { it.optString("id") },
            catalogueFavorites = tracks.filter { it.optBoolean("favorite", false) }.map { it.optString("id") },
        )
    }

    private val MARKS = Regex("\\p{M}+")
    private val EXTRAS = Regex("[(\\[][^)\\]]*\\b(feat|ft|with|official|audio|video|remaster(ed)?)\\b[^)\\]]*[)\\]]")
    private val SEPARATORS = Regex("[^\\p{L}\\p{N}]+")

    private fun normalized(value: String): String =
        Normalizer.normalize(value, Normalizer.Form.NFD)
            .replace(MARKS, "")
            .lowercase(Locale.ROOT)
            .replace(EXTRAS, " ")
            .replace(SEPARATORS, " ")
            .trim()

    private fun seconds(text: String?): Int? {
        val parts = text?.split(':')?.map { it.trim().toIntOrNull() ?: return null } ?: return null
        return parts.fold(0) { total, part -> total * 60 + part }
    }

    fun bestMatch(track: CatalogueTrack, candidates: List<Song>): Song? {
        val title = normalized(track.title)
        val artists = normalized(track.artist).split(' ').filter { it.length > 1 }.toSet()
        if (title.isEmpty()) return null
        return candidates.firstOrNull { song ->
            val length = seconds(song.durationText)
            val wanted = track.durationSeconds
            normalized(song.title) == title &&
                (artists.isEmpty() || normalized(song.artist).split(' ').any { it in artists }) &&
                (length == null || wanted == null || kotlin.math.abs(length - wanted) <= 5.0)
        }
    }

    private suspend fun findSong(track: CatalogueTrack): Result<Song?> =
        YtMusicRepository.search("${track.title} ${track.artist}", SearchFilter.SONGS).map { rows ->
            bestMatch(
                track,
                rows.mapNotNull {
                    when (it) {
                        is SearchResult.TopTrack -> it.song
                        is SearchResult.Track -> it.song
                        is SearchResult.Browse -> null
                    }
                },
            )
        }

    private suspend fun resolve(archive: Archive, libraryName: String, favoritesName: String): Pair<List<Imported>, Int> {
        val wanted = (archive.catalogueLibrary + archive.catalogueFavorites +
            archive.cataloguePlaylists.flatMap { it.trackIds })
            .distinct()
            .mapNotNull(archive.catalogue::get)
        val permits = Semaphore(4)
        val answers = coroutineScope {
            wanted.map { track -> async { track.id to permits.withPermit { findSong(track) } } }.awaitAll()
        }
        if (answers.isNotEmpty() && answers.all { it.second.isFailure }) {
            throw answers.first().second.exceptionOrNull()!!
        }
        val found = answers.mapNotNull { (id, answer) -> answer.getOrNull()?.let { id to it } }.toMap()
        fun songs(ids: List<String>) = ids.mapNotNull(found::get)
        val library = (archive.librarySongs + songs(archive.catalogueLibrary)).distinctBy { it.videoId }
        val favorites = (archive.favoriteSongs + songs(archive.catalogueFavorites)).distinctBy { it.videoId }
        val lists = archive.playlists +
            archive.cataloguePlaylists.map { Imported(it.name, songs(it.trackIds)) } +
            listOf(Imported(libraryName, library), Imported(favoritesName, favorites)).filter { it.songs.isNotEmpty() }
        return lists to (wanted.size - found.size)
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

    suspend fun importFrom(
        context: Context,
        source: Uri,
        libraryName: String,
        favoritesName: String,
    ): Result<Report> = withContext(Dispatchers.IO) {
        runCatching {
            val text = context.contentResolver.openInputStream(source)
                ?.use { it.readBytes().toString(Charsets.UTF_8) }
                ?: error("Couldn't open that file for reading")
            val (lists, missing) = resolve(decode(text), libraryName, favoritesName)
            val count = LocalPlaylistStore.importPlaylists(lists.map { it.name to it.songs })
            val pinned = lists.filter { it.pinned }.map { it.name }.toSet()
            LocalPlaylistStore.playlists.value
                .filter { it.title in pinned && it.browseId !in AppSettings.pinnedPlaylists.value }
                .forEach { AppSettings.togglePinnedPlaylist(it.browseId) }
            Report(count, missing)
        }
    }
}
