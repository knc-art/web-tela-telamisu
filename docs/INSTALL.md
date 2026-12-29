# Setting up Telamisu from nothing

This page assumes you have never installed any of this: no Python, no Git, no ComfyUI, no idea what
a "text encoder" is. You do not need any of those things, and you will not need to understand them
either. You need to be able to copy a line, press Enter, and wait.

There is also a program that does all of it and asks you nothing: double-click `install.bat` in the
folder you cloned or unzipped — [START-HERE.txt](../START-HERE.txt) is that instruction on its own page,
for a machine somebody is setting up by hand. It measures the machine — the graphics card, the memory,
the drives — and decides by itself the four things it used to ask about on the way: which drive the
weights go on, what you want to make, which video model this card can hold, and how much memory the
engine may use. Each decision appears on screen with the reason next to it, then one plan in plain
English, then the downloading. To choose those four yourself instead, run `install.bat -Ask`. It is new —
the last section of [BOOTSTRAP.md](BOOTSTRAP.md) says honestly what it has and has not been tested on —
and the steps below are the same steps done by hand, so follow whichever you trust more.

**Budget before you start:**

| | |
|---|---|
| Time you actively spend | 20–40 minutes |
| Time spent watching a download | 1–4 hours (about 50 GB for video; it can run overnight) |
| Free disk space you need | **120 GB on one drive**, SSD strongly recommended |
| Money | nothing. Both programs are free to use — see [licensing](#what-you-agreed-to-by-installing-this) |
| Internet | yes, and a stable one; big files resume but hate being interrupted |

If you would rather skim, [the short version](#the-short-version-if-you-have-done-this-before) is
five steps at the top of the page.

---

## The short version (if you have done this before)

```powershell
irm https://raw.githubusercontent.com/sfumato-ai/tela/main/install.ps1 | iex   # 1. engine
winget install -e --id Gyan.FFmpeg                                             # 2. ffmpeg (new window)
New-Item -ItemType Directory -Force -Path "$env:LOCALAPPDATA\tela\models"      # 3. models folder
$env:TELA_MODELS = "$env:LOCALAPPDATA\tela\models"; tela pull ref2va --yes     #    48 GB of weights
#    plus the two boot files under FL2VA in section 3 - the engine starts from those
git clone https://github.com/knc-art/web-tela-telamisu.git                     # 4. this app
& "$PWD\web-tela-telamisu\hub\telamisu.bat"                                    # 5. start
```

Telamisu finds an engine installed at `%LOCALAPPDATA%\tela` automatically — that is the engine
installer's own default location, so steps 1 and 5 normally need no configuration at all.
Everything below explains each line, and what to do when one of them does not behave.

---

## What `install.bat` decides instead of asking

Four questions used to be put to a person who had no way to answer them: what is an NVMe, how much
VRAM does my card have, which of these forty-gigabyte files do I need. Those four are now answered by
the machine, from measurements taken a moment earlier. Nothing is asked, and nothing is decided
silently — each one is printed as it is made:

| It decides | The rule it follows | To overrule it |
|---|---|---|
| **Where the weights go** | the fixed drive that can actually hold the files *plus* the render scratch, fastest first; the drive Windows lives on is used but flagged | `-ModelsDir E:\tela\models` |
| **What you want to make** | a video from a photo, a video from words, and the ×2 sharpen. Still images are left out: +21 GB and a second program for two buttons | `-Goal video,upscale` or `-Ask` |
| **Which video model** | the 19.5 GB int8 pair, on every machine — since v1.0.4 there is only one; a card under 16 GB is told it will spill | `-VideoModel heavy` |
| **How much memory the engine may use** | the card sets the ceiling, the RAM decides whether that ceiling is reachable — 12 GB of memory steps the budgets down | `-Profile lite` |

Two situations stop it before a single byte comes down, because a download that dies at 80 % is worse
than no download: a graphics card with less video memory than the engine needs to start
(`install.bat -Ask -AllowSlow` runs it anyway, slowly), and a machine where no drive can hold the
files. In that second case it prints what the machine does have — every drive, with its free space —
so you can see whether an external SSD or some deleted files would fix it, and `-AllowTight` will use
a drive that is short of room if you would rather try.

To see all of this without downloading anything, run `.\install.ps1 -DryRun -Auto` in a terminal: same
measurements, same decisions, same plan, and it stops there. Everything it printed is also written to
`install-log.txt` beside the folder, which is the file to send somebody when something goes wrong.

---

## What you are actually installing

Three pieces. Only one of them is this repository.

| Piece | What it is | Size | Where it comes from |
|---|---|---|---|
| **Tela** | the engine — the program that does the maths and paints the frames | ~200 MB | [sfumato-ai/tela](https://github.com/sfumato-ai/tela) |
| **Weights** | the "learned" part of the model. Files, not a program | **48 GB+** | [Hugging Face](https://huggingface.co/Comfy-Org/MiniMax-H3) |
| **Telamisu** | this: a page in your browser that drives the engine | 300 KB | [this repo](https://github.com/knc-art/web-tela-telamisu) |

Why the weights are not in either repository: they are tens of gigabytes each and have their own
licence, so nobody uploads them to GitHub. This is normal for every local AI tool — ComfyUI,
Stable Diffusion and friends all make you download the weights yourself.

Two more pieces, both optional:

* **ffmpeg** — converts video you feed in. The engine wants it, so treat it as required.
* **ComfyUI** — a separate program. Only needed for the two still-image modes
  (Qwen Image 2.1 Turbo, Z-Image Turbo). Video and H3-Image stills do not touch it.
  See [ComfyUI, only if you want those two buttons](#10-optional-comfyui-for-two-still-image-buttons).

## 0. Will this run on this PC?

Check before downloading 48 GB. Takes 30 seconds.

| Need | Minimum | Comfortable | How to check |
|---|---|---|---|
| Windows | 10 or 11, 64-bit | 11 | Start menu → type `winver` → Enter |
| Graphics card | NVIDIA **RTX 20 / 30 / 40 / 50** series, **8 GB VRAM** | 16 GB+ VRAM | see below |
| Driver | recent (last ~6 months) | latest from NVIDIA | `nvidia-smi` (below) |
| Memory (RAM) | 32 GB | 64 GB+ | Ctrl+Shift+Esc → Performance → Memory |
| Free disk | 120 GB | 200 GB+ | Explorer → This PC |

**The graphics card check.** Press the Windows key, type `powershell`, press Enter, then paste:

```powershell
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv
```

You should see your card, a number in MiB, and a driver version, something like:

```
name, memory.total [MiB], driver_version
NVIDIA GeForce RTX 4090, 24564 MiB, 566.14
```

* **No output at all, or "not recognized"** — no NVIDIA driver installed. Get one from
  [nvidia.com/drivers](https://www.nvidia.com/download/index.aspx) and start again.
* **Under 8 GB VRAM** — it will still work, slowly, by spilling to disk. Expect many minutes for a
  short clip. If you have an integrated GPU (Intel/AMD graphics only, no NVIDIA card) this will not
  run at all; the engine needs CUDA.
* **8–12 GB VRAM** — an RTX 3060 12 GB is the common one here. This works, on the `lite` budget, and
  it installs the same video pair as every other machine: the 19.5 GB int8 one, about **58 GB free
  for video alone, about 61 GB if you also want stills**. There is no smaller video model to choose:
  the 11 GB four-bit pair was retired in v1.0.4 because it only ever booted with the turbo LoRA in
  branch mode, and branch-attached LoRAs render uniform black frames — the installer fetches the
  int8 pair whatever you answer. So the plan prints a warning that the model is bigger than the
  card, and it means it: the overflow spills to disk, a clip takes minutes rather than seconds, and
  a render can fail with out of memory. Close ComfyUI and Chrome's hardware acceleration before a
  render, and keep clips short. Still images are the comfortable part — Qwen Image 2.1 Turbo fits on
  8 GB with room to spare. 32 GB of system RAM is comfortable where 16 GB is tight. Nobody has
  timed this on a real 12 GB card end to end, so those are budgets, not promises.
* **GTX 16 / GTX 10 series** — not supported by the prebuilt engine. RTX only.
* **AMD Radeon** — not supported. CUDA only.

**Why 120 GB of disk.** The weights are ~48 GB, the engine keeps temporary "spill" files while it
works (several GB per job, more for long clips), and your finished videos pile up. Put everything on
your biggest SSD, and keep 20 GB free — a full disk is the most common cause of a render that dies
at 90 %.

## 1. Install the engine

Open PowerShell (Windows key → `powershell` → Enter) and paste this one line, then press Enter:

```powershell
irm https://raw.githubusercontent.com/sfumato-ai/tela/main/install.ps1 | iex
```

> **To paste in PowerShell:** right-click inside the window. If nothing seems to happen when you
> type, right-click once first — PowerShell's "QuickEdit" mode swallows keystrokes while it is
> waiting for you to copy something. Press Enter or Escape to get going again.

That line downloads the engine and runs a health check. You should see it report the version, then
a `tela doctor` report. It installs into:

```
%LOCALAPPDATA%\tela\
  bin\tela.exe      ← the engine
```

and quietly adds that `bin` folder to your PATH, which is why `tela` will work from a terminal after
**new** windows are opened (already-open windows won't know about it yet).

**If that one line is blocked** by your company, an antivirus, or a flaky connection, download
`tela-windows-x86_64-cu134.zip` (or `-cu128` if your driver is older than CUDA 12.8) from
[the releases page](https://github.com/sfumato-ai/tela/releases/latest), right-click → *Extract
All…*, and put it at `%LOCALAPPDATA%\tela` so you end up with
`%LOCALAPPDATA%\tela\bin\tela.exe`. Then run `tela doctor` to confirm.

**Check the engine is alive** in a *new* PowerShell window:

```powershell
tela doctor
```

`tela doctor` is the single most useful command in this whole setup: it reads your hardware and
reports what the engine can and cannot do. Telamisu shows you the same report on the page, and it is
the first thing to paste into a bug report.

## 2. Install ffmpeg

```powershell
winget install -e --id Gyan.FFmpeg
```

Accept the source agreements if it asks (`Y`). Then **close PowerShell and open a new one** and
check:

```powershell
ffmpeg -version
```

A version line means you are done. This matters: without ffmpeg the engine can only read `.mp4`
and `.png` inputs, and will refuse other formats before starting.

If `winget` is missing or refuses, grab the Windows builds from
[ffmpeg.org/download.html](https://ffmpeg.org/download.html), put `ffmpeg.exe` and `ffprobe.exe` in
a folder of your own (say `C:\ffmpeg`), and set `FFMPEG_HOME` to that folder
(Start menu → *edit environment variables* → New).

## 3. Download the weights

This is the part that takes hours, so start it and go do something else.

First, make the folder the weights go in:

```powershell
New-Item -ItemType Directory -Force -Path "$env:LOCALAPPDATA\tela\models"
```

Then, in the same window:

```powershell
$env:TELA_MODELS = "$env:LOCALAPPDATA\tela\models"
tela pull ref2va --yes
```

`tela pull` fetches the video stack — **about 48 GB** — checks every file against a published
checksum, and drops them in the right subfolders. That one stack is what makes video generation
work:

| What | Size | Used by |
|---|---|---|
| `diffusion_models\minimax_h3_ref2va_pruned_int8_convrot.safetensors` | 19.5 GB | the model itself (Ref2VA) |
| `text_encoders\qwen3vl_32b_minimax_h3_int8_convrot.safetensors` | 25.3 GB | turns your words into instructions |
| `vae\minimax_h3_video_vae_int8_convrot.safetensors` | 2.6 GB | turns the maths into actual pixels |
| `vae\minimax_h3_audio_vae_fp32.safetensors` | 0.6 GB | the sound in your video |

> **Two more files are needed before the engine will start at all.** However you make videos, the
> launcher boots the engine from the *first-frame* checkpoint and folds that checkpoint's 8-step LoRA
> into it. So `minimax_h3_fl2va_pruned_int8_convrot.safetensors` (19.5 GB) and
> `minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors` (1.8 GB) are part of a working install,
> not extras for a mode you may never press. The two download links are under
> **First-frame / last-frame video (`FL2VA`)** below. Without them the
> engine cannot boot — the page now names the file it wanted instead of dying quietly, but it still
> cannot make a video from nothing.

> **One gotcha worth knowing about.** Tela's own documentation downloads weights to
> `%USERPROFILE%\.tela\models` (a folder starting with a dot). Telamisu tells the engine to look in
> `%LOCALAPPDATA%\tela\models` instead, so weights sitting in the dot folder will show up as
> *missing* on the page. Either download them the way this page says, or move the files across.

That is the video stack. Add the two boot files noted above, and everything after them is
genuinely optional — add whatever you want a button for, and the page greys out what is not there:

### First-frame / last-frame video (`FL2VA`) — +21.4 GB

**These two are the boot files** from the note above, whatever mode you plan to press. Two files into `%LOCALAPPDATA%\tela\models`:

* [`diffusion_models/minimax_h3_fl2va_pruned_int8_convrot.safetensors`](https://huggingface.co/Comfy-Org/MiniMax-H3/tree/main/diffusion_models)
  (19.5 GB) → `models\diffusion_models\`
* [`loras/minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors`](https://huggingface.co/Comfy-Org/MiniMax-H3/tree/main/loras)
  (1.8 GB) → `models\loras\`

### Still images (`H3-Image`) — +20.6 GB

* [`diffusion_models/minimax_h3_image_pruned_int8_convrot.safetensors`](https://huggingface.co/Comfy-Org/MiniMax-H3-Image/tree/main/diffusion_models)
  (19.5 GB) → `models\diffusion_models\`
* [`ostris_h3_image_vae_fp16.safetensors`](https://huggingface.co/ostris/ostris_h3_image_vae)
  (1.1 GB) → `models\vae\`
* it reuses the same 25.3 GB `text_encoders\qwen3vl_32b_minimax_h3_int8_convrot.safetensors` the video
  models boot with, so it costs no extra encoder

**The Tela engine and ComfyUI use the same four subfolder names** — `diffusion_models\`,
`text_encoders\`, `vae\`, `loras\` — which is why one library can serve both through
`extra_model_paths.yaml` (section 10). Two folders that look alike are still not the same thing,
though: the engine reads the folder named in `models-dir.txt`, and ComfyUI reads its own
`ComfyUI\models`. Dropping a Qwen 2.1 weight into the Tela folder, or an H3-Image weight into
ComfyUI's, leaves the file sitting there unread — the weights badge keeps calling it missing. Move it to
the other folder rather than renaming anything.

### The ×2 upscale button

The upscale pass from History needs two RelayVSR files, not one: a checkpoint and the VAE it decodes
with. The launcher searches the whole models folder for these two exact names and greys the button out
until both are present:

* `relayvsr_x2_lightx2v_int8_convrot.safetensors` → `models\diffusion_models\`
* `relayvsr_flash_vae_x2_fp32.safetensors` → `models\vae\`

Neither name is guessed from a guide — both are read out of `hub\telamisu-server.ps1` by
`install\selftest\files-agree-test.ps1`, which fails the moment the two lists disagree. What we
deliberately do not do is print a download link for them: their sizes and addresses have never been
verified from this side, so the engine's README stays the authority, under
[Native 2D/3D Upscaling](https://github.com/sfumato-ai/tela#native-2d3d-upscaling---upscaler--relayvsr--seedvr2),
which carries the line for the engine version you installed. With an engine present, `install.bat`
also reads `tela doctor --json` and lists what it can see; with none, the plan names both files and
says the button stays grey until they arrive. The page itself says the same in words, naming the file
it went looking for.

**Downloading by hand instead of with `tela pull`.** Every file above is a plain link on Hugging
Face — click it, press the *Download* button, and drop it in the subfolder named next to it. The
folders are fixed; the engine does not search around. If you prefer a command line and already have
Python, `pip install -U "huggingface_hub[cli]"` then
`huggingface-cli download Comfy-Org/MiniMax-H3 <path> --local-dir "$env:LOCALAPPDATA\tela\models"`
does the same job and retries better than a browser does.

Some of these repositories ask you to accept a licence and sign in with a free Hugging Face account
before they let a file through. If a download is refused, make an account, hit *Agree and access
repository* on the model page, then `huggingface-cli login` with a token from
[Settings → Access Tokens](https://huggingface.co/settings/tokens).

### 8 GB of VRAM or less: the small files

A small card is supported. The engine caps itself at whatever you budget and streams the rest from
the NVMe drive, at identical output — its own measurements at an 8 GB budget peak at **7.43 GiB** on
an RTX 4090 (+1.9% time) and **7.30 GiB** on an RTX 3090 (+2.6%), and it runs down to 3 GB. What you
trade is minutes, not quality. Two things follow from that.

**Every profile boots the 25.3 GB int8 text encoder.** Since v1.0.5 the `small` and `lite` profiles
name `text_encoders\qwen3vl_32b_minimax_h3_int8_convrot.safetensors` too — the 4-bit encoder is
retired, because with the locked int8 convrot checkpoint the engine coerces it to w4a8 and every
text-to-video job renders a coherent but UNRELATED scene. Streaming the bigger file under a small
RAM budget is the documented degraded start: slower, identical output — minutes, not quality.
If the encoder is missing, `install.bat` fetches it for you; by hand it is one line, and `--models`
points it at the folder this install actually uses — without it the engine writes to `~\.tela\models`:

```powershell
tela pull ref2va --yes --gpu auto --models "G:\tela\models" --quant dit=int8 --quant text=int8
```

**There is one video model, and it is the int8 pair.** The four-bit pair —
[`diffusion_models/minimax-h3-ref2va-int4.safetensors`](https://huggingface.co/sfumato-ai/MiniMax-H3-INT4)
plus its matching boot checkpoint `minimax-h3-fl2va-int4.safetensors`, 11.0 GB each instead of 19.5 —
was retired in v1.0.4. It only ever loaded with the turbo LoRA in `:branch` mode, and branch-attached
LoRAs render uniform black frames, so the launcher boots the int8 checkpoint, the `dit=int8` quant and
the `:fold` LoRA on every machine. Nothing asks you which one you want, and there is no smaller pair to
switch to if a render runs out of memory on a small card: on a card under 16 GB the plan says plainly
that the model is bigger than the card, the overflow spills to disk, and a render can fail. What helps
is getting other programs off the GPU and keeping clips short.

The two formats cannot be mixed inside one run anyway — the engine loads a single `--quant dit=` for the
whole session. An older `hub\profile.txt` may still carry a `w4a8` second line; `install.bat -Verify`
reports that the retired pair was asked for and that the int8 one boots regardless.

Budget-wise, `small` asks the engine for 7 GB of VRAM and 12 GB of RAM — deliberately *under* an 8 GB
card, because a budget larger than the card is how you get an out-of-memory death. If the drive
holding the models is nearly full, free space before rendering: weights, spill files and finished
videos all live there. You will see `preload_codecs degraded to disk` in the log. That is the normal
way a small box starts, not an error.

### A second PC: copy the folder instead of downloading again

Every weight is a plain file and the layout is the same on every machine, so a PC that already has
them can hand them over — far quicker than pulling 48 GB again.

```powershell
# on the new PC: copy from an external SSD or a share on the other machine
$dst = "$env:LOCALAPPDATA\tela\models"
robocopy "E:\tela-models" $dst /E /COPY:DAT /DCOPY:DAT /R:2 /W:5 /NP /MT:8
```

Then, in order:

1. `tela doctor` in a new window — it reads that folder and says what it can see.
2. Put the budget profile in `hub\profile.txt`, or let `install.bat` write it: `dedicated`, `lite` or
   `small`. It belongs to the *machine*, so the second PC usually wants a different answer from the
   first; the launcher and the page both read that file, and `HUB_PROFILE` still wins if you set it.
   A file with only that one line is fine — the launcher picks the video model from the card, and
   since v1.0.4 there is only one model it can pick (the int8 pair). An older `profile.txt` may carry
   a second line naming `w4a8`; `install.bat -Verify` says out loud that the retired four-bit pair was
   asked for and the launcher boots the int8 one anyway.
3. One engine per graphics card. Close ComfyUI while it renders — the two fight over VRAM and the
   loser dies.
4. The page listens on `127.0.0.1` only, on purpose. It drives the card in the same box as the page,
   so a weak laptop cannot point at a strong PC's GPU: install on each machine you want to render on.

## 4. Get Telamisu itself

**Without Git (easiest).** On the [repository page](https://github.com/knc-art/web-tela-telamisu),
press the green **Code** button → **Download ZIP**. Extract it somewhere sensible, for example
`C:\telamisu`. Inside you should see a folder called `hub`.

**With Git**, if you have it:

```powershell
git clone https://github.com/knc-art/web-tela-telamisu.git
```

Nothing is installed — there is no setup program, no registry entries, no administrator rights. The
whole app is one HTML page and one PowerShell script, and it runs from wherever you extracted it.
Moving the folder later is fine; just redo step 6 if you relied on `tela-home.txt`.

## 5. Do you need to tell it where the engine is?

Usually not. Telamisu looks in this order and stops at the first hit:

1. a `TELA_HOME` environment variable
2. a one-line file `tela-home.txt` in the Telamisu folder
3. `%USERPROFILE%\tela`
4. **`%LOCALAPPDATA%\tela`** ← where the engine installer puts it, so you are already done
5. `C:\tela`

If yours is somewhere else (an external drive is the common case), create the one-line file — that
beats a system-wide variable because it travels with the folder:

```powershell
Set-Content -Path C:\telamisu\tela-home.txt -Value 'E:\tela'
```

The folder it names must contain `bin\tela.exe`.

## 6. Let Windows run it

Two doors Windows puts in your way, both one-time:

**"Press any key…" then a blue SmartScreen box.** Windows is suspicious of programs you downloaded.
Press **More info**, then **Run anyway**. It will not ask again for that file.

**"Running scripts is disabled on this system."** Open PowerShell and run:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

That changes a setting for your user account only, keeps Windows' protection for scripts downloaded
from the internet, and needs no administrator rights. Undo it with
`Set-ExecutionPolicy -Scope CurrentUser Default` if you want.

## 7. First launch

Go into the `hub` folder and double-click **`telamisu.bat`**. What you should see, in order:

1. A black window that quickly minimises to the taskbar, titled **Telamisu sidecar**. That is the
   local server. **Leave it open** — closing it stops everything. It never talks to the internet;
   it only answers your own browser.
2. Your browser opening on `http://127.0.0.1:8796/`. If the browser does not open, type that
   address in yourself. `127.0.0.1` means "this computer" — nobody else on your network can see it.
3. A status strip at the top saying what it found: engine, weights, ffmpeg, ComfyUI, GPU, disk.
   Anything missing is named, with the path it looked in. Red is information, not failure — the page
   is deliberately blunt so you never have to guess.

If Windows asks about network access, tick **Private networks** and allow. The server binds to
loopback only, so this is about Windows being cautious, not about traffic leaving your machine.

To stop: double-click **`telamisu-stop.bat`**. To start again later: `telamisu.bat`.

## 8. Press Start engine

The engine does not load until you ask. Press **Start engine** and wait — this is the moment where
nothing seems to happen for a while. It is loading tens of gigabytes. The log pane scrolls with the
engine's own lines; when it settles and the status says it is serving on port `8765`, you are live.

Two lines you might see, and what they mean:

* `preload_codecs degraded to disk (need_gib=… avail_gib=…)` — your RAM is tight for the profile.
  The render still finishes, more slowly, using disk. Switch the profile to `lite` or close Chrome.
* An out-of-memory error — something else is holding your GPU. Close ComfyUI, games, and Chrome's
  hardware acceleration. The rule on one graphics card is one engine at a time.

## 9. Your first video

Pick **T2VA** or **Ref2VA** (Ref2VA wants a reference picture of the thing you want on screen —
face-forward, well-lit, single subject works best). Keep every setting at its default. Write a
prompt the way you would describe a shot to a cameraman — one subject, one action, one camera move,
one light:

```
A woman in a green coat turns from the window as the door opens, 35mm,
soft afternoon light from camera left, handheld with a slight sway.
```

Press generate and wait: minutes on an RTX 4090, considerably longer on a 3060, and much longer
again if you are on a small card and the engine is spilling to disk. This is normal on the first
job — later ones are faster because parts of the model stay warm.

Your finished file lands in `%LOCALAPPDATA%\tela\output` and shows up in the **History** tab, where
you can play it, compare two renders side by side, or run the ×2 upscale pass on it.

Two honest expectations: the first render of the day is slow, and the first *few* prompts you write
will be worse than the ones after you read
[MiniMax's own video prompting guide](https://huggingface.co/MiniMaxAI/MiniMax-H3/blob/main/docs/VIDEO_PROMPT_WRITING_GUIDE_base_en.md).
Six short sentences beat one long paragraph.

## 10. Optional: ComfyUI, for two still-image buttons

Skip this entirely if you are here for video.

The **Qwen Image 2.1 Turbo** and **Z-Image Turbo** buttons submit a graph to a running ComfyUI
instead of using the Tela command line. So you need ComfyUI installed yourself — Telamisu ships the
two graphs, not the program and not their weights.

1. Install ComfyUI for Windows following
   [the official guide](https://docs.comfy.org/installation/comfyui_portable_windows).
2. Leave it at the default location, `%USERPROFILE%\ComfyUI_windows_portable` — that is what
   Telamisu looks for. Somewhere else — a ComfyUI-Easy-Install folder, another drive — copy
   `comfy-home.example.txt` to `comfy-home.txt` in the Telamisu folder (next to `tela-home.txt`) and put
   your path on its one line, or set the `COMFY_HOME` environment variable. Both portable layouts are
   understood: the official `python_embeded\` and Easy-Install's `python\`. **Those files are read once,
   when the hub starts** — editing one does nothing until you close the Telamisu window and run
   `hub\telamisu.bat` again. Same rule as `tela-home.txt`.
3. Download the still-image weights through ComfyUI's own manager, or from the model pages the
   workflow names. They do not have to sit inside ComfyUI's own `models` folder: if your library lives
   on another drive and is mounted into ComfyUI through `extra_model_paths.yaml`, Telamisu reads that
   same file, so a weight found through it counts as installed. The weights badge and `/imagemodels`
   print every folder it looked in, in the order it looked.
4. ComfyUI listens on port `8188`, and you start it yourself with its own `run_nvidia_gpu.bat`.

One warning that saves a lot of head-scratching: **do not keep ComfyUI and the Tela engine loaded on
the same graphics card at the same time.** They will fight over VRAM and the loser dies with an
error that looks like a model bug. Telamisu stops the engine before a command-line pass and restarts
it afterwards for exactly this reason — you only have to remember it for ComfyUI.

There is one case Telamisu cannot fix for you: a ComfyUI **you** started from your own launcher. It
answered on `:8188`, but the hub did not spawn it, so the hub will not kill it — and the Tela engine
then cannot get the card. You will know because **the H3-Image row in the model dropdown goes grey**,
with the reason under it in red. Close that ComfyUI (or press **Free GPU**) and reload the page, and the
row comes back. Qwen 2.1 Turbo and Z-Image are unaffected: those render *on* that ComfyUI, so an
instance you started yourself is exactly what they want.

**Which still-image model on a small card.** On 8–12 GB, use **Qwen Image 2.1 Turbo** — it runs inside
ComfyUI, takes ~4 seconds warm, and never has to swap weights with the video engine. H3-Image wants the
card to itself, restarts the engine ~18 s each way, and is the one to leave for a 24–32 GB machine. The
dropdown picks Qwen by default for that reason.

## 11. When something is wrong

Two pages tell you the truth in plain text. Paste either into a browser tab:

* `http://127.0.0.1:8796/healthz` — is the sidecar up, what does it think it has
* `http://127.0.0.1:8796/doctor` — the engine's own hardware report

The log file is `%LOCALAPPDATA%\tela\logs\telamisu-hub.log`.

If the **installer** stopped part-way, the two files it writes are in the Telamisu folder:
`install-log.txt` (what it decided) and `install-run.log` (everything the commands it ran for you
printed, in order). `install-run.log` is usually the one that names the reason.

| What you see | What it means | What to do |
|---|---|---|
| Installer stops at the engine with an exit code and no reason on screen | the engine's own installer did say why, but it said it to a file | open `install-run.log` — the last lines are repeated on screen too. Antivirus and a network filter are the usual two; if it printed nothing at all, try the same step from a browser copy of the installer script |
| A folder appeared with an odd name such as `y`, and the weights went to the system drive | an older version of the installer read any typed word as a folder path | delete that folder by hand and run `install.bat` again — a folder question now takes `E`, a whole path like `E:\tela\models`, or Enter for what it offers |
| "the model files go on D:, not the E: picked above" | the folder you typed is on a different drive than the one you chose | it is only a warning and the install continues on that folder; to change it, press Ctrl-C and run it again |
| Browser: "can't connect to 127.0.0.1" | the sidecar is not running | the Telamisu window was closed or crashed — read the log, run `telamisu.bat` again |
| "Telamisu did not answer on port 8796 within 30 seconds" | something already owns the port, or scripts are blocked | run the execution-policy line from step 6; or pick another port — in PowerShell: `$env:HUB_PORT = '8797'` then `hub\telamisu.bat` |
| "no Tela engine at …\bin\tela.exe" | Telamisu is looking in the wrong folder | step 5, or set `TELA_HOME` |
| A red weights badge naming a file | that file is not in the folder the engine was told to use | put it in `%LOCALAPPDATA%\tela\models\<subfolder>` — mind the dot-folder gotcha in step 3 |
| Engine starts then dies, out of memory | the card is too full | close ComfyUI and Chrome's hardware acceleration; try the `lite` profile |
| Log: "this card will run the 19.5 GB one, which is bigger than its memory" | a card under 16 GB is starting the only video model there is | it is a warning, not a stop: renders still start, they just spill to disk and can fail. Close ComfyUI and Chrome's hardware acceleration, keep clips short, and make stills on Qwen Image 2.1 Turbo instead |
| `-Verify`: "profile.txt asks for … but it is not under …" | the second line of `hub\profile.txt` names the other video model than the files on disk (common after copying a `models` folder) | run `install.bat` and pick the model you actually have, or fetch the other pair |
| `preload_codecs degraded to disk` | RAM is tight | `lite` profile, or more free RAM; renders still finish |
| Render fails around 90 % with a write error | disk full — spill files are greedy | free 20 GB; delete old `spill\` contents when nothing is rendering |
| Upscale refuses your `.mov` / `.webm` | no ffmpeg | step 2 |
| Everything says "missing" on a machine that clearly has it | the folder is on a drive that moved, or a `tela-home.txt` points at an old path | step 5 |
| The page lists no models although the weight files are on disk | the weights live on another drive and `models-dir.txt` is missing, empty, or points at a drive that is not plugged in | write the folder into `models-dir.txt` at the repo root, or set `TELA_MODELS`, then relaunch — step 5 |
| A still image fails with "ComfyUI rejected the workflow (500) - Server got itself in trouble" | on builds before this fix the prompt was sent in the wrong encoding whenever it held something outside plain English - Cyrillic, an emoji, a curly dash - and ComfyUI refused to read the request at all; its own log said `UnicodeDecodeError: 'utf-8' codec can't decode byte 0x..` | update. On an older build, write the prompt in plain ASCII and it works; the real fix is that the prompt now goes over the wire as UTF-8 with every odd character escaped |
| The first still works and every one after it says "ComfyUI was stopped while this render waited in the queue" | on builds before this fix, a prompt queued against a ComfyUI that was *already* running was assumed dead without the port ever being asked, and the log wrote nothing about it | update. On an older build, close ComfyUI first and let Telamisu start it itself - the path that starts the engine was the one that worked |
| The H3-Image row in the model dropdown is greyed and says ComfyUI is holding the GPU | something answers on `:8188` that this hub did not start — a ComfyUI from your own launcher. The hub leaves it alone, so the Tela engine cannot get the card, and the row is disabled instead of failing with a `409` | close that ComfyUI or press **Free GPU**, then reload the page (F5) — the grey-out is refreshed on page load. Or just use Qwen 2.1 Turbo, which renders on that ComfyUI |
| The two image buttons say `missing weights` although ComfyUI itself loads those files happily | the weights live in a library mounted through `extra_model_paths.yaml`, and an older build only looked in ComfyUI's own `models` folder and the Tela one | update — the sidecar reads that yaml now. The message itself lists every folder it searched, so the path that is missing is on the screen rather than guesswork |
| A second launch opens a page that seems frozen | you are looking at an old tab of a stopped sidecar | close the tab, run `telamisu.bat`, open a fresh tab |
| PowerShell: "cannot load file because running scripts is disabled" | execution policy | step 6 |
| Antivirus quarantined `tela.exe` | false positive on an unsigned binary | restore it and exclude the folder; if you cannot verify the download, re-download from the releases page |

## 12. Asking for help

Open [an issue](https://github.com/knc-art/web-tela-telamisu/issues/new?template=bug_report.yml)
and paste, in this order: what you expected, what you saw, the exact wording of any red badge, then
the JSON from `/healthz` and `/doctor`, plus your graphics card, RAM and free disk. That is usually
enough for someone to answer without twenty questions back.

If *the installer itself* is behaving oddly - too chatty, or a detail you want to read for
someone - `install.bat -Verbose` prints everything it does: every file it skipped, the whole plan
table, and every command's full output as it runs. The quiet default keeps only the decisions and
their reasons, and the same words still land in `install-log.txt` and `install-run.log`.

Problems *inside* the engine — a CUDA error, a weight that will not load, a render that looks wrong
at the pixel level — belong to [sfumato-ai/tela](https://github.com/sfumato-ai/tela), because that
is where the behaviour lives. Telamisu's job is to report the state honestly; if `/doctor` says one
thing and `tela.exe` does another, the conversation is upstream.

## What this did to your machine

Everything lives in two places, and deleting them removes the lot:

```
%LOCALAPPDATA%\tela\        engine + weights + your videos + logs + spill
C:\telamisu\                this app (or wherever you extracted it)
```

Nothing runs as a service, nothing is scheduled, nothing is registered, nothing is installed for
other users, and nothing leaves your computer: both servers bind to `127.0.0.1`, which means only
programs on this machine can reach them. There is no account, no telemetry and no licence check
calling home. Your videos are yours, subject to the model licence and your rights over anything you
fed in.

### What you agreed to by installing this

* **Tela** — BUSL-1.1: free for personal, academic, evaluation and commercial use under $1M in
  revenue or funding; production use above that, or offering it as a hosted API, needs a licence
  from the author. Read [their LICENSE](https://github.com/sfumato-ai/tela/blob/main/LICENSE).
  It is why this repository cannot hand you the engine or an installer that fetches it for you.
* **The weights** — the MiniMax-H3 Community Licence, its own terms. Read the licence linked on the
  model page before redistributing anything.
* **Telamisu (this code and these docs)** — Apache 2.0. The name and the logo artwork are not
  covered by that grant; see [BRAND.md](BRAND.md).

---

Next: [what the pages do](ARCHITECTURE.md), or back to [the README](../README.md).
