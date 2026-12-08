#!/usr/bin/env bash
# Single-entry PR drift sensor for agent-trunk (Gardener Model Layer 1).
# Enforces structural, neutrality, release-SSOT, PowerShell 7, preset/skill,
# docs inventory, tasks.schema.json, BATS suites, and Pester suites in one fast pass.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

if ! command -v python3 >/dev/null 2>&1; then
  echo "[FAIL] scripts/check-drift.sh requires python3" >&2
  exit 1
fi

python3 - "$REPO_ROOT" <<'PY'
import glob
import json
import os
import re
import struct
import subprocess
import sys
import tempfile
import urllib.parse
import xml.etree.ElementTree as ET

repo_root = sys.argv[1]
failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)


def rel(path):
    return os.path.relpath(path, repo_root).replace("\\", "/")


def read_bytes(path):
    with open(path, "rb") as f:
        return f.read()


def read_text(path):
    return read_bytes(path).decode("utf-8")


def has_depth1_int_schema_version_one(raw_text):
    sv_ok = False
    n = len(raw_text)
    i = 0
    d = 0
    while i < n:
        c = raw_text[i]
        if c == '"':
            s = i
            i += 1
            while i < n:
                if raw_text[i] == "\\":
                    i += 2
                elif raw_text[i] == '"':
                    i += 1
                    break
                else:
                    i += 1
            if d == 1 and raw_text[s:i] == '"schemaVersion"':
                j = i
                while j < n and raw_text[j].isspace():
                    j += 1
                if j < n and raw_text[j] == ":":
                    j += 1
                    while j < n and raw_text[j].isspace():
                        j += 1
                    m = re.match(r"[^\s,}\]]+", raw_text[j:])
                    if not m or m.group(0) != "1":
                        return False
                    sv_ok = True
            continue
        if c in "{[":
            d += 1
        elif c in "}]":
            d -= 1
        i += 1
    return sv_ok


def run_section(title, fn):
    before = len(failures)
    fn()
    if len(failures) == before:
        print(f"[PASS] {title}")
    else:
        print(f"[FAIL] {title} ({len(failures) - before} issue(s))", file=sys.stderr)


# ------------------------------------------------------------------------------
# 1. AGENTS.md <= 40 lines & Public Maps/Rules English SSOT
# ------------------------------------------------------------------------------
CJK_RE = re.compile(r"[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]")


def check_agents_md():
    for rel_path in ("AGENTS.md", "templates/generic/AGENTS.md"):
        full = os.path.join(repo_root, rel_path)
        check(os.path.isfile(full), f"missing {rel_path}")
        if os.path.isfile(full):
            lines = read_text(full).splitlines()
            check(len(lines) <= 40, f"{rel_path} exceeds 40 lines ({len(lines)} lines)")
            text = "\n".join(lines)
            check(
                bool(re.search(r"^## Audit Scope\n- Audit-Exempt Paths: ", text, re.MULTILINE)),
                f"{rel_path} missing '## Audit Scope' section with an 'Audit-Exempt Paths:' line",
            )
            check(
                bool(re.search(r"^- Fast Path \(", text, re.MULTILINE)),
                f"{rel_path} missing '- Fast Path (' line under Verification Commands",
            )

    # Root Fast Path, Prompt/Drift Fast Path, and Audit-Exempt Paths must mirror ci.yml test scopes.
    ci_path = os.path.join(repo_root, ".github/workflows/ci.yml")
    root_agents = os.path.join(repo_root, "AGENTS.md")
    check(os.path.isfile(ci_path), "missing .github/workflows/ci.yml")
    if os.path.isfile(ci_path) and os.path.isfile(root_agents):
        ci_txt = read_text(ci_path)
        m_doc_case = re.search(
            r"^\s*#\s*doc-only test-scope skip\n\s*((?:[\w./*-]+\|)*[\w./*-]+)\)\s*;;\s*$",
            ci_txt,
            re.MULTILINE,
        )
        check(bool(m_doc_case), "ci.yml doc-only test-scope case pattern not found")
        ci_docs = (
            {p[:-1] + "**" if p.endswith("/*") else p for p in m_doc_case.group(1).split("|")}
            if m_doc_case
            else set()
        )
        m_drift_case = re.search(
            r"^\s*#\s*prompt/drift test-scope[^\n]*\n\s*((?:[\w./*-]+\|)*[\w./*-]+)\)\s*$",
            ci_txt,
            re.MULTILINE,
        )
        check(bool(m_drift_case), "ci.yml prompt/drift test-scope case pattern not found")
        ci_drift = (
            {p[:-1] + "**" if p.endswith("/*") else p for p in m_drift_case.group(1).split("|")}
            if m_drift_case
            else set()
        )
        check(
            "bash tests/run_bash.sh --filter '^C-05:' tests/core.bats" in ci_txt,
            "ci.yml prompt/drift scope must run targeted C-05 drift-sensor test",
        )
        check(
            ci_drift.isdisjoint(ci_docs),
            f"ci.yml prompt/drift scope {sorted(ci_drift & ci_docs)} must not duplicate doc-only paths",
        )
        unsafe_drift = sorted(
            p
            for p in ci_drift
            if p.startswith(
                (
                    "install.",
                    "setup.",
                    "templates/generic/hooks",
                    "templates/generic/presets",
                    "tests/",
                    ".github/",
                )
            )
            or (p.startswith("scripts/") and p != "scripts/check-drift.sh")
            or (p.startswith(".agents/") and not p.startswith(".agents/rules/"))
            or (p.startswith("templates/") and not p.startswith("templates/generic/"))
            or p in ("templates/generic/**", "templates/generic/*", "*", "**")
        )
        check(
            not unsafe_drift,
            f"ci.yml prompt/drift scope must not include installer/hook/preset/test/CI paths: {unsafe_drift}",
        )
        agents_txt = read_text(root_agents)
        m_fast = re.search(r"^- Fast Path \(([^)]*)\)", agents_txt, re.MULTILINE)
        fast_paths = set(re.findall(r"`([^`]+)`", m_fast.group(1).split(";")[0])) if m_fast else set()
        check(
            fast_paths == ci_docs,
            f"root AGENTS.md Fast Path paths {sorted(fast_paths)} must mirror ci.yml doc-only skip {sorted(ci_docs)}",
        )
        m_prompt_fast = re.search(r"^- Prompt/Drift Fast Path \(([^)]*)\)", agents_txt, re.MULTILINE)
        prompt_fast_paths = (
            set(re.findall(r"`([^`]+)`", m_prompt_fast.group(1).split(";")[0]))
            if m_prompt_fast
            else set()
        )
        check(
            prompt_fast_paths == ci_drift,
            f"root AGENTS.md Prompt/Drift Fast Path paths {sorted(prompt_fast_paths)} must mirror ci.yml prompt/drift scope {sorted(ci_drift)}",
        )
        m_exempt = re.search(r"^- Audit-Exempt Paths: ([^(\n]*)", agents_txt, re.MULTILINE)
        exempt_paths = set(re.findall(r"`([^`]+)`", m_exempt.group(1))) if m_exempt else set()
        check(
            bool(exempt_paths) and exempt_paths <= ci_docs,
            f"root AGENTS.md Audit-Exempt Paths {sorted(exempt_paths)} must be a non-empty subset of ci.yml doc-only skip {sorted(ci_docs)}",
        )

    english_ssot_files = [
        os.path.join(repo_root, p)
        for p in ("AGENTS.md", "AUDIT.md", "docs/host-interop.md")
    ]
    english_ssot_files.extend(sorted(glob.glob(os.path.join(repo_root, ".agents/rules/*.md"))))
    english_ssot_files.extend(
        sorted(glob.glob(os.path.join(repo_root, "templates/generic/**/*.md"), recursive=True))
    )
    for epath in english_ssot_files:
        if os.path.isfile(epath):
            m_cjk = CJK_RE.search(read_text(epath))
            check(
                not m_cjk,
                f"non-English CJK text ({m_cjk.group(0) if m_cjk else ''}) forbidden in English-SSOT file {rel(epath)}",
            )


# ------------------------------------------------------------------------------
# 2. AUDIT.md byte-identical sync, line budget & protocol
# ------------------------------------------------------------------------------
def check_audit_md():
    root_audit = os.path.join(repo_root, "AUDIT.md")
    tmpl_audit = os.path.join(repo_root, "templates/generic/AUDIT.md")
    check(os.path.isfile(root_audit), "missing root AUDIT.md")
    check(os.path.isfile(tmpl_audit), "missing templates/generic/AUDIT.md")
    if os.path.isfile(root_audit) and os.path.isfile(tmpl_audit):
        root_bytes = read_bytes(root_audit)
        tmpl_bytes = read_bytes(tmpl_audit)
        check(root_bytes == tmpl_bytes, "root AUDIT.md and templates/generic/AUDIT.md are out of sync")
        audit_text = tmpl_bytes.decode("utf-8")
        audit_lines = audit_text.splitlines()
        check(len(audit_lines) <= 90, f"AUDIT.md exceeds 90-line budget ({len(audit_lines)} lines)")
        check(
            "Treat path-conditioned skips declared in `AGENTS.md`" in audit_text,
            "AUDIT.md Criterion 6 must treat AGENTS.md path-conditioned skips as legitimate verification",
        )
        check(
            "Follow `roots.md` Testing Discipline: do not demand redundant tests" in audit_text,
            "AUDIT.md Criterion 6 must enforce roots.md Testing Discipline against redundant tests",
        )
        check("Sealed Independent Audit" in audit_text, "missing 'Sealed Independent Audit' in AUDIT.md")
        m_proto = re.search(
            r"^## Sealed Independent Audit Protocol\n(.*?)(?=^## |\Z)",
            audit_text,
            re.MULTILINE | re.DOTALL,
        )
        check(bool(m_proto), "missing '## Sealed Independent Audit Protocol' section in AUDIT.md")
        if m_proto:
            proto = m_proto.group(1)
            for label, pat in (
                ("mandatory sealed independent verdict", r"mandatory invariant.{0,30}sealed independent verdict"),
                ("zero mid-run human waiting", r"zero mid-run human waiting"),
                ("Cross-Vendor Sealed auto-preferred", r"Cross-Vendor Sealed"),
                ("Same-Vendor Sealed auto-completion fallback", r"Same-Vendor Sealed"),
                ("~/.agent-trunk/state/ read prohibition", r"~/\.agent-trunk/state/"),
                ("R2+ Delta Re-check guidance", r"Delta Re-check"),
                ("R2+ Full Re-audit guidance", r"Full Re-audit"),
            ):
                check(
                    bool(re.search(pat, proto, re.IGNORECASE)),
                    f"missing {label} in AUDIT.md protocol",
                )


# ------------------------------------------------------------------------------
# 3. templates/generic/ neutrality, line budgets, CLI-pipe guard & structure
# ------------------------------------------------------------------------------
EXPECTED_RULES = sorted(["principles.md", "model-routing.md", "roots.md"])
EXPECTED_SKILLS = sorted(
    [
        "auditor",
        "commander",
        "consistency",
        "evolve-trunk",
        "grow-roots",
        "implementer",
        "investigator",
        "lamp",
        "till-repo",
    ]
)
SWARM_ROLES = ("commander", "investigator", "implementer", "auditor", "consistency")
EDITOR_LEAK_RE = re.compile(r"cursor|@codebase-scout|@impl-worker|@verify-loop", re.IGNORECASE)
PERSONAL_LEAK_RE = re.compile(
    r"常に日本語で応答|Always respond in Japanese|Respond in Japanese|uv run|product-gtm|youtube-research",
    re.IGNORECASE,
)
CONCRETE_MODEL_RE = re.compile(
    r"Gemini 4|Claude (?:Opus|Sonnet|Haiku|Fable)|GPT-5|GPT-6|Grok 4|DeepSeek|Kimi|Qwen4|Mistral|Muse (?:Ember|Spark)"
)
CLI_PIPE_RE = re.compile(r"\b(?:claude -p|codex exec|gemini -p)\b")
LEGACY_ROOTS_NAME_RE = re.compile(r"\b(?:clone-taste|sync-taste)\b", re.IGNORECASE)
LEGACY_HARNESS_NAME_RE = re.compile(r"\bbootstrap-harness\b", re.IGNORECASE)
LEGACY_TIER0_AUDITOR_RE = re.compile(
    r"Tier 0 -> internal `auditor` 1 pass|Tier 0 runs internal `auditor` once"
    r"|runs once for Tier 0 and is \*\*omitted\*\*|Tier 0 main gate in economy"
)
TIER_LINE_THRESHOLD_RE = re.compile(
    r"(?:"
    r"(?:<=|>=|>|<|≦|≧|＜|＞)\s*\d+`?\s+changed lines"
    r"|"
    r"(?<![0-9A-Za-z_])`?\d+`?\s+changed lines"
    r"|"
    r"(?:<=|>=|>|≦|≧|＞)\s*\d+`?\s*(?:変更行|行(?:変更|以下|超|以内|未満|以上)?)"
    r"|"
    r"(?:<|＜)\s*\d+`?\s*(?:変更行|行(?:変更|以下|超|以内|未満|以上))"
    r"|"
    r"(?:変更行(?:数)?|差分(?:行数)?)\s*[:：]?\s*`?(?:<=|>=|>|<|≦|≧|＜|＞)?\s*\d+"
    r"|"
    r"(?<![0-9A-Za-z_])`?\d+`?\s*(?:変更行|行変更|行(?:以下|超|未満))"
    r")",
    re.IGNORECASE,
)
RULE_LINE_CAPS = {
    "principles.md": 65,
    "model-routing.md": 65,
    "roots.md": 80,
}
DEFAULT_RULE_LINE_CAP = 120
RULE_CHAR_CAPS = {
    "principles.md": 6500,
    "model-routing.md": 7000,
    "roots.md": 3500,
}
DEFAULT_RULE_CHAR_CAP = 12000
SWARM_ROUTING_LINE_CAP = 130
STAGE1_INTEROP_LINE_CAP = 110
HOST_INTEROP_DOC_LINE_CAP = 160
CONCRETE_HOST_NAME_RE = re.compile(
    r"\b(?:antigravity|cursor|claude|codex|opencode|copilot|gemini|qwen|kimi|kiro)\b",
    re.IGNORECASE,
)
SKILL_LINE_CAPS = {
    "lamp": 170,
    "till-repo": 120,
    "grow-roots": 120,
    "evolve-trunk": 120,
    "commander": 60,
    "investigator": 60,
    "implementer": 60,
    "auditor": 60,
    "consistency": 60,
}
DEFAULT_SKILL_LINE_CAP = 150


