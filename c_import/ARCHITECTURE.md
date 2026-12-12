# c_import Architecture

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. The folder
is the C import: a daslang reader macro that converts C files while the das module holding it
compiles and splices the converted das text into that module.

## 1. File charters

- `c_import.das` - the module `c_import`: the reader macro `c_import`, its body's reading, the
  compile and call of the engine, the strip of the emitted text, the checks of the importing
  module and of the program's root options. It requires no module of `converter/`.
- `c_import_engine.das` - the engine: a root program (no `module` line, not shared) that requires
  Dumper C, the link and the emitter of `converter/` and converts; `c_import.das` compiles it at
  macro time and calls its one `[export]` entry.
- `tests/test_c_import.das` - the macro's tests; `tests/import_*.das` the importing modules they
  require, `tests/testsuite_program.das` the program the tiers run, `tests/*.c` the C files the
  modules import.

## 2. The macro {#c-import}

A module writes `%c_import~ <files> [| <defines>] %%` at top level and `require`s `c_import`
with `public` (section 8).
The reader collects the body up to `%%`; its `suffix` reads the body (section 3), checks each file
exists, converts the files (section 4), names every file the preprocessor read or found for them
as a module-cache dependency (`add_module_cache_dependency` over `dumper_c_tu_files`'s `files`: the
named C files, the headers they include, nested and own ones too, a failed run's as far as it read),
and every path it probed and found nothing at too (its `absent`: a false `__has_include` or
`__has_embed` target, each earlier candidate of a found header: the name in the includer's folder,
in each include folder before the one that holds it). The module cache keeps each dependency's size and hash, a missing file's as absent,
and compares them when it loads the module, so a changed or removed file, or a file created at an
absent path, compiles the module again, and an unchanged set is served from the cache without the
macro running. A file created at an absent path whose bytes the run would not change (a header
that shadows another with the same text) recompiles the module all the same. The macro then strips the text (section 5) and returns it as the text spliced at the macro's line. Each failure is a `macro_error` at the macro's
line, its text starting `c_import: `; a failure of Dumper C or the emitter carries the C file's
`file:line:col` the frontend or the emitter gives.

The module holding the macro is the generated module: the C program's types, globals and
functions are its own, and a das definition of the same module uses them. The import splices no
`options` line (section 8 checks the ones the converted C needs). Its C `main` is `c_main`; a
program calls it from its own `main`. That entry runs no `crt::c_set_errno(0)` and no
`c_runtime_init`: a spliced program's entry does not clear `errno`, and its `argc` / `argv` are not
set. A program whose `main` calls `c_runtime_init("<name>")` and then `c_main(c_argc(), c_argv())`
gets them. A failed `assert` prints glibc's message on stderr,
``<name>: <file>:<line>: main: Assertion `<expression>' failed.``, without the `<name>: ` when `c_runtime_init` did not run, and the
program exits with code 3 where the native build aborts (134): the function is named `main` where
clang's message gives its signature (`int main(int, char **)`) and the file is the path the body
named.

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
target: `dumper_c_tu_files` per file, with no sidecar (a default `Sidecar`), no include folder and no
forced include; one file's tree goes to the emitter (`tu_to_das`, the formatter included) as
`convert` sends it, several files are linked first (`link_tus` with `reserved_das_names`) as
`convert_program`'s single layout links them. These steps live in `c_import_engine.das`, a program
of its own: `c_import.das` requires no converter module, so no program that imports C holds a
converter or frontend module in its library, and its AOT context (`-ctx`) carries none of their
globals, enums or functions. The macro compiles the engine (`compile_file` with a fresh
`make_file_access("")`, which sees the process's `-load_module` roots: the user passes the
`dasCRuntime`, `c_runtime`, `fetch/dasFlex` and `fetch/dasBison` roots the converter needs),
simulates it in a context of its own (`threadlock_context`), calls
`c_import_engine_convert` by name (`invoke_in_context`, strings alone crossing: the files and the
definitions one per line in, the text, the error and the opened files out) and copies the strings
out before the context goes. A failed compile or simulate of the engine, a failure inside the engine's run (a panic or a stack
overflow, which `invoke_in_context` raises again in the macro's context, where the macro recovers
it and names the C files), or a call that returns no text and no error is a `macro_error`. The engine compiles once per import: no das handle keeps a compiled program or
its context past the `compile_file` / `simulate` blocks. The frontend's recursive descent needs
more than the default context stack, which daslang sizes from the root program's `options stack`,
so the engine carries the one `converter/main.das` does. Every file of the engine's program is a
module-cache dependency of the importing module, so an edit to a converter or frontend file
converts the import again. No clang, no child process and no file is written: the engine's and
`c_import.das`'s require closures are held to `converter/REVIEW.md`'s import closure rule by
`converter/import_closure_gate.das`, whose `IMPORT_ENTRIES` names both, and which checks that the
engine file `c_import.das` names (`C_IMPORT_ENGINE`) is that entry.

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
the import does not splice (section 8).

## 8. The options a program importing C needs {#root-options}

The emitter writes, for a converted program, `options solid_context` in every module and
`options stack = 8388608` and `options strict_aliasing = false` in its root; daslang reads
`solid_context` per module and the other two from the root program alone. The import splices
none of them and refuses, at compile time, a program that lacks one:

| option | where | checked when | by |
|---|---|---|---|
| `solid_context` | the importing module | the importing module's compile | the reader macro (`prog` is the importing module's own program) |
| `stack = 8388608` (or more) | the program's root | the root's compile | the infer macro `CImportRootOptions` |
| `strict_aliasing = false` | the program's root | the root's compile | the infer macro `CImportRootOptions` |

A pass macro runs only in a program that requires its module directly or through a `public`
chain, so the importing module requires `c_import` with `public` (the reader macro refuses it
otherwise), and the root of any program that requires an importing module sees the infer macro.
It acts only when the program is a root (`isModule` false) and one of its modules defines the
spliced `c2das_layout_check`. It is an infer macro, not a lint macro: a root's
`options lint = false` turns lint macros off, and it raises a sticky error, since inference drops
a plain `macro_error` an infer macro raises. Each refusal is a compile error naming the file and
the exact line to add.
