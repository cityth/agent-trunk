#!/usr/bin/env bash
# agent-trunk 共通コアライブラリ（install.sh および scripts/targets/*.sh から source して使う）。
# パス正規化・バックアップ採番・--extra-dir 解決・エントリ単位オーバーレイ＋マニフェスト管理・
# Gitleaks グローバル Git フック・リリース定義読み込み・JSON 安全コミットを提供する。

# 存在自体で Git の既定動作やプロトコルを変えるフック（push-to-checkout / proc-receive / fsmonitor-watchman）は
# 転送シムを置かず、純粋な検証・通知系フックのみ転送する。
FORWARDED_GIT_HOOKS=(
  applypatch-msg
  pre-applypatch
  post-applypatch
  pre-merge-commit
  prepare-commit-msg
  commit-msg
  post-commit
  pre-rebase
  post-checkout
  post-merge
  pre-push
  pre-receive
  update
  post-receive
  post-update
  pre-auto-gc
  post-rewrite
  sendemail-validate
  p4-changelist
  p4-prepare-changelist
  p4-post-changelist
  p4-pre-submit
  post-index-change
  reference-transaction
)
UNSAFE_SHIM_HOOKS=(push-to-checkout proc-receive fsmonitor-watchman)

UI_RICH=0
UI_STDERR_RICH=0
UI_RESET=""
UI_BOLD=""
UI_DIM=""
UI_CYAN=""
UI_GREEN=""
UI_YELLOW=""
UI_RED=""
UI_MAGENTA=""
UI_ERR_RESET=""
UI_ERR_YELLOW=""
UI_ERR_RED=""
UI_OK="[ok]"
UI_ARROW=">"
UI_DASH="-"
UI_HLINE="-"
UI_VLINE="|"
UI_TL="+"
UI_TR="+"
UI_BL="+"
UI_BR="+"

DETAIL_OUTPUT="${DETAIL_OUTPUT:-0}"
GIT_HOOK_STATUS=""
NEXT_GITLEAKS_MISSING=0
NEXT_CURSOR_SELECTED=0
NEXT_CURSOR_CLIPBOARD_OK=0
NEXT_CURSOR_IGNORE_UPDATED=0
DEPLOY_SUMMARY_ROWS=()
CUR_RULES_NEW=0
CUR_RULES_UPD=0
CUR_RULES_OK=0
CUR_RULES_PRUNE=0
CUR_RULES_BAK=0
CUR_SKILLS_NEW=0
CUR_SKILLS_UPD=0
CUR_SKILLS_OK=0
CUR_SKILLS_PRUNE=0
CUR_SKILLS_BAK=0
CUR_HOOK_STATUS=""

init_ui_style() {
  UI_RICH=0
  UI_STDERR_RICH=0
  if [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != "dumb" ]; then
    if [ -t 1 ]; then
      UI_RICH=1
    fi
    if [ -t 2 ]; then
      UI_STDERR_RICH=1
    fi
  fi

  if [ "$UI_RICH" -eq 1 ]; then
    UI_RESET=$'\033[0m'
    UI_BOLD=$'\033[1m'
    UI_DIM=$'\033[2m'
    UI_CYAN=$'\033[36m'
    UI_GREEN=$'\033[32m'
    UI_YELLOW=$'\033[33m'
    UI_RED=$'\033[31m'
    UI_MAGENTA=$'\033[35m'
    UI_OK="$(printf '\342\234\223')"
    UI_ARROW="$(printf '\342\226\270')"
    UI_DASH="$(printf '\342\200\224')"
    UI_HLINE="$(printf '\342\224\200')"
    UI_VLINE="$(printf '\342\224\202')"
    UI_TL="$(printf '\342\225\255')"
    UI_TR="$(printf '\342\225\256')"
    UI_BL="$(printf '\342\225\260')"
    UI_BR="$(printf '\342\225\257')"
  else
    UI_RESET=""
    UI_BOLD=""
    UI_DIM=""
    UI_CYAN=""
    UI_GREEN=""
    UI_YELLOW=""
    UI_RED=""
    UI_MAGENTA=""
    UI_OK="[ok]"
    UI_ARROW=">"
    UI_DASH="-"
    UI_HLINE="-"
    UI_VLINE="|"
    UI_TL="+"
    UI_TR="+"
    UI_BL="+"
    UI_BR="+"
  fi

  if [ "$UI_STDERR_RICH" -eq 1 ]; then
    UI_ERR_RESET=$'\033[0m'
    UI_ERR_YELLOW=$'\033[33m'
    UI_ERR_RED=$'\033[31m'
  else
    UI_ERR_RESET=""
    UI_ERR_YELLOW=""
    UI_ERR_RED=""
  fi
}

