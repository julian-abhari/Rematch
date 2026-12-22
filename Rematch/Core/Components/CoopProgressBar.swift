//
//  CoopProgressBar.swift
//  Rematch
//
//  Co-op progress bar component for displaying game progress
//

import SwiftUI

/// Progress bar for co-op games showing completion percentage
struct CoopProgressBar: View {
    let progress: Double  // 0.0 to 1.0
    var showLabel: Bool = true
    
    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    // Background track
                    Capsule()
                        .fill(Color(.tertiarySystemFill))
                        .frame(height: 8)
                    
                    // Progress fill
                    Capsule()
                        .fill(progress >= 1 ? Brand.gold : Brand.forest)
                        .frame(width: geometry.size.width * min(max(progress, 0), 1))
                }
            }
            .frame(height: 8)
            
            if showLabel {
                Text("\(Int(progress * 100))%")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
    
}

/// Progress row component showing a single progress entry
struct ProgressRow: View {
    let match: Match
    
    var body: some View {
        HStack(spacing: 12) {
            // Progress indicator
            if let percent = CoopStats.progressValue(from: match) {
                Circle()
                    .fill(progressColor(for: percent))
                    .frame(width: 12, height: 12)
            } else {
                Circle()
                    .fill(Color.gray.opacity(0.5))
                    .frame(width: 12, height: 12)
            }
            
            // Progress label
            VStack(alignment: .leading, spacing: 2) {
                if let label = CoopStats.formatProgressLabel(from: match) {
                    Text(label)
                        .font(.body)
                } else if let description = match.description {
                    Text(description)
                        .font(.body)
                } else {
                    Text("Progress updated")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                
                // Date
                Text(formatDate(match.playedAt))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
        .padding(.vertical, 4)
    }
    
    private func progressColor(for percent: Int) -> Color {
        switch percent {
        case 100:
            return Brand.gold
        case 75..<100:
            return Brand.forest
        case 50..<75:
            return Brand.shield
        default:
            return Color(.systemGray3)
        }
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

#Preview("Progress Bar") {
    VStack(spacing: 20) {
        CoopProgressBar(progress: 0.75, showLabel: true)
        CoopProgressBar(progress: 0.42, showLabel: true)
        CoopProgressBar(progress: 1.0, showLabel: true)
    }
    .padding()
}

#Preview("Progress Row") {
    let match = Match(
        participantIds: ["user1", "user2"],
        participants: [],
        gameId: "stardew-valley",
        gameTitle: "Stardew Valley",
        mode: .coop,
        result: MatchResult(
            type: .progress,
            winnerUids: nil,
            progressPercent: 65,
            progressLabel: "Chapter 8 of 14"
        ),
        playedAt: Date().addingTimeInterval(-86400 * 2),
        createdBy: "user1"
    )
    
    ProgressRow(match: match)
        .padding()
}
