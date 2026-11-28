#!/usr/bin/env bash
# Unified global installer for agent-trunk (macOS / Linux / WSL).
# Uses scripts/targets/targets.tsv as SSOT to deploy global rules, skills, shell guards,
# zero-token backlog Stop hooks, and the shared Gitleaks global Git pre-commit hook.
#
#   Common Home (~/.agent-trunk/, overridable via AGENT_TRUNK_HOME):
#     config.json                          -> Shared settings SSOT (baseRepo, baseGenericDir, extraDirs, preset, presetSource, lang, budgetProfile, backlogThreshold, backlogAutoTrigger)
#     model-map.md                         -> Optional on-demand Model Map for Landscaper (Heavy Harness) & Sealed Independent Audit (omitted under host-default)
#     generated/rules/response-language.md -> Optional response language rule (--lang en|ja)
#     evolution/backlog.md                 -> Trunk evolution candidates appended by lamp Phase 5 (monitored zero-token by Stop hook)
#     state/                               -> Swarm external state directory
#   Targets with post-install hook adapters (scripts/targets/<id>.sh):
#     antigravity : ~/.gemini/config/{rules,skills} + hooks.json (PreToolUse shell guard)
#     cursor      : ~/.cursor/skills + hooks.json (beforeShellExecution + stop) + globalCursorIgnoreList
#     claude      : ~/.claude/{CLAUDE.md,skills} + settings.json (PreToolUse + Stop)
#   Declarative targets (scripts/targets/targets.tsv, managed-file + skills):
#     codex       : ~/.codex/{AGENTS.md,skills}
#     opencode    : ${XDG_CONFIG_HOME:-~/.config}/opencode/{AGENTS.md,skills}
#     copilot     : ~/.copilot/{copilot-instructions.md,skills}
#     gemini      : ~/.gemini/{GEMINI.md,skills}
#     qwen        : ~/.qwen/{QWEN.md,skills}
#     kimi        : ~/.kimi-code/{AGENTS.md,skills}
#     kiro        : ~/.kiro/{steering/AGENTS.md,skills}
#   Shared:
#     ~/.git-hooks/pre-commit     <- <repo>/templates/generic/hooks/pre-commit (core.hooksPath)
#
# Use ./setup.sh to install AGENTS.md / AUDIT.md into individual project roots (then run the `till-repo` skill).
#
# Usage:
#   ./install.sh                                      # Interactive 3-step wizard (defaults to antigravity when non-interactive)
#   ./install.sh --target claude                      # Target id from targets.tsv or all (comma-separated or repeatable)
#   ./install.sh --target codex,opencode,claude       # Deploy multiple targets at once
#   ./install.sh --preset <NAME>                      # Optional on-demand Model Map (default: host-default; 7 built-ins in catalog.tsv: google/anthropic/openai/xai/strong/balanced/light, or <extra>/presets/<NAME>.md)
#   ./install.sh --lang <auto|en|ja>                  # Agent response language rule (default: auto; en/ja generates response-language.md)
#   ./install.sh --budget-profile <economy|full>      # Execution budget profile (default: economy; CLI > env > config.json > economy)
#   ./install.sh --backlog-threshold <N>              # Stop hook pending-entry threshold (integer >= 1, default: 3)
#   ./install.sh --backlog-auto-trigger <notify|evolve> # Stop hook mode (default: notify [zero-token reminder] / evolve [opt-in trigger])
#   ./install.sh --extra-dir <DIR>                    # Merge private overlay directory on top of templates (repeatable; last wins)
#   ./install.sh --also-link-skills <DIR>             # Additional real directory (e.g. ~/.agents/skills) for entry-level skill linking
#   ./install.sh --force-git-hook                     # Replace existing global core.hooksPath / custom pre-commit (backs up custom pre-commit)
#   ./install.sh --skip-shell-guard                   # Skip shell guard hook (PreToolUse / beforeShellExecution) setup
#   ./install.sh --skip-git-hook                      # Skip global Gitleaks pre-commit hook setup
#   ./install.sh --detail                             # Print per-entry link/copy paths during deployment
#   ./install.sh --no-prompt                          # Disable interactive wizard and use defaults
#   ./install.sh -h | --help                          # Show this help message
#
# Environment:
#   AGENT_TRUNK_HOME                                  # Common home directory override (default: ~/.agent-trunk; absolute path required)
#   AGENT_TRUNK_EXTRA_DIR                             # Fallback overlay path(s) when --extra-dir is omitted (colon-separated)
#   AGENT_TRUNK_PRESET                                # Fallback on-demand Model Map name when --preset is omitted (default: host-default)
#   AGENT_TRUNK_BUDGET_PROFILE                        # Fallback budget profile when --budget-profile is omitted (economy | full)
#   AGENT_TRUNK_BACKLOG_THRESHOLD                     # Fallback Stop hook threshold when --backlog-threshold is omitted (>= 1; default: 3)
#   AGENT_TRUNK_BACKLOG_AUTO_TRIGGER                  # Fallback Stop hook mode when --backlog-auto-trigger is omitted (notify | evolve)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
GENERIC_DIR="$REPO_ROOT/templates/generic"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
GIT_HOOKS_DIR="$HOME/.git-hooks"

