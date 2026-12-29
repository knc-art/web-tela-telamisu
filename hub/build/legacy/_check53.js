/* 1.53 checker — cloned from _check52.js for the 1.53 page (port 8796, PNG logo, info strip removed).
   1.52 checker — Qwen Image 2.1 as the default still-image model, H3-Image still selectable.
   Run: node _check52.js [html] [server]   (exit 0 = all good)

   These are the invariants that actually broke during bring-up, so each one is a real trap:
   the {{TOKEN}} contract, the /prompt envelope, the launch env vars, subfolder:"" and
   never killing a ComfyUI the hub did not start. */
const fs=require('fs'), path=require('path');
const DIR=path.join(__dirname,'..','hub-1.53');
const HTML=process.argv[2]||path.join(DIR,'tela-hub-1.53.html');
const PS=process.argv[3]||path.join(DIR,'tela-hub-1.53-server.ps1');
const WF=path.join(DIR,'qwen21-t2i-workflow.json');
const html=fs.readFileSync(HTML,'utf8');
const ps=fs.readFileSync(PS,'utf8');
let fail=0, group='';
const group_=t=>{group=t;console.log('\n'+t);};
const ck=(name,cond,extra)=>{ if(cond)console.log('  ok   '+name);
  else{fail++;console.log('  FAIL '+name+(extra?'\n       '+extra:''));} };

/* ---------- 1 · workflow template contract ---------- */
group_('1  workflow template uses the {{TOKEN}} contract the server fills');
let wf=null, wfErr='';
try{ wf=fs.readFileSync(WF,'utf8'); }catch(e){ wfErr=e.message; }
ck('template file exists', !!wf, wfErr);
if(wf){
  const wfObj=JSON.parse(wf);
  Object.keys(wfObj).filter(k=>k.startsWith('_')).forEach(k=>delete wfObj[k]);
  const wfBody=JSON.stringify(wfObj);   // {{PLACEHOLDER}} only appears in the _comment prose
  const toks=[...new Set((wfBody.match(/\{\{[A-Z_]+\}\}/g)||[]))].map(s=>s.slice(2,-2)).sort();
  const server=['PROMPT','NEGATIVE_PROMPT','WIDTH','HEIGHT','CFG','SEED','SIGMAS','SAMPLER','FILENAME_PREFIX'].sort();
  ck('every token in the template is one the server fills',
     toks.every(t=>server.includes(t)), 'template='+toks.join(','));
  ck('every token the server fills exists in the template',
     server.every(t=>toks.includes(t)), 'missing='+server.filter(t=>!toks.includes(t)).join(','));
  ck('no stale __TOKEN__ syntax anywhere in the template', !/__[A-Z_]+__/.test(wf));
  let obj=null, perr='';
  try{ obj=JSON.parse(wf); }catch(e){ perr=e.message; }
  ck('template is valid JSON', !!obj, perr);
  if(obj){
    ck('comment keys are top-level only (server strips _* before POST)',
       Object.keys(obj).every(k=>k.startsWith('_')||/^\d+$/.test(k)), Object.keys(obj).join(','));
    const cls=Object.values(obj).map(n=>n.class_type);
    ck('uses UNETLoader + QwenImage21Cache + SamplerCustomAdvanced',
       cls.includes('UNETLoader')&&cls.includes('QwenImage21Cache')&&cls.includes('SamplerCustomAdvanced'));
    const clip=Object.values(obj).find(n=>n.class_type==='CLIPLoader');
    ck('conditioner is qwen3vl_8b (NOT the *_pe_* prompt-enhancer, which renders pure noise)',
       clip&&/qwen3vl_8b_int8_convrot/.test(String(clip.inputs.clip_name||clip.inputs.ckpt_name)),
       clip&&(clip.inputs.clip_name||clip.inputs.ckpt_name));
    ck('CLIP type is qwen_image', clip&&clip.inputs.type==='qwen_image', clip&&clip.inputs.type);
    ck('no *_pe_* prompt-enhancer wired into the graph', !/_pe_|pe_t2i/.test(wf));
  }
}

