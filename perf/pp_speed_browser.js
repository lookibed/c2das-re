// The load the translator page's user waits for, in a headless browser
// (perf/ARCHITECTURE_PP_SPEED.md section 5): a page that runs a program as Run's frame does -
// daslang_static.{js,wasm} loaded, the program's files written to its in-memory file system, main
// called - served from a local server with the cross-origin isolation threads need and GitHub Pages'
// ten-minute cache. Cold loads each start a browser profile of their own (no HTTP cache, no code
// cache); warm loads reuse one profile after a first load that is not counted. Each load records the
// runtime (the page, the js and the wasm fetched, compiled and instantiated), the files written, and
// daslang's -log-compile-time timeline of main (arguments to shutdown). A load fails at once on a page
// error, a crash, an aborted wasm or a page that is not cross-origin isolated; a Chromium older than
// MIN_CHROMIUM is refused before the first load.
// usage: node pp_speed_browser.js --interp <dir> --root <repository> --playwright <node_modules>
//          --out <loads.json> [--chibicc <converted folder>] [--loads N] [--passes K] [--timeout <s a load>]
//        node pp_speed_browser.js --playwright <node_modules> --check
//   programs: `chibicc` (the converted compiler over an empty unit, when --chibicc names its
//   conversion) and `pp` (perf/pp_speed.das, an untimed pass and K timed passes over PureDOOM);
//   --check prints playwright's and its Chromium's versions and exits 1 for a Chromium it refuses
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { ppSpeedFiles, ppSpeedArgv } = require('./pp_speed_bundle.js');

function flag(name, fallback) {
  const at = process.argv.indexOf('--' + name);
  return at > 0 && at + 1 < process.argv.length ? process.argv[at + 1] : fallback;
}
const interp = flag('interp');
const root = flag('root');
const playwrightDir = flag('playwright');
const outPath = flag('out');
const chibicc = flag('chibicc');
const loads = parseInt(flag('loads', '5'), 10);
const timeout = parseInt(flag('timeout', '1800'), 10) * 1000;
const passes = flag('passes', '1');
const checkOnly = process.argv.includes('--check');
if (!playwrightDir || !checkOnly && (!interp || !root || !outPath)) {
  console.error('usage: node pp_speed_browser.js --interp <dir> --root <repository> --playwright <node_modules> --out <loads.json> [--chibicc <converted folder>] [--loads N] [--passes K]\n'
    + '       node pp_speed_browser.js --playwright <node_modules> --check');
  process.exit(2);
}
const { chromium } = require(path.resolve(playwrightDir, 'playwright'));
const playwrightVersion = require(path.resolve(playwrightDir, 'playwright', 'package.json')).version;
// the first Chromium whose wasm takes the exception references (exnref) daslang_static is built with
const MIN_CHROMIUM = 137;

// playwright's Chromium version, launched headless once; throws for one older than MIN_CHROMIUM
async function chromiumVersion() {
  const browser = await chromium.launch({ headless: true });
  const version = browser.version();
  await browser.close();
  if (!(parseInt(version, 10) >= MIN_CHROMIUM)) {
    throw new Error('Chromium ' + version + ' is older than ' + MIN_CHROMIUM + ': its wasm has no exnref, daslang_static cannot instantiate');
  }
  return version;
}

if (checkOnly) {
  chromiumVersion().then(v => { console.log('playwright ' + playwrightVersion + ', Chromium ' + v); },
    e => { console.error('pp_speed_browser: ' + e.message); process.exit(1); });
  return;
}

// every file under `dir` (relative paths), the extensions `exts` keeps
function filesUnder(dir, exts) {
  const out = {};
  const walk = rel => {
    for (const name of fs.readdirSync(path.join(dir, rel)).sort()) {
      const child = rel ? rel + '/' + name : name;
      if (fs.statSync(path.join(dir, child)).isDirectory()) walk(child);
      else if (!exts || exts.includes(path.extname(name))) out[child] = fs.readFileSync(path.join(dir, child));
    }
  };
  walk('');
  return out;
}

// a program as the page reads it: its files (path under the file system's root: base64), the
// working directory and daslang's arguments
function program(files, cwd, argv) {
  const encoded = {};
  for (const p in files) encoded[p] = files[p].toString('base64');
  return JSON.stringify({ files: encoded, cwd, argv });
}

