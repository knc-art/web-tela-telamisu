
/* ============================================================
   Tela Hub â€” LIVE. Same shape as the approved mock: WEIGHTS /
   MODES / PROFILES objects, render*() functions, one S state.
   Everything numeric comes from the engine (:8765) or the
   sidecar (:8790); if an endpoint is not answering, the panel
   says so instead of showing a made-up value.
   ============================================================ */

const ENGINE = 'http://127.0.0.1:8765';
const HUB    = 'http://127.0.0.1:8790';
const LS_KEY = 'telana-hub-live-v1';
const GBi = 1073741824;

const $ = (s, r=document) => r.querySelector(s);
const $$ = (s, r=document) => Array.from(r.querySelectorAll(s));

/* ---- memory profiles: the sidecar's /start accepts exactly these ---- */
const PROFILES = {
  dedicated:{name:'dedicated box', ramGi:26, vramGi:24, limit:80, te:'int8'},
  lite:     {name:'lite Â· INT4 text encoder', ramGi:18, vramGi:16, limit:80, te:'int4'}
};

/* ---- the four modes; their checkpoint ids are resolved from /v1/models ---- */
const MODES = {
  fl2va: {
    tab:'FL2VA', sub:'one first frame â†’ video + audio', media:'video', match:'fl2va',
    ref:{min:1, note:'HTTP sends exactly <b>one</b> <code>input_reference</code> per job â€” the first photo. The engine has no multi-ref HTTP lane; extra photos only feed the CLI line (<code>--ref</code> repeats).'},
    prompt:'A rain-soaked neon alley at night, slow dolly forward past a steaming noodle cart, reflections rippling on wet asphalt, distant traffic hum and sizzling oil',
    steps:8, knots:'1.0,0.972973,0.923077,0.8,0.571429,0.333333,0.0', sampler:'lcm', cfg:1.0, frames:124, audio:'generate',
    out:['size','frames']
  },
  ref2va: {
    tab:'Ref2VA', sub:'a photo â†’ one consistent video', media:'video', match:'ref2va',
    ref:{min:1, note:'First photo goes as <code>input_reference</code>. The remaining slots are kept for the CLI line only â€” one ref per HTTP job.'},
    prompt:'The same grey cat from the photo crossing a sunlit kitchen tile floor in one continuous 5-second handheld take, dishwater dripping into the sink, no cut, no identity drift, soft room tone',
    steps:8, knots:'1.0,0.972973,0.923077,0.8,0.571429,0.333333,0.0', sampler:'lcm', cfg:1.0, frames:124, audio:'generate',
    out:['size','frames']
  },
  t2va: {
    tab:'T2VA', sub:'text only â†’ video + audio', media:'video', match:'fl2va',
    ref:{min:0, note:'T2VA = the <code>fl2va</code> checkpoint with <b>no</b> <code>input_reference</code>. Do not attach a photo here.'},
    prompt:'Macro shot of a soldering iron tip touching flux, smoke curling upward in slow motion, shallow focus, workshop hum with a distant radio',
    steps:8, knots:'1.0,0.972973,0.923077,0.8,0.571429,0.333333,0.0', sampler:'lcm', cfg:1.0, frames:124, audio:'generate',
    out:['size','frames']
  },
  h3image: {
    tab:'H3-Image', sub:'text â†’ single still', media:'image', match:'image',
    ref:{min:0, note:'Image mode sends <code>frames:1</code> to the <code>image</code> checkpoint; no audio. If a photo is attached it is still sent as <code>input_reference</code>.'},
    prompt:'Overcast 35 mm frame of a grey tabby in a red canvas backpack crossing a wet tile kitchen floor, soft cool top light, matte finish, visible water drops on tile',
    steps:25, knots:'', sampler:'res_multistep', cfg:4.5, frames:1, audio:'none',
    out:['size']
  }
};

const ASPECTS = [{ar:16/9,w:1248,h:704,lbl:'16:9'},{ar:9/16,w:704,h:1248,lbl:'9:16'},{ar:1,w:960,h:960,lbl:'1:1'},{ar:4/3,w:1088,h:816,lbl:'4:3'}];
const TIERS = {
  fast:     {lbl:'Fast',     crf:20, pix:'yuv420p', vaeDec:'int8', attn:'',     note:'coarse but light â€” 4K uses this'},
  standard: {lbl:'Standard', crf:16, pix:'yuv420p', vaeDec:'int8', attn:'',     note:'what a shared box does by default'},
  fine:     {lbl:'Fine',     crf:12, pix:'yuv420p', vaeDec:'fp16', attn:'',     note:'better decode quality, more host RAM'},
  max:      {lbl:'Max',      crf:8,  pix:'yuv420p10le', vaeDec:'fp16', attn:'', note:'near-lossless Â· 10-bit pipeline Â· slow'}
};

/* ---- controls: each maps to a real flag; via: http = carried in the HTTP
        body (that exact key), cli = CLI-only, never sent over HTTP ---- */
const CTRLS = {
  out:[
    {k:'mp',      t:'range', label:'Megapixels', min:0.1, max:3, step:0.02, flag:'--size  (body key: size)', via:'http'},
    {k:'frames',  t:'number',label:'Frames', min:1, max:1024, flag:'--frames  (body key: frames)', via:'http', when:s=>s.mode!=='h3image'},
    {k:'crf',     t:'number',label:'CRF', min:0, max:51, flag:'--crf', via:'cli'},
    {k:'pix',     t:'select',label:'Pixel format', opts:['yuv420p','yuv420p10le'], flag:'--pix-fmt', via:'cli'},
    {k:'name',    t:'text',  label:'Output name', flag:'--name  (output lands in C:\\AI\\tela\\output)', via:'cli'}
  ],
  samp:[
    {k:'sampler', t:'select',label:'Sampler', opts:['','lcm','res_multistep'], flag:'--sampler', via:'cli'},
    {k:'steps',   t:'number',label:'Steps', min:1, max:60, flag:'--steps  (body key: steps)', via:'http', when:s=>s.sched==='steps'},
    {k:'knots',   t:'text',  label:'Sigma knots', flag:'--knots  Â· CLI-only (not sent over HTTP)', via:'cli', when:s=>s.sched==='knots'},
    {k:'cfg',     t:'number',label:'CFG', min:0, max:20, step:0.5, flag:'--cfg  (body key: cfg)', via:'http'},
    {k:'shift',   t:'number',label:'Shift', min:0, max:10, step:0.5, flag:'--shift', via:'cli'},
    {k:'seed',    t:'number',label:'Seed (âˆ’1 = random)', min:-1, max:999999999, flag:'--seed  (body key: seed)', via:'http'},
    {k:'audio',   t:'select',label:'Audio', opts:['generate','none','forced'], flag:'--audio  (body key: audio)', via:'http', when:s=>s.mode!=='h3image'}
  ],
  tier:[
    {k:'dit',    t:'select',label:'DiT quant', opts:['int8','fp8','fp16'], flag:'--quant dit=â€¦', via:'cli'},
    {k:'attn',   t:'select',label:'Attention quant', opts:['','attn=fp8','attn=int8'], flag:'--quant â€¦,attn=â€¦', via:'cli'},
    {k:'vaeDec', t:'select',label:'VAE decode quant', opts:['int8','fp16','fp32'], flag:'--quant â€¦,vae-video-dec=â€¦', via:'cli'},
    {k:'textQ',  t:'select',label:'Text-encoder quant', opts:['auto','int8','int4'], flag:'--quant â€¦,text=â€¦', via:'cli'},
    {k:'preview',t:'select',label:'Preview stream', opts:['auto','off'], flag:'--preview auto|off', via:'cli'}
  ],
  win:[
    {k:'wf',    t:'number',label:'Window frames (0 = off)', min:0, max:1024, flag:'--window-frames', via:'cli'},
    {k:'wo',    t:'number',label:'Window overlap', min:0, max:128, flag:'--window-overlap', via:'cli'},
    {k:'rope',  t:'select',label:'Window rope', opts:['local','pass'], flag:'--window-rope', via:'cli'},
    {k:'blend', t:'select',label:'Window blend', opts:['auto','cross'], flag:'--window-blend', via:'cli'},
    {k:'kf',    t:'text',  label:'Keyframes', flag:'--keyframes F=image.png', via:'cli'}
  ],
  refC:[
    {k:'refTok',  t:'select',label:'Reference tokens', opts:['full','33%','25%'], flag:'--ref-frames full|33%|25%', via:'cli'},
    {k:'refCache',t:'select',label:'Reference cache', opts:['auto','off'], flag:'--ref-cache auto|off', via:'cli'},
    {k:'refVlm',  t:'select',label:'VLM ref tokens', opts:['off','auto','full'], flag:'--ref-vlm', via:'cli'},
    {k:'refmod',  t:'text',  label:'refmod LoRA', flag:'--refmod file:strength', via:'cli'}
  ],
  cond:[
    {k:'denoise', t:'select',label:'Denoise strength', opts:['','high','mid','low'], flag:'--denoise', via:'cli'},
    {k:'canvas',  t:'text',  label:'Canvas size', flag:'--canvas', via:'cli'},
    {k:'mask',    t:'text',  label:'Mask image', flag:'--mask file.png', via:'cli'},
    {k:'shots',   t:'text',  label:'Multi-shot schedule', flag:'--shots', via:'cli'},
    {k:'upscale', t:'select',label:'Upscaler', opts:['off','auto','4k'], flag:'--upscaler', via:'cli'}
  ],
  lora:[
    {k:'loraStr', t:'range', label:'LoRA strength', min:0, max:1.5, step:0.05, flag:'--lora â€¦:strength:â€¦', via:'cli'},
    {k:'loraMode',t:'select',label:'LoRA mode', opts:['fold','merge'], flag:'--lora â€¦:â€¦:fold|merge', via:'cli'},
    {k:'dial',    t:'text',  label:'Dials', flag:'--dial name:strength:hold', via:'cli'},
    {k:'remake',  t:'select',label:'Remake', opts:['off','full','face','scene'], flag:'--remake off|full|face|scene', via:'cli'}
  ]
};

