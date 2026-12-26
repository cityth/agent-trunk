# agent-trunk

[English](./README.md) | [日本語](./README.ja.md) | 简体中文 | [繁體中文](./README.zh-TW.md)

`agent-trunk` 是一套**低 Token、模型无关**的农园式 AI 编程工作流框架，用一条「**主干（Trunk）**」把各自为政的 **AI 编程 IDE / ADE / CLI**（`antigravity`、`cursor`、`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）统一管理起来。

**「种一棵番茄苗，用不着开挖掘机。」** 像打理一座越养越省心的**农园**一样管理代码库：只卡紧**入口（`/lamp` 需求对齐与 PR 拆分）**和**出口（确定性验证 + 共享板外的密封独立审计）**，把实现阶段的模型调度交给宿主自带的 Orchestrator，平时踩过的坑则沉淀为不消耗 Token 的自动化硬性防线（即「根系」）。个人专属配置可通过 `--extra-dir` 直接叠加，无需 Fork 本仓库。

![agent-trunk — 统一各款 AI 编程 IDE / ADE / CLI 的农园主干](./docs/assets/hero.png)

---

## 为什么做 `agent-trunk`？（定位与设计理念）

1. **一条主干统一多款 AI 编程工具 + 无需 Fork 的个人配置叠加**
   不同编程工具的规则、技能与钩子目录各不相同（`~/.gemini/config/`、`~/.cursor/`、`~/.claude/CLAUDE.md`、`~/.codex/AGENTS.md` 等）。`agent-trunk` 通过 [`scripts/targets/targets.tsv`](./scripts/targets/targets.tsv) 统一分发通用配置（`templates/generic/`），个人偏好与私密规则通过 `--extra-dir` 直接叠加覆盖，无需维护 Fork 分支。
2. **魔法神灯 `/lamp` —— 入口深度对齐，中途零人工守候，端到端自动交付**
   不必死记繁琐的操作流程。输入 `/lamp <需求>`，遇到复杂设计时自动触发不绑定厂商的 **Auto Deep Interview** 持续追问直至分支收敛，梳理出包含 **Execution Topology**（单会话 vs 宿主并行）与可选 **Polar Star** 校验的一页 **Execution Brief**，与宿主原生命令（`/plan`、`/grill-me`、Plan Mode 等）及交互式第三方 `SKILL.md` 双向协作，持续回报 `[Progress k/N]` 进度，自动完成验证、审计与终审报告（**Judge Report**）。
3. **越用越省心的「复利式农园管理」与严格的 Token 成本控制**
   借鉴 [Cloudflare *Code Mode*](https://blog.cloudflare.com/code-mode-mcp/) 与 [OpenAI *Harness engineering*](https://openai.com/index/harness-engineering/) 的工程实践，将**开发前、开发中、开发后**三个阶段浓缩为 **4 个核心技能**：首次接入用 **`till-repo`** 完成项目初始化（可按需配置 `.agents/rules/polar-star.md`）；日常由 **`lamp`** 把控「入口 Execution Brief（含 **Execution Topology**）+ 出口密封独立审计」，将实现阶段模型调度与按需并行执行统一委派给宿主原生能力（告别 v0.2 臃肿的自建 Swarm 状态机）；开发完成后通过 **`grow-roots` / `evolve-trunk`** 将踩坑教训、Polar Star 架构漂移检查与个人工程准则（`roots.md`）沉淀为不消耗 Token 的硬性护栏。
4. **模型无关的主干 + 杜绝迎合偏差的「密封独立审计」**
   常驻规则与仓库模板中完全不写死任何具体厂商的模型名称，日常以 `host-default` 和抽象强度档位（`light` / `medium` / `heavy`）运行；仅在需要固定跨厂商审计模型时，通过 `~/.agent-trunk/config.json` 的单一可选项 `auditModel` 指定。同时参考 [`pstack`](https://github.com/backnotprop/pstack) 与 [Cloudflare 风险分级审查](https://blog.cloudflare.com/ai-code-review/) 的思路，用严格隔离上下文的 **密封独立审计（[`AUDIT.md`](./AUDIT.md)）**（[arXiv:2605.00914](https://arxiv.org/abs/2605.00914)）取代容易互相迎合的多角色辩论（[arXiv:2509.23055](https://arxiv.org/abs/2509.23055), [arXiv:2604.02668](https://arxiv.org/abs/2604.02668)）。

---

## `agent-trunk` 如何把 Token 消耗压到最低

| 常见 Agent 配置中的 Token 浪费 | `agent-trunk` 的压缩手段 |
| --- | --- |
| **每轮都重复计费的臃肿常驻规则（`always_on`）** | 常驻规则通过 CI 严格限制行数与字符上限（`principles.md` 55 行以内、`model-routing.md` 55 行以内、`roots.md` 80 行以内、项目 `AGENTS.md` 40 行以内）。交互规范（[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)）、一致性前置闸门（[`consistency-audit.md`](./templates/generic/skills/lamp/references/consistency-audit.md)）、可选 `.agents/rules/polar-star.md` 与全部 4 个技能均采用按需加载，**调用前 0 Token**。 |
| **日常小改动也拉起多代理协作**（`2–4` 倍 Token 开销） | `lamp` 默认在主会话交由宿主原生 Orchestrator（`host-default`）完成实现（仅大范围读取时按需派出 `0–1` 个轻量 `light`/`flash` 只读探索子代理），仅当 Stage 1 的 Auto Deep Interview 在 **Execution Topology** 中确认存在真正独立的工作流时才放行**宿主原生并行执行**（如宿主 `/swarm` 等），超大变更则通过 **PR Split Gate** 选择拆分或单 PR＋宿主并行。 |
| **每次都全量重扫上下文的过度审计循环** | 通过基础自动化检查（`0 failures`）的纯文档/微小修改以及声明在 `Audit-Exempt Paths` 中的变更，归入 `Tier 0` 直接放行（**0 子代理**）；`AGENTS.md` 的 Fast Path 还会在纯文档改动时跳过耗时测试套件。遇到 Tier 2、Auto Deep Interview 或契约/文档改动时，先由条件触发的 **Gate 2a（`consistency-audit.md`）** 校验目标达成与范围外一致性，再执行 Gate 2b 的**共享板外单轮密封独立审计**（`AUDIT.md`：优先跨厂商；同厂商回退时 Tier 1 用 `light`/`flash`、Tier 2 用 `heavy`（显式固定顶级模型））；局部修复后的 R2+ 若前轮已 `CONSISTENT` 且未触及 Goal/契约/文档则跳过 Gate 2a 并只做轻量 **Delta Re-check**。 |
| **用大模型做安全检查，或被冗长测试日志撑爆上下文** | 危险 Shell 命令拦截（`guard-shell`）、暂存区密钥扫描（`gitleaks`）与待办积压 + 云端适配的 Git first-parent 回顾周期统计（`stop-backlog`）全部交由 **0 Token 原生脚本**完成；同时配合 [`rtk`](https://github.com/rtk-ai/rtk)（`rtk --tee`）压缩冗长的测试输出，并保留原始日志作为审计证据。 |

### 本仓库实测数据：每轮固定上下文占用

| 分层 | 包含文件数 | 总行数 | 估算 Token（`chars / 4`） | 是否每轮计费 |
| --- | :---: | :---: | :---: | :---: |
| **常驻主干 + 项目地图**（`AGENTS.md`、`principles.md`、`model-routing.md`、`roots.md`） | 4 | 161 | **约 4,609** | 是 |
| **按需加载层：技能、规范与审计**（4 个 `SKILL.md`、`stage1-interop.md`、`consistency-audit.md`、`AUDIT.md`、`.agents/rules/installer-invariants.md`） | 8 | 585 | **约 19,818** | **否（调用前 0 Token）** |
| **若全部改为每轮常驻的合计占用** | 12 | 746 | 约 24,427 | **每轮减少约 81% 固定上下文开销**（20 轮会话约省 39.6 万 input tokens） |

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

一键部署公共主目录（`~/.agent-trunk/`）、模型无关的常驻规则、4 个共享技能、Shell 硬性守卫、零 Token `Stop` 待办提醒钩子，以及全局 Gitleaks `pre-commit` 钩子。

**macOS / Linux / WSL**
```bash
git clone https://github.com/cityth/agent-trunk.git ~/agent-trunk
cd ~/agent-trunk

