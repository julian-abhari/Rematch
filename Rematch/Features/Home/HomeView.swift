//
//  HomeView.swift
//  Rematch
//
//  Home tab placeholder view
//

import SwiftUI

// MARK: - Demo data

private let demoRivalConfig = AvatarConfig(species: .raptor, outfit: "sunglasses", expression: .smug, colorway: "green")
private let demoRivalConfig2 = AvatarConfig(species: .triceratops, outfit: "party hat", expression: .shocked, colorway: "blue")

struct HomeView: View {
    @StateObject private var feedViewModel = FriendsFeedSectionViewModel(
        fetchFriendsFeed: { _, _ in [] },
        fetchUserName: { _ in "User" },
        fetchUserAvatar: { _ in AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue") },
        currentUserId: "current_user"
    )
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Rival header placeholder
                    rivalHeaderSection
                    
                    // Ongoing tournament card placeholder
                    tournamentCardPlaceholder
                    
                    // My matches section
                    myMatchesSection
                    
                    // Friends feed section
                    friendsFeedSection
                }
                .padding()
            }
            .navigationTitle("Home")
        }
    }
    
    private var rivalHeaderSection: some View {
        VStack(spacing: 16) {
            HStack(spacing: 20) {
                DinoAvatarView(config: demoRivalConfig, size: 60)
                
                VStack {
                    Text("14 - 11")
                        .font(.system(size: 32, weight: .bold))
                    Text("You're on a W3 streak!")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                DinoAvatarView(config: demoRivalConfig2, size: 60)
            }
            
            Text("Team record: 8-4")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(12)
    }
    
    private var tournamentCardPlaceholder: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Friday Showdown")
                    .font(.headline)
                Spacer()
                BadgeView(text: "2/5", color: .orange)
            }
            
            ProgressView(value: 2, total: 5)
                .progressViewStyle(LinearProgressViewStyle(tint: .accentColor))
        }
        .padding()
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(12)
    }
    
    private var myMatchesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("My Matches")
                .font(.headline)
            
            VStack(spacing: 8) {
                MatchRowPreview()
                MatchRowPreview()
            }
        }
    }
    
    private var friendsFeedSection: some View {
        FriendsFeedSection(viewModel: feedViewModel)
    }
}

// MARK: - Sub-components for preview

struct MatchRowPreview: View {
    var body: some View {
        HStack(spacing: 12) {
            DinoAvatarView(config: demoRivalConfig, size: 40)
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Chess")
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text("Rex beats Ptera")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("total extinction")
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.7))
            }
            
            Spacer()
            
            Text("2d")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }
}

struct FriendMatchRowPreview: View {
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Shawn beat Alex")
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text("at Catan")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Text("1h")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }
}

struct BadgeView: View {
    let text: String
    let color: Color
    
    var body: some View {
        Text(text)
            .font(.caption)
            .fontWeight(.semibold)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color)
            .foregroundColor(.white)
            .cornerRadius(6)
    }
}

#Preview {
    HomeView()
}
