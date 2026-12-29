#requires -Version 5.1
<#
.SYNOPSIS
  Telamisu sidecar: launcher + log tailer for the local Tela engine, plus the
  standalone Upscale studio (any common image/video format -> RelayVSR / SeedVR2).

.DESCRIPTION
  Telamisu is the CLIENT for the Tela engine: this sidecar serves the page, owns `tela.exe serve`,
  starts and stops it, tails the log, and runs the CLI-only paths that the engine API has no
  route for (H3-Image stills, Upscale-studio passes). Tela itself is a separate, separately
  licensed program you install yourself - see docs/ENGINE.md. This repo ships no engine binary,
  no weights and no model files. Nothing here assumes a drive letter either: TELA_HOME, COMFY_HOME,
  FFMPEG_HOME and HUB_PORT decide where everything lives (see README.md "Configuration"). Only ONE
  sidecar may own the engine at a time, so this one refuses to start while another pid file is
  alive, and the page never runs two engines at once (that OOMed the GPU before).

  What the page offers: start/stop with a memory profile, live log and engine decisions, T2VA /
  Ref2VA / FL2VA video jobs, H3-Image and ComfyUI stills, a History panel, side-by-side Compare
  and a standalone Upscale studio with the whole `tela render --upscaler` knob set (engine, scale,
  quant, detail, interval, colour fix, batch, overlap, tile, tile overlap, noise, seed, crf,
  pixel format, vram budget). Two behaviours are worth reading before you touch anything,
  because they are the reason this sidecar exists at all - see FL2VA below and /outputs/ingest.

  FL2VA, and it is a page-level thing: in FL2VA mode the attached photo is
  sent as the engine body key "first_frame" instead of "input_reference". The fl2va checkpoint
  ignores input_reference, so the video was generated from the prompt alone (measured: frame 0
  of the render sat 9.6 dB from the photo without the key and 29.5 dB with it). Ref2VA still
  sends input_reference, T2VA still sends neither, H3-Image and the Upscale studio are untouched.

  A finished engine job only lives in %TEMP% for about an hour, so /outputs/ingest copies the
  completed file into the output folder before that TTL deletes it - which is why every render
  lands in $TELA_HOME\output and the History panel survives an engine idle-out. Formats
  the sidecar cannot hand to Tela natively (everything except .mp4 and .png) are normalised by
  ffmpeg first; video jobs never come through here - they go straight to the engine's own API.

  Serves the hub page, starts/stops `tela.exe serve`, tails the engine log, lists output
  files and passes `tela doctor --json` through. It does NOT proxy the engine HTTP API:
  the browser talks to http://127.0.0.1:8765 directly (the engine is CORS-open).

  Runs as a plain user process (localhost HttpListener needs no admin rights).

  Endpoints (all JSON, all with Access-Control-Allow-Origin: * and Cache-Control: no-store):
    GET /                     the app page (telamisu.html) or a plain note if it is missing
    GET /healthz              engine up / pid / last profile / started_at / hub_version
    GET /start?profile=...    launch the engine (dedicated | lite | small); never two at once
    GET /stop                 stop tela.exe and its children
    GET /log?since=<n>        incremental merged log tail (byte-offset based)
    GET /perf                 parsed engine timing/decision lines
    GET /outputs              newest-first output listing (max 60)
    GET /outputs/file?i=<n>   stream a file (Accept-Ranges / byte ranges supported)
    GET /outputs/file?name=<f>  same, addressed by file name (survives a new render landing)
    GET /outputs/open?i=<n>   open a file with the OS viewer
    GET /outputs/folder       open the output folder ($TELA_OUTPUT_DIR) in Explorer
    GET /outputs/ingest?job=  copy a completed engine job's file from its %TEMP% dir into the
                              output folder before the ~1 h TTL deletes it (mp4/png by frames)
    POST /image/render        H3-Image still via CLI: stops serve, runs `tela render --frames 1`,
                              restarts serve when done (body: prompt,size,steps,cfg,seed,sampler,
                              name?,input_reference? data-URI); see docs/ENGINE.md.
                               (Video jobs never come through here: the page posts those
                               straight to the engine, where FL2VA now sends "first_frame"
                               and Ref2VA sends "input_reference", both as data URIs.)
    GET /image/status         state/bytes/elapsed/tail of the running or last image render
    GET /image/cancel         kill the running image render and restart serve
    GET /doctor               `tela doctor --json`, verbatim, cached for 3 seconds
    GET /disk                 RAM / pinned / VRAM / disk / spill numbers
    GET /rawlog               plain-text tail of the stderr log

    --- the standalone Upscale studio (tela render -i <file> --upscaler <spec>) ---
    GET  /upscale/engines     the upscaler catalogue + which weights are actually on disk
    POST /upscale/upload?name=<f>   raw request body = file bytes -> $TELA_HOME\uploads\<f>
                                    (+ ffprobe read-back: width/height/fps/duration/codec/audio)
    GET  /upscale/pick        opens a native Windows "open file" dialog in a helper process
    GET  /upscale/pick/result  the path that dialog picked (null until it is closed)
    GET  /uploads/file?name=  stream an uploaded file back for the preview pane (ranges ok)
    GET  /local/file?path=    stream ANY local media file (127.0.0.1 only, media extensions
                              only) so a picked/typed path can be previewed without uploading
    POST /upscale/studio      start one upscale job (body: src,engine,scale,quant,detail,
                              interval,colorfix,batch,overlap,tile,tileoverlap,noise,seed,
                              crf,pixfmt,vram,name). Stops serve, ffmpeg-normalises the input
                              when Tela cannot read it, runs one CLI pass, restarts serve.
    GET  /upscale/studio/status  state/bytes/elapsed/tail for that job (its own log file)
    GET  /upscale/studio/cancel  kill the job's process tree and restart serve
    GET /upscale/run          the History-panel x2 upscale pass
    OPTIONS *                 204 + CORS
    HEAD <route>              same as GET, headers only (no entity body)
    any other method          405 {"error":{"code":"method_not_allowed",...}}
    anything else             404 {"error":{"code":"not_found","message":"no route for GET <path>"}}

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File telamisu-server.ps1 -Port 8796
#>
[CmdletBinding()]
param(
    [int]$Port = 0,
    [string]$DefaultProfile = ''
)

$ErrorActionPreference = 'Continue'

# The memory profiles that exist, in the order the page lists them. Adding one means adding it
# here, to $Profiles below, and to the PROFILES object in telamisu.html.
$script:ProfileNames = @('dedicated', 'lite', 'small')

# Profile to offer at start-up: -DefaultProfile, then HUB_PROFILE from telamisu.bat, then
# hub\profile.txt (written once by the bootstrap installer from what it measured on this PC),
# then 'dedicated'. An unrecognised name falls back quietly: the page always shows the profile
# actually in force, and a typo in an environment variable must never block a start.
#
# profile.txt may carry a SECOND line naming which DiT format to boot. It is still parsed so an
# old file keeps working, but since v1.0.4 the launcher boots the int8 pair ALWAYS: the four-bit
# path could only attach the turbo LoRA in :branch mode, and branch-attached LoRAs render black
# frames. A 'w4a8' line is noted on the start log and ignored. 'auto' or no second line means
# the same thing.
$script:DitHint = 'auto'
if ([string]::IsNullOrWhiteSpace($DefaultProfile)) { $DefaultProfile = [string]$env:HUB_PROFILE }
if ([string]::IsNullOrWhiteSpace($DefaultProfile) -and $PSScriptRoot) {
    $profileFile = Join-Path $PSScriptRoot 'profile.txt'
    if (Test-Path -LiteralPath $profileFile) {
        try {
            $plines = @(((Get-Content -LiteralPath $profileFile -Raw -ErrorAction Stop) -split "`r?`n") |
                        ForEach-Object { $_.Trim() } | Where-Object { $_ })
            if ($plines.Count -gt 0) { $DefaultProfile = $plines[0] }
            if ($plines.Count -gt 1 -and @('w4a8', 'int8') -contains $plines[1].ToLower()) { $script:DitHint = $plines[1].ToLower() }
        } catch { $DefaultProfile = '' }
    }
}
if ($script:ProfileNames -notcontains $DefaultProfile) { $DefaultProfile = 'dedicated' }

# 8796 is simply the port this project has always answered on. Nothing here needs a particular
# port: pass -Port, or set TELAMISU_PORT / HUB_PORT, and the page follows via ?port= or
# localStorage. Only one sidecar is ever allowed to own tela.exe at a time, whatever the number.
if ($Port -le 0) {
  # Default port. Override without editing code: -Port 8899, or TELAMISU_PORT / HUB_PORT in the
  # environment (the launcher sets HUB_PORT; the page also accepts ?port= so both stay in sync).
  $Port = 8796
  foreach ($evName in @('TELAMISU_PORT', 'HUB_PORT')) {
    $envPortRaw = (Get-Item -LiteralPath ('Env:' + $evName) -ErrorAction SilentlyContinue).Value
    $envPort = 0
    if ([int]::TryParse([string]$envPortRaw, [ref]$envPort) -and $envPort -gt 0) { $Port = $envPort; break }
  }
}

# ------------------------------------------------------------------ paths / constants
# The number's source of truth is the VERSION file in this repo's root folder, which overrides the
# fallback below at start-up. A release bump moves VERSION, this fallback, the `vX.Y.Z` tag and the
# two version strings in telamisu.html: CI fails if the page <title> disagrees with VERSION.
$HubVersion = '1.0.1'
if ($PSScriptRoot) {
    $verFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'VERSION'
    if (Test-Path -LiteralPath $verFile) {
        $vtext = ((Get-Content -LiteralPath $verFile -Raw) -as [string]).Trim().TrimStart('v')
        if ($vtext -match '^\d+\.\d+(\.\d+)?([.-][0-9A-Za-z.-]+)?$') { $HubVersion = $vtext }
    }
}

# Pid files, the serve pid and the page all live next to this script (the repo's hub\ folder),
# while every byte of working data stays under TELA_HOME - the repo folder never collects renders.
# TELA_HOME is the ENGINE's working directory: bin\tela.exe, models, output, spill, uploads and
# logs live under it. First match wins:  (1) the TELA_HOME environment variable (the launcher
# sets it),  (2) a one-line tela-home.txt in this repo's root folder,  (3) the first of
# ~\tela, %LOCALAPPDATA%\tela or C:\tela that actually has bin\tela.exe.
# Nothing else in the sidecar hard-codes a drive letter, so the app moves with the engine.
function Resolve-TelaHome {
  if (-not [string]::IsNullOrWhiteSpace($env:TELA_HOME)) { return $env:TELA_HOME.Trim().Trim('"') }
  if ($PSScriptRoot) {
    $hint = Join-Path (Split-Path -Parent $PSScriptRoot) 'tela-home.txt'
    if (Test-Path -LiteralPath $hint) {
      $t = ((Get-Content -LiteralPath $hint -Raw) -as [string]).Trim().Trim('"')
      if ($t) { return $t }
    }
  }
  $cands = @()
  if ($env:USERPROFILE)  { $cands += (Join-Path $env:USERPROFILE 'tela') }
  if ($env:LOCALAPPDATA) { $cands += (Join-Path $env:LOCALAPPDATA 'tela') }
  $cands += 'C:\tela'
  foreach ($c in $cands) { if (Test-Path -LiteralPath (Join-Path $c 'bin\tela.exe')) { return $c } }
  if ($env:USERPROFILE) { return (Join-Path $env:USERPROFILE 'tela') }
  return 'C:\tela'
}
$TelaHome   = Resolve-TelaHome
$WebuiDir   = Join-Path $TelaHome 'webui'
$SidecarDir = if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) { $WebuiDir } else { $PSScriptRoot }
$LogsDir    = Join-Path $TelaHome 'logs'
$BinExe     = Join-Path $TelaHome 'bin\tela.exe'
$OutputDir  = Join-Path $TelaHome 'output'

# Where the weights live. The bootstrap installer asks one question about this - on most machines the
# drive with 120 GB free is not C: - and writes the answer to a one-line models-dir.txt next to
# tela-home.txt. Without that note nothing here behaves differently: the folder is <TELA_HOME>\models,
# the same path this file has always used. Order: TELA_MODELS (the launcher sets it, or you do), then
# models-dir.txt while that folder is actually there, then <TELA_HOME>\models. A note pointing at a
# folder that is not there right now - a drive that moved, a share not mounted yet - is ignored rather
# than obeyed: the page would otherwise report an empty library while the real one sits one drive away.
function Resolve-ModelsDir {
  if (-not [string]::IsNullOrWhiteSpace($env:TELA_MODELS)) { return $env:TELA_MODELS.Trim().Trim('"') }
  if ($PSScriptRoot) {
    $note = Join-Path (Split-Path -Parent $PSScriptRoot) 'models-dir.txt'
    if (Test-Path -LiteralPath $note) {
      $t = ''
      try { $t = ((Get-Content -LiteralPath $note -TotalCount 1) -as [string]).Trim().Trim('"') } catch { $t = '' }
      if ($t -and (Test-Path -LiteralPath $t)) { return $t }
    }
  }
  return (Join-Path $TelaHome 'models')
}
$ModelsDir  = Resolve-ModelsDir
# Scratch space sits BESIDE the weights rather than beside the engine, because the installer promises
# the drive you picked keeps both: a render that needs room should not fill the system drive you were
# warned about. On the default layout the parent of <TELA_HOME>\models is <TELA_HOME>, so this is the
# same folder as before and nothing moves on an existing machine.
$ModelsParent = ''
try { $ModelsParent = [string](Split-Path -Parent $ModelsDir) } catch { $ModelsParent = '' }
$SpillDir   = if (-not [string]::IsNullOrWhiteSpace($env:TELA_SPILL_DIR)) {
  $env:TELA_SPILL_DIR.Trim().Trim('"')
} elseif ($ModelsParent) {
  Join-Path $ModelsParent 'spill'
} else {
  Join-Path $TelaHome 'spill'
}
$UploadDir  = Join-Path $TelaHome 'uploads'   # what the Upscale studio drops / picks / uploads

$StderrLog  = Join-Path $LogsDir 'serve-stderr.log'
$StdoutLog  = Join-Path $LogsDir 'serve-stdout.log'
$HubLog     = Join-Path $LogsDir 'telamisu-hub.log'        # sidecar log; the engine keeps serve-stdout/-stderr.log next to it
$HubPidFile   = Join-Path $SidecarDir 'telamisu-hub.pid'   # our own pid, so the stopper can find us
# Optional older sidecar installs that may still be living under TELA_HOME (hub-1.5\, hub-1.2\,
# hub-1.1\, webui\). Only ONE sidecar may own tela.exe, so we look for them before starting and
# refuse to double-book the engine. On a fresh install none of these files exist - harmless.
$Prev15HubPid = Join-Path $TelaHome 'hub-1.5\hub-server-1.5.pid'
$Prev152HubPid = Join-Path $TelaHome 'hub-1.52\hub-server-1.52.pid'
$Prev151HubPid = Join-Path $TelaHome 'hub-1.51\hub-server-1.51.pid'
$PrevHubPid   = Join-Path $TelaHome 'hub-1.2\hub-server-1.2.pid'
$Prev11HubPid = Join-Path $TelaHome 'hub-1.1\hub-server-1.1.pid'
$LegacyHubPid = Join-Path $WebuiDir 'hub-server.pid'
$ServePidFile = Join-Path $SidecarDir 'telamisu-serve.pid' # the tela.exe serve process, when WE started it
$HtmlFile     = Join-Path $SidecarDir 'telamisu.html'      # the page this sidecar serves at GET /
$ImgErrLog  = Join-Path $LogsDir 'img-render-stderr.log'
$ImgPromptFile = Join-Path $LogsDir 'img_prompt.txt'   # temp prompt file handed to the CLI
$ImgNegFile    = Join-Path $LogsDir 'img_prompt_neg.txt'  # its negative twin, see Start-ImageRenderProcess
$DefaultImageNegative = 'low quality, blurry, watermark, text, logo, jpeg artifacts, oversaturated, deformed'
$UpErrLog   = Join-Path $LogsDir 'upscale-studio-stderr.log'  # CLI log of the Upscale studio job
$UpCmdFile  = Join-Path $LogsDir 'upscale-studio.cmd'         # generated ffmpeg + tela command
$PickResult = Join-Path $LogsDir 'upscale-pick.txt'           # native open-dialog handoff
# The launcher creates these; do it here too so a sidecar started straight from PowerShell works.
foreach ($need in @($LogsDir, $OutputDir, $SpillDir, $UploadDir)) {
    if (-not (Test-Path -LiteralPath $need)) { New-Item -ItemType Directory -Path $need -Force -ErrorAction SilentlyContinue | Out-Null }
}

# Tela 0.5.20 reads .mp4 and .png natively; every other common format is normalised to one of
# those by ffmpeg first. Put ffmpeg.exe / ffprobe.exe on PATH, or point FFMPEG_HOME at the folder
# that holds them (winget's Gyan.FFmpeg, a scoop install, whatever you already have).
$FfmpegExe  = if ([string]::IsNullOrWhiteSpace($env:FFMPEG_HOME)) { 'ffmpeg.exe' } else { Join-Path $env:FFMPEG_HOME.Trim().Trim('"') 'ffmpeg.exe' }
$FfprobeExe = if ([string]::IsNullOrWhiteSpace($env:FFMPEG_HOME)) { 'ffprobe.exe' } else { Join-Path $env:FFMPEG_HOME.Trim().Trim('"') 'ffprobe.exe' }
if (-not (Test-Path -LiteralPath $FfmpegExe)) {
    $which = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
    if ($which) { $FfmpegExe = [string]$which.Source }
}
if (-not (Test-Path -LiteralPath $FfprobeExe)) {
    $whichp = Get-Command ffprobe.exe -ErrorAction SilentlyContinue
    if ($whichp) { $FfprobeExe = [string]$whichp.Source }
}
$HaveFfmpeg  = Test-Path -LiteralPath $FfmpegExe
$HaveFfprobe = Test-Path -LiteralPath $FfprobeExe

$EnginePort = 8765
$EngineCheckpoint = 'minimax_h3_fl2va_pruned_int8_convrot.safetensors'
$EngineCheckpointInt4 = 'minimax-h3-fl2va-int4.safetensors'   # retired in v1.0.4: the 11 GB W4A8 twin only ever booted with the LoRA in :branch mode, which renders black. Kept named so an old serve command line still reads; nothing boots it.
$EngineLora       = 'minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors:1:fold'
$EngineKnots      = '1.0,0.972973,0.923077,0.8,0.571429,0.333333,0.0'

# Memory profiles: what we tell the engine it may hold in VRAM, in pinned RAM, and how much of the
# GPU it may use. dedicated is tuned for the box this was built on (128 GB host RAM, 32 GB GPU) -
# treat it as an example and scale it to your own machine, see docs/ENGINE.md.
# Tela's H3 stack is ~46 GB of weights (DiT 19.5 + text encoder 25.3 + image VAE 1.1) and it
# preloads ~25.3 GB of codecs, so a too-small host budget shows up as a degraded start:
# "codecs preload_codecs degraded to disk (need_gib=25.28 avail_gib=25.57 total_gib=26.00)".
# That line is NORMAL on a small box, not a failure: the engine streams weights from NVMe and the
# output is identical. Pick the profile by the smallest of (free RAM, VRAM):
#   dedicated = the whole GPU to us and >=55 GB of RAM free (int8 text encoder, 25.3 GB on disk)
#   lite      = a shared or smaller box, 12-24 GB VRAM (same int8 text encoder as dedicated)
#               The int4 encoder (qwen3vl_32b_minimax_h3_int4.safetensors) is NOT an option on any
#               profile: with the locked int8 convrot DiT it coerces to w4a8 and feeds garbage
#               embeddings, so every text-to-video job renders a coherent but UNRELATED scene
#               (verified 1.0.4: sunflower-car prompt rendered a glass sphere; same with and
#               without the turbo LoRA). Streaming the 25.3 GB encoder under a small RAM budget is
#               the documented degraded start - slower, identical output.
#   small     = a card at or below 10 GB VRAM, 8 GB included. Its budgets sit UNDER the card on
#               purpose - a cap larger than the card invites OOM, and the engine's own measured
#               figures at an 8 GB cap are a 7.43 GiB peak on a 4090 (+1.9%) and 7.30 GiB on a
#               3090 (+2.6%). Each profile names its text encoder file, so that file must exist:
#               Get-EngineBootIssues checks it before we start, not inside tela.exe.
$Profiles = [ordered]@{
    dedicated = @{ vram = '28gb'; ram = '64gb'; ram_gb = 64; gpu = '85'; te = 'qwen3vl_32b_minimax_h3_int8_convrot.safetensors' }
    lite      = @{ vram = '10gb'; ram = '14gb'; ram_gb = 14; gpu = '40'; te = 'qwen3vl_32b_minimax_h3_int8_convrot.safetensors' }
    small     = @{ vram = '7gb';  ram = '12gb'; ram_gb = 12; gpu = '40'; te = 'qwen3vl_32b_minimax_h3_int8_convrot.safetensors' }
}

# Environment the engine (and `tela doctor`) must see. Children inherit our block.
$env:TELA_MODELS    = $ModelsDir
$env:TELA_OUTPUT_DIR = $OutputDir
$env:TELA_SPILL_DIR  = $SpillDir
$env:TELA_OVERWRITE  = '1'

# ------------------------------------------------------- still-image engines
# H3-Image cannot be replaced INSIDE tela.exe: the binary only carries the MiniMax H3 DiT plus
# qwen3vl *text-encoder* code, and it rejects this quant format outright
# ("embed_tokens uses unsupported ComfyUI convrot-256 int8 rotation ... see issue #99").
# So Qwen Image 2.1 arrives as a SECOND ENGINE: ComfyUI on :8188, which does speak convrot int8
# (comfy\ops.py). The 2.1 weights stay on G: and are mounted into the C: engine through
# extra_model_paths.yaml, so nothing is copied.
# Optional neighbour install: ComfyUI, used ONLY by the Qwen 2.1 / Z-Image still paths (they POST
# to :8188). Same shape as TELA_HOME: (1) the COMFY_HOME environment variable, (2) a one-line
# comfy-home.txt in this repo's root folder, (3) ~\ComfyUI_windows_portable. When it is missing
# those two modes say so instead of failing. Both portable layouts are probed: the official
# ComfyUI_windows_portable ships python_embeded\, ComfyUI-Easy-Install ships python\.
function Resolve-ComfyHome {
  if (-not [string]::IsNullOrWhiteSpace($env:COMFY_HOME)) { return $env:COMFY_HOME.Trim().Trim('"') }
  if ($PSScriptRoot) {
    $hint = Join-Path (Split-Path -Parent $PSScriptRoot) 'comfy-home.txt'
    if (Test-Path -LiteralPath $hint) {
      $t = ((Get-Content -LiteralPath $hint -Raw) -as [string]).Trim().Trim('"')
      if ($t) { return $t }
    }
  }
  if ($env:USERPROFILE) { return (Join-Path $env:USERPROFILE 'ComfyUI_windows_portable') }
  return 'C:\ComfyUI_windows_portable'
}
$ComfyHome  = Resolve-ComfyHome
$ComfyPy    = @(
  (Join-Path $ComfyHome 'python_embeded\python.exe'),
  (Join-Path $ComfyHome 'python\python.exe')
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $ComfyPy) { $ComfyPy = Join-Path $ComfyHome 'python_embeded\python.exe' }
$ComfyMain  = Join-Path $ComfyHome 'ComfyUI\main.py'
$ComfyOut   = Join-Path $ComfyHome 'ComfyUI\output'
$ComfyPort  = 8188
$ComfyUrl   = "http://127.0.0.1:$ComfyPort"
$ComfyLog   = Join-Path $LogsDir 'comfy-engine.log'
$ComfyPidFile = Join-Path $SidecarDir 'telamisu-comfy.pid'   # only set when WE spawned it
# Optional SECOND models volume for ComfyUI (COMFY_MODELS_DIR), scanned alongside
# ComfyUI\models when looking for the 2.1 / Z-Image weights. Empty = no extra volume.
$ComfyModelsG = if ([string]::IsNullOrWhiteSpace($env:COMFY_MODELS_DIR)) { '' } else { $env:COMFY_MODELS_DIR.Trim().Trim('"') }
# Cached list of every models folder ComfyUI will actually scan (built once by Get-ComfyModelRoots).
$script:ComfyRoots = $null
# Folders under ComfyUI\custom_nodes that still load when everything else is disabled. Keeping
# this as a variable means the cold-start speed-up never silently costs you a node you added.
# Empty since flux-2-klein left the model list: qwen 2.1 turbo, z-image fp8 and h3-image load only
# CORE nodes (verified against the two graph files: UNETLoader/CLIPLoader/ManualSigmas/SaveImage),
# so importing zero custom-node packs is the fastest honest cold start. Put a folder name back here
# the day a graph needs a custom node - the launcher re-adds --whitelist-custom-nodes by itself.
$ComfyNodeWhitelist = ''
# The API-format workflow the hub patches and posts. Model file names live IN this template,
# not in this script, so re-pointing at a different 2.1 build is a JSON edit, not a code edit.
$QwenTemplate = Join-Path $SidecarDir 'qwen21-t2i-workflow.json'
# One API-format graph per still-image family. A family without a template file yet is
# reported as "not wired" by /imagemodels rather than offered as if it worked.
$ZimageTemplate = Join-Path $SidecarDir 'zimage-t2i-workflow.json'
$Flux2Template  = Join-Path $SidecarDir 'flux2-klein-t2i-workflow.json'

