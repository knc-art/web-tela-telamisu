$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

# Every weight this project talks about is named in two places: install\catalog.json says what the
# installer will fetch, and hub\telamisu-server.ps1 holds the exact name it hands to tela.exe. Until
# now nothing checked that those two lists were the same list. A renamed file is the nasty kind of
# drift, because it is silent: the installer cheerfully downloads the old name, the launcher asks the
# engine for the new one, and the first anybody hears of it is tela.exe failing to find a file - after
# a 20 GB download. This file also came out of a second finding: the catalog said the RelayVSR names
# "move with engine versions, so this catalog does not guess them" while the launcher had both of them
# written into it, and had quietly forgotten that the x2 button needs a VAE as well as a checkpoint.
#
# So this reads the launcher's source the way the launcher reads its own variables and holds it
# against the catalog: the three files boot cannot happen without, the text encoder each memory
# profile names, the two video VAEs, the still-image checkpoint, the --quant flag each video format
# needs, the LoRA suffix swap, and the pair of names behind the x2 button. Anything the launcher
# hardcodes that we deliberately do NOT install has to be listed below by name with a reason, so that
# a new hardcoded weight forces a decision instead of becoming tomorrow's silent mismatch.

$fails = 0
$checks = 0
function T([string]$s) { [Console]::WriteLine($s) }
function Check($name, $cond, $got) {
    $script:checks++
    if ($cond) { T ('PASS  ' + $name) }
    else { $script:fails++; T ('FAIL  ' + $name + '   got: ' + $got) }
}
function SameSet($a, $b) { (@(Compare-Object @($a | Sort-Object) @($b | Sort-Object)).Count -eq 0) }

$Server  = Join-Path $Repo 'hub\telamisu-server.ps1'
$CatFile = Join-Path $Repo 'install\catalog.json'
$DocsFile = Join-Path $Repo 'docs\INSTALL.md'
$Txt  = Get-Content -LiteralPath $Server -Raw -Encoding UTF8
$Docs = Get-Content -LiteralPath $DocsFile -Raw -Encoding UTF8
$Cat  = Get-Content -LiteralPath $CatFile -Raw -Encoding UTF8 | ConvertFrom-Json

# ---- read the launcher's own names out of its source -------------------------------------------
function Assigned([string]$var) {
    $pat = '(?m)^\s*' + [regex]::Escape('$' + $var) + '\s*=\s*''([^'']+)'''
    $m = [regex]::Match($Txt, $pat)
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}
function TeFor([string]$profile) {
    # one line of the launcher's $Profiles table:  lite = @{ ... te = 'file.safetensors' }
    $pat = '(?m)^\s*' + [regex]::Escape($profile) + '\s*=\s*@\{.*?te\s*=\s*''([^'']+)'''
    $m = [regex]::Match($Txt, $pat)
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}
function Bare([string]$name) { return (($name -split '\\')[-1]) }
function WeightNames([string]$text) {
    $out = @()
    foreach ($m in [regex]::Matches($text, '''([^''\r\n]*\.safetensors)''')) { $out += $m.Groups[1].Value }
    return $out
}

