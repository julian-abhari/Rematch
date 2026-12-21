//
//  MediaViewer.swift
//  Rematch
//
//  Full-screen media viewer with pinch-zoom, swipe, share, and video controls
//

import SwiftUI
import AVKit
import FirebaseStorage
import UniformTypeIdentifiers

struct MediaViewer: View {
    let paths: [MediaPath]
    var startIndex: Int
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var currentIndex: Int
    @State private var isLoading = true
    @State private var loadError: Error?
    
    init(paths: [MediaPath], startIndex: Int = 0) {
        self.paths = paths
        self.startIndex = startIndex
        _currentIndex = State(initialValue: startIndex)
    }
    
    var body: some View {
        ZStack {
            // Dark background
            Color.black.ignoresSafeArea()
            
            TabView(selection: $currentIndex) {
                ForEach(Array(paths.enumerated()), id: \.offset) { index, mediaPath in
                    MediaContent(
                        path: mediaPath.path,
                        type: mediaPath.type,
                        isLoading: index == currentIndex ? $isLoading : .constant(false),
                        loadError: index == currentIndex ? $loadError : .constant(nil)
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: paths.count > 1 ? .always : .never))
            .animation(.snappy, value: currentIndex)
            
            // Loading indicator for initial load
            if isLoading && loadError == nil {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .scaleEffect(1.5)
            }
            
            // Error overlay
            if let error = loadError {
                ContentUnavailableView(
                    "Failed to Load",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error.localizedDescription)
                )
                .background(Color.black.opacity(0.8))
            }
            
            // Navigation header with share button
            VStack {
                HStack {
                    Spacer()
                    
                    Button {
                        shareMedia()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.title2)
                            .foregroundColor(.white)
                            .padding(12)
                            .background(Color.black.opacity(0.4))
                            .clipShape(Circle())
                    }
                    .padding(.trailing, GamesTheme.spacingSM)
                    
                    Spacer()
                    
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.title2)
                            .foregroundColor(.white)
                            .padding(12)
                            .background(Color.black.opacity(0.4))
                            .clipShape(Circle())
                    }
                    .padding(.trailing, GamesTheme.spacingSM)
                }
                .padding(.top, GamesTheme.spacingLG)
                
                Spacer()
                
                // Page indicator text
                if paths.count > 1 {
                    Text("\(currentIndex + 1) of \(paths.count)")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.8))
                        .padding(.bottom, GamesTheme.spacingLG)
                }
            }
        }
        .navigationBarHidden(true)
        .onAppear {
            loadMedia()
        }
    }
    
    private func loadMedia() {
        Task {
            await loadCurrentMedia()
        }
    }
    
    private func loadCurrentMedia() async {
        isLoading = true
        loadError = nil
        
        let mediaPath = paths[currentIndex]
        
        do {
            if mediaPath.type == .video {
                // Video loads via AVPlayer in MediaContent
                try await loadVideoMetadata(mediaPath.path)
            } else {
                // Photo - pre-load into pipeline
                _ = try await ImagePipeline.shared.loadImage(from: mediaPath.path)
            }
            
            isLoading = false
        } catch {
            loadError = error
            isLoading = false
        }
    }
    
    private func loadVideoMetadata(_ path: String) async throws {
        let storageRef = Storage.storage().reference().child(path)
        _ = try await storageRef.downloadURL()
    }
    
    private func shareMedia() {
        let mediaPath = paths[currentIndex]
        
        Task {
            do {
                if mediaPath.type == .photo {
                    let image = try await ImagePipeline.shared.loadImage(from: mediaPath.path)
                    await shareContent(image)
                } else {
                    // For video, download to temp and share file URL
                    let storageRef = Storage.storage().reference().child(mediaPath.path)
                    let downloadURL = try await storageRef.downloadURL()
                    
                    // Copy to temp with proper extension
                    let tempURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString + ".mp4")
                    
                    try FileManager.default.copyItem(at: downloadURL, to: tempURL)
                    defer { try? FileManager.default.removeItem(at: tempURL) }
                    
                    await shareContent(tempURL)
                }
            } catch {
                print("Share failed: \(error)")
            }
        }
    }
    
    @MainActor
    private func shareContent(_ content: Any) {
        let activityVC = UIActivityViewController(
            activityItems: [content],
            applicationActivities: nil
        )
        
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let rootViewController = windowScene.windows.first?.rootViewController {
            rootViewController.present(activityVC, animated: true)
        }
    }
}

