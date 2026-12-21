$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
. (Join-Path $Repo 'install\plan.ps1')
. (Join-Path $Repo 'install\verify.ps1')
$cat = Get-Content -LiteralPath (Join-Path $Repo 'install\catalog.json') -Raw | ConvertFrom-Json

<#
    A program that talks on stderr while doing its job perfectly.

    Most of what this installer runs is somebody else's program - the engine, nvidia-smi, curl,
    winget - and an outside program puts its banners, warnings and progress where PowerShell would
    put an error. On Windows PowerShell one line of that is a fatal error while a script is running
    under $ErrorActionPreference = 'Stop', which the whole installer does from its first line. So the
    question this file asks is the uncomfortable one: what does the screen say when a healthy tool
    simply has something to say?

    The stand-in is a .cmd file written into scratch below that prints to stderr and exits 0 - a
    working program with an opinion, which is the case that catches installers out. Nothing here
    contacts an address, installs anything, or touches a folder of yours.
#>

$scratch = if ($env:TELA_SELFTEST_TMP) { $env:TELA_SELFTEST_TMP } else { $env:TEMP }
if (-not (Test-Path -LiteralPath $scratch)) { New-Item -ItemType Directory -Path $scratch -Force | Out-Null }
$root = Join-Path $scratch 'tela_selftest_stderr'
if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
New-Item -ItemType Directory -Path $root -Force | Out-Null

# A tool that answers on stderr and succeeds, which is exactly what a CLI with a banner does.
$chatty = Join-Path $root 'chatty-tela.cmd'
[System.IO.File]::WriteAllLines(
    $chatty,
    @(
        '@echo off',
        'echo pull: what I can fetch 1>&2',
        'echo   ref2va    19.5 GB   the int8 video pair 1>&2',
        'echo   image      3.1 GB   the stills model 1>&2',
        'exit /b 0'
    ))
# And one that talks on stderr and genuinely fails, so the exit code still has to be the verdict.
$grumpy = Join-Path $root 'grumpy-tela.cmd'
[System.IO.File]::WriteAllLines(
    $grumpy,
    @('@echo off', 'echo no models found here 1>&2', 'exit /b 3'))

$fails  = 0
$checks = 0
function Check {
    param([string]$name, [bool]$ok)
    $script:checks++
    if ($ok) { Write-Host ('  PASS  ' + $name) }
    else { Write-Host ('  FAIL  ' + $name); $script:fails++ }
}

# 1. The hazard itself, stated as a fact rather than assumed.
$threw = ''
try { $junk = (& $chatty nothing 2>&1 | Out-String) } catch { $threw = $_.Exception.Message }
Check 'under Stop, one stderr line really is fatal - which is why the guard exists' ($threw -ne '')

# 2. What the engine scrape does about it.
$t = Get-EngineTruth -Exe $chatty -Catalog $cat
Check 'a tool answering on stderr is still read' (@($t.tiers) -contains 'ref2va')
Check 'and its tier list is kept, not thrown away' (@($t.tiers) -contains 'image')
Check 'the plan does not blame it for talking' ((@($t.notes) -join ' ') -notmatch 'did not run')
$gone = Get-EngineTruth -Exe (Join-Path $root 'no-such-tela.cmd') -Catalog $cat
Check 'a genuinely missing engine is still reported as missing' `
      ((@($gone.notes) -join ' ') -match 'did not run')
Check 'and a missing engine does not stop the planning' (@($gone.tiers).Count -eq 0)

# 3. The row people actually read on the -Verify screen.
$models = Join-Path $root 'models'
$repo   = Join-Path $root 'repo'
New-Item -ItemType Directory -Path (Join-Path $models 'diffusion_models') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $repo 'hub') -Force | Out-Null
New-Item -ItemType File -Path (Join-Path $models 'diffusion_models\minimax_h3_fl2va_pruned_int8_convrot.safetensors') -Force | Out-Null
$qual = (Split-Path -Qualifier $models) + '\'
function DoctorRow($exe) {
    $machine = @{ engine = @{ found = $true; exe = $exe }
                  disks  = @(@{ root = $qual; free_gb = 500.0; media = 'nvme' }) }
    $rows = @(Get-VerifyReport -Machine $machine -Catalog $cat -ModelsDir $models -Profile 'dedicated' -RepoRoot $repo)
    $row = @($rows | Where-Object { $_.label -like '*doctor*' })
    if (-not $row.Count) { return $null }
    return $row[0]
}
$happy = DoctorRow $chatty
Check 'a healthy engine that warns on stderr passes its own doctor' ($happy.verdict -eq 'ok')
Check 'and the report says exit 0 rather than quoting its warning' ($happy.detail -eq 'exit 0')
$sad = DoctorRow $grumpy
Check 'an engine that fails on stderr is still reported as failing' ($sad.verdict -eq 'no')
Check 'with its real exit code, not a PowerShell error number' ($sad.detail -match 'exit 3')
Check 'and its complaint is shown, because that is the useful part' ($sad.detail -match 'no models found')

Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
if ($fails -eq 0) { Write-Host ('STDERR: all ' + $checks + ' checks passed'); exit 0 }
Write-Host ('STDERR: ' + $fails + ' of ' + $checks + ' checks FAILED')
exit 1
