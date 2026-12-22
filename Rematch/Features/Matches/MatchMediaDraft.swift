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
                Image(uiImage: thumbnail).resizable().scaledToFill()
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
                ProgressView(value: progress).progressViewStyle(.circular).tint(.white)
            }
            .accessibilityLabel("Uploading, \(Int(progress * 100)) percent")
        case .queued:
            ZStack { Color.black.opacity(0.35); ProgressView().tint(.white) }
                .accessibilityLabel("Waiting to upload")
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.white, .green)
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
