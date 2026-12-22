//
//  MatchesView.swift
//  Rematch
//
//  Matches history with filters (game, result type, tournament)
//

import SwiftUI

struct MatchesView: View {
    let environment: AppEnvironment
    var embedded = false
    @State private var allMatches: [Match] = []
    @State private var filteredMatches: [Match] = []
    @State private var friends: [User] = []
    @State private var isLoading = true
    
    // MARK: - Navigation
    @State private var showNewMatchSheet = false
    
    // Filter state
    @State private var selectedGameId: String? = nil
    @State private var selectedResultType: MatchFilter.ResultType? = nil
    @State private var selectedTournamentId: String? = nil
    
    // Available filter options
    @State private var availableGames: [Game] = []
    @State private var availableTournaments: [Tournament] = []
    
    var body: some View {
        OptionalNavigationStack(embedded: embedded) {
            VStack(spacing: 0) {
                // Filter bar
                filterBar
                
                Divider()
                
                // Matches list
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filteredMatches.isEmpty {
                    EmptyStateView(
                        title: noResultsTitle,
                        message: noResultsMessage,
                        actionLabel: "Clear Filters",
                        onAction: clearFilters
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredMatches, id: \.id) { match in
                                MatchRow(match: match, currentUid: environment.authProvider.currentUserUid ?? "", environment: environment, friends: friends)
                                    .padding(.horizontal)
                            }
                        }
                        .padding(.vertical)
                    }
                }
            }
            .navigationTitle("Matches")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Add") {
                        showNewMatchSheet = true
                    }
                }
            }
            .sheet(isPresented: $showNewMatchSheet) {
                NewMatchSheet(environment: environment)
            }
            .onAppear {
                loadMatches()
            }
            .onReceive(NotificationCenter.default.publisher(for: .matchesDidChange)) { _ in
                loadMatches()
            }
        }
    }
    
    // MARK: - Filter Bar
    
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Game filter
                Menu {
                    Section("Game") {
                        Button("All Games") {
                            selectedGameId = nil
                        }
                        
                        ForEach(availableGames.prefix(10), id: \.id) { game in
                            Button(game.title) {
                                selectedGameId = game.id == selectedGameId ? nil : game.id
                            }
                        }
                    }
                } label: {
                    filterChip(
                        title: selectedGameId != nil ? "Game" : "All Games",
                        isActive: selectedGameId != nil,
                        icon: "gamecontroller.fill"
                    )
                }
                
                // Result type filter
                Menu {
                    Section("Result") {
                        Button("All Results") {
                            selectedResultType = nil
                        }
                        
                        ForEach(MatchFilter.ResultType.allCases, id: \.self) { type in
                            Button(type.displayName) {
                                selectedResultType = selectedResultType == type ? nil : type
                            }
                        }
                    }
                } label: {
                    filterChip(
                        title: selectedResultType?.displayName ?? "Results",
                        isActive: selectedResultType != nil,
                        icon: "checkmark.circle.fill"
                    )
                }
                
                // Tournament filter (placeholder)
                Menu {
                    Section("Tournament") {
                        Button("All Tournaments") {
                            selectedTournamentId = nil
                        }
                        
                        // TODO(integration): Load actual tournaments from Agent 3
                        Text("// TODO(integration): Tournament list from Agent 3")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } label: {
                    filterChip(
                        title: "Tournaments",
                        isActive: selectedTournamentId != nil,
                        icon: "trophy.fill"
                    )
                }
                
                // Clear all filters button
                if hasActiveFilters {
                    Button("Clear All") {
                        clearFilters()
                    }
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(8)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }
    
    private func filterChip(title: String, isActive: Bool, icon: String) -> some View {
        HStack(spacing: 6) {
            if isActive {
                Image(systemName: icon)
                    .font(.caption)
            }
            
            Text(title)
                .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isActive ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1))
        .foregroundColor(isActive ? .accentColor : .secondary)
        .cornerRadius(8)
    }
    
    // MARK: - Data Loading
    
    private func loadMatches() {
        isLoading = true
        
        Task {
            guard let uid = environment.authProvider.currentUserUid else {
                isLoading = false
                return
            }
            
            do {
                // Load all matches for the user
                allMatches = try await environment.matchRepository.getMatches(for: uid)
                
                // Load available games (would come from GameRepository in production)
                // For now, use placeholder data
                availableGames = []
                
                applyFilters()
            } catch {
                print("Error loading matches: \(error)")
            }
            
            isLoading = false
        }
    }
    
    private func applyFilters() {
        var result = allMatches
        
        // Filter by game
        if let gameId = selectedGameId {
            result = result.filter { $0.gameId == gameId }
        }
        
        // Filter by result type
        if let resultType = selectedResultType {
            result = result.filter { matchesResultType($0.result, type: resultType) }
        }
        
        // Filter by tournament (placeholder - TODO(integration))
        if let tournamentId = selectedTournamentId {
            result = result.filter { $0.tournamentId == tournamentId }
        }
        
        // Sort by date (newest first)
        filteredMatches = result.sorted { $0.playedAt > $1.playedAt }
    }
    
    private func matchesResultType(_ matchResult: MatchResult, type: MatchFilter.ResultType) -> Bool {
        switch type {
        case .wins:
            return matchResult.type == .win || matchResult.type == .coopWin
        case .losses:
            return matchResult.type == .coopLoss
        case .draws:
            return matchResult.type == .draw
        case .progress:
            return matchResult.type == .progress
        }
    }
    
    // MARK: - Helpers
    
    private var hasActiveFilters: Bool {
        selectedGameId != nil || selectedResultType != nil || selectedTournamentId != nil
    }
    
    private var noResultsTitle: String {
        if allMatches.isEmpty {
            return "No Matches Yet"
        } else {
            return "No Matching Results"
        }
    }
    
    private var noResultsMessage: String {
        if allMatches.isEmpty {
            return "Log your first match to start keeping score!"
        } else {
            return "Try adjusting your filters"
        }
    }
    
    private func clearFilters() {
        selectedGameId = nil
        selectedResultType = nil
        selectedTournamentId = nil
    }
}

// MARK: - Match Filter Types

enum MatchFilter {
    enum ResultType: CaseIterable {
        case wins
        case losses
        case draws
        case progress
        
        var displayName: String {
            switch self {
            case .wins: return "Wins"
            case .losses: return "Losses"
            case .draws: return "Draws"
            case .progress: return "Progress"
            }
        }
    }
}

// MARK: - Preview

#Preview {
    MatchesView(environment: AppEnvironment(useInMemory: true))
}
