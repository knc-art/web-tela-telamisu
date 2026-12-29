# Changelog

All notable changes to Telamisu are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The version number lives in [`VERSION`](VERSION) and is read by the sidecar at start-up, so a
release bump is one line there plus a matching `vX.Y.Z` tag.

## [1.0.7] - 2026-12-29

A download-and-run fix for the one mode that could not run at all.

### Fixed

- **H3-Image could never render a still.** The engine refuses `--cfg` above 1.0 without a
  negative prompt (`cfg: --cfg > 1.0 requires a non-empty --prompt-neg`) and H3-Image's CFG
  defaults to 4.5, while the hub never sent the flag. Every H3-Image Generate on every machine
  died with `tela render exit code 1` before a single weight was loaded. The sidecar now writes
  the negative prompt next to the prompt file and passes `--prompt-neg @file` whenever CFG is
  above 1.0, with a built-in default when the box is left blank. Qwen Image and Z-Image stills
  are unchanged - they run at CFG 1.0 through ComfyUI and never needed it.
- The page's flag audit listed `negative prompt` as "no such flag ... not exposed". The flag
  exists and is required; the row now describes what is actually sent.

### Added

- A **Negative prompt** field on the image tab, shown only when CFG is above 1.0, sent as the
  `neg` body key and included in the copied `tela render` command.
- When `serve` dies during its own start-up, the hub log now names the reason once - most often
  `out of memory` from the GPU preflight, which left the page saying only "engine down?" while
  the real line scrolled past - and says what to do about it (Free GPU, close the other GPU app).

**Verified after release on two real machines:** an RTX 5090 (video and H3-Image stills) and an
RTX 3060 with 12 GB VRAM and 32 GB RAM (video, Qwen Image 2.1 Turbo and Z-Image Turbo stills). On
the 3060 the video engine only starts once the GPU is actually free - press **Free GPU** first if
a ComfyUI you launched yourself is holding the card.

## [1.0.6] - 2026-12-29

The first release meant for somebody else's PC. Everything below is a bug someone could actually hit,
mostly on a smaller card, found by installing this on a second machine instead of only on the one it
was written on.

**Before you download:** `install.bat` fetches the engine and the weights themselves, from GitHub and
Hugging Face. The first run needs roughly **50 GB of free disk** (about 61 GB if you also want
still-images) and **1–4 hours** on a normal broadband connection. A stalled-looking progress bar in
that window is a large download, not a broken zip. [`docs/INSTALL.md`](docs/INSTALL.md) has the exact
file list with sizes, and how to copy an existing `models` folder to a second PC instead of
downloading it again.

**What this PC needs:** Windows 10/11, PowerShell 5.1 or newer, an NVIDIA card with **8 GB or more**
(12 GB for stills alongside video) and 32 GB of RAM is comfortable. A machine below that is stopped
before the first byte is downloaded, with the measurement that failed on screen.

### Added

- **Two files that tell a second PC where things live.** `tela-home.example.txt` and
  `comfy-home.example.txt` ship as one-line placeholders. Copy either to its name without
  `.example` — `tela-home.txt`, `comfy-home.txt` — and put your own folder in it, and the launcher uses
  that instead of guessing. Without them it looks for the engine in the usual places and ComfyUI at
  `%USERPROFILE%\ComfyUI_windows_portable`; on the official portable install that needs no file at all.
  Both `.txt` names are git-ignored, so nobody commits their own paths.
- **One-click setup**: double-click `install.bat`. It measures the graphics card, memory and drives and
  decides by itself the four things it used to ask about — which drive the weights go on, what you want
  to make, which video model this card can hold, and how much memory the engine may use — printing each
  decision with the rule and the number behind it, then one plain-English plan: every file with its
  size, the free space afterwards, the exact commands. Nothing is put to you. `install.bat -Ask` puts
  those four back on screen, one at a time, for the person who wants to choose; both modes ask the same
  function, so an answer does not depend on which mode you used. `install.ps1 -DryRun` shows the plan
  and stops; `-Verify` re-checks an existing install;
  `-Repair` fetches only what is missing or the wrong size; `-Uninstall` deletes the two small files the installer
  writes, after a typed `y`, and lists
  every folder it did not create without touching it.
- A machine that cannot run this is **stopped before the first byte**, with the measurement that failed
  spelled out and the switch that overrules it: no drive with room (`-AllowTight`), a card below the
  engine's floor (`-AllowSlow`), too little memory for the budgets it would have to write.
- [`START-HERE.txt`](START-HERE.txt) — the double-click on one page, for a PC set up by hand: what the
  installer decides, where `install-log.txt` is, how to unblock a folder Windows distrusts because it
  came from another computer, and what a 12 GB card should expect to see.
- Third-party installs are **run here, not pasted at you**: the engine's own installer and `winget`
  are printed in full, with the URL they come from, and executed only after a `y`. The engine's
  installer is fetched into a file and run from that file, so a failure can say whether the download,
  the script or the machine said no. Declining keeps the lines in `install-log.txt` and carries on with
  the rest, and whatever a command printed is kept in `install-run.log` beside it.
- `install/catalog.json` — the file list, sizes, which profile and which goal needs what — so the
  installer works on a machine with no engine yet. When an engine *is* found, its own `pull
  --help` and
  `doctor --json` are read and win over the catalog.
