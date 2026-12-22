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
        StepScaffold(title: "Claim Your Tag", subtitle: "Friends find you by your tag. Pick something people will remember.") {
            Section {
                HStack {
                    Spacer()
                    InitialsAvatar(name: trimmedName.isEmpty ? "?" : trimmedName, size: 80)
                        .animation(.snappy, value: trimmedName)
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }

            Section("Display Name") {
                TextField("What should friends call you?", text: $displayName)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.next)
                    .focused($focus, equals: .name)
                    .onSubmit { focus = .tag }
                    .onChange(of: displayName) { _, v in if v.count > 30 { displayName = String(v.prefix(30)) } }
            }

            Section {
                HStack(spacing: 4) {
                    Text("@").foregroundStyle(.secondary)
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
            } header: {
                Text("User Tag")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    TagStatusLabel(state: tagState)
                    Text("3–20 characters: letters, numbers, dots and underscores.")
                    if let claimError { InlineMessage(text: claimError) }
                }
            }
        } actions: {
            Button { Task { await claimTag() } } label: {
                ActionLabel("Continue", loading: isLoading)
            }
            .primaryAction()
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

    @ViewBuilder private var statusIcon: some View {
        switch tagState {
        case .checking: ProgressView()
        case .available:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.forest)
        case .taken, .invalid, .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.heart)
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

// MARK: - Live availability status

/// Status under the tag field: checking / available / taken / invalid.
private struct TagStatusLabel: View {
    let state: ProfileStepView.TagState

    var body: some View {
        switch state {
        case .idle:
            EmptyView()
        case .checking:
            Label("Checking availability…", systemImage: "ellipsis").foregroundStyle(.secondary)
        case .available:
            Label("It's yours. Nobody has it yet.", systemImage: "checkmark.seal.fill").foregroundStyle(Brand.forest)
        case .taken:
            Label("Already taken. Try another.", systemImage: "person.fill.xmark").foregroundStyle(Brand.heart)
        case .invalid(let why):
            Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Brand.warning)
        case .failed(let why):
            Label(why, systemImage: "wifi.exclamationmark").foregroundStyle(Brand.heart)
        }
    }
}
