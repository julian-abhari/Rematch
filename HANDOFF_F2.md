# HANDOFF_F2 — Matches / Home / Friends / Profile / Design system

## Agent F2b Status (Dec 21, 2026)
**BUILD FIXED** - All build errors resolved and verified with xcodebuild:
- `Rematch/Features/Matches/MatchesView.swift:49` - Added `friends` parameter to MatchRow call
- `Rematch/Features/Matches/NewMatchSheet.swift:138,145` - Added `myUid` computed property
- `Rematch/Features/Matches/NewMatchSheet.swift:282` - Changed `.primaryStyle()` to `.buttonStyle(.borderedProminent)`
- `Rematch/Features/Matches/NewMatchSheet.swift:455` - Fixed DinoAvatarView parameter order in FriendChip
- `Rematch/Features/Matches/MatchesView.swift` - Wired up "Add" button to open NewMatchSheet sheet

**Build verification:** `xcodebuild -project Rematch.xcodeproj -scheme Rematch -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build -derivedDataPath /private/tmp/f2_dd` → **BUILD SUCCEEDED**

**Simulator launch:** App launches with `-useInMemory` flag (bundle ID: Julian-abhari.Rematch). Screenshot captured at `/private/tmp/claude-501/s/763745705787/scratchpad/reviews/shots_f2/launch.png`

## State of Previous Agent's Work (UNVERIFIED)
The following changes from the previous agent need verification:
- `Core/Design/Theme.swift` - Check if spacing/radius/CardStyle/PrimaryButtonStyle/Haptics exist
- `NewMatchSheet.swift` - Friend picker, winner buttons with REAL uids (not "me"/"friend")
- `RematchApp.swift` - Center New Match tab opens the sheet

## Remaining Tasks (from review_auth.md)
See `Design/reviews/review_auth.md` for full list. Priority items:
1. **Auth flow** - Verify RootView → OnboardingView → tabs works (signed out → Onboarding, signed in → tabs)
2. **New Match sheet** - Verify friend picker works, real uids stored, co-op/versus modes correct
3. **Home hero** - Compute rivalry card from real data (head-to-head, streak, team record)
4. **MatchDetailView** - Real edit/delete functionality (inject environment, participant-only actions)
5. **Friends/Profile polish** - Error surfacing, refresh after accept, resolve request senders
6. **Design system** - Verify Theme.swift exists and apply to screens
7. **Firestore decode** - Fix Timestamp/NSNumber decoding in FirestoreMatchRepository
8. **Listener leaks** - Remove snapshot listener leaks in observeMatches/observeFriends

## Known Issues (from review_auth.md, not yet fixed)
- AuthState not @Observable - sign-in/sign-out may not re-render root
- Home doesn't refresh after new match saved
- MatchRow treats `participantIds.first` as "me" instead of current uid
- FirestoreMatchRepository decode issues with Timestamp types
- Listener leaks in snapshot observers