- Downloads resume (`curl.exe -C -`), skip files already present at the right size, keep a `.part` if a
  transfer dies so the next run continues, and accept `HF_TOKEN` for gated repos without ever
  printing
  it.
- The installer writes the machine's profile to `hub/profile.txt`, so the launcher starts with budgets
  that fit this PC instead of the default.
- **The drive you picked is remembered.** `install.bat` writes the weights folder to a one-line
  `models-dir.txt` at the repo root — plain text, machine-local, git-ignored, the
  `tela-home.txt` habit — and the probe, the launcher and the sidecar all read it back. A
  second run offers the same folder again instead of defaulting back to `C:`, and a library that lives
  on another drive is found there on every start.
- **You pick the drive.** One function picks the default it offers: the biggest fast disk with 120 GB
  or more free, failing that the fastest disk that still has room for the weights with the shortfall
  named out loud, failing that the biggest fixed disk with a warning about spinning disks — and the
  screen prints that reason in one line. A drive with little room, or one that spins, gets a plain
  warning and then does what you chose anyway; nothing is refused for being slow or tight. A folder you
  type is measured again on its own drive (or the screen says it could not be), and one test byte is
  written into it before any download is planned, so a read-only or full path fails there rather than
  four hundred gigabytes in. The plan then names the drive and says what will be free afterwards, with
  the download and a 20 GB spill reserve subtracted. The spill folder goes on the same drive as the
  weights, because splitting them across a slow link is slower, not safer.
- **You pick the video model.** The 11 GB four-bit pair (`dit=w4a8`, ~34–43% less VRAM) is recommended
  and pre-ticked on a card under 16 GB; the 19.5 GB int8 pair the engine's benchmarks were taken
  with is
  offered on every machine. Taking the big pair on a small card prints that it spills hard and can
  fail
  with out of memory, and then fetches it — the outcome is the person's call, and re-running
  `install.bat` and switching to the 11 GB pair only re-fetches two files. The launcher boots
  whichever
  pair is installed: `--checkpoint`, `--quant dit=` and the LoRA (`:branch` for four-bit, `:fold`
  for
  int8) move together, chosen from the second line of `hub/profile.txt`. This is the engine's own
  documented route, and it has **not** produced a finished video here on any card — see the honesty
  list in `docs/BOOTSTRAP.md`.

- `install/selftest/run.ps1` — the checks that need no card, no engine and no download, now part
  of the repo instead of one person's temp folder. Twelve scripts build a fake models folder, a
  fake `profile.txt`, a person who types scripted answers, a machine whose drives do not exist (a
  SATA SSD, a spinning backup disk, a USB stick, a network share), cards that are typed rather
  than measured, a downloader that writes a file of a chosen size, a stand-in program that warns
  on stderr while succeeding, and a whole install run twice against a pretend network, all under
  `%TEMP%`, and cover which video model boots, what `-Verify` reports for each combination of
  files and profile lines, every question the installer asks, which drive it recommends and how
  much room is left on it after the download, which memory budgets a card gets and whether the
  installer and the launcher still name the same three, the download stage's decisions after a
  transfer ends — right size renamed into place, short file refused, half file kept, token kept
  off the screen — and what every screen says about a tool that talks on stderr, and which files
  `-Uninstall` may delete on a fake drive that also holds a folder the installer never made. Two
  of the twelve ask nothing of a machine and contact nothing, and the one that asks least of a
  real PC is the check that installs everything twice over: the second pass quotes the same total,
  asks the network for nothing, and leaves every file the first pass wrote identical by size,
  timestamp and hash. One reads the weight names out of `install/catalog.json` and the weight
  names out of `hub/telamisu-server.ps1`, where the engine's command line is built, and fails if
  those two lists ever stop meaning the same thing — the boot files, the text encoder each memory
  budget names, the `dit=` quant each video format needs, the LoRA's suffix, the GB a pair
  advertises, and the two files the ×2 upscale button looks for. The other takes the rules CI
  checks by eye — no machine-specific path in a tracked file, no binary or weight, nothing over
  the size limit, no credential-shaped string — reads them out of `.github/workflows/ci.yml` as it
  runs, proves each one still matches a made-up sample, and then applies them to this checkout,
  adding three the workflow cannot see from outside: the shipped scripts and `catalog.json` stay
  ASCII with LF endings and no byte-order mark, every check in that folder is wired into
  `run.ps1`, and `install.ps1` loads exactly the five modules the design names. CI runs them on
  Windows PowerShell 5.1. `install/selftest/README.md` says what each covers and what it
  structurally cannot prove.

Tested by a dry run on one Windows 11 box, and by fetching one 0.56 GB file for real and deleting
it again — and re-runnable in under half a minute with `install\selftest\run.ps1` (twelve scripts,
396 checks: 58 of them on running the whole installer twice over against a fake models folder and
a pretend network - same total, zero requests, every byte left unchanged - and 67 on the file
names the catalog promises against the ones the launcher really hands the engine, 48 on the repo
rules CI would otherwise only check after a push, 44 on which drive gets recommended and what room
is left afterwards, 51 on which memory budgets a card gets and whether both sides of
`hub/profile.txt` still name the same three, 31 on the download stage alone, 19 on what
`-Uninstall` is allowed to delete, 11 on what the screens say when a tool that works perfectly
warns on stderr). No install has been completed by it yet and it has not seen a card under 24 GB.
The limits are listed in [docs/BOOTSTRAP.md](docs/BOOTSTRAP.md).

