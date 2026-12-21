//
//  GameCard.swift
//  Rematch
//
//  Reusable game card component with cached image pipeline and premium styling
//

import SwiftUI

struct GameCard: View {
    let game: Game
    var record: String?
    var onTap: (() -> Void)? = nil
    
    @State private var loadedImage: UIImage?
    
    init(
        game: Game,
        record: String? = nil,
        onTap: (() -> Void)? = nil
    ) {
        self.game = game
        self.record = record
        self.onTap = onTap
    }
    
    var body: some View {
        Button(action: { 
            onTap?()
            GamesHaptics.impactLight()
        }) {
            VStack(alignment: .leading, spacing: GamesTheme.spacingSM) {
                // Cover image with MediaThumb component
                if let coverPath = game.coverPhotoPath {
                    MediaThumb(
                        path: coverPath,
                        type: .photo,
                        size: CGSize(width: 150, height: 180),
                        onTap: nil // Card tap handles navigation
                    )
                } else {
                    // Placeholder with proper styling
                    Rectangle()
                        .fill(GamesTheme.cardBackground)
                        .frame(width: 150, height: 180)
                        .clipShape(GamesTheme.cardShape)
                        .overlay {
                            Image(systemName: "photo")
                                .font(.title2)
                                .foregroundColor(.secondary)
                        }
                }
                
                // Title with proper Dynamic Type support
                Text(game.title)
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                
                // Mode badge and record
                HStack {
                    Text(game.mode.displayName)
                        .rematchModeBadge(mode: game.mode)
                    
                    if let record = record {
                        Text(record)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                }
            }
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel("\(game.title), \(game.kind.displayName) game, \(game.mode.displayName)")
        .task {
            // Prefetch cover image if available
            if let coverPath = game.coverPhotoPath {
                ImagePipeline.shared.prefetchImage(from: coverPath)
            }
        }
    }
}
