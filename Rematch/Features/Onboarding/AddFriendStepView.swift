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
        StepScaffold(title: "Add a friend", subtitle: "Rivalries need two. Search for a friend by their tag.") {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 4) {
                    Text("@").font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(.secondary)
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
                            Image(systemName: "magnifyingglass").font(.body.weight(.semibold))
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .disabled(cleanQuery.count < 3)
                        .accessibilityLabel("Search")
                    }
                }
                .fieldChrome(focused: focused)

                if let found {
                    resultCard(found).transition(.scale(scale: 0.95).combined(with: .opacity))
                } else if searched {
                    VStack(alignment: .leading, spacing: 8) {
                        InlineMessage(text: "No one with that tag yet.", tint: .orange, icon: "person.fill.questionmark")
                        Text("Not on Rematch yet? Send them an invite instead.")
                            .font(.system(.footnote, design: .rounded)).foregroundStyle(.secondary)
                    }
                }

                if let errorMessage { InlineMessage(text: errorMessage) }

                ShareLink(item: inviteText) {
                    Label("Invite a friend by message", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(OutlinePillStyle())

                Text("You can do this any time in Me → Friends.")
                    .font(.system(.footnote, design: .rounded)).foregroundStyle(.secondary)
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: found?.id)
            .animation(.snappy, value: sent)
        } actions: {
            if sent {
                Button(action: onNext) { Text("Continue") }.buttonStyle(.pill)
            } else {
                Button(action: onNext) { Text("Skip for now") }.buttonStyle(OutlinePillStyle())
            }
        }
        .sensoryFeedback(.success, trigger: successTick)
        .sensoryFeedback(.error, trigger: errorTick)
        .onAppear {
            #if DEBUG
            if let q = DebugLaunch.value(after: "-friendQuery") { query = q; Task { await search() } }
            #endif
        }
    }

    private func resultCard(_ user: User) -> some View {
        HStack(spacing: 14) {
            InitialsAvatar(name: user.displayName, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(user.displayName).font(.system(.headline, design: .rounded))
                Text("@\(user.userTag)").font(.system(.subheadline, design: .rounded)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if sent {
                Label("Sent", systemImage: "checkmark")
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(Brand.mint)
            } else {
                Button { Task { await send(to: user) } } label: {
                    PillLabel(title: "Add", loading: isSending)
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20).frame(minHeight: 44)
                        .background(Brand.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isSending)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.background.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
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