ui_shorten_path() {
  local p="$1"
  if [ -n "${HOME:-}" ]; then
    local h="${HOME%/}"
    if [ "$p" = "$h" ]; then
      printf '~\n'
      return 0
    fi
    case "$p" in
      "$h"/*)
        printf '~/%s\n' "${p#"$h"/}"
        return 0
        ;;
    esac
  fi
  printf '%s\n' "$p"
}

ui_repeat_char() {
  local ch="$1" count="$2" out="" i=0
  while [ "$i" -lt "$count" ]; do
    out="${out}${ch}"
    i=$((i + 1))
  done
  printf '%s' "$out"
}

ui_err() {
  printf '%sError:%s %s\n' "$UI_ERR_RED" "$UI_ERR_RESET" "$1" >&2
}

ui_warn() {
  printf '%sWarning:%s %s\n' "$UI_ERR_YELLOW" "$UI_ERR_RESET" "$1" >&2
}

ui_step_header() {
  local cur="$1" total="$2" title="$3" hint="${4:-}"
  if [ "$UI_RICH" -eq 1 ]; then
    if [ -n "$hint" ]; then
      printf '%s%s[Step %s/%s]%s %s%s%s  %s%s%s\n' \
        "$UI_BOLD" "$UI_CYAN" "$cur" "$total" "$UI_RESET" \
        "$UI_BOLD" "$title" "$UI_RESET" \
        "$UI_DIM" "$hint" "$UI_RESET"
    else
      printf '%s%s[Step %s/%s]%s %s%s%s\n' \
        "$UI_BOLD" "$UI_CYAN" "$cur" "$total" "$UI_RESET" \
        "$UI_BOLD" "$title" "$UI_RESET"
    fi
  else
    if [ -n "$hint" ]; then
      printf '[Step %s/%s] %s  %s\n' "$cur" "$total" "$title" "$hint"
    else
      printf '[Step %s/%s] %s\n' "$cur" "$total" "$title"
    fi
  fi
}

ui_confirm() {
  if [ "$UI_RICH" -eq 1 ]; then
    printf '  %s%s%s %s\n' "$UI_GREEN" "$UI_OK" "$UI_RESET" "$1"
  else
    printf '  %s %s\n' "$UI_OK" "$1"
  fi
}

ui_banner() {
  local home_path="$1" budget="$2" threshold="$3" trigger="$4"
  local subtitle="Model-agnostic rules, skills & guards across IDEs"
  local line1_ascii="agent-trunk  -  ${subtitle}"
  local line2="Home: ${home_path}  |  Budget: ${budget}  |  Backlog: >=${threshold} (${trigger})"
  local l1_len="${#line1_ascii}" l2_len="${#line2}"
  local inner_w=70
  if [ $((l1_len + 4)) -gt "$inner_w" ]; then inner_w=$((l1_len + 4)); fi
  if [ $((l2_len + 4)) -gt "$inner_w" ]; then inner_w=$((l2_len + 4)); fi
  local pad1=$((inner_w - l1_len - 2))
  local pad2=$((inner_w - l2_len - 2))
  local hbar sp1 sp2
  hbar="$(ui_repeat_char "$UI_HLINE" "$inner_w")"
  sp1="$(ui_repeat_char " " "$pad1")"
  sp2="$(ui_repeat_char " " "$pad2")"
  if [ "$UI_RICH" -eq 1 ]; then
    printf '%s%s%s%s%s\n' "$UI_CYAN" "$UI_TL" "$hbar" "$UI_TR" "$UI_RESET"
    printf '%s%s%s  %s%sagent-trunk%s  %s  %s%s%s%s%s\n' \
      "$UI_CYAN" "$UI_VLINE" "$UI_RESET" "$UI_BOLD" "$UI_CYAN" "$UI_RESET" "$UI_DASH" "$subtitle" "$sp1" "$UI_CYAN" "$UI_VLINE" "$UI_RESET"
    printf '%s%s%s  %s%s%s%s%s%s%s\n' \
      "$UI_CYAN" "$UI_VLINE" "$UI_RESET" "$UI_DIM" "$line2" "$UI_RESET" "$sp2" "$UI_CYAN" "$UI_VLINE" "$UI_RESET"
    printf '%s%s%s%s%s\n' "$UI_CYAN" "$UI_BL" "$hbar" "$UI_BR" "$UI_RESET"
  else
    printf '%s%s%s\n' "$UI_TL" "$hbar" "$UI_TR"
    printf '%s  %s%s%s\n' "$UI_VLINE" "$line1_ascii" "$sp1" "$UI_VLINE"
    printf '%s  %s%s%s\n' "$UI_VLINE" "$line2" "$sp2" "$UI_VLINE"
    printf '%s%s%s\n' "$UI_BL" "$hbar" "$UI_BR"
  fi
}

reset_deploy_stats() {
  CUR_RULES_NEW=0
  CUR_RULES_UPD=0
  CUR_RULES_OK=0
  CUR_RULES_PRUNE=0
  CUR_RULES_BAK=0
  CUR_SKILLS_NEW=0
  CUR_SKILLS_UPD=0
  CUR_SKILLS_OK=0
  CUR_SKILLS_PRUNE=0
  CUR_SKILLS_BAK=0
  CUR_HOOK_STATUS=""
}

format_change_counts() {
  local c_new="${1:-0}" c_upd="${2:-0}" c_ok="${3:-0}" c_prune="${4:-0}" c_bak="${5:-0}"
  local out=""
  if [ "$c_new" -gt 0 ]; then out="${out:+${out} }+${c_new}"; fi
  if [ "$c_upd" -gt 0 ]; then out="${out:+${out} }~${c_upd}"; fi
  if [ "$c_ok" -gt 0 ]; then out="${out:+${out} }=${c_ok}"; fi
  if [ "$c_prune" -gt 0 ]; then out="${out:+${out} }-${c_prune}"; fi
  if [ "$c_bak" -gt 0 ]; then out="${out:+${out} }!${c_bak}"; fi
  if [ -z "$out" ]; then
    printf '%s' "-"
  else
    printf '%s' "$out"
  fi
}

expand_tilde() {
  local raw="$1"
  case "$raw" in
    "~") printf '%s\n' "$HOME" ;;
    "~/"*) printf '%s\n' "$HOME/${raw#"~/"}" ;;
    *) printf '%s\n' "$raw" ;;
  esac
}

normalize_path() {
  local raw="$1"
  raw="$(expand_tilde "$raw")"
  while [ "$raw" != "/" ] && [ "${raw%/}" != "$raw" ]; do
    raw="${raw%/}"
  done
  if [ -d "$raw" ]; then
    (cd "$raw" && pwd -P)
  else
    local parent base
    parent="$(dirname "$raw")"
    base="$(basename "$raw")"
    if [ -d "$parent" ]; then
      parent="$(cd "$parent" && pwd -P)"
      if [ "$parent" = "/" ]; then
        printf '/%s\n' "$base"
      else
        printf '%s/%s\n' "$parent" "$base"
      fi
    else
      printf '%s\n' "$raw"
    fi
  fi
}

# 衝突しないバックアップパスを返す（同秒衝突時は _1, _2, ... を採番する）。
make_backup_path() {
  local base="$1"
  local ext="${2:-}"
  local candidate="${base}${ext}"
  local n=1
  while [ -e "$candidate" ] || [ -L "$candidate" ]; do
    candidate="${base}_${n}${ext}"
    n=$((n + 1))
  done
  printf '%s\n' "$candidate"
}

target_is_selected() {
  local want="$1" t
  if [ "${#SELECTED_TARGETS[@]}" -gt 0 ]; then
    for t in "${SELECTED_TARGETS[@]}"; do
      if [ "$t" = "$want" ]; then
        return 0
      fi
    done
  fi
  return 1
}

get_target_catalog_path() {
  local base_root="${REPO_ROOT:-}"
  if [ -z "$base_root" ]; then
    base_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
  fi
  printf '%s/scripts/targets/targets.tsv\n' "$base_root"
}

read_target_catalog_rows() {
  local catalog_path="${1:-$(get_target_catalog_path)}"
  if [ ! -f "$catalog_path" ]; then
    ui_err "target catalog not found: $catalog_path"
    return 1
  fi
  awk -F '\t' '
    function is_safe_rel(p) {
      if (p == "" || p == "-" || substr(p, 1, 1) == "/" || substr(p, length(p), 1) == "/" || index(p, "\\") > 0 || index(p, "//") > 0) return 0
      if (p == "." || p == ".." || index("/" p "/", "/../") > 0 || index("/" p "/", "/./") > 0) return 0
      return 1
    }
    function is_safe_cfg(p) {
      if (substr(p, 1, 5) == "@xdg/") return is_safe_rel(substr(p, 6))
      if (substr(p, 1, 1) == "@") return 0
      return is_safe_rel(p)
    }
    BEGIN { rows = 0; err = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*$/ || line ~ /^[[:space:]]*#/) next
      if (line ~ /^id\tdisplay_name\t/) next
      n = split(line, f, "\t")
      if (n != 10) {
        printf "Error: invalid column count in targets.tsv (got %d, expected 10): %s\n", n, line > "/dev/stderr"
        err = 1
        exit 1
      }
      id = f[1]; disp = f[2]; cfg = f[3]; sk = f[4]; rmode = f[5]; rpath = f[6]
      sp = f[7]; sa = f[8]; tdir = f[9]; phook = f[10]
      if (id !~ /^[a-z][a-z0-9_-]*$/ || id == "all") {
        printf "Error: invalid target id in targets.tsv: %s\n", id > "/dev/stderr"
        err = 1; exit 1
      }
      if (seen[id]++) {
        printf "Error: duplicate target id in targets.tsv: %s\n", id > "/dev/stderr"
        err = 1; exit 1
      }
      if (disp == "" || !is_safe_cfg(cfg) || !is_safe_rel(sk)) {
        printf "Error: invalid display_name or path in targets.tsv (id=%s)\n", id > "/dev/stderr"
        err = 1; exit 1
      }
      if (rmode != "dir" && rmode != "managed-file" && rmode != "manual") {
        printf "Error: invalid rules_mode in targets.tsv (id=%s): %s\n", id, rmode > "/dev/stderr"
        err = 1; exit 1
      }
      if (rmode == "manual") {
        if (rpath != "-") {
          printf "Error: rules_rel_path must be - when rules_mode=manual (id=%s)\n", id > "/dev/stderr"
          err = 1; exit 1
        }
      } else if (!is_safe_rel(rpath)) {
        printf "Error: invalid rules_rel_path in targets.tsv (id=%s): %s\n", id, rpath > "/dev/stderr"
        err = 1; exit 1
      }
      if ((sp != "0" && sp != "1") || (sa != "0" && sa != "1")) {
        printf "Error: boolean flags must be 0 or 1 in targets.tsv (id=%s)\n", id > "/dev/stderr"
        err = 1; exit 1
      }
      if (tdir != "-" && tdir !~ /^[a-z][a-z0-9_-]*$/) {
        printf "Error: invalid template_dir in targets.tsv (id=%s): %s\n", id, tdir > "/dev/stderr"
        err = 1; exit 1
      }
      if (phook != "-" && phook !~ /^[a-z][a-z0-9_-]*$/) {
        printf "Error: invalid post_hook in targets.tsv (id=%s): %s\n", id, phook > "/dev/stderr"
        err = 1; exit 1
      }
      print line
      rows++
    }
    END {
      if (err) exit 1
      if (rows == 0) {
        print "Error: no targets defined in targets.tsv." > "/dev/stderr"
        exit 1
      }
    }
  ' "$catalog_path"
}

resolve_target_config_dir() {
  local cfg_rel="$1"
  local home_dir="${2:-${HOME:-}}"
  local sub="" xdg_raw="" base=""
  case "$cfg_rel" in
    @xdg/*)
      sub="${cfg_rel#@xdg/}"
      xdg_raw="${XDG_CONFIG_HOME:-}"
      case "$xdg_raw" in
        /*)
          case "$xdg_raw" in
            *$'\n'*|*$'\r'*) base="${home_dir%/}/.config" ;;
            *)
              base="${xdg_raw%/}"
              [ -z "$base" ] && base="/"
              ;;
          esac
          ;;
        *)
          base="${home_dir%/}/.config"
          ;;
      esac
      if [ "$base" = "/" ]; then
        printf '/%s\n' "$sub"
      else
        printf '%s/%s\n' "$base" "$sub"
      fi
      ;;
    *)
      printf '%s/%s\n' "${home_dir%/}" "$cfg_rel"
      ;;
  esac
}

list_target_ids() {
  local catalog_path="${1:-$(get_target_catalog_path)}"
  local rows
  rows="$(read_target_catalog_rows "$catalog_path")" || return 1
  printf '%s\n' "$rows" | awk -F '\t' '{ print $1 }'
}

get_default_target_id() {
  local catalog_path="${1:-$(get_target_catalog_path)}"
  local rows
  rows="$(read_target_catalog_rows "$catalog_path")" || return 1
  printf '%s\n' "$rows" | awk -F '\t' 'NR == 1 { print $1; exit }'
}

_append_unique_target() {
  local name="$1" existing
  if [ "${#SELECTED_TARGETS[@]}" -gt 0 ]; then
    for existing in "${SELECTED_TARGETS[@]}"; do
      [ "$existing" = "$name" ] && return 0
    done
  fi
  SELECTED_TARGETS+=("$name")
}

_normalize_selected_targets() {
  local all_ids=() id
  while IFS= read -r id; do
    [ -n "$id" ] && all_ids+=("$id")
  done < <(list_target_ids)

  local ordered=() existing
  for id in "${all_ids[@]}"; do
    if [ "${#SELECTED_TARGETS[@]}" -gt 0 ]; then
      for existing in "${SELECTED_TARGETS[@]}"; do
        if [ "$existing" = "$id" ]; then
          ordered+=("$id")
          break
        fi
      done
    fi
  done
  SELECTED_TARGETS=()
  if [ "${#ordered[@]}" -gt 0 ]; then
    SELECTED_TARGETS=("${ordered[@]}")
  fi
}

# Parse ASCII digits as a bounded positive integer (<= 9 significant digits) to prevent 64-bit arithmetic wrap-around.
_parse_bounded_pos_int() {
  local raw="$1"
  case "$raw" in
    *[!0-9]*|"") return 1 ;;
  esac
  local stripped="$raw"
  while [ "${#stripped}" -gt 1 ] && [ "${stripped#0}" != "$stripped" ]; do
    stripped="${stripped#0}"
  done
  if [ "${#stripped}" -gt 9 ] || [ "$stripped" = "0" ]; then
    return 1
  fi
  printf '%s\n' "$stripped"
}

_fail_parse_target() {
  local soft_error="$1" msg="$2"
  ui_err "$msg"
  if [ "$soft_error" -eq 1 ]; then
    return 1
  fi
  exit 1
}

_parse_target_value() {
  local allow_numbers="$1" raw="$2" soft_error="${3:-0}"
  local all_ids=() id valid_label=""
  while IFS= read -r id; do
    [ -n "$id" ] && all_ids+=("$id")
  done < <(list_target_ids)
  for id in "${all_ids[@]}"; do
    if [ -n "$valid_label" ]; then
      valid_label="$valid_label, $id"
    else
      valid_label="$id"
    fi
  done
  valid_label="$valid_label, all"

  case "$raw" in
    *$'\n'*)
      _fail_parse_target "$soft_error" "unknown target: '$raw' (expected: $valid_label)"
      return $?
      ;;
  esac

  local trimmed_raw="$raw"
  trimmed_raw="${trimmed_raw#"${trimmed_raw%%[![:space:]]*}"}"
  trimmed_raw="${trimmed_raw%"${trimmed_raw##*[![:space:]]}"}"
  if [ -z "$trimmed_raw" ]; then
    _fail_parse_target "$soft_error" "--target requires a valid target ($valid_label)."
    return $?
  fi

  # Reject trailing delimiters (e.g. "antigravity," or "antigravity;") as empty tokens.
  case "$raw" in
    *","|*";")
      _fail_parse_target "$soft_error" "empty target entry in: $raw"
      return $?
      ;;
  esac

  local item items=()
  local IFS=',;'
  read -r -a items <<< "$raw"

  local total_targets="${#all_ids[@]}"
  local all_num=$((total_targets + 1))
  local parsed_targets=()

  for item in "${items[@]}"; do
    item="${item#"${item%%[![:space:]]*}"}"
    item="${item%"${item##*[![:space:]]}"}"
    if [ -z "$item" ]; then
      _fail_parse_target "$soft_error" "empty target entry in: $raw"
      return $?
    fi
    item="$(printf '%s' "$item" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
    if [ "$item" = "all" ]; then
      for id in "${all_ids[@]}"; do
        parsed_targets+=("$id")
      done
      continue
    fi

    local matched=0
    for id in "${all_ids[@]}"; do
      if [ "$item" = "$id" ]; then
        parsed_targets+=("$id")
        matched=1
        break
      fi
    done
    if [ "$matched" -eq 1 ]; then
      continue
    fi

    if [ "$allow_numbers" -eq 1 ]; then
      if [ "$item" = "a" ]; then
        for id in "${all_ids[@]}"; do
          parsed_targets+=("$id")
        done
        matched=1
      elif [ "$item" = "d" ] || [ "$item" = "detected" ]; then
        if [ "${#_WIZ_DETECTED_IDS[@]}" -eq 0 ]; then
          _fail_parse_target "$soft_error" "no local targets were detected; choose numbers (1-${total_targets}), target names, or 'a' for all."
          return $?
        fi
        for id in "${_WIZ_DETECTED_IDS[@]}"; do
          parsed_targets+=("$id")
        done
        matched=1
      else
        case "$item" in
          [0-9]*-[0-9]*)
            local lo="${item%%-*}" hi="${item#*-}" lo_n="" hi_n=""
            if lo_n="$(_parse_bounded_pos_int "$lo")" && hi_n="$(_parse_bounded_pos_int "$hi")"; then
              if [ "$lo_n" -ge 1 ] && [ "$hi_n" -le "$total_targets" ] && [ "$lo_n" -le "$hi_n" ]; then
                local r_idx="$lo_n"
                while [ "$r_idx" -le "$hi_n" ]; do
                  parsed_targets+=("${all_ids[$((r_idx - 1))]}")
                  r_idx=$((r_idx + 1))
                done
                matched=1
              fi
            fi
            ;;
          *[!0-9]*|"") ;;
          *)
            local num_n=""
            if num_n="$(_parse_bounded_pos_int "$item")"; then
              if [ "$num_n" -ge 1 ] && [ "$num_n" -le "$total_targets" ]; then
                parsed_targets+=("${all_ids[$((num_n - 1))]}")
                matched=1
              elif [ "$num_n" -eq "$all_num" ]; then
                for id in "${all_ids[@]}"; do
                  parsed_targets+=("$id")
                done
                matched=1
              fi
            fi
            ;;
        esac
      fi
    fi

    if [ "$matched" -eq 0 ]; then
      if [ "$allow_numbers" -eq 1 ]; then
        _fail_parse_target "$soft_error" "unknown target selection: '$item' (use 1-${total_targets}, ranges like 1-3, target names, 'd' for detected, or 'a' for all)"
      else
        _fail_parse_target "$soft_error" "unknown target: '$item' (expected: $valid_label)"
      fi
      return $?
    fi
  done

  for id in "${parsed_targets[@]}"; do
    _append_unique_target "$id"
  done
  _normalize_selected_targets
  return 0
}

load_target_spec() {
  local want="${1-}" catalog_path="${2:-$(get_target_catalog_path)}"
  TARGET_SPEC_ID=""
  TARGET_SPEC_DISPLAY_NAME=""
  TARGET_SPEC_CONFIG_REL_DIR=""
  TARGET_SPEC_SKILLS_REL_DIR=""
  TARGET_SPEC_RULES_MODE=""
  TARGET_SPEC_RULES_REL_PATH=""
  TARGET_SPEC_SUPPORTS_PRESETS="0"
  TARGET_SPEC_SUPPORTS_ALSO_SKILLS="0"
  TARGET_SPEC_TEMPLATE_DIR=""
  TARGET_SPEC_POST_HOOK=""
  [ -n "$want" ] || return 1

  local rows matched
  rows="$(read_target_catalog_rows "$catalog_path")" || return 2
  matched="$(printf '%s\n' "$rows" | awk -F '\t' -v id="$want" '$1 == id { print; exit }')"
  [ -n "$matched" ] || return 1

  local _rpath _tdir _phook
  IFS=$'\t' read -r \
    TARGET_SPEC_ID \
    TARGET_SPEC_DISPLAY_NAME \
    TARGET_SPEC_CONFIG_REL_DIR \
    TARGET_SPEC_SKILLS_REL_DIR \
    TARGET_SPEC_RULES_MODE \
    _rpath \
    TARGET_SPEC_SUPPORTS_PRESETS \
    TARGET_SPEC_SUPPORTS_ALSO_SKILLS \
    _tdir \
    _phook <<< "$matched"

  [ "$_rpath" = "-" ] && _rpath=""
  [ "$_tdir" = "-" ] && _tdir=""
  [ "$_phook" = "-" ] && _phook=""
  TARGET_SPEC_RULES_REL_PATH="$_rpath"
  TARGET_SPEC_TEMPLATE_DIR="$_tdir"
  TARGET_SPEC_POST_HOOK="$_phook"
  return 0
}

target_supports_managed_rules() {
  local want="${1-}"
  [ -n "$want" ] || return 1
  local rc=0
  load_target_spec "$want" || rc=$?
  [ "$rc" -eq 0 ] && [ "$TARGET_SPEC_SUPPORTS_PRESETS" = "1" ]
}

any_selected_target_supports_managed_rules() {
  local t
  if [ "${#SELECTED_TARGETS[@]}" -gt 0 ]; then
    for t in "${SELECTED_TARGETS[@]}"; do
      if target_supports_managed_rules "$t"; then
        return 0
      fi
    done
  fi
  return 1
}

# Returns: 0 = forbidden, 1 = allowed (catalog read succeeded), 2 = catalog error (caller must fail closed).
_is_target_forbidden_path() {
  local cand="$1" mode="${2:-all}"
  local rows base_root="${REPO_ROOT:-}"
  if [ -z "$base_root" ]; then
    base_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
  fi
  rows="$(read_target_catalog_rows)" || return 2
  local _id _disp _cfg _sk _rm _rp _sp _sa _td _ph norm_cfg norm_td _cfg_cand
  while IFS=$'\t' read -r _id _disp _cfg _sk _rm _rp _sp _sa _td _ph; do
    if [ -n "${HOME:-}" ]; then
      local _cfg_cands=()
      _cfg_cands+=("$(resolve_target_config_dir "$_cfg" "$HOME")")
      case "$_cfg" in
        @xdg/*) _cfg_cands+=("${HOME%/}/.config/${_cfg#@xdg/}") ;;
      esac
      for _cfg_cand in "${_cfg_cands[@]}"; do
        norm_cfg="$(normalize_path "$_cfg_cand")"
        if [ "$mode" = "home_sub" ]; then
          if [ "$cand" = "$norm_cfg" ] || [[ "$cand" == "$norm_cfg"/* ]]; then
            return 0
          fi
        else
          if [ "$cand" = "$norm_cfg" ] || [ "$cand" = "$norm_cfg/$_sk" ]; then
            return 0
          fi
          if [ "$_rm" = "dir" ] && [ "$_rp" != "-" ] && [ "$cand" = "$norm_cfg/$_rp" ]; then
            return 0
          fi
        fi
      done
    fi
    if [ "$mode" != "home_sub" ] && [ "$_td" != "-" ]; then
      norm_td="$(normalize_path "$base_root/templates/$_td")"
      if [ "$cand" = "$norm_td" ] || [ "$cand" = "$norm_td/hooks" ]; then
        return 0
      fi
    fi
  done <<< "$rows"
  return 1
}

# Normalize a path lexically (collapse // and strip trailing /) without dereferencing symlinks.
_lexical_norm_path() {
  local p="$1"
  while [[ "$p" == *"//"* ]]; do
    p="${p//\/\//\/}"
  done
  if [ "$p" != "/" ]; then
    p="${p%/}"
  fi
  printf '%s\n' "$p"
}

# Detect local status of a catalog target without hardcoding target IDs:
#   "synced"   - <config_dir>/.agent-trunk-manifest.json exists
#   "detected" - config_dir exists (excluding child target subdirs) or CLI binary found on PATH
#   ""         - not detected
detect_target_status() {
  local want="$1" catalog_path="${2:-$(get_target_catalog_path)}"
  [ -n "$want" ] || return 0
  local rows
  rows="$(read_target_catalog_rows "$catalog_path")" || return 0

  local all_ids=() all_cfgs=()
  local _id _disp _cfg _sk _rm _rp _sp _sa _td _ph _resolved _want_cfg=""
  while IFS=$'\t' read -r _id _disp _cfg _sk _rm _rp _sp _sa _td _ph; do
    [ -n "$_id" ] || continue
    _resolved="$(resolve_target_config_dir "$_cfg" "${HOME:-}")"
    _resolved="$(_lexical_norm_path "$_resolved")"
    all_ids+=("$_id")
    all_cfgs+=("$_resolved")
    if [ "$_id" = "$want" ]; then
      _want_cfg="$_resolved"
    fi
  done <<< "$rows"

  [ -n "$_want_cfg" ] || return 0

  if [ -f "$_want_cfg/.agent-trunk-manifest.json" ]; then
    printf 'synced\n'
    return 0
  fi

  local child_cfgs=() i=0
  while [ "$i" -lt "${#all_ids[@]}" ]; do
    if [ "${all_ids[$i]}" != "$want" ]; then
      case "${all_cfgs[$i]}" in
        "$_want_cfg"/*)
          child_cfgs+=("${all_cfgs[$i]}")
          ;;
      esac
    fi
    i=$((i + 1))
  done

  if [ -d "$_want_cfg" ]; then
    if [ "${#child_cfgs[@]}" -eq 0 ]; then
      printf 'detected\n'
      return 0
    fi
    local entry norm_entry is_child_path c_cfg
    for entry in "$_want_cfg"/* "$_want_cfg"/.[!.]* "$_want_cfg"/..?*; do
      [ -e "$entry" ] || [ -L "$entry" ] || continue
      norm_entry="$(_lexical_norm_path "$entry")"
      is_child_path=0
      for c_cfg in "${child_cfgs[@]}"; do
        if [ "$norm_entry" = "$c_cfg" ] || [[ "$c_cfg" == "$norm_entry"/* ]]; then
          is_child_path=1
          break
        fi
      done
      if [ "$is_child_path" -eq 0 ]; then
        printf 'detected\n'
        return 0
      fi
    done
  fi

  if type -P "$want" >/dev/null 2>&1; then
    printf 'detected\n'
    return 0
  fi
}

get_agent_trunk_home() {
  local raw="" from_env=0
  if [ "$#" -ge 1 ]; then
    raw="$1"
    from_env=1
  elif [ "${AGENT_TRUNK_HOME+x}" = "x" ]; then
    raw="$AGENT_TRUNK_HOME"
    from_env=1
  else
    if [ -z "${HOME:-}" ]; then
      ui_err "HOME is unset; specify AGENT_TRUNK_HOME as an absolute path."
      return 1
    fi
    raw="${HOME%/}/.agent-trunk"
  fi

  case "$raw" in
    *$'\n'*|*$'\r'*)
      ui_err "AGENT_TRUNK_HOME must not contain newline characters."
      return 1
      ;;
  esac

  local trimmed="$raw"
  trimmed="${trimmed#"${trimmed%%[![:space:]]*}"}"
  trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
  if [ -z "$trimmed" ]; then
    ui_err "AGENT_TRUNK_HOME must not be empty or whitespace."
    return 1
  fi
  if [ "$from_env" -eq 1 ] && [ "$trimmed" != "$raw" ]; then
    ui_err "AGENT_TRUNK_HOME must not have leading or trailing whitespace: '$raw'"
    return 1
  fi

  case "$raw" in
    /*) ;;
    *)
      ui_err "AGENT_TRUNK_HOME must be an absolute path: $raw"
      return 1
      ;;
  esac

  if [[ "/$raw/" == */../* ]] || [[ "/$raw/" == */./* ]]; then
    ui_err "AGENT_TRUNK_HOME must not contain '.' or '..' path segments: $raw"
    return 1
  fi

  local stripped="$raw"
  while [ "$stripped" != "/" ] && [ "${stripped%/}" != "$stripped" ]; do
    stripped="${stripped%/}"
  done
  if [ "$stripped" = "/" ]; then
    ui_err "AGENT_TRUNK_HOME must not be the filesystem root '/'."
    return 1
  fi

  if [ -L "$stripped" ]; then
    ui_err "AGENT_TRUNK_HOME must not be a symbolic link: $stripped"
    return 1
  fi
  if [ -e "$stripped" ] && [ ! -d "$stripped" ]; then
    ui_err "AGENT_TRUNK_HOME must not be an existing regular file: $stripped"
    return 1
  fi

  local norm_cand
  norm_cand="$(normalize_path "$stripped")"
  if [ "$norm_cand" = "/" ]; then
    ui_err "AGENT_TRUNK_HOME must not be the filesystem root '/'."
    return 1
  fi

  if [ -n "${HOME:-}" ]; then
    local norm_home norm_git_hooks _forb_rc=0
    norm_home="$(normalize_path "$HOME")"
    norm_git_hooks="$(normalize_path "$HOME/.git-hooks")"
    _is_target_forbidden_path "$norm_cand" "home_sub" || _forb_rc=$?
    if [ "$_forb_rc" -eq 2 ]; then
      return 1
    fi
    if [ "$norm_cand" = "$norm_home" ] \
       || [ "$norm_cand" = "$norm_git_hooks" ] || [[ "$norm_cand" == "$norm_git_hooks"/* ]] \
       || [ "$_forb_rc" -eq 0 ]; then
      ui_err "AGENT_TRUNK_HOME must not point to a forbidden path: $norm_cand"
      return 1
    fi
  fi

  if [ -n "${REPO_ROOT:-}" ]; then
    local norm_repo
    norm_repo="$(normalize_path "$REPO_ROOT")"
    if [ "$norm_cand" = "$norm_repo" ] || [[ "$norm_cand" == "$norm_repo"/* ]]; then
      ui_err "AGENT_TRUNK_HOME must not point inside repository root: $norm_cand"
      return 1
    fi
  fi

  printf '%s\n' "$norm_cand"
}

resolve_extra_dirs() {
  if [ "${#EXTRA_DIRS[@]}" -eq 0 ] && [ -n "${AGENT_TRUNK_EXTRA_DIR:-}" ]; then
    local _env_extra_dirs=() _d
    IFS=':' read -r -a _env_extra_dirs <<< "$AGENT_TRUNK_EXTRA_DIR"
    for _d in "${_env_extra_dirs[@]}"; do
      [ -n "$_d" ] && EXTRA_DIRS+=("$_d")
    done
  fi

  local norm_trunk_home=""
  if [ -n "${TRUNK_HOME_DIR:-}" ]; then
    norm_trunk_home="$(normalize_path "$TRUNK_HOME_DIR")"
  fi

  RESOLVED_EXTRA_DIRS=()
  if [ "${#EXTRA_DIRS[@]}" -eq 0 ]; then
    return 0
  fi

  local raw_dir expanded_dir abs_dir _forb_rc
  for raw_dir in "${EXTRA_DIRS[@]}"; do
    expanded_dir="$(expand_tilde "$raw_dir")"
    if [ ! -d "$expanded_dir" ]; then
      ui_err "--extra-dir directory does not exist: $raw_dir"
      exit 1
    fi
    abs_dir="$(cd "$expanded_dir" && pwd -P)"
    case "$abs_dir" in
      "$REPO_ROOT"|\
      "$GENERIC_DIR"|"$GENERIC_DIR/rules"|"$GENERIC_DIR/skills"|"$GENERIC_DIR/presets")
        ui_err "--extra-dir cannot point to the repository or a managed target directory: $abs_dir"
        exit 1
        ;;
    esac
    _forb_rc=0
    _is_target_forbidden_path "$abs_dir" "all" || _forb_rc=$?
    if [ "$_forb_rc" -eq 2 ]; then
      exit 1
    fi
    if [ "$_forb_rc" -eq 0 ]; then
      ui_err "--extra-dir cannot point to the repository or a managed target directory: $abs_dir"
      exit 1
    fi
    if [ -n "$norm_trunk_home" ]; then
      if [ "$abs_dir" = "$norm_trunk_home" ] \
         || [[ "$abs_dir" == "$norm_trunk_home"/* ]] \
         || [[ "$norm_trunk_home" == "$abs_dir"/* ]]; then
        ui_err "--extra-dir must not overlap with common home ($norm_trunk_home): $abs_dir"
        exit 1
      fi
    fi

    local has_relevant=0
    if any_selected_target_supports_managed_rules; then
      if [ -d "$abs_dir/rules" ] || [ -d "$abs_dir/skills" ] || [ -d "$abs_dir/presets" ]; then
        has_relevant=1
      fi
    elif [ -d "$abs_dir/skills" ]; then
      has_relevant=1
    fi
    if [ "$has_relevant" -eq 0 ]; then
      if any_selected_target_supports_managed_rules && [ "${#SELECTED_TARGETS[@]}" -eq 1 ]; then
        ui_warn "no rules/, skills/, or presets/ directory found in --extra-dir: $abs_dir"
      elif ! any_selected_target_supports_managed_rules; then
        ui_warn "no skills/ directory found in --extra-dir: $abs_dir"
      else
        ui_warn "no overlay subdirectories found in --extra-dir: $abs_dir"
      fi
    fi

    RESOLVED_EXTRA_DIRS+=("$abs_dir")
  done
}

resolve_also_skills_dir() {
  RESOLVED_ALSO_SKILLS_DIR=""
  [ -n "${ALSO_SKILLS_DIR:-}" ] || return 0

  local expanded_also norm_also norm_repo norm_trunk_home="" _forb_rc=0
  expanded_also="$(expand_tilde "$ALSO_SKILLS_DIR")"
  if [ -L "$expanded_also" ]; then
    ui_err "--also-link-skills must not be a symbolic link: $ALSO_SKILLS_DIR"
    exit 1
  fi
  if [ -e "$expanded_also" ] && [ ! -d "$expanded_also" ]; then
    ui_err "--also-link-skills must not be a regular file: $ALSO_SKILLS_DIR"
    exit 1
  fi

  norm_also="$(normalize_path "$expanded_also")"
  norm_repo="$(normalize_path "$REPO_ROOT")"
  if [ -n "${TRUNK_HOME_DIR:-}" ]; then
    norm_trunk_home="$(normalize_path "$TRUNK_HOME_DIR")"
  fi

  if [ "$norm_also" = "$norm_repo" ] || [[ "$norm_also" == "$norm_repo"/* ]]; then
    ui_err "--also-link-skills cannot point to the repository or a standard config directory: $norm_also"
    exit 1
  fi

  if [ -n "$norm_trunk_home" ]; then
    if [ "$norm_also" = "$norm_trunk_home" ] || [[ "$norm_also" == "$norm_trunk_home"/* ]]; then
      ui_err "--also-link-skills cannot point to the repository or a standard config directory: $norm_also"
      exit 1
    fi
  fi

  case "$norm_also" in
    "$GENERIC_DIR"|"$GENERIC_DIR/skills"|"$GENERIC_DIR/rules"|"$GENERIC_DIR/presets")
      ui_err "--also-link-skills cannot point to the repository or a standard config directory: $norm_also"
      exit 1
      ;;
  esac
  _is_target_forbidden_path "$norm_also" "all" || _forb_rc=$?
  if [ "$_forb_rc" -eq 2 ]; then
    exit 1
  fi
  if [ "$_forb_rc" -eq 0 ]; then
    ui_err "--also-link-skills cannot point to the repository or a standard config directory: $norm_also"
    exit 1
  fi

  if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
    local _ex
    for _ex in "${RESOLVED_EXTRA_DIRS[@]}"; do
      case "$norm_also" in
        "$_ex"|"$_ex/skills"|"$_ex/rules"|"$_ex/presets")
          ui_err "--also-link-skills cannot point inside --extra-dir: $norm_also"
          exit 1
          ;;
      esac
    done
  fi

  RESOLVED_ALSO_SKILLS_DIR="$expanded_also"
}

json_escape_bash() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  printf '%s' "$s"
}

write_json_array_bash() {
  local file="$1" dedup="$2"
  local first=1 line
  if [ "$dedup" = "1" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      if [ "$first" -eq 0 ]; then printf ',\n'; fi
      printf '    "%s"' "$(json_escape_bash "$line")"
      first=0
    done < <(LC_ALL=C sort -u "$file")
  else
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      if [ "$first" -eq 0 ]; then printf ',\n'; fi
      printf '    "%s"' "$(json_escape_bash "$line")"
      first=0
    done < "$file"
  fi
  if [ "$first" -eq 0 ]; then printf '\n'; fi
}

read_manifest_field() {
  local manifest="$1" field="$2"
  [ -f "$manifest" ] || return 0
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        obj = json.load(f)
except Exception:
    sys.exit(0)
if not isinstance(obj, dict):
    sys.exit(0)
val = obj.get(sys.argv[2])
if isinstance(val, list):
    for item in val:
        if isinstance(item, str):
            print(item)
elif isinstance(val, str):
    print(val)
elif type(val) is int:
    print(val)
' "$manifest" "$field"
  elif command -v node >/dev/null 2>&1; then
    node -e '
const fs = require("fs");
try {
  const obj = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) process.exit(0);
  const val = obj[process.argv[2]];
  if (Array.isArray(val)) {
    for (const item of val) {
      if (typeof item === "string") console.log(item);
    }
  } else if (typeof val === "string") {
    console.log(val);
  } else if (typeof val === "number" && Number.isInteger(val)) {
    console.log(String(val));
  }
} catch {}
' "$manifest" "$field"
  else
    # Pure POSIX/awk fallback for manifests and config.json written by common.sh
    awk -v field="$field" '
      function unescape_json(s,    out, i, n, c, nx) {
        out = ""
        n = length(s)
        i = 1
        while (i <= n) {
          c = substr(s, i, 1)
          if (c == "\\" && i < n) {
            nx = substr(s, i + 1, 1)
            if (nx == "\"" || nx == "\\" || nx == "/") {
              out = out nx
            } else if (nx == "t") {
              out = out "\t"
            } else {
              out = out nx
            }
            i += 2
            continue
          }
          out = out c
          i++
        }
        return out
      }
      BEGIN { key = "\"" field "\"" }
      !in_arr {
        trimmed = $0
        sub(/\r$/, "", trimmed)
        sub(/^[[:space:]]+/, "", trimmed)
        if (index(trimmed, key ":") == 1) {
          rest = substr(trimmed, length(key) + 2)
          sub(/^[[:space:]]+/, "", rest)
          if (substr(rest, 1, 1) == "\"") {
            sub(/^"/, "", rest); sub(/",?[[:space:]]*$/, "", rest)
            print unescape_json(rest)
            exit
          }
          if (substr(rest, 1, 1) == "[") {
            if (index(rest, "]") > 0) exit
            in_arr = 1
            next
          }
          sub(/,?[[:space:]]*$/, "", rest)
          if (rest ~ /^-?[0-9]+$/) {
            print rest
            exit
          }
        }
      }
      in_arr {
        if ($0 ~ /^[[:space:]]*\]/) exit
        line = $0
        sub(/\r$/, "", line)
        gsub(/^[[:space:]]*"/, "", line)
        gsub(/",?[[:space:]]*$/, "", line)
        line = unescape_json(line)
        if (line != "") print line
      }
    ' "$manifest"
  fi
}

# Usage:
#   write_overlay_manifest <manifest> <kind>:<file> [...]
# Dedicated strictly to per-target deployed entry tracking & prune (no global config duplication).
write_overlay_manifest() {
  local manifest="$1"
  shift 1
  local manifest_dir tmp_manifest
  manifest_dir="$(dirname "$manifest")"
  mkdir -p "$manifest_dir"
  tmp_manifest="$(mktemp "$manifest_dir/.agent-trunk-manifest.XXXXXX")"

  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys

def read_lines(path):
    with open(path, "r", encoding="utf-8") as f:
        return sorted({line.strip() for line in f if line.strip()})

out_path = sys.argv[1]
payload = {
    "schemaVersion": 1,
    "mode": "overlay",
}
for spec in sys.argv[2:]:
    kind, list_path = spec.split(":", 1)
    payload[kind] = read_lines(list_path)

with open(out_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2, ensure_ascii=False)
    f.write("\n")
' "$tmp_manifest" "$@"
  elif command -v node >/dev/null 2>&1; then
    node -e '
const fs = require("fs");
const readSet = (p) => [...new Set(fs.readFileSync(p, "utf8").split(/\r?\n/).map(s => s.trim()).filter(Boolean))].sort();
const [outPath, ...specs] = process.argv.slice(1);
const payload = {
  schemaVersion: 1,
  mode: "overlay",
};
for (const spec of specs) {
  const idx = spec.indexOf(":");
  const kind = spec.slice(0, idx);
  const listPath = spec.slice(idx + 1);
  payload[kind] = readSet(listPath);
}
fs.writeFileSync(outPath, JSON.stringify(payload, null, 2) + "\n", "utf8");
' "$tmp_manifest" "$@"
  else
    {
      printf '{\n'
      printf '  "schemaVersion": 1,\n'
      printf '  "mode": "overlay"'
      local spec kind list_path
      for spec in "$@"; do
        kind="${spec%%:*}"
        list_path="${spec#*:}"
        if [ -s "$list_path" ]; then
          printf ',\n  "%s": [\n' "$(json_escape_bash "$kind")"
          write_json_array_bash "$list_path" 1
          printf '  ]'
        else
          printf ',\n  "%s": []' "$(json_escape_bash "$kind")"
        fi
      done
      printf '\n}\n'
    } > "$tmp_manifest"
  fi
  mv "$tmp_manifest" "$manifest"
}

load_trunk_config() {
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

  local trunk_home="${1:-${TRUNK_HOME_DIR:-}}"
  if [ -z "$trunk_home" ]; then
    trunk_home="$(get_agent_trunk_home)" || return 1
  fi
  local config_json="$trunk_home/config.json"
  [ -f "$config_json" ] || return 0

  local sv=""
  sv="$(read_manifest_field "$config_json" "schemaVersion")"
  if [ "$sv" != "1" ]; then
    ui_warn "ignoring saved settings in $config_json (invalid or unreadable schemaVersion)."
    return 0
  fi

  SAVED_CONFIG_EXISTS=1
  SAVED_CONFIG_BASE_REPO="$(read_manifest_field "$config_json" "baseRepo")"
  SAVED_CONFIG_BASE_GENERIC_DIR="$(read_manifest_field "$config_json" "baseGenericDir")"
  SAVED_CONFIG_PRESET="$(read_manifest_field "$config_json" "preset")"
  SAVED_CONFIG_PRESET_SOURCE="$(read_manifest_field "$config_json" "presetSource")"
  SAVED_CONFIG_LANG="$(read_manifest_field "$config_json" "lang")"
  SAVED_CONFIG_BUDGET_PROFILE="$(read_manifest_field "$config_json" "budgetProfile")"
  SAVED_CONFIG_BACKLOG_THRESHOLD="$(read_manifest_field "$config_json" "backlogThreshold")"
  SAVED_CONFIG_BACKLOG_AUTO_TRIGGER="$(read_manifest_field "$config_json" "backlogAutoTrigger")"

  local extra_line=""
  while IFS= read -r extra_line; do
    [ -n "$extra_line" ] && SAVED_CONFIG_EXTRA_DIRS+=("$extra_line")
  done < <(read_manifest_field "$config_json" "extraDirs")
}

save_trunk_config() {
  local trunk_home="$1"
  local base_repo="$2"
  local base_generic_dir="$3"
  local preset_val="$4"
  local preset_source_val="$5"
  local lang_val="$6"
  local budget_profile_val="$7"
  local backlog_threshold_val="$8"
  local backlog_auto_trigger_val="$9"
  shift 9

  mkdir -p "$trunk_home" "$trunk_home/state"
  local config_json="$trunk_home/config.json"
  local tmp_cfg extras_file
  tmp_cfg="$(mktemp "$trunk_home/.config.json.XXXXXX")"
  extras_file="$(mktemp "$trunk_home/.extra-dirs.XXXXXX")"
  : > "$extras_file"
  local _ex
  for _ex in "$@"; do
    [ -n "$_ex" ] && printf '%s\n' "$_ex" >> "$extras_file"
  done

  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys

(
    out_path,
    base_repo,
    base_generic,
    preset,
    preset_source,
    lang,
    budget_profile,
    backlog_threshold,
    backlog_auto_trigger,
    extras_path,
) = sys.argv[1:11]
with open(extras_path, "r", encoding="utf-8") as f:
    extra_dirs = [line.strip() for line in f if line.strip()]
payload = {
    "schemaVersion": 1,
    "baseRepo": base_repo,
    "baseGenericDir": base_generic,
    "extraDirs": extra_dirs,
    "preset": preset,
    "presetSource": preset_source,
    "lang": lang,
    "budgetProfile": budget_profile,
    "backlogThreshold": int(backlog_threshold),
    "backlogAutoTrigger": backlog_auto_trigger,
}
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2, ensure_ascii=False)
    f.write("\n")
' "$tmp_cfg" "$base_repo" "$base_generic_dir" "$preset_val" "$preset_source_val" "$lang_val" "$budget_profile_val" "$backlog_threshold_val" "$backlog_auto_trigger_val" "$extras_file"
  elif command -v node >/dev/null 2>&1; then
    node -e '
const fs = require("fs");
const [
  outPath,
  baseRepo,
  baseGenericDir,
  preset,
  presetSource,
  lang,
  budgetProfile,
  backlogThreshold,
  backlogAutoTrigger,
  extrasPath,
] = process.argv.slice(1);
const extraDirs = fs.readFileSync(extrasPath, "utf8").split(/\r?\n/).map(s => s.trim()).filter(Boolean);
const payload = {
  schemaVersion: 1,
  baseRepo,
  baseGenericDir,
  extraDirs,
  preset,
  presetSource,
  lang,
  budgetProfile,
  backlogThreshold: Number(backlogThreshold),
  backlogAutoTrigger,
};
fs.writeFileSync(outPath, JSON.stringify(payload, null, 2) + "\n", "utf8");
' "$tmp_cfg" "$base_repo" "$base_generic_dir" "$preset_val" "$preset_source_val" "$lang_val" "$budget_profile_val" "$backlog_threshold_val" "$backlog_auto_trigger_val" "$extras_file"
  else
    {
      printf '{\n'
      printf '  "schemaVersion": 1,\n'
      printf '  "baseRepo": "%s",\n' "$(json_escape_bash "$base_repo")"
      printf '  "baseGenericDir": "%s",\n' "$(json_escape_bash "$base_generic_dir")"
      if [ -s "$extras_file" ]; then
        printf '  "extraDirs": [\n'
        write_json_array_bash "$extras_file" 0
        printf '  ],\n'
      else
        printf '  "extraDirs": [],\n'
      fi
      printf '  "preset": "%s",\n' "$(json_escape_bash "$preset_val")"
      printf '  "presetSource": "%s",\n' "$(json_escape_bash "$preset_source_val")"
      printf '  "lang": "%s",\n' "$(json_escape_bash "$lang_val")"
      printf '  "budgetProfile": "%s",\n' "$(json_escape_bash "$budget_profile_val")"
      printf '  "backlogThreshold": %d,\n' "$backlog_threshold_val"
      printf '  "backlogAutoTrigger": "%s"\n' "$(json_escape_bash "$backlog_auto_trigger_val")"
      printf '}\n'
    } > "$tmp_cfg"
  fi
  rm -f "$extras_file"
  mv "$tmp_cfg" "$config_json"
}

list_contains_line() {
  local needle="$1" file="$2"
  [ -f "$file" ] && grep -qxF -- "$needle" "$file"
}

prepare_overlay_dir() {
  local dest="$1" is_managed="$2"
  mkdir -p "$(dirname "$dest")"
  if [ -L "$dest" ]; then
    rm -f "$dest"
    mkdir -p "$dest"
  elif [ -d "$dest" ]; then
    if [ "$is_managed" != "1" ]; then
      local backup
      backup="$(make_backup_path "${dest}_backup_${TIMESTAMP}")"
      mv "$dest" "$backup"
      echo "[backup] $dest -> $backup"
      mkdir -p "$dest"
    fi
  elif [ -e "$dest" ]; then
    local backup
    backup="$(make_backup_path "${dest}_backup_${TIMESTAMP}")"
    mv "$dest" "$backup"
    echo "[backup] $dest -> $backup"
    mkdir -p "$dest"
  else
    mkdir -p "$dest"
  fi
}

backup_unmanaged_collision() {
  local config_root="$1" kind="$2" entry_dest="$3" name="$4"
  local backup_root="$config_root/${kind}_unmanaged_backup_${TIMESTAMP}"
  mkdir -p "$backup_root"
  local target
  target="$(make_backup_path "$backup_root/$name")"
  mv "$entry_dest" "$target"
  echo "[backup] $entry_dest -> $target"
}

_bump_deploy_stat() {
  local kind="$1" metric="$2"
  case "${kind}:${metric}" in
    rules:new)    CUR_RULES_NEW=$((CUR_RULES_NEW + 1)) ;;
    rules:upd)    CUR_RULES_UPD=$((CUR_RULES_UPD + 1)) ;;
    rules:ok)     CUR_RULES_OK=$((CUR_RULES_OK + 1)) ;;
    rules:prune)  CUR_RULES_PRUNE=$((CUR_RULES_PRUNE + 1)) ;;
    rules:bak)    CUR_RULES_BAK=$((CUR_RULES_BAK + 1)) ;;
    skills:new)   CUR_SKILLS_NEW=$((CUR_SKILLS_NEW + 1)) ;;
    skills:upd)   CUR_SKILLS_UPD=$((CUR_SKILLS_UPD + 1)) ;;
    skills:ok)    CUR_SKILLS_OK=$((CUR_SKILLS_OK + 1)) ;;
    skills:prune) CUR_SKILLS_PRUNE=$((CUR_SKILLS_PRUNE + 1)) ;;
    skills:bak)   CUR_SKILLS_BAK=$((CUR_SKILLS_BAK + 1)) ;;
  esac
}

# Usage:
#   sync_overlay_kind <base_dir> <config_root> <kind> <entry_type:md|dir> <dest> <prev_list> <new_list> [extra_entries_file] [skip_stats:0|1]
sync_overlay_kind() {
  local base_dir="$1" config_root="$2" kind="$3" entry_type="$4" dest="$5" prev_list="$6" new_list="$7"
  local extra_entries_file="${8:-}"
  local skip_stats="${9:-0}"
  : > "$new_list"

  local src_roots=("$base_dir")
  local extra
  if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
    for extra in "${RESOLVED_EXTRA_DIRS[@]}"; do
      src_roots+=("$extra")
    done
  fi

  local tmp_sync raw_entries resolved_entries
  tmp_sync="$(mktemp -d)"
  raw_entries="$tmp_sync/raw.tsv"
  resolved_entries="$tmp_sync/resolved.tsv"
  : > "$raw_entries"

  local idx=0 root src_dir entry name label
  for root in "${src_roots[@]}"; do
    src_dir="$root/$kind"
    if [ ! -d "$src_dir" ]; then
      idx=$((idx + 1))
      continue
    fi
    if [ "$idx" -eq 0 ]; then
      label="[link]   "
    else
      label="[overlay]"
    fi

    for entry in "$src_dir"/*; do
      [ -e "$entry" ] || [ -L "$entry" ] || continue
      name="$(basename "$entry")"
      case "$name" in
        .*) continue ;;
      esac
      if [ "$entry_type" = "md" ]; then
        case "$name" in
          *.md) ;;
          *) continue ;;
        esac
        [ -f "$entry" ] || continue
      else
        [ -d "$entry" ] || continue
      fi
      printf '%s\t%s\t%s\n' "$name" "$entry" "$label" >> "$raw_entries"
    done
    idx=$((idx + 1))
  done

  if [ -n "$extra_entries_file" ] && [ -f "$extra_entries_file" ]; then
    local ex_name ex_src ex_label
    while IFS=$'\t' read -r ex_name ex_src ex_label; do
      [ -n "$ex_name" ] && [ -n "$ex_src" ] || continue
      [ -n "$ex_label" ] || ex_label="[link]   "
      printf '%s\t%s\t%s\n' "$ex_name" "$ex_src" "$ex_label" >> "$raw_entries"
    done < "$extra_entries_file"
  fi

  # Resolve last-wins entries before mutating filesystem so overridden entries are linked and counted once.
  awk -F '\t' '
    NF >= 3 {
      name = $1
      src = $2
      lbl = $3
      if (!(name in seen)) {
        seen[name] = 1
        order[++cnt] = name
      }
      val_src[name] = src
      val_lbl[name] = lbl
    }
    END {
      for (i = 1; i <= cnt; i++) {
        k = order[i]
        printf "%s\t%s\t%s\n", k, val_src[k], val_lbl[k]
      }
    }
  ' "$raw_entries" > "$resolved_entries"

  local entry_dest cur_link
  while IFS=$'\t' read -r name entry label; do
    [ -n "$name" ] && [ -n "$entry" ] || continue
    entry_dest="$dest/$name"
    if [ -L "$entry_dest" ]; then
      cur_link="$(readlink "$entry_dest" 2>/dev/null || true)"
      if [ "$cur_link" = "$entry" ]; then
        [ "$skip_stats" -eq 0 ] && _bump_deploy_stat "$kind" "ok"
        if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
          echo "[ok]      $entry_dest -> $entry"
        fi
      else
        ln -sfn "$entry" "$entry_dest"
        [ "$skip_stats" -eq 0 ] && _bump_deploy_stat "$kind" "upd"
        if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
          echo "$label $entry_dest -> $entry"
        fi
      fi
    elif [ -e "$entry_dest" ]; then
      backup_unmanaged_collision "$config_root" "$kind" "$entry_dest" "$name"
      [ "$skip_stats" -eq 0 ] && _bump_deploy_stat "$kind" "bak"
      ln -sfn "$entry" "$entry_dest"
      [ "$skip_stats" -eq 0 ] && _bump_deploy_stat "$kind" "new"
      if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
        echo "$label $entry_dest -> $entry"
      fi
    else
      ln -sfn "$entry" "$entry_dest"
      [ "$skip_stats" -eq 0 ] && _bump_deploy_stat "$kind" "new"
      if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
        echo "$label $entry_dest -> $entry"
      fi
    fi
    printf '%s\n' "$name" >> "$new_list"
  done < "$resolved_entries"

  rm -rf "$tmp_sync"

  if [ -f "$prev_list" ]; then
    local old_name old_dest
    while IFS= read -r old_name; do
      [ -n "$old_name" ] || continue
      if ! list_contains_line "$old_name" "$new_list"; then
        old_dest="$dest/$old_name"
        if [ -L "$old_dest" ]; then
          rm -f "$old_dest"
          [ "$skip_stats" -eq 0 ] && _bump_deploy_stat "$kind" "prune"
          echo "[prune]  $old_dest"
        fi
      fi
    done < "$prev_list"
  fi
}

commit_json_file() {
  local dest="$1" tmp_out="$2"
  if [ -s "$dest" ]; then
    local bak
    bak="$(make_backup_path "${dest}.${TIMESTAMP}" ".bak")"
    cp -p "$dest" "$bak"
    echo "[backup] $bak"
  fi
  cat "$tmp_out" > "$dest"
}

gitleaks_hint() {
  case "$(uname -s)" in
    Darwin) echo "  Install: brew install gitleaks" >&2 ;;
    *) echo "  Install: brew install gitleaks, or place a binary from https://github.com/gitleaks/gitleaks/releases on PATH" >&2 ;;
  esac
}

install_gitleaks_hook() {
  if ! command -v git >/dev/null 2>&1; then
    GIT_HOOK_STATUS="skipped (git not found)"
    ui_warn "git not found; skipped global pre-commit hook setup."
    return 0
  fi

  local current norm_current norm_target
  current="$(git config --global --get core.hooksPath || true)"
  if [ -n "$current" ]; then
    norm_current="$(normalize_path "$current")"
    norm_target="$(normalize_path "$GIT_HOOKS_DIR")"
    if [ "$norm_current" != "$norm_target" ] && [ "$FORCE_GIT_HOOK" -ne 1 ]; then
      GIT_HOOK_STATUS="preserved (existing hooksPath)"
      ui_warn "existing global core.hooksPath detected; skipped overwrite to protect your hooks: $current"
      echo "  Invoke templates/generic/hooks/pre-commit from your hook dir, or pass --force-git-hook to replace." >&2
      return 0
    fi
  fi

  mkdir -p "$GIT_HOOKS_DIR"
  local pre_commit_dest="$GIT_HOOKS_DIR/pre-commit"
  if [ -e "$pre_commit_dest" ] && ! grep -Eq "Global pre-commit hook installed by (cursor-)?agent-trunk" "$pre_commit_dest" 2>/dev/null; then
    if [ "$FORCE_GIT_HOOK" -ne 1 ]; then
      GIT_HOOK_STATUS="preserved (custom pre-commit)"
      ui_warn "custom $pre_commit_dest already exists; skipped overwrite."
      echo "  Pass --force-git-hook to back up and replace it." >&2
      return 0
    fi
    local pre_bak
    pre_bak="$(make_backup_path "${pre_commit_dest}.backup_${TIMESTAMP}")"
    cp -p "$pre_commit_dest" "$pre_bak"
    echo "[backup] $pre_commit_dest -> $pre_bak"
  fi

  tr -d '\r' < "$GENERIC_DIR/hooks/pre-commit" > "$pre_commit_dest"
  chmod +x "$pre_commit_dest"
  if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
    echo "[hooks]  $pre_commit_dest"
  fi

  # Install forwarding shims so repo-local hooks (Git LFS, commit-msg, etc.) still run under core.hooksPath.
  local hook dest_hook
  for hook in "${FORWARDED_GIT_HOOKS[@]}"; do
    dest_hook="$GIT_HOOKS_DIR/$hook"
    if [ ! -e "$dest_hook" ] || grep -q "Global hook forwarder installed by agent-trunk" "$dest_hook" 2>/dev/null; then
      tr -d '\r' < "$GENERIC_DIR/hooks/chain-local" > "$dest_hook"
      chmod +x "$dest_hook"
    fi
  done
  # Remove any retired shims for hooks whose mere existence alters Git defaults (leave custom hooks untouched).
  local unsafe_hook unsafe_dest
  for unsafe_hook in "${UNSAFE_SHIM_HOOKS[@]}"; do
    unsafe_dest="$GIT_HOOKS_DIR/$unsafe_hook"
    if [ -f "$unsafe_dest" ] && grep -q "Global hook forwarder installed by agent-trunk" "$unsafe_dest" 2>/dev/null; then
      rm -f "$unsafe_dest"
    fi
  done
  if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
    echo "[hooks]  installed ${#FORWARDED_GIT_HOOKS[@]} local hook forwarders (pre-push, commit-msg, post-checkout, etc.)"
  fi

  git config --global core.hooksPath "$GIT_HOOKS_DIR"
  if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
    echo "[hooks]  git config --global core.hooksPath $GIT_HOOKS_DIR"
  fi

  local short_hooks_dir
  short_hooks_dir="$(ui_shorten_path "$GIT_HOOKS_DIR")"
  if command -v gitleaks >/dev/null 2>&1; then
    GIT_HOOK_STATUS="active (gitleaks)"
    NEXT_GITLEAKS_MISSING=0
    printf '  %s%s%s %-15s %s%-22s%s gitleaks pre-commit: active (%d local forwarders)\n' \
      "$UI_CYAN" "$UI_ARROW" "$UI_RESET" "Git Hook" "$UI_DIM" "$short_hooks_dir" "$UI_RESET" "${#FORWARDED_GIT_HOOKS[@]}"
    return 0
  fi

  GIT_HOOK_STATUS="active (gitleaks not installed)"
  NEXT_GITLEAKS_MISSING=1
  printf '  %s%s%s %-15s %s%-22s%s gitleaks pre-commit: active (%sinstall gitleaks%s)\n' \
    "$UI_CYAN" "$UI_ARROW" "$UI_RESET" "Git Hook" "$UI_DIM" "$short_hooks_dir" "$UI_RESET" "$UI_YELLOW" "$UI_RESET"
  ui_warn "gitleaks not found on PATH; commits will pass without secret scanning until installed."
  gitleaks_hint
}

ensure_shell_rc_line() {
  local rc_file="$1" line="$2"
  mkdir -p "$(dirname "$rc_file")"
  touch "$rc_file"
  if ! grep -qxF -- "$line" "$rc_file"; then
    if [ -s "$rc_file" ] && [ "$(tail -c 1 "$rc_file" | wc -l | tr -d ' ')" -eq 0 ]; then
      printf '\n' >> "$rc_file"
    fi
    printf '%s\n' "$line" >> "$rc_file"
  fi
}

read_release_asset() {
  local manifest="$1" platform_key="$2"
  [ -f "$manifest" ] && [ -n "$platform_key" ] || return 1

  local raw=""
  if command -v python3 >/dev/null 2>&1; then
    raw="$(python3 -c '
import json, sys
last_pairs = []
def hook(pairs):
    last_pairs.append(pairs)
    return dict(pairs)
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        obj = json.load(f, object_pairs_hook=hook)
except Exception:
    sys.exit(1)
if not isinstance(obj, dict) or not last_pairs:
    sys.exit(1)
sv_vals = [v for k, v in last_pairs[-1] if k == "schemaVersion"]
if not sv_vals or any((type(v) is not int or v != 1) for v in sv_vals):
    sys.exit(1)
ver = obj.get("version")
base_url = obj.get("baseUrl")
assets = obj.get("assets")
if not isinstance(ver, str) or not isinstance(base_url, str) or not isinstance(assets, dict):
    sys.exit(1)
entry = assets.get(sys.argv[2])
if not isinstance(entry, dict):
    sys.exit(1)
vals = [ver, base_url, entry.get("file"), entry.get("sha256"), entry.get("binary")]
if any((not isinstance(v, str) or not v or any(c.isspace() for c in v) or "\\" in v) for v in vals):
    sys.exit(1)
for v in vals:
    print(v)
' "$manifest" "$platform_key")" || return 1
  elif command -v node >/dev/null 2>&1; then
    raw="$(node -e '
const fs = require("fs");
try {
  const rawText = fs.readFileSync(process.argv[1], "utf8");
  const obj = JSON.parse(rawText);
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) process.exit(1);
  if (typeof obj.schemaVersion !== "number" || obj.schemaVersion !== 1) process.exit(1);
  let svIntOk = false;
  for (let i = 0, d = 0, n = rawText.length; i < n; ) {
    const c = rawText[i];
    if (c === "\"") {
      const s = i++;
      while (i < n) {
        if (rawText[i] === "\\") i += 2;
        else if (rawText[i++] === "\"") break;
      }
      if (d === 1 && rawText.slice(s, i) === "\"schemaVersion\"") {
        let j = i;
        while (j < n && /\s/.test(rawText[j])) j++;
        if (rawText[j] === ":") {
          j++;
          while (j < n && /\s/.test(rawText[j])) j++;
          const tok = rawText.slice(j).match(/^[^\s,}\]]+/);
          if (!tok || tok[0] !== "1") process.exit(1);
          svIntOk = true;
        }
      }
      continue;
    }
    if (c === "{" || c === "[") d++;
    else if (c === "}" || c === "]") d--;
    i++;
  }
  if (!svIntOk) process.exit(1);
  const ver = obj.version;
  const baseUrl = obj.baseUrl;
  const assets = obj.assets;
  if (typeof ver !== "string" || typeof baseUrl !== "string" || !assets || typeof assets !== "object" || Array.isArray(assets)) process.exit(1);
  const entry = Object.prototype.hasOwnProperty.call(assets, process.argv[2]) ? assets[process.argv[2]] : null;
  if (!entry || typeof entry !== "object" || Array.isArray(entry)) process.exit(1);
  const vals = [ver, baseUrl, entry.file, entry.sha256, entry.binary];
  if (vals.some(v => typeof v !== "string" || !v || /\s/.test(v) || v.includes("\\"))) process.exit(1);
  for (const v of vals) console.log(v);
} catch {
  process.exit(1);
}
' "$manifest" "$platform_key")" || return 1
  else
    # Pure POSIX awk fallback for scripts/lib/*-release.json
    raw="$(awk -v platform="$platform_key" '
      function is_ws(c) {
        return (c == " " || c == "\t" || c == "\r" || c == "\n")
      }
      function skip_ws(s, p, n) {
        while (p <= n && is_ws(substr(s, p, 1))) p++
        return p
      }
      function hex_digit(c) {
        return index("0123456789abcdef", tolower(c)) - 1
      }
      function parse_string(s, p, n,    out, c, e, h1, h2, h3, h4, cp) {
        if (substr(s, p, 1) != "\"") return -1
        p++
        out = ""
        while (p <= n) {
          c = substr(s, p, 1)
          if (c == "\"") {
            str_val = out
            return p + 1
          }
          if (c == "\n" || c == "\r" || c == "\t") return -1
          if (c == "\\") {
            p++
            if (p > n) return -1
            e = substr(s, p, 1)
            if (e == "\"") out = out "\""
            else if (e == "\\") out = out "\\"
            else if (e == "/") out = out "/"
            else if (e == "b") out = out "\b"
            else if (e == "f") out = out "\f"
            else if (e == "n") out = out "\n"
            else if (e == "r") out = out "\r"
            else if (e == "t") out = out "\t"
            else if (e == "u") {
              if (p + 4 > n) return -1
              h1 = hex_digit(substr(s, p + 1, 1))
              h2 = hex_digit(substr(s, p + 2, 1))
              h3 = hex_digit(substr(s, p + 3, 1))
              h4 = hex_digit(substr(s, p + 4, 1))
              if (h1 < 0 || h2 < 0 || h3 < 0 || h4 < 0) return -1
              cp = ((h1 * 16 + h2) * 16 + h3) * 16 + h4
              if (cp == 92) out = out "\\"
              else if (cp <= 32 || cp == 127 || cp == 160) out = out " "
              else if (cp < 127) out = out sprintf("%c", cp)
              else out = out "?"
              p += 4
            } else {
              return -1
            }
            p++
            continue
          }
          out = out c
          p++
        }
        return -1
      }
      function skip_value(s, p, n,    c, d, start, tok) {
        p = skip_ws(s, p, n)
        if (p > n) return -1
        c = substr(s, p, 1)
        if (c == "\"") return parse_string(s, p, n)
        if (c == "{" || c == "[") {
          d = 0
          while (p <= n) {
            c = substr(s, p, 1)
            if (c == "\"") {
              p = parse_string(s, p, n)
              if (p < 0) return -1
              continue
            }
            if (c == "{" || c == "[") {
              d++
              p++
              continue
            }
            if (c == "}" || c == "]") {
              d--
              p++
              if (d == 0) return p
              continue
            }
            p++
          }
          return -1
        }
        start = p
        while (p <= n) {
          c = substr(s, p, 1)
          if (is_ws(c) || c == "," || c == "}" || c == "]") break
          p++
        }
        tok = substr(s, start, p - start)
        if (tok == "true" || tok == "false" || tok == "null" || tok ~ /^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?$/) {
          return p
        }
        return -1
      }
      function parse_target_obj(s, p, n,    k, c, expect_key) {
        asset_file = ""; asset_sha = ""; asset_bin = ""
        file_set = 0; sha_set = 0; bin_set = 0
        if (substr(s, p, 1) != "{") return -1
        p = skip_ws(s, p + 1, n)
        if (p <= n && substr(s, p, 1) == "}") return p + 1
        expect_key = 1
        while (p <= n) {
          p = skip_ws(s, p, n)
          if (expect_key && substr(s, p, 1) != "\"") return -1
          p = parse_string(s, p, n)
          if (p < 0) return -1
          k = str_val
          p = skip_ws(s, p, n)
          if (substr(s, p, 1) != ":") return -1
          p = skip_ws(s, p + 1, n)
          if (k == "file" || k == "sha256" || k == "binary") {
            if (substr(s, p, 1) != "\"") return -1
            p = parse_string(s, p, n)
            if (p < 0) return -1
            if (k == "file") { asset_file = str_val; file_set = 1 }
            else if (k == "sha256") { asset_sha = str_val; sha_set = 1 }
            else { asset_bin = str_val; bin_set = 1 }
          } else {
            p = skip_value(s, p, n)
            if (p < 0) return -1
          }
          p = skip_ws(s, p, n)
          c = substr(s, p, 1)
          if (c == ",") { p++; expect_key = 1; continue }
          if (c == "}") return p + 1
          return -1
        }
        return -1
      }
      function parse_assets_obj(s, p, n,    k, c, expect_key) {
        target_found = 0
        asset_file = ""; asset_sha = ""; asset_bin = ""
        file_set = 0; sha_set = 0; bin_set = 0
        if (substr(s, p, 1) != "{") return -1
        p = skip_ws(s, p + 1, n)
        if (p <= n && substr(s, p, 1) == "}") return p + 1
        expect_key = 1
        while (p <= n) {
          p = skip_ws(s, p, n)
          if (expect_key && substr(s, p, 1) != "\"") return -1
          p = parse_string(s, p, n)
          if (p < 0) return -1
          k = str_val
          p = skip_ws(s, p, n)
          if (substr(s, p, 1) != ":") return -1
          p = skip_ws(s, p + 1, n)
          if (k == platform) {
            target_found = 1
            p = parse_target_obj(s, p, n)
            if (p < 0) return -1
          } else {
            p = skip_value(s, p, n)
            if (p < 0) return -1
          }
          p = skip_ws(s, p, n)
          c = substr(s, p, 1)
          if (c == ",") { p++; expect_key = 1; continue }
          if (c == "}") return p + 1
          return -1
        }
        return -1
      }
      BEGIN {
        buf = ""
        sv_ok = 0; ver_set = 0; base_url_set = 0
        target_found = 0; file_set = 0; sha_set = 0; bin_set = 0
        ver = ""; base_url = ""; asset_file = ""; asset_sha = ""; asset_bin = ""
      }
      {
        buf = buf $0 "\n"
      }
      END {
        n = length(buf)
        p = skip_ws(buf, 1, n)
        if (p > n || substr(buf, p, 1) != "{") exit 1
        p = skip_ws(buf, p + 1, n)
        if (p <= n && substr(buf, p, 1) == "}") exit 1
        while (p <= n) {
          p = skip_ws(buf, p, n)
          if (substr(buf, p, 1) != "\"") exit 1
          p = parse_string(buf, p, n)
          if (p < 0) exit 1
          k = str_val
          p = skip_ws(buf, p, n)
          if (substr(buf, p, 1) != ":") exit 1
          p = skip_ws(buf, p + 1, n)
          if (k == "schemaVersion") {
            start = p
            while (p <= n) {
              c = substr(buf, p, 1)
              if (is_ws(c) || c == "," || c == "}" || c == "]") break
              p++
            }
            if (substr(buf, start, p - start) != "1") exit 1
            sv_ok = 1
          } else if (k == "version") {
            if (substr(buf, p, 1) != "\"") exit 1
            p = parse_string(buf, p, n)
            if (p < 0) exit 1
            ver = str_val
            ver_set = 1
          } else if (k == "baseUrl") {
            if (substr(buf, p, 1) != "\"") exit 1
            p = parse_string(buf, p, n)
            if (p < 0) exit 1
            base_url = str_val
            base_url_set = 1
          } else if (k == "assets") {
            p = parse_assets_obj(buf, p, n)
            if (p < 0) exit 1
          } else {
            p = skip_value(buf, p, n)
            if (p < 0) exit 1
          }
          p = skip_ws(buf, p, n)
          c = substr(buf, p, 1)
          if (c == ",") { p++; continue }
          if (c == "}") { p++; break }
          exit 1
        }
        p = skip_ws(buf, p, n)
        if (p <= n) exit 1
        if (!sv_ok || !ver_set || !base_url_set || !target_found || !file_set || !sha_set || !bin_set) exit 1
        if (ver == "" || base_url == "" || asset_file == "" || asset_sha == "" || asset_bin == "") exit 1
        if (ver ~ /[[:space:]]/ || base_url ~ /[[:space:]]/ || asset_file ~ /[[:space:]]/ || asset_sha ~ /[[:space:]]/ || asset_bin ~ /[[:space:]]/) exit 1
        if (index(ver, "\\") || index(base_url, "\\") || index(asset_file, "\\") || index(asset_sha, "\\") || index(asset_bin, "\\")) exit 1
        print ver
        print base_url
        print asset_file
        print asset_sha
        print asset_bin
      }
    ' "$manifest")" || return 1
  fi

  local ver="" base_url="" asset_file="" asset_sha="" asset_bin="" extra_line=""
  {
    IFS= read -r ver || true
    IFS= read -r base_url || true
    IFS= read -r asset_file || true
    IFS= read -r asset_sha || true
    IFS= read -r asset_bin || true
    IFS= read -r extra_line || true
  } <<< "$raw"
  if [ -n "$extra_line" ]; then
    return 1
  fi
  local field=""
  for field in "$ver" "$base_url" "$asset_file" "$asset_sha" "$asset_bin"; do
    if [ -z "$field" ] || [[ "$field" =~ [[:space:]] ]] || [[ "$field" == *\\* ]]; then
      return 1
    fi
  done
  while [ "${base_url%/}" != "$base_url" ]; do
    base_url="${base_url%/}"
  done
  if [[ ! "$base_url" =~ ^https://[^/]+ ]] \
     || [[ ! "$asset_sha" =~ ^[0123456789abcdef]{64}$ ]] \
     || [[ "$asset_file" == */* ]] || [[ "$asset_file" == *..* ]] \
     || [[ "$asset_bin" == */* ]] || [[ "$asset_bin" == *..* ]]; then
    return 1
  fi
  printf '%s\n%s\n%s\n%s\n%s\n' "$ver" "$base_url" "$asset_file" "$asset_sha" "$asset_bin"
}

get_file_sha256() {
  local file="$1"
  local raw="" hash=""
  if [ ! -f "$file" ]; then
    return 1
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    raw="$(sha256sum "$file" 2>/dev/null)" || return 1
  elif command -v shasum >/dev/null 2>&1; then
    raw="$(shasum -a 256 "$file" 2>/dev/null)" || return 1
  else
    return 127
  fi
  hash="$(printf '%s' "${raw%%[[:space:]]*}" | LC_ALL=C tr 'A-F' 'a-f')"
  if [[ ! "$hash" =~ ^[0123456789abcdef]{64}$ ]]; then
    return 1
  fi
  printf '%s\n' "$hash"
}

verify_file_sha256() {
  local file="$1"
  local expected
  expected="$(printf '%s' "$2" | LC_ALL=C tr 'A-F' 'a-f')"
  if [[ ! "$expected" =~ ^[0123456789abcdef]{64}$ ]]; then
    echo "Error: invalid expected SHA-256 digest: $2" >&2
    return 1
  fi
  local actual="" rc=0
  if actual="$(get_file_sha256 "$file")"; then
    :
  else
    rc=$?
    if [ "$rc" -eq 127 ]; then
      echo "Error: neither sha256sum nor shasum is available for SHA-256 verification" >&2
    else
      echo "Error: failed to compute SHA-256 for $file" >&2
    fi
    return "$rc"
  fi
  if [ "$actual" != "$expected" ]; then
    echo "Error: SHA-256 mismatch for $file (expected=$expected, actual=$actual)" >&2
    return 1
  fi
}

install_release_tarball_binary() {
  local manifest="$1"
  local platform="$2"
  local dest_dir="$3"
  local meta="" version="" base_url="" asset_file="" sha256="" binary=""
  if ! meta="$(read_release_asset "$manifest" "$platform")"; then
    echo "Error: failed to read release manifest: $manifest ($platform)" >&2
    return 1
  fi
  {
    IFS= read -r version
    IFS= read -r base_url
    IFS= read -r asset_file
    IFS= read -r sha256
    IFS= read -r binary
  } <<< "$meta"

  local url="${base_url%/}/${asset_file}"
  local tmp="" archive="" extract_dir=""
  tmp="$(mktemp -d)" || return 1
  archive="$tmp/$asset_file"
  extract_dir="$tmp/extract"
  echo "[release] Installing ${binary} ${version} (${platform})..." >&2
  if ! curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 60 "$url" -o "$archive"; then
    rm -rf "$tmp"
    echo "Error: failed to download ${binary} from $url" >&2
    return 1
  fi
  if ! verify_file_sha256 "$archive" "$sha256"; then
    rm -rf "$tmp"
    return 1
  fi
  if ! mkdir -p "$extract_dir" "$dest_dir"; then
    rm -rf "$tmp"
    echo "Error: failed to create extraction/destination directory ($dest_dir)" >&2
    return 1
  fi
  if ! tar -xzf "$archive" -C "$extract_dir" "$binary"; then
    rm -rf "$tmp"
    echo "Error: failed to extract ${binary} from $archive" >&2
    return 1
  fi
  if [ ! -f "$extract_dir/$binary" ] || [ -L "$extract_dir/$binary" ]; then
    rm -rf "$tmp"
    echo "Error: expected regular binary ${binary} not found in $archive" >&2
    return 1
  fi
  if ! install -m 0755 "$extract_dir/$binary" "$dest_dir/$binary"; then
    rm -rf "$tmp"
    echo "Error: failed to install ${binary} into $dest_dir" >&2
    return 1
  fi
  rm -rf "$tmp"
  printf '%s\n' "$dest_dir/$binary"
}

validate_bats_tools_dir() {
  local dir="${1-}"
  local trimmed="$dir"
  trimmed="${trimmed#"${trimmed%%[![:space:]]*}"}"
  trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
  if [ -z "$trimmed" ]; then
    echo "Error: BATS tools directory must not be empty or whitespace-only" >&2
    return 1
  fi
  case "$dir" in
    /*) ;;
    *)
      echo "Error: BATS tools directory must be an absolute path: $dir" >&2
      return 1
      ;;
  esac
  if [[ "/$dir/" == */../* ]] || [[ "/$dir/" == */./* ]]; then
    echo "Error: BATS tools directory must not contain '.' or '..' path segments: $dir" >&2
    return 1
  fi
  local stripped="$dir"
  while [ "$stripped" != "/" ] && [ "${stripped%/}" != "$stripped" ]; do
    stripped="${stripped%/}"
  done
  if [ "$stripped" = "/" ]; then
    echo "Error: BATS tools directory must not be root '/': $dir" >&2
    return 1
  fi
  if [ -L "$stripped" ]; then
    echo "Error: BATS tools directory must not be a symlink: $dir" >&2
    return 1
  fi
  if [ -e "$stripped" ] && [ ! -d "$stripped" ]; then
    echo "Error: BATS tools directory exists and is not a directory: $dir" >&2
    return 1
  fi
  return 0
}

bats_matches_version() {
  local bin="${1-}"
  local expected_ver="${2-}"
  expected_ver="${expected_ver#v}"
  local out="" actual=""
  [ -n "$bin" ] && [ -f "$bin" ] && [ -x "$bin" ] || return 1
  out="$("$bin" --version 2>/dev/null)" || return 1
  actual="$(printf '%s\n' "$out" | awk '
    {
      sub(/\r$/, "", $0)
      if (NR == 1 && $0 ~ /^Bats[[:space:]]+[0-9]+\.[0-9]+\.[0-9]+[[:space:]]*$/) {
        sub(/^Bats[[:space:]]+/, "", $0)
        sub(/[[:space:]]*$/, "", $0)
        ver = $0
      } else {
        ver = ""
      }
    }
    END {
      if (NR == 1 && ver != "") print ver
    }
  ')"
  [ -n "$actual" ] || return 1
  [[ "$actual" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  [[ "$expected_ver" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  [ "$actual" = "$expected_ver" ]
}

_cleanup_tmp_dir() {
  local dir="${1-}"
  [ -n "$dir" ] || return 0
  if [ -e "$dir" ] || [ -L "$dir" ]; then
    chmod -R u+w "$dir" 2>/dev/null || true
    rm -rf "$dir" 2>/dev/null || true
  fi
}

_rollback_bats_prefix() {
  local prefix_dir="$1" binary="$2" backup_dir="$3" had_bin="$4" had_libexec="$5" had_lib="$6"
  if [ "$had_bin" -eq 1 ]; then
    rm -rf "$prefix_dir/bin/$binary" 2>/dev/null || true
    mkdir -p "$prefix_dir/bin" 2>/dev/null || true
    cp -RPp "$backup_dir/bin-bats" "$prefix_dir/bin/$binary" 2>/dev/null || true
  else
    rm -rf "$prefix_dir/bin/$binary" 2>/dev/null || true
  fi
  if [ "$had_libexec" -eq 1 ]; then
    if [ -d "$prefix_dir/libexec/bats-core" ] && [ ! -L "$prefix_dir/libexec/bats-core" ]; then
      chmod -R u+w "$prefix_dir/libexec/bats-core" 2>/dev/null || true
    fi
    rm -rf "$prefix_dir/libexec/bats-core" 2>/dev/null || true
    mkdir -p "$prefix_dir/libexec" 2>/dev/null || true
    if [ -d "$prefix_dir/libexec/bats-core" ] && [ ! -L "$prefix_dir/libexec/bats-core" ]; then
      cp -RPp "$backup_dir/libexec-bats-core/." "$prefix_dir/libexec/bats-core/" 2>/dev/null || true
    else
      cp -RPp "$backup_dir/libexec-bats-core" "$prefix_dir/libexec/bats-core" 2>/dev/null || true
    fi
  else
    if [ -d "$prefix_dir/libexec/bats-core" ] && [ ! -L "$prefix_dir/libexec/bats-core" ]; then
      chmod -R u+w "$prefix_dir/libexec/bats-core" 2>/dev/null || true
    fi
    rm -rf "$prefix_dir/libexec/bats-core" 2>/dev/null || true
  fi
  if [ "$had_lib" -eq 1 ]; then
    if [ -d "$prefix_dir/lib/bats-core" ] && [ ! -L "$prefix_dir/lib/bats-core" ]; then
      chmod -R u+w "$prefix_dir/lib/bats-core" 2>/dev/null || true
    fi
    rm -rf "$prefix_dir/lib/bats-core" 2>/dev/null || true
    mkdir -p "$prefix_dir/lib" 2>/dev/null || true
    if [ -d "$prefix_dir/lib/bats-core" ] && [ ! -L "$prefix_dir/lib/bats-core" ]; then
      cp -RPp "$backup_dir/lib-bats-core/." "$prefix_dir/lib/bats-core/" 2>/dev/null || true
    else
      cp -RPp "$backup_dir/lib-bats-core" "$prefix_dir/lib/bats-core" 2>/dev/null || true
    fi
  else
    if [ -d "$prefix_dir/lib/bats-core" ] && [ ! -L "$prefix_dir/lib/bats-core" ]; then
      chmod -R u+w "$prefix_dir/lib/bats-core" 2>/dev/null || true
    fi
    rm -rf "$prefix_dir/lib/bats-core" 2>/dev/null || true
  fi
}

install_bats_from_manifest() {
  local manifest="$1"
  local prefix_dir="${2-}"
  validate_bats_tools_dir "$prefix_dir" || return 1
  while [ "$prefix_dir" != "/" ] && [ "${prefix_dir%/}" != "$prefix_dir" ]; do
    prefix_dir="${prefix_dir%/}"
  done

  local meta="" version="" base_url="" asset_file="" sha256="" binary=""
  if ! meta="$(read_release_asset "$manifest" any)"; then
    echo "Error: failed to read BATS release manifest: $manifest" >&2
    return 1
  fi
  {
    IFS= read -r version
    IFS= read -r base_url
    IFS= read -r asset_file
    IFS= read -r sha256
    IFS= read -r binary
  } <<< "$meta"

  local url="${base_url%/}/${asset_file}"
  local tmp="" archive="" src_dir="" stage_dir=""
  tmp="$(mktemp -d)" || return 1
  archive="$tmp/$asset_file"
  src_dir="$tmp/bats-src"
  stage_dir="$tmp/stage"
  echo "[release] Installing bats-core ${version} into ${prefix_dir}..." >&2
  if ! curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 60 "$url" -o "$archive"; then
    _cleanup_tmp_dir "$tmp"
    echo "Error: failed to download bats-core from $url" >&2
    return 1
  fi
  if ! verify_file_sha256 "$archive" "$sha256"; then
    _cleanup_tmp_dir "$tmp"
    return 1
  fi
  if ! mkdir -p "$src_dir" "$stage_dir" "$prefix_dir"; then
    _cleanup_tmp_dir "$tmp"
    echo "Error: failed to create BATS staging/prefix directory ($prefix_dir)" >&2
    return 1
  fi
  if ! tar -xzf "$archive" -C "$src_dir"; then
    _cleanup_tmp_dir "$tmp"
    echo "Error: failed to extract $archive" >&2
    return 1
  fi

  local installer="" candidate=""
  for candidate in "$src_dir"/bats-core-*/install.sh; do
    if [ -f "$candidate" ] && [ ! -L "$candidate" ]; then
      installer="$candidate"
      break
    fi
  done
  if [ -z "$installer" ]; then
    _cleanup_tmp_dir "$tmp"
    echo "Error: bats-core install.sh not found in archive" >&2
    return 1
  fi

  if ! bash "$installer" "$stage_dir" >&2; then
    _cleanup_tmp_dir "$tmp"
    echo "Error: bats-core install.sh failed during staging" >&2
    return 1
  fi
  local staged_bin="$stage_dir/bin/$binary"
  if [ ! -x "$staged_bin" ] || ! bats_matches_version "$staged_bin" "$version"; then
    _cleanup_tmp_dir "$tmp"
    echo "Error: staged bats executable (exact version $version) failed verification: $staged_bin" >&2
    return 1
  fi

  local backup_dir="$tmp/prev-bats"
  local had_bin=0 had_libexec=0 had_lib=0
  if [ -e "$prefix_dir/bin/$binary" ] || [ -L "$prefix_dir/bin/$binary" ]; then
    mkdir -p "$backup_dir"
    if ! cp -RPp "$prefix_dir/bin/$binary" "$backup_dir/bin-bats"; then
      _cleanup_tmp_dir "$tmp"
      echo "Error: failed to back up existing $prefix_dir/bin/$binary" >&2
      return 1
    fi
    had_bin=1
  fi
  if [ -e "$prefix_dir/libexec/bats-core" ] || [ -L "$prefix_dir/libexec/bats-core" ]; then
    mkdir -p "$backup_dir"
    if ! cp -RPp "$prefix_dir/libexec/bats-core" "$backup_dir/libexec-bats-core"; then
      _cleanup_tmp_dir "$tmp"
      echo "Error: failed to back up existing $prefix_dir/libexec/bats-core" >&2
      return 1
    fi
    had_libexec=1
  fi
  if [ -e "$prefix_dir/lib/bats-core" ] || [ -L "$prefix_dir/lib/bats-core" ]; then
    mkdir -p "$backup_dir"
    if ! cp -RPp "$prefix_dir/lib/bats-core" "$backup_dir/lib-bats-core"; then
      _cleanup_tmp_dir "$tmp"
      echo "Error: failed to back up existing $prefix_dir/lib/bats-core" >&2
      return 1
    fi
    had_lib=1
  fi

  if ! rm -rf "$prefix_dir/libexec/bats-core" "$prefix_dir/lib/bats-core"; then
    _rollback_bats_prefix "$prefix_dir" "$binary" "$backup_dir" "$had_bin" "$had_libexec" "$had_lib"
    _cleanup_tmp_dir "$tmp"
    echo "Error: failed to clean existing bats-core libexec/lib under $prefix_dir" >&2
    return 1
  fi
  if ! bash "$installer" "$prefix_dir" >&2; then
    _rollback_bats_prefix "$prefix_dir" "$binary" "$backup_dir" "$had_bin" "$had_libexec" "$had_lib"
    _cleanup_tmp_dir "$tmp"
    echo "Error: bats-core install.sh failed" >&2
    return 1
  fi

  local installed_bin="$prefix_dir/bin/$binary"
  if [ ! -x "$installed_bin" ] || ! bats_matches_version "$installed_bin" "$version"; then
    _rollback_bats_prefix "$prefix_dir" "$binary" "$backup_dir" "$had_bin" "$had_libexec" "$had_lib"
    _cleanup_tmp_dir "$tmp"
    echo "Error: expected bats executable (exact version $version) not found after install: $installed_bin" >&2
    return 1
  fi
  _cleanup_tmp_dir "$tmp"
  printf '%s\n' "$installed_bin"
}

resolve_bats_binary() {
  local manifest="$1"
  local tools_dir=""
  if [ "$#" -ge 2 ]; then
    tools_dir="$2"
  elif [ "${AGENT_TRUNK_TEST_TOOLS_DIR+x}" = "x" ]; then
    tools_dir="$AGENT_TRUNK_TEST_TOOLS_DIR"
  else
    local home_dir="${HOME:-}"
    validate_bats_tools_dir "$home_dir" || return 1
    while [ "$home_dir" != "/" ] && [ "${home_dir%/}" != "$home_dir" ]; do
      home_dir="${home_dir%/}"
    done
    tools_dir="$home_dir/.local"
  fi
  validate_bats_tools_dir "$tools_dir" || return 1
  while [ "$tools_dir" != "/" ] && [ "${tools_dir%/}" != "$tools_dir" ]; do
    tools_dir="${tools_dir%/}"
  done

  local meta="" version="" _base_url="" _asset_file="" _sha256="" binary=""
  if ! meta="$(read_release_asset "$manifest" any)"; then
    echo "Error: failed to read BATS release manifest: $manifest" >&2
    return 1
  fi
  {
    IFS= read -r version
    IFS= read -r _base_url
    IFS= read -r _asset_file
    IFS= read -r _sha256
    IFS= read -r binary
  } <<< "$meta"

  local cand="$tools_dir/bin/$binary"
  if [ -x "$cand" ]; then
    if bats_matches_version "$cand" "$version"; then
      printf '%s\n' "$cand"
      return 0
    fi
    echo "[release] Ignoring bats at $cand (requires exact pinned version $version); reinstalling into $tools_dir..." >&2
    install_bats_from_manifest "$manifest" "$tools_dir"
    return $?
  fi

  install_bats_from_manifest "$manifest" "$tools_dir"
}

is_valid_preset_name() {
  local name="${1-}"
  [ -n "$name" ] || return 1
  case "$name" in
    *$'\n'*|*$'\r'*) return 1 ;;
  esac
  printf '%s\n' "$name" | LC_ALL=C grep -Eq '^[A-Za-z0-9][A-Za-z0-9_-]*$'
}

