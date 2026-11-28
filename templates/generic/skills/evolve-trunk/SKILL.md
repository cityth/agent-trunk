---
name: evolve-trunk
description: After/Periodic Gardener skill (1->N). Converts git history, Sealed Independent Audit findings, Judge Report trunk candidates, and project skills into zero-token deterministic checks (Prompt-to-Sensor Offloading) and evidence-backed updates/subtractions for agent-trunk (rules, AUDIT.md, skills, hooks) or private overlays.
---

# evolve-trunk

Operate the **After / Periodic (1->N)** layer of the 9-skill lifecycle (`till-repo` [Before: 0->1] -> `lamp` + Swarm roles [During: in-PR mechanical resolution] -> `evolve-trunk` / `grow-roots` [After / Periodic: cross-project evolution & roots cultivation]) defined in `principles.md`. Convert cross-project learnings, human corrections, Judge Report trunk candidates, and audit history into zero-token deterministic checks or minimal rules in the shared trunk (`agent-trunk`, hereafter "trunk") or `--extra-dir` overlay, while subtracting stale instructions.

## Execution Rules (Strict)

- **Sensor-First (Prompt-to-Sensor Offloading & Same-PR Rule)**: In-PR defects are closed mechanically during `lamp` / `implementer`; `evolve-trunk` harvests recurring cross-project failure modes and converts them into zero-token deterministic checks (lint rules, regression tests, schema checks, static invariants) before adding prose rules.
- **Subtraction-First**: Prefer deleting stale rules, duplicate definitions, and dead helpers over appending new instructions.
- **Same-Graph Invariant**: Any applied cleanup, gardening, or trunk evolution change MUST pass through the exact same verification and Sealed Independent Audit graph as feature tasks.
- **Proceed without asking for evidence-backed extraction**: Present the full list of proposals **once** and apply only items approved by the user. When invoked automatically as a `lamp` post-process (`full`, explicit opt-in, or personal automation rules), preserve this write-approval gate unless the user explicitly permits automatic writes.
- **Ask at most 1 question for unwritten criteria**: If proposing a criterion not evidenced by commits, diffs, or explicit conversation instructions, do not guess; ask 1 question with 2 concrete examples.
- **Keep project-specific details out of the trunk**: Promote only rules and skills useful across multiple projects. Route project-specific details to the current project's `AGENTS.md` (<= 40 lines) or `.agents/rules/*.md`.
- **Never propose without evidence**: Attach concrete evidence (commit hash, `path/to/file:line`, audit finding, Judge Report note, or conversation event) to every proposal.
- **Safety boundaries**: Never run `git push`. Commit to the trunk only with explicit user approval. Never introduce secrets (API keys, tokens, customer names, internal URLs) into the trunk.

## Phases

### Phase 1: Retrospective and Extraction
Review the 6 sources below (in parallel per source where supported).

| Source | How to Review |
| --- | --- |
| Evolution backlog | `<AGENT_TRUNK_HOME>/evolution/backlog.md` (default `~/.agent-trunk/evolution/backlog.md`) — queued `lamp` Phase 5 Judge Report trunk candidates (1 entry per `## [YYYY-MM-DD] <summary>` heading, monitored by zero-token `Stop` hook `stop-backlog.{sh,ps1}`) |
| Recent commits | `git log --oneline -n 50` and `git log -p` for repeated fixes, reverts, and consecutive fix commits |
| Current uncommitted diff | `git status` / `git diff` |
| Project-local skills | `SKILL.md` files under `.agents/skills/` |
| Project rules | `AGENTS.md`, `AUDIT.md`, `.agents/rules/` |
| Conversation, Judge Reports & audit history | Primary verification failure loops, Sealed Independent Audit (`AUDIT.md`) findings, Judge Report trunk candidates, human corrections |

Extract across 4 angles:
1. **Deterministic check candidates (Layer 1/2/3 Maintenance)**: Recurring mistakes or human corrections that can become zero-token PR sensors, change-volume sweeps (full mutation / consistency / dead-code), or weekly backlog tasks.
2. **Root causes of rework & audit findings**: Defect patterns caught by read-only gates and gaps missed by primary verification.
3. **Generalizable project skills**: Skills under `.agents/skills/` usable across projects once project-specific paths and terms are removed.
4. **New design criteria (Engineering Roots)**: Patterns repeatedly requested or rejected that are not yet recorded in `roots.md` (hand off systematic real-code criteria extraction to `grow-roots`).

### Phase 2: Locate Trunk and Private Overlay
Locate the public trunk (`agent-trunk`) and `--extra-dir` private overlay(s) in the following order:

1. If `~/.agent-trunk/config.json` exists (overridable via `AGENT_TRUNK_HOME`), use `baseRepo` as the public trunk and `extraDirs` (last entry = highest priority) as private overlay(s).
2. Otherwise, trace the currently loaded skill symlink (`<trunk>/templates/generic/skills/<skill>`) 4 levels up to `<trunk>` root.
3. If still not found, check `~/agent-trunk` (on Windows: `%USERPROFILE%\agent-trunk`).

