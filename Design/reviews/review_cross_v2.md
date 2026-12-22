# Cross-feature review v2 — branch julian-abhari/integration

**Method / limits (honest):**
- `xcodebuild` for the iPhone 17 Pro destination: `** BUILD SUCCEEDED **`, 0 errors.
- Static trace of Home, New Match, Games/Game detail, Tournament detail/create, Match detail, Me, Theme/Brand/GamesTheme, in-memory and Firestore repos, and the tournament coordinator.
- **No screenshots.** My own simulator `review-cross` booted but `simctl bootstatus`, `install` and `launch` hung for many minutes. About 14 other simulators were booted by parallel agents and CoreSimulator was saturated. Nothing in this report is based on a rendered screen. `shots_cross_v2/` is empty. Visual items are inferred from code and marked "(code)".
- Not re-listed: real Firebase uploads, Apple sign-in on device, two-device sync, missing avatar art.

---
## Blockers

1. **`Rematch/RematchApp.swift:~108` (`TabNavigationView`): Tournaments view model is rebuilt on every shell re-render.**
   - `TournamentsView(viewModel: TournamentsViewModel(repository:))` is created inline in `body` and held as `@ObservedObject`. Each time `showNewMatchSheet`, `selection` or `debugRoute` changes, the shell re-renders and a fresh view model replaces the old one.
   - Effect: the list, the loading state and the create-sheet draft reset to empty. Opening or closing New Match from any tab can flash the Tournaments tab empty or reload it.
   - Fix: own it once with `@StateObject private var tournamentsVM: TournamentsViewModel`. Initialise it in `init`, or lazily from `environment`. `RootView` has the same inline pattern for the `-openTab tournaments` debug path.

2. **`Features/Matches/NewMatchSheet.swift` `load()` plus `.onChange(of: mode)`: editing a co-op match resets its result.**
   - `load()` sets `mode = m.mode` and then `resultType = m.result.type`. The `onChange(of: mode)` handler fires afterwards, with `mode` going from the default `.versus` to `.coop`, and overwrites `resultType = .coopWin`.
   - Effect: editing a "We lost" or "Progress" match shows "We won". Saving then silently flips the result and corrupts game stats, the Home team record and tournament progress.
   - Fix: only run the handler for user-initiated changes. Either set a `didLoad` flag after `load()` and guard on it, or move the reset into the Picker's `Binding` setter.

3. **`NewMatchSheet` edit mode, opponent change is ignored by Firestore.**
   - The opponent chips stay enabled when editing. `FirestoreMatchRepository.updateMatch` (~l.167) strips `participantIds` because rules make them immutable.
   - Effect: the user changes the opponent, taps Update, sees success, and the opponent is unchanged. The `participants` score array also now disagrees with `participantIds`.
   - Fix: when `editingMatch != nil`, disable the opponent section and show a lock row like `gameLocked`. Offer delete and recreate as the way to change opponent.

4. **`FirestoreMatchRepository.createMatch` (l.46-53): a coordinator failure looks like a failed save but the match is already written.**
   - `setData` succeeds, then `try await tournamentMatchCoordinator.updateTournamentOnMatchChange` can throw (permissions, offline, or the tournament doc failing to decode).
   - Effect: `createMatch` throws, the sheet shows "Couldn't save", the user taps Save again, and a duplicate match is created. The same applies to `updateMatch` (l.173).
   - Fix: wrap the recompute in `do/catch`, log it and return the id, treating recompute as best-effort and repairable on the next load. Alternatively return success plus a warning.

5. **`Core/Services/TournamentMatchCoordinator.swift:~28`: editing a match away from a counted result never un-covers the game.**
   - The guard `TournamentEngine.isCountedResult(match.result)` returns nil before the recompute. Changing a tournament match from Win to Draw or Progress, changing its game, or changing its round leaves `coveredGameIds` and `status` stale in Firestore.
   - The in-memory engine path does not have this limitation (`-runCrossFlowCheck` passes), so the demo hides it.
   - Fix: drop `isCountedResult` from the guard. Always recompute when `tournamentId` and `round` exist. Also recompute the previous round or tournament when they changed on edit.

