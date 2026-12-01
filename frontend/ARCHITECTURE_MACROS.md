# frontend Architecture - the macro fields

Companion to `ARCHITECTURE.md` in this folder: the C-IR's macro fields (`docs/c-ir-spec.md`
sections 6.2 and 6.3), sections 99 to 102. `c_macros.das` writes them from the expansion record
(`ARCHITECTURE_EXPAND.md` sections 34, 55 to 57), which knows every expansion exactly; Dumper A
finds them by matching spellings (`converter/ARCHITECTURE_DUMPER_MACROS.md#fn-macros`,
`converter/ARCHITECTURE_DUMPER.md#macro-names`), so Dumper C marks every site Dumper A marks and
more. Which expansion folds stays the emitter's reading of the marks
(`converter/ARCHITECTURE_EMITTER_MACROS.md`). `compare/types/`'s `--macros` holds the fields to
Dumper A's (`compare/types/ARCHITECTURE.md#macro-fields`).

## 99. Runs {#c-macros-runs}

A node's stretch is its tokens from `tok` to `last` (`ARCHITECTURE_PARSER.md` section 15), `last`
where clang's range ends the node: a binary operator's right operand's, a member's name, a call's
`)`; a statement before its `;` (an expression statement, a `return`, a `goto`), but an empty
statement at it, a `do` at its `)`, an `if`, `while`, `switch` or `for` where the statement under
it ends, every `if` of an `else if` chain where its last branch does. The parser sets it as it
makes the node, the token before the cursor unless the node ends elsewhere; a declaration's nodes
carry no meaningful one.

`c_macros_open` reads the record once the unit's tokens are parsed: for each token, every call
whose expansion holds it (`pp_each_holder`), and for each such call the C-IR may name, the runs of
consecutive tokens it holds - one run per expansion, two when an argument the body uses twice
writes the call (`SQ(SQ(x))`). A call the C-IR may name is a function-like macro the C-IR marks
(`pp_macro_markable`) or an object-like one, defined in a file of the program and written in one
(the outermost call's name; `c_in_program`: under the program root, not under the own headers'
folder), outside a directive's line. Dumper A finds the function-like expansions below an
outermost function-like call through the function-like calls a body or an argument writes, and
takes one only where its node holds the expansion's leaves, which a builtin of the site
(`__LINE__`, `__FILE__`, `__COUNTER__`, the clock's), spelled in no file, never is; so a
function-like call is not named inside an object-like macro's expansion (`#define NINE SQ(3)`), nor
where its expansion or a call's around it holds such a builtin through its body, a call its body
writes or an argument it uses (`pp_macro_uses`) as written outside the calls the argument writes
or through one that holds it (`SQ(__LINE__)`, `G(SQ(__LINE__))`, `G(L)` with `#define L __LINE__`
do, `FIRST(v, __LINE__)` with `#define FIRST(x, y) (x)` and `G(1 /* __LINE__ */)` do not). Dumper A
reads a `#define` when a call of it is first followed, and reads the leaves of an outermost call
as unknown, any node spelled over the body holding them, when an argument the expansion uses
writes a call of a function-like macro whose `#define` it has not read: no call before the
outermost one made it, the bodies that call writes do not, and it is not that call's own. Such an
outermost call is named whatever builtin it holds (`CHECK(SQ(v) - 4)` with `SQ` called there
first), and so are the calls below it its builtins do not bar. An object-like call whose body ends
in a function-like macro's name, its arguments read from after the call (`#define ZERO CLR` in
`ZERO(c)`), is not named where that call's `(` follows the name past blanks of its line, as Dumper
A reads the source; past a newline or a comment it is (`FN` newline `(3)`). A body that opens the
call and ends inside its first argument (`#define FN2 SQ(1` in `FN2 + 2)`) leaves that argument's
text past the body's tokens to tell: no `(` next, the name is named, a `(` with no blank before it
is not; any other call holding no argument as the source writes it is judged by the line it ends
on. A call its expansion holds ends
past its name. Nested in another expansion, such a call is named only by its spelling, which no
node spells. The runs are kept
by their stretch and per call. The calls of one stretch are listed
outermost first, as Dumper A lists them: a call before the calls nested in it (through `parent`
or `arg_of`), and of two calls nested in one call, a call its body writes before a call its
argument writes, else the one read first. A unit read with no macro expansion (a preprocessed
text) has no runs and no marks.

## 100. A node's marks {#c-macros-nodes}

`c_expr` marks each expression node it builds, after the expressions under it; a callee's name,
an initializer list and a character array's string, which other paths build, take the same marks
(`c_macros_leaf`). A node takes, in `fn_macro`, every function-like call one of whose runs is its
stretch exactly, outermost first, each with a site id of its own run and the text of each
argument as the call writes it (`pp_call_arg_text`); a node the builder collapses through its
parentheses lists the parentheses' first, as Dumper A does. In `macro_args` it takes each
argument it is a topmost copy of: every token of it a copy of that argument (`pp_is_copy_of`),
the expression around it not, and a run of that call holding it, whose site the copy names; the
copies of one node are listed by their calls, outermost first. A statement takes the function-like
calls its stretch is whole for - a `do`, an `if`, a block - and an expression statement's marks are
its expression's.

## 101. Object-like names {#c-macros-names}

`macro` names a node by Dumper A's two rules, so the field is Dumper A's wherever Dumper A writes
it. By the expansion it stands in, decided before the expressions under it: both ends of the node
in the expansion of one outermost call of an object-like macro of the program, the first token no
argument's copy, not made by `#` or `##` (clang reads such a token as an argument's expansion)
and spelled in a program file, no expression around it named by that call, and the expression
around it starting and ending outside that expansion - or the macro's body one operand, a token
of name, number and character bytes, a parenthesized group, or a name and a group after it. So each
item of `{ LIST }` with `#define LIST 1, 2` is named `LIST`, and `SUM * 3` with `#define SUM 1 +
2` names nothing. Otherwise by its spelling: a node one of whose runs is an object-like call's
whose first and last token are the first and last token of that macro's body, outermost first
(`POS_A` inside `#define POS_B (POS_A + 1)`).

## 102. The table {#c-macros-table}

`c_macros_close` walks the finished unit in the order of its text - a declaration's initializer,
then its body, a statement before its expressions - and numbers what the nodes kept: each macro an
expansion uses enters `macros` at its first use, with its name, parameters, file and line, the
one-line text `pp_macro_text` gives and the uses `pp_macro_uses` counts once the unit is read; each
site takes the next number at its first use, and a copy whose site no node kept is dropped. A node
the builder built and dropped (a folded constant, a `sizeof` operand, an array's size) leaves no
mark, so its macro enters no table.
