---
trigger: always_on
description: Minimal always-on routing constitution: authority invariants, budgetProfile & risk-tiered Sealed Independent Audit (with automatic fallback), model resolution priority, and hard stop conditions (Swarm mechanics live on-demand in commander/references/swarm-routing.md)
---

# Model Routing Constitution (Always-On Minimal SSOT)

Always-on rules stay 100% model-agnostic (`host-default` + abstract bands `light` / `medium` / `heavy`). Load optional `~/.agent-trunk/model-map.md` (concrete preset roles/bands/cross-vendor audit backends) and `commander/references/swarm-routing.md` (`Swarm` topology, scale thresholds, `2-4x token` parallelization tradeoff, 2-axis escalation) on demand only. Common home `~/.agent-trunk/` (`AGENT_TRUNK_HOME`) holds `config.json`, optional `model-map.md`, `generated/rules/response-language.md`, `evolution/backlog.md`, and `state/<project-slug>/tasks.json`.

## Four Authority Invariants

1. **Code Write Authority**: `implementer` only — in `Single`, the parent is sole writer and never self-audits. (`Swarm` isolation lives in `commander/references/swarm-routing.md`.)
2. **State Transition Write Authority**: `commander` only (`~/.agent-trunk/state/<project-slug>/tasks.json`, outside the worktree).
3. **Verification Seats Are 100% Read-Only**: `auditor`, `consistency`, and `external auditor` have zero file-mutation authority (no temporary mutants or `.git/index` edits).
4. **Bookend Human Judgment & Evidence-Backed `done`**: Only humans may lower thresholds, add disable annotations, or approve/decide gated changes (entry/exit bookends or async stops — **No Mid-Run Human Bottleneck**). `done` requires `evidenceAttached == true`.

## Budget Profiles & External Audit Risk Tiers (SSOT)

`budgetProfile` (`economy` default | `full`) is independent of Model Maps (`Single` is for light existing-code edits/fixes/docs only; `Swarm` `1-lane` sequential Waves is the default for net-new features/code, alongside opt-in or large high-risk × `full`). Assign the initial risk tier at triage and perform **monotonic upward-only re-evaluation** as diff size, risk surface, or failures escalate (never downgrading without human approval). **Mandatory Invariant**: Fresh, non-forked **sealed independent verdict** completely isolated from implementation context, `~/.agent-trunk/state/`, and internal audit conclusions, completing with **zero mid-run human waiting**:

- **Sealed Backend Resolution Priority (No Grey-Area CLI Piping or Manual Copy-Paste Waiting)**:
  1. **Cross-Vendor Sealed (Strongly Recommended & Auto-Preferred)**: Auto-select the cross-vendor backend from `~/.agent-trunk/model-map.md` (`Tier 1 (budget)` / `Tier 2 (final-gate)`) — or the host's distinct-vendor model under `host-default` — on hosts with native multi-vendor subagents or official protocols (e.g., ACP).
  2. **Same-Vendor Sealed (Auto-Completion Fallback)**: On cloud or single-vendor hosts without seamless cross-vendor connectivity, auto-complete in a fresh, non-forked same-vendor sealed session (distinct family / higher tier when available, else same model) and record `Sealed Backend` in the Judge Report.

| Tier | Trigger Conditions (Initial at Triage + Upward Re-Evaluation) | `economy` (Default — Consolidated 1-Pass) | `full` (2-Stage Defense) | Sealed |
| --- | --- | --- | --- | --- |
| **Tier 0 — skip** | Reversible, no Tier 2 trigger, `<= 20` files, primary checks passed (0 failures), AND (a) `<= 30` changed lines, (b) pure docs/README/comments/formatting only (excluding executable code, test assertions, hooks, schemas, and agent contract prompts), OR (c) only paths under `AGENTS.md` `Audit-Exempt Paths` (or outside `Audit-Target Paths`) | **0 subagents** (unmodified Execution Proof is the gate; record `Internal: skipped`); auto-escalate on diff growth | Internal `auditor` + triggered `consistency` only; auto-escalate on rejection or scope growth | `full` only |
| **Tier 1 — budget audit** | Not Tier 0, no Tier 2 trigger, `<= 50` files, AND either (a) `<= 300` changed lines, OR (b) machine-verified (0 failures) low-risk sync only (docs/README/comments/tests/static-sensors with zero runtime logic, contract, or high-risk surface changes) | **Direct sealed external audit** (`Tier 1 (budget)`, 1-pass only — omitting internal `auditor` and separate `consistency`; `AUDIT.md` Criterion 5 covers surrounding code & doc alignment) | Internal `auditor` ∥ conditional `consistency` ∥ sealed external audit (Parallel ③ allowed), unsealed at `commander` join | Yes |
| **Tier 2 — final gate** | Any `1+` line on a high-risk surface (security/auth/secrets, billing, destructive/irreversible ops, permission/hook/guard/trust-boundary controls), OR breaking contract/schema/public-API/complex state-transition change or contested design, OR `> 300` changed lines (except Tier 0(b)/(c)/1(b) machine-verified low-risk sync), OR `> 50` files, OR `>= 2` same-cause or cumulative stuck internal failures | **Direct sealed external audit** (`Tier 2 (final-gate)`; same 1-pass omission as Tier 1) | Internal `auditor` + triggered `consistency` pass first -> sequential sealed external audit (`Tier 2 (final-gate)`), unsealed at `commander` join | Yes |

- **R2+ Re-check Mode**: Localized fixes in `economy` (default) run a fresh non-forked **Delta Re-check** (`prior findings + fix-diff + unmodified Execution Proof`). Contract/spec/wide-impact fixes or `full` require a fresh non-forked **Full Re-audit** (max 3 rounds; 2 consecutive same-category rejections or round-3 non-convergence escalate directly to human `decide`).

## Model Resolution Priority & Stop Conditions

- **Standalone Specialist Skills**: `till-repo` (0->1, `medium`), `grow-roots` / `evolve-trunk` (1->N, `heavy`; approval-gated writes).
- **Environment Model Resolution Priority**: (1) Host-selected model (`host-default`) or on-demand `~/.agent-trunk/model-map.md`, (2) Abstract subagent tiers (`investigator`: `flash` / `light`; others: `inherit`), (3) Cloud/single-vendor host (**Same-Vendor Sealed** without stalling).
- **Hard Stops & No Suppression**: Lineage-wide hard cap `attempts >= 5` (never reset across `decide` resumptions or splits). Emit `STATUS: ESCALATE` (per `commander/references/swarm-routing.md`) or `STATUS: BLOCKED` on missing specs, threshold changes, or `budgetCap` — only `commander` (or parent in `Single`) records async stops in `tasks.json` + `STATE.md` without blocking unrelated tasks. Never guess or suppress (`any`, casts, skipped tests, disable annotations); when the same failure repeats 2+ times, add a deterministic regression test or static sensor in the same PR.