- **The installer speaks quietly now.** One line per step, decisions with the reason and number
  behind them, and the engine's own output only when it fails - the last of what it said is repeated
  on screen and the whole of it is in `install-run.log`. `install.ps1 -Verbose` (or
  `install.bat -Verbose`) prints everything: every decision line, the full plan table, each file
  skipped, every child command echoed as it runs.

### Fixed

- **The installer stopped telling small-card owners to do something impossible.** When a video ran out
  of memory on a card under 16 GB, the warning — and `START-HERE.txt`, and three places in
  `docs/INSTALL.md` — said to run `install.bat` again and take the 11 GB four-bit pair. That pair was
  retired in v1.0.4, because it only ever booted with the turbo LoRA in branch mode and branch-attached
  LoRAs render uniform black frames. Installing again fetches the same 19.5 GB files whatever you
  answer, so the advice led to a re-download and the same warning. The warning now says there is no
  smaller video pair and what actually helps: other programs off the GPU, shorter clips, and stills on
  Qwen Image 2.1 Turbo. Same story in the docs, and `docs/INSTALL.md` no longer claims the installer
  offers two video models.
- **The installer's own self-tests were wrong about two things, and one of them hid a real bug.**
  `second-run-test.ps1` still modelled an install containing the retired four-bit encoder, so its plan
  was five 0.01 GB files, every total rounded to 0.0, and four checks compared zero with zero — passing
  arithmetic over an empty plan. `auto-test.ps1` grepped for a variable deleted in v1.0.4, so it failed
  while the production code was right; it now runs the real plan on a fake 32 GB card and a fake 12 GB
  card and requires the big card *not* to be scolded and the small one *to* be. And a real one: naming a
  models folder on a drive the probe could not measure — a USB stick plugged in after the scan — left
  the drive's medium blank instead of saying `unknown`, which is what `Get-DriveFree` promises; free
  space is still never invented, and the "could not be measured" warning still fires.
- **An image model that cannot run is now greyed out, not offered.** On a second PC the model dropdown
  still offered H3-Image, a press answered `409`, and nothing said why. The hub now works out whether
  the ComfyUI answering on `:8188` is *its own* — the pid file it wrote, with that pid still alive —
  versus one started from the user's own launcher. When something holds the port and it is not ours,
  every tela-backed image model is reported not-ready with the reason, because a tela CLI still cannot
  get the card. In the page, a not-ready option gets `disabled` plus the reason as its tooltip, a clipped
  reason in the label, and the full sentence in red under the dropdown; `runImage` had already refused
  before giving up the GPU. If *every* model is not-ready nothing is disabled — a dropdown where nothing
  is selectable explains less than one that explains itself. The grey-out refreshes on page load, so
  closing ComfyUI needs an F5.
- **The second Generate against a running ComfyUI never worked.** A press that had to start the engine
  itself at least got as far as the engine (and died there on the encoding bug below). Every press
  against an engine that was *already* running - adopted, or started by hand - answered *"ComfyUI was
  stopped while this render waited in the queue - press Generate again"*, while that engine sat there
  answering on `:8188` the whole time, and the hub log did not write one word about any of them. The
  queue pump asks the warm-up stepper what the engine is doing, and with no cold start *of its own* in
  flight the stepper answered `none`, which the pump read as "it died" without ever probing the port.
  The stepper now probes: something answering means submit the prompt on the next tick, and `none`
  finally means what it says. Both failure paths write a line to the hub log, and the message names the
  port instead of inventing a story. Two renders pressed back to back against a warm engine finish in
  six and seven seconds. 17 checks in the same selftest walk the stepper through every state it can
  answer - adopted, gone, cold and coming, died mid-import, never starts, still starting - and refuse
  the old sentence coming back.
- **A still with anything but plain English in the prompt died as `500 Internal Server Error`.** Pressing
  Generate on Qwen 2.1 said only *"ComfyUI rejected the workflow (500) - Server got itself in trouble"*,
  while `comfy-engine.log` held the real sentence: `UnicodeDecodeError: 'utf-8' codec can't decode byte
  0xb7 in position 674`. PowerShell 5.1's `Invoke-WebRequest` encoded the request body in the *system*
  code page, so a middot, a Cyrillic prompt or an emoji arrived as stray single bytes that ComfyUI could
  not decode, and the prompt was refused before a single node ran. An English prompt happened to encode
  identically, which is why the button looked healthy in every test until someone typed a real sentence.
  The submit now hands ComfyUI UTF-8 *bytes* with `charset=utf-8`, and every non-ASCII character in the
  workflow is also written as a `\uXXXX` escape, so the body is 7-bit clean no matter how the client
  encodes it. The prompt file the CLI path writes is UTF-8 without a byte-order mark for the same reason.
  A render of a Russian prompt - winter forest, fog - carrying an em dash, a middot and a snowman emoji,
  now lands a real 576x320 PNG in `output` (10.9 s on an RTX 5090, weights cold). 30 checks
  in `install/selftest/comfy-encoding-test.ps1` build that prompt from code points, submit it to a real
  socket and demand the bytes arrive decodable and equal, and one static rule so no submit path may hand
  `Invoke-WebRequest` a bare string again.

