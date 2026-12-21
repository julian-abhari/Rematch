//
//  MediaThumb.swift
//  Rematch
//
//  Thumbnail component for media items with cached image pipeline
//

import SwiftUI

struct MediaThumb: View {
    let path: String
    let type: MediaType
    var size: CGSize = .init(width: 200, height: 150)
    var onTap: (() -> Void)? = nil
    
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var error: Error?
    
    enum MediaType {
        case photo
        case video
    }
    
    init(path: String, type: MediaType, size: CGSize = .init(width: 200, height: 150), onTap: (() -> Void)? = nil) {
        self.path = path
        self.type = type
        self.size = size
        self.onTap = onTap
    }
    
    var body: some View {
        Button(action: {
            onTap?()
            GamesHaptics.impactLight()
        }) {
            ZStack {
                // Placeholder with card styling
                Rectangle()
                    .fill(GamesTheme.cardBackground)
                    .frame(width: size.width, height: size.height)
                    .clipShape(GamesTheme.cardShape)
                
                if let uiImage = image {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipShape(GamesTheme.cardShape)
                } else if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .primary))
                        .tint(.secondary)
                }
                
                // Video indicator overlay
                if type == .video {
                    VStack {
                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                            .foregroundColor(.white)
                            .shadow(radius: 3)
                    }
                }
            }
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(type == .video ? "Video thumbnail, double-tap to view" : "Photo thumbnail, double-tap to view")
        .task {
            await loadImage()
        }
    }
    
    private func loadImage() async {
        isLoading = true
        error = nil
        
        // Use thumbnail path for videos (base path + "_thumb.jpg")
        let thumbPath = type == .video ? path.replacingOccurrences(of: ".mp4", with: "_thumb.jpg") : path
        
        do {
            // Use shared image pipeline with downsampling
            let uiImage = try await ImagePipeline.shared.loadImage(
                from: thumbPath,
                size: CGSize(width: size.width * 2, height: size.height * 2)
            )
            
            await MainActor.run {
                self.image = uiImage
                isLoading = false
            }
        } catch {
            await MainActor.run {
                self.error = error
                isLoading = false
            }
        }
    }
}

#Preview("Photo") {
    MediaThumb(path: "games/test-game/cover.jpg", type: .photo)
        .frame(width: 200, height: 150)
}

#Preview("Video") {
    MediaThumb(path: "matches/test-match/media1.mp4", type: .video)
        .frame(width: 200, height: 150)
}

#Preview("Loading") {
    MediaThumb(path: "games/loading/cover.jpg", type: .photo)
        .frame(width: 200, height: 150)
}

#Preview("With Tap Action") {
    MediaThumb(
        path: "games/test-game/cover.jpg",
        type: .photo,
        onTap: { print("Tapped!") }
    )
    .frame(width: 200, height: 150)
}
