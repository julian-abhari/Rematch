# Rematch TEST report (Haiku, test-only)

Worktree: /Users/julian/orca/workspaces/Rematch/tester
Branch checked out: julian-abhari/tester at 94a2494. The brief named julian-abhari/integration; that branch points to the same commit (94a2494), so the tested tree is identical.
No repo files were edited or committed. `firebase.local.json` was created (git-excluded). Its entry in `.git/info/exclude` was added once and de-duplicated.

## Checks

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Build | PASS | `** BUILD SUCCEEDED **`. 86 warning lines (61 unique). Log: /private/tmp/claude-501/s/763745705787/scratchpad/reviews/haiku_build.log |
| 2 | Engine tests (`bash Tools/run-engine-tests.sh`) | PASS | `Passed: 39` / `Failed: 0` / `Total:  39` / `✓ All tests passed!` |
| 3 | Emulator rules suites (ports 8581/9691/9791, UI off) | PASS | `Test Suites: 4 passed, 4 total` / `Tests:       3 skipped, 83 passed, 86 total` (exit 0) |
| 4 | In-app self-checks (`-runGamesSelfCheck`, `-runCrossFlowCheck`) | NOT RUN | Simulator install hung. See Failures. |
| 5 | DEBUG launch-route smoke test | NOT RUN | Depends on the install in check 4. |
| 6 | Static scan | PASS (with notes) | See Risks. |

## Failures

- **Checks 4 and 5 not run (environment, not a code result).** Creating and booting my own simulator worked (iOS 26.5). `xcrun simctl install <udid> /private/tmp/haiku_dd/Build/Products/Debug-iphonesimulator/Rematch.app` then hung for over 4 minutes across three attempts. Machine load average was about 500 to 1000 (other sessions run many simulators). Repro: boot any new simulator, then run the install command above. No launch-route results exist.
- Simulator name: the first create failed (`launchd failed to respond`). I deleted it and created `haiku-test2` instead of `haiku-test`. It was deleted at the end.
- `xcrun simctl listapps` and `launchctl` calls also stalled while the machine was overloaded.

## Risks

- Static counts in non-test Swift under `Rematch/`:
  - `try!`: 0
  - `fatalError`: 1 (`Rematch/Core/Services/TournamentEngine.swift:80`, "Progress should not reach this code path")
  - `TODO`/`FIXME`: 0
- Force unwraps on optionals or Firestore data (the riskiest first):
  1. `Rematch/Core/Repositories/FirestoreTournamentRepository.swift:20`: `dataWithId["id"] as! String`
  2. `Rematch/Core/Repositories/FirestoreTournamentRepository.swift:26`: `doc.data()!`
  3. `Rematch/Core/Repositories/FirestoreTournamentRepository.swift:112`: `document!.documentID`
  4. `Rematch/Core/Repositories/FirestoreFriendRepository.swift:87`: `requestDoc.data()!`
  5. `Rematch/Core/Repositories/FirestoreGameRepository.swift:101`: `snapshot.data()!`
  6. `Rematch/Core/Services/StorageService.swift:344`: `UIGraphicsGetCurrentContext()!`
  7. `Rematch/Core/Services/StorageService.swift:347`: `UIGraphicsGetImageFromCurrentImageContext()!`
  The other grep hits are inside string literals and are not force unwraps.
- Secrets: `git grep -nE 'AIza[0-9A-Za-z_-]{30,}|PRIVATE KEY'` returned none. `GoogleService-Info.plist` is not tracked by git (it was not printed).
- Build warnings (61 unique) are mostly `@State` used inline in `#Preview` (`Core/Components/MediaPicker.swift:292`, `GamePicker.swift:204,212`) and an unused `try?` at `Features/Tournaments/TournamentDetailView.swift:69`.
- The rules run reports 3 skipped tests. I did not check which ones.
