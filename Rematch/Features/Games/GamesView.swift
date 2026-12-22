//
//  GamesView.swift
//  Rematch
//
//  Games tab - My Games list with catalog search and premium styling
//

import SwiftUI

struct GamesView: View {
    @EnvironmentObject var environment: AppEnvironment
    @State private var searchText = ""
    @State private var catalogGames: [Game] = []
    @State private var myGames: [GameWithRecord] = []
    @State private var isLoading = true
    @State private var showingAddGame = false
    @State private var selectedGame: Game? = nil
    
    struct GameWithRecord: Identifiable, Equatable {
        let id: String  // Use game.id instead of UUID() to prevent flicker
        var game: Game
        var record: String?
        
        static func == (lhs: GamesView.GameWithRecord, rhs: GamesView.GameWithRecord) -> Bool {
            lhs.id == rhs.id
        }
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading games...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if myGames.isEmpty && catalogGames.isEmpty {
                    ContentUnavailableView(
                        "No Games Yet",
                        systemImage: "gamecontroller",
                        description: Text("Add games you've played or browse the catalog")
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: GamesTheme.spacingLG) {
                            // My Games section
                            if !myGames.isEmpty {
                                Text("My Games")
                                    .font(.title2)
                                    .fontWeight(.semibold)
                                
                                LazyVGrid(columns: [
                                    GridItem(.flexible()),
                                    GridItem(.flexible())
                                ], spacing: GamesTheme.spacingLG) {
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
                            
                            // Search results section (catalog games)
                            if !searchText.isEmpty {
                                Text("Catalog Results")
                                    .font(.title2)
                                    .fontWeight(.semibold)
                                    .padding(.top, GamesTheme.spacingLG)
                                
                                if catalogGames.isEmpty {
                                    ContentUnavailableView(
                                        "No Results",
                                        systemImage: "magnifyingglass",
                                        description: Text("No games found matching \"\(searchText)\"")
                                    )
                                } else {
                                    VStack(spacing: GamesTheme.spacingSM) {
                                        ForEach(catalogGames, id: \.id) { game in
                                            HStack {
                                                Text(game.title)
                                                    .font(.headline)
                                                
                                                Spacer()
                                                
                                                Button {
                                                    addToLibrary(game: game)
                                                } label: {
                                                    Label("Add", systemImage: "plus.circle")
                                                        .labelStyle(.iconOnly)
                                                }
                                                .buttonStyle(PlainButtonStyle())
                                            }
                                            .padding(.vertical, GamesTheme.spacingXS)
                                            .padding(.horizontal, GamesTheme.spacingSM)
                                            .background(GamesTheme.cardBackground)
                                            .clipShape(GamesTheme.cardShape)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, GamesTheme.spacingLG)
                    }
                }
            }
            .navigationTitle("Games")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, prompt: "Search catalog")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingAddGame = true
                        GamesHaptics.impactMedium()
                    } label: {
                        Label("Add Game", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddGame) {
                NavigationStack {
                    AddGameView { game in
                        // Refresh the list after adding
                        Task {
                            await loadMyGames()
                        }
                    }
                }
            }
            .navigationDestination(item: $selectedGame) { game in
                GameDetailView(game: game)
            }
            .task(id: searchText) {
                // Debounce search with task id and cancellation
                try? await Task.sleep(for: .milliseconds(250))
                if !searchText.isEmpty {
                    await searchCatalog(query: searchText)
                } else {
                    catalogGames = []
                }
            }
            .task {
                await loadMyGames()
                #if DEBUG
                applyDebugLaunchArguments()
                #endif
            }
        }
    }

    #if DEBUG
    /// Simulator walkthrough helpers: `-debugOpenGame`, `-debugAddGame`, `-debugSearch <text>`.
    private func applyDebugLaunchArguments() {
        let args = CommandLine.arguments
        if args.contains("-debugOpenGame") { selectedGame = myGames.first?.game }
        if args.contains("-debugAddGame") { showingAddGame = true }
        if let i = args.firstIndex(of: "-debugSearch"), i + 1 < args.count { searchText = args[i + 1] }
    }
    #endif
    
    private func addToLibrary(game: Game) {
        Task {
            let uid = environment.authProvider.currentUserUid ?? "demo_user"
            do {
                try await environment.gameRepository.addToLibrary(uid: uid, gameId: game.id)
                GamesHaptics.success()
                // Refresh to show the added game
                await loadMyGames()
            } catch {
                print("Failed to add to library: \(error)")
                GamesHaptics.error()
            }
        }
    }
    
    private func loadMyGames() async {
        isLoading = true
        
        do {
            // Get "My Games" - union of library games and games from matches
            let myGamesList = try await environment.gameRepository.getMyGames(
                uid: environment.authProvider.currentUserUid ?? "demo_user",
                matchRepository: environment.matchRepository
            )
            
            let gameRecords = await calculateRecords(for: myGamesList)
            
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
            // Calculate real record from matches (B31 fix: not hard-coded mocks)
            let record = await calculateRecord(for: game)
            
            results.append(GameWithRecord(id: game.id, game: game, record: record))
        }
        
        return results.sorted { $0.game.title < $1.game.title }
    }
    
    private func calculateRecord(for game: Game) async -> String? {
        // B31 fix: Calculate real record from matches via matchRepository
        do {
            let matches = try await environment.matchRepository.getMatches(for: game.id)
            let uid = environment.authProvider.currentUserUid ?? "demo_user"
            
            // Calculate head-to-head record for this game
            let stats = calculateHeadToHeadStats(matches: matches, uid: uid, gameId: game.id)
            
            if stats.wins > 0 || stats.losses > 0 {
                return "\(stats.wins)-\(stats.losses)"
            }
            return nil
        } catch {
            print("Failed to calculate record: \(error)")
            return nil
        }
    }
    
    private func calculateHeadToHeadStats(matches: [Match], uid: String, gameId: String) -> (wins: Int, losses: Int) {
        var wins = 0
        var losses = 0
        
        for match in matches {
            guard match.gameId == gameId else { continue }
            
            // Check if user won (using result.winnerUids)
            if let winnerUids = match.result.winnerUids, winnerUids.contains(uid) {
                wins += 1
            } else if match.participantIds.contains(uid) && match.mode == .versus {
                // User participated in versus game but didn't win (loss)
                losses += 1
            }
        }
        
        return (wins, losses)
    }
    
    private func searchCatalog(query: String) async {
        guard query.count >= 2 else {
            catalogGames = []
            return
        }
        
        do {
            let results = try await environment.gameRepository.searchGames(query: query, limit: 10)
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