validate_preset_name() {
  local name="${1-}"
  if [ -z "$name" ]; then
    ui_err "preset name is empty (allowed pattern: ^[A-Za-z0-9][A-Za-z0-9_-]*$)."
    exit 1
  fi
  case "$name" in
    *$'\n'*|*$'\r'*)
      ui_err "invalid preset name: '$name' (newlines are not allowed)"
      exit 1
      ;;
  esac
  if ! printf '%s\n' "$name" | LC_ALL=C grep -Eq '^[A-Za-z0-9][A-Za-z0-9_-]*$'; then
    ui_err "invalid preset name: '$name' (allowed pattern: ^[A-Za-z0-9][A-Za-z0-9_-]*$)"
    exit 1
  fi
}

normalize_response_lang() {
  local raw="${1-}"
  case "$raw" in
    *$'\n'*|*$'\r'*)
      ui_err "invalid --lang value: '$raw' (expected: auto, en, ja)"
      exit 1
      ;;
  esac
  local val="$raw"
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  val="$(printf '%s' "$val" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  case "$val" in
    auto|en|ja)
      printf '%s\n' "$val"
      ;;
    *)
      ui_err "invalid --lang value: '$raw' (expected: auto, en, ja)"
      exit 1
      ;;
  esac
}

normalize_budget_profile() {
  local raw="${1-}"
  case "$raw" in
    *$'\n'*|*$'\r'*)
      ui_err "invalid --budget-profile value: '$raw' (expected: economy, full)"
      return 1
      ;;
  esac
  local val="$raw"
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  val="$(printf '%s' "$val" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  case "$val" in
    economy|full)
      printf '%s\n' "$val"
      ;;
    *)
      ui_err "invalid --budget-profile value: '$raw' (expected: economy, full)"
      return 1
      ;;
  esac
}

