#!/usr/bin/env bats
# Target-specific BATS verification suite for Claude Code hooks & flags (<= 350 lines).
# Shared layout/overlay/managed-file/idempotency contracts live in target_contract.bats.
#   1. ~/.claude/settings.json PreToolUse (Bash) + Stop merge, dedup (python3 & node), and JSONC safety.
#   2. Registered templates/claude/hooks/{guard-shell.sh,stop-backlog.sh} execution smoke.
#   3. --skip-shell-guard omits PreToolUse while keeping Stop backlog hook wired.

setup() {
  load 'lib/test_helpers'
  setup_isolated_env
  CLAUDE_GUARD_SH="$REPO_ROOT/templates/claude/hooks/guard-shell.sh"
  CLAUDE_STOP_SH="$REPO_ROOT/templates/claude/hooks/stop-backlog.sh"
}

teardown() {
  teardown_isolated_env
}

@test "CL-02: ~/.claude/settings.json merge preserves user settings & custom hooks, deduplicates relocated entries (python3 & node), and protects JSONC" {
  mkdir -p "$TEST_HOME/.claude"
  python3 - "$TEST_HOME/.claude/settings.json" <<'PY'
import json, sys
dst = sys.argv[1]
data = {
    "theme": "dark",
    "hooks": {
        "PreToolUse": [
            {
                "matcher": "Bash",
                "hooks": [
                    {"type": "command", "command": "/usr/local/bin/user-pre-bash.sh", "timeout": 5},
                    {"type": "command", "command": "'/old/checkout/templates/claude/hooks/guard-shell.sh'", "timeout": 10},
                ],
            },
            {
                "matcher": "Bash",
                "hooks": [
                    {"type": "command", "command": "/older/templates/claude/hooks/guard-shell.sh", "timeout": 10},
                ],
            },
        ],
        "Stop": [
            {
                "hooks": [
                    {"type": "command", "command": "/usr/local/bin/user-stop.sh", "timeout": 5},
                    {"type": "command", "command": "/old/path/templates/claude/hooks/stop-backlog.sh", "timeout": 5},
                ],
            },
        ],
    },
}
with open(dst, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY

  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target claude --no-prompt --skip-git-hook >/dev/null 2>&1
  assert_find_count -eq 1 "$TEST_HOME/.claude" -name 'settings.json.*.bak'
  assert_json_file "$TEST_HOME/.claude/settings.json" '
assert d["theme"] == "dark"
pre = d["hooks"]["PreToolUse"]
assert len(pre) == 1 and pre[0]["matcher"] == "Bash"
pre_cmds = [h["command"] for h in pre[0]["hooks"]]
assert "/usr/local/bin/user-pre-bash.sh" in pre_cmds
guard_matches = [c for c in pre_cmds if sys.argv[2] in c]
assert len(guard_matches) == 1, pre_cmds
stop = d["hooks"]["Stop"]
assert len(stop) == 1
stop_cmds = [h["command"] for h in stop[0]["hooks"]]
assert "/usr/local/bin/user-stop.sh" in stop_cmds
stop_matches = [c for c in stop_cmds if sys.argv[3] in c]
assert len(stop_matches) == 1, stop_cmds
' "$CLAUDE_GUARD_SH" "$CLAUDE_STOP_SH"

  # Node-only fallback path (hide python3) produces identical deduplicated merge
  if command -v node >/dev/null 2>&1; then
    local nopy_bin="$TEST_TMP/nopy-claude"
    make_clean_bin "$nopy_bin" python3
    python3 - "$TEST_HOME/.claude/settings.json" <<'PY'
import json, sys
data = {
    "hooks": {
        "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "/relocated/templates/claude/hooks/guard-shell.sh", "timeout": 10}]}],
        "Stop": [{"hooks": [{"type": "command", "command": "/relocated/templates/claude/hooks/stop-backlog.sh", "timeout": 5}]}],
    }
}
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(data, f)
PY
    PATH="$nopy_bin" AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target claude --no-prompt --skip-git-hook >/dev/null 2>&1
    assert_json_file "$TEST_HOME/.claude/settings.json" '
pre_cmds = [h["command"] for g in d["hooks"]["PreToolUse"] for h in g["hooks"]]
stop_cmds = [h["command"] for g in d["hooks"]["Stop"] for h in g["hooks"]]
assert len(pre_cmds) == 1 and sys.argv[2] in pre_cmds[0]
assert len(stop_cmds) == 1 and sys.argv[3] in stop_cmds[0]
' "$CLAUDE_GUARD_SH" "$CLAUDE_STOP_SH"
  fi

  # JSONC settings.json is left untouched
  printf '// user claude settings comment\n{"theme": "dark"}\n' > "$TEST_HOME/.claude/settings.json"
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target claude --no-prompt --skip-git-hook >/dev/null 2>&1
  grep -q '// user claude settings comment' "$TEST_HOME/.claude/settings.json"
}

@test "CL-03: registered Claude Code guard-shell.sh and stop-backlog.sh thin adapters execute end-to-end" {
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target claude --no-prompt --skip-git-hook >/dev/null 2>&1
  local reg_guard reg_stop
  reg_guard="$(python3 -c 'import json, sys; d=json.load(open(sys.argv[1])); print(d["hooks"]["PreToolUse"][0]["hooks"][0]["command"])' "$TEST_HOME/.claude/settings.json")"
  reg_stop="$(python3 -c 'import json, sys; d=json.load(open(sys.argv[1])); print(d["hooks"]["Stop"][0]["hooks"][0]["command"])' "$TEST_HOME/.claude/settings.json")"

  # PreToolUse deny emits hookSpecificOutput.permissionDecision == deny
  local deny_out allow_out
  deny_out="$(printf '{"tool_name":"Bash","tool_input":{"command":"rtk git push --force"},"cwd":"%s"}' "$REPO_ROOT" | sh -c "$reg_guard")"
  python3 -c 'import json, sys; o=json.loads(sys.argv[1]); h=o["hookSpecificOutput"]; assert h["hookEventName"]=="PreToolUse" and h["permissionDecision"]=="deny" and h["permissionDecisionReason"]' "$deny_out"

  # Non-denied command emits empty stdout (defers to host permission policy)
  allow_out="$(printf '{"tool_name":"Bash","tool_input":{"command":"git status"},"cwd":"%s"}' "$REPO_ROOT" | sh -c "$reg_guard")"
  [ -z "$allow_out" ]

  # Stop hook: silent when absent, emits systemMessage at >= 3 entries, silent when stop_hook_active=true
  local stop_empty stop_hit stop_loop
  stop_empty="$(printf '{"stop_hook_active":false,"cwd":"%s"}' "$TEST_HOME" | sh -c "$reg_stop")"
  [ -z "$stop_empty" ]

  mkdir -p "$TEST_HOME/.agent-trunk/evolution"
  cat > "$TEST_HOME/.agent-trunk/evolution/backlog.md" <<'MD'
## [2026-11-20] Entry 1
- Detail 1
## [2026-11-21] Entry 2
- Detail 2
## [2026-11-22] Entry 3
- Detail 3
MD
  stop_hit="$(printf '{"stop_hook_active":false,"cwd":"%s"}' "$TEST_HOME" | sh -c "$reg_stop")"
  python3 -c 'import json, sys; o=json.loads(sys.argv[1]); assert "3 pending entries" in o["systemMessage"] and "decision" not in o' "$stop_hit"

  stop_loop="$(printf '{"stop_hook_active":true,"cwd":"%s"}' "$TEST_HOME" | sh -c "$reg_stop")"
  [ -z "$stop_loop" ]
}

@test "CL-04: --skip-shell-guard omits PreToolUse while keeping Stop backlog hook wired" {
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target claude --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  [ -f "$TEST_HOME/.claude/CLAUDE.md" ]
  [ -f "$TEST_HOME/.claude/settings.json" ]
  assert_json_file "$TEST_HOME/.claude/settings.json" '
assert "PreToolUse" not in d["hooks"]
stop_cmds = [h["command"] for g in d["hooks"]["Stop"] for h in g["hooks"]]
assert len(stop_cmds) == 1 and sys.argv[2] in stop_cmds[0]
' "$CLAUDE_STOP_SH"
}
