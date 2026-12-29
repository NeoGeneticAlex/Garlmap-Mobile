import Foundation

/// Ways to get the Music app to another time in the song, the simplest one first.
enum SeekWay: String, CaseIterable {
    case set, paused, musicKit, queue, wind
}

/// What the engine needs from the Music app, so it can be tested without it.
protocol MusicControl: AnyObject {
    var nowPlaying: UInt64? { get }
    /// Index of the current song in the queue that was given.
    var index: Int? { get }
    var isPlaying: Bool { get }
    var isStopped: Bool { get }
    var time: Double { get }
    func setQueue(_ songs: [UInt64], time: Double, play: Bool, done: @escaping (Error?) -> Void)
    func append(_ songs: [UInt64])
    func insertNext(_ songs: [UInt64])
    func play()
    func pause()
    func next()
    func previous()
    func restart()
    func seek(to time: Double, way: SeekWay)
    /// The order comes from Garlmap, so the Music app must not shuffle by itself.
    func keepOrder()
}

struct QueueItem: Codable, Identifiable, Equatable {
    var id = UUID()
    let song: UInt64
    let rule: String
    /// Items that were added together, shown as one block.
    let group: UUID
    let isFallback: Bool
}

/// Decides what plays, like the playlist of Garlmap: rules first, then the fallback rule.
/// The Music app gets a part of the queue, so it plays on while this app is closed.
final class Engine {
    struct State: Codable {
        var queue: [QueueItem] = []
        /// Index in the queue of the first song that was given to the Music app.
        var base = 0
        /// Number of songs that were given to the Music app.
        var sent = 0
        var fallback = "order=shuffle"
        var played: Set<UInt64> = []
        /// Songs that wait because playback stops after the current one.
        var parked: [QueueItem] = []
        /// Songs that were heard, newest first. Optional, as older versions did not save it.
        var heard: [UInt64]?
    }

    /// Large queues are known to time out in the Music app.
    static let window = 200
    private static let refill = 50
    private static let history = 100
    /// Seconds the Music app gets to do what was asked, before the queue is set again.
    private static let patience = 0.9

