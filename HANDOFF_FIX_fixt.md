# HANDOFF_FIX_fixt: tournaments, co-op, feed, stats

Branch base: julian-abhari/integration @ 94a2494. Commits: `eaad391` (core), plus the follow-up commit (Counts-toward row, feed, stats, tests).

## Fixed (by review item)
**review_tourn_v2 blockers**
- B1/B3 (delete/edit recompute): `TournamentEngine.recompute(tournament:rawMatches:)` is now the single source of truth (Firestore coordinator AND in-memory repo). `TournamentMatchCoordinator.recompute(tournamentId:round:)` derives from ALL matches of the round, with no stub match. `updateTournamentOnMatchEdit(old:new:)` recomputes the OLD and NEW tournament/round. Revert is "completed and not all covered", not `isDelete`. Edits that remove counted status un-cover the game. The completed winner entry is refreshed in place. Progress never counts.
- Re-arm: next round is only created if its doc is absent (never `setData` over an existing `_rN+1`, so round N can complete again after N+1 has progress). If round N reopens, an untouched upcoming `_rN+1` is deleted.
- Coordinator writes are field-level (`updateData`: coveredGameIds, status, completedAt, history), inside a transaction that re-reads and re-derives from the fresh doc. This also fixes review_cross #6 (whole-doc `setData`).
- Upcoming tournaments: coordinator writes nothing (no rule dependency); `startTournament` recomputes, so an upcoming tournament that already has matches completes after Start (SF4).
- B4/B5/B6: game picker Cancel (reverts) and Done dismiss; friend picker Done works with 1 friend, Cancel reverts. The new `GamePickerView` is multi-select with your library when idle, catalog typeahead, and get-or-create ("Add 'X'" with kind and mode sheet). I did NOT reuse `Core/Components/GamePicker`: it is single-select and its search queries a fresh `InMemoryGameRepository()` (wrong in production) and is not in my ownership.
- B7 (PRD §3): `TournamentCountsToggle` (new file) plus `TournamentCountsOption.candidates/eligible` and `TournamentRepository.activeTournaments(containing:for:)`. NewMatchSheet NOT edited (see "Needs from others").
**Should-fix**
- SF1 list observes (`observeTournaments`) plus reload on `.matchesDidChange` and scenePhase active. SF2 both VMs `@MainActor`. review_cross top finding: the VM is held by `@StateObject` (first instance wins), so shell re-renders no longer reset the list or draft. The detail VM too.
- SF3 transactions for start/complete and field-level `updateTournament`. SF5 observers throw (`AsyncThrowingStream`); the list shows its error state, the detail shows `loadFailed`. SF6 Retry uses `.task(id:)`, no leaked task. SF7 `start()` returns Bool; alert on failure, haptic only on success.
- SF8 `deleteTournament` (protocol, both repos), swipe + context menu + detail menu with confirmation, "Stop repeating", Edit sheet (reuses the Create form; participants locked; games locked once started). Reminders are cancelled on delete.
- SF9 recurrence forces a date. SF10 re-arm edge cases (above). SF16 no `precondition`/`fatalError` in the engine. SF17 `Tournament ==` is full-value (hash stays id-only). SF18 `.whitespacesAndNewlines`. SF19 Buttons with traits, 44pt targets, named remove labels, `.sensoryFeedback(.selection)`. SF20 "latest" counted match shown. SF21 winners filtered to participants (engine and scoreboard).
- SF11-13 reminders: `plans(for:)` schedules the next 4 weekly / 7 daily / 3 monthly occurrences (still floating wall-clock; ids `tournament_reminder_<id>[#k]`); `ReminderNotificationDelegate` (foreground banner, tap opens the tournament, cold launch via pending id) is installed from TournamentsView; Create form shows an "Open Settings" footer when notifications are denied. Reconcile also runs on scenePhase active.
- SF14/15 feed: the VM fetches 150 then keeps 30 AFTER dropping the user's own matches; "Add a friend" state separate from "No activity yet". Stats polish: `getLatestProgress` sorts itself; head-to-head no longer counts both-on-winning-side as a p1 win.

