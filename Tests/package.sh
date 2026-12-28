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
[ -f "$extract/INSTALL.html" ] || fail 'ZIP missing root INSTALL.html'
[ -x "$extract/安装助手.command" ] || fail 'ZIP missing executable install assistant'
[ -x "$extract/打开隐私与安全性.command" ] || fail 'ZIP missing executable Privacy & Security shortcut'
[ -f "$extract/打开隐私与安全性.webloc" ] || fail 'ZIP missing Privacy & Security webloc'
[ ! -e "$extract/__MACOSX" ] || fail 'ZIP contains __MACOSX metadata'
cmp -s docs/install-assistant.command "$extract/安装助手.command" || fail 'ZIP install assistant differs'
cmp -s docs/open-privacy-security.command "$extract/打开隐私与安全性.command" || fail 'ZIP Privacy & Security shortcut differs'
cmp -s docs/open-privacy-security.webloc "$extract/打开隐私与安全性.webloc" || fail 'ZIP Privacy & Security webloc differs'
plutil -lint "$extract/打开隐私与安全性.webloc" >/dev/null
for helper in "$extract/安装助手.command" "$extract/打开隐私与安全性.command" "$extract/打开隐私与安全性.webloc"; do
    grep -q 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' "$helper" || fail "Privacy & Security entry missing fixed link: $helper"
done
if grep -Eq 'sudo|xattr|spctl|--master-disable|defaults write com.apple.LaunchServices' "$extract/安装助手.command" "$extract/打开隐私与安全性.command"; then
    fail 'ZIP install helpers must not bypass Gatekeeper or security settings'
fi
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
[ -f "$app/Contents/Resources/installation.html" ] || fail 'Missing bundled HTML installation notes'
cmp -s docs/installation.md "$app/Contents/Resources/installation.md" || fail 'Bundled installation notes differ'
cmp -s docs/installation.md "$extract/INSTALL.md" || fail 'ZIP INSTALL.md differs'
cmp -s docs/installation.html "$app/Contents/Resources/installation.html" || fail 'Bundled HTML installation notes differ'
cmp -s docs/installation.html "$extract/INSTALL.html" || fail 'ZIP INSTALL.html differs'
cmp -s Resources/AgentIcons/doubao.png "$app/Contents/Resources/AgentIcons/doubao.png" || fail 'Packaged doubao fallback icon differs'
cmp -s Resources/AgentIcons/workbuddy.svg "$app/Contents/Resources/AgentIcons/workbuddy.svg" || fail 'Packaged workbuddy fallback icon differs'
[ -f "$app/Contents/Resources/AgentIcons/SOURCES.md" ] || fail 'Missing official icon sources'
[ -f "$app/Contents/Resources/integrations/pi/agent-island.js" ] || fail 'Missing Pi integration'
[ -f "$app/Contents/Resources/integrations/opencode/notch-island.js" ] || fail 'Missing OpenCode integration'
for absent in integrations/dsh-agent-island integrations/doubao-agent-island integrations/workbuddy-agent-island; do
    [ ! -e "$app/Contents/Resources/$absent" ] || fail "Main app must not bundle external plugin: $absent"
done
for section in 首次安装 升级 移除 已知限制; do
    grep -q "$section" "$extract/INSTALL.md" || fail "INSTALL.md missing section: $section"
done
for needle in 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' '隐私与安全性' '手动路径' '仍要打开' 'AppTranslocation' '~/Applications' '位置问题' '安全拦截'; do
    grep -q "$needle" "$extract/INSTALL.html" || fail "INSTALL.html missing: $needle"
done
if grep -Eq 'https?://|<script' "$extract/INSTALL.html"; then fail 'INSTALL.html must stay offline without scripts or network links'; fi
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

# --- ZIP root helpers work offline with stub open ---
stub="$HOME/stub-bin"
mkdir -p "$stub"
cat > "$stub/open" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "${OPEN_LOG:?}"
[ "${OPEN_FAIL:-0}" = 1 ] && exit 1
exit 0
SH
chmod 755 "$stub/open"
: > "$HOME/open.log"
PATH="$stub:$PATH" OPEN_LOG="$HOME/open.log" "$extract/打开隐私与安全性.command" > "$HOME/privacy.out"
grep -q 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' "$HOME/open.log" || fail 'Privacy shortcut did not open fixed Settings link'
grep -q '隐私与安全性' "$HOME/privacy.out" || fail 'Privacy shortcut missing confirmation output'
if PATH="$stub:$PATH" OPEN_LOG="$HOME/open.log" OPEN_FAIL=1 "$extract/打开隐私与安全性.command" > "$HOME/privacy-fail.out" 2> "$HOME/privacy-fail.err"; then
    fail 'Privacy shortcut should exit nonzero when open fails'
