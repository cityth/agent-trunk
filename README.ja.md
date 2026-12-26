# agent-trunk

[English](./README.md) | 日本語 | [简体中文](./README.zh-CN.md) | [繁體中文](./README.zh-TW.md)

乱立する **AI コーディング IDE / ADE / CLI**（`antigravity`, `cursor`, `claude`, `codex`, `opencode`, `copilot`, `gemini`, `qwen`, `kimi`, `kiro`）を 1 本の「**幹（Trunk）**」で束ねる、**省トークン・モデル非依存の農園管理型ハーネス**です。

**「トマトの苗を植えるのに重機は持ち出さない」**——**入口（`/lamp` の要件合意・PR 分割）** と **出口（決定論的検証＋ボード外の封印独立監査）** だけを薄く締め、実装のモデル切替や並列処理はホスト標準の Orchestrator 等に委ね、踏んだ不具合は 0 トークンの物理ガード（根）へ落として育てる「**農園管理**」体験を提供します。個人設定は `--extra-dir` からフォークなしで重ね掛けできます。

![agent-trunk — 乱立する IDE / ADE / CLI を束ねる 1 本の農園の幹](./docs/assets/hero.png)

---

## なぜ `agent-trunk` を作ったのか（狙いと設計思想）

1. **乱立する IDE / ADE / CLI を束ねる「1 本の幹」＋ フォーク不要の個人オーバーレイ**
   ツールごとにバラバラな設定ファイル・スキル・フック（`~/.gemini/config/`, `~/.cursor/`, `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` 等）を、[`scripts/targets/targets.tsv`](./scripts/targets/targets.tsv) から共通資産（`templates/generic/`）で統一配布します。個人の好みや専用ルールは `--extra-dir` からフォークなしに重ねられます。
2. **魔法のランプ `/lamp` — 入口は深く対話、実行中は人待ちゼロで完走**
   細かい手順を覚える必要はありません。`/lamp <やりたいこと>` は設計が重いタスクでベンダー非依存の **Auto Deep Interview** を自動反復し、**Execution Topology**（単一実行 vs ホスト並列）や任意の **Polar Star** 照合まで含めた 1 枚の **Execution Brief** に整理。各ホスト標準の `/plan`・`/grill-me`・Plan Mode や対話型の外部スキル（`SKILL.md`）とも連携しながら、`[Progress k/N]` を出して検証・監査・Judge Report まで自動でやり切ります。
