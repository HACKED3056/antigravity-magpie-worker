# 结构化任务模板库（按需读取）

配合 `dispatch.ps1 -PromptFile <task.md>` 使用，避免命令行引号与编码问题。批次完成后主控清理临时 `scratch/` 下的任务书。

## Template A：新功能开发
```markdown
## Goal
<一句话目标>
## Context & Files
- Target files: <文件路径>
- Reference: <参考实现 / 已冻结契约>
## Write Scopes
- <允许修改的目录/文件前缀>
## Constraints & Check Steps
1. 仅在 Write Scopes 内改动，不安装未授权依赖。
2. 保持代码完整可运行；不要省略代码或写入「系统截断/其余代码省略」等占位注释。
3. 单代码文件保持 `<20 KB`，超标按职责拆分。
4. 写完后在本会话内实际运行 Verification 命令并修复报错，直到退出码为 0。
## Verification
- <构建/测试命令>

## Delivery Output (严格 4 行，≤120 字，禁复述代码与长篇总结)
- 做了什么：<一句话结论>
- 改动文件：<路径列表（单代码文件保持 <20 KB，超标按职责拆分）>
- 验证证据：<实际执行的命令> → <通过数 / ExitCode=0>
- 未验证项：<原因；无则写「无」>
```

## Template B：定点修 Bug
```markdown
## Symptom
<报错信息与复现步骤>
## Root Cause Hypothesis / Location
- <文件:行号>
## Fix Steps
1. 用最小改动修复根因，并补充回归测试。
2. 保持文件完整，不写「系统截断/其余代码省略」等占位注释。
3. 单代码文件保持 `<20 KB`，超标按职责拆分。
4. 在本会话内实际运行 Verification 命令并修复报错，直到退出码为 0。
## Write Scopes
- <允许修改的目录/文件前缀>
## Verification
- <验证命令>

## Delivery Output (严格 4 行，≤120 字，禁复述代码与长篇总结)
- 做了什么：<一句话结论>
- 改动文件：<路径列表（单代码文件保持 <20 KB，超标按职责拆分）>
- 验证证据：<实际执行的命令> → <通过数 / ExitCode=0>
- 未验证项：<原因；无则写「无」>
```

## Template C：重构与单测（含 `prove-it` 反垃圾测试）
```markdown
## Refactor Scope
- <目标文件/函数>
## Behavioral Invariants
- 对外 API 与行为保持不变。
## Tests to Add/Update（prove-it 三类垃圾测试禁令）
- <单测文件与覆盖场景>
- 禁假装测试：严禁 Mock 掉被测核心存储或核心逻辑。
- 禁自己考自己：严禁照抄当前代码输出当断言（先独立推导预期值）。
- 禁死抠内部细节：只测外部可感知行为，不查私有变量名或内部调用次数。
## Check Steps
1. 核对改动文件全部位于 Write Scopes 内。
2. 保持代码完整，不写「系统截断/其余代码省略」等占位注释。
3. 单代码文件保持 `<20 KB`，超标按职责拆分。
4. 在本会话内实际运行 Verification 命令并修复报错，直到退出码为 0。
## Write Scopes
- <允许修改的目录/文件前缀>
## Verification
- <测试命令>

## Delivery Output (严格 4 行，≤120 字，禁复述代码与长篇总结)
- 做了什么：<一句话结论>
- 改动文件：<路径列表（单代码文件保持 <20 KB，超标按职责拆分）>
- 验证证据：<实际执行的命令> → <通过数 / ExitCode=0>
- 未验证项：<原因；无则写「无」>
```

## Template D：复用 Session 返工
```markdown
## Review Feedback
- <验收发现的具体问题 1>
- <验收发现的具体问题 2>
## Required Fix
- 仅修复以上问题，不要扩散改动；单代码文件保持 `<20 KB`，超标按职责拆分。
## Verification
- <重新运行测试命令>

## Delivery Output (严格 4 行，≤120 字，禁复述代码与长篇总结)
- 做了什么：<一句话结论>
- 改动文件：<路径列表（单代码文件保持 <20 KB，超标按职责拆分）>
- 验证证据：<实际执行的命令> → <通过数 / ExitCode=0>
- 未验证项：<原因；无则写「无」>
```

