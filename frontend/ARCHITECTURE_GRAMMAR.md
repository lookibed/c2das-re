# frontend Architecture - the tree dump

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. Companion of
`ARCHITECTURE.md` (its file charters continue here) and `ARCHITECTURE_PARSER.md` (the tree).

## File charters {#c-grammar-charters}

- `c_dump.das` - the complete tree dump (`#c-tree-dump`). No parsing; requires `c_ast.das` only.
- `tests/test_c_dump.das` - the dump's order independence and completeness.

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
