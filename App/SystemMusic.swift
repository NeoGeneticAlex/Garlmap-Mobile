import MediaPlayer
import MusicKit

/// Lets the Music app play, so it goes on when Garlmap is closed.
final class SystemMusic: MusicControl {
    private let player = MPMusicPlayerController.systemMusicPlayer
    private var observers: [NSObjectProtocol] = []
    private var turn = 0
    private var wind: Timer?
    /// Items by id, filled by the library.
    var items: [UInt64: MPMediaItem] = [:] { didSet { known = [:] } }

    init(onChange: @escaping () -> Void) {
        for name in [
            Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
            Notification.Name.MPMusicPlayerControllerPlaybackStateDidChange
        ] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main) { _ in onChange() })
        }
        player.beginGeneratingPlaybackNotifications()
    }

    /// Streamed songs can get another id than they have in the library.
    private var known: [UInt64: UInt64] = [:]
    var nowPlaying: UInt64? {
        guard let item = player.nowPlayingItem else { return nil }
        let id = item.persistentID
        if items[id] != nil { return id }
        if let found = known[id] { return found }
        guard id != 0, !items.isEmpty, let title = item.title else { return id }
        let match = items.first { $0.value.title == title && $0.value.artist == item.artist
            && abs($0.value.playbackDuration - item.playbackDuration) < 3 }
        known[id] = match?.key ?? id
        return known[id]
    }
    var index: Int? {
        let index = player.indexOfNowPlayingItem
        return index == NSNotFound ? nil : index
    }
    var isPlaying: Bool { player.playbackState == .playing }
    var isStopped: Bool { player.playbackState == .stopped }
    var time: Double {
        let time = player.currentPlaybackTime
        return time.isFinite ? max(0, time) : 0
    }

    private func descriptor(_ songs: [UInt64]) -> MPMusicPlayerMediaItemQueueDescriptor {
        MPMusicPlayerMediaItemQueueDescriptor(
            itemCollection: MPMediaItemCollection(items: songs.compactMap { items[$0] }))
    }

    func setQueue(_ songs: [UInt64], time: Double, play: Bool, done: @escaping (Error?) -> Void) {
        guard let first = songs.first.flatMap({ items[$0] }) else {
            done(CocoaError(.fileNoSuchFile))
            return
        }
        turn += 1
        let asked = turn
        let queue = descriptor(songs)
        queue.startItem = first
        if time > 1 { queue.setStartTime(time, for: first) }
        player.shuffleMode = .off
        player.setQueue(with: queue)
        // Garlmap decides on the order, so Music must not shuffle it again
        player.shuffleMode = .off
        player.repeatMode = .none
        player.prepareToPlay { error in
            DispatchQueue.main.async { [weak self] in
                // Another queue was set in the meantime, which reports by itself
                guard let self, asked == self.turn else { return }
                self.keepOrder()
                if error == nil, play { self.player.play() }
                done(error)
            }
        }
    }

    func append(_ songs: [UInt64]) { player.append(descriptor(songs)) }
    func insertNext(_ songs: [UInt64]) { player.prepend(descriptor(songs)) }
    func play() { player.play() }
    func pause() { player.pause() }
    func next() { player.skipToNextItem() }
    func previous() { player.skipToPreviousItem() }
    func restart() { player.skipToBeginning() }
    func seek(to time: Double, way: SeekWay) {
        if wind?.isValid == true { wind?.invalidate(); player.endSeeking() }
        switch way {
        case .set, .queue:
            player.currentPlaybackTime = time
        case .paused:
            let wasPlaying = isPlaying
            player.pause()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [player] in
                player.currentPlaybackTime = time
                guard wasPlaying else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { player.play() }
            }
        case .musicKit:
            SystemMusicPlayer.shared.playbackTime = time
        case .wind:
            // Like holding the button, until the time has been reached
            let forward = time > self.time
            let end = Date().addingTimeInterval(8)
            if forward { player.beginSeekingForward() } else { player.beginSeekingBackward() }
            wind = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
                guard let self else { return timer.invalidate() }
                if forward ? self.time >= time : self.time <= time { timer.invalidate(); player.endSeeking() }
                else if Date() > end { timer.invalidate(); player.endSeeking() }
            }
        }
    }
    func keepOrder() { if player.shuffleMode != .off { player.shuffleMode = .off } }
    var details: String {
        "stand \(player.playbackState.rawValue), shuffle \(player.shuffleMode.rawValue), "
            + "herhaal \(player.repeatMode.rawValue), tijd \(Int(time))"
    }
}
