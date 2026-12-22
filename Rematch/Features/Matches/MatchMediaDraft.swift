//
//  MatchMediaDraft.swift
//  Rematch
//
//  Draft media for the New Match sheet: PhotosPicker selection -> temp files + thumbnails.
//  Uploads happen later (MediaUploadCoordinator) and only after the match doc exists.
//

import SwiftUI
import Combine
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

/// A movie picked from the library, copied to a temp file we own.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

@MainActor
final class MatchMediaDraft: ObservableObject {
    struct Draft: Identifiable {
        let id: UUID
        let url: URL
        let type: PendingMediaItem.MediaType
        let thumbnail: UIImage?
    }

    static let maxItems = 6

    @Published private(set) var drafts: [Draft] = []
    @Published private(set) var isLoading = false
    @Published var loadError: String?

    var canAddMore: Bool { drafts.count < Self.maxItems }

    func load(_ pickerItems: [PhotosPickerItem]) async {
        guard !pickerItems.isEmpty else { return }
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        var failed = 0
        for item in pickerItems where drafts.count < Self.maxItems {
            do {
                let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
                if isVideo {
                    guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { failed += 1; continue }
                    let thumb = await Self.videoThumbnail(url: movie.url)
                    drafts.append(Draft(id: UUID(), url: movie.url, type: .video, thumbnail: thumb))
                } else {
                    guard let data = try await item.loadTransferable(type: Data.self) else { failed += 1; continue }
                    let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                    try data.write(to: url)
                    let thumb = ImageDownsampler.image(from: data, maxPixel: 240)
                    drafts.append(Draft(id: UUID(), url: url, type: .photo, thumbnail: thumb))
                }
            } catch {
                failed += 1
            }
        }
        if failed > 0 { loadError = "\(failed) item\(failed == 1 ? "" : "s") couldn't be loaded." }
    }

    func appendDraft(url: URL, type: PendingMediaItem.MediaType, thumbnail: UIImage?) {
        drafts.append(Draft(id: UUID(), url: url, type: type, thumbnail: thumbnail))
    }

    func remove(_ id: UUID) {
        guard let draft = drafts.first(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: draft.url)
        drafts.removeAll { $0.id == id }
    }

    /// Hand the drafts to the upload coordinator (it owns the files from here on).
    func takeItems() -> [PendingMediaItem] {
        let items = drafts.map { PendingMediaItem(url: $0.url, type: $0.type) }
        return items
    }

    func thumbnail(for url: URL) -> UIImage? { drafts.first { $0.url == url }?.thumbnail }

    func discardFiles() {
        for draft in drafts { try? FileManager.default.removeItem(at: draft.url) }
        drafts = []
    }

    static func videoThumbnail(url: URL) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        guard let result = try? await generator.image(at: .zero) else { return nil }
        return UIImage(cgImage: result.image)
    }
}

/// Thumbnail tile with a remove button (draft) or upload state overlay.
struct MediaTile: View {
    let thumbnail: UIImage?
    let isVideo: Bool
    var state: MediaUploadState?
    var onRemove: (() -> Void)?
    var onRetry: (() -> Void)?

    var body: some View {
        ZStack {
            Rectangle().fill(Color(.tertiarySystemFill))
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFill().frame(width: 96, height: 96).clipped()
            } else {
                Image(systemName: isVideo ? "video" : "photo").foregroundStyle(.secondary)
            }
            if isVideo {
                Image(systemName: "play.fill")
                    .font(.footnote)
                    .padding(Spacing.sm.rawValue)
                    .background(.ultraThinMaterial, in: Circle())
            }
            overlay
        }
        .frame(width: 96, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: Radius.md.rawValue, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(isVideo ? "video" : "photo")")
            }
        }
    }

    @ViewBuilder private var overlay: some View {
        switch state {
        case .uploading(let progress):
            ZStack {
                Color.black.opacity(0.35)
                Circle().stroke(.white.opacity(0.3), lineWidth: 4).frame(width: 32, height: 32)
                Circle().trim(from: 0, to: max(progress, 0.03))
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: 32, height: 32)
                    .animation(.snappy, value: progress)
            }
            .accessibilityLabel("Uploading, \(Int(progress * 100)) percent")
        case .queued:
            ZStack { Color.black.opacity(0.35); ProgressView().tint(.white) }
                .accessibilityLabel("Waiting to upload")
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.white, Brand.forest)
                .font(.title3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(Spacing.xs.rawValue)
                .accessibilityLabel("Uploaded")
        case .failed, .cancelled:
            Button { onRetry?() } label: {
                ZStack {
                    Color.black.opacity(0.5)
                    VStack(spacing: Spacing.xs.rawValue) {
                        Image(systemName: "arrow.clockwise")
                        Text("Retry").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Upload failed. Retry")
        case nil:
            EmptyView()
        }
    }
}

#if DEBUG
extension MatchMediaDraft {
    /// DEBUG: attach generated sample images so the Media section renders without the photo picker.
    func attachSamples(count: Int = 2) {
        let colors: [UIColor] = [.systemTeal, .systemOrange, .systemPink]
        for i in 0..<count {
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600))
            let image = renderer.image { ctx in
                colors[i % colors.count].setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
                let text = "Sample \(i + 1)" as NSString
                text.draw(at: CGPoint(x: 40, y: 40), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 80), .foregroundColor: UIColor.white])
            }
            guard let data = image.jpegData(compressionQuality: 0.8) else { continue }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("sample_\(UUID().uuidString).jpg")
            try? data.write(to: url)
            appendDraft(url: url, type: .photo, thumbnail: ImageDownsampler.image(from: data, maxPixel: 240))
        }
    }

    /// DEBUG: upload 2 sample images through the real storage service and attach them to the newest match.
    static func seedMediaOnNewestMatch(environment: AppEnvironment) async {
        let draft = MatchMediaDraft()
        draft.attachSamples(count: 2)
        guard let uid = environment.authProvider.currentUserUid,
              var match = try? await environment.matchRepository.getMatches(for: uid).first else { return }
        var items: [MediaItem] = []
        for d in draft.drafts {
            if let up = try? await environment.storageService.uploadMatchMedia(url: d.url, matchId: match.id, progress: nil) {
                items.append(MediaItem(type: .photo, path: up.path, thumbPath: up.thumbPath))
            }
        }
        match.media = items
        try? await environment.matchRepository.updateMatch(match)
    }
}
#endif
