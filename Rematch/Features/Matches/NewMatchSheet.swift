//
//  NewMatchSheet.swift
//  Rematch
//
//  New Match sheet for creating matches (M2)
//

import SwiftUI
import Foundation

struct NewMatchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let environment: AppEnvironment
    
    // Current user uid (computed to handle optional safely)
    private var myUid: String {
        environment.authProvider.currentUserUid ?? ""
    }
    
    @State private var selectedFriend: User?
    @State private var mode: GameMode = .versus
    @State private var resultType: MatchResult.Kind = .win
    @State private var winnerUids: [String] = []
    @State private var progressPercent: Int = 50
    @State private var progressLabel: String = ""
    @State private var scoreMe: Double = 0
    @State private var scoreFriend: Double = 0
    @State private var descriptionText: String = ""
    @State private var playedAt: Date = Date()
    
    // Placeholders for Agent 2/3 features
    @State private var showGamePicker = false
    @State private var selectedGameId: String? = nil
    @State private var selectedGameTitle: String? = nil
    @State private var showMediaPicker = false
    @State private var mediaPaths: [String] = []
    @State private var showTournamentToggle = false
    @State private var selectedTournamentId: String? = nil
    
    @State private var friends: [User] = []
    @State private var isLoadingFriends = true
    @State private var errorMessage: String?
    
    // Save state to prevent double-tap
    @State private var isSaving = false
    @State private var savedCount = 0
    
    // Editing mode (optional)
    let editingMatch: Match?
    
    init(environment: AppEnvironment, editing match: Match? = nil) {
        self.environment = environment
        self.editingMatch = match
    }
    
    var body: some View {
        NavigationStack {
            Form {
                // Participants Section - Friend picker with avatar chips
                Section("Participants") {
                    Text("Me").fontWeight(.medium)
                    
                    if friends.isEmpty && !isLoadingFriends {
                        Text("No friends yet. Add a friend first!")
                            .foregroundColor(.secondary)
                    } else {
                        // Horizontal scroll of friend avatar chips
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(friends) { friend in
                                    FriendChip(
                                        friend: friend,
                                        isSelected: selectedFriend?.id == friend.id
                                    ) {
                                        withAnimation(.snappy) {
                                            if selectedFriend?.id == friend.id {
                                                selectedFriend = nil
                                            } else {
                                                selectedFriend = friend
                                                // Default winner to me in versus mode
                                                if mode == .versus && resultType == .win {
                                                    winnerUids = [environment.authProvider.currentUserUid ?? ""]
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                }
                
                // Game Section (Agent 2 placeholder)
                Section("Game") {
                    if let title = selectedGameTitle {
                        HStack {
                            Text(title)
                                .fontWeight(.medium)
                            Spacer()
                            Button("Change") {
                                showGamePicker = true
                            }
                            .foregroundColor(.accentColor)
                        }
                    } else {
                        Button("Select Game") {
                            showGamePicker = true
                        }
                        .foregroundColor(.accentColor)
                    }
                    
                    // TODO(integration): GamePicker from Agent 2
                    if showGamePicker {
                        Text("// TODO(integration): GamePicker sheet")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                // Mode Section
                Section("Mode") {
                    Picker("Game Mode", selection: $mode) {
                        Text("Versus").tag(GameMode.versus)
                        Text("Co-op").tag(GameMode.coop)
                    }
                }
                
                // Result Section - Big tappable avatar winner buttons
                Section("Result") {
                    if mode == .versus {
                        Picker("Outcome", selection: $resultType) {
                            Text("Win").tag(MatchResult.Kind.win)
                            Text("Draw").tag(MatchResult.Kind.draw)
                        }
                        
                        if resultType == .win, let friend = selectedFriend {
                            // Big tappable avatar buttons for winner selection
                            HStack(spacing: 24) {
                                // Me - Winner button
                                Button {
                                    withAnimation(.snappy) {
                                        winnerUids = [myUid]
                                        Haptics.impact()
                                    }
                                } label: {
                                    VStack(spacing: 8) {
                                        DinoAvatarView(
                                            config: AvatarConfig(),
                                            expression: winnerUids.contains(myUid) ? .smug : .determined,
                                            size: 60
                                        )
                                        Text("You")
                                            .fontWeight(.medium)
                                    }
                                }
                                
                                // Friend - Winner button
                                Button {
                                    withAnimation(.snappy) {
                                        winnerUids = [friend.id]
                                        Haptics.impact()
                                    }
                                } label: {
                                    VStack(spacing: 8) {
                                        DinoAvatarView(
                                            config: friend.avatar,
                                            expression: winnerUids.contains(friend.id) ? .smug : .determined,
                                            size: 60
                                        )
                                        Text(friend.displayName)
                                            .fontWeight(.medium)
                                    }
                                }
                            }
                        } else if resultType == .win {
                            Text("Select a friend first to choose the winner")
                                .foregroundColor(.secondary)
                        }
                    } else {
                        // Co-op mode
                        Picker("Outcome", selection: $resultType) {
                            Text("We Won").tag(MatchResult.Kind.coopWin)
                            Text("We Lost").tag(MatchResult.Kind.coopLoss)
                            Text("Progress").tag(MatchResult.Kind.progress)
                        }
                        
                        if resultType == .progress {
                            VStack(alignment: .leading) {
                                HStack {
                                    Text("Progress: \(progressPercent)%")
                                    Spacer()
                                }
                                Slider(value: Binding(
                                    get: { Double(progressPercent) },
                                    set: { progressPercent = Int($0) }
                                ), in: 0...100)
                                
                                TextField("Progress label (e.g., Chapter 5 of 14)", text: $progressLabel)
                                    .textFieldStyle(RoundedBorderTextFieldStyle())
                            }
                        }
                    }
                }
                
                // Scores Section (for versus mode)
                if mode == .versus {
                    Section("Scores") {
                        HStack {
                            Text("Your score")
                            Spacer()
                            TextField("0", value: $scoreMe, format: .number)
                                .frame(width: 80)
                        }
                        
                        if let friend = selectedFriend {
                            HStack {
                                Text("\(friend.displayName)'s score")
                                Spacer()
                                TextField("0", value: $scoreFriend, format: .number)
                                    .frame(width: 80)
                            }
                        }
                    }
                }
                
                // Description Section
                Section("Description") {
                    TextField("Add a note (e.g., 'total extinction')", text: $descriptionText)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                }
                
                // Date Section
                Section("Date Played") {
                    DatePicker("Played at", selection: $playedAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                }
                
                // Media Section (Agent 2 placeholder)
                Section("Media") {
                    Button("Add Photo/Video") {
                        showMediaPicker = true
                    }
                    .foregroundColor(.accentColor)
                    
                    if !mediaPaths.isEmpty {
                        Text("Attached: \(mediaPaths.count) item(s)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    // TODO(integration): MediaPicker from Agent 2
                    if showMediaPicker {
                        Text("// TODO(integration): MediaPicker sheet")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                // Tournament Section (Agent 3 placeholder)
                Section("Tournament") {
                    Toggle("Record as part of tournament", isOn: $showTournamentToggle)
                    
                    if showTournamentToggle {
                        Button("Select Tournament") {
                            // TODO: Navigate to tournament picker
                        }
                        .foregroundColor(.accentColor)
                        
                        // TODO(integration): Tournament toggle from Agent 3
                        Text("// TODO(integration): Tournament selection")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                // Save Button - with isSaving guard to prevent double-tap
                Section {
                    Button("Save Match") {
                        Task { await saveMatch() }
                    }
                    .disabled(selectedFriend == nil || isSaving)
                    .buttonStyle(.borderedProminent)
                }
                
                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("New Match")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                loadFriends()
            }
        }
    }
    
    // MARK: - Data Loading
    
    private func loadFriends() {
        isLoadingFriends = true
        errorMessage = nil
        
        Task {
            guard let myUid = environment.authProvider.currentUserUid else {
                errorMessage = "Not signed in"
                isLoadingFriends = false
                return
            }
            
            do {
                let user = try await environment.userRepository.getUser(uid: myUid)
                let friendUids = user.friendIds.filter { $0 != myUid }
                
                // Batch fetch friends (in real implementation, use whereField with chunked IDs)
                var friendList: [User] = []
                for uid in friendUids {
                    if let friend = try? await environment.userRepository.getUser(uid: uid) {
                        friendList.append(friend)
                    }
                }
                
                friends = friendList
                
                // Default to most recent rival (first friend in list for now)
                // In a real implementation, this would be the most recent match opponent
                if friends.isEmpty {
                    // No friends - select first available friend as placeholder
                    selectedFriend = nil
                } else if selectedFriend == nil {
                    // Default to first friend (in production: most recent rival)
                    selectedFriend = friends.first
                    // Default winner to me in versus mode
                    if mode == .versus && resultType == .win {
                        winnerUids = [myUid]
                    }
                }
            } catch {
                errorMessage = "Failed to load friends"
            }
            
            isLoadingFriends = false
        }
    }
    
    // MARK: - Save
    
    private func saveMatch() async {
        guard let myUid = environment.authProvider.currentUserUid,
              let friend = selectedFriend else {
            errorMessage = "Please select a friend"
            return
        }
        
        // Prevent double-tap
        guard !isSaving else { return }
        isSaving = true
        
        defer { isSaving = false }
        
        let participantIds = [myUid, friend.id]
        
        // Build participants with scores
        var participants: [Participant] = []
        if mode == .versus {
            participants.append(Participant(uid: myUid, score: scoreMe))
            participants.append(Participant(uid: friend.id, score: scoreFriend))
        } else {
            // Co-op - scores optional
            participants.append(Participant(uid: myUid, score: nil))
            participants.append(Participant(uid: friend.id, score: nil))
        }
        
        // Build winnerUids based on result - use REAL uids, not "me"/"friend" strings
        var winnerUids: [String]? = nil
        if mode == .versus {
            if resultType == .win && !self.winnerUids.isEmpty {
                winnerUids = self.winnerUids
            } else if resultType == .win {
                winnerUids = [myUid] // Default to my real uid
            }
        } else {
            if resultType == .coopWin || resultType == .coopLoss {
                winnerUids = participantIds // Both players for co-op results
            }
        }
        
        let matchResult = MatchResult(
            type: resultType,
            winnerUids: winnerUids,
            progressPercent: mode == .coop && resultType == .progress ? progressPercent : nil,
            progressLabel: mode == .coop && resultType == .progress ? progressLabel : nil
        )
        
        let newMatch = Match(
            id: "", // Will be set by Firestore (auto-id)
            participantIds: participantIds,
            participants: participants,
            gameId: selectedGameId,
            gameTitle: selectedGameTitle,
            mode: mode,
            result: matchResult,
            description: descriptionText.isEmpty ? nil : descriptionText,
            media: [], // TODO: Add media paths when Agent 2 delivers MediaPicker
            tournamentId: selectedTournamentId, // TODO(integration): Tournament from Agent 3
            tournamentRound: nil,
            playedAt: playedAt,
            createdBy: myUid,
            createdAt: Date(),
            updatedAt: Date()
        )
        
        do {
            // TODO(integration): tournament transaction - when Agent 3 delivers, wrap match creation
            // in a Firestore transaction that updates tournament standings and participant stats
            try await environment.matchRepository.createMatch(newMatch)
            
            // Success haptic
            Haptics.success()
            
            savedCount += 1 // Trigger success feedback
            
            dismiss()
        } catch {
            errorMessage = "Failed to save match: \(error.localizedDescription)"
        }
    }
}

// MARK: - Preview

// MARK: - Friend Chip Component

/// Horizontal avatar chip for friend selection
struct FriendChip: View {
    let friend: User
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                DinoAvatarView(
                    config: friend.avatar,
                    expression: isSelected ? .happy : .neutral,
                    size: 50
                )
                Text(friend.displayName)
                    .font(.caption)
                    .fontWeight(isSelected ? .bold : .medium)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.2) : Color.clear)
            )
        }
    }
}

#Preview {
    NewMatchSheet(environment: AppEnvironment(useInMemory: true))
}