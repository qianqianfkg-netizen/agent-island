#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
base=${TMPDIR:-/tmp}
base=${base%/}
base=$(realpath "$base" 2>/dev/null || printf '%s' "$base")
export HOME=$(mktemp -d "$base/island-install.XXXXXXXX")
export AGENT_ISLAND_STAGING=1
trap 'case "$(realpath "$HOME")" in "$base"/island-install.????????) rm -rf -- "${HOME:?}";; esac' EXIT
mkdir -p "$HOME/.gemini/config" "$HOME/.claude"
printf '%s\n' '{"keep":{"enabled":false}}' > "$HOME/.gemini/config/hooks.json"
printf '%s\n' '{"statusLine":{"type":"command","command":"echo mine"}}' > "$HOME/.claude/settings.json"
cp "$HOME/.claude/settings.json" "$HOME/claude.orig"
printf '%s\n' 'user-backup-sentinel' > "$HOME/.claude/settings.json.bak-agent-island"
cp "$HOME/.claude/settings.json.bak-agent-island" "$HOME/claude.backup.sentinel"
./install.sh install antigravity claude opencode pi
test -x "$HOME/.notch-island/bin/notch-island-hook"
test -f "$HOME/.config/opencode/plugins/agent-island.js"
test -f "$HOME/.pi/agent/extensions/agent-island.js"
test -f "$HOME/Applications/Agent Island.app/Contents/Resources/installation.html"
test ! -e "$HOME/.codex/hooks.json"
cmp "$HOME/.claude/settings.json.bak-agent-island" "$HOME/claude.backup.sentinel"
./install.sh install
test -x "$HOME/.notch-island/bin/notch-island-hook"
# DSH helper from the installed app backs up config and locates the bundled plugin,
# but reports skipped/pending instead of false install success.
mkdir -p "$HOME/.dsh/profiles/desktop"
printf '%s\n' '{"dependencies":{}}' > "$HOME/.dsh/profiles/desktop/package.json"
cp "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh.orig"
./install.sh connect dsh > "$HOME/dsh.out" 2> "$HOME/dsh.err"
grep -q '跳过' "$HOME/dsh.out"
grep -q '跳过：.*dsh' "$HOME/dsh.out"
grep -q "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/dsh-agent-island" "$HOME/dsh.out"
grep -q '本地目录' "$HOME/dsh.out"
if grep -q '接入成功' "$HOME/dsh.out"; then
    echo 'DSH connect must not claim connection success' >&2; exit 1
fi
cmp "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh.orig"
cmp "$HOME/.dsh/profiles/desktop/package.json.bak-agent-island" "$HOME/dsh.orig"
rm -rf "$HOME/.dsh"
# Plugin-based hosts: no host app -> fail without export; fake app -> prepare export,
# backup old export, never claim connection success; disconnect cleans owned export.
if ./install.sh connect doubao > "$HOME/doubao-none.out" 2> "$HOME/doubao-none.err"; then
    echo 'doubao connect should fail without host app' >&2; exit 1
