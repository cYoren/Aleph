#!/usr/bin/env python3
"""Unit tests for scripts/sim_launch_check.py.

Run directly or through unittest discovery:

    python3 -m unittest discover -s scripts -p 'test_*.py' -v

The tests run on Linux without macOS or xcrun: simctl output is stubbed at the
subprocess boundary, and check_device is replaced when exercising main().
"""

from __future__ import annotations

import datetime
import importlib.util
import io
import json
import plistlib
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

_SCRIPT_PATH = Path(__file__).resolve().parent / "sim_launch_check.py"
_spec = importlib.util.spec_from_file_location("sim_launch_check", _SCRIPT_PATH)
sim_launch_check = importlib.util.module_from_spec(_spec)
sys.modules[_spec.name] = sim_launch_check
_spec.loader.exec_module(sim_launch_check)

MIN_IOS = 27


def release_gate_check_result(result: dict, bundle: str | None = None, build: str | None = None):
    """Mirror check_result from ~/Projects/release-gate/release-gate."""
    problems = []
    if not result.get("passed"):
        problems.append("result.json does not say passed")
    devices = [d.get("device", "") for d in result.get("devices", [])]
    if not any("iPhone" in d for d in devices) or not any("iPad" in d for d in devices):
        problems.append(f"needs an iPhone and an iPad run, got {devices}")
    for d in result.get("devices", []):
        for launch in d.get("launches", []):
            if not launch.get("alive"):
                problems.append(f'{d.get("device")}: app was not running after launch')
    major = str(result.get("runtime") or "0").split(".")[0]
    if not major.isdigit() or int(major) < MIN_IOS:
        problems.append(f'ran on iOS {result.get("runtime")}; App Review uses iOS {MIN_IOS}+')
    if bundle and result.get("bundle") != bundle:
        problems.append(f'bundle {result.get("bundle")} is not {bundle}')
    if build and str(result.get("build")) != str(build):
        problems.append(f'build {result.get("build")} is not {build}')
    return devices, problems


def make_app(root: Path) -> Path:
    app = root / "Runner.app"
    app.mkdir()
    (app / "Info.plist").write_bytes(
        plistlib.dumps(
            {
                "CFBundleIdentifier": "com.originalbible.originalBible",
                "CFBundleShortVersionString": "1.2.3",
                "CFBundleVersion": "42",
            }
        )
    )
    return app


def simctl_listing(runtimes: dict[str, list[tuple[str, str]]]) -> dict:
    return {
        "devices": {
            runtime_id: [
                {"udid": udid, "name": name, "state": "Shutdown", "isAvailable": True}
                for udid, name in devices
            ]
            for runtime_id, devices in runtimes.items()
        }
    }


def fake_check_device(udid, name, app, bundle, out, runtime=None):
    return {
        "device": name,
        "udid": udid,
        "runtime": runtime,
        "launches": [
            {
                "launch": f"{bundle}: {attempt + 1}",
                "aliveAfterSeconds": 20,
                "alive": True,
                "painted": True,
                "secondsToFirstFrame": 0,
                "screenshot": str(Path(out) / f"{name}-coldstart-{attempt}.png"),
            }
            for attempt in range(2)
        ],
    }


class RuntimeParsingTest(unittest.TestCase):
    def test_parse_runtime_version(self):
        self.assertEqual(
            sim_launch_check.parse_runtime_version("com.apple.CoreSimulator.SimRuntime.iOS-27-1"),
            "27.1",
        )
        self.assertEqual(
            sim_launch_check.parse_runtime_version("com.apple.CoreSimulator.SimRuntime.iOS-26-5"),
            "26.5",
        )
        self.assertIsNone(
            sim_launch_check.parse_runtime_version("com.apple.CoreSimulator.SimRuntime.watchOS-12-1")
        )
        self.assertIsNone(
            sim_launch_check.parse_runtime_version("com.apple.CoreSimulator.SimRuntime.iOS-beta")
        )

    def test_lowest_runtime_selection_is_numeric(self):
        self.assertEqual(sim_launch_check.lowest_runtime(["27.1", "26.5"]), "26.5")
        self.assertEqual(sim_launch_check.lowest_runtime(["27.10", "27.2"]), "27.2")
        self.assertEqual(sim_launch_check.lowest_runtime([None, "27.1"]), "27.1")
        self.assertIsNone(sim_launch_check.lowest_runtime([None]))


