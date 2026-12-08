# AGENTS.md

Project-specific map for `agent-trunk` (the model-agnostic trunk repository for cross-host agent configurations). Refer to global Rules (`~/.agent-trunk/` and your host's global rules directory) for shared principles, model routing, development flow, and Engineering Roots.

## Absolute Rules
- All PowerShell scripts (`install.ps1`, `setup.ps1`, `scripts/**/*.ps1`, `templates/**/*.ps1`, `tests/**/*.ps1`) MUST strictly target **PowerShell 7 (`#Requires -Version 7.0`) and stay ASCII-only, UTF-8 without BOM, and CRLF-only**, and tests must never mutate the real user profile (`USERPROFILE`/`HOME`) or repository worktree.
- Never introduce editor-specific references (`cursor`, `@codebase-scout`, `@impl-worker`, `@verify-loop`), personal preferences, or concrete vendor model names (outside `presets/catalog.tsv`) into `templates/generic/` rules or skills.
- Keep `templates/<provider>/` (other than `generic`) strictly limited to thin provider protocol adapters (e.g., `hooks/`); never duplicate shared rules, skills, or subagents, and never hardcode concrete model names there.
- Keep both root `AGENTS.md` and `templates/generic/AGENTS.md` as concise maps of `<= 40` lines.
- Keep root `AUDIT.md` and `templates/generic/AUDIT.md` byte-for-byte identical.

## Verification Commands (run top-to-bottom in primary verification)
- Fast Path (diff only touches `README.md`, `README.ja.md`, `README.zh-CN.md`, `README.zh-TW.md`, `docs/**`; mirrors `ci.yml` `test_scope=none`): run static, secret & drift checks only; skip BATS & Pester suites.
- Prompt/Drift Fast Path (diff only touches Fast Path paths plus `AGENTS.md`, `AUDIT.md`, `.agents/rules/**`, `templates/generic/AGENTS.md`, `templates/generic/AUDIT.md`, `templates/generic/rules/**`, `templates/generic/skills/**`, `scripts/check-drift.sh`; mirrors `ci.yml` `test_scope=drift`): run static, secret & drift checks plus `bash tests/run_bash.sh --filter '^C-05:' tests/core.bats`; skip remaining BATS & Pester suites (still subject to Sealed Independent Audit).
- Static, secret & drift checks:
  - `actionlint`
  - `gitleaks git --redact --no-banner .`
  - `gitleaks dir --redact --no-banner .`
  - `bash scripts/check-drift.sh`
- Bash shared core & target contract suites (BATS; via `wsl.exe` on Windows):
  - `bash tests/run_bash.sh` (single file: `bash tests/run_bash.sh tests/target_cursor.bats`)
- PowerShell 7 shared core & target contract suites (Pester v5):
  - `pwsh -NoProfile -ExecutionPolicy Bypass -File ./tests/run_pwsh.ps1` (single file: `pwsh -NoProfile -ExecutionPolicy Bypass -File ./tests/run_pwsh.ps1 -Path tests/TargetCursor.Tests.ps1`)

## Audit Scope
- Audit-Exempt Paths: `README.md`, `README.ja.md`, `README.zh-CN.md`, `README.zh-TW.md`, `docs/**` (exempt-only diffs qualify for `model-routing.md` Tier 0(c) only when its other preconditions hold; never overrides Tier 2 triggers)

## References
- Installer, manifest & release-manifest invariants: [`.agents/rules/installer-invariants.md`](./.agents/rules/installer-invariants.md)
- Host interoperability & cloud bootstrap matrix (10 targets): [`docs/host-interop.md`](./docs/host-interop.md)
- Sealed Independent Audit prompt (risk-tiered pre-completion gate): [`AUDIT.md`](./AUDIT.md)
- CI (runs parallel `linux` BATS & `windows` Pester after `gitleaks` on PRs; supplements local primary verification): [`.github/workflows/ci.yml`](./.github/workflows/ci.yml)
- Global Rules SSOT: `templates/generic/rules/principles.md` / `templates/generic/rules/model-routing.md` / `templates/generic/rules/roots.md`
