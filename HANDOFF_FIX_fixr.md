# HANDOFF_FIX_fixr — rules + backend repositories

Branch `julian-abhari/fixr` (from integration 94a2494). Commits: `aafd765` rules/indexes/tests, `8af974b` friend repo, `14936ba` user repo.

## Fixed (by review item)
**1. review_auth_v2 Blocker 1 (friendIds on users create)**
- `users` create requires `friendIds == []` (or absent) AND a `usernames` lock owned by the uid for `userTag` (`getAfter`, so it must be created in the same transaction/batch, as `claimUserTag` does).
- Delete-then-recreate: delete stays allowed (account deletion), but recreate needs empty friendIds, so nothing can be smuggled in. Tests: attack via transaction, batch, update-after-create, delete+recreate all DENIED, victim's match unreadable; normal sign-up PASSES.
- Hardening found on the way: recipient may answer only a PENDING request; `participantIds`/`createdBy` of matches now unconditionally immutable (the old check let an update delete `participantIds`).

**2. review_auth_v2 Blocker 2 (sendFriendRequest)** — `FirestoreFriendRepository.sendFriendRequest` no longer `get()`s the missing doc; it queries `fromUid == me && toUid == them` (matches the read rule). Test file `signup-friends.test.js` models the exact call sequence (tag lookup, query, own profile read, create) and includes a test that the OLD get() is denied by the shipped rules.

**3. Should-fix 2 (friend sync)**
- `mirrorFriendRequests` handles sent+accepted and received+accepted (accepter side); tested with "second write never landed".
- Declined re-send: accept/decline stamp `respondedAt = serverTimestamp`; the sender may re-send a declined request once 24h passed (or if the legacy doc has no `respondedAt`); only status/createdAt/respondedAt may change, result must be pending without `respondedAt`. Sender cannot delete a declined request (no bypass). Inside the cooldown the client throws `requestAlreadyExists`. In-memory mirrors this (declined + <24h → requestAlreadyExists).
- `getFriends`/`observeFriends`: parallel via TaskGroup, order kept.
- `unfriend(uid:friendUid:)` in the `FriendRepository` protocol, Firestore (one batch: both `friendIds`, plus the request docs) and in-memory. Rule: a user may remove ONLY THEMSELVES from another user's `friendIds` (nothing else changes). Tests: two-sided unfriend revokes read access, stranger/friend cannot add/remove others or edit other fields, stale accepted request deleted so re-add via it fails, fresh request round-trip works afterwards. Request docs can now be deleted (recipient always; sender unless declined).

**4. Security notes**
- `usernames`: create needs `keys == [uid]`, own uid, valid format, and `users/{me}.userTag.lower() == tag` (getAfter). `userTag`/`userTagLower` are immutable on update, so a uid can never own a second lock (squatting test). A lock is released only together with the user doc (`!existsAfter`). Locks stay immutable.
- Users stay readable by every signed-in user (friend search, lists and the feed need it). Tradeoff documented in the rules and pinned by a test; the real fix is a public/private profile split (migration) before launch.
- Deleted the stale weak copies `firebase-tests/core/firestore.rules` and `core/firestore.indexes.json` (no test read them).
- `FirestoreUserRepository.updateUser` no longer writes `friendIds`/`userTag`/`userTagLower` (stale local copy would drop friends); `deleteUser` now removes me from friends' lists, deletes requests + library, finds the lock by uid if the profile is missing, and deletes user doc + lock in one batch (required by the new lock rule).

