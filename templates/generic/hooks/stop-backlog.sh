#!/bin/sh
# Zero-token Stop hook trigger for evolution backlog and Git governance cadence.
# Pure POSIX sh + awk (no python3/node required). Never blocks session exit on hook errors.
#
# Triggers when EITHER:
#   1. Pending entries matching ^## \[[0-9]{4}-[0-9]{2}-[0-9]{2}\]( |$) outside code fences
#      across <AGENT_TRUNK_HOME>/evolution/backlog.md and (if already opted in)
#      <git-root>/.agents/evolution/backlog.md reach backlogThreshold (default: 3), OR
#   2. First-parent commits since last governance/Polar Star commit
#      (AGENTS.md, AUDIT.md, .agents/rules) reach reviewCadence (default: 8; 0 disables).
#
# Protocols:
#   --protocol plain      (default): 1-line text reminder when triggered
#   --protocol hook-stop           : {"systemMessage":"..."} (notify) | {"decision":"block","reason":"..."} (evolve)
#   --protocol followup            : {} on stdout + 1-line reminder on stderr (notify) | {"followup_message":"..."} (evolve)
#
# Loop guard: exits silently (0) when AGENT_TRUNK_STOP_HOOK_ACTIVE=1 or stdin JSON has
# "stop_hook_active": true or "loop_count": <integer >= 1>.

protocol="plain"
cli_threshold=""
cli_trigger=""
cli_backlog=""
cli_cadence=""
cli_repo=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --protocol)
      if [ "$#" -lt 2 ]; then
        echo "stop-backlog.sh: missing value for --protocol" >&2
        exit 0
      fi
      protocol="$2"
      shift 2
      ;;
    --protocol=*)
      protocol="${1#--protocol=}"
      shift
      ;;
    --threshold)
      if [ "$#" -lt 2 ]; then
        echo "stop-backlog.sh: missing value for --threshold" >&2
        exit 0
      fi
      cli_threshold="$2"
      shift 2
      ;;
    --threshold=*)
      cli_threshold="${1#--threshold=}"
      shift
      ;;
    --auto-trigger)
      if [ "$#" -lt 2 ]; then
        echo "stop-backlog.sh: missing value for --auto-trigger" >&2
        exit 0
      fi
      cli_trigger="$2"
      shift 2
      ;;
    --auto-trigger=*)
      cli_trigger="${1#--auto-trigger=}"
      shift
      ;;
    --backlog)
      if [ "$#" -lt 2 ]; then
        echo "stop-backlog.sh: missing value for --backlog" >&2
        exit 0
      fi
      cli_backlog="$2"
      shift 2
      ;;
    --backlog=*)
      cli_backlog="${1#--backlog=}"
      shift
      ;;
    --cadence)
      if [ "$#" -lt 2 ]; then
        echo "stop-backlog.sh: missing value for --cadence" >&2
        exit 0
      fi
      cli_cadence="$2"
      shift 2
      ;;
    --cadence=*)
      cli_cadence="${1#--cadence=}"
      shift
      ;;
    --repo)
      if [ "$#" -lt 2 ]; then
        echo "stop-backlog.sh: missing value for --repo" >&2
        exit 0
      fi
      cli_repo="$2"
      shift 2
      ;;
    --repo=*)
      cli_repo="${1#--repo=}"
      shift
      ;;
    *)
      echo "stop-backlog.sh: unknown argument '$1'" >&2
      exit 0
      ;;
  esac
done

case "$protocol" in
  plain|hook-stop|followup) ;;
  *)
    echo "stop-backlog.sh: invalid --protocol '$protocol' (expected plain, hook-stop, or followup)" >&2
    exit 0
    ;;
esac

if [ "${AGENT_TRUNK_STOP_HOOK_ACTIVE:-0}" = "1" ]; then
  exit 0
fi

