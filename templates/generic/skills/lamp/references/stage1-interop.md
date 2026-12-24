# Stage 1 Interoperability & Host-Native Protocol (On-Demand SSOT)

On-demand, host- and model-agnostic interoperability contract for `lamp` Stage 1 and Stage 2. Zero external dependencies: `lamp` delegates UI widgets, context compaction, model routing, and optional parallelism to the active host while enforcing portable Trunk invariants across every environment. Concrete host capability mappings live outside `templates/generic/` in `docs/host-interop.md`.

## Host-Native Interactive Question Protocol

Use this zero-dependency protocol whenever Stage 1 (or an entry gate) requires user clarification. Never introduce Python wrappers, TUI scripts, or custom CLI prompts.

1. **Priority 1 — Native Structured Question Tool**:
   - When the active host and mode expose a native structured question tool AND the session is interactive (not headless, automated cloud/background run, or nested subagent), invoke it directly.
   - Ask only genuine user decisions (requirements ambiguity, design tradeoffs, scope or PR split). Never ask for facts derivable from the codebase or trivial yes/no checks.
   - Keep each batch tight: `1-3` questions per turn, `2-4` concise options per question, with the **recommended option listed first**. Rely on the host UI's built-in `Other` / free-text input rather than adding a duplicate write-in option.
2. **Priority 2 — Sequential 1-Question-Per-Turn Fallback**:
   - When no structured question tool is available or enabled in the current mode — or when a native tool call fails due to mode or surface restrictions — ask **strictly ONE question per turn** with short numbered options (recommended option first) and wait for the reply.
   - **Never dump a bulk multi-question Markdown questionnaire** in a single turn.
   - If the active host mode prohibits textual multiple-choice menus, ask one concise plain-text question recommending the default and requesting confirmation or an alternative.
3. **Non-Interactive / Headless / Subagent Surfaces**:
   - Never invoke interactive question tools from nested subagents or headless/automated runs.
   - Resolve non-blocking details through explicit assumptions recorded in the Execution Brief; when a true blocker requires human input, emit an async `STATE.md` `decide` packet instead of stalling.

## Auto Deep Interview Protocol (Vendor-Agnostic)

Deep requirements alignment is self-contained inside Stage 1 so it works identically across every host without vendor lock-in or host-specific slash commands.

- **Mode Selection (Standard vs. Auto Deep Interview)**:
  - **Standard (1 round)**: Use for minor or localized ambiguity (`1-3` focused questions or `1` fallback question), then emit the Execution Brief.
  - **Auto Deep Interview (multi-turn)**: Automatically engage inside Stage 1 whenever any of the following hold: (a) architecture, data-model, state-transition, or public-contract design with coupled tradeoffs; (b) high-risk surfaces (security/auth, destructive ops, permission/trust boundaries) where wrong assumptions are costly; (c) cross-domain or multi-surface scope whose module boundaries determine **PR Split Gate** or **Execution Topology** (single-session vs. host-native parallel workstreams); or (d) an explicit user request for deep questioning or chaining an interactive external interview skill.
- **Iterative Decision-Tree Loop**:
  - Inspect observable codebase facts first; never ask for facts derivable from code.
  - Walk unresolved decision branches iteratively across turns — each turn shaped by the user's previous answer, using Priority 1 (native structured question tool) or Priority 2 (strictly 1 question per turn) with the recommended option first.
  - Probe only decisions that change design, scope, risk boundary, PR split, or execution topology.
- **Polar Star & Architecture-Expansion Check (Optional Anchor)**:
  - When the repository includes a Polar Star / architecture map (e.g., `.agents/rules/polar-star.md` or a map linked from `AGENTS.md`), read it during Auto Deep Interview (and whenever adding a new runtime, language, or subsystem) to check goal alignment, non-goals, component boundaries, SSOT ownership, and subtraction opportunities.
  - Polar Star is a living map, not a rigid ban: when a change intentionally expands architecture or shifts direction, include same-PR updates to the Polar Star and `AGENTS.md` verification commands in the Execution Brief to prevent silent drift.