3. **使うほど楽になる「複利の農園管理」と省トークン設計**
   [Cloudflare *Code Mode*](https://blog.cloudflare.com/code-mode-mcp/) や [OpenAI *Harness engineering*](https://openai.com/index/harness-engineering/) の知見にならい、**前工程・開発中・開発後**の 3 段階を **4 つのコアスキル** に凝縮しました。初回は **`till-repo`** で土を耕し（任意で `.agents/rules/polar-star.md` を配置）、日常は **`lamp`** が「入口の Execution Brief（`Execution Topology` 判定含む）＋ 出口の封印独立監査」で挟み込みつつ、実装のモデル切替と必要なときの並列実行はホスト標準機能へ委譲（旧 v0.2 の自前 Swarm 状態機械を廃止）。開発後は踏んだ不具合・全体ドリフト・自分の設計基準（`roots.md`）を **`grow-roots` / `evolve-trunk`** で 0 トークンの柵・機械チェックへ落とし続けます。
4. **モデル非依存の「幹」＋ 迎合を断つ「封印独立監査」**
   変動の激しい具体モデル名は常駐ルールにもリポジトリ内にも一切書かず、日常は `host-default` と抽象バンド（`light` / `medium` / `heavy`）で運用します（別ベンダー監査を固定したい場合のみ `~/.agent-trunk/config.json` の `auditModel` 1 項目で指定）。また [`pstack`](https://github.com/backnotprop/pstack) や [Cloudflare の変更重要度ティア](https://blog.cloudflare.com/ai-code-review/) に学び、議論型の迎合バイアス（[arXiv:2509.23055](https://arxiv.org/abs/2509.23055), [arXiv:2604.02668](https://arxiv.org/abs/2604.02668)）を避ける **封印独立監査（[`AUDIT.md`](./AUDIT.md)）**（[arXiv:2605.00914](https://arxiv.org/abs/2605.00914)）を採用しています。

---

## トークン消費量をどう抑えているか（省トークン設計の内訳）

| 一般的なエージェント構成で起きるトークン浪費 | `agent-trunk` の削減アプローチ |
| --- | --- |
| **毎ターン課金される肥大化した常駐ルール** | 常駐ルールは 3 ファイル（`principles.md` 55 行以内、`model-routing.md` 55 行以内、`roots.md` 80 行以内、各リポジトリ `AGENTS.md` 40 行以内）に CI で物理制限。対話仕様（[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)）・一貫性事前ゲート（[`consistency-audit.md`](./templates/generic/skills/lamp/references/consistency-audit.md)）・任意の `.agents/rules/polar-star.md`・全 4 スキルは**使う瞬間まで 0 トークン（遅延ロード）**。 |
| **日常作業での過剰なマルチエージェント並列**（`2〜4 倍` のトークン消費） | `lamp` は既定で親セッション単体＋ホスト標準の Orchestrator（`host-default`）で完走し（広域探索のみ `light`/`flash` を最大 1 体）、**Stage 1 の Auto Deep Interview で独立ワークストリームが確認された場合のみ `Execution Topology` でホスト標準の並列実行（`/swarm` 等）を解禁**します。過大な作業は入口の **PR Split Gate** で分割するか単一 PR＋ホスト並列で進めるかを選びます。 |
| **毎回フルコンテキストを舐める過剰な監査ループ** | 一次検証（0 failures）を通過した純ドキュメント・軽微変更・宣言済み `Audit-Exempt Paths` は `Tier 0` で **サブエージェント 0** のまま完了し、`AGENTS.md` の Fast Path でドキュメントのみの変更は重いテストスイートもスキップ。Tier 2 や Auto Deep Interview 実施・契約/ドキュメント変更時は、条件付きの **Gate 2a（`consistency-audit.md`）** で設計目的未達と周辺矛盾を先に潰してから Gate 2b の **ボード外封印独立監査**（`AUDIT.md`：別ベンダー優先、同一ベンダー時は Tier 1=`light`/`flash`・Tier 2=`heavy`（最上位モデルを明示固定））を 1 パス実行。局所修正後の R2+ は前回 `CONSISTENT` かつ Goal/契約/ドキュメント未変更なら Gate 2a をスキップし軽量 **Delta Re-check** で完結。 |
| **安全確認や長大なテストログによるコンテキスト圧迫** | 危険コマンド遮断（`guard-shell`）・秘密情報検査（`gitleaks`）・バックログ＆クラウド対応 Git first-parent 振り返り周期検知（`stop-backlog`）は **LLM を呼ばない 0 トークンスクリプト** で処理。さらに [`rtk`](https://github.com/rtk-ai/rtk)（`rtk --tee`）連携で生ログ証拠を残したまま標準出力トークンを圧縮。 |

### 実リポジトリ計測値：毎ターンの固定コンテキスト消費

| レイヤー | 対象ファイル数 | 合計行数 | 推定トークン（`chars / 4`） | 毎ターン課金 |
| --- | :---: | :---: | :---: | :---: |
| **常駐する幹＋プロジェクト地図**（`AGENTS.md`, `principles.md`, `model-routing.md`, `roots.md`） | 4 | 161 | **約 4,609** | 毎ターン |
| **オンデマンド分離層**（全 4 `SKILL.md`, `stage1-interop.md`, `consistency-audit.md`, `AUDIT.md`, `.agents/rules/installer-invariants.md`） | 8 | 585 | **約 19,818** | **使う瞬間まで 0** |
| **全ファイルを毎ターン常駐させた場合との比較** | 12 | 746 | 約 24,427 | **毎ターン約 81% 削減**（20 ターンで約 39.6 万 input tokens 節約） |

> **実アプリベンチマーク（Track A 4 連続 PR 対 `heavy` Swarm ＋ Track C Sequence v2：3 フロンティアモデル × `N = 3` = 計 54 PR）**：
> - **対 `heavy` 常駐マルチエージェント**（[`docs/benchmarks/chronological-4pr.md`](./docs/benchmarks/chronological-4pr.md)）：`heavy` が **PR 1 単体で `+1,656` 行・15 ファイル・21 分超未完** まで肥大化した一方、`agent-trunk` は **全 4 PR を 19 分 45 秒・合計 `+855` 行** で完走、PR 2（ドキュメント）は **`Fast Path`＋`Tier 0` で 60 秒・0 サブエージェント**、PR 3（認証）では **Tier 2 封印監査が生トークン漏洩をコミット前に実検出**。
> - **3 モデル横断 `N = 3` 手戻り＆実課金ベンチ**（[`docs/benchmarks/sequence-v2-cross-model.md`](./docs/benchmarks/sequence-v2-cross-model.md)）：曖昧な 3 ヶ月運用業務依頼に対し、**Claude Sonnet 5.5 / Claude Opus 5.5 / Gemini 4 Neon** の全 3 モデルで **手戻りを `3.0〜3.7 回 → 0 回`（27/27 PR 一発通過）**、**総書き込み KB を 53%〜69% 削減**。**Tier 2 封印監査の課金を含めても Sonnet で -11.5%（`$3.15 → $2.78`・3.0 倍高速）、Opus で -9.0%（`$8.48 → $7.72`）** と安く、さらに **`Sonnet 5.5 + agent-trunk`（`$2.78` / 193 秒）が `Opus 5.5 vanilla`（`$8.48` / 1,215 秒）をコスト 1/3・速度 6.3 倍で上回りました**。

---

## クイックスタート：2 段階導入ガイド

`agent-trunk` は **Step 1（マシンごとに初回 1 回）** と **Step 2（リポジトリごとに初回 1 回）** の 2 段階で導入します。共通原則とスキルはグローバルに一元管理し、各リポジトリには検証済みの薄い地図（40 行以内）だけを置きます。

### 事前準備
- **クローン先を固定パス（例：`~/agent-trunk`）に保持してください**：macOS / Linux / WSL では `install.sh` がこのディレクトリへのエントリ単位シンボリックリンクを作成します。
- **Windows 環境では PowerShell 7（`pwsh`）が必須**です。
- **任意の外部バイナリ**（自動インストールは行わず、未導入でもエラーなく動作します）：
  - [`gitleaks`](https://github.com/gitleaks/gitleaks)（`brew install gitleaks` / `winget install Gitleaks.Gitleaks`）— グローバル `pre-commit` フックでの秘密情報スキャンを有効化。
  - [`rtk`](https://github.com/rtk-ai/rtk)（`brew install rtk` / `winget install rtk-ai.rtk`）— `rtk --tee` でコマンド出力トークンを削減しつつ、シェル物理ガードとも自動連携。

---

### Step 1 — マシン全体へのグローバル導入（端末ごとに 1 回：`install.sh` / `install.ps1`）

共通ホーム（`~/.agent-trunk/`）、モデル非依存の常駐ルール、共通 4 スキル、シェル物理ガード、0 トークン `Stop` バックログフック、Gitleaks グローバル `pre-commit` フックを一括導入します。

**macOS / Linux / WSL**
```bash
git clone https://github.com/cityth/agent-trunk.git ~/agent-trunk
cd ~/agent-trunk

# 2 ステップ対話ウィザードを起動（導入済みホストを自動検出）
./install.sh

# ターゲットや個人オーバーレイを直接指定する場合
./install.sh --target claude,cursor,codex
./install.sh --target all --extra-dir ~/agent-trunk-private
```

**Windows（PowerShell 7）**
```powershell
git clone https://github.com/cityth/agent-trunk.git "$HOME\agent-trunk"
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1"

# 複数ターゲット＋個人オーバーレイを直接指定する場合
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\install.ps1" `
  -Target claude,cursor,codex -ExtraDir "$HOME\agent-trunk-private"
```

対話端末で `--target` / `-Target` を省略すると **2 ステップウィザード** が起動します：
1. **ターゲット選択**：全 10 ホストの 2 列グリッド（`[detected]`・`[synced]` バッジ付き。`d`＝検出済み一括、`a`＝全件、`1-3` 範囲指定、カンマ区切り対応）。
2. **応答言語** *（管理ルール対応ターゲット選択時）*：`auto`（既定：ユーザー／プロジェクト言語に追従）、`en`、`ja`。

完了時には **Setup Summary**（`Audit Model` 含む）、**Deployment Changes**（`+追加 / ~更新 / =維持 / -削除` の件数表示。個別パス表示は `--detail` / `-Detail`）、および **Next Steps** が表示されます。

---

### Step 2 — 各プロジェクトへの導入（リポジトリごとに 1 回：`setup` ＋ `till-repo`）

**「エージェントを開く前に雛形ファイルを安全に置く処理（`setup`）」と「エージェントが実コードを調べて検証済みコマンドとルールを自動設定する処理（`till-repo`）」** の 2 段で完了します。

| サブステップ | 手段 | 役割と挙動 |
| --- | --- | --- |
| **2a. 雛形を置く** | `setup.sh` / `setup.ps1` | 対象リポジトリ直下に [`AGENTS.md`](./templates/generic/AGENTS.md)（40 行以内の地図テンプレート）と [`AUDIT.md`](./AUDIT.md)（封印独立監査プロンプト）を配置します。同一内容はスキップし、既存ファイルと差分がある場合は `[b] バックアップして配置 / [o] 上書き / [s] スキップ` を確認します（非対話時は自動バックアップ）。 |
| **2b. 自動解析・初期設定** | `till-repo` スキル | エージェントが lockfile・設定・ディレクトリ境界を調査し、**実際に実行して通過を確認した** `typecheck` / `lint` / `test` / `build` コマンドだけを `AGENTS.md`（40 行以内）へ記入し、必要に応じて `.agents/rules/*.md`（任意で 1 ページの羅針盤 `.agents/rules/polar-star.md` やクラウド向けオプトイン `.agents/evolution/backlog.md` の提案を含む）と最小限の静的チェックを整えます（コードから分からない暗黙ルールのみ 1 ターン 1 問で確認）。 |

**macOS / Linux / WSL**
```bash
~/agent-trunk/setup.sh /path/to/your-project
# 任意: <extra-dir>/templates/ の AGENTS.md / AUDIT.md で上書きする場合
~/agent-trunk/setup.sh --extra-dir ~/agent-trunk-private /path/to/your-project
```

**Windows（PowerShell 7）**
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File "$HOME\agent-trunk\setup.ps1" C:\path\to\your-project
```

配置後、対象の IDE / CLI でリポジトリを開き、エージェントに一度だけ依頼します：
> `till-repo` を実行して、このリポジトリの `AGENTS.md` と検証コマンドを初期設定して。

---

### Step 3 — 日々の開発は魔法のランプ `/lamp` をこするだけ

農園を耕し終えたら、あとは**魔法のランプをこするように `/lamp <やりたいこと>` と投げるだけ**。ふわっとした思いつき・雑多な複数修正・バグ調査・設計済みプランまで、勝手に整理して最後までやり切ります：
- **雑多な依頼を 1 枚の実行契約へ整理（Stage 1）**：Goal を 1〜3 文で再記述し、軽微な確認は 1 ラウンド、設計が重い依頼や新ランタイム／サブシステム追加時はベンダー非依存の複数ターン **Auto Deep Interview** で分岐が収束するまで深掘りします（任意の `.agents/rules/polar-star.md` と照合し、方針・構成を広げるなら同 PR の更新計画も組み込み）。そのうえで **Execution Topology**（単一セッション vs ホスト並列）と **PR Split Gate**（テーマ混在は分割、`> 30` 意味ファイル / `>= 4` 領域は「分割 / 単一 PR＋ホスト並列 / 単一 PR」を選択）を判定し、**Execution Brief** を入口で一度だけ合意します。
- **他社・ホスト標準コマンドや外部スキルとの双方向回送（ルーティング）**：
  - *上流コマンドへの回送提案*：要件が大きく未整理な場合、入口で任意のホスト深掘り・計画コマンド（`/grill-me`, `/plan`, Plan Mode 等）を一度だけ案内できます（使わなくても Stage 1 内蔵の **Auto Deep Interview** でそのままベンダー非依存に深掘り可能）。
  - *承認済みプランの素通り引き継ぎ*：すでにホストの `/plan` や壁打ちで固めた計画を `lamp` に渡せば、決定事項をそのまま取り込み Stage 1 の再確認なしで即座に実装へ直行します。
  - *外部スキル（`SKILL.md`）への回送連携*：`npx skills add` 等で導入したサードパーティ製スキルも実行中にオンデマンドで呼び出し（複数ターン対話型スキルは途中打ち切りせず収束まで完走）、安全ガード・Execution Proof・封印独立監査のレールの上で完走します。
- **途中の人待ちゼロで完走（Stage 2）**：合意済み **Execution Topology** に従って実装を進め、`[Progress k/N]` の進捗ハートビートを出しつつ **No Mid-Run Human Bottleneck** で一次検証 → **ボード外の封印独立監査** → **Judge Report**（`Stop` フック非対応／クラウド環境での振り返り周期リマインダー含む）まで自律実行します。

---

### 配置先マップ（全 10 ホスト一覧）

- **共通ホーム（`~/.agent-trunk/`、`AGENT_TRUNK_HOME` で変更可）**：
  - `config.json` — 全ターゲット共通の設定正本（`lang`, `auditModel`［既定 `""`＝ホスト自動・別ベンダー優先］, `backlogThreshold`, `backlogAutoTrigger`, 任意の `reviewCadence`［既定 `8`・`0` で無効］, `extraDirs`）
  - `generated/rules/response-language.md` — `--lang en|ja` 指定時のみ生成（`auto` で自動削除。v0.2 系の旧モデルファイルもアップグレード再実行時に自動掃除）
  - `evolution/backlog.md` — オプトイン配置済みの `<repo>/.agents/evolution/backlog.md` が無いリポジトリで `lamp` Judge Report の改善候補を記録する既定キュー（`.agents/evolution/backlog.md` があるリポジトリでは二重計上を避け、全候補をそちら単一へクラウド永続記録）
- **グローバル Git フック（`~/.git-hooks/pre-commit`）**：`gitleaks` でステージ済みの秘密情報を検査しつつ、リポジトリ固有の `pre-commit` や `pre-push`・`commit-msg`・Git LFS 等 24 種の安全な Git フックを転送シムで連鎖実行します。

| `--target` / `-Target` | ホスト | グローバルルール配置先 | グローバルスキル配置先 | フック配線・追加連携 |
| --- | --- | --- | --- | --- |
| `antigravity` *（既定）* | Antigravity | `~/.gemini/config/rules/*.md` | `~/.gemini/config/skills/*`（`--also-link-skills` 対応） | `hooks.json`（`guard-shell`：危険操作 `deny`、他は `ask`） |
| `cursor` | Cursor | クリップボード → `Settings > Rules > User Rules` | `~/.cursor/skills/*` | `hooks.json`（`beforeShellExecution` + `stop-backlog`）+ `globalCursorIgnoreList` |
| `claude` | Claude Code | `~/.claude/CLAUDE.md`（管理ブロック結合） | `~/.claude/skills/*` | `settings.json`（`PreToolUse` [`Bash`] + `Stop` [`stop-backlog`]） |
| `codex` | OpenAI Codex CLI | `~/.codex/AGENTS.md`（管理ブロック結合） | `~/.codex/skills/*` | 宣言的定義（`targets.tsv`） |
| `opencode` | OpenCode | `${XDG_CONFIG_HOME:-~/.config}/opencode/AGENTS.md` | `${XDG_CONFIG_HOME:-~/.config}/opencode/skills/*` | 宣言的定義（`targets.tsv`） |
| `copilot` | GitHub Copilot CLI | `~/.copilot/copilot-instructions.md` | `~/.copilot/skills/*` | 宣言的定義（`targets.tsv`） |
| `gemini` | Gemini CLI | `~/.gemini/GEMINI.md` | `~/.gemini/skills/*` | 宣言的定義（`targets.tsv`） |
| `qwen` | Qwen Code | `~/.qwen/QWEN.md` | `~/.qwen/skills/*` | 宣言的定義（`targets.tsv`） |
| `kimi` | Kimi Code CLI | `~/.kimi-code/AGENTS.md` | `~/.kimi-code/skills/*` | 宣言的定義（`targets.tsv`） |
| `kiro` | Kiro | `~/.kiro/steering/AGENTS.md` | `~/.kiro/skills/*` | 宣言的定義（`targets.tsv`） |

> **ホスト別コマンド回送対比＆マルチクラウド起動**：DeepSeek は公式案内のとおり `claude` / `codex` / `opencode` ターゲット経由でそのまま利用できます。全 10 ホストの質問ツール・UI スラッシュコマンド対比（`/plan`, `/grill-me` 等）・クラウド環境（Antigravity Cloud / Cursor Cloud / Claude Code on the Web / Codex Cloud）での `bash .agents/install.sh` 自動初期起動は **[`docs/host-interop.md`](./docs/host-interop.md)** を参照してください。

### 環境別の注意点・アップデート運用
- **既存設定・外部スキルとの安全な共存**：各ターゲットの `.agent-trunk-manifest.json` は管理エントリのみを追跡し、単一ファイル結合型（`CLAUDE.md` 等）も `<!-- BEGIN/END agent-trunk managed rules -->` ブロック内だけを `.bak` 退避＋破損マーカー時 fail-closed で更新するため、手書きの既存ルールや `npx skills add` 等の外部スキルを壊しません。
- **`git pull` 後の更新タイミング**：
  - **Unix（`install.sh`）**：全 10 ホストのスキルおよび `antigravity` のルール（`rules_mode=dir`）はエントリ単位シンボリックリンクのため、既存スキルファイル（および `antigravity` ルール）の編集は `git pull` で即反映されます。一方、8 つの **`managed-file` ホスト**（`claude`, `codex`, `opencode`, `copilot`, `gemini`, `qwen`, `kimi`, `kiro`）はルール本文を管理ブロックへ結合し、**`cursor`** はクリップボード経由で反映するため、**`rules/*.md` が更新された場合、およびルール／スキルが追加・削除された場合は `install.sh` を再実行**してください。
  - **Windows（`install.ps1`）**：スキル検出が NTFS Junction をスキップする仕様に対応し、SHA-256 ハッシュ追跡付きの実ディレクトリコピー（旧 Junction は自動移行）で同期するため、`git pull` 後は毎回 `install.ps1` を再実行してください。
  - **再実行時の保存値引き継ぎと `--extra-dir` / `--target` の注意**：再実行時は `~/.agent-trunk/config.json` の保存値（`lang`, `auditModel`, `backlogThreshold`, `backlogAutoTrigger`, `reviewCadence`）が自動維持されますが、`--target` / `-Target` と `--extra-dir` / `-ExtraDir` は実行ごとの指定です。`AGENT_TRUNK_EXTRA_DIR` 未設定のまま `--extra-dir` を省略して再実行すると、公開ベース単独へ戻り個人オーバーレイ分が自動 prune される設計のため、シェル設定で `AGENT_TRUNK_EXTRA_DIR` を設定するか再実行時も同じ `--extra-dir` / `-ExtraDir` を渡してください。
- **Cursor の User Rules**：`install` 実行時に `principles.md` と `roots.md` の本文がクリップボードへ自動コピーされるため、初回導入時および該当ルール更新時に **Cursor Settings > Rules > User Rules** へ貼り付けてください。
- **Husky / Python `pre-commit` 併用時**：リポジトリ独自の `core.hooksPath`（Husky 等）がある場合はローカル設定が優先され、また Python 製 `pre-commit` フレームワークはグローバル `core.hooksPath` 設定時に `pre-commit install` を拒否します。併用する端末では `--skip-git-hook` / `-SkipGitHook` を付け、各リポジトリの `.pre-commit-config.yaml` 側で `gitleaks` を設定してください。

---

## 4 つのスキルと作用機序（How It Works）

### 農園ライフサイクルの 4 スキル構成

詳細な仕様・契約はそれぞれの単一正本を参照してください：[`principles.md`](./templates/generic/rules/principles.md)、[`model-routing.md`](./templates/generic/rules/model-routing.md)、[`stage1-interop.md`](./templates/generic/skills/lamp/references/stage1-interop.md)、[`consistency-audit.md`](./templates/generic/skills/lamp/references/consistency-audit.md)、[`AUDIT.md`](./AUDIT.md)。

| 農園ステージ | スキル | 役割と受け渡し境界 |
| --- | --- | --- |
| **Before · 土を耕す（`0 -> 1`）** | [`till-repo`](./templates/generic/skills/till-repo/SKILL.md) | リポジトリごとの初回整備：技術スタック・境界を調べ、実走確認済みの `AGENTS.md`（40 行以内・`Fast Path` / `Audit Scope` 含む）・`.agents/rules/*.md`（任意で `.agents/rules/polar-star.md` 羅針盤）・最小の 0 トークンチェックを整える。 |
| **During · 魔法のランプをこする（`In-PR`）** | [`lamp`](./templates/generic/skills/lamp/SKILL.md) *（サンドイッチ型窓口）* | 雑多な願いやホスト `/plan` を受け、設計が重い依頼はベンダー非依存の **Auto Deep Interview** で深掘りして入口で **Execution Brief**（`Todo (N items)`・**Execution Topology**・任意 Polar Star 同期・PR 分割ゲート）を合意。Stage 2 では **Progress Heartbeat**（`[Progress k/N]`）を出しつつ実装・モデル切替および必要時の並列実行をホスト標準機能へ委譲し、`roots.md` 準拠・未加工 Execution Proof・同一 PR の回帰柵・条件付き **Gate 2a（`consistency-audit.md`）** → **Gate 2b ボード外の封印独立監査**まで完走する（改善候補はオプトイン `.agents/evolution/backlog.md` があればそちら単一へ、無ければ `~/.agent-trunk/evolution/backlog.md` へ記録し、クラウド対応の周期リマインダーも実行）。 |
| **After · 根を張り幹を育てる（`1 -> N`）** | [`evolve-trunk`](./templates/generic/skills/evolve-trunk/SKILL.md), [`grow-roots`](./templates/generic/skills/grow-roots/SKILL.md) | 複利の農園メンテナンス：`evolve-trunk` はグローバル＋オプトインリポの `evolution/backlog.md` を消化しつつ、リポ全体の Polar Star・アーキテクチャドリフト（ホットスポット・SSOT 分裂・引き算候補・未導入の `polar-star.md` / `.agents/evolution/backlog.md` への承認付き導入提案、必要時 read-only 封印監査 1 パス任意実行）と監査履歴を 0 トークン決定論チェックへ置き換え、`grow-roots` は実コードから設計判断基準を抽出し、`project`（`.agents/rules/roots.md`）→ `private`（`<extra-dir>/rules/roots.md`）の重力順・1 回承認ゲートで `roots.md` を育てる。 |

### サンドイッチ型実行フロー：入口の要件合意 → ホスト委譲実装 → 出口ゲート

1. **入口（`lamp` Stage 1）**：軽微な確認は 1 ラウンド、重い設計では反復 **Auto Deep Interview**（任意の `.agents/rules/polar-star.md` 照合含む）を行い、Goal・`scope`・`check`・`Todo (N items)`・**Execution Topology**（単一実行 vs ホスト並列）・PR 分割ゲート（テーマ混在は分割、`> 30` 意味ファイル / `>= 4` 領域は「分割 / 単一 PR＋ホスト並列 / 単一 PR」を選択）を一度だけ合意。
2. **中身（ホスト委譲実装）**：合意した **Execution Topology** に従い、既定は親セッション＋ホスト標準の Orchestrator（`host-default`）、Stage 1 で独立ワークストリームを確認したときのみホスト標準の並列実行（`/swarm` 等）へ委譲し、`roots.md` 準拠と `AGENTS.md` 検証（未加工 Execution Proof）を実行。
3. **出口（条件付き Gate 2a → ボード外 Gate 2b）**：Tier 0 はサブエージェント 0 で完了。Tier 2 や Auto Deep Interview 実施・契約/ドキュメント変更時は、まず条件付き **Gate 2a（`consistency-audit.md`）** で Stage 1 の `Goal`/設計達成とスコープ外一貫性を 2 箇所引用で検証してから、共有ボード外で **Gate 2b（`AUDIT.md`）**（別ベンダー優先、同一ベンダー時は Tier 1=`light`/`flash`・Tier 2=`heavy`（最上位モデルを明示固定））を 1 パス実行し、Judge Report とクラウド対応の振り返り周期確認を出力。

### 4 つの作用機序

1. **入口合意 ＋ ホスト側へのオーケストレーション／並列実行の統合委譲**
   未計画の作業では必ず Stage 1 で **Auto Deep Interview**（重い設計時）を経て Goal・`scope`・`check`・**Execution Topology**・PR 分割ゲート（テーマ混在は分割、`> 30` 意味ファイル / `>= 4` 領域は「分割 / 単一 PR＋ホスト並列 / 単一 PR」を選択）を合意してから着手します。これにより「2 PR 目以降の慢心」を防ぎつつ、ホスト Orchestrator の計画→実行の切替境界を明確にします。旧 v0.2 の自前 Swarm エンジンは廃止し、実装は既定で親セッション単体・並列が必要なときだけ Stage 1 合意後にホスト標準の並列機能へ統合委譲する設計です。
2. **0 トークン物理ガード ＆ 同一 PR での機械的解決**
   - **シェル物理ガード（`guard-shell.{sh,ps1}`）**：`git push --force/-f`、`git reset --hard`、`main`/`master` 直接マージ、平文 `.env` 操作（`.env.example` は許可）、リポジトリ外 `rm -rf` / `Remove-Item -Recurse -Force` を物理遮断します。`rtk` ラッパー呼び出し（`rtk --tee`, `rtk proxy`, `rtk exec --` 等）も評価前に正規化します。
   - **0 トークン Backlog ＆ クラウド対応 Git 周期 `Stop` フック（`stop-backlog.{sh,ps1}`）**：純 POSIX `sh`/`awk` および PowerShell 7 が LLM トークン消費ゼロで監視し、① `~/.agent-trunk/evolution/backlog.md` とオプトイン `<repo>/.agents/evolution/backlog.md` の合算件数が `backlogThreshold`（既定 `3` 件）に達したとき、**または** ② 前回のガバナンス／Polar Star 更新（`AGENTS.md`, `AUDIT.md`, `.agents/rules`）からの Git first-parent コミット数が `reviewCadence`（既定 `8`・`0` で無効）に達したときに通知します。エフェメラルなクラウド VM でも振り返りが確実に発火します（無限ループ防止ガード内蔵）。
   - **同一 PR 回帰チェック原則**：検証や監査で見つかった欠陥は、プロンプトの注意書きを増やすのではなく同一 PR 内で型・テスト・静的チェックへ落とし込みます。
3. **封印独立監査（`AUDIT.md` — 文脈独立性 ＋ 情報制限）**
   - [`model-routing.md`](./templates/generic/rules/model-routing.md) の実リスク重視ティア（機械検証済みの純ドキュメント・軽微修正は `Tier 0 — skip`、`Tier 1 — budget audit`、認証・秘密情報・課金・破壊的操作・フック/ガード・破壊的契約変更等は `Tier 2 — final gate`）に従って実行します。Criterion 1 では任意の Polar Star に対する無断逸脱・境界違反、および新ランタイム／サブシステム追加時の地図と `AGENTS.md` 検証コマンドの未同期も検出します。
   - **必須不変条件**：実装セッション・`~/.agent-trunk/state/`・ホスト `/swarm` の共有メッセージボードから完全に隔離された**新規・非フォークセッション**に、Stage 1 `Goal`・設計合意（Execution Brief）、`AUDIT.md`（および条件付き Gate 2a の `consistency-audit.md`）、`git diff HEAD`（事前に `git add -N .`）、未加工 Execution Proof のみを渡します。欠陥ゼロなら単一行 `LGTM`、欠陥があれば `[path:line] 欠陥と壊れるシナリオ | Proof: <1行再現条件>`（Gate 2a は `CONSISTENT` または 2 箇所引用）のみを返します。
   - **人待ちゼロの環境能力別バックエンド解決**：マルチベンダーサブエージェントや **ACP（Agent Client Protocol）** 等で他社モデルへシームレス接続できるホストでは **Cross-Vendor Sealed** を自動優先し、クラウドや単一ベンダー環境ではグレーな CLI パイプ渡しや手動コピペ待ちをせず **Same-Vendor Sealed**（Tier 1 は `light`/`flash`、Tier 2 は `heavy`（最上位モデルを明示固定））で自動完走します。
4. **人間判断の前後集約（`No Mid-Run Human Bottleneck`）**
   人間の介入は入口（Stage 1 Auto Deep Interview・実行契約・PR 分割ゲート）と出口（Judge Report・PR 承認）のみに限定し、反復詰まり（`attempts >= 5`）や解消不能なブロッカー時は `STATE.md` へ非同期停止パケットを出力して綺麗に停止します。

---

## Private Overlay（`--extra-dir` / `-ExtraDir`）：個人ルールによる上書き・追加

公開 `agent-trunk` を英語 SSOT のままクリーンに保ち、別ディレクトリ（例：`agent-trunk-private/`）から個人ルール・自分の `roots.md`・個人専用スキルを**後勝ち（last-wins）**で重ねられます（`templates/generic/` → `--extra-dir` 1 つ目 → 2 つ目…）。

```text
公開 Trunk (templates/generic/)            個人 Overlay (--extra-dir, 後勝ち合流)          ホストへの配備結果 (~/.<host>/)
├── rules/principles.md        ─────────►  (そのまま継承)                          ─────►  rules/principles.md           [基本継承]
├── rules/model-routing.md     ─────────►  (そのまま継承)                          ─────►  rules/model-routing.md        [基本継承]
├── rules/roots.md (初期雛形)  ────✕────►  rules/roots.md (実コードから抽出済み)   ─────►  rules/roots.md                [同名上書き]
│                                          rules/personal-preferences.md           ─────►  rules/personal-preferences.md [横並び追加]
├── skills/ (公開 4 スキル)    ─────────►  skills/product-gtm/ (heavy バンド指定)  ─────►  skills/{公開4種 + 個人スキル} [横並び追加]
│                                          skills/youtube-research/ (light バンド) ─────►  skills/youtube-research/      [横並び追加]
└── AGENTS.md / AUDIT.md       ─────────►  templates/{AGENTS,AUDIT}.md (任意)      ─────►  setup --extra-dir 時に適用    [同名上書き]
                                           docs/next-tasks-backlog.md              ──✕──►  (同期対象外・個人メモ保護)    [非公開隔離]
```

### 個人オーバーレイの実践パターン
1. **応答言語の単一正本化（`--lang auto` ＋ 個人ルール）**：インストーラ側は `--lang auto` のまま運用して重複する `response-language.md` を作らず、`<extra-dir>/rules/personal-preferences.md` 1 箇所で「常に日本語で応答」を管理する。
2. **個人ランタイム・ツール規約の徹底**：「Python は直接起動せず必ず `uv run`（`uv run pytest`, `uv run --with <pkg> ...`）を使う」といった個人の開発環境ルールを公開側から分離して全プロジェクトへ効かせる。
3. **個人向け更新の自動振り分け**：`~/.agent-trunk/config.json` に `extraDirs` が記録されていれば、`grow-roots` や `evolve-trunk` は個人向けの抽出結果を**自動的に `<extra-dir>/` 側へ書き戻す**ため、公開リポジトリに個人基準が誤混入しません。
4. **モデル世代交代に耐える個人専用スキル設計**：個人スキル側でも具体モデル名を直書きせず、[`model-routing.md`](./templates/generic/rules/model-routing.md) の抽象ティア（プロダクト壁打ちは `heavy`、字幕・調査収集は `light` 等）で指定することで、モデル更新時もそのまま追従させる。
5. **プロジェクト雛形上書きの境界保護**：`setup.sh` / `setup.ps1` は `<extra-dir>/templates/{AGENTS.md,AUDIT.md}` のみを参照するため、個人オーバーレイ自身のリポジトリ直下 `AGENTS.md` が他プロジェクトへ誤配布されることはありません。

---

## なぜコスト振り分け表・自前 Swarm を廃止したのか（v0.3–v0.6）と CLI リファレンス

v0.2 系にあった役割別のコスト振り分け表（モデルプリセットマトリクス）や自前マルチエージェント機構が消えるのは少し名残惜しいものの、**オーケストレーションと並列実行をホスト側へ統合委譲した方が、お金も時間もかからず綺麗になりました**：

- **ホスト標準の Orchestrator・並列機能へ統合する方が合理的**：最近の IDE / CLI は計画と実装のモデル切替や並列実行（`/swarm`, `/fleet` 等）を標準機能として持つようになりました。ハーネス側で自前 Swarm 状態機械や定価表を抱え込む代わりに、Stage 1 の **Auto Deep Interview** で **Execution Topology** を判定してホスト側へ任せ、出口の **封印独立監査** だけは共有ボード外で厳密に担保します。
- **実アプリベンチマークでも裏付け（`agent-trunk-bench` Suite 2・計 39 PR）**：入口の要件確認（Execution Brief）と出口の封印独立監査だけの薄いサンドイッチ構成でホストの Orchestrator へ委ねた結果、**9/9 PR 一発通過・手戻り 0 回・総時間 -39.6%（29.8 分）・テストコード量 -48.9%・親入力トークン -26.3%** を達成。複雑なモデル配役表で節約するより、手戻りをゼロにする方がトータル課金はずっと安上がりでした。
- **残すべき 1 点（`auditModel`）＋ v0.4–v0.6 の強化**：実装のモデル選択は `host-default` へ委ね、別ベンダー監査だけ `~/.agent-trunk/config.json` の `auditModel`（`--audit-model <model|auto>` / `-AuditModel <model|auto>` / `AGENT_TRUNK_AUDIT_MODEL`、既定 `""`＝別ベンダー優先 → 同一ベンダー階層フォールバック：Tier 1=`light`/`flash`・Tier 2=`heavy`（最上位モデルを明示固定））に一本化。さらに `v0.4`–`v0.6` でベンダー非依存の **Auto Deep Interview**・**Execution Topology**・任意の `.agents/rules/polar-star.md`・オプトイン `.agents/evolution/backlog.md`・クラウド対応 Git first-parent `reviewCadence`、そして `AUDIT.md` の直前で目的達成と周辺整合を検証する条件付き **Gate 2a（`consistency-audit.md`）**＋Stage 1 `Goal`/設計合意ハンドオフを追加しました。（※旧 v0.2 系の自前 Swarm・プリセット表構成は `v0.2.3` タグとしてアーカイブ保持しています。）

### 主要 CLI オプション ＆ 環境変数一覧（`install.sh` / `install.ps1`）

永続化される設定値（`lang`, `auditModel`, `backlogThreshold`, `backlogAutoTrigger`、および再実行時に自動保持される任意の `reviewCadence`）の優先順位は **CLI フラグ → `AGENT_TRUNK_*` 環境変数 → `~/.agent-trunk/config.json` 保存値 → 初回既定値** です。一方、導入先（`--target`）と個人オーバーレイ（`--extra-dir` → `AGENT_TRUNK_EXTRA_DIR` → 指定なし）は実行ごとに解決されます。

| Bash オプション | PowerShell 7 パラメータ | 環境変数フォールバック | 既定値と役割 |
| --- | --- | --- | --- |
| `--target <id[,id]\|all>` | `-Target <id[,id]\|all>` | — | 実行ごとに解決：TTY では 2 ステップ対話ウィザード起動、非対話 / `--no-prompt` 時は `antigravity` |
| `--lang <auto\|en\|ja>` | `-Lang <auto\|en\|ja>` | — | `auto`（`en`/`ja` 指定時は `response-language.md` を生成、`auto` で自動削除） |
| `--audit-model <model\|auto>` | `-AuditModel <model\|auto>` | `AGENT_TRUNK_AUDIT_MODEL` | `""`（`host-auto`：別ベンダー優先 → 同一ベンダー階層フォールバック。`auto` / `host-default` で自動選択へ戻す） |
| `--extra-dir <dir>` | `-ExtraDir "<d1>;<d2>"` | `AGENT_TRUNK_EXTRA_DIR` | 実行ごとに解決（POSIX は `:` 区切り、Windows は `;` 区切り）。後勝ち合流（両方省略時は公開ベース単独に戻りオーバーレイ分を prune） |
| `--backlog-threshold <N>` | `-BacklogThreshold <N>` | `AGENT_TRUNK_BACKLOG_THRESHOLD` | `3`（グローバル＋オプトインリポ内 `evolution/backlog.md` の合算未消化候補が `N` 件以上で `Stop` フック通知） |
| `--backlog-auto-trigger <notify\|evolve>` | `-BacklogAutoTrigger <notify\|evolve>` | `AGENT_TRUNK_BACKLOG_AUTO_TRIGGER` | `notify`（0 トークン通知。`evolve` は明示 opt-in の post-process 起動） |
| `stop-backlog --cadence <N>` | `stop-backlog -Cadence <N>` | `AGENT_TRUNK_REVIEW_CADENCE` | `8`（`0` で無効。前回の `AGENTS.md` / `AUDIT.md` / `.agents/rules` 更新からの Git first-parent コミット周期。`config.json` の `reviewCadence` は再実行時も保持） |
| `--also-link-skills <dir>` | `-AlsoLinkSkills <dir>` | — | 追加ディレクトリ（例：`~/.agents/skills`）へもスキルを同時展開 |
| `--skip-shell-guard` / `--skip-git-hook` / `--force-git-hook` | `-SkipShellGuard` / `-SkipGitHook` / `-ForceGitHook` | — | シェル物理ガードや Gitleaks フックのスキップ、または既存カスタム Git フックの退避置換 |
| `--detail` / `--no-prompt` | `-Detail` / `-NoPrompt` | `AGENT_TRUNK_HOME` | ファイル単位の配置パス詳細表示、非対話実行、`~/.agent-trunk` 保存先変更 |

---

## リポジトリ構成マップ ＆ 開発者向け検証コマンド

```text
agent-trunk/
├── AGENTS.md / AUDIT.md              # プロジェクト地図（40 行以内）＆ 封印独立監査プロンプト（英語 SSOT）
├── install.sh / install.ps1          # Step 1 統一グローバルインストーラ（Bash / PowerShell 7）
├── setup.sh / setup.ps1              # Step 2a プロジェクト初期配置スクリプト（AGENTS.md / AUDIT.md）
├── .agents/                          # installer-invariants.md ＋ マルチクラウド初期起動（.agents/install.sh）
├── docs/
│   ├── assets/
│   │   └── hero.png                  # トップイラスト：手スコップ・1 本の幹＆魔法のランプ・重機
│   ├── benchmarks/                   # Track A 4-PR ＆ Sequence v2 3 モデル N=3 実アプリベンチマーク報告
│   └── host-interop.md               # 全 10 ターゲット機能対比表＆クラウド起動リファレンス
├── scripts/
│   ├── check-drift.sh                # 0 トークン PR ドリフト・不変条件センサー
│   ├── lib/                          # Bash / PS7 共通コア（common.{sh,ps1}）＆ SHA-256 固定 *-release.json
│   └── targets/                      # 宣言的ターゲット定義 targets.tsv ＋ antigravity/cursor/claude 薄いポストフック
├── templates/
│   ├── generic/                      # 英語 SSOT 共通資産：AGENTS.md, AUDIT.md, rules/, skills/, hooks/
│   └── {cursor,claude}/hooks/        # プロバイダー固有の薄いフック変換アダプタのみ（ルール・スキルの重複なし）
└── tests/                            # 隔離実行 BATS（run_bash.sh）＆ Pester v5（run_pwsh.ps1）自動検証スイート
```

スクリプト・ルール・スキル・ドキュメントを変更する際の一次検証コマンド（[`AGENTS.md`](./AGENTS.md) 準拠）：

```bash
actionlint
gitleaks git --redact --no-banner . && gitleaks dir --redact --no-banner .
bash scripts/check-drift.sh
bash tests/run_bash.sh
pwsh -NoProfile -ExecutionPolicy Bypass -File ./tests/run_pwsh.ps1
```

---

## ライセンス

[MIT License](./LICENSE) のもとで公開しています。
