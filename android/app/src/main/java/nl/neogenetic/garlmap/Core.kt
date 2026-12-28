package nl.neogenetic.garlmap

import java.net.URLEncoder
import kotlin.math.abs
import kotlin.math.max

/** All details of a song that can be searched with rules. */
data class Song(
    val id: Long,
    val title: String = "",
    val artist: String = "",
    val album: String = "",
    val genre: String = "",
    val composer: String = "",
    /** Release date or year, empty when it's unknown. */
    val date: String = "",
    val track: Int = 0,
    val tracktotal: Int = 0,
    val disc: Int = 0,
    val duration: Double = 0.0,
    /** Location of the file, used by "order=disk". */
    val path: String = "",
    val albumId: Long = 0,
) {
    fun text(field: String): String? = when (field) {
        "title" -> title
        "artist" -> artist
        "album" -> album
        "genre" -> genre
        "composer" -> composer
        "date" -> date
        "path" -> path
        else -> null
    }

    fun number(field: String): Double? = when (field) {
        "track" -> track.toDouble()
        "tracktotal" -> tracktotal.toDouble()
        "disc" -> disc.toDouble()
        "duration" -> duration
        else -> null
    }

    companion object {
        val fields = listOf(
            "title", "artist", "album", "genre", "composer", "date",
            "track", "tracktotal", "disc", "duration", "path",
        )
    }
}

/** The search syntax of Garlmap, such as "artist:queen date:1970-1985 order=shuffle". */
class Rule(input: String) {
    enum class Order { DISK, ALPHA, DATE, SHUFFLE, ALBUMSHUFFLE }

    private class Filter(val name: String, val value: String, val cased: Boolean) {
        val regex = runCatching {
            Regex(value, if (cased) emptySet() else setOf(RegexOption.IGNORE_CASE))
        }.getOrNull()
        val range = Regex("^(\\d+(?:\\.\\d+)?)-(\\d+(?:\\.\\d+)?)$").find(value)?.let {
            it.groupValues[1].toDouble()..it.groupValues[2].toDouble()
        }

        fun matches(text: String) = regex?.containsMatchIn(text) ?: text.contains(value, !cased)
    }

    val text = input.trim()
    var order = Order.DISK
        private set
    private val filters = mutableListOf<Filter>()
    private val words: List<Filter>
    private var limit: Int? = null
    private var ascending = true

    init {
        val found = splitter.findAll(text).toList()
        val general = text.substring(0, found.firstOrNull()?.range?.first ?: text.length)
        words = general.split(Regex("\\s+")).filter { it.isNotEmpty() }
            .map { Filter("", it, general != general.lowercase()) }
        found.forEachIndexed { index, match ->
            val end = found.getOrNull(index + 1)?.range?.first ?: text.length
            val name = match.groupValues[1]
            val value = text.substring(match.range.last + 1, end).trim()
            when (name.lowercase()) {
                "order" -> order = Order.entries.find { it.name.equals(value, true) } ?: Order.DISK
                "limit" -> limit = value.toIntOrNull()?.takeIf { it >= 0 }
                "asc" -> ascending = value.lowercase() !in listOf("0", "false", "no")
                else -> filters += Filter(
                    name.lowercase(), value, name != name.lowercase() || value != value.lowercase())
            }
        }
    }

    private fun includes(song: Song): Boolean {
        for (filter in filters) {
            val text = song.text(filter.name)
            val number = song.number(filter.name)
            if (text != null) {
                if (text.isEmpty()) return false
                if (filter.name == "date" && filter.range != null) {
                    val year = text.take(4).toDoubleOrNull() ?: return false
                    if (year !in filter.range) return false
                } else if (!filter.matches(text)) {
                    return false
                }
            } else if (number != null) {
                if (number == 0.0) return false
                if (filter.range != null) {
                    if (number !in filter.range) return false
                } else {
                    val shown = if (number % 1.0 == 0.0) number.toLong().toString() else number.toString()
                    if (!filter.matches(shown)) return false
                }
            }
        }
        return words.all { word ->
            word.matches(song.title) || word.matches(song.artist) || word.matches(song.album) ||
                word.matches(song.genre) || word.matches(song.composer) || word.matches(song.date)
        }
    }

    /** All songs that match, in the right order and limited in number. */
    fun matches(songs: List<Song>): List<Song> {
        val found = songs.filter(::includes)
        val ordered = when (order) {
            Order.SHUFFLE -> found.shuffled()
            Order.DISK -> found.sortedBy { it.path }.directed()
            Order.ALPHA -> found.sortedBy { it.title.lowercase() }.directed()
            Order.DATE -> found.filter { it.date.isNotEmpty() }.sortedBy { it.date }.directed() +
                found.filter { it.date.isEmpty() }
            Order.ALBUMSHUFFLE -> found.groupBy { it.album }.values.shuffled().flatMap { album ->
                album.sortedWith(compareBy({ it.disc }, { it.track }))
            }
        }
        return limit?.let { ordered.take(it) } ?: ordered
    }

