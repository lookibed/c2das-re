// Checks the built translator program under node as the page drives it (web/ARCHITECTURE.md section 8):
// one translator.js instance answers every request (/io/<file>, /io/name, /io/sidecar.c2das, /io/go).
// Every example of the site's examples.json converts byte-equal to its `das`; a C error, a 300-deep
// nesting and a 513-term and a 2000-term sum are refused with the converter's text, not a crash; an
// example converts again after them, and with /io/want_cir its C-IR comes back. The first request's
// time and a later one are printed, not checked.
// usage: node run_translator.js <site dir holding translator.js, translator.wasm, examples.json>
//   one line per check, `ok` or `FAIL` with the first differing line; exits 1 on a failed check
'use strict';
const fs = require('fs');
const path = require('path');
const site = process.argv[2];
if (!site) {
  console.error('usage: node run_translator.js <site dir>');
  process.exit(2);
}
const examples = JSON.parse(fs.readFileSync(path.join(site, 'examples.json'), 'utf8')).examples;
let log = '';
let failed = 0;
const crash = what => {
  console.log('FAIL the program stopped: ' + what + '\n' + log);
  process.exit(3);
};
process.on('uncaughtException', crash);
const check = (name, ok, detail) => {
  if (!ok) failed++;
  console.log((ok ? 'ok ' : 'FAIL ') + name + (ok || !detail ? '' : ': ' + detail));
};
// the first line where `want` and `got` differ, both quoted
const firstDiff = (want, got) => {
  if (got === null) return 'no answer';
  const w = want.split('\n');
  const g = got.split('\n');
  for (let i = 0; i < Math.max(w.length, g.length); i++) {
    if (w[i] !== g[i]) return `line ${i + 1}: expected ${JSON.stringify(w[i])}, got ${JSON.stringify(g[i])}`;
  }
  return 'equal';
};
const t0 = Date.now();
require(path.resolve(site, 'translator.js'))({
  print: l => { log += l + '\n'; },
  printErr: l => { log += l + '\n'; },
  onAbort: crash
}).then(async m => {
  const FS = m.FS;
  console.log(`loaded in ${Date.now() - t0} ms`);
  const read = p => { try { return FS.readFile(p, { encoding: 'utf8' }); } catch (e) { return null; } };
  const times = [];
  const convert = (name, text, sidecar, wantCir) => new Promise(resolve => {
    for (const f of ['done', 'want_cir', 'out.das', 'out.err', 'out.cir.json']) { try { FS.unlink('/io/' + f); } catch (e) {} }
    FS.writeFile('/io/' + name, text);
    FS.writeFile('/io/name', name);
    FS.writeFile('/io/sidecar.c2das', sidecar);
    if (wantCir) FS.writeFile('/io/want_cir', '');
    const t = Date.now();
    FS.writeFile('/io/go', '');
    (function poll() {
      if (read('/io/done') === null) {
        if (Date.now() - t > 120000) crash('no answer to ' + name + ' in 120 s');
        return void setTimeout(poll, 4);
      }
      times.push(Date.now() - t);
      resolve({ das: read('/io/out.das'), err: read('/io/out.err'), cir: read('/io/out.cir.json') });
    })();
  });
  const example = (e, wantCir) => convert(e.file, e.c, JSON.stringify(e.sidecar), wantCir);
  const refused = async (name, file, text, reason) => {
    const r = await convert(file, text, '{}', false);
    const ok = r.das === null && r.err !== null && r.err.includes(reason);
    check(`${name} refused${ok ? ': ' + r.err.trim() : ''}`, ok, r.err === null ? 'no error' : r.err);
  };
  let equal = 0;
  for (const e of examples) {
    const r = await example(e, false);
    if (r.das === e.das) equal++;
    else console.log(`  ${e.id}: ${firstDiff(e.das, r.das)}${r.err ? ', err ' + r.err : ''}`);
  }
  check(`examples byte-equal: ${equal} of ${examples.length}`, examples.length > 0 && equal === examples.length);
  const sv = examples.find(e => e.id === 'switch_vm');
  check('switch_vm keeps its C comment', sv !== undefined && sv.das.includes('halt with r0 = 5!'));
  await refused('a return with no value', 'bad.c', 'int main(void) { return ; ; } }\n',
    'a return with no value from a function that returns one is invalid C');
  await refused('nest300', 'nest300.c', 'int main(void) {' + '{'.repeat(300) + '}'.repeat(300) + ' return 0; }\n',
    'nesting deeper than 256 levels is not parsed');
  const depth = 'an expression deeper than 512 levels is not converted (a converter limit: clang accepts it)';
  const sum = terms => 'int f(int a) { return a' + ' + a'.repeat(terms - 1) + '; }\n';
  await refused('a 513-term sum', 'chain513.c', sum(513), depth);
  await refused('a 2000-term sum', 'chain2000.c', sum(2000), depth);
  const hello = examples.find(e => e.id === 'hello') || examples[0];
  const again = await example(hello, true);
  check(`${hello.id} after the refusals byte-equal`, again.das === hello.das, firstDiff(hello.das, again.das));
  check(`want_cir answers the C-IR naming /io/${hello.file}`, again.cir !== null && again.cir.includes('/io/' + hello.file),
    again.cir === null ? 'no C-IR' : again.cir.slice(0, 200));
  console.log(`first request ${times[0]} ms, the last ${times[times.length - 1]} ms (printed, not checked)`);
  process.exit(failed === 0 ? 0 : 1);
}, crash);
