# History

Telamisu was built privately, on one machine, for one job: make a local video model usable without
living in a terminal. This file is that history in one page. It is here so the code's oddities make
sense — not as a changelog, and not as a promise about where the project goes next.

## Why 1.0.0 is the first commit

The public repository starts with a single commit at `v1.0.0`, with no imported history. Two
reasons, both practical:

1. the private working copies were never a clean linear history — they were a working folder plus
   dated snapshots, and rewriting them would have been theatre;
2. those snapshots contain machine-specific paths and username-bearing absolute paths throughout.
   Publishing a history that leaks a personal filesystem layout would be a careless thing to do to
   a project other people are about to clone.

So everything before this is prose, and everything after it is `git log`.

## The shape of the work

**Terminal first.** For a long time there was no app at all — just `tela.exe serve` in one window
and a hand-edited `curl` in another. The scripts that grew out of that are still visible in the
sidecar's shape: it exists to do exactly the things a terminal was doing by hand (start, stop, tail,
copy the file out of `%TEMP%` before it disappears, then run a CLI pass the HTTP API has no route
for).

**The first page, and a name.** The earliest browser UI was a status page: is the engine up, what is
it logging, when did a render land. It was called **Teramisu**. That name is obsolete — the project
is **Telamisu** — and you will still find the old spelling in a few historical notes and in the
footer of an early mockup. Nothing functional depends on it.

**1.1 — the Upscale studio.** The engine's upscaler was CLI-only and had far more knobs than anyone
could remember (`--scale`, `--quant`, `--detail`, `--interval`, colour fix, `--batch`, `--overlap`,
`--tile`, `--tile-overlap`, `--noise`, `--seed`, `--crf`, `--pixfmt`, `--vram-budget`). Rather than
document them, the tool made them fields: drop any file in, `ffmpeg` normalises what Tela cannot
read, one CLI pass runs, the result lands in the output folder. A native Windows file dialog and a
"preview any local media path" route came with it, because pasting paths was worse than clicking.

Later, the tab itself went away. On the machine this was built on, studio passes kept failing while
holding the GPU, and a control that fails in the middle of a job is worse than no control. The page
no longer offers it — `enterStudio()` refuses, and an older saved state cannot reopen it — while the
sidecar keeps every `/upscale/*` route and the upscaler catalogue, and History still runs the simple
×2 pass. So the knob list above describes the routes, not today's interface — and nothing here plans
to bring the tab back.

**1.2 — the `first_frame` fix, which is the reason to keep this file.** FL2VA mode was accepting a
photo and producing video that ignored it. The prompt was respected, the model was fine, the VRAM
was fine — the photo was being sent under the key `input_reference`, which the FL2VA checkpoint
does not read. Measured on a real render: frame 0 of the output sat **9.6 dB** from the input photo
without the fix and **29.5 dB** with it, once the same pixels went out as `first_frame`. One key
name, found by comparing frames instead of guessing. That measurement is why the code still carries
"we measured this" comments, and why [the architecture notes](ARCHITECTURE.md#honesty-rules) insist
on reporting what is missing instead of assuming success.

**1.5-era — a second engine, and one honest deletion.** Qwen Image 2.1 does its best work through
ComfyUI, not the Tela CLI, so the still-image path grew a second backend: per-model routing, one
API-format graph per family (`hub\qwen21-t2i-workflow.json`, `hub\zimage-t2i-workflow.json`), and a
model catalogue that resolves each row's weight files against every mounted models root — so
"installed" means *this file exists at this path*, and a row can be honestly disabled.

Flux 2 Klein was attempted, wired, and **dropped**: the graph submits, a PNG arrives, and the images
come out wrong. Its template (`hub\flux2-klein-t2i-workflow.json`) is still in the tree so a later
tuning pass is a JSON edit rather than a re-derivation, but it is not offered in the UI. A plain
"it runs" is not the same as "it works", and shipping a mode that produces bad pictures is worse
than shipping one fewer mode.

**The interface years.** Most of the actual effort went into the page: a mode picker that states
what each mode requires, one scroll pane per column so a long log cannot push the Generate button
off screen, a sticky action bar, an explicit disabled palette (grey means *unavailable*, never
"haven't got round to it"), minimum type sizes for a control that will be clicked while a GPU is
busy, grouped prompt presets with preview and shuffle, one status banner instead of nine widgets
each half-updated, and a 1024 px breakpoint because laptops exist. Late in that stretch the brand
lockup was commissioned from **KNC Studio** and shipped untrimmed on its own canvas
([brand rules](BRAND.md)).

**Publication.** The last pass before this release was not a feature pass: it removed hard-coded
drive letters and the author's own machine paths, moved version truth into `VERSION`, made
`/healthz` publish every resolved directory so the page renders real paths, dropped unused
prototypes and a preset folder that turned out to have no references, and added the docs and CI you
are reading. Single commit, `v1.0.0`, no imported history.

**1.0.2 — the synced compare.** Comparing two renders meant playing one clip, scrubbing the other
and guessing at the half-second between them. The Compare panel now drives both as one transport:
whichever clip is played becomes the master and the follower mirrors its timestamp (drift past 0.3 s
is corrected), the shorter clip stops on its last frame under an amber `END` tag while the longer one
plays out, and one bar owns play, scrub, time and restart. The `SYNC` pill turns it off per pair —
native controls come back when it does — and the choice is remembered. The build toolchain moved into
the repo with it (`hub\build`): the page is rebuilt from a pinned `1.0.1` source by `_build102.js`,
and `_sweep102.js` runs eleven checkers — the two new ones plus nine legacy checkers re-aimed at the
repo page — and is judged by exit codes only.

**1.0.3 — the viewing pass.** Picking a clip used to hurl it into playback; now a selected clip
loads paused on its first frame and only a video that just finished generating plays by itself,
once, stopping on its last frame. Both player surfaces letterbox instead of stretching — the image
shares the video's box and `object-fit: contain` holds every ratio, full screen included — and the
Compare panel grew a `FULL SCREEN` pill of its own: the whole panel, clips, bar and captions, on a
black stage with the clips letterboxed to fit.

## What did not come along

* the private revision folders and their throwaway checker scripts, which asserted literals from an
  install layout nobody else has
* scratch UI prototypes and superseded logo exports (the brand source stays with the designer)
* anything from the working data folders: no engine binary, no weights, no renders, no logs, no
  spill. Beyond the licence question, a rendered frame can contain somebody's face or somebody's
  document, and a git history is forever

## If you are reading this to change something

Start with [ARCHITECTURE.md](ARCHITECTURE.md) for how the pieces talk, [ENGINE.md](ENGINE.md) for
what the engine needs, and [CONTRIBUTING.md](../CONTRIBUTING.md) for the two constraints that catch
people out. When a comment records a measurement, believe it or re-measure it — do not quietly
delete it.
