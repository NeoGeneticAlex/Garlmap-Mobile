package nl.neogenetic.garlmap

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.LruCache
import android.util.Size
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Optional

/** Connects the engine, the files on the device and the screens. */
class Model(private val context: Context) {
    sealed interface LyricsState {
        data object None : LyricsState
        data object Searching : LyricsState
        data class Found(val lines: List<LyricLine>) : LyricsState
        data class Missing(val reason: String) : LyricsState
    }

    private val scope: CoroutineScope = MainScope()
    private val settings = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
    private val stateFile = File(context.filesDir, "queue.json")
    private val lyricsFile = File(context.filesDir, "lyrics.json")
    private val lyricsCache by lazy {
        runCatching { JSONObject(lyricsFile.readText()) }.getOrElse { JSONObject() }
    }

    lateinit var engine: Engine
        private set
    val music = FileMusic(context) { engine.byId[it] }

    /** Changes with every update of the engine, so the screens follow it. */
    var version by mutableIntStateOf(0)
        private set
    var isPlaying by mutableStateOf(false)
        private set
    var isLoading by mutableStateOf(false)
        private set
    var message by mutableStateOf<String?>(null)
    var folders by mutableStateOf(listOf<String>())
        private set
    /** Folder that is opened, or empty for all music on the device. */
    var folder by mutableStateOf(settings.getString("folder", "") ?: "")
        private set
    var lyrics by mutableStateOf<LyricsState>(LyricsState.None)
        private set
    var recent by mutableStateOf(
        (settings.getString("recent", "") ?: "").split("\n").filter { it.isNotEmpty() })
        private set
    var onlineLyrics by mutableStateOf(settings.getBoolean("onlineLyrics", true))
        private set
    var spreadArtists by mutableStateOf(settings.getBoolean("spreadArtists", true))
        private set

    private var all = listOf<Song>()
    private var isStarted = false
    private var isRestored = false
    private var pendingLink: Uri? = null
    private var lastSong: Long? = null
    private var lyricsJob: Job? = null
    private var saveJob: Job? = null

    init {
        engine = Engine(music)
        engine.spreadArtists = spreadArtists
        engine.onError = { message = it }
        engine.onChange = ::update
        music.onChange = { engine.sync() }
        music.onError = { message = it }
    }

    // Library

    fun start() {
        if (isStarted) return
        isStarted = true
        reload()
    }

    fun reload() {
        scope.launch {
            isLoading = true
            runCatching { withContext(Dispatchers.IO) { readSongs() } }
                .onSuccess { all = it }
                .onFailure { message = "Muziek lezen is mislukt: ${it.message}" }
            folders = withContext(Dispatchers.Default) {
                // Also list the folders above it, as those can be opened as well
                all.flatMap { song ->
                    val parts = song.path.trim('/').split("/").dropLast(1)
                    parts.indices.map { parts.take(it + 1).joinToString("/") }
                }.toSet().filter { it.count { c -> c == '/' } >= 2 }.sorted()
            }
            if (folder.isNotEmpty() && folder !in folders) folder = ""
            load()
            isLoading = false
            pendingLink?.let {
                pendingLink = null
                open(it)
            }
        }
    }

    fun openFolder(path: String) {
        folder = path
        settings.edit().putString("folder", path).apply()
        load()
    }

    private fun load() {
        engine.load(if (folder.isEmpty()) all else all.filter { it.path.startsWith("/$folder/") })
        if (!isRestored && all.isNotEmpty()) {
            isRestored = true
            restoreState()
        }
    }

