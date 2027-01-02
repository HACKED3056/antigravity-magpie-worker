# magpie-subagent (v1.6.0)

通过本地 **Magpie** OpenAI 兼容网关（`http://127.0.0.1:3425/v1`）编排外部交互式 CLI 窗口（**默认优先 `agy.exe`**，缺失时透明回落 `opencode` / `claude`，绝不静默自动下载）与单轮只读问答（`magpie_ask`），完整保留 Antigravity 原生 Google 登录与 Gemini 模型列表。

## v1.6.0 变更

- **默认优先 `agy.exe`（`cli="auto"`）**：同时检测到 `agy.exe` 与 `magpie-settings.json` 时默认启动 Antigravity CLI（`--settings` + `-i` 交互注入 + 原生 `--effort` / `--agent`）。
- **透明回落与缺失引导（禁静默下载）**：`agy.exe` 或 `magpie-settings.json` 缺失时，按 `opencode` → `claude` 顺序回落并在回执输出 `[cli-fallback-notice]`；若全部缺失或显式指定的 CLI 缺失，直接报错并给出手动安装与配置指引，绝不静默下载。
- **`effort_mode` 更新**：`agy` 与 `claude` 均为 `cli-flag`（`agy` 自动将 `minimal` 映射为 `low`），`opencode` 为 `prompt-only`。

## v1.5.0 变更（瘦身 + DSH P0/P1 升级）

- **移除无头后台执行链路**：删除 `cp_worker.py`、`cp_stream.py`、`cp_workspace.py`、`cp_opencode.py`、`agents/magpie-runner.md` 以及 `magpie_delegate` / `magpie_cancel`、`ConcurrencyGate`，统一收敛到「可见原生窗口 + `magpie_ask`」。
- **结构化任务书与 5 段式验收契约**：`.task.md` 包含契约头（工作区、CLI、`agent`、模型、`effort`、`effort_mode`、`write_scopes`、`lane_id`、`depends_on`、二层派发授权说明）与 5 段式 `.report.md` 契约。
- **`.done.json` 自动对账与防误杀**：窗口退出时写入完整 `.done.json`（含 `report_exists`）；`reconcile_window_tasks()` 按 `exit_code == 0` 收敛为 `done`、否则 `error`，`reconcile_orphans()` 不会把仍在运行的外部窗口误标为 `interrupted`。
- **`write_scopes` 路径重叠告警（fail-open）**：启动窗口前检测同工作区下仍在运行的任务是否存在 `write_scopes` 前缀重叠，若重叠则在回执输出 `[scope-overlap-warning]`。
- **思考强度透明化**：`effort_mode` 明确区分 `cli-flag`（`claude --effort`）、`prompt-only`（`opencode` 提示注入）与 `default`。
- **支持 `opencode --agent`**：可显式传入 `agent` 参数透传给 `opencode`（如 `oh-my-openagent` L2 二层派发）。

## 模块结构

- `server.py`：MCP stdio 入口（仅暴露 6 个核心 `tools`）
- `cp_tools_meta.py`：6 个核心 MCP 工具元数据定义
- `cp_runner.py`：运行时编排（`fetch_models`、`resolve`、`ask`、`launch_window`、`status`）
- `cp_launcher.py`：Windows Terminal 外部窗口启动器（`.task.md` / `.launch.ps1` / `.done.json`）
- `cp_tiers.py`：三档路由策略与 `tiers.json` 持久化
- `cp_ledger.py`：`ledger.jsonl` 追加台账（半行防粘连、终态保护、`.done.json` 自动对账）
- `tests/test_cp_core.py`：纯标准库 `unittest` 回归测试
