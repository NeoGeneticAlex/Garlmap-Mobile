#if targetEnvironment(simulator)
import Foundation

/// Plays nothing, but shows the app with invented songs in the simulator, using "-demo".
final class DemoMusic: MusicControl {
    static let songs: [Song] = {
        let artists = ["Noorderlicht", "De Vuurtoren", "Zilverberg", "Radio Achterhoek", "Kaap Hoorn", "Nachttrein"]
        let words = ["Storm", "Haven", "Echo", "Winter", "Motor", "Lantaarn", "Horizon", "Koper", "Getij", "Vonk"]
        return (0..<600).map { i in
            var song = Song(id: UInt64(i + 1))
            song.artist = artists[i / 10 % artists.count]
            song.title = "\(words[i % 10]) \(words[(i / 10 + 3) % 10])"
            song.album = "Album \(i / 10 + 1)"
            song.genre = ["Rock", "Metal", "Pop"][i / 10 % 3]
            song.date = "\(1975 + i / 10 % 50)-01-01"
            song.track = i % 10 + 1
            song.duration = 170 + Double(i * 7 % 120)
            return song
        }
    }()

    private var queue: [UInt64] = []
    private var at = 0
    private let onChange: () -> Void
    private(set) var isPlaying = false
    init(onChange: @escaping () -> Void) { self.onChange = onChange }

    var nowPlaying: UInt64? { queue.indices.contains(at) ? queue[at] : nil }
    var index: Int? { at }
    var isStopped: Bool { queue.isEmpty }
    private var moved = 73.0
    var time: Double { queue.isEmpty ? 0 : moved }
    func setQueue(_ songs: [UInt64], time: Double, play: Bool, done: @escaping (Error?) -> Void) {
        queue = songs
        at = 0
        isPlaying = play
        done(nil)
    }
    func append(_ songs: [UInt64]) { queue += songs }
    func insertNext(_ songs: [UInt64]) { queue.insert(contentsOf: songs, at: at + 1) }
    func play() { isPlaying = true; onChange() }
    func pause() { isPlaying = false; onChange() }
    func next() { at = min(at + 1, queue.count - 1); onChange() }
    func previous() { at = max(at - 1, 0); onChange() }
    func restart() { onChange() }
    func seek(to time: Double, way: SeekWay) { moved = time }
    func keepOrder() {}
}
#endif
