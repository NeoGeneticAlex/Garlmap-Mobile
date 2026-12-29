import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @State private var copied = false

    var body: some View {
        let engine = model.engine
        NavigationStack {
            Form {
                Section {
                    NavigationLink { SourceView() } label: {
                        LabeledContent("Bron", value: model.source.name)
                    }
                    LabeledContent("Nummers", value: model.isLoading ? "Laden…" : "\(engine.songs.count)")
                }
                Section {
                    Text(engine.state.fallback).font(.body.monospaced())
                    if engine.state.fallback != "order=shuffle" {
                        Button("Terug naar order=shuffle") { model.setFallback("order=shuffle") }
                    }
                } header: {
                    Text("Terugvalregel")
                } footer: {
                    Text("Speelt als alle regels op zijn. Je verandert hem bij Zoeken met Terugval.")
                }
                Section {
                    Toggle("Artiesten spreiden", isOn: $model.spreadArtists)
                    LabeledContent("Al gespeeld", value: "\(engine.state.played.count)")
                    Button("Opnieuw beginnen met tellen") { engine.forgetPlayed() }
                        .disabled(engine.state.played.isEmpty)
                } header: {
                    Text("Shuffle")
                } footer: {
                    Text("Een nummer komt pas terug als alle andere geweest zijn. Met spreiden zit dezelfde artiest minstens 8 nummers uit elkaar.")
                }
                Section {
                    Toggle("Songteksten online zoeken", isOn: $model.onlineLyrics)
                } footer: {
                    Text("Stuurt titel en artiest naar LRCLIB, een gratis tekstendienst.")
                }
                Section {
                    Button(copied ? "Gekopieerd" : "Kopieer diagnose") {
                        UIPasteboard.general.string = model.diagnosis
                        copied = true
                    }
                } footer: {
                    Text("Werkt het afspelen niet goed? Hierin staat wat Garlmap vroeg en wat Muziek deed, zonder titels.")
                }
                Section {
                    Link("Garlmap van Jelmer van Arnhem", destination: URL(string: "https://github.com/Jelmerro/Garlmap")!)
                    Link("Broncode van deze app", destination: URL(string: "https://github.com/NeoGeneticAlex/Garlmap-Mobile")!)
                } footer: {
                    Text("Vrije software onder de GPL, versie 3 of later. Versie \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")).")
                }
            }
            .navigationTitle("Instellingen")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct SourceView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var shown: [Source] {
        search.isEmpty ? model.sources
            : model.sources.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List(shown) { source in
            Button {
                Task { await model.open(source) }
                dismiss()
            } label: {
                HStack {
                    Text(source.name).foregroundStyle(.white)
                    Spacer()
                    if source == model.source { Image(systemName: "checkmark") }
                }
            }
        }
        .searchable(text: $search, prompt: "Zoek een afspeellijst")
        .navigationTitle("Bron")
    }
}