def check_generic_templates():
    rules_dir = os.path.join(repo_root, "templates/generic/rules")
    check(os.path.isdir(rules_dir), "missing templates/generic/rules")
    if os.path.isdir(rules_dir):
        actual_rules = sorted(os.listdir(rules_dir))
        check(
            actual_rules == EXPECTED_RULES,
            f"public rules mismatch: actual={actual_rules}, expected={EXPECTED_RULES}",
        )
    for rule in ("principles", "model-routing", "roots"):
        rule_path = os.path.join(rules_dir, f"{rule}.md")
        check(os.path.isfile(rule_path), f"missing rule: {rel(rule_path)}")
        if os.path.isfile(rule_path):
            txt = read_text(rule_path)
            m_fm = re.match(r"\A---\n(.*?)\n---\n", txt, re.DOTALL)
            check(bool(m_fm), f"missing YAML frontmatter in {rel(rule_path)}")
            if m_fm:
                fm = m_fm.group(1)
                check(
                    bool(re.search(r"^trigger: always_on$", fm, re.MULTILINE)),
                    f"missing trigger: always_on in {rel(rule_path)}",
                )
                check(
                    bool(re.search(r"^description:\s*\S", fm, re.MULTILINE)),
                    f"missing description in {rel(rule_path)}",
                )

    if os.path.isdir(rules_dir):
        for fname in sorted(os.listdir(rules_dir)):
            rfull = os.path.join(rules_dir, fname)
            if not fname.endswith(".md") or not os.path.isfile(rfull):
                continue
            rtxt_raw = read_text(rfull)
            line_count = len(rtxt_raw.splitlines())
            char_count = len(rtxt_raw)
            cap = RULE_LINE_CAPS.get(fname, DEFAULT_RULE_LINE_CAP)
            char_cap = RULE_CHAR_CAPS.get(fname, DEFAULT_RULE_CHAR_CAP)
            check(
                line_count <= cap,
                f"{rel(rfull)} exceeds prompt line-count budget ({line_count} > {cap} lines)",
            )
            check(
                char_count <= char_cap,
                f"{rel(rfull)} exceeds always_on character-count budget ({char_count} > {char_cap} chars)",
            )
            check(
                "<!-- BEGIN agent-trunk managed rules -->" not in rtxt_raw
                and "<!-- END agent-trunk managed rules -->" not in rtxt_raw,
                f"{rel(rfull)} must not contain reserved managed rules BEGIN/END markers",
            )
            check(
                "Model Map:" not in rtxt_raw and "Model Preset:" not in rtxt_raw,
                f"{rel(rfull)} must not embed 'Model Map:' or 'Model Preset:' headers in always-on rules",
            )

    principles_path = os.path.join(rules_dir, "principles.md")
    if os.path.isfile(principles_path):
        ptxt = read_text(principles_path)
        for needle in (
            "# agent-trunk Core Principles",
            "End-to-End Output Ownership",
            "Mechanical Resolution",
            "Prompt-to-Sensor Offloading",
            "Same-PR Regression & Sensor Rule",
            "No Mid-Run Human Bottleneck",
            "Progress Heartbeat",
            "Todo (N items)",
            "[Progress k/N]",
            "Sealed Independent Audit",
            "Delta Re-check",
            "2-4x token",
            "evolution/backlog.md",
            "post-process",
            "commander/references/swarm-routing.md",
            "lamp/references/stage1-interop.md",
        ):
            check(needle in ptxt, f"missing {needle!r} in {rel(principles_path)}")
        check(
            "`Single` [default]" not in ptxt,
            f"stale '`Single` [default]' bias must not remain in {rel(principles_path)}",
        )

    roots_path = os.path.join(rules_dir, "roots.md")
    if os.path.isfile(roots_path):
        rootstxt = read_text(roots_path)
        for needle in (
            "# Engineering Roots",
            "## Testing Discipline",
            "external boundary contracts",
            "auth/security boundaries",
            "critical state transitions",
            "Do not write or keep redundant tests",
            "mock-heavy tests",
        ):
            check(needle in rootstxt, f"missing {needle!r} in {rel(roots_path)}")

    routing_path = os.path.join(rules_dir, "model-routing.md")
    if os.path.isfile(routing_path):
        rtxt = read_text(routing_path)
        check(
            "`Single` is the `economy` default" not in rtxt,
            f"stale '`Single` is the `economy` default' bias must not remain in {rel(routing_path)}",
        )
        for needle in (
            "# Model Routing Constitution",
            "## Four Authority Invariants",
            "commander/references/swarm-routing.md",
            "attempts >= 5",
        ):
            check(needle in rtxt, f"missing {needle!r} in {rel(routing_path)}")
        for bloat_hdr in (
            "## Swarm Asymmetric Role Separation",
            "### Model Strength Bands",
            "### Change Scale Defaults",
        ):
            check(
                bloat_hdr not in rtxt,
                f"on-demand Swarm detail {bloat_hdr!r} must not bloat always_on {rel(routing_path)}",
            )

        m_risk = re.search(
            r"^## (?:Budget Profiles & )?External Audit Risk Tiers\b[^\n]*\n(.*?)(?=^## |\Z)",
            rtxt,
            re.MULTILINE | re.DOTALL,
        )
        check(
            bool(m_risk),
            f"missing External Audit Risk Tiers section in {rel(routing_path)}",
        )
        if m_risk:
            risk_sec = m_risk.group(1)
            for label, pat in (
                ("sealed independent verdict", r"sealed independent verdict"),
                ("zero mid-run human waiting", r"zero mid-run human waiting"),
                ("Cross-Vendor Sealed priority", r"Cross-Vendor Sealed"),
                ("Same-Vendor Sealed fallback", r"Same-Vendor Sealed"),
                ("Tier 0 row", r"Tier 0"),
                ("Tier 1 row", r"Tier 1"),
                ("Tier 2 row", r"Tier 2"),
                ("R2+ Delta Re-check policy", r"Delta Re-check"),
                ("R2+ Full Re-audit policy", r"Full Re-audit"),
            ):
                check(
                    bool(re.search(pat, risk_sec, re.IGNORECASE)),
                    f"missing {label} in External Audit Risk Tiers of {rel(routing_path)}",
                )

            m_t0 = re.search(r"^\|\s*\*\*Tier 0[^\n]*$", risk_sec, re.MULTILINE)
            m_t1 = re.search(r"^\|\s*\*\*Tier 1[^\n]*$", risk_sec, re.MULTILINE)
            m_t2 = re.search(r"^\|\s*\*\*Tier 2[^\n]*$", risk_sec, re.MULTILINE)
            check(bool(m_t0), f"missing Tier 0 table row in {rel(routing_path)}")
            check(bool(m_t1), f"missing Tier 1 table row in {rel(routing_path)}")
            check(bool(m_t2), f"missing Tier 2 table row in {rel(routing_path)}")
            if m_t0:
                t0_row = m_t0.group(0)
                for label, pat in (
                    ("<= 30 changed lines threshold", r"<= 30`?\s+changed lines"),
                    ("<= 20 files threshold", r"<= 20`?\s+files"),
                    ("0 failures primary check requirement", r"0 failures"),
                    ("pure docs/README/comments/formatting carve-out", r"pure docs/README/comments/formatting only"),
                    ("agent contract prompts exclusion", r"agent contract prompts"),
                ):
                    check(
                        bool(re.search(pat, t0_row, re.IGNORECASE)),
                        f"missing {label} in Tier 0 row of {rel(routing_path)}",
                    )
                for label, pat in (
                    ("0 subagents economy gate", r"\*\*0 subagents\*\*"),
                    ("Audit-Exempt Paths carve-out", r"`Audit-Exempt Paths`"),
                ):
                    check(
                        bool(re.search(pat, t0_row)),
                        f"missing {label} in Tier 0 row of {rel(routing_path)}",
                    )
                check(
                    "Internal `auditor` 1 pass" not in t0_row,
                    f"legacy economy 'Internal `auditor` 1 pass' must not remain in Tier 0 row of {rel(routing_path)}",
                )
                check(
                    not re.search(r"<= 10`?\s+changed lines", t0_row, re.IGNORECASE),
                    f"legacy '<= 10 changed lines' threshold must not remain in Tier 0 row of {rel(routing_path)}",
                )
            if m_t1:
                t1_row = m_t1.group(0)
                for label, pat in (
                    ("<= 300 changed lines threshold", r"<= 300`?\s+changed lines"),
                    ("<= 50 files threshold", r"<= 50`?\s+files"),
                    ("machine-verified low-risk sync carve-out", r"machine-verified \(0 failures\) low-risk sync only"),
                    ("zero runtime/contract/high-risk guard", r"zero runtime logic, contract, or high-risk surface changes"),
                ):
                    check(
                        bool(re.search(pat, t1_row, re.IGNORECASE)),
                        f"missing {label} in Tier 1 row of {rel(routing_path)}",
                    )
                check(
                    not re.search(r"<= 100`?\s+changed lines", t1_row, re.IGNORECASE),
                    f"legacy '<= 100 changed lines' threshold must not remain in Tier 1 row of {rel(routing_path)}",
                )
            if m_t2:
                t2_row = m_t2.group(0)
                for label, pat in (
                    ("1+ line high-risk surface floor", r"1\+`?\s+line on a high-risk surface"),
                    ("security/auth/secrets surface", r"security/auth/secrets"),
                    ("billing surface", r"\bbilling\b"),
                    ("destructive/irreversible ops surface", r"destructive/irreversible"),
                    ("permission/hook/guard/trust-boundary surface", r"permission/hook/guard/trust-boundary"),
                    ("breaking contract/schema/public-API/state-transition trigger", r"breaking contract/schema/public-API/complex state-transition"),
                    ("contested design trigger", r"contested design"),
                    ("> 300 changed lines threshold", r"> 300`?\s+changed lines"),
                    ("> 50 files threshold", r"> 50`?\s+files"),
                    (">= 2 stuck internal failures trigger", r">= 2`?\s+same-cause or cumulative stuck internal failures"),
                ):
                    check(
                        bool(re.search(pat, t2_row, re.IGNORECASE)),
                        f"missing {label} in Tier 2 row of {rel(routing_path)}",
                    )
                check(
                    not re.search(r"> 100`?\s+changed lines", t2_row, re.IGNORECASE),
                    f"legacy '> 100 changed lines' threshold must not remain in Tier 2 row of {rel(routing_path)}",
                )

        for econ_file in (
            "templates/generic/rules/model-routing.md",
            "templates/generic/skills/lamp/SKILL.md",
            "templates/generic/skills/consistency/SKILL.md",
            "templates/generic/skills/commander/SKILL.md",
            "templates/generic/skills/commander/references/swarm-routing.md",
        ):
            efull = os.path.join(repo_root, econ_file)
            if os.path.isfile(efull):
                etxt = read_text(efull)
                check(
                    not re.search(
                        r"optional\s+(?:conditional\s+)?`?consistency`?|pair conditional\s+`?consistency`?|optional in\s+`?economy`?|`?full`?\s*/\s*(?:cross-cutting\s+)?`?Swarm`?|Omitted in\s+`?economy`?\s*\(`?Single`?\)",
                        etxt,
                        re.IGNORECASE,
                    ),
                    f"economy separate consistency trigger or economy x Swarm contradiction must not remain in {econ_file} (AUDIT.md Criterion 5 covers 1-pass economy audit; separate consistency is full-only)",
                )

    swarm_routing_path = os.path.join(
        repo_root, "templates/generic/skills/commander/references/swarm-routing.md"
    )
    check(os.path.isfile(swarm_routing_path), f"missing {rel(swarm_routing_path)}")
    if os.path.isfile(swarm_routing_path):
        srtxt = read_text(swarm_routing_path)
        sr_lines = len(srtxt.splitlines())
        check(
            sr_lines <= SWARM_ROUTING_LINE_CAP,
            f"{rel(swarm_routing_path)} exceeds line-count budget ({sr_lines} > {SWARM_ROUTING_LINE_CAP} lines)",
        )
        check(
            "## Swarm Asymmetric Role Separation" in srtxt,
            f"missing '## Swarm Asymmetric Role Separation' in {rel(swarm_routing_path)}",
        )
        m_scale = re.search(
            r"^## Budget Profiles, Scale-Threshold Defaults & Vertical-Slice Lane Principle\b[^\n]*\n(.*?)(?=^## |\Z)",
            srtxt,
            re.MULTILINE | re.DOTALL,
        )
        check(
            bool(m_scale),
            f"missing '## Budget Profiles, Scale-Threshold Defaults & Vertical-Slice Lane Principle' section in {rel(swarm_routing_path)}",
        )
        if m_scale:
            scale_sec = m_scale.group(1)
            m_bands = re.search(
                r"^### Model Strength Bands\b[^\n]*\n(.*?)(?=^### |\Z)",
                scale_sec,
                re.MULTILINE | re.DOTALL,
            )
            m_change = re.search(
                r"^### Change Scale Defaults\b[^\n]*\n(.*?)(?=^### |\Z)",
                scale_sec,
                re.MULTILINE | re.DOTALL,
            )
            check(
                bool(m_bands),
                f"missing '### Model Strength Bands' subsection inside Scale-Threshold section of {rel(swarm_routing_path)}",
            )
            check(
                bool(m_change),
                f"missing '### Change Scale Defaults' subsection inside Scale-Threshold section of {rel(swarm_routing_path)}",
            )
            if m_bands and m_change:
                check(
                    m_bands.start() < m_change.start(),
                    f"'### Model Strength Bands' must appear before '### Change Scale Defaults' in {rel(swarm_routing_path)}",
                )
            if m_bands:
                bands_sec = m_bands.group(1)
                for label, pat in (
                    ("light band definition", r"\*\*`light`\*\*"),
                    ("medium band definition", r"\*\*`medium`\*\*"),
                    ("heavy band definition", r"\*\*`heavy`\*\*"),
                    ("modelBand persistence", r"`modelBand`"),
                    ("*-F preset tier rule", r"\*-F"),
                    ("*-M preset tier rule", r"\*-M"),
                    ("*-S preset tier rule", r"\*-S"),
                    ("total deterministic first-match-wins rule", r"first match wins"),
                    ("0 upgrade hops -> heavy rule", r"`?0`?\s+upgrade hops[^\n]*->[^\n]*`?heavy`?"),
                    ("1 upgrade hop -> medium rule", r"`?1`?\s+upgrade hop[^\n]*->[^\n]*`?medium`?"),
                    (">= 2 upgrade hops -> light rule", r"`?>=\s*2`?\s+upgrade hops[^\n]*->[^\n]*`?light`?"),
                    (
                        "cycle/alternate ceiling guard",
                        r"alternate top-tier quota[^\n]*cycle terminal|cycle terminal[^\n]*alternate top-tier quota",
                    ),
                    (
                        "Step 2 inherit Commander explicit single Band fallback",
                        r"`?inherit`?[^\n]*`?Commander`?[^\n]*explicit\s+single\s+`?Band`?[^\n]*absent[/ ]+(?:or\s+)?multi-band[^\n]*`?medium`?",
                    ),
                    (
                        "Step 3 unmapped-model Commander explicit single Band fallback",
                        r"absent from the escalation mapping[^\n]*`?Commander`?[^\n]*explicit\s+single\s+`?Band`?[^\n]*absent[/ ]+(?:or\s+)?multi-band[^\n]*`?medium`?",
                    ),
                ):
                    check(
                        bool(re.search(pat, bands_sec)),
                        f"missing {label} inside Model Strength Bands subsection of {rel(swarm_routing_path)}",
                    )
            if m_change:
                change_sec = m_change.group(1)
                for label, pat in (
                    ("economy subsection", r"^####\s+`?economy`?"),
                    ("full subsection", r"^####\s+`?full`?"),
                    ("economy 1-16 files threshold", r"1-16`?\s+files"),
                    ("economy 17-30 files threshold", r"17-30`?\s+files"),
                    ("modified + planned net-new sizing", r"modified \+ planned net-new"),
                    ("binary light existing-code edits Single gate", r"light existing-code edits only"),
                    ("binary MECE-bounded net-new feature/code Swarm 1-lane gate", r"`1-16` files \(`1-3` domains\) with \*\*any net-new feature / new implementation code\*\*[^\n]*OR `17-30` files \(`1-3` domains\)"),
                    ("1-lane sequential isolationMode: single path", r"1-lane`?\s+sequential[^\n]*isolationMode:\s*single"),
                    ("bounded Waves fresh implementer per Wave", r"bounded Waves[^\n]*fresh `implementer` per Wave"),
                    ("economy 2-lane > 16 / 17-30 files floor", r"optional max `?2`? parallel lanes only for `?17-30`? files"),
                    ("full 1-10 files MECE row without ctx-pressure exclusion", r"\|\s*`1-10`\s+files\s+\(`1-3`\s+domains\),\s+OR\s+`11-30`\s+files"),
                    ("full 1-10 files threshold", r"1-10`?\s+files"),
                    ("full 11-20 files threshold", r"11-20`?\s+files"),
                    ("full 21-30 files threshold", r"21-30`?\s+files"),
                    ("full 11-30 files threshold", r"11-30`?\s+files"),
                    ("> 30 files threshold", r">\s*30`?\s+files"),
                    ("30-50 hard split ceiling", r"30-50`?\s+files"),
                    (">= 4 independent domains threshold", r">=\s*4`?\s+independent domains"),
                    ("min(independent domains, 3) lane cap", r"min\(independent domains,\s*3\)"),
                    ("0-hop ceiling model heavy band ref", r"`?0`?-hop ceiling model"),
                ):
                    check(
                        bool(re.search(pat, change_sec, re.IGNORECASE | re.MULTILINE)),
                        f"missing {label} inside Change Scale Defaults subsection of {rel(swarm_routing_path)}",
                    )
            check(
                "broad unverified surfaces" not in srtxt,
                f"stale 'broad unverified surfaces' wording must not remain in {rel(swarm_routing_path)}",
            )
            check(
                "heavy net-new" not in srtxt,
                f"subjective 'heavy net-new' gate must not remain in {rel(swarm_routing_path)}",
            )
            for label, pat in (
                ("2-4x token parallelization tradeoff", r"2-4x token"),
                ("single 1-lane sequential Swarm isolation", r"`single` \(`1-lane` sequential `Swarm`\)"),
                ("git worktree <= 30s isolation threshold", r"git worktree[^\n]*<=\s*30s"),
                ("disjoint_scope > 1 min isolation threshold", r"disjoint_scope[^\n]*>\s*1 min"),
                ("vertical-slice lane principle", r"vertical[- ]slices?"),
                ("1 lane = 1 feature principle", r"1 lane = 1 feature"),
                ("Wave 0 SSOT lock", r"\bWave 0\b"),
            ):
                check(
                    bool(re.search(pat, scale_sec, re.IGNORECASE)),
                    f"missing {label} inside Scale-Threshold section of {rel(swarm_routing_path)}",
                )

        m_esc_row = re.search(r"^\|[^\n]*0 -> 1[^\n]*$", srtxt, re.MULTILINE)
        check(bool(m_esc_row), f"missing '0 -> 1' escalation table row in {rel(swarm_routing_path)}")
        if m_esc_row:
            esc_row = m_esc_row.group(0)
            check(
                "`modelBand`" in esc_row and "### Model Strength Bands" in esc_row,
                f"0 -> 1 row of {rel(swarm_routing_path)} must reference `modelBand` and `### Model Strength Bands`",
            )
            check(
                bool(
                    re.search(
                        r"light`?\s*/\s*`?medium`?\s+bands[^.;]{0,60}prioritize[^.;]{0,20}model_tier[^.;]{0,20}first",
                        esc_row,
                        re.IGNORECASE,
                    )
                ),
                f"missing light/medium -> model_tier first priority in 0 -> 1 row of {rel(swarm_routing_path)}",
            )
            check(
                bool(
                    re.search(
                        r"heavy`?\s+band[^.;]{0,160}prioritize[^.;]{0,20}reasoning_effort[^.;]{0,20}first",
                        esc_row,
                        re.IGNORECASE,
                    )
                ),
                f"missing heavy -> reasoning_effort first priority in 0 -> 1 row of {rel(swarm_routing_path)}",
            )

    skills_dir = os.path.join(repo_root, "templates/generic/skills")
    check(os.path.isdir(skills_dir), "missing templates/generic/skills")
    if os.path.isdir(skills_dir):
        actual_skills = sorted(
            entry
            for entry in os.listdir(skills_dir)
            if os.path.isdir(os.path.join(skills_dir, entry))
        )
        check(
            actual_skills == EXPECTED_SKILLS,
            f"public skills mismatch: actual={actual_skills}, expected={EXPECTED_SKILLS}",
        )
        for priv in ("product-gtm", "youtube-research"):
            check(
                not os.path.exists(os.path.join(skills_dir, priv)),
                f"private skill must not exist in OSS templates/generic/skills: {priv}",
            )

        for skill in EXPECTED_SKILLS:
            skill_md = os.path.join(skills_dir, skill, "SKILL.md")
            check(os.path.isfile(skill_md), f"missing skill: {rel(skill_md)}")
            if os.path.isfile(skill_md):
                txt = read_text(skill_md)
                check(
                    bool(re.search(rf"^name: {re.escape(skill)}$", txt, re.MULTILINE)),
                    f"missing name: {skill} frontmatter in {rel(skill_md)}",
                )
                check(
                    bool(re.search(r"^description:\s*\S", txt, re.MULTILINE)),
                    f"missing description frontmatter in {rel(skill_md)}",
                )
                line_count = len(txt.splitlines())
                cap = SKILL_LINE_CAPS.get(skill, DEFAULT_SKILL_LINE_CAP)
                check(
                    line_count <= cap,
                    f"{rel(skill_md)} exceeds prompt line-count budget ({line_count} > {cap} lines)",
                )

        for role in SWARM_ROLES:
            role_md = os.path.join(skills_dir, role, "SKILL.md")
            if os.path.isfile(role_md):
                txt = read_text(role_md)
                check(
                    bool(re.search(r"^## LOAD\b", txt, re.MULTILINE)),
                    f"missing ## LOAD section in {rel(role_md)}",
                )
                check(
                    bool(re.search(r"^## MUST NOT LOAD\b", txt, re.MULTILINE)),
                    f"missing ## MUST NOT LOAD section in {rel(role_md)}",
                )

        for rtk_skill in ("implementer", "auditor"):
            rtk_md = os.path.join(skills_dir, rtk_skill, "SKILL.md")
            if os.path.isfile(rtk_md):
                txt = read_text(rtk_md)
                check("RTK" in txt, f"missing RTK guidance in {rel(rtk_md)}")
                check("--tee" in txt, f"missing --tee raw log guidance in {rel(rtk_md)}")

        impl_md = os.path.join(skills_dir, "implementer", "SKILL.md")
        if os.path.isfile(impl_md):
            impl_txt = read_text(impl_md)
            for needle in (
                "End-to-End Output Ownership",
                "Mechanical Resolution",
                "isolationMode: single",
            ):
                check(needle in impl_txt, f"missing {needle!r} in {rel(impl_md)}")

        inv_md = os.path.join(skills_dir, "investigator", "SKILL.md")
        if os.path.isfile(inv_md):
            inv_txt = read_text(inv_md)
            for needle in (
                "modified + planned net-new",
                "raw file bodies",
                "broad or large-file reads",
            ):
                check(needle in inv_txt, f"missing {needle!r} in {rel(inv_md)}")
            check(
                "broad unverified surfaces" not in inv_txt,
                f"stale 'broad unverified surfaces' wording must not remain in {rel(inv_md)}",
            )

        cmd_md = os.path.join(skills_dir, "commander", "SKILL.md")
        if os.path.isfile(cmd_md):
            cmd_txt = read_text(cmd_md)
            for needle in (
                "broad or large-file reads",
                "only when `> 16` files + `>= 2` independent domains",
                "fresh `implementer` per Wave",
            ):
                check(needle in cmd_txt, f"missing {needle!r} in {rel(cmd_md)}")

        auditor_md = os.path.join(skills_dir, "auditor", "SKILL.md")
        if os.path.isfile(auditor_md):
            auditor_txt = read_text(auditor_md)
            for needle in (
                "Sealed Independent Audit",
                "1-line `Proof`",
                "| Proof:",
                "structured verdict-only",
                "Delta Re-check",
                "Full Re-audit",
            ):
                check(needle in auditor_txt, f"missing {needle!r} in {rel(auditor_md)}")

        lamp_md = os.path.join(skills_dir, "lamp", "SKILL.md")
        if os.path.isfile(lamp_md):
            txt = read_text(lamp_md)
            for needle in (
                "Stage 1",
                "Stage 2",
                "Execution Brief",
                "Contract-only",
                "Single",
                "Swarm",
                "PR Split Gate",
                "human gate `decide`",
                "only PR 1's scope",
                "git worktree",
                "1-line `Proof`",
                "structured verdict-only",
                "restate the Goal in your own words",
                "measure the blast radius",
                "modified + planned net-new",
                "light existing-code edits only",
                "isolationMode: single",
                "fresh `implementer` per Wave",
                "grows beyond `Single` bounds mid-run",
                "only for `17-30` files with `2-3` domains",
                "only when `> 16` files + `>= 2` independent domains",
                "- Budget Profile:",
                "- Sealed Backend:",
                "- Scale Defaults Deviation:",
                "Delta Re-check",
                "No Mid-Run Human Bottleneck",
                "Progress Heartbeat",
                "Todo (N items)",
                "[Progress k/N]",
                "evolution/backlog.md",
                "## [YYYY-MM-DD]",
                "stop-backlog.{sh,ps1}",
                "post-process",
                "references/stage1-interop.md",
                "Host-Native Question Protocol",
                "1 question per turn",
                "Bidirectional UI Command Handoff",
                "External Skill Chaining",
                "Testing Discipline",
                "existing suite only",
            ):
                check(needle in txt, f"missing {needle!r} in {rel(lamp_md)}")
            for stale in ("Single (default)", "Single *(default)*", "heavy net-new"):
                check(
                    stale not in txt,
                    f"stale {stale!r} bias must not remain in {rel(lamp_md)}",
                )
            check(
                bool(re.search(r"vertical-slice\*{0,2}\s+lane default", txt)),
                f"missing vertical-slice lane default in {rel(lamp_md)}",
            )
            for label, pat in (
                ("economy 1-16 files threshold", r"1-16`?\s+files"),
                ("economy 17-30 files threshold", r"17-30`?\s+files"),
                ("1-lane sequential isolationMode: single", r"1-lane`?\s+sequential[^\n]*isolationMode:\s*single"),
                ("full 11-20 threshold", r"11-20`?"),
                ("full 21-30 threshold", r"21-30`?"),
                ("min(independent domains, 3) lane cap", r"min\(independent domains,\s*3\)"),
                ("0-hop ceiling model heavy band ref", r"`?0`?-hop ceiling model"),
            ):
                check(
                    bool(re.search(pat, txt)),
                    f"missing {label} in {rel(lamp_md)}",
                )

        grow_roots_md = os.path.join(skills_dir, "grow-roots", "SKILL.md")
        if os.path.isfile(grow_roots_md):
            gr_txt = read_text(grow_roots_md)
            for needle in ("exact 8 sections", "`## Testing Discipline`"):
                check(needle in gr_txt, f"missing {needle!r} in {rel(grow_roots_md)}")

        stage1_interop_path = os.path.join(
            skills_dir, "lamp", "references", "stage1-interop.md"
        )
        check(
            os.path.isfile(stage1_interop_path),
            f"missing {rel(stage1_interop_path)}",
        )
        if os.path.isfile(stage1_interop_path):
            si_txt = read_text(stage1_interop_path)
            si_lines = len(si_txt.splitlines())
            check(
                si_lines <= STAGE1_INTEROP_LINE_CAP,
                f"{rel(stage1_interop_path)} exceeds line-count budget ({si_lines} > {STAGE1_INTEROP_LINE_CAP} lines)",
            )
            for h2 in (
                "## Host-Native Interactive Question Protocol",
                "## Bidirectional UI Command Handoff",
                "## External Skill Chaining Contract",
                "## Trunk vs. Host Responsibility Boundary",
            ):
                check(
                    bool(re.search(rf"^{re.escape(h2)}$", si_txt, re.MULTILINE)),
                    f"missing {h2!r} in {rel(stage1_interop_path)}",
                )
            for needle in (
                "strictly ONE question per turn",
                "recommended option",
                "Never dump a bulk",
                "Trunk Invariants Remain Non-Negotiable",
            ):
                check(
                    needle in si_txt,
                    f"missing {needle!r} in {rel(stage1_interop_path)}",
                )
            m_host = CONCRETE_HOST_NAME_RE.search(si_txt)
            check(
                not m_host,
                f"concrete host/editor name ({m_host.group(0) if m_host else ''}) forbidden in {rel(stage1_interop_path)}",
            )

        commander_md = os.path.join(skills_dir, "commander", "SKILL.md")
        if os.path.isfile(commander_md):
            cmd_txt = read_text(commander_md)
            for needle in (
                "Progress Heartbeat",
                "Todo (N items)",
                "[Progress k/N]",
                "references/swarm-routing.md",
            ):
                check(needle in cmd_txt, f"missing {needle!r} in {rel(commander_md)}")

        for ref_skill in ("lamp", "implementer", "investigator"):
            rs_md = os.path.join(skills_dir, ref_skill, "SKILL.md")
            if os.path.isfile(rs_md):
                check(
                    "commander/references/swarm-routing.md" in read_text(rs_md),
                    f"missing 'commander/references/swarm-routing.md' pointer in {rel(rs_md)}",
                )

        for gen_rel in ("scripts/lib/common.sh", "scripts/lib/common.ps1"):
            gen_path = os.path.join(repo_root, gen_rel)
            if os.path.isfile(gen_path):
                check(
                    "commander/references/swarm-routing.md" in read_text(gen_path),
                    f"missing 'commander/references/swarm-routing.md' pointer in preset generator {gen_rel}",
                )

        evolve_md = os.path.join(skills_dir, "evolve-trunk", "SKILL.md")
        if os.path.isfile(evolve_md):
            evo_txt = read_text(evolve_md)
            for needle in (
                "evolution/backlog.md",
                "## [YYYY-MM-DD]",
                "stop-backlog.{sh,ps1}",
                "Backlog Consumption Rule",
                "post-process",
                "trunk-evolution.proposed.md",
                "Approval-Time Apply Flow",
                "re-verify the Public Bar",
            ):
                check(needle in evo_txt, f"missing {needle!r} in {rel(evolve_md)}")
            for label, pat in (
                (
                    "gravity promotion order (project -> private -> public)",
                    r"project`?\s*->\s*`?private`?\s*(?:[\[(]`?--extra-dir`?[\])]\s*)?->\s*`?public`?",
                ),
                ("public universal skeleton bar", r"universal skeleton"),
                ("public subtraction-only bar", r"subtraction only"),
                (
                    "fixed public skill set guard",
                    r"never expand the fixed `?public`? skill set|never add[^.\n]*new public skills",
                ),
                (
                    "no --extra-dir fallback/spill into public",
                    r"never (?:fall back|spill)[^.\n]*`?public`?",
                ),
                ("approval-time scope overrides guidance", r"scope overrides"),
            ):
                check(
                    bool(re.search(pat, evo_txt, re.IGNORECASE)),
                    f"missing {label} in {rel(evolve_md)}",
                )
            m_g_proj = re.search(r"^\|\s*\*\*1\b[^|\n]*\|\s*`project`\s*\|", evo_txt, re.MULTILINE)
            m_g_priv = re.search(r"^\|\s*\*\*2\b[^|\n]*\|\s*`private`\s*\|", evo_txt, re.MULTILINE)
            m_g_pub = re.search(r"^\|\s*\*\*3\b[^|\n]*\|\s*`public`\s*\|", evo_txt, re.MULTILINE)
            check(bool(m_g_proj), f"missing gravity tier 1 (`project`) row in {rel(evolve_md)}")
            check(bool(m_g_priv), f"missing gravity tier 2 (`private`) row in {rel(evolve_md)}")
            check(bool(m_g_pub), f"missing gravity tier 3 (`public`) row in {rel(evolve_md)}")
            if m_g_proj and m_g_priv and m_g_pub:
                check(
                    m_g_proj.start() < m_g_priv.start() < m_g_pub.start(),
                    f"gravity table rows must be ordered project -> private -> public in {rel(evolve_md)}",
                )
            m_p_proj = re.search(r"^\|\s*\d+\s*\|\s*project\s*\|", evo_txt, re.MULTILINE)
            m_p_priv = re.search(r"^\|\s*\d+\s*\|\s*private\s*\|", evo_txt, re.MULTILINE)
            m_p_pub = re.search(r"^\|\s*\d+\s*\|\s*public\s*\|", evo_txt, re.MULTILINE)
            check(
                bool(m_p_proj and m_p_priv and m_p_pub)
                and m_p_proj.start() < m_p_priv.start() < m_p_pub.start(),
                f"unified numbered proposal table must list project -> private -> public rows in order in {rel(evolve_md)}",
            )
            check(
                not re.search(
                    r"\[public\]\s+templates/generic/rules/roots\.md\s+if\s+no\s+overlay",
                    evo_txt,
                    re.IGNORECASE,
                ),
                f"legacy roots.md public fallback when --extra-dir is absent must not remain in {rel(evolve_md)}",
            )
            check(
                not re.search(r"templates/generic/skills/(?:<skill-name>|xxx)/", evo_txt),
                f"legacy arbitrary public skill promotion target must not remain in {rel(evolve_md)}",
            )
            check(
                not re.search(
                    r"^## Project-Local Proposals \(Do Not Add to Trunk\)",
                    evo_txt,
                    re.MULTILINE,
                ),
                f"legacy unnumbered Project-Local Proposals block must not split project out of the unified approval flow in {rel(evolve_md)}",
            )

    for core_hook in ("stop-backlog.sh", "stop-backlog.ps1"):
        hook_full = os.path.join(repo_root, "templates/generic/hooks", core_hook)
        check(os.path.isfile(hook_full), f"missing shared Stop hook core: templates/generic/hooks/{core_hook}")
        if core_hook.endswith(".sh") and os.path.isfile(hook_full):
            check(os.access(hook_full, os.X_OK), f"templates/generic/hooks/{core_hook} must be executable")

    # Scan ALL text files under templates/generic/ for editor-specific, personal, model, and CLI-pipe leaks
    generic_root = os.path.join(repo_root, "templates/generic")
    for dirpath, _dirnames, filenames in os.walk(generic_root):
        for fname in sorted(filenames):
            fpath = os.path.join(dirpath, fname)
            try:
                txt = read_text(fpath)
            except UnicodeDecodeError:
                continue
            rpath = rel(fpath)
            check(
                not EDITOR_LEAK_RE.search(txt),
                f"editor-specific reference leaked into {rpath}",
            )
            m_pipe = CLI_PIPE_RE.search(txt)
            check(
                not m_pipe,
                f"deprecated cross-vendor CLI pipe command ({m_pipe.group(0) if m_pipe else ''}) forbidden in {rpath}",
            )
            m_t0_legacy = LEGACY_TIER0_AUDITOR_RE.search(txt)
            check(
                not m_t0_legacy,
                f"legacy economy Tier 0 internal auditor pass ({m_t0_legacy.group(0) if m_t0_legacy else ''}) must be 0 subagents in {rpath}",
            )
            if (
                rpath.startswith("templates/generic/rules/")
                or rpath.startswith("templates/generic/skills/")
                or rpath.startswith("templates/generic/presets/")
            ):
                check(
                    not PERSONAL_LEAK_RE.search(txt),
                    f"personal/private setting leaked into {rpath}",
                )
            if rpath != "templates/generic/presets/catalog.tsv":
                m_model = CONCRETE_MODEL_RE.search(txt)
                check(
                    not m_model,
                    f"concrete vendor model name ({m_model.group(0) if m_model else ''}) leaked into {rpath}",
                )
            if rpath != "templates/generic/rules/model-routing.md":
                m_tier_lines = TIER_LINE_THRESHOLD_RE.search(txt)
                check(
                    not m_tier_lines,
                    f"audit-tier line threshold ({m_tier_lines.group(0) if m_tier_lines else ''}) must live solely in templates/generic/rules/model-routing.md (found in {rpath})",
                )
            m_legacy_roots = LEGACY_ROOTS_NAME_RE.search(txt)
            check(
                not m_legacy_roots,
                f"legacy name ({m_legacy_roots.group(0) if m_legacy_roots else ''}) must be migrated to roots.md / grow-roots in {rpath}",
            )
            m_legacy_harness = LEGACY_HARNESS_NAME_RE.search(txt)
            check(
                not m_legacy_harness,
                f"legacy skill name ({m_legacy_harness.group(0) if m_legacy_harness else ''}) must be migrated to till-repo in {rpath}",
            )

    # Check root AUDIT.md and README*.md for model / CLI-pipe / duplicated tier-threshold / legacy-name leaks
    root_audit = os.path.join(repo_root, "AUDIT.md")
    if os.path.isfile(root_audit):
        audit_txt = read_text(root_audit)
        m_model = CONCRETE_MODEL_RE.search(audit_txt)
        check(
            not m_model,
            f"concrete vendor model name ({m_model.group(0) if m_model else ''}) leaked into AUDIT.md",
        )
        m_pipe = CLI_PIPE_RE.search(audit_txt)
        check(
            not m_pipe,
            f"deprecated cross-vendor CLI pipe command ({m_pipe.group(0) if m_pipe else ''}) forbidden in AUDIT.md",
        )
        m_tier_lines = TIER_LINE_THRESHOLD_RE.search(audit_txt)
        check(
            not m_tier_lines,
            f"audit-tier line threshold ({m_tier_lines.group(0) if m_tier_lines else ''}) must live solely in templates/generic/rules/model-routing.md (found in AUDIT.md)",
        )
        m_legacy_roots = LEGACY_ROOTS_NAME_RE.search(audit_txt)
        check(
            not m_legacy_roots,
            f"legacy name ({m_legacy_roots.group(0) if m_legacy_roots else ''}) must be migrated to roots.md / grow-roots in AUDIT.md",
        )
        m_legacy_harness = LEGACY_HARNESS_NAME_RE.search(audit_txt)
        check(
            not m_legacy_harness,
            f"legacy skill name ({m_legacy_harness.group(0) if m_legacy_harness else ''}) must be migrated to till-repo in AUDIT.md",
        )

    for doc_rel in ("README.md", "README.ja.md", "README.zh-CN.md", "README.zh-TW.md"):
        doc_path = os.path.join(repo_root, doc_rel)
        if os.path.isfile(doc_path):
            doc_txt = read_text(doc_path)
            m_pipe = CLI_PIPE_RE.search(doc_txt)
            check(
                not m_pipe,
                f"deprecated cross-vendor CLI pipe command ({m_pipe.group(0) if m_pipe else ''}) forbidden in {doc_rel}",
            )
            m_tier_lines = TIER_LINE_THRESHOLD_RE.search(doc_txt)
            check(
                not m_tier_lines,
                f"audit-tier line threshold ({m_tier_lines.group(0) if m_tier_lines else ''}) must live solely in templates/generic/rules/model-routing.md (found in {doc_rel})",
            )
            m_legacy_roots = LEGACY_ROOTS_NAME_RE.search(doc_txt)
            check(
                not m_legacy_roots,
                f"legacy name ({m_legacy_roots.group(0) if m_legacy_roots else ''}) must be migrated to roots.md / grow-roots in {doc_rel}",
            )
            m_legacy_harness = LEGACY_HARNESS_NAME_RE.search(doc_txt)
            check(
                not m_legacy_harness,
                f"legacy skill name ({m_legacy_harness.group(0) if m_legacy_harness else ''}) must be migrated to till-repo in {doc_rel}",
            )

    # Gardener guard: scan installer, setup, core library, and target scripts for concrete model name & legacy skill leaks
    script_leak_paths = [
        os.path.join(repo_root, p)
        for p in (
            "install.sh",
            "install.ps1",
            "setup.sh",
            "setup.ps1",
            "scripts/lib/common.sh",
            "scripts/lib/common.ps1",
        )
    ]
    script_leak_paths.extend(sorted(glob.glob(os.path.join(repo_root, "scripts/targets/*.sh"))))
    script_leak_paths.extend(sorted(glob.glob(os.path.join(repo_root, "scripts/targets/*.ps1"))))
    for spath in script_leak_paths:
        rpath = rel(spath)
        check(os.path.isfile(spath), f"missing expected script for concrete model leak scan: {rpath}")
        if os.path.isfile(spath):
            stxt = read_text(spath)
            m_model = CONCRETE_MODEL_RE.search(stxt) or PROVIDER_MODEL_SLUG_RE.search(stxt)
            check(
                not m_model,
                f"concrete vendor model name ({m_model.group(0) if m_model else ''}) leaked into {rpath}",
            )
            m_legacy_harness = LEGACY_HARNESS_NAME_RE.search(stxt)
            check(
                not m_legacy_harness,
                f"legacy skill name ({m_legacy_harness.group(0) if m_legacy_harness else ''}) must be migrated to till-repo in {rpath}",
            )


