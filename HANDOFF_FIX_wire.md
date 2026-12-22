# HANDOFF_FIX_wire (cross-builder wiring + final polish)

Branch `julian-abhari/wire` from integration 5d39b7c. Does not touch `firestore.rules`/`storage.rules`, Features/Debug, Tools self-check, AppEnvironment.

## Fixed
**1. Tournament coordinator / match repo**
- Coordinator already had no `isCountedResult`/`gameId` guards, re-arm skip-if-exists, revert = "completed and not all covered" (fixt). Added what was missing in `FirestoreMatchRepository`: `updateMatch` now reads the OLD match (cache first) and calls `updateTournamentOnMatchEdit(old:new:)` (3 s non-fatal cap, like create/delete); `deleteMatch` recomputes with only `tournamentId` (round falls back to current).
- `getFriendsFeed` and `observeFriendsFeed`: friendIds chunked by 30, per-chunk over-fetch (`chunkQueryLimit`), dedupe, drop own matches, THEN limit. Observe uses one listener per chunk and emits once all chunks reported.
- Tests (engine, +3): 65 friends -> chunks 30/30/5, limit after merge; merge/dedupe/limit; lifetime stats. Existing Sim tests already cover delete, edit-away, re-arm skip, revert.
**2. NewMatchSheet / MatchDetail**: "Counts toward" row (`TournamentCountsToggle`, default ON, reloads on game/opponent change, hidden when opened from a tournament or editing); `allowedOpponentIds` (TournamentDetailView passes participants; friends filtered, empty state explains); Done while uploading hands uploads to `continueInBackground` (appends media via `updateMatch`), Save lock released once the match exists, swipe-dismiss disabled while uploading, per-tile cancel/remove, "Preparing video…", video trim footer; match delete now `MediaCleanup.deleteMatchAndMedia` (storage before doc).
**3. Friends**: unfriend (swipe, context menu, VoiceOver action) with confirmation via `unfriend(uid:friendUid:)`; new `getOutgoingRequests` (protocol + both repos, two equality filters, no index) and a "Sent" section; `requestAlreadyExists` (either error type) shows "Requested"; mirror on launch/Home already present (fixm); house rules capped at 5000 with counter; `Core/Components/GamePicker` was already deleted by fixg. Emulator tests added: sender can list own outgoing, others' denied.
**4. Designer flags**: `clearsFloatingBars()` (Theme.swift, scaled bottom content margin) applied on the tab shell and the Create Tournament form; Add-friend tab = styled search card + empty state + `ShareLink`; Friends background extends under the nav bar; Me: lifetime stats card (`LifetimeStats` in StreakStats.swift: matches, win rate, best streak), copy-tag icon after the tag, centered; completed tournaments show "Completed <date>"; onboarding "It's yours" text uses `Brand.availableText` (>=7:1 light, ~11:1 dark by calculation).
**5. Theme**: `Brand` owns adaptive success/error/available colors; GamesTheme aliases them (spacing/radius already aliased); `InitialsAvatar` uses `AvatarPalette` (same hash as `AvatarView`). **Typography decision** (kept from Theme.swift): system font + Dynamic Type text styles for UI; rounded design only for display moments (onboarding headlines, hero scores, avatar initials), always scaled; fixed sizes only inside fixed-size shapes.

## Not done / not verified
- Tab-bar clearance: verified only that Tournaments/Me render with the bar at default and AX-XL; I did NOT scroll to the end of Home/Tournament detail to confirm "Log Match" clears at AX (no UI scripting), nor the Create Tournament bottom rows (no debug route), nor onboarding dark contrast on screen (calculated only).
- Unfriend/Sent/Counts-toward/background-upload flows are build-verified only (no run-through). Edit-time coordinator transaction is not run by any Swift-on-emulator test.
- "Gray strip above large titles in sheets": the Friends background now extends under the bar; sheets without their own NavigationStack were not changed.
- In-memory `InMemoryUserRepository.friendIds` still does not follow in-memory unfriend (fixr note).
- `Tools/run-engine-tests.sh` now builds into a `mktemp` dir (was a shared /tmp path that parallel builders overwrite).

## Needs from others
- e2e builder: nothing. Deploy: rules/indexes from fixr still need `firebase deploy --only firestore:rules,firestore:indexes,storage`.

## Results
- `xcodebuild ... -derivedDataPath /private/tmp/wire_dd build` -> `** BUILD SUCCEEDED **` (before each commit; last after the Me tag-label tweak)
- `Tools/run-engine-tests.sh` -> `Passed: 61  Failed: 0  Total: 61`
- Emulator (ports 9081/10381/10481): `Test Suites: 7 passed, 7 total`, `Tests: 2 skipped, 172 passed, 174 total`
- Screenshots (looked at): Me light/dark, Friends Add, Friends list, Tournaments default + AX-XL, in `/private/tmp/claude-501/s/763745705787/scratchpad/reviews/shots_wire/`. My simulator is deleted.
