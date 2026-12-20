#!/bin/bash
# Builds Tuck (see scripts/build.sh for signing) and installs it in /Applications. Quits a running
# Tuck first and opens the new one afterwards.
#
#   scripts/install.sh
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build.sh

if pgrep -xq Tuck; then
  osascript -e 'tell application id "io.target1m.tuck" to quit' || true
  for _ in $(seq 1 50); do pgrep -xq Tuck || break; sleep 0.1; done
fi
rm -rf /Applications/Tuck.app
ditto build/Tuck.app /Applications/Tuck.app
echo "Installed /Applications/Tuck.app"
open /Applications/Tuck.app
