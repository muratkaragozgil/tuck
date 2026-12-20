#!/bin/bash
# Checks Tuck's two promises on the built, signed app, and fails loudly if either is broken:
#   1. no third-party code: no package dependencies, and nothing linked but the system's libraries;
#   2. no network: no networking API in the source or the binary, and no network entitlement.
#
#   scripts/audit.sh [path/to/Tuck.app]
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-build/Tuck.app}"
BIN="$APP/Contents/MacOS/Tuck"
failed=0
ok()   { echo "  ✓ $1"; }
fail() { echo "  ✗ $1" >&2; failed=1; }

echo "Third-party code"
if grep -q '\.package(' Package.swift; then fail "Package.swift declares a package dependency"; else ok "Package.swift declares no dependencies"; fi
if [ -e Package.resolved ]; then fail "Package.resolved exists (a dependency was resolved)"; else ok "No resolved dependencies"; fi
if [ -d .build/checkouts ] && [ -n "$(ls -A .build/checkouts 2>/dev/null)" ]; then fail ".build/checkouts is not empty"; else ok "No downloaded source code"; fi
while read -r lib; do
  case "$lib" in
    /System/Library/*|/usr/lib/*) ;;
    *) fail "Links a library outside the system: $lib" ;;
  esac
done < <(otool -L "$BIN" | grep -v ':$' | awk '{print $1}' | sort -u)
ok "Links only macOS's own libraries ($(otool -L "$BIN" | grep -v ':$' | awk '{print $1}' | sort -u | wc -l | tr -d ' ') of them)"
extra=$(find "$APP" -type f ! -path "$APP/Contents/MacOS/Tuck" ! -path "$APP/Contents/Info.plist" \
  ! -path "$APP/Contents/Resources/AppIcon.icns" ! -path "$APP/Contents/_CodeSignature/*" ! -name 'PkgInfo')
if [ -n "$extra" ]; then fail "Unexpected files in the bundle: $extra"; else ok "The bundle holds Tuck's own files only"; fi
echo "  · Architectures: $(lipo -archs "$BIN")"

echo "Network"
if grep -rnE 'URLSession|NWConnection|NWListener|NWPathMonitor|NSURLConnection|CFStream|CFSocket|import Network|WKWebView|import WebKit|getaddrinfo|\bsocket\(|\bconnect\(' Sources; then
  fail "The source uses a networking API"
else
  ok "No networking API in the source"
fi
if nm -u "$BIN" 2>/dev/null | grep -E '^_(socket|connect|getaddrinfo|sendto|send|recvfrom)$|10URLSession|NWConnection|CFStreamCreatePairWithSocket'; then
  fail "The binary calls networking functions"
else
  ok "The binary calls no networking function"
fi

echo "Signature and entitlements"
if codesign --verify --strict "$APP" 2>/dev/null; then ok "The signature is valid"; else fail "The signature is not valid"; fi
signature=$(codesign -dvv "$APP" 2>&1)
if [[ "$signature" =~ flags=0x[0-9a-f]*\(runtime\) ]]; then ok "Hardened runtime is on"; else fail "Hardened runtime is off"; fi
authority=$(echo "$signature" | grep -m1 '^Authority=' | cut -d= -f2- || true)
ok "Signed by: ${authority:-ad hoc}"
signed=$(mktemp); expected=$(mktemp)
codesign -d --entitlements - --xml "$APP" 2>/dev/null > "$signed"
plutil -convert json -o - "$signed" > "$signed.json"
plutil -convert json -o - Resources/Tuck.entitlements > "$expected"
if cmp -s "$signed.json" "$expected"; then
  ok "Entitlements, and nothing else: $(cat "$signed.json")"
else
  fail "The signed entitlements differ from Resources/Tuck.entitlements: $(cat "$signed.json")"
fi
rm -f "$signed" "$signed.json" "$expected"

if [ "$failed" -ne 0 ]; then
  echo "Audit FAILED." >&2
  exit 1
fi
echo "Audit passed."
