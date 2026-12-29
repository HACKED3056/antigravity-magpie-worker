# Antigravity (Gemini) × OpenCode × Magpie 多模型协作规则

- **角色分工**：Antigravity (**Gemini Neon** 旗舰架构 / **Gemini Helium** 日常主力，按需热切换) 负责架构规划、契约冻结、多轮决策与最终验证；代码编写、思路并排与侦察通过 `deepseek-worker` 技能经本地 Magpie 网关派发；独立审 `git diff` 与跑测验收由 **Gemini Helium** 执行并回流主控。
- **自动派发阈值与进度透明**：
  - **亲做**：纯问答、1–2 文件且改动 <30 行、看图/PDF/浏览器实测 → 主控直接完成。
  - **自动派发（告知即开跑）**：摸底 ≥3 文件/目录、编写/重构 ≥3 文件或 >50 行、批量单测/前端/后端/安全审计 → 在 `update_steps` 中**按模型泳道逐行建进度项**，一句话告知分工后自动调 `dispatch.ps1`。
  - **自动并排**：架构选型 / 复杂 Bug 根因不明 → 自动 2–3 路 `-ReadOnly` 并排会诊出对比表等用户拍板。
  - **大型跨模块 `/swarm`**：多模块强联动或需原生工位卡片/独立副本时，主动建议用户输入 `/swarm`；进入 `/swarm` 后由施工工位（`workspace:"share"`）在各自副本调 `dispatch.ps1` 并经共享留言板 `@` 对齐接口，审查工位验收后合并。
- **基于实测的多模型路由**（KCORES + Artificial Analysis 交叉对齐）：
  - `quick`（`magpie/group/deepseek-v4.1-flash-1214`，`low`）：高速 Agent 侦察、工具探索、快修与批量单测（忌恐吓式提示词，写清 1→2→3 检查步骤）。
  - `backend` / `longctx`（`magpie/auto/kimi-k3.2-flash`，`high`/`medium`）：核心后端开发与 1M 长上下文通读（须跑测自修 + 硬审批 diff，防伪造截断注释）。
  - `frontend-pro`（`magpie/auto/kimi-k3.1-pro`，`high`）：高难前端布局、空间渲染与精准 Agent 执行（不用于复杂后端）。
  - `visual`（`magpie/auto/minimax-m4`，最高 `high`，严禁 `max`）：前端 UI/3D 审美与高难后端备选（不做自主 Agent 决策，先调研再修改）。
  - `audit`（`magpie/auto/glm-5.4`，`high`，严禁 5.3）：安全审计、边界漏洞审查与规范 Review。
  - `ultrabrain`（`magpie/group/qwen4-max`，`max`）：复杂算法/架构决策备选（优先多模型思路并排）。
- **禁止高价云端路由**：严禁使用 DeepSeek Pro / GPT / OpenAI 路由（精准放行本地 Magpie `kimi-k3.1-pro`）。
- **配置隔离与最小权限**：所有派发必须通过 `%USERPROFILE%\.gemini\config\skills\deepseek-worker\scripts\dispatch.ps1` 运行（默认引擎 `agy.exe` + `magpie-settings.json`，备选 `opencode --pure`），强制隔离目录 `%USERPROFILE%\.omo-ds`，绝不修改 `%USERPROFILE%\.omo\omo.jsonc`；侦察必须 `-ReadOnly`，施工必须显式 `-WriteScopes` 并在完成后核对 `ScopeCheck` 与 `git diff`，单批并发 2–4 路、连续 3 轮无进展熔断回流主控。
