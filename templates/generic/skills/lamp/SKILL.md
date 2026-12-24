---
name: lamp
description: Default entry skill for code, config, and docs implementation, refactoring, and non-trivial fixes (During layer) — invoke BEFORE editing files so read-only Stage 1 aligns requirements and confirms an Execution Brief before ending the turn; Stage 2 delegates implementation to the active host/orchestrator, enforces deterministic verification with unmodified Execution Proof, and closes with a board-external Sealed Independent Audit (AUDIT.md), Judge Report, and evolution backlog handoff.
---

# lamp

**Sandwich Task Delivery Hub** (the **During / In-PR** layer of the 4-skill lifecycle: `till-repo` [Before] -> `lamp` [During] -> `evolve-trunk` / `grow-roots` [After / Periodic]). `lamp` locks the **entry** (requirements alignment and PR split) and **exit** (deterministic verification + conditional Goal & Consistency pre-gate + board-external Sealed Independent Audit), while delegating implementation model routing and optional parallelism to the active host. Follow global Rules (`principles.md`, `model-routing.md`, `roots.md`), `references/stage1-interop.md` (Stage 1 host-native interoperability SSOT), `references/consistency-audit.md` (Gate 2a Goal & Consistency pre-gate), and optional `auditModel` in `~/.agent-trunk/config.json`.

## Entry Modes & Overrides

Treat the input following this skill invocation (or referenced files / an approved `/plan`) as requirement notes. Users may explicitly request `Contract-only` export or "execute as-is".

- **Unplanned / Ambiguous Requirements (Mandatory Read-Only Stage 1 & Turn-Yield Gate)**: Stage 1 is strictly **read-only** across every host (including planner/executor orchestrators). Run Stage 1 (1-round Standard clarification for light ambiguity, or automatic multi-turn **Auto Deep Interview** on design-heavy tasks until branches converge), present the 1-page **Execution Brief** (`Goal`, `scope`, `check`, `Todo`, `Execution Topology`, PR split, and initial `externalAuditTier`), and **end your turn to wait for user confirmation** before editing files, running mutating commands, or handing implementation off to an executor — never emit Stage 1 questions or the Brief and start editing in the same turn. This entry gate prevents 2nd-PR overconfidence and gives host orchestrators a clean planning -> execution transition.
- **Pass-Through to Stage 2 (Strict Exceptions Only)**: Skip Stage 1 confirmation only for (1) an already-approved `/plan`, (2) a trivial, single-spot unambiguous fix with zero design, contract, or scope choices, or (3) an explicit user instruction to "execute as-is". Never use pass-through to bypass consultation on features, refactors, multi-file work, or ambiguous requests.
- **Bidirectional UI Command Handoff**: Host UI slash commands cannot be invoked programmatically. On deeply ambiguous or architecture-heavy requests, you may suggest an optional host deep-interview or planning slash command once at entry, while staying ready to run Stage 1's portable **Auto Deep Interview** directly without host lock-in; when entering from an approved `/plan` or interview output, ingest settled decisions directly into the Execution Brief without re-asking (`references/stage1-interop.md`).
- **No Mid-Run Human Bottleneck**: Once Stage 2 begins, run autonomously without mid-run approval pauses or manual copy-paste waiting. Human checkpoints live only at **entry** (Stage 1 interview & Brief / PR Split Gate) and **exit** (Judge Report / PR approval), plus asynchronous stops to `STATE.md` if `attempts >= 5` or an unresolvable blocker hits.

## Stage 1: Entry Execution Brief & PR Split Gate

