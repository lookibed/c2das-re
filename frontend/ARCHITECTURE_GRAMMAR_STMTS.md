# The LR statement grammar: scopes, declarations, asm, attributes

Companion of `ARCHITECTURE_GRAMMAR.md` (`ARCHITECTURE_GRAMMAR.md#c-lr-statements`): the statement constructs whose reading
changes how a later token is classified, and the ones read in the lexer adapter beside the grammar.

## Statement scopes {#c-lr-statement-scopes}

The RD parser opens a scope at a compound statement's `{` (`compound`), at `if`, `switch`, `while`,
`do` and `for` (`if_statement`, `switch_or_while`, `do_statement`, `for_statement`), and one more
around each substatement (`secondary`); an `else if` chain is one `if_statement` loop whose `if`s each
open a scope and whose `else if` opens no substatement scope. A scope that closes too late or too
early changes the next token's class - a typedef name declared in it, or an enumerator or ordinary
name in it hiding a typedef name - so each scope action runs at scan time, before the token after it
is classified, never in a reduction (a reduction runs only after the driver holds the next token).

- `{` and `}` of a block: `block_brace` at the brace's scan. A statement expression's `{` (right
  after a `(` the lexer reads as `CLrNest.STMT`) opens a block the same way; the declaration state
  outside it (`decl_index`, `idlist_at`, `decl_floor`, `decl_typedef`) rides in the block's
  bracket and is restored at its `}`. A `{` after a `)` that closes a parenthesized type name no
  `if`, `while`, `for` or `switch` opened is a compound literal's (`literal_brace`): it opens an
  initializer bracket, never a block, so a GNU `name:` designator inside it is no label.
- The block's item start in a function body (`CParser.items`, the cut's start at an error) is the
  one block-close effect that waits: the scan of `}` only marks it due (`item_due`), and the next
  scan drops it (`item_closed`) - the driver has shifted the `}` by then. The scope, the nesting,
  `body_at` and the floating-point state close at the `}`'s scan, because the token after it is
  classified in the outer scope; the item start is read by nothing a scan classifies, only by an
  error's cut, and an error raised while `}` is the lookahead - the grammar refusing it, or a
  reduction it triggers (`c_lr_loop_checked`) - stands inside the block, where the RD parser's
  `compound` still holds that item. An error clears it with the rest (`c_lr_close_scopes`).
