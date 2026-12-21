# Architecture

Three programs, one machine, one page.

```
  browser  http://127.0.0.1:8796/          ← telamisu.html, served by the sidecar
     │
     │  JSON + CORS, localhost only
     ├──────────────────────────────►  sidecar  telamisu-server.ps1  :8796
     │                                    │  spawns / kills, tails logs, reads files
     │                                    │
     │                                    ├──►  tela.exe serve   :8765   (the engine)
     │                                    └──►  ComfyUI          :8188   (still-image modes only)
     │
     └──►  :8765 directly  ← video generation jobs are posted straight to the engine
```

## Why a sidecar at all

A browser cannot start a process, tail a file, or run `tela render --upscaler`. Everything the
engine's HTTP API does not offer goes through the sidecar:

* **lifecycle** — start/stop with a memory profile, and never two engines at once
* **CLI-only work** — H3-Image stills and every upscaler pass (the engine's serve API has no
  upscaler route)
* **the filesystem** — listing and streaming output, ingesting finished jobs out of `%TEMP%`,
  opening a folder, reading the log
* **honesty** — `/healthz`, `/disk` and `/doctor` report what is *actually* true right now

It is deliberately not a proxy. The engine is CORS-open on loopback, so the page posts video jobs
to `:8765` itself; that keeps a long-running generation off the sidecar and means a sidecar restart
never interrupts a render.

## Process and file map

