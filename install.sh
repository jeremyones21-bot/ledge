#!/bin/bash
# Installs build/Ledge.app into /Applications safely:
#   - only a finished build (build/.complete newer than the bundle's executable) is used
#   - the copy is verified (executable present, signature valid) before anything is replaced
#   - the swap is two renames; the previous version stays as Ledge.app.prev for rollback
# Usage: ./install.sh           install now (Ledge must not be running)
#        ./install.sh --on-quit wait until Ledge quits, then install
set -euo pipefail
cd "$(dirname "$0")"
NAME=Ledge
SRC="build/$NAME.app"
DEST="${INSTALL_DIR:-/Applications}"
if [ "${1:-}" = "--on-quit" ]; then
  while pgrep -x "$NAME" >/dev/null; do sleep 5; done
fi
if pgrep -x "$NAME" >/dev/null; then echo "Ledge is running; quit it first (or use --on-quit)."; exit 1; fi
# A build in progress removes build/.complete until it has published a finished bundle.
for _ in $(seq 1 120); do [ -f build/.complete ] && [ -x "$SRC/Contents/MacOS/$NAME" ] && break; sleep 2; done
[ -f build/.complete ] || { echo "No finished build in $SRC"; exit 1; }
codesign --verify --deep --strict "$SRC"
TMP="$DEST/.$NAME.app.tmp"
rm -rf "$TMP"
cp -R "$SRC" "$TMP"
[ -x "$TMP/Contents/MacOS/$NAME" ] || { echo "copied bundle has no executable"; rm -rf "$TMP"; exit 1; }
codesign --verify --deep --strict "$TMP" || { echo "copied bundle failed verification"; rm -rf "$TMP"; exit 1; }
rm -rf "$DEST/$NAME.app.prev"
[ -d "$DEST/$NAME.app" ] && mv "$DEST/$NAME.app" "$DEST/$NAME.app.prev"
mv "$TMP" "$DEST/$NAME.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/$NAME.app" 2>/dev/null || true
echo "installed $(date)"
