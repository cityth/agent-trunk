#!/usr/bin/env bash
# Install agent-trunk generic templates (AGENTS.md / AUDIT.md) into a target project root.
# Step 2 of 2-step onboarding: run ./install.sh once per machine for global rules/skills/hooks,
# then run ./setup.sh per repository (followed by the `till-repo` skill, and `lamp` for daily tasks).
#
# Usage:
#   ./setup.sh [OPTIONS] [TARGET_DIR]
#
# Arguments:
#   TARGET_DIR         Destination project root directory (defaults to current directory)
#
# Options:
#   --extra-dir <DIR>  Override templates via <DIR>/templates/{AGENTS.md,AUDIT.md} (repeatable; last wins)
#   -b, --backup       Back up existing differing files to .backup_YYYYMMDD_HHMMSS without prompting
#   -f, --force        Overwrite existing differing files without prompting
#   -h, --help         Show this help message
#
# Environment:
#   AGENT_TRUNK_EXTRA_DIR  Fallback overlay directory path(s) when --extra-dir is omitted (colon-separated)
#
# Default behavior when an existing file differs:
#   Interactive TTY: prompts per file for [b] backup & install (default) / [o] overwrite / [s] skip
#   Non-interactive: automatically backs up before installing
set -euo pipefail

MODE="prompt"
TARGET_DIR=""
END_OF_OPTS=0
EXTRA_DIRS=()

usage() {
  awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"
}

while [ "$#" -gt 0 ]; do
  if [ "$END_OF_OPTS" -eq 0 ]; then
    case "$1" in
      --extra-dir)
        if [ "$#" -lt 2 ] || [ -z "$2" ]; then
          echo "Error: --extra-dir requires a directory path." >&2
          exit 1
        fi
        EXTRA_DIRS+=("$2")
        shift 2
        continue
        ;;
      --extra-dir=*)
        val="${1#--extra-dir=}"
        if [ -z "$val" ]; then
          echo "Error: --extra-dir requires a directory path." >&2
          exit 1
        fi
        EXTRA_DIRS+=("$val")
        shift
        continue
        ;;
      -b|--backup)
        if [ "$MODE" = "force" ]; then
          echo "Error: --backup and --force cannot be specified together." >&2
          exit 1
        fi
        MODE="backup"
        shift
        continue
        ;;
      -f|--force)
        if [ "$MODE" = "backup" ]; then
          echo "Error: --backup and --force cannot be specified together." >&2
          exit 1
        fi
        MODE="force"
        shift
        continue
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      --)
        END_OF_OPTS=1
        shift
        continue
        ;;
      -*)
        echo "Error: unknown option: $1" >&2
        echo "Run with --help to see usage." >&2
        exit 1
        ;;
    esac
  fi

  if [ -n "$TARGET_DIR" ]; then
    echo "Error: specify only one destination directory: $1" >&2
    exit 1
  fi
  TARGET_DIR="$1"
  shift
done

if [ "${#EXTRA_DIRS[@]}" -eq 0 ] && [ -n "${AGENT_TRUNK_EXTRA_DIR:-}" ]; then
  IFS=':' read -r -a _env_extra_dirs <<< "$AGENT_TRUNK_EXTRA_DIR"
  for _d in "${_env_extra_dirs[@]}"; do
    [ -n "$_d" ] && EXTRA_DIRS+=("$_d")
  done
fi

if [ -z "$TARGET_DIR" ]; then
  TARGET_DIR="."
fi

if [ ! -d "$TARGET_DIR" ]; then
  echo "Error: destination directory does not exist: $TARGET_DIR" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TEMPLATE_DIR="$REPO_ROOT/templates/generic"
TARGET_ABS="$(cd "$TARGET_DIR" && pwd -P)"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
FILES=(AGENTS.md AUDIT.md)

if [ ! -d "$TEMPLATE_DIR" ]; then
  echo "Error: template directory not found: $TEMPLATE_DIR" >&2
  exit 1
fi

if [ "$TARGET_ABS" = "$TEMPLATE_DIR" ]; then
  echo "Error: cannot install into the template source directory itself: $TARGET_ABS" >&2
  exit 1
fi

expand_tilde() {
  local raw="$1"
  case "$raw" in
    "~") printf '%s\n' "$HOME" ;;
    "~/"*) printf '%s\n' "$HOME/${raw#"~/"}" ;;
    *) printf '%s\n' "$raw" ;;
  esac
}

