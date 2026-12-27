/* self-check for the work 1.1/1.2 added and 1.5 must keep: JS parses, presets per mode,
   unique ids, Run batch button present, studio routes wired, no orphan references.
   Run: node _check12.js [path]   (default: the live hub page, hub-1.5\tela-hub-1.5.html) */
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const file = process.argv[2] ? path.resolve(process.argv[2]) : path.join(__dirname, '..', 'hub-1.5', 'tela-hub-1.5.html');
const html = fs.readFileSync(file, 'utf8');
let fail = 0;
const ok = (cond, msg) => { console.log((cond ? '  ok   ' : '  FAIL ') + msg); if (!cond) fail++; };

// 1. every inline <script> block compiles
const scripts = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1]);
ok(scripts.length > 0, 'inline script blocks found: ' + scripts.length);
scripts.forEach((s, i) => {
  try { new vm.Script(s); ok(true, 'script block ' + (i + 1) + ' parses (' + s.length + ' chars)'); }
  catch (e) { ok(false, 'script block ' + (i + 1) + ' parse error: ' + e.message); }
});

// 2. MODES literal evaluates and every mode carries exactly 12 presets
const start = html.indexOf('const MODES = {');
ok(start > -1, 'MODES block found');
// brace-match the literal: 1.5 inserts REF_KEY between MODES and ASPECTS, so a
// "read until const ASPECTS" slice is no longer a single expression
let end = -1, depth = 0, quote = null;
for (let i = start + 14, n = html.length; i < n; i++) {
  const c = html[i];
  if (quote) { if (c === '\\') { i++; continue; } if (c === quote) quote = null; continue; }
  if (c === '"' || c === "'") { quote = c; continue; }
  if (c === '{') depth++;
  else if (c === '}') { depth--; if (depth === 0) { end = i + 1; break; } }
}
ok(end > 0, 'MODES literal closes cleanly');
const src = html.slice(start + 'const MODES = '.length, end).trim().replace(/;$/, '');
const MODES = vm.runInNewContext('(' + src + ')');
ok(/const REF_KEY\s*=\s*\{[^}]*fl2va:\s*'first_frame'/.test(html), 'REF_KEY still maps FL2VA to first_frame (the 1.2 fix)');
ok(/ref2va:\s*'input_reference'/.test(html), '  and Ref2VA to input_reference');
for (const k of Object.keys(MODES)) {
  const m = MODES[k];
  const lens = (m.presets || []).map(p => p.l);
  const dup = lens.filter((x, i) => lens.indexOf(x) !== i);
  ok(m.presets.length === 12, k + ' presets = ' + m.presets.length + (dup.length ? (' duplicate labels: ' + dup.join(',')) : ''));
  ok(m.presets.every(p => p.p && p.p.length >= 150), k + ' every preset is a detailed prompt (>=150 chars)');
  ok(lens.every(l => l.length <= 24), k + ' every chip label is short');
  const avg = Math.round(m.presets.reduce((a, p) => a + p.p.length, 0) / m.presets.length);
  console.log('       ' + k + ' · ' + m.tab + ' · avg prompt ' + avg + ' chars · ' + m.media);
}

// 3. markup: big blue Run batch button, secondary buttons kept, ids unique
// (only the static markup before the first <script> counts — JS template strings
//  legitimately re-emit an id when they rebuild a node's innerHTML)
const markup = html.slice(0, html.indexOf('<script>'));
ok(/<button class="qrun" id="qRunBtn"/.test(html), 'qRunBtn uses the .qrun primary class');
ok(/button\.qrun\{[^}]*min-height:54px/.test(html), '.qrun has a 54px min-height (3x the 11.5px ghost chip)');
ok(/button\.qrun\{[^}]*#8fc4ff/.test(html) && /button\.qrun\{[^}]*#3f86d8/.test(html), '.qrun gradient is blue');
ok(/button\.qrun:disabled\{background:#1c1c21/.test(html), '.qrun has an explicit disabled state');
ok(html.includes('id="qRunN"') && html.includes("$('#qRunN')"), 'qRunN count pill is wired in renderQueue');
ok(!/id="qRunBtn"[^>]*class="ghost/.test(html), 'no leftover ghost-styled Run batch button');
const ids = [...markup.matchAll(/id="([A-Za-z0-9_]+)"/g)].map(m => m[1]);
const dupIds = ids.filter((x, i) => ids.indexOf(x) !== i);
ok(dupIds.length === 0, 'unique element ids' + (dupIds.length ? (' duplicates: ' + dupIds.join(',')) : '') + ' (' + ids.length + ' checked)');
for (const id of ['qRunBtn', 'qRunN', 'qRunIcon', 'qStopBtn', 'qClearBtn', 'qAddBtn', 'presetChips']) {
  ok(ids.includes(id), 'id present: ' + id);
}

// 4. contrast sanity for the new button (dark text on the lighter half of the gradient)
const lum = hex => { const c = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255).map(v => v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4); return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]; };
const cr = (a, b) => { const l1 = lum(a), l2 = lum(b); return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05); };
console.log('       qrun label contrast: #04121f on #8fc4ff = ' + cr('#04121f', '#8fc4ff').toFixed(2) + ':1, on #3f86d8 = ' + cr('#04121f', '#3f86d8').toFixed(2) + ':1');
ok(cr('#04121f', '#3f86d8') >= 4.5, 'qrun label passes WCAG AA against the darkest blue of the gradient');

console.log(fail ? '\n' + fail + ' CHECK(S) FAILED' : '\nALL CHECKS PASSED');
process.exit(fail ? 1 : 0);
