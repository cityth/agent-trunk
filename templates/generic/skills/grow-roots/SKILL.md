---
name: grow-roots
description: Extracts the developer's own design and coding criteria from specified code (or primary implementation files in the repository) and cultivates agent-trunk's Engineering Roots (templates/generic/rules/roots.md or private overlay). Use to grow and sync decision criteria from real code.
---

# grow-roots

Extract the **developer's own coding style and design judgment criteria** from the specified paths/files (or representative implementation files in the repository if unspecified) and cultivate `agent-trunk`'s Engineering Roots (`roots.md`). Run to completion without stopping for questions (except the multi-overlay first-time creation check in step 4).

## Execution Rules (Strict)

- **No questions**: Choose target files and phrasing autonomously (except the explicit multi-`extraDirs` disambiguation in step 4).
- **Target code is read-only**: Never modify the analyzed project's code.
- **Extract only developer-specific criteria**: Skip generic textbook advice; write only decision criteria backed by real code evidence (`path/to/file:line`).
- **Respect existing criteria**: Keep existing Engineering Roots items unless the target code provides clear counter-evidence.
- **Safety boundaries**: Never run `git push`.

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

### 3. Articulate Rules
- Distill findings into concise rule statements ("this developer decides X this way").
- Sort entries into the exact 8 sections of `templates/generic/rules/roots.md`:
  - `## Architecture & Simplicity`
  - `## State & Data Flow`
  - `## Type Safety & Error Handling`
  - `## Naming & Domain Language`
  - `## Code Hygiene`
  - `## Testing Discipline`
  - `## Deliberately Avoided Patterns`
  - `## Sync Log` (append one line with the date and extraction source)
- When target code contradicts an existing criterion, update the criterion to match real code and report the reason. Keep each section concise at roughly 3-6 items.

### 4. Locate Target File and Update
Locate the actual Engineering Roots file (`roots.md`) in `agent-trunk` (or a private `--extra-dir` overlay) in the following order (consulting `~/.agent-trunk/config.json`, overridable via `AGENT_TRUNK_HOME`):

1. If `~/.agent-trunk/config.json` lists 1 or more `extraDirs`:
   - **First scan `extraDirs` in reverse order (from the last / highest-priority entry) and select the first existing `<extra-dir>/rules/roots.md`** (updates the currently active overlay file and prevents personal criteria from leaking into another scope's overlay).
   - If none of the `extraDirs` contains `rules/roots.md` yet (initial run while only the public starter is active): to avoid polluting the public OSS repository, if `extraDirs` has 1 entry, create `<extra-dir>/rules/roots.md` there. If `extraDirs` has multiple entries, as an explicit exception ask **1 question** confirming which overlay directory should receive `rules/roots.md` so personal criteria are not written to a team/work overlay by mistake.
2. If `extraDirs` is empty or `~/.agent-trunk/config.json` does not exist:
   - If `~/.agent-trunk/config.json` specifies `baseGenericDir` (or `baseRepo`), use `<baseGenericDir>/rules/roots.md` (or `<baseRepo>/templates/generic/rules/roots.md`).
   - Otherwise, resolve the symlink of the active host's `roots.md` rule (or trace the loaded skill symlink `<trunk>/templates/generic/skills/<skill>` back to `<trunk>/templates/generic/rules/roots.md`).
   - If still not found, check `~/agent-trunk/templates/generic/rules/roots.md` (on Windows: `%USERPROFILE%\agent-trunk\templates\generic\rules\roots.md`).

- **If found**: Update that `roots.md` (editing an existing symlink target takes effect immediately; however, if `<extra-dir>/rules/roots.md` was **newly created**, or on Windows when deployed via copies, re-run `install.sh` / `install.ps1` with the same target and `--extra-dir` / `-ExtraDir` options to sync links/copies).
- **If not found**: Write the proposed update to `roots.proposed.md` in the current project.

## Output Format

```markdown
## Extraction Targets
- `path/to/dir` and others (N files)

## Diff Summary
### Architecture & Simplicity
- [Added] ...
- [Changed] Old: ... -> New: ... (evidence: `path/to/file:line`)
- [Removed] ... (reason)

(Only include sections that changed)

## Target Updated
- Path to updated file, or path to `roots.proposed.md`

## Next Steps
- Review `git diff` in the target repository (private overlay or `agent-trunk`) and commit (user decides when to push)
- Edits to an existing symlink target take effect immediately on other machines after `git pull`. If `roots.md` was newly created or deployed via copies on Windows, re-run `install.sh` / `install.ps1` (with the same target and `--extra-dir` / `-ExtraDir` options)
```
