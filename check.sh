#!/bin/sh
set -eu
cd "$(dirname "$0")"
base=${TMPDIR:-/tmp}
base=${base%/}
tmp=$(mktemp -d "$base/island-check.XXXXXXXX")
trap 'case "$tmp" in "$base"/island-check.????????) rm -rf -- "$tmp";; esac' EXIT
export HOME="$tmp"
swiftc -package-name island -module-name Shared -emit-library -emit-module -emit-module-path "$tmp/Shared.swiftmodule" Sources/Shared/*.swift -o "$tmp/libShared.dylib"
swiftc -package-name island -I "$tmp" -L "$tmp" -lShared Sources/App/Store.swift Sources/App/AntigravityInfo.swift Sources/App/Recovery.swift Sources/App/Registry.swift Sources/App/Probe.swift Sources/App/InstallGuide.swift Sources/App/DSHPlugin.swift Sources/App/PluginIntegration.swift Sources/App/Logos.swift Tests/main.swift -o "$tmp/tests"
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
NOTCH_ISLAND_SOCKET="$tmp/hook.sock" /usr/bin/python3 Tests/hook.py "$bin/notch-island-hook"
NOTCH_ISLAND_SOCKET="$tmp/dsh.sock" node Tests/dsh.mjs
NOTCH_ISLAND_SOCKET="$tmp/pi.sock" node Tests/pi.mjs "$bin/notch-island-hook"
sh Tests/install.sh
sh Tests/package.sh
/usr/bin/python3 Tests/measure.py
