#!/bin/sh
# Thin compatibility adapter for Cursor beforeShellExecution hook.
# Delegates to templates/generic/hooks/guard-shell.sh using the permission protocol.
script_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd -P)"
core="$script_dir/../../generic/hooks/guard-shell.sh"
if [ -f "$core" ]; then
  exec sh "$core" --protocol permission
fi
printf '%s\n' '{"permission":"deny","user_message":"guard-shell.sh core not found","agent_message":"templates/generic/hooks/guard-shell.sh was not found. Re-run setup or check your repository checkout."}'
exit 0
