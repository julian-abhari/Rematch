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
            Circle().fill(AvatarPalette.gradient(for: seed))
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
        .accessibilityLabel(name.map { "\($0) avatar" } ?? "Avatar")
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

/// Deprecated shim for code that still calls the old name (onboarding rewrite pending).
@available(*, deprecated, renamed: "AvatarView")
typealias DinoAvatarView = AvatarView

#Preview("Avatars") {
    HStack(spacing: 12) {
        AvatarView(size: 56, name: "Alex Rivera", id: "user_a")
        AvatarView(size: 56, name: "Sam Chen", id: "user_b", showsRing: true)
        AvatarView(size: 56, name: "Jo", id: "user_c", isOnline: true)
        AvatarView(size: 56)
    }
    .padding()
}
