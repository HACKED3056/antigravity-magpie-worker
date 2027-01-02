"""Runtime coordinator for magpie-subagent v1.5.0 (stdlib only)."""

from __future__ import annotations

import json
import os
import socket
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

from cp_launcher import launch_external_window
from cp_ledger import LedgerStore
from cp_tiers import TierStore, resolve_route


def _chat_completion(
    base_url: str,
    api_key: str,
    timeout: int,
    messages: list[dict[str, str]],
    model: str,
    temperature: float | None = None,
) -> dict[str, Any]:
    """Minimal stdlib POST /chat/completions client for single-turn magpie_ask."""
    url = str(base_url).rstrip("/") + "/chat/completions"
    payload: dict[str, Any] = {"model": model, "messages": messages, "stream": False}
    if temperature is not None:
        payload["temperature"] = temperature
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode("utf-8"),
        headers=headers,
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            return json.loads(raw)
    except urllib.error.HTTPError as exc:
        body = ""
        try:
            body = exc.read().decode("utf-8", errors="replace")[:500]
        except Exception:
            pass
        if exc.code == 429:
            raise RuntimeError(f"Magpie RATE_LIMITED (HTTP 429): {body}") from exc
        if exc.code in (401, 403):
            raise RuntimeError(f"Magpie AUTH_ERROR (HTTP {exc.code}): {body}") from exc
        raise RuntimeError(f"Magpie HTTP_ERROR (HTTP {exc.code}): {body}") from exc
    except (TimeoutError, socket.timeout) as exc:
        raise RuntimeError(f"Magpie TIMEOUT: {exc}") from exc
    except urllib.error.URLError as exc:
        reason = getattr(exc, "reason", exc)
        if isinstance(reason, (TimeoutError, socket.timeout)) or "timed out" in str(reason).lower():
            raise RuntimeError(f"Magpie TIMEOUT: {reason}") from exc
        raise RuntimeError(f"Magpie CONNECTION_ERROR: {reason}") from exc


def _norm_path(value: str | Path, base: Path | None = None) -> str:
    p = Path(str(value).strip()).expanduser()
    if not p.is_absolute() and base is not None:
        p = base / p
    return os.path.normcase(os.path.normpath(str(p.resolve(strict=False))))


def _paths_overlap(a: str, b: str) -> bool:
    if not a or not b:
        return False
    if a == b:
        return True
    sep = os.sep
    a_prefix = a if a.endswith(sep) else a + sep
    b_prefix = b if b.endswith(sep) else b + sep
    return a.startswith(b_prefix) or b.startswith(a_prefix)


def _tail_lines(path: Path, n: int) -> list[str]:
    if not path.is_file():
        return []
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        return lines[-max(1, n) :]
    except OSError:
        return []