# shellcheck source=scripts/lib/common.sh
source "$REPO_ROOT/scripts/lib/common.sh"
init_ui_style

FORCE_GIT_HOOK=0
SKIP_SHELL_GUARD=0
SKIP_GIT_HOOK=0
NO_PROMPT=0
DETAIL_OUTPUT=0
TARGET_SPECIFIED=0
RAW_TARGETS=()
SELECTED_TARGETS=()
EXTRA_DIRS=()
RESOLVED_EXTRA_DIRS=()
ALSO_SKILLS_DIR=""
RESOLVED_ALSO_SKILLS_DIR=""
TRUNK_HOME_DIR=""
PRESET_SPECIFIED=0
PRESET_NAME=""
ACTIVE_PRESET=""
RESOLVED_PRESET_FILE=""
RESOLVED_PRESET_SOURCE=""
RESOLVED_PRESET_KIND=""
GENERATED_PRESET_PATH=""
GENERATED_LANG_PATH=""
RESPONSE_LANG="auto"
LANG_SPECIFIED=0
BUDGET_PROFILE="economy"
BUDGET_PROFILE_SPECIFIED=0
BACKLOG_THRESHOLD="3"
BACKLOG_THRESHOLD_SPECIFIED=0
BACKLOG_AUTO_TRIGGER="notify"
BACKLOG_AUTO_TRIGGER_SPECIFIED=0
INTERACTIVE_WIZARD_RAN=0
SAVED_CONFIG_EXISTS=0
SAVED_CONFIG_BASE_REPO=""
SAVED_CONFIG_BASE_GENERIC_DIR=""
SAVED_CONFIG_EXTRA_DIRS=()
SAVED_CONFIG_PRESET=""
SAVED_CONFIG_PRESET_SOURCE=""
SAVED_CONFIG_LANG=""
SAVED_CONFIG_BUDGET_PROFILE=""
SAVED_CONFIG_BACKLOG_THRESHOLD=""
SAVED_CONFIG_BACKLOG_AUTO_TRIGGER=""
_WIZ_DETECTED_IDS=()

usage() {
  awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"
}

_format_target_list_slash() {
  local id out=""
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    if [ -n "$out" ]; then
      out="$out / $id"
    else
      out="$id"
    fi
  done < <(list_target_ids)
  printf '%s / all\n' "$out"
}

add_target_value() {
  _parse_target_value 1 "$1" "${2:-0}"
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --target)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        ui_err "--target requires a target name ($(_format_target_list_slash))."
        exit 1
      fi
      RAW_TARGETS+=("$2")
      TARGET_SPECIFIED=1
      shift 2
      ;;
    --target=*)
      val="${1#--target=}"
      if [ -z "$val" ]; then
        ui_err "--target requires a target name ($(_format_target_list_slash))."
        exit 1
      fi
      RAW_TARGETS+=("$val")
      TARGET_SPECIFIED=1
      shift
      ;;
    --extra-dir)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        ui_err "--extra-dir requires a directory path."
        exit 1
      fi
      EXTRA_DIRS+=("$2")
      shift 2
      ;;
    --extra-dir=*)
      val="${1#--extra-dir=}"
      if [ -z "$val" ]; then
        ui_err "--extra-dir requires a directory path."
        exit 1
      fi
      EXTRA_DIRS+=("$val")
      shift
      ;;
    --also-link-skills)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        ui_err "--also-link-skills requires a directory path."
        exit 1
      fi
      ALSO_SKILLS_DIR="$2"
      shift 2
      ;;
    --also-link-skills=*)
      val="${1#--also-link-skills=}"
      if [ -z "$val" ]; then
        ui_err "--also-link-skills requires a directory path."
        exit 1
      fi
      ALSO_SKILLS_DIR="$val"
      shift
      ;;
    --preset)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        ui_err "--preset requires a preset name."
        exit 1
      fi
      PRESET_NAME="$2"
      PRESET_SPECIFIED=1
      shift 2
      ;;
    --preset=*)
      val="${1#--preset=}"
      if [ -z "$val" ]; then
        ui_err "--preset requires a preset name."
        exit 1
      fi
      PRESET_NAME="$val"
      PRESET_SPECIFIED=1
      shift
      ;;
    --lang)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        ui_err "--lang requires a response language (auto / en / ja)."
        exit 1
      fi
      RESPONSE_LANG="$2"
      LANG_SPECIFIED=1
      shift 2
      ;;
    --lang=*)
      val="${1#--lang=}"
      if [ -z "$val" ]; then
        ui_err "--lang requires a response language (auto / en / ja)."
        exit 1
      fi
      RESPONSE_LANG="$val"
      LANG_SPECIFIED=1
      shift
      ;;
    --budget-profile)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        ui_err "--budget-profile requires a profile (economy / full)."
        exit 1
      fi
      BUDGET_PROFILE="$2"
      BUDGET_PROFILE_SPECIFIED=1
      shift 2
      ;;
    --budget-profile=*)
      val="${1#--budget-profile=}"
      if [ -z "$val" ]; then
        ui_err "--budget-profile requires a profile (economy / full)."
        exit 1
      fi
      BUDGET_PROFILE="$val"
      BUDGET_PROFILE_SPECIFIED=1
      shift
      ;;
    --backlog-threshold)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        ui_err "--backlog-threshold requires an integer >= 1."
        exit 1
      fi
      BACKLOG_THRESHOLD="$2"
      BACKLOG_THRESHOLD_SPECIFIED=1
      shift 2
      ;;
    --backlog-threshold=*)
      val="${1#--backlog-threshold=}"
      if [ -z "$val" ]; then
        ui_err "--backlog-threshold requires an integer >= 1."
        exit 1
      fi
      BACKLOG_THRESHOLD="$val"
      BACKLOG_THRESHOLD_SPECIFIED=1
      shift
      ;;
    --backlog-auto-trigger)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        ui_err "--backlog-auto-trigger requires a mode (notify / evolve)."
        exit 1
      fi
      BACKLOG_AUTO_TRIGGER="$2"
      BACKLOG_AUTO_TRIGGER_SPECIFIED=1
      shift 2
      ;;
    --backlog-auto-trigger=*)
      val="${1#--backlog-auto-trigger=}"
      if [ -z "$val" ]; then
        ui_err "--backlog-auto-trigger requires a mode (notify / evolve)."
        exit 1
      fi
      BACKLOG_AUTO_TRIGGER="$val"
      BACKLOG_AUTO_TRIGGER_SPECIFIED=1
      shift
      ;;
    --force-git-hook) FORCE_GIT_HOOK=1; shift ;;
    --skip-shell-guard) SKIP_SHELL_GUARD=1; shift ;;
    --skip-git-hook) SKIP_GIT_HOOK=1; shift ;;
    --detail) DETAIL_OUTPUT=1; shift ;;
    --no-prompt) NO_PROMPT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) ui_err "unknown option: $1"; exit 1 ;;
  esac
