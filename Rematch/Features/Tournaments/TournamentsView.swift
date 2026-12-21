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
    @ObservedObject var viewModel: TournamentsViewModel
    @EnvironmentObject var environment: AppEnvironment
    
    init(viewModel: TournamentsViewModel) {
        self.viewModel = viewModel
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Segmented control for filtering
                Picker("Status", selection: $selectedSegment) {
                    Text("Upcoming").tag(0)
                    Text("Active").tag(1)
                    Text("Completed").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                
                Group {
                    if viewModel.isLoading {
                        ProgressView("Loading tournaments...")
                            .accessibilityLabel("Loading tournaments")
                    } else {
                        List {
                            let filteredTournaments = filteredTournamentsList
                            
                            if filteredTournaments.isEmpty {
                                EmptyStateView(
                                    title: emptyMessage,
                                    message: emptyDescription.isEmpty ? nil : emptyDescription
                                )
                            } else {
                                ForEach(filteredTournaments) { tournament in
                                    NavigationLink(value: tournament) {
                                        TournamentCard(tournament: tournament)
                                    }
                                    .accessibilityLabel("\(tournament.title), \(statusAccessibilityText(for: tournament.status)), progress \(tournament.coveredGameIds.count) of \(tournament.gameIds.count)")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Tournaments")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        viewModel.showCreateSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .accessibilityLabel("Create new tournament")
                    }
                }
            }
            .navigationDestination(for: Tournament.self) { tournament in
                TournamentDetailView(tournament: tournament, viewModel: TournamentDetailViewModel(tournament: tournament, repository: environment.tournamentRepository))
            }
            .task {
                // Load tournaments on appear
                if let uid = environment.authProvider.currentUserUid {
                    await viewModel.loadTournaments(for: uid)
                }
            }
            .refreshable {
                if let uid = environment.authProvider.currentUserUid {
                    await viewModel.loadTournaments(for: uid)
                }
            }
        }
        .sheet(isPresented: $viewModel.showCreateSheet) {
            CreateTournamentView(viewModel: viewModel.createViewModel) { tournament in
                Task {
                    do {
                        try await viewModel.repository.createTournament(tournament)
                        // Refresh the list after creating
                        if let uid = environment.authProvider.currentUserUid {
                            await viewModel.loadTournaments(for: uid)
                        }
                    } catch {
                        print("Failed to create tournament: \(error)")
                    }
                }
            }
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
    
    let repository: TournamentRepository
    let createViewModel: TournamentCreateViewModel
    
    init(repository: TournamentRepository) {
        self.repository = repository
        self.createViewModel = TournamentCreateViewModel()
    }
    
    func loadTournaments(for uid: String) async {
        isLoading = true
        do {
            tournaments = try await repository.getTournaments(for: uid)
        } catch {
            print("Failed to load tournaments: \(error)")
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
