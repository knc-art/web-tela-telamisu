/* Rebuilds hub-1.52\tela-hub-1.52.html from the CLEAN hub-1.51 page.
   Reason: the previous 1.52 page was written by a PowerShell round-trip that double-encoded
   UTF-8, leaving 298 U+FFFD replacement characters in the CSS. Node reads/writes UTF-8
   correctly, so the 1.52 page is generated from the clean 1.51 bytes + explicit edits.
   Run: node _build52.js        (any missing anchor is a hard failure, never a silent skip) */
const fs=require('fs'), path=require('path');
const SRC=path.join(__dirname,'..','hub-1.51','tela-hub-1.51.html');
const DST=path.join(__dirname,'..','hub-1.52','tela-hub-1.52.html');
let h=fs.readFileSync(SRC,'utf8');
const ARROW='\u2192', MID='\u00b7';
let n=0;
function rep(old,txt,label,count){
  const parts=h.split(old);
  const want=count===undefined?1:count;
  if(parts.length-1!==want) throw new Error('anchor "'+label+'" matched '+(parts.length-1)+', expected '+want+'\n  '+old.slice(0,90));
  h=parts.join(txt); n++;
}
function has(s,label){ if(!h.includes(s)) throw new Error('expected content missing: '+label); }

/* ---- 1 · identity: version + port ---------------------------------------------- */
rep('<title>Teramisu v1.51</title>','<title>Teramisu v1.52</title>','title');
rep('</span> v1.51</span>','</span> v1.52</span>','brand version');
h=h.split('8794').join('8795'); n++;
if(/8794/.test(h)) throw new Error('a :8794 reference survived the port bump');
has("const HUB    = 'http://127.0.0.1:8795'",'HUB const on 8795');

/* ---- 2 · item 3: every mode tab carries the same green outline ------------------ */
/* .tab.up already paints #2f5a4b at rest; .tab only went green when .on. Giving every tab the
   resting green outline is what the request asks for; hover/on stay distinct so selection is
   still readable (on keeps its inset glow, hover keeps its brighter edge). */
rep('.tab{display:flex;flex-direction:column;gap:3px;border:1px solid var(--line2);background:#131316;',
    '.tab{display:flex;flex-direction:column;gap:3px;border:1px solid #2f5a4b;background:#131316;',
    'tab resting border');
rep('.tab:hover:not(.dis){border-color:#5c5a66;background:#1b1a14}',
    '.tab:hover:not(.dis){border-color:#3f7a63;background:#16211d}','tab hover border');

/* ---- 3 · item 2: the mode is called ImageGen, and the model picker sits with it --- */
rep("tab:'H3-Image', sub:'text "+ARROW+" single still'",
    "tab:'ImageGen', sub:'text "+ARROW+" single still, pick a model'",'ImageGen tab label');

/* picker row, rendered under the tab grid so it reads as part of the mode selector */
rep('<div class="tabs" id="tabs"></div>',
    '<div class="tabs" id="tabs"></div>\n      <div class="imgpick" id="imgPickRow" hidden>\n        <label for="imgModelSel" class="pk">ImageGen model</label>\n        <select id="imgModelSel" class="imgsel" title="Which still-image engine renders this prompt"></select>\n        <span class="pknote" id="imgModelNote">checking '+MID+'</span>\n      </div>','picker markup anchor');

rep('.tabs .tab.up{grid-column:1/-1}',
    '.tabs .tab.up{grid-column:1/-1}\n'+
    '/* 1.52: the ImageGen model picker rides with the mode selector, not in the settings column */\n'+
    '.imgpick{display:flex;align-items:center;gap:9px;flex-wrap:wrap;margin-top:8px;padding:8px 10px;border:1px solid #2f5a4b;border-radius:10px;background:#0f1614}\n'+
    '.imgpick[hidden]{display:none}\n'+
    '.imgpick .pk{font:700 12px/1.2 var(--mono);color:var(--mint)}\n'+
    '.imgpick select.imgsel{background:#131316;color:var(--fg);border:1px solid var(--line2);border-radius:7px;padding:6px 9px;font-size:12.5px;min-width:216px;cursor:pointer}\n'+
    '.imgpick .pknote{font-size:11.5px;color:var(--mut);flex:1 1 190px;min-width:0}','picker css anchor');

