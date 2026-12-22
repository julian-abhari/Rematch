//
//  MatchesView.swift
//  Rematch
//
//  All of my matches with search and filters (game, result, tournament)
//

import SwiftUI

struct MatchesView: View {
    let environment: AppEnvironment
    var embedded = false

    @State private var allMatches: [Match] = []
    @State private var directory: [User] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showNewMatchSheet = false

    @State private var searchText = ""
    @State private var selectedGameId: String?
    @State private var selectedResultType: MatchFilter.ResultType?
    @State private var selectedTournamentId: String?
    @State private var tournamentTitles: [String: String] = [:]

    private var myUid: String { environment.authProvider.currentUserUid ?? "" }

    // MARK: Derived data

    private var availableGames: [(id: String, title: String)] {
        var seen = Set<String>()
        return allMatches.compactMap { m -> (String, String)? in
            guard let id = m.gameId, let t = m.gameTitle, seen.insert(id).inserted else { return nil }
            return (id, t)
        }.sorted { $0.1 < $1.1 }
    }

    private var availableTournamentIds: [String] {
        Array(Set(allMatches.compactMap(\.tournamentId))).sorted()
    }

    private func name(_ uid: String) -> String {
        uid == myUid ? "you" : (directory.first { $0.id == uid }?.displayName ?? "")
    }

