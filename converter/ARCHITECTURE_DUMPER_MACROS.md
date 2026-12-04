# converter Architecture - Dumper A's macros

Companion to `ARCHITECTURE.md` in this folder, continuing section 3 of `ARCHITECTURE_DUMPER.md`.

### The frontend flags a unit is read under {#predefined}

Both clang runs of a unit, the libclang pass and the JSON dump, start with `frontend_flags`: the
dialect's triple; `DUMPER_FLAGS` (`-funsigned-char`, `-w`); `-undef`, so that clang predefines no
macro of its own (`__clang__`, `_MSC_VER`; `__GNUC__` is the `linux` table's entry, not clang's); the dialect's predefined-macro table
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
own build from its root names it, run with the main file and the sidecar's include folders and
forced includes spelled from the root as the sidecar spells them (`cd <root> && clang -I. -Iinc
-include f.h src/main.c`), never by the converter's work path; a path the sidecar gives absolute
under the root is read as its spelling from the root, and a path that reaches the root by
another spelling (`../wt/../root/./src/m.c`) as its text past the first of its folders that is
the root (`./src/m.c`). `file_macro_map` gives one entry per path
the converter spells under the root, each mapped to its spelling from the root, read past the
root as spelled before the canonical root, so a symlinked folder, or the root reached through a
link, keeps its own name (`lnk/x.h`): a folder's prefix (`/`-ended) for the main file's folder,
each include folder and each forced include's folder, and a file's name, standing for that file alone, for the main file and each
forced include. The root's folder is `./` (`./top.h` under `-I.`, `./inc/where.h` from a main file
in the root), and the spelling's `.` and `..` components stay (`./inc/x.h`, `inc/../inc/x.h`,
`inc/./x.h`, `src/../include/check.h`). A forced include is named as `-include` finds it from the
working folder: `./f.h` for `f.h`, `././f.h` for `./f.h`, `./src/../f.h` for `src/../f.h`, and a
header it finds beside itself or in a subfolder under that folder name (`./inner.h`,
`././inner.h`, `./cfg/sub/deep.h`). The sidecar finds a forced include as `-include` does
(`converter/sidecar.das`, `include_found_in`): beside the sidecar, the build's working folder,
first, then in each include folder in order, then among the own libc headers; one found in an
include folder is named under that folder's spelling, `inc/cfg.h` for `-include cfg.h -Iinc`
(`./inc/cfg.h` under `-I./inc`), and so is the header beside it (`inc/inner.h`). An absolute entry
under an include folder whose search for its name past the folder reaches it (compare's form, the
`-include` of a project's build written absolute) is named as that folder finds it too; any other
is named by its path from the root (`./inc/cfg.h`). A forced
include given absolute goes to clang with a `.` component before its name (`/r/./f.h`), so its
folder's prefix starts no name the program's text gives absolutely, which stays as written.

Every clang run of the unit gets the map as `-fmacro-prefix-map` with `-fno-file-reproducible`:
under a prefix map clang otherwise drops the `.` components of every name. The flag matches a
prefix and clang tries the longer of two prefixes that start a name first, so `file_macro_flags`
gives a file's name one more prefix per byte a longer name can add to it, each named as a file
beside it is: beside a main file `m.c` in the root, `m.c.h`, `m.cc` and a folder `m.c.inc` are
`./m.c.h`, `./m.cc` and `./m.c.inc/x.h`. No prefix can hold a `=`, which ends the flag's prefix:
the per-byte prefixes do not cover a name that adds a `=` to a mapped file's (`m.c=x.h`), and
Dumper A's name for it is a known difference from the native build's `./m.c=x.h` (fix queue row
115), not the name this section states. Dumper C's preprocessor takes the same entries
(`frontend/ARCHITECTURE_EXPAND.md` section 36), a file's by its whole name, and keeps each `.`
component of the main file's path, of an include name and of the includer's folder as clang does
(`./src/m.c`, `src/./m.c`, `././inc/../inc/dots.h`,
`src/sub/./h3.h` from `src/sub/./h2.h`); it refuses a sidecar's include folders and forced
includes, so their entries reach Dumper A alone.

No prefix stands for the root as a whole: a name the program's own text gives, an absolute
`#include` or `#line` name that starts with no prefix of the map, stays as written, as the
native build prints it. A path outside the root gets no prefix and keeps clang's name; a header
there adds no definition to the program, and its macro expanding `__FILE__` in the program names
the program's file.
