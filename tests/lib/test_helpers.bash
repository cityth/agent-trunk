# Shared BATS test helpers for agent-trunk Bash test suites.
# Provides per-test HOME/XDG/git isolation, minimal PATH builders,
# single-SSOT Python PTY driver, and pure-ASCII Dashboard assertions.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
INSTALL_SH="$REPO_ROOT/install.sh"
SETUP_SH="$REPO_ROOT/setup.sh"
COMMON_SH="$REPO_ROOT/scripts/lib/common.sh"
CHECK_DRIFT_SH="$REPO_ROOT/scripts/check-drift.sh"
TARGET_AGY_SH="$REPO_ROOT/scripts/targets/antigravity.sh"
TARGET_CURSOR_SH="$REPO_ROOT/scripts/targets/cursor.sh"
TARGET_CLAUDE_SH="$REPO_ROOT/scripts/targets/claude.sh"
GUARD_SH="$REPO_ROOT/templates/generic/hooks/guard-shell.sh"
STOP_BACKLOG_SH="$REPO_ROOT/templates/generic/hooks/stop-backlog.sh"
PRE_COMMIT="$REPO_ROOT/templates/generic/hooks/pre-commit"
CHAIN_LOCAL="$REPO_ROOT/templates/generic/hooks/chain-local"
CURSOR_GUARD_SH="$REPO_ROOT/templates/cursor/hooks/guard-shell.sh"
CURSOR_STOP_SH="$REPO_ROOT/templates/cursor/hooks/stop-backlog.sh"
CURSOR_PRE_COMMIT="$REPO_ROOT/templates/cursor/hooks/pre-commit"
CLAUDE_GUARD_SH="$REPO_ROOT/templates/claude/hooks/guard-shell.sh"
CLAUDE_STOP_SH="$REPO_ROOT/templates/claude/hooks/stop-backlog.sh"
CLOUD_INSTALL_SH="$REPO_ROOT/.agents/install.sh"
FIXTURE_JSON="$REPO_ROOT/tests/fixtures/guard_shell_cases.json"

setup_isolated_env() {
  TEST_TMP="$(mktemp -d)"
  TEST_HOME="$TEST_TMP/home"
  TEST_GITCFG="$TEST_TMP/gitconfig"
  TEST_XDG="$TEST_TMP/xdg"
  mkdir -p "$TEST_HOME" "$TEST_XDG"
  : > "$TEST_GITCFG"
  export HOME="$TEST_HOME" GIT_CONFIG_GLOBAL="$TEST_GITCFG" XDG_CONFIG_HOME="$TEST_XDG"
  unset AGENT_TRUNK_HOME AGENT_TRUNK_EXTRA_DIR AGENT_TRUNK_PRESET AGENT_TRUNK_BUDGET_PROFILE AGENT_TRUNK_BACKLOG_THRESHOLD AGENT_TRUNK_BACKLOG_AUTO_TRIGGER AGENT_TRUNK_STOP_HOOK_ACTIVE AGENT_TRUNK_TEST_TOOLS_DIR DISPLAY WAYLAND_DISPLAY NO_COLOR
}

teardown_isolated_env() {
  if [ -n "${TEST_TMP:-}" ] && [ -d "$TEST_TMP" ]; then
    chmod -R u+rwx "$TEST_TMP" 2>/dev/null || true
    rm -rf "$TEST_TMP"
  fi
}

# Build a minimal symlinked PATH directory, optionally excluding specific commands.
# Usage: make_clean_bin <dir> [exclude_cmds...]
make_clean_bin() {
  local dir="$1"; shift
  local excludes=" $* "
  mkdir -p "$dir"
  local tool tool_path
  for tool in bash sh git mkdir rm mv cp ln sed awk grep sort basename dirname \
    mktemp date rmdir tr readlink tail wc touch cat chmod uname find cmp \
    ls env cut tar gzip sha256sum shasum install unzip python3 node; do
    if [[ "$excludes" == *" $tool "* ]]; then
      continue
    fi
    if [ "$tool" = "python3" ]; then
      tool_path="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null || true)"
    else
      tool_path="$(command -v "$tool" 2>/dev/null || true)"
    fi
    if [ -n "$tool_path" ]; then
      ln -sfn "$tool_path" "$dir/$tool"
    fi
  done
}

make_failing_curl() {
  local dir="$1"
  mkdir -p "$dir"
  printf '#!/bin/sh\nif [ -n "${CURL_CALLED_MARKER:-}" ]; then echo 1 > "$CURL_CALLED_MARKER"; fi\nexit 22\n' > "$dir/curl"
  chmod +x "$dir/curl"
}