    private fun readSongs(): List<Song> {
        val media = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
        val columns = mutableListOf(
            MediaStore.Audio.Media._ID, MediaStore.Audio.Media.TITLE, MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM, MediaStore.Audio.Media.COMPOSER, MediaStore.Audio.Media.YEAR,
            MediaStore.Audio.Media.TRACK, MediaStore.Audio.Media.DURATION, MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.ALBUM_ID,
        )
        if (modern) columns += listOf(MediaStore.Audio.Media.GENRE, MediaStore.Audio.Media.NUM_TRACKS)
        val songs = mutableListOf<Song>()
        context.contentResolver.query(
            media, columns.toTypedArray(), "${MediaStore.Audio.Media.IS_MUSIC} != 0", null, null,
        )?.use { cursor ->
            fun text(name: String) = cursor.getColumnIndex(name).takeIf { it >= 0 }
                ?.let { cursor.getString(it) }?.takeIf { it != MediaStore.UNKNOWN_STRING } ?: ""
            fun number(name: String) = cursor.getColumnIndex(name).takeIf { it >= 0 }
                ?.let { cursor.getLong(it) } ?: 0L
            while (cursor.moveToNext()) {
                val duration = number(MediaStore.Audio.Media.DURATION) / 1000.0
                if (duration <= 0) continue
                // Android stores disc 2 track 5 as 2005
                val track = number(MediaStore.Audio.Media.TRACK).toInt()
                songs += Song(
                    id = number(MediaStore.Audio.Media._ID),
                    title = text(MediaStore.Audio.Media.TITLE),
                    artist = text(MediaStore.Audio.Media.ARTIST),
                    album = text(MediaStore.Audio.Media.ALBUM),
                    genre = text("genre"),
                    composer = text(MediaStore.Audio.Media.COMPOSER),
                    date = number(MediaStore.Audio.Media.YEAR).takeIf { it > 0 }?.toString() ?: "",
                    track = track % 1000,
                    tracktotal = text("num_tracks").substringAfter("/").toIntOrNull() ?: 0,
                    disc = track / 1000,
                    duration = duration,
                    path = text(MediaStore.Audio.Media.DATA),
                    albumId = number(MediaStore.Audio.Media.ALBUM_ID),
                )
            }
        }
        return songs
    }

    // Rules

    fun add(rule: String, place: Engine.Place) {
        if (engine.add(rule, place) == 0) message = "Deze regel levert geen nummers op."
        else remember(rule)
    }

    fun setFallback(rule: String) {
        if (engine.setFallback(rule)) remember(rule)
    }

    private fun remember(rule: String) {
        val text = rule.trim()
        if (text.isEmpty()) return
        recent = (listOf(text) + recent.filter { it != text }).take(12)
        settings.edit().putString("recent", recent.joinToString("\n")).apply()
    }

    fun forget(rule: String) {
        recent = recent.filter { it != rule }
        settings.edit().putString("recent", recent.joinToString("\n")).apply()
    }

    suspend fun search(text: String): List<Song> {
        val songs = engine.songs
        return withContext(Dispatchers.Default) { Rule(text).matches(songs) }
    }

    fun changeOnlineLyrics(value: Boolean) {
        onlineLyrics = value
        settings.edit().putBoolean("onlineLyrics", value).apply()
    }

    fun changeSpreadArtists(value: Boolean) {
        spreadArtists = value
        engine.spreadArtists = value
        settings.edit().putBoolean("spreadArtists", value).apply()
    }

    /** Links for other apps: garlmap://mix and garlmap://rule?q=artist:queen */
    fun open(link: Uri) {
        if (!isStarted || isLoading) {
            pendingLink = link
            return
        }
        when (link.host) {
            "mix" -> engine.newMix()
            "rule" -> link.getQueryParameter("q")?.let { add(it, Engine.Place.NOW) }
        }
    }

    // State

    private fun update() {
        version++
        isPlaying = music.isPlaying
        val song = engine.current?.id
        if (song != lastSong) {
            lastSong = song
            lyricsJob?.cancel()
            lyrics = LyricsState.None
        }
        saveJob?.cancel()
        saveJob = scope.launch {
            delay(500)
            saveState()
        }
    }

