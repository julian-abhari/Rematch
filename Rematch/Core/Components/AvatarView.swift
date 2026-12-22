//
//  AvatarView.swift
//  Rematch
//
//  Single avatar component: initials on a deterministic gradient, circular.
//  Hand-drawn art / outfit customizer can plug in later via `artwork`.
//

import SwiftUI

struct AvatarView: View {
    /// Kept so existing call sites compile; art-based avatars will read this later.
    var config: AvatarConfig = AvatarConfig()
    /// Unused for now (reserved for art-based avatars).
    var expression: DinoExpression? = nil
    var size: CGFloat = 60
    /// Display name used for initials. Nil falls back to a person glyph.
    var name: String? = nil
    /// Stable id (user id) that seeds the gradient. Falls back to name.
    var id: String? = nil
    /// Photo to show instead of initials (not wired to uploads yet).
    var photoURL: URL? = nil
    var showsRing = false
    var isOnline: Bool? = nil

    private var seed: String { id ?? name ?? config.colorway }

    private var initials: String {
        guard let name else { return "" }
        let parts = name.split(whereSeparator: { $0.isWhitespace })
        let letters = parts.prefix(2).compactMap { $0.first }
        return String(letters).uppercased()
    }

    var body: some View {
        ZStack {
            Circle().fill(AvatarPalette.color(for: seed))
            if let photoURL {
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
                    .fill(isOnline ? Brand.forest : Color.gray)
                    .frame(width: size * 0.26, height: size * 0.26)
                    .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: max(1.5, size * 0.04)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name.map { "\($0) avatar" } ?? "Avatar")
    }

    @ViewBuilder private var initialsLabel: some View {
        if initials.isEmpty {
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white.opacity(0.95))
        } else {
            Text(initials)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
    }
}

/// Curated flat colors, all dark enough for white initials (>= 4.5:1) in light and dark mode.
enum AvatarPalette {
    static let colors: [Color] = [
        Color(red: 0.11, green: 0.48, blue: 0.24), // forest
        Color(red: 0.13, green: 0.34, blue: 0.66), // shield blue
        Color(red: 0.70, green: 0.22, blue: 0.20), // heart red
        Color(red: 0.55, green: 0.37, blue: 0.02), // antique gold
        Color(red: 0.08, green: 0.45, blue: 0.47), // lake teal
        Color(red: 0.29, green: 0.33, blue: 0.40), // stone
        Color(red: 0.45, green: 0.26, blue: 0.52), // dusk plum
        Color(red: 0.36, green: 0.40, blue: 0.12), // moss
    ]

    /// Stable across launches (Swift's hashValue is randomized, so use FNV-1a).
    static func index(for seed: String) -> Int {
        var h: UInt64 = 0xcbf29ce484222325
        for b in seed.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return Int(h % UInt64(colors.count))
    }

    static func color(for seed: String) -> Color { colors[index(for: seed)] }
}

#Preview("Avatars") {
    HStack(spacing: 12) {
        AvatarView(size: 56, name: "Alex Rivera", id: "user_a")
        AvatarView(size: 56, name: "Sam Chen", id: "user_b", showsRing: true)
        AvatarView(size: 56, name: "Jo", id: "user_c", isOnline: true)
        AvatarView(size: 56)
    }
    .padding()
}
