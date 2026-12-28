#!/bin/sh
# Maintainer-only local packaging: builds from source with existing SwiftPM/system tools,
# ad-hoc signs, verifies every ZIP/hash before atomically replacing build/ artifacts.
set -eu
umask 077
cd "$(dirname "$0")"
root=$(pwd -P)
fail() { echo "$*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || fail 'Run packaging as a regular user.'
for required in Resources/AppIcon.icns Resources/AgentIcons/doubao.png Resources/AgentIcons/workbuddy.svg Resources/AgentIcons/SOURCES.md \
    docs/installation.md docs/installation.html docs/install-assistant.command \
    docs/open-privacy-security.command docs/open-privacy-security.webloc \
    docs/dsh-agent-island.INSTALL.md docs/doubao-agent-island.INSTALL.md docs/workbuddy-agent-island.INSTALL.md \
    integrations/dsh-agent-island/package.json integrations/dsh-agent-island/index.js \
    integrations/doubao-agent-island/plugin.json integrations/workbuddy-agent-island/.codebuddy-plugin/marketplace.json; do
    [ -f "$required" ] || fail "Missing packaging input: $required"
done

sh ./install.sh build
built="$root/build/Agent Island.app"
[ -d "$built" ] || fail "Build did not produce $built"
version=$(plutil -extract CFBundleShortVersionString raw "$built/Contents/Info.plist")
[ -n "$version" ] || fail 'Missing CFBundleShortVersionString'
arch=$(uname -m)
case "$arch" in arm64|x86_64) :;; *) fail "Unsupported host architecture: $arch";; esac
main_name="Agent-Island-${version}-${arch}.zip"
dsh_name="dsh-agent-island.zip"
wb_name="workbuddy-agent-island.zip"
doubao_name="doubao-agent-island.zip"

for name in "$main_name" "$dsh_name" "$wb_name" "$doubao_name"; do
    for target in "$root/build/$name" "$root/build/$name.sha256"; do
        if [ -L "$target" ]; then fail "Refusing existing package symlink: $target"; fi
        if [ -e "$target" ] && [ ! -f "$target" ]; then fail "Refusing non-file package destination: $target"; fi
    done
done