/* ---------- 2 · server fills it correctly ---------- */
group_('2  server patches the template the way ComfyUI needs');
ck('Get-QwenWorkflow exists', /function Get-QwenWorkflow/.test(ps));
ck('no __TOKEN__ syntax left in the server', !/'__PROMPT__'|__STEPS__/.test(ps));
ck('numeric tokens drop the quotes (ComfyUI wants JSON numbers)',
   ps.includes("Replace('\"' + $k + '\"', [string]$num[$k])"));
ck('_* comment keys stripped before POST', /Name -like '_\*'/.test(ps));
ck('unfilled-hole guard rejects leftover {{ }} tokens',
   ps.includes('unfilled holes') && ps.includes("-match '\\{\\{[A-Z_]+\\}\\}'"));
ck('/prompt is posted as an ENVELOPE {"prompt":{...}}',
   /@\{ prompt = \(\$wf\.json \| ConvertFrom-Json\) \}/.test(ps));
ck('a root-level SaveImage (subfolder:"") does not crash Join-Path',
   /IsNullOrWhiteSpace\(\$sub\)/.test(ps));

/* ---------- 3 · engine launch + ownership ---------- */
group_('3  engine launch env and never kill someone else\'s ComfyUI');
ck('TORCH_CUDA_ARCH_LIST set on the process', /EnvironmentVariables\['TORCH_CUDA_ARCH_LIST'\]/.test(ps));
ck('PYTORCH_CUDA_ALLOC_CONF set', /EnvironmentVariables\['PYTORCH_CUDA_ALLOC_CONF'\]/.test(ps));
ck('env set on the process, not inside the cmd line (quotes break cmd)',
   !/set "TORCH_CUDA_ARCH_LIST/.test(ps));
ck('ownership tracked in this process, not a stale pid file', /\$ComfyOwnedPid = 0/.test(ps)&&/\$script:ComfyOwnedPid = \[int\]\$p\.Id/.test(ps));
ck('Stop-ComfyEngine kills only what it owns', /if \(\$script:ComfyOwnedPid -gt 0\)/.test(ps));
ck('adopt path never spawns a second engine', /attached to an existing ComfyUI/.test(ps));
ck('H3 with an unowned ComfyUI refuses (409) instead of killing it', /It was not launched by this hub/.test(ps));
ck('H3 stops an OWNED ComfyUI to free the GPU', /to free the GPU for h3-image/.test(ps));
ck('cold start skips the ~130 custom node packs (the 15-minute silent stall)',
   /--disable-all-custom-nodes/.test(ps));
/* The whitelist went empty when flux-2-klein left: qwen21_turbo, z-image fp8 and h3-image load
   only core nodes (proved by reading the graphs' class_type values), so the engine now starts
   without any custom pack and no ComfyRegistry fetch. The mechanism stays for a future graph. */
ck('the node whitelist is empty because no offered graph needs a custom pack',
   /\$ComfyNodeWhitelist = ''/.test(ps) && /--whitelist-custom-nodes/.test(ps));
ck('launch args reference the whitelist variable, not a hardcoded copy',
   /--disable-all-custom-nodes\{4\}/.test(ps) && /\$nodeFlags = ' --whitelist-custom-nodes '/.test(ps));

/* ---------- 4 · model table: turbo is the verified default ---------- */
group_('4  model table');
ck('qwen21_turbo is default', /\$DefaultImageModel = 'qwen21_turbo'/.test(ps));
const turbo=/qwen21_turbo = @\{([^}]*)\}/.exec(ps);
ck('turbo entry found', !!turbo);
ck('turbo is comfy backend', turbo&&/backend = 'comfy'/.test(turbo[1]));
ck('turbo cfg pinned to 1.0', turbo&&/cfg = 1\.0/.test(turbo[1]));
ck('turbo carries the verified 9-value sigma ladder', /\$QwenSigmasTurbo8 = '1\.0, 0\.978453.*0\.414568, 0'/.test(ps));
ck('4-step fast ladder exists', /\$QwenSigmasTurbo4 = '1\.0, 0\.8, 0\.6, 0\.4, 0'/.test(ps));
ck('h3image still selectable on the tela backend', /h3image\s*=\s*@\{[^}]*backend = 'tela'/.test(ps));
/* 1.52 trim: the plain 2.1 (dark output at its unverified ladder) and the bf16 Z-Image twin
   (double the weights, same distilled result) were removed - they must stay gone. The next
   round dropped flux-2-klein for the same reason: it renders, the pictures are not good.
   flux2_klein_q4 stays inside the alternation so a re-added row breaks this count. */
