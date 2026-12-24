# Data Model

Design principles:
- **Matches and tournaments** carry a `participantIds` array. Participants read and write them. Friends of any participant can read them (friends feed).
- **Games** are a **global catalog** anyone can browse, add to, and attach to matches or tournaments. They're never owned by a pair.
- **Personal game data** (house rules, hidden/favorite) lives under the user: `users/{uid}/games/{gameId}`.
- All cross-user reads are authorized by array membership on the doc itself, with one extra read for the friends rule (`users/{me}.friendIds`).

## Firestore

```
users/{uid}
  displayName: string
  userTag: string                 // display casing
  userTagLower: string            // for lookups
  avatar: { dino?: string, accessories: [{ id, emoji, x, y, scale, rotation }] }   // see "Avatar" below
  friendIds: [uid]                // mirrored on both sides when a request is accepted
  onboardingComplete: bool
  createdAt: timestamp

  games/{gameId}                  // MY library entry for a global game
    houseRules: string?           // private to me
    addedAt: timestamp
    favorite: bool?
    hidden: bool?

usernames/{userTagLower}          // uniqueness lock
  uid: string

friendRequests/{fromUid_toUid}    // deterministic id → no duplicate requests
  fromUid, toUid: string
  status: "pending" | "accepted" | "declined"
  createdAt: timestamp

games/{gameId}                    // GLOBAL catalog. gameId = slug of title (see "Duplicates")
  title: string                   // required
  titleLower: string              // prefix search
  kind: "video" | "board"
  mode: "versus" | "coop"
  coverPhotoPath: string?         // Storage; any signed-in user may change it
  createdBy: uid
  createdAt: timestamp

matches/{matchId}
  participantIds: [uid]           // queryable mirror of participants[].uid
  participants: [{ uid, score: number? }]
  gameId: string?                 // global game
  gameTitle: string?              // snapshot
  mode: "versus" | "coop"
  result: {
    type: "win" | "draw" | "coopWin" | "coopLoss" | "progress",
    winnerUids: [uid]?            // for "win" (supports groups/ties)
    progressPercent: int?         // for "progress"
    progressLabel: string?        // e.g. "Chapter 5 of 14"
  }
  description: string?            // "total extinction"
  media: [{ type: "photo"|"video", path, thumbPath? }]
  tournamentId: string?
  tournamentRound: int?
  playedAt: timestamp
  createdBy: uid
  createdAt, updatedAt: timestamp

tournaments/{tournamentId}
  participantIds: [uid]
  title: string
  gameIds: [string]               // global game ids; locked once started (v1)
  coveredGameIds: [string]        // games with ≥1 counted match this round
  status: "upcoming" | "ongoing" | "completed"
  scheduledDate: timestamp?
  recurrence: "none" | "daily" | "weekly" | "monthly"
  reminderTime: { hour, minute }?
  round: int                      // starts at 1; increments on recurring reset
  history: [{ round, completedAt, winnerUids }]
  startedAt, completedAt: timestamp?
  createdBy: uid
  createdAt: timestamp
```

### Games list ("My Games")
Shown list = union of:
1. my `users/{me}/games/*` library docs (games I added or customized), and
2. games referenced by `gameId` on any match I'm a participant in.

No cross-user writes are needed. When I first edit house rules on a game I only know from a match, the client creates my own `users/{me}/games/{gameId}` doc.

### Duplicates in the global catalog
- **Deterministic id:** `gameId = slug(title)` (lowercased, punctuation stripped, spaces → `-`). Creating "Mario Kart" twice hits the same doc, so create is "get-or-create" in a transaction.
- **Typeahead before create:** the picker queries `titleLower` by prefix and shows existing matches first. "Add new" only appears after the user passes on the suggestions.
- **Near-duplicates** ("Mario Kart" vs "Mario Kart 8 Deluxe") are legitimately different slugs; the picker suggestions are the guard. Accept some mess at this scale.
- **Different games with the same title** are rare; resolved by a suffix (`catan-board`, `catan-video`) via the `kind` field when a collision has a different kind.
- Future: admin merge tool (re-point `gameId` on matches) if mess accumulates.

