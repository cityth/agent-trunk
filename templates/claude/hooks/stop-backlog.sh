#!/bin/sh
# Thin delegation adapter for Claude Code Stop hook (evolution/backlog.md threshold trigger).
# Delegates to templates/generic/hooks/stop-backlog.sh using --protocol hook-stop.
script_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd -P)"
core="$script_dir/../../generic/hooks/stop-backlog.sh"
if [ -f "$core" ]; then
  exec sh "$core" --protocol hook-stop "$@"
fi
echo "stop-backlog.sh core not found: $core" >&2
exit 0
