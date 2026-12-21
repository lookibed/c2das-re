# suites Architecture

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. The folder
holds the external C test suites that verify the backend: for each suite a fetch script, a
runner, the ratchet state and the skip ledger; csmith's suite is generated, its ids the seeds
(section 3, `ARCHITECTURE_CSMITH.md`). Fetched inputs (`<suite>/fetch/`) and converted
output (`<suite>/work/`) are gitignored; only the runner and its two state files are tracked.

## 1. File charters

- `suite_runner.das` - the runner every suite shares: `run_suite_main(spec, verdict)` converts
  every `<id>.c` directly under the suite's tests folder into `work/<id>/` through
  `converter/pipeline.das` under the `linux` dialect (the baseline of a differential run is a
  native build on this host), runs the module under `--tier` (`SUITE_TIERS`: `interp`, the
  default, `jit` or `exe`) with both module folders loaded and a per-suite timeout in
  `work/<id>/` (a file the C program writes, c-testsuite 00187's `fred.txt`, lands there, never in
  the tree; daslang's caches leave none, see section 5), and hands the exit code and merged output to
  the suite's verdict. `expected_pass.txt` is the interpreter's ratchet, `expected_pass_jit.txt` the
  JIT's and `expected_pass_exe.txt` the exe's (`tier_ratchet`), each recorded by `--update` under
  its tier, since a tier judged by a list no run of it records hides its own regressions; a run is
  judged by its tier's list once the file exists, by the interpreter's before (`judged_ratchet`),
  and `tier_refusal` refuses an unknown tier (exit 2). Those lists are Dumper A's; a `--dumper c`
  run keeps its own beside them (`dumper_ratchet`: `expected_pass_c.txt`, `expected_pass_c_jit.txt`,
  `expected_pass_c_exe.txt`) under the same rule and the same code, `--update` writing Dumper C's
  list of the tier, so a Dumper C regression is told from the units it is known to be behind on;
  it never falls back to a Dumper A list. A run whose judged list does not exist, for either
  dumper, logs `missing_ratchet_note` and judges by none: every pass is newly passing and it exits
  0 unless the runner itself fails. The run's children log at `warning` whatever `DAS_LOG_LEVEL`
  the runner has: the JIT and the exe build report themselves at `info`, and their lines would join
  the output a verdict judges. Every tier writes the same `work/<id>/` folders and `work/skip_audit.tsv` (csmith: `work/<seed>/` and its verdict), so two
  runs of one suite under different tiers never run at the same time. Each test ends in one status: `pass`, `convert` (the dumper, the emitter or the
  compile check refused it), `timeout` (the module ran past the suite's limit), `exit`,
  `output`, or `skip`. The ratchet and the ledger live
  here too: a listed id that stops passing fails the run; an id that starts passing is
  reported, and `--update` rewrites the file as the ids the run passed, so a listed id that
  failed leaves it while the run exits 1; a failing test that is not listed is a count in the
  summary, not a skip. `--audit-skips` (`audit_suite`) runs the ledgered ids alone
  (`audited_lines`: each id once, sorted), as an unlisted id would run, and does not judge the
  ratchet: `finish_audit` writes `work/skip_audit.tsv` (id, feature, status, the reason's first
  line) and logs the tally per feature, where `audit_status` names a `convert` by the stage its
  error names (`dumper`, `emitter`, `compile`) and an `output` as `mismatch`, and a ledgered id
  with no `.c` file is `missing`; the csmith driver's `--audit-skips` judges its ledgered seeds
  the same way, its own `native` (the native build or run failed) and `crash` (a worker ended
  without a verdict) passing through. With `--update` an audit only adds to the ratchet
  (`join_audit_passes`): the ids that passed join, sorted, and nothing leaves; their skip lines
  stay until the ledger is rewritten, by `gcc_torture/filter.das` for the torture suite and by
  hand for csmith's. Its pieces serve the csmith driver too: `record` and `count_status` (one outcome into the `Tally`),
  `finish_run` (the summary, `--update`'s write of the ids it is handed into the tier's ratchet unless the run was
  filtered, the exit code), `convert_and_run` (one C file converted and run under a
  tier, with extra interpreter or JIT flags when a suite needs them), `tier_refusal`, `judged_ratchet`, `compare_output` (an
  exit code and output judged against the expected output), and `run_workers` with
  `spawn_one` (indices through worker processes of a script's `--one` and the worker's own
  arguments, csmith's `--tier`, a number at a time, each
  killed past a limit, its printed output kept), which the readability metric runs on too;
  `C_TESTSUITE_TESTS` and `GCC_TORTURE_TESTS` name the folders the two file-based suites'
  tests sit in.
- `suite_files.das` - what the suites and the readability metric agree on, needing no module
  folder so the `REVIEW.das` gates require it: `read_lines` and `read_ratchet` (the ratchet and
  the ledger as a run reads them), `c_file_ids` (the `.c` files of a folder by id, the suites'
  tests and the perf kernels), `phase_well_formed` (a phase column is `never` or a row id,
  `P<n>` or `P<n>.<m>` with at most one lowercase letter after `<m>`), `phase_number`,
  `highest_closed_phase` and `names_closed_phase` (the closed-phase check of `REVIEW.das`), `expected_input_keys` (the input keys the readability capture
  holds: each suite's listed ids less its ledgered ones, and every kernel as `perf/<kernel>` and
  `perf/<kernel>@copy`) and `gate_untracked`
  (a gate finding per tracked file under regenerated folders).
- `native_reference.das` - the native reference compiler every native build that judges a
  converted program runs (csmith's differential, the head-to-head's csmith judge and Lua gap,
  the ports README's native line): `native_reference` (the clang `default_clang` names, its
  `--version` first line and the refusal unless that line is `VERSIONS.md`'s whole
  `clang --version:` line), `version_first_line`, `pinned_clang_line`, `native_reference_refusal`, and `is_pinned_clang`
  with `clang_short` (the version alone, how the ports renderer marks a recorded compiler).
  Callers hand in the path, so it needs no module folder.
- `fetch_common.sh` - sourced by the three fetch scripts: `pin_of` (a pin out of
  `VERSIONS.md`), `at_pin` (a checkout at its pin with its build present) and
  `checkout_if_stale` (a fresh clone at the pin unless `at_pin` holds); `version_line` (a
  `--version` output's first line, white space stripped at both ends: `version_first_line`'s rule,
  which `chibicc/fetch.sh` reads the oracle's clang with).
- `c_testsuite/fetch.sh` - clones c-testsuite at the commit `VERSIONS.md` pins into
  `c_testsuite/fetch/c-testsuite`; a checkout already at the pin is left alone.
- `c_testsuite/run.das` - the single-exec suite on the shared runner: a test passes when its
  module exits 0 with the merged output `<id>.c.expected` holds, the suite's contract.
- `gcc_torture/fetch.sh` - a blob-less sparse clone of gcc-mirror/gcc at the release tag and
  commit `VERSIONS.md` pins, holding only `gcc/testsuite/gcc.c-torture/execute`.
- `gcc_torture/filter.das` - the import's filter, run by hand after a fetch and after a change to
  the ratchet: `skip.txt` gets a line for every top-level `execute/*.c` the first of the `RULES`
  in `gcc_torture/filter_rules.das` matches, less the ids `expected_pass.txt` lists
  (`skip_lines`), since a test that passes is judged, never skipped (a rule can only read the
  text; the ratchet knows what runs), so the file is reproducible from the filter and the
  ratchet. Both directions follow: an id an audit's `--update` adds to the ratchet loses its line
  at the next rewrite, and an id taken out of the ratchet by hand gets its line back when a rule
  matches it. The rules fire in their table order, the first match naming the line: the
  constructs no emulation reaches (asm with template text or operands, `-finstrument-functions`,
  the argument forwarding builtins, the builtins clang does not know, a variable-length array in
  a block-scope struct, frame and return addresses, the non-standard floating types, atomics and
  thread-local storage, a function defined inside a function) with the phase `never`, then the rules naming a ledger row (a test asking
  gcc for `-std=gnu89` or `-fpermissive`, or calling `__builtin_exit`, which only the permissive
  flags declare, under P7.8; `_Complex`, wide literals and a block-scope function declaration
  under P7.5; `__int128`, vectors, labels as values, an attribute
  outside the dumper's dropped list (`attribute_names`), `packed` or `aligned` alone, the
  setjmp builtins and any `__builtin_*` the emitter does not map (`unmapped_builtins`) under
  P7.6). A test that fails for a reason no rule can read is an ordinary failure the run counts.
  The `builtins/` and `ieee/` subfolders are not part of the suite.
- `gcc_torture/run.das` - the torture suite on the shared runner: a test passes when its module
  exits 0, the gcc harness's own contract (a failing test calls `abort`); output is not
  judged, as that harness does not judge it.
- `csmith/fetch.sh` - clones csmith at the commit `VERSIONS.md` pins into
  `csmith/fetch/csmith` and builds it there with cmake (`build/src/csmith`, and the generated
  `build/runtime/safe_math.h` beside the `runtime/` headers); with `--cvise` it also clones and
  builds the pinned cvise into `csmith/fetch/cvise` against `PATH_TO_LIBCLANG`, its Python
  packages at the versions the script names in the venv `csmith/fetch/cvise-venv`. A checkout at
  its pin with its build present is left alone; a failed build shows its log's tail; the venv
  records the package set it installed and installs again when the list differs.
- `csmith/run.das` - the differential driver (section 3, `ARCHITECTURE_CSMITH.md`): its own `main` over the shared runner's pieces, one worker process per
  seed (`--one <seed>`), the reducer's judge (`--check <file>`), the nightly run (`--nightly`, section 4, `ARCHITECTURE_CSMITH.md`); `csmith_ratchet` (the
  list a tier's run is judged by) and `finish_seeds` (the verdict, `--update`'s write) take the csmith folder, so a test stands one in.
- `csmith/nightly.das` - the nightly run's pieces (section 4, `ARCHITECTURE_CSMITH.md`): `night_generator` and
  `nightly_seeds` (the seeds a start seed draws), `date_start` and `parse_start` (the start a
  date or `--start` names), `night_status`, `nightly_verdict`, `is_judged`, `fails_night` and
  `keeps_files` (a seed's status as the night counts it, whether it counts toward N, fails the
  night, keeps its work folder), `draw_cap`, `night_refusal`, `nightly_report`,
  `nightly_result_path`, `write_atomically` and `nightly_exit_code`.
- `csmith/generate.das` - a seed's program (section 3, `ARCHITECTURE_CSMITH.md`): `csmith_program` runs the pinned csmith
  with `CSMITH_OPTIONS` and splices the runtime headers in; the driver and the readability
  metric generate through it.
- `csmith/verdict.das` - a seed's verdict file (`<seed>.verdict`, written and read) and
  `worker_outcome`, the outcome the driver draws from a worker that ended: its verdict,
  `timeout` when the driver killed it, `crash` when it exited without a verdict.
- `csmith/reduce.sh <seed> [reducer]` - the minimization harness (section 3, `ARCHITECTURE_CSMITH.md`): judges the seed
  afresh, writes the interestingness test `work/<seed>/interesting.sh`, runs the reducer (cvise
  by default) and leaves the result at `work/<seed>/min.c`.
- `<suite>/expected_pass.txt` - the ratchet: the sorted ids that pass; `expected_pass_c.txt` is
  Dumper C's (c-testsuite and gcc-torture).
- `<suite>/dumper_c_identical.txt` - the ratchet of Dumper C (c-testsuite and gcc-torture): the
  sorted `<dialect> <id>` lines whose Dumper C C-IR is Dumper A's byte for byte, which
  `compare/types/run.das` holds for every suite unit it compares and `--update-ratchet` writes
  (`compare/types/ARCHITECTURE.md`). `suite_runner.das`'s `--dumper c` converts with Dumper C;
  `dumper_refusal` refuses another value and `--audit-skips` with it, since `skip.txt` and the
  ratchet an audit joins (which `gcc_torture/filter.das` rewrites the ledger from) are Dumper A's.
- `<suite>/skip.txt` - the ledger of tests never run: one tab-separated line per id with the
  feature, the reason and the ledger row (`P<n>.<m>`) or phase that unblocks it, `never` for a
  feature no row will lift.
- `REVIEW.das` - the gate over the three suites: `expected_pass.txt` sorted and unique, every
  `skip.txt` line in the four-field shape with a row id or `never` (`phase_well_formed`), no line naming a closed phase
  (`names_closed_phase` in `suite_files.das`: a phase at or below the highest `v0.<N>.0` tag the
  repository carries, `highest_closed_phase`, never below `CLOSED_PHASE_FLOOR`, 4, since a
  shallow clone carries no tag), the same two checks over the `phase` of every `RULES` entry of
  `gcc_torture/filter_rules.das`, no id in both files, every csmith id a decimal seed, nothing tracked under a suite's `fetch/` or `work/`, and the
  module keys of `metrics/readability_linux.json` the expected input keys, so a diff to a
  ratchet list re-records the readability capture.
- `scripts/run_suite.sh <suite> [flags]` - fetches when needed and runs the runner from the
  repository root with `-load_module` for `dasCRuntime` and `c_runtime`.

## 2. Why the suites are not preflight gates

A full c-testsuite run converts every test file and spawns clang and daslang for each, about a
minute on this box; the torture suite converts every test its ledger does not skip, and a csmith
seed takes up to a minute to convert. The preflight `tests` lane stays the sub-second dastest
suites. The runners keep their own ratchet and run on their own schedule, the way
`docs/very-detailed-plan.md` section 8 describes.

## 3. The csmith run

Section 3, the differential (a seed's program, the ratchet and the skip ledger, the reference
compiler, the statuses, the options, the workers, the reducer), is in `ARCHITECTURE_CSMITH.md`.

## 4. The nightly run

Section 4, the nightly run (its seeds, its verdicts, the result file, the lock, the queued job), is in
`ARCHITECTURE_CSMITH.md`.

## 5. A unit's daslang cache {#unit-cache}

daslang keeps its module cache (late requires included, the JIT's `llvm_macro`, about 12 MB) and
the JIT's libraries under `.cache/daslang` in the folder it runs in, a root no option moves; a unit
runs in `work/<id>/`, so each would keep a copy (a JIT torture run left 18 GB). `convert_and_run`
passes `-no-module-cache` before a suite's flags and removes `work/<id>/.cache`, the JIT's
libraries with it, once the run ends: a unit compiles once, so no cache had a second run to serve. A
csmith worker killed, or dead before its verdict, never reaches that removal: the driver removes
the seed's `das/.cache` when it reads such a worker's outcome (`csmith/verdict.das` `unit_outcome`).
