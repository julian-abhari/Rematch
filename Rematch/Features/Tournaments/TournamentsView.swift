//
//  TournamentsView.swift
//  Rematch
//
//  Tournaments tab placeholder view
//

import SwiftUI

struct TournamentsView: View {
    let environment: AppEnvironment
    @State private var selectedSegment = 0
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Segment picker
                    Picker("Status", selection: $selectedSegment) {
                        Text("Upcoming").tag(0)
                        Text("Ongoing").tag(1)
                        Text("Completed").tag(2)
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .padding(.horizontal)
                    
                    // Tournament cards
                    if selectedSegment == 1 {
                        TournamentCardPreview(
                            title: "Friday Showdown",
                            games: 2,
                            totalGames: 5,
                            status: .ongoing,
                            recurrence: .weekly
                        )
                    } else if selectedSegment == 2 {
                        TournamentCardPreview(
                            title: "Quick Matches",
                            games: 1,
                            totalGames: 1,
                            status: .completed,
                            recurrence: .none,
                            winner: "V. Locity"
                        )
                    } else {
                        EmptyStateView(
                            title: "No upcoming tournaments",
                            message: "Create a tournament to challenge your friends!"
                        )
                    }
                }
                .padding()
            }
            .navigationTitle("Tournaments")
        }
    }
}

struct TournamentCardPreview: View {
    let title: String
    let games: Int
    let totalGames: Int
    let status: TournamentStatus
    let recurrence: Recurrence
    var winner: String? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.headline)
                
                Spacer()
                
                if status == .completed, let winner = winner {
                    Text("Winner: \(winner)")
                        .font(.caption)
                        .foregroundColor(.green)
                } else {
                    Text(recurrence.displayName)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(6)
                }
            }
            
            if status == .ongoing {
                HStack {
                    Text("\(games)/\(totalGames) games")
                        .font(.subheadline)
                    Spacer()
                }
                
                ProgressView(value: Double(games), total: Double(totalGames))
                    .progressViewStyle(LinearProgressViewStyle(tint: .accentColor))
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(12)
    }
}

#Preview("Ongoing") {
    TournamentsView(environment: AppEnvironment(useInMemory: true))
}
