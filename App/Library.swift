import MediaPlayer

/// Where the songs come from: everything, or one of the playlists.
struct Source: Identifiable, Hashable {
    let id: UInt64
    let name: String
    static let library = Source(id: 0, name: "Hele bibliotheek")
}

enum Library {
    static func sources() -> [Source] {
        let lists = (MPMediaQuery.playlists().collections ?? []).compactMap { list -> Source? in
            guard let playlist = list as? MPMediaPlaylist, let name = playlist.name else { return nil }
            return Source(id: playlist.persistentID, name: name)
        }
        return [.library] + lists.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    static func read(_ source: Source) -> ([Song], [UInt64: MPMediaItem]) {
        let query = source.id == 0 ? MPMediaQuery.songs() : MPMediaQuery.playlists()
        if source.id != 0 {
            query.addFilterPredicate(MPMediaPropertyPredicate(
                value: NSNumber(value: source.id), forProperty: MPMediaPlaylistPropertyPersistentID))
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        var items: [UInt64: MPMediaItem] = [:]
        var songs: [Song] = []
        for item in query.items ?? [] where item.mediaType.contains(.music) && item.playbackDuration > 0 {
            guard items[item.persistentID] == nil else { continue }
            items[item.persistentID] = item
            var song = Song(id: item.persistentID)
            song.title = item.title ?? ""
            song.artist = item.artist ?? item.albumArtist ?? ""
            song.album = item.albumTitle ?? ""
            song.genre = item.genre ?? ""
            song.composer = item.composer ?? ""
            song.date = item.releaseDate.map { format.string(from: $0) } ?? ""
            song.track = item.albumTrackNumber
            song.tracktotal = item.albumTrackCount
            song.disc = item.discNumber
            song.disctotal = item.discCount
            song.duration = item.playbackDuration
            song.rating = item.rating
            song.bpm = item.beatsPerMinute
            songs.append(song)
        }
        return (songs, items)
    }
}
