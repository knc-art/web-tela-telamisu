/* _build52_extra.js - the 1.52-only page edits, applied by _build52.js as its last step.
   Kept in its own file because these blocks are multi-line text; _build52.js stays the single
   place the page is generated from, and every anchor here hard-fails if it does not match once.
   Usage (from _build52.js):  const X=require('./_build52_extra.js').apply(h); h=X.h; n+=X.n;  */
'use strict';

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

  /* ---- 11 · the sampling rows line up (UI issue 4) ---------------------------------
     Measured live on :8795 before touching anything: in the SAMPLING block the first column of
     a grid row sat 8 px above its neighbours (sampler y=1793 vs cfg y=1801; in image mode steps
     y=1648 vs seed y=1656), and the live value chip rode a few px above its own label.
     Two separate CSS causes:
       .fld{margin-top:8px} with only .fld:first-child{margin-top:0} - that reset exempts the
         first field of a stacked column, not the first cell of a grid row, so every other cell
         in .grid2/.grid3 kept its 8 px while the grid's own row gap already spaced them;
       .fld label .v was declared at line-height:1 while the label text inherits ~1.35, so the
         chip's text box began higher than the words beside it.
     A bare <select> also measured 33 px against a number input's 32 px in the same row. */
  rep('.fld{display:flex;flex-direction:column;gap:4px;margin-top:8px}',
      `.fld{display:flex;flex-direction:column;gap:4px;margin-top:8px}
/* 1.52 row alignment: inside a grid the row gap does the spacing, so a per-cell margin only
   pushes the cells that are not :first-child down and the columns of one row hang at different
   heights. Stacked columns (outside a grid) keep the 8 px separator they were designed with. */
.grid2>.fld,.grid3>.fld,.grid4>.fld{margin-top:0}
/* the live value chip drew on a 1px line box, so "8" floated above the label it belongs to */
.fld label{align-items:baseline}
.fld label .v{line-height:inherit}
/* a select and a number input on the same row now measure the same height */
.fld input:not([type=range]),.fld select{box-sizing:border-box;min-height:34px;line-height:1.35}`,
      'sampling row alignment');

  /* ---- 12 · the UPSCALE studio is removed (UI issue 2) -----------------------------
     "upscale mode does not work, keep failing" - so the mode goes instead of being polished.
     The tab was its only door in; every studio pane is .up-only, which is display:none unless
     <body> carries .studio. With the tab gone, enterStudio() refusing, upResume() neutered, the
     saved-state flag forced off and a CSS override behind all of it, no path reaches the studio.
     Deliberately untouched: the sidecar's /upscale/* routes (a script can still call them), the
     per-job "Upscale x2" checkbox in Output spec (that is a real tela CLI flag on a real
     render - a different feature), and every generate control. */

  /* the tab button - the only way in */
  spl("  const readyUp = UP_ENG.filter(e=>e.ready).length;",
      "  $$('#tabs .tab').forEach",
      `  /* 1.52: no UPSCALE tab. Its passes kept failing on this box, and a tab that fails while
     holding the GPU is worse than no tab at all. The generate modes render exactly as before. */
  $('#tabs').innerHTML = modeHtml;
`,
      'renderTabs upscale tab');

  /* enter / leave stay defined (saved state and the load path still call them) but cannot open */
  spl("function enterStudio(){",
      "function upResume(){",
      `/* ---- 1.52: the Upscale studio was removed because its passes kept failing. These two
        stay defined because older saved state and the load-time resume still call them, and
        refusing here means nothing can put the page into studio mode: without body.studio the
        .up-only panes stay hidden. ---- */
function enterStudio(){
  logLine('upscl    the Upscale studio was removed in 1.52 · pick a model under ImageGen, or run the tela upscale CLI by hand');
  return false;
}
function exitStudio(){
  S.studio=false; document.body.classList.remove('studio');
}
`,
      'enter/exit studio');

  /* an old server-side pass must not set S.upBusy - that flag blocked Generate for a mode the
     page can no longer show - and must not start its 1 s poll loop */
  spl("function upResume(){",
      "function upPersist(){",
      `function upResume(){
  /* 1.52: removed with the studio. Nothing to resume into, and nothing may set S.upBusy. */
}
`,
      'upResume');

  /* state saved by an older build must not reopen the studio */
  rep("S.studio=(o.studio===true);",
      "S.studio=false;   // 1.52: the studio was removed; an older saved state cannot reopen it",
      'restore studio flag');

  /* belt and braces: whatever the body class says, the studio panes never paint */
  rep("body.studio .up-only.flex{display:flex!important}",
      `body.studio .up-only.flex{display:flex!important}
/* 1.52: the Upscale studio was removed - these two win over the rules above (same specificity,
   later in the sheet), so even a stale body.studio cannot reveal its panes. */
body.studio .up-only{display:none!important}
body.studio .up-only.flex{display:none!important}`,
      'up-only stays hidden');

  /* the load-time branch that advertised the UPSCALE tab */
  spl("  if(is && is.ok && is.state==='running' && is.kind==='upscale-studio'){",
      "  } else if(is && is.ok && is.state==='running'){",
      `  if(is && is.ok && is.state==='running' && is.kind==='upscale-studio'){
    /* 1.52: the studio was removed, so a pass left running on the sidecar is not tracked. */
`,
      'load-time studio resume');

  /* the header build line claimed the studio was part of this build */
  rep("Teramisu 1.5 · FL2VA first frame + Upscale studio",
      "Teramisu 1.52 · ImageGen model picker · Upscale studio removed",
      'hub build line');

  /* ---- 13 · a cold ComfyUI says what it is doing (issue 1, page side) ---------------
     The hub now accepts a comfy render while ComfyUI is still importing python and its node
     registry, and /image/status carries a 'stage' for that wait. The old progress line said
     'cli render' whatever happened, so a 40 s cold start looked exactly like a hang. */
  rep("async function pollImg(){",
      `let imgCold=false;   // 1.52: logs the cold/warm transition once, not on every 1.5 s poll
async function pollImg(){`,
      'pollImg cold flag');

  spl("  if(s.state==='running') $('#progL').textContent='cli render'",
      "\n  else if(s.state==='done') finishImage(s);",
      `  if(s.state==='running'){
    const eng=(s.backend==='comfy')?'comfy render':'cli render';
    const st=String(s.stage||'');
    const cold=/waiting|starting|submitting/i.test(st);
    if(cold!==imgCold){
      imgCold=cold;
      logLine('job      '+(cold?('ComfyUI engine is cold · '+st):'engine answered · prompt submitted'));
    }
    $('#progL').textContent=eng+(cold?(' · '+st)
      :(s.engine_up?'':' · serve stopped · restarts after'));
  }`,
      'pollImg stage line');

  /* ---- 14 · Free GPU, the control the engine story was missing -------------------------
     "Engine do not start" had two halves: ComfyUI waiting on its node registry, and ComfyUI
     keeping the card afterwards so tela serve could not start. The hub now also has a door for a
     human: POST /gpu/free stops serve AND ComfyUI - including a ComfyUI launched by hand, because
     pressing the button IS that request - waits for the driver to hand the card back and answers
     with the numbers. It refuses (409) while a still render is in flight instead of destroying it.
     The readout had to move too: the GPU meter's only source was serve's own /health, so the moment
     serve was down the header showed "—" - exactly when the number matters most. /healthz now
     carries nvidia-smi numbers (cached, and probed only while serve is down) and the meter falls
     back to them, so "free 14.2 of 31.8 GB" is true whether or not the engine is up. */
   rep('.ghost{background:#131316;border:1px solid var(--line2);border-radius:7px;padding:6px 11px;font-size:12px;color:var(--mut);cursor:pointer}',
       `.ghost{background:#131316;border:1px solid var(--line2);border-radius:7px;padding:6px 11px;font-size:12px;color:var(--mut);cursor:pointer}
/* 1.52: Free GPU is the destructive one of the header buttons, so it reads as a warning action
   rather than another quiet ghost button, and goes grey when the sidecar is not answering. */
#gpuBtn{color:var(--amber)}
#gpuBtn[disabled]{color:var(--dim)}
#gpuBtn.armed{background:var(--amber);border-color:var(--amber);color:#17171b}`,
       'free-gpu button style');

   rep(`        <button class="ghost" id="freeBtn" disabled>Free VRAM</button>`,
       `        <button class="ghost" id="freeBtn" disabled>Free VRAM</button>
        <!-- 1.52: Free VRAM only asks the engine to unload weights and keeps serve up. Free GPU is
             the whole card: serve and ComfyUI both stop, so the next Start engine gets a clean GPU. -->
        <button class="ghost" id="gpuBtn" disabled title="Stop tela serve and ComfyUI so the whole card is free again. A render in flight is refused, not cancelled.">Free GPU</button>`,
       'free-gpu header button');

   /* the meter falls back to the hub's own probe while serve is down */
   rep(`  } else g=mk('gpu','GPU VRAM','—','no /health from :8765',0,'');`,
       `  } else if(HUBZ&&HUBZ.gpu_total_mb){
    /* serve is down, so its /health is gone: the hub's nvidia-smi reading stands in. This is the
       number that makes Free GPU and the "out of memory" preflight failure legible. */
    const tot=HUBZ.gpu_total_mb/1024, free=(HUBZ.gpu_free_mb||0)/1024, used=tot-free;
    g=mk('gpu','GPU VRAM', used.toFixed(1)+' / '+tot.toFixed(1)+' GB',
      'free '+free.toFixed(1)+' GB · read by the hub (serve is down)', 100*used/tot, used/tot>0.9?'bad':(used/tot>0.75?'warn':''));
  } else g=mk('gpu','GPU VRAM','—','no /health from :8765 and no nvidia-smi on the hub',0,'');`,
       'meter falls back to hub probe');

   rep(`  $('#freeBtn').disabled=!ENG_UP;`,
       `  $('#freeBtn').disabled=!ENG_UP;
  $('#gpuBtn').disabled=HUB_DOWN;   // 1.52: the hub owns /gpu/free, so it lives as long as the hub does`,
       'free-gpu enable rule');

   rep(`  $('#freeBtn').addEventListener('click',async()=>{`,
       `  /* 1.52: Free GPU. It stops the engine you are about to use, so the log says
          exactly what went and how much of the card came back, read from the hub response rather
          than the engine (which by then is deliberately not running). Two presses, like Stop
          render: this page has no native dialogs and a modal dialog would also freeze the
          automation that proves the button works. */
  $('#gpuBtn').addEventListener('click',async()=>{
    const gb=$('#gpuBtn');
    /* armed state lives on the button, not in a module variable: this wiring block runs once, but a
       flag on the element cannot outlive the thing it describes. Same 15 s window idea as Stop render. */
    if(!(gb._armTs && Date.now()-gb._armTs<15000)){
      gb._armTs=Date.now(); gb.classList.add('armed'); gb.textContent='Press again to free';
      logLine('<span class="warn">gpu      </span>armed: this stops <b>tela serve</b> AND <b>ComfyUI</b>, including a ComfyUI you launched yourself. Press <b>Free GPU</b> again within 15 s to hand the whole card back. A render in flight is refused, never cancelled behind your back.');
      setTimeout(()=>{ if(gb._armTs && Date.now()-gb._armTs>=15000){ gb._armTs=0; gb.classList.remove('armed'); gb.textContent='Free GPU'; } },15200);
      return;
    }
    gb._armTs=0; gb.classList.remove('armed'); gb.disabled=true; gb.textContent='Freeing…';
    try{
      const r=await fetch(HUB+'/gpu/free',{method:'POST'});
      const j=await r.json().catch(()=>null);
      const em=j&&j.error?(j.error.message||JSON.stringify(j.error)):'';
      if(!r.ok||!j||!j.ok){
        logLine('<span class="bad">gpu      </span>HTTP '+r.status+(em?(' · '+escapeHtml(em)):''));
      }else{
        const free=(j.vram_free_mb!=null?((j.vram_free_mb/1024).toFixed(1)+' GB'):'—');
        const tot =(j.vram_total_mb!=null?((j.vram_total_mb/1024).toFixed(1)+' GB'):'—');
        const got =(j.freed_mb!=null?(' · freed '+(Math.max(0,j.freed_mb)/1024).toFixed(1)+' GB'):'');
        logLine('gpu      card free now '+free+' of '+tot+got
          +(j.serve_stopped?(' · serve stopped ('+j.serve_stopped+' process'+(j.serve_stopped>1?'es':'')+')'):'')
          +((j.comfy_killed&&j.comfy_killed.length)?(' · ComfyUI killed pid '+j.comfy_killed.join(', ')):' · ComfyUI was not running'));
        logLine('<span class="dim">gpu      '+(j.note||'driver settled')+' · press Start engine when you want the video stack back</span>');
      }
    }catch(e){ logLine('<span class="bad">gpu      POST /gpu/free failed: '+escapeHtml(e.message)+'</span>'); }
    gb.textContent='Free GPU';
    await refreshStatus(); await refreshModels();
    gb.disabled=HUB_DOWN;
  });
  $('#freeBtn').addEventListener('click',async()=>{`,
       'free-gpu click handler');

   rep(`    ['Free VRAM','POST /free (engine)','r','engine control'],`,
       `    ['Free VRAM','POST /free (engine)','r','engine control'],
    ['Free GPU','POST /gpu/free (hub) · stops serve + ComfyUI, reports the card back','r','engine control'],`,
       'free-gpu row in the flag audit');

  /* ---- 15 · a spinner, so a wait is not mistaken for a hang ----------------------------
     Every real wait in this app either has no progress bar at all (serve loading ~28 GB of weights,
     a cold ComfyUI importing python, the hub queue between the two) or its bar sits far away under
     the viewer. Measured: an engine start is 60-120 s and an async cold ComfyUI render answers
     /image/status with a stage for ~15 s before any percent exists. One class drives it: setBusyUI()
     and the status refresh toggle body.busy, CSS decides where the rings show - the progress line
     and the offline banner, the two places a person looks when nothing is moving.
     reduced-motion keeps the ring and stops the rotation rather than hiding the signal. */
   rep(`.pbar{height:6px;border-radius:3px;background:#232329;margin-top:8px;overflow:hidden}`,
       `.spin{width:11px;height:11px;box-sizing:border-box;border-radius:50%;display:inline-block;
  border:2px solid rgba(242,241,239,.18);border-top-color:var(--mint);vertical-align:-1px;
  margin-right:6px;animation:spinring .8s linear infinite}
@keyframes spinring{to{transform:rotate(360deg)}}
/* hidden unless the app is actually waiting on something (body.busy) - a spinner that never stops
   is decoration, and this one has to mean "work is happening, keep waiting" */
#progSpin,#sbSpin{display:none}
body.busy #progSpin,body.busy #sbSpin{display:inline-block}
@media (prefers-reduced-motion:reduce){
  .spin{animation:none;border-top-color:var(--mint);border-right-color:var(--mint)}
}
.pbar{height:6px;border-radius:3px;background:#232329;margin-top:8px;overflow:hidden}`,
       'spinner css');

   rep(`        <div class="ptxt gen-only"><span id="progL">idle</span><span id="progR">—</span></div>`,
       `        <div class="ptxt gen-only"><i class="spin" id="progSpin" aria-hidden="true"></i><span id="progL">idle</span><span id="progR">—</span></div>`,
       'spinner in the progress line');

   rep(`      <span class="bi" id="sbTag">offline</span><span id="sbText">checking engine :8765 …</span>`,
       `      <span class="bi" id="sbTag">offline</span><i class="spin" id="sbSpin" aria-hidden="true"></i><span id="sbText">checking engine :8765 …</span>`,
       'spinner in the status banner');

   rep(`function setBusyUI(){`,
       `/* 1.52: one place decides whether the app is waiting on something. booting covers the first
          status/models round trip; engStarting covers Start engine → GET /livez answering, which is
          60-120 s of nothing moving on screen. Everything else already funnels through setBusyUI. */
let booting=true, engStarting=false;
function busySpin(){
  let on=false;
  try{ on=!!(booting||engStarting||S.busy||S.imgBusy||S.upBusy||QRUN.active); }catch(e){ on=booting; }
  document.body.classList.toggle('busy',on);
}
/* a spinner that cannot stop is a lie: if the first round trip never lands (sidecar dead), stop
   the wait flag by itself rather than spinning forever */
setTimeout(()=>{ if(booting){ booting=false; busySpin(); } },20000);
function setBusyUI(){`,
       'busySpin definition');

   rep(`  upBtns();       // v1.1: Run Upscale greys out while a generate job holds the box, and vice versa`,
       `  upBtns();       // v1.1: Run Upscale greys out while a generate job holds the box, and vice versa
  busySpin();       // 1.52: the ring follows every busy flag`,
       'setBusyUI drives the spinner');

   rep(`  ENG_UP=!!(LIVEZ&&LIVEZ.alive)||!!(HEALTH&&HEALTH.ok);`,
       `  ENG_UP=!!(LIVEZ&&LIVEZ.alive)||!!(HEALTH&&HEALTH.ok);
  if(ENG_UP&&engStarting){ engStarting=false; logLine('start    serve answered · the ring stops when it is truly up'); }
  booting=false;   // 1.52: the first status round trip is the end of the page's own load wait
  busySpin();`,
       'refreshStatus clears the start flag');

   rep(`async function startEngine(){
  const d=await jget(HUB+'/start?profile='+S.profile);`,
       `async function startEngine(){
  engStarting=true; busySpin();   // 1.52: loading weights moves nothing on screen for a minute or two
  const d=await jget(HUB+'/start?profile='+S.profile);`,
       'startEngine sets the start flag');

   rep(`  setTimeout(async()=>{ await refreshStatus(); await refreshModels(); await refreshDoctor(); },2500);
}`,
       `  setTimeout(async()=>{ await refreshStatus(); await refreshModels(); await refreshDoctor(); },2500);
  // a refused or failed start never leaves the page spinning forever
  setTimeout(()=>{ if(engStarting){ engStarting=false; busySpin(); logLine('<span class="warn">start</span>  still no GET /livez after 120 s · check the engine log'); } },120000);
}`,
       'startEngine failsafe');

  return { h: h, n: n };
}

module.exports = { apply };
