//
//  OnboardingComponents.swift
//  Rematch
//
//  Shared building blocks for the onboarding steps. Native SwiftUI: Form rows, system buttons,
//  one primary action pinned at the bottom (think a system setup screen).
//

import SwiftUI

/// Thin native progress bar for the steps between welcome and done.
struct StepProgress: View {
    let count: Int
    let index: Int

    var body: some View {
        ProgressView(value: Double(index + 1), total: Double(count))
            .progressViewStyle(.linear)
            .tint(.accentColor)
            .animation(.default, value: index)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(index + 1) of \(count)")
    }
}

/// Standard scaffold for a step: large title, short text, grouped form content, actions pinned at the bottom.
/// `content` supplies `Section`s. At accessibility text sizes the actions scroll with the content instead.
struct StepScaffold<Content: View, Actions: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: () -> Content
    @ViewBuilder var actions: () -> Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.largeTitle.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(subtitle)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
            }
            content()
            if typeSize.isAccessibilitySize {
                Section { actions() }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typeSize.isAccessibilitySize {
                VStack(spacing: 8) { actions() }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Brand.parchment)
            }
        }
    }
}

/// Full-width label for a large system button; swaps to a spinner while loading.
struct ActionLabel: View {
    let title: String
    var systemImage: String?
    var loading = false

    init(_ title: String, systemImage: String? = nil, loading: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.loading = loading
    }

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ZStack {
            Group {
                if let systemImage { Label(title, systemImage: systemImage) } else { Text(title) }
            }
            .opacity(loading ? 0 : 1)
            if loading { ProgressView() }
        }
        .frame(maxWidth: .infinity)
        // Disabled prominent buttons dim their white label into the gray fill; keep the text readable.
        .foregroundStyle(isEnabled ? Color.white : Color.primary)
    }
}

extension View {
    /// Primary action: large prominent system button. Disabled stays a clearly visible (gray) button.
    func primaryAction() -> some View {
        modifier(PrimaryActionModifier())
    }
    /// Secondary action: large bordered system button with a primary-colored label (readable in dark mode).
    func secondaryAction() -> some View {
        buttonStyle(.bordered).controlSize(.large).tint(.primary)
    }
}

private struct PrimaryActionModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(isEnabled ? Color.accentColor : Color(.systemGray))
    }
}

/// Small inline message under a field (error / hint).
struct InlineMessage: View {
    let text: String
    var tint: Color = Brand.heart
    var icon = "exclamationmark.circle.fill"

    var body: some View {
        Label(text, systemImage: icon)
            .font(.footnote)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
    }
}
