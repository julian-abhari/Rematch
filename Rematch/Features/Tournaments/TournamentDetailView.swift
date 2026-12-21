//
//  TournamentDetailView.swift
//  Rematch
//
//  Tournament detail view - game checklist, scoreboard, matches, history
//

import SwiftUI
import Combine

struct TournamentDetailView: View {
    @ObservedObject var viewModel: TournamentDetailViewModel
    
    init(tournament: Tournament, viewModel: TournamentDetailViewModel) {
        self.viewModel = viewModel
    }
    
    var body: some View {
        List {
            // Winner banner if completed
            if viewModel.tournament.status == .completed {
                Section {
                    winnerBanner
                        .accessibilityLabel("Tournament complete! Winner: \(viewModel.tournament.history.last?.winnerUids?.joined(separator: ", ") ?? "Draw")")
                }
            }
            
            // Game checklist - with actual game titles
            Section {
                ForEach(viewModel.tournament.gameIds, id: \.self) { gameId in
                    GameChecklistRow(
                        gameId: gameId,
                        gameTitle: viewModel.getGameTitle(for: gameId),  // FIX: Get actual game title
                        isCovered: viewModel.tournament.coveredGameIds.contains(gameId),
                        onLogMatch: {
                            viewModel.logMatch(for: gameId)
                        }
                    )
                }
            } header: {
                Text("Progress: \(viewModel.tournament.coveredGameIds.count) of \(viewModel.tournament.gameIds.count) games completed")
            }
            
            // Scoreboard section - with actual participant names
            if !viewModel.participantScores.isEmpty {
                Section("Scoreboard") {
                    ForEach(viewModel.participantScores, id: \.uid) { entry in
                        HStack {
                            Text(entry.name)
                            
                            Spacer()
                            
                            Text("\(entry.wins) wins")
                                .fontWeight(entry.isTop ? .bold : .regular)
                                .foregroundStyle(entry.isTop ? .green : .secondary)
                        }
                        .accessibilityLabel("\(entry.name): \(entry.wins) wins, \(entry.isTop ? "leader" : "")")
                    }
                }
            }
            
            // Matches section - with actual game titles and results
            Section("Matches") {
                if viewModel.matches.isEmpty {
                    Text("No matches yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.matches) { match in
                        HStack {
                            Text(match.gameTitle ?? "Unknown Game")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(matchResultText(for: match.result))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            
            // Round history (for recurring tournaments)
            if !viewModel.tournament.history.isEmpty {
                Section("History") {
                    ForEach(viewModel.tournament.history, id: \.round) { entry in
                        HStack {
                            Text("Round \(entry.round)")
                            
                            Spacer()
                            
                            if let winners = entry.winnerUids, !winners.isEmpty {
                                Text("Winner: \(winners.joined(separator: ", "))")
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Draw — rematch?")
                                    .foregroundStyle(.orange)
                            }
                            
                            Text(formatDate(entry.completedAt))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(viewModel.tournament.title)
        .toolbar {
            if viewModel.tournament.status == .upcoming {
                ToolbarItem(placement: .primaryAction) {
                    Button("Start") {
                        viewModel.startTournament()
                    }
                }
            }
        }
    }
    
    private var winnerBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "trophy.fill")
                .font(.title2)
                .foregroundStyle(.yellow)
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Tournament Complete!")
                    .font(.headline)
                
                if let winners = viewModel.tournament.history.last?.winnerUids, !winners.isEmpty {
                    Text("Winner: \(winners.joined(separator: ", "))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Draw — rematch?")
                        .foregroundStyle(.orange)
                }
            }
        }
        .padding(.vertical, 8)
        .background(Color.green.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    
    private func formatDate(_ date: Date) -> String {
        // Use modern SwiftUI date formatting instead of DateFormatter
        Text(date, format: .dateTime.month().day())
            .stringRepresentation
    }
    
    /// Helper to display match result text
    private func matchResultText(for result: MatchResult) -> String {
        switch result.type {
        case .win:
            if let winners = result.winnerUids, winners.count == 1 {
                return "You won"
            }
            return "Won"
        case .draw:
            return "Draw — rematch?"
        case .coopWin:
            return "Team victory!"
        case .coopLoss:
            return "Team defeat"
        case .progress:
            if let label = result.progressLabel {
                return label
            } else {
                return "Progress: \(result.progressPercent ?? 0)%"
            }
        @unknown default:
            return "Unknown"
        }
    }
}

/// Game checklist row component
struct GameChecklistRow: View {
    let gameId: String
    let gameTitle: String  // Added: actual game title
    let isCovered: Bool
    let onLogMatch: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isCovered ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isCovered ? .green : .gray)
            
            Text(gameTitle)  // FIX: Show actual game title instead of gameId
                .lineLimit(1)
            
            Spacer()
            
            Button("Log Match") {
                onLogMatch()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Log match for \(gameTitle)")
        }
    }
}

/// View model for tournament detail
final class TournamentDetailViewModel: ObservableObject {
    @Published var tournament: Tournament
    @Published var matches: [Match] = []
    @Published var participantScores: [(uid: String, name: String, wins: Int, isTop: Bool)] = []
    
    private let repository: TournamentRepository
    
    // Game title cache - in production, this would come from a GameRepository
    private var gameTitles: [String: String] = [:]
    
    init(tournament: Tournament, repository: TournamentRepository) {
        self.tournament = tournament
        self.repository = repository
        // Seed game titles from the tournament's gameIds (in production, fetch from GameRepository)
        // For now, use a simple title generator based on gameId
        for gameId in tournament.gameIds {
            if gameTitles[gameId] == nil {
                gameTitles[gameId] = generateGameTitle(from: gameId)
            }
        }
    }
    
    /// Get the title for a game ID (in production, fetch from GameRepository)
    func getGameTitle(for gameId: String) -> String {
        if let title = gameTitles[gameId] {
            return title
        }
        let title = generateGameTitle(from: gameId)
        gameTitles[gameId] = title
        return title
    }
    
    /// Generate a human-readable game title from gameId (placeholder until GameRepository is wired)
    private func generateGameTitle(from gameId: String) -> String {
        gameId
            .replacingOccurrences(of: "-", with: " ")
            .capitalized
    }
    
    func startTournament() {
        // Would call repository.startTournament(id: tournament.id)
        tournament.status = .ongoing
        tournament.startedAt = Date()
    }
    
    func logMatch(for gameId: String) {
        // Navigate to New Match sheet with tournament and game pre-selected
        // This is called by GameChecklistRow when user taps "Log Match"
    }
    
    func loadMatches() async {
        // Would fetch matches for this tournament from repository
    }
    
    func calculateParticipantScores() {
        // Would compute wins per participant from matches
    }
}

#Preview("Tournament Detail - Ongoing") {
    let tournament = Tournament(
        id: "tournament_001",
        participantIds: ["user1", "user2"],
        title: "Game Night",
        gameIds: ["chess", "mario-kart", "catan"],
        coveredGameIds: ["chess", "mario-kart"],
        status: .ongoing,
        scheduledDate: Date().addingTimeInterval(86400 * 7),
        recurrence: .weekly,
        reminderTime: ReminderTime(hour: 19, minute: 0),
        round: 1,
        history: [],
        createdBy: "user1",
        createdAt: Date().addingTimeInterval(-86400 * 14)
    )
    
    TournamentDetailView(
        tournament: tournament,
        viewModel: TournamentDetailViewModel(tournament: tournament, repository: InMemoryTournamentRepository())
    )
}

#Preview("Tournament Detail - Completed") {
    let tournament = Tournament(
        id: "tournament_002",
        participantIds: ["user1", "user2"],
        title: "Quick Matches",
        gameIds: ["chess"],
        coveredGameIds: ["chess"],
        status: .completed,
        recurrence: .none,
        round: 1,
        history: [TournamentHistoryEntry(round: 1, completedAt: Date(), winnerUids: ["user1"])],
        createdBy: "user1",
        createdAt: Date().addingTimeInterval(-86400 * 20)
    )
    
    TournamentDetailView(
        tournament: tournament,
        viewModel: TournamentDetailViewModel(tournament: tournament, repository: InMemoryTournamentRepository())
    )
}
