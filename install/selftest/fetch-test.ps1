$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest

<#
    The download stage, without downloading anything.

    Nothing here touches a network: the module is asked for its downloader and answered with a
    fake one, and its last-resort fetch is replaced by a function that writes a file of a chosen
    size. That is enough to drive every decision the real stage makes after a transfer ends -
    does the file land under its final name, is a short file refused, is a half file kept for the
    next run, does the printed command keep the token off the screen - and those are the decisions
    that decide whether somebody's evening of downloading survives a power cut.

    What it cannot check: that the bytes are the right bytes. Resume, checksums and the engine's
    own pull are the vendor's job and need a real address; see docs/BOOTSTRAP.md.
#>

. (Join-Path $Repo 'install\prompts.ps1')
. (Join-Path $Repo 'install\fetch.ps1')

# Scratch lives in %TEMP% like any test's would. TELA_SELFTEST_TMP can move it, because a sandboxed
# shell virtualises writes made outside the project folder, and there an ordinary append comes back
# as access denied a fraction of the time. That is a fault in the test bed, not in the stage under
# test, and a check that fails for that reason trains people to ignore it.
$scratch = if ($env:TELA_SELFTEST_TMP) { $env:TELA_SELFTEST_TMP } else { $env:TEMP }
if (-not (Test-Path -LiteralPath $scratch)) { New-Item -ItemType Directory -Path $scratch -Force | Out-Null }
$log  = Join-Path $scratch 'tela_selftest_fetch_log.txt'
$root = Join-Path $scratch 'tela_selftest_fetch'
if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
New-Item -ItemType Directory -Path $root -Force | Out-Null
if (Test-Path -LiteralPath $log) { Remove-Item -LiteralPath $log -Force }
# Verbose, because these checks assert on what the stage prints. Calm mode hides the per-file list
# on purpose; that half is checked at the end of this section by switching it off again.
Initialize-Ui -LogPath $log -Verbose

$fails  = 0
$checks = 0
$script:Printed      = @()     # everything the stage printed, captured instead of coloured
$script:FakeBytes = 0       # how many bytes the pretend downloader writes
$script:FakeWrite = $true   # whether it writes anything at all
$script:Script    = New-Object System.Collections.Queue

# Anything the modules print is collected here so it can be asserted on. The test's own lines go
# straight to the console through T(), so output is still readable while it runs.
function Write-Host {
    param([Parameter(ValueFromRemainingArguments = $true)]$Message,
          [object]$ForegroundColor, [switch]$NoNewline)
    $script:Printed += ((@($Message) | ForEach-Object { [string]$_ }) -join ' ')
}
function T { param([string]$s) [Console]::WriteLine($s) }
function Printed-Lines { $lines = @($script:Printed); $script:Printed = @(); return $lines }
function Read-Host { param([Parameter(ValueFromRemainingArguments = $true)]$Prompt) return $script:Script.Dequeue() }

# --- the two fakes -----------------------------------------------------------
function Get-Downloader { return @{ name = 'iwr'; path = '' } }   # forces the route with no resume
function Invoke-WebRequest {
    param($Uri, $OutFile, [switch]$UseBasicParsing, $Authorization)
    if ($script:FakeWrite) {
        $bytes = New-Object byte[] $script:FakeBytes
        [System.IO.File]::WriteAllBytes([string]$OutFile, $bytes)
    }
}

# --- the assertions ----------------------------------------------------------
function Check {
    param([string]$What, [bool]$Got)
    $script:checks++
    if ($Got) { T ('  PASS  ' + $What) }
    else { $script:fails++; T ('  FAIL  ' + $What) }
}
function Row {
    param([string]$Id, [string]$Label, [double]$Gb, [string]$Path, [string]$State = '', [string]$Tier = '')
    return [pscustomobject]@{ id = $Id; label = $Label; gb = $Gb; path = $Path; state = $State; tier = $Tier }
}
$cat = [pscustomobject]@{
    size_tolerance = 0.03
    files = @(
        [pscustomobject]@{ id = 'img';   hf_repo = 'KNC-AI/fake'; hf_path = 'w/img.safetensors'; url = 'https://example.org/img' }
        [pscustomobject]@{ id = 'gated'; url = 'https://example.org/gated' }   # listed, no verified address
    )
}

T ''
T '  where a file comes from'
Check 'the address is read off the catalog entry, not invented' `
      ((Resolve-HfUrl -Row (Row 'img' 'x' 1 'p') -Catalog $cat) -eq 'https://huggingface.co/KNC-AI/fake/resolve/main/w/img.safetensors')
Check 'a file with no catalog entry has no address rather than a guessed one' `
      ((Resolve-HfUrl -Row (Row 'novel' 'x' 1 'p') -Catalog $cat) -eq '')
