# HANDOFF: fixm (matches, Home, friends UI, auth, profile)

Branch: worktree of `julian-abhari/integration` @ 94a2494. Commits e55dee9..396bee9 (+ this doc).

## Fixed (by review item)

**review_auth_v2**
- Blocker 3 (`FirestoreMatchRepository`): `createMatch`/`updateMatch`/`deleteMatch` no longer wait for the server ack. A write is started with the completion-handler form and the call waits at most 2 s for a quick rejection (permission denied still surfaces); offline it returns and the write stays queued in the cache. Tournament recompute is `do/catch` + log (non-fatal) and capped at 3 s of waiting. `deleteMatch` reads the full doc first (tournamentId + tournamentRound, kept even if the read fails offline) and passes both to the coordinator; the coordinator call signature is unchanged.
- Blocker 4 (`NewMatchSheet`): the `.onChange(of: mode)` reset is gone; mode changes go through `setMode` (picker binding / game pick), so loading an edit no longer turns "We lost"/"Progress" into "We won". Opponent is locked (lock row) in edit mode. Edit keeps `participantIds` and only rewrites scores; matches with more than two participants cannot be edited (Save disabled, reason shown).
- Should-fix 1 (FriendsView): Add now shows Requested / Already friends / "This is you", `Haptics.success()` and inline errors; `@State` copies of `isSearching`/`searchError` removed; `.onSubmit`, `.submitLabel(.search)`, `.autocorrectionDisabled()`; `@tag` and case are normalized (`FriendsView.normalizedTag`); network errors no longer read as "No results".
- Should-fix 2: friend mirror now also runs at launch (RootView) and on Home pull-to-refresh. Request cards show sender avatar, name and @tag, and `isProcessing` is driven from the parent (double-tap guarded). Friends tab is `refreshable`. Cards use `cardStyle()`.
- Should-fix 3: `AuthError` maps `.invalidCredential` ("Email or password is incorrect."), `.tooManyRequests`, `.userDisabled`, `.requiresRecentLogin`; unknown errors no longer leak SDK text. Offline cold launch: `RootView` only sends a user to onboarding on `UserRepositoryError.notFound`; other errors show a retry screen (cold launch) or keep the previous state; a loading view replaces the blank flash. Apple sign-in moved behind `AuthProviding.signInWithApple` (profile name update best effort). Nonce uses rejection sampling and never shortens.
- Should-fix 4: "Not you? Sign out" on the onboarding profile step.
- Should-fix 5: account deletion re-auth (`ReauthSheet`: Apple button or password, chosen by `primarySignInMethod`), then retries; a missing profile doc (`notFound`) no longer blocks deleting the sign-in. New `AuthProviding` API: `primarySignInMethod`, `reauthenticate(password:)`, `reauthenticate(appleCredential:)`.
- Should-fix 6: Profile keeps the loaded user on screen, `loadUser` is `async` and awaited by `.refreshable`. Added "Share my tag". Sign Out dialog title visible. Dropped unused `ProfileMenuItem`.
- Should-fix 7: Matches tournament filter shows tournament titles (chip shows the selected title).
- Should-fix 8 (NewMatchSheet): searchable game picker (`MatchGamePickerSheet`), game optional ("Casual match (no game)"), mode follows the picked game (create mode), add-new asks for kind, visible Save-disabled reason, `interactiveDismissDisabled` while saving/uploading, draft temp files discarded on disappear, winner auto-follows differing scores.
- Should-fix 9, 10 (Home): head-to-head, streak and team record come from `HeadToHeadStats`/`CoopStats`; score uses `@ScaledMetric`; hero avatar width scales; `timeAgo` replaced with `RelativeDateTimeFormatter` (visual abbreviated, VoiceOver full, no more "Just now ago").
- Should-fix 12: delete no longer errors after the doc is gone; recompute is non-fatal. (The `.sensoryFeedback(.warning, trigger: isDeleting)` in MatchDetailView was not touched.)
- Polish 1, 2: streak is a second hero stat ("Win streak 3 / Your best: 5 in a row"), 0-0 shows "No matches yet. Play your first!", rival-card skeleton while loading, "saved" toast with the new record after a match is logged (success haptic), streak-change haptic, Home loads no longer flicker the section.

