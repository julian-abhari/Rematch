# Review v2: Games catalog + media (branch julian-abhari/integration)

Scope: Features/Games, GameCard/GamePicker, MediaPicker/MediaThumb/MediaViewer, StorageService, InMemoryStorageService, MediaUploadCoordinator, ImagePipeline, FirestoreGameRepository, storage.rules, firestore.rules (games), media parts of NewMatchSheet.
Method: `xcodebuild` build SUCCEEDED (own derived data). Code trace of all flows. **Simulator screenshots: NOT captured.** Five reviewer simulators were booted in parallel; `simctl bootstatus`/`install` hung on my device (review-games). So visual/premium findings are from code only and are marked "(code)". Not verified at runtime: zoom, video playback, haptics, VoiceOver, Reduce Motion.

## Blockers

1. **Firestore `getOrCreateGame` returns a Game with `id == ""` when it creates a new game.** `Core/Repositories/FirestoreGameRepository.swift` (create branch, `Game(title:kind:mode:coverPhotoPath:createdBy:createdAt:)`): `id` is never set to `gameId`. `AddGameView.submit` then calls `addToLibrary(uid:, gameId: "")` → `collection.document("")` throws an ObjC exception (crash), and the cover would go to `games//cover.jpg`. The existing-game branch is fine (reads `data["id"]`). Same path is hit by `NewMatchSheet.addNewGame()`. In-memory repo sets the id, so nothing caught it.
   Fix: `var game = Game(id: gameId, title: title, …)` (pass `id: gameId`). Add an in-app test against the emulator for first-time create.
2. **In-memory and Firestore dedupe disagree, so dedupe is broken on the real backend.** Firestore doc ids are `slug-kind` (`catan-board`), in-memory ids are bare `slug`. `AddGameView.exactMatch` compares `Game.slugId(from:)` to `existing.id`, which never matches on Firestore, so the "already in the catalog" hint never shows. Worse, the same title with a different kind silently makes a second game (`catan-video` next to `catan-board`); `NewMatchSheet.addNewGame` hardcodes `kind: .video`, so board games added from the match sheet get the wrong kind and duplicate the real one.
   Fix: pick one id scheme (recommend bare slug; kind is an attribute) in both repos and compare titles/slug in `exactMatch` via `existing.contains { Game.slugId(from: $0.title) == slug }`. Let `addNewGame` take a kind (or reuse `AddGameView`). Reject empty slugs (`"!!!"` → `""` in-memory = doc id "").
3. **`addToLibrary` wipes house rules and favorites.** `FirestoreGameRepository.addToLibrary` uses `setData` (no merge). Re-adding a game already in the library (dedupe path in AddGameView, GamesView catalog Add) overwrites `houseRules`. `updateHouseRules` does the reverse: `setData(merge:)` resets `favorite:false, hidden:false, addedAt` on every edit.
   Fix: `setData(["addedAt": FieldValue.serverTimestamp()], merge: true)` only if doc missing (transaction/`getDocument` first); in `updateHouseRules` write only `houseRules` (+ `addedAt` if missing).
4. **Game cover upload can fail permanently (rules + client mismatch).** `storage.rules` `games/{id}/cover.jpg`: create-only, update/delete false. If upload succeeds but `setCoverPath` fails (or the user retries after a partial failure), the cover can never be written again and the doc stays `coverPhotoPath == nil`. AddGameView also swallows it (see Should fix 1).
   Fix: allow `update` for the creator with the same size/type checks (`allow create, update: if …createdBy == uid…`), or have the client write `coverPhotoPath` deterministically.
5. **Firestore `games` create/update rules accept junk.** `firestore.rules:114-119`: create only checks `createdBy == auth.uid`. Any user can create docs with an id that does not match the title slug (squat a slug with a wrong title/kind that every user then gets), unbounded titles, arbitrary extra fields, any `coverPhotoPath` string. Update allows the creator to set `coverPhotoPath` to any path.
   Fix:
   ```
   allow create: if signedIn() && request.resource.data.createdBy == request.auth.uid
     && request.resource.data.keys().hasOnly(['id','title','titleLower','kind','mode','createdBy','createdAt','coverPhotoPath'])
     && request.resource.data.id == gameId
     && request.resource.data.title is string && request.resource.data.title.size() between 1..80
     && request.resource.data.titleLower == request.resource.data.title.lower()
     && request.resource.data.kind in ['video','board'] && request.resource.data.mode in ['versus','coop']
     && request.resource.data.createdAt == request.time;
   allow update: … && request.resource.data.coverPhotoPath == 'games/' + gameId + '/cover.jpg';
   ```
   Slug-vs-title cannot be checked in rules; at least bound size and shape. Add rules tests for each rejection (current tests only cover the happy path).
