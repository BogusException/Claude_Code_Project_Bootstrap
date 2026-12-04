<#
.SYNOPSIS
    Tutorial template for a PowerShell script. Replace this line with one sentence about your script.

.DESCRIPTION
    program.ps1 is the starting point for {{PROJECT_NAME}}. It shows, in working code, the parts
    that a production script usually needs:

      - comment-based help (this block). Get-Help reads it.
      - #Requires statements
      - [CmdletBinding()] with -WhatIf and -Confirm (SupportsShouldProcess)
      - parameters: parameter sets, pipeline input, aliases, validation, credentials, switches
      - begin / process / end blocks
      - logging to the PowerShell streams and to a file
      - error handling, retries and exit codes
      - settings from a JSON file and secrets from a .env file
      - output as objects, text, JSON or CSV

    The demo work is simple on purpose: for each name, the script builds a result object.
    Replace ConvertTo-ProgramResult with your real work.

    Each part starts with a banner like this one:
        # ==== SECTION: Logging (optional) ====
    "(optional)" means you can delete the whole section. Delete what you do not need, then
    run the tests: ./test.sh on Linux, .\test.ps1 on Windows.

    The script runs on Windows PowerShell 5.1 and on PowerShell 7+ (Windows, Linux, macOS).
    Do not use syntax that only PowerShell 7 has. docs/powershell.md lists it.

.PARAMETER Name
    One or more names to process. You can pipe names to the script.
    Default: the name of this computer.

.PARAMETER InputPath
    A text file with one name on each line. Blank lines and lines that start with # are ignored.
    You cannot use -InputPath and -Name together (they are in different parameter sets).

.PARAMETER Format
    How to write the results: Object (default, for the pipeline), Text (a table), Json or Csv.

.PARAMETER Count
    How many times to process each name. 1 to 100. Default: 1.

.PARAMETER Tag
    A short label added to each result. Letters, digits, underscore and hyphen. Default: default.

.PARAMETER OutputPath
    Write the results to this file instead of the pipeline. The file format comes from -Format
    (Object is written as JSON). The script stops with exit code 2 if the file exists,
    unless you also give -Force.

.PARAMETER Force
    Overwrite -OutputPath when it exists.

.PARAMETER PassThru
    With -OutputPath: also write the result objects to the pipeline.

.PARAMETER LogPath
    Also write log lines to this file. The folder is created when it does not exist.

.PARAMETER ConfigPath
    A JSON settings file. Default: config/settings.json in the project.
    Settings in the file replace the built-in defaults.

.PARAMETER Credential
    An account for the work, when the work needs one. Use Get-Credential to make it.
    Never pass a password as plain text.

.PARAMETER TimeoutSeconds
    The longest time that one item can spend in retries. 1 to 3600. Default: 30.

.EXAMPLE
    PS> ./src/program.ps1
    Processes the name of this computer one time and writes one object.

.EXAMPLE
    PS> ./src/program.ps1 -Name alpha, beta -Count 2 -Format Json
    Writes 4 results as a JSON array.

.EXAMPLE
    PS> 'alpha', 'beta' | ./src/program.ps1 -Verbose
    Takes the names from the pipeline and shows the Verbose log lines.

.EXAMPLE
    PS> ./src/program.ps1 -InputPath ./names.txt -OutputPath ./out/results.csv -Format Csv -WhatIf
    Shows what the script would write, and writes nothing.

.EXAMPLE
    PS> ./src/program.ps1 -Name alpha -LogPath ./logs/program.log -InformationAction Continue
    Shows the Info log lines on the console and also writes them to a log file.

.INPUTS
    System.String. You can pipe names to this script.

.OUTPUTS
    Program.Result objects (PSCustomObject). With -Format Text, Json or Csv: System.String.

.NOTES
    Project    : {{PROJECT_NAME}}
    Requires   : Windows PowerShell 5.1 or PowerShell 7+
    Exit codes : 0 success
                 1 unexpected error
                 2 bad input (for example, -OutputPath exists and -Force is not set)
                 3 input not found
                 4 one or more items failed, the others succeeded

.LINK
    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
#>

# ==== SECTION: Requirements ====
# #Requires stops the script before it runs when a condition is false.
# It must start at the beginning of a line. More options (remove the leading "# " to use one):
#   #Requires -RunAsAdministrator
#       Windows only: stop unless the session is elevated.
#   #Requires -Modules @{ ModuleName = 'ActiveDirectory'; ModuleVersion = '1.0' }
#       Stop unless the module is installed.
#   #Requires -PSEdition Core
#       PowerShell 7+ only. This removes Windows PowerShell 5.1 support.
#Requires -Version 5.1

