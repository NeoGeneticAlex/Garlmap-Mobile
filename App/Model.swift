import Combine
import MediaPlayer
import SwiftUI

/// Connects the engine and the Music app to the screens.
@MainActor
final class Model: ObservableObject {
    enum LyricsState: Equatable { case none, searching, found([LyricLine]), missing(String) }

    @Published var status = MPMediaLibrary.authorizationStatus()
    @Published var sources: [Source] = [.library]
    @Published var source: Source = .library
    @Published var isLoading = false
    @Published var message: String?
    @Published var isPlaying = false
    @Published var lyrics = LyricsState.none
    @Published var recent: [String]
    @Published var onlineLyrics: Bool { didSet { store.set(onlineLyrics, forKey: "onlineLyrics") } }
    @Published var spreadArtists: Bool {
        didSet {
            store.set(spreadArtists, forKey: "spreadArtists")
            engine.spreadArtists = spreadArtists
        }
    }

    let engine: Engine
    private let music: MusicControl
    private let store = UserDefaults.standard
    private var isStarted = false
    private var pendingLink: URL?
    private var lyricsCache: [String: String]
    private var lyricsTask: Task<Void, Never>?

    private static let folder = URL.applicationSupportDirectory
    private static let stateFile = folder.appending(path: "queue.json")
    private static let lyricsFile = folder.appending(path: "lyrics.json")

    static var isDemo: Bool {
        #if targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("-demo")
        #else
        false
        #endif
    }

    init() {
        store.register(defaults: ["onlineLyrics": true, "spreadArtists": true])
        onlineLyrics = store.bool(forKey: "onlineLyrics")
        spreadArtists = store.bool(forKey: "spreadArtists")
        recent = store.stringArray(forKey: "recent") ?? []
        lyricsCache = Self.readFile(Self.lyricsFile) ?? [:]
        var changed: () -> Void = {}
        #if targetEnvironment(simulator)
        music = Self.isDemo ? DemoMusic { changed() } : SystemMusic { changed() }
        #else
        music = SystemMusic { changed() }
        #endif
        engine = Engine(music: music, state: Self.isDemo ? .init() : Self.readFile(Self.stateFile) ?? .init())
        engine.spreadArtists = spreadArtists
        engine.onError = { [weak self] text in
            MainActor.assumeIsolated { self?.message = text }
        }
        engine.onChange = { [weak self] in
            MainActor.assumeIsolated { self?.update() }
        }
        changed = { [weak self] in self?.engine.sync() }
    }

    // MARK: Library

    func start() async {
        guard !isStarted else { return }
        #if targetEnvironment(simulator)
        if Self.isDemo {
            isStarted = true
            status = .authorized
            engine.load(DemoMusic.songs)
            engine.newMix()
            engine.add(rule: "artist:noorderlicht order=date", at: .last)
            return
        }
        #endif
        if status == .notDetermined {
            status = await withCheckedContinuation { done in
                MPMediaLibrary.requestAuthorization { done.resume(returning: $0) }
            }
        }
        guard status == .authorized else { return }
        isStarted = true
        isLoading = true
        sources = await Task.detached(priority: .userInitiated) { Library.sources() }.value
        let saved = UInt64(store.string(forKey: "source") ?? "") ?? 0
        await open(sources.first { $0.id == saved } ?? .library)
    }

    func open(_ newSource: Source) async {
        source = newSource
        store.set(String(newSource.id), forKey: "source")
        isLoading = true
        let (songs, items) = await Task.detached(priority: .userInitiated) { Library.read(newSource) }.value
        // Another source was picked while this one was still being read
        guard source == newSource else { return }
        if let system = music as? SystemMusic {
            // Songs of the previous source can still be in the queue
            system.items.merge(items) { _, new in new }
        }
        isLoading = false
        engine.load(songs)
        if let link = pendingLink {
            pendingLink = nil
            open(link)
        }
    }

    /// Links for the Shortcuts app: garlmap://mix and garlmap://rule?q=artist:queen
    func open(_ link: URL) {
        guard isStarted, !isLoading else {
            pendingLink = link
            return
        }
        switch link.host() {
        case "mix":
            engine.newMix()
        case "rule":
            let parts = URLComponents(url: link, resolvingAgainstBaseURL: false)
            if let rule = parts?.queryItems?.first(where: { $0.name == "q" })?.value {
                add(rule: rule, at: .now)
            }
        default:
            break
        }
    }

