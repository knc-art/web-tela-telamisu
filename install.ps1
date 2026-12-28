# ---------------------------------------------------------------------------
#  Telamisu bootstrap installer
#
#  Run install.bat, or .\install.ps1 in a terminal. This file only sequences the
#  steps; the work lives in install\probe.ps1, prompts.ps1, plan.ps1, fetch.ps1 and
#  verify.ps1.
#
#      .\install.ps1                  ask me everything
#      .\install.ps1 -Auto            decide everything itself, ask nothing (what install.bat does)
#      .\install.ps1 -DryRun          probe and print the plan, download nothing
#      .\install.ps1 -Verify          re-check an existing install, change nothing
#      .\install.ps1 -Repair          fetch only what is missing or the wrong size
#      .\install.ps1 -Yes -Goal video,upscale -ModelsDir E:\tela\models -Profile auto
#      .\install.ps1 -Uninstall       list what it made, confirm, remove its own files
#
#  -Auto is the path for somebody who does not want to be quizzed: the card, the memory and the
#  drives are read, the four questions are answered from what was measured, and every decision is
#  printed with the reason beside it. -Ask (or typing .\install.ps1 in a terminal) asks each one.
#  One answer can still be forced under -Auto with -Goal, -ModelsDir, -VideoModel or -Profile.
#
#  It never installs over the network on our behalf: nothing is hosted here, every
#  byte comes from the engine's own installer or from Hugging Face, from your
#  machine, after you said yes to the printed command. No admin rights, no service,
#  no scheduled task, no firewall rule, nothing to anyone but 127.0.0.1.
# ---------------------------------------------------------------------------
# No [CmdletBinding()] here on purpose. It would add the common parameters, among them
# -Verbose, and a script that defines its own -Verbose then dies at load with "a parameter
# with the name 'Verbose' was defined multiple times" - before a single line of it runs.
param(
    [switch]$DryRun,
    [switch]$Verify,
    [switch]$Repair,
    [switch]$Yes,
    [switch]$Auto,             # decide the four questions from the machine; ask nothing
    [switch]$Ask,              # the opposite: put every question back on screen (wins over -Auto)
    [switch]$Uninstall,
    [string]$Goal = '',
    [string]$ModelsDir = '',
    [string]$Profile = 'auto',
    [string]$VideoModel = '',          # light (11 GB four-bit) | heavy (19.5 GB int8) | '' = ask
    [string]$EngineHome = '',
    [switch]$AllowSlow,
    [switch]$AllowTight,       # under -Auto, allow a drive that is short of room instead of stopping
    [switch]$Verbose            # the old, wordy screen: every fact, every table, every command line
)

$ErrorActionPreference = 'Stop'
$RepoRoot = $PSScriptRoot          # install.ps1 sits at the repo root; its modules in install\

$ModDir = Join-Path $PSScriptRoot 'install'
foreach ($m in @('prompts', 'probe', 'plan', 'fetch', 'verify')) {
    $f = Join-Path $ModDir ($m + '.ps1')
    if (-not (Test-Path -LiteralPath $f)) { Write-Host ("missing " + $f); exit 1 }
    . $f
}

$LogPath = Join-Path $RepoRoot 'install-log.txt'
# -Auto is the path install.bat takes: read this machine, decide, print what was decided, ask nobody
# anything. -Ask puts the questions back and WINS, because somebody who typed -Ask in a terminal has
# said in plain words that they want to choose. -Yes on its own keeps its older meaning - take the
# printed default without pausing - which is a different thing from deciding.
$RunAuto = [bool]$Auto
if ($Ask) { $RunAuto = $false }
# Calm is the default now: a person running install.bat is told what is happening in a few lines
# and everything else - facts, tables, command output - goes to install-log.txt. -Verbose puts the
# screen back the way earlier versions left it, which is what someone reading the log will want.
Initialize-Ui -AutoYes:$Yes -Auto:$RunAuto -DryRun:$DryRun -Verbose:$Verbose -LogPath $LogPath
# Windows PowerShell 5.1 still defaults to handshakes both GitHub and Hugging Face stopped
# accepting, which turns a healthy machine into "could not reach the internet". Asked for once here,
# it covers every download below, including the multi-hour weight pulls.
Enable-Tls12
$Catalog = Read-InstallCatalog

Write-Host ''
Write-Host '  Telamisu setup' -ForegroundColor Cyan
Write-Host '  a video studio that runs on this machine and nowhere else' -ForegroundColor DarkGray
Write-Host ''

# -Profile is the one answer that outlives this run: it goes into hub\profile.txt and is read back
# at every start-up. A name the launcher does not recognise would be filed there and then ignored
# quietly in favour of 'dedicated', so it is refused here - before anything is probed, asked or
# written. The names are the launcher's own list, kept honest by install/selftest/profile-test.ps1.
$ProfileAnswer = Resolve-ProfileAnswer -Raw $Profile
if (-not $ProfileAnswer.ok) {
    Write-Host ('  -Profile ' + $ProfileAnswer.why + '.') -ForegroundColor Yellow
    Write-Host ('  the names it understands: ' + ((Get-KnownProfileName) -join ', ') + '  (or auto, which lets the probe decide from the card)') -ForegroundColor DarkGray
    Write-Host '  Nothing on this machine changed.' -ForegroundColor DarkGray
    exit 1
}
$Profile = $ProfileAnswer.name

