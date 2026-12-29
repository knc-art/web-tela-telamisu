/* Runs every tela checker as a child process and trusts ONLY the exit code.
   A grep-for-FAIL summary once let a checker that crashed on a syntax error report "clean",
   so nothing here reads stdout to decide pass or fail. */
const { execFileSync } = require('child_process');
const path = require('path');
const DIR = __dirname;
const PAGE = '%TELA_HOME%/hub-1.52/tela-hub-1.52.html';
const SUITE = [
  ['_check52.js', []], ['_check51.js', []], ['_checkstop51.js', []], ['_check12.js', []],
  ['_checkmiso.js', []], ['_checkpass2.js', []], ['_check52review.js', []],
  ['_verify52page.js', []], ['_check15.js', [PAGE]]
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
  console.log((code === 0 ? '  PASS ' : '  FAIL(' + code + ') ') + f.padEnd(18) + ' ' + tail.slice(0, 150));
}
console.log(bad ? '\nSWEEP FAILED (' + bad + ' checker(s))' : '\nSWEEP GREEN: ' + SUITE.length + ' checkers, exit 0 each');
process.exit(bad ? 1 : 0);
