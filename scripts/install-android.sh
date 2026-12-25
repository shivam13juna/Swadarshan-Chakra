#!/bin/bash
# Installs the APK in dist/ on the Android emulator you have open, over the app already there, so its history
# stays. build-android.sh runs this after every release build. An emulator without a window (-no-window) is
# running another project's tests and is left alone. ANDROID_SERIAL names a device to use instead.
set -euo pipefail
cd "$(dirname "$0")/.."
APK="$(ls -t dist/Swadarshan-Chakra-*.apk 2>/dev/null | head -1 || true)"
if [ -z "$APK" ]; then
  echo "There is no APK in dist/ yet: run ./scripts/build-android.sh first." >&2
  exit 1
fi
ADB="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb"
if [ ! -x "$ADB" ]; then echo "Not installed on an emulator: there is no adb at $ADB."; exit 0; fi

# Whether this emulator has a window: the process running its virtual device says when it doesn't.
on_screen() {
  local name
  name="$("$ADB" -s "$1" emu avd name 2>/dev/null | head -1 | tr -d '\r')"
  [ -n "$name" ] && ps -axww -o command= | grep -E "qemu-system[^ ]* .*-avd $name( |$)" | grep -qvE "headless|-no-window"
}
SERIAL="${ANDROID_SERIAL:-}"
if [ -z "$SERIAL" ]; then
  for running in $("$ADB" devices | awk '/^emulator-[0-9]+[[:space:]]+device$/ { print $1 }'); do
    if on_screen "$running"; then SERIAL="$running"; break; fi
  done
fi
if [ -z "$SERIAL" ]; then echo "Not installed on an emulator: none is open."; exit 0; fi
"$ADB" -s "$SERIAL" install -r "$APK" > /dev/null
VERSION="$("$ADB" -s "$SERIAL" shell dumpsys package com.swadarshan.chakra | sed -n 's/^ *versionName=//p' | head -1 | tr -d '\r')"
echo "Installed $VERSION on $SERIAL"
