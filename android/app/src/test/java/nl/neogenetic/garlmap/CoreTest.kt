package nl.neogenetic.garlmap

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FakeMusic : MusicControl {
    var queue = listOf<Long>()
    var sets = 0
    override var index = 0
    override var isPlaying = false
    override var isStopped = true
    override var time = 0.0
    override val nowPlaying get() = queue.getOrNull(index)
    override fun setQueue(songs: List<Long>, time: Double, play: Boolean) {
        sets++; queue = songs; index = 0; this.time = time; isPlaying = play; isStopped = false
    }
    override fun replaceUpcoming(songs: List<Long>) { queue = queue.take(index + 1) + songs }
    override fun append(songs: List<Long>) { queue = queue + songs }
    override fun play() { isPlaying = true }
    override fun pause() { isPlaying = false }
    override fun next() {
        time = 0.0
        if (index + 1 < queue.size) index++ else { isPlaying = false; isStopped = true }
    }
    override fun previous() { if (index > 0) index-- }
    override fun seek(time: Double) { this.time = time }
}

class CoreTest {
    private val songs = (0 until 16000).map {
        Song(
            id = it + 1L, title = "Song $it", artist = "Artist ${it / 40}", album = "Album ${it / 10}",
            genre = listOf("Rock", "Pop", "Metal")[it / 40 % 3], date = "${1960 + it / 40 % 60}",
            track = it % 10 + 1, disc = 1, duration = 180.0 + it % 100, path = "/music/%05d.mp3".format(it),
        )
    }
    private var music = FakeMusic()
    private var engine = Engine(music)
    private val errors = mutableListOf<String>()

    private fun fresh(list: List<Song> = songs) {
        music = FakeMusic(); engine = Engine(music); errors.clear()
        engine.onError = { errors += it }
        engine.load(list)
    }
    private fun count(rule: String) = Rule(rule).matches(songs).size
    private fun artists() = engine.upcoming.map { engine.byId[it.song]!!.artist }
    /** The player must always have exactly what the app shows. */
    private fun consistent() {
        assertEquals(engine.given, music.queue)
        assertEquals(music.nowPlaying, engine.queue[engine.position].song)
    }

    @Test fun rules() {
        assertEquals(16000, count(""))
        assertEquals(40, count("artist:artist.12$"))
        assertEquals(10, count("album=album 5$"))
        assertEquals(4, count("artist:^artist.12$ track:3"))
        assertEquals(6, Rule("date:1970-1975").matches(songs).map { it.date }.toSet().size)
        assertEquals(320, count("duration:180-181"))
        assertEquals(count("artist:^artist.12$ genre:rock"), count("^artist.12$ rock"))
        assertTrue(count("genre:Rock") > 0)
        assertEquals(0, count("genre:ROCK"))
        assertEquals(16000 - count("genre=rock"), count("genre=^(?!.*rock)"))
        assertEquals(25, count("order=shuffle limit=25"))
        assertEquals(0, count("title:song ("))
        assertEquals("Song 9999", Rule("order=alpha asc=no limit=1").matches(songs).first().title)
        val albums = Rule("artist:^artist.0$ order=albumshuffle").matches(songs)
        assertEquals((1..10).toList(), albums.take(10).map { it.track })
    }

    @Test fun shuffle() {
        val mix = Shuffler.pick(200, songs)
        assertEquals(200, mix.map { it.id }.toSet().size)
        for (i in mix.indices) {
            assertFalse(mix.drop(i + 1).take(8).any { it.artist == mix[i].artist })
        }
        assertEquals(30, Shuffler.pick(50, songs.take(30)).size)
        assertEquals("queen", Shuffler.key("Queen & David Bowie"))
        val buckets = IntArray(10)
        repeat(100) { Shuffler.pick(100, songs).forEach { buckets[((it.id - 1) / 1600).toInt()]++ } }
        assertTrue(buckets.joinToString(), buckets.all { it in 850..1150 })
    }

    @Test fun playsEverythingOnce() {
        fresh(); engine.newMix()
        val heard = mutableSetOf<Long>()
        repeat(15999) {
            heard += music.nowPlaying!!
            engine.next(); engine.sync()
            if (it % 500 == 0) consistent()
        }
        heard += music.nowPlaying!!
        assertEquals(16000, heard.size)
        assertEquals(1, music.sets)
        engine.next(); engine.sync(); consistent()
        assertTrue(music.isPlaying)
    }

