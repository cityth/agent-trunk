#!/usr/bin/env bash
# Idempotent multi-cloud environment bootstrap for agent-trunk (Linux).
# Shared entrypoint for Google Antigravity Cloud (.agents/environment.json),
# Cursor Cloud (.cursor/environment.json), Claude Code on the Web
# (.claude/settings.json, gated on CLAUDE_CODE_REMOTE=true), and OpenAI Codex Cloud.
# Installs PowerShell 7 (pwsh), gitleaks, actionlint, bats, and Pester into user
# space (~/.local) and runs install.sh --target "$CLOUD_TARGETS" (default:
# antigravity,claude,cursor; override via AGENT_TRUNK_CLOUD_TARGETS) with
# entry-level skill symlinks under ~/.agents/skills while keeping ~/.agents/skills
# a real directory so external skills (e.g. npx skills add) remain untouched.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
PWSH_MANIFEST="$REPO_ROOT/scripts/lib/pwsh-release.json"
GITLEAKS_MANIFEST="$REPO_ROOT/scripts/lib/gitleaks-release.json"
ACTIONLINT_MANIFEST="$REPO_ROOT/scripts/lib/actionlint-release.json"
BATS_MANIFEST="$REPO_ROOT/scripts/lib/bats-release.json"
LOCAL_BIN="$HOME/.local/bin"
PWSH_DIR="$HOME/.local/opt/pwsh"

if [ "$(uname -s)" != "Linux" ]; then
  echo "[env-setup] Non-Linux host detected ($(uname -s)); skipping Linux binary downloads."
  exit 0
fi

case "$(uname -m)" in
  x86_64)
    ARCH="x64"
    ;;
  aarch64|arm64)
    ARCH="arm64"
    ;;
  *)
    echo "[env-setup] Unsupported architecture: $(uname -m)" >&2
    exit 1
    ;;
esac

# shellcheck source=../scripts/lib/common.sh
source "$REPO_ROOT/scripts/lib/common.sh"

