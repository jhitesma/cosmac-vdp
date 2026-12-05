#!/usr/bin/env bash
# Runs once when the dev container is created.
set -u

# Claude Code. The config volume (shared with other dev containers as
# `claude-code-config`) is created root-owned; take it before anything writes.
sudo chown -R "$(id -u):$(id -g)" "$HOME/.claude"
# The workspace bind mount can be owned by a different uid than vscode;
# without this git refuses the repo ("dubious ownership").
git config --global --add safe.directory "$PWD"
# Restore project memory stashed in the workspace. The config volume can be
# renamed/reset between devcontainer revisions, but the workspace bind mount
# persists, so .claude-memory/ is the durable copy. -n keeps any newer memory.
MEMDIR="$HOME/.claude/projects/-workspaces-cosmac-vdp/memory"
if [ -d .claude-memory ] && ls .claude-memory/*.md >/dev/null 2>&1; then
  mkdir -p "$MEMDIR" && cp -n .claude-memory/*.md "$MEMDIR/" && echo "Memory: restored from .claude-memory/"
fi
# Native install: a self-updating binary in ~/.local/bin, writable by this user,
# so auto-update works. Reinstalled on every rebuild, always the newest release.
# Login, settings and history live in CLAUDE_CONFIG_DIR, on the volume.
if curl -fsSL https://claude.ai/install.sh | bash; then
  echo "Claude Code: $("$HOME/.local/bin/claude" --version 2>/dev/null)"
else
  echo "Claude Code: native install failed; run: curl -fsSL https://claude.ai/install.sh | bash"
fi

# Freerouting (KiCad autorouter): fetch the latest release jar and add a
# `freerouting` command. Non-fatal: the rest of the toolchain works without it.
FR_DIR="$HOME/.local/share/freerouting"
mkdir -p "$FR_DIR" "$HOME/.local/bin"
url=$(curl -fsSL https://api.github.com/repos/freerouting/freerouting/releases/latest \
      | jq -r '.assets[].browser_download_url | select(test("freerouting-[0-9.]+\\.jar$"))' | head -n1)
if [ -n "${url:-}" ] && curl -fsSL "$url" -o "$FR_DIR/freerouting.jar"; then
  printf '#!/bin/sh\nexec java -jar "%s/freerouting.jar" "$@"\n' "$FR_DIR" > "$HOME/.local/bin/freerouting"
  chmod +x "$HOME/.local/bin/freerouting"
  echo "Freerouting: $(basename "$url")"
else
  echo "Freerouting: download failed; get the jar from https://github.com/freerouting/freerouting/releases"
fi

# KiCad's global symbol and footprint library tables. Without them kicad-cli
# (ERC, DRC, exports of pcb/) can't resolve the standard libraries.
KC="$HOME/.config/kicad/10.0"
mkdir -p "$KC"
for t in sym-lib-table fp-lib-table; do
  [ -f "$KC/$t" ] || cp /usr/share/kicad/template/$t "$KC/$t"
done

# Playwright + headless Chromium, for screenshots of the built site
# and browser tests of the reference model. Installed globally so the repo carries no node_modules;
# --with-deps pulls Chromium's system libraries through sudo apt.
if npm install -g playwright@1 >/dev/null && playwright install --with-deps chromium >/dev/null; then
  echo "Playwright: $(playwright --version)"
else
  echo "Playwright: install failed; run: npm install -g playwright@1 && playwright install --with-deps chromium"
fi

# USB access to a board in BOOTSEL mode (picotool) or a debug probe needs the
# device passed into the container; on macOS and Windows that usually isn't
# possible, so copy the .uf2 to the board from the host instead.
sudo udevadm control --reload-rules 2>/dev/null || true

# Build and test everything once so the container starts in a known-good state.
make all

echo
make tools