const programs = {};
if (chibicc) {
  const files = {};
  for (const [p, b] of Object.entries(filesUnder(chibicc, ['.das', '.inc']))) files['/run/chibicc/' + p] = b;
  for (const [p, b] of Object.entries(filesUnder(path.join(root, 'c_runtime/c_runtime'), ['.das']))) files['/lib/c_runtime/c_runtime/' + p] = b;
  files['/lib/c_runtime/.das_module'] = fs.readFileSync(path.join(root, 'c_runtime/.das_module'));
  for (const [p, b] of Object.entries(filesUnder(path.join(root, 'chibicc/fetch/chibicc/include'), ['.h']))) files['/run/include/' + p] = b;
  files['/run/empty.c'] = Buffer.from('int main(void) { return 0; }\n');
  programs.chibicc = program(files, '/run', ['-dasroot', '/', '-log-compile-time', '-load_module', '/lib/c_runtime',
    '/run/chibicc/main.das', '--', '-E', '-o', '/run/empty.i', '/run/empty.c']);
}
{
  const files = {};
  for (const [p, b] of Object.entries(ppSpeedFiles(root))) files['/work/' + p] = b;
  programs.pp = program(files, '/work', ppSpeedArgv(['--passes', passes, '--host', 'wasm-browser', '--cpu', os.cpus()[0].model.trim()]));
}

// the page: its own names live in one closure, since daslang_static.js declares globals (`out`)
const PAGE = `<!doctype html><meta charset="utf-8"><title>pp speed</title><script>
(() => {
  const program = new URLSearchParams(location.search).get('program');
  const lines = [];
  const at = {};
  const bundle = fetch('/bundle/' + program + '.json').then(r => r.json());
  const fail = what => { if (!window.ppFailure) window.ppFailure = String(what) + '\n' + lines.slice(-20).join('\n'); };
  window.addEventListener('error', e => fail(e.message || e));
  window.addEventListener('unhandledrejection', e => fail(e.reason && e.reason.stack || e.reason));
  window.Module = {
    noInitialRun: true,
    print: t => lines.push(t),
    printErr: t => lines.push(t),
    onAbort: what => fail('wasm abort: ' + what),
    onRuntimeInitialized() {
      at.runtime = performance.now();
      bundle.then(b => {
        const FS = Module.FS;
        for (const p in b.files) {
          FS.mkdirTree(p.slice(0, p.lastIndexOf('/')) || '/');
          FS.writeFile(p, Uint8Array.from(atob(b.files[p]), c => c.charCodeAt(0)));
        }
        FS.chdir(b.cwd);
        at.files = performance.now();
        let code;
        try { code = Module.callMain(b.argv) || 0; } catch (x) { code = x && typeof x.status === 'number' ? x.status : String(x); }
        at.main = performance.now();
        window.ppResult = { T: at, code, out: lines };
      });
    }
  };
  const s = document.createElement('script');
  s.src = '/interp/daslang_static.js';
  document.head.appendChild(s);
})();
</script>`;

const ISOLATED = { 'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'require-corp', 'Cross-Origin-Resource-Policy': 'same-origin', 'Cache-Control': 'max-age=600' };
const TYPES = { '.js': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json' };
const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://localhost');
  let body = null;
  let type = 'text/html';
  if (url.pathname === '/') {
    body = PAGE;
  } else if (url.pathname.startsWith('/interp/')) {
    const f = path.join(interp, path.basename(url.pathname));
    if (fs.existsSync(f)) { body = fs.readFileSync(f); type = TYPES[path.extname(f)] || 'application/octet-stream'; }
  } else if (url.pathname.startsWith('/bundle/')) {
    body = programs[path.basename(url.pathname, '.json')] || null;
    type = TYPES['.json'];
  }
  if (body === null) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, Object.assign({ 'Content-Type': type }, ISOLATED));
  res.end(body);
});