fi
grep -q '手动' "$HOME/privacy-fail.err" || fail 'Privacy shortcut missing manual fallback output'

assistant_home="$HOME/assistant-home"
mkdir -p "$assistant_home"
: > "$HOME/open.log"
PATH="$stub:$PATH" OPEN_LOG="$HOME/open.log" HOME="$assistant_home" "$extract/安装助手.command" > "$HOME/assistant.out" 2> "$HOME/assistant.err"
[ -d "$assistant_home/Applications/Agent Island.app" ] || fail 'Install assistant did not copy app to ~/Applications'
codesign --verify --deep --strict "$assistant_home/Applications/Agent Island.app"
grep -q 'Agent Island.app' "$HOME/assistant.out" || fail 'Install assistant missing destination output'
grep -q 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' "$HOME/open.log" || fail 'Install assistant did not open Privacy & Security'
grep -q '仍要打开' "$HOME/assistant.out" || fail 'Install assistant missing Open Anyway guidance'

other_home="$HOME/assistant-other"
mkdir -p "$other_home/Applications/Agent Island.app/Contents"
printf 'sentinel\n' > "$other_home/Applications/Agent Island.app/keep"
if PATH="$stub:$PATH" OPEN_LOG="$HOME/open.log" HOME="$other_home" "$extract/安装助手.command" > "$HOME/assistant-other.out" 2> "$HOME/assistant-other.err"; then
    fail 'Install assistant overwrote unrelated destination'
fi
grep -q 'sentinel' "$other_home/Applications/Agent Island.app/keep" || fail 'Install assistant damaged unrelated destination'

# Same bundle ID but no ownership marker must never be overwritten.
sameid_home="$HOME/assistant-sameid"
mkdir -p "$sameid_home/Applications/Agent Island.app/Contents/Resources"
printf '%s\n' '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.agent-island</string></dict></plist>' > "$sameid_home/Applications/Agent Island.app/Contents/Info.plist"
printf 'same-id-sentinel\n' > "$sameid_home/Applications/Agent Island.app/Contents/Resources/keep"
if PATH="$stub:$PATH" OPEN_LOG="$HOME/open.log" HOME="$sameid_home" "$extract/安装助手.command" > "$HOME/assistant-sameid.out" 2> "$HOME/assistant-sameid.err"; then
    fail 'Install assistant overwrote same-ID unowned app'
fi
grep -q 'same-id-sentinel' "$sameid_home/Applications/Agent Island.app/Contents/Resources/keep" || fail 'Same-ID unowned app damaged'

# Rollback success and rollback failure must preserve the previous app.
rb_home="$HOME/assistant-rollback"
mkdir -p "$rb_home/Applications"
ditto "$app" "$rb_home/Applications/Agent Island.app"
printf 'old-version-sentinel\n' > "$rb_home/Applications/Agent Island.app/Contents/Resources/old-version-sentinel"
cat > "$stub/mv" <<'SH'
#!/bin/sh
if [ "$#" -eq 2 ] && [ "$2" = "${ROLLBACK_DEST:-}" ]; then
    case "$1" in
        */.agent-island-assistant.*/"Agent Island.app") exit 1;;
        */.agent-island-previous.*/previous.app) [ "${ROLLBACK_FAIL_BACK:-0}" = 1 ] && exit 1;;
    esac
fi
exec /bin/mv "$@"
SH
chmod 755 "$stub/mv"
if PATH="$stub:$PATH" OPEN_LOG="$HOME/open.log" ROLLBACK_DEST="$rb_home/Applications/Agent Island.app" HOME="$rb_home" "$extract/安装助手.command" > "$HOME/rollback.out" 2> "$HOME/rollback.err"; then
    fail 'Install assistant should fail when replacing staged app fails'
fi
grep -q 'old-version-sentinel' "$rb_home/Applications/Agent Island.app/Contents/Resources/old-version-sentinel" || fail 'Rollback success did not restore previous app'
if PATH="$stub:$PATH" OPEN_LOG="$HOME/open.log" ROLLBACK_DEST="$rb_home/Applications/Agent Island.app" ROLLBACK_FAIL_BACK=1 HOME="$rb_home" "$extract/安装助手.command" > "$HOME/rollback-fail.out" 2> "$HOME/rollback-fail.err"; then
    fail 'Install assistant should fail when both replace and rollback fail'
