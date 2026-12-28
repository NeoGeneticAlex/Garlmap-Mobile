import Foundation

/// Picks random songs, without repeats and without the same artist shortly after each other.
enum Shuffler {
    static func pick(
        _ count: Int, from songs: [Song], excluding used: Set<UInt64> = [],
        after previous: [Song] = [], gap: Int = 8
    ) -> [Song] {
        // The pool is used from the end, as removing there is instant
        var pool = songs.filter { !used.contains($0.id) }.shuffled().map { ($0, key($0.artist)) }
        var recent = previous.suffix(gap).map { key($0.artist) }
        var result: [Song] = []
        while result.count < count, !pool.isEmpty {
            // Relax the distance step by step when there are too few artists
            var index = pool.count - 1
            var distance = gap
            while distance > 0 {
                let blocked = Set(recent.suffix(distance))
                if let free = pool.lastIndex(where: { !blocked.contains($0.1) }) {
                    index = free
                    break
                }
                distance -= 1
            }
            let (song, artist) = pool.remove(at: index)
            result.append(song)
            recent.append(artist)
            if recent.count > gap { recent.removeFirst(recent.count - gap) }
        }
        return result
    }

    /// "Queen & David Bowie" and "Queen feat. X" count as the same artist as "Queen".
    static func key(_ artist: String) -> String {
        var name = artist.lowercased()
        for separator in [" feat", " ft.", " & ", ", ", " x ", " with "] {
            if let range = name.range(of: separator), range.lowerBound > name.startIndex {
                name = String(name[..<range.lowerBound])
            }
        }
        return name.trimmingCharacters(in: .whitespaces)
    }
}
