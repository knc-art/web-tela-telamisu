# ---------------------------------------------------------------------------
#  Telamisu bootstrap - prompt module
#
#  Dot-sourced by install.ps1. Everything the installer says and asks goes through
#  these helpers, so the tone is the same everywhere and -Yes / -DryRun behave the
#  same in every step instead of only the ones somebody remembered to handle.
#
#  House rules:
#    - say what was found BEFORE asking what to do about it.
#    - every question states its default, and Enter takes it.
#    - a command that touches the machine is printed in full first, then asked about.
#    - an answer that gets assumed because -Yes was passed is printed as assumed.
#    - never ask the same thing twice: answers are cached by key.
# ---------------------------------------------------------------------------

$script:Ui = @{
    AutoYes        = $false
    DryRun         = $false
    NonInteractive = $false
    LogPath        = ''
    Answers        = @{}
    Assumed        = @()
    Commands       = @()
}

function Initialize-Ui {
    param([switch]$AutoYes, [switch]$DryRun, [string]$LogPath)
    $script:Ui.AutoYes = [bool]$AutoYes
    $script:Ui.DryRun  = [bool]$DryRun
    $script:Ui.NonInteractive = $false
    try { $script:Ui.NonInteractive = [Console]::IsInputRedirected } catch { $script:Ui.NonInteractive = -not [Environment]::UserInteractive }
    $script:Ui.LogPath = $LogPath
    if ($LogPath) {
        $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        try {
            Add-Content -LiteralPath $LogPath -Value "$stamp  install run started (AutoYes=$([bool]$AutoYes) DryRun=$([bool]$DryRun))" -Encoding UTF8
        } catch { Write-Host ('    (cannot write ' + $LogPath + ' - continuing without a log: ' + $_.Exception.Message + ')') -ForegroundColor Yellow }
    }
}

function Write-InstallLog {
    param([string]$Line)
    if (-not $script:Ui.LogPath) { return }
    # No tokens, no file contents, no environment dumps - decisions and commands only.
    # A write that fails is nearly always somebody else holding the file - an editor, an
    # antivirus scan, the folder being copied somewhere - so try once more a moment later.
    # And when we do give up, say it on screen: a log that stopped writing in silence is
    # worse than one that admits it, because the whole point of it is the line you paste
    # when something needs doing by hand.
    for ($try = 1; $try -le 2; $try++) {
        try {
            Add-Content -LiteralPath $script:Ui.LogPath -Value ((Get-Date -Format 'HH:mm:ss') + '  ' + $Line) -Encoding UTF8
            return
        } catch {
            if ($try -eq 1) { Start-Sleep -Milliseconds 250; continue }
            $script:Ui.LogPath = ''
            Write-Host ('    (install-log.txt could not be written, so nothing further is being logged: ' + $_.Exception.Message + ')') -ForegroundColor Yellow
        }
    }
}

function Write-Step {
    param([int]$Number, [string]$Title)
    Write-Host ''
    Write-Host ("[" + $Number + "]  " + $Title) -ForegroundColor Cyan
    Write-Host (('-' * [Math]::Min(76, [Math]::Max(12, $Title.Length + 6)))) -ForegroundColor DarkGray
    Write-InstallLog "step $Number - $Title"
}

function Write-Say {
    param([string]$Text, [string]$Colour = 'Gray')
    Write-Host ("    " + $Text) -ForegroundColor $Colour
}

function Write-Fact {
    param([string]$Label, [string]$Value, [string]$Colour = 'White')
    Write-Host ('    ' + $Label.PadRight(16) + $Value) -ForegroundColor $Colour
}

function Write-Warn {
    param([string]$Text)
    Write-Say ("! " + $Text) 'Yellow'
}

