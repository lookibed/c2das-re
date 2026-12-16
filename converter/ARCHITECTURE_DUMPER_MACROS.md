# converter Architecture - Dumper A's macros

Companion to `ARCHITECTURE.md` in this folder, continuing section 3 of `ARCHITECTURE_DUMPER.md`.

### The frontend flags a unit is read under {#predefined}

Both clang runs of a unit, the libclang pass and the JSON dump, start with `frontend_flags`: the
dialect's triple; `DUMPER_FLAGS` (`-funsigned-char`, `-w`); `-undef`, so that clang predefines no
macro of its own (`__clang__`, `_MSC_VER`; `__GNUC__` is the `linux` table's entry, not clang's);
under `linux` `-mlong-double-64` (`LINUX_LONG_DOUBLE`), so that `long double` is the C-IR's `double`
(`docs/c-ir-spec.md:65`) in every value clang computes of it - a literal's reading in a `FENV_ROUND`
direction, a fold, an integer constant expression with such an operand (an enumerator, an array
bound, a case label), its size and layout - as in the native build under the same flag (msvc's
`long double` is a `double` already); the `long double` macros of both tables are the same flag's, so a
program holding them against the type's layout agrees with the parse; the dialect's predefined-macro table
(`frontend/ARCHITECTURE.md` section 3) as `-D<entry>` each, in the table's order; then `-nostdinc`
and the own libc headers' folder, canonical, as the one `-isystem` directory (the program's files,
`ARCHITECTURE_DUMPER.md`). The sidecar's `defines` follow, and a later `-D` of a name wins. A table
that is missing or malformed fails the dump naming the file, and a missing header folder naming it.
No define is passed outside the table (the converter's own statement, `__STDC_NO_VLA__=1`, is a table
entry) and the dumper reads no libc's private spelling of a macro: the own `<ctype.h>` declares `isalpha` as the function the crt module binds, and the own
`<assert.h>` spells `assert` as one conditional expression. Clang's dump
writes a table macro's token as spelled in `<built-in>`, as it writes its own (the command line is a
part of that buffer, named only as the `presumedFile`), and libclang gives neither a file, so a
location reads the same under both. `metrics/criteria_defines.das` preprocesses under
the `linux` dialect's flags whatever dialect a unit is converted under (the criteria are measured on `linux` conversions); a native build (`tiers.das`, the harnesses) never gets them and reads the host's libc.

### The layout guard {#layout-guard}

A program can hide a layout attribute behind a test of a name the table does not hold (`#ifdef
__clang__` around `__attribute__((packed))`); under the table it would lose the attribute and
convert with another layout, with no error. So the dumper parses the unit a second time
(`check_layouts`) with clang's own predefined macros back: the same flags without `-undef`. The
table's entries stay, and each has clang's own value (`frontend/ARCHITECTURE.md` section 3) or is
the converter's own statement, `__STDC_NO_VLA__=1`, a fact of the converter and no compiler's
identity: a record a program defines under that name is a record of both passes.