# ------------------------------------------------------------------------------
# 4. scripts/lib/*-release.json universal schema + zero hardcoded 64-hex SHA-256
# ------------------------------------------------------------------------------
def check_release_manifests_and_sha():
    lib_dir = os.path.join(repo_root, "scripts/lib")
    manifests = sorted(glob.glob(os.path.join(lib_dir, "*-release.json")))
    discovered_names = {os.path.basename(p) for p in manifests}
    required_names = {
        "actionlint-release.json",
        "bats-release.json",
        "gitleaks-release.json",
        "pester-release.json",
        "pwsh-release.json",
    }
    check(
        required_names.issubset(discovered_names),
        f"missing required release manifests: {sorted(required_names - discovered_names)}",
    )

    tool_expectations = {
        "actionlint-release.json": {
            "linux-x64": (".tar.gz", "actionlint"),
            "linux-arm64": (".tar.gz", "actionlint"),
        },
        "bats-release.json": {
            "any": (".tar.gz", "bats"),
        },
        "gitleaks-release.json": {
            "linux-x64": (".tar.gz", "gitleaks"),
            "linux-arm64": (".tar.gz", "gitleaks"),
        },
        "pester-release.json": {
            "any": ("", "Pester.psd1"),
        },
        "pwsh-release.json": {
            "linux-x64": (".tar.gz", "pwsh"),
            "linux-arm64": (".tar.gz", "pwsh"),
        },
    }

    for mpath in manifests:
        rpath = rel(mpath)
        bname = os.path.basename(mpath)
        raw = read_bytes(mpath)
        check(not raw.startswith(b"\xef\xbb\xbf"), f"{rpath} must not have UTF-8 BOM")
        check(b"\r" not in raw, f"{rpath} must use LF-only line endings")
        try:
            raw_text = raw.decode("utf-8")
            obj = json.loads(raw_text)
        except Exception as exc:
            check(False, f"{rpath} invalid UTF-8/JSON: {exc}")
            continue

        check(isinstance(obj, dict), f"{rpath} root must be a JSON object")
        if not isinstance(obj, dict):
            continue

        check(
            has_depth1_int_schema_version_one(raw_text),
            f"{rpath} depth-1 raw schemaVersion token must be strictly 1",
        )
        sv = obj.get("schemaVersion")
        check(type(sv) is int and sv == 1, f"{rpath} schemaVersion must be strict int 1 (got {sv!r})")

        ver = obj.get("version")
        base_url = obj.get("baseUrl")
        assets = obj.get("assets")
        check(
            isinstance(ver, str) and bool(ver) and not any(c.isspace() for c in ver) and "\\" not in ver,
            f"{rpath} invalid version: {ver!r}",
        )
        check(
            isinstance(base_url, str)
            and bool(re.match(r"^https://[^/]+", base_url.rstrip("/")))
            and not any(c.isspace() for c in base_url)
            and "\\" not in base_url,
            f"{rpath} invalid baseUrl: {base_url!r}",
        )
        check(isinstance(assets, dict) and len(assets) > 0, f"{rpath} assets must be non-empty object")
        if not isinstance(assets, dict):
            continue

        for plat, entry in assets.items():
            check(isinstance(entry, dict), f"{rpath} assets.{plat} must be object")
            if not isinstance(entry, dict):
                continue
            fname = entry.get("file")
            sha = entry.get("sha256")
            binary = entry.get("binary")
            for k, v in (("file", fname), ("sha256", sha), ("binary", binary)):
                check(
                    isinstance(v, str) and bool(v) and not any(c.isspace() for c in v) and "\\" not in v,
                    f"{rpath} assets.{plat}.{k} invalid: {v!r}",
                )
            if isinstance(sha, str):
                check(
                    bool(re.fullmatch(r"[0-9a-f]{64}", sha)),
                    f"{rpath} assets.{plat}.sha256 must be 64 lowercase hex chars",
                )
            for k, v in (("file", fname), ("binary", binary)):
                if isinstance(v, str):
                    check(
                        "/" not in v and ".." not in v,
                        f"{rpath} assets.{plat}.{k} must not contain '/' or '..': {v!r}",
                    )

        if bname in tool_expectations:
            exp_plats = tool_expectations[bname]
            if bname == "pester-release.json":
                check(
                    isinstance(ver, str) and bool(re.fullmatch(r"\d+\.\d+\.\d+", ver)),
                    f"{rpath} version must match X.Y.Z (got {ver!r})",
                )
            else:
                check(
                    isinstance(ver, str) and bool(re.fullmatch(r"v\d+\.\d+\.\d+", ver)),
                    f"{rpath} version must match vX.Y.Z (got {ver!r})",
                )
            check(
                isinstance(ver, str)
                and isinstance(base_url, str)
                and (
                    ver in base_url
                    or all(
                        isinstance(e, dict)
                        and isinstance(e.get("file"), str)
                        and ver in f"{base_url.rstrip('/')}/{e['file']}"
                        for e in assets.values()
                    )
                ),
                f"{rpath} baseUrl or every asset URL must contain version {ver!r}",
            )
            check(
                set(assets.keys()) == set(exp_plats.keys()),
                f"{rpath} platform keys mismatch: actual={sorted(assets.keys())}, expected={sorted(exp_plats.keys())}",
            )
            for plat, (ext, exp_bin) in exp_plats.items():
                entry = assets.get(plat)
                if isinstance(entry, dict):
                    if bname == "pester-release.json":
                        check(
                            isinstance(entry.get("file"), str) and entry["file"] == ver,
                            f"{rpath} assets.{plat}.file must equal version {ver!r} (got {entry.get('file')!r})",
                        )
                    else:
                        check(
                            isinstance(entry.get("file"), str) and entry["file"].endswith(ext),
                            f"{rpath} assets.{plat}.file must end with {ext}",
                        )
                    check(
                        entry.get("binary") == exp_bin,
                        f"{rpath} assets.{plat}.binary must be {exp_bin!r} (got {entry.get('binary')!r})",
                    )

    # Zero hardcoded 64-hex SHA-256 across implementation & workflow files
    sha_scan_files = []
    for single in (
        "install.sh",
        "install.ps1",
        "setup.sh",
        "setup.ps1",
        ".agents/install.sh",
        "tests/run_bash.sh",
        "tests/run_pwsh.ps1",
    ):
        p = os.path.join(repo_root, single)
        if os.path.isfile(p):
            sha_scan_files.append(p)
    for pattern in (
        os.path.join(repo_root, "scripts", "**", "*.sh"),
        os.path.join(repo_root, "scripts", "**", "*.ps1"),
        os.path.join(repo_root, ".github", "workflows", "*.yml"),
    ):
        sha_scan_files.extend(glob.glob(pattern, recursive=True))

    sha_re = re.compile(r"(?<![0-9a-fA-F])[0-9a-fA-F]{64}(?![0-9a-fA-F])")
    for spath in sorted(set(sha_scan_files)):
        hits = sha_re.findall(read_text(spath))
        check(not hits, f"hardcoded 64-hex SHA-256 found in {rel(spath)}: {hits}")


