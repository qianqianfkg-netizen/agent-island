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
[ -f "$app/Contents/Resources/integrations/pi/agent-island.js" ] || fail 'Missing Pi integration'
[ -f "$app/Contents/Resources/integrations/opencode/notch-island.js" ] || fail 'Missing OpenCode integration'
[ -f "$app/Contents/Resources/integrations/dsh-agent-island/index.js" ] || fail 'Missing DSH integration'
[ -f "$app/Contents/Resources/integrations/dsh-agent-island/package.json" ] || fail 'Missing packaged DSH manifest'
cmp -s docs/installation.md "$app/Contents/Resources/installation.md" || fail 'Bundled installation notes differ'
cmp -s docs/installation.md "$extract/INSTALL.md" || fail 'ZIP INSTALL.md differs'
cmp -s docs/installation.html "$app/Contents/Resources/installation.html" || fail 'Bundled HTML installation notes differ'
cmp -s docs/installation.html "$extract/INSTALL.html" || fail 'ZIP INSTALL.html differs'
cmp -s integrations/dsh-agent-island/index.js "$app/Contents/Resources/integrations/dsh-agent-island/index.js" || fail 'Packaged DSH plugin differs from source'
cmp -s integrations/dsh-agent-island/package.json "$app/Contents/Resources/integrations/dsh-agent-island/package.json" || fail 'Packaged DSH manifest differs from source'
for section in 首次安装 升级 移除 已知限制; do
    grep -q "$section" "$extract/INSTALL.md" || fail "INSTALL.md missing section: $section"
done
for needle in 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' '隐私与安全性' '手动路径' '仍要打开' 'AppTranslocation' '~/Applications' '位置问题' '安全拦截'; do
    grep -q "$needle" "$extract/INSTALL.html" || fail "INSTALL.html missing: $needle"
done
if grep -Eq 'https?://|<script' "$extract/INSTALL.html"; then fail 'INSTALL.html must stay offline without scripts or network links'; fi
node - "$app/Contents/Resources/integrations/dsh-agent-island/package.json" <<'NODE'
const fs = require('node:fs')
const manifest = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'))
if (manifest.engines?.dsh !== '^0.3.0-rc.1 || ^0.4.0-rc.1') {
  console.error('Unexpected packaged DSH engines.dsh:', manifest.engines?.dsh)
  process.exit(1)
}
if (manifest.dsh?.bundle?.patch !== './cordis.patch.yml' || !manifest.dsh?.bundle?.platforms?.includes('darwin')) {
  console.error('Unexpected packaged DSH bundle manifest')
  process.exit(1)
}
NODE
case "$(lipo -archs "$app/Contents/MacOS/NotchIsland" 2>/dev/null)" in
    *"$arch"*) :;;
    *) fail "Package binary does not match host architecture $arch";;
esac

# Root-level ZIP helpers work without launching the app or opening real GUI.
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
mkdir -p "$other_home/Applications/Agent Island.app"
printf 'sentinel\n' > "$other_home/Applications/Agent Island.app/keep"
if PATH="$stub:$PATH" OPEN_LOG="$HOME/open.log" HOME="$other_home" "$extract/安装助手.command" > "$HOME/assistant-other.out" 2> "$HOME/assistant-other.err"; then
    fail 'Install assistant overwrote unrelated destination'
fi
grep -q 'sentinel' "$other_home/Applications/Agent Island.app/keep" || fail 'Install assistant damaged unrelated destination'
echo 'ZIP root install assistant and Privacy & Security shortcuts passed'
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

# DSH helper from the packaged app: require stable app path, validate plugin integrity,
# handle not installed / fresh / existing update, preserve backups and never claim success.
dsh_app="$HOME/Applications/Agent Island.app"
mkdir -p "$HOME/Applications"
rm -rf "$dsh_app"
ditto "$app" "$dsh_app"
dsh_cli="$dsh_app/Contents/MacOS/NotchIsland"
dsh_plugin="$dsh_app/Contents/Resources/integrations/dsh-agent-island"

dsh_unstable="$HOME/dsh-unstable"
mkdir -p "$dsh_unstable/.dsh/profiles/desktop"
printf '{"dependencies":{}}\n' > "$dsh_unstable/.dsh/profiles/desktop/package.json"
if HOME="$dsh_unstable" "$app/Contents/MacOS/NotchIsland" --connect dsh > "$HOME/dsh-unstable.out" 2> "$HOME/dsh-unstable.err"; then
    fail 'DSH helper accepted unstable app path'
fi
grep -q '稳定' "$HOME/dsh-unstable.err" || grep -q '应用程序' "$HOME/dsh-unstable.err" || fail 'DSH unstable path error missing location guidance'
[ ! -e "$dsh_unstable/.dsh/profiles/desktop/package.json.bak-agent-island" ] || fail 'DSH unstable path created backup'

