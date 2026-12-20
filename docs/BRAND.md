# Brand

The Telamisu name and its artwork are **not** licensed under the Apache 2.0 grant that covers the
code. This file says what you may and may not do with them.

## The lockup

| | |
|---|---|
| File | [`assets/img/telamisu-logo.webp`](../assets/img/telamisu-logo.webp) |
| Artwork | **KNC Studio**, drawn for this project |
| Size | **1054 × 274 px**, WebP with alpha, untrimmed on its own canvas — exactly 2× the 1× lockup of 527 × 137 px |
| In the app | the same artwork, inlined as a data URI inside `hub\telamisu.html`, so the page renders with no network |
| Display height | 48 px (40 px on narrow layouts), width follows aspect ratio |
| Clear space | at least ¼ of the lockup height on every side |

The file is stored at 2× so the README stays sharp on a high-density screen, and as WebP because
that is what the bytes actually are. The 1× geometry is still 527 × 137 and that is what the app
draws — same artwork, same canvas, four times the pixels.

The artwork ships **untrimmed on its own canvas** — do not crop it, auto-trim it or "tidy" the
transparent margins. The internal spacing is part of the drawing, and the in-app copy and the asset
have to stay identical.

## The name

* **Telamisu** — one word, capital T, lower case everywhere else. In code and filenames:
  `telamisu`.
* Never "Tela MISU", "Tela-misu", "Tel A Misu", and not **Teramisu** — that was the earlier name of
  this project and survives only in historical notes and the [history](HISTORY.md).
* Tela, the engine, is a different product by a different author. Keep the two names visibly
  separate: "Telamisu" is the interface, "Tela" is what it drives.

## You may

* use the lockup to talk about this project truthfully ("the Telamisu hub", a screenshot, a fork's
  "originally based on Telamisu" note)
* display it in the app, unmodified, at the sizes above
* keep the footer credit, which is how the artwork gets attributed

## You may not

* use the name or the lockup as the identity of your own project, or in anything that reads as an
  endorsement
* recolour, stretch, rotate, add effects or drop shadows, place on a busy background, or rebuild the
  wordmark in a similar typeface
* relicense, re-export or redistribute the artwork as your own — the code licence does not cover it
* use the Tela name or marks at all: they belong to the engine's author

Forking the code is welcome and encouraged. **Forking the identity is not** — if you ship a
modified version under a different name, commission or draw your own lockup. It takes an afternoon
and it keeps KNC Studio's work and the engine's trademarks both unambiguous.

## Questions

Ask in an issue before building anything around the name (a hosted service, a paid bundle, a
derivative product). Silence is not permission.
