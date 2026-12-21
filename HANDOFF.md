# Handoff: Agent 2 (M3 Games + M4 Media) — for a fresh agent

Written by the orchestrator. The previous agent ran out of context. Its work is committed as WIP snapshots on this branch. Original task: `Design/` docs (read `Design/CLAUDE.md` first; other docs only as needed) plus the scope below.

## State at handoff
**`xcodebuild` currently FAILS** with two known errors (more may surface after these):
1. `Rematch/Core/Repositories/FirestoreGameRepository.swift:11` — *invalid redeclaration of `FirestoreGameRepository`*: an inline TODO stub class of the same name still lives in `Rematch/Core/Services/AppEnvironment.swift` (~line 92, left over from M0). Delete the stub(s) from AppEnvironment.swift that you replace with real files (check any other `Firestore*Repository` / storage stubs there) and register the real ones in `AppEnvironment`.
2. `FirestoreGameRepository.swift:20` — *invalid conversion from throwing function to non-throwing*: `Firestore.runTransaction` closures are NON-throwing (`(Transaction, NSErrorPointer) -> Any?`). Wrap every throwing call inside (`transaction.getDocument`, `Firestore.Encoder().encode`, `setData`) in `do/catch`, set `errorPointer?.pointee = error as NSError` and `return nil`. Alternatively use the async `runTransaction` overload if available in the installed SDK.

## Files written so far (all unverified until the build is green)
- Components: `GameCard`, `GamePicker`, `MediaPicker`, `MediaThumb`, `MediaViewer` (in `Rematch/Core/Components/`)
- Services: `StorageService.swift` (protocol + Firebase Storage impl), `InMemoryStorageService.swift`
- Repository: `FirestoreGameRepository.swift`
- Features/Games: `GamesView` (modified), `AddGameView`, `GameDetailView`
- Rules/tests: `storage.rules`, `firestore.rules` (games section), `firebase-tests/games/{firestore,storage}.test.js`, `firebase-tests/package.json`

## Required public API (other agents code against these — verify they match)
- `GamePicker(selection: Binding<Game?>, mode: GameMode? = nil, restrictTo: [String]? = nil)` — typeahead shows existing matches first; "Add new" only after suggestions.
- `MediaPicker(items: Binding<[PendingMedia]>)` plus a function to upload pending media once a matchId exists (photo ~2048px JPEG 0.8 + thumb; video capped 60 s, 720p export via AVAssetExportSession; progress reporting).
- Paths: `games/{gameId}/cover.jpg`, `matches/{matchId}/{mediaId}.{jpg|mp4}` and `_thumb.jpg`.

## Remaining work (priority order)
1. Fix the two build errors above, repeat until `xcodebuild -project Rematch.xcodeproj -scheme Rematch -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build` is green. Commit.
2. Verify `FirestoreGameRepository`: get-or-create by `slug(title)` in a transaction, kind-suffix collision rule (`catan-board`/`catan-video`), `titleLower` prefix typeahead, `users/{uid}/games/{gameId}` library docs, My Games = library ∪ games from my matches (read matches only via the `MatchRepository` protocol), house rules create the library doc on first edit. Models use a plain `String id`: map the doc id in on read, never write it into the body.
3. Game Detail: versus record vs friends + match list, co-op section as a clearly marked placeholder (Agent 3 supplies `CoopStats`/`HeadToHeadStats`), "Log match" button.
4. Run the emulator tests: `firebase emulators:exec --only firestore,storage "npm test --prefix firebase-tests"` (run `npm install --prefix firebase-tests` first if needed; `node_modules` is gitignored). Fix failures. Keep rules edits inside `// ==== games ====` sections.
5. Every new view: `#Preview` with in-memory data, empty/loading/error states, VoiceOver labels.

## Constraints
- iOS 17+, SwiftUI, `@Observable`; no third-party UI libs; views never touch Firebase directly.
- Stay in your lane: Games, media, `GameRepository`, `StorageService`. Don't edit Home, Matches, Friends, Profile, Onboarding or Tournaments. Touch shared files minimally (`AppEnvironment`, rules, indexes).
- Copy `GoogleService-Info.plist` from `/Users/julian/Documents/Computer Science/Programming/Swift/Rematch/Rematch/GoogleService-Info.plist` into `Rematch/` if missing; never commit or print it.
- No push, no PRs, don't touch other worktrees. Commit often. No `Co-Authored-By` line or Claude/AI attribution in commit messages. Don't touch signing, bundle ID or deployment target.
- Context is the constraint: commit after each step, keep reads targeted, don't re-read big files.
- Finish with `worker_done`: build tail, emulator test output, `git log --oneline`, public API summary, anything unfinished.
