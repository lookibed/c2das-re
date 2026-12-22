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
  them as one text with no node index in it, so two readings are equal when their texts are. After an
  error it leaves out the binding table, which no reader sees then: `ARCHITECTURE_TREE_DUMP.md#c-tree-dump`;
- so the C-IR built from it (`docs/c-ir-spec.md`), but for `producer`
  (`ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch`).

## Diagnostics

The first error, its text, its place and where the cursor is left, and the refusal of a construct by
name, are `ARCHITECTURE_PARSER.md#c-parser-errors`; a refusal held to the unit's end and the constructs
Dumper C reads again after an error are `ARCHITECTURE_COMPILE_DIAGS.md#c-first-error`. All of it is
output: equal for every backend, the second reading, which the same backend makes, included.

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

Inputs on which a backend does not keep the contract, each a defect.

`LR` differs from `RD`, on inputs no A/B corpus holds:

| Input | `RD` | `LR` | clang |
|---|---|---|---|
| `int f(a, b) )`, and with `f(a)`, `(f(a))`, `(f)(a)` or `f(a, b)[3]` before the `)` | error at the last `)` | error at the identifier list | at the last `)` |
| `int f(a, b)[3]` at the end of input | 1:15 | 1:7 | 1:15 |
| `int f(a)(b) )` | 1:10 | 1:7 | 1:13 |
| `typedef int f(void) { return 0; }` | after the error `f` is a typedef name | `f` is unbound | the same error |
| `int a[__attribute__((unused)) 3];` | 1:6, a qualifier refused | 1:7, clang's text | 1:7 |

Both backends read alike and accept what clang refuses:

- at file scope: `extern int a; extern long a;`, `typedef int F(void); typedef int F();`,
  `int a = 1; int a = 2;`, `register int a;`;
- `struct S { int a; int a; };`, `break` outside a loop, one label defined twice;
- an attribute that fits no such place: `__attribute__((unused));` as a statement, `L:
  __attribute__((musttail)) return h(a);`;
- `int g(a) enum { E } a; { return E; }`, whose body does not see `E` in clang;
- in a block: a second declaration of a name through `__typeof__(1+1)`; `F a[2];` of a function type
  `F`; `int f(void) = 1;`; `static int g(void);`; `extern int x; extern int x[];`;
  `extern _Thread_local int a; extern int a;`; `extern int a = 1;`.

Both backends read alike and refuse at another place, or with another text, than clang:

- an error at a token of a macro's argument stands at the macro's name;
- `f(int x) {}` is `expected a declaration` where clang names the missing type; `_Noreturn f(int restrict
  x) {}` is the missing type where clang refuses the `restrict`;
- in a block: `int k; __typeof__(*fp) k @` stands at the `@`, not at the second `k`;
  `int a; _Alignas(8) int a;` at the second `a`, not at the first; `void f(int x) { long x; }` lacks
  clang's two types; `extern int s; static int s;` under a file-scope `static int s;` is `static
  declaration of 's' follows non-static declaration`, in clang `non-extern declaration of 's' follows
  extern declaration`;
- `int f(a) int a; int b @` is `expected a name of the identifier list` where clang says `parameter named
  'b' is missing`.

Both backends read alike and refuse what clang takes:

- the constructs refused by name (`ARCHITECTURE_PARSER.md#c-parser-errors`), as the contract asks;
- a `[[...]]` attribute;
- `__attribute__((...))` before a statement, as in `__attribute__((musttail)) return h(a);`: before a
  keyword's statement, a block or an expression, after `case 1:` too. The attributes of a null statement
  (`__attribute__((fallthrough));`), of a declaration and right after a named label are taken.

The A/B lane opens a unit without the target entries Dumper C sets (`compare/parse/parser_ab.das`), for
both backends alike.
