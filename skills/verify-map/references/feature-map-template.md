# Feature Map Templates（Antigravity + Windows）

生成项目级功能地图时按以下骨架填充，所有路径、命令、选择器与环境变量必须来自真实仓库，不留占位符。

## 1. `verify-<app>/SKILL.md` 骨架

```markdown
---
name: verify-<app>
description: >-
  Verify <app> (<surface>) end-to-end using <harness> and the maintained feature
  map. Use when testing, diagnosing, or proving changes to <app>.
---

# Verify <app>

功能地图索引见 [features/README.md](features/README.md)。

## Launch
- 启动命令（PowerShell 5.1，使用独立临时数据目录/端口）：
  `<exact command>`
- 就绪判据（真正可用，而非仅端口监听）：`<log line / health endpoint / exit code>`
- 短期 CLI / MCP stdio：无常驻服务，每次驱动在独立进程或临时目录中运行。

## Doctor
- 只读健康检查命令：
  `<exact read-only command>`
- 通过标准：`<version / path / owner / auth>`

## Drive
- 驱动方式：`<Antigravity browser subagent / Chrome DevTools MCP / PowerShell / python unittest>`
- 稳定句柄规范：优先 ARIA role+name / `data-testid` / 路由 / CLI 参数 / JSON 字段，不用坐标。

## Evidence
- 证据目录：`$env:TEMP\verify-<app>-evidence-<runId>\`
- 证明标准：走真实用户路径；保留动作与结果；变更操作做第二次只读回读。

## Cleanup
- 仅停止本轮启动的 PID / 删除临时运行目录，**严禁按进程名强杀，严禁删除 Evidence 目录**。
  `<exact cleanup command>`

## Helpers
- `<script path>`: `<exact invocation>`（无 helper 则写「无」）。
```

## 2. `features/README.md` 骨架

```markdown
# <App> verification map

本目录是验证与排障 `<app>` 用户可见行为的维护源。驱动或定位问题前先读本索引，再打开对应功能卡片。

## Baseline preconditions
- <启动地址 / 隔离目录 / 必需环境变量 / 测试数据>
- 每次驱动前运行 Doctor，不驱动非本轮启动的实例。

## Driving conventions
- 优先使用稳定句柄（ARIA role/name、CLI flag、JSON key）。
- 变更操作完成后清理测试数据，**但保留 Evidence 证据文件**。
- 在 Windows PowerShell 5.1 下执行，使用 `;` 分隔命令，不使用 `&&` / `||`。

## Proof and skip reporting
- UI 证明：ARIA 快照/关键状态截图 + 控制台 0 报错。
- CLI / MCP 证明：命令、stdout/stderr、退出码与关键 JSON 字段。
- 无法触达的路径报告为 `verified-unreachable`，注明尝试的命令与缺失前置条件；不得用另一入口冒充已验证。

## Feature entry contract
每份功能卡片以 H1 标题 + 一句话用户可见描述开头，固定包含以下 5 个 H2（顺序不变）：
1. `Sub-features`：短 ID + 一句话行为。
2. `Source entry points`：关键入口文件/路由/函数（仅锚点，不写长篇实现）。
3. `How to get to it (user POV)`：全部用户入口。
4. `Driving it with <harness>`：以 `Preconditions:` 开头，每步配动作、精确命令与可观测结果。
5. `Gotchas`：易踩陷阱与前置条件坑。

## Features
- [<Feature A>](./feature-a.md) — <一句话覆盖范围>
```

## 3. `features/<feature>.md` 骨架（5 个 H2 固定顺序）

```markdown
# <Feature name>

<一句话说明用户用这个功能能做什么、看到什么结果。>

## Sub-features

- `<id-open>`：<子能力 1 一句话说明>
- `<id-error>`：<异常/边界子能力一句话说明>

## Source entry points

- `<path/to/router_or_cli.py>`：`<entry_func>` — <入口职责>
- `<path/to/core_module.py>`：`<core_func>` — <核心职责>
- `<path/to/test_file.py>`：`<TestClass>` — <现有回归测试>

## How to get to it (user POV)

- Web/UI：点击工具栏 `<Button Name>` 或按 `<Shortcut>`。
- CLI/MCP：调用 `<command or tool_name>`。

## Driving it with <harness>

Preconditions:

- <隔离目录/前置数据/环境变量>
- Doctor 检查通过。

- **<动作标签 1>（Web 示例）**：点击按钮 `<Name>`。通过 `browser` 子代理定位 ARIA role=`button`、name=`<Name>` 并截图；结果应出现 `<expected text>`，控制台 0 报错。
- **<动作标签 2>（CLI/MCP 示例）**：运行 `<exact powershell command>`；退出码为 `0`，stdout JSON 包含 `<expected key/value>`。
- **Proof.** 将输出/截图写入 `$env:TEMP\verify-<app>-evidence-<runId>\<feature>\`。

## Gotchas

- <例如：输入框聚焦时快捷键会输入字符而非触发弹窗。>
- <例如：状态提示出现≠持久化成功，必须从列表/磁盘重新回读验证。>
```
