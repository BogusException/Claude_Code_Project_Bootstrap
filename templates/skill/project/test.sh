#!/usr/bin/env bash
# Runs every tests/test_*.sh, then the pytest files when there are any. Exits non-zero if one fails.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR" || exit 1
# The project venv, never a Python that happens to be first on PATH.
PYTHON="$SCRIPT_DIR/.venv/bin/python"

failed=0
for test_file in tests/test_*.sh; do
    [ -e "$test_file" ] || continue
    echo "== $test_file"
    bash "$test_file" || failed=1
done

if compgen -G "tests/test_*.py" >/dev/null; then
    echo "== pytest"
    if "$PYTHON" -c "import pytest" 2>/dev/null; then
        "$PYTHON" -m pytest tests -q "$@" || failed=1
    else
        echo "FAIL  pytest is not installed in .venv  -> run: .venv/bin/python -m pip install pytest"
        failed=1
    fi
fi

if [ "$failed" -eq 0 ]; then echo "ALL TESTS PASSED"; else echo "SOME TESTS FAILED"; fi
exit "$failed"
