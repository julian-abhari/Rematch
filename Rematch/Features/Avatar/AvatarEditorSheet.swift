//
//  AvatarEditorSheet.swift
//  Rematch
//
//  Me tab: change your avatar later. Same editor as onboarding, saved to users/{uid}.avatar.
//

import SwiftUI

struct AvatarEditorSheet: View {
    let environment: AppEnvironment
    let user: User
    /// Called with the saved avatar so the caller can update what it shows.
    let onSaved: (AvatarConfig) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var config: AvatarConfig
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(environment: AppEnvironment, user: User, onSaved: @escaping (AvatarConfig) -> Void) {
        self.environment = environment
        self.user = user
        self.onSaved = onSaved
        // Users with no dino yet start on the first one so the preview is never empty.
        var start = user.avatar
        if DinoCatalog.option(for: start.dino) == nil { start.dino = DinoCatalog.defaultOption?.key }
        _config = State(initialValue: start)
    }

    private var hasChanges: Bool { config != user.avatar }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AvatarEditorView(config: $config, name: user.displayName, id: user.id)
                    if let errorMessage { InlineMessage(text: errorMessage) }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Avatar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: {
                        if isSaving { ProgressView() } else { Text("Save").bold() }
                    }
                    .disabled(isSaving || config.dino == nil || !hasChanges)
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let saved = config.sanitized()
            try await environment.userRepository.updateAvatar(uid: user.id, avatar: saved)
            Haptics.success()
            onSaved(saved)
            dismiss()
        } catch {
            Haptics.error()
            errorMessage = "Couldn't save your avatar. Check your connection and try again."
        }
    }
}
