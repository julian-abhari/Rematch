//
//  GamesView.swift
//  Rematch
//
//  Games tab - My Games list with catalog search
//

import SwiftUI

struct GamesView: View {
    @StateObject private var appEnv = AppEnvironment(useInMemory: true)
    @State private var searchText = ""
    @State private var catalogGames: [Game] = []
    @State private var myGames: [GameWithRecord] = []
    @State private var isLoading = true
    @State private var showingAddGame = false
    @State private var selectedGame: Game? = nil
    
    struct GameWithRecord: Identifiable {
        let id = UUID()
        var game: Game
        var record: String?
    }
    
    var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading games...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if myGames.isEmpty {
                ContentUnavailableView(
                    "No Games Yet",
                    systemImage: "gamecontroller",
                    description: Text("Add games you've played or browse the catalog")
                )
            } else {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // My Games section
                            Text("My Games")
                                .font(.title2)
                                .fontWeight(.semibold)
                            
                            LazyVGrid(columns: [
                                GridItem(.flexible()),
                                GridItem(.flexible())
                            ], spacing: 16) {
                                ForEach(myGames) { gameWithRecord in
                                    GameCard(
                                        game: gameWithRecord.game,
                                        record: gameWithRecord.record
                                    ) {
                                        selectedGame = gameWithRecord.game
                                    }
                                }
                            }
                        }
                        .padding()
                    }
                    .navigationTitle("Games")
                    .searchable(text: $searchText, prompt: "Search catalog")
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button {
                                showingAddGame = true
                            } label: {
                                Image(systemName: "plus")
                            }
                        }
                    }
                    .sheet(isPresented: $showingAddGame) {
                        AddGameView { game in
                            // Refresh the list after adding
                            Task {
                                await loadMyGames()
                            }
                        }
                    }
                    .navigationDestination(item: $selectedGame) { game in
                        GameDetailView(game: game)
                    }
                    .onChange(of: searchText) { oldValue, newValue in
                        searchCatalog(query: newValue)
                    }
                    .task {
                        await loadMyGames()
                    }
                }
            }
        }
    }
    
    private func loadMyGames() async {
        isLoading = true
        
        do {
            // Get library games from repository
            let libraryGames = try await appEnv.gameRepository.getLibraryGames(
                uid: appEnv.authState.currentUser?.uid ?? "demo"
            )
            
            // In real implementation, also fetch games from matches
            // For now, use library games
            
            let gameRecords = await calculateRecords(for: libraryGames)
            
            await MainActor.run {
                myGames = gameRecords
                isLoading = false
            }
        } catch {
            await MainActor.run {
                print("Failed to load games: \(error)")
                isLoading = false
            }
        }
    }
    
    private func calculateRecords(for games: [Game]) async -> [GameWithRecord] {
        var results: [GameWithRecord] = []
        
        for game in games {
            // In real implementation, calculate from matches
            // For preview, use mock data
            let record = getMockRecord(for: game)
            
            await MainActor.run {
                results.append(GameWithRecord(game: game, record: record))
            }
        }
        
        return results.sorted { $0.game.title < $1.game.title }
    }
    
    private func getMockRecord(for game: Game) -> String? {
        switch game.title.lowercased() {
        case "chess":
            return "12-4"
        case "mario kart":
            return "8-10"
        case "catan":
            return "7-5"
        case "stardew valley":
            return "W: 15, L: 3"
        default:
            return nil
        }
    }
    
    private func searchCatalog(query: String) {
        guard query.count >= 2 else {
            catalogGames = []
            return
        }
        
        Task {
            do {
                let results = try await appEnv.gameRepository.searchGames(query: query, limit: 10)
                await MainActor.run {
                    catalogGames = results
                }
            } catch {
                await MainActor.run {
                    catalogGames = []
                }
            }
        }
    }
}

#Preview("My Games") {
    GamesView()
}

#Preview("Empty State") {
    GamesView()
        .environmentObject(AppEnvironment(useInMemory: false))
}

#Preview("Loading") {
    GamesView()
        .onAppear {
            // Simulate loading state
        }
}
