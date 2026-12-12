package com.music.amber.data

object ArtistCredit {
    private val keptWhole = listOf(
        "Tyler, The Creator", "Earth, Wind & Fire", "Crosby, Stills, Nash & Young",
        "Crosby, Stills & Nash", "Emerson, Lake & Palmer",
    )

    fun primary(credit: String): String {
        val trimmed = credit.trim()
        keptWhole.firstOrNull { trimmed.startsWith(it, ignoreCase = true) }?.let {
            return trimmed.take(it.length)
        }
        val comma = trimmed.indexOf(", ")
        return if (comma < 0) trimmed else trimmed.substring(0, comma)
    }

    fun albumArtist(credits: List<String>): String {
        val names = credits.map(::primary).filter { it.isNotBlank() }
        return names.groupingBy { it }.eachCount().maxByOrNull { it.value }?.key.orEmpty()
    }
}
