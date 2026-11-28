---
trigger: always_on
description: Minimal always-on routing constitution: authority invariants, budgetProfile & risk-tiered Sealed Independent Audit (with automatic fallback), model resolution priority, and hard stop conditions (Swarm mechanics live on-demand in commander/references/swarm-routing.md)
---

# Model Routing Constitution (Always-On Minimal SSOT)

Authoritative specification for authority invariants, `budgetProfile` (`economy` | `full`), risk-tiered Sealed Independent Audit & automatic fallback, model resolution priority, and hard stop conditions. Always-on rules stay 100% model-agnostic; load optional `~/.agent-trunk/model-map.md` and `commander/references/swarm-routing.md` on demand only when escalating into **Landscaper (Heavy Harness — internal `Swarm`)** or cross-vendor audit.

## Active Config & On-Demand Model Map Contract

- **Common Home (`~/.agent-trunk/`, overridable via `AGENT_TRUNK_HOME`)**: Stores `config.json` (`preset`, `presetSource`, `lang`, `budgetProfile`, `backlogThreshold`, `backlogAutoTrigger`), optional on-demand `model-map.md` (omitted under `host-default`), `generated/rules/response-language.md`, `evolution/backlog.md`, and `state/<project-slug>/tasks.json`.
- **Model-Agnostic Trunk vs. Model Map**: Daily work runs on the host-selected model (`host-default`) + abstract bands (`light` / `medium` / `heavy`); never deploy concrete model maps into always-on target rules. When configured (`--preset <name>`), `~/.agent-trunk/model-map.md` holds concrete role defaults, bands, `0 -> 1` upgrades, and cross-vendor audit backends on demand only. Never duplicate invariants or audit protocols in presets/skills.

## Four Authority Invariants

1. **Code Write Authority**: `implementer` only — in `Single`, the parent assumes the `implementer` seat as sole writer and still never self-audits. In `Swarm`, follow hybrid isolation (`git worktree` default vs. `disjoint_scope` edit-only fallback) per `commander/references/swarm-routing.md`.
2. **State Transition Write Authority**: `commander` only (`~/.agent-trunk/state/<project-slug>/tasks.json`, outside the worktree).
3. **Verification Seats Are 100% Read-Only**: `auditor`, `consistency`, and `external auditor` have zero file-mutation authority (no temporary mutants or `.git/index` edits).
4. **Bookend Human Judgment & Evidence-Backed `done`**: Only humans may lower thresholds, add disable annotations, or approve/decide gated changes (confined to entry/exit bookends or async budget/escalation stops — **No Mid-Run Human Bottleneck**). `done` requires `evidenceAttached == true` (`done` without evidence is a bug).

## Budget Profiles & External Audit Risk Tiers (SSOT)

`budgetProfile` (`economy` default | `full`) is independent of Model Maps (`Single` is the `economy` default; **Landscaper / `Swarm`** is explicit opt-in or large high-risk × `full` — scale thresholds and the `2-4x token` parallelization tradeoff live in `commander/references/swarm-routing.md`).

`commander` (or parent in `Single`) assigns the initial risk tier at triage and performs **monotonic upward-only re-evaluation** whenever actual diff size, risk surface, internal failures, or audit outcomes escalate risk (updating `externalAuditTier` in `tasks.json`; never downgrading without human approval). **Mandatory Invariant**: Fresh, non-forked **sealed independent verdict** completely isolated from implementation context, `~/.agent-trunk/state/`, and internal audit conclusions, completing autonomously with **zero mid-run human waiting**:

- **Sealed Backend Resolution Priority (No Grey-Area CLI Piping or Manual Copy-Paste Waiting)**:
  1. **Cross-Vendor Sealed (Strongly Recommended & Auto-Preferred)**: Auto-select the cross-vendor backend from `~/.agent-trunk/model-map.md` (`Tier 1 (budget)` / `Tier 2 (final-gate)`) when configured — or the host's distinct-vendor model under `host-default` — on hosts with seamless native multi-vendor subagents or official protocols (e.g., ACP).
  2. **Same-Vendor Sealed (Auto-Completion Fallback)**: On cloud or single-vendor hosts lacking seamless cross-vendor connectivity, auto-complete in a fresh, non-forked same-vendor sealed session (distinct model family / higher tier when available, else same model) and record `Sealed Backend` in the Judge Report.