fi
grep -q '未检测到' "$HOME/doubao-none.err"
grep -q '未导出或修改任何配置' "$HOME/doubao-none.err"
test ! -e "$HOME/.notch-island/export/doubao"
mkdir -p "$HOME/Applications/DoubaoWork.app/Contents" "$HOME/Applications/WorkBuddy.app/Contents"
printf '<plist><dict/></plist>\n' > "$HOME/Applications/DoubaoWork.app/Contents/Info.plist"
printf '<plist><dict/></plist>\n' > "$HOME/Applications/WorkBuddy.app/Contents/Info.plist"
test -f "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/doubao-agent-island/plugin.json"
test -f "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/workbuddy-agent-island/.codebuddy-plugin/marketplace.json"
./install.sh connect doubao > "$HOME/doubao.out" 2> "$HOME/doubao.err"
grep -q '跳过' "$HOME/doubao.out"
grep -q '不代表安装完成' "$HOME/doubao.out"
grep -q '配置预览' "$HOME/doubao.out"
grep -q 'UserPromptSubmit' "$HOME/doubao.out"
grep -q 'doubao-agent-island.zip' "$HOME/doubao.out"
if grep -q '接入成功' "$HOME/doubao.out"; then echo 'doubao connect must not claim success' >&2; exit 1; fi
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island/plugin.json"
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island/com.doubao/hooks/hooks.json"
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island.zip"
printf 'tampered-doubao\n' > "$HOME/.notch-island/export/doubao/doubao-agent-island/README.md"
./install.sh connect doubao > "$HOME/doubao2.out" 2> "$HOME/doubao2.err"
grep -q '已备份旧导出包' "$HOME/doubao2.out"
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md"
cmp "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md" - <<'EOF'
tampered-doubao
EOF
./install.sh disconnect doubao > "$HOME/doubao-off.out" 2> "$HOME/doubao-off.err"
grep -q '跳过自动移除' "$HOME/doubao-off.out"
test ! -e "$HOME/.notch-island/export/doubao/doubao-agent-island"
test ! -e "$HOME/.notch-island/export/doubao/doubao-agent-island.zip"
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md"
./install.sh connect workbuddy > "$HOME/workbuddy.out" 2> "$HOME/workbuddy.err"
grep -q '跳过' "$HOME/workbuddy.out"
grep -q '不代表安装完成' "$HOME/workbuddy.out"
grep -q '插件市场' "$HOME/workbuddy.out"
grep -q '/plugin marketplace add' "$HOME/workbuddy.out"
grep -q 'agent-island@agent-island-local' "$HOME/workbuddy.out"
if grep -q '接入成功' "$HOME/workbuddy.out"; then echo 'workbuddy connect must not claim success' >&2; exit 1; fi
test -f "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island/.codebuddy-plugin/marketplace.json"
test -f "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island/plugins/agent-island/.codebuddy-plugin/plugin.json"
test -f "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island/plugins/agent-island/hooks/hooks.json"
test -f "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island.zip"
./install.sh connect doubao workbuddy > "$HOME/plugins-batch.out" 2> "$HOME/plugins-batch.err"
grep -q '跳过：.*doubao' "$HOME/plugins-batch.out"
grep -q '跳过：.*workbuddy' "$HOME/plugins-batch.out"
./install.sh disconnect workbuddy > "$HOME/workbuddy-off.out" 2> "$HOME/workbuddy-off.err"
grep -q '跳过自动移除' "$HOME/workbuddy-off.out"
test ! -e "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island"
echo 'Doubao Work and WorkBuddy plugin export, backup, batch skip and cleanup passed'
./install.sh connect codex cursor gemini copilot > "$HOME/connect.out"
grep -q '设置 > Hooks' "$HOME/connect.out"
grep -q '/hooks' "$HOME/connect.out"
./install.sh disconnect antigravity
cmp "$HOME/.gemini/config/hooks.json" "$HOME/.gemini/config/hooks.json.bak-agent-island"
./install.sh connect antigravity

# Old managed Pi extension: refused without overwrite, upgrade hint appears, then
# explicit disconnect + connect upgrades it. A batch connect failure still reports
# success/failure/skip and recovery while keeping successful items.
pi="$HOME/.pi/agent/extensions/agent-island.js"
printf '%s\n' '// old agent-island extension notch-island-hook' > "$pi"
cp "$pi" "$HOME/pi.old"
/usr/bin/python3 - "$pi" "$HOME/.notch-island/install/pi.json" <<'PY'
import base64, hashlib, json, sys
data = open(sys.argv[1], 'rb').read()
with open(sys.argv[2], 'w') as f:
    json.dump({'installed': base64.b64encode(hashlib.sha256(data).digest()).decode()}, f)
PY
if ./install.sh connect pi > "$HOME/pi-fail.out" 2> "$HOME/pi-fail.err"; then
    echo 'stale Pi extension should require explicit upgrade' >&2; exit 1
fi
grep -q 'disconnect pi' "$HOME/pi-fail.err"
grep -q 'connect pi' "$HOME/pi-fail.err"
cmp "$pi" "$HOME/pi.old"
./install.sh install > "$HOME/hint.out" 2> "$HOME/hint.err"
grep -q '旧版' "$HOME/hint.err"
grep -q 'disconnect pi' "$HOME/hint.err"
cmp "$pi" "$HOME/pi.old"
for locale in en_US.UTF-8 zh_CN.UTF-8; do
    ./install.sh disconnect cursor > /dev/null
    if LC_ALL="$locale" /bin/sh -u ./install.sh connect cursor pi > "$HOME/batch-$locale.out" 2> "$HOME/batch-$locale.err"; then
        echo "batch connect failure under $locale should exit nonzero" >&2; exit 1
    fi
    /usr/bin/python3 - "$HOME/batch-$locale.out" "$HOME/batch-$locale.err" "$locale" <<'PY'