**The set.** Every record the dump lays out and every enum it defines: the records and enums of
the program's files, and each record of an external header the program holds by value, reaches a
member of or sizes, which the libclang pass registers with them (the program's files, section 3).
A definition only the second pass holds is no part of the converted program and is not compared,
and neither is clang's own builtin record (`struct __va_list_tag`), which stands in no file.
The set is records and enums alone: the alignment an `aligned` typedef or an `_Alignas` variable
has outside any record is not compared.

**The key.** `collect_layouts` walks each parse alike and names every definition: a named record or
enum, a typedef-named one included, by its tag spelling (`struct S`, `struct T`), so one
definition in each arm of a conditional is one record; an unnamed record nested in a record by its
owner's key and its ordinal among the owner's unnamed nested record definitions (a named one
beside it has its tag); any other unnamed
definition (the type of a variable, an unnamed enum) by the file and offsets of its definition.
A tag one parse defines more than once (two blocks' `struct s`) is found by place too. A
definition keyed by place that stands in another arm in the second pass has no twin there and is
refused: nothing names it across the arms, and the guard fails closed. So every definition keyed
by place is refused with no layout difference when it is written once in each arm of a
conditional: an unnamed record with no owner (`static struct { ... } v;`), an unnamed enum at file
scope or nested, and a tag a parse defines twice.

**The signature.** A record's size and alignment, and each member in order: a field's name, bit
offset, bitfield width, canonical type spelling (the place of an unnamed record cut out of it) and
that type's size and alignment, and, where the type is an unnamed record or enum (or an array of
one), the key of that definition, so `__typeof__` of one variable is not another's; an anonymous
member's bit offset, by a name it makes visible. An enum's size, alignment and underlying type; where that type alone differs (an enumerator
of one arm made clang pick another), the refusal says so and names no layout attribute. A pointer
to an unnamed record is signed with the record's key as an array of one is; a function type that
names one has no declaration and gets no key. The record's size is implied by the rest and printed for the reader.

A definition whose signature differs fails the dump naming it, its place and both signatures, and
so does one with no twin (an error the second pass met is quoted beside it); a second parse that
gives no translation unit at all fails the dump with that one reason (`second_parse_refusal`), unless
the first pass laid nothing out (a main file clang cannot open, which the dump's clang run names); records are judged
before enums, each in the order the first pass met them. The message names the way out: a sidecar
`defines` entry, which both passes get, selects one arm for both. Under the `msvc` dialect the second parse has clang's own `_MSC_VER` and the table has not, so the
guard compares the converter's arm with the program's MSVC arm: `#pragma pack` and
`__declspec(align)` behind `_MSC_VER` are caught, and a record that exists under `_MSC_VER` alone is
no record of the program. The second parse reads no
preprocessing record and makes no JSON, so the guard is always on: probed over Lua (33 units),
PureDOOM (126) and wasm3 (1), its second parse took under 1% of the dump (0.3 s of 53 s, 0.8 s of 84 s, 0.1 s of 25 s; the first parse is walked once more for its own signatures).

### Function-like macro expansions {#fn-macros}

The dumper marks every expansion of a function-like macro of the program whose node it can name, in
the C-IR fields of `docs/c-ir-spec.md` section 6.3, and decides nothing about folding: the emitter
derives a macro's class from the marks (`macro_sites.das`). Two sources feed it, both from passes
the dump already makes:

- libclang's preprocessing record (`CXTranslationUnit_DetailedPreprocessingRecord` on the layout
  pass): every `#define` of a program file (`register_macro_definition`) and every expansion a
  program file spells, keyed by the canonical file and offset of its name to the definition it
  used (`register_macro_expansion`), the macros an argument of another call spells included. The
  definition is exact under `#if` variants; a name a body calls resolves to the one definition of
  that name the unit processed, and to none when there are two. An external header's function-like
  macro (`offsetof`, `va_start`, `MAX`) is none of the program's: it is never marked, only its name
  is kept, and a call of it in a body is followed no further (the macro's `uses` are -1, an end
  spelled through it unknown). A system header's object-like macro an expansion spells (`NULL`) is
  kept only to find where its tokens are spelled.
- the JSON dump's spellings. Every token of an expansion is spelled either in a `#define` body or
  in the call's text, and a node's range names the spelling of its first and last token. A
  macro's body, its arguments' text and the bodies of the macros it calls give where an
  expansion's first and last token must be spelled (`spelled_end`, through parameters, object-like
  and function-like macros at either end); the node spelled exactly there is the whole expansion,
  and each topmost expression below it spelled exactly as an argument is that argument's copy.

