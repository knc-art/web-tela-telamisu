/* _build102_extra.js - the 1.0.2-only page edits, applied by _build102.js as its last step.
   Kept in its own file because these blocks are multi-line text; every anchor here hard-fails
   unless it matches exactly once.
     - the compare CSS rides inline (no template literals in CSS, so a backtick string is safe)
     - the compare/sync JS rides in _cmp102_block.txt - plain text, no escaping, editable in
       any editor (the block contains template literals of its own)
   Usage (from _build102.js):  const X = require('./_build102_extra.js').apply(h); h = X.h; n += X.n;  */
'use strict';
const fs = require('fs'), path = require('path');

let h = '', n = 0;

function rep(old, txt, label) {
  const p = h.split(old);
  if (p.length - 1 !== 1) throw new Error('anchor "' + label + '" matched ' + (p.length - 1) + ', expected 1\n  ' + old.slice(0, 70));
  h = p.join(txt); n++;
}
function spl(from, to, txt, label) {   // replace the region between two unique anchors
  const a = h.indexOf(from);
  if (a < 0) throw new Error('start anchor missing: ' + label + '\n  ' + from.slice(0, 70));
  const c = h.indexOf(to, a);
  if (c < 0) throw new Error('end anchor missing: ' + label + '\n  ' + to.slice(0, 70));
  h = h.slice(0, a) + txt + h.slice(c); n++;
}

function apply(page) {
  h = page; n = 0;
  const block = fs.readFileSync(path.join(__dirname, '_cmp102_block.txt'), 'utf8');
  if (!block.includes('function cmpSyncInit(')) throw new Error('_cmp102_block.txt looks wrong');

  /* ---- the synced-compare styles, appended to the .cmp block -------------------------
     Header pill, shared transport bar, and the END treatment on the finished clip:
     amber tag in the corner plus a dimmed frame, so "this one ended, that one is still
     playing" reads at a glance without a word of UI. */
  rep('  .cmp .d{font:11.5px/1.45 var(--mono);color:var(--mut);margin-top:4px}',
`  .cmp .d{font:11.5px/1.45 var(--mono);color:var(--mut);margin-top:4px}
  /* 1.0.2 synced compare: header pill, shared transport bar, END tag on the finished clip */
  .cmphead{display:flex;align-items:center;gap:8px;margin-bottom:7px}
  .cmphead .ttl{font:700 11.5px/1 var(--mono);letter-spacing:.1em;color:var(--mut)}
  .syncpill{display:inline-flex;align-items:center;gap:7px;margin-left:auto;cursor:pointer;border:1px solid var(--line2);border-radius:999px;background:#131316;color:var(--mut);font:700 11.5px/1 var(--mono);letter-spacing:.06em;padding:6px 12px}
  .syncpill .dot{width:7px;height:7px;border-radius:50%;background:#4a4a55;flex:none}
  .syncpill.on{border-color:#2f5a4b;background:#0f1614;color:var(--mint)}
  .syncpill.on .dot{background:var(--mint)}
  .syncpill[disabled]{cursor:default;color:var(--dis-fg)}
  .syncpill:not([disabled]):hover{border-color:#3f7a63;color:var(--fg)}
  .cmpbar{display:flex;align-items:center;gap:10px;flex-wrap:wrap;margin-top:8px;padding:7px 10px;border:1px solid #2f5a4b;border-radius:9px;background:#0f1614}
  .cmpbar .pp{width:34px;height:34px;flex:none;display:flex;align-items:center;justify-content:center;border:1px solid #2f5a4b;border-radius:8px;background:#132019;color:var(--mint);font-size:13px;cursor:pointer;padding:0}
  .cmpbar .pp:hover{border-color:#3f7a63;background:#16281f}
  .cmpbar .pp.rst{width:30px;height:30px;font-size:15px}
  .cmpbar input[type=range]{flex:1 1 140px;min-width:120px;accent-color:var(--mint);cursor:pointer}
  .cmpbar .tm{font:11.5px/1 var(--mono);color:var(--fg);white-space:nowrap}
  .cmpbar .mst{font:11.5px/1 var(--mono);color:var(--mut);white-space:nowrap}
  .cmp .vidwrap{position:relative}
  .cmp .endtag{position:absolute;top:8px;right:8px;display:none;font:700 11.5px/1 var(--mono);letter-spacing:.1em;color:#0a0d10;background:var(--amber);border-radius:5px;padding:4px 7px}
  .cmp .vidwrap.done .endtag{display:block}
  .cmp .vidwrap.done video{filter:brightness(.7) saturate(.85)}
  .cmp .d .st{color:var(--fg)}`,
  'sync compare css');

  /* ---- the compare renderer + the sync engine ----------------------------------------
     renderCompare() grows the header pill and the transport bar, wraps each video in a
     .vidwrap that can carry the done/END state, and drops the native controls while sync
     is on. cmpSyncInit() wires the master/follower mirroring. The whole region between
     the two anchors is replaced, so the old two-independent-videos version is gone. */
  spl('function renderCompare(){', 'function openOut(it){', block, 'renderCompare + sync engine');

  return { h, n };
}

module.exports = { apply };