"""Unit tests for magpie-subagent v1.5.0 core modules (stdlib only)."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

PLUGIN_DIR = Path(__file__).resolve().parent.parent
if str(PLUGIN_DIR) not in sys.path:
    sys.path.insert(0, str(PLUGIN_DIR))

from cp_launcher import launch_external_window  # noqa: E402
from cp_ledger import LedgerStore  # noqa: E402
from cp_runner import MagpieRuntime, find_scope_overlaps  # noqa: E402
from cp_tiers import TierStore, resolve_route  # noqa: E402
from cp_tools_meta import MCP_TOOLS, SERVER_VERSION  # noqa: E402


class TestLedgerStore(unittest.TestCase):
    def test_half_line_repair_and_first_end_wins(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            jobs_dir = Path(tmp)
            ledger = LedgerStore(jobs_dir)
            jobs_dir.mkdir(parents=True, exist_ok=True)
            # Simulate a crashed half-written line without trailing newline
            ledger.path.write_text('{"type":"start","job_id":"corrupt', encoding="utf-8")

            ledger.record_start(
                "job-1",
                "win:opencode",
                "opencode-go/deepseek-v4-pro",
                str(jobs_dir),
                str(jobs_dir / "tasks" / "job-1.report.md"),
                meta={
                    "agent": "sisyphus",
                    "effort": "low",
                    "effort_mode": "prompt-only",
                    "write_scopes": ["src/"],
                    "route_notice": "passthrough (not in Magpie /v1/models)",
                },
            )
            ledger.record_end("job-1", "done", 1, 10, 20, ["src/a.py"], 3.5, exit_code=0)
            # Late duplicate end and error must not override the first terminal state
            ledger.record_end("job-1", "error", 9, 99, 99, [], 99.0, exit_code=1)
            ledger.record_error("job-1", "late error should be ignored")

            entries = ledger.read_entries(limit=10)
            self.assertEqual(len(entries), 1)
            e = entries[0]
            self.assertEqual(e["job_id"], "job-1")
            self.assertEqual(e["status"], "done")
            self.assertEqual(e["exit_code"], 0)
            self.assertEqual(e["agent"], "sisyphus")
            self.assertEqual(e["effort_mode"], "prompt-only")
            self.assertEqual(e["write_scopes"], ["src/"])
            self.assertEqual(e["route_notice"], "passthrough (not in Magpie /v1/models)")
            self.assertIsNone(e["error"])

    def test_reconcile_done_json_and_orphan_protection(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            jobs_dir = Path(tmp)
            tasks_dir = jobs_dir / "tasks"
            tasks_dir.mkdir(parents=True, exist_ok=True)
            ledger = LedgerStore(jobs_dir)

            # 1) External window task finished with exit_code=0
            ledger.record_start("win-ok", "win:opencode", "m1", str(jobs_dir), str(tasks_dir / "win-ok.report.md"))
            (tasks_dir / "win-ok.done.json").write_text(
                json.dumps({"task_id": "win-ok", "exit_code": 0, "finished_at": "2099-01-01T00:00:00Z"}),
                encoding="utf-8-sig",  # simulate PowerShell 5.1 UTF-8 BOM
            )

            # 2) External window task finished with non-zero exit_code
            ledger.record_start("win-fail", "win:claude", "m2", str(jobs_dir), str(tasks_dir / "win-fail.report.md"))
            (tasks_dir / "win-fail.done.json").write_text(
                json.dumps({"task_id": "win-fail", "exit_code": 2, "finished_at": "2099-01-01T00:00:00Z"}),
                encoding="utf-8",
            )

            # 3) Active external window task (no .done.json yet) must NOT be interrupted
            ledger.record_start("win-active", "win:opencode", "m3", str(jobs_dir), str(tasks_dir / "win-active.report.md"))

            # 4) Legacy non-window task (no win: prefix, no .task.md) SHOULD be interrupted
            ledger.record_start("legacy-1", "standard", "m4", str(jobs_dir), str(jobs_dir / "legacy-1.log"))

            fixed = ledger.reconcile_orphans()
            self.assertEqual(fixed, 3)

            by_id = {e["job_id"]: e for e in ledger.read_entries(limit=20)}
            self.assertEqual(by_id["win-ok"]["status"], "done")
            self.assertEqual(by_id["win-ok"]["exit_code"], 0)
            self.assertEqual(by_id["win-fail"]["status"], "error")
            self.assertEqual(by_id["win-fail"]["exit_code"], 2)
            self.assertEqual(by_id["win-active"]["status"], "running")
            self.assertEqual(by_id["legacy-1"]["status"], "interrupted")


class TestRoutingAndLaunch(unittest.TestCase):
    def test_resolve_route_rejects_not_in_whitelist(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            store = TierStore(Path(tmp))
            with self.assertRaises(ValueError) as ctx:
                resolve_route("unknown/model", None, store, ["allowed/a", "allowed/b"], {}, "allowed/a")
            self.assertIn("not-in-whitelist", str(ctx.exception))

    def test_launch_window_effort_mode_and_route_notice(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ws = Path(tmp) / "ws"
            jobs = Path(tmp) / "jobs"
            ws.mkdir()
            jobs.mkdir()

            with mock.patch.dict("os.environ", {"MAGPIE_JOBS_DIR": str(jobs)}, clear=False):
                rt = MagpieRuntime()
            with mock.patch.object(rt, "fetch_models", return_value=["magpie/known-alpha"]):
                out_oc = rt.launch_window(
                    task="implement feature",
                    workspace=str(ws),
                    cli="opencode",
                    model="native/custom-beta",
                    effort="low",
                    agent="coder-agent",
                    write_scopes=["src/core/"],
                    lane_id="lane-a",
                    depends_on=["lane-0"],
                    allow_subdispatch=True,
                    dry_run=True,
                )
                self.assertIn("effort_mode: prompt-only", out_oc)
                self.assertIn("route_notice: passthrough (not in Magpie /v1/models)", out_oc)
                self.assertIn("agent: coder-agent", out_oc)
                self.assertIn("write_scopes: src/core/", out_oc)

                out_cc = rt.launch_window(
                    task="review plan",
                    workspace=str(ws),
                    cli="claude",
                    model="magpie/known-alpha",
                    effort="high",
                    dry_run=True,
                )
                self.assertIn("effort_mode: cli-flag", out_cc)
                self.assertNotIn("route_notice:", out_cc)

    def test_write_scopes_overlap_detection(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ws = Path(tmp) / "ws"
            jobs = Path(tmp) / "jobs"
            ws.mkdir()
            jobs.mkdir()

            running_entries = [
                {
                    "job_id": "win-1",
                    "status": "running",
                    "workspace": str(ws),
                    "model": "m1",
                    "write_scopes": ["src/api/", "docs/spec.md"],
                }
            ]
            # Overlapping prefix
            self.assertTrue(find_scope_overlaps(ws, ["src/api/auth.py"], running_entries))
            self.assertTrue(find_scope_overlaps(ws, ["src"], running_entries))
            # Non-overlapping
            self.assertFalse(find_scope_overlaps(ws, ["tests/api/"], running_entries))
            self.assertFalse(find_scope_overlaps(ws, ["src/api2/"], running_entries))

            # Verify launch_window receipt warns on overlap and does not block
            with mock.patch.dict("os.environ", {"MAGPIE_JOBS_DIR": str(jobs)}, clear=False):
                rt = MagpieRuntime()
            rt.ledger.record_start(
                "existing-1", "win:opencode", "m1", str(ws.resolve()), str(jobs / "tasks" / "existing-1.report.md"),
                meta={"write_scopes": ["src/app/"]},
            )
            with mock.patch.object(rt, "fetch_models", return_value=["m1"]):
                warn_out = rt.launch_window(
                    task="overlap task",
                    workspace=str(ws),
                    cli="opencode",
                    model="m1",
                    write_scopes=["src/app/main.py"],
                    dry_run=True,
                )
                ok_out = rt.launch_window(
                    task="disjoint task",
                    workspace=str(ws),
                    cli="opencode",
                    model="m1",
                    write_scopes=["tests/"],
                    dry_run=True,
                )
            self.assertIn("[scope-overlap-warning]", warn_out)
            self.assertNotIn("[scope-overlap-warning]", ok_out)


class TestContractAndVersions(unittest.TestCase):
    def test_five_section_task_contract_and_ps1_fields(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ws = Path(tmp) / "ws"
            jobs = Path(tmp) / "jobs"
            ws.mkdir()
            info = launch_external_window(
                jobs_dir=jobs,
                task="Do the thing",
                workspace=str(ws),
                cli="opencode",
                model="deepseek/test",
                effort="medium",
                agent="builder",
                write_scopes=["src/"],
                lane_id="L1",
                depends_on=["L0"],
                allow_subdispatch=False,
                dry_run=True,
            )
            self.assertEqual(info["effort_mode"], "prompt-only")
            self.assertEqual(info["agent"], "builder")
            self.assertEqual(info["write_scopes"], ["src/"])
            self.assertEqual(info["lane_id"], "L1")

            task_md = Path(info["task_file"]).read_text(encoding="utf-8")
            for needle in (
                "agent",
                "effort_mode",
                "write_scopes",
                "lane_id",
                "depends_on",
                "二层派发授权",
                "1. **结论**",
                "2. **修改文件清单与写范围核对**",
                "3. **运行的测试与结果**",
                "4. **遗留风险**",
                "5. **越界说明**",
            ):
                self.assertIn(needle, task_md)

            ps1 = Path(info["launcher_script"]).read_text(encoding="utf-8-sig")
            self.assertIn("'--agent' 'builder'", ps1)
            for field in ("task_id", "cli", "agent", "model", "effort", "effort_mode", "exit_code", "finished_at", "report_file", "report_exists"):
                self.assertIn(field, ps1)
            self.assertIn("Test-Path", ps1)

    def test_versions_and_removed_tools(self) -> None:
        self.assertEqual(SERVER_VERSION, "1.6.0")
        plugin_json = json.loads((PLUGIN_DIR / "plugin.json").read_text(encoding="utf-8"))
        self.assertEqual(plugin_json["version"], "1.6.0")
        skill_md = (PLUGIN_DIR / "skills" / "magpie-delegate" / "SKILL.md").read_text(encoding="utf-8")
        self.assertIn("v1.6.0", skill_md)

        tool_names = {t["name"] for t in MCP_TOOLS}
        expected = {
            "magpie_launch_window",
            "magpie_status",
            "magpie_ledger",
            "magpie_list_models",
            "magpie_tier",
            "magpie_ask",
        }
        self.assertEqual(tool_names, expected)
        for removed in ("magpie_panel", "magpie_app_snapshot", "magpie_app_save_config", "magpie_app_cancel_job", "magpie_delegate", "magpie_cancel"):
            self.assertNotIn(removed, tool_names)

    def test_auto_prefers_agy_with_cli_flag_and_minimal_mapping(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ws = Path(tmp) / "ws"
            jobs = Path(tmp) / "jobs"
            ws.mkdir()
            fake_agy = Path(tmp) / "agy.exe"
            fake_agy.write_text("", encoding="utf-8")
            fake_settings = Path(tmp) / "magpie-settings.json"
            fake_settings.write_text("{}", encoding="utf-8")
            with mock.patch.dict(
                "os.environ",
                {"MAGPIE_AGY_BIN": str(fake_agy), "MAGPIE_AGY_SETTINGS": str(fake_settings)},
                clear=False,
            ):
                info = launch_external_window(
                    jobs_dir=jobs,
                    task="Run with agy",
                    workspace=str(ws),
                    cli="auto",
                    model="magpie/group/deepseek-v4.1-flash-1214",
                    effort="minimal",
                    agent="coder",
                    base_url="http://127.0.0.1:3425/v1",
                    dry_run=True,
                )
            self.assertEqual(info["cli"], "agy")
            self.assertEqual(info["effort_mode"], "cli-flag")
            self.assertEqual(info["cli_fallback_notice"], "")
            ps1 = Path(info["launcher_script"]).read_text(encoding="utf-8-sig")
            for needle in ("GEMINI_API_KEY", "GOOGLE_GEMINI_BASE_URL", "'--settings'", "'--agent' 'coder'", "'--model'", "'--effort' 'low'", "'-i' $prompt"):
                self.assertIn(needle, ps1)

    def test_auto_falls_back_to_opencode_with_notice(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ws = Path(tmp) / "ws"
            jobs = Path(tmp) / "jobs"
            ws.mkdir()
            fake_oc = Path(tmp) / "opencode.exe"
            fake_oc.write_text("", encoding="utf-8")
            missing_settings = Path(tmp) / "missing-magpie-settings.json"
            with mock.patch.dict(
                "os.environ",
                {"MAGPIE_JOBS_DIR": str(jobs), "MAGPIE_AGY_SETTINGS": str(missing_settings), "MAGPIE_OPENCODE_BIN": str(fake_oc)},
                clear=False,
            ):
                rt = MagpieRuntime()
                with mock.patch("cp_launcher._find_cli_optional", side_effect=lambda c: str(fake_oc) if c == "opencode" else None):
                    with mock.patch.object(rt, "fetch_models", return_value=["m1"]):
                        out = rt.launch_window(task="fallback test", workspace=str(ws), cli="auto", model="m1", dry_run=True)
            self.assertIn("cli: opencode", out)
            self.assertIn("[cli-fallback-notice]", out)

    def test_missing_clis_raise_manual_install_hint(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            ws = Path(tmp) / "ws"
            jobs = Path(tmp) / "jobs"
            ws.mkdir()
            missing_settings = Path(tmp) / "missing.json"
            with mock.patch.dict("os.environ", {"MAGPIE_AGY_SETTINGS": str(missing_settings)}, clear=False):
                with mock.patch("cp_launcher._find_cli_optional", return_value=None):
                    with self.assertRaises(RuntimeError) as ctx_auto:
                        launch_external_window(jobs_dir=jobs, task="t", workspace=str(ws), cli="auto", dry_run=False)
                    self.assertIn("npm install -g opencode-ai", str(ctx_auto.exception))
                    self.assertIn("已禁止静默自动下载", str(ctx_auto.exception))

                    with self.assertRaises(RuntimeError) as ctx_agy:
                        launch_external_window(jobs_dir=jobs, task="t", workspace=str(ws), cli="agy", dry_run=False)
                    self.assertIn("magpie-settings.example.json", str(ctx_agy.exception))

                    with self.assertRaises(RuntimeError) as ctx_oc:
                        launch_external_window(jobs_dir=jobs, task="t", workspace=str(ws), cli="opencode", dry_run=False)
                    self.assertIn("npm install -g opencode-ai", str(ctx_oc.exception))


if __name__ == "__main__":
    unittest.main()
