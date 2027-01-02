# Antigravity × Magpie Worker

> 面向 Antigravity（Gemini Neon / Helium）与本地 Magpie 多模型池的一体化多模型协同套件：整合 **无头双引擎调度器（`deepseek-worker`）**、**可见原生终端 MCP 插件（`plugins/magpie-subagent` v1.5.0）** 与 **功能地图实证验收技能（`skills/verify-map`）**，覆盖侦察、思路并排、分片施工、实跑证据与独立验收闭环。

## 一体化三大组件

| 组件 | 路径 | 职责 |
| --- | --- | --- |
| **无头多模型编排器（`deepseek-worker`）** | 根目录 (`SKILL.md`, `scripts/`, `references/`) | 默认 `agy.exe` + 备选 `opencode --pure` 双引擎调度；模板 A–K（含 `arena` 合成、`blast-radius`、`interrogate`、`comment-sicko`）与 `hygiene-playbook.md`（`grill`/`prove-it`/`tidy`/`checkup`/`unslop`/`reflect`）；内置 `guardrails.ps1`、`checkup.ps1` 与 `install-size-hook.ps1` |
| **可见原生窗口 MCP 插件（`magpie-subagent` v1.6.0）** | [plugins/magpie-subagent/](plugins/magpie-subagent/) | 默认优先启动 **`agy.exe`**（须配合 `magpie-settings.json`），缺失时显式回落 `opencode` / `claude` 并提示 `[cli-fallback-notice]`（**绝不静默下载 CLI**）；带 `.task.md` 契约头、5 段式 `.report.md`、`.done.json` 自动对账、`write_scopes` 重叠告警与一键 `install.ps1` |
| **功能地图与实证验收（`verify-map`）** | [skills/verify-map/](skills/verify-map/) | 为项目生成并保鲜 `.agents/skills/verify-<app>/` 功能地图（含 `Source entry points` 秒定位源码 + `Launch/Doctor/Drive/Evidence/Cleanup` 实跑闭环），并在新项目 `docs/PRD.md` 与 `/goal` 中默认纳入；内置 `magpie-subagent` 试点功能地图 |

## 这是什么？解决了什么问题？

**一句话解释**：我们在用 Antigravity（Gemini）开发项目时，这个工具让 **Gemini 当总指挥和质检员**，自动把写代码、读长文档、做前端、查安全漏洞等具体活计，按各自特长分给本地网关里的 **DeepSeek / Kimi / MiniMax / GLM / Qwen** 并行干完，最后由独立验收员核对改动与测试后交付。

| 以前用 AI 写代码的痛点 | 用上这套工作流后怎么解决 |
| --- | --- |
| **旗舰模型额度烧太快、成本高** | Gemini 只做规划、拆解与拍板，高频侦察/编码/单测下沉给国产高性价比模型（几美分一次） |
| **单一模型容易钻牛角尖、自查有盲区** | 支持一键**多模型-思路并排**并行出方案打擂，写完由不同模型与 Gemini Helium 交叉盲验 |
| **多模型插件加载慢、上下文动辄 ~3 万 Token** | 双引擎轻量化瘦身（默认 `agy.exe`，备选 `opencode --pure` 关无用 MCP），基础输入 Token 直降 **47%–77%**，告别并发崩溃 |
| **外部终端像黑盒、得人肉盯窗口传话** | 全程无头自动闭环，原生进度面板实时可见，大型项目支持 `/swarm` 共享留言板互通与独立副本隔离 |
| **怕子模型乱改文件、卡死或偷懒写「代码省略」** | 内置写范围白名单、硬超时自动杀进程树（`ExitCode=124`）、空返回与伪造截断注释自动告警 |

## 核心特性

