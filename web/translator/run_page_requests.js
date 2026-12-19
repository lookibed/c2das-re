// Drives the page's request logic (site/requests.js, the code app.js runs) under node against one built
// translator.js instance, with node's timers in place of the page's: an edit converts once after the
// debounce and sends nothing before it (the page's status says translating on the send); two quick edits convert the last text once; requests sent while one runs leave only the
// newest, whose answer alone arrives; a refusal names the line the C pane marks and shows no earlier
// module; the C-IR comes back only when asked; the diff baseline is the precomputed module for an
// untouched example and a conversion at the defaults for an edited text.
// usage: node run_page_requests.js <site dir holding translator.js, translator.wasm, examples.json>
//   one line per check, `ok` or `FAIL`; exits 1 on a failed check
'use strict';
const fs = require('fs');
const path = require('path');
const R = require('./site/requests.js');
const site = process.argv[2];
if (!site) {
  console.error('usage: node run_page_requests.js <site dir>');
  process.exit(2);
}
const examples = JSON.parse(fs.readFileSync(path.join(site, 'examples.json'), 'utf8')).examples;
let failed = 0;
const crash = what => { console.log('FAIL the program stopped: ' + what); process.exit(3); };
process.on('uncaughtException', crash);
const check = (name, ok, detail) => {
  if (!ok) failed++;
  console.log((ok ? 'ok ' : 'FAIL ') + name + (ok || !detail ? '' : ': ' + detail));
};
const DEFAULTS = { checks: 'safe', loops: 'range' };
const OTHER = { checks: 'off', loops: 'range' };
require(path.resolve(site, 'translator.js'))({ print: () => {}, printErr: () => {}, onAbort: crash }).then(async m => {
  m.FS.mkdirTree('/io');
  const sent = [], answers = [];
  let wake = null;
  const queue = R.createQueue({
    FS: m.FS, now: () => Date.now(), setTimeout, clearTimeout, hidden: () => false, debounceMs: 300, deadlineMs: 120000,
    onSend: req => sent.push(req),
    onAnswer: (req, ans) => { answers.push({ req, ans }); if (wake) wake(); },
    onTimeout: req => crash('no answer to ' + req.file)
  });
  // the answers that arrive until none comes for `quietMs` after the last
  const settle = quietMs => new Promise(resolve => {
    let t = null;
    const arm = () => { clearTimeout(t); t = setTimeout(() => { wake = null; resolve(); }, quietMs); };
    wake = arm;
    arm();
  });
  const reset = () => { sent.length = 0; answers.length = 0; };
  const hello = examples.find(e => e.id === 'hello') || examples[0];
  const st = (text, knobs, wantCir) => ({ example: hello, text, knobs, defaults: DEFAULTS, cache: {}, wantCir });

  // the warm-up the page does at load: one conversion of the example shown
  queue.submit(R.nextRequest(st(hello.c, DEFAULTS, false)));
  await settle(2000);
  check('the warm-up converts the example byte-equal', answers.length === 1 && answers[0].ans.das === hello.das);

  reset();
  const first = hello.c + '\nint c6_first(void) { return 1; }\n';
  queue.later(() => R.nextRequest(st(first, DEFAULTS, false)));
  await settle(1500);
  check('an edit converts once after the debounce', sent.length === 1 && answers.length === 1 &&
    answers[0].ans.das !== null && answers[0].ans.das.includes('c6_first'), JSON.stringify(sent.map(r => r.text.length)));

  reset();
  const second = hello.c + '\nint c6_second(void) { return 2; }\n';
  queue.later(() => R.nextRequest(st(first, DEFAULTS, false)));
  await new Promise(r => setTimeout(r, 100));
  check('an edit sends nothing before the debounce fires', sent.length === 0, `sent ${sent.length}`);
  queue.later(() => R.nextRequest(st(second, DEFAULTS, false)));
  await settle(1500);
  check('two quick edits convert the last text once', sent.length === 1 && answers.length === 1 &&
    answers[0].ans.das.includes('c6_second') && !answers[0].ans.das.includes('c6_first'));

  reset();
  for (const t of [hello.c, first, second]) queue.submit(R.nextRequest(st(t, DEFAULTS, false)));
  await settle(1500);
  check('requests sent while one runs: the first and the newest are sent, the newest alone answers',
    sent.length === 2 && sent[1].text === second && answers.length === 1 && answers[0].req.text === second,
    `sent ${sent.length}, answers ${answers.length}`);

  reset();
  const bad = 'int main(void) {\n  int a = 1;\n  return ;\n}\n';
  queue.submit(R.nextRequest(st(bad, DEFAULTS, false)));
  await settle(1500);
  const err = answers.length === 1 ? answers[0].ans.err : null;
  const at = R.errorPosition(err, hello.file);
  check('a refusal names line 3 of /io/' + hello.file + ' and shows no earlier module',
    err !== null && answers[0].ans.das === null && at !== null && at.line === 3, err);
  check('a position in another file marks no line', R.errorPosition(err, 'other.c') === null);

  reset();
  queue.submit(R.nextRequest(st(hello.c, DEFAULTS, false)));
  await settle(1500);
  queue.submit(R.nextRequest(st(hello.c, DEFAULTS, true)));
  await settle(1500);
  check('the C-IR comes back only when the tab asks', answers.length === 2 && !sent[0].wantCir && answers[0].ans.cir === null &&
    answers[1].ans.cir !== null && answers[1].ans.cir.includes('/io/' + hello.file));

  const plain = R.nextRequest(st(hello.c, OTHER, false));
  check('an untouched example under other knobs: the precomputed module is the baseline',
    !plain.baseline && R.baseline(hello, hello.c, {}) === hello.das && JSON.parse(plain.sidecar).checks === 'off');
  const cache = {};
  const edited = R.nextRequest({ example: hello, text: first, knobs: OTHER, defaults: DEFAULTS, cache, wantCir: true });
  check('an edited text under other knobs first converts at the defaults, without the C-IR',
    edited.baseline && edited.atDefaults && !edited.wantCir && JSON.parse(edited.sidecar).checks === 'safe');
  reset();
  queue.submit(edited);
  await settle(1500);
  cache[R.baselineKey(hello, first)] = answers[0].ans.das;
  const after = R.nextRequest({ example: hello, text: first, knobs: OTHER, defaults: DEFAULTS, cache, wantCir: false });
  check('then the cached default conversion is the baseline and the knobs convert',
    !after.baseline && R.baseline(hello, first, cache).includes('c6_first') && JSON.parse(after.sidecar).checks === 'off');
  process.exit(failed === 0 ? 0 : 1);
}, crash);
