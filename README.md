# Antigravity × Magpie Worker (v1.6.0)

> 面向 **Antigravity（Gemini Neon / Helium）** 与本地 **Magpie** 多模型池的一体化多模型协同套件：整合 **无头双引擎调度器（`deepseek-worker`）**、**可见原生窗口 MCP 插件（`plugins/magpie-subagent` v1.6.0）** 与 **功能地图实证验收技能（`skills/verify-map`）**，覆盖立项澄清、多模型施工、实证审查、功能地图自证与独立验收闭环。

## 这是什么？解决了什么问题？

**一句话解释**：用 Antigravity（Gemini）开发项目时，这套插件让 **Gemini 当总指挥和质检员**，自动把写代码、读长文档、做前端、查安全漏洞等具体活计，按特长分给本地 Magpie 网关里的 **DeepSeek / Kimi / MiniMax / GLM / Qwen** 并行干完；既支持后台无头自动闭环，也支持弹出可见原生终端（默认优先 `agy.exe`）随时盯着看，最后配项目「功能地图」按实跑证据验收交付。

| 以前用 AI 写代码的痛点 | 用上这套插件后怎么解决 |
| --- | --- |
| **旗舰模型额度烧太快、成本高** | Gemini 只做规划、拆解与拍板，高频侦察/编码/单测下沉给本地 Magpie 国产高性价比模型 |
| **单一模型容易钻牛角尖、自查有盲区** | 一键**多模型思路并排**打擂（`arena` 选 Base + 嫁接亮点），改完由对抗审查（`interrogate`）与 Gemini Helium 交叉验收 |
| **换新对话就“失忆”、排障全靠满仓猜** | 内置 **`verify-map` 功能地图**，把源码入口、全部用户入口、启动/复现命令与踩坑点沉淀进项目，新对话直接按图索骥 |
| **AI 嘴上说“改好了”，一运行就崩或带坏别处** | 改核心边界用 `blast-radius` 写脚本实跑证明安全前提，审查只保留附复现命令与失败输出的真缺陷 |
| **多模型工具笨重、上下文动辄 2–3 万 Token** | 默认优先轻量 `agy.exe`（基础输入 Token 降 **47%–77%**），模板与手册按需加载，常驻上下文几乎零膨胀 |
| **外部代理像黑盒、乱改文件或偷偷写“代码省略”** | 支持无头进度面板 + 可见 `agy` 终端窗口双模式，内置 `WriteScopes` 写范围白名单、双看门狗杀进程树与截断注释扫描 |

## 一体化三大组件

| 组件 | 路径 | 职责 |
| --- | --- | --- |
| **无头多模型编排器（`deepseek-worker`）** | 根目录（`SKILL.md`、`scripts/`、`references/`） | 默认 `agy.exe` + 备选 `opencode --pure` 双引擎调度；模板 A–K 与 `hygiene-playbook.md`；内置 `guardrails.ps1`、`checkup.ps1` 与 `install-size-hook.ps1` |
| **可见原生窗口 MCP 插件（`magpie-subagent` v1.6.0）** | [plugins/magpie-subagent/](plugins/magpie-subagent/) | `cli="auto"` 默认优先启动 **`agy.exe`**（配合 `magpie-settings.json`），缺失时显式回落 `opencode` / `claude` 并提示 `[cli-fallback-notice]`（绝不静默下载 CLI）；含 `.task.md` 契约头、5 段式 `.report.md`、`.done.json` 自动对账、`write_scopes` 重叠告警与一键 `install.ps1` |
| **功能地图与实证验收（`verify-map`）** | [skills/verify-map/](skills/verify-map/) | 为项目生成并维护 `.agents/skills/verify-<app>/` 功能地图（含 `Source entry points` 源码锚点与 `Launch/Doctor/Drive/Evidence/Cleanup` 实跑闭环），新项目 `docs/PRD.md` 与 `/goal` 默认纳入；内置 `magpie-subagent` 试点功能地图 |

## 工作流全景图

![Antigravity × Magpie v1.6.0 工作流总览](docs/workflow-v1.6.0.svg)

完整分层说明见 [docs/workflow.md](docs/workflow.md)。

## 核心新增能力

1. **全链路默认优先 `agy.exe`（禁静默下载 CLI）**
   - 无头 `scripts/dispatch.ps1` 与可见窗口 `plugins/magpie-subagent`（`cli="auto"`）均优先检测 `agy.exe` + `%USERPROFILE%\.gemini\antigravity-cli\magpie-settings.json`。
   - 缺失 `agy.exe` 或配置文件时，显式输出 `[WARN]` / `[cli-fallback-notice]` 并回落到 `opencode` / `claude`；备选也缺失时仅打印手动安装命令，不自动下载任何 CLI。
   - `plugins/magpie-subagent/install.ps1` 末尾附只读 CLI 环境预检（标出 `[OK]` / `[MISSING]` 与手动安装命令）。
