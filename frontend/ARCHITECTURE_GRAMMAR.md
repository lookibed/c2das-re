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
  (`#c-lr-grammar`, `#c-lr-types`, `#c-lr-decls`) and its entries, `c_lr_expression`,
  `c_lr_constant_expression`, `c_lr_assignment`, `c_lr_type_name` and `c_lr_declaration`
  (`#c-lr-stop`).
- `tests/test_c_dump.das` - the dump's order independence and completeness, the side dump's too.
- `tests/test_c_lr_expr.das` - the LR grammar against the RD parser on every expression input of
  `tests/test_c_parse_expr.das`, the constant-expression and assignment entries, the nesting
  bound, and the known differences between the two.
- `tests/test_c_lr_decl.das` - the declaration entry against `c_declaration` on every declaration
  input of `tests/test_c_parse_decl.das` (a generated copy, as for expressions, that goes when that
  file exports its rows), the scope rows, and the rows whose forms the grammar does not read yet,
  each asserted to differ.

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
  and a type word as a call's argument reach the grammar as tokens, as the RD parser reads them;
- a statement expression's body: a `{` right after a `(` that opens a statement expression (a
  `(` where an operand starts), never a call's, is read by `c_statement` and is the terminal
  `STMT_BODY`.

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
`c_type_name` or `c_statement` counts on from it. The lexer adapter adds, at each token it scans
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

## Declarations in the grammar {#c-lr-decls}

`c_lr_declaration` reads what `c_declaration` reads: `__extension__`s, then a `_Static_assert` or
declaration specifiers and an init-declarator list, and the `;`. The entry pushes a declaration
bracket (`CLrNest.DECL`); while it is on top the lexer adapter maps the tokens itself, in parts:

- specifiers (`spec_token`): storage-class and function-specifier keywords to `STORAGE_KW`, type
  specifiers to `TYPE_KW`, qualifiers to `QUALIFIER`, an identifier the table binds as a typedef
  name to `TYPEDEF_NAME` while no type specifier came before it (so in `T T` and `unsigned T` the
  second word is the declarator), with the RD parser's checks at the token: `with_storage` (C11
  6.7.1p2), `with_specifier`, a parameter's storage class other than `register`, `_Atomic(`, the
  128-bit typedef names and the refused words; the first other token ends them - `expected a
  declaration` with none, the untyped refusal at their first token with no type specifier;
- a declarator (`declarator_token`): `*` with one nesting level, its qualifiers, the name - any
  identifier, typedef name or not, as `declarator` takes it - a `(` that opens a nested declarator
  (`CLrNest.DECL_PAREN`, one level) or a parameter list (`PARAMS_OPEN`), `[` as in a type name;
  where a named declarator must start, any other token is `expected a declarator`;
- after a declarator: `,`, `;`, an asm label (`CLrNest.ASM`), `=` (the initializer is the
  expression path's, its first token one level as `c_assignment` or `init_list` counts it; under
  `typedef` the `=` is `NO_INIT`, no rule takes it, so it is `expected ';'` as the RD parser's
  `take_semi` words it).

Which `(` opens what is decided at the token, as `nested_paren` decides it: in a named declarator a
`(` at the declarator's start is nested; in a parameter's (`either`), only before `*`, `(`, `[`, a
bad byte or an identifier the table does not bind as a typedef name - so in a parameter list `(T)`
is a parameter list and `(x)` a nested declarator. After a direct declarator - its name, a `)` or a
`]` - a `(` opens a parameter list: an old-style identifier list (`CLrNest.IDLIST`) when a named
declarator's `(` is followed by an identifier no typedef binds, else a prototype scope, opened at
the `(` with one nesting level at the token after it unless that is `)`. The grammar therefore needs
no lookahead past a terminal to tell them apart and has no conflict.

