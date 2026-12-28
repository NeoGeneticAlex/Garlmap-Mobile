import Foundation

struct LyricLine: Equatable {
    let time: Double?
    let text: String
}

/// Lyrics search on LRCLIB, a free service without an account.
enum Lyrics {
    struct Result: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    /// Remove additions like "(Remastered 2011)", "[Live]" or "feat. Someone".
    static func simplify(_ text: String) -> String {
        var result = text
        for pattern in [
            "\\s*[(\\[][^)\\]]*[)\\]]",
            "\\s+-\\s+[^-]*(remaster|version|edit|mix|live|mono|stereo).*$",
            "\\s+(feat\\.?|ft\\.?|featuring)\\s.*$"
        ] {
            result = result.replacingOccurrences(
                of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        result = result.trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? text : result
    }

    static func queries(_ song: Song) -> [URL] {
        let title = simplify(song.title)
        var urls: [URL] = []
        for (artist, name) in [(song.artist, song.title), (Shuffler.key(song.artist), title)] {
            var parts = URLComponents(string: "https://lrclib.net/api/search")
            parts?.queryItems = [
                URLQueryItem(name: "track_name", value: name),
                URLQueryItem(name: "artist_name", value: artist)
            ]
            // A plus is a space for most servers, but it's not encoded by default
            let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            parts?.percentEncodedQuery = query
            if let url = parts?.url, !urls.contains(url) { urls.append(url) }
        }
        return urls
    }

    /// The best result is the same song with a duration that is closest to it.
    static func best(_ results: [Result], for song: Song) -> String? {
        let title = simplify(song.title).lowercased()
        let artist = Shuffler.key(song.artist)
        let usable = results.filter { result in
            let name = simplify(result.trackName ?? "").lowercased()
            return (name == title || name.contains(title) || title.contains(name)) && !name.isEmpty
                && (result.artistName ?? "").lowercased().contains(artist)
        }
        let sorted = usable.sorted {
            abs(($0.duration ?? 0) - song.duration) < abs(($1.duration ?? 0) - song.duration)
        }
        // Lines only fit the song when it's the same recording
        if let synced = sorted.first(where: { $0.syncedLyrics?.isEmpty == false }),
           abs((synced.duration ?? 0) - song.duration) < 3 {
            return synced.syncedLyrics
        }
        if let plain = sorted.first(where: { $0.plainLyrics?.isEmpty == false }) {
            return plain.plainLyrics
        }
        return sorted.contains { $0.instrumental == true } ? "[Instrumentaal]" : nil
    }

    /// Split lyrics in lines, with the time if they have it: "[01:23.45] text".
    static func lines(_ text: String) -> [LyricLine] {
        text.components(separatedBy: .newlines).map { line in
            guard line.hasPrefix("["), let end = line.firstIndex(of: "]") else {
                return LyricLine(time: nil, text: line)
            }
            let parts = line[line.index(after: line.startIndex)..<end].split(separator: ":")
            guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) else {
                return LyricLine(time: nil, text: line)
            }
            return LyricLine(time: minutes * 60 + seconds, text: line[line.index(after: end)...]
                .trimmingCharacters(in: .whitespaces))
        }
    }
}
