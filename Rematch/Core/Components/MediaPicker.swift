//
//  MediaPicker.swift
//  Rematch
//
//  Photo and video picker with camera support
//

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct PendingMediaItem: Identifiable {
    let id = UUID()
    var url: URL
    var type: MediaType
    
    enum MediaType {
        case photo
        case video
    }
}

struct MediaPicker: View {
    @Binding var items: [PendingMediaItem]
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var showingCamera = false
    @State private var cameraUnavailable = false
    
    let maxSelection: Int
    
    init(items: Binding<[PendingMediaItem]>, maxSelection: Int = 5) {
        self._items = items
        self.maxSelection = maxSelection
    }
    
    var body: some View {
        VStack(spacing: 12) {
            // PhotosPicker for gallery selection
            PhotosPicker(selection: $selectedItems, maxSelectionCount: maxSelection - items.count) {
                HStack {
                    Image(systemName: "photo.on.rectangle")
                    Text("Choose from Library")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.secondary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .onChange(of: selectedItems) { oldValue, newValue in
                Task {
                    await loadSelectedMedia(newValue)
                }
            }
            
            // Camera button with guard for availability (B9 fix)
            Button {
                checkAndShowCamera()
            } label: {
                HStack {
                    Image(systemName: "camera")
                    Text("Take Photo/Video")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.secondary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .disabled(cameraUnavailable)
            
            // Selected items preview
            if !items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(items) { item in
                            MediaThumbnailPreview(url: item.url, type: item.type)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingCamera) {
            CameraPickerView { url, type in
                items.append(PendingMediaItem(url: url, type: type))
            }
        }
        .onAppear {
            // B9 fix: Check if camera is available (simulator doesn't have one)
            cameraUnavailable = !UIImagePickerController.isSourceTypeAvailable(.camera)
        }
    }
    
    // B9 fix: Guard camera availability before showing picker
    private func checkAndShowCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            cameraUnavailable = true
            return
        }
        showingCamera = true
    }
    
    private func loadSelectedMedia(_ newItems: [PhotosPickerItem]) async {
        for pickerItem in newItems {
            do {
                // B9 fix: Determine type from supportedContentTypes before loading data
                let supportedTypes = pickerItem.supportedContentTypes
                let isVideo = supportedTypes.contains { $0.conforms(to: .movie) }
                let type: PendingMediaItem.MediaType = isVideo ? .video : .photo
                
                // B9 fix: Get proper file extension from the content type
                let fileExtension = supportedTypes.first?.preferredFilenameExtension ?? (isVideo ? "mp4" : "jpg")
                
                // Save to temporary location with proper extension (B9 fix: no extension-less files)
                let tempUrl = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + fileExtension)
                
                if let data = try await pickerItem.loadTransferable(type: Data.self) {
                    // For photos, save the data directly
                    try data.write(to: tempUrl)
                } else if let url = try? await pickerItem.loadTransferable(type: URL.self) {
                    // For videos from iCloud, copy the file
                    try FileManager.default.copyItem(at: url, to: tempUrl)
                }
                
                items.append(PendingMediaItem(url: tempUrl, type: type))
            } catch {
                print("Failed to load media: \(error)")
            }
        }
        
        // Clear selection
        selectedItems = []
    }
    
    private func isVideo(data: Data) -> Bool {
        // Check file signature for common video formats
        guard data.count >= 4 else { return false }
        
        let bytes = [data[0], data[1], data[2], data[3]]
        
        // QuickTime/MP4 signatures
        return bytes == [0x00, 0x00, 0x00, 0x1C] ||
               bytes == [0x00, 0x00, 0x00, 0x18] ||
               bytes == [0x66, 0x74, 0x79, 0x70] // "ftyp"
    }
}

struct MediaThumbnailPreview: View {
    let url: URL
    let type: PendingMediaItem.MediaType
    
    @State private var thumbnail: UIImage?
    
    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.secondary.opacity(0.2))
                .frame(width: 80, height: 60)
                .cornerRadius(8)
            
            if let uiImage = thumbnail {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 80, height: 60)
                    .cornerRadius(8)
            } else {
                ProgressView()
                    .scaleEffect(0.6)
            }
            
            if type == .video {
                Image(systemName: "play.circle.fill")
                    .font(.caption)
                    .foregroundColor(.white)
                    .offset(x: 20, y: -18)
            }
        }
        .task {
            await loadThumbnail()
        }
    }
    
    private func loadThumbnail() async {
        if type == .photo {
            if let data = try? Data(contentsOf: url),
               let uiImage = UIImage(data: data) {
                await MainActor.run {
                    self.thumbnail = uiImage
                }
            }
        } else {
            // Generate video thumbnail
            if let thumb = await generateVideoThumbnail(url: url) {
                await MainActor.run {
                    self.thumbnail = thumb
                }
            }
        }
    }
    
    private func generateVideoThumbnail(url: URL) async -> UIImage? {
        let asset = AVAsset(url: url)
        let imageGenerator = AVAssetImageGenerator(asset: asset)
        imageGenerator.appliesPreferredTrackTransform = true
        
        let time = CMTime(seconds: 1, preferredTimescale: 60)
        
        do {
            let result = try await imageGenerator.image(at: time)
            return UIImage(cgImage: result.image)
        } catch {
            return nil
        }
    }
}

// Camera picker view wrapper
struct CameraPickerView: UIViewControllerRepresentable {
    let onCapture: (URL, PendingMediaItem.MediaType) -> Void
    
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.sourceType = .camera
        // B9 fix: Set mediaTypes to allow both photo and video (was missing, causing video capture to fail)
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture)
    }
    
    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (URL, PendingMediaItem.MediaType) -> Void
        
        init(onCapture: @escaping (URL, PendingMediaItem.MediaType) -> Void) {
            self.onCapture = onCapture
        }
        
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            picker.dismiss(animated: true)
            
            if let url = info[.mediaURL] as? URL {
                let type: PendingMediaItem.MediaType = (info[.mediaType] as? String) == UTType.movie.identifier ? .video : .photo
                onCapture(url, type)
            } else if let image = info[.originalImage] as? UIImage {
                // Save photo to temp
                let tempUrl = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
                if let data = image.jpegData(compressionQuality: 0.8) {
                    try? data.write(to: tempUrl)
                    onCapture(tempUrl, .photo)
                }
            }
        }
        
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}

// Helper to upload pending media once matchId is known
struct MediaUploadHelper {
    /// Upload all pending media for a match
    static func uploadPendingMedia(items: [PendingMediaItem], matchId: String, storageService: StorageService) async throws -> [MediaItem] {
        var mediaItems: [MediaItem] = []
        
        for item in items {
            do {
                let (path, thumbPath) = try await storageService.uploadMatchMedia(url: item.url, matchId: matchId)
                
                let mediaItem = MediaItem(
                    type: item.type == .photo ? .photo : .video,
                    path: path,
                    thumbPath: thumbPath
                )
                
                mediaItems.append(mediaItem)
            } catch {
                print("Failed to upload media: \(error)")
                // Continue with other uploads even if one fails
            }
        }
        
        return mediaItems
    }
}

#Preview("Media Picker") {
    @State var items: [PendingMediaItem] = []
    
    VStack {
        MediaPicker(items: $items)
        
        Text("Selected: \(items.count)")
    }
}
