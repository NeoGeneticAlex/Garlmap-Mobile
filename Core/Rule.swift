import Foundation

/// The search syntax of Garlmap, such as "artist:queen date:1970-1985 order=shuffle".
struct Rule {
    enum Order: String { case disk, alpha, date, shuffle, albumshuffle }

    private struct Filter {
        let name: String
        let value: String
        let cased: Bool
        let regex: NSRegularExpression?

        func matches(_ text: String) -> Bool {
            if let regex {
                return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
            }
            return cased ? text.contains(value) : text.range(of: value, options: .caseInsensitive) != nil
        }

        var range: ClosedRange<Double>? {
            let parts = value.split(separator: "-", omittingEmptySubsequences: false).map { Double($0) }
            guard parts.count == 2, let low = parts[0], let high = parts[1], low <= high else { return nil }
            return low...high
        }
    }

    let text: String
    private(set) var order = Order.disk
    private var filters: [Filter] = []
    private var words: [Filter] = []
    private var limit: Int?
    private var ascending = true

    private static let splitter = try? NSRegularExpression(
        pattern: "(?:^|\\s)(" + (Song.fields + ["order", "limit", "asc"]).joined(separator: "|") + ")\\s*[:=]",
        options: .caseInsensitive)

    init(_ text: String) {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = self.text
        let found = Self.splitter?.matches(in: source, range: NSRange(source.startIndex..., in: source)) ?? []
        var general = source
        if let first = found.first, let range = Range(first.range, in: source) {
            general = String(source[..<range.lowerBound])
        }
        let generalCased = general != general.lowercased()
        words = general.split(whereSeparator: \.isWhitespace).map {
            Self.filter("", String($0), cased: generalCased)
        }
        for (index, match) in found.enumerated() {
            guard let whole = Range(match.range, in: source),
                  let nameRange = Range(match.range(at: 1), in: source) else { continue }
            var end = source.endIndex
            if index + 1 < found.count, let next = Range(found[index + 1].range, in: source) {
                end = next.lowerBound
            }
            let name = String(source[nameRange])
            let value = source[whole.upperBound..<end].trimmingCharacters(in: .whitespaces)
            switch name.lowercased() {
            case "order": order = Order(rawValue: value.lowercased()) ?? .disk
            case "limit": limit = Int(value).flatMap { $0 >= 0 ? $0 : nil }
            case "asc": ascending = !["0", "false", "no"].contains(value.lowercased())
            default:
                let cased = name != name.lowercased() || value != value.lowercased()
                filters.append(Self.filter(name.lowercased(), value, cased: cased))
            }
        }
    }

    private static func filter(_ name: String, _ value: String, cased: Bool) -> Filter {
        Filter(name: name, value: value, cased: cased, regex: try? NSRegularExpression(
            pattern: value, options: cased ? [] : .caseInsensitive))
    }

    private func includes(_ song: Song) -> Bool {
        for filter in filters {
            if let text = song.text(filter.name) {
                if text.isEmpty { return false }
                if filter.name == "date", let range = filter.range {
                    guard let year = Double(text.prefix(4)), range.contains(year) else { return false }
                } else if !filter.matches(text) {
                    return false
                }
            } else if let number = song.number(filter.name) {
                if number == 0 { return false }
                if let range = filter.range {
                    if !range.contains(number) { return false }
                } else if !filter.matches(number == number.rounded() ? String(Int(number)) : String(number)) {
                    return false
                }
            }
        }
        return words.allSatisfy { word in
            word.matches(song.title) || word.matches(song.artist) || word.matches(song.album)
                || word.matches(song.genre) || word.matches(song.composer) || word.matches(song.date)
        }
    }

    /// All songs that match, in the right order and limited in number.
    func matches(_ songs: [Song]) -> [Song] {
        var found = songs.filter(includes)
        switch order {
        case .shuffle:
            found.shuffle()
        case .disk:
            found = Self.sorted(found, ascending) { $0.path }
        case .alpha:
            found = Self.sorted(found, ascending) { $0.title.lowercased() }
        case .date:
            let known = found.filter { !$0.date.isEmpty }
            found = Self.sorted(known, ascending) { $0.date } + found.filter { $0.date.isEmpty }
        case .albumshuffle:
            let albums = Dictionary(grouping: found) { $0.album }
            found = albums.keys.shuffled().flatMap { name in
                (albums[name] ?? []).sorted { ($0.disc, $0.track) < ($1.disc, $1.track) }
            }
        }
        if let limit { return Array(found.prefix(limit)) }
        return found
    }

    private static func sorted(_ songs: [Song], _ ascending: Bool, _ key: (Song) -> String) -> [Song] {
        let keyed = songs.map { (key($0), $0) }
        return keyed.sorted { ascending ? $0.0 < $1.0 : $0.0 > $1.0 }.map(\.1)
    }
}
