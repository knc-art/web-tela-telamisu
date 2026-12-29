$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest

<#
    The second run.

    docs/BOOTSTRAP.md promises that running install.bat twice "downloads nothing and changes
    nothing". That sentence is the whole reason anybody dares to run an installer a second time -
    after a power cut, after saying no by mistake, a month later when they want one more button -
    and until now nothing in this repo proved it. Everything here is the real thing: the real
    catalog (shrunk, see below), the real folder scan, the real plan builder, the real fetch stage.
    Only two things are fake: the network, and the size of the weights.

    Sizes are the trick. Every file in the catalog is put on a scale where 0.01 GB is a complete
    file, so a full install costs about 60 MB of scratch in %TEMP% instead of 60 GB, and the sums
    still survive the one-decimal rounding the plan prints. A check that had to round to zero
    would be a check that asserts nothing.

    What it cannot check: that the engine's own `tela pull` is idempotent. That command belongs to
    the vendor; we only prove we stop offering it once every file it would fetch is in place.
#>

. (Join-Path $Repo 'install\prompts.ps1')
. (Join-Path $Repo 'install\probe.ps1')
. (Join-Path $Repo 'install\plan.ps1')
. (Join-Path $Repo 'install\fetch.ps1')

# Scratch lives in %TEMP% like any test's would. TELA_SELFTEST_TMP can move it, because a sandboxed
# shell virtualises writes made outside the project folder, and there an ordinary append comes back
# as access denied a fraction of the time.
$scratch = if ($env:TELA_SELFTEST_TMP) { $env:TELA_SELFTEST_TMP } else { $env:TEMP }
if (-not (Test-Path -LiteralPath $scratch)) { New-Item -ItemType Directory -Path $scratch -Force | Out-Null }
$root   = Join-Path $scratch 'tela_selftest_secondrun'
$models = Join-Path $root 'models'
$log    = Join-Path $root 'install-log.txt'
$engine = Join-Path $root 'engine'      # a folder shaped like an engine home, minus the engine
$fakeRepo = Join-Path $root 'repo'      # a folder shaped like this repo, for the tela-home.txt hint
if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
New-Item -ItemType Directory -Path $models   -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $engine 'bin') -Force | Out-Null
New-Item -ItemType Directory -Path $fakeRepo -Force | Out-Null

$fails  = 0
$checks = 0
$script:Printed = @()
$script:Script  = New-Object System.Collections.Queue
$script:FakeBytes  = 0        # what a completed fake download writes
$script:Downloaded = 0        # how many times the pretend network was asked for anything

function Write-Host {
    param([Parameter(ValueFromRemainingArguments = $true)]$Message,
          [object]$ForegroundColor, [switch]$NoNewline)
    $script:Printed += ((@($Message) | ForEach-Object { [string]$_ }) -join ' ')
}
function T { param([string]$s) [Console]::WriteLine($s) }
function Printed-Lines { $lines = @($script:Printed); $script:Printed = @(); return $lines }
function Read-Host { param([Parameter(ValueFromRemainingArguments = $true)]$Prompt) return $script:Script.Dequeue() }
# The only download in this test: it writes the bytes the stage expects and counts itself.
function Get-Downloader { return @{ name = 'iwr'; path = '' } }
function Invoke-WebRequest {
    param($Uri, $OutFile, [switch]$UseBasicParsing, $Authorization)
    $script:Downloaded++
    [System.IO.File]::WriteAllBytes([string]$OutFile, (New-Object byte[] $script:FakeBytes))
}