1. **Restate Goal & Separate Process**: For unplanned or open-ended requests, **restate the Goal in your own words** (1-3 sentences, zero implementation steps), separate **Goal** from **Process**, simplify via subtraction-first, and record any dropped steps in the Judge Report.
2. **Interactive Clarification & Auto Deep Interview (Host-Native Question Protocol — `references/stage1-interop.md`)**:
   - Zero external dependencies and zero vendor lock-in. Inspect observable codebase facts first; ask only genuine user decisions.
   - Prefer the host's native structured question tool if interactive and enabled in the current mode (`1-3` questions, `2-4` options, recommended first); otherwise fall back to **strictly 1 question per turn** with numbered options (recommended first) — never dump a bulk multi-question Markdown wall. Obey active host mode constraints and never invoke question tools from nested subagents or headless/automated runs (record Brief assumptions or emit async `STATE.md` `decide`).
   - **Auto Deep Interview (multi-turn)**: For minor ambiguity, use 1 round and emit the Brief. Automatically iterate across turns inside Stage 1 when design is heavy (architecture/data-model/state/contract tradeoffs, high-risk surfaces, cross-domain scope where boundaries decide PR split or parallel workstreams, new runtime/subsystem additions, explicit user request, or chaining an interactive interview skill), letting each turn build on prior answers until unresolved branches converge or the user signals to proceed. If the repository includes a Polar Star / architecture map (e.g., `.agents/rules/polar-star.md`), align boundaries/SSOT and plan same-PR updates to that map and `AGENTS.md` verification commands when direction or runtimes expand.
3. **External Skill Chaining (`SKILL.md` — `references/stage1-interop.md`)**:
   - Discover and load host-installed external skills on demand via native lookup or file read (never hardcode host paths) during Stage 1 or Stage 2. When chaining an interactive interview/discovery external skill, run its multi-turn loop to convergence inside Stage 1 before distilling outputs into Execution Brief fields or compact `path:line` evidence.
   - External skills extend domain capability only and never override `principles.md` safety boundaries, `model-routing.md` Four Authority Invariants, unmodified Execution Proof, or Sealed Independent Audit (`AUDIT.md`).
4. **Scope Sizing, Execution Topology & PR Split Gate**:
   - Read small known targets directly; for broad or large-file reads, optionally spawn `1` read-only exploration subagent (`light` / `flash` abstract tier; map-only `path:line` pointers, no raw file dumps) to **measure the blast radius** (`modified + planned net-new` files and independent domains).
   - Use resolved design boundaries and dependencies to decide **Execution Topology**: default to `single-session`; recommend `host-native parallel (<independent workstreams>)` only when genuinely independent write surfaces warrant parallel execution in Stage 2.
   - **PR Split Gate — Theme Triggers (split stays default)**: (a) multiple independent themes or (b) structural refactor mixed with feature/migration — regardless of file count, these stay a review-unit problem that parallelism cannot fix.
   - **PR Split Gate — Size Signal (3-option decision, not a hard cap)**: (c) `> 30` semantic planned files (`modified + planned net-new`) or `>= 4` independent domains, or oversized `tier2_final` scope unlikely to converge cleanly in one PR. Count mechanical/homogeneous changes (renames, codemods, generated files, lockfiles, i18n catalogs) separately and exclude them from the `30` threshold only when the Brief lists their count and reason. Size measures reviewability and audit convergence, not execution capacity, so subagent availability alone never waives it.
   - **Gate Decision**: When triggered, stop at Stage 1 under human gate `decide` (default `hold`, resume only via structured packet) presenting, recommended first: (1) dependency-ordered split (`PR 1 -> PR 2 -> ...`) with a recommended minimal **PR 1** scope (default for theme triggers), (2) **single PR + host-native parallel workstreams** (size signal only; requires disjoint write surfaces and a shared contract — types/schemas/interfaces — fixed by the parent first), or (3) single PR, single-session (size signal only). After approving a split, execute **only PR 1's scope** in this session; start PR 2+ in a fresh session after PR 1 merges.
5. **Output Execution Brief & Confirm Entry**: Present one self-contained Brief (transferable to any session or provider), then stop and yield the turn until the user confirms:

