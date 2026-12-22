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
    @State private var notificationsDenied = false
    
    /// Non-nil = editing: participants are locked, games only while upcoming.
    let editing: Tournament?
    var onSave: ((Tournament) -> Void)?
    
    init(viewModel: TournamentCreateViewModel, editing: Tournament? = nil, onSave: ((Tournament) -> Void)? = nil) {
        self.viewModel = viewModel
        self.editing = editing
        self.onSave = onSave
    }
    
    private var gamesLocked: Bool { editing != nil && editing?.status != .upcoming }
    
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
                if editing == nil {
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
                                        .frame(minWidth: 44, minHeight: 44)
                                        .accessibilityLabel("Remove \(friendNames[uid] ?? "friend")")
                                }
                                .buttonStyle(.borderless)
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
                                
                                if !gamesLocked {
                                    Button(role: .destructive) {
                                        viewModel.removeGame(game)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(Brand.heart)
                                            .frame(minWidth: 44, minHeight: 44)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Remove \(game.title) from tournament")
                                }
                            }
                        }
                    }
                    
                    if !gamesLocked {
                        Button("Add Game") {
                            showGamePicker = true
                        }
                        .accessibilityLabel("Add a game to the tournament")
                    }
                } header: { Text("Games") } footer: {
                    Text(gamesLocked ? "Games are locked once a tournament has started." : "Search the catalog or add a new game.")
                }
                
                // Date section
                Section {
                    Toggle("Set a date", isOn: Binding(
                        get: { viewModel.scheduledDate != nil },
                        set: { if !$0 { viewModel.scheduledDate = nil; viewModel.recurrence = .none } else if viewModel.scheduledDate == nil { viewModel.scheduledDate = Date() } }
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
                Section {
                    Picker("Repeat", selection: Binding(
                        get: { viewModel.recurrence },
                        set: { newValue in
                            viewModel.recurrence = newValue
                            // A repeating tournament needs a date to repeat from.
                            if newValue != .none, viewModel.scheduledDate == nil { viewModel.scheduledDate = Date() }
                        }
                    )) {
                        Text("None").tag(Recurrence.none)
                        Text("Daily").tag(Recurrence.daily)
                        Text("Weekly").tag(Recurrence.weekly)
                        Text("Monthly").tag(Recurrence.monthly)
                    }
                    .accessibilityLabel("Select tournament recurrence")
                } header: { Text("Recurrence") } footer: {
                    if viewModel.recurrence != .none { Text("Repeating tournaments start from the date above.") }
                }
                
                // Reminder section (any tournament)
                Section {
                    Toggle("Remind me", isOn: Binding(
                        get: { viewModel.reminderTime != nil },
                        set: { on in
                            withAnimation(.snappy) {
                                viewModel.reminderTime = on ? (viewModel.reminderTime ?? ReminderTime(hour: 19, minute: 0)) : nil
                            }
                            if on {
                                Task {
                                    let granted = await ReminderScheduler().requestPermissions()
                                    notificationsDenied = !granted
                                }
                            }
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
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Reminders are local to this device.")
                        if notificationsDenied && viewModel.reminderTime != nil {
                            Text("Notifications are turned off for Rematch, so this reminder won't fire.")
                                .foregroundStyle(Brand.warning)
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                            }
                        }
                    }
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
            .clearsFloatingBars()
            .navigationTitle(editing == nil ? "New Tournament" : "Edit Tournament")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    Button(editing == nil ? "Create" : "Save") {
                        saveTournament()
                    }
                    .fontWeight(.semibold)
                    .disabled(!viewModel.isValid)
                }
            }
        }
        .sheet(isPresented: $showFriendPicker) {
            FriendPickerView(selectedFriends: $viewModel.selectedParticipants)
        }
        .sensoryFeedback(.success, trigger: saveTrigger)
        .task {
            notificationsDenied = await ReminderScheduler().notificationsDenied()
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
        
        if var edited = editing {
            edited.title = viewModel.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !gamesLocked { edited.gameIds = viewModel.selectedGames.map { $0.id } }
            edited.scheduledDate = viewModel.scheduledDate
            edited.recurrence = viewModel.scheduledDate == nil ? .none : viewModel.recurrence
            edited.reminderTime = viewModel.reminderTime
            onSave?(edited)
            saveTrigger += 1
            dismiss()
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
            title: viewModel.title.trimmingCharacters(in: .whitespacesAndNewlines),
            gameIds: viewModel.selectedGames.map { $0.id },
            coveredGameIds: [],
            status: .upcoming,
            scheduledDate: viewModel.scheduledDate,
            recurrence: viewModel.scheduledDate == nil ? .none : viewModel.recurrence,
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
    /// Selection when the picker opened, restored by Cancel.
    @State private var original: [String]?
    
    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView("Loading friends...")
                        .frame(maxWidth: .infinity)
                } else if friends.isEmpty {
                    EmptyStateView(
                        title: "No friends yet",
                        message: "Add friends from the Friends tab to invite them to tournaments"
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
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if let original { selectedFriends = original }
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .task {
                if original == nil { original = selectedFriends }
                await loadFriends()
            }
        }
    }
    
    private func loadFriends() async {
        guard let uid = environment.authProvider.currentUserUid else { return }
        
        isLoading = true
        defer { isLoading = false }
        
        friends = (try? await environment.friendRepository.getFriends(uid: uid)) ?? []
    }
    
    private func toggleSelection(for friendId: String) {
        if selectedFriends.contains(friendId) {
            selectedFriends.removeAll { $0 == friendId }
        } else {
            selectedFriends.append(friendId)
        }
    }
}

/// Simple friend row component
struct FriendRow: View {
    let friend: User
    let isSelected: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                AvatarView(config: friend.avatar, size: 40, name: friend.displayName, id: friend.id)
                
                Text(friend.displayName ?? "Friend")
                    .foregroundStyle(.primary)
                
                Spacer()
                
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Brand.forest)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityLabel(friend.displayName ?? "Friend")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Multi-select game picker: your library when the search is empty, catalog typeahead when typing,
/// and get-or-create ("Add \"X\"") so a brand-new account can build a tournament.
struct GamePickerView: View {
    @EnvironmentObject var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    
    @Binding var selectedGames: [Game]
    
    @State private var searchText = ""
    @State private var library: [Game] = []
    @State private var results: [Game] = []
    @State private var isLoading = true
    @State private var original: [Game]?
    @State private var pendingNewTitle: String?
    @State private var errorMessage: String?
    
    private var trimmed: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var shown: [Game] { trimmed.isEmpty ? library : results }
    private var exactMatchExists: Bool {
        let slug = Game.slugId(from: trimmed)
        return (shown + selectedGames).contains { $0.id == slug || $0.titleLower == trimmed.lowercased() }
    }
    
    var body: some View {
        NavigationStack {
            List {
                if isLoading && trimmed.isEmpty {
                    ProgressView("Loading games...").frame(maxWidth: .infinity)
                }
                if !shown.isEmpty {
                    Section(trimmed.isEmpty ? "Your games" : "Catalog") {
                        ForEach(shown) { game in
                            GameRow(game: game, isSelected: selectedGames.contains(where: { $0.id == game.id })) {
                                toggleSelection(for: game)
                            }
                        }
                    }
                } else if !isLoading && trimmed.isEmpty {
                    Section {
                        Text("Search the catalog above, or type a new game's name to add it.")
                            .foregroundStyle(.secondary)
                    }
                } else if !trimmed.isEmpty && trimmed.count >= 2 && exactMatchExists == false {
                    Section { Text("No games found").foregroundStyle(.secondary) }
                }
                if trimmed.count >= 2 && !exactMatchExists {
                    Section {
                        Button {
                            pendingNewTitle = trimmed
                        } label: {
                            Label("Add \"\(trimmed)\" as a new game", systemImage: "plus.circle")
                                .frame(minHeight: 44)
                        }
                    }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Brand.heart) }
                }
            }
            .searchable(text: $searchText, prompt: "Search games")
            .autocorrectionDisabled()
            .navigationTitle("Select Games")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if let original { selectedGames = original }
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task {
                if original == nil { original = selectedGames }
                await loadLibrary()
            }
            .task(id: trimmed) {
                guard trimmed.count >= 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(200))   // debounce; cancelled by the next keystroke
                guard !Task.isCancelled else { return }
                results = (try? await environment.gameRepository.searchGames(query: trimmed, limit: 20)) ?? []
            }
            .sheet(item: Binding(get: { pendingNewTitle.map(NewGameDraft.init) }, set: { if $0 == nil { pendingNewTitle = nil } })) { draft in
                NewGameSheet(title: draft.title) { kind, mode in
                    await createGame(title: draft.title, kind: kind, mode: mode)
                }
                .presentationDetents([.medium])
            }
        }
    }
    
    private func loadLibrary() async {
        isLoading = true
        defer { isLoading = false }
        if let uid = environment.authProvider.currentUserUid {
            library = (try? await environment.gameRepository.getLibraryGames(uid: uid)) ?? []
        }
    }
    
    private func createGame(title: String, kind: GameKind, mode: GameMode) async {
        guard let uid = environment.authProvider.currentUserUid else { return }
        do {
            let game = try await environment.gameRepository.getOrCreateGame(title: title, kind: kind, mode: mode, createdBy: uid)
            if !selectedGames.contains(where: { $0.id == game.id }) { selectedGames.append(game) }
            try? await environment.gameRepository.addToLibrary(uid: uid, gameId: game.id)
            searchText = ""
            errorMessage = nil
            pendingNewTitle = nil
        } catch {
            errorMessage = "Couldn't add that game. Check your connection and try again."
            pendingNewTitle = nil
        }
    }
    
    private func toggleSelection(for game: Game) {
        if let index = selectedGames.firstIndex(where: { $0.id == game.id }) {
            selectedGames.remove(at: index)
        } else {
            selectedGames.append(game)
        }
    }
}

