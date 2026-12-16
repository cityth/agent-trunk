# agent-trunk

[English](./README.md) | [日本語](./README.ja.md) | [简体中文](./README.zh-CN.md) | 繁體中文

`agent-trunk` 是一套**低 Token、不綁定特定模型**的農園式 AI 開發工作流框架，用一條「**主幹（Trunk）**」整合各自為政的 **AI 程式開發 IDE / ADE / CLI**（`antigravity`、`cursor`、`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）。

**「種一棵番茄苗，用不著開怪手。」** 像經營一座越養越省心的**農園**一樣管理程式碼庫：只把關**入口（`/lamp` 需求對齊與 PR 拆分）**與**出口（確定性驗證＋共享板外的密封獨立稽核）**，將實作階段的模型調度交給宿主內建的 Orchestrator，平時踩過的坑則沉澱為不消耗 Token 的自動化硬性防線（即「根系」）。個人專屬設定可透過 `--extra-dir` 直接疊加，無需 Fork 本儲存庫。

![agent-trunk — 整合各款 AI 程式開發 IDE / ADE / CLI 的農園主幹](./docs/assets/hero.png)

---

## 為什麼需要 `agent-trunk`？（定位與設計理念）

1. **一條主幹整合多款 AI 開發工具 + 免 Fork 的個人設定疊加層**
   各款開發工具的規則、技能與 Hook 路徑各不相同（`~/.gemini/config/`、`~/.cursor/`、`~/.claude/CLAUDE.md`、`~/.codex/AGENTS.md` 等）。`agent-trunk` 透過 [`scripts/targets/targets.tsv`](./scripts/targets/targets.tsv) 統一分發共用設定（`templates/generic/`），個人偏好與私密規則透過 `--extra-dir` 直接疊加覆寫，無需維護 Fork 分支。
2. **魔法神燈 `/lamp` —— 中途無需人工看守，端到端自動交付**
   不必死背繁瑣的操作步驟。輸入 `/lamp <需求>`，它會自動整理成一頁清楚的執行方案（**Execution Brief**），與宿主工具原生指令（`/plan`、`/grill-me`、Plan Mode 等）及第三方 `SKILL.md` 雙向協作，執行期間持續回報 `[Progress k/N]` 進度，一路自動完成驗證、稽核並產出終審報告（**Judge Report**）。
3. **越用越省心的「複利式農園管理」與嚴格的 Token 成本控管**
   借鏡 [Cloudflare *Code Mode*](https://blog.cloudflare.com/code-mode-mcp/) 與 [OpenAI *Harness engineering*](https://openai.com/index/harness-engineering/) 的實務經驗，將**開發前、開發中、開發後**三個階段濃縮為 **4 個核心技能**：首次導入用 **`till-repo`** 完成專案初始化（翻土整地）；日常由 **`lamp`** 以「入口 Execution Brief＋出口密封獨立稽核」包裹宿主原生的實作與 Orchestrator 調度（不再維護臃腫的自建 Swarm 狀態機）；開發後透過 **`grow-roots` / `evolve-trunk`**，將踩過的坑與個人工程準則（`roots.md`）持續沉澱為不消耗 Token 的自動化檢查與硬性護欄。
4. **不綁定模型的主幹 + 杜絕迎合偏差的「密封獨立稽核」**
   常駐規則不寫死任何具體廠商的模型名稱，日常以 `host-default` 與抽象強度級距（`light` / `medium` / `heavy`）運作；僅在需要時由 [`catalog.tsv`](./templates/generic/presets/catalog.tsv) 按需產生具體模型分配表至 `~/.agent-trunk/model-map.md`。同時汲取 [`pstack`](https://github.com/backnotprop/pstack) 與 [Cloudflare 風險分級審查](https://blog.cloudflare.com/ai-code-review/) 理念，以嚴格隔離上下文的 **密封獨立稽核（[`AUDIT.md`](./AUDIT.md)）**（[arXiv:2605.00914](https://arxiv.org/abs/2605.00914)）取代容易互相迎合的多角色辯論（[arXiv:2509.23055](https://arxiv.org/abs/2509.23055), [arXiv:2604.02668](https://arxiv.org/abs/2604.02668)）。

---

## `agent-trunk` 如何壓低 Token 消耗

| 常見 Agent 架構的 Token 浪費來源 | `agent-trunk` 的精簡對策 |
| --- | --- |
| **每回合重複計費的臃腫常駐規則（`always_on`）** | 常駐規則透過 CI 嚴格限制行數與字元上限（`principles.md` 55 行以內、`model-routing.md` 55 行以內、`roots.md` 80 行以內、專案 `AGENTS.md` 40 行以內）。互動規範（[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)）、`model-map.md` 與全部 4 個技能皆為按需載入，**呼叫前 0 Token**。 |
| **日常小幅修改也啟動多代理協作**（`2–4` 倍 Token 開銷） | `lamp` 直接在主工作階段將實作與 Planner/Executor 調度交給宿主原生 Orchestrator（`host-default`），僅在大範圍探索時按需派出 `0–1` 個輕量（`light` / `flash`）唯讀探索子代理，超大規模變更則在入口由 **PR Split Gate** 提前拆分。 |
| **每次都全量重掃上下文的過度審查迴圈** | 通過基礎自動化檢查（`0 failures`）的純文件/微小變更以及宣告在 `Audit-Exempt Paths` 中的異動，歸入 `Tier 0` 直接結案（**0 子代理**）；`AGENTS.md` 的 Fast Path 也會在純文件變更時跳過耗時測試套件。Tier 1/2 於**共享板外執行 1 次合併密封獨立稽核**（優先跨廠商；同廠商回退時 Tier 1 用 `light`/`flash`、Tier 2 用 `inherit`/`heavy`）；局部修正後的 R2+ 只跑輕量 **Delta Re-check**。 |
| **用大型語言模型把關安全指令，或被冗長測試日誌塞爆上下文** | 危險 Shell 指令阻擋（`guard-shell`）、暫存區機密掃描（`gitleaks`）與待辦積壓計數（`stop-backlog`）全部交由 **0 Token 原生腳本**處理；並整合 [`rtk`](https://github.com/rtk-ai/rtk)（`rtk --tee`）壓縮冗長的測試輸出，同時保留原始日誌紀錄作為稽核佐證。 |

### 本儲存庫實測數據：每回合固定上下文佔用

| 層級 | 包含檔案數 | 總行數 | 估算 Token（`chars / 4`） | 是否每回合計費 |
| --- | :---: | :---: | :---: | :---: |
| **常駐主幹 + 專案地圖**（`AGENTS.md`、`principles.md`、`model-routing.md`、`roots.md`） | 4 | 159 | **約 4,590** | 是 |
| **按需載入層：技能、規範與稽核**（4 個 `SKILL.md`、`stage1-interop.md`、`AUDIT.md`、`catalog.tsv`、`.agents/rules/installer-invariants.md`） | 8 | 630 | **約 17,520** | **否（呼叫前 0 Token）** |
| **若全數改為每回合常駐的總計佔用** | 12 | 789 | 約 22,110 | **每回合省下約 79% 固定上下文開銷**（20 回合對話約節省 35 萬 input tokens） |

> **真實應用基準測試（Track A 連續 4 PR 對比 `heavy` 常駐多代理 + Track C Sequence v2：3 款前沿模型 × `N = 3` = 54 個 PR）**：
> - **對比 `heavy` 常駐多代理**（[`docs/benchmarks/chronological-4pr.md`](./docs/benchmarks/chronological-4pr.md)）：`heavy` 光是 **PR 1 就膨脹到 `+1,656` 行 / 15 個檔案且超過 21 分鐘仍未完成**；而 `agent-trunk` 以 **19 分 45 秒、累積 `+855` 行** 跑完全部 4 個 PR，其中 **PR 2 純文件變更僅花 60 秒且 0 子代理**（`Fast Path` + `Tier 0`），並於 **PR 3 中由 Tier 2 密封稽核在提交前實際揪出明文 Token 外洩**。
> - **3 款模型跨廠商對比（`N = 3`）：重工率與實際費用基準**（[`docs/benchmarks/sequence-v2-cross-model.md`](./docs/benchmarks/sequence-v2-cross-model.md)）：面對模擬持續 3 個月演進的模糊業務需求，在 **Claude Sonnet 5.5、Claude Opus 5.5、Gemini 4 Neon** 上全數將**重工次數從 `3.0–3.7` 次降至 `0` 次（27/27 PR 一次通過）**，**總寫入量（KB）減少 53%–69%**；**即使計入 Tier 2 密封稽核費用，Sonnet 總花費仍降低 11.5%（`$3.15 -> $2.78`，提速 3.0 倍），Opus 降低 9.0%（`$8.48 -> $7.72`）**；而且 **`Sonnet 5.5 + agent-trunk`（`$2.78` / 193 秒）以 1/3 的成本、6.3 倍的速度全面超越原生 `Opus 5.5`（`$8.48` / 1,215 秒）**。

---

## 快速上手：兩階段導入指南

`agent-trunk` 將導入拆為清楚的 **Step 1（每台機器一次）** 與 **Step 2（每個儲存庫一次）**：全域規則與技能集中維護、避免重複設定，每個專案儲存庫只需保留一份精簡（40 行以內）且經實際執行驗證的專案說明地圖。

### 前置需求
- **將 clone 下來的儲存庫留在固定路徑**（例如 `~/agent-trunk`）：在 macOS / Linux / WSL 上，`install.sh` 會逐項建立指向此目錄的符號連結。
- **Windows 環境需要 PowerShell 7（`pwsh`）** 以執行所有 `.ps1` 腳本。
- **選用外部工具**（未安裝時會自動略過且不會報錯，絕不擅自自動安裝）：
  - [`gitleaks`](https://github.com/gitleaks/gitleaks)（`brew install gitleaks` / `winget install Gitleaks.Gitleaks`）—— 啟用全域 `pre-commit` Hook 的機密外洩掃描。
  - [`rtk`](https://github.com/rtk-ai/rtk)（`brew install rtk` / `winget install rtk-ai.rtk`）—— 透過 `rtk --tee` 壓縮指令輸出 Token，同時 `guard-shell` 會自動辨識並解析其包裝前綴。

---

### Step 1 — 機器級全域安裝（每台機器執行一次：`install.sh` / `install.ps1`）

一鍵部署共用家目錄（`~/.agent-trunk/`）、不綁定模型的常駐規則、4 個共用技能、Shell 硬性守衛、零 Token `Stop` 待辦提醒 Hook，以及全域 Gitleaks `pre-commit` Hook。

**macOS / Linux / WSL**
```bash
git clone https://github.com/cityth/agent-trunk.git ~/agent-trunk
cd ~/agent-trunk