A name is bound where `declaration` binds it, right after its init-declarator: the `decl_head`
action (`c_lr_init_declarator`) binds it as a typedef name under `typedef`, else as an ordinary
identifier, and a parameter's action binds its name in the prototype scope. Each runs before the
next identifier is scanned: the token held when they reduce is a `,`, `;`, `=`, `)` or `{`, never an
identifier, so no held token needs the `reclassify` hook. The function declarator's action keeps
the prototype scope's bindings in `prototype_bindings` and closes the scope as `parameters` does
(`c_lr_close_params`, `D_FUNCTION`'s `c` and `d`); its state after `)` is consistent, so the
default reduction closes the scope before the token after `)` is scanned. The `decl_head` action
makes `declaration`'s checks: a function declarator followed by `{` as the first declarator is a
nested function definition refused at the `{` (`decl_body: specs decl_head LBRACE` puts `{` in the
reduction's lookahead), an identifier list is refused at its first name; `on_error` refuses the
identifier list when a token after the declarator is refused before the reduction. The array
checks are `array_context`'s: a declaration's at its declarator (`dtor`), a parameter's at its
parameter (`c_lr_param_array_context`).

Every error is raised through `c_lr_failure`, the RD parser's `failure`: `failed_at` is the token
the RD cursor stands at - the refused lookahead, the end of input when the scan met it
(`CLrLexer.at_end`), an identifier list's first name for its refusal (`c_lr_error_token`) - and
`cut` the constructs complete before it, which `c_parse_prefix` reads. On an error the RD parser
still binds the name of the parameter it was reading and keeps each open prototype scope's
bindings as it unwinds; the lexer adapter holds that name on the parameter list's bracket
(`CLrBracket.name`, cleared by the parameter's action, `c_lr_param_bound`) and the entry closes the
open scopes innermost first the same way (`c_lr_close_scopes`).

`typeof` and `_Alignas` among the specifiers are their own terminals; the `(` after one
(`spec_paren_token`) opens a type name's bracket (`CLrNest.SIZE_TYPE`, the type name read as in
`sizeof`) when one starts after it, else an expression's - `expr` in an assignment slot for
`typeof`, `cond` in a constant slot for `_Alignas`, as `typeof_or_alignas` reads `c_expression` and
`c_constant_expression` - and its `)` closes it back into the specifiers. `_Atomic(` is refused at
the token, as the RD parser refuses it. A `pack` pragma annotation where a specifier may stand is
passed by (`pass_packs`, the RD parser's `pass_pragmas` in `specifiers`): the declaration or
parameter then starts at it (`c_lr_pack_start`), and no `__extension__`, `_Static_assert` or empty
parameter list follows it. Any other annotation is a bad byte. A bad byte where the `;` is expected
is `take_semi`'s error at the missing token's place (`c_lr_semi_error`). An `#embed` byte list that
starts an initializer item is one `EMBED` terminal holding its items, read as `embed_items` reads it
(`embed_token`), in no nesting level.

## Tag specifiers {#c-lr-tags}

A tag specifier's keyword among the specifiers marks the bracket (`CLrBracket.tag`); its next
tokens are read by `tag_token` as `tag_specifier` reads them: attributes right after the keyword and
after the body are `TAG_ATTRIBUTE` (their own terminal, so the grammar never weighs them against a
specifier's `ATTRIBUTE`), any identifier after the keyword is the tag (`TAG_NAME`, typedef name or
not), a `{` opens the body with one level, and its errors - neither tag nor body, an anonymous
record before a bad byte, a bad byte after the body - stand at the RD parser's places. Any other
token ends the specifier and is read as the next specifier. An enum body (`CLrNest.ENUM_BODY`,
`enum_token`) takes any identifier as an enumerator's name, its attributes, `=` opening the value
in a constant slot, `,` (a trailing one before `}`) and `}`; the enumerator's action binds the name
after its value is read (`c_lr_enumerator`), before the token after `,` is scanned, so the name is
ordinary from the next enumerator on and not inside its own value. A record body
(`CLrNest.MEMBERS`, `members_token`) takes `}`, a `;` alone, passes `pack` and `align=`
annotations, refuses the other pragmas at the token, and opens a declaration bracket marked
`member` for each member declaration: specifiers as a type name's (no storage class), named
declarators with no initializer or asm label, a `:` width in a constant slot (alone for an unnamed
bit-field), attributes, and the RD parser's member wording at each error. Member declarators bind
nothing; the body saves and restores the outer declaration's `decl_index` and `idlist_at`.

## Attributes in a declaration {#c-lr-attributes}

An `__attribute__((...))` is one token to the grammar: the lexer adapter reads it whole where a
declaration's bracket is on top (`attribute_token`), as the RD parser's `attribute` reads it - the
tokens to the `)` that balances its first `(` in one `ATTRIBUTE` node, the argument of each
`aligned` and `vector_size` read into `attribute_values` by `c_assignment`, and an attribute that
holds a bad byte or is not closed read by `attribute_list` to clang's first error. Where it stands
decides its terminal, so the grammar has no conflict for it: among the specifiers it is `ATTRIBUTE`
and a `spec`; right after a declarator's `*` or a pointer qualifier, or after such an attribute,
`PTR_ATTRIBUTE`, one of the pointer's qualifiers; elsewhere `ATTRIBUTE` in an `attrs` run - after a
declarator and its asm label (`decl_head`, the init-declarator's `d`), before a declarator after
the first (`init_decls`, ahead of those after it, as `init_declarator`'s `before`), after a
nested declarator's `(` (`D_PAREN`'s `b`) and after a parameter's declarator (`PARAM`'s `c`).
The RD parser binds a parameter's name before it reads the attributes after its declarator, so
those attributes' `aligned`/`vector_size` arguments wait in `CLrLexer.later` and the parameter's
action reads them after it binds the name (`c_lr_param_attribute_values`); when a later attribute
of the run fails first, the waiting arguments are read before its error stands.
`nested_paren` decides a parameter's `(` by the first token past the attributes after it. A
declaration of attributes alone ends at its `;` after `__extension__`, and is the untyped refusal
without it. The arguments of an attribute are read by the RD parser's `c_assignment` and, for a
type-argument attribute, `c_type_name` - the attribute's bridge.

## Wording a refused token {#c-lr-errors}

The hook words the RD parser's `expected <what>, got <token>` at the refused token from the
expected set: an expression when it holds `IDENTIFIER` and `INT_CONSTANT`, a member name when it
holds `IDENTIFIER` alone, a type name when it holds `TYPE_NAME`, `'{' after a parenthesised type
name` when `LBRACE` is all it holds, `';'` when it holds `;`, a string literal when that is all it holds, `'('` when that is all it
holds, else the first closer it holds of `:`, `]`, `}`, `)`, `=`
(where no compound assignment operator is expected), `,`. At a bad byte the text is clang's,
as the RD parser's `fail` words it. The place is the token's file, line and column.
