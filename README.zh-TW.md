# agent-trunk

[English](./README.md) | [日本語](./README.ja.md) | [简体中文](./README.zh-CN.md) | 繁體中文

以一根「**農園主幹（Garden Trunk）**」整合分散的 **AI 程式開發 IDE / ADE / CLI**（`antigravity`、`cursor`、`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）的**低 Token、模型無關**開發框架。

**「種一棵番茄苗不需要開來一台怪手。」** 像經營自我成長的**農園**般管理程式碼庫：日常用手鏟（低 Token 單線 `/lamp`），大工程才召喚 **`Landscaper (Swarm)`** 重型造園編隊，將踩過的坑沉澱為零 Token 實體守衛（根）；個人設定透過 `--extra-dir` 疊加，免 Fork 上游。

![agent-trunk — 一根串聯各款 AI 程式開發 IDE / ADE / CLI 的農園主幹](./docs/assets/hero.png)

![agent-trunk Architecture and Two-Step Onboarding](./docs/assets/architecture.drawio.png)

---

## 為什麼需要 `agent-trunk`？

1. **整合分散 IDE / ADE / CLI 的一根主幹 + 免 Fork 的個人覆寫層**
   各工具的規則、技能與 Hook 路徑各異（`~/.gemini/config/`、`~/.cursor/`、`~/.claude/CLAUDE.md`、`~/.codex/AGENTS.md` 等）。`agent-trunk` 透過 [`scripts/targets/targets.tsv`](./scripts/targets/targets.tsv) 統一發佈共用主幹（`templates/generic/`），個人偏好與規則透過 `--extra-dir` 疊加覆寫，零 Fork 維護負擔。
2. **魔法神燈 `/lamp` —— 零中途人工卡關、端到端自動交差**
   不必死背繁瑣指令。`/lamp <需求>` 會收斂成 1 頁 **Execution Brief**，與宿主原生指令（`/plan`、`/grill-me`、Plan Mode 等）及第三方 `SKILL.md` 雙向協作，持續輸出 `[Progress k/N]` 心跳，自動完成驗證、稽核與 **Judge Report**。
3. **越用越省的「複利式農園管理」與 Token 成本紀律**
   借鏡 [Cloudflare *Code Mode*](https://blog.cloudflare.com/code-mode-mcp/) 與 [OpenAI *Harness engineering*](https://openai.com/index/harness-engineering/)，依**前置、開發中、開發後**三階段切換工具：**`till-repo`** 首次翻土整地；日常預設以無並行稅的 **`Single` × `economy`** 執行（唯有大型/高風險工程才調動 **`Landscaper (Swarm)`** 造園編隊）；開發後透過 **`grow-roots` / `evolve-trunk`** 將踩過的坑與個人工程準則（`roots.md`）沉澱為零 Token 機械圍欄。
4. **模型無關的主幹 + 防迎合「密封獨立稽核」**
   常駐規則不含具體廠商模型名，預設 `host-default` 與抽象級距（`light` / `medium` / `heavy`），具體角色按需從 [`catalog.tsv`](./templates/generic/presets/catalog.tsv) 渲染至 `~/.agent-trunk/model-map.md`。汲取 [`pstack`](https://github.com/backnotprop/pstack) 與 [Cloudflare 風險分級審查](https://blog.cloudflare.com/ai-code-review/) 理念，以嚴格隔離的 **密封獨立稽核（[`AUDIT.md`](./AUDIT.md)）**（[arXiv:2605.00914](https://arxiv.org/abs/2605.00914)）取代易迎合的多角色辯論（[arXiv:2509.23055](https://arxiv.org/abs/2509.23055), [arXiv:2604.02668](https://arxiv.org/abs/2604.02668)）。

---

## `agent-trunk` 如何壓低 Token 消耗

| 常見 Agent 架構的 Token 浪費來源 | `agent-trunk` 的精簡對策 |
| --- | --- |
| **每回合重複計費的臃腫 `always_on` 系統規則** | 常駐規則受 CI 行數與字元上限把關（`principles.md` 65 行以內、`model-routing.md` 65 行以內、`roots.md` 80 行以內、專案 `AGENTS.md` 40 行以內）。進階細則（[`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md)、[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)）、`model-map.md` 與全部 9 個技能在**按需載入前皆為 0 Token**。 |
| **日常小改動也啟動多代理蜂群**（`2–4x` Token 開銷） | `economy`（預設）在 `1–30` 個檔案範圍內採用 `investigator = 0` 的 **`Single`** 單線實作；僅在使用者明確開啟或大型高風險任務需避免語境溢位時，才啟用 **`Landscaper`（`Swarm`）**。 |
| **每回合全量重掃上下文的冗餘審查迴圈** | 通過機器驗證（`0 failures`）的純文件/微小變更及宣告的 `Audit-Exempt Paths` 在 `Tier 0` 下以 **0 子代理**直接結案，且 `AGENTS.md` 的 Fast Path 會在純文件變更時跳過重型測試套件；`economy` 的 Tier 1/2 省略多餘的內部全量稽核，**直連 1 次合併密封稽核**；局部修正後的 R2+ 複檢僅跑輕量 **Delta Re-check**（前次缺陷 + 修正 diff + 執行佐證），不重掃整包變更。 |
| **用大型語言模型把關安全指令與消化冗長測試紀錄** | 危險 Shell 阻擋（`guard-shell`）、暫存區機密掃描（`gitleaks`）與待辦積壓計數（`stop-backlog`）全部以 **0 Token 原生腳本**執行，並整合 [`rtk`](https://github.com/rtk-ai/rtk)（`rtk --tee`）壓縮冗長測試輸出，同時保留原始尾部紀錄作為稽核佐證。 |

### 本儲存庫實測數據：每回合固定語境佔用

| 層級 | 追蹤檔案數 | 總行數 | 估算 Token（`chars / 4`） | 每回合計費？ |
| --- | :---: | :---: | :---: | :---: |
| **常駐主幹 + 專案地圖**（`AGENTS.md`、`principles.md`、`model-routing.md`、`roots.md`） | 4 | 170 | **約 5,280** | 是 |
| **按需載入層：技能、細則、Schema 與稽核**（9 個 `SKILL.md`、4 個技能參考/Schema、`AUDIT.md`、`catalog.tsv`、`.agents/rules/installer-invariants.md`） | 16 | 1,305 | **約 33,070** | **否（呼叫前 0 Token）** |
| **若全數每回合常駐的總計佔用** | 20 | 1,475 | 約 38,350 | **每回合省下約 86% 固定語境**（20 回合對話約節省 66 萬 input tokens） |

> **真實應用基準測試（Track A 連續 4 PR 對比 `heavy` 群集 + Track C Sequence v2：3 個前沿模型 × `N = 3` = 54 個 PR）**：
> - **對比 `heavy` 常駐多代理**（[`docs/benchmarks/chronological-4pr.md`](./docs/benchmarks/chronological-4pr.md)）：`heavy` 光是 **PR 1 就膨脹到 `+1,656` 行 / 15 個檔案且超過 21 分鐘未完**；`agent-trunk` 以 **19 分 45 秒、累積 `+855` 行** 跑完全部 4 個 PR，**PR 2 純文件僅花 60 秒且 0 子代理**（`Fast Path` + `Tier 0`），並於 **PR 3 中由 Tier 2 密封稽核在提交前揪出明文金鑰外洩**。
> - **3 模型跨廠商 `N = 3` 返工與實付 USD 基準**（[`docs/benchmarks/sequence-v2-cross-model.md`](./docs/benchmarks/sequence-v2-cross-model.md)）：面對模糊的 3 個月業務需求，在 **Claude Sonnet 5.5、Claude Opus 5.5、Gemini 4 Neon** 上全數達成 **返工 `3.0–3.7 次 -> 0 次`（27/27 PR 一次通過）**、**總寫入 KB 削減 53%–69%**；**即使計入 Tier 2 密封稽核費用，Sonnet 總花費仍降低 11.5%（`$3.15 -> $2.78`，提速 3.0 倍），Opus 降低 9.0%（`$8.48 -> $7.72`）**，且 **`Sonnet 5.5 + agent-trunk`（`$2.78` / 193 秒）以 1/3 成本、6.3 倍速度全面超越 `Opus 5.5 vanilla`（`$8.48` / 1,215 秒）**。

---

## 快速上手：兩階段導入指南

`agent-trunk` 將 **Step 1（每台機器一次）** 與 **Step 2（每個儲存庫一次）** 清楚分離：全域規則與技能集中維持 DRY，每個專案只保留一份極薄（40 行以內）且經實跑驗證的本地地圖。

### 前置需求
- **將 clone 下來的儲存庫留在固定路徑**（例如 `~/agent-trunk`）：在 macOS / Linux / WSL 上，`install.sh` 會建立指向此目錄的項目級符號連結。
- **Windows 環境需要 PowerShell 7（`pwsh`）** 以執行所有 `.ps1` 腳本。
- **選用外部工具**（未安裝時會自動略過，絕不擅自自動安裝）：
  - [`gitleaks`](https://github.com/gitleaks/gitleaks)（`brew install gitleaks` / `winget install Gitleaks.Gitleaks`）—— 啟用全域 `pre-commit` Hook 的機密外洩掃描。
  - [`rtk`](https://github.com/rtk-ai/rtk)（`brew install rtk` / `winget install rtk-ai.rtk`）—— 透過 `rtk --tee` 壓縮指令輸出 Token，並由 `guard-shell` 自動正規化辨識。

---

### Step 1 — 機器級全域安裝（每台機器執行一次：`install.sh` / `install.ps1`）

一鍵部署共用家目錄（`~/.agent-trunk/`）、模型無關的常駐規則、9 個共用技能、實體 Shell 守衛、零 Token `Stop` 待辦 Hook 以及全域 Gitleaks `pre-commit` Hook。

**macOS / Linux / WSL**
```bash
git clone https://github.com/cityth/agent-trunk.git ~/agent-trunk
cd ~/agent-trunk

# 啟動 3 步驟互動式精靈（自動偵測本機已安裝的宿主）
./install.sh

# 或直接指定目標宿主 / 全部宿主部署
./install.sh --target claude,cursor,codex
./install.sh --target all --extra-dir ~/agent-trunk-private
```

**Windows（PowerShell 7）**
```powershell
git clone https://github.com/cityth/agent-trunk.git "$HOME\agent-trunk"
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1"

# 或指定目標宿主並套用個人覆寫層
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1" `
  -Target claude,cursor,codex -ExtraDir "$HOME\agent-trunk-private"
```

在互動式終端機不帶 `--target` / `-Target` 執行安裝腳本，將進入 **3 步驟精靈**：
1. **選擇目標宿主**：以 2 欄網格呈現全部 10 款宿主並標示 `[detected]` 與 `[synced]`（支援 `d` 選已偵測項目、`a` 全選、`1-3` 範圍或逗號分隔 ID）。
2. **回覆語言** *（託管規則類宿主）*：`auto`（預設，自動跟隨使用者或專案語言）、`en` 或 `ja`。
3. **`Landscaper (Heavy Harness)` 模型對照表** *（選用）*：`1) Host default (Recommended)`（零具體模型綁定）或 `2) Configure vendor / multi-vendor map`（從 `catalog.tsv` 的 7 套內建預設中挑選，附每百萬 Token USD 參考價）。

安裝完成後會顯示精簡的 **Setup Summary**、**Deployment Changes**（`+新增 / ~更新 / =未變 / -清理`；加上 `--detail` / `-Detail` 可檢視逐檔路徑）、選用的 **On-Demand Model Map** 與 **Next Steps**。

---

### Step 2 — 專案級初始化（每個儲存庫執行一次：`setup` + `till-repo`）

**`setup` 在開啟代理前安全佈署範本檔案；`till-repo` 讓代理盤點程式碼庫並填入經實跑通過的驗證指令與專案規則。**

| 子步驟 | 工具 | 作用 |
| --- | --- | --- |
| **2a. 佈署範本** | `setup.sh` / `setup.ps1` | 將 [`AGENTS.md`](./templates/generic/AGENTS.md)（40 行以內專案地圖範本）與 [`AUDIT.md`](./AUDIT.md)（密封獨立稽核提示詞）安全複製到專案根目錄。內容相同自動略過，若有差異則互動詢問 `[b] 備份後置換 / [o] 覆寫 / [s] 略過`（非 TTY 模式自動備份）。 |
| **2b. 翻土整地** | `till-repo` 技能 | 偵測 lockfile、設定檔與目錄邊界，**實際執行並確認通過** `typecheck` / `lint` / `test` / `build` 指令後才寫入 `AGENTS.md`（40 行以內），視需要建立主題化的 `.agents/rules/*.md` 與基本靜態檢查；僅針對程式碼無法推斷的隱性約定以每次 1 問方式確認。 |

**macOS / Linux / WSL**
```bash
~/agent-trunk/setup.sh /path/to/your-project
# 選用：從 <extra-dir>/templates/ 覆寫 AGENTS.md / AUDIT.md
~/agent-trunk/setup.sh --extra-dir ~/agent-trunk-private /path/to/your-project
```

**Windows（PowerShell 7）**
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\setup.ps1" C:\path\to\your-project
```

佈署完成後，在慣用的 IDE / CLI 開啟該專案，請代理執行一次即可：
> 執行 `till-repo`，初始化這個儲存庫的 `AGENTS.md` 與驗證指令。

---

### Step 3 — 日常開發：擦亮魔法神燈 `/lamp`

農園整地完成後，日常開發只需一個動作——**像擦亮神燈一樣輸入 `/lamp <任何想做的事>`**，其餘全程自動推進：
- **將零散想法收斂為明確契約（Stage 1）**：用 1–3 句話重述真實目標（Goal），只針對真正需要人工決策的事項呼叫宿主原生提問 UI（不支援時改為每回合 1 問），檢查 PR 拆分門檻（`> 30` 檔案或 `>= 4` 領域），在入口一次性確認 1 頁 **Execution Brief**。
- **與宿主指令及外部技能雙向無縫路由**：
  - *上行引導*：面對高度開放的架構難題時，`lamp` 會在入口一次性建議先透過宿主的深度訪談或規劃指令（`/grill-me`、`/plan`、Plan Mode 等）收斂方向。
  - *下行免確認直通*：已經跑完 `/plan` 或訪談？直接交給 `lamp`——已拍板的決策會直接帶入並略過 Stage 1 重複確認，立即開工。
  - *外部 `SKILL.md` 串聯*：按需探索並呼叫宿主已安裝的第三方技能（例如透過 `npx skills add` 安裝的技能）補足領域能力，同時牢牢守住 `agent-trunk` 的實體安全護欄、Execution Proof 與密封獨立稽核。
- **中途零人工盯場跑完全程（Stage 2）**：持續回報 `[Progress k/N]` 進度心跳，依 **No Mid-Run Human Bottleneck** 原則自動跑完一次驗證、**密封獨立稽核**並交付 **Judge Report**。

---

### 檔案配置總覽（全 10 款宿主部署對照）

- **共用家目錄（`~/.agent-trunk/`，可用 `AGENT_TRUNK_HOME` 覆寫）**：
  - `config.json` —— 跨宿主設定 SSOT（`preset`［預設 `host-default`］、`lang`、`budgetProfile`［`economy` | `full`］、`backlogThreshold`、`backlogAutoTrigger`、`extraDirs`）
  - `model-map.md` —— 供 `Landscaper` 與跨廠商稽核按需讀取的角色對照表（`host-default` 下不產生；升級時自動清理舊版 `model-preset.md`）
  - `generated/rules/response-language.md` —— 僅於明確指定 `--lang en|ja` 時產生（切回 `auto` 時自動清理）
  - `evolution/backlog.md` —— 由 `lamp` Phase 5 記錄的跨專案規則/感測器演進候選
  - `state/<project-slug>/tasks.json` —— 位於工作樹之外的 `Swarm` 狀態機檔案
- **全域 Git Hook（`~/.git-hooks/pre-commit`）**：透過 `gitleaks` 掃描暫存區機密，同時串接儲存庫本地 `pre-commit` 與 24 個安全 Git Hook（`pre-push`、`commit-msg`、LFS 等）。

| `--target` / `-Target` | 宿主 | 全域規則目標路徑 | 全域技能目標路徑 | 整合 Hook 與附加功能 |
| --- | --- | --- | --- | --- |
| `antigravity` *（預設）* | Antigravity | `~/.gemini/config/rules/*.md` | `~/.gemini/config/skills/*`（+ 選用 `--also-link-skills`） | `hooks.json`（`guard-shell`：危險指令 `deny`，其餘 `ask`） |
| `cursor` | Cursor | 剪貼簿 -> `Settings > Rules > User Rules` | `~/.cursor/skills/*` | `hooks.json`（`beforeShellExecution` + `stop-backlog`）+ `globalCursorIgnoreList` |
| `claude` | Claude Code | `~/.claude/CLAUDE.md`（託管區塊） | `~/.claude/skills/*` | `settings.json`（`PreToolUse` [`Bash`] + `Stop` [`stop-backlog`]） |
| `codex` | OpenAI Codex CLI | `~/.codex/AGENTS.md`（託管區塊） | `~/.codex/skills/*` | 宣告式部署（`targets.tsv`） |
| `opencode` | OpenCode | `${XDG_CONFIG_HOME:-~/.config}/opencode/AGENTS.md` | `${XDG_CONFIG_HOME:-~/.config}/opencode/skills/*` | 宣告式部署（`targets.tsv`） |
| `copilot` | GitHub Copilot CLI | `~/.copilot/copilot-instructions.md` | `~/.copilot/skills/*` | 宣告式部署（`targets.tsv`） |
| `gemini` | Gemini CLI | `~/.gemini/GEMINI.md` | `~/.gemini/skills/*` | 宣告式部署（`targets.tsv`） |
| `qwen` | Qwen Code | `~/.qwen/QWEN.md` | `~/.qwen/skills/*` | 宣告式部署（`targets.tsv`） |
| `kimi` | Kimi Code CLI | `~/.kimi-code/AGENTS.md` | `~/.kimi-code/skills/*` | 宣告式部署（`targets.tsv`） |
| `kiro` | Kiro | `~/.kiro/steering/AGENTS.md` | `~/.kiro/skills/*` | 宣告式部署（`targets.tsv`） |

> **宿主互通與多雲沙盒引導**：DeepSeek 可直接透過 `claude`、`codex` 或 `opencode` 接入。關於各宿主原生提問工具、UI 指令雙向交接（`/plan`、`/grill-me` 等）以及雲端沙盒自動啟動（橫跨 Antigravity Cloud、Cursor Cloud、Claude Code on the Web 與 Codex Cloud 的 `bash .agents/install.sh`），詳見 **[`docs/host-interop.md`](./docs/host-interop.md)**。

### 環境差異與日常更新須知
- **安全共存與自動清理**：每個目標宿主僅透過 `.agent-trunk-manifest.json` 追蹤自己託管的項目（`managed-file` 類宿主僅合併於 `<!-- BEGIN/END agent-trunk managed rules -->` 區塊內，並具 `.bak` 備份與標記損毀 fail-closed 防護），絕不動到使用者自訂規則或第三方技能（`npx skills add`）。
- **`git pull` 後的同步方式**：
  - **Unix（`install.sh`）**：全部 10 款宿主的技能目錄與 `antigravity` 規則（`rules_mode=dir`）皆使用項目級符號連結，修改既有技能檔案（及 `antigravity` 規則）後 `git pull` 即刻生效；但 8 款 **`managed-file` 宿主**（`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）會將規則內嵌至託管區塊，**`cursor`** 則須透過剪貼簿貼上——因此只要 `rules/*.md` 或 `catalog.tsv` 有異動，或有新增/移除規則與技能，請重新執行 `install.sh`。
  - **Windows（`install.ps1`）**：因部分宿主掃描技能時會略過 NTFS Junction，腳本改以附帶 SHA-256 驗證的實體目錄複本部署（並自動遷移舊版 Junction），因此每次 `git pull` 後請重新執行 `install.ps1`。
  - **重跑時的持久設定 vs. `--extra-dir` / `--target`**：重跑安裝腳本會自動沿用 `~/.agent-trunk/config.json` 已儲存的純量設定（`preset`、`lang`、`budgetProfile`、`backlogThreshold`、`backlogAutoTrigger`），而 `--target` / `-Target` 與 `--extra-dir` / `-ExtraDir` 則逐次判定——未設定 `AGENT_TRUNK_EXTRA_DIR` 且省略 `--extra-dir` 時，腳本會如設計預期退回純公開基底並清理覆寫層項目（建議於 Shell 設定檔匯出 `AGENT_TRUNK_EXTRA_DIR`，或重跑時傳入相同的 `--extra-dir` / `-ExtraDir`）。
- **Cursor User Rules**：`install` 會將移除 frontmatter 後的 `principles.md` + `roots.md` 複製到剪貼簿；首次安裝與規則異動後貼進 **Cursor Settings > Rules > User Rules** 即可。
- **Husky / Python `pre-commit` 使用者**：儲存庫本地若設有 `core.hooksPath`（如 Husky）將覆蓋全域 Git Hook，Python `pre-commit` 遇見全域 `core.hooksPath` 也會拒絕執行 `pre-commit install`。這類機器請傳入 `--skip-git-hook` / `-SkipGitHook`，並改於 `.pre-commit-config.yaml` 中執行 `gitleaks`。

---

## 技能體系與運作機制

### 橫跨 3 個生命週期階段的 9 大農園技能

完整契約均維護於各自的單一事實來源：[`principles.md`](./templates/generic/rules/principles.md)、[`model-routing.md`](./templates/generic/rules/model-routing.md)、[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)、[`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md) 與 [`AUDIT.md`](./AUDIT.md)。

| 農園階段 | 技能 | 職責與交接邊界 |
| --- | --- | --- |
| **Before · 翻土整地（`0 -> 1`）** | [`till-repo`](./templates/generic/skills/till-repo/SKILL.md) | 單次專案初始化：偵測技術堆疊、實跑驗證指令、填入 `AGENTS.md`（40 行以內，含 `Fast Path` 與 `Audit Scope`）及 `.agents/rules/*.md`，建立基礎零 Token 檢查。 |
| **During · 擦亮神燈（`In-PR`）** | [`lamp`](./templates/generic/skills/lamp/SKILL.md) *（魔法神燈總入口）*<br>+ **Landscaper（`Swarm` 造園編隊）**：<br>[`commander`](./templates/generic/skills/commander/SKILL.md), [`investigator`](./templates/generic/skills/investigator/SKILL.md), [`implementer`](./templates/generic/skills/implementer/SKILL.md), [`auditor`](./templates/generic/skills/auditor/SKILL.md), [`consistency`](./templates/generic/skills/consistency/SKILL.md) | `lamp` 承接任何口語願望或宿主 `/plan`，建立含 `Todo (N items)` 的 **Execution Brief**，輸出 **Progress Heartbeat**（`[Progress k/N]`），預設以低 Token **`Single`** 執行，遇大型/高風險工程才召集 **`Landscaper (Heavy Harness)`** 編隊，同 PR 補齊回歸防線、執行 **密封獨立稽核**，並將可重複利用的經驗記進 `~/.agent-trunk/evolution/backlog.md`。 |
| **After · 扎根壯幹（`1 -> N`）** | [`evolve-trunk`](./templates/generic/skills/evolve-trunk/SKILL.md), [`grow-roots`](./templates/generic/skills/grow-roots/SKILL.md) | 複利式農園養護：`evolve-trunk` 把 `evolution/backlog.md` 待辦項目與稽核教訓轉化為零 Token 確定性檢查並修剪過時規則；`grow-roots` 從真實程式碼萃取個人工程判斷準則，持續滋養 `roots.md`。 |

### Harness 執行流程：`lamp`、宿主雙向交接與 `Landscaper (Swarm)`

![lamp and Landscaper Harness Execution Flow](./docs/assets/harness-flow.drawio.png)

#### 條件路由矩陣：變更規模 × 預算檔位（`economy` | `full`）× 風險分級

![Routing and Decision Matrix](./docs/assets/routing-matrix.drawio.png)

- **兩條正交軸**：預算檔位（預設 `economy` | `full`）獨立於執行形態（`Single` vs `Swarm`）與模型對照表，會同步切換 5 項機制（`Swarm` 觸發門檻、`investigator` 並發數、單回合 vs 兩階段稽核、R2+ Delta vs Full 複審、PR 內自動變異測試）。
- **可調預設值 + 逐案覆寫**：可隨時透過 `--budget-profile <economy|full>` / `AGENT_TRUNK_BUDGET_PROFILE`（`~/.agent-trunk/config.json`）更改機器預設值，遇到不易拆分的大型或高風險任務時也能單次覆寫（如 `/lamp full ...`）。
- **`economy` 下啟動 `Swarm` 的條件與入口確認**：`economy` 預設走 `Single`（僅在 `17–30` 檔案 × `2–3` 領域有語境溢出風險時可選 2 車道，或由使用者明確開啟）。針對未規劃需求，Stage 1 會先呈現 Execution Brief（標明 `Single`/`Swarm` 與 PR 拆分提案），**經入口確認 OK 後**才啟動 Stage 2（已核准 `/plan`、明確單點修 Bug 或明確要求「直接執行」則直通）。
- **執行前預判規模與隔離模式**：Stage 1 評估時，`economy` 由主控席直接讀檔（`investigator = 0`，廣範圍最多 `1`），輕快如一般 Plan Mode；`full` 才會並行派出唯讀調查員。`Single`/`Swarm`（檔案數 × 獨立領域 × 風險）與 `git worktree`（`<= 30s`）vs `disjoint_scope`（重建置 `> 1 min` / 非 Git）都會在 Brief 階段即確定呈現。

#### `Landscaper`（重型 Harness / `Swarm`）：角色職責、指令/評審拓撲與狀態機

![Landscaper Heavy Harness Roles, Topology and State Machine](./docs/assets/landscaper-swarm.drawio.png)

### 四大結構化機制

1. **嚴格的席次隔離（`LOAD` / `MUST NOT LOAD`）與雙敗升級**
   在 `Landscaper`（`Swarm`）模式下，僅 `implementer` 具程式碼寫入權，僅 `commander` 可寫入工作樹外的 `tasks.json`，所有驗證席次皆 100% 唯讀。各席次只載入必要語境（`LOAD` / `MUST NOT LOAD`），且僅於連續 2 次驗證或稽核失敗後才將失敗席次沿 `model_tier` 或 `reasoning_effort` 做 `0 -> 1` 升級（[`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md)）。
2. **零 Token 實體守衛與同 PR 機械化結案**
   - **實體 Shell 守衛（`guard-shell.{sh,ps1}`）**：攔截 `git push --force/-f`、`git reset --hard`、直接合併進 `main`/`master`、明文 `.env` 存取（放行 `.env.example`）與儲存庫外 `rm -rf` / `Remove-Item -Recurse -Force`，並在判定前自動剝離正規化 `rtk` 包裝指令（`rtk --tee`、`rtk proxy`、`rtk exec --` 等）。
   - **零 Token 待辦 `Stop` Hook（`stop-backlog.{sh,ps1}`）**：以純 POSIX `sh`/`awk` 或 PowerShell 7 統計 `evolution/backlog.md` 中程式碼圍欄外的 `## [YYYY-MM-DD]` 條目，達 `backlogThreshold`（預設 `3`）即零 Token 提醒且防範無窮迴圈。
   - **同 PR 回歸鐵律**：凡驗證或稽核揪出的缺陷，皆須在同一 PR 內透過型別、回歸測試或靜態感測器徹底封堵，而非靠提示詞口頭提醒。
3. **密封獨立稽核（`AUDIT.md` —— 語境獨立 + 資訊受限）**
   - 依據 [`model-routing.md`](./templates/generic/rules/model-routing.md) 的真實風險分級：`Tier 0 — skip`（經機器驗證的低風險文件/微小修改直接放行）、`Tier 1 — budget audit`，以及涵蓋安全/驗證/機密、計費、破壞性操作、Hook/守衛、破壞性契約變更、大型執行期改動或重複失敗的 `Tier 2 — final gate`。
   - **強制不變量**：於全新非分岔工作階段執行，徹底隔離實作對話、內部稽核結論與 `~/.agent-trunk/state/`，僅接收 `AUDIT.md`、`git diff HEAD`（`git add -N .` 之後）與未刪改的 Execution Proof；輸出單行 `LGTM` 或 `[path:line] Defect | Proof: <1-line repro>`。
   - **零等待後端解析**：在具備原生跨廠商子代理或 **ACP（Agent Client Protocol）** 的宿主上自動優先 **Cross-Vendor Sealed**（兼顧語境隔離與跨廠商視角）；於單一廠商或雲端宿主則自動以 **Same-Vendor Sealed** 閉環，拒絕灰區 CLI 管線拼湊或人工複製貼上等待。
4. **首尾雙端人工把關（`No Mid-Run Human Bottleneck`）**
   人工檢查點僅保留於**入口**（Stage 1 Brief / PR 拆分門檻）與**出口**（Judge Report / PR 核准）。卡關的任務脈絡（`attempts >= 5` 或觸及 `budgetCap`）會乾淨地非同步寫入 `STATE.md`，絕不阻擋其他無關任務。

---

## 個人覆寫層（`--extra-dir` / `-ExtraDir`）：疊加私有規則與技能

讓公開 `agent-trunk` 儲存庫保持乾淨，從獨立目錄（例如 `agent-trunk-private/`）疊加個人規則、專屬 `roots.md`、自訂預設與私有技能。項目依**後者優先（last-wins）**順序合併（`templates/generic/` -> 第 1 個 `--extra-dir` -> 第 2 個 `--extra-dir` ...）。

```text
Public Trunk (templates/generic/)          Private Overlay (--extra-dir, last-wins)          Deployed to Host (~/.<host>/)
├── rules/principles.md        ─────────►  (原樣繼承)                                 ─────►  rules/principles.md          [Base]
├── rules/model-routing.md     ─────────►  (原樣繼承)                                 ─────►  rules/model-routing.md       [Base]
├── rules/roots.md (起始範本)   ────✕────►  rules/roots.md (從你的真實程式碼萃取)     ─────►  rules/roots.md               [Override]
│                                          rules/personal-preferences.md             ─────►  rules/personal-preferences.md [Add]
├── skills/ (9 個公開技能)      ─────────►  skills/product-gtm/ (heavy 級距)          ─────►  skills/{9 公開 + 私有}       [Add]
│                                          skills/youtube-research/ (light 級距)     ─────►  skills/youtube-research/     [Add]
├── presets/catalog.tsv        ─────────►  presets/<name>.md (選用對照表覆寫)        ─────►  ~/.agent-trunk/model-map.md  [Override]
└── AGENTS.md / AUDIT.md       ─────────►  templates/{AGENTS,AUDIT}.md (選用)        ─────►  供 setup --extra-dir 使用    [Override]
                                           docs/roadmap.md                           ──✕──►  (不同步，保持私密)           [Isolated]
```

### 實用覆寫層模式
1. **單點固定回覆語言（`--lang auto` + 個人規則）**：安裝器維持 `--lang auto`（不產生 `response-language.md`），只在 `<extra-dir>/rules/personal-preferences.md` 宣告一次慣用語言。
2. **工具鏈與執行環境規範**：將個人工具習慣（如 Python 一律使用 `uv run`：`uv run pytest`、`uv run --with <pkg> ...`）放在私有層，不強加於公開專案貢獻者。
3. **個人沉澱自動分流**：只要 `~/.agent-trunk/config.json` 記有 `extraDirs`，執行 `grow-roots` 或 `evolve-trunk` 時就會自動把個人準則與私有規則寫進 `<extra-dir>/`，不弄髒公開儲存庫。
4. **抗模型更迭的私有技能**：私有技能依 [`swarm-routing.md`](./templates/generic/skills/commander/references/swarm-routing.md) 的抽象 **Model Strength Bands** 路由（深度策略/產品評論用 `heavy`，逐字稿/資料蒐集用 `light`），避免寫死模型名稱。
5. **專案範本隔離**：`setup.sh` / `setup.ps1` 只會從 `<extra-dir>/templates/{AGENTS.md,AUDIT.md}` 讀取覆寫範本，私有儲存庫根目錄本身的 `AGENTS.md` 絕不會外洩到其他專案。

---

## 按需模型對照表（`catalog.tsv` —— 7 套內建預設）與 CLI 參考

預設情況下，`install.{sh,ps1}` 會將 `preset` 設為 `"host-default"`，**不產生**任何具體模型檔案，日常直接沿用宿主目前所選模型。傳入 `--preset <name>` / `-Preset <name>`（或在精靈第 3 步選 `2`）時，腳本會從 [`templates/generic/presets/catalog.tsv`](./templates/generic/presets/catalog.tsv) 確定性地渲染 `~/.agent-trunk/model-map.md`（共 12 個模型、**7 套內建預設**：4 套單一廠商 + 3 套跨廠商；`<extra-dir>/presets/<name>.md` 後者優先覆寫；找不到覆寫檔或遇到舊預設 ID 時會提出警告並安全退回 `host-default`）。

| 預設（`--preset`） | 分類與實作廠商 | 牌價（USD / 1M 輸入 / 輸出） | Commander | Investigator | Implementer | Auditor（內部） | Consistency | 跨廠商密封稽核（Tier 1 / Tier 2） |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **`host-default`** *（預設）* | 宿主所選模型（零綁定） | 依宿主方案 | 宿主模型（`inherit`） | `flash` / `light` | 宿主模型（`inherit`） | 宿主模型（`inherit`） | 宿主模型（`inherit`） | 宿主異廠商或 Same-Vendor Sealed |
| `google` | 單一廠商（`Google`） | `$1.5-$4 / $7.5-$20` | Gemini 4 Carbon | Gemini 4 Hydrogen | Gemini 4 Carbon / Gemini 4 Neon | Gemini 4 Neon | Gemini 4 Carbon | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `anthropic` | 單一廠商（`Anthropic`） | `$0.1-$4 / $0.5-$20` | Claude Opus 5.5 | Claude Haiku 5.5 | Claude Sonnet 5.5 | Claude Opus 5.5 | Claude Opus 5.5 | Gemini 4 Neon / Gemini 4 Carbon |
| `openai` | 單一廠商（`OpenAI`） | `$0.1-$8 / $0.5-$40` | GPT-6.2 Astra | GPT-6 Luna | GPT-6.2 Sol | GPT-6.2 Astra | GPT-6.2 Astra | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `xai` | 單一廠商（`xAI`） | `$2 / $6` | Grok 4.7 | Grok 4.7（`low`） | Grok 4.7（`med->high`） | Grok 4.7 | Grok 4.7 | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `strong` | 跨廠商強力檔（`Google & Anthropic`） | `$1.5-$4 / $7.5-$20` | Claude Opus 5.5 | Gemini 4 Hydrogen | Gemini 4 Carbon | Claude Opus 5.5 | Gemini 4 Carbon | GPT-6.2 Sol / GPT-6.2 Astra |
| `balanced` | 跨廠商均衡檔（`Google & Anthropic`） | `$1.5-$3 / $7.5-$15` | Gemini 4 Neon | Gemini 4 Hydrogen | Claude Sonnet 5.5 | Gemini 4 Neon | Claude Sonnet 5.5 | GPT-6.2 Sol / GPT-6.2 Astra |
| `light` | 跨廠商輕量檔（`Google & Anthropic`） | `$0.1-$2 / $0.5-$10` | Claude Sonnet 5.5 | Gemini 4 Hydrogen | Gemini 4 Hydrogen | Claude Haiku 5.5 | Claude Sonnet 5.5 | GPT-6.1 Terra / GPT-6.2 Sol |

### 常用安裝器參數與環境變數（`install.sh` / `install.ps1`）

持久純量設定（`preset`、`lang`、`budgetProfile`、`backlogThreshold`、`backlogAutoTrigger`）的優先順序為：**CLI 參數 -> `AGENT_TRUNK_*` 環境變數 -> 已儲存的 `~/.agent-trunk/config.json` -> 預設值**。目標宿主（`--target`）與私有覆寫層（`--extra-dir` -> `AGENT_TRUNK_EXTRA_DIR` -> 無）則逐次解析。

| Bash 參數 | PowerShell 7 參數 | 環境變數備援 | 預設值與用途 |
| --- | --- | --- | --- |
| `--target <id[,id]\|all>` | `-Target <id[,id]\|all>` | — | 逐次解析：TTY 下開啟 3 步驟互動精靈；非 TTY / `--no-prompt` 預設 `antigravity` |
| `--preset <name>` | `-Preset <name>` | `AGENT_TRUNK_PRESET` | `host-default`（可選 `google`、`anthropic`、`openai`、`xai`、`strong`、`balanced`、`light` 或 `<extra>/presets/<name>.md`） |
| `--lang <auto\|en\|ja>` | `-Lang <auto\|en\|ja>` | — | `auto`（`en`/`ja` 產生 `response-language.md`；`auto` 清理該檔案） |
| `--budget-profile <economy\|full>` | `-BudgetProfile <economy\|full>` | `AGENT_TRUNK_BUDGET_PROFILE` | `economy`（合併單回合外部稽核與 R2+ Delta Re-check；`full` 啟用多車道預設規模與兩階段防線） |
| `--extra-dir <dir>` | `-ExtraDir "<d1>;<d2>"` | `AGENT_TRUNK_EXTRA_DIR` | 逐次解析（POSIX 以 `:` 分隔，Windows 以 `;` 分隔）；後者優先覆寫（兩者皆略過則退回公開基底並清理覆寫層項目） |
| `--backlog-threshold <N>` | `-BacklogThreshold <N>` | `AGENT_TRUNK_BACKLOG_THRESHOLD` | `3`（`evolution/backlog.md` 中觸發 `Stop` Hook 提醒的待處理項目門檻，`>= 1`） |
| `--backlog-auto-trigger <notify\|evolve>` | `-BacklogAutoTrigger <notify\|evolve>` | `AGENT_TRUNK_BACKLOG_AUTO_TRIGGER` | `notify`（零 Token 提醒；`evolve` 為明確開啟的後處理觸發模式） |
| `--also-link-skills <dir>` | `-AlsoLinkSkills <dir>` | — | 將技能額外鏡像連結至指定目錄（如 `~/.agents/skills`） |
| `--skip-shell-guard` / `--skip-git-hook` / `--force-git-hook` | `-SkipShellGuard` / `-SkipGitHook` / `-ForceGitHook` | — | 略過 Shell 守衛或全域 Gitleaks Hook，或備份並置換既有自訂 Git Hook |
| `--detail` / `--no-prompt` | `-Detail` / `-NoPrompt` | `AGENT_TRUNK_HOME` | 印出逐項連結/複製路徑；非互動執行；覆寫 `~/.agent-trunk` 路徑 |

---

## 儲存庫目錄結構與貢獻者驗證指令

```text
agent-trunk/
├── AGENTS.md / AUDIT.md              # 專案地圖（40 行以內）與密封獨立稽核提示詞（英文 SSOT）
├── install.sh / install.ps1          # Step 1 統一全域安裝器（Bash & PowerShell 7）
├── setup.sh / setup.ps1              # Step 2a 專案級範本佈署腳本（AGENTS.md & AUDIT.md）
├── .agents/                          # installer-invariants.md + 多雲沙盒自動引導（.agents/install.sh）
├── docs/
│   ├── assets/
│   │   ├── hero.png                  # 頂部橫幅插圖：手鏟、農園主幹與魔法神燈、重型怪手
│   │   ├── architecture.drawio.png     # 可於 Draw.io 二次編輯的 2x 圖解：架構與兩階段導入
│   │   ├── harness-flow.drawio.png     # 可於 Draw.io 二次編輯的 2x 圖解：lamp 與 Landscaper 執行流程
│   │   ├── routing-matrix.drawio.png   # 可於 Draw.io 二次編輯的 2x 圖解：規模 × 預算檔位 × 風險分級條件路由矩陣
│   │   └── landscaper-swarm.drawio.png # 可於 Draw.io 二次編輯的 2x 圖解：Landscaper（Swarm）角色、拓撲與狀態機
│   ├── benchmarks/                   # Track A 4-PR 與 Sequence v2 3 模型 N=3 實測基準報告
│   └── host-interop.md               # 10 款宿主能力矩陣與雲端沙盒入口參考
├── scripts/
│   ├── check-drift.sh                # 零 Token PR 漂移與不變量感測器
│   ├── lib/                          # Bash/PS7 共用核心（common.{sh,ps1}）與 SHA-256 鎖定 *-release.json
│   └── targets/                      # 宣告式 targets.tsv 目錄 + antigravity/cursor/claude 薄後置 Hook
├── templates/
│   ├── generic/                      # 共用英文 SSOT：AGENTS.md、AUDIT.md、presets/catalog.tsv、rules/、skills/、hooks/
│   └── {cursor,claude}/hooks/        # 僅含廠商協議薄轉接層（零重複規則或技能）
└── tests/                            # 隔離執行的 BATS（run_bash.sh）與 Pester v5（run_pwsh.ps1）測試套件
```

修改腳本、規則、技能或文件時，請依 [`AGENTS.md`](./AGENTS.md) 執行一次驗證指令：

```bash
actionlint
gitleaks git --redact --no-banner . && gitleaks dir --redact --no-banner .
bash scripts/check-drift.sh
bash tests/run_bash.sh
pwsh -NoProfile -ExecutionPolicy Bypass -File ./tests/run_pwsh.ps1
```

---

## 授權條款

本專案採用 [MIT License](./LICENSE) 釋出。
