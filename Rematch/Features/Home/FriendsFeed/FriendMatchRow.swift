//
//  FriendMatchRow.swift
//  Rematch
//
//  Row component for friend match feed
//

import SwiftUI

struct FriendMatchRow: View {
    let entry: FriendFeedEntry
    
    var body: some View {
        HStack(spacing: 12) {
            // Primary actor avatar
            DinoAvatarView(
                config: entry.primaryActorAvatar,
                expression: .happy,  // Default expression for friend matches
                size: .small
            )
            
            // Text description
            Text(formattedText)
                .font(.body)
                .lineLimit(2)
            
            Spacer()
        }
        .accessibilityLabel(formattedText)
    }
    
    private var formattedText: String {
        let action: String
        switch entry.match.result.type {
        case .win:
            if let secondary = entry.secondaryActorName {
                return "\(entry.primaryActorName) beat \(secondary)"
            }
            return "\(entry.primaryActorName) won"
        case .draw:
            if let secondary = entry.secondaryActorName {
                return "\(entry.primaryActorName) drew with \(secondary)"
            }
            return "\(entry.primaryActorName) drew"
        case .coopWin:
            return "\(entry.primaryActorName) and team won"
        case .coopLoss:
            return "\(entry.primaryActorName) and team lost"
        case .progress:
            if let label = CoopStats.formatProgressLabel(from: entry.match) {
                return "\(entry.primaryActorName): \(label)"
            }
            return "\(entry.primaryActorName) made progress"
        }
    }
}

#Preview("Friend Match Row - Win") {
    let avatar = AvatarConfig(
        species: .raptor,
        outfit: "casual",
        expression: .happy,
        colorway: "blue"
    )
    
    let match = Match(
        mode: .versus,
        result: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
        participantIds: ["user1", "user2"],
        participants: [],
        gameId: "chess",
        gameTitle: "Chess",
        playedAt: Date().addingTimeInterval(-3600 * 2),
        createdBy: "user1"
    )
    
    let entry = FriendFeedEntry(
        match: match,
        primaryActorName: "Shawn",
        primaryActorAvatar: avatar,
        secondaryActorName: "Alex"
    )
    
    FriendMatchRow(entry: entry)
        .padding()
}

#Preview("Friend Match Row - Draw") {
    let avatar = AvatarConfig(
        species: .triceratops,
        outfit: "casual",
        expression: .determined,
        colorway: "green"
    )
    
    let match = Match(
        mode: .versus,
        result: MatchResult(type: .draw, winnerUids: nil, progressPercent: nil, progressLabel: nil),
        participantIds: ["user1", "user2"],
        participants: [],
        gameId: "catan",
        gameTitle: "Catan",
        playedAt: Date().addingTimeInterval(-86400),
        createdBy: "user2"
    )
    
    let entry = FriendFeedEntry(
        match: match,
        primaryActorName: "Alex",
        primaryAvatarConfig: avatar,
        secondaryActorName: "Sam"
    )
    
    FriendMatchRow(entry: entry)
        .padding()
}
