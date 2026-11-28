# Sequence v2 Cross-Model Benchmark (3 Frontier Models × N = 3 = 54 PRs)

While [`chronological-4pr.md`](./chronological-4pr.md) (Track A v1) contrasted `agent-trunk` against an always-on `heavy` multi-agent harness on 4 sequential PRs, **Sequence v2** evaluates **real-world ambiguous business wishes** over **3+ months of sequential codebase evolution** (`PR 1 -> PR 2 -> PR 3`) across **2 vendors, 2 CLIs, and 3 frontier models**, averaging **`N = 3` independent trials** per condition (`18 trials / 54 PRs` total).

## Why This Benchmark & The Harness Weight Spectrum

- **Throwaway scripts ("potted plants")** do not need any harness.
- **Heavy, always-on multi-agent swarms** make sense for well-funded organizations running overnight autonomous pipelines, but their `2–4x` overhead backfires on everyday PRs (in Track A v1, `heavy` spent >21 min and `+1,656` LOC on PR 1 alone).
- **Everyday living repositories (individual & small-team engineering)** sit in the middle: stakeholders give casual 1–2 sentence business wishes (*"add an approval flow and monthly department budgets, and handle over-budget cleanly"*), and each new PR must preserve invariants from earlier PRs without bloating the codebase. **Clarifying the few missing Product Owner (PO) decisions before writing code** — paired with minimal verified soil (`AGENTS.md <= 40` lines) and risk-tiered Sealed Independent Audit (`AUDIT.md`) — is the sweet spot.

---

## Results: 3 Frontier Models × 2 Profiles × N = 3 (Local CLIs, 54 PRs)

Every trial starts from the exact same clean TypeScript API commit (zero root `AGENTS.md`/`AUDIT.md`), enforces strict global isolation (`claude --setting-sources project` for Claude Code `vanilla`; `run-agy-sequence-v2.sh --isolate-global` moving all 8 `~/.gemini/` global paths for Antigravity CLI `vanilla`), uses identical rough wishes and fixed Simulated PO answers, and passes **100% of held-out acceptance tests** (`6/6`, `6/6`, `17/17` cumulative) at completion.

Values show **Mean (Min..Max)** summed across PR 1 + PR 2 + PR 3 per trial:

| Model (CLI) | Profile (`N = 3`) | Turn 1 Pass | Rework / Run | Rework Churn | Gross LOC | Gross KB | Net (`test/src`) | Tool Calls | Output Tokens | Wall Time | Billed USD |
| --- | --- | :---: | :---: | ---: | ---: | ---: | --- | :---: | ---: | ---: | ---: |
| `claude-sonnet-5-5` (Claude Code) | `vanilla` | 40.2% | 3.67 (3..5) | 4,130 | 5,216 | 216.4 | +950/+553 (0.58x) | 54 | 90,738 | 586s | $3.15 ($2.67..$3.65) |
| `claude-sonnet-5-5` (Claude Code) | **`agent-trunk`** | **100.0%** | **0.00** (0..0) | **0** | **1,652** (-68.3%) | **67.7** (-68.7%) | +1,028/+579 (0.56x) | **24** (-55.6%) | **21,738** (-76.0%) | **193s** (-67.1%) | **$2.78** (-11.5%) |
| `claude-opus-5-5` (Claude Code) | `vanilla` | 44.8% | 3.00 (3..3) | 3,719 | 4,158 | 185.1 | +1,184/+938 (0.80x) | 74 | 135,532 | 1,215s | $8.48 ($7.30..$9.41) |
| `claude-opus-5-5` (Claude Code) | **`agent-trunk`** | **100.0%** | **0.00** (0..0) | **0** | **2,096** (-49.6%) | **87.2** (-52.9%) | +1,196/+813 (**0.68x**) | **63** (-14.9%) | **97,203** (-28.3%) | **1,123s** (-7.6%) | **$7.72** (-9.0%) |
| `gemini-4-neon-high` (Antigravity CLI) | `vanilla` | 48.3% | 3.00 (3..3) | 6,700 | 8,039 | 290.6 | +1,966/+1,592 (0.81x) | 173 | 230,952 | 5,561s *(T3: 2,501s)* | N/A |
| `gemini-4-neon-high` (Antigravity CLI) | **`agent-trunk`** | **100.0%** | **0.00** (0..0) | **0** | **3,481** (-56.7%) | **125.6** (-56.8%) | +1,947/+1,468 (**0.75x**) | **133** (-23.1%) | **180,958** (-21.6%) | **2,357s** (2,184..2,469) | N/A |

