//
//  RematchApp.swift
//  Rematch
//
//  Main app entry point with Firebase initialization and dependency injection

import SwiftUI

@main
struct RematchApp: App {
    @State private var environment: AppEnvironment

    init() {
        let useInMemory = CommandLine.arguments.contains("-useInMemory")
        // Firebase must be configured BEFORE AppEnvironment creates the Firestore/Auth/Storage clients.
        if !useInMemory { FirebaseBootstrap.configureFirebaseIfNeeded() }
        _environment = State(initialValue: AppEnvironment(useInMemory: useInMemory))
    }
    
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(environment)
                .tint(.accentColor) // switches and pickers follow the forest accent instead of system green
                .preferredColorScheme(DebugLaunch.colorScheme)
        }
    }
}

/// Root view with auth gate
struct RootView: View {
    @EnvironmentObject var environment: AppEnvironment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Cold-launch gate: a signed-in user is neither sent to onboarding nor to Home until we know
    /// whether their profile is complete. Later sign-ins (during onboarding) never show this.
    private enum Gate { case checking, ready, offline }
    @State private var gate: Gate = .checking

    var body: some View {
        Group {
            #if DEBUG
            // Debug-only: `-debugGames` shows the Games tab alone (simulator walkthroughs without a UI-test target).
            if CommandLine.arguments.contains("-runBackendSelfCheck") {
                Text("Running backend self-check…").task { await BackendSelfCheck.run() }
            } else if CommandLine.arguments.contains("-runCrossFlowCheck") {
                Text("Running cross-flow check…").task { await CrossFlowCheck.run(environment: environment) }
            } else if CommandLine.arguments.contains("-runGamesSelfCheck") {
                Text("Running self-checks…").task { await GamesSelfCheck.run() }
            } else if CommandLine.arguments.contains("-debugGames") {
                GamesView()
            } else { authGate }
            #else
            authGate
            #endif
        }
    }

    @ViewBuilder private var authGate: some View {
        Group {
            // Auth flow: signed out -> Onboarding; signed in but onboarding incomplete -> resume; else -> tabs
            if environment.isSignedIn && gate == .checking {
                LaunchLoadingView()
            } else if environment.isSignedIn && gate == .offline {
                OfflineGateView { Task { await resolveOnboardingState() } }
            } else if !environment.isSignedIn || environment.needsOnboarding {
                OnboardingView(environment: environment)
            } else {
                #if DEBUG
                if DebugLaunch.has("-debugFeedCard") {
                    ScrollView { FriendsFeedCard(environment: environment).padding() }
                } else if DebugLaunch.value(for: "-openTab") == "tournaments" {
                    TournamentsView(viewModel: TournamentsViewModel(repository: environment.tournamentRepository))
                } else {
                    TabNavigationView(environment: environment)
                }
                #else
                TabNavigationView(environment: environment)
                #endif
            }
        }
        .overlay(alignment: .topTrailing) {
            #if DEBUG
            if DebugLaunch.has("-showA11y") {
                Text("RM:\(reduceMotion ? "on" : "off") VO:\(UIAccessibility.isVoiceOverRunning ? "on" : "off")")
                    .font(.caption2.monospaced()).padding(4).background(.yellow).foregroundStyle(.black)
                    .padding(.top, 50)
            }
            #endif
        }
        // Respect Reduce Motion app-wide: drop implicit/explicit animations from every transaction
        .transaction { t in
            if reduceMotion { t.animation = nil }
        }
        .task(id: environment.isSignedIn) { await resolveOnboardingState() }
    }

    /// Only a definite "no profile" answer sends a signed-in user to onboarding. Any other
    /// failure (offline, timeout) keeps the previous state, or shows a retry screen on cold launch.
    private func resolveOnboardingState() async {
        guard environment.isSignedIn, let uid = environment.authProvider.currentUserUid else {
            environment.needsOnboarding = true
            gate = .ready
            return
        }
        do {
            let user = try await environment.userRepository.getUser(uid: uid)
            environment.needsOnboarding = !user.onboardingComplete
            gate = .ready
            if user.onboardingComplete { await syncFriendRequests(uid: uid) }
        } catch UserRepositoryError.notFound {
            environment.needsOnboarding = true
            gate = .ready
        } catch {
            if gate == .checking { gate = .offline }
        }
    }

    /// Pull accepted friend requests into friendIds so new friends show up without opening Me > Friends.
    private func syncFriendRequests(uid: String) async {
        try? await environment.friendRepository.mirrorFriendRequests(uid: uid)
    }
}

/// Shown for the split second between launch and knowing whether the user finished onboarding.
private struct LaunchLoadingView: View {
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            ProgressView().controlSize(.large)
        }
        .accessibilityLabel("Loading")
    }
}

/// Cold launch with no way to read the profile: never guess "new user".
private struct OfflineGateView: View {
    let retry: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label("Can't reach Rematch", systemImage: "wifi.slash")
        } description: {
            Text("Check your connection and try again.")
        } actions: {
            Button("Try Again", action: retry).buttonStyle(.borderedProminent)
        }
    }
}