done

TRUNK_HOME_DIR="$(get_agent_trunk_home)" || exit 1
if [ "$LANG_SPECIFIED" -eq 1 ]; then
  RESPONSE_LANG="$(normalize_response_lang "$RESPONSE_LANG")" || exit 1
fi
if [ "$PRESET_SPECIFIED" -eq 1 ]; then
  validate_preset_name "$PRESET_NAME"
fi
if [ "$BUDGET_PROFILE_SPECIFIED" -eq 1 ]; then
  BUDGET_PROFILE="$(normalize_budget_profile "$BUDGET_PROFILE")" || exit 1
fi
if [ "$BACKLOG_THRESHOLD_SPECIFIED" -eq 1 ]; then
  BACKLOG_THRESHOLD="$(normalize_backlog_threshold "$BACKLOG_THRESHOLD")" || exit 1
fi
if [ "$BACKLOG_AUTO_TRIGGER_SPECIFIED" -eq 1 ]; then
  BACKLOG_AUTO_TRIGGER="$(normalize_backlog_auto_trigger "$BACKLOG_AUTO_TRIGGER")" || exit 1
fi
load_trunk_config "$TRUNK_HOME_DIR"
resolve_budget_profile
resolve_backlog_threshold
resolve_backlog_auto_trigger

_format_wizard_target_cell() {
  local num="$1" disp="$2" st="$3" is_default="$4" pad_right="$5"
  local badge_plain="" badge_colored=""
  case "$st" in
    synced)
      badge_plain="[synced]"
      badge_colored="${UI_GREEN}[synced]${UI_RESET}"
      ;;
    detected)
      badge_plain="[detected]"
      badge_colored="${UI_YELLOW}[detected]${UI_RESET}"
      ;;
    *)
      if [ "$is_default" -eq 1 ]; then
        badge_plain="[default]"
        badge_colored="${UI_DIM}[default]${UI_RESET}"
      fi
      ;;
  esac

  if [ "$pad_right" -eq 1 ]; then
    local pad_len=$((10 - ${#badge_plain}))
    [ "$pad_len" -lt 0 ] && pad_len=0
    local bpad=""
    bpad="$(ui_repeat_char " " "$pad_len")"
    if [ "$UI_RICH" -eq 1 ]; then
      printf '%s%2d)%s %-18s %s%s' "$UI_BOLD" "$num" "$UI_RESET" "$disp" "$badge_colored" "$bpad"
    else
      printf '%2d) %-18s %s%s' "$num" "$disp" "$badge_plain" "$bpad"
    fi
  else
    if [ -n "$badge_plain" ]; then
      if [ "$UI_RICH" -eq 1 ]; then
        printf '%s%2d)%s %-18s %s' "$UI_BOLD" "$num" "$UI_RESET" "$disp" "$badge_colored"
      else
        printf '%2d) %-18s %s' "$num" "$disp" "$badge_plain"
      fi
    else
      if [ "$UI_RICH" -eq 1 ]; then
        printf '%s%2d)%s %s' "$UI_BOLD" "$num" "$UI_RESET" "$disp"
      else
        printf '%2d) %s' "$num" "$disp"
      fi
    fi
  fi
}

_join_csv() {
  local out="" item
  for item in "$@"; do
    if [ -n "$out" ]; then
      out="${out}, ${item}"
    else
      out="$item"
    fi
  done
  printf '%s' "$out"
}

run_interactive_wizard() {
  INTERACTIVE_WIZARD_RAN=1
  _WIZ_DETECTED_IDS=()

  local short_home
  short_home="$(ui_shorten_path "$TRUNK_HOME_DIR")"
  ui_banner "$short_home" "$BUDGET_PROFILE" "$BACKLOG_THRESHOLD" "$BACKLOG_AUTO_TRIGGER"
  echo

  # Step 1: Targets (compact 2-column grid driven by targets.tsv)
  ui_step_header 1 3 "Select Targets" "(comma/range e.g. 1,3 or 1-3; Enter=1)"
  local _wiz_ids=() _wiz_disps=() _wiz_stats=()
  local _cat_rows _id _disp _cfg _sk _rm _rp _sp _sa _td _ph _st
  _cat_rows="$(read_target_catalog_rows)" || exit 1
  while IFS=$'\t' read -r _id _disp _cfg _sk _rm _rp _sp _sa _td _ph; do
    [ -n "$_id" ] || continue
    _st="$(detect_target_status "$_id")"
    _wiz_ids+=("$_id")
    _wiz_disps+=("$_disp")
    _wiz_stats+=("$_st")
    if [ "$_st" = "synced" ] || [ "$_st" = "detected" ]; then
      _WIZ_DETECTED_IDS+=("$_id")
    fi
  done <<< "$_cat_rows"

  local _total_t="${#_wiz_ids[@]}"
  local _half=$(((_total_t + 1) / 2))
  local _row=0 _r_idx _left_cell _right_cell
  while [ "$_row" -lt "$_half" ]; do
    _r_idx=$((_row + _half))
    if [ "$_r_idx" -lt "$_total_t" ]; then
      _left_cell="$(_format_wizard_target_cell "$((_row + 1))" "${_wiz_disps[$_row]}" "${_wiz_stats[$_row]}" "$([ "$_row" -eq 0 ] && echo 1 || echo 0)" 1)"
      _right_cell="$(_format_wizard_target_cell "$((_r_idx + 1))" "${_wiz_disps[$_r_idx]}" "${_wiz_stats[$_r_idx]}" 0 0)"
      printf '  %s  %s\n' "$_left_cell" "$_right_cell"
    else
      _left_cell="$(_format_wizard_target_cell "$((_row + 1))" "${_wiz_disps[$_row]}" "${_wiz_stats[$_row]}" "$([ "$_row" -eq 0 ] && echo 1 || echo 0)" 0)"
      printf '  %s\n' "$_left_cell"
    fi
    _row=$((_row + 1))
  done

  local _div
  _div="$(ui_repeat_char "$UI_HLINE" 68)"
  if [ "$UI_RICH" -eq 1 ]; then
    printf '  %s%s%s\n' "$UI_DIM" "$_div" "$UI_RESET"
  else
    printf '  %s\n' "$_div"
  fi

  if [ "${#_WIZ_DETECTED_IDS[@]}" -gt 0 ]; then
    local _det_csv
    _det_csv="$(_join_csv "${_WIZ_DETECTED_IDS[@]}")"
    if [ "$UI_RICH" -eq 1 ]; then
      printf '  %sd)%s detected %s(%s)%s\n' "$UI_BOLD" "$UI_RESET" "$UI_DIM" "$_det_csv" "$UI_RESET"
    else
      printf '  d) detected (%s)\n' "$_det_csv"
    fi
  fi
  if [ "$UI_RICH" -eq 1 ]; then
    printf '  %sa)%s all %s(%d targets)%s\n' "$UI_BOLD" "$UI_RESET" "$UI_DIM" "$_total_t" "$UI_RESET"
  else
    printf '  a) all (%d targets)\n' "$_total_t"
  fi

  local _t_had_invalid=0 target_choice=""
  while true; do
    printf 'Select [1]: '
    target_choice=""
    if ! IFS= read -r target_choice; then
      if [ -z "$target_choice" ]; then
        if [ "$_t_had_invalid" -eq 1 ]; then
          exit 1
        fi
        _append_unique_target "${_wiz_ids[0]}"
        break
      fi
    fi
    target_choice="${target_choice#"${target_choice%%[![:space:]]*}"}"
    target_choice="${target_choice%"${target_choice##*[![:space:]]}"}"
    if [ -z "$target_choice" ]; then
      _append_unique_target "${_wiz_ids[0]}"
      break
    fi
    if add_target_value "$target_choice" 1; then
      break
    fi
    _t_had_invalid=1
  done
  ui_confirm "Targets: $(_join_csv "${SELECTED_TARGETS[@]}")"

  if ! any_selected_target_supports_managed_rules; then
    if [ "$UI_RICH" -eq 1 ]; then
      printf '  %s(Managed rules/model map skipped for manual-rules target; proceeding to deployment.)%s\n' "$UI_DIM" "$UI_RESET"
    else
      echo "  (Managed rules/model map skipped for manual-rules target; proceeding to deployment.)"
    fi
    return 0
  fi

  # Step 2: Response Language
  if [ "$LANG_SPECIFIED" -eq 0 ]; then
    local saved_lang_norm="" default_lang_num="1" default_lang="auto"
    if [ -n "${SAVED_CONFIG_LANG:-}" ]; then
      saved_lang_norm="$SAVED_CONFIG_LANG"
      case "$saved_lang_norm" in
        *$'\n'*|*$'\r'*) saved_lang_norm="" ;;
      esac
      saved_lang_norm="${saved_lang_norm#"${saved_lang_norm%%[![:space:]]*}"}"
      saved_lang_norm="${saved_lang_norm%"${saved_lang_norm##*[![:space:]]}"}"
      saved_lang_norm="$(printf '%s' "$saved_lang_norm" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
    fi
    local _tag_auto="" _tag_en="" _tag_ja=""
    case "$saved_lang_norm" in
      en)
        default_lang_num="2"
        default_lang="en"
        _tag_en="current"
        ;;
      ja)
        default_lang_num="3"
        default_lang="ja"
        _tag_ja="current"
        ;;
      *)
        _tag_auto="default"
        ;;
    esac

    echo
    ui_step_header 2 3 "Response Language" "(generates response-language.md when en/ja)"
    local _l_entries=(
      "1|auto|Match user / project language|$_tag_auto"
      "2|en|Always respond in English|$_tag_en"
      "3|ja|Always respond in Japanese|$_tag_ja"
    )
    local _le _ln _lk _ld _lt _lt_fmt
    for _le in "${_l_entries[@]}"; do
      IFS='|' read -r _ln _lk _ld _lt <<< "$_le"
      _lt_fmt=""
      if [ "$_lt" = "current" ]; then
        if [ "$UI_RICH" -eq 1 ]; then _lt_fmt="  ${UI_GREEN}[current]${UI_RESET}"; else _lt_fmt="  [current]"; fi
      elif [ "$_lt" = "default" ]; then
        if [ "$UI_RICH" -eq 1 ]; then _lt_fmt="  ${UI_DIM}[default]${UI_RESET}"; else _lt_fmt="  [default]"; fi
      fi
      if [ "$UI_RICH" -eq 1 ]; then
        printf '  %s%s)%s %-6s %s%s%s%s\n' "$UI_BOLD" "$_ln" "$UI_RESET" "$_lk" "$UI_DIM" "$_ld" "$UI_RESET" "$_lt_fmt"
      else
        printf '  %s) %-6s %s%s\n' "$_ln" "$_lk" "$_ld" "$_lt_fmt"
      fi
    done

    local _l_had_invalid=0 lang_choice=""
    while true; do
      printf 'Select [%s]: ' "$default_lang_num"
      lang_choice=""
      if ! IFS= read -r lang_choice; then
        if [ -z "$lang_choice" ]; then
          if [ "$_l_had_invalid" -eq 1 ]; then
            exit 1
          fi
          RESPONSE_LANG="$default_lang"
          break
        fi
      fi
      lang_choice="${lang_choice#"${lang_choice%%[![:space:]]*}"}"
      lang_choice="${lang_choice%"${lang_choice##*[![:space:]]}"}"
      lang_choice="$(printf '%s' "$lang_choice" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
      if [ -z "$lang_choice" ]; then
        RESPONSE_LANG="$default_lang"
        break
      fi
      case "$lang_choice" in
        1|auto) RESPONSE_LANG="auto"; break ;;
        2|en)   RESPONSE_LANG="en";   break ;;
        3|ja)   RESPONSE_LANG="ja";   break ;;
        *)
          ui_err "invalid response language choice: '$lang_choice' (choose 1/auto, 2/en, or 3/ja)"
          _l_had_invalid=1
          ;;
      esac
    done
    LANG_SPECIFIED=1
    ui_confirm "Response language: $RESPONSE_LANG"
  fi

  # Step 3: Optional Landscaper (Heavy Harness) Model Map
  if [ "$PRESET_SPECIFIED" -eq 0 ]; then
    if [ -n "${AGENT_TRUNK_PRESET:-}" ]; then
      validate_preset_name "$AGENT_TRUNK_PRESET"
    else
      local _p_ids=() _p_kinds=() _p_labels=() _p_prices=() _p_descs=()
      local _pid _pk _pl _pp _pd
      while IFS=$'\t' read -r _pid _pk _pl _pp _pd; do
        [ -n "$_pid" ] || continue
        _p_ids+=("$_pid")
        _p_kinds+=("$_pk")
        _p_labels+=("$_pl")
        _p_prices+=("$_pp")
        _p_descs+=("$_pd")
      done < <(list_catalog_preset_details)

      local saved_preset="" saved_builtin_preset="" saved_overlay_preset="" saved_is_named=0
      if [ -n "${SAVED_CONFIG_PRESET:-}" ] && is_valid_preset_name "$SAVED_CONFIG_PRESET"; then
        saved_preset="$SAVED_CONFIG_PRESET"
        if [ "$saved_preset" != "host-default" ]; then
          saved_is_named=1
          local _found_builtin=0
          for _pid in "${_p_ids[@]}"; do
            if [ "$_pid" = "$saved_preset" ]; then
              _found_builtin=1
              break
            fi
          done
          if [ "$_found_builtin" -eq 1 ]; then
            saved_builtin_preset="$saved_preset"
          else
            saved_overlay_preset="$saved_preset"
          fi
        fi
      fi

      local default_mode_num="1"
      if [ "$saved_is_named" -eq 1 ]; then
        default_mode_num="0"
      fi

      echo
      ui_step_header 3 3 "Landscaper (Heavy Harness) Model Map" "(optional; on-demand at ${short_home}/model-map.md)"
      if [ "$UI_RICH" -eq 1 ]; then
        printf '  %sDaily work runs light on your host-selected model + deterministic sensors.%s\n' "$UI_DIM" "$UI_RESET"
        printf '  %sOptional: map light/medium/heavy bands & cross-vendor audit for high-risk Landscaper runs.%s\n' "$UI_DIM" "$UI_RESET"
      else
        echo "  Daily work runs light on your host-selected model + deterministic sensors."
        echo "  Optional: map light/medium/heavy bands & cross-vendor audit for high-risk Landscaper runs."
      fi

      if [ "$saved_is_named" -eq 1 ]; then
        local _keep_lbl="Keep current map ($saved_preset)"
        if [ -n "$saved_overlay_preset" ]; then
          _keep_lbl="Keep current overlay map ($saved_overlay_preset)"
        fi
        if [ "$UI_RICH" -eq 1 ]; then
          printf '  %s0)%s %s  %s[current]%s\n' "$UI_BOLD" "$UI_RESET" "$_keep_lbl" "$UI_GREEN" "$UI_RESET"
        else
          printf '  0) %s  [current]\n' "$_keep_lbl"
        fi
      fi

      local _hd_tag_plain="" _hd_tag_colored=""
      if [ "$saved_preset" = "host-default" ]; then
        _hd_tag_plain="  [current]"
        _hd_tag_colored="  ${UI_GREEN}[current]${UI_RESET}"
      elif [ "$saved_is_named" -eq 0 ]; then
        _hd_tag_plain="  [default]"
        _hd_tag_colored="  ${UI_DIM}[default]${UI_RESET}"
      fi

      if [ "$UI_RICH" -eq 1 ]; then
        printf '  %s1)%s Host default (Recommended)  %sUse host-selected model + abstract bands%s%s\n' \
          "$UI_BOLD" "$UI_RESET" "$UI_DIM" "$UI_RESET" "$_hd_tag_colored"
        printf '  %s2)%s Configure vendor / multi-vendor map  %s(ADE / Copilot; 1M-token USD guide)%s\n' \
          "$UI_BOLD" "$UI_RESET" "$UI_DIM" "$UI_RESET"
      else
        printf '  1) Host default (Recommended)  Use host-selected model + abstract bands%s\n' "$_hd_tag_plain"
        printf '  2) Configure vendor / multi-vendor map  (ADE / Copilot; 1M-token USD guide)\n'
      fi

      local _m_had_invalid=0 mode_choice="" open_catalog=0 keep_saved=0 direct_preset=""
      local saved_lc=""
      if [ -n "$saved_preset" ]; then
        saved_lc="$(printf '%s' "$saved_preset" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
      fi
      while true; do
        printf 'Select [%s]: ' "$default_mode_num"
        mode_choice=""
        open_catalog=0
        keep_saved=0
        direct_preset=""
        if ! IFS= read -r mode_choice; then
          if [ -z "$mode_choice" ]; then
            if [ "$_m_had_invalid" -eq 1 ]; then
              exit 1
            fi
            if [ "$saved_is_named" -eq 1 ]; then
              keep_saved=1
            else
              direct_preset="host-default"
            fi
            break
          fi
        fi
        mode_choice="${mode_choice#"${mode_choice%%[![:space:]]*}"}"
        mode_choice="${mode_choice%"${mode_choice##*[![:space:]]}"}"
        mode_choice="$(printf '%s' "$mode_choice" | LC_ALL=C tr '[:upper:]' '[:lower:]')"

        if [ -z "$mode_choice" ]; then
          if [ "$saved_is_named" -eq 1 ]; then
            keep_saved=1
          else
            direct_preset="host-default"
          fi
          break
        fi

        if [ "$saved_is_named" -eq 1 ] && { [ "$mode_choice" = "0" ] || [ "$mode_choice" = "keep" ] || [ "$mode_choice" = "$saved_lc" ]; }; then
          keep_saved=1
          break
        fi

        case "$mode_choice" in
          1|host-default|host|default)
            direct_preset="host-default"
            break
            ;;
          2|map|configure|preset)
            open_catalog=1
            break
            ;;
          *)
            for _pid in "${_p_ids[@]}"; do
              if [ "$mode_choice" = "$_pid" ]; then
                direct_preset="$_pid"
                break
              fi
            done
            if [ -n "$direct_preset" ]; then
              break
            fi
            if [ "$saved_is_named" -eq 1 ]; then
              ui_err "invalid model map choice: '$mode_choice' (choose 0/keep, 1/host-default, 2/configure, or preset name)"
            else
              ui_err "invalid model map choice: '$mode_choice' (choose 1/host-default, 2/configure, or preset name)"
            fi
            _m_had_invalid=1
            ;;
        esac
      done

      if [ "$open_catalog" -eq 1 ]; then
        local default_map_num="1" default_map="${_p_ids[0]:-google}"
        local _pi=0
        if [ -n "$saved_builtin_preset" ]; then
          while [ "$_pi" -lt "${#_p_ids[@]}" ]; do
            if [ "${_p_ids[$_pi]}" = "$saved_builtin_preset" ]; then
              default_map_num="$((_pi + 1))"
              default_map="$saved_builtin_preset"
              break
            fi
            _pi=$((_pi + 1))
          done
        fi

        echo
        if [ "$UI_RICH" -eq 1 ]; then
          printf '  %sSelect a built-in Model Map%s %s(API list price per 1M input/output tokens; 2-failure 0->1 escalation; 0=host-default)%s\n' \
            "$UI_BOLD" "$UI_RESET" "$UI_DIM" "$UI_RESET"
        else
          echo "  Select a built-in Model Map (API list price per 1M input/output tokens; 2-failure 0->1 escalation; 0=host-default)"
        fi

        local _cur_group="" _group_title _tag_plain _tag_colored
        _pi=0
        while [ "$_pi" -lt "${#_p_ids[@]}" ]; do
          _pid="${_p_ids[$_pi]}"
          _pk="${_p_kinds[$_pi]}"
          _pl="${_p_labels[$_pi]}"
          _pp="${_p_prices[$_pi]}"
          _pd="${_p_descs[$_pi]}"
          if [ "$_pk" != "$_cur_group" ]; then
            _cur_group="$_pk"
            case "$_pk" in
              single-vendor) _group_title="Single-Vendor (same-vendor implementation + cross-vendor sealed audit):" ;;
              cross-vendor)  _group_title="Cross-Vendor (multi-vendor ADE / Copilot):" ;;
              *)             _group_title="${_pk}:" ;;
            esac
            if [ "$UI_RICH" -eq 1 ]; then
              printf '  %s%s%s\n' "$UI_DIM" "$_group_title" "$UI_RESET"
            else
              printf '  %s\n' "$_group_title"
            fi
          fi

          _tag_plain=""
          _tag_colored=""
          if [ -n "$saved_builtin_preset" ] && [ "$_pid" = "$saved_builtin_preset" ]; then
            _tag_plain="  [current]"
            _tag_colored="  ${UI_GREEN}[current]${UI_RESET}"
          fi

          if [ "$UI_RICH" -eq 1 ]; then
            printf '    %s%d)%s %-10s %-22s %s(%s/1M in/out; %s)%s%s\n' \
              "$UI_BOLD" "$((_pi + 1))" "$UI_RESET" "$_pid" "$_pl" "$UI_DIM" "$_pp" "$_pd" "$UI_RESET" "$_tag_colored"
          else
            printf '    %d) %-10s %-22s (%s/1M in/out; %s)%s\n' \
              "$((_pi + 1))" "$_pid" "$_pl" "$_pp" "$_pd" "$_tag_plain"
          fi
          _pi=$((_pi + 1))
        done

        local _p_had_invalid=0 preset_choice="" _p_matched=""
        while true; do
          printf 'Select map [%s]: ' "$default_map_num"
          preset_choice=""
          _p_matched=""
          if ! IFS= read -r preset_choice; then
            if [ -z "$preset_choice" ]; then
              if [ "$_p_had_invalid" -eq 1 ]; then
                exit 1
              fi
              _p_matched="$default_map"
              break
            fi
          fi
          preset_choice="${preset_choice#"${preset_choice%%[![:space:]]*}"}"
          preset_choice="${preset_choice%"${preset_choice##*[![:space:]]}"}"
          preset_choice="$(printf '%s' "$preset_choice" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
          if [ -z "$preset_choice" ]; then
            _p_matched="$default_map"
            break
          fi
          if [ "$preset_choice" = "0" ] || [ "$preset_choice" = "host-default" ]; then
            _p_matched="host-default"
            break
          fi
          case "$preset_choice" in
            *[!0-9]*|"")
              for _pid in "${_p_ids[@]}"; do
                if [ "$preset_choice" = "$_pid" ]; then
                  _p_matched="$_pid"
                  break
                fi
              done
              ;;
            *)
              local _pnum=""
              if _pnum="$(_parse_bounded_pos_int "$preset_choice")"; then
                if [ "$_pnum" -ge 1 ] && [ "$_pnum" -le "${#_p_ids[@]}" ]; then
                  _p_matched="${_p_ids[$((_pnum - 1))]}"
                fi
              fi
              ;;
          esac
          if [ -n "$_p_matched" ]; then
            break
          fi
          ui_err "invalid preset choice: '$preset_choice' (choose 0/host-default, 1-${#_p_ids[@]}, or preset name)"
          _p_had_invalid=1
        done
        direct_preset="$_p_matched"
      fi

      if [ "$keep_saved" -eq 1 ]; then
        if [ -n "$saved_overlay_preset" ]; then
          ui_confirm "Model Map: $saved_overlay_preset (kept overlay)"
        else
          ui_confirm "Model Map: $saved_preset (kept current)"
        fi
      else
        PRESET_NAME="$direct_preset"
        if [ -n "$saved_preset" ] && [ "$PRESET_NAME" = "$saved_preset" ]; then
          PRESET_SPECIFIED=0
        else
          PRESET_SPECIFIED=1
        fi
        if [ "$PRESET_NAME" = "host-default" ]; then
          ui_confirm "Model Map: host-default (use host-selected model)"
        else
          ui_confirm "Model Map: $PRESET_NAME (on-demand -> ${short_home}/model-map.md)"
        fi
      fi
    fi
  fi
}

