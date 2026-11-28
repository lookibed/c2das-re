// The files the preprocessor's speed probe reads, as the wasm interpreter's in-memory file system
// holds them (perf/ARCHITECTURE_PP_SPEED.md section 4): every path relative to the repository root,
// written under /work, the probe's working directory. Shared by pp_speed_node.js and the browser
// harness, so both lanes compile and read the same bytes.
'use strict';
const fs = require('fs');
const path = require('path');

// [folder or file, extensions kept (null: every file)], each relative to the repository root
const PP_SPEED_TREES = [
  ['perf/pp_speed.das', null],
  ['perf/pp_count.das', null],
  ['perf/samples.das', null],
  ['perf/boxes.das', null],
  ['perf/machine.das', null],
  ['converter/sidecar.das', null],
  ['converter/cir.das', null],
  ['frontend', ['.das', '.h', '.defs']],
  ['doom/doom_sources.das', null],
  ['doom/doom.c2das', null],
  ['doom/host', ['.c', '.h']],
  ['doom/fetch/PureDOOM/src/DOOM', ['.c', '.h']],
  ['fetch/dasFlex/.das_module', null],
  ['fetch/dasFlex/flex', ['.das']],
];

// every file under `rel` of `root` whose extension `exts` keeps, by its path relative to `root`
function walk(root, rel, exts, out) {
  const full = path.join(root, rel);
  const st = fs.statSync(full);
  if (st.isFile()) {
    out[rel] = fs.readFileSync(full);
    return;
  }
  for (const name of fs.readdirSync(full).sort()) {
    const child = path.posix.join(rel, name);
    const cst = fs.statSync(path.join(root, child));
    if (cst.isDirectory()) {
      if (name !== 'tests') walk(root, child, exts, out);
    } else if (!exts || exts.includes(path.extname(name))) {
      out[child] = fs.readFileSync(path.join(root, child));
    }
  }
}

// the probe's files under the repository root `root`: { relative path: Buffer }
function ppSpeedFiles(root) {
  const out = {};
  for (const [rel, exts] of PP_SPEED_TREES) {
    walk(root, rel, exts, out);
  }
  return out;
}

// the daslang_static arguments that run the probe from /work with `probeArgs` after `--`
function ppSpeedArgv(probeArgs) {
  return ['-dasroot', '/', '-log-compile-time', '-load_module', '/work/fetch/dasFlex', '/work/perf/pp_speed.das', '--'].concat(probeArgs);
}

// `files` written under /work of the emscripten file system `FS`, which becomes the working directory
function writeTree(FS, files) {
  for (const rel in files) {
    const at = '/work/' + rel;
    FS.mkdirTree(path.posix.dirname(at));
    FS.writeFile(at, files[rel]);
  }
  FS.chdir('/work');
}

module.exports = { ppSpeedFiles, ppSpeedArgv, writeTree };