// seconds of the timeline line `name` daslang's -log-compile-time prints under `startup:`; throws
// for a line it does not find, so a stage is never read as 0
function stage(out, name, program) {
  for (const line of out) {
    const m = line.match(new RegExp('^\\t' + name + '\\s+([0-9.e-]+)$'));
    if (m) return parseFloat(m[1]);
  }
  throw new Error(program + ': no `' + name + '` line in the -log-compile-time timeline:\n' + out.slice(-20).join('\n'));
}

// the timeline's stages, each a field of a load's record and the line daslang prints it on; time to
// start sums the runtime, the files and every stage before `run`
const STAGES = [['arguments', 'arguments'], ['builtins', 'builtin modules'], ['scan', 'module scan'], ['init', 'initialize'],
  ['compile', 'compile'], ['simulate', 'simulate'], ['run', 'run'], ['teardown', 'teardown'], ['shutdown', 'shutdown']];
const BEFORE_MAIN = ['arguments', 'builtins', 'scan', 'init', 'compile', 'simulate'];

async function load(context, base, name) {
  const page = await context.newPage();
  let failed;
  const failure = new Promise((_, no) => { failed = no; });
  failure.catch(() => {});
  page.on('pageerror', e => failed(new Error(name + ' page error: ' + e.message)));
  page.on('crash', () => failed(new Error(name + ' page crashed')));
  page.on('console', m => { if (m.type() === 'error') console.error(name + ' console: ' + m.text()); });
  await Promise.race([page.goto(base + '/?program=' + name), failure]);
  if (!await page.evaluate(() => crossOriginIsolated)) throw new Error(name + ': the page is not cross-origin isolated, the interpreter has no threads');
  await Promise.race([page.waitForFunction(() => window.ppResult || window.ppFailure, null, { timeout, polling: 250 }), failure]);
  const r = await page.evaluate(() => Object.assign({ ua: navigator.userAgent, isolated: crossOriginIsolated, failure: window.ppFailure }, window.ppResult));
  await page.close();
  if (r.failure) throw new Error(name + ': ' + r.failure);
  if (r.code !== 0) throw new Error(name + ' exited ' + r.code + ': ' + r.out.slice(-20).join('\n'));
  const s = ms => ms / 1000;
  const record = { runtime: s(r.T.runtime), files: s(r.T.files - r.T.runtime) };
  for (const [field, line] of STAGES) record[field] = stage(r.out, line, name);
  record.start = record.runtime + record.files + BEFORE_MAIN.reduce((sum, field) => sum + record[field], 0);
  return Object.assign(record, {
    total: s(r.T.main), browser: r.ua, isolated: r.isolated,
    probe: r.out.filter(l => /^(pp_speed:|\||k tokens\/s|MB\/s)/.test(l)),
  });
}

async function main() {
  await new Promise(ok => server.listen(0, '127.0.0.1', ok));
  const base = 'http://127.0.0.1:' + server.address().port;
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'pp_speed_browser_'));
  const result = { cpu: os.cpus()[0].model.trim(), loads, pinned_core: -1, playwright: playwrightVersion, chromium: await chromiumVersion(), programs: {} };
  console.log('playwright ' + result.playwright + ', Chromium ' + result.chromium);
  try {
    for (const name of Object.keys(programs)) {
      const cold = [];
      for (let i = 0; i < loads; i++) {
        const context = await chromium.launchPersistentContext(path.join(scratch, name + '_cold_' + i), { headless: true });
        cold.push(await load(context, base, name));
        await context.close();
        console.log(name + ' cold ' + (i + 1) + ': ' + JSON.stringify(cold[i]));
      }
      const warm = [];
      const context = await chromium.launchPersistentContext(path.join(scratch, name + '_warm'), { headless: true });
      await load(context, base, name);
      for (let i = 0; i < loads; i++) {
        warm.push(await load(context, base, name));
        console.log(name + ' warm ' + (i + 1) + ': ' + JSON.stringify(warm[i]));
      }
      await context.close();
      result.browser = cold[0].browser;
      result.programs[name] = { cold, warm };
    }
  } finally {
    server.close();
    fs.rmSync(scratch, { recursive: true, force: true });
  }
  fs.writeFileSync(outPath, JSON.stringify(result, null, 1) + '\n');
}
main().catch(e => { console.error('pp_speed_browser: ' + (e && e.stack || e)); server.close(); process.exit(1); });
