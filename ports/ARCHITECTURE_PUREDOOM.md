# ports Architecture: PureDOOM

Read `ARCHITECTURE.md` (this folder) first. This companion holds how the publisher writes the
`puredoom/` directory of the ports repository from the `doom/` harness (`doom/ARCHITECTURE.md`).

## 1. File charters

- `puredoom.das` - the texts of PureDOOM's directory: the tiers and demos a publish holds to the
  reference logs (`SYNC_TIERS`, `SYNC_DEMOS`), a run's verdict (`sync_verdict`), the record of the
  verdicts (`sync_record`, `read_sync`), the conversion's verdict (`program_converted`), a patch's note (`patch_note`) and the README
  (`puredoom_readme_text`). It runs and reads nothing.
- `tests/test_puredoom.das` - those functions over fixed harness output, patch text and README
  inputs.
- `vendor_runtime.das` - the runtime a folder of converted code runs on without a c2das-re
  checkout (the ports repository's `puredoom-readable/`, section 3): `c_runtime/` and
  dasCRuntime's descriptor, `.das_package` (its wasm build, `dasCRuntime/ARCHITECTURE.md` section 8),
  `CMakeLists.txt` and `src/`, with the repository's `LICENSE`, copied
  as git tracks them into `<into>/`, with the commit in `<into>/c2das-re.commit`
  (`runtime_files`, `vendor_runtime`, `vendor_main`). A file git does not track is not copied.
  The copy builds `crt` with cmake against any built daScript, since dasCRuntime's
  `CMakeLists.txt` takes `DASLANG_ROOT`; it holds no built module, so the folder builds its own
  against the daslang that runs it (a module and its daslang share one ABI). The script refuses
  before the first write: a root git tracks no `converter/main.das` under (not the root of a
  c2das-re checkout), a fixed file or a source folder git tracks nothing of, a tracked file gone
  from the working tree, a subfolder or a file of another extension tracked under
  `c_runtime/c_runtime/` or `dasCRuntime/src/`, and a runtime source under `<into>` the copy
  would not write, whose removal is left to the folder's owner. `tests/test_vendor_runtime.das`
  covers it.
- `puredoom-readable/` - the sources of the ports repository's `puredoom-readable/` that no tool
  writes, each copied by `build_import.das` (`ARCHITECTURE_IMPORT.md`) into the folder it builds:
  `README.md.src` and `TASKS.md.src` (the "add a feature" tasks with their expected checks), copied
  without the `.src`, since a folder of code holds no `.md` but its rule documents; `fetch_wad.sh`
  (downloads the pinned freedoom release and checks its sha256), `gitignore` (copied as
  `.gitignore`, so this repository's git reads no rule of it), `check.sh` (the demo-sync check; it
  names no path of the build machine, finding daslang by `DASLANG`, `DASLANG_ROOT` or `PATH`) and
  `ugly/c2das-re.commit`, the commit `ugly/doom/` was converted at.
- `puredoom-readable/ugly/compile.patch`, `puredoom-readable/ugly/file-names.patch` - the two
  patches to the converter of the commit `ugly/c2das-re.commit` names, by which `ugly/doom/` is
  produced (section 3.2); `ugly/regen.sh`, that production; `ugly/doom.sha256`, the sha256 of every
  file it produces. None of the four is copied into the built folder.

## 2. The publish

`publish.das` publishes PureDOOM last, after Lua and the compare projects, under the name
`puredoom`. Unless `--no-convert`, it runs the harness from the repository root: `doom/fetch.sh`
(the pinned commit, the patches, freedoom), then per variant (`ARCHITECTURE_VARIANTS.md`), each
run taking `--variant <its file> --layout <its layout>`: `doom/run.das --convert` (the layout into
`doom/work/variants/<v>/<layout>/`; its log's `program (<layout>): N files` line is the verdict,
since its exit code also fails on the units alone, `program_converted`), then `doom/run.das --run
--tier <tier> --demo <N>` for each demo 1 to 3 under `interp`, `jit`, `exe` and `aot`. Each run's verdict is its summary line without the seconds (`N tics in
sync`, or `fails: ` and the desync or the exit), so an unchanged tree writes an unchanged README;
the verdicts go to `doom/work/variants/<v>/publish_sync.txt`, and the conversion's stamp to
`doom/work/publish.generation`, which `--no-convert` requires as it does for Lua. A demo out of sync
is a cell of the README's table, not a failed publish.

The directory holds:

- per variant `<v>/`: `doom/`, the variant's tree as its `program.modules.txt` lists it, with its
  `program.layout.txt` (the C-IR, the native build and the run folders stay out); `doom.c2das`, the
  sidecar it converted under (`published_sidecar`); `variant.json`.
- `patches/`, every `doom/patches/*.patch`; `LICENSE`, the fetched commit's `LICENSE` (GPL-2).
- `README.md`: the variants section (`ARCHITECTURE_VARIANTS.md` section 3), the pin, each patch with
  its note (its first line and its `- ` items), the generating commit, how `doom/fetch.sh` gets
  freedoom2.wad and how a run links it, the run commands under each tier, a sync table per variant
  and the frame rate.

No WAD is published: the harness's runs read the wad from `doom/fetch/wads/`, and only the files
above are copied. The frame-rate section renders `doom/results_linux.json` (`doom/fps.das`'s
`render_fps`) under the commit the capture names, with the output-changed note when the converter
changed between that commit and the published one; the publish times nothing. The variants table
falls back, for `readable`, to that capture (the default conversion's) and, for `fast`, to
`doom/work/variants/fast/results_linux.json`, `doom/run.das --fps --variant`'s capture, when the
search left one there: per tier the geometric mean over the demos of the native frame rate over
the tier's (`slowdown`).

## 3. puredoom-readable

No program publish writes the ports repository's `puredoom-readable/`. The folder is the output
of one command, `build_import.das --folder puredoom-readable --to <dir> --ugly <dir>`
(`ARCHITECTURE_IMPORT.md` lists each file and its source), put into the clone by the publisher's
`--import puredoom-readable --from <dir>` (`ARCHITECTURE_RUN.md` section 3.1), which checks every
file of it for a path of the build machine. Its parts:

- `processed/doom/`: the converter of the command's commit through `doom/run.das --convert
  --layout source` under `doom/doom.c2das`, into `doom/work/source/`, the files its
  `program.modules.txt` lists and `program.layout.txt`; `processed/c2das-re.commit` names that
  commit. A `__FILE__` there is the unit's path under the program root
  (`converter/ARCHITECTURE_DUMPER_MACROS.md`), so the converted text names no path of the build
  machine.
- `runtime/`: `vendor_runtime.das` into `<dir>/runtime`, the files section 1 names and
  `c2das-re.commit`.
- `ugly/doom/`: the files of the `--ugly` folder, which must be exactly the files
  `puredoom-readable/ugly/doom.sha256` lists, each with its listed sha256; the command refuses any
  other folder before its first tool runs. The files are the old converter's output (section 3.2):
  the command converts nothing with it.
- `ref/`, the native reference logs `doom/ref/`; `patches/`, every `doom/patches/*.patch` (the
  patches `processed/doom/` was converted with; `ugly/doom/` was converted with the first four as
  its commit held them); `LICENSE`, the fetched PureDOOM's (GPL-2); `doom.c2das`, `doom/doom.c2das`;
  the files of `puredoom-readable/` section 1 names.

### 3.1 The runtime names no path of the build machine {#vendor-no-local-paths}

`vendor_runtime` reads every file it would copy and refuses, before the first write, when one
names a path of the build machine: `local_path_lines` of `ports_render.das`, the rule the
publisher's stage applies (`ARCHITECTURE_RUN.md` section 3), each line in the error as
`<file>:<line>: <text>`. The runtime's files are sources and build files, none of them a verbatim
record, so none is exempt.

### 3.2 How ugly/doom/ is produced

`puredoom-readable/ugly/regen.sh <work> <out>` produces the files of `ugly/doom/` into `<out>` and
holds them to `ugly/doom.sha256` (`build_import.das --verify-ugly`). It is rerun only when the
recipe or a pin of it changes - the commit, a patch, the PureDOOM pin - and the list is then
replaced by what it produced; a build of the import folder takes the files from its `--ugly`
folder and checks them against the list, never running the old converter. The recipe: the
converter of the commit `ugly/c2das-re.commit` names, c25fca7, with the two
patches of `puredoom-readable/ugly/` applied (`git apply`, at the tree's root):

- `compile.patch` makes that converter compile on the daScript of `VERSIONS.md`, and changes no
  output: `reserved_das_names` (`converter/emit.das`) pushes `clone_string(info.name)` for each
  function and global of the `crt` module, whose names that daScript hands the block as temporary
  strings.
- `file-names.patch` adds one argument to Dumper A's JSON dump (`converter/dumper_a.das`,
  `dump_tu`): `-fmacro-prefix-map=<program dir>/=`, so a `__FILE__` is the unit's name under the
  program root (`w_wad.c`), the name today's converter gives it
  (`converter/ARCHITECTURE_DUMPER_MACROS.md`).

The run: the commit's tree (`git archive`) in `<work>/tree`, the patches applied; PureDOOM at
that commit's `puredoom:` pin with its four `doom/patches/` applied, read from the git objects of
`doom/fetch/PureDOOM` (the fetch is never written) into the tree's `doom/work/src/`, linked as
`doom/fetch/PureDOOM/src/DOOM`; in the tree, `daslang -load_module <dasCRuntime>
-load_module c_runtime doom/run.das -- --convert --layout source` (it exits 1, the units converted
alone being link-bound; the program's line reports its files). `ugly/doom/` is
`doom/work/source/` without the `*.cir.json` files and `program.modules.txt`. Two checks hold the
patches to their claims:

- with `compile.patch` alone, the text equals the folder that commit wrote, byte for byte, once
  the work folder's path in its 40 `__FILE__` lines is replaced by the old one, the tree's root
  being a path of the old one's length: a string literal's length is part of its array type, and an
  anonymous type is named by its index in the type table (`anon_<n>`);
- with both, the text differs from that folder only in those 40 lines (8 files), each the line
  with the path's prefix gone, and `local_path_lines` finds no line in it.

With both patches no text holds the work folder's path, so the output does not depend on it, nor
on its length: `regen.sh` from a `<work>` of another length writes every file `ugly/doom.sha256`
lists, byte for byte.
