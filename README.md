# agent-trunk

English | [日本語](./README.ja.md) | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md)

A low-token, model-agnostic **Garden Trunk** unifying fragmented **AI coding IDEs, ADEs, and CLIs** (`antigravity`, `cursor`, `claude`, `codex`, `opencode`, `copilot`, `gemini`, `qwen`, `kimi`, and `kiro`).

**You don't bring an excavator to plant a tomato seedling.** Manage your codebase like a self-tending **garden**: lock the **entry** (requirements alignment via `/lamp`) and **exit** (deterministic verification + board-external Sealed Independent Audit), let your host's native orchestrator handle implementation model routing, and turn lessons into zero-token physical guards — with fork-free personal overrides via `--extra-dir`.

![agent-trunk — one garden trunk unifying fragmented AI coding IDEs, ADEs, and CLIs](./docs/assets/hero.png)

---

## Why `agent-trunk`?

1. **One Trunk Across Fragmented IDEs / ADEs / CLIs + Fork-Free Personal Overlay**
   Every coding host expects rules, skills, and hooks in a different path (`~/.gemini/config/`, `~/.cursor/`, `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, etc.). `agent-trunk` syncs one editor-neutral trunk (`templates/generic/`) via [`scripts/targets/targets.tsv`](./scripts/targets/targets.tsv), while `--extra-dir` layers personal preferences and rules on top with zero fork maintenance.
2. **Rub the Magic Lamp (`/lamp`) — End-to-End Delivery With Zero Mid-Run Stalls**
   No need to memorize dozens of workflows. `/lamp <wish>` shapes requests into a 1-page **Execution Brief**, routes bidirectionally with host-native commands (`/plan`, `/grill-me`, Plan Mode, etc.) and third-party `SKILL.md` skills, emits `[Progress k/N]` heartbeats, and delivers verified, audited code + a **Judge Report**.
3. **Compounding Garden Management & Aggressive Token Discipline**
   Drawing on [Cloudflare's *Code Mode*](https://blog.cloudflare.com/code-mode-mcp/) and [OpenAI's *Harness engineering*](https://openai.com/index/harness-engineering/), `agent-trunk` focuses on **4 core skills across Before, During, and After** stages: **`till-repo`** tills the soil once, **`lamp`** wraps host-native implementation/orchestrator execution with an entry **Execution Brief** and exit **Sealed Independent Audit** (no heavy self-managed swarm state machine), and **`grow-roots` / `evolve-trunk`** turn lessons and personal coding criteria (`roots.md`) into zero-token mechanical fences.
4. **Model-Agnostic Trunk + Structural Anti-Sycophancy Audit**
   Always-on rules stay free of concrete vendor model names (`host-default` + abstract `light` / `medium` / `heavy` bands; concrete maps render on demand from [`catalog.tsv`](./templates/generic/presets/catalog.tsv) to `~/.agent-trunk/model-map.md`). Inspired by [`pstack`](https://github.com/backnotprop/pstack) and [Cloudflare's risk-tiered code review](https://blog.cloudflare.com/ai-code-review/), pre-completion review replaces sycophancy-prone debate ([arXiv:2509.23055](https://arxiv.org/abs/2509.23055), [arXiv:2604.02668](https://arxiv.org/abs/2604.02668)) with a context-isolated **Sealed Independent Audit ([`AUDIT.md`](./AUDIT.md))** ([arXiv:2605.00914](https://arxiv.org/abs/2605.00914)).

---

## How `agent-trunk` Keeps Token Consumption Low

| Token Drain in Typical Setups | How `agent-trunk` Cuts It |
| --- | --- |
| **Bloated `always_on` system rules** billed on every single turn | Always-on rules are capped by CI (`principles.md <= 55` lines, `model-routing.md <= 55` lines, `roots.md <= 80` lines, project `AGENTS.md <= 40` lines). On-demand references ([`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)), `model-map.md`, and all 4 skills cost **0 tokens until loaded on demand**. |
| **Spawning multi-agent swarms on routine tasks** (`2–4x` token overhead) | `lamp` delegates implementation and planner/executor routing directly to the active host (`host-default` / host orchestrator) in a single parent session, using `0–1` lightweight (`light` / `flash`) read-only exploration subagents only for broad reads and splitting oversized work up front via the Stage 1 **PR Split Gate**. |
| **Redundant full-context review loops** | Machine-verified (`0 failures`) pure docs/small edits and declared `Audit-Exempt Paths` close with **0 subagents** (`Tier 0`), and `AGENTS.md` Fast Path skips heavy suites for docs-only diffs; Tier 1/2 run **1 consolidated board-external Sealed Independent Audit** (cross-vendor preferred; same-vendor fallback uses `light`/`flash` for Tier 1 and `inherit`/`heavy` for Tier 2); localized R2+ fixes run lightweight **Delta Re-check** (`prior findings + fix-diff + Execution Proof`). |
| **LLM policing safety & noisy test logs** | Physical shell blocking (`guard-shell`), staged secret scanning (`gitleaks`), and backlog counting (`stop-backlog`) run as **0-token native scripts**, and [`rtk`](https://github.com/rtk-ai/rtk) (`rtk --tee`) compresses verbose test output while preserving raw logs for audit proof. |

### Measured Fixed-Context Footprint (This Repository)

| Layer | Tracked Files | Total Lines | Est. Tokens (`chars / 4`) | Billed Every Turn? |
| --- | :---: | :---: | :---: | :---: |
| **Always-on Trunk + Project Map** (`AGENTS.md`, `principles.md`, `model-routing.md`, `roots.md`) | 4 | 159 | **~4,590** | Yes |
| **On-demand Skills, Reference & Audit** (4 `SKILL.md`, `stage1-interop.md`, `AUDIT.md`, `catalog.tsv`, `.agents/rules/installer-invariants.md`) | 8 | 630 | **~17,520** | **No (0 tokens until loaded)** |
| **Total if loaded eagerly every turn** | 12 | 789 | ~22,110 | **~79% fixed-context cut / turn** (~350k input tokens saved per 20-turn session) |

> **Real-App Benchmarks (Track A 4-PR vs. `heavy` Swarm + Track C Sequence v2 across 3 Frontier Models × `N = 3` = 54 PRs)**:
> - **vs. `heavy` always-on swarm** ([`docs/benchmarks/chronological-4pr.md`](./docs/benchmarks/chronological-4pr.md)): `heavy` bloated PR 1 alone to **`+1,656` lines across 15 files (>21 min, incomplete)** while `agent-trunk` finished **all 4 PRs in 19m 45s with `+855` total lines**, ran PR 2 docs in **60s with 0 subagents** (`Fast Path` + `Tier 0`), and caught a **real secret-token leak in PR 3** before commit via Tier 2 Sealed Audit.
> - **3-Model Cross-Vendor `N = 3` Rework & Billed USD** ([`docs/benchmarks/sequence-v2-cross-model.md`](./docs/benchmarks/sequence-v2-cross-model.md)): Across **Claude Sonnet 5.5**, **Claude Opus 5.5**, and **Gemini 4 Neon** on ambiguous 3-month business wishes, `agent-trunk` cut **rework from `3.0–3.7 -> 0` (27/27 PRs first-pass)**, slashed **Gross Written KB by 53%–69%**, lowered **billed USD by -11.5% on Sonnet (`$3.15 -> $2.78`, 3.0x faster) and -9.0% on Opus (`$8.48 -> $7.72`) even WITH Tier 2 Sealed Audits** — and **`Sonnet 5.5 + agent-trunk` (`$2.78`, 193s) outperformed `Opus 5.5 vanilla` (`$8.48`, 1,215s)** by 3x cost and 6.3x speed.

---

## Quickstart: Two-Step Onboarding

`agent-trunk` separates **Step 1 (once per machine)** from **Step 2 (once per repository)** so global rules/skills stay DRY while each repository keeps a tiny (`<= 40` lines), verified local map.

### Prerequisites
- **Keep the cloned repository in a stable path** (e.g., `~/agent-trunk`): on macOS / Linux / WSL, `install.sh` creates entry-level symlinks pointing back to this checkout.
- **Windows requires PowerShell 7 (`pwsh`)** for all `.ps1` scripts.
- **Optional external binaries** (gracefully skipped when absent; never auto-installed):
  - [`gitleaks`](https://github.com/gitleaks/gitleaks) (`brew install gitleaks` / `winget install Gitleaks.Gitleaks`) — activates secret scanning in the global `pre-commit` hook.
  - [`rtk`](https://github.com/rtk-ai/rtk) (`brew install rtk` / `winget install rtk-ai.rtk`) — cuts command-output token usage via `rtk --tee` while normalized automatically by `guard-shell`.

---

### Step 1 — Global Machine Setup (Run Once per Machine: `install.sh` / `install.ps1`)

Deploys Common Home (`~/.agent-trunk/`), model-agnostic rules, the 4 shared skills, physical shell guards, zero-token `Stop` backlog hooks, and the global Gitleaks `pre-commit` hook.

**macOS / Linux / WSL**
```bash
git clone https://github.com/cityth/agent-trunk.git ~/agent-trunk
cd ~/agent-trunk

# Launch the 3-step interactive wizard (auto-detects installed hosts)
./install.sh

# Or deploy specific / all targets directly
./install.sh --target claude,cursor,codex
./install.sh --target all --extra-dir ~/agent-trunk-private
```

**Windows (PowerShell 7)**
```powershell
git clone https://github.com/cityth/agent-trunk.git "$HOME\agent-trunk"
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1"

# Or deploy specific / all targets with a private overlay
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1" `
  -Target claude,cursor,codex -ExtraDir "$HOME\agent-trunk-private"
```

Running `./install.sh` or `install.ps1` on an interactive terminal without `--target` / `-Target` launches a **3-step wizard**:
1. **Target Selection**: 2-column grid of all 10 hosts with `[detected]` and `[synced]` badges (`d` = detected hosts, `a` = all, ranges like `1-3`, or comma-separated IDs).
2. **Response Language** *(managed-rules targets)*: `auto` (default — follows user/project language), `en`, or `ja`.
3. **On-Demand Model Map** *(optional)*: `1) Host default (Recommended)` (zero concrete model lock-in) or `2) Configure vendor / multi-vendor map` (selects from the 7 built-in presets in `catalog.tsv` with 1M-token USD list pricing).

At completion, the installer prints a compact **Setup Summary**, **Deployment Changes** (`+added / ~updated / =unchanged / -pruned`; pass `--detail` / `-Detail` for per-file paths), optional **On-Demand Model Map**, and **Next Steps**.

---

### Step 2 — Per-Project Setup (Run Once per Repository: `setup` + `till-repo`)

**`setup` places the static template files safely before you open an agent; `till-repo` lets the agent inspect your codebase and populate verified commands and project rules.**

| Sub-step | Tool | What It Does |
| --- | --- | --- |
| **2a. Place Templates** | `setup.sh` / `setup.ps1` | Safely copies [`AGENTS.md`](./templates/generic/AGENTS.md) (`<= 40`-line project map template) and [`AUDIT.md`](./AUDIT.md) (Sealed Independent Audit prompt) into the project root. Skips identical files and prompts `[b] backup / [o] overwrite / [s] skip` when files differ (auto-backup in non-TTY). |
| **2b. Auto-Configure Repo** | `till-repo` skill | Inspects lockfiles, configs, and directory boundaries; **actually runs and verifies** `typecheck` / `lint` / `test` / `build` commands before writing them into `AGENTS.md` (`<= 40` lines); creates topic-based `.agents/rules/*.md` and minimal static checks; asks at most 1 question at a time only for tacit rules. |

**macOS / Linux / WSL**
```bash
~/agent-trunk/setup.sh /path/to/your-project
# Optional: override AGENTS.md / AUDIT.md from <extra-dir>/templates/
~/agent-trunk/setup.sh --extra-dir ~/agent-trunk-private /path/to/your-project
```

**Windows (PowerShell 7)**
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\setup.ps1" C:\path\to\your-project
```

Then open your project in your preferred IDE/CLI and ask the agent:
> Run `till-repo` to initialize this repository's `AGENTS.md` and verification commands.

---

### Step 3 — Daily Development: Rub the Magic Lamp (`/lamp`)

Once your garden is tilled, everyday work takes one gesture — **rub the magic lamp** with whatever is on your mind (e.g., `/lamp <anything you want done>`), and let it handle the rest:
- **Turns rough wishes into a clear contract (Stage 1)**: Restates your Goal in 1–3 sentences, asks only genuine design choices via your host's native question UI (or 1 question per turn), checks the PR Split Gate (`> 30` files or `>= 4` domains), and confirms a 1-page **Execution Brief** once at entry.
- **Routes seamlessly with host commands & external skills**:
  - *Upstream recommendation*: On deeply open-ended architecture tasks, `lamp` can suggest your host's native deep-interview or planning command (`/grill-me`, `/plan`, Plan Mode, etc.) once at entry.
  - *Frictionless downstream intake*: Already ran `/plan` or an interview? Pass it to `lamp` — settled decisions are ingested directly and Stage 1 confirmation is skipped so execution starts immediately.
  - *External `SKILL.md` chaining*: Discovers and invokes third-party skills installed on your host (e.g., via `npx skills add`) on demand for domain tasks while keeping `agent-trunk`'s safety guards, Execution Proof, and Sealed Audit intact.
- **Runs end-to-end without mid-run babysitting (Stage 2)**: Emits `[Progress k/N]` heartbeats with **No Mid-Run Human Bottleneck** through primary verification, **Sealed Independent Audit**, and a final **Judge Report**.

---

### Where Everything Lives (10-Host Deployment Map)

- **Common Home (`~/.agent-trunk/`, overridable via `AGENT_TRUNK_HOME`)**:
  - `config.json` — cross-target settings SSOT (`preset` [default `host-default`], `lang`, `budgetProfile` [`economy` | `full`], `backlogThreshold`, `backlogAutoTrigger`, `extraDirs`)
  - `model-map.md` — optional on-demand map for cross-vendor audit and host overrides (omitted under `host-default`; legacy `model-preset.md` files are auto-pruned on upgrade)
  - `generated/rules/response-language.md` — generated only when `--lang en|ja` is set (pruned on `auto`)
  - `evolution/backlog.md` — cross-project rule/check candidates queued by `lamp` Judge Reports
- **Global Git Hook (`~/.git-hooks/pre-commit`)**: Scans staged secrets via `gitleaks` while chaining repo-local `pre-commit` and 24 safe Git hooks (`pre-push`, `commit-msg`, LFS, etc.).

| `--target` / `-Target` | Host | Global Rules Target | Global Skills Target | Wired Hooks & Extras |
| --- | --- | --- | --- | --- |
| `antigravity` *(default)* | Antigravity | `~/.gemini/config/rules/*.md` | `~/.gemini/config/skills/*` (+ optional `--also-link-skills`) | `hooks.json` (`guard-shell`: `deny` dangerous, `ask` others) |
| `cursor` | Cursor | Clipboard -> `Settings > Rules > User Rules` | `~/.cursor/skills/*` | `hooks.json` (`beforeShellExecution` + `stop-backlog`) + `globalCursorIgnoreList` |
| `claude` | Claude Code | `~/.claude/CLAUDE.md` (managed block) | `~/.claude/skills/*` | `settings.json` (`PreToolUse` [`Bash`] + `Stop` [`stop-backlog`]) |
| `codex` | OpenAI Codex CLI | `~/.codex/AGENTS.md` (managed block) | `~/.codex/skills/*` | Declarative (`targets.tsv`) |
| `opencode` | OpenCode | `${XDG_CONFIG_HOME:-~/.config}/opencode/AGENTS.md` | `${XDG_CONFIG_HOME:-~/.config}/opencode/skills/*` | Declarative (`targets.tsv`) |
| `copilot` | GitHub Copilot CLI | `~/.copilot/copilot-instructions.md` | `~/.copilot/skills/*` | Declarative (`targets.tsv`) |
| `gemini` | Gemini CLI | `~/.gemini/GEMINI.md` | `~/.gemini/skills/*` | Declarative (`targets.tsv`) |
| `qwen` | Qwen Code | `~/.qwen/QWEN.md` | `~/.qwen/skills/*` | Declarative (`targets.tsv`) |
| `kimi` | Kimi Code CLI | `~/.kimi-code/AGENTS.md` | `~/.kimi-code/skills/*` | Declarative (`targets.tsv`) |
| `kiro` | Kiro | `~/.kiro/steering/AGENTS.md` | `~/.kiro/skills/*` | Declarative (`targets.tsv`) |

> **Host Interop & Multi-Cloud Bootstrap**: DeepSeek integrates directly via `claude`, `codex`, or `opencode`. For per-host native question tools, UI command handoffs (`/plan`, `/grill-me`, etc.), and cloud sandbox bootstrap (`bash .agents/install.sh` across Antigravity Cloud, Cursor Cloud, Claude Code on the Web, and Codex Cloud), see **[`docs/host-interop.md`](./docs/host-interop.md)**.

### Environment & Day-2 Notes
- **Safe coexistence & pruning**: Every target tracks only its own managed entries in `.agent-trunk-manifest.json` (`managed-file` targets merge inside `<!-- BEGIN/END agent-trunk managed rules -->` with `.bak` backup and fail-closed marker checks), so unmanaged user rules and third-party skills (`npx skills add`) are never touched.
- **Updating after `git pull`**:
  - **Unix (`install.sh`)**: Skills across all 10 hosts and `antigravity` rules (`rules_mode=dir`) use entry-level symlinks, so edits to existing skill files (and `antigravity` rule files) apply immediately on `git pull`. However, the 8 **`managed-file` hosts** (`claude`, `codex`, `opencode`, `copilot`, `gemini`, `qwen`, `kimi`, `kiro`) inline rule text into their managed block and **`cursor`** copies rules to the clipboard — re-run `install.sh` whenever `rules/*.md` or `catalog.tsv` change, or when rules/skills are added or removed.
  - **Windows (`install.ps1`)**: Deploys skills as SHA-256-tracked real directory copies (because skill discovery skips NTFS Junctions, migrating legacy Junctions automatically), so re-run `install.ps1` after every `git pull`.
  - **Re-run persistence vs. `--extra-dir` / `--target`**: Re-running `install` automatically preserves saved scalar settings (`preset`, `lang`, `budgetProfile`, `backlogThreshold`, `backlogAutoTrigger`) from `~/.agent-trunk/config.json`, whereas `--target` / `-Target` and `--extra-dir` / `-ExtraDir` are evaluated per run — omitting `--extra-dir` when `AGENT_TRUNK_EXTRA_DIR` is unset intentionally reverts to the public base and prunes overlay entries (export `AGENT_TRUNK_EXTRA_DIR` in your shell profile or pass the same `--extra-dir` / `-ExtraDir` on re-runs).
- **Cursor User Rules**: `install` copies `principles.md` + `roots.md` (frontmatter stripped) to your clipboard; paste into **Cursor Settings > Rules > User Rules** on initial setup and whenever those rule files change.
- **Husky / Python `pre-commit` users**: Repositories with local `core.hooksPath` (e.g., Husky) override global Git hooks, and Python's `pre-commit` refuses `pre-commit install` when global `core.hooksPath` is set. Pass `--skip-git-hook` / `-SkipGitHook` on those machines and run `gitleaks` inside `.pre-commit-config.yaml`.

---

## Skills & Mechanism of Action

### The 4 Garden Skills Across 3 Lifecycle Stages

Detailed contracts live in their single authoritative sources: [`principles.md`](./templates/generic/rules/principles.md), [`model-routing.md`](./templates/generic/rules/model-routing.md), [`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md), and [`AUDIT.md`](./AUDIT.md).

| Garden Stage | Skill(s) | Role & Handoff Boundary |
| --- | --- | --- |
| **Before · Till the Soil (`0 -> 1`)** | [`till-repo`](./templates/generic/skills/till-repo/SKILL.md) | One-time repo initializer: detects tech stack, verifies real commands, populates `AGENTS.md` (`<= 40` lines, including `Fast Path` & `Audit Scope`) + `.agents/rules/*.md`, and sets up baseline 0-token checks. |
| **During · Rub the Magic Lamp (`In-PR`)** | [`lamp`](./templates/generic/skills/lamp/SKILL.md) *(sandwich delivery hub)* | Takes any rough wish or host `/plan`, confirms the **Execution Brief** (`Todo (N items)` + PR Split Gate) at entry, delegates implementation/model routing to the active host or orchestrator while emitting **Progress Heartbeat** (`[Progress k/N]`), enforces `roots.md` + unmodified Execution Proof, closes defects with same-PR regression fences, runs a **board-external Sealed Independent Audit**, and logs reusable lessons to `~/.agent-trunk/evolution/backlog.md`. |
| **After · Grow Roots & Evolve Trunk (`1 -> N`)** | [`evolve-trunk`](./templates/generic/skills/evolve-trunk/SKILL.md), [`grow-roots`](./templates/generic/skills/grow-roots/SKILL.md) | Compounding garden maintenance: `evolve-trunk` turns queued `evolution/backlog.md` items and audit lessons into 0-token deterministic checks while pruning stale prose; `grow-roots` extracts your personal coding judgment from real code into `roots.md`. |

### Sandwich Execution Flow: Entry Brief -> Host-Native Execution -> Exit Sealed Audit

1. **Entry (`lamp` Stage 1)**: Confirm Goal, `scope`, `check`, `Todo (N items)`, and PR Split Gate (`> 30` files or `>= 4` domains) once before editing unplanned work.
2. **Middle (Host-Native Execution)**: Implement in the parent session under the host's active model or orchestrator (`host-default`), applying `roots.md` and running `AGENTS.md` verification with unmodified Execution Proof.
3. **Exit (Board-External Sealed Audit)**: Close Tier 0 with 0 subagents; run 1-pass `AUDIT.md` outside any shared swarm board for Tier 1/2 (Cross-Vendor preferred; Same-Vendor `light`/`flash` for Tier 1, `inherit`/`heavy` for Tier 2) and emit the Judge Report.

### Four Structural Mechanisms

1. **Entry Alignment & Host-Native Delegation**
   Stage 1 confirms Goal, `scope`, `check`, and PR Split Gate (`> 30` files or `>= 4` domains) once before editing unplanned work — preventing 2nd-PR overconfidence and giving host orchestrators a clean planning -> execution handoff. Implementation runs natively in the parent session (or host-native parallel tools only after Stage 1 agreement) with zero self-managed swarm overhead.
2. **Zero-Token Physical Guards & Same-PR Mechanical Resolution**
   - **Physical Shell Guard (`guard-shell.{sh,ps1}`)**: Blocks `git push --force/-f`, `git reset --hard`, direct merges into `main`/`master`, plaintext `.env` access (`.env.example` allowed), and out-of-repo `rm -rf` / `Remove-Item -Recurse -Force` — normalizing `rtk` wrappers (`rtk --tee`, `rtk proxy`, `rtk exec --`, etc.) before evaluation.
   - **Zero-Token Backlog `Stop` Hook (`stop-backlog.{sh,ps1}`)**: Counts `## [YYYY-MM-DD]` entries outside fenced code blocks in `evolution/backlog.md` via pure POSIX `sh`/`awk` or PowerShell 7 at zero token cost, notifying once `backlogThreshold` (default `3`) is reached without infinite loops.
   - **Same-PR Regression Rule**: Defects caught in verification or audit are closed in the same PR with types, regression tests, or static checks rather than adding prose reminders.
3. **Sealed Independent Audit (`AUDIT.md` — Context Independence + Information Restriction)**
   - Calibrated to real risk tiers in [`model-routing.md`](./templates/generic/rules/model-routing.md): `Tier 0 — skip` for verified low-risk docs/tiny changes, `Tier 1 — budget audit`, and `Tier 2 — final gate` for security/auth/secrets, billing, destructive ops, hooks/guards, breaking contracts, large runtime diffs, or repeated failures.
   - **Mandatory Invariant**: Runs in a fresh, non-forked session strictly outside any shared host `/swarm` message board and isolated from implementation chat and `~/.agent-trunk/state/`, receiving only `AUDIT.md`, `git diff HEAD` (after `git add -N .`), and unmodified Execution Proof. Outputs single-line `LGTM` or `[path:line] Defect | Proof: <1-line repro>`.
   - **Zero-Wait Backend Resolution**: Auto-prefers **Cross-Vendor Sealed** on hosts with native multi-vendor subagents or **ACP (Agent Client Protocol)** — combining strict context/information isolation with distinct-vendor diversity — and auto-completes via **Same-Vendor Sealed** (`light`/`flash` for Tier 1; `inherit`/`heavy` for Tier 2) on single-vendor or cloud hosts without CLI-pipe hacks or copy-paste waiting.
4. **Bookend Human Judgment (`No Mid-Run Human Bottleneck`)**
   Human checkpoints live only at **entry** (Stage 1 Brief / PR Split Gate) and **exit** (Judge Report / PR approval). Stuck runs (`attempts >= 5` or unresolvable blockers) halt cleanly into an async `STATE.md` packet.

---

## Private Overlay (`--extra-dir` / `-ExtraDir`): Layering Personal Rules & Skills

Keep the public `agent-trunk` checkout clean while merging personal rules, your own `roots.md`, custom presets, and private skills from a separate directory (e.g., `agent-trunk-private/`). Entries resolve in **last-wins** order (`templates/generic/` -> 1st `--extra-dir` -> 2nd `--extra-dir` ...).

```text
Public Trunk (templates/generic/)          Private Overlay (--extra-dir, last-wins)          Deployed to Host (~/.<host>/)
├── rules/principles.md        ─────────►  (inherited as-is)                         ─────►  rules/principles.md          [Base]
├── rules/model-routing.md     ─────────►  (inherited as-is)                         ─────►  rules/model-routing.md       [Base]
├── rules/roots.md (starter)   ────✕────►  rules/roots.md (extracted from your code) ─────►  rules/roots.md               [Override]
│                                          rules/personal-preferences.md             ─────►  rules/personal-preferences.md [Add]
├── skills/ (4 public skills)  ─────────►  skills/product-gtm/ (heavy band)          ─────►  skills/{4 public + private}  [Add]
│                                          skills/youtube-research/ (light band)     ─────►  skills/youtube-research/     [Add]
├── presets/catalog.tsv        ─────────►  presets/<name>.md (optional map override) ─────►  ~/.agent-trunk/model-map.md  [Override]
└── AGENTS.md / AUDIT.md       ─────────►  templates/{AGENTS,AUDIT}.md (optional)    ─────►  used by setup --extra-dir    [Override]
                                           docs/roadmap.md                           ──✕──►  (not synced; stays private)  [Isolated]
```

### Practical Private Overlay Patterns
1. **Single-Source Language Pinning (`--lang auto` + Personal Rule)**: Keep the installer on `--lang auto` (no generated `response-language.md`) and declare your preferred language once inside `<extra-dir>/rules/personal-preferences.md`.
2. **Tooling & Runtime Policies**: Enforce personal toolchain habits — such as running Python exclusively via `uv run` (`uv run pytest`, `uv run --with <pkg> ...`) — without imposing them on public contributors.
3. **Automatic Routing of Personal Updates**: When `extraDirs` is recorded in `~/.agent-trunk/config.json`, running `grow-roots` or `evolve-trunk` automatically writes personal design criteria and private rules into `<extra-dir>/` rather than dirtying the public `agent-trunk` repo.
4. **Model-Churn-Proof Private Skills**: Route private skills by abstract strength tiers (`heavy` for deep product/strategy critique, `light` for transcript/research gathering) per [`model-routing.md`](./templates/generic/rules/model-routing.md) instead of hardcoding model names.
5. **Project Template Isolation**: `setup.sh` / `setup.ps1` only read overrides from `<extra-dir>/templates/{AGENTS.md,AUDIT.md}`, so your private repo's own root `AGENTS.md` never leaks into other repositories.

---

## On-Demand Model Maps (`catalog.tsv` — 7 Built-in Presets) & CLI Reference

By default, `install.{sh,ps1}` sets `preset = "host-default"`, generating **no** concrete model file so your host's chosen model drives daily work. Passing `--preset <name>` / `-Preset <name>` (or choosing option `2` in Wizard Step 3) deterministically renders `~/.agent-trunk/model-map.md` from [`templates/generic/presets/catalog.tsv`](./templates/generic/presets/catalog.tsv) (12 models across **7 built-in presets**: 4 single-vendor + 3 cross-vendor; `<extra-dir>/presets/<name>.md` overrides last-wins; missing overlay or legacy preset IDs warn and fall back safely to `host-default`).

| Preset (`--preset`) | Category & Implementation Vendor | List Price (USD / 1M in / out) | Commander | Investigator | Implementer | Auditor (Internal) | Consistency | Cross-Vendor Sealed Audit (Tier 1 / Tier 2) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **`host-default`** *(default)* | Host-Selected Model (Zero Lock-In) | Host plan | Host model (`inherit`) | `flash` / `light` | Host model (`inherit`) | Host model (`inherit`) | Host model (`inherit`) | Host distinct-vendor or Same-Vendor Sealed |
| `google` | Single-Vendor (`Google`) | `$1.5-$4 / $7.5-$20` | Gemini 4 Carbon | Gemini 4 Hydrogen | Gemini 4 Carbon / Gemini 4 Neon | Gemini 4 Neon | Gemini 4 Carbon | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `anthropic` | Single-Vendor (`Anthropic`) | `$0.1-$4 / $0.5-$20` | Claude Opus 5.5 | Claude Haiku 5.5 | Claude Sonnet 5.5 | Claude Opus 5.5 | Claude Opus 5.5 | Gemini 4 Neon / Gemini 4 Carbon |
| `openai` | Single-Vendor (`OpenAI`) | `$0.1-$8 / $0.5-$40` | GPT-6.2 Astra | GPT-6 Luna | GPT-6.2 Sol | GPT-6.2 Astra | GPT-6.2 Astra | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `xai` | Single-Vendor (`xAI`) | `$2 / $6` | Grok 4.7 | Grok 4.7 (`low`) | Grok 4.7 (`med->high`) | Grok 4.7 | Grok 4.7 | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `strong` | Cross-Vendor Strong (`Google & Anthropic`) | `$1.5-$4 / $7.5-$20` | Claude Opus 5.5 | Gemini 4 Hydrogen | Gemini 4 Carbon | Claude Opus 5.5 | Gemini 4 Carbon | GPT-6.2 Sol / GPT-6.2 Astra |
| `balanced` | Cross-Vendor Balanced (`Google & Anthropic`) | `$1.5-$3 / $7.5-$15` | Gemini 4 Neon | Gemini 4 Hydrogen | Claude Sonnet 5.5 | Gemini 4 Neon | Claude Sonnet 5.5 | GPT-6.2 Sol / GPT-6.2 Astra |
| `light` | Cross-Vendor Light (`Google & Anthropic`) | `$0.1-$2 / $0.5-$10` | Claude Sonnet 5.5 | Gemini 4 Hydrogen | Gemini 4 Hydrogen | Claude Haiku 5.5 | Claude Sonnet 5.5 | GPT-6.1 Terra / GPT-6.2 Sol |

### Key Installer Flags & Environment Variables (`install.sh` / `install.ps1`)

Precedence for persisted scalar settings (`preset`, `lang`, `budgetProfile`, `backlogThreshold`, `backlogAutoTrigger`) is **CLI flag -> `AGENT_TRUNK_*` env var -> saved `~/.agent-trunk/config.json` -> fresh default**. Target selection (`--target`) and private overlays (`--extra-dir` -> `AGENT_TRUNK_EXTRA_DIR` -> none) are resolved per run.

| Bash Flag | PowerShell 7 Parameter | Env Var Fallback | Default & Purpose |
| --- | --- | --- | --- |
| `--target <id[,id]\|all>` | `-Target <id[,id]\|all>` | — | Per-run: interactive 3-step wizard on TTY; `antigravity` in non-TTY / `--no-prompt` |
| `--preset <name>` | `-Preset <name>` | `AGENT_TRUNK_PRESET` | `host-default` (or `google`, `anthropic`, `openai`, `xai`, `strong`, `balanced`, `light`, `<extra>/presets/<name>.md`) |
| `--lang <auto\|en\|ja>` | `-Lang <auto\|en\|ja>` | — | `auto` (`en`/`ja` generates `response-language.md`; `auto` prunes it) |
| `--budget-profile <economy\|full>` | `-BudgetProfile <economy\|full>` | `AGENT_TRUNK_BUDGET_PROFILE` | `economy` (legacy compatibility flag retained until preset/profile cleanup; runtime rules use consolidated 1-pass sealed audit & R2+ Delta Re-check) |
| `--extra-dir <dir>` | `-ExtraDir "<d1>;<d2>"` | `AGENT_TRUNK_EXTRA_DIR` | Per-run (`:`-separated on POSIX, `;`-separated on Windows); last-wins overlay (omitting both reverts to base-only & prunes overlay entries) |
| `--backlog-threshold <N>` | `-BacklogThreshold <N>` | `AGENT_TRUNK_BACKLOG_THRESHOLD` | `3` (integer `>= 1` pending entries in `evolution/backlog.md` before `Stop` hook notifies) |
| `--backlog-auto-trigger <notify\|evolve>` | `-BacklogAutoTrigger <notify\|evolve>` | `AGENT_TRUNK_BACKLOG_AUTO_TRIGGER` | `notify` (zero-token reminder; `evolve` is opt-in post-process trigger) |
| `--also-link-skills <dir>` | `-AlsoLinkSkills <dir>` | — | Mirror skills into an extra directory (e.g., `~/.agents/skills`) |
| `--skip-shell-guard` / `--skip-git-hook` / `--force-git-hook` | `-SkipShellGuard` / `-SkipGitHook` / `-ForceGitHook` | — | Opt out of shell guard or global Gitleaks hook, or back up & replace an existing custom Git hook |
| `--detail` / `--no-prompt` | `-Detail` / `-NoPrompt` | `AGENT_TRUNK_HOME` | Print per-entry link/copy paths; run non-interactively; override `~/.agent-trunk` |

---

## Repository Layout & Contributor Verification

```text
agent-trunk/
├── AGENTS.md / AUDIT.md              # Project map (<= 40 lines) & Sealed Independent Audit prompt (English SSOT)
├── install.sh / install.ps1          # Step 1 unified global installer (Bash & PowerShell 7)
├── setup.sh / setup.ps1              # Step 2a per-project initializer (AGENTS.md & AUDIT.md)
├── .agents/                          # installer-invariants.md + multi-cloud bootstrap (.agents/install.sh)
├── docs/
│   ├── assets/
│   │   └── hero.png                  # Top hero illustration: hand trowel, central trunk & magic lamp, excavator
│   ├── benchmarks/                   # Track A 4-PR & Sequence v2 3-model N=3 real-app benchmark reports
│   └── host-interop.md               # 10-target capability matrix & cloud sandbox entrypoints
├── scripts/
│   ├── check-drift.sh                # Zero-token PR drift & invariant sensor
│   ├── lib/                          # Shared Bash/PS7 core (common.{sh,ps1}) & SHA-256 *-release.json manifests
│   └── targets/                      # Declarative targets.tsv catalog + thin antigravity/cursor/claude post-hooks
├── templates/
│   ├── generic/                      # Shared English SSOT: AGENTS.md, AUDIT.md, presets/catalog.tsv, rules/, skills/, hooks/
│   └── {cursor,claude}/hooks/        # Thin provider hook protocol adapters only (zero duplicated rules/skills)
└── tests/                            # Isolated BATS (run_bash.sh) & Pester v5 (run_pwsh.ps1) verification suites
```

Contributors modifying scripts, rules, skills, or docs should run the primary verification suite defined in [`AGENTS.md`](./AGENTS.md):

```bash
actionlint
gitleaks git --redact --no-banner . && gitleaks dir --redact --no-banner .
bash scripts/check-drift.sh
bash tests/run_bash.sh
pwsh -NoProfile -ExecutionPolicy Bypass -File ./tests/run_pwsh.ps1
```

---

## License

Released under the [MIT License](./LICENSE).
