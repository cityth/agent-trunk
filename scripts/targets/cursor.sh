#!/usr/bin/env bash
# Cursor ターゲットアダプタ（install.sh から source して run_target_cursor を呼び出す）。
#
#   ~/.cursor/skills/*   -> <repo>/templates/generic/skills/*/（＋ --extra-dir 後勝ち）
#   ~/.cursor/hooks.json -> beforeShellExecution (templates/cursor/hooks/guard-shell.sh, failClosed: true)
#   Cursor settings.json -> cursor.general.globalCursorIgnoreList
#   User Rules コピー    -> templates/generic/rules/{principles.md,roots.md}

CURSOR_USER_RULES_FILES=(principles.md roots.md)
CURSOR_IGNORE_KEY="cursor.general.globalCursorIgnoreList"
CURSOR_IGNORE_PATTERNS=(
  '**/.env'
  '**/.env.*'
  '!**/.env.example'
  '**/*.pem'
  '**/*.key'
  '**/id_rsa*'
  '**/credentials*.json'
  '**/secrets*.json'
)

cursor_settings_path() {
  case "$(uname -s)" in
    Darwin) echo "$HOME/Library/Application Support/Cursor/User/settings.json" ;;
    *) echo "${XDG_CONFIG_HOME:-$HOME/.config}/Cursor/User/settings.json" ;;
  esac
}

cursor_ignore_manual_hint() {
  ui_warn "Cursor settings.json has comments/trailing commas or invalid JSON; skipped auto-merge."
  echo "  Add these patterns manually to Cursor Settings > globalCursorIgnoreList:" >&2
  printf '    %s\n' "${CURSOR_IGNORE_PATTERNS[@]}" >&2
}

# Rewrite only when strict JSON (never strip comments from JSONC files).
# Prints "merged" / "uptodate", or exits 2 if unreadable.
merge_cursor_ignore_json() {
  local src="$1" out="$2"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys

src, out, key = sys.argv[1:4]
patterns = sys.argv[4:]
try:
    with open(src, "r", encoding="utf-8-sig") as f:
        raw = f.read()
except OSError:
    sys.exit(2)

try:
    obj = json.loads(raw) if raw.strip() else {}
except Exception:
    sys.exit(2)

if not isinstance(obj, dict):
    sys.exit(2)

val = obj.get(key)
if val is None:
    current = []
elif isinstance(val, list):
    current = list(val)
else:
    current = [val]

add = [p for p in patterns if p not in current]
if not add:
    print("uptodate")
    sys.exit(0)

obj[key] = current + add
with open(out, "w", encoding="utf-8") as f:
    json.dump(obj, f, indent=4, ensure_ascii=False)
    f.write("\n")
print("merged")
' "$src" "$out" "$CURSOR_IGNORE_KEY" "${CURSOR_IGNORE_PATTERNS[@]}"
  elif command -v node >/dev/null 2>&1; then
    node -e '
      const fs = require("fs");
      const [src, out, key, ...patterns] = process.argv.slice(1);
      let raw = fs.readFileSync(src, "utf8").replace(/^\uFEFF/, "");
      let obj;
      try { obj = raw.trim() ? JSON.parse(raw) : {}; } catch { process.exit(2); }
      if (obj === null || typeof obj !== "object" || Array.isArray(obj)) process.exit(2);
      const current = obj[key] == null ? [] : [].concat(obj[key]);
      const add = patterns.filter((p) => !current.includes(p));
      if (add.length === 0) { console.log("uptodate"); process.exit(0); }
      obj[key] = current.concat(add);
      fs.writeFileSync(out, JSON.stringify(obj, null, 4) + "\n");
      console.log("merged");
    ' "$src" "$out" "$CURSOR_IGNORE_KEY" "${CURSOR_IGNORE_PATTERNS[@]}"
  elif command -v jq >/dev/null 2>&1; then
    local patterns_json work rc=0
    patterns_json="$(jq -n '$ARGS.positional' --args "${CURSOR_IGNORE_PATTERNS[@]}")"
    work="$(mktemp)"
    if [ -z "$(tr -d '[:space:]' < "$src")" ]; then
      echo '{}' > "$work"
    else
      cat "$src" > "$work"
    fi
    if ! jq -e 'type == "object"' "$work" >/dev/null 2>&1; then
      rc=2
    elif jq -e --arg k "$CURSOR_IGNORE_KEY" --argjson p "$patterns_json" \
        '((.[$k] // []) | if type == "array" then . else [.] end) as $c | ($p - $c) | length == 0' "$work" >/dev/null; then
      echo "uptodate"
    else
      jq --indent 4 --arg k "$CURSOR_IGNORE_KEY" --argjson p "$patterns_json" \
        '((.[$k] // []) | if type == "array" then . else [.] end) as $c | .[$k] = $c + ($p - $c)' "$work" > "$out"
      echo "merged"
    fi
    rm -f "$work"
    return "$rc"
  else
    return 3
  fi
}

