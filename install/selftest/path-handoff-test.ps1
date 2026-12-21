$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
. (Join-Path $Repo 'install\prompts.ps1')
. (Join-Path $Repo 'install\probe.ps1')
. (Join-Path $Repo 'install\plan.ps1')
. (Join-Path $Repo 'install\verify.ps1')

<#
    One answer, four readers.

    The installer asks where the model files should live. That answer then has to survive the trip to
    three other places: the next run of the installer itself (which must not ask again as if nothing
    had happened), the batch launcher, the sidecar that serves the page, and -Uninstall, which is the
    one that could leave a 60 GB folder behind forever. Until recently the launcher and the sidecar
    both looked only in <TELA_HOME>\models, so a library put on a second drive - the answer most
    gamers give - made the page report an empty library while the weights sat one drive away, and
    `install.bat` said everything was fine.

    So this test does not re-implement the rule in PowerShell and compare notes with itself. It takes
    the shipped lines out of hub\telamisu-server.ps1 and hub\telamisu.bat, runs them as they are
    (the sidecar's in a real child PowerShell inside a folder shaped like this repo, the batch
    through cmd.exe), and asserts both come back with the same folder, for the same machine, in every
    case a person's answer can produce: no note, a note, a quoted note, an empty note, a note whose
    drive has gone, and the two environment variables someone may already have set.

    Everything is folders under %TEMP%. No engine, no weights, no network.
#>

$scratch = if ($env:TELA_SELFTEST_TMP) { $env:TELA_SELFTEST_TMP } else { $env:TEMP }
if (-not (Test-Path -LiteralPath $scratch)) { New-Item -ItemType Directory -Path $scratch -Force | Out-Null }
$root   = Join-Path $scratch 'tela_selftest_handoff'
$repo2  = Join-Path $root 'repo'            # a folder shaped like this repo, so the note is found where it really sits
$hub    = Join-Path $repo2 'hub'
$engine = Join-Path $root 'engine'          # a folder shaped like an engine home, minus the engine
$weights = Join-Path $root 'D\weights'      # the second drive somebody picked
$dead    = Join-Path $root 'gone\weights'   # a note left behind by a drive that is not plugged in
$preset  = Join-Path $root 'E\preset'       # what TELA_MODELS may already point at
$myspill = Join-Path $root 'Y\mine'         # what TELA_SPILL_DIR may already point at
$note    = Join-Path $repo2 'models-dir.txt'
if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
foreach ($d in @($hub, $engine, $weights, $preset, $myspill)) {
    New-Item -ItemType Directory -Path $d -Force | Out-Null
}

$script:Printed = @()
function Write-Host {
    param([Parameter(Position = 0, ValueFromRemainingArguments = $true)]$Object, [object]$ForegroundColor)
    $script:Printed += ($Object | Out-String)
}
function Write-InstallLog { param([string]$Line) }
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
    param([string]$name, [bool]$ok, [string]$got = '')
    $script:checks++
    if ($ok) { T ('  PASS  ' + $name) }
    else { T ('  FAIL  ' + $name + $(if ($got) { '   got: ' + $got } else { '' })); $script:fails++ }
}