2. **功能地图与实证验收（`skills/verify-map/`）**
   - **Mode A 生成**：采访仓库 → 生成 `SKILL.md` 与 5-H2 功能卡片（`Sub-features` / `Source entry points` / `How to get to it (user POV)` / `Driving it` / `Gotchas`）→ 实跑自证且清理后确认证据仍在。
   - **Mode B 保鲜巡检**：并发派发 `deepseek-worker -Category quick -ReadOnly` 比对源码，再由主控串行实跑，严格三分流：**地图漂移**（修地图）/ **脚手架缺口**（修脚本并重跑）/ **产品真 Bug**（严禁改地图掩盖）。
   - **Mode C 按图排障**：新对话先读 `features/README.md` 定位源码入口与踩坑点，不盲猜满仓搜代码。
   - 已在 [examples/GEMINI.md](examples/GEMINI.md) 中默认写入：非一次性小脚本的新项目 `docs/PRD.md` 与 `/goal` 指令自动包含功能地图生成与自证。
3. **实证审查与工程卫生（吸收自 `cursor/plugins/pstack`）**
   - [references/templates.md](references/templates.md) 扩展至 **模板 A–K**：Template G 补入 `arena` 合成法（Base → Cross-Judge → Graft）；新增 **Template I**（`blast-radius` 1→5 级外溢破坏实证）、**Template J**（`interrogate` 对抗性实证审查，仅保留附复现命令与失败输出的缺陷）、**Template K**（`comment-sicko` 只读猎杀废话注释与正确性抑制符）。
   - [references/hygiene-playbook.md](references/hygiene-playbook.md) 新增文字版 **`unslop`**（10 条去 AI 腔清单）与仅读当前会话/工作区的 **`reflect`** 审批入库流程。
4. **低常驻上下文开销（渐进式披露）**
   - 新增规则与技能每轮常驻净增约 **~185 Token**：`GEMINI.md` 约 +80 Token、`verify-map` 平时仅注入 `name + description`（~75 Token）、`magpie-subagent` 工具数仍为 6 个（约 +30 Token）；`templates.md` 与 `hygiene-playbook.md` 平时 **0 Token** 按需读取。
   - 配合子代理 4 行极简交差（`1200` 字符上限）、单代码文件 `<20 KB`（可用 `install-size-hook.ps1` 拦截）与 `scripts/checkup.ps1 -Days 30` 定期体检。

## 6 档多模型路由表

基于 KCORES + Artificial Analysis 交叉对齐，通过 `-Category`（或显式 `-Preset` / `-Model` / `-Variant`）路由：

| `-Category` | 默认 `-Preset` / 模型 | `-Variant` | 适用场景 | 专属护栏 |
| --- | --- | --- | --- | --- |
| `quick` | `deepseek`（`magpie/group/deepseek-v4.1-flash-1214`） | `low` | 高速侦察、工具探索、快修与批量单测 | 写清 `1→2→3` 步骤，忌恐吓式措辞 |
| `backend` / `longctx` | `kimi`（`magpie/auto/kimi-k3.2-flash`） | `high` / `medium` | 核心后端与 1M 长上下文通读 | 施工硬超时 `600s`，扫描截断占位注释 |
| `frontend-pro` | `kimi-pro`（`magpie/auto/kimi-k3.1-pro`） | `high` | 高难前端布局、空间渲染与精准 Agent | 精准放行，不用于复杂后端 |
| `visual` | `minimax`（`magpie/auto/minimax-m4`） | `medium` | 前端 UI/3D 审美、后端备选 | `max` 自动降档 `high`；不做自主决策 |
| `audit` / `deep` | `glm`（`magpie/auto/glm-5.4`） | `high` | 安全审计、边界漏洞与规范 Review | 仅用 `5.4`，禁用 `5.3` |
| `ultrabrain` | `qwen`（`group/qwen4-max`） | `max` | 复杂算法 / 架构决策备选 | 优先多模型思路并排 |

## 双引擎瘦身实测基准

同一句 30 字只读指令下的输入 Token 实测对比：

| 引擎 | 模型 & 档位 | `input_tokens` | 较基线降幅 | 备注 |
| --- | --- | --- | --- | --- |
| 原 `opencode`（OMO + 双 MCP） | `deepseek-v4.1-flash-1214` / `low` | `29,771` | 基线 | 并发偶发 Bun `ExitCode=3` |
| **`agy.exe`（默认）** | `deepseek-v4.1-flash-1214` / `low` | `15,696` | **-47.3%** | Go 原生零崩溃，原生 `thinkingLevel` |
| **`agy.exe`（默认）** | `kimi-k3.1-pro` / `high` | `14,275` | **-46.9%** | Go 原生零崩溃 |
| **`opencode --pure`（备选）** | `deepseek-v4.1-flash-1214` / `low` | `6,786` | **-77.2%** | 默认关 MCP，需用时加 `-EnableMcp` |

## 安装与快速开始

### 1. 前置准备