rm -rf "$HOME/.dsh"
if "$dsh_cli" --connect dsh > "$HOME/dsh-none.out" 2> "$HOME/dsh-none.err"; then
    fail 'DSH connect should fail when DSH is not installed'
fi
grep -q '未检测到 DSH' "$HOME/dsh-none.err" || fail 'DSH not-installed error missing'
grep -q "$dsh_plugin" "$HOME/dsh-none.err" || fail 'DSH not-installed output missing plugin path'
[ ! -e "$HOME/.dsh" ] || fail 'DSH not-installed created config'

rm -rf "$HOME/.dsh"
mkdir -p "$HOME/.dsh/profiles/desktop"
printf '{"dependencies":{}}\n' > "$HOME/.dsh/profiles/desktop/package.json"
cp "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh-fresh.orig"
"$dsh_cli" --connect dsh > "$HOME/dsh-fresh.out" 2> "$HOME/dsh-fresh.err"
grep -q '跳过' "$HOME/dsh-fresh.out" || fail 'DSH fresh output missing pending/skip marker'
grep -q "$dsh_plugin" "$HOME/dsh-fresh.out" || fail 'DSH fresh output missing plugin path'
grep -q '本地目录' "$HOME/dsh-fresh.out" || fail 'DSH fresh output missing local plugin step'
grep -q '重启 DSH' "$HOME/dsh-fresh.out" || fail 'DSH fresh output missing restart step'
grep -q '不代表安装完成' "$HOME/dsh-fresh.out" || fail 'DSH fresh output must not claim success'
if grep -q '接入成功' "$HOME/dsh-fresh.out"; then fail 'DSH fresh output falsely reports connection success'; fi
cmp -s "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh-fresh.orig" || fail 'DSH fresh modified host config'
cmp -s "$HOME/.dsh/profiles/desktop/package.json.bak-agent-island" "$HOME/dsh-fresh.orig" || fail 'DSH fresh backup missing or wrong'

rm -rf "$HOME/.dsh"
mkdir -p "$HOME/.dsh/profiles/desktop/node_modules/dsh-agent-island"
printf '{"dependencies":{"dsh-agent-island":"0.9.0"}}\n' > "$HOME/.dsh/profiles/desktop/package.json"
printf '{"name":"dsh-agent-island","version":"0.9.0"}\n' > "$HOME/.dsh/profiles/desktop/node_modules/dsh-agent-island/package.json"
cp "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh-existing.orig"
"$dsh_cli" --connect dsh > "$HOME/dsh-existing.out" 2> "$HOME/dsh-existing.err"
grep -q '跳过' "$HOME/dsh-existing.out" || fail 'DSH existing output missing pending/skip marker'
grep -q '需要更新' "$HOME/dsh-existing.out" || fail 'DSH existing output missing update state'
grep -q '0.9.0' "$HOME/dsh-existing.out" || fail 'DSH existing output missing installed version'
grep -q '1.0.0' "$HOME/dsh-existing.out" || fail 'DSH existing output missing bundled version'
grep -q '更新步骤' "$HOME/dsh-existing.out" || fail 'DSH existing output missing update steps'
if grep -q '接入成功' "$HOME/dsh-existing.out"; then fail 'DSH existing output falsely reports connection success'; fi
cmp -s "$HOME/.dsh/profiles/desktop/package.json" "$HOME/dsh-existing.orig" || fail 'DSH existing modified host config'
cmp -s "$HOME/.dsh/profiles/desktop/package.json.bak-agent-island" "$HOME/dsh-existing.orig" || fail 'DSH existing backup missing or wrong'

broken_app="$HOME/Applications/Broken Island.app"
ditto "$dsh_app" "$broken_app"
rm -f "$broken_app/Contents/Resources/integrations/dsh-agent-island/index.js"
rm -rf "$HOME/.dsh"
mkdir -p "$HOME/.dsh/profiles/desktop"
printf '{"dependencies":{}}\n' > "$HOME/.dsh/profiles/desktop/package.json"
if "$broken_app/Contents/MacOS/NotchIsland" --connect dsh > "$HOME/dsh-broken.out" 2> "$HOME/dsh-broken.err"; then
    fail 'DSH helper accepted damaged bundled plugin'
fi
grep -q 'DSH 插件' "$HOME/dsh-broken.err" || fail 'DSH damaged plugin error missing'
[ ! -e "$HOME/.dsh/profiles/desktop/package.json.bak-agent-island" ] || fail 'DSH damaged plugin created backup'
rm -rf "$broken_app" "$HOME/.dsh"
echo 'Packaged DSH stable-path, integrity, not-installed, fresh, existing-update and backup checks passed'

