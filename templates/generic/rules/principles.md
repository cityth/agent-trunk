---
trigger: always_on
description: Shared core principles, safety boundaries, End-to-End Output Ownership & Mechanical Resolution, 2-stage lamp contract, No Mid-Run Human Bottleneck, Sensor-First offloading, Progress Heartbeat, and 3-layer skill map
---

# agent-trunk Core Principles & Development Flow

Shared platform- and model-agnostic constitution across all workspaces. Check each repository's `AGENTS.md` (`<= 40` lines) for project-specific rules and verification commands; refer to `model-routing.md` for authority invariants, risk-tiered audit, and stop caps, and load `commander/references/swarm-routing.md` on demand only when escalating into `Swarm` (`2-4x token` parallelization tradeoff).

- **Three Non-Negotiable Cores (`economy` default & `full`)**: Every run preserves (1) an explicit **Execution Brief** (`Goal`, `scope`, `check`), (2) **zero-token deterministic primary verification** with unmodified Execution Proof, and (3) pre-completion **Sealed Independent Audit** (`AUDIT.md` — fresh non-forked isolation, `~/.agent-trunk/state/` read prohibition, mandatory 1-line `Proof` per defect; `economy` Tier 0 closes on 0-failure Execution Proof with 0 subagents).

## Core Principles

- **Response Language**: Match the user's or target project's language (pin via `--lang <en|ja>` / `-Lang <en|ja>`; personal rules via `--extra-dir` / `-ExtraDir`).
- **Safety Boundaries**:
  - Standard (non-force) `git push` to a non-protected feature branch is permitted without asking.
  - Never create/merge a Pull Request, `git push` directly to protected branches (`main` / `master`), run destructive/history-rewriting pushes (`--force`, `-f`, `--force-with-lease`, `--delete`, `--mirror`), run `git reset --hard`, directly merge into `main` / `master`, or modify production/customer databases without explicit user approval.
  - Never hardcode secrets in source code or stage/commit plaintext `.env` files (`.env.example` with dummy values only). Never perform destructive deletions outside the repository.
- **End-to-End Output Ownership & Mechanical Resolution**:
  - Own actual runtime behavior, logs, error paths, security, and cleanup — close defects deterministically via types, schemas, boundary validation, regression tests, static sensors, or hooks rather than prompt reminders.
  - Guardrails: (1) **Impact-Scoped Ownership** (`scope` + direct callers; note pre-existing out-of-scope debt in Judge Report only), (2) **Minimal Existing-Surface Addition** (extend existing types/schemas/suites), (3) **Safe Boundary & Explicit Gaps** (disclose unverifiable paths).
- **Subtraction-First & Sensor-First (Prompt-to-Sensor Offloading)**:
  - Delete dead code, obsolete wrappers, duplicates, and redundant prose before adding layers; offload machine-verifiable invariants from prose into zero-token deterministic sensors.
  - **Same-PR Regression & Sensor Rule**: Whenever fixing an audit finding or recurring bug, include a deterministic regression test or static sensor in the same PR.
- **Host Interop & No Mid-Run Human Bottleneck**:
  - Defer UI widgets, context compaction, and native planning UX to the host (Stage 1 question protocol lives in `lamp/references/stage1-interop.md`).
  - Confine human checkpoints to **entry** (Stage 1 Brief on unplanned requests) and **exit** (Judge Report / PR approval), plus async `STATE.md` stops on `budgetCap` / `attempts >= 5` / blockers. Only humans may lower thresholds, add disable annotations, or approve/decide gated tradeoffs (resume via structured packet only; never auto-approve).
- **Progress Visibility (Overall Todo & Progress Heartbeat — MUST)**: Every Stage 1 Execution Brief MUST include `Todo (N items)`. At Stage 2 start, output the full checklist (`[ ] 1/N .. N/N`) and emit a plain 1-2 line `[Progress k/N]` heartbeat at every phase transition, before long verification suites, and before every subagent launch (`Role` / `Mode` / input summary).

## Development Flow (2-Stage `lamp` Hub)

1. **Stage 1 — Execution Brief (`lamp`)**: Restate Goal (1-3 sentences, no implementation steps), define `scope`, `check`, `Todo (N items)`, PR Split Gate (`> 30` files or `>= 4` domains), and Stage 2 mode (`Contract-only` | `Single` [light existing edits] | `Swarm` [default for net-new features/code]). Confirm once at entry for unplanned requests (pass straight through only for approved `/plan`, clear single bug fix, or explicit "execute as-is").
2. **Implementation & Phased Verification**: `Single` uses parent as sole writer (never self-audits); `Swarm` follows `commander/references/swarm-routing.md`. Run full `AGENTS.md` verification after initial integration and before final gate (fast checks during fix loops; `attempts >= 5` cap; unmodified Execution Proof with `rtk --tee` when RTK is installed).
3. **Consolidated Sealed Independent Audit (`model-routing.md` + `AUDIT.md`)**: Run once after primary verification passes per `model-routing.md` risk tiers (localized `economy` R2+ uses **Delta Re-check**; max 3 rounds). Transition to `done` only when `evidenceAttached == true`.

## Gardener Model & 3-Layer Skills (9 Skills)

- **Zero-Drop Evolution Backlog**: Append any `>= 1` `lamp` Phase 5 trunk / `--extra-dir` candidate to `<AGENT_TRUNK_HOME>/evolution/backlog.md` (default `~/.agent-trunk/evolution/backlog.md`). Under `economy`, emit a 1-line exit reminder; under `full` or explicit opt-in, run `evolve-trunk` as a post-process (preserving its write-approval gate). All gardening work passes through the same verification and Sealed Independent Audit graph.
- **Before (0->1)**: `till-repo` — initializes `AGENTS.md` (`<= 40` lines), topic `.agents/rules/*.md`, and minimal sensor harness.
- **During (In-PR)**: `lamp` -> `Single` or `Swarm` (`commander`, `investigator`, `implementer`, `auditor`, `consistency`).
- **After / Periodic (1->N)**: `evolve-trunk` (promotes patterns & subtracts stale rules from `evolution/backlog.md` and audits) and `grow-roots` (cultivates `roots.md` from real code).