| Tier | Trigger Conditions (Initial at Triage + Upward Re-Evaluation) | `economy` (Default — Consolidated 1-Pass) | `full` (2-Stage Defense) | Sealed |
| --- | --- | --- | --- | --- |
| **Tier 0 — skip** | Reversible, no Tier 2 trigger, `<= 20` files, primary checks passed (0 failures), AND (a) `<= 30` changed lines, (b) pure docs/README/comments/formatting only (excluding executable code, test assertions, hooks, schemas, and agent contract prompts), OR (c) only paths under `AGENTS.md` `Audit-Exempt Paths` (or outside `Audit-Target Paths`) | **0 subagents** (unmodified Execution Proof is the gate; record `Internal: skipped`); auto-escalate on diff growth | Internal `auditor` + triggered `consistency` only; auto-escalate on rejection or scope growth | `full` only |
| **Tier 1 — budget audit** | Not Tier 0, no Tier 2 trigger, `<= 50` files, AND either (a) `<= 300` changed lines, OR (b) machine-verified (0 failures) low-risk sync only (docs/README/comments/tests/static-sensors with zero runtime logic, contract, or high-risk surface changes) | **Direct sealed external audit** (`Tier 1 (budget)`, omitting prior full internal `auditor`; optional `consistency` if outer docs/ADRs changed) | Internal `auditor` ∥ conditional `consistency` ∥ sealed external audit (Parallel ③ allowed), unsealed at `commander` join | Yes |
| **Tier 2 — final gate** | Any `1+` line on a high-risk surface (security/auth/secrets, billing, destructive/irreversible ops, permission/hook/guard/trust-boundary controls), OR breaking contract/schema/public-API/complex state-transition change or contested design, OR `> 300` changed lines (except Tier 0(b)/(c)/1(b) machine-verified low-risk sync), OR `> 50` files, OR `>= 2` same-cause or cumulative stuck internal failures | **Direct sealed external audit** (`Tier 2 (final-gate)`; same omission as Tier 1) | Internal `auditor` + triggered `consistency` pass first -> sequential sealed external audit (`Tier 2 (final-gate)`), unsealed at `commander` join | Yes |

- **R2+ Re-check Mode**: Localized fixes in `economy` (default) run a fresh non-forked **Delta Re-check** (`prior findings + fix-diff + unmodified Execution Proof`). Contract/spec/wide-impact fixes or `full` require a fresh non-forked **Full Re-audit** (max 3 rounds; 2 consecutive same-category rejections or round-3 non-convergence escalate directly to human `decide`).

## Model Resolution Priority & Stop Conditions

- **Standalone Specialist Skills**: `till-repo` (0->1, `medium` band), `grow-roots` / `evolve-trunk` (1->N, `heavy` band; approval-gated writes). Optional concrete mappings live in `~/.agent-trunk/model-map.md`.
- **Environment Model Resolution Priority**: (1) Host-selected model (`host-default`) or explicit per-role selection from on-demand `~/.agent-trunk/model-map.md`, (2) Abstract subagent tiers only (`investigator`: `flash` / `light`; other internal roles: `inherit`), (3) Cloud/single-vendor host (preserve asymmetric isolation via **Same-Vendor Sealed** without stalling).
- **Hard Stops & No Suppression**: Lineage-wide hard cap `attempts >= 5` (never reset across `decide` resumptions or splits). Emit `STATUS: ESCALATE` (Swarm 2-trigger × 2-axis rules live in `commander/references/swarm-routing.md`) or `STATUS: BLOCKED` on missing specs, threshold changes, or `budgetCap` — only `commander` (or parent in `Single`) records async stops in `tasks.json` + `STATE.md` without blocking unrelated tasks. Never guess or suppress (`any`, casts, skipped tests, disable annotations); when the same failure repeats 2+ times, include a deterministic regression test or static sensor in the same PR.
