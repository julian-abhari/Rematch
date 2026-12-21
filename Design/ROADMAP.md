# Roadmap & Decisions

Goal: usable by the couple ASAP (long distance is starting). Ship a thin vertical slice first, then layer features.

## Milestones

### M0 — Skeleton
- Xcode project, SPM Firebase, `GoogleService-Info.plist`
- Repository protocols + in-memory implementations
- Tab shell with placeholder screens

### M1 — Account + friends
- Firebase Auth (Apple + email)
- User-tag claim, friend search, request/accept, `friendIds` mirroring
- Emoji avatar placeholder

### M2 — Matches (the paper-tally replacement) ⭐ first TestFlight
- New Match sheet (participants, result, scores, description, date)
- Home rival header + my matches, Match Detail
- Security rules + emulator tests for matches
- Offline + sync verified between two real devices

### M3 — Games
- Global catalog with get-or-create and typeahead
- My Games (library ∪ games from matches), my private house rules, cover photo
- Game detail with per-game record

### M4 — Media
- Photo/video attach, upload progress, thumbnails, viewer, Storage rules

### M5 — Tournaments
- Create, start, checklist, auto-complete, scoreboard
- Recurring rounds and history
- Local notification reminders

### M6 — Co-op
- Co-op results and Progress entries in the match form
- Team record, progress bar on game detail

### M7 — Friends feed
- Home Friends section (`array-contains-any` + client-side "not mine" filter)
- Friend-of-participant read rules + tests

### M8 — Avatars + full onboarding
- Real layered dino art (Julian is making it), avatar builder, demo match + demo tournament

### M9 — Polish
- Haptics, confetti, empty states, accessibility pass, App Store assets

> Avatars/onboarding come late on purpose. M2 is what they actually need first.

## Decisions made
| Decision | Choice |
|---|---|
| App name | **Rematch** (available on the App Store) |
| Data ownership | `participantIds` on matches and tournaments; any participant reads/edits; friends of participants read |
| Games | **Global catalog**, anyone can add; house rules private per user at `users/{uid}/games/{gameId}` |
| Matches counting toward a tournament | Toggle when the game is in an ongoing tournament I'm in, default on |
| Recurring tournaments | Reset after completion as a new round |
| Reminders | Local notifications on each device in v1; push later |
| Avatar art | Emoji placeholders now; Julian creates the art |
| Co-op | Result type per match (win/loss) plus **Progress** entry in the same match form |

## Locked decisions (v1 scope)
| Topic | Decision |
|---|---|
| Game modes | One mode per catalog game (versus or co-op) |
| Catalog edits | Creator only can edit title/cover |
| Tournament game list | Locked after the tournament starts |
| Tournament draws | Tie shown as "Draw — rematch?" |
| Friends-of-friends visibility | Visible by default; privacy toggle added after v1 |
| Adding participants | Only me + my friends can be added to a match or tournament |

## To settle when we get there
| Item | Needed by |
|---|---|
| TestFlight (needs paid Apple Developer account) vs. personal build for the couple | M2 |
| Bundle ID and Firebase project naming, e.g. `com.<you>.rematch` | M0 |
| Firebase plan: Spark for v1; push/Cloud Functions need Blaze | M9+ |

## Risks
- **Security rules complexity:** friends-of-participants reads and participant edits are the riskiest part. Write emulator tests early (M2, M7).
- **Catalog mess:** duplicates and junk titles. Mitigated by slug ids, typeahead, creator-only edits; add a merge tool if needed.
- **Friend mirroring lag:** requester's `friendIds` updates on next launch in v1. A Cloud Function fixes this later.
- **Media cost/size:** cap video length, transcode, warn on size.
- **User-tag privacy:** exact match only (no prefix search) so strangers can't enumerate users.
- **App Review:** Sign in with Apple required with any third-party login; in-app account deletion; UGC (photos/video) needs a way to remove content, low risk with friends-only.

## Suggested first prompt for Claude Code
> Read CLAUDE.md and all files in docs/. Do M0 and M1: create the Xcode project structure, repository protocols with in-memory implementations, and the Firebase Auth + user-tag + friend request + `friendIds` flow. Stop after M1 and summarize what to test on two devices.
