---
trigger: always_on
description: Developer-specific design and coding judgment criteria (Engineering Roots), cultivated from real code via the grow-roots skill
---

# Engineering Roots (Design & Coding Standards)

This developer's personal design and coding judgment criteria — the roots grounding the trunk. Apply them to all implementation and self-review work; when they diverge from generic textbook patterns, follow these roots. Each section is updated and cultivated from real code by the `grow-roots` skill.

## Architecture & Simplicity
- Avoid premature abstraction. Extract shared abstractions only after the same shape of duplication appears three times.
- Avoid inheritance hierarchies; compose pure data (types and plain objects) with functions that operate on them.
- Do not create single-caller wrapper functions, thin delegation classes, or speculative extension points for the future.
- Keep directories and modules flat, prioritizing layouts where opening a file makes the execution flow immediately clear.

## State & Data Flow
- Keep a Single Source of Truth for state in one place; do not store derivable values as separate state.
- Avoid implicit side effects (global mutation, import-time execution, writes inside getters); consolidate side effects where callers can clearly see them.
- Avoid complex two-way binding; enforce unidirectional flow ("data down, events up").

## Type Safety & Error Handling
- Never silence type errors with `any`, unjustified `as` casts, non-null assertions `!`, or `@ts-ignore`. Fix the design when types do not align.
- Validate once at external boundaries (HTTP input, external APIs, DB, files, IPC, etc.) and trust the validated types inside.
- Never swallow errors; return or throw them explicitly so callers can handle failures directly.

## Naming & Domain Language
- Use project-specific domain terminology directly instead of forcing generic English synonyms.
- Adopt intuitive abbreviations that are already understood by the team.
- Use the same name consistently for the same concept across code, UI, DB, and documentation.

## Code Hygiene
- Leave no unnecessary boilerplate or unused fallbacks, branches, or options.
- Do not write explanatory comments for code that speaks for itself; use comments only for constraints and rationale that cannot be read from the code.
- Delete unused code, types, and configuration instead of commenting them out.

## Testing Discipline
- Write tests only for high-value behavior: external boundary contracts (HTTP, CLI, DB, file I/O), auth/security boundaries, critical state transitions, and minimal regression cases (1 to a few cases appended to existing suites) for bugs or audit findings.
- Do not write or keep redundant tests: invariants already enforced by types, schemas, or linters; mock-heavy tests coupled to internal implementation details; value-variant duplicates covering the same branch; or token tests for docs, config, or trivial wiring.
- Extend existing test suites instead of creating new test files unless introducing a new domain or boundary layer.

## Deliberately Avoided Patterns
(`grow-roots` appends patterns this developer deliberately avoids.)
- (Not yet extracted)

## Sync Log
(`grow-roots` appends extraction sources and update dates.)
- Initial template
