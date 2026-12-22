# Review v2: auth, onboarding, friends, matches, Home, Profile (branch julian-abhari/integration)

Method: `xcodebuild` build succeeded (own derived data, 0 warnings in log). Full code read of the area. Two rules behaviors were **verified on the Firestore emulator** with a scratch probe outside the repo (`scratchpad/rules_probe`, against the shipped `firestore.rules`).
**NOT verified:** no screenshots. The simulator host was overloaded (about 12 sims booted by parallel agents) and `simctl launch` hung, so `shots_auth_v2/` is empty. Every UI/visual point below comes from code reading, not from looking at a screen. My sim was deleted.
Not listed (accepted): real Firebase uploads, Apple sign-in on device, two-device sync, avatar art.

## Blockers

1. **`firestore.rules:~60` (`/users/{uid}` create): any new account can read any user's matches, tournaments and media (VERIFIED).** `allow create` has no `friendIds` constraint. Mallory creates `users/mallory` with `friendIds:["<victimUid>"]`. `hasFriendAccess` then passes, and Mallory can read all of the victim's matches, tournaments and Storage media. Probe result: `create with friendIds: true`, `read victim match: true`. The victim uid comes from the world-readable `usernames/{tag}` doc. Delete-then-recreate of your own doc also works.
   Fix:
   ```
   allow create: if signedIn() && request.auth.uid == uid
     && request.resource.data.get('friendIds', []) == [];
   ```
   Add an emulator test for it.
2. **`FirestoreFriendRepository.swift:~21` `sendFriendRequest`: sending a friend request fails on real Firestore (VERIFIED).** It pre-checks `friendRequests/{from_to}.getDocument()`. The read rule uses `resource.data.fromUid`, which errors on a missing doc, so the read is denied. Probe: `nonexistent request get allowed: false`. Every first request throws permission-denied, so "add friend" is dead. It surfaces in onboarding as a generic error and in Friends→Add as nothing (see Should fix 1).
   Fix: drop the pre-check and rely on `setData` failing for a duplicate. Alternatively use `getDocuments` on `where fromUid == me && toUid == X`. That query is allowed because it matches the rule's filter.
