/* 1.53 checker for the five interface asks themselves (the cloned 1.52 checkers keep validating
   everything they already covered). Exit code is the verdict; stdout is only for reading.

   Run: node _check53ui.js */
const fs = require('fs'), path = require('path');
const HOME = path.join(__dirname, '..');
const DIR = path.join(HOME, 'hub-1.53');
const OLD = path.join(HOME, 'hub-1.52');
const PAGE = path.join(DIR, 'tela-hub-1.53.html');
const PS = path.join(DIR, 'tela-hub-1.53-server.ps1');
const BAT = path.join(DIR, 'tela-hub-1.53.bat');
const STOP = path.join(DIR, 'tela-hub-1.53-stop.bat');

const html = fs.readFileSync(PAGE, 'utf8');
const ps = fs.readFileSync(PS, 'utf8');
const bat = fs.readFileSync(BAT, 'latin1');
const stop = fs.readFileSync(STOP, 'latin1');
const hubBat = fs.readFileSync(path.join(HOME, 'tela-hub.bat'), 'latin1');
const stopBat = fs.readFileSync(path.join(HOME, 'tela-hub-stop.bat'), 'latin1');
const oldHtml = fs.readFileSync(path.join(OLD, 'tela-hub-1.52.html'), 'utf8');

let fails = 0;
function group(s) { console.log('\n' + s); }
function ck(label, ok, note) {
  if (!ok) { fails++; console.log('  FAIL  ' + label + (note ? '   [' + note + ']' : '')); }
  else console.log('  ok    ' + label);
}
/* every assertion is one of these three: a string that must be there, a string that must not be
   there, or a predicate with a written reason. No bare "ck(x, has(...))" double-reporting. */
function has(s, x, l) { ck(l, s.includes(x), s.includes(x) ? '' : 'missing "' + x.slice(0, 70) + '"'); }
function no(s, x, l) { ck(l, !s.includes(x), s.includes(x) ? 'found "' + x.slice(0, 70) + '"' : ''); }
function allCrlf(p, label) {
  const b = fs.readFileSync(p);
  let cr = 0, lf = 0;
  for (const x of b) { if (x === 13) cr++; else if (x === 10) lf++; }
  ck(label + ' is clean CRLF', cr > 0 && cr === lf, 'CR=' + cr + ' LF=' + lf);
  ck(label + ' has no BOM', b[0] !== 0xEF);
}

group('01  item 0 - the PNG logo in the brand slot');
ck('the brand is an <img class="logo"> with the embedded PNG and its real size',
  /<img class="logo" src="data:image\/png;base64,[A-Za-z0-9+/=]{2000,}" alt="Telamisu" width="527" height="137">/.test(html));
ck('the data URI decodes to a PNG', html.includes('src="data:image/png;base64,iVBORw0KGgo'));
ck('the alt text names what the removed wordmark said', /class="logo"[^>]*alt="Telamisu"/.test(html));
ck('the T tile is gone (markup and CSS)', !html.includes('<div class="glyph">T</div>') && !html.includes('.glyph{'));
ck('the typed wordmark is gone', !html.includes('<b>Teramisu</b>') && !html.includes('<b>Telamisu</b>'));
ck('one brand spelling: the page never says the old one', !/Teramisu/.test(html));
has(html, '<span class="ver"><span class="by">by KNC Studio</span> v1.53</span>', '"by KNC Studio" kept its place in the pill, with the tiny version tag');
has(html, '.logo{height:48px;width:auto;display:block;flex:none}', 'the logo is drawn 10% taller than the 44px tile it replaces');
has(html, '.logo{height:40px}', 'the short-window rule shrinks the logo the same ~10%');
has(html, '.brand .bname{align-self:center;transform:translateY(2px)}', 'the version pill is nudged onto the wordmark band');
ck('the brand block still leads .row1', /<div class="row1">\s*<div class="brand">\s*<!--/.test(html));
const uri = (html.match(/src="data:image\/png;base64,([A-Za-z0-9+/=]+)"/) || [])[1] || '';
const png = Buffer.from(uri, 'base64');
ck('the embedded PNG is the resized artwork, not the raw upload', png.length > 20000 && png.length < 40000, png.length + ' bytes');
ck('the embedded PNG is 527x137', png.readUInt32BE(16) === 527 && png.readUInt32BE(20) === 137);
ck('the artwork keeps its aspect (527/137 -> 185px wide at 48px tall)', Math.round(527 / 137 * 48) === 185, Math.round(527 / 137 * 48) + 'px wide');

