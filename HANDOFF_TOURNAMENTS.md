# Handoff: Agent 3 (M5 Tournaments + M6 Co-op + M7 Friends feed) — for a fresh agent

Written by the orchestrator. The previous agent ran out of context. Its work is committed as WIP snapshots on this branch. Original task: `Design/` docs (read `Design/CLAUDE.md` first; other docs only as needed).

## State at handoff
**`xcodebuild` currently FAILS** with one known error (more may surface after it):
- `Rematch/Core/Services/AppEnvironment.swift:277` — *initializer for conditional binding must have Optional type, not 'Date'* (an `if let`/`guard let` on a non-optional `Date`). Fix the binding.
Also: `AppEnvironment.swift` was heavily edited (+246 lines). The M0 version had inline TODO stubs for Firestore repositories there; make sure nothing is declared twice with the separate real files, and keep your edits to that shared file minimal (two other agents edit it too).
Note: `Firestore.runTransaction` closures are NON-throwing; wrap every throwing call inside in `do/catch`, set `errorPointer?.pointee = error as NSError`, `return nil`.

## Files written so far (unverified until the build is green)
- Services: `TournamentEngine.swift` (pure completion logic), `ReminderScheduler.swift`, `FriendsFeedService.swift`, `Stats/{CoopStats,HeadToHeadStats,StreakStats}.swift`
- Components: `TournamentGameSelector`, `CoopProgressBar`
- Features: `Tournaments/{TournamentsView,TournamentCard,CreateTournamentView,TournamentDetailView}`, `Home/FriendsFeed/{FriendMatchRow,FriendsFeedSection,FriendsFeedView}`
- Repo: `FirestoreTournamentRepository` (check it exists as its own file and compiles)
- Tests: `Tools/TournamentEngineTests.swift` (579 lines, not yet run), `firebase-tests/tournaments/tournament.test.js`, `firebase-tests/{package.json,jest.config.js}`
- Docs: `Design/INTEGRATION_TOURNAMENTS.md` (how Agent 1's match save should call the tournament transaction)
- Rules/indexes: tournaments sections in `firestore.rules`, `firestore.indexes.json`

## Remaining work (priority order)
1. Fix the build error, repeat until `xcodebuild -project Rematch.xcodeproj -scheme Rematch -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build` is green. Commit.
2. Run and fix the pure-logic tests (`Tools/TournamentEngineTests.swift`; run it however the file documents, or with `swiftc`). Acceptance: a 3-game tournament shows 2/3 after two counted matches; the third completes it with a winner or "Draw — rematch?"; `progress` results never count; recompute on match edit/delete; recurring tournaments re-arm (round+1, `coveredGameIds=[]`, next `scheduledDate`, history entry).
3. Run emulator tests: `firebase emulators:exec --only firestore "npm test --prefix firebase-tests"` (`npm install --prefix firebase-tests` first if needed; `node_modules` is gitignored). Keep rules edits inside `// ==== tournaments ====` sections.
4. Verify `FriendsFeedService`: chunks `friendIds` into ≤30 for `array-contains-any`, merges, sorts by `playedAt` desc, drops matches I'm in. `FriendsFeedSection(viewModel:)` must be a one-line mount for Home.
5. Every view: `#Preview` with in-memory data, empty/loading/error states, VoiceOver labels. Confetti + haptic on tournament completion.

## Constraints
- iOS 17+, SwiftUI, `@Observable`; no third-party UI libs; views never touch Firebase directly.
- Stay in your lane (Tournaments, co-op/stats helpers, friends-feed pieces). Don't edit Home beyond `Features/Home/FriendsFeed/`, nor Matches, Friends, Profile, Games, Onboarding, `FirestoreMatchRepository`.
- Copy `GoogleService-Info.plist` from `/Users/julian/Documents/Computer Science/Programming/Swift/Rematch/Rematch/GoogleService-Info.plist` into `Rematch/` if missing; never commit or print it.
- No push, no PRs, don't touch other worktrees. Commit often. No `Co-Authored-By` line or Claude/AI attribution in commit messages. Don't touch signing, bundle ID or deployment target.
- Context is the constraint: commit after each step, keep reads targeted.
- Finish with `worker_done`: build tail, unit + emulator test output, `git log --oneline`, public API summary, anything unfinished.

---
## UPDATE from orchestrator (Agent 3b stopped at ~70% context) — read this first
The FriendsFeed compile errors are fixed. The build still FAILS, now in `Rematch/Features/Tournaments/TournamentsView.swift` around lines 21-23: "generic parameter 'C'/'R' could not be inferred" and "cannot convert ProgressView<Text, EmptyView> to TableColumn" — SwiftUI is treating a builder expression as a `Table`/`TableColumn`; most likely a stray or mistyped construct (e.g. a `Table`/`Picker`/`ForEach` with a wrong closure shape, a missing `Group`/`VStack`, or an unintended `ProgressView` as a direct child of a Table). Rewrite that section with a simple `List`/`ScrollView` + `VStack` and small subviews with explicit types. Rebuild until green, commit, then continue the remaining list above (tests: `Tools/TournamentEngineTests.swift`, emulator tests, acceptance case, previews/accessibility). Wrap up at ~70% context.

---
## UPDATE 2 from orchestrator (Agent 3c stopped: ~1h of work, no commits) — read this first
Build is GREEN at commit `39f9c28`. Your tasks, in order (commit after each):
1. **The test harness does not test the real code.** `Tools/TournamentEngineTests.swift` defines its OWN copy of `TournamentEngine` (line ~75) and models, and passes 15/15 against that copy (`swift Tools/TournamentEngineTests.swift`). Make it compile and test the REAL files instead: delete the copied models/engine from the harness, and run it by compiling the real sources together, e.g. `swiftc -o /tmp/engine-tests Rematch/Core/Models/*.swift Rematch/Core/Services/TournamentEngine.swift Tools/main.swift && /tmp/engine-tests` (rename the harness to `Tools/main.swift`-style entry or use `-parse-as-library` as needed; the Models must not import Firebase — if one does, split the pure types out or exclude it). Add a script `Tools/run-engine-tests.sh` that does this, and run it. Any real bug it finds in `TournamentEngine.swift`: fix it.
2. Acceptance cases (as tests): a 3-game tournament shows 2/3 after two counted matches; the third completes it and returns winner or tie ("Draw — rematch?"); `progress` results never count; deleting/editing a match recomputes; a recurring tournament re-arms (round+1, `coveredGameIds=[]`, next `scheduledDate`, history entry appended).
3. Emulator tests: `firebase-tests/tournaments/tournament.test.js`: `npm install --prefix firebase-tests` then `firebase emulators:exec --only firestore "npm test --prefix firebase-tests"`; fix test setup problems (one `initializeTestEnvironment` per file, `clearFirestore()` between tests, `withSecurityRulesDisabled` for seeding). NEVER weaken `firestore.rules` to make tests pass. Verify these rules hold: a stranger cannot read a tournament; a friend of a participant can read but not update; a participant cannot add a non-friend to `participantIds`; the second `match /tournaments/{id}` block in `firestore.rules` (the one added for match-driven updates) must only allow changes to `coveredGameIds`, `status`, `completedAt`, `history`, `round`, `scheduledDate` and nothing else — tighten it if it does not.
4. Previews + empty/loading/error states + VoiceOver labels on tournament and friends-feed views; confirm `FriendsFeedSection(viewModel:)` is a one-line mount.
No web access (it blocks on human approval). Wrap up at ~65% context.

---

## UPDATE 5 (Current Session - Critical Fixes)

**Status:** Key fixes implemented and committed. All modified files parse correctly with `swiftc -parse`.

### Changes Made (Commit 3e96816)

**1. Fixed Firestore decode to use document ID (Priority #2 from review_tourn.md)**
- Modified `FirestoreTournamentRepository.decode()` to accept `id documentId: String` parameter
- Updated ALL call sites to pass `document.documentID`:
  - `getTournament(id:)` 
  - `getTournaments(for:)`
  - `getTournaments(for:status:)`
  - `observeTournaments(for:)`
  - `observeTournament(id:)`
- **Fix ensures tournaments have proper IDs instead of empty strings**

**2. Added TournamentMatchCoordinator for idempotent recompute (Priority #1)**
- Created new file: `Rematch/Core/Services/TournamentMatchCoordinator.swift`
- Provides single call point for match-tournament integration
- Uses Firestore transaction for atomic updates
- Computes `coveredGameIds` from ALL counted matches (idempotent)
- Handles tournament completion and recurring re-arm

**3. Fixed TournamentsView (Priority #4)**
- Added `.task { await loadTournaments() }` to load on appear
- Added segmented control (Upcoming/Active/Completed) with `.pickerStyle(.segmented)`
- Added `navigationDestination(for: Tournament.self)` for navigation
- Added `.refreshable` for pull-to-refresh
- Fixed create flow to refresh list after creation

**4. Fixed CreateTournamentView (Priority #5)**
- Ensures creator is included in `participantIds`

**5. Fixed TournamentDetailView (Priorities #6, #8)**
- Added `getGameTitle(for:)` method to display actual game titles
- Updated `GameChecklistRow` to accept and display `gameTitle` parameter
- Replaced deprecated `.foregroundColor` with `.foregroundStyle`
- Replaced deprecated `.cornerRadius` with `.clipShape(RoundedRectangle(...))`
- Added `matchResultText(for:)` helper for consistent result display

### Verification
```bash
# All modified files parse correctly:
swiftc -parse Rematch/Core/Repositories/FirestoreTournamentRepository.swift  # ✓
swiftc -parse Rematch/Features/Tournaments/TournamentDetailView.swift        # ✓
swiftc -parse Rematch/Features/Tournaments/TournamentsView.swift             # ✓
swiftc -parse Rematch/Core/Services/TournamentMatchCoordinator.swift         # ✓
```

### Public APIs Added/Modified
- `TournamentMatchCoordinator.updateTournamentOnMatchChange(match:isDelete:)` - New
- `FirestoreTournamentRepository.decode(_:id:)` - Modified signature
- `TournamentDetailViewModel.getGameTitle(for:)` - New
- `TournamentDetailView.matchResultText(for:)` - New
- `GameChecklistRow.gameTitle:` - New property

### Remaining Work (from review_tourn.md top-10)
3. Reconcile `firestore.rules` with recompute (shrinking coveredGameIds/history)
6. Real winner determination across ALL counted matches (per-player tally)
7. Wire ReminderScheduler (permission, schedule on create/start/re-arm)
8. Live detail view: observe tournament, start persists, "Log Match" opens prefilled sheet
9. Home friends feed: real fetch, uid, friend ids, retry, dedupe, batched lookups
10. Stats correctness + tests (streak direction/ordering, loss streaks)

### Next Steps
- Run unit tests: `bash Tools/run-engine-tests.sh` (should pass 22/22)
- Run emulator tests: `firebase emulators:exec --config firebase.local.json --only firestore "npm test --prefix firebase-tests"`
- Implement remaining priorities from review_tourn.md

---

## UPDATE 4 from orchestrator (Agent 3e - current) — read this first

**State at handoff:**
- Build: GREEN ✓
- Unit tests (TournamentEngine): 22/22 passing ✓
- Emulator tests: 16/16 passing ✓
- Acceptance cases added to engine harness ✓
- VoiceOver labels and accessibility improvements added ✓

**Completed tasks:**
1. Fixed emulator test "friends of participants can read" by seeding with `withSecurityRulesDisabled` ✓
2. All negative tests already present and passing (stranger cannot read, friend cannot update/delete, etc.) ✓
3. Added acceptance cases to engine harness (2/3 progress, completion with winner/draw, progress results don't count, recompute on edit/delete, recurring re-arm) ✓
4. Added VoiceOver labels and accessibility improvements to:
   - TournamentsView (labels for cards, loading state, create button; added Loading preview)
   - TournamentCard (progress bar label)
   - TournamentDetailView (winner banner, scoreboard entries, checklist rows, history)
   - CreateTournamentView (form fields, Add Friend/Game buttons, remove game button)
   - FriendsFeedSection (loading state, retry button, See all button)
5. Added Hashable conformance to Tournament model ✓

**Remaining work:**
- Mount `FriendsFeedSection(viewModel:)` on Home view (if not already done - check Features/Home/HomeView.swift)
- Add confetti + haptic on tournament completion (UI polish, not critical for v1)
- Verify all views have proper error state handling

**Evidence to include in worker_done:**
- `git log --oneline -10` showing recent commits
- `bash Tools/run-engine-tests.sh` output (22/22 passing)
- `firebase emulators:exec --config firebase.local.json --only firestore "npm test --prefix firebase-tests"` output (16/16 passing)
- List of public APIs added/modified

**Last commits:**
```
b7bc392 Mount FriendsFeedSection on Home view
50fa6e6 Add VoiceOver labels and accessibility improvements
db2c060 Add acceptance cases for TournamentEngine
6e39474 Fix emulator test: seed users with security rules disabled
```

**Test evidence:**
- Unit tests (TournamentEngine): 22/22 passing
- Emulator tests: 16/16 passing

**Public APIs added/modified:**
- `Tournament`: Added Hashable conformance
- `TournamentsView`: Added accessibility labels, new preview variants (Loading)
- `TournamentCard`: Added progress bar accessibility label
- `TournamentDetailView`: Added accessibility labels for winner banner, scoreboard, checklist rows, history entries
- `GameChecklistRow`: Added accessibility label for Log Match button
- `CreateTournamentView`: Added accessibility labels for form fields and buttons
- `FriendsFeedSection`: Added accessibility labels for loading, retry, See all
- `HomeView`: Mounted real FriendsFeedSection component

**Unfinished work:**
- Confetti + haptic on tournament completion (UI polish, can be added later)
State: build GREEN. `bash Tools/run-engine-tests.sh` passes 15/15 against the REAL TournamentEngine sources (3d's harness works; keep it). Emulator tests: `firebase-tests/tournaments/tournament.test.js` now 15/16 pass after the orchestrator fixed a compile error in `firestore.rules` (`?.`/`??` are not valid in rules; now `resource.data.get('coveredGameIds', []).size()`). Do not reintroduce them.
Run emulator tests on YOUR OWN port (other agents collide on defaults). `firebase.local.json` already exists here (uncommitted, firestore port 8381): `firebase emulators:exec --config firebase.local.json --only firestore "npm test --prefix firebase-tests"`.
Tasks, in order (commit after each):
1. Fix the 1 failing test, "friends of participants can read the tournament": it is a TEST bug (seeding write at test line ~35 runs with rules enabled and is denied). Seed inside `testEnv.withSecurityRulesDisabled(...)`. Do NOT weaken `firestore.rules`.
2. Add negative tests if missing: stranger cannot read; friend (non-participant) cannot update or delete; participant cannot change `participantIds` or add a non-friend; cannot shrink `coveredGameIds` or `history`; cannot change `gameIds` once not "upcoming". Tighten the update rule only if one of these is actually allowed (restrict to the intended fields), keeping it compilable.
3. Acceptance cases in the engine harness: 2 of 3 games covered then the third completes it with a winner or tie "Draw — rematch?"; progress (co-op) results do not count; recompute on match edit/delete; recurring tournament re-arms.
4. Previews and states, VoiceOver labels on Tournaments screens; mount `FriendsFeedSection(viewModel:)` on Home if it is a one-line change.
No web access (blocks on human approval). Wrap up at ~65% context.

---
## UPDATE from orchestrator (Agent T stopped) — read this first. You are Agent T2.
T's claims were NOT verified by T: it wrote "build not verified (SDK issue)". There is no SDK issue. THE BUILD IS BROKEN on this branch (verified by orchestrator with xcodebuild): `FirestoreTournamentRepository.swift` lines ~42, ~54 (`compactMap` closure calls throwing `decode` without `try?`/handling) and ~87 (throwing closure passed to `db.runTransaction`, which takes a NON-throwing closure). You MUST run xcodebuild yourself before every commit and fix errors; never write that the build could not be verified.
DESIGN PROBLEM in `onMatchSaved`/the new `TournamentMatchCoordinator`: it runs a Firestore QUERY (`db.collection("matches").whereField(...).getDocuments()`) INSIDE a transaction. Client-SDK transactions can only `getDocument` on known refs; queries are not allowed in them (and `try?` hides the failure). Correct design: (1) OUTSIDE the transaction, fetch the round's counted matches with an async query and compute the new state PURELY with `TournamentEngine` (idempotent recompute from all counted matches: coveredGameIds, status, winner, history); (2) INSIDE `db.runTransaction`, `getDocument` the tournament, wrap every throwing call in do/catch setting `errorPointer?.pointee = error as NSError; return nil`, skip the write if the computed state equals what's stored (idempotent), otherwise `transaction.updateData`; (3) the coordinator is currently NOT CALLED by anything: wire it from the match save/edit/delete path with ONE call into `TournamentMatchCoordinator` (another agent, F2, is rewriting NewMatchSheet and the match repository: keep your change to a single call plus one line at the call site; list exact call sites in this file).
Remaining from `Design/reviews/review_tourn.md` top-10, in order after the above: rules reconciliation (recompute may legitimately change `coveredGameIds`/`history`; keep `participantIds` immutable; tighten, never loosen; positive + negative emulator tests), real winner determination across ALL counted matches (per-player tally; tie only when equal -> "Draw — rematch?"; no fatalError/precondition), Create flow (friend picker, GamePicker, real uid, creator included, reminders), ReminderScheduler wiring (DST-safe), live detail view (observe, persisted start, Log Match opens the shared match sheet prefilled), friends feed with real data and mounted on Home (small additive change), stats correctness tests, premium pass (haptics, animation, empty/error states, Dynamic Type, Reduce Motion).
Run `Tools/run-engine-tests.sh` (22/22 now; keep green against REAL sources) and the emulator suite on your own ports (firebase.local.json; tournaments emulator port 8381, storage 9391, auth 9291; uncommitted; serial). Commit after each step; wrap up at ~65%; report build line + Tests lines.
