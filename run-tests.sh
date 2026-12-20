#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "MacFileExplorer Test Runner"
echo "============================"
echo ""

if swift test "$@"; then
    echo ""
    echo "✅ All tests passed!"
else
    TEST_RESULT=$?
    echo ""
    echo "❌ Tests failed with exit code: $TEST_RESULT"
    exit "$TEST_RESULT"
fi
