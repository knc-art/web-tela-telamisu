# ---------------------------------------------------------------------------
#  Telamisu bootstrap - plan module
#
#  Two jobs, in this order:
#    1. New-InstallPlan  - turn "what this PC is" plus "what you want to make"
#                          into an exact list of files, with a route for each.
#    2. Show-Plan / Approve-Plan - print that as one plain-English screen and ask
#                          ONCE whether to start. Nothing above this file writes.
#
#  The plan is built from catalog.json unless an engine is installed, in which case
#  the engine's own answers win (Get-EngineTruth in install.ps1 folds them in).
# ---------------------------------------------------------------------------

function Get-CatalogFile {
    param($Catalog, [string]$Id)
    foreach ($f in @($Catalog.files)) { if ($f.id -eq $Id) { return $f } }
    return $null
}

function Get-EngineTruth {
    <# What the engine itself says it can fetch and what it can see. Called only when
       tela.exe exists, and every failure here is a shrug, not a stop: the plan then
       falls back to the catalog and says so. #>
    param([string]$Exe, $Catalog)
    $t = @{ tiers = @(); doctor_json = $null; notes = @() }
    if (-not $Exe) { return $t }
    # A command-line tool writes help, banners and progress to stderr as readily as to stdout, and
    # Windows PowerShell turns one such line into a fatal error whenever $ErrorActionPreference is
    # 'Stop' - which the whole installer runs under. Without this guard a perfectly healthy engine
    # that merely talks on stderr would answer "did not run", the tier list would be thrown away, and
    # the plan would quietly fall back to the catalog while blaming the engine.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        try {
            $help = & $Exe pull --help 2>&1 | Out-String
            foreach ($tier in @('ref2va', 'fl2va', 'image', 'upscale', 'text-encoder', 'vae')) {
                if ($help -match ('(?im)^\s*' + [regex]::Escape($tier) + '\b')) { $t.tiers += $tier }
            }
            if ($t.tiers.Count -eq 0 -and $help) {
                $t.notes += 'the engine answered `tela pull --help` but the tier names did not match ours, so the catalog list is used'
            }
        } catch { $t.notes += "tela pull --help did not run: $($_.Exception.Message)" }
        try {
            # stderr stays discarded here on purpose: this output is parsed as JSON, so only the
            # clean stream may go into it.
            $raw = & $Exe doctor --json 2>$null | Out-String
            if ($raw -and $raw.Trim()) { $t.doctor_json = ($raw | ConvertFrom-Json) }
        } catch { $t.notes += 'tela doctor --json is not available on this engine version; it will still run in the verify step' }
    } finally { $ErrorActionPreference = $prevEap }
    return $t
}

