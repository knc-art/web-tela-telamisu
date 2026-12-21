$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
$src  = Join-Path $Repo 'hub\telamisu-server.ps1'

# Lift the three functions out of the sidecar without starting the sidecar.
$tokens = $null; $errs = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($src, [ref]$tokens, [ref]$errs)
if ($errs.Count -gt 0) { throw "parse errors: $($errs.Count)" }
$want = @('Test-ModelPresent', 'Get-EngineDitChoice', 'Get-EngineBootIssues', 'Get-EngineRamBudget', 'Get-ImageDitQuant')
$fns  = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $want -contains $n.Name }, $true)
if (@($fns).Count -ne $want.Count) { throw "found $(@($fns).Count) of $($want.Count) functions" }
Invoke-Expression (($fns | ForEach-Object { $_.Extent.Text }) -join "`r`n")

# The globals those functions read.
$script:EngineCheckpoint     = 'minimax_h3_fl2va_pruned_int8_convrot.safetensors'
$script:EngineCheckpointInt4 = 'minimax-h3-fl2va-int4.safetensors'
$script:EngineLora           = 'minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors:1:fold'
$script:Profiles = @{
    small     = @{ te = 'minimax_h3_text_encoder_w4a8.safetensors'; ram = '12gb' }
    lite      = @{ te = 'minimax_h3_text_encoder_w4a8.safetensors'; ram = '14gb' }
    dedicated = @{ te = 'minimax_h3_text_encoder_int8.safetensors'; ram = '64gb' }
}
$script:ProfileNames = @('dedicated', 'lite', 'small')

$Root = Join-Path $env:TEMP 'teladit'
$Models = Join-Path $Root 'models'
Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path (Join-Path $Models 'diffusion_models') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $Models 'text_encoders')   -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $Models 'vae')              -Force | Out-Null
foreach ($f in @($EngineCheckpoint, 'minimax_h3_text_encoder_w4a8.safetensors', 'minimax_h3_text_encoder_int8.safetensors',
                 'minimax_h3_video_vae_int8_convrot.safetensors', 'minimax_h3_audio_vae_fp32.safetensors')) {
    New-Item -ItemType File -Path (Join-Path $Models (Join-Path 'diffusion_models' $f)) -Force | Out-Null
}
New-Item -ItemType File -Path (Join-Path $Models 'diffusion_models\minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors') -Force | Out-Null
$int4Path = Join-Path $Models 'diffusion_models\minimax-h3-fl2va-int4.safetensors'
$script:ModelsDir = $Models

$fails = 0
$checks = 0
function Check($name, $cond, $detail) {
    $script:checks++
    if ($cond) { Write-Host ("PASS  " + $name) }
    else { $script:fails++; Write-Host ("FAIL  " + $name + "   " + $detail) }
}
function Set-Int4($on) {
    if ($on) { New-Item -ItemType File -Path $int4Path -Force | Out-Null }
    else { Remove-Item -LiteralPath $int4Path -Force -ErrorAction SilentlyContinue }
}

# 1 - the installer said four-bit, and the file is there.
Set-Int4 $true; $script:DitHint = 'w4a8'
$c = Get-EngineDitChoice -ProfileName 'dedicated'
Check 'hint w4a8 picks the 11 GB file' ($c.checkpoint -eq $EngineCheckpointInt4) $c.checkpoint
Check 'hint w4a8 sets --quant dit=w4a8' ($c.quant -eq 'dit=w4a8') $c.quant
Check 'hint w4a8 swaps the LoRA to :branch' ($c.lora -like '*:branch') $c.lora
Check 'no boot warning when the chosen file exists' ((Get-EngineBootIssues -ProfileName 'small').missing.Count -eq 0) 'clean'

# 2 - the installer said four-bit but the file is gone: fall back, and say why.
Set-Int4 $false; $script:DitHint = 'w4a8'
$c = Get-EngineDitChoice -ProfileName 'small'
Check 'missing 4-bit falls back to int8' ($c.checkpoint -eq $EngineCheckpoint) $c.checkpoint
Check 'fallback keeps dit=int8' ($c.quant -eq 'dit=int8') $c.quant
Check 'fallback keeps the :fold LoRA' ($c.lora -like '*:fold') $c.lora
Check 'fallback explains itself' ($c.why -like '*not in the models folder*') $c.why

# 3 - the installer said int8, four-bit on disk does not change the answer.
Set-Int4 $true; $script:DitHint = 'int8'
$c = Get-EngineDitChoice -ProfileName 'small'
Check 'hint int8 wins over the small card' ($c.checkpoint -eq $EngineCheckpoint) $c.checkpoint
Check 'hint int8 credits profile.txt' ($c.why -like '*profile.txt*') $c.why
Check 'hint int8 on a small card warns at boot' ((((Get-EngineBootIssues -ProfileName 'small').warnings) -join ' ') -like '*install.bat again*') ((Get-EngineBootIssues -ProfileName 'small').warnings -join ';')
Check 'hint int8 on a big card stays quiet' ((((Get-EngineBootIssues -ProfileName 'dedicated').warnings) -join ' ') -notlike '*19.5 GB*') ((Get-EngineBootIssues -ProfileName 'dedicated').warnings -join ';')

# 4 - no second line at all: the card decides.
Set-Int4 $true; $script:DitHint = 'auto'
$c = Get-EngineDitChoice -ProfileName 'small'
Check 'auto + small takes four-bit when installed' ($c.checkpoint -eq $EngineCheckpointInt4) $c.checkpoint
$c = Get-EngineDitChoice -ProfileName 'lite'
Check 'auto + lite takes four-bit when installed' ($c.quant -eq 'dit=w4a8') $c.quant
$c = Get-EngineDitChoice -ProfileName 'dedicated'
Check 'auto + dedicated keeps int8' ($c.checkpoint -eq $EngineCheckpoint) $c.checkpoint

