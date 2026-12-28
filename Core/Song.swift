import Foundation

/// All details of a song that can be searched with rules.
struct Song: Identifiable, Equatable {
    var id: UInt64
    var title = ""
    var artist = ""
    var album = ""
    var genre = ""
    var composer = ""
    /// Release date as "2006-01-31", or empty when it's unknown.
    var date = ""
    var track = 0
    var tracktotal = 0
    var disc = 0
    var disctotal = 0
    var duration = 0.0
    var rating = 0
    var bpm = 0

    /// Stands in for the file path of the desktop version, used by "order=disk".
    var path: String {
        String(format: "%@/%@/%02d-%03d %@", artist, album, max(disc, 1), track, title)
    }

    func text(_ field: String) -> String? {
        switch field {
        case "title": title
        case "artist": artist
        case "album": album
        case "genre": genre
        case "composer": composer
        case "date": date
        default: nil
        }
    }

    func number(_ field: String) -> Double? {
        switch field {
        case "track": Double(track)
        case "tracktotal": Double(tracktotal)
        case "disc": Double(disc)
        case "disctotal": Double(disctotal)
        case "duration": duration
        case "rating": Double(rating)
        case "bpm": Double(bpm)
        default: nil
        }
    }

    static let fields = [
        "title", "artist", "album", "genre", "composer", "date", "track",
        "tracktotal", "disc", "disctotal", "duration", "rating", "bpm"
    ]
}
