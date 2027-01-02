# MCP protocol and models

通过 MCP stdio 提供 `initialize`、`ping`、`tools/list` 握手，并暴露 `magpie_list_models` 与 `magpie_tier` 管理本地 Magpie 模型列表和三档路由配置。

## Sub-features

- `mcp-handshake`：返回协议版本、`magpie-subagent-bridge`、`1.6.0` 与 6 个注册工具。
- `models-list`：从 `MAGPIE_BASE_URL/models` 拉取并缓存（60s TTL）可用模型，支持 `query` 子串过滤与 `refresh`。
- `tier-crud`：支持 `magpie_tier` 的 `get`/`set`/`clear` 操作并持久化到 `tiers.json`。

## Source entry points

- `server.py`：`handle`、`dispatch_tool`、`main` — JSON-RPC stdio 路由与工具分发。
- `cp_tools_meta.py`：`SERVER_NAME`、`SERVER_VERSION`、`MCP_TOOLS` — 6 个工具 schema 与版本单一真相源。
- `cp_runner.py`：`MagpieRuntime.fetch_models`、`MagpieRuntime.resolve` — 模型拉取、60s 缓存与别名路由。
- `cp_tiers.py`：`TierStore`、`resolve_route` — 三档配置持久化与解析。
- `tests/test_cp_core.py`：`unittest` 套件 — 路由与工具 schema 回归测试。

## How to get to it (user POV)

- Antigravity / MCP 客户端调用 `initialize`、`ping`、`tools/list`。
- 调用 MCP 工具 `magpie_list_models`（参数：`query`、`refresh`）。
- 调用 MCP 工具 `magpie_tier`（参数：`action`、`tier`、`model`、`tiers`、`max_concurrent`、`default_backend`）。

## Driving it with PowerShell + stdio

Preconditions:

- 已设置隔离的 `$env:MAGPIE_JOBS_DIR`（位于 `$env:TEMP`）。
- `Doctor` 检查通过。

- **协议握手与工具清单**：通过管道发送 `initialize`、`ping`、`tools/list` 给 `python server.py`；退出码为 `0`，输出 3 行 JSON，`serverInfo.version` 为 `"1.6.0"`，工具名精确包含 `magpie_list_models`、`magpie_tier`、`magpie_ledger`、`magpie_ask`、`magpie_launch_window`、`magpie_status`。
- **三档配置回归**：在插件目录运行 `python -m unittest discover -s tests -p "test_*.py" -v`；退出码为 `0`，路由相关测试全部 `OK`。
- **Proof.** 将 JSON-RPC 原始输出与 `unittest` 输出保存至 `$env:TEMP\verify-magpie-subagent-evidence-<runId>\mcp-protocol.txt`。

## Gotchas

- `MagpieRuntime()` 在模块导入时即实例化（`RT = MagpieRuntime()`），未提前设置 `MAGPIE_JOBS_DIR` 会触碰用户真实 `magpie-jobs` 目录。
- `cp_tools_meta.py` 的 `default_backend` schema 枚举为 `["builtin", "opencode"]`，不含 `claude`；排查后端默认值问题时需核对该枚举。
- 无本地 Magpie 网关时 `magpie_list_models` 会抛出 `Cannot reach Magpie at ...`，此时标记网关实测为 `verified-unreachable`，不要误判为协议故障。