# ------------------------------------------------------------------------------
# 5. All *.ps1 PowerShell 7 invariants
# ------------------------------------------------------------------------------
def check_ps1_invariants():
    ps1_files = []
    for dirpath, dirnames, filenames in os.walk(repo_root):
        dirnames[:] = [d for d in dirnames if d != ".git"]
        for fname in filenames:
            if fname.endswith(".ps1"):
                ps1_files.append(os.path.join(dirpath, fname))
    ps1_files.sort()
    check(len(ps1_files) >= 11, f"expected >= 11 *.ps1 files, found {len(ps1_files)}")

    guard_checked = 0
    stop_checked = 0
    guard_targets = {
        rel(p) for p in glob.glob(os.path.join(repo_root, "templates", "*", "hooks", "guard-shell.ps1"))
    }
    stop_targets = {
        rel(p) for p in glob.glob(os.path.join(repo_root, "templates", "*", "hooks", "stop-backlog.ps1"))
    }
    for fpath in ps1_files:
        rpath = rel(fpath)
        raw = read_bytes(fpath)
        has_utf8_bom = raw.startswith(b"\xef\xbb\xbf")
        has_utf16_bom = raw.startswith(b"\xff\xfe") or raw.startswith(b"\xfe\xff")
        check(not has_utf8_bom and not has_utf16_bom, f"BOM forbidden in {rpath}")
        check(all(b < 128 for b in raw), f"non-ASCII byte found in {rpath}")
        txt = raw.decode("ascii", errors="replace")
        check(not re.search(r"(?<!\r)\n", txt), f"bare LF found in {rpath} (must be CRLF-only)")
        check(not re.search(r"\r(?!\n)", txt), f"bare CR found in {rpath} (must be CRLF-only)")
        check(
            raw.startswith(b"#Requires -Version 7.0\r\n"),
            f"{rpath} must start with '#Requires -Version 7.0\\r\\n'",
        )
        if rpath in guard_targets:
            guard_checked += 1
            check(
                not re.search(r"\$input\b", txt, re.IGNORECASE),
                f"automatic variable $input forbidden in {rpath}",
            )
        if rpath in stop_targets:
            stop_checked += 1
            check(
                not re.search(r"\$input\b", txt, re.IGNORECASE),
                f"automatic variable $input forbidden in {rpath}",
            )
        if rpath.startswith("scripts/targets/"):
            check(
                not re.search(r"\bConvertFrom-Json\b", txt),
                f"bare ConvertFrom-Json forbidden in {rpath} (use ConvertFrom-JsonPreserveStrings)",
            )
    check(guard_checked >= 3, f"expected >= 3 guard-shell.ps1 scripts checked, got {guard_checked}")
    check(stop_checked >= 3, f"expected >= 3 stop-backlog.ps1 scripts checked, got {stop_checked}")