## Not done, and why
- SF14 full fix (chunked queries over >30 friends, tournaments in the feed): needs `FirestoreMatchRepository.getFriendsFeed` (fixm). My VM change is a mitigation only.
- Polish items (matchedGeometry, share sheet, rematch button, avatars in the create form, feed row navigation, relative time) not done.
- Draw -> "Start a rematch" button not built.
- Screenshots: NOT taken. My simulator booted and the app installed, but `launch` and `screenshot` hung (machine saturated). The simulator is deleted.
- Not exercised at runtime: every view change (builds only), the reminder delegate, the edit/delete flows.
- The Swift coordinator itself is not run by any test (no Swift-on-emulator harness). Its logic is covered through `TournamentEngine.recompute` with a `Sim` that mirrors its transaction (Tools/TournamentRecomputeTests.swift); the Firestore transaction code is only compiled.

## Results
- `xcodebuild ... build` -> `** BUILD SUCCEEDED **` (last build after the final code change).
- `bash Tools/run-engine-tests.sh` -> `Passed: 58  Failed: 0` (was 39).
- Emulator (firebase.local.json ports 8881/9981/10081; no rules changed by me): `Tests: 3 skipped, 83 passed, 86 total`, 4 suites passed.

## Needs from others
**fixm (FirestoreMatchRepository / NewMatchSheet)**
1. `updateMatch`: fetch the OLD match first, then `try await coordinator.updateTournamentOnMatchEdit(old: oldMatch, new: match)` (instead of `updateTournamentOnMatchChange`). `deleteMatch`: the existing `updateTournamentOnMatchChange(match:isDelete:)` now only needs `tournamentId` (round falls back to the tournament's current round), so passing `tournamentId`/`tournamentRound` in the stub is enough. Please surface or retry coordinator errors.
2. `getFriendsFeed`: chunk friendIds by 30, over-fetch, dedupe, filter out own matches, THEN limit (`FriendsFeedService.fetchFriendsFeed` already does this).
3. NewMatchSheet "Counts toward" (PRD §3), shown only when `prefillTournamentId == nil && editingMatch == nil`:
```swift
@State private var countCandidates: [Tournament] = []
@State private var countsTournamentId: String?
// in the Form, after the game and opponent rows:
if !countCandidates.isEmpty { Section { TournamentCountsToggle(candidates: countCandidates, selection: $countsTournamentId) } }
// reload whenever the game or the selected opponents change:
.task(id: "\(selectedGameId ?? "")|\(selectedOpponentIds.sorted())") {
    guard prefillTournamentId == nil, editingMatch == nil, let gid = selectedGameId,
          let uid = environment.authProvider.currentUserUid else { countCandidates = []; countsTournamentId = nil; return }
    countCandidates = await TournamentCountsOption.candidates(repository: environment.tournamentRepository,
                          gameId: gid, uid: uid, matchParticipantIds: [uid] + selectedOpponentIds)
    countsTournamentId = countCandidates.first?.id        // default ON
}
// when building the Match:
tournamentId: prefillTournamentId ?? countsTournamentId,
tournamentRound: prefillTournamentRound ?? countCandidates.first { $0.id == countsTournamentId }?.round,
```
**fixr (rules)** assumptions in my client:
- ongoing->ongoing `coveredGameIds` shrink is allowed (delete/edit-away). Currently denied; until fixr lands it, deleting a match in a 2/3 ongoing tournament fails the coordinator transaction.
- completed->ongoing revert may shrink `coveredGameIds` and `history` (already allowed), and may set `completedAt` via FieldValue.delete.
- A same-size `history` replace (winner refresh on a completed tournament edit) is allowed.
- Creating `<id>_r<N+1>` by a participant (existing create rule) and deleting an untouched next round (participant delete, existing rule).
- Participants updating only `title/scheduledDate/recurrence/reminderTime/gameIds(upcoming only)` (Edit) and `status/startedAt` (Start). Client never writes `participantIds/createdBy/round/createdAt` after creation.
**HomeView owner**: pass `onAddFriend: { showFriends = true }` to `FriendsFeedCard(...)` to enable its "Add a friend" button.
**RematchApp.swift owner (optional)**: the inline `TournamentsViewModel(...)` in `TabNavigationView` can stay; `TournamentsView` now ignores later instances. Hoist it to a `@StateObject` if you want to avoid the throwaway allocations.
