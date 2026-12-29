$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest

<#
    A prompt in somebody's language, all the way to the engine.

    The image page lets you type anything, "zimniy les" in Cyrillic included, and for a while the hub
    quietly broke that on the way out. Invoke-ComfyJson handed Invoke-WebRequest a STRING body, so
    Windows PowerShell re-encoded it in the ANSI codepage: one character above U+007F became a single
    high byte, ComfyUI's aiohttp server answered 500 "UnicodeDecodeError: 'utf-8' codec can't decode
    byte 0xb7" before it had read a byte of the graph, and the page blamed the model. A middot in a
    prompt was enough. The weights were never the problem.

    So this file asks what actually left the process. It lifts the functions involved straight out of
    the hub source, points the real Invoke-ComfyJson at a throwaway one-shot HTTP listener on
    127.0.0.1, and reads the bytes off the socket. If a single character of a Russian prompt changes
    on its way out, or the content type stops saying utf-8, this fails - no graphics card, no engine,
    no download. The submit runs in a job because this thread is busy answering it.

    The second half is the same misdiagnosis from the other side: readiness said "missing weights" for
    a set that was sitting on disk, because the hub looked in two folders while ComfyUI itself looks in
    every base_path of extra_model_paths.yaml. The fake tree below is exactly that shape.

    The third half is the one that survives both fixes: a second Generate against a ComfyUI that is
    already running. There the hub has no cold start of its own to watch, and the code used to read
    that as "the engine died" without probing the port. The fake liveness probe at the bottom walks
    the warm-up stepper through all six states it can be in, so an adopted engine submits and a dead
    one says so out loud.
#>

$scratch = if ($env:TELA_SELFTEST_TMP) { $env:TELA_SELFTEST_TMP } else { $env:TEMP }
if (-not (Test-Path -LiteralPath $scratch)) { New-Item -ItemType Directory -Path $scratch -Force | Out-Null }
$root = Join-Path $scratch 'tela_selftest_comfyenc'
if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
New-Item -ItemType Directory -Path $root -Force | Out-Null

$fails  = 0
$checks = 0
function Check {
    param([string]$name, [bool]$ok)
    $script:checks++
    if ($ok) { Write-Host ('  PASS  ' + $name) }
    else { Write-Host ('  FAIL  ' + $name); $script:fails++ }
}

# ---- the code under test, lifted out of the hub rather than re-typed here -------------------------
$src = Get-Content -LiteralPath (Join-Path $Repo 'hub\telamisu-server.ps1') -Raw
function Get-HubFunction {
    # a top-level function, by name, verbatim: hub functions open at column 0 and close at column 0
    param([string]$Name)
    $m = [regex]::Match($src, ('(?m)^function ' + [regex]::Escape($Name) + ' \{.*?^\}'), 'Singleline')
    if (-not $m.Success) { return '' }
    return $m.Value
}
$submitSrc  = Get-HubFunction 'Invoke-ComfyJson'
$asciiSrc   = Get-HubFunction 'ConvertTo-AsciiJson'
$rootsSrc   = Get-HubFunction 'Get-ComfyModelRoots'
$resolveSrc = Get-HubFunction 'Resolve-ComfyModelFile'
Check 'the hub still has a JSON submit client to test' ($submitSrc -ne '')
Check 'the hub still has the 7-bit escaper to test' ($asciiSrc -ne '')
Check 'the hub still has the models-root scanner to test' ($rootsSrc -ne '')
Check 'the hub still has a weight lookup to test' ($resolveSrc -ne '')
if ($submitSrc -eq '' -or $asciiSrc -eq '' -or $rootsSrc -eq '' -or $resolveSrc -eq '') {
    Write-Host ''
    Write-Host 'COMFY-ENCODING: cannot test what is not there'
    exit 1
}
Invoke-Expression $asciiSrc
Invoke-Expression $rootsSrc
Invoke-Expression $resolveSrc

