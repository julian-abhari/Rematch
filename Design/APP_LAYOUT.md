# App Layout

## Navigation
Tab bar, 5 slots with a center action:

```
[ Home ] [ Games ] [ + Match ] [ Tournaments ] [ Me ]
```

- `+ Match` opens the New Match sheet from anywhere
- Flow above the tabs: `Launch → Auth → Onboarding (once) → Tabs`

## Screens

### Home
Purpose: open the app, see who's winning, see what friends are up to.
- **Rival header:** my avatar vs. the selected friend's avatar, big head-to-head score, current streak. Friend chips at the top switch the rival if I have several friends.
- **Co-op row** under the header (if any co-op matches with that friend): "Team record 8–4"
- **Ongoing tournament card** (progress "2/5 games") if any
- **My recent matches** (last ~10) → Match Detail
- **Friends section:** matches and tournaments among my friends that I'm not in, newest first, with "See all". Rows read "Shawn beat Alex at Catan". A match I'm in never appears here.
- Empty states: no matches ("No matches yet — someone's about to go extinct"), no friends yet (Add friend button)

```
┌──────────────────────────┐
│ (Shawn)(Alex)(+)         │  friend chips
│  (Rex)  14  –  11  (Ptera)│
│  You    streak W3    Sam  │
│  Team record 8–4         │
├──────────────────────────┤
│ ▶ Friday Showdown  2/5   │
├──────────────────────────┤
│ My matches               │
│ Chess  Rex beats Ptera   │
│ "total extinction"   2d  │
├──────────────────────────┤
│ Friends            See all│
│ Shawn beat Alex · Catan  │
└──────────────────────────┘
```

### Games (tab)
- **My Games:** grid/list with cover, title, mode badge (Versus / Co-op), my record. Includes games I added and games from my matches.
- Search bar searches the **whole catalog**; tapping a result adds it to My Games
- "+" → Add Game (typeahead first; "Add new" if nothing fits)
- **Add Game:** title (required), kind (video/board), mode (versus/co-op), cover photo (optional)
- **Game Detail:**
  - Header: cover, title, kind/mode badges
  - **My house rules** (editable, private to me)
  - Versus: my record vs. each friend, match list, "Log match"
  - Co-op: team record, progress bar from latest progress entry, progress/session list, "Log session" and "Log progress"

### New Match (sheet)
1. Participants (me + pick friends; default: current rival)
2. Game (typeahead over catalog + "Add new"; optional)
3. Result — adapts to mode:
   - Versus: Win (pick winner) / Draw
   - Co-op: We won / We lost / Progress
4. Scores (optional; one per participant, or one team score for co-op)
5. If Progress: percent or label ("Chapter 5 of 14")
6. Description
7. Media (photo/video from library or camera)
8. Tournament toggle (only when the game is in an ongoing tournament I'm in; default on)
9. Date (default now)
10. Save — optimistic; media uploads in background with progress

### Match Detail
- Avatars with result-based expressions (winner smug, loser shocked, draw determined, co-op win both happy, co-op loss both sad)
- Game, score, description, media viewer, date, tournament chip
- Edit / delete (any participant)
- Viewing a friends' match: read-only

### Tournaments (tab)
- Segments: **Upcoming · Ongoing · Completed**
- Card: title, next date, repeat badge, game progress bar, round number if recurring
- **Create Tournament:** title, participants (friends), games (catalog picker + add new), date (optional), repeat (None/Daily/Weekly/Monthly), reminder time
- **Tournament Detail:** game checklist (✓ when a counted match exists), scoreboard, Start button (upcoming), matches, round history for recurring, "Log match" shortcut per game
- Completed: winner banner and final tally

### Me (tab)
- Avatar + user-tag (copyable), edit avatar
- **Friends:** list, incoming/outgoing requests, **Add friend** (search by user-tag)
- Lifetime stats
- Settings: notifications, sign out, delete account

## Reusable components
`DinoAvatarView`, `ScoreHeader`, `MatchRow`, `FriendMatchRow`, `GameCard`, `GamePicker` (typeahead), `TournamentCard`, `EmptyStateView`, `MediaThumb`

## States to design for every list
Empty, loading, error/offline banner, "syncing…" indicator for pending writes.

## Visual direction (starting point)
- Playful, warm, high contrast; chunky rounded type
- Dino illustrations carry the personality (emoji placeholders for now); UI chrome stays quiet
- Haptics on saving a match and on tournament completion (confetti)