```markdown
## Execution Brief (Stage 1 Contract)
- Goal: <1-3 sentences in your own words, no implementation steps>
- External Audit Tier: tier0_skip | tier1_budget | tier2_final
- Scope (permitted paths): <files/modules>
- Check (verification & minimal test plan): <exact commands from AGENTS.md / contract>; test scope: `existing suite only` OR `<1-few minimal boundary/auth/state/regression cases in existing suite per roots.md Testing Discipline>`
- Todo (N items): <1/N .. N/N ordered end-to-end milestones>
- Execution Topology: single-session (default) | host-native parallel (<independent workstreams>)
- Constraints & PR Split: <absolute rules, non-goals, gate decision (split -> PR 1 boundary | single PR + parallel | single PR), mechanical files counted separately (count + reason)>
- Stage 2 Choice: (1) Contract-only (export & stop) | (2) Execute (default)
```

## Stage 2: Implementation, Verification & Exit Sealed Audit

If the user selected **Contract-only**, stop after Stage 1. Otherwise execute autonomously:

### Overall Todo & Progress Heartbeat (MUST)

- At Stage 2 start, output the full overall checklist (`[ ] 1/N .. N/N`) derived from Stage 1 `Todo (N items)`.
- Emit a plain, provider-agnostic 1-2 line `[Progress k/N]` heartbeat at every phase transition, before running long verification suites, and before launching any subagent — stating the completed item, the next item, and (for subagent launches) `Role` / `Mode` / input summary.

### Phase 1: Host-Native Implementation & Primary Verification

- **Host-Native Execution**: Follow the agreed Execution Brief's **Execution Topology**: implement scoped changes directly in the parent session under the host's active model or orchestrator (`host-default`, e.g., planner/executor auto-routing), and do not build ad-hoc multi-worker orchestration loops. Launch host-native parallel tools (e.g., host `/swarm` or equivalent parallel workers) **only after Stage 1 agreement** when independent workstreams were confirmed in the Brief so host orchestrators shift cleanly from planning to execution. In parallel runs, the parent fixes the shared contract before fan-out, each worker passes its scoped `check` before handing back, and the parent runs full verification after integration followed by one consolidated audit (Phase 2).
- **End-to-End Ownership & Roots**: Follow `roots.md` (including Testing Discipline — execute the Stage 1 minimal test plan and avoid redundant tests) and `principles.md` End-to-End Output Ownership & Mechanical Resolution.
- **Phased Verification & Same-PR Mechanical Resolution**: Run **full `AGENTS.md` verification** (lightweight -> heavyweight; a declared `Fast Path` legitimately skips heavy suites only when every changed path stays within its paths) after implementation and again before final gate convergence. During intermediate fix loops, run fast static checks + impacted `check` commands (hard cap `attempts >= 5`; zero suppression). Whenever fixing an audit finding or recurring bug, add a minimal deterministic regression test or static sensor in the same PR — state `Threat Model` & `Non-Goals` (including where the true runtime/OS boundary lives) in code/header comments for any new or tightened sensor/guard, and never add unclosable ad-hoc parsers or speculative blacklists. Retain unmodified Execution Proof (`rtk --tee` when RTK is installed).

### Phase 2: Sequential Exit Gates — Gate 2a (Goal & Consistency) -> Gate 2b (Sealed Independent Audit)

