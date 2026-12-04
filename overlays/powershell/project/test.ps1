<#
.SYNOPSIS
    Runs the project checks: PSScriptAnalyzer (lint), then Pester (tests).

.DESCRIPTION
    Works on Windows PowerShell 5.1 and PowerShell 7. On Linux, ./test.sh runs this file.
    Lints src/, tests/ and this file with the rules in PSScriptAnalyzerSettings.psd1.
    Runs every *.Tests.ps1 file in tests/ and writes TestResults/testResults.xml (NUnit XML).

    Install the tools one time on each machine:
        Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck
        Install-Module PSScriptAnalyzer -Scope CurrentUser -Force

.PARAMETER SkipAnalyzer
    Run the tests only.

.EXAMPLE
    PS> .\test.ps1

.NOTES
    Exit code 0 when every check passes, 1 when a check fails or a tool is missing.
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$SkipAnalyzer
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$failed = $false

if (-not $SkipAnalyzer) {
    if (Get-Module -ListAvailable -Name PSScriptAnalyzer) {
        $settings = Join-Path -Path $PSScriptRoot -ChildPath 'PSScriptAnalyzerSettings.psd1'
        # Lint only project code. .venv/ has PowerShell files from Python that are not ours.
        $targets = @('src', 'tests') |
            ForEach-Object { Join-Path -Path $PSScriptRoot -ChildPath $_ } |
            Where-Object { Test-Path -LiteralPath $_ }
        $targets = @($targets) + $PSCommandPath
        $findings = @(foreach ($target in $targets) {
                Invoke-ScriptAnalyzer -Path $target -Recurse -Settings $settings
            })
        if ($findings.Count -gt 0) {
            $findings | Format-Table -Property Severity, RuleName, ScriptName, Line, Message -AutoSize -Wrap | Out-String -Width 200 | Write-Output
            Write-Output "PSScriptAnalyzer: $($findings.Count) finding(s)"
            $failed = $true
        }
        else {
            Write-Output 'PSScriptAnalyzer: no findings'
        }
    }
    else {
        Write-Warning 'PSScriptAnalyzer is not installed. Lint skipped. Install-Module PSScriptAnalyzer -Scope CurrentUser'
    }
}

# Windows PowerShell 5.1 ships Pester 3.4. These tests need Pester 5 or later.
$pester = Get-Module -ListAvailable -Name Pester |
    Where-Object { $_.Version -ge [version]'5.0' } |
    Sort-Object -Property Version -Descending |
    Select-Object -First 1
if (-not $pester) {
    Write-Error -Message 'Pester 5 or later is not installed. Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -Force -SkipPublisherCheck' -ErrorAction Continue
    exit 1
}
Import-Module -ModuleInfo $pester

$config = New-PesterConfiguration
$config.Run.Path = Join-Path -Path $PSScriptRoot -ChildPath 'tests'
$config.Run.PassThru = $true
$config.Output.Verbosity = 'Detailed'
$config.TestResult.Enabled = $true
$config.TestResult.OutputPath = Join-Path -Path $PSScriptRoot -ChildPath 'TestResults/testResults.xml'
$result = Invoke-Pester -Configuration $config
if ($result.Result -ne 'Passed') { $failed = $true }

if ($failed) { exit 1 }
exit 0