import sys
out = open(sys.argv[1], 'rb').read().decode('utf-8')
err = open(sys.argv[2], 'rb').read().decode('utf-8')
assert '成功：' in out and 'cursor' in out, out
assert '跳过：' in out, out
assert '失败：' in (out + err) and 'pi' in (out + err), out + err
assert '恢复：' in err and './install.sh connect pi' in err, err
PY
    grep -q '成功：.*cursor' "$HOME/batch-$locale.out"
    grep -q '失败：.*pi' "$HOME/batch-$locale.err" || grep -q '失败：.*pi' "$HOME/batch-$locale.out"
    grep -q '恢复：' "$HOME/batch-$locale.err"
    test -f "$HOME/.cursor/hooks.json"
    cmp "$pi" "$HOME/pi.old"
    cmp "$HOME/.claude/settings.json.bak-agent-island" "$HOME/claude.backup.sentinel"
done
echo 'UTF-8 batch partial-failure output and recovery hints passed'
./install.sh disconnect pi > "$HOME/pi-disconnect.out"
test ! -e "$pi"
./install.sh connect pi > "$HOME/pi-connect.out"
cmp "$pi" "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/pi/agent-island.js"
echo 'Managed stale Pi upgrade and batch partial-failure recovery passed'

# Manually edited managed Pi extension: both connect and disconnect refuse to touch it
# and give executable backup/move/clear-receipt instructions instead of a dead loop.
printf '%s\n' '// user manual edit' > "$pi"
cp "$pi" "$HOME/pi.manual"
if ./install.sh connect pi > "$HOME/manual-connect.out" 2> "$HOME/manual-connect.err"; then
    echo 'manually edited Pi extension should not be overwritten' >&2; exit 1
fi
grep -q '手动修改' "$HOME/manual-connect.err"
grep -q '备份' "$HOME/manual-connect.err"
grep -q '手动移走' "$HOME/manual-connect.err"
if grep -q '先断开再重新接入' "$HOME/manual-connect.err"; then
    echo 'manual Pi hint must not form a disconnect loop' >&2; exit 1
fi
cmp "$pi" "$HOME/pi.manual"
if ./install.sh disconnect pi > "$HOME/manual-disconnect.out" 2> "$HOME/manual-disconnect.err"; then
    echo 'manually edited Pi extension should not be removed' >&2; exit 1
fi
grep -q '手动修改' "$HOME/manual-disconnect.err"
grep -q '备份' "$HOME/manual-disconnect.err"
grep -q '手动移走' "$HOME/manual-disconnect.err"
cmp "$pi" "$HOME/pi.manual"
# Follow the hint: back up to a new path, move the file, clear the old receipt, reconnect.
cp "$pi" "$HOME/pi.manual.bak"
rm "$pi"
./install.sh disconnect pi > "$HOME/manual-disconnect-ok.out"
./install.sh connect pi > "$HOME/manual-connect-ok.out"
cmp "$pi" "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/pi/agent-island.js"
cmp "$HOME/pi.manual.bak" "$HOME/pi.manual"
echo 'Manual Pi edit preserved; backup/move/disconnect/connect recovery passed'

# Legacy Pi extension with no receipt: connect refuses with backup/move instructions,
# disconnect skips with the same actionable hint, then backup/move/connect recovers.
rm "$HOME/.notch-island/install/pi.json"
printf '%s\n' '// legacy old pi extension no receipt notch-island-hook' > "$pi"
cp "$pi" "$HOME/pi.noreceipt"
if ./install.sh connect pi > "$HOME/noreceipt-connect.out" 2> "$HOME/noreceipt-connect.err"; then
    echo 'legacy Pi extension without receipt should not be overwritten' >&2; exit 1
fi
grep -q '无安装收据' "$HOME/noreceipt-connect.err"
grep -q '备份' "$HOME/noreceipt-connect.err"
grep -q '手动移走' "$HOME/noreceipt-connect.err"
cmp "$pi" "$HOME/pi.noreceipt"
./install.sh disconnect pi > "$HOME/noreceipt-disconnect.out" 2> "$HOME/noreceipt-disconnect.err"
grep -q '跳过' "$HOME/noreceipt-disconnect.out"
grep -q '备份' "$HOME/noreceipt-disconnect.out"
grep -q '手动移走' "$HOME/noreceipt-disconnect.out"
cmp "$pi" "$HOME/pi.noreceipt"
cp "$pi" "$HOME/pi.noreceipt.bak"
rm "$pi"
./install.sh connect pi > "$HOME/noreceipt-connect-ok.out"
cmp "$pi" "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/pi/agent-island.js"
cmp "$HOME/pi.noreceipt.bak" "$HOME/pi.noreceipt"
echo 'No-receipt legacy Pi hint, skip and backup/move/connect recovery passed'

