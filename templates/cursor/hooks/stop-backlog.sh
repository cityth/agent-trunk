#!/bin/sh
# Thin delegation adapter for Cursor stop hook (evolution/backlog.md threshold trigger).
# Delegates to templates/generic/hooks/stop-backlog.sh using --protocol followup.
script_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd -P)"
core="$script_dir/../../generic/hooks/stop-backlog.sh"
if [ -f "$core" ]; then
  exec sh "$core" --protocol followup "$@"
fi
echo "stop-backlog.sh core not found: $core" >&2
exit 0
