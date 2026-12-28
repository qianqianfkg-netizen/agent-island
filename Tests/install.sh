#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
base=${TMPDIR:-/tmp}
base=${base%/}
base=$(realpath "$base" 2>/dev/null || printf '%s' "$base")
export HOME=$(mktemp -d "$base/island-install.XXXXXXXX")
export AGENT_ISLAND_STAGING=1
trap 'case "$(realpath "$HOME" 2>/dev/null || printf "%s" "$HOME")" in "$base"/island-install.????????) rm -rf -- "${HOME:?}";; esac' EXIT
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
test -f "$HOME/Applications/Agent Island.app/Contents/Resources/installation.md"
test ! -e "$HOME/Applications/Agent Island.app/Contents/Resources/installation.html"
test -f "$HOME/Applications/Agent Island.app/Contents/Resources/AgentIcons/doubao.png"
test -f "$HOME/Applications/Agent Island.app/Contents/Resources/AgentIcons/workbuddy.svg"
test ! -e "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/dsh-agent-island"
test ! -e "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/doubao-agent-island"
test ! -e "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/workbuddy-agent-island"
test ! -e "$HOME/.codex/hooks.json"
cmp "$HOME/.claude/settings.json.bak-agent-island" "$HOME/claude.backup.sentinel"
./install.sh install
test -x "$HOME/.notch-island/bin/notch-island-hook"

# Legacy export directories, old backups and host configs must never be deleted or altered by external CLI args.
mkdir -p "$HOME/.notch-island/export/doubao/doubao-agent-island" "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island"
printf 'legacy-export-sentinel\n' > "$HOME/.notch-island/export/doubao/doubao-agent-island/README.md"
printf 'legacy-backup-sentinel\n' > "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md"
mkdir -p "$HOME/.dsh/profiles/desktop"
printf '%s\n' '{"dependencies":{"dsh-agent-island":"0.9.0"},"keep":true}' > "$HOME/.dsh/profiles/desktop/package.json"
cp "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh.orig"
for agent in dsh doubao workbuddy; do
    ./install.sh connect "$agent" > "$HOME/$agent.out" 2> "$HOME/$agent.err"
    grep -q '跳过' "$HOME/$agent.out"
    grep -q '独立下载 ZIP' "$HOME/$agent.out"
    grep -q 'INSTALL.md' "$HOME/$agent.out"
    if grep -q '接入成功' "$HOME/$agent.out"; then echo "$agent connect must not claim success" >&2; exit 1; fi
    ./install.sh disconnect "$agent" > "$HOME/$agent-off.out" 2> "$HOME/$agent-off.err"
    grep -q '跳过' "$HOME/$agent-off.out"
    if grep -q '：已断开' "$HOME/$agent-off.out"; then echo "$agent disconnect must not claim disconnected" >&2; exit 1; fi
done
cmp "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh.orig"
test ! -e "$HOME/.dsh/profiles/desktop/package.json.bak-agent-island"
cmp "$HOME/.notch-island/export/doubao/doubao-agent-island/README.md" - <<'SENT'
legacy-export-sentinel
SENT
cmp "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md" - <<'SENT'
legacy-backup-sentinel
SENT
./install.sh connect doubao workbuddy > "$HOME/plugins-batch.out" 2> "$HOME/plugins-batch.err"
grep -q '跳过：.*doubao' "$HOME/plugins-batch.out"
grep -q '跳过：.*workbuddy' "$HOME/plugins-batch.out"
echo 'External plugin CLI notices preserve legacy exports, backups and DSH config passed'

# install.sh must intercept external connect/disconnect before calling any app CLI,
# including an older app whose --disconnect would delete legacy export directories.
old_cli="$HOME/Applications/Agent Island.app/Contents/MacOS/NotchIsland"
mv "$old_cli" "$HOME/NotchIsland.real"
old_args="$HOME/old-cli-args.log"
: > "$old_args"
cat > "$old_cli" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "${OLD_CLI_LOG:?}"
case " $* " in
    *" dsh "*|*" doubao "*|*" workbuddy "*)
        printf 'OLD-CLI-RECEIVED-EXTERNAL\n' >&2
        exit 1;;
esac
case "$1" in
    --connect) printf '%s：接入成功。\n' "$2";;
    --disconnect) printf '%s：已断开。\n' "$2";;
