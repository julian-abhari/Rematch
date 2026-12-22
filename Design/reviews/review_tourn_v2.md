# Review v2: tournaments, co-op progress, friends feed, stats
Branch julian-abhari/integration. Build: **SUCCEEDED** (own derived data). `bash Tools/run-engine-tests.sh`: **39/39 pass**.
Method: code trace of views -> VMs -> repos -> coordinator -> rules. **Runtime caveat:** I created my own simulator (review-tourn). The machine was saturated by parallel agents and `simctl install/launch` hung, so I have no screenshots from this pass (check the shots dir). Every UI finding below is from code, not from running the app. Not repeated from old reviews: real Firebase, Apple sign-in, two-device sync.

## Blockers

1. **Deleting a match never recomputes its tournament in production.** `Core/Repositories/FirestoreMatchRepository.swift:~195-203`. `deleteMatch` builds a stub `Match` with no `tournamentRound`. `TournamentMatchCoordinator.swift:34-38` then hits `guard let round = match.tournamentRound` and returns nil. The result: coverage, "completed" status and the history entry stay stale after a delete. The in-memory path hides this, so the demo works.
   - Fix: pass `tournamentRound: match.tournamentRound` and `tournamentId` into the stub. Better, give the coordinator `recompute(tournamentId:round:isDelete:)` so it does not need a fake match.
2. **Even with #1 fixed, the rules reject the delete-recompute for an ongoing tournament.** `firestore.rules:168-170` allow `coveredGameIds` to shrink only on completed->ongoing. Deleting a match in a 2/3 ongoing tournament goes 2->1 with status ongoing->ongoing, so it is denied, and the transaction throws after the match is already deleted. `firebase-tests/tournaments/tournament.test.js:250` locks in the same restriction.
   - Fix: allow shrink when the tournament stays ongoing, e.g. `|| (resource.data.status != 'upcoming' && request.resource.data.status in ['ongoing','completed'])`. Add an emulator test for ongoing->ongoing shrink.
   - Also make `deleteMatch` and `updateMatch` surface or retry a coordinator failure. Today a failure leaves the match deleted and the user sees an error.
3. **Editing a match leaves the tournament stale.** `TournamentMatchCoordinator.swift:34-38` bails when the saved match is not counted, so edits that turn a win into a progress note, change the game, or clear the tournament never recompute. For edits, `isDelete: false` also means the "revert completed->ongoing" branch at line 100 never runs, so a completed tournament can stay completed with uncovered games.
   - Fix: in `updateMatch`, recompute using the old match's `tournamentId` and round, and the new one if it differs. Make the revert logic depend on "completed and not all covered", not on `isDelete`.
4. **Game picker Cancel and Done do nothing.** `Features/Tournaments/CreateTournamentView.swift:~369-379` (comments say "Dismiss handled by parent"; there is no `@Environment(\.dismiss)`). The sheet closes only by swiping down.
   - Fix: add `@Environment(\.dismiss)` and call `dismiss()` from both buttons. Keep Cancel as a revert to the previous selection if that is the intended meaning.
5. **Friend picker "Done" is disabled until 2 friends are selected.** `CreateTournamentView.swift:~287` has `.disabled(selectedFriends.count < 2)`, but the form says "Add at least 1 friend" and `isValid` needs only 1. The typical 1:1 flow, which is the PRD primary case, traps the user. Cancel and Done are identical.
   - Fix: drop the `.disabled`.
6. **A new user cannot create a tournament.** `GamePickerView.loadGames` (`CreateTournamentView.swift:~388`) uses `getLibraryGames` (My Games only). There is no search, no catalog browse and no "Add new game". A fresh account hits "No games available. Add games to the catalog first" and a dead end. PRD says to pick from the global catalog.
   - Fix: reuse the match flow's `GamePicker` (typeahead plus get-or-create) with multi-select.
7. **Matches only count toward a tournament from the tournament detail screen.** `NewMatchSheet` receives a tournament only through the `tournamentId:` init. PRD §3 says logging any match for a game in an ongoing tournament shows a "Counts toward <tournament>" toggle, default on. A match logged from Home or Matches therefore never counts. Confirm this is intended; if not, it is a core-flow gap.

## Should fix

