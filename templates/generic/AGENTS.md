# AGENTS.md

Keep this file as a project-specific map (<= 40 lines). Refer to the global Rules (`principles.md`, `model-routing.md`, `roots.md` under your host's global rules directory, plus `~/.agent-trunk/config.json`) for shared principles, audit routing, development flow, and Engineering Roots.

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
- Async stop-state record (only on blockers, `attempts >= 5`, or human holds): `STATE.md` (see the `lamp` skill for format)
- Optional Polar Star / architecture anchor (goal, non-goals, component boundaries, SSOT map): `.agents/rules/polar-star.md` (if present)
- Project-specific detailed rules (add as needed): `.agents/rules/*.md`