// MARK: - Media Content View

struct MediaContent: View {
    let path: String
    let type: MediaType
    @Binding var isLoading: Bool
    @Binding var loadError: Error?
    
    @State private var image: UIImage?
    @State private var videoPlayer: AVPlayer?
    
    init(path: String, type: MediaType, isLoading: Binding<Bool>, loadError: Binding<Error?>) {
        self.path = path
        self.type = type
        _isLoading = isLoading
        _loadError = loadError
    }
    
    var body: some View {
        Group {
            if type == .video {
                VideoViewer(path: path, player: $videoPlayer)
            } else if let uiImage = image {
                ZoomableImageView(image: uiImage)
            } else {
                Color.black
                    .overlay {
                        if isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else if loadError != nil {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.title)
                                .foregroundColor(.white)
                        }
                    }
            }
        }
        .task {
            await loadContent()
        }
    }
    
    private func loadContent() async {
        isLoading = true
        loadError = nil
        
        do {
            if type == .photo {
                let uiImage = try await ImagePipeline.shared.loadImage(from: path)
                
                await MainActor.run {
                    self.image = uiImage
                    isLoading = false
                }
            } else {
                // Video - just verify it's accessible, player loads in VideoViewer
                let storageRef = Storage.storage().reference().child(path)
                _ = try await storageRef.downloadURL()
                
                await MainActor.run {
                    isLoading = false
                }
            }
        } catch {
            await MainActor.run {
                loadError = error
                isLoading = false
            }
        }
    }
}

// MARK: - Video Viewer Component

struct VideoViewer: View {
    let path: String
    @Binding var player: AVPlayer?
    
    @State private var videoURL: URL?
    @State private var isLoading = true
    
    var body: some View {
        Group {
            if let player = player {
                VideoPlayer(player: player)
                    .onAppear {
                        // Pause when appearing to avoid auto-play with sound
                        player.pause()
                    }
            } else {
                Color.black
                    .overlay {
                        if isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        }
                    }
            }
        }
        .task {
            await loadVideo()
        }
    }
    
    private func loadVideo() async {
        isLoading = true
        
        do {
            let storageRef = Storage.storage().reference().child(path)
            let downloadURL = try await storageRef.downloadURL()
            
            await MainActor.run {
                let newPlayer = AVPlayer(url: downloadURL)
                self.player = newPlayer
                isLoading = false
            }
        } catch {
            print("Failed to load video: \(error)")
            isLoading = false
        }
    }
}

// MARK: - Zoomable Image View Component

struct ZoomableImageView: View {
    let image: UIImage
    
    @State private var scale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    
    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .scaleEffect(scale)
            .offset(offset)
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        scale = value
                    }
                    .onEnded { _ in
                        withAnimation(.snappy) {
                            if scale < 1.0 {
                                scale = 1.0
                                offset = .zero
                            }
                        }
                    }
            )
            .gesture(
                DragGesture()
                    .onChanged { value in
                        if scale > 1.0 {
                            offset = value.translation
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.snappy) {
                            offset = .zero
                        }
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.snappy) {
                    if scale == 1.0 {
                        scale = 2.5
                    } else {
                        scale = 1.0
                        offset = .zero
                    }
                }
            }
    }
}

// MARK: - Media Path Model

struct MediaPath {
    let path: String
    let type: MediaType   // the shared MediaType from StorageService.swift
}

// MARK: - Previews

#Preview("Photo Viewer") {
    MediaViewer(paths: [
        .init(path: "games/test-game/cover.jpg", type: .photo),
        .init(path: "games/test-game/photo2.jpg", type: .photo)
    ], startIndex: 0)
}

#Preview("Video Viewer") {
    MediaViewer(paths: [
        .init(path: "matches/test-match/video.mp4", type: .video)
    ])
}

#Preview("Mixed Media") {
    MediaViewer(paths: [
        .init(path: "games/test-game/cover.jpg", type: .photo),
        .init(path: "matches/test-match/video.mp4", type: .video),
        .init(path: "games/test-game/photo2.jpg", type: .photo)
    ], startIndex: 0)
}
