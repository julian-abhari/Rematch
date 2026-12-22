#!/bin/bash

# Run AvatarConfig / catalog / placement tests against the REAL source files (Foundation only, no Firebase)

set -e
OUT="$(mktemp -d)/avatar-tests"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REMATCH_DIR="$SCRIPT_DIR/../Rematch"

echo "=== Compiling avatar tests with real source files ==="
swiftc -o "$OUT" \
    "$REMATCH_DIR/Core/Models/AvatarConfig.swift" \
    "$REMATCH_DIR/Core/Models/DinoCatalog.swift" \
    "$REMATCH_DIR/Core/Models/Wearables.swift" \
    "$SCRIPT_DIR/avatar-tests/main.swift"

echo "=== Running tests ==="
"$OUT" "$REMATCH_DIR/Assets.xcassets"
