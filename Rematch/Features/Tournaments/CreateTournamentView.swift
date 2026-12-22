//
//  CreateTournamentView.swift
//  Rematch
//
//  Create tournament sheet/view - with friend picker and game picker
//

import SwiftUI
import PhotosUI

struct CreateTournamentView: View {
    @ObservedObject var viewModel: TournamentCreateViewModel
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var environment: AppEnvironment
    
    @State private var showFriendPicker = false
    @State private var showGamePicker = false
    @State private var saveTrigger = 0
    @State private var friendNames: [String: String] = [:]
    
    var onSave: ((Tournament) -> Void)?
    
    init(viewModel: TournamentCreateViewModel, onSave: ((Tournament) -> Void)? = nil) {
        self.viewModel = viewModel
        self.onSave = onSave
    }
    
    var body: some View {
        NavigationStack {
            Form {
                // Title section
                Section("Title") {
                    TextField("Tournament name", text: $viewModel.title, axis: .vertical)
                        .lineLimit(1...3)
                        .autocapitalization(.words)
                        .textInputAutocapitalization(.words)
                        .accessibilityLabel("Tournament name")
                }
                
                // Participants section
                Section {
                    if viewModel.selectedParticipants.isEmpty {
                        Text("No participants added")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.selectedParticipants, id: \.self) { uid in
                            HStack {
                                Text(friendNames[uid] ?? "Friend")
                                
                                Spacer()
                                
                                Button(role: .destructive) {
                                    viewModel.removeParticipant(uid)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .accessibilityLabel("Remove participant")
                                }
                            }
                        }
                    }
                    
                    Button("Add Friend") {
                        showFriendPicker = true
                    }
                    .accessibilityLabel("Add a friend as participant")
                } header: { Text("Participants") } footer: {
                    Text("Add at least 1 friend. You are included automatically.")
                }
                
                // Games section (using TournamentGameSelector)
                Section {
                    if viewModel.selectedGames.isEmpty {
                        Text("No games selected")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.selectedGames, id: \.id) { game in
                            HStack {
                                Text(game.title)
                                
                                Spacer()
                                
                                Button(role: .destructive) {
                                    viewModel.removeGame(game)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.red)
                                }
                                .accessibilityLabel("Remove \(game.title) from tournament")
                            }
                        }
                    }
                    
                    Button("Add Game") {
                        showGamePicker = true
                    }
                    .accessibilityLabel("Add a game to the tournament")
                } header: { Text("Games") } footer: {
                    Text("Select games for the tournament")
                }
                
                // Date section
                Section {
                    Toggle("Set a date", isOn: Binding(
                        get: { viewModel.scheduledDate != nil },
                        set: { if !$0 { viewModel.scheduledDate = nil } else if viewModel.scheduledDate == nil { viewModel.scheduledDate = Date() } }
                    ))
                    .accessibilityLabel("Set tournament date")
                    
                    if viewModel.scheduledDate != nil {
                        DatePicker("Scheduled date",
                            selection: Binding(get: { viewModel.scheduledDate ?? Date() }, set: { viewModel.scheduledDate = $0 }),
                            in: Date()...,
                            displayedComponents: .date
                        )
                        .datePickerStyle(.compact)
                        .accessibilityLabel("Select tournament date")
                    }
                }
                
                // Recurrence section
                Section("Recurrence") {
                    Picker("Repeat", selection: $viewModel.recurrence) {
                        Text("None").tag(Recurrence.none)
                        Text("Daily").tag(Recurrence.daily)
                        Text("Weekly").tag(Recurrence.weekly)
                        Text("Monthly").tag(Recurrence.monthly)
                    }
                    .accessibilityLabel("Select tournament recurrence")
                }
                
