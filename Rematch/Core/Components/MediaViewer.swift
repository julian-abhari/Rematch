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
    case file(URL)
}

struct MediaViewer: View {
    let paths: [MediaPath]
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var chromeVisible = true
    @State private var shareItems: [String: ShareItem] = [:]

    init(paths: [MediaPath], startIndex: Int = 0) {
        self.paths = paths
        _index = State(initialValue: min(max(startIndex, 0), max(paths.count - 1, 0)))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(Array(paths.enumerated()), id: \.offset) { i, item in
                    MediaPage(item: item, isCurrent: i == index) { shareItems[item.path] = $0 }
                        .tag(i)
                        .onTapGesture { withAnimation(.snappy) { chromeVisible.toggle() } }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            if chromeVisible {
                VStack {
                    topBar
                    Spacer()
                    if paths.count > 1 {
                        Text("\(index + 1) of \(paths.count)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, GamesTheme.spacingMD)
                            .padding(.vertical, GamesTheme.spacingSM)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, GamesTheme.spacingLG)
                            .accessibilityLabel("Item \(index + 1) of \(paths.count)")
                    }
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(!chromeVisible)
        .sensoryFeedback(.selection, trigger: index)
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
                case .file(let url):
                    ShareLink(item: url) { chromeIcon("square.and.arrow.up") }
                        .accessibilityLabel("Share")
                }
            } else {
                chromeIcon("square.and.arrow.up").opacity(0.4).accessibilityLabel("Share unavailable until loaded")
            }
        }
        .padding(.horizontal, GamesTheme.spacingLG)
        .padding(.top, GamesTheme.spacingSM)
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: Phase = .loading
    @State private var player: AVPlayer?
    @State private var tempFile: URL?

    enum Phase { case loading, photo(UIImage), video, failed(String) }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView().tint(.white).controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .photo(let image):
                ZoomableImage(image: image)
                    .accessibilityLabel("Photo")
                    .accessibilityHint("Pinch to zoom, double-tap to zoom in")
            case .video:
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
            }
        }
        .task(id: item.path) { await load() }
        .onChange(of: isCurrent) { _, current in if !current { player?.pause() } }
        .onDisappear {
            player?.pause()
        }
    }

    @MainActor
    private func load() async {
        phase = .loading
        do {
            if item.type == .video {
                let url = try await ImagePipeline.shared.file(path: item.path)
                tempFile = url
                player = AVPlayer(url: url)
                phase = .video
                onShareable(.file(url))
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

    func makeCoordinator() -> Coordinator { Coordinator() }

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
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        context.coordinator.imageView?.image = image
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?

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