# ---------------------------------------------------------------- 1. the installer's own reader
T '== reading the note back, the way install.ps1 does =='
function Clear-ProbeErrors { $script:ProbeErrors = @() }
Clear-ProbeErrors
Check 'a machine with no note reads as no note' ((Read-ModelsDirNote -RepoRoot $repo2 -Quiet) -eq '') ''
Check '  and says nothing about it' ($script:ProbeErrors.Count -eq 0) (($script:ProbeErrors -join ' | '))
Set-Content -LiteralPath $note -Value $weights -Encoding ASCII
Check 'a note is read back exactly' ((Read-ModelsDirNote -RepoRoot $repo2) -eq $weights) ''
Clear-ProbeErrors
Set-Content -LiteralPath $note -Value ('"' + $weights + '"') -Encoding ASCII
Check '  quotes around it are not part of the folder' ((Read-ModelsDirNote -RepoRoot $repo2) -eq $weights) ''
Clear-ProbeErrors
Set-Content -LiteralPath $note -Value '' -Encoding ASCII
Check 'an empty note is not silently a default' ((Read-ModelsDirNote -RepoRoot $repo2) -eq '') ''
Check '  and is reported as damage' ((@($script:ProbeErrors) -join ' ') -like '*empty*') (($script:ProbeErrors -join ' | '))
Clear-ProbeErrors
Set-Content -LiteralPath $note -Value $dead -Encoding ASCII
Check 'a note whose folder is gone is not obeyed' ((Read-ModelsDirNote -RepoRoot $repo2) -eq '') ''
Check '  but it is named, so the person can fix it' (((@($script:ProbeErrors) -join ' ') -like ('*' + (Split-Path -Leaf $dead) + '*'))) (($script:ProbeErrors -join ' | '))
Clear-ProbeErrors
Check '  asked quietly, it stays quiet' ((Read-ModelsDirNote -RepoRoot $repo2 -Quiet) -eq '' -and $script:ProbeErrors.Count -eq 0) (($script:ProbeErrors -join ' | '))
Remove-Item -LiteralPath $note -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------- 2. the shipped lines, verbatim
T '== the shipped lines, taken out of the files that run on a real machine =='
function Slice {
    param([string[]]$Lines, [string]$Start, [string]$End, [int]$Pad = 0, [string]$What)
    $i = -1; $j = -1
    for ($k = 0; $k -lt $Lines.Count; $k++) {
        if ($i -lt 0) { if ($Lines[$k] -eq $Start) { $i = $k } }
        elseif ($Lines[$k] -eq $End) { $j = $k; break }
    }
    if ($i -lt 0 -or $j -lt 0) { Check ($What + ' is still written in the shape this test can run') $False ('no line matched: ' + $(if ($i -lt 0) { $Start } else { $End })) ; return $null }
    return (($Lines[$i..($j + $Pad)]) -join "`r`n")
}
$sidecar = @(Get-Content -LiteralPath (Join-Path $Repo 'hub\telamisu-server.ps1'))
$batch   = @(Get-Content -LiteralPath (Join-Path $Repo 'hub\telamisu.bat'))
$resolver = Slice -Lines $sidecar -What 'the sidecar models folder resolver' `
                 -Start 'function Resolve-ModelsDir {' -End '}'
$spillset = Slice -Lines $sidecar -What 'the sidecar spill folder rule' -Pad 1 `
                 -Start '$ModelsDir  = Resolve-ModelsDir' -End '  Join-Path $TelaHome ''spill'''
$batblock = Slice -Lines $batch -What 'the launcher models and spill block' `
                 -Start 'set "MODELS_NOTE="' `
                 -End 'if not exist "%TELA_SPILL_DIR%" mkdir "%TELA_SPILL_DIR%" 2>nul'
Check 'the sidecar resolver was found to run' ([bool]$resolver) ''
Check 'the sidecar spill rule was found to run' ([bool]$spillset) ''
Check 'the launcher block was found to run' ([bool]$batblock) ''