# 啟動 3 步驟互動式精靈（自動偵測本機已安裝的 AI 開發工具）
./install.sh

# 或直接指定目標工具 / 全部工具部署
./install.sh --target claude,cursor,codex
./install.sh --target all --extra-dir ~/agent-trunk-private
```

**Windows（PowerShell 7）**
```powershell
git clone https://github.com/cityth/agent-trunk.git "$HOME\agent-trunk"
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1"

# 或指定目標工具並套用個人設定覆寫層
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1" `
  -Target claude,cursor,codex -ExtraDir "$HOME\agent-trunk-private"
```

在互動式終端機省略 `--target` / `-Target` 執行安裝腳本時，會進入 **3 步驟引導精靈**：
1. **選擇目標工具**：以雙欄網格呈現全部 10 款支援工具，並標示 `[detected]`（已偵測）與 `[synced]`（已同步）狀態（支援 `d` 選取已偵測項目、`a` 全選、`1-3` 範圍選取或逗號分隔 ID）。
2. **回覆語言** *（僅在選擇支援規則託管的工具時顯示）*：`auto`（預設，自動跟隨使用者或專案語言）、`en` 或 `ja`。
3. **按需模型對照表** *（選用）*：`1) Host default (Recommended)`（預設，不綁定任何具體模型）或 `2) Configure vendor / multi-vendor map`（從 `catalog.tsv` 的 7 套內建預設中挑選，附每百萬 Token USD 參考定價）。

安裝完成後會顯示簡潔的 **Setup Summary**、**Deployment Changes**（統計 `+新增 / ~更新 / =未變 / -清理`，加上 `--detail` / `-Detail` 可檢視每個檔案的具體路徑）、選用的 **On-Demand Model Map** 與 **Next Steps**。

---

### Step 2 — 專案級初始化（每個儲存庫執行一次：`setup` + `till-repo`）

分為兩步完成：**先用 `setup` 在開啟代理前安全放置範本檔案，再透過 `till-repo` 讓代理盤點程式碼庫、寫入經實際執行驗證通過的指令與專案規則。**

| 子步驟 | 工具 | 作用與行為 |
| --- | --- | --- |
| **2a. 放置範本** | `setup.sh` / `setup.ps1` | 將 [`AGENTS.md`](./templates/generic/AGENTS.md)（40 行以內專案地圖範本）與 [`AUDIT.md`](./AUDIT.md)（密封獨立稽核提示詞）安全複製到專案根目錄。內容完全相同時自動略過；若與既有檔案有差異，會互動詢問 `[b] 備份後置換 / [o] 覆寫 / [s] 略過`（非互動模式自動備份）。 |
| **2b. 自動分析與初始化** | `till-repo` 技能 | 掃描 lockfile、設定檔與目錄邊界，**實際執行並確認通過** `typecheck` / `lint` / `test` / `build` 指令後才寫入 `AGENTS.md`（40 行以內），視需要建立依主題劃分的 `.agents/rules/*.md` 與基本靜態檢查；僅針對程式碼無法推斷的隱性約定，以每回合 1 問的方式向你確認。 |

**macOS / Linux / WSL**
```bash
~/agent-trunk/setup.sh /path/to/your-project
# 選用：使用 <extra-dir>/templates/ 中的 AGENTS.md / AUDIT.md 覆寫預設範本
~/agent-trunk/setup.sh --extra-dir ~/agent-trunk-private /path/to/your-project
```

**Windows（PowerShell 7）**
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\setup.ps1" C:\path\to\your-project
```

放置完成後，在慣用的 IDE / CLI 開啟該專案，請代理執行一次即可：
> 執行 `till-repo`，初始化這個儲存庫的 `AGENTS.md` 與驗證指令。

---

### Step 3 — 日常開發：只要呼喚魔法神燈 `/lamp`

農園整地完成後，日常開發只需一個動作——**像摩擦神燈一樣輸入 `/lamp <任何想做的事>`**。無論是模糊構想、零散修改、Bug 追查還是已定案的規劃，它都會自動梳理並一路跑到完成：
- **將零散想法整理成明確任務方案（Stage 1）**：用 1–3 句話重述真實目標（Goal），只把真正需要你拍板的設計決策透過宿主原生提問 UI（不支援時改為每回合 1 問）交給你確認，同時檢查 PR 拆分門檻（超過 `30` 個檔案或跨 `4` 個以上獨立模組），在動工前一次性確認一頁 **Execution Brief**。
- **與宿主指令及第三方技能無縫雙向協作**：
  - *引導使用宿主規劃指令*：遇到需求高度開放的大型架構難題時，`lamp` 會在入口一次性建議先透過宿主的深度訪談或規劃指令（`/grill-me`、`/plan`、Plan Mode 等）釐清方向。
  - *直接銜接已確認的計畫*：已經跑完 `/plan` 或討論完方案？直接交給 `lamp`——已拍板的決策會直接帶入並略過 Stage 1 重複確認，立即動工。
  - *按需呼叫第三方技能（`SKILL.md`）*：執行期間可按需探索並呼叫宿主已安裝的第三方技能（例如透過 `npx skills add` 安裝的技能）補足領域能力，同時全程守住 `agent-trunk` 的安全護欄、執行佐證（Execution Proof）與密封獨立稽核底線。
- **中途無需人工看守，自動跑完全程（Stage 2）**：持續回報 `[Progress k/N]` 進度，遵循 **No Mid-Run Human Bottleneck** 原則，自動完成主要驗證、**密封獨立稽核**並交付終審報告（**Judge Report**）。

---

### 部署路徑總覽（全部 10 款支援工具）

- **共用家目錄（`~/.agent-trunk/`，可用 `AGENT_TRUNK_HOME` 修改）**：
  - `config.json` —— 跨工具統一設定正本（`preset`［預設 `host-default`］、`lang`、`budgetProfile`［`economy` | `full`］、`backlogThreshold`、`backlogAutoTrigger`、`extraDirs`）
  - `model-map.md` —— 供跨廠商稽核與選用覆寫按需讀取的模型分配表（`host-default` 下不產生；升級重跑時自動清理舊版 `model-preset.md`）
  - `generated/rules/response-language.md` —— 僅於明確指定 `--lang en|ja` 時產生（切回 `auto` 時自動刪除）
  - `evolution/backlog.md` —— 由 `lamp` Judge Report 記錄的跨專案規則與檢查項目改進清單
- **全域 Git Hook（`~/.git-hooks/pre-commit`）**：透過 `gitleaks` 掃描暫存區機密外洩，同時藉由轉發機制相容並串接執行儲存庫本地的 `pre-commit` 以及 `pre-push`、`commit-msg`、Git LFS 等 24 種常見 Git Hook。

| `--target` / `-Target` | 工具名稱 | 全域規則部署路徑 | 全域技能部署路徑 | 整合 Hook 與附加功能 |
| --- | --- | --- | --- | --- |
| `antigravity` *（預設）* | Antigravity | `~/.gemini/config/rules/*.md` | `~/.gemini/config/skills/*`（支援 `--also-link-skills`） | `hooks.json`（`guard-shell`：危險指令 `deny`，其餘 `ask`） |
| `cursor` | Cursor | 剪貼簿 -> `Settings > Rules > User Rules` | `~/.cursor/skills/*` | `hooks.json`（`beforeShellExecution` + `stop-backlog`）+ `globalCursorIgnoreList` |
| `claude` | Claude Code | `~/.claude/CLAUDE.md`（託管區塊） | `~/.claude/skills/*` | `settings.json`（`PreToolUse` [`Bash`] + `Stop` [`stop-backlog`]） |
| `codex` | OpenAI Codex CLI | `~/.codex/AGENTS.md`（託管區塊） | `~/.codex/skills/*` | 宣告式定義（`targets.tsv`） |
| `opencode` | OpenCode | `${XDG_CONFIG_HOME:-~/.config}/opencode/AGENTS.md` | `${XDG_CONFIG_HOME:-~/.config}/opencode/skills/*` | 宣告式定義（`targets.tsv`） |
| `copilot` | GitHub Copilot CLI | `~/.copilot/copilot-instructions.md` | `~/.copilot/skills/*` | 宣告式定義（`targets.tsv`） |
| `gemini` | Gemini CLI | `~/.gemini/GEMINI.md` | `~/.gemini/skills/*` | 宣告式定義（`targets.tsv`） |
| `qwen` | Qwen Code | `~/.qwen/QWEN.md` | `~/.qwen/skills/*` | 宣告式定義（`targets.tsv`） |
| `kimi` | Kimi Code CLI | `~/.kimi-code/AGENTS.md` | `~/.kimi-code/skills/*` | 宣告式定義（`targets.tsv`） |
| `kiro` | Kiro | `~/.kiro/steering/AGENTS.md` | `~/.kiro/skills/*` | 宣告式定義（`targets.tsv`） |

> **各工具互通與雲端環境自動初始化**：DeepSeek 依官方指引透過 `claude`、`codex` 或 `opencode` 目標串接即可直接使用。全部 10 款工具的原生提問工具、UI 指令雙向協作（`/plan`、`/grill-me` 等）以及雲端沙盒自動初始化（涵蓋 Antigravity Cloud、Cursor Cloud、Claude Code on the Web 與 Codex Cloud 的 `bash .agents/install.sh`），詳見 **[`docs/host-interop.md`](./docs/host-interop.md)**。

### 環境差異與日常更新須知
- **與既有設定及第三方技能安全共存**：每個目標工具僅透過 `.agent-trunk-manifest.json` 追蹤自己託管的項目；單檔合併類工具（如 `CLAUDE.md` 等）也只在 `<!-- BEGIN/END agent-trunk managed rules -->` 區塊內更新，更新前會自動備份為 `.bak`，若偵測到標記損毀則立即中止（fail-closed），絕不動到你手寫的規則或透過 `npx skills add` 安裝的第三方技能。
- **`git pull` 後的同步時機**：
  - **Unix（`install.sh`）**：全部 10 款工具的技能目錄與 `antigravity` 規則（`rules_mode=dir`）皆使用逐項符號連結，修改既有技能檔案（及 `antigravity` 規則）後 `git pull` 即刻生效；但 8 款 **`managed-file` 工具**（`claude`、`codex`、`opencode`、`copilot`、`gemini`、`qwen`、`kimi`、`kiro`）會將規則正文合併寫入託管區塊，**`cursor`** 則須透過剪貼簿貼上——因此只要 `rules/*.md` 或 `catalog.tsv` 有異動，或有新增/移除規則與技能，請重新執行 `install.sh`。
  - **Windows（`install.ps1`）**：因部分工具在掃描技能時會略過 NTFS Junction，腳本改以附帶 SHA-256 驗證的實體目錄複本同步（並自動遷移舊版 Junction），因此每次 `git pull` 後請重新執行 `install.ps1`。
  - **重跑時的設定沿用與 `--extra-dir` / `--target` 注意事項**：重新執行安裝腳本時，會自動沿用 `~/.agent-trunk/config.json` 中已儲存的常規設定（`preset`、`lang`、`budgetProfile`、`backlogThreshold`、`backlogAutoTrigger`），但 `--target` / `-Target` 與 `--extra-dir` / `-ExtraDir` 僅對當次執行生效。若未設定環境變數 `AGENT_TRUNK_EXTRA_DIR` 且重跑時省略了 `--extra-dir`，腳本會依設計退回純公開基底並自動清理先前的個人覆寫項目——建議在 Shell 設定檔匯出 `AGENT_TRUNK_EXTRA_DIR`，或重跑時傳入相同的 `--extra-dir` / `-ExtraDir`。
- **Cursor User Rules**：執行 `install` 時，腳本會自動將移除 YAML 標頭元資訊（frontmatter）後的 `principles.md` 與 `roots.md` 正文複製到剪貼簿；首次安裝及上述規則異動後，貼進 **Cursor Settings > Rules > User Rules** 即可。
- **同時使用 Husky / Python `pre-commit` 的使用者**：若儲存庫本地設有 `core.hooksPath`（如 Husky），本地設定會優先於全域 Git Hook；此外，Python `pre-commit` 偵測到全域 `core.hooksPath` 時也會拒絕執行 `pre-commit install`。這類機器建議安裝時傳入 `--skip-git-hook` / `-SkipGitHook`，並改於各專案的 `.pre-commit-config.yaml` 中設定 `gitleaks`。

---

## 4 大核心技能與運作原理

### 橫跨 3 個生命週期階段的 4 個農園技能

各項詳細規則與契約分別維護在對應的權威文件（SSOT）中：[`principles.md`](./templates/generic/rules/principles.md)、[`model-routing.md`](./templates/generic/rules/model-routing.md)、[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md) 與 [`AUDIT.md`](./AUDIT.md)。

| 農園階段 | 技能 | 核心職責與協作邊界 |
| --- | --- | --- |
| **Before · 翻土整地（`0 -> 1`）** | [`till-repo`](./templates/generic/skills/till-repo/SKILL.md) | 專案級首次初始化：分析技術堆疊與目錄邊界，實際執行並確認驗證指令可用後，填入 `AGENTS.md`（40 行以內，含 `Fast Path` 與 `Audit Scope`）及 `.agents/rules/*.md`，建立最基礎的零 Token 靜態檢查。 |
| **During · 呼喚神燈（`In-PR`）** | [`lamp`](./templates/generic/skills/lamp/SKILL.md) *（三明治交付入口）* | 承接隨口提出的構想或宿主 `/plan` 方案，在入口確認含 `Todo (N items)` 與 PR 拆分門檻的 **Execution Brief**；進入 Stage 2 後持續輸出 **Progress Heartbeat**（`[Progress k/N]`），將實作與模型路由交給宿主原生 Orchestrator，守住 `roots.md` 與原始執行佐證（Execution Proof），在同一 PR 內補齊防回歸測試/檢查並完成**共享板外的密封獨立稽核**（可跨專案重複利用的改進建議記進 `~/.agent-trunk/evolution/backlog.md`）。 |
| **After · 扎根壯幹（`1 -> N`）** | [`evolve-trunk`](./templates/generic/skills/evolve-trunk/SKILL.md), [`grow-roots`](./templates/generic/skills/grow-roots/SKILL.md) | 複利式農園養護：`evolve-trunk` 把累積在 `evolution/backlog.md` 的待辦項目與稽核教訓轉化為零 Token 確定性檢查，並修剪過時規則；`grow-roots` 從你的真實程式碼萃取工程判斷準則，持續沉澱更新 `roots.md`。 |

### 三明治執行流程：入口需求對齊 -> 宿主原生實作 -> 出口密封稽核

1. **入口（`lamp` Stage 1）**：未規劃任務動工前一次性確認 Goal、`scope`、`check`、`Todo (N items)` 與 PR 拆分門檻（超過 `30` 個檔案或 `>= 4` 個獨立模組）。
2. **中間（宿主原生實作）**：在主工作階段交由宿主原生模型或 Orchestrator（`host-default`）實作，遵守 `roots.md` 並執行 `AGENTS.md` 驗證保留原始 Execution Proof。
3. **出口（共享板外密封稽核）**：Tier 0 零子代理直接結案；Tier 1/2 在共享板外執行單回合 `AUDIT.md`（優先跨廠商；同廠商回退時 Tier 1 用 `light`/`flash`、Tier 2 用 `inherit`/`heavy`）並輸出 Judge Report。

### 四大核心機制

1. **入口對齊＋宿主原生調度委派**
   未規劃需求動工前必須透過 Stage 1 確認 Goal、`scope`、`check` 與 PR 拆分門檻（超過 `30` 個檔案或 `>= 4` 個獨立模組），避免第 2 個 PR 起跳過確認的盲目自信，並為宿主 Orchestrator 劃出清楚的「規劃 -> 執行」切換邊界；實作本身交由主工作階段與宿主原生能力，零自建 Swarm 調度開銷。
2. **零 Token 硬性護欄與同 PR 自動化收斂**
   - **Shell 硬性守衛（`guard-shell.{sh,ps1}`）**：直接攔截 `git push --force/-f`、`git reset --hard`、直接合併進 `main`/`master`、存取明文 `.env`（放行 `.env.example`）與儲存庫外的 `rm -rf` / `Remove-Item -Recurse -Force`；並在判定前自動辨識與剝離 `rtk` 包裝前綴（`rtk --tee`、`rtk proxy`、`rtk exec --` 等）。
   - **零 Token 待辦積壓 Hook（`stop-backlog.{sh,ps1}`）**：以純 POSIX `sh`/`awk` 或 PowerShell 7 統計 `evolution/backlog.md` 中 Markdown 程式碼區塊之外的 `## [YYYY-MM-DD]` 條目數，零 Token 消耗，達門檻（預設 `3` 筆）才提醒，並內建防無窮迴圈保護。
   - **同 PR 防回歸原則**：凡驗證或稽核揪出的缺陷，皆須在同一 PR 內透過型別約束、回歸測試或靜態檢查徹底封堵，而非只在提示詞裡越寫越長地加「注意事項」。
3. **密封獨立稽核（`AUDIT.md` —— 上下文隔離 + 資訊最小化）**
   - 依據 [`model-routing.md`](./templates/generic/rules/model-routing.md) 中的真實風險分級執行：通過自動化驗證的純文件/微小修改走 `Tier 0 — skip` 直接略過；一般異動走 `Tier 1 — budget audit`；涉及安全/驗證/機密、計費、破壞性操作、Hook/守衛、破壞性介面變更、大規模執行期異動或重複失敗的變更，一律進入 `Tier 2 — final gate`。
   - **硬性隔離要求**：於全新且獨立的工作階段（非分支延續）執行，嚴格位於宿主 `/swarm` 共享訊息板之外，徹底隔絕實作對話紀錄與 `~/.agent-trunk/state/`，僅提供 `AUDIT.md`、`git diff HEAD`（先執行 `git add -N .`）與未刪改的執行佐證（Execution Proof）。無缺陷時只輸出單行 `LGTM`，有缺陷時只輸出 `[path:line] 缺陷與觸發情境 | Proof: <1行重現條件>`。
   - **依環境能力自動適配，全程零人工等待**：在具備原生跨廠商子代理或 **ACP（Agent Client Protocol）** 的工具上，自動優先採用 **Cross-Vendor Sealed**；於單一廠商或雲端環境則自動以 **Same-Vendor Sealed**（Tier 1 用 `light`/`flash`，Tier 2 用 `inherit`/`heavy`）跑完全程，不依賴 CLI 管線拼湊或人工複製貼上。
4. **只在頭尾引入人工決策（`No Mid-Run Human Bottleneck`）**
   人工介入嚴格限定於**入口**（確認 Stage 1 執行方案與 PR 拆分）與**出口**（審閱 Judge Report 與核准 PR）。當反覆卡關（累計嘗試 `attempts >= 5`）或遇到無法自行解除的阻塞時，會將目前狀態非同步寫入 `STATE.md` 並乾淨暫停。

---

## 個人設定覆寫層（`--extra-dir` / `-ExtraDir`）：疊加私有規則與技能

讓公開的 `agent-trunk` 儲存庫始終保持乾淨，同時從獨立的私有目錄（例如 `agent-trunk-private/`）疊加個人規則、專屬 `roots.md`、自訂預設與私有技能。合併遵循**後者優先（last-wins）**順序（`templates/generic/` -> 第 1 個 `--extra-dir` -> 第 2 個 `--extra-dir` ...）。

```text
公開主幹 (templates/generic/)              個人覆寫層 (--extra-dir, 後者優先)          部署至目標工具 (~/.<host>/)
├── rules/principles.md        ─────────►  (原樣繼承)                          ─────►  rules/principles.md           [繼承]
├── rules/model-routing.md     ─────────►  (原樣繼承)                          ─────►  rules/model-routing.md        [繼承]
├── rules/roots.md (初始範本)  ────✕────►  rules/roots.md (從你的真實程式萃取)   ─────►  rules/roots.md                [同名覆寫]
│                                          rules/personal-preferences.md       ─────►  rules/personal-preferences.md [新增]
├── skills/ (4 個公開技能)     ─────────►  skills/product-gtm/ (heavy 級距)    ─────►  skills/{4 個公開 + 私有}      [新增]
│                                          skills/youtube-research/ (light)    ─────►  skills/youtube-research/      [新增]
├── presets/catalog.tsv        ─────────►  presets/<name>.md (選用對照覆寫)    ─────►  ~/.agent-trunk/model-map.md   [同名覆寫]
└── AGENTS.md / AUDIT.md       ─────────►  templates/{AGENTS,AUDIT}.md (選用)  ─────►  供 setup --extra-dir 使用     [同名覆寫]
                                           docs/roadmap.md                     ──✕──►  (不同步，保持私密)            [私密隔離]
```

### 常見實戰用法
1. **集中統一回覆語言（`--lang auto` + 個人規則）**：安裝器維持 `--lang auto`（不額外產生 `response-language.md`），只在 `<extra-dir>/rules/personal-preferences.md` 中統一宣告一次慣用回覆語言。
2. **隔離個人工具鏈習慣**：將個人開發習慣（如 Python 專案一律透過 `uv run` 執行：`uv run pytest`、`uv run --with <pkg> ...`）留在私有覆寫層，在所有專案生效的同時，也不會強加給公開儲存庫的其他貢獻者。
3. **個人準則自動分流寫入**：只要 `~/.agent-trunk/config.json` 記有 `extraDirs`，執行 `grow-roots` 或 `evolve-trunk` 時就會自動把萃取出的個人準則與私有規則寫回 `<extra-dir>/`，不會誤提交到公開儲存庫。
4. **平滑應對模型更迭的私有技能**：在私有技能中也不要寫死具體模型名稱，而是依 [`model-routing.md`](./templates/generic/rules/model-routing.md) 中的抽象強度級距（如深度策略/產品評審用 `heavy`，逐字稿/資料蒐集用 `light`）來指定，模型換代時無需改寫技能。
5. **專案範本安全隔離**：`setup.sh` / `setup.ps1` 只會從 `<extra-dir>/templates/{AGENTS.md,AUDIT.md}` 讀取覆寫範本，私有儲存庫根目錄本身的 `AGENTS.md` 絕不會誤分發到其他專案。

---

## 按需模型對照表（`catalog.tsv` —— 7 套內建預設）與 CLI 參數參考

預設情況下，`install.{sh,ps1}` 會將 `preset` 設為 `"host-default"`，**不產生**任何具體模型設定檔，日常直接沿用宿主工具目前所選模型。只有當你傳入 `--preset <name>` / `-Preset <name>`（或在安裝精靈第 3 步選 `2`）時，腳本才會依據 [`templates/generic/presets/catalog.tsv`](./templates/generic/presets/catalog.tsv)（共 12 款模型、**7 套內建預設**：4 套單一廠商 + 3 套跨廠商）依固定規則產生 `~/.agent-trunk/model-map.md`（支援以 `<extra-dir>/presets/<name>.md` 後者優先覆寫；若指定的覆寫檔不存在或殘留舊版預設 ID，會發出警告並安全退回 `host-default`）。

| 預設（`--preset`） | 分類與主力廠商 | 參考定價（USD / 每百萬輸入 / 輸出 Token） | Commander | Investigator | Implementer | Auditor（內部） | Consistency | 跨廠商密封稽核（Tier 1 / Tier 2） |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **`host-default`** *（預設）* | 宿主目前模型（零綁定） | 依宿主方案 | 宿主模型（`inherit`） | `flash` / `light` | 宿主模型（`inherit`） | 宿主模型（`inherit`） | 宿主模型（`inherit`） | 宿主支援的其他廠商，或 Same-Vendor Sealed |
| `google` | 單一廠商（`Google`） | `$1.5-$4 / $7.5-$20` | Gemini 4 Carbon | Gemini 4 Hydrogen | Gemini 4 Carbon / Gemini 4 Neon | Gemini 4 Neon | Gemini 4 Carbon | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `anthropic` | 單一廠商（`Anthropic`） | `$0.1-$4 / $0.5-$20` | Claude Opus 5.5 | Claude Haiku 5.5 | Claude Sonnet 5.5 | Claude Opus 5.5 | Claude Opus 5.5 | Gemini 4 Neon / Gemini 4 Carbon |
| `openai` | 單一廠商（`OpenAI`） | `$0.1-$8 / $0.5-$40` | GPT-6.2 Astra | GPT-6 Luna | GPT-6.2 Sol | GPT-6.2 Astra | GPT-6.2 Astra | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `xai` | 單一廠商（`xAI`） | `$2 / $6` | Grok 4.7 | Grok 4.7（`low`） | Grok 4.7（`med->high`） | Grok 4.7 | Grok 4.7 | Claude Sonnet 5.5 / Claude Opus 5.5 |
| `strong` | 跨廠商強力檔（`Google & Anthropic`） | `$1.5-$4 / $7.5-$20` | Claude Opus 5.5 | Gemini 4 Hydrogen | Gemini 4 Carbon | Claude Opus 5.5 | Gemini 4 Carbon | GPT-6.2 Sol / GPT-6.2 Astra |
| `balanced` | 跨廠商均衡檔（`Google & Anthropic`） | `$1.5-$3 / $7.5-$15` | Gemini 4 Neon | Gemini 4 Hydrogen | Claude Sonnet 5.5 | Gemini 4 Neon | Claude Sonnet 5.5 | GPT-6.2 Sol / GPT-6.2 Astra |
| `light` | 跨廠商輕量檔（`Google & Anthropic`） | `$0.1-$2 / $0.5-$10` | Claude Sonnet 5.5 | Gemini 4 Hydrogen | Gemini 4 Hydrogen | Claude Haiku 5.5 | Claude Sonnet 5.5 | GPT-6.1 Terra / GPT-6.2 Sol |

### 常用安裝參數與環境變數（`install.sh` / `install.ps1`）

會持久保存的常規設定（`preset`、`lang`、`budgetProfile`、`backlogThreshold`、`backlogAutoTrigger`）依下列優先順序生效：**CLI 參數 -> `AGENT_TRUNK_*` 環境變數 -> `~/.agent-trunk/config.json` 已儲存的值 -> 預設值**。目標工具（`--target`）與個人覆寫層（`--extra-dir` -> `AGENT_TRUNK_EXTRA_DIR` -> 無）則於每次執行時單獨判定，不會持久保存。

| Bash 參數 | PowerShell 7 參數 | 對應環境變數 | 預設值與用途 |
| --- | --- | --- | --- |
| `--target <id[,id]\|all>` | `-Target <id[,id]\|all>` | — | 每次執行單獨指定：互動式終端機省略時開啟 3 步驟精靈；非互動 / `--no-prompt` 預設 `antigravity` |
| `--preset <name>` | `-Preset <name>` | `AGENT_TRUNK_PRESET` | `host-default`（可選 `google`、`anthropic`、`openai`、`xai`、`strong`、`balanced`、`light` 或 `<extra>/presets/<name>.md`） |
| `--lang <auto\|en\|ja>` | `-Lang <auto\|en\|ja>` | — | `auto`（指定 `en`/`ja` 時產生 `response-language.md`；切回 `auto` 自動刪除） |
| `--budget-profile <economy\|full>` | `-BudgetProfile <economy\|full>` | `AGENT_TRUNK_BUDGET_PROFILE` | `economy`（保留至後續預設清理前的相容參數；目前規則統一採用合併單回合密封稽核與 R2+ Delta Re-check） |
| `--extra-dir <dir>` | `-ExtraDir "<d1>;<d2>"` | `AGENT_TRUNK_EXTRA_DIR` | 每次執行單獨指定（POSIX 以 `:` 分隔，Windows 以 `;` 分隔）；後者優先覆寫（兩者皆省略則退回純公開基底並清理覆寫層項目） |
| `--backlog-threshold <N>` | `-BacklogThreshold <N>` | `AGENT_TRUNK_BACKLOG_THRESHOLD` | `3`（`evolution/backlog.md` 中未處理項目數達 `N` 筆時觸發 `Stop` Hook 提醒，`>= 1`） |
| `--backlog-auto-trigger <notify\|evolve>` | `-BacklogAutoTrigger <notify\|evolve>` | `AGENT_TRUNK_BACKLOG_AUTO_TRIGGER` | `notify`（零 Token 提醒；設為 `evolve` 可手動開啟後續演進流程自動觸發） |
| `--also-link-skills <dir>` | `-AlsoLinkSkills <dir>` | — | 將技能額外建立符號連結（或複本）至指定目錄（如 `~/.agents/skills`） |
| `--skip-shell-guard` / `--skip-git-hook` / `--force-git-hook` | `-SkipShellGuard` / `-SkipGitHook` / `-ForceGitHook` | — | 略過 Shell 守衛或全域 Gitleaks Hook，或備份並置換既有自訂 Git Hook |
| `--detail` / `--no-prompt` | `-Detail` / `-NoPrompt` | `AGENT_TRUNK_HOME` | 分別用於：印出每個檔案的部署路徑；跳過互動提示；自訂 `~/.agent-trunk` 目錄路徑 |

---

## 儲存庫目錄結構與貢獻者驗證指令

```text
agent-trunk/
├── AGENTS.md / AUDIT.md              # 專案地圖（40 行以內）與密封獨立稽核提示詞（英文 SSOT）
├── install.sh / install.ps1          # Step 1 統一全域安裝器（Bash & PowerShell 7）
├── setup.sh / setup.ps1              # Step 2a 專案級範本初始化腳本（AGENTS.md & AUDIT.md）
├── .agents/                          # installer-invariants.md + 雲端環境自動初始化（.agents/install.sh）
├── docs/
│   ├── assets/
│   │   └── hero.png                  # 頂部橫幅插圖：手鏟、農園主幹與魔法神燈、重型怪手
│   ├── benchmarks/                   # Track A 4-PR 與 Sequence v2 3 模型 N=3 實測基準報告
│   └── host-interop.md               # 10 款工具能力對照表與雲端環境初始化參考
├── scripts/
│   ├── check-drift.sh                # 零 Token PR 漂移與一致性檢查腳本
│   ├── lib/                          # Bash/PS7 共用核心（common.{sh,ps1}）與 SHA-256 校驗清單 *-release.json
│   └── targets/                      # 宣告式 targets.tsv 目錄 + antigravity/cursor/claude 輕量化後置 Hook
├── templates/
│   ├── generic/                      # 共用英文 SSOT：AGENTS.md、AUDIT.md、presets/catalog.tsv、rules/、skills/、hooks/
│   └── {cursor,claude}/hooks/        # 僅含各工具專屬的輕量化 Hook 轉接層（零重複規則或技能）
└── tests/                            # 隔離執行的 BATS（run_bash.sh）與 Pester v5（run_pwsh.ps1）自動測試套件
```

修改腳本、規則、技能或文件時，請依 [`AGENTS.md`](./AGENTS.md) 執行主要驗證指令：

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