stdin_cwd=""
# Read optional hook payload from stdin when piped; abort immediately on stop_hook_active: true or loop_count >= 1.
if [ ! -t 0 ]; then
  stdin_payload="$(cat 2>/dev/null || true)"
  if [ -n "$stdin_payload" ]; then
    stop_active="$(printf '%s\n' "$stdin_payload" | awk '
      BEGIN { found = 0 }
      {
        line = $0
        sub(/\r$/, "", line)
        if (line ~ /"stop_hook_active"[[:space:]]*:[[:space:]]*true([[:space:],}]|$)/ ||
            line ~ /"loop_count"[[:space:]]*:[[:space:]]*[1-9][0-9]*([[:space:],}]|$)/) {
          found = 1
          exit
        }
      }
      END { print found }
    ')"
    if [ "$stop_active" = "1" ]; then
      exit 0
    fi
    stdin_cwd="$(printf '%s\n' "$stdin_payload" | awk '
      {
        line = $0
        sub(/\r$/, "", line)
        if (match(line, /"cwd"[[:space:]]*:[[:space:]]*"/)) {
          rest = substr(line, RSTART + RLENGTH)
          out = ""
          i = 1
          n = length(rest)
          while (i <= n) {
            c = substr(rest, i, 1)
            if (c == "\\") {
              if (i < n) {
                nx = substr(rest, i + 1, 1)
                if (nx == "\\" || nx == "\"" || nx == "/") {
                  out = out nx
                } else {
                  out = ""
                  break
                }
                i += 2
                continue
              }
              out = ""
              break
            }
            if (c == "\"") {
              print out
              exit
            }
            out = out c
            i++
          }
        }
      }
    ')"
  fi
fi

# Resolve common home (fail-safe: exit 0 silently on invalid override).
trunk_home=""
if [ "${AGENT_TRUNK_HOME+x}" = "x" ]; then
  raw_home="$AGENT_TRUNK_HOME"
  case "$raw_home" in
    ""|[[:space:]]*|*[[:space:]]|*[[:cntrl:]]*) exit 0 ;;
    /*) ;;
    *) exit 0 ;;
  esac
  case "/$raw_home/" in
    */../*|*/./*) exit 0 ;;
  esac
  trunk_home="${raw_home%/}"
  [ -n "$trunk_home" ] || exit 0
elif [ -n "${HOME:-}" ]; then
  trunk_home="${HOME%/}/.agent-trunk"
fi

read_config_field() {
  cfg="$1"
  key="$2"
  [ -n "$cfg" ] && [ -f "$cfg" ] || return 0
  awk -v field="$key" '
    BEGIN { pat = "\"" field "\"" }
    {
      line = $0
      sub(/\r$/, "", line)
      sub(/^[[:space:]]+/, "", line)
      if (index(line, pat ":") == 1) {
        rest = substr(line, length(pat) + 2)
        sub(/^[[:space:]]+/, "", rest)
        if (substr(rest, 1, 1) == "\"") {
          sub(/^"/, "", rest)
          sub(/",?[[:space:]]*$/, "", rest)
          print rest
          exit
        }
        sub(/,?[[:space:]]*$/, "", rest)
        print rest
        exit
      }
    }
  ' "$cfg"
}

is_pos_int() {
  case "$1" in
    ""|0*|*[!0-9]*) return 1 ;;
  esac
  [ "${#1}" -le 9 ] || return 1
  return 0
}

is_non_neg_int() {
  if [ "$1" = "0" ]; then
    return 0
  fi
  is_pos_int "$1"
}

trim_lower() {
  printf '%s' "$1" | awk '{ gsub(/^[[:space:]]+|[[:space:]]+$/, ""); print tolower($0) }'
}

trim_str() {
  printf '%s' "$1" | awk '{ gsub(/^[[:space:]]+|[[:space:]]+$/, ""); print $0 }'
}

canon_path() {
  cp_in="$1"
  [ -n "$cp_in" ] || return 0
  cp_dir="$(dirname "$cp_in")"
  cp_base="$(basename "$cp_in")"
  if [ -d "$cp_dir" ]; then
    cp_abs="$(cd "$cp_dir" 2>/dev/null && pwd -P)"
    if [ -n "$cp_abs" ]; then
      printf '%s/%s\n' "$cp_abs" "$cp_base"
      return 0
    fi
  fi
  printf '%s\n' "$cp_in"
}

count_backlog_entries() {
  cb_file="$1"
  if [ -z "$cb_file" ] || [ ! -f "$cb_file" ] || [ ! -s "$cb_file" ]; then
    printf '0\n'
    return 0
  fi
  awk '
    BEGIN {
      in_fence = 0
      fence_char = ""
      fence_len = 0
      count = 0
    }
    {
      line = $0
      sub(/\r$/, "", line)
      sp = 0
      while (substr(line, sp + 1, 1) == " ") sp++
      trimmed = substr(line, sp + 1)

      if (!in_fence) {
        if (sp <= 3 && (trimmed ~ /^```/ || trimmed ~ /^~~~/)) {
          fc = substr(trimmed, 1, 1)
          fl = 0
          while (substr(trimmed, fl + 1, 1) == fc) fl++
          rest = substr(trimmed, fl + 1)
          if (fc != "`" || index(rest, "`") == 0) {
            in_fence = 1
            fence_char = fc
            fence_len = fl
            next
          }
        }
        if (line ~ /^## \[[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\]( |$)/) {
          count++
        }
      } else {
        if (sp <= 3 && substr(trimmed, 1, 1) == fence_char) {
          cl = 0
          while (substr(trimmed, cl + 1, 1) == fence_char) cl++
          rest = substr(trimmed, cl + 1)
          if (cl >= fence_len && rest ~ /^[ \t]*$/) {
            in_fence = 0
            fence_char = ""
            fence_len = 0
          }
        }
      }
    }
    END { print count }
  ' "$cb_file"
}

config_file=""
if [ -n "$trunk_home" ]; then
  config_file="$trunk_home/config.json"
fi

# Threshold resolution: CLI > env > config.json > 3 (invalid falls back safely to 3).
threshold="3"
raw_th=""
th_source=""
if [ -n "$cli_threshold" ]; then
  raw_th="$cli_threshold"
  th_source="--threshold"
elif [ -n "${AGENT_TRUNK_BACKLOG_THRESHOLD:-}" ]; then
  raw_th="$AGENT_TRUNK_BACKLOG_THRESHOLD"
  th_source="AGENT_TRUNK_BACKLOG_THRESHOLD"
else
  raw_th="$(read_config_field "$config_file" "backlogThreshold")"
  th_source="config.json"
fi

if [ -n "$raw_th" ]; then
  cand_th="$(trim_str "$raw_th")"
  if is_pos_int "$cand_th"; then
    threshold="$cand_th"
  else
    echo "stop-backlog.sh: invalid backlog threshold '$raw_th' from $th_source; falling back to 3" >&2
    threshold="3"
  fi
fi

# Auto-trigger resolution: CLI > env > config.json > notify (invalid falls back safely to notify).
auto_trigger="notify"
raw_tr=""
tr_source=""
if [ -n "$cli_trigger" ]; then
  raw_tr="$cli_trigger"
  tr_source="--auto-trigger"
elif [ -n "${AGENT_TRUNK_BACKLOG_AUTO_TRIGGER:-}" ]; then
  raw_tr="$AGENT_TRUNK_BACKLOG_AUTO_TRIGGER"
  tr_source="AGENT_TRUNK_BACKLOG_AUTO_TRIGGER"
else
  raw_tr="$(read_config_field "$config_file" "backlogAutoTrigger")"
  tr_source="config.json"
fi

if [ -n "$raw_tr" ]; then
  cand_tr="$(trim_lower "$raw_tr")"
  case "$cand_tr" in
    notify|evolve)
      auto_trigger="$cand_tr"
      ;;
    *)
      echo "stop-backlog.sh: invalid backlog auto-trigger '$raw_tr' from $tr_source; falling back to notify" >&2
      auto_trigger="notify"
      ;;
  esac
fi

# Review cadence resolution: CLI > env > config.json > 8 (0 disables; invalid falls back safely to 8).
cadence="8"
raw_cad=""
cad_source=""
if [ -n "$cli_cadence" ]; then
  raw_cad="$cli_cadence"
  cad_source="--cadence"
elif [ -n "${AGENT_TRUNK_REVIEW_CADENCE:-}" ]; then
  raw_cad="$AGENT_TRUNK_REVIEW_CADENCE"
  cad_source="AGENT_TRUNK_REVIEW_CADENCE"
else
  raw_cad="$(read_config_field "$config_file" "reviewCadence")"
  cad_source="config.json"
fi

if [ -n "$raw_cad" ]; then
  cand_cad="$(trim_str "$raw_cad")"
  if is_non_neg_int "$cand_cad"; then
    cadence="$cand_cad"
  else
    echo "stop-backlog.sh: invalid review cadence '$raw_cad' from $cad_source; falling back to 8" >&2
    cadence="8"
  fi
fi

# Resolve repo directory: --repo > stdin cwd > current working directory.
target_dir=""
if [ -n "$cli_repo" ]; then
  target_dir="$cli_repo"
elif [ -n "$stdin_cwd" ] && [ -d "$stdin_cwd" ]; then
  target_dir="$stdin_cwd"
else
  target_dir="$(pwd -P 2>/dev/null || true)"
fi

git_root=""
if [ -n "$target_dir" ] && [ -d "$target_dir" ] && command -v git >/dev/null 2>&1; then
  git_root="$(git -C "$target_dir" rev-parse --show-toplevel 2>/dev/null || true)"
fi

# Resolve global backlog and optional opt-in repo backlog (.agents/evolution/backlog.md if already present).
global_backlog=""
if [ -n "$cli_backlog" ]; then
  global_backlog="$cli_backlog"
elif [ -n "$trunk_home" ]; then
  global_backlog="$trunk_home/evolution/backlog.md"
fi

global_count="$(count_backlog_entries "$global_backlog")"
[ -n "$global_count" ] || global_count=0

repo_count=0
if [ -n "$git_root" ] && [ -f "$git_root/.agents/evolution/backlog.md" ] && [ -s "$git_root/.agents/evolution/backlog.md" ]; then
  repo_backlog="$git_root/.agents/evolution/backlog.md"
  global_canon="$(canon_path "$global_backlog")"
  repo_canon="$(canon_path "$repo_backlog")"
  if [ "$repo_canon" != "$global_canon" ]; then
    repo_count="$(count_backlog_entries "$repo_backlog")"
    [ -n "$repo_count" ] || repo_count=0
  fi
fi

count=$((global_count + repo_count))

# Compute Git first-parent commits since last governance / Polar Star update (cloud-safe).
git_commits=0
if [ "$cadence" -gt 0 ] && [ -n "$git_root" ] && command -v git >/dev/null 2>&1; then
  if git -C "$git_root" rev-parse --verify HEAD >/dev/null 2>&1; then
    last_gov="$(git -C "$git_root" log --first-parent -n 1 --format=%H -- AGENTS.md AUDIT.md .agents/rules 2>/dev/null || true)"
    if [ -n "$last_gov" ]; then
      raw_commits="$(git -C "$git_root" rev-list --first-parent --count "${last_gov}..HEAD" 2>/dev/null || true)"
    else
      raw_commits="$(git -C "$git_root" rev-list --first-parent --count HEAD 2>/dev/null || true)"
    fi
    if is_non_neg_int "$raw_commits"; then
      git_commits="$raw_commits"
    fi
  fi
fi

backlog_hit=0
if [ "$count" -ge "$threshold" ]; then
  backlog_hit=1
fi

cadence_hit=0
if [ "$cadence" -gt 0 ] && [ "$git_commits" -ge "$cadence" ]; then
  cadence_hit=1
fi

if [ "$backlog_hit" -eq 0 ] && [ "$cadence_hit" -eq 0 ]; then
  exit 0
fi

if [ "$backlog_hit" -eq 1 ] && [ "$cadence_hit" -eq 1 ]; then
  notify_msg="[agent-trunk] evolution/backlog.md has ${count} pending entries (threshold: ${threshold}) and ${git_commits} first-parent commits since last governance/Polar Star update (cadence: ${cadence}). Run evolve-trunk to review drift and consume pending entries."
  evolve_msg="evolution/backlog.md has ${count} pending entries (threshold: ${threshold}) and ${git_commits} first-parent commits since last governance/Polar Star update (cadence: ${cadence}). Run the evolve-trunk skill post-process now to review Polar Star drift, propose updates, and consume resolved entries (preserve write-approval gate unless auto-writes are explicitly permitted)."
elif [ "$backlog_hit" -eq 1 ]; then
  notify_msg="[agent-trunk] evolution/backlog.md has ${count} pending entries (threshold: ${threshold}). Run evolve-trunk to review and consume them."
  evolve_msg="evolution/backlog.md has ${count} pending entries (threshold: ${threshold}). Run the evolve-trunk skill post-process now to review, propose, and consume resolved entries (preserve write-approval gate unless auto-writes are explicitly permitted)."
else
  notify_msg="[agent-trunk] ${git_commits} first-parent commits since last governance/Polar Star update (cadence: ${cadence}). Run evolve-trunk to review Polar Star drift, hotspots, and subtraction candidates."
  evolve_msg="${git_commits} first-parent commits since last governance/Polar Star update (cadence: ${cadence}). Run the evolve-trunk skill post-process now to review Polar Star drift, hotspots, and subtraction candidates (preserve write-approval gate unless auto-writes are explicitly permitted)."
fi

case "$protocol" in
  plain)
    if [ "$auto_trigger" = "evolve" ]; then
      printf '[agent-trunk] %s\n' "$evolve_msg"
    else
      printf '%s\n' "$notify_msg"
    fi
    ;;
  hook-stop)
    if [ "$auto_trigger" = "evolve" ]; then
      printf '{"decision":"block","reason":"%s"}\n' "$evolve_msg"
    else
      printf '{"systemMessage":"%s"}\n' "$notify_msg"
    fi
    ;;
  followup)
    if [ "$auto_trigger" = "evolve" ]; then
      printf '{"followup_message":"%s"}\n' "$evolve_msg"
    else
      printf '%s\n' "$notify_msg" >&2
      printf '{}\n'
    fi
    ;;
esac
exit 0
