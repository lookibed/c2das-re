# perf Architecture

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. The folder is
the performance comparison of `docs/very-detailed-plan.md` section 2: C kernels, the harness that
times them under every lane, and the stored results; the interpreter audit on Lua is in
`ARCHITECTURE_AUDIT.md`, the guard every sample runs under in `ARCHITECTURE_SAMPLES.md`, the
exception ledger in `ARCHITECTURE_EXCEPTIONS.md`, the preprocessor's probe in `ARCHITECTURE_PP_SPEED.md`.

## 1. File charters

- `kernels/<name>.c` - one kernel each: a `static void kernel_run(void)` and a `static int
  kernel_result(void)` over file-scope variables, nothing else; no kernel knows its expected result,
  the native lane measures it and every das lane must reproduce it or its cell is an error. The
  first three are this tree's versions of dasProfile's scalar kernels with its parameters (`primes`
  14000, `fib_loop` 6511134, `fib_recursive` 31): `primes` tests `i < n` in `isprime` and returns
  `int` where dasProfile's tests `i != n` and returns `bool`, and no kernel function is `noinline`,
  so a cell here reads beside dasProfile's row without being its program; `kernels/dasprofile/`
  holds its programs. The other kernels each cover one ledger item's constructs: `fixed_mandel` is
  P2.1's, a 16.16 fixed-point Mandelbrot over struct vectors passed and returned by value; `sieve`
  and `matmul` are P2.2's, a sieve over a fixed byte array and a 96x96 product over two-dimensional
  arrays; `blit` is P2.3's, a byte copy through walking pointers over malloc'd buffers kept across calls (P8.15 (c)); `qsort_cmp`
  is P4.6's, an array of records sorted by `qsort` through a converted comparator, a function value
  with `var` pointer positions; `bit_pack` is P4.7's, read-modify-writes of bitfields under the
  `linux` dialect in a record of naturally aligned units, in a record whose bitfield takes a
  two-byte unit and that each round is built from an initializer folding that unit's word through
  `c_unit_bytes`, in a record holding an underaligned bitfield record that takes a padding field,
  and in a union whose bitfield member puns with a plain one beside an unnamed bitfield; `str_copy`
  is P4.8's, assignments read as values: a fill whose stored byte feeds a sum through an index the
  store steps (`sum += (text[i++] = b)`) and a NUL-terminated copy whose loop tests the byte it
  stored (`while ((*d++ = *s++))`); `va_forward` is P4.4's, a variadic sum called in a hot loop
  whose list `va_copy` copies, both copies forwarded to a consumer taking a `va_list`, and a format
  helper forwarding its list to `vsnprintf`; `switch_local` is P4.8's, a switch in a hot loop whose
  case-level local a later case assigns and reads, and a goto into a block whose local hides a
  global of external linkage, so the flattened local takes a free name (`g1`); `compound_lit` is
  P4.9's, compound literals as call arguments (a record by value, an array as a pointer, a record's
  address) and as assigned values in a hot loop, an `_Alignof` in the arithmetic, a pointer to a
  record the unit never defines passed through, a two-dimensional `char` table from string literals
  read through its rows, and a flexible array member filled and summed; `setjmp_general` is P4.9's
  too, `r = setjmp(buf)` re-entered by a longjmp on every pass of a hot loop and the value
  accumulated, glibc's `struct __jmp_buf_tag` declared in the kernel since a kernel includes no
  header; `switch_goto` is P5.1's, lua's VM dispatch: a loop over an opcode array whose switch cases
  jump into another case's block and into the middle of one, so every such goto re-dispatches the
  switch's matched-flag loop; `do_while_effect` is P5.1's too, `do { ... } while (--n > 0)` nested
  in another, the decrement in the condition; `first_member` is P7.0f's, lua's `s2v(base + a)` and
  `gco2t(o)` in a hot loop. The kernel's parameter is a `volatile` static that `kernel_run` reads on
  every call: with a literal argument clang hoists the idempotent call out of the rep loop (the
  native lane reports zero), and daslang's optimizer evaluates a pure call with constant arguments
  at compile time whatever `infer_time_folding` says, so the interpreter lane measured a store. The
  converter keeps `volatile` (`converter/ARCHITECTURE_EMITTER_LOOPS.md`): the das read is a
  `c_volatile_load` no tier folds, one per call, so the das program has the unknown trip count the
  native one has.
  A kernel holds no `main`, no `#include` and no `printf` or `clock` prototype, since the
  harness supplies `main` and those two prototypes (`perf_compose.das`), and no expected result,
  since the native lane's result is the value every das lane must match; it declares every
  other libc function it calls with a prototype of its own.
