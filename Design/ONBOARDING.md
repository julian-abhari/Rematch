# Onboarding

Runs once after account creation. Sets `users/{uid}.onboardingComplete = true` at the end. Skippable steps are marked.

## Flow
1. **Welcome** — one screen, dino mascot, "Keep score. Stay extinct-ion free." Buttons: Create account / Sign in
2. **Account** — Sign in with Apple or email + password
3. **Build your dino**
   - Pick species: Raptor, Triceratops, T. rex, Pterodactyl
   - Outfit (pick one), expression (pick one), color
   - Live preview, shuffle button
4. **Claim your user-tag**
   - Live availability check (debounced), 3–20 chars, letters/numbers/`.`/`_`
   - Display name (can differ from tag)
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
- **Species (4):** raptor, triceratops, T. rex, pterodactyl
- **Expressions (6):** happy, smug, shocked, sad, determined, sleepy
  - Used contextually: winner = smug, loser = shocked, draw = determined, empty states = sleepy
- **Outfits (start with ~8):** party hat, sunglasses, bowtie, chef hat, headphones, cape, crown, scarf
- **Colorways (start with 6)**
- Render by layering: base body (per species) + color tint + outfit overlay + face overlay. Keep each layer the same canvas size so they stack without per-combo tuning.
- Stored on the user as `AvatarConfig` — only keys are stored, no images uploaded

## Art dependency
Needs ~4 base bodies, ~6 faces, ~8 outfits. Use SF Symbol / emoji placeholders (🦖 🦕) while wiring flows. Art can be swapped without code changes if layers keep consistent canvases.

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