# ----------------------------------------------------------------- mode: verify
if ($Verify) {
    Write-Host 'Checking an existing install. Nothing here changes anything.' -ForegroundColor Cyan
    $Machine = Get-TelaMachine -RepoRoot $RepoRoot -Catalog $Catalog
    $prof = $Profile
    if ($prof -eq 'auto') { $prof = (Select-InstallProfile -Machine $Machine -Catalog $Catalog).profile }
    $mdir = $ModelsDir
    if (-not $mdir) { $mdir = $Machine.recorded_models_dir }
    if (-not $mdir) { $mdir = $Machine.default_models_dir }
    Write-Host ('  models folder: ' + $mdir + $(if ($Machine.recorded_models_dir -and -not $ModelsDir) { '   (where the last run put them)' } else { '' })) -ForegroundColor DarkGray
    $bad = Show-VerifyReport -Rows (Get-VerifyReport -Machine $Machine -Catalog $Catalog -ModelsDir $mdir -Profile $prof -RepoRoot $RepoRoot)
    if ($bad -eq 0) { Write-Host 'Looks good.' -ForegroundColor Green; exit 0 }
    Write-Host ($bad.ToString() + ' thing(s) need attention. The manual guide: docs\INSTALL.md') -ForegroundColor Yellow
    Write-Host ('Full detail in ' + $LogPath)
    exit 2
}

# -------------------------------------------------------------- mode: uninstall
if ($Uninstall) {
    $Machine = Get-TelaMachine -RepoRoot $RepoRoot -Catalog $Catalog
    $mdir = $ModelsDir; if (-not $mdir) { $mdir = $Machine.recorded_models_dir }
    if (-not $mdir) { $mdir = $Machine.default_models_dir }
    Remove-InstallerFootprint -RepoRoot $RepoRoot -ModelsDir $mdir -SpillDir (Get-SpillDir -ModelsDir $mdir)
    exit 0
}

# --------------------------------------------------------------- step 0: hello
# The full speech is the right thing to read and the wrong thing to have on screen every time: it
# is ten lines before anything has happened, and the first screen a nervous user sees is a wall.
# Calm mode keeps the promise in two sentences; -Verbose (or the log) has all of it.
Write-Step 0 'Before we start'
$hello = @(
    'What this will change on this machine:',
    '    1  the engine (tela) - if it is not here yet, its own installer from its own site',
    '    2  ffmpeg - if missing, through winget, the package manager already in Windows',
    '    3  model files in a folder you pick, downloaded by this PC from Hugging Face',
    '    4  two or three small text files in this folder, telling the launcher which memory',
    '       budgets to use and where the model files are - all git-ignored, none of them shared',
    '    5  a log of everything this installer did, in install-log.txt',
    'What it will never do:',
    '    -  no administrator rights, no service, no scheduled task, no firewall rule',
    '    -  no port open to your network: this is 127.0.0.1 only, with no password',
    '    -  no hosting: we store no engine and no model file, and nothing is deleted behind your back',
    ('Weights and videos are large: about ' + [string]$Catalog.disk.recommended_free_gb + ' GB free on a fast drive is comfortable.')
)
if ($script:Ui.Verbose) {
    Write-Say 'What this will change on this machine:' 'White'
    foreach ($h in $hello) { Write-Host $h }
    foreach ($h in $hello) { Write-InstallLog $h }
} else {
    Write-Say 'Installs the engine and ffmpeg if this machine is missing them, downloads model files, and writes a few small text files and a log here. No admin rights, nothing on the network, nothing deleted behind your back. Everything, line by line, goes to install-log.txt.' 'White'
    Write-Say ('(all of it, in detail: install.ps1 -Verbose puts the old screen back)') 'DarkGray'
    foreach ($h in $hello) { Write-InstallLog $h }
}
if ($script:Ui.Auto) {
    Write-Say 'Nobody is going to be asked anything. This reads the card, the memory and the drives, answers the four questions from what it measured, and prints each answer with the reason beside it. Nothing is downloaded until the plan is on the screen.' 'Cyan'
    Write-Say 'To answer them yourself instead: install.bat -Ask' 'DarkGray'
}
if (-not (Test-Yes 'Continue?' $false 'go' -OnAutoYes)) { Write-Host 'Stopped, nothing touched.'; exit 0 }

# ---------------------------------------------------------------- probe once
$Machine = Get-TelaMachine -RepoRoot $RepoRoot -Catalog $Catalog
if (@($Machine.errors).Count -gt 0) {
    Write-Say ('(a few things on this machine could not be read: ' + ((@($Machine.errors) | Select-Object -First 3) -join '; ') + ' - harmless, it just has less to go on)') 'DarkGray'
}

# ------------------------------------------- -Auto: the four questions, answered by the machine
# install.bat runs the setup this way. From here down, nothing asks a person anything: the card, the
# memory and the drives were read just above, Select-AutoAnswers turns those numbers into the same
# four answers the questions would have produced, and each step below prints its own answer with the
# reason under it. Anything forced on the command line (-ModelsDir, -Goal, -VideoModel, -Profile) is
# handed in and wins over the machine's preference. The one thing that still stops the run is a
# machine that cannot hold the files at all, and that stop names the free space on every drive.
$Decided = $null
if ($script:Ui.Auto) {
    $autoGoals = @($Goal -split '[, ]+' | Where-Object { $_ })
    if ($Repair -and @($autoGoals).Count -eq 0) { $autoGoals = @($Catalog.goals | ForEach-Object { [string]$_.id }) }
    $AutoArgs = @{ Machine = $Machine; Catalog = $Catalog; ModelsDir = $ModelsDir
                   VideoModel = $VideoModel; GoalIds = $autoGoals; ProfileName = $ProfileAnswer.name }
    # Switches are only put in the splat when they were actually given, so a false never fights the
    # function's own default.
    if ($AllowTight) { $AutoArgs.AllowTight = $true }
    if ($AllowSlow) { $AutoArgs.AllowSlow = $true }
    $Decided = Select-AutoAnswers @AutoArgs
    $ModelsDir = [string]$Decided.models_dir
    if (-not $Decided.ok -and $Decided.stop_kind -ne 'space') {
        Stop-Install 'what this machine can run' ([string]$Decided.stop + '  -  ' + [string]$Decided.stop_help) 'What you need'
    }
}

