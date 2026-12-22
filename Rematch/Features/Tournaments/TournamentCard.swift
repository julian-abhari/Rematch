//
//  TournamentCard.swift
//  Rematch
//
//  Card component for tournament list items
//

import SwiftUI

struct TournamentCard: View {
    let tournament: Tournament
    var showsChevron = false
    @Environment(\.dynamicTypeSize) private var typeSize
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tournament.title).font(.headline)
                    statusBadge
                    gamesText
                    recurrenceLabel
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(tournament.title).font(.headline)
                    Spacer(minLength: 8)
                    statusBadge
                }
                HStack {
                    gamesText
                    Spacer()
                    recurrenceLabel
                }
            }
            
            TournamentProgressBar(
                covered: tournament.coveredGameIds.count,
                total: tournament.gameIds.count,
                tint: tournament.status == .completed ? Brand.gold : Color.accentColor
            )
            
            // Completed tournaments (incl. unscheduled Quick Matches) show when they finished.
            if tournament.status == .completed, let done = tournament.completedAt ?? tournament.history.last?.completedAt {
                HStack(spacing: 6) { Image(systemName: "checkmark.circle").accessibilityHidden(true); Text("Completed \(done.formatted(.dateTime.month().day().year()))") }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if let date = tournament.scheduledDate {
                HStack(spacing: 6) { Image(systemName: "calendar").accessibilityHidden(true); Text(date.formatted(.dateTime.month().day().year())) }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(16)
        .padding(.trailing, showsChevron ? 22 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .trailing) {
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 14)
                    .accessibilityHidden(true)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Radius.lg.rawValue, style: .continuous))
        .accessibilityElement(children: .combine)
    }
    
    private var gamesText: some View {
        Text("\(tournament.coveredGameIds.count)/\(tournament.gameIds.count) games")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
    }
    
    @ViewBuilder private var recurrenceLabel: some View {
        if tournament.recurrence != .none {
            HStack(spacing: 6) { Image(systemName: "arrow.triangle.2.circlepath").accessibilityHidden(true); Text(recurrenceName) }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
    
    private var statusBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: statusSymbol)
            Text(statusName)
        }
            .font(.caption.weight(.semibold))
            .foregroundStyle(statusColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(statusColor.opacity(0.15), in: Capsule())
            .fixedSize()
    }
    
    private var statusName: String {
        switch tournament.status {
        case .upcoming: "Upcoming"
        case .ongoing: "Ongoing"
        case .completed: "Completed"
        }
    }
    
    private var statusSymbol: String {
        switch tournament.status {
        case .upcoming: "clock"
        case .ongoing: "play.fill"
        case .completed: "checkmark.seal.fill"
        }
    }
    
    private var statusColor: Color {
        switch tournament.status {
        case .upcoming: Brand.shield
        case .ongoing: Brand.forest
        case .completed: Brand.goldText
        }
    }
    
    private var recurrenceName: String {
        switch tournament.recurrence {
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .none: ""
        }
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
