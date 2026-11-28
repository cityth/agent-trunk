#!/bin/sh
# Zero-token Stop hook trigger for <AGENT_TRUNK_HOME>/evolution/backlog.md.
# Pure POSIX sh + awk (no python3/node required). Never blocks session exit on hook errors.
#
# Counts pending entries matching: ^## \[[0-9]{4}-[0-9]{2}-[0-9]{2}\]( |$)
# outside fenced code blocks (``` or ~~~).
#
# Protocols:
#   --protocol plain      (default): 1-line text reminder when count >= threshold
#   --protocol hook-stop           : {"systemMessage":"..."} (notify) | {"decision":"block","reason":"..."} (evolve)
#   --protocol followup            : {} on stdout + 1-line reminder on stderr (notify) | {"followup_message":"..."} (evolve)
#
# Loop guard: exits silently (0) when AGENT_TRUNK_STOP_HOOK_ACTIVE=1 or stdin JSON has
# "stop_hook_active": true or "loop_count": <integer >= 1>.

protocol="plain"
cli_threshold=""
cli_trigger=""
cli_backlog=""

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
else
  [ -n "${HOME:-}" ] || exit 0
  trunk_home="${HOME%/}/.agent-trunk"
fi

if [ -n "$cli_backlog" ]; then
  backlog_file="$cli_backlog"
else
  backlog_file="$trunk_home/evolution/backlog.md"
fi

# Fast zero-token exit when backlog does not exist or is empty.
[ -f "$backlog_file" ] && [ -s "$backlog_file" ] || exit 0

read_config_field() {
  cfg="$1"
  key="$2"
  [ -f "$cfg" ] || return 0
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

trim_lower() {
  printf '%s' "$1" | awk '{ gsub(/^[[:space:]]+|[[:space:]]+$/, ""); print tolower($0) }'
}

trim_str() {
  printf '%s' "$1" | awk '{ gsub(/^[[:space:]]+|[[:space:]]+$/, ""); print $0 }'
}

config_file="$trunk_home/config.json"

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

# Count pending entries matching ^## \[[0-9]{4}-[0-9]{2}-[0-9]{2}\]( |$) outside code fences.
count="$(awk '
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
' "$backlog_file")"

[ -n "$count" ] || count=0
if [ "$count" -lt "$threshold" ]; then
  exit 0
fi

notify_msg="[agent-trunk] evolution/backlog.md has ${count} pending entries (threshold: ${threshold}). Run evolve-trunk to review and consume them."
evolve_msg="evolution/backlog.md has ${count} pending entries (threshold: ${threshold}). Run the evolve-trunk skill post-process now to review, propose, and consume resolved entries (preserve write-approval gate unless auto-writes are explicitly permitted)."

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
