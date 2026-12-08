---
name: lamp
description: Two-stage task decomposition and delivery hub (During layer). Stage 1 builds a self-contained Execution Brief (Goal, scope, check, PR split) with entry confirmation for unplanned requests; Stage 2 executes via Contract-only export, Single (light existing edits), or Swarm (1-lane bounded-Wave default for net-new features/code, or parallel) with economy/full budget profiles, phased primary verification, consolidated Sealed Independent Audit, Judge Report, and STATE.md.
---

# lamp

Two-stage **Task Decomposition & Realization Hub** (the **During / In-PR** layer of the 9-skill lifecycle: `till-repo` [Before] -> `lamp` + **Landscaper (Heavy Harness — internal `Swarm`)** roles [During] -> `evolve-trunk` / `grow-roots` [After / Periodic]). Stage 1 turns requirements into a self-contained, provider-agnostic **Execution Brief (Prompt)**; Stage 2 either exports that Brief or delivers it end-to-end through primary verification, consolidated **Sealed Independent Audit**, exit human gate, and Judge Report. Follow global Rules (`principles.md`, `model-routing.md`, `roots.md`), optional on-demand `~/.agent-trunk/model-map.md`, `references/stage1-interop.md` (Stage 1 host-native interoperability SSOT), and `commander/references/swarm-routing.md` for authority invariants, End-to-End Output Ownership & Mechanical Resolution, `budgetProfile` (`economy` default | `full`), No Mid-Run Human Bottleneck, and escalation rules.

## Entry Modes & Overrides

Treat the input following this skill invocation (or referenced files / an approved `/plan`) as requirement notes. Users may explicitly specify `economy` / `full`, Stage 2 mode (`Contract-only`, `Single`, or `Swarm`), or "execute as-is".

- **Unplanned / Ambiguous Requirements (Mandatory Stage 1 Confirmation)**: Always run Stage 1, present the 1-page **Execution Brief** (Goal, constraints, `scope`, `check`, PR split, and proposed Stage 2 mode), and pause once at entry for user confirmation before editing files.
- **Pass-Through to Stage 2**: Skip Stage 1 confirmation only for (1) an already-approved `/plan`, (2) a clear, concrete single bug fix, or (3) an explicit user instruction to "execute as-is".
- **Bidirectional UI Command Handoff**: Host UI slash commands cannot be invoked programmatically. On deeply ambiguous or architecture-heavy requests, suggest the host's native deep-interview or planning slash command once at entry (proceeding directly in Stage 1 if declined); when entering from an approved `/plan` or interview output, ingest settled decisions directly into the Execution Brief without re-asking (`references/stage1-interop.md`).
- **No Mid-Run Human Bottleneck**: Once Stage 2 begins, run autonomously without mid-run approval pauses or manual copy-paste waiting. Human checkpoints live only at **entry** (Stage 1 Brief / PR Split Gate) and **exit** (Judge Report / PR approval), plus asynchronous stops to `STATE.md` if `budgetCap`, `attempts >= 5`, or an unresolvable blocker hits.

## Stage 1: Execution Brief & Design / PR Split Gate (Core)

1. **Restate Goal & Separate Process**: For unplanned or open-ended requests, **restate the Goal in your own words** (1-3 sentences, zero implementation steps), separate **Goal** from **Process**, simplify via subtraction-first, and record any dropped steps in the Judge Report.
2. **Interactive Clarification (Host-Native Question Protocol — `references/stage1-interop.md`)**:
   - Zero external dependencies. When genuine user decisions remain, prefer the host's native structured question tool if interactive and enabled in the current mode (`1-3` questions, `2-4` options, recommended first).
   - Otherwise fall back to **strictly 1 question per turn** with numbered options (recommended first) — never dump a bulk multi-question Markdown wall. Obey active host mode constraints and never invoke question tools from nested subagents or headless/automated runs (record Brief assumptions or emit async `STATE.md` `decide`).
3. **External Skill Chaining (`SKILL.md` — `references/stage1-interop.md`)**:
   - Discover and load host-installed external skills on demand via native lookup or file read (never hardcode host paths) during Stage 1 or Stage 2, distilling outputs into Execution Brief fields or `handoff.md` Evidence Packet facts (`path:line`).
   - External skills extend domain capability only and never override `principles.md` safety boundaries, `model-routing.md` Four Authority Invariants, unmodified Execution Proof, or Sealed Independent Audit (`AUDIT.md`).
