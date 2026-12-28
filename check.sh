#!/bin/sh
set -eu
cd "$(dirname "$0")"
base=${TMPDIR:-/tmp}
base=${base%/}
tmp=$(mktemp -d "$base/island-check.XXXXXXXX")
make_sockdir() {
    cand=$1
    [ -d "$cand" ] || return 1
    dir=$(mktemp -d "$cand/ic.XXXXXXXX" 2>/dev/null) || return 1
    bytes=$(printf '%s' "$dir" | wc -c | tr -d ' \t\n')
    if [ $(( bytes + 7 )) -lt 104 ]; then
        sockdir=$dir
        sock_root=$cand
        return 0
    fi
    rm -rf -- "$dir"
    return 1
}
sockdir=""
sock_root=""
base_alias=""
case "$base" in
    /private/var/*|/private/tmp/*)
        alias=${base#/private}
        if [ -d "$alias" ]; then base_alias=$alias; fi;;
esac
if [ -n "$base_alias" ]; then make_sockdir "$base_alias" || :; fi
if [ -z "$sockdir" ]; then make_sockdir "$base" || :; fi
if [ -z "$sockdir" ]; then make_sockdir /tmp || :; fi
if [ -z "$sockdir" ]; then make_sockdir /private/tmp || :; fi
if [ -z "$sockdir" ]; then
    rm -rf -- "$tmp"
    echo 'Could not create an isolated short Socket directory' >&2
    exit 1
fi
sock_dsh="$sockdir/d.sock"
sock_pi="$sockdir/p.sock"
cleanup() {
    if [ -n "${sockdir:-}" ]; then
        case "$sockdir" in "$sock_root"/ic.????????) rm -rf -- "$sockdir";; esac
    fi
    if [ -n "${tmp:-}" ]; then
        case "$tmp" in "$base"/island-check.????????) rm -rf -- "$tmp";; esac
    fi
}
trap cleanup EXIT
export HOME="$tmp"
swiftc -package-name island -module-name Shared -emit-library -emit-module -emit-module-path "$tmp/Shared.swiftmodule" Sources/Shared/*.swift -o "$tmp/libShared.dylib"
swiftc -package-name island -I "$tmp" -L "$tmp" -lShared Sources/App/Focus.swift Sources/App/Store.swift Sources/App/AntigravityInfo.swift Sources/App/Recovery.swift Sources/App/Registry.swift Sources/App/Probe.swift Sources/App/InstallGuide.swift Sources/App/Logos.swift Tests/*.swift -o "$tmp/tests"
"$tmp/tests"
if build_out=$(swift build -c release -q ${SWIFTPM_FLAGS:-} 2>&1); then
    bin=$(swift build -c release --show-bin-path ${SWIFTPM_FLAGS:-})
else
    case "$build_out" in
        *"Unexpected build state"*|*"Operation not permitted"*|*"output-file-map.json"*|*"CreateBuildDescription"*)
            # Restricted sandboxes can block SwiftPM's cache writes; compile the same
            # release sources directly with swiftc as a local fallback.
            mkdir -p .build/manual-release
            swiftc -O -package-name island -module-name Shared -emit-library -static -emit-module -emit-module-path .build/manual-release/Shared.swiftmodule Sources/Shared/*.swift -o .build/manual-release/libShared.a
            swiftc -O -package-name island -module-name NotchIsland -I .build/manual-release -L .build/manual-release -lShared Sources/App/*.swift -o .build/manual-release/NotchIsland
            swiftc -O -package-name island -module-name NotchIslandHook -I .build/manual-release -L .build/manual-release -lShared Sources/Hook/main.swift -o .build/manual-release/notch-island-hook
            bin="$PWD/.build/manual-release";;
        *) printf '%s\n' "$build_out" >&2; exit 1;;
    esac
fi
/usr/bin/python3 Tests/hook.py "$bin/notch-island-hook"
NOTCH_ISLAND_SOCKET="$sock_dsh" node Tests/dsh.mjs
NOTCH_ISLAND_SOCKET="$sock_pi" node Tests/pi.mjs "$bin/notch-island-hook"
sh Tests/install.sh
sh Tests/package.sh
/usr/bin/python3 Tests/measure.py
