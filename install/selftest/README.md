# Checks that need no graphics card, no engine and no download

    powershell -NoProfile -ExecutionPolicy Bypass -File install\selftest\run.ps1

Under half a minute, no questions asked. Exit code 0 means everything passed; anything else prints the failing
script and the line that failed.

These exist so the sentence **"this was tested"** in `docs/BOOTSTRAP.md` can be checked rather than
trusted. Everything they cover is the part that does not need the engine: which file the launcher would
pick, what the installer would ask, what `-Verify` would report. Nothing here proves a video renders —
that needs a real card, and the repo says so plainly rather than implying otherwise.

What each one guarantees before it starts: **no download, no `tela.exe`, no weight bytes, nothing written
outside `%TEMP%`.** They never look at your real `models` folder, your real `hub\profile.txt` or your
real install — each builds a fake machine in a throwaway folder, and deletes it at the end.

| Script | What it puts under test |
|---|---|
| `parse-check.ps1` | every shipped script parses under Windows PowerShell 5.1, and `catalog.json` still has the shape the installer reads (files, the two video-model options, the goals, the disk thresholds) |
| `sidecar-boot-test.ps1` | which video model actually boots. The sidecar functions are lifted out of `hub/telamisu-server.ps1` by its own parser and run against a fake models folder: the answer in `profile.txt` beats the card, a four-bit answer whose file is missing falls back to int8 and says why, the LoRA suffix moves with the format, a small card running the 19.5 GB file warns on every start, a missing checkpoint blocks the boot and names the file. Also the RAM figure a still or an upscale is allowed to claim, and the quant a still starts with |
| `verify-report-test.ps1` | the eight cases `-Verify` can meet — both formats installed, only one installed, what line 2 of `profile.txt` says about it, and nothing installed at all — so a pair mismatch produces a real sentence rather than a silent pass |
| `prompts-test.ps1` | the questions themselves, with the keyboard replaced: Enter takes the default everywhere, `y`/`no`/`YES`/gibberish land where they should, a list accepts `2`, `1,3`, `all`, `none`; the single *Start* gate; and consented commands — a dry run never runs one, declining is allowed, yes runs exactly the printed line and reports its exit code |
| `space-test.ps1` | the two numbers a person decides with — which drive gets recommended, and what the drive looks like after the download — checked against drives this machine does not have: a SATA SSD wins over a bigger spinning disk, a nearly full NVMe is still offered over a roomy hard drive with the shortfall named instead of a refusal, a USB stick is never the suggestion while an internal drive exists, and a machine that reports no drives at all still gets a folder and an explanation. Free space for a folder the probe never saw is either measured live or admitted as unknown: a network share and a typed path with no drive letter are named as such rather than reported as 0 GB. The spill folder stays on the drive the weights go to, a whole drive or a driveless path is noticed out loud instead of being filed under `..\`, and the plan subtracts the download and a spill reserve before it prints the room left — a tight drive gets warned about, never blocked |
| `profile-test.ps1` | the one answer this installer leaves behind: line 1 of `profile.txt`, read back at every start-up, and line 2, which says which video model to boot. The card-to-budget table is run against typed cards — a 4 GB card is a stop sign rather than a budget, exactly 6 GB and 10 GB get the smallest budgets, 24 GB with 32 GB of RAM is a shared box, `-ForceSmall` brings a 48 GB card down on purpose. `-Profile` is only accepted in the names the launcher actually keeps in `$script:ProfileNames`, which this file reads out of `hub/telamisu-server.ps1` so the two lists cannot drift apart, and `install.ps1 -Profile banana` is really run: exit 1, the three usable names printed, the card never read, nothing written. Every budget in `catalog.json` has to be one the launcher can boot, and the second line the installer writes is pinned to the two formats the sidecar knows |
| `files-agree-test.ps1` | the file names this installer promises and the file names the launcher actually hands to `tela.exe`. Both lists are read out of their own source and held against each other: the five files a boot cannot happen without, the text encoder each memory budget names, the `--quant dit=` flag each video format needs, the LoRA's `:fold` → `:branch` suffix swap, the GB a video pair advertises versus the two rows behind it, and the two files the ×2 upscale button looks for. Any weight the launcher asks for that this installer does not fetch has to be excused here **by name, with a reason**, so adding a hardcoded weight is a decision rather than tomorrow's silent mismatch — and both RelayVSR names have to still appear in `docs/INSTALL.md`, because a plan screen nobody reads is not a guide |
| `hygiene-test.ps1` | the four rules CI checks by eye — no machine-specific path in a tracked file, no weight file or engine binary, nothing over the size limit, no credential-shaped string. They are not restated here: the script reads them out of `.github/workflows/ci.yml` while it runs, proves each scraped rule still bites against a made-up sample, and then applies them to `git ls-files`, so a rule that stops matching on either side is a failure rather than a quiet pass. Plus three things the workflow cannot see from the outside: every shipped script and `catalog.json` is plain ASCII, LF, no byte-order mark and one final newline (Windows PowerShell 5.1 opens a BOM-less UTF-8 script as ANSI, so the first curly dash somebody pastes in turns into mojibake on the screen; the `.bat` files are the deliberate exception, because cmd.exe wants CRLF); every check in this folder is wired into `run.ps1`, so a check cannot sit here unrun; and `install.ps1` loads exactly the five modules `docs/BOOTSTRAP.md` section 5 names |
| `fetch-test.ps1` | the download stage with the downloader replaced by a function that writes a file of a chosen size, so no address is contacted: a file of the expected size is renamed into place and the `.part` disappears, a file far short of what was promised is refused and kept as `.part` for the next run, the tolerance in `catalog.json` is the one used, a downloader that claims success and writes nothing is not believed, an `HF_TOKEN` never reaches the screen, and the engine's `pull` line is built with the right format and folder, shown before it runs, and never logged as run when it was only shown |
| `stderr-test.ps1` | what the screens say when a program that works perfectly has something to say on stderr, which is what command-line tools do. A stand-in `.cmd`, written into a throwaway folder, warns on stderr and exits 0: `tela doctor` must then report *ok / exit 0* instead of quoting the warning as the failure, the engine's tier list must still be read off its help text, and a program that genuinely fails on stderr must still be reported as failing, with its real exit code |
| `uninstall-test.ps1` | the one path that can destroy something a person made. A fake repo and a fake drive: a profile, an engine home, a log, and a spill folder holding a file that stands in for finished work. Answering no deletes nothing; a typed y removes the two files this installer wrote and keeps its own log as the record; every folder is printed with how many files and gigabytes it holds and then survives, because this installer did not make it; and a file another program is holding is reported as still there rather than logged as deleted |

Three things these checks deliberately cannot do:

- **they cannot prove a render works.** That needs the engine and a card. No script here claims it;
  `docs/BOOTSTRAP.md` keeps a list of exactly what has and has not been run on real hardware;
- **they cannot catch a probe that misreads real hardware.** The drives in `space-test.ps1` are typed
  into a table by hand, so a hybrid disk Windows reports as an SSD, or a card whose reported memory is
  wrong, only shows up on the machine itself. That is why every screen prints what it measured next to
  what it decided, and why the drive question can be answered with a typed path;
- **they cannot ask a real person.** `prompts-test.ps1` shadows the input function rather than piping
  answers at the installer, because the installer refuses a redirected stdin on purpose — it will not
  guess at an answer when nobody can type one. If you ever make it accept piped input, that refusal
  test needs updating with it.

Adding a check: one script in this folder that prints `PASS`/`FAIL` lines and ends with a summary line,
exits non-zero on any failure, and gets its repo path from `$PSScriptRoot` (never an absolute path —
CI fails the whole build on a machine-specific one). Add its name to `$tests` in `run.ps1`.
