/* Verifies the built 1.53 page (cloned from _verify52page.js). Original 1.52 note: encoding, the new wiring, and that its inline JS parses. */
const fs=require('fs'), path=require('path'), cp=require('child_process');
const P=path.join(__dirname,'..','hub-1.53','tela-hub-1.53.html');
const h=fs.readFileSync(P,'utf8');
const need=[
  ['no U+FFFD', !h.includes('\uFFFD')],
  ['ImageGen tab label', h.includes("tab:'ImageGen'")],
  ['picker row', h.includes('id="imgPickRow"')],
  ['green tab outline at rest', /\.tab\{[^}]*border:1px solid #2f5a4b/.test(h)],
  ['model ladder on mode switch', h.includes("k==='h3image') applyImgModel")],
  ['picker change handler', h.includes("id==='imgModelSel'")],
  ['no 8794 left', !h.includes('8794')],
  ['PageUp/PageDown review stepping', h.includes('function reviewStep(dir){') && h.includes("e.key!=='PageUp'&&e.key!=='PageDown'")],
  ['current card marked .cur', h.includes('function markCurCard(){') && /\.hcard\.cur\{border-color:var\(--amber\)/.test(h)],
  ['Frames read-out in seconds @24fps', h.includes('function framesSec(){') && h.includes("${c.k==='frames'?framesSec():v}")],
  ['section borders brightened (--line)', h.includes('--line:#414150; --line2:#54546a;') && !h.includes('--line:#2b2b31')],
  ['Phase B per-model gating helpers', h.includes('function imgAccepts(k){') && h.includes('function applyCtlVis(){')],
  ['Phase B folds hide for comfy', h.includes("t.hidden=(img&&p.tier===false)") && h.includes('<details class="adv gen-only" id="advCtl">')],
  ['Phase B sampler never sent to comfy', h.includes("if(!m.params.sampler) delete b.sampler")],
];
let bad=0;
for(const [k,ok] of need){ if(!ok) bad++; console.log((ok?'ok   ':'FAIL ')+k); }
const js=h.match(/<script>([\s\S]*?)<\/script>/)[1];
fs.writeFileSync(path.join(__dirname,'_hub152_js_2.js'),js);
const r=cp.spawnSync(process.execPath,['--check',path.join(__dirname,'_hub152_js_2.js')],{encoding:'utf8'});
console.log((r.status===0?'ok   ':'FAIL ')+'inline JS parses'+(r.status?' '+r.stderr:''));
if(r.status) bad++;
console.log('bytes='+Buffer.byteLength(h,'utf8'));
console.log(bad?('FAILED '+bad):'PAGE OK');
process.exit(bad?1:0);
