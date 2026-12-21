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
            
            // Game checklist
            Section {
                ForEach(viewModel.tournament.gameIds, id: \.self) { gameId in
                    GameChecklistRow(
                        gameId: gameId,
                        isCovered: viewModel.tournament.coveredGameIds.contains(gameId),
                        onLogMatch: {
                            viewModel.logMatch(for: gameId)
                        }
                    )
                }
            } header: {
                Text("Progress: \(viewModel.tournament.coveredGameIds.count) of \(viewModel.tournament.gameIds.count) games completed")
            }
            
            // Scoreboard section
            if !viewModel.participantScores.isEmpty {
                Section("Scoreboard") {
                    ForEach(viewModel.participantScores, id: \.uid) { entry in
                        HStack {
                            Text(entry.name)
                            
                            Spacer()
                            
                            Text("\(entry.wins) wins")
                                .fontWeight(entry.isTop ? .bold : .regular)
                                .foregroundColor(entry.isTop ? .green : .secondary)
                        }
                        .accessibilityLabel("\(entry.name): \(entry.wins) wins, \(entry.isTop ? "leader" : "")")
                    }
                }
            }
            
            // Matches section
            Section("Matches") {
                if viewModel.matches.isEmpty {
                    Text("No matches yet")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(viewModel.matches) { match in
                        Text("\(match.gameTitle ?? "Unknown Game"): \(match.result.type.rawValue)")
                            .foregroundColor(.secondary)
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
                                    .foregroundColor(.secondary)
                            } else {
                                Text("Draw")
                                    .foregroundColor(.orange)
                            }
                            
                            Text(formatDate(entry.completedAt))
                                .foregroundColor(.secondary)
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
                .foregroundColor(.yellow)
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Tournament Complete!")
                    .font(.headline)
                
                if let winners = viewModel.tournament.history.last?.winnerUids, !winners.isEmpty {
                    Text("Winner: \(winners.joined(separator: ", "))")
                        .foregroundColor(.secondary)
                } else {
                    Text("Draw — rematch?")
                        .foregroundColor(.orange)
                }
            }
        }
        .padding(.vertical, 8)
        .background(Color.green.opacity(0.1))
        .cornerRadius(8)
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        return formatter.string(from: date)
    }
}

/// Game checklist row component
struct GameChecklistRow: View {
    let gameId: String
    let isCovered: Bool
    let onLogMatch: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isCovered ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundColor(isCovered ? .green : .gray)
            
            Text(gameId  // Would show actual game title with lookup
                .replacingOccurrences(of: "-", with: " ")
                .capitalized)
            
            Spacer()
            
            Button("Log Match") {
                onLogMatch()
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Log match for \(gameId.replacingOccurrences(of: "-", with: " ").capitalized)")
        }
    }
}

/// View model for tournament detail
final class TournamentDetailViewModel: ObservableObject {
    @Published var tournament: Tournament
    @Published var matches: [Match] = []
    @Published var participantScores: [(uid: String, name: String, wins: Int, isTop: Bool)] = []
    
    private let repository: TournamentRepository
    
    init(tournament: Tournament, repository: TournamentRepository) {
        self.tournament = tournament
        self.repository = repository
    }
    
    func startTournament() {
        // Would call repository.startTournament(id: tournament.id)
        tournament.status = .ongoing
        tournament.startedAt = Date()
    }
    
    func logMatch(for gameId: String) {
        // Would navigate to New Match sheet with tournament and game pre-selected
    }
    
    func loadMatches() async {
        // Would fetch matches for this tournament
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