# Strictly validate CLI --target arguments (disallow numeric/range/wizard shortcuts).
parse_cli_target_value() {
  _parse_target_value 0 "$1" 0
}

if [ "$TARGET_SPECIFIED" -eq 1 ]; then
  for _t in "${RAW_TARGETS[@]}"; do
    parse_cli_target_value "$_t"
  done
elif [ -t 0 ] && [ "$NO_PROMPT" -eq 0 ]; then
  run_interactive_wizard
else
  _append_unique_target "$(get_default_target_id)"
fi

resolve_extra_dirs
resolve_also_skills_dir

if any_selected_target_supports_managed_rules && [ "$LANG_SPECIFIED" -eq 0 ] && [ -n "${SAVED_CONFIG_LANG:-}" ]; then
  _saved_lang="$SAVED_CONFIG_LANG"
  case "$_saved_lang" in
    *$'\n'*|*$'\r'*) _saved_lang="" ;;
  esac
  _saved_lang="${_saved_lang#"${_saved_lang%%[![:space:]]*}"}"
  _saved_lang="${_saved_lang%"${_saved_lang##*[![:space:]]}"}"
  _saved_lang="$(printf '%s' "$_saved_lang" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  case "$_saved_lang" in
    auto|en|ja) RESPONSE_LANG="$_saved_lang" ;;
  esac
