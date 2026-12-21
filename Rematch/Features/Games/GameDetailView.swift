//
//  GameDetailView.swift
//  Rematch
//
//  Game detail view with house rules and match history
//

import SwiftUI

struct GameDetailView: View {
    let game: Game
    var matchRepository: MatchRepository?
    
    @State private var houseRules: String = ""
    @State private var isEditingHouseRules = false
    @State private var matches: [Match] = []
    @State private var isLoading = true
    @State private var vsRecord: (wins: Int, losses: Int) = (0, 0)
    @State private var coopRecord: (wins: Int, losses: Int) = (0, 0)
    @State private var latestProgress: String? = nil
    
    @Environment(\.dismiss) private var dismiss
    @StateObject private var appEnv = AppEnvironment(useInMemory: true)
    
    init(game: Game, matchRepository: MatchRepository? = nil) {
        self.game = game
        self.matchRepository = matchRepository
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Cover image placeholder
                ZStack {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(height: 150)
                        .cornerRadius(12)
                    
                    if game.coverPhotoPath != nil {
                        // Would load image here
                        Text("Cover Photo")
                            .foregroundColor(.secondary)
                    }
                }
                
                // Title and mode
                VStack(alignment: .leading, spacing: 8) {
                    Text(game.title)
                        .font(.title)
                        .fontWeight(.bold)
                    
                    HStack {
                        ModeBadge(mode: game.mode)
                        
                        Text(game.kind.displayName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                // Head-to-head record (versus mode)
                if game.mode == .versus {
                    VersusRecordView(record: vsRecord)
                }
                
                // Co-op record (co-op mode)
                if game.mode == .coop {
                    CoopRecordView(record: coopRecord, latestProgress: latestProgress)
                }
                
                // House rules section
                HouseRulesSection(
                    houseRules: $houseRules,
                    isEditing: $isEditingHouseRules,
                    onSave: { rules in
                        saveHouseRules(rules)
                    }
                )
                
                // Match history
                if !matches.isEmpty {
                    Text("Match History")
                        .font(.title3)
                        .fontWeight(.semibold)
                        .padding(.top, 8)
                    
                    ForEach(matches) { match in
                        MatchSummaryRow(match: match)
                            .padding(.vertical, 4)
                    }
                } else {
                    EmptyStateView(
                        title: "No matches yet",
                        message: "No matches recorded for this game"
                    )
                }
                
                // Co-op placeholder for Agent 3
                if game.mode == .coop {
                    CoopProgressPlaceholder()
                }
                
                // Bottom padding
                Color.clear.frame(height: 20)
            }
            .padding()
        }
        .navigationTitle("Game Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Log Match") {
                    // TODO: Navigate to new match sheet with this game pre-selected
                }
            }
        }
        .task {
            await loadData()
        }
    }
    
    private func loadData() async {
        isLoading = true
        
        // Load house rules from user's library
        if let uid = appEnv.authProvider.currentUserUid {
            do {
                let repo = appEnv.gameRepository
                houseRules = try await repo.getHouseRules(uid: uid, gameId: game.id) ?? ""
                
                // Check if in library
                let isInLibrary = try await repo.isInLibrary(uid: uid, gameId: game.id)
                if !isInLibrary {
                    // Add to library automatically
                    try await repo.addToLibrary(uid: uid, gameId: game.id)
                }
            } catch {
                print("Failed to load house rules: \(error)")
            }
        }
        
        // Load matches for this game (would use matchRepository in real implementation)
        if let repo = matchRepository {
            do {
                matches = try await repo.getMatches(for: appEnv.authProvider.currentUserUid ?? "", gameId: game.id)
                calculateStats()
            } catch {
                print("Failed to load matches: \(error)")
            }
        }
        
        isLoading = false
    }
    
    private func calculateStats() {
        var wins = 0
        var losses = 0
        var coopWins = 0
        var coopLosses = 0
        var latestProgressLabel: String? = nil
        
        for match in matches {
            switch match.result.type {
            case .win:
                if match.participantIds.contains(appEnv.authProvider.currentUserUid ?? "") {
                    wins += 1
                }
            case .draw:
                break
            case .coopWin:
                coopWins += 1
            case .coopLoss:
                coopLosses += 1
            case .progress:
                coopWins += 1 // Progress counts as win for co-op
                latestProgressLabel = match.result.progressLabel
            }
        }
        
        vsRecord = (wins, losses)
        coopRecord = (coopWins, coopLosses)
        latestProgress = latestProgressLabel
    }
    
    private func saveHouseRules(_ rules: String) {
        Task {
            if let uid = appEnv.authProvider.currentUserUid {
                do {
                    try await appEnv.gameRepository.updateHouseRules(
                        uid: uid,
                        gameId: game.id,
                        houseRules: rules.isEmpty ? nil : rules
                    )
                } catch {
                    print("Failed to save house rules: \(error)")
                }
            }
        }
    }
}

