# converter Architecture - Dumper C behind --dumper c

Companion to `ARCHITECTURE.md` in this folder. It describes `dumper_c.das`, the converter's way to
Dumper C, the clang-free C-IR builder of `frontend/` (`frontend/ARCHITECTURE_TYPES.md`,
`ARCHITECTURE_EXPRS.md`, `ARCHITECTURE_NAMES.md`), and the `--dumper` option that selects it.

## 1. The driver {#dumper-c}

`dumper_c_tu` builds a unit's C-IR with Dumper C: the frontend's preprocessor reads the unit
(`c_parser_open_source`: the dialect's predefined-macro table, its feature table for the `#if`
queries, the own headers' folder searched, the file system through `PpFioProvider`), the parser
reads its tokens, and `c_ir_unit` builds the C-IR, the own headers' folder as the library. Every
place in the C-IR is the builder's own token's (`frontend/ARCHITECTURE_NAMES.md` section 88). No
clang runs for Dumper C. The builder leaves out the declarations of
a file outside the program root (the sidecar's `program_root`, else the main file's folder) as it
leaves out the own headers', and a C file outside it is an error, as Dumper A's file policy has it;
a main file outside the root is refused before it is read.

Dumper C writes the macro fields as Dumper A does (`macro`, `fn_macro`, `macros`;
`ARCHITECTURE_DUMPER_MACROS.md`), so a `--dumper c` module carries the same named constants and
folds the same function-like macro expansions; the C-IR's producer is `c2das-dumper-c 0.1`,
`c2das-dumper-c 0.1 / lr` when `C2DAS_PARSER=lr` read the unit
(`frontend/ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch`).

## 2. The inputs {#inputs}

`dumper_inputs.das` holds what both dumpers take besides the unit and requires neither clang nor
Dumper A: `DumpInputs` (the sidecar's `defines`, `include_dirs`, `include_files`,
`include_found_in`, `program_root`), `predefined_table` (the dialect's table file of
`frontend/predefined/`, which Dumper A passes clang as `-D` flags and Dumper C reads with
`read_predefined`), and the program root's spelling of a path (`from_root`, `root_spelling`,
`main_spelling`, `file_macro_map`), which Dumper A gives clang and Dumper C gives its `__FILE__`.
`dumper_a.das` requires it publicly; `dumper_c.das` requires it in place of `dumper_a.das`.

Dumper C appends the sidecar's `defines` to the table's entries, as Dumper A's `-D` flags follow
the table's; the preprocessor's `#if` evaluator reads its target facts (`pp_eval_target`:
`__CHAR_UNSIGNED__`, `__WCHAR_UNSIGNED__`, `__WCHAR_WIDTH__`, `__INT_WIDTH__`, `_M_X64`, `_M_IX86`,
`_M_ARM64`) from the table's entries alone (`target_entries`), as clang takes them from the target
and a `-D` defines only the macro. It searches the `include_dirs` as the sidecar spells them, as
Dumper A gives them clang (`include_search`: a folder clang spells as the main file's folder or
an earlier include folder, `.` among them, takes that folder's spelling), before the own
headers, which stay the one system folder, as `-I` folders come before `-isystem`; a header's file name is the folder's spelling and the header's,
as clang names it. `program_macro_map` gives `__FILE__` each include folder's spelling from the
root, as clang run from the root prints it, a header named by the longest folder prefix that holds
it, as Dumper A names a file. `include_files` is refused by name: the preprocessor reads no forced
include.

`dumper_c_tu_files` also gives two lists, the preprocessor's (`frontend/ARCHITECTURE_PP.md`
section 7). `files` holds every file whose bytes or existence the unit read, once each, in the
order first touched, each by its full path (the provider's `identity`, the `get_full_file_name`
of the path it opened): the main file first, every header it read beside the file, in an include
folder or among the own headers under `frontend/include/`, nested ones too, every `#embed`
resource, and every file `__has_include`, `__has_include_next`, `__has_embed` or
`#pragma GCC dependency` found, as clang's `-M` lists them; not a header an `#include` in a
skipped `#if` branch names, and not the predefined text. `absent` holds every path a lookup tried
and found nothing at, once each, by full path: a query's absent target, and each earlier
candidate of a file the search found (the includer's folder for a `"..."` name, the include
folders before the one that holds it); clang's `-M` lists none of them, and none is in `files`.
A consumer that keeps a unit's output depends on both: a file of `files` changed or gone, or a
file created at a path of `absent`, changes what the unit reads; `c_import` is such a consumer
(`c_import/ARCHITECTURE.md` section 2). A failed run gives what was
touched up to the failure; a run refused before the preprocessor opens the main file gives
none. `dumper_c_tu` is the same run without the lists.

## 3. In process and the child {#in-process}

`pipeline.das`'s `convert` and `convert_program` take `dumper` (`"a"` by default): `"c"` builds each
unit with Dumper C in place of `dump_tu`, and every step after the dump (the C-IR written, read back
and rewritten, emitted, compile-checked) is the same. The frontend's modules require dasFlex and
dasBison (the LR grammar `frontend/c_ir.das` reads a unit with under `C2DAS_PARSER=lr`), which the
converter's hosts (`main.das`, the tiers, the ports, the web bundle) do not load, so no
module the converter requires requires `frontend/`, and Dumper C reaches the pipeline two ways:
`in_process`, a `DumperCFn` a host that loads both passes (`@@dumper_c_tu`), runs it in the
converter's process with no clang version check and no child; without it, the pipeline runs Dumper
C in a child daslang that loads both, and refuses `--dumper c` by name in a tree that fetched
neither or one (`frontend_modules_missing`, `dumper_c_child`, `dumper_c_module_args`); the child
inherits the environment, so `C2DAS_PARSER` picks its parser
(`frontend/ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch`). `dumper_c_main.das`, the child, is a command line over
`dumper_c_tu`: the sidecar's inputs as `--define`, `--include-dir` and `--include-file` options
(`dumper_c_input_args`), the unit's C-IR text written to `<out_dir>/<stem>.dumper_c.cir.json`, which
the pipeline reads back, or why it failed printed. `main.das`'s `--dumper a|c` sets `dumper`, any
other value a usage error (exit 2), and the suites' runner passes its own `--dumper` on
(`suites/ARCHITECTURE.md`).

Dumper C's closure, `dumper_c.das` and every file it requires through the sibling files and the
dasFlex, dasBison, c_runtime and daslib folders (daslib/fio not read), requires neither `cbind`,
`dumper_a` nor `dasbind`, requires no module under another root, and names no process function of
`import_closure_gate.das`'s `SPAWNERS` and no `extern` annotation in its code;
`import_closure_gate.das` reads it so. A
process started by a means outside those names, or by a native module required by a bare name,
is not what the gate reads.
