//
//  AvatarStepView.swift
//  Rematch
//
//  Onboarding step right after the tag step: pick a dinosaur and dress it with wearable emojis.
//  The result is saved to users/{uid}.avatar and becomes the profile picture everywhere.
//

import SwiftUI

struct AvatarStepView: View {
    let environment: AppEnvironment
    let displayName: String
    let onNext: () -> Void

    @State private var config = AvatarConfig(dino: DinoCatalog.defaultOption?.key)
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var successTick = 0
    @State private var errorTick = 0

    var body: some View {
        StepScaffold(title: "Choose your avatar",
                     subtitle: "Pick a character and dress it up. It's your profile picture.") {
            VStack(alignment: .leading, spacing: 16) {
                AvatarEditorView(config: $config, name: displayName.isEmpty ? nil : displayName,
                                 id: environment.authProvider.currentUserUid)
                if let errorMessage { InlineMessage(text: errorMessage) }
            }
        } actions: {
            Button { Task { await save() } } label: {
                PillLabel(title: "Continue", loading: isSaving)
            }
            .buttonStyle(.pill)
            .disabled(isSaving || config.dino == nil)
        }
        .onAppear {
            #if DEBUG
            // Screenshots: `-avatarDressed` preloads a dressed avatar.
            if DebugLaunch.has("-avatarDressed") { config = .dressed("triceratops", "👑", "🕶️", "🎀", "🧣") }
            if DebugLaunch.has("-avatarBlack") { config.background = 8; config.blackLines = true }
            #endif
        }
        .sensoryFeedback(.success, trigger: successTick)
        .sensoryFeedback(.error, trigger: errorTick)
    }

    private func save() async {
        guard let uid = environment.authProvider.currentUserUid else {
            errorMessage = "Not signed in. Please sign in first."
            errorTick += 1
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            try await environment.userRepository.updateAvatar(uid: uid, avatar: config)
            successTick += 1
            onNext()
        } catch {
            errorMessage = "Couldn't save your avatar. Check your connection and try again."
            errorTick += 1
        }
    }
}
