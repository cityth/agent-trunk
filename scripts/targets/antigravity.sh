#!/usr/bin/env bash
# Antigravity ターゲットアダプタ（install.sh から source して run_target_antigravity を呼び出す）。
#
#   ~/.gemini/config/rules/*    -> <repo>/templates/generic/rules/*.md（＋ --extra-dir 後勝ち、response-language.md）
#   ~/.gemini/config/skills/*   -> <repo>/templates/generic/skills/*/（＋ --extra-dir 後勝ち）
#   ~/.gemini/config/hooks.json -> agent-trunk-shell-guard (PreToolUse: run_command)

antigravity_hooks_manual_hint() {
  local guard_cmd="$1"
  ui_warn "~/.gemini/config/hooks.json is not valid strict JSON; skipped auto-merge."
  echo "  Add agent-trunk-shell-guard manually using templates/generic/hooks/hooks.json as reference:" >&2
  echo "  command: $guard_cmd" >&2
}

# Merge/update "agent-trunk-shell-guard" only when strict JSON (preserving other hooks).
# Outputs "merged" / "updated" / "uptodate", or exits 2 if unreadable.
merge_antigravity_hooks() {
  local src="$1" out="$2" guard_path="$3"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys

src, out, guard_path = sys.argv[1:4]
cmd = "'"'"'" + guard_path.replace("'"'"'", "'"'"'\\'"'"''"'"'") + "'"'"'"
desired = {
    "PreToolUse": [
        {
            "matcher": "run_command",
            "hooks": [
                {
                    "type": "command",
                    "command": cmd,
                    "timeout": 10,
                }
            ],
        }
    ]
}

try:
    with open(src, "r", encoding="utf-8-sig") as f:
        raw = f.read()
except OSError:
    raw = ""

try:
    obj = json.loads(raw) if raw.strip() else {}
except Exception:
    sys.exit(2)

if not isinstance(obj, dict):
    sys.exit(2)

key = "agent-trunk-shell-guard"
existed = key in obj
if existed and obj[key] == desired:
    print("uptodate")
    sys.exit(0)

obj[key] = desired
with open(out, "w", encoding="utf-8") as f:
    json.dump(obj, f, indent=2, ensure_ascii=False)
    f.write("\n")
print("updated" if existed else "merged")
' "$src" "$out" "$guard_path"
  elif command -v node >/dev/null 2>&1; then
    node -e '
      const fs = require("fs");
      const [src, out, guardPath] = process.argv.slice(1);
      const cmd = "\x27" + guardPath.replace(/\x27/g, "\x27\\\x27\x27") + "\x27";
      const desired = {
        PreToolUse: [
          {
            matcher: "run_command",
            hooks: [{ type: "command", command: cmd, timeout: 10 }],
          },
        ],
      };
      let raw = "";
      try { raw = fs.readFileSync(src, "utf8").replace(/^\uFEFF/, ""); } catch { raw = ""; }
      let obj;
      try { obj = raw.trim() ? JSON.parse(raw) : {}; } catch { process.exit(2); }
      if (!obj || typeof obj !== "object" || Array.isArray(obj)) process.exit(2);
      const key = "agent-trunk-shell-guard";
      const existed = Object.prototype.hasOwnProperty.call(obj, key);
      if (existed && JSON.stringify(obj[key]) === JSON.stringify(desired)) {
        console.log("uptodate");
        process.exit(0);
      }
      obj[key] = desired;
      fs.writeFileSync(out, JSON.stringify(obj, null, 2) + "\n");
      console.log(existed ? "updated" : "merged");
    ' "$src" "$out" "$guard_path"
  else
    return 3
  fi
}

install_antigravity_shell_guard() {
  local config_dir="$1"
  local dest="$config_dir/hooks.json"
  local guard="$GENERIC_DIR/hooks/guard-shell.sh"
  local guard_cmd="'${guard//\'/\'\\\'\'}'"
  chmod +x "$guard"
  mkdir -p "$config_dir"

  if ! command -v python3 >/dev/null 2>&1 && ! command -v node >/dev/null 2>&1; then
    CUR_HOOK_STATUS="shell-guard: manual"
    ui_warn "python3/node not found; cannot auto-merge ~/.gemini/config/hooks.json."
    antigravity_hooks_manual_hint "$guard_cmd"
    return 0
  fi

  local src tmp result rc=0
  src="$dest"
  tmp="$(mktemp)"
  if [ ! -f "$dest" ]; then
    src="$(mktemp)"
    echo '{}' > "$src"
  fi
  result="$(merge_antigravity_hooks "$src" "$tmp" "$guard")" || rc=$?
  if [ "$src" != "$dest" ]; then
    rm -f "$src"
  fi
  case "$rc" in
    0) ;;
    *) rm -f "$tmp"; CUR_HOOK_STATUS="shell-guard: manual"; antigravity_hooks_manual_hint "$guard_cmd"; return 0 ;;
  esac

  if [ "$result" = "merged" ] || [ "$result" = "updated" ]; then
    commit_json_file "$dest" "$tmp"
    if [ "$result" = "updated" ]; then
      CUR_HOOK_STATUS="shell-guard: updated"
      if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
        echo "Updated Antigravity shell guard in ~/.gemini/config/hooks.json."
        echo "  command: $guard_cmd"
      fi
    else
      CUR_HOOK_STATUS="shell-guard: added"
      if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
        echo "Added Antigravity shell guard to ~/.gemini/config/hooks.json."
        echo "  command: $guard_cmd"
      fi
    fi
  else
    CUR_HOOK_STATUS="shell-guard: up-to-date"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "Antigravity shell guard is up-to-date."
    fi
  fi
  rm -f "$tmp"
}

post_install_target_antigravity() {
  local config_dir="$1"
  if [ "$SKIP_SHELL_GUARD" -eq 1 ]; then
    CUR_HOOK_STATUS="shell-guard: skipped"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "Skipped Antigravity shell guard setup (--skip-shell-guard)."
    fi
  else
    install_antigravity_shell_guard "$config_dir"
  fi
}