CURSOR_IGNORE_STAT=""
CURSOR_HOOKS_STAT=""

merge_cursor_ignore() {
  local settings
  settings="$(cursor_settings_path)"
  if [ ! -f "$settings" ]; then
    CURSOR_IGNORE_STAT="ignore: skipped"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "Cursor settings.json not found; skipped global ignore merge: $settings"
    fi
    return 0
  fi

  local tmp result rc=0
  tmp="$(mktemp)"
  result="$(merge_cursor_ignore_json "$settings" "$tmp")" || rc=$?
  case "$rc" in
    0) ;;
    3) rm -f "$tmp"; CURSOR_IGNORE_STAT="ignore: manual"; ui_warn "python3/node/jq not found; cannot auto-merge Cursor global ignore."; cursor_ignore_manual_hint; return 0 ;;
    *) rm -f "$tmp"; CURSOR_IGNORE_STAT="ignore: manual"; cursor_ignore_manual_hint; return 0 ;;
  esac

  if [ "$result" = "merged" ]; then
    commit_json_file "$settings" "$tmp"
    CURSOR_IGNORE_STAT="ignore: added"
    NEXT_CURSOR_IGNORE_UPDATED=1
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "Added secret patterns to Cursor global ignore. Restart Cursor if not applied immediately."
    fi
  else
    CURSOR_IGNORE_STAT="ignore: up-to-date"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "Cursor global ignore is up-to-date."
    fi
  fi
  rm -f "$tmp"
}

cursor_hooks_manual_hint() {
  local guard="$1" stop_hook="${2:-}"
  ui_warn "~/.cursor/hooks.json is not valid strict JSON; skipped auto-merge."
  echo "  Add the following manually using templates/cursor/hooks/hooks.json as reference:" >&2
  if [ -n "$guard" ]; then
    echo "  beforeShellExecution: { \"command\": \"$guard\", \"failClosed\": true }" >&2
  fi
  if [ -n "$stop_hook" ]; then
    echo "  stop:                 { \"command\": \"$stop_hook\" }" >&2
  fi
}