/* ---- 4 · item 5: default output name carries the model actually used ------------- */
rep("return (isImgMode()?'h3img_h3image_':'h3vid_'+S.mode+'_')+W+'x'+H+'_'+(S.sampler||(isImgMode()?'res_multistep':'lcm'))+'_'+resolvedSeed();",
    "return (isImgMode()?'img_'+imgCur().id+'_':'h3vid_'+S.mode+'_')+W+'x'+H+'_'+(S.sampler||(isImgMode()?'euler':'lcm'))+'_'+resolvedSeed();",
    'defaultBase image prefix');

/* ---- 5 · the model table the picker renders -------------------------------------- */
/* Fallback list mirrors the server's /imagemodels so the page still works with the sidecar down.
   params is the honest capability set: what this model accepts, and nothing else. */
rep("const PERSIST_KEYS=['mode'",
    "/* ---- 1.52: ImageGen models. One entry per still-image engine; params drive the UI. ---- */\n"+
    /* Phase B: params is the whole visibility contract. tier/adv say whether the engine CLI's
       quantization and advanced folds mean anything for this backend - a comfy graph cannot
       receive them, so every comfy row says false and the page hides them instead of lying. */
    "let IMG_MODELS=[\n"+
    "  {id:'qwen21_turbo',label:'Qwen Image 2.1 Turbo',backend:'comfy',steps:8,cfg:1.0,sampler:'euler',default:true,ready:true,note:'verified on this GPU: ~3.7s warm, ~17s cold',params:{steps:'ladder',cfg:false,sampler:false,upscale:false,tier:false,adv:false}},\n"+
    "  {id:'zimage_turbo_fp8',label:'Z-Image Turbo (fp8)',backend:'comfy',steps:8,cfg:1.0,sampler:'dpmpp_2m_sde',default:false,ready:true,note:'verified on this GPU: 8 steps, ~29s cold',params:{steps:'ladder',cfg:false,sampler:false,upscale:false,tier:false,adv:false}},\n"+
        /* flux2_klein_q4 left the list after the user's own test round: the graph submits and a PNG
       lands, but the images come out wrong, so neither the hub nor this fallback offers it. */
    "  {id:'h3image',label:'H3-Image',backend:'tela',steps:25,cfg:4.5,sampler:'res_multistep',default:false,ready:true,note:'tela CLI: serve stops and restarts (~18s each way)',params:{steps:'free',cfg:true,sampler:true,upscale:true,tier:true,adv:true}}\n"+
    "];\n"+
    "function imgCur(){ return IMG_MODELS.find(m=>m.id===S.imgModel)||IMG_MODELS.find(m=>m.default)||IMG_MODELS[0]; }\n"+
    "function imgIsComfy(){ const m=imgCur(); return m.backend==='comfy'; }\n"+
    /* Phase B helpers: imgAccepts() answers the per-field when: clauses - outside the stills mode
       every control is a real engine flag again, and inside it the selected model's params rule. */
    "function imgAccepts(k){ if(!isImgMode()) return true; const p=imgCur().params||{}; return (k in p)?!!p[k]:true; }\n"+
    "function applyCtlVis(){\n"+
    "  const img=isImgMode(); const p=imgCur().params||{};\n"+
    "  const t=document.getElementById('advTier'), a=document.getElementById('advCtl');\n"+
    "  if(t) t.hidden=(img&&p.tier===false);    // a comfy graph never sees --quant / crf: nothing to tune\n"+
    "  if(a) a.hidden=(img&&p.adv===false);     // windowing / inpaint / LoRA are engine-CLI flags too\n"+
    "  const seg=document.getElementById('schedSeg');\n"+
    "  if(seg) seg.style.display=(img&&p.steps!=='free')?'none':'';   // a sigma-ladder model has no CLI knots\n"+
    "}\n"+
    "function applyImgModel(id){ const m=IMG_MODELS.find(x=>x.id===id); if(!m) return; S.imgModel=m.id; S.steps=m.steps; S.cfg=m.cfg; S.sampler=m.sampler; }\n"+
    "let IMG_LOADED=false;\n"+
    "async function loadImgModels(){\n"+
    "  try{\n"+
    "    const r=await fetch(HUB+'/imagemodels',{cache:'no-store'}); if(!r.ok) throw new Error('HTTP '+r.status);\n"+
    "    const j=await r.json(); if(!j||!Array.isArray(j.models)||!j.models.length) throw new Error('empty model list');\n"+
    "    /* server params win over the built-in list: the hub is what knows its own graphs */\n"+
    "    IMG_MODELS=j.models.map(m=>Object.assign({},IMG_MODELS.find(x=>x.id===m.id)||{},{},m,{params:Object.assign({steps:'free',cfg:true,sampler:true,upscale:true,tier:true,adv:true},(IMG_MODELS.find(x=>x.id===m.id)||{}).params||{},m.params||{})}));\n"+
    "    if(!IMG_MODELS.some(m=>m.id===S.imgModel)) S.imgModel=(j.default||IMG_MODELS[0].id);\n"+
    "  }catch(e){ logLine('<b>models</b> /imagemodels unavailable ('+e.message+') \u00b7 using the built-in list'); }\n"+
    "  IMG_LOADED=true; applyImgModel(imgCur().id); renderImgPick(); renderSamp(); renderCli(); saveState();\n"+
    "}\n"+
    "function renderImgPick(){\n"+
    "  const row=document.getElementById('imgPickRow'); if(!row) return;\n"+
    "  const img=isImgMode(); row.hidden=!img; applyCtlVis(); if(!img) return;\n"+
    "  const sel=document.getElementById('imgModelSel'), note=document.getElementById('imgModelNote');\n"+
    "  const cur=imgCur();\n"+
    "  const lbl=m=>m.ready?m.label:(m.why?m.label+' - '+m.why:m.label+' (not installed)');\n"+
    "  sel.innerHTML=IMG_MODELS.map(m=>'<option value=\"'+m.id+'\"'+(m.id===cur.id?' selected':'')+(m.ready?'':' data-dl=\"1\"')+'>'+escapeHtml(lbl(m))+'</option>').join('');\n"+
    "  sel.disabled=!IMG_LOADED&&IMG_MODELS.length<2;\n"+
    "  note.innerHTML=(cur.note?escapeHtml(cur.note)+' \u00b7 ':'')+(cur.backend==='comfy'?'ComfyUI on <code>:8188</code>':'tela CLI on <code>:8765</code>');\n"+
    "}\n"+
    "const "+'PERSIST_KEYS=[\'imgModel\',\'mode\'',
    'picker state + model table');

