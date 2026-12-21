# PRD — Rematch

## Problem
A couple keeps a literal paper tally of who wins at every game they play. Going long distance breaks that. They need a shared, synced scoreboard that also tracks co-op progress and keeps playing together alive remotely.

## Users
- Primary: two people (brother + girlfriend). Both have the app, both log.
- Friends-first: anyone can have several friends, and matches/tournaments can include more than two participants (UI for 1:1 first).

## Core concepts
- **Game** — a video or board game in a **global catalog** (title required, kind, mode, cover photo). Anyone can browse it, add to it, and attach games to matches/tournaments.
- **My Games** — a personal view of the catalog: games I added plus any game from a match I'm in. Each has my **private house rules**.
- **Match** — one play result with participants. Optionally linked to a game and a tournament.
- **Tournament** — shared list of games with participants, optional date, optional daily/weekly/monthly reminder. Upcoming → Ongoing → Completed.
- **Friends feed** — matches among my friends that I'm not part of.

## Features (v1)

### 1. Account & sync
- Sign in with Apple and email+password (Firebase Auth)
- Data in Firestore, media in Storage; works offline and syncs on reconnect

**Accept:** a match logged on phone A appears on phone B within seconds online; logged offline, it appears after reconnect.

### 2. Onboarding (see `ONBOARDING.md`)
- Dino avatar (species, outfit, expression, color), unique user-tag
- Guided demo match and demo tournament (local only, not saved)
- Add a friend by user-tag

### 3. Create a match
- Participants: me + one or more friends
- Game: pick from the catalog or add new (optional)
- **Versus result:** win / draw, with optional scores per player (winner auto-suggested)
- **Co-op result:** we won / we lost (optional shared score), or **progress** (blurb + optional percent or "Chapter 5 of 14")
- Description text (e.g., "total extinction")
- Photo or video from camera roll or camera
- Date defaults to now
- If the game is in an ongoing tournament I'm in: toggle "Counts toward <tournament>" (default on)

**Accept:** minimum viable match = participants + result. Everything else optional.

### 4. Match history
- Feed of my matches, filterable by game, result, tournament
- Match detail: avatars with result-based expressions, score, description, media, edit/delete (any participant)

### 5. Games
- **Global catalog** with typeahead search; "Add new" only after existing suggestions are shown (see duplicates in `DATA_MODEL.md`)
- Add a game with title (required), kind (video/board), mode (versus/co-op), optional cover photo. I can add games without having played a match.
- **My house rules** per game, private to me
- Game detail: versus → my head-to-head record and match list; co-op → team record, latest progress bar, progress/sessions list
- Games from my matches appear in My Games automatically

### 6. Tournaments
- Create: title, participants, games from catalog, optional date, repeat (none/daily/weekly/monthly) + reminder time
- Start → Ongoing; auto-complete once every game has at least one counted match (win/draw/co-op win/loss; progress notes don't count)
- **Recurring:** after completion it resets to the next occurrence as a new round; past rounds kept in history
- Detail: game checklist, tournament scoreboard, matches, round history
- Reminders are local notifications on each participant's device

**Accept:** a tournament with 3 games shows 2/3 after two counted matches; the third completes it and shows the winner (or tie).

### 7. Friends
- Search by exact user-tag, send request, accept/decline
- **Friends section on Home:** matches (and tournaments) of my friends that I'm not part of. A match I'm in never appears here.
- Later: privacy toggle to hide my activity from friends-of-friends

## Non-goals (v1)
- Public discovery, leaderboards, chat
- Android / web
- Push notifications (local reminders only)
- Monetization

## Nice-to-haves (post-v1)
- Push when a friend logs a match with me (Cloud Function, Blaze plan)
- Year-end recap
- Streaks and badges
- Home Screen widget with current head-to-head
- "Play again" shortcut on Match Detail (new match, same opponent and game)
- Match confirmation / dispute flow
- Per-game Elo ratings
- Admin tool to merge duplicate catalog games

## Success looks like
- Both people log matches without the paper tally
- They check the head-to-head regularly while long distance
- They finish a recurring tournament
