# frontend Architecture - the macro fields

Companion to `ARCHITECTURE.md` in this folder: the C-IR's macro fields (`docs/c-ir-spec.md`
sections 6.2 and 6.3), sections 136 to 140. `c_macros.das` writes them from the
expansion record (`ARCHITECTURE_EXPAND.md` sections 34, 55 to 57), which knows every expansion
exactly; Dumper A finds them by matching spellings (`converter/ARCHITECTURE_DUMPER_MACROS.md#fn-macros`).
Which expansion folds stays the emitter's reading of the marks
(`converter/ARCHITECTURE_EMITTER_MACROS.md`). `compare/types/`'s `--macros` holds the fields to
Dumper A's (`compare/types/ARCHITECTURE.md#macro-fields`).

## 136. Runs {#c-macros-runs}

A node's stretch is its tokens from `tok` to `last` (`ARCHITECTURE_PARSER.md` section 15), `last`
where clang's range ends the node: a binary operator's right operand's, a member's name, a call's
`)`; a statement before its `;` (an expression statement, a `return`, a `goto`), but an empty
statement at it, a `do` at its `)`, an `if`, `while`, `switch` or `for` where the statement under
it ends, every `if` of an `else if` chain where its last branch does. The parser sets it as it
makes the node, the token before the cursor unless the node ends elsewhere; a declaration's nodes
carry no meaningful one.

`c_macros_open` reads the record once the unit's tokens are parsed: for each token, every call
whose expansion holds it (`pp_each_holder`), and for each such call the C-IR may mark, the runs of
consecutive tokens it holds - one run per expansion, two when an argument the body uses twice
writes the call (`SQ(SQ(x))`). A call the C-IR may mark is a function-like macro the C-IR marks
(`pp_macro_markable`) or an object-like macro (`macro`, section 139), defined in a file of the
program and written in one (the outermost call's
name; `c_in_program`: under the program root, not under the own headers' folder), outside a
directive's line; a function-like call whose outermost call is an object-like macro's is none, as
Dumper A follows no expansion below an outermost object-like one (`#define NINE SQ(3)`). A
function-like call of a name the unit's end leaves undefined (`#undef F` after `F(10)`, no
`#define F` after it) is none, nor is any call of an outermost call where such a call is written
outside every body (`G(F(1))`), as libclang refers such an expansion to no definition and Dumper A
finds none; a call of it a body writes leaves the call around it marked. The runs are kept by their stretch and per call. The calls of one stretch are
listed outermost first, as Dumper A lists them: a call before the calls nested in it (through
`parent` or `arg_of`), and of two calls nested in one call, a call its body writes before a call
its argument writes, else the one read first. A unit read with no macro expansion (a preprocessed
text) has no runs and no marks.

## 137. A node's marks {#c-macros-nodes}

`c_expr` marks each expression node it builds, after the expressions under it; a callee's name,
an initializer list and a character array's string, which other paths build, take the same marks
(`c_macros_leaf`). A node takes, in `fn_macro`, every function-like call one of whose runs is its
stretch exactly, outermost first, each with a site id of its own run and the text of each
argument as the call writes it (`pp_call_arg_text`); a node the builder collapses through its
parentheses lists the parentheses' first, as Dumper A does. In `macro_args` it takes each
argument it is a topmost copy of: every token of it a copy of that argument (`pp_is_copy_of`),
the expression around it not, the tokens either side of it no copy of that argument (Dumper A
matches a copy from the argument's first token to its last, so `g(c)` of the argument `g(c);` is
none), and a run of that call holding it, whose site the copy names; the
copies of one node are listed by their calls, outermost first. A node takes one expansion of a
macro, the outermost, and no copy of another call of that macro, as Dumper A offers a node it took
for a macro to no other call of it (`converter/macro_sites.das`, `nested_site`): `ID(ID(v))` marks
the outer `ID` alone, `ID(ID2(v))` both. A statement takes the function-like
calls its stretch is whole for - a `do`, an `if`, a block - and an expression statement's marks are
its expression's. A `case`, `default` or label, whose node ends with the statement under it, takes
its whole calls on its marker statement (`case n: return v` of `CASE_RET(n, v)`): the table numbers
them there and then drops them from the marker, as Dumper A numbers the site of a marker node it
writes no use on, so the copies under the statement keep their marks.

## 138. The table {#c-macros-table}

