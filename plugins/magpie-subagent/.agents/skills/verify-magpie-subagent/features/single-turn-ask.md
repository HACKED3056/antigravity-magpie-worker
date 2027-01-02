# Single-turn ask

`magpie_ask` 通过纯标准库 HTTP 客户端调用本地 Magpie `POST /chat/completions` 执行单轮只读问答，不修改工作区文件，并将网关错误归一化为明确前缀。

## Sub-features

- `ask-routing`：支持按 `model`、`tier` 或默认模型解析，并透传 `system` 与 `temperature`。
- `ask-reasoning`：若响应包含 `reasoning_content`，用 `<reasoning>` 块回显，并附 token 用量。
- `ask-errors`：将 HTTP 429、401/403、其他 HTTP 错误、超时与连接失败分别映射为 `RATE_LIMITED`、`AUTH_ERROR`、`HTTP_ERROR`、`TIMEOUT`、`CONNECTION_ERROR`。

## Source entry points

- `server.py`：`dispatch_tool`（`magpie_ask` 分支）。
- `cp_runner.py`：`MagpieRuntime.ask`、`_chat_completion` — 请求组装、响应格式化与异常映射。

## How to get to it (user POV)

- 调用 MCP 工具 `magpie_ask`（必填：`prompt`；可选：`tier`、`model`、`system`、`temperature`）。

## Driving it with PowerShell + stdio

Preconditions:

- 已设置隔离的 `$env:MAGPIE_JOBS_DIR`。
- 实测成功问答需要本地 Magpie 网关（`http://127.0.0.1:3425/v1`）在线；无网关时仅可验证空 `prompt` 校验或报错路径。

- **空 prompt 防御**：向 `python server.py` 发送 `tools/call` `magpie_ask`（`prompt: ""`）；返回文本为 `ERROR: 'prompt' is required.`。
- **网关可达时的端到端问答**：发送 `prompt: "reply OK"`；返回头含 `[magpie_ask | model=...]` 与正文响应。
- **Proof.** 保存响应 JSON 至 `$env:TEMP\verify-magpie-subagent-evidence-<runId>\single-turn-ask.txt`。

## Gotchas

- `MagpieRuntime.ask` 使用 `stream: False` 同步等待，默认超时由 `MAGPIE_TIMEOUT` 控制（默认 `60` 秒）。
- `magpie_ask` 不写 `ledger.jsonl`，因此在 `magpie_ledger` 中看不到历史问答记录。
- 无本地网关时必须标记完整问答路径为 `verified-unreachable`，不要 Mock 掉 `_chat_completion` 冒充端到端已通。
