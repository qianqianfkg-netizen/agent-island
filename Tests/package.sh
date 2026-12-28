#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$(pwd -P)
base=${TMPDIR:-/tmp}
base=${base%/}
base=$(realpath "$base" 2>/dev/null || printf '%s' "$base")
export HOME=$(mktemp -d "$base/island-package.XXXXXXXX")
export AGENT_ISLAND_STAGING=1
conflict_active=0
conflict_target=""
conflict_saved=""
conflict_dir=""
cleanup_tests() {
    if [ "$conflict_active" = 1 ]; then
        if [ -L "$conflict_target" ] && [ "$(readlink "$conflict_target" 2>/dev/null || :)" = "$conflict_saved" ]; then
            rm -f -- "$conflict_target"
        fi
        if [ -f "$conflict_saved" ] && [ ! -e "$conflict_target" ] && [ ! -L "$conflict_target" ]; then
            mv "$conflict_saved" "$conflict_target" 2>/dev/null || :
        fi
        if [ -f "$conflict_saved" ]; then
            echo "警告：冲突测试未能恢复发布文件，备份保留在：$conflict_saved" >&2
        elif [ -n "$conflict_dir" ] && [ -d "$conflict_dir" ]; then
            rmdir "$conflict_dir" 2>/dev/null || :
        fi
    fi
    case "$(realpath "$HOME" 2>/dev/null || printf "%s" "$HOME")" in "$base"/island-package.????????) rm -rf -- "${HOME:?}";; esac
}
trap cleanup_tests EXIT
fail() { echo "$*" >&2; exit 1; }

sh ./package.sh > "$HOME/package.out"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
arch=$(uname -m)
main_name="Agent-Island-${version}-${arch}.zip"
dsh_name="dsh-agent-island.zip"
wb_name="workbuddy-agent-island.zip"
doubao_name="doubao-agent-island.zip"
for name in "$main_name" "$dsh_name" "$wb_name" "$doubao_name"; do
    zip="$root/build/$name"
    [ -f "$zip" ] || fail "Missing package: $zip"
    [ -f "$zip.sha256" ] || fail "Missing SHA-256 file: $name"
    grep -q "$name" "$HOME/package.out" || fail "Package output does not name $name"
    (cd "$root/build" && shasum -a 256 -c "$name.sha256" >/dev/null) || fail "SHA-256 mismatch: $name"
done
first_hashes=$(cd "$root/build" && cat "$main_name.sha256" "$dsh_name.sha256" "$wb_name.sha256" "$doubao_name.sha256")
sh ./package.sh > "$HOME/package2.out"
second_hashes=$(cd "$root/build" && cat "$main_name.sha256" "$dsh_name.sha256" "$wb_name.sha256" "$doubao_name.sha256")
[ "$first_hashes" = "$second_hashes" ] || fail 'Repeated packaging changed SHA-256'
echo 'Four package ZIPs, checksum files and deterministic rebuild passed'

# --- Main application ZIP ---
extract="$HOME/unzip"
mkdir -p "$extract"
ditto -x -k "$root/build/$main_name" "$extract"
app="$extract/Agent Island.app"
[ -d "$app" ] || fail 'ZIP did not extract Agent Island.app'
[ -f "$extract/INSTALL.md" ] || fail 'ZIP missing root INSTALL.md'
[ ! -e "$extract/__MACOSX" ] || fail 'ZIP contains __MACOSX metadata'
for absent in INSTALL.html 安装助手.command 打开隐私与安全性.command 打开隐私与安全性.webloc; do
    [ ! -e "$extract/$absent" ] || fail "Main ZIP must not include deprecated helper: $absent"
