#!/bin/sh
# Direct shortcut to the Privacy & Security pane; never changes security settings.
set -eu
manual="苹果菜单 → 系统设置 → 隐私与安全性 → 向下到“安全性”区域 → 确认来源可信后点“仍要打开”"
open_tool() {
    if command -v open >/dev/null 2>&1; then open "$@"; return $?; fi
    return 127
}
for link in x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension x-apple.systempreferences:com.apple.preference.security; do
    if open_tool "$link" >/dev/null 2>&1; then
        echo "已直接打开“系统设置 → 隐私与安全性”。"
        echo "若因未公证应用被拦截：确认来源可信后，在“安全性”区域点“仍要打开”。本工具不会自动放行或修改系统安全设置。"
        exit 0
    fi
done
echo "无法自动打开系统设置。请手动打开：$manual" >&2
exit 1
