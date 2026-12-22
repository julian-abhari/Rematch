//
//  AddGameView.swift
//  Rematch
//
//  Add a game: dedupes against the catalog as you type, optional cover photo
//  (downsampled once), adds the game to My Games, and reports failures.
//

import SwiftUI
import PhotosUI

struct AddGameView: View {
    @EnvironmentObject var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var kind: GameKind = .video
    @State private var mode: GameMode = .versus
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var coverImage: UIImage?
    @State private var coverData: Data?
    @State private var isSubmitting = false
    @State private var existing: [Game] = []
    @State private var errorMessage: String?
    @State private var successTrigger = 0
    @State private var errorTrigger = 0
    @FocusState private var titleFocused: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Called with the saved game and whether the optional cover upload failed (the sheet closes either way,
    /// so the presenter shows the warning).
    let onSave: ((Game, _ coverFailed: Bool) -> Void)?

    init(initialTitle: String = "", onSave: ((Game, _ coverFailed: Bool) -> Void)? = nil) {
        _title = State(initialValue: initialTitle)
        self.onSave = onSave
    }

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var slug: String { Game.slugId(from: trimmed) }
    /// Same slug = same game (ids are bare slugs; kind is an attribute), whatever the kind/casing/punctuation.
    private var exactMatch: Game? { existing.first { Game.slugId(from: $0.title) == slug } }
    private var titleProblem: String? {
        if !trimmed.isEmpty && slug.isEmpty { return "Use at least one letter or number." }
        if trimmed.count > Game.maxTitleLength { return "Titles can be at most \(Game.maxTitleLength) characters." }
        return nil
    }
    private var canSubmit: Bool { !trimmed.isEmpty && titleProblem == nil && !isSubmitting }

    var body: some View {
        Form {
            Section {
                TextField("Title", text: $title)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .onSubmit { if canSubmit { submit() } }
                    .focused($titleFocused)
                    .accessibilityLabel("Game title")
                Picker("Type", selection: $kind) {
                    Text("Video").tag(GameKind.video)
                    Text("Board").tag(GameKind.board)
                }
                Picker("Mode", selection: $mode) {
                    Text("Versus").tag(GameMode.versus)
                    Text("Co-op").tag(GameMode.coop)
                }
            } header: {
                Text("Game details")
            } footer: {
                if let titleProblem {
                    Label(titleProblem, systemImage: "exclamationmark.triangle").foregroundStyle(Brand.heart)
                } else if let exactMatch {
                    Label("\(exactMatch.title) (\(exactMatch.kind.displayName)) is already in the catalog. Adding will use that entry.", systemImage: "info.circle")
                        .foregroundStyle(Brand.warning)
                } else if !existing.isEmpty {
                    Text("Similar: " + existing.prefix(3).map(\.title).joined(separator: ", "))
                }
            }

            Section("Cover photo (optional)") {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    if let coverImage {
                        Image(uiImage: coverImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 160)
                            .clipShape(RoundedRectangle(cornerRadius: GamesTheme.radiusMD, style: .continuous))
                            .accessibilityLabel("Cover photo selected. Double-tap to change.")
                    } else {
                        Label("Choose photo", systemImage: "photo.on.rectangle")
                            .frame(minHeight: GamesTheme.minHitSize)
                    }
                }
                if coverImage != nil {
                    Button("Remove photo", role: .destructive) {
                        withAnimation(reduceMotion ? nil : .snappy) { coverImage = nil; coverData = nil; selectedPhoto = nil }
                    }
                }
            }

            Section {
                Button(action: submit) {
                    HStack {
                        if isSubmitting { ProgressView() }
                        Text(isSubmitting ? "Adding…" : "Add game").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: GamesTheme.minHitSize)
                }
                .disabled(!canSubmit)
            }
        }
        .navigationTitle("Add Game")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .interactiveDismissDisabled(isSubmitting)
        .onChange(of: selectedPhoto) { _, item in Task { await loadPhoto(item) } }
        .task(id: trimmed) { await lookup() }
        .onAppear { if title.isEmpty { titleFocused = true } }
        .scrollDismissesKeyboard(.interactively)
        .alert("Couldn't add game", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
        .sensoryFeedback(.success, trigger: successTrigger)
        .sensoryFeedback(.error, trigger: errorTrigger)
    }

    // MARK: - Actions

    private func lookup() async {
        guard trimmed.count >= 2 else { existing = []; return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        existing = (try? await environment.gameRepository.searchGames(query: trimmed, limit: 5)) ?? []
    }

    /// Decode + downsample once, off the main actor's render path (ImageIO, never the full bitmap).
    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
        let image = await Task.detached(priority: .userInitiated) { ImageDownsampler.image(from: data, maxPixel: 1200) }.value
        guard let image else { errorMessage = "That photo couldn't be read."; return }
        withAnimation(reduceMotion ? nil : .snappy) { coverImage = image; coverData = data }
    }

    private func submit() {
        guard !trimmed.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        Task {
            let uid = environment.authProvider.currentUserUid ?? ""
            do {
                var game = try await environment.gameRepository.getOrCreateGame(title: trimmed, kind: kind, mode: mode, createdBy: uid)
                try await environment.gameRepository.addToLibrary(uid: uid, gameId: game.id)

                // Cover: Storage rules only let the game's creator add it, once.
                var coverFailed = false
                if let coverData, game.coverPhotoPath == nil, game.createdBy == uid {
                    do {
                        // Original bytes: downsampled/encoded once inside the storage service.
                        let path = try await environment.storageService.uploadGameCover(data: coverData, gameId: game.id)
                        try await environment.gameRepository.setCoverPath(gameId: game.id, path: path)
                        game.coverPhotoPath = path
                    } catch {
                        coverFailed = true
                    }
                }
                successTrigger += 1
                onSave?(game, coverFailed)
                dismiss()
            } catch {
                errorTrigger += 1
                errorMessage = error.localizedDescription
                isSubmitting = false
            }
        }
    }
}

#Preview("Add Game (in-memory)") {
    NavigationStack { AddGameView() }
        .environmentObject(AppEnvironment(useInMemory: true, signedIn: true))
}

#Preview("Prefilled, dark") {
    NavigationStack { AddGameView(initialTitle: "Catan") }
        .environmentObject(AppEnvironment(useInMemory: true, signedIn: true))
        .preferredColorScheme(.dark)
}
