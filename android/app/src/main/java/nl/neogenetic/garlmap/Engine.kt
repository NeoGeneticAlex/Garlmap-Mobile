package nl.neogenetic.garlmap

import kotlin.math.max
import kotlin.math.min

/** What the engine needs from the player, so it can be tested without it. */
interface MusicControl {
    val nowPlaying: Long?
    val index: Int
    val isPlaying: Boolean
    /** If the queue has ended or nothing was loaded yet. */
    val isStopped: Boolean
    val time: Double
    fun setQueue(songs: List<Long>, time: Double, play: Boolean)
    /** Replace everything after the current song, without interrupting it. */
    fun replaceUpcoming(songs: List<Long>)
    fun append(songs: List<Long>)
    fun play()
    fun pause()
    fun next()
    fun previous()
    fun seek(time: Double)
}

data class QueueItem(
    val song: Long,
    val rule: String,
    /** Items that were added together, shown as one block. */
    val group: Long,
    val isFallback: Boolean,
    val id: Long = newId(),
) {
    companion object {
        private var last = System.currentTimeMillis() * 1000
        @Synchronized fun newId(): Long = ++last
    }
}

/**
 * Decides what plays, like the playlist of Garlmap: rules first, then the fallback rule.
 * The player gets the first part of the queue, which is extended while it plays.
 */
class Engine(private val music: MusicControl) {
    enum class Place { NOW, NEXT, LAST }

    companion object {
        const val WINDOW = 200
        private const val REFILL = 50
        private const val HISTORY = 100
        private const val HEARD = 100
    }

    var queue = listOf<QueueItem>()
        private set
    /** Songs that wait because playback stops after the current one. */
    var parked = listOf<QueueItem>()
        private set
    var fallback = "order=shuffle"
        private set
    var played = setOf<Long>()
        private set
    /** Songs that were heard, newest first, with the current one. */
    var heard = listOf<Long>()
        private set
    /** Index in the queue of the current song, or -1 if nothing plays. */
    var position = -1
        private set
    var songs = listOf<Song>()
        private set
    var byId = mapOf<Long, Song>()
        private set
    var spreadArtists = true
    var onChange: () -> Unit = {}
    var onError: (String) -> Unit = {}

    /** Index in the queue of the first song in the player, and how many it has. */
    private var base = 0
    private var sent = 0

    val current: Song? get() = queue.getOrNull(position)?.let { byId[it.song] }
    val upcoming: List<QueueItem> get() = if (position < 0) emptyList() else queue.drop(position + 1)
    /** Songs before the current one, newest first. */
    val history: List<Song> get() {
        val now = current?.id
        return (if (now != null && heard.firstOrNull() == now) heard.drop(1) else heard).mapNotNull { byId[it] }
    }
    val stopsAfterCurrent get() = parked.isNotEmpty()

    /** Songs in the player according to the engine, for the tests. */
    internal val given get() = queue.subList(base, min(base + sent, queue.size)).map { it.song }

    fun load(list: List<Song>) {
        songs = list
        // Songs of the previous folder can still be in the queue
        val kept = queue.map { it.song }.toSet() + heard
        byId = byId.filterKeys { it in kept } + list.associateBy { it.id }
        sync()
    }

    /** Continue where the app was before it was closed, but paused. */
    fun restore(
        queue: List<QueueItem>, parked: List<QueueItem>, position: Int,
        time: Double, fallback: String, played: Set<Long>, heard: List<Long> = emptyList(),
    ) {
        this.heard = heard
        this.fallback = fallback
        this.played = played
        val known = queue.filter { it.song in byId }
        val item = queue.getOrNull(position)
        val start = known.indexOfFirst { it.id == item?.id }
        if (start < 0) return
        this.queue = known
        this.parked = parked.filter { it.song in byId }
        play(start, time, false)
    }

    /** Follow the player, after it went to another song. */
    fun sync() {
        val id = music.nowPlaying
        val at = base + music.index
        position = if (id != null && at < base + sent && queue.getOrNull(at)?.song == id) at else -1
        if (position >= 0) {
            if (heard.firstOrNull() != id) heard = (listOfNotNull(id) + heard).take(HEARD)
            val passed = queue.subList(base, position + 1).map { it.song }
            if (!played.containsAll(passed)) played = played + passed
            extend()
        }
        onChange()
    }

    private fun extend() {
        if (stopsAfterCurrent || songs.isEmpty() || base + sent - position - 1 >= REFILL) return
        val start = base + sent
        fill(start + WINDOW / 2)
        val more = queue.drop(start).take(WINDOW / 2)
        if (more.isEmpty()) return
        music.append(more.map { it.song })
        sent += more.size
    }

    private fun fill(count: Int) {
        val missing = count - queue.size
        if (missing <= 0) return
        val last = queue.lastOrNull()?.takeIf { it.isFallback && it.rule == fallback }
        val group = last?.group ?: QueueItem.newId()
        queue = queue + pickFallback(missing).map { QueueItem(it.id, fallback, group, true) }
    }

