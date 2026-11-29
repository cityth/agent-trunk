# agent-trunk

[English](./README.md) | [日本語](./README.ja.md) | 简体中文 | [繁體中文](./README.zh-TW.md)

用一根「**农园主干（Garden Trunk）**」统一碎片化的 **AI 编程 IDE / ADE / CLI**（`antigravity`、`cursor`、`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）的**低 Token、模型无关**开发框架。

**「种一棵番茄苗不需要开来一台挖掘机。」** 像打理自我进化的**农园**一样管理代码库：日常用手铲（低 Token 单线 `/lamp`），大工程才召唤 **`Landscaper (Swarm)`** 重型造园编队，把踩过的坑沉淀为零 Token 物理守卫（根）；个人配置通过 `--extra-dir` 叠加，无需 Fork 上游。

![agent-trunk — 一根贯穿各款 AI 编程 IDE / ADE / CLI 的农园主干](./docs/assets/hero.png)

![agent-trunk Architecture and Two-Step Onboarding](./docs/assets/architecture.drawio.png)

---

## 为什么做 `agent-trunk`？

1. **统一碎片化 IDE / ADE / CLI 的一根主干 + 无需 Fork 的个人覆盖层**
   各工具的规则、技能与钩子路径各不相同（`~/.gemini/config/`、`~/.cursor/`、`~/.claude/CLAUDE.md`、`~/.codex/AGENTS.md` 等）。`agent-trunk` 通过 [`scripts/targets/targets.tsv`](./scripts/targets/targets.tsv) 统一分发通用主干（`templates/generic/`），个人偏好与规则通过 `--extra-dir` 叠加覆盖，零 Fork 维护成本。
2. **魔法神灯 `/lamp` —— 零中途人工等待、端到端自动完赛**
   无需死记繁琐命令。`/lamp <需求>` 会收敛出 1 页 **Execution Brief**，与宿主原生命令（`/plan`、`/grill-me`、Plan Mode 等）及第三方 `SKILL.md` 双向协作，持续输出 `[Progress k/N]` 心跳，自动完成验证、审计与 **Judge Report**。
3. **越用越省的「复利式农园管理」与 Token 成本纪律**
   借鉴 [Cloudflare *Code Mode*](https://blog.cloudflare.com/code-mode-mcp/) 与 [OpenAI *Harness engineering*](https://openai.com/index/harness-engineering/)，按**前置、开发中、开发后**三阶段切换工具：**`till-repo`** 首次翻土建园；日常默认以无并行税的 **`Single` × `economy`** 运行（仅在大型/高风险工程调动 **`Landscaper (Swarm)`** 造园编队）；开发后通过 **`grow-roots` / `evolve-trunk`** 将踩过的坑与个人工程准则（`roots.md`）沉淀为零 Token 机械围栏。
4. **模型无关的主干 + 反迎合「密封独立审计」**
   常驻规则不含具体厂商模型名，默认 `host-default` 与抽象档位（`light` / `medium` / `heavy`），具体配角按需从 [`catalog.tsv`](./templates/generic/presets/catalog.tsv) 渲染至 `~/.agent-trunk/model-map.md`。汲取 [`pstack`](https://github.com/backnotprop/pstack) 与 [Cloudflare 风险分层审查](https://blog.cloudflare.com/ai-code-review/) 思路，以严格隔离的 **密封独立审计（[`AUDIT.md`](./AUDIT.md)）**（[arXiv:2605.00914](https://arxiv.org/abs/2605.00914)）取代易迎合的多角色辩论（[arXiv:2509.23055](https://arxiv.org/abs/2509.23055), [arXiv:2604.02668](https://arxiv.org/abs/2604.02668)）。

---

## `agent-trunk` 如何把 Token 消耗压到最低

| 常见 Agent 配置中的 Token 黑洞 | `agent-trunk` 的压缩手段 |
| --- | --- |
| **每轮都重复计费的臃肿 `always_on` 系统规则** | 常驻规则由 CI 施加硬性行数/字符上限（`principles.md` 65 行以内、`model-routing.md` 65 行以内、`roots.md` 80 行以内、项目 `AGENTS.md` 40 行以内）。重型细则（[`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md)、[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)）、`model-map.md` 与全部 9 个技能在**按需加载前为 0 Token**。 |
| **日常小改动也拉起多智能体蜂群**（`2–4x` Token 开销） | `economy`（默认）在 `1–30` 个文件范围内采用 `investigator = 0` 的 **`Single`** 单线模式；仅在用户显式开启或大型高风险场景需要规避上下文溢出时，才启用 **`Landscaper`（`Swarm`）**。 |
| **每轮都全量重扫上下文的冗余审查循环** | 经机器验证（`0 failures`）的纯文档/微小改动及声明的 `Audit-Exempt Paths` 在 `Tier 0` 下以 **0 子代理**直接通过，且 `AGENTS.md` 的 Fast Path 会在纯文档改动时跳过重型测试套件；`economy` 的 Tier 1/2 省略冗余的内部全量审计，**直连 1 次合并密封审计**；局部修复后的 R2+ 复核仅执行轻量 **Delta Re-check**（旧缺陷 + 修复 diff + 执行日志），不再全量重审。 |
| **让大模型盯防安全命令与吞吐冗长测试日志** | 危险 Shell 拦截（`guard-shell`）、暂存区密钥扫描（`gitleaks`）与待办积压计数（`stop-backlog`）均以 **0 Token 原生脚本**执行，并配合 [`rtk`](https://github.com/rtk-ai/rtk)（`rtk --tee`）压缩冗长测试输出，同时保留原始尾部日志作为审计证据。 |

### 本仓库实测数据：每轮固定上下文占用

| 分层 | 追踪文件数 | 总行数 | 估算 Token（`chars / 4`） | 每轮计费？ |
| --- | :---: | :---: | :---: | :---: |
| **常驻主干 + 项目地图**（`AGENTS.md`、`principles.md`、`model-routing.md`、`roots.md`） | 4 | 170 | **约 5,280** | 是 |
| **按需加载层：技能、细则、Schema 与审计**（9 个 `SKILL.md`、4 个技能参考/Schema、`AUDIT.md`、`catalog.tsv`、`.agents/rules/installer-invariants.md`） | 16 | 1,305 | **约 33,070** | **否（调用前 0 Token）** |
| **若全部每轮常驻的合计占用** | 20 | 1,475 | 约 38,350 | **每轮削减约 86% 固定上下文**（20 轮会话约节省 66 万 input tokens） |

> **真实应用基准测试（Track A 连续 4 PR 对比 `heavy` 群集 + Track C Sequence v2：3 个前沿模型 × `N = 3` = 54 个 PR）**：
> - **对比 `heavy` 常驻多代理**（[`docs/benchmarks/chronological-4pr.md`](./docs/benchmarks/chronological-4pr.md)）：`heavy` 仅 **PR 1 就膨胀到 `+1,656` 行 / 15 个文件且耗时超 21 分钟未完**；`agent-trunk` 以 **19 分 45 秒、累计 `+855` 行** 跑完全部 4 个 PR，**PR 2 纯文档仅用 60 秒且 0 子代理**（`Fast Path` + `Tier 0`），并在 **PR 3 中由 Tier 2 密封审计在提交前拦截了明文密钥泄漏**。
> - **3 模型跨厂商 `N = 3` 返工与实付 USD 基准**（[`docs/benchmarks/sequence-v2-cross-model.md`](./docs/benchmarks/sequence-v2-cross-model.md)）：面向模糊的 3 个月业务需求，在 **Claude Sonnet 5.5、Claude Opus 5.5、Gemini 4 Neon** 上全部实现 **返工 `3.0–3.7 次 -> 0 次`（27/27 PR 一次通过）**、**总写入 KB 削减 53%–69%**；**即便包含 Tier 2 密封审计计费，Sonnet 总费用仍降低 11.5%（`$3.15 -> $2.78`，提速 3.0 倍），Opus 降低 9.0%（`$8.48 -> $7.72`）**，且 **`Sonnet 5.5 + agent-trunk`（`$2.78` / 193 秒）以 1/3 成本、6.3 倍速度全面超越 `Opus 5.5 vanilla`（`$8.48` / 1,215 秒）**。

---

## 快速上手：两步式接入指南

`agent-trunk` 将 **Step 1（每台机器一次）** 与 **Step 2（每个仓库一次）** 清晰拆分：全局规则与技能集中保持 DRY，每个仓库只需维护一份极简（40 行以内）且经实跑验证的本地地图。

### 前置条件
- **将克隆后的仓库保留在固定路径**（例如 `~/agent-trunk`）：在 macOS / Linux / WSL 下，`install.sh` 会创建指向该目录的条目级符号链接。
- **Windows 环境需要 PowerShell 7（`pwsh`）** 来运行全部 `.ps1` 脚本。
- **可选外部工具**（未安装时会自动优雅跳过，绝不擅自自动安装）：
  - [`gitleaks`](https://github.com/gitleaks/gitleaks)（`brew install gitleaks` / `winget install Gitleaks.Gitleaks`）—— 启用全局 `pre-commit` 钩子的密钥泄漏扫描。
  - [`rtk`](https://github.com/rtk-ai/rtk)（`brew install rtk` / `winget install rtk-ai.rtk`）—— 通过 `rtk --tee` 压缩命令输出 Token，并由 `guard-shell` 自动归一化识别。

---

### Step 1 — 机器级全局安装（每台机器运行一次：`install.sh` / `install.ps1`）

一键部署公共主目录（`~/.agent-trunk/`）、模型无关的常驻规则、9 个共享技能、物理 Shell 守卫、零 Token `Stop` 待办钩子以及全局 Gitleaks `pre-commit` 钩子。

**macOS / Linux / WSL**
```bash
git clone https://github.com/cityth/agent-trunk.git ~/agent-trunk
cd ~/agent-trunk

# 启动 3 步交互式向导（自动检测本机已安装的宿主）
./install.sh

# 或直接指定目标宿主 / 全部宿主部署
./install.sh --target claude,cursor,codex
./install.sh --target all --extra-dir ~/agent-trunk-private
```

**Windows（PowerShell 7）**
```powershell
git clone https://github.com/cityth/agent-trunk.git "$HOME\agent-trunk"
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1"

# 或指定目标宿主并叠加个人覆盖层
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1" `
  -Target claude,cursor,codex -ExtraDir "$HOME\agent-trunk-private"
```

在交互式终端中不带 `--target` / `-Target` 运行安装脚本，将进入 **3 步向导**：
1. **选择目标宿主**：以 2 列网格展示全部 10 款宿主并标注 `[detected]` 与 `[synced]`（支持 `d` 选已检测项、`a` 全选、`1-3` 范围或逗号分隔 ID）。
2. **回复语言** *（托管规则类宿主）*：`auto`（默认，跟随用户或项目语言）、`en` 或 `ja`。
3. **`Landscaper (Heavy Harness)` 模型映射** *（可选）*：`1) Host default (Recommended)`（零具体模型绑定）或 `2) Configure vendor / multi-vendor map`（从 `catalog.tsv` 的 7 套内置预设中选择，附每百万 Token USD 标价）。

安装结束后，脚本会输出紧凑的 **Setup Summary**、**Deployment Changes**（`+新增 / ~更新 / =未变 / -清理`；传入 `--detail` / `-Detail` 可查看逐文件路径）、可选的 **On-Demand Model Map** 以及 **Next Steps**。

---

### Step 2 — 仓库级初始化（每个项目运行一次：`setup` + `till-repo`）

**`setup` 在打开代理前安全落盘模板文件；`till-repo` 让代理侦察代码库并写入经实跑通过的验证命令与项目规则。**

| 子步骤 | 工具 | 作用 |
| --- | --- | --- |
| **2a. 落盘模板** | `setup.sh` / `setup.ps1` | 将 [`AGENTS.md`](./templates/generic/AGENTS.md)（40 行以内项目地图模板）与 [`AUDIT.md`](./AUDIT.md)（密封独立审计提示词）安全复制到项目根目录。内容一致时自动跳过，存在差异时交互询问 `[b] 备份后替换 / [o] 覆盖 / [s] 跳过`（非 TTY 模式自动备份）。 |
| **2b. 翻土建园** | `till-repo` 技能 | 扫描 lockfile、配置文件与目录边界，**实际运行并确认通过** `typecheck` / `lint` / `test` / `build` 命令后再写入 `AGENTS.md`（40 行以内），按需生成主题化的 `.agents/rules/*.md` 与基础静态检查；仅在代码无法推断隐性约定时以每次 1 问的方式确认。 |

**macOS / Linux / WSL**
```bash
~/agent-trunk/setup.sh /path/to/your-project
# 可选：从 <extra-dir>/templates/ 覆盖 AGENTS.md / AUDIT.md
~/agent-trunk/setup.sh --extra-dir ~/agent-trunk-private /path/to/your-project
```

**Windows（PowerShell 7）**
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\setup.ps1" C:\path\to\your-project
```

落盘后，在惯用的 IDE / CLI 中打开该项目，对代理说一次即可：
> 运行 `till-repo`，初始化本仓库的 `AGENTS.md` 与验证命令。

---

### Step 3 — 日常开发：擦亮魔法神灯 `/lamp`

农园翻土完成后，日常开发只需要一个动作——**像擦亮神灯一样输入 `/lamp <你想做的任何事>`**，剩下的全程交给它：
- **把零散想法收束为清晰契约（Stage 1）**：用 1–3 句话复述真实目标（Goal），仅针对真正需要人类拍板的决策调用宿主原生提问 UI（不支持时降级为每轮 1 问），评估 PR 拆分门槛（`> 30` 文件或 `>= 4` 领域），在入口处一次性确认 1 页 **Execution Brief**。
- **与宿主命令及外部技能无缝双向路由**：
  - *上行引导*：遇到高度开放的架构难题时，`lamp` 会在入口一次性建议先用宿主的深度访谈或规划命令（`/grill-me`、`/plan`、Plan Mode 等）。
  - *下行免确认直通*：已经跑完 `/plan` 或需求访谈？直接把结果交给 `lamp`——已敲定的决策会直接导入并跳过 Stage 1 重复确认，立刻开干。
  - *外部 `SKILL.md` 串联*：按需发现并调用宿主上已安装的第三方技能（例如通过 `npx skills add` 安装的技能）补充领域能力，同时始终守住 `agent-trunk` 的物理安全护栏、Execution Proof 与密封独立审计。
- **中途零人工盯盘跑完全程（Stage 2）**：持续输出 `[Progress k/N]` 心跳，在 **No Mid-Run Human Bottleneck** 原则下自动完成一次验证、**密封独立审计**并交付 **Judge Report**。

---

### 文件落盘一览（全 10 款宿主部署映射）

- **公共主目录（`~/.agent-trunk/`，可通过 `AGENT_TRUNK_HOME` 覆写）**：
  - `config.json` —— 跨宿主配置 SSOT（`preset`［默认 `host-default`］、`lang`、`budgetProfile`［`economy` | `full`］、`backlogThreshold`、`backlogAutoTrigger`、`extraDirs`）
  - `model-map.md` —— 供 `Landscaper` 与跨厂商审计按需读取的角色映射表（`host-default` 下不生成；升级时自动清理旧版 `model-preset.md`）
  - `generated/rules/response-language.md` —— 仅在显式设置 `--lang en|ja` 时生成（切回 `auto` 时自动清理）
  - `evolution/backlog.md` —— 由 `lamp` Phase 5 记录的跨项目规则/传感器演进候选
  - `state/<project-slug>/tasks.json` —— 位于工作树之外的 `Swarm` 状态机文件
- **全局 Git 钩子（`~/.git-hooks/pre-commit`）**：通过 `gitleaks` 扫描暂存区密钥，同时链式调用仓库本地 `pre-commit` 与 24 个安全 Git 钩子（`pre-push`、`commit-msg`、LFS 等）。

| `--target` / `-Target` | 宿主 | 全局规则目标路径 | 全局技能目标路径 | 集成钩子与附加能力 |
| --- | --- | --- | --- | --- |
| `antigravity` *（默认）* | Antigravity | `~/.gemini/config/rules/*.md` | `~/.gemini/config/skills/*`（+ 可选 `--also-link-skills`） | `hooks.json`（`guard-shell`：危险命令 `deny`，其余 `ask`） |
| `cursor` | Cursor | 剪贴板 -> `Settings > Rules > User Rules` | `~/.cursor/skills/*` | `hooks.json`（`beforeShellExecution` + `stop-backlog`）+ `globalCursorIgnoreList` |
| `claude` | Claude Code | `~/.claude/CLAUDE.md`（托管区块） | `~/.claude/skills/*` | `settings.json`（`PreToolUse` [`Bash`] + `Stop` [`stop-backlog`]） |
| `codex` | OpenAI Codex CLI | `~/.codex/AGENTS.md`（托管区块） | `~/.codex/skills/*` | 声明式部署（`targets.tsv`） |
| `opencode` | OpenCode | `${XDG_CONFIG_HOME:-~/.config}/opencode/AGENTS.md` | `${XDG_CONFIG_HOME:-~/.config}/opencode/skills/*` | 声明式部署（`targets.tsv`） |
| `copilot` | GitHub Copilot CLI | `~/.copilot/copilot-instructions.md` | `~/.copilot/skills/*` | 声明式部署（`targets.tsv`） |
| `gemini` | Gemini CLI | `~/.gemini/GEMINI.md` | `~/.gemini/skills/*` | 声明式部署（`targets.tsv`） |
| `qwen` | Qwen Code | `~/.qwen/QWEN.md` | `~/.qwen/skills/*` | 声明式部署（`targets.tsv`） |
| `kimi` | Kimi Code CLI | `~/.kimi-code/AGENTS.md` | `~/.kimi-code/skills/*` | 声明式部署（`targets.tsv`） |
| `kiro` | Kiro | `~/.kiro/steering/AGENTS.md` | `~/.kiro/skills/*` | 声明式部署（`targets.tsv`） |

> **宿主互操作与多云沙盒引导**：DeepSeek 可直接通过 `claude`、`codex` 或 `opencode` 接入。关于各宿主原生提问工具、UI 命令双向交接（`/plan`、`/grill-me` 等）以及云端沙盒自动引导（跨 Antigravity Cloud、Cursor Cloud、Claude Code on the Web 与 Codex Cloud 的 `bash .agents/install.sh`），请参阅 **[`docs/host-interop.md`](./docs/host-interop.md)**。

### 环境差异与日常升级说明
- **安全共存与自动清理**：每个目标宿主只通过 `.agent-trunk-manifest.json` 追踪自己托管的条目（`managed-file` 类宿主仅在 `<!-- BEGIN/END agent-trunk managed rules -->` 区块内合并，附带 `.bak` 备份与损坏标记 fail-closed 检查），绝不碰触用户自有规则或第三方技能（`npx skills add`）。
- **`git pull` 后的同步策略**：
  - **Unix（`install.sh`）**：全部 10 款宿主的技能目录与 `antigravity` 规则（`rules_mode=dir`）均采用条目级符号链接，修改既有技能文件（及 `antigravity` 规则）后 `git pull` 即生效；但 8 款 **`managed-file` 宿主**（`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）会将规则文本内联到托管区块，**`cursor`** 需经剪贴板粘贴——因此每当 `rules/*.md` 或 `catalog.tsv` 变更、或新增/删除规则与技能时，请重新执行 `install.sh`。
  - **Windows（`install.ps1`）**：因部分宿主扫描技能时会跳过 NTFS Junction，脚本以带 SHA-256 校验的实体目录副本部署（并自动迁移旧版 Junction），因此每次 `git pull` 后请重新运行 `install.ps1`。
  - **重跑时的持久配置 vs. `--extra-dir` / `--target`**：重跑安装脚本会自动保留 `~/.agent-trunk/config.json` 中已保存的标量配置（`preset`、`lang`、`budgetProfile`、`backlogThreshold`、`backlogAutoTrigger`），而 `--target` / `-Target` 与 `--extra-dir` / `-ExtraDir` 按次生效——若未设置 `AGENT_TRUNK_EXTRA_DIR` 且省略 `--extra-dir`，脚本会按预期回退到纯公开基线并清理覆盖层条目（建议在 Shell 配置中导出 `AGENT_TRUNK_EXTRA_DIR`，或重跑时传入相同的 `--extra-dir` / `-ExtraDir`）。
- **Cursor User Rules**：`install` 会把剥离 frontmatter 后的 `principles.md` + `roots.md` 复制到剪贴板；首次安装及规则变更后粘贴到 **Cursor Settings > Rules > User Rules** 即可。
- **Husky / Python `pre-commit` 用户**：仓库本地设置了 `core.hooksPath`（如 Husky）会覆盖全局 Git 钩子，Python `pre-commit` 在存在全局 `core.hooksPath` 时也会拒绝执行 `pre-commit install`。在此类机器上请传入 `--skip-git-hook` / `-SkipGitHook`，并在 `.pre-commit-config.yaml` 中运行 `gitleaks`。

---

## 技能体系与作用机制

### 覆盖 3 个生命周期阶段的 9 大农园技能

完整契约分别沉淀在各自的单一事实来源中：[`principles.md`](./templates/generic/rules/principles.md)、[`model-routing.md`](./templates/generic/rules/model-routing.md)、[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)、[`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md) 以及 [`AUDIT.md`](./AUDIT.md)。

| 农园阶段 | 技能 | 职责与交接边界 |
| --- | --- | --- |
| **Before · 翻土建园（`0 -> 1`）** | [`till-repo`](./templates/generic/skills/till-repo/SKILL.md) | 单次仓库初始化：探测技术栈、实跑验证命令、填充 `AGENTS.md`（40 行以内，含 `Fast Path` 与 `Audit Scope`）及 `.agents/rules/*.md`，建立基线零 Token 检查。 |
| **During · 擦亮神灯（`In-PR`）** | [`lamp`](./templates/generic/skills/lamp/SKILL.md) *（魔法神灯总入口）*<br>+ **Landscaper（`Swarm` 造园编队）**：<br>[`commander`](./templates/generic/skills/commander/SKILL.md), [`investigator`](./templates/generic/skills/investigator/SKILL.md), [`implementer`](./templates/generic/skills/implementer/SKILL.md), [`auditor`](./templates/generic/skills/auditor/SKILL.md), [`consistency`](./templates/generic/skills/consistency/SKILL.md) | `lamp` 承接任意口语需求或宿主 `/plan`，生成带 `Todo (N items)` 的 **Execution Brief**，输出 **Progress Heartbeat**（`[Progress k/N]`），默认以低 Token **`Single`** 执行，遇到大型/高风险工程则召集 **`Landscaper (Heavy Harness)`** 编队，同 PR 补齐回归防线、执行 **密封独立审计**，并将可复用经验写入 `~/.agent-trunk/evolution/backlog.md`。 |
| **After · 培根壮干（`1 -> N`）** | [`evolve-trunk`](./templates/generic/skills/evolve-trunk/SKILL.md), [`grow-roots`](./templates/generic/skills/grow-roots/SKILL.md) | 复利式农园养护：`evolve-trunk` 把 `evolution/backlog.md` 积压项与审计教训转化为零 Token 确定性检查并裁剪过时规则；`grow-roots` 从真实代码中提炼你的个人工程判断准则，持续滋养 `roots.md`。 |

### Harness 执行流：`lamp`、宿主双向交接与 `Landscaper (Swarm)`

![lamp and Landscaper Harness Execution Flow](./docs/assets/harness-flow.drawio.png)

#### 条件路由矩阵：变更规模 × 预算档位（`economy` | `full`）× 风险分级

![Routing and Decision Matrix](./docs/assets/routing-matrix.drawio.png)

- **两条正交轴**：预算档位（默认 `economy` | `full`）独立于执行形态（`Single` vs `Swarm`）与模型映射，会同步切换 5 项能力（`Swarm` 触发阈值、`investigator` 并发数、单轮 vs 两阶段审计、R2+ Delta vs Full 复审、PR 内自动变异测试）。
- **可改默认值 + 按任务覆写**：可随时通过 `--budget-profile <economy|full>` / `AGENT_TRUNK_BUDGET_PROFILE`（`~/.agent-trunk/config.json`）修改机器默认值，遇到不便拆分的大型或高风险任务时也可按次覆写（如 `/lamp full ...`）。
- **`economy` 下启动 `Swarm` 的条件与入口确认**：`economy` 默认走 `Single`（仅在 `17–30` 文件 × `2–3` 领域有上下文溢出风险时可选 2 通道，或由用户显式开启）。对未规划需求，Stage 1 会先给出 Execution Brief（明确 `Single`/`Swarm` 与 PR 拆分方案），**经入口确认 OK 后**才进入 Stage 2（已批准 `/plan`、明确单点修 Bug 或显式"按原样执行"则直通）。
- **执行前预判规模与隔离模式**：Stage 1 评估时，`economy` 由父席直接读文件（`investigator = 0`，宽范围最多 `1`），轻量如普通 Plan Mode；`full` 才会并发派出只读调查员。`Single`/`Swarm`（文件数 × 独立领域 × 风险）与 `git worktree`（`<= 30s`）vs `disjoint_scope`（重构建 `> 1 min` / 非 Git）均在 Brief 阶段即确定呈现。

#### `Landscaper`（重型 Harness / `Swarm`）：角色职责、指令/评审拓扑与状态机

![Landscaper Heavy Harness Roles, Topology and State Machine](./docs/assets/landscaper-swarm.drawio.png)

### 四大结构化机制

1. **严格的席位隔离（`LOAD` / `MUST NOT LOAD`）与双败升级**
   在 `Landscaper`（`Swarm`）模式下，仅 `implementer` 拥有代码写权限，仅 `commander` 拥有工作树外 `tasks.json` 写权限，所有验证席位 100% 只读。每个席位只加载必需上下文（`LOAD` / `MUST NOT LOAD`），且仅在连续 2 次验证或审计失败后才对失败席位沿 `model_tier` 或 `reasoning_effort` 做 `0 -> 1` 升级（[`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md)）。
2. **零 Token 物理守卫与同 PR 机械化闭环**
   - **物理 Shell 守卫（`guard-shell.{sh,ps1}`）**：拦截 `git push --force/-f`、`git reset --hard`、直接合并入 `main`/`master`、明文 `.env` 读取（放行 `.env.example`）及仓库外 `rm -rf` / `Remove-Item -Recurse -Force`，并在评估前自动剥离归一化 `rtk` 包装器（`rtk --tee`、`rtk proxy`、`rtk exec --` 等）。
   - **零 Token 积压 `Stop` 钩子（`stop-backlog.{sh,ps1}`）**：通过纯 POSIX `sh`/`awk` 或 PowerShell 7 统计 `evolution/backlog.md` 中围栏代码块外的 `## [YYYY-MM-DD]` 条目，达到 `backlogThreshold`（默认 `3`）时零 Token 提醒且杜绝死循环。
   - **同 PR 回归铁律**：凡验证或审计捕获的缺陷，必须在同一个 PR 内以类型、回归测试或静态检查固化解决，而非靠口头提示词打补丁。
3. **密封独立审计（`AUDIT.md` —— 上下文独立 + 信息受限）**
   - 依据 [`model-routing.md`](./templates/generic/rules/model-routing.md) 的真实风险分级：`Tier 0 — skip`（经机器验证的低风险文档/微小改动直接放行）、`Tier 1 — budget audit`，以及覆盖安全/认证/密钥、计费、破坏性操作、钩子/守卫、破坏性契约变更、大型运行时改动或重复失败的 `Tier 2 — final gate`。
   - **强制不变量**：在全新非分叉会话中运行，彻底隔离实现对话、内部审计结论与 `~/.agent-trunk/state/`，仅接收 `AUDIT.md`、`git diff HEAD`（`git add -N .` 之后）与未删改的 Execution Proof；输出单行 `LGTM` 或 `[path:line] Defect | Proof: <1-line repro>`。
   - **零等待后端解析**：在具备原生多厂商子代理或 **ACP（Agent Client Protocol）** 的宿主上自动优先 **Cross-Vendor Sealed**（兼得上下文隔离与跨厂商视角）；在单厂商或云端宿主上自动通过 **Same-Vendor Sealed** 闭环，拒绝灰区 CLI 管道拼装或人工复制粘贴等待。
4. **首尾双端人工把关（`No Mid-Run Human Bottleneck`）**
   人工检查点只存在于**入口**（Stage 1 Brief / PR 拆分门槛）与**出口**（Judge Report / PR 审批）。卡住的任务谱系（`attempts >= 5` 或触发 `budgetCap`）会干净地异步落盘至 `STATE.md`，绝不阻塞其他无关任务。

---

## 个人覆盖层（`--extra-dir` / `-ExtraDir`）：叠加私有规则与技能

保持公开 `agent-trunk` 仓库一尘不染，从独立目录（例如 `agent-trunk-private/`）叠加个人规则、专属 `roots.md`、自定义预设与私有技能。条目按**后者优先（last-wins）**顺序合并（`templates/generic/` -> 第 1 个 `--extra-dir` -> 第 2 个 `--extra-dir` ...）。

```text
Public Trunk (templates/generic/)          Private Overlay (--extra-dir, last-wins)          Deployed to Host (~/.<host>/)
├── rules/principles.md        ─────────►  (原样继承)                                 ─────►  rules/principles.md          [Base]
├── rules/model-routing.md     ─────────►  (原样继承)                                 ─────►  rules/model-routing.md       [Base]
├── rules/roots.md (初始模板)   ────✕────►  rules/roots.md (从你的真实代码提炼)       ─────►  rules/roots.md               [Override]
│                                          rules/personal-preferences.md             ─────►  rules/personal-preferences.md [Add]
├── skills/ (9 个公开技能)      ─────────►  skills/product-gtm/ (heavy 档位)          ─────►  skills/{9 公开 + 私有}       [Add]
│                                          skills/youtube-research/ (light 档位)     ─────►  skills/youtube-research/     [Add]
├── presets/catalog.tsv        ─────────►  presets/<name>.md (可选映射覆盖)          ─────►  ~/.agent-trunk/model-map.md  [Override]
└── AGENTS.md / AUDIT.md       ─────────►  templates/{AGENTS,AUDIT}.md (可选)        ─────►  供 setup --extra-dir 使用    [Override]
                                           docs/roadmap.md                           ──✕──►  (不同步，保持私密)           [Isolated]
```

### 实用覆盖层模式
1. **单点锁定回复语言（`--lang auto` + 个人规则）**：安装器保持 `--lang auto`（不生成 `response-language.md`），只在 `<extra-dir>/rules/personal-preferences.md` 中声明一次惯用语言。
2. **工具链与运行时约定**：将个人工具习惯（如 Python 一律使用 `uv run`：`uv run pytest`、`uv run --with <pkg> ...`）留在私有层，不强加给公开仓库贡献者。
3. **个人沉淀自动分流**：只要 `~/.agent-trunk/config.json` 记录了 `extraDirs`，运行 `grow-roots` 或 `evolve-trunk` 时会自动把个人准则与私有规则写进 `<extra-dir>/`，不会弄脏公开仓库。
4. **抗模型迭代的私有技能**：私有技能按 [`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md) 的抽象 **Model Strength Bands** 路由（深度策略/产品评审用 `heavy`，字幕/资料抓取用 `light`），避免硬编码模型名。
5. **项目模板隔离**：`setup.sh` / `setup.ps1` 只从 `<extra-dir>/templates/{AGENTS.md,AUDIT.md}` 读取覆盖模板，私有仓库根目录自身的 `AGENTS.md` 绝不会误同步到其他项目。

---

## 按需模型映射（`catalog.tsv` —— 7 套内置预设）与 CLI 参考

默认情况下，`install.{sh,ps1}` 将 `preset` 设为 `"host-default"`，**不生成**任何具体模型文件，日常完全由宿主当前所选模型驱动。传入 `--preset <name>` / `-Preset <name>`（或在向导第 3 步选 `2`）时，脚本会从 [`templates/generic/presets/catalog.tsv`](./templates/generic/presets/catalog.tsv) 确定性地渲染 `~/.agent-trunk/model-map.md`（共 12 个模型、**7 套内置预设**：4 套单厂商 + 3 套跨厂商；`<extra-dir>/presets/<name>.md` 后者优先覆盖；缺失覆盖文件或旧预设 ID 会给出告警并安全回退至 `host-default`）。

| 预设（`--preset`） | 分类与实现厂商 | 标价（USD / 1M 输入 / 输出） | Commander | Investigator | Implementer | Auditor（内部） | Consistency | 跨厂商密封审计（Tier 1 / Tier 2） |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **`host-default`** *（默认）* | 宿主所选模型（零绑定） | 跟随宿主套餐 | 宿主模型（`inherit`） | `flash` / `light` | 宿主模型（`inherit`） | 宿主模型（`inherit`） | 宿主模型（`inherit`） | 宿主异厂商或 Same-Vendor Sealed |
| `google` | 单厂商（`Google`） | `$1.5-$4 / $7.5-$20` | Gemini 4 Carbon | Gemini 4 Hydrogen | Gemini 4 Carbon / Gemini 4 Neon | Gemini 4 Neon | Gemini 4 Carbon | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `anthropic` | 单厂商（`Anthropic`） | `$0.1-$4 / $0.5-$20` | Claude Opus 5.5 | Claude Haiku 5.5 | Claude Sonnet 5.5 | Claude Opus 5.5 | Claude Opus 5.5 | Gemini 4 Neon / Gemini 4 Carbon |
| `openai` | 单厂商（`OpenAI`） | `$0.1-$8 / $0.5-$40` | GPT-6.2 Astra | GPT-6 Luna | GPT-6.2 Sol | GPT-6.2 Astra | GPT-6.2 Astra | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `xai` | 单厂商（`xAI`） | `$2 / $6` | Grok 4.7 | Grok 4.7（`low`） | Grok 4.7（`med->high`） | Grok 4.7 | Grok 4.7 | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `strong` | 跨厂商强力档（`Google & Anthropic`） | `$1.5-$4 / $7.5-$20` | Claude Opus 5.5 | Gemini 4 Hydrogen | Gemini 4 Carbon | Claude Opus 5.5 | Gemini 4 Carbon | GPT-6.2 Sol / GPT-6.2 Astra |
| `balanced` | 跨厂商均衡档（`Google & Anthropic`） | `$1.5-$3 / $7.5-$15` | Gemini 4 Neon | Gemini 4 Hydrogen | Claude Sonnet 5.5 | Gemini 4 Neon | Claude Sonnet 5.5 | GPT-6.2 Sol / GPT-6.2 Astra |
| `light` | 跨厂商轻量档（`Google & Anthropic`） | `$0.1-$2 / $0.5-$10` | Claude Sonnet 5.5 | Gemini 4 Hydrogen | Gemini 4 Hydrogen | Claude Haiku 5.5 | Claude Sonnet 5.5 | GPT-6.1 Terra / GPT-6.2 Sol |

### 常用安装器参数与环境变量（`install.sh` / `install.ps1`）

持久化标量设置（`preset`、`lang`、`budgetProfile`、`backlogThreshold`、`backlogAutoTrigger`）的优先级为：**CLI 参数 -> `AGENT_TRUNK_*` 环境变量 -> 已保存的 `~/.agent-trunk/config.json` -> 默认值**。目标宿主（`--target`）与私有覆盖层（`--extra-dir` -> `AGENT_TRUNK_EXTRA_DIR` -> 无）按每次运行解析。

| Bash 参数 | PowerShell 7 参数 | 环境变量兜底 | 默认值与用途 |
| --- | --- | --- | --- |
| `--target <id[,id]\|all>` | `-Target <id[,id]\|all>` | — | 按次解析：TTY 下启动 3 步交互向导；非 TTY / `--no-prompt` 默认 `antigravity` |
| `--preset <name>` | `-Preset <name>` | `AGENT_TRUNK_PRESET` | `host-default`（可选 `google`、`anthropic`、`openai`、`xai`、`strong`、`balanced`、`light` 或 `<extra>/presets/<name>.md`） |
| `--lang <auto\|en\|ja>` | `-Lang <auto\|en\|ja>` | — | `auto`（`en`/`ja` 生成 `response-language.md`；`auto` 清理该文件） |
| `--budget-profile <economy\|full>` | `-BudgetProfile <economy\|full>` | `AGENT_TRUNK_BUDGET_PROFILE` | `economy`（合并单轮外部审计与 R2+ Delta Re-check；`full` 启用多通道默认规模与两阶段防线） |
| `--extra-dir <dir>` | `-ExtraDir "<d1>;<d2>"` | `AGENT_TRUNK_EXTRA_DIR` | 按次解析（POSIX 用 `:` 分隔，Windows 用 `;` 分隔）；后者优先覆盖（两者均省略则回退公开基线并清理覆盖层条目） |
| `--backlog-threshold <N>` | `-BacklogThreshold <N>` | `AGENT_TRUNK_BACKLOG_THRESHOLD` | `3`（`evolution/backlog.md` 中触发 `Stop` 钩子提醒的待处理条目阈值，`>= 1`） |
| `--backlog-auto-trigger <notify\|evolve>` | `-BacklogAutoTrigger <notify\|evolve>` | `AGENT_TRUNK_BACKLOG_AUTO_TRIGGER` | `notify`（零 Token 提醒；`evolve` 为显式开启的后处理触发模式） |
| `--also-link-skills <dir>` | `-AlsoLinkSkills <dir>` | — | 将技能额外镜像链接到指定目录（如 `~/.agents/skills`） |
| `--skip-shell-guard` / `--skip-git-hook` / `--force-git-hook` | `-SkipShellGuard` / `-SkipGitHook` / `-ForceGitHook` | — | 跳过 Shell 守卫或全局 Gitleaks 钩子，或备份并替换已有自定义 Git 钩子 |
| `--detail` / `--no-prompt` | `-Detail` / `-NoPrompt` | `AGENT_TRUNK_HOME` | 打印逐条链接/复制路径；非交互运行；覆写 `~/.agent-trunk` 路径 |

---

## 仓库目录结构与贡献者验证命令

```text
agent-trunk/
├── AGENTS.md / AUDIT.md              # 项目地图（40 行以内）与密封独立审计提示词（英文 SSOT）
├── install.sh / install.ps1          # Step 1 统一全局安装器（Bash & PowerShell 7）
├── setup.sh / setup.ps1              # Step 2a 仓库级模板落盘脚本（AGENTS.md & AUDIT.md）
├── .agents/                          # installer-invariants.md + 多云沙盒自动引导（.agents/install.sh）
├── docs/
│   ├── assets/
│   │   ├── hero.png                  # 顶部横幅插图：手铲、农园主干与魔法神灯、重型挖掘机
│   │   ├── architecture.drawio.png     # 可在 Draw.io 二次编辑的 2x 图解：架构与两步式接入
│   │   ├── harness-flow.drawio.png     # 可在 Draw.io 二次编辑的 2x 图解：lamp 与 Landscaper 执行流
│   │   ├── routing-matrix.drawio.png   # 可在 Draw.io 二次编辑的 2x 图解：规模 × 预算档位 × 风险分级条件路由矩阵
│   │   └── landscaper-swarm.drawio.png # 可在 Draw.io 二次编辑的 2x 图解：Landscaper（Swarm）角色、拓扑与状态机
│   ├── benchmarks/                   # Track A 4-PR 与 Sequence v2 3 模型 N=3 实测基准报告
│   └── host-interop.md               # 10 款宿主能力矩阵与云端沙盒入口参考
├── scripts/
│   ├── check-drift.sh                # 零 Token PR 漂移与不变量传感器
│   ├── lib/                          # Bash/PS7 共享核心（common.{sh,ps1}）与 SHA-256 锁定 *-release.json
│   └── targets/                      # 声明式 targets.tsv 目录 + antigravity/cursor/claude 薄后置钩子
├── templates/
│   ├── generic/                      # 共享英文 SSOT：AGENTS.md、AUDIT.md、presets/catalog.tsv、rules/、skills/、hooks/
│   └── {cursor,claude}/hooks/        # 仅含厂商协议薄适配层（零重复规则或技能）
└── tests/                            # 隔离运行的 BATS（run_bash.sh）与 Pester v5（run_pwsh.ps1）测试套件
```

修改脚本、规则、技能或文档时，请按 [`AGENTS.md`](./AGENTS.md) 执行一次验证命令：

```bash
actionlint
gitleaks git --redact --no-banner . && gitleaks dir --redact --no-banner .
bash scripts/check-drift.sh
bash tests/run_bash.sh
pwsh -NoProfile -ExecutionPolicy Bypass -File ./tests/run_pwsh.ps1
```

---

## 许可证

本项目基于 [MIT License](./LICENSE) 开源。