The walk (`find_macro_sites`) takes, for each outermost expansion (a node whose range begins and
ends at one expansion offset libclang recorded), the call's text at that offset, the first node
below it spelled over the body, then the copies and every call the body writes, each a nested
expansion found the same way below its parent's node; the calls the outermost call's arguments write
are nested expansions too. One node is the whole expansion of each macro of a body that is one call
(`#define GET(i) CAST(int, i)`), outermost first. Two expansions side by side can spell one body's
first and last token (`ADD1(x) + ADD1(0)` spells `ADD1`'s `(` to `)`), one body can call a macro
twice (`tonumberns(v1, n1) && tonumberns(v2, n2)`), and two bodies can differ only in a constant
(`checktag((o), LUA_VNUMINT)` and `checktag((o), LUA_VNUMFLT)`), so a candidate, the outermost one
included, is taken only when it holds the expansion's tokens (`fits_call`): its leaves (names and
literals) are the leaves of the full expansion, each spelled where the expansion's token is and as
often (`expansion_leaves`, through parameters, object-like and function-like macros; unknown where
a parameter or a system header's macro is called), and every number of the expansion is among
them; and its topmost argument copies in preorder follow the order the expansion holds the
parameters (`param_seq`), or, where that order is unknown, each copied argument as often as the
macro uses it. An argument with no copy at all (a type, an operator, one the body's precedence
splits) is left out of that comparison, and the backend counts the copies against `uses`. The
outermost expansion is the topmost such node; a nested one claims every such node no expansion of
its macro took, unless every argument its expansion holds has no known spelling (`APPLY3(f, x)` of
`ADD1(f(x)) + ADD1(f(0))`), which tells no candidate apart. A call written once in an argument the
body uses twice (`SQ(SQ(x))`) marks each node it expanded to, and an expansion whose argument is
another expansion of the same body is never its own copy. A macro the walk does not
follow is left unmarked: variadic, `#` or `##` in its body, a site where two arguments are spelled
alike (no copy then tells them apart), and an expansion no node spells whole (`MUL2(i + 1)` of `x * 2`). A parameter the body calls (`op_arith_aux`'s `fop(L, n1, n2)`) expands to what
its argument names: the pass resolves no end through it and counts its own uses and those of an
argument passed to it as unknown, and follows the rest of the body. Each site records the text of
its arguments as the call writes them, since an argument the expansion never uses has no node, and
the canonical file and offset of its outermost call's name (`site_places`), by which `compare/pp/`'s
`--pp5` finds the call of the frontend's expansion record it is.

A node the dump collapses through its parentheses carries its own marks before its inner node's,
so `fn_macro` stays outermost first (`#define OUTP(x) (ADD1(x))`).

The writer puts `macros` after `types`, `fn_macro` after `macro` on an expression and before `loc`
on a statement, `macro_args` after `fn_macro`, each absent when empty; the reader takes them back,
and `"cir": "0.2"` names the version that has them.

### The file names `__FILE__` takes {#file-macro}

`__FILE__`, `__BASE_FILE__` and the file argument of the own `assert` name a file as the program's
own build from its root names it (`cd <root> && clang -I. -Iinc -include f.h src/main.c`), never
by the converter's work path. Dumper A runs every clang pass of a unit (the JSON dump, the
libclang parses, the `-E` runs of the case-label and static-fold refolds) that way: `-working-directory` the root
as the sidecar spells it, the main file, each include folder and each forced include spelled from
the root (`root_spelling`): a path the sidecar gives absolute under the root is read as its
spelling from the root, one that reaches the root by another spelling
(`../wt/../root/./src/m.c`) as its text past the first of its folders that is the root
(`./src/m.c`), a symlinked folder or the root reached through a link by its own name (`lnk`),
and a path outside the root absolute. A forced include an include folder finds (the sidecar's
`include_found_in`, found as `-include` finds it: beside the sidecar first, then in each include
folder in order, then among the own libc headers) is given by its name past that folder, as the
native build's `-include cfg.h -Iinc`. Clang then names every file as the native build does,
with no prefix map: `./top.h` under `-I.`, `./inc/x.h` for `inc/x.h` from a main file in the
root, the `.` and `..` components kept (`src/../include/check.h`, `inc/./x.h`), `./f.h` for
`-include f.h`, `inc/cfg.h` for one found in `inc` and `inc/inner.h` beside it, `./m.c=x.h` beside
a main file `m.c`; a name the program's text gives absolutely, an `#include` or a `#line` name,
stays as written. A main file given through a folder outside its own is named by its spelling
from the root as given, with no normalising: run from `b` with `../a/main.c`, the name is
`b/../a/main.c`, as the native build from the root names the main file given `b/../a/main.c`,
however the root is spelled (`main_spelling`: the main file's text past the canonical root first).
A sidecar's relative entry (`include_dirs`, `include_files`, `program_root`) is spelled from the
root as the sidecar writes it, whatever the spelling of the sidecar's own path: `inc` stays `inc`
for `p.c2das`, `./p.c2das` or `../p.c2das`, and `./inc` stays `./inc`.

`clang_name` reads each name clang gives a file by the name the converter has always read it by,
at the two places names enter the dumper: `complete_locs` for every location of the JSON dump and
`file_name` for every file libclang reports, and so an unnamed type's location in a type spelling
(`clang_spelling`). Clang's name of the main file is read as the main file's path as given; a
name under a folder clang was given (the main file's, each include folder's, each forced
include's) under that folder as the converter spells it, the longest first; any other relative
name under the root as the converter spells it; an absolute name or a buffer's (`<built-in>`) as
clang gives it. So `CirLoc.file`, `MacroDef.file`, the instance keys, the program-folder test,
the per-file sidecar options and every file read past the dump take one text whatever folder
the converter runs in. The text of clang's own that the dumper quotes names files the same way:
a libclang diagnostic is worded from its presumed location as clang's own text places it (a
macro's expansion place; a `#line` name and line as written; a `<command line>` line counted past
the frontend's own `-D` lines; a file's own name as clang run from the converter's folder names
it given the paths the converter was given, `clang_name`'s shown name: a forced include's folder
`./`-prefixed as `-include` names it, `./R/cfg/deep.h` for a header `R/cfg/force.h` includes),
severity, spelling and option; a clang child's diagnostics (`clang_text`) have the file each
diagnostic line and each `In file included from` line starts with named so.

Dumper C's preprocessor gives `__FILE__` and `__BASE_FILE__` the same names
(`frontend/ARCHITECTURE_EXPAND.md` section 36) by `file_macro_map`: the main file's name and its
folder's prefix, each mapped to its spelling from the root, a folder `./` for the root itself; a
bare main file's folder is the working folder (`main.c` from `a` is `a/main.c`, its header `a/h.h`;
`./main.c` from `a` is `a/./main.c`, its header `a/./h.h`).
Only a file's own path takes the map; a name a `#line` or line marker writes is kept as written,
as clang keeps it. It keeps each `.` component of the main file's path, of an include name and of
the includer's folder as clang does (`./src/m.c`, `src/./m.c`, `././inc/../inc/dots.h`,
`src/sub/./h3.h` from `src/sub/./h2.h`); it refuses a sidecar's include folders and forced
includes, so their names reach Dumper A alone.

A header outside the root adds no definition to the program, and its macro expanding `__FILE__`
in the program names the program's file.
