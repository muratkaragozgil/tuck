#!/bin/bash
# Builds build/Tuck.app (universal: Apple silicon and Intel), signs it with the sandbox and the
# hardened runtime, and audits the result. Nothing is downloaded: the package has no dependencies.
#
# Signs with TUCK_SIGN_IDENTITY, from the environment or Config/Signing.local (see
# Config/Signing.local.example), or ad hoc when neither names one.
#
#   scripts/build.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -z "${TUCK_SIGN_IDENTITY:-}" ] && [ -f Config/Signing.local ]; then
  # shellcheck source=/dev/null
  source Config/Signing.local
fi
IDENTITY="${TUCK_SIGN_IDENTITY:--}"
APP="build/Tuck.app"
ARCHS=(--arch arm64 --arch x86_64)

swift build -c release "${ARCHS[@]}"
BIN_DIR="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

if [ ! -f Resources/AppIcon.icns ]; then
  swift scripts/make-icon.swift Resources/AppIcon.icns docs/icon.png
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# SwiftPM records the deployment target as the SDK version, so macOS would take Tuck for an old app
# and draw its windows the old way. Record the SDK it was really built with.
MIN_OS=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" Resources/Info.plist)
xcrun vtool -set-build-version macos "$MIN_OS" "$(xcrun --show-sdk-version)" -replace \
  -output "$APP/Contents/MacOS/Tuck" "$BIN_DIR/Tuck" 2>/dev/null
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --options runtime --timestamp=none \
  --entitlements Resources/Tuck.entitlements \
  --sign "$IDENTITY" "$APP"

scripts/audit.sh "$APP"
echo "Built $APP"
