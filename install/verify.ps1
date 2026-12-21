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
        else { $rows += @{ label = 'hub\profile.txt'; verdict = 'no'; detail = ('says "' + $got + '" but this machine measured "' + $Profile + '"') } }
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
        $rows += @{ label = 'hub\profile.txt'; verdict = 'note'; detail = ('not written yet, so the launcher defaults to dedicated; measured ' + $Profile) }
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

function Remove-InstallerFootprint {
    <# -Uninstall. Honest, not magic: lists what THIS installer created, with sizes,
       and deletes only the ones you confirm. The engine and the weights are
       third-party installs and are only ever reported, never touched. #>
    param([string]$RepoRoot, [string]$ModelsDir, [string]$SpillDir)
    $mine = @()
    $mine += @{ path = (Join-Path $RepoRoot 'hub\profile.txt'); ours = $true;  what = 'the saved profile this installer wrote' }
    $mine += @{ path = (Join-Path $RepoRoot 'tela-home.txt');  ours = $true;  what = 'the engine home this installer wrote' }
    $mine += @{ path = (Join-Path $RepoRoot 'install-log.txt'); ours = $true; what = 'the log of what this installer did' }
    if ($SpillDir) { $mine += @{ path = $SpillDir; ours = $true; what = 'spill files this folder was created for' } }
    Write-Host ''
    Write-Say 'What this installer put on this machine:' 'White'
    foreach ($m in @($mine)) {
        if (-not (Test-Path -LiteralPath $m.path)) { continue }
        $size = ''
        if (Test-Path -LiteralPath $m.path -PathType Container) {
            $bytes = 0
            try { $bytes = (@(Get-ChildItem -LiteralPath $m.path -Recurse -File -ErrorAction SilentlyContinue) | Measure-Object -Property Length -Sum).Sum } catch {}
            $size = '   ' + [math]::Round(($bytes / 1GB), 2) + ' GB'
        }
        Write-Host ('      ' + $m.path + $size) -ForegroundColor White
        Write-Host ('          ' + $m.what) -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Say 'The engine and the model files are third-party installs. Deleting those is yours to do:' 'White'
    Write-Host ('      engine:  ' + $(if ($env:TELA_HOME) { $env:TELA_HOME } else { 'the folder holding bin\tela.exe' })) -ForegroundColor DarkGray
    Write-Host ('      models:  ' + $ModelsDir) -ForegroundColor DarkGray
    if (-not (Test-Yes 'Delete the files above?' $false 'uninstall_confirm')) { Write-Say 'Left everything alone.'; return }
    foreach ($m in @($mine)) {
        if (-not (Test-Path -LiteralPath $m.path)) { continue }
        if ($m.path -eq (Join-Path $RepoRoot 'install-log.txt')) { continue }   # keep the record of the uninstall
        Remove-Item -LiteralPath $m.path -Recurse -Force -ErrorAction SilentlyContinue
        Write-InstallLog ('deleted ' + $m.path)
    }
    Write-Say 'Those are gone. Your downloads and the engine are untouched.' 'Green'
}

if ($MyInvocation.InvocationName -eq '.') { } else {
    Write-Host 'verify.ps1 is dot-sourced by install.ps1; run install.ps1 instead.'
}