fi
preserved=""
for f in "$rb_home/Applications"/.agent-island-previous.*/previous.app/Contents/Resources/old-version-sentinel; do
    [ -f "$f" ] && preserved="$f"
done
[ -n "$preserved" ] || fail 'Rollback failure deleted previous.app instead of preserving it'
rm -f "$stub/mv"

# Target appearing/changing/symlink during ditto must abort without overwriting.
dstub="$HOME/stub-ditto"
mkdir -p "$dstub"
cat > "$dstub/ditto" <<'SH'
#!/bin/sh
/usr/bin/ditto "$@" || exit $?
case "${DITTO_MODE:-}" in
    new)
        mkdir -p "${DITTO_TARGET:?}/Contents/Resources"
        printf 'new-target-sentinel\n' > "$DITTO_TARGET/Contents/Resources/keep";;
    symlink)
        rm -rf -- "$DITTO_TARGET"
        ln -s "${DITTO_REPLACE:?}" "$DITTO_TARGET";;
    mutate)
        printf 'changed-during-ditto\n' > "${DITTO_TARGET:?}/Contents/Resources/changed";;
    chmod)
        chmod -x "${DITTO_TARGET:?}/Contents/Helpers/notch-island-hook";;
    same)
        target="${DITTO_TARGET:?}/Contents/Resources/old-version-sentinel"
        printf 'new-version-sentinel\n' > "$target"
        touch -r "${DITTO_MTIME_REF:?}" "$target";;
esac
SH
chmod 755 "$dstub/ditto"

new_home="$HOME/assistant-new-target"
mkdir -p "$new_home"
if PATH="$dstub:$stub:$PATH" DITTO_MODE=new DITTO_TARGET="$new_home/Applications/Agent Island.app" OPEN_LOG="$HOME/open.log" HOME="$new_home" "$extract/安装助手.command" > "$HOME/new-target.out" 2> "$HOME/new-target.err"; then
    fail 'Install assistant overwrote target that appeared during ditto'
fi
grep -q 'new-target-sentinel' "$new_home/Applications/Agent Island.app/Contents/Resources/keep" || fail 'Install assistant damaged newly appeared target'
grep -q '新对象\|已安全终止' "$HOME/new-target.err" || fail 'Install assistant missing new-target abort message'
if ls -d "$new_home/Applications"/.agent-island-assistant.* >/dev/null 2>&1; then fail 'Install assistant left staging directory after new-target abort'; fi

sym_home="$HOME/assistant-symlink-target"
mkdir -p "$sym_home/Applications"
/usr/bin/ditto "$app" "$sym_home/Applications/Agent Island.app"
outside="$sym_home/outside"
mkdir -p "$outside"
printf 'outside-sentinel\n' > "$outside/keep"
if PATH="$dstub:$stub:$PATH" DITTO_MODE=symlink DITTO_TARGET="$sym_home/Applications/Agent Island.app" DITTO_REPLACE="$outside" OPEN_LOG="$HOME/open.log" HOME="$sym_home" "$extract/安装助手.command" > "$HOME/symlink-target.out" 2> "$HOME/symlink-target.err"; then
    fail 'Install assistant overwrote target replaced by symlink during ditto'
fi
[ -L "$sym_home/Applications/Agent Island.app" ] || fail 'Install assistant replaced symlink target'
[ "$(readlink "$sym_home/Applications/Agent Island.app")" = "$outside" ] || fail 'Install assistant changed symlink target'
grep -q 'outside-sentinel' "$outside/keep" || fail 'Install assistant touched symlink destination'
grep -q '符号链接\|已安全终止' "$HOME/symlink-target.err" || fail 'Install assistant missing symlink abort message'

mut_home="$HOME/assistant-mutate-target"
mkdir -p "$mut_home/Applications"
/usr/bin/ditto "$app" "$mut_home/Applications/Agent Island.app"
if PATH="$dstub:$stub:$PATH" DITTO_MODE=mutate DITTO_TARGET="$mut_home/Applications/Agent Island.app" OPEN_LOG="$HOME/open.log" HOME="$mut_home" "$extract/安装助手.command" > "$HOME/mutate-target.out" 2> "$HOME/mutate-target.err"; then
    fail 'Install assistant overwrote target changed during ditto'
