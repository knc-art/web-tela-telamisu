/* Builds %TELA_HOME%\hub-1.53\tela-hub-1.53.html from the shipped 1.52 page.

   1.53 is an interface revision, the user's five-item list:
     0 the PNG logo lockup in the header (the T tile and the typed wordmark go away,
       "by KNC Studio v1.53" stays in the same pill, in the same place)
     1 the preset preview box under the prompt presets goes away
     2 in the three video modes, the info/status data under Advanced Settings goes away
     3 in ImageGen, the same strip goes away (the cli note, queue/running/renders, aux tier,
       and the Sidecar exact-CLI-line fold with Copy command / POST body JSON)
     4 the footer paragraph at the very bottom goes away
   Nothing about how a job is sent changed: video still POST /v1/videos, stills still
   POST /image/render, Generate is still disabled by the same pre-flight conditions.

   The page is edited by LINE RANGE, each range validated by a required substring, applied from
   the bottom up so an earlier edit never shifts a later range. Wrong range = hard failure.

   Run: node _build53.js */
const fs = require('fs'), path = require('path');

const HOME = path.join(__dirname, '..');
const SRC = path.join(HOME, 'hub-1.52', 'tela-hub-1.52.html');
const DST = path.join(HOME, 'hub-1.53', 'tela-hub-1.53.html');
const LOGO = path.join(__dirname, '_logo53_datauri.txt');

const logo = fs.readFileSync(LOGO, 'utf8').trim();
if (!/^data:image\/png;base64,[A-Za-z0-9+/=]{2000,}$/.test(logo)) throw new Error('logo data uri looks wrong: ' + logo.slice(0, 60));

let h = fs.readFileSync(SRC, 'utf8');
if (/\r/.test(h)) throw new Error('the 1.52 page is not LF-only - re-check before building');
let n = 0;

/* ---------------------------------------------------------------- 1 · its own port */
if (h.split('8795').length - 1 < 1) throw new Error('no :8795 in the source page');
h = h.split('8795').join('8796');
if (/8795/.test(h)) throw new Error('a :8795 survived the port sweep');
n++;

/* ---------------------------------------------------------------- 2 · line surgery */
const L = h.split('\n');
function cut(a, b, must, repl, label) {                    /* 1-based, inclusive */
  if (!(a >= 1 && b < L.length && a <= b)) throw new Error('range out of bounds for ' + label);
  const seg = L.slice(a - 1, b).join('\n');
  if (!seg.includes(must)) throw new Error('range "' + label + '" (' + a + '-' + b + ') does not contain "' + must + '"\n  got: ' + seg.slice(0, 180));
  n++;
  L.splice(a - 1, b - a + 1, ...((repl === undefined || repl === '') ? [] : repl.split('\n')));
}

/* --- JS: the two buttons that exported the CLI line / the POST body (item 3) */
cut(3292, 3292, "$('#jsonBtn').addEventListener('click',openJson);", '', 'POST body JSON button');
cut(3282, 3291, "$('#copyBtn').addEventListener", '', 'Copy command button');

/* --- JS: the resting status line (item 2/3) */
cut(1652, 1664, 'function renderEstimate(){',
  "/* 1.53 · item 2/3: the resting status line (queue · running · renders · aux tier · vram total) sat\n" +
  "   under Advanced Settings and is gone, with the element it wrote to. Live state is still on screen\n" +
  "   in the meters and the status banner; a running job still shows in the progress bar and the log.\n" +
  "   renderEstimate() stays as a no-op so its ten call sites do not need touching. */\n" +
  "function renderEstimate(){}",
  'renderEstimate');

/* --- JS: the CLI line it used to print (item 3) */
cut(1614, 1615, "$('#cliLine').innerHTML",
  "  /* 1.53 · #sidecarFold is gone, so nothing on the page shows the exact CLI line any more.\n" +
  "     cliTokens() still builds it and renderCli() keeps its shape, so every call site stays valid. */",
  'cliLine writer');

