# Rematch — Orchestrator Handoff

Written 2026-12-22 at the end of the first orchestrated build. State at handoff: `main` == `julian-abhari/integration` == `827e213`, pushed to https://github.com/julian-abhari/Rematch.

## 0c. Update 2026-12-23
- Six hand-drawn dinos are in (traced to white template SVGs). Users pick a background gradient and white or black lines. Welcome screen is one full gradient with King T vs Mike Ceratops.
- Firestore rules/indexes and Storage rules are deployed. Open: owner to run `firebase deploy --only storage` interactively to grant the cross-service IAM role (skipped by `--non-interactive`); no real upload tested yet.
- Open security item: the API key in the local plist is identical to the one in public history (`cce49e8`). Restrict it to the iOS bundle ID, or create another key and keep it out of git, then delete this one. Untracking the plist does not remove history.

## 0b. Update 2026-12-22 (avatars, now in the MVP)
- Onboarding avatar step after the tag, plus "Edit avatar" in Me. Dinos listed in `Core/Models/DinoCatalog.swift`; placeholder SVGs in `Assets.xcassets/Dinos/`. Art requirements: `Design/ONBOARDING.md`.
- Waiting on the owner's PNGs in `~/Desktop/Rematch-Art/`; vectorize (vtracer/potrace not yet installed), then replace the placeholders.
- UI is the violet-magenta gradient look; the forest/parchment restyle was reverted.
- Verified: build, avatar/engine/auth tests, backend self-check 77/77. Not verified: drag/pinch/twist on a device, VoiceOver.
- Gap: quitting at the avatar step skips it (the tag step already marks onboarding complete).

## 0. Update 2026-12-22 (sign-in fix + native restyle)
- Sign-in failure cause: Firebase Authentication was not set up (`CONFIGURATION_NOT_FOUND`). The owner has since enabled it.
- Open blocker: Firestore returns "Permission denied on the service" for `rematch-8ea49` (service level, not security rules). Owner to check the database exists, the Firestore API is enabled and billing is active, then deploy rules + indexes.
- Auth errors are mapped in `Core/Services/AuthErrorMapping.swift`; test with `Tools/run-auth-tests.sh`.
- UI restyled to native SwiftUI with a forest/gold/shield/heart palette (`Core/Design/Brand.swift`). Older notes about gradients and pill buttons are obsolete.
- Bundle ID is now `com.julian-abhari.rematch`. `GoogleService-Info.plist` is untracked (owner: it must never be tracked). It is still in git history since `cce49e8`; purging it needs the owner's approval (history rewrite + force push). New worktrees must copy it from the primary checkout.
- Verified: generic simulator build, engine tests 61/61, auth tests. Not rerun: emulator suite, backend harness (no repository or rules changes).
- Not visually checked: game detail, tournament detail, create tournament, add game, media viewer, sign-out and delete dialogs.

## 1. What Rematch is
- Friends-first iOS app (SwiftUI, iOS 17+, Firebase) for tracking who beats whom in video/board games, co-op progress, tournaments.
- Bundle ID `com.julian-abhari.rematch`. Firebase project `rematch-8ea49`. Sign in with Apple + email. Firestore SDK offline persistence (no SwiftData).
- Architecture in `Design/CLAUDE.md`: feature folders, repository protocols with `Firestore*` and `InMemory*` implementations, views never touch Firebase, one `AppEnvironment`.

## 1b. Stale spots in Design/CLAUDE.md (update before the next build)
- Says players are dinosaur avatars: the dino theme is removed for the MVP (initials-on-gradient avatars); dino art is post-MVP.
- Says the friends feed queries `array-contains-any` over `friendIds`: it now queries `matches.visibleTo array-contains <me>` (see section 4).
- Doc paths are `Design/*.md`, not `docs/`.

## 2. Standing rules from the user
- No `Co-Authored-By` and no Claude/AI attribution in commits. Author is only Julian Abhari. (Overrides any tooling reminder.)
- Never commit `Rematch/GoogleService-Info.plist` (gitignored). Copy it into each new worktree.
- Back up to GitHub at verified milestones. Pre-push: no tracked secrets, no key patterns, single author.
- Dinosaur theme removed. Hand-drawn dino avatars + emoji outfit customizer are POST-MVP, only after the user says the MVP is finalized.
- Never loosen security rules; every rules change needs a positive AND a negative emulator test.
- Orchestrator verifies every agent claim itself (build, tests, diff reading) and does not approve permission prompts for the user.

## 3. Timeline
1. Repo created and pushed public.
2. Phase 1 (opencode builders): M0 foundation, matches (F), games/media (G), tournaments (T).
3. Opencode builders lost connection mid-edit (F3, G4, T4) and left broken builds. Switched all building to Sonnet 5.5 (`claude-sonnet-5-5`).
4. Sonnet reviewers (auth, games, tournaments, cross-cutting) returned NOT READY / SHIP AFTER FIXES. Haiku tester ran build/engine/emulator checks.
5. Onboarding/welcome redesign (gradients, pill buttons), dino theme removed.
6. Fix round: fixr (rules + friend/user repos), fixt (tournaments), fixm (matches/home/auth), fixg (games/media).
7. Integration wiring (`wire`), Swift-vs-emulator harness (`e2e`), rules/data-model fixes (`feedrules`).
8. Final: `Tools/run-backend-selfcheck.sh` -> `BACKEND_SELF_CHECK: PASS (76/76)`.

