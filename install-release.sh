#!/usr/bin/env bash
# Build, optionally sign/notarize, and atomically install MacFileExplorer to /Applications
# Usage: ./install-release.sh [options]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

BUILD_DIR="$SCRIPT_DIR/build"
INSTALL_DIR="/Applications"
APP_NAME="MacFileExplorer.app"

INSTALL_MODE="prompt"     # prompt | yes | no
LAUNCH_MODE="prompt"      # prompt | yes | no
DO_NOTARIZE=false
TEAM_ID="${DEVELOPMENT_TEAM:-}"
SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
VERSION_OVERRIDE=""

usage() {
    cat <<'EOF'
Usage: ./install-release.sh [options]

Options:
  --install                 Install to /Applications without prompting
  --no-install              Build only; do not install
  --launch                  Launch the installed app without prompting
  --no-launch               Do not launch after installing
  --team <TEAM_ID>          Apple Development Team ID (or env DEVELOPMENT_TEAM)
  --sign-identity <ID>      Code signing identity, e.g. "Developer ID Application: ..." (or env CODE_SIGN_IDENTITY)
  --notarize                Submit signed app for notarization and staple ticket
  --notary-profile <NAME>   Keychain profile for xcrun notarytool (or env NOTARY_PROFILE)
  --version <VER>           Override MARKETING_VERSION (defaults to git tag if on a tag)
  -h, --help                Show this help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --install)        INSTALL_MODE="yes"; shift ;;
        --no-install)     INSTALL_MODE="no"; shift ;;
        --launch)         LAUNCH_MODE="yes"; shift ;;
        --no-launch)      LAUNCH_MODE="no"; shift ;;
        --team)           TEAM_ID="$2"; shift 2 ;;
        --sign-identity)  SIGN_IDENTITY="$2"; shift 2 ;;
        --notarize)       DO_NOTARIZE=true; shift ;;
        --notary-profile) NOTARY_PROFILE="$2"; shift 2 ;;
        --version)        VERSION_OVERRIDE="$2"; shift 2 ;;
        -h|--help)        usage; exit 0 ;;
        *)                echo "Unknown argument: $1" >&2; usage >&2; exit 1 ;;
    esac
done

echo "======================================"
echo "MacFileExplorer - Release Build"
echo "======================================"
echo ""

if ! command -v xcodebuild &> /dev/null; then
    echo "❌ Error: Xcode command line tools not found" >&2
    exit 1
fi

echo "✓ Found: $(xcodebuild -version | head -n 1)"

if [ ! -f "MacFileExplorer.xcodeproj/project.pbxproj" ]; then
    echo "❌ Error: MacFileExplorer.xcodeproj not found" >&2
    exit 1
fi

# Derive MARKETING_VERSION from an exact git tag (e.g. v1.2.3 -> 1.2.3) unless overridden
DERIVED_VERSION="$VERSION_OVERRIDE"
if [ -z "$DERIVED_VERSION" ]; then
    if TAG_NAME="$(git describe --tags --exact-match 2>/dev/null || true)"; then
        if [ -n "$TAG_NAME" ]; then
            DERIVED_VERSION="${TAG_NAME#v}"
        fi
    fi
fi

XCODE_ARGS=(
    -project MacFileExplorer.xcodeproj
    -scheme MacFileExplorer
    -configuration Release
    -derivedDataPath "$BUILD_DIR"
)

if [ -n "$DERIVED_VERSION" ]; then
    echo "🏷️  Version: $DERIVED_VERSION"
    XCODE_ARGS+=("MARKETING_VERSION=$DERIVED_VERSION")
fi

if [ -n "$TEAM_ID" ]; then
    XCODE_ARGS+=("DEVELOPMENT_TEAM=$TEAM_ID")
fi

if [ -n "$SIGN_IDENTITY" ]; then
    echo "🔏 Signing identity: $SIGN_IDENTITY"
    XCODE_ARGS+=("CODE_SIGN_STYLE=Manual" "CODE_SIGN_IDENTITY=$SIGN_IDENTITY")
else
    echo "⚠️  No Developer ID configured; building with local/ad-hoc signing."
fi

mkdir -p "$BUILD_DIR"
echo ""
echo "🔨 Building MacFileExplorer (Release configuration)..."
echo ""

if ! xcodebuild "${XCODE_ARGS[@]}" clean build; then
    echo "" >&2
    echo "❌ Release build failed!" >&2
    exit 1
fi

