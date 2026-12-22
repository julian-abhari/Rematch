//
//  GamesTheme.swift
//  Rematch
//
//  Consistent theme system for premium iOS look and feel
//

import SwiftUI

/// GamesTheme constants for consistent styling across the app
enum GamesTheme {
    // MARK: - Spacing
    
    static let spacingXS: CGFloat = Spacing.xs.rawValue
    static let spacingSM: CGFloat = Spacing.sm.rawValue
    static let spacingMD: CGFloat = Spacing.md.rawValue
    static let spacingLG: CGFloat = Spacing.lg.rawValue
    static let spacingXL: CGFloat = Spacing.xl.rawValue
    
    // MARK: - Corner Radius
    
    static let radiusSM: CGFloat = Radius.sm.rawValue
    static let radiusMD: CGFloat = Radius.md.rawValue
    static let radiusLG: CGFloat = Radius.lg.rawValue
    static let radiusXL: CGFloat = Radius.xl.rawValue
    
    // MARK: - Card Shape
    
    static let cardShape: RoundedRectangle = .init(cornerRadius: radiusLG, style: .continuous)
    static let buttonShape: Capsule = .init()
    
    // MARK: - Colors (Semantic)
    
    static let cardBackground = Color(.secondarySystemGroupedBackground)  // same as Theme.cardStyle()
    static let cardBorder = Color(.systemGray5).opacity(0.3)
    
    // Success/Error colors with good contrast
    static let success = Color(red: 0.2, green: 0.65, blue: 0.3)
    static let successBackground = Color(red: 0.9, green: 0.96, blue: 0.92)
    static let error = Color(red: 0.8, green: 0.25, blue: 0.3)
    static let errorBackground = Color(red: 0.96, green: 0.92, blue: 0.92)
    
    // Mode badges with tinted backgrounds for better contrast
    static let versusModeTint = Color.orange
    static let versusModeBackground = Color.orange.opacity(0.15)
    static let coopModeTint = Color.green
    static let coopModeBackground = Color.green.opacity(0.15)
    
    // MARK: - Typography
    
    static func titleStyle() -> Font {
        .title.bold()
    }
    
    static func headlineStyle() -> Font {
        .headline
    }
    
    static func bodyStyle() -> Font {
        .body
    }
    
    static func captionStyle() -> Font {
        .caption
    }
    
    // MARK: - Hit Targets
    
    static let minHitSize: CGFloat = 44
    
    // MARK: - View Modifiers
    
    static func cardStyle<V: View>(content: V) -> some View {
        content
            .padding(.horizontal, GamesTheme.spacingSM)
            .padding(.vertical, GamesTheme.spacingXS)
            .background(GamesTheme.cardBackground)
            .clipShape(GamesTheme.cardShape)
    }
    
    static func buttonStyle<V: View>(content: V) -> some View {
        content
            .frame(minWidth: GamesTheme.minHitSize, minHeight: GamesTheme.minHitSize)
    }
}

// MARK: - View Extensions

extension View {
    /// Apply card styling with consistent background, radius, and spacing
    func rematchCard() -> some View {
        self
            .background(GamesTheme.cardBackground)
            .clipShape(GamesTheme.cardShape)
    }
    
    /// Apply mode badge styling with proper contrast
    func rematchModeBadge(mode: GameMode) -> some View {
        self
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, GamesTheme.spacingSM - 4)
            .padding(.vertical, GamesTheme.spacingXS / 2)
            .background(mode == .versus ? GamesTheme.versusModeBackground : GamesTheme.coopModeBackground)
            .foregroundColor(mode == .versus ? GamesTheme.versusModeTint : GamesTheme.coopModeTint)
            .clipShape(Capsule())
    }
    
    /// Apply success/error styling with icons for accessibility
    func rematchStatValue(value: String, type: GamesStatType) -> some View {
        HStack(spacing: GamesTheme.spacingXS) {
            Image(systemName: type.icon)
                .foregroundColor(type.color)
            Text(value)
                .font(.title2)
                .fontWeight(.bold)
                .foregroundColor(type.color)
                .monospacedDigit()
        }
    }
}

enum GamesStatType {
    case wins
    case losses
    
    var icon: String {
        switch self {
        case .wins: "arrow.up.circle"
        case .losses: "arrow.down.circle"
        }
    }
    
    var color: Color {
        switch self {
        case .wins: GamesTheme.success
        case .losses: GamesTheme.error
        }
    }
}

// MARK: - Animation Helpers

struct GamesAnimations {
    static let snappy: Animation = .snappy
    
    static func animate(_ body: () -> Void) {
        SwiftUI.withAnimation(snappy, body)
    }
}

// MARK: - Haptic Feedback Helpers

struct GamesHaptics {
    static func impactLight() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }
    
    static func impactMedium() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
    }
    
    static func success() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }
    
    static func error() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.error)
    }
}

// MARK: - ModeBadge (restored; used by GamePicker)
struct ModeBadge: View {
    let mode: GameMode
    
    var body: some View {
        Text(mode.displayName)
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(mode == .versus ? Color.orange : Color.green)
            .foregroundColor(.white)
            .cornerRadius(4)
    }
}

// MARK: - Zoom transition (iOS 18+, no-op on iOS 17)

extension View {
    @ViewBuilder func gamesTransitionSource(id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { matchedTransitionSource(id: id, in: namespace) } else { self }
    }

    @ViewBuilder func gamesZoomTransition(id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { navigationTransition(.zoom(sourceID: id, in: namespace)) } else { self }
    }
}