                // Reminder section (any tournament)
                Section {
                    Toggle("Remind me", isOn: Binding(
                        get: { viewModel.reminderTime != nil },
                        set: { on in
                            withAnimation(.snappy) {
                                viewModel.reminderTime = on ? (viewModel.reminderTime ?? ReminderTime(hour: 19, minute: 0)) : nil
                            }
                            if on { Task { _ = await ReminderScheduler().requestPermissions() } }
                        }
                    ))
                    .accessibilityLabel("Enable tournament reminder")
                    
                    if viewModel.reminderTime != nil {
                        DatePicker("Reminder time", selection: Binding(
                            get: {
                                let t = viewModel.reminderTime ?? ReminderTime(hour: 19, minute: 0)
                                return Calendar.current.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: Date()) ?? Date()
                            },
                            set: {
                                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                                viewModel.reminderTime = ReminderTime(hour: c.hour ?? 19, minute: c.minute ?? 0)
                            }
                        ), displayedComponents: .hourAndMinute)
                        .accessibilityLabel("Reminder time")
                    }
                } header: { Text("Reminder") } footer: {
                    Text("Reminders are local to this device.")
                }
                
                // Summary
                Section("Summary") {
                    HStack {
                        Text("Total games:")
                            .foregroundStyle(.secondary)
                        Text("\(viewModel.selectedGames.count)")
                            .fontWeight(.semibold)
                    }
                    
                    HStack {
                        Text("Participants:")
                            .foregroundStyle(.secondary)
                        Text("\(viewModel.selectedParticipants.count)")
                            .fontWeight(.semibold)
                    }
                }
            }
            .navigationTitle("New Tournament")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    Button("Create") {
                        saveTournament()
                    }
                    .disabled(!viewModel.isValid)
                }
            }
        }
        .sheet(isPresented: $showFriendPicker) {
            FriendPickerView(selectedFriends: $viewModel.selectedParticipants)
        }
        .sensoryFeedback(.success, trigger: saveTrigger)
        .task {
            guard let uid = environment.authProvider.currentUserUid,
                  let friends = try? await environment.friendRepository.getFriends(uid: uid) else { return }
            friendNames = Dictionary(friends.map { ($0.id, $0.displayName) }, uniquingKeysWith: { a, _ in a })
        }
        #if DEBUG
        .task {
            guard DebugLaunch.has("-prefillCreate"), let uid = environment.authProvider.currentUserUid else { return }
            viewModel.title = "Weekend Showdown"
            if let friend = try? await environment.friendRepository.getFriends(uid: uid).first {
                viewModel.selectedParticipants = [friend.id]
            }
            viewModel.selectedGames = Array(((try? await environment.gameRepository.searchGames(query: "", limit: 3)) ?? []).prefix(3))
            if DebugLaunch.has("-autoSaveTournament") { saveTournament() }
        }
        #endif
        .sheet(isPresented: $showGamePicker) {
            GamePickerView(selectedGames: $viewModel.selectedGames)
        }
    }
    
    private func saveTournament() {
        // Use actual current user ID from auth provider
        guard let currentUid = environment.authProvider.currentUserUid else {
            print("Error: No user signed in")
            return
        }
        
        var participantIds = viewModel.selectedParticipants
        // Ensure creator is included in participants
        if !participantIds.contains(currentUid) {
            participantIds.append(currentUid)
        }
        
        let tournament = Tournament(
            id: UUID().uuidString,
            participantIds: participantIds,
            title: viewModel.title.trimmingCharacters(in: .whitespaces),
            gameIds: viewModel.selectedGames.map { $0.id },
            coveredGameIds: [],
            status: .upcoming,
            scheduledDate: viewModel.scheduledDate,
            recurrence: viewModel.recurrence,
            reminderTime: viewModel.reminderTime,
            round: 1,
            history: [],
            createdBy: currentUid,
            createdAt: Date()
        )
        
        onSave?(tournament)
        
        saveTrigger += 1
        dismiss()
    }
}

/// Friend picker view for selecting tournament participants
struct FriendPickerView: View {
    @EnvironmentObject var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    
    @Binding var selectedFriends: [String]
    
