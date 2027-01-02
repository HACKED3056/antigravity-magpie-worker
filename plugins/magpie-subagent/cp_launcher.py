"""Launch an interactive external CLI agent (opencode / claude) in a visible
Windows Terminal window with an injected task brief and structured 5-section
report contract.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import uuid
from datetime import datetime
from pathlib import Path
from typing import Any


def _find_cli(cli: str) -> str:
    cli_low = cli.strip().lower()
    if cli_low == "opencode":
        custom = os.environ.get("MAGPIE_OPENCODE_BIN", "").strip()
        if custom:
            return custom
        npm_native = Path.home() / "AppData" / "Roaming" / "npm" / "node_modules" / "opencode-ai" / "bin" / "opencode.exe"
        if npm_native.is_file():
            return str(npm_native)
        for cand in ("opencode.exe", "opencode.cmd", "opencode.ps1", "opencode"):
            found = shutil.which(cand)
            if found:
                return found
        raise RuntimeError("opencode CLI not found in PATH.")
    if cli_low == "claude":
        custom = os.environ.get("MAGPIE_CLAUDE_BIN", "").strip()
        if custom:
            return custom
        for cand in ("claude.exe", "claude.cmd", "claude.ps1", "claude"):
            found = shutil.which(cand)
            if found:
                return found
        raise RuntimeError("claude CLI not found in PATH.")
    raise ValueError(f"Unsupported cli '{cli}'. Expected 'opencode' or 'claude'.")


def _ps_quote(value: str) -> str:
    return "'" + str(value).replace("'", "''") + "'"


def _clean_list(items: list[str] | None) -> list[str]:
    if not items:
        return []
    out: list[str] = []
    for item in items:
        text = str(item or "").strip()
        if text:
            out.append(text)
    return out


def _compute_effort_mode(cli_name: str, effort: str) -> str:
    if not effort:
        return "default"
    if cli_name == "claude":
        return "cli-flag"
    if cli_name == "opencode":
        return "prompt-only"
    return "default"


def _build_launch_ps1(
    *,
    task_id: str,
    cli: str,
    cli_bin: str,
    workspace: Path,
    agent: str,
    model: str,
    effort: str,
    effort_mode: str,
    task_file: Path,
    report_file: Path,
    done_file: Path,
) -> str:
    effort_note = f"（建议思考强度：{effort}，mode={effort_mode}；若是明确执行任务请直接落地，避免过度发散）" if effort else ""
    injected_prompt = (
        f"请先完整阅读任务书文件 {task_file} {effort_note}，严格按任务书的目标、写范围边界（write_scopes）与验收标准在当前工作区执行；"
        f"完成后请按 5 段式验收契约将执行报告写入 {report_file} 。"
    )
    agent_banner = f" | agent={agent}" if agent else ""
    lines = [
        "$ErrorActionPreference = 'Continue'",
        "[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)",
        f"Set-Location -LiteralPath {_ps_quote(str(workspace))}",
        f"$prompt = {_ps_quote(injected_prompt)}",
        f"$cliBin = {_ps_quote(cli_bin)}",
        f"Write-Host '=== Magpie External Agent ({cli}{agent_banner} | {model or 'default'} | effort={effort or 'default'} [{effort_mode}]) ===' -ForegroundColor Cyan",
        f"Write-Host 'Task ID    : {task_id}' -ForegroundColor DarkGray",
        f"Write-Host 'Task brief : {task_file}' -ForegroundColor DarkGray",
        f"Write-Host 'Report path: {report_file}' -ForegroundColor DarkGray",
        "Write-Host ''",
    ]

    if cli == "opencode":
        if effort:
            lines.append(f"Write-Host 'Tip: 建议思考强度={effort} ({effort_mode}；OpenCode TUI 可在底栏按需切换 variant)' -ForegroundColor Yellow")
        args_list = [_ps_quote(str(workspace))]
        if agent:
            args_list += ["'--agent'", _ps_quote(agent)]
        if model:
            args_list += ["'-m'", _ps_quote(model)]
        args_list += ["'--prompt'", "$prompt"]
        lines.append(f"& $cliBin {' '.join(args_list)}")
    else:
        args_list = []
        if model:
            args_list += ["'--model'", _ps_quote(model)]
        if effort:
            args_list += ["'--effort'", _ps_quote(effort)]
        args_list += ["$prompt"]
        lines.append(f"& $cliBin {' '.join(args_list)}")

    done_obj = (
        "@{{ "
        f"task_id = {_ps_quote(task_id)}; "
        f"cli = {_ps_quote(cli)}; "
        f"agent = {_ps_quote(agent)}; "
        f"model = {_ps_quote(model or '(default)')}; "
        f"effort = {_ps_quote(effort or '(default)')}; "
        f"effort_mode = {_ps_quote(effort_mode)}; "
        "exit_code = $rc; "
        "finished_at = (Get-Date -Format 'o'); "
        f"report_file = {_ps_quote(str(report_file))}; "
        f"report_exists = (Test-Path -LiteralPath {_ps_quote(str(report_file))}) "
        "}}"
    )
    lines += [
        "$rc = $LASTEXITCODE",
        f"Set-Content -LiteralPath {_ps_quote(str(done_file))} -Encoding UTF8 -Value ({done_obj} | ConvertTo-Json -Compress)",
        "Write-Host ''",
        "Write-Host ('=== 任务窗口已退出 (code=' + $rc + ')，可回到 Antigravity 让 Gemini 验收 ===') -ForegroundColor Green",
    ]
    return "\r\n".join(lines) + "\r\n"


def _build_task_doc(
    *,
    task_id: str,
    ws: Path,
    cli_name: str,
    agent: str,
    model: str,
    effort: str,
    effort_mode: str,
    write_scopes: list[str],
    lane_id: str,
    depends_on: list[str],
    allow_subdispatch: bool | None,
    report_file: Path,
    task: str,
) -> str:
    scopes_str = ", ".join(f"`{s}`" for s in write_scopes) if write_scopes else "`(未显式限制)`"
    deps_str = ", ".join(f"`{d}`" for d in depends_on) if depends_on else "`(无)`"
    if allow_subdispatch is True:
        subdispatch_str = "`允许`（可按需在写范围边界内进行 L2 二层派发，如 `oh-my-openagent`）"
    elif allow_subdispatch is False:
        subdispatch_str = "`禁止`（请直接在当前窗口完成，不要再派发子代理）"
    else:
        subdispatch_str = "`默认`（未显式禁用时，复杂子任务可按 CLI 默认策略使用 L2 派发，但不得越出 `write_scopes`）"

    return (
        f"# Magpie 委派任务书 ({task_id})\n\n"
        "## 执行契约头\n\n"
        f"- **任务 ID**: `{task_id}`\n"
        f"- **工作区**: `{ws}`\n"
        f"- **CLI**: `{cli_name}`\n"
        f"- **agent**: `{agent or '(default)'}`\n"
        f"- **模型**: `{model or '(default)'}`\n"
        f"- **effort**: `{effort or '(default)'}`\n"
        f"- **effort_mode**: `{effort_mode}`\n"
        f"- **write_scopes**: {scopes_str}\n"
        f"- **lane_id**: `{lane_id or '(none)'}`\n"
        f"- **depends_on**: {deps_str}\n"
        f"- **二层派发授权**: {subdispatch_str}\n"
        f"- **完成后报告输出路径**: `{report_file}`\n\n"
        "## 任务内容\n\n"
        f"{task}\n\n"
        "## 5 段式 `.report.md` 验收契约\n\n"
        f"完成后请将最终报告写入 `{report_file}`，并严格包含以下 5 个章节：\n\n"
        "1. **结论**：任务是否完成、核心结果一句话总结。\n"
        "2. **修改文件清单与写范围核对**：逐项列出新增/修改/删除的文件，并核对是否全部落在 `write_scopes` 内。\n"
        "3. **运行的测试与结果**：列出实际执行的命令、通过/失败情况与关键输出摘要。\n"
        "4. **遗留风险**：未覆盖的边界条件、待确认事项或后续建议（无则写“无”）。\n"
        "5. **越界说明**：如因阻塞或依赖必须改动 `write_scopes` 之外的文件，逐条说明原因与影响（无则写“无越界”）。\n"
    )


def launch_external_window(
    *,
    jobs_dir: Path,
    task: str,
    workspace: str,
    cli: str = "opencode",
    model: str = "",
    effort: str = "",
    title: str = "",
    agent: str = "",
    write_scopes: list[str] | None = None,
    lane_id: str = "",
    depends_on: list[str] | None = None,
    allow_subdispatch: bool | None = None,
    dry_run: bool = False,
) -> dict[str, Any]:
    task = str(task or "").strip()
    ws = Path(str(workspace or "").strip()).expanduser().resolve()
    if not task or not str(workspace or "").strip():
        raise ValueError("Both 'task' and 'workspace' are required.")
    if not ws.is_dir():
        raise ValueError(f"Workspace directory does not exist: {ws}")

    cli_name = str(cli or "opencode").strip().lower()
    if cli_name not in ("opencode", "claude"):
        raise ValueError(f"Unsupported cli '{cli}'. Expected 'opencode' or 'claude'.")
    try:
        cli_bin = _find_cli(cli_name)
    except RuntimeError:
        if not dry_run:
            raise
        cli_bin = cli_name

    prefix = os.environ.get("MAGPIE_OPENCODE_PREFIX", "").strip()
    eff_model = str(model or "").strip()
    if cli_name == "opencode" and eff_model and prefix and not eff_model.startswith(prefix):
        eff_model = f"{prefix}{eff_model}"

    eff_agent = str(agent or "").strip()
    eff_effort = str(effort or "").strip().lower()
    effort_mode = _compute_effort_mode(cli_name, eff_effort)
    eff_scopes = _clean_list(write_scopes)
    eff_lane_id = str(lane_id or "").strip()
    eff_depends_on = _clean_list(depends_on)

    tasks_dir = Path(jobs_dir) / "tasks"
    tasks_dir.mkdir(parents=True, exist_ok=True)
    task_id = f"{datetime.now().strftime('%H%M%S')}-{uuid.uuid4().hex[:6]}"
    task_file = tasks_dir / f"{task_id}.task.md"
    report_file = tasks_dir / f"{task_id}.report.md"
    done_file = tasks_dir / f"{task_id}.done.json"
    ps1_file = tasks_dir / f"{task_id}.launch.ps1"

    task_doc = _build_task_doc(
        task_id=task_id,
        ws=ws,
        cli_name=cli_name,
        agent=eff_agent,
        model=eff_model,
        effort=eff_effort,
        effort_mode=effort_mode,
        write_scopes=eff_scopes,
        lane_id=eff_lane_id,
        depends_on=eff_depends_on,
        allow_subdispatch=allow_subdispatch,
        report_file=report_file,
        task=task,
    )
    task_file.write_text(task_doc, encoding="utf-8")

    ps1_content = _build_launch_ps1(
        task_id=task_id,
        cli=cli_name,
        cli_bin=cli_bin,
        workspace=ws,
        agent=eff_agent,
        model=eff_model,
        effort=eff_effort,
        effort_mode=effort_mode,
        task_file=task_file,
        report_file=report_file,
        done_file=done_file,
    )
    # UTF-8 with BOM so Windows PowerShell 5.1 reads Chinese reliably
    ps1_file.write_text(ps1_content, encoding="utf-8-sig")

    win_title = title.strip() or f"Magpie · {cli_name} · {eff_model or 'default'}"
    wt_bin = shutil.which("wt.exe") or shutil.which("wt")
    if wt_bin:
        launch_cmd = [
            wt_bin,
            "new-tab",
            "--title",
            win_title,
            "-d",
            str(ws),
            "powershell.exe",
            "-NoExit",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(ps1_file),
        ]
    else:
        launch_cmd = [
            "powershell.exe",
            "-NoExit",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            str(ps1_file),
        ]

    if not dry_run:
        creationflags = getattr(subprocess, "CREATE_NEW_CONSOLE", 0) if not wt_bin else 0
        subprocess.Popen(launch_cmd, cwd=str(ws), creationflags=creationflags)

    return {
        "task_id": task_id,
        "cli": cli_name,
        "agent": eff_agent,
        "model": eff_model or "(default)",
        "effort": eff_effort or "(default)",
        "effort_mode": effort_mode,
        "write_scopes": eff_scopes,
        "lane_id": eff_lane_id,
        "depends_on": eff_depends_on,
        "allow_subdispatch": allow_subdispatch,
        "workspace": str(ws),
        "task_file": str(task_file),
        "report_file": str(report_file),
        "done_file": str(done_file),
        "launcher_script": str(ps1_file),
        "terminal": "wt" if wt_bin else "powershell",
        "launch_cmd": launch_cmd,
    }
