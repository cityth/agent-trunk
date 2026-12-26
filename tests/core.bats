#!/usr/bin/env bats
# Common core BATS verification suite for agent-trunk (Unix/Linux/WSL SSOT).
# Covers syntax/CLI, drift sensor, guard-shell.sh (125+ parallelized), overlay/manifest
# engine, Gitleaks hooks, release SSOT parser parity, setup.sh, --audit-model/--lang/PTY,
# O(1) multi-target wiring, Cloud VM (.agents/install.sh), and BATS pinning/isolation.

setup_file() {
  load 'lib/test_helpers'
  export CLOUD_CACHE_TMP=""
  if [ "$(uname -s)" = "Linux" ]; then
    CLOUD_CACHE_TMP="$(mktemp -d)"
    local iso_repo="$CLOUD_CACHE_TMP/iso-repo"
    local vm_bin="$CLOUD_CACHE_TMP/vm-bin"
    local vm_clean="$CLOUD_CACHE_TMP/vm-clean-bin"
    local vm_nopy="$CLOUD_CACHE_TMP/vm-no-py-bin"
    mkdir -p "$iso_repo" "$vm_bin"
    make_clean_bin "$vm_clean" node
    make_clean_bin "$vm_nopy" python3 node

    local relpath
    while IFS= read -r -d '' relpath; do
      if [ ! -f "$REPO_ROOT/$relpath" ]; then
        continue
      fi
      mkdir -p "$iso_repo/$(dirname "$relpath")"
      cp -p "$REPO_ROOT/$relpath" "$iso_repo/$relpath"
    done < <(git -C "$REPO_ROOT" ls-files -z -- \
      .agents/install.sh install.sh scripts/lib/common.sh \
      scripts/targets/antigravity.sh scripts/targets/claude.sh scripts/targets/cursor.sh scripts/targets/targets.tsv \
      templates/generic templates/claude templates/cursor)

    mkdir -p "$iso_repo/scripts/lib" "$iso_repo/scripts/targets" \
      "$iso_repo/.cursor" "$iso_repo/.claude"
    cp -p "$REPO_ROOT/scripts/targets/targets.tsv" "$iso_repo/scripts/targets/targets.tsv"
    cp -p "$REPO_ROOT/.cursor/environment.json" "$iso_repo/.cursor/environment.json"
    cp -p "$REPO_ROOT/.claude/settings.json" "$iso_repo/.claude/settings.json"
    local f
    for f in gitleaks-release.json actionlint-release.json pwsh-release.json bats-release.json pester-release.json; do
      cp -p "$REPO_ROOT/scripts/lib/$f" "$iso_repo/scripts/lib/$f"
    done

    printf '#!/bin/sh\necho "PowerShell 7.7.0"\n' > "$vm_bin/pwsh"
    printf '#!/bin/sh\necho "v8.30.1"\n' > "$vm_bin/gitleaks"
    printf '#!/bin/sh\nprintf "1.7.12-stub\\ninstalled by test\\n"\n' > "$vm_bin/actionlint"
    make_failing_curl "$vm_bin"
    chmod +x "$vm_bin/pwsh" "$vm_bin/gitleaks" "$vm_bin/actionlint"
  fi
}

teardown_file() {
  if [ -n "${CLOUD_CACHE_TMP:-}" ] && [ -d "$CLOUD_CACHE_TMP" ]; then
    chmod -R u+rwx "$CLOUD_CACHE_TMP" 2>/dev/null || true
    rm -rf "$CLOUD_CACHE_TMP"
  fi
}

setup() {
  load 'lib/test_helpers'
  setup_isolated_env
}

teardown() {
  if [ -n "${P5_RUNNER_PID:-}" ]; then
    kill -TERM "$P5_RUNNER_PID" 2>/dev/null || true
  fi
  if [ -n "${P5_CHILD_PID:-}" ]; then
    kill -TERM "$P5_CHILD_PID" 2>/dev/null || true
    P5_CHILD_PID=""
  fi
  if [ -n "${P5_EXTRA_PIDS:-}" ]; then
    local ep
    for ep in $P5_EXTRA_PIDS; do
      kill -TERM "$ep" 2>/dev/null || true
    done
    P5_EXTRA_PIDS=""
  fi
  if [ -n "${P5_READY_FILE:-}" ] && [ -f "$P5_READY_FILE" ]; then
    local p5_pid=""
    IFS= read -r p5_pid < "$P5_READY_FILE" || true
    if [ -n "$p5_pid" ]; then
      kill -TERM "$p5_pid" 2>/dev/null || true
    fi
    P5_READY_FILE=""
  fi
  if [ -n "${P5_RUNNER_PID:-}" ]; then
    wait "$P5_RUNNER_PID" 2>/dev/null || true
    P5_RUNNER_PID=""
  fi
  teardown_isolated_env
}

_assert_decision_cwd() {
  local expected="$1" cmd="$2" target_cwd="$3"
  local payload out
  payload="$(python3 -c 'import json, sys; print(json.dumps({"toolCall": {"name": "run_command", "args": {"CommandLine": sys.argv[1]}}, "cwd": sys.argv[2]}))' "$cmd" "$target_cwd")"
  out="$(printf '%s' "$payload" | "$GUARD_SH")"
  python3 -c 'import json, sys; d = json.loads(sys.argv[1]); assert d["decision"] == sys.argv[2], f"got {d}"' "$out" "$expected"
}

_create_overlay_fixtures() {
  EXTRA_A="$TEST_TMP/extra with spaces A"
  EXTRA_B="$TEST_TMP/extra-B"
  EXTRA_PARTIAL="$TEST_TMP/extra-partial-rules-only"
  mkdir -p "$EXTRA_A/rules" "$EXTRA_A/skills/private-alpha" "$EXTRA_A/skills/lamp" \
    "$EXTRA_B/rules" "$EXTRA_B/skills/private-alpha" "$EXTRA_PARTIAL/rules"
  printf -- '---\ntrigger: always_on\ndescription: extra A\n---\n# extra A\n' > "$EXTRA_A/rules/personal-preferences.md"
  printf -- '---\ntrigger: always_on\ndescription: taste A\n---\n# taste A\n' > "$EXTRA_A/rules/roots.md"
  printf -- '---\nname: private-alpha\ndescription: A\n---\n# alpha A\n' > "$EXTRA_A/skills/private-alpha/SKILL.md"
  printf -- '---\nname: lamp\ndescription: override A\n---\n# lamp A\n' > "$EXTRA_A/skills/lamp/SKILL.md"
  printf -- '---\ntrigger: always_on\ndescription: taste B\n---\n# taste B\n' > "$EXTRA_B/rules/roots.md"
  printf -- '---\nname: private-alpha\ndescription: B\n---\n# alpha B\n' > "$EXTRA_B/skills/private-alpha/SKILL.md"
  printf -- '---\ntrigger: always_on\ndescription: partial\n---\n# partial\n' > "$EXTRA_PARTIAL/rules/partial-only.md"
}

_setup_pty_bins() {
  PTY_CLEAN_BIN="$TEST_TMP/pty-clean-bin"
  PTY_STUB_BIN="$TEST_TMP/pty-stub-bin"
  make_clean_bin "$PTY_CLEAN_BIN" node
  make_failing_curl "$PTY_STUB_BIN"
  PTY_PATH="$PTY_STUB_BIN:$PTY_CLEAN_BIN"
}

_install_bats_stub() {
  local home_dir="$1"
  mkdir -p "$home_dir/.local/bin"
  printf '#!/bin/sh\necho "Bats 1.14.0"\n' > "$home_dir/.local/bin/bats"
  chmod +x "$home_dir/.local/bin/bats"
}

_patch_manifest_sha() {
  local manifest="$1" sha="$2"
  python3 - "$manifest" "$sha" <<'PY'
import json, sys
p, sha = sys.argv[1], sys.argv[2]
m = json.load(open(p, encoding="utf-8"))
for a in m["assets"].values():
    a["sha256"] = sha
with open(p, "w", encoding="utf-8", newline="\n") as f:
    json.dump(m, f, indent=2)
    f.write("\n")
PY
}

# ------------------------------------------------------------------------------
# 1. Syntax checks, --help contract, CLI validation, and PR drift sensor
# ------------------------------------------------------------------------------
@test "C-01: bash -n syntax check passes for all 19 Bash/sh scripts" {
  local scripts=(
    "$SETUP_SH"
    "$INSTALL_SH"
    "$COMMON_SH"
    "$CHECK_DRIFT_SH"
    "$TARGET_AGY_SH"
    "$TARGET_CURSOR_SH"
    "$TARGET_CLAUDE_SH"
    "$CLOUD_INSTALL_SH"
    "$GUARD_SH"
    "$STOP_BACKLOG_SH"
    "$PRE_COMMIT"
    "$CHAIN_LOCAL"
    "$CURSOR_GUARD_SH"
    "$CURSOR_STOP_SH"
    "$CURSOR_PRE_COMMIT"
    "$CLAUDE_GUARD_SH"
    "$CLAUDE_STOP_SH"
    "$REPO_ROOT/tests/run_bash.sh"
    "$REPO_ROOT/tests/lib/test_helpers.bash"
  )
  [ "${#scripts[@]}" -eq 19 ]
  local s
  for s in "${scripts[@]}"; do
    bash -n "$s"
  done
}

@test "C-02: install.sh --help and setup.sh --help advertise expected flags without obsolete flags" {
  local help_out setup_help_out
  help_out="$("$INSTALL_SH" --help)"
  grep -q "AGENT_TRUNK_HOME" <<<"$help_out"
  grep -q "AGENT_TRUNK_EXTRA_DIR" <<<"$help_out"
  grep -q "AGENT_TRUNK_AUDIT_MODEL" <<<"$help_out"
  grep -q "AGENT_TRUNK_BACKLOG_THRESHOLD" <<<"$help_out"
  grep -q "AGENT_TRUNK_BACKLOG_AUTO_TRIGGER" <<<"$help_out"
  grep -q -- "--target" <<<"$help_out"
  grep -q -- "--audit-model" <<<"$help_out"
  grep -q -- "--lang" <<<"$help_out"
  grep -q -- "--backlog-threshold" <<<"$help_out"
  grep -q -- "--backlog-auto-trigger" <<<"$help_out"
  grep -q -- "--also-link-skills" <<<"$help_out"
  grep -q -- "--detail" <<<"$help_out"
  grep -q "till-repo" <<<"$help_out"
  assert_not_grep_text "--preset" "$help_out"
  assert_not_grep_text "--budget-profile" "$help_out"
  assert_not_grep_text "AGENT_TRUNK_PRESET" "$help_out"
  assert_not_grep_text "AGENT_TRUNK_BUDGET_PROFILE" "$help_out"
  assert_not_grep_text "--with-rtk" "$help_out"
  assert_not_grep_text "--install-tools" "$help_out"
  assert_not_grep_text "--install-skills" "$help_out"

  setup_help_out="$("$SETUP_SH" --help)"
  grep -q "AGENT_TRUNK_EXTRA_DIR" <<<"$setup_help_out"
}

@test "C-03: install.sh rejects invalid or missing --target, --lang, and --audit-model values plus removed v0.2 flags" {
  local bad_val
  for bad_val in "invalid" "" "antigravity," "1" "antigravity,bogus"; do
    run "$INSTALL_SH" --no-prompt --target "$bad_val"
    [ "$status" -ne 0 ]
  done
  run "$INSTALL_SH" --no-prompt --target=antigravity,
  [ "$status" -ne 0 ]
  run "$INSTALL_SH" --no-prompt --target
  [ "$status" -ne 0 ]
  grep -q 'antigravity / cursor / claude' <<<"$output"
  grep -q '/ all' <<<"$output"
  if grep -q 'command not found' <<<"$output"; then
    false
  fi
  run "$INSTALL_SH" --no-prompt --target=
  [ "$status" -ne 0 ]
  grep -q 'antigravity / cursor / claude' <<<"$output"
  grep -q '/ all' <<<"$output"
  if grep -q 'command not found' <<<"$output"; then
    false
  fi

  for bad_val in "../escape" "foo..bar" 'foo\bar' ".hidden" "has space" "bad;cmd" "" "   "; do
    run "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --audit-model "$bad_val"
    [ "$status" -ne 0 ]
  done
  run "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --audit-model=
  [ "$status" -ne 0 ]
  run "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --audit-model
  [ "$status" -ne 0 ]

  for bad_val in "fr" "" "../ja"; do
    run "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --lang "$bad_val"
    [ "$status" -ne 0 ]
  done
  run "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --lang=
  [ "$status" -ne 0 ]
  run "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --lang
  [ "$status" -ne 0 ]

  # Removed v0.2 flags must be rejected as unknown options
  run "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --preset google
  [ "$status" -ne 0 ]
  run "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --budget-profile full
  [ "$status" -ne 0 ]
}

@test "C-04: install.sh normalizes --target delimiter/case/order to canonical antigravity cursor" {
  local norm_target_out
  norm_target_out="$(AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --no-prompt --skip-shell-guard --skip-git-hook --target " CURSOR ; ANTIGRAVITY " 2>&1)"
  grep -q 'targets: antigravity cursor' <<<"$norm_target_out"
  [ -L "$TEST_HOME/.gemini/config/rules/principles.md" ]
  [ -L "$TEST_HOME/.cursor/skills/lamp" ]
}

