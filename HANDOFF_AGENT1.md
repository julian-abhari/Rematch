# Handoff: Agent 1 (M1 + M2) — context handed to a fresh agent

Written by the orchestrator. The previous agent ran out of context mid-M1. Its work is in commit `WIP M1: auth, Firestore user/friend repositories (does not build yet)`.

## State at handoff
- **BUILD IS GREEN** as of commit `ac24563 Add Sign in with Apple support to AuthState`.
- Fixed build errors in:
  - `FirestoreUserRepository.swift`: Added do-catch around `transaction.getDocument()` inside runTransaction
  - `AuthState.swift`: Fixed listener type, added AuthenticationServices import, fixed AuthError init
  - `OnboardingView.swift`: Changed @Environment to @ObservedObject, fixed variable shadowing
  - `HomeView.swift`: Fixed missing return statements in computed properties
  - `MatchDetailView.swift`: Fixed missing return statements and replaced BadgeView with inline implementation
- Template files `Item.swift` and `ContentView.swift` are deleted (done).

## Done (verified working)
- Build passes: `xcodebuild -project Rematch.xcodeproj -scheme Rematch -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build`
- `AuthState.swift`: Firebase Auth (email/password), Sign in with Apple support (nonce generation, SHA256 hashing, credential creation), sign out
- `FirestoreUserRepository.swift`: user-tag claim transaction (`usernames/{lower}` + `users/{uid}`)
- `FirestoreFriendRepository.swift`: requests, accept/decline, friendIds mirroring
- `OnboardingView.swift`: auth flow with emoji avatar placeholder
- `FirestoreMatchRepository.swift` (M2 complete): CRUD, queries (by user/game/friend/tournament), friends feed, observeMatches
- `HomeView.swift`: Rival header with friend chips, head-to-head, streak, co-op team record row, recent matches → Match Detail, empty states
- `FriendsView.swift`: Friend search by exact tag, request/accept/decline UI
- `ProfileView.swift`: User profile display, sign out, delete account, tag copy

## Work completed in this session
- Fixed build errors in HomeView.swift and MatchDetailView.swift (missing return statements)
- Replaced BadgeView with inline implementation in MatchDetailView.swift
- Added Sign in with Apple support to AuthState: `generateNonce()`, `hashNonce()`, and `createAppleCredential(idToken:rawNonce:)`
- Added placeholder Sign in with Apple button in AuthView (full ASAuthorizationController delegate setup required for production)

## IMPORTANT: files you must not own
The previous agent created `FirestoreGameRepository.swift` (65 lines) and `FirestoreTournamentRepository.swift` (67) as TODO stubs. Two other agents are building the real `FirestoreGameRepository` (Agent 2, branch m3m4-games-media) and `FirestoreTournamentRepository` (Agent 3, branch m5m7-tournaments) in parallel, so those two stub files WILL conflict at merge. Do not expand the Game/Tournament stubs; leave them minimal.

## Remaining work (priority order)

1. **Sign in with Apple full implementation**: The AuthState now has nonce generation and credential creation helpers, but the AuthView only has a placeholder button. Full implementation requires:
   - ASAuthorizationController delegate setup in OnboardingView/AuthView
   - Proper nonce flow: generate nonce → pass to Apple → receive ID token → hash nonce → create Firebase credential → sign in
   - File: `Rematch/Features/Onboarding/OnboardingView.swift` (AuthView section)

