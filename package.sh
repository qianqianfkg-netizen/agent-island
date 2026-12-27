#!/bin/sh
# Maintainer-only local packaging: builds from source with existing SwiftPM/system tools,
# ad-hoc signs, and writes a version/arch-labelled ZIP under ignored build/.
set -eu
umask 077
cd "$(dirname "$0")"
root=$(pwd -P)
fail() { echo "$*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || fail 'Run packaging as a regular user.'
[ -f Resources/AppIcon.icns ] || fail 'Missing Resources/AppIcon.icns'
[ -f docs/installation.md ] || fail 'Missing docs/installation.md'
[ -f docs/installation.html ] || fail 'Missing docs/installation.html'
[ -f docs/install-assistant.command ] || fail 'Missing docs/install-assistant.command'
[ -f docs/open-privacy-security.command ] || fail 'Missing docs/open-privacy-security.command'
[ -f docs/open-privacy-security.webloc ] || fail 'Missing docs/open-privacy-security.webloc'

sh ./install.sh build

built="$root/build/Agent Island.app"
[ -d "$built" ] || fail "Build did not produce $built"
version=$(plutil -extract CFBundleShortVersionString raw "$built/Contents/Info.plist")
[ -n "$version" ] || fail 'Missing CFBundleShortVersionString'
arch=$(uname -m)
case "$arch" in arm64|x86_64) :;; *) fail "Unsupported host architecture: $arch";; esac
name="Agent-Island-${version}-${arch}.zip"
out="$root/build/$name"

stage=$(mktemp -d "$root/build/package.XXXXXXXX")
zipdir=""
trap 'case "$stage" in "$root"/build/package.????????) rm -rf -- "$stage";; esac; case "$zipdir" in "$root"/build/zip.????????) rm -rf -- "$zipdir";; esac' EXIT
ditto "$built" "$stage/Agent Island.app"
cp docs/installation.md "$stage/INSTALL.md"
cp docs/installation.html "$stage/INSTALL.html"
cp docs/install-assistant.command "$stage/安装助手.command"
cp docs/open-privacy-security.command "$stage/打开隐私与安全性.command"
cp docs/open-privacy-security.webloc "$stage/打开隐私与安全性.webloc"
chmod 755 "$stage/安装助手.command" "$stage/打开隐私与安全性.command"

app="$stage/Agent Island.app"
codesign --verify --deep --strict "$app"
plutil -lint "$app/Contents/Info.plist" >/dev/null
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.agent-island ] || fail 'Unexpected bundle identifier'
[ "$(plutil -extract CFBundleIconFile raw "$app/Contents/Info.plist")" = AppIcon ] || fail 'Unexpected CFBundleIconFile'
[ -x "$app/Contents/MacOS/NotchIsland" ] || fail 'Main executable missing or not executable'
[ -x "$app/Contents/Helpers/notch-island-hook" ] || fail 'Hook helper missing or not executable'
for file in Contents/Resources/AppIcon.icns Contents/Resources/LICENSE Contents/Resources/installation.md Contents/Resources/installation.html \
            Contents/Resources/integrations/pi/agent-island.js \
            Contents/Resources/integrations/opencode/notch-island.js \
            Contents/Resources/integrations/dsh-agent-island/index.js \
            Contents/Resources/integrations/dsh-agent-island/package.json \
            Contents/Resources/integrations/doubao-agent-island/plugin.json \
            Contents/Resources/integrations/doubao-agent-island/com.doubao/hooks/hooks.json \
            Contents/Resources/integrations/doubao-agent-island/com.doubao/hooks/agent-island.sh \
            Contents/Resources/integrations/workbuddy-agent-island/.codebuddy-plugin/marketplace.json \
            Contents/Resources/integrations/workbuddy-agent-island/plugins/agent-island/.codebuddy-plugin/plugin.json \
            Contents/Resources/integrations/workbuddy-agent-island/plugins/agent-island/hooks/hooks.json \
            Contents/Resources/integrations/workbuddy-agent-island/plugins/agent-island/hooks/agent-island.sh; do
    [ -f "$app/$file" ] || fail "Missing packaged resource: $file"
done
cmp -s docs/installation.html "$app/Contents/Resources/installation.html" || fail 'Packaged HTML installation notes differ'
cmp -s docs/installation.html "$stage/INSTALL.html" || fail 'ZIP root INSTALL.html differs'
case "$(lipo -archs "$app/Contents/MacOS/NotchIsland" 2>/dev/null)" in
    *"$arch"*) :;;
    *) fail "Main executable does not contain host architecture $arch";;
esac

# Normalize permissions and timestamps; no extended attributes make repeated local builds easier to compare.
chmod -R u+rwX,go+rX "$stage"
chmod 755 "$stage/安装助手.command" "$stage/打开隐私与安全性.command"
find "$stage" -exec touch -h -t 202401010000 {} +
if [ -e "$out" ] || [ -L "$out" ]; then
    [ ! -L "$out" ] || fail "Refusing existing package symlink: $out"
    [ -f "$out" ] || fail "Refusing non-file package destination: $out"
