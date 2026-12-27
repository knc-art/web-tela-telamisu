<#
    One command that re-runs every check this repository can run with no graphics card, no download
    and no Tela engine:

        powershell -NoProfile -ExecutionPolicy Bypass -File install\selftest\run.ps1

    Every script in this folder works on a fake machine it builds under %TEMP% - a fake models folder,
    a fake profile.txt, answers typed by a script instead of a person. None of them touch your real
    install, download a weight, or start tela.exe. They exist so the claims in docs/BOOTSTRAP.md
    ("this was tested") can be re-checked in under half a minute by anybody, rather than being taken on trust.

    Exit 0 means every script passed. Exit 1 prints the failing scripts and their FAIL lines.
#>
param([switch]$Quiet)

$ErrorActionPreference = 'Stop'
$tests = @('parse-check.ps1', 'sidecar-boot-test.ps1', 'verify-report-test.ps1', 'prompts-test.ps1', 'space-test.ps1', 'profile-test.ps1', 'files-agree-test.ps1', 'hygiene-test.ps1', 'fetch-test.ps1', 'second-run-test.ps1', 'path-handoff-test.ps1', 'stderr-test.ps1', 'uninstall-test.ps1', 'auto-test.ps1', 'comfy-encoding-test.ps1')
$bad = @()

foreach ($t in $tests) {
    $path = Join-Path $PSScriptRoot $t
    if (-not (Test-Path -LiteralPath $path)) { $bad += ($t + ' (missing)'); continue }
    Write-Host ''
    Write-Host ('--- ' + $t)
    # Merging stderr into the output turns every line a test writes there into an error record, and
    # under 'Stop' the first one of those ends the run over a message that is only information.
    # The exit code below is the verdict; the merged output exists to show what failed.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = @(& powershell -NoProfile -ExecutionPolicy Bypass -File $path 2>&1 | ForEach-Object { $_.ToString() })
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($code -ne 0) {
        $bad += $t
        ($out | Select-String -Pattern 'FAIL|Exception|error CS|Cannot' | Select-Object -First 12) |
            ForEach-Object { Write-Host ('    ' + $_.Line.Trim()) }
    } elseif (-not $Quiet) {
        ($out | Select-String -Pattern 'PARSE|CATALOG|passed|as expected' | Select-Object -First 12) |
            ForEach-Object { Write-Host ('    ' + $_.Line.Trim()) }
    }
}

Write-Host ''
if (@($bad).Count -eq 0) {
    Write-Host ('SELFTEST: ' + $tests.Count + ' scripts, all passed')
    exit 0
}
Write-Host ('SELFTEST: FAILED in ' + ($bad -join ', '))
exit 1
