# Bootstrap installer — design

Status: **built, and dry-run tested on one machine.** The eight files in §5 exist and walk from the
first screen to the plan without putting a question to a person; no real weight has been downloaded with
them yet, the 8 GB box has not seen them, and the first card it is actually being carried to is a 12 GB
one. §10 says exactly which claims are tested and which are still borrowed from the docs.

Read this as the plan; `docs/INSTALL.md` stays the manual path and stays correct either way.

---

## 1. What it is

One command, run once on a fresh Windows PC:

```
install.bat            <- double-click, or run .\install.ps1 in a terminal
```

It looks at the machine - card, memory, drives - answers the four questions it used to put to a
person (which drive the weights go on, what to make, which video model that card can hold, which
memory budgets to wire up), tells you in plain English what it found and what it will do, downloads
exactly the files that combination needs, wires the launcher to the right memory profile, and finishes
by starting everything and opening `http://127.0.0.1:8796/`. Nobody is asked anything on the way;
every answer it made for you is printed with the measurement it came from. `install.bat -Ask` puts
those four questions back on screen, one at a time, for the person who wants to answer them.

The manual guide is the fallback, not the failure path. If the installer cannot finish, it
names the step it stopped on and points at the matching section of `docs/INSTALL.md`.

## 2. Lines it will not cross

These are the reasons `CONTRIBUTING.md` currently says no installer. The design keeps the
spirit of that rule, so the rule can be reworded instead of broken:

- **Never hosts, mirrors, bundles or re-serves an engine binary or a model file.** Every byte
  comes from the engine's own official installer or from Hugging Face, fetched by the user's
  own machine, from the vendor's URL, at the user's request.
- **Never pipe-to-shell without showing the URL.** The engine one-liner is printed in full, verbatim,
  fetched to a file, and run from that file. With `-Ask` it runs only after a `y`; on the plain
  double-click the program answers that `y` itself - which is precisely why the command and the
  licence text are printed whole rather than summarised, and why both land in `install-log.txt`.
- **No admin rights, no service, no scheduled task, no firewall rule, no machine-wide
  ExecutionPolicy change.** The wrapper uses `-ExecutionPolicy Bypass` for its own process
  only; the daily path in the guide stays `CurrentUser RemoteSigned`.
- **No telemetry.** It phones no home of ours; the whole product is loopback-only.
- **No secrets on disk.** If a Hugging Face repo is licence-gated it reads `HF_TOKEN` from the
  environment or asks once for the current session; it never writes a token into a file.
- **Uninstall is honest, not magic.** It deletes the two small files this installer writes, and
  only after a typed `y`, keeping its own log as the record. Every folder — the engine, the model
  files, the engine's spill folder — is printed with how many files and how many gigabytes it
  holds, and then left alone. This installer did not make those folders, and a recursive delete in
  one of them would take finished work that was never ours to take.

## 3. Flow: detect, say it out loud, ask, act, verify

Each step follows the same shape, so nobody is ever guessing what is happening.

| # | Step | What it says | What it asks with `-Ask` |
|---|---|---|---|
| 0 | Hello | the 5 things this will change on the machine, and the 3 it will not | `Continue? [y/N]` |
| 1 | GPU | card name, VRAM, driver version, and the compute class it maps to | only if the card is unsupported: explain and stop |
| 2 | RAM / CPU | total and free RAM, cores, page file | "will anything else heavy run while it renders?" |
| 3 | Disk | every drive, free space, NVMe or not | where the models live (default = biggest fast disk with room) |
| 4 | Goal | what you actually want to make | multi-select, each with its GB cost (see §4) |
| 5 | Reuse | whether another PC already has these weights | "copy from a folder or network share instead of downloading?" |
| 6 | Engine | installed or not, and where | if missing: consent, then run the upstream installer |
| 7 | ffmpeg | found or not | if missing: consent, then `winget install -e --id Gyan.FFmpeg` |
| 8 | Plan | the file list, total bytes, expected time, chosen profile, and the budgets it will pass to the engine | `Start downloading? [y/N/e(dit)]` |
| 9 | Fetch | per-file: skipped / resumed / done, with speed and ETA | nothing (Ctrl-C is safe, next run resumes) |
| 10 | Wire | writes the launcher's saved profile and the engine home | only on a conflict |
| 11 | Verify | `tela doctor`, sidecar `/healthz`, engine port answering, disk report | on failure: offer to show the log tail |
| 12 | Done | what to click first, where output lands, how to re-check later | — |

Under `install.bat` - the plain double-click - the last column does not happen. Steps 1, 3, 4 and 5
answer themselves from the numbers measured a moment earlier, and each answer is printed as a
`decided` line with the rule and the measurement behind it, so the run reads like an explanation
rather than a magic trick. Steps 0 and 8 keep their words - the five things this changes, and the
whole plan with its byte totals - but say yes themselves and write the same words to
`install-log.txt`. Nothing is decided twice with two different answers: the same function answers the
question in `-Ask` mode and prices it in the automatic mode.

