# frontend Architecture - the tree dump and the LR grammar

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. Companion of
`ARCHITECTURE.md` (its file charters continue here) and `ARCHITECTURE_PARSER.md` (the tree and the
recursive-descent parser the grammar reproduces).

## File charters {#c-grammar-charters}

- `c_dump.das` - the complete tree dump and the dump of the parser's side tables
  (`#c-tree-dump`). No parsing; requires `c_ast.das` and `c_parser.das` for the parser's fields.
- `c_lr.das` - the C layer under the LR grammar: its terminals (`CLrTok`), the token the driver
  holds, the lexer adapter over the RD parser's tokens and typedef-name table (`#c-lr-lexer`), the
  node constructors the actions call, and the wording of a refused token (`#c-lr-errors`).
- `c_grammar.das` - the `[bison]` grammar of C expressions, type names and declarations
  (`#c-lr-grammar`, `#c-lr-types`, `ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls`) and its entries,
  `c_lr_expression`, `c_lr_constant_expression`, `c_lr_assignment`, `c_lr_type_name`,
  `c_lr_declaration`, `c_lr_statement` and `c_lr_unit` (`#c-lr-stop`, `#c-lr-statements`,
  `ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-unit`), and `c_lr_unit_of`, the unit entry over an opened RD
  parser (`ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch`).
- `tests/test_c_dump.das` - the dump's order independence and completeness, the side dump's too.
- `tests/test_c_lr_expr.das` - the LR grammar against the RD parser on every expression input of
  `tests/test_c_parse_expr.das`, the constant-expression and assignment entries, the nesting
  bound, and the known differences between the two.
- `tests/test_c_lr_decl.das` - the declaration entry against `c_declaration` on every declaration
  input of `tests/test_c_parse_decl.das` (a generated copy, as for expressions, that goes when that
  file exports its rows), the scope rows, the cut-off rows read as a prefix (`#c-lr-prefix`), and
  the rows whose forms the grammar does not read yet, each asserted to differ.
- `tests/test_c_lr_stmt.das` - the statement entry against `c_statement` on every literal statement
  input and case row of `tests/test_c_parse_stmt.das` (a generated copy, as for declarations), the
  rows it builds by interpolation built the same way, and the jump, scope and asm rows; every row
  equal.
- `tests/test_c_lr_unit.das` - the unit entry against `c_unit` on every literal unit input of
  `tests/test_c_parse_unit.das` (a TEMPORARY generated copy, as for statements, that goes when that
  file exports its rows), the rows it builds by interpolation, the definition-scope and file-scope
  rows, the file's whole units (its program over the preprocessed own headers, a unit with its
  header), and the largest C fixtures of the repo read whole; a pending list asserted to differ.

## The complete tree dump {#c-tree-dump}

`c_tree_dump(ast, root)` writes one node per line, indented two spaces per level: its slot (`root`,
the field it hangs from, `a[2]` for the third member of the list in `a`), its kind, `tok=` its
token index, `last=` the token it ends at - on every node: an expression or a statement ends at a
token (`c_node_has_last`), every other node holds -1, which both parsers write there - and `op=`, `a=` to `d=` - every field, whatever `NODE_FORMS` says its role is. A field
that holds a node index by `NODE_FORMS` (`n`, `l`, `a` roles; `c_dump_is_node_field`) is written `*`
with the node or the list's members on the lines after it, in field order, or `-` for none; every
other field is written as its integer. `ident_param`'s `b`, a declarator elsewhere in the tree, is
written `ref(<kind>@<tok>)`. A node's `next` is the list it is in; on a node no list holds a set
`next` is written `next=!`. A node met twice is `cycle`, an index outside the array `!<index>`.

