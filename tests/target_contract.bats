#!/usr/bin/env bats
# Data-driven target contract suite powered by scripts/targets/targets.tsv.
# Validates the catalog parser, runs the shared deployment contract across every
# target declared in targets.tsv, and proves hookless targets (post_hook=-) work
# with zero target-specific .sh files.

load 'lib/test_helpers'

setup() {
  setup_isolated_env
  COMMON_SH="$REPO_ROOT/scripts/lib/common.sh"
  TARGETS_TSV="$REPO_ROOT/scripts/targets/targets.tsv"
}

teardown() {
  teardown_isolated_env
}

@test "TC-01: targets.tsv catalog parser validates schema, fails closed on bad catalogs, and matches PowerShell 7" {
  local sh_ids
  sh_ids="$(bash -euo pipefail -c '
    REPO_ROOT="$1"
    source "$2"
    list_target_ids
    echo "---"
    get_default_target_id
    echo "---"
    if target_supports_managed_rules antigravity; then echo "agy=1"; fi
    if ! target_supports_managed_rules cursor; then echo "cur=0"; fi
    if target_supports_managed_rules claude; then echo "cl=1"; fi
  ' _ "$REPO_ROOT" "$COMMON_SH")"
  grep -q '^antigravity$' <<<"$sh_ids"
  grep -q '^cursor$' <<<"$sh_ids"
  grep -q '^claude$' <<<"$sh_ids"
  local extra_tid
  for extra_tid in codex opencode copilot gemini qwen kimi kiro; do
    grep -q "^${extra_tid}$" <<<"$sh_ids"
  done
  grep -q '^agy=1$' <<<"$sh_ids"
  grep -q '^cur=0$' <<<"$sh_ids"
  grep -q '^cl=1$' <<<"$sh_ids"

  # Fail closed on missing, duplicate id, bad column count, bad rules_mode, bad path
  local bad_dir="$TEST_TMP/bad-catalogs"
  mkdir -p "$bad_dir"
  printf 'id\tdisplay_name\tconfig_rel_dir\tskills_rel_dir\trules_mode\trules_rel_path\tsupports_presets\tsupports_also_skills\ttemplate_dir\tpost_hook\n' > "$bad_dir/empty.tsv"
  printf 'foo\tFoo\t.foo\tskills\tdir\trules\t1\t0\t-\t-\nfoo\tFoo2\t.foo2\tskills\tdir\trules\t1\t0\t-\t-\n' > "$bad_dir/dup.tsv"
  printf 'foo\tFoo\t.foo\tskills\tinvalid-mode\trules\t1\t0\t-\t-\n' > "$bad_dir/bad-mode.tsv"
  printf 'foo\tFoo\t../escape\tskills\tdir\trules\t1\t0\t-\t-\n' > "$bad_dir/bad-path.tsv"
  printf 'foo\tFoo\t@xdg/\tskills\tdir\trules\t1\t0\t-\t-\n' > "$bad_dir/bad-xdg-empty.tsv"
  printf 'foo\tFoo\t@other/foo\tskills\tdir\trules\t1\t0\t-\t-\n' > "$bad_dir/bad-xdg-prefix.tsv"
  printf 'all\tAll\t.all\tskills\tdir\trules\t1\t0\t-\t-\n' > "$bad_dir/reserved-all.tsv"
  printf 'foo\tFoo\t.foo\n' > "$bad_dir/short.tsv"

  local bad_file
  for bad_file in "$bad_dir/missing.tsv" "$bad_dir/empty.tsv" "$bad_dir/dup.tsv" "$bad_dir/bad-mode.tsv" "$bad_dir/bad-path.tsv" "$bad_dir/bad-xdg-empty.tsv" "$bad_dir/bad-xdg-prefix.tsv" "$bad_dir/reserved-all.tsv" "$bad_dir/short.tsv"; do
    run bash -euo pipefail -c 'REPO_ROOT="$1"; source "$2"; read_target_catalog_rows "$3"' _ "$REPO_ROOT" "$COMMON_SH" "$bad_file"
    [ "$status" -ne 0 ]
  done

  if command -v pwsh >/dev/null 2>&1; then
    local ps_ids sh_only_ids
    sh_only_ids="$(bash -euo pipefail -c 'REPO_ROOT="$1"; source "$2"; list_target_ids' _ "$REPO_ROOT" "$COMMON_SH")"
    ps_ids="$(pwsh -NoProfile -Command ". '$REPO_ROOT/scripts/lib/common.ps1'; (Get-TargetIds -CatalogPath '$TARGETS_TSV') -join \"\`n\"")"
    [ "$sh_only_ids" = "$ps_ids" ]
  fi

  # Forbidden-path check fails closed when targets.tsv is missing (no fail-open on catalog error)
  local no_cat_repo="$TEST_TMP/no-cat-repo"
  mkdir -p "$no_cat_repo"
  run bash -euo pipefail -c '
    REPO_ROOT="$1"
    source "$2"
    get_agent_trunk_home "$HOME/.cursor/trunk"
  ' _ "$no_cat_repo" "$COMMON_SH"
  [ "$status" -ne 0 ]
}

