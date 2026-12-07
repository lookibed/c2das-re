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
  `c_lr_declaration` and `c_lr_statement` (`#c-lr-stop`, `#c-lr-statements`).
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

## The complete tree dump {#c-tree-dump}

`c_tree_dump(ast, root)` writes one node per line, indented two spaces per level: its slot (`root`,
the field it hangs from, `a[2]` for the third member of the list in `a`), its kind, `tok=` its
token index, and `op=`, `a=` to `d=` - every field, whatever `NODE_FORMS` says its role is. A field
that holds a node index by `NODE_FORMS` (`n`, `l`, `a` roles; `c_dump_is_node_field`) is written `*`
with the node or the list's members on the lines after it, in field order, or `-` for none; every
other field is written as its integer. `ident_param`'s `b`, a declarator elsewhere in the tree, is
written `ref(<kind>@<tok>)`. A node's `next` is the list it is in; on a node no list holds a set
`next` is written `next=!`. A node met twice is `cycle`, an index outside the array `!<index>`.

No node index reaches the text, so two trees equal as trees dump alike whatever order their nodes
were made in: the LR grammar builds bottom-up, the RD parser top-down. Token indices and symbol
numbers do reach it - both parsers read one token array and one symbol table. The one-line
`c_dump` of `c_ast.das` stays the tests' readable form: it leaves out token indices, `string`'s
count, the operator tokens in `c`, and `d_function`'s prototype run, so it cannot prove two trees
equal. The dump costs one string build per call, a step array and a mark per node; it is a test
and tool path, never called by a parse.

`c_side_dump(p)` writes what the parser fills beside the tree, index-free in the same way: each
`attribute_values` and `hint_values` entry as its token and the tree of its node, `hint_conflicts`
and `hinted_loops` by token, `open_nodes` as sorted `kind@tok`, `prototype_bindings` in order,
the floating-point state (`fp_at`'s options per token, `fp_pushed`, `fp`, `fp_eval_set`,
`fp_state`), then `refusal`, `int128_names`, the first error's `cut`, `failed_at` and `held_at`,
`decl_start`, `body_at`, `items` and `prefix`. The comparing tests append it to every result,
accepted or refused. `depth` after an error is left out: no reader sees it, the next open resets it.

## The lexer adapter {#c-lr-lexer}

The adapter holds the RD parser itself (`CLrLexer.cp`): its unit, its tree, which the actions
append to, and its scope table, so a typedef name is classified by `c_is_typedef` against the
bindings in force when the token is scanned - the same call, at the same token, as the RD parser's.
An identifier the table binds as a typedef name is the terminal `TYPEDEF_NAME`. Every other kind
keeps its `CTok` value; a kind `CLrTok` does not list reaches the driver as a kind the grammar does
not know, refused by `#c-lr-errors`.

Two constructs are read whole by the RD parser's public functions and handed to the driver as one
token carrying their node - bridges, replaced when the grammar takes declarators and statements:

- a type name the grammar does not read (`#c-lr-types`): a token that starts one (the RD parser's
  `type_starts_at` set) right after the `(`
  of a cast, a compound literal, `sizeof`, `_Alignof`, `__builtin_offsetof` or
  `__builtin_types_compatible_p`, or after the `,` of `__builtin_va_arg` or
  `__builtin_types_compatible_p`, is read by `c_type_name` (`in_parens` after a cast's or
  `sizeof`'s `(`) and is the terminal `TYPE_NAME`; which bracket a `(` or `,` belongs to is the
  nesting count's bracket stack (`#c-lr-depth`), so a typedef name as `__builtin_offsetof`'s member
  and a type word as a call's argument reach the grammar as tokens, as the RD parser reads them.

A statement expression's `{` - right after a `(` that opens a statement expression (a `(` where an
operand starts), never a call's - opens a block bracket as a statement's `{` does, and the
statement grammar reads its items (`ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-scopes`).