- If not found, write the proposals to `trunk-evolution.proposed.md` in the current project and exit.
- If found, run `git -C <trunk> status` (and the same for any Git-managed private overlay) to check for uncommitted changes; report any existing changes alongside the proposals (never stash or discard them).

### Phase 3: Draft Proposals and Apply After Approval
Organize extracted items by **scope (`public`: public `agent-trunk` / `private`: `--extra-dir` private overlay)** and destination, present concrete additions/edits/subtractions, and wait for user approval. When a private overlay exists, route personal preferences (fixed language or runtime defaults, `roots.md` cultivated from real code, business/personal-specific skills) to `private`.

| Destination | Applicable Content |
| --- | --- |
| `[public] templates/generic/rules/principles.md` | Cross-project core principles, End-to-End Output Ownership & Mechanical Resolution, 2-stage `lamp` workflow, human gates, Sensor-First & 3-layer skill model |
| `[public] templates/generic/rules/model-routing.md` | Minimal always-on routing constitution: authority invariants, `budgetProfile` & risk-tiered Sealed Independent Audit, model resolution priority, and hard stop caps (SSOT) |
| `[private] <extra-dir>/rules/roots.md` (or `[public] templates/generic/rules/roots.md` if no overlay) | Design & coding criteria (Engineering Roots); append 1 line with date and source to `## Sync Log` |
| `[private] <extra-dir>/rules/*.md` / `skills/*/` | Personal rules (e.g., fixed language or runtime defaults) and personal/work-specific skills |
| `[public] templates/generic/AUDIT.md` (plus byte-sync with root `AUDIT.md`) | Audit criteria and Sealed Independent Audit protocol (`AUDIT.md`) |
| `[public] templates/generic/skills/<skill-name>/` | Promoted OSS-ready copy of a generalizable skill or on-demand skill reference (e.g., `commander/references/swarm-routing.md`; strip project-specific paths, terms, and secrets; preserve `SKILL.md` frontmatter) |
| `[public] templates/generic/hooks/` or `scripts/check-drift.sh` | Physical shell guard, Gitleaks hook, or zero-token drift sensor improvements |

```markdown
## Trunk Improvement Proposals
| # | Scope | Destination | Type | Summary | Evidence |
| --- | --- | --- | --- | --- | --- |
| 1 | private | `<extra-dir>/rules/roots.md` | Append | ... | `abc1234` / human correction in session |
| 2 | public | `scripts/check-drift.sh` | Add Sensor | ... | Recurring defect pattern caught in Sealed Independent Audit |
| 3 | public | `templates/generic/skills/xxx/` | Promote | ... | `.agents/skills/xxx/SKILL.md` |

## Project-Local Proposals (Do Not Add to Trunk)
- Deterministic check / PR sensor -- ...
- `AGENTS.md` (only absolute rules that keep the file <= 40 lines) -- ...
- `.agents/rules/<theme>.md` -- ...

Specify the item numbers to apply (e.g., `1,3`, `all`, `none`).
```

Apply only approved items to the trunk:
- When structure changes (e.g., adding or removing a skill), also update `README.md` (and `README.ja.md` if present) and `templates/generic/rules/principles.md` in sync.
- **Backlog Consumption Rule**: After items sourced from `<AGENT_TRUNK_HOME>/evolution/backlog.md` are applied or explicitly rejected by the user, consume (remove the entire `## [YYYY-MM-DD] ...` section for) those resolved entries from `evolution/backlog.md` while retaining any deferred or unreviewed entries untouched so the zero-token `Stop` hook pending count stays accurate.
- After applying edits to the trunk, finish by running the trunk's full primary verification and consolidated Sealed Independent Audit per risk tier.

### Phase 4: Post-Apply Guidance
```markdown
## Applied Changes
- `templates/generic/...` -- summary of change

## Deferred / Rejected Proposals
- Summary -- reason (unapproved / project-specific / etc.; `None` if none)

## Evolution Backlog Status
- Consumed (applied/rejected) entries removed from `<AGENT_TRUNK_HOME>/evolution/backlog.md`; remaining pending entries: <count>

## Next Steps
- Verify and audit the changes in the target repository (`agent-trunk` / private overlay) before committing (user decides when to push)
- Edits to existing symlink targets take effect immediately on other machines after `git pull` (except Windows copy deployments). Whenever rules or skills are **added or removed** in either public or private repos, or on Windows copy deployments, run `git pull` on each machine and re-run `install.sh` / `install.ps1` (with the same target and `--extra-dir` / `-ExtraDir` options). To propagate `AUDIT.md` to existing projects, run `setup.sh` / `setup.ps1` in each target project
```