APP_PATH="$BUILD_DIR/Build/Products/Release/$APP_NAME"
if [ ! -d "$APP_PATH" ]; then
    echo "❌ Error: Built app not found at $APP_PATH" >&2
    exit 1
fi

APP_SIZE="$(du -sh "$APP_PATH" | cut -f1)"
echo ""
echo "✅ Build successful! ($APP_SIZE)"
echo "📍 Built app: $APP_PATH"

if [ "$DO_NOTARIZE" = true ]; then
    if [ -z "$SIGN_IDENTITY" ]; then
        echo "❌ Error: --notarize requires --sign-identity (Developer ID Application)" >&2
        exit 1
    fi
    if [ -z "$NOTARY_PROFILE" ]; then
        echo "❌ Error: --notarize requires --notary-profile (or NOTARY_PROFILE env var)" >&2
        exit 1
    fi
    echo ""
    echo "☁️  Submitting for notarization..."
    NOTARY_ZIP="$BUILD_DIR/MacFileExplorer-notarize.zip"
    rm -f "$NOTARY_ZIP"
    ditto -c -k --keepParent "$APP_PATH" "$NOTARY_ZIP"
    xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP_PATH"
    rm -f "$NOTARY_ZIP"
    echo "✅ Notarization and stapling complete!"
fi

SHOULD_INSTALL=false
case "$INSTALL_MODE" in
    yes) SHOULD_INSTALL=true ;;
    no)  SHOULD_INSTALL=false ;;
    prompt)
        if [ -t 0 ]; then
            echo ""
            read -r -p "Install to $INSTALL_DIR? [y/N] " REPLY
            if [[ "$REPLY" =~ ^[Yy]$ ]]; then
                SHOULD_INSTALL=true
            fi
        fi
        ;;
esac

if [ "$SHOULD_INSTALL" = true ]; then
    echo ""
    echo "📥 Installing atomically to $INSTALL_DIR/$APP_NAME..."

    DEST_APP="$INSTALL_DIR/$APP_NAME"
    STAGING_APP="$INSTALL_DIR/.${APP_NAME}.staging.$$"
    BACKUP_APP="$INSTALL_DIR/.${APP_NAME}.backup.$$"

    # Prefer non-sudo when /Applications is writable by the current user so the bundle isn't root-owned.
    SUDO=()
    if [ ! -w "$INSTALL_DIR" ]; then
        SUDO=(sudo)
    fi
    # macOS ships bash 3.2, where "${SUDO[@]}" on an empty array is an "unbound variable"
    # error under `set -u`; the ${SUDO[@]+...} form expands to nothing instead.
    as_installer() {
        ${SUDO[@]+"${SUDO[@]}"} "$@"
    }

    cleanup_staging() {
        if [ -d "$STAGING_APP" ]; then
            as_installer rm -rf -- "$STAGING_APP"
        fi
    }
    trap cleanup_staging EXIT

    as_installer ditto "$APP_PATH" "$STAGING_APP"

    if [ -d "$DEST_APP" ]; then
        as_installer mv "$DEST_APP" "$BACKUP_APP"
    fi

    if as_installer mv "$STAGING_APP" "$DEST_APP"; then
        if [ -d "$BACKUP_APP" ]; then
            as_installer rm -rf -- "$BACKUP_APP"
        fi
    else
        # Roll back previous installation if swap failed
        if [ -d "$BACKUP_APP" ] && [ ! -d "$DEST_APP" ]; then
            as_installer mv "$BACKUP_APP" "$DEST_APP"
        fi
        echo "❌ Failed to swap new app into $DEST_APP" >&2
        exit 1
    fi

    echo "✅ Installed to $DEST_APP"

    SHOULD_LAUNCH=false
    case "$LAUNCH_MODE" in
        yes) SHOULD_LAUNCH=true ;;
        no)  SHOULD_LAUNCH=false ;;
        prompt)
            if [ -t 0 ]; then
                echo ""
                read -r -p "Launch MacFileExplorer now? [y/N] " REPLY
                if [[ "$REPLY" =~ ^[Yy]$ ]]; then
                    SHOULD_LAUNCH=true
                fi
            fi
            ;;
    esac

    if [ "$SHOULD_LAUNCH" = true ]; then
        echo "🚀 Launching $DEST_APP..."
        open "$DEST_APP"
    fi
else
    echo ""
    echo "✅ Build completed (not installed)."
    echo "To install later: ditto \"$APP_PATH\" \"$INSTALL_DIR/$APP_NAME\""
fi
