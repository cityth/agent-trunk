#!/usr/bin/env bash
# Single-entry PR drift sensor for agent-trunk (Gardener Model Layer 1).
# Enforces structural, neutrality, release-SSOT, PowerShell 7, skill,
# docs inventory, BATS suites, and Pester suites in one fast pass.
# Threat Model: Static repository PR drift sensor catching structural, neutrality,
#   release-manifest, PS7 encoding, prompt-budget, and contract-sync regressions in agent-trunk.
# Non-Goals: Not a runtime execution test, semantic proof, or security sandbox; true runtime
#   behavior and OS/host isolation live in BATS/Pester suites and the host/CI sandbox.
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
        check(
            "Silent Polar Star / architecture drift" in audit_text,
            "AUDIT.md Criterion 1 must include optional Polar Star / architecture drift check",
        )
        check(
            "Unfulfilled Stage 1 `Goal` or settled design decisions" in audit_text,
            "AUDIT.md Criterion 1 must check Stage 1 Goal and settled design decisions",
        )
        check(
            "When Gate 2a (`consistency-audit.md`) ran beforehand" in audit_text,
            "AUDIT.md protocol must document Gate 2a handoff and standalone usage",
        )
        check(
            "output boundary on both success and error-reporting paths" in audit_text,
            "AUDIT.md Criterion 2 must require output-boundary sanitization on both success and error-reporting paths",
        )
        check(
            "timestamp/journal watermark continuity" in audit_text,
            "AUDIT.md Criterion 3 must check migration squash watermark continuity and no-op skip",
        )
        check(
            r"RFC 3986 schemes and full authority-bounded userinfo (`[^\s/?#]+@`)" in audit_text,
            "AUDIT.md Criterion 3 must require RFC 3986 scheme-agnostic authority-bounded URL credential scrubbing",
        )
        check(
            "coexists with a legacy fallback table" in audit_text,
            "AUDIT.md Criterion 5 must check dual-table / legacy-fallback invalidation",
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
                # Tier 2 same-vendor audits must pin the top-tier model explicitly; implicit
                # `inherit` can resolve to an orchestrator executor or env-default lighter model.
                ("Tier 2 same-vendor pinned heavy", r"Tier 2: `heavy` pinned explicitly per invocation"),
                ("never executor/env-default auditor", r"never an executor or env-default model"),
                ("no silent Tier 2 downgrade", r"instead of silently downgrading"),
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
        "evolve-trunk",
        "grow-roots",
        "lamp",
        "till-repo",
    ]
)
REMOVED_SWARM_SKILLS = ("commander", "investigator", "implementer", "auditor", "consistency")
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
REMOVED_SWARM_ARTIFACT_RE = re.compile(r"tasks\.schema\.json|swarm-routing\.md|handoff\.md")
STALE_DIAGRAM_SWARM_RE = re.compile(r"Landscaper|9 Orchard Skills|5 Landscaper seats|tasks\.json", re.IGNORECASE)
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
    "principles.md": 55,
    "model-routing.md": 55,
    "roots.md": 80,
}
DEFAULT_RULE_LINE_CAP = 120
RULE_CHAR_CAPS = {
    "principles.md": 6200,
    "model-routing.md": 6000,
    "roots.md": 3500,
}
DEFAULT_RULE_CHAR_CAP = 12000
STAGE1_INTEROP_LINE_CAP = 110
CONSISTENCY_AUDIT_LINE_CAP = 75
HOST_INTEROP_DOC_LINE_CAP = 160
CONCRETE_HOST_NAME_RE = re.compile(
    r"\b(?:antigravity|cursor|claude|codex|opencode|copilot|gemini|qwen|kimi|kiro)\b",
    re.IGNORECASE,
)
VENDOR_SLASH_CMD_RE = re.compile(
    r"(?:/grill-me|/split-to-prs|/fleet|/teamwork|\brubber-duck\b)",
    re.IGNORECASE,
)
SKILL_LINE_CAPS = {
    "lamp": 135,
    "till-repo": 100,
    "grow-roots": 100,
    "evolve-trunk": 110,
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
            "4 Skills",
            "evolution/backlog.md",
            "post-process",
            "lamp/references/stage1-interop.md",
            "Default `lamp` Entry",
            "Turn-Yield Gate",
            "end your turn and wait for confirmation",
            "opt-in `<repo>/.agents/evolution/backlog.md` if present",
            "consistency-audit.md",
            "Threat Model & Non-Goals",
            "cannot close statically",
        ):
            check(needle in ptxt, f"missing {needle!r} in {rel(principles_path)}")
        for stale in ("`Single` [default]", "commander/references/swarm-routing.md", "9 Skills"):
            check(
                stale not in ptxt,
                f"stale {stale!r} must not remain in {rel(principles_path)}",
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
        for stale in ("`Single` is the `economy` default", "commander/references/swarm-routing.md"):
            check(
                stale not in rtxt,
                f"stale {stale!r} must not remain in {rel(routing_path)}",
            )
        for needle in (
            "# Model Routing Constitution",
            "## Four Authority Invariants",
            "Board-External Sealed Context",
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
                ("Tier 1 same-vendor light/flash fallback", r"Tier 1[^\n]*`light`\s*/\s*`flash`"),
                ("Tier 2 same-vendor pinned heavy", r"Tier 2[^\n]*Pin `heavy` explicitly per invocation"),
                ("Sealed Backend actual model + effort", r"`Sealed Backend` \(actual model \+ effort\)"),
                ("no silent Tier 2 downgrade", r"Tier 2[^\n]*instead of silently downgrading"),
                ("Tier 0 row", r"Tier 0"),
                ("Tier 1 row", r"Tier 1"),
                ("Tier 2 row", r"Tier 2"),
                ("Conditional Gate 2a pre-gate policy", r"Conditional Gate 2a[^\n]*consistency-audit\.md"),
                ("Gate 2a standalone medium-pin absence recording", r"standalone `medium` pin[^\n]*`Sealed Backend`"),
                ("R2+ Delta Re-check policy", r"Delta Re-check"),
                ("R2+ Full Re-audit policy", r"Full Re-audit"),
                ("R2+ minimal-fix brake", r"Minimal-Fix Brake"),
                ("R2+ no unrequested defensive blacklists/hardening", r"never add unrequested defensive blacklists"),
            ):
                check(
                    bool(re.search(pat, risk_sec, re.IGNORECASE)),
                    f"missing {label} in External Audit Risk Tiers of {rel(routing_path)}",
                )
            check(
                not re.search(r"`inherit`\s*/\s*`heavy`", risk_sec),
                f"stale Tier 2 `inherit` / `heavy` fallback must not remain in {rel(routing_path)}",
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
        for removed in REMOVED_SWARM_SKILLS:
            check(
                not os.path.exists(os.path.join(skills_dir, removed)),
                f"removed v0.2 Swarm role skill must not exist in templates/generic/skills: {removed}",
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

        lamp_md = os.path.join(skills_dir, "lamp", "SKILL.md")
        if os.path.isfile(lamp_md):
            txt = read_text(lamp_md)
            for needle in (
                "Stage 1",
                "Stage 2",
                "Execution Brief",
                "Contract-only",
                "PR Split Gate",
                "human gate `decide`",
                "only PR 1's scope",
                "1-line `Proof`",
                "structured verdict-only",
                "restate the Goal in your own words",
                "measure the blast radius",
                "modified + planned net-new",
                "outside any shared host `/swarm` message board",
                "- External Audit Tier:",
                "- Sealed Backend:",
                "Delta Re-check",
                "Full Re-audit",
                "No Mid-Run Human Bottleneck",
                "Progress Heartbeat",
                "Todo (N items)",
                "[Progress k/N]",
                "RTK",
                "--tee",
                "evolution/backlog.md",
                "## [YYYY-MM-DD]",
                "stop-backlog.{sh,ps1}",
                "post-process",
                "references/stage1-interop.md",
                "Host-Native Question Protocol",
                "Auto Deep Interview",
                "- Execution Topology:",
                "multi-turn loop to convergence",
                "polar-star.md",
                ".agents/evolution/backlog.md",
                "reviewCadence",
                "AGENT_TRUNK_REVIEW_CADENCE",
                "1 question per turn",
                "Bidirectional UI Command Handoff",
                "External Skill Chaining",
                "Testing Discipline",
                "existing suite only",
                "invoke BEFORE editing files",
                "Turn-Yield Gate",
                "end your turn to wait for user confirmation",
                "Opt-In Repo Backlog (Cloud-Safe SSOT)",
                "without double-counting",
                "ephemeral on cloud VMs",
                "references/consistency-audit.md",
                "Gate 2a — Conditional Goal & Consistency Pre-Gate",
                "Gate 2b — Sealed Independent Audit",
                "Goal & Consistency Pre-Gate (Gate 2a):",
                "Threat Model",
                "Non-Goals",
                "Minimal-Fix Brake",
                # PR Split Gate contract: theme triggers stay splits, size is a 3-option decision,
                # mechanical exclusions must be disclosed, and parallel needs a parent-fixed contract.
                "Theme Triggers (split stays default)",
                "Size Signal (3-option decision, not a hard cap)",
                "single PR + host-native parallel workstreams",
                "lists their count and reason",
                "subagent availability alone never waives it",
                "passes its scoped `check` before handing back",
                "`heavy` pinned explicitly per invocation",
                "actual model + reasoning effort",
                "record that limitation instead of silently downgrading",
            ):
                check(needle in txt, f"missing {needle!r} in {rel(lamp_md)}")
            for stale in (
                "commander/references/swarm-routing.md",
                "tasks.schema.json",
                "handoff.md",
                "Single (default)",
                "heavy net-new",
                "single-PR comparison only when warranted",
                "**Tier 2**: `inherit` / `heavy`",
            ):
                check(
                    stale not in txt,
                    f"stale {stale!r} must not remain in {rel(lamp_md)}",
                )

        grow_roots_md = os.path.join(skills_dir, "grow-roots", "SKILL.md")
        if os.path.isfile(grow_roots_md):
            gr_txt = read_text(grow_roots_md)
            for needle in (
                "exact 8 sections",
                "`## Testing Discipline`",
                ".agents/rules/roots.md",
                "Evidence-Backed Single Approval Gate",
                "Never auto-create `.agents/rules/roots.md` without approval",
                "roots.proposed.md",
                "scope overrides",
            ):
                check(needle in gr_txt, f"missing {needle!r} in {rel(grow_roots_md)}")
            for label, pat in (
                (
                    "gravity scoping order (project -> private)",
                    r"project`?\s*->\s*`?private`?",
                ),
                (
                    "no --extra-dir fallback into public",
                    r"never fall back to `?public`?",
                ),
            ):
                check(
                    bool(re.search(pat, gr_txt, re.IGNORECASE)),
                    f"missing {label} in {rel(grow_roots_md)}",
                )
            m_gr_proj = re.search(r"^\|\s*\d+\s*\|\s*project\s*\|", gr_txt, re.MULTILINE)
            m_gr_priv = re.search(r"^\|\s*\d+\s*\|\s*private\s*\|", gr_txt, re.MULTILINE)
            check(
                bool(m_gr_proj and m_gr_priv) and m_gr_proj.start() < m_gr_priv.start(),
                f"unified numbered proposal table must list project -> private rows in order in {rel(grow_roots_md)}",
            )
            check(
                not re.search(
                    r"baseGenericDir|<baseRepo>/templates/generic/rules/roots\.md|~/agent-trunk/templates/generic/rules/roots\.md",
                    gr_txt,
                ),
                f"legacy public roots.md fallback when --extra-dir is absent must not remain in {rel(grow_roots_md)}",
            )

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
                "## Auto Deep Interview Protocol (Vendor-Agnostic)",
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
                "Auto Deep Interview (multi-turn)",
                "Polar Star & Architecture-Expansion Check",
                "Execution Topology",
                "Interactive Loop Completion",
                "without vendor lock-in",
                "Trunk Invariants Remain Non-Negotiable",
                "end the turn to wait for user confirmation",
                "consistency-audit.md",
            ):
                check(
                    needle in si_txt,
                    f"missing {needle!r} in {rel(stage1_interop_path)}",
                )

        consistency_audit_path = os.path.join(
            skills_dir, "lamp", "references", "consistency-audit.md"
        )
        check(
            os.path.isfile(consistency_audit_path),
            f"missing {rel(consistency_audit_path)}",
        )
        if os.path.isfile(consistency_audit_path):
            ca_txt = read_text(consistency_audit_path)
            ca_lines = len(ca_txt.splitlines())
            check(
                ca_lines <= CONSISTENCY_AUDIT_LINE_CAP,
                f"{rel(consistency_audit_path)} exceeds line-count budget ({ca_lines} > {CONSISTENCY_AUDIT_LINE_CAP} lines)",
            )
            for h2 in (
                "## Conditional Trigger & R2+ Skip Rules",
                "## Strict Rules",
                "## Audit Lenses (Focus strictly on these 2 areas)",
                "## Input Handoff",
                "## Output Format (Strict)",
            ):
                check(
                    bool(re.search(rf"^{re.escape(h2)}$", ca_txt, re.MULTILINE)),
                    f"missing {h2!r} in {rel(consistency_audit_path)}",
                )
            for needle in (
                "CONSISTENT",
                "Two-Quote Contradiction Proof",
                "Source A",
                "Source B",
                "MUST NOT Do Local Bug / Style Deep-Dives",
                "Stage 1 Goal & Design Fidelity",
                "Outside-`scope` Cross-Cutting Consistency",
                "standalone `medium` pin",
                "Sealed Backend",
            ):
                check(
                    needle in ca_txt,
                    f"missing {needle!r} in {rel(consistency_audit_path)}",
                )

        evolve_md = os.path.join(skills_dir, "evolve-trunk", "SKILL.md")
        if os.path.isfile(evolve_md):
            evo_txt = read_text(evolve_md)
            for needle in (
                "evolution/backlog.md",
                ".agents/evolution/backlog.md",
                "polar-star.md",
                "reviewCadence",
                "Whole-repo Polar Star & architecture drift",
                "## [YYYY-MM-DD]",
                "stop-backlog.{sh,ps1}",
                "Backlog Consumption Rule",
                "post-process",
                "trunk-evolution.proposed.md",
                "Approval-Time Apply Flow",
                "re-verify the Public Bar",
                "missing optional governance anchors",
                "never auto-create without approval",
                "Gate 2a -> Gate 2b",
                "zero-exemption 2D",
                "zero grandfathered exemptions",
                "Threat Model / Explicit Non-Goals / True Runtime Boundary",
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

        till_repo_md = os.path.join(skills_dir, "till-repo", "SKILL.md")
        if os.path.isfile(till_repo_md):
            tr_txt = read_text(till_repo_md)
            for needle in (
                "zero-exemption 2D entropy & boundary ratchet",
                "zero grandfathered exemptions",
                "comment-trivia",
                "Threat Model / Explicit Non-Goals / True Runtime Boundary",
                "reverse imports",
            ):
                check(needle in tr_txt, f"missing {needle!r} in {rel(till_repo_md)}")

    for core_hook in ("stop-backlog.sh", "stop-backlog.ps1"):
        hook_full = os.path.join(repo_root, "templates/generic/hooks", core_hook)
        check(os.path.isfile(hook_full), f"missing shared Stop hook core: templates/generic/hooks/{core_hook}")
        if core_hook.endswith(".sh") and os.path.isfile(hook_full):
            check(os.access(hook_full, os.X_OK), f"templates/generic/hooks/{core_hook} must be executable")
        if os.path.isfile(hook_full):
            hook_txt = read_text(hook_full)
            for needle in ("AGENT_TRUNK_REVIEW_CADENCE", "reviewCadence", "--first-parent", ".agents/rules"):
                check(needle in hook_txt, f"missing {needle!r} in templates/generic/hooks/{core_hook}")
            if core_hook.endswith(".ps1"):
                for enc_needle in (
                    "StandardOutputEncoding = [System.Text.Encoding]::UTF8",
                    "StandardErrorEncoding = [System.Text.Encoding]::UTF8",
                ):
                    check(enc_needle in hook_txt, f"missing {enc_needle!r} in templates/generic/hooks/{core_hook}")

    for sensor_rel in (
        "templates/generic/hooks/guard-shell.sh",
        "templates/generic/hooks/guard-shell.ps1",
        "scripts/check-drift.sh",
    ):
        sensor_full = os.path.join(repo_root, sensor_rel)
        check(os.path.isfile(sensor_full), f"missing sensor/guard file: {sensor_rel}")
        if os.path.isfile(sensor_full):
            header_txt = "\n".join(read_text(sensor_full).splitlines()[:25])
            for g_needle in ("# Threat Model:", "# Non-Goals:"):
                check(g_needle in header_txt, f"missing {g_needle!r} in header of {sensor_rel}")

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
            m_host = CONCRETE_HOST_NAME_RE.search(txt)
            check(
                not m_host,
                f"concrete host/editor name ({m_host.group(0) if m_host else ''}) forbidden in {rpath}",
            )
            m_vcmd = VENDOR_SLASH_CMD_RE.search(txt)
            check(
                not m_vcmd,
                f"vendor-specific command ({m_vcmd.group(0) if m_vcmd else ''}) forbidden in {rpath}",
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
            ):
                check(
                    not PERSONAL_LEAK_RE.search(txt),
                    f"personal/private setting leaked into {rpath}",
                )
            m_model = CONCRETE_MODEL_RE.search(txt)
            check(
                not m_model,
                f"concrete vendor model name ({m_model.group(0) if m_model else ''}) leaked into {rpath}",
            )
            check(
                "model-map.md" not in txt,
                f"removed v0.2 model-map.md reference forbidden in {rpath}",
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
            m_removed_swarm = REMOVED_SWARM_ARTIFACT_RE.search(txt)
            check(
                not m_removed_swarm,
                f"removed v0.2 Swarm artifact reference ({m_removed_swarm.group(0) if m_removed_swarm else ''}) forbidden in {rpath}",
            )
            if rpath == "templates/generic/AGENTS.md":
                for stale_tmpl in ("commander", "tasks.json", "budget profiles"):
                    check(
                        stale_tmpl not in txt,
                        f"removed v0.2 reference ({stale_tmpl}) forbidden in {rpath}",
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
        m_audit_host = CONCRETE_HOST_NAME_RE.search(audit_txt)
        check(
            not m_audit_host,
            f"concrete host/editor name ({m_audit_host.group(0) if m_audit_host else ''}) forbidden in AUDIT.md",
        )
        m_audit_vcmd = VENDOR_SLASH_CMD_RE.search(audit_txt)
        check(
            not m_audit_vcmd,
            f"vendor-specific command ({m_audit_vcmd.group(0) if m_audit_vcmd else ''}) forbidden in AUDIT.md",
        )
        check(
            "model-map.md" not in audit_txt,
            "removed v0.2 model-map.md reference forbidden in AUDIT.md",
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
# 6. Config invariants, Public Skills (4), & Docs inventory
# ------------------------------------------------------------------------------
def check_docs_and_config_invariants():
    presets_dir = os.path.join(repo_root, "templates/generic/presets")
    check(
        not os.path.exists(presets_dir),
        "removed v0.2 templates/generic/presets directory must not exist (host-default + optional auditModel only)",
    )

    # Trunk / config separation anti-regression sensors
    common_sh_txt = read_text(os.path.join(repo_root, "scripts/lib/common.sh"))
    common_ps1_txt = read_text(os.path.join(repo_root, "scripts/lib/common.ps1"))
    routing_txt_sep = read_text(os.path.join(repo_root, "templates/generic/rules/model-routing.md"))
    for removed_sh_fn in ("render_custom_preset_md", "render_catalog_preset_md", "normalize_budget_profile", "resolve_budget_profile"):
        check(
            removed_sh_fn not in common_sh_txt,
            f"scripts/lib/common.sh must not reintroduce removed {removed_sh_fn}",
        )
    for removed_ps_fn in ("Render-ModelPresetWithOverrides", "Render-CatalogPresetMarkdown", "ConvertTo-NormalizedBudgetProfile", "Resolve-BudgetProfile"):
        check(
            removed_ps_fn not in common_ps1_txt,
            f"scripts/lib/common.ps1 must not reintroduce removed {removed_ps_fn}",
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
        "auditModel" in routing_txt_sep and "host-default" in routing_txt_sep,
        "templates/generic/rules/model-routing.md must reference auditModel and host-default",
    )
    check(
        "generated/rules/model-preset.md" not in routing_txt_sep and "model-map.md" not in routing_txt_sep,
        "templates/generic/rules/model-routing.md must not reference legacy model-preset.md or model-map.md",
    )

    # Docs inventory cross-check (all 4 languages)
    readme_files = ("README.md", "README.ja.md", "README.zh-CN.md", "README.zh-TW.md")
    readmes = {}
    for rname in readme_files:
        rpath = os.path.join(repo_root, rname)
        check(os.path.isfile(rpath), f"missing {rname}")
        readmes[rname] = read_text(rpath) if os.path.isfile(rpath) else ""
    principles_md = read_text(os.path.join(repo_root, "templates/generic/rules/principles.md"))

    for rname, rbody in readmes.items():
        for other in readme_files:
            if other != rname:
                check(f"(./{other})" in rbody, f"{rname} missing language switcher link to ./{other}")

    for skill_name in EXPECTED_SKILLS:
        check(skill_name in principles_md, f"templates/generic/rules/principles.md missing skill {skill_name}")
        for rname, rbody in readmes.items():
            check(skill_name in rbody, f"{rname} missing skill {skill_name}")
    for doc_needle in (
        "Progress Heartbeat",
        "evolution/backlog.md",
        "stage1-interop.md",
        "consistency-audit.md",
        "auditModel",
        "--audit-model",
        "AGENT_TRUNK_AUDIT_MODEL",
        "host-default",
        "docs/host-interop.md",
        "docs/assets/hero.png",
        "rules_mode=dir",
        "managed-file",
        "AGENT_TRUNK_EXTRA_DIR",
    ):
        for rname, rbody in readmes.items():
            check(doc_needle in rbody, f"{rname} missing {doc_needle!r}")

    legacy_readme_pats = (
        ("legacy generated/rules/model-preset.md path", r"generated/rules/model-preset\.md"),
        ("removed catalog.tsv reference", r"catalog\.tsv"),
        ("removed model-map.md reference", r"model-map\.md"),
        ("removed --preset / -Preset CLI option", r"(?:--preset\b|-Preset\b)"),
        ("removed --budget-profile / -BudgetProfile CLI option", r"(?:--budget-profile\b|-BudgetProfile\b)"),
        ("removed AGENT_TRUNK_PRESET / AGENT_TRUNK_BUDGET_PROFILE env var", r"\bAGENT_TRUNK_(?:PRESET|BUDGET_PROFILE)\b"),
        ("removed 7-preset catalog claim", r"7 (?:built-in )?presets|7 プリセット|7 套内置预设|7 套內建預設"),
        ("legacy 3-step or 4-step wizard description", r"\b[34]-step\b|[34]\s*ステップ|[34]\s*步(?:驟)?"),
        ("legacy schema-1 relative cost score", r"\b(?:58|76|66|78|42|16)/100\b"),
        (
            "unqualified Unix symlink rule-update claim ignoring managed-file hosts",
            r"re-run `install\.sh` only when rules/skills are added or removed|追加・削除時[^\n]*のみ `install\.sh` を再実行",
        ),
        ("legacy docs/assets/architecture.svg reference", r"docs/assets/architecture\.svg"),
        ("removed swarm-routing.md reference", r"swarm-routing\.md"),
        ("removed tasks.schema.json reference", r"tasks\.schema\.json"),
        ("removed budgetCap reference", r"\bbudgetCap\b"),
        ("removed 2-stage audit defense claim", r"2-stage defense|2\s*段防御|两阶段审计|兩階段稽核"),
        ("removed Landscaper Swarm reference", r"\bLandscaper\b"),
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

    for diag_path in sorted(glob.glob(os.path.join(repo_root, "docs/assets/*.drawio.png"))):
        rel_diag = rel(diag_path)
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
            m_diag_swarm = STALE_DIAGRAM_SWARM_RE.search(mx_xml)
            check(
                not m_diag_swarm,
                f"removed v0.2 Swarm label ({m_diag_swarm.group(0) if m_diag_swarm else ''}) forbidden in {rel_diag}",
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
        "AGENT_TRUNK_AUDIT_MODEL",
        "AGENT_TRUNK_BACKLOG_THRESHOLD",
        "AGENT_TRUNK_BACKLOG_AUTO_TRIGGER",
    }
    check(
        required_runtime_envs.issubset(sh_runtime_envs),
        f"missing required AGENT_TRUNK_* env vars: {sorted(required_runtime_envs - sh_runtime_envs)}",
    )
    for removed_env in ("AGENT_TRUNK_PRESET", "AGENT_TRUNK_BUDGET_PROFILE"):
        check(
            removed_env not in sh_runtime_envs and removed_env not in ps1_runtime_envs,
            f"removed v0.2 env var {removed_env} forbidden in installer/core/targets",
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
run_section("6. Config invariants, skills (4), & docs inventory", check_docs_and_config_invariants)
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
