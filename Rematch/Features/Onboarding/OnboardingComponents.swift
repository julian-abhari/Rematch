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
    }

    private var scaffold: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title)
                        .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(.body, design: .rounded))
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

/// Rounded filled text-field chrome with a gradient focus ring and optional error state.
struct FieldChrome: ViewModifier {
    var focused: Bool
    var invalid = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .font(.system(.body, design: .rounded))
            .padding(.horizontal, 18)
            .frame(minHeight: 56)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.08) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(border, lineWidth: focused || invalid ? 2 : 1)
            )
            .shadow(color: focused ? Brand.violet.opacity(0.25) : .black.opacity(scheme == .dark ? 0 : 0.05), radius: focused ? 14 : 8, y: 4)
            .animation(.easeOut(duration: 0.2), value: focused)
            .animation(.easeOut(duration: 0.2), value: invalid)
    }

    private var border: AnyShapeStyle {
        if invalid { return AnyShapeStyle(Color.red.opacity(0.8)) }
        if focused { return AnyShapeStyle(Brand.accent) }
        return AnyShapeStyle(Color.primary.opacity(0.10))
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
    var tint: Color = .red
    var icon = "exclamationmark.circle.fill"

    var body: some View {
        Label(text, systemImage: icon)
            .font(.system(.footnote, design: .rounded).weight(.medium))
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

/// Secondary action on a calm background (outlined pill).
struct OutlinePillStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.semibold))
            .foregroundStyle(.primary)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.center)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: PillButtonStyle.height)
            .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Plain text button ("Skip", "Not now").
struct TextLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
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