6. **`Core/Services/TournamentMatchCoordinator.swift:~118`: `transaction.setData(tournamentData, ...)` replaces the whole tournament doc, without merge.**
   - It rewrites the doc from a hand-written decode and encode. Any field not in `encodeTournament`, including future fields and `startedAt` when it is nil, is dropped.
   - Fix: use `transaction.updateData(["coveredGameIds":…, "status":…, "completedAt":…, "history":…])`, or `setData(..., merge: true)`. Also confirm the rules allow exactly those fields for non-creator participants.

## Should fix

7. **Cross-flow: the Tournaments tab does not refresh when a match changes.**
   - Only Home, Games, Game detail and Matches observe `.matchesDidChange`. `TournamentsView` and its detail do not (`TournamentDetailView` reloads only on sheet dismiss).
   - Effect: deleting or editing a tournament match from Match detail leaves the progress bar, card, "completed" badge and scoreboard stale until the user pulls to refresh or re-enters the tab.
   - Fix: add `.onReceive(NotificationCenter.default.publisher(for: .matchesDidChange)) { _ in Task { await viewModel.loadTournaments(for: uid) } }` in `TournamentsView`, and `reloadMatches()` in `TournamentDetailView`.

8. **`TournamentDetailView` Log Match opens the generic 1v1 sheet.**
   - The opponent defaults to the most recent rival or the first friend, not a tournament participant. `NewMatchSheet` is not told the participant set, so a friend outside the tournament can be picked.
   - Effect: the match is counted toward the tournament via `tournamentId` even though that friend is not in it. Rules or the coordinator may reject it, or it silently counts.
   - Fix: add an `allowedOpponentIds: Set<String>?` parameter. When it is set, filter `friends` to it and default to the first participant who is not me. For 3+ player tournaments, add a picker.

9. **`GameDetailView` history rows (`MatchSummaryRow`) are not tappable.**
   - A match logged from a game cannot be opened, edited or deleted from there. The user must go Home → See all → find it.
   - Fix: wrap the rows in `NavigationLink(destination: MatchDetailView(match:environment:friends:))`. Add a chevron and `.buttonStyle(.plain)`.

10. **`TournamentDetailView.gamesSection` (~l.205): `.accessibilityElement(children: .combine)` wraps a row that contains the "Log Match" Button.**
    - VoiceOver can drop the button as a separate activatable control, so a VoiceOver user may not be able to log from the checklist.
    - Fix: use `.accessibilityElement(children: .contain)`, or `.combine` on the title and status only and keep the Button outside. Alternatively, add `.accessibilityAction(named: "Log match")`.

11. **Brand coherence: no accent color is defined.**
    - `Assets.xcassets/AccentColor.colorset` has no color entry, so every `.borderedProminent`, `Color.accentColor` tint, selected chip, Home rival-card gradient and tab tint is **system blue**. Onboarding is violet to magenta (`Brand.accent`).
    - Effect: the app looks like two different products after onboarding finishes. This is the biggest premium-feel gap.
    - Fix: set AccentColor to `Brand.violet` (light and dark variants). Reuse `Brand.accent` for the hero cards and primary CTAs, or add a `.pill` style for the Home Rematch button and the New Match Save button.

12. **Avatar color mismatch between onboarding and the app.**
    - `Brand.InitialsAvatar` picks its gradient from a unicode sum of the **name** over `Brand.avatarPairs`. `AvatarView` picks from an FNV hash of the **id** over a different 8-pair palette.
    - Effect: the user's avatar changes color when onboarding ends, and demo friends do too.
    - Fix: make `InitialsAvatar` a thin wrapper over `AvatarView`'s palette, or delete it and use `AvatarView(name:id:)` in onboarding.

