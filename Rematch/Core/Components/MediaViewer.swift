//
//  MediaViewer.swift
//  Rematch
//
//  Full-screen media viewer: swipe between items, pinch/double-tap zoom, share sheet,
//  video with system controls, per-item error state with Retry.
//  Present with `.mediaViewer(items:selection:)`.
//

import SwiftUI
import AVKit

struct MediaPath: Equatable, Identifiable {
    let path: String
    let type: MediaType   // the shared MediaType from StorageService.swift
    var id: String { path }
}

extension View {
    /// Presents the full-screen viewer for `items`, starting at `selection` (nil = hidden).
    func mediaViewer(items: [MediaPath], selection: Binding<Int?>) -> some View {
        fullScreenCover(isPresented: Binding(get: { selection.wrappedValue != nil },
                                             set: { if !$0 { selection.wrappedValue = nil } })) {
            MediaViewer(paths: items, startIndex: selection.wrappedValue ?? 0)
        }
    }
}

/// What the share button hands to ShareLink once a page has loaded.
private enum ShareItem {
    case image(UIImage)
    /// Videos stream for playback, so the file is only downloaded when the user taps Share.
    case video(path: String)
}

struct MediaViewer: View {
    let paths: [MediaPath]
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var chromeVisible = true
    @State private var shareItems: [String: ShareItem] = [:]
    @State private var isZoomed = false
    @State private var dragOffset: CGFloat = 0
    @State private var isPreparingShare = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(paths: [MediaPath], startIndex: Int = 0) {
        self.paths = paths
        _index = State(initialValue: min(max(startIndex, 0), max(paths.count - 1, 0)))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(1 - min(dragOffset / 400, 0.6)).ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(Array(paths.enumerated()), id: \.offset) { i, item in
                    MediaPage(item: item, isCurrent: i == index,
                              onShareable: { shareItems[item.path] = $0 },
                              onTap: { withAnimation(reduceMotion ? nil : .snappy) { chromeVisible.toggle() } },
                              onZoomChange: { if i == index { isZoomed = $0 } })
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .offset(y: dragOffset)
            // Swipe down to dismiss (vertical-dominant drags only, never while zoomed, so paging and panning keep working)
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        guard !isZoomed, value.translation.height > 0, abs(value.translation.height) > abs(value.translation.width) * 1.5 else { return }
                        dragOffset = value.translation.height
                    }
                    .onEnded { value in
                        if dragOffset > 140 || value.predictedEndTranslation.height > 420, !isZoomed { dismiss() }
                        withAnimation(reduceMotion ? nil : .snappy) { dragOffset = 0 }
                    }
            )

            if chromeVisible {
                VStack {
                    topBar
                    Spacer()
                    if paths.count > 1 { pageIndicator.padding(.bottom, GamesTheme.spacingLG) }
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(!chromeVisible)
        .sensoryFeedback(.selection, trigger: index)
    }

    @ViewBuilder private var pageIndicator: some View {
        Group {
            if paths.count <= 8 {
                HStack(spacing: 6) {
                    ForEach(0..<paths.count, id: \.self) { i in
                        Circle().fill(i == index ? Color.white : Color.white.opacity(0.4)).frame(width: 7, height: 7)
                    }
                }
            } else {
                Text("\(index + 1) of \(paths.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.white)
            }
        }
        .padding(.horizontal, GamesTheme.spacingMD)
        .padding(.vertical, GamesTheme.spacingSM)
        .background(.ultraThinMaterial, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Item \(index + 1) of \(paths.count)")
    }

    private var topBar: some View {
        HStack {
            chromeButton("xmark", label: "Close") { dismiss() }
            Spacer()
            if let item = paths.indices.contains(index) ? shareItems[paths[index].path] : nil {
                switch item {
                case .image(let image):
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("Photo", image: Image(uiImage: image))) { chromeIcon("square.and.arrow.up") }
                        .accessibilityLabel("Share")
                case .video(let path):
                    Button { shareVideo(path: path) } label: {
                        if isPreparingShare { ProgressView().tint(.white).frame(width: GamesTheme.minHitSize, height: GamesTheme.minHitSize) }
                        else { chromeIcon("square.and.arrow.up") }
                    }
                    .disabled(isPreparingShare)
                    .accessibilityLabel("Share video")
                    .accessibilityHint(isPreparingShare ? "Preparing the video" : "Downloads the video, then opens the share sheet")
                }
            } else {
                Button {} label: { chromeIcon("square.and.arrow.up").opacity(0.4) }
                    .disabled(true)
                    .accessibilityLabel("Share")
                    .accessibilityHint("Available once the item has loaded")
            }
        }
        .padding(.horizontal, GamesTheme.spacingLG)
        .padding(.top, GamesTheme.spacingSM)
    }

    /// Downloads the video to a temp file, shares it, and removes the file when the sheet closes.
    private func shareVideo(path: String) {
        isPreparingShare = true
        Task {
            defer { isPreparingShare = false }
            guard let url = try? await ImagePipeline.shared.file(path: path) else { return }
            ShareSheet.present(url: url) { try? FileManager.default.removeItem(at: url) }
        }
    }

    private func chromeButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { chromeIcon(symbol) }.accessibilityLabel(label)
    }

    private func chromeIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))   // fixed: sits in a fixed 44pt circle
            .foregroundStyle(.white)
            .frame(width: GamesTheme.minHitSize, height: GamesTheme.minHitSize)
            .background(.ultraThinMaterial, in: Circle())
    }
}

