# ---------------------------------------------------------------------------
#  Telamisu bootstrap - verify module
#
#  Answers one question in plain words: does this installation actually work?
#  Used by step 11 of the install, and on its own via install.ps1 -Verify, which
#  changes nothing.
#
#  What counts as proof, in order of honesty:
#    - the engine's own `tela doctor` (exit code is the verdict, output is the detail)
#    - the sidecar answering on its loopback port
#    - the engine port accepting a connection
#  A service that is simply not started is reported as "not running", never as a
#  failure - the verify step runs before anything has been launched.
# ---------------------------------------------------------------------------

function Test-LoopbackPort {
    param([int]$Port, [int]$TimeoutMs = 700)
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $a = $c.BeginConnect('127.0.0.1', $Port, $null, $null)
        $waited = $a.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($waited -and $c.Connected) { $c.EndConnect($a); return $true }
        return $false
    } catch { return $false } finally { $c.Close() }
}

function Invoke-LoopbackGet {
    param([string]$Url, [int]$TimeoutSec = 4)
    $old = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec $TimeoutSec -ErrorAction Stop
        return @{ ok = ($r.StatusCode -ge 200 -and $r.StatusCode -lt 400); body = ("$($r.Content)" -replace '\s+', ' ').Trim() }
    } catch {
        return @{ ok = $false; body = $_.Exception.Message }
    } finally { $ProgressPreference = $old }
}

