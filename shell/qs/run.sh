#!/usr/bin/env bash
# Dev runner: starts the shell from the install path (Ctrl+C to stop).
# Usage: shell/qs/run.sh          run in the foreground
#        shell/qs/run.sh --kill   stop a running instance
set -euo pipefail
dir="$HOME/.local/share/uling-dots/shell/qs"
qs=qs
command -v qs >/dev/null || qs=qs-dev   # user-space copy until the package is installed
if [[ "${1:-}" == "--kill" ]]; then
    exec "$qs" kill -p "$dir"
fi
exec "$qs" -p "$dir" "$@"