No node index reaches the text, so two trees equal as trees dump alike whatever order their nodes were made in: the LR
grammar builds bottom-up, the RD parser top-down. Token indices and symbol numbers do reach it - both parsers read one
token array and one symbol table. The one-line `c_dump` of `c_ast.das` stays the tests' readable form: it leaves out
token indices, `string`'s count, the operator tokens in `c`, and `d_function`'s prototype run, so it cannot prove two
trees equal. The dump costs one string build per call, a step array and a mark per node; it is a test and tool path,
never called by a parse.

`c_side_dump(p)` writes what the parser fills beside the tree, index-free in the same way: each `attribute_values` and
`hint_values` entry as its token and the tree of its node, `hint_conflicts` and `hinted_loops` by token, `open_nodes`
as sorted `kind@tok`, `prototype_bindings` in order, the floating-point state (`fp_at`'s options per token,
`fp_pushed`, `fp`, `fp_eval_set`, `fp_state`), then `refusal`, `int128_names`, the first error's `cut`, `failed_at`
and `held_at`, `decl_start`, `body_at`, `items` and `prefix`, then the binding table - every symbol bound to more than
`NONE`, by symbol number - and the count of open scopes. The comparing tests append it to every result, accepted or
refused. `depth` after an error is left out: no reader sees it, the next open resets it. So is the binding table of a
reading that stopped at an error: what it holds is the names bound before the stop, which no reader sees either - the
prefix re-read (`c_parse_prefix`) starts from a reset table - and the two parsers stop at different points of a
declarator's binding (the RD parser binds a name right after its declarator, the LR grammar at the init-declarator's
reduction, which an error token never triggers). The open-scope count is written after an error too.

`c_reading_dump(p, u, msvc, read)` is one reading's whole text, the parser A/B lane's and the LR
unit test's alike: the tree or the error, the end cursor, `c_typedef_table`, the side dump, and
after an error the prefix `c_parse_prefix` re-reads by the same `read`, its tree and the side dump
of the re-read (taken before `c_parse_prefix` restores the error).

## Where a node ends {#c-lr-ends}

`c_lr_node` sets a node's `last` to the latest of its own token and the ends of the nodes its
fields hold, which fields those are and whether the kind carries `last` read from one constant
table by kind, `NODE_ENDS`, built from `NODE_FORMS` and `c_node_has_last`; a node a token ends - a closer (`c_lr_closing`, and the `)` of `sizeof`'s and
`_Alignof`'s type name, of a statement expression and of each builtin), a member's name, a postfix
operator, the last of adjacent string literals, `goto`'s label, `do`'s `)`, a compound statement's
`}`, an asm statement's `)`, the `;` of an attributed null statement - gets that token
(`c_lr_ends`, `c_lr_closed` for a closer). A `for` ends with its statement. A label, `case` or
`default` ends where clang's range ends it, with its statement (`c_lr_labelled` over
`c_statement_end`: the statement's `last`, a declaration's `;`), or at its `:` when it has none
before a block's `}` - the RD parser's `c_labels_end` over the same run. A closer that
is a prefix's end is not read: the node ends at the token before it, as `closing` and `take` leave
the cursor. These are the RD parser's values.

## The lexer adapter {#c-lr-lexer}

The adapter holds the RD parser itself (`CLrLexer.cp`): its unit, its tree, which the actions
append to, and its scope table, so a typedef name is classified by `c_is_typedef` against the
bindings in force when the token is scanned - the same call, at the same token, as the RD parser's.
An identifier the table binds as a typedef name is the terminal `TYPEDEF_NAME`. Every other kind
keeps its `CTok` value; a kind `CLrTok` does not list reaches the driver as a kind the grammar does
not know, refused by `#c-lr-errors`.

A token that starts a type name (the RD parser's `type_starts_at` set; `paren_type_start`, without
`_Alignas`, after a cast's, a compound literal's, `sizeof`'s or `_Alignof`'s `(`) right after the `(`
of those, `__builtin_offsetof` or `__builtin_types_compatible_p`, or after the `,` of `__builtin_va_arg`
or `__builtin_types_compatible_p`, opens a type name's bracket (`#c-lr-types`); `_Alignas` right after
an expression's `(` is the RD parser's "expected an expression" there. Which bracket a `(` or `,`
belongs to is the bracket stack (`#c-lr-depth`), so a typedef name as `__builtin_offsetof`'s member
and a type word as a call's argument reach the grammar as tokens, as the RD parser reads them.

