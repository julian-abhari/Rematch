//
//  OnboardingComponents.swift
//  Rematch
//
//  Shared building blocks for the onboarding steps.
//

import SwiftUI

/// Capsule-dot progress indicator (current step is a wide gradient capsule).
struct ProgressCapsules: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule(style: .continuous)
                    .fill(i <= index ? AnyShapeStyle(Brand.accent) : AnyShapeStyle(Color.primary.opacity(0.15)))
                    .frame(width: i == index ? 28 : 8, height: 8)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(index + 1) of \(count)")
    }
}

/// Standard scaffold for a form-style step: big title, subtitle, scrolling content, pinned actions.
struct StepScaffold<Content: View, Actions: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: () -> Content
    @ViewBuilder var actions: () -> Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize { scaffold.safeAreaPadding(.bottom, 0) } else { scaffold.safeAreaInset(edge: .bottom, spacing: 0) { pinnedActions } }
    }

    private var pinnedActions: some View {
        VStack(spacing: 12) { actions() }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 12)
            // Scrolled content must not show through around the buttons. Invisible on short pages.
            .background {
                Color(.systemGroupedBackground)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.15)],
                                         startPoint: .top, endPoint: .bottom))
                    .ignoresSafeArea()
            }
    }

    private var scaffold: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title)
                        .font(.largeTitle.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                content()
                // Large accessibility sizes: actions scroll with content instead of pinning (no overlap)
                if typeSize.isAccessibilitySize { VStack(spacing: 12) { actions() } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Native-feeling text field: grouped-row fill, hairline border, accent border when focused.
struct FieldChrome: ViewModifier {
    var focused: Bool
    var invalid = false

    func body(content: Content) -> some View {
        content
            .font(.body)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(border, lineWidth: focused || invalid ? 2 : 1)
            )
            .animation(.easeOut(duration: 0.15), value: focused)
    }

    private var border: Color {
        if invalid { return Brand.error }
        if focused { return Brand.violet }
        return Color(.separator)
    }
}

extension View {
    func fieldChrome(focused: Bool, invalid: Bool = false) -> some View {
        modifier(FieldChrome(focused: focused, invalid: invalid))
    }
}

/// Small inline message under a field (error / hint).
struct InlineMessage: View {
    let text: String
    var tint: Color = Brand.error
    var icon = "exclamationmark.circle.fill"

    var body: some View {
        Label(text, systemImage: icon)
            .font(.footnote)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

/// Plain text button ("Skip", "Not now").
struct TextLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Label for a pill that can show a spinner while loading.
struct PillLabel: View {
    let title: String
    var loading = false
    var tint: Color = .white

    var body: some View {
        ZStack {
            Text(title).opacity(loading ? 0 : 1)
            if loading { ProgressView().tint(tint) }
        }
    }
}
