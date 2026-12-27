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
[ -d "$src" ] && [ ! -L "$src" ] || { echo "未找到 Agent Island.app，请在解压后的 ZIP 目录运行本助手。" >&2; exit 1; }
[ "$(plutil -extract CFBundleIdentifier raw "$src/Contents/Info.plist" 2>/dev/null || :)" = local.agent-island ] || { echo "Agent Island.app 不是预期的应用包，未安装。" >&2; exit 1; }
codesign --verify --deep --strict "$src" >/dev/null 2>&1 || { echo "Agent Island.app 签名校验失败，未安装。请重新下载完整 ZIP。" >&2; exit 1; }
destdir="$home/Applications"
dest="$destdir/Agent Island.app"
[ ! -L "$destdir" ] || { echo "拒绝符号链接目录：$destdir" >&2; exit 1; }
mkdir -p "$destdir"
if [ -e "$dest" ] || [ -L "$dest" ]; then
    if [ ! -d "$dest" ] || [ -L "$dest" ] || [ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist" 2>/dev/null || :)" != local.agent-island ]; then
        echo "目标位置已有其他文件或应用，未覆盖：$dest" >&2
        exit 1
    fi
fi
stage=$(mktemp -d "$destdir/.agent-island-assistant.XXXXXXXX")
trap 'case "$stage" in "$destdir"/.agent-island-assistant.????????) rm -rf -- "$stage";; esac' EXIT
ditto "$src" "$stage/Agent Island.app"
codesign --verify --deep --strict "$stage/Agent Island.app" >/dev/null 2>&1 || { echo "复制后签名校验失败，未替换现有应用。" >&2; exit 1; }
if [ -e "$dest" ]; then mv "$dest" "$stage/previous.app"; fi
if ! mv "$stage/Agent Island.app" "$dest"; then
    if [ -d "$stage/previous.app" ]; then mv "$stage/previous.app" "$dest"; fi
    echo "安装失败，已恢复原应用。" >&2
    exit 1
fi
rm -rf -- "${stage:?}/previous.app"
rmdir "$stage"
stage=""
echo "已复制到：${dest}（未修改系统安全设置，未移除隔离属性）。"
echo "只有确认 ZIP 来源可信才继续；若 macOS 首次拦截，下一步会直接打开“隐私与安全性”。"
# Trigger the normal first-open attempt so macOS can show the blocked prompt,
# then open Privacy & Security for the user's manual "仍要打开" confirmation.
open_tool "$dest" >/dev/null 2>&1 || true
if ! open_privacy; then
    echo "手动兜底：$manual" >&2
fi
echo "手动兜底路径：$manual"
echo "完成确认后，请从“应用程序”或 ~/Applications 打开 Agent Island。"
