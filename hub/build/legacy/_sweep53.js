/* Runs every 1.53 checker as a child process and trusts ONLY the exit code (same rule as
   _sweep52.js: a grep-for-FAIL summary once let a crashed checker report "clean"). */
const { execFileSync } = require('child_process');
const path = require('path');
const DIR = __dirname;
const PAGE = '%TELA_HOME%/hub-1.53/tela-hub-1.53.html';
const SUITE = [
  ['_check53.js', []], ['_check53ui.js', []], ['_check53review.js', []], ['_verify53page.js', []],
  ['_checkmiso53.js', [PAGE]], ['_check153.js', [PAGE]], ['_check51.js', [PAGE]],
  ['_checkstop51.js', [PAGE]], ['_check12.js', [PAGE]], ['_checkpass253.js', [PAGE]]
];
let bad = 0;
for (const [f, a] of SUITE) {
  const fp = path.join(DIR, f);
  let code = 0, tail = '';
  try {
    const out = execFileSync(process.execPath, [fp].concat(a), { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
    tail = out.trim().split('\n').pop() || '';
  } catch (e) {
    code = (typeof e.status === 'number') ? e.status : -1;
    tail = ((e.stdout || '') + '\n' + (e.stderr || '')).trim().split('\n').filter(l => /FAIL|Error|error:/.test(l)).slice(0, 4).join(' | ');
  }
  if (code !== 0) bad++;
  console.log((code === 0 ? '  PASS ' : '  FAIL(' + code + ') ') + f.padEnd(19) + ' ' + tail.slice(0, 150));
}
console.log(bad ? '\nSWEEP FAILED (' + bad + ' checker(s))' : '\nSWEEP GREEN: ' + SUITE.length + ' checkers, exit 0 each');
process.exit(bad ? 1 : 0);
