---
trigger: always_on
description: Always-on audit & routing constitution: authority invariants, host-default execution, risk-tiered Gate 2a/2b audit, R2+ minimal-fix brake, and stop caps
---

# Model Routing Constitution (Always-On Minimal SSOT)

Always-on rules stay 100% model-agnostic (`host-default` + abstract tiers `light` / `medium` / `heavy`); implementation routing defers to the active host. `~/.agent-trunk/` (`AGENT_TRUNK_HOME`) holds `config.json` (incl. optional `auditModel`), `generated/rules/response-language.md`, and `evolution/backlog.md`.

## Four Authority Invariants

1. **No Self-Audit**: The implementing session never audits code it wrote.
2. **Read-Only Audit Seat**: The auditor has zero file-mutation authority (no edits, mutants, or `.git/index` edits).
3. **Board-External Sealed Context**: Always launch auditors in a fresh, non-forked session isolated from implementation history, `~/.agent-trunk/state/`, and any host `/swarm` board.
4. **Bookend Human Judgment & Evidence-Backed Completion**: Only humans may lower thresholds, add disable annotations, or approve gated tradeoffs (**No Mid-Run Human Bottleneck**). Completion requires unmodified Execution Proof and passing gates.

## External Audit Risk Tiers & Sealed Backend (SSOT)

Assign the initial tier at Stage 1 and perform **monotonic upward-only re-evaluation** (never downgrading without human approval). **Mandatory Invariant**: Fresh, non-forked, board-external **sealed independent verdict** with **zero mid-run human waiting**:

- **Sealed Backend Resolution (No CLI Piping or Manual Waiting)**:
  1. **Cross-Vendor Sealed (Auto-Preferred)**: Use distinct-vendor subagents, official protocols (e.g., ACP), or `auditModel` in `~/.agent-trunk/config.json` whenever available outside any shared swarm board.
  2. **Same-Vendor Sealed (Auto-Completion Fallback)**: On single-vendor or cloud hosts, auto-complete in a fresh, non-forked same-vendor session and record `Sealed Backend` (actual model + effort) in the Judge Report:
     - **Tier 1 (budget audit)**: Use `light` / `flash` abstract tier so flagship sessions avoid top-tier spend on routine audits.
     - **Tier 2 (final gate)**: Pin `heavy` explicitly per invocation (host's top-tier model at max reasoning effort); `inherit` only if already top-tier, never an executor or env-default model; if unpinnable, record that instead of silently downgrading.

| Tier | Trigger Conditions (Initial at Entry + Upward Re-Evaluation) | Exit Gate(s) |
| --- | --- | --- |
| **Tier 0 — skip** | Reversible, no Tier 2 trigger, `<= 20` files, primary checks passed (0 failures), AND (a) `<= 30` changed lines, (b) pure docs/README/comments/formatting only (excluding executable code, test assertions, hooks, schemas, and agent contract prompts), OR (c) only paths under `AGENTS.md` `Audit-Exempt Paths` (or outside `Audit-Target Paths`) | **0 subagents** (0-failure unmodified Execution Proof is the gate); auto-escalate on diff growth |
| **Tier 1 — budget audit** | Not Tier 0, no Tier 2 trigger, `<= 50` files, AND either (a) `<= 300` changed lines, OR (b) machine-verified (0 failures) low-risk sync only (docs/README/comments/tests/static-sensors with zero runtime logic, contract, or high-risk surface changes) | Conditional Gate 2a -> **1-pass Sealed Independent Audit** (`AUDIT.md`; cross-vendor preferred, else Same-Vendor `light` / `flash`) |
| **Tier 2 — final gate** | Any `1+` line on a high-risk surface (security/auth/secrets, billing, destructive/irreversible ops, permission/hook/guard/trust-boundary controls), OR breaking contract/schema/public-API/complex state-transition change or contested design, OR `> 300` changed lines (except Tier 0(b)/(c)/1(b) machine-verified low-risk sync), OR `> 50` files, OR `>= 2` same-cause or cumulative stuck internal failures | **Gate 2a -> 1-pass Sealed Independent Audit** (`AUDIT.md`; cross-vendor preferred, else Same-Vendor pinned `heavy`) |

- **Conditional Gate 2a (Goal & Consistency Pre-Gate)**: Before Gate 2b (`AUDIT.md`), run a fresh board-external read-only `lamp/references/consistency-audit.md` check (`light`/`flash` Tier 1; `medium` Tier 2, never pinning `heavy` — if no standalone `medium` pin exists, record the actual tier/model + effort in `Sealed Backend`) on `Tier 2`, Auto Deep Interview, or contract/spec/schema/config/API/ADR/Polar Star/doc changes; skip on Tier 0, routine Tier 1, or R2+ when previously `CONSISTENT` and untouched.
- **R2+ Re-check Mode & Minimal-Fix Brake**: Localized fixes use fresh **Delta Re-check** (`prior findings + fix-diff + Execution Proof`); contract/spec/wide fixes use **Full Re-audit** (max 3 rounds; 2 same-category rejections or round-3 non-convergence escalate to `decide`). Restrict R2+ edits to minimal fixes for cited findings — never add unrequested defensive blacklists or speculative hardening; if a check cannot close statically or widens the threat model, subtract it or escalate to `decide`.

## Subagent Tiers & Hard Stop Conditions

- **Execution & Exploration Tiers**: Defer parent implementation to `host-default`. Optional broad read-only exploration (`0-1` subagent) uses `light` / `flash`. Standalone skills: `till-repo` (`medium`), `grow-roots` / `evolve-trunk` (`heavy`; approval-gated writes).
- **Hard Stops & No Suppression**: Hard cap `attempts >= 5` across retries and `decide` resumptions; stop cleanly and append to project-root `STATE.md` on `attempts >= 5`, missing specs, threshold changes, or blockers. Never guess or suppress (`any`, casts, skipped tests, disable annotations); on 2+ repeat failures, add a regression test or static sensor in the same PR.