Modes worth having from day one, because they are what makes this testable:

```
install.bat                   what a person double-clicks: -Auto, so nobody is asked anything
.\install.ps1 -Ask            the four questions, one at a time, on screen
.\install.ps1 -Auto           the machine answers them; -Ask wins if both are given
.\install.ps1 -DryRun         probe, print the plan and the byte totals, download nothing
.\install.ps1 -Verify         re-check an existing install, change nothing
.\install.ps1 -Repair         fetch only the files that are missing or the wrong size
.\install.ps1 -Yes -Goal video,upscale -ModelsDir E:\tela\models -Profile auto
.\install.ps1 -Profile lite   dedicated, lite or small; any other name is refused, nothing changes
.\install.ps1 -AllowTight     under -Auto: a drive short of room is warned about, not refused
.\install.ps1 -AllowSlow      under -Auto: a card under the floor runs on the smallest budgets
.\install.ps1 -Uninstall      list what it made, confirm, remove its own files
```

## 4. The part that matters: machine + goal → exact files

Today the launcher hardcodes one checkpoint, one quantisation and one text encoder per
profile, so a small card silently asks for files a beginner was never told to fetch. The
installer's job is to close that loop. Two tables drive it: **what must exist to boot**, and
**which budget and quantisation your card gets**.

**Required to boot the engine at all** (`hub/telamisu-server.ps1` passes these every start):

| File | Where | Note |
|---|---|---|
| `minimax_h3_fl2va_pruned_int8_convrot.safetensors` | `models\diffusion_models` | **not optional today** — it is the boot checkpoint. `docs/INSTALL.md` calls it optional; that is one of the bugs. |
| `minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors` | `models\loras` | folded into the boot checkpoint |
| video VAE + audio VAE | `models\vae` | no video without them |
| text encoder for the chosen profile (int8 or int4) | `models\text_encoders` | the profile names the file, so the wrong profile = "file not found" |

**Goal adds:**

| Goal | Adds | Rough bytes |
|---|---|---|
| Video from a photo / from text (Ref2VA, T2VA) | Ref2VA DiT, in the format picked at install time | 19.5 GB int8 · 11.0 GB four-bit |
| First-frame → last-frame video (FL2VA) | nothing, already required | — |
| Stills (H3-Image) | H3-Image DiT + VAE | ~20.6 GB |
| Upscale ×2 / ×4 (RelayVSR) | RelayVSR checkpoints + flash VAE | small |
| ComfyUI still buttons | ComfyUI portable | separate decision, see §7 |

**Machine picks the budget and the quantisation** (the third row is new; it is the reason
this round of work started):

| Detected | Profile | VRAM budget | pinned RAM | GPU limit | text encoder |
|---|---|---|---|---|---|
| ≥ 24 GB VRAM and ≥ 55 GB free RAM | `dedicated` | 28 GB | 64 GB | 85% | int8 (25.3 GB) |
| 12–24 GB VRAM, or a shared box | `lite` | 10 GB | 14 GB | 40% | int4 (14.7 GB) |
| **≤ 10 GB VRAM** | **`small` (new)** | **7 GB** | 12 GB | 40% | **int4 (14.7 GB)** |
| < 6 GB VRAM | refuse, explain, offer `-AllowSlow` | — | — | — | — |

Confirmed by the engine's own numbers, so this is a promise we can keep: at a VRAM cap of
8 GB it peaks at 7.43 GiB (RTX 4090, +1.9% time) and 7.30 GiB (RTX 3090, +2.6%), and it
runs down to 3 GB by streaming weights from NVMe at identical output. `preload_codecs
degraded to disk` is normal on these cards, not an error.

Both video formats are offered and the person installing picks one — the small card answer is
recommended, never forced. The four-bit DiT (11.0 GB against 19.5 GB, and the engine's own numbers
say 34–43% lower peak VRAM) is the pre-ticked choice on a card under 16 GB; taking the 19.5 GB int8
pair there prints a warning that it spills hard and can fail with out of memory, and then does what
was asked anyway, because it is their machine. Whichever pair is taken, the launcher boots the
matching format: the second line of `hub/profile.txt` records `w4a8` or `int8`, and the sidecar
turns that into `--checkpoint`, `--quant dit=` and the LoRA suffix the engine pairs with it
(`:branch` for four-bit, `:fold` for int8). The boot checkpoint comes in both formats for the same
reason — the engine loads one `--quant dit=` for the whole session, so the two files cannot be mixed.

## 5. Files it adds

