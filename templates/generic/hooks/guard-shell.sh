#!/bin/sh
# Shell execution guard hook supporting decision (default), permission, and hook-specific protocols.
# Reads hook JSON on stdin and prints:
#   --protocol decision      (default): {"decision":"deny"|"ask",...}
#   --protocol permission             : {"permission":"deny"|"allow","user_message":"...","agent_message":"..."}
#   --protocol hook-specific          : {"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"..."}} on deny; empty stdout on non-deny
# Non-denied commands in decision mode return "ask" (respecting Always-Allow cache
# without escalating permissions to auto-allow).
# Uses python3 from the standard library because hooks start before uv is available.
# Threat Model: Best-effort accidental-command guardrail for normal agent shell calls
#   (blocks force/mirror/protected-ref-delete git pushes, git reset --hard, direct merges
#   into main/master, plaintext .env access, and out-of-repo recursive force deletes).
# Non-Goals: Not an adversarial shell sandbox or security isolation boundary; true OS,
#   process, network, and credential isolation belongs to the host sandbox, container/VM, and branch protections.
protocol="decision"
bad_arg=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --protocol)
      if [ "$#" -lt 2 ]; then
        bad_arg=1
        break
      fi
      protocol="$2"
      shift 2
      ;;
    --protocol=*)
      protocol="${1#--protocol=}"
      shift
      ;;
    *)
      bad_arg=1
      break
      ;;
  esac
done

emit_sh_deny() {
  msg="$1"
  if [ "$protocol" = "permission" ]; then
    printf '{"permission":"deny","user_message":"%s","agent_message":"%s"}\n' "$msg" "$msg"
  elif [ "$protocol" = "hook-specific" ]; then
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$msg"
  else
    printf '{"decision":"deny","reason":"%s"}\n' "$msg"
  fi
  exit 0
}

if [ "$bad_arg" -ne 0 ]; then
  if [ "$protocol" != "decision" ] && [ "$protocol" != "permission" ] && [ "$protocol" != "hook-specific" ]; then
    protocol="decision"
  fi
  emit_sh_deny "guard-shell.sh invalid CLI arguments."
fi

if [ "$protocol" != "decision" ] && [ "$protocol" != "permission" ] && [ "$protocol" != "hook-specific" ]; then
  protocol="decision"
  emit_sh_deny "guard-shell.sh invalid --protocol value (expected decision, permission, or hook-specific)."
fi

if ! command -v python3 >/dev/null 2>&1; then
  emit_sh_deny "guard-shell.sh requires python3. Install python3 or disable the shell guard hook."
fi
exec python3 -c '
import fnmatch, json, os, re, shlex, subprocess, sys

PROTOCOL = sys.argv[1] if len(sys.argv) > 1 else "decision"

