$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
. (Join-Path $Repo 'install\prompts.ps1')
. (Join-Path $Repo 'install\verify.ps1')

<#
    The one path in this installer that can destroy something a person made.

    `-Uninstall` promises two things: it lists only what this installer wrote, and it deletes nothing
    without a typed `y`. Both halves are testable without a card, an engine or a download, which is
    fortunate, because the cost of getting this wrong is somebody's finished work rather than a bad
    line on a screen. So every scene here is a fake repo and a fake drive under a throwaway folder:
    a `profile.txt`, a `tela-home.txt`, a log, and a spill folder holding a file that stands in for
    something the engine made. The keyboard is replaced, so a scripted `y` or `n` answers exactly
    where a person would have typed.

    Nothing here deletes anything outside that folder, and nothing is fetched.
#>

$scratch = if ($env:TELA_SELFTEST_TMP) { $env:TELA_SELFTEST_TMP } else { $env:TEMP }
if (-not (Test-Path -LiteralPath $scratch)) { New-Item -ItemType Directory -Path $scratch -Force | Out-Null }
$root = Join-Path $scratch 'tela_selftest_uninstall'
if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
New-Item -ItemType Directory -Path $root -Force | Out-Null

$script:Printed = @()
function Write-Host {
    param([Parameter(Position = 0, ValueFromRemainingArguments = $true)]$Object, [object]$ForegroundColor)
    $script:Printed += ($Object | Out-String)
}
$script:Answers = New-Object System.Collections.Queue
function Read-Host {
    param([Parameter(Position = 0)][string]$Prompt = '')
    if ($script:Answers.Count -gt 0) { return $script:Answers.Dequeue() }
    return ''
}
function T { param([string]$s) [Console]::WriteLine($s) }

$fails  = 0
$checks = 0
function Check {
    param([string]$name, [bool]$ok)
    $script:checks++
    if ($ok) { T ('  PASS  ' + $name) } else { T ('  FAIL  ' + $name); $script:fails++ }
}

# A machine as this installer would leave it: three small files, and a folder the engine made.
function New-Scene {
    param([string]$name)
    $base  = Join-Path $root $name
    $repo  = Join-Path $base 'repo'
    $model = Join-Path $base 'models'
    $spill = Join-Path $base 'tela-spill'
    New-Item -ItemType Directory -Path (Join-Path $repo 'hub') -Force | Out-Null
    New-Item -ItemType Directory -Path $model -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $repo 'hub\profile.txt'), "dedicated$([char]10)w4a8$([char]10)")
    [System.IO.File]::WriteAllText((Join-Path $repo 'tela-home.txt'), 'X:\engine' + [char]10)
    Initialize-Ui -LogPath (Join-Path $repo 'install-log.txt')
    $script:Ui.NonInteractive = $false
    $script:Ui.AutoYes = $false
    New-Item -ItemType Directory -Path $spill -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $spill 'something-the-engine-left.mp4'), 'not ours' + [char]10)
    return @{ repo = $repo; models = $model; spill = $spill; profile = (Join-Path $repo 'hub\profile.txt'); home = (Join-Path $repo 'tela-home.txt'); log = (Join-Path $repo 'install-log.txt') }
}
function Run-Uninstall($s, [string[]]$answers) {
    $script:Printed = @()
    $script:Answers = New-Object System.Collections.Queue
    foreach ($a in $answers) { $script:Answers.Enqueue($a) }
    # A run of the installer remembers what was answered so -Yes and a replay stay consistent; a
    # scene here is a fresh run, so the remembered answers start empty.
    $script:Ui.Answers.Clear()
    Remove-InstallerFootprint -RepoRoot $s.repo -ModelsDir $s.models -SpillDir $s.spill
    return ($script:Printed -join "`n")
}

# 1. Nothing typed, nothing gone.
$s = New-Scene 'decline'
$seen = Run-Uninstall $s @('n')
Check 'answering no deletes the profile nothing' (Test-Path -LiteralPath $s.profile)
Check 'answering no leaves the engine home alone' (Test-Path -LiteralPath $s.home)
Check 'and says so in plain words' ($seen -match 'Left everything alone')

# 2. Confirming removes this installer's two files and no folder.
$s2 = New-Scene 'confirm'
$seen2 = Run-Uninstall $s2 @('y')
Check 'yes removes the profile this installer wrote' (-not (Test-Path -LiteralPath $s2.profile))
Check 'yes removes the engine home it wrote' (-not (Test-Path -LiteralPath $s2.home))
Check 'the log survives, so there is a record of the uninstall' (Test-Path -LiteralPath $s2.log)
Check 'the log says which two files went' ((Get-Content -LiteralPath $s2.log -Raw) -match 'deleted .*profile\.txt' -and (Get-Content -LiteralPath $s2.log -Raw) -match 'deleted .*tela-home\.txt')
Check 'the log never claims it deleted the spill folder' (-not ((Get-Content -LiteralPath $s2.log -Raw) -match 'deleted .*tela-spill'))

# 3. The folder the engine made is not ours to take.
Check 'the spill folder is still there after a yes' (Test-Path -LiteralPath $s2.spill)
Check 'with what was in it' (Test-Path -LiteralPath (Join-Path $s2.spill 'something-the-engine-left.mp4'))
Check 'it is named out loud as not ours' ($seen2 -match 'the engine made that folder')
Check 'and listed as a folder nobody here deletes' ($seen2 -match 'Listed, never deleted')
Check 'the model files are listed with a size, not removed' ($seen2 -match '\(0 files, 0 GB\)')

# 4. A file that will not delete is reported as still there, not as deleted.
$s3 = New-Scene 'locked'
$hold = [System.IO.File]::Open($s3.home, 'Open', 'ReadWrite', 'None')
try {
    $seen3 = Run-Uninstall $s3 @('y')
    Check 'a file something is holding is still on disk' (Test-Path -LiteralPath $s3.home)
    Check 'the screen says it is still there' ($seen3 -match 'still there')
    Check 'and the log records that it could not be deleted' ((Get-Content -LiteralPath $s3.log -Raw) -match 'could not delete')
    Check 'the other file still went' (-not (Test-Path -LiteralPath $s3.profile))
} finally { $hold.Dispose() }

# 5. The shape of the code, as a guard against this regressing.
$src = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes((Join-Path $Repo 'install\verify.ps1')))
$fn  = $src.Substring($src.IndexOf('function Remove-InstallerFootprint'))
Check 'the uninstall path contains no recursive delete at all' ($fn -notmatch '-Recurse')
Check 'and it deletes by file, never by folder' ($fn -notmatch 'PathType Container')

Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
T ''
if ($fails -eq 0) { T ('UNINSTALL: all ' + $checks + ' checks passed'); exit 0 }
T ('UNINSTALL: ' + $fails + ' of ' + $checks + ' checks FAILED')
exit 1
