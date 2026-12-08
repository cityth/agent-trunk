# agent-trunk

[English](./README.md) | [日本語](./README.ja.md) | 简体中文 | [繁體中文](./README.zh-TW.md)

`agent-trunk` 是一套**低 Token、模型无关**的农园式 AI 编程工作流框架，用一条「**主干（Trunk）**」把各自为政的 **AI 编程 IDE / ADE / CLI**（`antigravity`、`cursor`、`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）统一管理起来。

**「种一棵番茄苗，用不着开挖掘机。」** 像打理一座越养越省心的**农园**一样管理代码库：日常开发用手铲（低 Token 单代理 + 魔法神灯 `/lamp`），遇到大型高风险工程才出动 **`Landscaper (Swarm)`** 多代理工程队，平时踩过的坑则沉淀为不消耗 Token 的自动化硬性防线（即「根系」）。个人专属配置可通过 `--extra-dir` 直接叠加，无需 Fork 本仓库。

![agent-trunk — 统一各款 AI 编程 IDE / ADE / CLI 的农园主干](./docs/assets/hero.png)

![agent-trunk Architecture and Two-Step Onboarding](./docs/assets/architecture.drawio.png)

---

## 为什么做 `agent-trunk`？（定位与设计理念）

1. **一条主干统一多款 AI 编程工具 + 无需 Fork 的个人配置叠加**
   不同编程工具的规则、技能与钩子目录各不相同（`~/.gemini/config/`、`~/.cursor/`、`~/.claude/CLAUDE.md`、`~/.codex/AGENTS.md` 等）。`agent-trunk` 通过 [`scripts/targets/targets.tsv`](./scripts/targets/targets.tsv) 统一分发通用配置（`templates/generic/`），个人偏好与私密规则通过 `--extra-dir` 直接叠加覆盖，无需维护 Fork 分支。
2. **魔法神灯 `/lamp` —— 中途无需人工守候，端到端自动交付**
   不必死记繁琐的操作流程。输入 `/lamp <需求>`，它会自动梳理出一页清晰的执行方案（**Execution Brief**），与宿主工具的原生命令（`/plan`、`/grill-me`、Plan Mode 等）及第三方 `SKILL.md` 双向协作，执行过程中持续回报 `[Progress k/N]` 进度，一路自动跑完验证、审计并输出终审报告（**Judge Report**）。
3. **越用越省心的「复利式农园管理」与严格的 Token 成本控制**
   借鉴 [Cloudflare *Code Mode*](https://blog.cloudflare.com/code-mode-mcp/) 与 [OpenAI *Harness engineering*](https://openai.com/index/harness-engineering/) 的工程实践，按**开发前、开发中、开发后**三个阶段切换最合适的工具：首次接入用 **`till-repo`** 完成项目初始化（翻土建园）；日常轻量级已有代码改动走 **`Single` × `economy`**，新增功能/新增实现代码默认走无 2–4 倍并行开销的 **`Swarm` `1-lane` 串行（按 Wave 拆分）**（仅在大型或高风险工程中调动多路并行的 **`Landscaper (Swarm)`** 多代理工程队）；开发完成后通过 **`grow-roots` / `evolve-trunk`**，将踩过的坑和个人工程准则（`roots.md`）持续沉淀为不消耗 Token 的自动化检查与硬性护栏。
4. **模型无关的主干 + 杜绝迎合偏差的「密封独立审计」**
   常驻规则不硬编码任何具体厂商的模型名称，日常以 `host-default` 和抽象强度档位（`light` / `medium` / `heavy`）运行；仅在需要时从 [`catalog.tsv`](./templates/generic/presets/catalog.tsv) 按需生成具体模型分配表至 `~/.agent-trunk/model-map.md`。同时参考 [`pstack`](https://github.com/backnotprop/pstack) 与 [Cloudflare 风险分级审查](https://blog.cloudflare.com/ai-code-review/) 的思路，用严格隔离上下文的 **密封独立审计（[`AUDIT.md`](./AUDIT.md)）**（[arXiv:2605.00914](https://arxiv.org/abs/2605.00914)）取代容易互相迎合的多角色辩论（[arXiv:2509.23055](https://arxiv.org/abs/2509.23055), [arXiv:2604.02668](https://arxiv.org/abs/2604.02668)）。

---

## `agent-trunk` 如何把 Token 消耗压到最低

| 常见 Agent 配置中的 Token 浪费 | `agent-trunk` 的压缩手段 |
| --- | --- |
| **每轮都重复计费的臃肿常驻规则（`always_on`）** | 常驻规则通过 CI 严格限制行数与字符上限（`principles.md` 65 行以内、`model-routing.md` 65 行以内、`roots.md` 80 行以内、项目 `AGENTS.md` 40 行以内）。详细的 Swarm 路由规则（[`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md)）、交互规范（[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)）、`model-map.md` 与全部 9 个技能均采用按需加载，**调用前 0 Token**。 |
| **日常小改动也拉起多代理协作**（`2–4` 倍 Token 开销） | 默认的 `economy` 档位对轻量级已有代码修改（`1–16` 个文件的修 Bug、文档/配置、小重构）采用 `investigator = 0` 的 **`Single`** 单代理模式；凡是新增功能/新增实现代码、大文件编辑或 `17–30` 个文件任务，默认走无并行开销的 **`Swarm` `1-lane` 串行**（`isolationMode: single`，按 Wave 拆分并每 Wave 启用全新 `implementer`），仅在显式启用或大型高风险任务时才启动多路并行的 **`Landscaper`（`Swarm`）**。 |
| **每次都全量重扫上下文的过度审计循环** | 通过基础自动化检查（`0 failures`）的纯文档/微小修改以及声明在 `Audit-Exempt Paths` 中的变更，归入 `Tier 0` 直接放行（**0 子代理**）；`AGENTS.md` 的 Fast Path 还会在纯文档改动时跳过耗时测试套件。`economy` 下的 Tier 1/2 省去冗余的内部全量审计，**直接执行一次合并的密封独立审计**；局部修复后的第 2 轮及以后复核（R2+）也只做轻量的 **Delta Re-check**（旧缺陷 + 修复 diff + 执行日志），不再全量重审。 |
| **用大模型做安全检查，或被冗长测试日志撑爆上下文** | 危险 Shell 命令拦截（`guard-shell`）、暂存区密钥扫描（`gitleaks`）与待办积压统计（`stop-backlog`）全部交由 **0 Token 原生脚本**完成；同时配合 [`rtk`](https://github.com/rtk-ai/rtk)（`rtk --tee`）压缩冗长的测试输出，并保留原始日志作为审计证据。 |

### 本仓库实测数据：每轮固定上下文占用

| 分层 | 包含文件数 | 总行数 | 估算 Token（`chars / 4`） | 是否每轮计费 |
| --- | :---: | :---: | :---: | :---: |
| **常驻主干 + 项目地图**（`AGENTS.md`、`principles.md`、`model-routing.md`、`roots.md`） | 4 | 170 | **约 5,280** | 是 |
| **按需加载层：技能、细则、Schema 与审计**（9 个 `SKILL.md`、4 个技能参考/Schema、`AUDIT.md`、`catalog.tsv`、`.agents/rules/installer-invariants.md`） | 16 | 1,305 | **约 33,070** | **否（调用前 0 Token）** |
| **若全部改为每轮常驻的合计占用** | 20 | 1,475 | 约 38,350 | **每轮减少约 86% 固定上下文开销**（20 轮会话约省 66 万 input tokens） |

> **真实应用基准测试（Track A 连续 4 PR 对比 `heavy` 常驻多代理 + Track C Sequence v2：3 款前沿模型 × `N = 3` = 54 个 PR）**：
> - **对比 `heavy` 常驻多代理**（[`docs/benchmarks/chronological-4pr.md`](./docs/benchmarks/chronological-4pr.md)）：`heavy` 仅 **PR 1 就膨胀到 `+1,656` 行 / 15 个文件且耗时超 21 分钟仍未完成**；而 `agent-trunk` 仅用 **19 分 45 秒、累计 `+855` 行** 跑完全部 4 个 PR，其中 **PR 2 纯文档变更仅耗时 60 秒且 0 子代理**（`Fast Path` + `Tier 0`），并在 **PR 3 中通过 Tier 2 密封审计在提交前实际拦截了明文 Token 泄漏**。
> - **3 款模型跨厂商对比（`N = 3`）：返工率与实际费用基准**（[`docs/benchmarks/sequence-v2-cross-model.md`](./docs/benchmarks/sequence-v2-cross-model.md)）：面对模拟持续 3 个月演进的模糊业务需求，在 **Claude Sonnet 5.5、Claude Opus 5.5、Gemini 4 Neon** 上全部将**返工次数从 `3.0–3.7` 次降至 `0` 次（27/27 PR 一次通过）**，**总写入量（KB）减少 53%–69%**；**即便算上 Tier 2 密封审计的费用，Sonnet 总花费仍降低 11.5%（`$3.15 -> $2.78`，提速 3.0 倍），Opus 降低 9.0%（`$8.48 -> $7.72`）**；而且 **`Sonnet 5.5 + agent-trunk`（`$2.78` / 193 秒）以 1/3 的成本、6.3 倍的速度全面超越原生 `Opus 5.5`（`$8.48` / 1,215 秒）**。

---

## 快速上手：两步式接入指南

`agent-trunk` 将接入分为清晰的 **Step 1（每台机器一次）** 与 **Step 2（每个仓库一次）**：全局通用规则与技能集中维护、避免重复配置，每个项目仓库只需保留一份精简（40 行以内）且经实际运行验证的项目说明地图。

### 前置条件
- **将克隆下来的仓库放在固定路径**（例如 `~/agent-trunk`）：在 macOS / Linux / WSL 下，`install.sh` 会逐项创建指向该目录的符号链接。
- **Windows 环境需要 PowerShell 7（`pwsh`）** 来运行所有 `.ps1` 脚本。
- **可选外部工具**（未安装时会自动跳过且不会报错，绝不擅自自动安装）：
  - [`gitleaks`](https://github.com/gitleaks/gitleaks)（`brew install gitleaks` / `winget install Gitleaks.Gitleaks`）—— 启用全局 `pre-commit` 钩子的密钥泄漏扫描。
  - [`rtk`](https://github.com/rtk-ai/rtk)（`brew install rtk` / `winget install rtk-ai.rtk`）—— 通过 `rtk --tee` 压缩命令输出 Token，同时 `guard-shell` 会自动识别并解析其包装前缀。

---

### Step 1 — 机器级全局安装（每台机器运行一次：`install.sh` / `install.ps1`）

一键部署公共主目录（`~/.agent-trunk/`）、模型无关的常驻规则、9 个共享技能、Shell 硬性守卫、零 Token `Stop` 待办提醒钩子，以及全局 Gitleaks `pre-commit` 钩子。

**macOS / Linux / WSL**
```bash
git clone https://github.com/cityth/agent-trunk.git ~/agent-trunk
cd ~/agent-trunk

# 启动 3 步交互式向导（自动检测本机已安装的 AI 编程工具）
./install.sh

# 或直接指定目标工具 / 全部工具部署
./install.sh --target claude,cursor,codex
./install.sh --target all --extra-dir ~/agent-trunk-private
```

**Windows（PowerShell 7）**
```powershell
git clone https://github.com/cityth/agent-trunk.git "$HOME\agent-trunk"
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1"

# 或指定目标工具并叠加个人配置覆盖层
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1" `
  -Target claude,cursor,codex -ExtraDir "$HOME\agent-trunk-private"
```

在交互式终端中省略 `--target` / `-Target` 运行安装脚本时，会启动 **3 步引导向导**：
1. **选择目标工具**：以双列网格列出全部 10 款支持工具，并标注 `[detected]`（已检测）与 `[synced]`（已同步）状态（支持 `d` 选中已检测项、`a` 全选、`1-3` 范围选择或逗号分隔 ID）。
2. **回复语言** *（仅在选择支持规则托管的工具时出现）*：`auto`（默认，跟随用户或项目语言）、`en` 或 `ja`。
3. **`Landscaper (Heavy Harness)` 模型分配表** *（可选）*：`1) Host default (Recommended)`（默认，不绑定任何具体模型）或 `2) Configure vendor / multi-vendor map`（从 `catalog.tsv` 的 7 套内置预设中选择，附每百万 Token USD 参考价）。

安装完成后，脚本会输出简洁的 **Setup Summary**、**Deployment Changes**（统计 `+新增 / ~更新 / =未变 / -清理`，传入 `--detail` / `-Detail` 可查看每个文件的具体路径）、可选的 **On-Demand Model Map** 以及 **Next Steps**。

---

### Step 2 — 仓库级初始化（每个项目运行一次：`setup` + `till-repo`）

分为两步完成：**先用 `setup` 在启动代理前安全放置模板文件，再通过 `till-repo` 让代理扫描代码库、写入经实际验证通过的命令与项目规则。**

| 子步骤 | 工具 | 作用与行为 |
| --- | --- | --- |
| **2a. 放置模板** | `setup.sh` / `setup.ps1` | 将 [`AGENTS.md`](./templates/generic/AGENTS.md)（40 行以内项目地图模板）与 [`AUDIT.md`](./AUDIT.md)（密封独立审计提示词）安全复制到项目根目录。若内容完全一致则跳过；若与现有文件存在差异，会提示 `[b] 备份后替换 / [o] 覆盖 / [s] 跳过`（非交互模式下自动备份）。 |
| **2b. 自动分析与初始化** | `till-repo` 技能 | 扫描 lockfile、配置文件与目录边界，**实际运行并确认通过** `typecheck` / `lint` / `test` / `build` 命令后再写入 `AGENTS.md`（40 行以内），按需生成按主题划分的 `.agents/rules/*.md` 与基础静态检查；仅在代码无法推断隐性约定时，以每轮 1 问的方式向你确认。 |

**macOS / Linux / WSL**
```bash
~/agent-trunk/setup.sh /path/to/your-project
# 可选：使用 <extra-dir>/templates/ 中的 AGENTS.md / AUDIT.md 覆盖默认模板
~/agent-trunk/setup.sh --extra-dir ~/agent-trunk-private /path/to/your-project
```

**Windows（PowerShell 7）**
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\setup.ps1" C:\path\to\your-project
```

放置完成后，用你惯用的 IDE / CLI 打开项目，对代理说一次即可：
> 运行 `till-repo`，初始化本仓库的 `AGENTS.md` 与验证命令。

---

### Step 3 — 日常开发：只要呼唤魔法神灯 `/lamp`

农园翻土完成后，日常开发只需一个动作——**像摩擦神灯一样输入 `/lamp <你想做的任何事>`**。无论是模糊想法、零散的小修改、Bug 排查还是已定稿的方案，它都会自动梳理并一跑到底：
- **把零散想法梳理成清晰任务方案（Stage 1）**：用 1–3 句话复述真实目标（Goal），只把真正需要你拍板的设计决策通过宿主原生提问 UI（不支持时降级为每轮 1 问）抛给你，同时检查 PR 拆分门槛（超过 `30` 个文件或涉及 `4` 个及以上独立模块），在动工前一次性确认一页 **Execution Brief**。
- **与宿主命令及第三方技能无缝双向协作**：
  - *引导使用宿主规划命令*：遇到需求高度开放的大型架构难题时，`lamp` 会在入口一次性建议先用宿主的深度访谈或规划命令（`/grill-me`、`/plan`、Plan Mode 等）把需求聊透。
  - *直接承接已确认的计划*：已经跑完 `/plan` 或讨论完方案？直接交给 `lamp`——已敲定的决策会直接导入，跳过 Stage 1 重复确认，立刻动工。
  - *按需调用第三方技能（`SKILL.md`）*：执行过程中可按需发现并调用宿主中已安装的第三方技能（例如通过 `npx skills add` 安装的技能）补齐专业能力，同时全程守住 `agent-trunk` 的安全护栏、执行证据（Execution Proof）与密封独立审计底线。
- **中途无需人工值守，自动跑完全程（Stage 2）**：持续汇报 `[Progress k/N]` 进度，遵循 **No Mid-Run Human Bottleneck** 原则，自动完成主验证、**密封独立审计**并交付终审报告（**Judge Report**）。

---

### 部署路径一览（全部 10 款支持工具）

- **公共主目录（`~/.agent-trunk/`，可通过 `AGENT_TRUNK_HOME` 修改）**：
  - `config.json` —— 跨工具统一配置正本（`preset`［默认 `host-default`］、`lang`、`budgetProfile`［`economy` | `full`］、`backlogThreshold`、`backlogAutoTrigger`、`extraDirs`）
  - `model-map.md` —— 供 `Landscaper` 与跨厂商审计按需读取的角色模型分配表（`host-default` 下不生成；升级重跑时自动清理旧版 `model-preset.md`）
  - `generated/rules/response-language.md` —— 仅在显式指定 `--lang en|ja` 时生成（切回 `auto` 时自动删除）
  - `evolution/backlog.md` —— 由 `lamp` Phase 5 记录的跨项目规则与检查项改进清单
  - `state/<project-slug>/tasks.json` —— 存放在 Git 工作区外部的 `Swarm` 状态文件
- **全局 Git 钩子（`~/.git-hooks/pre-commit`）**：通过 `gitleaks` 扫描暂存区密钥泄漏，同时借助转发机制兼容并串联执行仓库自带的 `pre-commit` 以及 `pre-push`、`commit-msg`、Git LFS 等 24 种常见 Git 钩子。

| `--target` / `-Target` | 工具名称 | 全局规则部署路径 | 全局技能部署路径 | 集成钩子与附加能力 |
| --- | --- | --- | --- | --- |
| `antigravity` *（默认）* | Antigravity | `~/.gemini/config/rules/*.md` | `~/.gemini/config/skills/*`（支持 `--also-link-skills`） | `hooks.json`（`guard-shell`：危险命令 `deny`，其余 `ask`） |
| `cursor` | Cursor | 剪贴板 -> `Settings > Rules > User Rules` | `~/.cursor/skills/*` | `hooks.json`（`beforeShellExecution` + `stop-backlog`）+ `globalCursorIgnoreList` |
| `claude` | Claude Code | `~/.claude/CLAUDE.md`（托管区块） | `~/.claude/skills/*` | `settings.json`（`PreToolUse` [`Bash`] + `Stop` [`stop-backlog`]） |
| `codex` | OpenAI Codex CLI | `~/.codex/AGENTS.md`（托管区块） | `~/.codex/skills/*` | 声明式定义（`targets.tsv`） |
| `opencode` | OpenCode | `${XDG_CONFIG_HOME:-~/.config}/opencode/AGENTS.md` | `${XDG_CONFIG_HOME:-~/.config}/opencode/skills/*` | 声明式定义（`targets.tsv`） |
| `copilot` | GitHub Copilot CLI | `~/.copilot/copilot-instructions.md` | `~/.copilot/skills/*` | 声明式定义（`targets.tsv`） |
| `gemini` | Gemini CLI | `~/.gemini/GEMINI.md` | `~/.gemini/skills/*` | 声明式定义（`targets.tsv`） |
| `qwen` | Qwen Code | `~/.qwen/QWEN.md` | `~/.qwen/skills/*` | 声明式定义（`targets.tsv`） |
| `kimi` | Kimi Code CLI | `~/.kimi-code/AGENTS.md` | `~/.kimi-code/skills/*` | 声明式定义（`targets.tsv`） |
| `kiro` | Kiro | `~/.kiro/steering/AGENTS.md` | `~/.kiro/skills/*` | 声明式定义（`targets.tsv`） |

> **各工具互操作与云端环境自动初始化**：DeepSeek 按官方方式通过 `claude`、`codex` 或 `opencode` 目标接入即可直接使用。全部 10 款工具的原生提问能力、UI 命令双向协作（`/plan`、`/grill-me` 等）以及云端沙盒自动初始化（覆盖 Antigravity Cloud、Cursor Cloud、Claude Code on the Web 与 Codex Cloud 的 `bash .agents/install.sh`），请参阅 **[`docs/host-interop.md`](./docs/host-interop.md)**。

### 环境差异与日常升级说明
- **与已有配置及第三方技能安全共存**：每个目标工具仅通过 `.agent-trunk-manifest.json` 追踪自己托管的条目；单文件合并类工具（如 `CLAUDE.md` 等）也只在 `<!-- BEGIN/END agent-trunk managed rules -->` 区块内更新，更新前会自动备份为 `.bak`，若检测到标记损坏则立即中止（fail-closed），绝不误伤你手写的规则或通过 `npx skills add` 安装的第三方技能。
- **`git pull` 后的同步时机**：
  - **Unix（`install.sh`）**：全部 10 款工具的技能目录与 `antigravity` 规则（`rules_mode=dir`）均采用逐项符号链接，修改既有技能文件（及 `antigravity` 规则）后 `git pull` 即刻生效；但 8 款 **`managed-file` 工具**（`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）会将规则正文合并写入托管区块，**`cursor`** 则需要通过剪贴板粘贴——因此只要 `rules/*.md` 或 `catalog.tsv` 有更新，或新增/删除了规则与技能，请重新执行 `install.sh`。
  - **Windows（`install.ps1`）**：由于部分工具在扫描技能时会跳过 NTFS Junction，脚本改用带 SHA-256 校验的真实目录副本进行同步（并自动迁移旧版 Junction），因此每次 `git pull` 后都需要重新执行 `install.ps1`。
  - **重跑时的配置继承与 `--extra-dir` / `--target` 注意事项**：重新运行安装脚本时，会自动沿用 `~/.agent-trunk/config.json` 中已保存的常规配置项（`preset`、`lang`、`budgetProfile`、`backlogThreshold`、`backlogAutoTrigger`），但 `--target` / `-Target` 与 `--extra-dir` / `-ExtraDir` 仅对当次运行生效。如果未设置环境变量 `AGENT_TRUNK_EXTRA_DIR` 且重跑时省略了 `--extra-dir`，脚本会按设计回退为纯公开版本并自动清理之前的个人覆盖条目——建议在 Shell 配置中导出 `AGENT_TRUNK_EXTRA_DIR`，或重跑时传入相同的 `--extra-dir` / `-ExtraDir`。
- **Cursor User Rules**：执行 `install` 时，脚本会自动将去除 YAML 头部元信息（frontmatter）后的 `principles.md` 与 `roots.md` 正文复制到剪贴板；首次安装及上述规则有更新时，粘贴到 **Cursor Settings > Rules > User Rules** 即可。
- **同时使用 Husky / Python `pre-commit` 的用户**：若仓库本地设置了 `core.hooksPath`（例如 Husky），本地配置会覆盖全局 Git 钩子；此外，Python `pre-commit` 框架在检测到全局 `core.hooksPath` 时会拒绝运行 `pre-commit install`。此类机器建议在安装时加上 `--skip-git-hook` / `-SkipGitHook`，并在各仓库的 `.pre-commit-config.yaml` 中单独配置 `gitleaks`。

---

## 9 大核心技能与工作原理

### 覆盖 3 个生命周期阶段的 9 个农园技能

各项详细规则与角色契约分别维护在对应的权威文档（SSOT）中：[`principles.md`](./templates/generic/rules/principles.md)、[`model-routing.md`](./templates/generic/rules/model-routing.md)、[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)、[`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md) 与 [`AUDIT.md`](./AUDIT.md)。

| 农园阶段 | 技能 | 核心职责与协作边界 |
| --- | --- | --- |
| **Before · 翻土建园（`0 -> 1`）** | [`till-repo`](./templates/generic/skills/till-repo/SKILL.md) | 仓库级首次初始化：分析技术栈与目录边界，实际运行并确认验证命令可用后，填充 `AGENTS.md`（40 行以内，含 `Fast Path` 与 `Audit Scope`）及 `.agents/rules/*.md`，搭好最基础的零 Token 静态检查。 |
| **During · 呼唤神灯（`In-PR`）** | [`lamp`](./templates/generic/skills/lamp/SKILL.md) *（魔法神灯统一入口）*<br>+ **Landscaper（`Swarm` 多代理工程队）**：<br>[`commander`](./templates/generic/skills/commander/SKILL.md), [`investigator`](./templates/generic/skills/investigator/SKILL.md), [`implementer`](./templates/generic/skills/implementer/SKILL.md), [`auditor`](./templates/generic/skills/auditor/SKILL.md), [`consistency`](./templates/generic/skills/consistency/SKILL.md) | `lamp` 负责接收任何随口提出的需求或宿主 `/plan` 方案，梳理出带 `Todo (N items)` 的 **Execution Brief**；进入 Stage 2 后持续输出 **Progress Heartbeat**（`[Progress k/N]`），轻量级已有代码改动走省 Token 的 **`Single`**，新增功能/新增实现代码默认走 **`Swarm` `1-lane` 串行**（按 Wave 小步委派），大型或高风险工程召集多路并行的 **`Landscaper (Heavy Harness)`**，在同一个 PR 内补齐防回归测试/检查并完成**密封独立审计**（可跨项目复用的改进建议会写入 `~/.agent-trunk/evolution/backlog.md`）。 |
| **After · 扎根壮干（`1 -> N`）** | [`evolve-trunk`](./templates/generic/skills/evolve-trunk/SKILL.md), [`grow-roots`](./templates/generic/skills/grow-roots/SKILL.md) | 复利式农园养护：`evolve-trunk` 把积累在 `evolution/backlog.md` 中的候选改进与审计教训转化为零 Token 确定性检查，同时精简过时规则；`grow-roots` 从你的真实代码中提炼工程判断准则，持续沉淀更新 `roots.md`。 |

### 核心执行流程：`lamp`、宿主双向协作与 `Landscaper (Swarm)`

![lamp and Landscaper Harness Execution Flow](./docs/assets/harness-flow.drawio.png)

#### 条件路由矩阵：变更规模 × 预算档位（`economy` | `full`）× 风险分级

![Routing and Decision Matrix](./docs/assets/routing-matrix.drawio.png)

- **两个独立维度**：预算档位（默认 `economy` | `full`）独立于执行形态（`Single` / `Swarm`）与模型分配表，切换后会一并调整 5 项策略（`Swarm` 触发门槛、`investigator` 并发数、单轮 vs 两阶段审计、R2+ 增量复核 vs 全量重审、是否在 PR 内自动做变异测试）。
- **可改默认值 + 按任务临时覆写**：可随时通过 `--budget-profile <economy|full>` / `AGENT_TRUNK_BUDGET_PROFILE`（`~/.agent-trunk/config.json`）修改本机默认值；遇到不便拆分的大型高风险任务时，也可以单次用 `/lamp full ...` 临时提高档位。
- **`economy` 下启动 `Swarm` 的条件与动工前确认**：`economy` 仅对轻量级已有代码修改（`1–16` 个文件的修 Bug、文档/配置、小重构）走 `Single`；凡属新增功能/新增实现代码、大文件编辑或 `17–30` 个文件任务，默认启用无并行开销的 **`Swarm` `1-lane` 串行**（`isolationMode: single`，按 Wave 拆分并每 Wave 启用全新 `implementer`）同时保护主代理与子代理（仅 `17–30` 个文件 × `2–3` 个领域时可选 2 路并行，或由你显式开启）。对于尚未规划的需求，Stage 1 会先在 Execution Brief 中明确标注 `Single`/`Swarm` 方案及 PR 拆分建议，**等你入口确认 OK 后**才正式进入 Stage 2（已批准的 `/plan`、明确的单点 Bug 修复或显式声明“直接按原样执行”则直接放行）。
- **动工前确定规模与隔离方式**：在 Stage 1 评估阶段，`economy` 对已知小范围由主代理直接读取（`investigator = 0`，大范围或大文件读取派出 `1` 名仅返回索引地图的只读调查员），轻量程度等同于普通 Plan Mode；只有在 `full` 模式下才会并发派出只读调查员。`Single`/`Swarm`（按 `modified + planned net-new` 总计划文件数 × 独立领域 × 风险判定）以及隔离方式选 `single`（1-lane 串行）、`git worktree`（构建 `<= 30` 秒）还是 `disjoint_scope`（构建耗时 `> 1` 分钟的重型项目或非 Git 仓库），都会在 Brief 阶段提前确定并告知你。

#### `Landscaper`（重型框架 / `Swarm`）：角色分工、调度/评审关系与状态流转

![Landscaper Heavy Harness Roles, Topology and State Machine](./docs/assets/landscaper-swarm.drawio.png)

### 四大核心机制

1. **严格的角色权限与上下文隔离（`LOAD` / `MUST NOT LOAD`）+ 连续两次失败才升配**
   在 `Landscaper`（`Swarm`）模式下，只有 `implementer` 能改写业务代码，只有 `commander` 能更新工作区外的 `tasks.json`，所有验证与审查角色均为 100% 只读。每个角色严格按 `LOAD` / `MUST NOT LOAD` 清单只加载必需上下文，避免干扰；同时不会一开始就滥用高价模型，而是仅当某个角色连续 2 次验证或审计失败时，才将其沿 `model_tier` 或 `reasoning_effort` 从 `0` 升配至 `1`（详见 [`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md)）。
2. **零 Token 硬性护栏与同 PR 自动化闭环**
   - **Shell 硬性守卫（`guard-shell.{sh,ps1}`）**：直接拦截 `git push --force/-f`、`git reset --hard`、直接合并到 `main`/`master`、读取明文 `.env`（放行 `.env.example`）以及仓库外的 `rm -rf` / `Remove-Item -Recurse -Force`；并在校验前自动识别并剥离 `rtk` 包装前缀（`rtk --tee`、`rtk proxy`、`rtk exec --` 等）。
   - **零 Token 待办积压钩子（`stop-backlog.{sh,ps1}`）**：用纯 POSIX `sh`/`awk` 或 PowerShell 7 统计 `evolution/backlog.md` 中 Markdown 代码块之外的 `## [YYYY-MM-DD]` 条目数，零 Token 消耗，达到阈值（默认 `3` 条）才提醒，并内置防死循环保护。
   - **同 PR 防回归原则**：验证或审计中发现的缺陷，必须在同一个 PR 内通过类型约束、回归测试或静态检查彻底封堵，而不是在提示词里越写越长地加“注意事项”。
3. **密封独立审计（`AUDIT.md` —— 上下文隔离 + 信息最小化）**
   - 按 [`model-routing.md`](./templates/generic/rules/model-routing.md) 中的真实风险分级执行：通过自动化验证的纯文档/微小修改走 `Tier 0 — skip` 直接跳过；常规改动走 `Tier 1 — budget audit`；涉及安全/认证/密钥、计费、破坏性操作、钩子/守卫、破坏性接口变更、大规模运行时改动或反复失败的变更，一律进入 `Tier 2 — final gate`。
   - **硬性隔离要求**：审计在全新、非分叉的独立会话中运行，完全隔绝实现过程的对话记录、内部审计结论与 `~/.agent-trunk/state/`，只向其提供 `AUDIT.md`、`git diff HEAD`（先执行 `git add -N .`）以及未经删改的执行证据（Execution Proof）。无缺陷时只输出单行 `LGTM`，有缺陷时只输出 `[path:line] 缺陷与触发场景 | Proof: <1行复现条件>`。
   - **按环境能力自动适配，全程零人工等待**：在原生支持多厂商子代理或 **ACP（Agent Client Protocol）** 的工具上，自动优先采用 **Cross-Vendor Sealed**（在上下文隔离的基础上进一步规避同厂商模型的盲区）；在单厂商或云端环境下则自动走 **Same-Vendor Sealed** 跑完全程，无需依赖脆弱或不合规的 CLI 管道拼接，也无需人工复制粘贴。
4. **只在头尾引入人工决策（`No Mid-Run Human Bottleneck`）**
   人工介入严格限定在**入口**（确认 Stage 1 执行方案与 PR 拆分）和**出口**（审阅 Judge Report 与合并 PR）。当某条任务链反复卡壳（累计尝试 `attempts >= 5`）或触及预算上限（`budgetCap`）时，会将上下文状态异步写入 `STATE.md` 并优雅暂停，绝不阻塞其他无关任务。

---

## 个人配置覆盖层（`--extra-dir` / `-ExtraDir`）：叠加私有规则与技能

让公开的 `agent-trunk` 仓库始终保持干净，同时从独立的私有目录（例如 `agent-trunk-private/`）叠加个人规则、专属 `roots.md`、自定义预设与私有技能。合并遵循**后者优先（last-wins）**原则（`templates/generic/` -> 第 1 个 `--extra-dir` -> 第 2 个 `--extra-dir` ...）。

```text
公开主干 (templates/generic/)              个人覆盖层 (--extra-dir, 后者优先)          部署到目标工具 (~/.<host>/)
├── rules/principles.md        ─────────►  (原样继承)                          ─────►  rules/principles.md           [继承]
├── rules/model-routing.md     ─────────►  (原样继承)                          ─────►  rules/model-routing.md        [继承]
├── rules/roots.md (初始模板)  ────✕────►  rules/roots.md (从你的真实代码提炼)   ─────►  rules/roots.md                [同名覆盖]
│                                          rules/personal-preferences.md       ─────►  rules/personal-preferences.md [新增]
├── skills/ (9 个公开技能)     ─────────►  skills/product-gtm/ (heavy 档位)    ─────►  skills/{9 个公开 + 私有}      [新增]
│                                          skills/youtube-research/ (light)    ─────►  skills/youtube-research/      [新增]
├── presets/catalog.tsv        ─────────►  presets/<name>.md (可选映射覆盖)    ─────►  ~/.agent-trunk/model-map.md   [同名覆盖]
└── AGENTS.md / AUDIT.md       ─────────►  templates/{AGENTS,AUDIT}.md (可选)  ─────►  供 setup --extra-dir 使用     [同名覆盖]
                                           docs/roadmap.md                     ──✕──►  (不同步，保持私密)            [私密隔离]
```

### 常见实战用法
1. **集中统一回复语言（`--lang auto` + 个人规则）**：安装器保持 `--lang auto`（不额外生成 `response-language.md`），只在 `<extra-dir>/rules/personal-preferences.md` 中统一声明一次惯用回复语言。
2. **隔离个人工具链习惯**：将个人开发习惯（如 Python 项目一律通过 `uv run` 执行：`uv run pytest`、`uv run --with <pkg> ...`）留在私有覆盖层，对所有项目生效的同时，也不会强加给公开仓库的其他贡献者。
3. **个人经验自动分流写入**：只要 `~/.agent-trunk/config.json` 中记录了 `extraDirs`，运行 `grow-roots` 或 `evolve-trunk` 时会自动把提炼出的个人准则和私有规则写回 `<extra-dir>/`，不会误提交到公开仓库。
4. **平滑应对模型迭代的私有技能**：在私有技能中也不要写死具体模型名称，而是按 [`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md) 中的抽象强度档位（**Model Strength Bands**，如深度产品/策略评审用 `heavy`，字幕/资料整理用 `light`）来指定，模型换代时无需改写技能。
5. **项目模板安全隔离**：`setup.sh` / `setup.ps1` 只从 `<extra-dir>/templates/{AGENTS.md,AUDIT.md}` 读取覆盖模板，私有仓库根目录自身的 `AGENTS.md` 绝不会被误分发到其他项目中。

---

## 按需模型分配表（`catalog.tsv` —— 7 套内置预设）与 CLI 参数参考

默认情况下，`install.{sh,ps1}` 将 `preset` 设为 `"host-default"`，**不生成**任何具体模型配置文件，日常直接沿用宿主工具当前选择的模型。只有当你传入 `--preset <name>` / `-Preset <name>`（或在安装向导第 3 步选 `2`）时，脚本才会根据 [`templates/generic/presets/catalog.tsv`](./templates/generic/presets/catalog.tsv)（共 12 款模型、**7 套内置预设**：4 套单厂商 + 3 套跨厂商）按确定规则生成 `~/.agent-trunk/model-map.md`（支持用 `<extra-dir>/presets/<name>.md` 后者优先覆盖；如果指定的覆盖文件不存在或残留了旧版预设 ID，会给出警告并安全回退至 `host-default`）。

| 预设（`--preset`） | 分类与主力厂商 | 参考价（USD / 每百万输入 / 输出 Token） | Commander | Investigator | Implementer | Auditor（内部） | Consistency | 跨厂商密封审计（Tier 1 / Tier 2） |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **`host-default`** *（默认）* | 宿主当前模型（零绑定） | 跟随宿主套餐 | 宿主模型（`inherit`） | `flash` / `light` | 宿主模型（`inherit`） | 宿主模型（`inherit`） | 宿主模型（`inherit`） | 宿主支持的其他厂商，或 Same-Vendor Sealed |
| `google` | 单厂商（`Google`） | `$1.5-$4 / $7.5-$20` | Gemini 4 Carbon | Gemini 4 Hydrogen | Gemini 4 Carbon / Gemini 4 Neon | Gemini 4 Neon | Gemini 4 Carbon | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `anthropic` | 单厂商（`Anthropic`） | `$0.1-$4 / $0.5-$20` | Claude Opus 5.5 | Claude Haiku 5.5 | Claude Sonnet 5.5 | Claude Opus 5.5 | Claude Opus 5.5 | Gemini 4 Neon / Gemini 4 Carbon |
| `openai` | 单厂商（`OpenAI`） | `$0.1-$8 / $0.5-$40` | GPT-6.2 Astra | GPT-6 Luna | GPT-6.2 Sol | GPT-6.2 Astra | GPT-6.2 Astra | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `xai` | 单厂商（`xAI`） | `$2 / $6` | Grok 4.7 | Grok 4.7（`low`） | Grok 4.7（`med->high`） | Grok 4.7 | Grok 4.7 | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `strong` | 跨厂商强力档（`Google & Anthropic`） | `$1.5-$4 / $7.5-$20` | Claude Opus 5.5 | Gemini 4 Hydrogen | Gemini 4 Carbon | Claude Opus 5.5 | Gemini 4 Carbon | GPT-6.2 Sol / GPT-6.2 Astra |
| `balanced` | 跨厂商均衡档（`Google & Anthropic`） | `$1.5-$3 / $7.5-$15` | Gemini 4 Neon | Gemini 4 Hydrogen | Claude Sonnet 5.5 | Gemini 4 Neon | Claude Sonnet 5.5 | GPT-6.2 Sol / GPT-6.2 Astra |
| `light` | 跨厂商轻量档（`Google & Anthropic`） | `$0.1-$2 / $0.5-$10` | Claude Sonnet 5.5 | Gemini 4 Hydrogen | Gemini 4 Hydrogen | Claude Haiku 5.5 | Claude Sonnet 5.5 | GPT-6.1 Terra / GPT-6.2 Sol |

### 常用安装参数与环境变量（`install.sh` / `install.ps1`）

会持久化保存的常规配置项（`preset`、`lang`、`budgetProfile`、`backlogThreshold`、`backlogAutoTrigger`）按以下优先级生效：**CLI 参数 -> `AGENT_TRUNK_*` 环境变量 -> `~/.agent-trunk/config.json` 已保存的值 -> 默认值**。而目标工具（`--target`）与个人覆盖层（`--extra-dir` -> `AGENT_TRUNK_EXTRA_DIR` -> 无）每次运行时单独解析，不会持久化。

| Bash 参数 | PowerShell 7 参数 | 对应环境变量 | 默认值与用途 |
| --- | --- | --- | --- |
| `--target <id[,id]\|all>` | `-Target <id[,id]\|all>` | — | 每次运行单独指定：交互式终端中省略会启动 3 步向导；非交互 / `--no-prompt` 默认 `antigravity` |
| `--preset <name>` | `-Preset <name>` | `AGENT_TRUNK_PRESET` | `host-default`（可选 `google`、`anthropic`、`openai`、`xai`、`strong`、`balanced`、`light` 或 `<extra>/presets/<name>.md`） |
| `--lang <auto\|en\|ja>` | `-Lang <auto\|en\|ja>` | — | `auto`（指定 `en`/`ja` 时生成 `response-language.md`；切回 `auto` 自动删除） |
| `--budget-profile <economy\|full>` | `-BudgetProfile <economy\|full>` | `AGENT_TRUNK_BUDGET_PROFILE` | `economy`（合并单轮外部密封审计与 R2+ Delta Re-check；`full` 默认启用多路并行与内部+外部两阶段审计） |
| `--extra-dir <dir>` | `-ExtraDir "<d1>;<d2>"` | `AGENT_TRUNK_EXTRA_DIR` | 每次运行单独指定（POSIX 用 `:` 分隔，Windows 用 `;` 分隔）；后者优先覆盖（两者均省略时回退纯公开基线并清理覆盖层条目） |
| `--backlog-threshold <N>` | `-BacklogThreshold <N>` | `AGENT_TRUNK_BACKLOG_THRESHOLD` | `3`（`evolution/backlog.md` 中未处理条目数达到 `N` 时触发 `Stop` 钩子提醒，`>= 1`） |
| `--backlog-auto-trigger <notify\|evolve>` | `-BacklogAutoTrigger <notify\|evolve>` | `AGENT_TRUNK_BACKLOG_AUTO_TRIGGER` | `notify`（零 Token 提醒；设为 `evolve` 可手动开启后续演进流程自动触发） |
| `--also-link-skills <dir>` | `-AlsoLinkSkills <dir>` | — | 将技能额外同步软链接到指定目录（如 `~/.agents/skills`） |
| `--skip-shell-guard` / `--skip-git-hook` / `--force-git-hook` | `-SkipShellGuard` / `-SkipGitHook` / `-ForceGitHook` | — | 跳过 Shell 守卫或全局 Gitleaks 钩子，或备份并替换已有自定义 Git 钩子 |
| `--detail` / `--no-prompt` | `-Detail` / `-NoPrompt` | `AGENT_TRUNK_HOME` | 分别用于：打印每个文件的部署路径；跳过交互提示；自定义 `~/.agent-trunk` 目录路径 |

---

## 仓库目录结构与贡献者验证命令

```text
agent-trunk/
├── AGENTS.md / AUDIT.md              # 项目地图（40 行以内）与密封独立审计提示词（英文 SSOT）
├── install.sh / install.ps1          # Step 1 统一全局安装器（Bash & PowerShell 7）
├── setup.sh / setup.ps1              # Step 2a 仓库级模板初始化脚本（AGENTS.md & AUDIT.md）
├── .agents/                          # installer-invariants.md + 云端环境自动初始化（.agents/install.sh）
├── docs/
│   ├── assets/
│   │   ├── hero.png                  # 顶部横幅插图：手铲、农园主干与魔法神灯、重型挖掘机
│   │   ├── architecture.drawio.png     # 支持 Draw.io 编辑的高清（2x）图解：整体架构与两步式接入
│   │   ├── harness-flow.drawio.png     # 支持 Draw.io 编辑的高清（2x）图解：lamp 与 Landscaper 执行流程
│   │   ├── routing-matrix.drawio.png   # 支持 Draw.io 编辑的高清（2x）图解：规模 × 预算档位 × 风险分级路由矩阵
│   │   └── landscaper-swarm.drawio.png # 支持 Draw.io 编辑的高清（2x）图解：Landscaper（Swarm）角色、拓扑与状态机
│   ├── benchmarks/                   # Track A 4-PR 与 Sequence v2 3 模型 N=3 实测基准报告
│   └── host-interop.md               # 10 款工具能力对照表与云端环境初始化参考
├── scripts/
│   ├── check-drift.sh                # 零 Token PR 漂移与一致性检查脚本
│   ├── lib/                          # Bash/PS7 共享核心（common.{sh,ps1}）与 SHA-256 校验清单 *-release.json
│   └── targets/                      # 声明式 targets.tsv 目录 + antigravity/cursor/claude 轻量化后置钩子
├── templates/
│   ├── generic/                      # 共享英文 SSOT：AGENTS.md、AUDIT.md、presets/catalog.tsv、rules/、skills/、hooks/
│   └── {cursor,claude}/hooks/        # 仅含各工具专属的轻量化钩子适配层（零重复规则或技能）
└── tests/                            # 隔离运行的 BATS（run_bash.sh）与 Pester v5（run_pwsh.ps1）自动测试套件
```

修改脚本、规则、技能或文档时，请按 [`AGENTS.md`](./AGENTS.md) 执行主验证流程：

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
