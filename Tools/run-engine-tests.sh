#!/bin/bash

# Run TournamentEngine unit tests against the REAL source files
# This compiles the actual Rematch models and TournamentEngine with the test harness

set -e
OUT="$(mktemp -d)/engine-tests"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REMATCH_DIR="$SCRIPT_DIR/../Rematch"

echo "=== Compiling TournamentEngine tests with real source files ==="

# Compile all the necessary source files together
swiftc -o "$OUT" \
    "$REMATCH_DIR/Core/Models/DinoTypes.swift" \
    "$REMATCH_DIR/Core/Models/MatchResult.swift" \
    "$REMATCH_DIR/Core/Models/MediaItem.swift" \
    "$REMATCH_DIR/Core/Models/Tournament.swift" \
    "$REMATCH_DIR/Core/Models/Match.swift" \
    "$REMATCH_DIR/Core/Services/TournamentEngine.swift" \
    "$REMATCH_DIR/Core/Repositories/TournamentRepository.swift" \
    "$REMATCH_DIR/Core/Services/ReminderPlanner.swift" \
    "$REMATCH_DIR/Core/Services/FriendsFeedService.swift" \
    "$REMATCH_DIR/Core/Models/AvatarConfig.swift" \
    "$REMATCH_DIR/Core/Services/Stats/StreakStats.swift" \
    "$REMATCH_DIR/Core/Services/Stats/HeadToHeadStats.swift" \
    "$REMATCH_DIR/Core/Services/Stats/CoopStats.swift" \
    "$SCRIPT_DIR/ReminderStatsTests.swift" \
    "$SCRIPT_DIR/TournamentEngineTests.swift" \
    "$SCRIPT_DIR/TournamentRecomputeTests.swift" \
    "$SCRIPT_DIR/main.swift"

echo "=== Running tests ==="
"$OUT"
