//
//  EmptyStateView.swift
//  Rematch
//
//  Reusable empty state view component
//

import SwiftUI

struct EmptyStateView: View {
    let title: String
    let message: String?
    var actionLabel: String? = nil
    var onAction: (() -> Void)? = nil
    
    init(
        title: String,
        message: String? = nil,
        actionLabel: String? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.actionLabel = actionLabel
        self.onAction = onAction
    }
    
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "dumbbell")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            
            Text(title)
                .font(.title2)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            
            if let message = message {
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            
            if let actionLabel = actionLabel, let onAction = onAction {
                Button(action: onAction) {
                    Text(actionLabel)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(Color.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .accessibilityHint("Taps to create new content")
            }
        }
        .padding()
    }
}

#Preview("Empty matches") {
    EmptyStateView(
        title: "No matches yet",
        message: "Someone's about to go extinct — log your first match!",
        actionLabel: "Log Match",
        onAction: {}
    )
}

#Preview("Empty friends") {
    EmptyStateView(
        title: "No friends yet",
        message: "Add a friend to start keeping score together"
    )
}
