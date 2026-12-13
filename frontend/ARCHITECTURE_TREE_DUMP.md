# frontend Architecture - the tree dump

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. Companion of
`ARCHITECTURE_GRAMMAR.md` (whose file charters name `c_dump.das`): the text `c_dump.das` writes of a parse
tree and of the parser's side tables, by which the tests compare the LR grammar's reading with the
recursive-descent parser's.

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
