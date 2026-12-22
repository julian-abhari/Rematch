# Onboarding

Runs once after account creation. Sets `users/{uid}.onboardingComplete = true` at the end. Skippable steps are marked.

## Flow
1. **Welcome** — one screen Buttons: Create account / Sign in
2. **Account** — Sign in with Apple or email + password
3. **Claim your user-tag**
   - Live availability check (debounced), 3–20 chars, letters/numbers/`.`/`_`
   - Display name (can differ from tag)
   - Creates the user doc with an empty avatar (initials)
4. **Choose your avatar** (`AvatarStepView`)
   - Pick a dinosaur from `DinoCatalog`, then dress it with wearable emojis (curated set + any emoji)
   - Tap adds at a default spot; drag to move, pinch to resize, twist to rotate; buttons and VoiceOver actions do the same; remove each; max 6
   - Live preview; Continue saves `users/{uid}.avatar`. The same editor is in Me → Edit avatar
5. **Try a match (demo)**
   - Pre-filled example: *"V. Locity (raptor) beats Michael Ceratops (triceratops) in chess — "total extinction""*
   - User taps through the New Match form with fake data; ends on a match card and a quick confetti
   - **Nothing is saved** (in-memory repository)
6. **Try a tournament (demo)**
   - Pre-filled "Game Night" with Chess, Mario Kart, Catan; show Start → Ongoing → checklist ticking → Completed
   - Also local only
7. **Add a friend** (skippable)
   - Search by user-tag; send request
   - If skipped: "You can do this any time in Me → Friends"
8. **Done** — land on Home with empty state if no friend yet

## Avatar spec
- The avatar is a dinosaur (one of the catalog) plus up to 6 wearable emojis. It is the profile picture everywhere (`AvatarView`).
- Users with no dino (old accounts, or skipped) keep the initials fallback.
- Progress: 6 capsules (auth, tag, avatar, demo match, demo tournament, add friend). DEBUG `-onboardingStep`: 0 welcome, 1 auth, 2 profile, 3 avatar, 4 demoMatch, 5 demoTournament, 6 addFriend, 7 done (names work too). `-avatarDressed` preloads a dressed avatar; `-openAvatarEditor` opens the Me editor.
- Resume: the tag step already marks the profile complete, so someone who quits at the avatar step lands in the app with initials and can pick in Me.

## Avatar art (what to hand over)
- **Add a dino:** one line in `Core/Models/DinoCatalog.swift` (`DinoOption("key", "Name")`) and one image set `Assets.xcassets/Dinos/dino-<key>.imageset` containing `dino-<key>.svg`. Remove a dino: delete both; users who had it fall back to initials.
- **Replace placeholder art:** overwrite the four `dino-*.svg` files (keep names). Contents.json already has "Preserve Vector Data".
- **SVG requirements:** square canvas (e.g. 1000×1000 viewBox), transparent background, dino centered and filling ~85% of the canvas, facing front or 3/4, head in the upper-middle (head center at about 50% x, 36% y; if different set `headX`/`headY` in the catalog line so hats and glasses land right). Plain paths, shapes and flat or linear-gradient fills only. No text, embedded bitmaps, filters, blur, masks, clip-paths, CSS `<style>` classes or blend modes (Xcode's SVG support is a subset; export "outlined", presentation attributes). Keep each file under ~100 KB. The avatar sits on a gradient circle, so avoid white outlines blending into light colors.
- Placeholders (`PLACEHOLDER ART` comment in each file) are neutral gray shapes.

## Demo data
```swift
enum DemoData {
    static let me   = DemoUser(name: "V. Locity", species: .raptor)
    static let them = DemoUser(name: "Michael Ceratops", species: .triceratops)
    static let match = DemoMatch(game: "Chess", winner: me, description: "total extinction")
    static let tournamentGames = ["Chess", "Mario Kart", "Catan"]
}
```

## Edge cases
- User quits mid-onboarding → resume at the first incomplete step on next launch
- User-tag race (two people claim same tag) → transaction fails, show "taken", let them pick another
- Offline during tag claim → block with a clear message (uniqueness needs the server)
- Friend not on the app yet → offer share-sheet invite message with the user's tag