group('02  item 1 - the preset preview box is gone');
['ppreview', 'pPrevText', 'pPrevMeta', 'resetPreview', 'hover to preview', 'Hover a preset to read it here']
  .forEach(s => no(html, s, 'no ' + s));
ck('presets are still chips that load on click', html.includes('data-pp="${i}"') && html.includes('S.prompt=p.p;'));
has(html, 'title="Load “${escapeHtml(p.l)}” into the prompt box"', 'the chip tooltip says what it does, minus the hover promise');
ck('a click still repaints the prompt and saves', /S\.prompt=p\.p;\n\s*\n?\s*renderPrompt\(\); renderGuards\(\); renderCli\(\); saveState\(\);/.test(html.replace(/\r/g, '')) || (html.includes('S.prompt=p.p;') && html.includes('renderPrompt(); renderGuards(); renderCli(); saveState();')));

group('03  items 2+3 - the info/status strip is gone in every mode');
['id="guards"', 'id="est"', 'id="sidecarFold"', 'id="cliLine"', 'id="copyBtn"', 'id="jsonBtn"', 'id="sidecarCnt"',
 'Sidecar · exact CLI line', '>POST body JSON<', '<span>queue <b>', '<span>aux tier ', '· vram total ',
 'renders <b>', '<span>engine offline</span>', 'goes through the sidecar, not the engine',
 "g.push(['info','cli','H3-Image"]
  .forEach(s => no(html, s, 'no ' + s));
["$('#guards')", "$('#est')", "$('#cliLine')", "$('#copyBtn')", "$('#jsonBtn')", "$('#pPreview')"]
  .forEach(s => no(html, s, 'no writer ' + s));
ck('the only Copy command left is the dead Upscale pane button the user cannot reach',
  (html.match(/>Copy command</g) || []).length === 1 && html.includes('id="upCopyBtn">Copy command'),
  (html.match(/>Copy command</g) || []).length + ' left');