## Task list (the original spec; do it in this order)
See the full spec below.
You are Agent F2 (MATCHES, HOME, FRIENDS, PROFILE, DESIGN SYSTEM). Your worktree is branch julian-abhari/f2-matches. Handoff file: HANDOFF_F2.md. Review to implement: `Design/reviews/review_auth.md` — everything from "Flow-breaking" after the auth items already fixed (launch, RootView, AuthState, onboarding, createUser, friend rules/errors are DONE by the foundation phase; verify rather than redo), plus "Should fix", "Polish" and the top-10.
Priority order: (1) The app's MAIN LOOP must work end to end in `-useInMemory`: center "New Match" tab opens `NewMatchSheet` (intercept the tab selection, or a floating +), friend picker from the real friends list defaulting to the most recent rival, big tappable avatar winner buttons with REAL uids (never the strings "me"/"friend"), versus and co-op modes with correct result types, optional score stepper, `isSaving` guard against double taps, success haptic, sheet dismisses and Home refreshes; match creation uses an auto id (no `document("")`), `FirestoreMatchRepository` decodes Firestore `Timestamp` and NSNumber types correctly (prefer `doc.data(as:)`), `updateData` not merge for updates, server timestamps, omit empty progress keys. (2) Home as the HERO: real rivalry card from data (head-to-head, current streak with flame pill + `.symbolEffect`, team record, rival switcher chips), recent matches with real names/avatars (resolve users in a batch, no `uid.prefix(8)`), friends feed with real names, reload after save, error banner with retry, empty state with the dino. Compute "me" from the current uid everywhere (MatchDetailView treats `participantIds.first` as me: fix). (3) `MatchDetailView`: real edit (reuse NewMatchSheet(editing:)) and delete (participants only, confirmation, calls repository, pops), hero layout (winner smug, loser shocked, big `3 – 1`). (4) `MatchesView`: reachable (from Home "See all"), filters actually filter, search. (5) Friends/Profile polish: swipe actions, `.refreshable`, request badge, dead Profile menu items wired or removed, copy-tag with confirmation haptic, delete-account re-auth order. (6) Firestore listeners: remove leaks (`continuation.onTermination = { listener.remove() }`), surface errors. (7) DESIGN SYSTEM: you OWN `Rematch/Core/Design/` — create `Theme.swift` (spacing scale, radius, `CardStyle` modifier using `secondarySystemGroupedBackground` on `systemGroupedBackground`, `PrimaryButtonStyle` 50pt, `Haptics` helpers) and apply it to your screens; other agents will adopt it after merge, so keep the API small and documented at the top of the file. (8) Accessibility + Dynamic Type + 44pt targets; previews with seeded in-memory data.
Do NOT edit Games/Tournaments feature folders or their repositories.