/* --- JS: the pre-flight rows (item 2/3) — no longer drawn, still gates Generate */
cut(1568, 1570, "$('#guards').innerHTML",
  "  /* 1.53 · the info strip under Advanced Settings is gone, so a pre-flight note has no row to live\n" +
  "     in. The SAME conditions still decide whether Generate is clickable — the blocking reason moved\n" +
  "     into that button's tooltip, and the log keeps its detail. Nothing about when a render is\n" +
  "     allowed changed: g[] above is built exactly as before, and a warn or info stays non-blocking. */\n" +
  "  const go = $('#goBtn'); if (!go) return;\n" +
  "  if (!go.dataset.hint) go.dataset.hint = go.title || '';\n" +
  "  const block = g.filter(x => x[0] === 'block')[0];\n" +
  "  const plain = t => String(t || '').replace(/<[^>]*>/g, '');\n" +
  "  go.disabled = !!block || S.busy;\n" +
  "  go.title = block ? ('Generate is off — ' + plain(block[2]))\n" +
  "    : (S.busy ? ('a job is already running · ' + go.dataset.hint) : go.dataset.hint);",
  'guards drawing');

/* --- JS: the preset preview box (item 1) */
cut(1441, 1447, 'function resetPreview(){', '', 'resetPreview()');
cut(1430, 1433, 'const show=()=>', '', 'preset hover wiring');
cut(1426, 1427, ").join('')+", "  ).join('');", 'preview template chunk');

/* --- markup: the footer paragraph (item 4) */
cut(865, 870, '<footer class="bot">', '', 'footer element');

/* --- markup: everything informational under Advanced Settings (item 2/3). Generate is NOT in
       here — it lives in the sticky rail at line 858, so it survives untouched. */
cut(703, 724, 'id="sidecarFold"', '', 'guards + estimate + sidecar fold markup');

/* --- markup: item 0, the PNG lockup in the brand slot. The lockup is drawn 10% taller than the
       old tile and .bname stays as the pill's holder, so row1 padding/gap and the chip CSS hold. */
cut(553, 558, 'class="glyph"',
  '      <div class="brand">\n' +
  '        <!-- 1.53 · item 0: the PNG lockup (cake mark + wordmark, alpha kept) replaces the T tile\n' +
  '             and the typed word. The canvas ships exactly as the artwork was drawn - no crop - so the\n' +
  '             spacing the brand art was tweaked with is what renders. 527x137 source, shown 48px tall,\n' +
  '             and alt carries the brand name, which the page now spells Telamisu everywhere. -->\n' +
  '        <img class="logo" src="' + logo + '" alt="Telamisu" width="527" height="137">\n' +
  '        <div class="bname"><span class="ver"><span class="by">by KNC Studio</span> v1.53</span></div>\n' +
  '      </div>',
  'brand block');

/* --- css: the footer existed only to hold that paragraph */
cut(375, 379, 'the provenance wall', '', 'footer clamp rules');
cut(370, 370, 'footer.bot{padding:6px 16px}', '', 'footer narrow padding');
cut(368, 368, '.glyph{width:36px', '    .logo{height:40px}', 'narrow glyph -> logo');
cut(295, 295, 'footer.bot{flex:none', '', 'footer css');

/* --- css: the preview box, and the tile the logo replaces */
cut(179, 183, '.ppreview{margin-top', '', 'preview css');
cut(38, 38, '.glyph{width:44px',
  '  /* 1.53 · item 0: the PNG lockup replaces the T tile, drawn 10% larger than that tile (48px).\n' +
  '     Measured on the artwork: its ink band sits 2.6% of the canvas height below the canvas centre,\n' +
  '     and the pill ink sits a little above its own box, so a box-centred pill still reads ~2px high\n' +
  '     next to the wordmark - hence the 2px ride. Width follows the artwork aspect (527/137), so the\n' +
  '     logo can never be stretched. */\n' +
  '  .logo{height:48px;width:auto;display:block;flex:none}\n' +
  '  .brand .bname{align-self:center;transform:translateY(2px)}',
  'glyph css -> logo css');

h = L.join('\n');

/* ---------------------------------------------------------------- 3 · text swaps */
function rep(old, txt2, label, count) {
  const want = count === undefined ? 1 : count;
  const parts = h.split(old);
  if (parts.length - 1 !== want) throw new Error('swap "' + label + '" matched ' + (parts.length - 1) + ', expected ' + want + '\n  ' + old.slice(0, 110));
  n++;
  h = parts.join(txt2);
}
/* item 4: the brand is spelled Telamisu everywhere in the tool now, the way the artwork reads it.
   The anchors below keep the 1.52 spelling they have to find; nothing with the old spelling may
   survive the build - the guard in the assert section enforces that. */