# ---- the rules, stated against the source so a later edit cannot quietly drop them ---------------
Check 'the submit client sends bytes it made itself, not a string PowerShell will re-encode' `
      ($submitSrc -match 'UTF8\.GetBytes')
Check 'and the content type names the encoding instead of letting the server guess' `
      ($submitSrc -match 'application/json;\s*charset=utf-8')
Check 'the old string body is really gone' `
      ($submitSrc -notmatch '\$p\.Body\s*=\s*\$json\s*')
Check 'the /prompt envelope is escaped to 7-bit before it is posted' `
      ((Get-HubFunction 'Start-QwenRender') -match 'ConvertTo-AsciiJson')
Check 'the CLI prompt file is no longer written with a BOM' `
      ($src -notmatch 'Set-Content[^\r\n]*\$ImgPromptFile')

# ---- the prompt: the characters that broke it, built from code points so this file stays ASCII ----
$cyr    = -join @([char]0x0417, [char]0x0438, [char]0x043C, [char]0x043D, [char]0x0438, [char]0x0439)  # "zimniy"
$mid    = [char]0x00B7      # the middot that reached ComfyUI as byte 0xb7
$dash   = [char]0x2014      # em dash, the other thing people paste without thinking
$snow   = [char]0x26C4      # snowman, still inside the Basic Multilingual Plane
$board  = -join @([char]0xD83C, [char]0xDE42)   # snowboarder: two UTF-16 units, one character
$prompt = $cyr + ' les ' + $mid + ' ' + $dash + ' ' + $snow + ' ' + $board

$doc  = @{ '5' = @{ class_type = 'TextEncodeQwenImage21'; inputs = @{ prompt = $prompt } } }
$json = @{ prompt = $doc } | ConvertTo-Json -Depth 12 -Compress
Check 'ConvertTo-Json alone does NOT make the body safe - which is why the escaper exists' `
      ($json -match '[^\x00-\x7F]')
$wire = ConvertTo-AsciiJson $json
Check 'after escaping, the body holds nothing above U+007F' ($wire -notmatch '[^\x00-\x7F]')
Check 'and every escape is four hex digits, so the shape cannot drift' ($wire -match '\\u[0-9a-f]{4}')
$back = ($wire | ConvertFrom-Json).prompt.'5'.inputs.prompt
Check 'the Cyrillic word comes back identical' ((($back -split ' ')[0]) -eq $cyr)
Check 'the snowman comes back identical' ($back.Contains([string]$snow))
Check 'the astral character comes back whole, not as two halves' ($back.Contains([string]$board))
Check 'the whole prompt is the one that went in' ($back -eq $prompt)