def emit(decision, reason=""):
    if PROTOCOL == "permission":
        if decision == "deny":
            payload = {
                "permission": "deny",
                "user_message": reason,
                "agent_message": reason,
            }
        else:
            payload = {
                "permission": "allow",
                "user_message": "",
                "agent_message": "",
            }
    elif PROTOCOL == "hook-specific":
        if decision != "deny":
            return
        payload = {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "deny",
                "permissionDecisionReason": reason,
            }
        }
    else:
        payload = {"decision": decision}
        if reason:
            payload["reason"] = reason
    json.dump(payload, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")

try:
    data = json.load(sys.stdin)
    if not isinstance(data, dict):
        raise ValueError("hook payload must be a JSON object")
except Exception as exc:
    emit("deny", f"guard-shell.sh failed to parse hook input: {exc}")
    sys.exit(0)

tool_call = data.get("toolCall") if isinstance(data.get("toolCall"), dict) else {}
args = tool_call.get("args") if isinstance(tool_call.get("args"), dict) else {}
tool_input = data.get("tool_input") if isinstance(data.get("tool_input"), dict) else {}
command = args.get("CommandLine") or args.get("commandLine") or tool_input.get("command") or data.get("command") or ""
if not isinstance(command, str):
    command = ""

workspace_paths = data.get("workspacePaths") if isinstance(data.get("workspacePaths"), list) else []
fallback_cwd = workspace_paths[0] if workspace_paths and isinstance(workspace_paths[0], str) else os.getcwd()
cwd = data.get("cwd") if isinstance(data.get("cwd"), str) and data.get("cwd") else fallback_cwd

def split_segments(text):
    segments = []
    buf = []
    in_s = False
    in_d = False
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if in_s:
            buf.append(ch)
            if ch == "\x27":
                in_s = False
            i += 1
            continue
        if in_d:
            buf.append(ch)
            if ch == "\\" and i + 1 < n:
                buf.append(text[i + 1])
                i += 2
                continue
            if ch == "\"":
                in_d = False
            i += 1
            continue
        if ch == "\\" and i + 1 < n:
            buf.append(ch)
            buf.append(text[i + 1])
            i += 2
            continue
        if ch == "\x27":
            in_s = True
            buf.append(ch)
            i += 1
            continue
        if ch == "\"":
            in_d = True
            buf.append(ch)
            i += 1
            continue
        if ch == "{" and i + 1 < n and text[i + 1] == "}":
            buf.append("{}")
            i += 2
            continue
        if ch in (";", "\n", "\r", "(", ")", "{", "}"):
            seg = "".join(buf).strip()
            if seg:
                segments.append(seg)
            buf = []
            i += 1
            continue
        if ch == "|":
            seg = "".join(buf).strip()
            if seg:
                segments.append(seg)
            buf = []
            i += 2 if (i + 1 < n and text[i + 1] == "|") else 1
            continue
        if ch == "&":
            prev_ch = text[i - 1] if i > 0 else ""
            next_ch = text[i + 1] if i + 1 < n else ""
            if prev_ch in (">", "<") or next_ch == ">":
                buf.append(ch)
                i += 1
                continue
            seg = "".join(buf).strip()
            if seg:
                segments.append(seg)
            buf = []
            i += 2 if next_ch == "&" else 1
            continue
        buf.append(ch)
        i += 1
    seg = "".join(buf).strip()
    if seg:
        segments.append(seg)
    return segments

def tokenize(part):
    try:
        return shlex.split(part)
    except ValueError:
        return part.split()

def strip_env_prefix(tokens):
    i = 0
    while i < len(tokens) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[i]):
        i += 1
    return tokens[i:]

SHELL_WRAPPERS = {"sh", "bash", "zsh", "dash", "ksh", "cmd", "cmd.exe", "powershell", "powershell.exe", "pwsh"}
RTK_VALUE_OPTS = {"--config", "-c", "--format", "--output", "--max-lines", "--tee-file", "--mode", "--filter"}
RTK_PASSTHROUGH_SUBCMDS = {"proxy", "bypass", "exec", "err", "test", "summary"}

