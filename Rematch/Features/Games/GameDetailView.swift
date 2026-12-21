//
//  GameDetailView.swift
//  Rematch
//
//  Game detail view with house rules, match history, and "Log Match" action
//

import SwiftUI

struct GameDetailView: View {
    let game: Game
    var matchRepository: MatchRepository?
    
    @EnvironmentObject var environment: AppEnvironment
    
    @State private var houseRules: String = ""
    @State private var isEditingHouseRules = false
    @State private var matches: [Match] = []
    @State private var isLoading = true
    @State private var vsRecord: (wins: Int, losses: Int) = (0, 0)
    @State private var coopRecord: (wins: Int, losses: Int) = (0, 0)
    @State private var latestProgress: String? = nil
    
    @Environment(\.dismiss) private var dismiss
    @State private var showNewMatchSheet = false
    
    init(game: Game, matchRepository: MatchRepository? = nil) {
        self.game = game
        self.matchRepository = matchRepository
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GamesTheme.spacingLG) {
                // Cover image with MediaThumb component
                if let coverPath = game.coverPhotoPath {
                    MediaThumb(
                        path: coverPath,
                        type: .photo,
                        size: CGSize(width: UIScreen.main.bounds.width - GamesTheme.spacingLG * 2, height: 180)
                    )
                } else {
                    // Placeholder with proper styling
                    Rectangle()
                        .fill(GamesTheme.cardBackground)
                        .frame(width: UIScreen.main.bounds.width - GamesTheme.spacingLG * 2, height: 180)
                        .clipShape(GamesTheme.cardShape)
                        .overlay {
                            Image(systemName: "photo")
                                .font(.title2)
                                .foregroundColor(.secondary)
                        }
                }
                
                // Title and mode
                VStack(alignment: .leading, spacing: GamesTheme.spacingSM) {
                    Text(game.title)
                        .font(GamesTheme.titleStyle())
                    
                    HStack {
                        Text(game.mode.displayName)
                            .rematchModeBadge(mode: game.mode)
                        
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
                        .padding(.top, GamesTheme.spacingSM)
                    
                    ForEach(matches) { match in
                        MatchSummaryRow(match: match)
                            .padding(.vertical, GamesTheme.spacingXS)
                    }
                } else {
                    ContentUnavailableView(
                        "No Matches Yet",
                        systemImage: "list.bullet.clipboard",
                        description: Text("Log your first match for \(game.title)")
                    )
                }
                
                // Bottom padding
                Color.clear.frame(height: GamesTheme.spacingXL * 2)
            }
            .padding(.horizontal, GamesTheme.spacingLG)
        }
        .navigationTitle(game.title)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showNewMatchSheet = true
                    GamesHaptics.impactMedium()
                } label: {
                    Label("Log Match", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showNewMatchSheet) {
            NavigationStack {
                NewMatchSheet(
                    environment: environment,
                    selectedGameId: game.id,
                    selectedGameTitle: game.title
                )
            }
        }
        .task {
            await loadData()
        }
    }
    
    private func loadData() async {
        isLoading = true
        
        let uid = environment.authProvider.currentUserUid ?? "demo_user"
        
        // Load house rules from user's library
        do {
            houseRules = try await environment.gameRepository.getHouseRules(uid: uid, gameId: game.id) ?? ""
        } catch {
            print("Failed to load house rules: \(error)")
        }
        
        // Load matches for this game using the injected matchRepository or environment's
        let repo = matchRepository ?? environment.matchRepository
        do {
            matches = try await repo.getMatches(for: uid, gameId: game.id)
            calculateStats()
        } catch {
            print("Failed to load matches: \(error)")
        }
        
        isLoading = false
    }
    
    private func calculateStats() {
        var wins = 0
        var losses = 0
        var coopWins = 0
        var coopLosses = 0
        var latestProgressLabel: String? = nil
        
        let uid = environment.authProvider.currentUserUid ?? "demo_user"
        
        for match in matches {
            guard match.gameId == game.id else { continue }
            
            switch match.result.type {
            case .win:
                // Check if user won using winnerUids (correct logic)
                if let winnerUids = match.result.winnerUids, winnerUids.contains(uid) {
                    wins += 1
                } else if match.participantIds.contains(uid) && match.mode == .versus {
                    // User participated but didn't win (loss)
                    losses += 1
                }
            case .draw:
                break
            case .coopWin:
                coopWins += 1
            case .coopLoss:
                coopLosses += 1
            case .progress:
                coopWins += 1 // Progress counts as win for co-op stats
                latestProgressLabel = match.result.progressLabel
            }
        }
        
        vsRecord = (wins, losses)
        coopRecord = (coopWins, coopLosses)
        latestProgress = latestProgressLabel
    }
    
    private func saveHouseRules(_ rules: String) {
        Task {
            let uid = environment.authProvider.currentUserUid ?? "demo_user"
            do {
                try await environment.gameRepository.updateHouseRules(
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