# Merge & deduplicate beforeShellExecution (optional) and stop (backlog hook) when strict JSON.
# Prints "merged" / "updated" / "uptodate", or exits 2 if unreadable.
merge_cursor_hooks() {
  local src="$1" out="$2" guard="$3" stop_hook="${4:-}" include_guard="${5:-1}"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, re, sys

src, out, command, stop_cmd, include_guard_str = sys.argv[1:6]
include_guard = include_guard_str == "1"
guard_re = re.compile(r"(?:^|[/\s\x27\"])(?:(?:cursor-)?agent-trunk/(?:templates/cursor/)?hooks/guard-shell\.sh)[\x27\"]?\s*$")
stop_re = re.compile(r"(?:^|[/\s\x27\"])templates/cursor/hooks/stop-backlog\.sh[\x27\"]?\s*$")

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

orig_snapshot = json.dumps(obj, sort_keys=True, ensure_ascii=False)

if not obj.get("version"):
    obj["version"] = 1
if not isinstance(obj.get("hooks"), dict):
    obj["hooks"] = {}

had_managed = False

if include_guard and command:
    raw_list = obj["hooks"].get("beforeShellExecution")
    lst = raw_list if isinstance(raw_list, list) else []

    def is_guard(hook):
        if not isinstance(hook, dict):
            return False
        cmd = hook.get("command")
        if not isinstance(cmd, str):
            return False
        return cmd == command or bool(guard_re.search(cmd))

    replaced = False
    nxt = []
    for hook in lst:
        if is_guard(hook):
            had_managed = True
            if not replaced:
                merged_hook = dict(hook)
                merged_hook["command"] = command
                merged_hook["failClosed"] = True
                nxt.append(merged_hook)
                replaced = True
        else:
            nxt.append(hook)
    if not replaced:
        nxt.append({"command": command, "failClosed": True})
    obj["hooks"]["beforeShellExecution"] = nxt

if stop_cmd:
    raw_stop = obj["hooks"].get("stop")
    stop_lst = raw_stop if isinstance(raw_stop, list) else []

    def is_stop(hook):
        if not isinstance(hook, dict):
            return False
        cmd = hook.get("command")
        if not isinstance(cmd, str):
            return False
        return cmd == stop_cmd or bool(stop_re.search(cmd))

    s_replaced = False
    s_nxt = []
    for hook in stop_lst:
        if is_stop(hook):
            had_managed = True
            if not s_replaced:
                merged_stop = dict(hook)
                merged_stop["command"] = stop_cmd
                s_nxt.append(merged_stop)
                s_replaced = True
        else:
            s_nxt.append(hook)
    if not s_replaced:
        s_nxt.append({"command": stop_cmd})
    obj["hooks"]["stop"] = s_nxt

if json.dumps(obj, sort_keys=True, ensure_ascii=False) == orig_snapshot:
    print("uptodate")
    sys.exit(0)

with open(out, "w", encoding="utf-8") as f:
    json.dump(obj, f, indent=4, ensure_ascii=False)
    f.write("\n")
print("updated" if had_managed else "merged")
' "$src" "$out" "$guard" "$stop_hook" "$include_guard"
  elif command -v node >/dev/null 2>&1; then
    node -e '
      const fs = require("fs");
      const [src, out, command, stopCmd, includeGuardStr] = process.argv.slice(1);
      const includeGuard = includeGuardStr === "1";
      const guardRe = /(?:^|[\/\s\x27"])(?:(?:cursor-)?agent-trunk\/(?:templates\/cursor\/)?hooks\/guard-shell\.sh)[\x27"]?\s*$/;
      const stopRe = /(?:^|[\/\s\x27"])templates\/cursor\/hooks\/stop-backlog\.sh[\x27"]?\s*$/;
      let raw = "";
      try { raw = fs.readFileSync(src, "utf8").replace(/^\uFEFF/, ""); } catch { raw = ""; }
      let obj;
      try { obj = raw.trim() ? JSON.parse(raw) : {}; } catch { process.exit(2); }
      if (!obj || typeof obj !== "object" || Array.isArray(obj)) process.exit(2);

      const stableJson = (v) => {
        if (Array.isArray(v)) return "[" + v.map(stableJson).join(",") + "]";
        if (v && typeof v === "object") {
          return "{" + Object.keys(v).sort().map((k) => JSON.stringify(k) + ":" + stableJson(v[k])).join(",") + "}";
        }
        return JSON.stringify(v);
      };
      const origSnapshot = stableJson(obj);

      if (!obj.version) obj.version = 1;
      if (!obj.hooks || typeof obj.hooks !== "object" || Array.isArray(obj.hooks)) obj.hooks = {};

      let hadManaged = false;

      if (includeGuard && command) {
        const list = Array.isArray(obj.hooks.beforeShellExecution) ? obj.hooks.beforeShellExecution : [];
        const isGuard = (hook) => Boolean(
          hook && typeof hook === "object" && typeof hook.command === "string" &&
          (hook.command === command || guardRe.test(hook.command))
        );
        let replaced = false;
        const next = [];
        for (const hook of list) {
          if (isGuard(hook)) {
            hadManaged = true;
            if (!replaced) {
              next.push({ ...hook, command, failClosed: true });
              replaced = true;
            }
          } else {
            next.push(hook);
          }
        }
        if (!replaced) {
          next.push({ command, failClosed: true });
        }
        obj.hooks.beforeShellExecution = next;
      }

      if (stopCmd) {
        const stopList = Array.isArray(obj.hooks.stop) ? obj.hooks.stop : [];
        const isStop = (hook) => Boolean(
          hook && typeof hook === "object" && typeof hook.command === "string" &&
          (hook.command === stopCmd || stopRe.test(hook.command))
        );
        let sReplaced = false;
        const sNext = [];
        for (const hook of stopList) {
          if (isStop(hook)) {
            hadManaged = true;
            if (!sReplaced) {
              sNext.push({ ...hook, command: stopCmd });
              sReplaced = true;
            }
          } else {
            sNext.push(hook);
          }
        }
        if (!sReplaced) {
          sNext.push({ command: stopCmd });
        }
        obj.hooks.stop = sNext;
      }

      if (stableJson(obj) === origSnapshot) {
        console.log("uptodate");
        process.exit(0);
      }
      fs.writeFileSync(out, JSON.stringify(obj, null, 4) + "\n");
      console.log(hadManaged ? "updated" : "merged");
    ' "$src" "$out" "$guard" "$stop_hook" "$include_guard"
  else
    return 3
  fi
}

install_cursor_shell_guard() {
  local config_dir="$1"
  local dest="$config_dir/hooks.json"
  local guard="$CURSOR_DIR/hooks/guard-shell.sh"
  local stop_hook="$CURSOR_DIR/hooks/stop-backlog.sh"
  local include_guard=1
  if [ "${SKIP_SHELL_GUARD:-0}" -eq 1 ]; then
    include_guard=0
  fi
  chmod +x "$guard" "$stop_hook"
  mkdir -p "$config_dir"

  if ! command -v python3 >/dev/null 2>&1 && ! command -v node >/dev/null 2>&1; then
    CURSOR_HOOKS_STAT="hooks: manual"
    ui_warn "python3/node not found; cannot auto-merge ~/.cursor/hooks.json."
    cursor_hooks_manual_hint "$([ "$include_guard" -eq 1 ] && printf '%s' "$guard" || true)" "$stop_hook"
    return 0
  fi

  local src tmp result rc=0
  src="$dest"
  tmp="$(mktemp)"
  if [ ! -f "$dest" ]; then
    src="$(mktemp)"
    echo '{}' > "$src"
  fi
  result="$(merge_cursor_hooks "$src" "$tmp" "$guard" "$stop_hook" "$include_guard")" || rc=$?
  if [ "$src" != "$dest" ]; then
    rm -f "$src"
  fi
  case "$rc" in
    0) ;;
    *)
      rm -f "$tmp"
      CURSOR_HOOKS_STAT="hooks: manual"
      cursor_hooks_manual_hint "$([ "$include_guard" -eq 1 ] && printf '%s' "$guard" || true)" "$stop_hook"
      return 0
      ;;
  esac

  local h_lbl="hooks"
  if [ "$include_guard" -eq 0 ]; then
    h_lbl="stop-hook"
  fi

  if [ "$result" = "merged" ] || [ "$result" = "updated" ]; then
    commit_json_file "$dest" "$tmp"
    if [ "$result" = "updated" ]; then
      CURSOR_HOOKS_STAT="${h_lbl}: updated"
      if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
        echo "Updated Cursor hooks in ~/.cursor/hooks.json."
      fi
    else
      CURSOR_HOOKS_STAT="${h_lbl}: added"
      if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
        echo "Added Cursor hooks to ~/.cursor/hooks.json."
      fi
    fi
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      if [ "$include_guard" -eq 1 ]; then
        echo "  command: $guard"
      fi
      echo "  stop:    $stop_hook"
    fi
  else
    CURSOR_HOOKS_STAT="${h_lbl}: up-to-date"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "Cursor hooks are up-to-date."
    fi
  fi
  rm -f "$tmp"
}