class SimLaunchCheckMainTest(unittest.TestCase):
    def test_default_run_records_runtime_timing_and_matches_release_gate(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = make_app(root)
            out = root / "evidence"
            listing = simctl_listing(
                {
                    "com.apple.CoreSimulator.SimRuntime.iOS-28-0": [
                        ("IPHONE-UDID", "iPhone 17 Pro Max"),
                    ],
                    "com.apple.CoreSimulator.SimRuntime.iOS-27-1": [
                        ("IPAD-UDID", "iPad Air 11-inch (M3)"),
                    ],
                }
            )
            checked = []

            def fake_run(args, timeout=300):
                if args[:4] == ["xcrun", "simctl", "list", "devices"]:
                    return json.dumps(listing)
                raise AssertionError(f"unexpected run call: {args}")

            def fake_device(udid, name, app_arg, bundle, out_arg, runtime=None):
                checked.append((udid, name, runtime))
                return fake_check_device(udid, name, app_arg, bundle, out_arg, runtime)

            with (
                mock.patch.object(sim_launch_check, "run", side_effect=fake_run),
                mock.patch.object(sim_launch_check, "check_device", side_effect=fake_device),
                mock.patch.object(
                    sim_launch_check.time, "monotonic", side_effect=iter([100.0, 106.3])
                ),
                mock.patch.object(sim_launch_check.sys, "platform", "darwin"),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "sim_launch_check.py",
                        "--app",
                        str(app),
                        "--out",
                        str(out),
                    ],
                ),
                redirect_stdout(io.StringIO()),
            ):
                code = sim_launch_check.main()

            self.assertEqual(code, 0)
            result = json.loads((out / "result.json").read_text())
            self.assertTrue(result["passed"])
            self.assertEqual(result["runtime"], "27.1")
            self.assertEqual(result["seconds"], 6.3)
            for field in (
                "startedAt",
                "finishedAt",
                "runtime",
                "seconds",
                "bundle",
                "build",
                "version",
                "appPath",
                "devices",
                "passed",
            ):
                self.assertIn(field, result)
            self.assertEqual(
                [device["device"] for device in result["devices"]],
                ["iPhone 17 Pro Max", "iPad Air 11-inch (M3)"],
            )
            self.assertEqual(
                [device["runtime"] for device in result["devices"]],
                ["28.0", "27.1"],
            )
            self.assertEqual(
                checked,
                [
                    ("IPHONE-UDID", "iPhone 17 Pro Max", "28.0"),
                    ("IPAD-UDID", "iPad Air 11-inch (M3)", "27.1"),
                ],
            )
            started = datetime.datetime.fromisoformat(result["startedAt"])
            finished = datetime.datetime.fromisoformat(result["finishedAt"])
            self.assertIsNotNone(started.tzinfo)
            self.assertIsNotNone(finished.tzinfo)
            self.assertGreaterEqual(finished, started)
            devices, problems = release_gate_check_result(
                result, bundle="com.originalbible.originalBible", build="42"
            )
            self.assertEqual(problems, [])
            self.assertEqual(devices, ["iPhone 17 Pro Max", "iPad Air 11-inch (M3)"])

    def test_device_overrides_resolve_runtime_from_simctl_listing(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = make_app(root)
            out = root / "evidence"
            listing = simctl_listing(
                {
                    "com.apple.CoreSimulator.SimRuntime.iOS-28-0": [
                        ("IPHONE-NEW", "iPhone 17 Pro Max"),
                    ],
                    "com.apple.CoreSimulator.SimRuntime.iOS-27-1": [
                        ("IPHONE-OLD", "iPhone 16"),
                        ("IPAD-OLD", "iPad Air 11-inch (M3)"),
                    ],
                }
            )
            checked = []

            def fake_run(args, timeout=300):
                if args[:4] == ["xcrun", "simctl", "list", "devices"]:
                    return json.dumps(listing)
                raise AssertionError(f"unexpected run call: {args}")

            def fake_device(udid, name, app_arg, bundle, out_arg, runtime=None):
                checked.append((udid, name, runtime))
                return fake_check_device(udid, name, app_arg, bundle, out_arg, runtime)

            with (
                mock.patch.object(sim_launch_check, "run", side_effect=fake_run),
                mock.patch.object(sim_launch_check, "check_device", side_effect=fake_device),
                mock.patch.object(
                    sim_launch_check.time, "monotonic", side_effect=iter([200.0, 203.2])
                ),
                mock.patch.object(sim_launch_check.sys, "platform", "darwin"),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "sim_launch_check.py",
                        "--app",
                        str(app),
                        "--out",
                        str(out),
                        "--device",
                        "IPAD-OLD",
                        "--device",
                        "IPHONE-NEW",
                    ],
                ),
                redirect_stdout(io.StringIO()),
            ):
                code = sim_launch_check.main()

            self.assertEqual(code, 0)
            result = json.loads((out / "result.json").read_text())
            self.assertEqual(result["runtime"], "27.1")
            self.assertEqual(result["seconds"], 3.2)
            self.assertEqual(
                [device["runtime"] for device in result["devices"]],
                ["27.1", "28.0"],
            )
            self.assertEqual(
                checked,
                [
                    ("IPAD-OLD", "iPad Air 11-inch (M3)", "27.1"),
                    ("IPHONE-NEW", "iPhone 17 Pro Max", "28.0"),
                ],
            )
            _, problems = release_gate_check_result(
                result, bundle="com.originalbible.originalBible", build="42"
            )
            self.assertEqual(problems, [])

    def test_failed_run_still_records_timing_and_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = make_app(root)
            out = root / "evidence"
            listing = simctl_listing(
                {
                    "com.apple.CoreSimulator.SimRuntime.iOS-27-1": [
                        ("IPHONE-UDID", "iPhone 17 Pro Max"),
                        ("IPAD-UDID", "iPad Air 11-inch (M3)"),
                    ],
                }
            )

            def fake_run(args, timeout=300):
                return json.dumps(listing)

            def failing_device(udid, name, app_arg, bundle, out_arg, runtime=None):
                raise RuntimeError("screen stayed flat")

            with (
                mock.patch.object(sim_launch_check, "run", side_effect=fake_run),
                mock.patch.object(sim_launch_check, "check_device", side_effect=failing_device),
                mock.patch.object(
                    sim_launch_check.time, "monotonic", side_effect=iter([300.0, 304.0])
                ),
                mock.patch.object(sim_launch_check.sys, "platform", "darwin"),
                mock.patch.object(
                    sys,
                    "argv",
                    [
                        "sim_launch_check.py",
                        "--app",
                        str(app),
                        "--out",
                        str(out),
                        "--device",
                        "IPHONE-UDID",
                        "--device",
                        "IPAD-UDID",
                    ],
                ),
                redirect_stdout(io.StringIO()),
            ):
                code = sim_launch_check.main()

            self.assertEqual(code, 1)
            result = json.loads((out / "result.json").read_text())
            self.assertFalse(result["passed"])
            self.assertEqual(result["error"], "screen stayed flat")
            self.assertEqual(result["seconds"], 4.0)
            self.assertIn("finishedAt", result)
            _, problems = release_gate_check_result(result)
            self.assertTrue(problems)


