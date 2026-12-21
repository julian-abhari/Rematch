//
//  AddGameView.swift
//  Rematch
//
//  Form to add a new game to the catalog
//

import SwiftUI
import PhotosUI

struct AddGameView: View {
    @EnvironmentObject var environment: AppEnvironment
    
    @State private var title = ""
    @State private var selectedKind: GameKind = .video
    @State private var selectedMode: GameMode = .versus
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var coverImageData: Data?
    @State private var isSubmitting = false
    
    @Environment(\.dismiss) private var dismiss
    
    let onSave: ((Game) -> Void)?
    
    init(onSave: ((Game) -> Void)? = nil) {
        self.onSave = onSave
    }
    
    var body: some View {
        Form {
            Section("Game Details") {
                TextField("Title (required)", text: $title)
                    .textContentType(.none)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                
                Picker("Type", selection: $selectedKind) {
                    Text("Video Game").tag(GameKind.video)
                    Text("Board Game").tag(GameKind.board)
                }
                
                Picker("Mode", selection: $selectedMode) {
                    Text("Versus").tag(GameMode.versus)
                    Text("Co-op").tag(GameMode.coop)
                }
            }
            
            Section("Cover Photo (optional)") {
                PhotosPicker(selection: $selectedPhoto) {
                    if coverImageData != nil {
                        Image(uiImage: UIImage(data: coverImageData!)!)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 150)
                            .clipShape(GamesTheme.cardShape)
                    } else {
                        Label("Choose Photo", systemImage: "photo.on.rectangle")
                    }
                }
            }
            
            Section {
                Button {
                    submitGame()
                } label: {
                    Text("Add Game")
                        .frame(maxWidth: .infinity)
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
                .opacity(isSubmitting ? 0.6 : 1.0)
            }
        }
        .navigationTitle("Add Game")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("Cancel") {
                    dismiss()
                }
            }
        }
        .onChange(of: selectedPhoto) { oldValue, newValue in
            Task {
                await loadSelectedPhoto()
            }
        }
    }
    
    private func loadSelectedPhoto() async {
        guard let item = selectedPhoto else { return }
        
        do {
            if let data = try await item.loadTransferable(type: Data.self) {
                coverImageData = data
            } else if let url = try await item.loadTransferable(type: URL.self) {
                coverImageData = try Data(contentsOf: url)
            }
        } catch {
            print("Failed to load photo: \(error)")
        }
    }
    
    private func submitGame() {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        isSubmitting = true
        
        Task {
            let uid = environment.authProvider.currentUserUid ?? "demo_user"
            
            do {
                // Create the game in the global catalog
                var game = try await environment.gameRepository.getOrCreateGame(
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    kind: selectedKind,
                    mode: selectedMode,
                    createdBy: uid
                )
                
                // Upload cover photo if provided and attach path to game (B8 fix)
                if let imageData = coverImageData {
                    guard let image = UIImage(data: imageData) else {
                        throw AddGameError.invalidImage
                    }
                    
                    do {
                        let coverPath = try await environment.storageService.uploadGameCover(
                            image: image,
                            gameId: game.id
                        )
                        
                        // B8 fix: Update the game with cover path after successful upload
                        try await environment.gameRepository.setCoverPath(gameId: game.id, path: coverPath)
                        
                        // Update local game object to reflect the new cover path
                        game.coverPhotoPath = coverPath
                    } catch {
                        print("Warning: Failed to upload cover photo: \(error)")
                        // Continue without cover - game is still saved
                    }
                }
                
                await MainActor.run {
                    if let onSave = onSave {
                        onSave(game)
                    }
                    
                    GamesHaptics.success()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    print("Failed to create game: \(error)")
                    GamesHaptics.error()
                    isSubmitting = false
                }
            }
        }
    }
}

enum AddGameError: LocalizedError {
    case invalidImage
    
    var errorDescription: String? {
        "Invalid image data"
    }
}

#Preview("Add Game Form") {
    NavigationStack {
        AddGameView()
    }
}

#Preview("With Saved Game") {
    NavigationStack {
        AddGameView { game in
            print("Saved game: \(game.title)")
        }
    }
}
