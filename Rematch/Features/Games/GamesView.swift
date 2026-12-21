//
//  GamesView.swift
//  Rematch
//
//  Games tab placeholder view
//

import SwiftUI

struct GamesView: View {
    let environment: AppEnvironment
    @State private var searchText = ""
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("My Games")
                        .font(.title2)
                        .fontWeight(.semibold)
                    
                    // Game grid placeholder
                    LazyVGrid(columns: [
                        GridItem(.flexible()),
                        GridItem(.flexible())
                    ], spacing: 16) {
                        GameCardPreview(title: "Chess", mode: .versus, record: "12-4")
                        GameCardPreview(title: "Mario Kart 8", mode: .versus, record: "8-10")
                        GameCardPreview(title: "Catan", mode: .versus, record: "7-5")
                        GameCardPreview(title: "Stardew Valley", mode: .coop, record: "W: 15, L: 3")
                    }
                }
                .padding()
            }
            .navigationTitle("Games")
            .searchable(text: $searchText, prompt: "Search catalog")
        }
    }
}

struct GameCardPreview: View {
    let title: String
    let mode: GameMode
    let record: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Cover placeholder
            Rectangle()
                .fill(Color.secondary.opacity(0.2))
                .frame(height: 100)
                .cornerRadius(8)
            
            Text(title)
                .font(.headline)
            
            HStack {
                ModeBadge(mode: mode)
                Text(record)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

struct ModeBadge: View {
    let mode: GameMode
    
    var body: some View {
        Text(mode.displayName)
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(mode == .versus ? Color.orange : Color.green)
            .foregroundColor(.white)
            .cornerRadius(4)
    }
}

#Preview {
    GamesView(environment: AppEnvironment(useInMemory: true))
}