    private fun List<Song>.directed() = if (ascending) this else reversed()

    companion object {
        private val splitter = Regex(
            "(?:^|\\s)(" + (Song.fields + listOf("order", "limit", "asc")).joinToString("|") + ")\\s*[:=]",
            RegexOption.IGNORE_CASE)
    }
}

/** Picks random songs, without repeats and without the same artist shortly after each other. */
object Shuffler {
    fun pick(
        count: Int, songs: List<Song>, used: Set<Long> = emptySet(),
        previous: List<Song> = emptyList(), gap: Int = 8,
    ): List<Song> {
        // The pool is used from the end, as removing there is instant
        val pool = songs.filter { it.id !in used }.shuffled().map { it to key(it.artist) }.toMutableList()
        val recent = ArrayDeque(previous.takeLast(gap).map { key(it.artist) })
        val result = mutableListOf<Song>()
        while (result.size < count && pool.isNotEmpty()) {
            // Relax the distance step by step when there are too few artists
            var index = pool.lastIndex
            for (distance in gap downTo 1) {
                val blocked = recent.takeLast(distance).toSet()
                val free = pool.indexOfLast { it.second !in blocked }
                if (free != -1) {
                    index = free
                    break
                }
            }
            val (song, artist) = pool.removeAt(index)
            result += song
            recent.addLast(artist)
            while (recent.size > gap) recent.removeFirst()
        }
        return result
    }

    /** "Queen & David Bowie" and "Queen feat. X" count as the same artist as "Queen". */
    fun key(artist: String): String {
        var name = artist.lowercase()
        for (separator in listOf(" feat", " ft.", " & ", ", ", " x ", " with ", ";")) {
            val at = name.indexOf(separator)
            if (at > 0) name = name.substring(0, at)
        }
        return name.trim()
    }
}

data class LyricLine(val time: Double?, val text: String)

/** Lyrics search on LRCLIB, a free service without an account. */
object Lyrics {
    class Result(
        val title: String, val artist: String, val duration: Double,
        val instrumental: Boolean = false, val plain: String? = null, val synced: String? = null,
    )

    /** Remove additions like "(Remastered 2011)", "[Live]" or "feat. Someone". */
    fun simplify(text: String): String {
        val result = text.replace(Regex("\\s*[(\\[][^)\\]]*[)\\]]"), "")
            .replace(Regex("\\s+-\\s+[^-]*(remaster|version|edit|mix|live|mono|stereo).*$", RegexOption.IGNORE_CASE), "")
            .replace(Regex("\\s+(feat\\.?|ft\\.?|featuring)\\s.*$", RegexOption.IGNORE_CASE), "").trim()
        return result.ifEmpty { text }
    }

    fun queries(song: Song): List<String> = listOf(
        song.artist to song.title, Shuffler.key(song.artist) to simplify(song.title),
    ).map { (artist, title) ->
        "https://lrclib.net/api/search?track_name=${URLEncoder.encode(title, "UTF-8")}" +
            "&artist_name=${URLEncoder.encode(artist, "UTF-8")}"
    }.distinct()

    /** The best result is the same song with a duration that is closest to it. */
    fun best(results: List<Result>, song: Song): String? {
        val title = simplify(song.title).lowercase()
        val artist = Shuffler.key(song.artist)
        val usable = results.filter {
            val name = simplify(it.title).lowercase()
            name.isNotEmpty() && (name.contains(title) || title.contains(name)) &&
                it.artist.lowercase().contains(artist)
        }.sortedBy { abs(it.duration - song.duration) }
        // Lines only fit the song when it's the same recording
        usable.find { !it.synced.isNullOrEmpty() }
            ?.takeIf { abs(it.duration - song.duration) < 3 }?.let { return it.synced }
        usable.find { !it.plain.isNullOrEmpty() }?.let { return it.plain }
        return if (usable.any { it.instrumental }) "[Instrumentaal]" else null
    }

    /** Split lyrics in lines, with the time if they have it: "[01:23.45] text". */
    fun lines(text: String): List<LyricLine> = text.lines().map { line ->
        Regex("^\\[(\\d+):(\\d+(?:\\.\\d+)?)]\\s*(.*)$").find(line)?.let {
            LyricLine(it.groupValues[1].toDouble() * 60 + it.groupValues[2].toDouble(), it.groupValues[3])
        } ?: LyricLine(null, line)
    }
}

fun clock(seconds: Double): String {
    val total = max(0.0, seconds).toLong()
    return if (total >= 3600) "%d:%02d:%02d".format(total / 3600, total / 60 % 60, total % 60)
    else "%d:%02d".format(total / 60, total % 60)
}
