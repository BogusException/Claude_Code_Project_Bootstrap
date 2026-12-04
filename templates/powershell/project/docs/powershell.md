# PowerShell

How to run, test, change and ship the scripts in this project.
The scripts run on Windows PowerShell 5.1 and PowerShell 7+.

## 1. Layout

| Path | Contents |
|------|----------|
| `src/program.ps1` | Main script (tutorial template). |
| `tests/*.Tests.ps1` | Pester tests. One file per script or module. |
| `test.ps1` | Lint (PSScriptAnalyzer), then tests (Pester). |
| `test.sh`, `run.sh` | Linux wrappers. |
| `PSScriptAnalyzerSettings.psd1` | Lint and format rules. |
| `config/settings.json` | Settings that are not secret. |
| `.env` | Secrets. Git-ignored. Start from `.env.example`. |
| `.editorconfig` | Encoding, line endings, indentation for editors. |
| `.gitattributes` | Line endings that git writes on checkout. |

## 2. Install the tools

Windows: Windows PowerShell 5.1 is part of Windows. PowerShell 7 is optional:
`winget install --id Microsoft.PowerShell`.

Linux (Ubuntu): install `pwsh` from the Microsoft package repository. Instructions:
https://learn.microsoft.com/powershell/scripting/install/install-ubuntu

Then, on each machine, in PowerShell:

```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
```

Windows PowerShell 5.1 ships Pester 3.4. `-SkipPublisherCheck` lets the newer Pester
install next to it. `test.ps1` loads the newest Pester 5 or later.

VS Code: install the PowerShell extension. Set
`"powershell.scriptAnalysis.settingsPath": "PSScriptAnalyzerSettings.psd1"` so the editor
shows the same findings as `test.ps1`.

## 3. Run

```powershell
.\src\program.ps1 -Name alpha, beta -Format Json      # Windows
./run.sh -Name alpha -Format Json                      # Linux
Get-Help ./src/program.ps1 -Full                       # every parameter and example
```

Windows execution policy: Windows client editions block scripts by default. Allow local
scripts for your account one time:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

A script downloaded from the internet is marked as remote. Check it, then run
`Unblock-File -Path .\src\program.ps1`. A scheduler or RMM tool can run a script without
a policy change: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\path\program.ps1`.

`-File` passes every argument as one string. `-Name alpha,beta` becomes the single name
`alpha,beta`. Use `-InputPath` with a file of names, or call the script from PowerShell.

## 4. Test and lint

```powershell
.\test.ps1                 # Windows: lint, then tests
./test.sh                  # Linux: the same, then Python tests if tests/ has test_*.py
.\test.ps1 -SkipAnalyzer   # tests only
Invoke-Pester -Path ./tests/program.Tests.ps1 -Output Detailed   # one file
```

`test.ps1` exits 1 when PSScriptAnalyzer has a finding or a test fails. Test results go to
`TestResults/testResults.xml` (git-ignored, NUnit format for CI).

Fix formatting automatically:

```powershell
$path = './src/program.ps1'
$text = Invoke-Formatter -ScriptDefinition (Get-Content -LiteralPath $path -Raw) -Settings ./PSScriptAnalyzerSettings.psd1
Set-Content -LiteralPath $path -Value $text -NoNewline -Encoding utf8BOM   # PowerShell 7
```

How the tests reach the functions: a test dot-sources the script (`. ./src/program.ps1`).
The script sees that it was dot-sourced and only defines its functions. Keep new functions
inside the `begin` block so this still works.

## 5. Code for 5.1 and 7

PSScriptAnalyzer (`PSUseCompatibleSyntax`) stops syntax that 5.1 cannot parse. It does not
see every command or parameter difference. Do not use:

| PowerShell 7 only | Use this in 5.1 and 7 |
|-------------------|-----------------------|
| `$a ?? $b`, `$a ??= $b` | `if ($null -eq $a) { $b } else { $a }` |
| `$c ? $x : $y` | `if ($c) { $x } else { $y }` |
| `cmd1 && cmd2`, `cmd1 \|\| cmd2` | `cmd1; if ($?) { cmd2 }` |
| `$obj?.Property` | `if ($obj) { $obj.Property }` |
| `ForEach-Object -Parallel` | `Start-Job`, or a runspace pool |
| `clean { }` block | `try { } finally { }` |
| `$IsWindows`, `$IsLinux`, `$IsMacOS` | `[System.Environment]::OSVersion.Platform` |
| `ConvertFrom-Json -AsHashtable` | Walk `$obj.PSObject.Properties` |
| `Get-Content -AsByteStream` | `[System.IO.File]::ReadAllBytes($path)` |
| `ValidateScript(..., ErrorMessage = '...')` | `throw 'message'` inside the script block |
| `Join-Path a b c` (more than one child) | `Join-Path (Join-Path a b) c` |
| `-Encoding utf8NoBOM`, `utf8BOM` | `-Encoding UTF8` (5.1 writes a BOM) |
| `ConvertTo-Csv` without `-NoTypeInformation` | Always add `-NoTypeInformation` |

Test on both versions before a release when you can: `powershell.exe -File .\test.ps1` and
`pwsh -File .\test.ps1`.

## 6. Encoding and line endings

- `.ps1`, `.psm1`, `.psd1`: UTF-8 with BOM (`.editorconfig`). Windows PowerShell 5.1 reads a
  file without a BOM as ANSI, and non-ASCII text breaks. ASCII-only files work either way.
- Line endings: LF for PowerShell files on every OS (`.gitattributes`). Both versions read LF.
  Batch files (`.cmd`, `.bat`) use CRLF.
- Do not put a `#!` line at the top of a `.ps1` file. The BOM comes first, so the shebang
  does not work. Use `run.sh`, or `pwsh -File`.

## 7. Sign scripts

Machines with the `AllSigned` policy run only signed scripts. Sign with a code-signing
certificate after the last change:

```powershell
$cert = Get-ChildItem -Path Cert:\CurrentUser\My -CodeSigningCert | Select-Object -First 1
Set-AuthenticodeSignature -FilePath .\src\program.ps1 -Certificate $cert -TimestampServer 'http://timestamp.digicert.com'
Get-AuthenticodeSignature -FilePath .\src\program.ps1
```

Any change to the file after signing makes the signature invalid. Sign again after each
change. Fixed line endings (section 6) keep a signature valid after a git clone.

## 8. Remove the tutorial parts

`src/program.ps1` has sections that start with `# ==== SECTION:`. A section marked
`(optional)` can go. When you delete a section, also delete:

1. the parameters it uses, and their `.PARAMETER` help;
2. its tests in `tests/program.Tests.ps1`;
3. its keys in `config/settings.json`.

Then run the tests. PSScriptAnalyzer reports parameters that nothing uses
(`PSReviewUnusedParameter`). Rename `program.ps1` to a `Verb-Noun.ps1` name that says what
the script does, and change the path in `run.sh`, `tests/program.Tests.ps1` and this file.

## 9. Folder name

PowerShell projects use the `ps-` prefix (for example `ps-user-report`). `mkproj` picks the
`powershell` template for a name that starts with `ps-`, and `mkproj audit` expects the
prefix on a project made from this template.
