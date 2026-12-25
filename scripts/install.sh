#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Proxifier Switch.app"
DEST_DIR="$HOME/Applications"
BUILD_DIR="$PROJECT_DIR/.build"

"$PROJECT_DIR/scripts/build.sh"

mkdir -p "$DEST_DIR"
rm -rf "$DEST_DIR/$APP_NAME"
cp -R "$BUILD_DIR/Build/Products/Release/$APP_NAME" "$DEST_DIR/"
open -gj -a "$DEST_DIR/$APP_NAME"
