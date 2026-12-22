//
//  Brand.swift
//  Rematch
//
//  The one place the palette lives. Colors and mood only, loosely inspired by classic
//  adventure-game fields and ruins: forest green, gold, royal blue, heart red, parchment.
//  Every color is adaptive (light + dark) and picked so text keeps >= 4.5:1 on grouped backgrounds.
//
//  Roles:
//  - forest   accent / primary actions (also the `AccentColor` asset: keep the two in sync)
//  - gold     wins and highlights. Fills and icons only; use `goldText` for any small text on light
//  - shield   secondary: info, selection, co-op
//  - heart    destructive and losses
//  - parchment  subtle warm tint for light-mode grouped backgrounds (dark mode stays system)
//

import SwiftUI

enum Brand {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    private static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    // MARK: Core palette

    /// Hylian forest green. White on light (5.3:1); 6.5:1 as text on black in dark mode.
    static let forest = adaptive(light: rgb(0x1B7A3E), dark: rgb(0x34A35B))
    /// Triforce-style gold. Fill/icon color for wins and highlights (not small text on light).
    static let gold = adaptive(light: rgb(0xC99A12), dark: rgb(0xF2C230))
    /// Gold that is safe as small text: 6:1 on light, bright on dark.
    static let goldText = adaptive(light: rgb(0x7A5A00), dark: rgb(0xF2C230))
    /// Royal shield blue.
    static let shield = adaptive(light: rgb(0x2257A8), dark: rgb(0x6FA3F5))
    /// Heart red.
    static let heart = adaptive(light: rgb(0xC0282D), dark: rgb(0xFF6B66))

    // MARK: Backgrounds

    /// Warm parchment tint for light-mode grouped backgrounds. Dark mode is the system grouped background.
    static let parchment = adaptive(light: rgb(0xF4EFE2), dark: UIColor.systemGroupedBackground)
    /// Cards sitting on `parchment`.
    static let parchmentCard = adaptive(light: rgb(0xFFFDF8), dark: UIColor.secondarySystemGroupedBackground)

    // MARK: Semantic status (aliases used across the app)

    static let success = forest
    static let error = heart
    static let warning = goldText
    static let info = shield
    static let successBackground = forest.opacity(0.14)
    static let errorBackground = heart.opacity(0.14)
    static let highlightBackground = gold.opacity(0.18)
    /// Text on a `successBackground` tint.
    static let availableText = forest
}

extension ShapeStyle where Self == Color {
    static var forest: Color { Brand.forest }
    static var gold: Color { Brand.gold }
    static var shield: Color { Brand.shield }
    static var heart: Color { Brand.heart }
}

// MARK: - Backgrounds

extension View {
    /// Grouped-list backgrounds with the subtle parchment tint in light mode. Use on List/Form/ScrollView screens.
    func parchmentBackground() -> some View {
        modifier(ParchmentBackground())
    }
}

private struct ParchmentBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Brand.parchment.ignoresSafeArea())
    }
}

// MARK: - Initials Avatar

/// Neutral default avatar: initials on a flat palette color. Real artwork plugs in later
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
    private var color: Color { AvatarPalette.colors[AvatarPalette.index(for: name)] }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .overlay(Circle().strokeBorder(ring ? Brand.gold : .clear, lineWidth: ring ? 3 : 0))
            .accessibilityHidden(true)
    }
}
