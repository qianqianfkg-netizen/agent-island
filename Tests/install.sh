#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export HOME=$(mktemp -d /tmp/island-install.XXXXXXXX)
export AGENT_ISLAND_STAGING=1
trap 'case "$(realpath "$HOME")" in /private/tmp/island-install.????????) rm -rf -- "${HOME:?}";; esac' EXIT
mkdir -p "$HOME/.gemini/config" "$HOME/.claude"
printf '%s\n' '{"keep":{"enabled":false}}' > "$HOME/.gemini/config/hooks.json"
printf '%s\n' '{"statusLine":{"type":"command","command":"echo mine"}}' > "$HOME/.claude/settings.json"
./install.sh install antigravity claude opencode pi
test -x "$HOME/.notch-island/bin/notch-island-hook"
test -f "$HOME/.config/opencode/plugins/agent-island.js"
test -f "$HOME/.pi/agent/extensions/agent-island.js"
test ! -e "$HOME/.codex/hooks.json"
./install.sh install
test -x "$HOME/.notch-island/bin/notch-island-hook"
./install.sh connect codex cursor gemini copilot > "$HOME/connect.out"
grep -q '设置 > Hooks' "$HOME/connect.out"
grep -q '/hooks' "$HOME/connect.out"
./install.sh disconnect antigravity
cmp "$HOME/.gemini/config/hooks.json" "$HOME/.gemini/config/hooks.json.bak-agent-island"
./install.sh connect antigravity
./install.sh uninstall
cmp "$HOME/.gemini/config/hooks.json" "$HOME/.gemini/config/hooks.json.bak-agent-island"
cmp "$HOME/.claude/settings.json" "$HOME/.claude/settings.json.bak-agent-island"
test ! -L "$HOME/.notch-island/bin/notch-island-hook"
test ! -e "$HOME/Applications/Agent Island.app"
test ! -e "$HOME/.config/opencode/plugins/agent-island.js"
test ! -e "$HOME/.pi/agent/extensions/agent-island.js"
test ! -e "$HOME/.codex/hooks.json"
echo 'Staged installation, registration and rollback passed'
