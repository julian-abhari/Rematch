# HANDOFF_FIX_fixg (games + media)

## Fixed (review_games_v2 / review_cross_v2)
- **B1** `getOrCreateGame` returns the real id (was `""`). **B2** one id scheme everywhere: bare slug (`catan`), kind/mode are attributes; same validation (empty slug / >80 chars rejected with `GameRepositoryError`), same ordering/search/empty-query behavior in both repos. `AddGameView.exactMatch` compares slugs. **Task 1 parity harness**: `GameRepositoryParity` in `GamesSelfCheck.swift` runs one scenario on in-memory and (with `-gamesEmulator <fsPort> <authPort>`) on `FirestoreGameRepository` vs the emulator and requires identical transcripts.
- **B3** `addToLibrary` creates only if missing; `updateHouseRules` writes only `houseRules` (clearing a missing entry is a no-op). In-memory library now models the same entry (addedAt/favorite/hidden/houseRules).
- **B4 (client half)** cover uses original bytes (SF16), and `uploadGameCover` adopts an existing object if a retry hits create-only rules. Rules half is fixr's (see below).
- **B6/B7 + cross #15 (APIs)**: `MediaUploadCoordinator.continueInBackground(attach:)`, `cancelAndCleanUp(storage:)`, `discardSourceFiles()`, `waitUntilSettled()`, `PendingUploadItem.isPreparing`; `MediaUploadRegistry`; `MediaCleanup.deleteMatchAndMedia(...)`; UIKit background task while uploading; retry-after-cancel race fixed (attempt tokens, SF9).
- Should-fix: 1 (cover failure surfaced via `onSave(game, coverFailed)` toast), 3, 4 (skeletons in game detail), 5 (one match fetch, batched `getGames(ids:)`, parallel opponent fetch, single reload, refresh-failure banner, search error state), 6, 7 (stream video via `downloadURL`, share downloads on tap + deletes temp, `.playback` audio), 8 (55 MB export limit; "Preparing" derivable), 11 (400 px photo thumbs, `MediaThumb` uses `thumbPath`, cache buckets + 30-day/150 MB sweep), 13, 14 (+cross #9 history rows open `MatchDetailView`), 15 (ordered observer, no silent drops, rules-doc no-op), 16.
- Polish: viewer swipe-down dismiss + dots, friendly storage errors (SF/Polish 10), initials on cover placeholders, Reduce Motion, `@ScaledMetric` thumbs, thumb a11y labels, keyboard Done/onSubmit, hero scrim, adaptive success/error colors (cross #20), dead `GamePicker`/`MediaPicker`/`MediaUploadHelper`/unused theme helpers removed (`PendingMediaItem` kept in its own file).

## Not done
- Should-fix 2 (typeahead picker in match sheet): deleted dead GamePicker instead; fixm should present `AddGameView`. Polish 5 (popular games), matched zoom transition from thumbs, parallax hero, per-stat haptics: skipped.
- Should-fix 10 (`MatchMediaDraft` file-based loading), 12 (storage-rule read cost): not my files.

## Needs from others
**fixm (NewMatchSheet / MatchMediaDraft / MatchDetailView)**
1. `.interactiveDismissDisabled(isSaving)`; on dismiss/Cancel while `uploads.isUploading` call `uploads.continueInBackground { items in /* updateMatch append items to the saved match */ }` (this replaces `attachUploadedMedia` for the dismissed case); if no match was created, `await uploads.cancelAndCleanUp(storage:)`. Call `mediaDraft.discardFiles()` in `.onDisappear` when `savedMatch == nil`.
2. Show per-tile cancel (`uploads.cancelUpload(id)`), "Preparing video…" when `item.isPreparing`, picker footer: videos are trimmed to `StorageLimits.maxVideoSeconds` s / 55 MB.
3. "Add new game…" must present `AddGameView(onSave:)` (now `(Game, coverFailed)`), not hardcode `.video`.
4. `MatchMediaDraft.load`: use a file representation for images and downsample in `Task.detached`.
5. Match delete (MatchDetailView.swift:232): replace `matchRepository.deleteMatch(id:)` with `try await MediaCleanup.deleteMatchAndMedia(match, matchRepository:, storage: environment.storageService)` (media must go BEFORE the doc, storage rules need it).
6. `getMyGames(uid:matchRepository:)` still exists (extension); prefer `getMyGames(uid:matches:)` at NewMatchSheet.swift:447.

**fixr (rules)**
- Storage `games/{id}/cover.jpg`: allow `update` by creator (same size/type checks).
- Firestore `games` create: doc id is now the bare slug; client writes exactly keys `id,title,titleLower,kind,mode,createdBy,createdAt(serverTimestamp)`, `id == gameId`, title 1..80, `titleLower` from Swift `lowercased()`; update only `coverPhotoPath == 'games/'+gameId+'/cover.jpg'`. Re-run `firebase-tests/games/repository-shapes.test.js` (positive shapes) against the new rules, and add the negative tests.

**Whoever owns RematchApp.swift (IMPORTANT)**: `AppDelegate` (calls `FirebaseApp.configure()`) is never installed — no `@UIApplicationDelegateAdaptor` anywhere — so non-`-useInMemory` launches would crash on first Firestore/Auth use. Add `@UIApplicationDelegateAdaptor(AppDelegate.self)`. (The self-check configures Firebase itself.)

## Results
- Build: `** BUILD SUCCEEDED **` (final tree).
- `GAMES_SELF_CHECK: PASS (26 checks)` in-memory; `GAMES_SELF_CHECK: PASS (27 checks, incl. Firestore emulator parity)` with `-gamesEmulator 8981 10181`.
- `Tools/run-engine-tests.sh`: Failed: 0, Total: 39, all passed.
- Emulator suite (ports 8981/10181/10281): `Test Suites: 5 passed, 5 total; Tests: 3 skipped, 85 passed, 88 total`.
- Screenshot: game detail (light) viewed, fine. Not verified: viewer gestures, video streaming, real Storage upload/cancel/background, dark mode, VoiceOver, AX sizes.
