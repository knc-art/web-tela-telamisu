/* _verify102page.js — page-level hygiene for the served Telamisu page. Replaces the 1.52/1.53
   _verify*page scripts, which hardcoded %TELA_HOME% paths. Checks: encoding (LF-only, real UTF-8,
   no U+FFFD), version consistency against the repo VERSION file, the hub port wiring, and the
   compare panel anchors the sync feature hangs on.
   Run: node _verify102page.js [path]   (default: ..\telamisu.html; exit 0 = all good) */
const fs=require('fs'), path=require('path');
const FILE=process.argv[2]||path.join(__dirname,'..','telamisu.html');
const raw=fs.readFileSync(FILE);
const h=raw.toString('utf8');
let fail=0;
const ok=(c,m,extra)=>{ console.log((c?'  ok   ':'  FAIL ')+m+(extra?'   '+extra:'')); if(!c) fail++; };

console.log('\n=== Telamisu 1.0.2 page verification ===');
console.log('  file '+FILE+'  '+raw.length+' bytes  '+h.split('\n').length+' lines');

/* ---------- encoding ---------- */
ok(!/\r/.test(h),'no CR anywhere (LF-only)');
ok(!/\uFFFD/.test(h),'no U+FFFD replacement characters');
ok(Buffer.from(h,'utf8').toString('utf8')===h,'UTF-8 round-trips');
ok(/<\/html>\s*$/.test(h),'document closed');

/* ---------- version consistency ---------- */
const verFile=path.join(__dirname,'..','..','VERSION');   /* repo root, two levels up from hub\build */
const VER=fs.existsSync(verFile)?fs.readFileSync(verFile,'utf8').trim():null;
ok(VER!==null,'VERSION file exists');
ok(/^1\.0\.\d+$/.test(VER||''),'VERSION says a 1.0.x release', VER);
if(VER){
  ok(h.includes('<title>Telamisu v'+VER+'</title>'),'title matches VERSION');
  ok(h.includes('by KNC Studio</span> v'+VER+'</span>'),'brand pill matches VERSION');
  ok(h.includes('Telamisu '+VER+' \u00b7 local engine console'),'session card matches VERSION');
}

/* ---------- hub wiring ---------- */
ok(/return '8796';/.test(h),'PORT resolver defaults to 8796');
ok(/const HUB\s*=\s*'http:\/\/127\.0\.0\.1:'\s*\+\s*PORT/.test(h),'HUB built from PORT');
ok(/localStorage\.getItem\('telamisu\.port'\)/.test(h),'port override remembered');
ok(/http:\/\/127\.0\.0\.1:8765/.test(h),'engine still :8765');

/* ---------- compare anchors (the sync feature hangs on these) ---------- */
['id="cmp"','function renderCompare(','id="cmpBtn"','function revealAt(','cmpSyncInit','cmpTeardown','endtag'].forEach(s=>
  ok(h.includes(s),'anchor present: '+s));
ok(/<div class="histh">History <span><button class="ghost sm" id="cmpBtn">/.test(h),'Compare button in the History row');

/* ---------- size sanity ---------- */
ok(raw.length>250000&&raw.length<400000,'size sane for a 1.x page', raw.length+' bytes');

console.log('\n'+(fail?'FAILURES: '+fail:'ALL PAGE CHECKS PASSED'));
process.exit(fail?1:0);