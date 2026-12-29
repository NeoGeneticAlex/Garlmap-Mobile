import MediaPlayer
import SwiftUI

@main
struct GarlmapApp: App {
    @StateObject private var model = Model()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(.garlmapCyan)
                .task { await model.start() }
                .onOpenURL { model.open($0) }
        }
        .onChange(of: phase) { _, new in
            // The Music app has played on in the meantime
            if new == .active { model.engine.sync() }
        }
    }
}

extension Color {
    static let garlmapCyan = Color(red: 0.33, green: 0.93, blue: 0.93)
    static let garlmapLime = Color(red: 0.67, green: 1, blue: 0)
}

struct RootView: View {
    @EnvironmentObject private var model: Model
    @State private var tab = ProcessInfo.processInfo.environment["GARLMAP_TAB"] ?? "player"

    var body: some View {
        if model.status == .denied || model.status == .restricted {
            NoAccessView()
        } else {
            TabView(selection: $tab) {
                PlayerView()
                    .tabItem { Label("Speler", systemImage: "play.circle") }.tag("player")
                QueueView()
                    .tabItem { Label("Lijst", systemImage: "list.bullet") }.tag("queue")
                SearchView()
                    .tabItem { Label("Zoeken", systemImage: "magnifyingglass") }.tag("search")
                SettingsView()
                    .tabItem { Label("Instellingen", systemImage: "gearshape") }.tag("settings")
            }
            .alert("Garlmap", isPresented: Binding(
                get: { model.message != nil }, set: { if !$0 { model.message = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.message ?? "")
            }
        }
    }
}

struct NoAccessView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("Geen toegang tot je muziek", systemImage: "music.note")
        } description: {
            Text("Zet bij Instellingen de toegang tot Media en Apple Music aan voor Garlmap.")
        } actions: {
            Button("Open Instellingen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(.black)
        }
    }
}

struct ArtworkView: View {
    @EnvironmentObject private var model: Model
    let song: UInt64?
    let size: CGFloat

    var body: some View {
        Group {
            if let image = model.artwork(song, size: size) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if song == nil, let logo = UIImage(named: "GarlmapLogo") {
                Image(uiImage: logo).resizable().scaledToFit()
            } else {
                Color.gray.opacity(0.22).overlay {
                    Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: max(4, size * 0.05)))
        .accessibilityHidden(true)
    }
}

struct SongRow: View {
    let song: Song

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(song: song.id, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).foregroundStyle(.white).lineLimit(1)
                Text("\(song.artist) · \(song.album)")
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(clock(song.duration)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

func clock(_ seconds: Double) -> String {
    let total = Int(max(0, seconds.isFinite ? seconds : 0))
    return total >= 3600
        ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
        : String(format: "%d:%02d", total / 60, total % 60)
}
