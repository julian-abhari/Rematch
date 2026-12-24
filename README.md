# Rematch

A scorekeeper for the games you keep playing with the same people: head-to-head records and streaks, co-op progress, weekly game nights. SwiftUI (iOS 17+) on Firebase. Built for family.

This is the only doc. It is written for whoever (person or orchestrator agent) maintains the app next. When in doubt, the code wins.

## Basics
- Bundle ID `com.julian-abhari.rematch`, Firebase project `rematch-8ea49`, repo `julian-abhari/Rematch`, branch `main`.
- `Rematch/GoogleService-Info.plist` is **not in git** and must never be. Copy it into any new clone or worktree. An old, rotated (dead) key is still in history from `cce49e8`.
- Sign-in: Apple and email/password. Firestore offline persistence is on (no SwiftData).

## Layout
- `Rematch/Features/<Area>/`: Onboarding, Home, Games, Matches, Tournaments, Friends, Profile, Avatar. Tabs: Home, Games, + (new match), Tournaments, Me.
- `Rematch/Core/`: `Models`, `Repositories` (a protocol plus `Firestore*` and `InMemory*` for each), `Services`, `Components`, `Design` (`Brand.swift`: violet to magenta).
- Views never touch Firebase. Everything goes through `AppEnvironment`.
- `Tools/` logic tests and the database check, `firebase-tests/` rules tests, `firestore.rules`, `storage.rules`, `firestore.indexes.json`.
- The Xcode project uses synchronized folders: adding or deleting a file needs no project edit.

## Data
- `users/{uid}`: displayName, userTag, avatar, friendIds, onboardingComplete, optional `role`.
- `users/{uid}/games/{gameId}`: my library entry (houseRules, favorite, hidden). `hidden` = removed from My Games.
- `usernames/{tag}` (uniqueness lock), `friendRequests/{from_to}`.
- `games/{gameId}`: public catalog. Id is the title slug (`catan`); it does not change on rename.
- `matches/{id}`: participantIds, `visibleTo` (feed audience, set at write time), result, media, optional tournament and round.
- `tournaments/{id}`: games, covered games, status, recurrence, round, history.
- Storage: `games/{id}/cover.jpg`, `matches/{id}/...`.
- My Games = library entries plus games in my matches, minus hidden ones.
- Avatar = a hand-drawn dino (`DinoCatalog.swift`, one square transparent SVG each in `Assets.xcassets/Dinos/`; set `headX`/`headY` so hats land right), up to 6 emoji wearables, a background and black or white lines. Append to the backgrounds list, never reorder it.

## Permissions (enforced by the rules)
- Any signed-in user can edit any game and replace its cover.
- Only admins delete public games and covers. Admin = `role: "admin"` on the user document, **set by hand in the Firebase console**. Users cannot write `role`.
- Library entries: only the owner reads, writes or deletes.
- Matches and tournaments: participants write; the feed audience can read.
- Sign-up is open to anyone, so treat "signed in" as "any stranger".

## Commands
```
xcodebuild -project Rematch.xcodeproj -scheme Rematch -destination 'generic/platform=iOS Simulator' build
Tools/run-engine-tests.sh
Tools/run-auth-tests.sh
Tools/run-avatar-tests.sh
Tools/run-backend-selfcheck.sh        # real repositories against emulators; needs the plist
(cd firebase-tests && npm ci)         # once
firebase emulators:exec --project demo-no-project --only firestore,storage "cd firebase-tests && npx jest --runInBand"
firebase deploy --only firestore:rules,firestore:indexes,storage --project rematch-8ea49
```
- Storage rules read Firestore and need the role `roles/firebaserules.firestoreServiceAgent` on `service-515152159417@gcp-sa-firebasestorage.iam.gserviceaccount.com` (granted). The Firebase CLI will not offer it again for unchanged rules.
- A new sorted query needs: an index if compound, an entry in `BackendSelfCheck` and a bumped `EXPECTED_ORDER_CALL_SITES` in the check script.
- Debug-only launch arguments: `-useInMemory` (demo data, no Firebase), `-signedOut`, `-onboardingStep n`, `-openTab n`, `-openNewMatch`, `-openTournament <id>`, `-appearance light|dark`, `-avatarDressed`, `-admin`, `-runGamesSelfCheck`, `-runBackendSelfCheck`.

## Rules for maintainers
- Commits are authored only by Julian Abhari, with no co-author or AI attribution lines.
- Before pushing: no tracked secrets (`git ls-files | grep -iE "GoogleService|\.env|\.p8|\.pem|serviceAccount"`), no key patterns in the diff.
- Never loosen security rules unless the owner asks. Every rules change needs an allow test and a deny test.
- Deploy and merge when the owner says so.
- Verify agent claims yourself: build, run the tests, read the rules diff.
- One simulator per agent, deleted afterward. Don't touch ones you didn't create.

## Orchestrating (Orca)
Builders were Sonnet, smoke tests Haiku, opencode for review only (it was unreliable at building). Give each concurrent agent its own worktree, emulator ports and simulator; copy the plist in. The failure modes seen: claiming done on a broken build, weakening rules, not committing. See `orca orchestration --help`.

## Not yet verified on real hardware
- Sign in with Apple on a device, sync between two phones, photo/video upload (including HEIC).
- Game Edit, Delete and Remove from My Games have not been tapped through on screen.
- Dragging, pinching and rotating avatar wearables; VoiceOver.

## Known gaps
- An ex-friend keeps seeing matches logged while you were friends.
- A replaced cover can look old on other phones for up to 30 days (image cache).
- Past matches keep the old title after a game is renamed.
- Quitting at the avatar step of onboarding skips it (Me > Edit avatar).
- All signed-in users can read user profiles, including friendIds. Split this before any public launch.
