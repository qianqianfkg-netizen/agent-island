#!/bin/sh
# Maintainer-only local packaging: builds from source with existing SwiftPM/system tools,
# ad-hoc signs, and writes a version/arch-labelled ZIP under ignored build/.
set -eu
umask 077
cd "$(dirname "$0")"
root=$(pwd -P)
fail() { echo "$*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || fail 'Run packaging as a regular user.'
[ -f docs/installation.md ] || fail 'Missing docs/installation.md'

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
trap 'case "$stage" in "$root"/build/package.????????) rm -rf -- "$stage";; esac' EXIT
ditto "$built" "$stage/Agent Island.app"
cp docs/installation.md "$stage/INSTALL.md"

app="$stage/Agent Island.app"
codesign --verify --deep --strict "$app"
plutil -lint "$app/Contents/Info.plist" >/dev/null
[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.agent-island ] || fail 'Unexpected bundle identifier'
[ -x "$app/Contents/MacOS/NotchIsland" ] || fail 'Main executable missing or not executable'
[ -x "$app/Contents/Helpers/notch-island-hook" ] || fail 'Hook helper missing or not executable'
for file in Contents/Resources/LICENSE Contents/Resources/installation.md \
            Contents/Resources/integrations/pi/agent-island.js \
            Contents/Resources/integrations/opencode/notch-island.js \
            Contents/Resources/integrations/dsh-agent-island/index.js; do
    [ -f "$app/$file" ] || fail "Missing packaged resource: $file"
done
case "$(lipo -archs "$app/Contents/MacOS/NotchIsland" 2>/dev/null)" in
    *"$arch"*) :;;
    *) fail "Main executable does not contain host architecture $arch";;
esac

# Normalize permissions and timestamps; no extended attributes make repeated local builds easier to compare.
chmod -R u+rwX,go+rX "$stage"
find "$stage" -exec touch -h -t 202401010000 {} +
if [ -e "$out" ] || [ -L "$out" ]; then
    [ ! -L "$out" ] || fail "Refusing existing package symlink: $out"
    [ -f "$out" ] || fail "Refusing non-file package destination: $out"
    rm -f -- "$out"
fi
(cd "$stage" && COPYFILE_DISABLE=1 ditto -c -k --norsrc --noextattr --noqtn . "$out")
[ -s "$out" ] || fail 'ZIP was not created'

# Re-extract in an isolated temporary folder and verify the deliverable itself.
verify=$(mktemp -d "$root/build/verify.XXXXXXXX")
trap 'case "$stage" in "$root"/build/package.????????) rm -rf -- "$stage";; esac; case "$verify" in "$root"/build/verify.????????) rm -rf -- "$verify";; esac' EXIT
ditto -x -k "$out" "$verify"
unpacked="$verify/Agent Island.app"
codesign --verify --deep --strict "$unpacked"
[ -x "$unpacked/Contents/MacOS/NotchIsland" ] || fail 'ZIP lost main executable bit'
[ -x "$unpacked/Contents/Helpers/notch-island-hook" ] || fail 'ZIP lost hook helper executable bit'
[ -f "$unpacked/Contents/Resources/LICENSE" ] || fail 'ZIP lost LICENSE'
[ -f "$unpacked/Contents/Resources/installation.md" ] || fail 'ZIP lost installation notes'
cmp -s docs/installation.md "$unpacked/Contents/Resources/installation.md" || fail 'Packaged installation notes differ'
cmp -s docs/installation.md "$verify/INSTALL.md" || fail 'ZIP root INSTALL.md differs'
rm -rf -- "$verify"
verify=""
rm -rf -- "$stage"
stage=""

hash=$(shasum -a 256 "$out" | awk '{print $1}')
printf '%s  %s\n' "$hash" "$name" > "$out.sha256"
chmod 644 "$out" "$out.sha256"
echo "Packaged $out"
echo "Version: $version | Architecture: $arch"
echo "SHA-256: $hash"
