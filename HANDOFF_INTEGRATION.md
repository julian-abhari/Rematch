# Integration handoff (orchestrator) — Agent I1 (Sonnet builder)

State at 425dc5e on branch julian-abhari/integration: matches (F), games (G) and tournaments (T) merged. VERIFIED by orchestrator: xcodebuild BUILD SUCCEEDED; Tools/run-engine-tests.sh passes; emulator suites 83 pass / 3 skipped (ports in firebase.local.json: 8481/9491/9591, serial). Rules: only T2's narrow tournaments shrink exception (tested).

## Known gaps from the merge (do in order; commit each; build before every commit; screenshot + LOOK)
1. **NewMatchSheet media**: for conflicts I kept Agent F4's rewritten `Features/Matches/NewMatchSheet.swift`, which has NO photo/video attach. The games branch (`git show julian-abhari/g-games:Rematch/Features/Matches/NewMatchSheet.swift`) had: PhotosPicker -> `PendingMediaItem`s, `MediaUploadCoordinator` (uploads only AFTER the match doc exists, progress, retry), attaching `getSuccessfulUploads()` to the match afterwards. Port that into F4's sheet in its visual style (a "Media" section with thumbnails, remove, progress). The repository must return the created match id so media paths use it (check `MatchRepository.createMatch`).
2. **Mount friends feed on Home**: Agent T5 documented the exact insertion in `HANDOFF_TOURNAMENTS.md` ("T5 report 2"). Mount `FriendsFeedSection` in `Features/Home/HomeView.swift`, replacing/merging with F4's existing "Friends" feed rows so there is ONE friends feed, not two.
3. **Design system adoption**: Games uses `GamesTheme` (Features/Games/GamesTheme.swift); Matches/Home use `Core/Design/Theme.swift`; Tournaments use local constants. Make the values consistent (spacing 8/12/16/24, radius continuous 16-20, same card style) by pointing GamesTheme/local constants at `Theme` where they overlap. Do not rewrite screens.
4. **DEBUG hooks**: `DebugLaunch` in RematchApp.swift is the single implementation (T5's duplicate was removed; `value(for:)` alias added). `-signedIn` is a no-op (in-memory is signed in by default; `-signedOut` shows onboarding).
5. **Walk the integrated app** with `-useInMemory` and screenshots to /private/tmp/claude-501/s/763745705787/scratchpad/reviews/shots_i1/: onboarding -> Home -> New Match (with media) -> Games -> game detail -> Log match -> Tournaments -> create -> detail -> Log match -> Me. Fix every crash/ugly/inconsistent thing you see. Also dark mode + accessibility-extra-large for each tab.
6. Unit/emulator: run `bash Tools/run-engine-tests.sh` and the emulator suite once at the end (serial; own ports).
Out of scope: rules loosening (never), real Firebase.
Wrap up at ~65% context; list verified vs not verified, with exact result lines.

---
## I1 report
Note: this file had no "UPDATE from orchestrator" section and named no review; I worked from the numbered gap list above plus the orchestrator mail "Merge T5 latest first".

**Done (each committed, xcodebuild run before each commit):**
- Merged `julian-abhari/t-tournaments` (T5, 1642613). One conflict (`AppEnvironment.swift`): kept ours.
- Gap 1: NewMatchSheet "Media" section (PhotosPicker images+videos, max 6, thumbnails, remove, `MatchMediaDraft.swift`). `MatchRepository.createMatch` now returns the new id (`@discardableResult`, Firestore + in-memory). Flow: create match -> `MediaUploadCoordinator.startUploads(forMatchId:)` -> attach `getSuccessfulUploads()` via `updateMatch`. Failures keep the sheet open with per-tile Retry + "Retry failed uploads"; Done skips them. Edit mode appends to existing media.
- Gap 2: `FriendsFeedCard` mounted in HomeView; old `friendsFeedSection`, `friendsFeedMatches`, `HomeFriendMatchRow` removed. Screenshot shows ONE "Friends" feed.
- Gap 3: `GamesTheme` spacing/radius now alias `Spacing`/`Radius`; its card background matches `cardStyle()`; TournamentCard radius 18 -> `Radius.lg`.
- Gap 4: already single `DebugLaunch`; nothing to do.

**Verified by running:** `** BUILD SUCCEEDED **` (last build after the theme commit); `Tools/run-engine-tests.sh` -> 39 total, all passed; emulator `Tests: 3 skipped, 83 passed, 86 total` (4 suites, ports 8481/9491/9591). Screenshots (light, in `/private/tmp/claude-501/s/763745705787/scratchpad/reviews/shots_i1/`): Home, New Match top, Games, Tournaments.

**NOT verified:** the Media section itself was never seen on screen or exercised (no UI scripting available; the PhotosPicker needs taps); upload progress/retry UI is code-only. Dark mode and accessibility-extra-large walks not done. No onboarding -> game detail -> tournament create/detail -> Me walkthrough. The Games screenshot after the `cardBackground` change looked fine, but I did not check game detail. Several simulators were booted at once and the shared one was flaky, so some screenshots were retaken.

---
## I2 report (second integration pass)
**DEBUG hooks added:** `-debugAttachSample` (2 generated images in New Match), `-debugMediaFirst` (Media section on top), `-debugFailUploads N`, `-debugSlowUpload`, `-debugSeedMedia` (uploads 2 sample images via the real storage path onto the newest match; use with `-openMatchDetail`), `-signedInAs <uid>`, `-emptyData` (= Dana, no friends/matches/games), `-runCrossFlowCheck` (writes /private/tmp/i1_crossflow.txt).

**Fixed (each screenshotted in shots_i1/):**
- Match detail had NO media UI: added Media card (thumbs + full-screen viewer). Verified with seeded media.
- New Match media: progress ring per tile, done check, failure + Retry tile, "Retry failed uploads". Verified draft / progress / failure states on screen.
- Designer flags: (1) tournament detail header gap + orphan icon (SwiftUI `Label` inside these rows laid out badly; replaced with Image+Text), also tournament card; (2) list background band fixed; chevron left vertically centered (not moved); (3) "Player"/"Winner: You vs 0-0": demo data bug (tournament/game seeds used `user_tricera_001`, real id is `user_tricera_002`; Quick Matches had no match). Fixed ids + seeded the match. Not an engine bug; (4) Log Match from a tournament shows "Tournament · Round n" card and a locked game row; (5) participant remove icon is xmark like game rows; (6) friend request card aligned, buttons side by side; (7) Matches chips trailing fade; (8) Home loads now run in parallel (not measured on real Firebase); (10) segmented pickers become menus at AX sizes (Games, Tournaments, Friends, New Match).
- Empty-feed bug: a user with no friends saw other people's matches in Home "Friends" (in-memory feed ignored the friend list). The feed now filters to friend matches and is empty with no friends.
- Games and Game detail now reload on `matchesDidChange`.
- Empty states (Dana): Games and Tournaments have dino + CTA; Home rival card now has a "Find friends" CTA.
- Cross-flow (data layer, `-runCrossFlowCheck`): `CROSSFLOW: PASS (10 checks)` — Log match from a tournament moves it 2/3 -> 3/3 completed and into game history + head-to-head + Home rival record; delete restores all of them.

**Not done / not verified:** flag 9 (tab bar overlap): the iOS 26 floating tab bar lets content scroll under it by design; I could not scroll in the simulator to check the last row clears it. Flag 8: no skeletons added, cold-launch blank screens not reproduced in-memory. Not exercised via taps (no UI automation): Save from the sheet with real picker, the in-app flows after delete (UI refresh is by notification; only the data layer is checked), Create Tournament sheet, Matches empty state, Me empty. Dark mode screenshots viewed: Home, New Match, Game detail, Tournament detail, Me (Matches/Games/Tournaments dark captured, not opened). AX-XL viewed: Home, New Match, Games, Game detail, Tournament detail (Matches/Tournaments/Me captured, not opened). Video attach never run.

---
## Dino removal (R1)
**Changed:** `DinoAvatarView` -> `AvatarView` (initials on a deterministic FNV-hash gradient from user id, 8 curated pairs, optional ring / presence dot / photoURL; same `config`/`expression`/`size` inputs plus `name`/`id`). `DinoEmptyState` -> `EmptyStateIllustration` + `EmptyStateArt` (SF Symbol on a soft accent gradient disc); `EmptyStateView` and `TournamentsEmptyState` use it. All 14 avatar call sites pass name + id. Copy sweep: "go extinct"/"total extinction" strings replaced; `EmptyStateIcon.dinoSleepy` -> `emptyFace`; demo names "V. Locity"/"Michael Ceratops" (only in a doc and a comment) -> "Alex Rivera"/"Sam Chen". Demo user ids (`user_raptor_001` etc.) unchanged on purpose.
**Deliberately left:** `AvatarConfig` and its Firestore fields (`species`, `outfit`, `expression`, `colorway`), `DinoTypes.swift` (`DinoSpecies`/`DinoExpression`, referenced by Tools/run-engine-tests.sh), seed/preview values like `.raptor`. Onboarding was merged from O1 (julian-abhari/onboarding); it no longer uses the Dino shim, which was removed.
**Plug-in point for later art:** `AvatarView` is the single place to render hand-drawn avatars / outfits.
