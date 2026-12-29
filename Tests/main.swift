import Foundation

// Runs on the build machine before the app is made, see build.sh test
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print(ok ? "OK  " : "FAIL", name)
    if !ok { failures += 1 }
}

/// Stands in for the Music app.
final class FakeMusic: MusicControl {
    var queue: [UInt64] = []
    var at = 0
    var isPlaying = false
    var isStopped = true
    var time = 0.0
    var failAbove = Int.max
    var sets = 0
    var nowPlaying: UInt64? { queue.indices.contains(at) && !isStopped ? queue[at] : nil }
    var index: Int? { at }
    func setQueue(_ songs: [UInt64], time: Double, play: Bool, done: @escaping (Error?) -> Void) {
        sets += 1
        if songs.count > failAbove { return done(NSError(domain: "test", code: 9)) }
        queue = songs; at = 0; self.time = ways == nil || ways!.contains(.queue) ? time : 0; isPlaying = play; isStopped = false
        done(nil)
    }
    func append(_ songs: [UInt64]) { queue += songs }
    func insertNext(_ songs: [UInt64]) { queue.insert(contentsOf: songs, at: at + 1) }
    func play() { isPlaying = true; isStopped = false }
    func pause() { isPlaying = false }
    func next() { if stuck { return }; at += 1; time = 0; if at >= queue.count { isStopped = true; isPlaying = false; at = 0 } }
    func previous() { at = max(0, at - 1) }
    func restart() { time = 0 }
    var stuck = false
    /// Only these ways to change the time work, nil means all of them.
    var ways: Set<SeekWay>?
    var used: [SeekWay] = []
    func seek(to time: Double, way: SeekWay) {
        used.append(way)
        if ways?.contains(way) != false { self.time = time }
    }
    func keepOrder() {}
}

let songs: [Song] = (0..<16000).map { i in
    var song = Song(id: UInt64(i + 1))
    song.title = "Song \(i)"; song.artist = "Artist \(i / 40)"; song.album = "Album \(i / 10)"
    song.genre = ["Rock", "Pop", "Metal"][i / 40 % 3]; song.date = "\(1960 + i / 40 % 60)-05-01"
    song.track = i % 10 + 1; song.disc = 1; song.duration = 180 + Double(i % 100)
    return song
}
func count(_ rule: String) -> Int { Rule(rule).matches(songs).count }

// Rules
check("empty rule gives everything", count("") == 16000)
check("field with a regex", count("artist:artist.12$") == 40)
check("spaces in a value", count("album=album 5$") == 10)
check("two fields", count("artist:^artist.12$ track:3") == 4)
check("year range", Set(Rule("date:1970-1975").matches(songs).map { $0.date.prefix(4) }).count == 6)
check("number range", count("duration:180-181") == 320)
check("general search in all fields", count("^artist.12$ rock") == count("artist:^artist.12$ genre:rock"))
check("capitals make it exact", count("genre:Rock") > 0 && count("genre:ROCK") == 0)
check("exclude with a regex", count("genre=^(?!.*rock)") == 16000 - count("genre=rock"))
check("limit", count("order=shuffle limit=25") == 25)
check("invalid regex is plain text", count("title:song (") == 0)
check("order on title, reversed", Rule("order=alpha asc=no limit=1").matches(songs).first?.title == "Song 9999")
check("order on disk", Rule("artist:^artist.0$").matches(songs).map(\.track).prefix(3) == [1, 2, 3])
let albums = Rule("artist:^artist.0$ order=albumshuffle").matches(songs)
check("album shuffle keeps albums whole", albums.count == 40 && albums.prefix(10).map(\.track) == Array(1...10))

// Shuffle
let mix = Shuffler.pick(200, from: songs)
check("no repeats", Set(mix.map(\.id)).count == 200)
check("same artist at least 8 songs apart", !mix.indices.contains { i in
    mix[(i + 1)..<min(i + 9, mix.count)].contains { $0.artist == mix[i].artist }
})
check("works with one artist", Shuffler.pick(50, from: Array(songs.prefix(30))).count == 30)
check("groups guest artists", Shuffler.key("Queen & David Bowie") == "queen")
var buckets = [Int](repeating: 0, count: 10)
for _ in 0..<100 { for song in Shuffler.pick(100, from: songs) { buckets[Int(song.id - 1) / 1600] += 1 } }
check("evenly spread \(buckets)", buckets.allSatisfy { (850...1150).contains($0) })