resolve_budget_profile() {
  if [ "${BUDGET_PROFILE_SPECIFIED:-0}" -eq 1 ]; then
    BUDGET_PROFILE="$(normalize_budget_profile "${BUDGET_PROFILE-}")" || exit 1
    return 0
  fi
  if [ -n "${AGENT_TRUNK_BUDGET_PROFILE:-}" ]; then
    BUDGET_PROFILE="$(normalize_budget_profile "$AGENT_TRUNK_BUDGET_PROFILE")" || exit 1
    return 0
  fi
  if [ -n "${SAVED_CONFIG_BUDGET_PROFILE:-}" ]; then
    local saved_bp=""
    if saved_bp="$(normalize_budget_profile "$SAVED_CONFIG_BUDGET_PROFILE" 2>/dev/null)"; then
      BUDGET_PROFILE="$saved_bp"
      return 0
    fi
    ui_warn "saved budgetProfile '${SAVED_CONFIG_BUDGET_PROFILE}' in config.json is invalid; falling back to 'economy'."
  fi
  BUDGET_PROFILE="economy"
}

normalize_backlog_threshold() {
  local raw="${1-}"
  case "$raw" in
    *$'\n'*|*$'\r'*)
      ui_err "invalid --backlog-threshold value: '$raw' (expected integer >= 1)"
      return 1
      ;;
  esac
  local val="$raw"
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  if [[ "$val" =~ ^[1-9][0-9]{0,8}$ ]]; then
    printf '%s\n' "$val"
    return 0
  fi
  ui_err "invalid --backlog-threshold value: '$raw' (expected integer >= 1)"
  return 1
}

