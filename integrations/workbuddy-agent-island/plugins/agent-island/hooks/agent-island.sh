#!/bin/sh
# Passive Agent Island hook for WorkBuddy. Never blocks, never prints.
hook="$HOME/.notch-island/bin/notch-island-hook"
if [ -x "$hook" ]; then
    "$hook" --agent workbuddy --parent "$PPID" >/dev/null 2>&1 || :
fi
exit 0