    suspend fun saveState() {
        if (!isRestored || engine.position < 0) return
        val (queue, parked, position) = Triple(engine.queue, engine.parked, engine.position)
        val (time, fallback, played) = Triple(music.time, engine.fallback, engine.played)
        val heard = engine.heard
        withContext(Dispatchers.IO) {
            fun items(list: List<QueueItem>) = JSONArray().apply {
                list.forEach { put(JSONArray(listOf(it.song, it.rule, it.group, it.isFallback, it.id))) }
            }
            val json = JSONObject().put("queue", items(queue)).put("parked", items(parked))
                .put("position", position).put("time", time).put("fallback", fallback)
                .put("played", JSONArray(played)).put("heard", JSONArray(heard))
            write(stateFile, json.toString())
        }
    }

    private fun restoreState() {
        runCatching {
            if (!stateFile.exists()) return
            val json = JSONObject(stateFile.readText())
            fun items(name: String) = json.getJSONArray(name).let { list ->
                (0 until list.length()).map { list.getJSONArray(it) }.map {
                    QueueItem(it.getLong(0), it.getString(1), it.getLong(2), it.getBoolean(3), it.getLong(4))
                }
            }
            val played = json.getJSONArray("played")
            val heard = json.optJSONArray("heard") ?: JSONArray()
            engine.restore(
                items("queue"), items("parked"), json.getInt("position"), json.getDouble("time"),
                json.getString("fallback"), (0 until played.length()).map { played.getLong(it) }.toSet(),
                (0 until heard.length()).map { heard.getLong(it) })
        }
    }

    @Synchronized
    private fun write(file: File, text: String) {
        val temp = File(file.path + ".tmp")
        temp.writeText(text)
        temp.renameTo(file)
    }

    // Covers

    private val covers = LruCache<String, Optional<Bitmap>>(80)

    suspend fun cover(song: Song, size: Int): Bitmap? {
        val key = "${song.albumId}/$size"
        covers.get(key)?.let { return it.orElse(null) }
        val image = withContext(Dispatchers.IO) {
            runCatching {
                context.contentResolver.loadThumbnail(FileMusic.songUri(song.id), Size(size, size), null)
            }.getOrNull()
        }
        covers.put(key, Optional.ofNullable(image))
        return image
    }

    // Lyrics

    fun loadLyrics(refresh: Boolean = false) {
        val song = engine.current ?: return
        if (!refresh && lyrics != LyricsState.None) return
        val key = song.path
        if (!refresh && lyricsCache.has(key)) {
            lyrics = LyricsState.Found(Lyrics.lines(lyricsCache.getString(key)))
            return
        }
        if (!onlineLyrics) {
            lyrics = LyricsState.Missing("Online zoeken staat uit bij Instellingen.")
            return
        }
        lyrics = LyricsState.Searching
        lyricsJob?.cancel()
        lyricsJob = scope.launch {
            val found = withContext(Dispatchers.IO) {
                runCatching {
                    Lyrics.queries(song).firstNotNullOfOrNull { Lyrics.best(request(it), song) }
                }
            }
            lyrics = found.fold({ text ->
                if (text == null) {
                    LyricsState.Missing("Geen songtekst gevonden bij LRCLIB.")
                } else {
                    lyricsCache.put(key, text)
                    val json = lyricsCache.toString()
                    launch(Dispatchers.IO) { write(lyricsFile, json) }
                    LyricsState.Found(Lyrics.lines(text))
                }
            }, { LyricsState.Missing("Zoeken is mislukt: ${it.message}") })
        }
    }

    private fun request(url: String): List<Lyrics.Result> {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.setRequestProperty(
            "User-Agent", "Garlmap-Mobile (https://github.com/NeoGeneticAlex/Garlmap-Mobile)")
        connection.connectTimeout = 15000
        connection.readTimeout = 20000
        try {
            val list = JSONArray(connection.inputStream.bufferedReader().readText())
            return (0 until list.length()).map { list.getJSONObject(it) }.map {
                fun text(name: String) = if (it.isNull(name)) null else it.optString(name)
                Lyrics.Result(
                    text("trackName") ?: "", text("artistName") ?: "", it.optDouble("duration", 0.0),
                    it.optBoolean("instrumental"), text("plainLyrics"), text("syncedLyrics"))
            }
        } finally {
            connection.disconnect()
        }
    }
}
