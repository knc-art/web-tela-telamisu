/* _cdp103.js - live verification of the three 1.0.3 behaviours against the served page,
   driven over the DevTools protocol (Edge/Chrome headless). Not part of the sweep: it needs
   the sidecar on :8796 and a browser binary. Checks:
     1. picking a history card loads the player PAUSED (autoplay is only for fresh renders)
     2. an image and a video in the player letterbox (object-fit:contain, sane boxes)
     3. the compare panel's FULL SCREEN button fullscreen-requests #cmp with letterboxed clips
   Run: node _cdp103.js            (headless: checks 1-2 + panel state)
        node _cdp103.js --headful  (also drives check 3 - the fullscreen gate needs an
                                    OS-activated window, which headless never gets)
   exit 0 = all good */
'use strict';
const { spawn, spawnSync } = require('child_process'), http = require('http'), fs = require('fs'), os = require('os'), path = require('path');
const PAGE_URL = 'http://127.0.0.1:8796/';
/* random port: a stale headless from an earlier run may still hold the old one, and then
   /json/list answers from the OLD instance (old profile, old localStorage) */
const PORT = 9333 + Math.floor(Math.random() * 400);
const CHROME = ['C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
  'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe'].find(p => fs.existsSync(p));
if (!CHROME) { console.log('no Edge/Chrome found'); process.exit(1); }
const PROFILE = path.join(os.tmpdir(), 'cdp103-profile-' + Date.now());
/* headful on purpose (--headful): headless=new rejects requestFullscreen at the gesture gate
   even for real Input events ("blocked by the browser"), so the fullscreen leg needs a real
   window; the rest of the checks pass in either mode */
const HEADFUL = process.argv.includes('--headful');
const chrome = spawn(CHROME, [].concat(HEADFUL ? [] : ['--headless=new'], ['--remote-debugging-port=' + PORT, '--user-data-dir=' + PROFILE,
  '--no-first-run', '--no-default-browser-check', '--window-size=1440,900', '--autoplay-policy=user-gesture-required', 'about:blank']), { stdio: 'ignore', detached: true });

const get = (u) => new Promise((res, rej) => http.get(u, r => { let d = ''; r.on('data', c => d += c); r.on('end', () => res(d)); }).on('error', rej));
const sleep = (ms) => new Promise(r => setTimeout(r, ms));
let fail = 0;
const ok = (c, m, extra) => { console.log((c ? '  ok   ' : '  FAIL ') + m + (extra !== undefined ? '   ' + JSON.stringify(extra) : '')); if (!c) fail++; };

