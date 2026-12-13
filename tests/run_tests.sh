#!/usr/bin/env bash
# Run all tests: Python unit tests + shell integration tests.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "== Python unit tests (lid-watcher.py) =="
python3 tests/test_lid_watcher.py -v

echo
echo "== Shell integration tests (lid-console.sh) =="
bash tests/test_lid_console.sh