function Stop-Install {
    <# Never a stack trace. Name the step, name the reason, point at the manual guide. #>
    param([string]$Step, [string]$Reason, [string]$HelpSection)
    Write-Host ''
    Write-Host ("Stopped at: " + $Step) -ForegroundColor Red
    Write-Host ("Why:        " + $Reason) -ForegroundColor Red
    Write-Host ''
    Write-Host 'Nothing was downloaded or changed by that step.'
    if ($HelpSection) {
        Write-Host ("The manual guide covers it: docs\INSTALL.md, section """ + $HelpSection + """.")
    }
    Write-Host 'Run install.bat again when you want to try it - it re-reads the machine from scratch.'
    Write-InstallLog "STOPPED at $Step : $Reason"
    exit 1
}

function Test-Interactive {
    if (-not $script:Ui.NonInteractive) { return $true }
    if ($script:Ui.AutoYes) { return $true }
    Stop-Install 'asking for answers' `
        'stdin is redirected, so nobody can type, and -Yes was not given.' `
        'The short version'
    return $false
}

function Read-Answer {
    <# Free-text question with a default. Cached by $Key so -Repair can reuse step 3. #>
    param([string]$Question, [string]$Default = '', [string]$Key = '')
    if ($Key -and $script:Ui.Answers.ContainsKey($Key)) { return $script:Ui.Answers[$Key] }
    $answer = $Default
    if ($script:Ui.AutoYes) {
        Write-Say ("(assumed) " + $Question + '  ->  ' + $(if ($Default) { $Default } else { '(blank)' })) 'DarkGray'
        $script:Ui.Assumed += $Question
    } elseif ($script:Ui.NonInteractive) {
        Test-Interactive | Out-Null
    } else {
        $suffix = if ($Default) { "  [$Default]" } else { '' }
        $typed = Read-Host ($Question + $suffix)
        if ($typed -ne '') { $answer = $typed }
    }
    if ($Key) { $script:Ui.Answers[$Key] = $answer }
    return $answer
}

function Test-Yes {
    <# The one yes/no. Default is NO for anything that writes to the machine.
       -OnAutoYes is for informational gates ("Continue?"): a person typing means no
       until they say yes, but -Yes on a command line means they already agreed. #>
    param([string]$Question, [bool]$Default = $false, [string]$Key = '', [switch]$OnAutoYes)
    if ($Key -and $script:Ui.Answers.ContainsKey($Key)) { return [bool]($script:Ui.Answers[$Key] -eq 'true') }
    $hint = if ($Default) { 'Y/n' } else { 'y/N' }
    if ($script:Ui.AutoYes) {
        $yes = $Default
        if ($OnAutoYes) { $yes = $true }
        Write-Say ("(assumed " + $(if ($yes) { 'yes' } else { 'no' }) + ") " + $Question) 'DarkGray'
        $script:Ui.Assumed += $Question
    } elseif ($script:Ui.NonInteractive) {
        Test-Interactive | Out-Null
        $yes = $Default
    } else {
        $typed = Read-Host ($Question + '  [' + $hint + ']')
        if ([string]::IsNullOrWhiteSpace($typed)) { $yes = $Default }
        else { $yes = ($typed.Trim().ToLower() -match '^(y|yes)$') }
    }
    if ($Key) { $script:Ui.Answers[$Key] = $(if ($yes) { 'true' } else { 'false' }) }
    return [bool]$yes
}

function Read-Choice {
    <# A question whose answers are more than yes/no - the single Start gate also takes "e".
       Same house rules as Read-Answer: the default is shown, Enter takes it, a redirected stdin
       is refused rather than guessed at, and nothing is cached unless you ask for a key (the
       Start gate must not be cached: pressing e and getting the plan again has to ask afresh). #>
    param([string]$Question, [string]$Default = '', [string]$Key = '')
    if ($Key -and $script:Ui.Answers.ContainsKey($Key)) { return $script:Ui.Answers[$Key] }
    $answer = $Default
    if ($script:Ui.AutoYes) {
        Write-Say ("(assumed) " + $Question + '  ->  ' + $(if ($Default) { $Default } else { '(blank)' })) 'DarkGray'
        $script:Ui.Assumed += $Question
    } elseif ($script:Ui.NonInteractive) {
        Test-Interactive | Out-Null
    } else {
        $typed = Read-Host ('    ' + $Question)
        if ([string]::IsNullOrWhiteSpace($typed)) { $answer = $Default } else { $answer = $typed.Trim().ToLower() }
    }
    if ($Key) { $script:Ui.Answers[$Key] = $answer }
    return $answer
}

function Select-FromList {
    <# Pick one, or pick many. Returns the chosen objects.
       Items are @{ id; label; detail; gb; on } - gb and on drive the default set. #>
    param([string]$Title, [array]$Items, [switch]$Multi, [string]$Key = '')
    if ($Key -and $script:Ui.Answers.ContainsKey($Key)) {
        $ids = @($script:Ui.Answers[$Key] -split ',' | Where-Object { $_ })
        return @($Items | Where-Object { $ids -contains $_.id })
    }
    Write-Say $Title 'White'
    $i = 0
    foreach ($it in $Items) {
        $i++
        $mark = if ($it.on) { '[x]' } else { '[ ]' }
        $cost = if ($it.gb -and [double]$it.gb -gt 0) { '   ~' + $it.gb + ' GB' } else { '' }
        Write-Host ("      " + $i.ToString().PadLeft(2) + ' ' + $mark + '  ' + $it.label + $cost) -ForegroundColor White
        if ($it.detail) { Write-Host ('          ' + $it.detail) -ForegroundColor DarkGray }
    }
    $chosen = @()
    if ($Multi) {
        if ($script:Ui.AutoYes) {
            $chosen = @($Items | Where-Object { $_.on })
            Write-Say '(assumed: the boxes already ticked)' 'DarkGray'
            $script:Ui.Assumed += $Title
        } elseif ($script:Ui.NonInteractive) {
            Test-Interactive | Out-Null
            $chosen = @($Items | Where-Object { $_.on })
        } else {
            $typed = Read-Host '    numbers to change, or Enter to keep the ticked ones'
            if (-not [string]::IsNullOrWhiteSpace($typed)) {
                $list = $typed.Trim().ToLower()
                if ($list -eq 'a' -or $list -eq 'all') { $chosen = @($Items) }
                elseif ($list -eq 'n' -or $list -eq 'none') { $chosen = @() }
                else {
                    $n = @($list -split '[, ]+' | Where-Object { $_ } | ForEach-Object { [int]$_ })
                    $chosen = @()
                    foreach ($x in $n) { if ($x -ge 1 -and $x -le $Items.Count) { $chosen += $Items[$x - 1] } }
                }
            } else { $chosen = @($Items | Where-Object { $_.on }) }
        }
    } else {
        if ($script:Ui.AutoYes) {
            $chosen = @($Items | Where-Object { $_.on } | Select-Object -First 1)
            $script:Ui.Assumed += $Title
        } elseif ($script:Ui.NonInteractive) {
            Test-Interactive | Out-Null
            $chosen = @($Items | Where-Object { $_.on } | Select-Object -First 1)
        } else {
            $typed = Read-Host '    number'
            $n = 0
            if ([int]::TryParse("$typed", [ref]$n) -and $n -ge 1 -and $n -le $Items.Count) {
                $chosen = @($Items[$n - 1])
            } else { $chosen = @($Items | Where-Object { $_.on } | Select-Object -First 1) }
        }
    }
    if ($Key) { $script:Ui.Answers[$Key] = (@($chosen | ForEach-Object { $_.id }) -join ',') }
    return $chosen
}

function Invoke-ConsentedCommand {
    <# Print the exact line, wait for yes, run exactly that line in a child
       PowerShell so what was shown is what ran. Declining is not a failure: the
       command is printed again at the end so it can be pasted later. #>
    param([string]$Title, [string]$Command, [string]$Explain = '', [string]$Key = '', [string]$Cwd = '')
    Write-Host ''
    Write-Say $Title 'White'
    if ($Explain) { Write-Say $Explain 'DarkGray' }
    Write-Host ('      ' + $Command) -ForegroundColor Yellow
    $script:Ui.Commands += @{ title = $Title; command = $Command; run = $false }
    $go = $false
    if ($script:Ui.DryRun) {
        Write-Say '(dry run: shown, not run)' 'DarkGray'
    } elseif ($script:Ui.AutoYes) {
        Write-Say '(assumed yes: this is what -Yes agreed to)' 'DarkGray'
        $go = $true
        $script:Ui.Assumed += $Title
    } else {
        $go = Test-Yes 'Run that now?' $false $Key
    }
    if (-not $go) {
        # The log is the record of what was decided, and the sentence below promises the line can be
        # found there later - so a declined command has to be written down too, not only a run one.
        Write-InstallLog "DECLINED ($Title): $Command"
        if (-not $script:Ui.DryRun) {
            Write-Say 'Skipped. The line above is also in install-log.txt to paste later.' 'DarkGray'
        }
        return $false
    }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $ps)) { $ps = 'powershell.exe' }
    Write-InstallLog "RUN ($Title): $Command"
    Push-Location
    # winget and curl write ordinary notices to stderr. Under 'Stop' Windows PowerShell reads one
    # of those as a fatal error, so the install would die on a step that actually worked. The exit
    # code is what decides here, so let the noise pass through as noise.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($Cwd) { Set-Location -LiteralPath $Cwd }
        & $ps -NoProfile -ExecutionPolicy Bypass -Command $Command
        $code = $LASTEXITCODE
    } catch {
        $code = 1
        Write-Warn "could not run it: $($_.Exception.Message)"
    } finally {
        $ErrorActionPreference = $prevEap
        Pop-Location
    }
    if ($null -eq $code) { $code = 1 }   # no exit code at all means it never started
    $entry = $script:Ui.Commands[$script:Ui.Commands.Count - 1]
    $entry.run = $true
    $entry.code = $code
    if ($code -ne 0) {
        Write-Warn "that command exited with code $code - the output above says why."
    } else {
        Write-Say 'done.' 'Green'
    }
    Write-InstallLog "exit code $code ($Title)"
    return ($code -eq 0)
}

if ($MyInvocation.InvocationName -eq '.') { } else {
    Write-Host 'prompts.ps1 is dot-sourced by install.ps1; run install.ps1 instead.'
}
