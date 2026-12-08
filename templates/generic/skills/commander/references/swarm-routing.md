# Swarm Routing, Scale Thresholds & Escalation Specification (On-Demand SSOT)

On-demand Single Source of Truth for **Landscaper (Heavy Harness — internal `Swarm`)** orchestration mechanics: asymmetric role separation, non-roles, `budgetProfile` (`economy` | `full`) scale-threshold defaults, deterministic `modelBand` classification, hybrid isolation & vertical-slice lanes, and 2-trigger × 2-axis quantitative escalation. Loaded by `commander` and `lamp` whenever sizing parallel work, operating `Swarm`, or handling escalations; daily `always_on` invariants (Four Authority Invariants, risk-tiered Sealed Independent Audit & fallback, model resolution priority, and hard stop conditions) live in `templates/generic/rules/model-routing.md` (installed as global `model-routing.md`).

## Swarm Asymmetric Role Separation

| Role | Target Skills & Responsibilities | Invariant Constraint |
| --- | --- | --- |
| **Commander** | `commander` / `lamp` parent (Stage 1 Execution Brief & triage `unit/check/scope/lane`, `budgetProfile` & DAG wave orchestration, fan-out join, consolidated Sealed Independent Audit join & routing, `tasks.json` ownership) | Sole writer of `tasks.json` and `STATE.md`; never writes code in `Swarm` (delegates all edits including shared interfaces to `implementer`); never self-audits; optional commander-only flagship variant (if defined in `~/.agent-trunk/model-map.md`) must never be assigned to sub-workers |
| **Investigator** | `investigator` (read-only scanning, dependency tracing, blast-radius measurement, root-cause isolation) | Strictly read-only; converges only at `commander` (no direct edge to `implementer`); `economy` defaults to `0` (max `1` for broad or large-file reads; map-only, no raw file dumps); in `full`, scales by worker count rather than model upgrades; separates `path:line` citations from inferences |
| **Implementer** | `implementer` (sole writer: contract-driven minimal diffs, End-to-End Output Ownership & Mechanical Resolution, phased primary verification & Execution Proof; diff-scoped mutation gate enabled in `full`, omitted per-PR in `economy`) | Sole code/test writer per worktree (or sequential `1-lane` `isolationMode: single` in main worktree, or strict `disjoint_scope` edit-only fallback; in `Single`, assumed by parent), strictly scoped to `scope`; bounces design calls to `commander`; includes regression test or static sensor in same PR when fixing audit findings; never edits `tasks.json` / `STATE.md` |
| **Auditor (Internal — Sealed Inside `scope`)** | `auditor` (same-vendor, non-forked, read-only Sealed Independent Audit **inside `scope`**) | Strictly read-only, zero implementation context, zero state reads; ignores cross-repo consistency; retains only execution-proven defects in **structured verdict-only** format (mandatory 1-line `Proof` per defect; no reasoning trace or fix proposals). **Omitted** in `economy` (Tier 0 = 0 subagents; Tier 1/2 run sealed external audit directly); in `full`, runs once for Tier 0 and as Gate 1/3 before external audit. R2+: localized fixes use **Delta Re-check** (`economy` default); contract/spec/wide-impact fixes or `full` require **Full Re-audit** |
| **Consistency (Conditional — Outside `scope`)** | `consistency` (conditional read-only verification **outside `scope`**: specs, ADRs, decision logs, code, docs, numbers) | Strictly read-only; ignores local code quality; **omitted in `economy`** (`AUDIT.md` Criterion 5 covers surrounding code & doc alignment in 1 pass); triggered under `full` when contracts, docs, config, schemas, or public interfaces change (skippable on R2+ after `CONSISTENT` with no contract/doc/config/public-interface edits); reports contradictions **only to `commander` (triage)** with **2 exact verbatim quotes** per contradiction |
| **External Audit (Sealed Independent Audit)** | `AUDIT.md` (fresh, non-forked, read-only **sealed independent verdict**; not persona-based debate or arena-style critique) | Strictly read-only; triggered by Risk Tier in `model-routing.md` after all implementation is integrated and verified (consolidated 1-pass gate in `economy` Tier 1/2; final gate after internal gates in `full`); **mandatory invariant**: completely sealed from implementation context, `~/.agent-trunk/state/`, and internal audit conclusions; **environment fallback**: strongly recommend & auto-prefer **Cross-Vendor Sealed** on hosts with seamless native multi-vendor subagents or official protocols (e.g., ACP), auto-complete via **Same-Vendor Sealed** on cloud/single-vendor hosts with zero mid-run human waiting; unsealed & cross-checked only at `commander` join |