$Ck       = Assigned 'EngineCheckpoint'
$CkInt4   = Assigned 'EngineCheckpointInt4'
$LoraRaw  = Assigned 'EngineLora'
$LoraBare = (($LoraRaw -split ':')[0])
$ImgDefault = ''
$mImg = [regex]::Match($Txt, '\$Preferred\s*=\s*''([^'']+)''')
if ($mImg.Success) { $ImgDefault = $mImg.Groups[1].Value }
$BootVaes = @()
$mVae = [regex]::Match($Txt, 'foreach\s*\(\$v in @\(([^)]*)\)\)')
if ($mVae.Success) { $BootVaes = @([regex]::Matches($mVae.Groups[1].Value, '''([^'']+)''') | ForEach-Object { $_.Groups[1].Value }) }
$Profiles3 = @('dedicated', 'lite', 'small')
$Te = @{}
foreach ($p in $Profiles3) { $Te[$p] = TeFor $p }
$QuantsSet  = @([regex]::Matches($Txt, 'quant\s*=\s*''(dit=[^'']+)''')  | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
$ReturnsSet = @([regex]::Matches($Txt, 'return\s*''(dit=[^'']+)''')     | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)

# the upscaler table: id + the two files its button needs
$UpRows = @()
$a = $Txt.IndexOf('$script:UpEngines'); $b = $Txt.IndexOf('$script:KvRx')
if ($a -ge 0 -and $b -gt $a) {
    $cur = $null
    foreach ($line in ($Txt.Substring($a, $b - $a) -split "`n")) {
        if ($line -match 'id\s*=\s*''([^'']+)''') {
            if ($cur) { $UpRows += $cur }
            $cur = [ordered]@{ id = $matches[1]; ckpt = ''; vae = '' }
        }
        elseif ($cur) {
            if ($line -match 'ckpt\s*=\s*''([^'']+)''') { $cur.ckpt = $matches[1] }
            if ($line -match 'vae\s*=\s*''([^'']+)''')  { $cur.vae  = $matches[1] }
        }
    }
    if ($cur) { $UpRows += $cur }
}
$Up = $null
foreach ($r in $UpRows) { if ($r.id -eq 'relayvsr') { $Up = $r } }
$AliasCk = ''
$mAl = [regex]::Match($Txt, '''relayvsr''\s*\{\s*''([^'']+)''')
if ($mAl.Success) { $AliasCk = $mAl.Groups[1].Value }

# ---- the catalog, in the same terms ------------------------------------------------------------
$Files = @($Cat.files)
function Row([string]$id) { foreach ($f in $Files) { if ([string]$f.id -eq $id) { return $f } } return $null }
function RowForFile([string]$name) {
    foreach ($f in $Files) { if ([string]$f.filename -eq $name) { return $f } }
    return $null
}
$CatNames = @()
foreach ($f in $Files) {
    if ($f.filename) { $CatNames += [string]$f.filename }
    foreach ($n in @($f.launcher_needs)) { if ($n) { $CatNames += [string]$n } }
}
$CatNames = @($CatNames | Sort-Object -Unique)
$BootRows = @($Files | Where-Object { $_.role -eq 'boot' })
$Needs = @(@($(if ((Row 'upscale.relayvsr')) { @((Row 'upscale.relayvsr').launcher_needs) } else { @() })) | ForEach-Object { [string]$_ })

T ''
T 'FILES: what the launcher asks for and what the catalog promises are one list'

# ---- 1. the source itself still reads the way this test expects ---------------------------------
Check 'the launcher names its boot checkpoint' ($Ck.EndsWith('.safetensors')) ('read: "' + $Ck + '"')
Check 'and a four-bit twin with a different name' ($CkInt4.EndsWith('.safetensors') -and $CkInt4 -ne $Ck) ('read: "' + $CkInt4 + '"')
Check 'the LoRA is named with its fold suffix' ($LoraRaw.EndsWith(':1:fold')) ('read: "' + $LoraRaw + '"')
Check 'the still-image default is a file name' ($ImgDefault.EndsWith('.safetensors')) ('read: "' + $ImgDefault + '"')
Check 'it warns about exactly two video VAEs' (@($BootVaes).Count -eq 2) (@($BootVaes) -join ', ')
foreach ($p in $Profiles3) {
    Check ('the ' + $p + ' profile names a text encoder') ($Te[$p].EndsWith('.safetensors')) ('read: "' + $Te[$p] + '"')
}
Check 'the :fold suffix survives - the four-bit branch route is retired' `
    (-not $Txt.Replace("`r`n", ' ').Contains("-replace ':fold`$', ':branch'")) 'a branch swap crept back in'

# ---- 2. the three files boot cannot happen without ---------------------------------------------
$ckRow = RowForFile $Ck
Check ('the catalog has a row for ' + $Ck) ($null -ne $ckRow) 'no row'
Check ('  its id is boot.fl2va_dit and its role is boot') ($ckRow.id -eq 'boot.fl2va_dit' -and $ckRow.role -eq 'boot') ($ckRow.id + ' / ' + $ckRow.role)
Check ('  it goes in diffusion_models') ([string]$ckRow.subdir -eq 'diffusion_models') ([string]$ckRow.subdir)
Check ('  19.5 GB is still what the docs call it') ([double]$ckRow.approx_gb -ge 19 -and [double]$ckRow.approx_gb -lt 20) ([string]$ckRow.approx_gb)
$ck4Row = RowForFile $CkInt4
Check ('the catalog has a row for ' + $CkInt4) ($null -ne $ck4Row) 'no row'
Check ('  its id is boot.fl2va_dit_int4 and it is 11 GB-ish') ($ck4Row.id -eq 'boot.fl2va_dit_int4' -and [double]$ck4Row.approx_gb -ge 10 -and [double]$ck4Row.approx_gb -lt 12) ($ck4Row.id + ' / ' + [string]$ck4Row.approx_gb)
$loraRow = RowForFile $LoraBare
Check ('the catalog has the LoRA without its :1:fold suffix') ($null -ne $loraRow) ('no row for ' + $LoraBare)
Check ('  its id is boot.fl2v_lora and it goes in loras') ($loraRow.id -eq 'boot.fl2v_lora' -and [string]$loraRow.subdir -eq 'loras') ($loraRow.id + ' / ' + [string]$loraRow.subdir)
Check '  its note tells you about the fold suffix' (([string]$loraRow.note).Contains(':fold')) ([string]$loraRow.note)
Check '  and about the branch suffix the four-bit pair uses' (([string]$loraRow.note).Contains(':branch')) ([string]$loraRow.note)
$wantBoot = @($Ck, $CkInt4, $LoraBare) + @($BootVaes)
$gotBoot = @($BootRows | ForEach-Object { [string]$_.filename })
Check 'the boot rows and the launcher''s must-have list are the same five files' (SameSet $wantBoot $gotBoot) `
    ('launcher: ' + (@($wantBoot) -join ', ') + ' | catalog: ' + (@($gotBoot) -join ', '))
foreach ($v in @($BootVaes)) {
    $vr = RowForFile $v
    Check ('  ' + $v + ' is a boot row in vae/') ($null -ne $vr -and [string]$vr.subdir -eq 'vae') 'no vae/ row'
}

# ---- 3. every memory profile boots with a file the catalog knows --------------------------------
foreach ($p in $Profiles3) {
    $tr = RowForFile $Te[$p]
    Check ($p + ' boots with a text encoder the catalog has') ($null -ne $tr) ('no row for ' + $Te[$p])
    Check ('  catalog profiles.' + $p + '.text_encoder says the same name') ([string]$Cat.profiles.$p.text_encoder -eq $Te[$p]) ('catalog: ' + [string]$Cat.profiles.$p.text_encoder)
    Check ('  and that row lists ' + $p + ' among its profiles') (@($tr.profiles) -contains $p) (@($tr.profiles) -join ',')
    Check ('  it goes in text_encoders/') ([string]$tr.subdir -eq 'text_encoders') ([string]$tr.subdir)
}

# ---- 4. one video format per session, one flag for both files -----------------------------------
$vm = $Cat.video_model
Check 'video_model.default_for covers all three profiles' (SameSet @($vm.default_for.PSObject.Properties.Name) $Profiles3) (@($vm.default_for.PSObject.Properties.Name) -join ',')
Check 'the two small profiles default to the lighter pair' ($vm.default_for.small -eq 'light' -and $vm.default_for.lite -eq 'light') ('small=' + $vm.default_for.small + ' lite=' + $vm.default_for.lite)
Check 'the dedicated profile defaults to the reference pair' ($vm.default_for.dedicated -eq 'heavy') ('dedicated=' + $vm.default_for.dedicated)
$light = $null; $heavy = $null
foreach ($o in @($vm.options)) { if ($o.id -eq 'light') { $light = $o }; if ($o.id -eq 'heavy') { $heavy = $o } }
Check 'both video answers exist in the catalog' ($null -ne $light -and $null -ne $heavy) 'an option is missing'
Check 'the four-bit answer asks the engine for dit=w4a8' (@($light.pull_quant) -contains 'dit=w4a8') (@($light.pull_quant) -join ',')
Check 'the int8 answer asks for dit=int8' (@($heavy.pull_quant) -contains 'dit=int8') (@($heavy.pull_quant) -join ',')
Check 'the launcher only ever passes one dit= flag for video: dit=int8' (SameSet $QuantsSet @('dit=int8')) ($QuantsSet -join ',')
# The image rule may still return dit=w4a8 on its own: a four-bit still-image DiT carries no turbo
# LoRA, so the fold/branch black-frame trap only ever applied to the video boot path.
Check 'and the still-image rule adds only the image-side four-bit flag' ((@($ReturnsSet | Where-Object { @('dit=int8', 'dit=w4a8') -notcontains $_ }).Count -eq 0) -and @($ReturnsSet).Count -ge 1) ($ReturnsSet -join ',')
Check 'the four-bit answer names both of its files in plain words' `
    (([string]$light.detail).Contains(($CkInt4 -replace '\.safetensors$', '')) -and ([string]$light.detail).Contains('minimax-h3-ref2va-int4')) ([string]$light.detail)
Check 'and the int8 answer names both of its files' `
    (([string]$heavy.detail).Contains(($Ck -replace '\.safetensors$', '')) -and ([string]$heavy.detail).Contains('minimax_h3_ref2va_pruned_int8_convrot')) ([string]$heavy.detail)
$int4Pair = @($Files | Where-Object { ([string]$_.filename) -match 'int4' -and $_.role -ne 'profile' })
Check 'the light answer''s GB is the sum of the two four-bit files' `
    ([math]::Abs([double]$light.gb - (@($int4Pair | Measure-Object -Property approx_gb -Sum).Sum)) -le 0.15) `
    ('option ' + [string]$light.gb + ' vs rows ' + [string](@($int4Pair | Measure-Object -Property approx_gb -Sum).Sum))
$int8Pair = @($Files | Where-Object { $_.id -eq 'boot.fl2va_dit' -or $_.id -eq 'ref2va.int8' })
Check 'the heavy answer''s GB is the sum of the two int8 files' `
    ([math]::Abs([double]$heavy.gb - (@($int8Pair | Measure-Object -Property approx_gb -Sum).Sum)) -le 0.15) `
    ('option ' + [string]$heavy.gb + ' vs rows ' + [string](@($int8Pair | Measure-Object -Property approx_gb -Sum).Sum))

# ---- 5. the x2 upscale button needs two files, and the catalog now says so ----------------------
Check 'the launcher has a relayvsr x2 upscaler entry' ($null -ne $Up) ('ids: ' + (($UpRows | ForEach-Object { $_.id }) -join ','))
Check 'it needs both a checkpoint and a VAE' ($Up.ckpt.EndsWith('.safetensors') -and $Up.vae.EndsWith('.safetensors') -and $Up.ckpt -ne $Up.vae) ($Up.ckpt + ' / ' + $Up.vae)
Check 'the alias the CLI passes names the same checkpoint' ($AliasCk -eq $Up.ckpt) ('alias says ' + $AliasCk)
Check 'the catalog row lists exactly those two names' (SameSet @($Needs) @($Up.ckpt, $Up.vae)) ($Needs -join ', ')
$upRow = Row 'upscale.relayvsr'
Check 'that row is still not fetched by us (no filename of its own)' ($null -eq $upRow.filename) ([string]$upRow.filename)
Check 'and is still discovered through the engine' ([bool]$upRow.discover_from_engine) 'discover_from_engine is off'
$goalUp = $null
foreach ($g in @($Cat.goals)) { if ($g.id -eq 'upscale') { $goalUp = $g } }
Check 'the upscale goal adds exactly that row' (@($goalUp.adds).Count -eq 1 -and @($goalUp.adds)[0] -eq 'upscale.relayvsr') (@($goalUp.adds) -join ',')
Check 'the row points back at the upscale goal' (@($upRow.goals) -contains 'upscale') (@($upRow.goals) -join ',')
Check 'goal GB and row GB say the same number' ([double]$goalUp.gb -eq [double]$upRow.approx_gb) (([string]$goalUp.gb) + ' vs ' + ([string]$upRow.approx_gb))
Check 'both names are spelled out in docs/INSTALL.md' ($Docs.Contains($Up.ckpt) -and $Docs.Contains($Up.vae)) 'the guide still does not name them'
$docsLines = @($Docs -split "`n")
$vaeline = $docsLines | Where-Object { $_.Contains($Up.vae) } | Select-Object -First 1
Check 'the guide puts that VAE where the launcher''s own error message asks for it' (([string]$vaeline).Contains('models\vae\')) ([string]$vaeline)

# ---- 6. the whole vocabulary: nothing hardcoded may drift unnoticed -----------------------------
$All = @(WeightNames $Txt | ForEach-Object { Bare $_ } | Sort-Object -Unique)
$Wild = @($All | Where-Object { $_.Contains('*') })
Check 'only one name in the launcher is a wildcard filter' (SameSet $Wild @('*image*.safetensors')) ($Wild -join ', ')
# Names the launcher asks for that this installer does NOT fetch, and why. Adding to this list is a
# decision about what the installer promises; removing one without naming it elsewhere fails below.
$Exempt = @{
    'qwen_image_2.1_turbo_int8_convrot.safetensors' = 'a ComfyUI-only still model; ComfyUI is detect-only here'
    'qwen3vl_8b_int8_convrot.safetensors'           = 'the text encoder of that ComfyUI-only still model'
    'qwen_image_2.1_vae_bf16.safetensors'           = 'the VAE of that ComfyUI-only still model'
    'z-image-turbo-fp8-e4m3fn.safetensors'          = 'the other ComfyUI-only still model'
    'qwen_3_4b.safetensors'                         = 'the text encoder of that ComfyUI-only still model'
    'ae.safetensors'                                = 'the VAE of that ComfyUI-only still model'
    'relayvsr_x4_int8_convrot.safetensors'          = 'the x4 button: the installer only offers the x2 goal'
    'seedvr2_3b_int8_convrot.safetensors'           = 'the SeedVR2 restorer: not offered as a goal'
    'seedvr2_7b_sharp_fp16.safetensors'             = 'the 7B restorer: not offered as a goal'
    'seedvr2_ema_vae_fp16.safetensors'              = 'the restorers'' VAE: not offered as a goal'
}
$orphans = @($All | Where-Object { -not $_.Contains('*') -and $CatNames -notcontains $_ -and -not $Exempt.ContainsKey($_) })
Check 'every weight the launcher names is either in the catalog or excused here by name' (@($orphans).Count -eq 0) ($orphans -join ', ')
$stale = @($Exempt.Keys | Where-Object { $All -notcontains $_ })
Check 'no excuse below is out of date' (@($stale).Count -eq 0) ($stale -join ', ')
Check 'every excuse says why' (@(@($Exempt.Values) | Where-Object { ([string]$_).Length -lt 12 }).Count -eq 0) 'an excuse is too thin to read'
$comfyNames = @('qwen_image_2.1_turbo_int8_convrot.safetensors', 'z-image-turbo-fp8-e4m3fn.safetensors')
$comfyOk = $true
foreach ($n in $comfyNames) {
    $hit = $false
    foreach ($line in ($Txt -split "`n")) { if ($line.Contains($n) -and $line.Contains("backend = 'comfy'")) { $hit = $true } }
    if (-not $hit) { $comfyOk = $false }
}
Check 'the two still models we excuse really are the ComfyUI ones' ($comfyOk) 'one of them is not marked comfy'
$notInLauncher = @($Files | Where-Object { $_.filename -and -not $Txt.Contains([string]$_.filename) })
Check 'the rows the launcher does not name are only the ones the engine resolves' `
    (SameSet @($notInLauncher | ForEach-Object { $_.id }) @('ref2va.int8', 'ref2va.int4', 'image.vae')) `
    ((@($notInLauncher | ForEach-Object { $_.id }) -join ', '))

# ---- 7. goals and rows point at each other both ways --------------------------------------------
$goalIds = @(@($Cat.goals) | ForEach-Object { $_.id })
$badAdds = @()
foreach ($g in @($Cat.goals)) { foreach ($id in @($g.adds)) { if ($null -eq (Row $id)) { $badAdds += ($g.id + ' -> ' + $id) } } }
Check 'every goal adds a row the catalog has' (@($badAdds).Count -eq 0) ($badAdds -join ', ')
$badBack = @()
foreach ($f in $Files) { foreach ($g in @($f.goals)) { if ($goalIds -notcontains $g) { $badBack += ($f.id + ' -> ' + $g) } } }
Check 'every row names goals the catalog has' (@($badBack).Count -eq 0) ($badBack -join ', ')
$badPair = @()
foreach ($f in $Files) {
    foreach ($g in @($f.goals)) {
        $goal = $null
        foreach ($x in @($Cat.goals)) { if ($x.id -eq $g) { $goal = $x } }
        if ($goal -and @($goal.adds) -notcontains $f.id) { $badPair += ($f.id + ' says ' + $g) }
    }
}
Check 'a row only claims a goal that actually adds it' (@($badPair).Count -eq 0) ($badPair -join ', ')
Check 'still images still bring their own VAE' ((Row 'image.int8').filename -eq $ImgDefault -and $null -ne (Row 'image.vae')) 'the stills pair changed'

T ''
T $(if ($fails -eq 0) { ('FILES: all ' + $script:checks + ' checks passed') } else { 'FILES: ' + $fails + ' FAILED' })
exit $(if ($fails -eq 0) { 0 } else { 1 })
