$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
. (Join-Path $Repo 'install\prompts.ps1')
. (Join-Path $Repo 'install\probe.ps1')

# The profile is the one answer the installer leaves behind: line 1 of hub\profile.txt, read by
# hub\telamisu-server.ps1 at every start-up. Three things can go wrong and all three were silent.
# (1) The card -> budget table could drift from docs/BOOTSTRAP.md. (2) -Profile on the command line
# was a free string, so -Profile ultra was written to profile.txt and then ignored quietly in favour
# of 'dedicated'. (3) The installer and the launcher could each hold their own list of the names.
# So this file runs the table against cards that are typed rather than measured, and reads the
# launcher's own source to check the two lists still name the same three budgets.
$script:Printed = @()
function Write-Host {
    param([Parameter(Position = 0, ValueFromRemainingArguments = $true)]$Object, [object]$ForegroundColor)
    $script:Printed += ($Object | Out-String)
}
function T { param([string]$s) [Console]::WriteLine($s) }
$TempLog = Join-Path $env:TEMP 'tela_profile_log.txt'
Remove-Item -LiteralPath $TempLog -Force -ErrorAction SilentlyContinue
Initialize-Ui -LogPath $TempLog
$script:Ui.NonInteractive = $true
$script:Ui.DryRun = $true

$fails  = 0
$checks = 0
function Check($name, $cond, $got) {
    $script:checks++
    if ($cond) { T ('PASS  ' + $name) }
    else { $script:fails++; T ('FAIL  ' + $name + '   got: ' + $got) }
}
function PrintedText { ($script:Printed -join "`n") }
function Clear-Printed { $script:Printed = @() }
function M($vram, $ram) { @{ vram_gb = [double]$vram; ram = @{ total_gb = [double]$ram } } }
function Pick($vram, $ram) { Select-InstallProfile -Machine (M $vram $ram) -Catalog $cat }
function Quoted([string]$s) { @([regex]::Matches($s, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value }) }
function SameSet($a, $b) {
    return (@(Compare-Object @($a | Sort-Object) @($b | Sort-Object)).Count -eq 0)
}
function RunInstaller($argv) {
    # The same idiom run.ps1 uses: merge stderr, read it as text, judge only the exit code.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $o = @(& powershell -NoProfile -ExecutionPolicy Bypass -File $Inst @argv 2>&1 | ForEach-Object { $_.ToString() })
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    return @{ code = $code; text = ($o -join "`n") }
}

$cat = Read-InstallCatalog
$Inst = Join-Path $Repo 'install.ps1'
$LogExisted = Test-Path -LiteralPath (Join-Path $Repo 'install-log.txt')
$ProfileExisted = Test-Path -LiteralPath (Join-Path $Repo 'hub\profile.txt')

T ''
T '== which budgets the card gets =='
$floor = [double]$cat.profile_floor_vram_gb
Check 'the catalog names the floor the engine starts at' ($floor -gt 0) $floor
$r = Pick 4 32
Check 'a card under the floor is a stop sign, not a budget' ($r.profile -eq 'too_small') $r.profile
Check 'the stop sign names both numbers it compared' ($r.why -like ('*' + $floor + '*') -and $r.why -like '*4 GB*') $r.why
Check 'and the launcher has no budget by that name' (-not (Test-KnownProfileName 'too_small')) 'too_small is accepted'
Check 'a card exactly at the floor gets the smallest budgets' ((Pick 6 32).profile -eq 'small') (Pick 6 32).profile
Check 'a 10 GB card is still on the smallest budgets' ((Pick 10 32).profile -eq 'small') (Pick 10 32).profile
Check 'just over 10 GB is a mid card' ((Pick 12 32).profile -eq 'lite') (Pick 12 32).profile
Check 'a 24 GB card with 32 GB of RAM is a shared box' ((Pick 24 32).profile -eq 'lite') (Pick 24 32).profile
Check 'a big card without enough RAM is a shared box too' ((Pick 48 32).profile -eq 'lite') (Pick 48 32).profile
Check 'a big card with roomy RAM gets the dedicated budgets' ((Pick 48 64).profile -eq 'dedicated') (Pick 48 64).profile
$forced = Select-InstallProfile -Machine (M 48 64) -Catalog $cat -ForceSmall
Check 'the small-budget switch brings a 48 GB card down on purpose' ($forced.profile -eq 'small') $forced.profile
Check 'and it says how big the card was' ($forced.why -like '*48 GB*') $forced.why
$seen = @()
foreach ($v in @(6, 8, 10, 12, 16, 24, 25, 48)) {
    foreach ($g in @(16, 64)) {
        $p = (Pick $v $g).profile
        if ($p -ne 'too_small') { $seen += $p }
    }
}
$bad_names = @($seen | Where-Object { -not (Test-KnownProfileName $_) })
Check 'every budget this table can hand on is one the launcher knows' (@($bad_names).Count -eq 0) ($bad_names -join ', ')
Check 'the table only ever offers the three budgets it should' (
    (SameSet @($seen | Select-Object -Unique) @('small', 'lite', 'dedicated'))) (($seen | Select-Object -Unique) -join ', ')

