//
//  FriendsView.swift
//  Rematch
//
//  Friends tab placeholder view (Me tab - friends section)
//

import SwiftUI

struct FriendsView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                EmptyStateView(
                    title: "No friends yet",
                    message: "Add a friend by their user-tag to start playing together!",
                    actionLabel: "Add Friend",
                    onAction: {}
                )
            }
            .navigationTitle("Friends")
        }
    }
}

#Preview {
    FriendsView()
}