- **双引擎架构**：`-Engine auto` 默认优先使用轻量 `agy.exe --settings magpie-settings.json`（Go 原生、零 OMO / 零 Bun 崩溃、原生 `thinkingLevel`）；`-Mode omo` / `-Visible` / `-Engine opencode` 自动回落 `opencode run --pure` 且默认关闭无用 MCP（需要时加 `-EnableMcp`）。
- **三层协作闭环**：主控决策层支持 **Gemini Neon**（旗舰架构）与 **Gemini Helium**（日常高性价比主力）按需热切换 → **Magpie 多模型池**（`scripts/dispatch.ps1` 调度执行）→ **Gemini Helium**（独立验收 `git diff`、`ScopeCheck` 与真实测试）。
- **多模型「思路并排」打擂**：复杂问题一键并行拉起异构模型（DeepSeek / Kimi / MiniMax / GLM）只读会诊出方案对比，避免单模型同源盲区。
- **渐进式披露防上下文膨胀**：主技能入口仅 **50 行**，任务模板与 `/swarm` 手册按需加载，拒绝控制面“治理税”。
- **进度透明 + `/swarm` 互通**：原生 `update_steps` 待办面板实时可见，大型项目通过 `/swarm` 留言板 `@` 协同与独立副本隔离。
- **自动派发阈值与按模型逐行进度**：<30 行 / 1–2 文件主控亲做；≥3 文件或 >50 行告知分工即自动派发并按模型逐行打勾；选型/疑难根因自动 2–3 路并排会诊；大项目主动建议启用 `/swarm`。
- **实测路由与工程级护栏**：基于 KCORES + Artificial Analysis 交叉对齐 6 档语义路由；内置黑名单拦截、模型精确存在性校验、双层超时看门狗、`WriteScopes` 边界检查、空返回拦截与占位截断注释扫描。

## 核心工作流

```mermaid
flowchart TD
    U["用户提出需求 / 问题"] --> N1["Gemini Neon (规划器): 拆解目标 + 更新 update_steps 待办面板"]

    subgraph W0["Wave 0: 摸底与思路并排 (-ReadOnly, 单批 2-4 路)"]
        N1 -->|"需要摸底 / 方案打擂"| R1["quick: deepseek-v4.1-flash (low) 高速 Agent 探索"]
        N1 -->|"长文档 / 考核标准拆解"| R2["longctx: kimi-k3.2-flash (medium) 1M 长文与调用链"]
        N1 -->|"前端 / 反方视角"| R3["visual: minimax-m4 (medium, 最高 high) 审美与替代方案"]
        N1 -->|"风险 / 边界预审"| R4["audit: glm-5.4 (high) 安全与规范雷区"]
    end

    W0 --> CMP["Neon 汇总并排对比表 -> 用户拍板 & 冻结公共契约"]
    N1 -->|"明确单点任务"| MODE{"按任务规模分流"}
    CMP --> MODE

    subgraph SMALL["分支 A: 中小任务 (单会话轻量直派)"]
        S1["同目录按 WriteScopes 零重叠切分"]
        S2["按需挑 1-2 路直派 dispatch.ps1 (干完即走)"]
        S1 --> S2
    end

    subgraph LARGE["分支 B: 大型强联动项目 (/swarm 多工位常驻协同)"]
        L_BUS["共享留言板 (@实时对齐契约/进度) + swarm_monitor 防停滞"]
        L_BE["后端工位 (独立副本 workspace:share)"]
        L_FE["前端工位 (独立副本 workspace:share)"]
        L_QA["单测/集成工位 (独立副本 workspace:share)"]
        L_AUD["安全/审查工位 (只读审 diff + 规范)"]
        L_BE <--> L_BUS
        L_FE <--> L_BUS
        L_QA <--> L_BUS
        L_AUD <--> L_BUS
    end

    MODE -->|"模块少 / 接口已定"| SMALL
    MODE -->|"前后端强联动 / 长周期"| LARGE

    SMALL --> POOL
    LARGE --> POOL

    subgraph POOL["共享多模型执行池: dispatch.ps1 (默认 agy.exe + 备选 opencode --pure)"]
        M1["quick: deepseek-v4.1-flash (low) — 侦察/快修/批量单测"]
        M2["backend / longctx: kimi-k3.2-flash (high/medium, 600s) — 核心后端/1M长文"]
        M3["frontend-pro: kimi-k3.1-pro (high) — 复杂前端布局/空间渲染"]
        M4["visual: minimax-m4 (medium/high, 禁 max) — UI审美/3D/后端备选"]
        M5["audit: glm-5.4 (high, 禁 5.3) — 安全审计/漏洞/规范 Review"]
        M6["ultrabrain: qwen4-max (max) — 复杂算法/架构攻坚"]
    end

    POOL --> GUARD["脚本硬护栏: 超时 120s/300s/600s taskkill (124) / MiniMax max->high / 空返回告警 / 截断注释扫描 / 互斥锁+3次重试写 ledger.jsonl"]

    GUARD --> HELIUM["Gemini Helium (独立验收层): 审 git diff + 精确 WriteScopes + 实跑测试"]
    HELIUM -->|"精炼证据包回流"| N2["Gemini Neon (验证器): 决策通过或修订"]

    N2 -->|"需修订 (<=3轮)"| REWORK["带原 -Session 复用缓存定点返工 (Template D)"]
    REWORK --> POOL
    N2 -->|"连续 3 轮无进展"| STOP["触发停滞熔断 -> Neon 换思路或上报用户"]
    N2 -->|"验证通过"| DONE["合并副本 (若为 /swarm) -> update_steps 全绿 -> 交付 + 汇报批次汇总"]
```

