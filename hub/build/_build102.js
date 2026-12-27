/* Builds ..\telamisu.html (the page the sidecar serves) from the clean shipped source
   src\telamisu-1.0.1.html. Telamisu 1.0.2 is one feature: SYNCED COMPARE PLAYBACK.
     - two videos picked in History compare at the same timestamp: whichever clip is
       played becomes the master and the follower mirrors it (drift > 0.3 s is corrected)
     - the shorter clip stops on its last frame and wears an END tag while the longer
       one plays on - no loop, no rewind
     - one shared transport bar (play/pause, scrubber, time, master label, restart);
       native controls are hidden while sync is ON
     - a SYNC pill toggles the whole thing; it is ON by default and greyed out unless
       both picks are videos. Both clips stay muted.
   The page is never edited directly: single-line replacements live here, multi-line
   blocks in _build102_extra.js (whose JS rides in _cmp102_block.txt). Any missing
   anchor is a hard failure. Run: node _build102.js */
const fs = require('fs'), path = require('path');
const SRC = path.join(__dirname, 'src', 'telamisu-1.0.1.html');
const DST = path.join(__dirname, '..', 'telamisu.html');
let h = fs.readFileSync(SRC, 'utf8');
if (/\r/.test(h)) throw new Error('the 1.0.1 source is not LF-only - re-check before building');
let n = 0;
function rep(old, txt, label) {
  const p = h.split(old);
  if (p.length - 1 !== 1) throw new Error('anchor "' + label + '" matched ' + (p.length - 1) + ', expected 1\n  ' + old.slice(0, 90));
  h = p.join(txt); n++;
}
function has(s, label) { if (!h.includes(s)) throw new Error('expected content missing: ' + label); }

/* ---- 1 · version identity 1.0.1 -> 1.0.2 (title, header pill, footer build line) ---- */
rep('<title>Telamisu v1.0.1</title>', '<title>Telamisu v1.0.2</title>', 'title');
rep('by KNC Studio</span> v1.0.1</span>', 'by KNC Studio</span> v1.0.2</span>', 'version pill');
rep('Telamisu 1.0.1 \u00b7 local engine console', 'Telamisu 1.0.2 \u00b7 local engine console', 'footer build line');

/* ---- 2 · the sync toggle is remembered like every other control state ---------------- */
rep(",'preset','seed'];", ",'preset','seed','syncCmp'];", 'PERSIST_KEYS syncCmp');

/* ---- 3 · the multi-line feature blocks (CSS + the compare/sync engine) --------------- */
const X = require('./_build102_extra.js').apply(h); h = X.h; n += X.n;

fs.writeFileSync(DST, h, 'utf8');
console.log('1.0.2 page written: replacements=' + n + ' bytes=' + Buffer.byteLength(h, 'utf8'));