RESOLVED_EXTRA_DIRS=()
if [ "${#EXTRA_DIRS[@]}" -gt 0 ]; then
  for raw_dir in "${EXTRA_DIRS[@]}"; do
    expanded_dir="$(expand_tilde "$raw_dir")"
    if [ ! -d "$expanded_dir" ]; then
      echo "Error: --extra-dir directory does not exist: $raw_dir" >&2
      exit 1
    fi
    abs_dir="$(cd "$expanded_dir" && pwd -P)"
    if [ "$TARGET_ABS" = "$abs_dir/templates" ]; then
      echo "Error: cannot install into the template source directory itself: $TARGET_ABS" >&2
      exit 1
    fi
    RESOLVED_EXTRA_DIRS+=("$abs_dir")
  done
fi

resolve_template_src() {
  local name="$1"
  local src="$TEMPLATE_DIR/$name"
  local extra
  if [ "${#RESOLVED_EXTRA_DIRS[@]}" -gt 0 ]; then
    for extra in "${RESOLVED_EXTRA_DIRS[@]}"; do
      if [ -f "$extra/templates/$name" ]; then
        src="$extra/templates/$name"
      fi
    done
  fi
  printf '%s\n' "$src"
}

for f in "${FILES[@]}"; do
  src_check="$(resolve_template_src "$f")"
  if [ ! -f "$src_check" ]; then
    echo "Error: template file not found: $src_check" >&2
    exit 1
  fi
  if [ -d "$TARGET_ABS/$f" ] && [ ! -L "$TARGET_ABS/$f" ]; then
    echo "Error: a directory with the same name exists at destination: $TARGET_ABS/$f" >&2
    exit 1
  fi
done

backup_and_copy() {
  local src="$1" dest="$2"
  local backup="${dest}.backup_${TIMESTAMP}"
  local n=1
  while [ -e "$backup" ] || [ -L "$backup" ]; do
    backup="${dest}.backup_${TIMESTAMP}_${n}"
    n=$((n + 1))
  done
  mv "$dest" "$backup"
  echo "[backup]    $dest -> $backup"
  cp "$src" "$dest"
  echo "[install]   $dest"
}

install_file() {
  local name="$1"
  local src
  src="$(resolve_template_src "$name")"
  local dest="$TARGET_ABS/$name"

  if [ -d "$dest" ] && [ ! -L "$dest" ]; then
    echo "Error: a directory with the same name exists at destination: $dest" >&2
    exit 1
  fi

  if [ ! -e "$dest" ] && [ ! -L "$dest" ]; then
    cp "$src" "$dest"
    echo "[install]   $dest"
    return 0
  fi

  if [ -f "$dest" ] && [ ! -L "$dest" ] && cmp -s "$src" "$dest"; then
    echo "[skip]      $dest (identical; skipped)"
    return 0
  fi

  case "$MODE" in
    force)
      rm -f "$dest"
      cp "$src" "$dest"
      echo "[overwrite] $dest"
      ;;
    backup)
      backup_and_copy "$src" "$dest"
      ;;
    prompt)
      if [ -t 0 ]; then
        while true; do
          printf "Existing file found: %s\n" "$dest"
          printf "  [b] Back up and install (default) / [o] Overwrite / [s] Skip: "
          if ! read -r answer; then
            echo
            echo "[skip]      $dest (EOF; skipped)"
            return 0
          fi
          case "$answer" in
            ""|b|B)
              backup_and_copy "$src" "$dest"
              return 0
              ;;
            o|O)
              rm -f "$dest"
              cp "$src" "$dest"
              echo "[overwrite] $dest"
              return 0
              ;;
            s|S)
              echo "[skip]      $dest"
              return 0
              ;;
            *)
              echo "Please enter b, o, or s."
              ;;
          esac
        done
      else
        backup_and_copy "$src" "$dest"
      fi
      ;;
  esac
}

echo "agent-trunk (generic) -> $TARGET_ABS"
echo

for f in "${FILES[@]}"; do
  install_file "$f"
done

echo
echo "Setup complete."
echo "Next steps:"
echo "  1. Ask your agent to run the \`till-repo\` skill (or fill in $TARGET_ABS/AGENTS.md with Absolute Rules & Verification Commands)."
echo "  2. Start daily tasks with the \`lamp\` skill (Execution Brief -> primary verification -> Sealed Independent Audit)."
echo "  3. For manual Sealed Independent Audit runs, pass AUDIT.md, unmodified Execution Proof, and the full diff:"
echo "     git add -N . && git diff HEAD"