fi

RESPONSE_LANG="$(normalize_response_lang "$RESPONSE_LANG")" || exit 1
resolve_preset_file

if any_selected_target_supports_managed_rules; then
  materialize_generated_rules "$TRUNK_HOME_DIR" || exit 1
fi

if [ "$INTERACTIVE_WIZARD_RAN" -eq 1 ]; then
  echo
fi
if [ "$UI_RICH" -eq 1 ]; then
  printf '%s%sDeploying%s (%d target(s))...\n' "$UI_BOLD" "$UI_CYAN" "$UI_RESET" "${#SELECTED_TARGETS[@]}"
else
  printf 'Deploying (%d target(s))...\n' "${#SELECTED_TARGETS[@]}"
fi

first_target=1
for _target in "${SELECTED_TARGETS[@]}"; do
  if [ "$first_target" -eq 0 ] && [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
    echo
  fi
  first_target=0
  deploy_target_spec "$_target"
done

cfg_preset=""
cfg_preset_source=""
cfg_lang=""
if any_selected_target_supports_managed_rules; then
  cfg_preset="${ACTIVE_PRESET:-host-default}"
  cfg_preset_source="${RESOLVED_PRESET_SOURCE:-host-default}"
  cfg_lang="${RESPONSE_LANG:-auto}"
else
  # Non-managed-rules targets do not materialize model-map/response-language; preserve saved preset/lang to stay in sync.
  if [ -n "${SAVED_CONFIG_PRESET:-}" ] && is_valid_preset_name "$SAVED_CONFIG_PRESET"; then
    cfg_preset="$SAVED_CONFIG_PRESET"
    cfg_preset_source="${SAVED_CONFIG_PRESET_SOURCE:-host-default}"
  else
    cfg_preset="host-default"
    cfg_preset_source="host-default"
  fi
  if [ -n "${SAVED_CONFIG_LANG:-}" ]; then
    _cfg_saved_lang="$SAVED_CONFIG_LANG"
    case "$_cfg_saved_lang" in
      *$'\n'*|*$'\r'*) _cfg_saved_lang="" ;;
    esac
    _cfg_saved_lang="${_cfg_saved_lang#"${_cfg_saved_lang%%[![:space:]]*}"}"
    _cfg_saved_lang="${_cfg_saved_lang%"${_cfg_saved_lang##*[![:space:]]}"}"
    _cfg_saved_lang="$(printf '%s' "$_cfg_saved_lang" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
    case "$_cfg_saved_lang" in
      auto|en|ja) cfg_lang="$_cfg_saved_lang" ;;
      *) cfg_lang="auto" ;;
    esac
  else
    cfg_lang="auto"
  fi