@test "TC-02: every target in targets.tsv satisfies fresh layout, rules_mode, overlay/prune, and idempotent re-run contracts" {
  local extra_dir="$TEST_TMP/contract-extra"
  mkdir -p "$extra_dir/skills/contract-extra-skill" "$extra_dir/rules"
  printf '# Contract Extra Skill\n' > "$extra_dir/skills/contract-extra-skill/SKILL.md"
  printf '# Contract Extra Rule\n' > "$extra_dir/rules/zz-contract-extra.md"

  local rows
  rows="$(bash -euo pipefail -c 'REPO_ROOT="$1"; source "$2"; read_target_catalog_rows' _ "$REPO_ROOT" "$COMMON_SH")"
  local id disp cfg_rel sk_rel rmode rpath sp sa tdir phook
  while IFS=$'\t' read -r id disp cfg_rel sk_rel rmode rpath sp sa tdir phook; do
    local t_home="$TEST_TMP/home-$id"
    local t_xdg="$t_home/.xdg-config"
    local t_cfg
    t_cfg="$(XDG_CONFIG_HOME="$t_xdg" bash -euo pipefail -c 'REPO_ROOT="$1"; source "$2"; resolve_target_config_dir "$3" "$4"' _ "$REPO_ROOT" "$COMMON_SH" "$cfg_rel" "$t_home")"
    mkdir -p "$t_home" "$t_xdg"

    # Seed pre-existing user content for managed-file targets & unmanaged user dirs
    mkdir -p "$t_cfg/agents"
    printf 'user-agent\n' > "$t_cfg/agents/keep.md"
    if [ "$rmode" = "managed-file" ]; then
      mkdir -p "$(dirname "$t_cfg/$rpath")"
      printf '# User Personal Note\nKeep me.\n' > "$t_cfg/$rpath"
    fi

    HOME="$t_home" XDG_CONFIG_HOME="$t_xdg" AGENT_TRUNK_HOME="$t_home/.agent-trunk" AGENT_TRUNK_EXTRA_DIR="" \
      "$INSTALL_SH" --target "$id" --extra-dir "$extra_dir" --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1

    # Skills + manifest + unmanaged user dir preservation
    [ "$(readlink "$t_cfg/$sk_rel/lamp")" = "$REPO_ROOT/templates/generic/skills/lamp" ]
    [ "$(readlink "$t_cfg/$sk_rel/contract-extra-skill")" = "$extra_dir/skills/contract-extra-skill" ]
    [ -f "$t_cfg/agents/keep.md" ]
    assert_json_file "$t_cfg/.agent-trunk-manifest.json" \
      'assert d["mode"] == "overlay" and "lamp" in d["skills"] and "contract-extra-skill" in d["skills"]'

    # Rules mode contract (100% model-agnostic Trunk rules; no model-preset.md in target rules)
    if [ "$rmode" = "dir" ]; then
      [ -L "$t_cfg/$rpath/principles.md" ]
      [ -L "$t_cfg/$rpath/model-routing.md" ]
      [ -L "$t_cfg/$rpath/roots.md" ]
      [ ! -e "$t_cfg/$rpath/model-preset.md" ]
      [ ! -L "$t_cfg/$rpath/model-preset.md" ]
      [ "$(readlink "$t_cfg/$rpath/zz-contract-extra.md")" = "$extra_dir/rules/zz-contract-extra.md" ]
    elif [ "$rmode" = "managed-file" ]; then
      grep -q 'Keep me\.' "$t_cfg/$rpath"
      grep -q '<!-- BEGIN agent-trunk managed rules -->' "$t_cfg/$rpath"
      grep -q '# Contract Extra Rule' "$t_cfg/$rpath"
      assert_not_grep_file 'Model Preset:' "$t_cfg/$rpath"
      assert_not_grep_file 'Model Map:' "$t_cfg/$rpath"
      assert_find_count -eq 1 "$t_cfg" -name "$(basename "$rpath").*.bak"
    else
      [ ! -e "$t_cfg/rules" ]
    fi

    # Idempotent re-run produces zero additional backups
    local before_baks after_baks
    before_baks="$(count_find "$t_cfg" -name '*.bak')"
    HOME="$t_home" XDG_CONFIG_HOME="$t_xdg" AGENT_TRUNK_HOME="$t_home/.agent-trunk" AGENT_TRUNK_EXTRA_DIR="" \
      "$INSTALL_SH" --target "$id" --extra-dir "$extra_dir" --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
    after_baks="$(count_find "$t_cfg" -name '*.bak')"
    [ "$after_baks" -eq "$before_baks" ]

    # Revert without --extra-dir prunes extra skill (and extra rule) without touching user files
    HOME="$t_home" XDG_CONFIG_HOME="$t_xdg" AGENT_TRUNK_HOME="$t_home/.agent-trunk" AGENT_TRUNK_EXTRA_DIR="" \
      "$INSTALL_SH" --target "$id" --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
    [ ! -e "$t_cfg/$sk_rel/contract-extra-skill" ]
    [ ! -L "$t_cfg/$sk_rel/contract-extra-skill" ]
    [ -f "$t_cfg/agents/keep.md" ]
    if [ "$rmode" = "dir" ]; then
      [ ! -e "$t_cfg/$rpath/zz-contract-extra.md" ]
    elif [ "$rmode" = "managed-file" ]; then
      assert_not_grep_file '# Contract Extra Rule' "$t_cfg/$rpath"
      # Broken marker fails closed without mutating file
      printf 'Top\n<!-- BEGIN agent-trunk managed rules -->\nunclosed\n' > "$t_cfg/$rpath"
      run env HOME="$t_home" XDG_CONFIG_HOME="$t_xdg" AGENT_TRUNK_HOME="$t_home/.agent-trunk" AGENT_TRUNK_EXTRA_DIR="" \
        "$INSTALL_SH" --target "$id" --no-prompt --skip-git-hook --skip-shell-guard
      [ "$status" -ne 0 ]
      grep -q '^unclosed$' "$t_cfg/$rpath"
    fi
  done <<< "$rows"
}