完整工作流与说明见 [docs/workflow.md](docs/workflow.md)。

## 6 档多模型路由表

基于 KCORES + Artificial Analysis 交叉对齐，通过 `-Category`（或显式 `-Preset` / `-Model` / `-Variant`）自动选择默认模型与推理强度：

| 档位 / `-Category` | 默认 `-Preset` / 绑定模型 | 默认 `-Variant` | 适用场景（KCORES + AA 对齐） | 专属护栏 |
| --- | --- | --- | --- | --- |
| `quick` | `deepseek`（`magpie/group/deepseek-v4.1-flash-1214`） | `low` | 高速 Agent 侦察、工具探索、快修与批量单测 | 忌恐吓式提示词，写清 `1→2→3` 检查步骤 |
| `backend` / `longctx` | `kimi`（`magpie/auto/kimi-k3.2-flash`） | `high` / `medium` | 核心后端开发与 1M 长上下文通读 | 非只读施工默认超时 `600s`，须实跑测试自修 + 硬审批 diff + 扫描截断注释 |
| `frontend-pro` | `kimi-pro`（`magpie/auto/kimi-k3.1-pro`） | `high` | 高难前端布局、空间渲染与精准 Agent 执行 | 精准放行，不用于复杂后端 |
| `visual` | `minimax`（`magpie/auto/minimax-m4`） | `medium` | 前端 UI/3D 审美与高难后端备选 | `max` 自动降档 `high`；不做自主 Agent 决策，先调研再修改 |
| `audit` / `deep` | `glm`（`magpie/auto/glm-5.4`） | `high` | 安全审计、边界漏洞审查与规范 Review | 仅用 `5.4`，禁用 `5.3` |
| `ultrabrain` | `qwen`（`magpie/group/qwen4-max`） | `max` | 复杂算法 / 架构决策备选 | 优先多模型思路并排 |

> `-Variant` 支持 `minimal | low | medium | high | max`，动态注入 `provider.magpie.models.<id>.variants`（`reasoningEffort`，其中 `max` 映射为 `reasoningEffort="high"`）；显式传入 `-Preset` / `-Model` / `-Variant` 会覆盖 `-Category` 默认值。

## 双引擎瘦身实测基准

同一句 30 字只读指令下的输入 Token 实测对比：

| 引擎 | 模型 & 档位 | `input_tokens` | 较基线降幅 | 备注 |
| --- | --- | --- | --- | --- |
| 原 `opencode`（OMO + 双 MCP） | `deepseek-v4.1-flash-1214` / `low` | `29,771` | 基线 | 并发偶发 Bun `ExitCode=3` |
| **`agy.exe`（默认）** | `deepseek-v4.1-flash-1214` / `low` | `15,696` | **-47.3%** | Go 原生零崩溃，原生 `thinkingLevel` |
| **`agy.exe`（默认）** | `kimi-k3.1-pro` / `high` | `14,275` | **-46.9%** | Go 原生零崩溃 |
| **`opencode --pure`（备选）** | `deepseek-v4.1-flash-1214` / `low` | `6,786` | **-77.2%** | 默认关 MCP，需用时加 `-EnableMcp` |

## 安装与快速开始

### 1. 安装技能与插件

在仓库根目录执行（按需安装全部三个组件）：

```powershell
# 1) 无头多模型调度技能 (deepseek-worker)
$dsDest = "$env:USERPROFILE\.gemini\config\skills\deepseek-worker"
New-Item -ItemType Directory -Force -Path "$dsDest\scripts", "$dsDest\references" | Out-Null
Copy-Item -Force .\SKILL.md "$dsDest\SKILL.md"
Copy-Item -Force .\scripts\* "$dsDest\scripts\"
Copy-Item -Force .\references\* "$dsDest\references\"

# 2) 功能地图与实证验收技能 (verify-map)
$vmDest = "$env:USERPROFILE\.gemini\config\skills\verify-map"
New-Item -ItemType Directory -Force -Path "$vmDest\references" | Out-Null
Copy-Item -Force .\skills\verify-map\SKILL.md "$vmDest\SKILL.md"
Copy-Item -Force .\skills\verify-map\references\* "$vmDest\references\"

# 3) 可见原生窗口 MCP 插件 (magpie-subagent v1.6.0，安装结束附只读 CLI 预检)
powershell -NoProfile -ExecutionPolicy Bypass -File .\plugins\magpie-subagent\install.ps1
```

