# converter Architecture - Dumper A

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family.

## 3. Dumper A's subset

### The program's files {#file-policy}

A C program is its main file and every file under the program root, subdirectories included: the
sidecar's `program_root`, else the main file's directory. Libc is the own header set alone: both
clang runs get `-nostdinc`, so neither clang's resource directory nor the host's libc is searched,
and `frontend/include/` (repo root) as the one `-isystem` folder, found beside `frontend/c_defines.das`
wherever the converter runs from. That folder stays external wherever it lies (a program root
above it holds it); the sidecar's `include_dirs` hold the user's headers. clang reads `CPATH` and `C_INCLUDE_PATH` under `-nostdinc` too and searches their
folders before the `-isystem` one, where a host libc would replace the own headers with no error, so a dump with either set fails before clang runs, naming the variable. A `<...>` header no searched folder holds fails
the dump with clang's error naming it. A main file that is no file of the program fails the dump naming it and the root, and so does a
top-level declaration of a `.c` file outside the root (a unit that
includes another unit's source through `include_dirs`), since its definitions would stay external
and leave the module empty with no error: a header beside the `.c` (or under a folder of it) declares the program's records,
typedefs, enums, prototypes, objects and static functions, and they convert with the file. Every
other file is external, an own libc header's above all: its records stay out of the C-IR, and a
reference to one of its functions or objects binds by name (`strlen`, `stderr`). Paths compare
canonical (`get_full_file_name`, symbolic links and `..` resolved, memoized per spelling), so
`#include "../dir/x.h"` back into the folder is the program's too. The rule is one test,
`in_program`, applied in both passes: the libclang walk keeps a top-level cursor whose expansion file
passes it, and all under it (a block another file spells in a function), the JSON walk a top-level declaration whose location's file does. The rule draws the
boundary per translation unit, so a program whose headers live outside the folder of its C files
names a wider `program_root`; Lua's sources and headers share one folder. An external record the program reaches a member of, declares a
variable or a record field of, or names under `sizeof` as a type or an operand's (`sizeof *p`)
(`struct tm`, `struct lconv`) is laid out with the program's records: the libclang pass registers its definition from the header, and every external
record it holds by value, an anonymous one nested in it included, and the walk anchors it where it first interns it, so it converts and is
layout-checked under its C tag; one the program reaches only through pointers (`FILE`) stays
opaque.

clang writes a location's `file` and `line` only where they differ from the last location it
wrote, over every location of the dump in print order: a node's `loc` (a macro-produced one as
its `spellingLoc`, then its `expansionLoc`), its `range.begin` and `range.end`, then its
children (`array_filler` before `inner`); the `file` of an `includedFrom` is no part of that
state. Before the walk `complete_locs` replays that order over the whole dump and writes every
omitted `file` and `line` back, so each valid location names its own file and line; a node's
location is its `loc`, else its `range.begin`, the expansion site for a macro-produced one, and
an invalid location (`{}`) takes the last valid one's.

An `offsetof` joins its libclang cursor (the type and the member, which the dump does not carry)
by that key too, and every `offsetof` of one macro expansion shares it: the expansion site, and
stddef.h's `__builtin_offsetof` as the spelling. The dump gives no location of the member, so a
key whose `offsetof`s differ pairs each node with the cursor of its instance (the n-th in tree
order with the n-th in source order, `ARCHITECTURE_DUMPER_TAGS.md`, instances), one in an array
dimension or a designator's index, which the dump keeps only in a type or drops, not counted; in
an initializer list holding a designation both orders are the object's (`ARCHITECTURE_DUMPER_FOLDS.md`,
designated places). A key whose `offsetof`s are alike pairs any node with any cursor.

