// v1.51 "Stop render" — structural checks on the rebuilt page
const fs=require('fs');
const P=process.argv[2]||'%TELA_HOME%/hub-1.51/tela-hub-1.51.html';
const t=fs.readFileSync(P,'utf8');
const body=t.slice(t.indexOf('<body')), js=t.slice(t.indexOf('<script'));
let fails=0;
const ck=(m,c,extra)=>{ console.log((c?'  ok   ':'  FAIL ')+m+(c||!extra?'':('  ['+extra+']'))); if(!c) fails++; };

const btn=body.match(/<button class="stop" id="stopBtn"[^>]*>Stop render<\/button>/);
ck('Stop render button exists in the action bar', !!btn, btn);
ck('it starts disabled', !!btn&&/ disabled/.test(btn[0]));
ck('it sits next to Generate/Run batch', /id="goBtn"[\s\S]{0,400}id="stopBtn"[\s\S]{0,400}id="qRunBtn"/.test(body));
ck('.actionbar .stop is styled', /\.actionbar \.stop\{[^}]*\}/.test(t));
ck('.stop has a disabled state', /\.actionbar \.stop:disabled\{/.test(t));
ck('.stop has a focus ring', /\.actionbar \.stop:focus-visible\{[^}]*outline:/.test(t));

ck('stopRender() defined once', (js.match(/async function stopRender\(\)/g)||[]).length===1);
ck('still path uses /image/cancel', /S\.imgBusy[\s\S]{0,400}HUB\+'\/image\/cancel'/.test(js));
ck('upscale path uses /upscale/studio/cancel', /S\.upBusy\)\{ await upCancel\(\)/.test(js));
ck('video path sends DELETE /v1/videos/<id>', /method:'DELETE'/.test(js)&&/ENGINE\+'\/v1\/videos\/'/.test(js));
ck('video fallback halts serve via killEngine()', /await killEngine\(\)/.test(js));
ck('second press is time-boxed (20 s)', /Date\.now\(\)-stopArmTs<20000/.test(js));
ck('batch queue is armed to stop', /QRUN\.stop=true/.test(js));
ck('UI settles after a stop (settleJob(false))', /settleJob\(false\)/.test(js.slice(js.indexOf('async function stopRender'))));
ck('pollers are stopped', /stopImgPoll\(\)[\s\S]{0,120}S\.imgBusy=false/.test(js)&&/stopJobPoll\(\); S\.busy=false/.test(js));
ck('wired to the button', /\$\('#stopBtn'\)\.addEventListener\('click',stopRender\)/.test(js));
ck('exposed as a global', /window\.stopRender=stopRender/.test(js));
ck('setBusyUI enables it', /stb\.disabled=!\(S\.busy\|\|S\.imgBusy\|\|S\.upBusy\)/.test(js));
ck('no duplicate stopBtn id', (t.match(/id="stopBtn"/g)||[]).length===1);
ck('LF only', !/\r/.test(t));
console.log(fails?('\nFAILURES: '+fails):'\nALL STOP-RENDER CHECKS PASSED');
process.exit(fails?1:0);
