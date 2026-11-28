#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
BATS_MANIFEST="$REPO_ROOT/scripts/lib/bats-release.json"

# shellcheck source=../scripts/lib/common.sh
source "$REPO_ROOT/scripts/lib/common.sh"

BATS_BIN=""
BATS_TMP_PREFIX=""
BATS_RUN_LOG_DIR=""
BATS_CHILD_PIDS=()
BATS_CLEANED_UP=0
BATS_TRAPS_INSTALLED=0

cleanup_bats_tmp() {
  if [ "$BATS_CLEANED_UP" -eq 1 ]; then
    return 0
  fi
  BATS_CLEANED_UP=1

  if [ "${#BATS_CHILD_PIDS[@]}" -gt 0 ]; then
    local pid
    for pid in "${BATS_CHILD_PIDS[@]}"; do
      if [ -n "$pid" ]; then
        kill -TERM "$pid" 2>/dev/null || true
      fi
    done
    for pid in "${BATS_CHILD_PIDS[@]}"; do
      if [ -n "$pid" ]; then
        wait "$pid" 2>/dev/null || true
      fi
    done
    BATS_CHILD_PIDS=()
  fi

  if [ -n "${BATS_RUN_LOG_DIR:-}" ]; then
    rm -rf "$BATS_RUN_LOG_DIR"
    BATS_RUN_LOG_DIR=""
  fi
  if [ -n "${BATS_TMP_PREFIX:-}" ]; then
    rm -rf "$BATS_TMP_PREFIX"
    BATS_TMP_PREFIX=""
  fi
}

install_bats_traps() {
  if [ "$BATS_TRAPS_INSTALLED" -eq 1 ]; then
    return 0
  fi
  BATS_TRAPS_INSTALLED=1
  trap cleanup_bats_tmp EXIT
  trap 'cleanup_bats_tmp; trap - INT; kill -s INT $$' INT
  trap 'cleanup_bats_tmp; trap - TERM; kill -s TERM $$' TERM
  trap 'cleanup_bats_tmp; trap - HUP; kill -s HUP $$' HUP
}

detect_bats_jobs() {
  if [ "${AGENT_TRUNK_BATS_JOBS+x}" = "x" ]; then
    case "$AGENT_TRUNK_BATS_JOBS" in
      ''|*[!0-9]*|0*)
        echo "Error: AGENT_TRUNK_BATS_JOBS must be a positive integer (got: '$AGENT_TRUNK_BATS_JOBS')" >&2
        return 1
        ;;
      *)
        printf '%s\n' "$AGENT_TRUNK_BATS_JOBS"
        return 0
        ;;
    esac
  fi

  local cpus=1
  if command -v nproc >/dev/null 2>&1; then
    cpus="$(nproc 2>/dev/null || echo 1)"
  elif command -v sysctl >/dev/null 2>&1; then
    cpus="$(sysctl -n hw.ncpu 2>/dev/null || echo 1)"
  elif command -v getconf >/dev/null 2>&1; then
    cpus="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)"
  fi
  case "$cpus" in
    ''|*[!0-9]*|0*) cpus=1 ;;
  esac
  if [ "$cpus" -gt 4 ]; then
    cpus=4
  fi
  printf '%s\n' "$cpus"
}

has_gnu_parallel() {
  command -v parallel >/dev/null 2>&1 || return 1
  local ver_out=""
  ver_out="$(parallel --version 2>/dev/null | head -n 1 || true)"
  case "$ver_out" in
    *"GNU parallel"*) return 0 ;;
    *) return 1 ;;
  esac
}

BATS_JOBS="$(detect_bats_jobs)"

if [ "${AGENT_TRUNK_TEST_TOOLS_DIR+x}" = "x" ]; then
  BATS_BIN="$(resolve_bats_binary "$BATS_MANIFEST")"
else
  if ! bats_meta="$(read_release_asset "$BATS_MANIFEST" any)"; then
    echo "Error: failed to read BATS release manifest: $BATS_MANIFEST" >&2
    exit 1
  fi
  {
    IFS= read -r BATS_VERSION
    IFS= read -r _bats_base_url
    IFS= read -r _bats_asset_file
    IFS= read -r _bats_sha256
    IFS= read -r BATS_BINARY
  } <<< "$bats_meta"

  bats_home="${HOME:-}"
  if validate_bats_tools_dir "$bats_home" 2>/dev/null; then
    while [ "$bats_home" != "/" ] && [ "${bats_home%/}" != "$bats_home" ]; do
      bats_home="${bats_home%/}"
    done
    if [ -x "$bats_home/.local/bin/$BATS_BINARY" ] \
       && bats_matches_version "$bats_home/.local/bin/$BATS_BINARY" "$BATS_VERSION"; then
      BATS_BIN="$bats_home/.local/bin/$BATS_BINARY"
    fi
  fi

  if [ -z "$BATS_BIN" ]; then
    BATS_TMP_PREFIX="$(mktemp -d)"
    install_bats_traps
    BATS_BIN="$(install_bats_from_manifest "$BATS_MANIFEST" "$BATS_TMP_PREFIX")"
  fi
