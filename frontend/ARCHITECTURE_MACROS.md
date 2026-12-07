# frontend Architecture - the macro fields

Companion to `ARCHITECTURE.md` in this folder: the C-IR's function-like macro fields
(`docs/c-ir-spec.md` section 6.3), sections 136 to 138. `c_macros.das` writes them from the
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
(`pp_macro_markable`), defined in a file of the program and written in one (the outermost call's
name; `c_in_program`: under the program root, not under the own headers' folder), outside a
directive's line. The runs are kept by their stretch and per call. The calls of one stretch are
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
the expression around it not, and a run of that call holding it, whose site the copy names; the
copies of one node are listed by their calls, outermost first. A statement takes the function-like
calls its stretch is whole for - a `do`, an `if`, a block - and an expression statement's marks are
its expression's.

## 138. The table {#c-macros-table}

`c_macros_close` walks the finished unit in the order of its text - a declaration's initializer,
then its body, a statement before its expressions - and numbers what the nodes kept: each macro an
expansion uses enters `macros` at its first use, with its name, parameters, file and line, the
one-line text `pp_macro_text` gives and the uses `pp_macro_uses` counts once the unit is read; each
site takes the next number at its first use, and a copy whose site no node kept is dropped. A node
the builder built and dropped (a folded constant, a `sizeof` operand, an array's size) leaves no
mark, so its macro enters no table.
