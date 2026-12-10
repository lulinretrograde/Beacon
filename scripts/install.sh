#!/bin/sh
# Builds Beacon.app, replaces ~/Applications/Beacon.app and restarts it, so only the new copy runs.
set -eu
cd "$(dirname "$0")/.."

scripts/bundle.sh
DEST="$HOME/Applications/Beacon.app"

pkill -x beacon 2>/dev/null || true
# Wait for the old copy to leave before replacing it.
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x beacon >/dev/null || break; sleep 0.2; done

mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R .build/Beacon.app "$DEST"
open "$DEST"
echo "installed $DEST"