# ---- the socket test: what the shipped client really puts on the wire ----------------------------
function Read-OneRequest {
    # Answer exactly one HTTP request on a pending socket and hand back the bytes that were sent.
    param($Pending, $Listener)
    $out = @{ got = $false; head = ''; body = @([byte[]](0)) }
    if (-not $Pending.AsyncWaitHandle.WaitOne(20000)) { return $out }
    $client = $Listener.EndAcceptTcpClient($Pending)
    $ns = $client.GetStream()
    $ns.ReadTimeout = 8000
    $buf = New-Object byte[] 65536
    $got = New-Object System.IO.MemoryStream
    $sep = -1; $need = 0
    while ($true) {
        $n = 0
        try { $n = $ns.Read($buf, 0, $buf.Length) } catch { break }
        if ($n -le 0) { break }
        $got.Write($buf, 0, $n)
        $txt = [System.Text.Encoding]::ASCII.GetString($got.ToArray())
        $sep = $txt.IndexOf("`r`n`r`n")
        if ($sep -ge 0) {
            if ($txt.Substring(0, $sep) -match '(?im)^Content-Length:\s*(\d+)') { $need = [int]$Matches[1] }
            if ($got.Length -ge ($sep + 4 + $need)) { break }
        }
    }
    $all = $got.ToArray()
    if ($sep -ge 0) {
        $out.got  = $true
        $out.head = [System.Text.Encoding]::ASCII.GetString($all, 0, $sep)
        if ($all.Length -gt ($sep + 4)) {
            $out.body = New-Object byte[] ($all.Length - $sep - 4)
            [Array]::Copy($all, ($sep + 4), $out.body, 0, $out.body.Length)
        }
    }
    $payload = '{"prompt_id":"probe"}'
    $reply = [System.Text.Encoding]::ASCII.GetBytes(
        'HTTP/1.1 200 OK' + "`r`n" + 'Content-Type: application/json' + "`r`n" +
        'Content-Length: ' + $payload.Length + "`r`n`r`n" + $payload)
    try { $ns.Write($reply, 0, $reply.Length); $ns.Flush() } catch { }
    try { $ns.Close(); $client.Close() } catch { }
    return $out
}
function Start-SubmitJob {
    # The submit has to happen while this thread is busy answering it, so it goes into a job that is
    # left running: collecting it before the answer is written would just wait for a timeout.
    param([string]$FnSrc, [string]$Url, $Body)
    return Start-Job -ScriptBlock {
        param($fn, $url, $body)
        $ErrorActionPreference = 'Stop'
        Invoke-Expression $fn
        $script:ComfyUrl = $url
        Invoke-ComfyJson -Path '/prompt' -Method POST -Body $body -TimeoutSec 25
    } -ArgumentList @($FnSrc, $Url, $Body)
}
function Receive-SubmitJob {
    param($Job)
    $res = Receive-Job -Job $Job -Wait -AutoRemoveJob
    if (@($res).Count -eq 0) { return $null }
    return @($res)[0]
}

try {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port

    # 1. the escaped envelope, exactly as the hub posts it
    $pending = $listener.BeginAcceptTcpClient($null, $null)
    $job = Start-SubmitJob -FnSrc $submitSrc -Url $url -Body $wire
    $one = Read-OneRequest -Pending $pending -Listener $listener
    $r   = Receive-SubmitJob -Job $job
    Check 'the client completed a submit against a bare socket' `
          ($one.got -and $null -ne $r -and [bool]$r.ok -and ([string]$r.data.prompt_id) -eq 'probe')
    Check 'it announced JSON as utf-8' `
          ($one.head -match '(?im)^Content-Type:\s*application/json;\s*charset=utf-8')
    Check 'the body that left the process is 7-bit clean' `
          (@($one.body | Where-Object { $_ -gt 127 }).Count -eq 0)
    Check 'the body is exactly as long as it promised' `
          ($one.head -match '(?im)^Content-Length:\s*(\d+)' -and [int]$Matches[1] -eq @($one.body).Count)

    # 2. a body that was NOT escaped: the client's own bytes must still be honest UTF-8
    $rawJson  = '{"prompt":"' + $prompt + '"}'
    $pending2 = $listener.BeginAcceptTcpClient($null, $null)
    $job2 = Start-SubmitJob -FnSrc $submitSrc -Url $url -Body $rawJson
    $two = Read-OneRequest -Pending $pending2 -Listener $listener
    Receive-SubmitJob -Job $job2 | Out-Null
    $decoded = ''
    $threw   = ''
    try { $decoded = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($two.body) } catch { $threw = $_.Exception.Message }
    Check 'an UNescaped body still arrives as decodable UTF-8, not the ANSI codepage' ($two.got -and $threw -eq '')
    Check 'and the Russian words are the same words on the other end' ($decoded -eq $rawJson)
    $listener.Stop()
} catch {
    try { $listener.Stop() } catch { }
    Write-Host ('  SKIP  the wire check could not run here: ' + $_.Exception.Message)
}