# ---------------------------------------------------------------- 3. run the sidecar's lines for real
$runner = Join-Path $hub 'resolver-probe.ps1'
$body = @'
$ErrorActionPreference = 'Stop'
$TelaHome = '__ENGINE__'
__RESOLVER__
function Show {
__SPILLSET__
  'MODELS=' + $ModelsDir
  'SPILL=' + $SpillDir
}
function Note([string]$Text, [switch]$Gone) {
  $n = Join-Path (Split-Path -Parent $PSScriptRoot) 'models-dir.txt'
  if ($Gone) { if (Test-Path -LiteralPath $n) { Remove-Item -LiteralPath $n -Force } }
  else { Set-Content -LiteralPath $n -Value $Text -Encoding ASCII }
}
$weights = '__WEIGHTS__'
$dead    = '__DEAD__'
$preset  = '__PRESET__'
$myspill = '__MYSPELL__'
foreach ($s in @('plain', 'note', 'quoted', 'empty', 'dead', 'envmodels', 'envspill')) {
  $env:TELA_MODELS = ''
  $env:TELA_SPILL_DIR = ''
  Note -Gone
  switch ($s) {
    'note'      { Note $weights }
    'quoted'    { Note ('"' + $weights + '"') }
    'empty'     { Note '' }
    'dead'      { Note $dead }
    'envmodels' { Note $weights; $env:TELA_MODELS = $preset }
    'envspill'  { Note $weights; $env:TELA_SPILL_DIR = $myspill }
  }
  'SCENE=' + $s
  Show
}
'__DONE__'
'@
$body = $body.Replace('__ENGINE__', $engine).Replace('__WEIGHTS__', $weights)
$body = $body.Replace('__DEAD__', $dead).Replace('__PRESET__', $preset).Replace('__MYSPELL__', $myspill)
$body = $body.Replace('__RESOLVER__', $resolver).Replace('__SPILLSET__', $spillset)
[System.IO.File]::WriteAllText($runner, $body, (New-Object System.Text.UTF8Encoding($false)))
$sideOut = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $runner 2>&1 | ForEach-Object { [string]$_ })
$side = @{}
$scene = ''
foreach ($ln in $sideOut) {
    if ($ln -like 'SCENE=*') { $scene = $ln.Substring(6); $side[$scene] = @{} }
    elseif ($ln -like 'MODELS=*' -and $scene) { $side[$scene].models = $ln.Substring(7) }
    elseif ($ln -like 'SPILL=*' -and $scene)  { $side[$scene].spill  = $ln.Substring(6) }
}
Check 'the sidecar lines ran in a child process' ($side.Count -eq 7) (($side.Count.ToString()) + ' scenes, ' + (($sideOut | Select-Object -Last 2) -join ' / '))

# ---------------------------------------------------------------- 4. run the launcher's lines for real
$cmdfile = Join-Path $root 'launcher-probe.bat'
$pass = @(
    @{ name = 'plain';     note = 'del'; models = ''; spill = '' },
    @{ name = 'note';      note = 'path'; models = ''; spill = '' },
    @{ name = 'quoted';    note = 'quoted'; models = ''; spill = '' },
    @{ name = 'empty';     note = 'empty'; models = ''; spill = '' },
    @{ name = 'dead';      note = 'dead'; models = ''; spill = '' },
    @{ name = 'envmodels'; note = 'path'; models = $preset; spill = '' },
    @{ name = 'envspill';  note = 'path'; models = ''; spill = $myspill }
)
$cl = @('@echo off')
foreach ($p in $pass) {
    $cl += 'rem --- ' + $p.name + ' ---'
    $cl += 'set "TELA_MODELS="'
    $cl += 'set "TELA_SPILL_DIR="'
    if ($p.models) { $cl += 'set "TELA_MODELS=' + $p.models + '"' }
    if ($p.spill)  { $cl += 'set "TELA_SPILL_DIR=' + $p.spill + '"' }
    switch ($p.note) {
        'del'    { $cl += 'del /q "' + $note + '" 2>nul' }
        'empty'  { $cl += 'type nul > "' + $note + '"' }
        'path'   { $cl += '>' + ('"' + $note + '" echo ' + $weights) }
        'quoted' { $cl += '>' + ('"' + $note + '" echo "' + $weights + '"') }
        'dead'   { $cl += '>' + ('"' + $note + '" echo ' + $dead) }
    }
    $cl += 'set "HERE=' + $hub + '\"'
    $cl += 'set "TELA_HOME=' + $engine + '"'
    $cl += $batblock
    $cl += 'echo SCENE=' + $p.name
    $cl += 'echo MODELS=%TELA_MODELS%'
    $cl += 'echo SPILL=%TELA_SPILL_DIR%'
}
$cl += 'echo __DONE__'
[System.IO.File]::WriteAllText($cmdfile, (($cl) -join "`r`n") + "`r`n", (New-Object System.Text.ASCIIEncoding))
$batOut = @(& $env:ComSpec /c $cmdfile 2>&1 | ForEach-Object { [string]$_ })
$bat = @{}
$scene = ''
foreach ($ln in $batOut) {
    if ($ln -like 'SCENE=*') { $scene = $ln.Substring(6); $bat[$scene] = @{} }
    elseif ($ln -like 'MODELS=*' -and $scene) { $bat[$scene].models = $ln.Substring(7).TrimEnd() }
    elseif ($ln -like 'SPILL=*' -and $scene)  { $bat[$scene].spill  = $ln.Substring(6).TrimEnd() }
}
Check 'the launcher lines ran through cmd.exe' ($bat.Count -eq 7) (($bat.Count.ToString()) + ' scenes, ' + (($batOut | Select-Object -Last 2) -join ' / '))