4. **Scope Sizing & PR Split Gate**:
   - In `economy` (default), read small known targets directly (`investigator` = `0`; spawn `1` read-only `investigator` for broad or large-file reads so raw file dumps never pollute parent context). In `full`, fan out read-only `investigator` workers (`flash`) by independent concern to **measure the blast radius** (**`modified + planned net-new`** files, independent domains, build/test startup heaviness).
   - Map `modified + planned net-new` measurements onto `commander/references/swarm-routing.md` **Change Scale Defaults** (`economy`: `1-16` files [`1-3` domains] of **light existing-code edits only** [bug fixes, docs/config, small refactors; no net-new feature / new implementation code or large-file pressure] -> `single`; `1-16` files [`1-3` domains] with **any net-new feature / new implementation code** or large-file edits, OR `17-30` files [`1-3` domains] -> `Swarm` `1-lane` sequential under `isolationMode: single` with bounded Waves [fresh `implementer` per Wave; optional max `2` parallel lanes only for `17-30` files with `2-3` domains]; `full`: `1-10` -> `single` for light existing edits or `1-lane` sequential for net-new features/code & large-file pressure, `11-20` + `2-3` domains or `21-30` + `2` domains -> `2` lanes, `21-30` + `3` domains or `11-30` + `2-3` domains + high-risk/cross-OS -> up to `3` lanes [`min(independent domains, 3)`] with high reasoning / `heavy` band [`0`-hop ceiling model per `commander/references/swarm-routing.md`]; `isolationMode: single` for 1-lane sequential vs `git worktree <= 30s` vs `disjoint_scope > 1 min` / non-Git; **vertical-slice** lane default: `1 lane = 1 feature or subsystem` after Wave 0 SSOT lock). Record rationale in Judge Report whenever deviating.
   - **PR Split Gate Triggers**: (a) multiple independent themes, (b) structural refactor mixed with feature/migration, or (c) `> 30` total planned files (`modified + planned net-new`; hard split ceiling `30-50` files), `>= 4` independent domains, or oversized `tier2_final` scope unlikely to converge cleanly in one PR. When triggered, stop at Stage 1 under human gate `decide` (default `hold`, resume only via structured packet; do not register unapproved tasks in `tasks.json`) presenting: (1) dependency-ordered split (`PR 1 -> PR 2 -> ...`), (2) recommended minimal **PR 1** scope, and (3) single-PR comparison only when warranted. After approval, execute **only PR 1's scope** in this session; start PR 2+ in a fresh session after PR 1 merges.
5. **Output Execution Brief & Select Stage 2 Mode**: Present one self-contained Brief (transferable to any session or provider):

```markdown
## Execution Brief (Stage 1 Contract)
- Goal: <1-3 sentences in your own words, no implementation steps>
- Budget Profile / Mode: economy (default) | full  /  Single (light existing edits) | Swarm (1-lane default for net-new code) | Contract-only
- Isolation / External Audit Tier: single | worktree | disjoint_scope  /  tier0_skip | tier1_budget | tier2_final
- Scope (permitted paths): <disjoint files/modules>
- Check (verification & minimal test plan): <exact commands from AGENTS.md / contract>; test scope: `existing suite only` OR `<1-few minimal boundary/auth/state/regression cases in existing suite per roots.md Testing Discipline>`
- Todo (N items): <1/N .. N/N ordered end-to-end milestones>
- Constraints & PR Split: <absolute rules, non-goals, PR 1 boundary if split>
- Stage 2 Choice: (1) Export contract only & stop | (2) Single (light existing edits / bug fixes / docs) | (3) Swarm (1-lane default for net-new features/code / opt-in / full)
```

## Stage 2: Selected Execution Path

