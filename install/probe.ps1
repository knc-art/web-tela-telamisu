# ---------------------------------------------------------------------------
#  Telamisu bootstrap - probe module
#
#  Dot-sourced by install.ps1. Defines Get-TelaMachine and its parts; running this
#  file on its own does nothing but print a one-line self-test.
#
#  Rules this file lives by:
#    - read-only. Probing never writes, downloads, installs or starts anything.
#    - every measurement is wrapped so a missing driver, a locked WMI class or a
#      machine with no NVIDIA card returns a plain answer instead of a red error.
#    - nothing here prints a path we did not actually find, and nothing invents a
#      filename: names come from install\catalog.json or, better, from the engine.
#
#  Windows PowerShell 5.1 compatible: no ??, no ternary, no PS7-only cmdlets.
# ---------------------------------------------------------------------------

$script:ProbeErrors = @()

function Add-ProbeError {
    param([string]$What)
    $script:ProbeErrors += $What
}

function Read-InstallCatalog {
    <# Reads install\catalog.json. This is the FALLBACK manifest: when an engine is
       present the caller asks the engine instead (see Get-EngineTruth in install.ps1). #>
    param([string]$Path)
    if (-not $Path) { $Path = Join-Path $PSScriptRoot 'catalog.json' }
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "missing $Path - the installer cannot price a download plan without its catalog"
    }
    $raw = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
    return ($raw | ConvertFrom-Json)
}

