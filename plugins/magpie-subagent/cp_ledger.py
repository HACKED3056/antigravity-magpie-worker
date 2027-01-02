"""cp_ledger.py — 线程安全的作业台账 (ledger.jsonl)（仅标准库，Python 3.10+）。"""

from __future__ import annotations

import json
import os
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable

__all__ = ["LedgerStore"]

_ENTRY_FIELDS = (
    "job_id", "status", "tier", "model", "workspace", "agent", "effort", "effort_mode",
    "write_scopes", "route_notice", "exit_code", "steps", "elapsed_s", "tokens_in",
    "tokens_out", "touched", "error", "interrupt_reason", "interrupt_mode",
    "log_path", "started_at",
)


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _clip(value: Any, limit: int) -> str:
    return ("" if value is None else str(value))[:limit]


def _parse_iso(value: Any) -> datetime | None:
    if not value:
        return None
    text = str(value).strip()
    if not text:
        return None
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(text)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt


class LedgerStore:
    """jobs_dir/ledger.jsonl 的追加写 + 容错读取 + 外部窗口 .done.json 自动对账。"""

    def __init__(self, jobs_dir: Path) -> None:
        self.jobs_dir = Path(jobs_dir)
        self.path = self.jobs_dir / "ledger.jsonl"
        self._lock = threading.Lock()

    # ---------- 写 ----------
    def append(self, event: dict) -> None:
        line = json.dumps(event, ensure_ascii=False, default=str) + "\n"
        with self._lock:
            self.jobs_dir.mkdir(parents=True, exist_ok=True)
            need_nl = False
            try:
                if self.path.stat().st_size > 0:
                    with self.path.open("rb") as fh:
                        fh.seek(-1, os.SEEK_END)
                        need_nl = fh.read(1) != b"\n"
            except FileNotFoundError:
                need_nl = False
            with self.path.open("a", encoding="utf-8", newline="\n") as fh:
                if need_nl:  # 上次崩溃留下半行，先补换行避免粘连
                    fh.write("\n")
                fh.write(line)
                fh.flush()

    def record_start(
        self,
        job_id: str,
        tier: str,
        model: str,
        workspace: str,
        log_path: str,
        meta: dict[str, Any] | None = None,
    ) -> None:
        ev: dict[str, Any] = {
            "type": "start",
            "job_id": job_id,
            "ts": _now(),
            "tier": tier,
            "model": model,
            "workspace": workspace,
            "log_path": log_path,
        }
        if isinstance(meta, dict):
            for k in ("agent", "effort", "effort_mode", "write_scopes", "route_notice"):
                if k in meta and meta[k] is not None:
                    ev[k] = meta[k]
        self.append(ev)

    def record_end(
        self,
        job_id: str,
        status: str,
        steps: int,
        tokens_in: int,
        tokens_out: int,
        touched: Iterable[str],
        elapsed_s: float,
        exit_code: int | None = None,
    ) -> None:
        ev: dict[str, Any] = {
            "type": "end",
            "job_id": job_id,
            "ts": _now(),
            "status": status,
            "steps": steps,
            "tokens_in": tokens_in,
            "tokens_out": tokens_out,
            "touched": list(touched or []),
            "elapsed_s": elapsed_s,
        }
        if exit_code is not None:
            ev["exit_code"] = exit_code
        self.append(ev)

    def record_error(self, job_id: str, message: str) -> None:
        self.append({"type": "error", "job_id": job_id, "ts": _now(),
                     "message": _clip(message, 200)})

    def record_interrupt(self, job_id: str, mode: str, reason: str) -> None:
        self.append({"type": "interrupt", "job_id": job_id, "ts": _now(),
                     "mode": mode, "reason": _clip(reason, 300)})

    def reconcile_window_tasks(self) -> int:
        """Scan running entries with jobs_dir/tasks/<job_id>.done.json and close them."""
        entries = self.read_entries(limit=500)
        tasks_dir = self.jobs_dir / "tasks"
        fixed = 0
        for e in entries:
            jid = e.get("job_id")
            if not jid or e.get("status") != "running":
                continue
            done_path = tasks_dir / f"{jid}.done.json"
            if not done_path.is_file():
                continue
            try:
                done = json.loads(done_path.read_text(encoding="utf-8-sig", errors="replace"))
            except (OSError, ValueError, TypeError):
                continue
            if not isinstance(done, dict):
                continue
            raw_rc = done.get("exit_code")
            try:
                exit_code: int | None = int(raw_rc) if raw_rc is not None else None
            except (TypeError, ValueError):
                exit_code = None
            status = "done" if exit_code == 0 else "error"
            started_dt = _parse_iso(e.get("started_at"))
            finished_dt = _parse_iso(done.get("finished_at")) or datetime.now(timezone.utc)
            elapsed_s = 0.0
            if started_dt is not None:
                elapsed_s = round(max(0.0, (finished_dt - started_dt).total_seconds()), 1)
            self.record_end(
                jid,
                status,
                int(e.get("steps") or 0),
                int(e.get("tokens_in") or 0),
                int(e.get("tokens_out") or 0),
                e.get("touched") or [],
                elapsed_s,
                exit_code=exit_code,
            )
            fixed += 1
        return fixed

    def reconcile_orphans(self, active_job_ids: set[str] | None = None) -> int:
        """Close stale 'running' ledger entries left behind by a previous process crash/restart.

        First reconciles completed external window tasks via `.done.json`, and
        skips still-running external window tasks (no `.done.json` yet) so they
        are never mistakenly marked as `interrupted`.
        """
        fixed = self.reconcile_window_tasks()
        active = active_job_ids or set()
        tasks_dir = self.jobs_dir / "tasks"
        entries = self.read_entries(limit=500)
        for e in entries:
            jid = e.get("job_id")
            if not jid or e.get("status") != "running" or jid in active:
                continue
            tier = str(e.get("tier") or "")
            is_window_task = tier.startswith("win:") or (tasks_dir / f"{jid}.task.md").is_file()
            if is_window_task:
                continue
            self.record_interrupt(jid, "server_restart", "MCP 服务已重启，原进程任务已中止")
            self.record_end(
                jid,
                "interrupted",
                int(e.get("steps") or 0),
                int(e.get("tokens_in") or 0),
                int(e.get("tokens_out") or 0),
                e.get("touched") or [],
                float(e.get("elapsed_s") or 0.0),
            )
            fixed += 1
        return fixed

    # ---------- 读 ----------
    def read_entries(self, limit: int = 25, status_filter: Any = None) -> list[dict]:
        with self._lock:
            try:
                raw = self.path.read_text(encoding="utf-8", errors="replace")
            except FileNotFoundError:
                return []
        wanted = None
        if isinstance(status_filter, str):
            wanted = {status_filter.lower()}
        elif status_filter is not None:
            try:
                wanted = {str(s).lower() for s in status_filter}
            except TypeError:
                wanted = None

        buckets: dict[str, dict] = {}
        for line in raw.splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
            except (ValueError, TypeError):
                continue  # 跳过坏行/半行
            if not isinstance(ev, dict) or not ev.get("job_id"):
                continue
            jid = str(ev["job_id"])
            e = buckets.get(jid)
            if e is None:
                e = {k: None for k in _ENTRY_FIELDS}
                e.update(job_id=jid, tokens_in=0, tokens_out=0, touched=[], write_scopes=[], status="running")
                e["_ended"], e["_ts"] = False, ""
                buckets[jid] = e
            ts = str(ev.get("ts") or "")
            if ts > e["_ts"]:
                e["_ts"] = ts
            kind = ev.get("type")
            if kind == "start":
                e["tier"], e["model"] = ev.get("tier"), ev.get("model")
                e["workspace"] = ev.get("workspace")
                e["log_path"], e["started_at"] = ev.get("log_path"), ts or None
                for k in ("agent", "effort", "effort_mode", "route_notice"):
                    if ev.get(k) is not None:
                        e[k] = ev.get(k)
                if ev.get("write_scopes") is not None:
                    scopes = ev.get("write_scopes")
                    e["write_scopes"] = list(scopes) if isinstance(scopes, (list, tuple)) else [str(scopes)]
                if not e["_ended"]:
                    e["status"] = "running"
            elif kind == "end":
                if not e["_ended"]:  # 首个 end 即终态
                    e["_ended"] = True
                    e["status"] = ev.get("status") or "done"
                    for k in ("steps", "elapsed_s", "tokens_in", "tokens_out", "exit_code"):
                        if ev.get(k) is not None:
                            e[k] = ev[k]
                    e["touched"] = list(ev.get("touched") or [])
            elif kind == "error":
                if not e["_ended"]:  # 终态不被迟到 error 覆盖
                    e["error"] = ev.get("message")
                    e["status"] = "error"
            elif kind == "interrupt":
                e["interrupt_mode"] = ev.get("mode")
                e["interrupt_reason"] = ev.get("reason")
                if not e["_ended"]:
                    e["status"] = "interrupted"

        items = sorted(buckets.values(), key=lambda x: (x["_ts"] or x["started_at"] or ""), reverse=True)
        out: list[dict] = []
        for e in items:
            if wanted is not None and str(e["status"] or "").lower() not in wanted:
                continue
            out.append({k: e[k] for k in _ENTRY_FIELDS})
            if limit and len(out) >= int(limit):
                break
        return out