# ---------------------------------------------------------------- 5. the two readers must never disagree
T '== the same machine, both readers, one answer =='
$want = @{
    plain     = @{ models = (Join-Path $engine 'models'); spill = (Join-Path $engine 'spill') }
    note      = @{ models = $weights; spill = (Join-Path (Split-Path -Parent $weights) 'spill') }
    quoted    = @{ models = $weights; spill = (Join-Path (Split-Path -Parent $weights) 'spill') }
    empty     = @{ models = (Join-Path $engine 'models'); spill = (Join-Path $engine 'spill') }
    dead      = @{ models = (Join-Path $engine 'models'); spill = (Join-Path $engine 'spill') }
    envmodels = @{ models = $preset; spill = (Join-Path (Split-Path -Parent $preset) 'spill') }
    envspill  = @{ models = $weights; spill = $myspill }
}
foreach ($name in @('plain', 'note', 'quoted', 'empty', 'dead', 'envmodels', 'envspill')) {
    $s = $side[$name]; $b = $bat[$name]
    $label = $name
    if ($name -eq 'dead') { $label = 'a note pointing at a drive that is not there' }
    if ($name -eq 'envmodels') { $label = 'TELA_MODELS already set in the shell' }
    if ($name -eq 'envspill') { $label = 'TELA_SPILL_DIR already set in the shell' }
    Check ('launcher and sidecar agree on the models folder: ' + $label) `
          ($s.models -eq $b.models) ('sidecar [' + $s.models + '] launcher [' + $b.models + ']')
    Check ('  and on the scratch folder: ' + $label) `
          ($s.spill -eq $b.spill) ('sidecar [' + $s.spill + '] launcher [' + $b.spill + ']')
    Check ('  and both land on the folder this machine should use: ' + $label) `
          ($s.models -eq $want[$name].models -and $s.spill -eq $want[$name].spill) `
          ('models [' + $s.models + '] expected [' + $want[$name].models + ']')
}
Check 'with the default layout nothing moved: scratch is still <TELA_HOME>\spill' `
      ($side['plain'].spill -eq (Join-Path $engine 'spill')) $side['plain'].spill
Check 'a second drive keeps its scratch beside its weights' `
      ($side['note'].spill -like ((Split-Path -Parent $weights) + '\spill')) $side['note'].spill
Check 'the launcher really made that scratch folder' (Test-Path -LiteralPath $want['note'].spill) $want['note'].spill
Check '  and it did not make an empty models folder the person never asked for' `
      (-not (Test-Path -LiteralPath (Join-Path $engine 'models'))) ''

# ---------------------------------------------------------------- 6. the plan screen says the same thing
T '== the folder named on the plan is the folder the engine gets =='
foreach ($name in @('plain', 'note', 'envmodels')) {
    $planned = Get-SpillDir -ModelsDir $want[$name].models
    Check ('the plan prices the same scratch folder the launcher will use (' + $name + ')') `
          ($planned -eq $side[$name].spill) ('plan [' + $planned + '] launcher [' + $side[$name].spill + ']')
}

