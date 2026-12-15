# frontend Architecture - the type table

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes `c_types.das`, which types the parser's specifiers and declarators and keeps a unit's
C-IR type table (`docs/c-ir-spec.md` sections 2 and 3, `CirTu.types` of `converter/cir.das`), and
the walk of `c_ir.das` that fills the table in Dumper A's order, so that it equals Dumper A's entry
for entry. The expressions the walk types are `ARCHITECTURE_EXPRS.md`'s.

## 24. What Dumper A's table is {#c-types-order}

Dumper A interns a type while it walks clang's JSON dump (`converter/dumper_a.das`,
`converter/ARCHITECTURE_DUMPER.md` section 3): each node's type is read from its spelling, the
desugared one where clang gives it, with every qualifier dropped and every typedef name inside it
resolved to its canonical type. So a table entry is never a typedef's target by name: `typedef`
entries are added by the typedef declarations alone, and an entry's parts are always resolved
types. Reading a spelling interns a type's parts before the type: a pointer's target, an array's
element, a function's result and then each parameter left to right. An entry is keyed by its
structure - an integer by width, sign and spelling, `float` by width, `double` and `long double`
apart, a pointer, an array and a function by the indices of their parts, a typedef by its name -
and is interned once, at its first use.

The builder states a type once, in its pool (`CTypes.pool`), by the same structural keys over pool
indices, typedef names resolved, and uses it (`c_types_use`): the parts not yet in the table first,
in that order, then the type. A qualified type is a pool entry of its own (`c_qualified`, keyed by
its qualifier bits and its unqualified entry; an array's qualifiers on its element, C11 6.7.3p9),
since a conversion depends on qualifiers (`ARCHITECTURE_EXPRS.md` section 42); its use is its
unqualified type's table entry, as Dumper A drops every qualifier. A function type's parameters
are unqualified. Computing a type adds to the pool
only; the table grows by uses, in the order Dumper A's walk reaches the same declarations:

- the external declarations in order, those of the own libc headers adding nothing (section 28);
- a typedef declaration: its type, then its `typedef` entry, keyed by the name, so a second
  typedef of one name - another block's, of another type - adds its type and shares the entry;
- a variable declaration: its type, then its initializer's expression types
  (`ARCHITECTURE_EXPRS.md` section 44);
- a function declaration: its type, then each parameter's adjusted type, which the function's type
  holds already; a definition then its body;
- a body: its statements depth-first in source order, each expression where it stands
  (`ARCHITECTURE_EXPRS.md` section 44), each declaration in it as at file scope -
  `static` and `extern` locals alike - except that a block declaration of a function whose name a
  declaration before it declared (the unit's, or the own headers') adds nothing, as clang links it
  to that declaration;
- an old-style definition: its type as clang gives it, `R (P...)` with each parameter's type
  promoted (C11 6.5.2.2p6: an integer type narrower than `int` and `_Bool` to `int`, `float` to
  `double`), then each parameter's adjusted type from its declaration in the list, unpromoted, in
  the identifier list's order (the parser refuses a name the list does not declare); an attribute on such a
  declaration that changes a type is refused, as anywhere.

A declaration's specifiers name one type, resolved once before its declarators: a typedef name
one declarator binds does not change the type the next declarator starts from
(`typedef T T2, *T, T3;` makes `T3` the outer `T`).

`(void)` and `()` are one type, `R` with no parameter and not variadic, and so is a parameter
list of one typedef name of `void`. A typedef name keeps the
pool type it names for its scope: a block's bindings end with the block (`for` opens one too).

## 25. Specifiers {#c-types-specifiers}

The builtin type keywords of a specifier list form a set (a second `long` its own bit), which the
parser has already checked to combine (`ARCHITECTURE_PARSER.md` section 17). `int` and `signed`
fold into the set they qualify; each set is one type spelled as clang spells it, every width the
dialect's (`CirTarget`): `char` (unsigned under both dialects, as Dumper
A passes `-funsigned-char`), `signed char`, `unsigned char`, `short`, `unsigned short`, `int`,
`unsigned int`, `long`, `unsigned long`, `long long`, `unsigned long long`, `_Bool` (8 bits,
unsigned), `float`, `double`, `long double` (64 bits under both dialects), `void`. Qualifiers,
storage classes and function specifiers give no type. A typedef name gives the pool type it is
bound to, `typeof` of a type name that type name's type, and `typeof` of an expression its type
with no conversion (`ARCHITECTURE_CONSTS.md` section 73). Under the msvc dialect `size_t`,
which clang declares there before the unit, is `unsigned long long`.

