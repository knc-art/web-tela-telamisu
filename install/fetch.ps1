# ---------------------------------------------------------------------------
#  Telamisu bootstrap - fetch module
#
#  Does the downloading, and nothing else. Two routes, both the user's own machine
#  talking to the vendor:
#
#    pull    `tela pull <tier> --yes --gpu auto`   - the engine fetches and verifies
#    direct  Hugging Face resolve URL, via curl.exe / BITS / Invoke-WebRequest
#
#  Rules:
#    - every command is printed before it runs.
#    - an HF_TOKEN, if you have one in your environment, is passed as an argument to
#      the downloader and never written to disk and never printed: the line shown has
#      <HF_TOKEN> where the secret would be.
#    - bytes land in <file>.part and are renamed only after the size checks out, so
#      Ctrl-C in the middle costs nothing: the next run resumes that file.
# ---------------------------------------------------------------------------

function Get-Downloader {
    <# curl.exe ships with Windows 10 1803 and later; BITS is the next best thing
       because it also resumes. Invoke-WebRequest is the last resort - it cannot. #>
    $c = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($c) { return @{ name = 'curl'; path = [string]$c.Source } }
    try {
        if (Get-Module -ListAvailable -Name BitsTransfer) { return @{ name = 'bits'; path = '' } }
        Import-Module BitsTransfer -ErrorAction SilentlyContinue
        if (Get-Command Start-BitsTransfer -ErrorAction SilentlyContinue) { return @{ name = 'bits'; path = '' } }
    } catch {}
    return @{ name = 'iwr'; path = '' }
}

function Enable-Tls12 {
    <# Windows PowerShell 5.1 does not offer TLS 1.2 unless somebody asks for it, and both sites this
       installer needs - GitHub for the engine, Hugging Face for the weights - stopped accepting the
       older handshakes years ago. Without this a perfectly good machine fails on its very first
       download with a sentence about trust relationships, which reads exactly like a broken internet
       and sends a person off to reboot the router. #>
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch { }
}

function Test-ScriptBody {
    <# Is this text something a shell can be asked to run? A blocked or redirected request often
       answers 200 with a login page, a proxy notice or a captcha, and handing that to a shell
       produces forty lines of parser errors that mean "you are not online". Say that instead. #>
    param([string]$Text)
    $t = ("$Text").TrimStart([char]0xFEFF, ' ', "`t", "`r", "`n").ToLower()
    if (-not $t) { return $false }
    if ($t.StartsWith('<')) { return $false }
    if ($t.Contains('<!doctype html') -or $t.Contains('<html')) { return $false }
    return ($t -match '(param\(|function |write-host|\$[a-z_]|#)')
}

function Save-RemoteScript {
    <# Fetch somebody else's setup script to a file and look at it before a shell touches it, instead
       of piping a URL straight into a command. Two things this buys: when it fails we know which half
       failed, and the second half can be re-run by hand from a file that is already on disk.
       Returns @{ ok; why; path; bytes }. #>
    param([string]$Url, [string]$OutPath)
    Enable-Tls12
    $out = @{ ok = $false; why = ''; path = $OutPath; bytes = 0 }
    try {
        $dir = Split-Path -Parent $OutPath
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Invoke-WebRequest -Uri $Url -OutFile $OutPath -UseBasicParsing -ErrorAction Stop | Out-Null
        try { $out.bytes = [long](Get-Item -LiteralPath $OutPath).Length } catch { $out.bytes = 0 }
        if ($out.bytes -lt 40) {
            $out.why = 'it came back with almost nothing in it (' + [string]$out.bytes + ' bytes), so there was nothing to run. The address may have moved.'
            return $out
        }
        $body = ''
        try { $body = Get-Content -LiteralPath $OutPath -Raw -ErrorAction Stop } catch { $body = '' }
        if (-not (Test-ScriptBody -Text $body)) {
            $out.why = 'that address gave back a web page rather than a script. Open it in a browser and read what it says - ' + $Url
            return $out
        }
        $out.ok = $true
        return $out
    } catch {
        $out.why = $_.Exception.Message
        return $out
    }
}

function Resolve-HfUrl {
    param($Row, $Catalog)
    $f = $null
    foreach ($x in @($Catalog.files)) { if ($x.id -eq $Row.id) { $f = $x } }
    if (-not $f -or -not $f.hf_repo -or -not $f.hf_path) { return '' }
    return ('https://huggingface.co/' + $f.hf_repo + '/resolve/main/' + $f.hf_path)
}

