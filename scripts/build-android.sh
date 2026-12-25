#!/bin/bash
# Builds the Android app: the website first, then the app around it. A release build (the default) is
# signed with the key that config/android-signing.properties names and lands in dist/, then goes onto the
# emulator you have open (install-android.sh); `debug` builds an inspectable app for testing. Every Android
# update must be signed with the same key, so keep it safe.
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"
VARIANT="${1:-release}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
STUDIO_JDK="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
if [ -z "${JAVA_HOME:-}" ] && [ -d "$STUDIO_JDK" ]; then export JAVA_HOME="$STUDIO_JDK"; fi
if [ "$VARIANT" = release ] && [ ! -f config/android-signing.properties ]; then
  echo "config/android-signing.properties is missing; it names the release keystore and its passwords." >&2
  exit 1
fi
node scripts/build-web.mjs
cd android
./gradlew --quiet "assemble$(tr '[:lower:]' '[:upper:]' <<< "${VARIANT:0:1}")${VARIANT:1}"
cd ..
VERSION=$(sed -n 's|.*<key>CFBundleShortVersionString</key><string>\(.*\)</string>.*|\1|p' packaging/Info.plist)
if [ "$VARIANT" = release ]; then
  mkdir -p dist
  rm -f dist/Swadarshan-Chakra-*.apk
  cp android/app/build/outputs/apk/release/app-release.apk "dist/Swadarshan-Chakra-$VERSION.apk"
  # A debug build left beside it passes for the app, but Google never signs it in.
  rm -rf android/app/build/outputs/apk/debug
  echo "dist/Swadarshan-Chakra-$VERSION.apk"
  if [ -z "${CI:-}" ]; then scripts/install-android.sh || echo "The APK is built, but the emulator didn't take it." >&2; fi
else
  echo "android/app/build/outputs/apk/$VARIANT/app-$VARIANT.apk (for testing only: Google sign-in can't work in it)"
fi