function Check {
    param([string]$name, [bool]$cond, [string]$got = '')
    $script:checks++
    if ($cond) { T ('  ok   ' + $name) }
    else {
        $script:fails++
        T ('  FAIL ' + $name + $(if ($got) { '   got: ' + $got } else { '' }))
    }
}
function RowOf {
    param($Plan, [string]$Id)
    foreach ($r in @($Plan.files)) { if ($r.id -eq $Id) { return $r } }
    return $null
}
function Snapshot {
    param([string]$Dir)
    $out = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $Dir -Recurse -File -ErrorAction SilentlyContinue)) {
        $h = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        $out += (([string]$f.FullName).Substring($Dir.Length) + '|' + $f.Length + '|' + $f.LastWriteTimeUtc.Ticks + '|' + $h)
    }
    return @($out | Sort-Object)
}
function States {
    param($Plan)
    $h = @{}
    foreach ($r in @($Plan.files)) { $h[$r.state] = [int]$h[$r.state] + 1 }
    return $h
}
# The total, added up again here rather than trusted from the plan: a second run must print the
# same cost as the first, and the only way to notice it stopped adding is to do the sum myself.
function TotalAgain {
    param($Plan, $Catalog)
    $sum = 0.0
    foreach ($r in @($Plan.files)) {
        if ($r.state -in @('not used', 'not fetched')) { continue }
        $gb = [double]$r.gb
        if ($r.state -eq 'already here') { $gb = [double]$r.gb }
        else {
            foreach ($f in @($Catalog.files)) { if ($f.id -eq $r.id) { $gb = [double]$f.approx_gb } }
        }
        $sum += $gb
    }
    return [math]::Round($sum, 1)
}

# --- the catalog, on a billionth of a scale ---------------------------------
# Real ids, real subfolders, real routes, real addresses: only the sizes are shrunk, so a whole
# install fits in %TEMP%. Every file gets the same size, which is what lets the pretend network
# answer every request with the right number of bytes.
$Cat = Get-Content -LiteralPath (Join-Path $Repo 'install\catalog.json') -Raw -Encoding UTF8 | ConvertFrom-Json
# The text encoder row has to be the one a small profile actually names. Since v1.0.5 all three
# profiles name te.int8 and te.int4 is retired - enabled=false with no profile under it - so a row
# for it never reaches a plan at all, and this install would cover five downloaded files instead of
# six: 5 x 0.01 rounds to 0.0 GB, and every sum below would be checking zero against zero.
$keep = @('boot.fl2va_dit', 'boot.fl2va_dit_int4', 'boot.fl2v_lora', 'boot.audio_vae',
          'te.int8', 'ref2va.int4', 'image.vae', 'upscale.relayvsr')
$kept = @($Cat.files | Where-Object { $keep -contains [string]$_.id })
$Cat | Add-Member -NotePropertyName files -NotePropertyValue $kept -Force
foreach ($f in @($Cat.files)) { $f.approx_gb = 0.01 }
$script:FakeBytes = [int](0.01 * 1GB)

$script:Goals = @($Cat.goals | Where-Object { @('video', 'stills', 'upscale') -contains [string]$_.id })
Check 'the small fake catalog still has the rows a second run turns on or off' (($kept.Count -eq 8) -and (@($script:Goals).Count -eq 3)) ('kept ' + $kept.Count + ' files, ' + @($script:Goals).Count + ' goals')
Check 'a complete file in this test is a few megabytes, not gigabytes' (($script:FakeBytes -gt 1MB) -and ($script:FakeBytes -lt 64MB)) ($script:FakeBytes.ToString() + ' bytes')

Initialize-Ui -LogPath $log -Verbose
# Verbose on purpose: this test asserts on what the screen said, and a calm-mode run deliberately
# says less than it used to. What the calm screen shows is checked below, by switching it off.
$script:Ui.NonInteractive = $false        # answers come from the queue below, like every other test
$script:Ui.DryRun = $false
$script:Ui.AutoYes = $false