    private var filteredMatches: [Match] {
        var result = allMatches
        if let g = selectedGameId { result = result.filter { $0.gameId == g } }
        if let t = selectedResultType { result = result.filter { matches($0.result, t) } }
        if let tid = selectedTournamentId { result = result.filter { $0.tournamentId == tid } }
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            result = result.filter { m in
                (m.gameTitle ?? "").lowercased().contains(q)
                || (m.description ?? "").lowercased().contains(q)
                || m.participantIds.contains { name($0).lowercased().contains(q) }
            }
        }
        return result.sorted { $0.playedAt > $1.playedAt }
    }

    private func matches(_ r: MatchResult, _ type: MatchFilter.ResultType) -> Bool {
        switch type {
        case .wins: return (r.type == .win && (r.winnerUids ?? []).contains(myUid)) || r.type == .coopWin
        case .losses: return (r.type == .win && !(r.winnerUids ?? []).contains(myUid)) || r.type == .coopLoss
        case .draws: return r.type == .draw
        case .progress: return r.type == .progress
        }
    }

    private var hasActiveFilters: Bool {
        selectedGameId != nil || selectedResultType != nil || selectedTournamentId != nil || !searchText.isEmpty
    }

    // MARK: Body

    var body: some View {
        OptionalNavigationStack(embedded: embedded) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md.rawValue) {
                    filterBar
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(Brand.heart)
                    }
                    content
                }
                .padding(.horizontal, Spacing.lg.rawValue)
                .padding(.bottom, Spacing.xl.rawValue)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Matches")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, prompt: "Search game, friend or note")
            .refreshable { await load() }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showNewMatchSheet = true } label: {
                        Image(systemName: "plus").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("New match")
                }
            }
            .sheet(isPresented: $showNewMatchSheet) { NewMatchSheet(environment: environment) }
            .task {
                #if DEBUG
                if let r = DebugLaunch.value(after: "-matchesFilter") {
                    selectedResultType = MatchFilter.ResultType.allCases.first { $0.displayName.lowercased() == r }
                }
                if let q = DebugLaunch.value(after: "-matchesSearch") { searchText = q }
                #endif
                await load()
            }
            .onReceive(NotificationCenter.default.publisher(for: .matchesDidChange)) { _ in
                Task { await load() }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && allMatches.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(.top, Spacing.xxl.rawValue)
        } else if filteredMatches.isEmpty {
            ContentUnavailableView {
                Label(allMatches.isEmpty ? "No matches yet" : "No matching results",
                      systemImage: allMatches.isEmpty ? "trophy" : "line.3.horizontal.decrease.circle")
            } description: {
                Text(allMatches.isEmpty ? "Log your first match to start keeping score." : "Try adjusting your filters.")
            } actions: {
                if allMatches.isEmpty {
                    Button("Log a match") { showNewMatchSheet = true }.buttonStyle(.borderedProminent)
                } else {
                    Button("Clear filters") { clearFilters() }.buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Spacing.xl.rawValue)
        } else {
            LazyVStack(spacing: Spacing.sm.rawValue) {
                ForEach(filteredMatches, id: \.id) { match in
                    MatchRow(match: match, currentUid: myUid, environment: environment, friends: directory)
                }
            }
            .animation(.snappy, value: filteredMatches.map(\.id))
        }
    }

    // MARK: Filters

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.sm.rawValue) {
                Menu {
                    Button("All games") { selectedGameId = nil }
                    ForEach(availableGames, id: \.id) { g in
                        Button { selectedGameId = (selectedGameId == g.id ? nil : g.id) } label: {
                            if selectedGameId == g.id { Label(g.title, systemImage: "checkmark") } else { Text(g.title) }
                        }
                    }
                } label: {
                    chip(availableGames.first { $0.id == selectedGameId }?.title ?? "Game",
                         active: selectedGameId != nil, icon: "gamecontroller.fill")
                }

                Menu {
                    Button("All results") { selectedResultType = nil }
                    ForEach(MatchFilter.ResultType.allCases, id: \.self) { type in
                        Button { selectedResultType = (selectedResultType == type ? nil : type) } label: {
                            if selectedResultType == type { Label(type.displayName, systemImage: "checkmark") } else { Text(type.displayName) }
                        }
                    }
                } label: {
                    chip(selectedResultType?.displayName ?? "Result", active: selectedResultType != nil, icon: "checkmark.circle.fill")
                }

                if !availableTournamentIds.isEmpty {
                    Menu {
                        Button("All matches") { selectedTournamentId = nil }
                        ForEach(availableTournamentIds, id: \.self) { id in
                            Button(tournamentTitles[id] ?? "Tournament") { selectedTournamentId = (selectedTournamentId == id ? nil : id) }
                        }
                    } label: {
                        chip(selectedTournamentId.flatMap { tournamentTitles[$0] } ?? "Tournament", active: selectedTournamentId != nil, icon: "trophy.fill")
                    }
                }

                if hasActiveFilters {
                    Button("Clear", role: .destructive) { clearFilters() }
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
            }
            .animation(.snappy, value: hasActiveFilters)
            .padding(.vertical, Spacing.xs.rawValue)
            .padding(.trailing, Spacing.xl.rawValue)
        }
        // Trailing fade = "there's more" scroll cue
        .mask(HStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 24)
        })
    }

    private func chip(_ title: String, active: Bool, icon: String) -> some View {
        HStack(spacing: Spacing.xs.rawValue + 2) {
            Image(systemName: icon).font(.caption)
            Text(title).font(.subheadline.weight(.medium))
            Image(systemName: "chevron.down").font(.caption2)
        }
        .padding(.horizontal, Spacing.md.rawValue)
        .frame(minHeight: 44)
        .background(Capsule().fill(active ? Color.accentColor : Color(.tertiarySystemFill)))
        .foregroundStyle(active ? Color.white : Color.primary)
    }

    private func clearFilters() {
        withAnimation(.snappy) {
            selectedGameId = nil; selectedResultType = nil; selectedTournamentId = nil; searchText = ""
        }
        Haptics.selection()
    }

    // MARK: Data

    private func load() async {
        guard !myUid.isEmpty else { isLoading = false; return }
        errorMessage = nil
        do {
            allMatches = try await environment.matchRepository.getMatches(for: myUid)
            var users = (try? await environment.friendRepository.getFriends(uid: myUid)) ?? []
            if let me = try? await environment.userRepository.getUser(uid: myUid) { users.append(me) }
            let unknown = Set(allMatches.flatMap(\.participantIds)).subtracting(users.map(\.id))
            for id in unknown {
                if let u = try? await environment.userRepository.getUser(uid: id) { users.append(u) }
            }
            directory = users
            // Resolve tournament titles for the filter menu (best effort)
            for tid in Set(allMatches.compactMap(\.tournamentId)) where tournamentTitles[tid] == nil {
                if let t = try? await environment.tournamentRepository.getTournament(id: tid) { tournamentTitles[tid] = t.title }
            }
        } catch {
            errorMessage = "Couldn't load matches: \(error.localizedDescription)"
        }
        isLoading = false
    }
}

// MARK: - Match Filter Types

enum MatchFilter {
    enum ResultType: CaseIterable {
        case wins, losses, draws, progress

        var displayName: String {
            switch self {
            case .wins: "Wins"
            case .losses: "Losses"
            case .draws: "Draws"
            case .progress: "Progress"
            }
        }
    }
}

#Preview {
    MatchesView(environment: AppEnvironment(useInMemory: true))
}
