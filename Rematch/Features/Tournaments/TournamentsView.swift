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
    @ObservedObject var viewModel: TournamentsViewModel
    @EnvironmentObject var environment: AppEnvironment
    
    init(viewModel: TournamentsViewModel) {
        self.viewModel = viewModel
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
                            Button("Try Again") { Task { await reload() } }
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
            .task {
                // Load tournaments on appear
                await reload()
                if viewModel.tournaments.contains(where: { $0.status == .ongoing }) { selectedSegment = 1 }
                #if DEBUG
                if let seg = DebugLaunch.value(for: "-segment"), let n = Int(seg) { selectedSegment = n }
                #endif
                #if DEBUG
                if let key = DebugLaunch.value(for: "-openTournament") {
                    if let match = viewModel.tournaments.first(where: { $0.title == key || $0.id == key }) {
                        path.append(match)
                    } else if let byId = try? await viewModel.repository.getTournament(id: key) {
                        path.append(byId)  // e.g. to preview as a non-participant
                    }
                }
                #endif
            }
            .refreshable { await reload() }
        }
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
    
    func loadTournaments(for uid: String) async {
        isLoading = true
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

/// Friendly empty state with the dino mascot and a clear call to action.
struct TournamentsEmptyState: View {
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void
    
    @ScaledMetric(relativeTo: .largeTitle) private var mascotSize: CGFloat = 72
    
    var body: some View {
        VStack(spacing: 16) {
            Text("🦖")
                .font(.system(size: mascotSize))
                .accessibilityHidden(true)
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