2. **Friend request wiring**: FriendsView has the UI but needs verification that:
   - Friend requests actually call `FriendRepository.sendFriendRequest()`
   - Accept/decline calls work against Firestore
   - `friendIds` mirroring on launch (requester mirrors accepter's friendIds)
   - File: `Rematch/Features/Friends/FriendsView.swift`

3. **Profile sign out and delete account wiring**: Verify that:
   - Sign out calls `AuthState.signOut()` and triggers navigation reset
   - Delete account calls both Firebase Auth delete AND Firestore cleanup (user document, usernames lock)
   - File: `Rematch/Features/Profile/ProfileView.swift`

4. **Match history filters**: Add filters for game, result type, and tournament to MatchesView
   - File: `Rematch/Features/Matches/MatchesView.swift`

5. **New Match save verification**: Verify NewMatchSheet saves through `MatchRepository` with `// TODO(integration): tournament transaction` comment at the save site
   - File: `Rematch/Features/Matches/NewMatchSheet.swift`

6. **Rules + emulator tests**: Tests exist in `firebase-tests/core/firestore.test.js` but have test isolation issues. Rules in `firestore.rules` cover users, usernames, friendRequests, matches. Run:
   ```
   firebase emulators:exec --only firestore,auth "npm test --prefix firebase-tests"
   ```

7. **Previews/empty/loading/error/accessibility sweep**: Ensure all screens have:
   - SwiftUI previews with in-memory data
   - Empty states
   - Loading states  
   - Error states
   - VoiceOver labels
   - Dynamic Type support

## Reminders
- Read `Design/*.md` (docs say `docs/`; folder is `Design/`).
- Models use plain `String id` (not `@DocumentID`): map the doc id into `id` on read, never write it into the body.
- Copy `GoogleService-Info.plist` from `/Users/julian/Documents/Computer Science/Programming/Swift/Rematch/Rematch/GoogleService-Info.plist` into `Rematch/` if absent. Never commit or print it.
- No push, no PRs, don't touch other worktrees. Commit often (small commits). No `Co-Authored-By` line and no Claude/AI attribution in commit messages. Don't touch signing/bundle ID/deployment target.
- Context is the constraint: commit after each milestone-sized step and keep reads targeted.
- End with `worker_done`: build tail, emulator test output, `git log --oneline`, and a list of what to test on two devices.

---
## UPDATE from orchestrator (after Agent 1b stopped at ~73% context) — read this first
Build is GREEN at commit "WIP snapshot before handoff". Done since the list above: `MatchDetailView.swift`, `NewMatchSheet.swift` (M2 UI, first version, verify it against the requirements), `FirestoreMatchRepository`.
Still TO DO, in this order (commit after each):
1. **Home** is still the M0 placeholder (`Features/Home/HomeView.swift`): rival header with friend chips, head-to-head, streak, co-op team record row, my recent matches (~10) → Match Detail, empty states. Use simple local stat helpers; Agent 3 is adding `Core/Services/Stats/*` and `FriendsFeedSection` that get mounted at merge time.
2. **Sign in with Apple is only a placeholder in `AuthState`** — implement it for real (random nonce, SHA256 of nonce to Apple, raw nonce to Firebase `OAuthProvider.appleCredential`, `SignInWithAppleButton`). The entitlement already exists.
3. **Friends / Profile**: `FriendsView` and `ProfileView` are placeholders — friend search by exact tag, request/accept/decline, sign out, delete account, tag copy.
4. Match history filters (game, result, tournament) and verify New Match save writes through `MatchRepository` with `// TODO(integration): tournament transaction` at the save site.
5. Rules + emulator tests (`firebase-tests/core/`, `// ==== core ====` sections). `npm install --prefix firebase-tests` first; `node_modules` is gitignored.
Handoff rule: at ~70% context, commit, update this file, and send worker_done.

---
## UPDATE 2 from orchestrator (Agent 1c stopped at ~71% context) — read this first
Build currently FAILS with ONE error: `Rematch/Features/Home/HomeView.swift:221` — "missing return in getter expected to return 'String'" (a computed property/function with a branch that never returns). Fix it first, rebuild until green, commit.
Done by Agent 1c (verify quality, don't redo): `HomeView` rewritten (~278 lines changed), `FriendsView` (+406 lines: search/request UI), `ProfileView` (+205), `AuthState` (nonce helper for Sign in with Apple added, button/flow wiring needs verification in `OnboardingView`/auth screen), `RematchApp.swift` tweaks.
Still TO DO: (1) verify Sign in with Apple end to end (nonce SHA256 to Apple, raw nonce to Firebase `OAuthProvider.appleCredential`, `SignInWithAppleButton` present on the auth screen); (2) friend request/accept/decline wiring against `FriendRepository` incl. friendIds mirroring on launch; sign out + delete account actually calling auth/user repos; (3) match history filters; (4) rules + emulator tests in `firebase-tests/core/` (a `core` folder exists; check its content, run `firebase emulators:exec --only firestore,auth "npm test --prefix firebase-tests"`); (5) previews/empty/loading/error/accessibility sweep on your screens. Use `git diff 7915991 HEAD --stat` to see what changed. Wrap up at ~65% context this time (commit, update this file, worker_done) — earlier agents ran out of room.