class CheckDeviceTest(unittest.TestCase):
    def test_check_device_records_runtime_and_keeps_launch_behavior(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = root / "Runner.app"
            app.mkdir()
            out = root / "out"
            out.mkdir()
            shot = root / "shot.png"
            shot.write_bytes(b"fake png")
            commands = []

            class Completed:
                returncode = 0
                stdout = ""
                stderr = ""

            def fake_run(args, timeout=300):
                commands.append(args)
                if args[:3] == ["xcrun", "simctl", "launch"]:
                    return "com.example.app: 123\n"
                if args[:3] == ["xcrun", "simctl", "spawn"]:
                    return "123\tUIKitApplication:com.example.app\n"
                return ""

            def fake_subprocess_run(args, **kwargs):
                commands.append(args)
                return Completed()

            with (
                mock.patch.object(sim_launch_check, "run", side_effect=fake_run),
                mock.patch.object(
                    sim_launch_check.subprocess, "run", side_effect=fake_subprocess_run
                ),
                mock.patch.object(
                    sim_launch_check, "paint_budget", return_value=(True, 0, shot)
                ),
                mock.patch.object(sim_launch_check.time, "sleep", return_value=None),
            ):
                record = sim_launch_check.check_device(
                    "UDID",
                    "iPhone 17",
                    app,
                    "com.example.app",
                    out,
                    runtime="27.1",
                )

            self.assertEqual(record["runtime"], "27.1")
            self.assertEqual(len(record["launches"]), 2)
            self.assertTrue(all(launch["alive"] and launch["painted"] for launch in record["launches"]))
            uninstall_index = next(
                index
                for index, command in enumerate(commands)
                if command[:3] == ["xcrun", "simctl", "uninstall"]
            )
            install_index = next(
                index
                for index, command in enumerate(commands)
                if command[:3] == ["xcrun", "simctl", "install"]
            )
            self.assertLess(uninstall_index, install_index)
            launches = [
                command for command in commands if command[:3] == ["xcrun", "simctl", "launch"]
            ]
            self.assertEqual(len(launches), 2)


if __name__ == "__main__":
    unittest.main()
