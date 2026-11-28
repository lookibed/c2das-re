// The preprocessor's speed probe in the translator page's interpreter under node
// (perf/ARCHITECTURE_PP_SPEED.md section 4): daslang_static.{js,wasm} of <interp dir> loaded,
// the probe's files written to its in-memory file system, perf/pp_speed.das run as the native lane
// runs it. Prints the probe's table, its -log-compile-time timeline, and one line of the load:
//   wasm-node load: bundle read <s> (the probe's files read from the host's disk), runtime <s> (the
//   wasm compiled and instantiated), files <s> (written to the in-memory file system), main <s>
// usage: node pp_speed_node.js <interp dir> <repository root> [probe arguments...]
'use strict';
const os = require('os');
const path = require('path');
const { ppSpeedFiles, ppSpeedArgv, writeTree } = require('./pp_speed_bundle.js');

const [interp, root, ...probeArgs] = process.argv.slice(2);
if (!interp || !root) {
  console.error('usage: node pp_speed_node.js <interp dir> <repository root> [probe arguments...]');
  process.exit(2);
}
const tRead = performance.now();
const files = ppSpeedFiles(root);
const t0 = performance.now();
globalThis.Module = {
  noInitialRun: true,
  print: t => process.stdout.write(t + '\n'),
  printErr: t => process.stderr.write(t + '\n'),
  onRuntimeInitialized() {
    const tRuntime = performance.now();
    writeTree(Module.FS, files);
    const tFiles = performance.now();
    const argv = ppSpeedArgv(probeArgs.concat(['--host', 'wasm-node', '--cpu', os.cpus()[0].model.trim()]));
    let code;
    try { code = Module.callMain(argv) || 0; } catch (x) { code = x && typeof x.status === 'number' ? x.status : String(x); }
    const tMain = performance.now();
    const s = ms => (ms / 1000).toFixed(3);
    console.log('wasm-node load: bundle read ' + s(t0 - tRead) + ', runtime ' + s(tRuntime - t0) + ', files ' + s(tFiles - tRuntime) + ', main ' + s(tMain - tFiles));
    process.exit(code === 0 ? 0 : 1);
  }
};
require(path.resolve(interp, 'daslang_static.js'));
