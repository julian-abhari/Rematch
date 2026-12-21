//
//  MediaViewer.swift
//  Rematch
//
//  Full-screen media viewer for photos and videos
//

import SwiftUI
import AVKit
import FirebaseStorage

struct MediaViewer: View {
    let path: String
    let type: MediaType
    
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var videoPlayer: AVPlayer?
    
    enum MediaType {
        case photo
        case video
    }
    
    init(path: String, type: MediaType) {
        self.path = path
        self.type = type
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                // Background
                Color.black
                
                if type == .video {
                    // Video player
                    if let player = videoPlayer {
                        VideoPlayer(player: player)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    }
                } else {
                    // Photo viewer
                    if let uiImage = image {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                    } else if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    }
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task {
                await loadMedia()
            }
        }
    }
    
    private func loadMedia() async {
        isLoading = true
        
        let storageRef = Storage.storage().reference().child(path)
        
        do {
            let url = try await storageRef.downloadURL()
            
            if type == .video {
                // Load video player
                let player = AVPlayer(url: url)
                await MainActor.run {
                    self.videoPlayer = player
                    player.play()
                }
            } else {
                // Load photo
                let data = try await storageRef.data(maxSize: 10 * 1024 * 1024)
                
                if let uiImage = UIImage(data: data) {
                    await MainActor.run {
                        self.image = uiImage
                    }
                }
            }
        } catch {
            // Handle error - could show alert
            print("Failed to load media: \(error)")
        }
        
        isLoading = false
    }
}

#Preview("Photo Viewer") {
    MediaViewer(path: "games/test-game/cover.jpg", type: .photo)
}

#Preview("Video Viewer") {
    MediaViewer(path: "matches/test-match/video.mp4", type: .video)
}