function Get-VerifyReport {
    <# Rows: @{ label; verdict = 'ok'|'no'|'note'; detail } #>
    param($Machine, $Catalog, [string]$ModelsDir, [string]$Profile, [string]$RepoRoot)
    $rows = @()
    if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent $PSScriptRoot }

    # 1. the four things the launcher passes on every start
    $names = @{
        'diffusion_models' = [string]$Catalog.profiles.($Profile).text_encoder
    }
    $need = @()
    $alts = @()
    foreach ($f in @($Catalog.files)) {
        if ($f.role -ne 'boot' -or -not $f.filename) { continue }
        if ($f.variant) {
            # the boot checkpoint exists in two formats and a machine ever installs one of them,
            # so the pair is checked as alternatives: whatever is on disk is the right answer.
            $alts += @{ sub = $f.subdir; name = $f.filename; label = $f.filename; which = [string]$f.variant }
        } else {
            $need += @{ sub = $f.subdir; name = $f.filename; label = $f.filename }
        }
    }
    $te = Get-CatalogFile -Catalog $Catalog -Id ('te.' + $(if ($Profile -eq 'dedicated') { 'int8' } else { 'int4' }))
    if ($te -and $te.filename) { $need += @{ sub = $te.subdir; name = $te.filename; label = ($te.filename + '  (text encoder for ' + $Profile + ')') } }
    foreach ($n in $need) {
        $hit = $null
        try {
            $hit = @(Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter $n.name -ErrorAction SilentlyContinue)
        } catch {}
        if ($hit -and $hit.Count -gt 0) {
            $rows += @{ label = $n.label; verdict = 'ok'; detail = ([math]::Round(($hit[0].Length / 1GB), 2).ToString() + ' GB') }
        } else {
            $v = 'no'
            if ($n.name -match 'vae') { $v = 'note' }      # the server only warns about the VAEs
            $rows += @{ label = $n.label; verdict = $v; detail = 'not under ' + $ModelsDir }
        }
    }
    if (@($alts).Count -gt 0) {
        $have = @(); $haveVar = @{}
        foreach ($a in $alts) {
            $hit = @()
            try { $hit = @(Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter $a.name -ErrorAction SilentlyContinue) } catch {}
            if ($hit.Count -gt 0) {
                $txt = ($a.which + ': ' + $a.name + ' (' + [math]::Round(($hit[0].Length / 1GB), 2).ToString() + ' GB)')
                $have += $txt
                $haveVar[$a.which] = $txt
            }
        }
        if ($have.Count -eq 1) {
            $rows += @{ label = 'the boot checkpoint (one format is enough)'; verdict = 'ok'; detail = $have[0] }
        } elseif ($have.Count -gt 1) {
            $rows += @{ label = 'both boot formats are installed'; verdict = 'note'; detail = ('hub\profile.txt line 2 decides: ' + ($have -join '  |  ')) }
        } else {
            $names = @($alts | ForEach-Object { $_.name })
            $rows += @{ label = 'the boot checkpoint'; verdict = 'no'; detail = ('neither of these is under ' + $ModelsDir + ': ' + ($names -join ', ')) }
        }
    }

    # 2. the engine's own verdict
    if ($Machine.engine.found) {
        $out = ''
        $code = 1
        # Its warnings arrive on stderr, and Windows PowerShell reads a stderr line as a fatal error
        # under $ErrorActionPreference = 'Stop'. Without the loosening below an engine that is
        # perfectly healthy but talkative would land in the catch, keep $code at 1, and be reported
        # as failing its own doctor - a wrong verdict on the one screen people trust to be true.
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $out = (& $Machine.engine.exe doctor 2>&1 | Out-String)
            $code = $LASTEXITCODE
        } catch { $out = $_.Exception.Message }
        finally { $ErrorActionPreference = $prevEap }
        if ($null -eq $code) { $code = 1 }
        $tail = (@($out -split "`r?`n" | Where-Object { $_ -ne '' }) | Select-Object -Last 6) -join ' | '
        if ($code -eq 0) { $rows += @{ label = 'tela doctor'; verdict = 'ok'; detail = 'exit 0' } }
        else { $rows += @{ label = 'tela doctor'; verdict = 'no'; detail = ('exit ' + $code + ' - ' + $tail) } }
    } else {
        $rows += @{ label = 'tela doctor'; verdict = 'no'; detail = 'no engine found - see step 6 of install.ps1' }
    }

    # 3. the saved profile, and the file it is saved in
    $pf = Join-Path $RepoRoot 'hub\profile.txt'
    if (Test-Path -LiteralPath $pf) {
        $got = ((Get-Content -LiteralPath $pf -TotalCount 1) -replace '^\s+|\s+$', '')
        if ($got -eq $Profile) { $rows += @{ label = 'hub\profile.txt'; verdict = 'ok'; detail = $got } }
        else { $rows += @{ label = 'hub\profile.txt'; verdict = 'no'; detail = ('says "' + $got + '" - what this run picked is "' + $Profile + '"') } }
        $plines = @((Get-Content -LiteralPath $pf -ErrorAction SilentlyContinue) | ForEach-Object { ($_ -replace '^\s+|\s+$', '') } | Where-Object { $_ })
        $d2 = $(if ($plines.Count -gt 1) { $plines[1].ToLower() } else { '' })
        # The answer is only worth anything if the file it points at is really there - people move a
        # models folder between PCs (docs/INSTALL.md tells them to), and then line 2 can lie.
        $wantVar = $(if ($d2 -eq 'w4a8') { 'light' } elseif ($d2 -eq 'int8') { 'heavy' } else { '' })
        $fmtName = @{ light = 'the 11 GB four-bit video model'; heavy = 'the 19.5 GB int8 video model' }
        if ($wantVar -and $haveVar -and $haveVar.Count -gt 0) {
            if ($haveVar.ContainsKey($wantVar)) {
                $rows += @{ label = 'which video model boots'; verdict = 'ok'
                            detail = ('profile.txt asks for ' + $fmtName[$wantVar] + ' and that file is there - ' + $haveVar[$wantVar]) }
            } else {
                $inst = @($haveVar.Keys | ForEach-Object { $fmtName[$_] }) -join ' and '
                $rows += @{ label = 'which video model boots'; verdict = 'no'
                            detail = ('profile.txt asks for ' + $fmtName[$wantVar] + ' but it is not under ' + $ModelsDir +
                                      ' - only ' + $inst + ' is there. Run install.bat again and pick the model you actually have.') }
            }
        }
        elseif ($d2 -eq 'w4a8') { $rows += @{ label = 'which video model boots'; verdict = 'note'; detail = 'the 11 GB four-bit pair (--quant dit=w4a8)' } }
        elseif ($d2 -eq 'int8') { $rows += @{ label = 'which video model boots'; verdict = 'note'; detail = 'the 19.5 GB int8 pair (--quant dit=int8)' } }
        elseif ($plines.Count -gt 1) { $rows += @{ label = 'which video model boots'; verdict = 'note'; detail = ('second line of profile.txt says "' + $plines[1] + '", which is not a model this launcher can boot') } }
        else { $rows += @{ label = 'which video model boots'; verdict = 'note'; detail = 'no second line in profile.txt, so the launcher picks from the card and from what is on disk' } }
    } else {
        $rows += @{ label = 'hub\profile.txt'; verdict = 'note'; detail = ('not written yet, so the launcher defaults to dedicated; what this run picked is ' + $Profile) }
    }

    # 4. is anything listening on the two loopback ports
    $sidecar = Test-LoopbackPort -Port 8796
    $enginep = Test-LoopbackPort -Port 8765
    if ($sidecar) {
        $h = Invoke-LoopbackGet -Url 'http://127.0.0.1:8796/healthz'
        $rows += @{ label = 'sidecar :8796'; verdict = $(if ($h.ok) { 'ok' } else { 'no' }); detail = $h.body }
    } else {
        $rows += @{ label = 'sidecar :8796'; verdict = 'note'; detail = 'not running - start it with hub\telamisu.bat' }
    }
    if ($enginep) { $rows += @{ label = 'engine :8765'; verdict = 'ok'; detail = 'accepting connections on loopback' } }
    else { $rows += @{ label = 'engine :8765'; verdict = 'note'; detail = 'not running, which is normal before the first start' } }

    # 5. room left for spill and finished videos
    $q = (Split-Path -Qualifier $ModelsDir) + '\'
    foreach ($d in @($Machine.disks)) {
        if ($d.root -eq $q) {
            $v = 'ok'
            if ($d.free_gb -lt 20) { $v = 'no' } elseif ($d.free_gb -lt 60) { $v = 'note' }
            $mt = $d.media
            if ($mt -eq 'hdd') { $mt = 'spinning disk' }
            elseif ($mt -eq 'nvme') { $mt = 'NVMe' }
            elseif ($mt -eq 'ssd') { $mt = 'SSD' }
            elseif ($mt -eq 'usb') { $mt = 'USB drive' }
            $rows += @{ label = 'free space ' + $d.root; verdict = $v; detail = ($d.free_gb.ToString() + ' GB free, ' + $mt) }
        }
    }

    # 6. ComfyUI. The two still-image buttons are its, and this installer only ever looks for it,
    #    never adds it. On the test PC the video half worked and the page's image mode answered
    #    503 weeks later with nothing said at install time - so the absence is a note here, and a
    #    note on the Done screen. Only when the probe actually asked: a machine table that was
    #    never probed does not invent a row.
    if ($Machine.comfy) {
        if ([bool]$Machine.comfy.found) {
            $rows += @{ label = 'ComfyUI (image buttons)'; verdict = 'ok'; detail = 'found at ' + (@($Machine.comfy.paths)[0]) }
        } else {
            $rows += @{ label = 'ComfyUI (image buttons)'; verdict = 'note'; detail = 'not found - the image buttons need it and stay grey until it is added: docs\INSTALL.md section 10 (video is unaffected)' }
        }
    }
    return $rows
}