stage=$(mktemp -d "$root/build/package.XXXXXXXX")
zips=$(mktemp -d "$root/build/zip.XXXXXXXX")
verify=$(mktemp -d "$root/build/verify.XXXXXXXX")
backupdir=""
committed=0
cleanup() {
    if [ -n "$backupdir" ] && [ -d "$backupdir" ]; then
        if [ "$committed" = 0 ]; then
            # Restore any old outputs if replacement aborted unexpectedly.
            unrestored=""
            for old in "$backupdir"/*; do
                [ -e "$old" ] || continue
                b=$(basename "$old")
                rm -f -- "$root/build/$b"
                if ! mv "$old" "$root/build/$b" 2>/dev/null; then
                    unrestored="$unrestored $b"
                fi
            done
            if [ -n "$unrestored" ]; then
                echo "警告：以下旧产物未能恢复，备份保留在 ${backupdir}：$unrestored" >&2
            fi
        fi
        if [ -z "$(ls -A "$backupdir" 2>/dev/null || :)" ]; then
            rmdir "$backupdir" 2>/dev/null || :
        fi
    fi
    for d in "$stage" "$zips" "$verify"; do
        case "$d" in "$root"/build/package.????????|"$root"/build/zip.????????|"$root"/build/verify.????????) rm -rf -- "$d";; esac
    done
}
trap cleanup EXIT

# --- Main application ZIP root ---
mkdir -p "$stage/main"
ditto "$built" "$stage/main/Agent Island.app"
cp docs/installation.md "$stage/main/INSTALL.md"
cp docs/installation.html "$stage/main/INSTALL.html"
cp docs/install-assistant.command "$stage/main/安装助手.command"
cp docs/open-privacy-security.command "$stage/main/打开隐私与安全性.command"
cp docs/open-privacy-security.webloc "$stage/main/打开隐私与安全性.webloc"

# --- Standalone plugin ZIP roots (README files are intentionally not shipped) ---
mkdir -p "$stage/dsh/locale"
cp integrations/dsh-agent-island/package.json integrations/dsh-agent-island/index.js \
   integrations/dsh-agent-island/cordis.patch.yml integrations/dsh-agent-island/icon.svg "$stage/dsh/"
cp integrations/dsh-agent-island/locale/zh.json integrations/dsh-agent-island/locale/en.json "$stage/dsh/locale/"
cp docs/dsh-agent-island.INSTALL.md "$stage/dsh/INSTALL.md"

mkdir -p "$stage/workbuddy/.codebuddy-plugin" \
         "$stage/workbuddy/plugins/agent-island/.codebuddy-plugin" \
         "$stage/workbuddy/plugins/agent-island/hooks"
cp integrations/workbuddy-agent-island/.codebuddy-plugin/marketplace.json "$stage/workbuddy/.codebuddy-plugin/"
cp integrations/workbuddy-agent-island/plugins/agent-island/.codebuddy-plugin/plugin.json \
   "$stage/workbuddy/plugins/agent-island/.codebuddy-plugin/"
cp integrations/workbuddy-agent-island/plugins/agent-island/hooks/hooks.json \
   integrations/workbuddy-agent-island/plugins/agent-island/hooks/agent-island.sh \
   "$stage/workbuddy/plugins/agent-island/hooks/"
cp docs/workbuddy-agent-island.INSTALL.md "$stage/workbuddy/INSTALL.md"

mkdir -p "$stage/doubao/com.doubao/hooks"
cp integrations/doubao-agent-island/plugin.json "$stage/doubao/"
cp integrations/doubao-agent-island/com.doubao/hooks/hooks.json \
   integrations/doubao-agent-island/com.doubao/hooks/agent-island.sh \
   "$stage/doubao/com.doubao/hooks/"
cp docs/doubao-agent-island.INSTALL.md "$stage/doubao/INSTALL.md"

grep -q '"version": "1.1.0"' "$stage/dsh/package.json" || fail 'DSH plugin version must be 1.1.0'
grep -q '"version": "1.1.0"' "$stage/workbuddy/.codebuddy-plugin/marketplace.json" || fail 'WorkBuddy marketplace version must be 1.1.0'
grep -q '"version": "1.1.0"' "$stage/workbuddy/plugins/agent-island/.codebuddy-plugin/plugin.json" || fail 'WorkBuddy plugin version must be 1.1.0'
grep -q '"version": "1.1.0"' "$stage/doubao/plugin.json" || fail 'Doubao plugin version must be 1.1.0'

chmod -R u+rwX,go+rX "$stage"
chmod 755 "$stage/main/安装助手.command" "$stage/main/打开隐私与安全性.command" \
          "$stage/workbuddy/plugins/agent-island/hooks/agent-island.sh" \
          "$stage/doubao/com.doubao/hooks/agent-island.sh"
find "$stage" -exec touch -h -t 202401010000 {} +

make_zip() {
    # ditto records an extra Unix atime/mtime field (0x5855), which changes when
    # files are read. Use the system zip with fixed ordering and no extra attrs.
    (
        cd "$1"
        find . -mindepth 1 -print | LC_ALL=C sort | sed 's#^\./##' |
            LC_ALL=en_US.UTF-8 TZ=UTC /usr/bin/zip -X -y -q -@ "$2"
    )
    [ -s "$2" ] || fail "ZIP was not created: $2"
}
make_zip "$stage/main" "$zips/$main_name"
make_zip "$stage/dsh" "$zips/$dsh_name"
make_zip "$stage/workbuddy" "$zips/$wb_name"
make_zip "$stage/doubao" "$zips/$doubao_name"

# --- Verify every deliverable before replacing final outputs ---
mkdir -p "$verify/main" "$verify/dsh" "$verify/workbuddy" "$verify/doubao"
ditto -x -k "$zips/$main_name" "$verify/main"
app="$verify/main/Agent Island.app"
[ -d "$app" ] || fail 'Main ZIP did not extract Agent Island.app'
codesign --verify --deep --strict "$app"
plutil -lint "$app/Contents/Info.plist" >/dev/null
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.agent-island ] || fail 'Unexpected bundle identifier'
[ "$(plutil -extract CFBundleIconFile raw "$app/Contents/Info.plist")" = AppIcon ] || fail 'Unexpected CFBundleIconFile'
[ -x "$app/Contents/MacOS/NotchIsland" ] || fail 'Main executable missing or not executable'
[ -x "$app/Contents/Helpers/notch-island-hook" ] || fail 'Hook helper missing or not executable'
for file in Contents/Resources/AppIcon.icns Contents/Resources/LICENSE Contents/Resources/installation.md Contents/Resources/installation.html \
            Contents/Resources/AgentIcons/doubao.png Contents/Resources/AgentIcons/workbuddy.svg Contents/Resources/AgentIcons/SOURCES.md \
            Contents/Resources/integrations/pi/agent-island.js \
            Contents/Resources/integrations/opencode/notch-island.js; do
    [ -f "$app/$file" ] || fail "Missing packaged resource: $file"
done
for absent in Contents/Resources/integrations/dsh-agent-island Contents/Resources/integrations/doubao-agent-island Contents/Resources/integrations/workbuddy-agent-island; do
    [ ! -e "$app/$absent" ] || fail "External plugin must not be bundled in main app: $absent"
done
cmp -s Resources/AgentIcons/doubao.png "$app/Contents/Resources/AgentIcons/doubao.png" || fail 'Packaged doubao fallback icon differs'
cmp -s Resources/AgentIcons/workbuddy.svg "$app/Contents/Resources/AgentIcons/workbuddy.svg" || fail 'Packaged workbuddy fallback icon differs'
cmp -s docs/installation.html "$app/Contents/Resources/installation.html" || fail 'Packaged HTML installation notes differ'
cmp -s docs/installation.html "$verify/main/INSTALL.html" || fail 'ZIP root INSTALL.html differs'
cmp -s docs/installation.md "$verify/main/INSTALL.md" || fail 'ZIP root INSTALL.md differs'
case "$(lipo -archs "$app/Contents/MacOS/NotchIsland" 2>/dev/null)" in *"$arch"*) :;; *) fail "Main executable does not contain host architecture $arch";; esac
[ -x "$verify/main/安装助手.command" ] || fail 'ZIP missing executable install assistant'
[ -x "$verify/main/打开隐私与安全性.command" ] || fail 'ZIP missing executable Privacy & Security shortcut'
[ -f "$verify/main/打开隐私与安全性.webloc" ] || fail 'ZIP missing Privacy & Security webloc shortcut'
cmp -s docs/install-assistant.command "$verify/main/安装助手.command" || fail 'ZIP install assistant differs'
cmp -s docs/open-privacy-security.command "$verify/main/打开隐私与安全性.command" || fail 'ZIP Privacy & Security shortcut differs'
cmp -s docs/open-privacy-security.webloc "$verify/main/打开隐私与安全性.webloc" || fail 'ZIP Privacy & Security webloc differs'
plutil -lint "$verify/main/打开隐私与安全性.webloc" >/dev/null
for helper in "$verify/main/安装助手.command" "$verify/main/打开隐私与安全性.command" "$verify/main/打开隐私与安全性.webloc"; do
    grep -q 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' "$helper" || fail "Privacy & Security entry missing fixed link: $helper"
done
grep -q '手动' "$verify/main/安装助手.command" || fail 'Install assistant missing manual fallback'
grep -q '手动' "$verify/main/打开隐私与安全性.command" || fail 'Privacy shortcut missing manual fallback'
if grep -Eq 'sudo|xattr|spctl|--master-disable|defaults write com.apple.LaunchServices' "$verify/main/安装助手.command" "$verify/main/打开隐私与安全性.command"; then
    fail 'ZIP install helpers must not bypass Gatekeeper or security settings'
fi
grep -q 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' "$verify/main/INSTALL.html" || fail 'INSTALL.html missing fixed Privacy & Security link'
grep -q '手动路径' "$verify/main/INSTALL.html" || fail 'INSTALL.html missing manual fallback path'
grep -q '仍要打开' "$verify/main/INSTALL.html" || fail 'INSTALL.html missing Open Anyway guidance'
grep -q 'AppTranslocation' "$verify/main/INSTALL.html" || fail 'INSTALL.html missing location guidance'

ditto -x -k "$zips/$dsh_name" "$verify/dsh"
for f in package.json index.js cordis.patch.yml icon.svg locale/zh.json locale/en.json INSTALL.md; do
    [ -f "$verify/dsh/$f" ] || fail "DSH plugin ZIP missing: $f"
done
[ ! -e "$verify/dsh/README.md" ] || fail 'DSH plugin ZIP must not include stale README'
cmp -s integrations/dsh-agent-island/index.js "$verify/dsh/index.js" || fail 'DSH plugin index.js differs from source'
cmp -s integrations/dsh-agent-island/package.json "$verify/dsh/package.json" || fail 'DSH plugin manifest differs from source'
cmp -s docs/dsh-agent-island.INSTALL.md "$verify/dsh/INSTALL.md" || fail 'DSH plugin INSTALL.md differs'
grep -q '"engines": { "dsh": "^0.3.0-rc.1 || ^0.4.0-rc.1" }' "$verify/dsh/package.json" || fail 'DSH plugin engines range invalid'
grep -q '"version": "1.1.0"' "$verify/dsh/package.json" || fail 'DSH plugin packaged version invalid'

ditto -x -k "$zips/$wb_name" "$verify/workbuddy"
for f in .codebuddy-plugin/marketplace.json plugins/agent-island/.codebuddy-plugin/plugin.json \
         plugins/agent-island/hooks/hooks.json plugins/agent-island/hooks/agent-island.sh INSTALL.md; do
    [ -f "$verify/workbuddy/$f" ] || fail "WorkBuddy plugin ZIP missing: $f"
done
[ -x "$verify/workbuddy/plugins/agent-island/hooks/agent-island.sh" ] || fail 'WorkBuddy plugin script lost executable bit'
[ ! -e "$verify/workbuddy/plugins/agent-island/README.md" ] || fail 'WorkBuddy plugin ZIP must not include stale README'
cmp -s integrations/workbuddy-agent-island/.codebuddy-plugin/marketplace.json "$verify/workbuddy/.codebuddy-plugin/marketplace.json" || fail 'WorkBuddy marketplace differs'
cmp -s integrations/workbuddy-agent-island/plugins/agent-island/.codebuddy-plugin/plugin.json "$verify/workbuddy/plugins/agent-island/.codebuddy-plugin/plugin.json" || fail 'WorkBuddy plugin manifest differs'
cmp -s integrations/workbuddy-agent-island/plugins/agent-island/hooks/hooks.json "$verify/workbuddy/plugins/agent-island/hooks/hooks.json" || fail 'WorkBuddy hooks differ'
cmp -s integrations/workbuddy-agent-island/plugins/agent-island/hooks/agent-island.sh "$verify/workbuddy/plugins/agent-island/hooks/agent-island.sh" || fail 'WorkBuddy script differs'
cmp -s docs/workbuddy-agent-island.INSTALL.md "$verify/workbuddy/INSTALL.md" || fail 'WorkBuddy INSTALL.md differs'
grep -q 'CODEBUDDY_PLUGIN_ROOT' "$verify/workbuddy/plugins/agent-island/hooks/hooks.json" || fail 'WorkBuddy hooks missing plugin root variable'
grep -q -- '--agent workbuddy' "$verify/workbuddy/plugins/agent-island/hooks/agent-island.sh" || fail 'WorkBuddy script missing agent flag'
grep -q '"version": "1.1.0"' "$verify/workbuddy/plugins/agent-island/.codebuddy-plugin/plugin.json" || fail 'WorkBuddy plugin version invalid'

ditto -x -k "$zips/$doubao_name" "$verify/doubao"
for f in plugin.json com.doubao/hooks/hooks.json com.doubao/hooks/agent-island.sh INSTALL.md; do
    [ -f "$verify/doubao/$f" ] || fail "Doubao plugin ZIP missing: $f"
done
[ -x "$verify/doubao/com.doubao/hooks/agent-island.sh" ] || fail 'Doubao plugin script lost executable bit'
[ ! -e "$verify/doubao/README.md" ] || fail 'Doubao plugin ZIP must not include stale README'
cmp -s integrations/doubao-agent-island/plugin.json "$verify/doubao/plugin.json" || fail 'Doubao plugin manifest differs'
cmp -s integrations/doubao-agent-island/com.doubao/hooks/hooks.json "$verify/doubao/com.doubao/hooks/hooks.json" || fail 'Doubao hooks differ'
cmp -s integrations/doubao-agent-island/com.doubao/hooks/agent-island.sh "$verify/doubao/com.doubao/hooks/agent-island.sh" || fail 'Doubao script differs'
cmp -s docs/doubao-agent-island.INSTALL.md "$verify/doubao/INSTALL.md" || fail 'Doubao INSTALL.md differs'
grep -q -- '--agent doubao' "$verify/doubao/com.doubao/hooks/agent-island.sh" || fail 'Doubao script missing agent flag'
grep -q '"version": "1.1.0"' "$verify/doubao/plugin.json" || fail 'Doubao plugin version invalid'

# Compute checksums in the staging directory; names reference final basenames.
for name in "$main_name" "$dsh_name" "$wb_name" "$doubao_name"; do
    hash=$(cd "$zips" && shasum -a 256 "$name" | awk '{print $1}')
    [ -n "$hash" ] || fail "Missing SHA-256 for $name"
    printf '%s  %s\n' "$hash" "$name" > "$zips/$name.sha256"
done

# --- Commit all four ZIP/checksum pairs only after every validation passed ---
backupdir=$(mktemp -d "$root/build/backup.XXXXXXXX")
all_files="$main_name $dsh_name $wb_name $doubao_name $main_name.sha256 $dsh_name.sha256 $wb_name.sha256 $doubao_name.sha256"
for f in $all_files; do
    if [ -e "$root/build/$f" ]; then mv "$root/build/$f" "$backupdir/$f"; fi
done
moved=""
for f in $all_files; do
    if ! mv "$zips/$f" "$root/build/$f"; then
        for x in $moved; do rm -f -- "$root/build/$x"; done
        fail "Failed to replace package output: $f"
    fi
    moved="$moved $f"
done
committed=1
rm -rf -- "$backupdir"; backupdir=""
chmod 644 "$root/build/$main_name" "$root/build/$main_name.sha256" \
           "$root/build/$dsh_name" "$root/build/$dsh_name.sha256" \
           "$root/build/$wb_name" "$root/build/$wb_name.sha256" \
           "$root/build/$doubao_name" "$root/build/$doubao_name.sha256"

echo "Packaged $root/build/$main_name"
echo "Packaged $root/build/$dsh_name"
echo "Packaged $root/build/$wb_name"
echo "Packaged $root/build/$doubao_name"
echo "Version: $version | Architecture: $arch"
for name in "$main_name" "$dsh_name" "$wb_name" "$doubao_name"; do
    printf '%s: %s\n' "$name" "$(awk '{print $1}' "$root/build/$name.sha256")"
done
