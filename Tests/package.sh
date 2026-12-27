#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$(pwd -P)
base=${TMPDIR:-/tmp}
base=${base%/}
base=$(realpath "$base" 2>/dev/null || printf '%s' "$base")
export HOME=$(mktemp -d "$base/island-package.XXXXXXXX")
export AGENT_ISLAND_STAGING=1
trap 'case "$(realpath "$HOME" 2>/dev/null || printf "%s" "$HOME")" in "$base"/island-package.????????) rm -rf -- "${HOME:?}";; esac' EXIT
fail() { echo "$*" >&2; exit 1; }

sh ./package.sh > "$HOME/package.out"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
arch=$(uname -m)
name="Agent-Island-${version}-${arch}.zip"
zip="$root/build/$name"
[ -f "$zip" ] || fail "Missing package: $zip"
[ -f "$zip.sha256" ] || fail 'Missing SHA-256 file'
grep -q "Agent-Island-${version}-${arch}.zip" "$HOME/package.out" || fail 'Package output does not name version/arch ZIP'
(cd "$root/build" && shasum -a 256 -c "$name.sha256" >/dev/null) || fail 'SHA-256 mismatch'
first_hash=$(cat "$zip.sha256")
sh ./package.sh > "$HOME/package2.out"
[ "$(cat "$zip.sha256")" = "$first_hash" ] || fail 'Repeated packaging changed SHA-256'

extract="$HOME/unzip"
mkdir -p "$extract"
ditto -x -k "$zip" "$extract"
app="$extract/Agent Island.app"
[ -d "$app" ] || fail 'ZIP did not extract Agent Island.app'
[ -f "$extract/INSTALL.md" ] || fail 'ZIP missing root INSTALL.md'
[ ! -e "$extract/__MACOSX" ] || fail 'ZIP contains __MACOSX metadata'
codesign --verify --deep --strict "$app"
plutil -lint "$app/Contents/Info.plist" >/dev/null
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.agent-island ] || fail 'Wrong bundle id'
[ -x "$app/Contents/MacOS/NotchIsland" ] || fail 'Main executable not executable after extraction'
[ -x "$app/Contents/Helpers/notch-island-hook" ] || fail 'Hook helper not executable after extraction'
[ -f "$app/Contents/Resources/LICENSE" ] || fail 'Missing LICENSE'
[ -f "$app/Contents/Resources/installation.md" ] || fail 'Missing bundled installation notes'
[ -f "$app/Contents/Resources/integrations/pi/agent-island.js" ] || fail 'Missing Pi integration'
[ -f "$app/Contents/Resources/integrations/opencode/notch-island.js" ] || fail 'Missing OpenCode integration'
[ -f "$app/Contents/Resources/integrations/dsh-agent-island/index.js" ] || fail 'Missing DSH integration'
cmp -s docs/installation.md "$app/Contents/Resources/installation.md" || fail 'Bundled installation notes differ'
cmp -s docs/installation.md "$extract/INSTALL.md" || fail 'ZIP INSTALL.md differs'
for section in 首次安装 升级 移除 已知限制; do
    grep -q "$section" "$extract/INSTALL.md" || fail "INSTALL.md missing section: $section"
done
case "$(lipo -archs "$app/Contents/MacOS/NotchIsland" 2>/dev/null)" in
    *"$arch"*) :;;
    *) fail "Package binary does not match host architecture $arch";;
esac
case "$(lipo -archs "$app/Contents/Helpers/notch-island-hook" 2>/dev/null)" in
    *"$arch"*) :;;
    *) fail "Packaged helper does not match host architecture $arch";;
esac

# Standalone app from the ZIP can connect/disconnect in a fresh HOME without the repo or dev tools.
runtime="$HOME/runtime"
mkdir -p "$runtime"
HOME="$runtime" "$app/Contents/MacOS/NotchIsland" --connect claude > "$HOME/connect.out"
grep -q '接入成功' "$HOME/connect.out" || fail 'Packaged app failed to connect Claude'
[ -f "$runtime/.claude/settings.json" ] || fail 'Packaged app did not write isolated Claude config'
grep -q 'notch-island-hook' "$runtime/.claude/settings.json" || fail 'Hook command missing'
HOME="$runtime" "$app/Contents/MacOS/NotchIsland" --disconnect claude > "$HOME/disconnect.out"
[ ! -e "$runtime/.claude/settings.json" ] || fail 'Packaged app did not restore Claude config'
HOME="$runtime" "$app/Contents/MacOS/NotchIsland" --connect pi > "$HOME/pi.out"
cmp -s "$runtime/.pi/agent/extensions/agent-island.js" "$app/Contents/Resources/integrations/pi/agent-island.js" || fail 'Packaged Pi integration differs'
HOME="$runtime" "$app/Contents/MacOS/NotchIsland" --disconnect pi > "$HOME/pi-off.out"
[ ! -e "$runtime/.pi/agent/extensions/agent-island.js" ] || fail 'Packaged app did not disconnect Pi'

# Same-location manual upgrade: replace the app bundle and keep the probe link usable.
mkdir -p "$HOME/Applications"
ditto "$app" "$HOME/Applications/Agent Island.app"
mkdir -p "$HOME/.notch-island/bin"
ln -s "$HOME/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" "$HOME/.notch-island/bin/notch-island-hook"
rm -rf "$HOME/Applications/Agent Island.app"
ditto "$app" "$HOME/Applications/Agent Island.app"
[ -x "$HOME/.notch-island/bin/notch-island-hook" ] || fail 'Probe broken after same-location replacement'
[ "$(readlink "$HOME/.notch-island/bin/notch-island-hook")" = "$HOME/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" ] || fail 'Probe link changed'
codesign --verify --deep --strict "$HOME/Applications/Agent Island.app"

echo 'Packaged ZIP extraction, signature, architecture, docs, standalone connect/disconnect and same-location update passed'
