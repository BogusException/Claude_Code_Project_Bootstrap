# {{PROJECT_NAME}}

A PowerShell project. The scripts run on Windows PowerShell 5.1 and PowerShell 7+.

## Layout

| Path | Contents |
|------|----------|
| `src/program.ps1` | Main script. Starts as a tutorial template: delete the sections you do not need. |
| `tests/program.Tests.ps1` | Pester tests for the main script. |
| `test.ps1` | Runs PSScriptAnalyzer, then Pester. Works on Windows and Linux. |
| `test.sh`, `run.sh` | Linux wrappers for `test.ps1` and `src/program.ps1`. |
| `PSScriptAnalyzerSettings.psd1` | Lint and format rules. |
| `config/settings.json` | Settings that are not secret. `program.ps1` reads them. |
| `.env.example` | Copy to `.env` for secrets. `.env` is git-ignored. |
| `docs/powershell.md` | How to run, test, sign and change the scripts. |

## Setup (one time on each machine)

```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
```

On Linux, install PowerShell 7 (`pwsh`) first. On Windows, see docs/powershell.md section 3
for the execution policy.

## Run

```powershell
# Windows
.\src\program.ps1 -Name alpha -Format Json
# Linux
./run.sh -Name alpha -Format Json
# Help for every parameter
Get-Help ./src/program.ps1 -Full
```

## Test

```powershell
.\test.ps1     # Windows
./test.sh      # Linux
```

## Python helpers

The project also has a Python venv for helper scripts:

```bash
source .venv/bin/activate
pip install -r requirements.txt
```

## Claude Code

```bash
claude
```
