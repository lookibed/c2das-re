# The LR unit grammar: external declarations and function definitions

Companion of `ARCHITECTURE_GRAMMAR.md` (`ARCHITECTURE_GRAMMAR.md#c-lr-statements`): how `c_lr_unit`
reads a translation unit as the RD parser's `c_unit` reads it, and how a definition's parameters
reach its body's scope before the body's first token is classified.

## The unit {#c-lr-unit}

`c_lr_unit` loops over the external declarations to the end of input, as `c_unit` does: each turn
records the declaration's first token (`decl_start`), passes the pragma annotations clang's parser
takes at file scope (`c_lr_file_pragmas`: pack, `align=`, `ms_struct`, and floating-point ones acted
on at file scope - `float_control`'s push and pop taken, clang's error at the first it refuses),
keeps the options in force for the declaration's first token (`c_lr_fp_mark`, the RD parser's
`fp_mark`), then past any `__extension__`s takes a `;` alone (no node), reads a file-scope asm whole
and refuses it (`c_lr_file_scope_asm`: clang's errors in it first, as `file_scope_asm` reads it), or
hands the declaration to the declaration entry at file scope (`lr_entry`'s `file_place`, which
marks the declaration's bracket `file`). The first error ends the loop; `c_expect_end` then raises
the refusal a read-whole construct held. The result is a `unit` node over the list.

A declaration at file scope differs from a block's only where the RD parser's `CPlace.FILE` makes it
differ: a declaration of attributes alone with no `__extension__` (`specs_end`), the words of a
missing `;` at a bad byte (`after top level declarator`, `c_lr_semi_error`), and a function body or
an old-style declaration list after the first declarator (`#c-lr-definitions`). A bad byte right
after an external declaration's first declarator that ends in `)` is the terminal `BAD_BODY`, whose
only place is after `decl_head`, so the declarator reduces and its action words the error: clang's
`expected function body after function declarator` when the declarator is the RD parser's
definition shape (`starts_definition`: a function declarator at the name, no asm label), else the
missing `;`.

## Function definitions {#c-lr-definitions}

`declaration: specs decl_head compound` is a definition; `specs decl_head old_decls compound` one
with an old-style declaration list. The `decl_head` action (`c_lr_init_declarator`) decides, as
`starts_definition` does, on the token after the declarator - its reduction's lookahead:

- `{` after the first declarator of an external declaration, a function declarator at the name
  whose only identifier list is its own, no asm label, no `typedef`: the name is bound in the
  scope around it, then, still inside the action and so before the token after `{` is scanned,
  `definition_open` makes the RD parser's `definition` and `compound` moves - `[*]` in a parameter
  refused (`unbound_stars`) - after the name's redefinition check, which an identifier list's definition makes here, once
  its declaration list is read (`old_style_redeclared`) - the parameter scope opened, every name the declarator's own prototype
  scope bound bound again in it (`c_parameters_declare` over `prototype_bindings`, the run of the
  function declarator `c_name_function` names - for `int (*f(int T))(int U)` the list with `T`),
  `body_at` set, the declaration's bracket replaced by the body's `BLOCK` bracket (`fn`) and its
  level - its scope the parameter scope, as C11 6.2.1p4 makes the outermost block's - the body's
  first item kept in `items`. The body's first token is classified in that scope: a parameter
  shadowing a typedef name is an ordinary identifier there. The body's `}` (`block_brace`) closes
  the parameter scope and clears `body_at`.
- The same `{` anywhere but an external declaration is the nested-definition refusal; any other
  declarator before `{` is `expected ';'` at it.
- An old-style list: `old_style_due` marks the token after an external declaration's first
  declarator whose identifier list closed right before it, no group of the declarator left open (`group_open`) - any token but `;`, `,`, `=`, `{`, an asm
  label, an attribute, a suffix or a bad byte - as the list's first (`kr_at`), scanned before the
  declarator reduces. A token the list takes (a specifier word, a typedef name) is
  handed on as its word class or itself under the file declaration's bracket, and the `decl_head`
  action (`old_style_open`) replaces that bracket by one marked `old_style` with the token's
  specifier state; any other token is handed on as that bracket's list start gives it - a refused
  word's stop, else a kind no terminal has - which the driver refuses before the reduce,
  `c_lr_on_error` reading the old-style bracket in the file one's place (`old_style_pending`), the end
  of input too. `__extension__` is no token the list takes - clang ends the list at it as at a bad byte: as the
  list's first `c_lr_on_error` words `expected function body after function declarator` at it, before the
  declarator's checks (`old_style_bad_due`). The old-style bracket reads its specifiers as a
  parameter's (`register` the only storage class, no `_Static_assert`, a `;` after the specifiers
  `declaration does not declare a parameter`, given by the grammar's `old_decl` action at its first specifier
  (`c_lr_old_decl`), no initializer). Its refused words come in the RD parser's order (`old_style_word`): a storage
  class or `_Thread_local` is kept in its bracket (`CLrBracket.word`) and refused when the specifiers end - the
  grammar's `dspecs` or `untyped_head` action (`c_lr_old_style_specs_end`), a bad byte right after a specifier as a
  parameter's, else `c_lr_on_error` (`old_style_word_due`); an `inline` or `_Noreturn` in `kr_word`, which outlives the
  bracket's pop at a `;`, refused at the first declarator's `decl_head` (`old_style_declarator`; the `dtor` array
  checks wait for it) or by `c_lr_on_error` where that declarator could end. `old_style_open` opens the parameter
  scope and records the function declarator in `CLrLexer.kr_f` - semantic state the grammar's actions keep, as
  `decl_specs` is: the `decl_head` action sets it, `kr_open` (`c_lr_kr_open`) and the entry clear it, and the list's
  actions read it for the identifier list each declarator types and the body's check; the `decl_head` action gives clang's identifier-list error when the declarator is no definition. Each list declarator types its name in the identifier list once, a name the parameter scope binds already refused as
  the RD parser refuses it (`old_style_declarator`), and binds it in the parameter scope; its array checks are a parameter's
  (`c_lr_dtor_context`). An asm label after a list declarator is a kind no terminal has
  (`declarator_token`); it, any other token the grammar refuses right after a list declarator, and the end of input
  outside a prefix are refused before the declarator reduces, while the RD parser makes the declarator's checks before
  it wants the `;`. So where the declarator is complete - its name read (`kr_name`, which `c_lr_untyped_name` keeps), no
  group open, a `;` expected (`old_style_declarator_ended`) - `c_lr_on_error` answers the refused token as that `;`:
  the declarator reduces, its actions make the checks (the array checks, the refused word, the name typed in the
  identifier list once), and once they pass `old_style_declarator_refused` gives the RD parser's missing `;` at the held
  token; clang never reads the label. A `=` there is an initializer's to the grammar, so the declarator reduces
  before it and its action, with no `;` or `,` next (`old_style_declarator_follows`), makes the same checks and gives
  the same missing `;`. The list's first declaration follows the grammar's empty `kr_start`, reduced with its first token held:
  after a declarator that opened no identifier list (`kr_f`, `idlist_at`) a typedef name there starts no list,
  refused as the RD parser's missing `;` (`c_lr_kr_start`, `ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi`). With the list's last `;` scanned, the scan hands a `{` on as itself and a bad byte as any next token is: the grammar's
  empty `kr_open` before the body, reduced with that `{` held, checks that
  every name of the identifier list is typed (`listed_typed`), reopens the parameter scope with the identifier list's
  names alone bound, as the RD parser does (`c_old_style_rescope`, `ARCHITECTURE_PARSER.md#c-definitions`), so the
  body's first token is classified without the list's enumerators, and opens the body (`c_lr_kr_open`,
  `definition_open`, as a prototype definition's `decl_head` action does at its `{`); the grammar refuses a bad
  byte or `__extension__`, and `c_lr_on_error` words clang's implicit-int error or `expected function body after
  function declarator` (`old_style_bad_due`). An attribute gets the next declaration's bracket pushed by the scan (`old_style_bracket`),
  which reads it whole under it; at the end of input, which no `kr_mark` reduces before, the scan marks
  it as the next declaration's first (`kr_at`) and `c_lr_on_error` reads the bracket (`old_style_pending`).
  Any other token is the next declaration's first: handed on as the list's first is, its bracket pushed by
  the grammar's empty `kr_mark` before it (`c_lr_kr_mark`), or read by `c_lr_on_error` while it is refused.

On an error the scopes left open close (`c_lr_close_scopes`): a body's parameter scope is a
statement scope, an open old-style list's parameter scope too; `body_at` and `items` take the
values the RD parser leaves - `body_at` the end of input when the error stood in an old-style list
or before the body, -1 inside the body. Inside a body `items` holds, per open compound statement,
its current item's first token (`body_item`: a statement start after `{`, `;` or `}` at the
block's own level with no selection or iteration statement open there), so `cut` is the RD parser's;
a loop's hint-conflict error moves the item to the loop's end (`c_lr_loop_checked`), as
`loop_checked` does.

## Conflicts {#c-lr-unit-conflicts}

The unit adds four shift/reduce conflicts, all on `ATTRIBUTE` after a declarator - `dtor`,
`dtor asm_label`, `dtor attrs`, `dtor asm_label attrs` - between reading it as the declarator's
attribute (shift) and reducing `decl_head` so an old-style declaration starts with it. The shift
is the RD parser's reading: `init_declarator` takes every attribute after a declarator before
`starts_definition` looks at the next token, so an old-style list never starts with an attribute
the declarator could take. With the dangling `else`, `expected = 5`, `expected_rr = 0`.

## The parser switch {#c-parser-switch}

`C2DAS_PARSER` names the parser Dumper C reads a unit with: unset, empty or `rd` the
recursive-descent parser (`c_unit`), `lr` the LR grammar (`c_lr_unit`); any other value is an error
naming the value and the two it takes, Dumper C's error before anything is read - never a silent
fallback. `c_parser_named` (`c_ir.das`) is the one reader of the variable: `dumper_c_tu` calls it
once per unit and hands the parser it names to both reads - the unit (`c_unit_by`) and, after a
parse error, the prefix `c_ir_unit_error` reads again (`c_parse_prefix`, each prefix read by the
same parser) - so the two reads cannot disagree. The C-IR says which parser read its unit: its
producer (`c_ir_producer`) is `C_IR_PRODUCER` for the RD parser and `C_IR_PRODUCER / lr` for the LR
grammar, taken from the read that ran (`CParser.read_by_lr`, set by `c_unit` and `c_lr_unit_of`),
not from the variable - a field `cir_diff` leaves out, so a test asserts the parser that ran. `c_lr_unit_of` runs the LR grammar over an RD
parser already opened: the `CParser` moves into an LR parser's lexer for the read and back after
it, so the caller's tree, side tables, cursor and error are where `c_unit` leaves them. Under a
prefix (`CParser.prefix`) the unit entry reads what `c_unit` reads there (`ARCHITECTURE_GRAMMAR.md#c-lr-prefix`).
