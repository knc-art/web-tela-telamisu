/* Functional check for the playback-review page keys (cloned for the 1.53 page).
   1.52 keys:
   Pulls the injected reviewStep() out of the BUILT page and runs it against stubs,
   so the list order, clamping and card marking are verified without a browser. */
const fs=require('fs'), path=require('path');
const P=path.join(__dirname,'..','hub-1.53','tela-hub-1.53.html');
const h=fs.readFileSync(P,'utf8');
let fails=0;
const ok=(c,m)=>{ console.log((c?'ok   ':'FAIL ')+m); if(!c) fails++; };

const src=h.slice(h.indexOf('function markCurCard(){'), h.indexOf("document.addEventListener('keydown',e=>{\n  if(e.key!=='PageUp'"));
ok(src.includes('function reviewStep(dir){'),'reviewStep present in the built page');

/* stubs the injected code closes over */
const H=[{key:'disk:a.png',name:'a.png',kind:'image'},{key:'eng:b',name:'b.mp4',kind:'video'},{key:'disk:c.mp4',name:'c.mp4',kind:'video'}];
const cards=[{cls:new Set(),n:0},{cls:new Set(),n:1},{cls:new Set(),n:2}];
const LOG=[];
const S={curOut:null};
let opened=null;
const ctx={
  HIST:()=>H, S, logLine:t=>LOG.push(t.replace(/<[^>]+>/g,'')),
  escapeHtml:t=>String(t), THUMBQ:[1,2],
  openOut:it=>{ opened=it; S.curOut={key:it.key,src:it.src,i:it.i}; HOLD.fn&&HOLD.fn(); },
  markCurCard:()=>{},
  $:sel=>cards.filter(c=>sel.includes('hcard')).map(c=>({dataset:{n:String(c.n)},scrollIntoView(){c.scrolled=true;},classList:{toggle(k,on){on?c.cls.add(k):c.cls.delete(k);}}}))
};
const HOLD={fn:null};
const run=new Function('HIST','S','logLine','escapeHtml','THUMBQ','openOut','$$','markCurCard',
  src+"return {reviewStep:reviewStep, markCurCard:markCurCard};")(
  ctx.HIST,ctx.S,ctx.logLine,ctx.escapeHtml,ctx.THUMBQ,ctx.openOut,ctx.$,(x)=>HOLD.fn&&HOLD.fn(x));
HOLD.fn=run.markCurCard;   /* openOut -> markCurCard now reaches the real painter */

/* PageDown with nothing loaded opens the newest card */
run.reviewStep(1);
ok(opened&&opened.key==='disk:a.png','PageDown from empty player opens the newest output');
ok(cards[0].cls.has('cur')&&!cards[1].cls.has('cur'),'the stepped card is marked .cur and the others are not');
/* next / next / clamp at the oldest */
run.reviewStep(1); ok(opened.key==='eng:b','second PageDown moves to the next (older) output');
run.reviewStep(1); ok(opened.key==='disk:c.mp4','third PageDown reaches the oldest output');
const before=LOG.length; run.reviewStep(1);
ok(opened.key==='disk:c.mp4'&&LOG.length===before+1&&/already at the oldest/.test(LOG[before]),'clamps at the oldest and says so once');
/* PageUp walks back */
run.reviewStep(-1); ok(opened.key==='eng:b','PageUp returns to the newer output');
run.reviewStep(-1); run.reviewStep(-1);
ok(opened.key==='disk:a.png','PageUp clamps at the newest output');
ok(cards[0].cls.has('cur')&&!cards[2].cls.has('cur'),'.cur follows the player across the whole walk');
/* empty list must not throw */
const empty=new Function('HIST','S','logLine','escapeHtml','THUMBQ','openOut','$$','markCurCard',
  src+"return reviewStep;")(()=>[],{curOut:null},()=>{},String,[],()=>{},()=>[],()=>{});
let threw=false; try{ empty(1); }catch(e){ threw=true; }
ok(!threw&&opened.key==='disk:a.png','an empty review list logs instead of throwing');

/* the key handler: page keys only, never while typing */
const kd=h.slice(h.indexOf("if(e.key!=='PageUp'&&e.key!=='PageDown')"), h.indexOf("reviewStep(e.key==='PageDown'?1:-1);")+40);
ok(/INPUT|TEXTAREA|SELECT/.test(kd)&&/preventDefault/.test(kd),'handler ignores fields and stops the page scroll');

/* item 2 · frames read-out in seconds */
ok(/function framesSec\(\)\{/.test(h)&&/default_fps\)\|\|24/.test(h),'framesSec() converts with the checkpoint fps (24 default)');
ok(/\$\{c\.k==='frames'\?framesSec\(\):v\}/.test(h),'the Frames label shows seconds');
ok(/k==='frames'\?framesSec\(\):S\[k\]/.test(h),'the Frames label follows the field while typing');

/* item 3 · brighter section hairlines */
ok(/--line:#414150; --line2:#54546a;/.test(h),'--line/--line2 brightened');
ok(/\.hcard\.cur\{border-color:var\(--amber\)/.test(h),'.hcard.cur style exists');
ok(h.split('--line:#2b2b31').length-1===0,'the old dim --line value is gone');

console.log(fails? 'REVIEW CHECK FAILED ('+fails+')' : 'ALL REVIEW CHECKS PASSED');
process.exit(fails?1:0);