| Stage 2 Option | Execution Tier | When to Use & Shape |
| --- | --- | --- |
| **1. Contract-Only** | `N/A` (export) | Output the standalone Execution Brief above and stop immediately so it can be run in another session or provider |
| **2. Single** | `Single` | For light existing-code changes only (bug fixes, docs/config, small refactors; no net-new feature or new implementation code). Parent assumes sole `implementer` writer seat (skip `tasks.json` and extra worker overhead) -> Phased primary verification (unmodified Execution Proof) -> Consolidated Sealed Independent Audit (never self-audits) -> Judge Report |
| **3. Swarm** | `Swarm` | Default for net-new features / new implementation code, `17-30`-file work, or large-file edits (`1-lane` sequential under `isolationMode: single` with bounded Waves — fresh `implementer` per Wave so neither parent nor one worker overflows), explicit user opt-in, OR large/high-risk work under `full`. Launches `commander` (`~/.agent-trunk/state/<project-slug>/tasks.json`, `schemaVersion: "2.2"`) -> Scoped `investigator` -> Wave 0 SSOT lock + bounded Wave 1+ vertical-slice `implementer` lanes (`single` / `worktree` / `disjoint_scope`) -> Phased primary verification -> Consolidated Sealed Independent Audit -> Judge Report |

### Overall Todo & Progress Heartbeat (MUST — `Single` & `Swarm`)

- At Stage 2 start (both `Single` and `Swarm`), output the full overall checklist (`[ ] 1/N .. N/N`) derived from the Stage 1 `Todo (N items)` contract.
- Emit a plain, provider-agnostic 1-2 line `[Progress k/N]` heartbeat at every phase transition, before running long verification suites, and before launching any subagent — stating the completed item, the next item, and (for subagent launches) `Role` / `Mode` / input summary.

### Phase 1-2: Contracts & State (`Swarm` Only)

