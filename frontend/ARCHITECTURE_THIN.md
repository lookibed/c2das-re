# The thin LR mode: a grammar that decides, an adapter that classifies

Companion of `ARCHITECTURE_GRAMMAR.md`. `c_thin_grammar.das` over `c_thin.das` is a second LR reader of C, beside the
one of `c_grammar.das`, which stays Dumper C's LR backend. No flag selects it and it is no `CParserKind`: only
`tests/test_c_thin.das` and `tests/test_c_thin_errors.das` call its entries. It exists because the old adapter tells the
grammar which construct is open, by a stack of brackets; here the grammar's own states know that, and the adapter
knows only what a word means.

- `c_thin.das` - the adapter and the helpers the actions call. It takes from `c_lr.das` the terminals, the token and the
  helpers over the parser's state (`CParser`); its lexer record has no bracket, so a helper over `CLrLexer` does not
  compile here, and an overload of the same name takes that helper's place.
- `c_thin_errors.das` - the driver's `on_error` hook: the RD parser's words for a token the tables refuse
  (`#c-thin-errors`).
- `c_thin_grammar.das` - the `[bison]` grammar and its entries. It requires no `c_grammar.das`: a program that holds one
  grammar compiles under the bound `tests/test_frontend_grammar_peak.das` (repo root) sets, and two leave little under it.

## Repeated helpers {#c-thin-repeats}

`c_thin.das` repeats sixteen helpers of `c_lr.das`:

- four that are private there, under names of their own: `thin_specifier` (`with_specifier`, with its table `SPEC_SETS`),
  `thin_storage` (`with_storage`), `thin_refused` (`refused_word`) and `thin_bound_params` (`unbound_stars`). Each returns
  the same for the same arguments.
- twelve that take the lexer record, as overloads of the same name over `CThinLexer`: `c_lr_declarator_level`,
  `c_lr_group_mark`, `c_lr_group`, `c_lr_params_scope`, `c_lr_function`, `c_lr_array_open`, `c_lr_array_end`,
  `c_lr_specs_word`, `c_lr_specs_node`, `c_lr_typedef_specifier`, `c_lr_typedef_decl` and `c_lr_init_declarator`. In the
  class a construct read through them has the tree, scopes and levels it has through the old ones; they keep no bracket.
  Two also do a step the old adapter's scan does: `c_lr_specs_node` checks that the type specifier combines with those
  before it, and `c_lr_array_open` counts the level of the array's size.

`tests/test_c_thin.das` holds the specifier helpers to the old ones over every specifier set a list can reach, and the
refused words to the RD parser's.

## The class {#c-thin-class}

The mode reads:

- expressions;
- declarations at file scope and in a block: specifiers of keywords, typedef names, tag references, `typeof` and
  `_Atomic(...)`; declarators; expression initializers; `_Static_assert`; at file scope `__extension__` before one;
- function definitions with a prototype, and in a body the compound, expression, null, `return`, `if`, `while`, `do`
  and `for` statements, and `break` and `continue`, which stand anywhere, as in the RD parser.

In that class its tree, tables and cursor are the RD parser's. Every other construct is refused with
`<construct> is not parsed`, and no tree:

- a `{`, by the rule that takes it: `record_body`, `enum_body`, `init_list`, and `primary` for a statement expression's;
  and the first name of an old-style parameter list, by `idlist`;
- a statement outside the class, by the rule of its keyword (`switch_kw`, `case_kw`, `default_kw`, `goto_kw`); a label,
  by the two rules that read its `:`;
- a declaration after `__extension__` in a block, by `block_item`, and as a `for`'s first clause, by `for_decl`, once it
  is read to its `;`;
- an attribute, `_Alignas`, asm and a pragma that leaves a token, by the scan from the token alone (`outside_word`),
  with the words the RD parser refuses; `#embed` and any other pragma by the unit's entry;
- `[[`, two tokens, by a rule where a file-scope declaration or an array declarator starts; elsewhere it is the driver's
  error. The RD parser takes it nowhere.

