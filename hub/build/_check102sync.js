/* _check102sync.js — verifies the Telamisu 1.0.2 feature: synced compare playback.
   Whichever clip is played becomes the master, the follower mirrors its timestamp
   (drift > 0.3 s corrected), the shorter one stops on its last frame with an END tag
   while the longer plays on, one shared transport bar, SYNC pill on by default.
   Run: node _check102sync.js [path]   (default: ..\telamisu.html; exit 0 = all good) */
const fs=require('fs'), path=require('path'), vm=require('vm');
const FILE=process.argv[2]||path.join(__dirname,'..','telamisu.html');
const html=fs.readFileSync(FILE,'utf8');
const style=html.slice(html.indexOf('<style>')+7,html.indexOf('</style>'));
const js=(html.match(/<script>([\s\S]*?)<\/script>/g)||[]).join('\n').replace(/<\/?script>/g,'');
let fail=0;
const ok=(c,m,extra)=>{ console.log((c?'  ok   ':'  FAIL ')+m+(extra?'   '+extra:'')); if(!c) fail++; };

console.log('\n=== Telamisu 1.0.2 · synced compare ===');
console.log('  file '+FILE+'  '+html.length+' chars');

/* ---------- 1 · version identity (any 1.0.x release; the three version strings must agree) ---------- */
console.log('\n1  version identity');
ok(/<title>Telamisu v1\.0\.\d+<\/title>/.test(html),'title carries a v1.0.x version');
ok(/by KNC Studio<\/span> v1\.0\.\d+<\/span>/.test(html),'brand pill carries a v1.0.x version');
ok(/Telamisu 1\.0\.\d+ · local engine console/.test(html),'session card carries a 1.0.x version');
const vt=(html.match(/<title>Telamisu v(1\.0\.\d+)<\/title>/)||[])[1];
const vp=(html.match(/by KNC Studio<\/span> v(1\.0\.\d+)<\/span>/)||[])[1];
const vf=(html.match(/Telamisu (1\.0\.\d+) · local engine console/)||[])[1];
ok(vt&&vt===vp&&vp===vf,'title, pill and footer all agree',vt);

/* ---------- 2 · styles ---------- */
console.log('\n2  styles');
ok(/\.cmphead\{[^}]*display:flex/.test(style),'.cmphead header row');
ok(/\.syncpill\{/.test(style),'pill base style');
ok(/\.syncpill\.on\{[^}]*var\(--mint\)/.test(style),'pill ON takes the mint accent');
ok(/\.syncpill\[disabled\]\{[^}]*color:var\(--dis-fg\)/.test(style),'pill greys out with the disabled palette (no opacity) when disabled');
ok(/\.cmpbar\{[^}]*display:flex/.test(style),'transport bar flexes');
ok(/\.cmpbar \.pp\{/.test(style)&&/\.cmpbar \.pp\.rst\{/.test(style),'play + restart buttons styled');
ok(/\.cmpbar input\[type=range\]\{[^}]*accent-color:var\(--mint\)/.test(style),'scrubber follows the accent');
ok(/\.cmp \.vidwrap\{position:relative\}/.test(style),'.vidwrap is a positioning context');
ok(/\.cmp \.endtag\{[^}]*display:none/.test(style),'.endtag hidden by default');
ok(/\.cmp \.vidwrap\.done \.endtag\{display:block\}/.test(style),'.done reveals the END tag');
ok(/\.cmp \.vidwrap\.done video\{filter:/.test(style),'.done dims the finished clip');

/* ---------- 3 · markup + wiring ---------- */
console.log('\n3  markup and wiring');
['cmpSync','cmpPlay','cmpSeek','cmpTime','cmpMaster','cmpRestart','cmpStA','cmpStB'].forEach(id=>
  ok(js.includes('id="'+id+'"'),'id='+id+' present'));
['cmpTeardown','cmpSyncInit','cmpMaster','cmpBarTime','cmpStatus','cmpPair','cmpFmt'].forEach(f=>
  ok(js.includes('function '+f+'('),'function '+f+' defined'));
ok(/cmpTeardown\(\);/.test(js),'renderCompare tears the old pair down');
ok(js.indexOf('function cmpTeardown(')>js.indexOf('function renderCompare('),'engine defined after its renderer');
ok(/if\(sync\) cmpSyncInit\(\);/.test(js),'bar is wired only when sync is on');

/* ---------- 4 · behaviour semantics ---------- */
console.log('\n4  behaviour');
ok(/const sync=bothVid && S\.syncCmp!==false/.test(js),'sync ON by default for two videos');
ok(/const bothVid=a\.kind!=='image' && b\.kind!=='image'/.test(js),'image+video pair stands down from sync');
ok(/S\.syncCmp=!\(S\.syncCmp!==false\)/.test(js),'pill toggles and re-renders');
ok(/,'syncCmp'\];/.test(js),"syncCmp joins PERSIST_KEYS");
ok(/\$\('#cmpSync'\)/.test(js)||js.includes('cmpSync'),'pill is looked up by id');
ok(/\$\{sync\?'':' controls'\}/.test(js),'native controls only when sync is off');
ok(/<video src="\$\{it\.url\}"[^\n]*muted/.test(js),'both clips always muted');
ok(/Math\.abs\(o\.currentTime-v\.currentTime\)>0\.3/.test(js),'drift guard at 0.3 s');
ok(/v\.onended[\s\S]{0,220}classList\.add\('done'\)/.test(js),'ended clip wears the done/END state');
ok(/<span class="endtag">END<\/span>/.test(js),'END tag markup');
ok(/if\(!v\.ended && t<=v\.duration\)/.test(js),'scrub clamps each clip to its own duration');
ok(/m\.ended\)\{[\s\S]{0,300}currentTime=0/.test(js),'play after END restarts both');
ok(/CMP_LOCK/.test(js)&&/CMP_DRAG/.test(js),'mirror lock + drag guard state exist');
ok(/v\.ontimeupdate=\(\)=>\{[\s\S]{0,60}v!==CMP_M/.test(js),'only the master drives timeupdate');

/* ---------- 5 · hygiene ---------- */
console.log('\n5  hygiene');
const scripts=[...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m=>m[1]);
scripts.forEach((s,i)=>{ let e=null; try{ new vm.Script(s); }catch(err){ e=err.message; }
  ok(!e,'script block '+(i+1)+' parses'+(e?' — '+e:'')); });
const ids=[...html.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]);
const dup=ids.filter((v,i)=>ids.indexOf(v)!==i&&v!=='diskFree');
ok(dup.length===0,'unique element ids ('+ids.length+' checked)',dup.join(', '));
ok(!/\r/.test(html),'LF-only');
ok(!/\uFFFD/.test(html),'no replacement characters (no mojibake)');
ok(/<\/html>\s*$/.test(html),'document closed');

console.log('\n'+(fail?'FAILURES: '+fail:'ALL 1.0.2 SYNC CHECKS PASSED'));
process.exit(fail?1:0);