# UI model id -> backend + honest defaults. qwen21_turbo is the new default: ~16 GB of weights
# (6.8 DiT + 8.8 text encoder + 0.6 VAE) against H3-Image's ~46 GB (20 DiT + 25.9 Qwen3-VL-32B
# encoder), so it is both faster and far less pruned. h3image keeps the old CLI path untouched.
# Steps on these graphs are NOT an int: ManualSigmas counts the values, so each model carries the
# sigma ladder it was verified with. Turbo is only correct at cfg 1.0 with euler.
$QwenSigmasTurbo8 = '1.0, 0.978453, 0.95418, 0.926626, 0.89508, 0.845148, 0.704534, 0.414568, 0'
$QwenSigmasTurbo4 = '1.0, 0.8, 0.6, 0.4, 0'
# The plain (non-turbo) 2.1 row was dropped from $ImageModels: it shared the turbo weights but ran
# an unverified 20-step ladder at cfg 3.5, and on this machine that produced dark, muddy images.
# Turbo is the Qwen path; a second entry that only offered a worse result is not worth a row.
# Every model lists the weight files it needs, resolved against BOTH mounted model roots
# (ComfyUI\models under COMFY_HOME, plus an optional COMFY_MODELS_DIR volume, tied together by
# extra_model_paths.yaml). That is what makes /imagemodels able to say "installed" vs
# "missing" instead of guessing, and it is the base for offering a download later.
#   z-image: lumina2 clip type + ModelSamplingAuraFlow shift 3 + cfg 1 + dpmpp_2m_sde/beta -
#     read from a known-good community workflow (Moody Zimage Simple Workflow - V4.json).
#   flux-2-klein (GGUF UNet + qwen_3_8b_fp8mixed + flux2-vae, from
#     image_flux2_klein_image_edit_9b_distilled_examples.json) was DROPPED after a
#     test round on the author's box: the graph submits and a PNG lands, but the images come out wrong and the quality
#     is not good enough to offer. the flux2-klein template json and $Flux2Template stay
#     on disk so a later tuning pass is a JSON edit, not a re-derivation.
$ImageModels = [ordered]@{
    # params = the honest control set the page shows for this model: anything the backend's graph
    # (comfy) or CLI (tela) truly consumes. 'ladder' steps = the server's sigma ladder decides, the
    # slider only picks fast/full. tier/adv = the quant and advanced folds: engine CLI flags a
    # comfy graph cannot receive, so comfy rows say false and the page hides them.
    qwen21_turbo = @{ label = 'Qwen Image 2.1 Turbo'; backend = 'comfy'; steps = 8;  cfg = 1.0;  sampler = 'euler'; sigmas = $QwenSigmasTurbo8; default = $true;  template = $QwenTemplate; verified = $true;  note = 'verified on this GPU: ~3.7s warm, ~17s cold'; params = @{ steps = 'ladder'; cfg = $false; sampler = $false; upscale = $false; tier = $false; adv = $false }; files = @('diffusion_models\qwen_image_2.1_turbo_int8_convrot.safetensors','text_encoders\qwen3vl_8b_int8_convrot.safetensors','vae\qwen_image_2.1_vae_bf16.safetensors') }
    zimage_turbo_fp8  = @{ label = 'Z-Image Turbo (fp8)';  backend = 'comfy'; steps = 8; cfg = 1.0; sampler = 'dpmpp_2m_sde'; scheduler = 'beta'; shift = 3; unet = 'z-image-turbo-fp8-e4m3fn.safetensors'; default = $false; template = $ZimageTemplate; verified = $true; note = 'verified on this GPU: 8 steps, ~29s cold; cfg is baked in, steps above ~9 are wasted'; params = @{ steps = 'ladder'; cfg = $false; sampler = $false; upscale = $false; tier = $false; adv = $false }; files = @('diffusion_models\z-image-turbo-fp8-e4m3fn.safetensors','text_encoders\qwen_3_4b.safetensors','vae\ae.safetensors') }
    # The bf16 twin was dropped: same graph, same 4-step distilled result, twice the weights on disk
    # and in VRAM for no visible gain over the fp8 build. fp8 is the Z-Image row.
    # flux2_klein_q4 removed (see the note above): three rows that render well beat four with a
    # known-bad one. Re-add a row only when the graph itself produces images worth showing.
    h3image      = @{ label = 'H3-Image';             backend = 'tela';  steps = 25; cfg = 4.5;  default = $false; note = 'tela CLI: serve stops and restarts (~18s each way)'; params = @{ steps = 'free'; cfg = $true; sampler = $true; upscale = $true; tier = $true; adv = $true }; files = @() }
}
$DefaultImageModel = 'qwen21_turbo'
# pid of the ComfyUI this hub process launched (0 = we never started one, so :8188 is not ours to kill)
$ComfyOwnedPid = 0
# Cached liveness of :8188, plus the cold start currently in flight ($null = none).
# This exists because the listener serves ONE request at a time: any handler that waits on ComfyUI
# freezes /healthz, /start and /stop with it, and that is exactly what the report
# "engine do not start, seems waiting for comfyui loading the registry things" was.
$ComfyProbe = @{ ts = [datetime]::MinValue; up = $false }
$ComfyProbeTtlSec = 2
$script:ComfyWarm = $null
$ComfyWarmDeadlineSec = 300

function Get-ComfyModelRoots {
    # Every models folder ComfyUI itself will look in, in the order it looks. COMFY_MODELS_DIR is the
    # explicit knob, but a second drive is very often mounted ONLY through ComfyUI's own
    # extra_model_paths.yaml - and then readiness reported "missing weights" for a model that renders
    # perfectly (this box: the whole qwen 2.1 set lives on G: through that file, with no env var set).
    # So readiness reads the same file the engine reads: one base_path per section, weights under
    # <base_path>/models, which is exactly how ComfyUI joins them.
    if ($null -ne $script:ComfyRoots) { return $script:ComfyRoots }
    $roots = @((Join-Path $ComfyHome 'ComfyUI\models'))
    if ($ComfyModelsG) { $roots += $ComfyModelsG }
    $yaml = Join-Path $ComfyHome 'ComfyUI\extra_model_paths.yaml'
    try {
        if (Test-Path -LiteralPath $yaml) {
            foreach ($line in (Get-Content -LiteralPath $yaml -Encoding UTF8)) {
                $t = [string]$line
                if ($t.TrimStart().StartsWith('#')) { continue }
                if ($t -notmatch '^\s*base_path\s*:\s*(.+?)\s*$') { continue }
                $bp = $Matches[1].Trim().Trim('"').Trim("'").Replace('\', '/')
                if ([string]::IsNullOrWhiteSpace($bp)) { continue }
                $roots += ($bp.TrimEnd('/') + '/models')
            }
        }
    } catch { }
    $seen = @{}
    $out = @()
    foreach ($r in $roots) {
        $full = $null
        try { $full = [System.IO.Path]::GetFullPath($r) } catch { continue }
        $key = $full.TrimEnd('\', '/').ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        if (Test-Path -LiteralPath $full) { $out += $full }
    }
    $script:ComfyRoots = $out
    return $out
}

function Resolve-ComfyModelFile {
    # A weight is "installed" if ANY root ComfyUI scans has it (COMFY_HOME's tree, the optional
    # COMFY_MODELS_DIR volume, and every base_path in extra_model_paths.yaml). Else $null.
    param([string]$Rel)
    foreach ($root in (Get-ComfyModelRoots)) {
        $p = Join-Path $root $Rel
        try { if (Test-Path -LiteralPath $p) { return $p } } catch { }
    }
    return $null
}

function Invoke-ComfyJson {
    # Small JSON client for the ComfyUI HTTP API. Never throws to the caller: returns
    # @{ ok; status; data; error } so a dead engine reads as a clean failure, not a stack trace.
    param([string]$Path, [string]$Method = 'GET', $Body = $null, [int]$TimeoutSec = 20)
    $res = @{ ok = $false; status = 0; data = $null; error = $null }
    try {
        $p = @{ Uri = ($ComfyUrl + $Path); Method = $Method; UseBasicParsing = $true; TimeoutSec = $TimeoutSec }
        if ($null -ne $Body) {
            $json = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 30 -Compress }
            # Bytes, never the string. Windows PowerShell 5.1 encodes a STRING -Body in the ANSI
            # codepage, so every character above U+007F in a prompt reaches ComfyUI as one high
            # byte or a '?': a middot became 0xb7 and aiohttp answered 500 "UnicodeDecodeError:
            # 'utf-8' codec can't decode byte 0xb7" before the graph was ever validated, which is
            # the whole of "the image model failed to load" on a prompt written in Russian. Handing
            # over the bytes we made is the one form both PowerShell versions send unchanged.
            $p.Body = [System.Text.Encoding]::UTF8.GetBytes($json)
            $p.ContentType = 'application/json; charset=utf-8'
        }
        $r = Invoke-WebRequest @p
        $res.status = [int]$r.StatusCode
        $res.ok = ($res.status -ge 200 -and $res.status -lt 300)
        $txt = [string]$r.Content
        if ($txt) { try { $res.data = $txt | ConvertFrom-Json } catch { $res.data = $txt } }
        if (-not $res.ok) { $res.error = "HTTP $($res.status)" }
    } catch {
        $res.error = $_.Exception.Message
        # PowerShell hides the response body in ErrorDetails; for /prompt validation errors that
        # body IS the diagnosis (which node, which input), so it has to reach the caller.
        try { if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $res.error = ($res.error + ' | ' + $_.ErrorDetails.Message) } } catch { }
        try { if ($_.Exception.Response) { $res.status = [int]$_.Exception.Response.StatusCode } } catch { }
    }
    return $res
}

function Get-ComfyPids {
    # python.exe processes belonging to the C: ComfyUI core (matched on command line), so an
    # unrelated python the user started for something else is never touched.
    $out = @()
    try {
        Get-CimInstance Win32_Process -Filter "Name='python.exe'" -ErrorAction SilentlyContinue | ForEach-Object {
            $cl = [string]$_.CommandLine
            if ($cl -match 'main\.py' -and $cl -match [regex]::Escape($ComfyHome)) { $out += [int]$_.ProcessId }
        }
    } catch { }
    return $out
}

function Test-ComfyPortOpen {
    # Raw connect attempt with a hard 250 ms budget - the cheap half of the probe. While ComfyUI is
    # still importing its node packs nothing listens on :8188, and a TcpClient gives up in about a
    # millisecond where Invoke-WebRequest needs ~2 s to produce "Unable to connect".
    $c = $null
    try {
        $c = New-Object System.Net.Sockets.TcpClient
        $ar = $c.BeginConnect('127.0.0.1', $ComfyPort, $null, $null)
        if ($ar.AsyncWaitHandle.WaitOne(250, $true) -and $c.Connected) { [void]$c.EndConnect($ar); return $true }
        return $false
    } catch { return $false } finally { if ($null -ne $c) { try { $c.Close() } catch { } } }
}

function Clear-ComfyProbeCache {
    # A start or a kill changes the truth right now - the cache must not answer from before it.
    $script:ComfyProbe = @{ ts = [datetime]::MinValue; up = $false }
}

function Test-ComfyAlive {
    # True only when something on :8188 actually answers ComfyUI's API. A bare open port is not
    # enough: the user runs other ComfyUIs, so we attach to whatever is healthy and prove it.
    #
    # The answer is cached for $ComfyProbeTtlSec on purpose. This probe sits on the page's hot paths
    # (/imagemodels runs on every page load, and the pre-request pump runs before every request), so
    # an uncached probe made the hub spend ~2 s of every request talking to a cold engine.
    param([switch]$Force)
    $now = Get-Date
    if (-not $Force -and ($now - $script:ComfyProbe.ts).TotalSeconds -lt $script:ComfyProbeTtlSec) {
        return $script:ComfyProbe.up
    }
    $up = $false
    if (Test-ComfyPortOpen) {
        $r = Invoke-ComfyJson -Path '/system_stats' -TimeoutSec 3
        $up = ($r.ok -and $null -ne $r.data)
    }
    $script:ComfyProbe = @{ ts = $now; up = $up }
    return $up
}

function Get-ComfyMissingError {
    # Not just a path: on a machine that never had ComfyUI the page's image mode used to die
    # with this line alone, which is a technical person's message for a non-technical problem.
    # Say what to do about it, in the words the page will show.
    return ("ComfyUI is not installed on this PC, and the still-image buttons need it (the video buttons do not). " +
        "Install ComfyUI portable, or point COMFY_HOME (or a comfy-home.txt next to tela-home.txt) at where it lives, " +
        "then press Generate again - docs\INSTALL.md section 10 walks through it. " +
        "(looked for python_embeded\python.exe or python\python.exe, and ComfyUI\main.py, under $ComfyHome)")
}

function Start-ComfyEngineAsync {
    # Attach-or-spawn WITHOUT waiting. The previous Start-ComfyEngine polled /system_stats inside
    # the request for up to 150 s; on this single-threaded listener nothing else could be answered
    # during that window - no /healthz, no /start, no /stop - so pressing "Start engine" looked
    # broken. Callers now get ok (already up) or warming (cold start running), never a wait.
    $r = @{ ok = $false; adopted = $false; warming = $false; pid = 0; stage = ''; error = $null }
    if (Test-ComfyAlive) {
        $r.ok = $true; $r.adopted = $true
        $mine = Get-ComfyPids
        if ($mine.Count -gt 0) { $r.pid = $mine[0] }
        Write-HubLog "comfy: attached to an existing ComfyUI on :$ComfyPort (pid=$($r.pid)) - not starting another"
        return $r
    }
    if ($null -ne $script:ComfyWarm) {
        # a cold start is already in flight (this request or an earlier render): never stack a
        # second ComfyUI on :8188, just report where that one is
        $r.warming = $true
        $r.pid = [int]$script:ComfyWarm.pid
        $r.stage = [string]$script:ComfyWarm.stage
        return $r
    }
    $pre = @(Get-ComfyPids)
    if ($pre.Count -gt 0) {
        # A ComfyUI is running that we can see but cannot yet reach (its HTTP server binds late, or
        # it belongs to another launcher). Tracking its pid beats spawning a second instance that
        # would fail on :8188 and double the VRAM bill. It is only adopted, never owned.
        $script:ComfyWarm = @{ proc = $null; pid = [int]$pre[0]; started = (Get-Date); stage = 'ComfyUI is starting (python + core node imports)' }
        Write-HubLog "comfy: found a ComfyUI process (pid=$($pre[0])) that has not opened :$ComfyPort yet - waiting for it instead of launching another"
        $r.warming = $true; $r.pid = [int]$pre[0]; $r.stage = [string]$script:ComfyWarm.stage
        return $r
    }
    if (-not (Test-Path -LiteralPath $ComfyPy) -or -not (Test-Path -LiteralPath $ComfyMain)) {
        $r.error = Get-ComfyMissingError
        return $r
    }
    # The env vars are not cosmetic: a bare `python main.py` on this box reaches "To see the GUI"
    # and then dies with a Windows access violation. These are the ones run_nvidia_gpu.bat sets,
    # and they go on the process (not inside the cmd line, where the nested quotes break cmd).
    #
    # --disable-all-custom-nodes is the cold-start fix, not a simplification. This ComfyUI install
    # carries ~130 custom node packs, and importing all of them is what made the first start take
    # ~15 minutes with nothing on screen. It also removes ComfyUI-Manager, whose startup
    # "FETCH ComfyRegistry Data: n/234" page-fetch was the only thing the log showed while frozen.
    # The hub's own graphs lose nothing: TextEncodeQwenImage21, QwenImage21Cache, UNETLoader,
    # CLIPLoader, ManualSigmas and SaveImage are all core nodes. $ComfyNodeWhitelist re-enables
    # named packs (currently none) if a future graph needs one.
    $nodeFlags = ''
    if ($ComfyNodeWhitelist -and $ComfyNodeWhitelist.Trim().Length -gt 0) {
        $nodeFlags = ' --whitelist-custom-nodes ' + $ComfyNodeWhitelist.Trim()
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $psi.Arguments = ('/c ""{0}" "{1}" --port {2} --listen 127.0.0.1 --disable-auto-launch --disable-all-custom-nodes{4} --disable-product-tips 1>"{3}" 2>&1"' -f `
        $ComfyPy, $ComfyMain, $ComfyPort, $ComfyLog, $nodeFlags)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $ComfyHome
    $psi.EnvironmentVariables['TORCH_CUDA_ARCH_LIST'] = '12.0'
    $psi.EnvironmentVariables['PYTORCH_CUDA_ALLOC_CONF'] = 'expandable_segments:True'
    $psi.EnvironmentVariables['TRANSFORMERS_NO_TF'] = '1'
    $psi.EnvironmentVariables['TRANSFORMERS_NO_FLAX'] = '1'
    $psi.EnvironmentVariables['TORCHAUDIO_USE_BACKEND_DISPATCHER'] = '0'
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
        Set-Content -LiteralPath $ComfyPidFile -Value ([string]$p.Id) -Encoding ASCII -Force
        # ownership is THIS PROCESS's knowledge, not the pid file's: a file left behind by an older
        # sidecar would otherwise make us kill a ComfyUI the user started by hand.
        $script:ComfyOwnedPid = [int]$p.Id
    } catch { $r.error = ('could not launch ComfyUI: ' + $_.Exception.Message); return $r }
    $script:ComfyWarm = @{ proc = $p; pid = [int]$p.Id; started = (Get-Date); stage = 'ComfyUI is starting (python + core node imports)' }
    Clear-ComfyProbeCache
    Write-HubLog "comfy: cold start launched (pid=$($p.Id)) - the render waits in the queue while the hub keeps answering"
    $r.warming = $true; $r.pid = [int]$p.Id; $r.stage = [string]$script:ComfyWarm.stage
    return $r
}

function Update-ComfyWarm {
    # Advances a cold start by one cheap step, from the pre-request pump. Never sleeps, never
    # throws: 'starting' means keep waiting, 'up' means submit the queued prompt now, and 'failed'
    # says so out loud instead of hanging the render.
    $w = $script:ComfyWarm
    if ($null -eq $w) {
        # No warm-up of ours is in flight. That is the normal shape for an engine the hub ADOPTED or
        # one the person started by hand: it answers already, and the hub never set $ComfyWarm, so
        # answering here is what lets the queued prompt go in on the next tick. 'none' is now
        # reserved for the one thing it should mean - the engine really went away. A second Generate
        # against an already-running ComfyUI used to fail here with "ComfyUI was stopped while this
        # render waited in the queue", which was true of nothing and logged nothing.
        if (Test-ComfyAlive) { return @{ state = 'up'; waited_s = 0; error = $null } }
        return @{ state = 'none'; waited_s = 0; error = $null }
    }
    $waited = [math]::Round(((Get-Date) - $w.started).TotalSeconds, 1)
    if (Test-ComfyAlive) {
        Write-HubLog "comfy: engine up on :$ComfyPort pid=$($w.pid) after $waited s of warm-up"
        $script:ComfyWarm = $null
        return @{ state = 'up'; waited_s = $waited; error = $null }
    }
    $gone = $false
    try { $gone = [bool]$w.proc.HasExited } catch { $gone = $false }
    if ($gone) {
        $code = ''
        try { $code = [string]$w.proc.ExitCode } catch { }
        $script:ComfyWarm = $null
        Clear-ComfyProbeCache
        return @{ state = 'failed'; waited_s = $waited; error = "ComfyUI exited during startup (code $code) - the tail of $ComfyLog says why" }
    }
    if ($waited -gt $ComfyWarmDeadlineSec) {
        # Honest stop. The process may still come up later (and the next render will adopt it), but
        # the hub stops pretending: an endless 'starting' is the failure mode being fixed.
        $script:ComfyWarm = $null
        return @{ state = 'failed'; waited_s = $waited; error = ("ComfyUI did not answer on :$ComfyPort within $ComfyWarmDeadlineSec s (pid=$($w.pid) still starting) - check the tail of $ComfyLog for what it is importing") }
    }
    return @{ state = 'starting'; waited_s = $waited; error = $null }
}

function Stop-ComfyEngine {
    # Only kills a ComfyUI THIS hub process spawned. An adopted one is left alone (it may be the
    # user's own install started by hand) unless -TakeAdopted is passed explicitly.
    param([switch]$TakeAdopted)
    $killed = @()
    $ours = @()
    if ($script:ComfyOwnedPid -gt 0) {
        # the recorded pid is the cmd.exe wrapper, so also take the python child that really owns
        # :8188 - that is the one holding the GPU
        $ours += [int]$script:ComfyOwnedPid
        $ours += (Get-ComfyPids)
    }
    if ($TakeAdopted) {
        # explicit shutdown (the stop .bat): whatever answers on :8188 goes
        if ($script:ComfyOwnedPid -gt 0) { $ours += [int]$script:ComfyOwnedPid }
        $ours += (Get-ComfyPids)
    }
    foreach ($procId in ($ours | Select-Object -Unique)) {
        if ($procId -le 0) { continue }
        try { Stop-Process -Id $procId -Force -ErrorAction Stop; $killed += $procId } catch { }
    }
    if (Test-Path -LiteralPath $ComfyPidFile) { Remove-Item -LiteralPath $ComfyPidFile -Force -ErrorAction SilentlyContinue }
    $script:ComfyOwnedPid = 0
    $script:ComfyWarm = $null
    Clear-ComfyProbeCache
    return $killed
}

function ConvertTo-AsciiJson {
    # Last line of defence for a prompt in any language: rewrite every character above U+007F in a
    # finished JSON document as a \uXXXX escape. That is legal JSON anywhere inside a string, and
    # Python's decoder puts the character back, so the graph body the hub posts is 7-bit clean no
    # matter which encoding the HTTP client happened to choose. Escaping one UTF-16 code unit at a
    # time is deliberate: an astral character (emoji) is two units, and a decoder reassembles the
    # high half followed by the low half.
    param([string]$Json)
    if ([string]::IsNullOrEmpty($Json)) { return $Json }
    return [regex]::Replace($Json, '[^\x00-\x7F]', { param($m) '\u' + ([int][char]$m.Value).ToString('x4') })
}

function Get-QwenWorkflow {
    # Patches the saved API-format workflow (qwen21-t2i-workflow.json). The template marks its own
    # holes with {{TOKENS}}, so this never needs to know node ids or class names.
    # Two things the live render taught us and this must respect:
    #   * numeric slots are quoted in the file, and ComfyUI wants real JSON numbers there, so a
    #     numeric token replaces the WHOLE quoted value ("{{WIDTH}}" -> 1024), not just the word.
    #   * the template carries _comment keys; those are not nodes, so they are stripped before POST.
    param([string]$Prompt, [long]$Seed, [int]$Width, [int]$Height, [double]$Cfg, [string]$Sigmas,
          [string]$Sampler, [string]$FilePrefix, [string]$Negative = '', [string]$TemplatePath = '',
          [int]$Steps = 0, [string]$Scheduler = '', [double]$Shift = 3.0, [string]$Unet = '')
    # The graph is chosen per model row, not hardcoded to one family. A z-image graph reads
    # {{STEPS}}/{{SCHEDULER}}/{{SHIFT}} instead of a sigma ladder; the hole-marking contract is the
    # same, so nothing here needs to know node ids.
    if ([string]::IsNullOrWhiteSpace($TemplatePath)) { $TemplatePath = $QwenTemplate }
    if (-not (Test-Path -LiteralPath $TemplatePath)) { return @{ ok = $false; error = "workflow template missing: $TemplatePath" } }
    $txt = $null
    try { $txt = Get-Content -LiteralPath $TemplatePath -Raw -Encoding UTF8 } catch { return @{ ok = $false; error = ('template unreadable: ' + $_.Exception.Message) } }
    try {
        $obj = $txt | ConvertFrom-Json
        foreach ($p in @($obj.PSObject.Properties | Where-Object { $_.Name -like '_*' })) { $obj.PSObject.Properties.Remove($p.Name) }
        $txt = $obj | ConvertTo-Json -Depth 30 -Compress
    } catch { return @{ ok = $false; error = ('template is not valid JSON: ' + $_.Exception.Message) } }
    $ci = [System.Globalization.CultureInfo]::InvariantCulture
    $esc = { param($s) $s.Replace('\', '\\').Replace('"', '\"').Replace("`r", '\n').Replace("`n", '\n') }
    # quoted string slots
    $str = [ordered]@{
        '{{PROMPT}}' = (& $esc $Prompt); '{{NEGATIVE_PROMPT}}' = (& $esc $Negative)
        '{{SIGMAS}}' = (& $esc $Sigmas); '{{SAMPLER}}' = (& $esc $Sampler)
        '{{FILENAME_PREFIX}}' = (& $esc $FilePrefix)
        '{{SCHEDULER}}' = (& $esc $Scheduler)
        '{{UNET}}' = (& $esc $Unet)
    }
    foreach ($k in $str.Keys) { $txt = $txt.Replace($k, [string]$str[$k]) }
    # numeric slots: drop the quotes the template carries so the widget gets a number
    $num = [ordered]@{
        '{{WIDTH}}' = [string]$Width; '{{HEIGHT}}' = [string]$Height
        '{{SEED}}' = [string]$Seed; '{{CFG}}' = $Cfg.ToString($ci)
        '{{STEPS}}' = [string]$Steps; '{{SHIFT}}' = $Shift.ToString($ci)
    }
    foreach ($k in $num.Keys) {
        $txt = $txt.Replace('"' + $k + '"', [string]$num[$k])
        $txt = $txt.Replace($k, [string]$num[$k])
    }
    if ($txt -match '\{\{[A-Z_]+\}\}') { return @{ ok = $false; error = ('workflow template has unfilled holes: ' + $Matches[0]) } }
    return @{ ok = $true; json = $txt }
}

function Start-QwenRender {
    # Submits a 2.1 job to ComfyUI. Shares $script:ImgJob with the tela CLI path so the page's
    # existing /image/status + Stop render polling works for both engines unchanged.
    param([string]$Prompt, [long]$Seed, [int]$Width, [int]$Height, [double]$Cfg, [string]$Sigmas,
          [string]$Sampler, [string]$OutName, [string]$Dest, [string]$PreProfile, [string]$ModelId,
          [string]$TemplatePath = '', [int]$Steps = 0, [string]$Scheduler = '', [double]$Shift = 3.0,
          [string]$Unet = '')
    $filePrefix = [System.IO.Path]::GetFileNameWithoutExtension($OutName) + '_c'
    $wf = Get-QwenWorkflow -Prompt $Prompt -Seed $Seed -Width $Width -Height $Height -Cfg $Cfg `
            -Sigmas $Sigmas -Sampler $Sampler -FilePrefix $filePrefix -TemplatePath $TemplatePath `
            -Steps $Steps -Scheduler $Scheduler -Shift $Shift -Unet $Unet
    if (-not $wf.ok) { return @{ ok = $false; error = $wf.error } }
    # /prompt takes an ENVELOPE: {"prompt": {node map}}. Posting the bare map gets a 200-ish reply
    # and a KeyError inside ComfyUI's on_prompt hooks, so the job would never even queue.
    $envelope = $null
    try { $envelope = @{ prompt = ($wf.json | ConvertFrom-Json) } | ConvertTo-Json -Depth 40 -Compress }
    catch { return @{ ok = $false; error = ('could not build the /prompt envelope: ' + $_.Exception.Message) } }
    $envelope = ConvertTo-AsciiJson $envelope
    $sub = Invoke-ComfyJson -Path '/prompt' -Method POST -Body $envelope -TimeoutSec 30
    if (-not $sub.ok -or $null -eq $sub.data -or -not $sub.data.prompt_id) {
        $detail = $null
        if ($null -ne $sub.data) {
            if ($null -ne $sub.data.error) { try { $detail = ($sub.data.error | ConvertTo-Json -Depth 12 -Compress) } catch { } }
            if ($null -ne $sub.data.node_errors) { try { $detail = ($sub.data.node_errors | ConvertTo-Json -Depth 12 -Compress) } catch { } }
        }
        if (-not $detail) { $detail = $sub.error }
        return @{ ok = $false; error = ("ComfyUI rejected the workflow ($($sub.status)): $detail") }
    }
    $script:ImgJob = @{
        state = 'running'; kind = 'image'; backend = 'comfy'; model = $ModelId
        proc = $null; pid = 0; prompt_id = [string]$sub.data.prompt_id
        started = Get-Date; finished = $null; exit = $null
        outName = $OutName; dest = $Dest; error = $null
        preProfile = $PreProfile; restartTried = $false; cancelled = $false
        stage = 'rendering on ComfyUI'
    }
    return @{ ok = $true; prompt_id = [string]$sub.data.prompt_id }
}

function Pump-ComfyJob {
    # Settles a submitted 2.1 job: ComfyUI reports completion in /history/<prompt_id>, and the
    # PNG lands under its own output dir, so we copy it into $OutputDir (bare file copy,
    # no HTTP) to keep HISTORY / Compare / the viewer bar working exactly as before.
    $j = $script:ImgJob
    if ($j.cancelled) {
        $j.state = 'failed'; $j.finished = Get-Date
        $j.error = 'cancelled with /image/cancel'
        $script:OutCache = @{ ts = [datetime]::MinValue; list = $script:OutCache.list }
        return
    }
    if ($j.ContainsKey('submit')) {
        # Accepted while ComfyUI was cold. Nothing has been submitted yet and nothing here sleeps:
        # one cached liveness check per pump tick, and the prompt goes in on the tick where the
        # engine starts answering. That is what keeps /healthz and /start responding for the whole
        # cold start instead of freezing the single-threaded listener for minutes.
        $w = Update-ComfyWarm
        if ($w.state -eq 'none') {
            $j.Remove('submit')
            $j.state = 'failed'; $j.finished = Get-Date
            $j.error = "nothing is answering on :$ComfyPort any more - start ComfyUI and press Generate again"
            Write-HubLog "comfy: queued render given up - ComfyUI stopped answering on :$ComfyPort while the prompt waited"
            return
        }
        if ($w.state -eq 'failed') {
            $j.Remove('submit')
            $j.state = 'failed'; $j.finished = Get-Date; $j.error = $w.error
            Write-HubLog ("comfy: queued render failed during warm-up: " + $w.error)
            return
        }
        if ($w.state -eq 'up') {
            $s = $j.submit
            $sub = Start-QwenRender -Prompt $s.Prompt -Seed $s.Seed -Width $s.Width -Height $s.Height `
                    -Cfg $s.Cfg -Sigmas $s.Sigmas -Sampler $s.Sampler -OutName $s.OutName -Dest $s.Dest `
                    -PreProfile $s.PreProfile -ModelId $s.ModelId -TemplatePath $s.TemplatePath `
                    -Steps $s.Steps -Scheduler $s.Scheduler -Shift $s.Shift -Unet $s.Unet
            if (-not $sub.ok) {
                $j.Remove('submit')
                $j.state = 'failed'; $j.finished = Get-Date; $j.error = $sub.error
                Write-HubLog ("comfy: submit after warm-up failed: $($sub.error)")
                return
            }
            # Start-QwenRender installed the real running job record, so this tick stops here.
            $why = 'after ' + [int]$w.waited_s + ' s of engine warm-up'
            if ([int]$w.waited_s -le 0) { $why = 'against a ComfyUI that was already running' }
            Write-HubLog ("comfy: queued render submitted ($($sub.prompt_id)) " + $why)
            return
        }
        $j.stage = ('waiting for ComfyUI to start - ' + [int]$w.waited_s + ' s so far (a cold engine imports python + the node registry first)')
        return
    }
    $hist = Invoke-ComfyJson -Path ('/history/' + $j.prompt_id) -TimeoutSec 15
    if (-not $hist.ok -or $null -eq $hist.data) { return }        # engine not done answering yet
    $entry = $null
    try { $entry = $hist.data.($j.prompt_id) } catch { $entry = $null }
    if ($null -eq $entry) {
        # not in history yet. A /queue item is an ARRAY whose FIRST element is the prompt id string,
        # so compare $pair[0] itself (reading .id off it is null and made every job look dropped).
        $q = Invoke-ComfyJson -Path '/queue' -TimeoutSec 10
        $stillQueued = $false
        if ($q.ok -and $null -ne $q.data) {
            foreach ($pair in (@($q.data.running) + @($q.data.pending))) {
                try { if ([string]$pair[0] -eq [string]$j.prompt_id) { $stillQueued = $true } } catch { }
            }
        }
        # ComfyUI also takes a moment to register a fresh prompt, and /history is empty until the
        # node graph even starts validating; treat a very young job as queued rather than lost.
        # 20s was too tight: a cold Flux-2 load (GGUF UNet + 8 GB Qwen3 encoder) sits in the queue
        # with no history entry for ~50s, and the job was being called dropped while it ran fine.
        if (-not $stillQueued -and ((Get-Date) - $j.started).TotalSeconds -lt 90) { $stillQueued = $true }
        if ($stillQueued) { return }
        $j.state = 'failed'; $j.finished = Get-Date
        $j.error = 'ComfyUI dropped the job without writing history - see the ComfyUI console log'
        return
    }
    $img = $null
    try {
        if ($null -ne $entry.outputs) {
            foreach ($nid in $entry.outputs.PSObject.Properties.Name) {
                $o = $entry.outputs.$nid
                if ($null -ne $o.images) {
                    $pick = @($o.images | Where-Object { $_.typename -ne 'hidden' })
                    if ($pick.Count -gt 0) { $img = $pick[-1]; break }
                }
            }
        }
    } catch { }
    if ($null -eq $img) {
        $j.state = 'failed'; $j.finished = Get-Date
        $j.error = 'ComfyUI reported the job finished but produced no image - see the ComfyUI console log'
        return
    }
    # a root-level SaveImage comes back with subfolder = "", and Join-Path rejects an empty -Path
    $sub = [string]$img.subfolder
    $rel = if ([string]::IsNullOrWhiteSpace($sub)) { [string]$img.filename } else { (Join-Path $sub ([string]$img.filename)) }
    $src = [System.IO.Path]::GetFullPath((Join-Path $ComfyOut $rel))
    if (-not (Test-Path -LiteralPath $src)) {
        $j.state = 'failed'; $j.finished = Get-Date
        $j.error = "ComfyUI wrote $($img.filename) but it is not under $ComfyOut"
        return
    }
    try {
        Copy-Item -LiteralPath $src -Destination $j.dest -Force
        $j.state = 'done'; $j.finished = Get-Date
        $bytes = [int64](Get-Item -LiteralPath $j.dest).Length
        Write-HubLog ("render done (qwen 2.1 via ComfyUI): $($j.outName) ($bytes bytes) from $src")
    } catch {
        $j.state = 'failed'; $j.finished = Get-Date
        $j.error = ('could not copy the rendered PNG into tela\output: ' + $_.Exception.Message)
    }
    $script:OutCache = @{ ts = [datetime]::MinValue; list = $script:OutCache.list }
}