# Both /private/var and /var spellings of a temporary HOME must connect/disconnect,
# including when the config parent directory does not exist yet.
app_cli="$HOME/Applications/Agent Island.app/Contents/MacOS/NotchIsland"
alias_home=""
case "$HOME" in
    /private/*) alias_home=${HOME#/private};;
    /var/*|/tmp/*) alias_home=/private$HOME;;
esac
if [ -n "$alias_home" ]; then
    for first in alias real; do
        mkdir -p "$HOME/alias-home-$first"
        if [ "$first" = alias ]; then
            target="$alias_home/alias-home-$first"
        else
            target="$HOME/alias-home-$first"
        fi
        HOME="$target" "$app_cli" --connect claude > "$HOME/alias-$first-connect.out" 2> "$HOME/alias-$first-connect.err"
        test -f "$HOME/alias-home-$first/.claude/settings.json"
        HOME="$target" "$app_cli" --disconnect claude > "$HOME/alias-$first-disconnect.out" 2> "$HOME/alias-$first-disconnect.err"
        test ! -e "$HOME/alias-home-$first/.claude/settings.json"
    done
    echo 'Private-var and var temporary HOME connect/disconnect passed'
fi

# A valid managed probe link from another stable app folder (e.g. /Applications) is
# accepted by an explicit source install and retargeted; unknown links are refused intact.
alt="$HOME/Applications/Agent Island Alt.app"
mkdir -p "$alt/Contents/Helpers" "$alt/Contents/Resources"
cp "$HOME/Applications/Agent Island.app/Contents/Info.plist" "$alt/Contents/"
cp "$HOME/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" "$alt/Contents/Helpers/"
touch "$alt/Contents/Resources/agent-island.install"
chmod 755 "$alt/Contents/Helpers/notch-island-hook"
ln -sfn "$alt/Contents/Helpers/notch-island-hook" "$HOME/.notch-island/bin/notch-island-hook"
./install.sh install > "$HOME/alt-install.out"
[ "$(readlink "$HOME/.notch-island/bin/notch-island-hook")" = "$HOME/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" ]
rm -rf "$alt"
unknown="$HOME/unknown-hook"
printf 'not ours\n' > "$unknown"
rm "$HOME/.notch-island/bin/notch-island-hook"
ln -s "$unknown" "$HOME/.notch-island/bin/notch-island-hook"
if ./install.sh install > "$HOME/unknown-install.out" 2> "$HOME/unknown-install.err"; then
    echo 'unknown hook link should be refused' >&2; exit 1
fi
grep -q 'Existing hook not owned' "$HOME/unknown-install.err"
[ "$(readlink "$HOME/.notch-island/bin/notch-island-hook")" = "$unknown" ]
rm "$HOME/.notch-island/bin/notch-island-hook"
ln -s "$HOME/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" "$HOME/.notch-island/bin/notch-island-hook"
echo 'Managed probe link compatibility and unknown-link refusal passed'

./install.sh uninstall
cmp "$HOME/.gemini/config/hooks.json" "$HOME/.gemini/config/hooks.json.bak-agent-island"
cmp "$HOME/.claude/settings.json" "$HOME/claude.orig"
cmp "$HOME/.claude/settings.json.bak-agent-island" "$HOME/claude.backup.sentinel"
test ! -L "$HOME/.notch-island/bin/notch-island-hook"
test ! -e "$HOME/Applications/Agent Island.app"
test ! -e "$HOME/.config/opencode/plugins/agent-island.js"
test ! -e "$HOME/.pi/agent/extensions/agent-island.js"
test ! -e "$HOME/.codex/hooks.json"
test ! -e "$HOME/.notch-island/export/doubao/doubao-agent-island"
test ! -e "$HOME/.notch-island/export/doubao/doubao-agent-island.zip"
test ! -e "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island"
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md"
echo 'Staged installation, registration, stale Pi upgrade, manual/no-receipt Pi recovery, batch recovery and rollback passed'