    private(set) var state: State
    private(set) var position: Int?
    private(set) var isBusy = false
    var spreadArtists = true
    var onChange: () -> Void = {}
    var onError: (String) -> Void = { _ in }
    var later: (Double, @escaping () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
    /// What was asked from the Music app and what it did, to find the cause of problems.
    private(set) var log: [String] = []
    /// Song that must play after skipping, until the Music app has arrived there.
    private var aim: UUID?
    private var turn = 0
    /// Turned off once the Music app has ignored a skip.
    private(set) var trustsSkip = true
    private var lastPosition: Int?
    /// Time that was asked for, until the Music app is there.
    private(set) var seekTarget: Double?
    private(set) var seekWay = SeekWay.set
    private var tries = 0

    private(set) var songs: [Song] = []
    private(set) var byID: [UInt64: Song] = [:]
    private let music: MusicControl

    init(music: MusicControl, state: State = State()) {
        self.music = music
        self.state = state
    }

    func load(_ songs: [Song]) {
        self.songs = songs
        byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        sync()
    }

    var current: Song? { music.nowPlaying.flatMap { byID[$0] } }
    var upcoming: ArraySlice<QueueItem> {
        // Music shortly has no song while it is loading, the list must not go blank then
        guard let at = position ?? (music.nowPlaying == nil ? lastPosition : nil),
              at + 1 < state.queue.count else { return [] }
        return state.queue[(at + 1)...]
    }
    var stopsAfterCurrent: Bool { !state.parked.isEmpty }
    /// Songs before the current one, newest first.
    var heard: [Song] {
        var list = state.heard ?? []
        if let first = list.first, first == music.nowPlaying { list.removeFirst() }
        return list.compactMap { byID[$0] }
    }

    private func note(_ text: String) {
        log.append("\(Date().formatted(date: .omitted, time: .standard)) \(text)")
        if log.count > 60 { log.removeFirst() }
    }

    // MARK: Following the Music app

    func sync() {
        guard !isBusy else { return }
        let before = position
        position = findPosition()
        if position != before {
            note("plek \(before.map(String.init) ?? "-") > \(position.map(String.init) ?? "-"), Muziek \(music.index ?? -1)")
        }
        if let position {
            lastPosition = position
            if state.queue[position].id == aim { aim = nil }
            music.keepOrder()
            let id = state.queue[position].song
            if state.heard?.first != id { state.heard = Array(([id] + (state.heard ?? [])).prefix(100)) }
            let passed = state.queue[state.base...position].map(\.song)
            state.played.formUnion(passed)
            extend()
        }
        onChange()
    }

    private func findPosition() -> Int? {
        guard let id = music.nowPlaying else { return nil }
        let given = state.base..<min(state.base + state.sent, state.queue.count)
        if let index = music.index, index >= 0, given.contains(state.base + index),
           state.queue[state.base + index].song == id {
            return state.base + index
        }
        let start = max(position ?? state.base, given.lowerBound)
        if start < given.upperBound, let ahead = state.queue[start..<given.upperBound].firstIndex(where: { $0.song == id }) {
            return ahead
        }
        return given.isEmpty ? nil : state.queue[given].lastIndex { $0.song == id }
    }

    /// Give the Music app more songs when it comes near the end of what it knows.
    private func extend() {
        guard let position, state.parked.isEmpty, !songs.isEmpty,
              state.base + state.sent - position - 1 < Self.refill else { return }
        let start = state.base + state.sent
        fill(to: start + Self.window / 2)
        let more = state.queue[min(start, state.queue.count)...].prefix(Self.window / 2)
        guard !more.isEmpty else { return }
        music.append(more.map(\.song))
        state.sent += more.count
    }

    // MARK: Choosing songs

    private func fill(to count: Int) {
        let missing = count - state.queue.count
        guard missing > 0 else { return }
        let last = state.queue.last
        let group = last?.isFallback == true && last?.rule == state.fallback ? last?.group ?? UUID() : UUID()
        state.queue += pickFallback(missing).map {
            QueueItem(song: $0.id, rule: state.fallback, group: group, isFallback: true)
        }
    }

    private func pickFallback(_ count: Int) -> [Song] {
        let rule = Rule(state.fallback)
        var candidates = rule.matches(songs)
        if candidates.isEmpty { candidates = songs }
        guard !candidates.isEmpty else { return [] }
        guard rule.order == .shuffle else {
            // Continue after the last song of this rule, and start over at the end
            let last = state.queue.last { $0.isFallback && $0.rule == state.fallback }
            let start = last.flatMap { item in candidates.firstIndex { $0.id == item.song } }.map { $0 + 1 } ?? 0
            return (0..<count).map { candidates[(start + $0) % candidates.count] }
        }
        let waiting = Set(state.queue[min(position.map { $0 } ?? state.base, state.queue.count)...].map(\.song))
        let before = state.queue.suffix(8).compactMap { byID[$0.song] }
        let gap = spreadArtists ? 8 : 0
        var picked = Shuffler.pick(
            count, from: candidates, excluding: state.played.union(waiting), after: before, gap: gap)
        if picked.count < count {
            // Everything has been played, so all songs of this rule may return
            state.played.subtract(candidates.map(\.id))
            picked += Shuffler.pick(
                count - picked.count, from: candidates, excluding: waiting.union(picked.map(\.id)),
                after: before + picked, gap: gap)
        }
        if picked.isEmpty {
            picked = Shuffler.pick(count, from: candidates, after: before, gap: gap)
        }
        return picked
    }

    // MARK: Playing

    private func play(from start: Int, time: Double = 0, play: Bool = true, size: Int = Engine.window) {
        if state.parked.isEmpty { fill(to: start + size) }
        guard start < state.queue.count else { return }
        turn += 1
        aim = nil
        seekTarget = nil
        let drop = max(0, start - Self.history)
        state.queue.removeFirst(drop)
        state.base = start - drop
        state.sent = min(size, state.queue.count - state.base)
        position = state.base
        lastPosition = position
        isBusy = true
        note("wachtrij van \(state.sent) nummers")
        let list = state.queue[state.base..<(state.base + state.sent)].map(\.song)
        music.setQueue(list, time: time, play: play) { [weak self] error in
            guard let self else { return }
            isBusy = false
            if let error {
                note("fout: \(error.localizedDescription)")
                if size > 40 {
                    self.play(from: state.base, time: time, play: play, size: 40)
                } else {
                    onError("Muziek kan dit niet afspelen: \(error.localizedDescription)")
                    onChange()
                }
                return
            }
            sync()
        }
        onChange()
    }

    /// Apply changes in the part of the queue that the Music app already has.
    private func rebuild() {
        guard let position else { return }
        play(from: position, time: music.time, play: music.isPlaying)
    }

    /// Start over with only the fallback rule.
    func newMix() {
        guard !songs.isEmpty else {
            onError("Er zijn geen afspeelbare nummers gevonden.")
            return
        }
        sync()
        state.queue = []
        state.parked = []
        state.base = 0
        state.sent = 0
        position = nil
        lastPosition = nil
        play(from: 0)
    }

    enum Place { case now, next, last }

    /// Add the songs of a rule, returns the number of songs.
    @discardableResult
    func add(rule text: String, at place: Place) -> Int {
        add(Rule(text).matches(songs), rule: text, at: place)
    }

    @discardableResult
    func add(_ found: [Song], rule: String, at place: Place) -> Int {
        guard !found.isEmpty else { return 0 }
        let group = UUID()
        let items = found.map { QueueItem(song: $0.id, rule: rule, group: group, isFallback: false) }
        guard let position else {
            state.queue = items
            state.parked = []
            state.base = 0
            play(from: 0)
            return items.count
        }
        if stopsAfterCurrent {
            if place == .now {
                state.queue += items + state.parked
                state.parked = []
                play(from: position + 1)
            } else {
                let at = place == .next ? 0 : state.parked.firstIndex(where: \.isFallback) ?? state.parked.count
                state.parked.insert(contentsOf: items, at: at)
                onChange()
            }
            return items.count
        }
        var at = position + 1
        if place == .last {
            at = state.queue[at...].firstIndex(where: \.isFallback) ?? state.queue.count
        }
        state.queue.insert(contentsOf: items, at: at)
        if place == .now {
            play(from: at)
        } else if at >= state.base + state.sent {
            extend()
        } else if at == position + 1, items.count <= Self.window / 2 {
            music.insertNext(items.map(\.song))
            state.sent += items.count
        } else {
            rebuild()
        }
        onChange()
        return items.count
    }

    func remove(_ ids: Set<UUID>) {
        guard let position else { return }
        let end = state.base + state.sent
        let affects = state.queue[(position + 1)...].prefix(max(0, end - position - 1)).contains { ids.contains($0.id) }
        let kept = state.queue[(position + 1)...].filter { !ids.contains($0.id) }
        state.queue = Array(state.queue[...position]) + kept
        state.parked.removeAll { ids.contains($0.id) }
        if affects { rebuild() }
        onChange()
    }

    func jump(to id: UUID) {
        guard let index = state.queue.firstIndex(where: { $0.id == id }) else { return }
        play(from: index)
    }

    /// Change what plays when all rules are done, it needs at least two songs.
    @discardableResult
    func setFallback(_ text: String) -> Bool {
        let rule = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Rule(rule).matches(songs).count > 1 else {
            onError("Een terugvalregel moet minstens 2 nummers opleveren.")
            return false
        }
        state.fallback = rule
        state.parked.removeAll(where: \.isFallback)
        if let position {
            let kept = state.queue[(position + 1)...].filter { !$0.isFallback }
            state.queue = Array(state.queue[...position]) + kept
            if state.parked.isEmpty { rebuild() }
        }
        onChange()
        return true
    }

    func toggleStopAfterCurrent() {
        if stopsAfterCurrent {
            let start = state.queue.count
            state.queue += state.parked
            state.parked = []
            if music.isStopped {
                play(from: start)
            } else {
                let more = state.queue[start...].prefix(Self.window)
                music.append(more.map(\.song))
                state.sent += more.count
            }
        } else if let position {
            let waiting = Array(state.queue[(position + 1)...])
            guard !waiting.isEmpty else { return }
            state.parked = waiting
            state.queue.removeSubrange((position + 1)...)
            rebuild()
        }
        onChange()
    }

    func togglePlay() {
        if music.isPlaying {
            music.pause()
        } else if music.isStopped, stopsAfterCurrent {
            toggleStopAfterCurrent()
        } else if music.nowPlaying == nil {
            newMix()
        } else {
            music.play()
        }
    }

    func next() {
        if stopsAfterCurrent {
            let start = state.queue.count
            state.queue += state.parked
            state.parked = []
            play(from: start)
            return
        }
        guard let position else { return music.next() }
        let from = aim.flatMap { id in state.queue.firstIndex { $0.id == id } } ?? position
        let target = from + 1
        let wasPlaying = music.isPlaying
        guard trustsSkip, target < state.base + state.sent else {
            return play(from: target, play: wasPlaying)
        }
        let wanted = state.queue[target].id
        aim = wanted
        turn += 1
        seekTarget = nil
        let asked = turn
        music.next()
        later(Self.patience) { [weak self] in
            guard let self, asked == turn, !isBusy else { return }
            sync()
            guard aim == wanted, let index = state.queue.firstIndex(where: { $0.id == wanted }) else { return }
            note("Muziek ging niet naar het volgende nummer")
            trustsSkip = false
            play(from: index, play: wasPlaying)
        }
    }

    /// The Music app does not always follow, so every way is tried until the time is really there.
    func seek(to time: Double) {
        guard position != nil else { return music.seek(to: time, way: .set) }
        seekTarget = time
        tries = 0
        seek(to: time, way: seekWay, play: music.isPlaying)
    }

    private func seek(to time: Double, way: SeekWay, play wasPlaying: Bool) {
        guard let position else { return endSeek() }
        let item = state.queue[position].id
        tries += 1
        note("tijd \(Int(music.time)) > \(Int(time)) via \(way.rawValue)")
        if way == .queue {
            play(from: position, time: time, play: wasPlaying)
            seekTarget = time
        } else {
            turn += 1
            music.seek(to: time, way: way)
        }
        let asked = turn
        if way == .queue {
            // Setting the time only counts once the new queue is ready
            later(1) { [weak self] in
                guard let self, asked == turn else { return }
                music.seek(to: time, way: .set)
            }
        }
        // The first answer can be the time that was asked for, so look again a bit later
        let first = way == .set ? 1.2 : way == .wind ? 9 : 2.5
        for (wait, isLast) in [(first, false), (first + 1.6, true)] {
            later(wait) { [weak self] in
                guard let self, asked == turn else { return }
                guard !isBusy, let now = self.position, state.queue[now].id == item else { return endSeek() }
                let real = music.time
                if real > time - 3, real < time + wait + 4 {
                    guard isLast else { return }
                    note("tijd klopt: \(Int(real)) via \(way.rawValue)")
                    seekWay = way
                    return endSeek()
                }
                note("tijd bleef \(Int(real)) via \(way.rawValue)")
                turn += 1
                let ways = SeekWay.allCases
                if tries < ways.count, let at = ways.firstIndex(of: way) {
                    seek(to: time, way: ways[(at + 1) % ways.count], play: wasPlaying)
                } else {
                    endSeek()
                    onError("Muziek springt niet naar deze tijd. Kopieer de diagnose bij Instellingen.")
                }
            }
        }
    }

    private func endSeek() {
        seekTarget = nil
        onChange()
    }

    func previous() {
        turn += 1
        aim = nil
        seekTarget = nil
        if music.time > 4 {
            music.restart()
        } else if let position, position == state.base, position > 0, state.parked.isEmpty {
            play(from: position - 1)
        } else {
            music.previous()
        }
    }

    func forgetPlayed() {
        state.played = []
        onChange()
    }
}
