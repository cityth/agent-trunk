---
name: evolve-trunk
description: After/Periodic Gardener skill (1->N). Converts git history, Sealed Independent Audit findings, Judge Report trunk candidates, and project skills into zero-token deterministic checks (Prompt-to-Sensor Offloading) and gravity-ordered updates/subtractions across project -> private (--extra-dir) -> public (universal skeleton & subtraction only).
---

# evolve-trunk

Operate the **After / Periodic (1->N)** layer of the 4-skill lifecycle (`till-repo` [Before: 0->1] -> `lamp` [During: entry brief, verification & sealed audit] -> `evolve-trunk` / `grow-roots` [After / Periodic: cross-project evolution & roots cultivation]) defined in `principles.md`. Route learnings, human corrections, Judge Report candidates, and audit history in **gravity order (`project` -> `private` [`--extra-dir`] -> `public`)**, prioritizing zero-token deterministic checks and subtraction over new prose.

## Execution Rules (Strict)

- **Gravity-First Promotion (`project` -> `private` -> `public`)**: Pull every candidate downward to the narrowest viable scope (`project` first, `private` [`--extra-dir`] second, `public` last). Promote upward only when the lower tier structurally cannot hold the lesson.
- **Public Bar (Universal Skeleton & Subtraction Only)**: Admit changes to `public` (`agent-trunk`) ONLY when they improve the **model- and host-agnostic universal skeleton** (core invariants, lifecycle/audit protocol, physical shell guards, zero-token drift sensors) OR **subtract** stale prose, duplicate definitions, or dead helpers. Never add personal preferences, stack/domain-specific rules, or new public skills outside the fixed core skeleton; when `--extra-dir` is unconfigured, never spill `private` items into `public`.
- **Sensor-First (Prompt-to-Sensor Offloading & Same-PR Rule)**: Harvest recurring failure modes into zero-token deterministic checks — self-scanning compiler AST/trivia sensors, zero-exemption 2D size/density & import-boundary ratchets, regression tests, and schema checks, each with a `Threat Model / Explicit Non-Goals / True Runtime Boundary` header — before adding prose rules.
- **Subtraction-First**: Prefer deleting stale rules, duplicate definitions, and dead helpers over appending new instructions.
- **Same-Graph Invariant**: Any applied cleanup, gardening, or evolution change MUST pass through the target repository's primary verification and Sealed Independent Audit graph.
- **Evidence-Backed Single Approval Gate**: Attach concrete evidence (commit hash, `path/to/file:line`, audit finding, Judge Report note, or conversation event) to every proposal, present the unified numbered proposal list **once**, and apply only user-approved items (preserving this write-approval gate during automatic `lamp` post-process unless automatic writes are explicitly permitted). For unwritten criteria, ask at most 1 question with 2 concrete examples.
- **Safety Boundaries**: Never run `git push`. Commit to any target repository only with explicit user approval. Never introduce secrets (API keys, tokens, customer names, internal URLs) into `public` or `private` repositories.

## Phases

### Phase 1: Retrospective and Extraction
Review the 6 sources below (in parallel per source where supported).

| Source | How to Review |
| --- | --- |
| Evolution backlog | `<AGENT_TRUNK_HOME>/evolution/backlog.md` (default `~/.agent-trunk/evolution/backlog.md`) and opt-in `<repo>/.agents/evolution/backlog.md` (if present) — queued `lamp` candidates (`## [YYYY-MM-DD] <summary>`, monitored alongside Git first-parent `reviewCadence` [default `8`] by `stop-backlog.{sh,ps1}`) |
| Recent commits | `git log --oneline -n 50` and `git log -p` for repeated fixes, reverts, consecutive fix commits, and recurring change hotspots |
| Current uncommitted diff | `git status` / `git diff` |
| Project-local skills | `SKILL.md` files under `.agents/skills/` |
| Project rules & Polar Star | `AGENTS.md`, `AUDIT.md`, `.agents/rules/` (including optional `.agents/rules/polar-star.md` if present) |
| Conversation, Judge Reports & audit history | Primary verification failure loops, Sealed Independent Audit (`AUDIT.md`) findings, Judge Report candidates, human corrections |