    // MARK: Rules

    func add(rule: String, at place: Engine.Place) {
        if engine.add(rule: rule, at: place) == 0 {
            message = "Deze regel levert geen nummers op."
        } else {
            remember(rule)
        }
    }

    func setFallback(_ rule: String) {
        if engine.setFallback(rule) { remember(rule) }
    }

    private func remember(_ rule: String) {
        let text = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        recent = Array(([text] + recent.filter { $0 != text }).prefix(12))
        store.set(recent, forKey: "recent")
    }

    func forget(_ rule: String) {
        recent.removeAll { $0 == rule }
        store.set(recent, forKey: "recent")
    }

    func search(_ text: String) async -> [Song] {
        let songs = engine.songs
        return await Task.detached(priority: .userInitiated) { Rule(text).matches(songs) }.value
    }

    // MARK: Playback

    var time: Double { music.time }

    func seek(to time: Double) {
        engine.seek(to: time)
        objectWillChange.send()
    }

    var diagnosis: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let state = engine.state
        return """
        Garlmap \(version), iOS \(UIDevice.current.systemVersion), \(engine.songs.count) nummers
        plek \(engine.position.map(String.init) ?? "-"), Muziek \(music.index ?? -1), \
        begin \(state.base), gegeven \(state.sent), lijst \(state.queue.count), bekend \(engine.current != nil)
        overslaan via Muziek \(engine.trustsSkip), tijd via \(engine.seekWay.rawValue), \((music as? SystemMusic)?.details ?? "demo")
        \(engine.log.joined(separator: "\n"))
        """
    }

    func artwork(_ id: UInt64?, size: CGFloat) -> UIImage? {
        id.flatMap { (music as? SystemMusic)?.items[$0] }?
            .artwork?.image(at: CGSize(width: size, height: size))
    }

    private var lastSong: UInt64?

    private func update() {
        objectWillChange.send()
        isPlaying = music.isPlaying
        if !Self.isDemo { Self.writeFile(engine.state, Self.stateFile) }
        if engine.current?.id != lastSong {
            lastSong = engine.current?.id
            lyricsTask?.cancel()
            lyrics = .none
        }
    }

    // MARK: Lyrics

    func loadLyrics(refresh: Bool = false) {
        guard let song = engine.current, refresh || lyrics == .none else { return }
        let key = String(song.id)
        if !refresh, let known = lyricsCache[key] {
            lyrics = .found(Lyrics.lines(known))
            return
        }
        if let own = (music as? SystemMusic)?.items[song.id]?.lyrics, !own.isEmpty {
            lyrics = .found(Lyrics.lines(own))
            return
        }
        guard onlineLyrics, !Self.isDemo else {
            lyrics = .missing("Online zoeken staat uit bij Instellingen.")
            return
        }
        lyrics = .searching
        lyricsTask?.cancel()
        lyricsTask = Task {
            do {
                var found: String?
                for url in Lyrics.queries(song) where found == nil {
                    var request = URLRequest(url: url, timeoutInterval: 20)
                    request.setValue(
                        "Garlmap-Mobile (https://github.com/NeoGeneticAlex/Garlmap-Mobile)",
                        forHTTPHeaderField: "User-Agent")
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                        throw URLError(.badServerResponse)
                    }
                    found = Lyrics.best(try JSONDecoder().decode([Lyrics.Result].self, from: data), for: song)
                }
                guard !Task.isCancelled else { return }
                if let found {
                    lyricsCache[key] = found
                    Self.writeFile(lyricsCache, Self.lyricsFile)
                    lyrics = .found(Lyrics.lines(found))
                } else {
                    lyrics = .missing("Geen songtekst gevonden bij LRCLIB.")
                }
            } catch {
                guard !Task.isCancelled else { return }
                lyrics = .missing("Zoeken is mislukt: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Files

    private static func readFile<T: Decodable>(_ file: URL) -> T? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func writeFile<T: Encodable>(_ value: T, _ file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(value).write(to: file, options: .atomic)
    }
}
