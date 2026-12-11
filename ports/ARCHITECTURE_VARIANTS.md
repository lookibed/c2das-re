# ports Architecture: the variants

Read `ARCHITECTURE.md` (this folder) first. This companion holds the two variants every published
program has and the files that set them: `variants/`, the variant files; `variants.das`, which reads
them and makes the sidecar a variant converts under; `ports_render.das`'s `render_variants`, the
table of both; `tests/test_variants.das`, the committed files
read and the refusals and sidecars over scratch files; `speed_from_record.das`, the speed cells
read from a bench-ab record, and `tests/test_speed_from_record.das` over a fixture record.

## 1. The variant files {#variant-files}

Every program the publisher knows (Lua with luac, each compare project, PureDOOM) has two variants,
`readable` and `fast` (`VARIANT_NAMES` of `variants.das`), each a file
`ports/variants/<program>.<variant>.json`. `readable` is the flag set with the highest criteria
total on the program (`metrics/ARCHITECTURE_CRITERIA.md`); `fast` the flag set with the best time
on the program's own workload, the JIT's when the tiers disagree. Both convert the same program:
a variant sets only knobs, never a fact of the program.

A knob is one of `VARIANT_KNOBS`, the sidecar keys that choose a spelling, a layout or das's checks
for the whole program (`layout`, `fn_macros`, `inline_helpers`, `switch_dispatch`, `checks`,
`past_end`, `param_writes`, `loops`, `first_member`, `solid_context`, `jit_whole_program`,
`strict_aliasing`, `forms_off`). Every other key of `SIDECAR_KEYS` is in `PROGRAM_KEYS` (defines, marshal records,
include folders and the like), which the program's own sidecar holds and no variant changes; a
sidecar key the converter adds is in exactly one of the two lists, which `tests/test_variants.das`
holds.

A variant file is a JSON object:

- `knobs`: an object of knobs, each `{value, reason, numbers}`: the value as the sidecar takes it,
  a one-line reason (required), and the numbers that chose it (`""` before a search).
- `results`: an object, the numbers the variant's search recorded for the tables (section 2).

`read_variant` refuses a file whose name is not `<program>.<variant>.json` with a variant of
`VARIANT_NAMES`, a file that is not a JSON object, a key outside `knobs` and `results`, a knob
outside `VARIANT_KNOBS`, a knob that is not an object, a member outside `value`, `reason` and
`numbers`, a knob without a value or a reason, a reason or numbers that is no string, and `results`
that is not as section 2 states, and a `readable` file whose `checks` is not `safe`: the readable
variant is the one a C bug is debugged in. A knob's value is checked as the converter checks it: by
the sidecar it makes.

## 2. The results of a variant {#variant-results}

`results` holds what the variant's search measured, the numbers the ports tables show for the
variant; `{}` before a search. Each of its members is optional and carries its own provenance,
since the criteria run as a normal job and the timing as an exclusive one, at commits of their own
(`read_results`):

- `criteria`: `total`, the criteria total in percent; `row`, the row of
  `metrics/criteria_linux.json` the conversion is, when the capture holds one; `commit` and `date`,
  the c2das-re commit it was measured at and that commit's date; `command`, what reproduces it.
  `total`, `commit` and `date` are required.