1. **Tournament list goes stale and does not observe.** `TournamentsView.swift:98-115` loads once with `getTournaments` in `.task`. After you finish a tournament in detail and pop back, the card still shows 2/3 or the old status. After Start, it stays under Upcoming. Fix: use `observeTournaments(for:)` in `.task`, or reload on `path` pop (`.onChange(of: path.count)`).
2. **`TournamentsViewModel` and `FriendsFeedSectionViewModel` are not `@MainActor`** (`TournamentsView.swift:199`, `FriendsFeedSection.swift:12`). Their `@Published` properties are written from async methods that are not main-actor-isolated, so they can be mutated off the main thread (purple runtime warnings, possible UI glitches). Fix: add `@MainActor` to both classes.
3. **Firestore tournament writes are last-writer-wins.** `FirestoreTournamentRepository.swift:29-34,52-70`: `updateTournament` is a full `setData`, and `startTournament` and `completeTournament` do read-then-write outside a transaction. Starting a tournament while a friend's match save updates `coveredGameIds` can erase that coverage. Fix: use `updateData` with only the changed fields (`status`, `startedAt`), or a transaction.
4. **Upcoming tournament that already has matches never completes.** `computeTournamentState` only completes when status is `.ongoing`, and `startTournament` does not recompute. Fix: after Start, run the same recompute as a match save, or have `startTournament` check coverage.
5. **Observer streams hide errors.** `observeTournaments` (`FirestoreTournamentRepository.swift:~101`) yields `[]` on error (permission denied or offline with no cache), so the UI shows the happy "Start a tournament" empty state. `observeTournament` ignores errors silently. Fix: yield a `Result` or throw (`AsyncThrowingStream`) and show the error state.
6. **Unstructured Retry task leaks the listener.** `TournamentDetailView.swift:101` runs `Task { await viewModel.observe() }` on Try Again. The task is not tied to the view, so it outlives it and also starts a second listener next to the `.task` one. `loadFailed` (`:~397`) is also nearly unreachable (`matches.isEmpty && gameIds.isEmpty`), so errors are swallowed. Fix: use a `.task(id: retryToken)` and set `loadFailed` on any failed load.
7. **`start()` swallows errors** (`TournamentDetailView.swift:~378`, `try?`). A failed Start gives no feedback and the success haptic still fires. Fix: catch, show an alert, and fire the haptic only on success.
8. **No way to delete, end or edit a tournament.** There is no `deleteTournament` in the protocol and no swipe action, although the rules allow participant delete. A recurring tournament cannot be stopped, and a typo in the title or a missed game cannot be fixed before the tournament starts. Fix: add context-menu or swipe "Delete" (with confirmation) and "Stop repeating", and cancel reminders on delete.
9. **Recurrence without a date is allowed.** `CreateTournamentView.swift:~122` offers Repeat while "Set a date" is off. `nextScheduledDate` then returns nil, so the next round has no date and the reminder is "tomorrow at HH:mm" every time the app opens. Fix: force a date (default today) when recurrence != none.
10. **Re-arm edge cases.** `TournamentMatchCoordinator.swift:137-145`:
    - If round N is completed, reverted, and re-completed after round N+1 already has progress, the `setData` on the existing `_r(N+1)` doc resets `coveredGameIds` and trips the shrink rule, so the whole transaction fails and round N cannot complete. Fix: skip the write if the doc exists (`transaction.getDocument`).
    - If round N reverts, `_r(N+1)` stays as a duplicate upcoming round with no cleanup.
11. **Reminders are one-shot and only reconciled on list load.** `ReminderScheduler.swift:67` uses `repeats: false`, and `reconcile` runs only after a tournaments reload. A weekly tournament whose app is not opened loses its reminder after the first fire. Fix: reconcile on `scenePhase == .active` and use repeating triggers for recurring tournaments (weekday/day components with `repeats: true`).
12. **No `UNUserNotificationCenterDelegate`** (grep found none). Reminders are silent while the app is foregrounded, and tapping one does not open the tournament even though `userInfo["tournamentId"]` is set. Fix: add a delegate with `willPresent` returning `[.banner, .sound]` and `didReceive` that deep-links.
13. **Permission denied is not surfaced.** `CreateTournamentView.swift:139` ignores the Bool from `requestPermissions()`. If notifications are denied, the toggle still says "Remind me" and nothing ever fires. Fix: read `getNotificationSettings`, and if denied show a footer with an "Open Settings" link.
14. **Friends feed fetches too little.** `FriendsFeedSection.swift:39` and `FirestoreMatchRepository.swift:120-144`:
    - `getFriendsFeed` applies `limit(30)` before dropping the user's own matches. For a couple (the primary use), most of a friend's newest matches include the user, so the feed is mostly empty.
    - Friend ids over 30 are silently cut (`prefix(30)`).
    - The tested chunking service `FriendsFeedService.fetchFriendsFeed` is not used on the production path.
    - Fix: run chunked queries with a larger limit, dedupe, then filter, and take 30 after filtering.
    - PRD also lists "tournaments" in the feed; they are not shown.