# ==== SECTION: Script parameters ====
# [CmdletBinding()] makes the script an "advanced script". It gets the common parameters
# (-Verbose, -Debug, -ErrorAction, -WarningAction, -InformationAction, -OutVariable, ...).
#   SupportsShouldProcess   adds -WhatIf and -Confirm. Use $PSCmdlet.ShouldProcess() before
#                           every change (file, registry, service, account, remote call).
#   ConfirmImpact           Medium: PowerShell asks for confirmation only with -Confirm,
#                           or when $ConfirmPreference is Medium or Low.
#   DefaultParameterSetName the set to use when the arguments do not choose one.
#   PositionalBinding       $false: only parameters with Position can be given without a name.
[CmdletBinding(
    SupportsShouldProcess = $true,
    ConfirmImpact = 'Medium',
    DefaultParameterSetName = 'ByName',
    PositionalBinding = $false
)]
[OutputType([pscustomobject], [string])]
param(
    # Parameter attributes:
    #   ParameterSetName                 the set this parameter belongs to
    #   Position = 0                     can be given without its name: ./program.ps1 alpha
    #   ValueFromPipeline                takes strings piped to the script
    #   ValueFromPipelineByPropertyName  takes the Name property of piped objects
    #   Alias                            other names for the parameter (-ComputerName, -CN)
    [Parameter(
        ParameterSetName = 'ByName',
        Position = 0,
        ValueFromPipeline = $true,
        ValueFromPipelineByPropertyName = $true,
        HelpMessage = 'One or more names to process.'
    )]
    [Alias('ComputerName', 'CN')]
    [ValidateCount(1, 50)]
    [ValidateNotNullOrEmpty()]
    [string[]]$Name = @([System.Environment]::MachineName),

    # Mandatory = $true: PowerShell asks for a value when it is missing (in an interactive
    # session) or stops with an error (in a non-interactive session).
    # ValidateScript runs before the script starts. A throw gives the user a clear message.
    # (The ErrorMessage argument of ValidateScript exists only in PowerShell 7, so use throw.)
    [Parameter(ParameterSetName = 'ByPath', Mandatory = $true)]
    [ValidateScript({
            if (Test-Path -LiteralPath $_ -PathType Leaf) { return $true }
            throw "File not found: $_"
        })]
    [string]$InputPath,

    # ValidateSet allows only the listed values, and gives Tab completion for them.
    [ValidateSet('Object', 'Text', 'Json', 'Csv')]
    [string]$Format = 'Object',

    [ValidateRange(1, 100)]
    [int]$Count = 1,

    # More than one validation attribute can be used. All of them must pass.
    [ValidatePattern('^[A-Za-z0-9_-]+$')]
    [ValidateLength(1, 32)]
    [string]$Tag = 'default',

    [string]$OutputPath,

    # A [switch] is $false unless it is given. Do not give a switch a default value.
    [switch]$Force,

    [switch]$PassThru,

    [string]$LogPath,

    # $PSScriptRoot is the folder that holds this script. Forward slashes work on every OS.
    [string]$ConfigPath = (Join-Path -Path $PSScriptRoot -ChildPath '../config/settings.json'),

    # The Credential() attribute lets the user give a user name only. PowerShell then asks
    # for the password. [PSCredential]::Empty means "no credential given".
    [System.Management.Automation.PSCredential]
    [System.Management.Automation.Credential()]
    $Credential = [System.Management.Automation.PSCredential]::Empty,

    [ValidateRange(1, 3600)]
    [int]$TimeoutSeconds = 30
)

# A script with begin/process/end blocks runs like a pipeline command:
#   begin    runs one time, before the first pipeline item. Set up here.
#   process  runs one time for each pipeline item (one time when nothing is piped).
#   end      runs one time, after the last item. Write the summary and set the exit code here.
# Functions must be inside a block. This script defines them in begin.