`_Alignas` is out because the RD parser takes it after some `(` and not after others, which no word class tells. An
in-class input with an error is refused at the token the table driver holds, with the RD parser's text and place where
the states on the stack tell them and in the driver's words elsewhere (`#c-thin-errors`). A function
definition in a block is such an error, at its `{`.

The rules of the refused statements stand behind their keywords' rules. A label is a rule, a name and a `:` before a
statement, a declaration or a block's `}`, so no terminal of the adapter's names one. The one conflict declared is the
dangling `else`.

## Words and scopes {#c-thin-scan}

`c_thin_scan` hands every token on as it is but a word, which is `TYPEDEF_NAME` where the scopes bind it as one and
`IDENTIFIER` elsewhere. That is right with no word re-decided after an action, because every action that changes a
scope runs before the next word is scanned or while no word is held:

- a declarator's name binds as `decl_head` reduces, on the `,`, `=`, `;` or `{` after it (C11 6.2.1p7);
- a parameter's binds as `param` reduces, on the `,` or `)` after its declarator, so its own array size still reads the
  outer meaning and the next parameter the new one;
- a block's scope opens as `block_open` reduces and a body's as `fn_head` does, both on the `{` with no token after it
  read; the body's binds the parameters again and is the scope of its outermost block (C11 6.2.1p4). Each closes at the
  `}`, a state that reduces with no token read (`consistent`), so the word after a block has its outer meaning;
- a parameter list's scope opens at `popen`, on the list's first token, and a scope just opened changes no word; it
  closes as the declarator's rule ends at its `)`, a state that reduces with no token read (`consistent`).

An `if`, a loop and their substatements open no scope here, though C gives them one, but for the scope of a `for`'s
declaration: in the class only a declaration and a parameter bind a name, and neither stands directly in the others.

Which meaning a type word has among specifiers is the grammar's: after a type specifier it is the declared name.

## Statement scopes {#c-thin-suspended}

A `for` with a declaration opens a statement scope, by the empty rule `for_scope` with the declaration's first token
held, and closes it as its rule ends. Where the body ends at a `;` or a `}` no token after it is read by then. Where the
body ends in an `if` with no `else`, the parser first reads the token after the branch, to see whether it is an `else`,
and the two answers give that place two meanings: before an `else` the loop goes on, before any other token it is over,
and in `for (int T = 0; T; T++) if (T) ; T * x;` the last `T` has its meaning outside the loop. Three empty rules hold
both, each in states that reduce with no token read:

- `branch_end`, at the end of an `if`'s first branch, suspends the statement scopes above the innermost block's: a word
  scanned while they are suspended has the meaning it has outside them;
- `else_start`, after `ELSE`, has them seen again before the branch's first word is scanned;
- `do_tail`, at the end of a `do`'s body, has them seen again before the condition's first word is scanned: an `if` that
  ends there did not end the loops around the `do`. No scope is suspended at a `do` keyword the parser has taken, so
  what is suspended at its body's end was suspended in the body, and all of it is seen again.

A block is a scope of its own kind: the statement scopes under it are not on top while it is open, so a branch in it
suspends only those opened since its `{`. `block_open`'s value carries their number to the block's end, on the parser's
own stack; the adapter holds the number above the innermost block and how many are suspended. No binding is undone to
suspend a scope: `typedef_outside` finds a word's outer meaning in the undo log the scopes keep, where the first entry
the suspended ones made for it holds it, and a scope closes the same way suspended or not. The scan pays one comparison
per word, and the search only for a word right after such a branch.

## The words of a refusal {#c-thin-errors}

`c_thin_on_error` runs once the tables have refused a token, so input that parses never calls it: it makes no node,
changes no state of the parser and gives the driver a text and a place, or nothing, and then the driver's words stand
at the token. It reads three things:

- the rules of the states on the parser's stack with their dots, which dasBison writes as words for the option
  `state_items`, and the names of the terminals the driver expects. A state has no number here, so a changed grammar
  renumbers states and moves no text; `tests/test_c_thin_errors.das` holds each part of a rule the hook looks for to a
  state of the grammar;
