/* _check15.js — verifies the nine approved Tela 1.5 hub changes on the live hub page.
   Run: node _check15.js [path-to-html]   (default: hub-1.5\tela-hub-1.5.html; exit 0 = all good) */
const fs=require('fs'), vm=require('vm');
const FILE=process.argv[2]||'%TELA_HOME%/hub-1.5/tela-hub-1.5.html';
const html=fs.readFileSync(FILE,'utf8');
const style=html.slice(html.indexOf('<style>')+7,html.indexOf('</style>'));
const body=html.slice(html.indexOf('</style>'));
const markup=body.slice(0,body.indexOf('<script'));
const scripts=[...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m=>m[1]);
const js=scripts.join('\n');
let fails=0, warns=0;
const ok=(c,m,extra)=>{ console.log((c?'  ok   ':'  FAIL ')+m+(extra?'   '+extra:'')); if(!c) fails++; };
const info=(m)=>{ console.log('       '+m); };

/* ---------- helpers ---------- */
const lum=h=>{const v=[1,3,5].map(i=>parseInt(h.substr(i,2),16)/255).map(c=>c<=.03928?c/12.92:Math.pow((c+.055)/1.055,2.4));return .2126*v[0]+.7152*v[1]+.0722*v[2];};
const cr=(a,b)=>{const l1=lum(a),l2=lum(b);return ((Math.max(l1,l2)+.05)/(Math.min(l1,l2)+.05));};
const css=style.replace(/\/\*[\s\S]*?\*\//g,' ');
const norm=s=>s.replace(/\s+/g,' ').trim();
const ruleList=(()=>{ const out=[]; const re=/([^{}]+)\{([^{}]*)\}/g; let m;
  while((m=re.exec(css))) out.push({sel:norm(m[1]),body:m[2]}); return out; })();
const selIs=(r,sel)=>norm(r.sel)===norm(sel)||r.sel.split(',').map(s=>s.trim()).includes(sel);
const rule=(sel)=>{ const n=norm(sel);
  const exact=ruleList.find(r=>norm(r.sel)===n); if(exact) return exact.body;
  const hit=ruleList.find(r=>r.sel.split(',').map(s=>norm(s)).includes(n)); return hit?hit.body:''; };
const has=(where,needle,label)=>ok(where.includes(needle),label);

console.log('\n=== Tela 1.5 hub verification ===');
console.log('  file '+FILE+'  '+html.length+' bytes  '+html.split(/\r?\n/).length+' lines');

/* ---------- #3 columns + prompt box ---------- */
console.log('\n#3 Rebalanced columns, bigger prompt box');
const work=rule('.work');
ok(/var\(--c1,260px\)/.test(work),'rail default 260px');
ok(/minmax\(460px,1\.4fr\)/.test(work),'prompt column floor 460px, 1.4fr share');
ok(/var\(--c3,470px\)/.test(work),'preview default 470px');
ok(/overflow:hidden/.test(work)&&/min-height:0/.test(work),'.work clips so panes scroll themselves');
ok(/min-height:140px/.test(rule('textarea')),'textarea min-height 140px');
has(js,'MIN_MID=460','JS mid floor 460');
has(js,'COL_DEF={c1:260,c3:470}','JS saved-default matches new grid');
has(js,'function promptCount(','promptCount() helper exists');
ok((js.match(/promptCount\(S\.prompt\)/g)||[]).length>=2,'counter used on render AND on typing');
ok(/applyCols[\s\S]{0,320}innerWidth<=1024/.test(js),'applyCols defers to media queries below 1024');

/* ---------- #4 mode picker ---------- */
console.log('\n#4 Mode picker 2x2, badge inline');
const tabs=rule('.tabs');
ok(/repeat\(2,1fr\)/.test(tabs),'base grid is 2x2');
ok(/@media \(min-width:1500px\)\{ \.tabs\{grid-template-columns:repeat\(4,1fr\)\}/.test(style),'4-across only >=1500px');
const req=rule('.tab .req');
ok(!/position:absolute/.test(req),'requirement badge is in flow, not an overlay');
ok(/font:600 11\.5px/.test(req),'badge text at the 11.5px label floor');
ok(/align-self:flex-start/.test(req),'badge sits under the label, not in the corner');
has(js,'aria-pressed="${S.mode===k','tabs expose pressed state');
ok(/aria-disabled/.test(js),'unavailable tabs announce aria-disabled');

/* ---------- #5 own scroll panes + sticky action bar ---------- */
console.log('\n#5 Own scroll panes + sticky action bar');
const panes=rule('.rail,.mid,.monitor');
ok(/overflow-y:auto/.test(panes)&&/min-height:0/.test(panes),'each column scrolls on its own');
ok(/overscroll-behavior:contain/.test(panes),'no scroll chaining out of a pane');
ok(/scrollbar-width:thin/.test(panes)&&/::-webkit-scrollbar/.test(style),'thin scrollbar styled for all engines');
const bar=rule('.actionbar');
ok(/position:sticky/.test(bar)&&/bottom:0/.test(bar),'action bar sticks to the bottom of the preview pane');
const ab=markup.match(/<div class="actionbar[\s\S]*?<\/div>/);
ok(!!ab,'#actionBar exists in markup');
ok(ab&&/gen-only/.test(ab[0]),'  the bar hides with the generator when the studio opens');
ok(ab&&/id="goBtn"/.test(ab[0]),'  Generate lives inside it');
ok(ab&&/id="qRunBtn"/.test(ab[0]),'  Run batch lives inside it');
ok(!/<div class="genrow gen-only">/.test(markup),'old mid-column genrow is gone');
const genrows=[...markup.matchAll(/<div class="genrow">/g)];
ok(genrows.length===1&&/up-only[\s\S]{0,200}class="genrow"/.test(markup),'the one remaining genrow is the studio run row');
ok((markup.match(/id="goBtn"/g)||[]).length===1,'goBtn appears exactly once');
ok((markup.match(/id="qRunBtn"/g)||[]).length===1,'qRunBtn appears exactly once');

/* ---------- #6 disabled palette + 24px chips ---------- */
console.log('\n#6 Explicit disabled palette, 24px chips');
ok(!/opacity\s*:/.test(style),'no opacity fade used anywhere as a state', '(fading is what made disabled text unreadable)');
ok(/--dis-bg:#1c1c21/.test(style)&&/--dis-fg:#767480/.test(style)&&/--dis-line:var\(--line2\)/.test(style),'one disabled palette in tokens (Miso warm neutral)');
['button.go:disabled','button.stop:disabled','.ghost:disabled','.link.dis','.tab.dis'].forEach(s=>{
  const r=rule(s); ok(/background|color/.test(r),'  explicit colours for '+s);
});
ok(/min-height:24px/.test(rule('.chipbtn')),'chip min-height 24px');
ok(/min-height:24px/.test(rule('.link')),'text link min-height 24px');
ok(/font-size:12px/.test(rule('.chipbtn')),'chip label at the 12px sentence floor');

/* ---------- #7 type floors ---------- */
console.log('\n#7 Type floors: 12px sentences, 11.5px labels');
const tiny=[];
ruleList.forEach(r=>{ [...r.body.matchAll(/font(?:-size)?\s*:\s*([^;}]+)/g)].forEach(d=>{
  [...d[1].matchAll(/(\d+(?:\.\d+)?)px/g)].map(m=>parseFloat(m[1])).filter(p=>p<11.5)
    .forEach(p=>tiny.push(r.sel+' { '+(p+'px')+' }')); }); });
ok(tiny.length===0,'nothing below the 11.5px floor', tiny.length?'\n       '+tiny.join('\n       '):'');
// inline style="" attributes dodge the rule scan entirely, and one of them did (the header
// chip shipped an 11px); check them separately
const inlineTiny=[];
[...html.matchAll(/style="([^"]*)"/g)].forEach(m=>{
  [...m[1].matchAll(/font(?:-size)?\s*:\s*[^;"]*?(\d+(?:\.\d+)?)px/g)]
    .map(x=>parseFloat(x[1])).filter(p=>p<11.5).forEach(p=>inlineTiny.push(m[0]+' → '+p+'px'));
});
ok(inlineTiny.length===0,'no inline style="" dips below the floor', inlineTiny.join('\n       '));
/* 1.0.x: the version lives in the brand line (.ver), filled statically and bumped per build */
ok(/v1\.0\.\d<\/span>/.test(html),'the brand line carries the version');
/* #16 the chip carries the studio credit in front of the version */
ok(/<span class="ver"><span class="by">by KNC Studio<\/span> v1\.0\.\d<\/span>/.test(html),
   '#16 "by KNC Studio" sits in front of the version');
ok(/#outCount\{[^}]*word-break:break-all/.test(css),'the output counter breaks its long Windows path instead of overflowing a phone');
ok(/@media \(min-width:1181px\) and \(max-height:920px\)/.test(css),'a short-window band reclaims the pane height so the prompt clears the fold on a 1280x800 laptop');
const HEADERS=['.card>h3','.grp>h4','.logh','.histh','details.fold>summary'];
const upRules=ruleList.filter(r=>/text-transform\s*:\s*uppercase/.test(r.body));
const upBad=upRules.filter(r=>!HEADERS.some(h=>selIs(r,h)));
ok(upBad.length===0,'uppercase kept only on the section headers',
   upRules.map(r=>r.sel).join(' | ')+(upBad.length?'   NOT ALLOWED: '+upBad.map(r=>r.sel).join(', '):''));
/* footer.bot went with the Telamisu 1.0 shell - there is no <footer> any more */
[['pre#log','font:12px'],['.cli code','font:12px'],['.note','font-size:12px']].forEach(([s,w])=>ok(rule(s).includes(w),s+' '+w));

/* ---------- #8 presets: groups, preview, random ---------- */
console.log('\n#8 Grouped presets + prompt preview + shuffle');
const sliceStart=js.indexOf('const MODES = {');
const sliceEnd=js.indexOf('\nconst ASPECTS',sliceStart);
ok(sliceStart>0&&sliceEnd>sliceStart,'MODES block still slices cleanly');
const realmsStart=js.indexOf('const PRESET_REALMS = {');
ok(realmsStart>js.indexOf('const ASPECTS'),'PRESET_REALMS declared after ASPECTS');
const box={};
vm.createContext(box);
vm.runInContext(js.slice(sliceStart,sliceEnd)+'\n'+js.slice(realmsStart,js.indexOf('};',realmsStart)+2)+'\nthis.OUT=MODES;this.REALMS=PRESET_REALMS;',box);
const MODES=box.OUT, REALMS=box.REALMS;
let groups=0, mapped=0, orphan=[];
Object.keys(MODES).forEach(k=>{
  const labels=(MODES[k].presets||[]).map(p=>p.l);
  const r=REALMS[k]||{};
  labels.forEach(l=>{ if(r[l]) mapped++; else orphan.push(k+'/'+l); });
  Object.keys(r).forEach(l=>{ if(!labels.includes(l)) orphan.push(k+'/'+l+' (stale key)'); });
  groups+=new Set(labels.map(l=>r[l])).size;
});
ok(orphan.length===0,'every preset label lands in exactly one realm, no stale keys',orphan.join(', '));
info(mapped+' presets across '+groups+' realm groups');
ok(mapped===48,'all 48 presets grouped');
has(js,'function renderPresetPicker(','renderPresetPicker exists');
has(js,'class="prow"','realm header rows');
/* 1.53 removed the one-line preview with its hover/focus wiring (presets stay, they just
   no longer swap the prompt on hover) */
ok(!/id="pPreview"/.test(js),'1.53: one-line preview element gone');
ok(!/addEventListener\('mouseenter',show\)/.test(js),'1.53: hover preview gone with it');
ok(!/addEventListener\('focus',show\)/.test(js),'1.53: focus preview gone with it');
has(js,'function presetRandom(','random pick function');
ok(/id="presetShuffle"/.test(markup)&&/presetShuffle[\s\S]{0,90}addEventListener\('click',presetRandom\)/.test(js),'shuffle button wired');
ok(/<div id="presetChips" class="presets">/.test(markup),'preset host is a block, not a flex chip row');
ok(!/prompt presets for/.test(js),'the old trailing caption sentence is gone');

/* ---------- #9 motion ---------- */
console.log('\n#9 One motion language, focus ring, reduced motion');
ok(/--dur:130ms/.test(style)&&/--dur-slow:220ms/.test(style),'durations as tokens');
ok(/--ease:cubic-bezier\(\.2,0,\.2,1\)/.test(style),'one easing curve as a token');
ok(!/\d+m?s\s+cubic-bezier/.test(style),'no hard-coded durations left outside tokens');
ok(/:focus-visible\{outline:2px solid var\(--blue\);outline-offset:2px\}/.test(style),'global focus-visible ring');
ok(/@media \(prefers-reduced-motion:reduce\)/.test(style),'reduced-motion kill switch');
ok(/transition:width var\(--dur-slow\) var\(--ease\)/.test(style),'bars animate on the shared curve');
ok(/\.pbar\.busy i\{/.test(style)&&/animation:sweep/.test(style),'busy progress bar sweeps');
has(js,"pb.classList.toggle('busy',!!S.busy)",'sweep follows real busy state');
ok(!/transition:width \.3s/.test(style),'old .3s progress transition replaced');

/* ---------- #10 honest status ---------- */
console.log('\n#10 One status banner, honest tiles');
ok((markup.match(/id="statusBanner"/g)||[]).length===1,'exactly one status banner');
ok(/role="status"/.test(markup)&&/aria-live="polite"/.test(markup),'banner is announced politely');
has(js,'function renderBanner(','renderBanner exists');
ok(/renderBanner\(\);/.test(js),'it is called from the refresh path');
ok(/id="sbStart"/.test(markup)&&/\$\('#sbStart'\)\.addEventListener\('click',startEngine\)/.test(js),'banner Start shares the header handler');
ok(!/\$\('#startBtn'\)\.addEventListener\('click',async/.test(js),'no duplicated start logic');
const chipTag=markup.match(/<span id="engMode"[^>]*>/);
ok(chipTag&&/hidden/.test(chipTag[0]),'engine chip starts hidden (banner owns the offline sentence)');
ok(/const chip=\$\('#engMode'\);[\s\S]{0,160}?chip\.hidden=true/.test(js),'engine chip stays hidden (1.51: no resident / checkpoint chip in the UI)');
ok((js.match(/Engine offline/g)||[]).length<=2,'offline sentence only in the banner', (js.match(/Engine offline/g)||[]).length+' occurrences');
ok(!/Pre-flight is unknown/.test(js),'pre-flight no longer restates the outage');
has(js,"'on disk · unverified'","stack badge says unverified, not mint 'on disk'");
has(js,'class="badge ${bc}"','badge class computed from what verified it');
ok(!/\$\{badge\}/.test(js)||/const badge=`<span class="badge \$\{bc\}">/.test(js),'every ${badge} placeholder has a declaration');
ok(/\.badge\.dim\{/.test(style),'.badge.dim style exists');
has(js,'<span class="unver">size unverified</span>','unknown size labelled, never a bare dash');
has(js,'on disk · size unverified','inventory wording matches');
has(js,"b.textContent='no log source'",'log badge says what is missing');
ok(!/'\/v1\/models down'/.test(js),'no endpoint jargon in user-facing badges');

/* ---------- #11 breakpoints + folded stack ---------- */
console.log('\n#11 1024px breakpoint, folded model stack');
ok(/@media \(max-width:1024px\) and \(min-width:721px\)/.test(style),'new 1024 breakpoint band');
const m1024=style.slice(style.indexOf('@media (max-width:1024px)'),style.indexOf('@media (max-width:720px)'));
ok(/grid-template-columns:minmax\(0,1fr\) 380px!important/.test(m1024),'two real tracks, no 14px orphan track');
ok(/grid-column:1 \/ -1/.test(m1024),'rail spans the full width as a strip');
ok(/\.rail\{[^}]*flex-direction:row/.test(m1024),'rail lays out horizontally there');
ok(/@media \(max-width:1180px\)/.test(style)&&/@media \(max-width:720px\)/.test(style),'1180 and 720 bands still present');
const m1180=style.slice(style.indexOf('@media (max-width:1180px)'),style.indexOf('@media (max-width:1024px)'));
ok(/\.work\{[^}]*display:block/.test(m1180),'stacked mode uses block flow (a 1-column grid collapsed its rows to 0px)');
ok(/html,body\{height:auto\}/.test(m1180)&&/\.app\{height:auto/.test(m1180),'stacked mode releases the 100% shell height so the document scrolls');
ok(!/grid-template-columns:1fr!important/.test(m1180),'no leftover single-column grid with a fixed-height shell');
ok(/\.rail,\.mid,\.monitor\{[^}]*overflow:visible[^}]*margin-bottom/.test(m1180),'stacked panes grow to content and keep their gap');
ok(/\.work\{[^}]*display:grid/.test(m1024),'1024 band restores the grid shell it needs');
ok(/grid-auto-rows:max-content/.test(m1024)&&/align-items:start/.test(m1024),'1024 band sizes rows to content instead of stretching the preview into dead space');
ok(!/overflow-y:auto/.test(m1024)&&!/height:100%/.test(m1024),'1024 band stays in document flow, like the stacked bands (sticky bar needs the document as scrollport)');
ok(/\.rail,\.mid,\.monitor\{[^}]*margin-bottom:0/.test(m1024),'1024 band leaves the row gap to the grid');
ok(/<details class="fold" id="stackFold" open>/.test(markup),'model stack folds, open by default');
const sumTag=markup.match(/<summary>Model stack[\s\S]*?<\/summary>/);
ok(!!sumTag&&/id="stackMode"/.test(sumTag[0])&&/id="stackSum"/.test(sumTag[0]),'summary keeps the mode pill and gains a total');
ok(/<div class="fbody" id="stack">/.test(markup),'slots render inside the fold body');
has(js,"$('#stackSum')",'renderStack fills the fold summary');
const foldDepth=(sumTag?sumTag[0]:'')&&markup.slice(markup.indexOf('<details class="fold"'),markup.indexOf('</details>'));
ok(foldDepth&&/id="sumFit"/.test(foldDepth),'totals stay inside the folded card');
ok((markup.match(/<details/g)||[]).length===(markup.match(/<\/details>/g)||[]).length,'details tags balanced');

/* ---------- the 1.1/1.2 work the merge had to preserve ---------- */
console.log('\nmerge guard: FL2VA first_frame survived · the UPSCALE studio was removed in 1.52');
ok((js.match(/first_frame/g)||[]).length>=4,'FL2VA sends first_frame (js)');
ok(/Photo 1 is sent as the body key/.test(js)&&/first_frame/.test(js),'  and still explains the 1.2 fix to the user');
ok((js.match(/input_reference/g)||[]).length>=1&&!/FL2VA[^.]{0,60}input_reference/.test(js.replace(/first_frame[^.]*\./g,'')),'input_reference stays a Ref2VA-only key');
/* 1.52: the studio kept failing, so the mode was removed. Its markup and functions stay in the
   file (the sidecar routes are still real for scripts) but nothing can reach them any more. */
ok((markup.match(/id="upPane"/g)||[]).length===1,'  studio markup is still present and inert');
ok((js.match(/data-up="1"/g)||[]).length===0,'  1.52: the UPSCALE tab button is gone');
ok(/function enterStudio\(\)\{[\s\S]{0,240}(removed in 1\.52|not offered in this build)/.test(js),'  1.52: enterStudio refuses to open the studio');
ok(/S\.studio=false;/.test(js)&&!/S\.studio=\(o\.studio===true\)/.test(js),'  1.52: saved state cannot restore studio mode');
ok(/function upResume\(\)\{[^}]*removed with the studio/.test(js),'  1.52: no studio resume, so nothing sets S.upBusy');
has(js,'function upLoadEngines(','  engine list loader (kept, unreachable)');
has(js,'function upRun(','  studio run path (kept, unreachable)');
has(js,"'/upscale/studio'","  the sidecar routes stay documented for scripts");
ok(/\.up-only\{display:none!important\}/.test(css),'  panes hidden by default');
ok(/body\.studio \.up-only\{display:none!important\}/.test(css),'  1.52: even body.studio cannot reveal them');
ok(/body\.studio \.gen-only\{display:none!important\}/.test(css),'  generator-hide rule untouched');
ok(!/\.tabs\{grid-template-columns:repeat\(5,1fr\)\}/.test(css),'  no leftover 5-across tab grid');
ok((markup.match(/id="upGoBtn"/g)||[]).length===1,'  studio keeps its own Generate button (never shown)');

/* ---------- version + wiring ---------- */
console.log('\nmerge guard: this page is 1.5 on its own port');
ok(/<title>Telamisu v1\.0\.\d<\/title>/.test(html),'titled with the current revision');
ok(!/8792/.test(html),'no reference to the 1.2 sidecar port');
ok(!/hub-1\.2/.test(html),'no reference to the 1.2 folder');
const hubLine=(js.match(/const HUB\s*=\s*'[^']+'/)||[])[0]||'';
/* 1.0.x: HUB is built from the PORT resolver (localStorage > ?port= > '8796') */
const hubPorted=/const HUB\s*=\s*'http:\/\/127\.0\.0\.1:'\s*\+\s*PORT/.test(js);
ok(/const HUB\s*=\s*'http:\/\/127\.0\.0\.1:879[3-9]'/.test(js)||(hubPorted&&/return '8796'/.test(js)),'sidecar base URL is a hub port', hubLine);
ok(!/8790/.test(js)||/8793/.test(js),'nothing still points at the 1.0 sidecar port');

/* ---------- structural sanity ---------- */

console.log('\nstructure');
scripts.forEach((s,i)=>{ let e=null; try{ new vm.Script(s); }catch(err){ e=err.message; }
  ok(!e,'script block '+(i+1)+' parses'+(e?' — '+e:''),'('+(s.length)+' chars)'); });
const ids=[...markup.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]);
const dup=ids.filter((v,i)=>ids.indexOf(v)!==i);
ok(dup.length===0,'unique element ids ('+ids.length+' checked)',dup.join(', '));
['statusBanner','sbTag','sbText','sbStart','actionBar','stackFold','stackSum','presetShuffle','presetChips','prompt','log','qList'].forEach(i=>ok(ids.includes(i),'id present: '+i));
ok(!/class="restart|\.restart\{/.test(html),'dead .restart rule removed with its 9px type');

/* ---------- contrast on the new / changed text ---------- */
console.log('\ncontrast (WCAG AA 4.5:1 body, 3:1 disabled/large)');
const pairs=[
  ['tagline','#9aa4b1','#12151a',4.5],['.cc pill','#9aa4b1','#0f1216',4.5],['.note','#9aa4b1','#14171c',4.5],
  ['.badge.dim','#9aa4b1','#0f1216',4.5],['.unver','#7f8996','#0f1216',4.5],['.prow .rl','#9aa4b1','#14171c',4.5],
  ['.ppreview .pl','#9aa4b1','#0b0d10',4.5],['.ppreview .pm','#7f8996','#0b0d10',4.5],
  ['.banner.up text','#9aa4b1','#0f1815',4.5],['.banner.off text','#f5cf92','#1c160e',4.5],
  ['.banner.down text','#ffb3b3','#1d1113',4.5],['.banner .act','#ffd88f','#2c2213',4.5],
  ['.cli code','#c8d0da','#101318',4.5],['.chipbtn','#9aa4b1','#0f1216',4.5],['.tab .t2','#9aa4b1','#101318',4.5],
  ['.stage .st','#9aa4b1','#0f1216',4.5],['pre#log','#c8d0da','#0b0d10',4.5],['footer.bot','#9aa4b1','#101318',4.5],
  ['.logh .sim','#f0b429','#241f12',4.5],['.link mint','#6ee7b7','#14171c',4.5],['.rnd','#9aa4b1','#101318',4.5],
  ['go disabled (3:1)','#767480','#1c1c21',3],['tab disabled (3:1)','#767480','#1c1c21',3],
  ['.encard.off (studio)','#7f8996','#111419',4.5]];
let worst=99;
pairs.forEach(([n,f,b,min])=>{ const c=cr(f,b); worst=Math.min(worst,c);
  const pass=c>=min; if(!pass&&min===4.5) warns++;
  ok(pass,n+' '+f+' on '+b+' = '+c.toFixed(2)+':1',(pass?'':'needs '+min+':1')); });
info('worst pair '+worst.toFixed(2)+':1');

console.log('\n'+(fails?('FAILURES: '+fails+'  (warnings '+warns+')'):'ALL TELA 1.5 CHECKS PASSED'));
process.exit(fails?1:0);
