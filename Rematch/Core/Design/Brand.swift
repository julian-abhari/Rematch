//
//  Brand.swift
//  Rematch
//
//  Signature look: one violet-to-magenta gradient (primary button, hero header, winner highlight,
//  top-of-screen wash). Everything else is plain system UI.
//

import SwiftUI

// MARK: - Palette

enum Brand {
    static let indigo  = Color(red: 0.13, green: 0.09, blue: 0.42)
    static let deep    = Color(red: 0.06, green: 0.04, blue: 0.22)
    static let violet  = Color(red: 0.43, green: 0.24, blue: 0.93)
    static let magenta = Color(red: 0.78, green: 0.20, blue: 0.56)
    static let orange  = Color(red: 1.00, green: 0.55, blue: 0.32)
    static let mint    = Color(red: 0.24, green: 0.85, blue: 0.66)

    /// Gradient used for primary buttons and accents.
    static let accent = LinearGradient(colors: [violet, magenta], startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Kept for source compatibility: the signature gradient is the only gradient pair.
    static let warm = accent

    // Semantic status colors: adaptive, so text keeps >= 4.5:1 (WCAG AA) on grouped backgrounds in both
    // appearances. GamesTheme and the onboarding banners alias these; do not hard-code greens/reds.
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static let success = adaptive(light: UIColor(red: 0.13, green: 0.55, blue: 0.24, alpha: 1),
                                  dark: UIColor(red: 0.35, green: 0.82, blue: 0.48, alpha: 1))
    static let successBackground = adaptive(light: UIColor(red: 0.9, green: 0.96, blue: 0.92, alpha: 1),
                                            dark: UIColor(red: 0.35, green: 0.82, blue: 0.48, alpha: 0.18))
    /// Text on a mint tint (onboarding "It's yours"): ~7:1 light, ~11:1 dark.
    static let availableText = adaptive(light: UIColor(red: 0.00, green: 0.38, blue: 0.27, alpha: 1),
                                        dark: UIColor(red: 0.45, green: 0.90, blue: 0.72, alpha: 1))
    static let error = adaptive(light: UIColor(red: 0.75, green: 0.2, blue: 0.25, alpha: 1),
                                dark: UIColor(red: 1.0, green: 0.45, blue: 0.45, alpha: 1))
    static let errorBackground = adaptive(light: UIColor(red: 0.96, green: 0.92, blue: 0.92, alpha: 1),
                                          dark: UIColor(red: 1.0, green: 0.45, blue: 0.45, alpha: 0.18))
}

// MARK: - Background

/// Plain system grouped background with one quiet violet wash fading out from the top.
/// Static (no motion), adaptive, and the same on every onboarding step.
struct GradientBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [Brand.violet.opacity(scheme == .dark ? 0.30 : 0.16), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 360)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// Full-width 52pt rounded button. `.gradient` is the one primary action per screen;
/// `.secondary` is a quiet filled button with primary-colored text.
/// Disabled states stay legible: primary turns into a neutral fill with secondary text.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case gradient, secondary }
    var kind: Kind = .gradient
    static let height: CGFloat = 52
    static let radius: CGFloat = 14
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(foreground)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.center)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .padding(.horizontal, 16)
            .background(background, in: RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
    }

    private var foreground: Color {
        if kind == .gradient && isEnabled { return .white }
        return isEnabled ? .primary : Color(.secondaryLabel)
    }

    private var background: AnyShapeStyle {
        if kind == .gradient && isEnabled { return AnyShapeStyle(Brand.accent) }
        return AnyShapeStyle(Color(.tertiarySystemFill))
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle(kind: .gradient) }
    static func pill(_ kind: PillButtonStyle.Kind) -> PillButtonStyle { PillButtonStyle(kind: kind) }
}

// MARK: - Initials Avatar

/// Neutral default avatar: initials on a deterministic gradient. Real artwork plugs in later
/// (stored `AvatarConfig` is untouched).
struct InitialsAvatar: View {
    let name: String
    var size: CGFloat = 56
    var ring = false

    private var initials: String {
        let parts = name.split(whereSeparator: { $0 == " " || $0 == "." }).filter { !$0.isEmpty }
        let letters = parts.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    /// Same palette and stable hash as the in-app `AvatarView`, so a person keeps one look everywhere.
    private var pair: (Color, Color) { AvatarPalette.pairs[AvatarPalette.index(for: name)] }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(Circle())
            .overlay { if ring { Circle().strokeBorder(Color(.systemBackground), lineWidth: 2).padding(-1).overlay(Circle().strokeBorder(Brand.violet, lineWidth: 2).padding(-3)) } }
            .accessibilityHidden(true)
    }
}