$gatePath = Join-Path $root 'gated\weight.bin'
$gateOk = Start-DirectDownload -Row (Row 'gated' 'The gated one' 1 $gatePath) -Catalog $cat
$gateTxt = (Printed-Lines) -join "`n"
Check 'a file with no verified address is refused, and nothing is created' `
      ((-not $gateOk) -and (-not (Test-Path -LiteralPath $gatePath)) -and ($gateTxt -match 'example\.org/gated'))
Check 'the refusal says where to get it by hand' ($gateTxt -match 'page')

T ''
T '  what happens after a transfer ends'
$want = 4096
$gbMatch = [double]$want / 1GB
$dest = Join-Path $root 'nested\deeper\img.safetensors'          # this folder does not exist yet
$script:FakeBytes = $want
# The sentinel is short on purpose. A 20+ character hf_ string reads as a real token to the
# credential scan - in GitHub CI and in install/selftest/hygiene-test.ps1 - and a test fixture that
# looks like a secret gets the whole build flagged. What matters here is the word SENTINEL below.
$env:HF_TOKEN = 'hf_SENTINEL'
$ok = Start-DirectDownload -Row (Row 'img' 'The image model' $gbMatch $dest) -Catalog $cat
$printed = (Printed-Lines) -join "`n"
Remove-Item Env:\HF_TOKEN -ErrorAction SilentlyContinue
Check 'a file of the expected size is moved to its final name' ($ok -and (Test-Path -LiteralPath $dest))
Check 'the folder it needed was made on the way' (Test-Path -LiteralPath (Split-Path -Parent $dest))
Check 'the .part is gone once the file is accepted' (-not (Test-Path -LiteralPath ($dest + '.part')))
Check 'the exact command is printed before it runs' ($printed -match 'Invoke-WebRequest' -and $printed -match 'OutFile')
Check 'the token is never printed, only the placeholder' ($printed -notmatch 'SENTINEL' -and $printed -match '<HF_TOKEN>')
Check 'the log records what was fetched, not the bytes' ((Get-Content -LiteralPath $log -Raw) -match 'OK img')

$short = Join-Path $root 'short\img.safetensors'
$script:FakeBytes = 512
$ok = Start-DirectDownload -Row (Row 'img' 'The image model' 0.001 $short) -Catalog $cat
Check 'a file far smaller than promised is not accepted' (-not $ok)
Check 'a refused file is kept as .part, so the next run can continue it' (Test-Path -LiteralPath ($short + '.part'))
Check 'a refused file never takes over the real filename' (-not (Test-Path -LiteralPath $short))

$tolerant = $cat.PSObject.Copy()
$tolerant.size_tolerance = 0.9999
$wide = Join-Path $root 'tolerant\img.safetensors'
$ok = Start-DirectDownload -Row (Row 'img' 'The image model' 0.001 $wide) -Catalog $tolerant
Check 'the size tolerance in the catalog is the one actually used' ($ok -and (Test-Path -LiteralPath $wide))

$empty = Join-Path $root 'empty\img.safetensors'
$script:FakeWrite = $false
$ok = Start-DirectDownload -Row (Row 'img' 'The image model' $gbMatch $empty) -Catalog $cat
$printed = (Printed-Lines) -join "`n"
$script:FakeWrite = $true
Check 'a downloader that claims success and writes nothing is not believed' (-not $ok -and $printed -match 'no file')

