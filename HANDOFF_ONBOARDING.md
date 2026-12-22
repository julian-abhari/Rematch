# HANDOFF: Onboarding redesign (Agent O1)

Branch: julian-abhari/onboarding. No dino anywhere in onboarding; neutral initials avatar; stored `AvatarConfig` untouched (defaults passed to `claimUserTag`).

## Files
New (shared design): `Rematch/Core/Design/Brand.swift` (Brand palette, GradientBackground, PillButtonStyle `.pill`/`.pill(.white|.glass)`, InitialsAvatar, glassCard)
Rewritten: `Rematch/Features/Onboarding/OnboardingView.swift` (container, step machine, progress, transitions, `-onboardingStep` DEBUG hook)
New: `OnboardingComponents.swift`, `WelcomeView.swift`, `AuthStepView.swift`, `ProfileStepView.swift`, `DemoMatchView.swift`, `DemoTournamentView.swift`, `AddFriendStepView.swift`, `OnboardingDoneView.swift` (all in Features/Onboarding)

## Shared-file edits
None. (Theme.swift, RematchApp.swift untouched. Reuses `ConfettiView` from Tournaments and `DebugLaunch` read-only.)

## Flow
welcome -> auth (Apple / email) -> profile (display name + live tag availability, claim writes onboardingComplete) -> demo match -> demo tournament -> add friend (skippable, ShareLink invite) -> done.
Signed-in but incomplete resumes at profile. Signing in to an already-complete account goes straight to Home.
Note: `claimUserTag` sets onboardingComplete=true, so quitting during demos/add-friend lands on Home next launch (demos are optional extras).

## DEBUG hooks (all #if DEBUG via DebugLaunch)
`-onboardingStep <welcome|auth|profile|avatar|demoMatch|demoTournament|addFriend|done|0-7>`, `-authEmail`, `-authError`, `-profileName`, `-profileTag`, `-demoPicked`, `-demoDone`, `-demoStarted`, `-friendQuery <tag>`

## Known
- In-memory email sign-in/up returns seeded complete user "Alice", so RootView exits onboarding; use `-onboardingStep` to view later steps.
- Auth "or use email" divider label wraps at AX3.
- Real Apple sign-in and Firebase paths not exercised in simulator (logic ported unchanged).
- Dead `DinoAvatarView`/DinoTypes remain in Core (out of scope).