13. **Inconsistent name fallbacks for the same person.**
    - "Player" (`TournamentDetailView.swift:433`), "Friend" (Game detail l.180/187, `CreateTournamentView.swift:48`, `NewMatchSheet.swift:324`), "Unknown" (`CreateTournamentView.swift:342`), "opponent" (`MatchRow`).
    - Fix: one `User.displayNameOrFallback`, or a shared `UserDirectory.name(for:)`, used everywhere. Use "Former player" for deleted users.

14. **`HomeView.MatchRow` accessibility label reads "Just now ago".**
    - `"Match: …, \(timeAgo(...)) ago"` with the "Just now" string.
    - Fix: use `match.playedAt.formatted(.relative(presentation: .named))` for both the visual and spoken text. It is already used in Games, and it replaces the hand-rolled `timeAgo`, which also shows "7w" and "52w" forever.

15. **`NewMatchSheet` swipe-down dismissal loses data and leaks.**
    - There is no `.interactiveDismissDisabled`. A swipe discards the draft. A swipe mid-upload abandons uploads after the match exists, so media is never attached. `mediaDraft.discardFiles()` runs only on the Cancel button, so temp files leak.
    - Fix: `.interactiveDismissDisabled(isSaving || uploads.isUploading || hasDraftChanges)`. Show a confirmation dialog on Cancel when dirty. Call `discardFiles()` in `.onDisappear` when `savedMatch == nil`.

16. **`NewMatchSheet` "Add new game…" always creates `.video`.**
    - `getOrCreateGame(kind: .video, …)` has no board option, so board games added here get the wrong kind and cover. Fix: add a kind picker to the alert, or reuse `AddGameView`.

17. **`NewMatchSheet` scores and winner can contradict.**
    - With "Add score" on, 3–10 and winner = the 3 side saves silently. Fix: auto-select the winner when the scores differ (`onChange` of the scores), or show a footer warning on mismatch and require confirmation.

18. **`NewMatchSheet` empty-friends state is a dead end.**
    - A `ContentUnavailableView` inside a Form row says "Add a friend from Me > Friends", with no button. Save is disabled with no visible reason (only `accessibilityHint`).
    - Fix: add a "Find friends" action that dismisses and opens Friends, and a visible footer under the Save button stating why it is disabled.

19. **Home streak (`HomeView.streakCount`).**
    - Coop matches with the rival are included and count as "not a win", so a co-op win breaks a versus win streak. `streak == 0` with a first match that is neither side's win stays 0 and continues scanning.
    - Fix: filter `mode == .versus` and `result.type == .win` before the loop, and treat draws as a break. Reuse `StreakStats` (Core/Services/Stats), which exists and has tests, instead of a second implementation. The same goes for the head-to-head record: `HeadToHeadStats` exists, and Home re-implements it.

20. **Theme tokens: Games hard-codes light-only colors.**
    - `GamesTheme.success`, `error`, `successBackground` and `errorBackground` (l.38-41) are fixed RGB. The background tints are pale and unused-for-dark. The green and red on `secondarySystemGroupedBackground` in dark mode are low-contrast (the red especially).
    - Fix: use `Color.green`/`Color.red` (system-adaptive) or asset-catalog colors with a dark variant, and move them into `Theme`.
    - The same file also carries `GamesTheme.cardStyle` and `rematchCard()` as parallel card helpers. Delete them in favour of `cardStyle()`.

21. **Me tab (`ProfileView`) is thin and `.refreshable { loadUser() }` returns instantly.**
    - `loadUser()` starts an unstructured `Task` and returns, so the spinner closes at once and the refresh looks broken. Make it `async` and `await` it.
    - There is no entry point to "My Matches" (only Home → See all) and no personal stats summary. Add a stats header (record, win %, streak) and a Matches row.
    - "Sign Out" uses a `.confirmationDialog` without `titleVisibility: .visible`, so the title is hidden. Delete Account uses `.visible`, so the two are inconsistent.

