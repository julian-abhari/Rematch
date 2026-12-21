//
//  MediaThumb.swift
//  Rematch
//
//  Thumbnail component for media items
//

import SwiftUI
import FirebaseStorage

struct MediaThumb: View {
    let path: String
    let type: MediaType
    var placeholder: Color = .secondary.opacity(0.3)
    
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var error: Error?
    
    enum MediaType {
        case photo
        case video
    }
    
    init(path: String, type: MediaType) {
        self.path = path
        self.type = type
    }
    
    var body: some View {
        ZStack {
            // Placeholder
            Rectangle()
                .fill(placeholder)
                .frame(minWidth: 50, minHeight: 50)
            
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if isLoading {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .primary))
            }
            
            // Video indicator
            if type == .video {
                VStack {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundColor(.white)
                        .shadow(radius: 2)
                }
            }
        }
        .task {
            await loadImage()
        }
    }
    
    private func loadImage() async {
        isLoading = true
        error = nil
        
        let storageRef = Storage.storage().reference().child(path)
        
        do {
            // Get download URL first
            let url = try await storageRef.downloadURL()
            
            // Download image data with max size 5MB
            let data = try await storageRef.data(maxSize: 5 * 1024 * 1024)
            
            if let uiImage = UIImage(data: data) {
                self.image = uiImage
            } else {
                throw MediaThumbError.invalidImageData
            }
        } catch {
            self.error = error
        }
        
        isLoading = false
    }
}

enum MediaThumbError: LocalizedError {
    case invalidImageData
    
    var errorDescription: String? {
        "Invalid image data"
    }
}

#Preview("Photo") {
    MediaThumb(path: "games/test-game/cover.jpg", type: .photo)
        .frame(width: 200, height: 150)
}

#Preview("Video") {
    MediaThumb(path: "matches/test-match/media1.jpg", type: .video)
        .frame(width: 200, height: 150)
}

#Preview("Loading") {
    MediaThumb(path: "games/loading/cover.jpg", type: .photo)
        .frame(width: 200, height: 150)
}
