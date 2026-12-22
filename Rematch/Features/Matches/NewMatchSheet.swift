//
//  NewMatchSheet.swift
//  Rematch
//
//  New Match sheet: create (or edit) a match. Optional prefill params are used by
//  Games (selectedGameId/Title) and Tournaments (tournamentId/Round) entry points.
//

import SwiftUI
import Foundation
import PhotosUI

struct NewMatchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let environment: AppEnvironment
    let editingMatch: Match?
    private let prefillTournamentId: String?
    private let prefillTournamentRound: Int?
    private let prefillOpponentId: String?
    /// When set (opened from a tournament), only these users can be picked as the opponent.
    private let allowedOpponentIds: Set<String>?

    private var myUid: String { environment.authProvider.currentUserUid ?? "" }

    @State private var me: User?
    @State private var friends: [User] = []
    @State private var games: [Game] = []
    @State private var isLoading = true
    @State private var selectedFriendId: String?
    @State private var mode: GameMode = .versus
    @State private var resultType: MatchResult.Kind = .win
    @State private var winnerUid: String?
    @State private var progressPercent: Double = 50
    @State private var progressLabel = ""
    @State private var useScores = false
    @State private var scoreMe = 0
    @State private var scoreFriend = 0
    @State private var descriptionText = ""
    @State private var playedAt = Date()
    @State private var selectedGameId: String?
    @State private var selectedGameTitle: String?
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var savedCount = 0
    // Media: picked now, uploaded only after the match doc exists
    @StateObject private var mediaDraft = MatchMediaDraft()
    @StateObject private var uploads = MediaUploadCoordinator()
    @State private var pickerSelection: [PhotosPickerItem] = []
    /// Set once the match doc exists (create or edit). Drives the upload/retry phase.
    @State private var savedMatch: Match?
    @State private var tournamentTitle: String?
    @State private var showGamePicker = false
    /// Ongoing tournaments this match could count toward (PRD §3); default ON when there is one.
    @State private var countCandidates: [Tournament] = []
    @State private var countsTournamentId: String?
    /// Set once a dismiss handed the running uploads to the background session.
    @State private var handedOff = false

    init(
        environment: AppEnvironment,
        editing match: Match? = nil,
        selectedGameId: String? = nil,
        selectedGameTitle: String? = nil,
        tournamentId: String? = nil,
        tournamentRound: Int? = nil,
        opponentId: String? = nil,
        allowedOpponentIds: Set<String>? = nil
    ) {
        self.environment = environment
        self.editingMatch = match
        self.prefillTournamentId = tournamentId
        self.prefillTournamentRound = tournamentRound
        self.prefillOpponentId = opponentId
        self.allowedOpponentIds = allowedOpponentIds
        _selectedGameId = State(initialValue: match?.gameId ?? selectedGameId)
        _selectedGameTitle = State(initialValue: match?.gameTitle ?? selectedGameTitle)
    }

    private var selectedFriend: User? { friends.first { $0.id == selectedFriendId } }
    /// Editing is limited to two-player matches: participants are immutable in the rules, and
    /// rewriting a larger match from a 1v1 form would drop players.
    private var editUnsupported: Bool { (editingMatch?.participantIds.count ?? 2) != 2 }
    private var canSave: Bool { selectedFriend != nil && !isSaving && !editUnsupported }
    /// Why Save is disabled (shown under the button, not just for VoiceOver).
    private var disabledReason: String? {
        guard savedMatch == nil, !isSaving, !canSave else { return nil }
        if editUnsupported { return "Matches with more than two players can't be edited yet. Delete and re-log it instead." }
        if isLoading { return "Loading…" }
        if friends.isEmpty { return allowedOpponentIds == nil ? "Add a friend first (Me > Friends) to log a match." : "No one else in this tournament is on your friends list." }
        return "Pick who you played to save."
    }

    var body: some View {
        NavigationStack {
            Form {
                #if DEBUG
                if DebugLaunch.has("-debugMediaFirst") { mediaSection }
                #endif
                tournamentContextSection
                opponentSection
                gameSection
                countsSection
                modeSection
                resultSection
                if mode == .versus && selectedFriend != nil { scoreSection }
                detailsSection
                #if DEBUG
                if !DebugLaunch.has("-debugMediaFirst") { mediaSection }
                #else
                mediaSection
                #endif
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(Brand.heart)
                    }
                }
            }
            .navigationTitle(editingMatch == nil ? "New Match" : "Edit Match")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(savedMatch == nil ? "Cancel" : "Done") {
                        if savedMatch == nil { mediaDraft.discardFiles() } else { handOffUploadsIfNeeded() }
                        dismiss()
                    }
                    .disabled(isSaving)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await primaryAction() }
                } label: {
                    Group { if isSaving || (savedMatch != nil && uploads.isUploading) { ProgressView() } else { Text(primaryTitle) } }.frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 50)
                .padding(.horizontal, Spacing.lg.rawValue)
                .padding(.vertical, Spacing.sm.rawValue)
                .disabled(savedMatch == nil ? !canSave : (isSaving || uploads.isUploading))
                .accessibilityHint(disabledReason ?? "")
                .frame(maxWidth: .infinity)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let reason = disabledReason {
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Spacing.lg.rawValue)
                            .padding(.bottom, Spacing.sm.rawValue)
                    }
                }
                .background(.bar)
            }
            .interactiveDismissDisabled(isSaving || (savedMatch != nil && uploads.isUploading))
            .onDisappear { if savedMatch == nil { mediaDraft.discardFiles() } }
            .sheet(isPresented: $showGamePicker) { gamePickerSheet }
            .task(id: countsKey) { await reloadCountCandidates() }
            .sensoryFeedback(.success, trigger: savedCount)
            .task {
                await load()
                #if DEBUG
                if DebugLaunch.has("-debugAttachSample") { mediaDraft.attachSamples(count: 2) }
                if let mem = environment.storageService as? InMemoryStorageService {
                    if let n = DebugLaunch.value(after: "-debugFailUploads").flatMap(Int.init) { mem.failNextUploads = n }
                    if DebugLaunch.has("-debugSlowUpload") { mem.stepDelay = .seconds(2) }
                }
                if DebugLaunch.has("-autoSave") {
                    try? await Task.sleep(for: .seconds(2))
                    await saveMatch()
                }
                #endif
            }
            // Auto-pick the winner when scores differ so scores and winner can't contradict
            .onChange(of: scoreMe) { _, _ in syncWinnerToScores() }
            .onChange(of: scoreFriend) { _, _ in syncWinnerToScores() }
        }
    }

    // MARK: Sections

    private var opponentSection: some View {
        Section("Who did you play?") {
            if isLoading {
                HStack { ProgressView(); Text("Loading friends…").foregroundStyle(.secondary) }
            } else if friends.isEmpty {
                ContentUnavailableView(allowedOpponentIds == nil ? "No friends yet" : "No opponents available", systemImage: "person.2",
                                       description: Text(allowedOpponentIds == nil ? "Add a friend from Me > Friends to log a match." : "Only players in this tournament can be picked, and none of them are your friends yet."))
            } else if editingMatch != nil, let friend = selectedFriend {
                // Participants are immutable once a match exists
                HStack(spacing: Spacing.md.rawValue) {
                    AvatarView(config: friend.avatar, expression: .neutral, size: 40, name: friend.displayName, id: friend.id)
                    Text(friend.displayName).font(.headline)
                    Spacer()
                    Image(systemName: "lock.fill").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Opponent \(friend.displayName), can't be changed when editing")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.md.rawValue) {
                        ForEach(friends) { friend in
                            FriendChip(friend: friend, isSelected: selectedFriendId == friend.id) {
                                withAnimation(.snappy) { selectedFriendId = friend.id }
                                Haptics.selection()
                            }
                        }
                    }
                    .padding(.vertical, Spacing.xs.rawValue)
                }
            }
        }
    }

    /// Shown when the sheet was opened from a tournament: which tournament/round this match counts toward.
    @ViewBuilder private var tournamentContextSection: some View {
        if prefillTournamentId != nil, editingMatch == nil {
            Section {
                HStack(spacing: Spacing.md.rawValue) {
                    Image(systemName: "trophy.fill").foregroundStyle(Brand.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tournamentTitle ?? "Tournament").font(.headline)
                        if let round = prefillTournamentRound {
                            Text("Round \(round) · counts toward this tournament").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Tournament \(tournamentTitle ?? ""), round \(prefillTournamentRound ?? 1)")
            }
        }
    }

    private var gameLocked: Bool { prefillTournamentId != nil && selectedGameTitle != nil && editingMatch == nil }

    private var gameSection: some View {
        Section("Game") {
            if gameLocked {
                HStack {
                    Label(selectedGameTitle ?? "", systemImage: "gamecontroller")
                    Spacer()
                    Image(systemName: "lock.fill").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .accessibilityLabel("Game \(selectedGameTitle ?? ""), locked by tournament")
            } else {
            Button { showGamePicker = true } label: {
                HStack {
                    Label(selectedGameTitle ?? "Casual match (no game)", systemImage: "gamecontroller")
                        .foregroundStyle(selectedGameTitle == nil ? Color.secondary : Color.accentColor)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            }
            .accessibilityHint("Search your games or add a new one")
            }
        }
    }

    private var gamePickerSheet: some View {
        MatchGamePickerSheet(
            games: games,
            environment: environment,
            selectedId: selectedGameId,
            onPick: { game in
                withAnimation(.snappy) {
                    if let game {
                        selectedGameId = game.id; selectedGameTitle = game.title
                        if game.mode != mode && editingMatch == nil { setMode(game.mode) }
                    } else {
                        selectedGameId = nil; selectedGameTitle = nil
                    }
                }
                Haptics.selection()
            },
            onAdd: { title, kind in await addNewGame(title: title, kind: kind) }
        )
        .presentationDetents([.large])
    }

    /// User-initiated mode change (also used when a game decides the mode). Resets the outcome.
    private func setMode(_ newMode: GameMode) {
        guard newMode != mode else { return }
        mode = newMode
        resultType = newMode == .versus ? .win : .coopWin
        if newMode == .versus && winnerUid == nil { winnerUid = myUid }
    }

    private func syncWinnerToScores() {
        guard useScores, mode == .versus, resultType == .win, scoreMe != scoreFriend, let friend = selectedFriend else { return }
        winnerUid = scoreMe > scoreFriend ? myUid : friend.id
    }

    private var modeSection: some View {
        Section {
            Picker("Mode", selection: Binding(get: { mode }, set: { newMode in withAnimation(.snappy) { setMode(newMode) } })) {
                Text("Versus").tag(GameMode.versus)
                Text("Co-op").tag(GameMode.coop)
            }
            .adaptiveSegmentedStyle()
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        Section("Result") {
            if mode == .versus {
                Picker("Outcome", selection: $resultType) {
                    Text("Win").tag(MatchResult.Kind.win)
                    Text("Draw").tag(MatchResult.Kind.draw)
                }
                .adaptiveSegmentedStyle()

                if resultType == .win {
                    if let friend = selectedFriend {
                        Text("Who won?").font(.subheadline).foregroundStyle(.secondary)
                        HStack(spacing: Spacing.xl.rawValue) {
                            winnerButton(uid: myUid, name: "You", avatarName: me?.displayName, avatar: me?.avatar ?? AvatarConfig())
                            winnerButton(uid: friend.id, name: friend.displayName, avatar: friend.avatar)
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Text("Pick an opponent to choose the winner.").foregroundStyle(.secondary)
                    }
                }
            } else {
                Picker("Outcome", selection: $resultType) {
                    Text("We won").tag(MatchResult.Kind.coopWin)
                    Text("We lost").tag(MatchResult.Kind.coopLoss)
                    Text("Progress").tag(MatchResult.Kind.progress)
                }
                .adaptiveSegmentedStyle()

                if resultType == .progress {
                    VStack(alignment: .leading, spacing: Spacing.sm.rawValue) {
                        Text("Progress: \(Int(progressPercent))%")
                            .contentTransition(.numericText())
                        Slider(value: $progressPercent, in: 0...100, step: 1)
                            .accessibilityLabel("Progress percent")
                        TextField("Label (e.g. Chapter 5 of 14)", text: $progressLabel)
                    }
                }
            }
        }
    }

    private func winnerButton(uid: String, name: String, avatarName: String? = nil, avatar: AvatarConfig) -> some View {
        let isWinner = winnerUid == uid
        return Button {
            withAnimation(.snappy) { winnerUid = uid }
            Haptics.impact()
        } label: {
            VStack(spacing: Spacing.sm.rawValue) {
                AvatarView(config: avatar, expression: isWinner ? .smug : .shocked, size: 64, name: avatarName ?? name, id: uid, showsRing: isWinner)
                Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
                Image(systemName: isWinner ? "crown.fill" : "crown")
                    .foregroundStyle(isWinner ? Brand.gold : Color.secondary)
                    .symbolEffect(.bounce, value: isWinner)
            }
            .padding(Spacing.md.rawValue)
            .frame(minWidth: 96, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: Radius.lg.rawValue, style: .continuous)
                    .fill(isWinner ? Color.accentColor.opacity(0.18) : Color(.tertiarySystemFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.lg.rawValue, style: .continuous)
                    .strokeBorder(isWinner ? Color.accentColor : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name) won")
        .accessibilityAddTraits(isWinner ? [.isSelected] : [])
    }

    private var scoreSection: some View {
        Section {
            Toggle("Add score", isOn: $useScores.animation(.snappy))
            if useScores {
                Stepper("You: \(scoreMe)", value: $scoreMe, in: 0...999)
                Stepper("\(selectedFriend?.displayName ?? "Friend"): \(scoreFriend)", value: $scoreFriend, in: 0...999)
            }
        }
    }

    private var detailsSection: some View {
        Section("Details") {
            TextField("Add a note (e.g. close one)", text: $descriptionText)
            DatePicker("Played", selection: $playedAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
        }
    }

    private var primaryTitle: String {
        if savedMatch != nil { return uploads.hasFailures ? "Retry failed uploads" : "Done" }
        return editingMatch == nil ? "Save Match" : "Update Match"
    }

    private var mediaSection: some View {
        Section {
            if savedMatch == nil {
                PhotosPicker(selection: $pickerSelection, maxSelectionCount: max(1, MatchMediaDraft.maxItems - mediaDraft.drafts.count),
                             matching: .any(of: [.images, .videos])) {
                    Label(mediaDraft.drafts.isEmpty ? "Add photos or videos" : "Add more", systemImage: "photo.on.rectangle.angled")
                        .frame(minHeight: 44, alignment: .leading)
                }
                .disabled(!mediaDraft.canAddMore || mediaDraft.isLoading)
                .onChange(of: pickerSelection) { _, items in
                    guard !items.isEmpty else { return }
                    Task {
                        await mediaDraft.load(items)
                        pickerSelection = []
                    }
                }
            }
            if mediaDraft.isLoading {
                HStack { ProgressView(); Text("Loading…").foregroundStyle(.secondary) }
            }
            if let loadError = mediaDraft.loadError {
                Label(loadError, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Brand.warning)
            }
            if !uploads.pendingItems.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.md.rawValue) {
                        ForEach(uploads.pendingItems) { item in
                            MediaTile(thumbnail: mediaDraft.thumbnail(for: item.url), isVideo: item.type == .video,
                                      state: item.state,
                                      onRemove: item.state.isActive || item.state.isRetryable ? { uploads.cancelUpload(item.id); uploads.remove(item.id) } : nil,
                                      onRetry: { uploads.retry(item.id) })
                        }
                    }
                    .padding(.vertical, Spacing.xs.rawValue)
                }
                if uploads.isUploading {
                    ProgressView(value: uploads.overallProgress) {
                        Text(uploads.pendingItems.contains { $0.isPreparing } ? "Preparing video…" : "Uploading media…").font(.footnote)
                    }
                } else if uploads.hasFailures {
                    Label("Match saved. Some media didn't upload. Retry or tap Done to skip them.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Brand.warning)
                }
            } else if !mediaDraft.drafts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.md.rawValue) {
                        ForEach(mediaDraft.drafts) { draft in
                            MediaTile(thumbnail: draft.thumbnail, isVideo: draft.type == .video,
                                      onRemove: { withAnimation(.snappy) { mediaDraft.remove(draft.id) }; Haptics.selection() })
                        }
                    }
                    .padding(.vertical, Spacing.xs.rawValue)
                }
            }
        } header: {
            Text("Media")
        } footer: {
            if savedMatch == nil { Text("Up to \(MatchMediaDraft.maxItems). Uploaded after the match is saved. Videos are trimmed to \(StorageLimits.maxVideoSeconds) seconds.") }
            else if uploads.isUploading { Text("Tap Done to keep uploading in the background.") }
        }
    }

    // MARK: Data

    private func primaryAction() async {
        if savedMatch != nil {
            if uploads.hasFailures {
                isSaving = true
                await uploads.retryFailed(storageService: environment.storageService)
                await attachUploadedMedia()
                isSaving = false
                if !uploads.hasFailures { await finishAfterSave() }
            } else {
                dismiss()
            }
        } else {
            await saveMatch()
        }
    }

    private func finishAfterSave() async {
        savedCount += 1
        NotificationCenter.default.post(name: .matchesDidChange, object: nil)
        try? await Task.sleep(for: .milliseconds(250))
        dismiss()
    }

    /// Attach every successfully uploaded item to the saved match (idempotent).
    private func attachUploadedMedia() async {
        guard var match = savedMatch else { return }
        let uploaded = uploads.getSuccessfulUploads()
        guard !uploaded.isEmpty else { return }
        match.media = (editingMatch?.media ?? []) + uploaded
        do {
            try await environment.matchRepository.updateMatch(match)
        } catch {
            errorMessage = "Match saved, but attaching media failed: \(error.localizedDescription)"
        }
    }

    private func load() async {
        isLoading = true
        guard !myUid.isEmpty else { errorMessage = "Not signed in"; isLoading = false; return }
        me = try? await environment.userRepository.getUser(uid: myUid)
        if let tid = prefillTournamentId { tournamentTitle = (try? await environment.tournamentRepository.getTournament(id: tid))?.title }
        do {
            friends = try await environment.friendRepository.getFriends(uid: myUid)
            if let allowed = allowedOpponentIds, editingMatch == nil { friends = friends.filter { allowed.contains($0.id) } }
        } catch {
            errorMessage = "Couldn't load friends: \(error.localizedDescription)"
        }
        // My Games = library + games from my matches
        games = (try? await environment.gameRepository.getMyGames(uid: myUid, matchRepository: environment.matchRepository)) ?? []
        if games.isEmpty {
            games = (try? await environment.gameRepository.getLibraryGames(uid: myUid)) ?? []
        }

        if let m = editingMatch {
            selectedFriendId = m.participantIds.first { $0 != myUid }
            mode = m.mode
            resultType = m.result.type
            winnerUid = m.result.winnerUids?.first
            progressPercent = Double(m.result.progressPercent ?? 50)
            progressLabel = m.result.progressLabel ?? ""
            descriptionText = m.description ?? ""
            playedAt = m.playedAt
            if m.participants.contains(where: { $0.score != nil }) {
                useScores = true
                scoreMe = Int(m.participants.first { $0.uid == myUid }?.score ?? 0)
                scoreFriend = Int(m.participants.first { $0.uid != myUid }?.score ?? 0)
            }
            // Make sure an opponent who isn't (any longer) a friend still shows
            if let fid = selectedFriendId, !friends.contains(where: { $0.id == fid }),
               let u = try? await environment.userRepository.getUser(uid: fid) {
                friends.append(u)
            }
        } else {
            // Default to the most recent rival, else the first friend
            let recent = (try? await environment.matchRepository.getMatches(for: myUid)) ?? []
            // Always have a game: prefill > last played > first in library
            if selectedGameTitle == nil {
                // Default to the last played game for speed; the user can switch to "Casual match".
                if let last = recent.sorted(by: { $0.playedAt > $1.playedAt }).first(where: { $0.gameTitle != nil }) {
                    selectedGameId = last.gameId
                    selectedGameTitle = last.gameTitle
                } else if let first = games.first {
                    selectedGameId = first.id
                    selectedGameTitle = first.title
                }
            }
            let rivalId = recent
                .filter { $0.participantIds.count == 2 }
                .sorted { $0.playedAt > $1.playedAt }
                .compactMap { m in m.participantIds.first { $0 != myUid } }
                .first { id in friends.contains { $0.id == id } }
            selectedFriendId = prefillOpponentId.flatMap { id in friends.contains { $0.id == id } ? id : nil } ?? rivalId ?? friends.first?.id
            winnerUid = myUid
        }
        isLoading = false
    }

    // MARK: Counts toward a tournament (PRD §3)

    private var countsKey: String {
        "\(selectedGameId ?? "")|\(selectedFriendId ?? "")|\(prefillTournamentId ?? "")|\(editingMatch == nil)"
    }

    @ViewBuilder private var countsSection: some View {
        if !countCandidates.isEmpty && prefillTournamentId == nil && editingMatch == nil {
            Section { TournamentCountsToggle(candidates: countCandidates, selection: $countsTournamentId) }
        }
    }

    private func reloadCountCandidates() async {
        guard prefillTournamentId == nil, editingMatch == nil, let gid = selectedGameId,
              let friendId = selectedFriendId, !myUid.isEmpty else {
            countCandidates = []; countsTournamentId = nil; return
        }
        let found = await TournamentCountsOption.candidates(
            repository: environment.tournamentRepository, gameId: gid, uid: myUid, matchParticipantIds: [myUid, friendId])
        guard !Task.isCancelled else { return }
        countCandidates = found
        // Keep the user's choice if it is still valid; otherwise default ON for the first candidate.
        if let current = countsTournamentId, found.contains(where: { $0.id == current }) { return }
        countsTournamentId = found.first?.id
    }

    // MARK: Dismiss while uploading

    /// Done while uploads are still running: the match exists, so let the uploads finish in the
    /// background and append the media to it (nothing is orphaned, nothing the user saw is lost).
    /// Failed / cancelled leftovers lose their temp files.
    private func handOffUploadsIfNeeded() {
        guard let match = savedMatch else { return }
        guard uploads.isUploading else { uploads.discardSourceFiles(); return }
        handedOff = true
        let repo = environment.matchRepository
        let existingMedia = editingMatch?.media ?? []
        uploads.continueInBackground { items in
            var m = match
            m.media = existingMedia + items
            do { try await repo.updateMatch(m) } catch { print("Attaching background-uploaded media failed: \(error)") }
            NotificationCenter.default.post(name: .matchesDidChange, object: nil)
        }
    }

    private func addNewGame(title raw: String, kind: GameKind) async -> Bool {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        do {
            let game = try await environment.gameRepository.getOrCreateGame(
                title: title, kind: kind, mode: mode, createdBy: myUid)
            try? await environment.gameRepository.addToLibrary(uid: myUid, gameId: game.id)
            if !games.contains(where: { $0.id == game.id }) { games.append(game) }
            withAnimation(.snappy) {
                selectedGameId = game.id; selectedGameTitle = game.title
                if editingMatch == nil { setMode(game.mode) }
            }
            Haptics.selection()
            return true
        } catch {
            errorMessage = "Couldn't add game: \(error.localizedDescription)"
            return false
        }
    }

    private func saveMatch() async {
        guard !isSaving else { return }
        guard let friend = selectedFriend, !myUid.isEmpty else {
            errorMessage = "Please select who you played."
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let participantIds = [myUid, friend.id]
        let participants: [Participant] = (mode == .versus && useScores)
            ? [Participant(uid: myUid, score: Double(scoreMe)), Participant(uid: friend.id, score: Double(scoreFriend))]
            : [Participant(uid: myUid, score: nil), Participant(uid: friend.id, score: nil)]

        var winners: [String]?
        switch resultType {
        case .win: winners = [winnerUid == friend.id ? friend.id : myUid]
        case .coopWin, .coopLoss: winners = participantIds
        default: winners = nil
        }
        let isProgress = mode == .coop && resultType == .progress
        let result = MatchResult(
            type: resultType,
            winnerUids: winners,
            progressPercent: isProgress ? Int(progressPercent) : nil,
            progressLabel: isProgress && !progressLabel.isEmpty ? progressLabel : nil
        )
        let note = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()

        do {
            var savedId: String
            var base: Match
            if var existing = editingMatch {
                // participantIds are immutable: keep them as-is (2-player edits only)
                existing.participants = existing.participantIds.map { uid in
                    Participant(uid: uid, score: (mode == .versus && useScores) ? Double(uid == myUid ? scoreMe : scoreFriend) : nil)
                }
                existing.gameId = selectedGameId
                existing.gameTitle = selectedGameTitle
                existing.mode = mode
                existing.result = result
                existing.description = note.isEmpty ? nil : note
                existing.playedAt = playedAt
                existing.updatedAt = now
                try await environment.matchRepository.updateMatch(existing)
                savedId = existing.id
                base = existing
            } else {
                let match = Match(
                    id: "", // repository assigns an auto id
                    participantIds: participantIds,
                    participants: participants,
                    gameId: selectedGameId,
                    gameTitle: selectedGameTitle,
                    mode: mode,
                    result: result,
                    description: note.isEmpty ? nil : note,
                    media: [],
                    tournamentId: prefillTournamentId ?? countsTournamentId,
                    tournamentRound: prefillTournamentRound ?? countCandidates.first { $0.id == countsTournamentId }?.round,
                    playedAt: playedAt,
                    createdBy: myUid,
                    createdAt: now,
                    updatedAt: now
                )
                savedId = try await environment.matchRepository.createMatch(match)
                base = match
                base.id = savedId
            }
            savedMatch = base
            NotificationCenter.default.post(name: .matchesDidChange, object: nil)

            // Media goes up only now that the match doc exists
            if !mediaDraft.drafts.isEmpty {
                // The match is saved: release the Save lock so the sheet can be dismissed (Done hands
                // the running uploads to the background session) while the uploads run.
                isSaving = false
                uploads.addItems(mediaDraft.takeItems())
                await uploads.startUploads(forMatchId: savedId, storageService: environment.storageService)
                if handedOff { return }   // dismissed meanwhile: the background session attaches the media
                await attachUploadedMedia()
                if uploads.hasFailures { Haptics.error(); return }
            }
            await finishAfterSave()
        } catch {
            Haptics.error()
            errorMessage = "Couldn't save: \(error.localizedDescription)"
        }
    }
}

extension Notification.Name {
    /// Posted after a match is created, edited or deleted so lists can reload.
    static let matchesDidChange = Notification.Name("matchesDidChange")
}

// MARK: - Friend Chip Component

/// Horizontal avatar chip for friend selection
struct FriendChip: View {
    let friend: User
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Spacing.xs.rawValue) {
                AvatarView(config: friend.avatar, expression: isSelected ? .happy : .neutral, size: 52, name: friend.displayName, id: friend.id, showsRing: isSelected)
                Text(friend.displayName)
                    .font(.caption.weight(isSelected ? .bold : .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, Spacing.md.rawValue)
            .padding(.vertical, Spacing.sm.rawValue)
            .frame(minWidth: 64, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: Radius.md.rawValue, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(friend.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

#Preview {
    NewMatchSheet(environment: AppEnvironment(useInMemory: true))
}