A bridged read that fails stops the lexer with the RD parser's error, text and place unchanged.
An entry's lead terminal (`CONST_START`, `ASSIGN_START`) is returned before the first token.

## The grammar {#c-lr-grammar}

One rule level per C11 6.5 binding level - `expr`, `assign`, `cond`, `lor` down to `mul`, `cast`,
`unary`, `postfix`, `primary` - so the grammar has no shift/reduce and no reduce/reduce conflict
(`expected = 0`, `expected_rr = 0`). `assign` takes a conditional expression on its left, as
`c_assignment` does. An initializer item's old GNU `name:` designator takes an identifier or a
typedef name, as the RD parser reads any identifier token there. The cast, a compound literal and `sizeof (type)` differ by the `TYPE_NAME`
terminal after `(`, and a compound literal from a cast by the `{` after `)`. Each action builds the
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
assignment operator or a comma after it ends it. When a token is refused in a state that would
accept the end of input, the `on_error` hook answers the end of input in its place: the parse
accepts, the driver keeps the token (`pending`), and the entry sets the cursor to its index and
clears `pending` - a bridged token's index is its first token, so the cursor returns before what the
bridge read. On an error the entry sets the RD parser's `failed` and `err` and the cursor to the
end, as the RD parser's `stop` does. `tests/test_c_lr_expr.das` holds a generated copy of
`test_c_parse_expr.das`'s literal inputs and builds its interpolated ones, since that file exports
no row table; the copy goes when that file exports its rows.

## The nesting count {#c-lr-depth}

The RD parser bounds its recursion: `enter` adds a level and, past `C_MAX_DEPTH` (256), refuses at
the token the level opens with `nesting deeper than 256 levels is not parsed`; `leave` takes the
level off. The LR grammar keeps the same count in the RD parser's own `depth`, so a bridged
`c_type_name` counts on from it. The lexer adapter adds, at each token it scans
and before any bridged read there, the levels the RD parser enters at that token, and refuses past
the bound at it; the actions take them off as the constructs reduce. A token opens:

