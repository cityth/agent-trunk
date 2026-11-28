# AGENTS.md

Keep this file as a project-specific map (<= 40 lines). Refer to the global Rules (`principles.md`, `model-routing.md`, `roots.md` under your host's global rules directory, plus optional on-demand `~/.agent-trunk/model-map.md`) for shared principles, budget profiles, model routing, development flow, and Engineering Roots.

## Project Overview
- (Describe the project goal and primary stack in 1-2 lines.)

## Absolute Rules
- (Example) Do not manually edit `src/generated/`.
- (Example) Create new DB migration files rather than editing existing ones.

## Verification Commands (run top-to-bottom in primary verification)
- Fast Path (optional; diff only touches `<paths>`, mirroring CI path filters): run `<light checks>` only; skip `<heavy suites>`.
- typecheck: `(not configured)`
- lint: `(not configured)`
- test: `(not configured)`
- build: `(not configured)`

## Audit Scope
- Audit-Exempt Paths: `(not configured)` (or `Audit-Target Paths`; exempt-only diffs qualify for `model-routing.md` Tier 0(c) only when its other preconditions hold; never overrides Tier 2 triggers)

## References
- Sealed Independent Audit prompt (risk-tiered pre-completion gate per `model-routing.md`): [`AUDIT.md`](./AUDIT.md)
- Swarm execution state (updated by `commander` only, outside the worktree): `~/.agent-trunk/state/<project-slug>/tasks.json` (see `commander` skill's `references/` for `tasks.schema.json`, `handoff.md`, and `<project-slug>` rules) / stop-state `STATE.md` (see the `lamp` skill for format)
- Project-specific detailed rules (add as needed): `.agents/rules/*.md`
