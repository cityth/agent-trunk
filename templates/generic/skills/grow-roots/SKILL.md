---
name: grow-roots
description: Extracts the developer's own design and coding criteria from specified code (or primary implementation files in the repository) and cultivates Engineering Roots in gravity order across project (.agents/rules/roots.md) and private (--extra-dir) roots.md with a single approval gate.
---

# grow-roots

Extract the **developer's own coding style and design judgment criteria** from specified paths/files (or representative implementation files in the repository if unspecified) and cultivate Engineering Roots (`roots.md`) in **gravity order (`project` -> `private` [`--extra-dir`])**.

## Execution Rules (Strict)

- **Gravity-First Scoping (`project` -> `private`)**: Default codebase-dependent or repository-specific criteria (domain language, module boundaries, local testing conventions, cloud-only sessions) to **`project`** (`<repo>/.agents/rules/roots.md`). Route only cross-project personal/team criteria to **`private`** (`<extra-dir>/rules/roots.md`).
- **No Public Fallback**: Never write personal or project criteria into public `agent-trunk` (`templates/generic/rules/roots.md`). When `--extra-dir` is unconfigured, retain approved `private` items in `project` or export them to `roots.proposed.md` with `--extra-dir` setup guidance.
- **Evidence-Backed Single Approval Gate**: Present all proposed additions/changes in one unified numbered table (`project` -> `private`) with `path/to/file:line` evidence, wait once for user approval (supporting scope overrides such as `2->project` or `1->private`), and write only approved items. Never auto-create `.agents/rules/roots.md` without approval so third-party/OSS repos stay clean.
- **Target code is read-only**: Never modify the analyzed project's source code.
- **Extract only real criteria & respect existing roots**: Skip generic textbook advice; keep existing Engineering Roots items unless real code provides clear counter-evidence.
- **Safety boundaries**: Never run `git push`. Commit only with explicit user approval.

## Procedure

### 1. Select Target Files
- Use the specified paths if provided.
- Otherwise, choose representative developer-authored implementation files across entry points, core domain logic, state management, and API layers (exclude generated code, vendor code, lockfiles, and test fixtures).

### 2. Extract Across 5 Angles (in parallel where supported)
Extract the 5 angles below with `path/to/file:line` evidence:

1. **Module granularity**: File/function sizing, when abstraction is introduced, and directory layout.
2. **State management & data structures**: Where state lives, derived values, data flow, and immutability.
3. **Naming patterns**: Domain terminology, abbreviations, verb/noun selection, and file-naming conventions.
4. **Error handling & typing habits**: Validation boundaries, error return/throw style, type strictness, and union/enum usage.
5. **Deliberately avoided patterns & testing discipline**: Common patterns intentionally omitted (class inheritance, DI containers, thin wrapper layers, obvious comments, redundant/mock-heavy tests) and where tests are actually placed.

### 3. Articulate Rules & Assign Scope (`project` -> `private`)
- Distill findings into concise rule statements ("this codebase/developer decides X this way") and sort entries into the exact 8 sections of `roots.md`:
  - `## Architecture & Simplicity`
  - `## State & Data Flow`
  - `## Type Safety & Error Handling`
  - `## Naming & Domain Language`
  - `## Code Hygiene`
  - `## Testing Discipline`
  - `## Deliberately Avoided Patterns`
  - `## Sync Log` (append one line with the date and extraction source)
- Keep each section concise at roughly 3-6 items; when target code contradicts an existing criterion, propose updating it with the reason.
- Assign each item to the narrowest scope: **`project`** (`<repo>/.agents/rules/roots.md`, default) for repo/stack/domain-specific criteria, or **`private`** (`<extra-dir>/rules/roots.md`) for cross-project personal/team criteria.

### 4. Locate Targets, Propose Once & Apply Approved Items
1. **`project`**: `<repo>/.agents/rules/roots.md` (if absent, propose creating it under approval and linking it under `AGENTS.md` `## References` while keeping `AGENTS.md <= 40` lines).
2. **`private` (`--extra-dir` overlay)**: Read `extraDirs` from `<AGENT_TRUNK_HOME>/config.json` (default `~/.agent-trunk/config.json`). Scan `extraDirs` in reverse order (last = highest priority) for the first existing `<extra-dir>/rules/roots.md`. If none exists yet and multiple `extraDirs` are configured, confirm the destination overlay in the approval prompt. If `extraDirs` is empty or `config.json` is absent, **never fall back to `public`** (`templates/generic/rules/roots.md`) — retain in `project` or export to `roots.proposed.md`.
3. Present the unified numbered proposal table below and wait once for approval:

```markdown
## Roots Proposals (Gravity Order: project -> private)
| # | Scope | Destination | Section | Action & Rule | Evidence |
| --- | --- | --- | --- | --- | --- |
| 1 | project | `.agents/rules/roots.md` | Naming & Domain Language | [Added] ... | `path/to/file:line` |
| 2 | private | `<extra-dir>/rules/roots.md` | Architecture & Simplicity | [Changed] Old -> New | `path/to/file:line` |

Approve by item numbers (e.g., `1,2`, `all`, `none`), optionally with scope overrides (e.g., `2->project`, `1->private`).
```

4. Apply only approved items (honoring scope overrides). If an approved `private` item has no configured `--extra-dir`, retain it in `project` (if overridden) or export it to `roots.proposed.md` with `--extra-dir` setup guidance.

## Post-Apply Output Format

```markdown
## Extraction Targets
- `path/to/dir` and others (N files)

## Applied Changes (By Scope)
- `[project]` `.agents/rules/roots.md` -- summary of added/changed/removed rules (or `None`)
- `[private]` `<extra-dir>/rules/roots.md` -- summary (or exported to `roots.proposed.md` / `None`)

## Deferred / Rejected Proposals
- Summary -- reason (`None` if none)

## Next Steps
- Review `git diff` in each modified repository (`project` / `private` overlay) and commit only with explicit user approval (user decides when to push)
- Edits to an existing symlink target take effect immediately on other machines after `git pull`. If `<extra-dir>/rules/roots.md` was newly created or deployed via copies on Windows, re-run `install.sh` / `install.ps1` (with the same target and `--extra-dir` / `-ExtraDir` options)
```