struct VersusRecordView: View {
    let record: (wins: Int, losses: Int)
    
    var body: some View {
        VStack(spacing: 8) {
            Text("Your Record")
                .font(.headline)
            
            HStack(spacing: 16) {
                VStack {
                    Text("\(record.wins)")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.green)
                    Text("Wins")
                        .font(.caption)
                }
                
                Divider()
                    .frame(height: 40)
                
                VStack {
                    Text("\(record.losses)")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.red)
                    Text("Losses")
                        .font(.caption)
                }
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(8)
    }
}

struct CoopRecordView: View {
    let record: (wins: Int, losses: Int)
    var latestProgress: String?
    
    var body: some View {
        VStack(spacing: 8) {
            Text("Team Record")
                .font(.headline)
            
            HStack(spacing: 16) {
                VStack {
                    Text("\(record.wins)")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.green)
                    Text("Wins")
                        .font(.caption)
                }
                
                Divider()
                    .frame(height: 40)
                
                VStack {
                    Text("\(record.losses)")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(.red)
                    Text("Losses")
                        .font(.caption)
                }
            }
            
            if let progress = latestProgress {
                Divider()
                
                Text("Latest Progress")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                
                Text(progress)
                    .font(.headline)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(Color.green.opacity(0.2))
                    .cornerRadius(8)
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(8)
    }
}

struct HouseRulesSection: View {
    @Binding var houseRules: String
    @Binding var isEditing: Bool
    let onSave: (String) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("House Rules")
                    .font(.title3)
                    .fontWeight(.semibold)
                
                Spacer()
                
                if !isEditing {
                    Button("Edit") {
                        isEditing = true
                    }
                }
            }
            
            if isEditing {
                TextField("Enter house rules...", text: $houseRules, axis: .vertical)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .frame(minHeight: 100)
                
                HStack {
                    Button("Cancel") {
                        isEditing = false
                    }
                    
                    Button("Save") {
                        onSave(houseRules)
                        isEditing = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                if houseRules.isEmpty {
                    Text("No house rules set")
                        .foregroundColor(.secondary)
                        .font(.subheadline)
                } else {
                    Text(houseRules)
                        .font(.body)
                }
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(8)
    }
}

struct MatchSummaryRow: View {
    let match: Match
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(match.result.type.displayName)
                    .font(.headline)
                
                if let desc = match.description {
                    Text(desc)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
            
            Text(match.playedAt, style: .date)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

extension MatchResult.Kind {
    var displayName: String {
        switch self {
        case .win: "Win"
        case .draw: "Draw"
        case .coopWin: "Co-op Win"
        case .coopLoss: "Co-op Loss"
        case .progress: "Progress"
        }
    }
}

struct CoopProgressPlaceholder: View {
    var body: some View {
        VStack(spacing: 12) {
            Divider()
            
            Text("Co-op Progress Tracking")
                .font(.headline)
            
            Text("Detailed session tracking and progress stats will be added in a future update.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .background(Color.blue.opacity(0.1))
        .cornerRadius(8)
    }
}

#Preview("Versus Game Detail") {
    NavigationStack {
        GameDetailView(
            game: Game(title: "Chess", kind: .board, mode: .versus, createdBy: "user1")
        )
    }
}

#Preview("Co-op Game Detail") {
    NavigationStack {
        GameDetailView(
            game: Game(title: "Stardew Valley", kind: .video, mode: .coop, createdBy: "user1")
        )
    }
}
