#!/usr/bin/env bash
# Claude Code ターゲットアダプタ（install.sh から source して run_target_claude を呼び出す）。
#
#   ~/.claude/CLAUDE.md     -> templates/generic/rules/*.md（＋ --extra-dir 後勝ち、response-language.md）を管理ブロック結合
#   ~/.claude/skills/*      -> templates/generic/skills/*/（＋ --extra-dir 後勝ち）
#   ~/.claude/settings.json -> PreToolUse (Bash: templates/claude/hooks/guard-shell.sh) + Stop (templates/claude/hooks/stop-backlog.sh)

claude_hooks_manual_hint() {
  local guard_cmd="$1" stop_cmd="$2"
  ui_warn "~/.claude/settings.json is not valid strict JSON; skipped auto-merge."
  echo "  Add hooks.PreToolUse / hooks.Stop manually using templates/claude/hooks/settings.json as reference:" >&2
  if [ -n "$guard_cmd" ]; then
    echo "  PreToolUse (Bash): $guard_cmd" >&2
  fi
  echo "  Stop: $stop_cmd" >&2
}

# Idempotently merge & deduplicate hooks.PreToolUse (Bash) and hooks.Stop when strict JSON.
# Preserves all other settings and user hooks. Prints "merged" / "updated" / "uptodate", or exits 2.
merge_claude_settings_hooks() {
  local src="$1" out="$2" guard_cmd="$3" stop_cmd="$4" include_guard="$5"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, re, sys

src, out, guard_cmd, stop_cmd, include_guard_str = sys.argv[1:6]
include_guard = include_guard_str == "1"

guard_re = re.compile(r"(?:^|[/\s\x27\"])templates/claude/hooks/guard-shell\.sh[\x27\"]?\s*$")
stop_re = re.compile(r"(?:^|[/\s\x27\"])templates/claude/hooks/stop-backlog\.sh[\x27\"]?\s*$")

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
had_any_managed = False

if not isinstance(obj.get("hooks"), dict):
    obj["hooks"] = {}

def is_matching_cmd(hook, target_cmd, regex):
    if not isinstance(hook, dict):
        return False
    cmd = hook.get("command")
    if not isinstance(cmd, str):
        return False
    return cmd == target_cmd or bool(regex.search(cmd))

def upsert_hook_group(groups, desired_matcher, target_cmd, regex, timeout_val):
    global had_any_managed
    desired_hook = {"type": "command", "command": target_cmd, "timeout": timeout_val}
    out_groups = []
    placed = False
    for grp in groups:
        if not isinstance(grp, dict):
            out_groups.append(grp)
            continue
        inner = grp.get("hooks")
        if not isinstance(inner, list):
            out_groups.append(grp)
            continue
        kept = []
        grp_had_match = False
        for h in inner:
            if is_matching_cmd(h, target_cmd, regex):
                had_any_managed = True
                grp_had_match = True
            else:
                kept.append(h)
        if grp_had_match:
            if not placed and (desired_matcher is None or grp.get("matcher") == desired_matcher):
                new_grp = dict(grp)
                new_grp["hooks"] = kept + [desired_hook]
                out_groups.append(new_grp)
                placed = True
            elif kept:
                new_grp = dict(grp)
                new_grp["hooks"] = kept
                out_groups.append(new_grp)
        else:
            out_groups.append(grp)
    if not placed:
        new_entry = {"hooks": [desired_hook]}
        if desired_matcher is not None:
            new_entry = {"matcher": desired_matcher, "hooks": [desired_hook]}
        out_groups.append(new_entry)
    return out_groups

if include_guard:
    raw_pre = obj["hooks"].get("PreToolUse")
    pre_list = raw_pre if isinstance(raw_pre, list) else []
    obj["hooks"]["PreToolUse"] = upsert_hook_group(pre_list, "Bash", guard_cmd, guard_re, 10)

raw_stop = obj["hooks"].get("Stop")
stop_list = raw_stop if isinstance(raw_stop, list) else []
obj["hooks"]["Stop"] = upsert_hook_group(stop_list, None, stop_cmd, stop_re, 5)

new_snapshot = json.dumps(obj, sort_keys=True, ensure_ascii=False)
if new_snapshot == orig_snapshot:
    print("uptodate")
    sys.exit(0)

with open(out, "w", encoding="utf-8") as f:
    json.dump(obj, f, indent=2, ensure_ascii=False)
    f.write("\n")
print("updated" if had_any_managed else "merged")
' "$src" "$out" "$guard_cmd" "$stop_cmd" "$include_guard"
  elif command -v node >/dev/null 2>&1; then
    node -e '
      const fs = require("fs");
      const [src, out, guardCmd, stopCmd, includeGuardStr] = process.argv.slice(1);
      const includeGuard = includeGuardStr === "1";
      const guardRe = /(?:^|[\/\s\x27"])templates\/claude\/hooks\/guard-shell\.sh[\x27"]?\s*$/;
      const stopRe = /(?:^|[\/\s\x27"])templates\/claude\/hooks\/stop-backlog\.sh[\x27"]?\s*$/;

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
      let hadAnyManaged = false;

      if (!obj.hooks || typeof obj.hooks !== "object" || Array.isArray(obj.hooks)) obj.hooks = {};

      const isMatching = (h, targetCmd, re) => Boolean(
        h && typeof h === "object" && !Array.isArray(h) && typeof h.command === "string" &&
        (h.command === targetCmd || re.test(h.command))
      );

      const upsertGroup = (groups, desiredMatcher, targetCmd, re, timeoutVal) => {
        const desiredHook = { type: "command", command: targetCmd, timeout: timeoutVal };
        const outGroups = [];
        let placed = false;
        for (const grp of groups) {
          if (!grp || typeof grp !== "object" || Array.isArray(grp) || !Array.isArray(grp.hooks)) {
            outGroups.push(grp);
            continue;
          }
          const kept = [];
          let matched = false;
          for (const h of grp.hooks) {
            if (isMatching(h, targetCmd, re)) {
              hadAnyManaged = true;
              matched = true;
            } else {
              kept.push(h);
            }
          }
          if (matched) {
            if (!placed && (desiredMatcher === null || grp.matcher === desiredMatcher)) {
              outGroups.push({ ...grp, hooks: kept.concat([desiredHook]) });
              placed = true;
            } else if (kept.length > 0) {
              outGroups.push({ ...grp, hooks: kept });
            }
          } else {
            outGroups.push(grp);
          }
        }
        if (!placed) {
          outGroups.push(desiredMatcher !== null
            ? { matcher: desiredMatcher, hooks: [desiredHook] }
            : { hooks: [desiredHook] });
        }
        return outGroups;
      };

      if (includeGuard) {
        const preList = Array.isArray(obj.hooks.PreToolUse) ? obj.hooks.PreToolUse : [];
        obj.hooks.PreToolUse = upsertGroup(preList, "Bash", guardCmd, guardRe, 10);
      }
      const stopList = Array.isArray(obj.hooks.Stop) ? obj.hooks.Stop : [];
      obj.hooks.Stop = upsertGroup(stopList, null, stopCmd, stopRe, 5);

      if (stableJson(obj) === origSnapshot) {
        console.log("uptodate");
        process.exit(0);
      }
      fs.writeFileSync(out, JSON.stringify(obj, null, 2) + "\n", "utf8");
      console.log(hadAnyManaged ? "updated" : "merged");
    ' "$src" "$out" "$guard_cmd" "$stop_cmd" "$include_guard"
  else
    return 3
  fi
}

install_claude_hooks() {
  local config_dir="$1"
  local dest="$config_dir/settings.json"
  local claude_dir="${CLAUDE_DIR:-$REPO_ROOT/templates/claude}"
  local guard="$claude_dir/hooks/guard-shell.sh"
  local stop_hook="$claude_dir/hooks/stop-backlog.sh"
  local guard_cmd="'${guard//\'/\'\\\'\'}'"
  local stop_cmd="'${stop_hook//\'/\'\\\'\'}'"
  local include_guard=1
  if [ "${SKIP_SHELL_GUARD:-0}" -eq 1 ]; then
    include_guard=0
  fi

  chmod +x "$guard" "$stop_hook"
  mkdir -p "$config_dir"

  if ! command -v python3 >/dev/null 2>&1 && ! command -v node >/dev/null 2>&1; then
    CUR_HOOK_STATUS="hooks: manual"
    ui_warn "python3/node not found; cannot auto-merge ~/.claude/settings.json."
    claude_hooks_manual_hint "$([ "$include_guard" -eq 1 ] && printf '%s' "$guard_cmd" || true)" "$stop_cmd"
    return 0
  fi

  local src tmp result rc=0
  src="$dest"
  tmp="$(mktemp)"
  if [ ! -f "$dest" ]; then
    src="$(mktemp)"
    echo '{}' > "$src"
  fi
  result="$(merge_claude_settings_hooks "$src" "$tmp" "$guard_cmd" "$stop_cmd" "$include_guard")" || rc=$?
  if [ "$src" != "$dest" ]; then
    rm -f "$src"
  fi
  case "$rc" in
    0) ;;
    *)
      rm -f "$tmp"
      CUR_HOOK_STATUS="hooks: manual"
      claude_hooks_manual_hint "$([ "$include_guard" -eq 1 ] && printf '%s' "$guard_cmd" || true)" "$stop_cmd"
      return 0
      ;;
  esac

  local hook_label="hooks"
  if [ "$include_guard" -eq 0 ]; then
    hook_label="stop-hook"
  fi

  if [ "$result" = "merged" ] || [ "$result" = "updated" ]; then
    commit_json_file "$dest" "$tmp"
    if [ "$result" = "updated" ]; then
      CUR_HOOK_STATUS="${hook_label}: updated"
      if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
        echo "Updated Claude Code hooks in ~/.claude/settings.json."
      fi
    else
      CUR_HOOK_STATUS="${hook_label}: added"
      if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
        echo "Added Claude Code hooks to ~/.claude/settings.json."
      fi
    fi
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      if [ "$include_guard" -eq 1 ]; then
        echo "  PreToolUse (Bash): $guard_cmd"
      else
        echo "  PreToolUse (Bash): (skipped: --skip-shell-guard)"
      fi
      echo "  Stop (backlog):    $stop_cmd"
    fi
  else
    CUR_HOOK_STATUS="${hook_label}: up-to-date"
    if [ "${DETAIL_OUTPUT:-0}" -eq 1 ]; then
      echo "Claude Code hooks are up-to-date."
    fi
  fi
  rm -f "$tmp"
}

post_install_target_claude() {
  local config_dir="$1" template_dir="${2:-}"
  if [ -n "$template_dir" ]; then
    CLAUDE_DIR="$template_dir"
  fi
  install_claude_hooks "$config_dir"
}
