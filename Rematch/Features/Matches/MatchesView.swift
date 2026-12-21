//
//  MatchesView.swift
//  Rematch
//
//  Matches tab placeholder view (matches history)
//

import SwiftUI

struct MatchesView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                EmptyStateView(
                    title: "No matches yet",
                    message: "Log your first match to start keeping score!",
                    actionLabel: "Log Match",
                    onAction: {}
                )
            }
            .navigationTitle("Matches")
        }
    }
}

#Preview {
    MatchesView()
}
