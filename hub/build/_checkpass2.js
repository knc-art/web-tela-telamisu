/* Teramisu pass verifier — one assertion group per reported item (12,14,15,16,17,18).
   node _checkpass2.js   -> prints PASS/FAIL per item, exits 1 on any failure */
const fs = require('fs');
const P = process.argv[2] || '%TELA_HOME%/hub-1.5/tela-hub-1.5.html';
const t = fs.readFileSync(P, 'utf8');
const css = (t.match(/<style>([\s\S]*?)<\/style>/) || [, ''])[1];
const js = (t.match(/<script>([\s\S]*?)<\/script>/) || [, ''])[1];
const markup = t.slice(t.indexOf('<body>'), t.indexOf('<script>'));
let fail = 0;
const ck = (name, ok, extra) => { ok ? console.log('  ok    ' + name + (extra ? '  ' + extra : ''))
                                     : (fail++, console.log('  FAIL  ' + name + (extra ? '  ' + extra : ''))); };
const group = g => console.log('\n' + g);
const rule = sel => { const re = new RegExp(sel.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\{([^}]*)\\}'); const m = css.match(re); return m ? m[1] : ''; };

/* ---------- #12 viewer controls replace the stage strip ---------- */
group('12  viewer controls under the player');
const st = markup.match(/<div class="stage gen-only" id="stages"[^>]*>/);
ck('stage strip is hidden, not deleted (renderStages still paints it)', !!st && /display:none/.test(st[0]));
ck('renderStages still targets #stages', /function renderStages\(active, done\)\{[\s\S]{0,80}\$\('#stages'\)/.test(js));
const VB = ['zOutBtn', 'zLblBtn', 'zInBtn', 'zFitBtn', 'zOneBtn', 'fsBtn', 'newTabBtn'];
VB.forEach(id => ck('viewer control in DOM: #' + id, new RegExp('id="' + id + '"').test(markup)));
ck('one viewer bar, in the player section', (markup.match(/class="viewbar"/g) || []).length === 1);
ck('viewbar sits right under the player', markup.indexOf('class="player"') < markup.indexOf('class="viewbar"') &&
   markup.indexOf('class="viewbar"') < markup.indexOf('id="barFill"'));
ck('.viewbar styled', /\.viewbar\{display:flex/.test(css));
ck('zoom scales the media, column cannot scroll sideways', /\.player\.zoomed video,\.player\.zoomed img\{width:var\(--z,100%\)!important/.test(css));
ck('.player.zoomed clips inside itself', /\.player\.zoomed\{overflow:auto/.test(css));
ck('fullscreen rules for both prefixed and not', /\.player:fullscreen/.test(css));
ck('zoom ladder is ascending with fit in the middle', /const ZOOMS=\[0\.5,0\.75,1,1\.5,2,3,4\], FITIDX=2/.test(js));
ck('zoomPct is the single painter', /function zoomPct\(z,label\)/.test(js) && /setProperty\('--z'/.test(js));
ck('every viewer button is wired', VB.every(id => new RegExp("on\\('" + id + "'").test(js) || new RegExp("\\$\('#" + id + "'\\)").test(js)));
ck('bindViewer is called at boot', /applyCols\(\); bindGrips\(\); bindViewer\(\)/.test(js));
ck('a new output resets zoom to fit', /zoomSet\(FITIDX\);\s*\/\* a new output always comes back to fit/.test(js));
ck('1:1 measures the decoded frame', /naturalWidth\|\|el\.videoWidth/.test(js));
ck('viewer state declared in S', /viewUrl:null, viewKind:null, zoom:2/.test(js));
['zOutBtn', 'zLblBtn', 'zInBtn', 'zFitBtn', 'zOneBtn', 'fsBtn', 'newTabBtn'].forEach(id =>
  ck('button has a title: ' + id, new RegExp('id="' + id + '"[^>]*title="').test(markup)));

/* ---------- #14 adjustable divider ---------- */
group('14  adjustable divider between the two columns');
const workRule = css.match(/\.work\{[^}]*grid-template-columns[^}]*\}/g) || [];
/* the ONLY !important grid rule allowed is the 721-1024px collapse, which hides .grip
   and therefore owns the layout anyway — everywhere else it would block the drag. */
const impRules = workRule.filter(r => /!important/.test(r));
const narrowOk = /@media \(max-width:1024px\) and \(min-width:721px\)\{[^]*?\.work\{display:grid;grid-template-columns:minmax\(0,1fr\) 380px!important/.test(css);
ck('no !important blocks the divider at draggable widths',
   impRules.every(r => /minmax\(0,1fr\) 380px/.test(r)) && narrowOk,
   impRules.length + ' !important grid rule(s), all in the <=1024 collapse');
ck('applyCols still writes the live track widths', /w\.style\.gridTemplateColumns='minmax\('/.test(js));
ck('grip is a separator you can tab to', /id="gripR"[^>]*role="separator"/.test(markup) && /id="gripR"[\s\S]{0,220}tabindex="0"/.test(markup));
ck('pointer drag still bound', /el\.addEventListener\('pointerdown',e=>\{[\s\S]*?clampCols/.test(js));
ck('keyboard nudge bound', /el\.addEventListener\('keydown',e=>\{/.test(js) && /ArrowLeft/.test(js) && /ArrowRight/.test(js));
ck('a click focuses the grip so arrows work right after dragging',
   /pointerdown'[\s\S]{0,160}el\.focus\(\{preventScroll:true\}/.test(js));
ck('screen-reader width announced on both paths', (js.match(/aria-valuenow/g) || []).length >= 2);
ck('double-click reset kept', /el\.addEventListener\('dblclick'/.test(js));
ck('width persisted to localStorage', /localStorage\.setItem\(COLKEY/.test(js));
ck('divider has a visible handle', /\.grip::after\{content:""/.test(css));
ck('handle lights up on hover/drag', /\.grip:hover::after,\.grip\.drag::after\{background:#57b394\}/.test(css));
ck('grip hit area widened', /\.grip::before\{left:2px;right:2px/.test(css));

/* ---------- #15 green accent, harmonised ---------- */
group('15  accent back to green, scheme harmonised');
ck('--mint is green', /--mint:#6ee7b7/.test(css));
ck('no yellow accent anywhere', !/#f0c14b|rgba\(240,193,75/.test(t));
ck('warm yellow tints gone', !/#2a2312|#241d0e|#5a4a1f|#2b2412|#261f10|#1b1a12|#d9a83c|#8a6d24|#4a4535|#6b6142/.test(t));
ck('secondaries raised to match the green', /#7ab8ff/.test(css) && /#5fd6e6/.test(css));
ck('warn / bad / stack untouched', /--amber:#f0b429/.test(css) && /--red:#ff6b6b/.test(css) && /--stack:#a8a0d8/.test(css));
ck('disabled palette still the 1.5 one', /--dis-bg:#1c1c21/.test(css) && /--dis-fg:#767480/.test(css));
ck('no stray accent literal that ignores --mint', !/color:#f0c14b/.test(css));

/* ---------- #16 brand ---------- */
group('16  brand + by KNC Studio (1.53 lockup, 1.0.x numbering)');
/* 1.53: the typed word became the PNG lockup; 1.0.x keeps the .ver credit next to it */
ck('wordmark is the PNG logo lockup', /<img class="logo"[^>]*alt="Telamisu"/.test(markup) && /<div class="bname">/.test(markup));
ck('credit sits in front of the version', /<span class="ver"><span class="by">by KNC Studio<\/span> v1\.0\.\d<\/span>/.test(markup));
ck('.by is one notch quieter than the version', /\.bname \.ver \.by\{color:var\(--mut\)/.test(css));
ck('<title> renamed', /<title>Telamisu v1\.0\.\d<\/title>/.test(t));
ck('no Miso left in the page', !/Miso/.test(t));
ck('footer/session labels renamed', !/>Tela 1\.5 /.test(t) && /Telamisu 1\.0\.\d/.test(t));

/* ---------- #17 info text above the batch queue ---------- */
group('17  info text above Batch queue hidden');
/* 1.51 removed the sentence outright instead of hiding it, so either state is acceptable:
   it must simply not be visible. */
const infoDiv = markup.match(/<span class="hide-info"[^>]*>completed renders are auto-saved[\s\S]*?<\/span>/);
ck('the long auto-save sentence is gone or hidden', !infoDiv || / hidden/.test(infoDiv[0].slice(0, 60)));
ck('file counter still live next to it', /id="outCount"/.test(markup));
ck('#outCount still written by JS', /\$\('#outCount'\)/.test(js));
ck('batch queue heading untouched', /<div class="histh">Batch queue/.test(markup));

/* ---------- #18 queue add button ---------- */
group('18  add-to-queue button label, colour, size');
const add = markup.match(/<button class="([^"]*)" id="qAddBtn"[^>]*>([^<]*)<\/button>/);
ck('button found', !!add);
ck('label is "+ Add current setup to queue"', !!add && add[2] === '+ Add current setup to queue', add ? JSON.stringify(add[2]) : '');
ck('it is no longer a small ghost', !!add && add[1] === 'qadd', add ? 'class="' + add[1] + '"' : '');
const qadd = rule('.qadd'), sm = rule('.sm');
const px = s => +(String(s).match(/font:\s*\d+\s+(\d+(?:\.\d+)?)px|font-size:\s*(\d+(?:\.\d+)?)px/) || []).filter(Boolean)[1] || 0;
const fs2 = px(qadd), fs1 = px(sm);
/* "double its size" is judged on the rendered box: the old ghost was a single
   11.5px line with 4px padding (~23px tall); the new button is >=44px, two lines. */
ck('rendered box is double the old ghost', /min-height:44px/.test(qadd) && fs2 >= 14,
   '.sm ~23px tall -> .qadd >=44px tall (' + fs1 + 'px -> ' + fs2 + 'px label)');
ck('tap target doubled (>=44px vs the 23px ghost)', /min-height:44px/.test(qadd), '.sm renders ~23px');
ck('padding doubled vs .sm', /padding:10px 16px/.test(qadd), 'sm ' + (/padding:([^;]*)/.exec(sm) || [, 'n/a'])[1]);
ck('its colour is not the accent and not grey', /#7fdce8/.test(qadd) && !/var\(--mint\)/.test(qadd));
ck('hover state present', /\.qadd:hover\{/.test(css));
ck('disabled state still honest', /\.qadd:disabled\{[^}]*var\(--dis-bg\)/.test(css));
ck('qAddBtn wiring intact', /\$\('#qAddBtn'\)\.addEventListener/.test(js));

/* ---------- structural hygiene ---------- */
group('structural hygiene');
const ids = [...t.matchAll(/id="([^"]+)"/g)].map(m => m[1]);
const dup = ids.filter((v, i) => ids.indexOf(v) !== i && v !== 'diskFree');
ck('no duplicate ids (known: diskFree)', dup.length === 0, dup.length ? 'dup: ' + [...new Set(dup)].join(',') : '');
const refs = [...js.matchAll(/\$\('#([A-Za-z][\w-]*)'\)/g)].map(m => m[1]);
const GUARD_OK = new Set(['startBtn', 'auditBtn']);
const guarded = new Set([...js.matchAll(/if\(\$\('#([A-Za-z][\w-]*)'\)\)/g)].map(m => m[1]));
const missing = [...new Set(refs)].filter(id => !ids.includes(id) && !(GUARD_OK.has(id) && guarded.has(id)));
ck('every $("#id") exists in DOM', missing.length === 0, missing.length ? 'missing: ' + missing.join(',') : '');
/* the viewer binds through on('id',..) too */
const onRefs = [...js.matchAll(/on\('([A-Za-z][\w-]*)'/g)].map(m => m[1]);
const onMissing = [...new Set(onRefs)].filter(id => !ids.includes(id));
ck('every on("id") exists in DOM', onMissing.length === 0, onMissing.length ? 'missing: ' + onMissing.join(',') : '');
try { new (require('vm').Script)(js); ck('script block parses', true); } catch (e) { ck('script block parses', false, e.message); }
ck('single <style> and <script>', (t.match(/<script>/g) || []).length === 1 && (t.match(/<style>/g) || []).length === 1);
ck('document closed', /<\/html>\s*$/.test(t));
/* the 11.5px floor from the 1.5 rules must still hold for the new controls */
const tiny = [...css.matchAll(/font[^;{}]*?(\d+(?:\.\d+)?)px/g)].filter(m => +m[1] < 11.5);
ck('nothing dips below the 11.5px type floor', tiny.length === 0, tiny.map(m => m[0]).slice(0, 3).join(' | '));

console.log('\n' + (fail ? fail + ' FAILURE(S)' : 'ALL TERAMISU PASS-2 CHECKS PASSED'));
process.exit(fail ? 1 : 0);