esac
SH
chmod 755 "$old_cli"
OLD_CLI_LOG="$old_args" ./install.sh connect dsh doubao workbuddy claude > "$HOME/old-mix-connect.out" 2> "$HOME/old-mix-connect.err"
grep -q '^dsh：跳过自动接入' "$HOME/old-mix-connect.out"
grep -q '^doubao：跳过自动接入' "$HOME/old-mix-connect.out"
grep -q '^workbuddy：跳过自动接入' "$HOME/old-mix-connect.out"
grep -q '独立下载 ZIP' "$HOME/old-mix-connect.out"
grep -q 'INSTALL.md' "$HOME/old-mix-connect.out"
grep -q '结果：成功： claude；跳过： dsh doubao workbuddy；失败：无' "$HOME/old-mix-connect.out"
[ "$(cat "$old_args")" = "--connect claude" ] || { echo 'old app CLI received external connect args' >&2; exit 1; }
if grep -q 'OLD-CLI-RECEIVED-EXTERNAL' "$HOME/old-mix-connect.out" "$HOME/old-mix-connect.err"; then
    echo 'old app CLI was invoked for external connect' >&2; exit 1
fi
OLD_CLI_LOG="$old_args" ./install.sh disconnect dsh doubao workbuddy > "$HOME/old-mix-disconnect.out" 2> "$HOME/old-mix-disconnect.err"
grep -q '^dsh：跳过自动移除' "$HOME/old-mix-disconnect.out"
grep -q '^doubao：跳过自动移除' "$HOME/old-mix-disconnect.out"
grep -q '^workbuddy：跳过自动移除' "$HOME/old-mix-disconnect.out"
grep -q '结果：成功：无；跳过： dsh doubao workbuddy；失败：无' "$HOME/old-mix-disconnect.out"
[ "$(cat "$old_args")" = "--connect claude" ] || { echo 'old app CLI received external disconnect args' >&2; exit 1; }
if grep -q '：已断开' "$HOME/old-mix-disconnect.out"; then echo 'external disconnect must not claim disconnected' >&2; exit 1; fi
cmp "$HOME/.notch-island/export/doubao/doubao-agent-island/README.md" - <<'SENT'
legacy-export-sentinel
SENT
cmp "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh.orig"
mv "$HOME/NotchIsland.real" "$old_cli"
echo 'install.sh pre-intercept for external agents before invoking app CLI passed'

# Connected config + missing native probe: CLI connect repairs the probe without rewriting config.
rm "$HOME/.notch-island/bin/notch-island-hook"
cp "$HOME/.claude/settings.json" "$HOME/claude.connected"
./install.sh connect claude > "$HOME/repair.out" 2> "$HOME/repair.err"
grep -q '原生探针' "$HOME/repair.out"
grep -q '已安装/修复' "$HOME/repair.out"
test -L "$HOME/.notch-island/bin/notch-island-hook"
cmp "$HOME/.claude/settings.json" "$HOME/claude.connected"
# Invalid host config + missing probe: attach fails and rolls back the newly created probe.
rm "$HOME/.notch-island/bin/notch-island-hook"
mkdir -p "$HOME/.codex"
printf 'broken\n' > "$HOME/.codex/hooks.json"
if ./install.sh connect codex > "$HOME/rollback.out" 2> "$HOME/rollback.err"; then
    echo 'codex connect should fail on invalid config' >&2; exit 1
fi
test ! -e "$HOME/.notch-island/bin/notch-island-hook"
test ! -e "$HOME/.codex/hooks.json.bak-agent-island"
test ! -e "$HOME/.notch-island/install/codex.json"
cmp "$HOME/.codex/hooks.json" - <<'BROKEN'
broken
BROKEN
rm "$HOME/.codex/hooks.json"
./install.sh connect codex > "$HOME/codex.out"
grep -q '设置 > Hooks' "$HOME/codex.out"
grep -q '/hooks' "$HOME/codex.out"
# Existing unknown probe path is refused without touching it or writing config.
rm "$HOME/.notch-island/bin/notch-island-hook"
printf 'unknown-probe\n' > "$HOME/.notch-island/bin/notch-island-hook"
chmod 755 "$HOME/.notch-island/bin/notch-island-hook"
if ./install.sh connect cursor > "$HOME/probe-conflict.out" 2> "$HOME/probe-conflict.err"; then
    echo 'cursor connect should fail on conflicting probe path' >&2; exit 1