const STAGES = ['load','encode','sample','decode','save'];
const fmtMs = ms => ms==null ? 'â€”' : (ms<1000 ? Math.round(ms)+' ms' : ms<60000 ? (ms/1000).toFixed(1)+' s' : Math.floor(ms/60000)+'m '+Math.round(ms%60000/1000)+'s');

/* ============ live caches â€” only ever filled from real endpoints ============ */
let HUBZ=null, LIVEZ=null, HEALTH=null, DISK=null, DOCTOR=null, MODEL_LIST=[];
let OUTPUTS=[];              // /outputs files, as the sidecar ordered them
let JOBS=[];                 // completed engine jobs (GET /v1/videos) â€” served from the engine temp dir, ~1 h TTL
let ENG_UP=false, HUB_DOWN=true, prevHubDown=null;
let LOGCUR=0, LOGWARNED=false;
let PERF_SEEN=new Set(), doneTimes={}, jobTimer=null, PERF_SEEN_SIZE=500;

/* rebuilt from DOCTOR/MODELS so the mock's data-driven shape survives */
function buildWeights(){
  const W={};
  Object.keys(MODES).forEach(k=>{ const c=ckptFor(k); if(c) W['dit_'+k]={role:'DiT Â· '+MODES[k].tab, f:c.id, bytes:c.bytes||0, q:quantTag(c.id,c.format), st:'ok'}; });
  teList().forEach(f=>{ W['te_'+f]= {role:'Text encoder', f:f, bytes:fbytes(f), q:quantTag(f,''), st:'ok'}; });
  (doctorList('loras')).forEach(f=>{ W['lora_'+f]={role:'LoRA', f:f, bytes:fbytes(f), q:'bf16', st:'ok'}; });
  (doctorList('vaes')).forEach(f=>{ W['vae_'+f]={role:fname(f).includes('audio')?'Audio VAE':(fname(f).includes('image')?'Image VAE':'Video VAE'), f:f, bytes:fbytes(f), q:quantTag(f,''), st:'ok'}; });
  return W;
}
let WEIGHTS = {};

/* ---- one state object (persisted subset in localStorage) ---- */
const S = {
  mode:'fl2va', profile:'dedicated', profileSaved:false,
  prompt:MODES.fl2va.prompt, aspect:16/9, mp:0.92,
  frames:124, crf:16, pix:'yuv420p', name:'{mode}-{seed}',
  sampler:'lcm', sched:'steps', steps:8, knots:MODES.fl2va.knots,
  cfg:1.0, shift:'', seed:-1, audio:'generate',
  tier:'standard', dit:'int8', attn:'', vaeDec:'int8', textQ:'auto', preview:'auto',
  wf:0, wo:0, rope:'local', blend:'auto', kf:'',
  refTok:'full', refCache:'auto', refVlm:'off', refmod:'',
  denoise:'', canvas:'', mask:'', shots:'', upscale:'off',
  loraStr:1.0, loraMode:'fold', dial:'', remake:'off', preset:'',
  refs:[],                     // {name, dataUrl} from the file input
  sel:[],                      // selected output NAMES for A/B
  tePickIdx:0,
  busy:false, jobId:null, jobStartTs:0, lastJob:null, stageActive:null, curOut:null
};

