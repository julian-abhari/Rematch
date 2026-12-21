# Handoff: Agent 2 (M3 Games + M4 Media) — for a fresh agent

Written by the orchestrator. The previous agent ran out of context. Its work is committed as WIP snapshots on this branch. Original task: `Design/` docs (read `Design/CLAUDE.md` first; other docs only as needed) plus the scope below.

## State at handoff
**BUILD IS GREEN** ✅ - `xcodebuild` succeeds after fixing duplicate declarations and API issues.

### Completed work (this agent session)
1. ✅ Fixed build errors:
   - Removed duplicate `FirestoreGameRepository` stub from AppEnvironment.swift
   - Fixed `runTransaction` non-throwing closure in FirestoreGameRepository.swift  
   - Removed duplicate `displayName` from MatchResult.Kind (already in GameDetailView)
   - Fixed duplicate `displayName` extensions on GameMode/GameKind in GameCard
   - Added missing FirebaseStorage imports to GameCard and MediaViewer
   - Fixed AVAssetImageGenerator API in StorageService and MediaPicker
   - Added Hashable conformance to Game for navigationDestination
   - Fixed AuthState.currentUser → currentUid throughout

2. ✅ Added kind-suffix collision rule to `getOrCreateGame`:
   - Games with same title but different kind get suffixes like `-board` or `-video`
   - Example: Catan board game → `catan-board`, Catan video → `catan-video`

3. ✅ Added "Log Match" button to GameDetailView toolbar

### Files written so far
- Components: `GameCard`, `GamePicker`, `MediaPicker`, `MediaThumb`, `MediaViewer` (in `Rematch/Core/Components/`)
- Services: `StorageService.swift` (protocol + Firebase Storage impl), `InMemoryStorageService.swift`
- Repository: `FirestoreGameRepository.swift` (with kind-suffix collision)
- Features/Games: `GamesView`, `AddGameView`, `GameDetailView` (with Log Match button)
- Rules/tests: `storage.rules`, `firestore.rules` (games section), `firebase-tests/games/{firestore,storage}.test.js`, `firebase-tests/package.json`

### Verified public API (other agents code against these)
- ✅ `GamePicker(selection: Binding<Game?>, mode: GameMode? = nil, restrictTo: [String]? = nil)` — typeahead shows existing matches first; "Add new" only after suggestions.
- ✅ `MediaPicker(items: Binding<[PendingMedia]>)` plus upload functions (photo ~2048px JPEG 0.8 + thumb; video capped 60s, 720p export via AVAssetExportSession; progress reporting).
- ✅ Paths: `games/{gameId}/cover.jpg`, `matches/{matchId}/{mediaId}.{jpg|mp4}` and `_thumb.jpg`.

## Remaining work (priority order)
1. ✅ **Build fixed** - xcodebuild succeeds
2. ⚠️ **FirestoreGameRepository verification**: 
   - ✅ get-or-create by `slug(title)` in a transaction
   - ✅ kind-suffix collision rule (`catan-board`/`catan-video`) 
   - ✅ `titleLower` prefix typeahead
   - ✅ `users/{uid}/games/{gameId}` library docs (auto-create on first edit)
   - ⚠️ My Games = library ∪ games from my matches (read matches only via `MatchRepository` protocol) - NOT YET IMPLEMENTED
   - Models use plain `String id`: map doc id on read, never write into body ✅
3. ⚠️ **Game Detail**: 
   - ✅ versus record vs friends + match list
   - ✅ co-op section as placeholder (Agent 3 supplies `CoopStats`/`HeadToHeadStats`)
   - ✅ "Log match" button added (navigation not implemented)
4. ⚠️ **Emulator tests**: 
   - Tests exist but have Firebase initialization issues (2/24 passed)
   - Need to fix test setup conflicts in `firebase-tests/games/firestore.test.js` and `storage.test.js`
   - Keep rules edits inside `// ==== games ====` sections ✅
5. ⚠️ **Views**: Verify all have `#Preview` with in-memory data, empty/loading/error states, VoiceOver labels

## Constraints
- iOS 17+, SwiftUI, `@Observable`; no third-party UI libs; views never touch Firebase directly.
- Stay in your lane: Games, media, `GameRepository`, `StorageService`. Don't edit Home, Matches, Friends, Profile, Onboarding or Tournaments. Touch shared files minimally (`AppEnvironment`, rules, indexes).
- Copy `GoogleService-Info.plist` from `/Users/julian/Documents/Computer Science/Programming/Swift/Rematch/Rematch/GoogleService-Info.plist` into `Rematch/` if missing; never commit or print it.
- No push, no PRs, don't touch other worktrees. Commit often. No `Co-Authored-By` line or Claude/AI attribution in commit messages. Don't touch signing, bundle ID or deployment target.
- Context is the constraint: commit after each step, keep reads targeted, don't re-read big files.
- Finish with `worker_done`: build tail, emulator test output, `git log --oneline`, public API summary, anything unfinished.

---
## UPDATE 2 from orchestrator (Agent 2c stopped at ~69% context) — read this first
Build is GREEN at the latest commit. Agent 2c was working on the emulator tests (`firebase-tests/games/*.test.js` and `storage.rules` were rewritten) — run them first to see where they stand: `npm install --prefix firebase-tests` then `firebase emulators:exec --only firestore,storage "npm test --prefix firebase-tests"`; fix remaining failures (test setup: one `initializeTestEnvironment` per file with a unique projectId, clear data between tests; fix rules only if a test reveals a real bug).
Then: (1) My Games union (library docs ∪ games from my matches via `MatchRepository` protocol) — check whether it exists in `FirestoreGameRepository`/`GamesView`; implement if not; (2) previews + empty/loading/error + VoiceOver sweep over the new views; (3) verify `GamePicker`/`MediaPicker` public APIs match this file. Wrap up at ~65% context (commit, update this file, worker_done).

---
## UPDATE 3 from orchestrator (Agent 2d stopped while blocked on a permission prompt)
Agent 2d added the "My Games union" feature and then got stuck trying to WebFetch the Firebase docs. Do NOT use WebFetch or any web access: it needs a human approval and will block you. For the emulator tests, the `@firebase/rules-unit-testing` API you need is: `const testEnv = await initializeTestEnvironment({ projectId, firestore: {rules, host, port}, storage: {rules, host, port} })`, `await testEnv.clearFirestore()` / `await testEnv.clearStorage()` between tests, `testEnv.authenticatedContext(uid).firestore()` / `.storage()`, `testEnv.unauthenticatedContext()`, and `testEnv.withSecurityRulesDisabled(async ctx => ...)` for seeding. Read the installed package's README/types under `firebase-tests/node_modules/@firebase/rules-unit-testing` if you need more. Check the current test state first (run them), then fix failures. Then the previews/accessibility sweep and API check listed above. Wrap up at ~65% context.