A struct, union or enum specifier gives the type `c_records.das` builds for its tag
(`ARCHITECTURE_RECORDS.md`), keyed by its identity. The builder refuses, with the place of the
construct, `file:line:col: <construct> is not typed yet`:
`_Complex`, `_Atomic` (the qualifier and `_Atomic ( type-name )`), `_Alignas`, an attribute naming `mode` on a tag (others as section 129 of
`ARCHITECTURE_SUBSET.md` types them), `vector_size` or `ext_vector_type` in either spelling (in the specifiers, on a pointer, around a
parenthesised declarator, after a declarator, a parameter, an old-style parameter's declaration
or an own header's typedef), `_Atomic` on a pointer or in an array parameter's brackets, and a
typedef name it has no type for - one clang predeclares (`__builtin_ms_va_list`, `__NSConstantString`;
`__builtin_va_list` is the opaque `va_list`, `ARCHITECTURE_SUBSET.md` section 124) or an own
header's typedef it does not type, whose own refusal follows the message.

## 26. Declarators {#c-types-declarators}

A declarator is read inside-out over its tree (`ARCHITECTURE_PARSER.md` section 17): a pointer points at what
is built so far, an array holds it, a function returns it with its parameters' types; a returned function or
array is clang's error at the list's `(` (`returns_value`, `'T' (aka '...')` through a typedef name). A
parameter's type is adjusted (C11 6.7.6.3p7-8) as clang's are: an array, one of unknown size, a function at
its declarator's end, or such a typedef with no declarator of its own, are pointers to the element and function.

An array's size is an integer constant expression (C11 6.6) from 0 to 2^31 - 1, folded by the one
evaluator `CTypes.fold` (`c_fold_node`, section 41). A constant below 0 is clang's error, a parameter's
array's too: "'<name>' declared as an array with a negative size" at the size, "array size is negative"
for an abstract one (`size_not_negative`); one past 2^31 - 1 is refused. A variable size (out of scope)
and `[*]` under a declarator are refused, but where no variable-length array may stand clang folds the
size as GNU does (`const` integer objects, commas: `folds_consts`) through pointers and variable-length
arrays only, never a function or a constant-size array (`size_holder`), or gives its error, a negative
fold's too, at the site `CTypes.size_site` names (file scope, typedef, block `extern`/`static`, member,
static initializer), worded for the site and the declarator's end (`size_site_error`); a parameter list
clears the site; a floating size has its own error (`size_not_integer`). A type name in the size
(`in_array_size`), a loop-hint count and a specifier's `typeof` type name (`variable_sizes`) take one as
`C_VARIABLE_COUNT` (section 109), the last the site's error at the first declarator's name. An array
with no size is count -1 unless its initializer (section 27) or, a tentative definition, the unit's end sizes it.

## 27. Initializers and expression types {#c-types-arrays}

An unsized array that has an initializer takes its count from it: a run of string literals gives
its bytes as the C-IR's string node holds them (`c_string_bytes`, one decoder for both: escapes as
clang decodes them, a universal character name its UTF-8 bytes, a raw literal's bytes as written, a
`u8` one as a plain one), the NUL included - and so does one braced alone for a character array; an initializer list gives one past the last
position it fills at its top (`ARCHITECTURE_INITS.md` section 68), a position past 2^31 - 2
refused. An array of unknown size that a typedef names (`typedef char A[]; A a = "hello";`) is
sized by the initializer the same way. A wide string literal (`L`, `u`, `U`), refused at its
concatenation's first literal as clang places it, and any other initializer of an unsized array are refused.

A file-scope declaration with no initializer and no `extern` is a tentative definition (C11
6.9.2): clang completes the last such definition of an array of unknown size to one element at the
unit's end, and Dumper A reads that type at the declaration. So the builder gives the declaration
`T[1]` when no later declaration of the name defines it, and keeps the size unknown when a later one
does (with a size, an initializer, or tentatively); a later `extern` declaration with no size changes
nothing, and one with a size is refused (the completion it makes waits for the Aggregates phase).

## 28. The own libc headers {#c-types-library}

