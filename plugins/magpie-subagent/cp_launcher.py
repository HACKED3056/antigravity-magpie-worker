"""Launch an interactive external CLI agent (agy / opencode / claude) in a
visible Windows Terminal window with an injected task brief and structured
5-section report contract. Defaults to `agy` (Antigravity CLI) when available
and configured, falls back transparently to `opencode` / `claude` with a clear
notice, and never silently auto-downloads missing CLIs.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import uuid
from datetime import datetime
from pathlib import Path
from typing import Any


def _find_agy_settings() -> Path:
    custom = os.environ.get("MAGPIE_AGY_SETTINGS", "").strip()
    if custom:
        return Path(custom).expanduser()
    return Path.home() / ".gemini" / "antigravity-cli" / "magpie-settings.json"


def _find_cli_optional(cli_name: str) -> str | None:
    if cli_name == "agy":
        custom = os.environ.get("MAGPIE_AGY_BIN", "").strip()
        if custom:
            return custom if Path(custom).is_file() else None
        local_bin = Path.home() / "AppData" / "Local" / "Programs" / "antigravity-cli" / "agy.exe"
        if local_bin.is_file():
            return str(local_bin)
        for cand in ("agy.exe", "agy.cmd", "agy"):
            found = shutil.which(cand)
            if found:
                return found
        return None
    if cli_name == "opencode":
        custom = os.environ.get("MAGPIE_OPENCODE_BIN", "").strip()
        if custom:
            return custom if Path(custom).is_file() else None
        npm_native = Path.home() / "AppData" / "Roaming" / "npm" / "node_modules" / "opencode-ai" / "bin" / "opencode.exe"
        if npm_native.is_file():
            return str(npm_native)
        for cand in ("opencode.exe", "opencode.cmd", "opencode.ps1", "opencode"):
            found = shutil.which(cand)
            if found:
                return found
        return None
    if cli_name == "claude":
        custom = os.environ.get("MAGPIE_CLAUDE_BIN", "").strip()
        if custom:
            return custom if Path(custom).is_file() else None
        for cand in ("claude.exe", "claude.cmd", "claude.ps1", "claude"):
            found = shutil.which(cand)
            if found:
                return found
        return None
    return None


def _cli_install_hint(kind: str, settings_path: Path | None = None) -> str:
    sp = str(settings_path or _find_agy_settings())
    if kind == "agy":
        return (
            "未自动下载或修改任何 CLI。启用默认 agy 引擎：\n"
            "  1. 安装 Antigravity CLI（确保 agy.exe 在 %LOCALAPPDATA%\\Programs\\antigravity-cli\\agy.exe 或 PATH 中）；\n"
            f"  2. 准备 Magpie 映射配置：{sp}（可参考仓库 examples/magpie-settings.example.json）。"
        )
    if kind == "opencode":
        return "未自动下载 CLI。如需使用 opencode 备选，请手动运行：npm install -g opencode-ai"
    if kind == "claude":
        return "未自动下载 CLI。如需使用 claude 备选，请手动运行：npm install -g @anthropic-ai/claude-code"
    return (
        "未检测到任何可用的外部 CLI（已禁止静默自动下载）：\n"
        f"  - 首选（默认）安装 Antigravity CLI (agy.exe) 并配置 {sp}（参考 examples/magpie-settings.example.json）；\n"
        "  - 备选手动安装 OpenCode：npm install -g opencode-ai\n"
        "  - 备选手动安装 Claude Code：npm install -g @anthropic-ai/claude-code"
    )


def resolve_cli(cli: str = "auto", dry_run: bool = False) -> tuple[str, str, str, str]:
    """Return (effective_cli, cli_bin, agy_settings_path, fallback_notice)."""
    req = str(cli or "auto").strip().lower()
    if req not in ("auto", "agy", "opencode", "claude"):
        raise ValueError(f"Unsupported cli '{cli}'. Expected 'auto', 'agy', 'opencode', or 'claude'.")

    settings_path = _find_agy_settings()
    settings_ok = settings_path.is_file()
    agy_bin = _find_cli_optional("agy")
    agy_missing: list[str] = []
    if not agy_bin:
        agy_missing.append("未找到 agy.exe")
    if not settings_ok:
        agy_missing.append(f"未找到配置文件 {settings_path}")

    if req == "auto":
        if agy_bin and settings_ok:
            return ("agy", agy_bin, str(settings_path), "")
        reason = "；".join(agy_missing)
        for fallback in ("opencode", "claude"):
            fb_bin = _find_cli_optional(fallback)
            if fb_bin:
                notice = (
                    f"默认 agy 不可用（{reason}），已显式回落到 {fallback}；"
                    f"未自动下载 CLI。如需启用 agy，请先安装 agy.exe 并配置 {settings_path}。"
                )
                return (fallback, fb_bin, "", notice)
        if dry_run:
            return ("agy", "agy", str(settings_path), f"dry-run fallback: {reason}")
        raise RuntimeError(f"无可用外部 CLI（默认 agy：{reason}）。\n{_cli_install_hint('all', settings_path)}")

    if req == "agy":
        if agy_bin and settings_ok:
            return ("agy", agy_bin, str(settings_path), "")
        if dry_run:
            return ("agy", agy_bin or "agy", str(settings_path), f"dry-run: {'；'.join(agy_missing)}")
        raise RuntimeError(
            f"指定 cli='agy' 但当前不可用（{'；'.join(agy_missing)}）。\n"
            f"{_cli_install_hint('agy', settings_path)}\n"
            "  或者显式改传 cli='auto' / cli='opencode' / cli='claude'。"
        )

    cli_bin = _find_cli_optional(req)
    if cli_bin:
        return (req, cli_bin, "", "")
    if dry_run:
        return (req, req, "", f"dry-run: 未找到 {req}")
    raise RuntimeError(f"指定 cli='{req}' 但未找到可执行文件。\n{_cli_install_hint(req, settings_path)}")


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
    if cli_name in ("agy", "claude"):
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
    agy_settings: str = "",
    base_url: str = "",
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

    if cli == "agy":
        gemini_base = (base_url or "http://127.0.0.1:3425/v1").rstrip("/")
        if gemini_base.endswith("/v1"):
            gemini_base = gemini_base[:-3]
        lines.append("$env:GEMINI_API_KEY = 'magpie'")
        lines.append(f"$env:GOOGLE_GEMINI_BASE_URL = {_ps_quote(gemini_base)}")
        args_list: list[str] = []
        if agy_settings:
            args_list += ["'--settings'", _ps_quote(agy_settings)]
        if agent:
            args_list += ["'--agent'", _ps_quote(agent)]
        if model:
            args_list += ["'--model'", _ps_quote(model)]
        if effort:
            agy_effort = "low" if effort == "minimal" else effort
            args_list += ["'--effort'", _ps_quote(agy_effort)]
        args_list += ["'-i'", "$prompt"]
        lines.append(f"& $cliBin {' '.join(args_list)}")
    elif cli == "opencode":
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
        subdispatch_str = "`允许`（可按需在写范围边界内进行 L2 二层派发）"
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
    cli: str = "auto",
    model: str = "",
    effort: str = "",
    title: str = "",
    agent: str = "",
    write_scopes: list[str] | None = None,
    lane_id: str = "",
    depends_on: list[str] | None = None,
    allow_subdispatch: bool | None = None,
    base_url: str = "",
    dry_run: bool = False,
) -> dict[str, Any]:
    task = str(task or "").strip()
    ws = Path(str(workspace or "").strip()).expanduser().resolve()
    if not task or not str(workspace or "").strip():
        raise ValueError("Both 'task' and 'workspace' are required.")
    if not ws.is_dir():
        raise ValueError(f"Workspace directory does not exist: {ws}")

    cli_requested = str(cli or "auto").strip().lower()
    cli_name, cli_bin, agy_settings, fallback_notice = resolve_cli(cli_requested, dry_run=dry_run)

    prefix = os.environ.get("MAGPIE_OPENCODE_PREFIX", "").strip()
    eff_model = str(model or "").strip()
    if cli_name in ("agy", "opencode") and eff_model and prefix and not eff_model.startswith(prefix):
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
        agy_settings=agy_settings,
        base_url=base_url,
    )
    # UTF-8 with BOM so Windows PowerShell 5.1 reads Chinese reliably
    ps1_file.write_text(ps1_content, encoding="utf-8-sig")

    win_title = title.strip() or f"Magpie · {cli_name} · {eff_model or 'default'}"
    wt_bin = shutil.which("wt.exe") or shutil.which("wt")
    if wt_bin:
        launch_cmd = [
            wt_bin, "new-tab", "--title", win_title, "-d", str(ws),
            "powershell.exe", "-NoExit", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps1_file),
        ]
    else:
        launch_cmd = [
            "powershell.exe", "-NoExit", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps1_file),
        ]

    if not dry_run:
        creationflags = getattr(subprocess, "CREATE_NEW_CONSOLE", 0) if not wt_bin else 0
        subprocess.Popen(launch_cmd, cwd=str(ws), creationflags=creationflags)

    return {
        "task_id": task_id,
        "cli": cli_name,
        "cli_requested": cli_requested,
        "cli_fallback_notice": fallback_notice,
        "agy_settings": agy_settings,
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
