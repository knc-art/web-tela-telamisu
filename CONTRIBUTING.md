# Contributing

Thanks for taking an interest. Two people built this on one machine, so the setup notes below are
short and the review bar is "would this survive a 3 a.m. render on a box that is 90 % out of
memory".

## Before you start

Read [README.md](README.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). You cannot run the
full app without the Tela engine, and the engine cannot be redistributed — so most contributions
are judged by reading and by the checks below, not by a green end-to-end run.

If you want a issue to work on, open it first and say what you plan to change. Big refactors
arriving as a surprise pull request usually cannot be merged.

## The two constraints that catch people out

**1. PowerShell 5.1, not 7.** The sidecar runs on the Windows-builtin shell. That means:

* no ternary `? :`, no `??`, no `?.`, no `-Parallel`
* `Join-Path` throws on an empty first argument — guard anything built from an environment variable
  (`if ([string]::IsNullOrWhiteSpace($env:SOMETHING)) { … }`)
* `[System.IO.*]::` static calls and `Add-Type` are off-limits in constrained language mode; stick
  to cmdlets (`Get-Content`, `Get-ChildItem`, `Test-Path -LiteralPath`)
* `Get-Content -Encoding Byte`, not `-AsByteStream`
* native commands writing to stderr can make a *successful* run report exit code 1 — check the
  actual artefact, not `$LASTEXITCODE`

**2. No build step, on purpose.** `telamisu.html` is hand-written HTML/CSS/JS with everything
inlined (including the logo as a data URI). No framework, no bundler, no CDN, no `node_modules`.
Keep it that way: a page that needs `npm install` cannot be opened on the machine that is doing the
rendering. Edit the file where it lives and keep the diff readable — do not reformat or reorder
code you are not changing, and never hand-edit inside the base64 logo block.

## Working on a machine without the engine

The sidecar starts and serves the page without Tela; the page then reports what it is missing.
That is the loop to develop against:

```bat
set TELA_HOME=C:\somewhere\empty
hub\telamisu.bat
```

Useful checks that need no GPU:

```powershell
# 1. the sidecar parses under the AST parser (CI runs this)
$t=$null;$e=$null
[void][System.Management.Automation.Language.Parser]::ParseFile("$PWD\hub\telamisu-server.ps1",[ref]$t,[ref]$e)
$e | ForEach-Object { "{0}: {1}" -f $_.Extent.StartLineNumber, $_.Message }

# 2. the sidecar answers and reports where it thinks everything lives
(Invoke-WebRequest -UseBasicParsing http://127.0.0.1:8796/healthz).Content
```

CI runs both, plus a JSON parse of every workflow template and a scan for machine paths, big
binaries and secrets.

## Style, in brief

* Paths come from `$TelaHome` / `$ComfyHome` / the environment. **Never** add a hard-coded drive
  letter, a username or a machine name — not even in a comment. New settings go in the
  configuration table in README.md.
* The sidecar answers in JSON with an `error.code` and a human `message`; keep that shape and keep
  HTTP status honest (503 for "engine not up", not 200 with a sad body).
* The page never invents a good number. If a weight is missing, say it is missing — see
  [docs/ARCHITECTURE.md#honesty-rules](docs/ARCHITECTURE.md#honesty-rules).
* Log lines from the sidecar use `Write-HubLog`, so they land in `telamisu-hub.log` with a
  timestamp. Console `Write-Host` is for start-up and fatal errors only.
* Version numbers: only `VERSION` is edited. Never hard-code a version string in the page or the
  sidecar.
* Comments explain *why*. Several of them record a measurement ("9.6 dB without the key, 29.5 dB
  with it") — that style is the house style, and it is why this code is still debuggable.

## Non-goals

* **Do not re-add a drag-and-drop Upscale studio.** It was removed deliberately: its passes kept
  failing while holding the GPU, which blocks everyone else's job. Upscaling stays what it is now —
  the ×2 pass on a finished render (History panel, `/upscale/run`) and the `tela render --upscaler`
  CLI for everything else. A pull request that opens a studio mode again will be closed, however
  carefully it is written.
* No telemetry, no phone-home, no CDN asset. The page must keep working with the network unplugged.

## Pull requests

1. One behaviour change per pull request.
2. `git rebase` onto `main`, no merge commits.
3. If you changed user-visible behaviour, add a line under *Unreleased* in
   [CHANGELOG.md](CHANGELOG.md) and bump `VERSION` (patch for fixes, minor for features, major for
   a breaking API change).
4. Do not commit: rendered output, weights, executables, logs, `.pid` files, the Photoshop source
   of the logo, or anything from `models/`, `output/`, `spill/`, `uploads/`.
5. Say what you actually tested, including "I could not run this against a real engine".

By contributing you confirm you have the right to submit the change under the project's
Apache License 2.0. The Telamisu name and logo artwork are **not** part of that grant — see
[docs/BRAND.md](docs/BRAND.md).

## A note on the engine

Please do not open pull requests that add `tela.exe`, a model file, or a copy of either. The engine
is third-party software under the Business Source License 1.1 and its weights are gated on Hugging
Face; redistributing them, or shipping a script whose purpose is to route around that, is not
something this repository can accept.

An installer that *asks* is a different thing and is welcome. It may run the engine's own installer
or `tela pull` for you, as long as it prints the exact command first and waits for a yes; it may use
the Hugging Face login already on your machine. What it must never do is host, mirror, bundle or
proxy the engine or a weight file, or pipe a remote script into a shell without first showing where
it came from. [docs/BOOTSTRAP.md](docs/BOOTSTRAP.md) is the contract, and the file checks in
[.github/workflows/ci.yml](.github/workflows/ci.yml) enforce the parts of it that can be enforced
mechanically. Pointing people at the engine's own page is fine and welcome.