## Non-Roles (Deterministic Infrastructure)

- **State Machine**: Deterministic workflow and transition enforcement (`tasks.json` + `tasks.schema.json`).
- **Input Normalizer**: Checks required fields (`unit / check / scope / lane`), duplicates, and evidence attachments without rewriting the original input text.

## Budget Profiles, Scale-Threshold Defaults & Vertical-Slice Lane Principle (SSOT)

`budgetProfile` (`economy` default | `full`) is independent of the active Model Map (`~/.agent-trunk/config.json`, runtime-overridable; default `host-default`). Both profiles preserve the 3 non-negotiable cores (Execution Brief, zero-token deterministic primary verification, pre-completion Sealed Independent Audit). **Parallelization Tradeoff**: Multi-lane / fan-out parallelism trades **2-4x token consumption** for lower wall-clock time and context-overflow avoidance (whereas **`Swarm` `1-lane` sequential** under `isolationMode: single` protects parent context without parallel/worktree overhead); apply these defaults in `lamp` Stage 1 / Phase 0 (recording rationale in Judge Report whenever deviating):

### Model Strength Bands (`light` / `medium` / `heavy`) & Deterministic Classification

Every assigned seat resolves deterministically to one of three strength bands (`modelBand` in `tasks.json`), governing both Change Scale promotion and `0 -> 1` escalation axis priority:

- **`light`**: Fast / low-cost scanning and lightweight execution tier.
- **`medium`**: Balanced general implementation and audit tier.
- **`heavy`**: Flagship / high-reasoning / hard-spot tier.

`commander` classifies each seat top-to-bottom (**first match wins**, forming a model-consistent total deterministic function where the same concrete model always receives the same band regardless of role or table column) and persists the resolved `modelBand` (`light` | `medium` | `heavy`) in `tasks.json`:

