import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var model: Model
    @State private var text = ProcessInfo.processInfo.environment["GARLMAP_SEARCH"] ?? ""
    @State private var results: [Song] = []
    @State private var isSearching = false
    @FocusState private var isFocused: Bool

    private static let examples = [
        ("artist:queen", "Alles van één artiest"),
        ("genre:metal order=shuffle limit=50", "50 willekeurige metalnummers"),
        ("date:1980-1989 order=shuffle", "De jaren 80, geschud"),
        ("order=albumshuffle", "Hele albums, in willekeurige volgorde"),
        ("album:live artist:^(?!.*metallica)", "Livealbums, behalve van Metallica")
    ]

    private var rule: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextField("Zoekregel, bijvoorbeeld artist:queen", text: $text, axis: .vertical)
                    .font(.body.monospaced())
                    .lineLimit(1...4)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isFocused)
                    .onChange(of: text) { _, new in
                        // Return closes the keyboard instead of adding a line
                        if new.contains("\n") {
                            text = new.replacingOccurrences(of: "\n", with: "")
                            isFocused = false
                        }
                    }
                    .padding(12)
                    .padding(.trailing, 28)
                    .overlay(alignment: .trailing) {
                        if !text.isEmpty {
                            Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .padding(12)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Wis de zoekregel")
                        }
                    }
                    .background(Color.gray.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
                    .padding()
                if rule.isEmpty { suggestions } else { found }
            }
            .navigationTitle("Zoeken")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task(id: "\(rule)|\(model.source.id)|\(model.engine.songs.count)") {
            guard !rule.isEmpty else {
                results = []
                return
            }
            isSearching = true
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let songs = await model.search(rule)
            guard !Task.isCancelled else { return }
            results = songs
            isSearching = false
        }
    }

    private var found: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                action("Speel nu", "play.fill") { model.add(rule: rule, at: .now) }
                action("Hierna", "text.insert") { model.add(rule: rule, at: .next) }
                action("Achteraan", "text.append") { model.add(rule: rule, at: .last) }
                action("Terugval", "arrow.uturn.down") { model.setFallback(rule) }
            }
            .disabled(results.isEmpty)
            .padding(.horizontal)
            Text(isSearching ? "Zoeken…" : "\(results.count) nummers · \(length)")
                .font(.footnote).foregroundStyle(.secondary).padding(8)
            List(results.prefix(300)) { song in
                Button { play(song, .last) } label: { SongRow(song: song) }
                    .swipeActions(edge: .leading) {
                        Button("Speel nu") { play(song, .now) }.tint(.green)
                    }
                    .swipeActions {
                        Button("Hierna") { play(song, .next) }.tint(.blue)
                    }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private var length: String { clock(results.reduce(0) { $0 + $1.duration }) }

    private func play(_ song: Song, _ place: Engine.Place) {
        model.engine.add([song], rule: song.title, at: place)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func action(_ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button {
            isFocused = false
            action()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                Text(name).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 38)
        }
        .buttonStyle(.bordered)
    }

    private var suggestions: some View {
        List {
            if !model.recent.isEmpty {
                Section("Eerder gebruikt") {
                    ForEach(model.recent, id: \.self) { rule in
                        Button { text = rule } label: { Text(rule).font(.body.monospaced()) }
                            .swipeActions {
                                Button("Verwijder", role: .destructive) { model.forget(rule) }
                            }
                    }
                }
            }
            Section("Voorbeelden") {
                ForEach(Self.examples, id: \.0) { rule, meaning in
                    Button { text = rule } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule).font(.body.monospaced())
                            Text(meaning).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Zo werkt het") {
                Text("Zoek op \(Song.fields.joined(separator: ", ")). Sorteer met order=disk, alpha, date, shuffle of albumshuffle. Keer om met asc=no en beperk met limit=25. Losse woorden zoeken in alles. Met hoofdletters zoekt hij precies.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
    }
}