| Thing | Where | Notes |
|---|---|---|
| page | `hub\telamisu.html` | served at `GET /`, no build step |
| sidecar pid | `hub\telamisu-hub.pid` | written at start-up, deleted by the stopper |
| engine pid | `hub\telamisu-serve.pid` | only when *this* sidecar started the engine |
| ComfyUI pid | `hub\telamisu-comfy.pid` | only when *this* sidecar started ComfyUI |
| sidecar log | `%TELA_HOME%\logs\telamisu-hub.log` | `Write-HubLog`, timestamped |
| engine log | `%TELA_HOME%\logs\serve-stdout.log`, `serve-stderr.log` | written by the engine; `/log` merges and tails them by byte offset |
| renders | `%TELA_HOME%\output\` | the History panel reads this folder, nothing else |
| uploads | `%TELA_HOME%\uploads\` | files staged for an upscale pass |
| spill | `%TELA_HOME%\spill\` | the engine's disk spill — can be tens of GB, never committed |

Pid files mean "we started it". If you start `tela.exe serve` yourself, the sidecar finds the
engine by port and leaves the pid file alone — which is also how it refuses to double-book.

## One sidecar, one engine

Exactly one sidecar may own `tela.exe`. At start-up the sidecar looks for other sidecars' pid files
under `TELA_HOME` and refuses to start if one is alive, rather than letting two processes fight over
the GPU. The port number is free (`HUB_PORT`, `TELAMISU_PORT`, `-Port`, and `?port=` on the page) —
the exclusivity is about the engine, not the port.

Two engines at once is the single most expensive mistake available on this machine: both pre-load
~46 GB of weights and the second one dies with an OOM that looks like a model bug.

## The sidecar's routes

Full list with parameter detail in the header comment of
[`hub/telamisu-server.ps1`](../hub/telamisu-server.ps1). Grouped:

* **state** — `GET /healthz` (what is up, and where everything lives), `/perf`, `/disk`, `/doctor`
* **lifecycle** — `GET /start?profile=dedicated|lite`, `GET /stop`, `GET /gpu/free` (ask the engine
  to drop its weights and keep `serve` up), `POST /comfy/stop`
* **log** — `GET /log?since=<byte offset>`, `GET /rawlog`
* **output** — `GET /outputs`, `/outputs/file?i=|name=`, `/outputs/open`, `/outputs/folder`,
  `GET /outputs/ingest?job=` (rescue a finished job from `%TEMP%` before its ~1 h TTL)
* **stills** — `POST /image/render`, `GET /image/status`, `GET /image/cancel`, `GET /imagemodels`
* **ComfyUI** — `GET /comfy/status`, `POST /comfy/stop`, plus graph submission for the Qwen /
  Z-Image rows; `hub\*-workflow.json` are the graphs
* **upscale** — `GET /upscale/engines`, `POST /upscale/upload` (raw body = file bytes),
  `GET /upscale/pick` + `/upscale/pick/result` (native file dialog), `GET /uploads/file`,
  `GET /local/file?path=`, `POST /upscale/studio`, `/upscale/studio/status`,
  `/upscale/studio/cancel`, `GET /upscale/run`
 The sidecar answers all of these; the page only reaches for the two the ×2 pass needs —
 `/upscale/engines` to fill the choices, `/upscale/run` to do the work. The dedicated drag-and-drop
 Upscale studio was removed and is not coming back: `enterStudio()` refuses, so neither a click nor
 older saved state can half-open it. The other routes are simply the API underneath, documented
 because the sidecar does answer them
 ([history](HISTORY.md#the-shape-of-the-work)).
* **meta** — `OPTIONS *` → 204, `HEAD` → headers only, anything else → 405/404 with a JSON error

Every response carries `Access-Control-Allow-Origin: *` and `Cache-Control: no-store`, and errors
are `{ "error": { "code": "...", "message": "..." } }` with an honest status.

## Path resolution

Nothing in the code knows a drive letter. `$TelaHome` resolves in this order:

1. `TELA_HOME`
2. `tela-home.txt` at the repo root (one line, git-ignored — the per-machine escape hatch)
3. the first of `%USERPROFILE%\tela`, `%LOCALAPPDATA%\tela`, `C:\tela` that contains `bin\tela.exe`
4. `%USERPROFILE%\tela` as a fallback, so the page can still start and *report* the miss
`$ModelsDir` and the render scratch folder resolve the same way, in the same order on both sides:
`TELA_MODELS`, then a one-line `models-dir.txt` at the repo root while that folder exists, then
`<TELA_HOME>\models`. `install.bat` writes that note from the drive it was told to use, which is how
weights kept on a second drive are found at every start instead of looking like an empty library; a
note naming a folder that is not there falls through to the default rather than reporting nothing.
Scratch defaults to `spill` beside the weights, so a render fills the drive chosen for them, and
`TELA_SPILL_DIR` overrides it. `install/selftest/path-handoff-test.ps1` runs the launcher and the
sidecar's own shipped lines over seven machines and fails the moment the two disagree.

The resolved values are published on `/healthz` (`home`, `models_dir`, `output_dir`, `spill_dir`,
`uploads_dir`, `logs_dir`, `ffmpeg`, `comfy`, `version`) and the page renders every path it shows
the user from that payload, so a fresh checkout on another drive tells the truth. `COMFY_HOME`,
`COMFY_MODELS_DIR` and `FFMPEG_HOME` work the same way: environment first, sensible default second,
and a missing tool degrades to "this mode is unavailable" instead of a crash.

## The two behaviours worth memorising

**`first_frame` is not `input_reference`.** In FL2VA mode the attached photo must be sent under the
engine key `first_frame`; the FL2VA checkpoint ignores `input_reference`, so the reference silently
did nothing. Measured on a real render: frame 0 sat 9.6 dB from the photo without the key, 29.5 dB
with it. Ref2VA still uses `input_reference`; T2VA sends neither. When a model "ignores" an input,
check the key name before you blame the weights.

**A finished render is temporary.** The engine writes job output under `%TEMP%` and deletes it after
about an hour. `POST`/`GET /outputs/ingest` copies the file into `output\` as soon as the job
finishes — which is why History keeps working after an idle-out, and why a job that "vanished" is
usually an ingest that never ran.

## Formats

`serve` reads `.mp4` and `.png` natively. Anything else an upscale pass is handed (`.mov`,
`.webm`, `.mkv`, `.jpg`, `.webp`, …) is normalised to one of those two by `ffmpeg` first, then the
CLI pass runs on the normalised copy. `ffprobe` reads back width / height / fps / duration / codec /
audio for the preview card. No `ffmpeg`, no exotic inputs: the route refuses them up front instead
of failing 40 minutes later.

## Honesty rules

The page was built against a GPU that fails loudly and expensively, so the conventions are strict:

* never show a number that was not measured; a tile with no data says "no data"
* a disabled control explains what it needs (missing weight, no `ffmpeg`, engine down)
* "installed" means a specific file exists at a specific path on a specific mounted root — not a
  guess from a folder name
* errors name the missing thing (`upscaler 'x' weights are not downloaded: expected … under
  <models_dir>`) rather than "something went wrong"

These are product requirements, not cosmetics: a wrong number here costs a 40-minute render and a
dead process.
