# The engine (Tela) — and what that means for you

**Telamisu does not contain Tela.** This file is the honest summary of what Telamisu expects to
find on your machine. For anything factual about the engine — version, licence terms, change date,
system requirements — read the licence and documentation that came *with the engine*, not this
page.

## The engine is not open source

Tela is distributed by its own author under the **Business Source License 1.1** (the licence text
names the licensor and the product; it is a source-available, non-compete licence that converts to
an open licence on a date the licensor sets). Practical consequences:

* you may install it and use it according to that licence
* you may **not** copy it into this repository, fork it, redistribute it or ship an installer that
  quietly downloads it for other people
* nothing in this repo's Apache 2.0 licence applies to the engine, its weights, or its native
  dependencies

The same separation applies to model weights (each with its own licence) and to ComfyUI (its own
licence). Telamisu is only the client.

## Where it must live

The engine lives in a working folder — `TELA_HOME` — with this shape:

```
%TELA_HOME%\
  bin\tela.exe          the engine (never committed, never in this repo)
  models\               .safetensors weights you downloaded yourself
  output\               finished renders  ← the History panel reads this
  uploads\              reference images and first frames you picked on the page
  spill\                engine disk spill (can be tens of GB)
  logs\                 serve-stdout.log, serve-stderr.log, telamisu-hub.log
```

Telamisu finds it through `TELA_HOME`, an optional one-line `tela-home.txt` at the repo root, or by
probing `%USERPROFILE%\tela`, `%LOCALAPPDATA%\tela` and `C:\tela`. If none of that contains
`bin\tela.exe`, the sidecar still starts and the page says what is missing — that behaviour is
intentional, so a fresh checkout is diagnosable rather than mysteriously blank.
The weights folder resolves the same way, in the same order, in the launcher and the sidecar:
`TELA_MODELS`, then a one-line `models-dir.txt` at the repo root (also git-ignored, written by
`install.bat` from the drive you chose), then `<TELA_HOME>\models`. The note counts only while the
folder exists, so unplugging the drive it points at falls back to `<TELA_HOME>\models` rather than
showing an empty library. Render scratch defaults to `spill` beside the weights, so a long render
fills the drive you picked for them; `TELA_SPILL_DIR` overrides it.

## What the sidecar actually runs

| Command | Used for |
|---|---|
| `tela.exe serve` | the HTTP API on `127.0.0.1:8765` that does the generation |
| `tela render --frames 1 …` | an H3-Image still (no serve route for it) |
| `tela render -i <file> --upscaler <spec> …` | every upscaler pass |
| `tela doctor --json` | reported verbatim at `GET /doctor` (3-second cache) |

The sidecar stops `serve` before a CLI pass and restarts it afterwards, because one GPU does not
host both.

A render whose `--cfg` is above 1.0 must carry a `--prompt-neg`; the engine rejects the combination
otherwise (`cfg: --cfg > 1.0 requires a non-empty --prompt-neg`) and exits 1 before loading weights. H3-Image
defaults to CFG 4.5, so the sidecar always writes the negative prompt to a file beside the prompt file
and passes it as `@path`, exactly like the prompt itself.

## Memory profiles

Three profiles, passed as engine flags at start-up. **The numbers below are what this project's own
box was tuned for (32 GB VRAM, 128 GB host RAM) — treat them as an example, not a recommendation.**
Scale them to your hardware; the engine will happily spill to disk on a smaller budget and be slow.

| Profile | `--vram` | `--ram` | GPU share | text encoder weight |
|---|---|---|---|---|
| `dedicated` | `28gb` | `64gb` | 85 % | `qwen3vl_32b_minimax_h3_int8_convrot.safetensors` |
| `lite` | `10gb` | `14gb` | 40 % | `qwen3vl_32b_minimax_h3_int8_convrot.safetensors` |
| `small` | `7gb` | `12gb` | 40 % | `qwen3vl_32b_minimax_h3_int8_convrot.safetensors` |

`small` is for a card with 10 GB of VRAM or less. Both of its budgets sit *under* what the card
actually has, because a budget bigger than the GPU is how an out-of-memory death starts. Every
profile names the same int8 convrot text encoder — the 4-bit one must NOT be used (see the
garbage warning below) — and since v1.0.4 every profile boots the same int8 video pair, which the
sidecar checks before it launches, naming a missing file instead of letting the engine
die part-way through.

The video checkpoint comes in one format now, so the `--checkpoint`, the `:fold` LoRA
suffix (`:branch` belonged to the retired four-bit files) and the `--quant dit=` all move
together — the engine takes one `dit=` quantisation for a whole session, and mixing the two
formats in one command is how you get a checkpoint that loads and produces garbage.