private struct NewGameDraft: Identifiable {
    let title: String
    var id: String { title }
}

/// Kind + mode for a game that is not in the catalog yet.
private struct NewGameSheet: View {
    let title: String
    let onAdd: (GameKind, GameMode) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: GameKind = .video
    @State private var mode: GameMode = .versus
    @State private var isSaving = false
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Game type") {
                    Picker("Type", selection: $kind) {
                        Text("Video game").tag(GameKind.video)
                        Text("Board game").tag(GameKind.board)
                    }
                    .pickerStyle(.segmented)
                }
                Section("How you play") {
                    Picker("Mode", selection: $mode) {
                        Text("Versus").tag(GameMode.versus)
                        Text("Co-op").tag(GameMode.coop)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("Add \"\(title)\"")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        isSaving = true
                        Task { await onAdd(kind, mode); dismiss() }
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                }
            }
        }
    }
}

/// Game row component
struct GameRow: View {
    let game: Game
    let isSelected: Bool
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "gamecontroller")
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(game.title)
                        .fontWeight(.medium)
                        .foregroundStyle(.primary)
                    
                    HStack(spacing: 4) {
                        BadgeView(text: game.kind.rawValue, color: .blue)
                        
                        BadgeView(text: game.mode.displayName, color: Brand.forest)
                    }
                }
                
                Spacer()
                
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Brand.forest)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityLabel(game.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