- 启动本地 **Magpie** 网关（[usemagpie.ai](https://usemagpie.ai) / [yetone/magpie-releases](https://github.com/yetone/magpie-releases)），监听 `http://127.0.0.1:3425/v1`。
- **首选 CLI（默认）**：安装 Antigravity CLI（确保 `agy.exe` 在 `%LOCALAPPDATA%\Programs\antigravity-cli\agy.exe` 或 `PATH` 中），并参考 [examples/magpie-settings.example.json](examples/magpie-settings.example.json) 配置 `%USERPROFILE%\.gemini\antigravity-cli\magpie-settings.json`。
- **备选 CLI（按需手动安装，不自动下载）**：`npm install -g opencode-ai` 或 `npm install -g @anthropic-ai/claude-code`。

### 2. 安装三个组件

在仓库根目录执行（Windows PowerShell 5.1）：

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

# 3) 可见原生窗口 MCP 插件 (magpie-subagent v1.6.0，末尾附只读 CLI 预检)
powershell -NoProfile -ExecutionPolicy Bypass -File .\plugins\magpie-subagent\install.ps1
```

可选：参考 [examples/GEMINI.md](examples/GEMINI.md) 将协作规则合并到 `%USERPROFILE%\.gemini\config\GEMINI.md`。

### 3. 常用命令

```powershell
# 只读侦察（默认走 agy.exe）
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\dispatch.ps1" `
  -Dir "<项目路径>" -Category quick -ReadOnly `
  -Prompt "1. 列出核心入口文件；2. 给出测试命令；3. 指出最大风险点。"

# 限定写范围施工（backend 档 + 任务单）
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\dispatch.ps1" `
  -Dir "<项目路径>" -Category backend -WriteScopes @("src/service/", "tests/service/") -PromptFile "<task.md>"

# 安装单代码文件 >20 KB 提交前钩子 / 常驻上下文体检
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\install-size-hook.ps1" -Dir "<项目路径>"
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\checkup.ps1" -Days 30
```

## 安全护栏与看门狗

- **高价云端路由硬拦截（`ExitCode=4`）**：拦截 `DeepSeek Pro` / `GPT` / `ChatGPT` / `OpenAI`，精准放行本地 `kimi-k3.1-pro`。
- **模型存在性校验（`ExitCode=3`）**：启动前核对 `/v1/models`，网关不可达或模型不存在直接退出，不做静默降级。
- **双看门狗（`ExitCode=124`）**：空闲无输出 `90s / 150s / 180s` 触发 `IDLE_TIMEOUT`；硬上限只读 `300s` / 施工 `450s` / `kimi-k3.2` `600s` 触发 `HARD_TIMEOUT`，`taskkill /T /F` 清理进程树。
- **只读越权硬校验（`ExitCode=5`）**：`-ReadOnly` 强制 `git status -uall` 校验并输出 `READONLY_PASS` / `READONLY_VIOLATION`。
- **质量与隔离护栏**：`MiniMax max -> high`、`EMPTY_RESPONSE_WARNING`、`TRUNCATION_COMMENT_WARNING`、`LARGE_FILE_WARNING`（`>20 KB`）、`REPLY_TRUNCATED`（`1200` 字符）；`opencode` 强制隔离 `%USERPROFILE%\.omo-ds`，绝不修改 `%USERPROFILE%\.omo\omo.jsonc`。

## 仓库目录结构

```text
antigravity-magpie-worker/
├── README.md                              # 一体化说明、路由表、基准与安装指南
├── SKILL.md                               # deepseek-worker 技能主入口
├── LICENSE                                # MIT License
├── .gitignore                             # 忽略台账、日志、__pycache__ 与隔离目录
├── scripts/
│   ├── dispatch.ps1                       # 双引擎调度器（默认 agy.exe + 回落指引）
│   ├── guardrails.ps1                     # 共享黑名单、只读校验、截断扫描等护栏
│   ├── checkup.ps1                        # 常驻上下文与过期扩展体检
│   └── install-size-hook.ps1              # 单代码文件 >20 KB 提交前钩子安装器
├── references/
│   ├── templates.md                       # 任务书与审查模板（A–K）
│   ├── hygiene-playbook.md                # 工程卫生、unslop、reflect 与防重犯手册
│   └── swarm-playbook.md                  # /swarm 跨模块协同手册
├── docs/
│   ├── workflow.md                        # 分层工作流说明
│   └── workflow-v1.6.0.svg                # v1.6.0 工作流全景 SVG 图
├── examples/
│   ├── GEMINI.md                          # 全局协作规则示例（含默认功能地图规则）
│   └── magpie-settings.example.json       # agy.exe 连接 Magpie 最小示例配置
├── skills/
│   └── verify-map/                        # 功能地图与实证验收技能
│       ├── SKILL.md
│       └── references/feature-map-template.md
└── plugins/
    └── magpie-subagent/                   # 可见原生窗口 MCP 插件 v1.6.0
        ├── plugin.json / README.md / install.ps1
        ├── server.py / cp_*.py
        ├── examples/oh-my-openagent.example.json
        ├── skills/magpie-delegate/SKILL.md
        ├── tests/test_cp_core.py          # 标准库单元测试（10/10）
        └── .agents/skills/verify-magpie-subagent/  # 试点功能地图参考
```

## 许可证

本项目基于 [MIT License](LICENSE) 开源。
