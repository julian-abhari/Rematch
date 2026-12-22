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
                .pickerStyle(.segmented)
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
                            ContentUnavailableView {
                                Label(emptyMessage, systemImage: "trophy")
                            } description: {
                                Text(emptyDescription)
                            } actions: {
                                Button("Create Tournament") { viewModel.showCreateSheet = true }
                                    .buttonStyle(.borderedProminent)
                            }
                        } else {
                            List {
                                ForEach(filtered) { tournament in
                                    NavigationLink(value: tournament) {
                                        TournamentCard(tournament: tournament)
                                    }
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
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
                if let key = DebugLaunch.value(for: "-openTournament"),
                   let match = viewModel.tournaments.first(where: { $0.title == key || $0.id == key }) {
                    path.append(match)
                }
                #endif
            }
            .refreshable { await reload() }
        }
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
                        viewModel.errorMessage = "Couldn't create the tournament. Check your connection and try again."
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
            "Create a tournament to challenge your friends!"
        case 1, 2:
            "Tournaments will appear here as you play"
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