def unwrap_wrappers(tokens):
    """Unwrap transparent prefixes (sudo/env/command/nohup/exec/time/nice/timeout/xargs/rtk).
    Returns (tokens, from_xargs)."""
    from_xargs = False
    for _ in range(10):
        tokens = strip_env_prefix(tokens)
        if not tokens:
            return [], from_xargs
        base = os.path.basename(tokens[0].replace("\\", "/")).lower()
        if base == "sudo":
            i = 1
            while i < len(tokens) and tokens[i].startswith("-"):
                if tokens[i] in ("-u", "-g", "-h", "-p", "-r", "-t", "-C", "-T") and i + 1 < len(tokens):
                    i += 2
                else:
                    i += 1
            tokens = tokens[i:]
            continue
        if base == "env":
            i = 1
            while i < len(tokens):
                if tokens[i] in ("-u", "-C", "-S") and i + 1 < len(tokens):
                    i += 2
                elif tokens[i].startswith("-") or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[i]):
                    i += 1
                else:
                    break
            tokens = tokens[i:]
            continue
        if base in ("command", "nohup", "exec", "time"):
            i = 1
            while i < len(tokens) and tokens[i].startswith("-"):
                i += 1
            tokens = tokens[i:]
            continue
        if base == "nice":
            i = 1
            while i < len(tokens) and tokens[i].startswith("-"):
                if tokens[i] == "-n" and i + 1 < len(tokens):
                    i += 2
                else:
                    i += 1
            tokens = tokens[i:]
            continue
        if base == "timeout":
            i = 1
            while i < len(tokens) and tokens[i].startswith("-"):
                if tokens[i] in ("-k", "-s", "--kill-after", "--signal") and i + 1 < len(tokens):
                    i += 2
                else:
                    i += 1
            if i < len(tokens):
                i += 1  # duration argument
            tokens = tokens[i:]
            continue
        if base == "xargs":
            from_xargs = True
            i = 1
            while i < len(tokens) and tokens[i].startswith("-"):
                if tokens[i] in ("-n", "-L", "-I", "-J", "-P", "-d", "-E", "-s", "-a") and i + 1 < len(tokens):
                    i += 2
                else:
                    i += 1
            tokens = tokens[i:]
            continue
        if base in ("rtk", "rtk.exe"):
            i = 1
            saw_dd = False
            while i < len(tokens) and tokens[i].startswith("-"):
                tok = tokens[i]
                if tok == "--":
                    i += 1
                    saw_dd = True
                    break
                if tok in RTK_VALUE_OPTS and i + 1 < len(tokens):
                    i += 2
                else:
                    i += 1
            if not saw_dd and i < len(tokens) and tokens[i].lower() in RTK_PASSTHROUGH_SUBCMDS:
                subcmd = tokens[i].lower()
                i += 1
                while i < len(tokens) and tokens[i].startswith("-"):
                    if tokens[i] == "--":
                        i += 1
                        break
                    i += 1
                rest = tokens[i:]
                if subcmd in ("proxy", "bypass") and len(rest) == 1 and any(ch.isspace() for ch in rest[0]):
                    rest = tokenize(rest[0])
                tokens = rest
            else:
                tokens = tokens[i:]
            continue
        break
    return tokens, from_xargs

def expand_all_commands(text, depth=0):
    """Return list of (tokens, from_xargs) across all segments including nested sh -c / git alias."""
    if depth > 4:
        return []
    result = []
    for seg in split_segments(text):
        raw_tokens = tokenize(seg)
        tokens, from_xargs = unwrap_wrappers(raw_tokens)
        if not tokens:
            continue
        base = os.path.basename(tokens[0].replace("\\", "/")).lower()
        if base in SHELL_WRAPPERS:
            i = 1
            nested = None
            while i < len(tokens):
                low = tokens[i].lower()
                if low in ("-c", "-lc", "/c", "-command") and i + 1 < len(tokens):
                    nested = " ".join(tokens[i + 1:]) if low == "-command" else tokens[i + 1]
                    break
                if re.match(r"^-[a-z]*c$", low) and i + 1 < len(tokens):
                    nested = tokens[i + 1]
                    break
                i += 1
            if nested:
                result.extend(expand_all_commands(nested, depth + 1))
                continue
        result.append((tokens, from_xargs))
        # Expand git -c alias.<name>=<value> definitions so alias injections cannot bypass checks.
        if base in ("git", "git.exe"):
            i = 1
            while i < len(tokens):
                tok = tokens[i]
                if tok == "--":
                    break
                if tok == "-c" and i + 1 < len(tokens):
                    kv = tokens[i + 1]
                    m = re.match(r"^alias\.[^=]+=(.+)$", kv, re.I)
                    if m:
                        rhs = m.group(1).strip()
                        if rhs.startswith("!"):
                            result.extend(expand_all_commands(rhs[1:], depth + 1))
                        else:
                            result.extend(expand_all_commands("git " + rhs, depth + 1))
                    i += 2
                    continue
                if tok.startswith("-"):
                    i += 2 if tok in GIT_GLOBAL_VALUE_OPTS else 1
                    continue
                break
        # Expand find -exec / -execdir embedded commands so git/rm checks inspect them too.
        if base in ("find", "find.exe"):
            search_paths, exec_cmds, _ = parse_find(tokens[1:])
            for emb in exec_cmds:
                expanded_emb = []
                for etok in emb:
                    if etok == "{}":
                        expanded_emb.extend(search_paths)
                    else:
                        expanded_emb.append(etok)
                u_toks, u_xargs = unwrap_wrappers(expanded_emb)
                if u_toks:
                    result.append((u_toks, u_xargs))
    return result