/* ---- tiny helpers ---- */
function fmtBytes(b){ b=+b||0; if(b>=GBi) return (b/GBi).toFixed(2)+' GB'; if(b>=1048576) return (b/1048576).toFixed(0)+' MB'; if(b>=1024) return (b/1024).toFixed(0)+' kB'; return b+' B'; }
function fmtTime(t){ if(t==null) return 'â€”'; if(typeof t==='number') { const d=new Date(t>1e14?t:t*1000); return isNaN(d)?String(t):d.toLocaleString('en-GB',{hour12:false}); } return String(t); }
function escapeHtml(t){ return String(t).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
function sizeWH(mp, a=S.aspect){ const q=v=>Math.max(32,Math.round(v/32)*32); return {W:q(Math.sqrt(mp*1e6*a)),H:q(Math.sqrt(mp*1e6/a))}; } // engine: size must be a positive multiple of 32
function fname(f){ return typeof f==='string'?f:((f&&(f.name||f.file||f.id))||''); }
function fbytes(f){ if(typeof f==='number') return f; return (f&&(f.bytes||f.size_bytes))||0; }
/* /doctor lists text encoders / VAEs / LoRAs as bare filenames (no byte count), so the
   format is read off the name instead of inventing a size. */
function fhint(name){ const m=String(name||'').match(/_(int8|int4|fp16|fp32|bf16|fp8)(?:[_.]|$)/); return m?m[1].toUpperCase():''; }
function doctorList(k){ const m=DOCTOR&&DOCTOR.models; return (m&&Array.isArray(m[k]))?m[k]:[]; }
function teList(){ return doctorList('text_encoders'); }
function quantTag(name,format){ const n=String(name||'').toLowerCase(); if(format) return format.toUpperCase()+(n.includes('convrot')?' convrot':''); if(n.includes('int8'))return 'INT8 convrot'; if(n.includes('int4'))return 'INT4'; if(n.includes('fp16')||n.includes('f16'))return 'FP16'; if(n.includes('fp32'))return 'FP32'; if(n.includes('bf16'))return 'bf16'; return 'INT8 convrot'; }
async function jget(url){ try{ const r=await fetch(url); return await r.json(); }catch(e){ return null; } }
function logLine(html){ const p=$('#log'); const ts=new Date().toLocaleTimeString('en-GB'); p.insertAdjacentHTML('beforeend', `<span class="dim">${ts}</span> ${html}\n`); if(p.children.length>400) p.removeChild(p.firstChild); p.scrollTop=p.scrollHeight; }
function logRaw(text){ const p=$('#log'); const ts=new Date().toLocaleTimeString('en-GB'); const t=String(text);
  let cls=''; if(/\[tela:perf\]/.test(t)) cls='perf'; else if(/out of memory|oom|traceback/i.test(t)) cls='bad';
  const body=escapeHtml(t);
  p.insertAdjacentHTML('beforeend', `<span class="dim">${ts}</span> `+(cls?`<span class="${cls}">${body}</span>`:body)+'\n');
  if(p.children.length>400) p.removeChild(p.firstChild); p.scrollTop=p.scrollHeight; }
function logSidecar(){ if(!LOGWARNED){ LOGWARNED=true; logLine('<span class="bad">hub</span>    sidecar offline Â· start tela-hub.bat'); } $('#logSrc').textContent='sidecar offline'; }
function simBadge(t){ $('#logSrc').textContent=t; }
function modelsDir(){ return (DOCTOR&&DOCTOR.models&&DOCTOR.models.dir)||'C:\\AI\\tela\\models'; }

/* ---- model resolution (mode â†’ checkpoint from /v1/models) ---- */
function ckptFor(k){
  if(!MODEL_LIST.length) return null;
  const m=MODES[k]; if(!m) return null;
  return MODEL_LIST.find(x=>{ const id=String(x&&x.id||'').toLowerCase();
    if(m.match==='image') return id.includes('image') && !id.includes('fl2va') && !id.includes('ref2va');
    return id.includes(m.match);
  })||null;
}
function shortCkpt(){ const c=ckptFor(S.mode); return c?String(c.id).replace(/\.safetensors$/i,''):'no checkpoint'; }
function tePick(){
  const list=teList(); if(!list.length) return null;
  const want=PROFILES[S.profile].te;
  const pref=list.findIndex(f=>fname(f).toLowerCase().includes(want));
  const idx=(S.tePickIdx!=null&&S.tePickIdx>=0&&S.tePickIdx<list.length)?S.tePickIdx:(pref>=0?pref:0);
  return list[idx];
}
function loraPick(){
  const list=doctorList('loras'); if(!list.length) return null;
  const want=S.mode==='ref2va'?'ref2v':'fl2v';
  return list.find(f=>fname(f).toLowerCase().includes(want))||null;
}
function vaePicks(){
  const vaes=doctorList('vaes'); const out=[];
  if(!vaes.length) return out;
  if(S.mode==='h3image'){
    const img=vaes.filter(v=>fname(v).toLowerCase().includes('image'));
    (img.length?img:vaes).forEach(v=>out.push({lbl:'Image VAE', file:v}));
  } else {
    vaes.forEach(v=>{ const n=fname(v).toLowerCase();
      out.push({lbl:n.includes('audio')?'Audio VAE':(n.includes('image')?'Image VAE (idle)':'Video VAE'), file:v}); });
  }
  return out;
}
/* stack meter = active mode's checkpoint + its text encoder + VAEs (per spec) */
function stackBytes(){
  let bytes=0, n=0, unknown=0;
  const add=(f)=>{ n++; const b=fbytes(f); if(b){bytes+=b;} else unknown++; };
  const c=ckptFor(S.mode); if(c) add(c);
  const te=tePick(); if(te) add(te);
  vaePicks().forEach(v=>{ if(v.lbl.indexOf('(idle)')<0) add(v.file); });
  return {bytes, n, unknown};
}

/* ================= renderers ================= */

function renderMeters(){
  const H=HEALTH, D=DISK, p=PROFILES[S.profile];
  const deg=(H&&H.residency&&H.residency.degraded_reason)||null;
  const mk=(cls,lbl,val,sub,pct,c2)=>`<div class="meter ${cls} ${c2}"><div class="lbl"><span>${lbl}</span><span>${val}</span></div><div class="sub">${sub}</div><div class="bar"><i style="width:${Math.min(100,Math.max(0,pct))}%;background:var(--${cls})"></i></div></div>`;
  let g;
  if(H&&H.vram_total_mb){
    const tot=H.vram_total_mb/1024, free=(H.vram_free_mb||0)/1024, used=tot-free;
    g=mk('gpu','GPU VRAM', used.toFixed(1)+' / '+tot.toFixed(1)+' GB',
      'free '+free.toFixed(1)+' GB Â· gpu-limit â‰¤'+p.limit+'%', 100*used/tot, used/tot>0.9?'bad':(used/tot>0.75?'warn':''));
  } else g=mk('gpu','GPU VRAM','â€”','no /health from :8765',0,'');
  if(D&&D.ram_total_mb){
    const tot=D.ram_total_mb/1024, free=(D.ram_free_mb||0)/1024, used=tot-free;
    g+=mk('ram','Host RAM', used.toFixed(1)+' / '+tot.toFixed(1)+' GB',
      'free '+free.toFixed(1)+' GB Â· ram-budget '+p.ramGi+' GB', 100*used/tot, free<p.ramGi?'warn':'');
  } else g+=mk('ram','Host RAM','â€”','no /disk â€” sidecar offline',0,'');
  const sb=stackBytes();
  if(sb.bytes){
    const gb=sb.bytes/GBi;
    g+=mk('stack','Stack on disk', (sb.unknown?'â‰¥ ':'')+gb.toFixed(2)+' GB', sb.n+' files Â· '+MODES[S.mode].tab+' stack'+(sb.unknown?(' Â· '+sb.unknown+' size not in /doctor'):''), gb/40*100, gb>26?'warn':'');
  } else g+=mk('stack','Stack on disk','â€”','needs /v1/models'+(DOCTOR?'':' + /doctor'),0,'');
  const cache=DOCTOR&&DOCTOR.cache;
  const freeDisk=(cache&&cache.free_bytes!=null)?cache.free_bytes:((D&&D.disk_free_bytes!=null)?D.disk_free_bytes:null);
  const sdir=(DOCTOR&&DOCTOR.spill&&DOCTOR.spill.dir)||(D&&D.spill_dir)||'C:\\AI\\tela\\spill';
  if(freeDisk!=null){
    g+=mk('spill','Spill / disk', fmtBytes(freeDisk)+' free',
      (D&&D.spill_bytes!=null?('spill '+fmtBytes(D.spill_bytes)):'spill â€”')+' Â· '+sdir,
      Math.min(100, freeDisk/(1024*GBi)*100), freeDisk<30*GBi?'bad':(freeDisk<100*GBi?'warn':''));
  } else g+=mk('spill','Spill / disk','â€”','no /disk or /doctor â€” sidecar offline',0,'');
  $('#meters').innerHTML = g + (deg?`<div class="verdict warn" style="flex:1 1 100%">residency Â· <b>${escapeHtml(deg)}</b></div>`:'');
}

function renderStack(){
  $('#stackMode').textContent=MODES[S.mode].tab;
  const c=ckptFor(S.mode); const te=tePick(); const lora=loraPick(); const vaes=vaePicks();
  const teL=teList();
  const slots=[];
  slots.push({slot:'DiT Â· '+MODES[S.mode].tab, f:c?c.id:'â€”', bytes:c?(c.bytes||0):0, q:c?quantTag(c.id,c.format):'', ok:!!c, sw:false});
  const nextTe = teL.length>1 ? fname(teL[((teL.indexOf(te)+1)%teL.length)]) : null;
  slots.push({slot:'Text encoder', f:te?fname(te):'doctor offline', bytes:te?fbytes(te):0, q:te?quantTag(fname(te),''):'', ok:!!te, sw:teL.length>1, next:nextTe});
  if(lora) slots.push({slot:'LoRA Â· CLI-only', f:fname(lora), bytes:fbytes(lora), q:'bf16', ok:true, sw:false, pinned:'CLI-only'});
  vaes.forEach(v=>slots.push({slot:v.lbl, f:fname(v.file), bytes:fbytes(v.file), q:quantTag(fname(v.file),''), ok:true, sw:false}));
  $('#stack').innerHTML = slots.map((s,i)=>{
    const badge=`<span class="badge ${s.ok?(s.slot.indexOf('LoRA')>=0?'gold':'mint'):'red'}">${s.q||(s.ok?'on disk':'missing')}</span>`;
    const btn = s.sw ? `<button class="link" data-sw="te">use ${escapeHtml(String(s.next).split(/[\\/]/).pop())}</button>`
                     : `<button class="link dis" disabled>${s.pinned||(s.ok?'server-pinned':'â€”')}</button>`;
    return `<div class="wcard"><div class="wtop"><span class="slot">${s.slot}</span>${badge}</div>
      <div class="fn">${escapeHtml(String(s.f).split(/[\\/]/).pop())}</div>
      <div class="wbot"><span class="wsum">${s.bytes?fmtBytes(s.bytes):'â€”'}</span>${btn}</div></div>`;
  }).join('');
  $$('#stack [data-sw="te"]').forEach(b=>b.addEventListener('click',()=>{
    const l=teList(); if(l.length<2) return;
    const cur=l.indexOf(tePick()); S.tePickIdx=(cur+1)%l.length;
    logLine('stack   text encoder â†’ <b>'+escapeHtml(fname(tePick()))+'</b> Â· affects the CLI line and preflight only; the resident server keeps its loaded encoder until /stop + /start');
    renderStack(); renderPreflight(); renderCli(); saveState();
  }));
  const sb=stackBytes();
  $('#sumStack').textContent = sb.bytes?(sb.bytes/GBi).toFixed(2)+' GB Â· '+sb.n+' files':'â€”';
  if(HEALTH&&HEALTH.vram_total_mb){ $('#sumFit').innerHTML=(sb.bytes/GBi).toFixed(2)+' GB / '+(HEALTH.vram_total_mb/1024).toFixed(1)+' GB'; }
  else $('#sumFit').textContent='â€”';
  WEIGHTS=buildWeights();
}

function renderInventory(){
  const host=$('#inventory');
  if(!DOCTOR){ host.innerHTML='<div class="note">sidecar offline â€” /doctor not answering. Weights list unknown until tela-hub.bat is running.</div>'; return; }
  const secs=[['checkpoints','DiT checkpoints'],['text_encoders','Text encoders'],['vaes','VAEs'],['loras','LoRAs']];
  let html=''; let any=false;
  secs.forEach(([k,lbl])=>{
    const list=doctorList(k);
    html+=`<div class="invrow"><span class="nm" style="color:var(--dim)">${lbl} Â· ${list.length}</span><span class="st"></span></div>`;
    list.forEach(f=>{ any=true;
      const by=fbytes(f); const hh=fhint(fname(f));
      const st=by?(fmtBytes(by)+' Â· on disk'):((hh?hh+' Â· ':'')+'on disk, size not in /doctor');
      html+=`<div class="invrow"><span class="nm">${escapeHtml(fname(f))}</span><span class="st ok">${st}</span></div>`; });
  });
  if(DOCTOR.media&&DOCTOR.media.ffmpeg) html+=`<div class="invrow"><span class="nm">ffmpeg ${(DOCTOR.media.version||'')}</span><span class="st ok">on PATH</span></div>`;
  if(!any) html+='<div class="note">/doctor answered but lists no weights.</div>';
  host.innerHTML=html;
  $('#kvModels').textContent=(DOCTOR.models&&DOCTOR.models.dir)||'C:\\AI\\tela\\models';
  $('#kvCache').textContent=(DOCTOR.cache&&DOCTOR.cache.dir)||'â€”';
  $('#kvSpill').textContent=(DOCTOR.spill&&DOCTOR.spill.dir)||'â€”';
}

function renderPreflight(){
  const host=$('#preflight'); const p=PROFILES[S.profile]; const c=ckptFor(S.mode);
  const vramFreeMB = HEALTH?(HEALTH.vram_free_mb||null):(DISK?(DISK.vram_free_mb||null):null);
  const vramTotMB  = HEALTH?(HEALTH.vram_total_mb||null):(DISK?(DISK.vram_total_mb||null):null);
  const ramFreeMB  = DISK?(DISK.ram_free_mb||null):null;
  const ramTotMB   = DISK?(DISK.ram_total_mb||null):null;
  const spill=DOCTOR&&DOCTOR.spill; const cache=DOCTOR&&DOCTOR.cache;
  const rows=[]; const ckBytes=c?(c.bytes||0):0;
  if(vramFreeMB&&ckBytes){
    const freeGB=vramFreeMB/1024, need=ckBytes/GBi;
    rows.push({a:'VRAM free vs '+MODES[S.mode].tab+' ckpt', b:need.toFixed(1)+' / '+freeGB.toFixed(1)+' GB',
      pct:100*need/Math.max(1,freeGB), cls:need>freeGB?'warn':'ok',
      min:'gpu-limit cap 80% = '+(vramTotMB*0.8/1024).toFixed(1)+' GB Â· never higher'});
  }
  if(ramFreeMB!=null){
    const bud=p.ramGi*1024;
    rows.push({a:'Host RAM free vs ram-budget', b:(ramFreeMB/1024).toFixed(1)+' / '+p.ramGi+' GB',
      pct:100*bud/Math.max(1,ramFreeMB), cls:ramFreeMB<bud?'warn':'ok',
      min:'of '+((ramTotMB||0)/1024).toFixed(0)+' GB total'});
  }
  if(spill){
    rows.push({a:'Spill dir '+spill.dir, b:spill.writable===false?'not writable':'writable',
      pct:spill.writable===false?0:100, cls:spill.writable===false?'warn':'ok',
      min:'cache free '+fmtBytes((cache&&cache.free_bytes)||0)});
  }
  host.innerHTML = rows.length ? rows.map(r=>`<div class="row ${r.cls}"><span class="a">${r.a}</span><span class="minibar"><i style="width:${Math.min(100,r.pct)}%"></i></span><span class="b">${r.b}</span></div>`).join('')
    : '<div class="note">no /health or /disk data yet â€” engine or sidecar offline.</div>';
  $('#pfProfile').textContent=p.name;
  let cls, v;
  if(!HEALTH){ cls='bad'; v='Engine offline â€” no /health from :8765. Pre-flight is unknown. Click â€œStart engineâ€ (sidecar /start) or run tela-hub.bat.'; }
  else if(!c){ cls='bad'; v='No '+MODES[S.mode].tab+' checkpoint in /v1/models â€” this mode tab is disabled; pick another mode.'; }
  else if(ramFreeMB!=null && ramFreeMB < p.ramGi*1024){ cls='warn'; v='Free host RAM ('+(ramFreeMB/1024).toFixed(1)+' GB) is below the '+p.ramGi+' GB ram-budget for â€œ'+p.name+'â€. Close apps to free RAM, or start the lite profile (INT4 text encoder).'; }
  else if(spill && spill.writable===false){ cls='warn'; v='Spill dir '+spill.dir+' is not writable â€” weight_spill will fail. Fix the folder before long renders.'; }
  else { cls='ok'; const g=HEALTH.vram_total_mb?(' gpu-limit is capped at 80% of the card ('+(HEALTH.vram_total_mb*0.8/1024).toFixed(1)+' GB); never higher'):'';
    v='OK under â€œ'+p.name+'â€ â€” '+MODES[S.mode].tab+' stack '+((ckBytes/GBi).toFixed(2))+' GB ckpt'+(ramFreeMB!=null?(' Â· '+((ramFreeMB/1024).toFixed(1))+' GB RAM free vs '+p.ramGi+' GB budget'):'')+'.'+g; }
  host.insertAdjacentHTML('beforeend', `<div class="verdict ${cls}">${escapeHtml(v)}</div>`);
}

function renderTabs(){
  $('#tabs').innerHTML = Object.entries(MODES).map(([k,m])=>{
    const dis=!ckptFor(k);
    return `<button class="tab ${S.mode===k?'on':''} ${dis?'dis':''}" data-m="${k}">
      <span class="t1">${m.tab}</span><span class="t2">${m.sub}</span>
      ${dis?`<span class="req">${MODEL_LIST.length?'no '+m.match+' ckpt':'/v1/models down'}</span>`:''}</button>`;
  }).join('');
  $$('#tabs .tab').forEach(t=>t.addEventListener('click',()=>{ if(t.classList.contains('dis')) return; setMode(t.dataset.m); }));
}
function setMode(k){
  if(!MODES[k]) return; S.mode=k; S.prompt=MODES[k].prompt;
  S.steps=MODES[k].steps; S.sampler=MODES[k].sampler; S.cfg=MODES[k].cfg;
  S.knots=MODES[k].knots; S.frames=MODES[k].frames; S.audio=MODES[k].audio;
  renderTabs(); renderPrompt(); renderStack(); renderPreflight(); renderSched(); renderSamp(); renderTiles(); renderGuards(); renderCli();
  saveState();
}

function renderPrompt(){
  $('#prompt').value=S.prompt;
  $('#tokCount').textContent=S.prompt.length+' chars';
  const assets=DOCTOR&&DOCTOR.assets;
  const presets=assets&&Array.isArray(assets.presets)?assets.presets:[];
  $('#presetChips').innerHTML =
    `<button class="chipbtn ${S.preset===''?'on':''}" data-p="">no --preset</button>`+
    presets.map(p=>{ const n=typeof p==='string'?p:fname(p);
      return `<button class="chipbtn ${S.preset===n?'on':''}" data-p="${escapeHtml(n)}">${escapeHtml(n)}</button>`; }).join('')+
    (presets.length?'':'<span class="cc">/doctor presets unavailable</span>')+
    '<span class="cc">--preset is CLI-only â€” not sent over HTTP</span>';
  $$('#presetChips .chipbtn').forEach(b=>b.addEventListener('click',()=>{
    S.preset=b.dataset.p;
    if(S.preset) logLine('preset  <b>'+escapeHtml(S.preset)+'</b> is CLI-only â€” it feeds the copied command; the HTTP body never carries it.');
    renderPrompt(); renderCli(); saveState();
  }));
  const m=MODES[S.mode];
  $('#refHead').textContent='References Â· '+S.refs.length+' of 3';
  $('#refNote').innerHTML=m.ref.note;
  $('#refs').innerHTML = S.refs.map((r,i)=>
    `<div class="ref"><button class="x" data-i="${i}">Ã—</button>
     <div class="thumb" style="padding:0"><img src="${r.dataUrl}" alt="" style="width:100%;height:54px;object-fit:cover;border-radius:6px;display:block"></div>
     <div class="fn">${escapeHtml(r.name)}</div><div class="tags" style="font-size:10px;color:var(--dim);margin-top:2px">${i===0?'input_reference':'CLI only'}</div></div>`).join('')
    + (S.refs.length<3 ? `<div class="addref" id="addRef">+ add photo</div>` : '');
  const add=$('#addRef'); if(add) add.addEventListener('click',()=>$('#refFile').click());
  $$('#refs .x').forEach(b=>b.addEventListener('click',()=>{ S.refs.splice(+b.dataset.i,1); renderPrompt(); renderGuards(); renderCli(); saveState(); }));
}

function renderTiles(){
  $('#tiles').innerHTML = ASPECTS.map(a=>{
    const scale = 30/Math.max(a.w,a.h);
    return `<div class="tile ${Math.abs(S.aspect-a.ar)<0.001?'on':''}" data-ar="${a.ar}">
      <div class="box" style="width:${Math.round(a.w*scale)}px;height:${Math.round(a.h*scale)}px"></div>
      <div class="ar">${a.lbl}</div></div>`;
  }).join('');
  $$('#tiles .tile').forEach(t=>t.addEventListener('click',()=>{ S.aspect=+t.dataset.ar; renderTiles(); renderCli(); saveState(); }));
  $('#outFlag').textContent = '--size ' + sizeWH(S.mp).W + 'x' + sizeWH(S.mp).H;
  updateSizeReadout();
  fields('#outFlds', CTRLS.out);
}
function updateSizeReadout(){
  const {W,H}=sizeWH(S.mp); const c=ckptFor(S.mode); const fps=(c&&c.default_fps)||24;
  $('#sizeBig').textContent=W+'Ã—'+H;
  $('#sizeRead').innerHTML = MODES[S.mode].out.includes('frames')
    ? `${(W*H/1e6).toFixed(2)} mp actual Â· ${S.frames} frames = ${(S.frames/fps).toFixed(2)} s @ ${fps} fps Â· W and H must be multiples of 32; the engine may change the frame count (asked 17, rendered 22)`
    : `${(W*H/1e6).toFixed(2)} mp actual Â· single still (frames:1) â†’ mp4/png via /v1/videos`;
}

function renderSched(){
  $$('#schedSeg button').forEach(b=>b.classList.toggle('on', b.dataset.s===S.sched));
  const quick = S.mode==='h3image' ? [[25,'25 Â· res_multistep'],[12,'12 Â· fast'],[50,'50 Â· careful']]
    : [[4,'4 Â· turbo knots'],[8,'8 Â· turbo knots'],[25,'25 Â· plain steps']];
  $('#schedChips').innerHTML = quick.map(([n,l])=>
    `<button class="chipbtn ${S.steps===n?'on':''}" data-n="${n}">${l}</button>`).join('');
  $$('#schedChips .chipbtn').forEach(b=>b.addEventListener('click',()=>{
    S.steps=+b.dataset.n; S.sched='steps';
    $$('#schedSeg button').forEach(x=>x.classList.toggle('on', x.dataset.s==='steps'));
    renderSched(); renderSamp(); renderGuards(); renderCli(); saveState();
  }));
  $$('#schedSeg button').forEach(b=>b.addEventListener('click',()=>{ S.sched=b.dataset.s; renderSched(); renderSamp(); renderGuards(); renderCli(); saveState(); }));
}
function renderSamp(){ fields('#sampFlds', CTRLS.samp); }
function renderTiers(){
  $('#tierChips').innerHTML = Object.entries(TIERS).map(([k,t])=>
    `<button class="chipbtn ${S.tier===k?'on':''}" data-t="${k}">${t.lbl} Â· crf ${t.crf}</button>`).join('')
    + `<span class="cc">tier sets --crf / --pix-fmt / --quant â€” CLI-only</span>`;
  $$('#tierChips .chipbtn').forEach(b=>b.addEventListener('click',()=>{
    const t=TIERS[b.dataset.t];
    S.tier=b.dataset.t; S.crf=t.crf; S.pix=t.pix; S.vaeDec=t.vaeDec; S.attn=t.attn;
    renderTiers(); renderTiles(); renderSamp(); renderTier(); renderGuards(); renderCli(); saveState();
  }));
  fields('#tierFlds', CTRLS.tier);
}
function renderTier(){ fields('#tierFlds', CTRLS.tier); }
function renderAdv(){
  fields('#winFlds', CTRLS.win);
  fields('#refFlds', CTRLS.refC);
  fields('#condFlds', CTRLS.cond);
  fields('#loraFlds', CTRLS.lora);
}

function fields(sel, list){
  const host=$(sel);
  host.innerHTML = list.filter(c=>!c.when || c.when(S)).map(c=>{
    const v=S[c.k];
    const via = c.via==='http' ? ' Â· â†’ HTTP body' : ' Â· CLI-only (not sent over HTTP)';
    const fl = c.flag ? `<div class="fl">${escapeHtml(c.flag+via)}</div>` : '';
    if (c.t==='range')
      return `<div class="fld"><label>${c.label}<span class="v">${v}</span></label>
        <input type="range" data-k="${c.k}" min="${c.min}" max="${c.max}" step="${c.step}" value="${v}">${fl}</div>`;
    if (c.t==='number')
      return `<div class="fld"><label>${c.label}<span class="v" data-num="${c.k}">${v}</span></label>
        <input type="number" data-k="${c.k}" min="${c.min}" max="${c.max}" step="${c.step||1}" value="${v}">${fl}</div>`;
    if (c.t==='select')
      return `<div class="fld"><label>${c.label}</label>
        <select data-k="${c.k}">${c.opts.map(o=>`<option value="${o}" ${String(o)===String(v)?'selected':''}>${o===''?'off (default)':o}</option>`).join('')}</select>${fl}</div>`;
    if (c.t==='check')
      return `<div class="fld"><label>${c.label}</label>
        <select data-k="${c.k}"><option value="" ${!v?'selected':''}>off</option><option value="1" ${v?'selected':''}>on</option></select>${fl}</div>`;
    if (c.t==='text')
      return `<div class="fld"><label>${c.label}</label>
        <input type="text" data-k="${c.k}" value="${escapeHtml(String(v))}" placeholder="${c.ph||''}">${fl}</div>`;
    return '';
  }).join('');
  $$(sel+' [data-k]').forEach(el=>{
    const k=el.dataset.k;
    const apply=()=>{ const raw=el.value;
      S[k] = (el.type==='range'||el.type==='number') ? (raw===''?'':+raw) : raw;
      const numLab=$$('[data-num="'+k+'"]')[0]; if(numLab) numLab.textContent=S[k];
      const lab=el.parentElement.querySelector('label .v'); if(lab&&el.type==='range') lab.textContent=S[k];
      renderSamp(); renderGuards(); renderCli(); saveState();
    };
    el.addEventListener(el.type==='range'?'input':'change', apply);
  });
}

function renderGuards(){
  const g=[]; const m=MODES[S.mode]; const c=ckptFor(S.mode);
  if(!ENG_UP) g.push(['block','off','Engine is not answering /livez â€” click â€œStart engineâ€ in the header (sidecar /start) or run tela-hub.bat. Generate is disabled until GET /livez is ok.']);
  if(!c) g.push(['block','404','No '+m.tab+' checkpoint in /v1/models (match "'+m.match+'") â€” this mode tab is disabled.']);
  if(m.ref.min===1 && !S.refs.length) g.push(['block','ref', m.tab+' needs â‰¥1 reference photo â€” '+m.ref.note]);
  if(S.refs.length>1) g.push(['info','1','HTTP takes exactly one input_reference per job â€” photo 1 is sent; photos 2+ stay on the CLI line (--ref repeats).']);
  if(S.mode==='t2va' && S.refs.length) g.push(['warn','t2va','T2VA must NOT send a reference â€” the attached photo will still be sent as input_reference unless removed.']);
  if(S.sched==='knots') g.push(['info','cli','--knots is CLI-only: the HTTP body carries only --steps. The knots you craft appear in the copied command, not in the running job.']);
  if(S.crf===0) g.push(['warn','crf','--crf 0 makes the mp4 lossless Â· output size explodes and the encode slows. CLI-only anyway.']);
  if(S.mp>=2 && S.frames>124 && m.media==='video') g.push(['warn','mem','MP â‰¥2 and frames >124 â€” that path was OOM every time. Add --window-frames 80 (CLI) or drop frames (body).']);
  if(S.mode==='h3image' && S.steps<8) g.push(['info','steps','below ~8 steps on H3-Image, text legibility is inconsistent.']);
  if(S.wf && S.mode==='h3image') g.push(['info','win','windowing does nothing for frames:1 image mode.']);
  $('#guards').innerHTML=g.map(([k,tag,txt])=>`<div class="guard ${k}"><b>${tag}</b><span>${txt}</span></div>`).join('')
    || '<div class="guard ok"><b>ready</b><span>No pre-flight violations. '+shortCkpt()+'</span></div>';
  $('#goBtn').disabled = g.some(x=>x[0]==='block') || S.busy;
  $('#stopBtn').disabled = !S.busy;
}

function cliTokens(){
  const m=MODES[S.mode]; const c=ckptFor(S.mode); const out=[];
  const q=t=>/\s/.test(String(t))?('"'+t+'"'):String(t);
  out.push('tela','render', q(S.prompt||m.prompt));
  if(S.refs.length) out.push('--ref', q(S.refs[0].name));
  out.push('--size', sizeWH(S.mp).W+'x'+sizeWH(S.mp).H);
  if(m.media==='video'){ out.push('--frames', String(S.frames), '--audio', S.audio); }
  else { out.push('--frames','1','--image-vae','auto'); }
  if(S.sched==='steps') out.push('--steps', String(S.steps)); else out.push('--knots', q(S.knots));
  out.push('--sampler', S.sampler||'res_multistep');
  out.push('--cfg', String(S.cfg));
  if(S.shift!=='') out.push('--shift', String(S.shift));
  out.push('--seed', String(S.seed));
  if(S.preset) out.push('--preset', S.preset);
  const lp=loraPick();
  if(lp||S.loraStr!==1||S.loraMode!=='fold') out.push('--lora', q(lp?fname(lp):'<lora.safetensors>')+':'+S.loraStr+':'+S.loraMode);
  out.push('--checkpoint', q(modelsDir()+'\\'+(c?c.id:'<checkpoint>.safetensors')));
  const te=tePick(); if(te) out.push('--text-encoder', q(modelsDir()+'\\'+fname(te)));
  const quant=['dit='+S.dit]; if(S.attn)quant.push(S.attn); if(m.media==='video'&&S.vaeDec)quant.push('vae-video-dec='+S.vaeDec); quant.push('text='+S.textQ);
  out.push('--quant', quant.join(','));
  if(S.wf) out.push('--window-frames',String(S.wf),'--window-overlap',String(S.wo),'--window-rope',S.rope,'--window-blend',S.blend);
  if(S.refTok!=='full') out.push('--ref-frames',S.refTok);
  if(S.refCache!=='auto') out.push('--ref-cache',S.refCache);
  if(S.refVlm!=='off') out.push('--ref-vlm',S.refVlm);
  if(S.refmod) out.push('--refmod',S.refmod);
  if(S.denoise) out.push('--denoise',S.denoise);
  if(S.canvas) out.push('--canvas',S.canvas);
  if(S.mask) out.push('--mask',q(S.mask));
  if(S.shots) out.push('--shots',S.shots);
  if(S.kf) out.push('--keyframes',S.kf);
  if(S.upscale!=='off') out.push('--upscaler',S.upscale);
  if(S.dial) out.push('--dial',S.dial);
  if(S.remake!=='off') out.push('--remake',S.remake);
  if(S.crf!==16) out.push('--crf',String(S.crf));
  if(S.pix!=='yuv420p') out.push('--pix-fmt',S.pix);
  if(S.preview!=='auto') out.push('--preview',S.preview);
  out.push('--name',S.name);
  out.push('-o', 'C:\\AI\\tela\\output\\'+S.name.replace('{mode}',S.mode).replace('{seed}',String(S.seed)));
  return out;
}
function renderCli(){
  const t=cliTokens();
  $('#cliLine').innerHTML = t.map(x=>escapeHtml(x)).join(' ')
    + ' <span class="dim"># the job runs via POST :8765/v1/videos â€” only prompt, size, frames, seed, audio, steps, cfg, model, input_reference cross HTTP; CLI-only flags above are NOT sent. Ref paths are file names â€” save the photo first.</span>';
  return t;
}

/* ---- the exact HTTP body this page sends ---- */
function jsonBody(){
  const m=MODES[S.mode]; const c=ckptFor(S.mode); const b={};
  b.prompt = S.prompt || m.prompt;
  if(c) b.model = c.id;
  const {W,H}=sizeWH(S.mp); b.size = W+'x'+H;
  if(m.media==='video'){ b.frames=S.frames; b.audio=S.audio; } else { b.frames=1; }
  b.steps = S.steps;
  b.cfg = S.cfg;
  b.seed = S.seed;
  if(S.refs.length) b.input_reference = S.refs[0].dataUrl;
  return b;
}

function renderStages(active, done){
  $('#stages').innerHTML = STAGES.map(s=>{
    const d=doneTimes[s];
    const cls = s===active?'st on':(done.indexOf(s)>=0?'st done':'st');
    return `<div class="${cls}" ${s===active?'style="--p:45%"':''}>${s}<span class="ms">${fmtMs(d)}</span></div>`;
  }).join('');
}
function setBar(){
  const j=S.lastJob||{};
  let w;
  if(j.progress!=null && isFinite(+j.progress)) w=Math.max(0,Math.min(100,+j.progress));
  else {
    let last=-1; STAGES.forEach((st,i)=>{ if(doneTimes[st]!=null) last=i; });
    if(S.stageActive) last=Math.max(last, STAGES.indexOf(S.stageActive));
    w = last>=0 ? Math.min(95,(last+1)*19) : (S.busy?3:0);
  }
  $('#barFill').style.width=w+'%';
}
function renderEstimate(){
  const e=$('#est');
  if(S.busy){
    const j=S.lastJob||{};
    e.innerHTML='<span>job '+escapeHtml(String(S.jobId||''))+' Â· '+(j.status||'')+'</span><span>'+(j.elapsed_s!=null?Math.round(j.elapsed_s)+' s elapsed':'waiting for first pollâ€¦')+'</span>';
    return;
  }
  if(HEALTH){
    const r=HEALTH.residency||{};
    e.innerHTML='<span>queue <b>'+(HEALTH.jobs_queued??0)+'</b> Â· running <b>'+(HEALTH.jobs_in_progress??0)+'</b> Â· renders <b>'+(HEALTH.renders??0)+'</b></span>'
      +'<span>aux tier '+(r.aux_tier||'?')+(r.aux_resident?' (resident)':'')+' Â· vram total '+(HEALTH.vram_total_mb/1024).toFixed(1)+' GB</span>';
  } else e.innerHTML='<span>engine offline</span><span>/health has no queue stats</span>';
}

/* ---- history + A/B â€” engine jobs (GET /v1/videos) merged with sidecar disk files ---- */
async function refreshOutputs(silent){
  await refreshJobs();
  const d=await jget(HUB+'/outputs');
  if(d&&Array.isArray(d.files)) OUTPUTS=d.files; else if(!silent) logSidecar();
  renderHist(); renderCompare();
}
async function refreshJobs(){
  if(!ENG_UP){ JOBS=[]; return; }
  const d=await jget(ENGINE+'/v1/videos');
  const arr=(d&&Array.isArray(d.data))?d.data:[];
  JOBS=arr.filter(j=>String(j.status)==='completed')
          .sort((a,b)=>(+b.completed_at||+b.created_at||0)-(+a.completed_at||+a.created_at||0)).slice(0,12);
}
/* One normalised shape for both sources. An engine copy lives in %TEMP%\tela_serve_<pid>_* and is
   served by GET /v1/videos/<id>/content (~1 h TTL); a disk copy is a file the sidecar streams. */
function HIST(){
  const eng=JOBS.map(j=>({ key:'eng:'+j.id, src:'engine', kind:'video', name:j.id+'.mp4', id:j.id, i:null,
    url:ENGINE+'/v1/videos/'+j.id+'/content', bytes:0, when:j.completed_at||j.created_at||null,
    meta:(j.size||(j.width+'x'+j.height))+(j.frames!=null?(' Â· '+j.frames+' fr'):'')+(j.seconds?(' Â· '+j.seconds+' s'):'')+(j.elapsed_s!=null?(' Â· '+Math.round(j.elapsed_s)+' s render'):'') }));
  const disk=OUTPUTS.map(f=>({ key:'disk:'+f.name, src:'disk', kind:f.kind||'video', name:f.name, id:null, i:f.i,
    url:HUB+'/outputs/file?i='+f.i, bytes:+f.size_bytes||+f.bytes||0, when:f.mtime, meta:'on disk' }));
  return eng.concat(disk);
}
function outThumb(it){
  if(it.kind==='image') return `<img src="${it.url}" alt="">`;
  return `<video src="${it.url}" muted preload="metadata" playsinline style="display:block;width:100%;height:46px;object-fit:cover;background:#0a0d10"></video>`;
}
function renderHist(){
  const H=HIST();
  $('#hist').innerHTML=H.map((it,n)=>
    `<div class="hcard ${S.sel.includes(it.key)?'sel':''}" data-n="${n}" title="${escapeHtml(it.name)}">
      ${outThumb(it)}
      <div class="m">${escapeHtml(it.name)}<br>${(it.bytes?fmtBytes(it.bytes)+' Â· ':'')}${it.meta?it.meta+' Â· ':''}${it.src} Â· ${fmtTime(it.when)}</div>
    </div>`).join('') || '<div class="note">No outputs yet â€” engine /v1/videos and sidecar /outputs are both empty.</div>';
  $$('#hist .hcard').forEach(c=>c.addEventListener('click',()=>{
    const it=HIST()[+c.dataset.n]; if(!it) return;
    openOut(it);
    if(S.sel.includes(it.key)) S.sel=S.sel.filter(x=>x!==it.key);
    else { S.sel.push(it.key); if(S.sel.length>2) S.sel=S.sel.slice(-2); }
    renderHist(); renderCompare(); saveState();
  }));
}
function renderCompare(){
  const picked=HIST().filter(it=>S.sel.includes(it.key));
  $('#cmpBtn').textContent='Compare '+Math.min(picked.length,2);
  if(picked.length!==2){ $('#cmp').classList.remove('on'); $('#cmp').innerHTML=''; return; }
  const [a,b]=picked;
  const big=it=> it.kind==='image'
      ? `<img src="${it.url}" alt="">`
      : `<video src="${it.url}" controls muted preload="metadata" playsinline style="width:100%;border-radius:6px;display:block;background:#0a0d10"></video>`;
  const act=it=> it.src==='disk'
      ? `<button class="link" data-open="${it.i}">Reveal</button>`
      : `<a class="link" href="${it.url}" download="${escapeHtml(it.name)}">Save mp4</a> Â· engine copy expires ~1 h after completion`;
  $('#cmp').classList.add('on');
  $('#cmp').innerHTML=`<div class="grid2"><div>${big(a)}<div class="d">A Â· ${escapeHtml(a.name)}<br>${(a.bytes?fmtBytes(a.bytes)+' Â· ':'')+fmtTime(a.when)}<br>${act(a)}</div></div>
    <div>${big(b)}<div class="d">B Â· ${escapeHtml(b.name)}<br>${(b.bytes?fmtBytes(b.bytes)+' Â· ':'')+fmtTime(b.when)}<br>${act(b)}</div></div></div>`;
  $$('#cmp .link').forEach(x=>{ if(x.tagName==='BUTTON') x.addEventListener('click',()=>revealAt(+x.dataset.open)); });
}
function openOut(it){
  S.curOut={key:it.key, src:it.src, i:it.i};
  openInPlayer(it.url, it.kind==='image'?'image':'video', it.name);
}
function openInPlayer(url, kind, label){
  const v=$('#frame'), im=$('#frameImg');
  if(kind==='image'){ v.style.display='none'; v.removeAttribute('src'); v.load(); im.style.display='block'; im.src=url; }
  else { im.style.display='none'; im.removeAttribute('src'); v.style.display='block'; v.src=url; const pr=v.play(); if(pr&&pr.catch) pr.catch(()=>{}); }
  $('#pvBadge').textContent=label||'player';
}
async function revealAt(i){
  if(i==null){ logLine('<span class="bad">reveal</span>  no output selected â€” open one from the history first.'); return; }
  const d=await jget(HUB+'/outputs/open?i='+i);
  if(!d){ logSidecar(); return; }
  logLine('reveal  /outputs/open?i='+i+' Â· shown in Explorer');
}

/* ---- status chip / header wiring ---- */
async function refreshStatus(){
  HUBZ=await jget(HUB+'/healthz'); LIVEZ=await jget(ENGINE+'/livez');
  if(HUBZ && HUBZ.default_profile && PROFILES[HUBZ.default_profile] && !S.profileSaved){
    S.profile=HUBZ.default_profile; S.profileSaved=true; S.tePickIdx=0; $('#profile').value=S.profile;
    logLine('profile  launcher default <b>'+PROFILES[S.profile].name+'</b> (GET /healthz â†’ default_profile)');
  }
  const h=await jget(ENGINE+'/health');
  if(h && h.ok!==false) HEALTH=h; else if(!LIVEZ||!LIVEZ.alive) HEALTH=null;
  ENG_UP=!!(LIVEZ&&LIVEZ.alive)||!!(HEALTH&&HEALTH.ok);
  HUB_DOWN=!(HUBZ&&HUBZ.ok);
  if(HUB_DOWN && prevHubDown!==true) logSidecar();
  if(!HUB_DOWN) LOGWARNED=false;
  prevHubDown=HUB_DOWN;
  $('#engDot').className='dot '+(ENG_UP?'ok':((HUBZ&&HUBZ.serve_up)?'warn':'off'));
  $('#engVer').textContent=(HEALTH&&HEALTH.version)||'â€”';
  $('#engBuild').textContent=ENG_UP?((HEALTH&&HEALTH.gpu)||':8765'):((DOCTOR&&DOCTOR.build&&DOCTOR.build.cuda_toolkit)?('down Â· build '+DOCTOR.build.cuda_toolkit):':8765 down');
  $('#engMode').innerHTML = ENG_UP
    ? `<span class="dot ok"></span><b>:8765</b> resident Â· <span id="engStackTxt">${escapeHtml(shortCkpt())}</span>`
    : (HUB_DOWN ? `<span class="dot off"></span>sidecar offline Â· start tela-hub.bat`
                : `<span class="dot warn"></span>sidecar up Â· engine offline`);
  $('#startBtn').disabled=HUB_DOWN;
  $('#killBtn').disabled=HUB_DOWN;
  $('#freeBtn').disabled=!ENG_UP;
  renderMeters(); renderGuards(); renderEstimate();
}
async function refreshDisk(){
  const d=await jget(HUB+'/disk');
  if(d && typeof d==='object' && (d.ram_total_mb!=null||d.disk_free_bytes!=null)) DISK=d;
  const drive=(DISK&&DISK.spill_dir)?String(DISK.spill_dir).slice(0,1)+':':'C:';
  $('#diskChip').innerHTML='<b id="diskFree">'+(DISK&&DISK.disk_free_bytes!=null?fmtBytes(DISK.disk_free_bytes):'â€”')+'</b> free on '+drive;
  renderMeters(); renderPreflight();
}
async function refreshModels(){
  const d=await jget(ENGINE+'/v1/models');
  MODEL_LIST=(d&&Array.isArray(d.data))?d.data:[];
  if(!d) logLine('<span class="bad">api</span>    GET /v1/models failed â€” engine down? Mode tabs disabled.');
  else logLine('api     /v1/models Â· '+MODEL_LIST.length+' checkpoints: '+MODEL_LIST.map(m=>escapeHtml(String(m.id).replace(/\.safetensors$/i,''))).join(', '));
  renderTabs(); renderStack(); renderPreflight(); renderGuards(); renderCli();
}
async function refreshDoctor(){
  DOCTOR=await jget(HUB+'/doctor');
  if(!DOCTOR) logSidecar(); else LOGWARNED=false;
  renderInventory(); renderPreflight(); renderMeters(); renderPrompt(); renderStack();
}

/* ---- log + perf + job pollers ---- */
async function pollLog(){
  const d=await jget(HUB+'/log?since='+LOGCUR);
  if(!d||!Array.isArray(d.lines)){ logSidecar(); return; }
  LOGWARNED=false; simBadge('live Â· /log :8790');
  LOGCUR=(d.next!=null)?d.next:((d.total!=null)?d.total:LOGCUR);
  let lines=d.lines; if(lines.length>120) lines=lines.slice(-120);
  lines.forEach(logRaw);
}
function stageForEvent(evm){
  const s=String(evm||'').toLowerCase();
  if(/dit_load|checkpoint|preload|resident/.test(s)) return 'load';
  if(/(text|ref|prompt)_encode/.test(s)) return 'encode';
  if(/sample|schedul|step/.test(s)) return 'sample';
  if(/vae|decode/.test(s)) return 'decode';
  if(/encode_out|mp4|codec|save|write|done/.test(s)) return 'save';
  return null;
}
function handlePerf(ev){
  const kv=ev.kv||{}; const raw=String(ev.raw||'');
  const evm=(raw.match(/event=([a-z0-9_]+)/i)||[])[1]||ev.kind||'';
  const st=stageForEvent(evm);
  let ms=+(kv.ms||kv.t_ms||kv.elapsed_ms||0);
  if(!ms){ const m2=raw.match(/ms=([0-9.]+)/); if(m2) ms=+m2[1]; }
  if(!st) return;
  if(ms) doneTimes[st]=Math.max(doneTimes[st]||0, ms);
  if(st!=='save'){ S.stageActive = st; }
  const done=STAGES.filter(x=>doneTimes[x]!=null && STAGES.indexOf(x)<STAGES.indexOf(st));
  renderStages(S.stageActive, done);
  if(evm==='done'||ev.kind==='done'){ doneTimes.save=doneTimes.save||0; S.stageActive=null; renderStages(null, STAGES); }
  setBar();
}
async function pollPerf(){
  const d=await jget(HUB+'/perf');
  if(!d||!Array.isArray(d.events)) return;
  d.events.forEach(ev=>{
    if(!ev) return;
    const key=String(ev.raw||'')+'|'+String(ev.kind||'')+'|'+JSON.stringify(ev.kv||{});
    if(PERF_SEEN.has(key)) return;
    PERF_SEEN.add(key); if(PERF_SEEN.size>PERF_SEEN_SIZE) PERF_SEEN.clear();
    handlePerf(ev);
  });
}

/* ---- job flow ---- */
async function run(){
  if(S.busy) return;
  const body=jsonBody();
  const refBytes=body.input_reference?Math.round(body.input_reference.length*3/4/1024):0;
  logLine('<b>queue</b>  POST :8765/v1/videos Â· model='+(body.model||'?')+' size='+body.size+' frames='+body.frames+' steps='+body.steps+' cfg='+body.cfg+' seed='+body.seed+(body.input_reference?(' input_reference='+S.refs[0].name+' ('+refBytes+' kB data URI)'):''));
  if(refBytes>6000) logLine('<span class="bad">ref</span>    input_reference is '+refBytes+' kB as a data URI â€” the engine may reject it; use a smaller photo.');
  let r=null,j=null;
  try{
    r=await fetch(ENGINE+'/v1/videos',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
    j=await r.json().catch(()=>null);
  }catch(e){ logLine('<span class="bad">http</span>  POST /v1/videos failed: '+escapeHtml(e.message)+' â€” is :8765 up?'); return; }
  if(!r.ok){
    const err=(j&&j.error)?j.error:j;
    logLine('<span class="bad">fail</span>  HTTP '+r.status+' Â· '+escapeHtml(JSON.stringify(err)));
    $('#progL').textContent='rejected by engine';
    return;
  }
  const id=j&&(j.id||j.video_id||(j.video&&j.video.id));
  if(!id){ logLine('<span class="bad">fail</span>  no job id in response: '+escapeHtml(JSON.stringify(j))); return; }
  S.jobId=id; S.busy=true; S.jobStartTs=Date.now(); S.lastJob=null;
  doneTimes={}; S.stageActive=null; PERF_SEEN.clear();
  $('#progL').textContent='queued';
  logLine('job     id='+id+' Â· polling GET /v1/videos/'+id+' every 1.5 s Â· DELETE cannot cancel an in-flight job');
  setBusyUI(); startJobPoll(); saveState();
}
function setBusyUI(){
  $('#stopBtn').disabled = !S.busy;
  renderGuards(); // recomputes goBtn.disabled from block guards + S.busy
}
function startJobPoll(){ stopJobPoll(); jobTimer=setInterval(pollJob,1500); }
function stopJobPoll(){ if(jobTimer){ clearInterval(jobTimer); jobTimer=null; } }
async function pollJob(){
  if(!S.jobId) return;
  let j=null;
  try{ const r=await fetch(ENGINE+'/v1/videos/'+S.jobId); j=await r.json().catch(()=>null); }catch(e){ return; }
  if(!j||typeof j!=='object') return;
  S.lastJob=j;
  const st=String(j.status||'');
  setBar();
  $('#progR').textContent=(j.elapsed_s!=null)?('elapsed '+Math.round(j.elapsed_s)+' s'):'â€”';
  if(st==='queued'||st==='in_progress'||st==='processing'){
    if(!S.busy){ S.busy=true; setBusyUI(); }
    $('#progL').textContent=st+(S.stageActive?(' Â· '+S.stageActive):'')+(j.progress!=null?(' Â· '+Math.round(+j.progress)+'%'):'');
    renderEstimate();
  } else if(st==='completed'){
    finishJob(j);
  } else if(st==='failed'){
    failJob(j);
  }
}
async function finishJob(j){
  stopJobPoll();
  S.busy=false; S.stageActive=null; doneTimes.save=doneTimes.save||0;
  renderStages(null,STAGES); $('#barFill').style.width='100%'; $('#progL').textContent='complete';
  const el=(j.elapsed_s!=null)?Math.round(j.elapsed_s):Math.round((Date.now()-S.jobStartTs)/1000);
  logLine('<b>done</b>  job '+escapeHtml(String(S.jobId))+' Â· '+el+' s Â· playing GET /v1/videos/'+escapeHtml(String(S.jobId))+'/content');
  openInPlayer(ENGINE+'/v1/videos/'+S.jobId+'/content','video','job '+S.jobId);
  S.jobId=null; S.curOut=null; setBusyUI(); renderEstimate(); saveState();
  await refreshOutputs(true);
  const H0=HIST(); if(H0.length) S.curOut={key:H0[0].key, src:H0[0].src, i:H0[0].i};
}
function failJob(j){
  stopJobPoll();
  S.busy=false; S.jobId=null; setBusyUI(); renderEstimate();
  $('#barFill').style.width='0'; $('#progL').textContent='failed';
  const err=(j&&j.error)?j.error:j;
  logLine('<span class="bad">fail</span>  job failed Â· '+escapeHtml(JSON.stringify(err)));
  saveState();
}
async function killEngine(){
  const d=await jget(HUB+'/stop');
  if(!d){ logSidecar(); return; }
  logLine('<b>kill</b>  sidecar /stop Â· engine process stopped â€” there is no in-flight cancel; DELETE /v1/videos only clears queued/failed/completed jobs');
  stopJobPoll(); S.busy=false; S.jobId=null; S.lastJob=null; setBusyUI(); renderEstimate();
  refreshStatus(); saveState();
}

/* ---- modal (flag audit + POST body viewer) ---- */
function showModal(title, lead, inner){
  $('#auditModal h2').textContent=title;
  $('#auditModal .lead').innerHTML=lead;
  $('#auditTable').innerHTML=inner;
  $('#auditModal').classList.add('on');
}
function openAudit(){
  const pill=t=>`<span class="pill ${t[1]}">${t[0]}</span>`;
  const rows=[
    ['mode tabs FL2VA/Ref2VA/T2VA/H3-Image','GET /v1/models â†’ body key <code>model</code>','r','HTTP body'],
    ['prompt textarea','body key <code>prompt</code>','r','HTTP body'],
    ['reference photo #1','body key <code>input_reference</code> (data URI)','r','HTTP body'],
    ['aspect + megapixels','body key <code>size</code> (WxH) Â· CLI <code>--size</code>','r','HTTP body'],
    ['frames','body key <code>frames</code> Â· CLI <code>--frames</code>','r','HTTP body'],
    ['steps chips / steps field','body key <code>steps</code> Â· CLI <code>--steps</code>','r','HTTP body'],
    ['knots field','CLI <code>--knots</code> only','p','CLI-only'],
    ['cfg / seed / audio','body keys <code>cfg</code> <code>seed</code> <code>audio</code>','r','HTTP body'],
    ['sampler','CLI <code>--sampler</code> only','p','CLI-only'],
    ['shift','CLI <code>--shift</code> only','p','CLI-only'],
    ['preset chips','CLI <code>--preset</code> only Â· list from GET /doctor assets.presets','p','CLI-only'],
    ['quality tier (dit/attn/vae/text quant, preview)','CLI <code>--quant</code>, <code>--preview</code>','p','CLI-only'],
    ['crf / pixel format / output name','CLI <code>--crf --pix-fmt --name</code>','p','CLI-only'],
    ['windowing / ref internals / cond / LoRA / dials','CLI <code>--window-* --ref-* --mask --denoise --controlnet --lora --dial â€¦</code>','p','CLI-only'],
    ['memory meters','GET /health + GET /disk (sidecar)','r','read endpoint'],
    ['stack rail / weights inventory','GET /v1/models + GET /doctor (sidecar)','r','read endpoint'],
    ['preflight panel','GET /disk + /health + /doctor.spill','r','read endpoint'],
    ['engine log panel','GET /log?since=n (sidecar) Â· 1 s while rendering, 5 s idle','r','read endpoint'],
    ['stage timings strip','GET /perf (sidecar) â€” dit_load / schedule / codecs / done','r','read endpoint'],
    ['history / thumbs / A/B','GET /outputs, GET /outputs/file?i=N, GET /outputs/open?i=N','r','read endpoint'],
    ['Start engine / Kill process','GET /start?profile=â€¦ Â· GET /stop (sidecar) Â· chip from GET /healthz','r','sidecar control'],
    ['Free VRAM','POST /free (engine)','r','engine control'],
    ['Size rule','W and H in <code>size</code> must each be a positive multiple of 32 â€” verified live: 480x272 rejected, 480x288 rendered in 22 s','r','HTTP body'],
    ['Keeping output','a serve job is written to <code>%TEMP%\\tela_serve_&lt;pid&gt;_*</code> and served by <code>GET /v1/videos/&lt;id&gt;/content</code> until <code>expires_at</code> (~1 h); sidecar <code>/outputs</code> only lists the output dir','r','read-only'],
    ['Kill semantics','DELETE /v1/videos/&lt;id&gt; clears only queued/failed/completed â€” no in-flight cancel','n','read-only'],
    ['negative prompt','no such flag in tela 0.5.20 â€” not exposed','n','not exposed'],
    ['fps','no fps flag in 0.5.20 â€” engine default (24) â€” not exposed','n','not exposed']
  ];
  showModal('Flag audit â€” live page',
    'Every control in this page and the endpoint or flag behind it. <span class="pill r">HTTP body</span> = actually sent in the POST. <span class="pill p">CLI-only</span> = appears only in the copied <code>tela render</code> command; the HTTP body cannot carry it. <span class="pill n">not exposed</span> = does not exist in the installed build, so there is no control for it.',
    '<tr><th>Control</th><th>Endpoint / flag</th><th>State</th></tr>'+
    rows.map(r=>`<tr><td>${r[0]}</td><td class="c">${r[1]}</td><td><span class="pill ${r[2]}">${r[3]}</span></td></tr>`).join(''));
}
function openJson(){
  const b=jsonBody();
  const shown=Object.assign({},b);
  const refKb=b.input_reference?Math.round(b.input_reference.length*3/4/1024):0;
  if(shown.input_reference) shown.input_reference='<data-URI of '+S.refs[0].name+' Â· '+refKb+' kB Â· abbreviated here for readability>';
  showModal('POST body â€” exactly what this page sends',
    '<code>POST '+ENGINE+'/v1/videos</code> Â· <code>Content-Type: application/json</code>. Only keys with a value are sent; everything else the page shows is CLI-only. This is the body the Generate button posts, with <code>input_reference</code> shortened for display only.',
    '<tr><td><code style="white-space:pre-wrap;font:12px var(--mono);color:var(--tx)">'+escapeHtml(JSON.stringify(shown,null,2))+'</code></td></tr>');
}

/* ---- persistence ---- */
const PERSIST_KEYS=['mode','profile','prompt','aspect','mp','frames','steps','knots','sched','cfg','audio','sampler','crf','pix','name','dit','attn','vaeDec','textQ','preview','tier','wf','wo','rope','blend','refTok','refCache','refVlm','upscale','loraStr','loraMode','remake','preset','seed'];
function saveState(){
  try{
    const o={};
    PERSIST_KEYS.forEach(k=>{ o[k]=S[k]; });
    o.sel=S.sel; o.jobId=S.jobId;
    localStorage.setItem(LS_KEY, JSON.stringify(o));
  }catch(e){}
}
function loadState(){
  let o=null;
  try{ o=JSON.parse(localStorage.getItem(LS_KEY)||'null'); }catch(e){}
  if(!o||typeof o!=='object') return;
  PERSIST_KEYS.forEach(k=>{
    if(!(k in o)) return;
    const cur=S[k]; const v=o[k];
    if(typeof cur==='number'){ if(typeof v==='number'&&isFinite(v)) S[k]=v; }
    else if(typeof cur==='string'){ if(typeof v==='string') S[k]=v; }
    else if(typeof cur==='boolean'){ if(typeof v==='boolean') S[k]=v; }
    else S[k]=v;
  });
  if(!MODES[S.mode]) S.mode='fl2va';
  if(!PROFILES[S.profile]) S.profile='dedicated';
  S.profileSaved = (typeof o.profile==='string' && !!PROFILES[o.profile]);
  if(Array.isArray(o.sel)) S.sel=o.sel.filter(x=>typeof x==='string');
  if(typeof o.jobId==='string'||typeof o.jobId==='number') S.jobId=o.jobId;
  $('#profile').value=S.profile;
}

/* ---- audit table data (kept from the mock; rebuilt live) ---- */
function renderAudit(){}

/* ============ boot ============ */
function renderAll(){
  renderMeters(); renderStack(); renderInventory(); renderPreflight();
  renderTabs(); renderPrompt(); renderTiles(); renderSched(); renderSamp(); renderTiers(); renderAdv();
  renderGuards(); renderCli(); renderEstimate(); renderHist(); renderCompare(); renderStages(null,[]);
}

function bindStatic(){
  $('#prompt').addEventListener('input',e=>{ S.prompt=e.target.value; $('#tokCount').textContent=S.prompt.length+' chars'; renderGuards(); renderCli(); saveState(); });
  $('#profile').addEventListener('change',e=>{
    S.profile=e.target.value; S.tePickIdx=0;
    logLine('profile  <b>'+PROFILES[S.profile].name+'</b> Â· ram-budget '+PROFILES[S.profile].ramGi+' GB â€” preflight re-checked; /start?profile='+S.profile);
    renderMeters(); renderPreflight(); renderStack(); renderCli(); saveState();
  });
  $('#refFile').addEventListener('change',e=>{
    Array.from(e.target.files||[]).forEach(f=>{
      if(!/^image\//.test(f.type||'')) return;
      if(S.refs.length>=3){ logLine('<span class="bad">ref</span>    cap is 3 photos â€” â€œ'+escapeHtml(f.name)+'â€ not added'); return; }
      const rd=new FileReader();
      rd.onload=()=>{ S.refs.push({name:f.name, dataUrl:String(rd.result)});
        logLine('ref      '+escapeHtml(f.name)+' Â· '+(f.size/1024).toFixed(0)+' kB Â· photo 1 becomes input_reference over HTTP (one per job)');
        renderPrompt(); renderGuards(); renderCli(); saveState(); };
      rd.onerror=()=>logLine('<span class="bad">ref</span>    FileReader failed for '+escapeHtml(f.name));
      rd.readAsDataURL(f);
    });
    e.target.value='';
  });
  $('#goBtn').addEventListener('click',run);
  $('#stopBtn').addEventListener('click',killEngine);
  $('#killBtn').addEventListener('click',killEngine);
  $('#startBtn').addEventListener('click',async()=>{
    const d=await jget(HUB+'/start?profile='+S.profile);
    if(!d){ logSidecar(); return; }
    LOGWARNED=false;
    if(d.ok===false) logLine('<span class="bad">start</span>  '+(d.error||'failed')+(d.pid?(' Â· pid '+d.pid):''));
    else logLine('<b>start</b>  profile='+S.profile+(d.pid?(' Â· pid '+d.pid):'')+' Â· waiting for GET /livez');
    if(d.warning) logLine('<span class="perf">start</span>  warning: '+escapeHtml(d.warning));
    setTimeout(async()=>{ await refreshStatus(); await refreshModels(); await refreshDoctor(); },2500);
  });
  $('#freeBtn').addEventListener('click',async()=>{
    logLine('free     POST /free Â· unloading weights, server stays up');
    try{
      const r=await fetch(ENGINE+'/free',{method:'POST'});
      const j=await r.json().catch(()=>null);
      if(j&&j.ok) logLine('free     vram free now '+((j.vram_free_mb||0)/1024).toFixed(1)+' GB of '+((j.vram_total_mb||0)/1024).toFixed(1)+' GB');
      else logLine('<span class="bad">free</span>   HTTP '+r.status+' '+(j?escapeHtml(JSON.stringify(j)):''));
    }catch(e){ logLine('<span class="bad">free</span>   POST /free failed: '+escapeHtml(e.message)); }
    HEALTH=await jget(ENGINE+'/health')||HEALTH;
    renderMeters(); renderEstimate(); renderPreflight();
  });
  $('#copyBtn').addEventListener('click',async()=>{
    const cmd=cliTokens().join(' ');
    try{ await navigator.clipboard.writeText(cmd); logLine('copy     tela render command copied (CLI-only flags included)'); }
    catch(e){
      const ta=document.createElement('textarea'); ta.value=cmd; document.body.appendChild(ta); ta.select();
      try{ document.execCommand('copy'); logLine('copy     tela render command copied'); }
      catch(e2){ logLine('<span class="bad">copy</span>  clipboard blocked â€” the command is visible in the cli line'); }
      ta.remove();
    }
  });
  $('#jsonBtn').addEventListener('click',openJson);
  $('#auditBtn').addEventListener('click',openAudit);
  $('#auditClose').addEventListener('click',()=>$('#auditModal').classList.remove('on'));
  $('#rescanBtn').addEventListener('click',async()=>{
    logLine('scan     re-reading /v1/models + /doctor + /disk');
    await refreshModels(); await refreshDoctor(); await refreshDisk(); await refreshOutputs(true);
  });
  $('#cmpBtn').addEventListener('click',()=>{ S.sel=[]; renderHist(); renderCompare(); saveState(); });
  $('#revealBtn').addEventListener('click',()=>{
    const H=HIST();
    const it=(S.curOut&&S.curOut.key)?H.find(x=>x.key===S.curOut.key):H[0];
    if(!it){ logLine('<span class="bad">reveal</span>  nothing to reveal â€” engine /v1/videos empty and sidecar /outputs empty or offline.'); return; }
    if(it.src==='disk') revealAt(it.i);
    else { openInPlayer(it.url,'video',it.name); logLine('reveal  engine copy sits in %TEMP%\\tela_serve_<pid>_* and is served by GET /v1/videos/'+escapeHtml(it.id)+'/content â€” pick it in Compare and use Save mp4 to keep it (gone ~1 h after completion).'); }
  });
}

async function boot(){
  await refreshStatus();
  await refreshModels();
  await refreshDoctor();
  await refreshDisk();
  await refreshOutputs(true);
  pollLog(); pollPerf();
  if(S.jobId){
    try{
      const r=await fetch(ENGINE+'/v1/videos/'+S.jobId); const j=await r.json().catch(()=>null);
      if(j && ['queued','in_progress','processing'].includes(String(j.status))){
        S.busy=true; S.jobStartTs=Date.now(); S.lastJob=j;
        logLine('job      resumed tracking id='+escapeHtml(String(S.jobId))+' Â· status='+j.status);
        setBusyUI(); startJobPoll();
      } else S.jobId=null;
    }catch(e){ S.jobId=null; }
  }
  renderAll();
}

let TICK=0;
function startTimers(){
  setInterval(()=>{
    TICK++;
    if(TICK%5===0) refreshStatus();
    if(TICK%15===0) refreshDisk();
    const le=S.busy?1:5;
    if(TICK%le===0) pollLog();
    if(S.busy && TICK%2===0) pollPerf();
  },1000);
}

loadState();
bindStatic();
renderAll();
logLine('hub      live page loaded Â· engine '+ENGINE+' Â· sidecar '+HUB+' Â· no simulated data anywhere');
startTimers();
boot();
