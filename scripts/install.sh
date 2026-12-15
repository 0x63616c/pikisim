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
# Remove existing binary first so macOS Apple Silicon doesn't reuse a stale code-signature cache on the old inode
rm -f "$INSTALL_DIR/piki"
cp "$PIKI_BIN" "$INSTALL_DIR/piki"
chmod +x "$INSTALL_DIR/piki"
if [ "$(uname -s)" = "Darwin" ] && command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$INSTALL_DIR/piki" >/dev/null 2>&1 || true
fi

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

# Install Agent Skill automatically if ~/.agents/skills exists
if [ -d "$HOME/.agents/skills" ] && [ -f "$REPO_ROOT/skills/piki/SKILL.md" ]; then
  ln -sfn "$REPO_ROOT/skills/piki" "$HOME/.agents/skills/piki"
  echo "==> Linked Agent Skill to $HOME/.agents/skills/piki"
fi

echo "==> Installed piki to $INSTALL_DIR/piki"
echo "==> Recorded Piki SDK root: $REPO_ROOT"

if [[ ":$PATH:" != *":$INSTALL_DIR:"* ]]; then
  echo ""
  echo "Add $INSTALL_DIR to your PATH if not already present:"
  echo "  export PATH=\"$INSTALL_DIR:\$PATH\""
fi

"$INSTALL_DIR/piki" --version