function Join-PlainPath {
    <# Text-only path building. Join-Path insists the drive already exists, and the plan is
       priced before a single folder is made - on a drive that was unplugged between the question
       and here, that turned into a red error instead of the plain numbers the person is reading. #>
    param([string]$Dir, [string]$Sub, [string]$File)
    $p = ([string]$Dir).TrimEnd('\')
    if ($Sub)  { $p += '\' + ([string]$Sub).Trim('\') }
    if ($File) { $p += '\' + ([string]$File).Trim('\') }
    return $p
}

function Get-PathQualifier {
    <# The drive part of a path ('D:'), or '' when the path has no drive in it.
       Split-Path throws on a path with no drive rather than answering, and somebody typing
       'my\models' at the question used to stop the installer with a red error. #>
    param([string]$Path)
    try { return [string](Split-Path -Qualifier $Path) } catch { return '' }
}

function Get-SpillDir {
    <# The engine's scratch folder, sitting beside the weights: spill written to a second drive, or
       over a stick, is what makes a render crawl. Beside them, and not in a folder of its own at the
       drive root, because that is where the launcher looks - hub\telamisu.bat and
       hub\telamisu-server.ps1 both put scratch next to the models folder, so the path printed on the
       plan is the path the engine is actually given. On the default layout (weights inside the engine
       folder) that is still <TELA_HOME>\spill, the folder this app has always used. Text only -
       nothing here creates anything, and the plan is priced before any folder exists. #>
    param([string]$ModelsDir)
    $parent = ''
    try { $parent = [string](Split-Path -Parent $ModelsDir) } catch { $parent = '' }
    if (-not $parent) { return (Join-PlainPath -Dir $ModelsDir -Sub 'spill') }
    return (Join-PlainPath -Dir $parent -Sub 'spill')
}

function New-InstallPlan {
    <# Returns:
         files    ordered rows @{ id label path route state gb note }
         pull     tiers to hand to `tela pull`
         pull_quant  the --quant dit=/text= pair that matches the video model chosen
         video_model/video_label/video_warning  the pair the plan fetches: heavy(19.5 GB),
                                  always - since v1.0.4, with the spill warning under 16 GB
         direct   rows to download straight from Hugging Face
         total_gb present_gb fetch_gb
         profile  name + budgets + why
         spill    folder on the same drive as the models folder #>
    param($Machine, $Catalog, [array]$Goals, [string]$ProfileName, [string]$ModelsDir,
          [hashtable]$EngineTruth = $null, [string]$VideoModel = '')

    if (-not $EngineTruth) { $EngineTruth = @{ tiers = @(); notes = @() } }
    $p = @{
        models_dir = $ModelsDir
        spill      = (Get-SpillDir -ModelsDir $ModelsDir)
        files = @(); pull = @(); direct = @(); notes = @()
        total_gb = 0.0; present_gb = 0.0; fetch_gb = 0.0
        profile = $ProfileName
        budgets = $Catalog.profiles.($ProfileName)
    }
    $pQual = Get-PathQualifier -Path $ModelsDir
    if (-not $pQual) {
        # A path with no drive letter in it, so the drive is whatever this is running on.
        # Spill goes beside the models folder and the plan says so out loud.
        $p.notes += 'the models folder has no drive letter in it, so the spill folder goes beside it, on whichever drive that turns out to be'
    }
    elseif (([string]$ModelsDir).TrimEnd('\', '/') -eq $pQual) {
        # The models folder IS the whole drive, so the spill folder sits at its root next to
        # whatever else lives there. Said out loud rather than quietly filed under ..\, which
        # would land the engine's scratch files outside the folder the person chose.
        $p.notes += 'the models folder is the whole drive, so the spill folder goes at its root - your other files on that drive share it'
    }

    # Which video model to take: the caller's answer, or the catalog's pick for this profile. One
    # answer covers TWO files - the boot checkpoint and the video checkpoint have to be the same
    # format, because the engine loads one --quant dit= for the whole session.
    $vm = ([string]$VideoModel).Trim().ToLower()
    $vmOpt = $null
    foreach ($o in @($Catalog.video_model.options)) { if ($o.id -eq $vm) { $vmOpt = $o } }
    if (-not $vmOpt) {
        $vm = [string]$Catalog.video_model.default_for.($ProfileName)
        foreach ($o in @($Catalog.video_model.options)) { if ($o.id -eq $vm) { $vmOpt = $o } }
    }
    if (-not $vmOpt) { $vm = 'heavy'; $p.notes += 'the catalog has no video_model block, so the int8 pair was planned' }
    $p.video_model   = $vm
    $p.video_label   = $(if ($vmOpt) { [string]$vmOpt.label } else { $vm })
    $p.video_warning = $(if ($vmOpt) { [string]$vmOpt.warning } else { '' })
    $p.pull_quant    = @($(if ($vmOpt) { @($vmOpt.pull_quant) } else { @() }))

    $want = @{}
    foreach ($g in @($Goals)) { $want[$g.id] = $true }

    # 1. what must exist for the engine to boot at all
    $rows = @($Catalog.files | Where-Object { $_.role -eq 'boot' })
    # 2. the text encoder the chosen profile names - the wrong file here is "file not found"
    $te = @($Catalog.files | Where-Object { $_.role -eq 'profile' -and @($_.profiles) -contains $ProfileName })
    $rows += $te
    # 3. the goals - resolved back through the catalog, because the caller hands us
    #    its own chosen items and only the catalog knows which files each one adds
    foreach ($g in @($Goals)) {
        $cg = $null
        foreach ($x in @($Catalog.goals)) { if ($x.id -eq $g.id) { $cg = $x } }
        if (-not $cg) {
            $p.notes += ('the catalog has no entry for the goal "' + $g.id + '", so nothing extra was added for it')
            continue
        }
        foreach ($fid in @($cg.adds)) {
            $f = Get-CatalogFile -Catalog $Catalog -Id $fid
            if ($f) { $rows += $f } else { $p.notes += ('goal ' + $cg.id + ' names a file the catalog does not have: ' + $fid) }
        }
    }
    # 4. nothing else: the two video formats sit in the catalog as variant rows and the
    #    answer picked above decides which of each pair is planned.

    $inv = $Machine.inventory
    foreach ($f in $rows) {
        $gb = 0.0
        try { $gb = [double]$f.approx_gb } catch {}
        # A row can name its file three ways: we fetch it (filename), the launcher names files we
        # never fetch (launcher_needs - the x2 upscale weights), or nobody knows yet and the engine
        # will be asked. The plan must never print a vague label where a real name is known.
        $lbl = '(found from the engine)'
        if ($f.filename) { $lbl = [string]$f.filename }
        elseif (@($f.launcher_needs).Count -gt 0) { $lbl = [string](@($f.launcher_needs)[0]) }
        $row = @{
            id   = $f.id
            label = $lbl
            path = $(if ($f.filename) { Join-PlainPath -Dir $ModelsDir -Sub $f.subdir -File $f.filename } else { $ModelsDir })
            route = 'direct'
            state = 'to fetch'
            gb = $gb
            note = [string]$f.note
            tier = $f.pull_tier
            gated = [bool]$f.gated
            discover = [bool]$f.discover_from_engine
            needs = @($(if ($f.launcher_needs) { @($f.launcher_needs) } else { @() }))
        }
        if ($f.variant -and [string]$f.variant -ne $vm) {
            # two formats of the same weights, one answer: the other half of the pair is
            # listed so the plan shows what was NOT taken and why.
            $row.route = 'none'; $row.state = 'not used'; $row.gb = 0
            $row.note = 'not this time - you chose the ' + $vm + ' video model'
            $p.files += $row
            continue
        }
        $known = @($EngineTruth.tiers)
        if ($row.discover) {
            $row.route = 'engine'
            $row.state = 'ask the engine'
            if (-not $Machine.engine.found) { $row.state = 'not fetched' }
        } elseif ($f.enabled -eq $false) {
            $row.route = 'none'; $row.state = 'not used'; $row.gb = 0
        } elseif ($row.tier -and $Machine.engine.found -and ($known.Count -eq 0 -or $known -contains $row.tier)) {
            $row.route = 'pull'
        }
        if ($row.route -eq 'direct' -and (-not $f.hf_repo -or -not $f.hf_path)) {
            # named in the catalog but with no address we have checked - never pretend otherwise
            $row.route = 'none'
            $row.state = 'not fetched'
            $row.note = 'no verified download address in the catalog. ' + [string]$f.note
        }
        $hit = @($inv.present | Where-Object { $_.id -eq $f.id })
        $bad = @($inv.wrong_size | Where-Object { $_.id -eq $f.id })
        if ($row.state -notin @('not used', 'ask the engine', 'not fetched')) {
            if ($bad.Count -gt 0) {
                $row.state = 'wrong size'
                $row.note = 'found ' + $hit[0].gb + ' GB where ~' + $hit[0].expected_gb + ' GB is expected - re-download'
            } elseif ($hit.Count -gt 0) {
                $row.state = 'already here'; $row.gb = $hit[0].gb
                $p.present_gb += $hit[0].gb
            }
        }
        $needFetch = ($row.state -in @('to fetch', 'wrong size'))
        if ($needFetch) { $p.fetch_gb += [double]$f.approx_gb }
        # the total is what THIS setup needs, so a file that is not used or cannot be
        # fetched from here is counted out of it - the sum must not lie about the cost
        if ($row.state -notin @('not used', 'not fetched')) {
            if ($row.state -eq 'already here') { $p.total_gb += $row.gb } else { $p.total_gb += $gb }
        }
        # A tier goes to the engine's own downloader only while something in it is still missing.
        # Offering `tela pull` again on a machine that already holds every file would re-run a
        # download whose only answer is "already there" - the second run should fetch nothing.
        if ($row.route -eq 'pull' -and $needFetch -and $p.pull -notcontains $row.tier) { $p.pull += $row.tier }
        if ($row.route -eq 'direct' -and $needFetch) { $p.direct += $row }
        $p.files += $row
    }

    foreach ($n in @($EngineTruth.notes)) { $p.notes += $n }
    $p.total_gb = [math]::Round($p.total_gb, 1)
    $p.present_gb = [math]::Round($p.present_gb, 1)
    $p.fetch_gb = [math]::Round($p.fetch_gb, 1)
    return $p
}

function Show-Plan {
    param($Plan, $Machine, [array]$Goals)
    $b = $Plan.budgets
    Write-Host ''
    Write-Host '    Here is what I would do. Read it; nothing starts until you say so.' -ForegroundColor White
    Write-Host ''
    Write-Fact 'this machine' $(if ($Machine.gpu.cards.Count -gt 0) { ($Machine.gpu.cards[0].name) + ', ' + $Machine.vram_gb + ' GB VRAM, driver ' + $Machine.gpu.cards[0].driver } else { 'no GPU found' })
    Write-Fact 'memory'      ($Machine.ram.total_gb.ToString() + ' GB installed, ' + $Machine.ram.free_gb.ToString() + ' GB free right now, ' + $Machine.ram.cores.ToString() + ' cores')
    Write-Fact 'profile'     ($Plan.profile + ' - VRAM cap ' + $b.vram + ', RAM budget ' + $b.ram + ', GPU use ' + [string]$b.gpu_limit + '%')
    Write-Fact 'weights go'  $Plan.models_dir
    Write-Fact 'spill goes'  $Plan.spill
    Write-Fact 'you want'    ((@($Goals | ForEach-Object { $_.id }) -join ', '))
    Write-Fact 'video model' ($Plan.video_label + $(if (@($Goals | ForEach-Object { $_.id }) -notcontains 'video') { '   (only matters once video is ticked)' } else { '' }))
    # The same four facts in the log, because the screen above hides them in calm mode and a log that
    # cannot answer "what did it decide and where is it putting them" is not much of a log.
    Write-InstallLog ('this machine: ' + $(if ($Machine.gpu.cards.Count -gt 0) { ($Machine.gpu.cards[0].name) + ', ' + $Machine.vram_gb + ' GB VRAM' } else { 'no GPU found' }))
    Write-InstallLog ('profile: ' + $Plan.profile)
    Write-InstallLog ('models folder: ' + $Plan.models_dir)
    Write-InstallLog ('goals: ' + ((@($Goals | ForEach-Object { $_.id }) -join ', ')) + '   video model: ' + $Plan.video_model)
    if ($Plan.video_model -eq 'heavy' -and [double]$Machine.vram_gb -lt 16 -and $Plan.video_warning) { Write-Warn $Plan.video_warning }
    Write-Host ''
    Write-Host '    Files:' -ForegroundColor White
    Write-InstallLog 'files:'
    if (-not $script:Ui.Verbose) {
        # The row-by-row table is the tallest thing on the screen and the part nobody acts on: every
        # file it lists is either on its way or already here. The three numbers under it - total,
        # on disk, to download - are the ones worth reading, and install-log.txt keeps the table.
        $fetching = @($Plan.files | Where-Object { $_.state -eq 'to fetch' -or $_.state -eq 'wrong size' })
        $here = @($Plan.files | Where-Object { $_.state -eq 'already here' })
        Write-Host ('      ' + $fetching.Count.ToString().PadLeft(2) + ' to download, ' + $here.Count.ToString().PadLeft(2) + ' already on this machine' + $(if (@($Plan.files).Count -ne ($fetching.Count + $here.Count)) { ', ' + (@($Plan.files).Count - $fetching.Count - $here.Count).ToString() + ' not needed' } else { '' })) -ForegroundColor White
        Write-Host '      the full list, file by file, is at the bottom of install-log.txt' -ForegroundColor DarkGray
        Write-Host '      (-Verbose puts the table back on screen)' -ForegroundColor DarkGray
    }
    foreach ($r in $Plan.files) {
        # Every row goes into the log whatever the screen shows - that is where the calm mode's
        # "the full list is at the bottom of install-log.txt" points.
        Write-InstallLog ('  ' + $r.state.PadRight(14) + (('{0:0.#}' -f $r.gb).PadLeft(6)) + ' GB  ' + $r.label + '  [' + $r.route + ']')
        if (-not $script:Ui.Verbose) {
            if ($r.state -eq 'already here' -or $r.state -eq 'not used') { continue }
        }
        $line = '      ' + $r.state.PadRight(14) + (('{0:0.#}' -f $r.gb).PadLeft(6)) + ' GB  ' + $r.label
        $colour = 'Gray'
        if ($r.state -eq 'already here') { $colour = 'DarkGreen'; $line += '   (skip)' }
        elseif ($r.state -eq 'to fetch' -or $r.state -eq 'wrong size') { $colour = 'White'; $line += '   (' + $r.route + ')' }
        elseif ($r.state -eq 'not used') { $colour = 'DarkGray' }
        elseif ($r.state -eq 'not fetched') {
            $colour = 'Yellow'
            if (@($r.needs).Count -gt 0) { $line += '   our launcher looks for these; they arrive outside this installer - docs\INSTALL.md' }
            else { $line += '   the engine names these files, and no engine is installed yet' }
        }
        Write-Host $line -ForegroundColor $colour
        for ($k = 1; $k -lt @($r.needs).Count; $k++) {
            # one button, more than one file: name the rest instead of hiding them in a note
            Write-Host ((' ' * 28) + 'and ' + [string]$r.needs[$k]) -ForegroundColor $colour
        }
    }
    Write-Host ''
    # These three are the only numbers on the screen a person decides with, so they are printed by
    # hand in both modes rather than through Write-Fact, which -Verbose alone lets through.
    $nTotal = '      total   ' + $Plan.total_gb.ToString() + ' GB for everything this setup needs'
    $nHere  = '      already ' + $Plan.present_gb.ToString() + ' GB of that is on this machine already'
    $nGet   = '      to get  ' + $Plan.fetch_gb.ToString() + ' GB'
    if ($Plan.pull.Count -gt 0) {
        $qTxt = ''
        if (@($Plan.pull_quant).Count -gt 0) { $qTxt = '  with ' + ((@($Plan.pull_quant) | ForEach-Object { '--quant ' + $_ }) -join ' ') }
        $nGet += '   (the engine pulls ' + (@($Plan.pull) -join ', ') + $qTxt + ')'
    }
    $dv = Get-DriveFree -Path $Plan.models_dir -Disks $Machine.disks
    if ($dv.ok) {
        $reserve = 20.0
        $headroom = 10.0
        if ($Machine.catalog -and $Machine.catalog.disk.spill_reserve_gb) { $reserve = [double]$Machine.catalog.disk.spill_reserve_gb }
        if ($Machine.catalog -and $Machine.catalog.disk.headroom_gb) { $headroom = [double]$Machine.catalog.disk.headroom_gb }
        $after = [math]::Round($dv.free_gb - $Plan.fetch_gb - $reserve, 1)
        Write-Host ('      room    ' + $dv.free_gb.ToString() + ' GB free on ' + $dv.letter + ', about ' + $after.ToString() + ' GB after the download') -ForegroundColor White
        if ($after -lt $headroom) { Write-Warn ('that leaves ' + $after.ToString() + ' GB for finished videos and the engine''s spill files, under the ' + $headroom.ToString() + ' GB worth keeping. A bigger drive or fewer goals would be kinder - this one still works.') }
    } else {
        Write-Host ('      room    ' + $dv.note) -ForegroundColor DarkGray
    }
    Write-Host $nTotal -ForegroundColor White
    Write-Host $nHere  -ForegroundColor White
    Write-Host $nGet   -ForegroundColor Cyan
    foreach ($n in $Plan.notes) { Write-Warn $n }
    if ($script:Ui.Verbose) {
        # The four lines above already carry the drive arithmetic, in both modes. Under -Verbose the
        # older block is kept as well, because this is the screen somebody reads over a shoulder and
        # the free-space figure was printed in its own words long before the calm mode existed.
        $reserve = 20.0
        $headroom = 10.0
        if ($Machine.catalog -and $Machine.catalog.disk.spill_reserve_gb) { $reserve = [double]$Machine.catalog.disk.spill_reserve_gb }
        if ($Machine.catalog -and $Machine.catalog.disk.headroom_gb) { $headroom = [double]$Machine.catalog.disk.headroom_gb }
        if ($dv.ok) {
            $what = 'drive ' + $dv.letter
            Write-Fact $what ($dv.free_gb.ToString() + ' GB free now, about ' + $after.ToString() + ' GB free afterwards')
        } else {
            Write-Warn ('free space after the download cannot be worked out - ' + $dv.note)
        }
    }
    return $true
}

function Approve-Plan {
    <# The single approval. y starts, e goes back to the goals, anything else stops
       without touching the machine. #>
    param($Plan)
    Write-Host ''
    if ($script:Ui.DryRun) {
        Write-Say '-DryRun was given, so this is where it stops: no downloads, no changes.' 'Cyan'
        return $false
    }
    $speed = 0.0
    if ($script:Ui.Auto) {
        # Under -Auto nobody is asked how fast their internet is, so the line below is labelled as
        # the guess it is - a typical line - rather than an answer somebody typed. The fetch step
        # prints the real throughput the moment the first file starts moving.
        if ($Plan.fetch_gb -gt 0) {
            $mins = [math]::Round(($Plan.fetch_gb * 1024) / 30 / 60, 0)
            $est = if ($mins -ge 60) { ('{0:0.#} hours' -f ($mins / 60)) } else { ($mins.ToString() + ' minutes') }
            Write-Fact 'expect' ('about ' + $est + ' on a typical line, and it resumes if you stop it')
        }
        Write-Decide 'start' 'yes' 'install.bat -Ask shows this plan and waits for you'
        Write-InstallLog 'plan approval: y (no questions: -Auto)'
        return 'y'
    }
    $s = Read-Answer 'How fast is your internet, in MB per second? (a fibre line is 20-100)' '30' 'speed'
    if (-not [double]::TryParse(($s -replace '[^\d.]'), [ref]$speed)) { $speed = 30 }
    if ($Plan.fetch_gb -gt 0 -and $speed -gt 0) {
        $mins = [math]::Round(($Plan.fetch_gb * 1024) / $speed / 60, 0)
        $est = if ($mins -ge 60) { ('{0:0.#} hours' -f ($mins / 60)) } else { ($mins.ToString() + ' minutes') }
        Write-Fact 'expect' ('about ' + $est + ' at ' + $speed + ' MB/s, and it resumes if you stop it')
    }
    $ans = 'n'
    if ($script:Ui.AutoYes) {
        Write-Say '(assumed yes: -Yes approved this plan)' 'DarkGray'
        $script:Ui.Assumed += 'plan approval'
        $ans = 'y'
    } else {
        $ans = Read-Choice 'Start?  [y/N/e(dit the goals)]' 'n'
    }
    Write-InstallLog ("plan approval: " + $ans)
    return $ans
}

if ($MyInvocation.InvocationName -eq '.') { } else {
    Write-Host 'plan.ps1 is dot-sourced by install.ps1; run install.ps1 instead.'
}