function Release-EngineForStills {
    # The resident tela video stack and a 16 GB Qwen load do not coexist in 32 GB, so a still
    # gives the GPU up first. Returns the profile to restore later ('' when nothing was running).
    $engPid = Get-EnginePid
    if ($null -eq $engPid) { return '' }
    $pre = $script:Profile
    if ($script:ProfileNames -notcontains $pre) { $pre = $DefaultProfile }
    Write-HubLog "qwen still: stopping serve (pid $engPid) so ComfyUI can use the GPU; profile '$pre' restarts automatically after"
    [void](Stop-EngineAll)
    [void](Wait-GpuRelease)
    return $pre
}

function Restore-EngineAfterStills {
    param([string]$PreProfile)
    if ($script:ProfileNames -notcontains $PreProfile) { return }
    if ($null -eq (Get-EnginePid)) {
        # A finished ComfyUI render does not hand the card back on its own: POST /free with
        # unload_models took this machine from 30.4 GB used to 17.8 GB and no further, while serve
        # preflights at ~28 GB free ("GPU 0 out of memory: 1.7 / 31.8 GiB") and exits. That is the
        # second half of "engine do not start": the still finished, serve was restarted, and died in
        # preflight because the ComfyUI this hub started for the render still owned the GPU. So ours
        # goes first. A ComfyUI the user launched by hand is never touched - Stop-ComfyEngine only
        # kills what this process spawned - and serve then reports the real contention itself.
        if ($script:ComfyOwnedPid -gt 0 -and (Test-ComfyAlive)) {
            $gone = @(Stop-ComfyEngine)
            Write-HubLog ('qwen still: stopping the ComfyUI we started (pid ' + ($gone -join ',') + ') - it keeps its weights on the GPU and serve needs the whole card')
            [void](Wait-GpuRelease)
        }
        $r = Start-EngineProcess -ProfileName $PreProfile
        if ($r.ok) { Write-HubLog ("qwen still: serve restarted profile=$PreProfile pid=$($r.pid)") }
        else { Write-HubLog ("qwen still: serve restart FAILED: $($r.error)") }
    }
}

# ------------------------------------------------------------------ mutable state
$script:Stopping     = $false
$script:Profile      = 'none'          # last successfully started profile
$script:StartedAt    = $null           # ISO8601 of that start
$script:LogOffsets   = @{}             # path -> byte offset already consumed
$script:LogSig       = @{}             # path -> creation timestamp (ticks) of that log file
$script:LogNext      = 0               # next absolute line index in the merged log stream
$script:Doctor       = @{ ts = [datetime]::MinValue; raw = $null; obj = $null; err = $null }
$script:OutCache     = @{ ts = [datetime]::MinValue; list = @() }
$script:AbortLast    = [datetime]::MinValue  # last "browser hung up mid-stream" log line
$script:AbortCount   = 0                     # how many it is collapsing into that one line

# H3-Image stills: tela serve 0.5.20 has no image endpoint and the image DiT (21 GB) cannot
# live on the GPU next to the resident video stack, so POST /image/render stops serve, spawns
# `tela render --frames 1 -o out.png` via the CLI, and restarts serve when the render settles.
$script:ImgJob = @{
    state        = 'idle'   # idle | running | done | failed
    kind         = 'image'  # image (still render) | upscale (relayvsr/seedvr2 pass)
    proc         = $null    # System.Diagnostics process handle while running
    pid          = 0
    started      = $null    # [datetime]
    finished     = $null    # [datetime]
    exit         = $null
    outName      = $null    # file name in $OutputDir (img_*.png)
    dest         = $null
    error        = $null
    preProfile   = $null    # serve profile to auto-restart afterwards ($null = serve was down)
    restartTried = $false
    cancelled    = $false
}
$script:OutExtMime   = @{
    '.mp4'  = 'video/mp4';  '.png'  = 'image/png'; '.jpg'  = 'image/jpeg'
    '.jpeg' = 'image/jpeg'; '.webp' = 'image/webp'; '.json' = 'application/json'
}
# Upscale studio: what may be fed in / streamed back. Tela itself only reads .mp4 and .png, so
# everything else here goes through ffmpeg first. Kept separate from $OutExtMime so the original
# output-listing behaviour stays exactly as it was.
$script:UpVideoExt = @('.mp4','.mov','.mkv','.webm','.avi','.m4v','.wmv','.flv','.ts','.mts')
$script:UpImageExt = @('.png','.jpg','.jpeg','.webp','.bmp','.tif','.tiff','.gif')
$script:MediaMime  = @{
    '.mp4'  = 'video/mp4';  '.m4v'  = 'video/mp4';  '.mov'  = 'video/quicktime'
    '.mkv'  = 'video/x-matroska'; '.webm' = 'video/webm'; '.avi' = 'video/x-msvideo'
    '.wmv'  = 'video/x-ms-wmv'; '.flv' = 'video/x-flv';  '.ts' = 'video/mp2t'
    '.mts'  = 'video/mp2t';  '.gif'  = 'image/gif'
    '.png'  = 'image/png';  '.jpg'  = 'image/jpeg'; '.jpeg' = 'image/jpeg'
    '.webp' = 'image/webp'; '.bmp'  = 'image/bmp';  '.tif'  = 'image/tiff'; '.tiff' = 'image/tiff'
}
# The upscaler catalogue. `id` is what `tela render --upscaler <id>` resolves; the weights are
# looked up on disk at request time so the page can grey out what is not installed yet.
$script:UpEngines = @(
    [ordered]@{
        id = 'relayvsr'; label = 'RelayVSR x2'
        blurb = 'fast - 1-step keyframe restorer'
        ckpt = 'relayvsr_x2_lightx2v_int8_convrot.safetensors'
        vae  = 'relayvsr_flash_vae_x2_fp32.safetensors'
        scales = @('x2')
        knobs  = @('detail','interval','seed','vram')
        note = 'Runs at x2 from the light x2v checkpoint. detail = how much new texture to invent (0..1), interval = keyframe stride in frames (bigger = faster, less temporal glue). Cheapest option: roughly 3 s per 73-frame 1080p clip in 3 GB of VRAM.'
    }
    [ordered]@{
        id = 'relayvsr-x4'; label = 'RelayVSR x4'
        blurb = 'fast - 4x from a small source'
        ckpt = 'relayvsr_x4_int8_convrot.safetensors'
        vae  = 'relayvsr_flash_vae_x2_fp32.safetensors'
        scales = @('x4')
        knobs  = @('detail','interval','seed','vram')
        note = 'Needs relayvsr_x4_int8_convrot.safetensors in models\diffusion_models (not installed on this box yet).'
    }
    [ordered]@{
        id = 'seedvr2'; label = 'SeedVR2 3B (int8)'
        blurb = 'quality - diffusion restorer'
        ckpt = 'seedvr2_3b_int8_convrot.safetensors'
        vae  = 'seedvr2_ema_vae_fp16.safetensors'
        scales = @('x1','x2','x4')
        knobs  = @('colorfix','batch','overlap','tile','tileoverlap','noise','seed','vram')
        note = 'Full diffusion restorer: x1 = clean/detail pass with no resize, x2/x4 = upscale. Slower than RelayVSR but far more detail. tile / tile-overlap trade seams for VRAM, batch = frames per window (must be 4k+1).'
    }
    [ordered]@{
        id = 'seedvr2-7b'; label = 'SeedVR2 7B (sharp)'
        blurb = 'quality - biggest weights'
        ckpt = 'seedvr2_7b_sharp_fp16.safetensors'
        vae  = 'seedvr2_ema_vae_fp16.safetensors'
        scales = @('x1','x2','x4')
        knobs  = @('colorfix','batch','overlap','tile','tileoverlap','noise','seed','vram')
        note = 'Needs seedvr2_7b_sharp_fp16.safetensors (~14 GB) in models\diffusion_models (not installed on this box yet).'
    }
)
$script:KvRx     = [regex]'([A-Za-z_][A-Za-z0-9_]*)=("(?:[^"\\]|\\.)*"|[^\s]+)'
$script:AnsiRx   = [regex]('\u001b\[[0-9;:<>?]*[ -/]*[@-~]|\u001b\][^\u0007]*\u0007|\u001b[()][A-Za-z0-9]')
$script:StampRx1 = [regex]'^\[?(\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:[.,]\d+)?(?:Z|[+-]\d{2}:?\d{2})?)\]?'
$script:StampRx2 = [regex]'^(\d{2}:\d{2}:\d{2}(?:[.,]\d+)?)\s'

foreach ($d in @($LogsDir, $SpillDir, $OutputDir, $WebuiDir, $UploadDir)) {
    if (-not (Test-Path -LiteralPath $d)) {
        try { New-Item -ItemType Directory -Path $d -Force | Out-Null } catch { }
    }
}

# ------------------------------------------------------------------ small helpers
function Write-HubLog {
    param([string]$Message)
    try {
        Add-Content -LiteralPath $HubLog -Value ('{0}  {1}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8
    } catch { }
}

function Strip-Ansi {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    $t = $script:AnsiRx.Replace($Text, '')
    return ($t -replace "`r", '')
}

function Get-NumProp {
    # Navigates "host.ram_total_mb" on a ConvertFrom-Json object; returns $Default when absent.
    param($Root, [string]$Path, $Default = $null)
    $cur = $Root
    if ($null -eq $cur) { return $Default }
    foreach ($part in $Path.Split('.')) {
        if ($cur -is [System.Collections.IDictionary]) {
            if (-not $cur.Contains($part)) { return $Default }
            $cur = $cur[$part]
        } else {
            $prop = $cur.PSObject.Properties[$part]
            if ($null -eq $prop) { return $Default }
            $cur = $prop.Value
        }
        if ($null -eq $cur) { return $Default }
    }
    return $cur
}

function Send-Body {
    param($Ctx, [byte[]]$Bytes, [string]$ContentType, [int]$Status)
    $res = $Ctx.Response
    $res.StatusCode = $Status
    if ($null -ne $ContentType) { $res.ContentType = $ContentType }
    if ($null -ne $Bytes) {
        $res.ContentLength64 = $Bytes.LongLength
        # http.sys rejects an entity body on HEAD: send the headers only.
        if ($Bytes.LongLength -gt 0 -and $Ctx.Request.HttpMethod -ne 'HEAD') {
            $res.OutputStream.Write($Bytes, 0, $Bytes.Length)
        }
    } else {
        $res.ContentLength64 = 0
    }
}

function Send-Text {
    param($Ctx, [string]$Text, [int]$Status = 200, [string]$ContentType = 'text/plain; charset=utf-8')
    Send-Body $Ctx ([System.Text.Encoding]::UTF8.GetBytes($Text)) $ContentType $Status
}

function Send-Json {
    param($Ctx, $Object, [int]$Status = 200)
    $json = ($Object | ConvertTo-Json -Depth 10 -Compress)
    if ($null -eq $json -or $json -eq '') { $json = '{}' }
    Send-Body $Ctx ([System.Text.Encoding]::UTF8.GetBytes($json)) 'application/json; charset=utf-8' $Status
}

function Send-Error {
    # Mirrors the engine's own error envelope.
    param($Ctx, [int]$Status, [string]$Code, [string]$Message)
    Send-Json $Ctx @{ error = @{ code = $Code; message = $Message; param = $null; type = 'invalid_request_error' } } $Status
}

# ------------------------------------------------------------------ engine process control
function Get-TelaPids {
    $ids = @()
    foreach ($p in (Get-Process -Name tela -ErrorAction SilentlyContinue)) { $ids += [int]$p.Id }
    return $ids
}

function Get-ServePid {
    # PID recorded by /start, if that process is still a live tela.exe.
    if (-not (Test-Path -LiteralPath $ServePidFile)) { return $null }
    try {
        $id = [int]((Get-Content -LiteralPath $ServePidFile -Raw).Trim())
        $proc = Get-Process -Id $id -ErrorAction SilentlyContinue
        if ($null -ne $proc -and $proc.ProcessName -eq 'tela') { return $id }
    } catch { }
    return $null
}

function Get-EnginePid {
    $recorded = Get-ServePid
    if ($null -ne $recorded) { return $recorded }
    $ids = Get-TelaPids
    if ($ids.Count -gt 0) { return $ids[0] }
    return $null
}

function Get-EnginePidExcluding {
    # Same question as Get-EnginePid, but ignoring one process tree. A CLI render /
    # upscale pass IS a tela.exe, so right after (or during) such a pass Get-EnginePid
    # answers "engine is up" while serve itself is stopped. Used by the job status and
    # by the serve-restart guard so a cancelled pass does not leave serve down.
    param([int]$JobPid)
    $mine = @()
    if ($JobPid -gt 0) { $mine = @(Get-EnginePidGraph -RootIds @([int]$JobPid)) }
    $rec = Get-ServePid
    if ($null -ne $rec -and $mine -notcontains [int]$rec) { return $rec }
    foreach ($id in (Get-TelaPids)) { if ($mine -notcontains [int]$id) { return [int]$id } }
    return $null
}

function Get-EnginePidGraph {
    # engine pids + any child processes they spawned (ffmpeg, etc.)
    param([int[]]$RootIds)
    $all = New-Object System.Collections.Generic.List[int]
    foreach ($r in $RootIds) { if (-not $all.Contains([int]$r)) { $all.Add([int]$r) } }
    try {
        $procs = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue
        $round = 0
        while ($round -lt 5) {
            $added = $false
            foreach ($pr in $procs) {
                if ($null -eq $pr.ParentProcessId) { continue }
                $pid_ = [int]$pr.ProcessId
                $ppid = [int]$pr.ParentProcessId
                if ($all.Contains($pid_)) { continue }
                if ($all.Contains($ppid)) { $all.Add($pid_); $added = $true }
            }
            if (-not $added) { break }
            $round++
        }
    } catch { }
    return @($all)
}

function Stop-EngineAll {
    $roots = @(Get-TelaPids)
    $recorded = Get-ServePid
    if ($null -ne $recorded -and $roots -notcontains $recorded) { $roots += $recorded }
    if ($roots.Count -eq 0) { return 0 }
    $targets = Get-EnginePidGraph -RootIds $roots
    $killed = 0
    foreach ($id in $targets) {
        try {
            Stop-Process -Id $id -Force -ErrorAction Stop
            $killed++
        } catch { }
    }
    try { Remove-Item -LiteralPath $ServePidFile -Force -ErrorAction SilentlyContinue } catch { }
    Write-HubLog ("stop: killed {0} process(es) roots={1}" -f $killed, ($roots -join ','))
    return $killed
}

function Get-ImageCheckpoint {
    # The image DiT for CLI stills: the *image* safetensors under the models root (tela keeps
    # them in subfolders like diffusion_models\ and resolves bare names by searching roots).
    # Never a video checkpoint, never an image VAE. Returns the bare file name.
    param([string]$Preferred = 'minimax_h3_image_pruned_int8_convrot.safetensors')
    try {
        $hit = Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter $Preferred -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $hit) { return $hit.Name }
        $cand = Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter '*image*.safetensors' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notmatch 'fl2va|ref2va|vae' } | Sort-Object Length -Descending | Select-Object -First 1
        if ($null -ne $cand) { return $cand.Name }
    } catch { }
    return $null
}

function Get-EngineRamBudget {
    <# The RAM figure a standalone `tela render` line is allowed to claim. The serve line has taken
       this from $Profiles for as long as there have been profiles; the still-image and upscale paths
       had 64gb written into them, so a 16 GB laptop was telling the engine it owns four times the RAM
       it has. On lite and small the entire idea is that the overflow streams off the NVMe instead, and
       promising 64 GB is how that becomes a killed process rather than a slow render. Falls back to the
       dedicated figure when profile.txt is missing or names something unknown. #>
    $name = [string]$script:Profile          # last profile that actually started
    if ($script:ProfileNames -notcontains $name) { $name = $DefaultProfile }
    if ($script:ProfileNames -notcontains $name) { $name = 'dedicated' }
    return $Profiles[$name].ram
}

function Get-ImageDitQuant {
    <# --quant dit= for a CLI still. The still model this installer fetches is int8-only
       (minimax_h3_image_pruned_int8_convrot.safetensors - there is no four-bit image DiT in the
       catalog), so in practice this returns dit=int8. It is read off the file that was actually
       picked rather than written into the command line, because Get-ImageCheckpoint will return any
       *image*.safetensors the folder holds, and a four-bit DiT told it is int8 fails deep inside
       tela.exe. Unrelated to the video choice in profile.txt: a still runs the image DiT, and one
       --quant covers one run. #>
    param([string]$Checkpoint)
    if ($Checkpoint -match 'int4') { return 'dit=w4a8' }
    return 'dit=int8'
}

function Get-UpscalerSpec {
    # UI alias -> upscaler checkpoint file name under the models root (tela resolves bare names).
    # 'relayvsr'  = RelayVSR x2 lightx2v INT8 (fast, ~3 s for a short clip)
    # 'seedvr2'   = SeedVR2 3B INT8 (slow, most detail)
    # Returns: bare file name when the weights are on disk, 'MISSING:<name>' when the alias is
    # valid but the weights were never downloaded, or $null for an unknown alias.
    param([string]$Alias)
    $want = switch ($Alias) {
        'relayvsr'    { 'relayvsr_x2_lightx2v_int8_convrot.safetensors' }
        'relayvsr-x4' { 'relayvsr_x4_int8_convrot.safetensors' }
        'seedvr2'     { 'seedvr2_3b_int8_convrot.safetensors' }
        default       { $null }
    }
    if ($null -eq $want) { return $null }
    try {
        $hit = Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter $want -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $hit) { return $hit.Name }
    } catch { }
    return ('MISSING:' + $want)
}