fi
grep -q '同名探针文件\|无法确认归属' "$HOME/probe-conflict.err"
cmp "$HOME/.notch-island/bin/notch-island-hook" - <<'UNKNOWN'
unknown-probe
UNKNOWN
test ! -e "$HOME/.cursor/hooks.json"
rm "$HOME/.notch-island/bin/notch-island-hook"
./install.sh install > "$HOME/restore-probe.out"
test -L "$HOME/.notch-island/bin/notch-island-hook"
echo 'Probe repair, failed-connect rollback and conflicting probe refusal passed'

./install.sh connect cursor gemini copilot > "$HOME/connect.out"
./install.sh disconnect antigravity
cmp "$HOME/.gemini/config/hooks.json" "$HOME/.gemini/config/hooks.json.bak-agent-island"
./install.sh connect antigravity

# Old managed Pi extension: refused without overwrite, upgrade hint, then disconnect/connect upgrades.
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
grep -q '清理旧收据' "$HOME/hint.err"
cmp "$pi" "$HOME/pi.old"
for locale in en_US.UTF-8 zh_CN.UTF-8; do
    ./install.sh disconnect cursor > /dev/null
    if LC_ALL="$locale" /bin/sh -u ./install.sh connect cursor pi > "$HOME/batch-$locale.out" 2> "$HOME/batch-$locale.err"; then
        echo "batch connect failure under $locale should exit nonzero" >&2; exit 1
    fi
    /usr/bin/python3 - "$HOME/batch-$locale.out" "$HOME/batch-$locale.err" <<'PY'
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

# Manually edited managed Pi: both connect/disconnect preserve file; hint requires moving file then clearing receipt.
printf '%s\n' '// user manual edit' > "$pi"
cp "$pi" "$HOME/pi.manual"
if ./install.sh connect pi > "$HOME/manual-connect.out" 2> "$HOME/manual-connect.err"; then
    echo 'manually edited Pi extension should not be overwritten' >&2; exit 1
fi
grep -q '手动修改' "$HOME/manual-connect.err"
grep -q '备份' "$HOME/manual-connect.err"
grep -q '手动移走' "$HOME/manual-connect.err"
grep -q '清理旧收据' "$HOME/manual-connect.err"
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
cp "$pi" "$HOME/pi.manual.bak"
rm "$pi"
./install.sh disconnect pi > "$HOME/manual-disconnect-ok.out"
./install.sh connect pi > "$HOME/manual-connect-ok.out"
cmp "$pi" "$HOME/Applications/Agent Island.app/Contents/Resources/integrations/pi/agent-island.js"
cmp "$HOME/pi.manual.bak" "$HOME/pi.manual"
echo 'Manual Pi edit preserved; backup/move/disconnect/connect recovery passed'

# Legacy Pi extension with no receipt: connect refuses with backup/move instructions, disconnect skips.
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

# Both /private/var and /var spellings of a temporary HOME must connect/disconnect with a stable app copy.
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
        mkdir -p "$target/Applications"
        ditto "$HOME/Applications/Agent Island.app" "$target/Applications/Agent Island.app"
        HOME="$target" "$target/Applications/Agent Island.app/Contents/MacOS/NotchIsland" --connect claude > "$HOME/alias-$first-connect.out" 2> "$HOME/alias-$first-connect.err"
        test -f "$HOME/alias-home-$first/.claude/settings.json"
        test -L "$HOME/alias-home-$first/.notch-island/bin/notch-island-hook"
        HOME="$target" "$target/Applications/Agent Island.app/Contents/MacOS/NotchIsland" --disconnect claude > "$HOME/alias-$first-disconnect.out" 2> "$HOME/alias-$first-disconnect.err"
        test ! -e "$HOME/alias-home-$first/.claude/settings.json"
    done
    echo 'Private-var and var temporary HOME connect/disconnect passed'
fi

# Managed probe link from another stable app folder is accepted and retargeted; unknown links are refused intact.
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
cmp "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh.orig"
cmp "$HOME/.notch-island/export/doubao/doubao-agent-island/README.md" - <<'SENT'
legacy-export-sentinel
SENT
cmp "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md" - <<'SENT'
legacy-backup-sentinel
SENT
echo 'Staged installation, probe repair/rollback, external preservation, Pi recovery, batch recovery and uninstall passed'
