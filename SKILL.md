---
name: deepseek-worker
description: Dispatch multi-model Magpie workers (deepseek/kimi/kimi-pro/minimax/glm/qwen) via dual engine (lightweight agy.exe default, opencode --pure fallback) with thinking-effort control, parallel panels, timeout watchdog, and Neon/Helium review loops.
---

# Magpie Multi-Model Worker Skill

通过 `scripts/dispatch.ps1` 调度本地 Magpie 多模型池：**`-Engine auto` 默认优先走轻量 `agy.exe --settings magpie-settings.json`**（零 OMO、零 Bun 崩溃、原生 `thinkingLevel`）；`-Mode omo` / `-Visible` / `-Engine opencode` 回落 `opencode run --pure` 且默认关闭无用 MCP（需时加 `-EnableMcp`），隔离目录 `%USERPROFILE%\.omo-ds`，绝不修改 `%USERPROFILE%\.omo\omo.jsonc`。

## 一、三层闭环、自动派发与进度面板

- **主控决策脑（Gemini Neon 旗舰 / Gemini Helium 日常主力，按需切换）**：每轮基于返回结果思考下一步方向、冻结公共契约、切分 `WriteScopes`。**并行派发多路模型时，`update_steps` 必须为每个模型泳道单独建 1 行进度项**（完成一路即打勾，实时可见）。
- **自动派发阈值**：1–2 文件/<30 行/看图/浏览器 → 主控亲做；摸底 ≥3 文件、编写/重构 ≥3 文件或 >50 行、单测/前后端/审计 → 告知分工后自动调 `dispatch.ps1`；选型/疑难根因 → 自动 2–3 路 `-ReadOnly` 并排会诊；大型跨模块强联动 → 主动建议用户启用 `/swarm`。
- **Magpie 多模型层（`dispatch.ps1`）**：执行只读侦察、多模型思路并排、分片施工与带 `-Session` 缓存返工。
- **Gemini Helium（独立验收层）**：施工后审查完整 `git diff`、`ScopeCheck` 与真实测试输出，将**精炼结论与问题清单**回流主控拍板返工或交付。

## 二、Category 语义路由与思考强度（`-Variant`）

| `-Category` | 默认 `-Preset` / 模型 | `-Variant` | 适用场景（KCORES + AA 对齐） |
| --- | --- | --- | --- |
| `quick` | `deepseek`（`group/deepseek-v4.1-flash-1214`） | `low` | 高速 Agent 侦察、工具探索、快修与批量单测 |
| `backend` | `kimi`（`auto/kimi-k3.2-flash`） | `high` | 核心后端开发、高性能逻辑（须实跑测试自修） |
| `longctx` | `kimi`（`auto/kimi-k3.2-flash`） | `medium` | 1M 长上下文通读、跨文件调用链与大模块重构 |
| `frontend-pro` | `kimi-pro`（`auto/kimi-k3.1-pro`） | `high` | 高难前端布局、空间渲染、精准 Agent（不用于复杂后端） |
| `visual` | `minimax`（`auto/minimax-m4`） | `medium` | 前端 UI/3D 审美、后端攻坚备选（最高 `high`，禁 `max`） |
| `audit` / `deep` | `glm`（`auto/glm-5.4`） | `high` | 安全审计、边界漏洞审查、规范 Review（仅用 5.4，不用 5.3） |
| `ultrabrain` | `qwen`（`group/qwen4-max`） | `max` | 复杂算法/架构决策（优先多模型思路并排） |

`-Variant`（`minimal|low|medium|high|max`）动态注入 `provider.magpie.models.<id>.variants`（`reasoningEffort`；注：`max` 注入 `reasoningEffort="high"`）；显式传 `-Preset` / `-Model` / `-Variant` 可覆盖 Category 默认值。

## 三、核心命令与模型专属护栏

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\skills\deepseek-worker\scripts\dispatch.ps1" `
  -Dir "<项目路径>" -Engine auto|agy|opencode -Mode worker|omo -Category quick|backend|longctx|visual|frontend-pro|audit|deep|ultrabrain `
  -Preset deepseek|kimi|kimi-pro|minimax|glm|qwen -Variant minimal|low|medium|high|max -Model "<可选模型ID>" `
  -WriteScopes @("src/foo/", "tests/foo/") -BatchId "<batch>" -LaneId "<lane>" `
  -TimeoutSec 0 -SkipScopeCheck -ReadOnly -EnableMcp -Session "<ses_xxx>" -PromptFile "<task.md>"
```

- **模型专属护栏**：
  - `minimax`：传入 `max` 自动降档为 `high`，避免 128K 自我推翻溢出；不做自主 Agent 决策。
  - `kimi-k3.2`：非只读施工默认超时放宽至 **`600s`**，事后扫描改动文件拦截 `系统截断` / `其余代码省略` 等占位注释（`TRUNCATION_COMMENT_WARNING`）。
  - `deepseek`：提示词用清晰 `1→2→3` 检查步骤，不用后果恐吓式措辞。
- **通用退出码与告警**：`ExitCode=4` 命中 DeepSeek Pro / GPT / OpenAI 黑名单（精准放行 `kimi-k3.1-pro`）；`ExitCode=3` 网关不可达或模型不存在；`ExitCode=124` 硬超时杀进程树（默认只读 `120s` / 常规施工 `300s`）；`EMPTY_RESPONSE_WARNING` 拦截空返回假完成。
- **并发与闭环**：单批 **2~4 路异构模型**；同目录并行传 `-SkipScopeCheck` 并在结束后统一核对总 `WriteScopes`；同一子任务连续 3 轮无实质进展触发停滞熔断回流 **Gemini Neon**；返工优先传原 `-Session <sessionID>`。

## 四、按需参考（渐进式加载）

- 写任务书 / 思路并排单：[references/templates.md](references/templates.md)（模板 A–G）
- 大型跨模块 `/swarm` 协同：[references/swarm-playbook.md](references/swarm-playbook.md)
- 完整工作流与实测基准：[docs/workflow.md](docs/workflow.md)
