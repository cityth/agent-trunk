---
trigger: always_on
description: Minimal always-on audit & routing constitution: authority invariants, host-default execution, risk-tiered Sealed Independent Audit (cross-vendor preferred with tiered same-vendor fallback), R2+ re-check, and hard stop conditions
---

# Model Routing Constitution (Always-On Minimal SSOT)

Always-on rules stay 100% model-agnostic (`host-default` + abstract tiers `light` / `medium` / `heavy`). Implementation model routing and planner/executor switching are deferred to the active host (e.g., host orchestrator or user-selected model). Common home `~/.agent-trunk/` (`AGENT_TRUNK_HOME`) holds `config.json` (including optional `auditModel`), `generated/rules/response-language.md`, and `evolution/backlog.md`.

## Four Authority Invariants

1. **No Self-Audit**: The implementing session never acts as the auditor for code it wrote.
2. **Read-Only Audit Seat**: The sealed auditor has zero file-mutation authority (no file edits, temporary mutants, or `.git/index` edits).
3. **Board-External Sealed Context**: Always launch the auditor in a fresh, non-forked session isolated from implementation history, `~/.agent-trunk/state/`, and any host `/swarm` shared message board.
4. **Bookend Human Judgment & Evidence-Backed Completion**: Only humans may lower thresholds, add disable annotations, or approve/decide gated tradeoffs (**No Mid-Run Human Bottleneck**). Completion requires unmodified Execution Proof and a passing audit gate.

## External Audit Risk Tiers & Sealed Backend (SSOT)

Assign the initial risk tier at Stage 1 and perform **monotonic upward-only re-evaluation** as diff size, risk surface, or failures grow (never downgrading without human approval). **Mandatory Invariant**: Fresh, non-forked, board-external **sealed independent verdict** completing with **zero mid-run human waiting**:

- **Sealed Backend Resolution Priority (No Grey-Area CLI Piping or Manual Copy-Paste Waiting)**:
  1. **Cross-Vendor Sealed (Strongly Recommended & Auto-Preferred)**: Whenever the host supports distinct-vendor subagents, official protocols (e.g., ACP), or an explicit `auditModel` in `~/.agent-trunk/config.json`, run `AUDIT.md` on a distinct-vendor model outside any shared swarm board.
  2. **Same-Vendor Sealed (Auto-Completion Fallback)**: On single-vendor or cloud hosts without seamless cross-vendor connectivity, auto-complete in a fresh, non-forked same-vendor session and record `Sealed Backend` in the Judge Report:
     - **Tier 1 (budget audit)**: Use a lightweight-to-balanced tier (`light` / `flash` abstract tier) so single-model flagship sessions do not spend top-tier quota on routine audits.
     - **Tier 2 (final gate)**: Use `inherit` / `heavy` (high-reasoning tier) for maximum defect detection on high-risk or large changes.

| Tier | Trigger Conditions (Initial at Entry + Upward Re-Evaluation) | Exit Gate(s) |
| --- | --- | --- |
| **Tier 0 — skip** | Reversible, no Tier 2 trigger, `<= 20` files, primary checks passed (0 failures), AND (a) `<= 30` changed lines, (b) pure docs/README/comments/formatting only (excluding executable code, test assertions, hooks, schemas, and agent contract prompts), OR (c) only paths under `AGENTS.md` `Audit-Exempt Paths` (or outside `Audit-Target Paths`) | **0 subagents** (0-failure unmodified Execution Proof is the gate); auto-escalate on diff growth |
| **Tier 1 — budget audit** | Not Tier 0, no Tier 2 trigger, `<= 50` files, AND either (a) `<= 300` changed lines, OR (b) machine-verified (0 failures) low-risk sync only (docs/README/comments/tests/static-sensors with zero runtime logic, contract, or high-risk surface changes) | Conditional Gate 2a -> **1-pass Sealed Independent Audit** (`AUDIT.md`; cross-vendor preferred, else Same-Vendor `light` / `flash`) |
| **Tier 2 — final gate** | Any `1+` line on a high-risk surface (security/auth/secrets, billing, destructive/irreversible ops, permission/hook/guard/trust-boundary controls), OR breaking contract/schema/public-API/complex state-transition change or contested design, OR `> 300` changed lines (except Tier 0(b)/(c)/1(b) machine-verified low-risk sync), OR `> 50` files, OR `>= 2` same-cause or cumulative stuck internal failures | **Gate 2a -> 1-pass Sealed Independent Audit** (`AUDIT.md`; cross-vendor preferred, else Same-Vendor `inherit` / `heavy`) |

- **Conditional Gate 2a (Goal & Consistency Pre-Gate)**: Before running Gate 2b (`AUDIT.md`), run a fresh, non-forked, read-only `lamp/references/consistency-audit.md` check (board-external; `light` / `flash` on Tier 1, `medium` / `inherit` on Tier 2) whenever `Tier 2`, Stage 1 ran Auto Deep Interview, or contracts/specs/schemas/config/public-APIs/ADRs/Polar Star/docs changed; skip on Tier 0, routine Tier 1, or R2+ when previously `CONSISTENT` and untouched.
- **R2+ Re-check Mode**: Localized fixes run a fresh, non-forked **Delta Re-check** (`prior findings + fix-diff + unmodified Execution Proof`). Contract/spec/wide-impact fixes require a fresh, non-forked **Full Re-audit** (max 3 rounds; 2 consecutive same-category rejections or round-3 non-convergence escalate directly to human `decide`).

## Subagent Tiers & Hard Stop Conditions

- **Execution & Exploration Tiers**: Defer parent implementation to `host-default` (host orchestrator or user-selected model). For optional broad read-only exploration (`0-1` subagent), use `light` / `flash`. Standalone specialist skills: `till-repo` (`medium`), `grow-roots` / `evolve-trunk` (`heavy`; approval-gated writes).
- **Hard Stops & No Suppression**: Hard cap `attempts >= 5` across retries and `decide` resumptions. Stop cleanly and append an async entry to project-root `STATE.md` on `attempts >= 5`, missing specs, threshold changes, or unresolvable blockers. Never guess or suppress (`any`, casts, skipped tests, disable annotations); when the same failure repeats 2+ times, add a deterministic regression test or static sensor in the same PR.
