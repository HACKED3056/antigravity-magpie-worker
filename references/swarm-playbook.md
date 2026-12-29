# `/swarm` 跨模块协同手册（按需读取）

仅在大型跨模块联动任务且已启用 `/swarm` 时读取本手册。

## 1. 触发红线与选型

- **触发红线**：仅在用户显式输入 `/swarm` 或当前会话已有活跃 swarm 时调用 `swarm` 工具；大型跨模块任务前主控可**主动建议用户输入 `/swarm`**。
- **单会话并行 `dispatch.ps1`**：各子模块文件互不重叠、接口已冻结（Wave 0），直接在同一回合发 2–4 路异步 `run_command`（加 `-SkipScopeCheck`，结束后统一核对总 `WriteScopes`），并在 `update_steps` 中**按模型逐行建进度项**。
- **`/swarm` 集群**：前后端/多服务在施工中需要频繁对齐契约、排查集成冲突，需要原生工位卡片进度展示，或各工位需要独立 Git 工作副本隔离。

## 2. 工位模板与隔离约定

- **协调者（Gemini Neon / Helium）**：先按 `swarm_pane` 写好目标与分组；负责展示 `update_steps` 待办面板、冻结公共契约、切分泳道、合并副本与最终决策。
- **施工工位**：使用 `workspace:"share"` 隔离独立工作副本，底层按特长在各自副本内调用 `dispatch.ps1 -Category ...`（如后端 `kimi-k3.2-flash`、前端 `kimi-k3.1-pro` + `minimax-m4`、侦察/单测 `deepseek-v4.1-flash-1214`、安全审计 `glm-5.4`）。
- **独立验收工位**：使用 `workspace:"inherit"`（`Gemini Helium`）只审 `git diff`、`ScopeCheck` 与真实测试输出，将精炼问题清单/结论发回留言板或协调者，绝不采信作者自评。

## 3. 共享留言板 `@` 契约对齐与回报

1. 开工前协调者在留言板贴出冻结的接口 Schema 与各自 `WriteScopes`。
2. 工位遇到接口字段或错误码歧义时，直接 `@` 对方工位与协调者对齐，禁止擅自改公共文件。
3. 完成施工后在留言板回报：`LaneId`、`SessionID`、改动文件清单、实际测试命令与结果、遗留风险。
4. 协调者验收通过后合并各 `workspace:"share"` 副本，刷新 `update_steps` 全部完成。

## 4. 并发上限与双层看门狗

- **防风控并发上限**：单批严格控制在 **2~4 路异构模型**（分散渠道），禁止无人值守无限重试。
- **第一层（硬超时）**：`dispatch.ps1 -TimeoutSec`（只读默认 `120s` / `kimi-k3.2` 施工 `600s` / 其余施工 `300s`），超时自动 `taskkill /T /F` 杀进程树、写 `timeout: true` 到台账并返回 **`ExitCode=124`**。
- **第二层（外层监控）**：`run_command` 设 `NotificationTimeoutSeconds`（略大于 `-TimeoutSec`）+ `/swarm` 的 `swarm_monitor` 检测停滞；一旦超时或卡死，统一上报协调者决定缩范围、换 `-Preset` 或跳过。