3. **`FirestoreMatchRepository.swift:~48` `createMatch`: the main loop hangs offline, and can create duplicates online.**
   - `try await docRef.setData` only returns on a server ack. Offline, "Save Match" spins forever, which breaks the offline-first definition of done.
   - If the later `tournamentMatchCoordinator.updateTournamentOnMatchChange` throws, the match doc already exists but the UI shows "Couldn't save". Retrying creates a duplicate match.
   Fix: write with the completion-handler form (`docRef.setData(data) { _ in }`, don't await the ack) and return the id immediately. Wrap the tournament recompute in `do/catch` and log, because it is non-fatal. Same for `updateMatch` and `deleteMatch`.
4. **`NewMatchSheet.swift:~330` and `:~455` (edit mode): Edit can silently corrupt a match.**
   - Editing a co-op match resets its result. `load()` sets `mode = m.mode` and `resultType`. Then `.onChange(of: mode)` fires afterwards and sets `resultType = .coopWin`. A "We lost" or "Progress" match becomes "We won" on save. Fix: skip the reset while loading with a `didLoad` flag, or only reset from the Picker's own binding.
   - The opponent chips stay selectable in edit mode. `participantIds` is immutable (rules, and `updateMatch` strips it), but `participants[]` and scores are rewritten with the new uid. The doc ends up inconsistent. Fix: lock the opponent in edit mode.
   - Edit overwrites `participantIds` and `participants` with just `[me, friend]`, dropping any extra participants. Restrict editing to 2-player matches or preserve the list.

## Should fix

1. **`FriendsView.swift:~165-200` (SearchTab): add-friend gives no feedback and has several state bugs.**
   - `addFriend` catches and `print`s every error. On success it clears the query silently. No "Request sent", no haptic, no error text. The `SearchResultCard` catch blocks are dead because the closure never throws. Make `onAddFriend` `async throws` and show a sent state (checkmark, "Requested") plus `Haptics.success()`.
   - `@State var isSearching` and `@State var searchError` are copied from the parent once and never update. Use `let` or `@Binding`. Network errors currently show as "No results".
   - The text field has no `.onSubmit` or `.submitLabel(.search)`, so the return key does nothing. It also has no `.autocorrectionDisabled()`.
   - The query isn't normalized. **The app copies your tag as "@tag" (`ProfileView.copyUserTag`), but pasting that into Add finds no one.** Strip the leading `@` and lowercase it, as onboarding's `cleanQuery` does.
   - It offers "Add Friend" for yourself and for existing friends. Hide the button or show "Already friends".
2. **Friend sync gaps (`FirestoreFriendRepository.swift`, `FriendsView.swift:134`).**
   - `mirrorFriendRequests` runs only when the Friends screen loads. A sender whose request was accepted won't see the friend on Home or in New Match until they open Me→Friends. Call it from `RootView`/Home `loadContent` on launch.
   - `acceptFriendRequest` does two non-atomic writes (status, then `friendIds`). If the second fails (offline), the request is no longer pending and `mirror` only handles the `fromUid` direction, so the accepter never gets the friend. Also mirror `toUid == uid && status == accepted`.
   - A declined request (`from_to` doc) can never be re-sent. The error is a misleading "request already exists". The doc id is deterministic and rules forbid re-create.
   - No unfriend UI. The rules allow shrinking `friendIds`. The spec calls for incoming and outgoing requests, but only incoming ones are shown.
   - `getFriends` fetches friends one by one with sequential `await`, which slows Home load. Use a `TaskGroup`.
3. **Auth errors.**
   - `AuthState.swift:~170` doesn't map `.invalidCredential`. Modern Firebase returns it for a wrong password or unknown email, so users see "An unknown error occurred: The supplied auth credential is malformed…". Map it to "Email or password is incorrect". Also map `.tooManyRequests`, `.userDisabled`.
   - `RootView` `.task(id: isSignedIn)` treats a failed `getUser` (offline) as `needsOnboarding = true`. An existing user launched offline is dropped into "Claim your tag". Only set true on `notFound`; on other errors retry or show an offline state.
   - `AuthStepView.swift:~230` calls `Auth.auth()` directly from the view, which violates "views never touch Firebase". If `commitChanges` fails for a returning Apple user, the user is signed in but sees an error. Move this into `AuthProviding` and make the profile update best-effort.
   - The nonce uses `% 62` on a byte (modulo bias) and silently shortens the nonce if `SecRandomCopyBytes` fails. Low risk; use rejection sampling.
4. **Onboarding dead ends.** After auth there is no back or sign-out on the profile step (`OnboardingView.swift` header shows back only on `.auth`). A user who signed in with the wrong Apple ID or email is stuck. Add "Not you? Sign out". `claimUserTag` writes `onboardingComplete = true` before the demo steps, so quitting early skips the rest (documented, acceptable).
5. **Account deletion (`ProfileView.swift:~150`).** Delete needs a sign-in less than 5 min old (`hasRecentSignIn`). Otherwise it only shows "sign out and back in", so deletion fails for nearly everyone. App Store 5.1.1(v) expects a working flow. Add re-auth (Apple or password) then retry. Also:
   - Cleanup is partial: the `users/{uid}/games` subcollection, friend requests and other users' `friendIds` are left behind.
   - `deleteUser` calls `getUser` first, so a missing user doc blocks deletion.
   - There's no privacy policy or terms link.
6. **Profile loading flicker.** `loadUser()` sets `isLoading = true`, which swaps the whole List for a spinner on every tab appear and every pull. `.refreshable { loadUser() }` returns immediately because the work is in an unstructured Task, so the refresh spinner dismisses at once. Make `loadUser` `async`, keep the existing `user`, and `await` it.
7. **`MatchesView.swift:~165`: the tournament filter menu shows "Tournament a1b2c3" (raw id prefix).** Resolve titles from the tournament repository.
8. **`NewMatchSheet.swift` main-loop friction (the 15-second goal).**
   - Picking a game doesn't set Versus/Co-op from `game.mode`, so a co-op game defaults to Versus.
   - The game picker is a plain `Menu` with no search. It breaks down past about 15 games, though `Core/Components/GamePicker` (typeahead) exists and isn't used here.
   - A game is required (`hasGame`), but the spec says optional and `MatchRow` supports "Casual match". A brand-new user must create a game before the first save.
   - The disabled Save button gives no reason. Only the friend case has an accessibility hint.
   - Swiping the sheet down mid-upload orphans the uploads (the coordinator is owned by the sheet) and leaves temp files. Add `.interactiveDismissDisabled(isSaving || savedMatch != nil && uploads.isUploading)`.
9. **`HomeView.swift` stats duplicate and can drift from `Core/Services/Stats/{HeadToHeadStats,StreakStats}`.** `headToHeadRecord`, `streakCount` and `teamRecord` are re-implemented inline. Draws are skipped rather than breaking or counting in the streak, which may differ from the service the other screens use. Use the shared services.
10. **Dynamic Type and accessibility.**
    - The rival score uses `.system(size: 44)`, which doesn't scale. Use `@ScaledMetric` or a text style.
    - `heroAvatar` has `.frame(width: 80)`, so names truncate at AX sizes.
    - `MatchRow` VoiceOver label is "5m ago", and the `timeAgo` helper is not localized. Use `RelativeDateTimeFormatter`/`Text(date, style: .relative)`.
    - `streakChip` has `Label("W3")`, which is cryptic; its accessibility label does exist.
11. **Friends list visuals are inconsistent with the rest of the app.** `FriendCard` and `SearchResultCard` use `Color.secondary.opacity(0.05)` + `.cornerRadius(12)` + raw `.padding()`, which is nearly invisible in dark mode. `RequestsTab` uses `cardStyle()`. `RoundedBorderTextFieldStyle` differs from onboarding's `fieldChrome`. Use `cardStyle()`.
    - `FriendRequestCard.isProcessing` is never set, so a double tap sends Accept twice and the second call errors. Request cards show "Someone" until the sender loads and no @tag.
12. **Match delete/edit and failures.** `FirestoreMatchRepository.deleteMatch` throws if the tournament recompute fails after the doc is already gone, so the UI shows an error for a successful delete. Make the recompute non-fatal. `.sensoryFeedback(.warning, trigger: isDeleting)` also fires when it resets to false after a failed delete.

## Security / data (my area)

- Blocker 1 above is the serious one.
- `users/{uid}` is readable by every signed-in user, including `friendIds` (social graph). Consider a public profile doc (name, tag, avatar) separate from private data.
- `usernames` create isn't limited to one per user, so tags can be squatted in bulk. Also nothing ties `users.userTag` to the lock, so a profile can display someone else's tag. Tighten with `getAfter()` checks or a Cloud Function.
- `firebase-tests/core/firestore.rules` is a stale, much weaker copy (`allow write` on users, any `friendRequests` update). The tests read the root `firestore.rules`, so it isn't exercised, but it is a deploy hazard. Delete it.
- Matches rules look right: `participantIds` is immutable, creation is limited to me plus friends, and `createdBy` is pinned. The client edit path conflicts with them (Blocker 4).
- A stale accepted `friendRequests` doc lets a user re-add someone who unfriended them (`acceptedBetween`). Low severity.

## Polish (highest impact first)

1. **Home as hero.** The rival card is good (gradient, big score, Rematch CTA), but the streak is only a small chip. Make the current streak a prominent second stat ("W3 · longest 5"). Show "No matches yet, play your first" instead of "Even" at 0–0. Add a skeleton for the rival card while loading, since it is blank until `friends` arrives.
2. **Save-match payoff.** After Save, the sheet just dismisses. Show a brief result toast or banner ("You lead 4–3, W2"), animate the score with `.contentTransition(.numericText())` (already present) and fire `.sensoryFeedback(.success)` on Home when the streak changes.
3. **Friends screen.** Add pull-to-refresh, swipe-to-unfriend, a badge on the Me tab for pending requests, and an outgoing-requests section. Add a "Share my tag" `ShareLink` in Profile.
4. **Profile.** Add lifetime stats (spec), a display-name edit, the app version and links. Move Sign Out / Delete into a footer. Drop the unused `ProfileMenuItem`.
5. **MatchesView.** Group rows by day or week, add swipe-to-delete, and keep the filter chips at 44pt (already so).
6. **Motion.** Add `matchedGeometryEffect` for the rival chip selection. `symbolEffect` on the streak flame already exists. Reduce Motion is handled globally in `RootView`, which is good.
7. **Auth step.** Show/hide password toggle, a "Forgot password" action (none exists), and `.scrollDismissesKeyboard(.interactively)` on forms.
8. **Consistency.** Typography mixes `.system(design: .rounded)` (onboarding) with default fonts (Home, Matches, Friends). Pick one. The accent differs between onboarding (`Brand.accent`, violet gradient) and the app (`Color.accentColor`). Set `AccentColor` to the brand violet so the two match.
9. **Dead and legacy code.** `AuthState.shared` is used only for nonce helpers. `ProfileMenuItem` is unused. `DinoExpression` still drives avatar-expression params (harmless).

## Verified OK (code read)

- No force-unwraps in the area except `requestDoc.data()!` in `acceptFriendRequest`, which is guarded by `exists`.
- `observeFriendsFeed` uses a `ListenerBox`, so there are no leaked listeners. `observeMatches` removes its listener in `onTermination`. `claimUserTag`'s transaction closure doesn't throw, it uses `errorPointer`.
- Haptics are present on the key actions (accept, tab, claim, save). Tap targets are mostly 44pt. Onboarding has live tag availability with debounce, and an inline error state.
- `firestore.indexes.json` covers the match queries used.
- Match rules emulator suite was not re-run by me.

## Top-10 priorities

1. Rules: block arbitrary `friendIds` on `users` create (Blocker 1).
2. Fix `sendFriendRequest` pre-check (Blocker 2).
3. `createMatch` offline hang and duplicate-on-error (Blocker 3).
4. Edit-match corruption: co-op result reset, opponent change, participants dropped (Blocker 4).
5. Friends Add tab: feedback, stale `@State`, `@` normalization, return key.
6. Mirror accepted friend requests on launch and in both directions.
7. Map `.invalidCredential` and fix the offline-launch to onboarding fallthrough.
8. Account deletion with re-auth, plus full cleanup.
9. New Match: set mode from game, searchable game picker, optional game, `interactiveDismissDisabled`.
10. Use shared stats services on Home, prominent streak card, Dynamic Type fixes.

**Verdict: NOT READY.** Two verified blockers (data exposure via `friendIds` on create; friend requests broken on real Firestore), plus the offline save hang and edit corruption. Becomes SHIP AFTER FIXES once items 1-4 are done and the app is walked in a simulator (not done here).