function Update-PullCommands {
    <# One printed block, one yes, then they run in order. Asking per tier would be
       five identical questions in a row, which is how installers get said yes to
       without being read. #>
    param([array]$Tiers, [string]$Exe, [array]$Quant, [string]$ModelsDir)
    $qflags = ''
    foreach ($q in @($Quant)) { if ($q) { $qflags += ' --quant ' + $q } }
    $mflag = ''
    if ($ModelsDir) { $mflag = ' --models "' + $ModelsDir.TrimEnd('\') + '"' }
    $lines = @()
    foreach ($t in $Tiers) {
        # --gpu auto alone would pick a pack by card generation (nvfp4 on the newest cards,
        # which this launcher cannot boot), so an explicit --quant always goes with it.
        $lines += ('"' + $Exe + '" pull ' + $t + ' --yes --gpu auto' + $mflag + $qflags)
    }
    Write-Host ''
    Write-Say 'The engine downloads its own weights and checks their checksums. It would run:' 'White'
    foreach ($l in $lines) { Write-Host ('      ' + $l) -ForegroundColor Yellow }
    if ($qflags) { Write-Say 'The --quant flags are the video model you picked, so it fetches exactly those files and no others.' 'DarkGray' }
    if ($mflag) { Write-Say 'The --models flag points the download at the folder you chose above.' 'DarkGray' }
    Write-Say 'Your machine talks to the model host directly. We store no copy of any of it.' 'DarkGray'
    $script:Ui.Commands += @{ title = 'engine pull'; command = ($lines -join '  ;  '); run = $false }
    $go = $false
    if ($script:Ui.DryRun) { Write-Say '(dry run: shown, not run)' 'DarkGray' }
    elseif ($script:Ui.AutoYes) { Write-Say '(assumed yes: this is what -Yes agreed to)' 'DarkGray'; $go = $true; $script:Ui.Assumed += 'engine pull' }
    else { $go = Test-Yes 'Run those now?' $true 'pull_consent' }
    if (-not $go) { Write-Say 'Skipped. The lines are in install-log.txt to paste later.' 'DarkGray'; return $false }
    # Run exactly the line that was printed, in a child shell, the way every other command in this
    # installer is run. Doing it with Invoke-Expression instead would evaluate the line as an
    # *expression*, and "C:\some path\tela.exe" pull video --yes is not an expression - it stops,
    # complaining about the word pull, and not one weight ever downloads. As a command line, which
    # is what it was written to be, it runs; and it pastes into a terminal unchanged.
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $ps)) { $ps = 'powershell.exe' }
    $allOk = $true
    foreach ($l in $lines) {
        Write-InstallLog ('RUN: ' + $l)
        # A real tool writes progress and notices to stderr - curl's progress bar, winget's
        # banners, the engine's own log. Under $ErrorActionPreference = 'Stop' Windows PowerShell
        # turns one such line into a fatal NativeCommandError, which would end the install in the
        # middle of a download that is going fine. Loosen it for the child's duration and judge
        # the command by its exit code, the only honest signal a native program gives.
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & $ps -NoProfile -ExecutionPolicy Bypass -Command $l
            $code = $LASTEXITCODE
        } catch { $code = 1; Write-Warn "could not run it: $($_.Exception.Message)" }
        finally { $ErrorActionPreference = $prevEap }
        if ($null -eq $code) { $code = 1 }
        if ($code -ne 0) { Write-Warn ("that pull exited with code " + $code); $allOk = $false }
        Write-InstallLog ("exit code " + $code + " (" + $l + ")")
    }
    $entry = $script:Ui.Commands[$script:Ui.Commands.Count - 1]
    $entry.run = $true
    return $allOk
}