`c_macros_close` walks the finished unit in the order of its text - a declaration's initializer,
then its body, a statement before its expressions - and numbers what the nodes kept: each macro an
expansion uses enters `macros` at its first use, with its name, parameters, file and line, the
one-line text `pp_macro_text` gives and the uses `pp_macro_uses` counts once the unit is read, -1
where the count meets a call of a function-like macro defined outside the program's files, as
Dumper A's `occurrences` gives up there: in the body outside a called parameter's group, or
through a macro the body calls with the parameter in that argument (`meets_system_call`); each
site takes the next number at its first use, and a copy whose site no node kept is dropped. A node
the builder built and dropped (a folded constant, a `sizeof` operand, an array's size) leaves no
mark, so its macro enters no table.

## 139. Object-like names {#c-macros-names}

`macro` names a node by Dumper A's two rules (`converter/ARCHITECTURE_DUMPER.md#macro-names`), so
the field is Dumper A's wherever Dumper A writes it. By the expansion it stands in, decided before
the expressions under it: both ends of the node in the expansion of one outermost call of an
object-like macro of the program, the first token no argument's copy, not made by `#` or `##`
(clang reads such a token as an argument's expansion) and spelled in a program file, no
expression around it named by that call, and the expression around it starting and ending outside
that expansion - or the macro's body one operand, a token of name, number and character bytes, a
parenthesized group, or a name and a group after it. So each item of `{ LIST }` with
`#define LIST 1, 2` is named `LIST`, and `SUM * 3` with `#define SUM 1 + 2` names nothing.
Otherwise by its spelling: a node one of whose runs is an object-like call's whose first and last
token are the first and last token of that macro's body, outermost first (`POS_A` inside
`#define POS_B (POS_A + 1)`).

## 140. Folded nodes {#c-macros-folds}

A static's initializer item clang's code generation writes folded (`c_fold_constants`) is replaced
by its literal after the marks are written; the literal takes the replaced node's `macro`,
`fn_macro` and `macro_args`, as Dumper A marks the node it folds (`static_fold` before the node's
marks), so `static int v = L;` with `#define L (1 << 40)` keeps `macro L` on the folded `0`.

## 141. A nested call needs its encloser's node {#c-macros-encloser}

Dumper A reaches a nested call only from the node of the call enclosing it: a call a body writes
is matched once the call whose body wrote it took a node, a call written in the arguments, at any
depth, once the outermost call did (`converter/macro_sites.das`, `take_site` and `outermost_site`).
Dumper C decides a node's marks below before above, so `c_macros_close` prunes: walking the nodes
outer first, it keeps a use only when its encloser - the record's `parent`, else `outer` for a call
with `arg_of` - is a call a node kept, an encloser on the same node listed first. In
`#define S3(x) ADD1(x) + ADD1(0)`, `S3(i) * 3` splits the body, `S3` has no node and its two
`ADD1` calls take none; a call written in the argument of a statement macro with no node
(`TW(Q(2))`, two blocks) takes none either.

## 142. A nested call with no argument spelled {#c-macros-called-parameter}

Dumper A takes no site for a nested call that uses an argument when none of the arguments it uses
has both ends spelled (`converter/macro_sites.das`, `nested_site`): such a call tells no candidate
node apart. `c_macros_open` gives such a call no kind before the runs are read, so it has no run,
no mark and no copy, and no call below it is kept (section 141). An argument's end is not spelled
when the argument is empty, when its first token is a parameter of the body that wrote it followed
by `(` or a call of a macro defined outside the program's files, or when its last token is the `)`
of a group such a name opens; a parameter alone is followed into the enclosing call's argument.
In `#define APPLY3(f, x) (ADD1(f(x)) + ADD1(f(0)))` neither `ADD1` is marked; `ADD1((f)(x))`
starts with `(` and ends with the `)` of `(x)` after `)`, so it keeps its marks. An argument read
from the pooled text counts as spelled. The same holds for the ends of a call's own body, outermost or
nested (`body_ends_known`): `CALL(g, 2)` of `#define CALL(f, x) f(x)`, a body starting with `va_arg`
of the system's `<stdarg.h>`, takes no mark; `(f(x))` keeps them. A copy is marked only of an argument whose
ends are both spelled (`copies_of`), and an argument written in the source whose last token is the `)`
of a call of a macro defined outside the program's files has no spelled end: `WRAP(1 + INT32_C(3))`
keeps its own mark but no copy, and `ADD1(x)` in its body takes none.
Dumper A cannot read the `#define` of a variadic macro or of one whose body holds `#` or `##`
(`converter/macro_sites.das`, `parse_def`): it reads that name as a plain word, at which no node is
spelled. An end at such a name (`define_unread`, `names_unread`), or at the `)` of its call, is not
spelled: `XSTR(3)` of `#define XSTR(x) STR(x)`, `XCAT(foo, 3)` of `#define XCAT(a, b) CAT(a, b)`
and `ID(STR(abc))` take no mark. An argument written in the source that starts or ends with a call of
another program macro has the ends that call's body has, as `spelled_end` follows it
(`ID(XCAT(foo, 3))` takes none); `P(STR(abc))` of `#define P(x) (x)` keeps its mark but no copy,
as such a call written in the source makes the leaves unknown (section 143).

## 143. A number in a type {#c-macros-numbers}

Dumper A takes a node for a function-like expansion only when each number token of the expansion
is a literal node under it in clang's tree (`converter/macro_sites.das`, `holds_leaves`), and clang
writes no expression node for a number in a type: a type name (a cast's, `sizeof`'s, `_Alignof`'s,
a compound literal's), a `typeof` and an array declarator's size. `whole_of` reads the parse tree
`p.ast`, which keeps every operand before folding as clang's tree does, and gives no use to a node
with a number under one of these (`number_hidden`): `sizeof(typeof(e)[2])`, `(int[2]) { 7, 8 }`. A
call nested in it then has no encloser (section 141). Dumper A passes every candidate when it knows
no leaves of the expansion, and so does `whole_of` (`leaves_unknown`): the call or one nested in it
is of a body that calls a parameter or of a function-like macro defined outside the program's
files, or a call written in the source inside it of a function-like macro whose `#define` Dumper A
cannot read (section 142, `unread_written_in`). Dumper A's further such case, a call written in the
arguments whose `#define` it has not read yet, depends on the order it reads definitions in and is
not followed (section 144). A name or a literal `#` or `##` made is spelled in clang's scratch
space, which the expansion's leaves never hold, so a node with one under it takes no use
(`made_leaf`): `MID(a, b)` of `#define MID(a, b) (1 + CAT(a, b))`.

## 144. Calls whose arguments or body Dumper A cannot read {#c-macros-object-argument}

Dumper A counts every node of a candidate spelled from an argument's first token to its last a copy
of that argument (`converter/macro_sites.das`, `copy_order` in `fits_call`). An argument that is one
object-like expansion whole is spelled in that macro's `#define`, so when the body expands the same
macro again its node is spelled as the argument too, the copies outnumber the body's uses and no node
fits: `ADDK(K)` and `KADD(K)` of `#define ADDK(x) ((x) + K)` and `#define KADD(x) (K + (x))` take no
mark, whatever Dumper A has read before. `whole_of` gives such a call no use
(`argument_expanded_again`): a token of the call's run outside every argument's copies spelled
where the argument's first token is; a copy of another argument is that argument's node, which
Dumper A does not look into (`ADD(K, ID(K))` keeps its marks). `ADD1(K)` keeps its marks; whether Dumper A marks it depends on
the order it reads `#define`s in, which is not followed: it reads one when a walk first needs it, and
the leaves of a call (`span_leaves`) take nothing from an object-like macro its text names that is not
read yet, so no node fits, while a function-like one not read yet makes the leaves unknown, so any
node fits (`PICK(x > 300, U8(NEG), I16(NEG))` is unmarked after `U8` and `I16` were read and `NEG`
was not, and marked otherwise).
Dumper A also takes no site for a call two of whose arguments are spelled from one place to one
place (`converter/macro_sites.das`, `take_site`): `ADD(ADD(i, 1), ADD(1, ADD(i, i)))`, both
arguments spelled by `ADD`'s body, and `ADD(K, K)`; `whole_of` gives it no use
(`arguments_spelled_alike`, on the first copy of each argument), and no call in it is kept
(section 141).
Dumper A reads a macro named in a body only when the unit has one `#define` of that name
(`converter/macro_sites.das`, `macro_of`, keyed by the place of the `#define`), so a call whose
body, or a body it calls, names a macro defined at two places in the unit takes no node (a
header with no guard included twice reads each `#define` twice at one place: one definition);
`whole_of` gives it no use (`names_redefined`) unless its leaves are unknown (section 143).