T ''
T '== what -Profile on the command line may say =='
Check 'an empty answer means let the card decide' ((Resolve-ProfileAnswer -Raw '').name -eq 'auto') (Resolve-ProfileAnswer -Raw '').name
Check 'auto means the same and is accepted' ((Resolve-ProfileAnswer -Raw 'auto').ok) 'auto refused'
Check 'AUTO is the same answer' ((Resolve-ProfileAnswer -Raw 'AUTO').name -eq 'auto') (Resolve-ProfileAnswer -Raw 'AUTO').name
Check 'a named budget is honoured' ((Resolve-ProfileAnswer -Raw 'lite').ok -and (Resolve-ProfileAnswer -Raw 'lite').name -eq 'lite') (Resolve-ProfileAnswer -Raw 'lite').name
Check 'and typed in capitals, it is written down in lower case' ((Resolve-ProfileAnswer -Raw '  LITE ').name -eq 'lite') (Resolve-ProfileAnswer -Raw '  LITE ').name
Check 'the reason for a named budget says who chose it' ((Resolve-ProfileAnswer -Raw 'small').why -like '*you named it*') (Resolve-ProfileAnswer -Raw 'small').why
foreach ($n in Get-KnownProfileName) {
    Check ('the launcher''s own name ' + $n + ' is accepted') (Resolve-ProfileAnswer -Raw $n).ok 'refused'
}
$nope = Resolve-ProfileAnswer -Raw 'ultra'
Check 'a budget nobody has heard of is refused' (-not $nope.ok) 'accepted'
Check 'and the refusal repeats the word that was typed' ($nope.why -like '*ultra*') $nope.why
Check 'the stop sign is not something you can force with -Profile' (-not (Resolve-ProfileAnswer -Raw 'too_small').ok) 'accepted'
$instSrc = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($Inst))
$guardAt = $instSrc.IndexOf('Resolve-ProfileAnswer -Raw $Profile')
$verifyAt = $instSrc.IndexOf('mode: verify')
Check 'install.ps1 asks before it looks at the machine' ($guardAt -ge 0 -and $verifyAt -ge 0 -and $guardAt -lt $verifyAt) ('guard ' + $guardAt + ' verify ' + $verifyAt)
Check 'and the name it writes is the checked one' ($instSrc -like '*$Profile = $ProfileAnswer.name*') 'the written name is not the checked one'
Check 'the guard does not simply lowercase and hope' ($instSrc -notmatch '\$Profile\s*=\s*\(\(\[string\]\$Profile\)') 'install.ps1 re-decides the name itself'

