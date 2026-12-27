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
    Auto           = $false
    DryRun         = $false
    NonInteractive = $false
    Verbose        = $false
    LogPath        = ''
    Answers        = @{}
    Assumed        = @()
    Commands       = @()
}

function Initialize-Ui {
    param([switch]$AutoYes, [switch]$Auto, [switch]$DryRun, [switch]$Verbose, [string]$LogPath)
    $script:Ui.AutoYes = [bool]$AutoYes
    # Verbose is the old screen. A first-time installer does not need the card's driver version, the
    # size of every file on a row-by-row table, or every line a child program prints while it works -
    # that is a wall of text at the one moment somebody is trying to read the screen for the first
    # time. All of it is still written to install-log.txt, and -Verbose puts it back on screen.
    $script:Ui.Verbose = [bool]$Verbose
    # Auto is the no-questions path: every answer comes from Select-AutoAnswers in probe.ps1 and is
    # printed WITH its reason, rather than a printed default being quietly taken. It implies AutoYes,
    # because everything downstream that hesitates has to be told not to.
    $script:Ui.Auto    = [bool]$Auto
    if ($script:Ui.Auto) { $script:Ui.AutoYes = $true }
    $script:Ui.DryRun  = [bool]$DryRun
    $script:Ui.NonInteractive = $false
    try { $script:Ui.NonInteractive = [Console]::IsInputRedirected } catch { $script:Ui.NonInteractive = -not [Environment]::UserInteractive }
    $script:Ui.LogPath = $LogPath
    if ($LogPath) {
        $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        try {
            Add-Content -LiteralPath $LogPath -Value "$stamp  install run started (Auto=$([bool]$Auto) AutoYes=$([bool]$AutoYes) DryRun=$([bool]$DryRun) Verbose=$([bool]$Verbose))" -Encoding UTF8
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
    <# A measured fact. Useful while reading over somebody's shoulder, noise on a first run - the
       card and the memory are named again in the plan, where they are next to what they decided. #>
    param([string]$Label, [string]$Value, [string]$Colour = 'White')
    if (-not $script:Ui.Verbose) { return }
    Write-Host ('    ' + $Label.PadRight(16) + $Value) -ForegroundColor $Colour
}

function Write-Decide {
    <# A decision the installer made instead of asking, printed WITH the reason beside it.
       This is the whole difference between -Auto and -Yes: -Yes takes the printed default without
       asking, -Auto decides from what the probe measured and says why. A machine that decides in
       silence cannot be told apart from one that guessed, so the reason is not decoration. #>
    param([string]$Label, [string]$Value, [string]$Why = '')
    Write-Host ('    decided  ' + $Label + ': ' + $Value) -ForegroundColor White
    if ($Why) { Write-Host ('             ' + $Why) -ForegroundColor DarkGray }
    Write-InstallLog ('decided: ' + $Label + ' = ' + $Value + '  (' + $Why + ')')
}

function Write-Assumed {
    <# One line for an answer nobody typed. Under -Auto there was no question to have assumed an
       answer to - the questions were replaced by decisions, each printed by Write-Decide with its
       reason - so nothing is added here beyond the log line. Under -Yes the sentence stays on screen,
       because there a printed default really was taken without asking, and saying so out loud is the
       honest half of that mode. #>
    param([string]$Text)
    if ($script:Ui.Auto) { Write-InstallLog ('no-question answer: ' + $Text); return }
    Write-Say ('(assumed) ' + $Text) 'DarkGray'
}

function Write-HostList {
    <# Select-FromList prints its whole menu before it looks at the mode. Under -Auto nobody is going
       to pick from it, and a list of options with no question attached is how a run starts looking
       like it wants something from you, so the menu is not printed in that mode. #>
    param($Items)
    if ($script:Ui.Auto) { return }
    $i = 0
    foreach ($it in $Items) {
        $i++
        $mark = if ($it.on) { '[x]' } else { '[ ]' }
        $cost = if ($it.gb -and [double]$it.gb -gt 0) { '   ~' + $it.gb + ' GB' } else { '' }
        Write-Host ('      ' + $i.ToString().PadLeft(2) + ' ' + $mark + '  ' + $it.label + $cost) -ForegroundColor White
        if ($it.detail) { Write-Host ('          ' + $it.detail) -ForegroundColor DarkGray }
    }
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
        Write-Assumed ($Question + '  ->  ' + $(if ($Default) { $Default } else { '(blank)' }))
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

function Test-FolderAnswer {
    <# Does this text name a folder, or answer the question instead? On a real first run somebody
       typed "y" at "Folder on C: for the model files" and got a folder named y on the wrong drive,
       then typed "no" at the reuse question and got offered a robocopy from a folder called no. A
       folder has to look like one: a drive, a share, or a separator somewhere in it. #>
    param([string]$Text)
    $t = "$Text".Trim().Trim('"')
    if (-not $t) { return $false }
    if ($t -match '^[A-Za-z]:[\\/]') { return $true }
    if ($t -match '^\\\\[^\\]+\\') { return $true }
    if ($t -match '[\\/]') { return $true }
    return $false
}

function Test-AgreeingAnswer {
    <# Words that mean "yes, the folder you just showed me". #>
    param([string]$Text)
    return ("$Text".Trim().ToLower() -match '^(y|yes|yeah|yep|ok|okay|sure|go)$')
}

function Test-DecliningAnswer {
    <# Words that mean "no, I have nothing to copy from". #>
    param([string]$Text)
    return ("$Text".Trim().ToLower() -match '^(n|no|none|nope|nah|nothing|na)$')
}

function Get-DriveLetterAnswer {
    <# "D" or "D:" typed at a folder question means that drive, not a folder called D. Returns the
       letter when it is one of the drives on the screen, otherwise an empty string. #>
    param([string]$Text, [array]$Letters)
    $t = "$Text".Trim().Trim('"').TrimEnd('\').TrimEnd(':').ToUpper()
    if ($t.Length -ne 1 -or $t -notmatch '^[A-Z]$') { return '' }
    foreach ($l in @($Letters)) {
        $one = ("$l").Trim().TrimEnd('\').TrimEnd(':').ToUpper()
        if ($one -eq $t) { return $t }
    }
    return ''
}

function Read-Folder {
    <# A folder asked the way a person actually answers it. Enter, or a yes-word, takes the folder
       shown in the brackets; a drive letter off the list on screen means that drive with the same
       shape of folder under it; a real path is used exactly as typed. A bare word is never turned
       into a path - it is explained and asked for again, and after a third try the shown folder is
       taken rather than inventing somewhere to put sixty gigabytes. #>
    param([string]$Question, [string]$Default = '', [string]$Key = '', [array]$Letters = @())
    if ($Key -and $script:Ui.Answers.ContainsKey($Key)) { return $script:Ui.Answers[$Key] }
    $answer = $Default
    if ($script:Ui.AutoYes) {
        Write-Assumed ($Question + '  ->  ' + $(if ($Default) { $Default } else { '(blank)' }))
        $script:Ui.Assumed += $Question
    } elseif ($script:Ui.NonInteractive) {
        Test-Interactive | Out-Null
    } else {
        $suffix = if ($Default) { "  [$Default]" } else { '' }
        for ($try = 1; $try -le 3; $try++) {
            $typed = "$((Read-Host ($Question + $suffix)))".Trim()
            if ($typed -eq '') { $answer = $Default; break }
            if (Test-AgreeingAnswer $typed) {
                Write-Say ('that folder then: ' + $Default) 'DarkGray'
                $answer = $Default; break
            }
            $letter = Get-DriveLetterAnswer -Text $typed -Letters $Letters
            if ($letter) {
                # Same shape of folder, on the drive they named: G picked -> G:\tela\models.
                $leaf = 'tela\models'
                if ($Default -match '^[A-Za-z]:[\\/](.+)$') { $leaf = $Matches[1].Trim('\') }
                if (-not $leaf) { $leaf = 'tela\models' }
                $answer = $letter + ':\' + $leaf
                Write-Say ('models go here: ' + $answer) 'DarkGray'
                break
            }
            if (Test-FolderAnswer $typed) { $answer = $typed.Trim('"'); break }
            if ($try -ge 3) {
                Write-Say ('I could not read that as a folder, so using ' + $(if ($Default) { $Default } else { 'nothing' })) 'Yellow'
                $answer = $Default; break
            }
            Write-Warn ('"' + $typed + '" is not a folder. Press Enter for ' + $(if ($Default) { $Default } else { 'no folder' }) + ', or type one like  ' + $(if ($Default) { $Default } else { 'D:\tela\models' }) + '.')
        }
    }
    if (-not $answer) { $answer = $Default }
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
        if ($script:Ui.Auto) {
            # Under -Auto there is no question to assume an answer for, and a screen full of
            # "(assumed yes) Do you want to continue?" is exactly the noise this mode exists to
            # remove. The decisions that matter are printed by Write-Decide; a silent NO is the one
            # thing that would read as a bug, so that is still said out loud, and both answers go
            # into install-log.txt, where a run can be read back afterwards.
            if (-not $yes) { Write-Say ('(skipped) ' + $Question) 'DarkGray' }
            Write-InstallLog ('no-question answer: ' + $(if ($yes) { 'yes' } else { 'no' }) + '  (' + $Question + ')')
        } else {
            Write-Say ("(assumed " + $(if ($yes) { 'yes' } else { 'no' }) + ") " + $Question) 'DarkGray'
        }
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
        Write-Assumed ($Question + '  ->  ' + $(if ($Default) { $Default } else { '(blank)' }))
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
    # Under -Auto neither the question nor its menu appears: the answer comes from what the machine
    # measured and is printed by Write-Decide, and a menu with no question attached to it only looks
    # like the run is waiting for somebody who was told there would be no questions.
    if (-not $script:Ui.Auto) {
        Write-Say $Title 'White'
        Write-HostList $Items
    }
    $chosen = @()
    if ($Multi) {
        if ($script:Ui.AutoYes) {
            $chosen = @($Items | Where-Object { $_.on })
            Write-Assumed ($Title + ': the boxes already ticked')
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

function Get-RunLogPath {
    <# Where the output of a command we ran lands. "The output above says why" was not good enough:
       on one real machine the engine's own installer gave up in three seconds, its message scrolled
       past, and the log said nothing beyond an exit code. Live on the screen AND into this file, so
       the reason survives the window. Lives beside install-log.txt, and git-ignored like it. #>
    $dir = ''
    if ($script:Ui.LogPath) { $dir = Split-Path -Parent $script:Ui.LogPath }
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { $dir = $env:TEMP }
    return (Join-Path $dir 'install-run.log')
}

function Write-RunLine {
    <# One line of a child command's output: kept for the last-lines summary and appended to the run
       log either way, and on the screen only under -Verbose. The engine's installer and winget print
       hundreds of lines of banners and progress; an hour of that scrolling past while the only thing
       a person can do is wait is what made the window unreadable. The file has all of it, the screen
       has the one sentence that matters, and if it fails the last six lines are printed. Errors come
       through as error records when the native command's stderr is merged, so stringify. #>
    param([Parameter(ValueFromPipeline = $true)]$Line)
    $text = "$Line"
    if ($script:Ui.Verbose) { Write-Host ('      ' + $text) }
    $script:RunTail = @(@($script:RunTail | Select-Object -Last 24) + $text)
    Add-Content -LiteralPath $script:RunLog -Value $text -Encoding UTF8 -ErrorAction SilentlyContinue
}

function Invoke-PrintedCommand {
    <# Run the line that was printed, in a child PowerShell so what was shown is what ran, and keep
       what it said. Consent is the caller's business; this only runs and reports. #>
    param([string]$Title, [string]$Command, [string]$ScriptFile = '', [string]$Cwd = '')
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $ps)) { $ps = 'powershell.exe' }
    $script:RunTail = @()
    $script:RunLog = Get-RunLogPath
    Write-InstallLog "RUN ($Title): $Command"
    Push-Location
    # winget and curl write ordinary notices to stderr. Under 'Stop' Windows PowerShell reads one
    # of those as a fatal error, so the install would die on a step that actually worked. The exit
    # code is what decides here, so let the noise pass through as noise.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $code = $null
    try {
        if ($Cwd) { Set-Location -LiteralPath $Cwd }
        Add-Content -LiteralPath $script:RunLog -Value ((Get-Date -Format 'HH:mm:ss') + '  RUN ' + $Title + ': ' + $Command) -Encoding UTF8 -ErrorAction SilentlyContinue
        if ($ScriptFile) { & $ps -NoProfile -ExecutionPolicy Bypass -File $ScriptFile 2>&1 | ForEach-Object { Write-RunLine $_ } }
        else { & $ps -NoProfile -ExecutionPolicy Bypass -Command $Command 2>&1 | ForEach-Object { Write-RunLine $_ } }
        $code = $LASTEXITCODE
    } catch {
        $code = 1
        Write-Warn "could not run it: $($_.Exception.Message)"
    } finally {
        $ErrorActionPreference = $prevEap
        Pop-Location
    }
    if ($null -eq $code) { $code = 1 }   # no exit code at all means it never started
    $script:LastRunCode = $code
    if ($code -ne 0) {
        Write-Warn ("that command exited with code " + $code + '.')
        $show = @($script:RunTail | Where-Object { "$_".Trim() } | Select-Object -Last 6)
        if (@($show).Count -gt 0) {
            Write-Say 'the last things it said:' 'Yellow'
            foreach ($l in $show) { Write-Say ('  ' + $l) 'Yellow' }
        } else {
            Write-Say 'it printed nothing at all, which usually means something on this machine ' 'Yellow'
            Write-Say 'blocked it (antivirus, or a network filter) before it could start.' 'Yellow'
        }
        Write-Say ('everything it said is in ' + $script:RunLog) 'DarkGray'
        Write-InstallLog "output of that step: $script:RunLog"
    } else {
        Write-Say 'done.' 'Green'
    }
    Write-InstallLog "exit code $code ($Title)"
    return ($code -eq 0)
}

function Invoke-ConsentedCommand {
    <# Print the exact line, wait for yes, run exactly that line. Declining is not a failure: the
       command is printed again at the end so it can be pasted later. #>
    param([string]$Title, [string]$Command, [string]$Explain = '', [string]$Key = '', [string]$Cwd = '', [string]$ScriptFile = '')
    Write-Host ''
    Write-Say $Title 'White'
    if ($Explain) { Write-Say $Explain 'DarkGray' }
    Write-Host ('      ' + $Command) -ForegroundColor Yellow
    $script:Ui.Commands += @{ title = $Title; command = $Command; run = $false }
    $go = $false
    if ($script:Ui.DryRun) {
        Write-Say '(dry run: shown, not run)' 'DarkGray'
    } elseif ($script:Ui.AutoYes) {
        if ($script:Ui.Auto) {
            # The command above is still printed in full before it runs, and it is still in
            # install-log.txt afterwards. What -Auto drops is the pause, not the record.
            Write-Say '(running it now - the setup decided this so you were not asked)' 'DarkGray'
        } else {
            Write-Say '(assumed yes: this is what -Yes agreed to)' 'DarkGray'
        }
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
    $ok = Invoke-PrintedCommand -Title $Title -Command $Command -ScriptFile $ScriptFile -Cwd $Cwd
    $entry = $script:Ui.Commands[$script:Ui.Commands.Count - 1]
    $entry.run = $true
    $entry.code = $script:LastRunCode
    return $ok
}

if ($MyInvocation.InvocationName -eq '.') { } else {
    Write-Host 'prompts.ps1 is dot-sourced by install.ps1; run install.ps1 instead.'
}