done
codesign --verify --deep --strict "$app"
plutil -lint "$app/Contents/Info.plist" >/dev/null
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.agent-island ] || fail 'Wrong bundle id'
[ "$(plutil -extract CFBundleIconFile raw "$app/Contents/Info.plist")" = AppIcon ] || fail 'Wrong CFBundleIconFile'
[ -x "$app/Contents/MacOS/NotchIsland" ] || fail 'Main executable not executable after extraction'
[ -x "$app/Contents/Helpers/notch-island-hook" ] || fail 'Hook helper not executable after extraction'
[ -f "$app/Contents/Resources/AppIcon.icns" ] || fail 'Missing AppIcon.icns'
cmp -s Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns" || fail 'Bundled AppIcon.icns differs'
[ -f "$app/Contents/Resources/LICENSE" ] || fail 'Missing LICENSE'
[ -f "$app/Contents/Resources/installation.md" ] || fail 'Missing bundled installation notes'
[ ! -e "$app/Contents/Resources/installation.html" ] || fail 'Main app must not bundle deprecated installation.html'
cmp -s docs/installation.md "$app/Contents/Resources/installation.md" || fail 'Bundled installation notes differ'
cmp -s docs/installation.md "$extract/INSTALL.md" || fail 'ZIP INSTALL.md differs'
cmp -s Resources/AgentIcons/doubao.png "$app/Contents/Resources/AgentIcons/doubao.png" || fail 'Packaged doubao fallback icon differs'
cmp -s Resources/AgentIcons/workbuddy.svg "$app/Contents/Resources/AgentIcons/workbuddy.svg" || fail 'Packaged workbuddy fallback icon differs'
[ -f "$app/Contents/Resources/AgentIcons/SOURCES.md" ] || fail 'Missing official icon sources'
[ -f "$app/Contents/Resources/integrations/pi/agent-island.js" ] || fail 'Missing Pi integration'
[ -f "$app/Contents/Resources/integrations/opencode/notch-island.js" ] || fail 'Missing OpenCode integration'
for absent in integrations/dsh-agent-island integrations/doubao-agent-island integrations/workbuddy-agent-island; do
    [ ! -e "$app/Contents/Resources/$absent" ] || fail "Main app must not bundle external plugin: $absent"
done
for section in 首次安装 安全边界 执行步骤 完成标准 升级 移除 已知限制; do
    grep -q "$section" "$extract/INSTALL.md" || fail "INSTALL.md missing section: $section"
done
if grep -Eq '方式一|方式二|手动安装' "$extract/INSTALL.md"; then fail 'INSTALL.md must stay a single-path agent runbook'; fi
for needle in '/Applications/Agent Island.app' 'com.apple.quarantine' 'No such xattr' 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security' '隐私与安全性' '仍要打开' 'AppTranslocation' '禁止'; do
    grep -q "$needle" "$extract/INSTALL.md" || fail "INSTALL.md missing: $needle"
done
case "$(lipo -archs "$app/Contents/MacOS/NotchIsland" 2>/dev/null)" in *"$arch"*) :;; *) fail "Package binary does not match host architecture $arch";; esac
case "$(lipo -archs "$app/Contents/Helpers/notch-island-hook" 2>/dev/null)" in *"$arch"*) :;; *) fail "Packaged helper does not match host architecture $arch";; esac
echo 'Main ZIP structure, signature, docs, icons, no external plugins and architecture passed'

# --- Standalone plugin ZIP structures, hidden manifests, exec bits and instructions ---
dsh_dir="$HOME/plugin-dsh"
mkdir -p "$dsh_dir"
ditto -x -k "$root/build/$dsh_name" "$dsh_dir"
for f in package.json index.js cordis.patch.yml icon.svg locale/zh.json locale/en.json INSTALL.md; do
    [ -f "$dsh_dir/$f" ] || fail "DSH ZIP missing $f"
