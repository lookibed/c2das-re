# perf Architecture - the preprocessor's speed probe

Companion to `ARCHITECTURE.md` in this folder: the speed of the frontend's preprocessor
(`frontend/pp_*.das`) on PureDOOM under the native interpreter and under the translator page's wasm
interpreter, and the load a browser user waits for before a program starts. Speed here is measured,
not gated: no test fails on a number.

## 1. File charters

- `pp_count.das` - the probe's mechanism: the counting provider and a unit counted (section 2), a
  pass, the rates over passes, PureDOOM's unit list and setup, and the tables (section 3).
- `pp_speed.das` - the probe's command line: `das perf/pp_speed.das -- [--doom <checkout>]
  [--passes K] [--lane <name>] [--cpu <model>]`, from the repository root. K passes over every unit
  (0 or none: `samples.das`'s `samples_for` for a workload that allocates heavily, 9); exit 1 when
  a unit is missing or has an error, naming it.
- `machine.das` - the CPU model of the machine (`cpu_name`), which `perf_lanes.das` re-exports. The
  probe takes it alone, since `perf_lanes.das` requires the clang dumper and cannot compile in wasm.
- `pp_speed_bundle.js` - the files the probe reads, written under `/work` of the wasm interpreter's
  file system, and its arguments (section 4). Shared by the two wasm lanes, so both compile and read
  the same bytes.
- `pp_speed_node.js` - the probe in the wasm interpreter under node (section 4).
- `pp_speed_browser.js` - the browser loads (section 5), written as a JSON capture;
  `pp_speed_loads.das` renders it.
- `pp_speed_prepare.sh`, `pp_speed_exclusive.sh` - the run that gives the quotable numbers and its
  preparation (section 6).
- `tests/test_pp_speed.das` - a unit of known contents counted (an unguarded header read twice,
  a function-like macro), the errors a unit reports and the ones it does not (a skipped group, a
  directive's line), a missing unit, the rates and their text, the tables, and the command line's
  refusal of a missing checkout.

## 2. What is counted {#pp-speed-count}

A unit is preprocessed as Dumper C reads it (`converter/dumper_c.das`): `pp_expand_start` under the
`linux` predefined-macro table, the `linux` feature table answering the `#if` queries, the own
headers' folder searched, and, for PureDOOM, its sidecar's `defines` after the table - the macros
the converter dumps it with, as the token oracle's `doom` corpus takes them. The units are the 62
`.c` files of `src/DOOM/` in link order and the host, `doom/host/doom_main.c`.

A token is one `pp_next_token` hands out: the expanded stream the parser reads, not the lexer's raw
tokens, so a macro call counts as its expansion and a skipped group counts nothing. A byte is one
the file provider reads: `PpCountingProvider` is the `fio` provider with a counter, so a header
included twice without a guard counts twice and the predefined text, which no provider reads,
counts nothing. A unit's errors are the preprocessor's error diagnostics and its lexer's
diagnostics outside a skipped group and off a directive's line, the ones `compare/pp/` counts
against clang; a pass with any error stops the probe, since a speed over a stream that stopped
early measures nothing.

A pass is every unit once, timed by the wall clock around the loop (`get_time_nsec`): the files'
reads (from the OS cache after the first pass), the preprocessing, and each unit's teardown. The
process's compile and start are outside it; daslang's `-log-compile-time` timeline gives them.

## 3. The report {#pp-speed-report}

Each pass gives tokens per second and megabytes (10^6 bytes) per second. A rate over the passes is
the median, `median [min-max]`, and the spread `samples.das` gives a cell (half the range, the
sample farthest from the median left out from five passes on). The heading names the unit count,
the tokens and bytes a pass, the lane and the machine as `boxes.das`'s `capture_label` names it.
The browser capture's tables put each stage of a load in a row and the cold and the warm loads in
two columns, each `median [min-max] ±spread` in seconds.

## 4. The wasm lanes

The wasm interpreter is the translator page's (`web/ARCHITECTURE.md` section 9): `daslang_static`
at `VERSIONS.md`'s daScript pin, memory64 and threads, built by `web/translator/interp/build_interp.sh`.
Its file system is in memory, so the probe's sources, the frontend with its tables and headers,
dasFlex's `flex/` and PureDOOM's sources are written under `/work`, which becomes the working
directory; daslib lives at the file system's root, which `-dasroot /` names once the working
directory moves. dasFlex is loaded with `-load_module`, as `scripts/env.sh` loads it natively. The
interpreter has no `/proc`, so the lanes pass the host's CPU model as `--cpu`. The node lane prints
the runtime's start (the wasm compiled and instantiated), the files written and `main` (compile,
simulate, run) beside the probe's own table.

## 5. The browser loads

The translator page runs a program in a frame of its own: `daslang_static` loaded, the program's
files written, `main` called. `pp_speed_browser.js` serves a page that does the same, from a local
server with the cross-origin isolation the interpreter's threads need and the ten-minute cache
GitHub Pages gives, to a headless Chromium driven by playwright. A cold load starts a browser
profile of its own, so neither the HTTP cache nor the compiled-wasm cache holds anything; warm
loads share one profile after a first load that is not counted. A load records the runtime (the
page, the js and the wasm fetched, compiled and instantiated, from navigation), the files written,
and daslang's `-log-compile-time` timeline of `main`: builtin modules, module scan, initialize,
compile, simulate and run; time to start is everything before the run. The browser is playwright
1.54.2's headless Chromium 139: the interpreter's wasm takes the exception references (`exnref`)
Chromium enables from 137 on, and an older one refuses to instantiate it. The programs are the converted chibicc over an empty unit (the program the
plan's speed item names) and the probe itself over PureDOOM once, the preprocessor's own load.

## 6. The quotable run

The numbers a ledger quotes come from one run of `pp_speed_exclusive.sh` as the box's exclusive
job: the native lane and the node lane, nine passes each, then five cold and five warm browser
loads of each program. Nothing is built or converted inside it: the interpreter
(`build_interp.sh`), playwright with its Chromium, and the converted chibicc
(`pp_speed_prepare.sh`) come before it as normal jobs, and the script refuses a missing one before
its first timed step. chibicc converts only with four headers the own set lacks given as
stand-ins (`compare/pp/ARCHITECTURE_TOKEN_ORACLE.md` names the gap): `<glob.h>`, `<libgen.h>` and
`<sys/wait.h>` empty, since the port's patch removed every call they declared, and
`<stdnoreturn.h>` with its one macro. Each lane's raw log stays in the run's folder.
