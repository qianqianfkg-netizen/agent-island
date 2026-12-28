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
is_owned_app() {
    [ -d "$1" ] && [ ! -L "$1" ] && [ "$(realpath "$1")" = "$1" ] &&
    [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null || :)" = local.agent-island ] &&
    [ -f "$1/Contents/Resources/agent-island.install" ]
}
owned() { is_owned_app "$1" || fail "Refusing unrelated path: $1"; }
probe_link_owned() {
    [ -L "$link" ] || return 1
    p=$(readlink "$link") || return 1
    [ "$p" = "$target" ] && return 0
    case "$p" in */Contents/Helpers/notch-island-hook) :;; *) return 1;; esac
    [ -x "$p" ] || return 1
    app_path=${p%/Contents/Helpers/notch-island-hook}
    is_owned_app "$app_path" || return 1
    [ "$(dirname "$app_path")" = /Applications ] || [ "$(dirname "$app_path")" = "$home/Applications" ]
}
remove_app() {
    case "$1" in "$package"|"$app") owned "$1";; *) fail 'Unexpected app path';; esac
    rm -rf -- "${1:?}"
}
validate() {
    case "$1" in antigravity|claude|codex|cursor|gemini|copilot|opencode|pi|dsh|doubao|workbuddy) :;; *) fail "Unknown agent: $1";; esac
}
external_notice() {
    agent=$1; connecting=$2
    case "$agent" in
        dsh) name='DSH'; zip='dsh-agent-island.zip';;
        doubao) name='豆包工作'; zip='doubao-agent-island.zip';;
        workbuddy) name='WorkBuddy'; zip='workbuddy-agent-island.zip';;
    esac
    if [ "$connecting" = 1 ]; then
        printf '%s：跳过自动接入（%s 插件为独立下载 ZIP %s，不再随主应用分发；当前不代表已接入）。\n' "$agent" "$name" "$zip"
        printf '请按包内 INSTALL.md 在宿主插件管理中完成确认/授权/上传。\n'
    else
        printf '%s：跳过自动移除（%s 插件为独立下载 ZIP %s，不再随主应用分发；当前不代表已断开）。\n' "$agent" "$name" "$zip"
        printf '请在 %s 插件管理中停用/卸载 agent-island；已有插件导出目录和备份原样保留，请按包内 INSTALL.md 处理。\n' "$name"
    fi
    printf '本应用不检测 %s 版本或配置，不导出/压缩/校验插件，不会上传账号，也不会删除任何旧导出目录、未知文件或用户备份。\n' "$name"
}
run_agents() {
    mode=$1; shift
    ok=""; skipped=""; failed=""
    for agent in "$@"; do
        if [ "$mode" = connect ] || [ "$mode" = disconnect ]; then
            case "$agent" in
                dsh|doubao|workbuddy)
                    if [ "$mode" = connect ]; then external_notice "$agent" 1; else external_notice "$agent" 0; fi
                    skipped="$skipped $agent"
                    continue;;
            esac
        fi
        if out=$("$cli" "--$mode" "$agent" 2>&1); then
            printf '%s\n' "$out"
            case "$out" in *跳过*) skipped="$skipped $agent";; *) ok="$ok $agent";; esac
        else
            printf '%s\n' "$out" >&2
            failed="$failed $agent"
        fi
    done
    echo "结果：成功：${ok:-无}；跳过：${skipped:-无}；失败：${failed:-无}"
    if [ -n "$failed" ]; then
        echo "恢复：失败项未写入或覆盖配置，已有备份保留；修正后可重试 ./install.sh ${mode}${failed}。Pi 扩展请按上方提示处理：托管旧版可先 disconnect pi 再 connect pi；手改或无收据旧文件请先备份并手动移走后再 connect pi。" >&2
        return 1
    fi
}
pi_upgrade_hint() {
    packaged="$app/Contents/Resources/integrations/pi/agent-island.js"
    user="$home/.pi/agent/extensions/agent-island.js"
    if [ -f "$user" ] && [ -f "$packaged" ] && ! cmp -s "$user" "$packaged"; then
        echo "提示：检测到旧版或已修改的 Pi 扩展，未自动改写：$user" >&2
        echo "跳过自动更新。托管旧版升级：先执行 ./install.sh disconnect pi && ./install.sh connect pi；如已被手动修改，请先自行备份到新路径（不要覆盖已有备份），手动移走或删除该文件；如有旧安装收据，先执行 ./install.sh disconnect pi 清理旧收据，再执行 ./install.sh connect pi。无安装收据的旧文件备份并移走后直接 connect pi。失败恢复：已成功的接入保留，失败项未改写配置，备份不会覆盖。" >&2
    fi
}
build() {
    # Tests run multiple staging installs/packaging checks against unchanged sources.
    # Reuse the already-built bundle only in isolated staging runs and only when no
    # packaged input is newer than the existing app binary.
    if [ "${AGENT_ISLAND_STAGING:-}" = 1 ] && [ -d "$package" ] &&
       [ -x "$package/Contents/MacOS/NotchIsland" ] &&
       [ -z "$(find "$root/Sources" "$root/Resources/AgentIcons" "$root/Resources/AppIcon.icns" \
            "$root/Info.plist" "$root/docs/installation.md" "$root/docs/installation.html" \
            "$root/integrations/pi" "$root/integrations/opencode" \
            -newer "$package/Contents/MacOS/NotchIsland" -print -quit 2>/dev/null)" ]; then
        echo "Built $package (reused staging build)"
        return 0
    fi
    if build_out=$(swift build -c release -q ${SWIFTPM_FLAGS:-} 2>&1); then
        bin=$(swift build -c release --show-bin-path ${SWIFTPM_FLAGS:-})
    else
        case "$build_out" in
            *"Unexpected build state"*|*"Operation not permitted"*|*"output-file-map.json"*|*"CreateBuildDescription"*)
                mkdir -p "$root/.build/manual-release"
                swiftc -O -package-name island -module-name Shared -emit-library -static -emit-module -emit-module-path "$root/.build/manual-release/Shared.swiftmodule" "$root"/Sources/Shared/*.swift -o "$root/.build/manual-release/libShared.a"
                swiftc -O -package-name island -module-name NotchIsland -I "$root/.build/manual-release" -L "$root/.build/manual-release" -lShared "$root"/Sources/App/*.swift -o "$root/.build/manual-release/NotchIsland"
                swiftc -O -package-name island -module-name NotchIslandHook -I "$root/.build/manual-release" -L "$root/.build/manual-release" -lShared "$root"/Sources/Hook/main.swift -o "$root/.build/manual-release/notch-island-hook"
                bin="$root/.build/manual-release";;
            *) printf '%s\n' "$build_out" >&2; return 1;;
        esac
    fi
    mkdir -p "$root/build"
    [ "$(realpath "$root/build")" = "$root/build" ] || fail 'Unexpected build link'
    stage=$(mktemp -d "$root/build/stage.XXXXXXXX")
    out="$stage/Agent Island.app"
    mkdir -p "$out/Contents/MacOS" "$out/Contents/Helpers" "$out/Contents/Resources/integrations" "$out/Contents/Resources/AgentIcons"
    cp "$bin/NotchIsland" "$out/Contents/MacOS/"
    cp "$bin/notch-island-hook" "$out/Contents/Helpers/"
    cp Info.plist "$out/Contents/"
    [ -f Resources/AppIcon.icns ] || fail 'Missing Resources/AppIcon.icns'
    cp Resources/AppIcon.icns "$out/Contents/Resources/AppIcon.icns"
    cp LICENSE "$out/Contents/Resources/"
    cp docs/installation.md "$out/Contents/Resources/installation.md"
    cp docs/installation.html "$out/Contents/Resources/installation.html"
    cp Resources/AgentIcons/doubao.png Resources/AgentIcons/workbuddy.svg Resources/AgentIcons/SOURCES.md "$out/Contents/Resources/AgentIcons/"
    cp -R integrations/opencode integrations/pi "$out/Contents/Resources/integrations/"
    touch "$out/Contents/Resources/agent-island.install"
    chmod -R u+rwX,go+rX "$out"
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
    tmpbase=${TMPDIR:-/tmp}
    tmpbase=$(realpath "$tmpbase" 2>/dev/null || printf '%s' "$tmpbase")
    tmpbase=${tmpbase%/}
    case "$home" in /private/tmp/island-install.????????|/tmp/island-install.????????|"$tmpbase"/island-install.????????) stage_only=true;; *) fail 'Staging requires a temporary test home';; esac
fi
for dir in "$home/Applications" "$base" "$base/bin" "$base/run" "$base/install"; do
    [ ! -L "$dir" ] || fail "Unexpected symlink: $dir"
done
case "$mode" in
    install)
        for agent in "$@"; do [ "$agent" = --login ] || validate "$agent"; done
        if [ -e "$link" ] || [ -L "$link" ]; then
            probe_link_owned || fail "Existing hook not owned by Agent Island: $link"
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
        if [ -L "$link" ] && [ "$(readlink "$link")" != "$target" ]; then unlink "$link"; fi
        if [ ! -L "$link" ]; then
            [ ! -e "$link" ] || fail "Existing hook not owned by Agent Island: $link"
            ln -s "$target" "$link"
        fi
        # Pay first-launch validation here, never with a real event.
        NOTCH_ISLAND_SOCKET=/dev/null/island.sock "$link" </dev/null
        pi_upgrade_hint
        login_failed=false
        agents=""
        for arg in "$@"; do
            if [ "$arg" = --login ]; then
                if $stage_only; then
                    echo "跳过：--login（暂存安装不启用登录项）"
                elif "$cli" --login on; then
                    echo "成功：--login"
                else
                    echo "失败：--login（可稍后执行 ./install.sh install --login 重试）" >&2
                    login_failed=true
                fi
            else
                agents="$agents $arg"
            fi
        done
        connect_failed=false
        if [ -n "$agents" ]; then
            # shellcheck disable=SC2086
            if ! run_agents connect $agents; then connect_failed=true; fi
        fi
        if $connect_failed || $login_failed; then
            echo "恢复：失败项未改写配置，备份保留；修正后重试 ./install.sh connect <agent> 或 ./install.sh install --login。" >&2
            exit 1
        fi
        if ! $stage_only; then open -g "$app"; fi
        echo "Installed $app";;
    connect|disconnect)
        owned "$app"
        [ $# -gt 0 ] || fail 'Specify at least one agent.'
        for agent in "$@"; do validate "$agent"; done
        if ! run_agents "$mode" "$@"; then exit 1; fi;;
    uninstall)
        if [ ! -e "$app" ]; then
            if [ -d "$base/install" ] || [ -L "$link" ]; then fail 'Missing app with installation records. Re-run ./install.sh install before uninstall.'; fi
            exit 0
        fi
        owned "$app"
        if ! $stage_only; then "$cli" --login off; "$cli" --stop; fi
        for agent in antigravity claude codex cursor gemini copilot opencode pi; do
            if [ -f "$base/install/$agent.json" ]; then "$cli" --disconnect "$agent"; fi
        done
        # Never delete legacy plugin export directories or user backups here.
        if [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; then unlink "$link"; fi
        remove_app "$app"
        rmdir "$base/install" "$base/bin" "$base/run" "$base" 2>/dev/null || :
        echo 'Uninstalled. Configuration backups retained.';;
    *) fail 'Usage: ./install.sh build | install [--login] [agents...] | connect AGENT | disconnect AGENT | uninstall';;
esac