> **CLI 前置与不静默下载原则**：无头调度器与可见窗口插件均**默认优先走 `agy.exe`**；若本机未安装 `agy.exe` 或缺少 `%USERPROFILE%\.gemini\antigravity-cli\magpie-settings.json`（可参考 [examples/magpie-settings.example.json](examples/magpie-settings.example.json) 复制），会自动提示缺失项并尝试回落到 `opencode` / `claude`；若备选 CLI 也缺失，只打印手动安装命令（如 `npm install -g opencode-ai`），**绝不静默自动下载任何 CLI**。

### 2. 配置本地 Magpie 网关

先从官方渠道安装并启动 **Magpie**：

- **官网**：[usemagpie.ai](https://usemagpie.ai)
- **桌面端 / 二进制下载**：[yetone/magpie-releases](https://github.com/yetone/magpie-releases)
- **GitHub 仓库**：[yetone/magpie](https://github.com/yetone/magpie)

确保本地 Magpie 网关监听在 `http://127.0.0.1:3425/v1`（可通过 `-MagpieBaseUrl` 覆盖），并能响应 `/v1/models` 返回当前可用模型列表。

- **默认引擎（`agy.exe`）**：将本地 Magpie 模型映射写入 `%USERPROFILE%\.gemini\antigravity-cli\magpie-settings.json`（或在调用时通过 `-AgySettingsPath` 指定）。`dispatch.ps1` 会自动匹配 `<model>:<variant>` 键名并注入临时进程级 `GEMINI_API_KEY=magpie` 与 `GOOGLE_GEMINI_BASE_URL`。
- **备选引擎（`opencode --pure`）**：确保 `opencode.exe` 位于 `%APPDATA%\npm\node_modules\opencode-ai\bin\opencode.exe` 或 `PATH` 中；脚本会自动通过 `OPENCODE_CONFIG_CONTENT` 注入模型 `variants` 并关闭默认无用 MCP。

### 3. 可选：合并全局协作规则

参考 [examples/GEMINI.md](examples/GEMINI.md) 中的 12 行协作规则，按需追加到全局规则文件 `%USERPROFILE%\.gemini\config\GEMINI.md`。

### 4. 示例命令

**最简一行直派 DeepSeek（默认无需传 `-Category` / `-Preset`）：**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\dispatch.ps1" -Dir "<项目路径>" -Prompt "1. 检查目标文件逻辑；2. 修复空值报错并运行测试。"
```

**只读侦察（`quick` 档）：**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\dispatch.ps1" `
  -Dir "<项目路径>" -Category quick -ReadOnly `
  -Prompt "1. 列出核心入口文件；2. 给出构建与测试命令；3. 指出最大风险点。"
```

**限定写范围施工（`backend` 档 + 模板文件）：**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\dispatch.ps1" `
  -Dir "<项目路径>" -Category backend `
  -WriteScopes @("src/service/", "tests/service/") `
  -BatchId "b01" -LaneId "lane-be" `
  -PromptFile "<task.md>"
```

**复用会话定点返工：**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\dispatch.ps1" `
  -Dir "<项目路径>" -Category backend -Session "<sessionID>" `
  -WriteScopes @("src/service/", "tests/service/") `
  -PromptFile "<rework.md>"
```

任务书与多模型并排单模板见 [references/templates.md](references/templates.md)；大型跨模块协同见 [references/swarm-playbook.md](references/swarm-playbook.md)。

## 安全护栏与看门狗

- **高价云端路由硬拦截（`ExitCode=4`）**：匹配 `DeepSeek Pro` / `GPT` / `ChatGPT` / `OpenAI` 时直接拒绝执行，精准放行本地 Magpie `kimi-k3.1-pro`。
- **精确模型存在性校验（`ExitCode=3`）**：启动前请求 `http://127.0.0.1:3425/v1/models` 核对精确模型 ID，网关不可达或模型不存在时直接退出，不做静默降级。
- **双层超时看门狗**：
  - 第一层（脚本硬超时）：`-TimeoutSec` 默认只读 `120s`、`kimi-k3.2` 非只读 `600s`、其余施工 `300s`；超时后通过 `taskkill /T /F` 杀掉完整进程树并返回 **`ExitCode=124`**。
  - 第二层（外层监控）：调用方 `run_command` 设置 `NotificationTimeoutSeconds`（略大于 `-TimeoutSec`），大型 `/swarm` 任务配合 `swarm_monitor` 检测停滞。
- **模型专属护栏**：
  - `MiniMax-M4` 传入 `-Variant max` 时自动降档为 `high`，避免 128K 推理自我推翻。
  - `kimi-k3.2` 改动文件自动扫描 `系统截断` / `其余代码省略` / `rest of code omitted` 等伪造占位注释，命中时追加 `TRUNCATION_COMMENT_WARNING`。
- **空返回与假完成拦截**：`exitCode=0` 但回复为空时标记 `emptyResponse=true` 并追加 `EMPTY_RESPONSE_WARNING`。
- **配置隔离与最小权限**：子进程环境变量（`OMO_HOME`、`OPENCODE_CONFIG_CONTENT`、`GEMINI_API_KEY`、`GOOGLE_GEMINI_BASE_URL`）在 `finally` 中恢复；`opencode` 模式强制使用隔离目录 `%USERPROFILE%\.omo-ds`，绝不修改 `%USERPROFILE%\.omo\omo.jsonc`。
- **范围审计与并发熔断**：施工完成后核对 `git status` 差异是否全部落在 `WriteScopes` 内（输出 `ScopeCheck: PASS` 或 `OUT_OF_SCOPE`）；单批严格控制在 **2–4 路异构模型**，连续 3 轮无进展触发停滞熔断回流协调者；`ledger.jsonl` 通过互斥锁 + 3 次重试追加写入。

## 仓库目录结构

```text
antigravity-magpie-worker/
├── README.md                              # 一体化项目说明、路由表、基准与安装指南
├── SKILL.md                               # deepseek-worker 技能主入口
├── LICENSE                                # MIT License
├── .gitignore                             # 忽略台账、日志、__pycache__ 与隔离目录
├── scripts/
│   ├── dispatch.ps1                       # 双引擎多模型调度引擎
│   ├── guardrails.ps1                     # 黑名单、只读校验、截断扫描等共享护栏
│   ├── checkup.ps1                        # 常驻上下文与过期扩展体检脚本
│   └── install-size-hook.ps1              # 单代码文件 >20 KB 提交前钩子安装器
├── references/
│   ├── templates.md                       # 任务书与审查模板（A–K）
│   ├── hygiene-playbook.md                # 工程卫生、unslop、reflect 与防重犯手册
│   └── swarm-playbook.md                  # /swarm 跨模块协同手册
├── docs/
│   └── workflow.md                        # 完整分层工作流图、路由与基准文档
├── examples/
│   ├── GEMINI.md                          # 可合并到全局规则的协作约定示例
│   └── magpie-settings.example.json       # agy.exe 连接本地 Magpie 的最小示例配置
├── skills/
│   └── verify-map/                        # 功能地图与实证验收技能
│       ├── SKILL.md
│       └── references/
│           └── feature-map-template.md
└── plugins/
    └── magpie-subagent/                   # 可见原生窗口 MCP 插件 v1.5.0
        ├── plugin.json
        ├── README.md
        ├── install.ps1
        ├── server.py
        ├── cp_*.py
        ├── examples/
        ├── skills/magpie-delegate/SKILL.md
        ├── tests/test_cp_core.py
        └── .agents/skills/verify-magpie-subagent/  # 试点功能地图参考
```

### 关键文件链接

- [SKILL.md](SKILL.md) — `deepseek-worker` 技能定义与核心命令速查
- [scripts/dispatch.ps1](scripts/dispatch.ps1) — 双引擎调度器
- [scripts/guardrails.ps1](scripts/guardrails.ps1) — 共享安全与质量护栏
- [references/templates.md](references/templates.md) — 模板 A–K（含 `arena`、`blast-radius`、`interrogate`、`comment-sicko`）
- [references/hygiene-playbook.md](references/hygiene-playbook.md) — 工程卫生、`unslop` 文字去 AI 腔与 `reflect` 经验审批入库
- [references/swarm-playbook.md](references/swarm-playbook.md) — 大型跨模块 `/swarm` 协同手册
- [skills/verify-map/SKILL.md](skills/verify-map/SKILL.md) — 项目功能地图生成、巡检与排障技能
- [plugins/magpie-subagent/README.md](plugins/magpie-subagent/README.md) — `magpie-subagent` v1.6.0 插件说明
- [examples/GEMINI.md](examples/GEMINI.md) — 全局协作规则示例
- [examples/magpie-settings.example.json](examples/magpie-settings.example.json) — `agy.exe` Magpie 映射示例配置
- [LICENSE](LICENSE) — MIT 开源协议

## 许可证

本项目基于 [MIT License](LICENSE) 开源。