fi
zipdir=$(mktemp -d "$root/build/zip.XXXXXXXX")
tmpzip="$zipdir/package.zip"
(cd "$stage" && COPYFILE_DISABLE=1 ditto -c -k --norsrc --noextattr --noqtn . "$tmpzip")
[ -s "$tmpzip" ] || fail 'ZIP was not created'
if [ -e "$out" ]; then rm -f -- "$out"; fi
mv "$tmpzip" "$out"
rmdir "$zipdir"
zipdir=""

# Re-extract in an isolated temporary folder and verify the deliverable itself.
verify=$(mktemp -d "$root/build/verify.XXXXXXXX")
trap 'case "$stage" in "$root"/build/package.????????) rm -rf -- "$stage";; esac; case "$verify" in "$root"/build/verify.????????) rm -rf -- "$verify";; esac' EXIT
ditto -x -k "$out" "$verify"
unpacked="$verify/Agent Island.app"
codesign --verify --deep --strict "$unpacked"
[ -x "$unpacked/Contents/MacOS/NotchIsland" ] || fail 'ZIP lost main executable bit'
[ -x "$unpacked/Contents/Helpers/notch-island-hook" ] || fail 'ZIP lost hook helper executable bit'
[ -f "$unpacked/Contents/Resources/AppIcon.icns" ] || fail 'ZIP lost AppIcon.icns'
cmp -s Resources/AppIcon.icns "$unpacked/Contents/Resources/AppIcon.icns" || fail 'Packaged AppIcon.icns differs'
[ -f "$unpacked/Contents/Resources/LICENSE" ] || fail 'ZIP lost LICENSE'
[ -f "$unpacked/Contents/Resources/installation.md" ] || fail 'ZIP lost installation notes'
[ -f "$unpacked/Contents/Resources/installation.html" ] || fail 'ZIP lost HTML installation notes'
[ -f "$verify/INSTALL.html" ] || fail 'ZIP missing root INSTALL.html'
[ -x "$verify/安装助手.command" ] || fail 'ZIP missing executable install assistant'
[ -x "$verify/打开隐私与安全性.command" ] || fail 'ZIP missing executable Privacy & Security shortcut'
[ -f "$verify/打开隐私与安全性.webloc" ] || fail 'ZIP missing Privacy & Security webloc shortcut'
cmp -s docs/installation.md "$unpacked/Contents/Resources/installation.md" || fail 'Packaged installation notes differ'
cmp -s docs/installation.md "$verify/INSTALL.md" || fail 'ZIP root INSTALL.md differs'
cmp -s docs/installation.html "$unpacked/Contents/Resources/installation.html" || fail 'Packaged HTML installation notes differ'
cmp -s docs/installation.html "$verify/INSTALL.html" || fail 'ZIP root INSTALL.html differs'
cmp -s docs/install-assistant.command "$verify/安装助手.command" || fail 'ZIP install assistant differs'
cmp -s docs/open-privacy-security.command "$verify/打开隐私与安全性.command" || fail 'ZIP Privacy & Security shortcut differs'
cmp -s docs/open-privacy-security.webloc "$verify/打开隐私与安全性.webloc" || fail 'ZIP Privacy & Security webloc differs'
plutil -lint "$verify/打开隐私与安全性.webloc" >/dev/null
for helper in "$verify/安装助手.command" "$verify/打开隐私与安全性.command" "$verify/打开隐私与安全性.webloc"; do
    grep -q 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' "$helper" || fail "Privacy & Security entry missing fixed link: $helper"
done
grep -q '手动' "$verify/安装助手.command" || fail 'Install assistant missing manual fallback'
grep -q '手动' "$verify/打开隐私与安全性.command" || fail 'Privacy shortcut missing manual fallback'
if grep -Eq 'sudo|xattr|spctl|--master-disable|defaults write com.apple.LaunchServices' "$verify/安装助手.command" "$verify/打开隐私与安全性.command"; then
    fail 'ZIP install helpers must not bypass Gatekeeper or security settings'
fi
grep -q 'x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension' "$verify/INSTALL.html" || fail 'INSTALL.html missing fixed Privacy & Security link'
grep -q '手动路径' "$verify/INSTALL.html" || fail 'INSTALL.html missing manual fallback path'
grep -q '仍要打开' "$verify/INSTALL.html" || fail 'INSTALL.html missing Open Anyway guidance'
grep -q 'AppTranslocation' "$verify/INSTALL.html" || fail 'INSTALL.html missing location guidance'
rm -rf -- "$verify"
verify=""
rm -rf -- "$stage"
stage=""

rm -f -- "$out.sha256"
hash=$(shasum -a 256 "$out" | awk '{print $1}')
printf '%s  %s\n' "$hash" "$name" > "$out.sha256"
chmod 644 "$out" "$out.sha256"
echo "Packaged $out"
echo "Version: $version | Architecture: $arch"
echo "SHA-256: $hash"