done
[ ! -e "$dsh_dir/README.md" ] || fail 'DSH ZIP contains stale README'
cmp -s integrations/dsh-agent-island/index.js "$dsh_dir/index.js" || fail 'DSH ZIP index.js differs'
cmp -s integrations/dsh-agent-island/package.json "$dsh_dir/package.json" || fail 'DSH ZIP manifest differs'
cmp -s docs/dsh-agent-island.INSTALL.md "$dsh_dir/INSTALL.md" || fail 'DSH ZIP INSTALL.md differs'
node - "$dsh_dir/package.json" "$dsh_dir/INSTALL.md" <<'NODE'
const fs = require('node:fs')
const manifest = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'))
if (manifest.version !== '1.1.0') throw new Error('DSH version must be 1.1.0')
if (manifest.engines?.dsh !== '^0.3.0-rc.1 || ^0.4.0-rc.1') throw new Error('DSH engines range changed')
if (manifest.dsh?.bundle?.patch !== './cordis.patch.yml' || !manifest.dsh?.bundle?.platforms?.includes('darwin')) throw new Error('DSH bundle manifest invalid')
const install = fs.readFileSync(process.argv[3], 'utf8')
if (!install.includes('本地目录') || !install.includes('授权')) throw new Error('DSH INSTALL.md missing host confirmation steps')
NODE

wb_dir="$HOME/plugin-workbuddy"
mkdir -p "$wb_dir"
ditto -x -k "$root/build/$wb_name" "$wb_dir"
for f in .codebuddy-plugin/marketplace.json plugins/agent-island/.codebuddy-plugin/plugin.json \
         plugins/agent-island/hooks/hooks.json plugins/agent-island/hooks/agent-island.sh INSTALL.md; do
    [ -f "$wb_dir/$f" ] || fail "WorkBuddy ZIP missing $f"
done
[ -x "$wb_dir/plugins/agent-island/hooks/agent-island.sh" ] || fail 'WorkBuddy ZIP lost script executable bit'
[ ! -e "$wb_dir/plugins/agent-island/README.md" ] || fail 'WorkBuddy ZIP contains stale README'
cmp -s integrations/workbuddy-agent-island/.codebuddy-plugin/marketplace.json "$wb_dir/.codebuddy-plugin/marketplace.json" || fail 'WorkBuddy marketplace differs'
cmp -s integrations/workbuddy-agent-island/plugins/agent-island/.codebuddy-plugin/plugin.json "$wb_dir/plugins/agent-island/.codebuddy-plugin/plugin.json" || fail 'WorkBuddy plugin manifest differs'
cmp -s docs/workbuddy-agent-island.INSTALL.md "$wb_dir/INSTALL.md" || fail 'WorkBuddy INSTALL.md differs'
grep -q 'CODEBUDDY_PLUGIN_ROOT' "$wb_dir/plugins/agent-island/hooks/hooks.json" || fail 'WorkBuddy hooks missing plugin root'
grep -q -- '--agent workbuddy' "$wb_dir/plugins/agent-island/hooks/agent-island.sh" || fail 'WorkBuddy script missing agent flag'
node - "$wb_dir/.codebuddy-plugin/marketplace.json" "$wb_dir/plugins/agent-island/.codebuddy-plugin/plugin.json" <<'NODE'
const fs = require('node:fs')
const market = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'))
const plugin = JSON.parse(fs.readFileSync(process.argv[3], 'utf8'))
if (plugin.version !== '1.1.0' || market.plugins?.[0]?.version !== '1.1.0') throw new Error('WorkBuddy version must be 1.1.0')
if (market.plugins?.[0]?.source !== './plugins/agent-island') throw new Error('WorkBuddy marketplace source changed')
NODE

doubao_dir="$HOME/plugin-doubao"
mkdir -p "$doubao_dir"
ditto -x -k "$root/build/$doubao_name" "$doubao_dir"
for f in plugin.json com.doubao/hooks/hooks.json com.doubao/hooks/agent-island.sh INSTALL.md; do
    [ -f "$doubao_dir/$f" ] || fail "Doubao ZIP missing $f"