function New-PlanHere {
    param($Machine)
    return New-InstallPlan -Machine $Machine -Catalog $Cat -Goals $script:Goals -ProfileName 'small' `
                           -ModelsDir $models -EngineTruth @{ tiers = @(); notes = @() } -VideoModel 'light'
}

# --- first run: an empty folder ----------------------------------------------
T ''
T '  run 1 - the folder is empty'
function New-FakeMachine {
    param([string]$ModelsDir, [switch]$WithEngine)
    $exe = Join-Path $engine 'bin\tela.exe'
    $m = @{
        catalog = $Cat; repo_root = $fakeRepo; errors = @(); disks = @()
        gpu  = @{ cards = @(@{ name = 'fake 24 GB card'; vram_mb = 24576; driver = '0.0.0' }) }
        ram  = @{ total_gb = 32; free_gb = 18; cores = 12 }
        vram_gb = 24; gpu_count = 1
        ffmpeg = @{ found = $true; ffmpeg = 'ffmpeg.exe'; ffprobe = 'ffprobe.exe'; how = 'on PATH' }
        comfy  = @{ found = $false; roots = @(); how = '' }
        engine = @{ found = [bool]$WithEngine; home = ''; exe = ''; how = 'the selftest'; other = @() }
    }
    if ($WithEngine) { $m.engine.home = $engine; $m.engine.exe = $exe }
    $m.inventory = Get-ModelsInventory -ModelsDir $ModelsDir -Catalog $Cat
    return $m
}

$namedFiles = @($Cat.files | Where-Object { $_.filename })
$ma = New-FakeMachine -ModelsDir $models
Check 'the scan of an empty folder finds nothing and calls every named file missing' ((@($ma.inventory.present).Count -eq 0) -and (@($ma.inventory.missing).Count -eq @($namedFiles).Count)) ('present ' + @($ma.inventory.present).Count + ', missing ' + @($ma.inventory.missing).Count + ' of ' + @($namedFiles).Count + ' named files')
$p1 = New-PlanHere -Machine $ma
$st1 = States -Plan $p1
Check 'the first plan has files to fetch' ((@($p1.direct).Count -gt 0) -and ([double]$p1.fetch_gb -gt 0)) ('direct ' + @($p1.direct).Count + ', fetch_gb ' + $p1.fetch_gb)
Check 'nothing is already there on the first run' (([int]$st1['already here'] -eq 0) -and ([double]$p1.present_gb -eq 0)) ('present_gb ' + $p1.present_gb)
Check 'with no engine installed nothing is handed to the engine downloader' (@($p1.pull).Count -eq 0) ('pull tiers: ' + (@($p1.pull) -join ','))
Check 'a file this installer cannot fetch is named, not silently dropped' (([string](RowOf -Plan $p1 -Id 'upscale.relayvsr').state -eq 'not fetched')) ('state ' + (RowOf -Plan $p1 -Id 'upscale.relayvsr').state)
Check 'the heavy video checkpoint is listed but not counted' (([string](RowOf -Plan $p1 -Id 'boot.fl2va_dit').state -eq 'not used')) ('state ' + (RowOf -Plan $p1 -Id 'boot.fl2va_dit').state)
Check 'the total the plan prints is the sum of what it actually plans for' (([double]$p1.total_gb -eq [double](TotalAgain -Plan $p1 -Catalog $Cat)) -and ([double]$p1.total_gb -gt 0)) ('total_gb ' + $p1.total_gb + ' against ' + (TotalAgain -Plan $p1 -Catalog $Cat))
Check 'a goal naming a file this test left out is a note, not a crash' ((@($p1.notes | Where-Object { $_ -like '*does not have*' }).Count -ge 1)) ('notes: ' + (@($p1.notes) -join ' | '))
$want1 = @($p1.direct)
Check 'every file the first run wants has a folder and a size' (@($want1 | Where-Object { (-not [string]$_.path) -or ([double]$_.gb -le 0) }).Count -eq 0) 'every row has a path and a size'

T '  run 1 - the fetch stage does the downloading (to %TEMP%, with a pretend network)'
$null = Printed-Lines
$r1 = Install-Weights -Plan $p1 -Machine $ma -Catalog $Cat
$printed1 = Printed-Lines
Check 'the first run downloads every file the plan asked for' (([int]$r1.done -eq @($want1).Count) -and (@($r1.failed).Count -eq 0)) ('done ' + $r1.done + ' of ' + @($want1).Count + ', failed ' + (@($r1.failed) -join ','))
Check 'the network was asked exactly once per file' ($script:Downloaded -eq @($want1).Count) ($script:Downloaded.ToString() + ' requests')
$onDisk = @(Get-ChildItem -LiteralPath $models -Recurse -File -Filter *.safetensors -ErrorAction SilentlyContinue)
Check 'the files land where the plan said they would' ($onDisk.Count -eq @($want1).Count) ($onDisk.Count.ToString() + ' files under the models folder')
Check 'the subfolders the catalog names were created' (@($onDisk | Where-Object { $_.DirectoryName -eq $models }).Count -eq 0) ('all files sit in a catalog subfolder: ' + ((@($onDisk | ForEach-Object { $_.Directory.Name } | Sort-Object -Unique) -join ', ')))
Check 'nothing is left half-downloaded' (@(Get-ChildItem -LiteralPath $models -Recurse -File -Filter *.part -ErrorAction SilentlyContinue).Count -eq 0) 'no .part files'
Check 'the first run says it put everything in place' (((@($printed1 | Where-Object { $_ -like '*everything the plan asked for is in place*' }).Count -eq 1))) 'the closing line was printed'

$snap1 = Snapshot -Dir $models
Check 'the folder after the first run has bytes in it' ($snap1.Count -eq $onDisk.Count) ($snap1.Count.ToString() + ' files measured')

# --- a file that went bad in between ----------------------------------------
T ''
T '  a file gets truncated, the way a browser download does'
$badRow = RowOf -Plan $p1 -Id 'boot.fl2v_lora'
$badPath = [string]$badRow.path
if (Test-Path -LiteralPath $badPath) {
    $fs = [System.IO.File]::Open($badPath, 'Open', 'Write', 'None')
    try { $fs.SetLength([int]($script:FakeBytes / 2)); $fs.Flush($true) } finally { $fs.Close() }
}
$ma2 = New-FakeMachine -ModelsDir $models
Check 'the re-scan notices a file that is half the size it should be' ((@($ma2.inventory.wrong_size).Count -eq 1) -and ([string]@($ma2.inventory.wrong_size)[0].id -eq 'boot.fl2v_lora')) ('wrong_size: ' + ((@($ma2.inventory.wrong_size) | ForEach-Object { $_.id }) -join ','))
$p2 = New-PlanHere -Machine $ma2
Check 'a half file is re-downloaded, and it is the only thing on the list' ((([string](RowOf -Plan $p2 -Id 'boot.fl2v_lora').state -eq 'wrong size') -and (@($p2.direct).Count -eq 1)) -and (@($p2.direct)[0].id -eq 'boot.fl2v_lora')) ('direct: ' + ((@($p2.direct) | ForEach-Object { $_.id }) -join ','))
$rowSum2 = 0.0
foreach ($r in @($p2.direct)) { $rowSum2 += [double]$r.gb }
Check 'a half file is counted once, so the quoted total does not double' (([double]$p2.total_gb -eq [double]$p1.total_gb) -and ($rowSum2 -gt 0)) ('total ' + $p2.total_gb + ' against ' + $p1.total_gb + ', sum of what it wants back ' + $rowSum2)
$script:Downloaded = 0
$null = Printed-Lines
$r2 = Install-Weights -Plan $p2 -Machine $ma2 -Catalog $Cat -LogPath $log
$printed2 = Printed-Lines
Check 'the second run fetches the one broken file and nothing else' (([int]$r2.done -eq 1) -and ($script:Downloaded -eq 1)) ('done ' + $r2.done + ', requests ' + $script:Downloaded)
Check 'it says so in the same words a person would use' (((@($printed2 | Where-Object { $_ -like '*skipped, already there*' }).Count -gt 0) -and (@($printed2 | Where-Object { $_ -like '*everything the plan asked for is in place*' }).Count -eq 1))) ('skipped lines: ' + @($printed2 | Where-Object { $_ -like '*skipped, already there*' }).Count)

# --- the second run for real -------------------------------------------------
T ''
T '  run 2 - same answers, folder already full'
$snapBefore = Snapshot -Dir $models
$ma3 = New-FakeMachine -ModelsDir $models
$p3 = New-PlanHere -Machine $ma3
$st3 = States -Plan $p3
$stillAbsent = @($p1.direct | Where-Object { $r = RowOf -Plan $p3 -Id $_.id; ([string]$r.state -ne 'already here') })
Check 'every file the first run fetched is now recognised as already there' (@($stillAbsent).Count -eq 0) ('still not marked present: ' + ((@($stillAbsent) | ForEach-Object { $_.id + '=' + $_.state }) -join ', '))
Check 'not one file is left to fetch' ((@($p3.direct).Count -eq 0) -and ([double]$p3.fetch_gb -eq 0)) ('direct ' + @($p3.direct).Count + ', fetch_gb ' + $p3.fetch_gb)
Check 'what is on disk is counted as already owned' ([double]$p3.present_gb -eq [double]$p3.total_gb) ('present ' + $p3.present_gb + ' of total ' + $p3.total_gb)
Check 'the price the second run quotes is the price the first run quoted' (([double]$p3.total_gb -eq [double]$p1.total_gb) -and ([double]$p3.total_gb -gt 0)) ($p3.total_gb.ToString() + ' GB against ' + $p1.total_gb.ToString() + ' GB')
Check 'the only row still not fetched is the one we cannot fetch at all' ((@($p3.files | Where-Object { $_.state -eq 'not fetched' } | ForEach-Object { $_.id }) -join ',') -eq 'upscale.relayvsr') ('not fetched: ' + ((@($p3.files | Where-Object { $_.state -eq 'not fetched' } | ForEach-Object { $_.id }) -join ',')))
Check 'the same answers put the models folder and the spill folder in the same place twice' ((([string]$p3.models_dir -eq [string]$p1.models_dir) -and ([string]$p3.spill -eq [string]$p1.spill)) -and ([string]$p3.spill -ne '')) ('spill ' + $p3.spill)

$null = Printed-Lines
$null = Show-Plan -Plan $p3 -Machine $ma3 -Goals $script:Goals
$printed3 = Printed-Lines
$skipCount = @($printed3 | Where-Object { $_ -like '*(skip)*' }).Count
Check 'the plan the second run shows marks every file as a skip' ($skipCount -eq [int]$st3['already here']) ($skipCount.ToString() + ' skip lines against ' + ([string]$st3['already here']) + ' rows marked already here')
# And the same plan in calm mode, which is what install.bat actually shows: the rows are folded into
# one line and the table goes to the log, so the counts have to survive the fold.
$script:Ui.Verbose = $false
$null = Printed-Lines
$null = Show-Plan -Plan $p3 -Machine $ma3 -Goals $script:Goals
$printed3c = Printed-Lines
$folded = ((@($printed3c) -join "`n") -match '6 already on this machine')
Check 'in calm mode the plan folds the skips into one line instead of a table' ($folded -and (@($printed3c | Where-Object { $_ -like '*(skip)*' }).Count -eq 0)) ('folded: ' + $folded + ', skip rows left: ' + @($printed3c | Where-Object { $_ -like '*(skip)*' }).Count)
$logTxt2 = (Get-Content -LiteralPath $log -Raw)
$loggedSkips = @([regex]::Matches($logTxt2, 'already here')).Count
Check 'and the folded rows are all still in install-log.txt' ($loggedSkips -ge [int]$st3['already here']) ($loggedSkips.ToString() + ' already-here rows logged against ' + ([string]$st3['already here']) + ' on screen')
$script:Ui.Verbose = $true
Check 'the second plan never offers a download' ((-not ((@($printed3) -join "`n") -match 'to fetch')) -and (-not ((@($printed3) -join "`n") -match 'wrong size'))) 'no to-fetch rows on screen'
Check 'the second plan says it has nothing left to get' ((@($printed3 | Where-Object { $_ -match 'to get\s+0 GB' }).Count -eq 1)) ('to-get line: ' + ((@($printed3 | Where-Object { $_ -like '*to get*' }) -join ' / ')))
Check 'and it still says what the whole setup costs' ((@($printed3 | Where-Object { $_ -match ([string]$p3.total_gb + ' GB for everything') }).Count -eq 1)) ('total line printed for ' + $p3.total_gb + ' GB')

$script:Downloaded = 0
$null = Printed-Lines
$r3 = Install-Weights -Plan $p3 -Machine $ma3 -Catalog $Cat -LogPath $log
$printed4 = Printed-Lines
Check 'the second run downloads nothing at all' (($script:Downloaded -eq 0) -and ([int]$r3.done -eq 0) -and (@($r3.failed).Count -eq 0)) ('requests ' + $script:Downloaded + ', done ' + $r3.done + ', failed ' + (@($r3.failed) -join ','))
Check 'the second run finishes without a single warning' ((@($printed4 | Where-Object { $_ -like '*did not finish*' }).Count -eq 0) -and (@($printed4 | Where-Object { $_ -like '*everything the plan asked for is in place*' }).Count -eq 1)) 'nothing failed'
$snapAfter = Snapshot -Dir $models
Check 'the models folder is byte for byte what it was before the second run' ((($snapBefore -join "`n") -eq ($snapAfter -join "`n")) -and ($snapBefore.Count -gt 0)) ($snapBefore.Count.ToString() + ' files before, ' + $snapAfter.Count.ToString() + ' after')
Check 'a second run leaves no half files and no new files behind' ((@(Get-ChildItem -LiteralPath $models -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -ne '.safetensors' }).Count -eq 0) -and (@($snapAfter).Count -eq @($snap1).Count)) ($snapAfter.Count.ToString() + ' files, none of them a temporary one')
Check 'the second run still tells you which files it skipped, by name' ((@($printed4 | Where-Object { $_ -like '*skipped, already there*' }).Count -eq [int]$st3['already here'])) ('named skips: ' + @($printed4 | Where-Object { $_ -like '*skipped, already there*' }).Count)