- `kernels/dasprofile/<name>.c` - the dasProfile method's kernels: dasProfile 436d58d's
  `tests/cpp/<name>.cpp` in C, file for file, for `fib_loop`, `fib_recursive` and `primes`: the
  same functions with external linkage, the same loops and parameter, `PROFILE_NOINLINE` as
  `__attribute__((noinline))` and `bool` as `_Bool`, in the kernel shape above.
- `run.das` - the harness, by one of two methods (`--method`, section 6). By the default one it
  composes each kernel (`perf_compose.das`), builds the native lane
  with the pinned clang at `-O3 -funsigned-char` (dasProfile's Release build gives its C++
  kernels `-O3`, and the lane follows its method), converts the same file through `converter/pipeline.das` (thirteen times: the second under
  `--param-writes copy` for the `interp-copy` lane, the third under `--loops while` for the
  `interp-while` lane, the fourth under `--first-member reinterpret` for the `interp-reinterpret` lane, the fifth under `--inline-helpers` for the `interp-inline` lane, the sixth under `--switch-dispatch goto` for the `interp-goto` lane, the seventh under `--checks off` for the `interp-checks-off` lane, the eighth under `--past-end inline` for the `interp-past-end-inline` lane, the ninth under `--fn-macros expand` for the `interp-fn-macros-expand` lane, the tenth to twelfth under `--forms-off pointer_steps`, `ranged_loops` and `c_switch` for the `interp-pointer-steps-off`, `interp-ranged-loops-off` and `interp-c-switch-off` lanes, the thirteenth under `--switch-dispatch table` for the `interp-table` lane), and runs each lane as its own process `--samples` times (nine by default, `samples_for`). A cell is the median, ± its spread (`ARCHITECTURE_SAMPLES.md` section 5); startup never enters a cell because the program
  times itself; each das lane logs its argv at `info`. The `exe` and `aot` lanes each stand
  only on the binary their build leaves (an earlier run's removed first), since the tier
  returns the build's exit code when the build fails: a failed build is the lane's error,
  carrying the exe build's linker message (daslang's first line after `Output:`, else its first
  line past the `info` lines) or `aot_build_line` (the AOT generator's `out of heap memory` line,
  else the first `error[` or `: error:` line, else the last reported line).
  The run writes `results_linux.json` (`results_method_linux.json` under `--method dasprofile`), or
  the `--out <file>` it is given (which `--table` then reads; the delta's default baseline stays
  the method's committed file at HEAD), and prints the results table,
  `--ratios` adds the ratio table, and the delta table follows whenever a baseline capture
  exists (section 5); `--table` renders the stored file instead of measuring, `--readme`
  rewrites the method's section between its markers in `docs/performance.md` (the results table, or the
  comparison with dasProfile's capture) from the run or, under `--table`, the stored file, `--report <path>` writes
  the results, ratio and delta tables as one markdown block to `<path>` and prints it, and
  `--check` exits 1 when a cell drifts from the baseline past `--tolerance` percent (10 by
  default), or past twice the baseline cell's spread where that is wider, either way, or one
  capture lacks a cell the other has, each named on an error line, and
  0 otherwise, a lane error the baseline shares included (a cell both lack reproduces it).
- `perf_measure.das` - the samples and the cell of a timed lane (`measure`, `accept_lane`,
  `measure_native`, `measure_lane`, `measure_tiers`, `cell_json`), shared with `compare/run.das`.
- `samples.das`, `ab_band.das`, `ab.das` - the sample count, the median, spread and outlier of a cell, and the A/B decision over a batch with its command line (`ARCHITECTURE_SAMPLES.md` sections 5, 6).
- `perf_lanes.das` - the lanes and the sample arithmetic `run.das` shares with
  `ports/publish.das`: the native lane's build command (the pinned clang, `NATIVE_FLAGS`
  `-O3 -w -funsigned-char`, a program's C files in order), the interpreter and JIT commands over a converted module, the `exe`
  and `aot` builds through `converter/tiers.das` (each standing only on the binary it leaves,
  named as the tier names it, an earlier run's removed first, with the build's line as the
  error, the run it ends with `guarded`), the sample guard and pin (`guarded`, `timed`, `run_error`), `samples.das` and `machine.das` (the CPU model) re-exported, the clang and daslang version
  lines (each the first line past the `info` lines), and the helpers `lua/run.das` shares with
  `ports/publish.das`: `lines_without` (a text's lines not starting with a prefix),
  `program_output` (a run's output without the JIT's `info` lines), `in_folder` (a command run
  in a folder through `sh`) and `layout_dir` (the folder a layout's conversion lands in).
  `BUILD_TIMEOUT`, 3600 s, bounds each step of an `exe` or `aot` build and the run it ends with:
  `run_tier` passes its timeout to every process the tier starts, and a build or run past it is
  the lane's error naming the limit, even when a binary was left.
- `perf_compose.das` - the C program of a kernel, by either method: `composed_source` puts the kernel between
  the profile prologue (the `printf` and `clock` prototypes, the CRT's `CLOCKS_PER_SEC` as a
  constant) and epilogue (dastest's budget loop in C: a 0.5 s budget, reps regrown from the
  measured rate as `reps * budget / total * 1.2`, at most a hundredfold and at least one more
  per round, so a sub-tick kernel still converges, then one line `<seconds per run> <runs>
  <result>`), and `write_composed` writes it into a work folder. The harness builds and
  converts that program; the readability metric converts it. The kernels are listed by
  `c_file_ids` of `suites/suite_files.das`, and `kernel_ids` names the kernels a method runs.
  `composed_method_source` is dasProfile's `profile.h` around a method kernel (section 6),
  `write_method_composed` writes it into `work/<kernel>/method/`; its native build takes
  `METHOD_NATIVE_DEFINE`, which compiles the clock's C body.
- `perf_tables.das` - the lanes and the tables over a capture read as JSON, in the lanes the capture
  lists (`lanes_of`, every lane for one that lists none): the results table (the fastest lane of a
  row bold), the ratio table (each lane's median over native's, two decimals, native 1.00) with its
  `SUSPECT` lines, the delta table against a baseline capture with its `FLAG` lines, the report
  holding the three, the cells `--check` finds drifted (`drifted_cells`), and the comparison of the
  dasProfile-method capture with dasProfile's own (`render_method_comparison`, `SHARED_KERNELS`,
  `DIFFERENT_PROGRAMS`). A missing cell is `n/a` in every table. All of them render through daslib's
  `md_boost` `render_md_table`. It measures nothing and reads no file.
- `perf_cli.das` - the file side of the harness: the baseline capture (section 5), the text a run
  prints and writes as its report, the `--check` verdict (`check_drift`), and the `docs/performance.md` section of
  either method between its markers (`write_readme`); whole files are read and written through
  daslib `fio`'s `fread(path)` and `fwrite(path, text)`.
- `boxes.das` - the box names, kept here alone: `BOXES` (a CPU-model substring to `bench`, `PC`,
  `fx`), `box_of`, `box_label`, `capture_box`, `box_refusal` (a `--box` the CPU contradicts),
  `same_box`, `two_boxes_line` and `capture_label`, a provenance line's `<box> (<cpu>)` (section 5).
- `tests/` - the dastest suite over `perf_tables.das`, `perf_cli.das`, `boxes.das` and the method kernels'
  selection, driven by JSON fixtures and a scratch markdown document, over `perf_lanes.das`'s arithmetic, commands and the AOT tier's refusal of program
  arguments, and `run.das` itself as a child process: `-?`, `--table --readme` into a scratch `docs/performance.md`, one sample of `blit` into an
  `--out` file, whose `interp-copy`, `interp-while`, `interp-reinterpret`, `interp-inline`, `interp-goto`, `interp-table`, `interp-checks-off`, `interp-past-end-inline`, `interp-fn-macros-expand` and the three `interp-*-off` cells must time their conversions and match
  the native result, one sample of the dasProfile method over `fib_loop` and `fib_recursive`
  whose five lanes must stand and whose `--check` against a far-off baseline must exit 1 naming
  the drifted and the missing cells, the committed method capture under `--table`, `--method
  nope` a usage error, `dasprofile_capture.das`'s usage error, refusal and stamp, and one sample of
  `fib_recursive` under a `PATH_TO_LIBCLANG` whose `clang++` (the AOT host's compiler) fails,
  whose `aot` error must carry that compiler's output, and one under a `PATH` whose `c++` (the
  linker daslang's `-exe` build calls) fails, whose `exe` error must carry the failed link, and
  `sampler/` (its `ARCHITECTURE.md` section 3); the preflight tests lane runs it.
- `results_linux.json` - the committed capture: CPU, box, platform, timestamp, the method, the clang
  and daslang versions, the sample count, the lanes, and per kernel and lane the median, spread,
  rep count, the result and raw samples. `results_method_linux.json` - the same of the
  dasProfile method.
- `profiles/<program>_<lane>.txt` - the phase-end profiles `AGENTS.md` asks for: the top-10
  functions by self time of each program and lane in the speed tables (Lua fib and nbody through
  the ports' `bench/timed.lua`, Doom demo1, the compare projects, a kernel whose cell moved against
  its prediction, with the hot function's IR as `<kernel>_jit_ir_<form>.txt`), each naming the
  command, the commit, the re-capture's lane/native ratio and the sample count. The native and JIT
  lanes are `sampler/` runs at 100 us gated on the host's `clock()` pair where the program makes
  one (Lua's `os.clock`, Doom's host; a compare bench reads `clock_gettime`, which
  `sampler/gate_shim.c` turns into the pair; a kernel's budget loop calls `clock()` every round, so
  a kernel is sampled ungated with the daslang host's own files set apart), symbolized against the
  JIT's cached `.dll`; the interpreter lane is daslang's `--das-profiler` over the host's
  `-return-from-main` run, folded to self time, at an argument whose per-call event store fits the
  memory cap; `doom_demo1_interp_no-intptr.txt` is Doom's after F114 (no `intptr` call in a pointer comparison).
- `dasprofile_linux.json` - borisbat/dasProfile's own capture (`profile_results_linux.json`)
  from this machine, with `dasprofile_commit` and `toolchain` stamped on by
  `dasprofile_capture.das`; `dasprofile.sh` makes it (section 6).
- `scripts/run_perf.sh` - runs the harness from the repository root with both module folders
  loaded; `--from-scratch` and `--check` run both methods (section 6).
- `dasprofile.sh` - dasProfile at the commit `VERSIONS.md` pins, run on this machine: the daScript
  SDK installed from `DASLANG_ROOT`'s build tree at the path `VERSIONS.md` names, the headers the
  install omits copied in (`docs/probe-findings.md` F68), dasProfile cloned into
  `work/dasprofile/src`, configured against the SDK with the pinned clang and clang++, its C++
  lane, its module and its AOT module built, its runner run `--json --das-only` from the SDK's
  `examples/profile`, and its capture handed to `dasprofile_capture.das`.
- `dasprofile_capture.das` - writes `dasprofile_linux.json`: dasProfile's capture with the
  commit and the toolchain line (its C++ compiler, daslang and LLVM) on top.

## 2. The lanes

`native` is the C program; `interp` and `jit` are `daslang` and `daslang -jit` over the
converted module with `-load_module` for `c_runtime` and `dasCRuntime`, the `jit` lane's DLL built as the conversion's entry module says (one LLVM module under the sidecar's `jit_whole_program`, `converter/ARCHITECTURE_EMITTER.md` section 4, else a partition per das module), the lane adding no flag, which after `--` the program would read as its argument (F92); `interp-copy` is
`daslang` over a second conversion of the kernel under `--param-writes copy`, into
`work/<kernel>/copy/`, the faster form of the "speed vs idiomatic" pair the converter offers
(`converter/ARCHITECTURE_EMITTER.md` section 4): every other lane runs the default `in-place`
conversion, and the copy lane's cells read beside `interp`'s, since the interpreter writes a
local faster than an argument slot (`blit` writes its three parameters in its loop);
`interp-while` is `daslang` over a third conversion under `--loops while`, into
`work/<kernel>/while/`, the `while` forms a canonical counting `for` took before the range
rewrite (`converter/ARCHITECTURE_EMITTER_LOOPS.md`), so the opt-out of the default is measured
beside it; `interp-reinterpret` is `daslang` over a fourth under `--first-member reinterpret`, into
`work/<kernel>/reinterpret/` (`converter/ARCHITECTURE_EMITTER_AGGREGATES.md`); `interp-inline` over a fifth under `--inline-helpers`, into `work/<kernel>/inline/` (`converter/ARCHITECTURE_EMITTER_CONTROL.md`); `interp-goto` over a sixth under `--switch-dispatch goto`, into `work/<kernel>/goto/` (`converter/ARCHITECTURE_EMITTER_CONTROL.md`, the jump table and the flat case groups); `interp-checks-off` over a seventh under `--checks off`, into `work/<kernel>/checks-off/`, every converted function carrying `unsafe_deref` and `hint(unsafe_range_check)`; `interp-past-end-inline` over an eighth under `--past-end inline`, into `work/<kernel>/past-end-inline/` (no kernel takes `&a[k]` with a plain-load index, so its text is the default's until one does); `interp-fn-macros-expand` over a ninth under `--fn-macros expand`, into `work/<kernel>/fn-macros-expand/`, every function-like macro's expansion spelled in place of its `[inline] def`'s call (`converter/ARCHITECTURE_EMITTER_MACROS.md`; no kernel expands a function-like macro of its own, so its text is the default's until one does); `interp-pointer-steps-off`, `interp-ranged-loops-off` and `interp-c-switch-off` over a tenth to twelfth under `--forms-off` of each form, into `work/<kernel>/<form>-off/` (`converter/ARCHITECTURE_EMITTER_TEXT.md`, the forms switched off), a kernel without the form keeping the default's text; `interp-table` over a thirteenth under `--switch-dispatch table`, into `work/<kernel>/table/` (`converter/ARCHITECTURE_EMITTER_CONTROL.md`, the flat dense switch; no kernel has a dense switch, so its text is the default's until one does); `exe` is the JIT-linked executable; `aot` is the `-ctx` context compiled with the seven-line host of
`converter/tiers.das`, which links `dasCRuntime/src/*.cpp` into the host because the
generated context declares `Module_CRT` and includes its header. The host compiles with the
pinned clang's `clang++` at `-O3`, the native lane's compiler and level, so the two lanes
differ only in the program: under the system GCC 14 at `-O2` the inliner's struct temporaries
stay in memory, where a two-field store read back as one eight-byte load stalls on
store-to-load forwarding (`fixed_mandel` 5.1 times native, 0.9 under clang), and GCC turns
the second recursive call of `fib_recursive` into a loop, so the cell times a cheaper program
than the kernel (0.01 times native, 0.9 under clang). `-funsigned-char` stays native-only:
the C++ spells every byte type as `uint8_t` or `int8_t`, and the static runtime it links is
built with the platform's `char`. Under the default method the kernels reach the CRT
clock through the converter's libc map (`clock` is `crt::clock`, process CPU time), so every
lane times itself with the same clock; under the dasProfile method every lane reads the steady
clock (`clock_gettime(CLOCK_MONOTONIC)` natively, `crt::c_monotonic_ns`, `std::chrono::steady_clock`,
in the conversion), the clock dasProfile's harness reads. The dasProfile method has the lanes
`native`, `interp`, `jit`, `exe` and `aot`, over `work/<kernel>/method/`.

## 3. What the table says

The ratio table reads across machines where the times do not. The JIT and exe lanes run at
most 10 percent behind clang on `bit_pack`, `do_while_effect` and `sieve`, level with it or ahead
on `fib_recursive` and `primes`, and ahead of it on `fixed_mandel`, `matmul` and `switch_goto`;
the AOT lane runs at most 5 percent behind clang on `compound_lit` and `fib_loop`, and level with
it or ahead on `blit`, `do_while_effect`, `fixed_mandel`, `fib_recursive`, `primes` and
`switch_goto`. The JIT and exe lanes run `fib_loop` at 2.3 times native, and that row is the
JIT's code for a loop whose trip count it cannot see, not the program: the JIT tunes for the
host CPU (`bdver2` here), and dasProfile's own das kernel, which passes a literal count, runs at
1.00x under it; the dasProfile method's table sets the two side by side (section 6). `blit` runs at 8.6 and 10.5 times, a byte loop through walking pointers.
The interpreter lane is the loop shape the emitter writes, not the optimizer: with canonical
counting loops as range loops, C's wrapping sum as the plain one and `x = x op y` as `x op= y`
(`converter/ARCHITECTURE_EMITTER_LOOPS.md`), `fib_loop` runs 31.6 times native and `primes`
2.8 times, against 186 and 7.5 with the earlier `while` forms; the `interp-while` lane keeps the
`while` forms of the canonical loops and runs them 56.1 and 3.8 times. Under the dasProfile
method, over dasProfile's own programs, the converted kernels run within 2 percent of its
hand-written das in the interpreter on `fib_loop` (31.5 against 31.6 times native) and
`fib_recursive` (8.76 against 8.60), and `primes` at 4.45 against 2.92: its two loops test `!=`,
which the range rewrite does not take, so they keep the `while` form where the hand-written das
spells `range`. Under the JIT and AOT the converted cells match the hand-written ones but on
`fib_loop` under the JIT (2.28 against 1.00, the literal count) and `primes` under AOT (0.63
against 0.58), and AOT `fib_recursive` runs ahead (1.05 against 1.13). A volatile object's every access is a
`c_volatile_load` or `c_volatile_store`: `setjmp_general` reads its volatile counter four times
per pass and runs 24 percent slower under the interpreter than with the volatile dropped, and
`compound_lit`'s JIT cell is 18 percent slower than the same module with its volatile parameter
dropped (0.00066 against 0.00055 s, the cell before the volatile was kept), one read per run
that bounds the run's loop. The AOT `sieve` and `matmul` cells are ledgered in `ARCHITECTURE_EXCEPTIONS.md`.
Of the kernels only `blit` writes a parameter, so its module is the only one the copy mode
changes (its three parameters copied on entry); the `interp-copy` lane runs it about 10 percent
faster than `interp`, and every other row of the lane times the same module as `interp`, the
two cells apart by the samples' spread alone.

## 4. Exception ledger

In `ARCHITECTURE_EXCEPTIONS.md`, a companion of this document.

## 5. Tracking

A capture records `cpu`, the CPU model of `/proc/cpuinfo` (`$C2DAS_CPU_NAME` when set, which tests
set, logged as a warning), and `box`, the `--box` name else `box_of` the CPU; a provenance line renders `capture_label`
(a capture without `box` shows its CPU's). A number carries its box: the delta and `--check` run
only for captures of one box (`same_box`), else they print `no delta: <label> against <label>` (`no
check:`, a failure). A capture is compared with the one before it. The baseline is the `--baseline
<json>` file when given, else `results_linux.json` as committed at `HEAD`, read through `git show`
before the run overwrites the file; when `HEAD` has no such file there is no delta, and a file that
is not JSON is an error. A delta cell is `(new - old) / old` as a signed percent, kept in hundredths
of a percent so the comparison with the bar is exact. When both captures name the same CPU, old and
new are the two medians; two CPUs under one box (only through `--box` on a CPU `BOXES` does not
name) compare lane/native ratios. A kernel or lane missing from either capture is `n/a`. A cell more
than 10 percent slower adds one `- FLAG <kernel>/<lane> +N.NN%` list item under the table, else the
line `no lane slower than 10%` follows it; a flag leaves the exit code alone, because it is a review
duty, not a gate. A lane under a tenth of native in the ratio table adds one `- SUSPECT` list item:
a lane that far ahead of clang measures a different program than the kernel. The `--report` file
holds the three tables and those list items as one markdown block. `--check` holds a cell to
`--tolerance` or to twice the baseline cell's own spread, whichever is wider: a cell whose samples
spread that far in the committed capture (the interpreter's `fib_loop` under `--loops while` at 29
percent, its bimodal `x = x + y` loop) reproduces anywhere inside the bar. A cell whose spread is
above 20% (`SUSPECT_SPREAD`, ruling 29) is `suspect` with its spread, never bold, with no ratio or
delta: it neither flags nor drifts.

## 6. Methods and reproduction

The default method is this tree's: the program times the kernel's calls with the CRT clock and keeps
the result in the kernel's global. The dasProfile method (`--method dasprofile`) follows
borisbat/dasProfile's `tests/cpp/profile.h` step for step over dasProfile's own kernels in C
(`kernels/dasprofile/`), so the two repositories' tables compare one program by one harness: the
kernel functions carry their `noinline` (dasProfile's `PROFILE_NOINLINE`) and `kernel_run`, the body
of dasProfile's timed lambda, none, every run stores the kernel's result into a `volatile` sink (its
`profile::keep`), the budget is 0.5 s of steady-clock time with the count regrown as `budget /
per-run * 1.2` (at most a hundredfold, at least one more, capped at 1e9), and the line printed is
the default method's. The das side keeps the sink's store and the kernel's `volatile` parameter read
through `c_volatile_store` and `c_volatile_load`, so it runs with the unknown trip count
dasProfile's C++ has; dasProfile's own das kernels pass a literal count, which the JIT unrolls where
it does not unroll the unknown one (`docs/implementation_order.md` P7.0). The das side carries no
`noinline`, since the converter emits no inline control: the volatile accesses keep each run's work
whether the JIT inlines a kernel function or not, as dasProfile's own das kernels, which carry
`[sideeffects]` instead, keep theirs. The method runs the kernels of `kernels/dasprofile/`, which
`SHARED_KERNELS` of `perf_tables.das` maps to dasProfile's test names; `DIFFERENT_PROGRAMS` names
the rest, the first table's versions of the three among them, never compared (`fixed_mandel` is not
dasProfile's `mandelbrot`). `docs/performance.md` sets the method's capture beside dasProfile's own from the
same machine, `dasprofile_linux.json`, one generated table: each hand-written cell over dasProfile's
C++, each converted one over the composed C program.

`scripts/run_perf.sh --from-scratch` rebuilds the crt, removes `work/`, reruns dasProfile
(`dasprofile.sh`), and records both captures and both `docs/performance.md` sections. `scripts/run_perf.sh
--check` reruns both methods into a scratch folder and passes `--check` to each run, so it exits 1
when a cell drifts from its committed capture past 10 percent or twice its committed spread either
way (`--tolerance <percent>` sets the 10) or a cell is missing from either side; against a capture
of another box it is no check (section 5). It reruns this tree's lanes only: the hand-written and
dasProfile C++ columns of the comparison come from `dasprofile_linux.json`, which `--from-scratch`
alone reruns. `.github/workflows/perf.yml` runs it on the capture machine's own runner (label
`c2das-fx`) for every release tag and on request.

## 7. What a capture depends on

A capture's cells change with: a file under `kernels/`; the prologue and epilogue `perf_compose.das`
puts around a kernel; the argv of a timed lane - the native `clang` command (`native_build_command`
and `NATIVE_FLAGS` in `perf_lanes.das`), `run.das`'s `convert` calls, the `interp` and `jit` lanes'
`daslang` argv (`das_lane_command`) and the exe and AOT builds' `build_tier` call (`lane_binary` in
`perf_lanes.das`); the sample count (`samples_for` in `samples.das`, `run.das`'s `--samples`); the pin (`timed`); the lane list
(`LANES` in `perf_tables.das`); and the sample arithmetic - `measure`, `cell_of` and `accept_lane`
in `perf_measure.das`, `samples.das` and `last_line` in `perf_lanes.das`.
