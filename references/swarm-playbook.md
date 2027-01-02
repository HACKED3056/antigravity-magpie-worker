# `/swarm` 跨模块协同手册（按需读取）

仅在大型跨模块联动任务且已启用 `/swarm` 时读取本手册。所有路径与示例严禁硬编码具体用户名，统一使用 `%USERPROFILE%` 或 `$env:USERPROFILE`。

## 1. 触发红线与选型

- **触发红线**：仅在用户显式输入 `/swarm` 或当前会话已有活跃 swarm 时调用 `swarm` 工具；大型跨模块任务前主控可**主动建议用户输入 `/swarm`**。
- **单会话并行 `dispatch.ps1`**：各子模块文件互不重叠、接口已冻结（Wave 0），直接在同一回合发 2–4 路异步 `run_command`（加 `-SkipScopeCheck`，结束后统一核对总 `WriteScopes`），并在 `update_steps` 中**按模型逐行建进度项**。
- **`/swarm` 集群**：前后端/多服务在施工中需要频繁对齐契约、排查集成冲突，需要原生工位卡片进度展示，或各工位需要独立 Git 工作副本隔离。

## 2. 工位模板、编码强制下沉与隔离约定

- **协调者（Gemini Neon / Helium）**：先按 `swarm_pane` 写好目标与分组；负责展示 `update_steps` 待办面板、冻结公共契约、切分泳道、合并副本与最终决策。
- **施工工位（编码强制下沉）**：使用 `workspace:"share"` 隔离独立工作副本。**任何 >50 行或整模块实现必须下沉调用 `dispatch.ps1`**（`-Category backend` / `frontend-pro` / `visual` 等）；Gemini 工位只做契约对齐、组装校验与跑测，不手写大段业务代码。隔离目录使用 `$env:USERPROFILE\.omo-ds` 或 `%USERPROFILE%` 下路径。
- **独立验收工位**：使用 `workspace:"inherit"`（`Gemini Helium`）只审 `git diff`、`ScopeCheck`（及 `READONLY_PASS`）与真实测试输出，将精炼问题清单发回协调者，绝不采信作者自评。

## 3. 共享留言板 `@` 契约对齐与 4 行 `prove-it` 回报

1. 开工前协调者在留言板贴出冻结的接口 Schema 与各自 `WriteScopes`。
2. 工位遇到接口字段或错误码歧义时，直接 `@` 对方工位与协调者对齐，禁止擅自改公共文件。
3. 完工后在留言板统一按 **4 行 `prove-it` 证据格式**回报（可首行附 `LaneId`/`SessionID` 标签），禁止长篇总结：
```markdown
- 做了什么：(<LaneId>/<SessionID>) <一句话结论>
- 改动文件：<路径列表（单代码文件 <20 KB，超标按职责拆分）>
- 验证证据：<实跑测试命令> → <通过数 / ExitCode=0>（UI 改动附真浏览器截图路径）
- 未验证项：<遗留风险或原因；无则写「无」>
```
4. 协调者验收通过后合并各 `workspace:"share"` 副本，刷新 `update_steps` 全部完成，并清理临时 `scratch/` 中的 `-PromptFile`。

## 4. 并发上限与双层看门狗

- **防风控并发上限**：单批严格控制在 **2~4 路异构模型**（分散渠道），禁止无人值守无限重试。
- **第一层（硬超时）**：`dispatch.ps1 -TimeoutSec`（只读默认 `120s` / `kimi-k3.2` 施工 `600s` / 其余施工 `300s`），超时自动杀进程树并返回 **`ExitCode=124`**。
- **第二层（外层监控）**：`run_command` 设 `NotificationTimeoutSeconds`（略大于 `-TimeoutSec`）+ `swarm_monitor` 检测停滞；一旦超时或卡死，统一上报协调者决定缩范围、换 `-Preset` 或跳过。
