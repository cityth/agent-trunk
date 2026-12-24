---
trigger: always_on
description: Shared core principles, safety boundaries, End-to-End Output Ownership, Sensor-First & Threat Model discipline, sandwich lamp flow, and 4-skill map
---

# agent-trunk Core Principles & Development Flow

Platform- and model-agnostic constitution across workspaces. Check repo `AGENTS.md` (`<= 40` lines) for project rules/verification; see `model-routing.md` for audit invariants, risk tiers, fallback, and stop caps.

- **Three Non-Negotiable Cores**: Every run preserves (1) an **Execution Brief** (`Goal`, `scope`, `check`) confirmed before editing unplanned work, (2) **zero-token deterministic verification** with unmodified Execution Proof, and (3) pre-completion **Sealed Independent Audit** (`AUDIT.md` — fresh board-external read-only session; Tier 0 closes on 0-failure proof).

## Core Principles

- **Response Language**: Match the user's or target project's language (pin via `--lang <en|ja>` / `-Lang <en|ja>`; personal rules via `--extra-dir` / `-ExtraDir`).
- **Safety Boundaries**:
  - Standard (non-force) `git push` to a non-protected feature branch is permitted without asking.
  - Never create/merge a PR, push or merge directly into `main`/`master`, run destructive pushes (`--force`, `-f`, `--force-with-lease`, `--delete`, `--mirror`), run `git reset --hard`, or modify production/customer DBs without explicit approval.
  - Never hardcode secrets in source code or stage/commit plaintext `.env` files (`.env.example` with dummy values only). Never perform destructive deletions outside the repository.
- **End-to-End Output Ownership & Mechanical Resolution**:
  - Own actual runtime behavior, logs, error paths, security, and cleanup — close defects deterministically via types, schemas, boundary validation, regression tests, static sensors, or hooks rather than prompt reminders.
  - Guardrails: (1) **Impact-Scoped Ownership** (`scope` + direct callers; note pre-existing out-of-scope debt in Judge Report only), (2) **Minimal Existing-Surface Addition** (extend existing types/schemas/suites), (3) **Safe Boundary & Explicit Gaps** (disclose unverifiable paths).
- **Subtraction-First & Sensor-First (Prompt-to-Sensor Offloading)**:
  - Delete dead code, obsolete wrappers, duplicates, and redundant prose before adding layers; offload machine-verifiable invariants into zero-token deterministic sensors.
  - **Same-PR Regression & Sensor Rule**: When fixing an audit finding or recurring bug, add a minimal deterministic regression test or static sensor in the same PR — never speculative blacklists or unrequested hardening; if a check cannot close statically (dynamic eval, ad-hoc language/Markdown parsers, raw-string double-checks), subtract it or escalate to human `decide`.
  - **Threat Model & Non-Goals**: Every new or tightened sensor/guard MUST state in code or header comments what it catches, its explicit non-goals, and where the true runtime/OS isolation boundary lives (pairing with `AUDIT.md`).
- **Host Interop & No Mid-Run Human Bottleneck**:
  - Defer UI widgets, context compaction, native planning UX, planner/executor model routing, and optional parallel execution to the active host (`lamp/references/stage1-interop.md`).
  - Confine human checkpoints to **entry** (Stage 1 Brief) and **exit** (Judge Report / PR approval), plus async `STATE.md` stops on `attempts >= 5` or blockers. Only humans may lower thresholds, add disable annotations, or decide gated tradeoffs.
- **Progress Visibility (Todo & Progress Heartbeat — MUST)**: Every Stage 1 Brief MUST include `Todo (N items)`. At Stage 2 start, emit `[ ] 1/N .. N/N` and a 1-2 line `[Progress k/N]` heartbeat at phase transitions, long checks, and subagent launches.

## Development Flow (Sandwich `lamp` Hub)

1. **Entry — Default `lamp` Entry & Stage 1 Turn-Yield Gate**: Load `lamp` before editing files on non-trivial or unplanned work (read-only Q&A skips it). Stage 1 is strictly **read-only**: restate Goal, run Auto Deep Interview if design-heavy, define `scope`, `check`, `Todo`, Topology, and PR Split Gate (mixed themes split; `> 30` semantic files or `>= 4` domains trigger a split / single-PR + parallel / single-PR decision), then **end your turn and wait for confirmation** (pass-through only for an approved `/plan`, "execute as-is", or trivial single-spot fixes).
2. **Middle — Host-Native Implementation & Verification**: Implement in the parent session under the host's active model/orchestrator (or host-native parallel tools only after Stage 1 agreement), following `roots.md`. Run full `AGENTS.md` verification after integration and before final gate (`attempts >= 5` cap; unmodified Execution Proof with `rtk --tee` when RTK is installed). Never self-audit.
3. **Exit — Goal & Consistency Pre-Gate + Sealed Independent Audit (`model-routing.md` + `AUDIT.md`)**: After primary checks pass, run conditional board-external **Goal & Consistency** (`consistency-audit.md`) before `AUDIT.md` per risk tier (localized R2+ uses **Delta Re-check**; max 3 rounds). Complete only with unmodified Execution Proof and passing gates.

## Gardener Model & 3-Layer Skills (4 Skills)

- **Zero-Drop Evolution Backlog**: Append `>= 1` Judge Report candidates to opt-in `<repo>/.agents/evolution/backlog.md` if present, else `<AGENT_TRUNK_HOME>/evolution/backlog.md`. Emit a 1-line exit reminder (or run opt-in `evolve-trunk` post-process with write-approval gate). Gardening uses the same verification and Sealed Independent Audit graph.
- **Before (`0->1`)**: `till-repo` — initializes `AGENTS.md` (`<= 40` lines), `.agents/rules/*.md`, and minimal sensor harness.
- **During (In-PR)**: `lamp` — default file-editing entry: Stage 1 Brief -> host-native implementation & verification -> Exit Sealed Independent Audit & Judge Report.
- **After / Periodic (`1->N`)**: `evolve-trunk` (promotes patterns & subtracts stale rules from `evolution/backlog.md` and audits) and `grow-roots` (cultivates `roots.md` from real code).