# 5 - auto on a small card with no four-bit file: boot must warn.
Set-Int4 $false; $script:DitHint = 'auto'
$c = Get-EngineDitChoice -ProfileName 'small'
Check 'auto + small with no 4-bit falls back' ($c.quant -eq 'dit=int8') $c.quant
Check 'small card with no 4-bit file warns' (((Get-EngineBootIssues -ProfileName 'small').warnings -join ' ') -like '*19.5 GB*') 'no warning'
Check 'dedicated card with no 4-bit file stays quiet' (((Get-EngineBootIssues -ProfileName 'dedicated').warnings -join ' ') -notlike '*19.5 GB*') 'warned on a big card'

# 6 - a missing checkpoint must be reported, not silently booted.
Rename-Item -LiteralPath (Join-Path $Models 'diffusion_models\minimax_h3_fl2va_pruned_int8_convrot.safetensors') 'gone.tmp'
$boot = Get-EngineBootIssues -ProfileName 'dedicated'
Check 'missing checkpoint blocks the boot' ($boot.missing.Count -ge 1) 'no missing rows'
Check 'missing checkpoint names the file' ((($boot.missing -join ' ') -like '*minimax_h3_fl2va_pruned_int8*')) ($boot.missing -join ';')
Rename-Item -LiteralPath (Join-Path $Models 'diffusion_models\gone.tmp') 'minimax_h3_fl2va_pruned_int8_convrot.safetensors'

# 7 - the real profile.txt parsing block, run against a two-line file.
$pf = Join-Path $Root 'profile.txt'
Set-Content -LiteralPath $pf -Value @('small', 'w4a8') -Encoding ASCII
$DefaultProfile = ''
$script:DitHint = 'auto'
$lines = @(((Get-Content -LiteralPath $pf -Raw) -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($lines.Count -gt 0) { $DefaultProfile = $lines[0] }
if ($lines.Count -gt 1 -and @('w4a8','int8') -contains $lines[1].ToLower()) { $script:DitHint = $lines[1].ToLower() }
Check 'profile.txt line 1 -> profile' ($DefaultProfile -eq 'small') $DefaultProfile
Check 'profile.txt line 2 -> dit hint' ($script:DitHint -eq 'w4a8') $script:DitHint
Set-Content -LiteralPath $pf -Value 'lite' -Encoding ASCII
$lines = @(((Get-Content -LiteralPath $pf -Raw) -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$h = 'auto'; if ($lines.Count -gt 1 -and @('w4a8','int8') -contains $lines[1].ToLower()) { $h = $lines[1].ToLower() }
Check 'one-line profile.txt leaves the hint on auto' ($h -eq 'auto') $h
Set-Content -LiteralPath $pf -Value @('lite', 'W4A8') -Encoding ASCII
$lines = @(((Get-Content -LiteralPath $pf -Raw) -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$h = 'auto'; if ($lines.Count -gt 1 -and @('w4a8','int8') -contains $lines[1].ToLower()) { $h = $lines[1].ToLower() }
Check 'line 2 is case-insensitive' ($h -eq 'w4a8') $h
Set-Content -LiteralPath $pf -Value @('lite', 'bf16') -Encoding ASCII
$lines = @(((Get-Content -LiteralPath $pf -Raw) -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$h = 'auto'; if ($lines.Count -gt 1 -and @('w4a8','int8') -contains $lines[1].ToLower()) { $h = $lines[1].ToLower() }
Check 'a line 2 we cannot boot is ignored' ($h -eq 'auto') $h

# RAM figure a standalone `tela render` line may claim.
Write-Host "`n== what a standalone render is told it may use =="
$script:Profile = 'none'; $DefaultProfile = 'small'
Check 'a small box renders with the small RAM figure' ((Get-EngineRamBudget) -eq '12gb') (Get-EngineRamBudget)
$DefaultProfile = 'dedicated'
Check 'a big box keeps 64 GB' ((Get-EngineRamBudget) -eq '64gb') (Get-EngineRamBudget)
$script:Profile = 'lite'
Check 'a profile that actually started wins over the file' ((Get-EngineRamBudget) -eq '14gb') (Get-EngineRamBudget)
$script:Profile = 'nonsense'; $DefaultProfile = 'nonsense'
Check 'an unrecognised profile falls back to dedicated' ((Get-EngineRamBudget) -eq '64gb') (Get-EngineRamBudget)
$script:Profile = 'none'; $DefaultProfile = 'small'

# The quant for a CLI still - deliberately independent of the video choice.
Write-Host "`n== the quant a still is started with =="
$img = 'minimax_h3_image_pruned_int8_convrot.safetensors'
Check 'the int8 image DiT is told int8' ((Get-ImageDitQuant -Checkpoint $img) -eq 'dit=int8') (Get-ImageDitQuant -Checkpoint $img)
Check 'a four-bit image DiT is not told int8' ((Get-ImageDitQuant -Checkpoint 'h3_image_int4.safetensors') -eq 'dit=w4a8') (Get-ImageDitQuant -Checkpoint 'h3_image_int4.safetensors')
$script:DitHint = 'w4a8'
Check 'a still says int8 even when the video pair is four-bit' ((Get-ImageDitQuant -Checkpoint $img) -eq 'dit=int8') (Get-ImageDitQuant -Checkpoint $img)
$script:DitHint = 'auto'

Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
Write-Host $(if ($fails -eq 0) { ('DIT CHOICE: all ' + $script:checks + ' checks passed') } else { "DIT CHOICE: $fails FAILED" })
exit $(if ($fails -eq 0) { 0 } else { 1 })