function Show-VerifyReport {
    param([array]$Rows)
    Write-Host ''
    Write-Host '    Checks:' -ForegroundColor White
    $bad = 0
    foreach ($r in @($Rows)) {
        $mark = 'ok '
        $colour = 'DarkGreen'
        if ($r.verdict -eq 'no') { $mark = 'NO '; $colour = 'Red'; $bad++ }
        elseif ($r.verdict -eq 'note') { $mark = '-- '; $colour = 'DarkGray' }
        if ($r.label.Length -gt 52) {
            # model filenames are longer than a comfortable column, so the reason goes below
            Write-Host ('      ' + $mark + $r.label) -ForegroundColor $colour
            Write-Host ('          ' + $r.detail) -ForegroundColor $colour
        } else {
            Write-Host ('      ' + $mark + $r.label.PadRight(54) + $r.detail) -ForegroundColor $colour
        }
    }
    Write-Host ''
    return $bad
}

function Get-FolderSize {
    param([string]$Path)
    $bytes = 0; $count = 0
    try {
        $kids = @(Get-ChildItem -LiteralPath $Path -Recurse -File -ErrorAction SilentlyContinue)
        $count = $kids.Count
        if ($count) { $bytes = ($kids | Measure-Object -Property Length -Sum).Sum }
    } catch {}
    return @{ files = $count; gb = [math]::Round(($bytes / 1GB), 2) }
}