T ''
T '  the engine pull, which is the part the user consents to'
$models = Join-Path $root 'models'
$plan = [pscustomobject]@{ pull = @('image', 'video'); pull_quant = @('dit=w4a16');
                           direct = @(); files = @(); models_dir = $models + '\' }
$script:Ui.DryRun = $true
$before = @($script:Ui.Commands).Count
$r = Update-PullCommands -Tiers $plan.pull -Exe 'C:\nowhere\tela.exe' -Quant $plan.pull_quant -ModelsDir $plan.models_dir
$printed = (Printed-Lines) -join "`n"
$cmd = $script:Ui.Commands[@($script:Ui.Commands).Count - 1]
Check 'a dry run shows the pull and runs nothing' (-not $r -and @($script:Ui.Commands).Count -eq ($before + 1) -and $cmd.run -eq $false)
Check 'one line per tier, both of them on screen' (([regex]::Matches($printed, 'pull (image|video) --yes --gpu auto')).Count -eq 2)
Check 'the video format picked earlier is carried into the pull' ($cmd.command -match '--quant dit=w4a16')
Check 'the download is pointed at the folder the user chose' ($cmd.command -match ('--models "' + [regex]::Escape($models) + '"'))
Check 'that folder is not passed with a stray trailing backslash' ($cmd.command -notmatch '\\"')
Check 'a command that was only shown is never logged as run' ((Get-Content -LiteralPath $log -Raw) -notmatch 'RUN:')

$script:Ui.DryRun = $false
$script:Ui.NonInteractive = $false
$script:Script.Clear()
$script:Script.Enqueue('n')
$r = Update-PullCommands -Tiers @('video') -Exe 'C:\nowhere\tela.exe' -Quant @() -ModelsDir ''
Check 'declining the pull skips it and runs nothing' (-not $r -and ((Get-Content -LiteralPath $log -Raw) -notmatch 'RUN:'))

$script:Ui.AutoYes = $true
$engineExe = 'this-engine-does-not-exist-tela.exe'
$shownLine = '"' + $engineExe + '" pull video --yes --gpu auto'
$r = Update-PullCommands -Tiers @('video') -Exe $engineExe -Quant @() -ModelsDir '' -LogPath $log
$printed = (Printed-Lines) -join "`n"
$cmd = $script:Ui.Commands[@($script:Ui.Commands).Count - 1]
$logtxt = Get-Content -LiteralPath $log -Raw
Check 'an engine that cannot be found is reported, not swallowed' `
      (-not $r -and ($printed -match 'exited with code' -or $printed -match 'could not run it'))
Check 'what ran is the line that was printed, unchanged' `
      ($printed -match [regex]::Escape($shownLine) -and $logtxt -match ('RUN: ' + [regex]::Escape($shownLine)))
Check 'what was attempted is in the log with its exit code' ($logtxt -match ('exit code 1 \(' + [regex]::Escape($shownLine) + '\)'))
Check 'logging never had to give up on the way' ($printed -notmatch 'could not be written')
Check 'a command that really ran is marked as run' ($cmd.run -eq $true)
$script:Ui.AutoYes = $false

T ''
T '  the whole stage the way install.ps1 calls it'
$plan2 = [pscustomobject]@{
    pull = @()
    direct = @( (Row 'img' 'The image model' 1 (Join-Path $root 'skip\img.safetensors')) )
    files  = @( (Row 'vae' 'The VAE' 1 (Join-Path $root 'vae.bin') 'already here') )
    models_dir = $root
}
$script:Ui.DryRun = $true
$script:FakeWrite = $false      # were a dry run to download, it would write nothing and fail loudly
$res = Install-Weights -Plan $plan2 -Machine @{} -Catalog $cat -LogPath $log
$printed = (Printed-Lines) -join "`n"
Check 'a dry run fetches nothing and reports no failure' ($res.done -eq 0 -and @($res.failed).Count -eq 0)
Check 'a dry run says what it would fetch' ($printed -match 'would fetch The image model')
Check 'a file already on disk is named as skipped, not re-fetched' ($printed -match 'skipped, already there: The VAE')
# The same stage in calm mode: the per-file list is the tallest thing it prints and every file it
# names is either here or on its way, so calm mode keeps the count and sends the names to the log.
$script:Ui.Verbose = $false
$null = Printed-Lines
$res = Install-Weights -Plan $plan2 -Machine @{} -Catalog $cat -LogPath $log
$printedCalm = (Printed-Lines) -join "`n"
$script:Ui.Verbose = $true
Check 'calm mode folds the skipped files into one line' (($printedCalm -notmatch 'skipped, already there') -and ($printedCalm -match 'already on this machine') -and ($printedCalm -match 'everything the plan asked for is in place')) ($printedCalm -split "`n" | Where-Object { $_ -match 'already on this machine|skipped' } | Select-Object -First 1)
$script:FakeWrite = $true

T ''
T '  a failed pull falls back to direct download'
# The test PC's version of this stage: the pull died after 63 minutes leaving one file missing,
# the step reported the tier as a failure, and a person finished it by hand with curl. The stage
# has to finish it itself now - the file the pull already landed is not fetched twice, the missing
# one is fetched by the route that resumes.
$fbdir = Join-Path $root 'fallback'
New-Item -ItemType Directory -Path (Join-Path $fbdir 'keep') -Force | Out-Null
[System.IO.File]::WriteAllBytes((Join-Path $fbdir 'keep\img.safetensors'), (New-Object byte[] 4096))
$cat3 = [pscustomobject]@{
    size_tolerance = 0.03
    files = @([pscustomobject]@{ id = 'boot'; hf_repo = 'KNC-AI/fake'; hf_path = 'w/boot.safetensors'; url = 'https://example.org/boot' })
}
$plan3 = [pscustomobject]@{
    pull = @('video'); pull_quant = @()
    direct = @()
    files  = @(
        (Row 'img'  'The image model'     $gbMatch (Join-Path $fbdir 'keep\img.safetensors')    '' 'video'),
        (Row 'boot' 'The boot checkpoint' $gbMatch (Join-Path $fbdir 'missing\boot.safetensors') '' 'video')
    )
    models_dir = $fbdir + '\'
}
$script:Ui.DryRun = $false
$script:Ui.AutoYes = $true
$script:FakeBytes = 4096
$res3 = Install-Weights -Plan $plan3 -Machine @{ engine = @{ found = $false; exe = 'nowhere-tela.exe' } } -Catalog $cat3 -LogPath $log
$printed3 = (Printed-Lines) -join "
"
$logtxt3 = Get-Content -LiteralPath $log -Raw
$script:Ui.AutoYes = $false
$bootPath = Join-Path $fbdir 'missing\boot.safetensors'
Check 'the pull failure is what kicks off the fallback' ($logtxt3 -match 'PULL FAILED: falling back')
Check 'the file the pull already landed is not fetched again' ($res3.recovered -contains 'The image model')
Check 'the missing file is fetched directly and accepted' ((Test-Path -LiteralPath $bootPath) -and ($res3.failed.Count -eq 0) -and ($res3.done -eq 1))
Check 'the fallback says so on screen before it starts' ($printed3 -match 'fetching each directly')
Check 'no .part is left behind on the happy path' (-not (Test-Path -LiteralPath ($bootPath + '.part')))

T ''
T "== fetching somebody else's setup script =="
# The engine's installer used to be piped from a URL straight into a shell, which answered a failure
# with one exit code and no clue whether the download, the script or the machine said no. So: fetch to
# a file, look at what came back, then run the file. Nothing here goes online - the shape of whatever a
# URL returned is the thing under test, because a blocked request often answers 200 with a web page.
Check 'a script reads as a script'            (Test-ScriptBody -Text "param([string]`$Cuda = '')`nWrite-Host 'hi'")
Check 'one starting with a function too'      (Test-ScriptBody -Text "function Get-Thing { 1 }`nGet-Thing")
Check 'a byte-order mark does not hide it'    (Test-ScriptBody -Text ([string][char]0xFEFF + "param(`$x)`nWrite-Host 1"))
Check 'nothing at all is not a script'        (-not (Test-ScriptBody -Text ''))
Check 'a proxy sign-in page is not a script'  (-not (Test-ScriptBody -Text '<!DOCTYPE html><html><head><title>Sign in</title></head></html>'))
Check 'a blocked page is not a script'        (-not (Test-ScriptBody -Text '<html><body>Access denied</body></html>'))
Check 'a sentence of prose is not a script'   (-not (Test-ScriptBody -Text 'Your request has been blocked by the network administrator.'))

# Save-RemoteScript is the half that really goes online, so its failure paths are driven with a fake
# transfer. A reason has to arrive as words a person can act on, never as a stack trace.
function Invoke-WebRequest {
    [CmdletBinding()] param($Uri, $OutFile, [switch]$UseBasicParsing)
    if ("$Uri" -like '*page*')  { Set-Content -LiteralPath $OutFile -Value '<html><body>Access denied - blocked by the network filter on this machine</body></html>' -Encoding ASCII; return }
    if ("$Uri" -like '*empty*') { Set-Content -LiteralPath $OutFile -Value '' -Encoding ASCII; return }
    if ("$Uri" -like '*boom*')  { throw 'unable to connect: the server is unreachable' }
    Set-Content -LiteralPath $OutFile -Value "param(`$Cuda)`nWrite-Host 'the engine installer'" -Encoding ASCII
}
$scriptFile = Join-Path $root 'engine-installer.ps1'
$g = Save-RemoteScript -Url 'https://example.test/ok' -OutPath $scriptFile
Check 'a good fetch is ok and counted'    ($g.ok -and $g.bytes -gt 0)                    ($g.why + ' ' + $g.bytes)
Check 'the script it fetched is on disk'  (Test-Path -LiteralPath $scriptFile)            $scriptFile
$g = Save-RemoteScript -Url 'https://example.test/page' -OutPath $scriptFile
Check 'a web page is refused and named'   (-not $g.ok -and $g.why -match 'web page')      $g.why
$g = Save-RemoteScript -Url 'https://example.test/empty' -OutPath $scriptFile
Check 'an empty answer is refused'        (-not $g.ok -and $g.why -match 'almost nothing')   $g.why
$g = Save-RemoteScript -Url 'https://example.test/boom' -OutPath $scriptFile
Check 'a dead address gives one sentence' (-not $g.ok -and $g.why -match 'unreachable')   $g.why
Remove-Item -LiteralPath $scriptFile -Force -ErrorAction SilentlyContinue

Check 'the downloader is always one of the three known routes' (@('curl', 'bits', 'iwr') -contains (Get-Downloader).name)

Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
T ''
if ($fails -eq 0) { T ('FETCH: all ' + $checks + ' checks passed'); exit 0 }
T ('FETCH: ' + $fails + ' of ' + $checks + ' checks FAILED')
exit 1
