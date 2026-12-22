//
//  GamesTheme.swift
//  Rematch
//
//  Consistent theme system for a native iOS look and feel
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
    static let cardBorder = Color(.separator).opacity(0.3)
    
    // Success/Error colors live in Brand (adaptive, AA contrast).
    static let success = Brand.success
    static let successBackground = Brand.successBackground
    static let error = Brand.error
    static let errorBackground = Brand.errorBackground
    
    // Mode badges with tinted backgrounds for better contrast
    static let versusModeTint = Brand.goldText
    static let versusModeBackground = Brand.gold.opacity(0.18)
    static let coopModeTint = Brand.shield
    static let coopModeBackground = Brand.shield.opacity(0.14)
    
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
}

// MARK: - View Extensions

extension View {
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

// MARK: - Zoom transition (iOS 18+, no-op on iOS 17)

extension View {
    @ViewBuilder func gamesTransitionSource(id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { matchedTransitionSource(id: id, in: namespace) } else { self }
    }

    @ViewBuilder func gamesZoomTransition(id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { navigationTransition(.zoom(sourceID: id, in: namespace)) } else { self }
    }
}