- Lock shared types, schemas, and SSOT in **Wave 0** (single `implementer`), then split remaining implementation into bounded **Wave 1+** vertical-slice tasks (fresh `implementer` per Wave; never dump all net-new codegen into one worker; `economy`: `1-lane` sequential under `isolationMode: single` by default, optional max 2 parallel lanes only when `> 16` files + `>= 2` independent domains; `full`: up to 3).
- Register tasks in `~/.agent-trunk/state/<project-slug>/tasks.json` (schema: `commander` skill's `references/tasks.schema.json`, `schemaVersion: "2.2"`). Include all 4 required fields (`unit / check / scope / lane`), `wave`, and `humanGate`:

```markdown
### Task T1: <task name>
- Wave: 0 | 1 | ...  |  Lane: `lane-a`  |  Human Gate: `auto` | `notify` | `approve` | `decide`
- Goal / Unit: <1-2 sentence objective> / <atomic deliverable>
- Check: `<typecheck / lint / test commands>` exit 0
- Scope: `path/to/file` (new/edit)
- Constraints: Conform to Wave 0 interfaces; follow `roots.md`; never edit outside `Scope`, `tasks.json`, or `STATE.md`.
- If blocked: Stop editing; emit `STATUS: ESCALATE` (per `commander/references/swarm-routing.md`) or `STATUS: BLOCKED` on line 1, fill `handoff.md` Section 5, and exit.
```

### Phase 3: Implementation & Primary Verification

- **Single**: Parent implements all scoped changes and tests directly as sole writer, applying End-to-End Output Ownership & Mechanical Resolution per `principles.md` and `roots.md` Testing Discipline (execute the Stage 1 minimal test plan; avoid redundant tests). Omit per-PR automatic diff-scoped mutation in `economy`; enable diff-scoped mutation in `full`. If actual `modified + new` scope, net-new codegen, or parent context pressure grows beyond `Single` bounds mid-run, stop expanding in parent — checkpoint completed work and either delegate remaining items to `Swarm` (`1-lane` sequential) or stop at a clean PR 1 boundary (`STATE.md`).
- **Swarm**: Execute Wave 0 -> bounded Wave 1+ vertical-slice lanes sequentially in the main worktree (`isolationMode: single`, `maxParallelLanes: 1`, fresh `implementer` per Wave) or in parallel under `git worktree` (default `<= 30s`) or `disjoint_scope` edit-only fallback (`> 1 min` heavy-rebuild or non-Git; parallel lanes return `Verification: Deferred to post-join verification (disjoint_scope fallback)` and run one post-join verification pass via one `implementer` seat). On partial failure, preserve passing lanes and retry only the failed lane per `commander/references/swarm-routing.md` (`0 -> 1` failing seat only; `1 -> 2` brief/spec -> triage -> async `decide`).
- **Phased Verification & Same-PR Mechanical Resolution**: Run **full `AGENTS.md` verification** (lightweight -> heavyweight; independent suites may run in parallel; a declared `Fast Path` legitimately skips heavy suites only when the whole diff stays within its paths) after initial implementation/integration and again before final gate convergence. During intermediate fix rounds, run fast static checks + impacted `check` commands (lineage hard cap `attempts >= 5`; zero suppression). Whenever fixing an audit finding or recurring bug, close it mechanically in the same PR (minimal addition to existing types/schemas/tests or static sensor); record cross-project trunk candidates in the Judge Report for `evolve-trunk`. Retain unmodified Execution Proof (`rtk --tee` when RTK is installed).

### Phase 4: Consolidated Pre-Completion Sealed Independent Audit

- Prepare a compact read-only handoff at `commander` / parent: in Git repos run `git add -N .` and supply `git diff --stat`, the changed file list, `git diff HEAD`, `scope` / `unit` / `check`, and unmodified Execution Proof (in non-Git repos supply a read-only file-list & before/after diff snapshot + Execution Proof) so the auditor starts directly on changed surfaces and impacted callers/docs without unrelated full-repo sweeps.
- Re-evaluate `externalAuditTier` monotonically upward per `model-routing.md` if diff size, risk surface, internal failures, or gate outcomes escalate risk.
- Run **once as a consolidated gate** after all implementation is integrated and primary verification passes:
  - **`economy` (default)**: Tier 0 (incl. diffs confined to `AGENTS.md` `Audit-Exempt Paths`) -> **0 subagents**: the 0-failure unmodified Execution Proof is the gate (zero wait, zero extra tokens). Tier 1 / Tier 2 -> **direct sealed external audit (`AUDIT.md`) as the single main gate**, omitting internal `auditor` and separate `consistency` subagents (`AUDIT.md` Criterion 5 covers surrounding code, callers, and doc consistency in 1 pass; reserve separate `consistency` for `full`).
  - **`full`**: 2-stage defense — internal `auditor` (inside `scope`) ∥ conditional `consistency` (outside `scope`) -> sealed external audit (`AUDIT.md`; Tier 1 allows Parallel ③, Tier 2 sequential after internal gates pass; unsealed only at `commander` join).
- **Environment-Capability Sealed Backend (Zero Human Waiting)**: **Cross-Vendor Sealed** is strongly recommended (not mandatory) and auto-preferred wherever hosts seamlessly connect to cross-vendor models via native multi-vendor subagents or official protocols such as ACP (Agent Client Protocol); on cloud/single-vendor hosts without seamless cross-vendor connectivity, never use grey-area CLI piping or manual copy-paste waiting — auto-complete via **Same-Vendor Sealed** (fresh non-forked distinct-family/higher-tier or same-model) and record `Sealed Backend` in Judge Report.
- **Rejections & R2+ Re-check**: Route code defects to `implementer` in **structured verdict-only** format (mandatory 1-line `Proof` per finding; no reasoning trace or fix proposals) and spec/doc contradictions (2 verbatim quotes) to `commander` triage. Re-audit in a brand-new, non-forked session: localized fixes (`economy` default) use **Delta Re-check** (`prior findings + fix-diff + Execution Proof`); contract/spec/wide-impact fixes or `full` require **Full Re-audit** (max 3 rounds; 2 consecutive same-category rejections or round-3 non-convergence escalate directly to human `decide`).
- Apply exit `humanGate` (`auto` / `notify` / `approve` / `decide`) and transition to `done` only when `evidenceAttached == true`.

### Phase 5: Judge Report Output

```markdown
# Judge Report

## Goal, Profile & Gate Decisions
- Budget Profile: economy / full
- Execution Tier: Single / Swarm (routing variant)
- Isolation Mode: single / worktree / disjoint_scope
- Scale Defaults Deviation: ... (`None` if defaults applied)
- External Audit Tier: tier0_skip / tier1_budget / tier2_final
- Sealed Backend: cross-vendor (<model>) | same-vendor (<model>, single-vendor/cloud fallback)
- R2+ Audit Mode: N/A (R1 pass) | delta-recheck | full-reaudit
- Human Gate: auto / notify / approve / decide
- Goal: ...
- Dropped steps: ... (`None` if none)
- Adopted route: ...

## Summary of Changes
- `path/to/file` -- summary of change

## Contract Fulfillment (Swarm only)
| Task | Role | Unit | Check | Result |
| --- | --- | --- | --- | --- |
| T1 | implementer | ... | `...` | Passed / Failed (reason) |

## Verification Results (Unmodified Execution Proof)
- Command, exit code, and raw trailing output lines (`rtk --tee` or direct raw output)
- Unverified Paths / Pre-Existing Out-of-Scope Debt: ... (`None` if none)
- Internal `auditor` (inside `scope`): verdict / Skipped (`economy` Tier 0, 0 subagents) / Omitted (`economy` Tier 1/2 direct external gate)
- Conditional `consistency` (outside `scope`): CONSISTENT / Omitted (`economy` 1-pass via `AUDIT.md`) / Skipped (conditional) / verdict
- Sealed External Audit (`AUDIT.md`): tier, `Sealed Backend`, verdict

## Gardener / Sensor-First Patch & Trunk Candidates (`evolve-trunk` Handoff)
- In-PR mechanical fix / regression test / sensor added: ... (`None` if not applicable)
- Cross-project trunk / `--extra-dir` candidates (for `evolve-trunk`): ... (`None` if none; when >= 1, also appended to `<AGENT_TRUNK_HOME>/evolution/backlog.md`)
```

- **Evolution Backlog Persistence (MUST when candidates >= 1)**: Whenever `Cross-project trunk / --extra-dir candidates` contains `>= 1` item (not `None`), append one structured section per candidate starting with an H2 heading matching `## [YYYY-MM-DD] <summary>` (followed by repo/branch, concrete evidence, and proposed scope/destination; outside fenced code blocks) to `<AGENT_TRUNK_HOME>/evolution/backlog.md` (default `~/.agent-trunk/evolution/backlog.md`, creating parent directories/file if absent) so zero learnings are dropped and the zero-token `Stop` hook (`stop-backlog.{sh,ps1}`) can count pending entries deterministically.
- **User-Controlled `evolve-trunk` Post-Process & Zero-Token `Stop` Hook**: Under `economy` (default), append to `evolution/backlog.md` and output a 1-line exit reminder only; when wired via `Stop` hook, `stop-backlog.{sh,ps1}` counts `## [YYYY-MM-DD]` entries at zero token cost and notifies once pending count reaches `backlogThreshold` (default `3`, configurable via `config.json` / `AGENT_TRUNK_BACKLOG_THRESHOLD`). Under `backlogAutoTrigger: "evolve"` (explicit opt-in; never auto-looping when `stop_hook_active == true`), `full`, or explicit per-run opt-in, run `evolve-trunk` as a post-process after Phase 5 completes — preserving its write-approval gate unless the user explicitly permits automatic writes.

---

## Stopping on Escalation / Async Budget Circuit Breaker (`STATE.md`)

On `STATUS: BLOCKED`, `attempts >= 5`, `budgetCap`, audit-loop cap, or an `approve`/`decide` hold, **only `commander`** (or parent in `Single`) updates `~/.agent-trunk/state/<project-slug>/tasks.json` (`Swarm` after registration: `status: "blocked"` with `blocker` populated; never register unapproved Stage 1 PR Split Gate holds) and appends to project-root `STATE.md` without removing existing sections:

```markdown
## [T1 | Stage 1] <task or split gate name> -- BLOCKED / HOLD (YYYY-MM-DD HH:MM)
- Human Gate: approve (4h hold) | decide (24h hold)
- Contract: Summary of Unit / Scope / Lane
- Current status: Completed work and modified (uncommitted) files
- Blocker / Decision Trigger: Missing spec, design call, budget cap, or failing command with repro
- What was tried: Investigations/fixes attempted and their results
- Options & Evidence Links: Option A / Option B with `path:line` evidence and recommendation
- How to resume: Structured response packet required (never prose); unrelated tasks continue unaffected
```

Do not guess, auto-approve, roll back completed tasks, or block unrelated tasks. Output the Judge Report referencing `STATE.md` and exit; delete the resolved section upon structured resumption.