## 4. Decisions worth remembering
- Firestore directly for offline persistence; iOS 17 minimum.
- Firebase configured in `RematchApp.init` via `FirebaseBootstrap.configureFirebaseIfNeeded()` (the app delegate was never installed, so Firebase was not configured outside demo mode; found and fixed).
- Game doc id is the bare slug of the title (`catan`), kind/mode are attributes. Rules bound id length only (the builder's `-board`/`-video` suffix rule broke the app and was reverted).
- Users create requires `friendIds == []` and a username lock claimed in the same transaction (`claimUserTag`).
- Reading non-existent `matches`/`tournaments` docs is allowed for signed-in users (needed by transactions: revert, recurring re-arm).
- Any participant of a tournament can read all matches of that tournament (3+ player coverage).
- Friends feed uses denormalized `matches.visibleTo` (participants + writer's friends at write time). Known limitation: an ex-friend keeps seeing older matches. Full fix needs backend functions; post-MVP.
- Firestore transaction closures are non-throwing: wrap throws and `return nil`. Client transactions cannot run queries.
- Debug launch args live in `enum DebugLaunch` (`RematchApp.swift`): `-useInMemory`, `-signedOut`, `-onboardingStep n`, `-openTab n`, `-appearance dark|light`, `-emptyData`, etc. `-useEmulator`, `-emulatorPorts`, `-runBackendSelfCheck`, `-runGamesSelfCheck`, `-runCrossFlowCheck` for checks.
- Kept `AvatarConfig`/`DinoTypes.swift` data types for the post-MVP avatar work.

## 5. Verified at handoff
- `xcodebuild` (generic iOS Simulator) succeeds.
- `Tools/run-engine-tests.sh`: 61/61.
- Emulator suite: 8 suites, 191 passed, 2 skipped.
- Backend harness: 76/76 (real Swift repositories vs shipped rules/indexes).
- Real-mode launch on a simulator: welcome screen renders, process stays alive.

## 6. NOT verified / open
- Never run against real Firebase, Apple sign-in on a device, or two-device sync.
- Not screenshotted or re-reviewed after the fix round: unfriend and Sent requests, "Counts toward" row, tab-bar clearance at large text sizes, Create Tournament bottom rows, onboarding dark contrast, Home feed, viewer gestures/video/real uploads, VoiceOver.
- Haiku smoke tests (in-app self-checks, DebugLaunch crash smoke test) not rerun on the final tree.
- Reviewer verdicts in `Design/reviews/` predate the fix round. Rerun the Sonnet reviewers on the final tree.
- Remaining polish items from the v2 reviews not covered by builders (see `Design/reviews/review_*_v2.md` and `HANDOFF_FIX_*.md` "Not done" sections in git history).
- Splitting public profile from private user data (users docs, including `friendIds`, are readable by all signed-in users) before public launch.

## 7. Manual steps for the user
- Deploy rules and indexes TOGETHER: `firebase deploy --only firestore:rules,firestore:indexes,storage` (indexes take minutes to build).
- Firebase console: enable Email and Apple providers, create Firestore and Storage (paid plan done).
- Test Sign in with Apple on a real device; test two-device sync.
- Post-MVP: hand-drawn dino avatars + emoji outfits.

## 8. Orchestration playbook (Orca)
- Launch a builder: `orca orchestration worker-start --environment local --spec-file X --worktree "id:6fec3b45-46a4-4886-a311-3d634f0b96a5::<path>" --agent claude --model claude-sonnet-5-5 --keep-open`. Haiku: `claude-haiku-5-5`. Opencode: `--agent opencode --model studio/studio-main`.
- Poll: `orca orchestration check --run run_82dff08fa82a --terminal <orchestrator terminal>`; `send --to dispatch:<id>` for follow-ups.
- New worktree: `orca worktree create --repo id:6fec3b45-… --no-parent --base-branch julian-abhari/integration --setup skip --name <n>`.
- Each concurrent agent needs its own `firebase.local.json` (uncommitted, in `.git/info/exclude`) with distinct emulator ports, and its own simulator. macOS has no `timeout`; BSD `sed -i ''`.
- Machine overload (many booted simulators) causes `simctl` hangs: one simulator per agent, delete it when done. `generic/platform=iOS Simulator` is the reliable build destination.
- Recurring agent failure modes: false "done" on broken builds, weakening rules, never running the build, never committing, hollow checklists. Always re-verify: own build, engine tests, emulator suite, read the rules diff.
- Opencode vs Sonnet: opencode was fast for scaffolding but unreliable (dropped connections, uncompilable "done" code). Sonnet builders were far more dependable. Use opencode only for review.

## 9. Previews
`/Users/julian/Desktop/Rematch-Previews/` has three dated folders (latest: `2026-12-21-v2-onboarding-and-polish/index.html`, built before the fix round). Generate a new set from `main` to see current state.

## 10. Suggested next steps
1. Deploy rules + indexes; run the app against real Firebase.
2. Fresh preview set and a visual pass on the "not verified" screens.
3. Rerun Sonnet reviewers and the Haiku smoke tests on the final tree.
4. Fix what they find; then the user declares MVP final.
5. Post-MVP: avatars/outfits, public/private profile split, backend functions for feed audience.
