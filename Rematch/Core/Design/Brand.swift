//
//  Brand.swift
//  Rematch
//
//  Premium visual language used by onboarding (and available to other features):
//  gradient palette, GradientBackground, PillButtonStyle, InitialsAvatar, GlassCard.
//

import SwiftUI

// MARK: - Palette

enum Brand {
    static let indigo  = Color(red: 0.13, green: 0.09, blue: 0.42)
    static let deep    = Color(red: 0.06, green: 0.04, blue: 0.22)
    static let violet  = Color(red: 0.43, green: 0.24, blue: 0.93)
    static let magenta = Color(red: 0.90, green: 0.27, blue: 0.64)
    static let orange  = Color(red: 1.00, green: 0.55, blue: 0.32)
    static let mint    = Color(red: 0.24, green: 0.85, blue: 0.66)

    /// Gradient used for primary buttons and accents.
    static let accent = LinearGradient(colors: [violet, magenta], startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Warm gradient for highlights (winner, confetti-moment accents).
    static let warm = LinearGradient(colors: [magenta, orange], startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Avatar gradient pairs; picked deterministically from a name.
    static let avatarPairs: [(Color, Color)] = [
        (violet, magenta),
        (Color(red: 0.20, green: 0.45, blue: 0.98), violet),
        (magenta, orange),
        (Color(red: 0.10, green: 0.70, blue: 0.80), Color(red: 0.20, green: 0.45, blue: 0.98)),
        (Color(red: 0.16, green: 0.78, blue: 0.55), Color(red: 0.10, green: 0.62, blue: 0.80)),
        (orange, Color(red: 0.98, green: 0.78, blue: 0.30)),
    ]
}

// MARK: - Gradient Background

/// Full-bleed gradient with soft glow blobs. `.hero` is the vivid welcome look,
/// `.calm` is the quieter backdrop for form steps. Supports light and dark.
struct GradientBackground: View {
    enum Style { case hero, calm }
    var style: Style = .calm
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        ZStack {
            LinearGradient(colors: baseColors, startPoint: .topLeading, endPoint: .bottomTrailing)
            glow(glowA, size: 380).offset(x: drift ? 120 : 60, y: drift ? -230 : -280)
            glow(glowB, size: 340).offset(x: drift ? -130 : -80, y: drift ? 300 : 360)
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { drift = true }
        }
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, size: CGFloat) -> some View {
        Circle().fill(color).frame(width: size, height: size).blur(radius: 90)
    }

    private var dark: Bool { scheme == .dark }

    private var baseColors: [Color] {
        switch style {
        case .hero:
            return dark ? [Brand.deep, Brand.indigo, Color(red: 0.36, green: 0.14, blue: 0.62)]
                        : [Color(red: 0.24, green: 0.18, blue: 0.80), Brand.violet, Color(red: 0.80, green: 0.30, blue: 0.78)]
        case .calm:
            return dark ? [Color(red: 0.05, green: 0.04, blue: 0.14), Color(red: 0.09, green: 0.06, blue: 0.25)]
                        : [Color(red: 0.96, green: 0.95, blue: 1.0), Color(red: 0.90, green: 0.88, blue: 0.99)]
        }
    }
    private var glowA: Color { style == .hero ? Brand.magenta.opacity(dark ? 0.55 : 0.6) : Brand.violet.opacity(dark ? 0.35 : 0.22) }
    private var glowB: Color { style == .hero ? Brand.orange.opacity(dark ? 0.35 : 0.5) : Brand.magenta.opacity(dark ? 0.18 : 0.14) }
}

// MARK: - Pill Button

/// 56pt continuous-capsule button. `.gradient` for primary actions on calm backgrounds,
/// `.white` for primary on the hero gradient, `.glass` for secondary.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case gradient, white, glass }
    var kind: Kind = .gradient
    static let height: CGFloat = 56
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.semibold))
            .foregroundStyle(foreground)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.center)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .padding(.horizontal, 20)
            .background(background)
            .overlay(Capsule(style: .continuous).strokeBorder(stroke, lineWidth: kind == .glass ? 1 : 0))
            .clipShape(Capsule(style: .continuous))
            .shadow(color: shadow, radius: 18, y: 8)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .gradient: .white
        case .white: Brand.indigo
        case .glass: .white
        }
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .gradient: Brand.accent
        case .white: Color.white
        case .glass: Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
        }
    }

    private var stroke: Color { .white.opacity(0.35) }

    private var shadow: Color {
        switch kind {
        case .gradient: Brand.violet.opacity(0.45)
        case .white: .black.opacity(0.25)
        case .glass: .clear
        }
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

    private var pair: (Color, Color) {
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return Brand.avatarPairs[sum % Brand.avatarPairs.count]
    }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white.opacity(ring ? 0.9 : 0.25), lineWidth: ring ? 3 : 1))
            .shadow(color: pair.0.opacity(0.4), radius: size * 0.15, y: size * 0.06)
            .accessibilityHidden(true)
    }
}

// MARK: - Glass Card

struct GlassCard: ViewModifier {
    var radius: CGFloat = 24
    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 20, y: 10)
    }
}

extension View {
    func glassCard(radius: CGFloat = 24) -> some View { modifier(GlassCard(radius: radius)) }
}