/* ---- 6 · the picker drives, and the body follows the model ----------------------- */
rep("  const b={prompt:S.prompt||MODES.h3image.prompt, size:sz.W+'x'+sz.H, frames:1,\n           steps:S.steps, cfg:S.cfg, seed:resolvedSeed(), sampler:S.sampler||'res_multistep', name:outBase()};",
    "  const m=imgCur();\n"+
    "  const b={prompt:S.prompt||MODES.h3image.prompt, size:sz.W+'x'+sz.H, frames:1, model:m.id,\n"+
    "           steps:S.steps, cfg:S.cfg, seed:resolvedSeed(), sampler:S.sampler||m.sampler, name:outBase()};",
    'jsonImageBody model');
/* an unverified ladder is the server's job: only send steps/cfg where the model accepts them */
rep("  if(S.refs.length && S.refs[0].dataUrl) b.input_reference=S.refs[0].dataUrl;\n  if(UPOPTS.includes(S.upscale) && S.upscale!=='off') b.upscaler=S.upscale;   // chained into the SAME CLI render",
    "  if(!m.params.cfg) delete b.cfg;\n"+
    "  if(!m.params.sampler) delete b.sampler;   // 1.52 Phase B: comfy graphs pin their own sampler\n"+
    "  if(S.refs.length && S.refs[0].dataUrl) b.input_reference=S.refs[0].dataUrl;\n"+
    "  // 1.52: the upscaler chain is a tela CLI feature only - no comfy model has it wired, so it is not sent\n"+
    "  if(m.params.upscale && UPOPTS.includes(S.upscale) && S.upscale!=='off') b.upscaler=S.upscale;   // chained into the SAME CLI render",
    'jsonImageBody gating');

/* ---- 7 · mode switch keeps the picker in sync ------------------------------------ */
rep("  if(S.studio) exitStudio();   // a mode tab always leaves the Upscale studio; the studio never resets generate settings\n  renderTabs(); renderPrompt();",
    "  if(S.studio) exitStudio();   // a mode tab always leaves the Upscale studio; the studio never resets generate settings\n"+
    "  if(k==='h3image') applyImgModel(imgCur().id);   // 1.52: the still model's own ladder wins over generic mode defaults\n"+
    "  renderTabs(); renderImgPick(); renderPrompt();",
    'setMode refresh');
