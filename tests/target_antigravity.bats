#!/usr/bin/env bats
# Target-specific BATS verification suite for Antigravity (<= 350 lines).
# Scope: Antigravity layout/skip flags, hooks.json merge/JSONC, registered PreToolUse
# execution smoke, and --also-link-skills protection/validation.
# Shared core contracts (presets, --lang, PTY, multi-target, Cloud VM) live in core.bats.

setup() {
  load 'lib/test_helpers'
  setup_isolated_env
}

teardown() {
  teardown_isolated_env
}

@test "A-01: Antigravity fresh layout, idempotent re-run (zero extra .bak), and --skip-* flags" {
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt >/dev/null 2>&1

  [ -d "$TEST_HOME/.gemini/config/rules" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules" ]
  [ -d "$TEST_HOME/.gemini/config/skills" ]
  [ ! -L "$TEST_HOME/.gemini/config/skills" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/principles.md")" = "$REPO_ROOT/templates/generic/rules/principles.md" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/model-routing.md")" = "$REPO_ROOT/templates/generic/rules/model-routing.md" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/roots.md")" = "$REPO_ROOT/templates/generic/rules/roots.md" ]
  [ ! -e "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/skills/lamp")" = "$REPO_ROOT/templates/generic/skills/lamp" ]
  [ -f "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" ]
  [ -f "$TEST_HOME/.agent-trunk/config.json" ]
  assert_json_file "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" '
assert d["mode"] == "overlay" and "principles.md" in d["rules"] and "model-preset.md" not in d["rules"] and "lamp" in d["skills"]
for k in ("preset", "presetSource", "lang", "budgetProfile", "extraDirs", "baseGenericDir"):
    assert k not in d, f"unexpected cross-target key {k} in target manifest"
'
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["schemaVersion"] == 1 and d["preset"] == "host-default" and d["presetSource"] == "host-default" and d["lang"] == "auto" and d["budgetProfile"] == "economy"'
  [ -f "$TEST_HOME/.gemini/config/hooks.json" ]

  assert_json_file "$TEST_HOME/.gemini/config/hooks.json" '
guard = d["agent-trunk-shell-guard"]
assert isinstance(guard["PreToolUse"], list) and len(guard["PreToolUse"]) == 1
assert guard["PreToolUse"][0]["matcher"] == "run_command"
hooks = guard["PreToolUse"][0]["hooks"]
assert isinstance(hooks, list) and len(hooks) == 1
assert sys.argv[2] in hooks[0]["command"]
assert hooks[0]["timeout"] == 10
' "$GUARD_SH"

  # Idempotent re-run creates zero extra hooks.json backups
  local before_baks after_baks out_rerun
  before_baks="$(count_find "$TEST_HOME/.gemini/config" -name 'hooks.json.*.bak')"
  out_rerun="$("$INSTALL_SH" --target antigravity --no-prompt 2>&1)"
  after_baks="$(count_find "$TEST_HOME/.gemini/config" -name 'hooks.json.*.bak')"
  [ "$before_baks" = "$after_baks" ]
  grep -q 'shell-guard: up-to-date' <<<"$out_rerun"

  # --skip-shell-guard and --skip-git-hook deploy skills while skipping hooks.json and pre-commit
  local skip_home="$TEST_TMP/skip-home"
  local skip_gitcfg="$TEST_TMP/skip-gitconfig"
  mkdir -p "$skip_home"
  : > "$skip_gitcfg"
  HOME="$skip_home" GIT_CONFIG_GLOBAL="$skip_gitcfg" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  [ -d "$skip_home/.gemini/config/skills" ]
  [ ! -L "$skip_home/.gemini/config/skills" ]
  [ -L "$skip_home/.gemini/config/skills/lamp" ]
  [ ! -e "$skip_home/.gemini/config/hooks.json" ]
  [ ! -e "$skip_home/.git-hooks/pre-commit" ]
}

@test "A-02: hooks.json merge preserves custom hooks, updates stale guard with .bak, and keeps JSONC/invalid JSON untouched" {
  mkdir -p "$TEST_HOME/.gemini/config"
  cat > "$TEST_HOME/.gemini/config/hooks.json" <<'JSON'
{
  "user-custom-hook": {
    "Stop": [
      { "type": "command", "command": "echo done" }
    ]
  },
  "agent-trunk-shell-guard": {
    "PreToolUse": [
      {
        "matcher": "run_command",
        "hooks": [
          { "type": "command", "command": "/old/path/guard-shell.sh", "timeout": 5 }
        ]
      }
    ]
  }
}
JSON

  "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.gemini/config/hooks.json" '
assert "user-custom-hook" in d
assert d["user-custom-hook"]["Stop"][0]["command"] == "echo done"
assert sys.argv[2] in d["agent-trunk-shell-guard"]["PreToolUse"][0]["hooks"][0]["command"]
' "$GUARD_SH"
  assert_find_count -ge 1 "$TEST_HOME/.gemini/config" -name 'hooks.json.*.bak'

  # JSONC and malformed JSON must remain byte-identical
  local bad_json expected_file="$TEST_TMP/expected-hooks.json"
  for bad_json in $'// comment\n{"user-custom": {}}\n' '{malformed-json'; do
    printf '%s' "$bad_json" > "$TEST_HOME/.gemini/config/hooks.json"
    printf '%s' "$bad_json" > "$expected_file"
    "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook >/dev/null 2>&1
    cmp -s "$TEST_HOME/.gemini/config/hooks.json" "$expected_file"
  done
}

@test "A-03: registered PreToolUse command in hooks.json executes guard-shell.sh (deny dangerous / ask safe)" {
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook >/dev/null 2>&1
  local hook_cmd
  hook_cmd="$(python3 -c 'import json, sys; d = json.load(open(sys.argv[1], encoding="utf-8")); print(d["agent-trunk-shell-guard"]["PreToolUse"][0]["hooks"][0]["command"])' "$TEST_HOME/.gemini/config/hooks.json")"
  [ -n "$hook_cmd" ]

  local deny_payload ask_payload deny_out ask_out
  deny_payload="$(python3 -c 'import json, sys; print(json.dumps({"toolCall": {"name": "run_command", "args": {"CommandLine": "git push --force origin main"}}, "cwd": sys.argv[1]}))' "$REPO_ROOT")"
  ask_payload="$(python3 -c 'import json, sys; print(json.dumps({"toolCall": {"name": "run_command", "args": {"CommandLine": "git status"}}, "cwd": sys.argv[1]}))' "$REPO_ROOT")"

  deny_out="$(printf '%s' "$deny_payload" | /bin/sh -c "$hook_cmd")"
  python3 -c 'import json, sys; assert json.loads(sys.argv[1])["decision"] == "deny"' "$deny_out"

  ask_out="$(printf '%s' "$ask_payload" | /bin/sh -c "$hook_cmd")"
  python3 -c 'import json, sys; assert json.loads(sys.argv[1])["decision"] == "ask"' "$ask_out"
}

@test "A-04: --also-link-skills protects external skills, backs up collisions, prunes extras, and rejects invalid paths" {
  local also_dir="$TEST_HOME/.agents/skills"
  local also_extra="$TEST_TMP/also-extra"
  mkdir -p "$also_dir/ext-keep" "$also_dir/lamp" "$also_extra/rules" "$also_extra/skills/priv-also"
  printf '# ext\n' > "$also_dir/ext-keep/SKILL.md"
  printf '# local colliding lamp\n' > "$also_dir/lamp/SKILL.md"
  printf '# priv also\n' > "$also_extra/skills/priv-also/SKILL.md"

  "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook \
    --extra-dir "$also_extra" --also-link-skills "$also_dir" >/dev/null 2>&1
  [ -L "$also_dir/lamp" ]
  [ -L "$also_dir/priv-also" ]
  [ -f "$also_dir/ext-keep/SKILL.md" ]
  assert_find_count -ge 1 "$TEST_HOME/.gemini/config" -maxdepth 2 -name 'lamp' -path '*skills_unmanaged_backup_*'

  # Base-only re-run prunes stale extra while keeping external skill
  "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook \
    --also-link-skills "$also_dir" >/dev/null 2>&1
  [ ! -e "$also_dir/priv-also" ]
  [ ! -L "$also_dir/priv-also" ]
  [ -f "$also_dir/ext-keep/SKILL.md" ]

  # Reject invalid --also-link-skills targets (in-process via resolve_also_skills_dir + CLI smoke)
  ln -sfn "$also_dir" "$TEST_TMP/sym-also"
  touch "$TEST_TMP/file-also"
  BASH_ENV="" bash -s -- "$COMMON_SH" "$REPO_ROOT" "$also_extra" "$TEST_TMP/sym-also" "$TEST_TMP/file-also" <<'SH'
set -euo pipefail
source "$1"
REPO_ROOT="$2"
GENERIC_DIR="$2/templates/generic"
CURSOR_DIR="$2/templates/cursor"
RESOLVED_EXTRA_DIRS=("$3")
for bad in "$2/templates/generic/skills" "$2/templates" "$3/rules" "$4" "$5"; do
  if (ALSO_SKILLS_DIR="$bad" resolve_also_skills_dir) >/dev/null 2>&1; then
    echo "Expected rejection for --also-link-skills '$bad'" >&2
    exit 1
  fi
done
SH
  run "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --also-link-skills ""
  [ "$status" -ne 0 ]
  run "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --also-link-skills "$TEST_TMP/sym-also"
  [ "$status" -ne 0 ]
}