// Queue
var music = FakeMusic()
var engine = Engine(music: music)
var errors: [String] = []
var waiting: [() -> Void] = []
func wait() { let work = waiting; waiting = []; work.forEach { $0() } }
func fresh(_ list: [Song] = songs) {
    music = FakeMusic(); engine = Engine(music: music); errors = []
    engine.later = { _, work in waiting.append(work) }; waiting = []
    engine.onError = { errors.append($0) }; engine.load(list)
}
/// The Music app must always have exactly what the app shows.
func consistent() -> Bool {
    let s = engine.state
    return music.queue == s.queue[s.base..<(s.base + s.sent)].map(\.song)
        && engine.position == s.base + music.at
}
fresh(); engine.newMix()
check("mix plays with 200 songs", music.isPlaying && music.queue.count == 200 && consistent())
var heard = Set<UInt64>(); var steady = true
for _ in 0..<15999 { heard.insert(music.nowPlaying!); engine.next(); engine.sync(); steady = steady && consistent() }
heard.insert(music.nowPlaying!)
check("all 16000 songs play once before any repeat", heard.count == 16000)
check("queue stays the same as in Music", steady && music.sets == 1)
engine.next(); engine.sync()
check("continues when everything has played", music.isPlaying && consistent())

fresh(); engine.newMix(); music.time = 42
check("adds a rule", engine.add(rule: "artist:^artist.7$ limit=5", at: .last) == 5)
check("without interrupting", music.sets == 1 && consistent())
check("rule comes before the fallback", engine.upcoming.prefix(6).map(\.isFallback) == [false, false, false, false, false, true])
engine.add(rule: "artist:^artist.8$ limit=3", at: .last)
check("second rule after the first", engine.upcoming.prefix(9).map { engine.byID[$0.song]!.artist } ==
    Array(repeating: "Artist 7", count: 5) + Array(repeating: "Artist 8", count: 3) + [engine.byID[engine.upcoming[engine.position! + 9].song]!.artist])
check("keeps the time when it has to rebuild", music.time == 42 && consistent())
engine.add(rule: "artist:^artist.9$ limit=1", at: .next)
check("play next", engine.byID[engine.upcoming.first!.song]!.artist == "Artist 9" && consistent())
let group = Set(engine.upcoming.filter { $0.rule.contains("artist.7") }.map(\.id))
engine.remove(group)
check("removes a rule", !engine.upcoming.contains { $0.rule.contains("artist.7") } && consistent())
engine.add(rule: "artist:^artist.20$ limit=2", at: .now); engine.sync()
check("play now", engine.current?.artist == "Artist 20" && consistent())
let target = engine.upcoming[engine.position! + 4]; engine.jump(to: target.id)
check("jump", engine.current?.id == target.song && consistent())

check("sets a fallback", engine.setFallback("genre:metal order=shuffle") && consistent())
check("fallback is used", engine.upcoming.filter(\.isFallback).allSatisfy { engine.byID[$0.song]!.genre == "Metal" })
check("refuses an empty fallback", !engine.setFallback("artist:nobody") && errors.count == 1)
engine.setFallback("artist:^artist.3$")
check("ordered fallback repeats in order", engine.upcoming.filter(\.isFallback).prefix(41).last.map { engine.byID[$0.song]!.track } == 1)

fresh(); engine.newMix(); engine.toggleStopAfterCurrent(); engine.sync()
check("stop after current leaves one song", music.queue.count == 1 && engine.stopsAfterCurrent && consistent())
engine.toggleStopAfterCurrent(); engine.sync()
check("and can be undone", music.queue.count == 200 && !engine.stopsAfterCurrent && consistent())
engine.toggleStopAfterCurrent(); music.next(); engine.sync()
check("stops", !music.isPlaying)
engine.togglePlay(); engine.sync()
check("continues with the rest", music.isPlaying && !engine.stopsAfterCurrent && consistent())

fresh(); engine.add(rule: "artist:^artist.5$", at: .last); engine.sync()
check("a rule starts playing if nothing does", engine.current?.artist == "Artist 5" && consistent())
engine.add(rule: "genre:rock", at: .last); engine.sync()
check("large rule", engine.upcoming.filter { !$0.isFallback }.count == 39 + count("genre:rock") && consistent())
for _ in 0..<300 { engine.next(); engine.sync() }
check("large rule is passed on in parts", consistent() && engine.current?.genre == "Rock")

