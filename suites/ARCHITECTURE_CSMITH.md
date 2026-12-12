# suites Architecture - csmith

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family.

## 3. The csmith run

csmith writes a random C program free of undefined behaviour that prints a checksum of its
globals, so a seed whose converted run disagrees with a native build is a converter bug by
construction (`docs/very-detailed-plan.md`, V3). A seed's program depends only on the seed, the
csmith commit `VERSIONS.md` pins and what `csmith_program` (`csmith/generate.das`) writes
around csmith's output (the option list below, the `#define UNSAFE_FLOAT` prelude and the
spliced runtime headers), which is why the seed alone is the test id: `expected_pass.txt` lists the seeds known clean and every run reruns them, `--seeds N`
adds N fresh random ones (4 by default, none when `--seed` or `--from` names the seeds; a
`--filter` narrows the fresh ones too), and `--update` writes the ratchet as it was, less the
seeds this run failed, plus those it passed. A seed `--seed` or `--from` names is judged whether
`skip.txt` lists it or not, and a listed one that passes is reported for moving out of the
ledger. A seed the native side discards is in neither file: a different csmith pin or option
list makes a different program of the same number, so changing either re-records the ratchet.

Each seed runs in `work/<seed>/`: csmith writes `<seed>.csmith.c`, and `<seed>.c` is that program
with every `#include "..."` the csmith runtime holds spliced in at every occurrence, the
headers' guards keeping one copy live. The runtime is `static` functions in headers, and the
dumper converts the main file's declarations alone, so the splice makes the program one unit,
which both sides then build. The splice opens with `#define UNSAFE_FLOAT`, which drops the
`fabsf` calls from the runtime's float wrappers; the wrappers are dead under csmith's default
`--no-float`, and `fabsf` has no c_runtime mapping.

