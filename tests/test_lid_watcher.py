#!/usr/bin/env python3
"""Unit tests for scripts/lid-watcher.py.

Uses only the standard library (unittest), no external dependencies.
Run with: python3 tests/test_lid_watcher.py
"""

import importlib.util
import os
import sys
import tempfile
import unittest
from unittest import mock

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WATCHER_PATH = os.path.join(REPO_ROOT, "scripts", "lid-watcher.py")

os.environ["NIRI_AUTO_CONSOLE_CONF"] = "/nonexistent/niri-auto-console-test.conf"


def load_watcher_module():
    spec = importlib.util.spec_from_file_location("lid_watcher", WATCHER_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


lid_watcher = load_watcher_module()


class TestLoadConfig(unittest.TestCase):
    def test_defaults_when_file_missing(self):
        with mock.patch.object(lid_watcher, "CONF_FILE", "/nonexistent/conf"):
            cfg = lid_watcher.load_config()
        self.assertEqual(cfg["OUTPUT_NAME"], "HDMI-A-1")
        self.assertEqual(cfg["SCAN_INTERVAL"], "0.7")

    def test_reads_key_value_pairs(self):
        with tempfile.NamedTemporaryFile(
            "w", suffix=".conf", delete=False
        ) as f:
            f.write("# comment line\n")
            f.write("\n")
            f.write("OUTPUT_NAME = DP-2\n")
            f.write('SCAN_INTERVAL="1.5"\n')
            f.write("QUOTED='single'\n")
            f.write("no-equals-line\n")
            path = f.name
        try:
            with mock.patch.object(lid_watcher, "CONF_FILE", path):
                cfg = lid_watcher.load_config()
        finally:
            os.unlink(path)
        self.assertEqual(cfg["OUTPUT_NAME"], "DP-2")
        self.assertEqual(cfg["SCAN_INTERVAL"], "1.5")
        self.assertEqual(cfg["QUOTED"], "single")

    def test_env_var_selects_config_file(self):
        with tempfile.NamedTemporaryFile(
            "w", suffix=".conf", delete=False
        ) as f:
            f.write("OUTPUT_NAME=ENV-OUTPUT\n")
            path = f.name
        old = os.environ.get("NIRI_AUTO_CONSOLE_CONF")
        os.environ["NIRI_AUTO_CONSOLE_CONF"] = path
        try:
            module = load_watcher_module()
            self.assertEqual(module.CONF_FILE, path)
            self.assertEqual(module.OUTPUT_NAME, "ENV-OUTPUT")
        finally:
            if old is None:
                del os.environ["NIRI_AUTO_CONSOLE_CONF"]
            else:
                os.environ["NIRI_AUTO_CONSOLE_CONF"] = old
            os.unlink(path)


class TestLidClosed(unittest.TestCase):
    def test_closed_when_state_contains_closed(self):
        with mock.patch.object(
            lid_watcher.glob, "glob", return_value=["/proc/acpi/button/lid/LID0/state"]
        ), mock.patch(
            "builtins.open", mock.mock_open(read_data="state: closed\n")
        ):
            self.assertTrue(lid_watcher.lid_closed())

    def test_open_when_state_is_open(self):
        with mock.patch.object(
            lid_watcher.glob, "glob", return_value=["/proc/acpi/button/lid/LID0/state"]
        ), mock.patch(
            "builtins.open", mock.mock_open(read_data="state: open\n")
        ):
            self.assertFalse(lid_watcher.lid_closed())

    def test_false_when_no_lid_devices(self):
        with mock.patch.object(lid_watcher.glob, "glob", return_value=[]):
            self.assertFalse(lid_watcher.lid_closed())

    def test_skips_unreadable_state_files(self):
        with mock.patch.object(
            lid_watcher.glob,
            "glob",
            return_value=[
                "/proc/acpi/button/lid/LID0/state",
                "/proc/acpi/button/lid/LID1/state",
            ],
        ), mock.patch(
            "builtins.open",
            mock.mock_open(read_data="state: open\n"),
        ) as mopen:
            mopen.side_effect = [OSError("denied"), mock.mock_open(read_data="closed")()]
            self.assertTrue(lid_watcher.lid_closed())


class TestOutputPresent(unittest.TestCase):
    def setUp(self):
        self._orig = lid_watcher.OUTPUT_NAME
        lid_watcher.OUTPUT_NAME = "HDMI-A-1"

    def tearDown(self):
        lid_watcher.OUTPUT_NAME = self._orig

    def test_true_when_output_in_listing(self):
        res = mock.Mock(stdout='"HDMI-A-1" connected (EDID ...)\n')
        with mock.patch.object(
            lid_watcher.subprocess, "run", return_value=res
        ) as run:
            self.assertTrue(lid_watcher.output_present())
        args, kwargs = run.call_args
        self.assertEqual(args[0], ["niri", "msg", "outputs"])

    def test_false_when_output_missing(self):
        res = mock.Mock(stdout='"eDP-1" connected\n')
        with mock.patch.object(lid_watcher.subprocess, "run", return_value=res):
            self.assertFalse(lid_watcher.output_present())

    def test_false_when_niri_fails(self):
        with mock.patch.object(
            lid_watcher.subprocess, "run", side_effect=OSError("no niri")
        ):
            self.assertFalse(lid_watcher.output_present())


class TestConsoleState(unittest.TestCase):
    def test_flag_path_uses_uid(self):
        with mock.patch.object(lid_watcher.os, "getuid", return_value=4242), \
             mock.patch.object(lid_watcher.os.path, "exists", return_value=True) as exists:
            self.assertTrue(lid_watcher.console_state())
        exists.assert_called_once_with("/tmp/niri-auto-console-4242.flag")

    def test_false_when_no_flag(self):
        with mock.patch.object(lid_watcher.os, "getuid", return_value=4242), \
             mock.patch.object(lid_watcher.os.path, "exists", return_value=False):
            self.assertFalse(lid_watcher.console_state())


class TestRunAction(unittest.TestCase):
    def test_invokes_console_script_with_action(self):
        with mock.patch.object(
            lid_watcher.subprocess, "run"
        ) as run:
            lid_watcher.run_action("close")
        args, kwargs = run.call_args
        self.assertEqual(args[0], [lid_watcher.SCRIPT, "close"])
        self.assertEqual(kwargs.get("timeout"), 15.0)

    def test_swallows_subprocess_errors(self):
        with mock.patch.object(
            lid_watcher.subprocess, "run", side_effect=OSError("boom")
        ):
            lid_watcher.run_action("open")


class TestMainLockHeld(unittest.TestCase):
    def test_returns_zero_when_another_instance_holds_lock(self):
        with mock.patch.object(lid_watcher.os, "getuid", return_value=1000), \
             mock.patch("builtins.open", mock.mock_open()), \
             mock.patch.object(
                 lid_watcher.fcntl, "flock", side_effect=BlockingIOError
             ):
            self.assertEqual(lid_watcher.main(), 0)


if __name__ == "__main__":
    unittest.main()