resolve_backlog_threshold() {
  if [ "${BACKLOG_THRESHOLD_SPECIFIED:-0}" -eq 1 ]; then
    BACKLOG_THRESHOLD="$(normalize_backlog_threshold "${BACKLOG_THRESHOLD-}")" || exit 1
    return 0
  fi
  if [ -n "${AGENT_TRUNK_BACKLOG_THRESHOLD:-}" ]; then
    BACKLOG_THRESHOLD="$(normalize_backlog_threshold "$AGENT_TRUNK_BACKLOG_THRESHOLD")" || exit 1
    return 0
  fi
  if [ -n "${SAVED_CONFIG_BACKLOG_THRESHOLD:-}" ]; then
    local saved_th=""
    if saved_th="$(normalize_backlog_threshold "$SAVED_CONFIG_BACKLOG_THRESHOLD" 2>/dev/null)"; then
      BACKLOG_THRESHOLD="$saved_th"
      return 0
    fi
    ui_warn "saved backlogThreshold '${SAVED_CONFIG_BACKLOG_THRESHOLD}' in config.json is invalid; falling back to '3'."
  fi
  BACKLOG_THRESHOLD="3"
}

normalize_backlog_auto_trigger() {
  local raw="${1-}"
  case "$raw" in
    *$'\n'*|*$'\r'*)
      ui_err "invalid --backlog-auto-trigger value: '$raw' (expected: notify, evolve)"
      return 1
      ;;
  esac
  local val="$raw"
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  val="$(printf '%s' "$val" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  case "$val" in
    notify|evolve)
      printf '%s\n' "$val"
      ;;
    *)
      ui_err "invalid --backlog-auto-trigger value: '$raw' (expected: notify, evolve)"
      return 1
      ;;
  esac
}

