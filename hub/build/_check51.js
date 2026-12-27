/* 1.51 checker — the four UI moves the revision is about.
   Run: node _check51.js [path]   (default: hub-1.51\tela-hub-1.51.html; exit 0 = all good) */
const fs=require('fs'), path=require('path');
const FILE=process.argv[2]||path.join(__dirname,'..','hub-1.51','tela-hub-1.51.html');
const html=fs.readFileSync(FILE,'utf8');
const style=(html.match(/<style>[\s\S]*?<\/style>/g)||[]).join('\n');
const js=(html.match(/<script>[\s\S]*?<\/script>/g)||[]).join('\n');
const body=html.replace(/<style>[\s\S]*?<\/style>/g,'').replace(/<script>[\s\S]*?<\/script>/g,'');
let fail=0, group='';
const group_=t=>{group=t;console.log('\n'+t);};
const ck=(name,cond,extra)=>{ if(cond)console.log('  ok   '+name);
  else{fail++;console.log('  FAIL '+name+(extra?'\n       '+extra:''));} };

/* ---------- 1 · Generate button is twice as wide ---------- */
group_('1  Generate button doubled');
const go=style.match(/\.actionbar \.go\{([^}]*)\}/);
ck('.actionbar .go rule found', !!go);
ck('has a width floor', go&&/min-width:\s*2\d\dpx/.test(go[1]), go&&go[1]);
ck('floor is 236px (~2x the old ~118px)', go&&/min-width:\s*236px/.test(go[1]), go&&go[1]);
ck('padding/size untouched otherwise', go&&/padding:14px 24px/.test(go[1])&&/font-size:16px/.test(go[1]));
const phone=style.match(/@media \(max-width:720px\)\{[\s\S]*?\n  \}/);
ck('phone band drops the floor so it cannot overflow 390px',
   /@media \(max-width:720px\)[\s\S]{0,400}?\.actionbar \.go\{[^}]*min-width:0/.test(style));
ck('Run batch still stretches', /\.actionbar button\.qrun\{[^}]*flex:1 1 auto/.test(style));

/* ---------- 2 · engine chip moved right, in front of Kill process ---------- */
group_('2  engine chip sits left of Kill process');
const hctl=body.match(/<div class="hctl">[\s\S]*?<\/div>/);
ck('.hctl cluster exists', !!hctl);
ck('engine chip is inside .hctl', hctl&&/class="chip engchip"/.test(hctl[0]));
ck('...and is the last thing before Kill process',
   hctl&&/<\/span>\s*<button class="ghost" id="killBtn"/.test(hctl[0].replace(/<!--[\s\S]*?-->\s*/g,'')));
ck('engVer + engBuild still the chip content', /engine <b id="engVer">—<\/b> · <b id="engBuild">/.test(body));
const grow=body.indexOf('<div class="grow"></div>');
ck('a .grow spacer precedes .hctl (that is the right alignment)',
   grow>-1 && hctl && grow<body.indexOf('<div class="hctl">'));