*(Companion Antigravity Cloud Subagent N = 3 run, 18 PRs: `agent-trunk` cut Gross KB by **-49.8%** [`196.6 -> 98.7 KB`], lowered `test/src` from `0.74x -> 0.52x`, and caught **6 real unprompted bugs before commit** [`2.0/run`] via Tier 2 Sealed Audit.)*

---

## Key Takeaways

1. **100% Rework Elimination Across All 3 Frontier Models**: All `27/27` `vanilla` PRs failed Turn 1 PO review (`3.00–3.67` reworks / `3,719–6,700` LOC churn); all `27/27` `agent-trunk` PRs passed on the first implementation (`0` reworks / `0` churn).
2. **-53% to -69% Less Gross Written Volume (Zero Range Overlap)**: On every model, the *largest* `agent-trunk` trial wrote far less code than the *smallest* `vanilla` trial (Sonnet `73.0 vs 206.3 KB`, Opus `92.7 vs 164.7 KB`, Gemini `126.4 vs 286.3 KB`).
3. **A Lightweight Harness Beats Upgrading to a 3x More Expensive Model**: **`claude-sonnet-5-5` + `agent-trunk` ($2.78 / 193s / 67.7 KB / 0 rework)** beat **`claude-opus-5-5` `vanilla` ($8.48 / 1,215s / 185.1 KB / 3 reworks)** by **3.05x lower cost and 6.3x faster wall time**.
4. **Cheaper Even With Full Tier 2 Sealed Audit Included**: Claude Code's `total_cost_usd` includes all subagent billing (Sealed Independent Audit sessions). Net billed USD still dropped **-11.5%** on Sonnet 5.5 and **-9.0%** on Opus 5.5.
5. **Gemini 4 Neon Fresh Input & Output Both Dropped**: Even though total input tokens rose (`3.97M -> 5.09M`) due to discounted `cache_read` turns (plus conservative duplicate global rule loading below), **fresh input dropped -5.7% (`447k -> 422k`)**, **output tokens dropped -21.6% (`231k -> 181k`)**, and **tool calls dropped -23.1% (`173 -> 133`)**.

---

## Methodological Honesty & Known Challenges

- **Caveats**:
  - Local 3-model runs used the pre-`Testing Discipline` `agent-trunk` `main` baseline globally (before `Testing Discipline` was added to global `roots.md`; repo `AUDIT.md` already included it).
  - Opus `vanilla` Trial 3 was re-run ~5 hours later after hitting a usage limit (`$7.30 / 1,008s`); even T3 alone had 3 reworks and `164.7 KB` gross vs. `agent-trunk`'s max `92.7 KB`.
  - On the local Mac running `agy`, `~/.gemini/GEMINI.md` and `~/.gemini/skills/` (from `--target gemini`) coexisted with `~/.gemini/config/`, causing `agy` to load duplicate rules during `agent-trunk` runs (a conservative handicap against `agent-trunk`).
  - Gemini `vanilla` T1/T2 wall times included idle/wait spikes (`5,656s` / `4,024s`); T3's active time (`2,501s`) is the fair baseline vs. `agent-trunk`'s `2,357s (2,184..2,469s)`.
- **Next Engineering Challenges (Performance & Scale)**:
  - **Wall-time & `cache_read` optimization**: Reducing multi-turn latency and `cache_read` accumulation on heavier models (Opus `1,123s`, Gemini `2,357s`) and eliminating duplicate rule injection when `--target antigravity` and `--target gemini` coexist on the same machine.
  - **Larger multi-module repositories (20k–100k+ LOC)** and **EN/JA bilingual prompt tracks** to stress-test progressive disclosure and `Swarm` escalation thresholds beyond ~3.5k LOC.
