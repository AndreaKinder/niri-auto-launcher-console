#!/usr/bin/env python3
"""Automatic console mode watcher for Niri.

Niri does not expose lid events as keybinds, so this daemon polls the lid
state in /proc/acpi/button/lid/*/state and runs lid-console.sh:

- Lid closed + external output connected -> `lid-console.sh close`
- Lid open                             -> `lid-console.sh open`

The external output, polling interval and other options are read from
~/.config/niri/auto-console.conf (or the NIRI_AUTO_CONSOLE_CONF env var).
Uses only the Python 3 standard library.
"""

import fcntl
import glob
import os
import signal
import subprocess
import sys
import time

CONF_FILE = os.environ.get(
    "NIRI_AUTO_CONSOLE_CONF",
    os.path.expanduser("~/.config/niri/auto-console.conf"),
)
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(SCRIPT_DIR, "lid-console.sh")

_running = True


def _handle_signal(_signum: int, _frame: object) -> None:
    global _running
    _running = False


def load_config() -> dict:
    """Read the key=value configuration file with defaults."""
    defaults = {
        "OUTPUT_NAME": "HDMI-A-1",
        "SCAN_INTERVAL": "0.7",
    }
    cfg = dict(defaults)
    try:
        with open(CONF_FILE, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, _, value = line.partition("=")
                cfg[key.strip()] = value.strip().strip('"').strip("'")
    except OSError:
        pass
    return cfg


CFG = load_config()
SCAN_INTERVAL = float(CFG.get("SCAN_INTERVAL", "0.7"))
OUTPUT_NAME = CFG.get("OUTPUT_NAME", "HDMI-A-1")


def lid_closed() -> bool:
    """True if any laptop lid is closed."""
    for path in glob.glob("/proc/acpi/button/lid/*/state"):
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as f:
                if "closed" in f.read().lower():
                    return True
        except OSError:
            continue
    return False


def output_present() -> bool:
    try:
        res = subprocess.run(
            ["niri", "msg", "outputs"],
            capture_output=True,
            text=True,
            timeout=2.0,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    return OUTPUT_NAME in res.stdout


def run_action(action: str) -> None:
    try:
        subprocess.run(
            [SCRIPT, action],
            capture_output=True,
            timeout=15.0,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        pass


def console_state() -> bool:
    return os.path.exists(f"/tmp/niri-auto-console-{os.getuid()}.flag")


def main() -> int:
    signal.signal(signal.SIGTERM, _handle_signal)
    signal.signal(signal.SIGINT, _handle_signal)

    # Single instance
    lock_path = f"/tmp/niri-auto-console-watcher-{os.getuid()}.lock"
    lock_file = open(lock_path, "w")
    try:
        fcntl.flock(lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return 0

    prev_closed = lid_closed()
    if prev_closed and output_present() and not console_state():
        run_action("close")

    while _running:
        time.sleep(SCAN_INTERVAL)
        closed = lid_closed()
        if closed == prev_closed:
            # No transition: retry only if the lid is still closed and the
            # external output was connected afterwards (no flag yet)
            if closed and output_present() and not console_state():
                run_action("close")
            continue

        if closed:
            # open -> closed transition
            if output_present() and not console_state():
                run_action("close")
        else:
            # closed -> open transition
            run_action("open")
        prev_closed = closed

    lock_file.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