- **The still-image buttons said the Qwen 2.1 weights were missing while they sat on another drive.**
  The page greyed Qwen Image 2.1 out with `missing weights: ...`, but the trio was installed under the
  Easy-Install tree on `G:` and mounted into the engine through `extra_model_paths.yaml` - the sidecar
  only ever looked in `<ComfyUI>\models` and in the Tela weights folder, so it declared a library it
  cannot see as absent. The sidecar now reads the `base_path:` lines out of that yaml, asks every root it
  finds (plus the Tela folder) for each weight file, and `/imagemodels` answers with `models_roots`: the
  exact folders it searched, printed in the page so the next wrong path is visible instead of guessed.
  Four more checks run that yaml reader against a fake tree: a commented-out path is ignored, duplicates
  collapse, a drive that is not plugged in is dropped, and a weight that exists only in the yaml library
  counts as installed.


  Reported from a real install: the engine's pull ran for over an hour and exited 1 with one text
  encoder still missing, the only trace was the exit code, and a person finished the job with two
  hand-run `curl` commands. The pull's output is now kept in `install-run.log` while it runs, the
  screen repeats the last of it when a pull fails, and the exit code is finally counted at all -
  the loop that built the commands always returned ok. The stage also finishes the job itself now:
  missing files are fetched directly, by the same route that resumes, the ones the pull already
  placed are left alone, and a tier completed that way is dropped from the failure list. A pull the
  person *declined* at the consent question is not a failure and triggers no fallback. 5 new checks.

- **The two still-image buttons greyed themselves out with no explanation.** A machine installed for
  video got a ComfyUI-free everything, an image button was pressed, and `/image/render` answered
  503 - ComfyUI was simply not installed, and nothing at install time had said it was a thing that
  exists. The goals question and the end of the install now say the image buttons need ComfyUI
  (`docs/INSTALL.md` section 10), `-Verify` reports whether it was found, and both 503 messages on
  the page name the fix and the location it looked in.

- **Too much of the install was screen for a person who reads a plan, not a log.** Per-file skip
  lines, the full plan table, the engine's own chatter: all still there, all now behind `-Verbose`,
  with the same words in `install-log.txt` and `install-run.log` when not. `y` became a folder on the system drive.** Asked *"Folder on C: for the model files
  `[C:\tela\models]`"*, a person who answers `y` means *yes* — and the installer read any answer as a
  path. It made a folder literally named `y`, resolved it onto whichever drive the repository happened
  to sit on, planned the weights there, and moved the spill folder after it. A folder question now reads
  the way people answer it: Enter or `y` takes what was offered, a bare `E` means `E:\tela\models`,
  `g:` keeps the offered leaf, a whole path or a `\\server\share` is used exactly as typed, and anything
  else is asked again rather than created — all three folder questions go through that one function, and
  when the folder ends up on a different drive than the one picked two questions earlier it says so
  instead of quietly splitting them. The same reading caught the next answer in that very run: *"Do
  another PC or a folder already hold these weights?"* was answered `no`, which got warned about and
  then handed to `robocopy` as a source folder — a red failure on a machine that had done nothing wrong.
  A declining word now means nothing further happens, an answer that is not a path is explained and
  cleared, and a folder that cannot be read is offered as two manual options instead of as a copy
  command that cannot work. 25 new checks replay folder answers typed the way a person types them.

- **The engine step failed with an exit code and nothing to read.** The engine's own installer was piped
  from its URL straight into a shell. When it came back `1` after three seconds the screen said "the
  output above says why" and there was no output above, because the installer never captured what the
  child had printed. That step now fetches the script into a file first — so it can say how many bytes
  arrived, and refuse an HTML page, which is what a proxy or a login screen wearing a `200` looks like —
  and then runs that file. Every line the child said is kept in `install-run.log` beside the install log
  and the last of them are repeated on screen when it fails; when the child printed nothing at all it
  says that, which is the shape of an antivirus or a network filter rather than a broken download. The
  two questions there became one consent over the two lines it is about to run, TLS 1.2 is asked for at
  start-up because an older Windows PowerShell does not offer it by default, and the stop message names
  the folder the engine installs itself into — one that only counts once a new terminal is open — and the
  log that says what to fix. 12 new checks cover the fetch, none of them online.

- **Weights on a second drive looked like an empty library.** The installer asked where the model files
  should live and put them there, while the launcher and the sidecar only ever looked in `models` inside
  the engine folder — so a library on `E:` was invisible and the page had nothing to offer.
  That answer is now recorded once, in a git-ignored one-line `models-dir.txt` at the repo root, and read
  back in the same order by the probe (to offer it again), the launcher and the sidecar: a `TELA_MODELS`
  set in the shell, then the note while the folder actually exists, then `<TELA_HOME>\models`. A note left
  by a drive that has moved on falls back instead of reporting an empty folder, `install.bat` no longer
  overwrites a `TELA_MODELS` you had already set, and `-Uninstall` deletes the note with the rest of the
  footprint. Render scratch follows the weights everywhere now: the spill folder on the plan, the one the
  launcher makes and the one the sidecar hands to the engine are the same folder, so the free space a
  person agreed to is the free space that gets used.
  `install/selftest/path-handoff-test.ps1` runs the launcher's and the sidecar's own shipped lines over
  seven pretend machines (no note, a plain note, a quoted one, an empty one, a dead one, `TELA_MODELS`
  preset, `TELA_SPILL_DIR` preset) and goes red the moment the two readers disagree.