Those two budget columns are not only for the long-running engine. A still and an upscale are separate
`tela render` runs started while serve is stopped, and they carry the `--ram` of the profile in use
rather than a fixed `64gb`: a 16 GB laptop that promises 64 GB has its process killed by Windows where
it should have spilled to the NVMe and been slow. A still's `--quant dit=` is read off the image
checkpoint actually found in the models folder — the one this installer fetches is int8, and there is
no four-bit image DiT to fetch — so it deliberately does not follow the video answer. One run, one
quantisation, and the two runs load different DiTs.

The profile the page opens with is resolved in this order — `-DefaultProfile`, then `HUB_PROFILE`,
then the first line of `hub\profile.txt`, then `dedicated`. `/healthz` reports the result as
`default_profile` and the page adopts it, so a small box needs nothing typed at all. The three
numbers live once in the sidecar (`$Profiles`) and are copied into the page's `PROFILES` map; if
they ever disagree, the preflight advertises a budget the engine never got.

Why they are this high: the H3 stack is roughly 46 GB of weights (DiT ≈19.5 + text encoder ≈25.3 +
image VAE ≈1.1) and the engine preloads ≈25.3 GB of codecs. A host budget with too little headroom
shows up as a degraded start rather than an error:

```
codecs preload_codecs degraded to disk (need_gib=25.28 avail_gib=25.57 total_gib=26.00)
```

If you see that line, your `--ram` is too small for the weights you are loading — the render will
still finish, slowly, out of `spill\`.

`dedicated` means *nothing else on the GPU*: no browser hardware acceleration, no ComfyUI, no other
serve process. One engine at a time is a hard rule, enforced by the sidecar
([architecture notes](ARCHITECTURE.md#one-sidecar-one-engine)).

## Weights the page looks for

Names move with engine versions, so treat these as "what this release was built against", and let
the page's `/doctor` and the still-image model list tell you what is present on your machine.

* text encoder: the `qwen3vl_32b_minimax_h3_*` file named by the profile above — every mode needs it
* video: `minimax_h3_ref2va_pruned_int8_convrot.safetensors` (Ref2VA / T2VA) or
  `minimax_h3_fl2va_pruned_int8_convrot.safetensors` (FL2VA) +
  `minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors` (LoRA, `:1:fold`)
* video and audio decoding, needed by both: `minimax_h3_video_vae_int8_convrot.safetensors`,
  `minimax_h3_audio_vae_fp32.safetensors`
* stills (H3-Image): `minimax_h3_image_pruned_int8_convrot.safetensors`
* the ×2 pass from History: its RelayVSR checkpoint (the page names the file it wanted)

The video set is one command — `tela pull ref2va --yes` fetches the DiT, text encoder and both video
VAEs into `$TELA_MODELS` with checksums — see
[INSTALL.md](INSTALL.md#3-download-the-weights) for the rest.

A missing file is reported as missing, with the expected path — the page never pretends a mode is
ready.

## Optional neighbours

**ComfyUI** — the Qwen Image 2.1 Turbo and Z-Image Turbo still modes submit a graph to a local
ComfyUI (`COMFY_HOME`, port 8188) instead of using the Tela CLI. `hub\qwen21-t2i-workflow.json` and
`hub\zimage-t2i-workflow.json` are the graphs; they are read from the sidecar's own folder, so they
work wherever you clone this repo. Weight lookups span `ComfyUI\models` plus an optional
`COMFY_MODELS_DIR` volume, which is how a models library on a second drive stays visible.

**ffmpeg** — needed for any input format the engine cannot read natively (everything except `.mp4`
and `.png`). Put `ffmpeg.exe` / `ffprobe.exe` on `PATH`, or set `FFMPEG_HOME`. Without them only
`.mp4` and `.png` inputs can be upscaled; everything else is refused before a process starts.

## Ports

| Port | What | Configurable |
|---|---|---|
| `8796` | Telamisu page + sidecar | `HUB_PORT` / `TELAMISU_PORT`, `-Port`, `?port=` |
| `8765` | Tela serve API | engine's own setting |
| `8188` | ComfyUI | ComfyUI's own setting |

All three bind to loopback. Telamisu has no authentication — see
[SECURITY.md](../SECURITY.md).

## Getting help with the engine

Version, quantisation, checkpoint behaviour, VRAM errors from inside `tela.exe` and anything about
weights belong to the engine's author, not this repository. Before opening an issue here, run
`GET /doctor` and `GET /healthz`: if the sidecar reports the truth and the engine disagrees with
it, the conversation belongs upstream.