# --- with an engine installed: the engine's own downloader -------------------
T ''
T '  a machine that has the engine: the engine pulls the tiered files itself'
[System.IO.File]::WriteAllText((Join-Path $engine 'bin\tela.exe'), 'a placeholder with an engine-shaped name; this test never runs it')
$mb = New-FakeMachine -ModelsDir $models -WithEngine
$emptyModels = Join-Path $root 'models2'
New-Item -ItemType Directory -Path $emptyModels -Force | Out-Null
$mbEmpty = New-FakeMachine -ModelsDir $emptyModels -WithEngine
$pbEmpty = New-InstallPlan -Machine $mbEmpty -Catalog $Cat -Goals $script:Goals -ProfileName 'small' `
                           -ModelsDir $emptyModels -EngineTruth @{ tiers = @(); notes = @() } -VideoModel 'light'
Check 'on a fresh engine folder the tiered files go to the engine, not to us' (((@($pbEmpty.pull) -join ',') -eq 'ref2va') -and (@($pbEmpty.direct).Count -gt 0)) ('pull ' + (@($pbEmpty.pull) -join ',') + ', direct ' + @($pbEmpty.direct).Count)
$pbFull = New-InstallPlan -Machine $mb -Catalog $Cat -Goals $script:Goals -ProfileName 'small' `
                          -ModelsDir $models -EngineTruth @{ tiers = @(); notes = @() } -VideoModel 'light'
