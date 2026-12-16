#!/usr/bin/env bats
# Target-specific BATS verification suite for Cursor (<= 350 lines).
# Scope: Cursor layout/settings.json merge/JSONC, hooks.json merge/dedup/JSONC
# (python3 & node backends), guard-shell.sh permission protocol, and pre-commit delegation.
# Shared core contracts (overlay engine, multi-target, auditModel config) live in core.bats.

setup() {
  load 'lib/test_helpers'
  setup_isolated_env
}

teardown() {
  teardown_isolated_env
}

_cursor_settings_path() {
  if [ "$(uname -s)" = "Darwin" ]; then
    printf '%s\n' "$TEST_HOME/Library/Application Support/Cursor/User/settings.json"
  else
    printf '%s\n' "$TEST_XDG/Cursor/User/settings.json"
  fi
}

_assert_cursor_perm() {
  local expected="$1" cmd="$2"
  local payload out
  payload="$(python3 -c 'import json, sys; print(json.dumps({"command": sys.argv[1], "workspacePaths": [sys.argv[2]]}))' "$cmd" "$REPO_ROOT")"
  out="$(printf '%s' "$payload" | "$CURSOR_GUARD_SH")"
  python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d.get("permission") == sys.argv[2], f"got {d}"
assert "decision" not in d, f"unexpected decision key in permission protocol: {d}"
if sys.argv[2] == "deny":
    assert d.get("user_message") and d.get("agent_message"), f"missing deny messages: {d}"
' "$out" "$expected"
}

@test "U-01: Cursor fresh layout (generic SSOT skills + User Rules), idempotent re-run, settings.json merge, and JSONC safety" {
  local settings_json
  settings_json="$(_cursor_settings_path)"
  mkdir -p "$(dirname "$settings_json")"
  cat > "$settings_json" <<'JSON'
{
    "editor.fontSize": 14,
    "cursor.general.globalCursorIgnoreList": [
        "**/custom-secret.txt"
    ]
}
JSON

  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target cursor --no-prompt --skip-git-hook >/dev/null 2>&1

  [ -d "$TEST_HOME/.cursor/skills" ]
  [ ! -L "$TEST_HOME/.cursor/skills" ]
  [ ! -e "$TEST_HOME/.cursor/agents" ]
  [ ! -e "$TEST_HOME/.cursor/commands" ]
  [ "$(readlink "$TEST_HOME/.cursor/skills/lamp")" = "$REPO_ROOT/templates/generic/skills/lamp" ]
  [ "$(readlink "$TEST_HOME/.cursor/skills/till-repo")" = "$REPO_ROOT/templates/generic/skills/till-repo" ]
  [ -f "$TEST_HOME/.cursor/.agent-trunk-manifest.json" ]
  assert_json_file "$TEST_HOME/.cursor/.agent-trunk-manifest.json" \
    'assert d["mode"] == "overlay" and "lamp" in d["skills"] and "agents" not in d and "commands" not in d and "baseGenericDir" not in d and "preset" not in d'
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["baseGenericDir"] == sys.argv[2] and d["auditModel"] == "" and "budgetProfile" not in d' \
    "$REPO_ROOT/templates/generic"

  local rules_text
  rules_text="$(
    GENERIC_DIR="$REPO_ROOT/templates/generic"
    # shellcheck source=scripts/targets/cursor.sh
    source "$REPO_ROOT/scripts/targets/cursor.sh"
    cursor_user_rules_text
  )"
  grep -q '# agent-trunk Core Principles' <<<"$rules_text"
  grep -q '# Engineering Roots' <<<"$rules_text"
  assert_not_grep_text 'trigger: always_on' "$rules_text"

  assert_json_file "$settings_json" '
assert d["editor.fontSize"] == 14
lst = d["cursor.general.globalCursorIgnoreList"]
for item in ("**/custom-secret.txt", "**/.env", "**/.env.*", "!**/.env.example", "**/*.pem", "**/*.key", "**/id_rsa*", "**/credentials*.json", "**/secrets*.json"):
    assert item in lst, f"missing {item!r} in {lst}"