rep('<title>Teramisu v1.52</title>', '<title>Telamisu v1.53</title>', 'title');
rep('<span class="k">hub build</span><span class="v">Teramisu 1.52 · ImageGen model picker · Upscale studio removed</span>',
  '<span class="k">hub build</span><span class="v">Telamisu 1.53 · PNG logo · info strip and CLI fold removed</span>',
  'audit build row');
rep('Teramisu revision - appended last so the cascade wins over the',
  'Telamisu revision - appended last so the cascade wins over the', 'revision css comment');
rep(' into the prompt box · hover to preview">', ' into the prompt box">', 'chip tooltip');
rep('#8 preset picker: realm groups, hover/focus preview, random load',
  '#8 preset picker: realm groups, one-click load, random pick', 'preset picker comment');
rep('.bname{font-size:23px;letter-spacing:.2px;white-space:nowrap;line-height:1.15}',
  '.bname{font-size:23px;letter-spacing:.2px;white-space:nowrap;line-height:1.15}\n' +
  '  /* 1.53 · the wordmark is now part of the PNG, so .bname only holds the version pill. */',
  'bname note');

/* item 3 named this exact row as strip data to remove. It was an 'info' entry, so it never gated
   anything — with the strip gone it could only ever be dead weight, so it goes too. */
rep("    g.push(['info','cli','H3-Image goes through the sidecar, not the engine: POST /image/render stops serve, runs the <code>tela render --frames 1</code> CLI on the image checkpoint, then restarts serve. A still takes ~1–2 min.']);\n",
  "    /* 1.53 item 3: the ImageGen cli note was strip data (info, never a block), removed with the strip. */\n",
  'imagegen cli note');

/* ---------------------------------------------------------------- 4 · asserts */
['8795', 'v1.52', 'Teramisu 1.52', 'class="glyph"', '.glyph{', 'id="guards"', 'id="est"',
 'id="sidecarFold"', 'id="cliLine"', 'id="copyBtn"', 'id="jsonBtn"', 'id="pPrevText"',
 'ppreview', 'class="bot"', 'footer.bot', 'resetPreview', 'hover to preview',
 "$('#cliLine')", "$('#copyBtn')", "$('#jsonBtn')", "$('#guards')", "$('#est')"]
  .forEach(s => { if (h.includes(s)) throw new Error('removed thing is still in the page: ' + s); });
['class="logo"', 'alt="Telamisu"', 'by KNC Studio</span> v1.53', '<title>Telamisu v1.53</title>',
 'width="527" height="137"', 'id="goBtn"', '127.0.0.1:8796',
 'function renderEstimate(){}', "go.disabled = !!block || S.busy", "go.dataset.hint", 'data-pp']
  .forEach(s => { if (!h.includes(s)) throw new Error('expected thing is missing from the page: ' + s); });
/* one brand spelling in the tool: title, labels and comments all read Telamisu */
if (/Teramisu/.test(h)) throw new Error('an old brand spelling survived: ' +
  h.split('\n').filter(l => /Teramisu/.test(l)).map(l => l.trim().slice(0, 90)).join(' | '));
if (/#\$\('(guards|est|cliLine|copyBtn|jsonBtn|pPreview)'\)/.test(h)) throw new Error('a writer to a removed element survives');
if (/getElementById\('(guards|est|cliLine|copyBtn|jsonBtn)'\)/.test(h)) throw new Error('an id lookup of a removed element survives');
if (/<script/.test(h) === false) throw new Error('the page lost its script');
const still152 = (h.match(/1\.52/g) || []).length;      /* history comments stay honest on purpose */

fs.writeFileSync(DST, h, 'utf8');
console.log('wrote ' + path.relative(HOME, DST) + '  ' + Buffer.byteLength(h) + ' bytes · ' +
  n + ' guarded edits · ' + still152 + ' historical 1.52 mentions kept (comments/log text)');
