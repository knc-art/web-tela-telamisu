$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest
. (Join-Path $Repo 'install\prompts.ps1')
. (Join-Path $Repo 'install\probe.ps1')
. (Join-Path $Repo 'install\plan.ps1')

# Which drive gets recommended for 70-90 GB of weights, and what the plan says about the room left
# afterwards, are the two numbers a person decides with. Both were only ever exercised on whatever
# drives this one PC happens to have. Here they are run against drives that do not exist: a desktop
# with a SATA SSD and a big spinning backup disk, a laptop with one nearly full NVMe, a machine with
# nothing but USB, a network share. Nothing is written, nothing is measured on the real machine
# except in the two checks that deliberately point at a drive the probe never saw.
$script:Printed = @()
function Write-Host {
    param([Parameter(Position = 0, ValueFromRemainingArguments = $true)]$Object, [object]$ForegroundColor)
    $script:Printed += ($Object | Out-String)
}
function T { param([string]$s) [Console]::WriteLine($s) }
Remove-Item -LiteralPath (Join-Path $env:TEMP 'tela_space_log.txt') -Force -ErrorAction SilentlyContinue
Initialize-Ui -LogPath (Join-Path $env:TEMP 'tela_space_log.txt') -Verbose
$script:Ui.NonInteractive = $true
$script:Ui.DryRun = $true

