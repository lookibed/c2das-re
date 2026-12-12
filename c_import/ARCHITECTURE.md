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
exists, names each as a module-cache dependency (`add_module_cache_dependency`: a changed named C
file compiles the module again, an unchanged one is served from the cache without the macro
running; a header the C file includes is no dependency, since `dumper_c_tu` returns no list of the
files its preprocessor opened, so a cached module keeps the conversion of the header it read
first), converts the files (section 4), strips the text (section 5) and returns it as the text spliced at the macro's line. Each failure is a `macro_error` at the macro's
line, its text starting `c_import: `; a failure of Dumper C or the emitter carries the C file's
`file:line:col` the frontend or the emitter gives.

The module holding the macro is the generated module: the C program's types, globals and
functions are its own, and a das definition of the same module uses them. The import splices no
`options` line. Of the options the emitter writes for a converted module, daslang reads
`solid_context` per module, so the importing module writes it, and `stack` and
`strict_aliasing = false` from the root program alone, so the program's root file writes them
(`options stack = 8388608`, and `options strict_aliasing = false` when the C program has a
`main`); written in the importing module they do nothing. A macro sees the program compiling the
module that holds it (`suffix`'s `prog`), a program of its own for a required module, the root only
when the importing file is the program itself, so the import does not check the root's options,
and a root without `stack` overflows on deep recursion. Its C `main` is `c_main`; a
program calls it from its own `main`. That entry runs no `crt::c_set_errno(0)` and no
`c_runtime_init`: a spliced program's entry does not clear `errno`, and its `argc` / `argv` are not
set.

A module holds one import. Every splice carries the emitter's per-module definitions (the private
`[init]` functions `c2das_dialect` and `c2das_layout_check`, the empty literal's byte), so a second
splice in one module redefines them; the C files of one module go in one body, which links them
as one program. The macro keeps, per module file, the line of its import, and refuses an import at
another line of the same file.

## 3. The body {#body}

Blank-separated file names, each a path from the folder of the module holding the macro (a path
with `..` parts and an absolute path are read as given); then,
after one `|`, blank-separated definitions, each `NAME` or `NAME=value`, which the preprocessor
starts with after the target's predefined macros (Dumper C's `DumpInputs.defines`). A body with
no file or with a second `|` is refused. A file name holds no blank.

## 4. The conversion {#pipeline}

The converter's own steps in the compiler's process, in the single layout, for the `linux`
target: `dumper_c_tu` per file, with no sidecar (a default `Sidecar`), no include folder and no
forced include; one file's tree goes to the emitter (`tu_to_das`, the formatter included) as
`convert` sends it, several files are linked first (`link_tus` with `reserved_das_names`) as
`convert_program`'s single layout links them. The frontend's recursive descent needs more than
the default stack of a macro's context, which daslang sizes from the macro module's own
`options stack` (`Program::makeMacroModule`), so `c_import.das` carries the one
`converter/main.das` does. No clang, no child process and no file is written:
`c_import.das`'s require closure is held to `converter/REVIEW.md`'s import closure rule by
`converter/import_closure_gate.das`, which reads it from `IMPORT_ENTRIES`.

## 5. The strip {#strip}

The emitted text is a module of its own; `c_import_strip` leaves out what belongs to that module
and not to the importing one: every line starting `options ` (the emitter writes them at column 0
before the requires), and the `[export]` line followed by a `def main` line through the next `}` at
column 0 (the wrapper that calls `c_main`, whatever its body). The single layout's text carries
no `module` line, so none is stripped. The banner comment and the `require` lines stay.

## 6. The requires

daslang reads a file's `require` lines before its reader macros run, so a `require` that appears
only in spliced text loads nothing by itself (`required module not found`). `c_import.das`
requires every module the emitter names in a single-layout module without a sidecar (das's
`math` among them, for `<math.h>`), and `C_IMPORT_REQUIRES` lists them; the test holds the list to
the `require` lines and to the emitter's own (`C_RUNTIME_CALLS` and its `requires |> insert`
sites, `c_runtime/c_jit_build` aside, which only a sidecar asks for): once loaded there,
the spliced `require` line resolves to the loaded module and the importing module sees it through
that line. The requires are not `public`: the importing module carries the spliced `require`
lines itself, and a module that requires the importing one does not see the c_runtime names.
`c_import` is not `shared`: a shared module requires only shared modules, and the c_runtime
modules hold per-program state (the atexit list, the signal handlers, `argv`).

## 7. What an importing module carries

The importing module is the file lint reads, the spliced converted text included, and the
converted text keeps the C program's shapes (a single-`return` body, a by-value parameter copied
into a `var`, the `[c_function]` macro's `unsafe` wrap) that the house rules flag. The emitter
writes no lint option for its own modules, so an importing module carries one line,
`options _nolint = "<codes>"`, naming the lint codes its splice raises (daslib's
`lint_config.das` `add_module_rule_overrides` reads it). The module also writes the `options`
the import does not splice (section 2).
