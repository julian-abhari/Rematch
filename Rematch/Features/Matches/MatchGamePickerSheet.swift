//
//  MatchGamePickerSheet.swift
//  Rematch
//
//  Typeahead game picker for New Match. Filters the user's games instantly, falls back to the
//  catalog via the injected GameRepository (the shared GamePicker component hard-codes the
//  in-memory repo for search, so it can't be used against Firestore), and offers
//  "Add new" with a kind choice. "Casual match" clears the game.
//

import SwiftUI

struct MatchGamePickerSheet: View {
    let games: [Game]
    let environment: AppEnvironment
    let selectedId: String?
    let onPick: (Game?) -> Void
    let onAdd: (String, GameKind) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var catalog: [Game] = []
    @State private var pendingTitle: String?
    @State private var isAdding = false

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var mine: [Game] {
        trimmed.isEmpty ? games : games.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }
    private var others: [Game] {
        let ids = Set(games.map(\.id))
        return catalog.filter { !ids.contains($0.id) }
    }
    private var exactMatchExists: Bool {
        (games + catalog).contains { $0.title.compare(trimmed, options: .caseInsensitive) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            List {
                if trimmed.isEmpty {
                    Section {
                        Button { onPick(nil); dismiss() } label: {
                            HStack {
                                Label("Casual match (no game)", systemImage: "circle.dashed")
                                Spacer()
                                if selectedId == nil { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                            }
                            .frame(minHeight: 44)
                        }
                        .foregroundStyle(.primary)
                    }
                }
                if !mine.isEmpty {
                    Section(trimmed.isEmpty ? "My games" : "Your games") {
                        ForEach(mine) { row($0) }
                    }
                }
                if !others.isEmpty {
                    Section("Catalog") { ForEach(others) { row($0) } }
                }
                if trimmed.count >= 2 && !exactMatchExists {
                    Section {
                        Button { pendingTitle = trimmed } label: {
                            Label("Add \"\(trimmed)\"", systemImage: "plus.circle")
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .disabled(isAdding)
                    }
                }
                if mine.isEmpty && others.isEmpty && trimmed.count < 2 && !trimmed.isEmpty {
                    Text("Keep typing to search the catalog").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Game")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or add a game")
            .autocorrectionDisabled()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: trimmed) {
                guard trimmed.count >= 2 else { catalog = []; return }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                catalog = (try? await environment.gameRepository.searchGames(query: trimmed, limit: 10)) ?? []
            }
            .confirmationDialog("What kind of game is \(pendingTitle ?? "this")?",
                                isPresented: Binding(get: { pendingTitle != nil }, set: { if !$0 { pendingTitle = nil } }),
                                titleVisibility: .visible) {
                ForEach([GameKind.video, .board], id: \.self) { kind in
                    Button(kind.displayName) {
                        guard let title = pendingTitle else { return }
                        isAdding = true
                        Task {
                            let ok = await onAdd(title, kind)
                            isAdding = false
                            if ok { dismiss() }
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func row(_ game: Game) -> some View {
        Button { onPick(game); dismiss() } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.title).font(.headline)
                    Text("\(game.mode == .coop ? "Co-op" : "Versus") · \(game.kind.displayName)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if game.id == selectedId { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
            .frame(minHeight: 44)
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(game.id == selectedId ? [.isSelected] : [])
    }
}
