---
name: magpie-delegate
description: >-
  Use when the user wants Gemini to plan/decide/review while delegating coding,
  refactoring, tests, or analysis to an external agent (default: launching a
  visible native opencode/claude Windows Terminal window with auto-injected
  task brief via magpie_launch_window, then reading the report & git diff back
  in Gemini).
---

# Magpie Subagent Control Plane & Delegation Workflow (v1.6.0)

## 三层分工（成本与上下文最小化）

1. **主 `Gemini Neon`（规划层）**：需求讨论、架构设计、拆分 `write_scopes` / `lane_id` / `depends_on`、审阅最终验收摘要并决策下一步。
2. **外部窗口 `agy`（默认）/ `opencode` / `claude`（执行层，均走 Magpie）**：通过 `magpie_launch_window`（默认 `cli="auto"`）在可见原生终端窗口中执行具体实现。默认优先检测并启动 `agy.exe`（须同时存在 `magpie-settings.json`），缺失时显式回落到 `opencode` / `claude` 并提示 `[cli-fallback-notice]`；**绝不静默自动下载 CLI**，全部缺失时直接返回手动安装/配置指引。思考强度（`effort`）由 Agent 根据任务类型显式指定（`agy` / `claude` 走 `cli-flag`，`opencode` 走 `prompt-only`）。
3. **`Gemini Helium` 子代理（验收层）**：返回后负责读取 `.report.md`、检查 `git diff`、核对 `write_scopes` 并运行测试/构建，仅在发现架构问题或需进入下一阶段时上报主 `Gemini Neon`。

## Tool Overview

- **`magpie_launch_window`（默认首选）**：写入含执行契约头的 `.task.md`（工作区、CLI、`agent`、模型、`effort`、`effort_mode`、`write_scopes`、`lane_id`、`depends_on`、二层派发授权）与 5 段式 `.report.md` 契约，启动可见 **Windows Terminal** 窗口运行 `opencode` 或 `claude`（自动注入提示词），退出时写入完整 `.done.json` 供自动对账。
- **`magpie_status`**：触发 `.done.json` 自动对账，返回外部窗口任务状态、退出码及 `.report.md` 尾部摘要。
- **`magpie_ask`**：单轮只读问答，不修改工作区文件。
- **`magpie_tier`** / **`magpie_list_models`** / **`magpie_ledger`**：管理三档路由、查看模型列表与持久化台账。

## `write_scopes` 与并行约束

- 多窗口并行时，为每个窗口传入互不重叠的 `write_scopes`（如 `["src/api/", "tests/api/"]`）与唯一 `lane_id`；若有串行依赖则传入 `depends_on`。
- 启动前会自动检测同工作区运行中任务的 `write_scopes` 前缀重叠，发现重叠时输出 `[scope-overlap-warning]`（fail-open 不阻塞）。

## 5 段式 `.report.md` 验收契约

外部窗口完成后须将报告写入 `.report.md`，严格包含以下 5 节：
1. **结论**：完成状态与核心结果一句话总结。
2. **修改文件清单与写范围核对**：逐项列出变动文件，并核对是否均在 `write_scopes` 内。
3. **运行的测试与结果**：实际命令、通过/失败情况与关键输出摘要。
4. **遗留风险**：未覆盖边界、待确认项或后续建议。
5. **越界说明**：如有超出 `write_scopes` 的改动，说明原因与影响（无则写“无越界”）。

## 标准接力流程

1. **Plan (`Gemini Neon`)**：明确文件边界（`write_scopes`）、接口契约、非目标与验收命令；按任务类型推荐 `effort`（明确编码用 `low` / `minimal`，常规功能用 `medium`，架构/并发审查用 `high` / `max`）；按任务规模决定 `allow_subdispatch`（大/中模块可为 `true`，允许 `oh-my-openagent` 在 `write_scopes` 内拆 L2 子代理；小改动为 `false` 避免过度拆解）。
2. **Confirm & Launch**：未明确指定时**必须调用 `ask_question`** 让用户确认 CLI（`opencode` / `claude`）、模型与 `effort`（`opencode` 还可按需指定 `agent`，如 `Atlas - Plan Executor` 或 `Sisyphus - ultraworker`），再调用 `magpie_launch_window`。输出 `task_id`、`effort_mode`、`agent`、`write_scopes`、`task_file`、`report_file` 后立即停止，不轮询。
3. **Verify (`Gemini Helium`)**：用户喊「验收」后，调用 `invoke_subagent`（`TypeName: "self"`，`Role: "Helium Verifier"`；常规代码+测试验收用 `Model: "Gemini Helium (Medium)"`，纯跑测核对清单用 `Model: "Gemini Helium (Low)"`）核对 `.report.md` 5 段式内容、`write_scopes`、`git diff` 与测试结果，仅将精炼结论带回主 `Gemini Neon`。若目标工作区存在功能地图（`.agents/skills/verify-*/features/README.md` 或 `docs/feature-map/README.md`），先读对应功能卡片（`Source entry points` / `Driving it` / `Gotchas`）核对受影响的用户入口，并严格区分「地图漂移」与「产品回归」（严禁改地图掩盖 Bug）。
4. **安全约束**：禁止将 API Key 或敏感凭证写入 `.task.md` 或 `prompt`。

*(注：使用 `opencode` 备选且装有 `oh-my-openagent` 时，本地配置位于 `%USERPROFILE%\.config\opencode\oh-my-openagent.json`，L1/L2 子代理均直接走 `magpie/`，无需额外干预。)*