Extract across 5 angles:
1. **Deterministic check candidates (Layer 1/2/3 Maintenance)**: Recurring defects, oversized source/test files, flat directory sprawl, strata/numbered filenames, or reverse layer imports convertible into zero-token self-scanning PR sensors (stdlib/compiler AST over ad-hoc regex, zero grandfathered exemptions), change-volume sweeps, or periodic tasks.
2. **Root causes of rework & audit findings**: Defect patterns caught by read-only gates and gaps missed by primary verification.
3. **Cross-project reusable skills**: Skills under `.agents/skills/` reusable across your repositories -> route to `private` (`<extra-dir>/skills/`) once project-specific paths and secrets are stripped (never expand the fixed `public` skill set).
4. **New design criteria (Engineering Roots)**: Repeatedly requested or rejected patterns not yet recorded in `roots.md` -> route codebase-specific criteria to `project` (`.agents/rules/roots.md`) and cross-project personal/team criteria to `private` (`<extra-dir>/rules/roots.md`), handing off systematic real-code extraction to `grow-roots`.
5. **Whole-repo Polar Star & architecture drift (`project` scope)**: Compare the optional Polar Star / `AGENTS.md` against recent `git log` history to surface non-goal creep, newly added runtimes/subsystems missing map or verification-command sync, SSOT splits, recurring change hotspots, and subtraction candidates (dead legacy paths/flags). When the drift surface is large or contested, optionally run **1 fresh, non-forked, read-only sealed audit pass** (`AUDIT.md` mindset) to surface unbiased holistic drift findings before Phase 3 proposals. Also check whether the repository is missing optional governance anchors (`.agents/rules/polar-star.md` or opt-in `.agents/evolution/backlog.md` for cloud-safe backlog persistence) and surface missing ones as approval-gated `project` proposals in Phase 3 (never auto-create without approval so third-party/OSS repos stay clean).

### Phase 2: Locate Target Repositories (`project`, `private`, `public`)
1. **`project`**: Current repository root.
2. **`private` (`--extra-dir` overlay)**: Read `extraDirs` from `<AGENT_TRUNK_HOME>/config.json` (default `~/.agent-trunk/config.json`). When multiple `extraDirs` exist, resolve edits to existing files by reverse-order scan (last entry = highest priority); for **newly created** private files under multiple `extraDirs`, confirm the destination overlay in the Phase 3 approval prompt rather than guessing. If `extraDirs` is empty or absent, **never fall back to `public`** — retain candidates in `project` or export them to `trunk-evolution.proposed.md` with `--extra-dir` setup guidance.
3. **`public` (`agent-trunk`)**: Locate in order: (a) `baseRepo` in `<AGENT_TRUNK_HOME>/config.json`, (b) trace the loaded skill symlink (`<trunk>/templates/generic/skills/<skill>`) 4 levels up to `<trunk>` root, (c) `~/agent-trunk` (Windows: `%USERPROFILE%\agent-trunk`). If unlocated, export approved `public` proposals to `trunk-evolution.proposed.md`.
- Run `git -C <repo> status` on every located Git target (`project`, `private`, `public`) and report existing uncommitted changes alongside the proposals (never stash or discard them).

### Phase 3: Gravity-Ordered Proposals & Approval-Time Apply Flow
Assign every candidate to the lowest tier in the gravity table below that can hold it, present a single unified numbered table ordered `project` -> `private` -> `public`, and wait once for user approval.

| Gravity | Scope | Destinations | Promotion Criteria & Boundary |
| --- | --- | --- | --- |
| **1 (Default)** | `project` | Project PR sensors/tests, `AGENTS.md` (`<= 40` lines), `.agents/rules/<theme>.md` (incl. optional `polar-star.md`, `roots.md`), opt-in `.agents/evolution/backlog.md`, `.agents/skills/` | Repo-, stack-, or domain-specific checks, rules, project roots, Polar Star sync, governance onboarding, and workflows. Default landing spot for single-repo learnings. |
| **2 (Overlay)** | `private` | `<extra-dir>/rules/roots.md` (`## Sync Log` +1 line), `<extra-dir>/rules/*.md`, `<extra-dir>/skills/*/` | Cross-project personal/team preferences, fixed language/runtime defaults, `roots.md` criteria, and reusable personal/domain skills. Never spill into `public` when `--extra-dir` is unconfigured. |
| **3 (Strictest)** | `public` | `templates/generic/rules/{principles,model-routing}.md`, `templates/generic/AUDIT.md` (+ byte-synced root `AUDIT.md`), existing core `templates/generic/skills/*/`, `templates/generic/hooks/`, `scripts/check-drift.sh` | **Universal skeleton & subtraction only**: model- and host-agnostic core invariants, audit/guard/sensor fixes, or pruning stale prose/dead helpers (English SSOT, within line/char budgets, zero personal/project/editor/model leaks). |