done
[ -x "$doubao_dir/com.doubao/hooks/agent-island.sh" ] || fail 'Doubao ZIP lost script executable bit'
[ ! -e "$doubao_dir/README.md" ] || fail 'Doubao ZIP contains stale README'
cmp -s integrations/doubao-agent-island/plugin.json "$doubao_dir/plugin.json" || fail 'Doubao manifest differs'
cmp -s docs/doubao-agent-island.INSTALL.md "$doubao_dir/INSTALL.md" || fail 'Doubao INSTALL.md differs'
grep -q -- '--agent doubao' "$doubao_dir/com.doubao/hooks/agent-island.sh" || fail 'Doubao script missing agent flag'
node - "$doubao_dir/plugin.json" "$doubao_dir/INSTALL.md" <<'NODE'
const fs = require('node:fs')
const manifest = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'))
if (manifest.version !== '1.1.0') throw new Error('Doubao version must be 1.1.0')
const install = fs.readFileSync(process.argv[3], 'utf8')
if (!install.includes('上传') || !install.includes('授权') || !install.includes('原生探针')) throw new Error('Doubao INSTALL.md missing upload/probe instructions')
NODE
echo 'Standalone DSH, WorkBuddy and Doubao plugin ZIPs passed'

# --- Packaged app CLI with real probe validation/repair, rollback and external notices ---
runtime="$HOME/runtime"
mkdir -p "$runtime/Applications"
ditto "$app" "$runtime/Applications/Agent Island.app"
rt_app="$runtime/Applications/Agent Island.app"
rt_cli="$rt_app/Contents/MacOS/NotchIsland"
HOME="$runtime" "$rt_cli" --connect claude > "$HOME/connect.out" 2> "$HOME/connect.err"
grep -q '接入成功' "$HOME/connect.out" || fail 'Packaged app failed to connect Claude'
[ -f "$runtime/.claude/settings.json" ] || fail 'Packaged app did not write isolated Claude config'
grep -q 'notch-island-hook' "$runtime/.claude/settings.json" || fail 'Hook command missing'
[ -L "$runtime/.notch-island/bin/notch-island-hook" ] || fail 'CLI connect did not create the native probe'
[ "$(readlink "$runtime/.notch-island/bin/notch-island-hook")" = "$rt_app/Contents/Helpers/notch-island-hook" ] || fail 'CLI probe target wrong'
cp "$runtime/.claude/settings.json" "$HOME/claude.connected"
rm "$runtime/.notch-island/bin/notch-island-hook"
HOME="$runtime" "$rt_cli" --connect claude > "$HOME/repair.out" 2> "$HOME/repair.err"
grep -q '原生探针' "$HOME/repair.out" || fail 'Connected+missing probe repair did not mention probe'
grep -q '已安装/修复' "$HOME/repair.out" || fail 'Connected+missing probe repair did not happen'
[ -L "$runtime/.notch-island/bin/notch-island-hook" ] || fail 'Connected+missing probe repair did not recreate link'
cmp -s "$runtime/.claude/settings.json" "$HOME/claude.connected" || fail 'Probe repair rewrote host config'
HOME="$runtime" "$rt_cli" --disconnect claude > "$HOME/disconnect.out"
[ ! -e "$runtime/.claude/settings.json" ] || fail 'Packaged app did not restore Claude config'
[ -L "$runtime/.notch-island/bin/notch-island-hook" ] || fail 'Disconnect removed shared probe'

rm "$runtime/.notch-island/bin/notch-island-hook"
mkdir -p "$runtime/.codex"
printf 'broken\n' > "$runtime/.codex/hooks.json"
if HOME="$runtime" "$rt_cli" --connect codex > "$HOME/codex-rollback.out" 2> "$HOME/codex-rollback.err"; then
    fail 'CLI connect should fail on invalid host config'
fi
[ ! -e "$runtime/.notch-island/bin/notch-island-hook" ] || fail 'Failed CLI connect did not roll back new probe'
[ ! -e "$runtime/.codex/hooks.json.bak-agent-island" ] || fail 'Failed CLI connect wrote backup'
[ ! -e "$runtime/.notch-island/install/codex.json" ] || fail 'Failed CLI connect wrote receipt'
rm "$runtime/.codex/hooks.json"
mkdir -p "$runtime/.notch-island/bin"
printf 'unknown-probe\n' > "$runtime/.notch-island/bin/notch-island-hook"
chmod 755 "$runtime/.notch-island/bin/notch-island-hook"
if HOME="$runtime" "$rt_cli" --connect pi > "$HOME/pi-conflict.out" 2> "$HOME/pi-conflict.err"; then
    fail 'CLI connect should fail on unknown probe path'