# Packaged Doubao Work and WorkBuddy plugin integrations: resource integrity, export,
# backup, not-installed/installed, damaged bundle and unstable-path handling.
for file in doubao-agent-island/plugin.json doubao-agent-island/com.doubao/hooks/hooks.json \
            doubao-agent-island/com.doubao/hooks/agent-island.sh \
            doubao-agent-island/README.md \
            workbuddy-agent-island/.codebuddy-plugin/marketplace.json \
            workbuddy-agent-island/plugins/agent-island/.codebuddy-plugin/plugin.json \
            workbuddy-agent-island/plugins/agent-island/hooks/hooks.json \
            workbuddy-agent-island/plugins/agent-island/hooks/agent-island.sh \
            workbuddy-agent-island/plugins/agent-island/README.md; do
    cmp -s "integrations/$file" "$app/Contents/Resources/integrations/$file" || fail "Packaged plugin resource differs: $file"
done
rm -rf "$HOME/.notch-island/export"
if "$dsh_cli" --connect doubao > "$HOME/p-doubao-none.out" 2> "$HOME/p-doubao-none.err"; then
    fail 'Packaged Doubao connect should fail without host app'
fi
grep -q '未检测到' "$HOME/p-doubao-none.err" || fail 'Packaged Doubao not-installed message missing'
test ! -e "$HOME/.notch-island/export/doubao" || fail 'Packaged Doubao not-installed created export'
mkdir -p "$HOME/Applications/DoubaoWork.app/Contents" "$HOME/Applications/WorkBuddy.app/Contents"
printf '<plist><dict/></plist>\n' > "$HOME/Applications/DoubaoWork.app/Contents/Info.plist"
printf '<plist><dict/></plist>\n' > "$HOME/Applications/WorkBuddy.app/Contents/Info.plist"
"$dsh_cli" --connect doubao > "$HOME/p-doubao.out" 2> "$HOME/p-doubao.err"
grep -q '跳过' "$HOME/p-doubao.out" || fail 'Packaged Doubao output missing skip marker'
grep -q '不代表安装完成' "$HOME/p-doubao.out" || fail 'Packaged Doubao output claims success'
grep -q '配置预览' "$HOME/p-doubao.out" || fail 'Packaged Doubao output missing preview'
grep -q 'UserPromptSubmit' "$HOME/p-doubao.out" || fail 'Packaged Doubao preview missing events'
if grep -q '接入成功' "$HOME/p-doubao.out"; then fail 'Packaged Doubao falsely reports connection success'; fi
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island/plugin.json" || fail 'Packaged Doubao plugin export missing'
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island.zip" || fail 'Packaged Doubao ZIP missing'
test -L "$HOME/.notch-island/bin/notch-island-hook" || fail 'Packaged Doubao export did not ensure the native probe link'
[ "$(readlink "$HOME/.notch-island/bin/notch-island-hook")" = "$HOME/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" ] || fail 'Packaged Doubao probe link target wrong'
pzip="$HOME/p-doubao-zip"
mkdir -p "$pzip"
ditto -x -k "$HOME/.notch-island/export/doubao/doubao-agent-island.zip" "$pzip"
test -f "$pzip/plugin.json" || fail 'Doubao ZIP root plugin.json missing'
test -f "$pzip/com.doubao/hooks/hooks.json" || fail 'Doubao ZIP hooks missing'
test -f "$pzip/com.doubao/hooks/agent-island.sh" || fail 'Doubao ZIP script missing'
grep -q -- '--agent doubao' "$pzip/com.doubao/hooks/agent-island.sh" || fail 'Doubao hook script missing agent flag'
printf 'tampered-package-doubao\n' > "$HOME/.notch-island/export/doubao/doubao-agent-island/README.md"
"$dsh_cli" --connect doubao > "$HOME/p-doubao2.out" 2> "$HOME/p-doubao2.err"
grep -q '已备份旧导出包' "$HOME/p-doubao2.out" || fail 'Packaged Doubao backup missing'
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md" || fail 'Packaged Doubao backup file missing'
"$dsh_cli" --disconnect doubao > "$HOME/p-doubao-off.out" 2> "$HOME/p-doubao-off.err"
grep -q '跳过自动移除' "$HOME/p-doubao-off.out" || fail 'Packaged Doubao disconnect missing skip marker'
test ! -e "$HOME/.notch-island/export/doubao/doubao-agent-island" || fail 'Packaged Doubao export not cleaned'
test -f "$HOME/.notch-island/export/doubao/doubao-agent-island.bak-agent-island/README.md" || fail 'Packaged Doubao backup not retained'
"$dsh_cli" --connect workbuddy > "$HOME/p-workbuddy.out" 2> "$HOME/p-workbuddy.err"
grep -q '跳过' "$HOME/p-workbuddy.out" || fail 'Packaged WorkBuddy output missing skip marker'
grep -q '不代表安装完成' "$HOME/p-workbuddy.out" || fail 'Packaged WorkBuddy output claims success'
grep -q '/plugin marketplace add' "$HOME/p-workbuddy.out" || fail 'Packaged WorkBuddy output missing local marketplace steps'
grep -q 'agent-island@agent-island-local' "$HOME/p-workbuddy.out" || fail 'Packaged WorkBuddy output missing install command'
if grep -q '接入成功' "$HOME/p-workbuddy.out"; then fail 'Packaged WorkBuddy falsely reports connection success'; fi
test -f "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island/.codebuddy-plugin/marketplace.json" || fail 'Packaged WorkBuddy marketplace export missing'
test -f "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island.zip" || fail 'Packaged WorkBuddy ZIP missing'
wzip="$HOME/p-workbuddy-zip"
mkdir -p "$wzip"
ditto -x -k "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island.zip" "$wzip"
test -f "$wzip/.codebuddy-plugin/marketplace.json" || fail 'WorkBuddy ZIP marketplace missing'
test -f "$wzip/plugins/agent-island/.codebuddy-plugin/plugin.json" || fail 'WorkBuddy ZIP plugin manifest missing'
test -f "$wzip/plugins/agent-island/hooks/hooks.json" || fail 'WorkBuddy ZIP hooks missing'
grep -q 'CODEBUDDY_PLUGIN_ROOT' "$wzip/plugins/agent-island/hooks/hooks.json" || fail 'WorkBuddy hooks missing plugin root variable'
grep -q -- '--agent workbuddy' "$wzip/plugins/agent-island/hooks/agent-island.sh" || fail 'WorkBuddy hook script missing agent flag'
"$dsh_cli" --disconnect workbuddy > "$HOME/p-workbuddy-off.out" 2> "$HOME/p-workbuddy-off.err"
grep -q '跳过自动移除' "$HOME/p-workbuddy-off.out" || fail 'Packaged WorkBuddy disconnect missing skip marker'
test ! -e "$HOME/.notch-island/export/workbuddy/workbuddy-agent-island" || fail 'Packaged WorkBuddy export not cleaned'
# Damaged packaged plugin fails before export/backup.
broken_plugin_app="$HOME/Applications/Broken Plugin Island.app"
ditto "$dsh_app" "$broken_plugin_app"
rm -f "$broken_plugin_app/Contents/Resources/integrations/doubao-agent-island/com.doubao/hooks/hooks.json"
rm -rf "$HOME/.notch-island/export"
if "$broken_plugin_app/Contents/MacOS/NotchIsland" --connect doubao > "$HOME/p-broken.out" 2> "$HOME/p-broken.err"; then
    fail 'Packaged damaged plugin was accepted'
