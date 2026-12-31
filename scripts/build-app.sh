#!/bin/zsh
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
CONFIGURATION="${1:-release}"
OUTPUT_DIR="${2:-$ROOT_DIR/build}"
[[ "$CONFIGURATION" == debug || "$CONFIGURATION" == release ]] || { print -u2 'Use debug or release'; exit 2; }
cd "$ROOT_DIR"
"$ROOT_DIR/scripts/swift.sh" build -c "$CONFIGURATION"
BIN_DIR="$("$ROOT_DIR/scripts/swift.sh" build -c "$CONFIGURATION" --show-bin-path)"
if [[ ! -f "$ROOT_DIR/Resources/AppIcon.icns" || "$ROOT_DIR/Sources/ClipletKit/Resources/AppIcon.png" -nt "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    "$ROOT_DIR/scripts/build-icon.sh"
fi
APP_NAME=Cliplet
if [[ "$CONFIGURATION" == debug ]]; then APP_NAME='Cliplet Dev'; fi
"$ROOT_DIR/scripts/package-app.sh" "$BIN_DIR" "$OUTPUT_DIR/$APP_NAME.app" "$CONFIGURATION"
if [[ "$CONFIGURATION" == release ]]; then
    mkdir -p "$OUTPUT_DIR/symbols"
    xcrun dsymutil "$BIN_DIR/Cliplet" -o "$OUTPUT_DIR/symbols/Cliplet.dSYM"
fi
