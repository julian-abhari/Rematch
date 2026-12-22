//
//  RematchApp.swift
//  Rematch
//
//  Main app entry point with Firebase initialization and dependency injection

import SwiftUI

@main
struct RematchApp: App {
    @State private var environment = AppEnvironment(useInMemory: CommandLine.arguments.contains("-useInMemory"))
    
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(environment)
        }
    }
}

/// Root view with auth gate
struct RootView: View {
    @EnvironmentObject var environment: AppEnvironment
    
    var body: some View {
        Group {
            #if DEBUG
            // Debug-only: `-debugGames` shows the Games tab alone (simulator walkthroughs without a UI-test target).
            if CommandLine.arguments.contains("-runGamesSelfCheck") {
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
            if !environment.authProvider.isSignedIn {
                OnboardingView(environment: environment)
            } else {
                TabNavigationView()
            }
        }
    }
}

/// Main tab navigation shell
struct TabNavigationView: View {
    @EnvironmentObject var environment: AppEnvironment
    @State private var showNewMatchSheet = false
    
    var body: some View {
        TabView {
            HomeView(environment: environment)
                .tabItem {
                    Label("Home", systemImage: "house")
                }
            
            GamesView()
                .tabItem {
                    Label("Games", systemImage: "gamecontroller")
                }
            
            // Center button - New Match sheet
            EmptyView()
                .tabItem {
                    Label("New Match", systemImage: "plus")
                }
            
            MatchesView(environment: environment)
                .tabItem {
                    Label("Matches", systemImage: "list.bullet")
                }
            
            TournamentsView(viewModel: TournamentsViewModel(repository: environment.tournamentRepository))
                .tabItem {
                    Label("Tournaments", systemImage: "trophy")
                }
            
            FriendsView(environment: environment)
                .tabItem {
                    Label("Friends", systemImage: "person.2")
                }
            
            ProfileView(environment: environment)
                .tabItem {
                    Label("Me", systemImage: "person")
                }
        }
        .sheet(isPresented: $showNewMatchSheet) {
            NewMatchSheet(environment: environment)
        }
    }
}
