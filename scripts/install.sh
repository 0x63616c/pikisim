#!/usr/bin/env bash
set -euo pipefail

# Piki Installer — builds release `piki` and installs it on your PATH.
# Usage: ./scripts/install.sh [install_dir]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INSTALL_DIR="${1:-$HOME/.local/bin}"
PIKI_HOME="${PIKI_HOME:-$HOME/.piki}"

echo "==> Building piki (release) from $REPO_ROOT..."
cd "$REPO_ROOT"
swift build -c release --product piki

BIN_PATH="$(swift build -c release --show-bin-path)"
PIKI_BIN="$BIN_PATH/piki"
if [ ! -x "$PIKI_BIN" ]; then
  echo "Error: built binary not found at $PIKI_BIN" >&2
  exit 1
fi

mkdir -p "$INSTALL_DIR" "$PIKI_HOME"
cp -f "$PIKI_BIN" "$INSTALL_DIR/piki"
chmod +x "$INSTALL_DIR/piki"

# Copy SwiftPM resource bundle(s) beside the binary so `Bundle.module` works from any cwd
for bundle in "$BIN_PATH"/*.bundle "$BIN_PATH"/*.resources; do
  if [ -e "$bundle" ]; then
    name="$(basename "$bundle")"
    rm -rf "$INSTALL_DIR/$name"
    cp -R "$bundle" "$INSTALL_DIR/$name"
  fi
done

# Record SDK source root so `piki` works from any project directory
printf '%s\n' "$REPO_ROOT" > "$PIKI_HOME/piki-root"

echo "==> Installed piki to $INSTALL_DIR/piki"
echo "==> Recorded Piki SDK root: $REPO_ROOT"

if [[ ":$PATH:" != *":$INSTALL_DIR:"* ]]; then
  echo ""
  echo "Add $INSTALL_DIR to your PATH if not already present:"
  echo "  export PATH=\"$INSTALL_DIR:\$PATH\""
fi

"$INSTALL_DIR/piki" --version