**review_cross_v2**
- #1 TabNavigationView rebuilt TournamentsViewModel on every render: now a `@StateObject` created once (`TabNavigationView(environment:)`).
- #11 `AccentColor` asset set to the brand violet (light + dark variants).
- #37 onboarding gate (same as above). #14 "Just now ago" label (same as above). #22 partly: `.isHeader` traits on Home title and section headers.
- Typography decision (documented in `Theme.swift`): system font + Dynamic Type text styles for UI; rounded design only for display moments (onboarding headlines, hero scores), always scaled.

## Not done (and why)
- Unfriend UI, outgoing-requests section, swipe-to-unfriend: need an unfriend method and a way to read outgoing requests from the Friend repository (fixr).
- `getFriends` sequential fetch, `acceptFriendRequest` atomicity, declined-request re-send, accepted-direction mirroring: FriendRepository (fixr).
- Account deletion cleanup of `users/{uid}/games`, friend requests and other users' `friendIds`: needs repository methods in User/Friend/Game repositories (not mine). Client flow is ordered (re-auth, Firestore cleanup, auth delete, sign out). Privacy policy / terms links: no URLs known.
- Cross #12 (Brand.InitialsAvatar vs AvatarView palette): onboarding files are not mine beyond the sign-out fix. Fix is to have onboarding call `AvatarView(name:id:)`.
- Cross #13 shared name fallback, #19 (covered by shared stats), #21 stats header/Matches row in Me, #23 in-app pill buttons / `PrimaryButtonStyle` cleanup, #24 haptics rewrite, #31 token sweep, #32 fake "New Match" tab, #36 `@Published` in AppEnvironment, Home nav-title conversion, Polish 3-9: not done (scope/time).
- Home still computes stats from the matches it loads (no new queries). No dark-mode / AX-size screenshots.

## Needs from others
- **fixr:** `unfriend(uid:friendUid:)` plus a way to list outgoing requests (then I add swipe-to-unfriend and an Outgoing section); make `UserRepository.deleteUser` tolerate a missing user doc and clean `users/{uid}/games`, requests and other users' `friendIds`.
- **fixt (coordinator):** `deleteMatch` now passes `tournamentId`, `tournamentRound`, `gameId ?? ""` and a placeholder `.win` result with `isDelete: true`; please drop the `isCountedResult(match.result)` and `gameId` guards (cross #5) so deletes and edits-away-from-counted always recompute.
- **games owner:** `Core/Components/GamePicker` hard-codes `InMemoryGameRepository` for search, so it cannot work against Firestore; New Match uses its own `MatchGamePickerSheet` backed by `environment.gameRepository.searchGames`. Consider removing or fixing `GamePicker`.
- **NewMatchSheet from tournaments:** `allowedOpponentIds` (cross #8) is not implemented.

## Results
- `xcodebuild ... build` (own derived data): `** BUILD SUCCEEDED **` (final build after the Save-button width tweak).
- `Tools/run-engine-tests.sh`: `Failed: 0`, `Total:  39`, `All tests passed!`
- Emulator suite (ports 8781/9881/9981): `Tests: 3 skipped, 83 passed, 86 total` (4 suites passed). Rules were not changed by me.
- On screen (iPhone 17 Pro sim, in-memory, light): Home (brand violet accent, 3-1 hero, streak strip, relative times) and New Match top (game row, mode, locked-free create flow) were looked at.
- NOT verified on screen or by running: edit of a co-op match (logic fixed by code, not exercised), Friends Add tab, Profile re-auth/delete flow (needs real Firebase for re-auth), offline create/delete against real Firestore (no backend; the 2 s ack race and the 3 s recompute cap are code-only), offline cold-launch retry screen, game picker sheet, saved toast, dark mode, AX sizes. The simulator was very slow and shut down once, so only two screenshots were taken. The simulator I created was deleted.