# ---------------------------------------------------------------- step 1: GPU
Write-Step 1 'The graphics card'
if ($Machine.gpu.cards.Count -eq 0) {
    Stop-Install 'the graphics card' 'no display adapter was found, and this needs an NVIDIA card (RTX 20, 30, 40 or 50 series).' 'What you need'
}
foreach ($c in $Machine.gpu.cards) {
    Write-Fact 'card' ($c.name + '   ' + [math]::Round(($c.vram_mb / 1024), 1).ToString() + ' GB   driver ' + $c.driver)
}
if ($Machine.gpu.note) { Write-Warn $Machine.gpu.note }
if ($Machine.gpu_count -gt 1) { Write-Warn ('this machine has ' + $Machine.gpu_count + ' cards - one engine per card, so run one studio and leave the other to other work') }
Write-Fact 'VRAM read by' $Machine.gpu.source 'DarkGray'
$pick = Select-InstallProfile -Machine $Machine -Catalog $Catalog
if ($Profile -ne 'auto') { $pick = @{ profile = $Profile; why = $ProfileAnswer.why } }
if ($pick.profile -eq 'too_small') {
    Write-Warn $pick.why
    if (-not $AllowSlow) {
        Stop-Install 'the graphics card' ('below the floor the engine can start at. Pass -AllowSlow if you want to try it anyway, and expect long renders.') 'What you need'
    }
    Write-Say '-AllowSlow was given, so continuing with the smallest budgets.' 'Yellow'
    $pick = @{ profile = 'small'; why = '-AllowSlow on a card under the floor' }
}
if ($Decided) {
    # Decided above, from the card and the memory that were just measured, so it is printed as a
    # decision with the reason under it rather than as a fact nobody was allowed to influence.
    $pick = @{ profile = $Decided.profile; why = $Decided.profile_why }
    Write-Decide 'budgets' $pick.profile $pick.why
} else {
    Write-Fact 'profile' ($pick.profile + ' - ' + $pick.why) 'Cyan'
}

# ------------------------------------------------------------- step 2: RAM/CPU
Write-Step 2 'Memory and CPU'
Write-Fact 'RAM' ($Machine.ram.total_gb.ToString() + ' GB installed, ' + $Machine.ram.free_gb.ToString() + ' GB free now')
Write-Fact 'CPU cores' $Machine.ram.cores.ToString()
Write-Fact 'page file' ([math]::Round(($Machine.ram.pagefile_mb / 1024), 1).ToString() + ' GB allocated')
Write-Fact 'weights' ($pick.profile + ' budgets: ' + $Catalog.profiles.($pick.profile).blurb) 'DarkGray'
$shared = $false
if (-not $Repair) {
    $shared = Test-Yes 'Will anything heavy be open while it renders? (a game, ComfyUI, video editing)' $false 'shared'
    if ($shared -and $pick.profile -eq 'dedicated') {
        $pick = @{ profile = 'lite'; why = 'you said other heavy things stay open, so the budgets come down' }
        Write-Fact 'profile now' ('lite - ' + $pick.why) 'Cyan'
    }
}