```
install.bat            double-click wrapper: powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 -Auto %*
install.ps1            the flow above; thin, it only sequences the modules
install/probe.ps1      GPU, driver, RAM, disks and speed, the drive it recommends, engine, weights, ComfyUI
install/prompts.ps1    yes/no, pick-one, pick-many helpers with byte costs and plain-English blurbs
install/plan.ps1       machine + goal -> file set + profile + budgets + where spill goes (the tables in §4)
install/fetch.ps1      curl.exe -C - resume, size check against the catalog, skip-if-present, retry
install/verify.ps1     tela doctor, /healthz, engine port probe, free space, final plain-English summary
install/catalog.json   pinned fallback manifest: filenames, sizes, tiers, which profile needs what
docs/BOOTSTRAP.md      this file
```

Two ways it differs from the first sketch, both learned by running it. Sizes are checked against the
catalog, not against a checksum: the engine's repos publish no checksums we could pin, so a file whose
length is within 3 % of the catalog is accepted and anything else is re-fetched. And the compute class
of the card is never read — the usual query reports 4 GB for every card over that — so the installer
reports what it measured (`nvidia-smi` when present, an honest floor when not) instead of inventing a
capability it cannot see.

Rule it lives by: **when the engine is already installed, ask the engine instead of trusting
the copy.** `tela pull --help`, `tela doctor --json` and a scan of `models\` are the truth
about which tiers and quant packs exist; `catalog.json` is only the fallback for a machine
with no engine yet. That is what keeps the installer from rotting the next time the engine
renames a file.

## 6. Bugs this exists to fix (small, separate commits, reviewable alone)

> **Status:** all seven are fixed in the working tree — see the `Unreleased` section of
> [`CHANGELOG.md`](../CHANGELOG.md). They landed apart from the installer on purpose: each one is
> a real bug somebody hits on a smaller machine, and each is readable on its own.

1. `docs/INSTALL.md` calls FL2VA **optional**; the launcher boots from it. Wrong today, and it
   is exactly the wall a fresh install hits first.
2. `lite` names the **int4 text encoder**, which `docs/INSTALL.md` never mentions. A beginner
   who follows the guide gets a profile pointing at a file that is not there.
3. No profile fits an 8 GB card: `lite`'s 10 GB VRAM budget is bigger than the card. Add
   `small` (7 GB / 12 GB / int4) to `$Profiles` and the page's `PROFILES` object.
4. The page's `PROFILES` numbers have drifted from the sidecar's (`lite` 18/16/80 on the page
   vs 14 GB / 10 GB / 40 in the launcher), so the preflight audit shows figures nobody uses.
5. Starting the engine with missing weights dies without naming the file. Check before spawn
   and return the name and the folder in the error.
6. `CONTRIBUTING.md` says no installer may download the engine — reword to "may call the
   engine's official installer with consent; must never host or mirror engine or weight
   files" before the repo goes public again.
7. Docs missing what this whole thread proved people need: an 8 GB section with the measured
   numbers, and a "second machine: copy the `models` folder instead of re-downloading 48 GB"
   section.

## 7. Out of scope for v1

Installing ComfyUI portable (only two still-image buttons need it, and it wants to own its own
directory — detect it, use it, never install it). AMD GPUs, CUDA path, WSL, Linux, macOS.
Multi-GPU. Any change to `tela.exe`, which is third-party under BUSL-1.1 and stays out of git.

## 8. Checks before this is mergeable

- Runs on a bare PC with nothing installed and finishes with the page open and one video made.
- Runs twice: second run downloads nothing and changes nothing. **`install/selftest/second-run-test.ps1`
  runs this locally** — a whole install against a fake models folder and a downloader that only writes a
  few megabytes, then the same run again: the same total quoted, not one request, and every file the first
  run left behind identical by size, timestamp and SHA-256. The first version of that check failed on the
  real scripts, and what it caught was the engine's `pull` tier being offered again with nothing missing.
- `-DryRun` on the 8 GB box predicts the same file list that `-Verify` then reports.
- Every prompt is readable by someone who has never opened a terminal.
- `install.ps1` and everything under `install/` parses under **Windows PowerShell 5.1** — no
  `??`, no ternary, no PS7-only cmdlets; `curl.exe` ships with Windows 10+ so resume works there.
- CI rules by hand: no drive-letter home paths (`$env:LOCALAPPDATA`, never a literal one), no user
  profile spelled out in full, no tracked folder named `bin models output spill uploads downloads logs`,
  no binaries, nothing over 5 MB, no credential-shaped strings (a sample token stays short).
  **`install/selftest/hygiene-test.ps1` runs this bullet locally** — it reads the patterns and the size
  limit out of the workflow file instead of restating them, checks each one still matches a made-up
  sample before trusting it, and then scans `git ls-files`. Its first run failed twice on the repo as it
  stood: a test fixture whose fake token was shaped exactly like a real one, and two characters in
  `hub/telamisu-server.ps1` that PowerShell 5.1 reads as ANSI. Both are gone; the check stays.
- Nothing in the repo, the log or the docs ever contains this machine's paths.

## 9. Decisions taken

Asked in chat, one at a time, on 2026-12-20. Every answer was the recommended option, so these are
settled and the design has no open questions left in it. Revised 2026-12-26, on one instruction -
*for the four questions, let the system install for them, do not ask the users* - which moved the
questions from the screen to the machine without removing the answers from the record:

- **The four questions are now four decisions.** Where the files go, what to make, which video model,
  which memory budgets: answered by one pure function from the measurements taken a moment earlier,
  printed as `decided` lines with the rule and the number behind each, and written to the log the same
  way. `-Ask` puts them back on screen for the person who wants them; both modes go through the same
  function, so an answer cannot depend on which mode you are in. A machine that cannot run this is
  stopped before the first byte, with the measurement that failed and the switch that overrules it.
- **One page for a person carrying a zip.** `START-HERE.txt` at the repo root is the double-click and
  nothing else: what the installer works out by itself, where its log is if something fails, how to
  unblock a folder that Windows distrusts because it arrived from another computer, and the numbers a
  12 GB card should expect to see on screen. The README and this page both point at it, so the words a
  non-technical person has to read to get this installed are one file long.
- **Chatty, with one approval gate.** Each step says what this machine has and what it decided —
  and then the installer shows a single plan in plain English (files, sizes, free disk afterwards,
  roughly how long, and the exact commands it means to run). `-Ask` waits for one *Start*; the plain
  double-click prints the plan, says what a typical line costs and that it resumes if stopped, and
  proceeds. `-Yes` supplies answers from flags for scripted runs; `-DryRun` prints the plan and stops
  there. Asking twice for the same thing is a bug.
- **Third-party installers get run here — after being shown.** Tela's own installer and anything
  `winget` has are commands we execute, not commands we paste at you and hope. The URL and the command
  line are both printed, one `y` covers the pair, and the same lines go to the log. Under the plain
  double-click nobody is asked for that `y`, so the exact command line and the licence lines are
  printed in full instead, and named as such on screen: what you are not asked for, you are shown. The engine's
  installer is *fetched to a file first* and then run from that file: piping a URL into a shell answers
  a failure with one exit code and no way to tell whether the download, the script or the machine said
  no. Fetching first can say which — an HTML body (a proxy or login page wearing a 200) is refused as
  not-a-script, and everything the child printed is kept in `install-run.log` next to the install log
  and repeated on screen when the step fails. Declining prints the lines and continues the rest.
- **The models folder is one function, asked or not.** It picks the biggest *fast* disk
  with 120 GB or more free, which is often not `C:`; failing that, the fastest disk that still has
  room for the weights, with the shortfall named out loud; failing that, the biggest fixed disk,
  warned about because the spill files make a spinning disk the bottleneck. Nothing is ever refused
  for being slow or tight — the installer recommends, warns, and then does what the person answered.
  Spill goes on the same drive as the models, one test byte is written into the chosen folder before
  anything downloads, and the choice is written down once instead of being re-derived every run. The
  answer itself is recorded the same way the engine folder is: a one-line `models-dir.txt` at the repo
  root, git-ignored, read back by the probe (so a second run offers the folder again), by the launcher
  and by the sidecar (so weights on a second drive are found there instead of reported missing). It is
  obeyed only while that folder exists, so a note left by a drive that has moved on falls back to
  `<TELA_HOME>\models` rather than presenting an empty library. Scratch follows the weights: `spill`
  sits beside them, which is one rule now — stated once in the plan and obeyed unchanged by
  the launcher and the sidecar.
- **Fixes first, installer second,** in this repository, as separate commits (§6). The installer sits
  on top of code that already tells the truth about missing files.
- **ComfyUI is detect-only.** Two still-image buttons want it. The installer finds it if it is there,
  records the path, and if it is not, says which two buttons will be grey and moves on. It never
  installs ComfyUI and never rearranges its directory.
- **Something answering on `:8188` is not the same as *ours*.** The hub only kills a ComfyUI it spawned,
  tracked by the pid it wrote at launch. A ComfyUI the user started from their own launcher is left
  alone — it is their process, and killing it would be the installer crossing its own line. What the hub
  does instead is admit the consequence: the tela-backed image models are reported not-ready with the
  reason, and the page greys those rows. That is also why the folder paths (`tela-home.txt`,
  `comfy-home.txt`, `models-dir.txt`) are read once at start-up and never re-probed mid-session: the
  sidecar's answer about what can run has to stay as true as the answer it gave on `/healthz`.
- **The saved profile is a small git-ignored file: `hub/profile.txt`.** It follows the `tela-home.txt`
  habit — plain text, machine-local — rather than overloading that file, because the two
  answers change on different clocks: the engine folder moves when you reinstall, the profile changes
  when you move to another PC. It holds two lines: the budget profile, and the video model to boot
  (`w4a8` for the 11 GB pair, `int8` for the 19.5 GB one); a file with only the first line still works,
  the launcher then picks from the card and from what is on disk. `-DefaultProfile` and `HUB_PROFILE`
  still win over it, and the launcher reads the same file the sidecar does.

## 10. What is actually tested, and what is borrowed

Written down so nobody mistakes a plan screen for a working install.

Most of what follows is re-runnable in under half a minute, by anybody, on a machine with none of this on it:

    powershell -NoProfile -ExecutionPolicy Bypass -File install\selftest\run.ps1

Fourteen scripts. The twelve that keep their own score report 509 checks between them; the other two
print one line per name they read out of a source file. They build a fake models folder, a fake
`profile.txt`, a person who types scripted answers, a machine with drives it does not have (a SATA SSD,
a spinning backup disk, a USB stick, a network share) and a card it does not have either - since
2026-12-26 the typed machines include a 12 GB card with 16 GB of RAM, an 8 GB RAM box, a card below the
floor, and a box whose only drive is nearly full, which is what the four machine-answered decisions get
run against - a downloader that writes a file of a chosen size, a stand-in program that
warns on stderr while doing its job perfectly, and a second copy of the whole install run against that
pretend network, all under `%TEMP%`: no engine, no card, no download,
nothing of yours touched. Two of the fourteen need no fake machine at all. One reads the weight names out
of `install/catalog.json` and out of `hub/telamisu-server.ps1` and fails if those two lists ever stop
being the same list. The other takes §8's "CI rules by hand" bullet, reads those rules out of
`.github/workflows/ci.yml` while it runs, and applies them to this checkout — so those rules get
answered in one second on the machine you are already sitting at, from the same strings CI reads,
instead of by a red cross on GitHub after a push §7 says is not happening yet. See
`install/selftest/README.md` for what each covers and what it structurally cannot prove.

Proven on one Windows 11 box (RTX 5090, 127 GB RAM, two NVMe drives, no engine installed, ffmpeg
present through winget), with `-Yes -DryRun`:

- every step from 0 to the plan prints, in order, in plain English, and the run exits 0;
- the card is read from `nvidia-smi`, the profile chosen from the measured VRAM and RAM, and
  `-Profile small` on that same box produces the int4 text encoder instead of the int8 one;
- the file list follows the ticked goals (4 boot files, the 25.3 GB text encoder, the 19.5 GB Ref2VA
  when *video* is ticked, nothing for stills when they are not), and the plan's drive line names the
  drive and says what will be free afterwards — the download plus a 20 GB spill reserve subtracted,
  with a warning when the result falls under the catalog's 10 GB headroom; files that are disabled, or
  that only the engine can name, are left out of the total instead of inflating it;
- the video-model question offers both pairs, ticks the one the catalog recommends for the measured
  card, and the plan then carries the other half of each pair as `not used` rows so the choice is
  visible: this box (31.8 GB card) defaults to the int8 pair — 69.3 GB for *video*, 78.3 GB with every
  goal; `-Profile small` defaults to the four-bit pair — 40.6 GB and 61.2 GB; `-VideoModel heavy`
  on top of `-Profile small` swaps the file rows and prints the out-of-memory warning; a name that is
  not `light` or `heavy` is met with a plain-English complaint and the recommended default;
- with `-Goal video,upscale` on this box, which has no engine, the ×2 upscale row prints as
  `not fetched` and then names both files our own launcher looks for —
  `relayvsr_x2_lightx2v_int8_convrot.safetensors` and `relayvsr_flash_vae_x2_fp32.safetensors` — with the
  folder each one belongs in spelled out in `docs/INSTALL.md`. The row used to read
  `(found from the engine)`, which on this machine was a polite way of saying nothing: that button
  greys itself out until both files are present, and nothing in the repo said so;
- under `-Ask`, the drive question lists every fixed drive with its free space and the drive type, ticks the one the
  default function picked, says in one line why that one was picked, and asks which drive the model
  files should live on; on a single-drive box it degrades to the folder question. A drive with less
  than the catalog minimum free gets the warning and a yes/no, and taking it anyway is allowed — the
  installer warns about a spinning or USB drive and moves on. A folder typed by hand has its drive
  measured again (or the screen says it could not be), one test byte is written into it before any
  download is planned, and a path nobody can measure is reported as unknown rather than as free.
- the four answers `install.bat` now makes on its own were proven against machines that are not this one:
  a 12 GB card with 16 GB of RAM and three drives is put through the same decision function the installer
  calls, and the shared budgets, the 11 GB four-bit video pair, the day-one goals and the fast drive all
  come out of the measurements it was handed, each with its reason. The stop paths were proven the same
  way — a box whose only drive is nearly full, a box with 8 GB of RAM, a card below the floor — along with
  the switches that overrule each of them (`-Ask`, `-AllowTight`, `-AllowSlow`, `-ModelsDir`,
  `-VideoModel`, `-Profile`, `-Goal`), and the rule that the price put on a drive is never less than what
  the plan will write there. And the whole walk has been run here with the keyboard taken away - `install.ps1
  -DryRun -Auto` with stdin closed, exit 0, four `decided` lines, plan printed, nothing written - which is
  how the first version of this was caught: the answers were being stored in `$Auto`, the name of the
  switch itself, and PowerShell kept the switch's type on the variable, so the script died on its own
  assignment before the first question it had replaced. A typed machine cannot trip that, so the run is
  part of `auto-test.ps1`'s wiring checks now. What a typed machine cannot supply is the rest: that a
  real 3060 holds the four-bit pair inside 12 GB without an out-of-memory partway through a clip. That is
  the thing the 3060 is for, and nothing here claims it yet.
- the **copy that gets carried checks itself**: the package was unzipped into a folder with no git in it
  and the checks were run there, with an `install-log.txt` full of this machine's real paths sitting in
  the folder as the thing that must *not* be read as source. So the fourteen scripts can be run on the
  second PC and whatever they print can be sent back, instead of being something that only works where
  the repository lives;
- the engine's installer line is printed and **not** run under `-DryRun`; declining a consented
  command prints the line and keeps going;
- which video model actually boots was tested against real files on disk, not against a running engine:
  the sidecar functions were lifted out of `hub/telamisu-server.ps1` by its own parser and run
  against a fake models folder, 32 ways — the answer in `profile.txt` wins over the card, a four-bit
  answer whose file is missing falls back to int8 and says why, the LoRA suffix moves with the format, a
  `small` card running the 19.5 GB file warns on every start (whether it was chosen or simply all that
  was installed), a big card stays quiet, and a missing checkpoint blocks the boot and names the file;
- `-Verify` was run the same way against eight combinations of "what is on disk" × "what line 2 says", so
  the pair-mismatch case ("profile.txt asks for the 11 GB four-bit video model but it is not under …")
  is a sentence the code really produces rather than one that was imagined;
- the standalone render paths were checked the same way: the RAM figure a still or an upscale may
  promise follows the profile in use (`small`→12 GB, `lite`→14 GB, `dedicated`→64 GB, a profile that
  started wins over the file, an unrecognised one falls back), and the quant a still starts with is read
  off the image checkpoint found rather than assumed — int8 for the file this installer fetches,
  `w4a8` for a four-bit image file, and never int8-forced onto something else;
- the questions themselves were driven by replacing the keyboard, not by piping answers at the script
  (a redirected stdin is refused on purpose — see step 1). 52 checks replay those answers through the real helpers:
  Enter takes the default everywhere, `y`/`no`/`YES`/gibberish land where they should, a list accepts
  `2`, `1,3`, `1 3`, `all`, `none`, and an off-the-end number keeps the ticked boxes; a folder question
  is answered the way a person actually answers it — `E` becomes `E:\tela\models`, `g:` keeps the
  default's leaf, a typed path or a `\\nas\share` is taken as typed, a letter that is not a drive and a
  bare word that is not a folder are asked again rather than turned into a directory (this is the bug
  that once created a folder called `y` on the system drive, and then robocopied the word `no`); a dry
  run never runs a consented command, declining is allowed, saying yes runs exactly the line that was
  printed, reports its exit code, and keeps what the command said in `install-run.log`;
- the download stage was driven with the downloader replaced by a function that writes a file of a
  chosen size : a file of the expected size lands under its final name
  and the `.part` disappears, a file far short of what was promised is refused and kept as `.part` for
  the next run instead of renamed, the tolerance honoured is the one in `catalog.json`, a downloader
  that claims success and wrote nothing is not believed, an `HF_TOKEN` sitting in the environment never
  reaches the screen (only the words `<HF_TOKEN>` do), the `pull` line carries the chosen format and the
  chosen folder with no stray trailing backslash, and a command that was only shown is never logged as
  run. Writing that check is what found two things that would have stopped a real install cold: the
  `pull` line was being executed with `Invoke-Expression`, which cannot run a quoted path followed by
  arguments at all, and a single line on stderr from `curl` or `winget` was fatal under the installer's
  `Stop` preference. Both are fixed — pulls now go to a child PowerShell, so the line printed is the
  line that runs, and external programs are judged by their exit code;
- fetching somebody else's setup script is its own step with its own reasons for saying no: a body that
  opens with `<` is refused as a web page rather than executed, a nearly-empty answer says how many
  bytes came back, a dead address contributes one sentence instead of a stack trace, and a real script
  — `param(`, a `function`, a `Write-Host` — is still accepted behind a byte-order mark. Twelve of the
  48 checks above are exactly that, with the transfer replaced by a function so no address is contacted;
- what the screens say about a tool that works perfectly but has something to complain about was driven
  with a stand-in program that writes to stderr and exits 0 — 11 checks: `tela doctor` reports
  `ok / exit 0` rather than quoting the warning as the failure, the engine's tier list is still read off
  its `pull --help` even when that help lands on stderr, and a program that fails on stderr is still
  reported as failing, with its real exit code. The same stand-in against the previous shape of that call
  printed `no (exit 1)` for a healthy engine: a false alarm on the one screen people trust to be true, now
  fixed and tested both ways;
- running the same installer a second time was driven end to end against a fake models folder and a
  pretend network - 60 checks: the first run fills the folder, a file truncated the way a dropped
  browser download does is spotted and fetched back on its own, and the second run quotes the same
  total, asks the network for nothing, and leaves every file the first run put there identical by name,
  size, timestamp and SHA-256. It asks the harder question too: a tier the engine downloads for itself
  should not be offered again once every file in that tier is on disk. In the version before that check
  it was, so `plan.ps1` now queues a `pull` tier only while one of its rows is still `to fetch` or
  `wrong size`, and a declined offer prints the full command, logs nothing as run, and changes no file;
- what a real machine reported back after a field install - a pull that ran for sixty-three
  minutes, exited 1, left one file missing, and a person who finished it by hand with two `curl`
  commands - now drives the download stage: 5 of the checks. A nonzero exit is reported as a failure
  with its code and the last of what the engine printed, the file the pull already placed is not
  fetched twice, the missing one is fetched by the direct route that resumes, and a tier completed
  that way stops calling itself a failure. A pull the person *declined* is none of these: no
  fallback runs behind their back;
- the verify report grew a row of its own for the thing that makes the two still-image buttons work
  (eight cases, now eleven): ComfyUI found is an `ok`, ComfyUI missing is a note saying the buttons
  stay grey until it is added and that video is unaffected - the state of a real machine whose
  `/image/render` answered 503 because nothing at install time had said ComfyUI was a thing that
  exists. `install.ps1` says it too, at the goals question and again at the end;
- **one still image has been rendered for real on this box**, through the page: Qwen Image 2.1 on the
  ComfyUI engine, a Russian prompt carrying an em dash, a middot and a snowman, 576x320 on the 8-step
  ladder. The engine cold-started underneath the waiting render in 10.5 s, the graph ran in 10.9 s, and
  a 404 KB PNG landed in the output folder. Three things had to be fixed before that sentence could be
  true, and all three were broken: a prompt that is not plain English reached ComfyUI as undecodable
  bytes and the request died as a 500 before any node ran; weights that live on a second drive through
  `extra_model_paths.yaml` were reported missing because the sidecar never read that file; and every
  Generate *after* the first failed with "ComfyUI was stopped while this render waited in the queue"
  against an engine that was sitting there healthy - the pump read "no cold start of mine is in
  flight" as "the engine died" without asking the port, and logged nothing while it did. Two presses
  back to back against an already-warm engine now finish in six and seven seconds. 47 checks in
  `install/selftest/comfy-encoding-test.ps1` hold all three open, one of them by submitting to a real
  socket and reading the bytes back;
- and the installer talks to a person now instead of at one: by default it prints decisions with
  their reasons and nothing else - the full plan table, the per-file skip lines and the engine's
  own output go quiet - while `install.bat -Verbose` restores every line, including each child
  command's full output as it runs. The checks that assert on what is printed run with `-Verbose`
  for exactly that reason.

- `-Verify` reports each check and exits 2 with the manual guide named; `-Uninstall` deletes the two
  files this installer wrote, removes no folder at all, and deletes nothing without a typed `y`;
- `-Uninstall` was run against a fake drive whose spill folder holds a file that is not ours. 19
  checks, and a typed `y` removes the two files this installer wrote, keeps its own two logs as the
  record, and leaves every folder standing — including one that could not be deleted, which is
  reported as still there rather than written in the log as gone;
- which drive gets recommended, and what the plan says about the room left afterwards, were run
  against drives this box does not have — 44 checks: a SATA SSD wins over a bigger spinning disk, a
  nearly full NVMe is still offered over a roomy hard drive with the shortfall named instead of a
  refusal, a USB stick is never the suggestion while an internal drive exists, a machine reporting no
  drives at all still gets a folder and says why, and the space behind a folder nobody probed is
  measured live or admitted as unknown — a network share, and a typed path with no drive letter in it.
  Three crashes came out of writing it: `Join-Path` refuses to name a drive it cannot see,
  `Split-Path -Qualifier` throws on a path with no drive letter, so anybody typing `my\models` at the
  question would have stopped the installer with a red error where it should have asked again, and
  answering the drive list with Enter took the first character of the recommended path to name the
  next question - `\` for a network share, an exception for a machine whose drives could not be read.
  Plan paths are built as text now, the drive letter is read as text, a folder with no drive letter
  keeps its spill folder beside it and says so, and a blank answer stops with one plain line pointing
  at the manual guide rather than a stack trace;
- the budget written into `hub/profile.txt` - the one thing this installer leaves on the machine - was
  run against typed cards and against the launcher's own source, 51 checks: a card under 6 GB is a
  stop sign rather than a budget, exactly 6 GB and 10 GB get the smallest budgets, 24 GB with 32 GB of
  RAM is a shared box, `-ForceSmall` brings a 48 GB card down on purpose, and every name that table
  can hand on is one of the three `hub/telamisu-server.ps1` keeps in `$script:ProfileNames`, which the
  check reads out of that file so the two lists cannot drift apart. `install.ps1 -Profile banana` was
  run for real: exit 1, the three usable names printed, the card never read, nothing written. Until
  that check existed a made-up budget could be filed into `profile.txt` from the command line, after
  which the launcher started every day on `dedicated` and never said so;
- a `-DryRun` run leaves no folder behind — the models folder it offered to create was not created —
  and writes one file, its own `install-log.txt`, which git ignores; what the commands it runs for you
  actually said goes to `install-run.log` beside it, ignored the same way and kept by `-Uninstall` for
  the same reason;
- one real file has been fetched by the installer's own fetch code: the 0.56 GB audio VAE,
  605,254,808 bytes in 7 s, into a throwaway folder outside the repo. The `.part` file was renamed
  cleanly, nothing was left behind, the size landed 0.66 % off the catalog figure (inside the 3 %
  tolerance), and the inventory scan then looked at that folder and reported the file as present with
  no size complaint. That is the only weight byte this installer has ever moved;
- all seven scripts parse under PowerShell 5.1, `catalog.json` parses as JSON, and the CI path and
  credential patterns find nothing in any of them;
- the sizes and addresses in `catalog.json` were read from Hugging Face on 2026-12-20 by asking each
  URL for one byte and reading the length back: all ten addresses answer, and the real lengths match
  the catalog to within 1 %. That check is also how the one wrong path was found — the int4 Ref2VA
  file sits under `dit/` in its repository, not where the first draft said. The 3 % size tolerance
  stays, because a length still proves nothing about the contents.

Not proven, and claimed nowhere:

- **no install has ever been completed by this installer**: one small file was fetched into a temp
  folder and deleted, no full set has been downloaded, and no video has been rendered by it;
- the tier names and `doctor --json` fields scraped from the engine come from its README, never
  executed here, which is exactly why `catalog.json` is the fallback and the scrape is best-effort;
- nothing has run on any card under 24 GB. The first real target named is a 12 GB RTX 3060: it would read
  12 GB, clear the `lite` floor of 11 GB, decide `lite` on its own, take the 11 GB four-bit pair, and
  price the drive it picked at roughly 41 GB free for video alone or 61 GB with stills ticked (plus the
  20 GB spill reserve and 10 GB of headroom, which is what the stop compares against). How much system
  RAM that PC has does not change the answer — `dedicated` needs 55 GB — so the card is the only
  measurement that matters there, and it has simply never been measured;
- the four-bit route is the engine's own, read off its README and CLI docs, and its two halves are
  worth keeping apart. **Fetching** it asks the engine for the format: `tela pull <tier> --yes
  --gpu auto --models "<folder>" --quant dit=w4a8 --quant text=w4a8` for the 11 GB pair, `dit=int8
  --quant text=int8` for the 19.5 GB one — the pair comes from `pull_quant` in `catalog.json`, which
  copies the engine's published recipe. **Booting** it is different: the launcher passes `--quant dit=`
  and, for the video decoder, its own `--quant vae-video-dec=int8` — because the text encoder it loads
  is the file the profile names and the engine's own note is that one `--quant dit=` covers the session.
  No `--quant text=` flag is ever passed by `hub/telamisu-server.ps1`, so the encoder runs at whatever
  quant the engine's default picks for the file it opens. Neither form has been run here, and **no
  finished video has come out of Telamisu on a small card on either format**. The `w4a8` boot path, the
  `:branch` LoRA suffix and the `--models` flag
  on `tela pull` are all doc-derived, so the first run on a 12 GB card is the real test of this whole
  round; `install.bat -Verify` is what tells you whether the file the launcher points at is actually on
  disk.
