//
//  MatchDetailView.swift
//  Rematch
//
//  Match detail: hero result, participants, note, edit/delete (participants only)
//

import SwiftUI

struct MatchDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let environment: AppEnvironment
    let friends: [User]  // used to resolve names/avatars; "me" is fetched separately

    @State private var match: Match
    @State private var me: User?
    @State private var extraUsers: [User] = []
    @State private var showingEditSheet = false
    @State private var showingDeleteConfirm = false
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @State private var viewerIndex: Int?

    init(match: Match, environment: AppEnvironment, friends: [User]) {
        _match = State(initialValue: match)
        self.environment = environment
        self.friends = friends
    }

    private var myUid: String { environment.authProvider.currentUserUid ?? "" }
    private var canEdit: Bool { match.participantIds.contains(myUid) }

    private func user(_ uid: String) -> User? {
        if uid == myUid, let me { return me }
        return friends.first { $0.id == uid } ?? extraUsers.first { $0.id == uid }
    }
    private func name(_ uid: String) -> String {
        uid == myUid ? "You" : (user(uid)?.displayName ?? "Someone")
    }
    private func avatar(_ uid: String) -> AvatarConfig { user(uid)?.avatar ?? AvatarConfig() }
    private func score(_ uid: String) -> Double? { match.participants.first { $0.uid == uid }?.score }

    private var winnerUid: String? {
        match.result.type == .win ? match.result.winnerUids?.first : nil
    }

    private var headline: String {
        switch match.result.type {
        case .win:
            guard let w = winnerUid else { return "Win" }
            return w == myUid ? "You won!" : "\(name(w)) won"
        case .draw: return "Draw"
        case .coopWin: return "We won!"
        case .coopLoss: return "We lost"
        case .progress: return match.result.progressLabel ?? "\(match.result.progressPercent ?? 0)% complete"
        @unknown default: return "Match"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.xl.rawValue) {
                hero
                if let desc = match.description, !desc.isEmpty {
                    infoCard(title: "Note", systemImage: "quote.bubble") { Text(desc) }
                }
                infoCard(title: "Game", systemImage: "gamecontroller") {
                    HStack {
                        Text(match.gameTitle ?? "Casual match")
                        Text(match.mode == .coop ? "Co-op" : "Versus")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, Spacing.sm.rawValue).padding(.vertical, Spacing.xs.rawValue)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                    }
                }
                if !match.media.isEmpty {
                    infoCard(title: "Media", systemImage: "photo.on.rectangle") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Spacing.md.rawValue) {
                                ForEach(Array(match.media.enumerated()), id: \.offset) { index, item in
                                    MediaThumb(path: item.path, type: item.type == .video ? .video : .photo,
                                               thumbPath: item.thumbPath, size: CGSize(width: 140, height: 140)) {
                                        viewerIndex = index
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: Radius.md.rawValue, style: .continuous))
                                    .accessibilityLabel("\(item.type == .video ? "Video" : "Photo") \(index + 1) of \(match.media.count)")
                                }
                            }
                        }
                    }
                }
                infoCard(title: "When", systemImage: "calendar") {
                    Text(match.playedAt.formatted(date: .long, time: .shortened))
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.red)
                }
            }
            .padding(Spacing.lg.rawValue)
        }
        .background(Color(.systemGroupedBackground))
        .mediaViewer(items: match.media.map { MediaPath(path: $0.path, type: $0.type == .video ? .video : .photo) }, selection: $viewerIndex)
        .navigationTitle("Match")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if canEdit {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showingEditSheet = true } label: { Label("Edit", systemImage: "pencil") }
                        Button(role: .destructive) { showingDeleteConfirm = true } label: { Label("Delete", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Match actions")
                }
            }
        }
        .sheet(isPresented: $showingEditSheet, onDismiss: { Task { await reload() } }) {
            NewMatchSheet(environment: environment, editing: match)
        }
        .confirmationDialog("Delete this match?", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
            Button("Delete Match", role: .destructive) { Task { await deleteMatch() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes it for everyone who played.")
        }
        .disabled(isDeleting)
        .sensoryFeedback(.warning, trigger: isDeleting)
        .task {
            await resolveUsers()
            #if DEBUG
            if DebugLaunch.has("-autoDelete") {
                try? await Task.sleep(for: .seconds(2))
                await deleteMatch()
            }
            #endif
        }
    }

    // MARK: Hero

    private var hero: some View {
        let ids = match.participantIds
        let left = ids.first { $0 == myUid } ?? ids.first ?? ""
        let right = ids.first { $0 != left } ?? ""
        return VStack(spacing: Spacing.lg.rawValue) {
            HStack(alignment: .center, spacing: Spacing.lg.rawValue) {
                heroSide(left)
                if match.mode == .versus, let a = score(left), let b = score(right) {
                    Text("\(Int(a)) – \(Int(b))")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .minimumScaleFactor(0.6)
                        .accessibilityLabel("\(Int(a)) to \(Int(b))")
                } else {
                    Text("vs").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                }
                heroSide(right)
            }
            Text(headline)
                .font(.title2.weight(.bold))
            if match.result.type == .progress, let pct = match.result.progressPercent {
                ProgressView(value: Double(pct), total: 100).padding(.horizontal, Spacing.xl.rawValue)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.xl.rawValue)
        .background(
            RoundedRectangle(cornerRadius: Radius.xl.rawValue, style: .continuous)
                .fill(heroTint.opacity(0.18))
        )
        .accessibilityElement(children: .combine)
    }

    private var heroTint: Color {
        switch match.result.type {
        case .win: winnerUid == myUid ? .green : .red
        case .coopWin: .green
        case .coopLoss: .red
        default: .accentColor
        }
    }

    private func heroSide(_ uid: String) -> some View {
        let expression: DinoExpression = {
            switch match.result.type {
            case .win: return uid == winnerUid ? .smug : .shocked
            case .coopWin: return .happy
            case .coopLoss: return .sad
            default: return .neutral
            }
        }()
        return VStack(spacing: Spacing.sm.rawValue) {
            AvatarView(config: avatar(uid), expression: expression, size: 72, name: name(uid), id: uid)
            Text(name(uid)).font(.subheadline.weight(.medium)).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private func infoCard<C: View>(title: String, systemImage: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm.rawValue) {
            Label(title, systemImage: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            content().font(.body)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.lg.rawValue)
        .cardStyle()
    }

    // MARK: Data

    private func resolveUsers() async {
        me = try? await environment.userRepository.getUser(uid: myUid)
        for uid in match.participantIds where uid != myUid && !friends.contains(where: { $0.id == uid }) {
            if let u = try? await environment.userRepository.getUser(uid: uid) { extraUsers.append(u) }
        }
    }

    private func reload() async {
        if let fresh = try? await environment.matchRepository.getMatch(id: match.id) {
            withAnimation(.snappy) { match = fresh }
            NotificationCenter.default.post(name: .matchesDidChange, object: nil)
        }
    }

    private func deleteMatch() async {
        guard canEdit, !isDeleting else { return }
        isDeleting = true
        do {
            // Storage media first: the storage rules authorize deletes through the match doc.
            try await MediaCleanup.deleteMatchAndMedia(match, matchRepository: environment.matchRepository, storage: environment.storageService)
            NotificationCenter.default.post(name: .matchesDidChange, object: nil)
            dismiss()
        } catch {
            isDeleting = false
            errorMessage = "Couldn't delete: \(error.localizedDescription)"
        }
    }
}

// MARK: - Preview

#Preview("Win") {
    let friends: [User] = [
        User(id: "user_raptor_001", displayName: "Alex Rivera", userTag: "alex#0001", avatar: AvatarConfig(), friendIds: []),
        User(id: "user_tricera_002", displayName: "Tricera Friend", userTag: "tricera#0002", avatar: AvatarConfig(), friendIds: [])
    ]
    
    MatchDetailView(
        match: Match(
            id: "match1",
            participantIds: ["user_raptor_001", "user_tricera_002"],
            participants: [
                Participant(uid: "user_raptor_001", score: 10),
                Participant(uid: "user_tricera_002", score: 5)
            ],
            gameId: "chess",
            gameTitle: "Chess",
            mode: .versus,
            result: MatchResult(
                type: .win,
                winnerUids: ["user_raptor_001"],
                progressPercent: nil,
                progressLabel: nil
            ),
            description: "Great game!",
            media: [],
            playedAt: Date(),
            createdBy: "user_raptor_001",
            createdAt: Date(),
            updatedAt: Date()
        ),
        environment: AppEnvironment(useInMemory: true),
        friends: friends
    )
}

#Preview("Co-op Progress") {
    MatchDetailView(
        match: Match(
            id: "match2",
            participantIds: ["user_raptor_001", "user_tricera_002"],
            participants: [
                Participant(uid: "user_raptor_001", score: nil),
                Participant(uid: "user_tricera_002", score: nil)
            ],
            gameId: "portal2",
            gameTitle: "Portal 2",
            mode: .coop,
            result: MatchResult(
                type: .progress,
                winnerUids: nil,
                progressPercent: 75,
                progressLabel: "Chapter 5 of 8"
            ),
            description: nil,
            media: [],
            playedAt: Date(),
            createdBy: "user_raptor_001",
            createdAt: Date(),
            updatedAt: Date()
        ),
        environment: AppEnvironment(useInMemory: true),
        friends: []
    )
}