def parse_find(rest):
    search_paths = []
    i = 0
    while i < len(rest):
        tok = rest[i]
        if tok == "-f" and i + 1 < len(rest):
            search_paths.append(rest[i + 1])
            i += 2
            continue
        if tok in ("-H", "-L", "-P", "-E", "-X", "-d", "-s", "-x"):
            i += 1
            continue
        if tok.startswith("-") or tok in ("!", "(", ")", ","):
            break
        search_paths.append(tok)
        i += 1
    if not search_paths:
        search_paths = ["."]
    has_delete = False
    exec_cmds = []
    while i < len(rest):
        tok = rest[i]
        if tok == "-delete":
            has_delete = True
            i += 1
            continue
        if tok in ("-exec", "-execdir", "-ok", "-okdir"):
            i += 1
            emb = []
            while i < len(rest) and rest[i] not in (";", "+"):
                emb.append(rest[i])
                i += 1
            if emb:
                exec_cmds.append(emb)
            i += 1
            continue
        i += 1
    return search_paths, exec_cmds, has_delete

GIT_GLOBAL_VALUE_OPTS = {
    "-C", "-c", "--git-dir", "--work-tree", "--namespace",
    "--super-prefix", "--config-env", "--exec-path",
}

def git_subcommand(tokens):
    if not tokens:
        return None, [], None
    cmd_base = os.path.basename(tokens[0].replace("\\", "/")).lower()
    if cmd_base not in ("git", "git.exe"):
        return None, [], None
    git_cwd = None
    i = 1
    while i < len(tokens):
        tok = tokens[i]
        if tok == "--":
            i += 1
            break
        if tok in GIT_GLOBAL_VALUE_OPTS:
            if tok == "-C" and i + 1 < len(tokens):
                git_cwd = tokens[i + 1]
            i += 2
            continue
        if tok.startswith("-"):
            i += 1
            continue
        return tok, tokens[i + 1:], git_cwd
    return None, [], git_cwd

ALL_COMMANDS = expand_all_commands(command)

PUSH_VALUE_OPTS = {"-o", "--push-option", "--repo", "--receive-pack", "--exec"}
PUSH_FORCE_LONG_RE = re.compile(r"^--fo(?:r(?:c(?:e(?:-w[a-z-]*(?:=.*)?)?)?)?)?$")
PUSH_MIRROR_LONG_RE = re.compile(r"^--mi(?:r(?:r(?:o(?:r)?)?)?)?$")
PUSH_DELETE_LONG_RE = re.compile(r"^--de(?:l(?:e(?:t(?:e)?)?)?)?$")
PROTECTED_REFS = {"main", "master", "refs/heads/main", "refs/heads/master"}

def deny_force_push():
    for tokens, _ in ALL_COMMANDS:
        sub, rest, _ = git_subcommand(tokens)
        if sub != "push":
            continue
        after_dd = False
        is_delete = False
        positionals = []
        i = 0
        while i < len(rest):
            tok = rest[i]
            if not after_dd:
                if tok == "--":
                    after_dd = True
                    i += 1
                    continue
                if PUSH_FORCE_LONG_RE.match(tok) or PUSH_MIRROR_LONG_RE.match(tok):
                    return True
                if re.match(r"^-[A-Za-z]*f[A-Za-z]*$", tok):
                    return True
                if PUSH_DELETE_LONG_RE.match(tok) or re.match(r"^-[A-Za-z]*d[A-Za-z]*$", tok):
                    is_delete = True
                    i += 1
                    continue
                if tok in PUSH_VALUE_OPTS:
                    i += 2
                    continue
                if tok.startswith("-"):
                    i += 1
                    continue
            if tok.startswith("+") and len(tok) > 1:
                return True
            if tok.startswith(":") and tok[1:] in PROTECTED_REFS:
                return True
            positionals.append(tok)
            i += 1
        if is_delete and any(p in PROTECTED_REFS for p in positionals):
            return True
    return False

RESET_HARD_LONG_RE = re.compile(r"^--ha(?:r(?:d)?)?$")