1. **Explicit band label**: If `~/.agent-trunk/model-map.md` (or catalog metadata) declares an explicit band (`light` | `medium` | `heavy`) for the running model, use that band directly.
2. **Abstract-tier-only host** (no concrete model name; `assignedModel` is an abstract tier): `flash_lite` / `flash` -> `light`; `pro` -> `heavy`; `inherit` -> active preset tier mapping (`*-F` or `light` -> `light`; `*-M` or `medium` / `balanced` -> `medium`; `*-S` or `strong` / `heavy` -> `heavy`; when the active preset name has no strength-tier token — e.g., `host-default`, single-vendor canonical presets, or custom overlays — use `~/.agent-trunk/model-map.md` `Commander` explicit single `Band` if declared; otherwise if absent/multi-band, unrecognized -> `medium`).
3. **Concrete model without explicit band label** (pure function of the single concrete model actually running on the seat, ignoring slash-pair notation and `Default Model` / `Higher or Reserve` column labels): Count directed upgrade hops from the running model in `~/.agent-trunk/model-map.md` `## Two-Failure 0 -> 1 Escalation Mapping` to a ceiling (`none`, an `alternate top-tier quota` lateral swap, or any cycle terminal):
   - **`0` upgrade hops** (already at the active map's ceiling) -> **`heavy`**
   - **`1` upgrade hop** to the ceiling -> **`medium`**
   - **`>= 2` upgrade hops** to the ceiling -> **`light`**
   - If the running model is absent from the escalation mapping (e.g., under `host-default` or an unmapped custom `--extra-dir` model), fall back to the active preset tier mapping (`*-F` or `light` -> `light`; `*-M` or `medium` / `balanced` -> `medium`; `*-S` or `strong` / `heavy` -> `heavy`; when the active preset name has no strength-tier token — e.g., `host-default`, single-vendor canonical presets, or custom overlays — use `~/.agent-trunk/model-map.md` `Commander` explicit single `Band` if declared; otherwise if absent/multi-band, unrecognized -> `medium`).

### Change Scale Defaults (`budgetProfile` × Total Planned Files × Independent Domains × Risk)

Mutually exclusive and collectively exhaustive partitions for all `files >= 1` (always counting **`modified + planned net-new`** files, never existing repo files alone), `domains >= 1`, and risk levels (`0` changed files is a no-op):

#### `economy` (Default — Token-Conscious Autonomous Delivery)

| Change Scale (Total Planned Files = `modified + planned net-new` × Domains × Risk) | Parallel Lanes | Investigator Fan-Out | Effort / Audit / Mutation Defaults |
| --- | --- | --- | --- |
| `1-16` files (`1-3` domains) — **light existing-code edits only** (bug fixes, docs/config, small refactors; no net-new feature or new implementation code, no large-file context pressure) | `single` (`Single`) | `0` (max `1` for broad/large reads; map-only) | `low` / `medium` effort (`heavy` band or high effort if high-risk/cross-OS); skip per-PR auto mutation; consolidated 1-pass sealed audit; R2+ **Delta Re-check** default |
| `1-16` files (`1-3` domains) with **any net-new feature / new implementation code** or large-file edits risking parent context pressure, OR `17-30` files (`1-3` domains) | `Swarm` **`1-lane` sequential** (`isolationMode: single`, bounded Waves with fresh `implementer` per Wave so neither parent nor one worker overflows; zero worktree/2-4x overhead; optional max `2` parallel lanes only for `17-30` files [`> 16` files] with `2-3` domains when parallelism is warranted) | `0-1` (map-only, no raw file dumps) | `medium` effort (high / `heavy` band if high-risk/cross-OS); skip per-PR auto mutation; consolidated 1-pass sealed audit after join; R2+ **Delta Re-check** default |
| `> 30` files (hard split ceiling `30-50` files; `modified + planned net-new`) OR `>= 4` independent domains | Do not expand parallelism; split at Stage 1 / Phase 0 **PR Split Gate** (`decide`) | `0-1` for split sizing only | Split into sequential PRs |

#### `full` (Abundant Budget — Maximum Parallelism & 2-Stage Defense)

| Change Scale (Total Planned Files = `modified + planned net-new` × Domains × Risk) | Parallel Lanes | Investigator Fan-Out | Effort / Audit / Mutation Defaults |
| --- | --- | --- | --- |
| `1-10` files (`1-3` domains), OR `11-30` files with `1` domain (tightly coupled) | `single` for light existing-code edits, or `Swarm` **`1-lane` sequential** under `isolationMode: single` (bounded Waves, fresh `implementer` per Wave) for net-new features/code or large-file context pressure | `0-1` | `low` / `medium` effort (promote `commander` / `auditor` to high effort or `heavy` band if high-risk/cross-OS); diff-scoped auto mutation; 2-stage audit; R2+ **Full Re-audit** |
| Normal risk AND (`11-20` files with `2-3` independent domains, OR `21-30` files with `2` independent domains) | `2` parallel lanes (`Swarm`) | `2` | `medium` effort; diff-scoped auto mutation; 2-stage audit; R2+ **Full Re-audit** |
| `21-30` files with `3` independent domains, OR `11-30` files with `2-3` independent domains AND high-risk / cross-OS | Up to max `3` parallel lanes (`min(independent domains, 3)`) | `2-3` | High reasoning effort or `heavy` band (explicit `heavy` or `0`-hop ceiling model per `### Model Strength Bands`) for `commander` / `auditor`; diff-scoped auto mutation; 2-stage audit; R2+ **Full Re-audit** |
| `> 30` files (hard split ceiling `30-50` files; `modified + planned net-new`) OR `>= 4` independent domains | Do not expand parallelism; split at Stage 1 / Phase 0 **PR Split Gate** (`decide`) | Fan-out for split sizing only | Split into sequential PRs |

### Repository Scale & Build Heaviness (Isolation Mode Selection)

- **`single` (`1-lane` sequential `Swarm`)**: default for net-new features/code and parent context protection — delegating bounded `Wave 0 -> Wave 1 -> ...` slices sequentially (`maxParallelLanes: 1`, fresh `implementer` per Wave) directly in the main worktree (zero worktree or parallel-merge overhead).
- Default **`git worktree`**: when parallel lanes are active and worktree creation + initial test startup completes within `<= 30s` ("1 worktree = 1 writer").
- Fallback **`disjoint_scope`**: when heavy rebuilds or dependency re-installs exceed `> 1 min` (e.g., large monorepos with `> 1,000-3,000` total files) OR in non-Git environments — strict edit-only parallelism (parallel lanes perform only scoped edits plus optional pure single-file static/syntax checks touching neither shared test state nor `.git`, deferring shared verification and any mutation pass to a single post-join `implementer` pass; in non-Git repos, `commander` supplies a read-only file-list & before/after diff snapshot instead of `git add -N .` / `git diff HEAD`).

### Vertical-Slice Lane Principle

- Default to **vertical slices** (`1 lane = 1 feature or subsystem`, completing both implementation and its unit tests inside the same `git worktree`), rather than horizontal splits (implementation ∥ tests).
- Lock shared types, schemas, SSOTs, and inter-lane contracts first in **Wave 0** (single `implementer`) before launching Wave 1+ vertical-slice lanes.

## Quantitative Escalation Rules (Swarm 2-Trigger × 2-Axis)

Every new task starts at `escalationLevel: 0`, `attempts: 0`, `consecutiveSameCauseFailures: 0`, `cumulativeFailures: 0`, and `escalationAxis: null`. **Failure-counting unit**: counters track **completed failed verification-gate rounds and audit rejections** — NOT routine local syntax/lint fixes resolved inside one edit cycle before handoff/verification completion. Resumed tasks after `decide` or re-decomposed child tasks MUST set `parentTaskId` (on splits) and **inherit `attempts`, `cumulativeFailures`, and `escalationLevel: 2`** — never reset to `0`.

### 1. Deterministic 2-Trigger × 2-Axis Escalation (`STATUS: ESCALATE`)

- **Audit-Loop Circuit-Breaker Precedence**: **2 consecutive audit rejections in the same category** OR **non-convergence at round 3** ALWAYS take precedence over Trigger B (`0 -> 1` seat upgrade) and escalate directly to human **`decide`** immediately.
- **At `escalationLevel == 0` (`0 -> 1` upgrade)**: Either **Trigger A** (`consecutiveSameCauseFailures >= 2` on `lastFailureCause`) OR **Trigger B** (`cumulativeFailures >= 2`, only when audit-loop circuit breakers have NOT fired) fires `STATUS: ESCALATE` immediately.
- **At `escalationLevel == 1` (`1 -> 2` triage -> human `decide`)**: **Any subsequent verification-gate failure or audit rejection** fires `STATUS: ESCALATE` immediately (zero further retries at `escalationLevel == 1`).

When the predicate fires, the worker outputs **`STATUS: ESCALATE`** on line 1 and returns to `commander`. While `attempts < 5`, `commander` increments `escalationLevel` by `+1` (`0 -> 1 -> 2`), resets `consecutiveSameCauseFailures` to `0`, and preserves `cumulativeFailures`:

| Transition | Deterministic Action |
| --- | --- |
| **`0 -> 1` (Single 2-Axis Upgrade of the Failing Seat)** | Applies only when no audit-loop circuit breaker escalated directly to `decide`. Upgrade **only the failing seat** (never `commander`; in parallel partial failure, preserve passing lanes and retry only the failed lane) once via one of **2 axes**, resolving and persisting `modelBand` (`light` \| `medium` \| `heavy` per `### Model Strength Bands`), `escalationAxis` (`reasoning_effort` \| `model_tier`), and `assignedModel` in `tasks.json`: (1) **`light` / `medium` bands** — prioritize **`model_tier`** first (`~/.agent-trunk/model-map.md` `## Two-Failure 0 -> 1 Escalation Mapping` when configured, or `flash -> inherit -> pro`); (2) **`heavy` band** (or tight budgets / no higher model with reasoning headroom) — prioritize **`reasoning_effort`** first. If neither axis has an available target, forbid same-configuration retry and transition directly to `triage` -> human `decide`. |
| **`1 -> 2` (Brief / Spec Problem -> Triage -> Human `decide`)** | Never escalate sub-worker models again (never assign a commander-only flagship model to sub-workers). Treat immediately as a brief/spec/design defect: package `lastFailureCause`, reproduction commands, and tried approaches in `handoff.md`, return to `commander` triage, and emit an async human **`decide`** packet to `STATE.md` (or re-decompose only on obvious internal brief ambiguity, inheriting `attempts`, `cumulativeFailures`, and `escalationLevel: 2`). |

### 2. Lineage Hard Cap & Async Stop Contract

- **Lineage-Wide Hard Cap (`attempts >= 5`)**: Governs the entire task lineage across `decide` resumptions and re-decompositions; retries stop unconditionally at `attempts >= 5`.
- On `attempts >= 5`, `budgetCap`, or `STATUS: BLOCKED`, **only `commander`** (or parent in `Single`) updates `~/.agent-trunk/state/<project-slug>/tasks.json` (`status: "blocked"` with `blocker` populated) and appends asynchronously to project-root `STATE.md` without blocking unrelated tasks.
- Ad-hoc guessing or suppression (`any`, casts, skipped tests, disable annotations) is forbidden; when the same failure occurs 2+ times, add a deterministic regression test or static sensor in the same PR (per `model-routing.md` & `principles.md`).