22. **Header handling on Home.** `HomeView` hides the nav bar and draws "Home" as a plain `Text(.largeTitle)`.
    - It has no `.accessibilityAddTraits(.isHeader)` and loses scroll-collapse and large-title behavior that the other tabs (Games, Tournaments, Me) have. Fix: use `.navigationTitle("Home")` with a toolbar `+` button, as the other tabs do.
    - Section headers (`sectionHeader`) lack `.isHeader` too. Only 6 `.isHeader` uses exist app-wide.

## Polish (highest impact first)

23. **One hero treatment.** Bring Brand's gradient into the in-app hero cards (Home rival card, Tournament complete card, Game detail stats) and the primary buttons, so onboarding and the app match. Today only onboarding has glow and capsule buttons; in-app buttons are stock `.borderedProminent` rectangles with different heights (50 pt in `PrimaryButtonStyle`, 50 and 28+ in Home/Game detail). `PrimaryButtonStyle` also nests a `.buttonStyle` inside `makeBody`, which does nothing, and is unused. Replace it with a single `PillButtonStyle` variant (or delete it).
24. **Haptics.** `Haptics.success()` and `Haptics.error()` use `UIImpactFeedbackGenerator` (success is a light tap, error a medium tap), not `UINotificationFeedbackGenerator`. Prefer `.sensoryFeedback(.success/.error)` everywhere, as the sheet and the tournament view already do. Add a streak-change haptic on Home (`sensoryFeedback(.impact, trigger: streak)`); there is a `.symbolEffect(.bounce)` but no haptic. The Home rematch button and Games add-to-library use ad-hoc `Haptics`.
25. **Home loading state** shows only a `ProgressView` in the matches section. The rival card is absent while loading, so the layout jumps when data arrives. Use `.redacted(reason: .placeholder)` skeletons for the rival card and feed. `loadContent()` sets `isLoading = true` on every refresh and notification, which flickers the section on each save.
26. **Match-saved transition.** After Save the sheet waits 250 ms and dismisses, and Home swaps instantly. Add `withAnimation(.snappy)` around the `matches` assignment in Home's `loadContent` and `.contentTransition(.numericText())` on the record. The record already has `.animation` on it. Consider a brief "Saved" confirmation.
27. **Duplicate loads.** `GameDetailView` reloads on `.matchesDidChange` and again in the sheet's `onDismiss`. `TournamentDetailView` and the Home sheet do the same. Pick one trigger; it costs real reads on Firestore.
28. **Dynamic Type.** Fixed-size fonts: Home score `.system(size: 44)` (has `minimumScaleFactor`, fine); the pill buttons are capped at `accessibility1` (deliberate, but 56 pt min with `lineLimit(2)` can clip at AX3+). Replace the fixed size with `@ScaledMetric`. Home `heroAvatar` is `frame(width: 80)`, which clips long names at AX sizes; make the width flexible.
29. **Reduce Motion.** `RootView` clears the animation transaction when Reduce Motion is on, which is good. But `GradientBackground` is `repeatForever` and is guarded only in `onAppear`, so turning Reduce Motion on while the view is on screen keeps the drift. Also `.symbolEffect` and `.sensoryFeedback` are not affected by the transaction override; consider `isActive:`.
30. **Dark mode (code).** Brand gradients are adaptive, but in-app `Color.yellow.opacity(0.15)` (tournament complete) and `Color.orange.opacity(0.18)` (streak chip) with `.orange` text on a tinted ground are low-contrast in light mode. Check `streakChip` for WCAG contrast.
31. **Corner radii and card styles.** Mostly 16 (`Radius.lg`) and 20 (hero), which is consistent. Still hard-coded: `MatchRow` uses `16` and `padding(16)`, and tournament and Games rows use raw `12/16/8` literals instead of `Spacing`. Sweep `padding(16)`, `spacing: 12` and `cornerRadius: 16` into tokens; MatchRow and tournament detail are the biggest offenders.
32. **Tab bar.** "New Match" as a fake tab (`EmptyView` tag 2 plus a selection bounce) shows a selected-flash and breaks the iOS 26 floating tab bar; VoiceOver reads it as an empty tab. Consider a real `Tab(role: .search)`-style action on iOS 26 or a toolbar/FAB, and `withAnimation(.snappy)` on the bounce-back is pointless since the state resets immediately.
33. **Match logged from Games or Tournaments** opens the full Form even though the game, and sometimes the opponent, are known. Offer a compact "quick log" detent (`.presentationDetents([.medium, .large])`) that shows the winner picker first.
34. **Create Tournament** requires "at least 1 friend" and defaults to the first friend. If the user has none, the CTA gives no path to add one; link to Friends from there.
35. **Force unwrap / cast risks.** `FirestoreTournamentRepository.swift:20` (`dataWithId["id"] as! String`) is safe in practice but needless, so use the `id` local. `:112` `document!` is guarded by `document?.data()`, safe but ugly. No crash risks found in the views (no array-index or nil-title crashes found; nil `gameTitle` falls back to "Casual match").
36. **Concurrency.** `InMemory*Repository` classes mutate dictionaries with no isolation while `HomeView` runs `withTaskGroup` reads in parallel. It is debug/demo only but can crash under strict checking; mark them `actor` or `@MainActor`. `AppEnvironment` is an `ObservableObject` with `@Published` repository properties that never change; make them `let` to avoid whole-app re-renders (each `@EnvironmentObject` consumer re-renders on any `@Published` change, such as `needsOnboarding`).
37. **Onboarding gate.** `RootView.task(id: isSignedIn)` calls `getUser` with `try?`. A network failure is treated as "not onboarded", which sends an already-onboarded user back through onboarding. Fix: distinguish `nil` (no profile) from a thrown error, and show a retry screen on error. There is also a blank `Group` while this check runs: show a launch/loading view instead of the flash of onboarding.