A statement expression's `{` - right after a `(` that opens a statement expression (a `(` where an
operand starts), never a call's - opens a block bracket as a statement's `{` does, and the
statement grammar reads its items (`ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-scopes`).

An attribute is read whole (`read_attribute`); one that fails stops the lexer with the RD parser's
error, text and place unchanged. An entry's lead terminal (`CONST_START`, `ASSIGN_START`) is returned before the first token.

`CLrLexer.file` is the name of the scanned token's file, which the driver's error text carries; the
scan looks the name up only when the token's file differs from the last one's (`file_seen`).

What the adapter asks of a token kind alone - a prefix operator or keyword, an assignment operator,
a size word, a word that starts no expression where a statement starts, an operand after it, a type
specifier keyword, a qualifier - is one read of the constant table `SCAN_CLASS`, whose bits `tests/test_c_lr_unit.das` checks kind by kind.

A scan computes the facts of its token once and hands them down: the kind, the token before it as
the statement grammar reads it (`prev_i`, past passed pragma annotations) and its kind, the bracket
on top, whether the token stands among statements and whether a statement starts there
(`statement_due`). They are computed again only after the steps that can change the brackets: the
old-style definition's bracket pop and the declaration scan (`decl_scan`, the array head's
`type_scan`); passed pragma annotations restart the scan. A label is read after `statement_token`
with the value computed before it: the label's token is an identifier, for which `after_token`
changes no bracket and `statement_done` does not run. The top bracket's group (`NEST_GROUP`:
declaration, array, expression) picks the steps: the declaration scan runs under a declaration bracket,
the statement steps where a statement can start or right after any `(` while a
statement frame is open (`statement_start` takes that `(` only as a `for` header's).

## The grammar {#c-lr-grammar}

One rule level per C11 6.5 binding level - `expr`, `assign`, `cond`, `lor` down to `mul`, `cast`,
`unary`, `postfix`, `primary` - so the expression rules add no shift/reduce and no reduce/reduce
conflict. The grammar's five shift/reduce conflicts, `expected = 5` with `expected_rr = 0`, are the
statements' dangling `else` (`ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-conflicts`) and the
unit's four on `ATTRIBUTE` after a declarator (`ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-unit-conflicts`). `assign` takes a conditional expression on its left, as
`c_assignment` does. An initializer item's old GNU `name:` designator takes an identifier or a
typedef name, as the RD parser reads any identifier token there. The cast, a compound literal and `sizeof (type)` differ by the
`type_name` after `(`, and a compound literal from a cast by the `{` after `)`. Each action builds the
node the RD parser builds - kind, fields, token - through `c_lr_node`, `c_lr_append` and
`c_lr_literal_prefix`, which repeat private helpers of `c_parser.das` (`node`, list appends through
`c_append`, `literal_prefix`). A construct the RD parser refuses by name where an expression starts
(`&&label`, `_Generic`, `__real__`, `__imag__`, `__label__` and the refused type words) is a
production whose action refuses with the RD parser's text at its first token.
`default_reduction = "consistent"` reduces without reading ahead only where the state allows no
other action, so a refusing action runs before the next token is scanned. `stack_reserve = 256`.

## Stopping after the expression {#c-lr-stop}

Four entries share one grammar, whose root `start` is `expr`, `CONST_START cond`, `ASSIGN_START
assign` or `TYPE_START type_name`: `c_lr_expression`, `c_lr_constant_expression`,
`c_lr_assignment` and `c_lr_type_name` read what `c_expression`, `c_constant_expression`,
`c_assignment` and `c_type_name` read from the RD parser's cursor and leave the cursor where they
leave it. A constant expression is a conditional expression, so an
assignment operator or a comma after it ends it. When the token after the construct cannot be taken
where the end of input can, the driver ends the parse before it (`end_before = true`, decided from
the tables, no refusal and no hook call): the parse accepts, the driver keeps the token (`pending`),
and the entry sets the cursor to its index and clears `pending`. The `on_error` hook therefore
sees only real errors and a prefix's end, never a token whose expected set holds the end of input. On an error the entry sets the RD parser's `failed` and `err` and the cursor to the
end, as the RD parser's `stop` does. `tests/test_c_lr_expr.das` holds a generated copy of
`test_c_parse_expr.das`'s literal inputs and builds its interpolated ones, since that file exports
no row table; the copy goes when that file exports its rows.

## The nesting count {#c-lr-depth}

The RD parser bounds its recursion: `enter` adds a level and, past `C_MAX_DEPTH` (256), refuses at
the token the level opens with `nesting deeper than 256 levels is not parsed`; `leave` takes the
level off. The LR grammar keeps the same count in the RD parser's own `depth`. The lexer adapter
adds, at each token it scans, the levels the RD parser enters at that token, and refuses past
the bound at it; the actions take them off as the constructs reduce. A token opens:

- an assignment expression (`c_assignment`): the entry's first token, the token after a
  parenthesised expression's, a call's (not an empty call's `)`, nor an asm statement's template,
  which the lexer reads as a call's) or `__builtin_va_arg`'s `(`, after a
  subscript's `[`, after a `,` inside a parenthesised expression, a call, a subscript or a
  conditional's middle operand or at the top of `c_lr_expression`, after a `?` with a middle
  operand, after an assignment operator, and an initializer item's value that is not a `{`;
- a conditional's third operand: the token after its `:`;
- a constant expression: the first token of `c_lr_constant_expression`, the token after a
  designator's `[` and after a GNU range's `...`;
- a prefix operator or keyword where an operand starts; a `(` that opens a cast or a compound
  literal where an operand starts, except after `sizeof`, `_Alignof` and `__alignof__`, which read
  their type name in no level of their own; an initializer list's `{`.

The adapter tells these apart by a stack of the brackets open at the token (`CLrNest`: a
parenthesised expression, a call, a cast's or `sizeof`'s type name, a statement expression, each
builtin's parentheses, a subscript, a designator, a `?` awaiting its `:`, an initializer list with
its item's part), the slot the token before leaves (`CLrSlot`, what the next token starts), and
whether the token stands where an operand starts. Every `assign` reduction takes one level off, as
every `assign` is one `c_assignment`; so do a conditional with a third operand, each prefix rule, a
cast, an initializer list, a designator's `[ ]` (a GNU range two) and the constant-expression root.
A compound literal's cast level stays open through the postfix operators after it, as the RD
parser's `cast_expr` holds it: `postfix` carries the level in its value's second component, from
the `(` token's `casts`, and `unary: postfix` takes it off. The entry sets `depth` back to its
start value after the parse; after a failure the RD parser's own `depth` is whatever its unwinding
left, which no caller reads, and the entry sets the start value there too.

## Type names in the grammar {#c-lr-types}

A type name is a declaration's specifiers and an abstract declarator, as the RD parser's
`c_type_name` reads it, so the lexer adapter reads it with the declaration machinery
(`ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls`): `type_open` pushes a `TYPE` bracket - `unnamed`, and
`parens` where a `)` closes the type name (a cast's, `sizeof`'s, `typeof`'s and `_Alignas`'s, the
type-name entry's `in_parens`) - and `decl_scan` takes its tokens as a parameter's, with three
differences that are the RD parser's `CSpecifiers.TYPE_NAME` and `CDeclarator.ABSTRACT`: a storage
class goes on as itself and the grammar's `type_specs` / `type_nots`, which take none, refuse it; specifiers with nothing in them are `expected a type name, got <token>`,
and with no type specifier a bad byte is `expected ')'` under `parens`, `expected a type` otherwise;
an identifier never names the declarator - after the specifiers or a `*` it ends the type name, and a
`(` it follows opens a parameter list (`eopen`'s undecided bracket, made the list's by `popen`). Tags and their bodies, `typeof`, `_Alignas`,
attributes among the specifiers and after a `*`, `_Atomic(...)`, a typedef name after a
type specifier (an identifier, so it ends the type name) and the refused words are the declaration
rules' own. A token outside the declarator - `)`, `,`, or any other - pops the bracket and is the
expression's; an identifier there is handed on as `IDENTIFIER`, which no state after a type name
takes, so the RD parser's `expected ')'` or `expected ','` follows.

`type_name` is `specs` or `specs abstract`; `abstract` is pointers over `direct`, which adds the
parameter-list suffixes (`LPAREN`, the prototype scope and its `prototype_bindings` kept by
`c_lr_function` as for a declarator) and the attribute-led nested declarator to the nested
parentheses and arrays. The levels are the RD parser's (`#c-lr-depth`): one at the type name's first
token, one at each `*`, each nested `(` and each non-empty parameter list, one at an array size's
first token (`c_assignment`); the type name, pointer, nested-parenthesis and function reductions
take them off. The `type_name` action makes `array_context`'s check for a type name - a qualifier or
`static` in an array declarator refused, `[*]` clang's `star modifier used outside of function
prototype`, at the array's `[` - and the array rules make `static`'s: `[static]` and `[static *]`
want a size, `static` after `static`, or a qualifier after a `static` that followed qualifiers, is no
expression. No conflict arises: `direct` holds no identifier, and a parameter list's `(` is its own
terminal.

## Wording a refused token {#c-lr-errors}

The hook words the RD parser's `expected <what>, got <token>` at the refused token from the expected set: an
expression (`c_missing_expression`) when it holds `IDENTIFIER` and `INT_CONSTANT`, a label name after `goto` and `')'`
when it holds `IDENTIFIER` and `)` (a declarator after a `*`); when it holds `IDENTIFIER` alone of those, a parameter
name in an identifier list, `identifier` in an asm goto's label list, a declarator when `(` and `*` are expected too,
else a member name; a type name when it holds `INT` (every type keyword is its own terminal) and none of `)`, `,`,
`;`, `'{' after a parenthesised type name` when `LBRACE` is all it holds, `';'` when it holds `;` - clang's missing
`;`, its words those of the innermost kernel item on the parse stack that waits for a `;`, a statement or a block item
(`semi_words`, `ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi`) -, a string literal or `'('` when that is all it holds,
else the first closer it holds of `:` (a `case` or `default` label's clang's missing `:`, `label_words`), `]`
(`expected ']'`), `}`, `)` (clang's `c_missing_rparen`), `=` (where no compound assignment operator is expected), `,`
(a builtin's: `builtin_comma`). At a bad byte the text is clang's, as the RD parser's `fail` words it, and at a `...`
right after a parameter list's `(`. The place is the token's file, line and column, read from the token and named in
the answer's `file` - clang's identifier-list error met at a later token is placed at the list's first name, in that
name's file - so the hook reads no stack position and the driver keeps none (`positions = false`).

## A prefix's end {#c-lr-prefix}

Under `CParser.prefix` (`c_parse_prefix`) the end of the tokens closes what is open, as the RD parser's
`closes_at_end`, `closing` and `cut_operands` close it. The lexer adapter hands the end to the driver as is - past
the declaration's own token reads, except where the RD parser's loop wants an enumerator (after an enum body's `{`
or `,`) or a parameter declaration (after a parameter list's `(`, `item_due`), where the RD parser's error stands - and holds it
in `tok` at the end's index. Where the end is refused, `on_error` answers a terminal the end is read as
(`prefix_closer`), one per refusal, so a run of closers closes a nest from the inside out: `END_RPAREN` after a
parameter list's `,`, `END_CUT` after a conditional's `?`, after a declarator list's `,` (where the RD parser's
`more` loop stops) and at a `for` header's condition and step (which it leaves empty), else `END_OPERAND` where an
operand is expected - unless a unary operator or a cast's type name waits for it (`CLrLexer.unary_end`, `in_cast`),
where the RD parser reads a cast expression and refuses the end - else the first of `)`, `]`, `}`, `;` expected.
Where a block item is due (`}` and a statement keyword both expected) the end is the block's `}`, as
the RD parser's `compound` stops at the end - and its action closes that block then (`c_lr_block_closed`), a function
body's aside, so what reduces after it keeps and binds outside it (an array declarator's `]` pops its bracket the same way, `c_lr_array_end`); where a statement alone is due (a substatement, a
label's) it is a `;`, the null statement the RD parser's `statement` makes there, ending before the end; after `do`'s statement it is `END_CUT`, the open `do` the RD parser returns as a `FOR` node
holding that statement. Each answer is a token the driver reads past, so no refusal repeats. Where the
end stands right after a declaration's specifiers, they end there as at any other token
(`specs_end`), so a list with no type specifier is read as the RD parser reads it; inside a specifier's
parentheses - `_Alignas(`, `typeof(` - such a list ends there too (`untyped_at_end`).
`END_OPERAND` is the empty open call `cut_operands` makes; a binary operator over one makes no
node but puts its left operand first in the call (`c_lr_binary`), so the operands waiting on their
operators gather in one open call as in the RD parser, and `END_CUT` makes the call over the
condition. The rules of a call, a subscript, a parenthesised expression, an initializer list and an
array declarator mark their node in `open_nodes` when their closer is the end (`c_lr_closing`,
`c_lr_at_prefix_end`), as `closing` does. The new terminals are reachable only from the hook, so
outside a prefix the grammar reads what it read before. Neither parser marks a node open past an
error - the RD parser's `closing` and `cut_operands` mark nothing once it has failed - so a re-read
that fails at the end, after a unary operator, a cast or an initializer item's designators, keeps
the open nodes marked before its error.

## Statements in the grammar {#c-lr-statements}

`c_lr_statement` reads, as `c_statement` reads them, an expression statement (a full expression, the
comma operator included), a null statement, `goto` to a name (a typedef name too), `continue`,
`break`, `return` with or without a value, `if` with and without `else`, `while`, `do`, `for` with
expressions (each part optional), a compound statement of statements, `switch`, and before a
statement a named label, `case` with a constant expression or a GNU range, or `default` - each
substatement any of these. The keywords are their own terminals; an identifier before `:` where a
statement starts - the entry's first token, or after `;`, `:`, `else`, `do` or a `)` that leaves no
bracket open - is `LABEL_NAME`, a typedef name too, as the RD parser's `label_at` takes it
(`label_due`). The dangling `else` is the statement grammar's one shift/reduce conflict: an
`else` after `if (e) s` is shifted, so it belongs to the nearest `if`, as the RD parser's
`if_statement` takes it. A missing `;` at a bad byte is `take_semi`'s error at the missing token's
place, its words by the entry's first keyword (`c_lr_semi_error`). A `{` where a statement
starts opens a `CLrNest.BLOCK` bracket, a scope and a level, its `}` closes all three
(`block_brace`), as `compound` does; inside a block a statement starts after `;`, `{`, `}`, `:`,
`else`, `do` or `)` (`statement_due`); the end of input where a block's `}` is expected is
`expected '}'`, as `compound`'s `take` words it. Declarations in blocks and in `for`, the scopes of
selection and iteration statements, statement expressions, labels before `}` and before a
declaration, asm statements and attributes at statements: `ARCHITECTURE_GRAMMAR_STMTS.md`. Pragma
annotations at statement places (`statement_pragmas`: pack/align passes, a misplaced fp pragma,
loop hints) are not read by the statement grammar.