rep("function renderAll(){\n  renderMeters(); renderStack();",
    "document.addEventListener('change',e=>{\n"+
    "  if(e.target && e.target.id==='imgModelSel'){ applyImgModel(e.target.value); renderSamp(); renderCli(); renderEstimate(); renderImgPick(); saveState(); }\n"+
    "});\n"+
    "function renderAll(){\n  if(!IMG_LOADED){ IMG_LOADED=true; loadImgModels(); }   // 1.52: fetch the still-model table once\n  renderImgPick();   // 1.52: the picker belongs to the mode, so every repaint keeps it in sync\n  renderMeters(); renderStack();",
    'picker change + bootstrap');

/* ---- 8 · new UI item 3: brighter hairline around every major section ------------
   The cards, monitor blocks and rail panels all draw their edge from --line (#2b2b31),
   which is barely a step above --panel (#17171b) - on a fast scroll the section edges
   disappear. One step up on both tokens brightens every section at once, and the green
   accents (.tab / .pv / .ppreview, which are explicit hexes) are untouched. ------- */
rep('--line:#2b2b31; --line2:#3d3d46;',
    '--line:#414150; --line2:#54546a;',
    'brighter section borders');

/* ---- 9 · new UI item 2: the Output-spec Frames read-out speaks seconds ------------
   The highlighted number next to the Frames field is a frame count, which nobody can
   picture as duration. It now shows the same value converted at the checkpoint's own
   fps (24 unless the checkpoint says otherwise); the number input below it still takes
   frames, exactly as the engine and CLI want them. ------------------------------- */
rep('<span class="v" data-num="${c.k}">${v}</span>',
    "<span class=\"v\" data-num=\"${c.k}\">${c.k==='frames'?framesSec():v}</span>",
    'frames read-out in seconds');
rep("const numLab=$$('[data-num=\"'+k+'\"]')[0]; if(numLab) numLab.textContent=S[k];",
    "const numLab=$$('[data-num=\"'+k+'\"]')[0]; if(numLab) numLab.textContent=(k==='frames'?framesSec():S[k]);",
    'frames read-out follows the slider');
rep("/* ---- #12 viewer controls: the stage strip's old slot now holds zoom / full screen.\n",
    "/* ---- 1.52 · the Frames label in seconds. ckptFor() carries the checkpoint's own\n" +
    "        default_fps (24 everywhere today); the input still writes S.frames. ------- */\n" +
    "function framesSec(){\n" +
    "  const c=ckptFor(S.mode); const fps=(c&&+c.default_fps)||24;\n" +
    "  const f=Math.max(0,Math.round(+S.frames||0));\n" +
    "  return (f/fps).toFixed(2)+' s @ '+fps+' fps';\n" +
    "}\n\n" +
    "/* ---- 1.52 · item 1: PageUp / PageDown walk the playback review. The list order is\n" +
    "        HIST() exactly as the history grid paints it (newest first), so the page keys\n" +
    "        step the player through the same cards you see, and the card lights up. ----- */\n" +
    "function markCurCard(){\n" +
    "  const H=HIST(); const cur=(S.curOut&&S.curOut.key)||null; let k=-1;\n" +
    "  H.forEach((it,ix)=>{ if(it.key===cur) k=ix; });\n" +
    "  $$('#hist .hcard').forEach(x=>x.classList.toggle('cur', +x.dataset.n===k));\n" +
    "}\n" +
    "function reviewStep(dir){\n" +
    "  const H=HIST(); if(!H.length){ logLine('view     nothing to review yet \\u00b7 no outputs listed'); return; }\n" +
    "  const cur=(S.curOut&&S.curOut.key)||null;\n" +
    "  let i=-1; H.forEach((it,ix)=>{ if(it.key===cur) i=ix; });\n" +
    "  if(i<0) i=(dir>0?-1:0);\n" +
    "  const j=Math.min(H.length-1,Math.max(0,i+dir));\n" +
    "  if(j===i){ logLine('view     already at the '+(dir>0?'oldest':'newest')+' output'); return; }\n" +
    "  const it=H[j];\n" +
    "  THUMBQ.length=0;                              // the player gets the sidecar to itself\n" +
    "  openOut(it);\n" +
    "  const card=$$('#hist .hcard').filter(x=>+x.dataset.n===j)[0];\n" +
    "  if(card&&card.scrollIntoView) card.scrollIntoView({block:'nearest'});\n" +
    "  logLine('view     '+(dir>0?'next':'previous')+' \\u00b7 '+escapeHtml(it.name));\n" +
    "}\n" +
    "document.addEventListener('keydown',e=>{\n" +
    "  if(e.key!=='PageUp'&&e.key!=='PageDown') return;\n" +
    "  const t=e.target;\n" +
    "  if(t&&(t.tagName==='INPUT'||t.tagName==='TEXTAREA'||t.tagName==='SELECT'||t.isContentEditable)) return;\n" +
    "  e.preventDefault();\n" +
    "  reviewStep(e.key==='PageDown'?1:-1);\n" +
    "});\n\n" +
    "/* ---- #12 viewer controls: the stage strip's old slot now holds zoom / full screen.\n",
    'review page keys + framesSec');