## Template E：OMO 复杂任务（`-Mode omo`）
```markdown
## Architecture Goal
<跨模块目标>
## Subtasks & Order
1. <子任务 1>
2. <子任务 2>
## Write Scopes
- <允许修改的目录/文件前缀>
## Check Steps
1. 按顺序完成以上子任务，改动保持在 Write Scopes 内。
2. 单代码文件保持 `<20 KB`，超标按职责拆分。
3. 写完后在本会话内实际运行 Verification 命令并修复报错，直到退出码为 0；不写「系统截断/其余代码省略」等占位注释。
4. 遇到架构歧义或阻塞时停止并简短报告。
## Verification
- <集成验证命令>

## Delivery Output (严格 4 行，≤120 字，禁复述代码与长篇总结)
- 做了什么：<一句话结论>
- 改动文件：<路径列表（单代码文件保持 <20 KB，超标按职责拆分）>
- 验证证据：<实际执行的命令> → <通过数 / ExitCode=0>
- 未验证项：<原因；无则写「无」>
```

## Template F：只读侦察单（`-ReadOnly -Variant low`）
```markdown
## Recon Question
<需要弄清的问题>
## Read-Only Constraint
- 严禁修改/创建任何文件（完成后引擎自动执行 git status 校验，须输出 READONLY_PASS）。
## Output Format
1. Key files (paths + line numbers)
2. Key symbols / call flow
3. Existing tests & exact test command
4. Risks / ambiguities
```

## Template G：多模型思路并排单（Read-Only Panel，含 `architect` 维度）
```markdown
## Problem Statement
<需要多模型并排会诊的问题 / 架构选型>
## Read-Only Constraint
- 只读分析，严禁修改或创建任何文件。
## Output Format (简洁、证据导向)
1. 推荐方案与核心理由（附关键权衡）
2. architect 稳妥选型维度：稳妥技术优先（boring technology，成熟生态优先于新潮框架），按用户管得过来的成本排序。
3. 运维与权属清单：明确列出需用户自行管理的密钥、权限、服务器与持续运维成本。
4. 至少 2 个边界条件或潜在故障模式；最小可验证路径（如何用测试或实验证伪）与常见误区提醒。
```

### 合成协议（`arena`: Base → Cross-Judge → Graft）
1. 通读所有候选方案，按 rubric 逐项评分并选出扩展性最干净的 1 份作为 **Base**。
2. 可选派 1 路异构只读裁判（与主控不同模型族）按路径标签交叉打分核验 Base 选择。
3. 从落选方案中仅手工嫁接（Graft）1–2 个高价值亮点，禁止机械拼接；若方案高度收敛直接采用共识，若严重发散说明前置问题定义不清，应重构问题重跑。
4. 合成结果须按 `prove-it` 验证。

## Template H：前端去 AI 味精修单（`de-slop`，配 `-Category visual` / `frontend-pro`）
```markdown
## Design Context
- 页面路径 / URL: <目标页面>
- 审美基准: 先读 DESIGN.md（若存在）；用户的每次审美纠正须追加沉淀到 DESIGN.md，避免重犯。
## Write Scopes
- <允许修改的前端文件/目录>
## 8 条减法清单（de-slop，只做减法与统一，不堆新装饰）
1. 删无信息眉标/药丸标签与重复说明文案。
2. 黑白灰为底，禁无故紫蓝渐变、毛玻璃、霓虹发光。
3. 正文与按钮禁 Emoji，图标统一使用单套图标库。
4. 卡片放平一层，无状态含义禁左侧彩色竖条。
5. 全页 ≤4 种字号且最小字号不低于 12px。
6. 内圆角 = 外圆角 − 内边距，保持同心几何关系。
7. 按钮写明确动作词（如「保存修改」），不写「点击这里/立即体验」等虚词。
8. 砍掉回弹、漂浮等纯装饰动画。
## Verification
- 用真浏览器走通交互，控制台零报错，确认无文字溢出/重叠，并截取精修前后对比截图。
- 单代码文件保持 `<20 KB`，超标按职责拆分。

## Delivery Output (严格 4 行结论 + 前后对比截图路径，禁长篇总结)
- 做了什么：<一句话减法结论 + 前后对比截图路径>
- 改动文件：<路径列表（单代码文件保持 <20 KB，超标按职责拆分）>
- 验证证据：<浏览器检查/构建命令> → <控制台 0 报错 / ExitCode=0>
- 未验证项：<原因；无则写「无」>
```