# ------------------------------------------------------------------------------
# 6. Catalog SSOT (7 presets), Public Skills (9), tasks.schema.json/handoff, & Docs
# ------------------------------------------------------------------------------
def check_presets_docs_and_schema():
    presets_dir = os.path.join(repo_root, "templates/generic/presets")
    canonical_presets = [
        "google",
        "anthropic",
        "openai",
        "xai",
        "strong",
        "balanced",
        "light",
    ]
    check(os.path.isdir(presets_dir), "missing templates/generic/presets directory")
    if os.path.isdir(presets_dir):
        static_md = sorted(f for f in os.listdir(presets_dir) if f.endswith(".md"))
        check(
            len(static_md) == 0,
            f"static preset *.md files forbidden in templates/generic/presets/ (use catalog.tsv SSOT): {static_md}",
        )

    catalog_path = os.path.join(presets_dir, "catalog.tsv")
    check(os.path.isfile(catalog_path), "missing templates/generic/presets/catalog.tsv")

    models = {}
    presets = {}
    preset_roles = {}
    preset_escalates = {}
    preset_audits = {}
    non_model_rows = []
    valid_bands = {"light", "medium", "heavy"}
    internal_swarm_keys = {"commander", "investigator", "implementer", "auditor", "consistency"}

    if os.path.isfile(catalog_path):
        raw = read_bytes(catalog_path)
        check(not raw.startswith(b"\xef\xbb\xbf"), "catalog.tsv must not have UTF-8 BOM")
        check(b"\r" not in raw, "catalog.tsv must use LF-only line endings")
        cat_text = raw.decode("utf-8")

        check(
            bool(re.search(r"^# schema:\s*2$", cat_text, re.MULTILINE)),
            "catalog.tsv header missing '# schema: 2'",
        )
        check(
            bool(re.search(r"^# updated:\s*\S+", cat_text, re.MULTILINE)),
            "catalog.tsv header missing '# updated:'",
        )
        check(
            bool(re.search(r"^# source:\s*\S+", cat_text, re.MULTILINE)),
            "catalog.tsv header missing '# source:'",
        )

        expected_col_counts = {
            "MODEL": 10,
            "PRESET": 8,
            "ROLE": 6,
            "ESCALATE": 5,
            "AUDIT": 4,
        }
        valid_kinds = {"single-vendor", "cross-vendor"}

        for lineno, line in enumerate(cat_text.splitlines(), start=1):
            if not line.strip() or line.startswith("#"):
                continue
            cols = line.split("\t")
            rec_type = cols[0]
            if rec_type not in expected_col_counts:
                check(False, f"catalog.tsv:{lineno} unknown record type: {rec_type!r}")
                continue
            exp_n = expected_col_counts[rec_type]
            if len(cols) != exp_n:
                check(
                    False,
                    f"catalog.tsv:{lineno} {rec_type} row expected {exp_n} tab-separated columns, got {len(cols)}",
                )
                continue

            if rec_type == "MODEL":
                (
                    _,
                    model_id,
                    display_name,
                    vendor,
                    vendor_label,
                    band,
                    input_usd,
                    output_usd,
                    reasoning_effort,
                    role_tags,
                ) = cols
                check(
                    bool(re.fullmatch(r"[a-z0-9._-]+", model_id)),
                    f"catalog.tsv:{lineno} invalid MODEL model_id: {model_id!r}",
                )
                check(
                    model_id not in models,
                    f"catalog.tsv:{lineno} duplicate MODEL model_id: {model_id!r}",
                )
                check(
                    bool(display_name.strip()),
                    f"catalog.tsv:{lineno} empty MODEL display_name for {model_id!r}",
                )
                check(
                    bool(CONCRETE_MODEL_RE.search(display_name)),
                    f"catalog.tsv:{lineno} MODEL display_name {display_name!r} is not matched by CONCRETE_MODEL_RE (update leak guard)",
                )
                check(
                    bool(PROVIDER_MODEL_SLUG_RE.search(model_id)),
                    f"catalog.tsv:{lineno} MODEL model_id {model_id!r} is not matched by PROVIDER_MODEL_SLUG_RE (update leak guard)",
                )
                check(
                    bool(re.fullmatch(r"[a-z0-9_-]+", vendor)),
                    f"catalog.tsv:{lineno} invalid MODEL vendor for {model_id!r}: {vendor!r}",
                )
                check(
                    bool(vendor_label.strip()),
                    f"catalog.tsv:{lineno} empty MODEL vendor_label for {model_id!r}",
                )
                check(
                    band in valid_bands,
                    f"catalog.tsv:{lineno} invalid MODEL band for {model_id!r}: {band!r}",
                )
                check(
                    bool(re.fullmatch(r"\d+(?:\.\d+)?", input_usd)),
                    f"catalog.tsv:{lineno} MODEL input_usd_per_1m for {model_id!r} must be non-negative numeric (got {input_usd!r})",
                )
                check(
                    bool(re.fullmatch(r"\d+(?:\.\d+)?", output_usd)),
                    f"catalog.tsv:{lineno} MODEL output_usd_per_1m for {model_id!r} must be non-negative numeric (got {output_usd!r})",
                )
                check(
                    reasoning_effort in {"yes", "no"},
                    f"catalog.tsv:{lineno} MODEL reasoning_effort for {model_id!r} must be 'yes' or 'no' (got {reasoning_effort!r})",
                )
                tags = [t.strip() for t in role_tags.split(",")]
                check(
                    bool(role_tags.strip()) and all(bool(t) for t in tags),
                    f"catalog.tsv:{lineno} MODEL role_tags for {model_id!r} must be non-empty comma-separated tags",
                )
                models[model_id] = {
                    "display_name": display_name,
                    "vendor": vendor,
                    "vendor_label": vendor_label,
                    "band": band,
                    "input_usd_per_1m": input_usd,
                    "output_usd_per_1m": output_usd,
                    "reasoning_effort": reasoning_effort,
                    "role_tags": tags,
                }
            elif rec_type == "PRESET":
                _, pid, kind, vendor_key, label, price_range, impl_vendor, summary = cols
                check(pid not in presets, f"catalog.tsv:{lineno} duplicate PRESET preset_id: {pid!r}")
                check(kind in valid_kinds, f"catalog.tsv:{lineno} invalid PRESET kind for {pid!r}: {kind!r}")
                for fname, fval in (
                    ("vendor_key", vendor_key),
                    ("label", label),
                    ("price_range_usd_1m", price_range),
                    ("impl_vendor", impl_vendor),
                    ("summary", summary),
                ):
                    check(bool(fval.strip()), f"catalog.tsv:{lineno} empty PRESET {fname} for {pid!r}")
                check(
                    "$" in price_range,
                    f"catalog.tsv:{lineno} PRESET price_range_usd_1m for {pid!r} must include USD '$' pricing (got {price_range!r})",
                )
                presets[pid] = {
                    "kind": kind,
                    "vendor_key": vendor_key,
                    "label": label,
                    "price_range_usd_1m": price_range,
                    "impl_vendor": impl_vendor,
                    "summary": summary,
                }
                preset_roles.setdefault(pid, [])
                preset_escalates.setdefault(pid, [])
                preset_audits.setdefault(pid, [])
            elif rec_type == "ROLE":
                _, pid, role_key, default_ids, alt_tmpl, sub_tier = cols
                preset_roles.setdefault(pid, []).append(
                    {
                        "lineno": lineno,
                        "role_key": role_key,
                        "default_model_ids": default_ids,
                        "alt_template": alt_tmpl,
                        "subagent_tier": sub_tier,
                    }
                )
                non_model_rows.append((lineno, rec_type, line))
            elif rec_type == "ESCALATE":
                _, pid, from_ids, to_ids, note = cols
                preset_escalates.setdefault(pid, []).append(
                    {
                        "lineno": lineno,
                        "from_model_ids": from_ids,
                        "to_model_ids": to_ids,
                        "note": note,
                    }
                )
                non_model_rows.append((lineno, rec_type, line))
            elif rec_type == "AUDIT":
                _, pid, t1_ids, t2_ids = cols
                preset_audits.setdefault(pid, []).append(
                    {
                        "lineno": lineno,
                        "tier1_model_ids": t1_ids,
                        "tier2_model_ids": t2_ids,
                    }
                )
                non_model_rows.append((lineno, rec_type, line))

        check(len(models) >= 1, "catalog.tsv must define >= 1 MODEL row")
        check(
            set(presets.keys()) == set(canonical_presets),
            f"catalog.tsv PRESET set mismatch: actual={sorted(presets.keys())}, expected={sorted(canonical_presets)}",
        )

        def check_model_id_list(id_list_str, ctx):
            parts = id_list_str.split("/")
            resolved = []
            check(len(parts) >= 1 and all(bool(p) for p in parts), f"{ctx}: empty model_id in {id_list_str!r}")
            for mid in parts:
                if not mid:
                    continue
                check(mid in models, f"{ctx}: undefined model_id {mid!r}")
                if mid in models:
                    resolved.append(mid)
            return resolved

        def check_template_tokens(tmpl, ctx):
            referenced = []
            if tmpl == "-":
                return referenced
            stripped = re.sub(r"\{[^{}]+\}", "", tmpl)
            check(
                "{" not in stripped and "}" not in stripped,
                f"{ctx}: malformed braces in template {tmpl!r}",
            )
            for tok in re.findall(r"\{([^{}]+)\}", tmpl):
                check(tok in models, f"{ctx}: undefined model_id token {{{tok}}}")
                if tok in models:
                    referenced.append(tok)
            return referenced

        for lineno, rec_type, raw_line in non_model_rows:
            for mid, mdata in models.items():
                dname = mdata["display_name"]
                check(
                    dname not in raw_line,
                    f"catalog.tsv:{lineno} {rec_type} row must reference model_id {mid!r} instead of raw display_name {dname!r}",
                )

        expected_role_order = [
            ("commander", "inherit"),
            ("investigator", "flash"),
            ("implementer", "inherit"),
            ("auditor", "inherit"),
            ("consistency", "inherit"),
            ("external_audit", "N/A (cross-vendor)"),
            ("till-repo", "-"),
            ("grow-roots", "-"),
        ]

        for pid in sorted(set(preset_roles.keys()) | set(preset_escalates.keys()) | set(preset_audits.keys())):
            check(pid in presets, f"catalog.tsv references undefined preset_id {pid!r}")

        for pid in canonical_presets:
            if pid not in presets:
                continue
            r_list = preset_roles.get(pid, [])
            e_list = preset_escalates.get(pid, [])
            a_list = preset_audits.get(pid, [])

            actual_role_order = [(r["role_key"], r["subagent_tier"]) for r in r_list]
            check(
                actual_role_order == expected_role_order,
                f"catalog.tsv preset {pid!r} ROLE order/tier mismatch: actual={actual_role_order}, expected={expected_role_order}",
            )
            check(len(e_list) >= 1, f"catalog.tsv preset {pid!r} must have >= 1 ESCALATE row")
            check(len(a_list) == 1, f"catalog.tsv preset {pid!r} must have exact 1 AUDIT row (got {len(a_list)})")

            internal_vendors = set()
            audit_vendors = set()
            investigator_default_mids = []

            for r in r_list:
                ctx = f"catalog.tsv:{r['lineno']} ROLE({pid}/{r['role_key']})"
                mids = check_model_id_list(r["default_model_ids"], ctx)
                alt_mids = check_template_tokens(r["alt_template"], ctx)
                required_tag = (
                    "specialist"
                    if r["role_key"] in ("till-repo", "grow-roots")
                    else r["role_key"]
                )
                for mid in mids:
                    check(
                        required_tag in models[mid]["role_tags"],
                        f"{ctx}: default model {mid!r} role_tags {models[mid]['role_tags']!r} missing required tag {required_tag!r}",
                    )
                if r["role_key"] == "investigator":
                    investigator_default_mids.extend(mids)
                if r["role_key"] in internal_swarm_keys:
                    for mid in mids + alt_mids:
                        internal_vendors.add(models[mid]["vendor"])
                elif r["role_key"] == "external_audit":
                    for mid in mids + alt_mids:
                        audit_vendors.add(models[mid]["vendor"])

            vendor_has_light = any(
                m["band"] == "light" and m["vendor"] in internal_vendors
                for m in models.values()
            )
            if vendor_has_light:
                for mid in investigator_default_mids:
                    check(
                        models[mid]["band"] == "light",
                        f"catalog.tsv preset {pid!r} investigator default {mid!r} has band={models[mid]['band']!r} (must be 'light' when internal vendors {sorted(internal_vendors)} offer a light-band model)",
                    )

            for e in e_list:
                ctx = f"catalog.tsv:{e['lineno']} ESCALATE({pid})"
                check_model_id_list(e["from_model_ids"], ctx)
                if e["to_model_ids"] != "-":
                    check_model_id_list(e["to_model_ids"], ctx)
                check_template_tokens(e["note"], ctx)

            for a in a_list:
                ctx = f"catalog.tsv:{a['lineno']} AUDIT({pid})"
                t1_mids = check_model_id_list(a["tier1_model_ids"], ctx)
                t2_mids = check_model_id_list(a["tier2_model_ids"], ctx)
                for mid in t1_mids + t2_mids:
                    audit_vendors.add(models[mid]["vendor"])

            check(
                bool(internal_vendors) and bool(audit_vendors) and internal_vendors.isdisjoint(audit_vendors),
                f"catalog.tsv preset {pid!r} violates cross-vendor audit separation: internal={sorted(internal_vendors)}, audit={sorted(audit_vendors)}",
            )

        # Dynamic generation smoke test via scripts/lib/common.sh render_catalog_preset_md
        def clean(s):
            return re.sub(r"\*\*", "", s).replace("`", "").strip()

        def extract_section_table(text, heading, expected_hdr):
            m_sec = re.search(
                r"^" + re.escape(heading) + r"\n(.*?)(?=^## |\Z)",
                text,
                re.MULTILINE | re.DOTALL,
            )
            if not m_sec:
                return None, []
            sec_lines = m_sec.group(1).splitlines()
            hdr_idx = None
            for idx, line in enumerate(sec_lines):
                if line.startswith("|") and line.endswith("|"):
                    cols = [clean(c) for c in line.strip("|").split("|")]
                    if cols == expected_hdr:
                        hdr_idx = idx
                        break
            if hdr_idx is None:
                return False, []
            has_sep = hdr_idx + 1 < len(sec_lines) and bool(re.match(r"^\|[\s:|-]+\|$", sec_lines[hdr_idx + 1]))
            rows = []
            for line in sec_lines[hdr_idx + 2 :]:
                if not line.startswith("|"):
                    break
                rows.append([clean(c) for c in line.strip("|").split("|")])
            return has_sep, rows

        def is_valid_band_cell(val):
            parts = [p.strip() for p in val.split("/")]
            return len(parts) >= 1 and all(p in valid_bands for p in parts)

        expected_swarm_roles = [
            ("Commander", "inherit"),
            ("Investigator", "flash"),
            ("Implementer", "inherit"),
            ("Auditor (Internal)", "inherit"),
            ("Consistency", "inherit"),
            ("External Audit", "N/A (cross-vendor)"),
        ]
        expected_h2_headings = [
            "## Swarm Role Assignments",
            "## Standalone Specialist Skills",
            "## Two-Failure 0 -> 1 Escalation Mapping",
            "## Cross-Vendor External Audit Backend",
            "## Referenced Models (Catalog Metadata)",
        ]

        def validate_generated_preset_md(pid, out_md):
            gen_raw = read_bytes(out_md)
            check(not gen_raw.startswith(b"\xef\xbb\xbf"), f"generated {pid}.md must not have UTF-8 BOM")
            check(b"\r" not in gen_raw, f"generated {pid}.md must be LF-only")
            text = gen_raw.decode("utf-8")

            check(
                not text.startswith("---\n"),
                f"generated on-demand model map {pid}.md must not start with YAML frontmatter",
            )
            check(
                "trigger: always_on" not in text,
                f"generated on-demand model map {pid}.md must not contain 'trigger: always_on'",
            )
            check(
                text.startswith(f"# Model Map: `{pid}` "),
                f"generated {pid}.md must start with '# Model Map: `{pid}` '",
            )

            actual_h2 = re.findall(r"^## .+$", text, re.MULTILINE)
            check(
                actual_h2 == expected_h2_headings,
                f"generated {pid}.md H2 headings mismatch: actual={actual_h2}, expected={expected_h2_headings}",
            )
            check(
                "Target Skills & Responsibilities" not in text,
                f"generated {pid}.md must not duplicate Target Skills & Responsibilities",
            )
            check(
                "CLI Fallback" not in text,
                f"generated {pid}.md must not contain deprecated 'CLI Fallback' line",
            )
            check(
                "commander/references/swarm-routing.md" in text,
                f"generated {pid}.md must reference commander/references/swarm-routing.md",
            )
            check(
                "1 -> 2 per model-routing.md" not in text,
                f"generated {pid}.md must not point 1 -> 2 escalation to model-routing.md (use commander/references/swarm-routing.md)",
            )
            check(
                not re.search(r"[{}]", text),
                f"generated {pid}.md contains unresolved template token braces '{{' or '}}'",
            )

            has_sep, swarm_rows = extract_section_table(
                text,
                "## Swarm Role Assignments",
                ["Role", "Default Model", "Band", "Higher or Reserve", "Subagent Abstract Tier"],
            )
            check(has_sep is True, f"generated {pid}.md missing valid 5-column Swarm Role Assignments table")
            if has_sep is True:
                check(len(swarm_rows) == 6, f"generated {pid}.md expected 6 Swarm role rows, got {len(swarm_rows)}")
                if len(swarm_rows) == 6:
                    for (exp_role, exp_tier), row in zip(expected_swarm_roles, swarm_rows):
                        check(len(row) == 5, f"generated {pid}.md Swarm row for {exp_role} must have 5 columns")
                        if len(row) == 5:
                            check(row[0] == exp_role, f"generated {pid}.md expected role {exp_role!r}, got {row[0]!r}")
                            check(bool(row[1]), f"generated {pid}.md empty Default Model for {exp_role}")
                            check(
                                is_valid_band_cell(row[2]),
                                f"generated {pid}.md invalid Band {row[2]!r} for {exp_role}",
                            )
                            check(
                                row[4] == exp_tier,
                                f"generated {pid}.md expected tier {exp_tier!r} for {exp_role}, got {row[4]!r}",
                            )

            has_spec_sep, spec_rows = extract_section_table(
                text,
                "## Standalone Specialist Skills",
                ["Specialist Skill", "Default Model", "Band"],
            )
            check(has_spec_sep is True, f"generated {pid}.md missing valid 3-column Standalone Specialist Skills table")
            if has_spec_sep is True:
                check(
                    len(spec_rows) == 2,
                    f"generated {pid}.md expected 2 Standalone Specialist Skills rows, got {len(spec_rows)}",
                )
                for row in spec_rows:
                    check(len(row) == 3, f"generated {pid}.md Standalone Specialist Skills row must have 3 columns")
                    if len(row) == 3:
                        check(
                            bool(row[0]) and bool(row[1]),
                            f"generated {pid}.md empty cell in Standalone Specialist Skills row: {row}",
                        )
                        check(
                            is_valid_band_cell(row[2]),
                            f"generated {pid}.md invalid Band {row[2]!r} in Standalone Specialist Skills",
                        )

            has_ref_sep, ref_rows = extract_section_table(
                text,
                "## Referenced Models (Catalog Metadata)",
                ["Model", "Vendor", "Band", "Reasoning Effort", "List Price (USD / 1M in/out)"],
            )
            check(
                has_ref_sep is True,
                f"generated {pid}.md missing valid 5-column Referenced Models (Catalog Metadata) table",
            )
            if has_ref_sep is True:
                check(
                    len(ref_rows) >= 2,
                    f"generated {pid}.md expected >= 2 Referenced Models rows, got {len(ref_rows)}",
                )
                for row in ref_rows:
                    check(len(row) == 5, f"generated {pid}.md Referenced Models row must have 5 columns")
                    if len(row) == 5:
                        check(
                            bool(row[0]) and bool(row[1]),
                            f"generated {pid}.md empty Model/Vendor in Referenced Models row: {row}",
                        )
                        check(
                            row[2] in valid_bands,
                            f"generated {pid}.md invalid Band {row[2]!r} in Referenced Models",
                        )
                        check(
                            row[3].lower() in {"yes", "no"},
                            f"generated {pid}.md invalid Reasoning Effort {row[3]!r} in Referenced Models",
                        )
                        check(
                            bool(re.fullmatch(r"\$\d+(?:\.\d+)?\s*/\s*\$\d+(?:\.\d+)?", row[4])),
                            f"generated {pid}.md invalid List Price {row[4]!r} in Referenced Models",
                        )

        with tempfile.TemporaryDirectory(prefix="agent-trunk-drift-presets-") as tmpdir:
            for pid in canonical_presets:
                out_md = os.path.join(tmpdir, f"{pid}.md")
                proc = subprocess.run(
                    [
                        "bash",
                        "-euo",
                        "pipefail",
                        "-c",
                        'REPO_ROOT="$1"; GENERIC_DIR="$REPO_ROOT/templates/generic"; '
                        'source "$REPO_ROOT/scripts/lib/common.sh"; '
                        'render_catalog_preset_md "$2" "$3" "$4"',
                        "_",
                        repo_root,
                        catalog_path,
                        pid,
                        out_md,
                    ],
                    capture_output=True,
                    text=True,
                )
                check(
                    proc.returncode == 0,
                    f"render_catalog_preset_md failed for preset {pid!r} (rc={proc.returncode}): {proc.stderr.strip() or proc.stdout.strip()}",
                )
                if proc.returncode != 0:
                    continue
                check(os.path.isfile(out_md), f"render_catalog_preset_md did not create {pid}.md")
                if os.path.isfile(out_md):
                    validate_generated_preset_md(pid, out_md)

    # Trunk / Model Map separation anti-regression sensors
    common_sh_txt = read_text(os.path.join(repo_root, "scripts/lib/common.sh"))
    common_ps1_txt = read_text(os.path.join(repo_root, "scripts/lib/common.ps1"))
    routing_txt_sep = read_text(os.path.join(repo_root, "templates/generic/rules/model-routing.md"))
    check(
        "render_custom_preset_md" not in common_sh_txt,
        "scripts/lib/common.sh must not reintroduce removed render_custom_preset_md",
    )
    check(
        "Render-ModelPresetWithOverrides" not in common_ps1_txt,
        "scripts/lib/common.ps1 must not reintroduce removed Render-ModelPresetWithOverrides",
    )
    m_sh_managed = re.search(
        r"^sync_overlay_managed_rules_file\(\)\s*\{.*?\n\}",
        common_sh_txt,
        re.MULTILINE | re.DOTALL,
    )
    check(
        bool(m_sh_managed) and "model-preset.md" not in m_sh_managed.group(0) and "model-map.md" not in m_sh_managed.group(0),
        "scripts/lib/common.sh sync_overlay_managed_rules_file must not inject model-preset.md or model-map.md into target rules",
    )
    m_ps_managed = re.search(
        r"^function Sync-OverlayManagedRulesFile\b.*?\n\}",
        common_ps1_txt,
        re.MULTILINE | re.DOTALL,
    )
    check(
        bool(m_ps_managed) and "model-preset.md" not in m_ps_managed.group(0) and "model-map.md" not in m_ps_managed.group(0),
        "scripts/lib/common.ps1 Sync-OverlayManagedRulesFile must not inject model-preset.md or model-map.md into target rules",
    )
    check(
        "model-map.md" in routing_txt_sep and "host-default" in routing_txt_sep,
        "templates/generic/rules/model-routing.md must reference on-demand model-map.md and host-default",
    )
    check(
        "generated/rules/model-preset.md" not in routing_txt_sep,
        "templates/generic/rules/model-routing.md must not reference legacy generated/rules/model-preset.md",
    )

    # Docs inventory cross-check (all 4 languages)
    readme_files = ("README.md", "README.ja.md", "README.zh-CN.md", "README.zh-TW.md")
    readmes = {}
    for rname in readme_files:
        rpath = os.path.join(repo_root, rname)
        check(os.path.isfile(rpath), f"missing {rname}")
        readmes[rname] = read_text(rpath) if os.path.isfile(rpath) else ""
    readme_en = readmes["README.md"]
    readme_ja = readmes["README.ja.md"]
    readme_zh_cn = readmes["README.zh-CN.md"]
    readme_zh_tw = readmes["README.zh-TW.md"]
    install_sh = read_text(os.path.join(repo_root, "install.sh"))
    principles_md = read_text(os.path.join(repo_root, "templates/generic/rules/principles.md"))

    for rname, rbody in readmes.items():
        check("catalog.tsv" in rbody, f"{rname} missing 'catalog.tsv'")
        for other in readme_files:
            if other != rname:
                check(f"(./{other})" in rbody, f"{rname} missing language switcher link to ./{other}")

    check(
        bool(re.search(r"7 (?:built-in )?presets", readme_en, re.IGNORECASE)),
        "README.md missing '7 presets' (or '7 built-in presets')",
    )
    check("7 プリセット" in readme_ja, "README.ja.md missing '7 プリセット'")
    check("7 套内置预设" in readme_zh_cn, "README.zh-CN.md missing '7 套内置预设'")
    check("7 套內建預設" in readme_zh_tw, "README.zh-TW.md missing '7 套內建預設'")
    for preset_id in canonical_presets:
        for rname, rbody in readmes.items():
            check(f"`{preset_id}`" in rbody, f"{rname} missing preset ID `{preset_id}`")
        check(
            bool(re.search(rf"\b{re.escape(preset_id)}\b", install_sh)),
            f"install.sh missing preset ID {preset_id}",
        )
    for skill_name in EXPECTED_SKILLS:
        check(skill_name in principles_md, f"templates/generic/rules/principles.md missing skill {skill_name}")
        for rname, rbody in readmes.items():
            check(skill_name in rbody, f"{rname} missing skill {skill_name}")
    for doc_needle in (
        "Progress Heartbeat",
        "evolution/backlog.md",
        "swarm-routing.md",
        "stage1-interop.md",
        "model-map.md",
        "host-default",
        "Landscaper",
        "docs/host-interop.md",
        "docs/assets/architecture.drawio.png",
        "docs/assets/harness-flow.drawio.png",
        "docs/assets/routing-matrix.drawio.png",
        "docs/assets/landscaper-swarm.drawio.png",
        "rules_mode=dir",
        "managed-file",
        "AGENT_TRUNK_EXTRA_DIR",
    ):
        for rname, rbody in readmes.items():
            check(doc_needle in rbody, f"{rname} missing {doc_needle!r}")

    legacy_readme_pats = (
        ("legacy generated/rules/model-preset.md path", r"generated/rules/model-preset\.md"),
        ("legacy 4-step wizard description", r"\b4-step\b|4\s*ステップ"),
        ("legacy schema-1 relative cost score", r"\b(?:58|76|66|78|42|16)/100\b"),
        (
            "unqualified Unix symlink rule-update claim ignoring managed-file hosts",
            r"re-run `install\.sh` only when rules/skills are added or removed|追加・削除時[^\n]*のみ `install\.sh` を再実行",
        ),
        ("legacy docs/assets/architecture.svg reference", r"docs/assets/architecture\.svg"),
        ("inline Mermaid diagram replaced by .drawio.png", r"^```mermaid\b"),
    )
    for doc_label, doc_body in readmes.items():
        for pat_label, pat_re in legacy_readme_pats:
            check(
                not re.search(pat_re, doc_body, re.IGNORECASE | re.MULTILINE),
                f"{doc_label} must not reintroduce {pat_label}",
            )

    targets_tsv_for_docs = os.path.join(repo_root, "scripts/targets/targets.tsv")
    if os.path.isfile(targets_tsv_for_docs):
        for tline in read_text(targets_tsv_for_docs).splitlines():
            if not tline.strip() or tline.lstrip().startswith("#") or tline.startswith("id\t"):
                continue
            tid = tline.split("\t")[0].strip()
            if tid:
                for rname, rbody in readmes.items():
                    check(f"`{tid}`" in rbody, f"{rname} missing target ID `{tid}`")

    legacy_arch_svg = os.path.join(repo_root, "docs/assets/architecture.svg")
    check(not os.path.exists(legacy_arch_svg), "legacy docs/assets/architecture.svg must be removed (replaced by .drawio.png)")

    for rel_diag in (
        "docs/assets/architecture.drawio.png",
        "docs/assets/harness-flow.drawio.png",
        "docs/assets/routing-matrix.drawio.png",
        "docs/assets/landscaper-swarm.drawio.png",
    ):
        diag_path = os.path.join(repo_root, rel_diag)
        check(os.path.isfile(diag_path), f"missing {rel_diag}")
        if not os.path.isfile(diag_path):
            continue
        png_raw = read_bytes(diag_path)
        valid_sig = len(png_raw) >= 33 and png_raw[:8] == b"\x89PNG\r\n\x1a\n" and png_raw[12:16] == b"IHDR"
        check(valid_sig, f"{rel_diag} must be a valid PNG with IHDR")
        if not valid_sig:
            continue
        png_w = struct.unpack(">I", png_raw[16:20])[0]
        check(png_w >= 2000, f"{rel_diag} must be 2x high-resolution (width >= 2000px, got {png_w}px)")
        mx_xml = None
        pos = 8
        chunks_ok = True
        while pos + 12 <= len(png_raw):
            clen = struct.unpack(">I", png_raw[pos : pos + 4])[0]
            ctype = png_raw[pos + 4 : pos + 8]
            cend = pos + 12 + clen
            if cend > len(png_raw):
                chunks_ok = False
                break
            if ctype == b"tEXt":
                cdata = png_raw[pos + 8 : pos + 8 + clen]
                if cdata.startswith(b"mxfile\x00"):
                    mx_xml = urllib.parse.unquote(cdata[7:].decode("latin-1"))
            pos = cend
        check(chunks_ok, f"{rel_diag} contains truncated PNG chunks")
        check(mx_xml is not None, f"{rel_diag} missing embedded Draw.io mxfile tEXt chunk")
        if mx_xml is not None:
            try:
                mx_root = ET.fromstring(mx_xml)
                check(
                    mx_root.tag == "mxfile" and mx_root.find("diagram/mxGraphModel") is not None,
                    f"{rel_diag} embedded mxfile must contain <mxfile><diagram><mxGraphModel>",
                )
            except Exception as exc:
                check(False, f"{rel_diag} invalid embedded mxfile XML: {exc}")
            m_diag_model = CONCRETE_MODEL_RE.search(mx_xml) or PROVIDER_MODEL_SLUG_RE.search(mx_xml)
            check(
                not m_diag_model,
                f"concrete vendor model name ({m_diag_model.group(0) if m_diag_model else ''}) forbidden in {rel_diag}",
            )
            m_diag_cjk = CJK_RE.search(mx_xml)
            check(
                not m_diag_cjk,
                f"non-English CJK text ({m_diag_cjk.group(0) if m_diag_cjk else ''}) forbidden in {rel_diag}",
            )
            if rel_diag == "docs/assets/routing-matrix.drawio.png":
                for diag_needle in (
                    "modified + planned net-new",
                    "1-16f (1-3d) with net-new feature/code",
                    "1-lane sequential",
                    "bounded Waves",
                    "Isolation: single",
                ):
                    check(
                        diag_needle in mx_xml,
                        f"{rel_diag} embedded mxfile missing {diag_needle!r}",
                    )
                check(
                    "heavy net-new" not in mx_xml,
                    f"{rel_diag} embedded mxfile must not retain subjective 'heavy net-new' gate",
                )
            elif rel_diag == "docs/assets/harness-flow.drawio.png":
                for diag_needle in (
                    "LIGHT EXISTING EDITS",
                    "1-LANE NET-NEW / PARALLEL",
                    "single (1-lane seq)",
                ):
                    check(
                        diag_needle in mx_xml,
                        f"{rel_diag} embedded mxfile missing {diag_needle!r}",
                    )
                for stale_diag in ("1x DEFAULT LANE", "2-4x HEAVY HARNESS"):
                    check(
                        stale_diag not in mx_xml,
                        f"{rel_diag} embedded mxfile must not retain stale {stale_diag!r}",
                    )
            elif rel_diag == "docs/assets/architecture.drawio.png":
                for diag_needle in (
                    "Light Edits: Single + economy + host-default",
                    "Swarm 1-lane bounded Waves",
                ):
                    check(
                        diag_needle in mx_xml,
                        f"{rel_diag} embedded mxfile missing {diag_needle!r}",
                    )
                check(
                    "1x Default:" not in mx_xml,
                    f"{rel_diag} embedded mxfile must not retain stale '1x Default:'",
                )
            elif rel_diag == "docs/assets/landscaper-swarm.drawio.png":
                for diag_needle in (
                    "Wave 1+ (Bounded / Parallel): single (1-lane seq)",
                    "1x / 1-lane bias",
                ):
                    check(
                        diag_needle in mx_xml,
                        f"{rel_diag} embedded mxfile missing {diag_needle!r}",
                    )
                check(
                    "Wave 1+ (Parallel):" not in mx_xml,
                    f"{rel_diag} embedded mxfile must not retain stale 'Wave 1+ (Parallel):'",
                )

    # tasks.schema.json & handoff.md integrity
    tasks_schema_path = os.path.join(repo_root, "templates/generic/skills/commander/references/tasks.schema.json")
    handoff_md_path = os.path.join(repo_root, "templates/generic/skills/commander/references/handoff.md")
    check(os.path.isfile(tasks_schema_path), f"missing {rel(tasks_schema_path)}")
    check(os.path.isfile(handoff_md_path), f"missing {rel(handoff_md_path)}")
    schema = None
    if os.path.isfile(tasks_schema_path):
        schema = json.loads(read_text(tasks_schema_path))
        check(
            schema.get("$schema") == "https://json-schema.org/draft/2020-12/schema",
            "tasks.schema.json unexpected $schema",
        )
        bp_desc = schema.get("$defs", {}).get("budgetProfile", {}).get("description", "")
        check(
            "single-model bias" not in bp_desc and "1-lane bounded Waves" in bp_desc,
            "tasks.schema.json budgetProfile description must align with 1-lane bounded Waves (no single-model bias)",
        )
        wave_desc = schema.get("$defs", {}).get("task", {}).get("properties", {}).get("wave", {}).get("description", "")
        check(
            "isolationMode: single" in wave_desc,
            "tasks.schema.json wave description must include bounded sequential [isolationMode: single] Waves",
        )
        defs = schema.get("$defs")
        check(isinstance(defs, dict) and bool(defs), "tasks.schema.json missing $defs")
        if isinstance(defs, dict):
            def walk(node):
                if isinstance(node, dict):
                    ref = node.get("$ref")
                    if isinstance(ref, str):
                        check(ref.startswith("#/$defs/"), f"unsupported $ref: {ref}")
                        if ref.startswith("#/$defs/"):
                            key = ref[len("#/$defs/") :]
                            check(key in defs, f"broken $ref target: {ref}")
                    if "required" in node and "properties" in node:
                        props = node["properties"]
                        for req in node["required"]:
                            check(req in props, f"required key {req!r} missing from properties")
                    for v in node.values():
                        walk(v)
                elif isinstance(node, list):
                    for item in node:
                        walk(item)

            walk(schema)

            rv = schema["properties"]["routingVariant"]
            rv_pat = rv.get("pattern")
            rv_def = rv.get("default")
            check(rv.get("type") == "string", "routingVariant must be string")
            check(rv_pat == "^[A-Za-z0-9][A-Za-z0-9:_-]*$", f"unexpected routingVariant pattern: {rv_pat!r}")
            check(rv_def == "host-default", f"unexpected routingVariant default: {rv_def!r}")
            if isinstance(rv_pat, str):
                rv_re = re.compile(rv_pat)
                for valid_rv in ["host-default"] + canonical_presets + ["google-strong-default", "team:custom_v1"]:
                    check(bool(rv_re.fullmatch(valid_rv)), f"routingVariant rejected valid value: {valid_rv!r}")
                for invalid_rv in ("", "../evil", "-bad", "has space", "_leading", ":leading", "foo/bar"):
                    check(not rv_re.fullmatch(invalid_rv), f"routingVariant accepted invalid value: {invalid_rv!r}")

            check(schema["properties"]["schemaVersion"].get("const") == "2.2", "expected schemaVersion const 2.2")
            check(
                schema["properties"]["tier"].get("enum") == ["Single", "Swarm"],
                "tier enum must be ['Single', 'Swarm']",
            )
            check(
                "budgetProfile" in schema["required"] and "budgetProfile" in schema["properties"],
                "missing required root field: budgetProfile",
            )
            check(
                defs.get("budgetProfile", {}).get("enum") == ["economy", "full"],
                "unexpected budgetProfile enum (expected ['economy', 'full'])",
            )
            check(
                defs.get("budgetProfile", {}).get("default") == "economy",
                "unexpected budgetProfile default (expected 'economy')",
            )
            check(
                "isolationMode" in schema["properties"] and "isolationMode" not in schema["required"],
                "isolationMode must be an optional root property",
            )
            if "isolationMode" in schema["properties"]:
                check(
                    schema["properties"]["isolationMode"].get("enum") == ["single", "worktree", "disjoint_scope"],
                    "unexpected isolationMode enum",
                )
            check(
                "maxParallelLanes" in schema["properties"] and "maxParallelLanes" not in schema["required"],
                "maxParallelLanes must be an optional root property",
            )
            if "maxParallelLanes" in schema["properties"]:
                mpl = schema["properties"]["maxParallelLanes"]
                check(mpl.get("type") == "integer", "maxParallelLanes type must be integer")
                check(mpl.get("minimum") == 1, "maxParallelLanes minimum == 1")
                check(mpl.get("maximum") == 3, "maxParallelLanes maximum == 3")
            for rk in ("externalAuditTier", "budgetCap"):
                check(
                    rk in schema["required"] and rk in schema["properties"],
                    f"missing required root field: {rk}",
                )
            check("humanGate" not in schema["properties"], "humanGate must live on task only (no root duplication)")
            check(schema["properties"]["auditRounds"].get("maximum") == 3, "auditRounds must cap at 3")
            check("lastAuditCategory" in schema["properties"], "missing lastAuditCategory")
            check(defs["externalAuditTier"]["enum"] == ["tier0_skip", "tier1_budget", "tier2_final"], "unexpected externalAuditTier enum")
            check(defs["humanGate"]["enum"] == ["auto", "notify", "approve", "decide"], "unexpected humanGate enum")

            task_def = defs["task"]
            all_of = task_def.get("allOf", [])
            blocked_guard = [
                c for c in all_of if c.get("if", {}).get("properties", {}).get("status", {}).get("const") == "blocked"
            ]
            check(
                bool(blocked_guard) and "blocker" in blocked_guard[0]["then"]["required"],
                "missing blocked->blocker guard",
            )
            done_guard = [
                c for c in all_of if c.get("if", {}).get("properties", {}).get("status", {}).get("const") == "done"
            ]
            check(
                bool(done_guard) and done_guard[0]["then"]["properties"]["evidenceAttached"].get("const") is True,
                "missing done->evidenceAttached guard",
            )
            for tk in (
                "unit",
                "check",
                "scope",
                "lane",
                "humanGate",
                "consecutiveSameCauseFailures",
                "lastFailureCause",
                "escalationLevel",
            ):
                check(
                    tk in task_def["required"] and tk in task_def["properties"],
                    f"missing required task field: {tk}",
                )
            check(
                "externalAuditTier" not in task_def["properties"],
                "externalAuditTier must live at root only (no task duplication)",
            )
            check(task_def["properties"]["scope"].get("uniqueItems") is True, "scope must set uniqueItems")
            check(task_def["properties"]["scope"]["items"].get("minLength", 0) >= 1, "scope items minLength >= 1")
            check(task_def["properties"]["check"].get("minItems", 0) >= 1, "check minItems >= 1")
            check(task_def["properties"]["escalationLevel"].get("minimum") == 0, "escalationLevel minimum == 0")
            check(task_def["properties"]["escalationLevel"].get("maximum") == 2, "escalationLevel maximum == 2")
            check("parentTaskId" in task_def["properties"], "missing parentTaskId")
            check(
                "wave" in task_def["properties"] and "wave" not in task_def["required"],
                "wave must be an optional task property",
            )
            if "wave" in task_def["properties"]:
                wave = task_def["properties"]["wave"]
                check(wave.get("type") == "integer", "wave type must be integer")
                check(wave.get("minimum") == 0, "wave minimum == 0")
            check(
                "cumulativeFailures" in task_def["properties"] and "cumulativeFailures" not in task_def["required"],
                "cumulativeFailures must be an optional task property",
            )
            if "cumulativeFailures" in task_def["properties"]:
                cf = task_def["properties"]["cumulativeFailures"]
                check(cf.get("type") == "integer", "cumulativeFailures type must be integer")
                check(cf.get("minimum") == 0, "cumulativeFailures minimum == 0")
            check(
                "escalationAxis" in task_def["properties"] and "escalationAxis" not in task_def["required"],
                "escalationAxis must be an optional task property",
            )
            if "escalationAxis" in task_def["properties"]:
                check(
                    task_def["properties"]["escalationAxis"].get("enum") == ["reasoning_effort", "model_tier", None],
                    "unexpected escalationAxis enum",
                )
            check(
                "modelBand" in task_def["properties"] and "modelBand" not in task_def["required"],
                "modelBand must be an optional task property",
            )
            if "modelBand" in task_def["properties"]:
                mb = task_def["properties"]["modelBand"]
                check(mb.get("type") == ["string", "null"], "unexpected modelBand type")
                check(
                    mb.get("enum") == ["light", "medium", "heavy", None],
                    "unexpected modelBand enum",
                )

            # Cross-SSOT enum parity: tasks.schema.json <-> model-routing.md <-> swarm-routing.md <-> lamp/SKILL.md <-> catalog.tsv
            routing_md_path = os.path.join(repo_root, "templates/generic/rules/model-routing.md")
            swarm_routing_md_path = os.path.join(
                repo_root, "templates/generic/skills/commander/references/swarm-routing.md"
            )
            lamp_md_path = os.path.join(repo_root, "templates/generic/skills/lamp/SKILL.md")
            routing_txt = read_text(routing_md_path) if os.path.isfile(routing_md_path) else ""
            swarm_routing_txt = (
                read_text(swarm_routing_md_path) if os.path.isfile(swarm_routing_md_path) else ""
            )
            lamp_txt = read_text(lamp_md_path) if os.path.isfile(lamp_md_path) else ""

            schema_bp_enum = defs.get("budgetProfile", {}).get("enum", [])
            for bp in schema_bp_enum:
                check(f"`{bp}`" in routing_txt, f"model-routing.md missing tasks.schema.json budgetProfile enum value `{bp}`")
                check(f"`{bp}`" in swarm_routing_txt, f"swarm-routing.md missing tasks.schema.json budgetProfile enum value `{bp}`")
                check(f"`{bp}`" in lamp_txt, f"lamp/SKILL.md missing tasks.schema.json budgetProfile enum value `{bp}`")

            schema_tier_enum = schema.get("properties", {}).get("tier", {}).get("enum", [])
            for tval in schema_tier_enum:
                check(f"`{tval}`" in routing_txt, f"model-routing.md missing tasks.schema.json tier enum value `{tval}`")
                check(f"`{tval}`" in swarm_routing_txt, f"swarm-routing.md missing tasks.schema.json tier enum value `{tval}`")
                check(f"`{tval}`" in lamp_txt, f"lamp/SKILL.md missing tasks.schema.json tier enum value `{tval}`")

            schema_ext_enum = defs.get("externalAuditTier", {}).get("enum", [])
            for ext_val in schema_ext_enum:
                check(ext_val in lamp_txt, f"lamp/SKILL.md missing tasks.schema.json externalAuditTier enum value {ext_val!r}")

            schema_bands = {
                v for v in task_def.get("properties", {}).get("modelBand", {}).get("enum", []) if v is not None
            }
            catalog_bands = {m["band"] for m in models.values()}
            check(
                schema_bands == valid_bands and catalog_bands.issubset(schema_bands),
                f"modelBand enum mismatch between tasks.schema.json ({sorted(schema_bands)}) and catalog.tsv ({sorted(catalog_bands)})",
            )
            schema_roles_set = set(defs.get("role", {}).get("enum", []))
            check(
                schema_roles_set == internal_swarm_keys,
                f"role enum mismatch between tasks.schema.json ({sorted(schema_roles_set)}) and catalog.tsv internal Swarm roles ({sorted(internal_swarm_keys)})",
            )

    # Schema-driven handoff.md vs tasks.schema.json enum parity check
    if os.path.isfile(handoff_md_path) and isinstance(schema, dict):
        handoff_txt = read_text(handoff_md_path)
        defs = schema.get("$defs", {})
        task_props = defs.get("task", {}).get("properties", {})

        schema_bp = set(defs.get("budgetProfile", {}).get("enum", []))
        m_bp = re.search(r"budgetProfile=<([^>]+)>", handoff_txt)
        check(bool(m_bp), "handoff.md missing budgetProfile=<...> in Handoff Meta")
        if m_bp:
            bp_tokens = {tok.strip() for tok in m_bp.group(1).split("|") if tok.strip()}
            check(
                bp_tokens == schema_bp,
                f"handoff.md budgetProfile enum mismatch with tasks.schema.json: actual={sorted(bp_tokens)}, schema={sorted(schema_bp)}",
            )

        schema_roles = set(defs.get("role", {}).get("enum", []))
        for label in ("From Role", "To Role"):
            m_role = re.search(rf"^- {re.escape(label)}:\s*(.+)$", handoff_txt, re.MULTILINE)
            check(bool(m_role), f"handoff.md missing '{label}:' line in Handoff Meta")
            if m_role:
                actual_roles = {tok.strip().strip("`") for tok in m_role.group(1).split("|") if tok.strip()}
                check(
                    actual_roles == schema_roles,
                    f"handoff.md {label} enum mismatch with tasks.schema.json: actual={sorted(actual_roles)}, schema={sorted(schema_roles)}",
                )

        schema_mb = {"null" if v is None else v for v in task_props.get("modelBand", {}).get("enum", [])}
        m_mb = re.search(r"modelBand=<([^>]+)>", handoff_txt)
        check(bool(m_mb), "handoff.md missing modelBand=<...> in Handoff Meta")
        if m_mb:
            mb_tokens = [tok.strip() for tok in m_mb.group(1).split("|") if tok.strip()]
            check(
                "none" not in mb_tokens,
                "handoff.md forbids 'none' in modelBand=<...> (must match tasks.schema.json null)",
            )
            check(
                set(mb_tokens) == schema_mb,
                f"handoff.md modelBand enum mismatch with tasks.schema.json: actual={sorted(set(mb_tokens))}, schema={sorted(schema_mb)}",
            )

        schema_iso = set(schema.get("properties", {}).get("isolationMode", {}).get("enum", []))
        m_iso = re.search(r"isolationMode=<([^>]+)>", handoff_txt)
        check(bool(m_iso), "handoff.md missing isolationMode=<...> in Handoff Meta")
        if m_iso:
            iso_tokens = {tok.strip() for tok in m_iso.group(1).split("|") if tok.strip()}
            check(
                iso_tokens == schema_iso,
                f"handoff.md isolationMode enum mismatch with tasks.schema.json: actual={sorted(iso_tokens)}, schema={sorted(schema_iso)}",
            )

        schema_ea = {"null" if v is None else v for v in task_props.get("escalationAxis", {}).get("enum", [])}
        m_ea = re.search(r"escalationAxis=<([^>]+)>", handoff_txt)
        check(bool(m_ea), "handoff.md missing escalationAxis=<...> in Handoff Meta")
        if m_ea:
            ea_tokens = [tok.strip() for tok in m_ea.group(1).split("|") if tok.strip()]
            check(
                "none" not in ea_tokens,
                "handoff.md forbids 'none' in escalationAxis=<...> (must match tasks.schema.json null)",
            )
            check(
                set(ea_tokens) == schema_ea,
                f"handoff.md escalationAxis enum mismatch with tasks.schema.json: actual={sorted(set(ea_tokens))}, schema={sorted(schema_ea)}",
            )

        el_prop = task_props.get("escalationLevel", {})
        exp_el_range = f"{el_prop.get('minimum')}..{el_prop.get('maximum')}"
        m_el = re.search(r"escalationLevel=<([^>]+)>", handoff_txt)
        check(bool(m_el), "handoff.md missing escalationLevel=<...> in Handoff Meta")
        if m_el:
            actual_el_range = m_el.group(1).strip()
            check(
                actual_el_range == exp_el_range,
                f"handoff.md escalationLevel range mismatch with tasks.schema.json: actual={actual_el_range!r}, schema={exp_el_range!r}",
            )

        schema_hg = set(defs.get("humanGate", {}).get("enum", []))
        m_sec5 = re.search(
            r"^## 5\. Blocker / Escalation / Human Gate Packet[^\n]*\n(.*?)(?=^## |^````|\Z)",
            handoff_txt,
            re.MULTILINE | re.DOTALL,
        )
        check(bool(m_sec5), "handoff.md missing Section 5 Blocker / Escalation / Human Gate Packet")
        if m_sec5:
            m_hg = re.search(r"^- Human Gate:\s*(.+)$", m_sec5.group(1), re.MULTILINE)
            check(bool(m_hg), "handoff.md Section 5 missing '- Human Gate:' line")
            if m_hg:
                hg_tokens = [t.strip() for t in re.findall(r"`([^`]+)`", m_hg.group(1))]
                hg_enum_tokens = {t for t in hg_tokens if t != "N/A (ESCALATE)"}
                check(
                    bool(hg_enum_tokens) and hg_enum_tokens.issubset(schema_hg),
                    f"handoff.md Section 5 Human Gate tokens must be non-empty subset of tasks.schema.json humanGate enum: actual={sorted(hg_enum_tokens)}, schema={sorted(schema_hg)}",
                )