CLOUD_TARGETS="${AGENT_TRUNK_CLOUD_TARGETS:-antigravity,claude,cursor}"
SELECTED_TARGETS=()
_parse_target_value 0 "$CLOUD_TARGETS" 0
CLOUD_TARGETS="${CLOUD_TARGETS#"${CLOUD_TARGETS%%[![:space:]]*}"}"
CLOUD_TARGETS="${CLOUD_TARGETS%"${CLOUD_TARGETS##*[![:space:]]}"}"

mkdir -p "$LOCAL_BIN" "$HOME/.local/opt"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

install_pwsh() {
  if command -v pwsh >/dev/null 2>&1 || [ -x "$LOCAL_BIN/pwsh" ]; then
    return 0
  fi
  if [ -x "$PWSH_DIR/pwsh" ]; then
    ln -sfn "$PWSH_DIR/pwsh" "$LOCAL_BIN/pwsh"
    return 0
  fi

  local meta="" version="" base_url="" asset_file="" sha256="" binary=""
  meta="$(read_release_asset "$PWSH_MANIFEST" "linux-${ARCH}")"
  {
    IFS= read -r version
    IFS= read -r base_url
    IFS= read -r asset_file
    IFS= read -r sha256
    IFS= read -r binary
  } <<< "$meta"

  local url="${base_url%/}/${asset_file}"
  local archive="$tmp/$asset_file"
  local extract_dir="$tmp/pwsh"
  echo "[env-setup] Installing PowerShell ${version} (linux-${ARCH})..."
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 120 "$url" -o "$archive"
  verify_file_sha256 "$archive" "$sha256"
  mkdir -p "$extract_dir"
  tar -xzf "$archive" -C "$extract_dir"
  if [ ! -f "$extract_dir/$binary" ] || [ -L "$extract_dir/$binary" ]; then
    echo "[env-setup] Error: expected regular binary ${binary} not found in PowerShell archive" >&2
    return 1
  fi
  chmod +x "$extract_dir/$binary"
  rm -rf "$PWSH_DIR"
  mv "$extract_dir" "$PWSH_DIR"
  ln -sfn "$PWSH_DIR/$binary" "$LOCAL_BIN/$binary"
}

install_release_binary() {
  local tool="$1"
  local manifest="$2"
  local platform="$3"

  if command -v "$tool" >/dev/null 2>&1 || [ -x "$LOCAL_BIN/$tool" ]; then
    return 0
  fi

  install_release_tarball_binary "$manifest" "$platform" "$LOCAL_BIN" >/dev/null
}

install_bats() {
  resolve_bats_binary "$BATS_MANIFEST" >/dev/null
}

install_pester() {
  local pwsh_bin="pwsh"
  if [ -x "$LOCAL_BIN/pwsh" ]; then
    pwsh_bin="$LOCAL_BIN/pwsh"
  fi
  "$pwsh_bin" -NoProfile -ExecutionPolicy Bypass -File "$REPO_ROOT/tests/run_pwsh.ps1" -EnsurePesterOnly -InstallToHome >/dev/null
}

ensure_bashrc_path() {
  local bashrc="$HOME/.bashrc"
  # shellcheck disable=SC2016
  local path_line='export PATH="$HOME/.local/bin:$PATH"'

  touch "$bashrc"
  sed -i '/case \$- in/,/esac/d' "$bashrc" 2>/dev/null || true
  ensure_shell_rc_line "$bashrc" "$path_line"
}

setup_agent_assets() {
  if [ -f "$REPO_ROOT/install.sh" ]; then
    bash "$REPO_ROOT/install.sh" --target "$CLOUD_TARGETS" --no-prompt --skip-git-hook --also-link-skills "$HOME/.agents/skills"
  fi
}

install_pwsh
install_release_binary gitleaks "$GITLEAKS_MANIFEST" "linux-${ARCH}"
install_release_binary actionlint "$ACTIONLINT_MANIFEST" "linux-${ARCH}"
install_bats
install_pester
ensure_bashrc_path
setup_agent_assets

if [ -n "${AGENT_TRUNK_TEST_TOOLS_DIR:-}" ]; then
  export PATH="$AGENT_TRUNK_TEST_TOOLS_DIR/bin:$LOCAL_BIN:$PATH"
else
  export PATH="$LOCAL_BIN:$PATH"
fi
skill_count=0
rule_count=0
_found_skills=0
_found_dir_rules=0
_found_file_rules=0
for _target_id in "${SELECTED_TARGETS[@]}"; do
  [ -n "$_target_id" ] || continue
  load_target_spec "$_target_id" || continue
  _cfg_dir="$(resolve_target_config_dir "$TARGET_SPEC_CONFIG_REL_DIR" "$HOME")"

  if [ "$_found_skills" -eq 0 ] && [ -n "$TARGET_SPEC_SKILLS_REL_DIR" ]; then
    _skills_dir="${_cfg_dir}/${TARGET_SPEC_SKILLS_REL_DIR}"
    if [ -d "$_skills_dir" ]; then
      skill_count="$({ find -L "$_skills_dir" -maxdepth 2 -name 'SKILL.md' 2>/dev/null || true; } | wc -l | tr -d ' ')"
      _found_skills=1
    fi
  fi

  if [ "$_found_dir_rules" -eq 0 ]; then
    if [ "$TARGET_SPEC_RULES_MODE" = "dir" ] && [ -n "$TARGET_SPEC_RULES_REL_PATH" ]; then
      _rules_dir="${_cfg_dir}/${TARGET_SPEC_RULES_REL_PATH}"
      if [ -d "$_rules_dir" ]; then
        rule_count="$({ find -L "$_rules_dir" -maxdepth 1 -name '*.md' 2>/dev/null || true; } | wc -l | tr -d ' ')"
        _found_dir_rules=1
      fi
    elif [ "$_found_file_rules" -eq 0 ] && [ "$TARGET_SPEC_RULES_MODE" = "managed-file" ] && [ -n "$TARGET_SPEC_RULES_REL_PATH" ]; then
      _rules_file="${_cfg_dir}/${TARGET_SPEC_RULES_REL_PATH}"
      if [ -f "$_rules_file" ]; then
        rule_count=1
        _found_file_rules=1
      fi
    fi
  fi
done
actionlint_ver="$(actionlint -version)"
actionlint_ver="${actionlint_ver%%$'\n'*}"
bats_ver="$(bats --version)"
bats_ver="${bats_ver%%$'\n'*}"
echo "[env-setup] Ready: $(pwsh --version), gitleaks $(gitleaks version), actionlint ${actionlint_ver}, ${bats_ver}, targets=${CLOUD_TARGETS}, skills=${skill_count}, rules=${rule_count}"