- **A second run asked the engine to download files it already had.** With every weight already on disk,
  the plan still queued the engine's own `pull` tier, so a re-run printed a download command for files
  sitting right there and asked *Run those now?* over nothing - the one thing this installer promises not
  to do when it is run twice. A tier is now queued only while one of its rows is still `to fetch` or
  `wrong size`; rows already in place are counted as owned and printed as `(skip)`.
  `install/selftest/second-run-test.ps1` installs everything twice against a fake models folder and a
  pretend network and goes red if the second pass offers a tier, a download, or changes a single byte. It
  caught this on its first run against the code before the fix.
- **The check that guards the repo was the one thing in it that would have failed CI.**
  `install/selftest/fetch-test.ps1` proves the installer keeps `HF_TOKEN` off the screen by putting a
  sentinel in the environment and watching what gets printed. That sentinel was `hf_` followed by twenty
  letters and digits, which is precisely the shape the workflow's credential scan rejects — so the first
  push would have gone red on the test written to protect the repository, and nothing local could tell us
  before then. The fixture is short now, the assertion reads the word `SENTINEL` rather than the shape of
  a real token, and `install/selftest/hygiene-test.ps1` runs that same scan here in one second.

- **Two characters in the launcher that PowerShell 5.1 cannot read.** `hub/telamisu-server.ps1` is UTF-8
  with no byte-order mark, and Windows PowerShell opens a file like that in whatever ANSI codepage the
  machine uses. A middle dot inside a hub log line and an em dash inside a comment therefore arrive as
  two junk characters instead of one — and not the same two on a German or Chinese Windows as on an
  English one. Both are plain ASCII now, and every shipped script plus `install/catalog.json` is held to
  ASCII, LF endings, no byte-order mark and a final newline by a check, so the next paste of a curly dash
  is caught here rather than displayed.

- **The ×2 upscale button greys itself out, and the repo never said which two files it wants.** The
  launcher only enables that button when both `relayvsr_x2_lightx2v_int8_convrot.safetensors` and
  `relayvsr_flash_vae_x2_fp32.safetensors` are on disk — either one alone leaves it grey. Someone who
  ticked *upscale* during the install had nothing to act on: the row on the plan read
  `(found from the engine)`, which on a machine with no engine is a polite way of saying nothing, and the
  guide linked only the engine's own README. The catalog row now carries both names under
  `launcher_needs`, the plan prints them — one on the row, one under it, with the folder each belongs in
  left to the guide — and [docs/INSTALL.md](docs/INSTALL.md) names both files and both folders, which are
  the ones the launcher's own error message asks for. No download link is printed for either: their sizes
  and addresses have never been verified from this side, and a guessed link is worse than none.

- **Typing a folder with no drive letter stopped the installer with a red error.** Building the plan
  asked `Split-Path -Qualifier` for the drive part of the models path, and that cmdlet throws instead
  of answering when the path has none — so `my\models`, typed at the question as one would in a
  terminal, ended
  the run over a message nobody can act on. The same class of failure sat in the drive recommendation,
  where `Join-Path` refuses to name a folder on a drive it cannot see. Both paths are built as plain
  text now: a driveless path keeps its spill folder beside it and the plan says so, a network share is
  named as one rather than reported as a drive with no room, and a drive nobody can measure is reported
  as unknown instead of as `0 GB free`.

- **A memory budget nobody recognises was accepted, and then ignored.** `-Profile` took any text and
  the installer wrote it into `hub/profile.txt` — the one file the launcher reads at every start-up.
  The launcher keeps three names and quietly falls back to `dedicated` for anything else, so
  `-Profile ultra` looked fine at install time and then every start ran on the biggest budgets, on a
  card that was picked precisely because it cannot hold them. The installer now checks the word before
  it probes anything, refuses a name that is not one of the three, prints the three that do work, and
  changes nothing; the list it refuses against is read out of `hub/telamisu-server.ps1` by a check, so
  the two sides cannot drift apart again. `-Verify` said the machine had "measured" a budget even when
  the person had typed one; it now says what this run picked.