ck('.grow really flexes', /\.grow\{flex:1 1 auto/.test(style));
ck('no engine chip left in the brand row',
   !/<span class="chip"><span class="dot off" id="engDot">/.test(body));
ck('chip spacing rule', /\.hctl \.engchip\{/.test(style));

/* ---------- 3 · resident/checkpoint + disk chips removed from the UI ---------- */
group_('3  no ":8765 resident · ckpt" and no "GB free on C:" in the UI');
const engMode=body.match(/<span id="engMode"[^>]*>/);
ck('#engMode markup present but hidden', engMode&&/ hidden/.test(engMode[0]), engMode&&engMode[0]);
ck('#engMode is aria-hidden too', engMode&&/aria-hidden="true"/.test(engMode[0]));
ck('renderStatus() never unhides it',
   /const chip=\$\('#engMode'\);\s*chip\.hidden=true; chip\.textContent='';/.test(js));
ck('no resident · checkpoint string written into the chip',
   !/:8765<\/b> resident · /.test(js));
const disk=body.match(/<span class="chip" id="diskChip"[^>]*>/);
ck('#diskChip markup present but hidden', disk&&/ hidden/.test(disk[0]), disk&&disk[0]);
ck('disk poller still fills it (meters/preflight depend on it)',
   /\$\('#diskChip'\)\.innerHTML=/.test(js));
ck('status banner no longer recites resident · <checkpoint>',
   /txt\.innerHTML='engine <b>:8765<\/b> up'/.test(js) &&
   !/resident'\+\(HEALTH&&HEALTH\.version/.test(js));
ck('offline banner sentence kept', /Engine offline — <b>:8765<\/b> is not answering/.test(js));

/* ---------- 4 · Explorer buttons + output line moved into the History row ---------- */
group_('4  reveal / folder / outCount live in the History row, right-aligned');
const hist=body.match(/<div class="histh">History[\s\S]*?<\/div>/);
ck('History row found', !!hist);
const h=hist?hist[0].replace(/<!--[\s\S]*?-->/g,''):'';
ck('#revealBtn inside it', /id="revealBtn"/.test(h));
ck('#folderBtn inside it', /id="folderBtn"/.test(h));
ck('#outCount inside it', /id="outCount"/.test(h));
ck('Compare button still on the left', /History <span><button class="ghost sm" id="cmpBtn">/.test(h));
ck('.grow pushes the rest to the right', /<span class="grow"><\/span>\s*<span class="outrail">/.test(h));
ck('right rail wraps instead of overflowing', /\.outrail\{[^}]*flex-wrap:wrap[^}]*justify-content:flex-end/.test(style));
/* 1.0.1+: the title names the action instead of a hard-coded path (the path lives in data-home) */
ck('folder button keeps its descriptive title', /id="folderBtn" title="Open the current output folder in Explorer"/.test(h));
ck('nothing left under the player',
   !/id="revealBtn"|id="folderBtn"|id="outCount"/.test(body.slice(0,body.indexOf('<div class="histh">History'))
      .split('\n').filter(l=>/id="(revealBtn|folderBtn|outCount)"/.test(l)&&/margin-top/.test(l)).join('')));
ck('#outCount inline in the row', /#outCount\{[^}]*\}/.test(style) && !/#outCount\{[^}]*display:block/.test(style));
ck('Batch queue row untouched', /<div class="histh">Batch queue/.test(body));

/* ---------- hygiene ---------- */
group_('hygiene');
const ids={};
for(const m of html.matchAll(/\sid="([^"]+)"/g)){ ids[m[1]]=(ids[m[1]]||0)+1; }
const dup=Object.entries(ids).filter(([k,v])=>v>1&&k!=='diskFree');
ck('no duplicate ids (diskFree whitelisted)', dup.length===0, JSON.stringify(dup));
ck('single <style> block per <script>/<style> balance',
   (html.match(/<script>/g)||[]).length===(html.match(/<\/script>/g)||[]).length);
ck('tags for the moved trio appear exactly once each',
   ['revealBtn','folderBtn','outCount','cmpBtn','killBtn'].every(id=>(html.match(new RegExp('id="'+id+'"','g'))||[]).length===1));
ck('JS still references every one of them',
   ['revealBtn','folderBtn','outCount'].every(id=>js.includes("$('#"+id+"')")||js.includes('"'+id+'"')));
ck('no orphaned hide-info span with content',
   !/<span class="hide-info"[^>]*>completed renders/.test(body) || /<span class="hide-info"[^>]* hidden/.test(body));
ck('no Miso/1.5-only string crept back', !/Miso/.test(html));
ck('file is LF-only', !/\r/.test(html));
ck('valid UTF-8 (no mojibake markers)', !/â€|Ã©/.test(html));

console.log(fail? '\nFAILURES: '+fail : '\nALL 1.51 CHECKS PASSED');
process.exit(fail?1:0);
