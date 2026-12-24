# Host Interoperability & Cloud Bootstrap Reference (SSOT)

Authoritative cross-host capability reference for all 10 targets declared in [`scripts/targets/targets.tsv`](../scripts/targets/targets.tsv). Concrete host names, native tool names, slash commands, and cloud bootstrap entrypoints live here so `templates/generic/` stays 100% editor-neutral and model-agnostic. For the abstract, host-neutral Stage 1 protocol executed by `lamp`, see [`templates/generic/skills/lamp/references/stage1-interop.md`](../templates/generic/skills/lamp/references/stage1-interop.md). Write host notes at the capability level; cite official host docs before adding version-specific env vars, flags, or sandbox semantics.

## 10-Target Capability Matrix

Every row corresponds 1:1 to an ID in `scripts/targets/targets.tsv`.

| Host (`targets.tsv` ID) | Native Question Tool & Mode Caveat | Notable UI Slash / Built-in Commands | Global Rules & Skills Paths | Shared `~/.agents/skills` Support |
| --- | --- | --- | --- | --- |
| `antigravity` | `ask_question` (interactive App/CLI) | `/plan`, `/grill-me`, `/goal`, `/swarm`, `/teamwork`, `/compact` | `~/.gemini/config/{rules,skills,hooks.json}` | Cloud VM via `--also-link-skills ~/.agents/skills` |
| `cursor` | Built-in clarifying questions in Agent/Plan mode (tool name not publicly enumerated in CLI/SDK reference) | `Shift+Tab` Plan Mode, `/review`, `/split-to-prs` | User Rules (GUI) + `~/.cursor/{skills,hooks.json}` + repo `AGENTS.md` | Local/self-hosted reads `~/.agents/skills` (agent-only, not `/` menu); Hosted Cloud Agents read repo-level `.agents/skills`, `.cursor/skills`, and `AGENTS.md` only |
| `claude` | `AskUserQuestion` (interactive Plan & Default modes; 2–4 options) | `/plan`, `/compact`, `/clear`, `/batch`, `/code-review`, `/goal` | `~/.claude/{CLAUDE.md,skills,settings.json}` + repo `AGENTS.md` (when no repo `CLAUDE.md`, v2.1.277+) | Does not read `~/.agents/skills` |
| `codex` | `request_user_input` (**Plan mode only by default**; Default mode behind `default_mode_request_user_input=false`, root thread only; use sequential fallback in Default mode) | `/plan`, `/compact`, `/clear`, `/review`, `/hooks` | `~/.codex/{AGENTS.md,skills}` (32 KiB `project_doc_max_bytes` shared budget) | Reads `~/.agents/skills` (avoid duplicate skill names across `~/.codex/skills` and `~/.agents/skills`) |
| `opencode` | `question` (interactive client required) | `build`/`plan` agents, `/models`, `/agents`, `/undo` | `${XDG_CONFIG_HOME:-~/.config}/opencode/{AGENTS.md,skills}` | Reads `~/.agents/skills` |
| `copilot` | `ask_user` (disabled via `--no-ask-user`, Cloud Agent, or nested subagents) | `/plan`, `/fleet`, `/init`, `rubber-duck` | `~/.copilot/{copilot-instructions.md,skills}` | Reads `~/.agents/skills` |
| `gemini` | `ask_user` (Plan Mode & interactive CLI) | `/plan`, `/compress`, `/memory`, `/init` | `~/.gemini/{GEMINI.md,skills}` (never overwrite `GEMINI_SYSTEM_MD`) | Reads `~/.agents/skills` |
| `qwen` | `ask_user_question` (TUI & Web Shell) | `/plan`, `/compress`, `/init`, `/hooks` | `~/.qwen/{QWEN.md,skills}` + repo `AGENTS.md` | Reads `~/.agents/skills` |
| `kimi` | `AskUserQuestion` (interactive; auto-falls back to text) | `/plan`, `/compact`, `/init`, `/swarm`, `/goal`, `/skill:<name>` | `~/.kimi-code/{AGENTS.md,skills}` | Reads `~/.agents/skills` |
| `kiro` | None (uses `lamp` sequential 1-question-per-turn fallback) | `/plan`, `/spec`, `/compact`, `/goal`, `/hooks` | `~/.kiro/{steering/AGENTS.md,skills}` | Does not document `~/.agents/skills` |

Notes on interactive handoff:
- Host UI slash commands live in the host UI layer and cannot be invoked programmatically; `lamp` may suggest optional upstream entry commands once when appropriate, while Stage 1's portable **Auto Deep Interview** runs natively on every host without depending on host-specific interview commands, and ingests approved `/plan` or interview outputs directly into Stage 1.
- Whenever a native question tool is absent, disabled by mode (e.g., Codex Default mode, Copilot `--no-ask-user`), or running in a headless/subagent surface, `lamp` applies the sequential 1-question-per-turn fallback or documents explicit assumptions / emits an async `STATE.md` `decide` packet.