```markdown
## Evolution Proposals (Gravity Order: project -> private -> public)
| # | Scope | Target Repo / Destination | Type | Summary | Evidence |
| --- | --- | --- | --- | --- | --- |
| 1 | project | `.agents/rules/<theme>.md` | Add Sensor / Edit | ... | `abc1234` / failing check |
| 2 | private | `<extra-dir>/rules/roots.md` | Append | ... | Human correction in session |
| 3 | public | `scripts/check-drift.sh` | Add Sensor / Subtract | ... | Recurring audit defect |

Approve by item numbers (e.g., `1,3`, `all`, `none`), optionally with scope overrides (e.g., `3->private`, `2->project`).
```

#### Approval-Time Apply Flow (`project` -> `private` -> `public`)
1. **Resolve Approvals & Scope Overrides**: Parse approved item numbers and any user scope overrides (e.g., `3->private`, `2->project`); if an override promotes an item to `public`, re-verify the Public Bar (universal skeleton or subtraction only, zero personal/project/secret leaks) before writing. If an approved `private` item has no configured `--extra-dir` (or an approved `public` item has no located `<trunk>` repo), export ready-to-apply notes to `trunk-evolution.proposed.md` in the current project with setup guidance instead of polluting another scope.
2. **Apply & Verify Per Repository in Gravity Order** (deduplicate verification/audit if `project` resolves to the same repository root as `private` or `public`):
   - **`project`**: Apply approved project edits/sensors -> run the project's `AGENTS.md` primary verification and Sealed Independent Audit per risk tier.
   - **`private` (`<extra-dir>`)**: Apply approved overlay edits without touching `public` -> run the overlay's verification/audit if defined (or inspect `git -C <extra-dir> diff` cleanly).
   - **`public` (`agent-trunk`)**: Apply only approved universal-skeleton or subtraction edits; keep root `AUDIT.md` byte-identical when editing `templates/generic/AUDIT.md`, and sync `README*.md` / `principles.md` if structure changed -> run full `agent-trunk` primary verification and sequential exit gates (Gate 2a -> Gate 2b) per risk tier.
3. **Backlog Consumption Rule**: After items sourced from `<AGENT_TRUNK_HOME>/evolution/backlog.md` or opt-in `<repo>/.agents/evolution/backlog.md` are applied or explicitly rejected by the user, consume (remove the entire `## [YYYY-MM-DD] ...` section for) those resolved entries from the corresponding backlog file(s) while retaining deferred or unreviewed entries untouched so `stop-backlog.{sh,ps1}` counts stay accurate.

### Phase 4: Post-Apply Guidance
```markdown
## Applied Changes (By Scope)
- `[project]` `<path>` -- summary of change (verified / audited)
- `[private]` `<extra-dir>/<path>` -- summary of change (or exported to `trunk-evolution.proposed.md` if `--extra-dir` unconfigured)
- `[public]` `<trunk>/<path>` -- summary of change (verified / audited)

## Deferred / Rejected Proposals
- Summary -- reason (unapproved / demoted / missing `--extra-dir` / etc.; `None` if none)

## Evolution Backlog Status
- Consumed (applied/rejected) entries removed from `<AGENT_TRUNK_HOME>/evolution/backlog.md` (and opt-in `<repo>/.agents/evolution/backlog.md` if present); remaining pending entries: <count>

## Next Steps
- Review `git diff` in each modified repository (`project` / `private` overlay / `public` `agent-trunk`) and commit only with explicit user approval (user decides when to push)
- Edits to existing symlink targets take effect immediately on other machines after `git pull` (except Windows copy deployments). Whenever rules or skills are **added or removed** in `private` or `public`, or on Windows copy deployments, run `git pull` on each machine and re-run `install.sh` / `install.ps1` (with the same target and `--extra-dir` / `-ExtraDir` options). To propagate `AUDIT.md` to existing projects, run `setup.sh` / `setup.ps1` in each target project
```