    @State private var friends: [User] = []
    @State private var isLoading = true
    
    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView("Loading friends...")
                        .frame(maxWidth: .infinity)
                } else if friends.isEmpty {
                    EmptyStateView(
                        title: "No friends yet",
                        message: "Add friends to invite them to tournaments"
                    )
                } else {
                    ForEach(friends) { friend in
                        FriendRow(friend: friend, isSelected: selectedFriends.contains(friend.id)) {
                            toggleSelection(for: friend.id)
                        }
                    }
                }
            }
            .navigationTitle("Select Participants")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .disabled(selectedFriends.count < 2)
                }
            }
            .task {
                await loadFriends()
            }
        }
    }
    
    private func loadFriends() async {
        guard let uid = environment.authProvider.currentUserUid else { return }
        
        isLoading = true
        defer { isLoading = false }
        
        do {
            friends = try await environment.friendRepository.getFriends(uid: uid)
        } catch {
            print("Failed to load friends: \(error)")
        }
    }
    
    private func toggleSelection(for friendId: String) {
        if selectedFriends.contains(friendId) {
            selectedFriends.removeAll { $0 == friendId }
        } else {
            selectedFriends.append(friendId)
        }
        
        // Trigger haptic feedback
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }
}

/// Simple friend row component
struct FriendRow: View {
    let friend: User
    let isSelected: Bool
    let onTap: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            AvatarView(config: friend.avatar, size: 40, name: friend.displayName, id: friend.id)
            
            Text(friend.displayName ?? "Unknown")
                .foregroundStyle(.primary)
            
            Spacer()
            
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .accessibilityLabel("\(friend.displayName ?? "Unknown friend")\(isSelected ? ", selected" : "")")
    }
}

/// Game picker view for selecting tournament games
struct GamePickerView: View {
    @EnvironmentObject var environment: AppEnvironment
    
    @Binding var selectedGames: [Game]
    
    @State private var games: [Game] = []
    @State private var isLoading = true
    
    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView("Loading games...")
                        .frame(maxWidth: .infinity)
                } else if games.isEmpty {
                    EmptyStateView(
                        title: "No games available",
                        message: "Add games to the catalog first"
                    )
                } else {
                    ForEach(games) { game in
                        GameRow(game: game, isSelected: selectedGames.contains(where: { $0.id == game.id })) {
                            toggleSelection(for: game)
                        }
                    }
                }
            }
            .navigationTitle("Select Games")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        // Dismiss handled by parent
                    }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    Button("Done") {
                        // Dismiss handled by parent
                    }
                }
            }
            .task {
                await loadGames()
            }
        }
    }
    
    private func loadGames() async {
        isLoading = true
        defer { isLoading = false }
        
        do {
            // Fetch all games from catalog
            if let uid = environment.authProvider.currentUserUid {
                games = try await environment.gameRepository.getLibraryGames(uid: uid)
            }
        } catch {
            print("Failed to load games: \(error)")
        }
    }
    
    private func toggleSelection(for game: Game) {
        if let index = selectedGames.firstIndex(where: { $0.id == game.id }) {
            selectedGames.remove(at: index)
        } else {
            selectedGames.append(game)
        }
        
        // Trigger haptic feedback
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }
}

/// Game row component
struct GameRow: View {
    let game: Game
    let isSelected: Bool
    let onTap: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "gamecontroller")
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 40)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(game.title)
                    .fontWeight(.medium)
                
                HStack(spacing: 4) {
                    BadgeView(text: game.kind.rawValue, color: .blue)
                    
                    BadgeView(text: game.mode.displayName, color: .green)
                }
            }
            
            Spacer()
            
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .accessibilityLabel("\(game.title), \(isSelected ? "selected" : "")")
    }
}

/// Simple badge component
struct BadgeView: View {
    let text: String
    let color: Color
    
    var body: some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
            .foregroundStyle(color)
    }
}

#Preview("Create Tournament - With Data") {
    let viewModel = TournamentCreateViewModel()
    // Pre-populate with sample data for preview
    viewModel.selectedParticipants = ["user_raptor_001", "user_ptera_002"]
    viewModel.selectedGames = [
        Game(id: "game_001", title: "Chess", kind: .board, mode: .versus, createdBy: "user_raptor_001", createdAt: Date()),
        Game(id: "game_002", title: "Mario Kart", kind: .video, mode: .versus, createdBy: "user_raptor_001", createdAt: Date())
    ]
    
    return CreateTournamentView(viewModel: viewModel)
        .environmentObject(AppEnvironment(useInMemory: true))
}

#Preview("Create Tournament - Empty") {
    CreateTournamentView(viewModel: TournamentCreateViewModel())
        .environmentObject(AppEnvironment(useInMemory: true))
}
