#!/bin/bash
# Redraws the README's screenshots in docs/screenshots from sample data. No real history is read:
# the panel and the Settings window are drawn offscreen with made-up entries.
#
#   scripts/snapshot.sh
set -euo pipefail
cd "$(dirname "$0")/.."

swift build
BIN="$(swift build --show-bin-path)/Tuck"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# The same SDK fix as scripts/build.sh, so the windows are drawn the way the built app draws them.
MIN_OS=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)
xcrun vtool -set-build-version macos "$MIN_OS" "$(xcrun --show-sdk-version)" -replace -output "$TMP/Tuck" "$BIN" 2>/dev/null
codesign --force --sign - "$TMP/Tuck" 2>/dev/null
"$TMP/Tuck" --snapshot docs/screenshots