Dumper A dumps no declaration outside the program (its file policy), so the own headers' types
enter the table only where the unit uses them. Each declaration's token names its file: a
declaration in a file whose name starts with the folder the builder is opened with
(`c_types_open`'s `library_dir`), or, given a program root (`c_ir_open`'s `program_dir`), in a file
whose full path lies outside it, adds no type and no declaration; a C file outside the root is the
error Dumper A gives, its definitions would stay external. Its typedef names are bound to
their pool types, or, for one the builder refuses, to the refusal, which a use in the unit reports;
its function names count as declared for the block rule of section 24.

## 60. Redeclarations {#c-types-redeclarations}

clang gives a redeclaration of a name the composite of its type and the earlier one's (C11 6.2.7p4),
and Dumper A reads that type. The builder keeps, per name declared at file scope or with `extern`
(a function declaration in a block included), the pool type its last declaration has and whether
it had a prototype, and gives a redeclaration (a definition included):

- of a function with no prototype (`int f();`), after one with a prototype: the earlier type;
- of a function with a prototype, or an old-style definition (`int f(a) int a; {...}`), after one
  with none: its own type, as Dumper A takes the definition's;
- of an array of unknown size, after one with a size: the earlier type; of an array with a size,
  after one of unknown size: its own;
- of the same type: that type.

A function the own headers declared and the unit declares again is held to the header's type the
same way, computed when the unit's declaration is met. Any other pair of different types - two
prototypes with different parameters, arrays of different sizes, a composite inside a pointer or a
parameter - is refused at the redeclaration, as its composite waits for the Aggregates phase's
machinery.

A unit's file-scope declaration of a C library function that clang knows as a builtin, with a type
clang does not merge (`int strlen(char *);`, c-testsuite 00025), makes Dumper A intern the
library's type (`unsigned long (char *)`) before the declaration's own (its
`note_library_redeclaration`). The builder holds no table of clang's library builtins, so it
interns the declaration's type alone, and `compare/types` reports such a unit as differing.

## 119. Attributes {#c-types-attributes}

The parser keeps each `__attribute__((...))` whole (`ARCHITECTURE_PARSER.md` section 17), so the
attribute's name, its argument tokens and its place are the node's tokens; the builder reads them
through one walk, `c_each_attribute`, which yields every name token at the attribute list's own
parenthesis depth, in source order. A name is judged in its `__x__` spelling as its plain one.

