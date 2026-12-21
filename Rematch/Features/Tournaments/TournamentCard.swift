//
//  TournamentCard.swift
//  Rematch
//
//  Card component for tournament list items
//

import SwiftUI

struct TournamentCard: View {
    let tournament: Tournament
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Title and status badge
            HStack {
                Text(tournament.title)
                    .font(.headline)
                
                Spacer()
                
                statusBadge
            }
            
            // Game progress bar
            HStack(spacing: 8) {
                Text(progressText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Text("Games")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    // Background track
                    Rectangle()
                        .fill(Color.gray.opacity(0.3))
                        .frame(height: 6)
                        .cornerRadius(3)
                    
                    // Progress fill
                    Rectangle()
                        .fill(progressColor)
                        .frame(width: geometry.size.width * tournamentProgress)
                        .cornerRadius(3)
                }
            }
            .frame(height: 6)
            .accessibilityLabel("Progress: \(tournament.coveredGameIds.count) of \(tournament.gameIds.count) games completed")
            
            // Additional info (date, round, recurrence)
            if let scheduledDate = tournament.scheduledDate {
                HStack(spacing: 12) {
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text(formatDate(scheduledDate))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    if tournament.recurrence != .none {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Text(recurrenceDisplayName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    if tournament.round > 1 {
                        Text("Round \(tournament.round)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(12)
    }
    
    private var statusBadge: some View {
        Text(statusDisplayName)
            .font(.caption)
            .fontWeight(.semibold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(statusBadgeColor.opacity(0.2))
            .foregroundColor(statusBadgeColor)
            .cornerRadius(6)
    }
    
    private var statusDisplayName: String {
        switch tournament.status {
        case .upcoming:
            return "Upcoming"
        case .ongoing:
            return "Ongoing"
        case .completed:
            return "Completed"
        }
    }
    
    private var statusBadgeColor: Color {
        switch tournament.status {
        case .upcoming:
            return .orange
        case .ongoing:
            return .blue
        case .completed:
            return .green
        }
    }
    
    private var progressText: String {
        "\(tournament.coveredGameIds.count)/\(tournament.gameIds.count)"
    }
    
    private var tournamentProgress: Double {
        guard !tournament.gameIds.isEmpty else { return 0 }
        return Double(tournament.coveredGameIds.count) / Double(tournament.gameIds.count)
    }
    
    private var progressColor: Color {
        switch tournamentProgress {
        case 1.0:
            return .green
        case 0.6..<1.0:
            return .blue
        default:
            return .orange
        }
    }
    
    private var recurrenceDisplayName: String {
        switch tournament.recurrence {
        case .daily:
            return "Daily"
        case .weekly:
            return "Weekly"
        case .monthly:
            return "Monthly"
        case .none:
            return ""
        }
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }
}

#Preview("Tournament Card - Ongoing") {
    TournamentCard(tournament: Tournament(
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
    ))
    .padding()
}

#Preview("Tournament Card - Completed") {
    TournamentCard(tournament: Tournament(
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
    ))
    .padding()
}

#Preview("Tournament Card - Upcoming") {
    TournamentCard(tournament: Tournament(
        id: "tournament_003",
        participantIds: ["user1", "user2"],
        title: "Monthly Challenge",
        gameIds: ["chess", "catan", "monopoly", "tetris"],
        coveredGameIds: [],
        status: .upcoming,
        scheduledDate: Date().addingTimeInterval(86400 * 14),
        recurrence: .monthly,
        reminderTime: ReminderTime(hour: 20, minute: 0),
        round: 1,
        history: [],
        createdBy: "user1",
        createdAt: Date()
    ))
    .padding()
}