# ------------------------------------------------------------------------------
# 7. BATS suites (zero legacy test_*.sh, LF/no-BOM, static set -e guards)
# ------------------------------------------------------------------------------
def check_bats_suites():
    legacy_bash = sorted(glob.glob(os.path.join(repo_root, "tests", "test_*.sh")))
    check(
        len(legacy_bash) == 0,
        f"legacy Bash test scripts must be removed: {[rel(p) for p in legacy_bash]}",
    )

    required_files = [
        "tests/run_bash.sh",
        "tests/lib/test_helpers.bash",
        "tests/core.bats",
        "tests/target_contract.bats",
        "tests/target_antigravity.bats",
        "tests/target_cursor.bats",
        "tests/target_claude.bats",
    ]
    for rpath in required_files:
        full = os.path.join(repo_root, rpath)
        check(os.path.isfile(full), f"missing required BATS suite file: {rpath}")
        if os.path.isfile(full):
            raw = read_bytes(full)
            check(not raw.startswith(b"\xef\xbb\xbf"), f"{rpath} must not have UTF-8 BOM")
            check(b"\r" not in raw, f"{rpath} must use LF-only line endings")

    bats_guard_files = sorted(
        set(
            glob.glob(os.path.join(repo_root, "tests", "*.bats"))
            + glob.glob(os.path.join(repo_root, "tests", "lib", "*.bash"))
        )
    )
    check(len(bats_guard_files) >= 6, f"expected >= 6 BATS/helper files, found {len(bats_guard_files)}")
    bang_grep_re = re.compile(r"(?:^|[;&|(\s])!\s+grep\b")
    unguarded_find_wc_re = re.compile(r"\bfind\b[^#\n]*\|\s*wc\s+-l\b")
    bare_short_circuit_re = re.compile(r"^(?:\[\[?|test\b|run\b)[^\n#]*(?:&&|\|\|)")
    sed_inplace_re = re.compile(r"(?:^|[;&|(\s])sed\s+-i\b")

    for fpath in bats_guard_files:
        rpath = rel(fpath)
        raw = read_bytes(fpath)
        check(not raw.startswith(b"\xef\xbb\xbf"), f"{rpath} must not have UTF-8 BOM")
        check(b"\r" not in raw, f"{rpath} must use LF-only line endings")
        text = raw.decode("utf-8")
        for lineno, line in enumerate(text.splitlines(), start=1):
            stripped = line.lstrip()
            if stripped.startswith("#"):
                continue
            check(
                not bang_grep_re.search(line),
                f"{rpath}:{lineno} forbids '! grep' (use assert_not_grep_file/assert_not_grep_text)",
            )
            check(
                not unguarded_find_wc_re.search(line),
                f"{rpath}:{lineno} forbids unguarded 'find ... | wc -l' (use count_find/assert_find_count)",
            )
            check(
                not bare_short_circuit_re.search(stripped),
                f"{rpath}:{lineno} forbids bare short-circuit assertion '[ ... ] &&' / '||' (split into one assertion per line or use explicit if)",
            )
            check(
                not sed_inplace_re.search(line),
                f"{rpath}:{lineno} forbids non-portable 'sed -i' (fails on macOS BSD sed; use python3 or tmpfile)",
            )

    target_bats_files = sorted(glob.glob(os.path.join(repo_root, "tests", "target_*.bats")))
    check(len(target_bats_files) >= 4, f"expected >= 4 tests/target_*.bats files, found {len(target_bats_files)}")
    for fpath in target_bats_files:
        rpath = rel(fpath)
        line_count = len(read_text(fpath).splitlines())
        check(
            line_count <= 350,
            f"{rpath} exceeds 350-line target suite cap ({line_count} lines; move shared core contracts to tests/core.bats)",
        )


