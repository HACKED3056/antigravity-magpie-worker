---
name: verify-magpie-subagent
description: >-
  Verify magpie-subagent v1.5.0 (MCP stdio bridge + Windows Terminal launcher +
  ledger reconciliation) using isolated temp directories, stdlib unittest, and
  read-only JSON-RPC probes. Use when diagnosing, testing, or proving changes to
  magpie-subagent.
---

# Verify magpie-subagent

功能地图索引见 [features/README.md](features/README.md)。

## Launch
- `magpie-subagent` 为按需拉起的 MCP stdio 服务，无常驻守护进程。
- **隔离原则（必守）**：`MagpieRuntime.__init__()` 启动时会调用 `self.ledger.reconcile_orphans()`。自动化验证**必须**设置临时 `MAGPIE_JOBS_DIR`，禁止写入用户真实的 `magpie-jobs\ledger.jsonl` 或 `tiers.json`，也禁止弹出真实 Windows Terminal 窗口。
- 启动单次只读 stdio 探测（PowerShell 5.1）：
  ```powershell
  $plugin = "$env:USERPROFILE\.gemini\config\plugins\magpie-subagent"
  $env:MAGPIE_JOBS_DIR = Join-Path $env:TEMP ("verify-magpie-jobs-" + [guid]::NewGuid().ToString('N').Substring(0,8))
  New-Item -ItemType Directory -Force -Path $env:MAGPIE_JOBS_DIR | Out-Null
  $reqs = @(
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"verify","version":"1.0"}}}',
    '{"jsonrpc":"2.0","id":2,"method":"ping","params":{}}',
    '{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{}}'
  ) -join "`n"
  $reqs | python "$plugin\server.py"
  ```
- 就绪判据：退出码 `0`，返回 3 行 JSON-RPC，`serverInfo.version == "1.5.0"`，且 `tools/list` 含全部 6 个工具。

## Doctor
- 只读健康检查（检查 Python、插件目录、语法与版本号，不碰真实台账）：
  ```powershell
  $plugin = "$env:USERPROFILE\.gemini\config\plugins\magpie-subagent"
  python --version; python -c "import sys; sys.path.insert(0, r'$plugin'); import cp_tools_meta as m; print(m.SERVER_NAME, m.SERVER_VERSION, len(m.MCP_TOOLS), [t['name'] for t in m.MCP_TOOLS])"
  ```
- 通过标准：Python 3.10+，输出 `magpie-subagent-bridge 1.5.0 6 [...]`，退出码 `0`。

## Drive
- **协议层**：通过 PowerShell 管道向 `python server.py` 发送 JSON-RPC 行（带临时 `MAGPIE_JOBS_DIR`）。
- **状态与窗口层**：通过 `python -m unittest discover -s tests -p "test_*.py" -v`（测试内使用 `tempfile.TemporaryDirectory()` 与 `dry_run=True` / `mock`）。
- **实时网关可选探测**：仅当用户本地 Magpie（`http://127.0.0.1:3425/v1`）在线且需实测 `magpie_list_models` / `magpie_ask` 时执行。

## Evidence
- 证据目录：`$env:TEMP\verify-magpie-subagent-evidence-<runId>\`
- 证明标准：保留命令输出、退出码、JSON-RPC 响应原文及 `unittest` 汇总结果；不以“代码看起来对”代替实跑输出。

## Cleanup
- 仅删除本轮新建的临时 `MAGPIE_JOBS_DIR`，**严禁删除 Evidence 目录，严禁按进程名强杀 `python.exe`**：
  ```powershell
  if ($env:MAGPIE_JOBS_DIR -and $env:MAGPIE_JOBS_DIR.StartsWith($env:TEMP)) {
    Remove-Item -LiteralPath $env:MAGPIE_JOBS_DIR -Recurse -Force -ErrorAction SilentlyContinue
  }
  Remove-Item Env:MAGPIE_JOBS_DIR -ErrorAction SilentlyContinue
  ```

## Helpers
- 回归测试套件：`python -m unittest discover -s tests -p "test_*.py" -v`（cwd: `%USERPROFILE%\.gemini\config\plugins\magpie-subagent`）。