resolve_backlog_auto_trigger() {
  if [ "${BACKLOG_AUTO_TRIGGER_SPECIFIED:-0}" -eq 1 ]; then
    BACKLOG_AUTO_TRIGGER="$(normalize_backlog_auto_trigger "${BACKLOG_AUTO_TRIGGER-}")" || exit 1
    return 0
  fi
  if [ -n "${AGENT_TRUNK_BACKLOG_AUTO_TRIGGER:-}" ]; then
    BACKLOG_AUTO_TRIGGER="$(normalize_backlog_auto_trigger "$AGENT_TRUNK_BACKLOG_AUTO_TRIGGER")" || exit 1
    return 0
  fi
  if [ -n "${SAVED_CONFIG_BACKLOG_AUTO_TRIGGER:-}" ]; then
    local saved_tr=""
    if saved_tr="$(normalize_backlog_auto_trigger "$SAVED_CONFIG_BACKLOG_AUTO_TRIGGER" 2>/dev/null)"; then
      BACKLOG_AUTO_TRIGGER="$saved_tr"
      return 0
    fi
    ui_warn "saved backlogAutoTrigger '${SAVED_CONFIG_BACKLOG_AUTO_TRIGGER}' in config.json is invalid; falling back to 'notify'."
  fi
  BACKLOG_AUTO_TRIGGER="notify"
}

catalog_file_path() {
  printf '%s\n' "$GENERIC_DIR/presets/catalog.tsv"
}

list_catalog_presets() {
  local catalog_path="${1:-$(catalog_file_path)}"
  [ -f "$catalog_path" ] || return 1
  awk '
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*$/ || substr(line, 1, 1) == "#") next
      n = split(line, f, "\t")
      if (n >= 2 && f[1] == "PRESET" && f[2] != "") {
        print f[2]
      }
    }
  ' "$catalog_path"
}

# Emit tab-separated PRESET metadata for wizard Step 3:
#   preset_id  kind  label  price_range_usd_1m  summary
list_catalog_preset_details() {
  local catalog_path="${1:-$(catalog_file_path)}"
  [ -f "$catalog_path" ] || return 1
  awk -F '\t' '
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*$/ || substr(line, 1, 1) == "#") next
      n = split(line, f, "\t")
      if (n >= 8 && f[1] == "PRESET" && f[2] != "") {
        printf "%s\t%s\t%s\t%s\t%s\n", f[2], f[3], f[5], f[6], f[8]
      }
    }
  ' "$catalog_path"
}

catalog_has_preset() {
  local preset_name="${1-}"
  local catalog_path="${2:-$(catalog_file_path)}"
  [ -n "$preset_name" ] && [ -f "$catalog_path" ] || return 1
  awk -v target="$preset_name" '
    BEGIN { found = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*$/ || substr(line, 1, 1) == "#") next
      n = split(line, f, "\t")
      if (n >= 2 && f[1] == "PRESET" && f[2] == target) {
        found = 1
        exit 0
      }
    }
    END { exit (found ? 0 : 1) }
  ' "$catalog_path"
}

render_catalog_preset_md() {
  local catalog_path="${1-}" preset_name="${2-}" out_path="${3-}"
  if [ -z "$catalog_path" ] || [ ! -f "$catalog_path" ] || [ -z "$preset_name" ] || [ -z "$out_path" ]; then
    ui_err "invalid catalog or preset specification: ${preset_name:-(unset)}"
    return 1
  fi
  mkdir -p "$(dirname "$out_path")"
  local tmp_out emdash
  tmp_out="$(mktemp "$(dirname "$out_path")/.model-map.XXXXXX")" || return 1
  emdash="$(printf '\342\200\224')"
  if ! awk -v pid="$preset_name" -v emdash="$emdash" '
    function fail(msg) {
      print "render_catalog_preset_md: " msg > "/dev/stderr"
      failed = 1
      exit 1
    }
    function require_nonempty_cols(rec_name, arr, count, raw_line,    ci) {
      for (ci = 2; ci <= count; ci++) {
        if (arr[ci] ~ /^[[:space:]]*$/) {
          fail("incomplete " rec_name " row (empty column " ci "): " raw_line)
        }
      }
    }
    function fmt_models(ids,    arr, k, i, mid, out) {
      k = split(ids, arr, "/")
      if (k < 1) fail("empty model_ids")
      out = ""
      for (i = 1; i <= k; i++) {
        mid = arr[i]
        if (mid == "" || !(mid in m_name)) fail("unknown model_id: " mid)
        used[mid] = 1
        out = (i == 1 ? m_name[mid] : out " / " m_name[mid])
      }
      return out
    }
    function fmt_bands(ids,    arr, k, i, mid, b, seen, out) {
      k = split(ids, arr, "/")
      if (k < 1) fail("empty model_ids for band")
      split("", seen)
      out = ""
      for (i = 1; i <= k; i++) {
        mid = arr[i]
        if (mid == "" || !(mid in m_band)) fail("unknown model_id for band: " mid)
        used[mid] = 1
        b = m_band[mid]
        if (!(b in seen)) {
          seen[b] = 1
          out = (out == "" ? "`" b "`" : out " / `" b "`")
        }
      }
      return out
    }
    function expand_tpl(tpl,    out, rest, p1, p2, tok, mid, rep) {
      out = ""
      rest = tpl
      while ((p1 = index(rest, "{")) > 0) {
        out = out substr(rest, 1, p1 - 1)
        rest = substr(rest, p1 + 1)
        p2 = index(rest, "}")
        if (p2 == 0) fail("unclosed token in template: " tpl)
        tok = substr(rest, 1, p2 - 1)
        rest = substr(rest, p2 + 1)
        if (tok == "" || index(tok, "{") > 0) fail("malformed token in template: " tpl)
        mid = tok
        if (!(mid in m_name)) fail("unknown model_id in template: " mid)
        used[mid] = 1
        rep = m_name[mid]
        out = out rep
      }
      out = out rest
      if (index(out, "{") > 0 || index(out, "}") > 0) {
        fail("unresolved token in template: " tpl)
      }
      return out
    }
    function fmt_audit_models(ids,    arr, k, i, mid, piece, out) {
      k = split(ids, arr, "/")
      if (k < 1) fail("empty audit model_ids")
      out = ""
      for (i = 1; i <= k; i++) {
        mid = arr[i]
        if (mid == "" || !(mid in m_name)) fail("unknown audit model_id: " mid)
        used[mid] = 1
        piece = m_vlabel[mid] " " emdash " `" m_name[mid] "`"
        out = (i == 1 ? piece : out " or " piece)
      }
      return out
    }
    BEGIN {
      failed = 0
      model_count = 0
      preset_found = 0
      audit_found = 0
      esc_count = 0
    }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /^[[:space:]]*$/ || substr(line, 1, 1) == "#") next
      n = split(line, f, "\t")
      rec = f[1]
      if (rec == "MODEL") {
        if (n != 10) fail("malformed MODEL row (expected 10 columns): " line)
        require_nonempty_cols("MODEL", f, 10, line)
        mid = f[2]
        if (mid in m_name) fail("duplicate model_id: " mid)
        if (f[7] !~ /^[0-9]+(\.[0-9]+)?$/ || f[8] !~ /^[0-9]+(\.[0-9]+)?$/) {
          fail("invalid MODEL USD/1M price for " mid ": " f[7] "/" f[8])
        }
        model_count++
        model_order[model_count] = mid
        m_name[mid] = f[3]
        m_vlabel[mid] = f[5]
        m_band[mid] = f[6]
        m_in_usd[mid] = f[7]
        m_out_usd[mid] = f[8]
        m_effort[mid] = f[9]
      } else if (rec == "PRESET") {
        if (n != 8) fail("malformed PRESET row (expected 8 columns): " line)
        require_nonempty_cols("PRESET", f, 8, line)
        p_id = f[2]
        if (p_id in p_seen) fail("duplicate preset_id: " p_id)
        p_seen[p_id] = 1
        if (p_id == pid) {
          preset_found = 1
          p_label = f[5]
          p_price = f[6]
          p_impl_vendor = f[7]
          p_desc = f[8]
        }
      } else if (rec == "ROLE") {
        if (n != 6) fail("malformed ROLE row (expected 6 columns): " line)
        require_nonempty_cols("ROLE", f, 6, line)
        rp_id = f[2]
        rk = f[3]
        r_pair = rp_id SUBSEP rk
        if (r_pair in r_seen) fail("duplicate ROLE " rk " for preset: " rp_id)
        r_seen[r_pair] = 1
        if (rp_id == pid) {
          r_has[rk] = 1
          r_ids[rk] = f[4]
          r_alt[rk] = f[5]
          r_tier[rk] = f[6]
        }
      } else if (rec == "ESCALATE") {
        if (n != 5) fail("malformed ESCALATE row (expected 5 columns): " line)
        require_nonempty_cols("ESCALATE", f, 5, line)
        if (f[2] == pid) {
          esc_count++
          e_from[esc_count] = f[3]
          e_to[esc_count] = f[4]
          e_note[esc_count] = f[5]
        }
      } else if (rec == "AUDIT") {
        if (n != 4) fail("malformed AUDIT row (expected 4 columns): " line)
        require_nonempty_cols("AUDIT", f, 4, line)
        ap_id = f[2]
        if (ap_id in a_seen) fail("duplicate AUDIT row for preset: " ap_id)
        a_seen[ap_id] = 1
        if (ap_id == pid) {
          audit_found = 1
          a_t1 = f[3]
          a_t2 = f[4]
        }
      } else {
        fail("unknown catalog record type: " rec)
      }
    }
    END {
      if (failed) exit 1
      if (!preset_found) fail("unknown preset: " pid)
      if (!audit_found) fail("missing AUDIT row for preset: " pid)
      if (esc_count < 1) fail("missing ESCALATE rows for preset: " pid)

      swarm_keys[1] = "commander";      swarm_labels[1] = "Commander"
      swarm_keys[2] = "investigator";   swarm_labels[2] = "Investigator"
      swarm_keys[3] = "implementer";    swarm_labels[3] = "Implementer"
      swarm_keys[4] = "auditor";        swarm_labels[4] = "Auditor (Internal)"
      swarm_keys[5] = "consistency";    swarm_labels[5] = "Consistency"
      swarm_keys[6] = "external_audit"; swarm_labels[6] = "External Audit"
      for (i = 1; i <= 6; i++) {
        if (!(swarm_keys[i] in r_has)) fail("missing required ROLE " swarm_keys[i] " for preset: " pid)
      }
      if (!("till-repo" in r_has)) fail("missing required ROLE till-repo for preset: " pid)
      if (!("grow-roots" in r_has)) fail("missing required ROLE grow-roots for preset: " pid)

      print "# Model Map: `" pid "` (" p_label " " emdash " " p_price " per 1M in/out)"
      print ""
      print "On-demand concrete model map for **Landscaper (Heavy Harness — internal `Swarm`)** and Sealed Independent Audit (" p_desc "). Stored at `~/.agent-trunk/model-map.md` and never injected into always-on target rules; invariants, escalation mechanics, and audit protocols live in `model-routing.md`, `principles.md`, `AUDIT.md`, and `commander/references/swarm-routing.md`."
      print ""
      print "## Swarm Role Assignments"
      print ""
      print "| Role | Default Model | Band | Higher or Reserve | Subagent Abstract Tier |"
      print "| --- | --- | --- | --- | --- |"
      for (i = 1; i <= 6; i++) {
        rk = swarm_keys[i]
        print "| **" swarm_labels[i] "** | **" fmt_models(r_ids[rk]) "** | " fmt_bands(r_ids[rk]) " | " expand_tpl(r_alt[rk]) " | `" r_tier[rk] "` |"
      }
      print ""
      print "## Standalone Specialist Skills"
      print ""
      print "| Specialist Skill | Default Model | Band |"
      print "| --- | --- | --- |"
      print "| `till-repo` | **" fmt_models(r_ids["till-repo"]) "** | " fmt_bands(r_ids["till-repo"]) " |"
      print "| `grow-roots` / `evolve-trunk` | **" fmt_models(r_ids["grow-roots"]) "** | " fmt_bands(r_ids["grow-roots"]) " |"
      print ""
      print "## Two-Failure 0 -> 1 Escalation Mapping"
      print ""
      for (i = 1; i <= esc_count; i++) {
        from_s = fmt_models(e_from[i])
        if (e_to[i] == "-") {
          if (e_note[i] == "-") {
            print "- `" from_s "` -> none"
          } else {
            print "- `" from_s "` -> none (" expand_tpl(e_note[i]) ")"
          }
        } else if (e_note[i] == "-") {
          print "- `" from_s "` -> `" fmt_models(e_to[i]) "`"
        } else {
          print "- `" from_s "` -> `" fmt_models(e_to[i]) "` (" expand_tpl(e_note[i]) ")"
        }
      }
      print ""
      print "## Cross-Vendor External Audit Backend"
      print ""
      print "- **Implementation Vendor**: " p_impl_vendor
      if (a_t1 == a_t2) {
        print "- **External Audit Model(s)**: Tier 1 (budget) / Tier 2 (final-gate): " fmt_audit_models(a_t2)
      } else {
        print "- **External Audit Model(s)**: Tier 1 (budget): " fmt_audit_models(a_t1) " / Tier 2 (final-gate): " fmt_audit_models(a_t2)
      }
      print ""
      print "## Referenced Models (Catalog Metadata)"
      print ""
      print "| Model | Vendor | Band | Reasoning Effort | List Price (USD / 1M in/out) |"
      print "| --- | --- | --- | --- | --- |"
      for (i = 1; i <= model_count; i++) {
        mid = model_order[i]
        if (used[mid]) {
          print "| `" m_name[mid] "` | " m_vlabel[mid] " | `" m_band[mid] "` | `" m_effort[mid] "` | `$" m_in_usd[mid] " / $" m_out_usd[mid] "` |"
        }
      }
    }
  ' "$catalog_path" > "$tmp_out"; then
    rm -f "$tmp_out"
    return 1
  fi
  mv "$tmp_out" "$out_path"
}