fi
grep -q 'changed-during-ditto' "$mut_home/Applications/Agent Island.app/Contents/Resources/changed" || fail 'Install assistant damaged changed target'
grep -q '发生变化\|已安全终止' "$HOME/mutate-target.err" || fail 'Install assistant missing changed-target abort message'

perm_home="$HOME/assistant-perm-target"
mkdir -p "$perm_home/Applications"
/usr/bin/ditto "$app" "$perm_home/Applications/Agent Island.app"
if PATH="$dstub:$stub:$PATH" DITTO_MODE=chmod DITTO_TARGET="$perm_home/Applications/Agent Island.app" OPEN_LOG="$HOME/open.log" HOME="$perm_home" "$extract/安装助手.command" > "$HOME/perm-target.out" 2> "$HOME/perm-target.err"; then
    fail 'Install assistant accepted target permission change during ditto'
fi
[ ! -x "$perm_home/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" ] || fail 'Install assistant overwrote permission-changed target'
grep -q '发生变化\|已安全终止' "$HOME/perm-target.err" || fail 'Install assistant missing permission-change abort message'
if ls -d "$perm_home/Applications"/.agent-island-previous.* >/dev/null 2>&1; then fail 'Install assistant backed up target after permission change'; fi

same_home="$HOME/assistant-same-target"
mkdir -p "$same_home/Applications"
/usr/bin/ditto "$app" "$same_home/Applications/Agent Island.app"
same_target="$same_home/Applications/Agent Island.app/Contents/Resources/old-version-sentinel"
printf 'old-version-sentinel\n' > "$same_target"
same_ref="$HOME/same-target-ref"
cp -p "$same_target" "$same_ref"
touch -r "$same_target" "$same_ref"
if PATH="$dstub:$stub:$PATH" DITTO_MODE=same DITTO_TARGET="$same_home/Applications/Agent Island.app" DITTO_MTIME_REF="$same_ref" OPEN_LOG="$HOME/open.log" HOME="$same_home" "$extract/安装助手.command" > "$HOME/same-target.out" 2> "$HOME/same-target.err"; then
    fail 'Install assistant accepted equal-size same-mtime content change during ditto'
fi
[ "$(cat "$same_target")" = "new-version-sentinel" ] || fail 'Install assistant overwrote equal-size content-changed target'
[ "$(/usr/bin/stat -f '%Fm' "$same_target")" = "$(/usr/bin/stat -f '%Fm' "$same_ref")" ] || fail 'Same-content test did not preserve mtime'
grep -q '发生变化\|已安全终止' "$HOME/same-target.err" || fail 'Install assistant missing content-change abort message'
if ls -d "$same_home/Applications"/.agent-island-previous.* >/dev/null 2>&1; then fail 'Install assistant backed up target after equal-size content change'; fi

# The object moved into backup is verified immediately; mismatch preserves it.
move_stub="$HOME/stub-move-verify"
mkdir -p "$move_stub"
cat > "$move_stub/mv" <<'SH'
#!/bin/sh
if [ "$#" -eq 2 ] && [ "$1" = "${MOVE_VERIFY_DEST:-}" ]; then
    /bin/mv "$@" || exit $?
    case "${MOVE_VERIFY_MODE:-append}" in
        append)
            printf 'mutated-after-move\n' >> "$2/Contents/Resources/old-version-sentinel";;
        chmod)
            chmod -x "$2/Contents/Helpers/notch-island-hook";;
        same)
            target="$2/Contents/Resources/old-version-sentinel"
            printf 'new-version-sentinel\n' > "$target"
            touch -r "${MOVE_MTIME_REF:?}" "$target";;
    esac
    exit 0