def find_scope_overlaps(
    workspace: Path,
    write_scopes: list[str],
    entries: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Return running window tasks in the same workspace with overlapping write_scopes."""
    if not write_scopes:
        return []
    ws_norm = _norm_path(workspace)
    new_norm = [(_norm_path(s, base=workspace), s) for s in write_scopes if str(s).strip()]
    if not new_norm:
        return []

    overlaps: list[dict[str, Any]] = []
    for entry in entries:
        if entry.get("status") != "running":
            continue
        other_ws = entry.get("workspace")
        if not other_ws:
            continue
        try:
            if _norm_path(other_ws) != ws_norm:
                continue
        except OSError:
            continue
        other_scopes = entry.get("write_scopes") or []
        if not isinstance(other_scopes, list) or not other_scopes:
            continue
        matched_pairs: list[tuple[str, str]] = []
        for os_raw in other_scopes:
            os_s = str(os_raw or "").strip()
            if not os_s:
                continue
            os_norm = _norm_path(os_s, base=workspace)
            for ns_norm, ns_raw in new_norm:
                if _paths_overlap(ns_norm, os_norm):
                    matched_pairs.append((ns_raw, os_s))
        if matched_pairs:
            overlaps.append(
                {
                    "job_id": entry.get("job_id"),
                    "model": entry.get("model"),
                    "pairs": matched_pairs,
                }
            )
    return overlaps


class MagpieRuntime:
    def __init__(self) -> None:
        self.base_url = os.environ.get("MAGPIE_BASE_URL", "http://127.0.0.1:3425/v1").rstrip("/")
        self.api_key = os.environ.get("MAGPIE_API_KEY", "")
        self.default_model = os.environ.get("MAGPIE_MODEL", "auto/deepseek-v4-pro")
        self.timeout = int(os.environ.get("MAGPIE_TIMEOUT", "60") or "60")
        self.jobs_dir = Path(
            os.environ.get(
                "MAGPIE_JOBS_DIR",
                str(Path.home() / ".gemini" / "antigravity" / "scratch" / "magpie-jobs"),
            )
        ).expanduser()
        try:
            raw_aliases = os.environ.get("MAGPIE_ALIASES", "").strip()
            parsed = json.loads(raw_aliases) if raw_aliases else {}
            self.aliases = parsed if isinstance(parsed, dict) else {}
        except json.JSONDecodeError:
            self.aliases = {}

        self.tier_store = TierStore(self.jobs_dir)
        self.ledger = LedgerStore(self.jobs_dir)
        self.ledger.reconcile_orphans()
        self._cache_lock = threading.Lock()
        self._models_cache: tuple[float, list[str]] = (0.0, [])
        self._models_ttl = 60.0

    def fetch_models(self, refresh: bool = False) -> list[str]:
        now = time.monotonic()
        with self._cache_lock:
            if not refresh and self._models_cache[1] and (now - self._models_cache[0]) < self._models_ttl:
                return list(self._models_cache[1])
        url = f"{self.base_url}/models"
        headers = {"Authorization": f"Bearer {self.api_key}"} if self.api_key else {}
        req = urllib.request.Request(url, headers=headers, method="GET")
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                data = json.loads(resp.read().decode("utf-8", errors="replace"))
        except urllib.error.HTTPError as exc:
            body = exc.read().decode("utf-8", errors="replace")[:400]
            raise RuntimeError(f"Magpie HTTP {exc.code} calling {url}: {body}") from exc
        except urllib.error.URLError as exc:
            raise RuntimeError(f"Cannot reach Magpie at {url}: {exc.reason}") from exc

        items = data.get("data") if isinstance(data, dict) else data
        ids: list[str] = []
        if isinstance(items, list):
            for item in items:
                if isinstance(item, dict) and item.get("id"):
                    ids.append(str(item["id"]))
                elif isinstance(item, str):
                    ids.append(item)
        ids = sorted(set(ids))
        with self._cache_lock:
            self._models_cache = (now, ids)
        return list(ids)

    def resolve(self, model: str | None = None, tier: str | None = None) -> tuple[str, str | None]:
        try:
            avail = self.fetch_models()
        except Exception:
            avail = []
        return resolve_route(model, tier, self.tier_store, avail, self.aliases, self.default_model)

    def ask(
        self,
        prompt: str,
        tier: str | None = None,
        model: str | None = None,
        system: str | None = None,
        temperature: float | None = None,
    ) -> str:
        prompt = str(prompt or "").strip()
        if not prompt:
            return "ERROR: 'prompt' is required."
        resolved_model, eff_tier = self.resolve(model=model, tier=tier)
        sys_msg = str(system or "You are a concise, accurate software engineering advisor.")
        data = _chat_completion(
            self.base_url,
            self.api_key,
            self.timeout,
            messages=[{"role": "system", "content": sys_msg}, {"role": "user", "content": prompt}],
            model=resolved_model,
            temperature=float(temperature) if temperature is not None else None,
        )
        msg = ((data.get("choices") or [{}])[0] or {}).get("message") or {}
        content = (msg.get("content") or "").strip()
        reasoning = msg.get("reasoning_content")
        usage = data.get("usage") or {}
        tier_tag = f" | tier={eff_tier}" if eff_tier else ""
        parts = [f"[magpie_ask | model={data.get('model', resolved_model)}{tier_tag}]"]
        if reasoning:
            parts.append(f"<reasoning>\n{str(reasoning).strip()}\n</reasoning>")
        parts.append(content or "(empty response)")
        if usage:
            parts.append(f"\n---\ntokens: prompt={usage.get('prompt_tokens', '?')}, completion={usage.get('completion_tokens', '?')}")
        return "\n\n".join(parts)

    def launch_window(
        self,
        task: str,
        workspace: str,
        cli: str = "auto",
        tier: str | None = None,
        model: str | None = None,
        effort: str = "",
        title: str = "",
        agent: str = "",
        write_scopes: list[str] | None = None,
        lane_id: str = "",
        depends_on: list[str] | None = None,
        allow_subdispatch: bool | None = None,
        dry_run: bool = False,
    ) -> str:
        self.ledger.reconcile_window_tasks()

        eff_model = str(model or "").strip()
        eff_tier: str | None = None
        route_notice = ""
        if not eff_model and tier:
            eff_model, eff_tier = self.resolve(model=None, tier=tier)
        elif eff_model:
            try:
                eff_model, eff_tier = self.resolve(model=eff_model, tier=None)
            except ValueError:
                # Allow opencode-native / claude-native model IDs not listed in Magpie /v1/models
                eff_tier = None
                route_notice = "passthrough (not in Magpie /v1/models)"

        ws_path = Path(str(workspace or "").strip()).expanduser().resolve()
        clean_scopes = [str(s).strip() for s in (write_scopes or []) if str(s).strip()]

        overlaps: list[dict[str, Any]] = []
        if clean_scopes and ws_path.is_dir():
            try:
                overlaps = find_scope_overlaps(ws_path, clean_scopes, self.ledger.read_entries(limit=200))
            except Exception:
                overlaps = []  # fail-open: never block launch

        info = launch_external_window(
            jobs_dir=self.jobs_dir,
            task=task,
            workspace=workspace,
            cli=cli,
            model=eff_model,
            effort=effort,
            title=title,
            agent=agent,
            write_scopes=clean_scopes,
            lane_id=lane_id,
            depends_on=depends_on,
            allow_subdispatch=allow_subdispatch,
            base_url=self.base_url,
            dry_run=dry_run,
        )
        self.ledger.record_start(
            info["task_id"],
            eff_tier or f"win:{info['cli']}",
            info["model"],
            info["workspace"],
            info["report_file"],
            meta={
                "agent": info["agent"] or None,
                "effort": info["effort"],
                "effort_mode": info["effort_mode"],
                "write_scopes": info["write_scopes"],
                "route_notice": route_notice or None,
            },
        )

        lines = [
            f"[magpie_launch_window | {'dry-run' if dry_run else 'launched'} in {info['terminal']}]",
            f"task_id: {info['task_id']}",
            f"cli: {info['cli']}",
            f"agent: {info['agent'] or '(default)'}",
            f"model: {info['model']}",
            f"effort: {info['effort']}",
            f"effort_mode: {info['effort_mode']}",
            f"write_scopes: {', '.join(info['write_scopes']) if info['write_scopes'] else '(unspecified)'}",
        ]
        if info["lane_id"]:
            lines.append(f"lane_id: {info['lane_id']}")
        if info["depends_on"]:
            lines.append(f"depends_on: {', '.join(info['depends_on'])}")
        if route_notice:
            lines.append(f"route_notice: {route_notice}")
        if info.get("cli_fallback_notice"):
            lines.append(f"[cli-fallback-notice] {info['cli_fallback_notice']}")
        if overlaps:
            details = "; ".join(
                f"{o['job_id']} ({', '.join(f'{a}<->{b}' for a, b in o['pairs'][:3])})"
                for o in overlaps[:5]
            )
            lines.append(f"[scope-overlap-warning] running window tasks share write_scopes: {details}")
        lines += [
            f"task_file: {info['task_file']}",
            f"report_file: {info['report_file']}",
            f"done_file: {info['done_file']}",
            f"next: Watch live in the opened {info['cli']} window. When finished, use magpie_status(job_id='{info['task_id']}') or ask Gemini to read report_file and review git diff.",
        ]
        return "\n".join(lines)

    def status(self, job_id: str, tail_lines: int = 40) -> str:
        self.ledger.reconcile_window_tasks()
        jid = str(job_id or "").strip()
        if not jid:
            return "ERROR: 'job_id' is required."
        n = max(0, min(200, int(tail_lines if tail_lines is not None else 40)))

        entry = next((e for e in self.ledger.read_entries(limit=500) if e.get("job_id") == jid), None)
        tasks_dir = self.jobs_dir / "tasks"
        done_path = tasks_dir / f"{jid}.done.json"
        report_path = tasks_dir / f"{jid}.report.md"
        task_path = tasks_dir / f"{jid}.task.md"

        done_data: dict[str, Any] | None = None
        if done_path.is_file():
            try:
                loaded = json.loads(done_path.read_text(encoding="utf-8-sig", errors="replace"))
                if isinstance(loaded, dict):
                    done_data = loaded
            except (OSError, ValueError, TypeError):
                done_data = None

        if entry is None and done_data is None and not task_path.is_file() and not report_path.is_file():
            return f"ERROR: unknown job_id '{jid}'."

        status_val = (entry or {}).get("status") or ("done" if (done_data and done_data.get("exit_code") == 0) else "running")
        elapsed = (entry or {}).get("elapsed_s")
        elapsed_str = f"{elapsed}s" if elapsed is not None else "-"
        model_val = (entry or {}).get("model") or (done_data or {}).get("model") or "-"
        tier_val = (entry or {}).get("tier") or "-"
        agent_val = (entry or {}).get("agent") or (done_data or {}).get("agent") or "(default)"
        effort_val = (entry or {}).get("effort") or (done_data or {}).get("effort") or "(default)"
        effort_mode = (entry or {}).get("effort_mode") or (done_data or {}).get("effort_mode") or "-"
        exit_code = (entry or {}).get("exit_code")
        if exit_code is None and done_data is not None:
            exit_code = done_data.get("exit_code")
        scopes = (entry or {}).get("write_scopes") or []
        scopes_str = ", ".join(scopes) if scopes else "(unspecified)"
        route_notice = (entry or {}).get("route_notice")

        parts = [
            f"[magpie_status | job_id={jid} | status={status_val} | elapsed={elapsed_str}]",
            f"tier: {tier_val} | model: {model_val} | agent: {agent_val}",
            f"effort: {effort_val} (mode={effort_mode}) | exit_code: {exit_code if exit_code is not None else '-'}",
            f"write_scopes: {scopes_str}",
        ]
        if route_notice:
            parts.append(f"route_notice: {route_notice}")
        if task_path.is_file():
            parts.append(f"task_file: {task_path}")
        if done_path.is_file():
            parts.append(f"done_file: {done_path}")
        if report_path.is_file():
            parts.append(f"report_file: {report_path}")
            if n > 0:
                tail = "\n".join(_tail_lines(report_path, n)) or "(empty report)"
                parts.append(f"\n--- report tail (last {n} lines) ---\n{tail}")
        else:
            parts.append(f"report_file: {report_path} (not written yet)")
        if (entry or {}).get("error"):
            parts.append(f"error: {entry['error']}")
        return "\n".join(parts)
