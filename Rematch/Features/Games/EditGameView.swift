//
//  EditGameView.swift
//  Rematch
//
//  Edit a catalog game (any signed-in user): title, type, mode and cover photo.
//

import SwiftUI
import PhotosUI

extension Notification.Name {
    /// Posted after a catalog game is edited or deleted so lists and covers can reload.
    static let gamesDidChange = Notification.Name("gamesDidChange")
}

struct EditGameView: View {
    let game: Game
    let onSave: (Game) -> Void

    @EnvironmentObject var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var kind: GameKind
    @State private var mode: GameMode
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var coverData: Data?
    @State private var coverImage: UIImage?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(game: Game, onSave: @escaping (Game) -> Void) {
        self.game = game
        self.onSave = onSave
        _title = State(initialValue: game.title)
        _kind = State(initialValue: game.kind)
        _mode = State(initialValue: game.mode)
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section("Game details") {
                TextField("Title", text: $title)
                    .textInputAutocapitalization(.words)
                    .accessibilityLabel("Game title")
                Picker("Type", selection: $kind) {
                    Text("Video").tag(GameKind.video)
                    Text("Board").tag(GameKind.board)
                }
                Picker("Mode", selection: $mode) {
                    Text("Versus").tag(GameMode.versus)
                    Text("Co-op").tag(GameMode.coop)
                }
            }
            Section("Cover photo") {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    if let coverImage {
                        Image(uiImage: coverImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 160)
                            .clipShape(RoundedRectangle(cornerRadius: GamesTheme.radiusMD, style: .continuous))
                            .accessibilityLabel("New cover photo selected. Double-tap to change.")
                    } else {
                        Label(game.coverPhotoPath == nil ? "Choose photo" : "Replace photo", systemImage: "photo.on.rectangle")
                            .frame(minHeight: GamesTheme.minHitSize)
                    }
                }
            }
        }
        .navigationTitle("Edit Game")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                if isSaving { ProgressView() } else { Button("Save") { save() }.disabled(trimmed.isEmpty) }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .onChange(of: selectedPhoto) { _, item in Task { await loadPhoto(item) } }
        .alert("Couldn't save game", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = ImageDownsampler.image(from: data, maxPixel: 1200) else {
            errorMessage = "That photo couldn't be read."
            return
        }
        coverData = data
        coverImage = image
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let (clean, newSlug) = try GameTitle.normalize(title)
                // Don't let a rename turn into a second copy of another game.
                if newSlug != game.id, try await environment.gameRepository.getGame(id: newSlug) != nil {
                    errorMessage = "There's already a game called \(clean)."
                    return
                }
                var updated = game
                updated.title = clean
                updated.titleLower = clean.lowercased()
                updated.kind = kind
                updated.mode = mode
                try await environment.gameRepository.updateGame(updated)
                if let coverData {
                    let path = try await environment.storageService.uploadGameCover(data: coverData, gameId: game.id)
                    if game.coverPhotoPath != path {
                        try await environment.gameRepository.setCoverPath(gameId: game.id, path: path)
                    }
                    ImagePipeline.shared.invalidate(path: path)
                    updated.coverPhotoPath = path
                }
                NotificationCenter.default.post(name: .gamesDidChange, object: nil)
                onSave(updated)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
