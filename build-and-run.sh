#!/usr/bin/env bash
# Quick Debug build and launch script for MacFileExplorer
# Usage: ./build-and-run.sh [--clean] [--inherit-terminal-perms]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CLEAN_BUILD=false
INHERIT_TERMINAL_PERMS=false

for arg in "$@"; do
    case "$arg" in
        --clean)
            CLEAN_BUILD=true
            ;;
        --inherit-terminal-perms)
            INHERIT_TERMINAL_PERMS=true
            ;;
        -h|--help)
            echo "Usage: ./build-and-run.sh [--clean] [--inherit-terminal-perms]"
            echo "  --clean                   Run clean before build"
            echo "  --inherit-terminal-perms  Launch raw binary directly (skips app TCC prompts)"
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

echo "======================================"
echo "MacFileExplorer - Debug Build & Run"
echo "======================================"
echo ""

if ! command -v xcodebuild &> /dev/null; then
    echo "❌ Error: Xcode command line tools not found" >&2
    exit 1
fi

echo "✓ Found: $(xcodebuild -version | head -n 1)"
echo ""

if [ ! -f "MacFileExplorer.xcodeproj/project.pbxproj" ]; then
    echo "❌ Error: MacFileExplorer.xcodeproj not found" >&2
    exit 1
fi

BUILD_DIR="$SCRIPT_DIR/build"
ACTIONS=("build")
if [ "$CLEAN_BUILD" = true ]; then
    ACTIONS=("clean" "build")
fi

echo "🔨 Building MacFileExplorer (Debug configuration)..."
echo ""

if ! xcodebuild -project MacFileExplorer.xcodeproj \
                -scheme MacFileExplorer \
                -configuration Debug \
                -derivedDataPath "$BUILD_DIR" \
                -quiet \
                "${ACTIONS[@]}"; then
    echo "" >&2
    echo "❌ Build failed!" >&2
    echo "Try: rm -rf ./build && ./build-and-run.sh --clean" >&2
    exit 1
fi

APP_PATH="$BUILD_DIR/Build/Products/Debug/MacFileExplorer.app"
if [ ! -d "$APP_PATH" ]; then
    echo "❌ Error: Expected built app not found at $APP_PATH" >&2
    exit 1
fi

echo "✅ Build successful!"
echo "📍 App location: $APP_PATH"
echo ""
echo "🚀 Launching MacFileExplorer..."

if [ "$INHERIT_TERMINAL_PERMS" = true ]; then
    "$APP_PATH/Contents/MacOS/MacFileExplorer" &
else
    open "$APP_PATH"
fi
