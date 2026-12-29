$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path   # repo root: two levels up from install\selftest

<#
    The machine that is not this one.

    install.bat now answers the four questions by itself: which drive the weights go on, what to make,
    which video model, and which memory budgets. Those answers come from Select-AutoAnswers in
    install\probe.ps1, and that function is about computers that are not sitting in front of it.
    Running it against THIS PC would prove exactly one thing - what it says about this PC - so every
    machine below is written by hand: the 12 GB card the next test box has, a box with 8 GB of memory,
    a laptop whose only drive is nearly full, a desktop where the fast drive is small and the big one
    spins, and a card too old for the engine at all.

    Nothing here touches a real disk. The drives are rows in a table, and free space is looked up in
    that table - which is precisely what install\probe.ps1 does for any drive it has already measured,
    so the code under test is the code that runs, not a copy of it. The catalog is the real one: a
    decision priced against a made-up catalog is not the decision the installer makes. The one number
    that is allowed to move is the price of the files, and where a case needs a drive of a certain
    size it is built FROM that number instead of hard-coding gigabytes that change when a model does.

    What this cannot check: what a real RTX 3060 reports through nvidia-smi on the day, or whether a
    particular drive is really NVMe. Those answers come from the machine, which is the whole point.
#>

. (Join-Path $Repo 'install\prompts.ps1')
. (Join-Path $Repo 'install\probe.ps1')
. (Join-Path $Repo 'install\plan.ps1')

$fails = 0
$checks = 0
function T([string]$s) { [Console]::WriteLine($s) }
function Check {
    param([string]$name, [bool]$cond, [string]$got = '')
    $script:checks++
    if ($cond) { T ('  ok   ' + $name) }
    else {
        $script:fails++
        T ('  FAIL ' + $name + $(if ($got) { '   got: ' + $got } else { '' }))
    }
}

# --------------------------------------------------------------- the real catalog
$Catalog = Read-InstallCatalog
Check 'the real catalog came with an auto block' (@($Catalog.files).Count -ge 10 -and @($Catalog.auto.goals).Count -gt 0) ('files ' + @($Catalog.files).Count + ', auto goals ' + (@($Catalog.auto.goals) -join ','))
Check 'and that block leaves the still images out' (@($Catalog.auto.goals) -notcontains 'stills') (@($Catalog.auto.goals) -join ',')