function Pump-ImageJob {
    # Called before every request: settles a finished/failed job and restarts serve (with the
    # profile it had) so the next video Generate finds the engine again. Two backends share one
    # job record: 'comfy' (Qwen 2.1 over HTTP) and the tela CLI process tree.
    if ($script:ImgJob.state -ne 'running') { return }
    if ($script:ImgJob.backend -eq 'comfy') {
        Pump-ComfyJob
        if ($script:ImgJob.state -ne 'running') {
            if (-not $script:ImgJob.restartTried) {
                $script:ImgJob.restartTried = $true
                Restore-EngineAfterStills -PreProfile ([string]$script:ImgJob.preProfile)
            }
        }
        return
    }
    if ($null -ne $script:ImgJob.proc -and -not $script:ImgJob.proc.WaitForExit(0)) { return }
    $exit = $null
    try { $exit = $script:ImgJob.proc.ExitCode } catch { }
    $script:ImgJob.exit = $exit
    $script:ImgJob.finished = Get-Date
    $bytes = 0
    $haveFile = $false
    if ($script:ImgJob.dest -and (Test-Path -LiteralPath $script:ImgJob.dest)) {
        $bytes = [int64](Get-Item -LiteralPath $script:ImgJob.dest).Length
        if ($bytes -gt 0) { $haveFile = $true }
    }
    $logHint = 'img-render-stderr.log'
    if ($script:ImgJob.logFile) { $logHint = [System.IO.Path]::GetFileName([string]$script:ImgJob.logFile) }
    if ($script:ImgJob.cancelled) {
        $script:ImgJob.state = 'failed'
        if ($script:ImgJob.logFile) { $script:ImgJob.error = 'cancelled with /upscale/studio/cancel' }
        else { $script:ImgJob.error = 'cancelled with /image/cancel' }
    } elseif ($exit -eq 0 -and $haveFile) {
        $script:ImgJob.state = 'done'
        Write-HubLog ("render done ($($script:ImgJob.kind)): $($script:ImgJob.outName) ($bytes bytes)")
    } elseif ($null -eq $exit -and $haveFile) {
        # exit code unreadable (rare) but a real output file landed: trust the file, say so
        $script:ImgJob.state = 'done'
        Write-HubLog ("render done ($($script:ImgJob.kind), exit code unreadable, trusting the $bytes-byte file): $($script:ImgJob.outName)")
    } elseif ($exit -eq 0) {
        $script:ImgJob.state = 'failed'
        $script:ImgJob.error = ("tela render exited 0 but wrote no output file - see logs\" + $logHint)
    } else {
        $script:ImgJob.state = 'failed'
        $script:ImgJob.error = ("tela render exit code $exit - see logs\" + $logHint)
    }
    $script:ImgJob.proc = $null
    $script:OutCache = @{ ts = [datetime]::MinValue; list = $script:OutCache.list }   # fresh listing shows the PNG
    if (-not $script:ImgJob.restartTried -and ($script:ProfileNames -contains $script:ImgJob.preProfile)) {
        $script:ImgJob.restartTried = $true
        if ($null -eq (Get-EnginePidExcluding ([int]$script:ImgJob.pid))) {
            $r = Start-EngineProcess -ProfileName $script:ImgJob.preProfile
            if ($r.ok) { Write-HubLog ("image render: serve restarted profile=$($script:ImgJob.preProfile) pid=$($r.pid)") }
            else { Write-HubLog ("image render: serve restart FAILED: $($r.error)") }
        }
    }
}

function Read-PostBody {
    param($Req)
    try {
        $sr = New-Object System.IO.StreamReader($Req.InputStream, [System.Text.Encoding]::UTF8)
        $t = $sr.ReadToEnd()
        $sr.Close()
        return $t
    } catch { return '' }
}

function Start-ImageRenderProcess {
    # The prompt goes through --prompt @file: quoting arbitrary prompt text on any command
    # line is not safe. Everything else is a bare path/number, so the whole render line runs
    # under cmd /c with redirection done by cmd - no .NET pipes, nothing can deadlock.
    param([string]$PromptFile, [string]$SizeWh, [int]$Steps, [double]$Cfg, [long]$Seed,
          [string]$Sampler, [string]$Checkpoint, [string]$TextEncoder, [string]$RefFile, [string]$Dest,
          [string]$Upscaler = '', [string]$NegFile = '')
    # tela refuses --cfg above 1.0 without a negative prompt ("cfg: --cfg > 1.0 requires a non-empty
    # --prompt-neg"), and H3-Image's default is 4.5, so an unattended render died with exit 1 on every
    # machine. The caller passes a negative whenever it sends a cfg above 1.0.
    $argList = @('render')
    if ($RefFile) { $argList += @('--ref', $RefFile) }
    if ($NegFile) { $argList += @('--prompt-neg', ('@' + $NegFile)) }
    $argList += @(
        '--prompt', ('@' + $PromptFile),
        '--models', $ModelsDir,
        '--checkpoint', $Checkpoint,
        '--text-encoder', $TextEncoder,
        '--size', $SizeWh,
        '--frames', '1',
        '--steps', [string]$Steps,
        '--cfg', $Cfg.ToString([System.Globalization.CultureInfo]::InvariantCulture),
        '--seed', [string]$Seed,
        '--sampler', $Sampler,
        '--image-vae', 'auto',
        '--quant', (Get-ImageDitQuant -Checkpoint $Checkpoint),
        '--ram-budget', (Get-EngineRamBudget),
        '--spill-dir', $SpillDir,
        '--preview', 'off',
        '-o', $Dest
    )
    if ($Upscaler) { $argList += @('--upscaler', $Upscaler) }   # chained 2x pass in the SAME CLI run
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
    # outer quotes are stripped by cmd /c; the inner pair around tela.exe survives
    $psi.Arguments = ('/c ""{0}" {1} 1>"{2}" 2>&1"' -f $BinExe, ($argList -join ' '), $ImgErrLog)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $TelaHome
    return [System.Diagnostics.Process]::Start($psi)
}

function Start-UpscaleProcess {
    # Standalone upscale pass: `tela render -i <file> --upscaler <ckpt>` re-runs the frame set
    # through RelayVSR/SeedVR2 at 2x. Input and output are bare names under $OutputDir (never
    # contain spaces), so the same cmd /c quoting rules as Start-ImageRenderProcess apply.
    param([string]$SrcFile, [string]$Upscaler, [string]$Dest)
    $argList = @(
        'render',
        '-i', $SrcFile,
        '--upscaler', $Upscaler,
        '--models', $ModelsDir,
        '--ram-budget', (Get-EngineRamBudget),
        '--spill-dir', $SpillDir,
        '--preview', 'off',
        '-o', $Dest
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $psi.Arguments = ('/c ""{0}" {1} 1>"{2}" 2>&1"' -f $BinExe, ($argList -join ' '), $ImgErrLog)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $TelaHome
    return [System.Diagnostics.Process]::Start($psi)
}

# ------------------------------------------------------------------ Upscale studio
$script:UpMaxUpload = [int64]4294967296   # 4 GB ceiling for a POST /upscale/upload body

function Get-UpEngineSpec {
    param([string]$Id)
    foreach ($e in $script:UpEngines) { if ($e.id -eq $Id) { return $e } }
    return $null
}

function Get-UpWeightInfo {
    # An upscaler needs BOTH its diffusion model and its VAE on disk; report which is missing so
    # the page can grey the engine out instead of failing mid-job.
    param([string]$FileName)
    $hit = Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter $FileName -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $hit) { return @{ ok = $false; bytes = 0; path = $null } }
    return @{ ok = $true; bytes = [int64]$hit.Length; path = [string]$hit.FullName }
}

function Get-UpCatalog {
    $rows = @()
    foreach ($e in $script:UpEngines) {
        $ck = Get-UpWeightInfo ([string]$e.ckpt)
        $va = Get-UpWeightInfo ([string]$e.vae)
        $rows += [ordered]@{
            id = $e.id; label = $e.label; blurb = $e.blurb; note = $e.note
            scales = @($e.scales); knobs = @($e.knobs)
            ckpt = $e.ckpt;  ckpt_bytes = $ck.bytes;  ckpt_ok = $ck.ok
            vae  = $e.vae;   vae_bytes  = $va.bytes;  vae_ok  = $va.ok
            ready = ($ck.ok -and $va.ok)
        }
    }
    return $rows
}

function Get-UpInputKind {
    param([string]$Path)
    $ext = [System.IO.Path]::GetExtension([string]$Path).ToLowerInvariant()
    if ($script:UpVideoExt -contains $ext) { return 'video' }
    if ($script:UpImageExt -contains $ext) { return 'image' }
    return ''
}

function Get-UpSafeFileName {
    # Bare name only, must end in a format we know how to feed to Tela (directly or via ffmpeg).
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return $null }
    $n = [System.IO.Path]::GetFileName(([string]$Raw).Trim())
    if ($n.Length -lt 3 -or $n.Length -gt 180) { return $null }
    if ($n -match '[\\/<>:"''`|&^%$]') { return $null }
    $ext = [System.IO.Path]::GetExtension($n).ToLowerInvariant()
    if (($script:UpVideoExt + $script:UpImageExt) -notcontains $ext) { return $null }
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($n)
    $stem = ($stem -replace '[^A-Za-z0-9 ._\-]', '_') -replace '\s+', '_'
    if ($stem.Length -lt 1) { return $null }
    return ($stem + $ext)
}

function Test-UpLocalPath {
    # Absolute path from the native picker / typed path. Localhost-only tool, but keep it to a
    # real drive path with a media extension and no cmd.exe metacharacters.
    param([string]$Path)
    $p = [string]$Path
    if ($p -notmatch '^[A-Za-z]:\\') { return $false }
    if ($p.Length -gt 500) { return $false }
    if ($p -match '["''`|&^%$<>]') { return $false }
    if ($p -notmatch '\.(mp4|mov|mkv|webm|avi|m4v|wmv|flv|ts|mts|png|jpg|jpeg|webp|bmp|tif|tiff|gif)$') { return $false }
    return ([System.IO.Path]::GetPathRoot($p) -match '^[A-Za-z]:\\')
}

function Get-UpProbe {
    # ffprobe read-back so the page can show real WxH/fps/duration and predict the output size.
    param([string]$Path)
    $p = @{ ok = $false; width = 0; height = 0; fps = 0.0; duration_s = 0.0; codec = ''; fmt = ''; audio = $false; note = '' }
    if (-not $HaveFfprobe) { $p.note = 'ffprobe not found - dimensions/fps read-back skipped'; return $p }
    if (-not (Test-Path -LiteralPath $Path)) { $p.note = 'file is gone'; return $p }
    $r = Invoke-CapturedExe -FilePath $FfprobeExe `
        -Arguments ('-v error -print_format json -show_format -show_streams "' + $Path + '"') -TimeoutMs 30000
    if (-not $r.ok) { $p.note = ('ffprobe failed: ' + $(if ($r.error) { $r.error } else { 'exit ' + $r.exit })); return $p }
    $j = $null
    try { $j = $r.stdout | ConvertFrom-Json } catch { $p.note = 'ffprobe returned unparsable JSON'; return $p }
    if ($null -eq $j -or $null -eq $j.streams) { $p.note = 'ffprobe found no streams'; return $p }
    # this ffmpeg build labels streams with codec_type (media_type only exists on newer ffprobe)
    $vs = @($j.streams | Where-Object { ([string]$_.codec_type) -eq 'video' -or ([string]$_.media_type) -eq 'video' })
    if ($vs.Count -eq 0) {
        # a still reads as codec_type=image; its width/height still matter for the size preview
        $vs = @($j.streams | Where-Object { ([string]$_.codec_type) -eq 'image' -or ([string]$_.media_type) -eq 'image' })
    }
    $as = @($j.streams | Where-Object { ([string]$_.codec_type) -eq 'audio' -or ([string]$_.media_type) -eq 'audio' })
    if ($vs.Count -eq 0) { $p.note = 'no video stream in this file'; return $p }
    $v = $vs[0]
    $p.width  = [int](Get-NumProp $v 'width' 0)
    $p.height = [int](Get-NumProp $v 'height' 0)
    $p.codec  = [string](Get-NumProp $v 'codec_name' '')
    $p.audio  = ($as.Count -gt 0)
    $fr = [string](Get-NumProp $v 'avg_frame_rate' '')
    if ($fr -match '^(\d+)/(\d+)$') {
        $fa = [double]$Matches[1]; $fb = [double]$Matches[2]
        if ($fb -gt 0) { $p.fps = [math]::Round($fa / $fb, 3) }
    }
    $dur = Get-NumProp $v 'duration' $null
    if ($null -eq $dur -and $null -ne $j.format) { $dur = Get-NumProp $j.format 'duration' $null }
    if ($null -ne $dur) { try { $p.duration_s = [math]::Round([double]$dur, 3) } catch { } }
    if ($null -ne $j.format) { $p.fmt = [string](Get-NumProp $j.format 'format_name' '') }
    $p.ok = ($p.width -gt 0 -and $p.height -gt 0)
    if (-not $p.ok) { $p.note = 'ffprobe reported no dimensions' }
    return $p
}

function Get-UpNum {
    # Validate one numeric knob. Returns $null when absent, the string 'BAD' when out of range.
    param($Value, [double]$Min, [double]$Max, [switch]$Int)
    if ($null -eq $Value) { return $null }
    $s = ([string]$Value).Trim()
    if ($s -eq '') { return $null }
    $d = [double]0
    if (-not [double]::TryParse($s, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return 'BAD' }
    if ($d -lt $Min -or $d -gt $Max) { return 'BAD' }
    $ci = [System.Globalization.CultureInfo]::InvariantCulture
    if ($Int) { return ([int64][math]::Round($d)).ToString($ci) }
    return $d.ToString('0.###', $ci)
}

function New-UpSpec {
    # Builds the `tela render --upscaler <alias>[:xN][:key=value]...` argument from the page's
    # knobs. Anything the engine does not document is dropped, so a RelayVSR job can never send
    # tile= or SeedVR2 cannot send detail=.
    param($Eng, [string]$Scale, $Body)
    $bits = @([string]$Eng.id, $Scale)
    $bad  = @()
    $knobs = @($Eng.knobs)
    $q = ([string]$Body.quant).Trim().ToLowerInvariant()
    if ($q -eq 'int8' -or $q -eq 'bf16') { $bits += ('quant=' + $q) }
    if ($knobs -contains 'detail') {
        $v = Get-UpNum $Body.detail 0 1
        if ($v -eq 'BAD') { $bad += 'detail must be 0..1' } elseif ($null -ne $v) { $bits += ('detail=' + $v) }
    }
    if ($knobs -contains 'interval') {
        $v = Get-UpNum $Body.interval 1 999 -Int
        if ($v -eq 'BAD') { $bad += 'interval must be 1..999 frames' } elseif ($null -ne $v) { $bits += ('interval=' + $v) }
    }
    if ($knobs -contains 'colorfix') {
        $cf = ([string]$Body.colorfix).Trim().ToLowerInvariant()
        if ($cf -in @('lab','wavelet','adain')) { $bits += ('color-fix=' + $cf) }
        elseif ($cf -ne '' -and $cf -ne 'off') { $bad += 'color-fix must be lab, wavelet, adain or off' }
    }
    if ($knobs -contains 'batch') {
        $v = Get-UpNum $Body.batch 1 65 -Int
        if ($v -eq 'BAD') { $bad += 'batch must be 1..65' }
        elseif ($null -ne $v) {
            $b = [int64]$v
            if ($b -ne 1 -and (($b - 1) % 4) -ne 0) { $b = [int64](4 * [math]::Round(($b - 1) / 4.0) + 1); if ($b -lt 1) { $b = 1 } }
            $bits += ('batch=' + $b.ToString([System.Globalization.CultureInfo]::InvariantCulture))
        }
    }
    if ($knobs -contains 'overlap') {
        $v = Get-UpNum $Body.overlap 0 64 -Int
        if ($v -eq 'BAD') { $bad += 'overlap must be 0..64 frames' } elseif ($null -ne $v) { $bits += ('overlap=' + $v) }
    }
    if ($knobs -contains 'tile') {
        $v = Get-UpNum $Body.tile 0 4096 -Int
        if ($v -eq 'BAD') { $bad += 'tile must be 0 (auto) or 128..4096 px' }
        elseif ($null -ne $v) {
            $t = [int64]$v
            if ($t -gt 0 -and $t -lt 128) { $bad += 'tile must be 0 (auto) or 128..4096 px' }
            elseif ($t -gt 0) { $bits += ('tile=' + $t.ToString([System.Globalization.CultureInfo]::InvariantCulture)) }
        }
    }
    if ($knobs -contains 'tileoverlap') {
        $v = Get-UpNum $Body.tileoverlap 0 512 -Int
        if ($v -eq 'BAD') { $bad += 'tile-overlap must be 0..512 px' } elseif ($null -ne $v) { $bits += ('tile-overlap=' + $v) }
    }
    if ($knobs -contains 'noise') {
        $v = Get-UpNum $Body.noise 0 0.5
        if ($v -eq 'BAD') { $bad += 'noise must be 0..0.5' } elseif ($null -ne $v) { $bits += ('noise=' + $v) }
    }
    if ($knobs -contains 'seed') {
        $v = Get-UpNum $Body.seed -1 2147483647 -Int
        if ($v -eq 'BAD') { $bad += 'seed must be -1 (random) or 0..2147483647' } elseif ($null -ne $v) { $bits += ('seed=' + $v) }
    }
    return @{ spec = ($bits -join ':'); error = $(if ($bad.Count) { ($bad -join '; ') } else { $null }) }
}

function Get-UpTailFlags {
    # Output-quality flags that live outside the --upscaler spec.
    param([string]$Kind, $Body)
    $flags = @()
    $bad = @()
    $vram = ([string]$Body.vram).Trim().ToLowerInvariant()
    if ($vram -eq '' -or $vram -eq 'auto') { $vram = 'auto' }
    if ($vram -notin @('auto','1gb','2gb','3gb','4gb','6gb','8gb','12gb','16gb','20gb','24gb','28gb')) {
        $bad += 'vram must be auto or one of 1/2/3/4/6/8/12/16/20/24/28 gb'
    }
    if ($Kind -eq 'video') {
        $crf = Get-UpNum $Body.crf 0 51 -Int
        if ($crf -eq 'BAD') { $bad += 'crf must be 0..51' } elseif ($null -ne $crf) { $flags += @('--crf', $crf) }
        $pf = ([string]$Body.pixfmt).Trim().ToLowerInvariant()
        if ($pf -in @('yuv420p','yuv444p')) { $flags += @('--pix-fmt', $pf) }
        elseif ($pf -ne '') { $bad += 'pix-fmt must be yuv420p or yuv444p' }
    }
    return @{ flags = $flags; vram = $vram; error = $(if ($bad.Count) { ($bad -join '; ') } else { $null }) }
}

function Start-StudioUpscaleProcess {
    # One job can be two programs deep (ffmpeg normalise -> tela render), so the whole script goes
    # into logs\upscale-studio.cmd and runs under a single cmd.exe. Cancelling that pid takes the
    # ffmpeg/tela children down with it (Get-EnginePidGraph walks this tree).
    param([string[]]$Lines)
    $body = @('@echo off', 'chcp 65001 >nul') + @($Lines)
    Set-Content -LiteralPath $UpCmdFile -Value ($body -join "`r`n") -Encoding ASCII
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
    # outer quotes are stripped by cmd /c; the inner pair around the .cmd name survives
    $psi.Arguments = ('/c ""{0}" 1>"{1}" 2>&1"' -f $UpCmdFile, $UpErrLog)
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $TelaHome
    return [System.Diagnostics.Process]::Start($psi)
}

function Get-UpFfmpegLine {
    # Tela 0.5.20 reads .mp4 and .png only, so every other common container/pixel format is
    # normalised first: video -> H.264 4:2:0 mp4 at crf 8 (visually lossless, keeps fps + audio),
    # stills -> 8-bit png. Dimensions are only touched to make them even (libx264 needs that).
    param([string]$Src, [string]$Dst, [string]$Kind, $Probe)
    if ($Kind -eq 'image') {
        return ('"{0}" -hide_banner -nostdin -loglevel error -y -i "{1}" -pix_fmt rgb24 "{2}"' -f $FfmpegExe, $Src, $Dst)
    }
    $vf = ''
    if ($Probe -and $Probe.ok -and (([int]$Probe.width % 2) -ne 0 -or ([int]$Probe.height % 2) -ne 0)) {
        $vf = ' -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2"'
    }
    ('"{0}" -hide_banner -nostdin -loglevel error -y -i "{1}" -c:v libx264 -preset veryfast -crf 8{2} ' +
     '-pix_fmt yuv420p -c:a aac -b:a 192k -movflags +faststart "{3}"') -f $FfmpegExe, $Src, $vf, $Dst
}

function Get-FreeRamMb {
    try {
        $cs = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        return [double]$cs.FreePhysicalMemory / 1024.0
    } catch {
        Write-HubLog ("free-ram probe failed: " + $_.Exception.Message)
        return $null
    }
}

function Invoke-CapturedExe {
    # Runs a program, captures stdout (stdout only; stderr dropped to a file-less sink).
    param([string]$FilePath, [string]$Arguments, [int]$TimeoutMs = 15000, [hashtable]$Env = $null)
    $out = @{ ok = $false; stdout = ''; exit = $null; error = $null }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FilePath
        $psi.Arguments = $Arguments
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $false
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $psi.WorkingDirectory = $TelaHome
        if ($null -ne $Env) {
            foreach ($k in $Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Env[$k] }
        }
        $proc = [System.Diagnostics.Process]::Start($psi)
        $text = $proc.StandardOutput.ReadToEnd()
        if (-not $proc.WaitForExit($TimeoutMs)) {
            try { $proc.Kill() } catch { }
            $out.error = 'timeout'
            $out.stdout = $text
            return $out
        }
        $out.ok = $true
        $out.stdout = $text
        $out.exit = $proc.ExitCode
        try { $proc.Close() } catch { }
        return $out
    } catch {
        $out.error = $_.Exception.Message
        return $out
    }
}

function Get-FreeVramMb {
    $r = Invoke-CapturedExe -FilePath 'nvidia-smi' -Arguments '--query-gpu=memory.free --format=csv,noheader,nounits' -TimeoutMs 6000
    if (-not $r.ok) {
        Write-HubLog ("nvidia-smi failed: " + $r.error)
        return $null
    }
    $line = ($r.stdout -split "`r?`n" | Where-Object { $_ -match '\d' } | Select-Object -First 1)
    if ($null -eq $line) { return $null }
    $v = 0.0
    if ([double]::TryParse($line.Trim(), [ref]$v)) { return $v }
    return $null
}

# The header's GPU meter used to have exactly one source: tela serve's own /health. That is fine
# while serve runs and useless the moment it does not - which is precisely when the Free GPU button
# matters (ComfyUI holding the card, serve refusing to start). So the hub measures the card itself,
# but only for /healthz and only cached: nvidia-smi costs ~100-200 ms and the page polls healthz
# every second while a job runs.
$script:GpuProbe    = $null
$script:GpuProbeAt  = [datetime]::MinValue

function Get-GpuProbe {
    param([int]$TtlSec = 3)
    if ($null -ne $script:GpuProbe -and ((Get-Date) - $script:GpuProbeAt).TotalSeconds -lt $TtlSec) {
        return $script:GpuProbe
    }
    $r = Invoke-CapturedExe -FilePath 'nvidia-smi' -Arguments '--query-gpu=memory.free,memory.total --format=csv,noheader,nounits' -TimeoutMs 6000
    if (-not $r.ok) { return $script:GpuProbe }          # keep the last good answer, never 500 a healthz
    $line = ($r.stdout -split "`r?`n" | Where-Object { $_ -match ',' } | Select-Object -First 1)
    if ($null -eq $line) { return $script:GpuProbe }
    $bits = $line.Trim() -split ','
    if (@($bits).Count -lt 2) { return $script:GpuProbe }
    $f = 0.0
    $t = 0.0
    if (-not [double]::TryParse($bits[0].Trim(), [ref]$f)) { return $script:GpuProbe }
    if (-not [double]::TryParse($bits[1].Trim(), [ref]$t)) { return $script:GpuProbe }
    $script:GpuProbe = @{ free_mb = [int]$f; total_mb = [int]$t }
    $script:GpuProbeAt = Get-Date
    return $script:GpuProbe
}

# After serve is stopped the driver needs a moment to hand the card back. A fixed sleep is not
# enough on a 32 GB card holding the ~28 GB dedicated stack, and an absolute target never works
# either because the desktop and browsers keep their own share. So: wait for the engine processes
# to disappear, then poll free VRAM (measured just before the kill is the baseline) and launch as
# soon as it stops climbing. Capped, so a pass can never hang here.
function Wait-GpuRelease {
    param([int]$BaselineMb = -1, [int]$MaxMs = 12000)

    $waited = 0
    while (@(Get-TelaPids).Count -gt 0) {
        if ($waited + 400 -ge $MaxMs) { return 'engine process(es) still alive after ' + $waited + ' ms' }
        Start-Sleep -Milliseconds 400
        $waited += 400
    }
    if ($BaselineMb -lt 0) { return 'no VRAM baseline, continuing after ' + $waited + ' ms' }
    $last = $BaselineMb
    $stable = 0
    while ($waited + 1000 -le $MaxMs) {
        Start-Sleep -Milliseconds 1000
        $waited += 1000
        $free = Get-FreeVramMb
        if ($null -eq $free) { return 'nvidia-smi unavailable after ' + $waited + ' ms' }
        if ([int]$free -le $last) {
            $stable += 1
            if ($stable -ge 2) { return 'settled at ' + [int]$free + ' MB free (baseline ' + $BaselineMb + ') after ' + $waited + ' ms' }
        } else {
            $stable = 0
        }
        $last = [int]$free
    }
    return 'cap reached at ' + $last + ' MB free (baseline ' + $BaselineMb + ') after ' + $waited + ' ms'
}

function Test-ModelPresent {
    # tela resolves bare filenames by searching the models root, so that is how we look for them too.
    param([string]$Name)
    if (-not $Name) { return $false }
    try {
        return $null -ne (Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter $Name -ErrorAction SilentlyContinue | Select-Object -First 1)
    } catch { return $false }
}

function Get-EngineDitChoice {
    <# One DiT format per serve session: --checkpoint names the file and --quant dit= has to agree
       with it, and the turbo LoRA has to be handed over in :fold mode on an unquantized base.
       Since v1.0.4 there is exactly ONE video boot format - the 19.5 GB int8 pair - because the
       four-bit path could only attach the LoRA in :branch mode, and branch-attached LoRAs render
       uniform black frames (byte-identical black mp4 across two different base checkpoints; the
       fold render of the same prompt and seed is clean on the same hardware). The w4a8 hint in
       profile.txt and the small/lite auto-preference are retired: a 'w4a8' hint is noted and
       ignored, and the int4 files sitting in the models folder are never booted. #>
    param([string]$ProfileName)
    $choice = @{
        checkpoint = $EngineCheckpoint
        quant      = 'dit=int8'
        lora       = $EngineLora
        why        = 'the 19.5 GB int8 checkpoint, the only video boot format'
    }
    if ([string]$script:DitHint -eq 'w4a8') {
        $choice.why = 'the 19.5 GB int8 checkpoint - profile.txt asked for the retired four-bit path, which is noted and ignored'
    }
    return $choice
}

function Get-EngineBootIssues {
    # Before starting anything, check that the files this profile is about to be launched with are
    # really on disk. Blocking = we hand that exact name to tela.exe, so a missing one is a boot
    # failure and the user should read our sentence, not the engine's stack trace. Warning = the
    # engine boots happily but a mode will fail later. Bare names are searched under the models
    # root because that is how tela resolves them (it searches its own roots).
    param([string]$ProfileName)
    $missing = @(); $warnings = @()
    $p = $Profiles[$ProfileName]
    if ($null -eq $p) { return @{ missing = @("unknown profile '$ProfileName'"); warnings = $warnings } }
    $dit = Get-EngineDitChoice -ProfileName $ProfileName
    $named = @(
        @{ what = 'the engine checkpoint'; file = $dit.checkpoint },
        @{ what = 'the 8-step LoRA';       file = (($EngineLora -split ':')[0]) },
        @{ what = ("the text encoder the '{0}' profile names" -f $ProfileName); file = $p.te }
    )
    if ($ProfileName -in @('small', 'lite')) {
        # The int8 pair is the only video boot format since v1.0.4, and on these two small cards it
        # is bigger than memory. Say it at the moment it can still be acted on. Never refuse.
        if ($script:DitHint -eq 'w4a8') {
            $warnings += ('profile.txt asked for the retired 11 GB four-bit pair; the launcher boots the ' +
                          '19.5 GB int8 one, which is bigger than this card and spills hard')
        } else {
            $warnings += ('this card will run the 19.5 GB int8 video model, which is bigger than its ' +
                          'memory and spills hard. If a render fails with out of memory, close other GPU apps first.')
        }
    }
    foreach ($n in $named) {
        $found = $false
        try { $found = $null -ne (Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter $n.file -ErrorAction SilentlyContinue | Select-Object -First 1) } catch { }
        if (-not $found) { $missing += ($n.what + ' [' + $n.file + '] is not under ' + $ModelsDir) }
    }
    foreach ($v in @('minimax_h3_video_vae_int8_convrot.safetensors', 'minimax_h3_audio_vae_fp32.safetensors')) {
        $found = $false
        try { $found = $null -ne (Get-ChildItem -LiteralPath $ModelsDir -Recurse -File -Filter $v -ErrorAction SilentlyContinue | Select-Object -First 1) } catch { }
        if (-not $found) { $warnings += ($v + ' not found: stills can render, video cannot') }
    }
    return @{ missing = $missing; warnings = $warnings }
}

function Start-EngineProcess {
    param([string]$ProfileName)

    $p = $Profiles[$ProfileName]
    if ($null -eq $p) { return @{ ok = $false; error = 'unknown profile' } }

    $boot = Get-EngineBootIssues -ProfileName $ProfileName
    if ($boot.missing.Count -gt 0) {
        $msg = 'engine not started - ' + ($boot.missing -join '; ')
        Write-HubLog $msg
        return @{ ok = $false; error = $msg }
    }
    foreach ($w in $boot.warnings) { Write-HubLog ('start warning: ' + $w) }

    # Rotate the previous logs, then start fresh (spec: overwrite each start, keep .prev).
    foreach ($log in @($StderrLog, $StdoutLog)) {
        try {
            if (Test-Path -LiteralPath $log) {
                Copy-Item -LiteralPath $log -Destination ($log + '.prev') -Force -ErrorAction Stop
                Remove-Item -LiteralPath $log -Force -ErrorAction Stop
            }
        } catch {
            Write-HubLog ("log rotate failed for ${log}: " + $_.Exception.Message)
        }
        $script:LogOffsets[$log] = 0
    }
    $script:LogSig = @{}
    $script:LogNext = 0

    $dit = Get-EngineDitChoice -ProfileName $ProfileName
    Write-HubLog ('engine DiT: ' + $dit.checkpoint + ' ' + $dit.quant + ' - ' + $dit.why)

    $argList = @(
        'serve',
        '--models', $ModelsDir,
        '--checkpoint', $dit.checkpoint,
        '--text-encoder', $p.te,
        '--lora', $dit.lora,
        '--quant', $dit.quant,
        '--quant', 'vae-video-dec=int8',
        '--spark', 'off',
        '--vram-budget', $p.vram,
        '--ram-budget', $p.ram,
        '--gpu-limit', $p.gpu,
        '--spill-dir', $SpillDir,
        '--knots', $EngineKnots,
        '--crf', '16',
        '--cors-origin', '*',
        '--port', [string]$EnginePort,
        '--preview', 'off'
    )

    $proc = $null
    try {
        $proc = Start-Process -FilePath $BinExe -ArgumentList $argList `
                -WorkingDirectory $TelaHome -WindowStyle Hidden -PassThru `
                -RedirectStandardOutput $StdoutLog -RedirectStandardError $StderrLog -ErrorAction Stop
    } catch {
        Write-HubLog ("start failed: " + $_.Exception.Message)
        return @{ ok = $false; error = ('launch failed: ' + $_.Exception.Message) }
    }

    try { Set-Content -LiteralPath $ServePidFile -Value $proc.Id -Encoding ASCII -Force } catch { }
    $script:Profile = $ProfileName
    $script:StartedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    Write-HubLog ("start: profile=$ProfileName pid=$($proc.Id) vram=$($p.vram) ram=$($p.ram) gpu=$($p.gpu) te=$($p.te) dit=$($dit.checkpoint) quant=$($dit.quant) lora=$($dit.lora)")
    $script:ServeWatch = @{ pid = [int]$proc.Id; reported = $false; deadline = (Get-Date).AddSeconds(90) }
    return @{ ok = $true; pid = [int]$proc.Id; profile = $ProfileName }
}

# ------------------------------------------------------------------ doctor / disk
function Get-Doctor {
    param([switch]$Force)
    $age = ((Get-Date) - $script:Doctor.ts).TotalSeconds
    if (-not $Force -and $null -ne $script:Doctor.raw -and $age -lt 3.0) { return $script:Doctor }
    $r = Invoke-CapturedExe -FilePath $BinExe -Arguments 'doctor --json' -TimeoutMs 20000 -Env @{ TELA_MODELS = $ModelsDir }
    if ($r.ok -and -not [string]::IsNullOrWhiteSpace($r.stdout)) {
        $obj = $null
        try { $obj = ($r.stdout.Trim() | ConvertFrom-Json) } catch { $obj = $null }
        $script:Doctor = @{ ts = Get-Date; raw = $r.stdout.Trim(); obj = $obj; err = $null }
    } else {
        Write-HubLog ('doctor failed: ' + $(if ($r.error) { $r.error } else { 'exit ' + $r.exit }))
        $script:Doctor = @{ ts = Get-Date; raw = $null; obj = $null; err = $(if ($r.error) { $r.error } else { 'doctor exit code ' + $r.exit }) }
    }
    return $script:Doctor
}

function Get-OutputListing {
    param([switch]$Force)
    $age = ((Get-Date) - $script:OutCache.ts).TotalSeconds
    if (-not $Force -and $age -lt 3.0) { return $script:OutCache.list }
    $list = @()
    try {
        if (Test-Path -LiteralPath $OutputDir) {
            $i = 0
            $files = Get-ChildItem -LiteralPath $OutputDir -File -ErrorAction SilentlyContinue |
                Where-Object { $script:OutExtMime.ContainsKey([System.IO.Path]::GetExtension($_.Name).ToLowerInvariant()) } |
                Sort-Object LastWriteTime -Descending |
                Select-Object -First 60
            foreach ($f in $files) {
                $ext = [System.IO.Path]::GetExtension($f.Name).ToLowerInvariant()
                $kind = 'image'
                if ($ext -eq '.mp4') { $kind = 'video' } elseif ($ext -eq '.json') { $kind = 'json' }
                $list += [ordered]@{
                    i          = $i
                    name       = $f.Name
                    size_bytes = [int64]$f.Length
                    mtime      = $f.LastWriteTime.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
                    kind       = $kind
                }
                $i++
            }
        }
    } catch {
        Write-HubLog ('outputs listing failed: ' + $_.Exception.Message)
    }
    $script:OutCache = @{ ts = Get-Date; list = $list }
    # Callers MUST wrap the call in @(). `return $list` goes through the output stream, so a
    # one-file listing arrives as a bare OrderedDictionary and $list[0] becomes a hashtable
    # key lookup returning $null - the empty name made Join-Path yield "...\output\" and the
    # file route streamed 0 bytes. (A leading comma here would nest the array instead.)
    return $list
}

# ------------------------------------------------------------------ log reading
$script:ServeWatch = @{ pid = 0; reported = $false; deadline = [datetime]::MinValue }

function Watch-ServeStartup {
    # serve that dies inside its own GPU preflight leaves the page saying nothing worse than
    # "GET /v1/models failed - engine down?", while the real reason ("GPU 0 out of memory:
    # 2.0 / 12.0 GiB free") scrolled past in the engine log. Name it once, in plain words.
    if ($script:ServeWatch.pid -le 0) { return }
    if ((Get-Date) -gt $script:ServeWatch.deadline) { $script:ServeWatch.pid = 0; return }
    if ($script:ServeWatch.reported) { return }
    if ($null -ne (Get-EnginePid)) { return }   # still loading weights, or already restarted
    $script:ServeWatch.reported = $true
    $script:ServeWatch.pid = 0
    $tail = @()
    try { $tail = @(Get-Content -LiteralPath $StderrLog -Tail 60 -ErrorAction SilentlyContinue) } catch { }
    $oom = @($tail | Where-Object { $_ -match '(?i)out of memory' })
    if ($oom.Count -gt 0) {
        Write-HubLog ('serve stopped during startup: the engine could not get enough of the GPU - ' +
            ([string]$oom[0]).Trim())
        Write-HubLog 'close other GPU apps (a ComfyUI left open is the usual one) or press Free GPU, then Start engine again'
        return
    }
    $err = @($tail | Where-Object { $_ -match '(?i)(error|panic|failed|no such|not found|unrecogni)' })
    if ($err.Count -gt 0) {
        Write-HubLog ('serve stopped during startup: ' + ([string]$err[-1]).Trim() + ' - full log: ' + $StderrLog)
        return
    }
    Write-HubLog ('serve stopped during startup with no error line - full log: ' + $StderrLog)
}

function Test-LogTruncation {
    # Both engine logs are truncated (deleted + recreated) on every start: reset the
    # incremental reader. Size alone is not enough - a fresh engine run often writes a
    # byte-identical banner, so also watch the file's creation timestamp (its identity).
    $reset = $false
    foreach ($log in @($StderrLog, $StdoutLog)) {
        $off = 0
        if ($script:LogOffsets.ContainsKey($log)) { $off = [int64]$script:LogOffsets[$log] }
        $len = 0
        $sig = 0
        try {
            $fi = Get-Item -LiteralPath $log -ErrorAction SilentlyContinue
            if ($null -ne $fi) { $len = [int64]$fi.Length; $sig = $fi.CreationTimeUtc.Ticks }
        } catch { }
        if (-not $script:LogSig.ContainsKey($log)) {
            $script:LogSig[$log] = $sig
            continue
        }
        if ($len -lt $off -or [int64]$script:LogSig[$log] -ne $sig) { $reset = $true }
    }
    if ($reset) {
        foreach ($log in @($StderrLog, $StdoutLog)) {
            $script:LogOffsets[$log] = 0
            $sig = 0
            try { $fi = Get-Item -LiteralPath $log -ErrorAction SilentlyContinue; if ($null -ne $fi) { $sig = $fi.CreationTimeUtc.Ticks } } catch { }
            $script:LogSig[$log] = $sig
        }
        $script:LogNext = 0
        Write-HubLog 'log truncated or recreated (engine restart) -> reader offsets reset'
    }
}

function Read-LogDelta {
    # Reads at most $MaxLines new complete lines from the recorded byte offset of $Path.
    param([string]$Path, [int]$MaxLines)
    $res = @{ lines = @(); consumed = 0 }
    if ($MaxLines -le 0) { return $res }
    if (-not (Test-Path -LiteralPath $Path)) { return $res }
    $fs = $null
    try {
        $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $len = $fs.Length
        $off = [int64]0
        if ($script:LogOffsets.ContainsKey($Path)) { $off = [int64]$script:LogOffsets[$Path] }
        if ($off -gt $len) { $off = 0 }
        [void]$fs.Seek($off, [System.IO.SeekOrigin]::Begin)
        $toRead = [int][Math]::Min(($len - $off), [int64]4194304)
        if ($toRead -le 0) { $script:LogOffsets[$Path] = $off; return $res }
        $buf = New-Object byte[] $toRead
        $got = 0
        while ($got -lt $toRead) {
            $n = $fs.Read($buf, $got, ($toRead - $got))
            if ($n -le 0) { break }
            $got += $n
        }
        $text = [System.Text.Encoding]::UTF8.GetString($buf, 0, $got)
        $bomBytes = 0
        if ($off -eq 0 -and $text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1); $bomBytes = 3 }
        $nl = $text.LastIndexOf("`n")
        if ($nl -lt 0) {
            # No complete line yet; leave the offset untouched so the partial line is retried.
            $script:LogOffsets[$Path] = $off
            return $res
        }
        $complete = $text.Substring(0, $nl + 1)
        $rawLines = @($complete -split "`n")
        if ($rawLines.Count -gt 0 -and $rawLines[$rawLines.Count - 1] -eq '') { $rawLines = $rawLines[0..($rawLines.Count - 2)] }
        $take = [Math]::Min($MaxLines, $rawLines.Count)
        $picked = @()
        for ($k = 0; $k -lt $take; $k++) { $picked += (Strip-Ansi $rawLines[$k]) }
        $consumedText = ''
        for ($k = 0; $k -lt $take; $k++) { $consumedText += ($rawLines[$k] + "`n") }
        $script:LogOffsets[$Path] = $off + [int64]$bomBytes + [int64][System.Text.Encoding]::UTF8.GetByteCount($consumedText)
        $res.lines = $picked
        $res.consumed = $take
        return $res
    } catch {
        Write-HubLog ("log read failed for ${Path}: " + $_.Exception.Message)
        return $res
    } finally {
        if ($null -ne $fs) { try { $fs.Dispose() } catch { } }
    }
}