# ---------------------------------------------------------------- 7. uninstall knows about the note
T '== -Uninstall lists what it wrote, including the note =='
Initialize-Ui -LogPath (Join-Path $repo2 'install-log.txt')
$script:Ui.NonInteractive = $false
$script:Ui.AutoYes = $false
Set-Content -LiteralPath $note -Value $weights -Encoding ASCII
Set-Content -LiteralPath (Join-Path $hub 'profile.txt') -Value "dedicated$([char]10)" -Encoding ASCII
Set-Content -LiteralPath (Join-Path $repo2 'install-log.txt') -Value 'one line from the run being uninstalled' -Encoding ASCII
$script:Answers = New-Object System.Collections.Queue
$script:Answers.Enqueue('n')
$script:Printed = @()
Remove-InstallerFootprint -RepoRoot $repo2 -ModelsDir $weights -SpillDir $want['note'].spill
$seen = ($script:Printed -join "`n")
Check 'the note is listed as this installer own work' ($seen -like '*models-dir.txt*') ''
Check '  described in words a person can read' ($seen -like '*models folder this installer recorded*') ''
# A question answered once is remembered for the rest of the run - so the second scene starts from a
# clean answer sheet, the way a second `install.bat -Uninstall` on a real machine would.
$script:Ui.Answers = @{}
$script:Ui.NonInteractive = $false
$script:Ui.AutoYes = $false
$script:Answers = New-Object System.Collections.Queue
$script:Answers.Enqueue('y')
Remove-InstallerFootprint -RepoRoot $repo2 -ModelsDir $weights -SpillDir $want['note'].spill
Check '  and it goes when they say yes' (-not (Test-Path -LiteralPath $note)) ''
Check '  while the log that records this run stays' (Test-Path -LiteralPath (Join-Path $repo2 'install-log.txt')) ''

# ---------------------------------------------------------------- 8. nothing writable at repo root leaks
T '== every small file this installer writes at repo root is git-ignored =='
$ignore = @(Get-Content -LiteralPath (Join-Path $Repo '.gitignore') -Encoding UTF8 |
            ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
$writes = @([regex]::Matches((Get-Content -LiteralPath (Join-Path $Repo 'install.ps1') -Raw),
                            'Join-Path \$RepoRoot ''([^'']+)''') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
Check 'install.ps1 writes the models note where the launcher can read it' ($writes -contains 'models-dir.txt') (($writes -join ', '))
foreach ($w in @($writes | Where-Object { $_ -match '^[A-Za-z0-9._-]+\.[A-Za-z]+$' })) {
    Check ('  ' + $w + ' can never be committed by accident') ($ignore -contains $w) ''
}
foreach ($w in @($writes | Where-Object { $_ -match '\\' } | ForEach-Object { $_ -replace '\\', '/' })) {
    Check ('  ' + $w + ' can never be committed by accident') ($ignore -contains $w) ''
}
$install = Get-Content -LiteralPath (Join-Path $Repo 'install.ps1') -Raw
Check 'a second run starts from the recorded folder instead of asking which drive' ($install -match 'recorded_models_dir') ''
Check '  and says so in plain words' ($install -match 'last run put the model files in') ''
Check '  -Verify reads the recorded folder too' (([regex]::Matches($install, 'recorded_models_dir')).Count -ge 3) ((([regex]::Matches($install, 'recorded_models_dir')).Count.ToString()) + ' uses')

# ---------------------------------------------------------------- summary
T ''
if ($fails) {
    T ('PATH HANDOFF: ' + $fails + ' of ' + $checks + ' checks FAILED')
    exit 1
}
T ('PATH HANDOFF: all ' + $checks + ' checks passed')
exit 0