    @Test fun queue() {
        fresh(); engine.newMix(); music.time = 42.0
        assertEquals(5, engine.add("artist:^artist.7$ limit=5", Engine.Place.LAST))
        engine.add("artist:^artist.8$ limit=3", Engine.Place.LAST)
        engine.add("artist:^artist.9$ limit=1", Engine.Place.NEXT)
        assertEquals(listOf("Artist 9") + List(5) { "Artist 7" } + List(3) { "Artist 8" }, artists().take(9))
        assertTrue(engine.upcoming[9].isFallback)
        assertEquals(1, music.sets)
        assertEquals(42.0, music.time, 0.0)
        consistent()
        engine.remove(engine.upcoming.filter { "artist.7" in it.rule }.map { it.id }.toSet()); consistent()
        assertFalse("Artist 7" in artists().take(4))
        engine.add("artist:^artist.20$ limit=2", Engine.Place.NOW); consistent()
        assertEquals("Artist 20", engine.current?.artist)
        val target = engine.upcoming[4]
        engine.jump(target.id); consistent()
        assertEquals(target.song, engine.current?.id)
    }

    @Test fun fallback() {
        fresh(); engine.newMix()
        assertTrue(engine.setFallback("genre:metal order=shuffle")); consistent()
        assertTrue(engine.upcoming.all { engine.byId[it.song]!!.genre == "Metal" })
        assertFalse(engine.setFallback("artist:nobody"))
        assertEquals(1, errors.size)
        engine.setFallback("artist:^artist.3$"); consistent()
        assertEquals(1, engine.byId[engine.upcoming[40].song]!!.track)
    }

    @Test fun stopAfterCurrent() {
        fresh(); engine.newMix(); engine.toggleStopAfterCurrent(); consistent()
        assertEquals(1, music.queue.size)
        engine.toggleStopAfterCurrent(); consistent()
        assertEquals(1 + Engine.WINDOW, music.queue.size)
        engine.toggleStopAfterCurrent(); music.next(); engine.sync()
        assertFalse(music.isPlaying)
        engine.togglePlay(); consistent()
        assertTrue(music.isPlaying)
        assertFalse(engine.stopsAfterCurrent)
        engine.toggleStopAfterCurrent(); engine.setFallback("genre:pop order=shuffle"); engine.next(); consistent()
        assertEquals("Pop", engine.current?.genre)
    }

    @Test fun largeAndSmall() {
        fresh(); engine.add("genre:rock", Engine.Place.LAST); consistent()
        repeat(500) { engine.next(); engine.sync() }
        consistent()
        assertEquals("Rock", engine.current?.genre)
        repeat(120) { engine.previous() ; engine.sync() }
        consistent()
        fresh(songs.take(3)); engine.newMix()
        repeat(30) { engine.next(); engine.sync() }
        assertTrue(music.isPlaying)
        fresh(emptyList()); engine.newMix()
        assertEquals(1, errors.size)
    }

    @Test fun restore() {
        fresh(); engine.newMix(); repeat(5) { engine.next(); engine.sync() }
        val old = engine
        music = FakeMusic(); engine = Engine(music); engine.load(songs)
        engine.restore(old.queue, old.parked, old.position, 33.0, old.fallback, old.played)
        consistent()
        assertEquals(old.current?.id, engine.current?.id)
        assertEquals(33.0, music.time, 0.0)
        assertFalse(music.isPlaying)
        assertEquals(6, engine.played.size)
    }

    @Test fun history() {
        fresh(); engine.newMix(); val ids = music.queue
        assertTrue(engine.history.isEmpty())
        repeat(3) { engine.next(); engine.sync(); engine.sync() }
        assertEquals(listOf(ids[2], ids[1], ids[0]), engine.history.map { it.id })
        assertEquals(ids[4], engine.upcoming.first().song)
        engine.newMix()
        assertEquals(ids[3], engine.history.first().id)
        val again = engine.history.last()
        engine.add(listOf(again), "title:x", Engine.Place.NOW); consistent()
        assertEquals(again.id, engine.current?.id)
        val old = engine
        music = FakeMusic(); engine = Engine(music); engine.load(songs)
        engine.restore(old.queue, old.parked, old.position, 0.0, old.fallback, old.played, old.heard)
        assertEquals(old.history, engine.history)
        repeat(300) { engine.next(); engine.sync() }
        assertEquals(99, engine.history.size)
    }

    @Test fun lyrics() {
        assertEquals("Lied", Lyrics.simplify("Lied (Remastered 2011) [Live]"))
        assertEquals("Lied", Lyrics.simplify("Lied - 2009 Remaster"))
        assertEquals(listOf(LyricLine(62.5, "a"), LyricLine(null, "b")), Lyrics.lines("[01:02.50] a\nb"))
        val song = Song(1, title = "Lied (Live)", artist = "X & Y", duration = 100.0)
        assertEquals("goed", Lyrics.best(listOf(
            Lyrics.Result("Anders", "X", 100.0, plain = "fout"),
            Lyrics.Result("Lied", "X", 150.0, synced = "[00:01.00] ver"),
            Lyrics.Result("lied", "X", 101.0, plain = "goed"),
        ), song))
        assertNotNull(Lyrics.queries(song).find { it.endsWith("track_name=Lied&artist_name=x") })
    }
}