/* the card that is in the player gets the amber edge, whether it was clicked or paged to */
rep("function openOut(it){\n  S.curOut={key:it.key, src:it.src, i:it.i};\n  openInPlayer(it.url, it.kind==='image'?'image':'video', it.name);",
    "function openOut(it){\n  S.curOut={key:it.key, src:it.src, i:it.i};\n  openInPlayer(it.url, it.kind==='image'?'image':'video', it.name);\n  markCurCard();   // 1.52: keep the review card in step with the player",
    'openOut marks its card');
rep("  armThumbs();\n}",
    "  armThumbs();\n  markCurCard();   // 1.52: a repaint of the list keeps the current card lit\n}",
    'renderHist marks the card');
/* the stepped card gets its own amber edge so it reads apart from the mint compare picks */
rep(".hcard.sel{border-color:var(--mint);box-shadow:0 0 0 1px rgba(110,231,183,.4)}",
    ".hcard.sel{border-color:var(--mint);box-shadow:0 0 0 1px rgba(110,231,183,.4)}\n" +
    "  .hcard.cur{border-color:var(--amber);box-shadow:0 0 0 1px rgba(240,180,41,.45)}",
    'current-card highlight');

/* ---- 10 · Phase B: per-model control sets --------------------------------------
   The page already filters every field through an optional when:s=> clause, so making
   the controls honest is a matter of wiring that hook to the selected model's params.
   Video modes are untouched: every one of these flags is a real engine CLI flag there. */
rep("via:'cli'},\n    {k:'frames',",
    "via:'cli', when:s=>imgAccepts('upscale')},\n    {k:'frames',",
    'upscale follows the model');
rep("{k:'sampler', t:'select',label:'Sampler', opts:['','lcm','res_multistep'], flag:'--sampler', via:'cli'},",
    "{k:'sampler', t:'select',label:'Sampler', opts:['','lcm','res_multistep'], flag:'--sampler', via:'cli', when:s=>imgAccepts('sampler')},",
    'sampler follows the model');
rep("{k:'cfg',     t:'number',label:'CFG', min:0, max:20, step:0.5, flag:'--cfg  (body key: cfg)', via:'http'},",
    "{k:'cfg',     t:'number',label:'CFG', min:0, max:20, step:0.5, flag:'--cfg  (body key: cfg)', via:'http', when:s=>imgAccepts('cfg')},",
    'cfg follows the model');
rep("when:s=>s.sched==='knots'}",
    "when:s=>s.sched==='knots'&&(!isImgMode()||imgCur().params.steps==='free')}",
    'knots only for free-step models');
rep("{k:'shift',   t:'number',label:'Shift', min:0, max:10, step:0.5, flag:'--shift', via:'cli'},",
    "{k:'shift',   t:'number',label:'Shift', min:0, max:10, step:0.5, flag:'--shift', via:'cli', when:s=>!imgIsComfy()},",
    'shift hidden for comfy graphs');
/* the advanced fold had no id; give it one so applyCtlVis() can hide it for comfy rows */
rep('<details class="adv gen-only">\n        <summary>Advanced',
    '<details class="adv gen-only" id="advCtl">\n        <summary>Advanced',
    'advanced fold id');


/* ---- 11-13 · the 1.52-only edits (sampling row alignment, the removed Upscale studio,
   the cold-ComfyUI progress line) live in _build52_extra.js - multi-line blocks are easier to
   read in their own file; it hard-fails on any anchor that no longer matches. ---- */
const X = require('./_build52_extra.js').apply(h); h = X.h; n += X.n;

fs.writeFileSync(DST,h,'utf8');
console.log('1.52 page written: replacements='+n+' bytes='+Buffer.byteLength(h,'utf8'));

