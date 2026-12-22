//
//  TournamentGameSelector.swift
//  Rematch
//
//  Thin wrapper for game selection in tournament creation
//  Acts as a protocol-based adapter until Agent 2's GamePicker is available
//

import Foundation
import SwiftUI
import Combine

/// Protocol for game selection - enables swapping implementations
protocol GameSelectorProtocol {
    /// Get all available games for selection
    func getAvailableGames() async throws -> [Game]
    
    /// Search games by title prefix
    func searchGames(query: String) async throws -> [Game]
    
    /// Get a game by ID
    func getGame(id: String) async throws -> Game?
}

/// In-memory game selector for tournament creation (placeholder until Agent 2's implementation)
final class TournamentGameSelector: GameSelectorProtocol {
    private var games: [String: Game] = [:]
    
    init() {
        seedGames()
    }
    
    private func seedGames() {
        // Seed with common games for tournament selection
        let sampleGames: [(String, GameKind, GameMode)] = [
            ("Chess", .board, .versus),
            ("Mario Kart 8", .video, .versus),
            ("Catan", .board, .versus),
            ("Stardew Valley", .video, .coop),
            ("Among Us", .video, .versus),
            ("Monopoly", .board, .versus),
            ("Overcooked 2", .video, .coop),
            ("Tetris", .video, .versus)
        ]
        
        for (title, kind, mode) in sampleGames {
            let game = Game(
                id: Game.slugId(from: title),
                title: title,
                kind: kind,
                mode: mode,
                createdBy: "seed"
            )
            games[game.id] = game
        }
    }
    
    func getAvailableGames() async throws -> [Game] {
        Array(games.values).sorted { $0.title < $1.title }
    }
    
    func searchGames(query: String) async throws -> [Game] {
        let lowercased = query.lowercased()
        return Array(games.values)
            .filter { $0.titleLower.hasPrefix(lowercased) }
            .sorted { $0.title < $1.title }
            .prefix(10)  // Limit to top 10 results
            .map { $0 }
    }
    
    func getGame(id: String) async throws -> Game? {
        games[id]
    }
}

/// SwiftUI component for game selection in tournament creation
struct TournamentGamePickerView: View {
    @ObservedObject var viewModel: TournamentCreateViewModel
    
    var body: some View {
        Section {
            ForEach(viewModel.selectedGames) { game in
                HStack {
                    Text(game.title)
                    Spacer()
                    Button(role: .destructive) {
                        viewModel.removeGame(game)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Brand.heart)
                    }
                }
            }
            
            if viewModel.selectedGames.isEmpty {
                EmptyStateView(
                    title: "No games selected",
                    message: "Add games to your tournament"
                )
            }
        } header: {
            Text("Games")
        } footer: {
            Button("Add Game") {
                viewModel.showGamePicker = true
            }
        }
    }
}

/// View model for tournament creation with game selection
final class TournamentCreateViewModel: ObservableObject {
    @Published var title: String = ""
    @Published var selectedParticipants: [String] = []  // User IDs
    @Published var selectedGames: [Game] = []
    @Published var scheduledDate: Date?
    @Published var recurrence: Recurrence = .none
    @Published var reminderTime: ReminderTime?
    @Published var showGamePicker: Bool = false
    
    private let gameSelector: TournamentGameSelector
    
    init(gameSelector: TournamentGameSelector = TournamentGameSelector()) {
        self.gameSelector = gameSelector
    }
    
    func addGame(_ game: Game) {
        guard !selectedGames.contains(where: { $0.id == game.id }) else { return }
        selectedGames.append(game)
    }
    
    func reset() {
        title = ""
        selectedParticipants = []
        selectedGames = []
        scheduledDate = nil
        recurrence = .none
        reminderTime = nil
    }
    
    func removeParticipant(_ uid: String) {
        selectedParticipants.removeAll { $0 == uid }
    }
    
    func removeGame(_ game: Game) {
        selectedGames.removeAll { $0.id == game.id }
    }
    
    func searchGames(query: String) async throws -> [Game] {
        try await gameSelector.searchGames(query: query)
    }
    
    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !selectedParticipants.isEmpty &&
        !selectedGames.isEmpty
    }
}
