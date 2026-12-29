# Telamisu

A local web console for running [Tela](docs/ENGINE.md) — a local video model — on one Windows
box, from the browser. Start and stop the engine, watch it think, queue video and still-image
jobs, browse what it rendered, and upscale existing files. No cloud, no queue service, no
account: one PowerShell process on `127.0.0.1` and one page.

**Telamisu is the client. It is not the model.** Tela (`tela.exe`) is a separate, third-party
program under the [Business Source License 1.1](docs/ENGINE.md#the-engine-is-not-open-source) and
is **not** part of this repository — no engine binary, no weights, no `.safetensors`, no rendered
output. You install it yourself, point `TELA_HOME` at it, and Telamisu drives it.

<img src="assets/img/telamisu-logo.webp" alt="Telamisu" width="527" height="137">

## What you get

| | |
|---|---|
| **Engine control** | start / stop `tela.exe serve`, memory profile per start, live log with the engine's own decision lines, VRAM / RAM / spill read-outs, `tela doctor` passthrough |
| **Video** | T2VA (prompt), Ref2VA (prompt + reference image), FL2VA (prompt + first frame) with honest requirement badges, batch runs |
| **Stills** | H3-Image through the Tela CLI; Qwen Image 2.1 Turbo and Z-Image Turbo through a local ComfyUI |
| **Upscaling** | a ×2 RelayVSR pass on any finished render, straight from History. The sidecar still carries the whole `tela render --upscaler` knob set (scale, quant, detail, tiles, overlap, noise, crf, pixel format, vram budget) on its `/upscale/*` routes; the drag-and-drop studio that used to wrap them was removed and is not coming back — [the history](docs/HISTORY.md) says why |
| **History & Compare** | every render that landed in the output folder, side-by-side comparison of two of them |

## Requirements

* **Windows** with **PowerShell 5.1** (ships with Windows). The sidecar is a plain user process —
  a localhost `HttpListener` needs no admin rights.
* The **Tela engine** installed and working, with its weights. Starting from a clean machine,
  follow [docs/INSTALL.md](docs/INSTALL.md) — it covers the engine install and the ~48 GB of
  weights, neither of which this repository is allowed to hand you.
  [docs/ENGINE.md](docs/ENGINE.md) is the reference for what each piece does.
* Optional: a **ComfyUI** install for the two Comfy-backed still modes, and **ffmpeg** on `PATH`
  (or `FFMPEG_HOME`) for input formats Tela cannot read natively.
* **NVIDIA RTX 20 / 30 / 40 / 50** with 8 GB+ VRAM and about 120 GB of free disk — the engine needs
  CUDA, so AMD cards, GTX 10/16 and integrated graphics are out. 16 GB+ VRAM and 64 GB+ host RAM is
  the comfortable case for the default `dedicated` profile; below that start on `lite` and the engine
  spills to disk — same output, slower.
  [Check your card in 30 seconds](docs/INSTALL.md#0-will-this-run-on-this-pc).

**Before you download, the honest part.** This repository is about 2.5 MB of scripts, docs and one HTML
page. The engine and its ~50 GB of weights are fetched by `install.bat` from GitHub and Hugging Face, so
a first run from a clean machine takes **1–4 hours** on a normal broadband connection and needs roughly
**50 GB free** to start (≈61 GB with still-images, ≈120 GB if you want every model). A progress bar that
looks stuck in that window is a large download, not a broken zip. If a second PC already has the weights,
[copy the folder instead](docs/INSTALL.md#a-second-pc-copy-the-folder-instead-of-downloading-again).

## Run it

**Nothing installed yet?** Double-click `install.bat` in this folder — [START-HERE.txt](START-HERE.txt)
is that on one page, for a machine you are setting up by hand. It reads your graphics card, memory and
drives and decides the four things it used to ask about: which drive the weights live on, what you want
to make, which video model the card can hold, and how much memory the engine may use. Each decision is
printed with the reason beside it, then one plain-English plan — every file with its size, the free
space afterwards, the exact third-party commands it means to run. Nothing is put to you;
`install.bat -Ask` is there when you would rather choose those four yourself. `powershell -File
install.ps1 -DryRun` prints that plan and stops without touching the disk; `-Verify` re-checks an
existing install. This is new: [docs/BOOTSTRAP.md](docs/BOOTSTRAP.md) ends with what has been tested and
what has not. Every step it takes is the step-by-step path in [docs/INSTALL.md](docs/INSTALL.md), which
stays correct.

Nothing installed yet, and you would rather type it? Use
[docs/INSTALL.md](docs/INSTALL.md) instead — it starts from an empty
machine. The four lines below assume the engine and its weights already exist somewhere on this PC:

```bat
git clone https://github.com/knc-art/web-tela-telamisu.git
cd web-tela-telamisu\hub
telamisu.bat
```

The launcher finds the engine, creates its working folders, starts the sidecar and opens
`http://127.0.0.1:8796/`. An engine installed with the official one-liner lands in
`%LOCALAPPDATA%\tela`, which the launcher probes, so that is usually zero-config. Stop everything
with `telamisu-stop.bat`.

If PowerShell blocks the script:
`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

Nothing on the first-run list? The page tells you exactly what it cannot find rather than
guessing — that is deliberate, see [honesty rules](docs/ARCHITECTURE.md#honesty-rules).

## Configuration

Everything is optional; the defaults are what this project runs on.

| Variable | Read by | Meaning |
|---|---|---|
| `TELA_HOME` | launcher, sidecar | folder holding `bin\tela.exe` plus `models\`, `output\`, `spill\`, `uploads\`, `logs\`. Probe order: env → `<repo>\tela-home.txt` → `%USERPROFILE%\tela` → `%LOCALAPPDATA%\tela` → `C:\tela` |
| `TELA_MODELS` | launcher, sidecar | where the weight files live. Order: env → `<repo>\models-dir.txt` → `<TELA_HOME>\models`. `install.bat` writes that one-line note from the drive you picked, so weights kept on a second drive are found on every start |
| `TELA_SPILL_DIR` | launcher, sidecar | scratch a render writes. Defaults to `spill` beside the weights, so a long render fills the drive you chose for them |
| `HUB_PORT` / `TELAMISU_PORT` | launcher, sidecar | port for the page (default `8796`). The page also accepts `?port=` and remembers it |
| `HUB_PROFILE` | launcher | `dedicated` (default) or `lite` |
| `COMFY_HOME` | sidecar | ComfyUI root for the still-image modes. Order: env → `<repo>\comfy-home.txt` → `%USERPROFILE%\ComfyUI_windows_portable`. Copy `comfy-home.example.txt` to start one; read at hub start-up, so restart after editing |
| `COMFY_MODELS_DIR` | sidecar | an extra models volume mounted into ComfyUI, if you keep weights on another drive |
| `FFMPEG_HOME` | sidecar | folder with `ffmpeg.exe` / `ffprobe.exe`, if they are not on `PATH` |

Engine-side settings the launcher passes on (`TELA_MODELS`, `TELA_OUTPUT_DIR`, `TELA_SPILL_DIR`,
`TELA_UPLOAD_DIR`) are derived from `TELA_HOME` and from where the weights ended up — set them yourself only if you want the data
somewhere else.

## Repository layout

```
hub/                    the app: page, sidecar, launchers, ComfyUI workflow templates
  telamisu.html         the single-page app (no build step, no framework, no CDN)
  telamisu-server.ps1   the local sidecar: engine lifecycle, CLI passes, file serving
  telamisu.bat          start     telamisu-stop.bat  stop
  *-workflow.json       ComfyUI graphs for the Qwen / Z-Image still modes
docs/                   install guide, architecture, engine notes, history, brand rules
assets/img/             the logo lockup (see the brand note below)
.github/workflows/      CI: parse, validate and leak-check the shipped files
VERSION                 the single source of the version number
```

## API surface

`GET /` serves the page; everything else is JSON with CORS open **on localhost only**. Full list
in the header comment of [`hub/telamisu-server.ps1`](hub/telamisu-server.ps1) and in
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#the-sidecars-routes). Short version: `/healthz`,
`/start`, `/stop`, `/gpu/free`, `/log`, `/perf`, `/doctor`, `/disk`, `/outputs…`, `/image/render`,
`/image/status`, `/upscale…`, `/local/file`.

The browser talks to the engine's own API on `127.0.0.1:8765` directly for video jobs — the
sidecar deliberately does not proxy it.

## Licensing and brand

* **Code and documentation:** Apache License 2.0 — see [LICENSE](LICENSE). Copyright belongs to the
  authors listed in the git history.
* **The Tela engine is not covered by that licence.** It is distributed by its own author under
  BUSL-1.1; this repo contains no part of it. Read its licence before you redistribute anything.
* **The Telamisu name and logo artwork are not licensed by the Apache grant.** The logo lockup in
  `assets/img/` was drawn by KNC Studio for this project and stays proprietary — see
  [docs/BRAND.md](docs/BRAND.md).
* Model weights you download have their own licences. Rendered output belongs to you, subject to
  the model licence and your own rights over any input you fed in.

## Contributing

Start with [CONTRIBUTING.md](CONTRIBUTING.md) — it covers the two constraints that catch people
out: PowerShell **5.1** compatibility (no `??`, no ternary, `Get-Content -Encoding Byte`) and the
rule that the page and the sidecar are hand-written with no build step, so diffs stay reviewable.

Security notes: [SECURITY.md](SECURITY.md). This is a localhost tool with no authentication;
please do not expose it to a network.

## Version

`1.0.6` — see [CHANGELOG.md](CHANGELOG.md). Downloads are on
[Releases](https://github.com/knc-art/web-tela-telamisu/releases); `docs/HISTORY.md` summarises what came
before the first public one.