(async () => {
  /* attach */
  let target = null;
  for (let i = 0; i < 30 && !target; i++) {
    await sleep(1000);
    try { target = (JSON.parse(await get('http://127.0.0.1:' + PORT + '/json/list')) || []).find(t => t.type === 'page'); } catch {}
  }
  if (!target) throw new Error('no debug target after 30 s');
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });
  let mid = 0; const pending = new Map();
  ws.onmessage = (ev) => { const m = JSON.parse(ev.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); } };
  const send = (method, params) => new Promise((res) => { const id = ++mid; pending.set(id, res); ws.send(JSON.stringify({ id, method, params: params || {} })); });
  const ev = async (expr, gesture) => {
    const r = await send('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true, userGesture: !!gesture });
    if (r.result && r.result.exceptionDetails) return { __err: r.result.exceptionDetails.exception && r.result.exceptionDetails.exception.description };
    return r.result && r.result.result ? r.result.result.value : undefined;
  };
  await send('Runtime.enable'); await send('Page.enable');
  try { await send('Emulation.setFocusEmulationEnabled', { enabled: true }); } catch {}
  await send('Page.navigate', { url: PAGE_URL });
  await sleep(3500);

  console.log('\n=== live 1.0.3 verification (' + PAGE_URL + ') ===');

  /* 0 · the page is 1.0.3 */
  const t0 = await ev('document.title');
  ok(t0 === 'Telamisu v1.0.3', 'title is v1.0.3', t0);

  /* 1 · picking a video card loads the player paused */
  const nCards = await ev("document.querySelectorAll('.hcard').length");
  console.log('  (' + nCards + ' history cards)');
  await ev("document.querySelectorAll('.hcard')[0].click()", true);
  await sleep(4000);
  const v1 = await ev("(()=>{const v=document.getElementById('frame');return {paused:v.paused,ct:+v.currentTime.toFixed(2),loop:v.loop,of:getComputedStyle(v).objectFit,mh:getComputedStyle(v).maxHeight,disp:getComputedStyle(v).display,src:v.src.split('/').pop().slice(0,40),nw:v.naturalWidth,nh:v.naturalHeight,rs:v.readyState};})()");
  console.log('  frame after card pick: ' + JSON.stringify(v1));
  ok(v1.disp === 'block' && v1.rs >= 2, 'video loaded metadata and a frame', v1.src + ' rs=' + v1.rs);
  ok(v1.paused === true, 'picking a card does NOT autoplay', 'paused=' + v1.paused + ' ct=' + v1.ct);
  ok(v1.ct === 0, 'sits on the first frame', v1.ct);
  ok(v1.loop === false, 'loop pinned off', v1.loop);
  ok(v1.of === 'contain', 'video letterboxes in the column', v1.of);

  /* 2 · the image in the player letterboxes */
  const imgIdx = await ev("(()=>{const c=[...document.querySelectorAll('.hcard')];return c.findIndex(x=>(x.textContent||'').match(/\\.png/i));})()");
  if (imgIdx >= 0) {
    await ev("document.querySelectorAll('.hcard')[" + imgIdx + "].click()", true);
    await sleep(2000);
    const i1 = await ev("(()=>{const im=document.getElementById('frameImg'),v=document.getElementById('frame');return {disp:getComputedStyle(im).display,vid:getComputedStyle(v).display,of:getComputedStyle(im).objectFit,mh:getComputedStyle(im).maxHeight,nw:im.naturalWidth,nh:im.naturalHeight,cw:im.clientWidth,ch:im.clientHeight};})()");
    console.log('  frameImg after image pick: ' + JSON.stringify(i1));
    ok(i1.disp === 'block' && i1.vid === 'none' && i1.nw > 0, 'image shows, video hides', i1);
    ok(i1.of === 'contain', 'image letterboxes', i1.of);
    ok(i1.mh === '420px', 'image shares the 420 px box', i1.mh);
  } else console.log('  (no .png card found - image check skipped)');

  /* 3 · compare panel + fullscreen — reload first, then clear whatever selection loadState
     restored from the first half of this run (card clicks toggle), then pick two videos */
  await send('Page.navigate', { url: PAGE_URL });
  await sleep(3000);
  const sel0 = await ev("[...document.querySelectorAll('.hcard')].map((x,i)=>x.classList.contains('sel')?i:-1).filter(i=>i>=0)");
  console.log('  restored sel after reload: ' + JSON.stringify(sel0));
  for (const i of sel0) { await ev("document.querySelectorAll('.hcard')[" + i + "].click()", true); await sleep(300); }
  await ev("document.querySelectorAll('.hcard')[0].click()", true);
  await sleep(1000);
  await ev("document.querySelectorAll('.hcard')[1].click()", true);
  await sleep(1500);
  console.log('  sel: ' + await ev("[...document.querySelectorAll('.hcard')].map((x,i)=>x.classList.contains('sel')?i:null).filter(x=>x!==null).join(',')"));
  console.log('  caps: ' + await ev("[...document.querySelectorAll('#cmp .d')].map(x=>x.textContent.replace(/\\s+/g,' ').slice(0,44)).join(' || ')"));
  const cmp = await ev("(()=>{const c=document.getElementById('cmp');return {cls:c.className,on:c.classList.contains('on'),fs:!!document.getElementById('cmpFs'),fsTxt:(document.getElementById('cmpFs')||{}).textContent,vids:c.querySelectorAll('video').length};})()");
  console.log('  compare: ' + JSON.stringify(cmp));
  ok(cmp.on === true, 'panel open with two videos', cmp.cls);
  ok(cmp.fs === true && /FULL SCREEN/.test(cmp.fsTxt || ''), 'FULL SCREEN button in the header', cmp.fsTxt);
  ok(cmp.vids === 2, 'both clips present', cmp.vids);

  /* the requestFullscreen gesture: Runtime.evaluate's userGesture is not enough for the
     fullscreen API, so drive a real mouse click through Input.dispatchMouseEvent - and
     bring the window to front first: Blink's fullscreen gate checks OS-level window
     activation, which a detached (never-focused) window never gets */
  await send('Page.bringToFront');
  await sleep(500);
  const realClick = async (expr) => {
    await ev(expr + ".scrollIntoView({block:'center'})", true);
    await sleep(300);
    const r = await ev("(()=>{const b=" + expr + ";const q=b.getBoundingClientRect();return {x:q.x+q.width/2,y:q.y+q.height/2};})()");
    await send('Input.dispatchMouseEvent', { type: 'mousePressed', x: r.x, y: r.y, button: 'left', clickCount: 1 });
    await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: r.x, y: r.y, button: 'left', clickCount: 1 });
  };
  await ev("document.getElementById('cmpFs').addEventListener('click',()=>{window.__fsClicks=(window.__fsClicks||0)+1;},{once:true})");
  await realClick("document.getElementById('cmpFs')");
  await sleep(1200);
  console.log('  fs diagnostics: ' + JSON.stringify(await ev("({clicks:window.__fsClicks||0,enabled:document.fullscreenEnabled,blocked:(document.body.innerText.match(/blocked by the browser|not available in this browser/)||[])[0]||null,fe:document.fullscreenElement?document.fullscreenElement.id:null,focus:document.hasFocus(),hidden:document.hidden})")));
  const fsRes = await ev("(()=>{const v=document.querySelector('#cmp video');const r=v.getBoundingClientRect();const cs=getComputedStyle(v);return {fe:document.fullscreenElement?document.fullscreenElement.id:null,cls:document.getElementById('cmp').className,btn:document.getElementById('cmpFs').className,rect:{w:Math.round(r.width),h:Math.round(r.height)},of:cs.objectFit,mh:cs.maxHeight,vh:window.innerHeight};})()");
  console.log('  after FULL SCREEN: ' + JSON.stringify(fsRes));
  ok(fsRes.fe === 'cmp', '#cmp is the fullscreen element', fsRes.fe);
  ok(/\bon\b/.test(fsRes.btn || ''), 'pill lights while fullscreen', fsRes.btn);
  /* computed max-height resolves calc(100vh - 150px) to pixels: accept the resolved value
   when it equals the viewport height minus the 150px header allowance */
   const mhPx = parseFloat(fsRes.mh);
   ok(fsRes.of === 'contain' && Math.abs(mhPx - (fsRes.vh - 150)) < 2, 'clips letterboxed under the header', { of: fsRes.of, mh: fsRes.mh, vh: fsRes.vh });
  ok(fsRes.rect.w > 0 && fsRes.rect.h > 0 && fsRes.rect.h <= fsRes.vh - 100, 'clip fits the screen', { rect: fsRes.rect, vh: fsRes.vh });

  await realClick("document.getElementById('cmpFs')");   /* click again exits */
  await sleep(900);
  const exit = await ev("({fe:document.fullscreenElement?document.fullscreenElement.id:null,btn:(document.getElementById('cmpFs')||{}).className})");
  ok(exit.fe === null, 'exit fullscreen works, pill dims', exit);

  console.log('\n' + (fail ? 'FAILURES: ' + fail : 'LIVE 1.0.3 VERIFICATION PASSED'));
  try { ws.close(); } catch {}
  spawnSync('taskkill.exe', ['/PID', String(chrome.pid), '/T', '/F'], { stdio: 'ignore' });
  process.exit(fail ? 1 : 0);
})().catch(e => { console.log('CRASH: ' + e.message); try { spawnSync('taskkill.exe', ['/PID', String(chrome.pid), '/T', '/F'], { stdio: 'ignore' }); } catch {} process.exit(2); });