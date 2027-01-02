---
name: verify-map
description: >-
  Generate, maintain, and use a project-local verification skill and feature map
  (功能地图) so agents can launch, health-check, drive, localize bugs via source
  entry points, and prove real user-facing behavior without guessing. Use when
  asked to create a feature map or verification skill, audit/maintain one
  against code drift, or troubleshoot/verify a repo that already has a feature map.
---

# Verify Map（功能地图与实证验收）

为项目建立一份面向冷启动 AI 的「**验证技能 + 功能地图**」：把每个用户功能的子能力、源码入口锚点、全部用户入口、精确驱动步骤和历史 Gotchas 收拢在一起，让后续代理排障不靠猜、验收有实证、巡检防漂移。

模板骨架见 [references/feature-map-template.md](references/feature-map-template.md)。

## 默认目录

- **首选（Antigravity 自动发现）**：`<repo>/.agents/skills/verify-<app>/`（含 `SKILL.md` 与 `features/README.md` + `features/<feature>.md`）。
- **备选（纯文档诉求）**：用户明确要求不注册为工作区 Skill 时，放在 `<repo>/docs/feature-map/`。

## Mode A — Generate（生成功能地图与验证技能）

1. **先采访仓库，再问用户**（只问源码里看不到的）：
   - **Surface**：用户实际接触什么（Web UI / CLI / TUI / Desktop / API / MCP / 库）？
   - **Run**：本地如何启动到**真正可用**（含迁移/seed/环境变量/端口）？若当前检出无法构建或启动，先修或如实报告，不基于坏基线写文档。
   - **Drive**：优先复用现有 harness（Playwright/pytest/unittest/expect/curl/MCP stdio），否则选通用方式（Web 用 Antigravity `browser` 子代理或 Chrome DevTools MCP，CLI/MCP 用 PowerShell 5.1）。
   - **Observe**：能捕获什么证据（截图、ARIA 快照、stdout/stderr、退出码、JSON-RPC 响应、写入文件/数据库二次回读）。
   - **Isolate**：能否多实例隔离运行（独立端口/临时数据目录）？不能则在技能里明令禁止并发双驱。
2. **生成 `verify-<app>/SKILL.md`**（含 YAML frontmatter + 6 段，全部落到真实命令，不留占位符）：
   - `Launch`：从空数据目录启动到可用状态的精确命令与就绪判据（就绪 ≠ 进程刚起来）。
   - `Doctor`：一条只读命令判断「当前实例值不值得驱动」（进程/版本/端口归属/鉴权/依赖）。
   - `Drive`：用稳定句柄（ARIA role/name、路由、CLI 参数、JSON 字段）而非坐标或 Tab 顺序。
   - `Evidence`：明确存证目录与证明标准——走真实用户路径、捕获动作+结果+副作用二次回读；dry-run 须实测其确实未写磁盘/联网。
   - `Cleanup`：只杀本轮自己启动的进程/临时目录，**严禁按进程名强杀，严禁删除 Evidence 证据目录**。
   - `Helpers`：若附带脚本，必须在正文写明精确调用方式（Windows PowerShell 5.1 语法，不用 `&&`/`||`）。
3. **播种 `features/` 功能地图**：
   - 生成 `features/README.md` 与首批 3–5 个核心用户功能卡片 `features/<feature>.md`。
   - 每份卡片严格按 **5 个 H2**（顺序固定）：
     1. `Sub-features`（短 ID + 一句话用户可见预期）
     2. `Source entry points`（关键入口文件/路由/主函数，**只写锚点不写实现长文**，专供排障秒定位）
     3. `How to get to it (user POV)`（列出**全部**用户入口：按钮/快捷键/CLI/API/MCP 工具）
     4. `Driving it with <harness>`（以 `Preconditions:` 开头，每步写「动作 → 精确命令 → 可观测结果」）
     5. `Gotchas`（易踩陷阱、焦点冲突、缺前置条件必须报失败而非降级跳过）
4. **交付前必须实跑自证（Prove before handoff）**：
   - 按新生成的指令端到端跑通 1 次：`Launch → Doctor → Drive 1 个功能卡片 → 采集 Evidence → Cleanup → 确认 Evidence 仍存在`。
   - 失败迭代也要跑 `Cleanup`，不留孤儿进程；未实跑过的草稿不算交付。

## Mode B — Maintain（保鲜巡检防漂移）

- **编辑边界**：仅修改验证技能目录本身（`SKILL.md`、`features/` 与其自有 helper 脚本），**严禁在巡检时改产品代码**。
- **结果三选一**：`clean`（无须改动）/ `changed`（已修地图或脚手架）/ `blocked`（被前置条件或环境阻塞）。
- **固定流程**：
  0. 定位目标（`.agents/skills/verify-*/` 或 `docs/feature-map/`）；多个候选先问用户。
  1. **索引卫生**：核对 `features/README.md` 与同级卡片是否缺漏、多余、重复或死链。
  2. **Source Wave（并行只读比对）**：按功能卡片并发派发只读侦察（推荐 `deepseek-worker` `dispatch.ps1 -Category quick -ReadOnly`，确保 `READONLY_PASS`）。每路核对 `Source entry points`、标记疑似漂移（附 `file:line`）并返回 1 条精简实跑 recipe。
  3. **汇总与查漏**：合并重叠 recipe，顺便扫近期 `git` 变更看有无新增用户入口漏登地图。
  4. **Live Pass（主控串行实跑）**：坚守 3 条不变量——(1) 首驱前、新会话前、任意失败后必先跑 `Doctor`；(2) 每次 `Cleanup` 后确认 Evidence 仍在；(3) 失败残留当场清理。
  5. **严格三分流（Triage）**：
     - **`doc drift`**（地图与现状不符）→ 更新地图；
     - **`harness gap`**（功能正常但脚本驱不动）→ 修 helper 并**重新实跑**；
     - **`product bug`**（功能真坏了）→ **严禁改地图掩盖**，原样报告给用户。

## Mode C — Diagnose & Verify（按图找问题与验收）

在任何已有 `.agents/skills/verify-*/features/README.md`（或 `docs/feature-map/README.md`）的仓库排障或验收时：
1. 先读 `features/README.md` 索引，定位受影响的功能卡片。
2. 直接按卡片的 `Source entry points` 切入源码定位，不盲目满仓猜。
3. 核对 `How to get to it (user POV)` 列出的**全部**入口，不因某个入口好测就跳过其他入口。
4. 按 `Driving it` 复现/验证，并对照 `Gotchas` 规避已知陷阱；缺前置条件如实上报 `verified-unreachable`，不弱化断言。
