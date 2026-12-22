//
//  TournamentDetailView.swift
//  Rematch
//
//  Live tournament detail: progress, game checklist, scoreboard, matches, history
//

import SwiftUI
import Combine

struct TournamentDetailView: View {
    /// @StateObject: the destination closure builds a new view model each time the list re-renders;
    /// the first one must live for the view's lifetime.
    @StateObject private var viewModel: TournamentDetailViewModel
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    
    @State private var logTarget: LogTarget?
    @State private var startTick = 0
    @State private var celebrate = false
    @State private var completionTick = 0
    @State private var showAllMatches = false
    @State private var retryToken = 0
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var actionError: String?
    @StateObject private var editViewModel = TournamentCreateViewModel()
    private let matchCap = 10
    
    struct LogTarget: Identifiable {
        let gameId: String
        let title: String
        var id: String { gameId }
    }
    
    init(tournament: Tournament, viewModel: TournamentDetailViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }
    
    private var tournament: Tournament { viewModel.tournament }
    
    var body: some View {
        ZStack {
            List {
                if tournament.status == .completed { resultSection }
                if tournament.status == .upcoming && viewModel.isParticipant { startSection }
                progressSection
                gamesSection
                if !viewModel.scores.isEmpty { scoreboardSection }
                matchesSection
                if !tournament.history.isEmpty { historySection }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.visible)
            
            if celebrate && !reduceMotion {
                ConfettiView()
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .navigationTitle(tournament.title)
        .navigationBarTitleDisplayMode(.large)
        .sensoryFeedback(.success, trigger: completionTick)
        .sensoryFeedback(.impact(weight: .medium), trigger: startTick)
        .toolbar {
            if viewModel.isParticipant {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { beginEdit() } label: { Label("Edit", systemImage: "pencil") }
                        if tournament.recurrence != .none {
                            Button { Task { await stopRepeating() } } label: { Label("Stop repeating", systemImage: "repeat.circle") }
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("Tournament actions")
                    }
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            CreateTournamentView(viewModel: editViewModel, editing: tournament) { edited in
                Task {
                    do {
                        try await environment.tournamentRepository.updateTournament(edited)
                        if edited.reminderTime != nil { try? await ReminderScheduler().scheduleReminder(for: edited) }
                        else { await TournamentReminderCoordinator().tournamentDeleted(edited.id) }
                    } catch { actionError = "Couldn't save your changes. Check your connection and try again." }
                }
            }
        }
        .confirmationDialog("Delete this tournament?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await deleteTournament() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This removes it for everyone in it. Matches you logged stay in your history.") }
        .alert("Something went wrong", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(actionError ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: .matchesDidChange)) { _ in
            Task { await viewModel.reloadMatches() }
        }
        .task(id: retryToken) {
            #if DEBUG
            Task {
                try? await Task.sleep(for: .milliseconds(800))
                if DebugLaunch.has("-debugLogAndComplete"), let g = tournament.gameIds.first(where: { !tournament.coveredGameIds.contains($0) }),
                   let me = environment.authProvider.currentUserUid, let other = tournament.participantIds.first(where: { $0 != me }) {
                    let m = Match(participantIds: [me, other], gameId: g, gameTitle: viewModel.title(for: g), mode: .versus,
                                  result: MatchResult(type: .win, winnerUids: [me], progressPercent: nil, progressLabel: nil),
                                  tournamentId: tournament.id, tournamentRound: tournament.round, createdBy: me)
                    try? await environment.matchRepository.createMatch(m)
                }
                if DebugLaunch.has("-openLogMatch"), let g = tournament.gameIds.first(where: { !tournament.coveredGameIds.contains($0) }) {
                    logTarget = LogTarget(gameId: g, title: viewModel.title(for: g))
                }
            }
            #endif
            await viewModel.observe()
        }
        .refreshable { await viewModel.reloadMatches() }
        .onChange(of: viewModel.completionEvents) { _, _ in
            completionTick += 1
            withAnimation(.snappy) { celebrate = true }
            Task {
                try? await Task.sleep(for: .seconds(4))
                withAnimation(.easeOut) { celebrate = false }
            }
        }
        .sheet(item: $logTarget) { target in
            NewMatchSheet(
                environment: environment,
                selectedGameId: target.gameId,
                selectedGameTitle: target.title,
                tournamentId: tournament.id,
                tournamentRound: tournament.round,
                allowedOpponentIds: Set(tournament.participantIds)
            )
        }
        .overlay {
            if viewModel.loadFailed {
                ContentUnavailableView {
                    Label("Couldn't load tournament", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("Try Again") { retryToken += 1 }
                        .buttonStyle(.borderedProminent)
                }
                .background(.background)
            }
        }
    }
    
    private func beginEdit() {
        editViewModel.title = tournament.title
        editViewModel.selectedParticipants = tournament.participantIds
        editViewModel.selectedGames = tournament.gameIds.map { Game(id: $0, title: viewModel.title(for: $0), kind: .board, mode: .versus, createdBy: tournament.createdBy, createdAt: Date()) }
        editViewModel.scheduledDate = tournament.scheduledDate
        editViewModel.recurrence = tournament.recurrence
        editViewModel.reminderTime = tournament.reminderTime
        showEdit = true
    }
    
    private func stopRepeating() async {
        var edited = tournament
        edited.recurrence = .none
        do { try await environment.tournamentRepository.updateTournament(edited) }
        catch { actionError = "Couldn't update the tournament. Check your connection and try again." }
    }
    
    private func deleteTournament() async {
        do {
            try await environment.tournamentRepository.deleteTournament(id: tournament.id)
            await TournamentReminderCoordinator().tournamentDeleted(tournament.id)
            dismiss()
        } catch { actionError = "Couldn't delete the tournament. Check your connection and try again." }
    }
    
    // MARK: Sections
    
    private var resultSection: some View {
        Section {
            HStack(spacing: 16) {
                Image(systemName: "trophy.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Brand.gold)
                    .symbolEffect(.bounce, value: completionTick)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tournament complete!")
                        .font(.headline)
                    Text(viewModel.resultText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(Brand.gold.opacity(0.15))
    }
    
    private var startSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Label("Not started", systemImage: "clock")
                    .font(.headline)
                Text("Matches only count once the tournament has started.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    Task { if await viewModel.start() { startTick += 1 } else { actionError = "Couldn't start the tournament. Check your connection and try again." } }
                } label: {
                    Label("Start Tournament", systemImage: "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 4)
        }
    }
    
    private func iconText(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text)
        }
    }

    private var progressSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                let counts = Text("\(tournament.coveredGameIds.count)/\(tournament.gameIds.count)")
                    .font(.title.bold())
                    .contentTransition(.numericText())
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        counts
                        Text("games played").foregroundStyle(.secondary)
                        if tournament.recurrence != .none {
                            iconText("Round \(tournament.round)", "arrow.triangle.2.circlepath")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        counts
                        Text("games played").foregroundStyle(.secondary)
                        Spacer()
                        if tournament.recurrence != .none {
                            iconText("Round \(tournament.round)", "arrow.triangle.2.circlepath")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                    }
                }
                TournamentProgressBar(
                    covered: tournament.coveredGameIds.count,
                    total: tournament.gameIds.count,
                    tint: tournament.status == .completed ? Brand.gold : Color.accentColor
                )
                if let date = tournament.scheduledDate {
                    iconText(date.formatted(.dateTime.weekday().month().day()), "calendar")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .animation(.snappy, value: tournament.coveredGameIds.count)
        }
    }
    
    private var gamesSection: some View {
        Section {
            ForEach(tournament.gameIds, id: \.self) { gameId in
                let covered = tournament.coveredGameIds.contains(gameId)
                let title = viewModel.title(for: gameId)
                HStack(spacing: 12) {
                    Image(systemName: covered ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(covered ? Brand.forest : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        if covered, let winner = viewModel.winnerName(forGame: gameId) {
                            Text(winner)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if tournament.status == .ongoing && !covered {
                        Button("Log Match") {
                            logTarget = LogTarget(gameId: gameId, title: title)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .disabled(!viewModel.isParticipant)
                        .accessibilityLabel("Log match for \(title)")
                        .accessibilityHint(viewModel.isParticipant ? "" : "Only players in this tournament can log matches")
                    }
                }
                // .contain keeps the Log Match button separately activatable for VoiceOver
                .accessibilityElement(children: .contain)
                .accessibilityValue(covered ? "Played" : "Not played yet")
            }
        } header: {
            Text("Games")
        } footer: {
            if !viewModel.isParticipant && tournament.status == .ongoing {
                Label("Only players in this tournament can log matches.", systemImage: "lock.fill")
            }
        }
    }
    
    private var scoreboardSection: some View {
        Section("Scoreboard") {
            ForEach(viewModel.scores) { entry in
                HStack(spacing: 12) {
                    if let avatar = entry.avatar {
                        AvatarView(config: avatar, size: 36, name: entry.name, id: entry.uid)
                    } else {
                        Image(systemName: "person.circle.fill")
                            .font(.title)
                            .foregroundStyle(.secondary)
                    }
                    Text(entry.name)
                    if entry.isLeader {
                        Image(systemName: "crown.fill")
                            .foregroundStyle(Brand.gold)
                            .accessibilityHidden(true)
                    }
                    Spacer()
                    Text("\(entry.wins)")
                        .font(.title3.bold())
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(entry.wins == 1 ? "win" : "wins")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(entry.name), \(entry.wins) \(entry.wins == 1 ? "win" : "wins")\(entry.isLeader ? ", leading" : "")")
            }
        }
    }
    
    private var matchesSection: some View {
        Section {
            if viewModel.matches.isEmpty {
                Text("No matches logged yet")
                    .foregroundStyle(.secondary)
            } else {
                let visible = showAllMatches ? viewModel.matches : Array(viewModel.matches.prefix(matchCap))
                ForEach(visible) { match in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(match.gameTitle ?? viewModel.title(for: match.gameId ?? ""))
                            Text("\(viewModel.opponentText(for: match)) · \(match.playedAt.formatted(.dateTime.month(.abbreviated).day()))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(viewModel.resultText(for: match))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
                if viewModel.matches.count > matchCap {
                    Button(showAllMatches ? "Show fewer" : "Show all \(viewModel.matches.count) matches") {
                        withAnimation(.snappy) { showAllMatches.toggle() }
                    }
                    .frame(minHeight: 44)
                }
            }
        } header: {
            Text("Matches")
        }
    }
    
    private var historySection: some View {
        Section("History") {
            ForEach(tournament.history, id: \.round) { entry in
                HStack {
                    Text("Round \(entry.round)")
                    Spacer()
                    Text(viewModel.winnerText(entry.winnerUids))
                        .foregroundStyle(.secondary)
                    Text(entry.completedAt.formatted(.dateTime.month().day()))
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - View model

@MainActor
final class TournamentDetailViewModel: ObservableObject {
    struct ScoreEntry: Identifiable {
        let uid: String
        let name: String
        let avatar: AvatarConfig?
        let wins: Int
        let isLeader: Bool
        var id: String { uid }
    }
    
    @Published private(set) var tournament: Tournament
    @Published private(set) var matches: [Match] = []
    @Published private(set) var scores: [ScoreEntry] = []
    @Published private(set) var loadFailed = false
    private var hasLoaded = false
    /// Increments each time the tournament transitions to completed while being observed.
    @Published private(set) var completionEvents = 0
    
    private let tournamentRepository: TournamentRepository
    private let matchRepository: MatchRepository?
    private let gameRepository: GameRepository?
    private let userRepository: UserRepository?
    private let currentUid: String?
    
    private var users: [String: User] = [:]
    private var gameTitles: [String: String] = [:]
    
    init(tournament: Tournament, repository: TournamentRepository,
         matchRepository: MatchRepository? = nil, gameRepository: GameRepository? = nil,
         userRepository: UserRepository? = nil, currentUid: String? = nil) {
        self.tournament = tournament
        self.tournamentRepository = repository
        self.matchRepository = matchRepository
        self.gameRepository = gameRepository
        self.userRepository = userRepository
        self.currentUid = currentUid
    }
    
    convenience init(tournament: Tournament, environment: AppEnvironment) {
        self.init(tournament: tournament, repository: environment.tournamentRepository,
                  matchRepository: environment.matchRepository, gameRepository: environment.gameRepository,
                  userRepository: environment.userRepository, currentUid: environment.authProvider.currentUserUid)
    }
    
    // MARK: Observation
    
    func observe() async {
        loadFailed = false
        await loadLookups()
        await reloadMatches()
        do {
            for try await updated in tournamentRepository.observeTournament(id: tournament.id) {
                let wasCompleted = tournament.status == .completed
                let changed = updated != tournament
                tournament = updated
                // Any change of the tournament doc (coverage, status, round) can mean new/edited/deleted matches.
                if changed { await reloadMatches() }
                if updated.status == .completed && !wasCompleted { completionEvents += 1 }
                recomputeScores()
            }
        } catch {
            loadFailed = !hasLoaded || matches.isEmpty
        }
    }
    
    func reloadMatches() async {
        guard let matchRepository else { recomputeScores(); return }
        do {
            matches = try await matchRepository.getMatches(forTournamentId: tournament.id, round: tournament.round)
            loadFailed = false
            hasLoaded = true
            await loadGameTitles()
        } catch {
            // Initial load failures show the error state; a failed refresh keeps what is on screen.
            if !hasLoaded { loadFailed = true }
        }
        recomputeScores()
    }
    
    /// Returns true on success; the caller shows an alert on failure (no success haptic).
    func start() async -> Bool {
        do {
            try await tournamentRepository.startTournament(id: tournament.id)
            if let fresh = try await tournamentRepository.getTournament(id: tournament.id) { tournament = fresh }
            return true
        } catch {
            return false
        }
    }
    
    // MARK: Lookups
    
    private func loadLookups() async {
        guard let userRepository else { return }
        for uid in tournament.participantIds where users[uid] == nil {
            if let user = try? await userRepository.getUser(uid: uid) { users[uid] = user }
        }
        await loadGameTitles()
    }
    
    private func loadGameTitles() async {
        guard let gameRepository else { return }
        for id in tournament.gameIds where gameTitles[id] == nil {
            if let game = try? await gameRepository.getGame(id: id) { gameTitles[id] = game.title }
        }
    }
    
    func name(for uid: String) -> String {
        if uid == currentUid { return "You" }
        return users[uid]?.displayName ?? "Player"
    }
    
    func title(for gameId: String) -> String {
        if let title = gameTitles[gameId] { return title }
        if let match = matches.first(where: { $0.gameId == gameId }), let t = match.gameTitle { return t }
        return gameId.replacingOccurrences(of: "-", with: " ").capitalized
    }
    
    // MARK: Derived text
    
    func winnerText(_ uids: [String]?) -> String {
        guard let uids, !uids.isEmpty else { return "Draw — rematch?" }
        return "Winner: " + uids.map(name(for:)).joined(separator: ", ")
    }
    
    var resultText: String { winnerText(tournament.history.last?.winnerUids) }
    
    func winnerName(forGame gameId: String) -> String? {
        // Several counted matches for one game are allowed: show the latest.
        guard let match = matches.filter({ $0.gameId == gameId && TournamentEngine.isCountedResult($0.result) })
            .max(by: { $0.playedAt < $1.playedAt }) else { return nil }
        switch match.result.type {
        case .win:
            guard let winners = match.result.winnerUids, !winners.isEmpty else { return nil }
            return "Won by " + winners.map(name(for:)).joined(separator: ", ")
        case .draw: return "Draw"
        case .coopWin: return "Team victory"
        case .coopLoss: return "Team defeat"
        case .progress: return nil
        }
    }
    
    var isParticipant: Bool {
        // Previews/tests without a signed-in uid keep the controls enabled.
        guard let currentUid else { return true }
        return tournament.participantIds.contains(currentUid)
    }
    
    /// "vs Sam Chen" for a participant; "A vs B" for a spectator.
    func opponentText(for match: Match) -> String {
        let others = match.participantIds.filter { $0 != currentUid }
        if match.participantIds.contains(currentUid ?? "") {
            return "vs " + (others.map(name(for:)).joined(separator: ", "))
        }
        return match.participantIds.map(name(for:)).joined(separator: " vs ")
    }
    
    func resultText(for match: Match) -> String {
        switch match.result.type {
        case .win:
            let winners = match.result.winnerUids ?? []
            if winners == [currentUid ?? ""] { return "You won" }
            return winners.map(name(for:)).joined(separator: ", ") + " won"
        case .draw: return "Draw"
        case .coopWin: return "Team victory"
        case .coopLoss: return "Team defeat"
        case .progress: return match.result.progressLabel ?? "Progress \(match.result.progressPercent ?? 0)%"
        }
    }
    
    private func recomputeScores() {
        var wins: [String: Int] = Dictionary(uniqueKeysWithValues: tournament.participantIds.map { ($0, 0) })
        let participants = Set(tournament.participantIds)
        for match in matches where TournamentEngine.isCountedResult(match.result) {
            switch match.result.type {
            case .win: (match.result.winnerUids ?? []).filter(participants.contains).forEach { wins[$0, default: 0] += 1 }
            case .coopWin: match.participantIds.filter(participants.contains).forEach { wins[$0, default: 0] += 1 }
            default: break
            }
        }
        let top = wins.values.max() ?? 0
        let leaders = wins.filter { $0.value == top }.count
        scores = tournament.participantIds
            .map { uid in
                ScoreEntry(uid: uid, name: name(for: uid), avatar: users[uid]?.avatar,
                           wins: wins[uid] ?? 0, isLeader: top > 0 && wins[uid] == top && leaders == 1)
            }
            .sorted { $0.wins > $1.wins }
    }
}

// MARK: - Previews

#Preview("Detail - Ongoing") {
    let env = AppEnvironment(useInMemory: true)
    let tournament = Tournament(
        id: "tournament_gamenight_001", participantIds: ["user_raptor_001", "user_tricera_002"],
        title: "Game Night", gameIds: ["chess", "mario-kart", "catan"], coveredGameIds: ["chess", "mario-kart"],
        status: .ongoing, scheduledDate: Date().addingTimeInterval(86400 * 7), recurrence: .weekly,
        round: 1, createdBy: "user_raptor_001")
    NavigationStack {
        TournamentDetailView(tournament: tournament,
                             viewModel: TournamentDetailViewModel(tournament: tournament, environment: env))
    }
    .environmentObject(env)
}

#Preview("Detail - Completed") {
    let env = AppEnvironment(useInMemory: true)
    let tournament = Tournament(
        id: "tournament_quick_001", participantIds: ["user_raptor_001", "user_tricera_002"],
        title: "Quick Matches", gameIds: ["chess"], coveredGameIds: ["chess"], status: .completed,
        history: [TournamentHistoryEntry(round: 1, completedAt: Date(), winnerUids: ["user_raptor_001"])],
        createdBy: "user_raptor_001")
    NavigationStack {
        TournamentDetailView(tournament: tournament,
                             viewModel: TournamentDetailViewModel(tournament: tournament, environment: env))
    }
    .environmentObject(env)
}