- **Convergence, Topology Sizing & Single Entry Gate**:
  - Exit the interview loop once no material unresolved branches remain, or immediately when the user signals to proceed.
  - Use the resolved boundaries and dependency graph to decide both the **PR Split Gate** and **Execution Topology** (`single-session (default)` vs. `host-native parallel (<independent workstreams>)`, warranted only when independent write surfaces are confirmed). Theme triggers default to a split; a size-only signal becomes a 3-option human decision (split / single PR + host-native parallel / single PR), where the parallel option needs disjoint write surfaces and a parent-fixed shared contract.
  - Keep Stage 1 strictly **read-only** and **end the turn to wait for user confirmation** after presenting **one** consolidated Execution Brief — never combine Stage 1 questions or Brief output with file edits or host planner/executor handoff in the same turn. Multi-turn questioning stays strictly inside Stage 1 so Stage 2 preserves **No Mid-Run Human Bottleneck**.

## Bidirectional UI Command Handoff

Host UI slash commands (such as `/plan`, deep-interview commands, and context compaction commands) operate in the host UI layer and cannot be invoked programmatically by the agent. Bridge them cleanly at the entry boundary:

- **Upstream Recommendation (Entry Only)**: On large, open-ended, or architecture-heavy requests where the active host offers a dedicated deep-interview or read-only planning slash command, `lamp` may suggest running it once at entry — while remaining ready to run Stage 1's portable **Auto Deep Interview** directly if the user declines or the host has no such command.
- **Downstream Ingestion (Frictionless Intake)**: When the user enters `lamp` after an approved native `/plan`, an interactive interview transcript, or an external plan document, ingest the agreed Goal, constraints, `scope`, and `check` directly into the Stage 1 Execution Brief without re-asking settled decisions. Pass straight through to Stage 2 when entering from an already-approved `/plan`.

## External Skill Chaining Contract

`lamp` may discover and load any host-installed external skill (`SKILL.md`) on demand during Stage 1 or Stage 2. Five rules are mandatory:

1. **Native Discovery & On-Demand Load**: Discover and read external `SKILL.md` files through the host's native skill lookup or file read without hardcoding host-specific paths.
2. **Trunk Invariants Remain Non-Negotiable**: External skills extend domain capability only. They never override `principles.md` safety boundaries, `model-routing.md` Four Authority Invariants, unmodified Execution Proof, or pre-completion Sealed Independent Audit (`AUDIT.md`).
3. **Interactive Loop Completion**: When chaining an external skill designed for multi-turn interviewing or specification discovery, allow its questioning loop to run to convergence inside Stage 1 (using Priority 1/2 question protocol) before locking the Execution Brief — never truncate it to a single round solely to rush Brief output.
4. **Structured Result Ingestion**: Distill external skill findings or settled interview decisions into Stage 1 Execution Brief fields (`Goal` / `scope` / `check` / `Todo` / `Execution Topology`) or compact `path:line` evidence before resuming the `lamp` lifecycle.
5. **No Authority Escalation**: External skills invoked during exploration or implementation cannot self-audit or bypass the pre-completion Sealed Independent Audit gate.

## Trunk vs. Host Responsibility Boundary

Keep host UX/orchestration and portable engineering governance cleanly separated:

| Layer | Responsibilities |
| --- | --- |
| **Defer to Host** | Interactive modal/TUI question widgets, context compaction and clearing, optional native read-only planning/interview slash commands, planner/executor model routing (orchestrator) and optional parallel execution under `host-default`, and platform sandbox/worktree/subagent/ACP transport |
| **Owned by Trunk** | Cross-host portable rules, 4 core skills, and overlay sync; vendor-agnostic Stage 1 **Auto Deep Interview**, Execution Brief, **Execution Topology** sizing, and PR Split Gate; deterministic physical shell guards and zero-token hooks; unmodified Execution Proof and Same-PR Mechanical Resolution; board-external sequential exit gates — conditional Gate 2a Goal & Consistency pre-gate (`consistency-audit.md`) -> Gate 2b Sealed Independent Audit (`AUDIT.md`); `attempts >= 5` stop cap; and `evolution/backlog.md` persistence |