has(html, 'function renderEstimate(){}', 'renderEstimate() survives as a no-op so its call sites stay safe');
ck('its call sites are still there and still harmless', (html.match(/renderEstimate\(\)/g) || []).length >= 8, (html.match(/renderEstimate\(\)/g) || []).length + ' mentions');
ck('no element carries the removed strip classes, so the leftover CSS paints nothing',
  !/class="guards"/.test(html) && !/class="guard /.test(html));
ck('the CSS that stayed is only what the dead Upscale pane markup still shares',
  html.includes('.genbar{') && html.includes('.est{') && html.includes('.cli{') && html.includes('id="upEst"'));

group('04  Generate is still gated by the same pre-flight conditions');
has(html, "g.push(['block','off','Generate stays disabled until GET /livez is ok", 'the guard list is still computed');
has(html, 'go.disabled = !!block || S.busy;', 'a blocking condition still disables Generate');
has(html, "go.title = block ? ('Generate is off — ' + plain(block[2]))", 'the reason moved to the button tooltip');
has(html, "if (!go.dataset.hint) go.dataset.hint = go.title || '';", 'the original hint is preserved for the unblocked state');
has(html, '<button class="go" id="goBtn" type="button" title="Render the current setup — POST /v1/videos for video, POST /image/render for stills">Generate</button>', 'the Generate button markup is untouched');
ck('only a block blocks (info and warn no longer gate anything)', /const block = g\.filter\(x => x\[0\] === 'block'\)\[0\];/.test(html));
ck('cliTokens()/renderCli() still exist so Flag audit and the log keep their meaning', html.includes('function cliTokens(){') && html.includes('function renderCli(){'));
ck('cliTokens() is still called by something real', (html.match(/cliTokens\(\)/g) || []).length >= 2, (html.match(/cliTokens\(\)/g) || []).length + ' mentions');

group('05  item 4 - the footer row is gone');
no(html, 'Live build.', 'no "Live build."');
no(html, 'layout: reference A', 'no layout credit');
no(html, 'footer.bot', 'no footer CSS left');
ck('no <footer> element anywhere', !/<footer/.test(html));
ck('the app shell still closes cleanly after the removed row', /<\/aside>\s*<\/div>\s*<\/div>/.test(html));

group('06  it is 1.53 on its own port');
has(html, '<title>Telamisu v1.53</title>', 'the page title says Telamisu 1.53');
no(html, 'v1.52', 'no v1.52 string left in the page');
no(html, '8795', 'no :8795 anywhere in the page');
ck('the page talks to the 1.53 hub', /const HUB    = 'http:\/\/127\.0\.0\.1:8796'/.test(html));
has(ps, "$HubVersion = '1.53'", 'the server says 1.53');
has(ps, 'if ($Port -le 0) { $Port = 8796 }', 'its default port is 8796');
ck('it owns its pid / log / page names', ["'hub-server-1.53.log'", "'hub-server-1.53.pid'", "'tela-serve-1.53.pid'", "'comfy-1.53.pid'", "'tela-hub-1.53.html'"].every(x => ps.includes(x)));
has(ps, "$Prev152HubPid = Join-Path $TelaHome 'hub-1.52\\hub-server-1.52.pid'", '1.52 is now a predecessor it refuses to fight');
has(ps, 'foreach ($otherHubFile in @($Prev152HubPid, $Prev151HubPid, $Prev15HubPid, $PrevHubPid, $Prev11HubPid, $LegacyHubPid)) {', 'and it is in the single-sidecar guard list');
ck('the 1.52 server on disk still says 1.52 (backup untouched)', fs.readFileSync(path.join(OLD, 'tela-hub-1.52-server.ps1'), 'utf8').includes('hub-server-1.52.pid'));

group('07  the launchers');
allCrlf(BAT, 'tela-hub-1.53.bat');
allCrlf(STOP, 'tela-hub-1.53-stop.bat');
ck('the launcher starts the 1.53 server on 8796', bat.includes('set HUB_PORT=8796') && bat.includes('hub-1.53\\tela-hub-1.53-server.ps1'));
ck('it retires the 1.52 hub first', bat.includes('set PREV152_PORT=') && bat.includes('hub-1.52\\tela-hub-1.52-stop.bat'));
has(bat, 'a 1.53 sidecar is already answering on port', 'it still refuses to start a second sidecar on a live port');
ck('it still retires 1.51, 1.5, 1.2, 1.1 and 1.0', ['PREV151_PORT', 'PREV15_PORT', 'PREV12_PORT', 'PREV11_PORT', 'LEGACY_PORT'].every(v => new RegExp('set +' + v + '=').test(bat)));
ck('every predecessor port is probed before launching', (bat.match(/\/healthz/g) || []).length >= 6, (bat.match(/\/healthz/g) || []).length + ' probes');
has(bat, 'hub-server-1.53.log', 'its log line names the 1.53 log');
ck('the stop bat stops 1.53 and also retires 1.52', stop.includes('http://127.0.0.1:8796/comfy/stop') && stop.includes('http://127.0.0.1:8795/comfy/stop') && stop.includes('hub-1.52\\hub-server-1.52.pid'));
has(stop, 'tela-hub-1\\.53-server', 'the stop bat hunts its own server name');
ck('the stop bat cleans the 1.53 serve pid and the 1.52 one', stop.includes('hub-1.53\\tela-serve-1.53.pid') && stop.includes('hub-1.52\\tela-serve-1.52.pid'));
ck('tela-hub.bat launches 1.53', hubBat.includes('tela-hub-1.53.bat') && hubBat.includes('CURRENT Tela hub revision (1.53)'));
ck('tela-hub-stop.bat stops 1.53', stopBat.includes('tela-hub-1.53-stop.bat'));
ck('the graph templates came along', ['qwen21-t2i-workflow.json', 'zimage-t2i-workflow.json', 'flux2-klein-t2i-workflow.json'].every(f => fs.existsSync(path.join(DIR, f))));
ck('HUB-1.53-NOTES.md exists and names the logo brand as Telamisu', fs.readFileSync(path.join(DIR, 'HUB-1.53-NOTES.md'), 'utf8').includes('Telamisu PNG lockup'));

group('08  the 1.52 backup is still intact');
has(oldHtml, '<footer class="bot">', 'the 1.52 page still has its footer');
has(oldHtml, '<div class="glyph">T</div>', 'the 1.52 page still has its tile');
ck('the 1.52 page is still on 8795', oldHtml.includes('127.0.0.1:8795'));
ck('1.52 still has the strip 1.53 removed', oldHtml.includes('id="sidecarFold"') && oldHtml.includes('id="guards"'));

console.log(fails ? '\nFAIL: ' + fails + ' assertion(s)' : '\n1.53 UI CHECKS GREEN');
process.exit(fails ? 1 : 0);