- **Pressing Enter at the drive question could stop the installer.** Taking the suggested drive
  re-read the recommended folder and took its first character as the drive letter, so a network share
  answered `\` and a machine whose drives could not be read threw an exception where a question should
  have been asked; a blank answer then went on to plan a folder with no name at all. The letter is read
  as text now, a machine with no single-letter drive is asked for a whole path, and an empty answer
  stops with one line pointing at the manual guide.

- **`-Uninstall` offered to delete a folder this installer never made.** The spill folder is
  made by the engine, not by us — nothing in this installer creates it — yet `-Uninstall`
  listed it as "spill files this folder was created for" and, on a typed `y`, ran `Remove-Item
  -Recurse -Force` over it. That is how somebody loses finished renders out of a folder they
  never agreed to delete. It now deletes the two small files this installer writes, keeps its
  own log as the record, and prints every folder with how many files and gigabytes it holds
  and leaves it standing.

- **A delete that failed was logged as a delete that worked.** `Remove-Item` was called with
  `SilentlyContinue` and `deleted <path>` written straight after it, whatever happened. A file
  another program still had open disappeared from the screen, stayed on the disk, and was
  recorded in the log as gone. The uninstall path now looks at the path afterwards, writes
  `could not delete`, and says out loud which files are still there.

- **The log never said which folders were made.** Creating the models folder, or a folder for
  a weight partway through a download, now leaves a line saying so — which is also the only
  honest evidence this installer can offer later about what it did on a machine.

- **A healthy engine could be reported as broken.** `install/verify.ps1` runs `tela doctor` with its
  stderr folded into the output, because that output is the detail the report shows — and Windows
  PowerShell reads one line on stderr as a fatal error while a script runs under `'Stop'`, which
  this
  installer does from its first line. The call therefore landed in its own `catch`, kept the exit
  code
  of 1 that was sitting in the variable, and put `tela doctor — no — exit 1` on the `-Verify` screen
  beside the engine's own reassurance quoted as the reason. Measured both ways against a program
  that
  warns on stderr and exits 0: the old shape says `no (exit 1)`, the fixed one says `ok / exit 0`.

- **The same mistake threw away what the engine had actually said.** `install/plan.ps1` asks a found
  engine `pull --help` so the tier list comes from the engine rather than from `catalog.json`; an
  engine
  printing that help on stderr was instead recorded as "did not run", the catalog used, and the
  engine
  blamed for talking. Both places now judge an outside program by its exit code, the way every other
  command in the installer already does, and a program that genuinely fails is still reported as
  failing
  with its real code.

- **The engine's own download could never run.** The `tela pull` lines were executed with
  `Invoke-Expression`, which reads a line as an *expression* — and `"C:\some path\tela.exe" pull
  video
  --yes` is not an expression: it stops, complaining about the word `pull`. Every file would have
  been
  skipped and the screen would have said the engine failed to run. Pulls are now run the way every
  other
  command here is run: printed in full, then handed to a child PowerShell, so the line you read is
  the
  line that ran, and it pastes into a terminal unchanged.

- **A progress bar could end the install.** The installer runs under `$ErrorActionPreference = 'Stop'`,
  and on Windows PowerShell one line written to stderr by an external program becomes a fatal
  error under
  that setting. `curl --progress-bar`, `winget`'s notices and the engine's own logging all write to
  stderr in the normal course of events, inside the `try` blocks around them. Those three places now
  loosen the preference for the duration of the child program and judge it by its exit code, which
  is the
  only honest signal a native tool gives.

- **The record of what was attempted was itself broken.** `Write-InstallLog 'RUN: ' + $l` handed the
  function three arguments and threw, so the line noting an attempted engine pull never appeared —
  and
  under `Stop` it would have ended the run immediately after *Start*. Separately, a locked log file
  switched logging off in silence while the screen went on promising the line was in
  `install-log.txt` to
  paste. There is now one retry a moment later, and if it still fails, one sentence saying so.

- The exact command for the direct-download routes was assembled and then never printed, so only the URL
  was visible. All three routes — `curl.exe`, BITS, and the last-resort `Invoke-WebRequest` — now
  show
  the line they are about to run, with `<HF_TOKEN>` still the only form of a token anyone ever sees.

- The installer's file list was checked against Hugging Face rather than trusted from the docs: the
  4-bit Ref2VA path was wrong (its files live under `dit/`), three sizes were a few percent out, and
  one plan total counted files it never intended to fetch — the same screen advertised 95.6 GB while
  asking for 80.8 GB. Disabled files and files only the engine can name now stay out of the total.

- The sidecar now checks the three files the engine needs to boot — the FL2VA checkpoint, its
  8-step LoRA and the text encoder named by the profile — *before* launching, and reports which one
  is missing. Previously a missing file surfaced as a silent engine that never came back.
- A third memory profile, `small` (7 GB VRAM / 12 GB RAM / 40 % / 4-bit text encoder), so a card
  with 8–10 GB gets a budget deliberately below what it has. `dedicated`, `lite` and `small` are now
  validated through one list; the four hand-written `dedicated | lite` checks that used to reject a
  valid profile are gone.
- The page's `PROFILES` numbers had drifted from the sidecar's (it showed 26/18 GiB and 80 %); they
  now match `$Profiles` in `hub/telamisu-server.ps1`, so the preflight can no longer advertise a
  budget the engine was never given.
- `tela pull` wrote to its own default folder (`$TELA_MODELS`, else `~\.tela\models`) while the
  installer could be pointed at any drive, so an install on a second drive would have pulled ~40
  GB of
  weights into a folder the launcher never looks in. The pull lines now carry `--models "<the
  folder you
  chose>"`, plus the explicit `--quant dit=… --quant text=…` pair — an explicit `--quant` beats the
  `--gpu auto` pack, which on the newest cards would otherwise fetch a format this launcher cannot
  boot.
- The page's quantisation dropdowns offered `fp8` / `fp16` / `fp32` for the DiT and VAE decoder, values
  the engine does not accept; they now list what `render --quant` really takes, so a command
  copied from
  the builder is a command the engine will run.
- New `hub/profile.txt`: two lines — the memory profile and which video model to boot — read by both the
  launcher and the sidecar, so the right settings for the machine are chosen once and nobody has to
  remember an environment variable. A file with only the profile line still works.
  `hub/telamisu.bat`
  no longer forces `dedicated` over it. The file is ignored by git — it describes the machine.
- `hub\telamisu.bat` read *every* line of `profile.txt` into `HUB_PROFILE`, so the day that file carried
  a second line the launcher would have started with the profile set to `w4a8`. It now stops at
  line one.
- `-Verify` checked that a profile was saved but never that the video model it names is on disk. Moving a
  `models` folder to a second PC — which `docs/INSTALL.md` tells people to do — left it reporting
  everything fine while the launcher reached for a file that was not there. It now cross-checks
  line 2
  against the files and says, in one sentence, which model you actually have and to run
  `install.bat` again.