# Strip YAML frontmatter and outer blank lines (User Rules only needs the body).
cursor_rules_body() {
  awk '
    { sub(/\r$/, "") }
    NR == 1 && $0 == "---" { fm = 1; next }
    fm { if ($0 == "---") fm = 0; next }
    !started && $0 == "" { next }
    $0 == "" { blank++; next }
    { started = 1; for (; blank > 0; blank--) print ""; print }
  ' "$1"
}

# Build combined User Rules text (principles + Engineering Roots joined by ---).
cursor_user_rules_text() {
  local f first=1
  for f in "${CURSOR_USER_RULES_FILES[@]}"; do
    [ "$first" -eq 1 ] || printf '\n---\n\n'
    first=0
    cursor_rules_body "$GENERIC_DIR/rules/$f"
  done
}

copy_cursor_rules() {
  local f
  for f in "${CURSOR_USER_RULES_FILES[@]}"; do
    [ -f "$GENERIC_DIR/rules/$f" ] || return 1
  done
  if command -v pbcopy >/dev/null 2>&1; then
    cursor_user_rules_text | pbcopy
  elif command -v powershell.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
    # Use PowerShell UTF-8 clipboard to avoid clip.exe encoding corruption.
    local tmp rc=0
    tmp="$(mktemp)"
    cursor_user_rules_text > "$tmp"
    powershell.exe -NoProfile -Command \
      "Get-Content -LiteralPath '$(wslpath -w "$tmp")' -Raw -Encoding UTF8 | Set-Clipboard" >/dev/null || rc=$?
    rm -f "$tmp"
    return "$rc"
  elif command -v wl-copy >/dev/null 2>&1; then
    cursor_user_rules_text | wl-copy 2>/dev/null
  elif command -v xclip >/dev/null 2>&1; then
    cursor_user_rules_text | xclip -selection clipboard >/dev/null 2>&1
  else
    return 1
  fi
}