@test "C-05: scripts/check-drift.sh passes all PR drift invariants and fails cleanly without crashing on missing catalog/modelBand" {
  bash "$CHECK_DRIFT_SH"

  local neg_repo="$TEST_TMP/drift-neg"
  mkdir -p "$neg_repo"
  local item
  for item in "$REPO_ROOT"/* "$REPO_ROOT"/.[!.]*; do
    if [ ! -e "$item" ]; then
      continue
    fi
    if [ "$(basename "$item")" = ".git" ]; then
      continue
    fi
    cp -R "$item" "$neg_repo/"
  done
  mkdir -p "$neg_repo/templates/generic/presets"
  python3 - "$neg_repo/templates/generic/rules/model-routing.md" "$neg_repo/README.md" "$neg_repo/README.ja.md" "$neg_repo/AUDIT.md" "$neg_repo/AGENTS.md" "$neg_repo/templates/generic/skills/lamp/SKILL.md" "$neg_repo/templates/generic/AGENTS.md" "$neg_repo/templates/generic/AUDIT.md" "$neg_repo/README.zh-CN.md" "$neg_repo/templates/generic/skills/evolve-trunk/SKILL.md" "$neg_repo/templates/generic/rules/roots.md" "$neg_repo/templates/generic/rules/principles.md" "$neg_repo/templates/generic/hooks/guard-shell.sh" "$neg_repo/scripts/check-drift.sh" "$neg_repo/templates/generic/skills/grow-roots/SKILL.md" "$neg_repo/templates/generic/skills/till-repo/SKILL.md" "$neg_repo/templates/generic/skills/lamp/references/consistency-audit.md" <<'PY'
import sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    routing_txt = f.read()
routing_txt = routing_txt.replace("<= 30` changed lines", "<= 10` changed lines", 1)
routing_txt = routing_txt.replace("security/auth/secrets", "redacted-surface", 1)
routing_txt = routing_txt.replace("**0 subagents** (0-failure unmodified Execution Proof is the gate)", "Internal `auditor` 1 pass", 1)
routing_txt = routing_txt.replace("Minimal-Fix Brake", "Unbounded Fix Mode", 1)
routing_txt = routing_txt.replace("standalone `medium` pin", "standalone tier pin", 1)
with open(sys.argv[1], "w", encoding="utf-8") as f:
    f.write(routing_txt + "\n### Model Strength Bands\n" + ("x" * 9000) + "\n")
with open(sys.argv[2], "a", encoding="utf-8") as f:
    f.write("\nDuplicated threshold: `<= 5` changed lines\nLegacy ref: clone-taste.md\nStale stop: budgetCap\nStale flag: --preset google\nStale file: model-map.md\n```mermaid\ngraph TD\n```\n")
with open(sys.argv[3], "a", encoding="utf-8") as f:
    f.write("\n変更が300行以下\n")
with open(sys.argv[4], "a", encoding="utf-8") as f:
    f.write("\n重複閾値: `<= 300` 変更行以下\n")
with open(sys.argv[8], "r", encoding="utf-8") as f:
    tmpl_audit = f.read()
tmpl_audit = tmpl_audit.replace("Treat path-conditioned skips declared in `AGENTS.md`", "Treat skips", 1)
tmpl_audit = tmpl_audit.replace("RFC 3986 schemes and full authority-bounded userinfo", "https URLs", 1)
tmpl_audit = tmpl_audit.replace("coexists with a legacy fallback table", "coexists with another table", 1)
with open(sys.argv[8], "w", encoding="utf-8") as f:
    f.write(tmpl_audit)
with open(sys.argv[5], "r", encoding="utf-8") as f:
    agents_txt = f.read()
agents_txt = agents_txt.replace("`README.ja.md`, `README.zh-CN.md`, `README.zh-TW.md`, `docs/**`; mirrors", "`README.zh-CN.md`, `README.zh-TW.md`, `docs/**`; mirrors", 1)
agents_txt = agents_txt.replace(", `scripts/check-drift.sh`; mirrors", "; mirrors", 1)
agents_txt = agents_txt.replace("- Audit-Exempt Paths: `README.md`", "- Audit-Exempt Paths: `scripts/**`, `README.md`", 1)
with open(sys.argv[5], "w", encoding="utf-8") as f:
    f.write(agents_txt)
with open(sys.argv[6], "a", encoding="utf-8") as f:
    f.write("\n- Tier 0 -> internal `auditor` 1 pass.\n")
with open(sys.argv[7], "r", encoding="utf-8") as f:
    tmpl_agents = f.read()
with open(sys.argv[7], "w", encoding="utf-8") as f:
    f.write(tmpl_agents.replace("## Audit Scope\n", "", 1) + "\n- Broken ref: tasks.schema.json\n")
with open(sys.argv[9], "r", encoding="utf-8") as f:
    zh_cn_txt = f.read()
with open(sys.argv[9], "w", encoding="utf-8") as f:
    f.write(zh_cn_txt.replace("(./README.zh-TW.md)", "(./broken.md)", 1))
with open(sys.argv[10], "r", encoding="utf-8") as f:
    evo_txt = f.read()
evo_txt = evo_txt.replace("Approval-Time Apply Flow", "Legacy Apply Notes")
evo_txt = evo_txt.replace("| 1 | project |", "| 1 | public |", 1)
evo_txt = evo_txt.replace("| 3 | public |", "| 3 | project |", 1)
evo_txt = evo_txt.replace("zero grandfathered exemptions", "manual exemptions", 1)
evo_txt += (
    "\n[public] templates/generic/rules/roots.md if no overlay\n"
    "templates/generic/skills/xxx/\n"
    "## Project-Local Proposals (Do Not Add to Trunk)\n"
)
with open(sys.argv[10], "w", encoding="utf-8") as f:
    f.write(evo_txt)
with open(sys.argv[11], "r", encoding="utf-8") as f:
    roots_txt = f.read()
roots_txt = roots_txt.replace("# Engineering Roots", "# Renamed Roots", 1)
with open(sys.argv[11], "w", encoding="utf-8") as f:
    f.write(roots_txt + "\n<!-- BEGIN agent-trunk managed rules -->\n")
with open(sys.argv[12], "r", encoding="utf-8") as f:
    principles_txt = f.read()
with open(sys.argv[12], "w", encoding="utf-8") as f:
    f.write(principles_txt.replace("Threat Model & Non-Goals", "Removed Boundary Note", 1))
with open(sys.argv[13], "r", encoding="utf-8") as f:
    guard_sh_txt = f.read()
with open(sys.argv[13], "w", encoding="utf-8") as f:
    f.write(guard_sh_txt.replace("# Non-Goals:", "# Removed:", 1))
with open(sys.argv[14], "r", encoding="utf-8") as f:
    drift_sh_txt = f.read()
with open(sys.argv[14], "w", encoding="utf-8") as f:
    f.write(drift_sh_txt.replace("# Non-Goals:", "# Removed:", 1))
with open(sys.argv[15], "r", encoding="utf-8") as f:
    gr_txt = f.read()
gr_txt = gr_txt.replace("Evidence-Backed Single Approval Gate", "Legacy Auto Write", 1)
gr_txt = gr_txt.replace("| 1 | project |", "| 1 | private |", 1)
gr_txt = gr_txt.replace("| 2 | private |", "| 2 | project |", 1)
gr_txt += "\nFallback: <baseRepo>/templates/generic/rules/roots.md\n"
with open(sys.argv[15], "w", encoding="utf-8") as f:
    f.write(gr_txt)
with open(sys.argv[16], "r", encoding="utf-8") as f:
    tr_txt = f.read()
tr_txt = tr_txt.replace("zero-exemption 2D entropy & boundary ratchet", "optional ratchet", 1)
tr_txt += "\nUse /grill-me on cursor.\n"
with open(sys.argv[16], "w", encoding="utf-8") as f:
    f.write(tr_txt)
with open(sys.argv[17], "r", encoding="utf-8") as f:
    ca_txt = f.read()
ca_txt = ca_txt.replace("standalone `medium` pin", "standalone tier pin", 1)
with open(sys.argv[17], "w", encoding="utf-8") as f:
    f.write(ca_txt)
PY
  printf -- '---\ntrigger: always_on\ndescription: extra\n---\n# Extra\n' > "$neg_repo/templates/generic/rules/extra.md"
  printf '<svg/>' > "$neg_repo/docs/assets/architecture.svg"
  printf 'not-a-png' > "$neg_repo/docs/assets/architecture.drawio.png"

  run bash "$neg_repo/scripts/check-drift.sh"
  [ "$status" -ne 0 ]
  grep -qF "Drift sensor failures:" <<<"$output"
  grep -qF "exceeds always_on character-count budget" <<<"$output"
  grep -qF "must not bloat always_on" <<<"$output"
  grep -qF "legacy '<= 10 changed lines' threshold must not remain" <<<"$output"
  grep -qF "missing security/auth/secrets surface in Tier 2 row" <<<"$output"
  grep -qF "must live solely in templates/generic/rules/model-routing.md (found in README.md)" <<<"$output"
  grep -qF "must live solely in templates/generic/rules/model-routing.md (found in README.ja.md)" <<<"$output"
  grep -qF "must live solely in templates/generic/rules/model-routing.md (found in AUDIT.md)" <<<"$output"
  grep -qF "must be migrated to roots.md / grow-roots in README.md" <<<"$output"
  grep -qF "missing 0 subagents economy gate in Tier 0 row" <<<"$output"
  grep -qF "legacy economy 'Internal \`auditor\` 1 pass' must not remain in Tier 0 row" <<<"$output"
  grep -qF "AUDIT.md Criterion 6 must treat AGENTS.md path-conditioned skips as legitimate verification" <<<"$output"
  grep -qF "AUDIT.md Criterion 3 must require RFC 3986 scheme-agnostic authority-bounded URL credential scrubbing" <<<"$output"
  grep -qF "AUDIT.md Criterion 5 must check dual-table / legacy-fallback invalidation" <<<"$output"
  grep -qF "root AGENTS.md Fast Path paths ['README.md', 'README.zh-CN.md', 'README.zh-TW.md', 'docs/**'] must mirror ci.yml doc-only skip" <<<"$output"
  grep -qF "root AGENTS.md Prompt/Drift Fast Path paths" <<<"$output"
  grep -qF "must mirror ci.yml prompt/drift scope" <<<"$output"
  grep -qF "root AGENTS.md Audit-Exempt Paths ['README.ja.md', 'README.md', 'README.zh-CN.md', 'README.zh-TW.md', 'docs/**', 'scripts/**'] must be a non-empty subset" <<<"$output"
  grep -qF "public rules mismatch:" <<<"$output"
  grep -qF "missing '# Engineering Roots' in templates/generic/rules/roots.md" <<<"$output"
  grep -qF "templates/generic/rules/roots.md must not contain reserved managed rules BEGIN/END markers" <<<"$output"
  grep -qF "templates/generic/AGENTS.md missing '## Audit Scope' section" <<<"$output"
  grep -qF "removed v0.2 Swarm artifact reference (tasks.schema.json) forbidden in templates/generic/AGENTS.md" <<<"$output"
  grep -qF "removed v0.2 templates/generic/presets directory must not exist" <<<"$output"
  grep -qF "README.md must not reintroduce removed budgetCap reference" <<<"$output"
  grep -qF "README.md must not reintroduce removed --preset / -Preset CLI option" <<<"$output"
  grep -qF "README.md must not reintroduce removed model-map.md reference" <<<"$output"
  grep -qF "must be 0 subagents in templates/generic/skills/lamp/SKILL.md" <<<"$output"
  grep -qF "README.md must not reintroduce inline Mermaid diagram replaced by .drawio.png" <<<"$output"
  grep -qF "legacy docs/assets/architecture.svg must be removed" <<<"$output"
  grep -qF "docs/assets/architecture.drawio.png must be a valid PNG with IHDR" <<<"$output"
  grep -qF "README.zh-CN.md missing language switcher link to ./README.zh-TW.md" <<<"$output"
  grep -qF "missing 'Approval-Time Apply Flow' in templates/generic/skills/evolve-trunk/SKILL.md" <<<"$output"
  grep -qF "missing 'zero grandfathered exemptions' in templates/generic/skills/evolve-trunk/SKILL.md" <<<"$output"
  grep -qF "unified numbered proposal table must list project -> private -> public rows in order in templates/generic/skills/evolve-trunk/SKILL.md" <<<"$output"
  grep -qF "legacy roots.md public fallback when --extra-dir is absent must not remain in templates/generic/skills/evolve-trunk/SKILL.md" <<<"$output"
  grep -qF "legacy arbitrary public skill promotion target must not remain in templates/generic/skills/evolve-trunk/SKILL.md" <<<"$output"
  grep -qF "legacy unnumbered Project-Local Proposals block must not split project out of the unified approval flow in templates/generic/skills/evolve-trunk/SKILL.md" <<<"$output"
  grep -qF "missing 'Threat Model & Non-Goals' in templates/generic/rules/principles.md" <<<"$output"
  grep -qF "missing R2+ minimal-fix brake in External Audit Risk Tiers of templates/generic/rules/model-routing.md" <<<"$output"
  grep -qF "missing Gate 2a standalone medium-pin absence recording in External Audit Risk Tiers of templates/generic/rules/model-routing.md" <<<"$output"
  grep -qF "missing '# Non-Goals:' in header of templates/generic/hooks/guard-shell.sh" <<<"$output"
  grep -qF "missing '# Non-Goals:' in header of scripts/check-drift.sh" <<<"$output"
  grep -qF "missing 'Evidence-Backed Single Approval Gate' in templates/generic/skills/grow-roots/SKILL.md" <<<"$output"
  grep -qF "unified numbered proposal table must list project -> private rows in order in templates/generic/skills/grow-roots/SKILL.md" <<<"$output"
  grep -qF "legacy public roots.md fallback when --extra-dir is absent must not remain in templates/generic/skills/grow-roots/SKILL.md" <<<"$output"
  grep -qF "missing 'zero-exemption 2D entropy & boundary ratchet' in templates/generic/skills/till-repo/SKILL.md" <<<"$output"
  grep -qF "concrete host/editor name (cursor) forbidden in templates/generic/skills/till-repo/SKILL.md" <<<"$output"
  grep -qF "vendor-specific command (/grill-me) forbidden in templates/generic/skills/till-repo/SKILL.md" <<<"$output"
  grep -qF "missing 'standalone \`medium\` pin' in templates/generic/skills/lamp/references/consistency-audit.md" <<<"$output"
  grep -qF "[PASS] 9. Provider templates" <<<"$output"
  assert_not_grep_text "Traceback" "$output"
  assert_not_grep_text "UnboundLocalError" "$output"
  assert_not_grep_text "KeyError" "$output"
}

# ------------------------------------------------------------------------------
# 2. Shared guard-shell.sh common core (Tier S)
# ------------------------------------------------------------------------------
@test "C-06: guard-shell.sh passes all 125+ fixture cases in parallel via ThreadPoolExecutor" {
  local guard_main="$TEST_TMP/guard-repo-main"
  local guard_wt="$TEST_TMP/guard-repo-wt"
  local guard_other_main="$TEST_TMP/guard-other-on-main"
  mkdir -p "$guard_main" "$guard_other_main"

  git -C "$guard_main" init -q -b main
  git -C "$guard_main" config user.email "test@example.com"
  git -C "$guard_main" config user.name "Test"
  echo "init" > "$guard_main/README.md"
  git -C "$guard_main" add README.md
  git -C "$guard_main" commit -q --no-verify -m "init"
  git -C "$guard_main" worktree add -q -b wt-branch "$guard_wt"

  git -C "$guard_other_main" init -q -b main
  git -C "$guard_other_main" config user.email "test@example.com"
  git -C "$guard_other_main" config user.name "Test"
  echo "x" > "$guard_other_main/a.txt"
  git -C "$guard_other_main" add a.txt
  git -C "$guard_other_main" commit -q --no-verify -m "init"

  python3 - "$FIXTURE_JSON" "$GUARD_SH" "$REPO_ROOT" "$guard_main" "$guard_wt" "$guard_other_main" <<'PY'
import concurrent.futures, json, os, subprocess, sys

fixture_path, guard_sh, ws_cwd, main_cwd, feat_cwd, other_main_cwd = sys.argv[1:7]
with open(fixture_path, "r", encoding="utf-8") as f:
    data = json.load(f)

cases = data.get("cases", [])
assert len(cases) >= 125, f"expected at least 125 fixture cases, got {len(cases)}"

bash_platforms = {"all", "posix", "bash", "unix"}
selected = [c for c in cases if set(c.get("platforms", ["all"])) & bash_platforms]

def run_case(case):
    cid = case["id"]
    cmd = case["command"]
    expected = case["expectedDecision"]
    mode = case["cwdMode"]
    if mode == "workspace":
        target_cwd = ws_cwd
    elif mode == "git_main":
        target_cwd = main_cwd
    elif mode == "git_feat":
        target_cwd = feat_cwd
    elif mode == "git_feat_with_other_main":
        target_cwd = feat_cwd
        cmd = cmd.replace("__OTHER_MAIN__", other_main_cwd)
    else:
        return f"{cid}: unknown cwdMode {mode!r}"

    payload_obj = {
        "toolCall": {"name": "run_command", "args": {"CommandLine": cmd}},
        "cwd": target_cwd,
    }
    extra = case.get("extraPayload")
    if extra is not None:
        if not isinstance(extra, dict):
            return f"{cid}: extraPayload must be a dict, got {type(extra).__name__}"
        payload_obj.update(extra)
    payload = json.dumps(payload_obj, ensure_ascii=False)
    proc = subprocess.run(
        [guard_sh, "--protocol", "decision"],
        input=payload,
        text=True,
        encoding="utf-8",
        capture_output=True,
        check=False,
    )
    if proc.returncode != 0:
        return f"{cid}: rc={proc.returncode}, stderr={proc.stderr!r}"
    try:
        out = json.loads(proc.stdout)
    except Exception as exc:
        return f"{cid}: invalid JSON stdout={proc.stdout!r} ({exc})"
    if out.get("decision") != expected:
        return f"{cid} ({cmd!r}): expected {expected!r}, got {out!r}"
    return None

workers = min(8, os.cpu_count() or 4)
with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
    results = list(ex.map(run_case, selected))

failures = [r for r in results if r is not None]
if failures:
    for msg in failures[:20]:
        print(msg, file=sys.stderr)
    print(f"Total fixture failures: {len(failures)}", file=sys.stderr)
    sys.exit(1)

assert len(selected) >= 125, f"expected at least 125 executed fixture cases, got {len(selected)}"
PY
}

@test "C-07: guard-shell.sh evaluates symlinked cwd, fails closed on malformed JSON/CLI flags, and without python3" {
  local guard_main="$TEST_TMP/guard-repo-main"
  local sym_repo="$TEST_TMP/symlink-to-repo"
  mkdir -p "$guard_main"
  git -C "$guard_main" init -q -b main
  ln -s "$guard_main" "$sym_repo"

  _assert_decision_cwd "ask"  "rm -rf ./build" "$sym_repo"
  _assert_decision_cwd "deny" "rm -rf ../outside" "$sym_repo"

  local out
  for bad_in in '{not-valid-json' '' '[]'; do
    out="$(printf '%s' "$bad_in" | "$GUARD_SH")"
    python3 -c 'import json, sys; assert json.loads(sys.argv[1])["decision"] == "deny"' "$out"
  done

  out="$(printf '{"command":"git status"}' | "$GUARD_SH" --protocol bogus)"
  python3 -c 'import json, sys; assert json.loads(sys.argv[1])["decision"] == "deny"' "$out"

  out="$(printf '{"command":"git status"}' | "$GUARD_SH" --unknown-flag)"
  python3 -c 'import json, sys; assert json.loads(sys.argv[1])["decision"] == "deny"' "$out"

  local no_py_bin="$TEST_TMP/no-py-bin"
  make_clean_bin "$no_py_bin" python3 node
  local dec_out perm_out
  dec_out="$(printf '{"command":"git status"}' | PATH="$no_py_bin" "$GUARD_SH")"
  python3 -c 'import json, sys; assert json.loads(sys.argv[1])["decision"] == "deny"' "$dec_out"
  perm_out="$(printf '{"command":"git status"}' | PATH="$no_py_bin" "$GUARD_SH" --protocol permission)"
  python3 -c 'import json, sys; assert json.loads(sys.argv[1])["permission"] == "deny"' "$perm_out"
}

# ------------------------------------------------------------------------------
# 3. Shared overlay & manifest management (Tier S)
# ------------------------------------------------------------------------------
@test "C-08: fresh overlay install isolates third-party skills and backs up unmanaged real skills dir" {
  mkdir -p "$TEST_HOME/.gemini/config/skills/local-skill"
  echo "local" > "$TEST_HOME/.gemini/config/skills/local-skill/SKILL.md"

  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  [ -d "$TEST_HOME/.gemini/config/rules" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules" ]
  [ -d "$TEST_HOME/.gemini/config/skills" ]
  [ ! -L "$TEST_HOME/.gemini/config/skills" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/principles.md")" = "$REPO_ROOT/templates/generic/rules/principles.md" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/skills/lamp")" = "$REPO_ROOT/templates/generic/skills/lamp" ]
  [ -f "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" ]
  assert_find_count -ge 1 "$TEST_HOME/.gemini/config" -maxdepth 1 -type d -name 'skills_backup_*'

  mkdir -p "$TEST_HOME/.gemini/config/skills/_third-party-test-skill"
  printf '# third party\n' > "$TEST_HOME/.gemini/config/skills/_third-party-test-skill/SKILL.md"
  [ ! -e "$REPO_ROOT/templates/generic/skills/_third-party-test-skill" ]
}

@test "C-09: legacy symlink migration, multi --extra-dir last-wins, partial prune, file collision backup, and base revert" {
  _create_overlay_fixtures
  mkdir -p "$TEST_HOME/.gemini/config"
  ln -sfn "$REPO_ROOT/templates/generic/rules" "$TEST_HOME/.gemini/config/rules"
  ln -sfn "$REPO_ROOT/templates/generic/skills" "$TEST_HOME/.gemini/config/skills"

  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook \
    --extra-dir "$EXTRA_A" --extra-dir="$EXTRA_B" >/dev/null 2>&1
  [ -d "$TEST_HOME/.gemini/config/rules" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules" ]
  [ -d "$TEST_HOME/.gemini/config/skills" ]
  [ ! -L "$TEST_HOME/.gemini/config/skills" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/personal-preferences.md")" = "$EXTRA_A/rules/personal-preferences.md" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/roots.md")" = "$EXTRA_B/rules/roots.md" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/skills/lamp")" = "$EXTRA_A/skills/lamp" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/skills/private-alpha")" = "$EXTRA_B/skills/private-alpha" ]
  assert_json_file "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" \
    'assert d["mode"] == "overlay" and "personal-preferences.md" in d["rules"] and "private-alpha" in d["skills"] and "extraDirs" not in d and "preset" not in d'
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["schemaVersion"] == 1 and d["extraDirs"] == [sys.argv[2], sys.argv[3]]' \
    "$EXTRA_A" "$EXTRA_B"

  # Partial --extra-dir prunes stale entries while preserving unmanaged user files
  printf '# user custom rule\n' > "$TEST_HOME/.gemini/config/rules/user-custom.md"
  mkdir -p "$TEST_HOME/.gemini/config/skills/user-local-skill"
  printf '# user custom skill\n' > "$TEST_HOME/.gemini/config/skills/user-local-skill/SKILL.md"
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook \
    --extra-dir "$EXTRA_PARTIAL" >/dev/null 2>&1
  [ ! -e "$TEST_HOME/.gemini/config/rules/personal-preferences.md" ]
  [ ! -L "$TEST_HOME/.gemini/config/skills/private-alpha" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/partial-only.md")" = "$EXTRA_PARTIAL/rules/partial-only.md" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/roots.md")" = "$REPO_ROOT/templates/generic/rules/roots.md" ]
  [ -f "$TEST_HOME/.gemini/config/rules/user-custom.md" ]
  [ -f "$TEST_HOME/.gemini/config/skills/user-local-skill/SKILL.md" ]

  # Regular-file collision on managed entry is backed up and symlink restored
  rm -f "$TEST_HOME/.gemini/config/rules/partial-only.md"
  printf '# user edited regular file\n' > "$TEST_HOME/.gemini/config/rules/partial-only.md"
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook \
    --extra-dir "$EXTRA_PARTIAL" >/dev/null 2>&1
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/partial-only.md")" = "$EXTRA_PARTIAL/rules/partial-only.md" ]
  assert_find_count -ge 1 "$TEST_HOME/.gemini/config" -maxdepth 2 -name 'partial-only.md' -path '*rules_unmanaged_backup_*'

  # Base-only revert preserves unmanaged files, clears extraDirs in config.json, and creates zero stray rules_backup_*
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  [ ! -e "$TEST_HOME/.gemini/config/rules/partial-only.md" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules/partial-only.md" ]
  [ -f "$TEST_HOME/.gemini/config/rules/user-custom.md" ]
  [ -f "$TEST_HOME/.gemini/config/skills/user-local-skill/SKILL.md" ]
  assert_json_file "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" 'assert d["mode"] == "overlay" and "extraDirs" not in d, d'
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["extraDirs"] == [], d'
  assert_find_count -eq 0 "$TEST_HOME/.gemini/config" -maxdepth 1 -type d -name 'rules_backup_*'
}

@test "C-10: AGENT_TRUNK_EXTRA_DIR fallback applies last-wins/reverts and invalid --extra-dir paths are rejected" {
  _create_overlay_fixtures
  AGENT_TRUNK_EXTRA_DIR="$EXTRA_A:$EXTRA_B" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/roots.md")" = "$EXTRA_B/rules/roots.md" ]

  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/roots.md")" = "$REPO_ROOT/templates/generic/rules/roots.md" ]
  [ ! -L "$TEST_HOME/.gemini/config/skills/private-alpha" ]
  assert_find_count -eq 0 "$TEST_HOME/.gemini/config" -maxdepth 1 -name 'rules_backup_*'

  touch "$TEST_TMP/not-a-dir"
  local bad_extra
  for bad_extra in \
    "$TEST_TMP/does-not-exist" \
    "$TEST_TMP/not-a-dir" \
    "$REPO_ROOT/templates/generic" \
    "$REPO_ROOT/templates/generic/rules" \
    "$REPO_ROOT/templates/cursor" \
    "$REPO_ROOT/templates/cursor/hooks"; do
    run "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --extra-dir "$bad_extra"
    [ "$status" -ne 0 ]
  done
}

@test "C-11: pure-Bash manifest and config.json fallback (without python3 or node) writes, prunes, and re-runs without backups" {
  _create_overlay_fixtures
  local no_py_bin="$TEST_TMP/no-py-bin"
  make_clean_bin "$no_py_bin" python3 node

  PATH="$no_py_bin" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --extra-dir "$EXTRA_A" --audit-model "anthropic/claude-opus-5.5" >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" \
    'assert d["mode"] == "overlay" and "personal-preferences.md" in d["rules"] and "private-alpha" in d["skills"] and "extraDirs" not in d'
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["schemaVersion"] == 1 and d["extraDirs"] == [sys.argv[2]] and d["auditModel"] == "anthropic/claude-opus-5.5" and "preset" not in d and "budgetProfile" not in d' \
    "$EXTRA_A"
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  [ ! -e "$TEST_HOME/.agent-trunk/generated/rules/model-preset.md" ]

  PATH="$no_py_bin" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  [ ! -L "$TEST_HOME/.gemini/config/rules/personal-preferences.md" ]
  assert_json_file "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" 'assert d["mode"] == "overlay" and "extraDirs" not in d, d'
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["extraDirs"] == [] and d["auditModel"] == "anthropic/claude-opus-5.5", d'
  assert_find_count -eq 0 "$TEST_HOME/.gemini/config" -maxdepth 1 -name 'rules_backup_*'
}

# ------------------------------------------------------------------------------
# 4. Shared Gitleaks global Git hook (Tier S)
# ------------------------------------------------------------------------------
@test "C-12: Gitleaks hook installs 24 forwarders, cleans unsafe shims, protects hooksPath & custom pre-commit, and supports --force-git-hook" {
  local existing_hooks="$TEST_TMP/existing-githooks"
  mkdir -p "$existing_hooks"
  git config --global core.hooksPath "$existing_hooks"

  # Existing different global core.hooksPath is protected
  "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard >/dev/null 2>&1
  [ "$(git config --global --get core.hooksPath)" = "$existing_hooks" ]

  # --force-git-hook installs pre-commit + 24 safe forwarders and excludes 3 unsafe hooks
  "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --force-git-hook >/dev/null 2>&1
  [ -x "$TEST_HOME/.git-hooks/pre-commit" ]
  [ "$(git config --global --get core.hooksPath)" = "$TEST_HOME/.git-hooks" ]

  local all_safe=(
    applypatch-msg pre-applypatch post-applypatch
    pre-merge-commit prepare-commit-msg commit-msg post-commit
    pre-rebase post-checkout post-merge
    pre-push pre-receive update post-receive post-update
    pre-auto-gc post-rewrite sendemail-validate
    p4-changelist p4-prepare-changelist p4-post-changelist p4-pre-submit
    post-index-change reference-transaction
  )
  [ "${#all_safe[@]}" -eq 24 ]
  local fwd unsafe
  for fwd in "${all_safe[@]}"; do
    [ -x "$TEST_HOME/.git-hooks/$fwd" ]
  done
  for unsafe in push-to-checkout proc-receive fsmonitor-watchman; do
    [ ! -e "$TEST_HOME/.git-hooks/$unsafe" ]
  done

  # Legacy unsafe agent-trunk shim cleaned up while custom non-trunk hook preserved
  printf '#!/bin/sh\n# Global hook forwarder installed by agent-trunk\n' > "$TEST_HOME/.git-hooks/push-to-checkout"
  printf '#!/bin/sh\n# user custom hook\n' > "$TEST_HOME/.git-hooks/proc-receive"
  chmod +x "$TEST_HOME/.git-hooks/push-to-checkout" "$TEST_HOME/.git-hooks/proc-receive"
  "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard >/dev/null 2>&1
  [ ! -e "$TEST_HOME/.git-hooks/push-to-checkout" ]
  [ -f "$TEST_HOME/.git-hooks/proc-receive" ]

  # Literal ~/.git-hooks normalization + custom pre-commit protection & --force-git-hook backup
  git config --global core.hooksPath '~/.git-hooks'
  printf '#!/bin/sh\necho custom-lint\n' > "$TEST_HOME/.git-hooks/pre-commit"
  chmod +x "$TEST_HOME/.git-hooks/pre-commit"
  "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard >/dev/null 2>&1
  grep -q "custom-lint" "$TEST_HOME/.git-hooks/pre-commit"

  "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --force-git-hook >/dev/null 2>&1
  grep -q "Global pre-commit hook installed by agent-trunk" "$TEST_HOME/.git-hooks/pre-commit"
  assert_find_count -ge 1 "$TEST_HOME/.git-hooks" -name 'pre-commit.backup_*'

  git config --global core.hooksPath '~/.git-hooks'
  local tilde_out
  tilde_out="$("$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard 2>&1)"
  assert_not_grep_text 'skipped overwrite' "$tilde_out"
}

@test "C-13: worktree local pre-commit/pre-push chaining and legacy gitleaks protect --staged fallback" {
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard >/dev/null 2>&1

  local test_repo="$TEST_TMP/repo-main"
  local test_wt="$TEST_TMP/repo-wt"
  mkdir -p "$test_repo"
  git -C "$test_repo" init -q
  git -C "$test_repo" config user.email "test@example.com"
  git -C "$test_repo" config user.name "Test"
  echo "init" > "$test_repo/README.md"
  git -C "$test_repo" add README.md
  git -C "$test_repo" commit -q --no-verify -m "init"

  cat > "$test_repo/.git/hooks/pre-commit" <<'SH'
#!/bin/sh
echo "local-pre-commit-ran" > "$(git rev-parse --show-toplevel)/.local-pre-commit-marker"
SH
  cat > "$test_repo/.git/hooks/pre-push" <<'SH'
#!/bin/sh
echo "local-pre-push-ran:$1" > "$(git rev-parse --show-toplevel)/.local-pre-push-marker"
SH
  chmod +x "$test_repo/.git/hooks/pre-commit" "$test_repo/.git/hooks/pre-push"

  git -C "$test_repo" worktree add -q -b wt-branch "$test_wt"
  local fake_bin="$TEST_TMP/fakebin"
  mkdir -p "$fake_bin"
  cat > "$fake_bin/gitleaks" <<'SH'
#!/bin/sh
if [ "$1" = "protect" ]; then
  if [ "$2" = "--help" ]; then exit 0; fi
  echo "legacy-protect-ran" > "$FAKE_GITLEAKS_LOG"
  exit 0
fi
exit 1
SH
  chmod +x "$fake_bin/gitleaks"

  echo "wt-change" > "$test_wt/wt.txt"
  git -C "$test_wt" add wt.txt
  FAKE_GITLEAKS_LOG="$TEST_TMP/gitleaks.log" PATH="$fake_bin:$PATH" \
    git -C "$test_wt" commit -q -m "wt commit"
  grep -q "legacy-protect-ran" "$TEST_TMP/gitleaks.log"
  grep -q "local-pre-commit-ran" "$test_wt/.local-pre-commit-marker"

  (
    cd "$test_wt"
    "$TEST_HOME/.git-hooks/pre-push" origin
  )
  grep -q "local-pre-push-ran:origin" "$test_wt/.local-pre-push-marker"
}

# ------------------------------------------------------------------------------
# 5. Release SSOT parser parity (3 backends x 5 manifests + 33 invalid) & SHA-256
# ------------------------------------------------------------------------------
@test "C-14: read_release_asset parity across python3, node, and awk for 5 manifests, trailing slash, and all 33 invalid manifests" {
  local no_py_bin="$TEST_TMP/no-py-bin"
  make_clean_bin "$no_py_bin" python3 node
  local node_only_bin=""
  if command -v node >/dev/null 2>&1; then
    node_only_bin="$TEST_TMP/node-only-bin"
    make_clean_bin "$node_only_bin" python3
  fi

  local rel_dir="$TEST_TMP/release-parser-all"
  mkdir -p "$rel_dir/bad"
  python3 - "$rel_dir" <<'PY'
import hashlib, json, os, sys

rel_dir = sys.argv[1]
good_sha = hashlib.sha256(b"valid-asset-payload").hexdigest()
upper_sha = good_sha.upper()

with open(os.path.join(rel_dir, "trailing-slash.json"), "w", encoding="utf-8") as f:
    f.write(json.dumps({
        "schemaVersion": 1,
        "version": "1.2.3",
        "baseUrl": "https://example.com/releases/1.2.3///",
        "assets": {"any": {"file": "tool-1.2.3.tar.gz", "sha256": good_sha, "binary": "tool"}},
    }) + "\n")

def mk(sv='"schemaVersion": 1, ', ver='"v1.0.0"', url='"https://example.com/dl"',
       fname='"a.tar.gz"', sha=f'"{good_sha}"', binary='"a"'):
    return (
        '{' + sv + f'"version": {ver}, "baseUrl": {url}, '
        f'"assets": {{"linux-x64": {{"file": {fname}, "sha256": {sha}, "binary": {binary}}}}}'
        '}'
    )

bad_cases = {
    "sv-float": mk(sv='"schemaVersion": 1.0, '),
    "sv-exp": mk(sv='"schemaVersion": 1e0, '),
    "sv-string": mk(sv='"schemaVersion": "1", '),
    "sv-bool": mk(sv='"schemaVersion": true, '),
    "sv-two": mk(sv='"schemaVersion": 2, '),
    "sv-missing": mk(sv=''),
    "sv-nested-only": f'{{"version": "v1.0.0", "baseUrl": "https://example.com/dl", "assets": {{"linux-x64": {{"schemaVersion": 1, "file": "a.tar.gz", "sha256": "{good_sha}", "binary": "a"}}}}}}',
    "root-array": '[{"schemaVersion": 1}]',
    "dup-sv-float-then-int": mk(sv='"schemaVersion": 1.0, "schemaVersion": 1, '),
    "dup-sv-two-then-int": mk(sv='"schemaVersion": 2, "schemaVersion": 1, '),
    "ws-version": mk(ver='"v1.0.0 beta"'),
    "ws-baseurl": mk(url='"https://example.com/dl\\t1"'),
    "ws-file": mk(fname='"a b.tar.gz"'),
    "ws-sha": mk(sha=f'" {good_sha}"'),
    "ws-binary": mk(binary='"a b"'),
    "bs-version": mk(ver='"v1\\\\0"'),
    "bs-baseurl": mk(url='"https://example.com\\\\dl"'),
    "bs-file": mk(fname='"a\\\\b.tar.gz"'),
    "bs-sha": mk(sha=f'"{good_sha[:62]}\\\\a"'),
    "bs-binary": mk(binary='"a\\\\b"'),
    "slash-file": mk(fname='"sub/a.tar.gz"'),
    "dotdot-file": mk(fname='"..a.tar.gz"'),
    "slash-binary": mk(binary='"bin/a"'),
    "dotdot-binary": mk(binary='".."'),
    "http-baseurl": mk(url='"http://example.com/dl"'),
    "hostless-baseurl": mk(url='"https:///dl"'),
    "bare-https": mk(url='"https://"'),
    "uppercase-https": mk(url='"HTTPS://example.com/dl"'),
    "upper-sha": mk(sha=f'"{upper_sha}"'),
    "short-sha": mk(sha='"deadbeef"'),
    "non-str-ver": mk(ver='123'),
    "dup-assets-empty": f'{{"schemaVersion": 1, "version": "v1.0.0", "baseUrl": "https://example.com/dl", "assets": {{"linux-x64": {{"file": "a.tar.gz", "sha256": "{good_sha}", "binary": "a"}}}}, "assets": {{}}}}',
    "dup-platform-partial": f'{{"schemaVersion": 1, "version": "v1.0.0", "baseUrl": "https://example.com/dl", "assets": {{"linux-x64": {{"file": "a.tar.gz", "sha256": "{good_sha}", "binary": "a"}}, "linux-x64": {{"file": "b.tar.gz"}}}}}}',
}
assert len(bad_cases) == 33, f"expected 33 bad cases, got {len(bad_cases)}"
for name, content in bad_cases.items():
    with open(os.path.join(rel_dir, "bad", f"{name}.json"), "w", encoding="utf-8") as f:
        f.write(content + "\n")
PY

  local driver="$rel_dir/driver.sh"
  cat > "$driver" <<'SH'
set -euo pipefail
source "$1"
repo_root="$2"
rel_dir="$3"
out_file="$4"
: > "$out_file"

for spec in \
  "gitleaks-release.json:linux-x64" \
  "gitleaks-release.json:linux-arm64" \
  "actionlint-release.json:linux-x64" \
  "actionlint-release.json:linux-arm64" \
  "pwsh-release.json:linux-x64" \
  "pwsh-release.json:linux-arm64" \
  "bats-release.json:any" \
  "pester-release.json:any"; do
  mf="${spec%%:*}"
  plat="${spec#*:}"
  {
    printf '=== %s:%s ===\n' "$mf" "$plat"
    read_release_asset "$repo_root/scripts/lib/$mf" "$plat"
  } >> "$out_file"
done

{
  printf '=== trailing-slash:any ===\n'
  read_release_asset "$rel_dir/trailing-slash.json" any
} >> "$out_file"

bad_count=0
for bad_file in "$rel_dir"/bad/*.json; do
  if read_release_asset "$bad_file" linux-x64 >/dev/null 2>&1; then
    echo "FAIL: accepted invalid manifest $bad_file" >&2
    exit 1
  fi
  bad_count=$((bad_count + 1))
done
[ "$bad_count" -eq 33 ]

if read_release_asset "$repo_root/scripts/lib/bats-release.json" nonexistent-arch >/dev/null 2>&1; then
  echo "FAIL: accepted unknown platform" >&2
  exit 1
fi
SH

  BASH_ENV="" bash "$driver" "$COMMON_SH" "$REPO_ROOT" "$rel_dir" "$rel_dir/out-py.txt"
  BASH_ENV="" PATH="$no_py_bin" bash "$driver" "$COMMON_SH" "$REPO_ROOT" "$rel_dir" "$rel_dir/out-awk.txt"
  cmp -s "$rel_dir/out-py.txt" "$rel_dir/out-awk.txt"
  grep -q '^https://example\.com/releases/1\.2\.3$' "$rel_dir/out-py.txt"

  if [ -n "$node_only_bin" ]; then
    BASH_ENV="" PATH="$node_only_bin" bash "$driver" "$COMMON_SH" "$REPO_ROOT" "$rel_dir" "$rel_dir/out-node.txt"
    cmp -s "$rel_dir/out-py.txt" "$rel_dir/out-node.txt"
  fi
}

@test "C-15: get_file_sha256 and verify_file_sha256 verify digests and reject mismatches or missing files" {
  local rel_dir="$TEST_TMP/sha-unit"
  mkdir -p "$rel_dir"
  local sample="$rel_dir/sample.bin"
  printf 'valid-asset-payload' > "$sample"
  local good_sha upper_sha bad_sha
  good_sha="$(python3 -c 'import hashlib; print(hashlib.sha256(b"valid-asset-payload").hexdigest())')"
  upper_sha="$(printf '%s' "$good_sha" | LC_ALL=C tr 'a-f' 'A-F')"
  bad_sha="$(python3 -c 'import hashlib; print(hashlib.sha256(b"tampered-payload").hexdigest())')"

  BASH_ENV="" bash -s -- "$COMMON_SH" "$sample" "$good_sha" "$upper_sha" "$bad_sha" "$rel_dir/missing.bin" <<'SH'
set -euo pipefail
source "$1"
[ "$(get_file_sha256 "$2")" = "$3" ]
verify_file_sha256 "$2" "$3"
verify_file_sha256 "$2" "$4"
if verify_file_sha256 "$2" "$5" >/dev/null 2>&1; then exit 1; fi
if verify_file_sha256 "$6" "$3" >/dev/null 2>&1; then exit 1; fi
SH
}

# ------------------------------------------------------------------------------
# 6. setup.sh project initialization
# ------------------------------------------------------------------------------
@test "C-16: setup.sh applies templates/ --extra-dir override, isolates root AGENTS.md, and supports self-init" {
  _create_overlay_fixtures
  local proj_dest="$TEST_TMP/proj-dest"
  local proj_dest_2="$TEST_TMP/proj-dest-2"
  mkdir -p "$proj_dest" "$proj_dest_2" "$EXTRA_A/templates"
  printf '# Custom Private AGENTS\n' > "$EXTRA_A/templates/AGENTS.md"
  printf '# Private Repo Own AGENTS (must NOT leak)\n' > "$EXTRA_B/AGENTS.md"

  AGENT_TRUNK_EXTRA_DIR="" "$SETUP_SH" --extra-dir "$EXTRA_A" --force "$proj_dest" >/dev/null 2>&1
  grep -q "Custom Private AGENTS" "$proj_dest/AGENTS.md"
  cmp -s "$REPO_ROOT/templates/generic/AUDIT.md" "$proj_dest/AUDIT.md"

  AGENT_TRUNK_EXTRA_DIR="$EXTRA_B" "$SETUP_SH" --force "$proj_dest_2" >/dev/null 2>&1
  cmp -s "$REPO_ROOT/templates/generic/AGENTS.md" "$proj_dest_2/AGENTS.md"

  AGENT_TRUNK_EXTRA_DIR="$EXTRA_PARTIAL" "$SETUP_SH" --force "$EXTRA_PARTIAL" >/dev/null 2>&1
  cmp -s "$REPO_ROOT/templates/generic/AGENTS.md" "$EXTRA_PARTIAL/AGENTS.md"
}

# ------------------------------------------------------------------------------
# 7. Response language, legacy v0.2 cleanup, and 2-step PTY wizard (core SSOT)
# ------------------------------------------------------------------------------
@test "C-18: default host-auto layout, --lang ja/en/auto lifecycle, and automatic removal of legacy model-map.md / model-preset.md" {
  local out
  # Default non-TTY: host-auto (zero concrete model lock-in; no model-map.md; no model-preset.md)
  out="$(AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_AUDIT_MODEL="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook 2>&1)"
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  [ ! -e "$TEST_HOME/.agent-trunk/generated/rules/model-preset.md" ]
  [ ! -e "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ ! -e "$TEST_HOME/.gemini/config/.generated" ]
  [ ! -e "$TEST_HOME/.gemini/config/rules/response-language.md" ]
  assert_ascii_dashboard "$out" "host-auto (cross-vendor preferred)" "model-agnostic (principles, model-routing, roots)"

  # --lang ja -> en -> auto lifecycle
  out="$(AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_AUDIT_MODEL="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --lang ja 2>&1)"
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/response-language.md")" = "$TEST_HOME/.agent-trunk/generated/rules/response-language.md" ]
  grep -q "Always respond in Japanese" "$TEST_HOME/.gemini/config/rules/response-language.md"
  assert_ascii_dashboard "$out" "ja (response-language.md)"

  out="$(AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_AUDIT_MODEL="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --lang en 2>&1)"
  grep -q "Always respond in English" "$TEST_HOME/.gemini/config/rules/response-language.md"
  assert_ascii_dashboard "$out" "en (response-language.md)"

  out="$(AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_AUDIT_MODEL="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --lang auto 2>&1)"
  [ ! -e "$TEST_HOME/.gemini/config/rules/response-language.md" ]
  [ ! -e "$TEST_HOME/.agent-trunk/generated/rules/response-language.md" ]
  assert_json_file "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" 'assert "response-language.md" not in d["rules"] and "lang" not in d, d'
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["lang"] == "auto" and d["auditModel"] == "", d'
}

@test "C-19: v0.2 -> v0.3 upgrade migrates legacy config.json (dropping preset/budgetProfile), removes model-map.md, and auto-prunes legacy target model-preset.md" {
  # Seed initial install then plant v0.2 legacy artifacts
  AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --lang ja >/dev/null 2>&1

  mkdir -p "$TEST_HOME/.agent-trunk/generated/rules"
  printf '# Legacy v0.2 model map\n' > "$TEST_HOME/.agent-trunk/model-map.md"
  printf '# Legacy custom override\n' > "$TEST_HOME/.agent-trunk/generated/rules/model-preset.md"
  ln -sfn "$TEST_HOME/.agent-trunk/generated/rules/model-preset.md" "$TEST_HOME/.gemini/config/rules/model-preset.md"
  python3 - "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" "$TEST_HOME/.agent-trunk/config.json" <<'PY'
import json, sys
mp, cp = sys.argv[1], sys.argv[2]
md = json.load(open(mp, encoding="utf-8"))
if "model-preset.md" not in md.get("rules", []):
    md.setdefault("rules", []).append("model-preset.md")
with open(mp, "w", encoding="utf-8") as f:
    json.dump(md, f, indent=2)
    f.write("\n")
cd = json.load(open(cp, encoding="utf-8"))
cd["preset"] = "anthropic"
cd["presetSource"] = "built-in"
cd["budgetProfile"] = "full"
cd["lang"] = "ja"
cd.pop("auditModel", None)
with open(cp, "w", encoding="utf-8") as f:
    json.dump(cd, f, indent=2)
    f.write("\n")
PY

  local out
  out="$(AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook 2>&1)"
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  [ ! -e "$TEST_HOME/.agent-trunk/generated/rules/model-preset.md" ]
  [ ! -e "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  grep -q "Always respond in Japanese" "$TEST_HOME/.gemini/config/rules/response-language.md"
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["lang"] == "ja" and d["auditModel"] == "" and "preset" not in d and "presetSource" not in d and "budgetProfile" not in d, d'
  assert_ascii_dashboard "$out" "host-auto (cross-vendor preferred)" "ja (response-language.md)"
}

@test "C-20: interactive 2-step PTY wizard deploys all + ja while keeping target rules model-agnostic" {
  _setup_pty_bins
  local all_ids=() _cid
  while IFS= read -r _cid; do
    if [ -n "$_cid" ]; then
      all_ids+=("$_cid")
    fi
  done < <(bash -euo pipefail -c 'REPO_ROOT="$1"; source "$2"; list_target_ids' _ "$REPO_ROOT" "$COMMON_SH")
  local all_num=$((${#all_ids[@]} + 1))
  local expected_csv=""
  for _cid in "${all_ids[@]}"; do
    expected_csv="${expected_csv:+$expected_csv, }$_cid"
  done

  # Step 1: all targets, Step 2: 3 (ja)
  local steps="[[\"Select [1]:\",\"${all_num}\"],[\"Select [1]:\",\"3\"]]"
  local pty_out
  pty_out="$(run_bash_pty "$TEST_HOME" "$TEST_GITCFG" "$TEST_XDG" "$PTY_PATH" "$steps" --skip-git-hook --skip-shell-guard)"

  [ -L "$TEST_HOME/.gemini/config/skills/lamp" ]
  [ -L "$TEST_HOME/.cursor/skills/lamp" ]
  [ ! -e "$TEST_HOME/.cursor/commands" ]
  [ -f "$TEST_HOME/.claude/CLAUDE.md" ]
  [ -L "$TEST_HOME/.claude/skills/lamp" ]
  [ -f "$TEST_HOME/.codex/AGENTS.md" ]
  [ -f "$TEST_XDG/opencode/AGENTS.md" ]
  [ ! -e "$TEST_HOME/.config/opencode" ]
  [ -f "$TEST_HOME/.kiro/steering/AGENTS.md" ]
  grep -q "Home: ~/.agent-trunk" <<<"$pty_out"
  grep -q "1/2" <<<"$pty_out"
  grep -q "2/2" <<<"$pty_out"
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  grep -q 'Always respond in Japanese' "$TEST_HOME/.gemini/config/rules/response-language.md"
  [ ! -e "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["lang"] == "ja" and d["auditModel"] == "" and "preset" not in d and "budgetProfile" not in d, d'
  assert_ascii_dashboard "$pty_out" \
    "$TEST_HOME/.agent-trunk" "$expected_csv" "host-auto (cross-vendor preferred)" "ja (response-language.md)"
}

@test "C-21: interactive 2-step PTY re-run preserves saved lang and auditModel on Enter x2" {
  _setup_pty_bins

  # Seed lang=ja + custom auditModel without extra PTY round-trip
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --lang ja --audit-model "anthropic/claude-opus-5.5" >/dev/null 2>&1

  # Re-run Enter x2: Step 1 [1], Step 2 [3] (ja)
  local enter_steps='[["Select [1]:",""],["Select [3]:",""]]'
  local rerun_out
  rerun_out="$(run_bash_pty "$TEST_HOME" "$TEST_GITCFG" "$TEST_XDG" "$PTY_PATH" "$enter_steps" --skip-git-hook --skip-shell-guard)"
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  grep -q 'Always respond in Japanese' "$TEST_HOME/.gemini/config/rules/response-language.md"
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["lang"] == "ja" and d["auditModel"] == "anthropic/claude-opus-5.5", d'
  assert_ascii_dashboard "$rerun_out" "anthropic/claude-opus-5.5" "ja (response-language.md)"
}

# ------------------------------------------------------------------------------
# 8. Multi-target O(1) contracts (migrated to core SSOT)
# ------------------------------------------------------------------------------
@test "C-22: --target all deploys all targets non-interferingly with single common Git hook" {
  local expected_space
  expected_space="$(bash -euo pipefail -c 'REPO_ROOT="$1"; source "$2"; list_target_ids | paste -sd" " -' _ "$REPO_ROOT" "$COMMON_SH")"
  local all_out
  all_out="$(AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target all --no-prompt 2>&1)"
  [ -L "$TEST_HOME/.gemini/config/rules/principles.md" ]
  [ -L "$TEST_HOME/.gemini/config/skills/lamp" ]
  [ -f "$TEST_HOME/.gemini/config/hooks.json" ]
  [ -L "$TEST_HOME/.cursor/skills/lamp" ]
  [ ! -e "$TEST_HOME/.cursor/agents" ]
  [ ! -e "$TEST_HOME/.cursor/commands" ]
  [ -f "$TEST_HOME/.cursor/hooks.json" ]
  grep -q "$CURSOR_GUARD_SH" "$TEST_HOME/.cursor/hooks.json"
  grep -q "$CURSOR_STOP_SH" "$TEST_HOME/.cursor/hooks.json"
  [ -f "$TEST_HOME/.claude/CLAUDE.md" ]
  [ -L "$TEST_HOME/.claude/skills/lamp" ]
  [ -f "$TEST_HOME/.claude/settings.json" ]
  grep -q "$CLAUDE_GUARD_SH" "$TEST_HOME/.claude/settings.json"
  grep -q "$CLAUDE_STOP_SH" "$TEST_HOME/.claude/settings.json"
  [ -f "$TEST_HOME/.codex/AGENTS.md" ]
  [ -L "$TEST_HOME/.codex/skills/lamp" ]
  [ -f "$TEST_XDG/opencode/AGENTS.md" ]
  [ -L "$TEST_XDG/opencode/skills/lamp" ]
  [ ! -e "$TEST_HOME/.config/opencode" ]
  [ -f "$TEST_HOME/.copilot/copilot-instructions.md" ]
  [ -L "$TEST_HOME/.copilot/skills/lamp" ]
  [ -f "$TEST_HOME/.gemini/GEMINI.md" ]
  [ -L "$TEST_HOME/.gemini/skills/lamp" ]
  [ -f "$TEST_HOME/.qwen/QWEN.md" ]
  [ -L "$TEST_HOME/.qwen/skills/lamp" ]
  [ -f "$TEST_HOME/.kimi-code/AGENTS.md" ]
  [ -L "$TEST_HOME/.kimi-code/skills/lamp" ]
  [ -f "$TEST_HOME/.kiro/steering/AGENTS.md" ]
  [ -L "$TEST_HOME/.kiro/skills/lamp" ]
  [ -x "$TEST_HOME/.git-hooks/pre-commit" ]
  [ "$(git config --global --get core.hooksPath)" = "$TEST_HOME/.git-hooks" ]
  grep -q "targets: $expected_space" <<<"$all_out"
}

@test "C-23: manual-rules target (cursor only) preserves saved lang while updating common config.json fields (auditModel/baseGenericDir)" {
  # Seed saved lang + auditModel via antigravity first, plus legacy v0.2 Common Home model artifacts
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --audit-model "anthropic/claude-opus-5.5" --lang ja --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  printf '# Legacy v0.2 model map\n' > "$TEST_HOME/.agent-trunk/model-map.md"
  printf '# Legacy v0.2 model preset\n' > "$TEST_HOME/.agent-trunk/generated/rules/model-preset.md"

  local cur_out
  cur_out="$(AGENT_TRUNK_EXTRA_DIR="" \
    bash "$INSTALL_SH" --target cursor --audit-model "openai/gpt-5.4" --no-prompt --skip-git-hook --skip-shell-guard 2>&1)"
  grep -q 'N/A (cursor only)' <<<"$cur_out"
  grep -q 'openai/gpt-5.4' <<<"$cur_out"
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  [ ! -e "$TEST_HOME/.agent-trunk/generated/rules/model-preset.md" ]
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["lang"] == "ja" and d["auditModel"] == "openai/gpt-5.4" and d["baseGenericDir"] == sys.argv[2]' \
    "$REPO_ROOT/templates/generic"

  # Explicit --lang on cursor-only must NOT desynchronize config.json from generated/rules/response-language.md
  AGENT_TRUNK_EXTRA_DIR="" bash "$INSTALL_SH" --target cursor --lang auto --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" \
    'assert d["lang"] == "ja" and d["auditModel"] == "openai/gpt-5.4"'
  grep -q 'Always respond in Japanese' "$TEST_HOME/.agent-trunk/generated/rules/response-language.md"
}

# ------------------------------------------------------------------------------
# 9. .agents/install.sh Cloud VM bootstrap (Linux only, setup_file cached repo)
# ------------------------------------------------------------------------------
@test "C-24: .agents/install.sh multi-cloud fresh, idempotent re-run, external skills protection, and collision backup" {
  if [ "$(uname -s)" != "Linux" ]; then
    skip "Linux only"
  fi
  local iso_repo="$CLOUD_CACHE_TMP/iso-repo"
  local vm_bin="$CLOUD_CACHE_TMP/vm-bin"
  local vm_clean="$CLOUD_CACHE_TMP/vm-clean-bin"
  _install_bats_stub "$TEST_HOME"

  printf '# existing bashrc without trailing newline' > "$TEST_HOME/.bashrc"
  mkdir -p "$TEST_HOME/.agents/skills/doc-coauthoring"
  printf -- '---\nname: doc-coauthoring\ndescription: external\n---\n' > "$TEST_HOME/.agents/skills/doc-coauthoring/SKILL.md"

  local vm_out
  vm_out="$(AGENT_TRUNK_EXTRA_DIR="" PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh" 2>&1)"
  [ -d "$TEST_HOME/.gemini/config/rules" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules" ]
  [ -d "$TEST_HOME/.agents/skills" ]
  [ ! -L "$TEST_HOME/.agents/skills" ]
  [ -f "$TEST_HOME/.gemini/config/hooks.json" ]
  [ -f "$TEST_HOME/.claude/CLAUDE.md" ]
  [ -f "$TEST_HOME/.claude/settings.json" ]
  [ -f "$TEST_HOME/.cursor/hooks.json" ]
  [ ! -e "$TEST_HOME/.codex/skills/lamp" ]
  [ ! -e "$TEST_HOME/.codex/AGENTS.md" ]
  [ -f "$TEST_HOME/.agents/skills/doc-coauthoring/SKILL.md" ]
  [ ! -e "$TEST_HOME/.agents/rules" ]
  assert_find_count -eq 0 "$TEST_HOME/.agents" -maxdepth 1 -name '*_backup_*'

  local sk rl
  for sk in lamp till-repo grow-roots evolve-trunk; do
    [ -L "$TEST_HOME/.gemini/config/skills/$sk" ]
    [ -L "$TEST_HOME/.agents/skills/$sk" ]
    [ -L "$TEST_HOME/.claude/skills/$sk" ]
    [ -L "$TEST_HOME/.cursor/skills/$sk" ]
    [ ! -e "$TEST_HOME/.codex/skills/$sk" ]
  done
  for rl in principles.md model-routing.md roots.md; do
    [ -L "$TEST_HOME/.gemini/config/rules/$rl" ]
  done
  grep -q 'BEGIN agent-trunk managed rules' "$TEST_HOME/.claude/CLAUDE.md"
  [ ! -e "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  grep -q 'targets=antigravity,claude,cursor,' <<<"$vm_out"
  grep -q 'skills=4, rules=3' <<<"$vm_out"
  grep -q 'actionlint 1.7.12-stub,' <<<"$vm_out"
  assert_not_grep_text 'installed by test' "$vm_out"
  grep -q 'Bats 1.14.0,' <<<"$vm_out"
  grep -qxF 'export PATH="$HOME/.local/bin:$PATH"' "$TEST_HOME/.bashrc"

  # Idempotent re-run preserves third-party skills, avoids duplicate .bashrc, and backs up colliding real dir
  mkdir -p "$TEST_HOME/.gemini/config/skills/third-party-ext" "$TEST_HOME/.agents/skills/third-party-cloud"
  printf '# tp\n' > "$TEST_HOME/.gemini/config/skills/third-party-ext/SKILL.md"
  printf '# tp\n' > "$TEST_HOME/.agents/skills/third-party-cloud/SKILL.md"
  rm -f "$TEST_HOME/.agents/skills/lamp"
  mkdir -p "$TEST_HOME/.agents/skills/lamp"
  printf '# user local lamp edit\n' > "$TEST_HOME/.agents/skills/lamp/SKILL.md"

  local rerun_out
  rerun_out="$(AGENT_TRUNK_EXTRA_DIR="" PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh" 2>&1)"
  grep -q 'Bats 1.14.0,' <<<"$rerun_out"
  [ -f "$TEST_HOME/.agents/skills/doc-coauthoring/SKILL.md" ]
  [ -f "$TEST_HOME/.agents/skills/third-party-cloud/SKILL.md" ]
  [ -f "$TEST_HOME/.gemini/config/skills/third-party-ext/SKILL.md" ]
  [ -L "$TEST_HOME/.agents/skills/lamp" ]
  [ "$(grep -cxF 'export PATH="$HOME/.local/bin:$PATH"' "$TEST_HOME/.bashrc")" -eq 1 ]
  assert_find_count -ge 1 "$TEST_HOME/.gemini/config" -maxdepth 2 -name 'lamp' -path '*skills_unmanaged_backup_*'
}

@test "C-25: .agents/install.sh applies AGENT_TRUNK_EXTRA_DIR overlay across multi-cloud targets and prunes on revert" {
  if [ "$(uname -s)" != "Linux" ]; then
    skip "Linux only"
  fi
  local iso_repo="$CLOUD_CACHE_TMP/iso-repo"
  local vm_bin="$CLOUD_CACHE_TMP/vm-bin"
  local vm_clean="$CLOUD_CACHE_TMP/vm-clean-bin"
  _install_bats_stub "$TEST_HOME"

  local extra_a="$TEST_TMP/extra-vm-A"
  mkdir -p "$extra_a/rules" "$extra_a/skills/private-alpha"
  printf -- '---\ntrigger: always_on\ndescription: extra A\n---\n# extra A\n' > "$extra_a/rules/personal-preferences.md"
  printf -- '---\ntrigger: always_on\ndescription: taste A\n---\n# taste A\n' > "$extra_a/rules/roots.md"
  printf -- '---\nname: private-alpha\ndescription: A\n---\n# alpha A\n' > "$extra_a/skills/private-alpha/SKILL.md"

  local ov_out
  ov_out="$(AGENT_TRUNK_EXTRA_DIR="$extra_a" PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh" 2>&1)"
  [ -f "$TEST_HOME/.gemini/config/skills/private-alpha/SKILL.md" ]
  [ -f "$TEST_HOME/.agents/skills/private-alpha/SKILL.md" ]
  [ -f "$TEST_HOME/.claude/skills/private-alpha/SKILL.md" ]
  [ -f "$TEST_HOME/.cursor/skills/private-alpha/SKILL.md" ]
  [ ! -e "$TEST_HOME/.codex/skills/private-alpha" ]
  grep -q 'taste A' "$TEST_HOME/.gemini/config/rules/roots.md"
  grep -q 'taste A' "$TEST_HOME/.claude/CLAUDE.md"
  grep -q 'skills=5, rules=4' <<<"$ov_out"

  AGENT_TRUNK_EXTRA_DIR="" PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh" >/dev/null 2>&1
  [ ! -L "$TEST_HOME/.gemini/config/skills/private-alpha" ]
  [ ! -L "$TEST_HOME/.agents/skills/private-alpha" ]
  [ ! -L "$TEST_HOME/.claude/skills/private-alpha" ]
  [ ! -L "$TEST_HOME/.cursor/skills/private-alpha" ]
  [ ! -e "$TEST_HOME/.codex/skills/private-alpha" ]
  assert_not_grep_file 'taste A' "$TEST_HOME/.gemini/config/rules/roots.md"
  assert_not_grep_file 'taste A' "$TEST_HOME/.claude/CLAUDE.md"
}

@test "C-26: .agents/install.sh and install_release_tarball_binary enforce SHA-256 verification via pure-POSIX awk fallback" {
  if [ "$(uname -s)" != "Linux" ]; then
    skip "Linux only"
  fi
  local iso_copy="$TEST_TMP/iso-sha-repo"
  cp -a "$CLOUD_CACHE_TMP/iso-repo" "$iso_copy"
  local vm_bin="$CLOUD_CACHE_TMP/vm-bin"
  local vm_nopy="$CLOUD_CACHE_TMP/vm-no-py-bin"

  # 1) Direct unit check on install_release_tarball_binary (pure-POSIX awk, reject mismatch & install match)
  local gl_stage="$TEST_TMP/gl-stage"
  local gl_tar="$TEST_TMP/fake-gitleaks.tar.gz"
  local gl_bin="$TEST_TMP/gl-bin"
  local gl_dest="$TEST_TMP/gl-dest"
  mkdir -p "$gl_stage" "$gl_bin" "$gl_dest"
  printf '#!/bin/sh\necho "8.30.1-stub"\n' > "$gl_stage/gitleaks"
  chmod +x "$gl_stage/gitleaks"
  tar -czf "$gl_tar" -C "$gl_stage" gitleaks
  local gl_sha
  gl_sha="$(file_sha256 "$gl_tar")"
  make_copy_curl "$gl_bin" "$gl_tar"

  run env BASH_ENV="" PATH="$gl_bin:$vm_nopy" \
    bash -c 'source "$1"; install_release_tarball_binary "$2" linux-x64 "$3"' _ "$COMMON_SH" "$iso_copy/scripts/lib/gitleaks-release.json" "$gl_dest"
  [ "$status" -ne 0 ]
  [ ! -e "$gl_dest/gitleaks" ]

  _patch_manifest_sha "$iso_copy/scripts/lib/gitleaks-release.json" "$gl_sha"
  BASH_ENV="" PATH="$gl_bin:$vm_nopy" \
    bash -c 'source "$1"; install_release_tarball_binary "$2" linux-x64 "$3" >/dev/null' _ "$COMMON_SH" "$iso_copy/scripts/lib/gitleaks-release.json" "$gl_dest"
  [ -x "$gl_dest/gitleaks" ]

  # 2) Representative .agents/install.sh E2E with pure-POSIX awk fallback (pwsh tarball SHA-256 tamper reject -> valid install)
  _install_bats_stub "$TEST_HOME"
  local pwsh_stage="$TEST_TMP/pwsh-stage"
  local pwsh_tar="$TEST_TMP/fake-pwsh.tar.gz"
  local pwsh_bin="$TEST_TMP/pwsh-bin"
  mkdir -p "$pwsh_stage" "$pwsh_bin"
  printf '#!/bin/sh\necho "PowerShell 7.7.0-stub"\n' > "$pwsh_stage/pwsh"
  chmod +x "$pwsh_stage/pwsh"
  tar -czf "$pwsh_tar" -C "$pwsh_stage" pwsh
  local pwsh_sha
  pwsh_sha="$(file_sha256 "$pwsh_tar")"
  cp -p "$vm_bin/gitleaks" "$pwsh_bin/gitleaks"
  cp -p "$vm_bin/actionlint" "$pwsh_bin/actionlint"
  make_copy_curl "$pwsh_bin" "$pwsh_tar"

  run env AGENT_TRUNK_EXTRA_DIR="" PATH="$pwsh_bin:$vm_nopy" bash "$iso_copy/.agents/install.sh"
  [ "$status" -ne 0 ]
  [ ! -e "$TEST_HOME/.local/bin/pwsh" ]
  [ ! -e "$TEST_HOME/.local/opt/pwsh/pwsh" ]

  _patch_manifest_sha "$iso_copy/scripts/lib/pwsh-release.json" "$pwsh_sha"
  local pwsh_ok_out
  pwsh_ok_out="$(AGENT_TRUNK_EXTRA_DIR="" PATH="$pwsh_bin:$vm_nopy" bash "$iso_copy/.agents/install.sh" 2>&1)"
  [ -x "$TEST_HOME/.local/opt/pwsh/pwsh" ]
  [ -L "$TEST_HOME/.local/bin/pwsh" ]
  [ -L "$TEST_HOME/.claude/skills/lamp" ]
  [ -L "$TEST_HOME/.cursor/skills/lamp" ]
  [ ! -e "$TEST_HOME/.codex/skills/lamp" ]
  grep -q 'PowerShell 7.7.0-stub' <<<"$pwsh_ok_out"
}

@test "C-26b: .agents/install.sh AGENT_TRUNK_CLOUD_TARGETS override/fail-closed and .claude/settings.json remote gate" {
  if [ "$(uname -s)" != "Linux" ]; then
    skip "Linux only"
  fi
  local iso_repo="$CLOUD_CACHE_TMP/iso-repo"
  local vm_bin="$CLOUD_CACHE_TMP/vm-bin"
  local vm_clean="$CLOUD_CACHE_TMP/vm-clean-bin"
  _install_bats_stub "$TEST_HOME"

  # 1) Custom single-target override installs only ~/.claude and reports real skill/rule counts
  local claude_out
  claude_out="$(AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_CLOUD_TARGETS="claude" PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh" 2>&1)"
  [ -f "$TEST_HOME/.claude/CLAUDE.md" ]
  [ -L "$TEST_HOME/.claude/skills/lamp" ]
  [ -f "$TEST_HOME/.claude/settings.json" ]
  [ ! -e "$TEST_HOME/.gemini/config" ]
  [ ! -e "$TEST_HOME/.cursor" ]
  [ ! -e "$TEST_HOME/.codex" ]
  [ ! -e "$TEST_HOME/.agents/skills" ]
  grep -q 'targets=claude,' <<<"$claude_out"
  grep -q 'skills=4, rules=1' <<<"$claude_out"

  # 1b) Pre-existing ~/.agents/skills/ext/SKILL.md must not shadow target skills count (pure-POSIX path)
  local vm_nopy="$CLOUD_CACHE_TMP/vm-no-py-bin"
  local claude_ext_home="$TEST_TMP/claude-ext-home"
  mkdir -p "$claude_ext_home/.agents/skills/ext"
  printf -- '---\nname: ext\ndescription: external\n---\n' > "$claude_ext_home/.agents/skills/ext/SKILL.md"
  _install_bats_stub "$claude_ext_home"
  local claude_ext_out
  claude_ext_out="$(HOME="$claude_ext_home" AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_CLOUD_TARGETS="claude" PATH="$vm_bin:$vm_nopy" bash "$iso_repo/.agents/install.sh" 2>&1)"
  [ -f "$claude_ext_home/.claude/CLAUDE.md" ]
  [ -L "$claude_ext_home/.claude/skills/lamp" ]
  [ -f "$claude_ext_home/.agents/skills/ext/SKILL.md" ]
  [ ! -e "$claude_ext_home/.agents/skills/lamp" ]
  grep -q 'targets=claude,' <<<"$claude_ext_out"
  grep -q 'skills=4, rules=1' <<<"$claude_ext_out"

  # 1c) Non-default @xdg target (opencode) with relative XDG_CONFIG_HOME falls back to ~/.config and reports real counts (pure-POSIX path)
  local opencode_home="$TEST_TMP/opencode-home"
  mkdir -p "$opencode_home"
  _install_bats_stub "$opencode_home"
  local opencode_out
  opencode_out="$(HOME="$opencode_home" XDG_CONFIG_HOME="rel/cfg" AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_CLOUD_TARGETS="opencode" PATH="$vm_bin:$vm_nopy" bash "$iso_repo/.agents/install.sh" 2>&1)"
  [ -f "$opencode_home/.config/opencode/AGENTS.md" ]
  [ -L "$opencode_home/.config/opencode/skills/lamp" ]
  [ ! -e "$opencode_home/.agents/skills" ]
  grep -q 'targets=opencode,' <<<"$opencode_out"
  grep -q 'skills=4, rules=1' <<<"$opencode_out"

  # 1d) Codex-dedicated override deploys ~/.codex/{AGENTS.md,skills} without duplicating into ~/.agents/skills
  local codex_home="$TEST_TMP/codex-home"
  mkdir -p "$codex_home"
  _install_bats_stub "$codex_home"
  local codex_out
  codex_out="$(HOME="$codex_home" AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_CLOUD_TARGETS="codex" PATH="$vm_bin:$vm_nopy" bash "$iso_repo/.agents/install.sh" 2>&1)"
  [ -f "$codex_home/.codex/AGENTS.md" ]
  grep -q 'BEGIN agent-trunk managed rules' "$codex_home/.codex/AGENTS.md"
  [ -L "$codex_home/.codex/skills/lamp" ]
  [ ! -e "$codex_home/.agents/skills/lamp" ]
  grep -q 'targets=codex,' <<<"$codex_out"
  grep -q 'skills=4, rules=1' <<<"$codex_out"

  # 2) Unknown target, empty token, trailing delimiter, and whitespace-only AGENT_TRUNK_CLOUD_TARGETS fail closed
  run env AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_CLOUD_TARGETS="unknown_host" PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh"
  [ "$status" -ne 0 ]
  run env AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_CLOUD_TARGETS="claude,,cursor" PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh"
  [ "$status" -ne 0 ]
  run env AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_CLOUD_TARGETS="claude," PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh"
  [ "$status" -ne 0 ]
  run env AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_CLOUD_TARGETS="   " PATH="$vm_bin:$vm_clean" bash "$iso_repo/.agents/install.sh"
  [ "$status" -ne 0 ]

  # 3) .cursor/environment.json entrypoint & .claude/settings.json SessionStart remote gate
  python3 -c '
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    d = json.load(f)
assert d == {"install": "bash .agents/install.sh"}, f"unexpected .cursor/environment.json: {d}"
' "$iso_repo/.cursor/environment.json"

  local hook_cmd
  hook_cmd="$(python3 -c '
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    d = json.load(f)
cmd = d["hooks"]["SessionStart"][0]["hooks"][0]["command"]
assert isinstance(cmd, str) and cmd.strip()
print(cmd)
' "$iso_repo/.claude/settings.json")"

  local remote_home="$TEST_TMP/claude-remote-home"
  mkdir -p "$remote_home"
  _install_bats_stub "$remote_home"

  # Local session (CLAUDE_CODE_REMOTE unset or false) is a silent no-op with zero side effects
  run env -u CLAUDE_CODE_REMOTE HOME="$remote_home" CLAUDE_PROJECT_DIR="$iso_repo" AGENT_TRUNK_EXTRA_DIR="" PATH="$vm_bin:$vm_clean" bash -c "$hook_cmd"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$remote_home/.claude" ]
  [ ! -e "$remote_home/.gemini/config" ]

  run env CLAUDE_CODE_REMOTE="false" HOME="$remote_home" CLAUDE_PROJECT_DIR="$iso_repo" AGENT_TRUNK_EXTRA_DIR="" PATH="$vm_bin:$vm_clean" bash -c "$hook_cmd"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$remote_home/.claude" ]
  [ ! -e "$remote_home/.gemini/config" ]

  # Remote session (CLAUDE_CODE_REMOTE=true) invokes .agents/install.sh
  run env CLAUDE_CODE_REMOTE="true" HOME="$remote_home" CLAUDE_PROJECT_DIR="$iso_repo" AGENT_TRUNK_EXTRA_DIR="" PATH="$vm_bin:$vm_clean" bash -c "$hook_cmd"
  [ "$status" -eq 0 ]
  [ -f "$remote_home/.claude/CLAUDE.md" ]
  [ -L "$remote_home/.claude/skills/lamp" ]
  [ -f "$remote_home/.gemini/config/hooks.json" ]
  [ ! -e "$remote_home/.codex/skills/lamp" ]
  grep -q 'targets=antigravity,claude,cursor,' <<<"$output"
}

# ------------------------------------------------------------------------------
# 10. BATS release pinning, path safety, rollback, and runner isolation/parallel (Tier S)
# ------------------------------------------------------------------------------
@test "C-27: bats_matches_version enforces exact pinned version and rejects mismatched or broken binaries" {
  local vbin="$TEST_TMP/bats-ver-bin"
  mkdir -p "$vbin"
  printf '#!/bin/sh\necho "Bats 1.14.0"\n' > "$vbin/bats-exact"
  printf '#!/bin/sh\necho "Bats 1.13.0"\n' > "$vbin/bats-old"
  printf '#!/bin/sh\necho "Bats 1.14.1"\n' > "$vbin/bats-new"
  printf '#!/bin/sh\necho "Bats 1.14.0-rc1"\n' > "$vbin/bats-rc"
  printf '#!/bin/sh\necho "not bats"\n' > "$vbin/bats-junk"
  printf '#!/bin/sh\nexit 1\n' > "$vbin/bats-fail"
  chmod +x "$vbin"/bats-*

  BASH_ENV="" bash -s -- "$COMMON_SH" "$vbin" <<'SH'
set -euo pipefail
source "$1"
bats_matches_version "$2/bats-exact" "v1.14.0"
bats_matches_version "$2/bats-exact" "1.14.0"
for name in bats-old bats-new bats-rc bats-junk bats-fail bats-missing; do
  if bats_matches_version "$2/$name" "v1.14.0"; then
    echo "Unexpected match for $name" >&2
    exit 1
  fi
done
SH
}

@test "C-28: resolve_bats_binary and install_bats_from_manifest reject invalid override paths and unsafe HOME" {
  local manifest="$REPO_ROOT/scripts/lib/bats-release.json"
  local reg_file="$TEST_TMP/not-a-dir-file"
  local real_dir="$TEST_TMP/real-tools-dir"
  local sym_dir="$TEST_TMP/sym-tools-dir"
  touch "$reg_file"
  mkdir -p "$real_dir"
  ln -s "$real_dir" "$sym_dir"

  mkdir -p "$TEST_HOME/.local/bin"
  printf '#!/bin/sh\necho "Bats 1.14.0"\n' > "$TEST_HOME/.local/bin/bats"
  chmod +x "$TEST_HOME/.local/bin/bats"

  # All 15 invalid paths x 3 call shapes in a single bash invocation
  BASH_ENV="" bash -s -- "$COMMON_SH" "$manifest" "$reg_file" "$sym_dir" <<'SH'
set -euo pipefail
source "$1"
manifest="$2"
reg_file="$3"
sym_dir="$4"
for bad_path in "" "   " "relative/tools" "./tools" "/tmp/foo/../bar" "/tmp/.." "/." "/./" "/tmp/./tools" "/tmp/." "/" "///" "$reg_file" "$sym_dir" "${sym_dir}/"; do
  if (AGENT_TRUNK_TEST_TOOLS_DIR="$bad_path" resolve_bats_binary "$manifest") >/dev/null 2>&1; then
    echo "FAIL: env accepted '$bad_path'" >&2; exit 1
  fi
  if (resolve_bats_binary "$manifest" "$bad_path") >/dev/null 2>&1; then
    echo "FAIL: arg accepted '$bad_path'" >&2; exit 1
  fi
  if (install_bats_from_manifest "$manifest" "$bad_path") >/dev/null 2>&1; then
    echo "FAIL: install accepted '$bad_path'" >&2; exit 1
  fi
done
SH

  local clean_bin="$TEST_TMP/home-clean-bin"
  local fail_bin="$TEST_TMP/home-fail-bin"
  make_clean_bin "$clean_bin"
  make_failing_curl "$fail_bin"

  run env BASH_ENV="" PATH="$fail_bin:$clean_bin" CURL_CALLED_MARKER="$TEST_TMP/curl-unset-home.marker" \
    bash -c 'set -euo pipefail; unset HOME AGENT_TRUNK_TEST_TOOLS_DIR; source "$1"; resolve_bats_binary "$2"' _ "$COMMON_SH" "$manifest"
  [ "$status" -ne 0 ]
  grep -q 'Error: BATS tools directory' <<<"$output"
  assert_not_grep_text 'unbound variable' "$output"
  [ ! -e "$TEST_TMP/curl-unset-home.marker" ]

  local bad_home
  for bad_home in "" "/" "///" "/." "relative/home"; do
    run env BASH_ENV="" HOME="$bad_home" PATH="$fail_bin:$clean_bin" CURL_CALLED_MARKER="$TEST_TMP/curl-bad-home.marker" \
      bash -c 'set -euo pipefail; unset AGENT_TRUNK_TEST_TOOLS_DIR; source "$1"; resolve_bats_binary "$2"' _ "$COMMON_SH" "$manifest"
    [ "$status" -ne 0 ]
    grep -q 'Error: BATS tools directory' <<<"$output"
    assert_not_grep_text 'unbound variable' "$output"
    [ ! -e "$TEST_TMP/curl-bad-home.marker" ]
  done
}

@test "C-29: resolve_bats_binary forbids PATH fallback, enforces exact version, and install_bats_from_manifest verifies SHA-256 & rollback" {
  local clean_bin="$TEST_TMP/bats-clean-bin"
  local fail_bin="$TEST_TMP/bats-fail-bin"
  local path_bats_bin="$TEST_TMP/path-bats-bin"
  make_clean_bin "$clean_bin"
  make_failing_curl "$fail_bin"
  mkdir -p "$path_bats_bin"

  # 1. Arbitrary PATH bats must NOT be used as fallback
  printf '#!/bin/sh\necho "Bats 1.14.0"\n' > "$path_bats_bin/bats"
  chmod +x "$path_bats_bin/bats"
  local tools_a="$TEST_TMP/tools-a"
  run env BASH_ENV="" PATH="$path_bats_bin:$fail_bin:$clean_bin" CURL_CALLED_MARKER="$TEST_TMP/curl-path.marker" \
    bash -c 'source "$1"; resolve_bats_binary "$2" "$3"' _ "$COMMON_SH" "$REPO_ROOT/scripts/lib/bats-release.json" "$tools_a"
  [ "$status" -ne 0 ]
  [ -f "$TEST_TMP/curl-path.marker" ]

  # 1b. Explicit override must NOT fall back to $HOME/.local/bin/bats
  mkdir -p "$TEST_HOME/.local/bin"
  printf '#!/bin/sh\necho "Bats 1.14.0"\n' > "$TEST_HOME/.local/bin/bats"
  chmod +x "$TEST_HOME/.local/bin/bats"
  run env BASH_ENV="" AGENT_TRUNK_TEST_TOOLS_DIR="$TEST_TMP/empty-ov-env" PATH="$fail_bin:$clean_bin" CURL_CALLED_MARKER="$TEST_TMP/curl-ov-env.marker" \
    bash -c 'set -euo pipefail; source "$1"; resolve_bats_binary "$2"' _ "$COMMON_SH" "$REPO_ROOT/scripts/lib/bats-release.json"
  [ "$status" -ne 0 ]
  [ -f "$TEST_TMP/curl-ov-env.marker" ]

  # 2. Mismatched version triggers reinstall; exact match reused without curl (even unset HOME)
  local tools_b="$TEST_TMP/tools-b"
  mkdir -p "$tools_b/bin"
  printf '#!/bin/sh\necho "Bats 1.13.0"\n' > "$tools_b/bin/bats"
  chmod +x "$tools_b/bin/bats"
  run env BASH_ENV="" PATH="$fail_bin:$clean_bin" CURL_CALLED_MARKER="$TEST_TMP/curl-mismatch.marker" \
    bash -c 'source "$1"; resolve_bats_binary "$2" "$3"' _ "$COMMON_SH" "$REPO_ROOT/scripts/lib/bats-release.json" "$tools_b"
  [ "$status" -ne 0 ]
  [ -f "$TEST_TMP/curl-mismatch.marker" ]

  printf '#!/bin/sh\necho "Bats 1.14.0"\n' > "$tools_b/bin/bats"
  chmod +x "$tools_b/bin/bats"
  local resolved_bin resolved_nohome
  resolved_bin="$(BASH_ENV="" PATH="$fail_bin:$clean_bin" CURL_CALLED_MARKER="$TEST_TMP/curl-exact.marker" \
    bash -c 'source "$1"; resolve_bats_binary "$2" "$3"' _ "$COMMON_SH" "$REPO_ROOT/scripts/lib/bats-release.json" "$tools_b")"
  [ "$resolved_bin" = "$tools_b/bin/bats" ]
  [ ! -e "$TEST_TMP/curl-exact.marker" ]
  resolved_nohome="$(BASH_ENV="" AGENT_TRUNK_TEST_TOOLS_DIR="$tools_b" PATH="$fail_bin:$clean_bin" \
    bash -c 'set -euo pipefail; unset HOME; source "$1"; resolve_bats_binary "$2"' _ "$COMMON_SH" "$REPO_ROOT/scripts/lib/bats-release.json")"
  [ "$resolved_nohome" = "$tools_b/bin/bats" ]

  # 3. install_bats_from_manifest: SHA-256 mismatch, staging fail, wrong version, mid-install rollback, read-only rollback, clean install
  local bats_stage="$TEST_TMP/bats-stage/bats-core-1.14.0"
  local bats_tar="$TEST_TMP/fake-bats.tar.gz"
  local copy_bin="$TEST_TMP/bats-copy-bin"
  local tools_c="$TEST_TMP/tools-c"
  mkdir -p "$bats_stage"
  cat > "$bats_stage/install.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
prefix="$1"
mkdir -p "$prefix/bin" "$prefix/libexec/bats-core" "$prefix/lib/bats-core"
printf '#!/bin/sh\necho "Bats 1.14.0"\n' > "$prefix/bin/bats"
chmod +x "$prefix/bin/bats"
printf 'new-libexec\n' > "$prefix/libexec/bats-core/bats"
printf 'new-lib\n' > "$prefix/lib/bats-core/formatter.bash"
SH
  chmod +x "$bats_stage/install.sh"
  tar -czf "$bats_tar" -C "$TEST_TMP/bats-stage" bats-core-1.14.0
  local bats_tar_sha
  bats_tar_sha="$(file_sha256 "$bats_tar")"
  make_copy_curl "$copy_bin" "$bats_tar"

  mkdir -p "$tools_c/bin" "$tools_c/libexec/bats-core" "$tools_c/lib/bats-core"
  printf '#!/bin/sh\necho "Bats 1.11.0"\n' > "$tools_c/bin/bats"
  chmod +x "$tools_c/bin/bats"
  printf 'stale-libexec\n' > "$tools_c/libexec/bats-core/stale-old-file"
  printf 'stale-lib\n' > "$tools_c/lib/bats-core/stale-old-lib"
  local orig_bin_sha orig_libexec_sha orig_lib_sha
  orig_bin_sha="$(file_sha256 "$tools_c/bin/bats")"
  orig_libexec_sha="$(file_sha256 "$tools_c/libexec/bats-core/stale-old-file")"
  orig_lib_sha="$(file_sha256 "$tools_c/lib/bats-core/stale-old-lib")"

  # Mismatched SHA-256 fails closed without modifying existing files
  run env BASH_ENV="" PATH="$copy_bin:$clean_bin" \
    bash -c 'source "$1"; install_bats_from_manifest "$2" "$3"' _ "$COMMON_SH" "$REPO_ROOT/scripts/lib/bats-release.json" "$tools_c"
  [ "$status" -ne 0 ]
  [ "$(file_sha256 "$tools_c/bin/bats")" = "$orig_bin_sha" ]
  [ "$(file_sha256 "$tools_c/libexec/bats-core/stale-old-file")" = "$orig_libexec_sha" ]
  [ "$(file_sha256 "$tools_c/lib/bats-core/stale-old-lib")" = "$orig_lib_sha" ]

  # Staging failure, wrong version, and mid-install rollback on target prefix
  local mid_stage="$TEST_TMP/bats-mid-stage/bats-core-1.14.0"
  local mid_tar="$TEST_TMP/mid-bats.tar.gz"
  local mid_copy_bin="$TEST_TMP/bats-mid-copy-bin"
  mkdir -p "$mid_stage"
  cat > "$mid_stage/install.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
prefix="$1"
mkdir -p "$prefix/bin" "$prefix/libexec/bats-core"
if [ -n "${STAGE_FAIL_RC:-}" ]; then
  printf '#!/bin/sh\necho "Bats %s"\n' "${STAGE_VER:-1.14.0}" > "$prefix/bin/bats"
  chmod +x "$prefix/bin/bats"
  exit "$STAGE_FAIL_RC"
fi
if [ "$prefix" = "${FAIL_ON_PREFIX:-}" ]; then
  printf '#!/bin/sh\necho "Bats %s"\n' "${FAIL_PREFIX_VER:-1.14.0}" > "$prefix/bin/bats"
  chmod +x "$prefix/bin/bats"
  printf 'partial\n' > "$prefix/libexec/bats-core/partial-file"
  exit "${FAIL_PREFIX_RC:-1}"
fi
printf '#!/bin/sh\necho "Bats 1.14.0"\n' > "$prefix/bin/bats"
chmod +x "$prefix/bin/bats"
SH
  chmod +x "$mid_stage/install.sh"
  tar -czf "$mid_tar" -C "$TEST_TMP/bats-mid-stage" bats-core-1.14.0
  local mid_tar_sha
  mid_tar_sha="$(file_sha256 "$mid_tar")"
  make_copy_curl "$mid_copy_bin" "$mid_tar"
  local mid_manifest="$TEST_TMP/bats-release-mid.json"
  cat > "$mid_manifest" <<JSON
{"schemaVersion":1,"version":"v1.14.0","baseUrl":"https://example.com/bats","assets":{"any":{"file":"v1.14.0.tar.gz","sha256":"${mid_tar_sha}","binary":"bats"}}}
JSON

  # Staging exit 1 & staging wrong version
  run env BASH_ENV="" STAGE_FAIL_RC=1 PATH="$mid_copy_bin:$clean_bin" \
    bash -c 'source "$1"; install_bats_from_manifest "$2" "$3"' _ "$COMMON_SH" "$mid_manifest" "$tools_c"
  [ "$status" -ne 0 ]
  [ "$(file_sha256 "$tools_c/bin/bats")" = "$orig_bin_sha" ]

  run env BASH_ENV="" STAGE_FAIL_RC=0 STAGE_VER="1.13.0" PATH="$mid_copy_bin:$clean_bin" \
    bash -c 'source "$1"; install_bats_from_manifest "$2" "$3"' _ "$COMMON_SH" "$mid_manifest" "$tools_c"
  [ "$status" -ne 0 ]
  [ "$(file_sha256 "$tools_c/bin/bats")" = "$orig_bin_sha" ]

  # Target prefix mid-install exit 1 & post-install version mismatch -> full 3-target rollback
  run env BASH_ENV="" FAIL_ON_PREFIX="$tools_c" FAIL_PREFIX_RC=1 PATH="$mid_copy_bin:$clean_bin" \
    bash -c 'source "$1"; install_bats_from_manifest "$2" "$3"' _ "$COMMON_SH" "$mid_manifest" "$tools_c"
  [ "$status" -ne 0 ]
  [ "$(file_sha256 "$tools_c/bin/bats")" = "$orig_bin_sha" ]
  [ "$(file_sha256 "$tools_c/libexec/bats-core/stale-old-file")" = "$orig_libexec_sha" ]
  [ "$(file_sha256 "$tools_c/lib/bats-core/stale-old-lib")" = "$orig_lib_sha" ]
  [ ! -e "$tools_c/libexec/bats-core/partial-file" ]

  run env BASH_ENV="" FAIL_ON_PREFIX="$tools_c" FAIL_PREFIX_VER="1.13.0" FAIL_PREFIX_RC=0 PATH="$mid_copy_bin:$clean_bin" \
    bash -c 'source "$1"; install_bats_from_manifest "$2" "$3"' _ "$COMMON_SH" "$mid_manifest" "$tools_c"
  [ "$status" -ne 0 ]
  [ "$(file_sha256 "$tools_c/bin/bats")" = "$orig_bin_sha" ]

  # Fresh prefix mid-install failure cleans partial artifacts
  local tools_fresh_fail="$TEST_TMP/tools-fresh-fail"
  run env BASH_ENV="" FAIL_ON_PREFIX="$tools_fresh_fail" FAIL_PREFIX_RC=1 PATH="$mid_copy_bin:$clean_bin" \
    bash -c 'source "$1"; install_bats_from_manifest "$2" "$3"' _ "$COMMON_SH" "$mid_manifest" "$tools_fresh_fail"
  [ "$status" -ne 0 ]
  [ ! -e "$tools_fresh_fail/bin/bats" ]
  [ ! -e "$tools_fresh_fail/libexec/bats-core" ]

  # Read-only lib rollback under set -euo pipefail -> 0 TMPDIR leaks & full restore
  local tmp_manifest="$TEST_TMP/bats-release-custom.json"
  cat > "$tmp_manifest" <<JSON
{"schemaVersion":1,"version":"v1.14.0","baseUrl":"https://example.com/bats","assets":{"any":{"file":"v1.14.0.tar.gz","sha256":"${bats_tar_sha}","binary":"bats"}}}
JSON
  local ro_tmp="$TEST_TMP/ro-bats-tmp"
  mkdir -p "$ro_tmp" "$tools_c/libexec/bats-core/ro-sub"
  printf 'ro-sub-file\n' > "$tools_c/libexec/bats-core/ro-sub/nested"
  chmod 0444 "$tools_c/libexec/bats-core/ro-sub/nested"
  local orig_ro_nested_sha
  orig_ro_nested_sha="$(file_sha256 "$tools_c/libexec/bats-core/ro-sub/nested")"
  chmod 0555 "$tools_c/libexec/bats-core/ro-sub" "$tools_c/libexec/bats-core"
  chmod a-w "$tools_c/lib"
  run env BASH_ENV="" TMPDIR="$ro_tmp" PATH="$copy_bin:$clean_bin" \
    bash -euo pipefail -c 'source "$1"; install_bats_from_manifest "$2" "$3"' _ "$COMMON_SH" "$tmp_manifest" "$tools_c"
  chmod u+w "$tools_c/lib"
  [ "$status" -ne 0 ]
  grep -q 'Error:' <<<"$output"
  assert_find_count -eq 0 "$ro_tmp" -mindepth 1
  [ "$(file_sha256 "$tools_c/bin/bats")" = "$orig_bin_sha" ]
  [ "$(file_sha256 "$tools_c/libexec/bats-core/stale-old-file")" = "$orig_libexec_sha" ]
  [ "$(file_sha256 "$tools_c/libexec/bats-core/ro-sub/nested")" = "$orig_ro_nested_sha" ]
  [ "$(file_sha256 "$tools_c/lib/bats-core/stale-old-lib")" = "$orig_lib_sha" ]
  chmod -R u+w "$tools_c/libexec/bats-core"

  # Valid install purges stale libexec/lib and returns exact path
  local installed_bin
  installed_bin="$(BASH_ENV="" PATH="$copy_bin:$clean_bin" \
    bash -c 'source "$1"; install_bats_from_manifest "$2" "$3"' _ "$COMMON_SH" "$tmp_manifest" "$tools_c")"
  [ "$installed_bin" = "$tools_c/bin/bats" ]
  [ "$("$tools_c/bin/bats" --version)" = "Bats 1.14.0" ]
  [ ! -e "$tools_c/libexec/bats-core/stale-old-file" ]
  [ ! -e "$tools_c/lib/bats-core/stale-old-lib" ]
  [ -f "$tools_c/libexec/bats-core/bats" ]
  [ -f "$tools_c/lib/bats-core/formatter.bash" ]
}

@test "C-30: tests/run_bash.sh preserves real HOME, cleans temp dirs on SIGTERM, and handles parallel failures & SIGTERM" {
  local clean_bin="$TEST_TMP/runbash-clean-bin"
  local fail_bin="$TEST_TMP/runbash-fail-bin"
  local copy_bin="$TEST_TMP/runbash-copy-bin"
  make_clean_bin "$clean_bin"
  make_failing_curl "$fail_bin"
  ln -sfn "$(command -v sleep)" "$clean_bin/sleep"

  local bats_stage="$TEST_TMP/runbash-stage/bats-core-1.14.0"
  local bats_tar="$TEST_TMP/runbash-bats-1.14.0.tar.gz"
  mkdir -p "$bats_stage"
  cat > "$bats_stage/install.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
prefix="$1"
mkdir -p "$prefix/bin" "$prefix/libexec/bats-core" "$prefix/lib/bats-core"
cat > "$prefix/bin/bats" <<'BATS'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
  echo "Bats 1.14.0"
  exit 0
fi
if [ "${1:-}" = "--timing" ] && [ -n "${2:-}" ] && [ -f "$2" ]; then
  if [ -n "${DUMMY_BATS_SLEEP_DIR:-}" ]; then
    base="$(basename "$2" .bats)"
    printf '%s\n' "$$" > "${DUMMY_BATS_SLEEP_DIR}/${base}.tmp"
    mv "${DUMMY_BATS_SLEEP_DIR}/${base}.tmp" "${DUMMY_BATS_SLEEP_DIR}/${base}.ready"
    exec sleep 30
  fi
  if [ -n "${DUMMY_BATS_SLEEP_READY:-}" ]; then
    printf '%s\n' "$$" > "${DUMMY_BATS_SLEEP_READY}.tmp"
    mv "${DUMMY_BATS_SLEEP_READY}.tmp" "$DUMMY_BATS_SLEEP_READY"
    exec sleep 30
  fi
  echo "DUMMY_BATS_RAN:$2"
  if [ -n "${DUMMY_BATS_FAIL_FILE:-}" ] && [ "$2" = "$DUMMY_BATS_FAIL_FILE" ]; then
    exit 9
  fi
  exit "${DUMMY_BATS_RC:-0}"
fi
exit 1
BATS
chmod +x "$prefix/bin/bats"
SH
  chmod +x "$bats_stage/install.sh"
  tar -czf "$bats_tar" -C "$TEST_TMP/runbash-stage" bats-core-1.14.0
  local bats_tar_sha
  bats_tar_sha="$(file_sha256 "$bats_tar")"
  make_copy_curl "$copy_bin" "$bats_tar"

  local iso_repo="$TEST_TMP/iso-repo"
  mkdir -p "$iso_repo/tests" "$iso_repo/scripts/lib"
  cp "$REPO_ROOT/tests/run_bash.sh" "$iso_repo/tests/run_bash.sh"
  cp "$REPO_ROOT/scripts/lib/common.sh" "$iso_repo/scripts/lib/common.sh"
  cat > "$iso_repo/scripts/lib/bats-release.json" <<JSON
{"schemaVersion":1,"version":"v1.14.0","baseUrl":"https://example.com/bats","assets":{"any":{"file":"v1.14.0.tar.gz","sha256":"${bats_tar_sha}","binary":"bats"}}}
JSON

  local dummy_test="$TEST_TMP/dummy.bats"
  local dummy_test_2="$TEST_TMP/dummy2.bats"
  printf '@test "noop" { true; }\n' > "$dummy_test"
  printf '@test "noop2" { true; }\n' > "$dummy_test_2"

  # Pattern 1: Read-only mismatched HOME -> isolated temp install, exit code propagation, empty env fail-closed
  local run_home_1="$TEST_TMP/run-home-1"
  local run_tmp_1="$TEST_TMP/run-tmp-1"
  mkdir -p "$run_home_1/.local/bin" "$run_home_1/.local/libexec/bats-core" "$run_tmp_1"
  printf '#!/bin/sh\necho "Bats 1.11.0"\n' > "$run_home_1/.local/bin/bats"
  chmod +x "$run_home_1/.local/bin/bats"
  printf 'user-owned-marker\n' > "$run_home_1/.local/libexec/bats-core/user-marker"
  local bats_111_sha marker_sha
  bats_111_sha="$(file_sha256 "$run_home_1/.local/bin/bats")"
  marker_sha="$(file_sha256 "$run_home_1/.local/libexec/bats-core/user-marker")"

  chmod -R a-w "$run_home_1"
  run env BASH_ENV="" HOME="$run_home_1" TMPDIR="$run_tmp_1" PATH="$copy_bin:$clean_bin" \
    bash -c 'unset AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2"' _ "$iso_repo/tests/run_bash.sh" "$dummy_test"
  [ "$status" -eq 0 ]
  grep -q "DUMMY_BATS_RAN:$dummy_test" <<<"$output"
  [ "$(file_sha256 "$run_home_1/.local/bin/bats")" = "$bats_111_sha" ]
  [ "$(file_sha256 "$run_home_1/.local/libexec/bats-core/user-marker")" = "$marker_sha" ]
  assert_find_count -eq 0 "$run_tmp_1" -mindepth 1

  run env BASH_ENV="" HOME="$run_home_1" TMPDIR="$run_tmp_1" DUMMY_BATS_RC=7 PATH="$copy_bin:$clean_bin" \
    bash -c 'unset AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2"' _ "$iso_repo/tests/run_bash.sh" "$dummy_test"
  [ "$status" -eq 7 ]
  assert_find_count -eq 0 "$run_tmp_1" -mindepth 1

  run env BASH_ENV="" HOME="$run_home_1" AGENT_TRUNK_TEST_TOOLS_DIR="" PATH="$copy_bin:$clean_bin" \
    bash "$iso_repo/tests/run_bash.sh" "$dummy_test"
  [ "$status" -ne 0 ]
  assert_not_grep_text "DUMMY_BATS_RAN:" "$output"
  chmod -R u+w "$run_home_1"

  # Pattern 2: Writable mismatched HOME + failing curl -> exits non-zero while leaving HOME intact and cleaning temp dir
  local run_home_2="$TEST_TMP/run-home-2"
  local run_tmp_2="$TEST_TMP/run-tmp-2"
  local curl_marker_2="$TEST_TMP/curl-runbash-2.marker"
  mkdir -p "$run_home_2/.local/bin" "$run_tmp_2"
  printf '#!/bin/sh\necho "Bats 1.11.0"\n' > "$run_home_2/.local/bin/bats"
  chmod +x "$run_home_2/.local/bin/bats"
  local bats_2_sha
  bats_2_sha="$(file_sha256 "$run_home_2/.local/bin/bats")"

  run env BASH_ENV="" HOME="$run_home_2" TMPDIR="$run_tmp_2" PATH="$fail_bin:$clean_bin" CURL_CALLED_MARKER="$curl_marker_2" \
    bash -c 'unset AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2"' _ "$REPO_ROOT/tests/run_bash.sh" "$dummy_test"
  [ "$status" -ne 0 ]
  [ -f "$curl_marker_2" ]
  [ "$("$run_home_2/.local/bin/bats" --version)" = "Bats 1.11.0" ]
  [ "$(file_sha256 "$run_home_2/.local/bin/bats")" = "$bats_2_sha" ]
  assert_find_count -eq 0 "$run_tmp_2" -mindepth 1

  # Pattern 3: Exact-pinned HOME reused read-only without curl
  local run_home_3="$TEST_TMP/run-home-3"
  local curl_marker_3="$TEST_TMP/curl-runbash-3.marker"
  mkdir -p "$run_home_3/.local/bin"
  cat > "$run_home_3/.local/bin/bats" <<'BATS'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then echo "Bats 1.14.0"; exit 0; fi
if [ "${1:-}" = "--timing" ] && [ -n "${2:-}" ] && [ -f "$2" ]; then echo "EXACT_HOME_BATS_RAN:$2"; exit 0; fi
exit 1
BATS
  chmod +x "$run_home_3/.local/bin/bats"
  chmod -R a-w "$run_home_3"
  run env BASH_ENV="" HOME="$run_home_3" PATH="$fail_bin:$clean_bin" CURL_CALLED_MARKER="$curl_marker_3" \
    bash -c 'unset AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2"' _ "$REPO_ROOT/tests/run_bash.sh" "$dummy_test"
  [ "$status" -eq 0 ]
  [ ! -e "$curl_marker_3" ]
  grep -q "EXACT_HOME_BATS_RAN:$dummy_test" <<<"$output"
  chmod -R u+w "$run_home_3"

  # Pattern 4: Unset HOME succeeds via isolated temp dir with no unbound variable
  local run_tmp_4="$TEST_TMP/run-tmp-4"
  mkdir -p "$run_tmp_4"
  run env BASH_ENV="" TMPDIR="$run_tmp_4" PATH="$copy_bin:$clean_bin" \
    bash -c 'unset HOME AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2"' _ "$iso_repo/tests/run_bash.sh" "$dummy_test"
  [ "$status" -eq 0 ]
  assert_not_grep_text 'unbound variable' "$output"
  assert_find_count -eq 0 "$run_tmp_4" -mindepth 1

  # Pattern 5: SIGTERM during isolated single-suite run cleans up BATS_TMP_PREFIX and terminates child
  local run_tmp_5="$TEST_TMP/run-tmp-5"
  local ready_5="$TEST_TMP/run-term-5.ready"
  P5_READY_FILE="$ready_5"
  mkdir -p "$run_tmp_5"
  env BASH_ENV="" TMPDIR="$run_tmp_5" DUMMY_BATS_SLEEP_READY="$ready_5" PATH="$copy_bin:$clean_bin" \
    bash -c 'unset HOME AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2"' _ "$iso_repo/tests/run_bash.sh" "$dummy_test" 3>&- >/dev/null 2>&1 &
  P5_RUNNER_PID=$!
  local wait_i=0
  while [ ! -f "$ready_5" ] && [ "$wait_i" -lt 100 ]; do
    sleep 0.1
    wait_i=$((wait_i + 1))
  done
  [ -f "$ready_5" ]
  IFS= read -r P5_CHILD_PID < "$ready_5"
  [ -n "$P5_CHILD_PID" ]
  assert_find_count -ge 1 "$run_tmp_5" -mindepth 1
  kill -TERM "$P5_RUNNER_PID"
  local term_rc=0
  wait "$P5_RUNNER_PID" || term_rc=$?
  P5_RUNNER_PID=""
  [ "$term_rc" -eq 143 ]
  if kill -0 "$P5_CHILD_PID" 2>/dev/null; then
    false
  fi
  P5_CHILD_PID=""
  P5_READY_FILE=""
  assert_find_count -eq 0 "$run_tmp_5" -mindepth 1

  # Pattern 6: Multi-suite pure-Bash parallel fallback propagates non-zero exit & cleans all children/temp dirs on SIGTERM
  local run_tmp_6="$TEST_TMP/run-tmp-6"
  mkdir -p "$run_tmp_6"
  run env BASH_ENV="" TMPDIR="$run_tmp_6" AGENT_TRUNK_BATS_JOBS=2 DUMMY_BATS_FAIL_FILE="$dummy_test_2" PATH="$copy_bin:$clean_bin" \
    bash -c 'unset HOME AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2" "$3"' _ "$iso_repo/tests/run_bash.sh" "$dummy_test" "$dummy_test_2"
  [ "$status" -eq 9 ]
  grep -q "DUMMY_BATS_RAN:$dummy_test" <<<"$output"
  grep -q "DUMMY_BATS_RAN:$dummy_test_2" <<<"$output"
  assert_find_count -eq 0 "$run_tmp_6" -mindepth 1

  # Invalid AGENT_TRUNK_BATS_JOBS (0, 00, leading-zero 08, non-numeric, empty) fails closed BEFORE any download/install
  local bad_jobs bad_jobs_curl_marker="$TEST_TMP/curl-bad-jobs.marker"
  for bad_jobs in "0" "00" "08" "abc" ""; do
    rm -f "$bad_jobs_curl_marker"
    run env BASH_ENV="" TMPDIR="$run_tmp_6" AGENT_TRUNK_BATS_JOBS="$bad_jobs" PATH="$fail_bin:$clean_bin" CURL_CALLED_MARKER="$bad_jobs_curl_marker" \
      bash -c 'unset HOME AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2"' _ "$iso_repo/tests/run_bash.sh" "$dummy_test"
    [ "$status" -ne 0 ]
    grep -q 'AGENT_TRUNK_BATS_JOBS' <<<"$output"
    [ ! -e "$bad_jobs_curl_marker" ]
    assert_find_count -eq 0 "$run_tmp_6" -mindepth 1
  done

  # SIGTERM during multi-suite parallel execution kills ALL child suites and cleans both BATS_TMP_PREFIX and BATS_RUN_LOG_DIR
  local sleep_dir_6="$TEST_TMP/sleep-ready-6"
  mkdir -p "$sleep_dir_6"
  env BASH_ENV="" TMPDIR="$run_tmp_6" AGENT_TRUNK_BATS_JOBS=2 DUMMY_BATS_SLEEP_DIR="$sleep_dir_6" PATH="$copy_bin:$clean_bin" \
    bash -c 'unset HOME AGENT_TRUNK_TEST_TOOLS_DIR; exec bash "$1" "$2" "$3"' _ "$iso_repo/tests/run_bash.sh" "$dummy_test" "$dummy_test_2" 3>&- >/dev/null 2>&1 &
  P5_RUNNER_PID=$!
  wait_i=0
  while [ "$wait_i" -lt 100 ]; do
    if [ -f "$sleep_dir_6/dummy.ready" ] && [ -f "$sleep_dir_6/dummy2.ready" ]; then
      break
    fi
    sleep 0.1
    wait_i=$((wait_i + 1))
  done
  [ -f "$sleep_dir_6/dummy.ready" ]
  [ -f "$sleep_dir_6/dummy2.ready" ]
  local cpid1 cpid2
  IFS= read -r cpid1 < "$sleep_dir_6/dummy.ready"
  IFS= read -r cpid2 < "$sleep_dir_6/dummy2.ready"
  P5_EXTRA_PIDS="$cpid1 $cpid2"
  kill -TERM "$P5_RUNNER_PID"
  term_rc=0
  wait "$P5_RUNNER_PID" || term_rc=$?
  P5_RUNNER_PID=""
  [ "$term_rc" -eq 143 ]
  if kill -0 "$cpid1" 2>/dev/null || kill -0 "$cpid2" 2>/dev/null; then
    false
  fi
  P5_EXTRA_PIDS=""
  assert_find_count -eq 0 "$run_tmp_6" -mindepth 1
}

# ------------------------------------------------------------------------------
# 11. Common home (~/.agent-trunk / AGENT_TRUNK_HOME), auditModel & managed block helper
# ------------------------------------------------------------------------------
@test "C-31: AGENT_TRUNK_HOME overrides common home cleanly and fails closed on invalid or colliding paths" {
  local custom_home="$TEST_TMP/custom-trunk-home"
  local out
  out="$(AGENT_TRUNK_HOME="$custom_home" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --audit-model "anthropic/claude-opus-5.5" --lang ja --no-prompt --skip-shell-guard --skip-git-hook 2>&1)"

  [ -f "$custom_home/config.json" ]
  [ ! -e "$custom_home/model-map.md" ]
  [ ! -e "$custom_home/generated/rules/model-preset.md" ]
  [ -f "$custom_home/generated/rules/response-language.md" ]
  [ -d "$custom_home/state" ]
  [ ! -e "$TEST_HOME/.agent-trunk" ]
  [ ! -e "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ "$(readlink "$TEST_HOME/.gemini/config/rules/response-language.md")" = "$custom_home/generated/rules/response-language.md" ]
  assert_ascii_dashboard "$out" "$custom_home" "anthropic/claude-opus-5.5" "ja (response-language.md)"
  assert_json_file "$custom_home/config.json" \
    'assert d["schemaVersion"] == 1 and d["auditModel"] == "anthropic/claude-opus-5.5" and d["lang"] == "ja" and d["baseRepo"] == sys.argv[2] and d["baseGenericDir"] == sys.argv[3]' \
    "$REPO_ROOT" "$REPO_ROOT/templates/generic"

  # Fail-closed validation of invalid AGENT_TRUNK_HOME values
  local reg_file="$TEST_TMP/trunk-home-file"
  local sym_target="$TEST_TMP/trunk-home-sym-target"
  local sym_home="$TEST_TMP/trunk-home-sym"
  touch "$reg_file"
  mkdir -p "$sym_target"
  ln -s "$sym_target" "$sym_home"

  local nl_path
  nl_path="$(printf '%s/line1\nline2' "$TEST_TMP")"

  BASH_ENV="" bash -s -- "$COMMON_SH" "$REPO_ROOT" "$TEST_HOME" "$reg_file" "$sym_home" "$nl_path" <<'SH'
set -euo pipefail
source "$1"
REPO_ROOT="$2"
HOME="$3"
reg_file="$4"
sym_home="$5"
nl_path="$6"
for bad in "" "   " "relative/home" "./trunk" "/tmp/a/../b" "/tmp/./b" "/" "///" "$reg_file" "$sym_home" "${sym_home}/" "$nl_path" "$HOME" "$REPO_ROOT" "$REPO_ROOT/templates" "$HOME/.gemini/config" "$HOME/.cursor"; do
  if (AGENT_TRUNK_HOME="$bad" get_agent_trunk_home) >/dev/null 2>&1; then
    echo "FAIL: get_agent_trunk_home accepted '$bad'" >&2
    exit 1
  fi
done
SH

  # CLI smoke: empty AGENT_TRUNK_HOME and --extra-dir collision with AGENT_TRUNK_HOME fail closed
  run env AGENT_TRUNK_HOME="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook
  [ "$status" -ne 0 ]

  run env AGENT_TRUNK_HOME="$custom_home" "$INSTALL_SH" --target antigravity --extra-dir "$custom_home" --no-prompt --skip-shell-guard --skip-git-hook
  [ "$status" -ne 0 ]
}

@test "C-32: auditModel enforces CLI > env > config.json > host-auto precedence, auto reset, fail-closed CLI/env, warn on bad config.json, and works without python3/node" {
  local no_py_bin="$TEST_TMP/audit-no-py-bin"
  make_clean_bin "$no_py_bin" python3 node

  # Default = "" (host-auto, pure-POSIX PATH)
  PATH="$no_py_bin" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["auditModel"] == "", d'

  # Env sets auditModel -> persisted preserving case
  PATH="$no_py_bin" AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_AUDIT_MODEL="Anthropic/Claude-Opus-5.5" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["auditModel"] == "Anthropic/Claude-Opus-5.5", d'

  # Re-run without CLI/env preserves saved auditModel (pure-POSIX)
  PATH="$no_py_bin" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["auditModel"] == "Anthropic/Claude-Opus-5.5", d'

  # CLI overrides env (CLI=openai/gpt-5.4 beats env)
  PATH="$no_py_bin" AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_AUDIT_MODEL="Anthropic/Claude-Opus-5.5" \
    "$INSTALL_SH" --target antigravity --audit-model "openai/gpt-5.4" --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["auditModel"] == "openai/gpt-5.4", d'

  # CLI --audit-model auto resets to "" (host-auto)
  PATH="$no_py_bin" AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_AUDIT_MODEL="openai/gpt-5.4" \
    "$INSTALL_SH" --target antigravity --audit-model AUTO --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["auditModel"] == "", d'

  # Invalid AGENT_TRUNK_AUDIT_MODEL fails closed
  run env AGENT_TRUNK_AUDIT_MODEL="bad model;rm" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook
  [ "$status" -ne 0 ]

  # Corrupted auditModel in config.json warns and safely falls back to "" (host-auto)
  python3 - "$TEST_HOME/.agent-trunk/config.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p, encoding="utf-8"))
d["auditModel"] = "../bogus-saved"
with open(p, "w", encoding="utf-8") as f:
    json.dump(d, f, indent=2)
    f.write("\n")
PY
  local warn_err="$TEST_TMP/audit-warn.stderr"
  PATH="$no_py_bin" AGENT_TRUNK_EXTRA_DIR="" \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook >/dev/null 2>"$warn_err"
  grep -q "../bogus-saved" "$warn_err"
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["auditModel"] == "", d'
}

@test "C-33: sync_managed_rules_file pure-POSIX helper handles create, idempotent re-run, block update, .bak append, fail-closed broken markers, and PS7 parity" {
  local work="$TEST_TMP/managed-block"
  local no_py_bin="$TEST_TMP/managed-no-py-bin"
  mkdir -p "$work"
  make_clean_bin "$no_py_bin" python3 node

  cat > "$work/rule1.md" <<'MD'
---
trigger: always_on
description: Rule one
---

# Rule One

Alpha body line.
MD
  cat > "$work/rule2.md" <<'MD'
---
trigger: always_on
---
# Rule Two

Beta body line.
MD
  cat > "$work/rule2_v2.md" <<'MD'
---
trigger: always_on
---
# Rule Two Updated

Gamma body line.
MD

  # Run all sync_managed_rules_file cases under pure-POSIX PATH (no python3, no node)
  BASH_ENV="" PATH="$no_py_bin" bash -s -- "$COMMON_SH" "$work" <<'SH'
set -euo pipefail
source "$1"
work="$2"

# 1. Create new file with frontmatter stripped & markers wrapped
fresh="$work/fresh.md"
TIMESTAMP="20261125_000001" sync_managed_rules_file "$fresh" "$work/rule1.md" "$work/rule2.md"
[ -f "$fresh" ]
grep -qxF '<!-- BEGIN agent-trunk managed rules -->' "$fresh"
grep -qxF '<!-- END agent-trunk managed rules -->' "$fresh"
grep -qF '# Rule One' "$fresh"
grep -qF '# Rule Two' "$fresh"
if grep -qF 'trigger: always_on' "$fresh"; then
  echo "Frontmatter leaked into managed block" >&2
  exit 1
fi

# 2. Idempotent re-run produces zero diff and zero .bak
cp -p "$fresh" "$work/fresh.snap"
TIMESTAMP="20261125_000002" sync_managed_rules_file "$fresh" "$work/rule1.md" "$work/rule2.md"
cmp -s "$fresh" "$work/fresh.snap"
[ ! -e "${fresh}.20261125_000002.bak" ]

# 3. Update existing managed block while preserving surrounding user content
cat > "$work/surrounded.md" <<'MD'
# User Header

Keep top note.

<!-- BEGIN agent-trunk managed rules -->
old managed body
<!-- END agent-trunk managed rules -->

# User Footer

Keep bottom note.
MD
TIMESTAMP="20261125_000003" sync_managed_rules_file "$work/surrounded.md" "$work/rule1.md" "$work/rule2_v2.md"
grep -qF '# User Header' "$work/surrounded.md"
grep -qF 'Keep top note.' "$work/surrounded.md"
grep -qF '# Rule Two Updated' "$work/surrounded.md"
grep -qF '# User Footer' "$work/surrounded.md"
grep -qF 'Keep bottom note.' "$work/surrounded.md"
if grep -qF 'old managed body' "$work/surrounded.md"; then
  echo "Old managed body was not replaced" >&2
  exit 1
fi
[ ! -e "$work/surrounded.md.20261125_000003.bak" ]

# 4. Existing unmanaged user file (no trailing newline): creates .bak and appends block keeping 100% existing bytes
printf '# My Custom Instructions\nDo not lose this line' > "$work/existing.md"
cp "$work/existing.md" "$work/existing.orig"
TIMESTAMP="20261125_000004" sync_managed_rules_file "$work/existing.md" "$work/rule1.md"
[ -f "$work/existing.md.20261125_000004.bak" ]
cmp -s "$work/existing.md.20261125_000004.bak" "$work/existing.orig"
grep -qF '# My Custom Instructions' "$work/existing.md"
grep -qF 'Do not lose this line' "$work/existing.md"
grep -qxF '<!-- BEGIN agent-trunk managed rules -->' "$work/existing.md"
grep -qF '# Rule One' "$work/existing.md"

# Second run on now-managed file is completely idempotent (no new .bak)
cp "$work/existing.md" "$work/existing.after1"
TIMESTAMP="20261125_000005" sync_managed_rules_file "$work/existing.md" "$work/rule1.md"
cmp -s "$work/existing.md" "$work/existing.after1"
[ ! -e "$work/existing.md.20261125_000005.bak" ]

# 5. Fail-closed on broken markers (missing END, missing BEGIN, dup BEGIN, dup END, reversed, inline malformed)
for case_name in missing_end missing_begin dup_begin dup_end reversed inline_bad; do
  f="$work/bad_${case_name}.md"
  case "$case_name" in
    missing_end)
      printf 'top\n<!-- BEGIN agent-trunk managed rules -->\nbody\n' > "$f" ;;
    missing_begin)
      printf 'top\n<!-- END agent-trunk managed rules -->\nbody\n' > "$f" ;;
    dup_begin)
      printf '<!-- BEGIN agent-trunk managed rules -->\n<!-- BEGIN agent-trunk managed rules -->\n<!-- END agent-trunk managed rules -->\n' > "$f" ;;
    dup_end)
      printf '<!-- BEGIN agent-trunk managed rules -->\n<!-- END agent-trunk managed rules -->\n<!-- END agent-trunk managed rules -->\n' > "$f" ;;
    reversed)
      printf '<!-- END agent-trunk managed rules -->\n<!-- BEGIN agent-trunk managed rules -->\n' > "$f" ;;
    inline_bad)
      printf 'prefix <!-- BEGIN agent-trunk managed rules -->\n<!-- END agent-trunk managed rules -->\n' > "$f" ;;
  esac
  cp "$f" "${f}.orig"
  if TIMESTAMP="20261125_000006" sync_managed_rules_file "$f" "$work/rule1.md" 2>/dev/null; then
    echo "FAIL: sync_managed_rules_file accepted broken marker case $case_name" >&2
    exit 1
  fi
  cmp -s "$f" "${f}.orig"
  [ ! -e "${f}.20261125_000006.bak" ]
done

# 6. Fail-closed when input rule body itself contains reserved BEGIN/END marker strings
printf 'Doc: <!-- BEGIN agent-trunk managed rules -->\n' > "$work/rule_has_begin.md"
printf 'Doc: <!-- END agent-trunk managed rules -->\n' > "$work/rule_has_end.md"
for bad_rule in "$work/rule_has_begin.md" "$work/rule_has_end.md"; do
  if TIMESTAMP="20261125_000007" sync_managed_rules_file "$work/never_written.md" "$bad_rule" 2>/dev/null; then
    echo "FAIL: sync_managed_rules_file accepted rule containing marker: $bad_rule" >&2
    exit 1
  fi
  [ ! -e "$work/never_written.md" ]
  [ ! -e "$work/never_written.md.20261125_000007.bak" ]
done
SH

  # Cross-OS byte-for-byte parity with PowerShell 7 Sync-ManagedRulesFile (when pwsh is installed)
  if command -v pwsh >/dev/null 2>&1; then
    pwsh -NoProfile -Command ". '$REPO_ROOT/scripts/lib/common.ps1'; Sync-ManagedRulesFile -DestPath '$work/fresh_ps.md' -RuleFiles @('$work/rule1.md', '$work/rule2.md') -Timestamp '20261125_000001' | Out-Null"
    cmp -s "$work/fresh.md" "$work/fresh_ps.md"
    cp "$work/existing.orig" "$work/existing_ps.md"
    pwsh -NoProfile -Command ". '$REPO_ROOT/scripts/lib/common.ps1'; Sync-ManagedRulesFile -DestPath '$work/existing_ps.md' -RuleFiles @('$work/rule1.md') -Timestamp '20261125_000004' | Out-Null"
    cmp -s "$work/existing.md" "$work/existing_ps.md"
  fi
}

@test "C-34: backlogThreshold and backlogAutoTrigger enforce CLI > env > config.json > defaults (3 / notify), fail closed on bad CLI/env, warn on bad config.json, and work pure-POSIX" {
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["backlogThreshold"] == 3 and d["backlogAutoTrigger"] == "notify", d'

  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --backlog-threshold 5 --backlog-auto-trigger evolve --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["backlogThreshold"] == 5 and d["backlogAutoTrigger"] == "evolve", d'

  # Re-run without flags preserves saved values
  AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["backlogThreshold"] == 5 and d["backlogAutoTrigger"] == "evolve", d'

  # Env overrides saved config; CLI overrides env
  AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_BACKLOG_THRESHOLD=4 AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=notify \
    "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["backlogThreshold"] == 4 and d["backlogAutoTrigger"] == "notify", d'

  AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_BACKLOG_THRESHOLD=4 AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=notify \
    "$INSTALL_SH" --target antigravity --backlog-threshold 2 --backlog-auto-trigger evolve --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["backlogThreshold"] == 2 and d["backlogAutoTrigger"] == "evolve", d'

  # Invalid CLI / env fail closed
  for bad_th in 0 03 -1 abc "   "; do
    run env AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --backlog-threshold "$bad_th" --no-prompt --skip-git-hook --skip-shell-guard
    [ "$status" -ne 0 ]
  done
  run env AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_BACKLOG_THRESHOLD="0" "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook --skip-shell-guard
  [ "$status" -ne 0 ]
  run env AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --backlog-auto-trigger auto --no-prompt --skip-git-hook --skip-shell-guard
  [ "$status" -ne 0 ]
  run env AGENT_TRUNK_EXTRA_DIR="" AGENT_TRUNK_BACKLOG_AUTO_TRIGGER="bogus" "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook --skip-shell-guard
  [ "$status" -ne 0 ]

  # Corrupted saved config.json warns and falls back to defaults (3 / notify)
  python3 - "$TEST_HOME/.agent-trunk/config.json" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    d = json.load(f)
d["backlogThreshold"] = "bad-num"
d["backlogAutoTrigger"] = "bad-mode"
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(d, f, indent=2)
PY
  local warn_out
  warn_out="$(AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-git-hook --skip-shell-guard 2>&1)"
  grep -q 'backlogThreshold' <<<"$warn_out"
  grep -q 'backlogAutoTrigger' <<<"$warn_out"
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["backlogThreshold"] == 3 and d["backlogAutoTrigger"] == "notify", d'

  # Pure-POSIX path (no python3, no node) persists integer backlogThreshold & string backlogAutoTrigger
  local posix_bin="$TEST_TMP/posix-bl-bin"
  make_clean_bin "$posix_bin" python3 node
  PATH="$posix_bin" AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --backlog-threshold 6 --backlog-auto-trigger evolve --no-prompt --skip-git-hook --skip-shell-guard >/dev/null 2>&1
  assert_json_file "$TEST_HOME/.agent-trunk/config.json" 'assert d["backlogThreshold"] == 6 and d["backlogAutoTrigger"] == "evolve", d'
}

@test "C-35: stop-backlog.sh I/O boundaries (pure POSIX), guard-shell hook-specific protocol, and sync_overlay_managed_rules_file cross-OS parity" {
  local posix_bin="$TEST_TMP/posix-stop-bin"
  make_clean_bin "$posix_bin" python3 node

  local sb_home="$TEST_TMP/sb-trunk"
  local sb_file="$sb_home/evolution/backlog.md"
  mkdir -p "$sb_home/evolution"

  # 1. Absent & empty backlog (non-git --repo) -> silent exit 0 under pure POSIX
  local out
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<"{\"stop_hook_active\":false}")"
  [ -z "$out" ]
  : > "$sb_file"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<"{\"stop_hook_active\":false}")"
  [ -z "$out" ]

  # 2. 2 real entries + fenced fake headings (``` and ~~~) -> still 2 < 3 -> silent
  cat > "$sb_file" <<'MD'
# Evolution Backlog

## [2026-11-20] Real Entry 1
- Evidence 1

```markdown
## [2026-11-21] Fake Heading Inside Backticks
```

~~~
## [2026-11-22] Fake Heading Inside Tildes
~~~

## [2026-11-23] Real Entry 2
- Evidence 2
MD
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<'{}')"
  [ -z "$out" ]

  # 3. 4-space indented ``` does NOT open a fence (CommonMark); 3rd real entry triggers notify across plain / hook-stop / followup (pure POSIX)
  printf '\n    ```\n## [2026-11-24] Real Entry 3\n- Evidence 3\n' >> "$sb_file"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol plain <<<'{}')"
  grep -q '3 pending entries (threshold: 3)' <<<"$out"

  local hs_notify fu_notify fu_notify_err="$TEST_TMP/fu-notify.err" hs_evolve fu_evolve
  hs_notify="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<'{"stop_hook_active":false}')"
  python3 -c 'import json, sys; d=json.loads(sys.argv[1]); assert "3 pending entries" in d["systemMessage"] and "decision" not in d' "$hs_notify"

  fu_notify="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol followup <<<'{"loop_count":0}' 2>"$fu_notify_err")"
  python3 -c 'import json, sys; d=json.loads(sys.argv[1]); assert d == {}' "$fu_notify"
  grep -q '3 pending entries' "$fu_notify_err"

  # 4. Opt-in evolve mode emits decision=block (hook-stop) and followup_message (followup)
  hs_evolve="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=evolve sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<'{"stop_hook_active":false}')"
  python3 -c 'import json, sys; d=json.loads(sys.argv[1]); assert d["decision"] == "block" and "evolve-trunk" in d["reason"]' "$hs_evolve"

  fu_evolve="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=evolve sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol followup <<<'{"loop_count":0}')"
  python3 -c 'import json, sys; d=json.loads(sys.argv[1]); assert "evolve-trunk" in d["followup_message"]' "$fu_evolve"

  # 5. Loop guards: stop_hook_active: true, loop_count >= 1, and AGENT_TRUNK_STOP_HOOK_ACTIVE=1 -> silent exit 0
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=evolve sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<'{"stop_hook_active":true}')"
  [ -z "$out" ]
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=evolve sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol followup <<<'{"loop_count":1}')"
  [ -z "$out" ]
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=evolve AGENT_TRUNK_STOP_HOOK_ACTIVE=1 sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<'{}')"
  [ -z "$out" ]

  # 6. config.json threshold override (5 > 3 -> silent) and invalid env fallback (warns, exits 0, falls back to 3)
  printf '{\n  "schemaVersion": 1,\n  "backlogThreshold": 5,\n  "backlogAutoTrigger": "notify"\n}\n' > "$sb_home/config.json"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<'{}')"
  [ -z "$out" ]

  local bad_err="$TEST_TMP/bad-stop.err"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" AGENT_TRUNK_BACKLOG_THRESHOLD=zero AGENT_TRUNK_BACKLOG_AUTO_TRIGGER=bogus sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<'{}' 2>"$bad_err")"
  grep -q 'falling back to 3' "$bad_err"
  grep -q 'falling back to notify' "$bad_err"
  python3 -c 'import json, sys; d=json.loads(sys.argv[1]); assert "3 pending entries (threshold: 3)" in d["systemMessage"]' "$out"

  # 7. Consuming entries drops below threshold -> silent again
  printf '## [2026-11-24] Real Entry 3\n' > "$sb_file"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$sb_home" AGENT_TRUNK_BACKLOG_THRESHOLD=3 sh "$STOP_BACKLOG_SH" --repo "$sb_home" --protocol hook-stop <<<'{}')"
  [ -z "$out" ]

  # 7b. Cloud-safe Git first-parent cadence & opt-in repo backlog (.agents/evolution/backlog.md)
  local cad_repo="$TEST_TMP/cadence-repo"
  local cad_home="$TEST_TMP/cadence-home"
  mkdir -p "$cad_repo" "$cad_home/evolution"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" init -q
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" config user.email "test@example.com"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" config user.name "Test User"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" config commit.gpgsign false
  printf '# AGENTS\n' > "$cad_repo/AGENTS.md"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" add AGENTS.md
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" commit -q -m "init governance"

  # 7 non-governance commits -> below default cadence (8) and no opt-in backlog created
  local ci_idx
  for ci_idx in 1 2 3 4 5 6 7; do
    printf 'step %s\n' "$ci_idx" > "$cad_repo/app.txt"
    GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" add app.txt
    GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" commit -q -m "feat: step $ci_idx"
  done
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" sh "$STOP_BACKLOG_SH" --repo "$cad_repo" --protocol hook-stop <<<'{}')"
  [ -z "$out" ]
  [ ! -e "$cad_repo/.agents/evolution/backlog.md" ]

  # Opt-in repo backlog (.agents/evolution/backlog.md) combines with global backlog (1 global + 2 repo = 3)
  printf '## [2026-11-25] Global 1\n' > "$cad_home/evolution/backlog.md"
  mkdir -p "$cad_repo/.agents/evolution"
  printf '## [2026-11-26] Repo 1\n## [2026-11-27] Repo 2\n' > "$cad_repo/.agents/evolution/backlog.md"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" sh "$STOP_BACKLOG_SH" --repo "$cad_repo" --protocol plain <<<'{}')"
  grep -q '3 pending entries (threshold: 3)' <<<"$out"
  # Deduplication when --backlog points to repo backlog directly (still 2 < 3 -> silent)
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" sh "$STOP_BACKLOG_SH" --repo "$cad_repo" --backlog "$cad_repo/.agents/evolution/backlog.md" --protocol plain <<<'{}')"
  [ -z "$out" ]
  rm -f "$cad_home/evolution/backlog.md" "$cad_repo/.agents/evolution/backlog.md"

  # 8th non-governance commit -> triggers Git cadence even with 0 global backlog (via stdin cwd)
  printf 'step 8\n' > "$cad_repo/app.txt"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" add app.txt
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" commit -q -m "feat: step 8"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" sh "$STOP_BACKLOG_SH" --protocol hook-stop <<<"{\"cwd\":\"$cad_repo\"}")"
  python3 -c 'import json, sys; d=json.loads(sys.argv[1]); assert "8 first-parent commits" in d["systemMessage"] and "(cadence: 8)" in d["systemMessage"]' "$out"

  # Precedence: reviewCadence in config.json (10 -> silent), env 0 disables, --cadence overrides env, invalid falls back to 8
  printf '{\n  "schemaVersion": 1,\n  "reviewCadence": 10\n}\n' > "$cad_home/config.json"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" sh "$STOP_BACKLOG_SH" --repo "$cad_repo" --protocol hook-stop <<<'{}')"
  [ -z "$out" ]
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" AGENT_TRUNK_REVIEW_CADENCE=0 sh "$STOP_BACKLOG_SH" --repo "$cad_repo" --protocol hook-stop <<<'{}')"
  [ -z "$out" ]
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" AGENT_TRUNK_REVIEW_CADENCE=0 sh "$STOP_BACKLOG_SH" --repo "$cad_repo" --cadence 5 --protocol plain <<<'{}')"
  grep -q '8 first-parent commits since last governance/Polar Star update (cadence: 5)' <<<"$out"
  local bad_cad_err="$TEST_TMP/bad-cad.err"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" AGENT_TRUNK_REVIEW_CADENCE=bogus sh "$STOP_BACKLOG_SH" --repo "$cad_repo" --protocol plain <<<'{}' 2>"$bad_cad_err")"
  grep -q 'falling back to 8' "$bad_cad_err"
  grep -q '8 first-parent commits' <<<"$out"

  # Regression: --no-ff merge commit updating .agents/rules/polar-star.md resets first-parent count to 0 (even at cadence=1)
  local cad_default_branch
  cad_default_branch="$(GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" rev-parse --abbrev-ref HEAD)"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" checkout -q -b feat/polar-star-pr
  mkdir -p "$cad_repo/.agents/rules"
  printf '# Polar Star\n' > "$cad_repo/.agents/rules/polar-star.md"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" add .agents/rules/polar-star.md
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" commit -q -m "docs: update polar star"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" checkout -q "$cad_default_branch"
  GIT_CONFIG_NOSYSTEM=1 git -C "$cad_repo" merge -q --no-ff feat/polar-star-pr -m "Merge PR: update polar star"
  out="$(PATH="$posix_bin" AGENT_TRUNK_HOME="$cad_home" sh "$STOP_BACKLOG_SH" --repo "$cad_repo" --cadence 1 --protocol hook-stop <<<'{}')"
  [ -z "$out" ]

  # Regression: save_trunk_config preserves user-configured reviewCadence (including 0) across python3 and pure-POSIX writers
  printf '{\n  "schemaVersion": 1,\n  "reviewCadence": 0\n}\n' > "$cad_home/config.json"
  bash -euo pipefail -c 'source "$1"; save_trunk_config "$2" "$3" "$4" "auto" "" 3 "notify"' _ "$COMMON_SH" "$cad_home" "$REPO_ROOT" "$REPO_ROOT/templates/generic"
  assert_json_file "$cad_home/config.json" 'assert d["reviewCadence"] == 0, d'
  PATH="$posix_bin" bash -euo pipefail -c 'source "$1"; save_trunk_config "$2" "$3" "$4" "auto" "" 3 "notify"' _ "$COMMON_SH" "$cad_home" "$REPO_ROOT" "$REPO_ROOT/templates/generic"
  assert_json_file "$cad_home/config.json" 'assert d["reviewCadence"] == 0, d'

  # 8. guard-shell.sh --protocol hook-specific (tool_input.command deny JSON vs empty stdout on non-deny)
  local g_deny g_pass
  g_deny="$(printf '{"tool_input":{"command":"git reset --hard HEAD~1"},"cwd":"%s"}' "$REPO_ROOT" | sh "$GUARD_SH" --protocol hook-specific)"
  python3 -c 'import json, sys; o=json.loads(sys.argv[1]); assert o["hookSpecificOutput"]["permissionDecision"] == "deny"' "$g_deny"
  g_pass="$(printf '{"tool_input":{"command":"git status"},"cwd":"%s"}' "$REPO_ROOT" | sh "$GUARD_SH" --protocol hook-specific)"
  [ -z "$g_pass" ]

  # 9. Cross-OS byte parity for sync_overlay_managed_rules_file vs Sync-OverlayManagedRulesFile (100% model-agnostic)
  if command -v pwsh >/dev/null 2>&1; then
    local ov_work="$TEST_TMP/ov-parity"
    local ov_extra="$ov_work/extra"
    mkdir -p "$ov_extra/rules"
    printf -- '---\ntrigger: always_on\ndescription: Custom\n---\n\n# Custom Taste\n' > "$ov_extra/rules/roots.md"
    printf '# Extra Rule A\n' > "$ov_extra/rules/aa-extra.md"
    bash -euo pipefail -c '
      source "$1"
      RESOLVED_EXTRA_DIRS=("$2")
      sync_overlay_managed_rules_file "$3" "$4" "" >/dev/null
    ' _ "$COMMON_SH" "$ov_extra" "$ov_work/sh.md" "$REPO_ROOT/templates/generic"
    pwsh -NoProfile -Command ". '$REPO_ROOT/scripts/lib/common.ps1'; Sync-OverlayManagedRulesFile -DestPath '$ov_work/ps.md' -GenericDir '$REPO_ROOT/templates/generic' -ExtraDirs @('$ov_extra') -Timestamp '20261125_030000' | Out-Null"
    cmp -s "$ov_work/sh.md" "$ov_work/ps.md"
    assert_not_grep_file 'Model Preset:' "$ov_work/sh.md"
    assert_not_grep_file 'Model Map:' "$ov_work/sh.md"
  fi
}

@test "C-36: T7 2-step interactive PTY wizard supports nested-dir/symlink detection, d/ranges/retry, bounded ints, Rich TTY Unicode boxes, and NO_COLOR pure-ASCII fallback" {
  _setup_pty_bins

  # Seed Antigravity manifest behind a dotfiles symlink ([synced]) + Claude dir ([detected]); .gemini must NOT falsely register [detected]
  mkdir -p "$TEST_TMP/dotfiles-agy" "$TEST_HOME/.gemini" "$TEST_HOME/.claude"
  printf '{"schemaVersion":1,"mode":"overlay","rules":[],"skills":[]}\n' > "$TEST_TMP/dotfiles-agy/.agent-trunk-manifest.json"
  ln -sfn "$TEST_TMP/dotfiles-agy" "$TEST_HOME/.gemini/config"

  # 1. Rich TTY (xterm-256color): invalid/overflow inputs trigger re-prompt (no 64-bit modulo wrap), 'd' selects antigravity + claude (NOT gemini)
  local rich_steps='[["Select [1]:","bogus"],["Select [1]:","18446744073709551617"],["Select [1]:","18446744073709551617-18446744073709551619"],["Select [1]:","d"],["Select [1]:",""]]'
  local rich_out
  rich_out="$(PTY_TERM=xterm-256color run_bash_pty "$TEST_HOME" "$TEST_GITCFG" "$TEST_XDG" "$PTY_PATH" "$rich_steps" --skip-git-hook --skip-shell-guard)"

  [ -L "$TEST_HOME/.gemini/config/skills/till-repo" ]
  [ -f "$TEST_HOME/.claude/CLAUDE.md" ]
  [ ! -e "$TEST_HOME/.gemini/GEMINI.md" ]
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  assert_rich_dashboard "$rich_out" "antigravity, claude" "host-auto (cross-vendor preferred)" "till-repo" "[synced]" "[detected]" "d) detected (antigravity, claude)"

  # 2. NO_COLOR=1 in xterm-256color PTY forces zero-ANSI pure-ASCII fallback, range '1-3' selects antigravity + cursor + claude
  local nc_steps='[["Select [1]:","1-3"],["Select [1]:",""]]'
  local nc_out
  nc_out="$(PTY_TERM=xterm-256color PTY_NO_COLOR=1 run_bash_pty "$TEST_HOME" "$TEST_GITCFG" "$TEST_XDG" "$PTY_PATH" "$nc_steps" --skip-git-hook --skip-shell-guard)"

  [ -L "$TEST_HOME/.cursor/skills/till-repo" ]
  [ ! -e "$TEST_HOME/.agent-trunk/model-map.md" ]
  assert_ascii_dashboard "$nc_out" "antigravity, cursor, claude" "host-auto (cross-vendor preferred)" "Deployment Changes" "till-repo"
}

@test "C-37: T7 compact change counters (+3/=3 rules, +4/=4 skills, -1 auto-prune on legacy model-preset.md & bootstrap-harness) and --detail flag" {
  # 1. Fresh compact install (non-TTY): +3 model-agnostic rules, +4 skills, zero ANSI, no per-entry [link] spam
  local out1
  out1="$(AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook 2>&1)"
  assert_ascii_dashboard "$out1" "Deployment Changes" "+3" "+4" "till-repo" "Setup complete (targets: antigravity)"
  assert_not_grep_text '\[link\]' "$out1"

  # 2. Idempotent re-run: =3 rules, =4 skills
  local out2
  out2="$(AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook 2>&1)"
  assert_ascii_dashboard "$out2" "=3" "=4"
  assert_not_grep_text '\[ok\]      /' "$out2"

  # 3. Legacy bootstrap-harness -> till-repo AND legacy model-preset.md -> on-demand model-map.md auto-prune (-1 each)
  mkdir -p "$TEST_TMP/legacy-bh"
  printf '# legacy rule\n' > "$TEST_TMP/legacy-model-preset.md"
  ln -sfn "$TEST_TMP/legacy-bh" "$TEST_HOME/.gemini/config/skills/bootstrap-harness"
  ln -sfn "$TEST_TMP/legacy-model-preset.md" "$TEST_HOME/.gemini/config/rules/model-preset.md"
  python3 - "$TEST_HOME/.gemini/config/.agent-trunk-manifest.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p, encoding="utf-8"))
if "bootstrap-harness" not in d["skills"]:
    d["skills"].append("bootstrap-harness")
if "model-preset.md" not in d["rules"]:
    d["rules"].append("model-preset.md")
with open(p, "w", encoding="utf-8") as f:
    json.dump(d, f, indent=2)
    f.write("\n")
PY
  local out3
  out3="$(AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook 2>&1)"
  [ ! -e "$TEST_HOME/.gemini/config/skills/bootstrap-harness" ]
  [ ! -L "$TEST_HOME/.gemini/config/skills/bootstrap-harness" ]
  [ ! -e "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ ! -L "$TEST_HOME/.gemini/config/rules/model-preset.md" ]
  [ -L "$TEST_HOME/.gemini/config/skills/till-repo" ]
  grep -q '\[prune\]' <<<"$out3"
  grep -q '=3 -1' <<<"$out3"
  grep -q '=4 -1' <<<"$out3"

  # 4. --detail prints per-entry paths
  local out4
  out4="$(AGENT_TRUNK_EXTRA_DIR="" "$INSTALL_SH" --target antigravity --no-prompt --skip-shell-guard --skip-git-hook --detail 2>&1)"
  grep -q '\[ok\]      ' <<<"$out4"
  grep -q 'till-repo' <<<"$out4"
}



