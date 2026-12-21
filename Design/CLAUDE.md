# Rematch — Project Context

A friends-first iOS app for tracking who beats who in video games and board games, plus progress in co-op games. Built first for a couple going long distance who currently keep score on pen and paper. Players are dinosaur avatars.

## Read these first
- `docs/PRD.md` — features, scope, acceptance criteria
- `docs/APP_LAYOUT.md` — navigation and every screen
- `docs/DATA_MODEL.md` — Firestore/Storage schema, queries, security rules, Swift models
- `docs/ONBOARDING.md` — first-run flow, avatar spec, demo data
- `docs/ROADMAP.md` — build order, decisions, open questions

## Stack
- iOS 17+, Swift 5.9+, SwiftUI, `@Observable` (no Combine-heavy patterns)
- Firebase iOS SDK via SPM: Auth, Firestore, Storage (Messaging later)
- PhotosUI `PhotosPicker` for camera-roll photo/video
- Local notifications (`UNUserNotificationCenter`) for tournament reminders in v1
- No third-party UI libs

## Data model in one paragraph
Top-level collections: `users`, `usernames`, `friendRequests`, `games` (global catalog), `matches`, `tournaments`. Matches and tournaments have a `participantIds` array; participants read/write, friends of participants can read (friends feed). Games are global and shared by everyone. A user's private game data (house rules) lives at `users/{uid}/games/{gameId}`. "My Games" = my library docs ∪ games referenced by my matches. See `DATA_MODEL.md` before touching Firestore code.

## Architecture rules
- Feature folders: `Features/{Home,Games,Matches,Tournaments,Friends,Onboarding,Profile}`
- Views never touch Firebase directly. All data goes through repository protocols (`MatchRepository`, `GameRepository`, `TournamentRepository`, `FriendRepository`, `UserRepository`).
- Two implementations per repository: `Firestore*Repository` (real) and `InMemory*Repository` (demo/preview/tests). Onboarding demo data MUST use the in-memory one and never write to Firestore.
- Models are `Codable`, `Identifiable`; use `@DocumentID` for Firestore ids.
- Game creation is **get-or-create** by slug id in a transaction; the game picker always shows existing matches before offering "Add new".
- Firestore offline persistence stays on; UI must work (read + queue writes) with no connection.
- Stats (head-to-head, streaks, co-op team record) are derived on the client in v1. Do not store derived counters yet.
- Friends feed: query `array-contains-any` over `friendIds`, then drop matches the current user is in (client-side).

## Conventions
- One SwiftUI view per file, previews with in-memory data
- Dino avatar rendering lives in a single `DinoAvatarView(config:expression:size:)` — reuse it everywhere. Emoji placeholders until real art lands.
- Copy is playful but short; dino puns welcome, never at the cost of clarity
- US English

## Definition of done (any feature)
- Works offline and syncs on reconnect
- Has a SwiftUI preview using in-memory data
- Empty state, loading state, and error state handled
- VoiceOver labels on interactive elements; Dynamic Type doesn't break layout
- Security rules updated and covered by an emulator test if data access changed