- A card under 12 GB that ends up running the 19.5 GB model now hears it at the moment it happens, on
  every start — whether the 11 GB file was never installed or was declined on purpose. Said once
  in the
  installer and forgotten at boot was the gap; the log line is the only place people look when a
  render
  fails. Still a warning, never a refusal.
- Declining a command told you the line was "also in install-log.txt to paste later", and then did not
  write it there. Decisions that were declined are logged now, like the ones that were run.
- The single *Start* approval asked through a raw `Read-Host`, outside the helpers every other question
  uses, so it was the one question that did not say what it assumed or answer the same way twice.
  It goes
  through `Read-Choice` now, deliberately uncached: pressing `e`, changing the goals and being
  asked again
  must not replay the old answer.
- The still-image and upscale paths passed `--ram-budget 64gb` no matter what machine this was, while the
  engine itself was given the profile's figure. On `small` — 12 GB of RAM asked for, on purpose —
  a photo
  render was claiming five times the memory the box has, which is how a render that should spill
  to the
  NVMe and be slow gets killed instead. Both now take the RAM figure from the profile being used
  (`Get-EngineRamBudget`).
- The still-image render hard-coded `--quant dit=int8`. Correct for the file this installer fetches, wrong
  for any other image checkpoint the folder might hold, since `Get-ImageCheckpoint` returns whatever
  `*image*.safetensors` is there. It reads the quant off the chosen file now. The video answer in
  `profile.txt` still does not apply to a still, and `docs/ENGINE.md` says why in one paragraph.

### Docs

- **Written for somebody who has never seen this machine.** `README.md` opens with the honest part
  before the download: the repo is ~2.5 MB, the installer fetches ~50 GB itself, and a first run is
  1–4 hours — so a slow progress bar is not a broken zip. `docs/INSTALL.md` adds the still-image folder
  naming (the Tela engine and ComfyUI use the *same* four subfolder names, so nothing is renamed — but
  they are two different folders and a weight in the wrong one just sits there unread), the rule that
  `tela-home.txt` / `comfy-home.txt` / `models-dir.txt` are read once at start-up so editing one needs a
  hub restart, and a short section on which still model to pick on an 8–12 GB card. A new
  troubleshooting row covers the greyed H3-Image row and what an outside ComfyUI on `:8188` means.
  `docs/BOOTSTRAP.md` records the decision behind it: something answering on the port is not the same as
  something the hub owns, and the hub does not kill what it did not start.

- `docs/BOOTSTRAP.md` keeps the two halves of the four-bit route apart, because they are two different
  commands. What `tela pull` is asked to fetch follows the engine's published recipe
  (`--quant dit=w4a8 --quant text=w4a8`, from `pull_quant` in `catalog.json`); what the launcher
  boots
  with is `--quant dit=` plus its own `--quant vae-video-dec=int8`, and never `--quant text=` —
  the text
  encoder it loads is the file the profile names. Saying the two were one thing made the four-bit
  path
  look more settled than it is.

- `docs/INSTALL.md`: the FL2VA checkpoint and LoRA are labelled as boot-required rather than an
  optional mode (+21.4 GB), there is a section for 8 GB cards with the engine's own measured peaks
  (7.43 GiB on an RTX 4090, 7.30 GiB on an RTX 3090) and a note that `preload_codecs degraded to
  disk` is a normal start, and a section on copying an existing `models` folder to a second PC
  instead of downloading ~48 GB again. The 8–12 GB entry now quotes the four-bit pair's real cost
  (~41 GB for video, ~61 GB with stills) instead of telling a small card to take the 19.5 GB model,
  the hand-written `tela pull` line carries `--models` and the `--quant` pair, and the stale
  sentence
  claiming the launcher always passes `--quant dit=int8` is gone.
- `docs/ENGINE.md`: the `small` profile, the order the default profile is resolved in, and why the
  checkpoint, its LoRA suffix and `--quant dit=` have to move together.
- `CONTRIBUTING.md`: says what an installer here is allowed to do (run the engine's own installer
  with your yes on the command line) and what it never may (host, mirror or proxy the engine or a
  weight). `docs/BOOTSTRAP.md` is the design behind that.

## [1.0.5] - 2026-12-28

The right-prompt release. Text-to-video was rendering coherent but UNRELATED
scenes (prompt: soldering iron, output: cricket). Root cause: the `lite` and
`small` profiles still booted the int4 text encoder under the locked int8
convrot checkpoint; the engine coerces it to w4a8 and feeds garbage
embeddings, so the prompt is ignored. A/B on the 5090, same command with only
the encoder swapped: int4 gave a glass sphere for a "red sports car in a
sunflower field" prompt, the matching int8 convrot encoder rendered exactly
that. Photo-to-video hides the bug because the first frame dominates, which is
why it survived the whole black-render hunt unremarked.

### Fixed

- All three profiles boot `qwen3vl_32b_minimax_h3_int8_convrot.safetensors`.
  The int4 encoder is retired in the catalog (`enabled: false`, safe to
  delete, 13.7 GB freed) and banned by comment in the sidecar; streaming the
  25.3 GB file under a small RAM budget is the documented degraded start —
  slower, identical output. `docs/ENGINE.md` and `docs/INSTALL.md` follow.
