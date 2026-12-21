//
//  NewMatchSheet.swift
//  Rematch
//
//  New Match sheet for creating matches (M2)
//

import SwiftUI
import Foundation
import PhotosUI

struct NewMatchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let environment: AppEnvironment
    
    // Optional pre-selected game (for "Log Match" from GameDetailView)
    var selectedGameIdParam: String? = nil
    var selectedGameTitleParam: String? = nil
    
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
    @State private var selectedGameIdLocal: String? = nil
    @State private var selectedGameTitleLocal: String? = nil
    
    // Photos selection from gallery
    @State private var selectedPhotos: [PhotosPickerItem] = []
    
    // Media upload coordination (orchestrated after match creation)
    @StateObject private var uploadCoordinator = MediaUploadCoordinator()
    @State private var pendingMediaItems: [PendingMediaItem] = []
    
    @State private var showTournamentToggle = false
    @State private var selectedTournamentId: String? = nil
    
    @State private var friends: [User] = []
    @State private var isLoadingFriends = true
    @State private var errorMessage: String?
    
    init(environment: AppEnvironment, selectedGameId: String? = nil, selectedGameTitle: String? = nil) {
        self.environment = environment
        self.selectedGameIdParam = selectedGameId
        self.selectedGameTitleParam = selectedGameTitle
        
        _selectedGameIdLocal = State(initialValue: selectedGameId)
        _selectedGameTitleLocal = State(initialValue: selectedGameTitle)
    }
    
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
                        Button("Select Friend") {
                            // TODO: Navigate to friend picker sheet
                        }
                        .foregroundColor(.accentColor)
                    }
                }
                
                // Game Section (Agent 2 integration)
                Section("Game") {
                    if let title = selectedGameTitleLocal {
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
                }
                .sheet(isPresented: $showGamePicker) {
                    NavigationStack {
                        GamePicker(selection: Binding(
                            get: { selectedGameIdLocal.flatMap { id in
                                Game(id: id, title: selectedGameTitleLocal ?? "", kind: .video, mode: .versus, createdBy: "")
                            } },
                            set: { game in
                                selectedGameIdLocal = game?.id
                                selectedGameTitleLocal = game?.title
                            }
                        ), mode: mode)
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
                
                // Media Section (orchestrated upload after match creation)
                Section("Media") {
                    PhotosPicker(selection: $selectedPhotos) {
                        HStack {
                            Image(systemName: "photo.on.rectangle")
                            Text("Add Photo/Video")
                        }
                    }
                    
                    if !pendingMediaItems.isEmpty {
                        Text("Attached: \(pendingMediaItems.count) item(s)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        // Upload progress indicator
                        if uploadCoordinator.isUploading {
                            ProgressView(value: uploadCoordinator.overallProgress)
                                .progressViewStyle(LinearProgressViewStyle())
                            Text("Uploading...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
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
        
        // Load selected media into pending items
        await loadSelectedMedia()
        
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
                winnerUids = self.winnerUids
            } else if resultType == .win {
                winnerUids = ["me"] // Default to me if not specified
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
        
        // Create match WITHOUT media first (upload orchestration: media comes after)
        let newMatch = Match(
            id: "", // Will be set by Firestore
            participantIds: participantIds,
            participants: participants,
            gameId: selectedGameIdLocal,
            gameTitle: selectedGameTitleLocal,
            mode: mode,
            result: matchResult,
            description: descriptionText.isEmpty ? nil : descriptionText,
            media: [], // Media will be uploaded and attached after match creation
            tournamentId: selectedTournamentId, // TODO(integration): Tournament from Agent 3
            tournamentRound: nil,
            playedAt: playedAt,
            createdBy: myUid,
            createdAt: Date(),
            updatedAt: Date()
        )
        
        do {
            // Step 1: Create the match doc first (optimistic save)
            try await environment.matchRepository.createMatch(newMatch)
            
            // Get the created match to retrieve its ID
            // Note: createMatch should set the id on the passed-in object or return it
            // For now, we'll need to fetch it or have createMatch return the ID
            let createdMatches = try await environment.matchRepository.getMatches(for: myUid)
            guard let createdMatch = createdMatches.first(where: { 
                $0.gameId == selectedGameIdLocal && 
                $0.participantIds.contains(friend.id) &&
                $0.playedAt == playedAt 
            }) else {
                errorMessage = "Failed to retrieve created match"
                return
            }
            
            // Step 2: Upload media AFTER match doc exists (orchestration)
            if !pendingMediaItems.isEmpty {
                uploadCoordinator.addItems(pendingMediaItems)
                
                await uploadCoordinator.startUploads(
                    forMatchId: createdMatch.id,
                    storageService: environment.storageService
                )
                
                // Get successful uploads
                let uploadedMedia = uploadCoordinator.getSuccessfulUploads()
                
                // Step 3: Update match with media paths (if any uploads succeeded)
                if !uploadedMedia.isEmpty {
                    var updatedMatch = createdMatch
                    updatedMatch.media = uploadedMedia
                    try await environment.matchRepository.updateMatch(updatedMatch)
                }
            }
            
            GamesHaptics.success()
            dismiss()
        } catch {
            errorMessage = "Failed to save match: \(error.localizedDescription)"
            GamesHaptics.error()
        }
    }
    
    /// Load selected photos into pending media items
    private func loadSelectedMedia() async {
        for pickerItem in selectedPhotos {
            do {
                let supportedTypes = pickerItem.supportedContentTypes
                let isVideo = supportedTypes.contains { $0.conforms(to: .movie) }
                let type: PendingMediaItem.MediaType = isVideo ? .video : .photo
                
                // Get proper file extension from the content type
                let fileExtension = supportedTypes.first?.preferredFilenameExtension ?? (isVideo ? "mp4" : "jpg")
                
                // Save to temporary location with proper extension
                let tempUrl = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + fileExtension)
                
                if let data = try await pickerItem.loadTransferable(type: Data.self) {
                    try data.write(to: tempUrl)
                } else if let url = try? await pickerItem.loadTransferable(type: URL.self) {
                    try FileManager.default.copyItem(at: url, to: tempUrl)
                }
                
                pendingMediaItems.append(PendingMediaItem(url: tempUrl, type: type))
            } catch {
                print("Failed to load media: \(error)")
            }
        }
        
        // Clear selection
        selectedPhotos = []
    }
}

// MARK: - Preview

#Preview {
    NewMatchSheet(environment: AppEnvironment(useInMemory: true))
}