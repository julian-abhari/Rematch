//
//  ProfileStepView.swift
//  Rematch
//
//  Claim a user-tag (debounced live availability) + display name.
//  Assigns a neutral initials avatar; the stored AvatarConfig stays at its defaults so art can plug in later.
//

import SwiftUI

struct ProfileStepView: View {
    let environment: AppEnvironment
    let suggestedName: String
    @Binding var displayName: String
    @Binding var userTag: String
    let onClaimed: () -> Void

    enum TagState: Equatable {
        case idle
        case invalid(String)
        case checking
        case available
        case taken
        case failed(String)
    }

    @State private var tagState: TagState = .idle
    @State private var isLoading = false
    @State private var claimError: String?
    @State private var successTick = 0
    @State private var errorTick = 0
    @FocusState private var focus: Field?
    private enum Field { case name, tag }

    private static let tagPattern = #"^[a-z0-9._]{3,20}$"#

    private var trimmedName: String { displayName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var normalizedTag: String { userTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    private var canContinue: Bool { !trimmedName.isEmpty && tagState == .available && !isLoading }

    var body: some View {
        StepScaffold(title: "Claim your tag", subtitle: "Friends find you by your tag. Pick something people will remember.") {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Spacer()
                    InitialsAvatar(name: trimmedName.isEmpty ? "?" : trimmedName, size: 88, ring: true)
                        .animation(.snappy, value: trimmedName)
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel("Display name")
                    TextField("What should friends call you?", text: $displayName)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.next)
                        .focused($focus, equals: .name)
                        .onSubmit { focus = .tag }
                        .onChange(of: displayName) { _, v in if v.count > 30 { displayName = String(v.prefix(30)) } }
                        .fieldChrome(focused: focus == .name)
                }

                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel("User tag")
                    HStack(spacing: 4) {
                        Text("@").font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(.secondary)
                        TextField("your_tag", text: $userTag)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .focused($focus, equals: .tag)
                            .onChange(of: userTag) { _, v in
                                let lowered = v.lowercased()
                                if lowered != v { userTag = lowered }
                                claimError = nil
                            }
                        statusIcon
                    }
                    .fieldChrome(focused: focus == .tag, invalid: isInvalidState)

                    TagStatusBanner(state: tagState)
                        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: tagState)

                    Text("3–20 characters: letters, numbers, dots and underscores.")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                if let claimError { InlineMessage(text: claimError) }
            }
        } actions: {
            Button { Task { await claimTag() } } label: {
                PillLabel(title: "Continue", loading: isLoading)
            }
            .buttonStyle(.pill)
            .disabled(!canContinue)
        }
        .task(id: normalizedTag) { await checkAvailability() }
        .onAppear {
            if displayName.isEmpty { displayName = suggestedName }
            #if DEBUG
            if let t = DebugLaunch.value(after: "-profileTag") { userTag = t }
            if let n = DebugLaunch.value(after: "-profileName") { displayName = n }
            #endif
        }
        .sensoryFeedback(.success, trigger: successTick)
        .sensoryFeedback(.error, trigger: errorTick)
        .sensoryFeedback(.selection, trigger: tagState)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text).font(.system(.footnote, design: .rounded).weight(.semibold)).foregroundStyle(.secondary)
            .textCase(.uppercase).tracking(0.6)
    }

    private var isInvalidState: Bool {
        switch tagState { case .invalid, .taken, .failed: true; default: false }
    }

    @ViewBuilder private var statusIcon: some View {
        switch tagState {
        case .checking: ProgressView().transition(.scale.combined(with: .opacity))
        case .available:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.mint).font(.title3)
                .transition(.scale.combined(with: .opacity))
        case .taken, .invalid, .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red).font(.title3)
                .transition(.scale.combined(with: .opacity))
        case .idle: EmptyView()
        }
    }

    // MARK: Availability (debounced via .task(id:) cancellation)

    private func checkAvailability() async {
        let tag = normalizedTag
        if tag.isEmpty { tagState = .idle; return }
        if tag.count < 3 { withAnimation { tagState = .invalid("Minimum 3 characters") }; return }
        if tag.count > 20 { withAnimation { tagState = .invalid("Maximum 20 characters") }; return }
        guard tag.range(of: Self.tagPattern, options: .regularExpression) != nil else {
            withAnimation { tagState = .invalid("Only letters, numbers, dots and underscores") }
            return
        }

        withAnimation { tagState = .checking }
        // Debounce: wait 400ms; a newer keystroke cancels this task
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }

        do {
            let available = try await environment.userRepository.isUserTagAvailable(tag)
            guard !Task.isCancelled else { return }
            withAnimation { tagState = available ? .available : .taken }
        } catch {
            guard !Task.isCancelled else { return }
            withAnimation { tagState = .failed("Couldn't check right now. Make sure you're online.") }
        }
    }

    // MARK: Claim

    private func claimTag() async {
        focus = nil
        isLoading = true
        claimError = nil
        defer { isLoading = false }

        let tag = normalizedTag
        guard tag.range(of: Self.tagPattern, options: .regularExpression) != nil else {
            claimError = "User tag must be 3-20 characters, containing only letters, numbers, dots and underscores"
            errorTick += 1
            return
        }
        guard let uid = environment.authProvider.currentUserUid else {
            claimError = "Not signed in. Please sign in first."
            errorTick += 1
            return
        }

        do {
            // Avatar fields stay at AvatarConfig defaults; the UI shows an initials avatar until art ships.
            try await environment.userRepository.claimUserTag(uid: uid, displayName: trimmedName, userTag: tag, avatar: AvatarConfig())
            userTag = tag
            successTick += 1
            onClaimed()
        } catch {
            // Race: someone claimed it between check and claim
            let message = error.localizedDescription.lowercased()
            if message.contains("taken") {
                withAnimation { tagState = .taken }
            } else {
                claimError = error.localizedDescription
            }
            errorTick += 1
        }
    }
}

// MARK: - Live availability banner

/// Big animated status under the tag field: checking / available / taken / invalid.
private struct TagStatusBanner: View {
    let state: ProfileStepView.TagState

    var body: some View {
        Group {
            switch state {
            case .idle:
                EmptyView()
            case .checking:
                banner(icon: "ellipsis", text: "Checking availability…", color: .secondary, fill: Color.primary.opacity(0.06), pulse: true)
            case .available:
                banner(icon: "checkmark.seal.fill", text: "It's yours. Nobody has it yet.", color: Color(UIColor { $0.userInterfaceStyle == .dark
                    ? UIColor(red: 0.45, green: 0.90, blue: 0.72, alpha: 1)   // ~11:1 on dark
                    : UIColor(red: 0.00, green: 0.38, blue: 0.27, alpha: 1) }), // ~7:1 on light
                    fill: Brand.mint.opacity(0.18))
            case .taken:
                banner(icon: "person.fill.xmark", text: "Already taken. Try another.", color: .red, fill: Color.red.opacity(0.12))
            case .invalid(let why):
                banner(icon: "exclamationmark.triangle.fill", text: why, color: .orange, fill: Color.orange.opacity(0.14))
            case .failed(let why):
                banner(icon: "wifi.exclamationmark", text: why, color: .red, fill: Color.red.opacity(0.12))
            }
        }
        .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
    }

    private func banner(icon: String, text: String, color: Color, fill: Color, pulse: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .symbolEffect(.pulse, isActive: pulse)
            Text(text)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
