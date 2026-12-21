//
//  GamePicker.swift
//  Rematch
//
//  Reusable game picker with typeahead search
//

import SwiftUI

struct GamePicker: View {
    @Binding var selection: Binding<Game?>
    let mode: GameMode?
    let restrictTo: [String]?
    let onAddNew: ((String, GameKind) -> Void)?
    
    @State private var searchText = ""
    @State private var suggestedGames: [Game] = []
    @State private var showingKindSelector = false
    @State private var pendingTitle = ""
    
    @Environment(\.dismiss) private var dismiss
    
    init(
        selection: Binding<Game?>,
        mode: GameMode? = nil,
        restrictTo: [String]? = nil,
        onAddNew: ((String, GameKind) -> Void)? = nil
    ) {
        self._selection = selection
        self.mode = mode
        self.restrictTo = restrictTo
        self.onAddNew = onAddNew
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if !searchText.isEmpty {
                    // Typeahead results
                    List {
                        Section("Suggestions") {
                            ForEach(suggestedGames, id: \.id) { game in
                                Button {
                                    selectGame(game)
                                } label: {
                                    GamePickerRow(game: game, isSelected: selection.wrappedValue?.id == game.id)
                                }
                            }
                            
                            if suggestedGames.isEmpty && searchText.count >= 2 {
                                Text("No games found")
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        // "Add new" option after suggestions
                        if searchText.count >= 2 {
                            Section {
                                Button {
                                    pendingTitle = searchText
                                    showingKindSelector = true
                                } label: {
                                    HStack {
                                        Image(systemName: "plus.circle")
                                        Text("Add \"\(searchText)\"")
                                            .foregroundColor(.accentColor)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    // Empty state with instructions
                    ContentUnavailableView(
                        "Search for a Game",
                        systemImage: "magnifyingglass",
                        description: Text("Type to search the catalog or add a new game")
                    )
                }
            }
            .searchable(text: $searchText, prompt: "Search games")
            .autocorrectionDisabled()
            .navigationTitle("Select Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .onChange(of: searchText) { oldValue, newValue in
                searchGames(query: newValue)
            }
            .sheet(isPresented: $showingKindSelector) {
                GameKindSelectionView(
                    title: pendingTitle,
                    onSelect: { kind in
                        onAddNew?(pendingTitle, kind)
                        dismiss()
                    }
                )
            }
        }
    }
    
    private func selectGame(_ game: Game) {
        selection.wrappedValue = game
        dismiss()
    }
    
    private func searchGames(query: String) {
        guard query.count >= 2 else {
            suggestedGames = []
            return
        }
        
        Task {
            // This would call the repository in real implementation
            // For now, we'll use a placeholder
            do {
                if let repo = (UIApplication.shared.delegate as? AppDelegate)?.appEnvironment?.gameRepository {
                    let results = try await repo.searchGames(query: query, limit: 10)
                    
                    // Filter by mode if specified
                    let filtered = mode != nil ? results.filter { $0.mode == mode } : results
                    
                    await MainActor.run {
                        self.suggestedGames = filtered
                    }
                }
            } catch {
                await MainActor.run {
                    self.suggestedGames = []
                }
            }
        }
    }
}

struct GamePickerRow: View {
    let game: Game
    var isSelected: Bool
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(game.title)
                    .font(.headline)
                
                HStack {
                    ModeBadge(mode: game.mode)
                    
                    Text(game.kind.displayName)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            
            if isSelected {
                Spacer()
                Image(systemName: "checkmark")
                    .foregroundColor(.accentColor)
            }
        }
    }
}

struct GameKindSelectionView: View {
    let title: String
    let onSelect: (GameKind) -> Void
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            List {
                Section("Game Type") {
                    ForEach([GameKind.video, .board], id: \.self) { kind in
                        Button {
                            onSelect(kind)
                            dismiss()
                        } label: {
                            HStack {
                                Text(kind.displayName)
                                Spacer()
                                if kind == .video {
                                    Image(systemName: "film")
                                } else {
                                    Image(systemName: "boardgame.pieces")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add Game")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Preview

#Preview("Game Picker") {
    @State var selectedGame: Game? = nil
    
    GamePicker(selection: $selectedGame) { title, kind in
        print("Add new game: \(title), \(kind)")
    }
}

#Preview("With Mode Filter") {
    @State var selectedGame: Game? = nil
    
    GamePicker(selection: $selectedGame, mode: .versus) { title, kind in
        print("Add new game: \(title), \(kind)")
    }
}
