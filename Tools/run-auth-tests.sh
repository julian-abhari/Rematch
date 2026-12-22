#!/bin/bash

# Run AuthError mapping tests against the REAL AuthErrorMapping.swift (Foundation only, no Firebase)

set -e
OUT="$(mktemp -d)/auth-tests"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REMATCH_DIR="$SCRIPT_DIR/../Rematch"

echo "=== Compiling AuthError mapping tests with real source file ==="
swiftc -DDEBUG -o "$OUT" \
    "$REMATCH_DIR/Core/Services/AuthErrorMapping.swift" \
    "$SCRIPT_DIR/auth-tests/main.swift"

echo "=== Running tests ==="
"$OUT"
