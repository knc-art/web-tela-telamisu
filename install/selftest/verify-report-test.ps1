$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
. (Join-Path $Repo 'install\plan.ps1')
. (Join-Path $Repo 'install\verify.ps1')
$cat = Get-Content -LiteralPath (Join-Path $Repo 'install\catalog.json') -Raw | ConvertFrom-Json

$Int8 = 'minimax_h3_fl2va_pruned_int8_convrot.safetensors'
$Int4 = 'minimax-h3-fl2va-int4.safetensors'
$Root = Join-Path $env:TEMP 'telaverify'
Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue

$fails = 0
$script:n = 0
function Case {
    param([string]$name, [string[]]$files, [string[]]$profileLines,
          [string]$bootText, [string]$modelText, [string]$modelVerdict, [string[]]$absent)
    $script:n++
    $slug = ($name -replace '[^A-Za-z0-9]', '')
    $models = Join-Path $Root ('m_' + $slug)
    $repo   = Join-Path $Root ('r_' + $slug)
    New-Item -ItemType Directory -Path (Join-Path $models 'diffusion_models') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $repo 'hub') -Force | Out-Null
    foreach ($f in $files) { New-Item -ItemType File -Path (Join-Path $models ('diffusion_models\' + $f)) -Force | Out-Null }
    if ($profileLines) { Set-Content -LiteralPath (Join-Path $repo 'hub\profile.txt') -Value $profileLines -Encoding ASCII }
    $q = (Split-Path -Qualifier $models) + '\'
    $machine = @{ engine = @{ found = $false; exe = $null }
                  disks  = @(@{ root = $q; free_gb = 500.0; media = 'nvme' }) }
    $rows = @(Get-VerifyReport -Machine $machine -Catalog $cat -ModelsDir $models -Profile 'dedicated' -RepoRoot $repo)
    $boot  = @($rows | Where-Object { $_.label -like '*boot*' })
    $model = @($rows | Where-Object { $_.label -like 'which video model*' })
    $bTxt  = if ($boot.Count)  { ($boot[0].label + ' | ' + $boot[0].detail) } else { '(no boot row)' }
    $mTxt  = if ($model.Count) { ($model[0].label + ' | ' + $model[0].verdict + ' | ' + $model[0].detail) } else { '(no model row)' }
    $all   = ($rows | ForEach-Object { ($_.label + '|' + $_.verdict + '|' + $_.detail) }) -join ' ;; '
    Write-Host ('--- ' + $name)
    Write-Host ('    ' + $bTxt)
    Write-Host ('    ' + $mTxt)
    $bad = 0
    if ($bootText -and $bTxt -notlike ('*' + $bootText + '*')) { Write-Host ('    FAIL boot should contain: ' + $bootText); $bad++ }
    if ($modelText -and $all -notlike ('*' + $modelText + '*')) { Write-Host ('    FAIL report should contain: ' + $modelText); $bad++ }
    if ($modelVerdict -and (-not $model.Count -or $model[0].verdict -ne $modelVerdict)) { Write-Host ('    FAIL model verdict should be: ' + $modelVerdict); $bad++ }
    foreach ($a in @($absent)) {
        if ($a -and ($mTxt -like ('*' + $a + '*'))) { Write-Host ('    FAIL model row should not say: ' + $a); $bad++ }
    }
    if ($bad -eq 0) { Write-Host '    PASS' } else { $script:fails += $bad }
}

Case 'both formats, line 2 = w4a8'         @($Int8, $Int4) @('dedicated', 'w4a8') 'both boot formats are installed' 'and that file is there' 'ok' $null
Case 'both formats, line 2 = int8'         @($Int8, $Int4) @('dedicated', 'int8') 'both boot formats are installed' 'and that file is there' 'ok' $null
Case 'only int8 on disk, line 2 = w4a8'    @($Int8)        @('dedicated', 'w4a8') 'one format is enough' 'but it is not under' 'no' $null
Case 'only 4-bit on disk, line 2 = int8'   @($Int4)        @('dedicated', 'int8') 'one format is enough' 'but it is not under' 'no' $null
Case 'only 4-bit on disk, no line 2'       @($Int4)        @('dedicated')         'one format is enough' 'no second line' 'note' $null
Case 'nothing installed, line 2 = w4a8'    @()             @('dedicated', 'w4a8') 'neither of these' '11 GB four-bit pair' 'note' @('but it is not under')
Case 'line 2 is not a model we can boot'   @($Int8)        @('dedicated', 'bf16') 'one format is enough' 'not a model this launcher can boot' 'note' $null
Case 'no profile.txt at all'               @($Int8)        @()                    'one format is enough' 'not written yet' $null @('which video model')

Write-Host ''
Write-Host '== the ComfyUI row =='
# The test PC's video half worked and the page's image mode 503'd with nothing said at install
# time: the report has to say so, when the probe asked and when it did not.
$cm = Join-Path $Root 'm_comfy'
$cr = Join-Path $Root 'r_comfy'
New-Item -ItemType Directory -Path $cm -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $cr 'hub') -Force | Out-Null
$base = @{ engine = @{ found = $false; exe = $null }; disks = @() }
$mNC  = @{} + $base; $mNC.comfy  = @{ found = $false; paths = @() }
$mFC  = @{} + $base; $mFC.comfy  = @{ found = $true;  paths = @((Join-Path $Root 'ComfyUI_windows_portable')) }
$rowsNone = @(Get-VerifyReport -Machine $base -Catalog $cat -ModelsDir $cm -Profile 'dedicated' -RepoRoot $cr)
$rowsMiss = @(Get-VerifyReport -Machine $mNC  -Catalog $cat -ModelsDir $cm -Profile 'dedicated' -RepoRoot $cr)
$rowsHave = @(Get-VerifyReport -Machine $mFC  -Catalog $cat -ModelsDir $cm -Profile 'dedicated' -RepoRoot $cr)
$rowNone = @($rowsNone | Where-Object { $_.label -eq 'ComfyUI (image buttons)' })
$rowMiss = @($rowsMiss | Where-Object { $_.label -eq 'ComfyUI (image buttons)' })
$rowHave = @($rowsHave | Where-Object { $_.label -eq 'ComfyUI (image buttons)' })
function Extra {
    param([string]$name, [bool]$cond, [string]$got)
    $script:n++
    if ($cond) { Write-Host ('    PASS  ' + $name) } else { Write-Host ('    FAIL  ' + $name + '   got: ' + $got); $script:fails++ }
}
Extra 'a machine nobody probed has no ComfyUI row' ($rowNone.Count -eq 0) ($rowNone.Count)
Extra 'a missing ComfyUI is a note that says what to do' ($rowMiss.Count -eq 1 -and $rowMiss[0].verdict -eq 'note' -and ($rowMiss[0].detail -like '*INSTALL.md*')) (($rowMiss | ForEach-Object { $_.verdict + ': ' + $_.detail }) -join '; ')
Extra 'a found ComfyUI is ok and says where' ($rowHave.Count -eq 1 -and $rowHave[0].verdict -eq 'ok' -and ($rowHave[0].detail -like '*ComfyUI_windows_portable*')) (($rowHave | ForEach-Object { $_.verdict + ': ' + $_.detail }) -join '; ')

Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host $(if ($fails -eq 0) { 'VERIFY ROWS: all ' + $script:n + ' cases as expected' } else { 'VERIFY ROWS: ' + $fails + ' FAILED' })
exit $(if ($fails -eq 0) { 0 } else { 1 })
