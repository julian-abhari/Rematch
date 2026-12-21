//
//  RematchApp.swift
//  Rematch
//
//  Main app entry point with Firebase initialization and dependency injection
//

import SwiftUI
import FirebaseCore

@main
struct RematchApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        WindowGroup {
            RootView(environment: AppEnvironment(
                useInMemory: CommandLine.arguments.contains("-useInMemory")
            ))
        }
    }
}

/// Root view with auth gate
struct RootView: View {
    let environment: AppEnvironment
    
    var body: some View {
        Group {
            // TODO(M1): Check auth state and show appropriate view
            // For now, always show tabs (placeholder auth)
            if environment.authState.isSignedIn {
                TabNavigationView(environment: environment)
            } else {
                AuthPlaceholderView()
            }
        }
    }
}

/// Placeholder auth screen (real auth is M1)
struct AuthPlaceholderView: View {
    var body: some View {
        VStack(spacing: 24) {
            DinoAvatarView(config: AvatarConfig(), size: 100)
            
            Text("Rematch")
                .font(.largeTitle)
                .fontWeight(.bold)
            
            Text("Keep score. Stay extinct-ion free.")
                .font(.body)
                .foregroundColor(.secondary)
            
            Button("Sign In (Placeholder)") {
                // TODO(M1): Implement real sign in
            }
            .font(.headline)
            .foregroundColor(.white)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Color.accentColor)
            .cornerRadius(10)
        }
    }
}

/// Main tab navigation shell
struct TabNavigationView: View {
    let environment: AppEnvironment
    @State private var showNewMatchSheet = false
    
    var body: some View {
        TabView {
            HomeView(environment: environment)
                .tabItem {
                    Label("Home", systemImage: "house")
                }
            
            GamesView()
                .tabItem {
                    Label("Games", systemImage: "game.controller")
                }
            
            // Center button - New Match sheet
            EmptyView()
                .tabItem {
                    Label("New Match", systemImage: "plus")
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
        .onAppear {
            // Set up center button action
            // In real impl, would customize tab bar appearance
        }
    }
}