# 启动 2 步交互式向导（自动检测本机已安装的 AI 编程工具）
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

在交互式终端中省略 `--target` / `-Target` 运行安装脚本时，会启动 **2 步引导向导**：
1. **选择目标工具**：以双列网格列出全部 10 款支持工具，并标注 `[detected]`（已检测）与 `[synced]`（已同步）状态（支持 `d` 选中已检测项、`a` 全选、`1-3` 范围选择或逗号分隔 ID）。
2. **回复语言** *（仅在选择支持规则托管的工具时出现）*：`auto`（默认，跟随用户或项目语言）、`en` 或 `ja`。

安装完成后，脚本会输出简洁的 **Setup Summary**（含 `Audit Model`）、**Deployment Changes**（统计 `+新增 / ~更新 / =未变 / -清理`，传入 `--detail` / `-Detail` 可查看每个文件的具体路径）以及 **Next Steps**。

---

### Step 2 — 仓库级初始化（每个项目运行一次：`setup` + `till-repo`）

分为两步完成：**先用 `setup` 在启动代理前安全放置模板文件，再通过 `till-repo` 让代理扫描代码库、写入经实际验证通过的命令与项目规则。**

| 子步骤 | 工具 | 作用与行为 |
| --- | --- | --- |
| **2a. 放置模板** | `setup.sh` / `setup.ps1` | 将 [`AGENTS.md`](./templates/generic/AGENTS.md)（40 行以内项目地图模板）与 [`AUDIT.md`](./AUDIT.md)（密封独立审计提示词）安全复制到项目根目录。若内容完全一致则跳过；若与现有文件存在差异，会提示 `[b] 备份后替换 / [o] 覆盖 / [s] 跳过`（非交互模式下自动备份）。 |
| **2b. 自动分析与初始化** | `till-repo` 技能 | 扫描 lockfile、配置文件与目录边界，**实际运行并确认通过** `typecheck` / `lint` / `test` / `build` 命令后再写入 `AGENTS.md`（40 行以内），按需生成按主题划分的 `.agents/rules/*.md`（可选 1 页 `.agents/rules/polar-star.md` 架构锚点及云端仓库可选启用的 `.agents/evolution/backlog.md` 建议）与基础静态检查；仅在代码无法推断隐性约定时，以每轮 1 问的方式向你确认。 |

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
- **把零散想法梳理成清晰任务方案（Stage 1）**：用 1–3 句话复述真实目标（Goal），轻微歧义 1 轮确认，复杂设计或新增运行时/子系统时自动启动不绑定厂商的多轮 **Auto Deep Interview** 直至分支收敛（同步校验可选 `.agents/rules/polar-star.md` 并规划同 PR 地图与验证命令更新），评估 **Execution Topology**（单会话 vs 宿主并行）与 **PR Split Gate**（主题混杂始终拆分；超过 `30` 个语义文件或涉及 `4` 个及以上独立模块时，在「拆分 / 单 PR＋宿主并行 / 单 PR」中选择），在动工前一次性确认一页 **Execution Brief**。
- **与宿主命令及第三方技能无缝双向协作**：
  - *引导使用宿主规划命令*：遇到需求高度开放的大型架构难题时，`lamp` 会在入口一次性建议可选的宿主深度访谈或规划命令（`/grill-me`、`/plan`、Plan Mode 等）；即使不用，也能直接以 Stage 1 内置的 **Auto Deep Interview** 跨宿主深度访谈。
  - *直接承接已确认的计划*：已经跑完 `/plan` 或讨论完方案？直接交给 `lamp`——已敲定的决策会直接导入，跳过 Stage 1 重复确认，立刻动工。
  - *按需调用第三方技能（`SKILL.md`）*：执行过程中可按需发现并调用宿主中已安装的第三方技能（例如通过 `npx skills add` 安装的技能；多轮访谈类技能会完整跑完收敛循环不中途截断），同时全程守住 `agent-trunk` 的安全护栏、执行证据（Execution Proof）与密封独立审计底线。