Notes on Tier 2 same-vendor `heavy` pinning (pin the top-tier model explicitly per audit invocation; never rely on implicit inheritance):
- `antigravity`: launch the auditor subagent with the largest model option (`pro`), not `inherit` (under Orchestrator, `inherit` may resolve to the executor model).
- `claude`: pass the top-tier model alias (e.g., `opus`) on the subagent invocation, keep reasoning effort at max (agent definition or session setting), and confirm no environment override (e.g., `CLAUDE_CODE_SUBAGENT_MODEL*`, effort-level variables) forces a lighter model or lower effort.
- `codex`: use an audit agent under `~/.codex/agents/*.toml` that sets the top-tier `model` and `model_reasoning_effort = "high"` (or higher); omitted fields inherit from the parent thread, so also ensure the audit runs read-only (e.g., spawn it from a read-only session) rather than assuming the agent file enforces the sandbox.
- Other hosts: use the host's explicit per-subagent model selector when available; otherwise run the audit in a fresh session switched to the top-tier model, and record any pinning limitation in the Judge Report `Sealed Backend` field.

## Trunk vs. Host Responsibility Matrix

| Domain | Handled by Host | Owned by `agent-trunk` Trunk |
| --- | --- | --- |
| **Interactive Questions** | Native modal/TUI question widgets and free-text `Other` input | Decision-only question discipline (`1-3` questions, `2-4` options, recommended first), sequential 1-question fallback, and vendor-agnostic multi-turn **Auto Deep Interview** on design-heavy work |
| **Planning & Context Hygiene** | Optional native `/plan` / deep-interview UX, `/compact` / `/compress` / `/clear` | Stage 1 Execution Brief (`Goal`, `scope`, `check`, `Todo`), **Execution Topology** sizing, PR Split Gate, and frictionless downstream plan intake |
| **External Skills** | Native skill discovery, indexing, and slash invocation | External Skill Chaining Contract (on-demand load, interactive loop completion, structured ingestion, non-override of Trunk invariants) |
| **Execution & Model Routing** | Sandbox, planner/executor orchestrator routing, optional parallel execution (`/swarm` etc.), worktree/subagent runtime, ACP transport under `host-default` | Entry-before-parallel discipline (Stage 1 before host `/swarm`), board-external Sealed Independent Audit isolation, optional `auditModel` in `~/.agent-trunk/config.json` |
| **Safety & Verification** | Host permission prompts and hook execution harness | Deterministic physical shell guards (`guard-shell.{sh,ps1}`), Gitleaks hook, unmodified Execution Proof, Same-PR Mechanical Resolution |
| **Audit, Stop Cap & Evolution** | Fresh non-forked session / multi-vendor subagent launch | Sequential board-external exit gates: conditional Gate 2a Goal & Consistency pre-gate (`consistency-audit.md`, two-quote proof) -> Gate 2b Sealed Independent Audit (`AUDIT.md`, Tier 1 light / Tier 2 pinned heavy, Goal/Polar Star drift check), `attempts >= 5` cap, `STATE.md`, and cloud-safe evolution reminders (`evolution/backlog.md` + opt-in `.agents/evolution/backlog.md` + Git first-parent `reviewCadence` via `stop-backlog.{sh,ps1}`) |

## Multi-Cloud Bootstrap Entrypoints

Cloud agent sandboxes share `.agents/install.sh` as the single idempotent Linux bootstrapper (installing SHA-256-verified tools and running `install.sh --target "$targets" --no-prompt --skip-git-hook --also-link-skills "$HOME/.agents/skills"` with default `AGENT_TRUNK_CLOUD_TARGETS="antigravity,claude,cursor"`).

| Cloud Platform | Repo Entrypoint | Default Behavior & Platform Caveats |
| --- | --- | --- |
| **Google Antigravity Cloud** | `.agents/environment.json` -> `bash .agents/install.sh` | Runs `install.sh --target antigravity,claude,cursor --no-prompt --skip-git-hook --also-link-skills "$HOME/.agents/skills"` by default; override target list via `AGENT_TRUNK_CLOUD_TARGETS`. |
| **Cursor Cloud (Background Agents)** | `.cursor/environment.json` (`"install": "bash .agents/install.sh"`) | Hosted Cloud Agents read repo-level files (`AGENTS.md`, `.cursor/rules/*.mdc`, `.agents/skills`), while self-hosted workers also read `~/.cursor/skills` and `~/.cursor/hooks.json`. Headless Linux skips clipboard User Rules with a non-fatal warning. |
| **Claude Code on the Web** | `.claude/settings.json` (`SessionStart` hook) | Gated strictly on `CLAUDE_CODE_REMOTE=true` so local CLI sessions incur zero overhead. Applies to single-repo non-Project cloud sessions; for cross-session persistence across all repos, configure the Cloud Environment Setup Script in `claude.ai/code` to cache `~/.claude/`. |
| **OpenAI Codex Cloud** | Platform Install/Setup script -> `bash .agents/install.sh` | On shared VMs, default `bash .agents/install.sh` exposes trunk skills via `~/.agents/skills` with zero `~/.codex/skills` duplication (repo `AGENTS.md` is read natively). For Codex-dedicated environments needing global `~/.codex/{AGENTS.md,skills}`, run `AGENT_TRUNK_CLOUD_TARGETS=codex bash .agents/install.sh` (skips `~/.agents/skills` since `codex` has `supports_also_skills=0`, avoiding duplicate skill selectors). |
| **GitHub Copilot Cloud Agent** *(reference)* | `.github/workflows/copilot-setup-steps.yml` | Out of scope for repo hook files unless explicitly opted in; wire `.agents/install.sh` inside `copilot-setup-steps.yml` if enabling Copilot Cloud Agent. |
