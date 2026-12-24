---
trigger: always_on
description: Shared core principles, safety boundaries, End-to-End Output Ownership & Mechanical Resolution, sandwich lamp contract, host-native delegation, Sensor-First offloading, Progress Heartbeat, and 4-skill lifecycle map
---

# agent-trunk Core Principles & Development Flow

Platform- and model-agnostic constitution across workspaces. Check repo `AGENTS.md` (`<= 40` lines) for project rules/verification; see `model-routing.md` for audit invariants, risk tiers, fallback, and stop caps.

- **Three Non-Negotiable Cores**: Every run preserves (1) an explicit **Execution Brief** (`Goal`, `scope`, `check`) confirmed before editing unplanned work, (2) **zero-token deterministic primary verification** with unmodified Execution Proof, and (3) pre-completion **Sealed Independent Audit** (`AUDIT.md` — fresh non-forked read-only session outside any shared swarm board, mandatory 1-line `Proof` per defect; Tier 0 closes on 0-failure Execution Proof with 0 subagents).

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
  - Defer UI widgets, context compaction, native planning UX, planner/executor model routing, and optional parallel execution to the active host (`lamp/references/stage1-interop.md`).
  - Confine human checkpoints to **entry** (Stage 1 Brief on unplanned requests) and **exit** (Judge Report / PR approval), plus async `STATE.md` stops on `attempts >= 5` or unresolvable blockers. Only humans may lower thresholds, add disable annotations, or approve/decide gated tradeoffs (resume via structured packet only; never auto-approve).
- **Progress Visibility (Overall Todo & Progress Heartbeat — MUST)**: Every Stage 1 Execution Brief MUST include `Todo (N items)`. At Stage 2 start, output the full checklist (`[ ] 1/N .. N/N`) and emit a plain 1-2 line `[Progress k/N]` heartbeat at every phase transition, before long verification suites, and before every subagent launch (`Role` / `Mode` / input summary).

## Development Flow (Sandwich `lamp` Hub)

1. **Entry — Default `lamp` Entry & Stage 1 Turn-Yield Gate**: Before editing files on any non-trivial or unplanned task, load `lamp` first (read-only Q&A skips it). Stage 1 is strictly **read-only**: restate Goal (1-3 sentences), run Auto Deep Interview on design-heavy work, define `scope`, `check`, `Todo (N items)`, Execution Topology, and PR Split Gate (`> 30` files or `>= 4` domains), then **end your turn and wait for confirmation** — never mix Stage 1 questions/Brief with file edits or executor handoff in the same turn (pass straight through only for an approved `/plan`, explicit "execute as-is", or a trivial single-spot fix with zero design choices).
2. **Middle — Host-Native Implementation & Verification**: Implement in the parent session under the host's active model/orchestrator (or host-native parallel tools only after Stage 1 agreement), following `roots.md`. Run full `AGENTS.md` verification after integration and before final gate (`attempts >= 5` cap; unmodified Execution Proof with `rtk --tee` when RTK is installed). Never self-audit.
3. **Exit — Goal & Consistency Pre-Gate + Sealed Independent Audit (`model-routing.md` + `AUDIT.md`)**: After primary checks pass, run conditional board-external **Goal & Consistency** (`consistency-audit.md`) before `AUDIT.md` per risk tier (localized R2+ uses **Delta Re-check**; max 3 rounds). Complete only with unmodified Execution Proof and passing gates.

## Gardener Model & 3-Layer Skills (4 Skills)

- **Zero-Drop Evolution Backlog**: Append any `>= 1` `lamp` Judge Report candidate to opt-in `<repo>/.agents/evolution/backlog.md` if present, else `<AGENT_TRUNK_HOME>/evolution/backlog.md` (single destination). Emit a 1-line exit reminder by default (or run `evolve-trunk` as an opt-in post-process, keeping its write-approval gate). All gardening follows the same verification and Sealed Independent Audit graph.
- **Before (`0->1`)**: `till-repo` — initializes `AGENTS.md` (`<= 40` lines), `.agents/rules/*.md`, and minimal sensor harness.
- **During (In-PR)**: `lamp` — default file-editing entry: Stage 1 Brief -> host-native implementation & verification -> Exit Sealed Independent Audit & Judge Report.
- **After / Periodic (`1->N`)**: `evolve-trunk` (promotes patterns & subtracts stale rules from `evolution/backlog.md` and audits) and `grow-roots` (cultivates `roots.md` from real code).