Each declaration's attributes are judged by the kind of declaration they land on (`CAttrSite`): a
function's declaration or definition, a variable of static storage duration, a block's automatic
variable, a typedef (a union's typedef is a union), a union's tag, a member, a parameter, and
every other place - a struct or enum tag, an enumerator. The attributes of the specifiers, after
the declarator, on its pointers and around its parentheses are the declaration's, as clang
attaches them; a record's own list is its tag's, judged when the record is built.

`c_attribute_verdict` is the one table. An attribute whose effect the converted program would not
have is refused at the sites clang attaches it at, which are the places Dumper A refuses it:
`constructor`, `destructor`, `ifunc` and `naked` on a function, `alias` and `weakref` on a function
or a variable of static storage, `weakref` on a parameter (a weak reference to clang, an alias to
Dumper A), `cleanup` on an automatic variable, `transparent_union` on a union, and `weak` on a
function or a variable of static storage the unit never defines (no function body and no object
definition at file scope, `defined_names`, collected before the first declaration is built): its
value there is null, the converted program's a missing symbol. `alias` and `weakref` act only
through the name, so a declaration converts (`reference_converts`) when it is no definition, its
argument one plain string literal, a `weakref`'s name of internal linkage, an `alias` on a `static`
or `extern` object or a function prototype whose target, followed through the `alias` names
(`alias_targets`), ends at a name the unit defines that no `alias` or `weakref` declares; every
other form is one clang or its code generation rejects. Such a name is refused, at its first `alias`
or `weakref`, once the unit is built, when any reference of the unit's C-IR names it
(`references_unread`), run or not: no condition is folded and no code taken for dead, so a reference
in an uncalled function, an unread initializer or an arm a constant skips refuses it too. An `alias`
declaring `main` with external linkage is refused the same way, at the earliest `alias` of its
chain, the C runtime calling the name. References are resolved by scope: a block's own declaration
of the name (a parameter, an automatic object, a block `static`, an enumerator) shadows it; a
member, a label, a tag, a redeclaration, and an `alias` naming another `alias` are no reference. A
`sizeof`, `_Alignof` or `typeof` operand of no variably modified type is folded away and names
nothing; a variably modified one is refused by the builder first. A file-scope redeclaration clang
accepts (a tentative object or `extern` one after it, a prototype before or after) converts with it;
one clang rejects (`redefinition_error`) is clang's error at the later name: on a name an
initializer, a body, an `alias` or a `weakref` defined, or an initializer or a body after an `alias`
or `weakref`, `redefinition of '<name>'`; an `alias` after a tentative definition, `alias definition
of '<name>' after tentative definition`. The refusal stands at the attribute's name, `the attribute
'<name>', which acts outside the C-IR, is not typed yet`, as the source spells it. At any other site
clang warns and attaches nothing: dropped, as Dumper A drops it.

`packed`, `aligned`, `ms_struct`, `mode`, `vector_size` and `ext_vector_type` are read by the layout
readers (`ARCHITECTURE_RECORDS.md` section 64) and the type refusal (section 25). The C-IR holds no
object's alignment: an object its `aligned` (its own largest, or its typedef's) places past what das
places it at (`object_alignment_refusal`, `converter/ARCHITECTURE_OBJECT_ALIGNMENT.md`) is refused
when it has external linkage or a reference takes its address (`raised_alignment`, `first_reference`) - under `&`,
as the base of a member or element whose address is taken, an array's decay - at its name, a parameter's at its own attribute; a `typeof` names its operand's typedef as clang's type of it writes it (`typeof_type`, `c_written_alignment`); a compound literal is refused at its `(` where `&` or an array's decay lets its address escape (`placed_compound_literal`, `c_literal_escapes`). A `section` the target's C runtime calls at startup or
exit (`c_startup_section_name`: `.init_array`, `.fini_array`, `.preinit_array`, `.ctors`, `.dtors`,
`.init`, `.fini`, alone or `.`-suffixed, on linux; `.CRT$X` ones on msvc) on a function or a
static-storage variable is refused at its name; Dumper A drops it. A `#pragma clang section` places
as clang does: a function definition takes the `text` in force at its name; an object, per kind, the
one in force at the first tentative or real definition naming one up to the real definition (never
an `extern` declaration's or a later tentative's), its kind the definition's: `bss` zero, `data`
other, `rodata` or `relro` for a `const` one by its relocation; an explicit `section` or a thread's
own object keeps its own; refused at the name the section came with. A file-scope static no `used`
marks, emitted only once named, waits for a reference (`references_unread`). A file-scope name's
declarations merge: `used`, `aligned`, `constructor`, `destructor` on any before the definition are
the name's, the latest `section` the emitted one; clang drops with a warning one a declaration after
the definition adds (`c_attribute_after_definition`), the builder too, but for `alias`, `weakref`
and `ifunc` errors. Every other attribute is dropped: Dumper A's drop list (`ARCHITECTURE_DUMPER.md`
in `converter/`), and those changing nothing for a run at -O0 that Dumper A refuses: `annotate`,
`enum_extensibility`, `flag_enum`, `format_arg` (metadata), `gcc_struct` (the Linux layout),
`no_sanitize`, `noescape`, `returns_twice` (hints), `tls_model` (an access sequence), `overloadable`
on a lone definition (mangling), `unavailable` on a function never called (a diagnostic). A library
declaration is not judged: Dumper A leaves it out.

Four refusals are judged outside the table, at Dumper A's places. `overloadable` on a name declared
again with another type: at its first `overloadable` (`overloadable_at`), clang taking the two as
overloads. `aligned` on a variable an `__alignof__` or `_Alignof` reads by name or through another
expression (`alignof_read`, `alignof_expression`): at its name. A type-changing attribute but `mode`
(`c_type_attribute`, `ARCHITECTURE_SUBSET.md` section 129): where Dumper A refuses the type's spelling - in the specifiers, after or
around a declarator at the declaration's name, in a parameter's at its function's name, in a
member's at the record's tag (its keyword for none); on or after a pointer, or after an array or
function declarator, clang's rejection at the attribute. A packed or aligned enum: at its tag's name
(its keyword for none), where Dumper A refuses its width.

## 120. Attribute errors {#c-types-attribute-errors}

clang applies a type-changing attribute while it builds the declaration's type, before any
declaration attribute, so `c_type_attribute_error` asks for its error before the refusal of
section 119. A `vector_size` whose declarator declares the specifiers' type itself (a name,
parenthesised or not) is judged in clang's order: one argument, else its error at the name; a
name in the argument no declaration binds, the undeclared identifier there; an element type of no
integer or real floating type (`_Bool`, `void`, an enum, a struct or union, or a typedef of one),
`invalid vector element type`; then the argument, which the parser keeps as `aligned`'s and the
builder folds the same way: no integer constant, too large (2^60 bytes or more in its own
signedness, or more than 2^32 - 1 elements), zero, or no multiple of the element's size (linux's
`long double` 16 bytes, `c_clang_size`), each at the name; a negative one at the argument, a binary
operator's own token for a binary one. One on a pointer, an array or a function, or inside a
declarator's parentheses, keeps the refusal at the attribute or the name. A `mode` with no
argument, more than one with no name past the first, a literal one, or a machine mode clang does not know (`mode_error`: clang's two-letter
modes, `byte`, `word`, `pointer`, `unwind_word`, a `V<n>` prefix with `n` a power of two, each also
as `__x__`) on a variable, a typedef, a parameter or a member is clang's error at the attribute's
name, before the refusal. On a function's own declaration a `mode` is clang's subject error at the
attribute, `'mode' attribute only applies to variables, enums, typedefs, and non-static data
members`; on a tag that error comes first too, and the refusal stands.