// MARK: - One page

private struct MediaPage: View {
    let item: MediaPath
    let isCurrent: Bool
    let onShareable: (ShareItem) -> Void
    let onTap: () -> Void
    let onZoomChange: (Bool) -> Void

    @State private var phase: Phase = .loading
    @State private var player: AVPlayer?

    enum Phase { case loading, photo(UIImage), video, failed(String) }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView().tint(.white).controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .photo(let image):
                ZoomableImage(image: image, onTap: onTap, onZoomChange: onZoomChange)
                    .accessibilityLabel("Photo")
                    .accessibilityHint("Pinch to zoom, double-tap to zoom in")
            case .video:
                // System controls own taps on video pages (no chrome toggle here)
                if let player { VideoPlayer(player: player).accessibilityLabel("Video") }
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't Load", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Retry") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
                .foregroundStyle(.white)
                .onTapGesture(perform: onTap)
            }
        }
        .task(id: item.path) { await load() }
        .onChange(of: isCurrent) { _, current in if !current { player?.pause() } }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    @MainActor
    private func load() async {
        phase = .loading
        do {
            if item.type == .video {
                // Play with the silent switch on, and stream (no full download before the first frame).
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                let url = try await ImagePipeline.shared.playbackURL(path: item.path)
                player = AVPlayer(url: url)
                phase = .video
                onShareable(.video(path: item.path))
            } else {
                let image = try await ImagePipeline.shared.image(path: item.path, maxPixel: 2400)
                phase = .photo(image)
                onShareable(.image(image))
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

// MARK: - Zoomable image (UIScrollView: reliable pinch, pan, double-tap; plays nicely with paging at 1x)

private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let onTap: () -> Void
    let onZoomChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap, onZoomChange: onZoomChange) }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 5
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = scroll.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.isUserInteractionEnabled = true
        scroll.addSubview(imageView)
        context.coordinator.imageView = imageView

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        // Single tap toggles chrome only when it is NOT the first half of a double-tap (no flicker on zoom).
        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.singleTapped))
        singleTap.require(toFail: doubleTap)
        scroll.addGestureRecognizer(singleTap)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.imageView?.image = image
        context.coordinator.onTap = onTap
        context.coordinator.onZoomChange = onZoomChange
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        var onTap: () -> Void
        var onZoomChange: (Bool) -> Void

        init(onTap: @escaping () -> Void, onZoomChange: @escaping (Bool) -> Void) {
            self.onTap = onTap
            self.onZoomChange = onZoomChange
        }

        @objc func singleTapped() { onTap() }

        func scrollViewDidZoom(_ scrollView: UIScrollView) { onZoomChange(scrollView.zoomScale > 1.01) }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        @objc func doubleTapped(_ gesture: UITapGestureRecognizer) {
            guard let scroll = gesture.view as? UIScrollView else { return }
            if scroll.zoomScale > 1.01 {
                scroll.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let size = CGSize(width: scroll.bounds.width / 2.5, height: scroll.bounds.height / 2.5)
                scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                                       width: size.width, height: size.height), animated: true)
            }
        }
    }
}

#Preview("Viewer (in-memory)") {
    let env = AppEnvironment(useInMemory: true, signedIn: true)
    return MediaViewer(paths: [.init(path: "missing/photo.jpg", type: .photo)])
        .environmentObject(env)
}

/// Presents the system share sheet from the top-most view controller.
enum ShareSheet {
    @MainActor
    static func present(url: URL, onFinish: @escaping () -> Void) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        guard let top else { onFinish(); return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in onFinish() }
        vc.popoverPresentationController?.sourceView = top.view
        top.present(vc, animated: true)
    }
}
