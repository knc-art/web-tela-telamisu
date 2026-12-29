/* Miso revision verifier — one assertion group per reported issue.
   node _checkmiso.js   -> prints PASS/FAIL per item, exits 1 on any failure */
const fs = require('fs');
const P = process.argv[2] || '%TELA_HOME%/hub-1.5/tela-hub-1.5.html';
const t = fs.readFileSync(P, 'utf8');
const css = (t.match(/<style>([\s\S]*?)<\/style>/) || [, ''])[1];
const js = (t.match(/<script>([\s\S]*?)<\/script>/) || [, ''])[1];
let fail = 0;
const ck = (grp, name, ok, extra) => {
  if (!ok) { fail++; console.log('  FAIL  ' + name + (extra ? '  ' + extra : '')); }
  else console.log('  ok    ' + name + (extra ? '  ' + extra : ''));
};
const group = g => console.log('\n' + g);

group('1  palette (Teramisu pass: accent back to green)');
ck('1', '--mint is the original green', /--mint:#6ee7b7/.test(css));
ck('1', 'no yellow accent literal left', !/#f0c14b|rgba\(240,193,75/.test(t));
ck('1', 'VRAM bar follows the accent', /--gpu:#6ee7b7/.test(css));
ck('1', 'green tints replaced the warm ones', !/#2a2312|#241d0e|#5a4a1f|#2b2412|#261f10|#d9a83c|#8a6d24/.test(t));
ck('1', 'neutral base untouched', /--bg:#0f0f11/.test(css));
ck('1', 'complement blue back at full chroma', /--ram:#7ab8ff/.test(css));
ck('1', 'warn/bad/stack colours preserved', /--amber:#f0b429/.test(css) && /--red:#ff6b6b/.test(css) && /--stack:#a8a0d8/.test(css));
ck('1', 'queue add button is its own colour', /\.qadd\{[^}]*#7fdce8/.test(css));

group('2  brand line');
ck('2', 'logo is the PNG lockup (Telamisu wordmark, 1.53)', /<img class="logo"[^>]*alt="Telamisu"/.test(t));
ck('2', '"by KNC Studio" sits in front of the version', /<span class="ver"><span class="by">by KNC Studio<\/span> v1\.0\.\d<\/span>/.test(t));
ck('2', '.ver is styled', /\.bname \.ver\{/.test(css));
ck('2', '.ver .ver credit is quieter', /\.bname \.ver \.by\{/.test(css));
ck('2', 'title renamed', /<title>Telamisu v1\.0\.\d<\/title>/.test(t));
ck('2', 'old tagline removed', !/live webui · engine :8765/.test(t));
ck('2', 'no stale "Tela Hub" brand', !/<b>Tela Hub<\/b>/.test(t));
ck('2', 'no stale "Tela Miso" brand', !/Tela Miso/.test(t));

group('3  header controls');
ck('3', 'Start engine button gone', !/<button class="ghost" id="startBtn"/.test(t));
ck('3', 'Flag audit button gone', !/<button class="ghost" id="auditBtn"/.test(t));
ck('3', 'profile select hidden not deleted', /<select id="profile" hidden/.test(t));
ck('3', 'no visible "dedicated box" label', !/<label>profile/.test(t));
ck('3', 'startBtn listeners guarded', (js.match(/if\(\$\('#startBtn'\)\)/g) || []).length === 2);
ck('3', 'no unguarded auditBtn listener', !/^\s*\$\('#auditBtn'\)\.addEventListener/m.test(js));
ck('3', 'banner still owns Start engine', /id="sbStart"[^>]*>Start engine</.test(t));

group('4  resource bars');
['gpu', 'ram', 'stack', 'spill'].forEach(v =>
  ck('4', '--' + v + ' defined', new RegExp('--' + v + ':#').test(css)));
ck('4', 'bars paint with var(--<cls>)', /background:var\(--\$\{cls\}\)/.test(js));

group('5  Models | Status dropdown');
ck('5', 'button exists', /id="msBtn"/.test(t));
ck('5', 'label is Models | Status', /Models <span class="msbar">\|<\/span> Status/.test(t));
/* 1.0.1: Free GPU now sits between Free VRAM and the dropdown, so the window is wider */
ck('5', 'sits next to Free VRAM', /id="freeBtn"[\s\S]{0,700}id="msBtn"/.test(t));
ck('5', 'rail is a popover', /\.rail\{position:fixed[\s\S]*?display:none/.test(css));
ck('5', 'opens on body.ms-open', /body\.ms-open \.rail\{display:flex\}/.test(css));
ck('5', 'backdrop closes it', /msBackdrop/.test(t) && /msBack\.addEventListener\('click'/.test(js));
ck('5', 'Escape closes it', /e\.key==='Escape'\) msSet\(false\)/.test(js));
ck('5', 'work grid is 2 panes', /\.work\{grid-template-columns:minmax\(460px,1\.4fr\) 14px var\(--c3,470px\)/.test(css));
ck('5', 'rail cards preserved', ['stack', 'inventory', 'preflight', 'upEngines', 'kvModels'].every(id => t.includes('id="' + id + '"')));

group('6  references above prompt');
ck('6', 'References before Prompt', t.indexOf('<h4>References') < t.indexOf('<h4>Prompt'));
ck('6', 'refs id intact', /id="refs"/.test(t));

group('7  output spec');
ck('7', 'CRF field removed from out', !/\{k:'crf',\s*t:'number',label:'CRF'/.test(js));
ck('7', 'Pixel format removed from out', !/label:'Pixel format'/.test(js));
ck('7', 'size tiles kept', /id="tiles"/.test(t));
ck('7', 'crf still driven by tier', /S\.crf=t\.crf/.test(js));
ck('7', 'crf still reaches the CLI', /--crf/.test(js));

group('8/9  sampling');
ck('8', 'sampler defaults off', /sampler:''/.test(js));
ck('8', 'off renders as "off (default)"', js.includes("o===''?'off (default)':o"));
ck('9', 'first video chip is 25 LCM', /\[\[25,'25 · LCM'\],\[4,'4 · turbo knots'\]/.test(js));
ck('9', 'first image chip is 25 LCM', /\[\[25,'25 · LCM'\],\[12,'12 · fast'\]/.test(js));
ck('9', 'LCM chip sets the sampler', /if\(\/LCM\/i\.test\(b\.textContent\)\) S\.sampler='lcm'/.test(js));
ck('9', 'no res_multistep chip label left', !/'25 · res_multistep'|'25 · plain steps'/.test(js));

group('10/11 quality tier + sidecar');
const tierBlock = (js.match(/const TIERS = \{[\s\S]*?\n\};/) || [''])[0];
ck('10', 'four tiers with crf 20/16/12/8',
   ['Fast', 'Standard', 'Fine', 'Max'].every(l => tierBlock.includes("lbl:'" + l + "'")) &&
   ['20', '16', '12', '8'].every(c => tierBlock.includes('crf:' + c)), 'tierBlock ' + tierBlock.length + 'B');
ck('10', 'CLI-only note removed', !/tier sets --crf/.test(t));
ck('10', 'tier note moved to tooltip', /title="\$\{t\.note\}"/.test(js));
/* 1.53 removed the sidecar fold; renderCli() keeps its shape so call sites stay valid */
ck('11', '1.53: sidecar fold gone', !/id="sidecarFold"/.test(t));
ck('11', '1.53: cliLine/copy/json gone with it', !/id="cliLine"|id="copyBtn"|id="jsonBtn"/.test(t));
ck('11', 'renderCli() still kept in shape', /function renderCli\(\)\{/.test(js));

group('structural hygiene');
const ids = [...t.matchAll(/id="([^"]+)"/g)].map(m => m[1]);
const dup = ids.filter((v, i) => ids.indexOf(v) !== i && v !== 'diskFree');
ck('S', 'no duplicate ids (known: diskFree)', dup.length === 0, dup.length ? 'dup: ' + [...new Set(dup)].join(',') : '');
const refs = [...js.matchAll(/\$\('#([A-Za-z][\w-]*)'\)/g)].map(m => m[1]);
/* startBtn / auditBtn are looked up behind an if() guard on purpose — the buttons
   were removed in #3 but the wiring is kept optional, so a null here is correct. */
const GUARD_OK = new Set(['startBtn', 'auditBtn']);
const guarded = new Set([...js.matchAll(/if\(\$\('#([A-Za-z][\w-]*)'\)\)/g)].map(m => m[1]));
const missing = [...new Set(refs)].filter(id => !ids.includes(id) && !(GUARD_OK.has(id) && guarded.has(id)));
ck('S', 'every $("#id") exists in DOM', missing.length === 0, missing.length ? 'missing: ' + missing.join(',') : '');
ck('S', 'removed buttons only reached via guard',
   [...GUARD_OK].every(id => !ids.includes(id) && guarded.has(id) === refs.includes(id)));
ck('S', 'single <style> and <script>', (t.match(/<script>/g) || []).length === 1 && (t.match(/<style>/g) || []).length === 1);
ck('S', 'document closed', /<\/html>\s*$/.test(t));

console.log('\n' + (fail ? fail + ' FAILURE(S)' : 'ALL MISO CHECKS PASSED'));
process.exit(fail ? 1 : 0);