# ------------------------------------------------------------------------------
# 8. Pester suites (zero legacy test_*.ps1, PS7 invariants, static guards)
# ------------------------------------------------------------------------------
def check_pester_suites():
    legacy_ps1 = sorted(glob.glob(os.path.join(repo_root, "tests", "test_*.ps1")))
    check(
        len(legacy_ps1) == 0,
        f"legacy PowerShell test scripts must be removed: {[rel(p) for p in legacy_ps1]}",
    )

    required_files = [
        "tests/run_pwsh.ps1",
        "tests/lib/test_helpers.ps1",
        "tests/Core.Tests.ps1",
        "tests/TargetContract.Tests.ps1",
        "tests/TargetAntigravity.Tests.ps1",
        "tests/TargetCursor.Tests.ps1",
        "tests/TargetClaude.Tests.ps1",
    ]
    for rpath in required_files:
        full = os.path.join(repo_root, rpath)
        check(os.path.isfile(full), f"missing required Pester suite file: {rpath}")

    pester_test_files = sorted(glob.glob(os.path.join(repo_root, "tests", "*.Tests.ps1")))
    check(len(pester_test_files) >= 5, f"expected >= 5 Pester *.Tests.ps1 files, found {len(pester_test_files)}")

    run_pwsh_path = os.path.join(repo_root, "tests", "run_pwsh.ps1")
    if os.path.isfile(run_pwsh_path):
        run_exit_true_re = re.compile(r"Run\.Exit\s*=\s*\$true\b", re.IGNORECASE)
        for lineno, line in enumerate(read_text(run_pwsh_path).splitlines(), start=1):
            stripped = line.lstrip()
            if stripped.startswith("#"):
                continue
            check(
                not run_exit_true_re.search(line),
                f"tests/run_pwsh.ps1:{lineno} forbids Run.Exit = $true (must keep $false so finally temp cleanup always runs)",
            )

    for fpath in pester_test_files:
        rpath = rel(fpath)
        text = read_text(fpath)
        check(
            text.startswith("#Requires -Version 7.0"),
            f"{rpath} must start with '#Requires -Version 7.0'",
        )
        check(
            bool(re.search(r"^\s*Describe\s+", text, re.MULTILINE)),
            f"{rpath} must contain at least one Pester Describe block",
        )
        check(
            bool(re.search(r"^\s*It\s+", text, re.MULTILINE)),
            f"{rpath} must contain at least one Pester It block",
        )

    target_pester_files = sorted(glob.glob(os.path.join(repo_root, "tests", "Target*.Tests.ps1")))
    check(len(target_pester_files) >= 3, f"expected >= 3 tests/Target*.Tests.ps1 files, found {len(target_pester_files)}")
    for fpath in target_pester_files:
        rpath = rel(fpath)
        line_count = len(read_text(fpath).splitlines())
        check(
            line_count <= 350,
            f"{rpath} exceeds 350-line target suite cap ({line_count} lines; move shared core contracts to tests/Core.Tests.ps1)",
        )


# ------------------------------------------------------------------------------
# 9. Provider templates (templates/<provider>/) thin-adapter invariants
# ------------------------------------------------------------------------------
FORBIDDEN_PROVIDER_SUBDIRS = {"agents", "commands", "presets", "rules", "skills"}
FORBIDDEN_PROVIDER_FILENAMES = {
    "SKILL.md",
    "principles.md",
    "3-principles.md",
    "model-routing.md",
    "roots.md",
    "clone-taste.md",
}
PROVIDER_MODEL_SLUG_RE = re.compile(
    r"\b(?:gemini-4|claude-(?:opus|sonnet|haiku|fable)|gpt-5|gpt-6|grok-4)\b",
    re.IGNORECASE,
)
LEGACY_V1_WORKFLOW_RE = re.compile(
    r"@(?:codebase-scout|impl-worker|verify-loop|test-writer|arch-reviewer|code-reviewer|cursor-worker)\b",
    re.IGNORECASE,
)


def check_provider_thin_adapters():
    templates_root = os.path.join(repo_root, "templates")
    check(os.path.isdir(templates_root), "missing templates/ directory")
    if not os.path.isdir(templates_root):
        return

    provider_dirs = sorted(
        entry
        for entry in os.listdir(templates_root)
        if entry != "generic" and os.path.isdir(os.path.join(templates_root, entry))
    )
    check("cursor" in provider_dirs, f"missing templates/cursor provider adapter (found {provider_dirs})")
    check("claude" in provider_dirs, f"missing templates/claude provider adapter (found {provider_dirs})")

    for provider in provider_dirs:
        p_root = os.path.join(templates_root, provider)
        for child in sorted(os.listdir(p_root)):
            child_path = os.path.join(p_root, child)
            if os.path.isdir(child_path):
                check(
                    child not in FORBIDDEN_PROVIDER_SUBDIRS,
                    f"templates/{provider}/{child}/ duplicates templates/generic/ SSOT (only thin provider adapters such as hooks/ are allowed)",
                )
        for dirpath, _dirnames, filenames in os.walk(p_root):
            for fname in sorted(filenames):
                fpath = os.path.join(dirpath, fname)
                rpath = rel(fpath)
                check(
                    fname not in FORBIDDEN_PROVIDER_FILENAMES,
                    f"duplicated SSOT asset {fname!r} forbidden under provider adapter: {rpath}",
                )
                try:
                    txt = read_text(fpath)
                except UnicodeDecodeError:
                    continue
                m_model = CONCRETE_MODEL_RE.search(txt) or PROVIDER_MODEL_SLUG_RE.search(txt)
                check(
                    not m_model,
                    f"concrete vendor model name ({m_model.group(0) if m_model else ''}) forbidden in provider adapter {rpath}",
                )
                m_v1 = LEGACY_V1_WORKFLOW_RE.search(txt)
                check(
                    not m_v1,
                    f"legacy v1 workflow reference ({m_v1.group(0) if m_v1 else ''}) forbidden in provider adapter {rpath}",
                )
                check(
                    not PERSONAL_LEAK_RE.search(txt),
                    f"personal/private setting leaked into provider adapter {rpath}",
                )

    cursor_hooks = os.path.join(templates_root, "cursor", "hooks")
    for expected_hook in ("guard-shell.sh", "guard-shell.ps1", "stop-backlog.sh", "stop-backlog.ps1", "pre-commit", "hooks.json"):
        hpath = os.path.join(cursor_hooks, expected_hook)
        check(
            os.path.isfile(hpath),
            f"missing thin Cursor hook adapter: templates/cursor/hooks/{expected_hook}",
        )
        if expected_hook.endswith(".sh") and os.path.isfile(hpath):
            check(os.access(hpath, os.X_OK), f"templates/cursor/hooks/{expected_hook} must be executable")

    claude_hooks = os.path.join(templates_root, "claude", "hooks")
    for expected_hook in ("guard-shell.sh", "guard-shell.ps1", "stop-backlog.sh", "stop-backlog.ps1", "settings.json"):
        hpath = os.path.join(claude_hooks, expected_hook)
        check(
            os.path.isfile(hpath),
            f"missing thin Claude Code hook adapter: templates/claude/hooks/{expected_hook}",
        )
        if expected_hook.endswith(".sh") and os.path.isfile(hpath):
            check(os.access(hpath, os.X_OK), f"templates/claude/hooks/{expected_hook} must be executable")


