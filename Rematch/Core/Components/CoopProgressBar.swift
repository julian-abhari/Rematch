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
                    Rectangle()
                        .fill(Color.gray.opacity(0.3))
                        .frame(height: 8)
                        .cornerRadius(4)
                    
                    // Progress fill
                    Rectangle()
                        .fill(progressGradient)
                        .frame(width: geometry.size.width * min(max(progress, 0), 1))
                        .cornerRadius(4)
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
    
    private var progressGradient: LinearGradient {
        LinearGradient(
            colors: [Color.green.opacity(0.6), Color.green],
            startPoint: .leading,
            endPoint: .trailing
        )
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
            return .green
        case 75..<100:
            return .blue
        case 50..<75:
            return .orange
        default:
            return .yellow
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
        mode: .coop,
        result: MatchResult(
            type: .progress,
            winnerUids: nil,
            progressPercent: 65,
            progressLabel: "Chapter 8 of 14"
        ),
        participantIds: ["user1", "user2"],
        participants: [],
        gameId: "stardew-valley",
        gameTitle: "Stardew Valley",
        playedAt: Date().addingTimeInterval(-86400 * 2),
        createdBy: "user1"
    )
    
    ProgressRow(match: match)
        .padding()
}