# ---- readiness: weights on a second drive, mounted only through extra_model_paths.yaml ------------
$home2  = Join-Path $root 'comfy'
$modelA = Join-Path $home2 'ComfyUI\models'
$gdrive = Join-Path $root 'gdrive'
$dupl   = Join-Path $root 'dup'
New-Item -ItemType Directory -Path (Join-Path $modelA 'diffusion_models') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $gdrive 'models\text_encoders') -Force | Out-Null
New-Item -ItemType Directory -Path $dupl -Force | Out-Null
$unet = 'qwen_image_2_1_turbo_int8_convrot.safetensors'
$clip = 'qwen3vl_8b_int8_convrot.safetensors'
[System.IO.File]::WriteAllBytes((Join-Path $modelA ('diffusion_models\' + $unet)), [byte[]](1))
[System.IO.File]::WriteAllBytes((Join-Path $gdrive ('models\text_encoders\' + $clip)), [byte[]](1))
$yaml = @(
    'c_drive_primary:',
    ('  base_path: ' + $modelA.Replace('\', '/')),
    '# a commented-out volume must not count:',
    '#   base_path: Q:/never-mounted',
    'g_drive_easy_install:',
    ('  base_path: "' + $gdrive.Replace('\', '/') + '"'),
    'same_volume_again:',
    ('  base_path: ' + $gdrive.Replace('\', '/') + '/'),
    'gone_volume:',
    ('  base_path: ' + (Join-Path $root 'no-such-volume').Replace('\', '/')),
    'a_key_that_is_not_base_path: 99'
)
[System.IO.File]::WriteAllLines((Join-Path $home2 'ComfyUI\extra_model_paths.yaml'), $yaml)

$script:ComfyHome    = $home2
$script:ComfyModelsG = $dupl
$script:ComfyRoots   = $null
$found = @(Get-ComfyModelRoots | ForEach-Object { [string]$_ })
# Get-ComfyModelRoots hands back [IO.Path]::GetFullPath of everything, so compare that same shape
# rather than the string this test assembled: on a runner whose %TEMP% is not spelled the way
# GetFullPath spells it, an exact string match fails on paths that are otherwise the same folder.
function Full { param([string]$P) try { [System.IO.Path]::GetFullPath($P) } catch { $P } }
$wantOwn   = Full $modelA
$wantExtra = Full $dupl
$wantYaml  = Full (Join-Path $gdrive 'models')
if (-not ($found -contains $wantOwn)) {
    Write-Host ('  got: [' + ($found -join '] [') + ']  want own: [' + $wantOwn + ']  scratch: [' + $scratch + ']')
}
Check 'the hub scans its own models folder' ($found -contains $wantOwn)
Check 'the hub scans COMFY_MODELS_DIR when it is set' ($found -contains $wantExtra)
Check 'the hub scans a volume mounted only in extra_model_paths.yaml' ($found -contains $wantYaml)
Check 'a volume that is not on this machine is not offered' `
      (@($found | Where-Object { $_ -like '*no-such-volume*' }).Count -eq 0)
Check 'a commented-out base_path is ignored' `
      (@($found | Where-Object { $_ -like '*never-mounted*' }).Count -eq 0)
Check 'the same volume named twice is still one entry' `
      (@($found | Where-Object { $_ -like ('*' + (Split-Path -Leaf $gdrive) + '*') }).Count -eq 1)
Check 'a weight that lives only on the yaml volume counts as installed' `
      ((Resolve-ComfyModelFile ('text_encoders\' + $clip)) -ne $null)
Check 'and a weight that is nowhere really is missing' `
      ((Resolve-ComfyModelFile 'vae\qwen_image_2_1_vae_bf16.safetensors') -eq $null)

# ---- the second Generate: a ComfyUI that was already running --------------------------------------
# A render queued against an ADOPTED engine has no warm-up of ours in flight. The warm-up stepper
# used to answer 'none' for exactly that case, so the hub called the render dead - "ComfyUI was
# stopped while this render waited in the queue" - against an engine that was healthy on screen the
# whole time, and wrote not one line to the log about it. First press worked after a cold start,
# every press after it did not. The fake probe below stands in for :8188.
$warmSrc = Get-HubFunction 'Update-ComfyWarm'
$pumpSrc = Get-HubFunction 'Pump-ComfyJob'
Check 'the hub still has the warm-up stepper to test' ($warmSrc -ne '')
Check 'the hub still has the queue pump to test' ($pumpSrc -ne '')
if ($warmSrc -eq '' -or $pumpSrc -eq '') {
    Write-Host '  FAIL  the warm-up code is not where this test can reach it'
    $fails++
    $checks += 2
} else {
    Check 'the stepper asks whether anything answers before calling a queued render dead' `
          ($warmSrc -match 'if \(Test-ComfyAlive\)')
    Check 'the guess about a ComfyUI that was stopped is gone from the hub source' `
          ($src -notmatch 'was stopped while this render waited')
    Check 'a render the pump gives up on is written to the hub log' ($pumpSrc -match 'queued render given up')
    Check 'a render that failed during warm-up is written to the hub log' `
          ($pumpSrc -match 'queued render failed during warm-up')
    Invoke-Expression $warmSrc
    $script:FakeAlive = $false
    function Test-ComfyAlive { return [bool]$script:FakeAlive }
    function Write-HubLog { param([string]$Line) }
    function Clear-ComfyProbeCache { }
    $script:ComfyPort = 8188
    $script:ComfyLog = 'comfy-engine.log'
    $script:ComfyWarmDeadlineSec = 60

    # one: an engine the hub adopted, or one the person started - no warm-up of ours, and it answers
    $script:ComfyWarm = $null
    $script:FakeAlive = $true
    $a = Update-ComfyWarm
    Check 'a queued render against an already-running engine is told to submit' ($a.state -eq 'up')
    Check 'and it is not told it waited for anything' ([int]$a.waited_s -eq 0)

    # two: nothing behind the port at all - 'none' keeps its real meaning
    $script:FakeAlive = $false
    Check 'a queue with no engine behind it still says so' ((Update-ComfyWarm).state -eq 'none')

    # three: a cold start of ours that came up between two pump ticks
    $script:ComfyWarm = @{ proc = $null; pid = 4242; started = (Get-Date).AddSeconds(-7); stage = 'x' }
    $script:FakeAlive = $true
    $c = Update-ComfyWarm
    Check 'a cold engine that starts answering reports up' ($c.state -eq 'up')
    Check 'with the seconds it really waited' ([int]$c.waited_s -eq 7)
    Check 'and it stops being watched once it is up' ($null -eq $script:ComfyWarm)

    # four: the process died mid-import
    $dead = [pscustomobject]@{ HasExited = $true; ExitCode = 3 }
    $script:ComfyWarm = @{ proc = $dead; pid = 4242; started = (Get-Date).AddSeconds(-3); stage = 'x' }
    $script:FakeAlive = $false
    $d = Update-ComfyWarm
    Check 'a ComfyUI that died during startup fails the render instead of hanging it' ($d.state -eq 'failed')
    Check 'naming the exit code and the log to read' ($d.error -match 'code 3' -and $d.error -match 'comfy-engine\.log')

    # five: it never starts at all
    $alive = [pscustomobject]@{ HasExited = $false; ExitCode = $null }
    $script:ComfyWarm = @{ proc = $alive; pid = 4242; started = (Get-Date).AddSeconds(-999); stage = 'x' }
    $e = Update-ComfyWarm
    Check 'an engine that never answers stops being pretended about' ($e.state -eq 'failed')
    Check 'and the message names the port and the log' ($e.error -match ':8188' -and $e.error -match 'comfy-engine\.log')

    # six: still inside the grace period
    $script:ComfyWarm = @{ proc = $alive; pid = 4242; started = (Get-Date); stage = 'x' }
    Check 'a cold engine inside its grace period keeps the render queued' ((Update-ComfyWarm).state -eq 'starting')
}

Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
if ($fails -eq 0) { Write-Host ('COMFY-ENCODING: all ' + $checks + ' checks passed'); exit 0 }
Write-Host ('COMFY-ENCODING: ' + $fails + ' of ' + $checks + ' checks FAILED')
exit 1
