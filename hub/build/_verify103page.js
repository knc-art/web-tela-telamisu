/* _verify103page.js — page-level hygiene for the served Telamisu page, the 1.0.3 edition of
   _verify102page.js. Same contract (encoding, version consistency against the repo VERSION
   file, hub port wiring) plus the anchors the three 1.0.3 features hang on.
   Run: node _verify103page.js [path]   (default: ..\telamisu.html; exit 0 = all good) */
const fs=require('fs'), path=require('path');
const FILE=process.argv[2]||path.join(__dirname,'..','telamisu.html');
const raw=fs.readFileSync(FILE);
const h=raw.toString('utf8');
let fail=0;
const ok=(c,m,extra)=>{ console.log((c?'  ok   ':'  FAIL ')+m+(extra?'   '+extra:'')); if(!c) fail++; };

console.log('\n=== Telamisu 1.0.3 page verification ===');
console.log('  file '+FILE+'  '+raw.length+' bytes  '+h.split('\n').length+' lines');

/* ---------- encoding ---------- */
ok(!/\r/.test(h),'no CR anywhere (LF-only)');
ok(!/\uFFFD/.test(h),'no U+FFFD replacement characters');
ok(!/Â·/.test(h),'no double-encoded middot (the snapshot trap)');
ok(Buffer.from(h,'utf8').toString('utf8')===h,'UTF-8 round-trips');
ok(/<\/html>\s*$/.test(h),'document closed');

/* ---------- version consistency ---------- */
const verFile=path.join(__dirname,'..','..','VERSION');   /* repo root, two levels up from hub\build */
const VER=fs.existsSync(verFile)?fs.readFileSync(verFile,'utf8').trim():null;
ok(VER!==null,'VERSION file exists');
ok(/^1\.0\.3$/.test(VER||''),'VERSION says 1.0.3', VER);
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

/* ---------- 1.0.3 anchors (the features hang on these) ---------- */
['function openOut(it,auto){','function openInPlayer(url, kind, label, auto){','v.loop=false; if(auto){',
 'function cmpFsToggle(','id="cmpFs"','.cmp.on:fullscreen','id="cmp"','function renderCompare('].forEach(s=>
  ok(h.includes(s),'anchor present: '+s));

/* ---------- size sanity ---------- */
ok(raw.length>250000&&raw.length<400000,'size sane for a 1.x page', raw.length+' bytes');

console.log('\n'+(fail?'FAILURES: '+fail:'ALL PAGE CHECKS PASSED'));
process.exit(fail?1:0);