## Storage paths
```
games/{gameId}/cover.jpg                        // global; any signed-in user may replace it
matches/{matchId}/{mediaId}.{jpg|mp4}
matches/{matchId}/{mediaId}_thumb.jpg
```
- Downscale photos to ~2048px longest edge, JPEG ~0.8
- Videos: cap at 60 seconds, export 720p via `AVAssetExportSession`

## Key flows

**Claim user-tag** — transaction: read `usernames/{lower}`; if absent, write it and `users/{uid}` together. Otherwise "taken".

**Add friend** — look up `usernames/{lower}` → uid; create `friendRequests/{me_them}`. On accept, the accepter appends to their own `friendIds` and marks the request accepted; the requester's client mirrors the accept into its own `friendIds` on next launch (v1). A Cloud Function can do both sides instantly later.

**Create match** — participants must be me + my friends. Write the match; if it has a `tournamentId`, update the tournament in the same transaction (below).

**Tournament completion** — saving a match with `tournamentId` (transaction): if its result is `win`/`draw`/`coopWin`/`coopLoss` (not `progress`), add `gameId` to `coveredGameIds`. If tournament is `ongoing` and `coveredGameIds ⊇ gameIds` → `status = completed`, `completedAt = now`, push `{round, completedAt, winnerUids}` to `history`. Recompute on match edit/delete.

**Recurring tournaments** — after completion, a recurring tournament re-arms: `status = upcoming`, `round += 1`, `coveredGameIds = []`, `scheduledDate` = next occurrence. Matches keep `tournamentRound`, so each round's tally is a filter on `(tournamentId, tournamentRound)`.

**Reminders** — every participant's device listens to its tournaments and schedules local notifications from `recurrence` + `reminderTime` / `scheduledDate`. Cancel/reschedule on change.

## Queries
| Screen | Query |
|---|---|
| My matches / head-to-head | `matches where participantIds array-contains me, orderBy playedAt desc` (filter to a friend client-side) |
| Friends feed | `matches where participantIds array-contains-any [friendIds…≤30], orderBy playedAt desc`; **drop any match where I'm a participant client-side**; chunk if >30 friends |
| My tournaments | `tournaments where participantIds array-contains me` |
| Game picker | `games where titleLower >= q and < q+\uf8ff` |
| My Games | library docs ∪ gameIds from my matches (client union) |

Note: `array-contains-any` and `array-contains` can't be combined, which is why the "not mine" filter is client-side.

## Derived stats (client-side, v1)
- Head-to-head: `result.type == win`, count `winnerUids` per uid across matches containing both players; draws separate
- Streaks: consecutive most-recent wins
- Per-game record: group by `gameId`
- **Co-op team record:** `coopWin` vs `coopLoss` count, shown separately from head-to-head
- Tournament tally: filter by `(tournamentId, tournamentRound)`

## Security rules (sketch)
```
rules_version = '2';
service cloud.firestore {
  match /databases/{db}/documents {
    function signedIn() { return request.auth != null; }
    function me() { return get(/databases/$(db)/documents/users/$(request.auth.uid)).data; }
    function isParticipant(d) { return signedIn() && request.auth.uid in d.participantIds; }
    function friendOfParticipant(d) { return signedIn() && me().friendIds.hasAny(d.participantIds); }
    function onlyMeAndFriends(ids) {
      return ids.removeAll([request.auth.uid]).hasOnly(me().friendIds);
    }

    match /users/{uid} {
      allow read: if signedIn();                       // tighten: publicProfiles
      allow write: if signedIn() && request.auth.uid == uid;
      match /games/{gameId} {
        allow read, write: if signedIn() && request.auth.uid == uid;
      }
    }
    match /usernames/{tag} {
      allow read: if signedIn();
      allow create: if signedIn() && request.resource.data.uid == request.auth.uid;
    }
    match /friendRequests/{id} {
      allow create: if signedIn() && request.resource.data.fromUid == request.auth.uid;
      allow read, update: if signedIn() &&
        (resource.data.fromUid == request.auth.uid || resource.data.toUid == request.auth.uid);
    }
    match /games/{gameId} {
      allow read: if signedIn();
      allow create: if signedIn() && request.resource.data.createdBy == request.auth.uid;
      allow update, delete: if signedIn() && resource.data.createdBy == request.auth.uid;
    }
    match /matches/{id} {
      allow read: if isParticipant(resource.data) || friendOfParticipant(resource.data);
      allow create: if isParticipant(request.resource.data)
                    && onlyMeAndFriends(request.resource.data.participantIds);
      allow update, delete: if isParticipant(resource.data);   // participants can't be changed here without re-checking onlyMeAndFriends
    }
    match /tournaments/{id} {
      allow read: if isParticipant(resource.data) || friendOfParticipant(resource.data);
      allow create: if isParticipant(request.resource.data)
                    && onlyMeAndFriends(request.resource.data.participantIds);
      allow update, delete: if isParticipant(resource.data);
    }
  }
}
```
Before launch: split public profile fields out of `users`, validate `friendIds` mirroring, forbid editing `participantIds` to add non-friends, and test everything in the Firebase Emulator.