def deny_reset_hard():
    for tokens, _ in ALL_COMMANDS:
        sub, rest, _ = git_subcommand(tokens)
        if sub != "reset":
            continue
        for tok in rest:
            if tok == "--":
                break
            if RESET_HARD_LONG_RE.match(tok):
                return True
    return False

def current_branch(target_cwd):
    try:
        out = subprocess.check_output(
            ["git", "-C", target_cwd, "rev-parse", "--abbrev-ref", "HEAD"],
            stderr=subprocess.DEVNULL, text=True,
        )
        return out.strip()
    except Exception:
        return ""

CHECKOUT_BRANCH_OPTS = {"-b", "-B", "-c", "-C", "--orphan"}
CHECKOUT_SKIP_VALUE_OPTS = {"--conflict", "--pathspec-from-file"}

def is_safe_pull(rest):
    for tok in rest:
        if tok == "--":
            break
        if tok in ("-r", "--rebase", "--ff-only") or (tok.startswith("--rebase=") and tok != "--rebase=false"):
            return True
    return False

def deny_merge_to_protected():
    effective_cwd = os.path.realpath(cwd)
    simulated_branch = None
    for tokens, _ in ALL_COMMANDS:
        if not tokens:
            continue
        cmd_base = os.path.basename(tokens[0].replace("\\", "/")).lower()
        if cmd_base in CD_CMDS:
            effective_cwd = resolve_cd_target(tokens, effective_cwd)
            simulated_branch = None
            continue
        sub, rest, git_cwd = git_subcommand(tokens)
        base_cwd = effective_cwd if effective_cwd is not None else cwd
        cmd_cwd = base_cwd
        if git_cwd:
            cmd_cwd = git_cwd if os.path.isabs(git_cwd) else os.path.join(base_cwd, git_cwd)
        if sub in ("checkout", "switch"):
            has_dd = "--" in rest
            scan = rest[:rest.index("--")] if has_dd else rest
            target = None
            i = 0
            while i < len(scan):
                tok = scan[i]
                if tok in CHECKOUT_BRANCH_OPTS and i + 1 < len(scan):
                    target = scan[i + 1]
                    break
                if tok in CHECKOUT_SKIP_VALUE_OPTS and i + 1 < len(scan):
                    i += 2
                    continue
                if tok.startswith("-"):
                    i += 1
                    continue
                target = tok
                break
            if target is not None and not has_dd:
                simulated_branch = target
        elif sub == "merge" or (sub == "pull" and not is_safe_pull(rest)):
            branch = simulated_branch if (simulated_branch is not None and not git_cwd) else current_branch(cmd_cwd)
            if branch in ("main", "master"):
                return True
    return False

def is_dotenv_token(raw_tok):
    token = raw_tok.strip().rstrip("\\")
    if not token:
        return False
    base = token.replace("\\", "/").split("/")[-1]
    if base == ".env.example":
        return False
    if base == ".env" or base.startswith(".env."):
        return True
    if any(c in base for c in ("*", "?", "[")):
        matches_env = fnmatch.fnmatchcase(".env", base) or fnmatch.fnmatchcase(".env.local", base)
        matches_unrelated = fnmatch.fnmatchcase(".gitignore", base) or fnmatch.fnmatchcase("README.md", base)
        if matches_env and not matches_unrelated:
            return True
    return False

REDIR_OP_RE = re.compile(r"^(?:\d*&?>>?|\d*<)$")
REDIR_ATTACHED_RE = re.compile(r"^(?:\d*&?>>?|\d*<)(.+)$")
ECHO_CMDS = {"echo", "printf", "write-output"}

