#!/usr/bin/env bash
# Runs src/program.ps1 with PowerShell 7 (pwsh). Arguments pass through unchanged:
#   ./run.sh -Name alpha -Format Json
# The current folder does not change, so relative paths in arguments still work.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v pwsh >/dev/null 2>&1 || { echo "run.sh: pwsh not found. See docs/powershell.md section 2." >&2; exit 1; }
exec pwsh -NoProfile -File "$SCRIPT_DIR/src/program.ps1" "$@"
