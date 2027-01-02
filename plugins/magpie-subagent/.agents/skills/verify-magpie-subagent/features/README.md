# magpie-subagent verification map

本目录是验证与排障 `magpie-subagent` v1.5.0 的维护源。排查 Bug 或验收变更前先读本索引，再按对应功能卡片的 `Source entry points` 与 `Driving it` 定位和验证。

## Baseline preconditions

- Python 3.10+ 在 `PATH` 中，插件路径为 `%USERPROFILE%\.gemini\config\plugins\magpie-subagent`。
- 所有自动化 stdio 验证必须设置隔离的 `$env:MAGPIE_JOBS_DIR`（位于 `$env:TEMP` 下）。
- 依赖真实 Magpie 网关（`http://127.0.0.1:3425/v1`）或弹窗 Windows Terminal 的路径，无网关/无交互授权时标记为 `verified-unreachable`，不要改用假断言冒充通过。

## Driving conventions

- PowerShell 5.1 下使用 `;` 分隔命令，不使用 `&&` / `||`。
- 变更测试一律复用 `tests/test_cp_core.py` 的 `tempfile.TemporaryDirectory()` 隔离模式。
- 清理临时运行目录时保留 `$env:TEMP\verify-magpie-subagent-evidence-<runId>\`。

## Proof and skip reporting

- MCP 证明：JSON-RPC 请求与响应原文、`serverInfo.version`、工具列表与退出码。
- 状态逻辑证明：`unittest` 输出（运行用例数与 `OK`）及关键断言结果。
- 跳过需要外部网关或真实弹窗的路径时，写明尝试命令与缺失前置条件。

## Feature entry contract

每份功能卡片固定包含以下 5 个 H2（顺序不变）：
1. `Sub-features`
2. `Source entry points`
3. `How to get to it (user POV)`
4. `Driving it with <harness>`
5. `Gotchas`

## Features

- [MCP protocol and models](./mcp-protocol-and-models.md) — `initialize`/`ping`/`tools/list`、`magpie_list_models`、`magpie_tier` 三档路由配置。
- [Window launch and scopes](./window-launch-and-scopes.md) — `magpie_launch_window` 任务契约头、5 段式报告契约、`effort_mode`、`agent` 透传与 `write_scopes` 重叠告警。
- [Ledger and reconciliation](./ledger-and-reconciliation.md) — `magpie_status`/`magpie_ledger`、`.done.json` 自动对账、半行防粘连、终态保护与外部窗口防误杀。
- [Single-turn ask](./single-turn-ask.md) — `magpie_ask` 单轮只读问答及错误分类映射。
