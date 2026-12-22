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
            // Auth flow: signed out -> Onboarding; signed in but onboarding incomplete -> resume; else -> tabs
            if !environment.isSignedIn || environment.needsOnboarding {
                OnboardingView(environment: environment)
            } else {
                TabNavigationView()
            }
        }
        .task(id: environment.isSignedIn) {
            guard environment.isSignedIn, let uid = environment.authProvider.currentUserUid else {
                environment.needsOnboarding = true
                return
            }
            let user = try? await environment.userRepository.getUser(uid: uid)
            environment.needsOnboarding = !(user?.onboardingComplete ?? false)
        }
    }
}

/// Main tab navigation shell
struct TabNavigationView: View {
    @EnvironmentObject var environment: AppEnvironment
    @State private var showNewMatchSheet = false
    @State private var selection = 0
    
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
            
            MatchesView(environment: environment)
                .tabItem {
                    Label("Matches", systemImage: "list.bullet")
                }
                .tag(3)
            
            TournamentsView(viewModel: TournamentsViewModel(repository: environment.tournamentRepository))
                .tabItem {
                    Label("Tournaments", systemImage: "trophy")
                }
                .tag(4)
            
            FriendsView(environment: environment)
                .tabItem {
                    Label("Friends", systemImage: "person.2")
                }
                .tag(5)
            
            ProfileView(environment: environment)
                .tabItem {
                    Label("Me", systemImage: "person")
                }
                .tag(6)
        }
        .sheet(isPresented: $showNewMatchSheet) {
            NewMatchSheet(environment: environment)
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