## Security / data (my slice)
- `FirestoreMatchRepository.updateMatch` already strips `participantIds`, which is correct. I found no client path that writes to another user's data.
- The coordinator writes tournament docs on behalf of any participant (`setData` of the whole doc, #6). Make sure the rules restrict non-creators to the progress fields (coveredGameIds, status, completedAt, history, round), otherwise a participant can rewrite title, participants and games. HANDOFF says the narrow exception is tested; the whole-doc `setData` is wider than what the exception expects, so re-run the emulator suite against it.
- A match with `tournamentId` pointing to a tournament the writer is not in: check that the rules reject it (#8).

## Top 10 priority
1. Tournaments view model rebuilt in `TabNavigationView.body` (#1).
2. Co-op edit resets the result (#2).
3. Coordinator: edit away from a counted result never un-covers a game (#5), and whole-doc `setData` (#6).
4. `createMatch` throws after the match is written, causing duplicates (#4).
5. Define the AccentColor and carry the Brand gradient into in-app heroes and buttons (#11, #23).
6. Tournaments tab and detail do not refresh on `.matchesDidChange` (#7).
7. Tournament Log Match can pick a non-participant opponent (#8).
8. Edit opponent change is silently ignored (#3).
9. Game history rows are not tappable, so matches cannot be edited or deleted there (#9), and Log Match is not reachable for VoiceOver (#10).
10. Onboarding gate treats a network error as not onboarded (#37), plus the sheet dismiss and draft loss (#15).

**Verdict: SHIP AFTER FIXES.** The build is clean and the in-memory cross-flow logic is sound. Items 1–9 are real data-correctness or state bugs, and the app looks like two different products before and after onboarding. Visuals were not seen on screen in this review (simulator unavailable); re-check on a device or a clean simulator after the fixes.
