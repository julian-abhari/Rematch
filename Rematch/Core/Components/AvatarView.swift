//
//  AvatarView.swift
//  Rematch
//
//  Single avatar component, circular. Shows the user's dinosaur with their wearable emojis when
//  `config` has a dino from DinoCatalog; otherwise initials on a deterministic gradient.
//  Every call site must pass THAT user's `AvatarConfig` (`user.avatar`).
//

import SwiftUI

struct AvatarView: View {
    /// The user's stored avatar. Default (no dino) renders initials.
    var config: AvatarConfig = AvatarConfig()
    /// Unused (kept so older call sites compile).
    var expression: DinoExpression? = nil
    var size: CGFloat = 60
    /// Display name used for initials. Nil falls back to a person glyph.
    var name: String? = nil
    /// Stable id (user id) that seeds the gradient. Falls back to name.
    var id: String? = nil
    /// Photo to show instead of initials when there is no dino (not wired to uploads yet).
    var photoURL: URL? = nil
    var showsRing = false
    var isOnline: Bool? = nil

    private var dino: DinoOption? { DinoCatalog.option(for: config.dino) }
    private var seed: String { id ?? name ?? config.dino ?? "avatar" }

    private var initials: String {
        guard let name else { return "" }
        let parts = name.split(whereSeparator: { $0.isWhitespace })
        let letters = parts.prefix(2).compactMap { $0.first }
        return String(letters).uppercased()
    }

    var body: some View {
        ZStack {
            Circle().fill(dino != nil ? AvatarPalette.gradient(config.background, seed: seed) : AvatarPalette.gradient(for: seed))
            if let dino {
                DinoArtwork(option: dino, size: size, blackLines: config.blackLines)
                AccessoryLayer(accessories: config.accessories, size: size)
            } else if let photoURL {
                AsyncImage(url: photoURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    initialsLabel
                }
                .clipShape(Circle())
            } else {
                initialsLabel
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5)
        }
        .overlay {
            if showsRing {
                Circle()
                    .strokeBorder(Color.accentColor, lineWidth: max(2, size * 0.04))
                    .padding(-size * 0.06)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let isOnline {
                Circle()
                    .fill(isOnline ? Color.green : Color.gray)
                    .frame(width: size * 0.26, height: size * 0.26)
                    .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: max(1.5, size * 0.04)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let base = name.map { "\($0) avatar" } ?? "Avatar"
        guard dino != nil, !config.accessories.isEmpty else { return base }
        let worn = config.accessories.map { WearableCatalog.name(for: $0.emoji) }.joined(separator: ", ")
        return "\(base), wearing \(worn)"
    }

    @ViewBuilder private var initialsLabel: some View {
        if initials.isEmpty {
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
        } else {
            Text(initials)
                .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
    }
}

/// The dino image (vector asset), inset so wearables near the edge still have room.
struct DinoArtwork: View {
    let option: DinoOption
    let size: CGFloat
    var blackLines = false

    var body: some View {
        Image(option.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(blackLines ? Color.black : Color.white)
            // Full size: the art canvas is the avatar, so head anchors and wearables share coordinates.
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Draws accessories at positions normalized to `size` (0...1), so they look right at any avatar size.
struct AccessoryLayer: View {
    let accessories: [AvatarAccessory]
    let size: CGFloat

    var body: some View {
        ZStack {
            ForEach(accessories) { a in
                Text(a.emoji)
                    .font(.system(size: a.scale * size))
                    .fixedSize()
                    .rotationEffect(.degrees(a.rotation))
                    .position(x: a.x * size, y: a.y * size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Curated gradient pairs; mid-tone so white initials read in light and dark.
enum AvatarPalette {
    static let pairs: [(Color, Color)] = [
        (Color(red: 0.36, green: 0.42, blue: 0.93), Color(red: 0.55, green: 0.30, blue: 0.85)), // indigo-violet
        (Color(red: 0.10, green: 0.56, blue: 0.78), Color(red: 0.12, green: 0.70, blue: 0.62)), // ocean-teal
        (Color(red: 0.93, green: 0.42, blue: 0.36), Color(red: 0.90, green: 0.30, blue: 0.55)), // coral-rose
        (Color(red: 0.95, green: 0.58, blue: 0.20), Color(red: 0.92, green: 0.38, blue: 0.30)), // amber-orange
        (Color(red: 0.20, green: 0.65, blue: 0.45), Color(red: 0.10, green: 0.55, blue: 0.62)), // green-teal
        (Color(red: 0.55, green: 0.38, blue: 0.82), Color(red: 0.85, green: 0.38, blue: 0.70)), // purple-pink
        (Color(red: 0.25, green: 0.50, blue: 0.90), Color(red: 0.20, green: 0.68, blue: 0.85)), // blue-sky
        (Color(red: 0.55, green: 0.60, blue: 0.25), Color(red: 0.30, green: 0.62, blue: 0.40)), // olive-green
    ]

    /// Light gradients, offered in the editor (they suit black outlines). Not used for automatic colors.
    static let light: [(Color, Color)] = [
        (Color(red: 1.00, green: 0.88, blue: 0.55), Color(red: 1.00, green: 0.72, blue: 0.52)), // sunshine
        (Color(red: 0.72, green: 0.93, blue: 0.80), Color(red: 0.62, green: 0.86, blue: 0.94)), // mint
        (Color(red: 0.99, green: 0.79, blue: 0.86), Color(red: 0.86, green: 0.78, blue: 0.98)), // cotton candy
        (Color(red: 0.95, green: 0.95, blue: 0.97), Color(red: 0.80, green: 0.82, blue: 0.87)), // paper
    ]

    /// Everything a user can pick. The index is stored on the user: append only.
    static let choices = pairs + light
    static let choiceNames = ["Indigo", "Ocean", "Coral", "Amber", "Jade", "Orchid", "Sky", "Olive",
                              "Sunshine", "Mint", "Cotton candy", "Paper"]

    /// The chosen gradient, or the automatic one for `seed`.
    static func gradient(_ choice: Int?, seed: String) -> LinearGradient {
        guard let choice, choices.indices.contains(choice) else { return gradient(for: seed) }
        let p = choices[choice]
        return LinearGradient(colors: [p.0, p.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Stable across launches (Swift's hashValue is randomized, so use FNV-1a).
    static func index(for seed: String) -> Int {
        var h: UInt64 = 0xcbf29ce484222325
        for b in seed.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Int(h % UInt64(pairs.count))
    }

    static func gradient(for seed: String) -> LinearGradient {
        let p = pairs[index(for: seed)]
        return LinearGradient(colors: [p.0, p.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

#Preview("Avatars") {
    HStack(spacing: 12) {
        AvatarView(size: 56, name: "Alex Rivera", id: "user_a")
        AvatarView(size: 56, name: "Sam Chen", id: "user_b", showsRing: true)
        AvatarView(size: 56, name: "Jo", id: "user_c", isOnline: true)
        AvatarView(size: 56)
        AvatarView(config: .dressed("trex", "🎩", "🕶️"), size: 56, name: "Dino", id: "user_d")
    }
    .padding()
}
