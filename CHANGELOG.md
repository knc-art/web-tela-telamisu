# Changelog

All notable changes to Telamisu are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The version number lives in [`VERSION`](VERSION) and is read by the sidecar at start-up, so a
release bump is one line there plus a matching `vX.Y.Z` tag.

## [1.0.1] - 2026-12-21

A documentation release: no behaviour changed, only the version strings moved with the tag. The gap
it closes is that the repository explained the code but never told a first-time visitor where the
engine or the weights come from.

### Added

- `docs/INSTALL.md` — a setup guide written for someone who has installed none of this before: a
  30-second hardware check with the exact command, the engine one-liner and where it lands,
  `ffmpeg`, the weights (one checksummed `tela pull` command, then the optional per-mode files with
  sizes and destinations), unblocking the launchers, the first render, a symptom → cause → fix
  table, and what each licence actually permits. It also documents the trap where weights left in
  Tela's own default `~\.tela\models` stay invisible to the launcher, which points the engine at
  `%LOCALAPPDATA%\tela\models`.

### Changed

- README: the requirements now say what the engine needs (RTX 20/30/40/50, 8 GB+ VRAM, about 120 GB
  of free disk, `lite` below that) instead of the memory footprint of this project's own tuned box,
  and link the install guide from both Requirements and Run it. Licence spelled `BUSL-1.1`.
- `docs/ENGINE.md`: the weight list gained the Ref2VA DiT and both video/audio VAEs, so following it
  no longer produces an incomplete install; `uploads\` is described by what the page actually writes
  there now that the Upscale studio is gone.

## [1.0.0] - 2026-12-20

First public release. This is the code as it runs day to day, prepared for publication rather
than cut from a development branch, so it starts at 1.0.0 with a single commit.

### Added

- `hub/telamisu.html` — single-page app: engine status, T2VA / Ref2VA / FL2VA video jobs,
  H3-Image and ComfyUI stills, a ×2 upscale pass on finished renders, History, Compare, live log.
- `hub/telamisu-server.ps1` — localhost sidecar: engine lifecycle with memory profiles, log tail,
  output listing and file streaming with byte ranges, `%TEMP%` ingest before the engine's TTL
  deletes a finished job, `tela doctor --json` passthrough, CLI passes for H3-Image stills and
  every upscaler knob, ComfyUI graph submission for the two Comfy-backed still modes.
- `hub/telamisu.bat` / `hub/telamisu-stop.bat` — start and stop, with no admin rights.
- `hub/*-workflow.json` — ComfyUI graphs for Qwen Image 2.1 Turbo and Z-Image Turbo.
- Path resolution from the environment instead of hard-coded drive letters: `TELA_HOME`,
  `COMFY_HOME`, `COMFY_MODELS_DIR`, `FFMPEG_HOME`, `HUB_PORT` / `TELAMISU_PORT`, and an optional
  `tela-home.txt` at the repo root.
- `/healthz` now reports the resolved `home`, `models_dir`, `output_dir`, `spill_dir`,
  `uploads_dir`, `logs_dir`, `ffmpeg`, `comfy` and `version`, and the page renders its paths from
  that instead of assuming an install location.
- Docs: architecture, engine notes, history, brand rules, contributing, security.
- CI: parses the PowerShell, validates the JSON and the shipped HTML, and fails the build if a
  machine-specific path, a big binary or a secret sneaks into the tree.

### Known limits

- Windows only. The sidecar leans on `cmd`/`taskkill`/`curl.exe` and Windows process APIs.
- No authentication and no TLS, by design: it binds to `127.0.0.1`. See
  [SECURITY.md](SECURITY.md).
- The drag-and-drop Upscale studio was removed: its passes kept failing while holding the GPU, so
  the page no longer opens it and nothing plans to. The `/upscale/*` routes and the upscaler
  catalogue remain on the sidecar as the API underneath the ×2 pass that History runs. The studio is
  not on the roadmap — see [CONTRIBUTING.md](CONTRIBUTING.md#non-goals).
- FL2VA and the FL2VA checkpoint names are pinned to the engine version this was built against;
  a Tela update can move those filenames. The page reports a missing weight instead of failing
  silently.
- The Flux 2 Klein still mode is present in the code but disabled: the graph submits and a PNG
  lands, but the images were not good enough to offer. Notes in
  [docs/HISTORY.md](docs/HISTORY.md).

[1.0.1]: https://github.com/knc-art/web-tela-telamisu/releases/tag/v1.0.1
[1.0.0]: https://github.com/knc-art/web-tela-telamisu/releases/tag/v1.0.0
