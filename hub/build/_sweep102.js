/* _sweep102.js — runs the whole 1.0.2 checker suite against one page and trusts exit codes
   only (never stdout). House rule: a red checker is either a real regression or a stale
   assertion that gets adapted - it is not left red.
     - _check102sync / _verify102page : the 1.0.2 feature and page hygiene
     - _check12, _checkstop51         : guards that already pass on the served page
     - _check51/15/153, _checkmiso/53, _checkpass2/253 : legacy checkers, adapted to Telamisu
   The seven crashers that hardcoded %TELA_HOME% paths (_check52/53, _check53ui, the two
   reviews, the two 52/53 page verifiers) live in legacy\ and are out of the sweep.
   Run: node _sweep102.js [page]   (default: ..\telamisu.html; exit 0 = suite green) */
'use strict';
const { spawnSync } = require('child_process'), path = require('path');
const PAGE = path.resolve(process.argv[2] || path.join(__dirname, '..', 'telamisu.html'));
const CHECKERS = [
  ['_check102sync.js',  '1.0.2 synced compare feature'],
  ['_verify102page.js', '1.0.2 page hygiene + version consistency'],
  ['_check12.js',       '1.2 merge guards'],
  ['_checkstop51.js',   '1.51 Stop render'],
  ['_check51.js',       '1.51 UI moves'],
  ['_check15.js',       '1.5 hub changes'],
  ['_check153.js',      '1.53 review'],
  ['_checkmiso.js',     'Miso pass'],
  ['_checkmiso53.js',   '1.53 Miso pass'],
  ['_checkpass2.js',    'brand pass (Teramisu-era, adapted)'],
  ['_checkpass253.js',  'brand pass (Telamisu-era, adapted)'],
];
console.log('sweep 1.0.2 · page: ' + PAGE + '\n');
const results = [];
for (const [file, label] of CHECKERS) {
  const script = path.join(__dirname, file);
  const r = spawnSync(process.execPath, [script, PAGE], { encoding: 'utf8' });
  const code = r.status === null ? 'crash' : r.status;
  const passed = code === 0;
  results.push([file, label, code]);
  console.log((passed ? '  PASS  ' : '  FAIL  ') + file.padEnd(20) + '  ' + label);
  if (!passed) {
    const tail = ((r.stderr || '') + (r.stdout || '')).trim().split(/\r?\n/);
    const fails = tail.filter(l => /FAIL/.test(l)).slice(0, 12);
    fails.forEach(l => console.log('          ' + l.trim()));
    if (!fails.length) tail.slice(-8).forEach(l => console.log('          ' + l));
  }
}
const bad = results.filter(r => r[2] !== 0);
console.log('\n' + (bad.length ? bad.length + ' of ' + results.length + ' checkers red: ' + bad.map(r => r[0]).join(', ')
                              : 'sweep green: all ' + results.length + ' checkers pass'));
process.exit(bad.length ? 1 : 0);