make_copy_curl() {
  local dir="$1" archive="$2"
  mkdir -p "$dir"
  cat > "$dir/curl" <<SH
#!/bin/sh
out=""
while [ \$# -gt 0 ]; do
  if [ "\$1" = "-o" ]; then out="\$2"; shift 2; continue; fi
  shift
done
if [ -n "\$out" ]; then
  cp "$archive" "\$out"
else
  exit 2
fi
SH
  chmod +x "$dir/curl"
}

# Single SSOT Python pty.openpty() driver for interactive install.sh wizard tests.
# Optional env overrides: PTY_TERM (default: dumb), PTY_NO_COLOR (unset by default).
# Usage: run_bash_pty <home> <gitcfg> <xdg> <path> <steps_json> [install_args...]
run_bash_pty() {
  local home_dir="$1" git_cfg="$2" xdg_dir="$3" path_val="$4" steps_json="$5"
  shift 5
  python3 - "$INSTALL_SH" "$home_dir" "$git_cfg" "$xdg_dir" "$path_val" "$steps_json" "${PTY_TERM:-dumb}" "${PTY_NO_COLOR:-}" "$@" <<'PY'
import json, os, pty, re, select, subprocess, sys, time

install_sh, home, gitcfg, xdg, path_val, steps_json, pty_term, pty_no_color, *extra_args = sys.argv[1:]
steps = json.loads(steps_json)
master, slave = pty.openpty()
env = {"PATH": path_val, "HOME": home, "GIT_CONFIG_GLOBAL": gitcfg, "XDG_CONFIG_HOME": xdg, "TERM": pty_term}
if pty_no_color:
    env["NO_COLOR"] = pty_no_color
proc = subprocess.Popen([install_sh, *extra_args], stdin=slave, stdout=slave, stderr=slave, env=env, close_fds=True)
os.close(slave)

ansi_re = re.compile(r"\x1b\[[0-9;]*m")
buf, step_idx, cursor, deadline = b"", 0, 0, time.time() + 30
while time.time() < deadline:
    if select.select([master], [], [], 0.2)[0]:
        try:
            chunk = os.read(master, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
        text = ansi_re.sub("", buf.decode("utf-8", errors="replace"))
        while step_idx < len(steps):
            marker, reply = steps[step_idx]
            pos = text.find(marker, cursor)
            if pos == -1:
                break
            cursor = pos + len(marker)
            os.write(master, (reply + "\n").encode("utf-8"))
            step_idx += 1
    elif proc.poll() is not None:
        break

os.close(master)
rc = proc.wait(timeout=10)
out_text = buf.decode("utf-8", errors="replace")
if rc != 0 or step_idx != len(steps):
    print(f"rc={rc} step_idx={step_idx}/{len(steps)}\n{out_text}", file=sys.stderr)
    sys.exit(rc if rc != 0 else 1)
print(out_text)
PY
}

# Verify pure-ASCII Console Dashboard borders, zero ANSI escapes, zero UTF-8 box-drawing chars, and expected tokens.
# Usage: assert_ascii_dashboard [--with-model-map] <output> [expected_tokens...]
assert_ascii_dashboard() {
  local with_map=0
  if [ "${1:-}" = "--with-model-map" ]; then
    with_map=1
    shift
  fi
  local out_text="$1"; shift
  python3 - "$with_map" "$out_text" "$@" <<'PY'
import re, sys
with_map = sys.argv[1] == "1"
out, required = sys.argv[2], sys.argv[3:]
assert "\x1b[" not in out, f"ANSI escape sequence found in pure-ASCII Dashboard:\n{out}"
assert re.search(r"\+---+\+---+\+", out), f"missing +---+ border:\n{out}"
assert not re.findall(r"[\u2500-\u257f]", out), "UTF-8 box-drawing char found in Dashboard"
base_tokens = ["Common Home", "Target", "Trunk Rules", "Budget Profile", "Model Map", "Response Language", "Extra Overlay"]
if with_map:
    assert re.search(r"\+---+\+---+\+---+\+---+\+", out), f"missing +---+---+---+---+ 4-col Model Map border:\n{out}"
    base_tokens.extend([
        "On-Demand Model Map", "Commander", "Investigator", "Implementer",
        "Auditor (Internal)", "Consistency", "External Audit", "Band", "flash", "inherit",
    ])
else:
    assert "On-Demand Model Map" not in out, f"unexpected On-Demand Model Map table when host-default/no-map:\n{out}"
for tok in (*base_tokens, *required):
    assert tok in out, f"Dashboard missing {tok!r}:\n{out}"
PY
}

# Verify Rich TTY Console Dashboard rounded Unicode borders, ANSI styling, and expected tokens.
# Usage: assert_rich_dashboard [--with-model-map] <output> [expected_tokens...]
assert_rich_dashboard() {
  local with_map=0
  if [ "${1:-}" = "--with-model-map" ]; then
    with_map=1
    shift
  fi
  local out_text="$1"; shift
  python3 - "$with_map" "$out_text" "$@" <<'PY'
import re, sys
with_map = sys.argv[1] == "1"
out, required = sys.argv[2], sys.argv[3:]
assert "\x1b[" in out, f"expected ANSI escape sequences in Rich TTY Dashboard:\n{out}"
plain = re.sub(r"\x1b\[[0-9;]*m", "", out)
for ch in ("\u256d", "\u256e", "\u2570", "\u256f", "\u2500", "\u2502"):
    assert ch in plain, f"missing Unicode rounded box char {ch!r} in Rich TTY Dashboard:\n{plain}"
base_tokens = ["Setup Summary", "Deployment Changes", "Common Home", "Target", "Trunk Rules",
               "Budget Profile", "Model Map", "Response Language", "Extra Overlay"]
if with_map:
    base_tokens.append("On-Demand Model Map")
for tok in (*base_tokens, *required):
    assert tok in plain, f"Rich Dashboard missing {tok!r}:\n{plain}"
PY
}

# Assert a Python expression against a JSON file (parsed object bound to `d`, extra args in `sys.argv[2:]`).
assert_json_file() {
  local file="$1" expr="$2"; shift 2
  python3 -c "import json, sys; d = json.load(open(sys.argv[1], encoding='utf-8')); $expr" "$file" "$@"
}

# Portable SHA-256 hex digest helper (works on Linux and macOS without requiring GNU sha256sum).
file_sha256() {
  python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"
}

# Assert that a file does not match a grep pattern (safe under BATS set -e).
# Usage: assert_not_grep_file <pattern> <file>
assert_not_grep_file() {
  local pattern="$1" file="$2" rc=0
  if [ ! -f "$file" ]; then
    echo "File not found: $file" >&2
    return 1
  fi
  if grep -q -- "$pattern" "$file"; then
    echo "Unexpected match '$pattern' in $file" >&2
    return 1
  else
    rc=$?
    if [ "$rc" -ne 1 ]; then
      echo "grep failed (exit $rc) for '$pattern' in $file" >&2
      return "$rc"
    fi
  fi
  return 0
}

# Assert that a text string does not match a grep pattern (safe under BATS set -e).
# Usage: assert_not_grep_text <pattern> <text>
assert_not_grep_text() {
  local pattern="$1" text="$2" rc=0
  if grep -q -- "$pattern" <<<"$text"; then
    echo "Unexpected match '$pattern' in output" >&2
    return 1
  else
    rc=$?
    if [ "$rc" -ne 1 ]; then
      echo "grep failed (exit $rc) for '$pattern' in output" >&2
      return "$rc"
    fi
  fi
  return 0
}

count_find() {
  local out
  out="$(find "$@")" || return $?
  if [ -z "$out" ]; then
    echo 0
  else
    printf '%s\n' "$out" | wc -l | tr -d ' '
  fi
}

# Assert the number of entries matched by find (safe under BATS set -e; fails if find fails).
# Usage: assert_find_count <-eq|-ge|-gt> <expected> <find-args...>
assert_find_count() {
  local op="$1" expected="$2" actual
  shift 2
  actual="$(count_find "$@")" || return $?
  if ! [ "$actual" "$op" "$expected" ]; then
    echo "Expected find count $op $expected, got $actual (args: $*)" >&2
    return 1
  fi
}

write_minimal_preset() {
  local dest="$1" name="$2" cmd_model="$3"
  mkdir -p "$(dirname "$dest")"
  cat > "$dest" <<MD
# Model Map: \`$name\` (Overlay)

## Swarm Role Assignments

| Role | Default Model | Band | Higher or Reserve | Subagent Abstract Tier |
| --- | --- | --- | --- | --- |
| **Commander** | **$cmd_model** | \`heavy\` | reserve | \`inherit\` |
| **Investigator** | **${cmd_model}-Inv** | \`light\` | reserve | \`flash\` |
| **Implementer** | **${cmd_model}-Impl** | \`heavy\` | reserve | \`inherit\` |
| **Auditor (Internal)** | **${cmd_model}-Aud** | \`medium\` | reserve | \`inherit\` |
| **Consistency** | **${cmd_model}-Con** | \`heavy\` | reserve | \`inherit\` |
| **External Audit** | **Claude Opus 5.5** | \`heavy\` | reserve | \`N/A (cross-vendor)\` |
MD
}
