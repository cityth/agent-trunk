# Swarm Handoff Packet (Standard Handoff Template)

Standard format for transferring evidence packets, verification proofs, and blockers between roles (`commander` / `investigator` / `implementer` / `auditor` / `consistency`). Compress into **only evidence-backed facts the next role needs to act on** rather than full conversation transcripts.

> State ownership rule: Only `commander` may write to worktree-external `~/.agent-trunk/state/<project-slug>/tasks.json` and project-root `STATE.md`. Output `STATUS: ESCALATE` on line 1 immediately when (`escalationLevel == 0` and (`consecutiveSameCauseFailures >= 2` on the same brief OR `cumulativeFailures >= 2` verification-gate/audit failures, unless an audit-loop circuit breaker has already escalated to human `decide`)) OR (`escalationLevel == 1` and any subsequent verification-gate failure or audit rejection occurs — zero further retries), or `STATUS: BLOCKED` on line 1 when human judgment is required (e.g., missing spec, design call, or budget cap); complete Section `5. Blocker / Escalation / Human Gate Packet` and exit immediately.

````markdown
STATUS: DONE | NEEDS_REVIEW | ESCALATE | BLOCKED

## Handoff Meta
- Task ID: T1
- From Role: investigator | implementer | auditor | consistency | commander
- To Role: commander | investigator | implementer | auditor | consistency
- Budget Profile: budgetProfile=<economy|full>
- Model Used: <host-selected model or name from optional ~/.agent-trunk/model-map.md (or abstract tier)> (modelBand=<light|medium|heavy|null>)
- Wave / Isolation: wave=<0..N>, isolationMode=<single|worktree|disjoint_scope>
- Attempt / Escalation: attempts=<N>, consecutiveSameCauseFailures=<0..2>, cumulativeFailures=<N>, escalationLevel=<0..2>, escalationAxis=<reasoning_effort|model_tier|null>
- Last Failure Cause: <root-cause summary of most recent failure, or none>

## 1. Contract (`unit / check / scope / lane`)
- Unit: <atomic work unit>
- Check: <deterministic verification commands or objective checks>
- Scope: <investigation scope or permitted file/module paths>
- Lane: <execution lane / parallel slot>

## 2. Evidence Packet (Separate Facts from Inferences)
### Facts & Citations (`path/to/file:line`)
- `path/to/file:line` - <verified fact, change made, or exact quote; for `consistency`, include 2 verbatim quotes per contradiction>
- Audit rejection (structured verdict-only; no reasoning trace or fix proposals):
  - `[High] path/to/file:line` - <defect summary> | `Proof:` <1-line repro condition or minimal counterexample>

### Inferences / Open Hypotheses
- <explicitly labeled inference or remaining unknown; `None` if none>

## 3. Verification / Execution Proof
- Command: `<command string>`
- Exit Code: `0` (read-only roles: `N/A (no file changes)`; `disjoint_scope` parallel edit-only lanes: `Deferred to post-join verification (disjoint_scope fallback)`)
- Trailing Raw Output (unmodified; use `rtk --tee` when RTK is installed):
  ```text
  <paste last few lines of raw output unmodified>
  ```

## 4. Risks / Open Questions / Next Action
- Remaining risks, surviving equivalent mutants recorded (when mutation ran under `full`), regression tests/sensors added, or items for the next role (`None` if none)

## 5. Blocker / Escalation / Human Gate Packet (Required for STATUS: ESCALATE or BLOCKED)
- Human Gate: `approve` | `decide` | `N/A (ESCALATE)`
- Cause: <missing specification, design call, budget cap, or failing root cause (lastFailureCause)>
- Repro Command: `<command>`
- What Was Tried: <investigations/fixes attempted and their outcomes>
- Options & Evidence Links / Expected Next Action: <for ESCALATE: failing-seat upgrade or triage angle; for BLOCKED (`decide`): Option A / Option B with evidence links and recommendation>
````
