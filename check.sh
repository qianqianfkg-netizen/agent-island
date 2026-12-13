#!/bin/sh
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d /tmp/island-check.XXXXXXXX)
trap 'case "$tmp" in /tmp/island-check.????????) rm -rf -- "$tmp";; esac' EXIT
export HOME="$tmp"
swiftc -package-name island -module-name Shared -emit-library -emit-module -emit-module-path "$tmp/Shared.swiftmodule" Sources/Shared/*.swift -o "$tmp/libShared.dylib"
swiftc -package-name island -I "$tmp" -L "$tmp" -lShared Sources/App/Store.swift Tests/main.swift -o "$tmp/tests"
"$tmp/tests"