- Selection and iteration statements: `statement_start` pushes a `CLrFrame` and opens the
  statement's scope at the keyword's scan (not at the `while` of a `do`'s tail); `frame_body` opens
  the substatement's scope and one level at the substatement's first token - after the head's `)`,
  after `do`, after `else` (none when `if` follows `else`); `statement_done` runs at the scan of the
  `;` or `}` that ends a statement among statements and closes, for every frame whose substatement
  ended there, the substatement's scope and the statement's own, innermost first - an `if` whose
  next token is `else` keeps its scope for the `else` branch, a `do` keeps its scope until the `;`
  after `while (...)`. A frame's `level` is the bracket count at its keyword, so a `;` inside a
  nested block or a `for` head ends no frame.
- Declarations: a block item that the RD parser's `declaration_starts` takes as a declaration
  (`declaration_due`) gets a `DECL_START` handed before its first token and a declaration bracket
  pushed (`declaration_item`); a `for`'s first clause the same, its bracket marked `for_init`
  (`expected ';' in 'for' statement specifier`, and `c_lr_for_storage`'s check of the storage
  class at the clause's reduction, before the condition is read). Each declarator binds at
  `decl_head`'s reduction, whose lookahead is the `=`, `,` or `;` after it - before any token
  after that is scanned - as the RD parser binds right after the declarator. A label run keeps
  the block-item state of the statement start before it (`chain_item`, `label_end`,
  `label_attr_at`), so a declaration or a `}` after labels is read only in a block, as the RD
  parser's `statement(in_block)` allows; the `}` after such labels is handed `ITEM_END` before it.
- Levels: a substatement and a block enter one level each, as `secondary` and `compound` enter; an
  expression where a statement reads one - a statement's start, a `return`'s value, a `for` clause
  - gets the slot that enters `c_assignment`'s level (`statement_slot`, `statement_begins`), left by
  `assign`'s reduction.
- On an error the scopes the parse left open are closed by `c_lr_close_scopes`; statement scopes
  (open blocks, frames and their substatements) are closed without keeping their bindings, a
  prototype scope keeps them as the RD parser's `parameters` does.

Rows that check each moment: a typedef declared in a block and used in the next statement and after
the block, in an `if` body, in a `for` body and head, in a `do` body, in a `switch` body, in a
statement expression; a label named like a typedef name before a declaration; an enumerator
declared in an `if` condition seen in its `else` branch and not after the statement.

## Asm statements, statement and label attributes {#c-lr-statement-attributes}

- An `__attribute__` where a statement starts that the RD parser does not take as a declaration's
  start is read whole (`read_attribute`) into an `ATTRIBUTE` token; the run before `;` is a null
  statement carrying them, as `unlabeled` reads it. The attributes right after a named label's `:`
  are `LABEL_ATTRIBUTE` tokens and belong to the label, as `label_at` reads them; `case` and
  `default` take none.
- `asm` where a statement starts begins an asm statement: `volatile`, `inline` and `goto` right after
  it are `ASM_QUAL` (a repeated one is `expected '('` at it, `c_lr_asm_qualifier`); the `:`s at the
  asm's own bracket count are counted, and the fourth of an `asm goto` is `LABELS_COLON` - after it
  the label names; any other fourth `:` is a syntax error at it, `expected ')'`, as `asm_statement`
  words it. A wide or Unicode literal is `cannot use ... string literal in 'asm'` at the token after
  it (`c_lr_asm_literal`); `asm goto` read whole holds its refusal for the unit's end, as
  `refuse_later` does, set at the first `goto`.
- `goto *expr;` is read whole, then refused at the `*`.

## Pragma annotations at a statement's place {#c-lr-statement-pragmas}

The preprocessor leaves a pragma clang's parser takes as an annotation token (`CTok.UNKNOWN` with
its `annot`). Where a statement starts (`statement_due`: the entry's first token, a compound
statement's first item and each item after it, a substatement, after a label), `statement_pragmas`
passes the run of `pack`, `align=` and `ms_struct` annotations before the scan reads the statement,
as the RD parser's `statement_pragmas` and `compound`'s `pass_pragmas` do, and records where the run
ends (`pass_end`) and the token before it (`pass_prev`, `pass_label` when a label came first):
`prev_kind` reads that token as the one before the statement, so the passed run is invisible to
every check that looks one token back - a label's end, a declaration's start, a block's brace, the
nesting slot. The entry's first token moves past a run at the entry. A floating-point annotation at a
statement's place past a compound statement's start is clang's `'#pragma <name>' can only appear at
file scope or at the start of a compound statement` at it (`misplaced_pragma`, the RD parser's
words). A passed run right before a block's `}` after a label is clang's `expected statement` at the
`}`. An annotation anywhere else reaches the grammar as a kind no state takes, so an expression's
place gives clang's `expected expression`.

At a compound statement's start - the first scan after its `{` (`fp_due`) - `compound_pragmas`
passes the run of pack, floating-point, `align=` and `ms_struct` annotations, acting on each
floating-point one as the RD parser's `fp_act` does (`float_control_act`, `stdc_act`,
`clang_fp_act`, clang's error at the first it refuses), then keeps the options in force for the `{`
(`fp_at`, a new `fp_states` entry once a pragma changed them), as `fp_mark` does. The block bracket
holds the options outside it and its `}` restores them; on a failure the outermost open block's
are restored (`c_lr_close_scopes`), as each `compound` the RD parser unwinds restores its own.
Loop hints at a statement's place are read by `loop_hints` as the RD parser reads them: a hint's
operand error at its column, each count an expression read by the LR constant-expression entry
through `c_lr_constant_at` (an inner parser over the RD parser's state, as attribute arguments are
read) to the hint's end, its node in `hint_values`; then `expected statement` before a `}`, clang's
error when no `for`, `while` or `do` follows, and the loop keyed in `hinted_loops` (counts the
builder checks) or, when the options disagree, `hint_conflicts`, whose error the loop's own
reduction raises once the loop is read (`c_lr_loop_checked`), with the cursor after the loop.

## Conflicts {#c-lr-statement-conflicts}

The statement rules add no conflict but the dangling `else` (shifted - `ARCHITECTURE_GRAMMAR.md#c-lr-statements`);
with the unit's four (`ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-unit-conflicts`) `expected = 5`, `expected_rr = 0`. The virtual tokens make each choice a one-token decision: `DECL_START` before a
declaration item (a type word, a storage class or an attribute run never starts an expression
statement there), `ITEM_END` before a `}` that ends a label run, `LABEL_ATTRIBUTE` against a null
statement's `ATTRIBUTE`, `LABELS_COLON` against a section's `:`; an empty operand or clobber list
reduces on `:` or `)`, which no operand starts with; a statement expression's `{` after `(` starts
nothing else in the expression grammar (a compound literal's `{` follows `)`).
