#!/bin/sh
# Agent Island offline install assistant for ordinary ZIP users.
# Regular user only; no security-setting changes, no Gatekeeper bypass, no host config edits.
set -eu
umask 077
cd "$(dirname "$0")"
root=$(pwd -P)
[ -n "${HOME:-}" ] && [ "$HOME" != / ] && [ "$(id -u)" != 0 ] || { echo '请使用普通用户账号运行本助手。' >&2; exit 1; }
home=$(realpath "$HOME" 2>/dev/null || printf '%s' "$HOME")
src="$root/Agent Island.app"
privacy_links="x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension x-apple.systempreferences:com.apple.preference.security"
manual="苹果菜单 → 系统设置 → 隐私与安全性 → 向下到“安全性”区域 → 确认来源可信后点“仍要打开”"
open_tool() {
    if command -v open >/dev/null 2>&1; then open "$@"; return $?; fi
    return 127
}
open_privacy() {
    for link in $privacy_links; do
        if open_tool "$link" >/dev/null 2>&1; then
            echo "已直接打开“系统设置 → 隐私与安全性”。"
            return 0
        fi
    done
    echo "无法自动打开系统设置。请手动打开：$manual" >&2
    return 1
}
is_owned_app() {
    [ -d "$1" ] && [ ! -L "$1" ] &&
    [ "$(realpath "$1" 2>/dev/null || :)" = "$1" ] &&
    [ "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null || :)" = local.agent-island ] &&
    [ -f "$1/Contents/Resources/agent-island.install" ]
}
[ -d "$src" ] && [ ! -L "$src" ] || { echo "未找到 Agent Island.app，请在解压后的 ZIP 目录运行本助手。" >&2; exit 1; }
[ "$(plutil -extract CFBundleIdentifier raw "$src/Contents/Info.plist" 2>/dev/null || :)" = local.agent-island ] || { echo "Agent Island.app 不是预期的应用包，未安装。" >&2; exit 1; }
[ -f "$src/Contents/Resources/agent-island.install" ] || { echo "Agent Island.app 缺少安装标记，不是完整应用包，未安装。" >&2; exit 1; }
codesign --verify --deep --strict "$src" >/dev/null 2>&1 || { echo "Agent Island.app 签名校验失败，未安装。请重新下载完整 ZIP。" >&2; exit 1; }
destdir="$home/Applications"
dest="$destdir/Agent Island.app"
[ ! -L "$destdir" ] || { echo "拒绝符号链接目录：$destdir" >&2; exit 1; }
mkdir -p "$destdir"
tree_state() {
    [ -d "$1" ] && [ ! -L "$1" ] || return 1
    (
        cd "$1" || exit 1
        find . -print | LC_ALL=C sort | while IFS= read -r path; do
            meta=$(/usr/bin/stat -f '%N|%d|%i|%HT|%Lp|%z|%Fm' "$path") || exit 1
            case "$meta" in
                *"|Regular File|"*)
                    sum=$(/usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}') || exit 1
                    printf '%s|%s\n' "$meta" "$sum";;
                *"|Symbolic Link|"*)
                    dest=$(readlink "$path") || exit 1
                    printf '%s|%s\n' "$meta" "$dest";;
                *) printf '%s\n' "$meta";;
            esac
        done
    ) | LC_ALL=C /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}'
}
target_existed=false
target_state=""
if [ -e "$dest" ] || [ -L "$dest" ]; then
    if ! is_owned_app "$dest"; then
        echo "目标位置已有其他文件、应用或非本助手安装的同 ID 包，未覆盖：$dest" >&2
        exit 1
    fi
    target_existed=true
    target_state=$(tree_state "$dest") || { echo "无法检查现有目标，未覆盖：$dest" >&2; exit 1; }
    [ -n "$target_state" ] || { echo "无法检查现有目标，未覆盖：$dest" >&2; exit 1; }
