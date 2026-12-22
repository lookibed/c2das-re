# frontend Architecture - the parser contract

Read `ARCHITECTURE_COMMON.md` (repo root) first - its contract binds this document. Companion of
`ARCHITECTURE.md`. It states what a parser backend is given, what it gives back and what proves it,
and names the document that specifies each part; it repeats none of them.

A parser backend is a value of `CParserKind` (`c_ir.das`): a function that reads a unit from the C
tokens in a `CParser` and leaves the tree, the side tables and the cursor or the error there. `RD` is
the recursive-descent parser (`c_parser.das`, `c_unit`), `LR` the table-driven LR grammar
(`c_grammar.das`, `c_lr_unit_of`). Everything before a backend and everything after it is one code,
so nothing outside it knows which one ran but the C-IR's `producer`.

File charter: `tests/test_parser_contract.das` - the contract's test, one set of rows and one
expectation a row for every value of `CParserKind`; a row that names one backend never lands there.

## Input

The input is the C tokens after the preprocessor, `CParser.unit.toks`: directives acted on, macros
expanded, pp-tokens converted. It is not the pp-token stream dasFlex lexes (`PpTok`, `pp_lexer.das`),
which only the preprocessor reads.

- The token classes are `CTok` (`c_tokens.das`), the one list of them; a token's fields are `CToken`
  beside it. Spelling, places, keywords and numbers: `ARCHITECTURE_PARSER.md#c-tokens`.
- A pragma the parser acts on is an annotation token, `CTok.UNKNOWN` with `CToken.annot`:
  `ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-annotations`.
- An identifier is `CTok.IDENTIFIER` whether or not it names a type. The backend asks `c_is_typedef`
  as it reads, against the scopes its own reading opens: `ARCHITECTURE_PARSER.md#c-typedef-table`.
- A backend's own token kinds are private to it. The LR grammar's are `CLrTok`, made from `CTok` by
  its adapter, which hands no type name and no statement expression over whole:
  `ARCHITECTURE_GRAMMAR.md#c-lr-lexer`.

A backend reads the token array and does not change it.

## Output

The output is equal for every backend, field by field:

- the tree: `CNodeRec` and the roles of its fields, `NODE_FORMS` (`c_ast.das`,
  `ARCHITECTURE_PARSER.md#c-ast`). The order the nodes are made in is free;
- the side tables of `CParser`, the typedef-name table and the end cursor. `c_reading_dump` writes
  all of it as one text with no node index in it, so two readings are equal when their texts are:
  `ARCHITECTURE_TREE_DUMP.md#c-tree-dump`;
- so the C-IR built from it (`docs/c-ir-spec.md`), but for `producer`
  (`ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch`).

## Diagnostics

A backend stops at its first error: `failed` set, `err` one `file:line:col: text`, the cursor on the
last token. The place is that of clang's first error, and the text is clang's or `expected <what>, got
<token>`. A construct clang takes and the parser does not is refused as `<construct> is not parsed` at
its token, never read as something else (`ARCHITECTURE_PARSER.md#c-parser-errors`). A refusal held to
the unit's end gives way to a later error. After an error Dumper C reads the constructs complete
before it again, by the same backend (`ARCHITECTURE_COMPILE_DIAGS.md#c-first-error`), so that second
reading is output too.

## What proves a backend

Two backends that agree can both be wrong about C, so the proof has both kinds of check:

| Check | Compared with | Reads |
|---|---|---|
| `tests/test_parser_contract.das` | pinned tokens, readings, errors and refusals, clang's answer in each row | every `CParserKind` |
| the parse oracle's fixtures, `compare/tests/test_parse_oracle.das` | clang's tree: structure, places, declared types | every `CParserKind` |
| the parser A/B lane, `scripts/preflight.sh --only parser-ab` | the other backend's reading, over every corpus; 0 units differ | `RD` and `LR` |

The oracle's command line reads its corpora with `RD`; the A/B lane carries that answer to `LR`.

## Adding a backend

A backend is one function over an opened `CParser` that returns the unit's node, as `c_unit` does. It
is reached through one switch: a value of `CParserKind` and its arm in `c_unit_by`, which reads the
unit and the prefix alike. `c_parser_named` gives the value its name in `C2DAS_PARSER` and
`c_ir_producer` its name in the C-IR, which it takes from `CParser.read_by_lr`, a flag that tells two
backends apart. The contract test and the oracle's fixtures read a new value with no edit, since both
walk the enum; the A/B lane's `ab_read` takes a flag for its two sides.

## Known exceptions

Inputs on which a backend does not keep the contract. `R` is a line of the project's findings
registry, `Q` a row of its fix queue.

`LR` differs from `RD`, on inputs no A/B corpus holds:

| Row | Input | `RD` | `LR` | clang |
|---|---|---|---|---|
| R34 | `int f(a, b) )`, also after `f(a)`, `(f(a))`, `(f)(a)`, `f(a, b)[3]` | the `)` | the identifier list | the `)` |
| R34 | `int f(a, b)[3]` at the end of input | 1:15 | 1:7 | 1:15 |
| R34 | `int f(a)(b) )` | 1:10 | 1:7 | 1:13 |
| R34 | `typedef int f(void) { return 0; }` | `f` bound after the error | `f` not bound | same error |
| R35 | `int a[__attribute__((unused)) 3];` | 1:6, a qualifier refused | 1:7, clang's text | 1:7 |

Both backends read alike and differ from clang:

| Row | Input |
|---|---|
| R35, R34 | a redeclaration of another type, a second definition of an object: accepted |
| R36 | a duplicate member or label, `break` outside a loop, `register` at file scope: accepted |
| R60, R908 | an error at a macro's argument stands at the macro's name |
| R163 | a definition with no type specifier: text or place |
| R859 | an old-style list's enumerator used in the body: accepted |
| R893 to R909 | block-scope redeclarations through `typeof`, linkage, thread storage, `_Alignas` and initializers; `[[...]]` |
| Q182 | GNU forms clang takes (`__int128`, `&&label`, `__real__`, `__label__`, a statement attribute): refused |

Q231: the A/B lane opens a unit without the target entries Dumper C sets, for both backends alike.