fresh(); music.failAbove = 100; engine.newMix()
check("retries with a short queue", music.isPlaying && errors.isEmpty && consistent())
fresh(); music.failAbove = 0; engine.newMix()
check("reports when nothing plays", errors.count == 1)
fresh([]); engine.newMix()
check("reports an empty library", errors.count == 1)
fresh(Array(songs.prefix(3))); engine.newMix()
for _ in 0..<20 { engine.next(); engine.sync() }
check("plays on with only 3 songs", music.isPlaying)
fresh(); engine.newMix(); for _ in 0..<5 { engine.next() }; engine.sync()
let saved = try! JSONDecoder().decode(Engine.State.self, from: JSONEncoder().encode(engine.state))
engine = Engine(music: music, state: saved); engine.load(songs)
check("continues after a restart of the app", consistent() && engine.state.played.count == 6)
music.queue = [999_999]; music.at = 0; engine.sync()
check("notices that Music plays something else", engine.position == nil)

// When the Music app ignores what was asked
fresh(); engine.newMix(); var ids = music.queue
engine.next(); engine.sync(); wait()
check("a skip that works sets no new queue", music.nowPlaying == ids[1] && music.sets == 1 && engine.trustsSkip)
music.stuck = true; engine.next(); engine.next(); wait()
check("two ignored skips still arrive", music.nowPlaying == ids[3] && music.isPlaying && consistent())
engine.next()
check("then skips by itself", music.nowPlaying == ids[4] && consistent() && !engine.trustsSkip)
music.isPlaying = false; engine.next()
check("stays paused when skipping", music.nowPlaying == ids[5] && !music.isPlaying)
music.isPlaying = true; music.time = 20; let song20 = music.nowPlaying; music.ways = [.queue]; engine.seek(to: 90)
check("the bar stays where it was put", engine.seekTarget == 90)
for _ in 0..<12 { wait() }
check("ignored seek still arrives", music.time == 90 && music.nowPlaying == song20 && consistent() && engine.seekTarget == nil)
check("remembers what works", engine.seekWay == .queue)
music.ways = [.wind]; engine.seek(to: 120); for _ in 0..<12 { wait() }
check("tries the other ways too", music.time == 120 && engine.seekWay == .wind)
music.ways = []; errors = []; engine.seek(to: 60); for _ in 0..<20 { wait() }
check("gives up with a message", errors.count == 1 && engine.seekTarget == nil && waiting.isEmpty)
music.ways = nil; engine.seek(to: 50); for _ in 0..<4 { wait() }
music.stuck = false; let sets = music.sets; engine.seek(to: 30); engine.seek(to: 31); engine.seek(to: 30); for _ in 0..<4 { wait() }
check("normal seek sets no new queue", music.time == 30 && music.sets == sets)
fresh(); engine.newMix(); ids = music.queue; engine.next(); let other = engine.upcoming[5].id; engine.jump(to: other); let after = music.nowPlaying; wait()
check("a skip does not undo a jump", music.nowPlaying == after)
fresh(); engine.newMix(); ids = music.queue; for _ in 0..<3 { engine.next(); engine.sync() }
check("remembers what was played", engine.heard.map(\.id) == [ids[2], ids[1], ids[0]])
check("first in the list is what comes next", engine.upcoming.first?.song == ids[4])
engine.newMix(); check("also after a new mix", engine.heard.contains { $0.id == ids[3] })
music.isStopped = true; engine.sync()
check("list stays while Music is loading", engine.upcoming.count == 199)
let old = #"{"queue":[],"base":0,"sent":0,"fallback":"order=shuffle","played":[5],"parked":[]}"#
check("reads the state of an older version", (try? JSONDecoder().decode(Engine.State.self, from: Data(old.utf8)))?.played == [5])

// Lyrics
check("simplifies titles", Lyrics.simplify("Lied (Remastered 2011) [Live]") == "Lied"
    && Lyrics.simplify("Lied - 2009 Remaster") == "Lied" && Lyrics.simplify("(Alles)") == "(Alles)")
check("reads times", Lyrics.lines("[01:02.50] a\nb") == [LyricLine(time: 62.5, text: "a"), LyricLine(time: nil, text: "b")])
var song = Song(id: 1); song.title = "Lied (Live)"; song.artist = "X & Y"; song.duration = 100
let json = """
[{"trackName":"Anders","artistName":"X","duration":100,"plainLyrics":"fout"},
 {"trackName":"Lied","artistName":"X","duration":150,"syncedLyrics":"[00:01.00] ver"},
 {"trackName":"lied","artistName":"X","duration":101,"plainLyrics":"goed"}]
"""
let results = try! JSONDecoder().decode([Lyrics.Result].self, from: Data(json.utf8))
check("picks the right lyrics", Lyrics.best(results, for: song) == "goed")
check("lyrics address", Lyrics.queries(song).last?.absoluteString == "https://lrclib.net/api/search?track_name=Lied&artist_name=x")

print(failures == 0 ? "Alles goed" : "\(failures) fouten")
exit(failures == 0 ? 0 : 1)
