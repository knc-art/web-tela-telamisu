/* _check103.js — verifies the Telamisu 1.0.3 feature: earned autoplay, aspect-ratio
   letterboxing and compare full screen.
     1. the main player plays a picked clip only when it just finished generating
     2. video AND image letterbox (object-fit:contain) in the column and in full screen
     3. the Compare panel goes full screen as one piece, clips letterboxed
   Run: node _check103.js [path]   (default: ..\telamisu.html; exit 0 = all good) */
const fs=require('fs'), path=require('path'), vm=require('vm');
const FILE=process.argv[2]||path.join(__dirname,'..','telamisu.html');
const html=fs.readFileSync(FILE,'utf8');
const style=html.slice(html.indexOf('<style>')+7,html.indexOf('</style>'));
const js=(html.match(/<script>([\s\S]*?)<\/script>/g)||[]).join('\n').replace(/<\/?script>/g,'');
const count=(re)=>(html.match(re)||[]).length;
let fail=0;
const ok=(c,m,extra)=>{ console.log((c?'  ok   ':'  FAIL ')+m+(extra?'   '+extra:'')); if(!c) fail++; };

console.log('\n=== Telamisu 1.0.3 · earned autoplay, ratios, compare fullscreen ===');
console.log('  file '+FILE+'  '+html.length+' chars');

/* ---------- 1 · version identity 1.0.3 ---------- */
console.log('\n1  version identity 1.0.3');
ok(/<title>Telamisu v1\.0\.3<\/title>/.test(html),'title says v1.0.3');
ok(/by KNC Studio<\/span> v1\.0\.3<\/span>/.test(html),'brand pill says v1.0.3');
ok(/Telamisu 1\.0\.3 · local engine console/.test(html),'session card says 1.0.3');

/* ---------- 2 · earned autoplay ---------- */
console.log('\n2  earned autoplay');
ok(/function openOut\(it,auto\)\{/.test(js),'openOut takes the auto flag');
ok(/openInPlayer\(it\.url, it\.kind==='image'\?'image':'video', it\.name, auto\)/.test(js),'openOut passes it through');
ok(/function openInPlayer\(url, kind, label, auto\)\{/.test(js),'openInPlayer takes the auto flag');
ok(/v\.loop=false; if\(auto\)\{ const pr=v\.play\(\);/.test(js),'loop pinned off, play() behind the flag');
const oip=js.slice(js.indexOf('function openInPlayer('),js.indexOf('function markCurCard('));
ok((oip.match(/const pr=v\.play\(\)/g)||[]).length===1&&/if\(auto\)\{ const pr=v\.play\(\)/.test(oip),'openInPlayer is the only player play(), behind the flag');
ok(count(/openOut\(mine,true\)/g)===3,'all three generation-finish paths pass auto (3 found)');
ok(/openInPlayer\(ENGINE\+'\/v1\/videos\/'\+jobId\+'\/content', ext==='\.'?\/?\/?'image':'video', 'job '\+jobId, true\)/.test(js)||
   /'job '\+jobId, true\)/.test(js),'settleJob plays the finished job');
ok(/'video',String\(s\.name\),true\)/.test(js),'finishUpscale plays the finished render');
ok(/\?'image':'video',String\(s\.name\),true\)/.test(js),'upDone plays the finished render');
ok(/openOut\(it\);/.test(js),'history card click stays paused');
ok(/openInPlayer\(HUB\+'\/outputs\/file\?name='\+encodeURIComponent\(String\(S\.upJob\.name\)\)/.test(js),'"Show in player" stays paused');

/* ---------- 3 · aspect ratio letterboxing ---------- */
console.log('\n3  aspect ratio');
ok(/id="frame"[^>]*object-fit:contain/.test(html),'player video letterboxes');
ok(/id="frameImg"[^>]*object-fit:contain/.test(html),'player image letterboxes');
ok(/id="frameImg"[^>]*max-height:420px/.test(html),'player image shares the video box');
ok(/\.player:fullscreen video,\.player:fullscreen img\{[^}]*object-fit:contain/.test(style),':fullscreen media letterboxes');
ok(/\.player:-webkit-full-screen video[^{]*\{[^}]*object-fit:contain/.test(style),'-webkit-full-screen media letterboxes');
ok(/style="width:100%;height:auto;object-fit:contain;border-radius:6px/.test(js),'compare clips letterbox');

/* ---------- 4 · compare full screen ---------- */
console.log('\n4  compare fullscreen');
ok(js.includes('id="cmpFs"'),'FULL SCREEN button in the panel header');
ok(/class="syncpill" id="cmpFs"/.test(js),'reuses the pill styling');
ok(/function cmpFsToggle\(\)\{/.test(js),'cmpFsToggle defined');
ok(js.indexOf('function cmpFsToggle(')>js.indexOf("const fsb=$('#cmpFs')"),'defined after it is wired (hoisted, fine)');
ok(/const fsb=\$\('#cmpFs'\); if\(fsb\) fsb\.addEventListener\('click',cmpFsToggle\)/.test(js),'button wired');
ok(/c\.requestFullscreen\|\|c\.webkitRequestFullscreen/.test(js),'fullscreen request with webkit fallback');
ok(/document\.exitFullscreen\|\|document\.webkitExitFullscreen/.test(js),'exit path too');
ok(/b\.classList\.toggle\('on',!!document\.fullscreenElement&&document\.fullscreenElement\.id==='cmp'\)/.test(js),'pill lights while the panel is the fullscreen element');
ok(/\.cmp\.on:fullscreen\{[^}]*background:#080a0c/.test(style),'black stage in fullscreen');
ok(/\.cmp\.on:fullscreen video,\.cmp\.on:fullscreen img\{[^}]*max-height:calc\(100vh - 150px\)!important;object-fit:contain!important/.test(style),'clips letterboxed under header+captions');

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
ok(!/Â·/.test(html),'no double-encoded middot');
ok(/<\/html>\s*$/.test(html),'document closed');

console.log('\n'+(fail?'FAILURES: '+fail:'ALL 1.0.3 CHECKS PASSED'));
process.exit(fail?1:0);