15. **Dead-end copy in the friends feed.** An error followed by Retry is fine, but when a user has no friends the card says "your friends haven't logged any matches", which is wrong. Fix: separate "Add a friend" with a button from "no activity yet".
16. **`applyCountedMatch` crashes on bad input.** `TournamentEngine.swift:43` uses `precondition(isCountedResult...)` and line 80 uses `fatalError`. It is documented as deprecated; delete it or return the tournament unchanged. `rearmRecurringTournament` also uses `precondition` on recurrence and status, and the coordinator guards that, but one bad call would crash the app.
17. **`Tournament ==` compares only `id`** (`Models/Tournament.swift:61`). `.onChange(of: tournament)`, `ForEach` diffing and any `Equatable` view-skipping will not see progress changes. It happens to work today because the views read the observed object. Fix: add the `Hashable` id for navigation and a separate full `Equatable`, or compare all fields.
18. **`TournamentCreateViewModel.isValid` and save**: `trimmingCharacters(in: .whitespaces)` leaves newlines (the title field is multi-line) and a title of only "\n" is valid. Use `.whitespacesAndNewlines`. Also `saveTournament` dismisses before the repo call succeeds; on failure, the alert shows on the list but the draft is only retained until reopened.
19. **Create-sheet accessibility.** `FriendRow` and `GameRow` use `onTapGesture`, so VoiceOver gets no button trait (and the label `"Chess, "` has a trailing comma). The remove-participant button (`CreateTournamentView.swift:~46`) has the label "Remove participant" without the name and a small hit area (no 44pt frame). Fix: use `Button`, `.accessibilityAddTraits(isSelected ? .isSelected : [])`, and the name in the label.
20. **Co-op progress and tournaments.** `winnerName(forGame:)` uses `first` counted match, so if two counted matches exist for one game (allowed), the checklist shows only the first. `recomputeScores` also counts both. Fine for the engine, confusing in the UI; consider "latest" or disallow a second counted match for a covered game.
21. **Scoreboard and winner include non-participants.** `determineWinner` and `recomputeScores` add `winnerUids` that are not in `participantIds` (e.g. a stale "me" tag). Filter to participants.

## Polish (highest impact first)
1. Tournament card and list: add swipe or context-menu actions (Start, Delete) and an Upcoming badge with date. Use `ContentUnavailableView.search`-style consistency; the three empty states already read well.
2. Detail view: add `matchedGeometryEffect` or `.contentTransition(.numericText())` on the list progress ring (the detail already animates), and a share sheet for "X won the Game Night".
3. Completion celebration: confetti is gated on Reduce Motion (good). Add a non-motion alternative (the trophy banner already exists) and an `accessibilityAnnouncement` ("Tournament complete. You won.").
4. Use `.sensoryFeedback(.selection)` in pickers instead of `UISelectionFeedbackGenerator` (`CreateTournamentView.swift`) and `.success` on Start; add `.warning` on tie/"Draw — rematch?".
5. Replace the "Draw — rematch?" text with a real "Start a rematch" button that re-arms the same tournament (currently a dead-end string).
6. Create form: use a game and friend summary row with avatars; collapse the Summary section (redundant with the lists); put Create as a bold `.confirmationAction`; add `scrollDismissesKeyboard(.interactively)`.
7. Segmented control: add counts ("Active (2)") and keep the chosen segment across reloads (`selectedSegment = 1` is forced on first load only; good).
8. Friends feed: rows are not tappable ("no navigation for now"); open the shared match detail for a friend's match (read-only) and show relative time ("2h ago").
9. Remove `print` error handling (`CreateTournamentView.swift`, pickers) in favor of inline error rows.
10. Stats: `CoopStats.getLatestProgress` depends on the caller sorting newest-first; sort inside. In `HeadToHeadStats.calculateSummary`, a versus match where both players are on the winning side counts as a player1 win.

