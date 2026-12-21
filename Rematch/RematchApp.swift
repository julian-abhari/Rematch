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
    @StateObject private var authState = AuthState.shared
    
    var body: some View {
        Group {
            // Auth flow: signed out -> Onboarding; signed in but onboarding incomplete -> resume; else -> tabs
            if !authState.isSignedIn {
                OnboardingView(environment: environment)
            } else if isOnboardingIncomplete, !environment.authProvider.isSignedIn {
                OnboardingView(environment: environment)
            } else {
                TabNavigationView()
            }
        }
    }
    
    // Check if onboarding is incomplete (for real Firebase auth)
    private var isOnboardingIncomplete: Bool {
        // In a real implementation, this would fetch the user document and check onboardingComplete
        // For now, we assume onboarding is complete if signed in with Firebase
        return false
    }
}

/// Main tab navigation shell
struct TabNavigationView: View {
    @EnvironmentObject var environment: AppEnvironment
    @State private var showNewMatchSheet = false
    
    var body: some View {
        TabView {
            HomeView()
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
            
            TournamentsView()
                .tabItem {
                    Label("Tournaments", systemImage: "trophy")
                }
            
            FriendsView()
                .tabItem {
                    Label("Friends", systemImage: "person.2")
                }
            
            ProfileView()
                .tabItem {
                    Label("Me", systemImage: "person")
                }
        }
        .sheet(isPresented: $showNewMatchSheet) {
            NewMatchSheet()
        }
    }
}
