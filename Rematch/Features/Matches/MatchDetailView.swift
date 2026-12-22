//
//  MatchDetailView.swift
//  Rematch
//
//  Match detail view with result-based avatar expressions (M2)
//

import SwiftUI

struct MatchDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let match: Match
    let environment: AppEnvironment
    let friends: [User]  // Injected friends list to resolve participant names
    
    @State private var showingEditSheet = false
    @State private var showingDeleteConfirm = false
    @State private var isDeleting = false
    @State private var errorMessage: String?
    
    // Current user uid for permission checks
    private var myUid: String { environment.authProvider.currentUserUid ?? "" }
    
    // Helper to resolve participant name from uid using injected friends list
    private func getParticipantName(_ uid: String) -> String {
        friends.first(where: { $0.id == uid })?.displayName ?? String(uid.prefix(8))
    }
    
    // Check if current user is a participant (can edit/delete)
    private var canEdit: Bool {
        match.participantIds.contains(myUid)
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Result-based avatar expressions
                resultAvatarSection
                
                // Match info
                matchInfoSection
                
                // Description
                if let description = match.description {
                    SectionView(title: "Note") {
                        Text(description)
                            .foregroundColor(.secondary)
                    }
                }
                
                // Game info
                if let gameTitle = match.gameTitle {
                    SectionView(title: "Game") {
                        HStack {
                            Text(gameTitle)
                                .fontWeight(.medium)
                            if match.mode == .coop {
                                Text("Co-op")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.green.opacity(0.2))
                                    .foregroundColor(.green)
                                    .cornerRadius(6)
                            } else {
                                Text("Versus")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.blue.opacity(0.2))
                                    .foregroundColor(.blue)
                                    .cornerRadius(6)
                            }
                        }
                    }
                }
                
                // Scores (for versus mode)
                if match.mode == .versus {
                    scoresSection
                }
                
                // Progress info (for co-op progress mode)
                if match.mode == .coop && match.result.type == .progress {
                    progressSection
                }
                
                // Timestamp
                SectionView(title: "When") {
                    Text(formatDate(match.playedAt))
                        .foregroundColor(.secondary)
                }
                
                // Action buttons (only for participants)
                if canEdit {
                    HStack(spacing: 16) {
                        Button("Edit") {
                            showingEditSheet = true
                        }
                        .font(.headline)
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Color.accentColor.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        
                        Button("Delete", role: .destructive) {
                            showingDeleteConfirm = true
                        }
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .tint(.red)
                        .buttonStyle(.bordered)
                    }
                }
                
                if let errorMessage = errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding()
                }
            }
            .padding()
        }
        .navigationTitle("Match Detail")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Done") {
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $showingEditSheet) {
            // Reuse NewMatchSheet in editing mode
            NewMatchSheet(environment: environment, editing: match)
        }
        .confirmationDialog("Delete Match?", isPresented: $showingDeleteConfirm) {
            Button("Delete", role: .destructive) {
                Task { await deleteMatch() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This match will be permanently deleted.")
        }
    }
    
    // MARK: - Result Avatar Section
    
    private var resultAvatarSection: some View {
        VStack(spacing: 16) {
            // Main result avatar (winner or both for co-op)
            if match.mode == .versus {
                HStack(spacing: 20) {
                    // My avatar with result-based expression (winner smug, loser shocked)
                    let myExpression: DinoExpression = {
                        if let winnerUids = match.result.winnerUids,
                           winnerUids.contains(myUid) {
                            return .smug  // Winner smug
                        } else {
                            return .shocked  // Loser shocked
                        }
                    }()
                    
                    DinoAvatarView(config: AvatarConfig(), expression: myExpression, size: 80)
                    
                    Text(resultDisplayName)
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    // Opponent avatar with opposite expression
                    if let opponentUid = match.participantIds.first(where: { $0 != myUid }) {
                        let opponentExpression: DinoExpression = {
                            if let winnerUids = match.result.winnerUids,
                               winnerUids.contains(opponentUid) {
                                return .smug  // Winner smug
                            } else {
                                return .shocked  // Loser shocked
                            }
                        }()
                        
                        DinoAvatarView(config: AvatarConfig(), expression: opponentExpression, size: 60)
                    }
                }
            } else {
                // Co-op mode
                VStack(spacing: 12) {
                    HStack(spacing: 20) {
                        DinoAvatarView(config: AvatarConfig(), expression: coopAvatarExpression, size: 60)
                        DinoAvatarView(config: AvatarConfig(), expression: coopAvatarExpression, size: 60)
                    }
                    
                    Text(resultDisplayName)
                        .font(.title2)
                        .fontWeight(.bold)
                }
            }
        }
        .padding()
        .background(resultBackgroundColor.opacity(0.2))
        .cornerRadius(16)
    }
    
    // MARK: - Match Info Section
    
    private var matchInfoSection: some View {
        SectionView(title: "Participants") {
            ForEach(match.participants, id: \.uid) { participant in
                HStack {
                    // In a real implementation, resolve user from repository to get avatar
                    // For now, use placeholder - would need friends list injected
                    DinoAvatarView(config: AvatarConfig(), size: 40)
                    
                    // Show participant name (resolved from friends list)
                    let displayName = getParticipantName(participant.uid)
                    
                    Text(displayName)
                        .font(.subheadline)
                    Spacer()
                    
                    // Score if available
                    if let score = participant.score {
                        Text("\(Int(score))")
                            .fontWeight(.bold)
                    }
                }
            }
        }
    }
    
    // MARK: - Scores Section
    
    private var scoresSection: some View {
        SectionView(title: "Scores") {
            ForEach(match.participants, id: \.uid) { participant in
                HStack {
                    DinoAvatarView(config: AvatarConfig(), size: 30)
                    Text(getParticipantName(participant.uid))
                        .font(.subheadline)
                    Spacer()
                    if let score = participant.score {
                        Text("\(Int(score))")
                            .fontWeight(.bold)
                    }
                }
            }
        }
    }
    
    // MARK: - Progress Section
    
    private var progressSection: some View {
        SectionView(title: "Progress") {
            VStack(alignment: .leading, spacing: 8) {
                if let percent = match.result.progressPercent {
                    HStack {
                        Text("Completion")
                        Spacer()
                        Text("\(percent)%")
                            .fontWeight(.bold)
                    }
                    
                    ProgressView(value: Double(percent), total: 100)
                        .progressViewStyle(LinearProgressViewStyle(tint: .accentColor))
                }
                
                if let label = match.result.progressLabel {
                    Text(label)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
        }
    }
    
    // MARK: - Helper Methods
    
    private var resultDisplayName: String {
        switch match.result.type {
        case .win:
            if let winnerUids = match.result.winnerUids,
               winnerUids.contains(match.participantIds.first ?? "") {
                return "You Won!"
            } else {
                return "They Won"
            }
        case .draw:
            return "It's a Draw!"
        case .coopWin:
            return "We Won!"
        case .coopLoss:
            return "We Lost"
        case .progress:
            return "Progress Made"
        }
    }
    
    private var resultBackgroundColor: Color {
        switch match.result.type {
        case .win, .coopWin:
            return .green
        case .draw:
            return .orange
        case .coopLoss:
            return .red
        case .progress:
            return .blue
        }
    }
    
    private var coopAvatarExpression: DinoExpression {
        switch match.result.type {
        case .coopWin:
            return .happy
        case .coopLoss:
            return .sad
        case .progress:
            return .determined
        default:
            return .happy
        }
    }
    
    private func getWinnerAvatar() -> String {
        // Placeholder - in real app would get from participant
        match.participantIds.first ?? ""
    }
    
    private func getLoserUid() -> String? {
        guard let winnerUids = match.result.winnerUids else { return nil }
        return match.participantIds.first { !winnerUids.contains($0) }
    }
    
    private func getLoserAvatar() -> String {
        getLoserUid() ?? ""
    }
    
    private func getParticipantAvatar(_ participant: Participant) -> String {
        participant.uid
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    
    // MARK: - Delete
    
    private func deleteMatch() async {
        guard canEdit else {
            errorMessage = "Only participants can delete this match"
            return
        }
        
        isDeleting = true
        defer { isDeleting = false }
        
        do {
            // Call repository to delete the match
            try await environment.matchRepository.deleteMatch(id: match.id)
            
            // Success - dismiss with haptic
            Haptics.success()
            dismiss()
        } catch {
            errorMessage = "Failed to delete match: \(error.localizedDescription)"
        }
    }
}

// MARK: - Section View Helper

struct SectionView<T: View>: View {
    let title: String
    @ViewBuilder let content: () -> T
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            
            content()
        }
    }
}

// MARK: - Preview

#Preview("Win") {
    let friends: [User] = [
        User(id: "user_raptor_001", displayName: "Raptor Player", userTag: "raptor#0001", avatar: AvatarConfig(), friendIds: []),
        User(id: "user_tricera_002", displayName: "Tricera Friend", userTag: "tricera#0002", avatar: AvatarConfig(), friendIds: [])
    ]
    
    MatchDetailView(
        match: Match(
            id: "match1",
            participantIds: ["user_raptor_001", "user_tricera_002"],
            participants: [
                Participant(uid: "user_raptor_001", score: 10),
                Participant(uid: "user_tricera_002", score: 5)
            ],
            gameId: "chess",
            gameTitle: "Chess",
            mode: .versus,
            result: MatchResult(
                type: .win,
                winnerUids: ["user_raptor_001"],
                progressPercent: nil,
                progressLabel: nil
            ),
            description: "Total extinction!",
            media: [],
            playedAt: Date(),
            createdBy: "user_raptor_001",
            createdAt: Date(),
            updatedAt: Date()
        ),
        environment: AppEnvironment(useInMemory: true),
        friends: friends
    )
}

#Preview("Co-op Progress") {
    MatchDetailView(
        match: Match(
            id: "match2",
            participantIds: ["user_raptor_001", "user_tricera_002"],
            participants: [
                Participant(uid: "user_raptor_001", score: nil),
                Participant(uid: "user_tricera_002", score: nil)
            ],
            gameId: "portal2",
            gameTitle: "Portal 2",
            mode: .coop,
            result: MatchResult(
                type: .progress,
                winnerUids: nil,
                progressPercent: 75,
                progressLabel: "Chapter 5 of 8"
            ),
            description: nil,
            media: [],
            playedAt: Date(),
            createdBy: "user_raptor_001",
            createdAt: Date(),
            updatedAt: Date()
        ),
        environment: AppEnvironment(useInMemory: true),
        friends: []
    )
}