begin {
    # ==== SECTION: Script settings ====
    # StrictMode stops on mistakes such as a variable that was never set, or a property
    # that does not exist. ErrorActionPreference = Stop turns every error into a terminating
    # error, so try/catch sees it.
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    # Windows PowerShell 5.1 can use old TLS versions for web requests. Turn on TLS 1.2.
    # PowerShell 7 does this already. Delete this if the script makes no web requests.
    if ($PSVersionTable.PSVersion.Major -lt 6) {
        [System.Net.ServicePointManager]::SecurityProtocol =
        [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
    }

    # When a test dot-sources this file (. ./src/program.ps1), only the functions are loaded.
    # The work in process and end does not run. InvocationName is '.' for a dot-source.
    $script:IsDotSourced = $MyInvocation.InvocationName -eq '.'

    # One table of exit codes, so every exit uses a name and not a bare number.
    $script:ExitCodes = @{
        Success        = 0
        Unexpected     = 1
        BadInput       = 2
        NotFound       = 3
        PartialFailure = 4
    }

    # A List grows in place. "$array += $item" copies the whole array every time.
    $script:Results = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $script:FailedCount = 0
    $script:Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $script:LogFile = $null

    # ==== SECTION: Logging (optional) ====
    # Each PowerShell stream has a job. Use the stream, not Write-Host:
    #   Write-Output       data. Only results go here.
    #   Write-Verbose      progress detail. Shown with -Verbose.
    #   Write-Debug        developer detail. Shown with -Debug.
    #   Write-Information  status messages. Shown with -InformationAction Continue.
    #   Write-Warning      problems that do not stop the work. Always shown.
    #   Write-Error        a failed item. Goes to the error stream (stderr).
    # When another program reads the output (pwsh -File ... > out.json), only data must
    # reach stdout, so status messages stay off by default.
    function Write-ProgramLog {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory = $true, Position = 0)]
            [string]$Message,

            [ValidateSet('Debug', 'Verbose', 'Info', 'Warning', 'Error')]
            [string]$Level = 'Info'
        )
        # ISO 8601 time with offset. It sorts correctly and has no time zone guesswork.
        $line = '{0} [{1}] {2}' -f (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz'), $Level.ToUpper(), $Message
        switch ($Level) {
            'Debug' { Write-Debug -Message $line }
            'Verbose' { Write-Verbose -Message $line }
            'Info' { Write-Information -MessageData $line -Tags 'program' }
            'Warning' { Write-Warning -Message $line }
            # -ErrorAction Continue: report the error but do not stop the script,
            # even though $ErrorActionPreference is Stop.
            'Error' { Write-Error -Message $line -ErrorAction Continue }
        }
        if ($script:LogFile) {
            # UTF8 in 5.1 writes a BOM. Both PowerShell versions read the file correctly.
            Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 -WhatIf:$false
        }
    }

    # ==== SECTION: Settings and secrets (optional) ====
    # Settings that are not secret go in config/settings.json (tracked by git).
    # Secrets go in .env (git-ignored). Copy .env.example to .env and fill it in.
    function Get-Setting {
        [CmdletBinding()]
        [OutputType([pscustomobject])]
        param([string]$Path)

        # Built-in defaults. A key in the JSON file replaces the default with the same name.
        $setting = [pscustomobject]@{
            Greeting          = 'Hello'
            RetryCount        = 3
            RetryDelaySeconds = 1
        }
        if ($Path -and (Test-Path -LiteralPath $Path -PathType Leaf)) {
            $fromFile = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
            foreach ($property in $fromFile.PSObject.Properties) {
                $setting | Add-Member -NotePropertyName $property.Name -NotePropertyValue $property.Value -Force
            }
        }
        return $setting
    }

    # Reads KEY=VALUE lines into environment variables for this process only.
    # Then use the value as $env:KEY. Lines that start with # are comments.
    function Import-DotEnv {
        [CmdletBinding()]
        param([string]$Path)

        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
        foreach ($line in Get-Content -LiteralPath $Path) {
            $trimmed = $line.Trim()
            if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
            $key, $value = $trimmed -split '=', 2
            if ($null -eq $value) { continue }
            # Remove one pair of quotes around the value: KEY="a b" -> a b
            $value = $value.Trim() -replace '^(["''])(.*)\1$', '$2'
            [System.Environment]::SetEnvironmentVariable($key.Trim(), $value, 'Process')
        }
    }

    # ==== SECTION: Platform checks (optional) ====
    # $IsWindows exists only in PowerShell 6+. This test works in 5.1 too.
    function Test-IsWindowsPlatform {
        [CmdletBinding()]
        [OutputType([bool])]
        param()
        return [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
    }

    function Test-IsAdministrator {
        [CmdletBinding()]
        [OutputType([bool])]
        param()
        if (Test-IsWindowsPlatform) {
            $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
            $principal = New-Object -TypeName System.Security.Principal.WindowsPrincipal -ArgumentList $identity
            return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
        }
        return [System.Environment]::UserName -eq 'root'
    }

    # ==== SECTION: Retries (optional) ====
    # Runs a script block. When it throws, waits and tries again, up to MaxAttempts
    # times or until TimeoutSeconds have passed. Use it for network calls and locked files,
    # not for errors that will happen again (bad input, access denied).
    function Invoke-WithRetry {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory = $true)]
            [scriptblock]$ScriptBlock,

            [ValidateRange(1, 20)]
            [int]$MaxAttempts = 3,

            [ValidateRange(0, 300)]
            [int]$DelaySeconds = 1,

            [ValidateRange(1, 3600)]
            [int]$TimeoutSeconds = 30
        )
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        for ($attempt = 1; ; $attempt++) {
            try {
                return & $ScriptBlock
            }
            catch [System.ArgumentException] {
                # Bad input fails the same way every time. Do not retry it.
                throw
            }
            catch {
                $outOfTime = $clock.Elapsed.TotalSeconds + $DelaySeconds -ge $TimeoutSeconds
                if ($attempt -ge $MaxAttempts -or $outOfTime) {
                    # "throw" with no argument in a catch block throws the same error again.
                    throw
                }
                Write-ProgramLog -Level Verbose -Message ("Attempt {0} failed: {1}. Retry in {2} s." -f $attempt, $_.Exception.Message, $DelaySeconds)
                Start-Sleep -Seconds $DelaySeconds
            }
        }
    }

    # ==== SECTION: The work ====
    # Replace this function with the real work. Return objects, not formatted text:
    # the caller can then sort, filter, export or format them.
    function ConvertTo-ProgramResult {
        [CmdletBinding()]
        [OutputType([pscustomobject])]
        param(
            [Parameter(Mandatory = $true)]
            [string]$Name,

            [int]$Iteration = 1,

            [string]$Tag = 'default',

            [string]$Greeting = 'Hello',

            [string]$RunAs = [System.Environment]::UserName
        )
        # Check input inside the function too. A function can be called from other code.
        if ($Name -notmatch '^[\w.-]+$') {
            throw [System.ArgumentException]::new("Name '$Name' has characters other than letters, digits, '.', '_' and '-'.")
        }
        # PSTypeName gives the object a type name. A format file (.ps1xml) or a test can use it.
        # [ordered] is not needed: [pscustomobject]@{...} keeps the order as written.
        [pscustomobject]@{
            PSTypeName = 'Program.Result'
            Name       = $Name
            Iteration  = $Iteration
            Tag        = $Tag
            Message    = '{0}, {1}' -f $Greeting, $Name
            RunAs      = $RunAs
            Timestamp  = (Get-Date).ToString('o')
        }
    }

    # ==== SECTION: Output formats (optional) ====
    function Format-ProgramOutput {
        [CmdletBinding()]
        [OutputType([string])]
        param(
            [AllowEmptyCollection()]
            [object[]]$InputObject = @(),

            [ValidateSet('Text', 'Json', 'Csv')]
            [string]$Format = 'Text'
        )
        switch ($Format) {
            'Text' { ($InputObject | Format-Table -AutoSize | Out-String).TrimEnd() }
            # -InputObject with an array always gives a JSON array, also for one item.
            # (A piped single item becomes a JSON object, not an array.)
            'Json' { ConvertTo-Json -InputObject @($InputObject) -Depth 5 }
            # 5.1 adds a "#TYPE" line unless -NoTypeInformation is given. 7 does not.
            'Csv' { $InputObject | ConvertTo-Csv -NoTypeInformation }
        }
    }

    if ($script:IsDotSourced) { return }

    # ==== SECTION: Start-up ====
    # A terminating error here (bad settings file, log folder not writable) ends the script
    # with exit code 1. "exit" in a script ends the script, not the PowerShell session.
    try {
        if ($LogPath) {
            $logFolder = Split-Path -Path $LogPath -Parent
            if ($logFolder -and -not (Test-Path -LiteralPath $logFolder)) {
                New-Item -ItemType Directory -Path $logFolder -Force -WhatIf:$false | Out-Null
            }
            $script:LogFile = $LogPath
        }

        # Splatting: put parameters in a hashtable and pass it with @. Good for long calls.
        $logStart = @{ Level = 'Verbose'; Message = "Start. Parameter set: $($PSCmdlet.ParameterSetName). Given: $($PSBoundParameters.Keys -join ', ')" }
        Write-ProgramLog @logStart
        Write-ProgramLog -Level Verbose -Message ("PowerShell {0} {1}, elevated: {2}" -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition, (Test-IsAdministrator))

        $script:Settings = Get-Setting -Path $ConfigPath
        Import-DotEnv -Path (Join-Path -Path $PSScriptRoot -ChildPath '../.env')

        $script:RunAs = [System.Environment]::UserName
        if ($Credential -ne [System.Management.Automation.PSCredential]::Empty) {
            # Use $Credential with commands that take -Credential. Never write the password.
            $script:RunAs = $Credential.UserName
        }

        if ($OutputPath -and (Test-Path -LiteralPath $OutputPath) -and -not $Force) {
            Write-ProgramLog -Level Error -Message "Output file exists: $OutputPath. Use -Force to replace it."
            exit $script:ExitCodes.BadInput
        }

        if ($PSCmdlet.ParameterSetName -eq 'ByPath') {
            # Read names from the file. In the ByPath set, process runs one time.
            $Name = @(Get-Content -LiteralPath $InputPath |
                    ForEach-Object { $_.Trim() } |
                    Where-Object { $_ -and -not $_.StartsWith('#') })
            if ($Name.Count -eq 0) {
                Write-ProgramLog -Level Error -Message "No names in $InputPath"
                exit $script:ExitCodes.NotFound
            }
        }
    }
    catch {
        Write-ProgramLog -Level Error -Message "Start-up failed: $($_.Exception.Message)"
        exit $script:ExitCodes.Unexpected
    }
}