The reference is the pinned clang, `default_clang` (`converter/dumper_a.das`: the libclang
archive's `bin/clang` under `PATH_TO_LIBCLANG`, the compiler every other native reference of the
tree runs), at `-O0 -fwrapv -w -funsigned-char`: the dialect's wrapping overflow and unsigned
`char` (`converter/ARCHITECTURE_DUMPER.md`). Before it starts, the run, and each `--one` worker,
refuses with exit 2 a clang whose `--version` does not run or whose first line is not the whole
`clang --version:` line of `VERSIONS.md`, the llvm-project commit included (`native_reference`,
below; a `clang` found on PATH with `PATH_TO_LIBCLANG` unset passes only when it is that build). A dump needs the major version
alone (`pinned_clang_refusal`); a reference whose output judges a converted program needs the
pinned build itself. A night's result file names the reference by that `--version` line. `CC` is not read: a run
with `CC` set says once that it is ignored (`cc_ignored`), so an old replay line naming
`CC=gcc-14` still builds with the pinned clang, and says so. The converter's own
fixtures build their natives with the same clang at its default level and no `-fwrapv`, which
suits a hand-written fixture with no overflow; a csmith program exercises every integer width
and the dialect's wrapping, so the oracle states `-fwrapv` and `-O0` outright (no optimization
folds an expression another way). A native run gets 2 seconds, since the interpreter runs
csmith's code a hundred times slower; a clang refusal or a non-zero native exit ends the seed as `native`, which is no divergence. The
converted module runs under `--tier` (the interpreter unless given; every worker of a run gets
the driver's tier) with both module folders loaded, without the module cache (`ARCHITECTURE.md` section 5) and
300 seconds, and its complete merged output is compared with the native one. The default 16 KB
context stack holds the csmith programs the run converts, so the run writes no sidecar `stack`;
one would go beside the program as `<seed>.c2das`.

A seed ends in one status: `pass`, `convert`, `exit` (the converted run exited non-zero),
`output`, `native`, `crash` (the worker exited on its own without a verdict), `timeout` (a
stage ran past its limit, the stage named: csmith, the native run, the conversion, the converted
run, or the worker the driver killed) or `skip` (listed in `skip.txt`, on the ratchet's run). Every seed that does
not pass is logged with its status and reason. An `output` or `exit` verdict on any seed, fresh
or listed, fails the run: a divergence is what the run exists to find. A `convert` or `crash` on a
fresh seed is a count; on a listed seed, a regression. A timeout is never a regression and never
recorded: a listed seed that times out runs once more, alone, at the end of the run, and when
it times out again the ratchet keeps it as it was.

The options keep csmith inside what the converter takes: `--no-argc` (`main(argc, argv)` is not
lowered, and the argument only turns on a dump of every global) and `--no-packed-struct` (a
`#pragma pack(1)` record is marshal-only, which a sidecar lists by name). The pinned csmith's
defaults already exclude floats (a float program calls `fabsf`), builtins (a `__builtin_*` call
maps through a shim list the punning tier grows), `__int128` (outside the dialect), GNU
attributes (they reach the dialect only through the sidecar) and binary constants (GNU `0b`
literals, a coverage item the P4.5 row ledgers). Bitfields, unions, volatiles, pointers,
structs passed and returned by value, `goto` and the comma operator stay on.

A seed takes from 5 to 60 seconds: clang's JSON dump of a csmith program is about 170 MB, most of
the conversion time. So the driver runs one worker process per seed, `--jobs` at a time
(`csmith_jobs`: a given `--jobs` above 0 wins, 0 is the tier's count and a negative one is
refused with exit 2; the count is 3 under the interpreter and 2 under the JIT and exe tiers, so
that peak per worker x jobs stays under heavy's 4 GB cap: three interpreter workers with the
driver peak near 3.5 GB (section 4), one JIT worker peaks at 1.41 GB on seed 364378958, 2 x 1.41 =
2.82 GB with the driver's margin while 4 x 1.41 = 5.6 GB, and the exe tier's peak is not measured
and takes the JIT's count): `run.das --one <seed>` generates, splices, builds, converts
and judges the seed and writes `<seed>.verdict`, one line of status, signature and reason; the driver reads it when the
worker exits and kills a worker past 900 seconds. A worker that exits 137 with no verdict is a
`crash` whose reason says "killed (out of memory?)", and a converted run that exits 137 says the
same beside its `exit` verdict (`converted_run_reason`): the runner sees exit codes only, and 137 is both a SIGKILL and an
`exit(137)`. A file is the channel because a verdict then
needs no output parsing and survives for a person to read. The worker keeps its own deadline of
750 seconds: each timed child gets the lesser of its own limit and what is left of that budget,
so the worker ends inside the driver's limit and the driver's kill does not land while a timed
child is alive: daScript's timed process capture starts each child in a process group of its own,
and a kill of the worker's group misses it.

`reduce.sh` minimizes a seed that does not pass while every candidate keeps the seed's status
and signature: the converter's first error line with its location dropped and every name in
backticks or quotes blanked, `exit <rc>`, or `output`. A candidate is interesting when the pinned
clang's `-O1 -Wall -Wextra` names none of the warnings that mark undefined behaviour a reduction
introduces (an uninitialized read, a missing return, an implicit declaration, an out-of-bounds
index, an unsequenced modification), its `-fsanitize=address,undefined` build runs clean within
10 seconds, and `run.das --check` gives the seed's verdict. When a `gcc` is on PATH (any version:
it is a filter, not the reference), its `-O1 -Wall -Wextra` names none of those warnings either
and its build at the reference's flags prints what the pinned clang's does; with no gcc,
`reduce.sh` says so once, before anything runs, and skips both; its last line names the filters
that ran. Without gcc the reducer loses gcc's `-Wsequence-point` warnings, which the pinned
clang's `-Wunsequenced` (in `-Wall`) and `-Weverything` do not give: gcc warns on ratchet seeds
73782890, 798831476 and 814555564, each a write repeated inside a call argument of the expression
that writes the same object, which C11 defines (6.5.2.2p10 puts a sequence point before the call,
6.5.16p3 orders the outer store after its right operand's value), and clang's
`-fsanitize=address,undefined` builds of the three run clean with gcc's checksums.
hypothesis: gcc's `-Wsequence-point` also reports an unsequenced modification the pinned clang's
warnings miss; probe: a set of unsequenced-write programs (`y = y++ + 1` and its variants through
array elements, pointers and nested calls) built by both with the reducer's warning flags. The gcc comparison rejects a candidate whose output
hangs on the order of evaluation, which gcc `-O0` takes right to left for a call's arguments; an
unspecified order that no warning names and on which both compilers happen to agree passes
through, and a reduced program is read with that in mind. The reducer is cvise, which is maintained, builds against the pinned LLVM and reduces C
without a configuration; any reducer that takes `--n <jobs> <test> <file>` (creduce does) can be
named instead.

## 4. The nightly run

`run.das --nightly` is the V3 schedule (`docs/very-detailed-plan.md`, clean at N=1000 a night).
It judges `--seeds` fresh seeds (1000 unless given) and nothing else: the ratchet and the skip
ledger are neither read nor written, a seed either list holds is judged like any other, and a
timeout is not retried. The flags it takes are `--seeds`, `--start`, `--jobs`, `--tier` and
`--force`; beside `--update`, `--audit-skips`, `--seed`, `--from`, `--filter`, `--one` or
`--check`, with `--seeds` 0 or below, or with a start that is no decimal of at most nine digits
it exits 2 before any seed.

The seeds come from one sequence per start (`nightly_seeds`): the `daslib/random` generator
seeded with a hash of the start in each lane (`night_generator`), so the same start draws the
same seeds in the same order, a longer night begins with a shorter one's seeds, and consecutive
starts draw unrelated seeds (`random_seed(start)` would make one night's low bits the previous
night's high bits). The start is the UTC date's digits (`20261122`) unless `--start` names one.

Each seed runs through the same worker as the ratchet's run (`--one`, under `--tier`, the
interpreter unless given) and its verdict maps onto the night's (`night_status`,
`nightly_verdict`): `pass`, `differs` (`output` or `exit`), `refused` (`convert`), `timeout`
(the conversion or the converted run past its limit after the native side passed, or a worker
the driver killed), `crash`, `native` (the pinned clang refused the program or its run exited non-zero) and
`native-timeout` (csmith or the native run past its limit: csmith writes programs whose `-O0`
build runs for minutes). The first five are judged seeds; `native` and `native-timeout`
are the reference side's and never count. N is a count of judged seeds: the night draws from the
sequence in rounds, each round the seeds still missing, until N are judged or `draw_cap` (1.5 N)
seeds are drawn, and the result file says so when the cap stops it.

The result file is `work/nightly/<date>-<start>.txt` (`-<tier>` added for a tier but the
interpreter), written through a temporary file and a rename after every seed, so a night cut
short still reports what it judged and a reader never sees half a file. It holds a header
naming the start, the seeds asked, the tier, the reference compiler, the csmith commit and
options, the c2das-re and daScript commits (`+dirty` when a tracked file differs) and the
command that replays the night; the line `judged X of N asked, drew Y, native-timeout Z`; the
draw cap; the wall time; a count per verdict; the seeds of each verdict in draw order; and for
each failure or crash its first reason line and folder, a divergence also its two outputs and
its `reduce.sh` line. Two runs of one night differ in the wall line alone. The run exits 1 when
any seed `differs` or has a `timeout`, else 0.

A night runs once per date and start: a lock file beside the result names the driver's pid, and
a second night of that date and start is refused while that process lives; an existing result
file refuses it too unless `--force` names the rerun.

A seed that differs, timed out or crashed keeps its `work/<seed>/` folder: the spliced program,
the conversion, and for a divergence the native and converted outputs `judge` writes beside the
program (`<seed>.native.out`, `<seed>.das.out`) whenever a converted run does not pass. Every
other seed's folder, a native timeout's included, is removed as soon as its worker ends, since
its program regenerates from its number; a seed's folder is about 9 MB, and a thousand of them
would fill the disk. No reduction runs inside the night: `reduce.sh <seed>` takes a listed
divergence afterwards.

To replay a night, run the header's replay line with `--force` beside the old file, or move the
file away; to replay one seed of it, `run_suite.sh csmith --seed <seed>`. The JIT is not part
of the night: a seed's cost is its conversion, which a second tier repeats (25 s a seed under
the interpreter, 26 s under the JIT, measured on one ratchet seed), so a JIT night is the same
replay line with `--tier jit` and doubles the box time.

The night runs on this box as a queued job; no scheduler is installed. A worker holds a seed's
conversion in memory (clang's dump of a csmith program is about 170 MB), and three workers with
the driver peak near 3.5 GB, so a 4 GB scope runs three, and a night of 1000 seeds takes
about 70 minutes; three is the interpreter's default count (section 3):

    heavy --low --label csmith-nightly --max 4G -- scripts/run_suite.sh csmith --nightly
