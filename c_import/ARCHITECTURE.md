# c_import Architecture

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. The folder
is the C import: a daslang reader macro that converts C files while the das module holding it
compiles and splices the converted das text into that module.

## 1. File charters

- `c_import.das` - the module `c_import`: the reader macro `c_import`, its body's reading, the
  in-process conversion, the strip of the emitted text and the check of its requires. No
  conversion step of its own: it calls Dumper C, the link and the emitter of `converter/`.
- `tests/test_c_import.das` - the macro's tests; `tests/import_*.das` the importing modules they
  require, `tests/testsuite_program.das` the program the tiers run, `tests/*.c` the C files the
  modules import.

## 2. The macro {#c-import}

A module writes `%c_import~ <files> [| <defines>] %%` at top level and `require`s `c_import`.
The reader collects the body up to `%%`; its `suffix` reads the body (section 3), checks each file
exists, names each as a module-cache dependency (`add_module_cache_dependency`: a changed C file
compiles the module again, an unchanged one is served from the cache without the macro running),
converts the files (section 4), checks the text's requires (section 6), strips it (section 5) and
returns it as the text spliced at the macro's line. Each failure is a `macro_error` at the macro's
line, its text starting `c_import: `; a failure of Dumper C or the emitter carries the C file's
`file:line:col` the frontend or the emitter gives.

The module holding the macro is the generated module: the C program's types, globals and
functions are its own, and a das definition of the same module uses them. Its `options` are the
module's own lines (the import splices none; `solid_context`, `stack` and `strict_aliasing = false`
are written by hand in the importing module or the program's root). Its C `main` is `c_main`; a
program calls it from its own `main`. That entry runs no `crt::c_set_errno(0)` and no
`c_runtime_init`: a spliced program's entry does not clear `errno`, and its `argc` / `argv` are not
set.

## 3. The body {#body}

Blank-separated file names, each a path from the folder of the module holding the macro; then,
after one `|`, blank-separated definitions, each `NAME` or `NAME=value`, which the preprocessor
starts with after the target's predefined macros (Dumper C's `DumpInputs.defines`). A body with
no file or with a second `|` is refused. A file name holds no blank.

## 4. The conversion {#pipeline}

The converter's own steps in the compiler's process, in the single layout, for the `linux`
target: `dumper_c_tu` per file, with no sidecar (a default `Sidecar`), no include folder and no
forced include; one file's tree goes to the emitter (`tu_to_das`, the formatter included) as
`convert` sends it, several files are linked first (`link_tus` with `reserved_das_names`) as
`convert_program`'s single layout links them. No clang, no child process and no file is written:
`c_import.das`'s require closure is held to `converter/REVIEW.md`'s import closure rule by
`converter/REVIEW.das`, which reads it from `IMPORT_ENTRIES`.

## 5. The strip {#strip}

The emitted text is a module of its own; `c_import_strip` leaves out what belongs to that module
and not to the importing one: every line starting `options ` (the emitter writes them at column 0
before the requires), and the `[export]` line followed by a `def main` line through the next `}` at
column 0 (the wrapper that calls `c_main`, whatever its body). The single layout's text carries
no `module` line, so none is stripped. The banner comment and the `require` lines stay.

## 6. The requires {#requires}

daslang reads a file's `require` lines before its reader macros run, so a `require` that appears
only in spliced text loads nothing by itself: the module it names loads when `c_import.das`
requires it, and the spliced `require` line then resolves. `c_import.das` requires every module the
emitter names in a single-layout module without a sidecar, `public`, and `C_IMPORT_REQUIRES` lists
them (the test holds the list to the `require` lines). `c_import` is not `shared`: a shared module
requires only shared modules, and the c_runtime modules hold per-program state (the atexit list,
the signal handlers, `argv`). A converted text that requires a module outside the list is refused,
naming it.