list_available_presets() {
  local catalog_path name extra pdir f base
  catalog_path="$(catalog_file_path)"
  {
    printf '%s\n' "host-default"
    if [ -f "$catalog_path" ]; then
      while IFS= read -r name; do
        [ -n "$name" ] || continue
        if is_valid_preset_name "$name"; then
          printf '%s\n' "$name"
        fi
      done < <(list_catalog_presets "$catalog_path")
    fi
    if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
      for extra in "${RESOLVED_EXTRA_DIRS[@]}"; do
        pdir="$extra/presets"
        [ -d "$pdir" ] || continue
        for f in "$pdir"/*.md; do
          [ -f "$f" ] || continue
          base="$(basename "$f" .md)"
          if is_valid_preset_name "$base"; then
            printf '%s\n' "$base"
          fi
        done
      done
    fi
  } | LC_ALL=C sort -u
}

_lookup_preset_path() {
  local preset_name="$1"
  RESOLVED_PRESET_FILE=""
  RESOLVED_PRESET_SOURCE=""
  RESOLVED_PRESET_KIND=""

  if [ "$preset_name" = "host-default" ]; then
    RESOLVED_PRESET_SOURCE="host-default"
    RESOLVED_PRESET_KIND="none"
    return 0
  fi

  local catalog_path
  catalog_path="$(catalog_file_path)"
  if [ -f "$catalog_path" ] && catalog_has_preset "$preset_name" "$catalog_path"; then
    RESOLVED_PRESET_FILE="$catalog_path"
    RESOLVED_PRESET_SOURCE="built-in"
    RESOLVED_PRESET_KIND="catalog"
  fi
  if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
    local extra candidate
    for extra in "${RESOLVED_EXTRA_DIRS[@]}"; do
      candidate="$extra/presets/${preset_name}.md"
      if [ -f "$candidate" ]; then
        RESOLVED_PRESET_FILE="$candidate"
        RESOLVED_PRESET_SOURCE="overlay"
        RESOLVED_PRESET_KIND="file"
      fi
    done
  fi
}

resolve_preset_file() {
  ACTIVE_PRESET=""
  RESOLVED_PRESET_FILE=""
  RESOLVED_PRESET_SOURCE=""
  RESOLVED_PRESET_KIND=""

  local supports_rules=0
  if any_selected_target_supports_managed_rules; then
    supports_rules=1
  fi

  if [ "$supports_rules" -eq 0 ] && [ "${PRESET_SPECIFIED:-0}" -ne 1 ]; then
    return 0
  fi

  local from_saved_config=0
  if [ "${PRESET_SPECIFIED:-0}" -eq 1 ]; then
    ACTIVE_PRESET="$PRESET_NAME"
  elif [ -n "${PRESET_NAME:-}" ]; then
    ACTIVE_PRESET="$PRESET_NAME"
  elif [ -n "${AGENT_TRUNK_PRESET:-}" ]; then
    ACTIVE_PRESET="$AGENT_TRUNK_PRESET"
  elif [ "$supports_rules" -eq 1 ] && [ -n "${SAVED_CONFIG_PRESET:-}" ]; then
    if is_valid_preset_name "$SAVED_CONFIG_PRESET"; then
      ACTIVE_PRESET="$SAVED_CONFIG_PRESET"
      from_saved_config=1
    else
      ui_warn "saved preset '${SAVED_CONFIG_PRESET}' in config.json not found; falling back to 'host-default'."
      ACTIVE_PRESET="host-default"
    fi
  else
    ACTIVE_PRESET="host-default"
  fi

  validate_preset_name "$ACTIVE_PRESET"

  if [ "$from_saved_config" -eq 1 ] && [ "${SAVED_CONFIG_PRESET_SOURCE:-}" = "custom override" ]; then
    ui_warn "saved legacy custom override for '${ACTIVE_PRESET}' is no longer maintained by the wizard; regenerating base map (customize via --extra-dir/presets/<name>.md or edit ~/.agent-trunk/model-map.md)."
  fi

  _lookup_preset_path "$ACTIVE_PRESET"

  if [ "$RESOLVED_PRESET_KIND" != "none" ] && [ -z "$RESOLVED_PRESET_FILE" ] && [ "$from_saved_config" -eq 1 ]; then
    ui_warn "saved preset '${ACTIVE_PRESET}' in config.json not found; falling back to 'host-default'."
    ACTIVE_PRESET="host-default"
    from_saved_config=0
    _lookup_preset_path "$ACTIVE_PRESET"
  fi

  if [ "$RESOLVED_PRESET_KIND" != "none" ] && [ -z "$RESOLVED_PRESET_FILE" ]; then
    local avail
    avail="$(list_available_presets | awk 'NR==1{s=$0} NR>1{s=s ", " $0} END{print s}')"
    ui_err "preset '${ACTIVE_PRESET}' not found."
    if [ -n "$avail" ]; then
      echo "  Available presets: $avail" >&2
    else
      echo "  Available presets: (none)" >&2
    fi
    exit 1
  fi
}

materialize_generated_rules() {
  local trunk_home="${1:-${TRUNK_HOME_DIR:-}}"
  if [ -z "$trunk_home" ]; then
    trunk_home="$(get_agent_trunk_home)" || return 1
  fi
  local generated_rules_dir="$trunk_home/generated/rules"
  local legacy_generated_preset="$generated_rules_dir/model-preset.md"
  local model_map_path="$trunk_home/model-map.md"
  local generated_lang="$generated_rules_dir/response-language.md"

  GENERATED_PRESET_PATH=""
  GENERATED_LANG_PATH=""

  # Always remove legacy always-on generated/rules/model-preset.md artifact.
  rm -f "$legacy_generated_preset"

  local preset_kind="${RESOLVED_PRESET_KIND:-none}"
  if [ "$preset_kind" = "none" ] || [ "${ACTIVE_PRESET:-host-default}" = "host-default" ]; then
    rm -f "$model_map_path"
    RESOLVED_PRESET_SOURCE="host-default"
    GENERATED_PRESET_PATH=""
  elif [ "$preset_kind" = "catalog" ]; then
    if [ -z "${RESOLVED_PRESET_FILE:-}" ] || [ ! -f "$RESOLVED_PRESET_FILE" ]; then
      ui_err "model catalog file is not resolved: ${ACTIVE_PRESET:-(unset)}"
      return 1
    fi
    mkdir -p "$trunk_home"
    if ! render_catalog_preset_md "$RESOLVED_PRESET_FILE" "$ACTIVE_PRESET" "$model_map_path"; then
      return 1
    fi
    RESOLVED_PRESET_SOURCE="built-in"
    GENERATED_PRESET_PATH="$model_map_path"
  else
    if [ -z "${RESOLVED_PRESET_FILE:-}" ] || [ ! -f "$RESOLVED_PRESET_FILE" ]; then
      ui_err "model preset file is not resolved: ${ACTIVE_PRESET:-(unset)}"
      return 1
    fi
    mkdir -p "$trunk_home"
    local tmp_ov_map
    tmp_ov_map="$(mktemp "$trunk_home/.model-map.XXXXXX")" || return 1
    if ! cp "$RESOLVED_PRESET_FILE" "$tmp_ov_map"; then
      rm -f "$tmp_ov_map"
      return 1
    fi
    mv "$tmp_ov_map" "$model_map_path"
    RESOLVED_PRESET_SOURCE="overlay"
    GENERATED_PRESET_PATH="$model_map_path"
  fi

  local response_lang="${RESPONSE_LANG:-auto}"
  if [ "$response_lang" = "en" ] || [ "$response_lang" = "ja" ]; then
    mkdir -p "$generated_rules_dir"
    write_response_language_rule "$response_lang" "$generated_lang"
    GENERATED_LANG_PATH="$generated_lang"
  else
    rm -f "$generated_lang"
    GENERATED_LANG_PATH=""
  fi
}

write_response_language_rule() {
  local lang="$1" out_path="$2"
  local tmp_out
  tmp_out="$(mktemp "$(dirname "$out_path")/.response-language.XXXXXX")"
  case "$lang" in
    en)
      cat <<'EOF' > "$tmp_out"
---
trigger: always_on
description: Preferred response language override (English)
---

# Response Language

Always respond in English unless the user explicitly asks for another language.
EOF
      ;;
    ja)
      cat <<'EOF' > "$tmp_out"
---
trigger: always_on
description: Preferred response language override (Japanese)
---

# Response Language

Always respond in Japanese unless the user explicitly asks for another language.
EOF
      ;;
    *)
      rm -f "$tmp_out"
      ui_err "invalid response language: '$lang' (expected: en, ja)"
      exit 1
      ;;
  esac
  mv "$tmp_out" "$out_path"
}

# Strip leading YAML frontmatter (only when closed by matching ---) and trim outer blank lines.
_strip_rule_frontmatter() {
  awk '
    BEGIN { n = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      n++
      lines[n] = line
    }
    END {
      start = 1
      if (n >= 2 && lines[1] == "---") {
        for (i = 2; i <= n; i++) {
          if (lines[i] == "---") {
            start = i + 1
            break
          }
        }
      }
      while (start <= n && lines[start] == "") start++
      finish = n
      while (finish >= start && lines[finish] == "") finish--
      for (i = start; i <= finish; i++) {
        print lines[i]
      }
    }
  ' "$1"
}

# Usage:
#   sync_managed_rules_file <dest_file> <rule_file_1> [<rule_file_2> ...]
# Pure POSIX awk single-file managed rules block synchronizer:
#   - Creates <dest_file> when absent
#   - Replaces only the managed block when present (no write / no .bak if unchanged)
#   - Backs up (.bak) and appends to existing user file without markers (preserving 100% of existing content)
#   - Fails closed (returns 1 with warning, zero file mutations) on broken/duplicate/reversed markers
sync_managed_rules_file() {
  if [ "$#" -lt 2 ]; then
    ui_err "sync_managed_rules_file requires a destination path and at least one rule file."
    return 1
  fi
  local dest="$1"
  shift 1

  if [ -z "$dest" ]; then
    ui_err "sync_managed_rules_file destination path is empty."
    return 1
  fi
  if [ -L "$dest" ]; then
    ui_warn "refusing to update managed rules block on a symbolic link: $dest"
    return 1
  fi
  if [ -d "$dest" ]; then
    ui_warn "refusing to update managed rules block on a directory: $dest"
    return 1
  fi

  local rf
  for rf in "$@"; do
    if [ -z "$rf" ] || [ ! -f "$rf" ]; then
      ui_err "rule file not found for managed block merge: ${rf:-(empty)}"
      return 1
    fi
  done

  local begin_marker="<!-- BEGIN agent-trunk managed rules -->"
  local end_marker="<!-- END agent-trunk managed rules -->"

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  local block_file="$tmp_dir/block.md"
  local body_file="$tmp_dir/body.md"
  local first_body=1
  printf '%s\n' "$begin_marker" > "$block_file"
  for rf in "$@"; do
    _strip_rule_frontmatter "$rf" > "$body_file"
    if grep -qF -- "$begin_marker" "$body_file" || grep -qF -- "$end_marker" "$body_file"; then
      ui_err "source rule file contains reserved managed-block marker: $rf"
      rm -rf "$tmp_dir"
      return 1
    fi
    if [ -s "$body_file" ]; then
      if [ "$first_body" -eq 0 ]; then
        printf '\n---\n\n' >> "$block_file"
      fi
      cat "$body_file" >> "$block_file"
      first_body=0
    fi
  done
  printf '%s\n' "$end_marker" >> "$block_file"

  local dest_dir
  dest_dir="$(dirname "$dest")"

  if [ ! -e "$dest" ]; then
    mkdir -p "$dest_dir"
    local tmp_new
    tmp_new="$(mktemp "$dest_dir/.managed-rules.XXXXXX")"
    cat "$block_file" > "$tmp_new"
    mv "$tmp_new" "$dest"
    rm -rf "$tmp_dir"
    _bump_deploy_stat "rules" "new"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "[write]  $dest"
    fi
    return 0
  fi

  local scan_res begin_count end_count begin_line end_line malformed
  scan_res="$(awk -v bm="$begin_marker" -v em="$end_marker" '
    BEGIN { bc = 0; ec = 0; bl = 0; el = 0; mal = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      has_b = (index(line, bm) > 0)
      has_e = (index(line, em) > 0)
      if (has_b && has_e) {
        bc++; ec++; mal = 1
      } else if (has_b) {
        bc++
        if (bl == 0) bl = NR
        if (line != bm) mal = 1
      } else if (has_e) {
        ec++
        if (el == 0) el = NR
        if (line != em) mal = 1
      }
    }
    END { printf "%d %d %d %d %d\n", bc, ec, bl, el, mal }
  ' "$dest")"
  read -r begin_count end_count begin_line end_line malformed <<< "$scan_res"

  if [ "$malformed" -ne 0 ] \
     || [ "$begin_count" -gt 1 ] \
     || [ "$end_count" -gt 1 ] \
     || [ "$begin_count" -ne "$end_count" ] \
     || { [ "$begin_count" -eq 1 ] && [ "$begin_line" -ge "$end_line" ]; }; then
    rm -rf "$tmp_dir"
    ui_warn "corrupt managed-block markers (missing, duplicate, reversed, or inline); aborted update to protect user file: $dest"
    return 1
  fi

  local tmp_out
  tmp_out="$(mktemp "$dest_dir/.managed-rules.XXXXXX")"

  if [ "$begin_count" -eq 1 ] && [ "$end_count" -eq 1 ]; then
    BLOCK_PATH="$block_file" awk -v bl="$begin_line" -v el="$end_line" '
      BEGIN { bp = ENVIRON["BLOCK_PATH"] }
      NR < bl { print; next }
      NR == bl {
        while ((getline bline < bp) > 0) {
          print bline
        }
        close(bp)
        next
      }
      NR > el { print }
    ' "$dest" > "$tmp_out"

    if cmp -s "$dest" "$tmp_out"; then
      rm -f "$tmp_out"
      rm -rf "$tmp_dir"
      _bump_deploy_stat "rules" "ok"
      return 0
    fi

    mv "$tmp_out" "$dest"
    rm -rf "$tmp_dir"
    _bump_deploy_stat "rules" "upd"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "[update] $dest"
    fi
    return 0
  fi

  # Existing user file with no managed markers: back up (.bak) and append block preserving 100% of existing bytes.
  local ts="${TIMESTAMP:-$(date +%Y%m%d_%H%M%S)}"
  local bak
  bak="$(make_backup_path "${dest}.${ts}" ".bak")"
  cp -p "$dest" "$bak"
  _bump_deploy_stat "rules" "bak"
  echo "[backup] $bak"

  if [ -s "$dest" ]; then
    local ends_nl=1 last_blank=0
    if [ "$(tail -c 1 "$dest" | wc -l | tr -d ' ')" -eq 0 ]; then
      ends_nl=0
    else
      last_blank="$(awk '{ line = $0; sub(/\r$/, "", line) } END { print (NR > 0 && line == "" ? 1 : 0) }' "$dest")"
    fi
    {
      cat "$dest"
      if [ "$ends_nl" -eq 0 ]; then
        printf '\n\n'
      elif [ "$last_blank" -eq 0 ]; then
        printf '\n'
      fi
      cat "$block_file"
    } > "$tmp_out"
  else
    cat "$block_file" > "$tmp_out"
  fi

  mv "$tmp_out" "$dest"
  rm -rf "$tmp_dir"
  _bump_deploy_stat "rules" "new"
  if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
    echo "[append] $dest"
  fi
}

# Usage:
#   sync_overlay_managed_rules_file <dest_file> <generic_dir> [<generated_lang_path>]
# Collects templates/generic/rules/*.md + RESOLVED_EXTRA_DIRS/rules/*.md (last wins) + optional
# generated response-language.md in deterministic canonical order and synchronizes them into
# a single managed-block target file via sync_managed_rules_file. Pure POSIX (no python3/node/Bash 4+).
# Never injects concrete model maps (model-preset.md / model-map.md) into always-on target rules.
sync_overlay_managed_rules_file() {
  local dest_file="${1-}"
  local generic_dir="${2-}"
  local lang_path="${3-}"

  if [ -z "$dest_file" ] || [ -z "$generic_dir" ] || [ ! -d "$generic_dir/rules" ]; then
    ui_err "invalid arguments to sync_overlay_managed_rules_file."
    return 1
  fi

  local tmp_ov
  tmp_ov="$(mktemp -d)"
  local raw_map="$tmp_ov/raw_map.tsv"
  local resolved_map="$tmp_ov/resolved_map.tsv"
  local rest_names="$tmp_ov/rest_names.txt"
  : > "$raw_map"

  local _src _f _base
  for _f in "$generic_dir/rules"/*.md; do
    [ -f "$_f" ] || continue
    _base="$(basename "$_f")"
    printf '%s\t%s\n' "$_base" "$_f" >> "$raw_map"
  done

  if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
    for _src in "${RESOLVED_EXTRA_DIRS[@]}"; do
      [ -d "$_src/rules" ] || continue
      for _f in "$_src/rules"/*.md; do
        [ -f "$_f" ] || continue
        _base="$(basename "$_f")"
        printf '%s\t%s\n' "$_base" "$_f" >> "$raw_map"
      done
    done
  fi

  if [ -n "$lang_path" ] && [ -f "$lang_path" ]; then
    printf '%s\t%s\n' "response-language.md" "$lang_path" >> "$raw_map"
  fi

  awk -F '\t' '
    NF >= 2 {
      name = $1
      path = substr($0, length(name) + 2)
      if (!(name in seen)) {
        seen[name] = 1
        order[++cnt] = name
      }
      val[name] = path
    }
    END {
      for (i = 1; i <= cnt; i++) {
        k = order[i]
        printf "%s\t%s\n", k, val[k]
      }
    }
  ' "$raw_map" > "$resolved_map"

  local priority_names=("principles.md" "model-routing.md" "roots.md" "response-language.md")
  local ordered_files=()
  local pname ppath
  for pname in "${priority_names[@]}"; do
    ppath="$(awk -F '\t' -v target="$pname" '$1 == target { print substr($0, length($1) + 2); exit }' "$resolved_map")"
    if [ -n "$ppath" ]; then
      ordered_files+=("$ppath")
    fi
  done

  awk -F '\t' '
    $1 != "principles.md" && $1 != "model-routing.md" && $1 != "roots.md" && $1 != "response-language.md" {
      print $1
    }
  ' "$resolved_map" | LC_ALL=C sort > "$rest_names"

  while IFS= read -r pname; do
    [ -n "$pname" ] || continue
    ppath="$(awk -F '\t' -v target="$pname" '$1 == target { print substr($0, length($1) + 2); exit }' "$resolved_map")"
    if [ -n "$ppath" ]; then
      ordered_files+=("$ppath")
    fi
  done < "$rest_names"

  rm -rf "$tmp_ov"

  if [ "${#ordered_files[@]}" -eq 0 ]; then
    ui_err "no rule files found to merge into managed block: $generic_dir/rules"
    return 1
  fi

  sync_managed_rules_file "$dest_file" "${ordered_files[@]}"
}

# Render a TSV table (header row on line 1, data rows on lines 2+) as either:
#   - Rich TTY rounded Unicode titled box (when UI_RICH=1)
#   - Pure ASCII +---+ grid (when UI_RICH=0; zero ANSI, zero Unicode box chars)
# Usage: printf 'H1\tH2\n...' | _ui_render_tsv_table <title> <show_header_in_rich:0|1>
_ui_render_tsv_table() {
  local title="$1"
  local show_hdr_rich="${2:-1}"
  awk -F '\t' \
    -v rich="$UI_RICH" \
    -v title="$title" \
    -v show_hdr_rich="$show_hdr_rich" \
    -v tl="$UI_TL" -v tr="$UI_TR" -v bl="$UI_BL" -v br="$UI_BR" \
    -v hl="$UI_HLINE" -v vl="$UI_VLINE" \
    -v c_cyan="$UI_CYAN" -v c_bold="$UI_BOLD" -v c_dim="$UI_DIM" -v c_reset="$UI_RESET" '
    function rep(ch, n,    s, i) {
      s = ""
      for (i = 0; i < n; i++) s = s ch
      return s
    }
    function pad_r(s, w) {
      if (length(s) >= w) return s
      return s rep(" ", w - length(s))
    }
    BEGIN { rows = 0; ncols = 0 }
    {
      rows++
      if (NF > ncols) ncols = NF
      for (j = 1; j <= NF; j++) {
        cell[rows, j] = $j
        if (length($j) > w[j]) w[j] = length($j)
      }
    }
    END {
      if (rows < 2 || ncols < 1) exit
      if (rich == 1) {
        inner_w = 2
        for (j = 1; j <= ncols; j++) {
          inner_w += w[j]
          if (j < ncols) inner_w += 2
        }
        min_w = length(title) + 5
        if (inner_w < min_w) {
          w[ncols] += (min_w - inner_w)
          inner_w = min_w
        }
        printf "%s%s%s %s%s%s%s %s%s%s\n", \
          c_cyan, tl, hl, c_bold, title, c_reset, c_cyan, rep(hl, inner_w - length(title) - 3), tr, c_reset
        if (show_hdr_rich == 1) {
          printf "%s%s%s ", c_cyan, vl, c_reset
          for (j = 1; j <= ncols; j++) {
            printf "%s%s%s", c_bold, pad_r(cell[1, j], w[j]), c_reset
            if (j < ncols) printf "  "
          }
          printf " %s%s%s\n", c_cyan, vl, c_reset
          printf "%s%s%s %s", c_cyan, vl, c_reset, c_dim
          for (j = 1; j <= ncols; j++) {
            printf "%s", rep(hl, w[j])
            if (j < ncols) printf "  "
          }
          printf "%s %s%s%s\n", c_reset, c_cyan, vl, c_reset
        }
        for (i = 2; i <= rows; i++) {
          printf "%s%s%s ", c_cyan, vl, c_reset
          for (j = 1; j <= ncols; j++) {
            val = pad_r(cell[i, j], w[j])
            if (j == 1 && show_hdr_rich == 0) {
              printf "%s%s%s", c_dim, val, c_reset
            } else {
              printf "%s", val
            }
            if (j < ncols) printf "  "
          }
          printf " %s%s%s\n", c_cyan, vl, c_reset
        }
        printf "%s%s%s%s%s\n", c_cyan, bl, rep(hl, inner_w), br, c_reset
      } else {
        print title ":"
        border = "+"
        for (j = 1; j <= ncols; j++) border = border rep("-", w[j] + 2) "+"
        print border
        printf "|"
        for (j = 1; j <= ncols; j++) printf " %s |", pad_r(cell[1, j], w[j])
        printf "\n"
        print border
        for (i = 2; i <= rows; i++) {
          printf "|"
          for (j = 1; j <= ncols; j++) printf " %s |", pad_r(cell[i, j], w[j])
          printf "\n"
        }
        print border
      }
    }
  '
}

print_console_dashboard() {
  local targets_str="" t
  if [ "${#SELECTED_TARGETS[@]}" -gt 0 ]; then
    for t in "${SELECTED_TARGETS[@]}"; do
      if [ -n "$targets_str" ]; then
        targets_str="${targets_str}, ${t}"
      else
        targets_str="$t"
      fi
    done
  fi

  local trunk_home="${TRUNK_HOME_DIR:-}"
  if [ -z "$trunk_home" ] && [ -n "${HOME:-}" ]; then
    trunk_home="${HOME%/}/.agent-trunk"
  fi
  local short_home
  short_home="$(ui_shorten_path "$trunk_home")"
  local budget_val="${BUDGET_PROFILE:-economy}"
  local backlog_hook_val="threshold=${BACKLOG_THRESHOLD:-3}, trigger=${BACKLOG_AUTO_TRIGGER:-notify}"
  local trunk_rules_val preset_val lang_val extra_val
  if any_selected_target_supports_managed_rules; then
    trunk_rules_val="model-agnostic (principles, model-routing, roots)"
    local active_p="${ACTIVE_PRESET:-host-default}"
    if [ "$active_p" = "host-default" ]; then
      preset_val="host-default (use host-selected model)"
    else
      preset_val="${active_p} (${RESOLVED_PRESET_SOURCE:-built-in} -> ${short_home}/model-map.md)"
    fi
    if [ "${RESPONSE_LANG:-auto}" = "auto" ]; then
      lang_val="auto"
    else
      lang_val="${RESPONSE_LANG} (response-language.md)"
    fi
  else
    trunk_rules_val="manual (${targets_str} only)"
    preset_val="N/A (${targets_str} only)"
    lang_val="N/A (${targets_str} only)"
  fi

  if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
    extra_val=""
    local d
    for d in "${RESOLVED_EXTRA_DIRS[@]}"; do
      if [ -n "$extra_val" ]; then
        extra_val="${extra_val}, ${d}"
      else
        extra_val="$d"
      fi
    done
  else
    extra_val="(none)"
  fi

  {
    printf 'Setting\tValue\n'
    printf 'Common Home\t%s\n' "$trunk_home"
    printf 'Target\t%s\n' "$targets_str"
    printf 'Trunk Rules\t%s\n' "$trunk_rules_val"
    printf 'Response Language\t%s\n' "$lang_val"
    printf 'Budget Profile\t%s\n' "$budget_val"
    printf 'Model Map\t%s\n' "$preset_val"
    printf 'Backlog Hook\t%s\n' "$backlog_hook_val"
    printf 'Extra Overlay\t%s\n' "$extra_val"
    if [ -n "${GIT_HOOK_STATUS:-}" ]; then
      printf 'Git Pre-Commit\t%s\n' "$GIT_HOOK_STATUS"
    fi
  } | _ui_render_tsv_table "Setup Summary" 0

  if [ "${#DEPLOY_SUMMARY_ROWS[@]}" -gt 0 ]; then
    echo
    local row
    {
      printf 'Target\tRules\tSkills\tHooks / Extras\n'
      for row in "${DEPLOY_SUMMARY_ROWS[@]}"; do
        printf '%s\n' "$row"
      done
    } | _ui_render_tsv_table "Deployment Changes" 1
  fi

  if any_selected_target_supports_managed_rules && [ "${ACTIVE_PRESET:-host-default}" != "host-default" ]; then
    local deployed_map="${GENERATED_PRESET_PATH:-}"
    if [ -z "$deployed_map" ] && [ -n "$trunk_home" ]; then
      deployed_map="$trunk_home/model-map.md"
    fi
    if [ -n "$deployed_map" ] && [ -f "$deployed_map" ]; then
      local role_tsv
      role_tsv="$(awk '
        function clean_cell(s) {
          gsub(/\*\*/, "", s)
          gsub(/`/, "", s)
          gsub(/<[Bb][Rr][[:space:]]*\/?>/, "; ", s)
          gsub(/—/, "-", s)
          gsub(/–/, "-", s)
          sub(/^[[:space:]]+/, "", s)
          sub(/[[:space:]]+$/, "", s)
          return s
        }
        BEGIN { state = 0; role_idx = 0; model_idx = 0; band_idx = 0; tier_idx = 0; rows = 0 }
        {
          line = $0
          sub(/\r$/, "", line)
          if (state == 0) {
            if (line ~ /^\|/) {
              n = split(line, cols, "|")
              end_col = (cols[n] ~ /^[[:space:]]*$/) ? (n - 1) : n
              r_i = 0; m_i = 0; b_i = 0; t_i = 0
              for (i = 2; i <= end_col; i++) {
                hdr = tolower(clean_cell(cols[i]))
                if (r_i == 0 && hdr == "role") r_i = i
                if (m_i == 0 && index(hdr, "default model") > 0) m_i = i
                if (b_i == 0 && hdr == "band") b_i = i
                if (t_i == 0 && index(hdr, "subagent") > 0 && index(hdr, "tier") > 0) t_i = i
              }
              if (r_i > 0 && m_i > 0 && r_i != m_i) {
                role_idx = r_i; model_idx = m_i; band_idx = b_i; tier_idx = t_i; state = 1
              }
            }
            next
          }
          if (state == 1) {
            if (line ~ /^\|[[:space:]:|-]+$/) { state = 2 }
            else { state = 0; role_idx = 0; model_idx = 0; band_idx = 0; tier_idx = 0 }
            next
          }
          if (state == 2) {
            if (line !~ /^\|/) { state = 3; next }
            n = split(line, cols, "|")
            end_col = (cols[n] ~ /^[[:space:]]*$/) ? (n - 1) : n
            if (role_idx <= end_col && model_idx <= end_col) {
              v1 = clean_cell(cols[role_idx])
              v2 = clean_cell(cols[model_idx])
              v3 = (band_idx > 0 && band_idx <= end_col ? clean_cell(cols[band_idx]) : "-")
              v4 = (tier_idx > 0 && tier_idx <= end_col ? clean_cell(cols[tier_idx]) : "-")
              if (v3 == "") v3 = "-"
              if (v4 == "") v4 = "-"
              if (v1 != "") {
                if (rows == 0) printf "Role\tDefault Model\tBand\tSubagent Tier\n"
                rows++
                printf "%s\t%s\t%s\t%s\n", v1, v2, v3, v4
              }
            }
          }
        }
      ' "$deployed_map")"
      if [ -n "$role_tsv" ]; then
        echo
        printf '%s\n' "$role_tsv" | _ui_render_tsv_table "On-Demand Model Map (${ACTIVE_PRESET} - Landscaper / Heavy Harness)" 1
      fi
    fi
  fi
}

print_next_steps() {
  local step=1
  echo
  if [ "$UI_RICH" -eq 1 ]; then
    printf '%s%sNext Steps%s\n' "$UI_BOLD" "$UI_CYAN" "$UI_RESET"
  else
    echo "Next Steps:"
  fi

  printf '  %d. Initialize a project repository:\n' "$step"
  printf '       ./setup.sh /path/to/your-repo\n'
  printf '     Then ask your agent to run the `till-repo` skill to craft AGENTS.md and sensors,\n'
  printf '     and use the `lamp` skill for daily tasks (Execution Brief -> verification -> Sealed Audit).\n'
  step=$((step + 1))

  if [ "${NEXT_CURSOR_SELECTED:-0}" -eq 1 ]; then
    if [ "${NEXT_CURSOR_CLIPBOARD_OK:-0}" -eq 1 ]; then
      printf '  %d. Paste copied rules (principles.md + roots.md) into Cursor Settings > Rules > User Rules.\n' "$step"
    else
      printf '  %d. Copy templates/generic/rules/{principles.md,roots.md} into Cursor Settings > Rules > User Rules.\n' "$step"
    fi
    if [ "${NEXT_CURSOR_IGNORE_UPDATED:-0}" -eq 1 ]; then
      printf '     Restart Cursor if global ignore patterns do not take effect immediately.\n'
    fi
    step=$((step + 1))
  fi

  if [ "${NEXT_GITLEAKS_MISSING:-0}" -eq 1 ]; then
    case "$(uname -s)" in
      Darwin)
        printf '  %d. Install gitleaks to activate secret scanning: brew install gitleaks\n' "$step"
        ;;
      *)
        printf '  %d. Install gitleaks to activate secret scanning: brew install gitleaks (or download from github.com/gitleaks/gitleaks/releases)\n' "$step"
        ;;
    esac
    step=$((step + 1))
  fi

  if [ "${#RESOLVED_EXTRA_DIRS[@]}" -eq 0 ]; then
    printf '  %d. Layer personal rules/skills anytime with: ./install.sh --extra-dir /path/to/private-overlay\n' "$step"
  fi
}

install_target_overlay() {
  local target_id="$1" config_dir="$2" catalog_path="${3:-$(get_target_catalog_path)}"
  load_target_spec "$target_id" "$catalog_path" || {
    ui_err "unknown target definition: $target_id"
    return 1
  }

  local skills_dir="$config_dir/$TARGET_SPEC_SKILLS_REL_DIR"
  local manifest_json="$config_dir/.agent-trunk-manifest.json"
  local rules_dir=""
  if [ "$TARGET_SPEC_RULES_MODE" = "dir" ]; then
    rules_dir="$config_dir/$TARGET_SPEC_RULES_REL_PATH"
  fi

  mkdir -p "$config_dir"
  local tmp_ov
  tmp_ov="$(mktemp -d)"
  local prev_rules="$tmp_ov/prev_rules"
  local prev_skills="$tmp_ov/prev_skills"
  local new_rules="$tmp_ov/new_rules"
  local new_skills="$tmp_ov/new_skills"
  local extra_rules="$tmp_ov/extra_rules"
  : > "$extra_rules"

  local is_managed=0
  if [ "$(read_manifest_field "$manifest_json" "mode")" = "overlay" ]; then
    is_managed=1
  fi
  if [ "$TARGET_SPEC_RULES_MODE" = "dir" ]; then
    read_manifest_field "$manifest_json" "rules" > "$prev_rules"
    prepare_overlay_dir "$rules_dir" "$is_managed"
  fi
  read_manifest_field "$manifest_json" "skills" > "$prev_skills"
  prepare_overlay_dir "$skills_dir" "$is_managed"

  if [ "$TARGET_SPEC_RULES_MODE" = "dir" ]; then
    if [ "$TARGET_SPEC_SUPPORTS_PRESETS" = "1" ]; then
      if [ -n "${GENERATED_LANG_PATH:-}" ] && [ -f "$GENERATED_LANG_PATH" ]; then
        printf '%s\t%s\t%s\n' "response-language.md" "$GENERATED_LANG_PATH" "[lang]   " >> "$extra_rules"
      fi
    fi
    sync_overlay_kind "$GENERIC_DIR" "$config_dir" "rules" "md" "$rules_dir" "$prev_rules" "$new_rules" "$extra_rules" 0
  fi

  sync_overlay_kind "$GENERIC_DIR" "$config_dir" "skills" "dir" "$skills_dir" "$prev_skills" "$new_skills" "" 0

  if [ "$TARGET_SPEC_SUPPORTS_ALSO_SKILLS" = "1" ] && [ -n "${RESOLVED_ALSO_SKILLS_DIR:-}" ]; then
    mkdir -p "$RESOLVED_ALSO_SKILLS_DIR"
    local also_new_skills="$tmp_ov/also_new_skills"
    sync_overlay_kind "$GENERIC_DIR" "$config_dir" "skills" "dir" "$RESOLVED_ALSO_SKILLS_DIR" "$prev_skills" "$also_new_skills" "" 1
  fi

  if [ "$TARGET_SPEC_RULES_MODE" = "dir" ]; then
    write_overlay_manifest "$manifest_json" "rules:$new_rules" "skills:$new_skills"
  else
    write_overlay_manifest "$manifest_json" "skills:$new_skills"
  fi
  rm -rf "$tmp_ov"

  if [ "$TARGET_SPEC_RULES_MODE" = "managed-file" ]; then
    sync_overlay_managed_rules_file \
      "$config_dir/$TARGET_SPEC_RULES_REL_PATH" \
      "$GENERIC_DIR" \
      "${GENERATED_LANG_PATH:-}"
  fi
}

deploy_target_spec() {
  local target_id="$1" catalog_path="${2:-$(get_target_catalog_path)}"
  load_target_spec "$target_id" "$catalog_path" || {
    ui_err "unknown target definition: $target_id"
    exit 1
  }

  local template_path=""
  if [ -n "$TARGET_SPEC_TEMPLATE_DIR" ]; then
    template_path="$REPO_ROOT/templates/$TARGET_SPEC_TEMPLATE_DIR"
    if [ ! -d "$template_path" ]; then
      ui_err "${TARGET_SPEC_DISPLAY_NAME} template directory not found: $template_path"
      exit 1
    fi
  fi
  if [ "$TARGET_SPEC_RULES_MODE" != "manual" ] && [ ! -d "$GENERIC_DIR/rules" ]; then
    ui_err "rules directory not found: $GENERIC_DIR/rules"
    exit 1
  fi
  if [ ! -d "$GENERIC_DIR/skills" ]; then
    ui_err "skills directory not found: $GENERIC_DIR/skills"
    exit 1
  fi

  local config_dir
  config_dir="$(resolve_target_config_dir "$TARGET_SPEC_CONFIG_REL_DIR" "$HOME")"
  reset_deploy_stats

  if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
    if [ -n "$template_path" ]; then
      echo "agent-trunk ($TARGET_SPEC_ID global): $GENERIC_DIR (adapter: $template_path)"
    else
      echo "agent-trunk ($TARGET_SPEC_ID global): $GENERIC_DIR"
    fi
    if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
      local _extra
      for _extra in "${RESOLVED_EXTRA_DIRS[@]}"; do
        echo "  + overlay: $_extra"
      done
    fi
  fi

  # Invoke directly (not on the LHS of || / if) so set -e remains active inside overlay mutations.
  install_target_overlay "$TARGET_SPEC_ID" "$config_dir" "$catalog_path"

  if [ -n "$TARGET_SPEC_POST_HOOK" ]; then
    local hook_script="$REPO_ROOT/scripts/targets/${TARGET_SPEC_POST_HOOK}.sh"
    if [ ! -f "$hook_script" ]; then
      ui_err "target post-hook script not found: $hook_script"
      exit 1
    fi
    # shellcheck disable=SC1090
    source "$hook_script"
    "post_install_target_${TARGET_SPEC_POST_HOOK}" "$config_dir" "$template_path"
  fi

  local rules_cell skills_cell hooks_cell short_cfg
  if [ "$TARGET_SPEC_RULES_MODE" = "manual" ]; then
    rules_cell="manual"
  else
    rules_cell="$(format_change_counts "$CUR_RULES_NEW" "$CUR_RULES_UPD" "$CUR_RULES_OK" "$CUR_RULES_PRUNE" "$CUR_RULES_BAK")"
  fi
  skills_cell="$(format_change_counts "$CUR_SKILLS_NEW" "$CUR_SKILLS_UPD" "$CUR_SKILLS_OK" "$CUR_SKILLS_PRUNE" "$CUR_SKILLS_BAK")"
  hooks_cell="${CUR_HOOK_STATUS:--}"
  short_cfg="$(ui_shorten_path "$config_dir")"

  printf '  %s%s%s %-18s %s%-22s%s rules: %-12s skills: %-10s hooks: %s\n' \
    "$UI_CYAN" "$UI_ARROW" "$UI_RESET" \
    "$TARGET_SPEC_DISPLAY_NAME" \
    "$UI_DIM" "$short_cfg" "$UI_RESET" \
    "$rules_cell" "$skills_cell" "$hooks_cell"

  DEPLOY_SUMMARY_ROWS+=("$(printf '%s\t%s\t%s\t%s' "$TARGET_SPEC_ID" "$rules_cell" "$skills_cell" "$hooks_cell")")
}