## Engine vs written rules (PRD §6)
- Complete when every game has >=1 counted match; progress ignored: **matches** (tests include multiple progress matches).
- Per-player win tally; tie only on equal top wins; all-draws or coop losses -> "Draw — rematch?": **matches**. Co-op win credits all match participants.
- Recompute is idempotent (`computeTournamentState` from the whole round); the weak points are the callers (Blockers 1-3).
- Recurrence: deterministic id `<id>_r<N+1>`, steps from the original date (no month-end drift), never in the past: good.

**Edge cases NOT covered by tests** (`Tools/*Tests.swift`):
- Time zone and DST for the reminder planner when the device zone changes after scheduling (planner is floating, only DST is tested); reminder scheduled for a time that does not exist (spring-forward 02:30).
- Recurring monthly on the 31st through short months with the planner (`nextOccurrence` uses `day=31` matching).
- Ties with 3+ players, 2-player 1-1 plus a draw game, co-op plus versus mixed in one tournament, winner who is not a participant.
- Deleted games (a `gameId` in `gameIds` that no longer exists in the catalog: title falls back to the slugged id), duplicate counted matches for one game, match with `tournamentRound` != current round (old round after re-arm is correctly excluded by the query, untested).
- Completion on an upcoming tournament; revert on edit; delete in ongoing (rules); re-complete after revert with an existing next round.
- Coordinator and rules integration are only tested at the rules level; nothing exercises `TournamentMatchCoordinator` (and the in-memory path has different logic, which is how Blocker 1 slipped through).

## Security / data
- Reads: participants and friends of participants (`hasFriendAccess`) can read tournaments: appropriate.
- Create requires the creator in `participantIds` and at least one other (`onlyMeAndFriends`, friends only): good.
- Update: any participant can write arbitrary fields. Because `setData` replaces the doc, a participant can drop `gameIds`, forge `history`/`winnerUids`, or set `status` upcoming from ongoing (`request.resource.data.status in [...]` only checks the value is valid). Low severity (participants are friends) but tighten: lock `createdBy`, `round`, `createdAt`, and enforce the status state machine with `resource.data.status`.
- Delete: any participant can delete; there is no UI for it (see Should fix 8).
- The re-arm create on the next round is done by whichever participant completes it; allowed by the create rule because they are in `participantIds`.
- No cross-user data exposure found in the tournament or feed client code. The feed query is `array-contains-any` over my own `friendIds` read from my own doc.

## Verified fixed since older reviews
Create flow now has a real uid, creator auto-included, reminder toggle and recurrence; detail view is live with scoreboard and a "Log Match" prefilled sheet; streak logic is single-sourced and order independent; re-arm is deterministic; feed dedupes and batches profile lookups; list has loading, error and empty states; full-width cards with Dynamic Type stacking.

## Top 10 priorities
1. Delete-match recompute never runs in prod (missing `tournamentRound`): Blocker 1.
2. Rules block shrink for ongoing tournaments, so a delete fails after the match is gone: Blocker 2.
3. Edit-match recompute and revert (Blocker 3).
4. Game picker Cancel/Done dead (Blocker 4).
5. Friend picker Done disabled below 2 friends (Blocker 5).
6. Game picker has no catalog or add-new: new users are stuck (Blocker 6).
7. Tournament list stale after detail changes; switch to observe (SF 1) and `@MainActor` VMs (SF 2).
8. Non-transactional start/complete/update clobbers coverage (SF 3); upcoming-with-matches never completes (SF 4).
9. Notifications: delegate, denied-permission UI, reconcile on foreground, repeating triggers (SF 11-13).
10. Friends feed limit-before-filter and the 30-friend cut (SF 14); add delete/stop-repeat for tournaments (SF 8).

**Verdict: NOT READY.** The happy path works in-memory, but with Firestore the core "edit/delete a match and see recompute" promise fails (Blockers 1-3), and the create flow has dead buttons (4-5) and a dead end for new users (6). SHIP AFTER FIXES once blockers 1-6 are done and the coordinator has an emulator-backed test.