fi
exec /bin/mv "$@"
SH
chmod 755 "$move_stub/mv"
for mode in append chmod same; do
    move_home="$HOME/assistant-move-verify-$mode"
    mkdir -p "$move_home/Applications"
    /usr/bin/ditto "$app" "$move_home/Applications/Agent Island.app"
    move_sentinel="$move_home/Applications/Agent Island.app/Contents/Resources/old-version-sentinel"
    printf 'old-version-sentinel\n' > "$move_sentinel"
    move_ref="$HOME/move-ref-$mode"
    cp -p "$move_sentinel" "$move_ref"
    touch -r "$move_sentinel" "$move_ref"
    if PATH="$move_stub:$stub:$PATH" MOVE_VERIFY_MODE="$mode" MOVE_VERIFY_DEST="$move_home/Applications/Agent Island.app" MOVE_MTIME_REF="$move_ref" OPEN_LOG="$HOME/open.log" HOME="$move_home" "$extract/安装助手.command" > "$HOME/move-$mode.out" 2> "$HOME/move-$mode.err"; then
        fail "Install assistant accepted changed backup object ($mode)"
    fi
    moved_backup=""
    for f in "$move_home/Applications"/.agent-island-previous.*/previous.app/Contents/Resources/old-version-sentinel; do
        [ -f "$f" ] && moved_backup="$f"
    done
    [ -n "$moved_backup" ] || fail "Install assistant deleted changed backup object ($mode)"
    moved_app=${moved_backup%/Contents/Resources/old-version-sentinel}
    grep -Fq "$moved_app" "$HOME/move-$mode.err" || fail "Install assistant did not report preserved backup ($mode)"
    case "$mode" in
        append)
            grep -q 'mutated-after-move' "$moved_backup" || fail 'Changed backup content was not preserved';;
        chmod)
            [ -f "$moved_app/Contents/Helpers/notch-island-hook" ] && [ ! -x "$moved_app/Contents/Helpers/notch-island-hook" ] || fail 'Changed backup permissions were overwritten or lost';;
        same)
            [ "$(cat "$moved_backup")" = "new-version-sentinel" ] || fail 'Equal-size changed backup content was not preserved'
            [ "$(/usr/bin/stat -f '%Fm' "$moved_backup")" = "$(/usr/bin/stat -f '%Fm' "$move_ref")" ] || fail 'Same-content backup test did not preserve mtime';;
    esac
    grep -q '移入备份\|备份保留\|对象保留' "$HOME/move-$mode.err" || fail "Install assistant missing changed-backup report ($mode)"
done

# Restore must not overwrite or nest into an occupied destination; backup is reported.
occ_home="$HOME/assistant-occupied-restore"
mkdir -p "$occ_home/Applications"
/usr/bin/ditto "$app" "$occ_home/Applications/Agent Island.app"
printf 'old-version-sentinel\n' > "$occ_home/Applications/Agent Island.app/Contents/Resources/old-version-sentinel"
occ_stub="$HOME/stub-occupied"
mkdir -p "$occ_stub"
cat > "$occ_stub/mv" <<'SH'
#!/bin/sh
if [ "$#" -eq 2 ] && [ "$2" = "${OCCUPY_DEST:-}" ]; then
    case "$1" in
        */.agent-island-assistant.*/"Agent Island.app")
            mkdir -p "$2/Contents/Resources"
            printf 'occupied-sentinel\n' > "$2/Contents/Resources/keep"
            exit 1;;
    esac
fi
exec /bin/mv "$@"
SH
chmod 755 "$occ_stub/mv"
if PATH="$occ_stub:$stub:$PATH" OCCUPY_DEST="$occ_home/Applications/Agent Island.app" OPEN_LOG="$HOME/open.log" HOME="$occ_home" "$extract/安装助手.command" > "$HOME/occupied-restore.out" 2> "$HOME/occupied-restore.err"; then
    fail 'Install assistant should fail when final replace fails'
fi
grep -q 'occupied-sentinel' "$occ_home/Applications/Agent Island.app/Contents/Resources/keep" || fail 'Install assistant damaged occupied destination'
[ ! -e "$occ_home/Applications/Agent Island.app/previous.app" ] || fail 'Install assistant nested backup into occupied destination'
[ ! -e "$occ_home/Applications/Agent Island.app/Agent Island.app" ] || fail 'Install assistant nested staged app into occupied destination'
occ_preserved=""
for f in "$occ_home/Applications"/.agent-island-previous.*/previous.app/Contents/Resources/old-version-sentinel; do
    [ -f "$f" ] && occ_preserved="$f"
done
[ -n "$occ_preserved" ] || fail 'Install assistant deleted backup when restore destination was occupied'
occ_backup=${occ_preserved%/Contents/Resources/old-version-sentinel}
grep -q '占用\|未覆盖' "$HOME/occupied-restore.err" || fail 'Install assistant missing occupied-restore warning'
grep -Fq "$occ_backup" "$HOME/occupied-restore.err" || fail 'Install assistant did not report preserved backup path'
echo 'ZIP root helpers, install assistant ownership checks, TOCTOU aborts and rollback preservation passed'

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
