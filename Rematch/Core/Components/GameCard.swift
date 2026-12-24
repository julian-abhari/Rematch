//
//  GameCard.swift
//  Rematch
//
//  Game card: 3:4 cover (cached, downsampled) with a deterministic gradient placeholder.
//

import SwiftUI

/// Cover art for a game: loads `coverPhotoPath` through the shared pipeline, otherwise a
/// gradient placeholder with the game's kind symbol. Fills the space offered (clip it yourself).
struct GameCoverView: View {
    let game: Game
    var maxPixel: CGFloat = 600
    var showsSymbol = true

    @State private var image: UIImage?
    @State private var version = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// "CK" for "Catan Kingdoms": makes a grid of cover-less games distinguishable at a glance.
    private var initials: String {
        let letters = game.title.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }
        return letters.joined().uppercased()
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: Self.gradient(for: game.id), startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else if showsSymbol {
                VStack(spacing: 4) {
                    Image(systemName: game.kind == .board ? "dice.fill" : "gamecontroller.fill")
                        .font(.title)
                    if !initials.isEmpty { Text(initials).font(.headline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.5) }
                }
                .foregroundStyle(.white.opacity(0.9))
                .accessibilityHidden(true)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: image != nil)
        .onReceive(NotificationCenter.default.publisher(for: .gamesDidChange)) { _ in version += 1 }
        .task(id: "\(game.coverPhotoPath ?? "")#\(version)") {
            guard let path = game.coverPhotoPath else { image = nil; return }
            image = try? await ImagePipeline.shared.image(path: path, maxPixel: maxPixel)
        }
    }

    /// Stable per-game colors (same game, same gradient, light or dark).
    static func gradient(for key: String) -> [Color] {
        let seed = key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        let hue = Double(seed) / 360
        return [Color(hue: hue, saturation: 0.55, brightness: 0.78),
                Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.58)]
    }
}

struct GameCard: View {
    let game: Game
    var record: String?
    var onTap: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            onTap?()
        } label: {
            VStack(alignment: .leading, spacing: GamesTheme.spacingSM) {
                Color.clear
                    .aspectRatio(typeSize.isAccessibilitySize ? 16.0 / 9.0 : 4.0 / 3.0, contentMode: .fit)
                    .overlay { GameCoverView(game: game) }
                    .overlay(alignment: .bottomTrailing) {
                        if let record { RecordChip(text: record).padding(GamesTheme.spacingSM) }
                    }
                    .clipShape(GamesTheme.cardShape)
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)

                VStack(alignment: .leading, spacing: GamesTheme.spacingXS) {
                    Text(game.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: GamesTheme.spacingSM) {
                        Text(game.mode.displayName).rematchModeBadge(mode: game.mode)
                        Image(systemName: game.kind == .board ? "dice" : "gamecontroller")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens game details")
    }

    private var accessibilityText: String {
        var text = "\(game.title), \(game.kind.displayName), \(game.mode.displayName)"
        if let record { text += ", record \(record.replacingOccurrences(of: "-", with: " and "))" }
        return text
    }
}

/// "7-5" chip shown over the cover. Material keeps it legible on any cover, light or dark.
struct RecordChip: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "trophy.fill")
            .font(.caption.weight(.semibold).monospacedDigit())
            .padding(.horizontal, GamesTheme.spacingSM)
            .padding(.vertical, GamesTheme.spacingXS)
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
            .foregroundStyle(.white)
    }
}

/// Subtle press feedback that respects Reduce Motion.
struct PressableCardStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
    }
}

#Preview("Cards") {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 24) {
        GameCard(game: Game(title: "Catan", kind: .board, mode: .versus, createdBy: "u"), record: "7-5")
        GameCard(game: Game(title: "Stardew Valley", kind: .video, mode: .coop, createdBy: "u"))
    }
    .padding()
}
