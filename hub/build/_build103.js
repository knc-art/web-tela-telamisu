/* Builds ..\telamisu.html (the page the sidecar serves) from the clean shipped source
   src\telamisu-1.0.2.html. Telamisu 1.0.3 is three changes to the media viewing:
     - the main player no longer autoplays a video you pick: a clip selected in History
       (or walked to with PageUp/PageDown) loads paused on its first frame, and only a
       NEWLY GENERATED video plays once - right after its job finishes - then stops
     - aspect ratio: every media surface letterboxes instead of stretching (object-fit:
       contain on the player frame, the player image and the compare clips, in the
       column and in full screen alike)
     - the Compare panel gets its own FULL SCREEN button: both clips go fullscreen,
       letterboxed to fit, transport and sync state intact
   The page is never edited directly: single-line replacements live here, multi-line
   blocks in _build103_extra.js. Any missing anchor is a hard failure. Run: node _build103.js */
const fs = require('fs'), path = require('path');
const SRC = path.join(__dirname, 'src', 'telamisu-1.0.2.html');
const DST = path.join(__dirname, '..', 'telamisu.html');
let h = fs.readFileSync(SRC, 'utf8');
if (/\r/.test(h)) throw new Error('the 1.0.2 source is not LF-only - re-check before building');
let n = 0;
function rep(old, txt, label) {
  const p = h.split(old);
  if (p.length - 1 !== 1) throw new Error('anchor "' + label + '" matched ' + (p.length - 1) + ', expected 1\n  ' + old.slice(0, 90));
  h = p.join(txt); n++;
}
function has(s, label) { if (!h.includes(s)) throw new Error('expected content missing: ' + label); }

/* ---- 1 · version identity 1.0.2 -> 1.0.3 (title, header pill, footer build line) ---- */
rep('<title>Telamisu v1.0.2</title>', '<title>Telamisu v1.0.3</title>', 'title');
rep('by KNC Studio</span> v1.0.2</span>', 'by KNC Studio</span> v1.0.3</span>', 'version pill');
rep('Telamisu 1.0.2 \u00b7 local engine console', 'Telamisu 1.0.3 \u00b7 local engine console', 'footer build line');

/* ---- 2 · the player frame letterboxes instead of stretching --------------------------
   width:100% + max-height clamps the BOX, and a clamped box stretches its content
   unless told otherwise: object-fit:contain keeps the media's own ratio and letterboxes
   the rest. The image gets the same box the video already had (max-height 420 px) so
   both media sit in one stage. */
rep('<video id="frame" controls playsinline style="display:block;width:100%;height:auto;background:#080a0c;max-height:420px"></video>',
    '<video id="frame" controls playsinline style="display:block;width:100%;height:auto;max-height:420px;background:#080a0c;object-fit:contain"></video>',
    'player video letterbox');
rep('<img id="frameImg" alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" style="display:none;width:100%;height:auto;background:#080a0c">',
    '<img id="frameImg" alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" style="display:none;width:100%;height:auto;max-height:420px;background:#080a0c;object-fit:contain">',
    'player image letterbox');

/* ---- 3 · the same in full screen: the :fullscreen rules clamped width, so a tall
   media used to stretch across the whole screen; contain letterboxes it instead ---- */
rep(`  .player:fullscreen{background:#080a0c;padding:12px;max-height:100vh;overflow:auto}
  .player:fullscreen video,.player:fullscreen img{width:100%!important;height:auto;max-height:calc(100vh - 24px)!important}`,
`  .player:-webkit-full-screen video,.player:-webkit-full-screen img{width:100%!important;height:auto;max-height:calc(100vh - 24px)!important;object-fit:contain}
  .player:fullscreen{background:#080a0c;padding:12px;max-height:100vh;overflow:auto}
  .player:fullscreen video,.player:fullscreen img{width:100%!important;height:auto;max-height:calc(100vh - 24px)!important;object-fit:contain}`,
    'player fullscreen letterbox');

/* ---- 4 · autoplay is earned, not assumed --------------------------------------------
   openInPlayer() takes an `auto` flag: only the three generation-finish paths pass it
   (see _build103_extra.js), so a picked clip loads paused and a fresh render plays
   exactly once - loop is pinned off so the native control cannot resurrect it. */
rep('function openOut(it){', 'function openOut(it,auto){', 'openOut signature');
rep("  openInPlayer(it.url, it.kind==='image'?'image':'video', it.name);",
    "  openInPlayer(it.url, it.kind==='image'?'image':'video', it.name, auto);",
    'openOut passes auto');
rep('function openInPlayer(url, kind, label){', 'function openInPlayer(url, kind, label, auto){', 'openInPlayer signature');
rep("v.style.display='block'; v.src=url; const pr=v.play(); if(pr&&pr.catch) pr.catch(()=>{}); }",
    "v.style.display='block'; v.src=url; v.loop=false; if(auto){ const pr=v.play(); if(pr&&pr.catch) pr.catch(()=>{}); } }",
    'play once when earned');

/* ---- 5 · the compare clips letterbox too (the style the sync engine paints) --------- */
rep('style="width:100%;border-radius:6px;display:block;background:#0a0d10"',
    'style="width:100%;height:auto;object-fit:contain;border-radius:6px;display:block;background:#0a0d10"',
    'compare clip letterbox');

/* ---- 6 · the multi-line blocks (fullscreen CSS + compare wiring) --------------------- */
const X = require('./_build103_extra.js').apply(h); h = X.h; n += X.n;

fs.writeFileSync(DST, h, 'utf8');
console.log('1.0.3 page written: replacements=' + n + ' bytes=' + Buffer.byteLength(h, 'utf8'));