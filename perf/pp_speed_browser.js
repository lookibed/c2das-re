// The load the translator page's user waits for, in a headless browser
// (perf/ARCHITECTURE_PP_SPEED.md section 5): a page that runs a program as Run's frame does -
// daslang_static.{js,wasm} loaded, the program's files written to its in-memory file system, main
// called - served from a local server with the cross-origin isolation threads need and GitHub Pages'
// ten-minute cache. Cold loads each start a browser profile of their own (no HTTP cache, no code
// cache); warm loads reuse one profile after a first load that is not counted. Each load records the
// runtime (the page, the js and the wasm fetched, compiled and instantiated), the files written, and
// daslang's -log-compile-time timeline of main (compile, simulate, run).
// usage: node pp_speed_browser.js --interp <dir> --root <repository> --playwright <node_modules>
//          --out <loads.json> [--chibicc <converted folder>] [--loads N] [--passes K] [--timeout <s a load>]
//   programs: `chibicc` (the converted compiler over an empty unit, when --chibicc names its
//   conversion) and `pp` (perf/pp_speed.das, K passes over PureDOOM)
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
if (!interp || !root || !playwrightDir || !outPath) {
  console.error('usage: node pp_speed_browser.js --interp <dir> --root <repository> --playwright <node_modules> --out <loads.json> [--chibicc <converted folder>] [--loads N] [--passes K]');
  process.exit(2);
}
const { chromium } = require(path.resolve(playwrightDir, 'playwright'));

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
  programs.pp = program(files, '/work', ppSpeedArgv(['--passes', passes, '--lane', 'wasm-browser', '--cpu', os.cpus()[0].model.trim()]));
}

// the page: its own names live in one closure, since daslang_static.js declares globals (`out`)
const PAGE = `<!doctype html><meta charset="utf-8"><title>pp speed</title><script>
(() => {
  const program = new URLSearchParams(location.search).get('program');
  const lines = [];
  const at = {};
  const bundle = fetch('/bundle/' + program + '.json').then(r => r.json());
  window.Module = {
    noInitialRun: true,
    print: t => lines.push(t),
    printErr: t => lines.push(t),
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

// seconds of the timeline line `name` daslang's -log-compile-time prints under `startup:`
function stage(out, name) {
  for (const line of out) {
    const m = line.match(new RegExp('^\\t' + name + '\\s+([0-9.e-]+)$'));
    if (m) return parseFloat(m[1]);
  }
  return null;
}

async function load(context, base, name) {
  const page = await context.newPage();
  page.on('pageerror', e => console.error(name + ' page error: ' + e.message));
  page.on('crash', () => console.error(name + ' page crashed'));
  page.on('console', m => { if (m.type() === 'error') console.error(name + ' console: ' + m.text()); });
  await page.goto(base + '/?program=' + name);
  await page.waitForFunction(() => window.ppResult, null, { timeout, polling: 250 });
  const r = await page.evaluate(() => Object.assign({ ua: navigator.userAgent, isolated: crossOriginIsolated }, window.ppResult));
  await page.close();
  if (r.code !== 0) throw new Error(name + ' exited ' + r.code + ': ' + r.out.slice(-20).join('\n'));
  const builtins = stage(r.out, 'builtin modules');
  const scan = stage(r.out, 'module scan');
  const init = stage(r.out, 'initialize');
  const compile = stage(r.out, 'compile');
  const simulate = stage(r.out, 'simulate');
  const run = stage(r.out, 'run');
  const s = ms => ms / 1000;
  return {
    runtime: s(r.T.runtime), files: s(r.T.files - r.T.runtime), builtins, scan, init, compile, simulate, run,
    start: s(r.T.main) - run, total: s(r.T.main),
    browser: r.ua, isolated: r.isolated,
    probe: r.out.filter(l => /^(pp_speed:|\||k tokens\/s|MB\/s)/.test(l)),
  };
}

async function main() {
  await new Promise(ok => server.listen(0, '127.0.0.1', ok));
  const base = 'http://127.0.0.1:' + server.address().port;
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'pp_speed_browser_'));
  const result = { cpu: os.cpus()[0].model.trim(), loads, programs: {} };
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