@test "TC-03: synthetic hookless target, @xdg XDG_CONFIG_HOME routing/fallback, and set -e manifest guard" {
  local synth_tsv="$TEST_TMP/synth-targets.tsv"
  cat > "$synth_tsv" <<'TSV'
id	display_name	config_rel_dir	skills_rel_dir	rules_mode	rules_rel_path	supports_presets	supports_also_skills	template_dir	post_hook
synth-ade	Synthetic ADE	.synth-ade	skills	managed-file	AGENTS.md	1	0	-	-
TSV

  bash -euo pipefail -c '
    REPO_ROOT="$1"
    GENERIC_DIR="$REPO_ROOT/templates/generic"
    TIMESTAMP="20261125_060000"
    RESOLVED_EXTRA_DIRS=()
    source "$2"
    GENERATED_PRESET_PATH=""
    GENERATED_LANG_PATH=""
    ACTIVE_PRESET="host-default"
    deploy_target_spec "synth-ade" "$3" >/dev/null
  ' _ "$REPO_ROOT" "$COMMON_SH" "$synth_tsv"

  [ -f "$TEST_HOME/.synth-ade/AGENTS.md" ]
  grep -q '<!-- BEGIN agent-trunk managed rules -->' "$TEST_HOME/.synth-ade/AGENTS.md"
  grep -q '# agent-trunk Core Principles' "$TEST_HOME/.synth-ade/AGENTS.md"
  grep -q '# Model Routing Constitution' "$TEST_HOME/.synth-ade/AGENTS.md"
  assert_not_grep_file 'Model Map:' "$TEST_HOME/.synth-ade/AGENTS.md"
  [ "$(readlink "$TEST_HOME/.synth-ade/skills/lamp")" = "$REPO_ROOT/templates/generic/skills/lamp" ]
  assert_json_file "$TEST_HOME/.synth-ade/.agent-trunk-manifest.json" \
    'assert d["mode"] == "overlay" and "lamp" in d["skills"]'

  # opencode honors custom absolute XDG_CONFIG_HOME (writes nothing under ~/.config/opencode) and falls back on unset/relative XDG_CONFIG_HOME
  local xdg_home="$TEST_TMP/xdg-home" custom_xdg="$TEST_TMP/custom-xdg"
  mkdir -p "$xdg_home" "$custom_xdg"
  HOME="$xdg_home" XDG_CONFIG_HOME="$custom_xdg" AGENT_TRUNK_HOME="$xdg_home/.agent-trunk" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target opencode --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  [ -f "$custom_xdg/opencode/AGENTS.md" ]
  [ -L "$custom_xdg/opencode/skills/lamp" ]
  [ ! -e "$xdg_home/.config/opencode" ]
  # Active XDG target dir is rejected as AGENT_TRUNK_HOME
  run env HOME="$xdg_home" XDG_CONFIG_HOME="$custom_xdg" bash -euo pipefail -c 'REPO_ROOT="$1"; source "$2"; get_agent_trunk_home "$3"' _ "$REPO_ROOT" "$COMMON_SH" "$custom_xdg/opencode/sub"
  [ "$status" -ne 0 ]
  # Relative XDG_CONFIG_HOME is ignored per XDG spec -> falls back to $HOME/.config/opencode
  HOME="$xdg_home" XDG_CONFIG_HOME="relative/xdg" AGENT_TRUNK_HOME="$xdg_home/.agent-trunk" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target opencode --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  [ -f "$xdg_home/.config/opencode/AGENTS.md" ]
  [ -L "$xdg_home/.config/opencode/skills/lamp" ]

  # set -e must remain active inside deploy_target_spec -> install_target_overlay (no || suppressing errors)
  if [ "$(id -u)" -ne 0 ]; then
    local ro_home="$TEST_TMP/ro-home"
    mkdir -p "$ro_home/.cursor/skills"
    printf '{"schemaVersion":1,"mode":"overlay","skills":[]}\n' > "$ro_home/.cursor/.agent-trunk-manifest.json"
    chmod 555 "$ro_home/.cursor/skills"
    run env HOME="$ro_home" AGENT_TRUNK_HOME="$ro_home/.agent-trunk" AGENT_TRUNK_EXTRA_DIR="" \
      "$INSTALL_SH" --target cursor --no-prompt --skip-git-hook --skip-shell-guard
    chmod 755 "$ro_home/.cursor/skills"
    [ "$status" -ne 0 ]
    assert_json_file "$ro_home/.cursor/.agent-trunk-manifest.json" \
      'assert d["skills"] == [], f"manifest recorded unlinked skills: {d}"'
  fi
}