- **中途无需人工值守，自动跑完全程（Stage 2）**：按已确认的 **Execution Topology** 执行（主会话或宿主原生并行工作流），持续汇报 `[Progress k/N]` 进度，遵循 **No Mid-Run Human Bottleneck** 原则，自动完成主验证、**共享板外密封独立审计**并交付终审报告（**Judge Report**，在无 `Stop` 钩子或云端环境下同步检查回顾周期）。

---

### 部署路径一览（全部 10 款支持工具）

- **公共主目录（`~/.agent-trunk/`，可通过 `AGENT_TRUNK_HOME` 修改）**：
  - `config.json` —— 跨工具统一配置正本（`lang`、`auditModel`［默认 `""` = 宿主自动选择，优先跨厂商］、`backlogThreshold`、`backlogAutoTrigger`、可选 `reviewCadence`［默认 `8`，`0` 关闭］、`extraDirs`）
  - `generated/rules/response-language.md` —— 仅在显式指定 `--lang en|ja` 时生成（切回 `auto` 时自动删除；升级重跑时也会自动清理 v0.2 旧版模型文件）
  - `evolution/backlog.md` —— 未启用仓库内 `<repo>/.agents/evolution/backlog.md` 时，`lamp` Judge Report 记录改进候选的默认队列（若仓库已启用 `.agents/evolution/backlog.md`，则所有候选统一写入仓库内单一目标，既防云端 VM 销毁丢失又避免重复计数）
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
  - **Unix（`install.sh`）**：全部 10 款工具的技能目录与 `antigravity` 规则（`rules_mode=dir`）均采用逐项符号链接，修改既有技能文件（及 `antigravity` 规则）后 `git pull` 即刻生效；但 8 款 **`managed-file` 工具**（`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）会将规则正文合并写入托管区块，**`cursor`** 则需要通过剪贴板粘贴——因此只要 `rules/*.md` 有更新，或新增/删除了规则与技能，请重新执行 `install.sh`。
  - **Windows（`install.ps1`）**：由于部分工具在扫描技能时会跳过 NTFS Junction，脚本改用带 SHA-256 校验的真实目录副本进行同步（并自动迁移旧版 Junction），因此每次 `git pull` 后都需要重新执行 `install.ps1`。
  - **重跑时的配置继承与 `--extra-dir` / `--target` 注意事项**：重新运行安装脚本时，会自动沿用 `~/.agent-trunk/config.json` 中已保存的常规配置项（`lang`、`auditModel`、`backlogThreshold`、`backlogAutoTrigger`、`reviewCadence`），但 `--target` / `-Target` 与 `--extra-dir` / `-ExtraDir` 仅对当次运行生效。如果未设置环境变量 `AGENT_TRUNK_EXTRA_DIR` 且重跑时省略了 `--extra-dir`，脚本会按设计回退为纯公开版本并自动清理之前的个人覆盖条目——建议在 Shell 配置中导出 `AGENT_TRUNK_EXTRA_DIR`，或重跑时传入相同的 `--extra-dir` / `-ExtraDir`。
- **Cursor User Rules**：执行 `install` 时，脚本会自动将去除 YAML 头部元信息（frontmatter）后的 `principles.md` 与 `roots.md` 正文复制到剪贴板；首次安装及上述规则有更新时，粘贴到 **Cursor Settings > Rules > User Rules** 即可。
- **同时使用 Husky / Python `pre-commit` 的用户**：若仓库本地设置了 `core.hooksPath`（例如 Husky），本地配置会覆盖全局 Git 钩子；此外，Python `pre-commit` 框架在检测到全局 `core.hooksPath` 时会拒绝运行 `pre-commit install`。此类机器建议在安装时加上 `--skip-git-hook` / `-SkipGitHook`，并在各仓库的 `.pre-commit-config.yaml` 中单独配置 `gitleaks`。

---

## 4 大核心技能与工作原理

### 覆盖 3 个生命周期阶段的 4 个农园技能

各项详细规则与契约分别维护在对应的权威文档（SSOT）中：[`principles.md`](./templates/generic/rules/principles.md)、[`model-routing.md`](./templates/generic/rules/model-routing.md)、[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)、[`consistency-audit.md`](./templates/generic/skills/lamp/references/consistency-audit.md) 与 [`AUDIT.md`](./AUDIT.md)。

| 农园阶段 | 技能 | 核心职责与协作边界 |
| --- | --- | --- |
| **Before · 翻土建园（`0 -> 1`）** | [`till-repo`](./templates/generic/skills/till-repo/SKILL.md) | 仓库级首次初始化：分析技术栈与目录边界，实际运行并确认验证命令可用后，填充 `AGENTS.md`（40 行以内，含 `Fast Path` 与 `Audit Scope`）及 `.agents/rules/*.md`（可选 `.agents/rules/polar-star.md` 锚点），搭好最基础的零 Token 静态检查。 |
| **During · 呼唤神灯（`In-PR`）** | [`lamp`](./templates/generic/skills/lamp/SKILL.md) *（三明治交付入口）* | 接收随口提出的需求或宿主 `/plan` 方案，复杂设计自动运行不绑定厂商的 **Auto Deep Interview**，在入口确认带 `Todo (N items)`、**Execution Topology**、可选 Polar Star 同步与 PR 拆分门槛的 **Execution Brief**；进入 Stage 2 后持续输出 **Progress Heartbeat**（`[Progress k/N]`），将实现、模型路由与按需并行交给宿主原生能力，守住 `roots.md` 与原始执行证据（Execution Proof），并在同 PR 补齐防回归测试/检查、执行条件触发的 **Gate 2a（`consistency-audit.md`）** -> **Gate 2b 共享板外密封独立审计**，将可复用改进记录至已启用的仓库内 `.agents/evolution/backlog.md`（否则写入 `~/.agent-trunk/evolution/backlog.md`）并执行云端回顾周期提醒。 |
| **After · 扎根壮干（`1 -> N`）** | [`evolve-trunk`](./templates/generic/skills/evolve-trunk/SKILL.md), [`grow-roots`](./templates/generic/skills/grow-roots/SKILL.md) | 复利式农园养护：`evolve-trunk` 消化全局与仓库内 `evolution/backlog.md`，对照可选 Polar Star 诊断整仓架构漂移（热点文件、SSOT 分裂、可删减旧路径，对缺失的 `polar-star.md` / `.agents/evolution/backlog.md` 提供需审批的接入提案，必要时可做 1 轮只读密封审计）并将教训转化为零 Token 检查；`grow-roots` 从真实代码中提炼工程判断准则，按 `project`（`.agents/rules/roots.md`）-> `private`（`<extra-dir>/rules/roots.md`）重力顺序经单次审批更新 `roots.md`。 |

### 三明治执行流程：入口需求对齐 -> 宿主原生实现 -> 出口闸门

1. **入口（`lamp` Stage 1）**：轻微歧义 1 轮确认，复杂设计自动多轮 **Auto Deep Interview**（同步校验可选 `.agents/rules/polar-star.md`），动工前一次性确认 Goal、`scope`、`check`、`Todo (N items)`、**Execution Topology**（单会话 vs 宿主并行）与 PR 拆分门槛（主题混杂始终拆分；超过 `30` 个语义文件或 `>= 4` 个独立模块时选择「拆分 / 单 PR＋宿主并行 / 单 PR」）。
2. **中间（宿主原生实现）**：按已确认的 **Execution Topology** 执行——默认主会话交由宿主原生模型/Orchestrator（`host-default`），仅在 Stage 1 确认存在独立工作流时启用宿主原生并行工具（如 `/swarm` 等），遵守 `roots.md` 并运行 `AGENTS.md` 验证保留原始 Execution Proof。
3. **出口（条件 Gate 2a -> 共享板外 Gate 2b）**：Tier 0 零子代理直接放行；遇到 Tier 2、Auto Deep Interview 或契约/文档改动时，先由 **Gate 2a（`consistency-audit.md`）** 用双原文引用校验 Stage 1 `Goal`/设计达成与范围外一致性，再于共享板外执行单轮 **Gate 2b（`AUDIT.md`）**（优先跨厂商；同厂商回退时 Tier 1 用 `light`/`flash`、Tier 2 用 `heavy`（显式固定顶级模型）），最后输出 Judge Report 与云端适配的回顾周期检查。

### 四大核心机制

1. **入口对齐 + 宿主原生调度与并行委派**
   未规划需求动工前必须通过 Stage 1（复杂设计自动跑 **Auto Deep Interview**）确认 Goal、`scope`、`check`、**Execution Topology** 与 PR 拆分门槛（主题混杂始终拆分；超过 `30` 个语义文件或 `>= 4` 个独立模块时选择「拆分 / 单 PR＋宿主并行 / 单 PR」），防止第 2 个 PR 起跳过确认的盲目自信，并为宿主 Orchestrator 划出清晰的「规划 -> 执行」边界。不再维护自建多代理 Swarm 引擎：日常在主会话执行，仅在 Stage 1 确认独立工作流后把并行能力交由宿主原生工具承接。
2. **零 Token 硬性护栏与同 PR 自动化闭环**
   - **Shell 硬性守卫（`guard-shell.{sh,ps1}`）**：直接拦截 `git push --force/-f`、`git reset --hard`、直接合并到 `main`/`master`、读取明文 `.env`（放行 `.env.example`）以及仓库外的 `rm -rf` / `Remove-Item -Recurse -Force`；并在校验前自动识别并剥离 `rtk` 包装前缀（`rtk --tee`、`rtk proxy`、`rtk exec --` 等）。
   - **零 Token 待办积压与云端 Git 周期钩子（`stop-backlog.{sh,ps1}`）**：用纯 POSIX `sh`/`awk` 或 PowerShell 7 以零 Token 成本运行，满足以下任一条件即触发提醒：① 全局 `~/.agent-trunk/evolution/backlog.md` 与仓库已启用的 `<repo>/.agents/evolution/backlog.md` 合并条目数达到 `backlogThreshold`（默认 `3`），**或** ② 距离上次治理/Polar Star 提交（`AGENTS.md`、`AUDIT.md`、`.agents/rules`）的 Git first-parent 提交数达到 `reviewCadence`（默认 `8`，`0` 关闭），确保临时云端 VM 也能稳定触发定期回顾（内置防死循环保护）。
   - **同 PR 防回归原则**：验证或审计中发现的缺陷，必须在同一个 PR 内通过类型约束、回归测试或静态检查彻底封堵，而不是在提示词里越写越长地加“注意事项”。
3. **密封独立审计（`AUDIT.md` —— 上下文隔离 + 信息最小化）**
   - 按 [`model-routing.md`](./templates/generic/rules/model-routing.md) 中的真实风险分级执行：通过自动化验证的纯文档/微小修改走 `Tier 0 — skip` 直接跳过；常规改动走 `Tier 1 — budget audit`；涉及安全/认证/密钥、计费、破坏性操作、钩子/守卫、破坏性接口变更、大规模运行时改动或反复失败的变更，一律进入 `Tier 2 — final gate`。Criterion 1 同时检查相对可选 Polar Star 的静默偏离、边界违规，以及新增运行时/子系统时是否遗漏同步地图与 `AGENTS.md` 验证命令。
   - **硬性隔离要求**：审计在全新、非分叉的独立会话中运行，严格处于宿主 `/swarm` 共享消息板之外，完全隔绝实现过程的对话记录与 `~/.agent-trunk/state/`，只向其提供 Stage 1 `Goal` 与已确认设计决策（Execution Brief）、`AUDIT.md`（以及条件 Gate 2a 的 `consistency-audit.md`）、`git diff HEAD`（先执行 `git add -N .`）以及未经删改的执行证据（Execution Proof）。无缺陷时只输出单行 `LGTM`，有缺陷时只输出 `[path:line] 缺陷与触发场景 | Proof: <1行复现条件>`（Gate 2a 输出 `CONSISTENT` 或双原文引用）。
   - **按环境能力自动适配，全程零人工等待**：在原生支持多厂商子代理或 **ACP（Agent Client Protocol）** 的工具上，自动优先采用 **Cross-Vendor Sealed**；在单厂商或云端环境下则自动走 **Same-Vendor Sealed**（Tier 1 用 `light`/`flash`，Tier 2 用 `heavy`（显式固定顶级模型））跑完全程，无需 CLI 管道拼接或人工复制粘贴。
4. **只在头尾引入人工决策（`No Mid-Run Human Bottleneck`）**
   人工介入严格限定在**入口**（Stage 1 Auto Deep Interview、执行方案与 PR 拆分）和**出口**（审阅 Judge Report 与合并 PR）。当反复卡壳（累计尝试 `attempts >= 5`）或遇到无法自行解决的阻塞项时，会将上下文状态异步写入 `STATE.md` 并优雅暂停。

---

## 个人配置覆盖层（`--extra-dir` / `-ExtraDir`）：叠加私有规则与技能

让公开的 `agent-trunk` 仓库始终保持干净，同时从独立的私有目录（例如 `agent-trunk-private/`）叠加个人规则、专属 `roots.md` 与私有技能。合并遵循**后者优先（last-wins）**原则（`templates/generic/` -> 第 1 个 `--extra-dir` -> 第 2 个 `--extra-dir` ...）。

```text
公开主干 (templates/generic/)              个人覆盖层 (--extra-dir, 后者优先)          部署到目标工具 (~/.<host>/)
├── rules/principles.md        ─────────►  (原样继承)                          ─────►  rules/principles.md           [继承]
├── rules/model-routing.md     ─────────►  (原样继承)                          ─────►  rules/model-routing.md        [继承]
├── rules/roots.md (初始模板)  ────✕────►  rules/roots.md (从你的真实代码提炼)   ─────►  rules/roots.md                [同名覆盖]
│                                          rules/personal-preferences.md       ─────►  rules/personal-preferences.md [新增]
├── skills/ (4 个公开技能)     ─────────►  skills/product-gtm/ (heavy 档位)    ─────►  skills/{4 个公开 + 私有}      [新增]
│                                          skills/youtube-research/ (light)    ─────►  skills/youtube-research/      [新增]
└── AGENTS.md / AUDIT.md       ─────────►  templates/{AGENTS,AUDIT}.md (可选)  ─────►  供 setup --extra-dir 使用     [同名覆盖]
                                           docs/roadmap.md                     ──✕──►  (不同步，保持私密)            [私密隔离]
```

### 常见实战用法
1. **集中统一回复语言（`--lang auto` + 个人规则）**：安装器保持 `--lang auto`（不额外生成 `response-language.md`），只在 `<extra-dir>/rules/personal-preferences.md` 中统一声明一次惯用回复语言。
2. **隔离个人工具链习惯**：将个人开发习惯（如 Python 项目一律通过 `uv run` 执行：`uv run pytest`、`uv run --with <pkg> ...`）留在私有覆盖层，对所有项目生效的同时，也不会强加给公开仓库的其他贡献者。
3. **个人经验自动分流写入**：只要 `~/.agent-trunk/config.json` 中记录了 `extraDirs`，运行 `grow-roots` 或 `evolve-trunk` 时会自动把提炼出的个人准则和私有规则写回 `<extra-dir>/`，不会误提交到公开仓库。
4. **平滑应对模型迭代的私有技能**：在私有技能中也不要写死具体模型名称，而是按 [`model-routing.md`](./templates/generic/rules/model-routing.md) 中的抽象强度档位（如深度产品/策略评审用 `heavy`，字幕/资料整理用 `light`）来指定，模型换代时无需改写技能。
5. **项目模板安全隔离**：`setup.sh` / `setup.ps1` 只从 `<extra-dir>/templates/{AGENTS.md,AUDIT.md}` 读取覆盖模板，私有仓库根目录自身的 `AGENTS.md` 绝不会被误分发到其他项目中。

---

## 为什么移除模型预设矩阵与自建 Swarm（v0.3–v0.6）与 CLI 参数参考

告别 v0.2 里那张按角色划分的模型成本矩阵与自建多代理状态机难免有些不舍，但**把编排与并行统一交给宿主后，反而更省钱、更快也更干净**：

- **交给宿主原生的 Orchestrator 与并行工具更合理**：如今各大 IDE / CLI 已原生提供规划与执行分层模型路由及并行能力（`host-default`、宿主 `/swarm`、`/fleet` 等）。框架不再维护重复的状态机和价格表，而是通过 Stage 1 **Auto Deep Interview** 判定 **Execution Topology** 交由宿主执行，同时保证出口 **密封独立审计** 始终位于共享板外。
- **真实基准测试验证（`agent-trunk-bench` Suite 2，共 39 个 PR）**：只保留入口需求对齐（Execution Brief）与出口密封独立审计的轻量化三明治结构，把实现交由单个宿主 Orchestrator 执行后，取得了 **9/9（100%）一次通过、0 返工、总耗时降低 39.6%（29.8 分钟）、测试代码量减少 48.9%、主会话输入 Token 减少 26.3%** 的成绩——靠消除返工省下来的费用远胜于手动精打细算角色价格表。
- **保留真正有价值的能力（`auditModel` + v0.4–v0.6 增强）**：跨厂商独立审计依然极具价值，因此 `v0.3` 将模型配置收束为 `~/.agent-trunk/config.json` 中唯一的选填字段 `auditModel`（`--audit-model <model|auto>` / `-AuditModel <model|auto>` / `AGENT_TRUNK_AUDIT_MODEL`；留空默认「优先跨厂商 -> 同厂商分级回退：Tier 1=`light`/`flash`、Tier 2=`heavy`（显式固定顶级模型）」）。`v0.4`–`v0.6` 进一步加入不绑定厂商的 **Auto Deep Interview**、**Execution Topology**、可选 `.agents/rules/polar-star.md`、仓库可选 `.agents/evolution/backlog.md`、云端适配的 Git first-parent `reviewCadence`，以及在 `AUDIT.md` 之前校验目标达成与范围外一致性的条件 **Gate 2a（`consistency-audit.md`）** 与 Stage 1 `Goal`/设计交接。*（旧版 v0.2 多代理 Swarm 与预设表已通过 `v0.2.3` 标签归档保留。）*

### 常用安装参数与环境变量（`install.sh` / `install.ps1`）

会持久化保存的常规配置项（`lang`、`auditModel`、`backlogThreshold`、`backlogAutoTrigger`，以及重跑时自动保留的可选 `reviewCadence`）按以下优先级生效：**CLI 参数 -> `AGENT_TRUNK_*` 环境变量 -> `~/.agent-trunk/config.json` 已保存的值 -> 默认值**。而目标工具（`--target`）与个人覆盖层（`--extra-dir` -> `AGENT_TRUNK_EXTRA_DIR` -> 无）每次运行时单独解析，不会持久化。

| Bash 参数 | PowerShell 7 参数 | 对应环境变量 | 默认值与用途 |
| --- | --- | --- | --- |
| `--target <id[,id]\|all>` | `-Target <id[,id]\|all>` | — | 每次运行单独指定：交互式终端中省略会启动 2 步向导；非交互 / `--no-prompt` 默认 `antigravity` |
| `--lang <auto\|en\|ja>` | `-Lang <auto\|en\|ja>` | — | `auto`（指定 `en`/`ja` 时生成 `response-language.md`；切回 `auto` 自动删除） |
| `--audit-model <model\|auto>` | `-AuditModel <model\|auto>` | `AGENT_TRUNK_AUDIT_MODEL` | `""`（`host-auto`：优先跨厂商 -> 同厂商分级回退；传入 `auto` 或 `host-default` 重置为自动选择） |
| `--extra-dir <dir>` | `-ExtraDir "<d1>;<d2>"` | `AGENT_TRUNK_EXTRA_DIR` | 每次运行单独指定（POSIX 用 `:` 分隔，Windows 用 `;` 分隔）；后者优先覆盖（两者均省略时回退纯公开基线并清理覆盖层条目） |
| `--backlog-threshold <N>` | `-BacklogThreshold <N>` | `AGENT_TRUNK_BACKLOG_THRESHOLD` | `3`（全局 + 仓库已启用的 `evolution/backlog.md` 合并未处理条目数达到 `N` 时触发 `Stop` 钩子提醒，`>= 1`） |
| `--backlog-auto-trigger <notify\|evolve>` | `-BacklogAutoTrigger <notify\|evolve>` | `AGENT_TRUNK_BACKLOG_AUTO_TRIGGER` | `notify`（零 Token 提醒；设为 `evolve` 可手动开启后续演进流程自动触发） |
| `stop-backlog --cadence <N>` | `stop-backlog -Cadence <N>` | `AGENT_TRUNK_REVIEW_CADENCE` | `8`（`0` 关闭；距上次 `AGENTS.md` / `AUDIT.md` / `.agents/rules` 提交的 Git first-parent 提交周期；`config.json` 中的 `reviewCadence` 重跑自动保留） |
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
│   │   └── hero.png                  # 顶部横幅插图：手铲、农园主干与魔法神灯、重型挖掘机
│   ├── benchmarks/                   # Track A 4-PR 与 Sequence v2 3 模型 N=3 实测基准报告
│   └── host-interop.md               # 10 款工具能力对照表与云端环境初始化参考
├── scripts/
│   ├── check-drift.sh                # 零 Token PR 漂移与一致性检查脚本
│   ├── lib/                          # Bash/PS7 共享核心（common.{sh,ps1}）与 SHA-256 校验清单 *-release.json
│   └── targets/                      # 声明式 targets.tsv 目录 + antigravity/cursor/claude 轻量化后置钩子
├── templates/
│   ├── generic/                      # 共享英文 SSOT：AGENTS.md、AUDIT.md、rules/、skills/、hooks/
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
