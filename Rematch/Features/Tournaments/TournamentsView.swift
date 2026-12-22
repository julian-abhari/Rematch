//
//  TournamentsView.swift
//  Rematch
//
//  Tournaments tab - list of user's tournaments by status
//

import SwiftUI
import Combine

struct TournamentsView: View {
    @State private var selectedSegment = 0
    @State private var path = NavigationPath()
    @State private var createError: String?
    /// `@StateObject` keeps the FIRST view model for the view's lifetime: the tab shell builds a new
    /// `TournamentsViewModel` on every re-render, and a plain @ObservedObject would swap it
    /// (list + create-sheet draft reset). Later instances passed to `init` are ignored.
    @StateObject private var viewModel: TournamentsViewModel
    @State private var retryToken = 0
    @State private var pendingDelete: Tournament?
    @State private var actionError: String?
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject var environment: AppEnvironment
    
    init(viewModel: TournamentsViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }
    
    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                // Segmented control for filtering
                Picker("Status", selection: $selectedSegment) {
                    Text("Upcoming").tag(0)
                    Text("Active").tag(1)
                    Text("Completed").tag(2)
                }
                .adaptiveSegmentedStyle()
                .padding(.horizontal)
                
                .padding(.vertical, 8)
                
                Group {
                    if viewModel.isLoading && viewModel.tournaments.isEmpty {
                        ProgressView("Loading tournaments…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = viewModel.errorMessage, viewModel.tournaments.isEmpty {
                        ContentUnavailableView {
                            Label("Couldn't load tournaments", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(error)
                        } actions: {
                            Button("Try Again") { retryToken += 1 }
                                .buttonStyle(.borderedProminent)
                        }
                    } else {
                        let filtered = filteredTournamentsList
                        if filtered.isEmpty {
                            TournamentsEmptyState(
                                title: emptyMessage,
                                message: emptyDescription,
                                actionTitle: "Start a tournament"
                            ) { viewModel.showCreateSheet = true }
                        } else {
                            List {
                                ForEach(filtered) { tournament in
                                    ZStack {
                                        // Hidden link keeps navigation + accessibility without the system chevron outside the card.
                                        NavigationLink(value: tournament) { EmptyView() }.opacity(0)
                                        TournamentCard(tournament: tournament, showsChevron: true)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) { pendingDelete = tournament } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                    .swipeActions(edge: .leading) {
                                        if tournament.status == .upcoming {
                                            Button { Task { await start(tournament) } } label: {
                                                Label("Start", systemImage: "play.fill")
                                            }
                                            .tint(.green)
                                        }
                                    }
                                    .contextMenu {
                                        if tournament.status == .upcoming {
                                            Button { Task { await start(tournament) } } label: { Label("Start", systemImage: "play.fill") }
                                        }
                                        Button(role: .destructive) { pendingDelete = tournament } label: { Label("Delete", systemImage: "trash") }
                                    }
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(.isButton)
                                    .accessibilityHint("Opens tournament")
                                    .accessibilityLabel("\(tournament.title), \(statusAccessibilityText(for: tournament.status)), progress \(tournament.coveredGameIds.count) of \(tournament.gameIds.count)")
                                }
                            }
                            .listStyle(.plain)
                            .scrollContentBackground(.hidden)
                            .background(Color(.systemGroupedBackground))
                        }
                    }
                }
                .animation(.snappy, value: selectedSegment)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Tournaments")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        viewModel.showCreateSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("Create new tournament")
                    }
                }
            }
            .navigationDestination(for: Tournament.self) { tournament in
                TournamentDetailView(tournament: tournament, viewModel: TournamentDetailViewModel(tournament: tournament, environment: environment))
            }
            .task(id: retryToken) {
                // Live list: no stale cards after Start / match changes in detail.
                guard let uid = environment.authProvider.currentUserUid else { return }
                var first = true
                for await tournaments in viewModel.observe(for: uid) {
                    if first {
                        first = false
                        if tournaments.contains(where: { $0.status == .ongoing }) { selectedSegment = 1 }
                        #if DEBUG
                        if let seg = DebugLaunch.value(for: "-segment"), let n = Int(seg) { selectedSegment = n }
                        if let key = DebugLaunch.value(for: "-openTournament") {
                            if let match = tournaments.first(where: { $0.title == key || $0.id == key }) {
                                path.append(match)
                            } else if let byId = try? await viewModel.repository.getTournament(id: key) {
                                path.append(byId)  // e.g. to preview as a non-participant
                            }
                        }
                        #endif
                    }
                    await TournamentReminderCoordinator().reconcile(visible: tournaments)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .matchesDidChange)) { _ in
                Task { await reload() }
            }
            .onChange(of: scenePhase) { _, phase in
                // Reminders are one-shot per occurrence: top them up whenever the app comes forward.
                if phase == .active { Task { await reload() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: .openTournamentFromReminder)) { note in
                openFromReminder(note.object as? String)
            }
            .onAppear { openFromReminder(ReminderNotificationDelegate.shared.takePendingTournamentId()) }
            .refreshable { await reload() }
        }
        .confirmationDialog("Delete this tournament?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { tournament in
            Button("Delete \(tournament.title)", role: .destructive) { Task { await delete(tournament) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This removes it for everyone in it. Matches you logged stay in your history.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(actionError ?? "") }
        .alert("Couldn't create tournament", isPresented: Binding(get: { createError != nil }, set: { if !$0 { createError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(createError ?? "") }
        .sheet(isPresented: $viewModel.showCreateSheet) {
            CreateTournamentView(viewModel: viewModel.createViewModel) { tournament in
                Task {
                    do {
                        try await viewModel.repository.createTournament(tournament)
                        if tournament.reminderTime != nil {
                            try? await ReminderScheduler().scheduleReminder(for: tournament)
                        }
                        viewModel.createViewModel.reset()
                        // Refresh the list after creating
                        await reload()
                        selectedSegment = 0
                    } catch {
                        createError = "Couldn't create the tournament. Check your connection and try again."
                    }
                }
            }
        }
    }
    
    private func reload() async {
        if let uid = environment.authProvider.currentUserUid {
            await viewModel.loadTournaments(for: uid)
            await TournamentReminderCoordinator().reconcile(visible: viewModel.tournaments)
        }
    }
    
    private func start(_ tournament: Tournament) async {
        do {
            try await viewModel.repository.startTournament(id: tournament.id)
            selectedSegment = 1
            await reload()
        } catch {
            actionError = "Couldn't start the tournament. Check your connection and try again."
        }
    }
    
    private func delete(_ tournament: Tournament) async {
        do {
            try await viewModel.repository.deleteTournament(id: tournament.id)
            await TournamentReminderCoordinator().tournamentDeleted(tournament.id)
            await reload()
        } catch {
            actionError = "Couldn't delete the tournament. Check your connection and try again."
        }
    }
    
    private func openFromReminder(_ id: String?) {
        guard let id else { return }
        Task {
            if let t = try? await viewModel.repository.getTournament(id: id) { path = NavigationPath([t]) }
        }
    }
    
    private var filteredTournamentsList: [Tournament] {
        switch selectedSegment {
        case 0:
            viewModel.tournaments.filter { $0.status == .upcoming }
        case 1:
            viewModel.tournaments.filter { $0.status == .ongoing }
        case 2:
            viewModel.tournaments.filter { $0.status == .completed }
        default:
            []
        }
    }
    
    private var emptyMessage: String {
        switch selectedSegment {
        case 0:
            "No upcoming tournaments"
        case 1:
            "No ongoing tournaments"
        case 2:
            "No completed tournaments"
        default:
            "No tournaments"
        }
    }
    
    private var emptyDescription: String {
        switch selectedSegment {
        case 0:
            "Pick a friend and a few games, and see who comes out on top."
        case 1:
            "Start one and every match you log counts toward it."
        case 2:
            "Finished tournaments and their winners show up here."
        default:
            ""
        }
    }
    
    private func statusAccessibilityText(for status: TournamentStatus) -> String {
        switch status {
        case .upcoming:
            return "upcoming"
        case .ongoing:
            return "ongoing"
        case .completed:
            return "completed"
        }
    }
}

/// View model for tournaments list
@MainActor
final class TournamentsViewModel: ObservableObject {
    @Published var tournaments: [Tournament] = []
    @Published var isLoading: Bool = false
    @Published var showCreateSheet: Bool = false
    @Published var errorMessage: String?
    
    let repository: TournamentRepository
    let createViewModel: TournamentCreateViewModel
    
    init(repository: TournamentRepository) {
        self.repository = repository
        self.createViewModel = TournamentCreateViewModel()
        #if DEBUG
        self.showCreateSheet = DebugLaunch.has("-openCreateTournament")
        #endif
    }
    
    /// Live list. Listener errors become `errorMessage` (error state with Retry), never an empty list.
    func observe(for uid: String) -> AsyncStream<[Tournament]> {
        AsyncStream { continuation in
            let task = Task { @MainActor in
                isLoading = tournaments.isEmpty
                do {
                    #if DEBUG
                    if DebugLaunch.has("-simulateTournamentError") { throw URLError(.notConnectedToInternet) }
                    #endif
                    for try await list in repository.observeTournaments(for: uid) {
                        tournaments = list
                        errorMessage = nil
                        isLoading = false
                        continuation.yield(list)
                    }
                } catch {
                    errorMessage = "Check your connection and try again."
                    isLoading = false
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
    
    func loadTournaments(for uid: String) async {
        do {
            #if DEBUG
            if DebugLaunch.has("-simulateTournamentError") { throw URLError(.notConnectedToInternet) }
            #endif
            tournaments = try await repository.getTournaments(for: uid)
            errorMessage = nil
        } catch {
            errorMessage = "Check your connection and try again."
        }
        isLoading = false
    }
}

#Preview("Tournaments - Ongoing") {
    let repository = InMemoryTournamentRepository()
    let viewModel = TournamentsViewModel(repository: repository)
    
    // Load seed data
    Task {
        await viewModel.loadTournaments(for: "user_raptor_001")
    }
    
    return TournamentsView(viewModel: viewModel)
}

#Preview("Tournaments - Empty") {
    let viewModel = TournamentsViewModel(repository: InMemoryTournamentRepository())
    viewModel.tournaments = []  // Clear to show empty state
    
    return TournamentsView(viewModel: viewModel)
}

#Preview("Tournaments - Loading") {
    let viewModel = TournamentsViewModel(repository: InMemoryTournamentRepository())
    viewModel.isLoading = true
    
    return TournamentsView(viewModel: viewModel)
}

#Preview("Tournaments - Completed Segment") {
    let repository = InMemoryTournamentRepository()
    let viewModel = TournamentsViewModel(repository: repository)
    
    // Load seed data with completed tournaments
    Task {
        await viewModel.loadTournaments(for: "user_raptor_001")
    }
    
    var view = TournamentsView(viewModel: viewModel)
    // Simulate selected segment change via a workaround for preview
    return view
}

/// Friendly empty state with a symbol illustration and a clear call to action.
struct TournamentsEmptyState: View {
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void
    
    @ScaledMetric(relativeTo: .largeTitle) private var artSize: CGFloat = 96
    
    var body: some View {
        VStack(spacing: 16) {
            EmptyStateArt(symbol: "trophy.fill", size: artSize)
            VStack(spacing: 8) {
                Text(title).font(.title3.bold()).multilineTextAlignment(.center)
                Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button(action: action) {
                Label(actionTitle, systemImage: "trophy.fill")
                    .frame(minHeight: 44)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

#Preview("Empty state") {
    TournamentsEmptyState(title: "No upcoming tournaments", message: "Pick a friend and a few games.", actionTitle: "Start a tournament") {}
}