'
  assert_find_count -eq 1 "$(dirname "$settings_json")" -name 'settings.json.*.bak'

  # Idempotent re-run produces zero additional backups
  local before_hbaks after_hbaks rerun_out
  before_hbaks="$(count_find "$TEST_HOME/.cursor" -name 'hooks.json.*.bak')"
  rerun_out="$(AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target cursor --no-prompt --skip-git-hook 2>&1)"
  after_hbaks="$(count_find "$TEST_HOME/.cursor" -name 'hooks.json.*.bak')"
  [ "$before_hbaks" = "$after_hbaks" ]
  assert_find_count -eq 1 "$(dirname "$settings_json")" -name 'settings.json.*.bak'
  grep -q 'hooks: up-to-date' <<<"$rerun_out"
  grep -q 'ignore: up-to-date' <<<"$rerun_out"

  # JSONC settings.json is left untouched
  printf '// settings comment\n{"editor.fontSize": 14}\n' > "$settings_json"
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target cursor --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  grep -q '// settings comment' "$settings_json"
}

@test "U-02: hooks.json merge preserves custom hooks, deduplicates legacy/relocated guards (python3 & node), enforces failClosed=true, and protects JSONC" {
  mkdir -p "$TEST_HOME/.cursor"
  python3 - "$TEST_HOME/.cursor/hooks.json" "$CURSOR_GUARD_SH" <<'PY'
import json, sys
dst, guard = sys.argv[1:3]
data = {
    "version": 1,
    "hooks": {
        "beforeShellExecution": [
            {"command": "/usr/local/bin/user-custom-guard.sh", "failClosed": False},
            {"command": guard, "failClosed": False},
            {"command": "/old/path/agent-trunk/templates/cursor/hooks/guard-shell.sh", "failClosed": True},
            {"command": "/old/path/agent-trunk/hooks/guard-shell.sh", "failClosed": True},
            {"command": "/old/path/cursor-agent-trunk/hooks/guard-shell.sh", "failClosed": True},
        ]
    },
}
with open(dst, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY

  "$INSTALL_SH" --target cursor --no-prompt --skip-git-hook >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.cursor/hooks.json" \
    'lst = d["hooks"]["beforeShellExecution"]; assert d["version"] == 1 and len(lst) == 2 and lst[0]["command"] == "/usr/local/bin/user-custom-guard.sh" and lst[0]["failClosed"] is False and lst[1]["command"] == sys.argv[2] and lst[1]["failClosed"] is True and all("/old/path/" not in h["command"] for h in lst)' \
    "$CURSOR_GUARD_SH"
  assert_find_count -ge 1 "$TEST_HOME/.cursor" -name 'hooks.json.*.bak'

  # Verify node backend parity when node is available
  if command -v node >/dev/null 2>&1; then
    local node_only_bin="$TEST_TMP/cursor-node-only-bin"
    make_clean_bin "$node_only_bin" python3
    python3 - "$TEST_HOME/.cursor/hooks.json" <<'PY'
import json, sys
data = {
    "version": 1,
    "hooks": {
        "beforeShellExecution": [
            {"command": "/usr/local/bin/user-custom-guard.sh", "failClosed": False},
            {"command": "/old/path/agent-trunk/templates/cursor/hooks/guard-shell.sh", "failClosed": True},
            {"command": "/old/path/agent-trunk/hooks/guard-shell.sh", "failClosed": True},
        ]
    },
}
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
    local before_nbaks after_nbaks
    before_nbaks="$(count_find "$TEST_HOME/.cursor" -name 'hooks.json.*.bak')"
    PATH="$node_only_bin" "$INSTALL_SH" --target cursor --no-prompt --skip-git-hook >/dev/null 2>&1
    assert_json_file "$TEST_HOME/.cursor/hooks.json" \
      'lst = d["hooks"]["beforeShellExecution"]; assert len(lst) == 2 and lst[0]["command"] == "/usr/local/bin/user-custom-guard.sh" and lst[1]["command"] == sys.argv[2] and lst[1]["failClosed"] is True and all("/old/path/" not in h["command"] for h in lst)' \
      "$CURSOR_GUARD_SH"
    after_nbaks="$(count_find "$TEST_HOME/.cursor" -name 'hooks.json.*.bak')"
    [ "$after_nbaks" -gt "$before_nbaks" ]
  fi

  # JSONC / invalid hooks.json is left untouched; manual hint reflects stop hook and --skip-shell-guard
  printf '// cursor hooks comment\n{"version": 1}\n' > "$TEST_HOME/.cursor/hooks.json"
  local jsonc_err="$TEST_TMP/cursor-jsonc.err"
  local jsonc_skip_err="$TEST_TMP/cursor-jsonc-skip.err"
  "$INSTALL_SH" --target cursor --no-prompt --skip-git-hook >/dev/null 2>"$jsonc_err"
  grep -q '// cursor hooks comment' "$TEST_HOME/.cursor/hooks.json"
  grep -q 'guard-shell.sh' "$jsonc_err"
  grep -q 'stop-backlog.sh' "$jsonc_err"

  "$INSTALL_SH" --target cursor --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>"$jsonc_skip_err"
  grep -q '// cursor hooks comment' "$TEST_HOME/.cursor/hooks.json"
  grep -q 'stop-backlog.sh' "$jsonc_skip_err"
  assert_not_grep_file 'guard-shell.sh' "$jsonc_skip_err"
}

@test "U-03: templates/cursor/hooks/guard-shell.sh and stop-backlog.sh enforce Cursor permission and followup protocols" {
  _assert_cursor_perm "deny" "rtk git push --force"
  _assert_cursor_perm "allow" "rtk git status"

  local bad_cur_out
  bad_cur_out="$(printf '{not-valid-json' | "$CURSOR_GUARD_SH")"
  python3 -c 'import json, sys; d = json.loads(sys.argv[1]); assert d.get("permission") == "deny"' "$bad_cur_out"

  # Cursor stop-backlog.sh smoke (notify -> {} stdout + stderr reminder; evolve -> followup_message; loop_count>=1 -> silent)
  mkdir -p "$TEST_HOME/.agent-trunk/evolution"
  printf '## [2026-11-20] A\n## [2026-11-21] B\n## [2026-11-22] C\n' > "$TEST_HOME/.agent-trunk/evolution/backlog.md"
  local cur_stop_notify cur_stop_err="$TEST_TMP/cur-stop-notify.err" cur_stop_evolve cur_stop_loop
  cur_stop_notify="$(printf '{"status":"completed","loop_count":0,"cwd":"%s"}' "$TEST_HOME" | "$CURSOR_STOP_SH" 2>"$cur_stop_err")"
  python3 -c 'import json, sys; d = json.loads(sys.argv[1]); assert d == {}' "$cur_stop_notify"
  grep -q '3 pending entries' "$cur_stop_err"
  cur_stop_evolve="$(printf '{"status":"completed","loop_count":0,"cwd":"%s"}' "$TEST_HOME" | AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=evolve "$CURSOR_STOP_SH")"
  python3 -c 'import json, sys; d = json.loads(sys.argv[1]); assert "evolve-trunk" in d["followup_message"]' "$cur_stop_evolve"
  cur_stop_loop="$(printf '{"status":"completed","loop_count":1,"cwd":"%s"}' "$TEST_HOME" | AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=evolve "$CURSOR_STOP_SH")"
  [ -z "$cur_stop_loop" ]
}

@test "U-04: templates/cursor/hooks/pre-commit delegates to generic gitleaks hook and chains local hook" {
  local pc_repo="$TEST_TMP/cursor-precommit-repo"
  local pc_bin="$TEST_TMP/cursor-precommit-bin"
  mkdir -p "$pc_repo" "$pc_bin"
  git -C "$pc_repo" init -q
  git -C "$pc_repo" config user.email "test@example.com"
  git -C "$pc_repo" config user.name "Test"

  cat > "$pc_bin/gitleaks" <<'SH'
#!/bin/sh
if [ "$1" = "git" ] && [ "$2" = "--help" ]; then exit 0; fi
if [ "$1" = "git" ]; then
  echo "cursor-pre-commit-gitleaks-ran" > "$PC_GITLEAKS_LOG"
  exit 0
fi
exit 1
SH
  chmod +x "$pc_bin/gitleaks"

  cat > "$pc_repo/.git/hooks/pre-commit" <<'SH'
#!/bin/sh
echo "cursor-local-chained" > "$(git rev-parse --show-toplevel)/.cursor-local-marker"
SH
  chmod +x "$pc_repo/.git/hooks/pre-commit"

  (
    cd "$pc_repo"
    PC_GITLEAKS_LOG="$TEST_TMP/pc-gitleaks.log" PATH="$pc_bin:$PATH" "$CURSOR_PRE_COMMIT"
  )
  grep -q "cursor-pre-commit-gitleaks-ran" "$TEST_TMP/pc-gitleaks.log"
  grep -q "cursor-local-chained" "$pc_repo/.cursor-local-marker"
}