- the held token;
- the place of the end of the token before it, where clang puts a missing token (`c_missing_place`).

It reads no kind, spelling or start of any other token, and no node of the tree. The state holds what the RD parser
learns from the keyword before: `IF . LPAREN` is the `(` after `if`. `REVIEW.das` checks the hook and every function of
`c_parser.das` and `c_tokens.das` its calls reach. The RD parser's own functions that look beside the token
(`c_missing_semi`, `c_missing_lparen`, `c_missing_expression`) do so first and then call one that takes what they found
(`c_semi_wanted`, `c_lparen_wanted`, `c_expression_wanted`); the hook calls these.

The answers of the top state, in order: a postfix operator after `sizeof` of a type name; the `}` a file's end wants; an
expression, where an integer constant is expected; a keyword's `(`; and `C_THIN_WAITS`, the first row whose part of a
rule the state holds. A row is for a state that waits for one thing whatever stands below it.

A top state that ends an operand, a type name or a declarator waits for nothing of its own, and the stack tells what the
construct around it does. The symbols a state's rule has read lie above the state the rule starts at, so the walk
(`waited_below`) steps down by their number, from start to start. In each it puts the dot past the symbol just read and
looks in `C_THIN_WAITS` again: after `LPAREN . expr RPAREN` an `expr` leaves `. RPAREN`. `C_THIN_STARTS` is for a state where
a statement or a clause of a `for` starts, whose rule with the operand is not among the state's own. A declaration's `;` is
named by the state under its specifiers: file scope, a `for`, a block.

The driver's words stand where the states are not enough, which is where two inputs leave one stack and the RD parser
has two answers:

- a token beside the held one decides: the one after a `;`, `)` or `]` that could be a slip (`unexpected ';' before
  ')'`, `extraneous ')' before ';'`), the one before a storage class or function specifier where a `)` is wanted, the
  spelling of `typeof`, the keyword of a `struct` or `union` with no tag, the type name a branch starts with, and the name
  after specifiers with no type specifier;
- a declarator's name is not declared yet, or its arrays are not checked: `int a @` is a missing `;` or a redefinition of
  `a`, a missing function body if `a` is a function, and a type name's `[*]` is an error before its `)`. Inside the
  declarator's own parentheses the `)` comes first, and the hook answers;
- a parameter's specifiers hold a word the RD parser refuses once it has read the declarator;
- a type name's qualifiers stand before a declarator and no type: the error is at the declarator's end. In `[_Atomic (const`
  the RD parser takes the `(` for the specifier's, and the stack shows a qualifier and a cast;
- an action or the scan raises the error, in its own words: the `{` after a declarator that starts no function, the
  initializer of a typedef;
- a second type specifier is open (`clashed`): `int enum ;` is refused at the `;`, where the RD parser has raised the clash at
  `enum`. The stack shows the clash and not the keyword's start, so no answer inside that specifier is given.

An error the RD parser raises earlier than the token, at a declarator's name or at a specifier, is one the tables have
not seen.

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

A block enters its level at its `{`. A branch of an `if` and a loop's body enter one at their first token - `level_next`
after the `)` or `do`, `level` after `else`, where the token read tells an `else if`, which enters none - and leave it
with their last token, so the `else` branch stands no deeper than the first.

A name that starts a statement is an operand or a label until the token after it, so `level` stands before both: a label
where 256 levels are open is refused for the level.

`assign_next` and `expr_next` are `assign` and `expr` after `level_next`. `tests/test_c_thin.das` checks over the tables
that each of these rules stands only in states of its kind.

The operand of `sizeof`, `_Alignof` and `__alignof__` is a rule of its own, `sized`: a compound literal there opens no
cast's level in the RD parser, and in the state after `sizeof (` the literal's empty rule and the type operand's would
conflict if they differed. `sized_postfix` therefore repeats the postfix operators over a literal with one level.