---
## UPDATE from orchestrator (F2b done at ~65%) — you are Agent F3. Read this first.
VERIFIED by orchestrator: BUILD SUCCEEDED at 8dfcf3b; rules untouched. F2b only fixed the build errors; everything under "Remaining Tasks" above is STILL OPEN and nothing in it is verified at runtime. You own: Core/Design/*, Features/Matches, Home, Friends, Profile, Onboarding, RematchApp.swift, Match/Friend/User repositories. Other branches: g-games (Games/Media; has a `NewMatchSheet(environment:selectedGameId:selectedGameTitle:)` prefill init — please give YOUR NewMatchSheet the same optional parameters, backward compatible, so the merge is trivial) and t-tournaments (calls the sheet prefilled with a tournament id; also keep optional `tournamentId`/`tournamentRound` params).
Do in this order, committing after each and running xcodebuild before EVERY commit (use -derivedDataPath yours): 
1) Run the app with `-useInMemory` in the simulator and walk: onboarding -> tabs -> center tab opens NewMatchSheet -> pick friend -> pick result -> save -> Home and Matches update. Screenshot each to /private/tmp/claude-501/s/763745705787/scratchpad/reviews/shots_f3/ and LOOK. Fix what's broken. 
2) @Observable AuthState so root re-renders; RootView routing signed out -> Onboarding. 
3) Real winners (uids, not "me"/"friend"), MatchRow uses current uid. 
4) Fix Firestore decode (Timestamp), listener leaks. 
5) Home hero from real data; refresh after save. 
6) MatchDetailView edit/delete (participant only). 
7) Friends/Profile polish. 
8) Premium pass with Theme.swift (spacing, radius, haptics, Dynamic Type, dark mode, Reduce Motion, VoiceOver, previews). 
Emulator tests only if you touch rules (you shouldn't). Wrap up at ~65%.

---
## UPDATE from orchestrator (F3 lost its connection mid-edit) — you are Agent F4 (Sonnet builder). Read this first.
State at bdeda32: the tree has F3's UNFINISHED edits and the build is BROKEN: HomeView.swift:322 missing argument 'friends'; :409 Substring passed where String expected; :511 missing argument 'showNewMatchSheet'. Fix these FIRST (build must be green before anything else), then continue the F3 task list above from step 1 (walk the app in the simulator with -useInMemory; screenshots to /private/tmp/claude-501/s/763745705787/scratchpad/reviews/shots_f4/ and LOOK at them). Review the F3 diff (`git log -p 8dfcf3b..HEAD`) before building on it; revert anything wrong. Keep `NewMatchSheet(environment:selectedGameId:selectedGameTitle:)` optional prefill params plus optional `tournamentId`/`tournamentRound` (other branches call it). You own Core/Design/*. Don't edit Games/Tournaments folders. Run xcodebuild before EVERY commit; commit often; report the exact build line.

---
## F4 status (Dec 21, 2026)
DONE + verified by build and simulator screenshots (own sim device, `-useInMemory`, shots in .../reviews/shots_f4/):
- Build fixed (MatchRow/MatchDetailView/HomeView params; no stray `AppEnvironment`).
- Auth routing: `AppEnvironment.isSignedIn` / `needsOnboarding` are @Published; RootView gates on them; `refreshAuth()` called after sign-in/out; Firebase listener attached in non-in-memory mode. In-memory launches signed in as Alice (`-signedOut` to test onboarding).
- Tabs reduced to 5 per APP_LAYOUT (Home, Games, +, Tournaments, Me). Matches reachable via Home "My Matches > See all"; Friends via Me toolbar. `OptionalNavigationStack` added to Theme.swift; `MatchesView/FriendsView(embedded:)`.
- In-memory data fixes: friend repo keys used "_" separator (broke uids), users lookup by uid, match seed used wrong uid, added a Bob-vs-Charlie feed match.
- Home: rival card shows real h2h (2-1, W1) for default rival = most recent 1:1 opponent, rival chips, real names in rows/feed, "You beat Bob" text.
NOT verified (no UI-tap tooling available): New Match sheet flow end to end, MatchDetail edit/delete, Friends/Profile interactions, dark mode, Dynamic Type.
STILL OPEN: Firestore Timestamp decode + listener leaks (step 4), MatchDetail edit/delete check (6), Friends/Profile polish (7), premium pass (8), MatchesView still uses old styling, GamesView/Tournaments share the sim-wide 'More' fix only via tab count.
NOTE: simulators are shared between agents; use your own device (`xcrun simctl create`) or installs clobber each other.

---
## F4 round 2 (Dec 21, 2026) — verified in simulator via DEBUG launch args
Launch args (DEBUG only, RematchApp.swift `DebugLaunch`): `-openNewMatch`, `-openMatchDetail`, `-openEditMatch`, `-openFriends`, `-openProfile`, `-openTab N`, `-appearance dark|light`, `-autoSave` (NewMatchSheet saves after 2s), `-autoDelete` (MatchDetail deletes after 2s), `-signedOut`. Use your OWN simulator device (shared sims get clobbered). Screens in shots_f4/.
- NewMatchSheet rewritten: friends via friendRepository, default = most recent rival, big avatar winner buttons with REAL uids, mode switch resets result, score stepper, bottom Save w/ isSaving guard, haptic, edit mode (`editing:`), prefill params `selectedGameId/selectedGameTitle/tournamentId/tournamentRound` kept. Posts `.matchesDidChange`; Home and MatchesView reload on it. Verified: autoSave -> Home went 2-1 -> 3-1, W2.
- MatchDetailView rewritten: hero `3 – 1`, participant-only ... menu (edit sheet prefilled, delete w/ confirmation). Verified edit prefill and delete (match disappeared, Home 3-1 -> 1-1).
- FirestoreMatchRepository: server timestamps on create, FieldValue.delete() for cleared optionals on update, participantIds never sent on update, listener removal on termination (observeMatches, observeFriendsFeed via ListenerBox); FirestoreFriendRepository.observeFriendRequests now removes listener. Decode already handled Timestamp/NSNumber manually. NOT run against emulator/real Firestore; rules untouched, emulator tests not run.
- Friends: segmented Friends/Requests/Add (no nested tab bar), request count, sender names, errors surfaced, refresh after accept/decline. Profile: grouped List, copy-tag w/ checkmark+haptic, dead Stats/Notifications rows removed. In-memory user repo now uses same cast as friend repo (Alice/Bob/Charlie).
- Dark mode + accessibility-extra-large checked for Home, Friends, Profile (screenshots). 
NOT verified: Reduce Motion, VoiceOver (labels added, not exercised), Matches tab filters/search UI, Friends request accept flow with a pending request (no seed pending requests), Games/Tournaments screens (other branches), real Firebase paths.
Open: delete-account order (Firestore cleanup happens before Auth delete; if re-auth required the data is already gone) — needs reauth-first design; MatchesView still old styling; HomeFriendMatchRow uses uid fallback "Someone" for non-friends (no batch user resolve).

---
## F4 round 3 (Dec 21, 2026)
Done + verified in simulator (own device, DEBUG launch args; shots in shots_f4/):
1. "Unknown Game": New Match now always has a game (prefill > last played > first of My Games), inline "Add new game…" (getOrCreateGame + addToLibrary), Save disabled without a game (edit mode exempt). Display fallback is "Casual match". Verified: saved match shows "Chess".
2. Home redesign: custom header (no nav-bar gap), rival hero card (gradient tint, monospaced numericText score, streak chip, "Rematch <name>" button opens NewMatchSheet(opponentId:) — new optional param), card feed rows with winner avatar and correct winner text (old code always said "p1 beat p2"), feed participants resolved via userRepository, ContentUnavailableView empty states, error banner with retry. Light + dark screenshots h_l/h_d, rematch.png.
3. Micro-interactions: numericText + snappy on score, pill selection animation, haptics (save success, selection, impact), refreshable. Reduce Motion: app-wide `.transaction` override in RootView (verified the flag reaches the app: `-showA11y` overlay printed RM:on after `defaults write com.apple.Accessibility ReduceMotionEnabled`); symbolEffect bounce is NOT suppressed.
4. MatchesView rewritten: .searchable (game/friend/note), data-derived game/result/tournament filters, loss semantics fixed (versus losses count), names resolved. Verified: Losses filter -> 1 match (dark), search "mario" -> 1 match. Accept friend request verified end-to-end: seeded pending request from Dana, `-autoAccept` -> badge cleared and Dana in Friends. Also fixed in-memory acceptFriendRequest (broken id parsing always threw).
5. Delete account: pre-check `authProvider.hasRecentSignIn` (aborts BEFORE touching data with "sign out and sign back in" message), then Firestore cleanup, then `deleteCurrentUser()` (maps requiresRecentLogin), then sign-out. New protocol members `hasRecentSignIn` / `deleteCurrentUser()` (T5's InMemoryAuthProvider changes will need a trivial merge). Verified in-memory: deleting returns to onboarding. Firebase path NOT exercised.
6. VoiceOver: labels/traits added on chips, winner buttons, rival card, rows, copy-tag, menu; NOT exercised with VoiceOver (cannot run it via simctl). 
Debug args added: -openMatches, -matchesFilter wins|losses|draws|progress, -matchesSearch <q>, -openRematch, -friendsTab requests|add, -autoAccept, -deleteAccount, -showA11y (all #if DEBUG).
Self-review vs integration (git diff --stat): changes outside my area are only (a) DinoTypes/DinoAvatarView `.neutral` expression added by an earlier F-agent WIP and used by my UI, (b) AuthProviding/AuthState/AppEnvironment auth hooks (isSignedIn/needsOnboarding/refreshAuth, deleteCurrentUser), (c) in-memory repositories' seeds (Alice/Bob/Charlie/Dana, friend/match fixes), (d) FirestoreFriendRepository listener removal. Games/Tournaments folders untouched; rules untouched.
Known gaps: friend request card layout is narrow/cramped; MatchDetail/NewMatchSheet not checked at accessibility sizes beyond AX-XL home; no unit/UI tests added.