6. **Leaving the New Match sheet mid-upload loses media and orphans files.** `NewMatchSheet` has no `.interactiveDismissDisabled(isSaving || uploads.isUploading)` and no Cancel/skip for a running upload (the top Done is disabled while `isSaving`, but swipe-down is allowed). Swipe down → coordinator is deallocated (`[weak self]`), uploads may finish, but `attachUploadedMedia` never runs: match has no media, files orphaned. Also uploads only run in foreground (no background session): backgrounding the app during a 40 MB video kills it.
   Fix: disable interactive dismiss while saving/uploading; show a Cancel-upload button (coordinator already has `cancelAll()`; `MediaTile` has no cancel affordance); on cancel call `attachUploadedMedia` for what finished.
7. **Deleting a match orphans its media forever.** `deleteMedia` has no callers; and after the match doc is gone, `storage.rules` can no longer authorize delete/read of `matches/{id}/*` (isParticipant requires the doc). Files (up to 6 × 60 MB) stay billed and unreachable.
   Fix: in the delete-match flow, delete `media[].path` + `thumbPath` before `deleteMatch(id:)` (best-effort), or a Cloud Function on match delete.

## Should fix

1. `AddGameView.swift` submit: cover failure is shown by setting `errorMessage` then `dismiss()` 0.1 s later; the alert is on the dismissed view, so the user never sees it (G5 noted it, still there). Fix: pass a warning back through `onSave` (e.g. `onSave(game, coverFailed)`) and show a toast/alert in `GamesView`, or keep the sheet open with a Retry.
2. `NewMatchSheet.addNewGame` / `GamesView.add`: Menu of My Games has no search or catalog. `GamePicker.swift` (the typeahead picker) is dead code: no call sites, and its `searchGames` instantiates a throwaway `InMemoryGameRepository()` (seeded demo data), so it would never see the real catalog. Either delete it (and the invalid `boardgame.pieces` symbol, `.cornerRadius`) or rewrite it to use `environment.gameRepository` and use it in the match sheet and tournament creation.
3. `GameDetailView.swift` logMatchBar "Add to My Games": `try?` swallows the error and then flips `inLibrary = true` regardless. Fix: `do/catch`, show error, leave state.
4. `GameDetailView`: while `phase == .loading` the stats card says "No matches yet. Log one to start your record." and the media strip says "No photos or videos yet" (code: both render from empty initial state). Misleading flash. Fix: render a redacted placeholder while loading.
5. `GamesView.load`: a failed pull-to-refresh/reload with games already shown is silent (`if myGames.isEmpty`). Fix: show a banner/alert on refresh failure. Also `getMyGames` + a second `getMatches` = duplicate match fetch, and `getLibraryGames`/`getMyGames` fetch each game sequentially (N+1; use `whereField(documentId(), in:)` chunks of 30 or TaskGroup). Detail screen also fetches opponent users serially and reloads 3× after logging a match (onReceive + sheet onDismiss + task).
6. `MediaViewer.swift`: single-tap toggles chrome on every page and double-tap zooms, so a double-tap also toggles the chrome (flicker). Fix: `.onTapGesture(count: 1)` with `.exclusively(before:)` after a double-tap, or move the single tap into the UIScrollView coordinator (`require(toFail:)` the double-tap). Tap on a video page also fights the system controls. There is no swipe-down-to-dismiss and no matched/zoom transition from the thumbnail (plain `fullScreenCover`).
7. `MediaViewer` videos: `ImagePipeline.file(path:)` downloads the whole file to tmp before playback (`downloadFile`), so a 40 MB video shows a spinner until fully downloaded; temp files are never deleted (`tempFile` is stored and never removed); not cached, re-downloaded every open. Fix: stream with `ref.downloadURL()` for AVPlayer (rules apply via token URL: ok for participants), or cache under Caches with an LRU; delete in `.onDisappear`. Set `AVAudioSession.sharedInstance().setCategory(.playback)` so video sound plays with the silent switch on.
8. `StorageService.exportVideo`: 720p preset on a 60 s cap can approach `storage.rules` `validMedia` limit (60 MB) on busy footage; a rejected upload shows a generic "Upload failed" and Retry will fail identically. Fix: `session.fileLengthLimit = 55 * 1024 * 1024` or `AVAssetExportPreset960x540`. Also: videos longer than 60 s are silently truncated, say so in the picker footer. No "Preparing video…" stage: progress stays ~0–5% during export (10–30 s for long clips).
9. `MediaUploadCoordinator.retry`: if the user taps Retry while the cancelled task has not yet finished, `launch` hits `guard tasks[id] == nil`, state stays `.queued` and nothing starts until the old task lands as `.cancelled` again. Fix: `await` the old task or key tasks by (id, attempt) and ignore stale `finished`.
10. `MatchMediaDraft.load`: `loadTransferable(type: Data.self)` for photos loads the whole original (ProRAW/panorama 50–100 MB) into memory, and `data.write` + `ImageDownsampler.image` run on the MainActor (class is `@MainActor`). Fix: a `FileRepresentation` (like `PickedMovie`) for images, and do the downsample in `Task.detached`. Same in `MediaPicker.loadTransferable(Data)` (legacy, see Polish 9).
11. `ImagePipeline`: disk cache never evicted (grows unbounded in Caches; add a size/age sweep at launch); every photo thumb downloads the full 2048 px JPEG (no photo thumbnails are uploaded; only video thumbs), so a 6-photo match = 6 full downloads for 120 pt tiles. Fix: upload a 400 px `_thumb.jpg` for photos too and use `thumbPath` in `MediaThumb`. Cache key includes `maxPixel`, so the same photo is cached twice (thumb + viewer).
12. Storage rules cost/robustness: every media read evaluates `firestore.get(match)` + `firestore.get(user)`; each thumbnail = several billed Firestore reads. `isFriendOfParticipant` fails closed if the user doc has no `friendIds` field; confirm onboarding writes it. Consider a `visibleTo`-style array on the match doc.
13. Catalog row (`GamesView.catalogRow`) uses `onTapGesture`, so VoiceOver can only reach the "+" button, not open the game. Make the title area a Button.
14. Game history rows in `GameDetailView` are not tappable (no link to `MatchDetailView`, so no way to see a match's media/edit from the game).
15. `FirestoreGameRepository.observeLibraryGames` spawns an unstructured `Task` per snapshot, so snapshots can yield out of order; `try? getGame` drops games silently on error. `getHouseRules`/`updateHouseRules(nil)` uses `updateData` on a possibly missing doc → NOT_FOUND error shown as "Couldn't save".
16. `uploadGameCover` re-encodes an already-downsampled, JPEG-compressed image (UIImage → 0.9 JPEG → downsample → 0.8 JPEG). Pass the original `Data` (`coverData`, currently stored and unused) instead.

## Polish (highest impact first)

1. Upload UX: show per-tile cancel (x), overall "Uploading 2 of 4 · 38%" with `contentTransition(.numericText())`, a "Preparing video…" state, and `.sensoryFeedback(.success)` when all attach (currently only error haptics in the sheet).
2. MediaViewer: swipe-down to dismiss with background fade, `matchedTransitionSource` / `.navigationTransition(.zoom)` from the thumb (already used for game cards), page-index dots instead of "1 of N" capsule, share sheet filename/preview for videos (`SharePreview("Video", image: thumb)`).
3. GameDetail hero: the title and back button sit over arbitrary cover art; the back button has no scrim. Add a top gradient (`LinearGradient(.black.opacity(0.35) → .clear)`) and `.toolbarColorScheme(.dark, for: .navigationBar)`. Parallax/stretchy header via `GeometryReader` + `scrollTransition` is cheap and very "Apple".
4. Loading → content cross-fade for stats (`.redacted(reason: .placeholder)` tiles), `contentTransition(.numericText())` is already on tiles: also add `.sensoryFeedback(.impact)` on stats change after logging a match, `symbolEffect(.bounce)` on the streak flame when streak increases.
5. Empty states: Games empty state is good; add a "Popular games" suggested catalog (top N via query) so a new user sees content; GamePicker empty state should list My Games/recents instead of a blank "Search" prompt.
6. Reduce Motion: only `PressableCardStyle`, grid transitions respect it; `.snappy` in `MediaTile`, `GameCoverView` (`.animation(.easeOut)`), `HouseRulesSection`, `AddGameView` do not. Wrap in a helper `withAnimation(reduceMotion ? nil : .snappy)`.
7. Keyboard: `AddGameView` has `.submitLabel(.done)` but no `.onSubmit` → return does nothing. Add `.onSubmit(submit)` (when valid). House rules editor: add `.scrollDismissesKeyboard(.interactively)` on the detail ScrollView and a "Done" keyboard toolbar.
8. Consistency: `MediaTile` uses `Spacing/Radius` tokens, `MediaThumb`/Games use `GamesTheme`; `MediaPicker.swift` (legacy) uses raw `Color.secondary.opacity(0.1)`, `.cornerRadius(8)`, 12 pt paddings and no remove button/progress. Check if it is still used (`MatchMediaDraft` replaced it) and delete `MediaPicker`, `MediaUploadHelper`, `isVideo(data:)`.
9. Accessibility: `MediaThumb` label is just "Photo"/"Video" for all items (add "Photo 2 of 5 from <match>"); viewer Share label "Share unavailable until loaded" should be `.disabled` + hint; Dynamic Type: thumbnails fixed 120×120 and `MediaTile` 96×96 do not scale (`@ScaledMetric`).
10. Offline: no offline indicator. Thumbs show "Retry" icon only (good), but the viewer error text is raw `localizedDescription` ("Download failed: The operation couldn't be completed. (FIRStorageErrorDomain error -13010)"). Map to friendly copy ("No connection" / "Not available anymore").
11. `GameCoverView` generates the same hue gradient per game; consider showing the title initials/emoji on the placeholder so a grid of cover-less games is distinguishable at a glance.

## Security / data quick check
- Storage `matches/{id}/*`: participant write, friend read, 60 MB, image/video only. Client paths (`matches/{id}/{uuid}.jpg|.mp4|_thumb.jpg`) and content types (`image/jpeg`, `video/mp4`) match. Participants can overwrite/delete each other's media and write unlimited files (no count cap); acceptable for a 2-person match. See Blocker 7 for orphans.
- Storage `games/{id}/cover.jpg`: only creator, only once, 10 MB, image/*; reads any signed-in user. OK, but see Blocker 4.
- Firestore `games`: see Blocker 5 (integrity, not privacy). `users/{uid}/games/*`: owner only, correct.
- `searchGames` lets any signed-in user list the catalog (by design). `titleLower` is client-supplied and unvalidated.
- No force-unwraps in the media path; `Data(contentsOf: .mappedIfSafe)` is fine. No listener leaks found (`observeLibraryGames` removes listener in `onTermination`). Firebase upload progress observers are not removed, harmless after completion.

## Top 10 priority
1. Fix `getOrCreateGame` returning empty `id` (crash on first real add) [Blocker 1].
2. Unify game id scheme + working dedupe + real kind in the match sheet's "Add new game" [Blocker 2].
3. Make `addToLibrary`/`updateHouseRules` merge-safe [Blocker 3].
4. Block swipe-dismiss during upload; add cancel; always attach finished uploads [Blocker 6].
5. Delete media when a match is deleted [Blocker 7].
6. Tighten `games` Firestore create/update rules + tests [Blocker 5]; allow cover re-upload by creator [Blocker 4].
7. Cover-failure warning actually visible; `inLibrary` flip only on success [Should fix 1, 3].
8. MediaViewer: single/double tap conflict, swipe-down dismiss, stream/cached video, delete temp files [Should fix 6, 7].
9. Video export size limit/"Preparing" state; Retry-after-cancel race [Should fix 8, 9].
10. Photo thumbnails + disk cache eviction; main-thread photo loading in `MatchMediaDraft` [Should fix 10, 11].

## Verdict
**NOT READY** on a real Firebase backend (blockers 1–3 break or corrupt the core "add a game" path, which is hidden by the in-memory repos). With 1–7 fixed, SHIP AFTER FIXES. In-memory demo mode itself is solid. Caveat: no runtime screenshots were captured (simulator contention), so visual polish items are code-derived.
