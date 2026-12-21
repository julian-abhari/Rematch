//
//  GameCard.swift
//  Rematch
//
//  Reusable game card component for displaying game info
//

import SwiftUI

struct GameCard: View {
    let game: Game
    var record: String?
    var coverImage: UIImage?
    var onTap: (() -> Void)? = nil
    
    @State private var loadedImage: UIImage?
    
    init(
        game: Game,
        record: String? = nil,
        coverImage: UIImage? = nil,
        onTap: (() -> Void)? = nil
    ) {
        self.game = game
        self.record = record
        self.coverImage = coverImage
        self.onTap = onTap
    }
    
    var body: some View {
        Button(action: { onTap?() }) {
            VStack(alignment: .leading, spacing: 8) {
                // Cover image or placeholder
                ZStack {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(height: 100)
                        .cornerRadius(8)
                    
                    if let uiImage = loadedImage ?? coverImage {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 100)
                            .cornerRadius(8)
                    }
                }
                
                // Title
                Text(game.title)
                    .font(.headline)
                    .lineLimit(1)
                
                // Mode badge and record
                HStack {
                    ModeBadge(mode: game.mode)
                    
                    if let record = record {
                        Text(record)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .buttonStyle(PlainButtonStyle())
        .task {
            // Load cover image from storage if available
            if game.coverPhotoPath != nil, loadedImage == nil {
                await loadCoverImage()
            }
        }
    }
    
    private func loadCoverImage() async {
        guard let path = game.coverPhotoPath else { return }
        
        do {
            let storageRef = Storage.storage().reference().child(path)
            let data = try await storageRef.data(maxSize: 5 * 1024 * 1024)
            
            if let uiImage = UIImage(data: data) {
                await MainActor.run {
                    self.loadedImage = uiImage
                }
            }
        } catch {
            // Silently fail - placeholder will show
        }
    }
}

struct ModeBadge: View {
    let mode: GameMode
    
    var body: some View {
        Text(mode.displayName)
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(mode == .versus ? Color.orange : Color.green)
            .foregroundColor(.white)
            .cornerRadius(4)
    }
}

extension GameMode {
    var displayName: String {
        switch self {
        case .versus: "VS"
        case .coop: "Co-op"
        }
    }
}

extension GameKind {
    var displayName: String {
        switch self {
        case .video: "Video"
        case .board: "Board"
        }
    }
}

// Preview helper
struct GameCardPreview: View {
    let title: String
    let mode: GameMode
    var record: String?
    
    var body: some View {
        GameCard(
            game: Game(
                title: title,
                kind: .video,
                mode: mode,
                createdBy: "preview"
            ),
            record: record
        )
    }
}

#Preview("Versus Game") {
    GameCard(
        game: Game(title: "Chess", kind: .board, mode: .versus, createdBy: "user1"),
        record: "12-4"
    )
}

#Preview("Co-op Game") {
    GameCard(
        game: Game(title: "Stardew Valley", kind: .video, mode: .coop, createdBy: "user1"),
        record: "W: 15, L: 3"
    )
}

#Preview("Grid Layout") {
    ScrollView {
        LazyVGrid(columns: [
            GridItem(.flexible()),
            GridItem(.flexible())
        ], spacing: 16) {
            GameCardPreview(title: "Chess", mode: .versus, record: "12-4")
            GameCardPreview(title: "Mario Kart", mode: .versus, record: "8-10")
            GameCardPreview(title: "Stardew Valley", mode: .coop, record: "W: 15")
            GameCardPreview(title: "Catan", mode: .board, record: "7-5")
        }
        .padding()
    }
}
