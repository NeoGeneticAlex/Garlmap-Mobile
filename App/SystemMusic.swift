import MediaPlayer

/// Lets the Music app play, so it goes on when Garlmap is closed.
final class SystemMusic: MusicControl {
    private let player = MPMusicPlayerController.systemMusicPlayer
    private var observers: [NSObjectProtocol] = []
    private var turn = 0
    /// Items by id, filled by the library.
    var items: [UInt64: MPMediaItem] = [:]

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

    var nowPlaying: UInt64? { player.nowPlayingItem?.persistentID }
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
        player.setQueue(with: queue)
        // Garlmap decides on the order, so Music must not shuffle it again
        player.shuffleMode = .off
        player.repeatMode = .none
        player.prepareToPlay { error in
            DispatchQueue.main.async { [weak self] in
                // Another queue was set in the meantime, which reports by itself
                guard let self, asked == self.turn else { return }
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
    func seek(to time: Double) { player.currentPlaybackTime = time }
}