- The model selector prefers the `int8_convrot` hit from `/v1/models`, so the
  page names the checkpoint the launcher actually booted.
- Generate now stays disabled while the engine is up but still loading
  weights, with a spinning "loading" banner state — the offline/loading/live
  story reads at a glance instead of failing a click.
- The moiré guard warns below 0.13 MP on long clips (the engine corrupts
  small frames on both GPUs and both engine versions — an upstream bug); the
  old guard only knew 320×320 and missed 416×224 entirely.

## [1.0.4] - 2026-12-28

The no-black-render release. The four-bit video pair could only boot with the
turbo LoRA attached in `:branch` mode — the engine refuses a `:fold` LoRA on a
pre-quantized W4A4 checkpoint — and a branch-attached LoRA renders uniform
black frames. Proven on the 5090: int8+branch and int4+branch produced
byte-identical black mp4s, while the `:fold` render of the same prompt and
seed was clean on the same hardware.

### Changed

- **int8 is the only video boot format.** The engine choice always returns the
  19.5 GB int8 pair with the `:1:fold` LoRA. Line 2 of `profile.txt` is still
  parsed so old files keep working; a `w4a8` hint is noted on the start log
  and ignored. The start line now names the DiT, quant and LoRA actually
  booted, so a wrong boot is visible in the log instead of in the render.
- The page's advanced DiT options lose `w4a8` (int8 and bf16 remain). The
  installer no longer asks which video model it fetches: it always takes the
  int8 pair, and `-VideoModel light` (or an auto-decided light) prints one
  retirement warning and takes heavy. The catalog's light/int4 rows stay as
  recipes for the engine's own CLI.
- The small-card boot warning no longer points at an 11 GB twin; it says the
  19.5 GB int8 pair spills on a card that cannot hold it and to close other
  GPU apps first.
- The still-image `int4` quant rule stays: a still-image DiT carries no turbo
  LoRA, so the trap never applied to stills.

## [1.0.3] - 2026-12-27

The viewing release. Three small complaints that added up: the player threw every picked clip
into motion, a portrait image in the player was stretched to fit the stage, and the Compare
panel had no way to fill the screen.

### Added

- **Full screen for the Compare panel** — a `FULL SCREEN` pill beside `SYNC` takes the whole
  panel fullscreen: both clips, the transport bar and the captions together, on a black stage,
  each clip letterboxed under the header so nothing stretches. The pill lights while the panel
  is the fullscreen element; Escape exits like anywhere else.

### Changed

- **Autoplay is earned, not assumed.** Picking a clip in History (or walking to one with
  PageUp/PageDown) loads it paused on its first frame — the native play button is there when
  you want it. Only a video that *just finished generating* plays by itself, exactly once:
  the job-done paths open it, `loop` is pinned off, and it stops on its last frame.
- **Aspect ratio everywhere in the player.** Video and image both letterbox with
  `object-fit: contain` — in the column (the image now shares the video's 420 px box) and in
  full screen alike, where a clamped width used to stretch the media across the whole screen.
  The Compare clips letterbox too, fullscreen or not.
- The 1.0.2 checkers' version-identity assertions became release-agnostic (`v1.0.x`, with
  title/pill/footer required to agree) so they survive the next bump as regression guards.
- `hub/build/`: the 1.0.3 edits ride on a fresh pinned source (`src/telamisu-1.0.2.html`)
  through `_build103.js` + `_build103_extra.js`; `_sweep103.js` runs thirteen checkers.

## [1.0.2] - 2026-12-27

The synced-compare release. Comparing two renders side by side meant playing one, pausing, scrubbing
the other, guessing at the half-second between them — and if the clips were different lengths there
was no way to tell at a glance which had finished. Now picking two videos turns the Compare panel
into one transport for both.

### Added

- **Synced compare playback** (the page's Compare panel). With two videos selected, whichever clip
  you play — or the bar scrubs to — becomes the master and the follower mirrors its timestamp; a
  drift past 0.3 s is corrected while playing. If one clip is shorter it stops on its last frame,
  dims, and wears an amber `END` tag while the longer one plays on; nothing loops or rewinds. One
  transport bar drives the pair: play/pause, a scrubber that seeks both clips (each clamped to its
  own duration), a time readout, a `master A/B` label and a restart button. A `SYNC` pill in the
  panel header toggles the whole thing — on by default for any two videos, off (per clip, native
  controls return) otherwise, and greyed out unless both picks are videos. Both clips stay muted.
  The toggle is remembered in saved state like every other control.
- `hub/build/`: the whole build and check toolchain moves into the repo — `_build102.js` +
  `_build102_extra.js` (page edits; the sync engine lives in `_cmp102_block.txt`) and
  `_sweep102.js`, the 1.0.2 suite: the new `_check102sync.js` and `_verify102page.js` plus the nine
  legacy checkers, now run against the repo page instead of `%TELA_HOME%` paths.

### Changed

- The seven legacy checkers that hardcoded `%TELA_HOME%` page paths or asserted pre-rename strings
  (`_check52/53`, `_check53ui`, the two reviews, the two 52/53 verifiers) are retired to
  `hub/build/legacy/`. The nine that stayed are adapted to Telamisu reality: the PNG logo lockup
  instead of the typed wordmark, `v1.0.x` version strings, the descriptive folder-button title, the
  `PORT`-derived HUB URL on 8796, the removed preset preview and footer — each flipped or re-aimed
  at what the page does now, never left red.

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
