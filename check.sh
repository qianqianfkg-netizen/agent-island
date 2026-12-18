#!/bin/sh
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d /tmp/island-check.XXXXXXXX)
trap 'case "$tmp" in /tmp/island-check.????????) rm -rf -- "$tmp";; esac' EXIT
export HOME="$tmp"
swiftc -package-name island -module-name Shared -emit-library -emit-module -emit-module-path "$tmp/Shared.swiftmodule" Sources/Shared/*.swift -o "$tmp/libShared.dylib"
swiftc -package-name island -I "$tmp" -L "$tmp" -lShared Sources/App/Store.swift Sources/App/AntigravityInfo.swift Sources/App/Recovery.swift Sources/App/Registry.swift Sources/App/Logos.swift Tests/main.swift -o "$tmp/tests"
"$tmp/tests"
swift build -c release -q ${SWIFTPM_FLAGS:-}
bin=$(swift build -c release --show-bin-path ${SWIFTPM_FLAGS:-})
NOTCH_ISLAND_SOCKET="$tmp/hook.sock" /usr/bin/python3 Tests/hook.py "$bin/notch-island-hook"
NOTCH_ISLAND_SOCKET="$tmp/dsh.sock" node Tests/dsh.mjs
NOTCH_ISLAND_SOCKET="$tmp/pi.sock" node Tests/pi.mjs "$bin/notch-island-hook"