Check 'once every file is in place the second run does not offer to run the engine again' (@($pbFull.pull).Count -eq 0) ('pull tiers: ' + (@($pbFull.pull) -join ','))
Check 'and it has nothing to download either' (@($pbFull.direct).Count -eq 0) ('direct ' + @($pbFull.direct).Count)
$cmdsBefore = @($script:Ui.Commands).Count
$null = Printed-Lines
$rb = Install-Weights -Plan $pbFull -Machine $mb -Catalog $Cat
$printed5 = Printed-Lines
Check 'the fetch stage on a full machine asks for nothing and runs nothing' ((@($script:Ui.Commands).Count -eq $cmdsBefore) -and (@($printed5 | Where-Object { $_ -like '*tela*pull*' }).Count -eq 0)) ('commands offered ' + (@($script:Ui.Commands).Count - $cmdsBefore) + ', pull lines ' + @($printed5 | Where-Object { $_ -like '*pull*' }).Count)

# one tiered file goes missing again: the engine has to be asked, and only the engine
Remove-Item -LiteralPath ([string](RowOf -Plan $pbFull -Id 'boot.audio_vae').path) -Force
$snapGone = Snapshot -Dir $models
$mb3 = New-FakeMachine -ModelsDir $models -WithEngine
$pb3 = New-InstallPlan -Machine $mb3 -Catalog $Cat -Goals $script:Goals -ProfileName 'small' `
                       -ModelsDir $models -EngineTruth @{ tiers = @(); notes = @() } -VideoModel 'light'
Check 'one missing tiered file brings the engine downloader back' (((@($pb3.pull) -join ',') -eq 'ref2va') -and (@($pb3.direct).Count -eq 0)) ('pull ' + (@($pb3.pull) -join ',') + ', direct ' + @($pb3.direct).Count)
Check 'and only that file is missing, the rest is still a skip' (([int](States -Plan $pb3)['already here'] -eq ([int]$st3['already here'] - 1)) -and (@($pb3.files | Where-Object { $_.state -eq 'to fetch' }).Count -eq 1)) ('skips ' + ([string](States -Plan $pb3)['already here']) + ', to fetch ' + @($pb3.files | Where-Object { $_.state -eq 'to fetch' }).Count)
$script:Script.Enqueue('n')      # say no to running the engine's command
$null = Printed-Lines
$rb3 = Install-Weights -Plan $pb3 -Machine $mb3 -Catalog $Cat
$printed6 = Printed-Lines
$pullLine = @($printed6 | Where-Object { $_ -like '*pull*--yes*' })
Check 'the engine command is printed in full before anybody is asked to run it' (@($pullLine).Count -ge 1) ('printed: ' + ((@($pullLine) | Select-Object -First 1)))
Check 'the printed command names the engine we found, not a blank' (((@($pullLine) | Select-Object -First 1) -like ('*' + (Join-Path $engine 'bin\tela.exe') + '*'))) ((@($pullLine) | Select-Object -First 1))
Check 'the quant flags in it are the video model that was chosen' (((@($pullLine) | Select-Object -First 1) -match '--quant') -and (((@($pullLine) | Select-Object -First 1) -like '*--models*'))) ((@($pullLine) | Select-Object -First 1))
$refused = @($printed6 | Where-Object { $_ -like '*Skipped. The lines are in*' })
$logNow = @(Get-Content -LiteralPath $log -ErrorAction SilentlyContinue)
Check 'saying no runs nothing and leaves the lines to paste later' ((@($refused).Count -eq 1) -and ($script:Downloaded -eq 0)) ('refusal lines ' + @($refused).Count + ', requests ' + $script:Downloaded)
Check 'the log shows what was downloaded and not one command that was run' (((@($logNow | Where-Object { $_ -like '*GET https*' }).Count -gt 0) -and (@($logNow | Where-Object { $_ -like '*RUN:*' }).Count -eq 0))) ('GET lines ' + @($logNow | Where-Object { $_ -like '*GET https*' }).Count + ', RUN lines ' + @($logNow | Where-Object { $_ -like '*RUN:*' }).Count)
$snapRefused = Snapshot -Dir $models
Check 'refusing the engine leaves the folder exactly as it was' ((($snapRefused -join "`n") -eq ($snapGone -join "`n")) -and (@($snapRefused).Count -eq (@($snapAfter).Count - 1))) (@($snapRefused).Count.ToString() + ' files, still one short of a full install')

# --- the two files the installer leaves behind -------------------------------
T ''
T '  the small files the installer writes about this machine'
$exePath = Join-Path $engine 'bin\tela.exe'
$oldHome = $env:TELA_HOME
try {
    $env:TELA_HOME = ''
    Set-Content -LiteralPath (Join-Path $fakeRepo 'tela-home.txt') -Value $engine -Encoding ASCII
    $h1 = Find-Engine -RepoRoot $fakeRepo
    $h2 = Find-Engine -RepoRoot $fakeRepo
    Check 'run one remembers where the engine is' (($h1.found -eq $true) -and ([string]$h1.how -eq 'tela-home.txt')) ('found ' + $h1.found + ' via ' + $h1.how)
    Check 'run two finds the same engine without being told again' ((([string]$h2.home -eq [string]$h1.home) -and ([string]$h2.exe -eq [string]$h1.exe)) -and ([string]$h2.how -eq 'tela-home.txt')) ($h2.how + ' -> ' + $h2.home)
    Remove-Item -LiteralPath $exePath -Force
    $h3 = Find-Engine -RepoRoot $fakeRepo
    Check 'a stale note about a deleted engine is never believed' ((([string]$h3.home -ne [string]$engine) -and ([string]$h3.how -ne 'tela-home.txt')) -or ($h3.found -eq $false)) ('found ' + $h3.found + ' at ' + $h3.home + ' via ' + $h3.how)
} finally { $env:TELA_HOME = $oldHome }

$pf = Join-Path $fakeRepo 'profile.txt'
Set-Content -LiteralPath $pf -Value @('small', 'w4a8') -Encoding ASCII
$pf1 = Get-Content -LiteralPath $pf -Raw
Set-Content -LiteralPath $pf -Value @('small', 'w4a8') -Encoding ASCII
$pf2 = Get-Content -LiteralPath $pf -Raw
Check 'writing the chosen profile twice leaves the same two lines' (([string]$pf1 -eq [string]$pf2) -and (@(Get-Content -LiteralPath $pf).Count -eq 2)) ('lines ' + @(Get-Content -LiteralPath $pf).Count)
$bytes = [System.IO.File]::ReadAllBytes($pf)
Check 'and the file it writes stays plain ASCII, which the launcher reads as ANSI' (@($bytes | Where-Object { $_ -gt 127 }).Count -eq 0) 'no byte above 127'

$logBefore = @(Get-Content -LiteralPath $log -ErrorAction SilentlyContinue)
Initialize-Ui -LogPath $log
Write-InstallLog 'second run: asked for nothing'
$logAfter = @(Get-Content -LiteralPath $log -ErrorAction SilentlyContinue)
Check 'a second run appends to the log instead of erasing the first run from it' (($logAfter.Count -gt $logBefore.Count) -and (((@($logBefore) -join "`n") -ne '') -and ((@($logAfter) -join "`n").StartsWith(@($logBefore) -join "`n")))) ($logBefore.Count.ToString() + ' lines grew to ' + $logAfter.Count.ToString())
Check 'the log records the download it did and the run that did nothing' (((@($logAfter) -join "`n") -match 'GET https') -and (((@($logAfter) -join "`n") -match 'second run: asked for nothing'))) 'both runs are in install-log.txt'

# --- clean up ---------------------------------------------------------------
if ((Test-Path -LiteralPath $root) -and ($root.StartsWith($scratch))) { Remove-Item -LiteralPath $root -Recurse -Force }
Check 'the scratch folder is gone' ((Test-Path -LiteralPath $root) -eq $false) 'nothing left in ' + $scratch

T ''
if ($fails -eq 0) {
    T ('SECOND RUN: all ' + $checks + ' checks passed')
    exit 0
}
T ('SECOND RUN: ' + $fails + ' of ' + $checks + ' checks failed')
exit 1