post_install_target_cursor() {
  local config_dir="$1" template_dir="${2:-}"
  if [ -n "$template_dir" ]; then
    CURSOR_DIR="$template_dir"
  elif [ -z "${CURSOR_DIR:-}" ]; then
    CURSOR_DIR="$REPO_ROOT/templates/cursor"
  fi
  if [ ! -d "$GENERIC_DIR/rules" ]; then
    ui_err "shared rules directory not found: $GENERIC_DIR/rules"
    exit 1
  fi

  NEXT_CURSOR_SELECTED=1
  CURSOR_IGNORE_STAT=""
  CURSOR_HOOKS_STAT=""
  merge_cursor_ignore

  if [ "$SKIP_SHELL_GUARD" -eq 1 ] && [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
    echo "Skipped Cursor shell guard setup (configuring Stop hook only)."
  fi
  install_cursor_shell_guard "$config_dir"

  local clip_stat=""
  if copy_cursor_rules; then
    NEXT_CURSOR_CLIPBOARD_OK=1
    clip_stat="clipboard: copied"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "Copied combined principles.md + roots.md to clipboard."
      echo "Paste into Cursor Settings > Rules > User Rules."
    fi
  else
    NEXT_CURSOR_CLIPBOARD_OK=0
    clip_stat="clipboard: manual"
    ui_warn "failed to copy Cursor User Rules to clipboard; copy templates/generic/rules/{principles.md,roots.md} manually."
  fi

  CUR_HOOK_STATUS="${CURSOR_HOOKS_STAT}, ${CURSOR_IGNORE_STAT}, ${clip_stat}"
}