def deny_dotenv():
    for tokens, _ in ALL_COMMANDS:
        if not tokens:
            continue
        cmd_base = os.path.basename(tokens[0].replace("\\", "/")).lower()
        # Safe git remediation commands (unstaging / ignore check / commit message text)
        sub, rest, _ = git_subcommand(tokens)
        if sub is not None:
            if sub in ("check-ignore", "status", "log"):
                continue
            if sub == "rm" and "--cached" in rest:
                continue
            if sub == "restore" and ("--staged" in rest or "-S" in rest):
                continue
            if sub == "reset":
                continue
            if sub == "commit":
                i = 0
                while i < len(rest):
                    tok = rest[i]
                    if tok in ("-m", "--message", "-F", "--file") and i + 1 < len(rest):
                        if tok in ("-F", "--file") and is_dotenv_token(rest[i + 1]):
                            return True
                        i += 2
                        continue
                    if tok.startswith("--message=") or tok.startswith("-m"):
                        i += 1
                        continue
                    for piece in re.split(r"[=:<>]", tok):
                        if is_dotenv_token(piece):
                            return True
                    i += 1
                continue
        # For echo/printf, only inspect redirection targets (e.g. `> .env`), allowing `echo .env >> .gitignore`.
        if cmd_base in ECHO_CMDS:
            i = 1
            while i < len(tokens):
                tok = tokens[i]
                if REDIR_OP_RE.match(tok) and i + 1 < len(tokens):
                    if is_dotenv_token(tokens[i + 1]):
                        return True
                    i += 2
                    continue
                m = REDIR_ATTACHED_RE.match(tok)
                if m and is_dotenv_token(m.group(1)):
                    return True
                i += 1
            continue
        for tok in tokens[1:]:
            for piece in re.split(r"[=:<>]", tok):
                if is_dotenv_token(piece):
                    return True
    return False

def repo_root():
    try:
        out = subprocess.check_output(
            ["git", "-C", cwd, "rev-parse", "--show-toplevel"],
            stderr=subprocess.DEVNULL, text=True,
        )
        return os.path.realpath(out.strip())
    except Exception:
        return os.path.realpath(cwd)

def outside_root(raw, current_cwd):
    raw = raw.strip().strip(chr(34)).strip(chr(39)).rstrip(chr(92))
    if raw in ("", "--"):
        return False
    home_dir = os.path.expanduser("~")
    cwd_real = os.path.realpath(current_cwd) if current_cwd else None
    expanded = raw
    expanded = expanded.replace("${HOME}", home_dir).replace("$HOME", home_dir)
    if cwd_real is not None:
        expanded = expanded.replace("${PWD}", cwd_real).replace("$PWD", cwd_real)
    expanded = expanded.replace("%USERPROFILE%", home_dir)
    if re.search(r"[\$`]|%[^%]+%", expanded):
        return True
    if expanded in ("/", "/*", "~", "~/", "~/*") or expanded.startswith("~/"):
        return True
    if re.match(r"^[A-Za-z]:[\\/]?$", expanded) or re.match(r"^[A-Za-z]:[\\/]\*$", expanded):
        return True
    if os.sep == "/" and re.match(r"^[A-Za-z]:", expanded):
        return True
    expanded = os.path.expanduser(expanded)
    if not os.path.isabs(expanded):
        if cwd_real is None:
            return True
        expanded = os.path.join(cwd_real, expanded)
    resolved = os.path.realpath(expanded)
    root = repo_root()
    if resolved == root or resolved.startswith(root + os.sep):
        return False
    return True

def resolve_cd_target(tokens, current_cwd):
    rest = tokens[1:]
    dest = None
    i = 0
    while i < len(rest):
        tok = rest[i]
        low = tok.lower()
        if low in ("-path", "-literalpath") and i + 1 < len(rest):
            dest = rest[i + 1]
            break
        if tok == "--" and i + 1 < len(rest):
            dest = rest[i + 1]
            break
        if tok in ("-L", "-P", "-e", "-@"):
            i += 1
            continue
        dest = tok
        break
    home_dir = os.path.realpath(os.path.expanduser("~"))
    if dest is None or dest == "":
        return home_dir
    if dest == "-":
        return None
    expanded = dest.replace("${HOME}", home_dir).replace("$HOME", home_dir).replace("%USERPROFILE%", home_dir)
    if current_cwd is not None:
        expanded = expanded.replace("${PWD}", current_cwd).replace("$PWD", current_cwd)
    if re.search(r"[\$`]|%[^%]+%", expanded):
        return None
    expanded = os.path.expanduser(expanded)
    if not os.path.isabs(expanded):
        if current_cwd is None:
            return None
        expanded = os.path.join(current_cwd, expanded)
    return os.path.realpath(expanded)