function Remove-InstallerFootprint {
    <# -Uninstall. Honest, not magic. This deletes the small files this installer itself wrote, and
       nothing else. It used to offer the spill folder too, which was a lie of a promise: the
       installer never creates that folder, the engine does, and it is where a render puts what does
       not fit in memory - so deleting it could have taken finished work that this installer had
       never touched. Folders are now listed with their sizes and left alone, and a file that will
       not delete because something has it open is reported as still there rather than logged as
       gone. #>
    param([string]$RepoRoot, [string]$ModelsDir, [string]$SpillDir)
    $mine = @()
    $mine += @{ path = (Join-Path $RepoRoot 'hub\profile.txt'); what = 'the saved profile this installer wrote' }
    $mine += @{ path = (Join-Path $RepoRoot 'tela-home.txt');   what = 'the engine home this installer wrote' }
    $mine += @{ path = (Join-Path $RepoRoot 'models-dir.txt');  what = 'the models folder this installer recorded, so the launcher knows where the weights are' }
    $mine += @{ path = (Join-Path $RepoRoot 'install-log.txt'); what = 'the log of what this installer did'; keep = $true }
    $mine += @{ path = (Join-Path $RepoRoot 'install-run.log'); what = 'everything the commands above printed, kept for when something failed'; keep = $true }
    Write-Host ''
    Write-Say 'What this installer put on this machine:' 'White'
    foreach ($m in @($mine)) {
        if (-not (Test-Path -LiteralPath $m.path)) { continue }
        Write-Host ('      ' + $m.path) -ForegroundColor White
        Write-Host ('          ' + $m.what + $(if ($m.keep) { ' - kept, so there is a record of this' } else { '' })) -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Say 'Folders on this machine that other programs made. Listed, never deleted:' 'White'
    Write-Host ('      engine:  ' + $(if ($env:TELA_HOME) { $env:TELA_HOME } else { 'the folder holding bin\tela.exe' })) -ForegroundColor DarkGray
    $mrow = '      models:  ' + $ModelsDir
    if ($ModelsDir -and (Test-Path -LiteralPath $ModelsDir)) {
        $mf = Get-FolderSize -Path $ModelsDir
        $mrow += '   (' + $mf.files + ' files, ' + $mf.gb + ' GB)'
    }
    Write-Host $mrow -ForegroundColor DarkGray
    if ($SpillDir -and (Test-Path -LiteralPath $SpillDir)) {
        $sf = Get-FolderSize -Path $SpillDir
        Write-Host ('      spill:   ' + $SpillDir + '   (' + $sf.files + ' files, ' + $sf.gb + ' GB)') -ForegroundColor DarkGray
        Write-Say 'the engine made that folder, not this installer, so it stays. Delete it yourself if you want it gone.' 'DarkGray'
    }
    Write-Host ''
    if (-not (Test-Yes 'Delete the files listed above?' $false 'uninstall_confirm')) { Write-Say 'Left everything alone.'; return }
    $gone = @(); $stuck = @()
    foreach ($m in @($mine)) {
        if ($m.keep) { continue }
        if (-not (Test-Path -LiteralPath $m.path)) { continue }
        Remove-Item -LiteralPath $m.path -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $m.path) {
            $stuck += $m.path
            Write-InstallLog ('could not delete ' + $m.path)
        } else {
            $gone += $m.path
            Write-InstallLog ('deleted ' + $m.path)
        }
    }
    if ($stuck.Count) {
        Write-Warn ('these are still there - something most likely has them open: ' + ($stuck -join ', '))
        Write-Say 'Anything else on that list is gone. The engine, your model files and the spill folder were never ours to delete.' 'Yellow'
    } else {
        Write-Say 'Those are gone. Your downloads, the engine and its spill folder are untouched.' 'Green'
    }
}

if ($MyInvocation.InvocationName -eq '.') { } else {
    Write-Host 'verify.ps1 is dot-sourced by install.ps1; run install.ps1 instead.'
}
