# Stage 1 Interoperability & Host-Native Protocol (On-Demand SSOT)

On-demand, host- and model-agnostic interoperability contract for `lamp` Stage 1 and Stage 2. Zero external dependencies: `lamp` delegates UI widgets, context compaction, and transport to the active host while enforcing portable Trunk invariants across every environment. Concrete host capability mappings live outside `templates/generic/` in `docs/host-interop.md`.

## Host-Native Interactive Question Protocol

Use this zero-dependency protocol whenever Stage 1 (or an entry gate) requires user clarification. Never introduce Python wrappers, TUI scripts, or custom CLI prompts.

1. **Priority 1 — Native Structured Question Tool**:
   - When the active host and mode expose a native structured question tool AND the session is interactive (not headless, automated cloud/background run, or nested subagent), invoke it directly.
   - Ask only genuine user decisions (requirements ambiguity, design tradeoffs, scope or PR split, Stage 2 mode). Never ask for facts derivable from the codebase or trivial yes/no checks.
   - Keep each batch tight: `1-3` questions per turn, `2-4` concise options per question, with the **recommended option listed first**. Rely on the host UI's built-in `Other` / free-text input rather than adding a duplicate write-in option.
2. **Priority 2 — Sequential 1-Question-Per-Turn Fallback**:
   - When no structured question tool is available or enabled in the current mode — or when a native tool call fails due to mode or surface restrictions — ask **strictly ONE question per turn** with short numbered options (recommended option first) and wait for the reply.
   - **Never dump a bulk multi-question Markdown questionnaire** in a single turn.
   - If the active host mode prohibits textual multiple-choice menus, ask one concise plain-text question recommending the default and requesting confirmation or an alternative.
3. **Non-Interactive / Headless / Subagent Surfaces**:
   - Never invoke interactive question tools from nested subagents or headless/automated runs.
   - Resolve non-blocking details through explicit assumptions recorded in the Execution Brief; when a true blocker requires human input, emit an async `STATE.md` `decide` packet instead of stalling.

## Bidirectional UI Command Handoff

Host UI slash commands (such as `/plan`, deep-interview commands, and context compaction commands) operate in the host UI layer and cannot be invoked programmatically by the agent. Bridge them cleanly at the entry boundary:

- **Upstream Recommendation (Entry Only)**: On large, open-ended, or architecture-heavy requests where the active host offers a dedicated deep-interview or read-only planning slash command, `lamp` may suggest running it once at entry — while remaining ready to proceed directly in Stage 1 if the user declines.
- **Downstream Ingestion (Frictionless Intake)**: When the user enters `lamp` after an approved native `/plan`, an interactive interview transcript, or an external plan document, ingest the agreed Goal, constraints, `scope`, and `check` directly into the Stage 1 Execution Brief without re-asking settled decisions. Pass straight through to Stage 2 when entering from an already-approved `/plan`.

## External Skill Chaining Contract

`lamp` may discover and load any host-installed external skill (`SKILL.md`) on demand during Stage 1 or Stage 2 (`Single` parent or `Swarm` `investigator` / `implementer` seats). Four rules are mandatory:

1. **Native Discovery & On-Demand Load**: Discover and read external `SKILL.md` files through the host's native skill lookup or file read without hardcoding host-specific paths.
2. **Trunk Invariants Remain Non-Negotiable**: External skills extend domain capability only. They never override `principles.md` safety boundaries, `model-routing.md` Four Authority Invariants, unmodified Execution Proof, or pre-completion Sealed Independent Audit (`AUDIT.md`).
3. **Structured Result Ingestion**: Distill external skill findings or outputs into Stage 1 Execution Brief fields (`Goal` / `scope` / `check` / `Todo`) or Stage 2 `handoff.md` Evidence Packet facts (`path:line` citations) before resuming the `lamp` lifecycle.
4. **No Authority Escalation**: External skills invoked during exploration or implementation cannot self-audit, transition tasks to `done`, or mutate `~/.agent-trunk/state/`.

## Trunk vs. Host Responsibility Boundary

Keep host UX and portable engineering governance cleanly separated:

| Layer | Responsibilities |
| --- | --- |
| **Defer to Host** | Interactive modal/TUI question widgets, context compaction and clearing, native read-only planning and deep-interview UX, platform sandbox/worktree/subagent/ACP transport, and default model selection under `host-default` |
| **Owned by Trunk** | Cross-host portable rules, skills, and overlay sync; Stage 1 Execution Brief and PR Split Gate; deterministic physical shell guards and zero-token hooks; unmodified Execution Proof and Same-PR Mechanical Resolution; pre-completion Sealed Independent Audit (`AUDIT.md`); lineage-wide `attempts >= 5` escalation cap; and `evolution/backlog.md` persistence |
