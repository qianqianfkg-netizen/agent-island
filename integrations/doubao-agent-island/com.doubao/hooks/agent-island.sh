#!/bin/sh
# Passive Agent Island hook for Doubao Work. Never blocks, never prints.
hook="$HOME/.notch-island/bin/notch-island-hook"
if [ -x "$hook" ]; then
    "$hook" --agent doubao --parent "$PPID" >/dev/null 2>&1 || :
fi
exit 0