/// Main tab navigation shell
struct TabNavigationView: View {
    @EnvironmentObject var environment: AppEnvironment
    /// Owned once for the life of the shell (an inline view model would be rebuilt on every re-render).
    @StateObject private var tournamentsVM: TournamentsViewModel
    @State private var showNewMatchSheet = false
    @State private var selection = 0
    @State private var debugRoute: DebugRoute?

    init(environment: AppEnvironment) {
        _tournamentsVM = StateObject(wrappedValue: TournamentsViewModel(repository: environment.tournamentRepository))
    }

    var body: some View {
        TabView(selection: $selection) {
            HomeView(environment: environment, showNewMatchSheet: $showNewMatchSheet)
                .tabItem {
                    Label("Home", systemImage: "house")
                }
                .tag(0)
            
            GamesView()
                .tabItem {
                    Label("Games", systemImage: "gamecontroller")
                }
                .tag(1)
            
            // Center button - intercept to open New Match sheet
            EmptyView()
                .tabItem {
                    Label("New Match", systemImage: "plus.circle.fill")
                }
                .tag(2)
            
            TournamentsView(viewModel: tournamentsVM)
                .tabItem {
                    Label("Tournaments", systemImage: "trophy")
                }
                .tag(3)
            
            ProfileView(environment: environment)
                .tabItem {
                    Label("Me", systemImage: "person")
                }
                .tag(4)
        }
        .clearsFloatingBars()
        .sheet(isPresented: $showNewMatchSheet) {
            NewMatchSheet(environment: environment)
        }
        .sheet(item: $debugRoute) { route in
            DebugLaunch.view(for: route, environment: environment)
        }
        .task {
            #if DEBUG
            if let tab = DebugLaunch.tab { selection = tab }
            if DebugLaunch.has("-openNewMatch") { showNewMatchSheet = true }
            debugRoute = await DebugLaunch.route(environment: environment)
            #endif
        }
        .onChange(of: selection) { oldValue, newValue in
            // Intercept center tab (index 2) to open New Match sheet
            if newValue == 2 {
                // Reset to previous tab and show sheet
                withAnimation(.snappy) {
                    selection = oldValue
                }
                showNewMatchSheet = true
                
                // Haptic feedback on tab selection
                Haptics.selection()
            }
        }
    }
}


// MARK: - Debug launch hooks (simulator screenshots without UI automation)

enum DebugRoute: Identifiable {
    case matchDetail(Match)
    case editMatch(Match)
    case friends
    case matches
    var id: String {
        switch self {
        case .matchDetail(let m): "detail-\(m.id)"
        case .editMatch(let m): "edit-\(m.id)"
        case .friends: "friends"
        case .matches: "matches"
        }
    }
}

/// `#if DEBUG` launch arguments: -openNewMatch, -openMatchDetail, -openEditMatch, -openFriends,
/// -openProfile, -openTab <n>, -appearance dark|light
enum DebugLaunch {
    static func has(_ flag: String) -> Bool {
        #if DEBUG
        CommandLine.arguments.contains(flag)
        #else
        false
        #endif
    }
    static func value(after flag: String) -> String? {
        #if DEBUG
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
        return a[i + 1]
        #else
        nil
        #endif
    }
    /// Alias used by the tournaments debug hooks.
    static func value(for flag: String) -> String? { value(after: flag) }
    static var colorScheme: ColorScheme? {
        switch value(after: "-appearance") {
        case "dark": .dark
        case "light": .light
        default: nil
        }
    }
    static var tab: Int? {
        if has("-openProfile") { return 4 }
        return value(after: "-openTab").flatMap(Int.init)
    }
    static func route(environment: AppEnvironment) async -> DebugRoute? {
        if has("-openFriends") { return .friends }
        if has("-openMatches") { return .matches }
        if has("-debugSeedMedia") { await MatchMediaDraft.seedMediaOnNewestMatch(environment: environment) }
        guard has("-openMatchDetail") || has("-openEditMatch"),
              let uid = environment.authProvider.currentUserUid,
              let match = try? await environment.matchRepository.getMatches(for: uid).first else { return nil }
        return has("-openEditMatch") ? .editMatch(match) : .matchDetail(match)
    }
    @ViewBuilder
    static func view(for route: DebugRoute, environment: AppEnvironment) -> some View {
        switch route {
        case .matchDetail(let m): DebugMatchDetail(match: m, environment: environment)
        case .editMatch(let m): NewMatchSheet(environment: environment, editing: m)
        case .friends: FriendsView(environment: environment)
        case .matches: MatchesView(environment: environment)
        }
    }
}

private struct DebugMatchDetail: View {
    let match: Match
    let environment: AppEnvironment
    @State private var friends: [User] = []
    var body: some View {
        NavigationStack { MatchDetailView(match: match, environment: environment, friends: friends) }
            .task {
                if let uid = environment.authProvider.currentUserUid {
                    friends = (try? await environment.friendRepository.getFriends(uid: uid)) ?? []
                }
            }
    }
}