# ----------------------------------------------------------------- step 3: disk
Write-Step 3 'Where the files go'
# Two paragraphs of catalogue prose about SSDs. A person knows whether their drive is fast; the
# drives themselves are printed below, and the plan works the sums out again with the room line.
# Calm mode keeps the screen to the drives and puts the prose in the log.
if ($script:Ui.Verbose) {
    Write-Say ([string]$Catalog.disk.space_note) 'White'
    Write-Say ([string]$Catalog.disk.ssd_note) 'White'
}
Write-InstallLog ('space_note: ' + [string]$Catalog.disk.space_note)
Write-InstallLog ('ssd_note: ' + [string]$Catalog.disk.ssd_note)
foreach ($d in $Machine.disks) {
    $tag = $d.media
    if ($d.media -eq 'hdd') { $tag = 'spinning disk - slow for this' }
    elseif ($d.media -eq 'nvme') { $tag = 'NVMe - good' }
    elseif ($d.media -eq 'usb') { $tag = 'USB - too slow' }
    Write-Fact ('drive ' + $d.letter) ($d.free_gb.ToString() + ' GB free of ' + $d.total_gb.ToString() + '   ' + $tag)
}
if ($Machine.default_models_note) { Write-Say $Machine.default_models_note 'DarkGray' }
if (-not $ModelsDir -and $Machine.recorded_models_dir) {
    # This machine answered the question once and the answer was written down, so that folder is the
    # default: pressing Enter keeps the folder that already holds the weights. The drives are still
    # listed above for anyone who wants to move them, but asking which drive again would invite a
    # second answer, and a second answer silently leaves 60 GB of files on the old one.
    Write-Say ('the last run put the model files in ' + $Machine.recorded_models_dir) 'White'
    $ModelsDir = Read-Folder 'Where should the model files live? (Enter keeps that folder)' $Machine.recorded_models_dir 'models_dir'
}
if (-not $ModelsDir) {
    # The drives are on the screen above, so the question is which one, not what to type. The
    # recommendation is only that: any drive can be picked, and the warnings below are printed
    # whatever the answer, because the machine is theirs and the outcome is theirs too.
    $driveItems = @()
    foreach ($d in $Machine.disks) {
        $tag = 'SSD'
        if ($d.media -eq 'hdd') { $tag = 'spinning disk: every render slower' }
        elseif ($d.media -eq 'nvme') { $tag = 'NVMe: the best choice' }
        elseif ($d.media -eq 'usb') { $tag = 'USB: too slow, and easy to unplug mid-render' }
        $det = $tag + '   ' + $d.free_gb.ToString() + ' GB free'
        if ($d.root -eq (Get-PathQualifier -Path $Machine.default_models_dir) + '\') { $det += '   (recommended)' }
        $driveItems += @{ id = $d.letter; label = ($d.letter + '   ' + $d.free_gb.ToString() + ' GB free   ' + $tag);
                          detail = $det; gb = 0;
                          on = ($d.root -eq (Get-PathQualifier -Path $Machine.default_models_dir) + '\') }
    }
    if (@($driveItems).Count -gt 1) {
        $pickDrive = Select-FromList -Title ([string]$Catalog.disk.drive_question) -Items $driveItems -Key 'models_drive'
        # Which drive to name in the follow-up question: the one that was picked, or the letter of
        # the folder we recommended. Read as text, because Substring(0,1) throws on an empty path and
        # answers '\' for a network share - neither of which is a drive letter to ask about.
        $letter = ''
        if (@($pickDrive).Count -gt 0) { $letter = [string](@($pickDrive)[0].id) }
        else {
            $guess = (Get-PathQualifier -Path $Machine.default_models_dir).TrimEnd(':')
            if ($guess.Length -eq 1) { $letter = $guess }
        }
        $letters = @($driveItems | ForEach-Object { [string]$_.id })
        if ($letter) {
            # The drive was picked from the list above a moment ago, so the folder is asked with that
            # drive already in it - and answered the way a person answers: Enter or "y" takes the
            # folder shown, a bare letter off the list moves it to that drive. A word is never turned
            # into a folder named after the word, which is how one run ended up making 'y' on C:.
            $ModelsDir = Read-Folder ('Folder on ' + $letter + ': for the model files') ($letter + ':\tela\models') 'models_dir' $letters
        } else {
            $ModelsDir = Read-Folder 'Where should the model files live?' $Machine.default_models_dir 'models_dir' $letters
        }
    } else {
        Write-Say ('Best pick: ' + $Machine.default_models_dir) 'White'
        $ModelsDir = Read-Folder 'Where should the model files live?' $Machine.default_models_dir 'models_dir' (@($Machine.disks | ForEach-Object { [string]$_.letter }))
    }
}
# Nothing below can be priced without a folder, and on a machine whose drives could not be read the
# answer can come back blank - say so in one line instead of letting an empty path wander downstream.
if (-not [string]$ModelsDir) {
    Stop-Install 'where the files go' 'no folder was given, and nothing on this machine could be read to suggest one.' 'What you need'
}
if ($Decided) {
    # The drive list is still on the screen above, so the decision can be read against it: which
    # drive was taken, what it has free, and what the files plus the engine's scratch will want.
    Write-Decide 'model files go' $ModelsDir $Decided.dir_why
    if ($Decided.free_gb -ge 0) {
        Write-Fact 'room there' ($Decided.free_gb.ToString() + ' GB free, about ' + $Decided.need_gb.ToString() + ' GB wanted - ' + $Decided.estimate_gb.ToString() + ' GB of files plus room for one render at a time') 'DarkGray'
    }
    if ($Decided.dir_warning) { Write-Warn ([string]$Decided.dir_warning) }
}
$chosenLetter = ''
if (Test-Path Variable:letter) { $chosenLetter = [string]$letter }
$folderLetter = (Get-PathQualifier -Path $ModelsDir).TrimEnd(':')
if ($chosenLetter -and $folderLetter -and $folderLetter -ne $chosenLetter) {
    # The drive came off a list one question earlier, so a folder sitting on a different one deserves
    # a line of its own before forty gigabytes start moving. Warn and carry on - it is their machine
    # and their drive, and stopping here would only mean starting the whole run again.
    Write-Warn ('the model files go on ' + $folderLetter + ':, not the ' + $chosenLetter + ': picked above. Ctrl-C and run it again to change that.')
}
if (-not (Test-Path -LiteralPath $ModelsDir)) {
    Write-Fact 'folder' $ModelsDir 'White'
    if (Test-Yes 'Create that folder now?' $true 'mkmodels') {
        if (-not $DryRun) {
            New-Item -ItemType Directory -Path $ModelsDir -Force | Out-Null
            Write-InstallLog ('created folder ' + $ModelsDir)
        }
    } else { Stop-Install 'where the files go' 'no folder to work in.' '' }
}
try { $ModelsDir = (Resolve-Path -LiteralPath $ModelsDir).Path } catch { }
$dv = Get-DriveFree -Path $ModelsDir -Disks $Machine.disks
if (-not $dv.ok) {
    # No silent skip: the download is priced below whatever the drive turns out to be, so the
    # person choosing it is the one who has to know we could not check the room.
    Write-Warn ('free space could not be checked for that folder - ' + $dv.note + '. The plan below still prices every file, so the room on it is yours to judge.')
} else {
    if ($dv.media -eq 'hdd') { Write-Warn 'that drive spins. The engine streams weights from disk while it renders, so a hard drive makes every video slower even when there is plenty of room.' }
    if ($dv.media -eq 'usb') { Write-Warn 'a USB drive is too slow and too easy to unplug. Pick a drive inside the machine.' }
    if ($dv.free_gb -lt [double]$Catalog.disk.minimum_free_gb) {
        Write-Warn ('only ' + $dv.free_gb.ToString() + ' GB free; the weights alone want about ' + [string]$Catalog.disk.minimum_free_gb + ' GB, plus room for spill files and your finished videos.')
        if (-not (Test-Yes 'Use that drive anyway?' $false 'disk_room' -OnAutoYes)) {
            Stop-Install 'where the files go' 'you would rather not run tight on that drive. Free room on it, or pick another one - run install.bat again and choose a different drive.' 'What you need'
        }
    }
    if ($dv.media -eq 'hdd' -or $dv.media -eq 'usb') {
        Write-Say 'You picked this drive, so we go with it - just know a render can take two or three times as long on one of these.' 'DarkGray'
    }
    if ($dv.note) { Write-Say $dv.note 'DarkGray' }
}
Write-Fact 'spill files' ((Get-SpillDir -ModelsDir $ModelsDir) + '   same drive, on purpose') 'DarkGray'
if (-not $DryRun -and (Test-Path -LiteralPath $ModelsDir)) {
    # One byte is all it takes to find out. Better to hear it here than four hundred gigabytes
    # into a download that a read-only folder, a full disk or an administrator-owned path kills.
    $probeFile = Join-Path $ModelsDir ('.tela-write-check-' + $PID + '-' + (Get-Random) + '.tmp')
    $writable = $true
    $whyNot = ''
    try {
        Set-Content -LiteralPath $probeFile -Value 'x' -ErrorAction Stop
        Remove-Item -LiteralPath $probeFile -Force -ErrorAction Stop
    } catch { $writable = $false; $whyNot = $_.Exception.Message }
    if (-not $writable) {
        Write-Warn ('nothing could be written to ' + $ModelsDir + ' - ' + $whyNot + '. A folder that is read-only, full, or owned by an administrator stops every download.')
        if (-not (Test-Yes 'Use that folder anyway?' $false 'folder_write' -OnAutoYes)) {
            Stop-Install 'where the files go' 'that folder cannot be written to. Run install.bat again and pick a folder you can write into.' 'What you need'
        }
    }
}

# The stock of model files taken during the probe was of the folder the last run recorded. If the
# answer above is a different folder - chosen from the drive list, or chosen by -Auto on a drive with
# more room - then that stock belongs to a different folder, and every file in it would be priced as
# missing and downloaded twice. So the folder that is really going to be written to gets counted here,
# before the plan and before the copy step below.
$invWas = [string]$Machine.inventory_dir
if ($invWas) {
    $a = $invWas.TrimEnd('\', '/').ToLower()
    $b = ([string]$ModelsDir).TrimEnd('\', '/').ToLower()
    if ($a -ne $b) { $Machine.inventory = Get-ModelsInventory -ModelsDir $ModelsDir -Catalog $Catalog }
}

# ---------------------------------------------------------------- step 4: goal
Write-Step 4 'What you want to make'
$goalItems = @()
foreach ($g in @($Catalog.goals)) {
    $on = [bool]$g.default_on
    if ($Repair) { $on = $true }
    if ($Goal -and -not $Repair) {
        $on = (@(($Goal -split '[, ]+' | Where-Object { $_ })) -contains $g.id)
    }
    $goalItems += @{ id = $g.id; label = $g.label; detail = $g.detail; gb = $g.gb; on = $on }
}
if ($Decided) {
    # Chosen from what this machine measured, and printed with its price so the line can be argued
    # with: -Goal video,upscale narrows it again, install.bat -Ask puts the tick-boxes back.
    $Goals = @($Catalog.goals | Where-Object { @($Decided.goal_ids) -contains [string]$_.id })
    $labels = @($Goals | ForEach-Object { ([string]$_.label) + '  ' + [string]$_.gb + ' GB' })
    Write-Decide 'you want to make' ($labels -join '   |   ') $Decided.goals_why
} else {
    $Goals = Select-FromList -Title 'Tick what you want. Each line says what it costs.' -Items $goalItems -Multi -Key 'goals'
    if (@($Goals).Count -eq 0) { Write-Warn 'nothing ticked, so only the files the engine needs to boot will be fetched.' }
}
if ($Machine.comfy.found) {
    Write-Fact 'ComfyUI' ('found at ' + (@($Machine.comfy.paths)[0]) + '   (detected only - this installer never touches it)') 'DarkGray'
    Write-Warn 'close ComfyUI while a render runs: one engine per graphics card, and the two fight over the same memory.'
} elseif (@($Goals | ForEach-Object { $_.id }) -contains 'stills') {
    Write-Say 'No ComfyUI here. The two still-image buttons that need it stay grey until you add it; docs\INSTALL.md section 10 shows how, and this installer will not do it for you.' 'DarkGray'
}

# ---- which video model. Both do the same jobs; only one of them fits a small card, so the
# ---- smaller one is the recommended answer and the bigger one stays available with its warning
# ---- printed. Nothing here decides for the user: the heavy pair is a real option on any machine.
Write-Host ''
$vmDefault = [string]$Catalog.video_model.default_for.($pick.profile)
if ($VideoModel -and $VideoModel -notin @('light', 'heavy')) { Write-Warn ('-VideoModel ' + $VideoModel + ' is not a name I know: taking light or heavy.') }
if ($Decided) {
    # Decided with the rest, from the size of the card. Both pairs do the same jobs; the rule for
    # which one a machine gets is the catalog's, in one place, and it is printed below like any other
    # answer so it can be checked against the plan.
    $vmDefault = $Decided.video_model
}
$vmPreset = if ($VideoModel -in @('light', 'heavy')) { $VideoModel } else { $vmDefault }
$vmItems = @()
foreach ($o in @($Catalog.video_model.options)) {
    $det = [string]$o.detail
    if ($o.id -eq $vmDefault) { $det = 'recommended for your card. ' + $det }
    $vmItems += @{ id = $o.id; label = $o.label; detail = $det; gb = $o.gb; on = ($o.id -eq $vmPreset) }
}
if ($Decided) {
    $VideoModel = $vmPreset
} else {
    $vmSel = Select-FromList -Title ([string]$Catalog.video_model.question) -Items $vmItems -Key 'video_model'
    $VideoModel = $(if (@($vmSel).Count -gt 0) { [string](@($vmSel)[0].id) } else { $vmPreset })
}
$vmOpt = $null
foreach ($o in @($Catalog.video_model.options)) { if ($o.id -eq $VideoModel) { $vmOpt = $o } }
if ($Decided) {
    $vmLabel = $(if ($vmOpt) { [string]$vmOpt.label } else { $VideoModel })
    $vmGb = $(if ($vmOpt) { '   ' + [string]$vmOpt.gb + ' GB' } else { '' })
    Write-Decide 'video model' ($vmLabel + $vmGb) $Decided.video_why
}
$machinePickedHeavy = ($Decided -and [string]$Decided.video_model -eq 'heavy')
if ($vmOpt -and [string]$vmOpt.warning -and $VideoModel -eq 'heavy' -and -not $machinePickedHeavy) {
    # That warning is for a card that cannot hold the pair. When the machine took the big files
    # because the card is big enough, the same sentence reads like an apology for a choice nobody
    # made - so it stays for a person answering in -Ask, and for a forced -VideoModel heavy on a
    # card the catalog would have given the four-bit pair to.
    Write-Warn ([string]$vmOpt.warning)
}
Write-Say ([string]$Catalog.video_model.note) 'DarkGray'

# ----------------------------------------------------------- step 5: reuse
Write-Step 5 'Already downloaded somewhere?'
$have = ''
if ($Decided) {
    # Nobody is asked whether another PC already holds these weights. What can be seen is said out
    # loud instead: what this folder already has, because that is the download being skipped, and the
    # two ways of reaching a copy that lives somewhere else - printed once, not asked about.
    $invRows = @($Machine.inventory.present)
    if (@($invRows).Count -gt 0) {
        $invGb = 0.0
        foreach ($r in $invRows) { try { $invGb += [double]$r.gb } catch { } }
        Write-Say ('reusing ' + @($invRows).Count + ' file(s), ' + [math]::Round($invGb, 1).ToString() + ' GB, already in ' + $ModelsDir + ' - those are not downloaded again.') 'White'
    } else {
        Write-Say ('nothing to reuse: no weights are in ' + $ModelsDir + ' yet, so everything on the plan is fetched fresh.') 'DarkGray'
    }
    Write-Say 'If another PC has them: copy that folder across, or plug in the drive they are on, then run this again - it sees the files and skips that download.' 'DarkGray'
    Write-Say 'install.bat -Ask asks this question and will copy from a folder you name.' 'DarkGray'
    # Everything else the machine said, in one place, after the four decisions it came from: the
    # memory that is short, the drive Windows shares, what was left out and why.
    foreach ($n in @($Decided.notes)) { Write-Warn ([string]$n) }
} else {
    $have = Read-Answer 'Do another PC or a folder already hold these weights? Type that folder, or press Enter for no.' '' 'reuse'
}
if (Test-DecliningAnswer $have) { $have = '' }
if ($have -and -not (Test-FolderAnswer $have)) {
    # The question ends "or press Enter for no", and plenty of people type the no instead. A folder
    # called no is not a place to copy from: that robocopy would fail in one second and look like a
    # broken installer, on a machine that was fine.
    Write-Say ('"' + $have + '" is not a folder, so nothing will be copied from it. Press Enter here next time if there is nothing to copy.') 'DarkGray'
    $have = ''
}
if ($have) {
    if (Test-Path -LiteralPath $have) {
        Write-Say ('Reading what is in there before downloading anything: ' + $have) 'White'
        $Machine.inventory = Get-ModelsInventory -ModelsDir $have -Catalog $Catalog
        if (Test-Yes ('Use that folder as the models folder instead of ' + $ModelsDir + '?') $true 'reuse_as') {
            $ModelsDir = $have
            Write-Fact 'models folder' $ModelsDir 'Cyan'
        } else {
            Write-Say 'Then the copies will be fetched fresh into the folder you chose.' 'DarkGray'
        }
    } else {
        # No copy command offered here. robocopy cannot read a folder this machine cannot see, so the
        # choice is to connect it first or move the files by hand - both finish with the next run
        # finding them and skipping the download, which is the whole point of asking.
        Write-Warn ('nothing can be read from ' + $have + ' right now, so there is nothing to copy yet.')
        Write-Say 'Two ways to use what is already downloaded:' 'White'
        Write-Say '  1. plug that drive in, or sign in to that share, then run install.bat again' 'White'
        Write-Say ('  2. copy the files into ' + $ModelsDir + ' yourself, then run install.bat again') 'White'
        Write-Say 'Either way the next run sees the files and skips that download.' 'DarkGray'
    }
}

# ---------------------------------------------------------- step 6: the engine
Write-Step 6 'The engine (tela)'
if ($EngineHome) {
    $found = Find-Engine -RepoRoot $RepoRoot
    $exeGuess = Join-Path $EngineHome 'bin\tela.exe'
    if (Test-Path -LiteralPath $exeGuess) { $Machine.engine = @{ found = $true; home = $EngineHome; exe = $exeGuess; how = '-EngineHome'; other = @() } }
}
if ($Machine.engine.found) {
    Write-Fact 'found' $Machine.engine.exe
    Write-Fact 'how' $Machine.engine.how 'DarkGray'
    foreach ($o in @($Machine.engine.other)) { Write-Warn ('another copy in ' + $o + ' - the one above is the one the launcher will use') }
} else {
    Write-Say 'No engine on this machine yet.' 'White'
    if ($script:Ui.Auto) {
        # The licence sentence stays, and so do the two printed lines: nobody is asked to agree to
        # third-party software and then left wondering what was installed. Under -Auto the consent is
        # given by the setup instead of by a person, so the printout is what they can hold it to.
        Write-Say 'It is third-party software under the Business Source License, from its own site, and we keep no copy. Nobody was asked first, so the exact lines are printed below and written to install-log.txt.' 'DarkGray'
    } else {
        Write-Say ('It is third-party software under the Business Source License, downloaded from its own site by you, at your request. We keep no copy.') 'DarkGray'
    }
    # One yes, two printed lines. Piping a URL straight into a shell gives a single exit code and no way
    # to tell a blocked download from a refused script: on the first real run this died in three seconds
    # and left nothing in the log but the number. So the script is fetched to a file first, checked that
    # it is a script and not a login page, then run from that file. If either half fails, the second
    # line below is still on the screen and in install-log.txt to run by hand later.
    $url = [string]$Catalog.engine.installer_url
    $installerPath = Join-Path $env:TEMP 'telamisu-engine-installer.ps1'
    $runLine = 'powershell -NoProfile -ExecutionPolicy Bypass -File "' + $installerPath + '"'
    Write-Host ''
    Write-Say 'Install the engine with its own installer' 'White'
    Write-Say ('its page: ' + $Catalog.engine.docs + ' - both lines below are printed before anything runs') 'DarkGray'
    Write-Host ('      get  ' + $url) -ForegroundColor Yellow
    Write-Host ('      run  ' + $runLine) -ForegroundColor Yellow
    $script:Ui.Commands += @{ title = 'Install the engine with its own installer'; command = $runLine; run = $false }
    $go = $false
    $engineOutcome = 'ran'
    if ($DryRun) {
        Write-Say '(dry run: shown, not run)' 'DarkGray'
    } else {
        $go = Test-Yes 'Run those two now?' $false 'engine_consent' -OnAutoYes
    }
    if (-not $go) {
        $engineOutcome = 'declined'
        Write-InstallLog ('DECLINED (Install the engine): ' + $url + '   then   ' + $runLine)
        if (-not $DryRun) { Write-Say 'Skipped. Both lines above are in install-log.txt to paste later.' 'DarkGray' }
    } else {
        $entry = $script:Ui.Commands[$script:Ui.Commands.Count - 1]
        $entry.run = $true
        Write-InstallLog ('RUN (Fetch the engine installer): ' + $url)
        $got = Save-RemoteScript -Url $url -OutPath $installerPath
        if (-not $got.ok) {
            $engineOutcome = 'fetch-failed'
            Write-Warn ('the engine installer could not be fetched - ' + $got.why)
            Write-InstallLog ('the engine installer could not be fetched: ' + $got.why)
            Write-Say 'A corporate proxy or antivirus often blocks this particular address. Two things to try:' 'White'
            Write-Say ('  1. open ' + $url + ' in a browser and see whether it shows text or refuses') 'White'
            Write-Say '  2. run install.bat again once it opens - nothing else is lost, this is the first thing it does' 'White'
        } else {
            Write-InstallLog ('fetched the engine installer: ' + $installerPath + '   ' + [string]$got.bytes + ' bytes')
            $ran = Invoke-PrintedCommand -Title 'Install the engine with its own installer' -Command $runLine -ScriptFile $installerPath
            if ($ran -and -not $DryRun) {
                $again = Find-Engine -RepoRoot $RepoRoot
                if ($again.found) { $Machine.engine = $again; Write-Fact 'now at' $again.exe 'Green' }
            }
        }
    }
    if (-not $Machine.engine.found -and -not $DryRun) {
        Write-Say ('the engine puts itself in ' + [Environment]::ExpandEnvironmentVariables([string]$Catalog.engine.default_home) + ' - that folder counts once a new terminal is open') 'DarkGray'
        # Three different noes arrive here, and telling a person to read a log that was never written
        # is worse than saying which of the three it was.
        $why = 'the installer ran but no bin\tela.exe turned up, so there is nothing to fetch weights with. Everything it said is in install-run.log, next to install-log.txt - that says what to fix.'
        if ($engineOutcome -eq 'declined') {
            $why = 'you said no to the engine installer, and nothing after this works without the engine. Both lines are in install-log.txt - run them, or say yes next time.'
        } elseif ($engineOutcome -eq 'fetch-failed') {
            $why = 'the engine installer never arrived, so nothing of theirs was run and there is nothing in install-run.log to read yet. Opening its address in a browser says whether this machine is allowed to reach it.'
        }
        Stop-Install 'the engine' $why 'Install the engine'
    }
}

# -------------------------------------------------------- step 7: ffmpeg
Write-Step 7 'ffmpeg'
if ($Machine.ffmpeg.found) {
    Write-Fact 'found' ($Machine.ffmpeg.ffmpeg + '   (' + $Machine.ffmpeg.how + ')')
} else {
    Write-Say 'ffmpeg turns the finished frames into an MP4 with sound. Not on this machine yet.' 'White'
    Invoke-ConsentedCommand -Title 'Install ffmpeg with winget' -Command $Catalog.ffmpeg.winget_command `
        -Explain 'winget ships with Windows 10 and 11. ffmpeg itself is free software from its own project.' `
        -Key 'ffmpeg_consent' | Out-Null
    if (-not $DryRun) {
        $f2 = Find-Ffmpeg
        if ($f2.found) { $Machine.ffmpeg = $f2; Write-Fact 'now at' $f2.ffmpeg 'Green' }
        else { Write-Warn 'still not on PATH - a new terminal window usually picks it up. The engine also accepts FFMPEG_HOME.' }
    }
}

# ----------------------------------------------------------- step 8: the plan
Write-Step 8 'The plan'
$truth = @{ tiers = @(); notes = @() }
if ($Machine.engine.found -and $Machine.engine.exe) { $truth = Get-EngineTruth -Exe $Machine.engine.exe -Catalog $Catalog }
$DitLine = $(if ($VideoModel -eq 'light') { 'w4a8' } else { 'int8' })   # second line of hub\profile.txt: what the launcher must boot
$tries = 0
$approved = 'n'
while ($true) {
    $Plan = New-InstallPlan -Machine $Machine -Catalog $Catalog -Goals $Goals -ProfileName $pick.profile `
                            -ModelsDir $ModelsDir -EngineTruth $truth -VideoModel $VideoModel
    Show-Plan -Plan $Plan -Machine $Machine -Goals $Goals | Out-Null
    if ($Repair) { Write-Say 'Repair mode: files already in place are left alone, only the gaps are fetched.' 'Cyan' }
    $approved = Approve-Plan -Plan $Plan
    if ($DryRun) {
        Write-Host ''
        Write-Say 'Dry run finished: nothing was downloaded, nothing was written, no file was changed.' 'Cyan'
        exit 0
    }
    if ($approved -eq 'y' -or $approved -eq $true) { break }
    if ($approved -eq 'e' -and $tries -lt 3) {
        $tries++
        Write-Say 'Change the goals, then the plan is recalculated.' 'White'
        $Goals = Select-FromList -Title 'Tick again.' -Items $goalItems -Multi
        $Goals = @($Goals | ForEach-Object {
            $g = $_
            $fresh = $Catalog.goals | Where-Object { $_.id -eq $g.id }
            if ($fresh) { $fresh } else { $g }
        })
        $script:Ui.Answers.Remove('goals')
        continue
    }
    Write-Host 'Stopped before any download. Nothing on this machine changed.'
    Write-Host ('The plan above is saved in ' + $LogPath)
    exit 0
}

# ----------------------------------------------------------- step 9: fetch
Write-Step 9 'Downloading'
$fetched = Install-Weights -Plan $Plan -Machine $Machine -Catalog $Catalog -LogPath $script:RunLog

# ------------------------------------------------------------ step 10: wire
Write-Step 10 'Wiring the launcher to this machine'
$pfPath = Join-Path $RepoRoot 'hub\profile.txt'
if (Test-Path -LiteralPath $pfPath) {
    $now = ((Get-Content -LiteralPath $pfPath -TotalCount 1) -replace '^\s+|\s+$', '')
    if ($now -and $now -ne $pick.profile) { Write-Warn ('hub\profile.txt currently says "' + $now + '"') }
}
if ($DryRun) {
    Write-Say ('(dry run) would write ' + $pfPath + ' with: ' + $pick.profile + ' then ' + $DitLine) 'DarkGray'
} else {
    # line 1 = memory budgets, line 2 = which DiT format to boot (w4a8 = the 11 GB four-bit files)
    Set-Content -LiteralPath $pfPath -Value @($pick.profile, $DitLine) -Encoding ASCII
    Write-Say ('hub\profile.txt  ->  ' + $pick.profile + ' + ' + $(if ($DitLine -eq 'w4a8') { 'the 11 GB four-bit video models' } else { 'the 19.5 GB int8 video models' })) 'Green'
}
if ($Machine.engine.found) {
    $hint = Join-Path $RepoRoot 'tela-home.txt'
    if ($EngineHome -or $Machine.engine.how -notin @('the engine installer default', 'TELA_HOME')) {
        if ($DryRun) { Write-Say ('(dry run) would write tela-home.txt with ' + $Machine.engine.home) 'DarkGray' }
        else {
            Set-Content -LiteralPath $hint -Value $Machine.engine.home -Encoding ASCII
            Write-Say ('tela-home.txt  ->  ' + $Machine.engine.home) 'Green'
        }
    }
}
# The launcher and the sidecar look for the weights in one place each; this line is how both learn
# where you put them. Without it a library on a second drive reads as empty on the next start, and
# the page offers nothing while 60 GB sit one drive away. Read back by the next run, by -Verify, by
# hub\telamisu.bat and by hub\telamisu-server.ps1 - the same habit as tela-home.txt.
$mdirNote = Join-Path $RepoRoot 'models-dir.txt'
if ($DryRun) {
    Write-Say ('(dry run) would write models-dir.txt with ' + $ModelsDir) 'DarkGray'
} else {
    Set-Content -LiteralPath $mdirNote -Value $ModelsDir -Encoding ASCII
    Write-Say ('models-dir.txt  ->  ' + $ModelsDir) 'Green'
}
Write-Say ('spill folder the engine will use: ' + $Plan.spill) 'DarkGray'

# --------------------------------------------------------- step 11: verify
Write-Step 11 'Does it actually work'
$bad = 0
if ($DryRun) {
    Write-Say '(dry run: no checks that need the files, and nothing was written)' 'DarkGray'
} else {
    $inv2 = Get-ModelsInventory -ModelsDir $ModelsDir -Catalog $Catalog
    $Machine.inventory = $inv2
    $rows = Get-VerifyReport -Machine $Machine -Catalog $Catalog -ModelsDir $ModelsDir -Profile $pick.profile -RepoRoot $RepoRoot
    $bad = Show-VerifyReport -Rows $rows
    if ($bad -gt 0) {
        Write-Say 'The manual guide walks through each of these: docs\INSTALL.md' 'White'
        if (Test-Yes 'Show the last lines of the log?' $true 'logtail') {
            Get-Content -LiteralPath $LogPath -Tail 25 | ForEach-Object { Write-Host ('      ' + $_) -ForegroundColor DarkGray }
        }
    }
}

# ------------------------------------------------------------ step 12: done
Write-Step 12 'Done'
Write-Say 'Start it with hub\telamisu.bat - double-click it, or run it from a terminal.' 'White'
Write-Host '    the page opens at http://127.0.0.1:8796/ on this machine only'
# The sidecar puts finished renders under its own engine home (Resolve-TelaHome + \output), not
# under this folder - say the real place, or the line reads as a second install location.
$doneOut = Join-Path $RepoRoot 'output'
if ($Machine.engine.found) { $doneOut = Join-Path $Machine.engine.home 'output' }
Write-Host ('    finished videos land in ' + $doneOut)
if (-not $Machine.comfy.found) {
    # Said once here so the grey image buttons on the page are not a mystery: ComfyUI is a second
    # engine this installer only detects. docs\INSTALL.md section 10 is the how-to.
    Write-Host '    the image buttons need ComfyUI, which this installer only looks for - docs\INSTALL.md section 10'
}
Write-Host '    the first video is the slow one: the weights load from disk, then they are cached'
Write-Fact 're-check later' "$RepoRoot\install.ps1 -Verify".Replace("$RepoRoot\", '.\') 'DarkGray'
Write-Fact 'the manual path' 'docs\INSTALL.md, which stays correct whatever this installer does' 'DarkGray'
if ($Decided) {
    # Say it once at the end as well as at the start: this run asked nothing, so anything that needs
    # changing is a decision to argue with, and each one is in the log with its reason.
    Write-Say 'Nothing was asked on the way here. Every decision is in install-log.txt with the reason beside it, and install.bat -Ask asks them all again if you want to change one.' 'DarkGray'
}
if ($bad -gt 0) { Write-Say ($bad.ToString() + ' check(s) above still need attention.') 'Yellow'; exit 2 }
if ($DryRun) { Write-Say 'Dry run finished: nothing was downloaded or written.' 'Cyan'; exit 0 }
Write-Say 'Everything checked out. Have fun with it.' 'Green'
exit 0