function Read-LogTail {
    # Last $MaxLines complete lines of a file (used by /perf and /rawlog).
    param([string]$Path, [int]$MaxLines)
    $out = @()
    if (-not (Test-Path -LiteralPath $Path)) { return $out }
    $fs = $null
    try {
        $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $len = $fs.Length
        if ($len -le 0) { return $out }
        $window = [int][Math]::Min($len, [int64]1048576)
        [void]$fs.Seek(($len - $window), [System.IO.SeekOrigin]::Begin)
        $buf = New-Object byte[] $window
        $got = 0
        while ($got -lt $window) {
            $n = $fs.Read($buf, $got, ($window - $got))
            if ($n -le 0) { break }
            $got += $n
        }
        $text = [System.Text.Encoding]::UTF8.GetString($buf, 0, $got)
        if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
        $lines = @($text -split "`n")
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1] -eq '') { $lines = $lines[0..($lines.Count - 2)] }
        if ($lines.Count -gt $MaxLines) { $lines = $lines[($lines.Count - $MaxLines)..($lines.Count - 1)] }
        foreach ($l in $lines) { $out += (Strip-Ansi $l) }
        return $out
    } catch {
        Write-HubLog ("log tail failed for ${Path}: " + $_.Exception.Message)
        return $out
    } finally {
        if ($null -ne $fs) { try { $fs.Dispose() } catch { } }
    }
}

function Get-PerfKind {
    param([string]$Line)
    if ($Line -match '^\s*dit_load\b')                { return 'dit_load' }
    if ($Line -match '^\s*schedule\b')                { return 'schedule' }
    if ($Line -match '^\s*codecs\b' -or $Line -match 'preload_codecs degraded') { return 'codecs' }
    # Encoder / decoder stage lines are matched by their literal token so the UI can
    # key on exactly what the engine printed (text_encode, ref_encode, vae_decode ...).
    $enc = [regex]::Match($Line, '^\s*((?:text|ref|image|clip|prompt)_encode)\b')
    if ($enc.Success) { return $enc.Groups[1].Value }
    if ($Line -match '^\s*vae_decode\b')               { return 'vae_decode' }
    if ($Line -match '^\s*vae_encode\b')               { return 'vae_encode' }
    if ($Line -match '(?i)out of memory' -or $Line -match '(?i)\berror')        { return 'error' }
    if ($Line -match '\[tela:perf\]')                 { return 'perf' }
    if ($Line -match 'out=' -or $Line -match '(?i)\bdone\b') { return 'done' }
    return $null
}

function Get-PerfEvents {
    param([string[]]$Lines)
    $events = @()
    foreach ($line in $Lines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $kind = Get-PerfKind $line
        if ($null -eq $kind) { continue }
        $t = $null
        $m1 = $script:StampRx1.Match($line)
        $m2 = $script:StampRx2.Match($line)
        if ($m1.Success) { $t = $m1.Groups[1].Value } elseif ($m2.Success) { $t = $m2.Groups[1].Value }
        $kv = [ordered]@{}
        foreach ($mm in $script:KvRx.Matches($line)) {
            $key = $mm.Groups[1].Value
            $val = $mm.Groups[2].Value
            # A value at the end of a parenthesised clause swallows the closing ')'
            # (total_gib=18.00)). Keep balanced groups such as s0=(1.0000,1.0000).
            if ($val.Length -gt 1 -and $val -notmatch '^["(\[]' -and $val.EndsWith(')')) { $val = $val.TrimEnd(')') }
            if (-not $kv.Contains($key)) { $kv[$key] = $val }
        }
        $events += [ordered]@{ t = $t; kind = $kind; raw = $line; kv = $kv }
    }
    return $events
}

# ------------------------------------------------------------------ file streaming
function Send-FileRanged {
    param($Ctx, [string]$Path, [string]$ContentType)
    $res = $Ctx.Response
    $fi = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $fi) { Send-Error $Ctx 404 'not_found' 'no such file'; return }
    $size = [int64]$fi.Length
    $res.AddHeader('Accept-Ranges', 'bytes')
    $start = [int64]0
    $end = ($size - 1)
    $status = 200
    $range = $Ctx.Request.Headers['Range']
    if (-not [string]::IsNullOrWhiteSpace($range)) {
        $m = [regex]::Match($range, 'bytes=(\d*)-(\d*)')
        if ($m.Success) {
            $s = $m.Groups[1].Value
            $e = $m.Groups[2].Value
            if ($s -eq '' -and $e -ne '') {
                $start = [Math]::Max([int64]0, $size - [int64]$e)
                $end = $size - 1
            } elseif ($s -ne '') {
                $start = [int64]$s
                if ($e -ne '') { $end = [int64]$e }
                if ($end -gt ($size - 1)) { $end = $size - 1 }
            }
            if ($start -gt $end -or $start -ge $size) {
                $res.AddHeader('Content-Range', ('bytes */{0}' -f $size))
                Send-Error $Ctx 416 'range_not_satisfiable' ('no bytes in range for a {0}-byte file' -f $size)
                return
            }
            $status = 206
        }
    }
    $len = ($end - $start + 1)
    $fs = $null
    try {
        $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        [void]$fs.Seek($start, [System.IO.SeekOrigin]::Begin)
        $res.StatusCode = $status
        $res.ContentType = $ContentType
        if ($status -eq 206) { $res.AddHeader('Content-Range', ('bytes {0}-{1}/{2}' -f $start, $end, $size)) }
        $res.ContentLength64 = $len
        if ($Ctx.Request.HttpMethod -eq 'HEAD') { return }   # headers only, no entity body
        $chunk = New-Object byte[] 65536
        $remaining = $len
        while ($remaining -gt 0) {
            $want = [int][Math]::Min($remaining, [int64]$chunk.Length)
            $got = $fs.Read($chunk, 0, $want)
            if ($got -le 0) { break }
            $res.OutputStream.Write($chunk, 0, $got)
            $remaining -= $got
        }
    } catch {
        # A video element that queued a dozen thumbnails in front of this one closes the
        # socket while we are still writing; HttpListener then reports the connection as gone
        # ("The specified network name is no longer available"). That is a cancelled request,
        # not a sidecar fault, and it used to flood hub-server.log - so collapse a burst into
        # one line and never write an error envelope once bytes are on the wire.
        $msg = $_.Exception.Message
        if ($msg -match 'network name is no longer available|connection (is )?aborted|already closed|abort') {
            $script:AbortCount++
            if (((Get-Date) - $script:AbortLast).TotalSeconds -gt 15.0) {
                Write-HubLog ("file stream cancelled by the browser for ${Path} (this collapse covers the last $($script:AbortCount) cancelled thumbnail/seek requests)")
                $script:AbortLast = Get-Date
                $script:AbortCount = 0
            }
        } else {
            Write-HubLog ("file stream failed for ${Path}: " + $msg)
        }
    } finally {
        if ($null -ne $fs) { try { $fs.Dispose() } catch { } }
    }
}