process {
    if ($script:IsDotSourced) { return }

    # With pipeline input, $Name holds the current item. Without it, $Name holds every value.
    # foreach handles both cases.
    foreach ($item in $Name) {
        for ($iteration = 1; $iteration -le $Count; $iteration++) {
            # One failed item must not stop the others. Catch, count, report, continue.
            try {
                $result = Invoke-WithRetry -MaxAttempts $script:Settings.RetryCount `
                    -DelaySeconds $script:Settings.RetryDelaySeconds -TimeoutSeconds $TimeoutSeconds `
                    -ScriptBlock {
                    ConvertTo-ProgramResult -Name $item -Iteration $iteration -Tag $Tag `
                        -Greeting $script:Settings.Greeting -RunAs $script:RunAs
                }
                $script:Results.Add($result)
                Write-ProgramLog -Level Verbose -Message "Done: $item ($iteration of $Count)"
            }
            catch [System.ArgumentException] {
                # A typed catch handles one kind of error. Put the most specific first.
                $script:FailedCount++
                Write-ProgramLog -Level Error -Message "Bad name: $($_.Exception.Message)"
            }
            catch {
                $script:FailedCount++
                Write-ProgramLog -Level Error -Message "Failed: $item. $($_.Exception.Message)"
            }
        }
    }
}

end {
    if ($script:IsDotSourced) { return }

    # finally runs after try and catch, also when the user presses Ctrl+C.
    # Put clean-up there: close connections, remove temporary files.
    try {
        if ($OutputPath) {
            $fileFormat = $Format
            if ($fileFormat -eq 'Object') { $fileFormat = 'Json' }
            # ShouldProcess returns $false with -WhatIf (and prints "What if: ..."),
            # and asks the user with -Confirm. Put every change behind it.
            if ($PSCmdlet.ShouldProcess($OutputPath, "Write $($script:Results.Count) result(s) as $fileFormat")) {
                $outFolder = Split-Path -Path $OutputPath -Parent
                if ($outFolder -and -not (Test-Path -LiteralPath $outFolder)) {
                    New-Item -ItemType Directory -Path $outFolder -Force | Out-Null
                }
                Format-ProgramOutput -InputObject $script:Results.ToArray() -Format $fileFormat |
                    Set-Content -LiteralPath $OutputPath -Encoding UTF8
            }
            if ($PassThru) { $script:Results.ToArray() }
        }
        elseif ($Format -eq 'Object') {
            $script:Results.ToArray()
        }
        else {
            Format-ProgramOutput -InputObject $script:Results.ToArray() -Format $Format
        }
    }
    catch {
        Write-ProgramLog -Level Error -Message "Output failed: $($_.Exception.Message)"
        exit $script:ExitCodes.Unexpected
    }
    finally {
        $script:Stopwatch.Stop()
        Write-ProgramLog -Level Info -Message ("Finished: {0} result(s), {1} failed, {2:N1} s" -f $script:Results.Count, $script:FailedCount, $script:Stopwatch.Elapsed.TotalSeconds)
    }

    # ==== SECTION: Exit code ====
    # Schedulers, RMM tools and CI read the exit code. Make it mean something.
    if ($script:FailedCount -gt 0) {
        if ($script:Results.Count -eq 0) { exit $script:ExitCodes.Unexpected }
        exit $script:ExitCodes.PartialFailure
    }
    exit $script:ExitCodes.Success
}