A unit clang rejects for an attribute has no C-IR, so the judge first asks `c_attribute_error` for
clang's error on each attribute of the declaration, in source order; the first one stands
(`c_clang_error`) before any refusal of section 119. The checks run in clang's order. clang's parser
reads every attribute of the declaration before its semantic checks run, so an argument the parser
wants a string literal (`ATTR_STRING_ARGS`, clang's generated table; `c_attribute_parse_error`) is
the first error, at that argument, wherever its attribute stands. Then per attribute in source order
(`c_attribute_error`) the declaration kind, at the name: `fallthrough` on any declaration, `weak` on
an automatic variable or a name of internal linkage (its own `static`, or a `static` before it),
`weakref` in a block, `no_sanitize` on an automatic variable or a typedef, `section` on an automatic
variable, `tls_model` on anything but a `_Thread_local` variable. Then the argument count, at the
name: `aligned` takes at most one, `annotate` at least one, `section` and `tls_model` exactly one.
Then a `cleanup` on a block's automatic object (`cleanup_error`): an argument other than one name is
no function, at the argument; so is a name of no function; a function of other than one parameter
(one with no prototype has none), or one whose parameter a pointer to the object does not assign to
(the same type, qualifiers aside, or `void`), is clang's error there, the two types printed as clang
prints them; a name no declaration binds is clang's parser's error at any declaration
(`cleanup_unbound`). Then a value: `aligned`'s argument is the expression clang's parser reads there
(`attribute_values`, kept by the parser), folded by the builder's integer constant evaluator. A name
no declaration binds yet, the declared name itself among them, is clang's undeclared identifier at
that name; an argument that folds to no integer (a string, a variable, a floating value, a comma, a
pointer) is clang's `requires integer constant` at the argument; a value whose bits make no power of
two, or past 2^32 compared in its own signedness, is clang's error at the name. Then a `tls_model`
other than clang's four models (at the argument), and on a prototyped function, or a variable of
static storage pointing to one, a `nonnull` index of 0 or past the parameters of a non-variadic
function, a `format` string index of 0 or past the parameters, or a non-zero first-argument index of
a variadic function other than one past them (at the name). A member's and a parameter's lists are
judged the same way, as the member and the parameter are built. A null statement's `fallthrough`
outside every switch is clang's error at its name; one after a label is the label's attribute,
clang's declaration error at its name. Once a function body is built, a `fallthrough` statement
whose next statement in clang's flow graph is no `case` or `default` label is clang's error at the
statement (`fallthrough_precedes_label`): the next statement of its block, passing the ones the
graph keeps nothing of (a null statement, a typedef, a tag or prototype declaration, a static
assertion, an empty block, a block entered at a label), and past a block's, a branch's, a label's or
a switch's end the statement after it; the end of a loop's body, of a statement expression or of the
function is no label. The graph's reachability plays no part in the verdict: an unreachable
annotation is judged the same way. A use of a function or an object a declaration before it marks
`unavailable` (`note_unavailable`) is clang's error at the use, `'<name>' is unavailable`, the
attribute's string after `: `, except inside a function marked so; the use's declaration decides, so
a block's automatic or `static` object, a parameter or an enumerator shadows a file-scope name, a
block object's own mark lasting for its function. Each kind and argument shape is clang's, probed
against a neighbour clang accepts; the indexes of `nonnull` and `format` are read as single
literals.