## Template I：外溢破坏半径实证单（`blast-radius`，配 `-Category audit` / `quick`）
```markdown
## Change Scope
- <diff / commit / 目标文件或 PR>
## Goal
找出 grep 搜不到的跨边界破坏（JSON/wire schema、DB/文件格式、生命周期/teardown、外部依赖版本行为、下游三跳），并实跑代码证明「唯一安全前提」。
## 1→5 级置信度梯子（标注每条事实停在哪一级）
1. 口头断言（单独无效）
2. 指向真实 `file:line`
3. 逐步推导坏路径不可达
4. 实跑小脚本或测试调用真实代码，出错即响亮失败
5. 在真实运行应用中复现
## Output Format
- **What it does**：变更实际改变了什么（含 diff 未明说的隐性变化）。
- **The one fact it's safe because of**：唯一安全前提 + 达到的梯子级别 + 实跑证明（未证明写 `unproven`）。
- **Risks**：每条含破坏机制、`file:line`、发生概率/影响与实跑证据。
- **Cleared**：已核查并排除的风险及原因。
```

## Template J：对抗性实证审查单（`interrogate`，配 `-Category audit` / `quick`）
```markdown
## Scope & Intent
- 范围：<diff / 文件 / 设计>
- 意图：<一句话复述用户目标>
## Adversarial Brief
- 目标是证伪/打穿该改动；严禁直接改产品代码。
- **只有附真实复现命令与失败输出的发现才存活**；未实跑的猜测、风格/命名挑刺与假设性风险一律丢弃。
- `no verified findings` 是完全合法的结果。
## Output Format
- **Intent**：意图复述。
- **Findings**：每条含标题、精确命令、实际输出、如何违背意图。
- **Dropped**：丢弃的猜测数量与原因。
## 主控核验
- 主控须逐条重跑报告中的命令：确实复现且违背意图才保留，否则丢弃并记录。
```

## Template K：只读注释与抑制符清道夫（`comment-sicko` / `no-comments`，配 `-Category audit -ReadOnly`）
```markdown
## Scope
- <目标文件或 diff>
## Read-Only Constraint
- 严禁修改应用代码（完成后须输出 `READONLY_PASS`）。
## 仅允许保留的 5 类注释（其余标 `MUST KILL`）
1. 法律或开源协议头。
2. 我们无法改变的外部依赖、平台、厂商或协议强制的非显而易见行为。
3. 纯格式抑制符（如 `prettier-ignore`；不含正确性/安全抑制符）。
4. 定义公共 API 契约的文档注释。
5. 解释代码无法表达的约束的 Issue / RFC 链接。
## 重点猎杀
- `eslint-disable`、`@ts-ignore`、`@ts-expect-error`、`# noqa`、`# type: ignore` 等抑制符：若规则保护正确性或安全，标 `MUST KILL`。
- `IMPORTANT` / `do not remove` / 长篇 workaround 辩解：先追踪被引用符号，仅外部不可改陷阱可留，其余标 `MUST KILL` 并建议改为类型、测试或 lint 硬约束。
## Output Format
- 扫描范围 / 建议删除计数 / `MUST KILL` 清单（每条一行：`file:line` + 符号 + 原因 + 建议编码方式）/ 豁免保留项。
```