fi
grep -q 'unknown-probe' "$runtime/.notch-island/bin/notch-island-hook" || fail 'CLI connect overwrote unknown probe'
[ ! -e "$runtime/.pi/agent/extensions/agent-island.js" ] || fail 'CLI connect wrote Pi config after probe conflict'
rm "$runtime/.notch-island/bin/notch-island-hook"
HOME="$runtime" "$rt_cli" --connect pi > "$HOME/pi.out"
cmp -s "$runtime/.pi/agent/extensions/agent-island.js" "$rt_app/Contents/Resources/integrations/pi/agent-island.js" || fail 'Packaged Pi integration differs'
HOME="$runtime" "$rt_cli" --disconnect pi > "$HOME/pi-off.out"
[ ! -e "$runtime/.pi/agent/extensions/agent-island.js" ] || fail 'Packaged app did not disconnect Pi'

# Old external CLI args are friendly notices and never delete legacy exports/backups/host configs.
mkdir -p "$runtime/.notch-island/export/doubao/doubao-agent-island" "$runtime/.notch-island/export/doubao/doubao-agent-island.bak-agent-island" "$runtime/.dsh/profiles/desktop"
printf 'pkg-export-sentinel\n' > "$runtime/.notch-island/export/doubao/doubao-agent-island/README.md"
printf 'pkg-backup-sentinel\n' > "$runtime/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md"
printf '{"dependencies":{"dsh-agent-island":"0.9.0"}}\n' > "$runtime/.dsh/profiles/desktop/package.json"
cp "$runtime/.dsh/profiles/desktop/package.json" "$HOME/dsh.pkg.orig"
for agent in dsh doubao workbuddy; do
    HOME="$runtime" "$rt_cli" --connect "$agent" > "$HOME/pkg-$agent.out" 2> "$HOME/pkg-$agent.err"
    grep -q '跳过' "$HOME/pkg-$agent.out"
    grep -q '独立下载 ZIP' "$HOME/pkg-$agent.out"
    grep -q 'INSTALL.md' "$HOME/pkg-$agent.out"
    if grep -q '接入成功' "$HOME/pkg-$agent.out"; then fail "Packaged $agent connect claimed success"; fi
    HOME="$runtime" "$rt_cli" --disconnect "$agent" > "$HOME/pkg-$agent-off.out" 2> "$HOME/pkg-$agent-off.err"
    grep -q '跳过' "$HOME/pkg-$agent-off.out"
    if grep -q '：已断开' "$HOME/pkg-$agent-off.out"; then fail "Packaged $agent disconnect claimed disconnected"; fi
done
cmp -s "$runtime/.dsh/profiles/desktop/package.json" "$HOME/dsh.pkg.orig" || fail 'External CLI modified DSH config'
[ ! -e "$runtime/.dsh/profiles/desktop/package.json.bak-agent-island" ] || fail 'External CLI backed up DSH config'
grep -q 'pkg-export-sentinel' "$runtime/.notch-island/export/doubao/doubao-agent-island/README.md" || fail 'External CLI deleted legacy export'
grep -q 'pkg-backup-sentinel' "$runtime/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md" || fail 'External CLI deleted legacy backup'

# Same-location manual upgrade keeps the probe link usable.
rm -rf "$runtime/Applications/Agent Island.app"
ditto "$app" "$runtime/Applications/Agent Island.app"
[ -x "$runtime/.notch-island/bin/notch-island-hook" ] || fail 'Probe broken after same-location replacement'
[ "$(readlink "$runtime/.notch-island/bin/notch-island-hook")" = "$runtime/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" ] || fail 'Probe link changed after upgrade'
codesign --verify --deep --strict "$runtime/Applications/Agent Island.app"