**5. review_games_v2 Blocker 4/5 (rules)** — `games` create: exact key set, `createdBy == uid`, `id == docId` if present, title 1–80 chars, kind video|board matching the id suffix (`catan-board`), mode versus|coop, `createdAt == request.time` (the app already sends serverTimestamp), cover only its own path. Update: creator only, only `coverPhotoPath`, only `games/{id}/cover.jpg`. `users/{uid}/games`: owner only, keys ⊆ addedAt/favorite/hidden/houseRules, bool/string types, houseRules ≤ 5000. Removed the second, looser `users/{uid}/games` match block that was OR-ed in and would have bypassed validation. Storage: creator can create AND update the cover (re-upload after a failed `setCoverPath`), still image/* < 10 MB, nobody can delete; the previously skipped overwrite test is now a real positive+negative test. Each rejection has a test.

**6. review_tourn_v2 Blocker 2 + item 10 (tournaments)** — `coveredGameIds` must be a subset of `gameIds`; it may shrink only when the result is `ongoing` from `ongoing|completed` (ongoing→ongoing recompute after a match delete/edit, completed→ongoing revert); history shrinks only on completed→ongoing; `participantIds` and `createdBy` immutable (field delete rejected); `gameIds` locked once not upcoming; legal status moves only (stay, upcoming→ongoing|completed, ongoing→completed, completed→ongoing; nothing back to upcoming). Tests: ongoing→ongoing shrink by either participant, shrink while upcoming / ongoing→completed / completed→completed denied, subset, immutability, transitions, re-arm of `_r2` by the completing participant (batch), idempotent re-write of an upcoming `_r2`, overwrite of an in-progress `_r2` DENIED.

**7. Indexes** — added `matches(participantIds CONTAINS, gameId, playedAt desc)` (getMatches for a game) and `tournaments(participantIds CONTAINS, createdAt desc)`, `tournaments(participantIds, status, createdAt desc)`; removed entries the CLI would reject (`CONTAINS_ANY`, single-field `games.titleLower`, `fieldOverrides` without `indexes`) and unused `gameId,playedAt`. `core/indexes.test.js` is a static contract test listing every compound query.

## Not done / why
- No Swift-against-emulator test (no Firestore emulator wiring in the app); the JS tests model the same call sequences, the Swift side is only build-verified.
- No UI (unfriend button, Add-friend feedback, outgoing requests): other builder.
- Account deletion re-auth flow (ProfileView) and privacy links: not mine.
- Public/private profile split not attempted (needs migration).
- Slug-vs-title match for games cannot be expressed in rules; `titleLower` only size-checked (Unicode lowercasing in rules vs Swift could differ).
- Storage emulator quirk: none left skipped for covers; 2 other tests remain skipped from before.

## Needs from others
- **Coordinator builder (`TournamentMatchCoordinator`)**: when re-arming, read `_r(N+1)` in the transaction and SKIP the write if it exists. Rules deny overwriting an in-progress round with a fresh upcoming doc (ongoing→upcoming), by design. Also when reverting completed→ongoing, `completedAt` may be cleared freely; `coveredGameIds` must stay ⊆ `gameIds`.
- **Friends UI builder**: call `friendRepository.mirrorFriendRequests(uid:)` from RootView/Home load (not only Friends); add "Remove friend" calling `unfriend(uid:friendUid:)`; Add-friend should treat `requestAlreadyExists` as "Requested"; show outgoing requests.
- **Games/Profile UI**: house rules editor should cap text at 5000 chars (rules reject more); `AddGameView` must send `createdAt` only via server timestamp (the repo already does).
- **Auth/Onboarding**: any code that creates `users/{uid}` must do it in the same transaction/batch as the `usernames` lock (only `claimUserTag` does today). `friendIds` must not be sent on create or in `updateUser`.
- **Match repository**: delete match media (`media[].path`/`thumbPath`) BEFORE `deleteMatch` (storage rules need the match doc to authorize deletes).
- In-memory: `InMemoryUserRepository.friendIds` is static and not updated by in-memory accept/unfriend (separate classes); flows that read friends from the user repo will not see in-memory unfriend.
- Deploy: `firebase deploy --only firestore:rules,firestore:indexes,storage` (new composite indexes take minutes to build).

## Results (this branch, serial)
- `xcodebuild … -derivedDataPath /private/tmp/fixr_dd build` → `** BUILD SUCCEEDED **` (run before the rules commit and again after the Swift changes, before the friend/user commits)
- `Tools/run-engine-tests.sh` → `Total:  39`, `Failed: 0`, `✓ All tests passed!`
- Emulator (`firebase.local.json`, ports 8681/9781/9881): `Test Suites: 6 passed, 6 total`, `Tests: 2 skipped, 167 passed, 169 total` (baseline before my changes: 83 passed, 3 skipped, 86 total)
- Not run: simulator/screenshots (no UI change), real Firebase.
