#!/usr/bin/env python3
"""Scan tracked repo files for sensitive data.

Detects credential-like assignments (passwords, secrets, API keys, tokens,
session ids), well-known token formats (GitHub, AWS, Slack, Google, JWT),
private key blocks, hardcoded user home paths and auth/cookie headers.

Run with: python3 tests/test_no_sensitive_data.py
"""

import os
import re
import subprocess
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SELF = os.path.abspath(__file__)
MAX_FILE_BYTES = 1_000_000

PATTERNS = [
    ("private key block", re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")),
    (
        "GitHub token",
        re.compile(r"gh[posuhr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}"),
    ),
    ("AWS access key id", re.compile(r"AKIA[0-9A-Z]{16}")),
    ("Slack token", re.compile(r"xox[baprs]-[A-Za-z0-9-]{10,}")),
    ("Google API key", re.compile(r"AIza[0-9A-Za-z_-]{35}")),
    (
        "JWT",
        re.compile(r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"),
    ),
    (
        "credential assignment",
        re.compile(
            r"(?i)\b(password|passwd|secret|api[_-]?key|access[_-]?key|"
            r"auth[_-]?token|session[_-]?id|client[_-]?secret|private[_-]?token)"
            r"\b\s*[:=]\s*[\"'][^\"'\s]{6,}[\"']"
        ),
    ),
    ("hardcoded user home path", re.compile(r"/home/[a-z0-9_.-]+/")),
    (
        "authorization header with value",
        re.compile(r"(?i)authorization:\s*(?:bearer|basic)\s+\S{6,}"),
    ),
    ("cookie header with value", re.compile(r"(?i)^cookie:\s*\w+=\S+", re.MULTILINE)),
]


def tracked_files() -> list:
    try:
        out = subprocess.run(
            ["git", "-C", REPO_ROOT, "ls-files"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        return [os.path.join(REPO_ROOT, f) for f in out.splitlines() if f]
    except (OSError, subprocess.SubprocessError):
        files = []
        for dirpath, dirnames, filenames in os.walk(REPO_ROOT):
            dirnames[:] = [d for d in dirnames if d != ".git"]
            files.extend(os.path.join(dirpath, f) for f in filenames)
        return files


class TestNoSensitiveData(unittest.TestCase):
    def test_no_sensitive_data_in_tracked_files(self):
        violations = []
        scanned = 0
        for path in tracked_files():
            if os.path.abspath(path) == SELF:
                continue
            if not os.path.isfile(path) or os.path.getsize(path) > MAX_FILE_BYTES:
                continue
            with open(path, "rb") as f:
                raw = f.read()
            try:
                text = raw.decode("utf-8")
            except UnicodeDecodeError:
                continue
            scanned += 1
            rel = os.path.relpath(path, REPO_ROOT)
            for lineno, line in enumerate(text.splitlines(), 1):
                for name, rx in PATTERNS:
                    if rx.search(line):
                        violations.append(f"{rel}:{lineno}: {name}: {line.strip()}")
        self.assertEqual(
            violations,
            [],
            f"Sensitive data found in {len(violations)} line(s):\n"
            + "\n".join(violations),
        )

    def test_scanner_actually_scans_files(self):
        self.assertGreaterEqual(len(tracked_files()), 5)
        self.assertGreaterEqual(
            sum(1 for p in tracked_files() if os.path.getsize(p) <= MAX_FILE_BYTES), 5
        )


if __name__ == "__main__":
    unittest.main()
