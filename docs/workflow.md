# Antigravity × Magpie 多模型协同工作流（终版）

> 默认执行引擎：`agy.exe` + `magpie-settings.json`（Go 原生、零 OMO / 零 Bun 崩溃、原生 `thinkingLevel`）｜ 备选引擎：`opencode run --pure`（默认关闭无用 MCP，单次 ~6.8K tokens）。

## 一、完整分层工作流图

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

## 二、路由与护栏速查表

| `-Category` | `-Preset` / 绑定模型 | 默认 `-Variant` | 核心适用场景 | 专属护栏 |
| --- | --- | --- | --- | --- |
| `quick` | `deepseek`（`group/deepseek-v4.1-flash-1214`） | `low` | 高速 Agent 侦察、工具探索、快修与批量单测 | 忌恐吓式提示词，写清 `1→2→3` 检查步骤 |
| `backend` | `kimi`（`auto/kimi-k3.2-flash`） | `high` | 核心后端开发、高性能逻辑 | 默认施工超时 `600s`，须实跑测试自修 + 扫描截断注释 |
| `longctx` | `kimi`（`auto/kimi-k3.2-flash`） | `medium` | 1M 长上下文通读、跨文件调用链与大模块重构 | 硬审批 `git diff`，防伪造「系统截断」注释 |
| `frontend-pro` | `kimi-pro`（`auto/kimi-k3.1-pro`） | `high` | 高难前端布局、空间渲染、精准 Agent 执行 | 精准放行，不用于复杂后端 |
| `visual` | `minimax`（`auto/minimax-m4`） | `medium` | 前端 UI/3D 审美、高难后端备选 | `max` 自动降档 `high`；不做自主 Agent 决策 |
| `audit` / `deep` | `glm`（`auto/glm-5.4`） | `high` | 安全审计、边界漏洞审查、规范 Review | 仅用 `5.4`，禁用 `5.3` |
| `ultrabrain` | `qwen`（`group/qwen4-max`） | `max` | 复杂算法/架构决策备选 | 优先多模型思路并排 |

## 三、双引擎实测基准（同一句 30 字只读指令）

| 引擎 | 模型 & 档位 | `input_tokens` | 较基线降幅 | 备注 |
| --- | --- | --- | --- | --- |
| 原 `opencode`（OMO + 双 MCP） | `deepseek-v4.1-flash-1214` / `low` | `29,771` | 基线 | 并发偶发 Bun `ExitCode=3` |
| **`agy.exe`（默认）** | `deepseek-v4.1-flash-1214` / `low` | `15,696` | **-47.3%** | Go 原生零崩溃，原生 `thinkingLevel` |
| **`agy.exe`（默认）** | `kimi-k3.1-pro` / `high` | `14,275` | **-46.9%** | Go 原生零崩溃 |
| **`opencode --pure`（备选）** | `deepseek-v4.1-flash-1214` / `low` | `6,786` | **-77.2%** | 默认关 MCP，需用时加 `-EnableMcp` |

## 四、关联配置文件与产物

- 全局规则示例（12 行）：[GEMINI.md](../examples/GEMINI.md)
- 技能主入口：[SKILL.md](../SKILL.md)
- 执行引擎：[dispatch.ps1](../scripts/dispatch.ps1)
- 任务模板库：[templates.md](../references/templates.md)
- `/swarm` 协同手册：[swarm-playbook.md](../references/swarm-playbook.md)
- 成本与执行台账：运行 `dispatch.ps1` 后自动追加写入 `%USERPROFILE%\.gemini\config\skills\deepseek-worker\ledger.jsonl`（已在 `.gitignore` 中忽略，不纳入版本控制）。
