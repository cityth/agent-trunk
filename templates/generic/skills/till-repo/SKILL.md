---
name: till-repo
description: Inspects a target repository's tech stack, verification commands, directory structure, and domain traits to configure project-specific AGENTS.md (absolute rules and verified commands), topic-based .agents/rules/*.md files, and a minimal deterministic sensor harness aligned with the Gardener Model.
---

# till-repo

Set up **project-specific rules and a deterministic verification harness** for the current repository so agents can operate autonomously with low rework. Decide everything observable from code without asking; use a one-question-at-a-time interview only for tacit decision criteria absent from the codebase.

## Execution Rules (Strict)

- **Ask only for tacit knowledge**: Decide file layout, naming, and verification procedures following existing patterns and summarize them in the completion report.
- **Do not break existing files**: When `AGENTS.md`, `AUDIT.md`, or `.agents/rules/` already exist, never overwrite and discard existing entries; append and merge non-destructively.
- **Never write unverified commands**: Under `## Verification Commands (run top-to-bottom in primary verification)` in `AGENTS.md`, include only commands that exist in `package.json` or config files and have **actually been run and confirmed passing**. Explicitly mark unconfigured stages as `(not configured)`.
- **Keep approval-required external additions as proposals**: Never auto-install external skills, MCP servers, editor extensions, or new dependency packages; present them as recommendations in the completion report.
- **Safety boundaries**: Never run `git push`, modify production/customer DBs, or write API keys or plaintext `.env` files.

## Phases

### Phase 1: Codebase Reconnaissance
Investigate the 4 angles below (in parallel where supported) and record findings with `path/to/file:line` evidence.

1. **Tech stack**: Languages, frameworks, runtimes, package manager (identified from lockfiles), and core libraries.
2. **Build / test setup**: Presence of typecheck / lint / test / build / mutation / smoke commands, test frameworks, E2E coverage, and CI configuration.
3. **Directory structure**: Entry points, layer boundaries, generated/vendor code locations, and do-not-edit areas.
4. **Domain profile**: Project type (web app / game / CLI / native integration / library), domain terminology, and data/migration handling.

Synthesize findings to identify rework-prone areas and gaps lacking mechanical verification.

### Phase 2: One-Question-at-a-Time Interview (Tacit Knowledge Only)
Ask only when code/config cannot determine an absolute rule or convention: **1 question per stop** with 2 concrete options ("option A or B").

### Phase 3: Rules and Deterministic Sensor Harness Setup

1. **Update `AGENTS.md` (<= 40-line map)**
   - Populate project-root `AGENTS.md` with observed facts using the standard map sections (`## Project Overview`, `## Absolute Rules`, `## Verification Commands (run top-to-bottom in primary verification)`, `## Audit Scope`, `## References`), strictly keeping the file **<= 40 lines** and moving detailed conventions to `.agents/rules/*.md`:
     - **`## Project Overview`**: 1-2 lines summarizing the project purpose and core stack.
     - **`## Absolute Rules`**: 3-7 project-specific prohibitions and mandatory procedures that prevent costly mistakes.
     - **`## Verification Commands (run top-to-bottom in primary verification)`**: Executed and confirmed `typecheck` / `lint` / `test` / `build` / `smoke` commands ordered lightweight -> heavyweight. When CI already skips heavy suites for doc-only paths, add one `Fast Path` line mirroring those exact path filters (never broader).
     - **`## Audit Scope`**: Propose one `Audit-Exempt Paths` (or `Audit-Target Paths`) line limited to non-executable docs/assets; never exempt code, tests, hooks, schemas, CI, or agent contract prompts.
     - **`## References`**: Include one-line descriptions linking to `.agents/rules/*.md` files as needed.
2. **Topic-based detailed rules (`.agents/rules/*.md`) & optional Polar Star**
   - Create topic files (e.g., `architecture.md`, `domain.md`, `conventions.md`, `verification.md`) only when substantial project-specific knowledge exists.
   - Optionally create or update a concise 1-page `.agents/rules/polar-star.md` (`Goal`, `Non-Goals`, `Component Boundaries`, `SSOT Map`) and link it under `AGENTS.md` `## References` as a living repository anchor (never mandatory; update it alongside `AGENTS.md` verification commands whenever new runtimes or subsystems are added). For cloud-first private repos wanting repo-local backlog persistence across ephemeral VMs, optionally propose opting into `.agents/evolution/backlog.md` in the completion report.
   - Omit generic advice (that belongs in global rules / `AGENTS.md`); write only real paths, commands, and domain terms backed by evidence.
3. **Minimal deterministic sensor harness (Gardener Layer 1)**
   - Prefer zero-token per-change PR sensors built with existing dependencies only (propose Layer 2/3 sweeps or new external dependencies as recommendations only).
   - Lock structural invariants with a **zero-exemption 2D entropy & boundary ratchet** where the toolchain supports it:
     - **2D size caps**: bound both vertical size (lines per source file and per test file) and horizontal density (direct files per directory) with **zero grandfathered exemptions**.
     - **Self-scanning AST checks**: prefer stdlib/compiler AST or comment-trivia scanners over ad-hoc regexes, and include sensor, helper, and config scripts in the scan scope.
     - **Naming, dependency & header invariants**: forbid history-strata or numbered-split filenames (`phase*`, `track_*`, `_partN`, `*_1.*`), block reverse imports from pure lower-layer packages to upper layers / DB / HTTP, and require a `Threat Model / Explicit Non-Goals / True Runtime Boundary` header on every sensor or guard.

### Phase 4: Primary Verification and Completion Report
Execute the configured verification commands and report unmodified Execution Proof (command, exit code, trailing output) along with the summary below.

```markdown
# Till Repo Report

## Detected Tech Stack & Verification Commands
- Stack: ...
- Verified commands (with Execution Proof): ...

## Created / Updated Files
- `AGENTS.md` -- project-specific additions/updates
- `.agents/rules/...` -- created detailed rule files (if any)

## Remaining Gaps & Recommended Additions (Pending Approval)
- Unconfigured verification stages, Layer 2/3 gardener sweeps (mutation / dead-code), recommended tools/dependencies (`None` if none)
```
