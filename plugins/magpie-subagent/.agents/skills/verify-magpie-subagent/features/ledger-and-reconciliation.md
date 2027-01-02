# Ledger and reconciliation

`ledger.jsonl` 提供线程安全追加写、半行防粘连修复、首个 `end` 终态保护、外部窗口 `.done.json` 自动对账以及服务重启时的外部窗口防误杀保护。

## Sub-features

- `ledger-half-line`：上次崩溃留下无换行半行时，下次追加前自动补 `\n` 防止 JSON 粘连，读取时跳过坏行。
- `first-end-wins`：首个 `end` 事件锁定终态，后续重复 `end` 或迟到 `error` 不得覆盖。
- `done-reconcile`：`reconcile_window_tasks()` 扫描 `running` 且已有 `<job_id>.done.json` 的任务，按 `exit_code == 0` 收敛为 `done`，否则 `error`。
- `orphan-protect`：`reconcile_orphans()` 跳过 `tier` 以 `win:` 开头或存在 `<job_id>.task.md` 的未完成外部窗口任务，避免误标为 `interrupted`。

## Source entry points

- `cp_ledger.py`：`LedgerStore.append`、`reconcile_window_tasks`、`reconcile_orphans`、`read_entries` — 核心台账与对账状态机。
- `cp_runner.py`：`MagpieRuntime.status`、`_tail_lines` — 对账后拼接 `.done.json` 与 `.report.md` 尾部摘要。
- `server.py`：`dispatch_tool`（`magpie_ledger` / `magpie_status` 分支）。
- `tests/test_cp_core.py`：`TestLedgerStore` — 半行修复与终态保护回归测试。

## How to get to it (user POV)

- 调用 MCP 工具 `magpie_ledger`（可选：`limit`、`status_filter`）。
- 调用 MCP 工具 `magpie_status`（必填：`job_id`；可选：`tail_lines`，默认 `40`，范围 `0–200`）。

## Driving it with unittest + isolated stdio

Preconditions:

- 已设置隔离的 `$env:MAGPIE_JOBS_DIR`。
- `Doctor` 检查通过。

- **状态机回归**：运行 `python -m unittest discover -s tests -p "test_*.py" -v`；确认 `TestLedgerStore` 全部 `OK`。
- **空台账 stdio 查询**：向 `python server.py` 传入 `tools/call` `magpie_ledger`（`limit: 5`）；退出码 `0`，返回 `(empty)` 且 `isError: false`。
- **Proof.** 保存输出至 `$env:TEMP\verify-magpie-subagent-evidence-<runId>\ledger.txt`。

## Gotchas

- `reconcile_window_tasks()` 与 `reconcile_orphans()` 内部仅扫描 `read_entries(limit=500)`；若历史任务超过 500 条，极老的 `running` 记录可能不被自动扫描。
- `.done.json` 用 `utf-8-sig` 读取以兼容 PowerShell 5.1 `Set-Content -Encoding UTF8` 写入的 BOM。
- 仅修改 `.report.md` 而不写 `.done.json` 时，任务状态会保持 `running` 直到外部窗口退出。
