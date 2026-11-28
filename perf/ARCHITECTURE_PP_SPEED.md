# perf Architecture - the preprocessor's speed probe

Companion to `ARCHITECTURE.md` in this folder: the speed of the frontend's preprocessor
(`frontend/pp_*.das`) on PureDOOM under the native interpreter and under the translator page's wasm
interpreter, and the load a browser user waits for before a program starts. Speed here is measured,
not gated: no test fails on a number.

## 1. File charters

- `pp_count.das` - the probe's mechanism: the counting provider and a unit counted (section 2), a
  pass, the rates over passes, PureDOOM's unit list and setup, and the tables (section 3).
- `pp_speed.das` - the probe's command line: `das perf/pp_speed.das -- [--doom <checkout>]
  [--passes K] [--host native|wasm-node|wasm-browser] [--cpu <model>] [--pinned-core N]`, from the
  repository root. One untimed warm-up pass, then K timed passes over every unit (0 or none:
  `samples.das`'s `samples_for` for a workload that allocates heavily, 9); exit 1 when a unit is
  missing or has an error, naming it, for a host it does not know, under `-jit` (the lane's tier is
  the interpreter, read from the compile by dasFlex's `flex_jit_tier`), and for a `--pinned-core`
  this process does not run on alone, where `/proc/self/status` can be read.
- `pp_speed_pin.das` - the start of the native and node lanes: `perf_lanes.das`'s `timed` (the
  pin `$C2DAS_TIMING_CORE` names, then the guard) and `pinned_core`, printed for the shell.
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
  a function-like macro, an own header, a feature-table query), the errors a unit reports and the
  ones it does not (a skipped group, a directive's line, a `#warning`), a missing unit, PureDOOM's
  sidecar defines, the rates and their text with the outlier, the tables, and the command line's
  exit on a unit's error and its refusals of a missing checkout, an unknown host and a pin it does
  not run under.

## 2. What is counted {#pp-speed-count}

A unit is preprocessed as the token oracle's `doom` corpus preprocesses it
(`compare/pp/pp_token_oracle.das`), with Dumper C's tables and headers: `pp_expand_start` under the
`linux` predefined-macro table, the `linux` feature table answering the `#if` queries, the own
headers' folder searched, and, for PureDOOM, its sidecar's `defines` after the table. Dumper C
itself refuses a sidecar's `defines` (`converter/dumper_c.das`), so it cannot dump PureDOOM. The
time builtins' clock is read once, in the setup, before the first pass. The units are the 62 `.c`
files of `src/DOOM/` in link order and the host, `doom/host/doom_main.c`.

A token is one `pp_next_token` hands out: the expanded stream the parser reads, not the lexer's raw
tokens, so a macro call counts as its expansion and a skipped group counts nothing. A byte is one
the file provider reads: `PpCountingProvider` is the `fio` provider with a counter, so a header
included twice without a guard counts twice and the predefined text, which no provider reads,
counts nothing. A unit's errors are the preprocessor's error diagnostics and its lexer's
diagnostics outside a skipped group and off a directive's line, the ones `compare/pp/` counts
against clang; a pass with any error stops the probe, since a speed over a stream that stopped
early measures nothing.

A pass is every unit once, timed by the wall clock around the loop (`get_time_nsec`): the files'
reads, the preprocessing, and each unit's teardown. One untimed pass, its errors checked, runs
before the timed ones: in the native lane it reads the files from the disk or the page cache and
grows the das heap to its working size, so every timed pass reads from the page cache; in the wasm
lanes the files sit in the in-memory file system before `main`, and the warm-up grows the heap
alone. The process's compile and start are outside the passes; daslang's `-log-compile-time`
timeline gives them.

## 3. The report {#pp-speed-report}

Each pass gives tokens per second and megabytes (10^6 bytes) per second. A rate over the passes is
the median, `median [min-max]`, and the spread `samples.das` gives a cell (half the range, the
sample farthest from the median left out from five passes on), followed, when one is left out, by
its signed distance from the median as `outlier_of` gives it. The heading names the unit count, the
tokens and bytes a pass, the warm-up and timed passes, the lane (host and tier), the pinned core
(-1 for none), the spread rule `spread_rule_of` gives the pass count, and the machine as
`boxes.das`'s `capture_label` names it. The browser capture's tables put each stage of a load in a
row and the cold and the warm loads in two columns, each `median [min-max] ±spread` in seconds,
under a heading with the load count's spread rule and the pinned core.

## 4. The wasm lanes

