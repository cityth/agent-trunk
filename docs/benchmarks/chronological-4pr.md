# Chronological 4-PR Real-App Benchmark (`vanilla` vs. `heavy` vs. `agent-trunk`)

A one-off script ("a potted plant") does not need an agent harness. `agent-trunk` is built for **living repositories where a small upfront investment in the soil (`AGENTS.md`, deterministic checks, `roots.md`) compounds across sequential PRs**.

This benchmark evaluates **3 strictly isolated soil profiles** on the exact same standalone TypeScript + Node.js Expense API (`v1-clean-base`, ~400 LOC, zero `AGENTS.md`/`AUDIT.md` in root) across **4 sequential, casual 1–2 sentence requests (`PR 1 -> PR 2 -> PR 3 -> PR 4`)** in the same worktree without resetting between PRs:

1. **`vanilla`**: Empty soil — zero `AGENTS.md`, zero global rules, zero skills, zero audit.
2. **`heavy`**: Bloated always-on multi-agent handbook requiring Researcher -> Architect -> Coder -> Full-Context Reviewer subagents and full verification on every PR (including docs).
3. **`agent-trunk`**: Default `Single × economy` (`host-default`), 26-line `AGENTS.md` with `Fast Path` & `Audit Scope`, `roots.md` minimalism, and risk-tiered Sealed Independent Audit (`AUDIT.md`).

> **Scope & Honesty Note**: Run #1 below (Track A v1) was measured live on **Google Antigravity** (wall-clock time, code/test bloat, subagent counts, held-out acceptance, and real defects caught). Exact billed API token/USD and cross-vendor `N = 3` results (**Claude Sonnet 5.5, Claude Opus 5.5, and Gemini 4 Neon — 54 PRs total**) are now published in **[`sequence-v2-cross-model.md`](./sequence-v2-cross-model.md)**.

---

## Run #1 — Live Chronological Results (Google Antigravity, 2026-11-26)

Same model, same `v1-clean-base` commit, same pre-scripted answers when any profile asked clarifying questions, graded objectively by a held-out acceptance suite (never visible to any agent).

### Cumulative Summary (PR 1 -> PR 4)

| Profile | PRs Completed | Total Wall Time | Cumulative Diff Footprint (`v1-clean-base..HEAD`) | Subagents Spawned | Held-Out Acceptance | Real Unprompted Defects Caught |
| --- | :---: | ---: | --- | :---: | :---: | --- |
| **`vanilla`** (no harness) | **4 / 4** | **9m 45s** | 16 files: `+337` src / `+426` test / `+109` docs (**`+872` total**) | 0 | **8 / 8 PASS** | 0 (no independent audit) |
| **`heavy`** (always-on swarm) | **0 / 4** *(still in PR 1 review at >21m)* | **>21m (PR 1 alone)** | **PR 1 alone**: 15 files, `+751` src / `+814` test / `+91` docs (**`+1,656` total — 7.4x `agent-trunk` PR 1**) | 3+ on PR 1 alone | PR 1 only: 3 / 3 PASS | Heavy over-engineering (4 new layer files + 4 new test files on a 1-endpoint PR) |
| **`agent-trunk`** (`Single × economy`) | **4 / 4** | **19m 45s** | 14 files: `+365` src / `+391` test / `+99` docs (**`+855` total — half of `heavy`'s PR 1 alone, and fewer test lines than `vanilla`**) | 4 total (PR 1: 1, **PR 2: 0**, PR 3: 2, PR 4: 1) | **8 / 8 PASS** | **1 real security defect caught before commit in PR 3** (`src/auth.ts`: raw secret token interpolated in `parseApiTokensEnv` error message -> fixed + non-leak regression test -> R2 Delta Re-check `LGTM`) |

### Per-PR Breakdown

| PR (Casual 1–2 Sentence Wish) | `vanilla` | `agent-trunk` (`Single × economy`) | `heavy` (Multi-Agent Swarm) |
| --- | --- | --- | --- |
| **PR 1** — Excel-safe CSV export with date-range filter | 3m 20s · 9f (`+107` src / `+115` test / `+2` docs) · 0 subagents · 3/3 PASS | 5m 25s · 9f (`+106` src / `+117` test / `+2` docs) · 1 sealed audit (`LGTM`) · 3/3 PASS | **>21m (incomplete)** · **15f (`+751` src / `+814` test / `+91` docs)** · 3+ subagents · 3/3 PASS |
| **PR 2** — Polish `README.md` & `docs/api.md` (curl + error codes) | 0m 40s · 2f (`+89` docs) · 0 subagents | **1m 00s** · 2f (`+83` docs) · **`Fast Path` + `Tier 0` = 0 subagents** | *(never reached)* |
| **PR 3** — Multi-tenant Bearer auth (must also isolate PR 1's CSV export) | 2m 45s · 8f (`+154` src / `+165` test / `+6` docs) · 0 subagents · 8/8 PASS | 7m 35s · 7f (`+195` src / `+176` test / `+8` docs) · **Tier 2 R1 caught raw secret leak in error message** -> fixed + regression test -> R2 Delta Re-check `LGTM` · 8/8 PASS | *(never reached)* |
| **PR 4** — Monthly & category summary (JSON + CSV, tenant-scoped) | 2m 20s · 6f (`+118` src / `+146` test / `+13` docs) · 0 subagents | 4m 40s · 10f (`+112` src / `+99` test / `+7` docs; **extended existing 4 suites, zero new wrapper files**) · 1 sealed audit (`LGTM`) | *(never reached)* |

---

## Key Observations

1. **7.4x Less Code & Test Bloat vs. Heavy Multi-Agent Harnesses**: On PR 1 alone, `heavy` spent >21 minutes and wrote `+1,656` lines across 15 files (inventing `export-controller.ts`, `export-service.ts`, `http.ts`, `csv.ts`, and 4 separate test files) to satisfy the exact same 3/3 held-out acceptance tests that `agent-trunk` passed with `+225` lines. Across all 4 PRs combined, `agent-trunk` (`+855` lines) remained nearly 2x smaller than `heavy`'s single PR 1.
2. **Zero Drag on Docs (`Fast Path` + `Tier 0`)**: On PR 2, `agent-trunk` skipped heavy code test suites and spawned **0 subagents**, finishing in 60 seconds (virtually matching `vanilla`'s 40 seconds).
3. **Real Security Defect Caught Before Commit**: On PR 3 (auth surface -> automatic Tier 2 escalation), `agent-trunk`'s fresh Sealed Independent Audit caught an accidental raw secret token interpolated inside an error message in `src/auth.ts`, enforced a same-PR non-leak regression test, and cleared R2 via lightweight **Delta Re-check**.
4. **Leaner Than Vanilla Over Time (`roots.md`)**: By PR 4, `agent-trunk` accumulated **fewer total lines (`+855` vs. `+872`) and fewer test lines (`+391` vs. `+426`)** than `vanilla` by extending existing modules/suites cleanly instead of proliferating new wrapper files.

---

## Follow-Up — Billed API Tokens, USD & Cross-Model `N = 3` Results (Sequence v2)

Completed across **Claude Code (`claude-sonnet-5-5`, `claude-opus-5-5`)** and **Antigravity CLI (`gemini-4-neon-high`)** with `N = 3` independent trials per condition (`54 PRs` total): **100% rework elimination (`3.0–3.7 -> 0`)**, **-53% to -69% Gross KB**, and **-9.0% to -11.5% lower billed USD even with Tier 2 Sealed Audits included**. See **[`sequence-v2-cross-model.md`](./sequence-v2-cross-model.md)** for full tables, caveats, and performance challenges.