T ''
T '== the installer and the launcher agree on the names =='
$srvSrc = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes((Join-Path $Repo 'hub\telamisu-server.ps1')))
$m = [regex]::Match($srvSrc, '\$script:ProfileNames\s*=\s*@\(([^)]*)\)')
Check 'the launcher keeps its list of budgets in one line' ($m.Success) 'no $script:ProfileNames line'
$sideNames = @(Quoted $m.Groups[1].Value)
Check 'the installer offers exactly those budgets' (SameSet (Get-KnownProfileName) $sideNames) ('installer: ' + ((Get-KnownProfileName) -join ',') + '  launcher: ' + ($sideNames -join ','))
$ditLine = [string]@((($instSrc -split "`n") | Where-Object { $_ -like '*$DitLine =*' } | Select-Object -First 1))
$dm = [regex]::Match($ditLine, "\`$DitLine\s*=\s*'([^']+)'")
Check 'the second line the installer writes is always int8' ($dm.Success -and $dm.Groups[1].Value -eq 'int8') ('line: ' + $ditLine.Trim())
# The launcher still parses line 2 (an old file must not upset it) and notes a w4a8 hint, but the
# choice itself is locked: Get-EngineDitChoice returns the int8 pair whatever line 2 says.
Check 'the launcher keeps parsing line 2 so old files stay readable' ($srvSrc -like "*@('w4a8', 'int8')*") 'no line-2 parsing left in the launcher'
Check 'the locked choice is the only video boot format' ($srvSrc -like "*quant      = 'dit=int8'*" -and $srvSrc -notlike "*'dit=w4a8'*" -or $srvSrc -like '*retired*') 'no lock marker in the launcher'
foreach ($n in Get-KnownProfileName) {
    $p = $cat.profiles.$n
    Check ($n + ' has a plain-English line to show the person') (([string]$p.blurb).Length -gt 8) ([string]$p.blurb)
    Check ($n + ' states the RAM its budgets need') ([double]$p.needs_ram_gb -gt 0) ([string]$p.needs_ram_gb)
    Check ($n + ' has a video model to default to') (@('light', 'heavy') -contains [string]$cat.video_model.default_for.$n) ([string]$cat.video_model.default_for.$n)
}
$catNames = @($cat.profiles.PSObject.Properties.Name)
Check 'the catalog holds no budget the launcher cannot boot' (
    (@($catNames | Where-Object { -not (Test-KnownProfileName $_) }).Count -eq 0)) ($catNames -join ', ')

T ''
T '== a made-up budget, run for real =='
Clear-Printed
$bad = RunInstaller @('-Profile', 'banana')
Check 'the installer stops instead of writing it down' ($bad.code -eq 1) ('exit ' + $bad.code)
Check 'and says the name is not one the launcher can use' ($bad.text -like '*is not a profile this launcher can use*') 'no plain reason printed'
Check 'it lists the names that do work' ($bad.text -like '*dedicated, lite, small*') 'the names were not listed'
Check 'it promises nothing changed' ($bad.text -like '*Nothing on this machine changed*') 'no promise'
Check 'it never got as far as reading the card' ($bad.text -notlike '*VRAM read by*') 'it probed anyway'
$verifyBad = RunInstaller @('-Verify', '-Profile', 'banana')
Check 'the same word on -Verify is refused the same way' ($verifyBad.code -eq 1 -and $verifyBad.text -like '*is not a profile this launcher can use*') ('exit ' + $verifyBad.code)
Check 'and it does not read the machine before answering' ($verifyBad.text -notlike '*Checking an existing install*') 'it went ahead'
if (-not $ProfileExisted) {
    Check 'nothing was left behind in hub\profile.txt' (-not (Test-Path -LiteralPath (Join-Path $Repo 'hub\profile.txt'))) 'profile.txt appeared'
}

if (-not $LogExisted) {
    Remove-Item -LiteralPath (Join-Path $Repo 'install-log.txt') -Force -ErrorAction SilentlyContinue
}
Remove-Item -LiteralPath $TempLog -Force -ErrorAction SilentlyContinue
T ''
T $(if ($fails -eq 0) { ('PROFILE: all ' + $script:checks + ' checks passed') } else { 'PROFILE: ' + $fails + ' FAILED' })
exit $(if ($fails -eq 0) { 0 } else { 1 })
