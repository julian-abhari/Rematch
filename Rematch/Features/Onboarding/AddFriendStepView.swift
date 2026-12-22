//
//  AddFriendStepView.swift
//  Rematch
//
//  Add a friend by user-tag (skippable) with a share-sheet invite fallback.
//

import SwiftUI

struct AddFriendStepView: View {
    let environment: AppEnvironment
    let myTag: String
    let onNext: () -> Void

    @State private var query = ""
    @State private var found: User?
    @State private var searched = false
    @State private var isSearching = false
    @State private var isSending = false
    @State private var sent = false
    @State private var errorMessage: String?
    @State private var successTick = 0
    @State private var errorTick = 0
    @FocusState private var focused: Bool

    private var cleanQuery: String {
        var q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.hasPrefix("@") { q.removeFirst() }
        return q
    }

    private var inviteText: String {
        let tag = myTag.isEmpty ? "" : " My tag is @\(myTag)."
        return "Join me on Rematch. Settle it, keep score, run it back.\(tag)"
    }

    var body: some View {
        StepScaffold(title: "Add a Friend", subtitle: "Rivalries need two. Search for a friend by their tag.") {
            Section {
                HStack(spacing: 4) {
                    Text("@").foregroundStyle(.secondary)
                    TextField("their_tag", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .focused($focused)
                        .onSubmit { Task { await search() } }
                        .onChange(of: query) { _, _ in found = nil; searched = false; sent = false; errorMessage = nil }
                    if isSearching { ProgressView() }
                    else {
                        Button { Task { await search() } } label: {
                            Image(systemName: "magnifyingglass").frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        .disabled(cleanQuery.count < 3)
                        .accessibilityLabel("Search")
                    }
                }
            } header: {
                Text("Their Tag")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if searched && found == nil {
                        InlineMessage(text: "No one with that tag yet.", tint: Brand.warning, icon: "person.fill.questionmark")
                        Text("Not on Rematch yet? Send them an invite instead.")
                    }
                    if let errorMessage { InlineMessage(text: errorMessage) }
                }
            }

            if let found {
                Section { resultRow(found) }
            }

            Section {
                ShareLink(item: inviteText) {
                    Label("Invite a Friend by Message", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("You can do this any time in Me → Friends.")
            }
        } actions: {
            if sent {
                Button(action: onNext) { ActionLabel("Continue") }.primaryAction()
            } else {
                Button(action: onNext) { ActionLabel("Skip for Now") }.secondaryAction()
            }
        }
        .animation(.snappy, value: found?.id)
        .sensoryFeedback(.success, trigger: successTick)
        .sensoryFeedback(.error, trigger: errorTick)
        .onAppear {
            #if DEBUG
            if let q = DebugLaunch.value(after: "-friendQuery") { query = q; Task { await search() } }
            #endif
        }
    }

    private func resultRow(_ user: User) -> some View {
        HStack(spacing: 12) {
            InitialsAvatar(name: user.displayName, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName).font(.headline)
                Text("@\(user.userTag)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if sent {
                Label("Sent", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.forest)
            } else {
                Button { Task { await send(to: user) } } label: {
                    ActionLabel("Add", loading: isSending)
                }
                .buttonStyle(.borderedProminent)
                .fixedSize()
                .disabled(isSending)
            }
        }
    }

    private func search() async {
        guard cleanQuery.count >= 3 else { return }
        focused = false
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }
        do {
            let user = try await environment.userRepository.getUserByTag(cleanQuery)
            // Don't offer to add yourself
            found = (user?.id == environment.authProvider.currentUserUid) ? nil : user
            searched = true
        } catch {
            errorMessage = "Couldn't search right now. Check your connection."
            errorTick += 1
        }
    }

    private func send(to user: User) async {
        guard let uid = environment.authProvider.currentUserUid else {
            errorMessage = "Not signed in."; errorTick += 1; return
        }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        do {
            try await environment.friendRepository.sendFriendRequest(fromUid: uid, toUserTag: user.userTag)
            sent = true
            successTick += 1
        } catch {
            errorMessage = error.localizedDescription
            errorTick += 1
        }
    }
}
