#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"
CONFIGURATION=release
LAUNCH=false
for argument in "$@"; do
    case "$argument" in
        --debug) CONFIGURATION=debug ;;
        --launch) LAUNCH=true ;;
        *) printf 'Unknown option: %s\n' "$argument" >&2; exit 1 ;;
    esac
done

if [ ! -f "$PROJECT_DIR/icon.png" ]; then
    printf 'Missing app icon: %s/icon.png\n' "$PROJECT_DIR" >&2
    exit 1
fi
python3 scripts/verify-assets.py
source scripts/toolchain.sh
swift build --build-system "$build_system" -c "$CONFIGURATION" --product SwadarshanChakra
BINARY_DIR="$(swift build --build-system "$build_system" -c "$CONFIGURATION" --show-bin-path)"
# macOS treats an app as made with the SDK stamped in it: make sure that's the SDK it was built against.
sdk_version() { printf '%s' "$1" | sed -E 's/(\.0)+$//'; }
built_against="$(sdk_version "$(/usr/libexec/PlistBuddy -c 'Print :Version' \
    "${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}/SDKSettings.plist")")"
stamped="$(sdk_version "$(xcrun vtool -show-build "$BINARY_DIR/SwadarshanChakra" | awk '$1 == "sdk" { print $2; exit }')")"
if [ "$stamped" != "$built_against" ]; then
    printf 'error: the app is stamped as made with the macOS %s SDK, but was built against %s.\n' "$stamped" "$built_against" >&2
    exit 1
fi
OUTPUT_APP="$PROJECT_DIR/dist/Swadarshan Chakra.app"
mkdir -p "$PROJECT_DIR/dist"

# A running app may still be using the old executable after its bundle is moved. Retain that copy
# until a later build finds it unused. Any lsof error is a reason to keep it, not permission to delete it.
previous_app_is_unused() {
    local executable="$1/Previous.app/Contents/MacOS/SwadarshanChakra"
    local report status=0
    [ -f "$executable" ] || return 1
    report="$(lsof -nP "$executable" 2>&1)" || status=$?
    [ "$status" -eq 1 ] && [ -z "$report" ]
}

remove_unused_staging() {
    local folder="$1"
    if [ -d "$folder/Previous.app" ] && ! previous_app_is_unused "$folder"; then
        printf 'Keeping previous app while it may be in use: %s\n' "$folder/Previous.app"
        return
    fi
    rm -rf "$folder"
}

# Only a completed installation has this marker; never touch another build still in progress or
# the only recoverable copy from a failed installation.
for old_staging in "$PROJECT_DIR/dist"/.app-build.*; do
    if [ -d "$old_staging" ] && [ ! -L "$old_staging" ] && [ -f "$old_staging/.installed" ]; then
        remove_unused_staging "$old_staging"
    fi
done

# Sign a fresh bundle so an already-running app keeps its executable and session intact.
STAGING_DIR="$(mktemp -d "$PROJECT_DIR/dist/.app-build.XXXXXX")"
cleanup_current_build() {
    local status=$?
    if [ -d "$STAGING_DIR/Previous.app" ] && [ ! -f "$STAGING_DIR/.installed" ]; then
        printf 'Build did not finish; previous app kept for recovery: %s\n' "$STAGING_DIR/Previous.app" >&2
    else
        remove_unused_staging "$STAGING_DIR"
    fi
    return "$status"
}
trap cleanup_current_build EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
APP_DIR="$STAGING_DIR/Swadarshan Chakra.app"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BINARY_DIR/SwadarshanChakra" "$APP_DIR/Contents/MacOS/SwadarshanChakra"
ditto "$BINARY_DIR/SwadarshanChakra_SwadarshanChakra.bundle" \
      "$APP_DIR/Contents/Resources/SwadarshanChakra_SwadarshanChakra.bundle"
python3 scripts/package-auth.py "$APP_DIR/Contents/Resources/SwadarshanChakra_SwadarshanChakra.bundle/Auth.json"
cp packaging/Info.plist "$APP_DIR/Contents/Info.plist"

ICON_DIR="$PROJECT_DIR/.build/AppIcon.iconset"
if [ ! -f "$PROJECT_DIR/.build/AppIcon.icns" ] || [ scripts/generate-icon.swift -nt "$PROJECT_DIR/.build/AppIcon.icns" ] || [ icon.png -nt "$PROJECT_DIR/.build/AppIcon.icns" ]; then
    swift scripts/generate-icon.swift "$PROJECT_DIR/icon.png" "$ICON_DIR"
    iconutil -c icns "$ICON_DIR" -o "$PROJECT_DIR/.build/AppIcon.icns"
fi
cp "$PROJECT_DIR/.build/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
if [ -d "$OUTPUT_APP" ]; then
    mv "$OUTPUT_APP" "$STAGING_DIR/Previous.app"
fi
if ! mv "$APP_DIR" "$OUTPUT_APP"; then
    if [ -d "$STAGING_DIR/Previous.app" ]; then mv "$STAGING_DIR/Previous.app" "$OUTPUT_APP"; fi
    exit 1
fi
touch "$OUTPUT_APP"
touch "$STAGING_DIR/.installed"
printf '\nBuilt %s\n' "$OUTPUT_APP"
if [ "$LAUNCH" = true ]; then open "$OUTPUT_APP"; fi
