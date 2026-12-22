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
