# Window launch and scopes

`magpie_launch_window` 默认以 `cli="auto"` 优先检测并启动 `agy.exe`（须同时存在 `magpie-settings.json`），缺失时显式回落 `opencode` / `claude` 并输出 `[cli-fallback-notice]`（绝不静默下载 CLI）。同时生成带执行契约头的 `.task.md`、UTF-8 BOM 编码的 `.launch.ps1` 与 5 段式 `.report.md` 契约，并检测同工作区运行中任务的 `write_scopes` 重叠。

## Sub-features

- `cli-auto-fallback`：`cli="auto"` 优先 `agy`；缺失 `agy.exe` 或 `magpie-settings.json` 时按 `opencode` → `claude` 回落并输出 `[cli-fallback-notice]`；全部缺失则报错并给出手动安装指引。
- `task-contract`：写入 `.task.md` 契约头（`task_id`、`workspace`、`cli`、`agent`、`model`、`effort`、`effort_mode`、`write_scopes`、`lane_id`、`depends_on`、二层派发授权）与 5 段式报告要求。
- `effort-mode`：`agy` 与 `claude` 走 `cli-flag`（`--effort`，`agy` 自动将 `minimal` 映射为 `low`），`opencode` 走 `prompt-only`（提示注入），未传 `effort` 为 `default`。
- `scope-overlap-warn`：启动前检测同工作区 `running` 任务的 `write_scopes` 前缀重叠，命中时输出 `[scope-overlap-warning]` 且 fail-open 不阻塞启动。
- `passthrough-model`：不在 Magpie `/v1/models` 中的 CLI 原生模型 ID 允许透传，并记录 `route_notice`。

## Source entry points

- `cp_runner.py`：`MagpieRuntime.launch_window`、`find_scope_overlaps`、`_paths_overlap` — 路由解析、重叠告警与台账登记。
- `cp_launcher.py`：`launch_external_window`、`resolve_cli`、`_build_task_doc`、`_build_launch_ps1`、`_compute_effort_mode`、`_cli_install_hint` — CLI 探测回落、脚本与任务书生成及终端拉起。
- `server.py`：`dispatch_tool`（`magpie_launch_window` 分支）— 参数白名单透传。
- `tests/test_cp_core.py`：`launch_external_window` 与 `find_scope_overlaps` 相关用例。

## How to get to it (user POV)

- 调用 MCP 工具 `magpie_launch_window`（必填：`task`、`workspace`；可选：`cli`、`tier`、`model`、`effort`、`title`、`agent`、`write_scopes`、`lane_id`、`depends_on`、`allow_subdispatch`）。
- 人类用户在打开的 Windows Terminal 标签页查看实时 TUI 进度，完成后回到 Antigravity 验收 `.report.md`。

## Driving it with unittest (dry-run)

Preconditions:

- Python 3.10+ 可用，`Doctor` 检查通过。
- 自动化验证不弹窗，使用 `dry_run=True` 与临时 `jobs_dir`。

- **契约头、BOM 与重叠告警回归**：在插件目录运行 `python -m unittest discover -s tests -p "test_*.py" -v`；核对 `launch_external_window` 生成文件、`effort_mode` 与 `find_scope_overlaps` 用例全部 `OK`。
- **Proof.** 保存 `unittest` 完整输出至 `$env:TEMP\verify-magpie-subagent-evidence-<runId>\window-launch.txt`。

## Gotchas

- `.launch.ps1` 必须以 `utf-8-sig`（带 BOM）写入，否则 Windows PowerShell 5.1 解析中文提示词会乱码。
- `find_scope_overlaps` 是 fail-open 设计：内部异常被吞掉并返回空列表，排查“为何没报重叠”时需先检查两条任务的 `workspace` 归一化路径与 `status == "running"`。
- 真实弹窗启动依赖 `wt.exe`（缺失时回落 `powershell.exe` + `CREATE_NEW_CONSOLE`）以及本机 `opencode` / `claude` 可执行文件。
