# ports Architecture: the run

Read `ARCHITECTURE.md` (this folder) first. This companion holds how a publish runs its programs.

## 1. A process per program {#apart}

A daslang context keeps every string it allocates until the process exits, and its heaps never
shrink, so the programs of one process add up: a compare project converts in the publisher's own
process (`ARCHITECTURE.md` section 5), and a publish of every program in one process grew past 10
GB of resident memory. A publish without `--program` therefore publishes each program in a process of its own
(`publish_apart`): the publisher runs itself again with its own arguments and `--program <name>
--results <file>` last (`perf/perf_lanes.das`'s `rerun_command`), a program at a time, in the
order `ARCHITECTURE.md` section 1 names them (Lua, the compare projects, PureDOOM). A program the publish skips (a
compare project under `--no-convert` or missing from the Rust checkout, PureDOOM without the
`doom/` harness) starts no process; the publisher logs why (`skip_reason`). The child shares the
publisher's stdout and stderr, so the log reads as one process's.

`--results` marks the child: it publishes the one program, its top-level README and with
`--commit` its commit, then writes its outcome to the file, a line `published` or `failed <why>`
each, and exits; it neither pushes nor writes the failure line of the top-level README. The
publisher reads each child's outcome back (a child that ended without one is a failure naming how
it ended, `process_ended`) and ends the publish as section 5 of `ARCHITECTURE.md` states: the
failures named in the top-level README and committed with `--commit`, then the push with
`--push`. A publish with `--program` runs that program in its own process, the publisher's.

## 2. A process per project variant {#variant-apart}

A compare project that refuses whole converts file by file, and both of its variants converted in
one process add up the same way: quakegeneric's two variants together need more than the 8 GB
scope a publish runs in. Each variant of a compare project therefore converts in a process of its own
(`convert_apart`): the publisher runs itself again with its own arguments and `--program <name>
--convert-variant <variant> --results <file>` last. The child reads the project's cases and the
variant file, converts into the variant's work folder (`compare/work/ports/<name>/<variant>/`,
`convert_project`), writes the conversion to the file as JSON and exits; the publisher reads it
back and publishes from the work folder as before. A child that wrote no conversion fails the
project's publish, naming how the child ended.

## 3. No path of the build machine {#no-local-paths}

A file the publish writes into the clone names no path of the machine that ran it: no text under
`/root/`, `/mnt/` or a user's `/home/<user>/` (`ports_render.das`'s `LOCAL_ROOTS`), the root at
the start of a path, after no path-name byte, and a name after it, so `/root/` alone in prose is
no path. Each source of such a path is closed where it enters:

- a converted module's `__FILE__` names a file by its path under the program root
  (`converter/ARCHITECTURE_DUMPER_MACROS.md`, the file names `__FILE__` takes);
- a README renders a recorded command (a capture's, a lane's, a variant's speed or criteria
  search) and the native compiler's path through `published_paths`, which writes every such path
  as its base name (`/root/libclang/bin/clang -O3 ...` as `clang -O3 ...`, a capture script as its
  file name): the line still names the script and the compiler, whose version the capture records
  beside it; the captures on disk keep what they recorded;
- a variant file is copied as `variant.json` through the same rule.

A program's publish does not touch the clone while it builds: every file it would write and every
stale file it would remove goes into a `Stage` (`stage_file`, `drop_unlisted`), the program's
files, its capture under `--perf` and the top-level README together, the README reading the staged
capture and folders beside the clone's. `write_stage`, the one place that writes or removes a file
of the clone, checks every staged text first and refuses one that still names such a path, each
line logged as `<file>:<line>: <text>`; a refusal writes and removes nothing, so the clone stays as
the last publish left it, and the program's publish fails and is not committed. The files written
outside the clone (the conversion's stamp, a
PureDOOM sync record) pass `write_work` alone. A verbatim record is exempt (`verbatim_record`):
the raw captures the top-level README copies (`RAW_CAPTURES`) and a program's
`perf/capture_*.json` are the measurement's record, the paths and commands of the run included,
kept as measured; the READMEs render from them through `published_paths`.
