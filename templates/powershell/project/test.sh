#!/usr/bin/env bash
# Runs the PowerShell checks (test.ps1: PSScriptAnalyzer, then Pester).
# Then runs the Python tests when tests/ has test_*.py files.
# Arguments pass to test.ps1: ./test.sh -SkipAnalyzer
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"
command -v pwsh >/dev/null 2>&1 || { echo "test.sh: pwsh not found. See docs/powershell.md section 2." >&2; exit 1; }
pwsh -NoProfile -NonInteractive -File ./test.ps1 "$@"

if compgen -G 'tests/test_*.py' >/dev/null; then
    PY=.venv/bin/python
    [[ -x "$PY" ]] || { echo "test.sh: .venv is missing. Run: python3 -m venv .venv" >&2; exit 1; }
    if "$PY" -c 'import pytest' 2>/dev/null; then
        "$PY" -m pytest -q tests
    else
        "$PY" -m unittest discover -s tests
    fi
fi