The wasm interpreter is the translator page's (`web/ARCHITECTURE.md` section 9): `daslang_static`
at `VERSIONS.md`'s daScript pin, memory64 and threads, built by `web/translator/interp/build_interp.sh`.
Its file system is in memory, so the probe's sources, the frontend with its tables and headers,
dasFlex's `flex/` and PureDOOM's sources are written under `/work`, which becomes the working
directory; daslib lives at the file system's root, which `-dasroot /` names once the working
directory moves. dasFlex is loaded with `-load_module`, as `scripts/env.sh` loads it natively. The
interpreter has no `/proc`, so the lanes pass the host's CPU model as `--cpu`. The node lane prints
the bundle read (the probe's files read from the host's disk), the runtime's start (the wasm
compiled and instantiated), the files written and `main` beside the probe's own table. The native
and the node lanes start as `timed` starts a sample (`ARCHITECTURE_SAMPLES.md` sections 1 and 4),
pinned to the core `$C2DAS_TIMING_CORE` names, the node process's compile and tier-up threads on
the same core; each passes the core as `--pinned-core`.

## 5. The browser loads

The translator page runs a program in a frame of its own: `daslang_static` loaded, the program's
files written, `main` called. `pp_speed_browser.js` serves a page that does the same, from a local
server with the cross-origin isolation the interpreter's threads need and the ten-minute cache
GitHub Pages gives, to a headless Chromium driven by playwright. A cold load starts a browser
profile of its own, so neither the HTTP cache nor the compiled-wasm cache holds anything; warm
loads share one profile after a first load that is not counted. A load records the runtime (the
page, the js and the wasm fetched, compiled and instantiated, from navigation), the files written,
and daslang's `-log-compile-time` timeline of `main`: arguments, builtin modules, module scan,
initialize, compile, simulate, run, teardown and shutdown. Time to start ends at `main`'s first
line: the runtime, the files written, and the timeline's arguments, builtin modules, module scan,
initialize, compile and simulate; a timeline missing one of them fails the load. The browser is
playwright's headless Chromium, whose version the record names: the interpreter's wasm takes the
exception references (`exnref`) Chromium enables from 137 on, and an older one refuses to
instantiate it, so the lane refuses a Chromium under 137 before its first load. A load fails at
once on a page error, a crashed page, an aborted wasm or a page that is not cross-origin isolated,
instead of waiting out its timeout. The browser loads run unpinned (`ARCHITECTURE_EXCEPTIONS.md`
section 2). The programs are the converted chibicc over an empty unit (the program the plan's speed
item names) and the probe itself over PureDOOM, a warm-up and one timed pass, the preprocessor's own
load.

## 6. The quotable run

The numbers a ledger quotes come from one run of `pp_speed_exclusive.sh` as the box's exclusive
job: the native lane and the node lane, a warm-up and nine timed passes each, then five cold and
five warm browser loads of each program. Nothing is built or converted inside it: the interpreter
(`build_interp.sh`), playwright with its Chromium, and the converted chibicc
(`pp_speed_prepare.sh`) come before it as normal jobs. Before its first timed step the script
refuses a missing one, an interpreter whose `interp.json` names another daScript commit than
`VERSIONS.md`, a PureDOOM checkout off its pin or without its patches, a missing `fetch/dasFlex`,
a node without wasm memory64 or `exnref`, and a Chromium under 137.

The run's record is the folder `PP7_OUT` names, which the script requires and never reuses. Before
the first lane it writes `environment.txt`: the commits of c2das-re (dirty marked), of the native
lane's daScript, of the pin, PureDOOM and dasFlex; the sha256 of the daslang binary and of
`daslang_static.js` and `.wasm`; node's, playwright's and Chromium's versions; the CPU model, the
kernel, the process's affinity and the pinned core; every `PP7_*` setting with
`C2DAS_TIMING_CORE` and `PLAYWRIGHT_BROWSERS_PATH`; and heavy's line, read from
`/var/log/heavy-exclusive.log` under the label `PP7_HEAVY_LABEL` names, else a line the lead
pastes heavy's stderr line into. `interp.json` is copied beside it. Each lane's raw log (every
pass) and its tables stay in the folder, with `loads.json`.

chibicc converted with 4 stand-in headers (3 empty: `glob.h`, `libgen.h`, `sys/wait.h`;
`stdnoreturn.h` with its one macro); the own header set does not cover them. The stand-ins live in
`pp_speed_prepare.sh`, never in `frontend/include`.