The dumper walks `TranslationUnitDecl.inner`, skipping `isImplicit` nodes (clang's builtin
typedefs and `_GUID`), every declaration of an external file and a `_Static_assert` at file or
block scope, which clang has checked. Types are interned by a structural key (`int:32:true:int`, `ptr:3`,
`func:0:1,2:false`) in first-use order, which is the spec's order. Type spellings come from
`desugaredQualType` when clang gives one, else `qualType`, with `const`, `volatile`, `restrict`
and `__attribute__` text stripped, a calling convention's too, since das has one: one leading the
spelling (`__attribute__((preserve_none)) R (P)`) and a macro clang spells in its place
(`vectorcall R (P)`, wasm3), known by the `macroName` of a `MacroQualifiedType` over the
convention (`collect_convention_macros`) (a `volatile` the node's own type carries at the top level,
`volatile int`, `int *volatile` or `int (*volatile)(char *)` but not `volatile int *` or
`void (*)(int *volatile)`, marks a `ref`, `member`, `index` or `un deref` node `vol` instead,
`is_volatile_spelling`: the qualifiers after the last `*` of the innermost declarator group, a
parenthesis whose text starts with `*`, before any bounds, clang's `(unnamed at f:l:c)` name of
an anonymous record no group; a function type is never volatile, its qualifier being its return
value's): the C99 scalar names, `_Bool` (also spelled `bool`: once a diagnostic has formatted a type with
`<stdbool.h>`'s macro in scope, clang's dump prints every `_Bool` so), `T *`, `T[N]` (the first
bracket is the outer dimension: `T[2][3]` is two `T[3]`), `T (*)[N]` pointers to arrays, `R (P,
...)` function types (`R *(P)` when the return is a pointer, which clang writes without a
space), `R (*)(P)` pointers to functions, `R (**)(P)` pointers to those and `R (*[N])(P)`
arrays of them, the `(*` read as the pointer only outside every parenthesis (a function whose
parameter is a function pointer, `void (void (*)(int), int)`, is a function type) and a `const`
on the pointer (`R (* const)(P)`, a member read through a const record) dropped, since das
spells none. Any other group (a parenthesis opening with `*`) is read inside out (`applied_declarator`) ahead of the text cuts of a trailing `[N]`: `int (*const)[3]`, `R (*(P1))(P2)`, `int (*(void))[3]`; an anonymous record's spelling ends at the `)` after the `:l:c` of its `(unnamed at f:l:c)`, whatever parentheses the path holds, the declarator after it read the same way (`struct (unnamed at f:l:c) (*)[2]`, a pointer to its rows). clang spells every constant dimension as its count, so a dimension it leaves as an
expression (`int[n]`) is a variable-length array, which fails closed naming it; a local's error
spells the declaration (`int a[n]`). A VLA parameter is no array: clang decays it to a pointer. A builtin typedef in a builtin's prototype (`__size_t`, `__ptrdiff_t`) has no
cursor and is the dialect's pointer-wide integer. Widths follow the selected dialect (`msvc`:
int 32, long 32, long long 64; `linux`: long 64); plain `char` is unsigned in both
(`docs/probe-findings.md` F17), which the dumper enforces with `-funsigned-char`. Both passes
start from the dialect's predefined-macro table in place of clang's own macros
(`ARCHITECTURE_DUMPER_MACROS.md`, the frontend flags a unit is read under). The dump
desugars only the top level of a spelling, so a typedef name inside `P_t *` or `P_t (P_t, int)`
resolves through the canonical spelling libclang gives the typedef; a name two declarations give
two types (`typedef T *T` in a block) is, in a declaration, the one in scope where the walk stands;
a node type naming a declaration whose resolved spelling holds such a name is that declaration's
canonical spelling, and an expression's type holding it (`T [2]` of an outer object) or a `typeof` is
libclang's type of the node by its scope (the keys of the declarations and statements enclosing it, its function's first), first token, spelling and ordinal there (one `.def` included under two meanings of `T`):
the type every node there has, else the ordinal's where the two walks count the site alike (the JSON numbering a node once, as a range designator lists it twice and an overridden initializer not at all), else refused for a name; an initializer list is its object's type, the declaration's or the enclosing list's element or field, since clang's semantic form holds lists a designator past a row's braces makes that libclang's walk never meets. Records come from a libclang pass
over the same file under the same flags (an error the pass reports fails the dump with its text, since a missing header leaves records and typedefs out), run before the JSON walk: every `struct`
and `union` definition of the program, nested ones included, with clang's size, alignment and
field offsets, keyed by the canonical spelling the JSON desugars to (`struct X`, `struct
thinker_t` for a typedef-named anonymous record, which libclang spells bare and the pass
re-tags) and by its location, which is how a `RecordDecl` of the walk finds its layout. A
record is interned in its own slot before its fields, so a self-referential pointer resolves;
`packed` is set when clang's offsets are not the natural layout das would compute (the law of
`ARCHITECTURE.md` section 2, `bit_units.das`), and a record libclang never saw defined has size
-1. A record with bitfields can be natural with an alignment below clang's (under the `linux`
dialect `struct { unsigned a : 3; int b : 5; short e; }` is a `uint8` unit and `e` at 2, size
4, align 2 against clang's 4, `docs/probe-findings.md` F5), so a record holding one is placed
by that smaller alignment. Every field, an unnamed bitfield included (`"name": ""`), is a C-IR
field; clang's record initializer has no child for an unnamed bitfield, so the dumper maps the
n-th child to the n-th field that is not one. An anonymous member (a struct or union member
with no declarator) is a field named `""` that is no bitfield, of the anonymous record's type:
libclang visits that record but never the implicit field, so the pass adds the field where the
record stands, at the offset `clang_Type_getOffsetOf` gives a name the member makes visible
(through nested anonymous members) less that name's offset inside it; a member that makes no
name visible (`struct { int : 4; }`) fails closed, since libclang offers no other way to its
offset. Both the dump and libclang can scope such a record by its owner (`union
S::(anonymous at f:l:c)`, nested `union N::(anonymous struct)::(anonymous at f:l:c)`), so a
record spelling is keyed with the scope dropped. A typedef is a `typedef` type and a `typedefdecl`
anchor, nothing more. A file-scope `static` gets the TU-qualified name `<stem>__<name>` (a stem
that starts with a digit, as the c-testsuite's do, takes a leading underscore, since `00099__f`
is not a name) and a local `static` is hoisted into `decls` as `<fn>_<name>` with `from_func`
(`<fn>_<name>1` and up past another hoisted static, a file-scope name the dump declares, a libc
header's included, and a parameter or local of the function). A file-scope `static` declared
again without `static` keeps its internal linkage (C11 6.2.2p4). A reference binds by the
declaration id clang resolved it to (`referencedDecl.id`), never by its spelling, so a local
that hides a static, or a later block's local named like an earlier block's static, keeps its
own binding (`docs/probe-findings.md` F47); an id outside the program (a libc function,
`stderr`) binds by its file-scope name. A block-scope `extern` object or function prototype
declares the program-wide entity, never a local: one with a `previousDecl` binds its id to that
declaration's name (one outside the program by its file-scope name), and the first declaration
of its name is dumped as at file scope, the unit-level declaration placed before the function,
which a later definition in the unit completes as any tentative one does. A parameter or local
named like one of its function's block-scope `extern`s or prototypes, wherever in the function
their block lies, takes a free name (`<name>1` and up, past what a hoisted static avoids), since
the reference spells the global's name and das would bind it to the local. Tentative definitions of one object merge into the
declaration carrying the initializer. Tags a block defines again: `ARCHITECTURE_DUMPER_TAGS.md`.

Declarations: `FunctionDecl` with `ParmVarDecl` and a `CompoundStmt` body, `VarDecl`.
Statements: compound, `DeclStmt` (one `decl` per variable), expression statements,
`if`, `while`, `do`, `for` (its five slots, an absent one spelled `{}`), `break`,
`continue`, `return`, the null statement. An expression statement that is a GNU statement
expression `({ ... })` through parentheses, `__extension__` and a cast to `void` is its block; a
statement expression anywhere else, a comma's operand included, fails closed (the own `<assert.h>`
spells `assert` as a conditional expression over `__assert_fail`, so no libc macro holds one). Expressions: integer, character, floating (as a
hex-float through the CRT) and string literals (C escapes decoded, the NUL appended),
`DeclRefExpr`, every pinned cast, the unary, binary, compound-assignment, conditional and
comma operators, calls, subscripts (the pointer operand, or msvc's `va_list` record, the base, `i_first` set when the source writes the index first), `sizeof` and `_Alignof` (clang's `alignof`, with clang's
alignment of the type as its value, the `AlignedAttr` value when a typedef's `aligned` attribute
sets it, its own or one down its chain, which the interned type has lost; an aligned typedef as
an array's element, or one with no value, fails closed; GNU `__alignof__` is in `ARCHITECTURE_DUMPER_TAGS.md`), `MemberExpr` (the field by index into the
record's fields, `arrow` kept; a member named `""` is the anonymous member whose record is the
node's type), `InitListExpr` of a record or an array (clang's semantic form,
one child per field or element, an `ImplicitValueInitExpr` left to the positional zero;
an array with a trailing run of zeros lists its filler first under `array_filler`, then the
elements up to the last one written) or of a union (at most one child, the member it
initializes named under `field`: one item at that member's index, none for `{}`; a member
`field` names `""` is the anonymous member of the child's record type) or of a scalar with one child (`T *p = { NULL }`, `int n = { 3
}`, a record's scalar member braced in its list: the child itself, which clang already converted,
so the braces leave no trace in the C-IR; a scalar's `{}` fails closed), `CompoundLiteralExpr` (the `compound_lit` node over its
list; a scalar's list, `(int){5}`, holds its one value at position 0, none for `(int){}`),
`ConstantExpr` (a file-scope initializer's constant item), `ExprWithCleanups` and
`MaterializeTemporaryExpr` (`f().a`): their child's value, `PredefinedExpr` (`__func__`,
`__PRETTY_FUNCTION__`: its string literal child), GNU `__extension__` (its operand) and
`OffsetOfExpr`, whose components the dump omits: the dumper reads `T, f` from the macro's own text
at its `expansionLoc`, in whichever program file that is (F20); a node's `expansionLoc` is its place.

The libclang pass and the JSON walk meet on one key: the canonical file and byte offset of a
node's expansion location and of its spelling location (`clang_getExpansionLocation`,
`clang_getSpellingLocation`; the JSON `expansionLoc` and `spellingLoc` of a macro-produced node,
its flat `loc` for both otherwise), since every node one macro expansion produces shares the
expansion offset and two files of the program share offsets. The JSON always carries `offset`,
and `complete_locs` gives it the file; a buffer that is no file (`<scratch space>`, a pasted
token's) is the empty file on both sides. Two records one expansion still makes
indistinguishable (one key, or one `(anonymous at f:l:c)` spelling, which is the expansion
location) fail closed when the second is registered; the same record met twice (a block-scoped
record under its statement and its variable's type) is recognized by `clang_hashCursor`. Every record, enum, enumerator reference
and dimensioned declarator the pass records is keyed that way; the location carry (`loc_of`)
serves the C-IR's `loc` alone.

Enums come from the same libclang pass as records: every `enum` definition of the program,
nested and block-scoped ones included, with the enumerator values as C reads them
(`clang_getEnumConstantDeclUnsignedValue` for an unsigned underlying type, which the linux
dialect gives an enum without a negative enumerator; past INT_MAX such a value is possible) and
the width and signedness of the integer type clang chose, keyed by spelling (`enum color`, `enum
mobjtype_t` for a typedef-named anonymous enum, re-tagged the way a record is) and by offset,
which is how an `EnumDecl` of the walk finds its entry and pushes its `enumdef` anchor; a forward
declaration (`enum E;`, no enumerators) adds nothing, and a nested `EnumDecl` or `RecordDecl`
that is not a definition (`struct S { enum K *p; }`) is not registered. An enum whose width is
not the dialect's `int` fails closed; a tag blocks define again is resolved by scope
(`ARCHITECTURE_DUMPER_TAGS.md`, shared tags); an enum the walk never anchored (one
defined inside a `sizeof` or cast operand) fails closed at the end of the dump. The pass also
records, per declarator whose array dimensions the source spells by enum constants, the constant
of each dimension (`clang_getCursorReferenced` on the size expression, a lone `DeclRefExpr` to an
`EnumConstantDecl`; any other expression keeps the bare count), and the `VarDecl` or `FieldDecl`
at that offset gets its `dims`, a constant kept only when its value is the dimension's count,
since two declarators of one macro expansion share an offset. A `DeclRefExpr` to an
`EnumConstantDecl` resolves by its offset too, since C scopes let two enums of one file spell one
constant name: the `enum_ref` carries the enum the constant belongs to, and the node's type is
what clang gave the reference (`int`, or `unsigned int` for an enum with a value past INT_MAX).
An enumerator a macro body spells resolves the same way: each token of the expansion has its own
spelling offset, so `#define BOTH (A + B)` keys `A` and `B` apart. A `SwitchStmt` is a `switch` with its
condition and body; clang nests each case's statement under its `CaseStmt`, and shared labels one
under the other, which the dumper flattens into `case` and `default` marker statements followed
by the statement, wherever in the body they sit (Duff's device keeps its nesting). A case value
is clang's, since the JSON writes a `ConstantExpr` without its value on most labels: the libclang pass
keeps the value of each end Sema folds in its constant context (`clang_Cursor_Evaluate`'s, else the fold of the `__builtin_constant_p` section) by the function, the label's first token and its ordinal among
the labels there in tree order, whatever file spells it (a nested macro, a `.def` included twice); libclang's walk leaves a label in a type a declaration, a cast, a compound literal, a `sizeof` or a `va_arg` spells (a `typeof`'s operand) unnumbered, as the JSON writes only a typedef's, and a site where the two counts still differ fails closed,
so a cast narrows it and a GNU-folded label is clang's value; a GNU case range (`case
1 ... 3`) is a `case` with `hi`, and every value is as the controlling type holds it but a plain label of a signed type under an unsigned controlling type whose width holds the value as that signed value: it keeps its source's value (`case -1:` and `case -2L:` under `unsigned` are -1 and -2, the emitter's `-1u` and `-2u`), the source's type read by libclang, so an `__int128` label needs no C-IR type; an empty one (`lo` above `hi` there) is no marker, its statement stays. A function's labels are read before its body (a `GotoStmt` names its
label by declaration id, and the label may follow the goto): a `LabelStmt` is a `label` marker
followed by its statement, flattened like a case, a `GotoStmt` is a `goto` naming the label, and
an `IndirectGotoStmt` (a computed goto through a label address) is outside the dialect.
A `va_list` is known by its declaration, since
msvc's desugaring to `char *` loses it and a program's own `typedef char *va_list` desugars
alike: a typedef is one when its chain of typedefs reaches clang's implicit `__builtin_va_list`
declaration, which the `va_list` and `__gnuc_va_list` of the own headers do. The JSON walk
follows a node type's `typeAliasDeclId` to the typedef declarations that reach it (collected
in tree order before the walk); the libclang pass follows a typedef's and a record field's
declared type through `clang_getTypeDeclaration`, so a field of a pointer to a `va_list` fails
closed. Under `linux` the spellings `struct __va_list_tag[1]` and `struct __va_list_tag *` are
one too, the decayed parameter having lost its alias. A spelling with no declaration beside it
(a function type's parameters, `va_list *`) is read by its words: a typedef name every typedef
of that name reaching the builtin is a `va_list`, a name some typedefs give a `va_list` and
others another type fails closed, and `struct va_list` is a C record. Such a spelling is the
opaque record `va_list` of `ARCHITECTURE.md` section 2 (`struct __va_list_tag[1]`, a name, and
msvc's builtins' `__builtin_va_list &`), linux's `struct __va_list_tag *` a pointer to it; a
function type naming one among its parameters parses as usual, a pointer to one or an array of
them (`va_list *`, `va_list[2]`) fails closed, and so does a spelling the dumper does not know.
A `VAArgExpr` is the `va_arg` node. A `__builtin_*` reference has no
prototype in the dump (`<builtin fn type>`), so it is a variadic function type read only
through its decay, which clang spells `BuiltinFnToFnPtr` and the dumper as the pinned
`FunctionToPointerDecay` (F23); the emitter resolves the callee by name. A library function the unit redeclares with another integer result (`int strlen(char *)`, C99 6.2.7) keeps the library's result on a call, cast to the declared type as clang converts it, and its value is a static `<name>__fn` wrapper doing the same (`note_library_redeclaration`, `library_value`); any other difference, a block-scope one and a K&R one's value fail closed. Anything else is an
error naming the node kind and its location.

### Attributes and asm {#attributes-and-asm}

The C-IR carries no attribute, so every attribute a program declaration carries, at any depth (a
function's, a local's, a field's, a statement's), is judged against two deliberate lists before
the declaration is dumped (`check_attributes`). The dropped list holds the attributes that change
nothing a das run observes: inlining and optimizer hints (`noinline`, `always_inline`, `hot`,
`cold`, `const`, `pure`, `leaf`, `nothrow`, `malloc`, `alloc_size`), diagnostics (`unused`,
`used`, `format`, `nonnull`, `returns_nonnull`, `warn_unused_result`, `deprecated`, `nodebug`,
`no_instrument_function`, `fallthrough`), a symbol's `visibility` or `section` (a startup or exit table's aside, below), `gnu_inline`
(a definition the unit uses either way), `_Noreturn` and `[[noreturn]]`
(GNU `noreturn` is part of the function type, not an attribute node), `mode` (clang has already
given the declaration the type the mode names, `typedef int DI __attribute__((mode(DI)))` dumping
as `long`; a vector mode leaves a vector type, which fails closed as a type), `weak` on a name the
unit defines (a function with a body, a variable that is not `extern` or has an initializer), and
`may_alias`, since das has no strict-aliasing rule for it to relax. `noclone`, `noipa`,
`optimize`, `externally_visible` and `scalar_storage_order` reach no node: clang ignores them, so the dump cannot tell
a test it changed. The read list holds `aligned` (the typedef pass above, the record layout
check, an object's placement, `ARCHITECTURE_OBJECT_ALIGNMENT.md`) and `packed`, `#pragma pack` and `ms_struct` (clang's record layout, which the layout law
places or the sidecar marshals, `ARCHITECTURE.md` section 2). `musttail` on a `return f(...)` (wasm3's
threaded ops) is accepted apart from both: the call converts as a plain call whose value the
function returns, the same value with no tail call guaranteed, so a chain of such calls takes
stack per call until it returns, where clang's build takes none (a chain deeper than the module's
`options stack` allows ends the run). Any other attribute (`cleanup`,
`constructor`, `destructor`, `transparent_union`, `alias`, `weak` on a name the unit never
defines) fails the conversion naming it; one clang wrote itself (`implicit`) or carried from an
earlier declaration (`inherited`) was judged where it was written or belongs to the library. A `section` naming a table the target's C runtime calls through at startup or exit (on linux `.init_array`, `.fini_array`, `.preinit_array`, `.ctors`, `.dtors`, `.init`, `.fini`, alone or `.`-suffixed; on msvc every `.CRT$X` name, the `XI`, `XC`, `XP`, `XT` tables and the thread ones `XL`, `XD` alike) fails the conversion at the attribute (`check_section`), the call lost in the converted program, where clang places and emits the declaration; another target's table name is an ordinary section and converts. Clang places an object by the last declaration that writes a `section`, a later one without one inheriting it, so an earlier table `section` a later declaration overrides converts. A file-scope static that no declaration marks `used` and the unit never odr-uses is not emitted at -O0 or -O2, so it converts; a block-scope static, an external one and a function placed there are refused alike. A declaration places nothing unless the unit defines the object (a definition, a tentative one included, or a function's body): an `extern` one never defined in the unit, a prototype and a block's `extern` convert. A non-pointer object in a table is refused too, the listed exception: `int x = 0` there runs nothing natively (a zero entry is skipped), and is refused with the table, since a nonzero one would be called. A `#pragma clang section` (`bss`, `data`, `rodata`, `relro`, `text`) naming a table fails at the pragma for each emitted declaration clang gives its implicit attribute that has no `section` of its own; the attribute's location is the pragma's keyword or `_Pragma` operator, whose text the dumper reads for the name, each macro use libclang records on a `#pragma` line replaced by the words its definition expands to (`register_pragma_line_use`: parameters, `#` and `##`, nested macros), clang expanding a macro only where a keyword or `=` stands, never after `=`; clang's text dump alone prints the name (`Implicit ".mb"`), neither the JSON dump nor the declaration's printing; a pragma under `#if 0` or in a comment is none. A `_Pragma` a macro's body spells puts the attribute at the macro's use: the libclang pass keys each such use to the pragma text its definition expands to (`register_pragma_macro`), the exact definition libclang references (a redefinition between uses counted), a `_Pragma("...")` operand destringized, a function-like macro's `_Pragma(#x)` taking the use's argument, and a name in the body of a macro whose latest definition spells a `_Pragma` followed (nested macros, a header's included). Another spelling of the operand (a `_Pragma` built by token pasting, `#x` of an argument that is itself a macro) gives no text: clang's text dump gives the name (`ARCHITECTURE_DUMPER_SECTIONS.md`). The JSON dump's `SectionAttr` carries no name, so the libclang pass prints each declaration with attributes (`clang_getCursorPrettyPrinted`, terse) and keys the name it gives, macros expanded, literals joined and escapes decoded, by the declaration (`register_section`); a pragma's literal is decoded likewise (`literal_value`), so the table test reads the section's own name (`my\\data` is no table, `.init_array.\\x` is one).

A statement that carries attributes (`AttributedStmt`: `__attribute__((fallthrough));`,
`[[fallthrough]];`) is its statement, the attributes judged with the declaration around it.

A `GCCAsmStmt` has neither its template nor its constraints in the dump, so the libclang pass
reads each asm statement as clang parsed it (`clang_Cursor_getGCCAssemblyTemplate`, the operand
counts, `goto`; a template a macro argument gives is the argument's) and keys it like an enum
reference (`register_asm`). An asm with an empty template, no operand and no `goto`, at most a
clobber list (`asm("")`, `asm volatile("" ::: "memory")`), is a compiler barrier and the empty
statement, since it orders nothing a das run observes; any other fails closed naming why: template
text is machine code, an operand a register binding, `asm goto` a jump from machine code. A
file-scope asm fails closed as machine code outside any function.

### `__builtin_constant_p` {#builtin-constant-p}

A `__builtin_constant_p(e)` call is the `int_lit` of clang's answer, so its argument is neither
dumped nor evaluated (`i++` stays unstepped, `f()` uncalled). The answer is the pinned clang's
at -O0, which is its constant evaluator's and not GCC's (a `const int` local, `(1, 2)`, `1 ? 2 :
x`, `0 && x` and `"hi"[0]` are constants; `1 / 0`, `"hi" + 1`, an address and a variable are
not): the libclang pass evaluates every call (`clang_Cursor_Evaluate`) and keys the answer like
an enum reference, a result its value. Where the evaluator gives none, the -O0 build answers
`llvm.is_constant` over the value its code generator emits for the argument, which is 0 (none
is 0) except across a comma operator, whose right operand the generator emits on its own
(`(x, 5)` answers 1), and over a nested call the evaluator cannot fold
(`__builtin_constant_p(__builtin_constant_p(x))` answers 1): both fail closed
(`probes/test_toolchain.das`), `(x, x)` with them, as does a call the pass never saw. A key
two calls share with different answers (one macro expansion spelling both from one token, or
two calls at one spelling and one expansion site) answers each node by its instance, one
in an initializer list holding a designation ordered by its place in the object. A case label is folded in a constant context, where a call the evaluator cannot fold answers 0, or 1 when its argument folds there with a comma's left operand to a number, a null-based address or a string literal's first character, never another address into the string (`EvaluateBuiltinConstantP`): `context_value` computes the label in each node's type above such calls (an integer, a floating value, a null-based or string address, `__builtin_expect`). A floating value converts to an integer type there by `converted_value`, which takes a NaN and, for an unsigned type narrower than 64 bits, a value in (-2, -1], so such an argument answers 1 as clang's evaluator gives it, and refuses a value further outside the type and, for a 64-bit type, one at or past 2^63, at or below -2^63, or below zero for an unsigned one; the C11 6.3.1.4 rule (no NaN, the truncation inside the type) holds only at the condition folds' guard (`defined_conversion`). Where an `offsetof` or another builtin sits above such a call (a parenthesized callee `(__builtin_constant_p)(v)` included), Sema folds the label over the unit's preprocessed text (`refold_case_labels`: `clang -E -dD` under the unit's flags, read as preprocessed input, so its code expands no macro while a pragma's macro argument still reads its definition): there each call has a text of its own that no other expansion, label or declaration reads, so the calls of every such label are overwritten by their answers at once, blanks and line breaks kept, and the overwritten text is parsed again. A label there pairs with the unit's by its function and its index among the function's labels in walk order; a function whose two walks count its labels apart, or a parse with an error, refolds none.

### Macro names {#macro-names}

An expression node an object-like macro of the program expands to whole carries the macro's name in
`macro` (the spec's section 6.2 names the field for a literal; Dumper A writes it on any expression
node): both ends of its range expand from one identifier no `(` follows, spelled in a program file
(`in_program`: a libc header's macro may share a das builtin's name, `INT_MAX`; the emitter skips
a program macro so named, `PI`). The outermost such node is named, a conversion's operand rather
than the conversion. A node whose parent starts or ends in the same expansion is named only when
the macro's body (its `#define` line, in the file of the node's first token or the main file) is
one operand, a token, a parenthesized group or a call: `#define SUM 1 + 2` names nothing in
`SUM * 3`. Inside an expansion (an object-like macro's body or a function-like one's) a node is
named by its spelling (`nested_macro`): both ends expand from one location, the first spelled at
the first token of an object-like `#define`'s body in a program file and the last, at or after
it, ending the body (comments, blanks and line continuations aside), and no operand spells the
same range (`A + A` from two expansions of `#define A 1`). So `POS_A` is named inside `#define
POS_B (POS_A + SIZE_A)`, `TNUMBER` inside `VNUMINT`'s `makevariant(TNUMBER, 0)`, and `POS_A` in
`GETARG_A(i)`'s expansion; a node keeps a name it already took (`#define ALIAS POS_A`: `ALIAS`).