# --------------------------------------------------------------- the fake machines
function Disk {
    param([string]$Letter, [double]$Free, [double]$Total, [string]$Media = 'nvme', [string]$Label = '', [bool]$Fixed = $true)
    return @{ letter = $Letter; root = ($Letter + ':\'); free_gb = $Free; total_gb = $Total; media = $Media; fixed = $Fixed; label = $Label }
}
function Machine {
    <# A machine the way Get-TelaMachine hands one over: the same field names, the same shape, no
       hardware. C: is always in the list, so even a folder built from a user profile is priced out of
       this table rather than out of whatever drives this test machine happens to have. #>
    param([double]$Vram, [double]$Ram, [array]$Disks, [string]$Recorded = '', [string]$SysDrive = 'C:')
    $def = Select-DefaultModelsDir -Disks $Disks -Catalog $Catalog
    return @{
        vram_gb = $Vram
        ram = @{ total_gb = $Ram; free_gb = [math]::Round(($Ram * 0.55), 1); cores = 12; pagefile_mb = [int]($Ram * 1024) }
        gpu = @{ cards = @(); source = 'written by hand for this test'; note = '' }
        gpu_count = 1
        disks = @($Disks)
        system_drive = $SysDrive
        recorded_models_dir = $Recorded
        default_models_dir = $def.dir
        default_models_letter = $def.letter
        default_models_note = $def.note
        inventory = @{ dir = $def.dir; present = @(); missing = @(); wrong_size = @() }
        inventory_dir = $def.dir
        engine = @{ found = $false; home = ''; exe = ''; how = ''; other = @() }
        comfy = @{ found = $false; paths = @() }
        errors = @()
    }
}
function Decide {
    param($m, [string]$ModelsDir = '', [string]$VideoModel = '', [string[]]$GoalIds = @(),
          [string]$ProfileName = '', [switch]$AllowTight, [switch]$AllowSlow)
    $a = @{ Machine = $m; Catalog = $Catalog; ModelsDir = $ModelsDir; VideoModel = $VideoModel; GoalIds = $GoalIds; ProfileName = $ProfileName }
    if ($AllowTight) { $a.AllowTight = $true }
    if ($AllowSlow) { $a.AllowSlow = $true }
    return (Select-AutoAnswers @a)
}
function NoteThat {
    param($A, [string]$Pattern)
    foreach ($n in @($A.notes)) { if (([string]$n) -match $Pattern) { return $true } }
    return $false
}

# =============================================================== 1. the RTX 3060 box
# 12 GB of video memory, 16 GB of RAM, a 1 TB NVMe with room, a 4 TB spinning backup disk and a USB
# stick. This is the machine the next test run happens on.
$box = Machine -Vram 12 -Ram 16 -Disks @(
    (Disk 'C' 300 931 'nvme' 'Samsung 970'),
    (Disk 'D' 900 3726 'hdd' 'Backup'),
    (Disk 'E' 400 465 'usb' 'Stick' $false))
$A = Decide $box
Check 'the 3060 box is accepted' ([bool]$A.ok) ('stop: ' + [string]$A.stop)
Check 'a 12 GB card gets the shared-box budgets' ([string]$A.profile -eq 'lite') ([string]$A.profile)
Check 'the reason says what was measured' (([string]$A.profile_why) -match '12') ([string]$A.profile_why)
Check 'and the 11 GB four-bit video pair is what a 12 GB card gets' ([string]$A.video_model -eq 'light') ([string]$A.video_model)
Check 'the video answer comes with a reason a person can read' (([string]$A.video_why).Length -gt 20) ([string]$A.video_why)
Check 'the goals are the ones the catalog calls day one' (@($A.goal_ids) -join ',' -eq (@($Catalog.auto.goals) -join ',')) (@($A.goal_ids) -join ',')
Check 'still images were left out of the decision' (@($A.goal_ids) -notcontains 'stills') (@($A.goal_ids) -join ',')
Check 'and the screen is told why they were left out' (NoteThat $A 'still') ((@($A.notes) -join ' | '))
Check 'the weights go on the NVMe, not on the bigger spinning disk' ([string]$A.models_dir -eq 'C:\tela\models') ([string]$A.models_dir)
Check 'the folder ends in tela\models' (([string]$A.models_dir) -match 'tela\\models$') ([string]$A.models_dir)
Check 'the chosen drive is recorded as nvme' ([string]$A.media -eq 'nvme') ([string]$A.media)
Check 'its free space was priced' ([double]$A.free_gb -eq 300) ([string]$A.free_gb)
Check 'the drive answer names the drive and the money' (([string]$A.dir_why) -match 'C:' -and ([string]$A.dir_why) -match 'GB') ([string]$A.dir_why)
Check 'nothing is warned about a healthy machine' ([string]$A.dir_warning -eq '') ([string]$A.dir_warning)
Check 'the plan mentions the drive Windows lives on' (NoteThat $A 'Windows') ((@($A.notes) -join ' | '))
Check 'the room it wants is more than the files alone' ([double]$A.need_gb -gt [double]$A.estimate_gb) ($A.estimate_gb.ToString() + ' vs ' + $A.need_gb.ToString())
Check 'and the files are priced, not guessed' ([double]$A.estimate_gb -gt 10) ([string]$A.estimate_gb)

# --- the estimate is what the drive has to survive ----------------------------
# Get-AutoCostEstimate exists to price a drive before a plan can be built, so it is compared here
# against the real plan builder and the real catalog. It is allowed to differ in one direction only:
# UPWARDS. A row the engine fetches for itself - the x2 model - is left out of the plan's total,
# because this setup does not download it, and still occupies the drive the moment it is running. A
# folder chosen on 40 GB that ends up holding 43 is a folder with no room left for the render, so the
# estimate counting it is not drift, it is the point. Both numbers moving together is what is checked.
$Goals = @($Catalog.goals | Where-Object { @($A.goal_ids) -contains [string]$_.id })
$truth = @{ tiers = @(); notes = @() }
$Plan = New-InstallPlan -Machine $box -Catalog $Catalog -Goals $Goals -ProfileName $A.profile -ModelsDir $A.models_dir -EngineTruth $truth -VideoModel $A.video_model
Check 'the drive estimate never under-prices what the plan will write' ([double]$A.estimate_gb -ge ([double]$Plan.total_gb - 0.1)) ('estimate ' + $A.estimate_gb.ToString() + ' GB, plan ' + $Plan.total_gb.ToString() + ' GB')
Check 'and never prices the same files twice over either' ([double]$A.estimate_gb -le ([double]$Plan.total_gb * 1.2 + 0.1)) ('estimate ' + $A.estimate_gb.ToString() + ' GB against a plan of ' + $Plan.total_gb.ToString() + ' GB')
Check 'the plan wants to fetch most of it on an empty folder' ([double]$Plan.fetch_gb -gt ([double]$A.estimate_gb * 0.8)) ('fetch ' + $Plan.fetch_gb.ToString() + ' of ' + $A.estimate_gb.ToString())

# =============================================================== 2. fast drive too small
$two = Machine -Vram 12 -Ram 32 -Disks @((Disk 'C' 40 465 'nvme' 'OS'), (Disk 'D' 500 1863 'nvme' 'Data'))
$A = Decide $two
Check 'a small system drive is not picked just because it is C:' ([string]$A.models_dir -eq 'D:\tela\models') ([string]$A.models_dir)
Check 'the reason says the second drive has the room' (([string]$A.dir_why) -match 'D:') ([string]$A.dir_why)
Check 'a 12 GB card stays on the shared budgets even with 32 GB of RAM' ([string]$A.profile -eq 'lite') ([string]$A.profile)

# =============================================================== 3. nowhere to put it
$A = Decide (Machine -Vram 12 -Ram 16 -Disks @((Disk 'C' 12 119 'nvme' 'OS')))
Check 'a box with 12 GB free is stopped before the download' (-not [bool]$A.ok) ('ok=' + [string]$A.ok + ' warn=' + [string]$A.dir_warning)
Check 'the stop is the one that needs the drive table' ([string]$A.stop_kind -eq 'space') ([string]$A.stop_kind)
Check 'it says there is no room, in plain words' (([string]$A.stop) -match 'room') ([string]$A.stop)
Check 'it says how far short' (([string]$A.stop) -match 'short') ([string]$A.stop)
Check 'and what the machine does have is listed' (([string]$A.stop_help) -match 'C:') ([string]$A.stop_help)

# ============================== 4. tight, and the two answers to being tight
# Built from the real price of the files, so this case still means the same thing next month when a
# model in the catalog changes size.
$base = Decide (Machine -Vram 12 -Ram 16 -Disks @((Disk 'C' 400 931 'nvme')))
$est = [double]$base.estimate_gb
$A = Decide (Machine -Vram 12 -Ram 16 -Disks @((Disk 'C' ([math]::Round(($est + 8), 1)) 931 'nvme')))
Check 'a drive that fits with 8 GB to spare is allowed' ([bool]$A.ok) ('stop: ' + [string]$A.stop)
Check 'and is warned about, in numbers' (([string]$A.dir_warning) -match 'GB') ([string]$A.dir_warning)
$tight = Machine -Vram 12 -Ram 16 -Disks @((Disk 'C' ([math]::Round(($est - 2), 1)) 931 'nvme'))
$A = Decide $tight
Check 'a drive smaller than the files themselves is refused' (-not [bool]$A.ok) ('ok=' + [string]$A.ok)
Check 'the refusal is about the space, not the card' ([string]$A.stop_kind -eq 'space') ([string]$A.stop_kind)
$A = Decide $tight -AllowTight
Check '-AllowTight takes the drive anyway' ([bool]$A.ok) ('stop: ' + [string]$A.stop)
Check 'and still says out loud how tight it is' (([string]$A.dir_warning) -match 'GB') ([string]$A.dir_warning)

# =============================================================== 5. not enough memory
$A = Decide (Machine -Vram 12 -Ram 8 -Disks @((Disk 'C' 300 931 'nvme')))
Check '8 GB of RAM steps the budgets down' ([string]$A.profile -eq 'small') ([string]$A.profile)
Check 'and says it stepped down' (([string]$A.profile_why) -match 'stepped down') ([string]$A.profile_why)
$A = Decide (Machine -Vram 12 -Ram 16 -Disks @((Disk 'C' 300 931 'nvme')))
Check '16 GB of RAM carries the lite budgets without a comment about memory' (-not (NoteThat $A 'memory')) ((@($A.notes) -join ' | '))
Check 'a box short of memory is told to close things' ((NoteThat (Decide (Machine -Vram 12 -Ram 8 -Disks @((Disk 'C' 300 931 'nvme')))) 'memory')) 'no memory note'

# =============================================================== 6. a card under the floor
# Built from the catalog's own floor, so this case still means "below what the engine will start on"
# if that number ever moves.
$underFloor = [math]::Max(2.0, [double]$Catalog.profile_floor_vram_gb - 2)
$old = Machine -Vram $underFloor -Ram 16 -Disks @((Disk 'C' 300 931 'nvme'))
$A = Decide $old
Check 'a card below the floor is stopped' (-not [bool]$A.ok) ('vram ' + $underFloor + ' profile ' + [string]$A.profile)
Check 'the stop is the card, so the caller stops before asking anything' ([string]$A.stop_kind -eq 'card') ([string]$A.stop_kind)
Check 'it names the memory the engine wants' (([string]$A.stop) -match 'VRAM') ([string]$A.stop)
Check 'and points at the switch that overrules it' (([string]$A.stop_help) -match 'AllowSlow') ([string]$A.stop_help)
Check 'nothing about it pretends a folder was chosen' ([string]$A.models_dir -eq '') ([string]$A.models_dir)
$A = Decide $old -AllowSlow
Check '-AllowSlow runs on the smallest budgets instead of stopping' ([bool]$A.ok -and [string]$A.profile -eq 'small') ('ok=' + [string]$A.ok + ' profile=' + [string]$A.profile)
Check 'and is honest about the speed' (NoteThat $A 'slow') ((@($A.notes) -join ' | '))

# ============================== 7. an answer from last time, and one typed now
$A = Decide (Machine -Vram 12 -Ram 16 -Disks @((Disk 'C' 300 931 'nvme')) -Recorded 'V:\tela\models')
Check 'the folder the last run wrote down wins over the drive scan' ([string]$A.models_dir -eq 'V:\tela\models') ([string]$A.models_dir)
Check 'and is labelled as the reason' (([string]$A.dir_why) -match 'last setup') ([string]$A.dir_why)
Check 'a drive that cannot be measured is said so rather than skipped' (NoteThat $A 'could not be') ((@($A.notes) -join ' | '))
$named = Machine -Vram 12 -Ram 16 -Disks @((Disk 'C' 300 931 'nvme'), (Disk 'D' 500 1863 'nvme'))
$A = Decide $named -ModelsDir 'D:\custom\models'
Check 'a folder named on the command line is used exactly' ([string]$A.models_dir -eq 'D:\custom\models') ([string]$A.models_dir)
Check 'it is credited to the person who named it' (([string]$A.dir_why) -match 'ModelsDir') ([string]$A.dir_why)
Check 'and it is still priced' ([double]$A.free_gb -eq 500) ([string]$A.free_gb)
$A = Decide $named -ModelsDir 'E:\tela\models' -VideoModel 'light'
Check 'a named USB drive is honoured, and known for what it is' (([string]$A.media -eq 'unknown' -or [string]$A.media -eq 'usb') -and [bool]$A.ok) ('media=' + [string]$A.media)

# ============================== 8. an answer that was typed but cannot be used
$A = Decide $box -VideoModel 'heavy'
Check 'a named video model is taken' ([string]$A.video_model -eq 'heavy') ([string]$A.video_model)
Check 'and credited to the person who named it' (([string]$A.video_why) -match 'VideoModel') ([string]$A.video_why)
$A = Decide $box -VideoModel 'banana'
Check 'a model that is not in the catalog is not used' ([string]$A.video_model -ne 'banana') ([string]$A.video_model)
Check 'and the machine says it decided instead' (NoteThat $A 'catalog') ((@($A.notes) -join ' | '))
$A = Decide $box -ProfileName 'dedicated'
Check 'a named budget profile is honoured' ([string]$A.profile -eq 'dedicated') ([string]$A.profile)
Check 'and credited' (([string]$A.profile_why) -match 'Profile') ([string]$A.profile_why)
$A = Decide $box -GoalIds @('video')
Check 'goals named on the command line are the only goals' (@($A.goal_ids).Count -eq 1 -and [string]$A.goal_ids[0] -eq 'video') (@($A.goal_ids) -join ',')
Check 'what was not asked for shows up as skipped' (@(@($A.skipped) | ForEach-Object { [string]$_.id }) -contains 'upscale') (@(@($A.skipped) | ForEach-Object { [string]$_.id }) -join ',')
$A = Decide $box -GoalIds @('nothing-such')
Check 'goals nobody recognise stop the run rather than fetching boot files only' (-not [bool]$A.ok) ('ok=' + [string]$A.ok)
Check 'with the goals stop, so it happens before any drive is priced' ([string]$A.stop_kind -eq 'goals') ([string]$A.stop_kind)

# ============================== 9. what install.bat actually runs now
# The packaging matters as much as the decision: a zip that still asks four questions is the thing
# this whole change exists to remove, and it is invisible to every test above.
$batPath = Join-Path $Repo 'install.bat'
$bat = (Get-Content -LiteralPath $batPath -Raw -Encoding UTF8)
Check 'install.bat exists' (Test-Path -LiteralPath $batPath) $batPath
Check 'install.bat passes -Auto, so a double-click asks nothing' ($bat -match '-Auto') ($bat -replace "`r?`n", ' ~ ')
Check 'install.bat still tells the person how to be asked instead' ($bat -match '-Ask') 'no -Ask hint'
$ps1 = (Get-Content -LiteralPath (Join-Path $Repo 'install.ps1') -Raw -Encoding UTF8)
Check 'install.ps1 has an -Auto switch' ($ps1 -match '(?m)^\s*\[switch\]\$Auto') 'param missing'
Check 'and an -Ask switch that wins over it' ($ps1 -match '(?m)^\s*\[switch\]\$Ask') 'param missing'
Check 'install.ps1 asks Select-AutoAnswers exactly once' (@([regex]::Matches($ps1, '=\s*Select-AutoAnswers')).Count -eq 1) (@([regex]::Matches($ps1, 'Select-AutoAnswers')).Count.ToString() + ' mentions')
Check 'the four questions are each printed as a decision' (@([regex]::Matches($ps1, 'Write-Decide')).Count -ge 4) (@([regex]::Matches($ps1, 'Write-Decide')).Count.ToString() + ' calls')
# The bug this check exists for: the answers were first stored in $Auto, which is the [switch] the
# person passes, and PowerShell keeps that type on the variable. The script then died on its own
# assignment the first time anybody ran install.bat - unit checks on the decision function could never
# see it, because it happened one line outside them.
Check 'the answers are not stored in the -Auto switch itself' (@([regex]::Matches($ps1, '\$Auto\s*=')).Count -eq 0) 'install.ps1 assigns to $Auto, which is a [switch] - the first real run dies at that line'
# The out-of-memory warning, checked on the screen rather than by a variable name.
#
# This check used to grep install.ps1 for '-not $machinePickedHeavy', because until v1.0.4 the
# installer ASKED which video pair to take: a plan could be heavy because the person chose it or
# because the card could hold it, and the warning about 19.5 GB files firing out of memory was
# printed in both cases - so a 32 GB card got scolded about 16 GB cards for a choice it did not
# make. Commit d2c3575 retired the question (the four-bit pair only ever booted with a branch-attached
# LoRA, which renders black frames), so every install is heavy and the only thing left to decide is
# whether the card can hold it. That decision moved to install\plan.ps1, where the warning now sits
# behind the measured VRAM against 16 GB - and a grep for a variable name in install.ps1 cannot see
# code in another file. So both halves are checked the way a person would: the plan is shown for a
# 32 GB card and for a 12 GB one, and the screen is read.
$script:Shown = @()
function Write-Host {
    param([Parameter(ValueFromRemainingArguments = $true)]$Message,
          [object]$ForegroundColor, [switch]$NoNewline)
    $script:Shown += ((@($Message) | ForEach-Object { [string]$_ }) -join ' ')
}
$autoGoals = @($Catalog.goals | Where-Object { @($Catalog.auto.goals) -contains [string]$_.id })
function Scolded {
    <# Show the plan the installer would print - the int8 pair, which is what it fetches for every
       card now - and hand back the lines that talk about running out of video memory. #>
    param($m, [string]$ProfileName)
    $plan = New-InstallPlan -Machine $m -Catalog $Catalog -Goals $autoGoals -ProfileName $ProfileName `
                            -ModelsDir 'C:\tela\models' -VideoModel 'heavy'
    $script:Shown = @()
    $null = Show-Plan -Plan $plan -Machine $m -Goals $autoGoals
    return @($script:Shown | Where-Object { $_ -match 'out of memory' })
}
$warned32 = @(Scolded -m (Machine -Vram 32 -Ram 32 -Disks @((Disk 'C' 400 931 'nvme'))) -ProfileName 'dedicated')
$warned12 = @(Scolded -m (Machine -Vram 12 -Ram 16 -Disks @((Disk 'C' 400 931 'nvme'))) -ProfileName 'lite')
Check 'the out-of-memory warning is not aimed at a card that was given the big pair legitimately' (@($warned32).Count -eq 0) ('a 32 GB card gets scolded about 16 GB cards for a choice it did not make: ' + ((@($warned32) | Select-Object -First 1)))
Check 'and a card that cannot hold the int8 pair is still warned in the same words' (@($warned12).Count -ge 1) 'no out-of-memory warning for a 12 GB card taking the 19.5 GB pair'
Remove-Item Function:\Write-Host -ErrorAction SilentlyContinue
$prompts = (Get-Content -LiteralPath (Join-Path $Repo 'install\prompts.ps1') -Raw -Encoding UTF8)
Check 'prompts.ps1 knows the mode' ($prompts -match '\[switch\]\$Auto') 'Initialize-Ui'
Check 'an answer nobody typed is logged even when it is not printed' ($prompts -match 'no-question answer') 'no log line'
$docs = (Get-Content -LiteralPath (Join-Path $Repo 'docs\INSTALL.md') -Raw -Encoding UTF8)
Check 'the manual guide says what happens when you are not asked' ($docs -match '-Auto') 'docs/INSTALL.md never mentions -Auto'
Check 'and how to be asked again' ($docs -match '-Ask') 'docs/INSTALL.md never mentions -Ask'

T ''
if ($fails -eq 0) {
    T ('AUTO ANSWERS: all ' + $checks + ' checks passed')
    exit 0
}
T ('AUTO ANSWERS: ' + $fails + ' of ' + $checks + ' checks failed')
exit 1
