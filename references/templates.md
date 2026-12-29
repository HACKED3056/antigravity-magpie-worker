# 结构化任务模板库（按需读取）

配合 `dispatch.ps1 -PromptFile <task.md>` 使用，避免命令行引号与编码问题。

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
3. 写完后在本会话内实际运行 Verification 命令并修复报错，直到退出码为 0。
## Verification
- <构建/测试命令>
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
3. 在本会话内实际运行 Verification 命令并修复报错，直到退出码为 0。
## Write Scopes
- <允许修改的目录/文件前缀>
## Verification
- <验证命令>
```

## Template C：重构与单测
```markdown
## Refactor Scope
- <目标文件/函数>
## Behavioral Invariants
- 对外 API 与行为保持不变。
## Tests to Add/Update
- <单测文件与覆盖场景>
## Check Steps
1. 核对改动文件全部位于 Write Scopes 内。
2. 保持代码完整，不写「系统截断/其余代码省略」等占位注释。
3. 在本会话内实际运行 Verification 命令并修复报错，直到退出码为 0。
## Write Scopes
- <允许修改的目录/文件前缀>
## Verification
- <测试命令>
```

## Template D：复用 Session 返工
```markdown
## Review Feedback
- <验收发现的具体问题 1>
- <验收发现的具体问题 2>
## Required Fix
- 仅修复以上问题，不要扩散改动。
## Verification
- <重新运行测试命令>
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
2. 写完后在本会话内实际运行 Verification 命令并修复报错，直到退出码为 0；不写「系统截断/其余代码省略」等占位注释。
3. 遇到架构歧义或阻塞时停止并简短报告。
## Verification
- <集成验证命令>
```

## Template F：只读侦察单（`-ReadOnly -Variant low`）
```markdown
## Recon Question
<需要弄清的问题>
## Read-Only Constraint
- 严禁修改/创建任何文件。
## Output Format
1. Key files (paths + line numbers)
2. Key symbols / call flow
3. Existing tests & exact test command
4. Risks / ambiguities
```

## Template G：多模型思路并排单（Read-Only Panel）
```markdown
## Problem Statement
<需要多模型并排会诊的问题 / 架构选型>
## Read-Only Constraint
- 只读分析，严禁修改或创建任何文件。
## Output Format (简洁、证据导向)
1. 推荐方案与核心理由（附关键权衡）
2. 至少 2 个边界条件或潜在故障模式
3. 最小可验证路径（如何用测试或实验证伪）
4. 对常见误区的一句提醒
```
