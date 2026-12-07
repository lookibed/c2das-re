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
`/root/`, `/mnt/`, a user's `/home/<user>/`, `~root/` or `/tmp/` (`ports_render.das`'s
`LOCAL_ROOTS`), the root at the start of a path (after no path-name byte, after an option's `-`,
or after `file://`, the URL then the path), a name after it, and the root not right after a
`<placeholder>`; a JSON-escaped `\/` reads as `/`. A placeholder is a word of letters, digits, `-`
and `_` in `<>` that names no HTML element (`HTML_ELEMENTS`, a closed set; the placeholders the
texts write are not one): `<td>/root/a` and `<code>/root/a` are paths. A name runs over every byte
a file name holds, a byte past ASCII, `@`, `(`, `,`, `=` and `!` included, and ends at a space or
control byte, a quote or backtick, `<`, `>`, `|`, `[`, `]`, `\`, the `:` of a `PATH` list or a
`file:line`, the `;` of a shell line, and a `)` it opened no `(` for (`/root/(1)/a.c` is one path;
`(see /root/x/a.c)` and `[/root/x](/root/x)` keep their brackets). So `/root/` alone in prose,
`/home/alice` (a user's folder, no file of it), `<root>/root/a`, an option word holding a `/`
(`-I/opt/root/inc`) and a `mkstemp` template, one name after `/tmp/` ending in six `X`, which
upstream sources hold (`/tmp/chibicc-XXXXXX`), are no path. The build machine is WSL on a Windows
host, so a Windows user's folder and a name in it are a path too: a drive letter after no letter,
digit or `_`, `:`, then `Users` (any case) and the user's folder, the separators `\`, a
JSON-escaped `\\` or `/` in any mix, after `file:///` too (`C:\Users\<user>\a.c`,
`d:/users/<user>/a.c`); and a WSL share's distribution and a name in it (`\\wsl$\<distro>\...`,
`\\wsl.localhost\...`). `/mnt/<drive>/Users/...` is under `/mnt/`. Another drive path
(`D:\work\a.c`) is not matched: upstream sources hold drive paths their converted modules keep
(`c:\doomdata\` in Doom's, `"C:\foo"` in a chibicc comment), and no name tells the build machine's
apart. A share of another host (`\\host\share`) is not matched for the same reason, and
`%USERPROFILE%` names no folder. Where a path is data the publish writes, it is closed where it
enters:

- a converted module's `__FILE__` names a file by its path under the program root
  (`converter/ARCHITECTURE_DUMPER_MACROS.md`, the file names `__FILE__` takes);
- a project's sidecar names the project's folder as `<c2das>/tests/manual/<name>`;
- every README and every copied variant file is staged through `stage_rendered`, which writes
  the whole text through `published_paths`: every such path as its base name
  (`/root/libclang/bin/clang -O3 ...` as `clang -O3 ...`, a capture script as its file name), so
  each field a README renders - a recorded command, the compiler's path, a lane's or a cell's
  error, a conversion's refusal, a variant's notes and searches, the frame-rate command - passes
  the rule in one place, and the render functions write the records as they are; the captures on
  disk keep what they recorded. A quoted path that a space and a word holding a `/` follow, the
  word no option (`-I/x` is one), may hold that space (`` `/root/a b/c` ``): no base name is
  sound, so it is kept and the gate refuses it.

Every other file is staged as it is: a converted module, a sidecar, a license, a bench script, a
file an import copies. These are the program's or a tool's text, which no rendering may change,
so the check below refuses one that names such a path (a C string literal holding one, which the
converted module keeps).

A program's publish does not touch the clone while it builds: every file it would write and every
stale file it would remove goes into a `Stage` (`stage_file`, `drop_unlisted`), the program's
files and the top-level README together, the README reading folders staged beside the clone's.
Under `--perf` the capture goes first, as its own stage written as soon as the run ends: it is a
measurement, exempt from the check below as a verbatim record, so it passes it and no refusal of
a file of the program's stage loses it; the program's stage, the README reading that capture from
the clone, is checked and written after it. `write_stage`, the one place that writes or removes a file
of the clone, checks every staged text first and refuses one that still names such a path, each
line logged as `<file>:<line>: <text>`; a refusal writes and removes nothing of its stage, so the
clone stays as the last publish left it but for a capture `--perf` wrote before, and the program's
publish fails and is not committed. Its commit
(`commit_program`) holds the files the stage wrote and removed, the program's captures and the raw
captures: a file lying in the program's folder that no stage checked stays out of it. The files written
outside the clone (the conversion's stamp, a
PureDOOM sync record) pass `write_work` alone. A verbatim record is exempt (`verbatim_record`):
the raw captures the top-level README copies (`RAW_CAPTURES`, at the clone's top only) and a program's
`perf/capture_*.json` are the measurement's record, the paths and commands of the run included,
kept as measured; the READMEs render from them through `published_paths`.

### 3.1 A folder imported {#import}

`--import <name> --from <folder>` puts into the clone a folder that c2das-re's tools make and no
program publish writes (`puredoom-readable/`, `chibicc/`, each built whole by `build_import.das`
from the tools' output and this repository's sources, `ARCHITECTURE_IMPORT.md`), through the same `Stage` and `write_stage`: every
file of `<folder>` is staged at its path under `<name>`, every file the clone tracks in `<name>/`
that `<folder>` no longer holds is staged for removal (an ignored file there, such as a build
folder, stays), and the check above runs over every staged text
before the first write, so a line naming a path of the build machine refuses the whole import
with the file and line named and the clone untouched. An import copies text files only: a file
holding a NUL byte is refused by name, and the import stops before the check and the first
write, so no game data (a WAD, a pak) and no binary build output (an object, a library) enters
the clone through it. A file executable in `<folder>` is made executable in the clone. `<name>`
is one folder at the clone's top, never a program the publisher writes nor a folder of the raw
captures. With `--commit` the commit (`commit_program`, as for a program) holds the files the
import wrote and removed, any `<name>/perf/capture_*.json` and the raw captures the clone holds,
the last two changing it only when an earlier publish left them uncommitted; an import that
changes nothing commits nothing.
The top-level README is not rendered by an import: its program list names every folder at the
clone's top, an imported one as a folder copied by hand before, at the next program's publish.
