//
//  Theme.swift
//  Rematch
//
//  Design system for consistent spacing, colors, and styles across the app.
//
//  API Overview:
//  - Spacing: .spacing(.sm), .spacing(.md), etc. (8/12/16/24 pt scale)
//  - Radius: .radius(.sm), .radius(.lg) (continuous corner radius)
//  - CardStyle: modifier for consistent card backgrounds
//  - PrimaryButtonStyle: full-width 50pt primary action buttons
//  - Haptics: sensory feedback helpers for key interactions
//
//  Accent: `AccentColor` in Assets is the brand violet (light + dark variants) so system controls,
//  `.borderedProminent`, selected chips and tab tint match onboarding's `Brand.violet`.
//  Typography decision: body UI uses the system font with Dynamic Type text styles. The rounded
//  design (`.system(design: .rounded)`) is reserved for display moments (onboarding headlines,
//  hero scores) and should use @ScaledMetric or a text style, never a fixed size.
//
//  Usage: Apply these consistently across all views. Other agents will adopt
//  this design system after merge, so keep the API small and documented.

import SwiftUI

// MARK: - Spacing Scale

/// Spacing scale for consistent padding/margins across the app
public enum Spacing: CGFloat, CaseIterable {
    case xs = 4
    case sm = 8
    case md = 12
    case lg = 16
    case xl = 24
    case xxl = 32
    
    /// Get the spacing value (in points)
    public var pointValue: CGFloat {
        self.rawValue
    }
}

// MARK: - Corner Radius Scale

/// Corner radius scale for consistent rounded corners
public enum Radius: CGFloat, CaseIterable {
    case sm = 8
    case md = 12
    case lg = 16
    case xl = 20
    
    /// Get the radius value (in points)
    public var pointValue: CGFloat {
        self.rawValue
    }
}

// MARK: - Card Style

/// Consistent card background style using system grouped backgrounds
/// Works in both light and dark mode
public struct CardStyle: ViewModifier {
    public func body(content: Content) -> some View {
        content
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: Radius.lg.rawValue, style: .continuous))
    }
}

public extension View {
    /// Apply consistent card styling
    func cardStyle() -> some View {
        modifier(CardStyle())
    }

    /// Extra room at the end of every scroll view below, so the last row can scroll clear of the floating
    /// tab bar / home indicator (the bar gets taller at accessibility sizes, so the room scales).
    func clearsFloatingBars() -> some View {
        modifier(ClearsFloatingBars())
    }
}

// MARK: - Primary Button Style

/// Full-width primary action button style (50pt tall)
public struct PrimaryButtonStyle: ButtonStyle {
    public static let height: CGFloat = 50
    
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(height: PrimaryButtonStyle.height)
            .buttonStyle(.borderedProminent)
            .tint(.accentColor)
    }
}

public extension Button {
    /// Apply primary button style (full-width, 50pt tall)
    func primaryStyle() -> some View {
        buttonStyle(PrimaryButtonStyle())
    }
}

// MARK: - Haptics Helpers

/// Haptic feedback helpers for key interactions
public enum Haptics {
    /// Success haptic (e.g., after saving a match)
    public static func success() {
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }
    
    /// Selection haptic (e.g., when selecting a friend or rival)
    public static func selection() {
        #if os(iOS)
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
        #endif
    }
    
    /// Error haptic (e.g., when an action fails)
    public static func error() {
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
        #endif
    }
    
    /// Impact haptic (e.g., when selecting a winner)
    public static func impact(light: Bool = true) {
        #if os(iOS)
        let style: UIImpactFeedbackGenerator.FeedbackStyle = light ? .light : .medium
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
        #endif
    }
}

// MARK: - Text Styles

/// Helper for consistent text styling with Dynamic Type support
public extension Font {
    /// Large title with rounded design (for hero scores)
    static func heroTitle() -> Font {
        .system(.largeTitle, design: .rounded)
            .weight(.bold)
    }
    
    /// Title with rounded design (for section headers)
    static func heroTitleSmall() -> Font {
        .system(.title, design: .rounded)
            .weight(.bold)
    }
}

// MARK: - Empty State Icon

/// Default empty state icon for various states
public enum EmptyStateIcon {
    case emptyFace
    case dumbbell
    case trophy
    case friend
    
    public var systemName: String {
        switch self {
        case .emptyFace: "face.smiling"
        case .dumbbell: "dumbbell"
        case .trophy: "trophy"
        case .friend: "person.2"
        }
    }
}

// MARK: - Navigation helper

/// Wraps content in a NavigationStack unless it is already pushed inside another stack.
struct OptionalNavigationStack<Content: View>: View {
    let embedded: Bool
    @ViewBuilder var content: () -> Content
    var body: some View {
        if embedded { content() } else { NavigationStack { content() } }
    }
}


private struct ClearsFloatingBars: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var room: CGFloat = 24
    func body(content: Content) -> some View {
        content.contentMargins(.bottom, room, for: .scrollContent)
    }
}