ck('exactly 3 model rows on the server',
   (ps.match(/^    (qwen21_turbo|qwen21|zimage_turbo_fp8|zimage_turbo_bf16|flux2_klein_q4|h3image)\s+= @\{/gm)||[]).length===3);
ck('plain qwen21 row is gone', !/^\s+qwen21\s+= @\{/m.test(ps) && !/\$QwenSigmas20/.test(ps));
ck('bf16 z-image row is gone', !/zimage_turbo_bf16\s+= @[/]/.test(ps) && !/z_image_turbo_bf16\.safetensors/.test(ps));
/* flux-2-klein was taken out after the user's own test round; the reason has to stay written in
   the script, and the row itself must not come back. */
ck('flux row is gone from the server', !/^    flux2_klein_q4\s+= @\{/m.test(ps));
ck('why flux was dropped is recorded in the script',
   /flux-2-klein[\s\S]{0,600}DROPPED[\s\S]{0,300}not good enough/.test(ps));
 ck('why each removal happened is recorded in the script',
    /dark, muddy images/.test(ps) && /twice the weights on disk/.test(ps));

/* ---------- 5 · routes ---------- */
group_('5  routes');
ck('/imagemodels exists', /'\/imagemodels'/.test(ps));
ck('/comfy/stop exists', /'\/comfy\/stop'/.test(ps));
ck('/image/status reports backend + model', /backend = /.test(ps)&&/model = /.test(ps));
ck('/image/cancel interrupts a comfy job', /\/interrupt/.test(ps));

/* ---------- 6 · page ---------- */
group_('6  page wiring');
const body=html.replace(/<style>[\s\S]*?<\/style>/g,'');
const js=[...(html.match(/<script>[\s\S]*?<\/script>/g)||[])].join('\n');
ck('#imgPickRow markup exists and starts hidden', /id="imgPickRow"[^>]* hidden/.test(body));
ck('#imgModelSel + #imgModelNote present', /id="imgModelSel"/.test(body)&&/id="imgModelNote"/.test(body));
/* Encoding is a real regression risk: a PowerShell read/write round-trip once put 519 mojibake
   sequences and 298 U+FFFD replacement chars into this exact page. */
ck('page has NO U+FFFD replacement characters', !html.includes('\uFFFD'));
ck('page has NO double-encoded mojibake', !/(Ã©|Ã—|Â·|Â|\uFFFD|â€)/.test(html));
ck('the stills mode tab is labelled ImageGen', /tab:'ImageGen'/.test(js));
ck('no leftover separate stills model group', !/id="imgModelRow"/.test(body));
ck('every mode tab carries the green outline at rest', /\.tab\{[^}]*border:1px solid #2f5a4b/.test(html));
ck('imgCur() resolves the selected model', /function imgCur\(\)\{[^}]*S\.imgModel/.test(js));
ck('imgModel persisted first in PERSIST_KEYS', /PERSIST_KEYS=\['imgModel'/.test(js));
ck('model table fetched once at startup', /if\(!IMG_LOADED\)\{[^}]*loadImgModels\(\)/.test(js));
ck('loadImgModels has a hardcoded fallback list', /IMG_MODELS=\[[\s\S]{0,60}qwen21_turbo/.test(js));
ck('fallback list covers the 3 live engines',
   ['qwen21_turbo','zimage_turbo_fp8','h3image']
   .every(id=>new RegExp("\\{id:'"+id+"'").test(js)));
ck('fallback list no longer offers the dropped models',
   !/\{id:'qwen21',/.test(js) && !/\{id:'zimage_turbo_bf16',/.test(js) && !/\{id:'flux2_klein_q4',/.test(js));
ck('why flux left the fallback list is written in the builder',
   /flux2_klein_q4 left the list[\s\S]{0,200}images come out wrong/.test(require('fs').readFileSync('%TELA_HOME%/webui/_build52.js','utf8')));
ck('jsonImageBody sends the picked model', /model:m\.id/.test(js));
ck('cfg omitted for models that do not accept it', /if\(!m\.params\.cfg\) delete b\.cfg/.test(js));
ck('upscaler gated to the tela backend', /m\.params\.upscale && UPOPTS\.includes/.test(js));
ck('default output name carries the model id', /'img_'\+imgCur\(\)\.id/.test(js));
ck('fallback turbo defaults match the server (8 steps, cfg 1)', /qwen21_turbo[\s\S]{0,140}steps:8,cfg:1\.0/.test(js));
ck('picker refreshed on mode switch', /renderTabs\(\); renderImgPick\(\)/.test(js));
/* A browser can still be holding a persisted S.imgModel for a row we deleted, so the fetched
   table has to prune it - otherwise the first render would POST a model id the server rejects. */
ck('a persisted model id the server no longer offers gets pruned',
   /if\(!IMG_MODELS\.some\(m=>m\.id===S\.imgModel\)\) S\.imgModel=\(j\.default\|\|IMG_MODELS\[0\]\.id\)/.test(js));
ck('no stale 8794 references', (html.match(/8794/g)||[]).length===0);
ck('page points at 8796', /const HUB    = 'http:\/\/127\.0\.0\.1:8796'/.test(html));

/* ---------- 7 · 1.52 review keys, seconds read-out, brighter section edges ---------- */
group_('7  playback-review page keys, frames shown as seconds, brighter section borders');
ck('PageUp/PageDown drive the review (reviewStep)', /function reviewStep\(dir\)\{/.test(js)
   && /e\.key!=='PageUp'&&e\.key!=='PageDown'/.test(js));
ck('page keys walk HIST() order, newest first', /const H=HIST\(\); if\(!H\.length\)/.test(js));
ck('page keys ignored while typing in a field', /t\.tagName==='INPUT'\|\|t\.tagName==='TEXTAREA'\|\|t\.tagName==='SELECT'/.test(js));
ck('the card in the player is marked .cur', /function markCurCard\(\)\{/.test(js)
   && /classList\.toggle\('cur'/.test(js));
ck('openOut keeps the card in step (click or page key)', /markCurCard\(\);   \/\/ 1\.52: keep the review card in step/.test(js));
ck('renderHist re-marks the card after a repaint', /armThumbs\(\);\n  markCurCard\(\)/.test(js));
ck('frames read-out converted at 24 fps', /function framesSec\(\)\{[\s\S]*default_fps\)\|\|24/.test(js));
ck('Frames label shows seconds, input still writes frames', /\$\{c\.k==='frames'\?framesSec\(\):v\}/.test(js));
ck('seconds read-out live-updates with the field', /k==='frames'\?framesSec\(\):S\[k\]/.test(js));
ck('--line brightened for scroll legibility', /--line:#414150; --line2:#54546a;/.test(html));
ck('old dim --line gone', !/--line:#2b2b31/.test(html));
ck('.hcard.cur style defined', /\.hcard\.cur\{border-color:var\(--amber\)/.test(html));

/* ---------- 8 · Phase B · per-model control sets (hide what the backend ignores) ---------- */
group_('8  Phase B: per-model params hide the no-op controls (comfy vs tela vs video)');
ck('server rows carry a params table (3)', (ps.match(/params = @\{/g)||[]).length===3);
ck('every comfy server row says sampler/upscale/tier/adv false',
   (ps.match(/sampler = \$false; upscale = \$false; tier = \$false; adv = \$false/g)||[]).length===2);
ck('tela row keeps the full set', /params = @\{ steps = 'free'; cfg = \$true; sampler = \$true; upscale = \$true; tier = \$true; adv = \$true \}/.test(ps));
ck('/imagemodels emits params with a full default', /params = \$\(if \(\$m\.ContainsKey\('params'\)\)[\s\S]*steps = 'free'; cfg = \$true; sampler = \$true/.test(ps));
ck('page fallback params carry tier/adv', /params:\{steps:'ladder',cfg:false,sampler:false,upscale:false,tier:false,adv:false\}/.test(js));
ck('imgAccepts() gates on the selected model', /function imgAccepts\(k\)\{ if\(!isImgMode\(\)\) return true/.test(js));
ck('upscale/sampler/cfg fields gated', /via:'cli', when:s=>imgAccepts\('upscale'\)/.test(js)
   && /flag:'--sampler', via:'cli', when:s=>imgAccepts\('sampler'\)/.test(js)
   && /via:'http', when:s=>imgAccepts\('cfg'\)/.test(js));
ck('knots only for free-step models, shift hidden for comfy',
   /when:s=>s\.sched==='knots'&&\(!isImgMode\(\)\|\|imgCur\(\)\.params\.steps==='free'\)/.test(js)
   && /flag:'--shift', via:'cli', when:s=>!imgIsComfy\(\)/.test(js));
ck('applyCtlVis hides tier/adv folds and the knots seg', /function applyCtlVis\(\)\{[\s\S]*advTier[\s\S]*advCtl[\s\S]*schedSeg/.test(js));
ck('advanced fold carries the id applyCtlVis needs', /<details class="adv gen-only" id="advCtl">/.test(html));
ck('renderImgPick runs the visibility pass (incl. video modes)', /row\.hidden=!img; applyCtlVis\(\); if\(!img\) return;/.test(js));
ck('server params win over the built-in list', /params:Object\.assign\(\{steps:'free',cfg:true,sampler:true,upscale:true,tier:true,adv:true\}/.test(js));
ck('body never sends sampler a comfy graph pins', /if\(!m\.params\.sampler\) delete b\.sampler/.test(js));

/* ---------- 9 · the z-image + flux-2 graphs are real files with live tokens ---------- */
group_('9  z-image / flux-2 workflow graphs on disk, token-complete, hub-wired');
const HUBDIR='%TELA_HOME%/hub-1.53/';
const graphs=[
  ['zimage-t2i-workflow.json',      ['UNETLoader','{{UNET}}','ModelSamplingAuraFlow','{{SHIFT}}','{{SCHEDULER}}','{{STEPS}}','BasicGuider','"conditioning"','CLIPLoader','lumina2','VAELoader','CLIPTextEncode','{{PROMPT}}','EmptyLatentImage','{{WIDTH}}','{{HEIGHT}}','KSamplerSelect','{{SAMPLER}}','RandomNoise','SamplerCustomAdvanced','VAEDecode','SaveImage','{{FILENAME_PREFIX}}']],
  ['flux2-klein-t2i-workflow.json', ['UnetLoaderGGUF','{{UNET}}','CLIPLoader','flux2','VAELoader','CLIPTextEncode','{{PROMPT}}','FluxGuidance','{{CFG}}','BasicGuider','"conditioning"','EmptyFlux2LatentImage','Flux2Scheduler','{{STEPS}}','{{WIDTH}}','{{HEIGHT}}','KSamplerSelect','RandomNoise','SamplerCustomAdvanced','VAEDecode','SaveImage','{{FILENAME_PREFIX}}']]
];
for (const [f, toks] of graphs) {
  const fp=HUBDIR+f; let raw='';
  ck(f+' exists on disk', fs.existsSync(fp));
  if (fs.existsSync(fp)) raw=fs.readFileSync(fp,'utf8');
  let nodes=null; try { nodes=JSON.parse(raw); } catch (e) {}
  ck(f+' parses as JSON with >=10 nodes', !!nodes && Object.keys(nodes||{}).length>=10);
  /* _comment* keys are stripped by the hub before posting, so only the live graph is checked. */
  const live=Object.entries(nodes||{}).filter(([k,v])=>!/^\_/.test(k)).map(([,v])=>JSON.stringify(v)).join('');
  for (const t of toks) ck(f+' graph carries '+t, live.includes(t));
  ck(f+' has no unfilled {{...}} holes beyond the known tokens',
     (live.match(/\{\{[A-Z_]+\}\}/g)||[]).every(t=>'{{PROMPT}} {{NEGATIVE_PROMPT}} {{SIGMAS}} {{SAMPLER}} {{FILENAME_PREFIX}} {{WIDTH}} {{HEIGHT}} {{SEED}} {{CFG}} {{SCHEDULER}} {{UNET}} {{STEPS}} {{SHIFT}}'.split(' ').includes(t)));
}
ck('server names both graph files', /zimage-t2i-workflow\.json/.test(ps)&&/flux2-klein-t2i-workflow\.json/.test(ps));
ck('Get-QwenWorkflow takes TemplatePath/Steps/Scheduler/Shift/Unet',
   /Get-QwenWorkflow[\s\S]{0,400}\$TemplatePath[\s\S]*\$Steps[\s\S]*\$Scheduler[\s\S]*\$Shift[\s\S]*\$Unet/.test(ps));
ck('Start-QwenRender forwards Unet to the workflow builder', /-Steps \$Steps -Scheduler \$Scheduler -Shift \$Shift -Unet \$Unet/.test(ps));
ck('render handler refuses to guess a missing graph', /no workflow graph for/.test(ps));
ck('z-image row names a real unet that exists on disk',
   /unet = 'z-image-turbo-fp8-e4m3fn\.safetensors'/.test(ps));
ck('z-image fp8 row is marked verified', /template = \$ZimageTemplate; verified = \$true/.test(ps));
ck('no row still admits unfinished wiring', !/graph wiring not finished/.test(ps));
/* flux-2-klein is off the menu but its graph file and $Flux2Template are kept on purpose, so the
   model can be re-offered later without rebuilding the workflow. */
ck('flux graph file is kept on disk while nothing offers the model',
   fs.existsSync(HUBDIR+'flux2-klein-t2i-workflow.json')
   && !/^    flux2_klein_q4\s+= @\{/m.test(ps) && !/\{id:'flux2_klein_q4'/.test(js));
ck('page fallback marks z-image ready', /zimage_turbo_fp8[\s\S]{0,160}ready:true/.test(js));
ck('fallback sampler matches what the z-image graph actually runs',
   /zimage_turbo_fp8[\s\S]{0,80}sampler:'dpmpp_2m_sde'/.test(js));
ck('comfy job is not called dropped during a cold model load', /TotalSeconds -lt 90/.test(ps));

/* ---------- 10 · this round: the engine starts without blocking, upscale mode is gone ------ */
group_('10  async ComfyUI start + UPSCALE removed + aligned sampling rows');
ck('launcher no longer forces the custom-node whitelist on', /\$ComfyNodeWhitelist = ''/.test(ps));
ck('a non-empty whitelist still re-adds the flag', /if \(\$ComfyNodeWhitelist/.test(ps));
ck('port probe answers before the HTTP timeout', /function Test-ComfyPortOpen/.test(ps)
   && /WaitOne\(250/.test(ps));
ck('the alive probe is cached so a refused port is not paid for twice',
   /function Test-ComfyAlive/.test(ps) && /\$ComfyProbeTtlSec/.test(ps));
ck('/image/render starts the engine without waiting for it',
   /= Start-ComfyEngineAsync/.test(ps) && /warming = /.test(ps));
ck('a queued submit waits in the pump, not in the request thread',
   /function Update-ComfyWarm/.test(ps) && /j\.ContainsKey\('submit'\)/.test(ps));
ck('the pump submits the graph once the engine answers', /Start-QwenRender -Prompt/.test(ps));
ck('/image/status carries the stage the pump is sitting in',
   /stage\s+= \$\(if \(\$j\.stage\)/.test(ps));
ck('the page prints that stage instead of a bare "cli render"',
   /const eng=\(s\.backend==='comfy'\)\?'comfy render':'cli render'/.test(js)
   && /imgCold/.test(js));
/* UPSCALE (UI issue 2): the studio was removed instead of left failing. */
ck('the UPSCALE tab button is gone', !/data-up="1"/.test(js));
ck('enterStudio cannot open the studio', /function enterStudio\(\)\{[\s\S]{0,200}removed in 1\.52/.test(js));
ck('saved state cannot reopen it', /S\.studio=false;/.test(js) && !/S\.studio=\(o\.studio===true\)/.test(js));
ck('an abandoned server pass cannot set upBusy', /function upResume\(\)\{[^}]*removed with the studio/.test(js));
ck('the studio panes stay hidden whatever the body class says',
   /body\.studio \.up-only\{display:none!important\}/.test(html));
/* row alignment (UI issue 4) */
ck('grid cells no longer carry the 8px stack margin',
   /\.grid2>\.fld,\.grid3>\.fld,\.grid4>\.fld\{margin-top:0\}/.test(html));
ck('value chip shares the label baseline and controls share one height',
   /\.fld label\{align-items:baseline\}/.test(html)
   && /\.fld label \.v\{line-height:inherit\}/.test(html)
   && /\.fld input:not\(\[type=range\]\),\.fld select\{box-sizing:border-box;min-height:34px/.test(html));
/* the GPU handback (issue 1, second half): a finished ComfyUI render still owns the card, and
   serve's preflight wants ~28 GB free, so serve died right after a still. */
ck('serve gets the card back: the ComfyUI we started is stopped before serve restarts',
   /function Restore-EngineAfterStills[\s\S]{0,1200}\$script:ComfyOwnedPid -gt 0 -and \(Test-ComfyAlive\)[\s\S]{0,400}= @\(Stop-ComfyEngine\)[\s\S]{0,400}\[void\]\(Wait-GpuRelease\)[\s\S]{0,400}\$r = Start-EngineProcess/.test(ps));
ck('only a hub-owned ComfyUI is ever stopped there',
   /function Restore-EngineAfterStills[\s\S]{0,1200}Stop-ComfyEngine[\s\S]{0,600}\n\}/.test(ps)
   && !/function Restore-EngineAfterStills[\s\S]{0,1200}-TakeAdopted/.test(ps));
ck('the measured reason is written down next to the fix',
   /30\.4 GB[\s\S]{0,120}17\.8 GB/.test(ps));

/* ---------- 11 · Free GPU + the loading ring (UI ask: a button that gives the card back,
   and proof the page is still working during a wait that shows no progress) ---------- */
group_('11  Free GPU button (hub) and the busy ring');
/* server: the door exists, is POST, and is honest about what it stops */
ck('POST /gpu/free is registered as a POST route',
   /\$key -eq '\/gpu\/free'/.test(ps));
ck('/gpu/free stops serve and ComfyUI, then waits for the driver',
   /'\/gpu\/free' \{[\s\S]{0,1400}= @\(Stop-EngineAll\)[\s\S]{0,900}= @\(Stop-ComfyEngine -TakeAdopted\)[\s\S]{0,900}= Wait-GpuRelease/.test(ps));
ck('only POST can trigger it — nothing this destructive answers to GET',
   /'\/gpu\/free' \{[\s\S]{0,700}if \(\$method -ne 'POST'\) \{ Send-Error \$Ctx 405/.test(ps));
ck('it refuses instead of destroying a still render in flight',
   /'\/gpu\/free' \{[\s\S]{0,1100}409 'job_running'/.test(ps));
ck('it answers with the card numbers the page shows',
   /'\/gpu\/free' \{[\s\S]{0,2600}vram_free_mb[\s\S]{0,300}vram_total_mb[\s\S]{0,300}freed_mb/.test(ps));
ck('the hub can measure the card itself and keeps the last good answer',
   /function Get-GpuProbe/.test(ps)
   && /-query-gpu=memory\.free,memory\.total/.test(ps)
   && /if \(-not \$r\.ok\) \{ return \$script:GpuProbe \}/.test(ps)
   && /\.TotalSeconds -lt \$TtlSec/.test(ps));
ck('healthz only pays for nvidia-smi while serve is down',
   /if \(\$null -eq \$pidv\) \{ \$gpu = Get-GpuProbe \}/.test(ps)
   && /gpu_free_mb  = \$\(if \(\$null -ne \$gpu\)/.test(ps));
/* page: the button sits with its siblings and survives serve being down */
ck('Free GPU button sits next to Free VRAM',
   /id="freeBtn" disabled>Free VRAM<\/button>[\s\S]{0,400}id="gpuBtn"/.test(html));
ck('it is enabled by the hub, not by the engine it is about to stop',
   /\$\('#gpuBtn'\)\.disabled=HUB_DOWN;/.test(js));
ck('its click handler posts to the hub and reports the card back',
   /fetch\(HUB\+'\/gpu\/free',\{method:'POST'\}\)/.test(js)
   && /card free now /.test(js) && /POST \/gpu\/free \(hub\)/.test(js));
 ck('one press only arms it, the second press fires — and the page has no native dialog',
    /gb\._armTs && Date\.now\(\)-gb\._armTs<15000/.test(js)
    && /gb\._armTs=0; gb\.classList\.remove\('armed'\); gb\.disabled=true/.test(js)
    && !/[^a-zA-Z]confirm\(/.test(js)
    && /#gpuBtn\.armed\{/.test(html));
 ck('an armed button that is never pressed disarms itself',
    /setTimeout\(\(\)=>\{ if\(gb\._armTs && Date\.now\(\)-gb\._armTs>=15000\)/.test(js));
 ck('the GPU meter falls back to the hub reading instead of showing —"',
    /\} else if\(HUBZ&&HUBZ\.gpu_total_mb\)\{/.test(js)
   && /read by the hub \(serve is down\)/.test(js));
/* the ring: visible only while something is genuinely outstanding */
ck('the ring exists in both places a person looks during a wait',
   /<i class="spin" id="progSpin"/.test(html) && /<i class="spin" id="sbSpin"/.test(html));
ck('it rotates and is hidden unless body says busy',
   /@keyframes spinring\{to\{transform:rotate\(360deg\)\}\}/.test(html)
   && /#progSpin,#sbSpin\{display:none\}/.test(html)
   && /body\.busy #progSpin,body\.busy #sbSpin\{display:inline-block\}/.test(html));
ck('reduced motion keeps the ring and only stops the rotation',
   /@media \(prefers-reduced-motion:reduce\)\{[\s\S]{0,200}\.spin\{animation:none/.test(html));
ck('one function owns it and reads every busy flag, cold start included',
   /function busySpin\(\)\{[\s\S]{0,220}booting\|\|engStarting\|\|S\.busy\|\|S\.imgBusy\|\|S\.upBusy\|\|QRUN\.active/.test(js)
   && /upBtns\(\);[^\n]*\n  busySpin\(\);/.test(js));
ck('engine start raises the flag and serving clears it',
   /engStarting=true; busySpin\(\)/.test(js) && /if\(ENG_UP&&engStarting\)\{ engStarting=false/.test(js));
ck('no path leaves the ring spinning forever',
   /if\(engStarting\)\{ engStarting=false; busySpin\(\)/.test(js)
   && /if\(booting\)\{ booting=false; busySpin\(\)/.test(js));

console.log('\n'+(fail?('FAILED '+fail):'ALL CHECKS PASSED'));
process.exit(fail?1:0);