fi
work=$(mktemp -d "$destdir/.agent-island-assistant.XXXXXXXX")
backupdir=""
cleanup() {
    if [ -n "${backupdir:-}" ] && [ -d "$backupdir" ]; then
        if [ -e "$backupdir/previous.app" ] || [ -L "$backupdir/previous.app" ]; then
            if [ ! -e "$dest" ] && [ ! -L "$dest" ]; then
                if mv "$backupdir/previous.app" "$dest" 2>/dev/null; then
                    rmdir "$backupdir" 2>/dev/null || :
                    backupdir=""
                else
                    echo "警告：未能自动恢复原应用；原应用备份保留在：$backupdir/previous.app" >&2
                fi
            else
                echo "警告：恢复时目标位置被占用，未覆盖：${dest}；原应用备份保留在：${backupdir}/previous.app" >&2
            fi
        elif rmdir "$backupdir" 2>/dev/null; then
            backupdir=""
        else
            echo "警告：备份目录非空，已保留：$backupdir" >&2
        fi
    fi
    if [ -n "${work:-}" ] && [ -d "$work" ]; then rm -rf -- "${work:?}"; work=""; fi
}
trap cleanup EXIT
ditto "$src" "$work/Agent Island.app"
codesign --verify --deep --strict "$work/Agent Island.app" >/dev/null 2>&1 || { echo "复制后签名校验失败，未替换现有应用。" >&2; exit 1; }
# Re-check the live target immediately after copying, before touching anything.
if $target_existed; then
    if [ -L "$dest" ] || [ ! -d "$dest" ]; then
        echo "安装期间目标被替换为符号链接或非目录，已安全终止，未覆盖：$dest" >&2
        exit 1
    fi
    current_state=$(tree_state "$dest") || { echo "安装期间目标无法检查，已安全终止，未覆盖：$dest" >&2; exit 1; }
    if [ "$current_state" != "$target_state" ] || ! is_owned_app "$dest"; then
        echo "安装期间目标发生变化，已安全终止，未覆盖：$dest" >&2
        exit 1
    fi
else
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        echo "安装期间目标位置出现新对象，已安全终止，未覆盖：$dest" >&2
        exit 1
    fi
fi
if $target_existed; then
    backupdir=$(mktemp -d "$destdir/.agent-island-previous.XXXXXXXX")
    if [ -e "$backupdir/previous.app" ] || [ -L "$backupdir/previous.app" ]; then
        echo "备份位置出现未知对象，已安全终止，未覆盖：$backupdir/previous.app" >&2
        exit 1
    fi
    if ! mv "$dest" "$backupdir/previous.app"; then
        echo "安装失败：无法移走原应用，未覆盖：$dest" >&2
        exit 1
    fi
    moved_state=""
    if [ -L "$backupdir/previous.app" ] || [ ! -d "$backupdir/previous.app" ] ||
       ! moved_state=$(tree_state "$backupdir/previous.app") ||
       [ "$moved_state" != "$target_state" ] || ! is_owned_app "$backupdir/previous.app"; then
        echo "移入备份的对象与安装前不一致，已安全终止，未覆盖：${dest}；对象保留在：${backupdir}/previous.app" >&2
        backupdir=""
        exit 1
    fi
fi
if [ -e "$dest" ] || [ -L "$dest" ]; then
    echo "目标位置在安装期间被占用，已安全终止，未覆盖：$dest" >&2
    exit 1
fi
if ! mv "$work/Agent Island.app" "$dest"; then
    echo "安装失败，未替换现有应用。" >&2
    exit 1
fi
if [ -n "$backupdir" ]; then
    if [ "$(ls -A "$backupdir" 2>/dev/null || :)" = "previous.app" ]; then
        rm -rf -- "${backupdir:?}"
        backupdir=""
    else
        echo "警告：备份目录含额外对象，未删除，已保留：${backupdir}" >&2
        backupdir=""
    fi
fi
rm -rf -- "${work:?}"; work=""
echo "已复制到：${dest}（未修改系统安全设置，未移除隔离属性）。"
echo "只有确认来源可信才继续；若 macOS 首次拦截，下一步会直接打开“隐私与安全性”。"
# Trigger the normal first-open attempt so macOS can show the blocked prompt,
# then open Privacy & Security for the user's manual "仍要打开" confirmation.
open_tool "$dest" >/dev/null 2>&1 || true
if ! open_privacy; then
    echo "手动兜底：$manual" >&2
fi
echo "手动兜底路径：$manual"
echo "完成确认后，请从“应用程序”或 ~/Applications 打开 Agent Island。"
