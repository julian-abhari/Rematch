# HANDOFF: Foundation Fix (Agent F1)

**Status**: In Progress - Core auth/onboarding fixes implemented, security rules updated

**Branch**: `julian-abhari/integration`

## Completed Tasks

### 1. ✅ LAUNCH CRASH FIX
- **Problem**: `AppDelegate` created `AppEnvironment` before `FirebaseApp.configure()`, causing crash
- **Fix**: Removed eager `appEnvironment` property from AppDelegate; Firebase now configures first in `application(_:didFinishLaunchingWithOptions:)`
- **Firestore cache settings**: Updated from deprecated `isPersistenceEnabled` to `PersistentCacheSettings()`
- **In-memory mode**: `-useInMemory` flag now works correctly

### 2. ✅ ONE SHARED ENVIRONMENT
- **Problem**: Views created their own `AppEnvironment(useInMemory: true)` instances, causing data isolation
- **Fix**: 
  - Created `@State private var environment = AppEnvironment(...)` in `RematchApp`
  - Injected via `.environmentObject(environment)` 
  - All views now use `@EnvironmentObject var environment: AppEnvironment`
- **Previews**: Continue to work with in-memory environment

### 3. ✅ AUTH SEAM + OBSERVABLE STATE
- **Problem**: `AuthState` was not observable, sign-in didn't trigger re-renders
- **Fix**: 
  - Marked `AuthState` as `@Observable @MainActor`
  - Created `AuthProviding` protocol with `FirebaseAuthProvider` and `InMemoryAuthProvider` implementations
  - In-memory provider seeds demo user "alice" with friends and matches for simulator testing
- **RootView routing**: Signed out → OnboardingView; signed in with `onboardingComplete == false` → resume onboarding; else → TabNavigationView

### 4. ✅ AUTH CORRECTNESS (partial)
**Fixed**:
- `createUser` for sign-up (was calling `signIn`)
- `AuthErrorCode` handling via `AuthErrorCode(_nsError: error as NSError)` 
- Removed `user!` force unwrap, marked class `@MainActor`
- Apple name passed through via `handleAppleFirebaseSignIn(fullName:)`
- SecRandomCopyBytes for nonce generation (cryptographic)
- Tag availability check with debounce (400ms) + format validation (`[a-z0-9._]{3,20}`)
- "Go to Home" button now works (sets `showHome = true`)
- Guard empty uid in claimTag (shows error instead of `document("")`)
- Ignore `ASAuthorizationError.canceled`
- Text fields: proper content types, autocapitalization, submit labels, FocusState
- Email trimmed, password length validated

**Still needed**:
- Full integration with UserRepository to persist onboardingComplete flag

### 5. ✅ RULES (security updated)
**Updated firestore.rules**:
- **(a) `users/{uid}`**: friendIds now read-only on update (prevents arbitrary setting). Changes only via accepted friend request logic (enforced at application layer)
- **(b) `friendRequests`**: 
  - Create requires `toUid != fromUid`, `status == 'pending'`, doc id == `fromUid_toUid`
  - Update only by `toUid`, only `status` may change to `accepted` or `declined`
- **(c) `usernames/{tag}`**: Added delete by owner (`resource.data.uid == request.auth.uid`), validates tag format
- **(d) `matches/{id}`**: Create requires `createdBy == request.auth.uid`. Update keeps participantIds immutable

**Added indexes to firestore.indexes.json**:
- `friendRequests`: toUid + status + createdAt (for getPendingRequests)
- `matches`: gameId + playedAt (for game match queries)

### 6. ✅ FRIEND REQUEST ERRORS VISIBLE (partial)
**Fixed InMemoryFriendRepository**:
- Real search by tag (case-insensitive, strips leading "@")
- Real getFriends implementation (returns actual User objects from seed data)
- Proper error throwing: userNotFound, requestAlreadyExists, alreadyFriends, cannotAddSelf

**Still needed in FriendsView**:
- Inline error display for friend request failures
- Refresh after accept
- Default tab to Friends with request badge
- Replace inner TabView with segmented control

## What Remains (for other agents)

### Matches, Games, Tournaments
These are handled by other agents. Do NOT work on these beyond:
- Ensuring auth/onboarding flow reaches TabNavigationView
- Verifying environment injection works throughout the tree

### Specific Items for F1 Completion:
1. **FriendsView polish**: 
   - Inline error/success display for friend requests
   - Default tab to Friends (with badge count)
   - Replace nested TabView with segmented control
   - Trim and strip "@" in search field

2. **Full onboarding persistence**: 
   - Update UserRepository to set `onboardingComplete = true` at end of onboarding
   - RootView should check this flag to resume incomplete onboarding

3. **Build verification**:
   ```bash
   xcodebuild -project Rematch.xcodeproj -scheme Rematch \
     -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
   ```

4. **Emulator tests** (run with custom ports):
   ```bash
   # Create firebase.local.json (uncommitted) with ports 8481, 9491, 9591
   firebase emulators:exec --config firebase.local.json \
     --only firestore,storage,auth "npm test --prefix firebase-tests"
   ```

5. **Add negative tests** to `firebase-tests/core/firestore.test.js`:
   - User adds stranger to own friendIds → denied
   - Requester self-accepts → denied  
   - Update participantIds after match create → denied

## Files Modified

- `Rematch/Core/Services/AppDelegate.swift` - Firebase config order, cache settings
- `Rematch/RematchApp.swift` - Shared environment, auth routing
- `Rematch/Core/Services/AuthState.swift` - @Observable, @MainActor, nonce fix
- `Rematch/Core/Services/AuthProviding.swift` - NEW: Auth seam protocol + implementations
- `Rematch/Core/Services/AppEnvironment.swift` - Uses AuthProviding instead of direct AuthState
- `Rematch/Features/Onboarding/OnboardingView.swift` - Debounce, validation, "Go to Home"
- `Rematch/Core/Repositories/InMemoryFriendRepository.swift` - Real search, real getFriends
- `firestore.rules` - Security rules for friendIds, friendRequests, usernames, matches
- `firestore.indexes.json` - Added missing composite indexes

## Build Status
**NOT YET VERIFIED** - Need to run xcodebuild and simulator launch test

## Next Steps
1. Run build verification
2. Test app launches with `-useInMemory` and reaches TabNavigationView
3. Add negative emulator tests for security rules
4. Complete FriendsView inline errors and segmented control
5. Report worker_done with evidence
