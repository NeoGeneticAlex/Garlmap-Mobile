import SwiftUI

struct PlayerView: View {
    @EnvironmentObject private var model: Model
    @State private var showsLyrics = false

    var body: some View {
        VStack(spacing: 18) {
            if showsLyrics {
                LyricsView()
            } else {
                Spacer(minLength: 0)
                GeometryReader { space in
                    let size = min(space.size.width, space.size.height, 340)
                    ArtworkView(song: model.engine.current?.id, size: size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Spacer(minLength: 0)
            }
            VStack(spacing: 4) {
                Text(model.engine.current?.title ?? "Welkom bij Garlmap")
                    .font(.title2.bold()).foregroundStyle(Color.garlmapLime).lineLimit(2)
                Text(model.engine.current?.artist ?? (model.isLoading ? "Je bibliotheek wordt gelezen…" : "Start een nieuwe mix"))
                    .font(.title3).foregroundStyle(Color.garlmapCyan).lineLimit(1)
                Text(details).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            .multilineTextAlignment(.center)
            ProgressBar()
            HStack(spacing: 40) {
                control("backward.fill", "Vorige", size: 26) { model.engine.previous() }
                control(model.isPlaying ? "pause.circle.fill" : "play.circle.fill",
                        model.isPlaying ? "Pauze" : "Afspelen", size: 64) { model.engine.togglePlay() }
                control("forward.fill", "Volgende", size: 26) { model.engine.next() }
            }
            HStack {
                toggle("quote.bubble", "Songtekst", isOn: showsLyrics) { showsLyrics.toggle() }
                Spacer()
                Button {
                    model.engine.newMix()
                } label: {
                    Label("Nieuwe mix", systemImage: "shuffle").font(.headline).padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.garlmapLime)
                .foregroundStyle(.black)
                .disabled(model.isLoading)
                Spacer()
                toggle("stop.circle", "Stop na dit nummer", isOn: model.engine.stopsAfterCurrent) {
                    model.engine.toggleStopAfterCurrent()
                }
                .disabled(model.engine.position == nil)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .overlay(alignment: .top) {
            if model.isLoading { ProgressView().padding(8) }
        }
    }

    private var details: String {
        guard let song = model.engine.current else { return " " }
        return [song.album, String(song.date.prefix(4))].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func control(
        _ icon: String, _ name: String, size: CGFloat, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size)).frame(minWidth: 48, minHeight: 48)
        }
        .accessibilityLabel(name)
    }

    private func toggle(
        _ icon: String, _ name: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: isOn ? "\(icon).fill" : icon)
                .font(.title2)
                .foregroundStyle(isOn ? Color.garlmapLime : Color.garlmapCyan)
                .frame(width: 48, height: 48)
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct ProgressBar: View {
    @EnvironmentObject private var model: Model
    @State private var dragged: Double?
    @State private var release: Task<Void, Never>?

    var body: some View {
        let duration = model.engine.current?.duration ?? 0
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let time = min(dragged ?? model.time, duration)
            VStack(spacing: 0) {
                Slider(value: Binding(get: { time }, set: { dragged = $0 }), in: 0...max(duration, 1)) { editing in
                    if !editing, let target = dragged {
                        model.seek(to: target)
                        // Music needs a moment, do not jump back to the old time meanwhile
                        release = Task {
                            try? await Task.sleep(for: .seconds(1.2))
                            if !Task.isCancelled { dragged = nil }
                        }
                    } else {
                        release?.cancel()
                    }
                }
                .accessibilityLabel("Positie in het nummer")
                HStack {
                    Text(clock(time))
                    Spacer()
                    Text(clock(duration))
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .disabled(model.engine.current == nil)
        .onChange(of: model.engine.current?.id) { _, _ in dragged = nil }
    }
}

struct LyricsView: View {
    @EnvironmentObject private var model: Model

    var body: some View {
        Group {
            switch model.lyrics {
            case .none, .searching:
                ProgressView("Songtekst zoeken…")
            case .missing(let reason):
                VStack(spacing: 12) {
                    Text(reason).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Opnieuw zoeken") { model.loadLyrics(refresh: true) }
                }
            case .found(let lines):
                TimelineView(.periodic(from: .now, by: 0.4)) { _ in
                    LinesView(lines: lines, current: current(lines))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: model.engine.current?.id) { model.loadLyrics() }
    }

    private func current(_ lines: [LyricLine]) -> Int? {
        let time = model.time + 0.3
        return lines.lastIndex { ($0.time ?? .infinity) <= time }
    }
}

struct LinesView: View {
    let lines: [LyricLine]
    let current: Int?

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(lines.indices, id: \.self) { index in
                        Text(lines[index].text.isEmpty ? " " : lines[index].text)
                            .font(.title3.weight(index == current ? .bold : .regular))
                            .foregroundStyle(index == current ? Color.garlmapLime : .white.opacity(0.8))
                            .id(index)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .onChange(of: current) { _, new in
                if let new { withAnimation { scroll.scrollTo(new, anchor: .center) } }
            }
        }
    }
}
