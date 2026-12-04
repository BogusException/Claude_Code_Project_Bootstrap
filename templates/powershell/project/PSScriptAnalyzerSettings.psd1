# PSScriptAnalyzer rules for this project. test.ps1 uses this file.
# Editors use it too: VS Code reads it with "powershell.scriptAnalysis.settingsPath".
# Rule list: Get-ScriptAnalyzerRule | Select-Object RuleName, Severity
# Skip one finding in code with:
#   [Diagnostics.CodeAnalysis.SuppressMessageAttribute('RuleName', '', Justification = 'why')]
@{
    Severity     = @('Error', 'Warning')

    # Add a rule name here to turn it off for the whole project. Say why in a comment.
    ExcludeRules = @()

    Rules        = @{
        # The code must parse on Windows PowerShell 5.1 and on PowerShell 7.
        PSUseCompatibleSyntax      = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }

        # Formatting. Invoke-Formatter -ScriptDefinition (Get-Content x.ps1 -Raw) -Settings ./PSScriptAnalyzerSettings.psd1
        # applies the same rules.
        PSPlaceOpenBrace           = @{
            Enable             = $true
            OnSameLine         = $true
            NewLineAfter       = $true
            IgnoreOneLineBlock = $true
        }
        PSPlaceCloseBrace          = @{
            Enable             = $true
            # $true: "else", "catch" and "finally" start on a new line after "}".
            NewLineAfter       = $true
            IgnoreOneLineBlock = $true
            NoEmptyLineBefore  = $false
        }
        PSUseConsistentIndentation = @{
            Enable              = $true
            IndentationSize     = 4
            Kind                = 'space'
            PipelineIndentation = 'IncreaseIndentationForFirstPipeline'
        }
        PSUseConsistentWhitespace  = @{
            Enable          = $true
            CheckOpenBrace  = $true
            CheckOpenParen  = $true
            CheckOperator   = $false
            CheckSeparator  = $true
            CheckInnerBrace = $true
            CheckPipe       = $true
        }
        PSAlignAssignmentStatement = @{
            Enable         = $false
        }
        PSUseCorrectCasing         = @{
            Enable = $true
        }
    }
}