$fails  = 0
$checks = 0
function Check($name, $cond, $got) {
    $script:checks++
    if ($cond) { T ('PASS  ' + $name) }
    else { $script:fails++; T ('FAIL  ' + $name + '   got: ' + $got) }
}
function PrintedText { ($script:Printed -join "`n") }
function Clear-Printed { $script:Printed = @() }
function D($letter, $free, $total, $media, $fixed) {
    if ($null -eq $fixed) { $fixed = $true }
    @{ letter = $letter; root = ($letter + ':\'); label = ''; total_gb = [double]$total
       free_gb = [double]$free; media = $media; fixed = $fixed; note = '' }
}
$cat = Read-InstallCatalog
Check 'the catalog prices comfort at 120 GB' ([double]$cat.disk.recommended_free_gb -eq 120) $cat.disk.recommended_free_gb
Check 'and a floor of 70 GB for the weights'  ([double]$cat.disk.minimum_free_gb -eq 70) $cat.disk.minimum_free_gb

T ''
T '== which drive gets recommended =='
# The machine this app is written for: a roomy NVMe system disk, a SATA SSD, and a huge spinning
# disk that is the biggest thing in the box and the worst place for weights.
$desktop = @(
    (D 'C' 288 1905 'nvme' $true),
    (D 'D' 900 1905 'ssd' $true),
    (D 'E' 3900 4000 'hdd' $true)
)
$r = Select-DefaultModelsDir -Disks $desktop -Catalog $cat
Check 'a fast drive wins over the biggest drive' ($r.letter -eq 'D') $r.letter
Check 'the folder it suggests is tela\models on it' ($r.dir -eq 'D:\tela\models') $r.dir
Check 'and the note says why' ($r.note -like '*most room of the fast drives*') $r.note
Check 'the spinning disk is never the pick while a fast one has room' ($r.letter -ne 'E') $r.letter

# Same box with no NVMe at all - the old rule looked only at NVMe and would have
# dropped the weights on C: out of sight, then recommended C:.
$no_nvme = @(
    (D 'C' 210 500 'ssd' $true),
    (D 'D' 900 1905 'ssd' $true),
    (D 'E' 3900 4000 'hdd' $true)
)
$r = Select-DefaultModelsDir -Disks $no_nvme -Catalog $cat
Check 'with no NVMe, the fastest disk with room still wins' ($r.letter -eq 'D') $r.letter
Check 'and not the system drive out of habit' ($r.letter -ne 'C') $r.letter

# One NVMe, nearly full, next to a half-empty spinning disk: fast still beats room, but
# the screen has to say the weights may not fit.
$laptop = @(
    (D 'C' 40 465 'nvme' $true),
    (D 'D' 3500 4000 'hdd' $true)
)
$r = Select-DefaultModelsDir -Disks $laptop -Catalog $cat
Check 'a fast drive under the floor still beats a spinning one' ($r.letter -eq 'C') $r.letter
Check 'and the note says it may not all fit' ($r.note -like '*may not all fit*') $r.note

# Fast drive with room for the weights but not room to breathe.
$tight_fast = @( (D 'C' 95 900 'nvme' $true), (D 'D' 20 118 'hdd' $true) )
$r = Select-DefaultModelsDir -Disks $tight_fast -Catalog $cat
Check 'between the floor and comfort it says so plainly' ($r.letter -eq 'C' -and $r.note -like '*under the 120*') $r.note

# Nothing fast at all. Warn and carry on, because the machine is theirs.
$spinning = @( (D 'C' 120 500 'hdd' $true), (D 'D' 3500 4000 'hdd' $true) )
$r = Select-DefaultModelsDir -Disks $spinning -Catalog $cat
Check 'with no fast drive the biggest fixed disk is offered' ($r.letter -eq 'D') $r.letter
Check 'and the note says no fast drive was found' ($r.note -like '*no fast drive*') $r.note

# Removable and network storage is never the recommendation while a fixed drive exists.
$with_usb = @( (D 'C' 300 900 'ssd' $true), (D 'F' 7000 8000 'usb' $false) )
$r = Select-DefaultModelsDir -Disks $with_usb -Catalog $cat
Check 'an 8 TB USB stick does not beat the internal drive' ($r.letter -eq 'C') $r.letter
$usb_only = @( (D 'F' 7000 8000 'usb' $false), (D 'G' 1200 2000 'usb' $false) )
$r = Select-DefaultModelsDir -Disks $usb_only -Catalog $cat
Check 'a box with nothing but USB still gets an answer' ($r.letter -eq 'F') $r.letter
Check 'with the unplug warning on it' ($r.note -like '*unplugged*') $r.note

# A machine that reports nothing: it must not crash, and it must not invent a drive.
$r = Select-DefaultModelsDir -Disks @() -Catalog $cat
Check 'no readable drives still gives a folder' ($r.dir -like '*tela\models') $r.dir
Check 'and admits it could not read the machine' ($r.note -like '*no drive could be read*') $r.note
# Nor does a catalog missing its numbers stop it: the built-in 120 GB applies.
$no_cat = Select-DefaultModelsDir -Disks @( (D 'C' 130 900 'nvme' $true) ) -Catalog $null
Check 'a catalog without the numbers still knows 120 GB' ($no_cat.note -like '*most room of the fast drives*') $no_cat.note
Check 'every suggestion is a folder, never a bare drive' ((Select-DefaultModelsDir -Disks $desktop -Catalog $cat).dir -notmatch '^[A-Z]:\\$') 'bare root'

T ''
T '== free space for a folder the probe never saw =='
$disks = @( (D 'C' 300 1905 'nvme' $true) )
$d1 = Get-DriveFree -Path 'C:\tela\models' -Disks $disks
Check 'a drive in the list answers from the list' ($d1.ok -and $d1.free_gb -eq 300 -and $d1.media -eq 'nvme' -and -not $d1.note) ($d1 | Out-String)
# Deliberately aimed at a real drive the fake list does not contain.
$real = $null
foreach ($pd in @(Get-PSDrive -PSProvider FileSystem)) {
    if ("$($pd.Name)".Length -eq 1 -and "$($pd.Name)" -ne 'C' -and $null -ne $pd.Free) { $real = "$($pd.Name)"; break }
}
if (-not $real) { $real = 'C' }
$d2 = Get-DriveFree -Path ($real + ':\somewhere') -Disks $disks
Check 'a drive missing from the list is read live' ($d2.ok -and $d2.letter -eq $real -and $d2.free_gb -gt 0) ($d2 | Out-String)
Check 'and says it was measured just now' ($d2.note -like '*not in the list*') $d2.note
$d3 = Get-DriveFree -Path 'Z:\tela\models' -Disks $disks
Check 'a drive that is not there says so instead of 0' ((-not $d3.ok) -and $d3.note -like '*could not be read*') ($d3 | Out-String)
$d4 = Get-DriveFree -Path '\\files\share\models' -Disks $disks
Check 'a network share is named as one' ((-not $d4.ok) -and $d4.note -like '*network share*') $d4.note
$d5 = Get-DriveFree -Path 'relative\models' -Disks $disks
Check 'a path with no drive letter is admitted' ((-not $d5.ok) -and $d5.note -like '*no drive letter*') $d5.note

T ''
T '== the spill folder sits beside the weights, where the launcher looks =='
function New-Machine($disks) {
    @{ catalog = $cat; disks = $disks; vram_gb = 24; gpu_count = 1
       gpu = @{ cards = @(@{ name = 'a test card'; vram_mb = 24576; driver = '0.0.0' }) }
       ram = @{ total_gb = 64.0; free_gb = 40.0; cores = 8; pagefile_mb = 0 }
       engine = @{ found = $true; exe = '' }; ffmpeg = @{ found = $true }; comfy = @{ found = $false } }
}
$goals = @($cat.goals | Where-Object { $_.id -eq 'video' })
$mach = New-Machine @( (D 'D' 900 1905 'nvme' $true), (D 'C' 300 1905 'ssd' $true) )
$plan = New-InstallPlan -Machine $mach -Catalog $cat -Goals $goals -ProfileName 'dedicated' -ModelsDir 'D:\tela\models' -VideoModel 'light'
Check 'spill lands on the drive the models live on' ($plan.spill -eq 'D:\tela\spill') $plan.spill
Check 'never on the system drive behind their back' ($plan.spill -notlike 'C:\*') $plan.spill
Check 'the plan prices what it has to fetch' ($plan.fetch_gb -gt 0) $plan.fetch_gb
$root = New-InstallPlan -Machine $mach -Catalog $cat -Goals $goals -ProfileName 'dedicated' -ModelsDir 'D:\' -VideoModel 'light'
Check 'a models folder that is a whole drive is noticed' ((@($root.notes) -join ' ') -like '*whole drive*') ((@($root.notes) -join ' '))
Check 'and the spill folder is not filed under ..\ ' ($root.spill -notlike '*..*' -and $root.spill -eq 'D:\spill') $root.spill
$rel = New-InstallPlan -Machine $mach -Catalog $cat -Goals $goals -ProfileName 'dedicated' -ModelsDir 'models-here' -VideoModel 'light'
Check 'a folder with no drive letter keeps spill beside it' ($rel.spill -eq 'models-here\spill') $rel.spill
Check 'and the plan says the drive is whichever it turns out to be' ((@($rel.notes) -join ' ') -like '*no drive letter*') ((@($rel.notes) -join ' '))

T ''
T '== what the plan says about the room left =='
Clear-Printed
Show-Plan -Plan $plan -Machine $mach -Goals $goals | Out-Null
$txt = PrintedText
Check 'the drive line shows now and afterwards' ($txt -match 'drive D' -and $txt -match 'GB free now' -and $txt -match 'GB free afterwards') 'no drive line'
$want_after = [math]::Round(900.0 - $plan.fetch_gb - 20.0, 1)
Check 'and the arithmetic subtracts the download and a reserve' ($txt -match ([regex]::Escape($want_after.ToString()))) ('expected ' + $want_after + ' GB afterwards')
# Same plan on a drive that ran out of room: the warning has to fire and must not refuse.
$cramped = New-Machine @( (D 'D' $([math]::Round($plan.fetch_gb + 25.0, 1)) 500 'nvme' $true) )
Clear-Printed
Show-Plan -Plan $plan -Machine $cramped -Goals $goals | Out-Null
$txt = PrintedText
Check 'a tight drive gets the spill-and-videos warning' ($txt -like '*spill files*' -and $txt -like '*still works*') 'no warning printed'
Check 'the warning names the number it is short of' ($txt -match 'under the 10 GB') $txt.Substring(0, [Math]::Min(120, $txt.Length))
# A drive the probe missed still has to be arithmetic'd, not silently skipped.
Clear-Printed
$blind = New-Machine @()
Show-Plan -Plan $plan -Machine $blind -Goals $goals | Out-Null
Check 'a drive nobody probed is still priced' ((PrintedText) -match 'GB free afterwards' -or (PrintedText) -like '*free space after the download cannot be worked out*') (PrintedText)

T ''
T '== the rules that must stay true in the source =='
$planSrc = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes((Join-Path $Repo 'install\plan.ps1')))
Check 'no spill path is built out of ..\ anymore' ($planSrc -notlike '*..\spill*') 'found ..\spill'
$instSrc = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes((Join-Path $Repo 'install.ps1')))
Check 'the chosen folder is checked for free space by drive, not by scanning a list' ($instSrc -like '*Get-DriveFree*') 'no Get-DriveFree'
Check 'and a folder nothing can be written into is found before the download' ($instSrc -like '*tela-write-check*' -and $instSrc -like '*nothing could be written to*') 'no write check'
$probeSrc = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes((Join-Path $Repo 'install\probe.ps1')))
Check 'the recommendation rule lives in one function' (([regex]::Matches($probeSrc, 'function Select-DefaultModelsDir')).Count -eq 1) 'not once'
Check 'nobody asks Split-Path for a drive it might not have' ($instSrc -notmatch 'Split-Path\s+-Qualifier' -and ([regex]::Matches($planSrc, 'Split-Path\s+-Qualifier')).Count -eq 1) ('install: ' + ([regex]::Matches($instSrc, 'Split-Path\s+-Qualifier')).Count + ' plan: ' + ([regex]::Matches($planSrc, 'Split-Path\s+-Qualifier')).Count)
Check 'and no drive is ever refused for being slow' ($probeSrc -notlike '*Stop-Install*' -and $instSrc -like '*You picked this drive*') 'probe refuses'

Remove-Item -LiteralPath (Join-Path $env:TEMP 'tela_space_log.txt') -Force -ErrorAction SilentlyContinue
T ''
T $(if ($fails -eq 0) { ('SPACE: all ' + $script:checks + ' checks passed') } else { 'SPACE: ' + $fails + ' FAILED' })
exit $(if ($fails -eq 0) { 0 } else { 1 })