# ------------------------------------------------------------------ routing
function Handle-Request {
    param($Ctx)
    $req = $Ctx.Request
    $res = $Ctx.Response
    $res.AddHeader('Access-Control-Allow-Origin', '*')
    $res.AddHeader('Access-Control-Allow-Methods', 'GET, HEAD, POST, OPTIONS')
    $res.AddHeader('Access-Control-Allow-Headers', 'Content-Type, X-Request-Id')
    $res.AddHeader('Cache-Control', 'no-store')

    $method = $req.HttpMethod
    $path = $req.Url.AbsolutePath
    if ($path.Length -gt 1 -and $path.EndsWith('/')) { $path = $path.TrimEnd('/') }
    $key = $path.ToLowerInvariant()

    if ($method -eq 'OPTIONS') {
        $res.StatusCode = 204
        $res.ContentLength64 = 0
        return
    }
    Pump-ImageJob

    if ($method -eq 'POST' -and ($key -eq '/image/render' -or $key -eq '/upscale/run' -or $key -eq '/upscale/studio' -or $key -eq '/upscale/upload' -or $key -eq '/gpu/free')) {
        # POST routes; their bodies (JSON, or raw file bytes for /upscale/upload) are read inside the case. Everything else GET/HEAD.
        # /gpu/free is POST because it is destructive; it takes no body.
    } elseif ($method -ne 'GET' -and $method -ne 'HEAD') {
        # HEAD is routed like GET; Send-Body/Send-FileRanged suppress the entity body.
        Send-Error $Ctx 405 'method_not_allowed' ("no route for $method $path")
        return
    }

    switch ($key) {
        '/' {
            if (Test-Path -LiteralPath $HtmlFile) {
                $html = Get-Content -LiteralPath $HtmlFile -Raw -Encoding UTF8
                Send-Body $Ctx ([System.Text.Encoding]::UTF8.GetBytes($html)) 'text/html; charset=utf-8' 200
            } else {
                Send-Text $Ctx ("tela hub sidecar v$HubVersion is running on port $Port, but the UI file is absent:`r`n" +
                                "expected $HtmlFile`r`n`r`n" +
                                "API endpoints: /healthz /start?profile=dedicated|lite /stop /log?since=0 /perf /outputs /outputs/file?i=0 /outputs/file?name=x.mp4 /outputs/open?i=0 /outputs/folder /outputs/ingest?job=<id>&name=<base> /image/render(POST) /image/status /image/cancel /upscale/run(POST body src,upscaler,name) /doctor /disk /rawlog`r`n" +
                                "Upscale studio: /upscale/engines /upscale/upload(POST raw bytes, ?name=) /upscale/probe?name=|path= /upscale/pick /upscale/pick/result /uploads/file?name= /local/file?path= /upscale/studio(POST) /upscale/studio/status /upscale/studio/cancel`r`n" +
                                "The engine API itself is served directly by tela.exe on http://127.0.0.1:$EnginePort (CORS open).") 200
            }
            return
        }
        '/healthz' {
            $pidv = Get-EnginePid
            # the card is measured here only while serve is down (its /health is the better source
            # while it runs), so the hot path keeps the timing it always had
            $gpu = $null
            if ($null -eq $pidv) { $gpu = Get-GpuProbe }
            Send-Json $Ctx ([ordered]@{
                ok          = $true
                serve_up    = ($null -ne $pidv)
                serve_pid   = $pidv
                profile     = $script:Profile
                started_at  = $script:StartedAt
                hub_version = $HubVersion
                # Where this install actually keeps its data - the page renders its paths from
                # these instead of assuming a drive letter, so they must stay in the payload.
                home        = $TelaHome
                models_dir  = $ModelsDir
                output_dir  = $OutputDir
                spill_dir   = $SpillDir
                uploads_dir = $UploadDir
                logs_dir    = $LogsDir
                ffmpeg      = $(if ($HaveFfmpeg) { $FfmpegExe } else { $null })
                comfy       = $(if (Test-Path -LiteralPath $ComfyMain) { $ComfyHome } else { $null })
                default_profile = $DefaultProfile
                gpu_free_mb  = $(if ($null -ne $gpu) { $gpu.free_mb } else { $null })
                gpu_total_mb = $(if ($null -ne $gpu) { $gpu.total_mb } else { $null })
            })
            return
        }
        '/start' {
            $prof = $req.QueryString['profile']
            if ([string]::IsNullOrWhiteSpace($prof)) { $prof = $DefaultProfile }
            $prof = $prof.ToLowerInvariant()
            if (-not $Profiles.Contains($prof)) {
                Send-Error $Ctx 400 'invalid_profile' ('unknown profile ''' + $prof + '''; use ' + ($script:ProfileNames -join ', '))
                return
            }
            $existing = Get-EnginePid
            if ($null -ne $existing) {
                # Never run two engines at once: that OOMed the GPU before.
                Write-HubLog "start refused: engine already running (pid $existing)"
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'already running'; pid = $existing }) 200
                return
            }
            $ramFreeMb = Get-FreeRamMb
            $vramFreeMb = Get-FreeVramMb
            $budgetGb = [double]$Profiles[$prof].ram_gb
            $warning = $null
            if ($null -ne $ramFreeMb) {
                $ramFreeGb = $ramFreeMb / 1024.0
                if ($ramFreeGb -lt $budgetGb) {
                    $warning = ('host RAM free {0} GB < budget {1} GB; expect weight_spill / degraded residency' -f ([math]::Round($ramFreeGb, 2)), $budgetGb)
                }
            }
            $r = Start-EngineProcess -ProfileName $prof
            if (-not $r.ok) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $r.error }) 500
                return
            }
            $body = [ordered]@{ ok = $true; pid = $r.pid; profile = $r.profile }
            if ($null -ne $warning) { $body.warning = $warning }
            if ($null -ne $ramFreeMb)  { $body.ram_free_mb  = [math]::Round($ramFreeMb, 0) }
            if ($null -ne $vramFreeMb) { $body.vram_free_mb = [math]::Round($vramFreeMb, 0) }
            if ($null -ne $warning) { Write-HubLog ('start warning: ' + $warning) }
            Send-Json $Ctx $body
            return
        }
        '/stop' {
            $n = Stop-EngineAll
            $script:Profile = 'none'
            $script:StartedAt = $null
            # also release a ComfyUI WE started; one adopted from the user's own launch is left up
            # (Stop-ComfyEngine decides that from its own ownership record, not a stale pid file)
            $ck = @(Stop-ComfyEngine)
            Send-Json $Ctx ([ordered]@{ ok = $true; stopped = $n; comfy_stopped = @($ck) })
            return
        }
        '/comfy/stop' {
            $k = @(Stop-ComfyEngine -TakeAdopted)
            Write-HubLog ("comfy: /comfy/stop killed " + $k.Count + " process(es)")
            Send-Json $Ctx ([ordered]@{ ok = $true; killed = @($k) })
            return
        }
        '/gpu/free' {
            # The header's Free GPU button. Everything that can hold the card goes: tela serve, and
            # ComfyUI including one the user launched by hand - pressing this IS that request, and
            # without it the hub has no answer to "serve will not start because a sidecar owns the
            # GPU". A still render in flight is refused instead of silently destroyed.
            # The method gate above only lists the routes that MAY take POST, it does not forbid GET,
            # and nothing this destructive should be triggerable by a stray request - so POST only.
            if ($method -ne 'POST') { Send-Error $Ctx 405 'method_not_allowed' 'POST /gpu/free only'; return }
            if ($script:ImgJob.state -eq 'running') {
                Send-Error $Ctx 409 'job_running' 'a still render is running - press Stop render first, then Free GPU'
                return
            }
            $before = Get-FreeVramMb
            $serve  = @(Stop-EngineAll)
            $script:Profile   = 'none'
            $script:StartedAt = $null
            $comfy  = @(Stop-ComfyEngine -TakeAdopted)
            $note   = 'nothing to wait for'
            if ($null -eq $before) {
                $note = Wait-GpuRelease
            } else {
                $note = Wait-GpuRelease -BaselineMb ([int]$before) -MaxMs 15000
            }
            $after = Get-FreeVramMb
            $probe = Get-GpuProbe -TtlSec 0
            $freed = $null
            if ($null -ne $before -and $null -ne $after) { $freed = [int]($after - $before) }
            $comfyTxt = '0'
            if (@($comfy).Count) { $comfyTxt = (@($comfy) -join ',') }
            Write-HubLog ('gpu/free: serve stopped=' + @($serve).Count + ' comfy killed=' + $comfyTxt + ' - ' + $note)
            Send-Json $Ctx ([ordered]@{
                ok             = $true
                serve_stopped  = @($serve).Count
                comfy_killed   = @($comfy)
                vram_free_mb   = $(if ($null -ne $after) { [int]$after } else { $null })
                vram_total_mb  = $(if ($null -ne $probe) { $probe.total_mb } else { $null })
                freed_mb       = $freed
                note           = $note
            })
            return
        }
        '/log' {
            Watch-ServeStartup
            Test-LogTruncation
            $sinceRaw = $req.QueryString['since']
            $since = 0
            if (-not [string]::IsNullOrWhiteSpace($sinceRaw)) { [void][int]::TryParse($sinceRaw.Trim(), [ref]$since) }
            if ($since -le 0) {
                # since=0 means "replay from the beginning"
                foreach ($log in @($StderrLog, $StdoutLog)) { $script:LogOffsets[$log] = 0 }
                $script:LogNext = 0
            }
            $lines = @()
            $budget = 400
            foreach ($log in @($StderrLog, $StdoutLog)) {
                if ($budget -le 0) { break }
                $d = Read-LogDelta -Path $log -MaxLines $budget
                if ($d.lines.Count -gt 0) {
                    foreach ($l in $d.lines) { $lines += $l }
                    $script:LogNext += $d.consumed
                    $budget -= $d.consumed
                }
            }
            Send-Json $Ctx ([ordered]@{
                lines      = @($lines)
                next       = $script:LogNext
                total      = $script:LogNext
                engine_log = $StderrLog
            })
            return
        }
        '/imagemodels' {
            # What the page renders its model dropdown from, plus an honest readiness report:
            # a model is unusable if its weights/template are missing, and the page says so
            # instead of letting the user pick something that can only fail at Generate time.
            $tpl = Test-Path -LiteralPath $QwenTemplate
            $comfyInstalled = ((Test-Path -LiteralPath $ComfyPy) -and (Test-Path -LiteralPath $ComfyMain))
            $comfyLive = $false
            if ($tpl -and $comfyInstalled) { $comfyLive = Test-ComfyAlive }
            # A ComfyUI the HUB spawned is ours - a tela CLI still (H3-Image) can shut it down to get
            # the card. One the user started from their own launcher is not ours to kill, so a tela
            # still pointed at it can only earn the 409 from /image/render, plus ~35 s of weight
            # reload on the way to it. Say so HERE, where the dropdown can gray that row out.
            $comfyOurs = $false
            if ($comfyLive -and (Test-Path -LiteralPath $ComfyPidFile)) {
                $minePid = 0
                $pidRaw = try { ((Get-Content -LiteralPath $ComfyPidFile -Raw) -as [string]).Trim() } catch { '' }
                if ([int]::TryParse($pidRaw, [ref]$minePid)) {
                    $comfyOurs = ($null -ne (Get-Process -Id $minePid -ErrorAction SilentlyContinue))
                }
            }
            $gpuHeld = ($comfyLive -and -not $comfyOurs)
            $gpuHeldWhy = ("ComfyUI is holding the GPU on :$ComfyPort and was not started by this hub, so a tela CLI still cannot get the card - close that ComfyUI or press Free GPU, or pick Qwen Image 2.1 Turbo, which renders on it")
            $roots = @(Get-ComfyModelRoots)
            $items = @()
            foreach ($k in $ImageModels.Keys) {
                $m = $ImageModels[$k]
                $ready = $true; $why = ''
                if ($m.backend -eq 'comfy') {
                    # per-model, not global: a missing G: drive must not mark the C:-only z-image unusable
                    $tplPath = $(if ($m.ContainsKey('template')) { [string]$m.template } else { '' })
                    $missing = @()
                    foreach ($f in $m.files) { if (-not (Resolve-ComfyModelFile $f)) { $missing += (Split-Path -Leaf $f) } }
                    if (-not $comfyInstalled) {
                        # same lesson as /image/render: the dropdown used to say "not found" and leave
                        # the user to guess what that meant and what to do.
                        $ready = $false
                        $why = ("ComfyUI is not installed on this PC and the image buttons need it - see docs\INSTALL.md section 10, or point COMFY_HOME / comfy-home.txt at where it lives (looked under $ComfyHome)")
                    }
                    elseif ([string]::IsNullOrWhiteSpace($tplPath) -or -not (Test-Path -LiteralPath $tplPath)) {
                        $ready = $false; $why = 'graph for this model is not wired in the hub yet'
                    }
                    elseif ($missing.Count -gt 0) {
                        $ready = $false
                        # name the folders it searched: "missing weights" alone sent people off to
                        # re-download 7 GB files that were already on disk under another drive letter
                        $why = ('missing weights: ' + ($missing -join ', ') + ' (looked in: ' + ($roots -join ', ') + ')')
                    }
                } else {
                    if ($null -eq (Get-ImageCheckpoint)) { $ready = $false; $why = "no image checkpoint under $ModelsDir" }
                    elseif ($gpuHeld) { $ready = $false; $why = $gpuHeldWhy }
                }
                $items += [ordered]@{
                    id = $k; label = $m.label; backend = $m.backend
                    steps = [int]$m.steps; cfg = [double]$m.cfg
                    sampler = $(if ($m.ContainsKey('sampler')) { [string]$m.sampler } else { '' })
                    note = $(if ($m.ContainsKey('note')) { [string]$m.note } else { '' })
                    verified = $(if ($m.ContainsKey('verified')) { [bool]$m.verified } else { $false })
                    # The control set the page draws from - a row without an explicit
                    # params table gets the full CLI set so a new model never arrives crippled.
                    params = $(if ($m.ContainsKey('params')) { $m.params } else { @{ steps = 'free'; cfg = $true; sampler = $true; upscale = $true; tier = $true; adv = $true } })
                    default = [bool]$m.default; ready = $ready; why = $why
                }
            }
            Send-Json $Ctx ([ordered]@{
                ok = $true; default = $DefaultImageModel; models = $items
                comfy = [ordered]@{ installed = $comfyInstalled; running = $comfyLive; ours = $comfyOurs; gpu_held = $gpuHeld; gpu_held_why = $gpuHeldWhy; port = $ComfyPort; models_root = $ComfyModelsG; models_roots = $roots; template = $tpl }
            })
            return
        }
        '/perf' {
            Test-LogTruncation
            $lines = @()
            foreach ($log in @($StderrLog, $StdoutLog)) {
                foreach ($l in (Read-LogTail -Path $log -MaxLines 1500)) { $lines += $l }
            }
            $events = @(Get-PerfEvents -Lines $lines)
            $shown = $events
            if ($shown.Count -gt 300) { $shown = $shown[($shown.Count - 300)..($shown.Count - 1)] }
            $last50 = @($events)
            if ($last50.Count -gt 50) { $last50 = $last50[($last50.Count - 50)..($last50.Count - 1)] }
            Send-Json $Ctx ([ordered]@{ events = @($shown); last_50 = $last50; engine_log = $StderrLog })
            return
        }
        '/outputs' {
            $list = @(Get-OutputListing -Force)
            Send-Json $Ctx ([ordered]@{ files = @($list); dir = $OutputDir })
            return
        }
        '/outputs/file' {
            # ?name=<bare file name> is the stable handle. ?i=<n> still works, but it resolves
            # against the CACHED listing: a fresh rescan here would shift every index the page
            # was just given (a new render lands at i=0 and the whole grid streams the wrong file).
            $name = $null
            $rawName = $req.QueryString['name']
            if (-not [string]::IsNullOrWhiteSpace($rawName)) {
                $want = $rawName.Trim()
                $cand = [System.IO.Path]::GetFileName($want)
                $extN = [System.IO.Path]::GetExtension($cand).ToLowerInvariant()
                if ($cand -ne $want -or [string]::IsNullOrWhiteSpace($cand) -or $cand -eq '.' -or $cand -eq '..' -or
                    -not $script:OutExtMime.ContainsKey($extN)) {
                    Send-Error $Ctx 400 'invalid_name' ('name must be a bare file name in the output folder with one of: ' + (($script:OutExtMime.Keys | Sort-Object) -join ' '))
                    return
                }
                $name = $cand
            } else {
                $idx = -1
                $raw = $req.QueryString['i']
                if ([string]::IsNullOrWhiteSpace($raw) -or -not [int]::TryParse($raw.Trim(), [ref]$idx)) {
                    Send-Error $Ctx 400 'invalid_index' 'i=<0-based index> or name=<file name> is required'
                    return
                }
                $list = @(Get-OutputListing)
                if ($idx -lt 0 -or $idx -ge $list.Count) {
                    Send-Error $Ctx 404 'not_found' ("index $idx is out of range (0..$($list.Count - 1))")
                    return
                }
                $name = [string]$list[$idx].name
                if ([string]::IsNullOrWhiteSpace($name)) {
                    Send-Error $Ctx 404 'not_found' ("index $idx resolved to no file name")
                    return
                }
            }
            $rootFull = [System.IO.Path]::GetFullPath($OutputDir).TrimEnd('\')
            $full = [System.IO.Path]::GetFullPath((Join-Path $rootFull $name))   # name is a bare leaf; verified anyway
            if (-not $full.StartsWith($rootFull + '\')) {
                Send-Error $Ctx 400 'invalid_name' 'refusing to stream outside the output folder'
                return
            }
            if (-not (Test-Path -LiteralPath $full)) {
                Send-Error $Ctx 404 'not_found' "file '$name' is gone"
                return
            }
            $ext = [System.IO.Path]::GetExtension($name).ToLowerInvariant()
            $mime = 'application/octet-stream'
            if ($script:OutExtMime.ContainsKey($ext)) { $mime = $script:OutExtMime[$ext] }
            $res.AddHeader('Content-Disposition', ('inline; filename="{0}"' -f $name))
            # Rendered files are never rewritten, so let the browser keep the bytes it already
            # pulled instead of re-streaming a 20 MB mp4 on every re-watch.
            $res.Headers.Set('Cache-Control', 'public, max-age=86400')
            Send-FileRanged $Ctx $full $mime
            return
        }
        '/outputs/open' {
            $idx = -1
            $raw = $req.QueryString['i']
            if ([string]::IsNullOrWhiteSpace($raw) -or -not [int]::TryParse($raw.Trim(), [ref]$idx)) {
                Send-Error $Ctx 400 'invalid_index' 'i=<0-based index> is required'
                return
            }
            $list = @(Get-OutputListing)   # cached, so i means the same file it meant in /outputs
            if ($idx -lt 0 -or $idx -ge $list.Count) {
                Send-Error $Ctx 404 'not_found' ("index $idx is out of range (0..$($list.Count - 1))")
                return
            }
            $full = Join-Path $OutputDir ([string]$list[$idx].name)
            if ([string]::IsNullOrWhiteSpace([string]$list[$idx].name)) {
                Send-Error $Ctx 404 'not_found' ("index $idx resolved to no file name")
                return
            }
            try {
                Invoke-Item -LiteralPath $full -ErrorAction Stop
                Write-HubLog "opened $($list[$idx].name) with the OS viewer"
                Send-Json $Ctx ([ordered]@{ ok = $true; path = $full })
            } catch {
                Write-HubLog ('Invoke-Item failed: ' + $_.Exception.Message)
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $_.Exception.Message; path = $full }) 500
            }
            return
        }
        '/outputs/folder' {
            # "Where did the mp4 go?" - open the folder Tela writes to ($TELA_OUTPUT_DIR).
            try {
                Invoke-Item -LiteralPath $OutputDir -ErrorAction Stop
                Write-HubLog "opened the output folder $OutputDir in Explorer"
                Send-Json $Ctx ([ordered]@{ ok = $true; dir = $OutputDir })
            } catch {
                Write-HubLog ('opening the output folder failed: ' + $_.Exception.Message)
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $_.Exception.Message; dir = $OutputDir }) 500
            }
            return
        }
        '/outputs/ingest' {
            # A completed serve job's file lives in %TEMP%\tela_serve_<pid>_<n>\<id>.<ext> and is
            # deleted ~1 h after creation (expires_at); it NEVER lands in $OutputDir on its own.
            # The page calls this right after a job completes so the render survives in the
            # output folder (History, Explorer, /outputs/file) past the engine TTL.
            $raw = $req.QueryString['job']
            if ([string]::IsNullOrWhiteSpace($raw)) { $raw = $req.QueryString['id'] }
            $job = $(if ($null -ne $raw) { $raw.Trim() } else { '' })
            if ($job -notmatch '^[A-Za-z0-9_-]{4,96}$') {
                Send-Error $Ctx 400 'invalid_job' 'job=<id> is required (4-96 chars: letters, digits, underscore, dash)'
                return
            }
            if ($null -eq (Get-EnginePid)) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'engine is not running - its %TEMP% job files may already be gone' }) 503
                return
            }
            $dest = $null
            try {
                $urlBase = "http://127.0.0.1:$EnginePort/v1/videos/$job"
                try {
                    $jobJson = Invoke-RestMethod -Uri $urlBase -Method Get -TimeoutSec 10 -ErrorAction Stop
                } catch {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = ("engine GET /v1/videos/$job failed (job gone or engine down): " + $_.Exception.Message) }) 502
                    return
                }
                if ([string]$jobJson.status -ne 'completed') {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = "job $job is '$($jobJson.status)', not completed" }) 409
                    return
                }
                $ext = '.mp4'
                if ([int]$jobJson.frames -eq 1) { $ext = '.png' }   # frames:1 image jobs are written as png
                if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
                # optional &name=<base>: the page sends the file name it wants (default pattern
                # h3vid_<mode>_<WxH>_<sampler>_<seed>, or whatever the user typed). Extension stays
                # engine-derived; unsafe characters reject back to the job-id name.
                $rawN = $req.QueryString['name']
                $baseName = $(if ($null -ne $rawN) { ([string]$rawN).Trim() } else { '' })
                $custom = ($baseName -match '^[A-Za-z0-9_-]{3,80}$')
                if ($custom) {
                    $dest = Join-Path $OutputDir ($baseName + $ext)
                    for ($i = 2; $i -le 30; $i++) {
                        if (-not ((Test-Path -LiteralPath $dest) -and ((Get-Item -LiteralPath $dest).Length -gt 0))) { break }
                        $dest = Join-Path $OutputDir ($baseName + '_' + $i + $ext)
                    }
                } else {
                    $dest = Join-Path $OutputDir ($job + $ext)
                    if ((Test-Path -LiteralPath $dest) -and ((Get-Item -LiteralPath $dest).Length -gt 0)) {
                        $fi = Get-Item -LiteralPath $dest
                        Write-HubLog "ingest: $job already in the output folder ($($fi.Length) bytes)"
                        Send-Json $Ctx ([ordered]@{ ok = $true; already = $true; name = $fi.Name; dir = $OutputDir; bytes = $fi.Length })
                        return
                    }
                }
                $tmp = "$dest.partial"
                Invoke-WebRequest -Uri "$urlBase/content" -OutFile $tmp -TimeoutSec 300 -UseBasicParsing -ErrorAction Stop
                if (-not (Test-Path -LiteralPath $tmp) -or ((Get-Item -LiteralPath $tmp).Length -le 0)) { throw 'engine served 0 bytes' }
                Move-Item -LiteralPath $tmp -Destination $dest -Force
                $fi = Get-Item -LiteralPath $dest
                $script:OutCache = @{ ts = [datetime]::MinValue; list = $script:OutCache.list }   # force a fresh listing next call
                Write-HubLog "ingest: saved $job -> $dest ($($fi.Length) bytes)"
                Send-Json $Ctx ([ordered]@{ ok = $true; name = $fi.Name; dir = $OutputDir; bytes = $fi.Length })
            } catch {
                if ($dest) { try { Remove-Item -LiteralPath "$dest.partial" -Force -ErrorAction SilentlyContinue } catch { } }
                Write-HubLog ('ingest failed for ' + $job + ': ' + $_.Exception.Message)
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $_.Exception.Message }) 502
            }
            return
        }
        '/image/render' {
            if ($script:ImgJob.state -eq 'running') {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = ('a sidecar CLI job is already running (' + $script:ImgJob.kind + ': ' + $script:ImgJob.outName + ')'); name = $script:ImgJob.outName }) 409
                return
            }
            $o = $null
            try { $o = (Read-PostBody $req) | ConvertFrom-Json } catch { $o = $null }
            if ($null -eq $o) { Send-Error $Ctx 400 'bad_json' 'POST body must be a JSON object (prompt, size, steps, cfg, seed, sampler, input_reference?)'; return }
            $prompt = if ($null -ne $o.prompt) { ([string]$o.prompt).Trim() } else { '' }
            if ($prompt.Length -lt 3) { Send-Error $Ctx 400 'bad_prompt' 'prompt is required (3+ characters)'; return }
            $wh = if ($null -ne $o.size) { ([string]$o.size).Trim() } else { '960x960' }
            if ($wh -notmatch '^\d{2,4}x\d{2,4}$') { Send-Error $Ctx 400 'bad_size' 'size must be WxH, e.g. 960x960'; return }
            $pW = [int](($wh -split 'x')[0]); $pH = [int](($wh -split 'x')[1])
            if ($pW % 32 -ne 0 -or $pH % 32 -ne 0 -or $pW -lt 256 -or $pH -lt 256 -or $pW -gt 2048 -or $pH -gt 2048) {
                Send-Error $Ctx 400 'bad_size' 'both sides must be multiples of 32 within 256..2048 (engine size rule)'
                return
            }
            # ---- model routing: qwen 2.1 goes to ComfyUI, h3-image keeps the tela CLI ----
            $modelId = if ($null -ne $o.model) { ([string]$o.model).Trim().ToLowerInvariant() } else { $DefaultImageModel }
            if ($modelId -eq 'h3' -or $modelId -eq 'h3-image') { $modelId = 'h3image' }
            if (-not $ImageModels.Contains($modelId)) {
                Send-Error $Ctx 400 'bad_model' ("model must be one of: " + ($ImageModels.Keys -join ', ') + " (got '$modelId')")
                return
            }
            $mSpec = $ImageModels[$modelId]
            if ($mSpec.backend -eq 'comfy') {
                # turbo wants its verified sigma ladder; the steps slider picks the fast or full
                # ladder rather than a KSampler "steps" int, because these graphs have none
                $qSteps = [int]$mSpec.steps
                if ($null -ne $o.steps) { $sv2 = 0; if ([int]::TryParse([string]$o.steps, [ref]$sv2) -and $sv2 -ge 1 -and $sv2 -le 120) { $qSteps = $sv2 } }
                $qSigmas = [string]$mSpec.sigmas
                if ($modelId -eq 'qwen21_turbo' -and $qSteps -le 4) { $qSigmas = $QwenSigmasTurbo4; $qSteps = 4 }
                # cfg is pinned to 1.0 on turbo: that is what was verified; other values are untested
                $qCfg = [double]$mSpec.cfg
                if ($null -ne $o.cfg -and $modelId -ne 'qwen21_turbo') { $cv2 = [double]0; if ([double]::TryParse([string]$o.cfg, [ref]$cv2) -and $cv2 -ge 0.0 -and $cv2 -le 20.0) { $qCfg = $cv2 } }
                $qSampler = if ($mSpec.ContainsKey('sampler')) { [string]$mSpec.sampler } else { 'euler' }
                # graphs that count steps instead of reading a sigma ladder (z-image, flux-2)
                $qSched = if ($mSpec.ContainsKey('scheduler')) { [string]$mSpec.scheduler } else { '' }
                $qShift = if ($mSpec.ContainsKey('shift')) { [double]$mSpec.shift } else { 3.0 }
                $qTpl = if ($mSpec.ContainsKey('template')) { [string]$mSpec.template } else { $QwenTemplate }
                # one graph can serve two weight builds (z-image fp8 + bf16); the row says which
                $qUnet = if ($mSpec.ContainsKey('unet')) { [string]$mSpec.unet } else { '' }
                $qSeed = [long]-1
                if ($null -ne $o.seed) { $dv2 = [long]0; if ([long]::TryParse([string]$o.seed, [ref]$dv2)) { $qSeed = $dv2 } }
                if ($qSeed -lt 0) { $qSeed = [long](Get-Random -Maximum 999999) }
                # the tela --upscaler flag does not exist on this path; refusing beats silently dropping it
                $qUp = if ($null -ne $o.upscaler) { ([string]$o.upscaler).Trim().ToLowerInvariant() } else { '' }
                if ($qUp -and $qUp -ne 'off') {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = ("chained upscaler ('$qUp') is only wired for H3-Image today - switch model to H3-Image, or upscale the finished $modelId file from the Upscale studio") }) 400
                    return
                }
                if ($script:ImgJob.state -eq 'running') {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = ('a render is already running (' + $script:ImgJob.kind + ')'); name = $script:ImgJob.outName }) 409
                    return
                }
                $qOutWh = $wh
                $qName = 'img_' + $modelId + '_' + $qOutWh + '_' + $qSeed + '.png'
                if ($null -ne $o.name) {
                    $qn = (([string]$o.name).Trim() -replace '[^A-Za-z0-9_-]', '')
                    if ($qn.Length -ge 3) { $qName = $qn + '.png' }
                }
                if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
                $qDest = Join-Path $OutputDir $qName
                $qStem = [System.IO.Path]::GetFileNameWithoutExtension($qName)
                for ($qi = 2; $qi -le 30; $qi++) {
                    if (-not ((Test-Path -LiteralPath $qDest) -and ((Get-Item -LiteralPath $qDest).Length -gt 0))) { break }
                    $qDest = Join-Path $OutputDir ($qStem + '_' + $qi + '.png')
                }
                $qName = [System.IO.Path]::GetFileName($qDest)
                if (-not (Test-Path -LiteralPath $qTpl)) {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = ("no workflow graph for $modelId yet: " + $qTpl + " is not present - the hub will not guess a graph for it") }) 503
                    return
                }
                # Refuse a still whose engine cannot exist BEFORE the GPU is given up. The check is two
                # Test-Paths; doing it after Release-EngineForStills made every failed still press cost a
                # full stop-and-reload of serve (~35 s of weight loading) for a guaranteed 503.
                if ((-not (Test-Path -LiteralPath $ComfyPy) -or -not (Test-Path -LiteralPath $ComfyMain)) -and
                    (-not (Test-ComfyAlive)) -and ($null -eq $script:ComfyWarm)) {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = ('still-image engine unavailable: ' + (Get-ComfyMissingError)) }) 503
                    return
                }
                $qPre = Release-EngineForStills
                $eng = Start-ComfyEngineAsync
                if (-not $eng.ok -and -not $eng.warming) {
                    Restore-EngineAfterStills -PreProfile $qPre
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = ('still-image engine unavailable: ' + $eng.error) }) 503
                    return
                }
                $qStage = 'submitting to ComfyUI'
                if ($eng.warming) { $qStage = [string]$eng.stage }
                # The prompt goes in now (engine already answered) or from the pump the moment it
                # does. /image/render never blocks on a ComfyUI cold start - that wait used to
                # swallow the whole hub, which is what "engine do not start" actually was.
                $script:ImgJob = @{
                    state = 'running'; kind = 'image'; backend = 'comfy'; model = $modelId
                    proc = $null; pid = 0; prompt_id = $null
                    started = Get-Date; finished = $null; exit = $null
                    outName = $qName; dest = $qDest; error = $null
                    preProfile = $qPre; restartTried = $false; cancelled = $false
                    stage = $qStage
                    submit = @{ Prompt = $prompt; Seed = $qSeed; Width = $pW; Height = $pH; Cfg = $qCfg; Sigmas = $qSigmas;
                                Sampler = $qSampler; OutName = $qName; Dest = $qDest; PreProfile = $qPre; ModelId = $modelId;
                                TemplatePath = $qTpl; Steps = $qSteps; Scheduler = $qSched; Shift = $qShift; Unet = $qUnet }
                }
                Write-HubLog ("image render queued (comfy): model=$modelId -> $qDest ($wh steps=$qSteps cfg=$qCfg seed=$qSeed) engine=" + $(if ($eng.ok) { 'up' } else { 'cold start pid=' + $eng.pid }))
                Send-Json $Ctx ([ordered]@{
                    ok = $true; name = $qName; engine = 'comfy'; model = $modelId
                    prompt_id = $null; adopted = [bool]$eng.adopted; warming = [bool]$eng.warming
                    stage = $qStage
                    engine_stopped = ($qPre -ne ''); engine_restart = $qPre
                    steps = $qSteps; cfg = $qCfg; seed = $qSeed
                })
                return
            }
            # h3-image puts ~46 GB of weights on a 32 GB card, so a live ComfyUI (~30 GB) has to go
            # first - tela fails at preflight otherwise ("out of memory: 1.9 / 31.8 GiB free").
            # We only ever stop a ComfyUI WE started; the user's own instance gets a refusal, not
            # a surprise kill, because it may be holding work they care about.
            if (Test-ComfyAlive) {
                $comfyFreed = @(Stop-ComfyEngine)
                if (Test-ComfyAlive) {
                    Send-Json $Ctx ([ordered]@{
                        ok = $false
                        error = 'ComfyUI is still running on :8188 and holds nearly all the VRAM, so H3-Image cannot start. It was not launched by this hub, so it was left alone - stop it in that ComfyUI, or switch the model to Qwen Image 2.1 to render on it.'
                    }) 409
                    return
                }
                Write-HubLog ('comfy: stopped (pids ' + ($comfyFreed -join ',') + ') to free the GPU for h3-image')
                $gpuDeadline = (Get-Date).AddSeconds(30)
                while ((Get-Date) -lt $gpuDeadline) {
                    $fr = Get-FreeVramMb
                    if ($null -eq $fr -or [int]$fr -ge 20000) { break }
                    Start-Sleep -Milliseconds 700
                }
            }
            $steps = 25
            if ($null -ne $o.steps) { $sv = 0; if ([int]::TryParse([string]$o.steps, [ref]$sv) -and $sv -ge 1 -and $sv -le 120) { $steps = $sv } }
            $cfg = 4.5
            if ($null -ne $o.cfg) { $cv = [double]0; if ([double]::TryParse([string]$o.cfg, [ref]$cv) -and $cv -ge 0.0 -and $cv -le 20.0) { $cfg = $cv } }
            # A cfg above 1.0 needs a negative prompt or the engine exits 1 before it loads anything.
            # Empty box on a cfg of 1.0 means no flag at all, which is what that ladder wants.
            $neg = ''
            if ($null -ne $o.neg) { $neg = ([string]$o.neg).Trim() }
            if ($cfg -gt 1.0 -and $neg -eq '') { $neg = $DefaultImageNegative }
            $seed = [long]-1
            if ($null -ne $o.seed) { $dv = [long]0; if ([long]::TryParse([string]$o.seed, [ref]$dv)) { $seed = $dv } }
            if ($seed -lt 0) { $seed = [long](Get-Random -Maximum 999999) }
            $sampler = 'res_multistep'
            if ($null -ne $o.sampler) {
                $s = ([string]$o.sampler).Trim().ToLowerInvariant()
                if ($s -in @('lcm','euler','piflow','res_multistep','res_2s','er_sde','euler_ancestral','dpmpp_2m','dpmpp_2m_sde','dpmpp_3m_sde')) { $sampler = $s }
            }
            # optional chained 2x upscale in the SAME CLI run (--upscaler <ckpt>)
            $upCkpt = ''
            $upAlias = if ($null -ne $o.upscaler) { ([string]$o.upscaler).Trim().ToLowerInvariant() } else { '' }
            if ($upAlias -and $upAlias -ne 'off') {
                $spec = Get-UpscalerSpec $upAlias
                if ($null -eq $spec) { Send-Error $Ctx 400 'bad_upscaler' "upscaler must be relayvsr or seedvr2 (got '$upAlias')"; return }
                if ($spec.StartsWith('MISSING:')) {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = ("upscaler '$upAlias' weights are not downloaded: expected " + $spec.Substring(8) + (' under ' + $ModelsDir)) }) 503
                    return
                }
                $upCkpt = $spec
            }
            $ckpt = Get-ImageCheckpoint
            if ($null -eq $ckpt) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = ("no image checkpoint in $ModelsDir (expected minimax_h3_image_pruned_int8_convrot.safetensors)") }) 503
                return
            }
            # bare file names: tela resolves them by searching the model roots (same as serve)
            $teName = if ($Profiles.Contains([string]$script:Profile)) { $Profiles[[string]$script:Profile].te } else { $Profiles[$DefaultProfile].te }
            $teFile = $teName
            $outWh = $wh
            if ($upCkpt) { $outWh = (2 * $pW).ToString() + 'x' + (2 * $pH).ToString() }   # name reflects the FINAL (upscaled) size
            $outName = 'h3img_h3image_' + $outWh + '_' + $sampler + '_' + $seed + '.png'
            if ($null -ne $o.name) {
                $n = (([string]$o.name).Trim() -replace '[^A-Za-z0-9_-]', '')
                if ($n.Length -ge 3) { $outName = $n + '.png' }
            }
            if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
            $dest = Join-Path $OutputDir $outName
            $stem = [System.IO.Path]::GetFileNameWithoutExtension($outName)
            for ($i = 2; $i -le 30; $i++) {
                if (-not ((Test-Path -LiteralPath $dest) -and ((Get-Item -LiteralPath $dest).Length -gt 0))) { break }
                $dest = Join-Path $OutputDir ($stem + '_' + $i + '.png')
            }
            $outName = [System.IO.Path]::GetFileName($dest)
            # optional reference photo -> temp file -> CLI --ref (data URIs never fit a GET query)
            $refFile = $null
            if ($null -ne $o.input_reference -and ([string]$o.input_reference) -match '^data:image/(png|jpe?g|webp);base64,([A-Za-z0-9+/=]+)$') {
                $mext = $Matches[1]; if ($mext -eq 'jpg' -or $mext -eq 'jpeg') { $mext = 'jpg' } else { $mext = $Matches[1] }
                try {
                    $refBytes = [Convert]::FromBase64String($Matches[2])
                    if ($refBytes.Length -gt 12000000) { Send-Error $Ctx 400 'bad_ref' 'input_reference is larger than 12 MB'; return }
                    $refFile = Join-Path $WebuiDir ('img_ref_' + (Get-Date).ToString('yyyyMMdd_HHmmss') + '.' + $mext)
                    [System.IO.File]::WriteAllBytes($refFile, $refBytes)
                } catch {
                    Send-Error $Ctx 400 'bad_ref' 'input_reference is not a decodable base64 image data URI'
                    return
                }
            }
            # arbitrary prompt text goes through --prompt @file, never through arg quoting.
            # UTF-8 without a BOM: Windows PowerShell's Set-Content -Encoding UTF8 prefixes EF BB BF,
            # and the engine reads those three bytes as the first character of the prompt.
            try { [System.IO.File]::WriteAllText($ImgPromptFile, $prompt, (New-Object System.Text.UTF8Encoding($false))) } catch {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = ('could not write prompt file: ' + $_.Exception.Message) }) 500; return
            }
            $negFile = ''
            if ($neg -ne '') {
                try { [System.IO.File]::WriteAllText($ImgNegFile, $neg, (New-Object System.Text.UTF8Encoding($false))) } catch {
                    Send-Json $Ctx ([ordered]@{ ok = $false; error = ('could not write negative prompt file: ' + $_.Exception.Message) }) 500; return
                }
                $negFile = $ImgNegFile
            }
            # free the GPU: serve and the 21 GB image DiT do not coexist on this card
            $engPid = Get-EnginePid
            $pre = $null
            if ($null -ne $engPid) {
                $pre = $script:Profile
                if ($script:ProfileNames -notcontains $pre) { $pre = $DefaultProfile }
                Write-HubLog "image render: stopping serve (pid $engPid) so the CLI image render can use the GPU; profile '$pre' restarts automatically after"
                [void](Stop-EngineAll)
                Start-Sleep -Seconds 5
            }
            $script:ImgJob = @{
                state = 'running'; kind = 'image'; proc = $null; pid = 0
                started = Get-Date; finished = $null; exit = $null
                outName = $outName; dest = $dest; error = $null
                preProfile = $pre; restartTried = $false; cancelled = $false
            }
            try {
                $p = Start-ImageRenderProcess -PromptFile $ImgPromptFile -SizeWh $wh -Steps $steps -Cfg $cfg -Seed $seed `
                        -Sampler $sampler -Checkpoint $ckpt -TextEncoder $teFile -RefFile $refFile -Dest $dest -Upscaler $upCkpt `
                        -NegFile $negFile
                $script:ImgJob.proc = $p
                $script:ImgJob.pid = [int]$p.Id
            } catch {
                $script:ImgJob.state = 'failed'
                $script:ImgJob.error = ('could not launch tela render: ' + $_.Exception.Message)
                if ($pre) { [void](Start-EngineProcess -ProfileName $pre) }
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $script:ImgJob.error }) 500
                return
            }
            Write-HubLog ("image render: tela render pid=$($p.Id) -> $dest ($wh steps=$steps cfg=$cfg seed=$seed sampler=$sampler ref=$(if($refFile){'yes'}else{'no'}) upscaler=$(if($upCkpt){$upAlias}else{'off'}))")
            Send-Json $Ctx ([ordered]@{ ok = $true; name = $outName; pid = [int]$p.Id; engine_stopped = ($null -ne $engPid); engine_restart = $pre; upscaler = $(if ($upAlias) { $upAlias } else { 'off' }) })
            return
        }
        '/image/status' {
            $j = $script:ImgJob
            $elapsed = $null
            if ($null -ne $j.started) {
                $endv = if ($null -ne $j.finished) { $j.finished } else { Get-Date }
                $elapsed = [math]::Round(($endv - $j.started).TotalSeconds, 1)
            }
            $bytes = 0
            if ($j.dest -and (Test-Path -LiteralPath $j.dest)) { $bytes = [int64](Get-Item -LiteralPath $j.dest).Length }
            $tail = @()
            # a comfy job's story is in the ComfyUI engine log, a CLI job's in its own stderr file
            $tailPath = if ($j.backend -eq 'comfy') { $ComfyLog } else { $ImgErrLog }
            if (Test-Path -LiteralPath $tailPath) {
                $tail = @(Read-LogTail -Path $tailPath -MaxLines 12 | ForEach-Object { $_ -replace $script:AnsiRx, '' })
            }
            # engine_up means the video serve: the render's own cmd/tela process tree is excluded
            $tree = @(Get-EnginePidGraph -RootIds @([int]$j.pid))
            $others = @(Get-TelaPids | Where-Object { $tree -notcontains [int]$_ })
            Send-Json $Ctx ([ordered]@{
                ok             = $true
                state          = $j.state
                stage          = $(if ($j.stage) { [string]$j.stage } else { 'rendering' })
                kind           = $j.kind
                backend        = $(if ($j.backend) { $j.backend } else { 'tela' })
                model          = $(if ($j.model) { $j.model } else { 'h3image' })
                prompt_id      = $(if ($j.prompt_id) { [string]$j.prompt_id } else { $null })
                name           = $j.outName
                bytes          = $bytes
                error          = $j.error
                exit           = $j.exit
                elapsed_s      = $elapsed
                pid            = $j.pid
                tail           = $tail
                engine_up      = ($others.Count -gt 0)
                engine_restart = $j.preProfile
            })
            return
        }
        '/image/cancel' {
            if ($script:ImgJob.state -ne 'running') {
                Send-Json $Ctx ([ordered]@{ ok = $true; note = 'no image render is running' })
                return
            }
            # ComfyUI jobs have no local child process to kill: interrupt the engine and drop the
            # queued prompt, which is the same global Stop render, just over HTTP.
            if ($script:ImgJob.backend -eq 'comfy') {
                $pid_ = [string]$script:ImgJob.prompt_id
                $int = @{ ok = $true; error = $null }; $del = @{ ok = $true; error = $null }
                if ($pid_) {
                    # While the engine was still cold nothing had been submitted, so there is no
                    # prompt to interrupt and no reason to ask an engine that is not up yet.
                    $int = Invoke-ComfyJson -Path '/interrupt' -Method POST -Body '{}' -TimeoutSec 10
                    $del = Invoke-ComfyJson -Path '/queue' -Method POST -Body (@{ remove = @($pid_) } | ConvertTo-Json -Compress) -TimeoutSec 10
                }
                $script:ImgJob.cancelled = $true
                Write-HubLog "image cancel: comfy interrupt=$(if($int.ok){'ok'}else{'failed ' + $int.error}) queue_delete=$(if($del.ok){'ok'}else{'failed ' + $del.error}) id=$pid_"
                Pump-ImageJob    # settle now and restart serve right away
                Send-Json $Ctx ([ordered]@{ ok = [bool]$int.ok; backend = 'comfy'; interrupt = [bool]$int.ok })
                return
            }
            $targets = Get-EnginePidGraph -RootIds @([int]$script:ImgJob.pid)
            $k = 0
            foreach ($id in $targets) { try { Stop-Process -Id $id -Force -ErrorAction Stop; $k++ } catch { } }
            $script:ImgJob.cancelled = $true
            Write-HubLog "image cancel: killed $k process(es) (cli pid $($script:ImgJob.pid))"
            Pump-ImageJob    # settle now and restart serve right away
            Send-Json $Ctx ([ordered]@{ ok = $true; killed = $k })
            return
        }
        '/upscale/run' {
            # Standalone 2x upscale pass over a file already in $OutputDir (RelayVSR = fast,
            # SeedVR2 = detailed). Same serve-stop / CLI / auto-restart dance as /image/render;
            # progress and cancel ride the same /image/status + /image/cancel endpoints.
            if ($script:ImgJob.state -eq 'running') {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = ('a sidecar CLI job is already running (' + $script:ImgJob.kind + ': ' + $script:ImgJob.outName + ')'); name = $script:ImgJob.outName }) 409
                return
            }
            $o = $null
            try { $o = (Read-PostBody $req) | ConvertFrom-Json } catch { $o = $null }
            if ($null -eq $o) { Send-Error $Ctx 400 'bad_json' 'POST body must be a JSON object (src, upscaler, name?)'; return }
            $srcName = if ($null -ne $o.src) { ([string]$o.src).Trim() } else { '' }
            if ($srcName -notmatch '^[A-Za-z0-9_.\-]{3,140}$') {
                Send-Error $Ctx 400 'bad_src' ("src must be a bare file name inside $OutputDir (letters, digits, _ - .)")
                return
            }
            $srcPath = Join-Path $OutputDir $srcName
            $si = Get-Item -LiteralPath $srcPath -ErrorAction SilentlyContinue
            if ($null -eq $si -or $si.PSIsContainer -or $si.Length -le 0) {
                Send-Error $Ctx 404 'src_missing' "src file '$srcName' is not in $OutputDir"
                return
            }
            $srcExt = [System.IO.Path]::GetExtension($srcName).ToLowerInvariant()
            if ($srcExt -notin @('.mp4','.png','.jpg','.jpeg','.webp')) {
                Send-Error $Ctx 400 'bad_src' 'src must be .mp4 / .png / .jpg / .webp'
                return
            }
            $upAlias = if ($null -ne $o.upscaler) { ([string]$o.upscaler).Trim().ToLowerInvariant() } else { '' }
            $spec = Get-UpscalerSpec $upAlias
            if ($null -eq $spec) { Send-Error $Ctx 400 'bad_upscaler' "upscaler must be relayvsr or seedvr2 (got '$upAlias')"; return }
            if ($spec.StartsWith('MISSING:')) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = ("upscaler '$upAlias' weights are not downloaded: expected " + $spec.Substring(8) + (' under ' + $ModelsDir)) }) 503
                return
            }
            $baseName = if ($null -ne $o.name) { (([string]$o.name).Trim() -replace '[^A-Za-z0-9_-]', '') } else { (([System.IO.Path]::GetFileNameWithoutExtension($srcName)) -replace '[^A-Za-z0-9_-]', '') }
            if ($baseName.Length -lt 3) { $baseName = 'upscaled_' + (Get-Date).ToString('HHmmss') }
            if ($baseName.Length -gt 80) { $baseName = $baseName.Substring(0, 80) }
            $outName = $baseName + '_x2' + $srcExt
            $dest = Join-Path $OutputDir $outName
            for ($i = 2; $i -le 30; $i++) {
                if (-not (Test-Path -LiteralPath $dest)) { break }
                $dest = Join-Path $OutputDir ($baseName + '_x2_' + $i + $srcExt)
            }
            $outName = [System.IO.Path]::GetFileName($dest)
            # free RAM/GPU: the upscaler DiT + VAE must not share the box with the resident video stack
            $engPid = Get-EnginePid
            $pre = $null
            if ($null -ne $engPid) {
                $pre = $script:Profile
                if ($script:ProfileNames -notcontains $pre) { $pre = $DefaultProfile }
                Write-HubLog "upscale: stopping serve (pid $engPid) so the CLI upscale pass can run; profile '$pre' restarts automatically after"
                [void](Stop-EngineAll)
                Start-Sleep -Seconds 5
            }
            $script:ImgJob = @{
                state = 'running'; kind = 'upscale'; proc = $null; pid = 0
                started = Get-Date; finished = $null; exit = $null
                outName = $outName; dest = $dest; error = $null
                preProfile = $pre; restartTried = $false; cancelled = $false
            }
            try {
                $p = Start-UpscaleProcess -SrcFile $srcPath -Upscaler $spec -Dest $dest
                $script:ImgJob.proc = $p
                $script:ImgJob.pid = [int]$p.Id
            } catch {
                $script:ImgJob.state = 'failed'
                $script:ImgJob.error = ('could not launch tela render -i: ' + $_.Exception.Message)
                if ($pre) { [void](Start-EngineProcess -ProfileName $pre) }
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $script:ImgJob.error }) 500
                return
            }
            Write-HubLog ("upscale: tela render -i pid=$($p.Id) $srcName --upscaler $spec -> $dest ($([math]::Round($si.Length/1MB,1)) MB in)")
            Send-Json $Ctx ([ordered]@{ ok = $true; name = $outName; src = $srcName; upscaler = $upAlias; pid = [int]$p.Id; engine_stopped = ($null -ne $engPid); engine_restart = $pre })
            return
        }
        # ------------------------------------------------------ Upscale studio
        '/upscale/upload' {
            # Raw request body = the file's own bytes (XHR POST from the page). Name comes from ?name=.
            $rawN = $req.QueryString['name']
            if ($null -eq $rawN) { $rawN = $req.QueryString['filename'] }
            $safe = Get-UpSafeFileName $rawN
            if (-not $safe) {
                Send-Error $Ctx 400 'bad_name' ('name= must be a bare file name ending in one of: ' + (($script:UpVideoExt + $script:UpImageExt) -join ' '))
                return
            }
            if (-not (Test-Path -LiteralPath $UploadDir)) { [void](New-Item -ItemType Directory -Path $UploadDir -Force) }
            $dest = Join-Path $UploadDir $safe
            if (Test-Path -LiteralPath $dest) {
                # never clobber a previous upload with the same name
                $safe = ([System.IO.Path]::GetFileNameWithoutExtension($safe) + '_' + (Get-Date).ToString('HHmmss') + [System.IO.Path]::GetExtension($safe))
                $dest = Join-Path $UploadDir $safe
            }
            $written = [int64]0
            $err = $null
            $fs = $null
            try {
                $fs = [System.IO.File]::Open($dest, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                $buf = New-Object byte[] 262144
                while ($true) {
                    $n = $req.InputStream.Read($buf, 0, $buf.Length)
                    if ($n -le 0) { break }
                    $written += [int64]$n
                    if ($written -gt $script:UpMaxUpload) { $err = 'too_large'; break }
                    $fs.Write($buf, 0, $n)
                }
                $fs.Flush()
                $fs.Close()
                $fs = $null
            } catch {
                $err = $_.Exception.Message
                try { if ($null -ne $fs) { $fs.Close() } } catch { }
            }
            if ($err -eq 'too_large') {
                try { Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue } catch { }
                Send-Error $Ctx 413 'too_large' ('that file passes the ' + [math]::Round($script:UpMaxUpload / 1GB, 0) + ' GB upload cap - use Pick from disk instead, it is upscaled in place with no copy')
                return
            }
            if ($null -ne $err) {
                try { Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue } catch { }
                Send-Error $Ctx 500 'write_failed' ('upload failed: ' + $err)
                return
            }
            if ($written -lt 1) {
                try { Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue } catch { }
                Send-Error $Ctx 400 'empty_body' 'the request body carried no bytes'
                return
            }
            Write-HubLog ('upload: ' + $safe + ' (' + [math]::Round($written / 1MB, 2) + ' MB) -> ' + $UploadDir)
            Send-Json $Ctx ([ordered]@{
                ok = $true; name = $safe; path = $dest; bytes = $written
                kind = (Get-UpInputKind $dest); probe = (Get-UpProbe $dest); upload_dir = $UploadDir
            })
            return
        }
        '/upscale/engines' {
            $rows = @(Get-UpCatalog)
            Send-Json $Ctx ([ordered]@{
                ok           = $true
                engines      = $rows
                upload_dir   = $UploadDir
                output_dir   = $OutputDir
                max_upload_bytes = $script:UpMaxUpload
                ffmpeg       = $(if ($HaveFfmpeg) { $FfmpegExe } else { $null })
                ffprobe      = $(if ($HaveFfprobe) { $FfprobeExe } else { $null })
                video_ext    = $script:UpVideoExt
                image_ext    = $script:UpImageExt
                job          = [ordered]@{ state = $script:ImgJob.state; kind = $script:ImgJob.kind; name = $script:ImgJob.outName }
            })
            return
        }
        '/upscale/probe' {
            $p = $null
            $rawN = $req.QueryString['name']
            $rawP = $req.QueryString['path']
            if ($null -ne $rawN) {
                $safe = Get-UpSafeFileName $rawN
                if (-not $safe) { Send-Error $Ctx 400 'invalid_name' 'name must be a file name in the uploads or output folder'; return }
                foreach ($dir in @($UploadDir, $OutputDir)) {
                    $cand = Join-Path $dir $safe
                    if (Test-Path -LiteralPath $cand -PathType Leaf) { $p = $cand; break }
                }
            } elseif ($null -ne $rawP) {
                if (-not (Test-UpLocalPath $rawP)) { Send-Error $Ctx 400 'invalid_path' 'path must be an existing media file with a drive letter'; return }
                if (Test-Path -LiteralPath $rawP -PathType Leaf) { $p = $rawP }
            }
            if (-not $p) { Send-Error $Ctx 404 'not_found' 'no such input file'; return }
            $pr = Get-UpProbe $p
            $fi = Get-Item -LiteralPath $p
            Send-Json $Ctx ([ordered]@{
                ok = $true; path = $p; name = [System.IO.Path]::GetFileName($p)
                kind = (Get-UpInputKind $p); bytes = [int64]$fi.Length; probe = $pr
            })
            return
        }
        '/upscale/pick' {
            # Native Windows open-file dialog. It runs in its OWN powershell process and hands the
            # picked path back through logs\upscale-pick.txt, because a modal dialog inside this
            # single-threaded accept loop would freeze every other endpoint while it is open.
            $ps1 = Join-Path $LogsDir 'upscale-pick.ps1'
            $lines = @(
                '$ErrorActionPreference = "Continue"',
                'Add-Type -AssemblyName System.Windows.Forms | Out-Null',
                '$d = New-Object System.Windows.Forms.OpenFileDialog',
                '$d.Title = "Upscale studio - pick a video or image"',
                '$d.Filter = "Media (*.mp4 *.png *.mov *.mkv *.webm *.jpg *.webp *.bmp *.tif)|*.mp4;*.png;*.mov;*.mkv;*.webm;*.avi;*.m4v;*.wmv;*.jpg;*.jpeg;*.webp;*.bmp;*.tif;*.tiff;*.gif|All files|*.*"',
                '$d.CheckFileExists = $true',
                ('$d.InitialDirectory = "{0}"' -f $UploadDir),
                '$p = ""',
                'if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $p = $d.FileName }',
                ('Set-Content -LiteralPath "{0}" -Value $p -Encoding UTF8' -f $PickResult)
            )
            try {
                if (Test-Path -LiteralPath $PickResult) { Remove-Item -LiteralPath $PickResult -Force -ErrorAction Stop }
                Set-Content -LiteralPath $ps1 -Value ($lines -join "`r`n") -Encoding ASCII
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                $psi.Arguments = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $ps1 + '"'
                $psi.UseShellExecute = $false
                $psi.CreateNoWindow = $true
                $psi.WorkingDirectory = $TelaHome
                $pp = [System.Diagnostics.Process]::Start($psi)
                Write-HubLog "upscale-pick: open dialog helper pid=$($pp.Id)"
                Send-Json $Ctx ([ordered]@{ ok = $true; pid = [int]$pp.Id })
            } catch {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = ('open dialog failed: ' + $_.Exception.Message) }) 500
            }
            return
        }
        '/upscale/pick/result' {
            if (-not (Test-Path -LiteralPath $PickResult)) {
                Send-Json $Ctx ([ordered]@{ ok = $true; done = $false; path = $null })
                return
            }
            $txt = ''
            try { $txt = [string](Get-Content -LiteralPath $PickResult -Raw -Encoding UTF8) } catch { }
            try { Remove-Item -LiteralPath $PickResult -Force -ErrorAction SilentlyContinue } catch { }
            $txt = ([string]$txt).Trim()
            $kind = Get-UpInputKind $txt
            $good = ($txt -ne '' -and $kind -ne '' -and (Test-Path -LiteralPath $txt -PathType Leaf))
            if (-not $good) {
                Write-HubLog "upscale-pick: nothing usable picked (""$txt"")"
                Send-Json $Ctx ([ordered]@{ ok = $true; done = $true; path = $null })
                return
            }
            Write-HubLog "upscale-pick: $txt"
            Send-Json $Ctx ([ordered]@{ ok = $true; done = $true; path = $txt; kind = $kind; probe = (Get-UpProbe $txt) })
            return
        }
        '/uploads/file' {
            $safe = Get-UpSafeFileName $req.QueryString['name']
            if (-not $safe) {
                Send-Error $Ctx 400 'invalid_name' ('name must be a bare file name in ' + $UploadDir + ' with one of: ' + (($script:UpVideoExt + $script:UpImageExt) -join ' '))
                return
            }
            $full = Join-Path $UploadDir $safe
            if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { Send-Error $Ctx 404 'not_found' "no such uploaded file: $safe"; return }
            $mime = 'application/octet-stream'
            $ext = [System.IO.Path]::GetExtension($safe).ToLowerInvariant()
            if ($script:MediaMime.ContainsKey($ext)) { $mime = $script:MediaMime[$ext] }
            $res.AddHeader('Content-Disposition', ('inline; filename="{0}"' -f $safe))
            Send-FileRanged $Ctx $full $mime
            return
        }
        '/local/file' {
            # Preview for a picked/typed absolute path (no upload). This listener only ever binds
            # 127.0.0.1 and the extension whitelist keeps it to media files.
            $raw = [string]$req.QueryString['path']
            if (-not (Test-UpLocalPath $raw)) { Send-Error $Ctx 400 'invalid_path' 'path must be an absolute media file path'; return }
            if (-not (Test-Path -LiteralPath $raw -PathType Leaf)) { Send-Error $Ctx 404 'not_found' "no such file: $raw"; return }
            $mime = 'application/octet-stream'
            $ext = [System.IO.Path]::GetExtension($raw).ToLowerInvariant()
            if ($script:MediaMime.ContainsKey($ext)) { $mime = $script:MediaMime[$ext] }
            $res.AddHeader('Content-Disposition', ('inline; filename="{0}"' -f [System.IO.Path]::GetFileName($raw)))
            Send-FileRanged $Ctx $raw $mime
            return
        }
        '/upscale/studio' {
            # One standalone upscale pass from the Upscale tab: any common format in (ffmpeg
            # normalises what Tela cannot read), RelayVSR/SeedVR2 out at the requested scale,
            # written straight into $OutputDir so it lands in History like any other render.
            if ($script:ImgJob.state -eq 'running') {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = ('a sidecar CLI job is already running (' + $script:ImgJob.kind + ': ' + $script:ImgJob.outName + ')'); name = $script:ImgJob.outName }) 409
                return
            }
            $o = $null
            try { $o = (Read-PostBody $req) | ConvertFrom-Json } catch { $o = $null }
            if ($null -eq $o) { Send-Error $Ctx 400 'bad_json' 'body must be a JSON object'; return }

            # ---- input: uploaded name | file already in the output folder | absolute path
            $srcRaw = ([string](Get-NumProp $o 'src' '')).Trim()
            $srcPath = $null; $srcName = $null
            if ($srcRaw -match '^[A-Za-z0-9 ._\-]{3,200}$') {
                foreach ($dir in @($UploadDir, $OutputDir)) {
                    $cand = Join-Path $dir $srcRaw
                    if (Test-Path -LiteralPath $cand -PathType Leaf) { $srcPath = $cand; $srcName = $srcRaw; break }
                }
            } elseif (Test-UpLocalPath $srcRaw) {
                if (Test-Path -LiteralPath $srcRaw -PathType Leaf) { $srcPath = $srcRaw; $srcName = [System.IO.Path]::GetFileName($srcRaw) }
            }
            if (-not $srcPath) {
                Send-Error $Ctx 404 'src_missing' ('src must be a file in ' + $UploadDir + ' or ' + $OutputDir + ', or an existing absolute path (got: ' + $srcRaw + ')')
                return
            }
            $kind = Get-UpInputKind $srcPath
            if ($kind -eq '') { Send-Error $Ctx 400 'bad_src' 'unsupported input extension'; return }

            # ---- engine + scale + knobs
            $engId = ([string](Get-NumProp $o 'engine' '')).Trim().ToLowerInvariant()
            $eng = Get-UpEngineSpec $engId
            if ($null -eq $eng) {
                Send-Error $Ctx 400 'bad_engine' ('engine must be one of: ' + (($script:UpEngines | ForEach-Object { $_.id }) -join ', '))
                return
            }
            $ckw = Get-UpWeightInfo ([string]$eng.ckpt)
            $vaw = Get-UpWeightInfo ([string]$eng.vae)
            if (-not $ckw.ok) { Send-Error $Ctx 503 'weights_missing' ($eng.label + ' needs ' + $eng.ckpt + ' under models\diffusion_models'); return }
            if (-not $vaw.ok) { Send-Error $Ctx 503 'weights_missing' ($eng.label + ' needs ' + $eng.vae + ' under models\vae'); return }
            $scale = ([string](Get-NumProp $o 'scale' '')).Trim().ToLowerInvariant()
            if (@($eng.scales) -notcontains $scale) {
                Send-Error $Ctx 400 'bad_scale' ($eng.label + ' supports scale: ' + (@($eng.scales) -join ', '))
                return
            }
            $sp = New-UpSpec -Eng $eng -Scale $scale -Body $o
            if ($sp.error) { Send-Error $Ctx 400 'bad_setting' $sp.error; return }
            $tf = Get-UpTailFlags -Kind $kind -Body $o
            if ($tf.error) { Send-Error $Ctx 400 'bad_setting' $tf.error; return }

            # ---- name: <source>_<engine>_<scale>_<outW>x<outH>.<ext> unless the page sends one
            $probe = Get-UpProbe $srcPath
            $srcExt = [System.IO.Path]::GetExtension($srcPath).ToLowerInvariant()
            $outExt = $(if ($kind -eq 'video') { '.mp4' } else { '.png' })
            $stem = ([System.IO.Path]::GetFileNameWithoutExtension($srcPath) -replace '[^A-Za-z0-9_-]', '_' -replace '_+', '_' -replace '^[-_]+|[-_]+$', '')
            if ($stem.Length -lt 3) { $stem = 'upscale' }
            if ($stem.Length -gt 56) { $stem = $stem.Substring(0, 56) }
            $base = $null
            $nameRaw = ([string](Get-NumProp $o 'name' '')).Trim()
            if ($nameRaw -ne '') {
                $cand = ($nameRaw -replace '\.(mp4|png)$', '' -replace '[^A-Za-z0-9_-]', '_' -replace '_+', '_' -replace '^[-_]+|[-_]+$', '')
                if ($cand.Length -ge 3) { $base = $cand.Substring(0, [math]::Min($cand.Length, 74)) }
            }
            if (-not $base) {
                $mult = $(if ($scale -eq 'x4') { 4 } elseif ($scale -eq 'x1') { 1 } else { 2 })
                $dim = ''
                if ($probe.ok) { $dim = ('_' + ([int]$probe.width * $mult) + 'x' + ([int]$probe.height * $mult)) }
                $base = ($stem + '_' + $engId + '_' + $scale + $dim)
            }
            $outName = $base + $outExt
            $dest = Join-Path $OutputDir $outName
            $stem2 = [System.IO.Path]::GetFileNameWithoutExtension($outName)
            for ($i = 2; $i -le 30; $i++) {
                if (-not ((Test-Path -LiteralPath $dest) -and ((Get-Item -LiteralPath $dest).Length -gt 0))) { break }
                $dest = Join-Path $OutputDir ($stem2 + '_' + $i + $outExt)
            }
            $outName = [System.IO.Path]::GetFileName($dest)

            # ---- the command script (optional ffmpeg step, then the Tela pass)
            $si = Get-Item -LiteralPath $srcPath
            $normPath = $null
            $lines = @()
            if ($srcExt -ne '.mp4' -and $srcExt -ne '.png') {
                if (-not $HaveFfmpeg) {
                    Send-Error $Ctx 503 'ffmpeg_missing' ($srcExt + ' input needs ffmpeg (' + $FfmpegExe + '): install it, or export the file as .mp4 / .png first')
                    return
                }
                $normPath = Join-Path $UploadDir ('_norm_' + $stem + $(if ($kind -eq 'video') { '.mp4' } else { '.png' }))
                $lines += Get-UpFfmpegLine -Src $srcPath -Dst $normPath -Kind $kind -Probe $probe
                $lines += 'if errorlevel 1 exit /b 17'
            }
            $inPath = $(if ($normPath) { $normPath } else { $srcPath })
            $targs = @('render', '-i', ('"' + $inPath + '"'), '--upscaler', $sp.spec,
                       '--models', ('"' + $ModelsDir + '"'), '--ram-budget', (Get-EngineRamBudget),
                       '--spill-dir', ('"' + $SpillDir + '"'), '--preview', 'off')
            if ($tf.vram -ne 'auto') { $targs += @('--vram-budget', $tf.vram) }
            if (@($tf.flags).Count -gt 0) { $targs += @($tf.flags) }
            $targs += @('-o', ('"' + $dest + '"'))
            $lines += ('"' + $BinExe + '" ' + ($targs -join ' '))

            # ---- disk hygiene for the normalised intermediates
            try {
                Get-ChildItem -LiteralPath $UploadDir -Filter '_norm_*' -File -ErrorAction SilentlyContinue |
                    Where-Object { ((Get-Date) - $_.LastWriteTime).TotalDays -gt 1 } |
                    ForEach-Object { try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop } catch { } }
            } catch { }
            if ($normPath -and (Test-Path -LiteralPath $normPath)) {
                try { Remove-Item -LiteralPath $normPath -Force -ErrorAction SilentlyContinue } catch { }
            }

            # free RAM/GPU: the upscaler DiT + VAE must not share the box with the resident video stack
            $engPid = Get-EnginePid
            $pre = $null
            $vfree = $null
            if ($null -ne $engPid) {
                $pre = $script:Profile
                if ($script:ProfileNames -notcontains $pre) { $pre = $DefaultProfile }
                $vbase = Get-FreeVramMb
                Write-HubLog "upscale-studio: stopping serve (pid $engPid) for the CLI upscale pass; profile '$pre' restarts automatically after"
                [void](Stop-EngineAll)
                $vbaseMb = -1
                if ($null -ne $vbase) { $vbaseMb = [int]$vbase }
                Write-HubLog ('upscale-studio: GPU handover -- ' + (Wait-GpuRelease -BaselineMb $vbaseMb))
            }
            $vfree = Get-FreeVramMb
            if ($null -ne $vfree -and [int]$vfree -lt 6144) {
                Write-HubLog ('upscale-studio: only ' + [int]$vfree + ' MB free on the GPU now; a large frame can hit the engine out-of-memory preflight -- lower the VRAM knob or close GPU-heavy desktop apps')
            }
            $script:ImgJob = @{
                state = 'running'; kind = 'upscale-studio'; proc = $null; pid = 0
                started = Get-Date; finished = $null; exit = $null
                outName = $outName; dest = $dest; error = $null
                preProfile = $pre; restartTried = $false; cancelled = $false
                logFile = $UpErrLog; spec = $sp.spec
            }
            try {
                $p = Start-StudioUpscaleProcess -Lines $lines
                $script:ImgJob.proc = $p
                $script:ImgJob.pid = [int]$p.Id
            } catch {
                $script:ImgJob.state = 'failed'
                $script:ImgJob.error = ('could not launch the upscale job: ' + $_.Exception.Message)
                if ($pre) { [void](Start-EngineProcess -ProfileName $pre) }
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $script:ImgJob.error }) 500
                return
            }
            Write-HubLog ('upscale-studio: job pid=' + $p.Id + ' :: ' + (($lines -join ' && ') -replace '"', ''))
            Send-Json $Ctx ([ordered]@{
                ok = $true; name = $outName; src = $srcName; src_path = $srcPath; kind = $kind
                engine = $engId; scale = $scale; upscaler = $sp.spec; vram = $tf.vram
                flags = (@($tf.flags) -join ' '); converted = $(if ($normPath) { $normPath } else { $null })
                src_bytes = [int64]$si.Length; probe = $probe; pid = [int]$p.Id
                engine_stopped = ($null -ne $engPid); engine_restart = $pre; log = $UpErrLog
                vram_free_mb = $(if ($null -ne $vfree) { [int]$vfree } else { $null })
            })
            return
        }
        '/upscale/studio/status' {
            $j = $script:ImgJob
            if ($j.kind -ne 'upscale-studio') { Send-Json $Ctx ([ordered]@{ ok = $true; state = 'idle'; kind = $j.kind }); return }
            $bytes = 0
            if ($j.dest -and (Test-Path -LiteralPath $j.dest)) { $bytes = [int64](Get-Item -LiteralPath $j.dest).Length }
            $elapsed = $null
            if ($null -ne $j.started) { $elapsed = [math]::Round((Get-Date).Subtract($j.started).TotalSeconds, 1) }
            $tail = @()
            if (Test-Path -LiteralPath $UpErrLog) {
                $tail = @(Read-LogTail -Path $UpErrLog -MaxLines 14 | ForEach-Object { $_ -replace $script:AnsiRx, '' })
            }
            Send-Json $Ctx ([ordered]@{
                ok = $true; state = $j.state; kind = $j.kind; pid = $j.pid; name = $j.outName
                spec = $j.spec; bytes = $bytes; elapsed_s = $elapsed; exit = $j.exit; error = $j.error
                tail = $tail; engine_up = ($null -ne (Get-EnginePidExcluding ([int]$j.pid))); log = $UpErrLog
            })
            return
        }
        '/upscale/studio/cancel' {
            if ($script:ImgJob.kind -ne 'upscale-studio' -or $script:ImgJob.state -ne 'running') {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = 'no Upscale studio job is running' }) 200
                return
            }
            $k = 0
            $targets = Get-EnginePidGraph -RootIds @([int]$script:ImgJob.pid)
            foreach ($id in $targets) { try { Stop-Process -Id $id -Force -ErrorAction Stop; $k++ } catch { } }
            $script:ImgJob.cancelled = $true
            Write-HubLog "upscale-studio cancel: killed $k process(es) (job pid $($script:ImgJob.pid))"
            # Stop-Process is async: wait for the killed tree to leave the process table,
            # otherwise the dying tela.exe still reads as "serve is up" and serve never restarts
            $waited = 0
            while ($waited -lt 6000) {
                $still = @($targets | Where-Object { $null -ne (Get-Process -Id $_ -ErrorAction SilentlyContinue) })
                if ($still.Count -eq 0) { break }
                Start-Sleep -Milliseconds 300; $waited += 300
            }
            Pump-ImageJob    # settle now and restart serve right away
            Send-Json $Ctx ([ordered]@{ ok = $true; killed = $k })
            return
        }
        '/doctor' {
            $d = Get-Doctor
            if ($null -eq $d.raw) {
                Send-Json $Ctx ([ordered]@{ ok = $false; error = $(if ($d.err) { $d.err } else { 'doctor failed' }) }) 502
            } else {
                Send-Body $Ctx ([System.Text.Encoding]::UTF8.GetBytes($d.raw)) 'application/json; charset=utf-8' 200
            }
            return
        }
        '/disk' {
            $d = Get-Doctor
            $o = $d.obj
            $ramTotal = Get-NumProp $o 'host.ram_total_mb' 0
            $ramAvail = Get-NumProp $o 'host.ram_avail_mb' 0
            $pinFree  = Get-NumProp $o 'host.pin_free_bytes' $null
            $vramTotal = Get-NumProp $o 'gpu.vram_total_mb' 0
            $vramFree  = Get-NumProp $o 'gpu.vram_free_mb' 0
            $cacheFree = Get-NumProp $o 'cache.free_bytes' $null
            $spillBytes = $null
            $subdirs = Get-NumProp $o 'cache.subdirs' $null
            if ($null -ne $subdirs) {
                foreach ($sd in $subdirs) {
                    if ((Get-NumProp $sd 'name' '') -eq 'spill') { $spillBytes = Get-NumProp $sd 'bytes' 0 }
                }
            }
            $spillDirVal = Get-NumProp $o 'spill.dir' $SpillDir
            if ([string]::IsNullOrWhiteSpace($spillDirVal)) { $spillDirVal = $SpillDir }
            # Live RAM numbers beat the (<=3s old) doctor snapshot.
            $liveFreeMb = Get-FreeRamMb
            if ($null -ne $liveFreeMb) { $ramAvail = [math]::Round($liveFreeMb, 0) }
            Send-Json $Ctx ([ordered]@{
                ram_total_mb    = $ramTotal
                ram_free_mb     = $ramAvail
                pin_free_mb     = $(if ($null -ne $pinFree)  { [math]::Round(([double]$pinFree / 1048576.0), 0) } else { $null })
                vram_total_mb   = $vramTotal
                vram_free_mb    = $vramFree
                disk_free_bytes = $cacheFree
                spill_bytes     = $spillBytes
                spill_dir       = $spillDirVal
            })
            return
        }
        '/rawlog' {
            $lines = Read-LogTail -Path $StderrLog -MaxLines 400
            Send-Text $Ctx ($lines -join "`r`n") 200
            return
        }
        default {
            Send-Error $Ctx 404 'not_found' "no route for GET $path"
            return
        }
    }
}

# ------------------------------------------------------------------ pid file / startup
function Remove-HubPidFile {
    try { if (Test-Path -LiteralPath $HubPidFile) { Remove-Item -LiteralPath $HubPidFile -Force -ErrorAction Stop } } catch { }
}

$existingHubPid = $null
if (Test-Path -LiteralPath $HubPidFile) {
    try {
        $candidate = [int]((Get-Content -LiteralPath $HubPidFile -Raw).Trim())
        $proc = Get-Process -Id $candidate -ErrorAction SilentlyContinue
        if ($null -ne $proc -and $candidate -ne $PID) { $existingHubPid = $candidate }
    } catch { }
    if ($null -eq $existingHubPid) { Remove-HubPidFile }
}
if ($null -ne $existingHubPid) {
    # Deliberate: the sidecar owns tela.exe, its serve pid file and the engine logs, so
    # two instances (even on different ports) must not coexist - that is how two engines
    # would end up on the GPU at once.
    Write-Host "[telamisu] ERROR: a tela hub sidecar is already running (pid $existingHubPid, pid file $HubPidFile)."
    Write-Host '[telamisu] ERROR: exactly one sidecar may run at a time. Stop it with telamisu-stop.bat and start again - no other port was chosen.'
    Write-HubLog "refused to start: live sidecar pid=$existingHubPid (this pid=$PID, requested port=$Port)"
    exit 3
}

# An older sidecar on this machine may own tela.exe and its serve pid file exactly the same way.
# If any of them is still up, starting this one
# would put two engines on the GPU, so refuse instead of fighting over it.
foreach ($otherHubFile in @($Prev152HubPid, $Prev151HubPid, $Prev15HubPid, $PrevHubPid, $Prev11HubPid, $LegacyHubPid)) {
    if (-not (Test-Path -LiteralPath $otherHubFile)) { continue }
    $otherHubRunning = $null
    try {
        $cand = [int]((Get-Content -LiteralPath $otherHubFile -Raw).Trim())
        $oproc = Get-Process -Id $cand -ErrorAction SilentlyContinue
        if ($null -ne $oproc -and $cand -ne $PID) { $otherHubRunning = $cand }
    } catch { }
    if ($null -ne $otherHubRunning) {
        Write-Host "[telamisu] ERROR: an older hub sidecar is still running (pid $otherHubRunning, pid file $otherHubFile)."
        Write-Host '[telamisu] ERROR: only one sidecar may own tela.exe. Run telamisu-stop.bat (it retires the sidecar, any render pass and the engine), then run telamisu.bat again - nothing was started.'
        Write-HubLog "refused to start: older sidecar pid=$otherHubRunning ($otherHubFile) still owns the engine (this pid=$PID)"
        exit 3
    }
}

$Listener = New-Object System.Net.HttpListener
[void]$Listener.Prefixes.Add("http://127.0.0.1:$Port/")
try {
    $Listener.Start()
} catch {
    Write-Host ("[telamisu] ERROR: cannot listen on http://127.0.0.1:{0}/ - {1}" -f $Port, $_.Exception.Message)
    Write-Host '[telamisu] ERROR: the port is in use or the prefix is reserved. Free it (telamisu-stop.bat) and start again; no other port was chosen.'
    Write-HubLog ("listener start failed on port $Port : " + $_.Exception.Message)
    exit 2
}

try { Set-Content -LiteralPath $HubPidFile -Value $PID -Encoding ASCII -Force } catch { }
try {
    [AppDomain]::CurrentDomain.add_ProcessExit({
        if (Test-Path -LiteralPath $HubPidFile) { Remove-Item -LiteralPath $HubPidFile -Force -ErrorAction SilentlyContinue }
    })
} catch { }

Write-HubLog ("hub v$HubVersion listening on http://127.0.0.1:$Port/ pid=$PID port=$Port")
Write-Host ("[telamisu] sidecar v{0} listening on http://127.0.0.1:{1}/ (pid {2})" -f $HubVersion, $Port, $PID)
Write-Host ("[telamisu] engine logs: {0} / {1}" -f $StderrLog, $StdoutLog)
Write-Host '[telamisu] Ctrl-C stops the sidecar (the engine keeps running; use /stop or telamisu-stop.bat).'

# ------------------------------------------------------------------ accept loop
try {
    while (-not $script:Stopping) {
        $ctx = $null
        try {
            $ctx = $Listener.GetContext()
        } catch {
            if ($script:Stopping) { break }
            Write-HubLog ('accept error: ' + $_.Exception.Message)
            Start-Sleep -Milliseconds 50
            continue
        }
        try {
            Handle-Request -Ctx $ctx
        } catch {
            $inner = $_.Exception
            while ($null -ne $inner.InnerException) { $inner = $inner.InnerException }
            Write-HubLog ('unhandled request error on ' + $ctx.Request.RawUrl + ' : ' + $_.Exception.Message + ' | inner: ' + $inner.Message)
            # Never write an error envelope once bytes are already on the wire: that is how
            # "Bytes to be written to the stream exceed the Content-Length" gets logged.
            if (-not $ctx.Response.HeadersSent) {
                try { Send-Error $ctx 500 'internal_error' ('sidecar error: ' + $inner.Message) } catch { }
            }
        } finally {
            try { $ctx.Response.Close() } catch { }
        }
    }
} catch [System.OperationCanceledException] {
    Write-HubLog 'listener cancelled (Ctrl-C)'
} catch {
    Write-HubLog ('listener loop error: ' + $_.Exception.Message)
} finally {
    $script:Stopping = $true
    try { $Listener.Stop() } catch { }
    try { $Listener.Close() } catch { }
    Remove-HubPidFile
    Write-HubLog "hub pid=$PID stopped"
}