fi

if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
  save_trunk_config "$TRUNK_HOME_DIR" "$REPO_ROOT" "$GENERIC_DIR" \
    "$cfg_preset" "$cfg_preset_source" "$cfg_lang" "$BUDGET_PROFILE" \
    "$BACKLOG_THRESHOLD" "$BACKLOG_AUTO_TRIGGER" \
    "${RESOLVED_EXTRA_DIRS[@]}"
else
  save_trunk_config "$TRUNK_HOME_DIR" "$REPO_ROOT" "$GENERIC_DIR" \
    "$cfg_preset" "$cfg_preset_source" "$cfg_lang" "$BUDGET_PROFILE" \
    "$BACKLOG_THRESHOLD" "$BACKLOG_AUTO_TRIGGER"
fi

if [ "$SKIP_GIT_HOOK" -eq 1 ]; then
  GIT_HOOK_STATUS="skipped (--skip-git-hook)"
  if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
    echo "Skipped global Gitleaks pre-commit hook (--skip-git-hook)."
  fi
else
  install_gitleaks_hook
fi

echo
print_console_dashboard
print_next_steps
echo
if [ "$UI_RICH" -eq 1 ]; then
  printf '%s%s%s %sSetup complete%s (targets: %s)\n' "$UI_GREEN" "$UI_OK" "$UI_RESET" "$UI_BOLD" "$UI_RESET" "${SELECTED_TARGETS[*]}"
else
  printf '%s Setup complete (targets: %s)\n' "$UI_OK" "${SELECTED_TARGETS[*]}"
fi
