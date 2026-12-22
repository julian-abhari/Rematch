# HANDOFF_FIX_feedrules (rules + data-model fix from HANDOFF_FIX_e2e "Rules findings")

## Fixed (orchestrator decisions 1-3)
1. **Reads of non-existent docs** (`firestore.rules`): `matches/{id}` and `tournaments/{id}` `allow read` are now `signedIn() && (resource == null || ...)`. Fixes `transaction.getDocument(<id>_r2)` (recurring re-arm, completed->ongoing revert, uncover) and `getMatch` / `deleteMatch` on an already-deleted match. Unauthenticated users are still denied (caught by a test: the first draft let anonymous read missing docs).
2. **Tournament matches between other participants**: `isTournamentParticipantOfMatch` (guards missing / non-string `tournamentId`, missing tournament doc). Any participant of the tournament can get and list `matches where tournamentId == X [and tournamentRound == n]`. `FirestoreMatchRepository.getMatches(forTournamentId:round:)` and `TournamentMatchCoordinator.recompute` dropped the `participantIds` filter (equality-only, no composite index). 3-player case (A-B match, C recomputes) is in the JS tests and in the self-check.
3. **Friends feed**: matches carry `visibleTo` = participants + the creator's friendIds at write time.
   - Rules: create needs `visibleTo` a list containing all participantIds, every extra element in the creator's friendIds (`visibleToOk`). Update: unchanged, or recomputed under the same constraint (participants kept; the updater's friendIds). Read/list: `request.auth.uid in resource.data.visibleTo` added (participant, friend `get`, tournament paths kept).
   - Swift: `createMatch` writes `visibleTo` (creator's friendIds read at write time; participants only if the profile cannot be read); `updateMatch` never sends it (preserved); decode ignores it (not in the `Match` model). `getFriendsFeed` / `observeFriendsFeed`: single query `visibleTo array-contains me orderBy playedAt desc limit`, own matches filtered client-side (`FriendsFeedService.merge`). The old chunked `array-contains-any` path is gone from the repository (the `FriendsFeedService` helpers stay, unit-tested).
   - Index: `matches visibleTo (array) + playedAt desc` in `firestore.indexes.json`; `indexes.test.js` and `BackendSelfCheck.compoundQueries` updated (`.order(by` call sites still 12).
   - `storage.rules`: unchanged and still correct (`isFriendOfParticipant` is friendIds-vs-participants; the creator is a participant, so everyone in visibleTo is a friend of a participant while the friendship lasts). Media is NOT keyed on visibleTo on purpose, so an ex-friend loses media access even though the match stays in their feed.
   - `InMemoryMatchRepository`: parity already holds (feed = every match I am not in); unchanged.

## Product notes / limitations (not solved, by decision)
- **Ex-friend**: `visibleTo` is a write-time snapshot. A friend removed later stays in `visibleTo` of old matches (still in their feed, can read the doc, not the media). Friends added later do not see older matches. Pinned by the test "KNOWN LIMITATION: an ex-friend still sees matches written while they were a friend". Fix later with a Cloud Function re-sync.
- **Audience = the CREATOR's friends only** (rule requirement). A match alice(creator) vs bob appears in alice's friends' feeds, NOT in bob's friends' feeds unless bob is also a friend of those users AND created it. If the product wants "friends of any participant", the rule cannot prove it from the client; it needs a Cloud Function.
- `getMatches(forTournamentId:round:)` on a tournament that does not exist is permission-denied (cannot be proven). The self-check no longer queries a fake tournament; callers always have a real one.
- Matches created before this change have no `visibleTo` (not in anyone's feed). App is unreleased, no migration.

## Tests / results (exact lines)
- `xcodebuild ... -derivedDataPath /private/tmp/feedrules_dd build` -> `** BUILD SUCCEEDED **` (before each commit).
- `Tools/run-backend-selfcheck.sh` (shipped rules, own simulator/ports 9281/10781/10881): `BACKEND_SELF_CHECK: PASS (76/76)` (was 66/72 fail; 4 checks added: feed positive/negative-stranger, stranger-denied feed audience query, tournament participant read + stranger denied, 3-player recompute; 2 old feed checks reworked).
- `firebase emulators:exec --config firebase.local.json --only firestore,storage,auth "npm test --prefix firebase-tests"`: `Test Suites: 8 passed, 8 total` / `Tests: 2 skipped, 191 passed, 193 total` (new file `firebase-tests/core/feed-tournament-matches.test.js`, 21 tests, positive AND negative for every rule change; two existing match-create tests got `visibleTo`).
- `Tools/run-engine-tests.sh`: `Failed: 0`, `Total:  61`, `✓ All tests passed!`.
- Simulator `feedrules` deleted. `firebase.local.json` (ports 9281/10781/10881) is git-excluded.

## Not verified
- Real Firebase: production index build for `visibleTo + playedAt` and the real rules engine's query analysis are assumed to match the emulator.
- UI: Home Friends feed not screenshotted (data layer only); Home should keep working since the repository API is unchanged.

## Needs from others
- **Deploy**: publish `firestore.rules` and `firestore.indexes.json` together (feed query needs the new composite index).
- **wire / any code creating matches outside `FirestoreMatchRepository.createMatch`**: must include `visibleTo` (none exist today).
- Product: decide whether "friends of any participant" feed semantics are needed (Cloud Function), and an ex-friend cleanup.
