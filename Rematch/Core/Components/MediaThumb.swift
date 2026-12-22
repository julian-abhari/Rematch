//
//  MediaThumb.swift
//  Rematch
//
//  Thumbnail for a photo or video (videos use their thumbnail path). Cached + downsampled,
//  with a retry affordance when loading fails.
//

import SwiftUI

struct MediaThumb: View {
    enum MediaType { case photo, video }

    let path: String
    let type: MediaType
    var thumbPath: String? = nil
    var size: CGSize = .init(width: 200, height: 150)
    var onTap: (() -> Void)? = nil

    /// e.g. "Photo 2 of 5" (set by the caller; defaults to "Photo"/"Video").
    var accessibilityName: String? = nil

    @State private var image: UIImage?
    @State private var failed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(path: String, type: MediaType, thumbPath: String? = nil, size: CGSize = .init(width: 200, height: 150), accessibilityName: String? = nil, onTap: (() -> Void)? = nil) {
        self.accessibilityName = accessibilityName
        self.path = path
        self.type = type
        self.thumbPath = thumbPath
        self.size = size
        self.onTap = onTap
    }

    /// Small thumbnail when we have one (photos uploaded before thumbnails existed fall back to the full image).
    private var sourcePath: String {
        if let thumbPath { return thumbPath }
        return type == .video ? StorageDestination.thumbPath(forMediaPath: path) : path
    }

    var body: some View {
        Button {
            if failed { Task { await load() } } else { onTap?() }
        } label: {
            ZStack {
                Rectangle().fill(Color(.tertiarySystemFill))
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                } else if failed {
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text("Retry").font(.caption)
                    }.foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
                if type == .video && !failed {
                    Image(systemName: "play.circle.fill")
                        .font(.title)
                        .foregroundStyle(.white)
                        .shadow(radius: 3)
                }
            }
            .frame(width: size.width * min(scale, 1.6), height: size.height * min(scale, 1.6))
            .clipShape(RoundedRectangle(cornerRadius: GamesTheme.radiusMD, style: .continuous))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: image != nil)
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityLabel(failed ? "Failed to load, double-tap to retry" : (accessibilityName ?? (type == .video ? "Video" : "Photo")))
        .accessibilityHint(failed ? "" : "Double-tap to view")
        .task(id: sourcePath) { await load() }
    }

    private func load() async {
        failed = false
        do {
            image = try await ImagePipeline.shared.image(path: sourcePath, maxPixel: max(size.width, size.height) * 3)
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

#Preview("Placeholder (in-memory)") {
    MediaThumb(path: "missing.jpg", type: .photo, size: .init(width: 120, height: 120))
        .environmentObject(AppEnvironment(useInMemory: true, signedIn: true))
}