fi
grep -q '插件' "$HOME/p-broken.err" || fail 'Packaged damaged plugin error missing'
test ! -e "$HOME/.notch-island/export/doubao" || fail 'Packaged damaged plugin created export'
rm -rf "$broken_plugin_app"
# Unstable app location is rejected.
unstable_plugin_app="$HOME/Downloads/Agent Island.app"
mkdir -p "$HOME/Downloads"
ditto "$dsh_app" "$unstable_plugin_app"
if "$unstable_plugin_app/Contents/MacOS/NotchIsland" --connect doubao > "$HOME/p-unstable.out" 2> "$HOME/p-unstable.err"; then
    fail 'Packaged unstable plugin app accepted'
fi
grep -q '稳定' "$HOME/p-unstable.err" || grep -q '应用程序' "$HOME/p-unstable.err" || fail 'Packaged unstable plugin error missing location guidance'
test ! -e "$HOME/.notch-island/export/doubao" || fail 'Packaged unstable plugin app created export'
rm -rf "$HOME/Downloads"
echo 'Packaged Doubao Work and WorkBuddy plugin export, ZIP, backup, cleanup and failure checks passed'

# Same-location manual upgrade: replace the app bundle and keep the probe link usable.
mkdir -p "$HOME/Applications"
mkdir -p "$HOME/.notch-island/bin"
rm -f "$HOME/.notch-island/bin/notch-island-hook"
ln -s "$HOME/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" "$HOME/.notch-island/bin/notch-island-hook"
rm -rf "$HOME/Applications/Agent Island.app"
ditto "$app" "$HOME/Applications/Agent Island.app"
[ -x "$HOME/.notch-island/bin/notch-island-hook" ] || fail 'Probe broken after same-location replacement'
[ "$(readlink "$HOME/.notch-island/bin/notch-island-hook")" = "$HOME/Applications/Agent Island.app/Contents/Helpers/notch-island-hook" ] || fail 'Probe link changed'
codesign --verify --deep --strict "$HOME/Applications/Agent Island.app"

echo 'Packaged ZIP extraction, signature, architecture, docs, standalone connect/disconnect and same-location update passed'
