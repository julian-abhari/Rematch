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
    @State private var selectedTournamentRound: Int? = nil
    
    /// Optional prefill (used by tournament "Log Match"). All params are backward compatible.
    init(
        environment: AppEnvironment,
        tournamentId: String? = nil,
        tournamentRound: Int? = nil,
        selectedGameId: String? = nil,
        selectedGameTitle: String? = nil
    ) {
        self.environment = environment
        _selectedTournamentId = State(initialValue: tournamentId)
        _selectedTournamentRound = State(initialValue: tournamentRound)
        _showTournamentToggle = State(initialValue: tournamentId != nil)
        _selectedGameId = State(initialValue: selectedGameId)
        _selectedGameTitle = State(initialValue: selectedGameTitle)
    }
    
    @State private var friends: [User] = []
    @State private var isLoadingFriends = true
    @State private var errorMessage: String?
    
    var body: some View {
        NavigationStack {
            Form {
                // Participants Section
                Section("Participants") {
                    Text("Me").fontWeight(.medium)
                    
                    if let friend = selectedFriend {
                        HStack {
                            DinoAvatarView(config: friend.avatar, size: 30)
                            Text(friend.displayName)
                        }
                    } else {
                        Menu("Select Friend") {
                            ForEach(friends) { friend in
                                Button(friend.displayName) { selectedFriend = friend }
                            }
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
                
                // Result Section
                Section("Result") {
                    if mode == .versus {
                        Picker("Outcome", selection: $resultType) {
                            Text("Win").tag(MatchResult.Kind.win)
                            Text("Draw").tag(MatchResult.Kind.draw)
                        }
                        
                        if resultType == .win {
                            Picker("Winner", selection: Binding(
                                get: { winnerUids.first ?? "me" },
                                set: { winnerUids = [$0] }
                            )) {
                                Text("You").tag("me")
                                if let friend = selectedFriend {
                                    Text(friend.displayName).tag("friend")
                                }
                            }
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
                        if selectedTournamentId != nil {
                            Label("Counts toward this tournament" + (selectedTournamentRound.map { " (round \($0))" } ?? ""), systemImage: "trophy.fill")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Open a tournament and tap Log Match to record one.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                
                // Save Button
                Section {
                    Button("Save Match") {
                        Task { await saveMatch() }
                    }
                    .disabled(selectedFriend == nil)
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
                
                var friendList: [User] = []
                for uid in friendUids {
                    if let friend = try? await environment.userRepository.getUser(uid: uid) {
                        friendList.append(friend)
                    }
                }
                
                friends = friendList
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
        
        // Build winnerUids based on result
        var winnerUids: [String]? = nil
        if mode == .versus {
            if resultType == .win && !self.winnerUids.isEmpty {
                // The picker uses "me"/"friend" tags; persist real uids.
                winnerUids = self.winnerUids.map { $0 == "me" ? myUid : ($0 == "friend" ? friend.id : $0) }
            } else if resultType == .win {
                winnerUids = [myUid] // Default to me if not specified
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
            id: "", // Will be set by Firestore
            participantIds: participantIds,
            participants: participants,
            gameId: selectedGameId,
            gameTitle: selectedGameTitle,
            mode: mode,
            result: matchResult,
            description: descriptionText.isEmpty ? nil : descriptionText,
            media: [], // TODO: Add media paths when Agent 2 delivers MediaPicker
            tournamentId: showTournamentToggle ? selectedTournamentId : nil,
            tournamentRound: showTournamentToggle ? selectedTournamentRound : nil,
            playedAt: playedAt,
            createdBy: myUid,
            createdAt: Date(),
            updatedAt: Date()
        )
        
        do {
            // TODO(integration): tournament transaction - when Agent 3 delivers, wrap match creation
            // in a Firestore transaction that updates tournament standings and participant stats
            try await environment.matchRepository.createMatch(newMatch)
            dismiss()
        } catch {
            errorMessage = "Failed to save match: \(error.localizedDescription)"
        }
    }
}

// MARK: - Preview

#Preview {
    NewMatchSheet(environment: AppEnvironment(useInMemory: true))
}