# ------------------------------------------------------------------------------
# 10. Cross-OS installer parity (targets, CLI options, AGENT_TRUNK_* env vars)
# ------------------------------------------------------------------------------
def check_cross_os_installer_parity():
    targets_dir = os.path.join(repo_root, "scripts/targets")
    targets_tsv = os.path.join(targets_dir, "targets.tsv")
    check(os.path.isfile(targets_tsv), "missing declarative target catalog: scripts/targets/targets.tsv")

    catalog_ids = []
    post_hook_targets = set()
    template_dirs = set()
    if os.path.isfile(targets_tsv):
        raw_tsv = read_bytes(targets_tsv)
        check(not raw_tsv.startswith(b"\xef\xbb\xbf"), "scripts/targets/targets.tsv must not have UTF-8 BOM")
        check(b"\r" not in raw_tsv, "scripts/targets/targets.tsv must use LF-only line endings")
        seen_ids = set()
        for lineno, line in enumerate(raw_tsv.decode("utf-8").splitlines(), start=1):
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            if line.startswith("id\tdisplay_name\t"):
                continue
            cols = line.split("\t")
            check(len(cols) == 10, f"scripts/targets/targets.tsv:{lineno} expected 10 columns, got {len(cols)}")
            if len(cols) != 10:
                continue
            tid, disp, cfg, sk, rmode, rpath, sp, sa, tdir, phook = cols
            check(
                bool(re.match(r"^[a-z][a-z0-9_-]*$", tid)) and tid != "all",
                f"scripts/targets/targets.tsv:{lineno} invalid id {tid!r}",
            )
            check(tid not in seen_ids, f"scripts/targets/targets.tsv:{lineno} duplicate id {tid!r}")
            seen_ids.add(tid)
            catalog_ids.append(tid)
            check(bool(disp.strip()), f"scripts/targets/targets.tsv:{lineno} empty display_name for {tid}")
            def _is_safe_rel(v: str) -> bool:
                return (
                    v not in ("", "-")
                    and not v.startswith("/")
                    and "\\" not in v
                    and ".." not in v.split("/")
                    and "." not in v.split("/")
                    and "" not in v.split("/")
                )
            cfg_ok = _is_safe_rel(cfg[5:]) if cfg.startswith("@xdg/") else (not cfg.startswith("@") and _is_safe_rel(cfg))
            check(cfg_ok, f"scripts/targets/targets.tsv:{lineno} invalid config_rel_dir {cfg!r}")
            check(_is_safe_rel(sk), f"scripts/targets/targets.tsv:{lineno} invalid skills_rel_dir {sk!r}")
            check(rmode in ("dir", "managed-file", "manual"), f"scripts/targets/targets.tsv:{lineno} invalid rules_mode {rmode!r}")
            if rmode == "manual":
                check(rpath == "-", f"scripts/targets/targets.tsv:{lineno} rules_mode=manual requires rules_rel_path='-'")
            else:
                check(_is_safe_rel(rpath), f"scripts/targets/targets.tsv:{lineno} invalid rules_rel_path {rpath!r}")
            check(sp in ("0", "1") and sa in ("0", "1"), f"scripts/targets/targets.tsv:{lineno} invalid boolean flag for {tid}")
            if tdir != "-":
                template_dirs.add(tdir)
                check(os.path.isdir(os.path.join(repo_root, "templates", tdir)),
                      f"scripts/targets/targets.tsv:{lineno} missing template_dir templates/{tdir}")
            if phook != "-":
                post_hook_targets.add(phook)

    check(len(catalog_ids) >= 3, f"expected >= 3 targets in scripts/targets/targets.tsv, found {catalog_ids}")

    sh_target_files = sorted(glob.glob(os.path.join(targets_dir, "*.sh")))
    ps1_target_files = sorted(glob.glob(os.path.join(targets_dir, "*.ps1")))
    sh_targets = {os.path.splitext(os.path.basename(p))[0] for p in sh_target_files}
    ps1_targets = {os.path.splitext(os.path.basename(p))[0] for p in ps1_target_files}

    check(
        sh_targets == ps1_targets,
        f"scripts/targets/*.sh vs *.ps1 mismatch: sh={sorted(sh_targets)}, ps1={sorted(ps1_targets)}",
    )
    check(
        sh_targets == post_hook_targets,
        f"scripts/targets/*.sh must match non-empty post_hook entries in targets.tsv: files={sorted(sh_targets)}, catalog={sorted(post_hook_targets)}",
    )
    for ph in sorted(post_hook_targets):
        sh_p = os.path.join(targets_dir, f"{ph}.sh")
        ps_p = os.path.join(targets_dir, f"{ph}.ps1")
        if os.path.isfile(sh_p):
            check(f"post_install_target_{ph}()" in read_text(sh_p), f"missing post_install_target_{ph}() in {rel(sh_p)}")
        if os.path.isfile(ps_p):
            check(f"function Invoke-TargetPostInstall-{ph}" in read_text(ps_p), f"missing function Invoke-TargetPostInstall-{ph} in {rel(ps_p)}")

    install_sh_path = os.path.join(repo_root, "install.sh")
    install_ps1_path = os.path.join(repo_root, "install.ps1")
    common_sh_path = os.path.join(repo_root, "scripts/lib/common.sh")
    common_ps1_path = os.path.join(repo_root, "scripts/lib/common.ps1")
    install_sh_txt = read_text(install_sh_path)
    install_ps1_txt = read_text(install_ps1_path)
    common_sh_txt = read_text(common_sh_path)
    common_ps1_txt = read_text(common_ps1_path)

    # 10a. Catalog-driven target resolution & dispatch (no hardcoded per-target dispatch)
    check("list_target_ids" in install_sh_txt, "install.sh must drive target parsing/menu from list_target_ids")
    check("deploy_target_spec" in install_sh_txt, "install.sh must dispatch targets via deploy_target_spec")
    check(
        "antigravity / cursor / claude / all" not in install_sh_txt,
        "install.sh must build --target error list dynamically from targets.tsv (no hardcoded target list)",
    )
    src_pos = install_sh_txt.find('source "$REPO_ROOT/scripts/lib/common.sh"')
    arg_pos = install_sh_txt.find('while [ "$#" -gt 0 ]; do')
    check(
        src_pos != -1 and arg_pos != -1 and src_pos < arg_pos,
        "install.sh must source scripts/lib/common.sh before CLI argument parsing",
    )
    check(
        not re.search(r"case\s+\"\$_target\"\s+in", install_sh_txt),
        "install.sh must not hardcode per-target case dispatch (use deploy_target_spec)",
    )
    check("Get-TargetIds" in install_ps1_txt, "install.ps1 must drive target parsing/menu from Get-TargetIds")
    check("Invoke-TargetSpecDeploy" in install_ps1_txt, "install.ps1 must dispatch targets via Invoke-TargetSpecDeploy")
    check(
        not re.search(r"\$tgt\s+-eq\s+'[a-z][a-z0-9_-]*'", install_ps1_txt),
        "install.ps1 must not hardcode per-target if/elseif dispatch (use Invoke-TargetSpecDeploy)",
    )

    # 10b. CLI option 1-to-1 parity: install.sh --<kebab> <-> install.ps1 -<Pascal>
    m_sh_opts = re.search(
        r"while\s+\[\s+\"\$#\"\s+-gt\s+0\s+\];\s+do\n(.*?)\ndone",
        install_sh_txt,
        re.DOTALL,
    )
    check(bool(m_sh_opts), "failed to locate CLI option parsing loop in install.sh")
    sh_kebab_opts = set()
    if m_sh_opts:
        for line in m_sh_opts.group(1).splitlines():
            m_case = re.match(r"^\s*([^#\n]+?)\)", line)
            if not m_case:
                continue
            for arm in m_case.group(1).split("|"):
                arm = arm.strip()
                m_opt = re.match(r"^--([a-z0-9-]+)(?:=\*)?$", arm)
                if m_opt:
                    sh_kebab_opts.add(m_opt.group(1))

    m_ps1_param = re.search(
        r"\[CmdletBinding\(\)\]\s*param\s*\((.*?)\r?\n\)",
        install_ps1_txt,
        re.DOTALL,
    )
    check(bool(m_ps1_param), "failed to locate top-level param(...) block in install.ps1")
    ps1_params = set()
    if m_ps1_param:
        for pname in re.findall(r"\$([A-Z][A-Za-z0-9]*)", m_ps1_param.group(1)):
            ps1_params.add(pname)

    def kebab_to_pascal(name):
        return "".join(part.capitalize() for part in name.split("-"))

    sh_as_pascal = {kebab_to_pascal(o) for o in sh_kebab_opts}
    check(len(sh_kebab_opts) >= 12, f"expected >= 12 CLI options in install.sh, found {sorted(sh_kebab_opts)}")
    check(
        sh_as_pascal == ps1_params,
        f"CLI option parity mismatch between install.sh (--<kebab> -> Pascal) and install.ps1 (-<Pascal>): "
        f"only_in_sh={sorted(sh_as_pascal - ps1_params)}, only_in_ps1={sorted(ps1_params - sh_as_pascal)}",
    )

    # 10c. AGENT_TRUNK_* environment variable parity across Bash and PowerShell 7 installer/core/targets
    env_re = re.compile(r"\bAGENT_TRUNK_[A-Z0-9_]+\b")
    test_runner_envs = {"AGENT_TRUNK_TEST_TOOLS_DIR"}

    sh_install_envs = set(env_re.findall(install_sh_txt))
    ps1_install_envs = set(env_re.findall(install_ps1_txt))
    check(
        sh_install_envs == ps1_install_envs,
        f"AGENT_TRUNK_* env var mismatch between install.sh and install.ps1: "
        f"only_in_sh={sorted(sh_install_envs - ps1_install_envs)}, only_in_ps1={sorted(ps1_install_envs - sh_install_envs)}",
    )

    sh_all_envs = set(env_re.findall(install_sh_txt)) | set(env_re.findall(common_sh_txt))
    for tp in sh_target_files:
        sh_all_envs |= set(env_re.findall(read_text(tp)))
    ps1_all_envs = set(env_re.findall(install_ps1_txt)) | set(env_re.findall(common_ps1_txt))
    for tp in ps1_target_files:
        ps1_all_envs |= set(env_re.findall(read_text(tp)))

    sh_runtime_envs = sh_all_envs - test_runner_envs
    ps1_runtime_envs = ps1_all_envs - test_runner_envs
    check(
        sh_runtime_envs == ps1_runtime_envs,
        f"AGENT_TRUNK_* runtime env var mismatch across sh vs ps1 installer/core/targets: "
        f"only_in_sh={sorted(sh_runtime_envs - ps1_runtime_envs)}, only_in_ps1={sorted(ps1_runtime_envs - sh_runtime_envs)}",
    )
    required_runtime_envs = {
        "AGENT_TRUNK_HOME",
        "AGENT_TRUNK_EXTRA_DIR",
        "AGENT_TRUNK_PRESET",
        "AGENT_TRUNK_BUDGET_PROFILE",
        "AGENT_TRUNK_BACKLOG_THRESHOLD",
        "AGENT_TRUNK_BACKLOG_AUTO_TRIGGER",
    }
    check(
        required_runtime_envs.issubset(sh_runtime_envs),
        f"missing required AGENT_TRUNK_* env vars: {sorted(required_runtime_envs - sh_runtime_envs)}",
    )

    # 10d. Anti-regression guards: no antigravity-hardcoded state loading, .gemini/config/.generated, or un-namespaced TARGET_CATALOG_PATH
    for label, txt in (("install.sh", install_sh_txt), ("scripts/lib/common.sh", common_sh_txt)):
        check(
            "load_antigravity_saved_state" not in txt,
            f"deprecated load_antigravity_saved_state forbidden in {label}",
        )
        check(
            'target_is_selected "antigravity"' not in txt,
            f'hardcoded target_is_selected "antigravity" forbidden in {label} (use target capability helper)',
        )
        check(
            ".gemini/config/.generated" not in txt,
            f"legacy .gemini/config/.generated path forbidden in {label} (use common home generated/rules/)",
        )
        check(
            "TARGET_CATALOG_PATH" not in txt,
            f"un-namespaced TARGET_CATALOG_PATH env var forbidden in {label}",
        )
    for label, txt in (("install.ps1", install_ps1_txt), ("scripts/lib/common.ps1", common_ps1_txt)):
        check(
            "Get-AntigravitySavedState" not in txt,
            f"deprecated Get-AntigravitySavedState forbidden in {label}",
        )
        check(
            not re.search(r"\$SelectedTargets\s+-contains\s+'antigravity'", txt),
            f"hardcoded $SelectedTargets -contains 'antigravity' forbidden in {label} (use Test-AnyTargetSupportsManagedRules)",
        )
        check(
            ".generated" not in txt,
            f"legacy .generated path forbidden in {label} (use common home generated/rules/)",
        )
        check(
            "TARGET_CATALOG_PATH" not in txt,
            f"un-namespaced TARGET_CATALOG_PATH env var forbidden in {label}",
        )


# ------------------------------------------------------------------------------
# 11. Host interoperability SSOT & multi-cloud bootstrap consistency
# ------------------------------------------------------------------------------
def check_host_interop_and_cloud_bootstrap():
    targets_tsv = os.path.join(repo_root, "scripts/targets/targets.tsv")
    target_ids = []
    if os.path.isfile(targets_tsv):
        for line in read_text(targets_tsv).splitlines():
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            if line.startswith("id\tdisplay_name\t"):
                continue
            cols = line.split("\t")
            if cols and cols[0].strip():
                target_ids.append(cols[0].strip())

    host_interop_path = os.path.join(repo_root, "docs/host-interop.md")
    check(os.path.isfile(host_interop_path), "missing docs/host-interop.md")
    if os.path.isfile(host_interop_path):
        hi_txt = read_text(host_interop_path)
        hi_lines = len(hi_txt.splitlines())
        check(
            hi_lines <= HOST_INTEROP_DOC_LINE_CAP,
            f"docs/host-interop.md exceeds line-count budget ({hi_lines} > {HOST_INTEROP_DOC_LINE_CAP} lines)",
        )
        for tid in target_ids:
            check(
                bool(re.search(rf"^\|\s*`{re.escape(tid)}`\s*\|", hi_txt, re.MULTILINE)),
                f"docs/host-interop.md missing target matrix row for targets.tsv ID `{tid}`",
            )
        m_model = CONCRETE_MODEL_RE.search(hi_txt)
        check(
            not m_model,
            f"concrete vendor model name ({m_model.group(0) if m_model else ''}) forbidden in docs/host-interop.md",
        )
        m_pipe = CLI_PIPE_RE.search(hi_txt)
        check(
            not m_pipe,
            f"deprecated cross-vendor CLI pipe command ({m_pipe.group(0) if m_pipe else ''}) forbidden in docs/host-interop.md",
        )
        m_tier_lines = TIER_LINE_THRESHOLD_RE.search(hi_txt)
        check(
            not m_tier_lines,
            f"audit-tier line threshold ({m_tier_lines.group(0) if m_tier_lines else ''}) must live solely in templates/generic/rules/model-routing.md (found in docs/host-interop.md)",
        )
        m_legacy_roots = LEGACY_ROOTS_NAME_RE.search(hi_txt)
        check(
            not m_legacy_roots,
            f"legacy name ({m_legacy_roots.group(0) if m_legacy_roots else ''}) must be migrated to roots.md / grow-roots in docs/host-interop.md",
        )
        m_legacy_harness = LEGACY_HARNESS_NAME_RE.search(hi_txt)
        check(
            not m_legacy_harness,
            f"legacy skill name ({m_legacy_harness.group(0) if m_legacy_harness else ''}) must be migrated to till-repo in docs/host-interop.md",
        )

    for env_rel in (".agents/environment.json", ".cursor/environment.json"):
        env_path = os.path.join(repo_root, env_rel)
        check(os.path.isfile(env_path), f"missing {env_rel}")
        if os.path.isfile(env_path):
            try:
                env_obj = json.loads(read_text(env_path))
            except Exception as exc:
                check(False, f"{env_rel} invalid UTF-8/JSON: {exc}")
                env_obj = None
            if env_obj is not None:
                check(isinstance(env_obj, dict), f"{env_rel} root must be a JSON object")
                if isinstance(env_obj, dict):
                    check(
                        env_obj.get("install") == "bash .agents/install.sh",
                        f'{env_rel} must set "install": "bash .agents/install.sh" (got {env_obj.get("install")!r})',
                    )

    claude_settings_path = os.path.join(repo_root, ".claude/settings.json")
    check(os.path.isfile(claude_settings_path), "missing .claude/settings.json")
    if os.path.isfile(claude_settings_path):
        try:
            cs_obj = json.loads(read_text(claude_settings_path))
        except Exception as exc:
            check(False, f".claude/settings.json invalid UTF-8/JSON: {exc}")
            cs_obj = None
        if cs_obj is not None:
            check(isinstance(cs_obj, dict), ".claude/settings.json root must be a JSON object")
            hooks_obj = cs_obj.get("hooks") if isinstance(cs_obj, dict) else None
            session_start = hooks_obj.get("SessionStart") if isinstance(hooks_obj, dict) else None
            check(
                isinstance(session_start, list) and len(session_start) >= 1,
                ".claude/settings.json must define non-empty hooks.SessionStart list",
            )
            found_remote_bootstrap = False
            if isinstance(session_start, list):
                for entry in session_start:
                    if not isinstance(entry, dict):
                        continue
                    inner_hooks = entry.get("hooks")
                    if not isinstance(inner_hooks, list):
                        continue
                    for hook in inner_hooks:
                        if not isinstance(hook, dict):
                            continue
                        if hook.get("type") != "command":
                            continue
                        cmd = hook.get("command")
                        if (
                            isinstance(cmd, str)
                            and "CLAUDE_CODE_REMOTE" in cmd
                            and ".agents/install.sh" in cmd
                        ):
                            found_remote_bootstrap = True
            check(
                found_remote_bootstrap,
                ".claude/settings.json hooks.SessionStart must include a command hook gated on CLAUDE_CODE_REMOTE invoking .agents/install.sh",
            )

    cloud_install_path = os.path.join(repo_root, ".agents/install.sh")
    check(os.path.isfile(cloud_install_path), "missing .agents/install.sh")
    if os.path.isfile(cloud_install_path):
        check(
            os.access(cloud_install_path, os.X_OK),
            ".agents/install.sh must be executable",
        )
        ci_txt = read_text(cloud_install_path)
        check(
            bool(
                re.search(
                    r"\$\{AGENT_TRUNK_CLOUD_TARGETS:-antigravity,claude,cursor\}",
                    ci_txt,
                )
            ),
            ".agents/install.sh must define default antigravity,claude,cursor via AGENT_TRUNK_CLOUD_TARGETS",
        )
        check(
            "antigravity,claude,cursor,codex" not in ci_txt,
            ".agents/install.sh must not include codex in default AGENT_TRUNK_CLOUD_TARGETS alongside --also-link-skills ~/.agents/skills",
        )
        check(
            "--also-link-skills" in ci_txt,
            ".agents/install.sh must pass --also-link-skills",
        )
        check(
            bool(re.search(r"\b_parse_target_value\b", ci_txt)),
            ".agents/install.sh must validate/resolve targets via shared _parse_target_value from scripts/lib/common.sh",
        )
        check(
            "resolve_cloud_target_ids" not in ci_txt,
            ".agents/install.sh must not define a duplicate resolve_cloud_target_ids parser (use _parse_target_value SSOT)",
        )
        common_sh_path = os.path.join(repo_root, "scripts/lib/common.sh")
        if os.path.isfile(common_sh_path):
            check(
                "_parse_target_value()" in read_text(common_sh_path),
                "scripts/lib/common.sh must define shared _parse_target_value()",
            )


run_section("1. AGENTS.md <= 40 lines", check_agents_md)
run_section("2. AUDIT.md byte-identical sync & protocol", check_audit_md)
run_section("3. templates/generic/ neutrality & structure", check_generic_templates)
run_section("4. scripts/lib/*-release.json schema & zero hardcoded 64-hex SHA-256", check_release_manifests_and_sha)
run_section("5. All *.ps1 PowerShell 7 invariants", check_ps1_invariants)
run_section("6. Catalog SSOT (7 presets), skills (9), docs inventory, & tasks.schema.json/handoff parity", check_presets_docs_and_schema)
run_section("7. BATS suites (no legacy test_*.sh, LF/no-BOM, static guards)", check_bats_suites)
run_section("8. Pester suites (no legacy test_*.ps1, PS7 invariants, static guards)", check_pester_suites)
run_section("9. Provider templates (templates/<provider>/) thin-adapter invariants", check_provider_thin_adapters)
run_section("10. Cross-OS installer parity (targets, CLI options, AGENT_TRUNK_* env vars)", check_cross_os_installer_parity)
run_section("11. Host interoperability SSOT & multi-cloud bootstrap consistency", check_host_interop_and_cloud_bootstrap)

if failures:
    print("\nDrift sensor failures:", file=sys.stderr)
    for msg in failures:
        print(f"  - {msg}", file=sys.stderr)
    sys.exit(1)

print("=== ALL DRIFT SENSOR CHECKS PASSED ===")
PY