PS_RECURSE_RE = re.compile(r"^-r(?:e(?:c(?:u(?:r(?:s(?:e)?)?)?)?)?)?(?::(?:\$?true|1))?$", re.I)
PS_FORCE_RE = re.compile(r"^-f(?:o(?:r(?:c(?:e)?)?)?)?(?::(?:\$?true|1))?$", re.I)
PS_PATH_RE = re.compile(r"^-(?:p(?:a(?:t(?:h)?)?)?|l(?:p|i(?:t(?:e(?:r(?:a(?:l(?:p(?:a(?:t(?:h)?)?)?)?)?)?)?)?)?)?)$", re.I)
PS_SKIP_VALUE_OPTS = {
    "-filter", "-include", "-exclude", "-credential", "-stream",
    "-erroraction", "-warningaction", "-informationaction",
    "-outvariable", "-errorvariable", "-ea", "-wa",
}
POSIX_RM_SHORT_RE = re.compile(r"^-[rRfivdIPWx]+$")
RM_CMDS = {"rm", "rm.exe", "remove-item", "ri", "del", "erase", "rd", "rmdir"}
CD_CMDS = {"cd", "pushd", "set-location", "sl"}

def deny_rm():
    effective_cwd = os.path.realpath(cwd)
    for tokens, from_xargs in ALL_COMMANDS:
        if not tokens:
            continue
        cmd_base = os.path.basename(tokens[0].replace("\\", "/")).lower()
        if cmd_base in CD_CMDS:
            effective_cwd = resolve_cd_target(tokens, effective_cwd)
            continue
        if cmd_base in ("find", "find.exe"):
            search_paths, _, has_delete = parse_find(tokens[1:])
            if has_delete and any(outside_root(p, effective_cwd) for p in search_paths):
                return True
            continue
        if cmd_base not in RM_CMDS:
            continue
        is_posix_rm = cmd_base in ("rm", "rm.exe")
        rest = tokens[1:]
        has_r = False
        has_f = False
        targets = []
        after_dd = False
        i = 0
        while i < len(rest):
            tok = rest[i]
            low = tok.lower()
            if not after_dd:
                if tok == "--":
                    after_dd = True
                    i += 1
                    continue
                if PS_PATH_RE.match(tok) and i + 1 < len(rest):
                    targets.append(rest[i + 1])
                    i += 2
                    continue
                if low in PS_SKIP_VALUE_OPTS and i + 1 < len(rest):
                    i += 2
                    continue
                if is_posix_rm and POSIX_RM_SHORT_RE.match(tok):
                    if "r" in tok or "R" in tok:
                        has_r = True
                    if "f" in tok:
                        has_f = True
                    i += 1
                    continue
                if tok == "--recursive" or PS_RECURSE_RE.match(tok) or low == "/s":
                    has_r = True
                    i += 1
                    continue
                if tok == "--force" or PS_FORCE_RE.match(tok) or low == "/q":
                    has_f = True
                    i += 1
                    continue
                if tok.startswith("-") or (cmd_base in ("rd", "rmdir", "del", "erase") and re.match(r"^/[a-z]$", low)):
                    i += 1
                    continue
            targets.append(tok)
            i += 1
        if has_r and has_f:
            if from_xargs and not targets:
                return True
            if any(outside_root(t, effective_cwd) for t in targets):
                return True
    return False

if deny_force_push():
    emit("deny", "git push --force は遮断しました。通常の git push を使い、履歴の書き換えは人間が行ってください。")
elif deny_reset_hard():
    emit("deny", "git reset --hard は遮断しました。git restore または git stash を使用してください。")
elif deny_merge_to_protected():
    emit("deny", "main/master への直接マージは遮断しました。作業ブランチで変更し、プルリクエストでマージしてください。")
elif deny_dotenv():
    emit("deny", "平文の .env の読み書きは遮断しました。.env.example のみ参照し、秘密値は環境変数から注入してください。")
elif deny_rm():
    emit("deny", "リポジトリ外への破壊的削除（rm -rf / Remove-Item -Recurse -Force 等）は遮断しました。リポジトリ内の相対パスのみ指定してください。")
else:
    emit("ask")
' "$protocol"
