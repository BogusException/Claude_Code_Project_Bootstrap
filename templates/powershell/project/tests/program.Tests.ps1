# Pester tests (version 5 or later) for src/program.ps1.
# Run every check: ./test.sh on Linux, .\test.ps1 on Windows.
# Run this file only: Invoke-Pester -Path ./tests/program.Tests.ps1 -Output Detailed
#
# Pester works in two phases. Discovery reads the Describe and It blocks. Run executes them.
# Code outside BeforeAll, BeforeEach and It runs only during Discovery, so put setup in BeforeAll.
# $TestDrive is a temporary folder that Pester removes after each Describe.

BeforeAll {
    $script:Program = Join-Path -Path $PSScriptRoot -ChildPath '../src/program.ps1'
    # The PowerShell that runs the tests: powershell.exe on 5.1, pwsh on 7.
    $script:Shell = (Get-Process -Id $PID).Path

    # Runs the script in a new process, the way a scheduler or RMM tool runs it.
    # -File passes each argument as one string: use it for exit codes, not for arrays.
    function Invoke-ProgramProcess {
        param([string[]]$ArgumentList = @())
        $output = & $script:Shell -NoProfile -NonInteractive -File $script:Program @ArgumentList 2>&1
        [pscustomobject]@{
            ExitCode = $LASTEXITCODE
            Output   = ($output | Out-String)
        }
    }
}

Describe 'program.ps1 structure' {
    It 'has no syntax errors' {
        $tokens = $null
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($script:Program, [ref]$tokens, [ref]$errors) | Out-Null
        $errors | Should -BeNullOrEmpty
    }

    It 'has comment-based help' {
        $help = Get-Help -Name $script:Program
        $help.Synopsis | Should -Not -BeNullOrEmpty
        @($help.Examples.Example).Count | Should -BeGreaterThan 0
    }

    It 'supports -WhatIf and -Confirm' {
        $parameters = (Get-Command -Name $script:Program).Parameters.Keys
        $parameters | Should -Contain 'WhatIf'
        $parameters | Should -Contain 'Confirm'
    }
}

Describe 'helper functions' {
    BeforeAll {
        # Dot-sourcing loads the functions. The script sees the '.' and skips the work.
        . $script:Program
    }

    It 'ConvertTo-ProgramResult returns a Program.Result object' {
        $result = ConvertTo-ProgramResult -Name 'alpha' -Iteration 2 -Tag 'demo' -Greeting 'Hi'
        $result.PSObject.TypeNames | Should -Contain 'Program.Result'
        $result.Message | Should -Be 'Hi, alpha'
        $result.Iteration | Should -Be 2
    }

    It 'ConvertTo-ProgramResult rejects a name with spaces or symbols' {
        { ConvertTo-ProgramResult -Name 'bad name!' } | Should -Throw -ExceptionType ([System.ArgumentException])
    }

    It 'Format-ProgramOutput -Format Json gives an array for one item' {
        $json = Format-ProgramOutput -InputObject @([pscustomobject]@{ Name = 'a' }) -Format Json
        $parsed = ConvertFrom-Json -InputObject $json
        @($parsed).Count | Should -Be 1
        $json.TrimStart() | Should -BeLike '`[*'
    }

    It 'Invoke-WithRetry retries, then returns the result' {
        $script:attempts = 0
        $value = Invoke-WithRetry -MaxAttempts 3 -DelaySeconds 0 -ScriptBlock {
            $script:attempts++
            if ($script:attempts -lt 3) { throw 'not yet' }
            'done'
        }
        $value | Should -Be 'done'
        $script:attempts | Should -Be 3
    }

    It 'Invoke-WithRetry throws after the last attempt' {
        { Invoke-WithRetry -MaxAttempts 2 -DelaySeconds 0 -ScriptBlock { throw 'always' } } | Should -Throw 'always'
    }

    It 'Get-Setting reads values from a JSON file' {
        $path = Join-Path -Path $TestDrive -ChildPath 'settings.json'
        Set-Content -LiteralPath $path -Value '{ "Greeting": "Hey", "Extra": 5 }'
        $setting = Get-Setting -Path $path
        $setting.Greeting | Should -Be 'Hey'
        $setting.Extra | Should -Be 5
        $setting.RetryCount | Should -Be 3
    }

    It 'Import-DotEnv sets environment variables' {
        $path = Join-Path -Path $TestDrive -ChildPath '.env'
        Set-Content -LiteralPath $path -Value @('# comment', 'PROGRAM_TEST_KEY="a b"')
        Import-DotEnv -Path $path
        $env:PROGRAM_TEST_KEY | Should -Be 'a b'
        Remove-Item -Path Env:PROGRAM_TEST_KEY
    }
}

Describe 'running the script' {
    It 'writes one result per name and count' {
        $json = & $script:Program -Name 'alpha', 'beta' -Count 2 -Format Json
        @(ConvertFrom-Json -InputObject ($json -join "`n")).Count | Should -Be 4
    }

    It 'takes names from the pipeline' {
        $results = 'alpha', 'beta' | & $script:Program
        @($results).Name | Should -Be @('alpha', 'beta')
    }

    It 'reads names from -InputPath and skips comments' {
        $path = Join-Path -Path $TestDrive -ChildPath 'names.txt'
        Set-Content -LiteralPath $path -Value @('alpha', '# skip me', '', 'beta')
        $results = & $script:Program -InputPath $path
        @($results).Name | Should -Be @('alpha', 'beta')
    }

    It 'exits 0 when every item works' {
        (Invoke-ProgramProcess -ArgumentList @('-Name', 'alpha')).ExitCode | Should -Be 0
    }

    It 'exits 4 when some items fail' {
        & $script:Program -Name 'alpha', 'bad name!' -ErrorAction SilentlyContinue 2>$null | Out-Null
        $LASTEXITCODE | Should -Be 4
    }

    It 'exits 2 when -OutputPath exists and -Force is not set' {
        $path = Join-Path -Path $TestDrive -ChildPath 'exists.json'
        Set-Content -LiteralPath $path -Value '[]'
        (Invoke-ProgramProcess -ArgumentList @('-Name', 'alpha', '-OutputPath', $path)).ExitCode | Should -Be 2
        (Invoke-ProgramProcess -ArgumentList @('-Name', 'alpha', '-OutputPath', $path, '-Force')).ExitCode | Should -Be 0
        @(Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).Count | Should -Be 1
    }

    It 'changes nothing with -WhatIf' {
        $path = Join-Path -Path $TestDrive -ChildPath 'whatif.csv'
        $run = Invoke-ProgramProcess -ArgumentList @('-Name', 'alpha', '-OutputPath', $path, '-Format', 'Csv', '-WhatIf')
        $run.ExitCode | Should -Be 0
        $path | Should -Not -Exist
    }

    It 'writes a log file with -LogPath' {
        $log = Join-Path -Path $TestDrive -ChildPath 'logs/program.log'
        (Invoke-ProgramProcess -ArgumentList @('-Name', 'alpha', '-LogPath', $log)).ExitCode | Should -Be 0
        Get-Content -LiteralPath $log -Raw | Should -Match 'Finished: 1 result'
    }
}
