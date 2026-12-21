//
//  Theme.swift
//  Rematch
//
//  Consistent theme system for premium iOS look and feel
//

import SwiftUI

/// Theme constants for consistent styling across the app
enum Theme {
    // MARK: - Spacing
    
    static let spacingXS: CGFloat = 4
    static let spacingSM: CGFloat = 8
    static let spacingMD: CGFloat = 12
    static let spacingLG: CGFloat = 16
    static let spacingXL: CGFloat = 24
    
    // MARK: - Corner Radius
    
    static let radiusSM: CGFloat = 8
    static let radiusMD: CGFloat = 12
    static let radiusLG: CGFloat = 16
    static let radiusXL: CGFloat = 20
    
    // MARK: - Card Shape
    
    static let cardShape: RoundedRectangle = .init(cornerRadius: radiusLG, style: .continuous)
    static let buttonShape: Capsule = .init()
    
    // MARK: - Colors (Semantic)
    
    static let cardBackground = Color(.secondarySystemGroupedBackground)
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
            .padding(.horizontal, Theme.spacingSM)
            .padding(.vertical, Theme.spacingXS)
            .background(Theme.cardBackground)
            .clipShape(Theme.cardShape)
    }
    
    static func buttonStyle<V: View>(content: V) -> some View {
        content
            .frame(minWidth: Theme.minHitSize, minHeight: Theme.minHitSize)
    }
}

// MARK: - View Extensions

extension View {
    /// Apply card styling with consistent background, radius, and spacing
    func rematchCard() -> some View {
        self
            .background(Theme.cardBackground)
            .clipShape(Theme.cardShape)
    }
    
    /// Apply mode badge styling with proper contrast
    func rematchModeBadge(mode: GameMode) -> some View {
        self
            .font(.caption2)
            .fontWeight(.semibold)
            .padding(.horizontal, Theme.spacingSM - 4)
            .padding(.vertical, Theme.spacingXS / 2)
            .background(mode == .versus ? Theme.versusModeBackground : Theme.coopModeBackground)
            .foregroundColor(mode == .versus ? Theme.versusModeTint : Theme.coopModeTint)
            .clipShape(Capsule())
    }
    
    /// Apply success/error styling with icons for accessibility
    func rematchStatValue(value: String, type: StatType) -> some View {
        HStack(spacing: Theme.spacingXS) {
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

enum StatType {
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
        case .wins: Theme.success
        case .losses: Theme.error
        }
    }
}

// MARK: - Animation Helpers

struct RematchAnimations {
    static let snappy = .snappy
    
    static func withAnimation(_ trigger: () -> Void) {
        withAnimation(RematchAnimations.snappy, trigger)
    }
}

// MARK: - Haptic Feedback Helpers

struct Haptics {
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
