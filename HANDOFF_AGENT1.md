# Handoff: Agent 1 (M1 + M2) — context handed to a fresh agent

Written by the orchestrator. The previous agent ran out of context mid-M1. Its work is in commit `WIP M1: auth, Firestore user/friend repositories (does not build yet)`.

## State at handoff
- Branch builds up to M0 + a partially done M1. **`xcodebuild` currently FAILS.**
- Known error: `Rematch/Core/Repositories/FirestoreUserRepository.swift:48` — `transaction.getDocument(_:)` throws, but the call is inside a non-throwing `runTransaction` closure. Fix with `do { try ... } catch { errorPointer?.pointee = error as NSError; return nil }` around every throwing call inside the closure (also `Firestore.Encoder().encode`, `setData`). More errors may appear once this one is fixed; build repeatedly until clean.
- Template files `Item.swift` and `ContentView.swift` are deleted (done).

## Done (needs verifying once the build is green)
- `AuthState.swift` rewritten for Firebase Auth (Apple + email) — review it for correctness: Apple sign-in must use a random nonce (SHA256 of the nonce sent to Apple, raw nonce to Firebase).
- `FirestoreUserRepository.swift` (user-tag claim transaction: `usernames/{lower}` + `users/{uid}`), `FirestoreFriendRepository.swift` (requests, accept/decline, friendIds mirroring).
- `OnboardingView.swift` rewritten with the auth flow (large; check it matches Design/ONBOARDING.md and uses emoji avatars).
- `AppEnvironment.swift` updated to register the Firestore repositories.

## IMPORTANT: files you must not own
The previous agent created `FirestoreGameRepository.swift` (65 lines), `FirestoreTournamentRepository.swift` (67) and `FirestoreMatchRepository.swift` (67) as TODO stubs. Two other agents are building the real `FirestoreGameRepository` (Agent 2, branch m3m4-games-media) and `FirestoreTournamentRepository` (Agent 3, branch m5m7-tournaments) in parallel, so those two stub files WILL conflict at merge. Do not expand the Game/Tournament stubs; leave them minimal. `FirestoreMatchRepository` IS yours (M2) — replace the stub with the real implementation.

## Remaining work (priority order)
1. Get `xcodebuild -project Rematch.xcodeproj -scheme Rematch -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build` green. Commit.
2. Finish/verify M1: Sign in with Apple + email auth, user-tag claim, friend search by exact tag, send/accept/decline, `friendIds` mirroring (accepter writes own; requester mirrors on next launch), sign out, account deletion in Profile, emoji avatar placeholder.
3. M2: `FirestoreMatchRepository` (create/edit/delete, queries per Design/DATA_MODEL.md, `observeMatches`), New Match sheet (participants, versus + co-op/progress result, scores, description, date, placeholder slots for game picker, media and tournament toggle), Home (rival header with friend chips, head-to-head, streak, recent matches), Match Detail (result-based avatar expressions, edit/delete), history filters. Leave `// TODO(integration): tournament transaction` at the save site. Agents 2 and 3 are delivering `GamePicker`, `MediaPicker`, and `Core/Services/Stats/` helpers (`HeadToHeadStats`, `StreakStats`, `CoopStats`) and `FriendsFeedSection` — do NOT build those; write simple local helpers or clearly marked placeholders.
4. Rules + emulator tests for users, usernames, friendRequests, matches: `firebase-tests/core/`, inside `// ==== core ====` sections of `firestore.rules` and `firestore.indexes.json`. Run `firebase emulators:exec --only firestore,auth "npm test --prefix firebase-tests"`.

## Reminders
- Read `Design/*.md` (docs say `docs/`; folder is `Design/`).
- Models use plain `String id` (not `@DocumentID`): map the doc id into `id` on read, never write it into the body.
- Copy `GoogleService-Info.plist` from `/Users/julian/Documents/Computer Science/Programming/Swift/Rematch/Rematch/GoogleService-Info.plist` into `Rematch/` if absent. Never commit or print it.
- No push, no PRs, don't touch other worktrees. Commit often (small commits). No `Co-Authored-By` line and no Claude/AI attribution in commit messages. Don't touch signing/bundle ID/deployment target.
- Context is the constraint: commit after each milestone-sized step and keep reads targeted.
- End with `worker_done`: build tail, emulator test output, `git log --oneline`, and a list of what to test on two devices.
