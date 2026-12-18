#!/bin/sh
# No configuration changes without an explicit agent name. No sudo or profile edits.
set -eu
umask 077
cd "$(dirname "$0")"
root=$(pwd -P)
[ -n "${HOME:-}" ] && [ "$HOME" != / ] && [ "$(id -u)" != 0 ] || { echo 'Use a regular user account.' >&2; exit 1; }
home=$(realpath "$HOME")
app="$home/Applications/Agent Island.app"
package="$root/build/Agent Island.app"
cli="$app/Contents/MacOS/NotchIsland"
base="$home/.notch-island"
link="$base/bin/notch-island-hook"
target="$app/Contents/Helpers/notch-island-hook"
fail() { echo "$*" >&2; exit 1; }
owned() {
    [ ! -L "$1" ] && [ "$(realpath "$1")" = "$1" ] &&
    [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")" = local.agent-island ] &&
    [ -f "$1/Contents/Resources/agent-island.install" ] || fail "Refusing unrelated path: $1"
}
remove_app() {
    case "$1" in "$package"|"$app") owned "$1";; *) fail 'Unexpected app path';; esac
    rm -rf -- "${1:?}"
}
validate() {
    case "$1" in antigravity|claude|codex|cursor|gemini|copilot|opencode|pi|dsh) :;; *) fail "Unknown agent: $1";; esac
}
build() {
    swift build -c release -q ${SWIFTPM_FLAGS:-}
    bin=$(swift build -c release --show-bin-path ${SWIFTPM_FLAGS:-})
    mkdir -p "$root/build"
    [ "$(realpath "$root/build")" = "$root/build" ] || fail 'Unexpected build link'
    stage=$(mktemp -d "$root/build/stage.XXXXXXXX")
    out="$stage/Agent Island.app"
    mkdir -p "$out/Contents/MacOS" "$out/Contents/Helpers" "$out/Contents/Resources/integrations"
    cp "$bin/NotchIsland" "$out/Contents/MacOS/"
    cp "$bin/notch-island-hook" "$out/Contents/Helpers/"
    cp Info.plist "$out/Contents/"
    cp LICENSE "$out/Contents/Resources/"
    cp -R integrations/dsh-agent-island integrations/opencode integrations/pi "$out/Contents/Resources/integrations/"
    touch "$out/Contents/Resources/agent-island.install"
    codesign --force --sign - "$out/Contents/Helpers/notch-island-hook"
    codesign --force --sign - "$out"
    codesign --verify --deep --strict "$out"
    if [ -e "$package" ]; then remove_app "$package"; fi
    [ ! -L "$package" ] || fail 'Unexpected package link'
    mv "$out" "$package"
    rmdir "$stage"
    echo "Built $package"
}
mode=${1:-install}
if [ $# -gt 0 ]; then shift; fi
if [ "$mode" = build ]; then build; exit 0; fi
stage_only=false
if [ "${AGENT_ISLAND_STAGING:-}" = 1 ]; then
    case "$home" in /private/tmp/island-install.????????) stage_only=true;; *) fail 'Staging requires a temporary test home';; esac
fi
for dir in "$home/Applications" "$base" "$base/bin" "$base/run" "$base/install"; do
    [ ! -L "$dir" ] || fail "Unexpected symlink: $dir"
done
case "$mode" in
    install)
        for agent in "$@"; do [ "$agent" = --login ] || validate "$agent"; done
        if [ -e "$link" ] || [ -L "$link" ]; then
            [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ] || fail "Existing hook not owned by Agent Island: $link"
        fi
        build
        mkdir -p "$home/Applications" "$base/bin" "$base/run"
        staged=$(mktemp -d "$home/Applications/.agent-island.XXXXXXXX")
        ditto "$package" "$staged/Agent Island.app"
        codesign --verify --deep --strict "$staged/Agent Island.app"
        if [ -e "$app" ]; then
            owned "$app"
            if ! $stage_only; then "$cli" --stop; fi
            mv "$app" "$staged/previous.app"
        fi
        [ ! -L "$app" ] || fail 'Unexpected app link'
        if ! mv "$staged/Agent Island.app" "$app"; then
            if [ -d "$staged/previous.app" ]; then mv "$staged/previous.app" "$app"; fi
            fail 'Install failed; previous version restored.'
        fi
        if [ -d "$staged/previous.app" ]; then
            owned "$staged/previous.app"
            rm -rf -- "${staged:?}/previous.app"
        fi
        rmdir "$staged"
        if [ ! -L "$link" ]; then ln -s "$target" "$link"; fi
        # Pay first-launch validation here, never with a real event.
        NOTCH_ISLAND_SOCKET=/dev/null/island.sock "$link" </dev/null
        for agent in "$@"; do
            if [ "$agent" = --login ]; then
                if ! $stage_only; then "$cli" --login on; fi
            else "$cli" --connect "$agent"; fi
        done
        if ! $stage_only; then open -g "$app"; fi
        echo "Installed $app";;
    connect|disconnect)
        owned "$app"
        [ $# -gt 0 ] || fail 'Specify at least one agent.'
        for agent in "$@"; do validate "$agent"; done
        for agent in "$@"; do "$cli" "--$mode" "$agent"; done;;
    uninstall)
        if [ ! -e "$app" ]; then
            if [ -d "$base/install" ] || [ -L "$link" ]; then fail 'Missing app with installation records. Re-run ./install.sh install before uninstall.'; fi
            exit 0
        fi
        owned "$app"
        "$cli" --check-dsh
        if ! $stage_only; then "$cli" --login off; "$cli" --stop; fi
        for agent in antigravity claude codex cursor gemini copilot opencode pi; do
            if [ -f "$base/install/$agent.json" ]; then "$cli" --disconnect "$agent"; fi
        done
        if [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; then unlink "$link"; fi
        remove_app "$app"
        rmdir "$base/install" "$base/bin" "$base/run" "$base" 2>/dev/null || :
        echo 'Uninstalled. Configuration backups retained.';;
    *) fail 'Usage: ./install.sh build | install [--login] [agents...] | connect AGENT | disconnect AGENT | uninstall';;
esac
