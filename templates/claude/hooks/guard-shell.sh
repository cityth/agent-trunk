#!/bin/sh
# Thin delegation adapter for Claude Code PreToolUse (Bash) hook.
# Delegates to templates/generic/hooks/guard-shell.sh using --protocol hook-specific.
script_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd -P)"
core="$script_dir/../../generic/hooks/guard-shell.sh"
if [ -f "$core" ]; then
  exec sh "$core" --protocol hook-specific
fi
printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"templates/generic/hooks/guard-shell.sh was not found. Re-run setup or check your repository checkout."}}'
exit 0