- an assignment expression (`c_assignment`): the entry's first token, the token after a
  parenthesised expression's, a call's (not an empty call's) or `__builtin_va_arg`'s `(`, after a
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

A type name whose tokens the grammar reads (`grammar_type`, decided at its first token by a scan to
its end) is specifier and qualifier keywords with at most one typedef name before any type
specifier keyword, then an abstract declarator of `*`s with their qualifiers, nested parentheses (a
`(` followed by `*`, `(` or `[`) and array declarators, ended by `)` or `,` (by any token outside a
declarator at the `c_lr_type_name` entry). Every other type name - one with a tag, `typeof`,
`_Alignas`, an attribute, `_Atomic(...)`, a refused type word, a function declarator, a typedef name
after a type specifier, or a shape the scan cannot close - is read whole by `c_type_name` and is the
terminal `TYPE_NAME`: `c_parser.das` has no public function for a parameter list, a record or enum
body, an attribute or a `typeof`, so a type name holding one is bridged whole. The rule `type_name`
takes either.

Inside a grammar-read type name the lexer adapter maps type specifier keywords to `TYPE_KW`,
qualifiers to `QUALIFIER` and `static` in an array's brackets to `STATIC_KW`, and makes the RD
parser's checks at the token it makes them: a type specifier that does not combine with those
before it (`with_specifier` over `SPEC_SETS`, C11 6.7.2p2 and GNU `_Complex`) is `expected a type
specifier that combines with those before it, got '<token>'` there, and a specifier list with no
type specifier is refused at its first token when the first token after it is scanned. It counts the
RD parser's levels (`#c-lr-depth`): one at the type name's first token (`c_type_name`), one at each
`*` and each nested `(`, one at an array size's first token (`c_assignment`); the type name, pointer
and nested-parenthesis reductions take them off. The actions build `TYPE_NAME`, `SPEC_KEYWORD`,
`SPEC_TYPEDEF_NAME`, `D_POINTER`, `D_PAREN` and `D_ARRAY` as `c_type_name` builds them; the
`type_name` action makes `array_context`'s check for a type name - a qualifier or `static` in an
array declarator refused, `[*]` clang's `star modifier used outside of function prototype`, at the
array's `[` - and the array rules make `static`'s: `[static]` and `[static *]` want a size,
`static` after `static`, or a qualifier after a `static` that followed qualifiers, is no expression.
The grammar has no conflict: a function declarator's `(` never reaches it, and a typedef name is
its own terminal.

## Wording a refused token {#c-lr-errors}

The hook words the RD parser's `expected <what>, got <token>` at the refused token from the
expected set: an expression when it holds `IDENTIFIER` and `INT_CONSTANT`, a label name after
`goto` and a member name elsewhere when it holds `IDENTIFIER` alone, a type name when it holds
`TYPE_NAME`, `'{' after a parenthesised type name` when `LBRACE` is all it holds, `';'` when it
holds `;`, a string literal when that is all it holds, `'('` when that is all it holds, else the
first closer it holds of `:`, `]`, `}`, `)`, `=` (where no compound assignment operator is
expected), `,`. At a bad byte the text is clang's, as the RD parser's `fail` words it. The place is the token's file, line and column.

## A prefix's end {#c-lr-prefix}

Under `CParser.prefix` (`c_parse_prefix`) the end of the tokens closes what is open, as the RD
parser's `closes_at_end`, `closing` and `cut_operands` close it. The lexer adapter hands the end to
the driver as is - past the declaration's own token reads, except where the RD parser's loop wants
an enumerator (after an enum body's `{` or `,`) or a parameter declaration (after a parameter
list's `(`) and so words its own error there - and holds it in `tok` at the end's index. Where the
end is refused, `on_error` answers a terminal the end is read as (`prefix_closer`), one per refusal,
so a run of closers closes a nest from the inside out: `END_RPAREN` after a parameter list's `,`,
`END_CUT` after a conditional's `?`, else `END_OPERAND` where an operand is expected - unless a
unary operator or a cast's type name waits for it (`CLrLexer.unary_end`, `in_cast`), where the RD
parser reads a cast expression and refuses the end - else the first of `)`, `]`, `}`, `;` expected.
`END_OPERAND` is the empty open call `cut_operands` makes; a binary operator over one makes no
node but puts its left operand first in the call (`c_lr_binary`), so the operands waiting on their
operators gather in one open call as in the RD parser, and `END_CUT` makes the call over the
condition. The rules of a call, a subscript, a parenthesised expression, an initializer list and an
array declarator mark their node in `open_nodes` when their closer is the end (`c_lr_closing`,
`c_lr_at_prefix_end`), as `closing` does. The new terminals are reachable only from the hook, so
outside a prefix the grammar reads what it read before. Where the end stands after an initializer
item's designators, the RD parser's `init_list` fails at its `=` and reads on - the item's value
cut at the end into an open call, then each enclosing list closed by the end and marked open; the
entry's failure path does the same after the error (`c_lr_designators_cut`), so the open-node
table matches.

## Statements in the grammar {#c-lr-statements}

`c_lr_statement` reads, as `c_statement` reads them, an expression statement (a full expression, the
comma operator included), a null statement, `goto` to a name (a typedef name too), `continue`,
`break`, `return` with or without a value, `if` with and without `else`, `while`, `do`, `for` with
expressions (each part optional), a compound statement of statements, `switch`, and before a
statement a named label, `case` with a constant expression or a GNU range, or `default` - each
substatement any of these. The keywords are their own terminals; an identifier before `:` where a
statement starts - the entry's first token, or after `;`, `:`, `else`, `do` or a `)` that leaves no
bracket open - is `LABEL_NAME`, a typedef name too, as the RD parser's `label_at` takes it
(`label_due`). The dangling `else` is the grammar's one shift/reduce conflict, `expected = 1`: an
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