fi

if [ "$#" -gt 0 ]; then
  target_args=("$@")
else
  shopt -s nullglob
  target_args=("$REPO_ROOT"/tests/*.bats)
  shopt -u nullglob
  if [ "${#target_args[@]}" -eq 0 ]; then
    echo "Error: no BATS test suites found under $REPO_ROOT/tests/*.bats" >&2
    exit 1
  fi
fi

# Only parallelize when running multiple plain suite file paths without extra flags.
can_parallelize=1
if [ "${#target_args[@]}" -le 1 ] || [ "$BATS_JOBS" -le 1 ]; then
  can_parallelize=0
else
  for arg in "${target_args[@]}"; do
    case "$arg" in
      -*) can_parallelize=0; break ;;
    esac
    if [ ! -f "$arg" ]; then
      can_parallelize=0
      break
    fi
  done
fi

if [ "$can_parallelize" -eq 1 ]; then
  if has_gnu_parallel; then
    if [ -n "$BATS_TMP_PREFIX" ]; then
      rc=0
      "$BATS_BIN" --timing --jobs "$BATS_JOBS" "${target_args[@]}" &
      BATS_CHILD_PIDS=("$!")
      wait "${BATS_CHILD_PIDS[0]}" || rc=$?
      BATS_CHILD_PIDS=()
      exit "$rc"
    fi
    exec "$BATS_BIN" --timing --jobs "$BATS_JOBS" "${target_args[@]}"
  fi

  # Zero-dependency pure-Bash suite-file parallel fallback with deterministic log ordering.
  install_bats_traps
  BATS_RUN_LOG_DIR="$(mktemp -d)"
  suite_count="${#target_args[@]}"
  suite_pids=()
  suite_logs=()
  next_wait_idx=0
  rc=0

  i=0
  while [ "$i" -lt "$suite_count" ]; do
    # Enforce concurrency cap without requiring Bash 4.3+ wait -n.
    while [ "$((i - next_wait_idx))" -ge "$BATS_JOBS" ]; do
      wait_rc=0
      wait "${suite_pids[$next_wait_idx]}" || wait_rc=$?
      BATS_CHILD_PIDS[$next_wait_idx]=""
      if [ -f "${suite_logs[$next_wait_idx]}" ]; then
        cat "${suite_logs[$next_wait_idx]}"
      fi
      if [ "$wait_rc" -ne 0 ] && [ "$rc" -eq 0 ]; then
        rc="$wait_rc"
      fi
      next_wait_idx=$((next_wait_idx + 1))
    done

    log_file="$BATS_RUN_LOG_DIR/suite_${i}.log"
    "$BATS_BIN" --timing "${target_args[$i]}" >"$log_file" 2>&1 &
    pid=$!
    suite_pids[$i]="$pid"
    suite_logs[$i]="$log_file"
    BATS_CHILD_PIDS+=("$pid")
    i=$((i + 1))
  done

  while [ "$next_wait_idx" -lt "$suite_count" ]; do
    wait_rc=0
    wait "${suite_pids[$next_wait_idx]}" || wait_rc=$?
    BATS_CHILD_PIDS[$next_wait_idx]=""
    if [ -f "${suite_logs[$next_wait_idx]}" ]; then
      cat "${suite_logs[$next_wait_idx]}"
    fi
    if [ "$wait_rc" -ne 0 ] && [ "$rc" -eq 0 ]; then
      rc="$wait_rc"
    fi
    next_wait_idx=$((next_wait_idx + 1))
  done

  BATS_CHILD_PIDS=()
  exit "$rc"
fi

if [ -n "$BATS_TMP_PREFIX" ]; then
  rc=0
  "$BATS_BIN" --timing "${target_args[@]}" &
  BATS_CHILD_PIDS=("$!")
  wait "${BATS_CHILD_PIDS[0]}" || rc=$?
  BATS_CHILD_PIDS=()
  exit "$rc"
fi

exec "$BATS_BIN" --timing "${target_args[@]}"