function Start-DirectDownload {
    param($Row, $Catalog, [string]$ModelsDir)
    $url = Resolve-HfUrl -Row $Row -Catalog $Catalog
    if (-not $url) {
        $cf = $null
        foreach ($x in @($Catalog.files)) { if ($x.id -eq $Row.id) { $cf = $x } }
        $where = 'the page named in install/catalog.json'
        if ($cf -and $cf.url) { $where = [string]$cf.url }
        Write-Warn ('no verified download address for ' + $Row.label + ', so nothing was fetched. Its page: ' + $where)
        return $false
    }
    $dest = $Row.path
    $dir  = Split-Path -Parent $dest
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Write-InstallLog ('created folder ' + $dir)
    }
    $part = $dest + '.part'
    $tool = Get-Downloader
    $token = ''
    if ($env:HF_TOKEN) { $token = $env:HF_TOKEN }
    $shown = 'curl.exe -L --fail --retry 3 -C - -o "' + $part + '" "' + $url + '"'
    if ($tool.name -eq 'bits') { $shown = 'Start-BitsTransfer -Source "' + $url + '" -Destination "' + $part + '"' }
    elseif ($tool.name -eq 'iwr') { $shown = 'Invoke-WebRequest -Uri "' + $url + '" -OutFile "' + $part + '" -UseBasicParsing' }
    if ($token) { $shown += '   (-H "Authorization: Bearer <HF_TOKEN>", from your environment, not printed)' }
    Write-Host ''
    Write-Say ($Row.label + '   ~' + $Row.gb + ' GB') 'White'
    Write-Host ('      ' + $url) -ForegroundColor DarkGray
    # The exact line, on the screen, before it runs - the rule every command here follows.
    # Whatever the token turns out to be, this is the place it must not appear, so the
    # placeholder above is the only form of it anyone ever sees.
    Write-Host ('      ' + $shown) -ForegroundColor DarkGray
    if ($tool.name -ne 'curl') { Write-Say ('(curl.exe not found, using ' + $tool.name + ')') 'DarkGray' }
    Write-InstallLog ('GET ' + $url + ' -> ' + $dest + ' [' + $tool.name + ']')

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $ok = $false
    # Same reason as in Update-PullCommands: curl writes its progress bar to stderr, and under
    # 'Stop' that is a fatal error rather than a progress bar. Its exit code decides.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
    if ($tool.name -eq 'curl') {
        $cargs = @('-L', '--fail', '--retry', '3', '--continue-at', '-', '--progress-bar', '-o', $part, $url)
        if ($token) { $cargs = @('-H', ('Authorization: Bearer ' + $token)) + $cargs }
        & $tool.path @cargs
        $ok = ($LASTEXITCODE -eq 0)
        if (-not $ok) { Write-Warn ('curl exited with code ' + $LASTEXITCODE) }
    } elseif ($tool.name -eq 'bits') {
        if ($token) { Write-Warn 'BITS cannot carry your HF_TOKEN, so a licence-gated repository needs curl.exe; trying anyway in case this one is open' }
        try {
            Start-BitsTransfer -Source $url -Destination $part
            $ok = $true
        } catch { Write-Warn ("BITS failed: $($_.Exception.Message)") }
    } else {
        Write-Warn 'this machine has no curl and no BITS, so an interrupted download cannot resume'
        try {
            $h = @{}
            if ($token) { $h['Authorization'] = ('Bearer ' + $token) }
            Invoke-WebRequest -Uri $url -OutFile $part -UseBasicParsing @h
            $ok = $true
        } catch { Write-Warn ("download failed: $($_.Exception.Message)") }
    }
    } finally { $ErrorActionPreference = $prevEap }
    $sw.Stop()
    if (-not $ok) { Write-Say ('left in ' + $part + ' - run install.bat again and it resumes from where it stopped.') 'Yellow'; return $false }

    if (-not (Test-Path -LiteralPath $part)) { Write-Warn 'the downloader reported success but wrote no file'; return $false }
    $len = (Get-Item -LiteralPath $part).Length
    $want = ([double]$Row.gb) * 1GB
    $tol = 0.03
    try { if ($Catalog.size_tolerance) { $tol = [double]$Catalog.size_tolerance } } catch {}
    $secs = [math]::Max(1, [math]::Round($sw.Elapsed.TotalSeconds, 0))
    $rate = [math]::Round(($len / 1MB) / $secs, 1)
    if ($want -gt 0 -and [math]::Abs($len - $want) / $want -gt $tol) {
        Write-Warn ('got ' + [math]::Round($len / 1GB, 2) + ' GB where ~' + [math]::Round($want / 1GB, 2) + ' GB was expected. Kept as ' + $part + ' so nothing is overwritten.')
        return $false
    }
    Move-Item -LiteralPath $part -Destination $dest -Force
    Write-Say ('done - ' + [math]::Round($len / 1GB, 2) + ' GB in ' + $secs + ' s (' + $rate + ' MB/s)') 'Green'
    Write-InstallLog ('OK ' + $Row.id + ' ' + [math]::Round($len / 1GB, 2) + ' GB in ' + $secs + 's')
    return $true
}

function Install-Weights {
    <# Step 9. Reports per file: skipped, resumed, done. Nothing here is fatal - the
       verify step is what decides whether the install works, and it can be rerun. #>
    param($Plan, $Machine, $Catalog)
    $done = 0; $failed = @()
    if (@($Plan.pull).Count -gt 0) {
        if (Update-PullCommands -Tiers @($Plan.pull) -Exe $Machine.engine.exe -Quant @($Plan.pull_quant) -ModelsDir $Plan.models_dir) { $done += @($Plan.pull).Count }
        else { $failed += @($Plan.pull) }
    }
    foreach ($r in @($Plan.direct)) {
        if ($script:Ui.DryRun) { Write-Say ('(dry run) would fetch ' + $r.label) 'DarkGray'; continue }
        if (Start-DirectDownload -Row $r -Catalog $Catalog -ModelsDir $Plan.models_dir) { $done++ } else { $failed += $r.id }
    }
    foreach ($r in @($Plan.files)) {
        if ($r.state -eq 'already here') { Write-Say ('skipped, already there: ' + $r.label) 'DarkGray' }
    }
    Write-Host ''
    if ($failed.Count -eq 0) {
        Write-Say 'everything the plan asked for is in place.' 'Green'
    } else {
        Write-Warn ('these did not finish: ' + (@($failed) -join ', '))
        Write-Say 'Run install.bat again - it re-reads the folder and picks up where this stopped.'
    }
    return @{ done = $done; failed = @($failed) }
}

if ($MyInvocation.InvocationName -eq '.') { } else {
    Write-Host 'fetch.ps1 is dot-sourced by install.ps1; run install.ps1 instead.'
}