    private fun pickFallback(count: Int): List<Song> {
        val rule = Rule(fallback)
        val candidates = rule.matches(songs).ifEmpty { songs }
        if (candidates.isEmpty()) return emptyList()
        if (rule.order != Rule.Order.SHUFFLE) {
            // Continue after the last song of this rule, and start over at the end
            val last = queue.lastOrNull { it.isFallback && it.rule == fallback }
            val start = if (last == null) 0 else candidates.indexOfFirst { it.id == last.song } + 1
            return List(count) { candidates[(start + it) % candidates.size] }
        }
        val waiting = queue.drop(max(position, base)).map { it.song }.toSet()
        val before = queue.takeLast(8).mapNotNull { byId[it.song] }
        val gap = if (spreadArtists) 8 else 0
        var picked = Shuffler.pick(count, candidates, played + waiting, before, gap)
        if (picked.size < count) {
            // Everything has been played, so all songs of this rule may return
            played = played - candidates.map { it.id }.toSet()
            picked = picked + Shuffler.pick(
                count - picked.size, candidates, waiting + picked.map { it.id }, before + picked, gap)
        }
        return picked.ifEmpty { Shuffler.pick(count, candidates, emptySet(), before, gap) }
    }

    private fun play(from: Int, time: Double = 0.0, play: Boolean = true) {
        if (!stopsAfterCurrent) fill(from + WINDOW)
        if (from >= queue.size) return
        val drop = max(0, from - HISTORY)
        queue = queue.drop(drop)
        base = from - drop
        sent = min(WINDOW, queue.size - base)
        position = base
        music.setQueue(given, time, play)
        sync()
    }

    /** Give the player the songs after the current one again, after a change in them. */
    private fun push() {
        if (position < 0) return
        if (!stopsAfterCurrent) fill(position + 1 + WINDOW)
        val next = queue.drop(position + 1).take(WINDOW)
        music.replaceUpcoming(next.map { it.song })
        sent = position + 1 + next.size - base
        onChange()
    }

    /** Start over with only the fallback rule. */
    fun newMix() {
        if (songs.isEmpty()) {
            onError("Er zijn geen afspeelbare nummers gevonden.")
            return
        }
        queue = emptyList()
        parked = emptyList()
        base = 0
        sent = 0
        position = -1
        play(0)
    }

    /** Add the songs of a rule, returns the number of songs. */
    fun add(rule: String, place: Place): Int = add(Rule(rule).matches(songs), rule, place)

    fun add(found: List<Song>, rule: String, place: Place): Int {
        if (found.isEmpty()) return 0
        val group = QueueItem.newId()
        val items = found.map { QueueItem(it.id, rule, group, false) }
        if (position < 0) {
            queue = items
            parked = emptyList()
            base = 0
            sent = 0
            play(0)
            return items.size
        }
        if (stopsAfterCurrent) {
            if (place == Place.NOW) {
                queue = queue + items + parked
                parked = emptyList()
                play(position + 1)
            } else {
                val at = if (place == Place.NEXT) 0
                else parked.indexOfFirst { it.isFallback }.takeIf { it >= 0 } ?: parked.size
                parked = parked.take(at) + items + parked.drop(at)
                onChange()
            }
            return items.size
        }
        var at = position + 1
        if (place == Place.LAST) {
            while (at < queue.size && !queue[at].isFallback) at++
        }
        queue = queue.take(at) + items + queue.drop(at)
        if (place == Place.NOW) play(at) else push()
        return items.size
    }

    fun remove(ids: Set<Long>) {
        if (position < 0) return
        queue = queue.take(position + 1) + queue.drop(position + 1).filter { it.id !in ids }
        if (stopsAfterCurrent) {
            // Keep the stop active, even when nothing is left to continue with
            val left = parked.filter { it.id !in ids }
            if (left.isNotEmpty()) parked = left
            onChange()
        } else {
            push()
        }
    }

    fun jump(id: Long) {
        val index = queue.indexOfFirst { it.id == id }
        if (index >= 0) play(index)
    }

    /** Change what plays when all rules are done, it needs at least two songs. */
    fun setFallback(text: String): Boolean {
        val rule = text.trim()
        if (Rule(rule).matches(songs).size < 2) {
            onError("Een terugvalregel moet minstens 2 nummers opleveren.")
            return false
        }
        fallback = rule
        if (position >= 0 && !stopsAfterCurrent) {
            queue = queue.take(position + 1) + queue.drop(position + 1).filter { !it.isFallback }
            push()
        } else if (stopsAfterCurrent) {
            val rules = parked.filter { !it.isFallback }
            val picked = pickFallback(WINDOW)
            val group = QueueItem.newId()
            parked = rules + picked.map { QueueItem(it.id, rule, group, true) }
        }
        onChange()
        return true
    }

    fun toggleStopAfterCurrent() {
        if (position < 0) return
        if (stopsAfterCurrent) {
            val start = queue.size
            queue = queue + parked
            parked = emptyList()
            if (music.isStopped) play(start) else push()
        } else {
            parked = queue.drop(position + 1)
            queue = queue.take(position + 1)
            push()
        }
    }

    fun togglePlay() {
        when {
            music.isPlaying -> music.pause()
            position < 0 -> newMix()
            music.isStopped && stopsAfterCurrent -> toggleStopAfterCurrent()
            music.isStopped -> play(position)
            else -> music.play()
        }
        onChange()
    }

    fun next() {
        if (stopsAfterCurrent) {
            val start = queue.size
            queue = queue + parked
            parked = emptyList()
            play(start)
        } else {
            music.next()
        }
    }

    fun previous() {
        when {
            music.time > 4 || position <= 0 -> music.seek(0.0)
            position == base && !stopsAfterCurrent -> play(position - 1)
            position == base -> music.seek(0.0)
            else -> music.previous()
        }
    }

    fun forgetPlayed() {
        played = emptySet()
        onChange()
    }
}