function Get-GpuInfo {
    <# Returns @{ cards = @(@{name; vram_mb; driver}); source; note } #>
    $out = @{ cards = @(); source = 'none'; note = '' }
    $smi = $null
    foreach ($c in @('nvidia-smi',
                     (Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'),
                     (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe'))) {
        if ($c -eq 'nvidia-smi') {
            $cmd = Get-Command nvidia-smi -ErrorAction SilentlyContinue
            if ($cmd) { $smi = $cmd.Source; break }
        } elseif (Test-Path -LiteralPath $c) { $smi = $c; break }
    }
    if ($smi) {
        try {
            $csv = & $smi --query-gpu=name,memory.total,driver_version --format=csv,noheader,nounits 2>$null
            if ($LASTEXITCODE -eq 0 -and $csv) {
                foreach ($line in @($csv)) {
                    $bits = "$line" -split ','
                    if ($bits.Count -lt 3) { continue }
                    $out.cards += @{
                        name     = ($bits[0] -replace '^\s+|\s+$', '')
                        vram_mb  = [int](($bits[1] -replace '[^\d]', ''))
                        driver   = ($bits[2] -replace '^\s+|\s+$', '')
                    }
                }
                $out.source = 'nvidia-smi'
            }
        } catch { Add-ProbeError "nvidia-smi: $($_.Exception.Message)" }
    }
    if ($out.cards.Count -eq 0) {
        # WMI sees every display adapter. AdapterRAM is a 32-bit field, so a card with
        # more than 4 GB reports 4096 MB - that is a WMI limit, not the truth, and the
        # caller has to say so out loud rather than pick a profile off it.
        try {
            foreach ($vc in Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop) {
                if (-not $vc.Name) { continue }
                $mb = [int][math]::Ceiling(([int64]$vc.AdapterRAM) / 1MB)
                $out.cards += @{ name = [string]$vc.Name; vram_mb = $mb; driver = [string]$vc.DriverVersion }
            }
            if ($out.cards.Count -gt 0) {
                $out.source = 'wmi'
                $out.note = 'read from Windows display adapters: AdapterRAM caps at 4096 MB, so the VRAM figure here is a floor, not a measurement'
            }
        } catch { Add-ProbeError "Win32_VideoController: $($_.Exception.Message)" }
    }
    if ($out.cards.Count -eq 0) { $out.note = 'no display adapter found - this app needs an NVIDIA card (RTX 20, 30, 40 or 50 series)' }
    return $out
}

function Get-RamInfo {
    $o = @{ total_gb = 0.0; free_gb = 0.0; cores = 0; pagefile_mb = 0; note = '' }
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $o.total_gb = [math]::Round(([int64]$os.TotalVisibleMemorySize) / 1MB, 1)
        $o.free_gb  = [math]::Round(([int64]$os.FreePhysicalMemory)  / 1MB, 1)
    } catch { Add-ProbeError "Win32_OperatingSystem: $($_.Exception.Message)" }
    $o.cores = [int]$env:NUMBER_OF_PROCESSORS
    try {
        $pf = @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction SilentlyContinue)
        foreach ($p in $pf) { $o.pagefile_mb += [int]$p.AllocatedBaseSize }
    } catch { Add-ProbeError "Win32_PageFileUsage: $($_.Exception.Message)" }
    if ($o.total_gb -eq 0) { $o.note = 'could not read installed memory' }
    return $o
}

function Get-DiskInfo {
    <# One row per fixed or removable drive, with the thing that actually decides
       speed on this app: NVMe or spinning platter. Spill files make a hard drive the
       bottleneck even when there is plenty of room on it. #>
    $rows = @()
    foreach ($d in @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        if ($null -eq $d.Free) { continue }
        $letter = "$($d.Name)"
        if ($letter.Length -ne 1) { continue }
        $row = @{
            letter   = $letter
            root     = ($letter + ':\')
            label    = ''
            total_gb = [math]::Round((($d.Used + $d.Free) / 1GB), 1)
            free_gb  = [math]::Round(($d.Free / 1GB), 1)
            media    = 'unknown'
            fixed    = $true
            note     = ''
        }
        try {
            $vol = Get-Volume -DriveLetter $letter -ErrorAction Stop
            $row.label = [string]$vol.Label
            if ("$($vol.DriveType)" -ne 'Fixed') { $row.fixed = $false }
        } catch { Add-ProbeError "Get-Volume $letter" }
        try {
            $disk = Get-Partition -DriveLetter $letter -ErrorAction Stop | Get-Disk -ErrorAction Stop | Select-Object -First 1
            if ($disk) {
                $bus  = [string]$disk.BusType
                $spin = 0
                try { $spin = [int]$disk.SpinRate } catch { $spin = 0 }
                if ($bus -match 'USB' -or -not $row.fixed) { $row.media = 'usb' }
                elseif ($bus -match 'NVMe')                { $row.media = 'nvme' }
                elseif ($spin -ne 0)                       { $row.media = 'hdd' }
                elseif ($bus -match 'SATA|SCSI|RAID|iSCSI'){ $row.media = 'ssd' }
                else { $row.media = 'unknown' }
                if ($bus -match 'iSCSI|RAID') { $row.note = "bus $bus" }
            }
        } catch { Add-ProbeError "Get-Disk $letter" }
        if ($row.total_gb -ge 1) { $rows += $row }
    }
    return $rows
}

function Find-Engine {
    <# Engine home, in the same order the launcher probes, so the installer and the
       page can never disagree about which tela.exe they mean. #>
    param([string]$RepoRoot)
    $o = @{ found = $false; home = ''; exe = ''; how = ''; other = @() }
    $cands = @()
    if ($env:TELA_HOME) { $cands += @{ path = $env:TELA_HOME; how = 'TELA_HOME' } }
    if ($RepoRoot) {
        $hint = Join-Path $RepoRoot 'tela-home.txt'
        if (Test-Path -LiteralPath $hint) {
            $line = ((Get-Content -LiteralPath $hint -TotalCount 1) -replace '^\s+|\s+$', '')
            if ($line) { $cands += @{ path = $line; how = 'tela-home.txt' } }
        }
    }
    $cands += @{ path = (Join-Path $env:LOCALAPPDATA 'tela'); how = 'the engine installer default' }
    $cands += @{ path = (Join-Path $env:USERPROFILE 'tela');  how = 'a folder in your user profile' }
    $cands += @{ path = 'C:\tela'; how = 'C:\tela' }
    foreach ($c in $cands) {
        $exe = Join-Path $c.path 'bin\tela.exe'
        if (Test-Path -LiteralPath $exe) {
            if (-not $o.found) { $o.found = $true; $o.home = $c.path; $o.exe = $exe; $o.how = $c.how }
            else { $o.other += $c.path }
        }
    }
    if (-not $o.found) {
        $cmd = Get-Command tela -ErrorAction SilentlyContinue
        if ($cmd) {
            # tela on PATH but no bin\tela.exe under a known home: the launcher needs a
            # home folder, so report it as a lead rather than a find.
            $o.other += [string]$cmd.Source
            $o.how = 'a tela command on PATH, which is not enough for the launcher'
        }
    }
    return $o
}

function Find-Ffmpeg {
    $o = @{ found = $false; ffmpeg = ''; ffprobe = ''; how = '' }
    if ($env:FFMPEG_HOME) {
        $a = Join-Path $env:FFMPEG_HOME 'ffmpeg.exe'
        $b = Join-Path $env:FFMPEG_HOME 'ffprobe.exe'
        if ((Test-Path -LiteralPath $a) -and (Test-Path -LiteralPath $b)) {
            $o.found = $true; $o.ffmpeg = $a; $o.ffprobe = $b; $o.how = 'FFMPEG_HOME'
            return $o
        }
    }
    $f = Get-Command ffmpeg.exe  -ErrorAction SilentlyContinue
    $p = Get-Command ffprobe.exe -ErrorAction SilentlyContinue
    if ($f -and $p) {
        $o.found = $true; $o.ffmpeg = [string]$f.Source; $o.ffprobe = [string]$p.Source
        $o.how = 'on PATH'
    }
    return $o
}

function Find-ComfyUI {
    <# DETECT ONLY. ComfyUI owns its own directory layout and two of the still-image
       buttons are the only reason it matters here. Never installed, never moved. #>
    $found = @()
    $cands = @()
    if ($env:COMFY_HOME) { $cands += $env:COMFY_HOME }
    $leafs = @('ComfyUI_windows_portable', 'ComfyUI', 'comfyui')
    $baseDirs = @($env:USERPROFILE,
                  [Environment]::GetFolderPath('Desktop'),
                  (Join-Path $env:USERPROFILE 'Downloads'),
                  'C:\', 'D:\', 'E:\')
    foreach ($base in $baseDirs) {
        if (-not $base) { continue }
        foreach ($leaf in $leafs) {
            # string concatenation, not Join-Path: Join-Path insists the drive exists
            $cands += ($base.TrimEnd('\') + '\' + $leaf)
        }
    }
    foreach ($c in $cands) {
        if (-not $c) { continue }
        $main = $c.TrimEnd('\') + '\ComfyUI\main.py'
        $flat = $c.TrimEnd('\') + '\main.py'
        try {
            if ((Test-Path -LiteralPath $main -ErrorAction Stop) -or (Test-Path -LiteralPath $flat -ErrorAction Stop)) {
                if ($found -notcontains $c) { $found += $c }
            }
        } catch { Add-ProbeError "checking $c" }   # a drive letter that does not exist, or no read rights
    }
    return @{ found = ($found.Count -gt 0); paths = $found }
}

function Get-ModelsInventory {
    <# Which catalog files already sit in this models folder, and whether the size
       looks right. A file half-downloaded by a browser is the usual cause of an
       engine that dies mid-boot, so size is worth checking even though we have no
       checksum to offer - the engine's own doctor is the one that can verify bytes. #>
    param([string]$ModelsDir, $Catalog)
    $inv = @{ dir = $ModelsDir; present = @(); missing = @(); wrong_size = @() }
    if (-not $ModelsDir -or -not (Test-Path -LiteralPath $ModelsDir)) {
        foreach ($f in @($Catalog.files)) { if ($f.filename) { $inv.missing += $f.id } }
        return $inv
    }
    $tol = 0.03
    try { if ($Catalog.size_tolerance) { $tol = [double]$Catalog.size_tolerance } } catch {}
    $all = @()
    try { $all = @(Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter *.safetensors -ErrorAction SilentlyContinue) }
    catch { Add-ProbeError "scanning $ModelsDir" }
    foreach ($f in @($Catalog.files)) {
        if (-not $f.filename) { continue }        # discovered from the engine instead
        $hit = @($all | Where-Object { $_.Name -eq $f.filename })
        if ($hit.Count -eq 0) { $inv.missing += $f.id; continue }
        $item = $hit[0]
        $want = ([double]$f.approx_gb) * 1GB
        $row = @{ id = $f.id; path = $item.FullName; gb = [math]::Round(($item.Length / 1GB), 2) }
        $inv.present += $row
        if ($want -gt 0 -and [math]::Abs($item.Length - $want) / $want -gt $tol) {
            $row2 = @{}; foreach ($k in $row.Keys) { $row2[$k] = $row[$k] }
            $row2['expected_gb'] = [math]::Round($want / 1GB, 2)
            $inv.wrong_size += $row2
        }
    }
    return $inv
}

function Get-TelaMachine {
    <# One call, one answer: everything the plan step needs to know about this PC. #>
    param([string]$RepoRoot, $Catalog)
    if (-not $Catalog) { $Catalog = Read-InstallCatalog }
    $m = @{ catalog = $Catalog; repo_root = $RepoRoot; errors = @() }
    $m.gpu      = Get-GpuInfo
    $m.ram      = Get-RamInfo
    $m.disks    = Get-DiskInfo
    $m.engine   = Find-Engine -RepoRoot $RepoRoot
    $m.ffmpeg   = Find-Ffmpeg
    $m.comfy    = Find-ComfyUI
    $home_guess = $null
    foreach ($d in @($m.disks | Where-Object { $_.media -eq 'nvme' -and $_.fixed } | Sort-Object free_gb -Descending)) {
        $home_guess = (Join-Path ($d.root + 'tela') 'models'); break
    }
    if (-not $home_guess) { $home_guess = (Join-Path $env:LOCALAPPDATA 'tela\models') }
    $m.default_models_dir = $home_guess
    $m.inventory = Get-ModelsInventory -ModelsDir $home_guess -Catalog $Catalog
    $vram = 0
    foreach ($c in @($m.gpu.cards)) { if ([int]$c.vram_mb -gt $vram) { $vram = [int]$c.vram_mb } }
    $m.vram_gb = [math]::Round(($vram / 1024), 1)
    $m.gpu_count = $m.gpu.cards.Count
    $m.errors = $script:ProbeErrors
    return $m
}

function Select-InstallProfile {
    <# The machine -> budget table from docs/BOOTSTRAP.md section 4, in one place so the
       installer, hub\profile.txt and docs/ENGINE.md can never tell three stories. #>
    param($Machine, $Catalog, [switch]$ForceSmall)
    $vram = [double]$Machine.vram_gb
    $ram  = [double]$Machine.ram.total_gb
    if ($vram -lt [double]$Catalog.profile_floor_vram_gb) {
        return @{ profile = 'too_small'; why = "the engine needs about $([double]$Catalog.profile_floor_vram_gb) GB of VRAM to start; this card reports $vram GB" }
    }
    if ($ForceSmall -or ($vram -le 10 -and $vram -ge 6)) { return @{ profile = 'small'; why = "$vram GB of VRAM: budgets sit under the card so it cannot be asked for more than it has" } }
    if ($vram -le 24 -or $ram -lt [double]$Catalog.profiles.dedicated.needs_ram_gb) {
        return @{ profile = 'lite'; why = "$vram GB of VRAM and $ram GB of RAM: shared-box budgets with the 4-bit text encoder" }
    }
    return @{ profile = 'dedicated'; why = "$vram GB of VRAM and $ram GB of RAM, with the GPU to itself" }
}

if ($MyInvocation.InvocationName -eq '.') {
    # dot-sourced, as install.ps1 does - nothing to print
} else {
    Write-Host 'probe.ps1 is dot-sourced by install.ps1; run install.ps1 instead.'
}
