# The thin LR mode: a grammar that decides, an adapter that classifies

Companion of `ARCHITECTURE_GRAMMAR.md`. `c_thin_grammar.das` over `c_thin.das` is a second LR reader of C, beside the
one of `c_grammar.das`, which stays Dumper C's LR backend. No flag selects it and it is no `CParserKind`: only
`tests/test_c_thin.das` calls its entries. It exists because the old adapter tells the grammar which construct is open, by
a stack of brackets; here the grammar's own states know that, and the adapter knows only what a word means.

- `c_thin.das` - the adapter and the helpers the actions call. It takes from `c_lr.das` the terminals, the token and the
  helpers over the parser's state (`CParser`); its lexer record has no bracket, so a helper over `CLrLexer` does not
  compile here, and an overload of the same name takes that helper's place.
- `c_thin_grammar.das` - the `[bison]` grammar and its entries. It requires no `c_grammar.das`: a program that holds one
  grammar compiles under the bound `tests/test_frontend_grammar_peak.das` (repo root) sets, and two leave little under it.

## Repeated helpers {#c-thin-repeats}

`c_thin.das` repeats fifteen helpers of `c_lr.das`:

- three that are private there, under names of their own: `thin_specifier` (`with_specifier`, with its table `SPEC_SETS`),
  `thin_storage` (`with_storage`) and `thin_refused` (`refused_word`). Each returns the same for the same arguments.
- twelve that take the lexer record, as overloads of the same name over `CThinLexer`: `c_lr_declarator_level`,
  `c_lr_group_mark`, `c_lr_group`, `c_lr_params_scope`, `c_lr_function`, `c_lr_array_open`, `c_lr_array_end`,
  `c_lr_specs_word`, `c_lr_specs_node`, `c_lr_typedef_specifier`, `c_lr_typedef_decl` and `c_lr_init_declarator`. In the
  class a construct read through them has the tree, scopes and levels it has through the old ones; they keep no bracket.
  Two also do a step the old adapter's scan does: `c_lr_specs_node` checks that the type specifier combines with those
  before it, and `c_lr_array_open` counts the level of the array's size.

`tests/test_c_thin.das` holds the specifier helpers to the old ones over every specifier set a list can reach, and the
refused words to the RD parser's.

## The class {#c-thin-class}

The mode reads expressions and file-scope declarations: specifiers of keywords, typedef names, tag references, `typeof`
and `_Atomic(...)`; declarators; expression initializers; `_Static_assert`; `__extension__`. In that class its tree, tables
and cursor are the RD parser's. Every other construct is refused with `<construct> is not parsed`, and no tree:

- a `{`, by the rule that takes it: `block_open`, `record_body`, `enum_body`, `init_list`; and the first name of an
  old-style parameter list, by `idlist`;
- an attribute, `_Alignas`, asm and a pragma that leaves a token, by the scan from the token alone (`outside_word`),
  with the words the RD parser refuses; `#embed` and any other pragma by the unit's entry;
- `[[`, two tokens, by a rule where a declaration or an array declarator starts; elsewhere it is the driver's error. The
  RD parser takes it nowhere.

`_Alignas` is out because the RD parser takes it after some `(` and not after others, which no word class tells. An
in-class input with an error is refused where the RD parser refuses it, in the driver's words, not clang's.

The statement rules stand behind the refused `{`. A label there is a rule, `member_name COLON` before a statement, a
declaration or a block's `}`, so no terminal of the adapter's names one. A statement's first operand opens its level
late (`first_expr`), since a word is a label or an operand until the token after it, and a block's `__extension__`
starts an expression only, since the rules cannot yet tell the declaration it may start. The one conflict declared is
the dangling `else`.

## Words and scopes {#c-thin-scan}

`c_thin_scan` hands every token on as it is but a word, which is `TYPEDEF_NAME` where the scopes bind it as one and
`IDENTIFIER` elsewhere. That is right with no word re-decided after an action, because every action that changes a
scope runs before the next word is scanned or while no word is held:

- a declarator's name binds as `decl_head` reduces, on the `,`, `=`, `;` or `{` after it (C11 6.2.1p7);
- a parameter's binds as `param` reduces, on the `,` or `)` after its declarator, so its own array size still reads the
  outer meaning and the next parameter the new one;
- a parameter list's scope opens at `popen`, on the list's first token, and a scope just opened changes no word; it
  closes as the declarator's rule ends at its `)`, a state that reduces with no token read (`consistent`).

Which meaning a type word has among specifiers is the grammar's: after a type specifier it is the declared name.

## Entries {#c-thin-entries}

An entry's lead terminal picks the start rule, as in the old grammar. The unit is read one external declaration at a
time. After an error the entry closes the scopes the read left open and leaves the cursor at the end.

## Levels {#c-thin-levels}

Both of the RD parser's bounds hold with its text at its token. The tree depth is `c_lr_node`'s. The 256 nesting levels are
`CParser.depth`, entered by empty rules where the RD parser enters them, and left by the actions that end the constructs.
Which rule stands at a place says how many levels open and which token a refusal names; no action looks at a token's
kind for it, only at the held token's index, and the driver's `consistent` reductions fix what that token is:

- `level` - one level at the held token: the operand's or type name's first, where the state reads a token to choose a
  rule, or a prefix operator just read, or an entry's lead, which has the index of the token after it;
- `level_next` - one level at the token after the held one: the state has this one reduction, so it runs before the
  operand's or type name's first token is read (after `,`, `:`, `[`, an assignment operator, `typeof (`, a builtin's `(`);
- `cast_level` - two levels, for a parenthesised type name that a cast or a compound literal starts with: the cast's at
  the token before the held one, which the rule says is its `(`, and the type name's at the held one.

`assign_next` and `expr_next` are `assign` and `expr` after `level_next`. `tests/test_c_thin.das` checks over the tables
that each of these rules stands only in states of its kind.

The operand of `sizeof`, `_Alignof` and `__alignof__` is a rule of its own, `sized`: a compound literal there opens no
cast's level in the RD parser, and in the state after `sizeof (` the literal's empty rule and the type operand's would
conflict if they differed. `sized_postfix` therefore repeats the postfix operators over a literal with one level.