- `speed`: `x_native`, per tier of `SPEED_TIERS` (`interp`, `jit`, `exe`, `aot`) the das time over
  the native build's, above 1 when slower (for PureDOOM the native frame rate over the das one),
  null or absent for a tier not measured or not running; `over`, what the ratio is over (the
  workloads and their mean); `commit`, `date`, `box` (`perf/boxes.das`) and `command`; `quiet`.
  Every member but `x_native`'s tiers is required, and `quiet` is true: a number is quoted only from
  a run under `heavy --exclusive` whose stderr said the machine was quiet.
  A section read from a bench-ab record (section 6) also has `record`, the record's folder name;
  `noise`, the native build's x native against itself in that run (the record's `native-twin` arm);
  and `placement`, per tier a list of the x native of relinks of the same compiled code with only
  the placement of its code changed (Lua's `fast-aot-placed` arms), the build's own variance;
  `native_compiler`, the first `--version` line of the compiler the plan's native-compiler check
  found the native build made by, absent for a record without that check; `native_compiler_before`
  and `native_record_before`, the compiler an earlier record's build log proves built the native
  build the earlier cells divided by, and that record's folder name, present only when it differs.
- `lines`: `das`, the das lines of the converted tree, `luaV_execute`, the lines of Lua's
  interpreter loop (Lua only), and `commit`, the commit converted; `das` and `commit` are required.
  It is the search's record: the tables count the lines of the tree they publish.
- `notes`: one line, such as the tier whose best flag set differs from the variant's.

A ratio, a total or a count is a number above 0. `read_variant` refuses a member outside these, a
section that is no object, a required member missing, a number not above 0 (null only for a tier),
a string member that is no string, and `quiet` other than true.

## 3. The variants table {#variant-tables}

A program's README shows its variants side by side (`render_variants` of `ports_render.das`): a
line per variant's directory saying what it is for (`VARIANT_USES`: `readable` for reading and
changing the code, Boris and the weak-model add-a-feature check; `fast` for running), then one table,
a column per variant: every knob of `VARIANT_KNOBS` (`-` where the file sets none), the criteria
total, the das time over native per tier of `SPEED_TIERS`, the das lines of the tree published for
the variant and, for Lua, of `luaV_execute` there. A number comes from the variant's `results`
when the search recorded its section, a tier the section leaves out `not yet`; where the section
is missing it falls back to a capture the publisher hands with its label (`VariantColumn`), the
number marked `(N)` and the label listed under the table as not from a search of the variant;
without either it is `not yet`. Under the table each recorded section names its commit, date and
command, the speed its box and that the run was exclusive on a quiet machine, and the notes; a speed
section from a record names the record, the native build against itself and, per tier with
`placement`, the x native of the relinks (`speed_source`). A speed measured at another commit than
the one the published tree is converted at (the publish's generation) says the output may have
changed since and names that commit: the renderer compares the two commits, it does not diff trees.
When every column has a speed section and all of them name the same `native_compiler`, the README
carries once the native reference line: that compiler, marked `(pinned)` only when its version is
the LLVM version `VERSIONS.md` pins (`pinned_llvm_version`, handed in by the publisher), checked in
the build log, and the earliest of the columns' run dates; when every column also names the same
`native_compiler_before` and `native_record_before`, the earlier record and its compiler, whose
cells are not comparable (`native_reference_lines`). A column without a speed section or without a
checked compiler, or two columns naming different compilers, give no line: one sentence would speak
for cells it does not hold. Without proof nothing is said about earlier cells.
A variant whose `checks` is `off` carries, under the lines of what each variant is for, what it
gives up (`CHECKS_OFF_WARNING`): no null or bounds checks on any tier, AOT included, so a C bug is
not caught (a null access is a SIGSEGV, an out-of-bounds index reads neighbour memory), and
`readable/` is the variant to debug in.

In Lua's README the das lines are those of the `lua` program's tree and `luaV_execute`'s are its
function there (compare's `function_text`). Its fallbacks: the criteria total of the `readable`
column is the row `lua/lua` of `metrics/criteria_linux.json`, the converter's default flags, and
the `fast` column has none, since no row measures its knobs; the speed of each column is the
directory's latest capture, per tier the geometric mean of the work time over native's
(`geomean_ratio`), its plain lanes for `readable` and its `-fast` lanes for `fast`, labelled with
the capture's time, box and commit.

A compare project's README shows the das lines of each variant's whole conversion (of the files
converted alone when the program refuses) and no `luaV_execute`; its `readable` column falls back
to the row `project/<name>` of the criteria capture and to the project's entry of
`compare/results_linux.json`, per tier the geometric mean over its benches of our time over
native's (`cell_ratio`). PureDOOM's falls back to its frame-rate captures
(`ARCHITECTURE_PUREDOOM.md` section 2).

## 4. The sidecar of a variant {#variant-sidecar}

A variant converts under its program's sidecar with its knobs set (`overlay_knobs`): each knob's key
takes its value, except `layout` over a program whose `layout` is an object (the source-cut layout's
cut), where the value goes into that object's `mode`. `variant_sidecar` writes the result where the
conversion reads it, the program sidecar's relative paths (`include_dirs`, `include_files`,
`program_root`, `layout.profile`) made absolute so it reads the same from there, and reads it back
with the converter's `read_sidecar`, so a value the converter refuses is refused naming the variant
and the key. `published_sidecar` is the same object with the paths as the program's sidecar writes
them: the sidecar a variant's directory in the clone holds.

## 5. The harnesses

Each harness converts under a variant file it is handed, its own program's only:

- `lua/run.das --variant <file>`: `lua/work/variants/<variant>/`, its sidecar `lua.c2das` there
  (`lua/ARCHITECTURE.md` section 1).
- `doom/run.das --variant <file>`: `doom/work/variants/<variant>/`, its sidecar `doom.c2das` and
  `--fps`'s capture there (`doom/ARCHITECTURE.md` section 1).
- `compare/run.das --project <name> --variant <file> --out <capture>`: our side of the project
  (`compare/ARCHITECTURE_PROJECTS.md`); `convert_project`, which the publisher and the criteria
  call, takes the variant as the project's `ours_variant`.

## 6. The speed cells from a bench-ab record {#speed-from-record}

`speed_from_record.das` writes the `results.speed` sections from a sealed record of the box's A/B
timing tool, never by hand: `daslang ports/speed_from_record.das -- --speed-from <record>
[--variants <dir>]`. It is a command of its own, not a flag of `publish.das`: it writes only the
variant files of this repository and nothing of the clone.

The record is a folder `<plan id>-<sha8>` holding `plan.json`, `env.json`, `summary.json` and
`MANIFEST.sha256`, the sha256 of every other file. `read_record` refuses a record without the
manifest (not sealed), with a file the manifest does not list or whose sha256 differs (recomputed
here, so the repository needs no copy of the tool), whose folder, `plan.json` and the summary's
`plan_sha256` name different plans, a ROUGH run, a run whose summary `quiet` line is not `quiet:` or
that has no heavy exclusive log line, and a cell it would publish with an invalid run, unfit at prep
or without a number (so every tier written is the geometric mean over all of the arm's workloads).

An arm `<p>-native` of lane `native` names a program `p` (`RECORD_PROGRAMS` maps the record's
`doom` to `puredoom`); its arms `<p>-<variant>-<tier>` give `x_native[tier]`, the summary's
`geomean_x_ref`; `<p>-<variant>-<tier>-placed<N>` give `placement[tier]`; `<p>-native-twin` gives
`noise`. `over` is said from the plan (the metric, the reference arm, the samples per lane, the
workloads); `commit` is the prep's tree commit, `date` the run's start date, `box` the box of the
prep's CPU (`perf/boxes.das`), `command` the exclusive heavy job with the plan named by the record's
folder only, `record` the folder name, `native_compiler` the text after `native-clang: OK ` in a
build log `prep/build-<p>-native-<i>.log`, the line the plan's native-compiler check prints when the
native binary is the pinned clang's. With `--earlier-record <record>` (sealed, its manifest verified)
the same arm's build logs there give `native_compiler_before` (`proven_compiler`): the proof is a
line that is a clang `--version` first line - starting `clang version <v>` or `Ubuntu clang version
<v>`, alone or after `native-clang: OK ` (a log line's trailing white space, a CRLF log's carriage
return, is not part of it) - and exactly one such line across the arm's logs; written only when its
version differs from `native_compiler`'s and the variant file's replaced section's `record` is the
earlier record's folder name, so the clause speaks only of the cells it replaces.

`speed_from_record` rewrites, in place, only the value of `results.speed` of each variant file the
record has cells for (put first in `results` where the file has none), every other byte kept, so a
second run over the same record changes nothing. It refuses, writing no file, a variant file with a
number for a tier the record has no cell for, and a speed section of a program the record has no
arms for; a variant without a speed section and without arms (quakegeneric) is left as it is. It
prints per file `tier: old -> new`.
