/* _build103_extra.js - the 1.0.3-only page edits, applied by _build103.js as its last step.
   Kept in its own file because these blocks are multi-line text; every anchor here hard-fails
   unless it matches exactly once.
     - the three generation-finish paths start passing the autoplay flag
     - the compare panel grows its FULL SCREEN button + the toggle that letterboxes both clips
     - the compare-fullscreen styles, appended to the 1.0.2 sync CSS block
   Usage (from _build103.js):  const X = require('./_build103_extra.js').apply(h); h = X.h; n += X.n;  */
'use strict';

let h = '', n = 0;

function rep(old, txt, label) {
  const p = h.split(old);
  if (p.length - 1 !== 1) throw new Error('anchor "' + label + '" matched ' + (p.length - 1) + ', expected 1\n  ' + old.slice(0, 70));
  h = p.join(txt); n++;
}

function apply(page) {
  h = page; n = 0;

  /* ---- 1 · a NEWLY GENERATED video is the one thing allowed to play -------------------
     settleJob (video/still job done), finishUpscale (the ×2 pass) and upDone (the upscale
     studio's result) each open the finished file: those three pass auto=true. Every other
     openOut/openInPlayer call - history card click, PageUp/PageDown, reveal, "Show in
     player" - keeps the old signature and loads paused. */
  rep(`  if(mine){ openOut(mine); S.sel=[mine.key]; }
  else openInPlayer(ENGINE+'/v1/videos/'+jobId+'/content', ext==='.png'?'image':'video', 'job '+jobId);`,
`  if(mine){ openOut(mine,true); S.sel=[mine.key]; }
  else openInPlayer(ENGINE+'/v1/videos/'+jobId+'/content', ext==='.png'?'image':'video', 'job '+jobId, true);`,
      'settleJob autoplays the new render');

  rep(`  if(mine){ openOut(mine); S.sel=[mine.key]; }
  else openInPlayer(HUB+'/outputs/file?name='+encodeURIComponent(String(s.name)),'video',String(s.name));`,
`  if(mine){ openOut(mine,true); S.sel=[mine.key]; }
  else openInPlayer(HUB+'/outputs/file?name='+encodeURIComponent(String(s.name)),'video',String(s.name),true);`,
      'finishUpscale autoplays the new render');

  rep(`  if(mine){ openOut(mine); S.sel=[mine.key]; }
  else openInPlayer(HUB+'/outputs/file?name='+encodeURIComponent(String(s.name)),(S.upJob&&S.upJob.kind==='image')?'image':'video',String(s.name));`,
`  if(mine){ openOut(mine,true); S.sel=[mine.key]; }
  else openInPlayer(HUB+'/outputs/file?name='+encodeURIComponent(String(s.name)),(S.upJob&&S.upJob.kind==='image')?'image':'video',String(s.name),true);`,
      'upDone autoplays the new render');

  /* ---- 2 · the compare panel's own full screen ----------------------------------------
     A second pill beside SYNC. It fullscreen-requests the #cmp panel itself, so the
     transport bar, the sync pill and the captions come along, and the clips letterbox
     to the screen (the .cmp.on:fullscreen rules below). Render replaces innerHTML only,
     so the fullscreen element survives a re-render. */
  rep(`    \`<div class="cmphead"><span class="ttl">COMPARE</span>\`+`,
`    \`<div class="cmphead"><span class="ttl">COMPARE</span>\`+
    \`<button class="syncpill" id="cmpFs" title="Full screen - both clips letterboxed to fit">FULL SCREEN</button>\`+`,
      'cmpFs button in the panel header');

  rep(`  const pill=$('#cmpSync');
  if(pill && !pill.disabled) pill.addEventListener('click',()=>{ S.syncCmp=!(S.syncCmp!==false); renderCompare(); saveState(); });`,
`  const pill=$('#cmpSync');
  if(pill && !pill.disabled) pill.addEventListener('click',()=>{ S.syncCmp=!(S.syncCmp!==false); renderCompare(); saveState(); });
  const fsb=$('#cmpFs'); if(fsb) fsb.addEventListener('click',cmpFsToggle);`,
      'cmpFs wired');

  rep(`    seek.addEventListener('pointerdown',()=>{ CMP_DRAG=true; });
    seek.addEventListener('pointerup',()=>{ CMP_DRAG=false; });
  }
}`,
`    seek.addEventListener('pointerdown',()=>{ CMP_DRAG=true; });
    seek.addEventListener('pointerup',()=>{ CMP_DRAG=false; });
  }
}

/* ---- 1.0.3 · the compare panel goes full screen as one piece: header, clips, bar ----
   Same contract as the player's fsToggle, aimed at #cmp. The pill lights mint while the
   panel is the fullscreen element; Escape exits like anywhere else. */
function cmpFsToggle(){
  const c=$('#cmp'); if(!c||!c.classList.contains('on')) return;
  if(document.fullscreenElement||document.webkitFullscreenElement){
    const x=document.exitFullscreen||document.webkitExitFullscreen; if(x) x.call(document);
  } else {
    const r=c.requestFullscreen||c.webkitRequestFullscreen;
    if(!r){ logLine('compare  full screen is not available in this browser'); return; }
    const pr=r.call(c); if(pr&&pr.catch) pr.catch(()=>logLine('compare  full screen was blocked by the browser'));
  }
}
document.addEventListener('fullscreenchange',()=>{
  const b=$('#cmpFs'); if(b) b.classList.toggle('on',!!document.fullscreenElement&&document.fullscreenElement.id==='cmp');
});`,
      'cmpFsToggle + fullscreen listener');

  /* ---- 3 · the compare-fullscreen styles, appended to the 1.0.2 sync CSS block -------
     Black stage, clips letterboxed under the header and captions: width is clamped to
     the column and height to the screen minus the header/caption strip, and object-fit
     keeps each clip's own ratio inside that box. */
  rep(`  .cmp .d .st{color:var(--fg)}`,
`  .cmp .d .st{color:var(--fg)}
  /* 1.0.3 compare full screen: the panel is the fullscreen element, clips letterbox */
  .cmp.on:fullscreen{background:#080a0c;border:none;border-radius:0;padding:16px 18px;overflow:auto;display:flex;flex-direction:column;justify-content:center}
  .cmp.on:fullscreen .cmphead{margin-bottom:2px}
  .cmp.on:fullscreen .grid2{gap:14px}
  .cmp.on:fullscreen video,.cmp.on:fullscreen img{width:100%!important;height:auto!important;max-height:calc(100vh - 150px)!important;object-fit:contain!important;background:#080a0c}
  .cmp.on:fullscreen .d{color:#9a9aa4}`,
      'compare fullscreen css');

  return { h, n };
}

module.exports = { apply };