**Storage rules:** match media should be readable by participants and their friends. Storage rules can call `firestore.get(/databases/(default)/documents/matches/$(matchId))` to reuse the same check. Game covers: readable by any signed-in user, replaceable by any signed-in user, who can also edit the game. Admins (`users/{uid}.role == "admin"`, set by hand in the console; users cannot write `role`) can delete public games and their covers. Library entries are deleted by their owner.

## Avatar

`users/{uid}.avatar = { dino: "rex", accessories: [{ id, emoji, x, y, scale, rotation }] }`. Only a catalog key and emoji strings are stored, no images.
- **Old shape** `{ species, outfit, expression, colorway }` still decodes: it is read as "no dino chosen" (initials). Nothing migrates it; the first save from the editor replaces the whole map (`updateAvatar` uses `updateData(["avatar": ...])`).
- **Decoding never fails.** Wrong types, a non-object, bad accessories are dropped or defaulted. Count (6), size, position and rotation are clamped on read and before every save, because `firestore.rules` does not validate the avatar map (owner can write any shape; clients are tolerant instead).
- Positions are normalized to the avatar size, so one accessory looks the same at 28pt and 280pt.
- Save: `UserRepository.updateAvatar(uid:avatar:)` (Firestore: updates only `avatar`; InMemory: same). Onboarding creates the user with an empty avatar (tag step), then the avatar step calls `updateAvatar`.
- Dinos live in `Core/Models/DinoCatalog.swift`; tests: `Tools/run-avatar-tests.sh`.

## Swift models (starting point)
```swift
enum DinoExpression: String, Codable, CaseIterable { case happy, smug, shocked, sad, determined, sleepy, neutral } // legacy, unused by the avatar

// Avatar: see "Avatar" section. Foundation only; decoding never fails.
struct AvatarConfig: Codable, Equatable {
    var dino: String?                 // DinoCatalog key; nil/unknown = initials fallback
    var accessories: [AvatarAccessory]  // back to front, max 6
}
struct AvatarAccessory: Codable, Equatable, Identifiable {
    var id: String; var emoji: String
    var x: Double; var y: Double      // center, 0...1 of the avatar square (kept inside the circle, radius 0.46)
    var scale: Double                 // emoji size / avatar size, 0.12...0.9
    var rotation: Double              // degrees, -180...180
}

enum GameMode: String, Codable { case versus, coop }
enum GameKind: String, Codable { case video, board }
enum TournamentStatus: String, Codable { case upcoming, ongoing, completed }
enum Recurrence: String, Codable { case none, daily, weekly, monthly }

struct Participant: Codable, Equatable { var uid: String; var score: Double? }

struct MatchResult: Codable, Equatable {
    enum Kind: String, Codable { case win, draw, coopWin, coopLoss, progress }
    var type: Kind
    var winnerUids: [String]?
    var progressPercent: Int?
    var progressLabel: String?
}
```

## Indexes (expect to need)
- `matches`: `participantIds` (array-contains) + `playedAt desc`
- `matches`: `participantIds` (array-contains-any) + `playedAt desc`
- `matches`: `tournamentId asc, tournamentRound asc, playedAt desc`
- `tournaments`: `participantIds` (array-contains) + `status asc`
- `games`: `titleLower asc` (single-field, automatic)