- Prepare a compact read-only handoff: always include **Stage 1 `Goal` & settled design decisions (Execution Brief)**, `scope` / `check`, unmodified Execution Proof, and in Git repos run `git add -N .` to supply `git diff --stat`, the changed file list, and `git diff HEAD` (in non-Git repos supply a read-only file-list & before/after diff snapshot) so both gates verify intent fidelity and changed surfaces directly.
- Re-evaluate `externalAuditTier` monotonically upward per `model-routing.md` if diff size, risk surface, or failure loops escalate risk.
- Run sequentially after all implementation is integrated and primary verification passes:
  - **Tier 0** (incl. diffs confined to `AGENTS.md` `Audit-Exempt Paths`): **0 subagents** — skip both Gate 2a and Gate 2b; 0-failure unmodified Execution Proof is the gate (zero wait, zero extra tokens).
  - **Gate 2a — Conditional Goal & Consistency Pre-Gate (`references/consistency-audit.md`)**: Run **before** Gate 2b whenever `externalAuditTier == tier2_final`, Stage 1 ran **Auto Deep Interview**, OR the diff affects contracts, specs, schemas, config, public interfaces, ADRs, Polar Star, or docs. Launch **1 fresh, non-forked, 100% read-only verifier strictly outside any shared host `/swarm` message board** (`light` / `flash` on Tier 1; `medium` on Tier 2, reserving pinned `heavy` for Gate 2b). If it reports any Goal gap or outside-`scope` contradiction (mandatory 2-quote proof), fix, re-verify, and re-run Gate 2a **before** spending Gate 2b audit budget. Skip on R2+ when Gate 2a already returned `CONSISTENT` and subsequent Gate 2b fixes left `Goal`, design, contracts, specs, schemas, config, public interfaces, and docs untouched.
  - **Gate 2b — Sealed Independent Audit (`AUDIT.md`)**: Run once after Gate 2a returns `CONSISTENT` (or directly on routine Tier 1 without Gate 2a triggers) in **1 fresh, non-forked, 100% read-only auditor session strictly outside any shared host `/swarm` message board**. Never self-audit.