# A preflight output conflict must fail before replacing any existing package/hash pair.
# Keep the temporary backup inside build/ (never in the auto-deleted HOME) and restore
# it on exit/interrupt so the published artifact can never be lost.
conflict_dir=$(mktemp -d "$root/build/conflict-save.XXXXXXXX")
conflict_target="$root/build/$dsh_name"
conflict_saved="$conflict_dir/$dsh_name"
mv "$conflict_target" "$conflict_saved"
ln -s "$conflict_saved" "$conflict_target"
conflict_active=1
main_before=$(cat "$root/build/$main_name.sha256")
if sh ./package.sh > "$HOME/package-fail.out" 2> "$HOME/package-fail.err"; then
    fail 'Packaging should fail on output symlink conflict'
fi
[ "$(cat "$root/build/$main_name.sha256")" = "$main_before" ] || fail 'Failed packaging changed existing main hash'
(cd "$root/build" && shasum -a 256 -c "$main_name.sha256" >/dev/null) || fail 'Failed packaging left mismatched main zip/hash'
[ -L "$root/build/$dsh_name" ] || fail 'Failed packaging replaced conflicting symlink'
rm "$conflict_target"
mv "$conflict_saved" "$conflict_target"
conflict_active=0
rmdir "$conflict_dir" 2>/dev/null || :
conflict_dir=""
conflict_target=""
conflict_saved=""
grep -q 'Refusing existing package symlink' "$HOME/package-fail.err"

# Failed publish plus failed restore mv must keep the backup directory and report it.
old_dsh_hash=$(cd "$root/build" && shasum -a 256 "$dsh_name" | awk '{print $1}')
old_main_hash=$(cat "$root/build/$main_name.sha256")
fail_mv="$HOME/stub-mv-publish-fail"
mkdir -p "$fail_mv"
cat > "$fail_mv/mv" <<'SH'
#!/bin/sh
if [ "$#" -eq 2 ] && [ "$2" = "${FAIL_TARGET:?}" ]; then
    case "$1" in
        */zip.*/"$FAIL_NAME") exit 1;;
        */backup.*/"$FAIL_NAME") exit 1;;
    esac
fi
exec /bin/mv "$@"
SH
chmod 755 "$fail_mv/mv"
if PATH="$fail_mv:$PATH" FAIL_TARGET="$root/build/$dsh_name" FAIL_NAME="$dsh_name" sh ./package.sh > "$HOME/package-restore-fail.out" 2> "$HOME/package-restore-fail.err"; then
    fail 'Packaging should fail when publish and restore both fail'
fi
grep -q 'Failed to replace package output' "$HOME/package-restore-fail.err" || fail 'Failed packaging missing replacement error'
[ "$(cat "$root/build/$main_name.sha256")" = "$old_main_hash" ] || fail 'Failed packaging restore changed main hash'
preserved_backup=""
for b in "$root/build"/backup.*; do
    [ -d "$b" ] || continue
    if [ -f "$b/$dsh_name" ]; then
        [ "$(shasum -a 256 "$b/$dsh_name" | awk '{print $1}')" = "$old_dsh_hash" ] || fail 'Preserved backup differs from original package'
        preserved_backup="$b"
    fi
done
[ -n "$preserved_backup" ] || fail 'Failed publish rollback deleted unrecovered backup'
grep -Fq "$preserved_backup" "$HOME/package-restore-fail.err" || fail 'Failed publish rollback did not report preserved backup path'
mv "$preserved_backup/$dsh_name" "$root/build/$dsh_name"
rmdir "$preserved_backup" 2>/dev/null || :
for name in "$main_name" "$dsh_name" "$wb_name" "$doubao_name"; do
    (cd "$root/build" && shasum -a 256 -c "$name.sha256" >/dev/null) || fail "Restored package checksum mismatch: $name"
done
echo 'Packaged CLI probe flow, external notice preservation, same-location upgrade and failure atomicity passed'
echo 'Packaged ZIP extraction, signature, architecture, docs, plugin ZIPs and checksum verification passed'
