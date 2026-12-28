import SwiftUI

/// The rules and songs that come next, each rule as one block.
struct QueueView: View {
    @EnvironmentObject private var model: Model

    private struct Block: Identifiable {
        let id: UUID
        let rule: String
        let isFallback: Bool
        var items: [QueueItem]
    }

    private func blocks(_ items: [QueueItem]) -> [Block] {
        var blocks: [Block] = []
        for item in items {
            if blocks.last?.id == item.group {
                blocks[blocks.count - 1].items.append(item)
            } else {
                blocks.append(Block(id: item.group, rule: item.rule, isFallback: item.isFallback, items: [item]))
            }
        }
        return blocks
    }

    var body: some View {
        let engine = model.engine
        NavigationStack {
            List {
                if let song = engine.current {
                    Section("Nu") { SongRow(song: song).listRowBackground(Color.garlmapLime.opacity(0.16)) }
                }
                if engine.stopsAfterCurrent {
                    Section {
                        Button("Toch doorspelen") { engine.toggleStopAfterCurrent() }
                    } header: {
                        Text("Muziek stopt na dit nummer")
                    }
                }
                ForEach(blocks(engine.stopsAfterCurrent ? engine.state.parked : Array(engine.upcoming))) { block in
                    Section {
                        ForEach(block.items.prefix(100)) { item in
                            if let song = engine.byID[item.song] {
                                Button { engine.jump(to: item.id) } label: { SongRow(song: song) }
                                    .disabled(engine.stopsAfterCurrent)
                                    .swipeActions {
                                        Button("Verwijder", role: .destructive) { engine.remove([item.id]) }
                                    }
                            }
                        }
                        if block.items.count > 100 {
                            Text("en nog \(block.items.count - 100) nummers").foregroundStyle(.secondary)
                        }
                    } header: {
                        HStack {
                            Text(block.rule).font(.subheadline.monospaced()).textCase(nil)
                                .foregroundStyle(Color.garlmapCyan)
                            Spacer()
                            if block.isFallback {
                                Text("terugvalregel")
                            } else {
                                Button("Verwijder regel") { engine.remove(Set(block.items.map(\.id))) }
                                    .font(.footnote)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Lijst")
            .navigationBarTitleDisplayMode(.inline)
            .overlay {
                if engine.current == nil, engine.upcoming.isEmpty {
                    ContentUnavailableView(
                        "Er speelt nog niets", systemImage: "list.bullet",
                        description: Text("Start een mix of voeg bij Zoeken een regel toe."))
                }
            }
        }
    }
}