- **Sealed Backend Resolution (Zero Mid-Run Human Waiting)**: Auto-prefer **Cross-Vendor Sealed** whenever the host seamlessly connects to a distinct-vendor model (native multi-vendor subagents, ACP, or optional `auditModel` in `~/.agent-trunk/config.json`). On single-vendor or cloud hosts, never use grey-area CLI piping or manual copy-paste waiting — auto-complete via **Same-Vendor Sealed** (**Tier 1**: `light` / `flash` abstract tier; **Tier 2**: `heavy` pinned explicitly per invocation — the host's top-tier model at max reasoning effort; `inherit` only if the session model is already top-tier, never a planner/executor executor model or an env-defaulted subagent model) and record `Sealed Backend` (actual model + reasoning effort) in the Judge Report; if the host cannot pin a top-tier model, record that limitation instead of silently downgrading.
- **Rejections & R2+ Re-check (Minimal-Fix Brake)**: Fix every execution-proven defect (structured verdict-only with mandatory 1-line `Proof`) with the minimal fix for cited findings and a targeted same-PR regression test or static sensor — never add unrequested defensive blacklists or speculative hardening, and subtract or escalate to human `decide` when a requested check cannot close statically or expands the threat model. Re-run verification and re-audit in a brand-new non-forked session: localized fixes use **Delta Re-check** (`prior findings + fix-diff + unmodified Execution Proof`); contract/spec/wide-impact fixes require **Full Re-audit** (max 3 rounds; 2 consecutive same-category rejections or round-3 non-convergence escalate directly to human `decide`).

### Phase 3: Judge Report & Evolution Backlog

```markdown
# Judge Report

## Goal & Gate Decisions
- External Audit Tier: tier0_skip / tier1_budget / tier2_final
- Sealed Backend: N/A (Tier 0) | cross-vendor (<model>) | same-vendor (<actual model + reasoning effort>, Tier 1 light / Tier 2 pinned heavy; note any host pinning limitation)
- R2+ Audit Mode: N/A (R1 pass) | delta-recheck | full-reaudit
- Goal: ...
- Dropped steps: ... (`None` if none)

## Summary of Changes
- `path/to/file` -- summary of change

## Verification Results (Unmodified Execution Proof)
- Command, exit code, and raw trailing output lines (`rtk --tee` or direct raw output)
- Unverified Paths / Pre-Existing Out-of-Scope Debt: ... (`None` if none)
- Goal & Consistency Pre-Gate (Gate 2a): `CONSISTENT` | `Skipped (Tier 0 / no trigger)`
- Sealed Independent Audit (`AUDIT.md`, Gate 2b): tier, `Sealed Backend`, verdict (or `Skipped (Tier 0, 0 subagents)`)

## Gardener / Sensor-First Patch & Trunk Candidates (`evolve-trunk` Handoff)
- In-PR mechanical fix / regression test / sensor added: ... (`None` if not applicable)
- Cross-project trunk / `--extra-dir` candidates (for `evolve-trunk`): ... (`None` if none; when >= 1, persisted to opt-in `<repo>/.agents/evolution/backlog.md` if present, else `<AGENT_TRUNK_HOME>/evolution/backlog.md`)
```

- **Evolution Backlog Persistence (MUST when candidates >= 1)**: Whenever `Cross-project trunk / --extra-dir candidates` contains `>= 1` item (not `None`), append one structured section per candidate starting with an H2 heading matching `## [YYYY-MM-DD] <summary>` (followed by repo/branch, concrete evidence, and proposed scope/destination `project` / `private` / `public`; outside fenced code blocks) so zero learnings are dropped and `stop-backlog.{sh,ps1}` counts pending entries deterministically without double-counting:
  - **Opt-In Repo Backlog (Cloud-Safe SSOT)**: When `<repo>/.agents/evolution/backlog.md` already exists in the repository, append **all** `>= 1` candidates there (tagged with proposed scope) as the single destination so neither project nor cross-repo learnings vanish on ephemeral cloud VMs (do not duplicate the same entry into home; never auto-create `.agents/evolution/backlog.md` in repositories that have not opted in).
  - **Default Home Backlog**: Otherwise append to `<AGENT_TRUNK_HOME>/evolution/backlog.md` (default `~/.agent-trunk/evolution/backlog.md`, creating parent directories/file if absent), and note in the 1-line exit reminder that home storage is ephemeral on cloud VMs (opt into `.agents/evolution/backlog.md` or run `evolve-trunk` to persist across cloud sessions).
- **User-Controlled `evolve-trunk` Post-Process & Cloud-Safe Periodic Cadence**: By default, append to `evolution/backlog.md` and emit a 1-line exit reminder; `stop-backlog.{sh,ps1}` triggers when combined pending entries reach `backlogThreshold` (default `3`, `AGENT_TRUNK_BACKLOG_THRESHOLD`) OR when Git first-parent commits since the last governance/Polar Star commit (`AGENTS.md`, `AUDIT.md`, `.agents/rules`) reach `reviewCadence` (default `8`, `0` disables; `config.json` / `AGENT_TRUNK_REVIEW_CADENCE`). On hosts without a wired `Stop` hook (including ephemeral cloud VMs), run a quick zero-token cadence check at Judge Report time and include a 1-line `evolve-trunk` reminder when due. Under `backlogAutoTrigger: "evolve"` (explicit opt-in; never auto-looping when `stop_hook_active == true`) or explicit per-run opt-in, run `evolve-trunk` as a post-process after the Judge Report — preserving its write-approval gate unless automatic writes are explicitly permitted.

---

## Async Stop Contract (`STATE.md`)

On `attempts >= 5`, audit-loop cap, missing specs, or an unresolvable `approve`/`decide` hold, stop cleanly and append to project-root `STATE.md` without removing existing sections:

```markdown
## [Stage 1 | Stage 2] <task or split gate name> -- BLOCKED / HOLD (YYYY-MM-DD HH:MM)
- Human Gate: approve | decide
- Contract: Summary of Goal / Scope / Check
- Current status: Completed work and modified (uncommitted) files
- Blocker / Decision Trigger: Missing spec, design call, audit non-convergence, or failing command with repro
- What was tried: Investigations/fixes attempted and their results
- Options & Evidence Links: Option A / Option B with `path:line` evidence and recommendation
- How to resume: Structured response packet required (never prose)
```

Do not guess, auto-approve, or roll back completed work. Output the Judge Report referencing `STATE.md` and exit; delete the resolved section upon structured resumption.
