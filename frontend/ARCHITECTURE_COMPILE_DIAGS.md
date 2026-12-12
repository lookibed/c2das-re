# frontend Architecture - what clang's compile refuses and its -E passes

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes the lexer diagnostics of section 4 that clang raises when it compiles a unit and not when
it preprocesses one (`-E`): the pp lexer raises them, the token oracle passes over them, and the C
token reader (`ARCHITECTURE_PARSER.md#c-tokens`) refuses a unit with them; and the order in which a
refused unit's errors come, the first reported (section 110).

## 58. Compile-only diagnostics {#pp-compile-diags}

Clang's lexer checks some characters only outside preprocessed output: under `-E` it passes the
byte or character through as an `unknown` token, or inside the token it belongs to, and says
nothing. The pp lexer gives the same token and raises the diagnostic clang's compile raises, a
`PpDiag` marked `compile`; the directive layer marks it as any lexer diagnostic
(`ARCHITECTURE_PP.md#pp-diags`), so one in a skipped group or on a directive's line - a macro body,
a pragma - is none, as clang's compile does not raise it there either. The token oracle's
preprocessor stream answers `clang -E`, so `compare/pp` counts no `compile` diagnostic as the
preprocessor's error; the C token reader answers `clang -fsyntax-only`, so it refuses with the first
in reading order, as every lexer diagnostic. Each stands at its byte through the line splices; a
byte right after a splice is on the line after it (a token there starts at the splice's backslash).

- A byte that starts no UTF-8 character, outside a literal and a comment, is its OTHER token and
  `source file is not valid UTF-8`: in text, in a name or a pp-number (each of which it ends), in a
  call's argument - one the expansion drops too, since clang's lexer reads it - and in one stringified
  or pasted. A comment takes the byte silently, and so does a literal but a prefixed one (below).
- A character past ASCII that no name starts is its OTHER token and `unexpected character
  <U+XXXX>`; one Annex D admits only past a name's first character, `character <U+XXXX> not allowed
  at the start of an identifier`. Unicode whitespace (`pp_unicode_space`: clang's set and U+0085) is
  no error: clang's compile reads it as whitespace, so the C token reader drops its OTHER token, in
  UTF-8 or as a UCN (`pp_unicode_space_token`). The same OTHER tokens spelled as a UCN are no
  lexer diagnostic: clang's parser refuses them.
- A pp-token no C token is - a bad byte (`@`, a backquote, a backslash no UCN follows, a control
  byte, DEL), a `#` or `##` (a digraph's too), a literal no quote closes, an empty character
  constant, a UCN past U+10FFFF or one no name starts with - is no lexer error: clang's lexer hands
  it on (an open quote with its warning, a warning being none) and its parser refuses it by
  context. The C token reader hands it out as a `CTok.UNKNOWN`
  token placed at clang's file location (`pp_diag_place`), and the parser refuses it with clang's
  text for the site - inside an attribute as `#c-attribute-bad-byte` reads it, elsewhere through
  `fail` - `expected expression`, `expected identifier or '('`,
  `expected ')'`, a member's, an enumerator's, a parameter's, a `for` clause's `;` at the bad byte -
  or a missing `;` or label `:` at the end of the token before (`take_ending`: `after expression`,
  `after top level declarator`, `at end of declaration`, `at end of declaration list`, `after
  'case'`, `after '_Static_assert'`, `after asm statement`, and `after struct`, `union` or `enum`
  right after a tag's body and its attributes). A first declarator at file scope that declares a
  function and has no asm label, followed by a bad byte - or an old-style declaration list ended by
  one - is `expected function body after function declarator` at the bad byte, after clang's
  error at an identifier-list parameter the list leaves undeclared. Every site where a name, a
  literal or a type stands has clang's own text at the bad byte: `expected identifier` for a member,
  label, identifier-list parameter or asm operand name, `expected a field designator, such as
  '.field = 4'` after an initializer's `.`, `expected string literal in 'asm'`, `expected string
  literal for diagnostic message in static_assert`, `expected a type` in a builtin's or an
  attribute's type argument; a `(` an abstract declarator opens before a bad byte is grouping, so
  `expected ')'`. A refused construct - a computed `goto *` - is read to its `;` first, so a bad
  byte in it is clang's error before the refusal.
  A token before that a macro expansion made ends that expansion or not, as clang's
  `getLocForEndOfToken` asks: from the innermost call that made the token (`made_by`) up the calls
  whose expansion it also ends, to the first whose end lies in the file - the missing `;` stands
  past that call's `)`, or past an object-like macro's name that ends it (`c_expansion_end`) -, or
  at the bad token's own place when the same outermost expansion made that token too. A call
  opened in an object-like macro's body and closed in the file ends at its own `)`.
- A character past ASCII, or a UCN, that Annex D does not admit, taken into a name or a pp-number
  past its first character, is `character <U+XXXX> not allowed in an identifier` at its first byte or
  backslash, the first of the token - a UCN past U+10FFFF among them.
- A prefixed literal (`L`, `u`, `U`, `u8`, a raw string's too) holding a byte that starts no UTF-8
  character is `illegal character encoding in string literal` at that byte, or `in character
  literal` at a character constant's first byte, as clang places them; a plain literal's byte is a
  warning in clang and no diagnostic here. Clang raises it when its parser reads the token, so the
  `PpDiag` is marked `literal` too and the C token reader passes over it in its lexer loop: it
  refuses a prefixed literal it hands out (`literal_encoding_error`), at the lexer's place when the
  literal is spelled in the file read - the source's token or an argument's - and else where clang's
  `getFileLoc` stands (`pp_diag_place`, `ARCHITECTURE_EXPAND.md#pp-places`): the use of the macro
  whose body wrote it, which is where an argument spells that macro's name when one does (`ID(S)`
  at `S`), the same rule for every error the reader gives at a token (`spelled_error`). A literal
  an expansion drops is no error.
- An escape error in a character constant or a string literal - an unknown character name, a UCN
  clang refuses, a delimited escape empty or of a bad digit, a numeric escape past the literal's
  character width, a UCN or a UTF-8 character past a plain or prefixed constant's type, a second
  character in a prefixed constant - is clang's parser's error, which
  `-E` never gives: `pp_literal_error` reads the literal's escapes with `pp_read_escape` and the C
  token reader refuses with the first (`literal_escape_error`), at the escape's byte - the constant's
  first byte for a character past its type or a second one - placed as the encoding error above. A raw string holds none.

## 100. A bad byte inside an attribute {#c-attribute-bad-byte}

The parser keeps an `__attribute__((...))` whole, its tokens to the `)` that balances the first
`(`, and reads only `aligned`'s argument (`ARCHITECTURE_TYPES.md` section 120); clang reads them
all, so a bad byte among them is clang's error there. An attribute that holds a `CTok.UNKNOWN`, or
whose first `(` no `)` balances before the end of input, is read again as clang's GNU attribute
parser reads it (`attribute_list`), to clang's first error: names - identifiers or keywords -
separated by commas, each with optional arguments, then `))`. A token that is no name at the
name's place, or neither `,` nor `)` after a name and its arguments, is `expected ')'` at the end
of the token before, as a missing `)` after an argument is. An argument is a
string literal where clang's generated string-literal argument table for the GNU spelling sets
that argument's bit (`expected string literal as argument of '<name>' attribute` at the bad byte,
the name as written), a type name for an attribute of clang's type-argument table (`expected a
type`), `availability`'s platform and version clauses with their own texts, and an assignment
expression elsewhere, whose bad bytes the expression parser places. The tables are clang 22's
`AttrParserStringSwitches.inc`, an attribute's `__name__` spelling looked up as `name`.

## 110. The unit's first error {#c-first-error}

Clang's compile is one pass: its parser pulls each token from the preprocessor when it takes it, so
the preprocessor's and the lexer's errors stand where the parser reaches the token they come before,
its Sema checks a declaration, a statement or a loop hint's count once that construct is read, and
it reports every error in that order. A unit it refuses reports the first of them; the parser and the
builder each stop at their first error, and the unit's error is chosen from them in clang's order:

- The read stops at its first error, the unit's tokens ending with an EOF there, and the parser reads
  them all the same. The error belongs to that EOF, or to a loop-hint count's literal the read kept
  as a token (`unit.err_at`, `held_at`): the parser's own error at a token before it comes first; once its
  cursor reaches that token (`failure`) - or the unit's end, a held refusal's place - it raises the
  read's error instead, whatever it would raise there.
- At the first error the parser keeps two cuts (`cut`): the tokens it took before the error, and
  the tokens before the construct it was reading - the external declaration, or inside a function
  body the item of the innermost compound statement (`items`). A loop's options' check
  (`loop_checked`) raised after the loop keeps the loop too.
- `c_ir_unit_error` hands the unit's error out: after a parse error, or the read's, it reads the
  first cut again as a unit (`c_parse_prefix`, by the parser that read the unit), the second when the first does not parse, and builds
  it; an error of the builder there that clang raises (`rejected`: `c_reject`, `c_clang_error`) comes
  first, as Sema raised it before the parser met its error. A refusal of ours there, or no cut that
  parses, leaves the parse's error.
- A cut ends inside constructs left open, and the parser closes each where the cut ends, as clang's
  Sema reads every construct complete before the error and none still open: a `;`, `)`, `]` or `}`
  the grammar wants there is taken as present (`closes_at_end`), a list - members, parameters,
  declarators, arguments, initializers - ends after its last whole element, a statement wanted there
  is an empty one and a `do` body ends its loop. What clang read whole before its terminator - a
  declaration with its initializer, a member, a parameter, a return or expression statement -
  stands; what it has not finished reading - a call, a subscript, a parenthesized expression, an
  initializer list, an array declarator, an operator still waiting on its right operand - is an open
  node (`open_nodes`, `cut_operands`; not one an error inside it stops), whose operands the builder builds for their errors and then
  refuses (`c_cut_short`), so no check of the construct itself, or of one around it, fires. A
  statement expression's value is refused, and its statements are built before (`statement_value`),
  so an error clang raises in them stands.

## 145. Missing tokens clang words {#c-missing-semi}

A `;` missing where a construct ends is clang's error in both parsers, worded and placed by one
function, `c_semi_missed`: the RD parser's `take_semi` hands it the words of the construct the `;`
ends, and the LR grammar's hook reads them off the parse stack (`ARCHITECTURE_GRAMMAR.md#c-lr-errors`).
The text is `expected ';'` and the words: `after expression`, `after return statement`, `after break
statement`, `after continue statement`, `after goto statement`, `after do/while statement`, `after asm
statement`, `after top level declarator` at file scope, `at end of declaration` in a block or an
old-style declaration list, `at end of declaration list` after a member, `after '_Static_assert'`,
`after top-level asm block`; a `for` header's clause is `expected ';' in 'for' statement specifier` at
the token. The place is the one clang's `ExpectAndConsume` gives a missing token (`c_missing_place`):
the end of the token before in its file's bytes - past the line splices inside it, on the line of its last byte
(`pp_spliced_end`, which reads a closed file's splice table the preprocessor keeps per buffer, `closed_splices`) -,
across a newline too, or the end of the macro expansion that token ends. A `,` or `:` there is a mistyped `;` and its own place; a `)` or `]` right before a `;` that ends
an expression statement, a declaration or a `_Static_assert` - the constructs clang ends with
`ExpectAndConsumeSemi` - is `extraneous ')' before ';'` at it (`c_missing_semi`).

Three declaration errors stand there instead, as clang raises them first: an `=` after a typedef's
declarator is `illegal initializer (only variables can be initialized)` at its name; after the first
declarator of a file-scope declaration, a function's with no asm label (`c_name_function`), a `{`
under `typedef` is `function definition declared 'typedef'` at that keyword, and a token that starts
no declaration specifier is `expected function body after function declarator` at it, as clang wants
the function's body there. The declarator is the init-declarator's made last, or, in the LR grammar,
which refuses the token before it makes one, the declarator node made last past its attributes and
asm label. None of this runs on valid input: the RD parser reaches it once `take` refused the token
(`take_failed`), the LR grammar once its driver did.

The `:` of a `case` or `default` label is `expected ':' after 'case'` or `after 'default'` where clang
places a missing token, a `;` there taken for a mistyped `:` at its own place (`c_missing_label_colon`):
the RD parser's `take_ending` passes the words, the LR grammar's hook finds the label right after
`default` or at the `case` label's bracket count with no conditional's bracket open above it
(`label_words`).

A missing `)` is clang's `expected ')'` at the token, from `c_missing_rparen` in both parsers: a storage
class or function specifier right after a type name's specifiers is clang's `type name does not allow
storage class to be specified` (or `function specifier`) there instead, and a `;` right before the `)`
stays `unexpected ';' before ')'`. A missing `(` is clang's at the token, named by the keyword before it (`c_missing_lparen`):
`expected '(' after 'if'` (`switch`, `for`, `while`, `do/while`, `typeof` as spelled, `__builtin_va_arg`,
`__builtin_offsetof`, an asm label's `asm`), an asm statement's `expected 'volatile', 'inline', 'goto', or
'('`, else `expected '('`; after `__attribute__`, `_Alignas` or `__builtin_types_compatible_p` it stands
where clang places a missing token (`expected '(' after 'attribute'`, `expected '('`), the second `(` of an
attribute as `expected '(' after '('`. A `do`'s missing `while` is `expected 'while' in do/while loop` at the token. A conditional's missing `:` is
`expected ':'` at the token. A missing `}` is `expected '}'` at the token (`c_missing_rbrace`), a `;` right before one
`unexpected ';' before '}'`, and in an enum's body a name `missing ',' between enumerators` where clang places
a missing token, another token `expected '}' or ','` after an enumerator's value, else `expected '=
constant-expression' or end of enumerator definition`. A missing `]` is clang's `expected ']'` at the token. The `,` of `_Static_assert`, `__builtin_offsetof` and `__builtin_va_arg` is
`expected ','` where clang places a missing token, and that of `__builtin_types_compatible_p` clang's
missing `)` at the token; the LR grammar's hook finds the builtin on the parse stack (`builtin_comma`).

A missing expression is clang's `expected expression` at the token (`c_missing_expression`), a typedef
name there `unexpected type name 'T': expected expression`, and a type name right after `sizeof`,
`_Alignof` or `__alignof__` `expected parentheses around type name in sizeof expression` (`_Alignof`,
`__alignof`) where clang places a missing token.

Right after a tag's body and its attributes clang takes a token on only where a declaration goes on
(`isValidAfterTypeSpecifier`): `;`, `*`, `(`, `)`, `,`, `[`, `...`, `}`, an identifier, an attribute, a
qualifier or a storage class but `_Thread_local` or `inline` that no type specifier keyword follows, an
enum's `:` in a record body; the end of input is an entry's end. Any other token is `expected ';' after
struct|union|enum` where clang places the missing `;` (`c_tag_end_refused`; both parsers ask only for the
kinds `C_TAG_END_ASKS` marks). An identifier among the specifiers after a tag's definition that an
identifier or `*` follows is the same error at the end of the definition's `}`
(`c_tag_definition_unended`), where the parsers would raise a missing `;` or a redefinition at the name. Where
the end of input stands for the declarator right after a tag's body and its attributes, it is the same error at
the place of a token missing before the end, not the end of input's (`c_tag_definition_at_end`); a qualifier after
the body leaves clang's missing declarator.

An error at the end of input stands where clang's lexer puts it (`c_error_where`, `c_end_where`): at the
main file's last newline when the file ends with one - its `\r` when `\r\n` ends it, a line splice's newline too,
on the line of the splice's backslash (`end_in_splice`) - else past its last byte - past trailing blanks,
comments, empty lines and line splices, in the main file even when an include ends the unit, on a line
marker's presumed line. The EOF token itself keeps the end of the last token, which the token dumps and
the missing-token place (`c_missing_place`) read.

An old-style definition whose identifier list names a parameter no declaration typed is clang's
`parameter 'a' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int` at that
name - the last such name, as clang reports them last first - and the definition's own redefinition
error comes after it: both parsers raise it once the declaration list is read (`definition`,
`c_old_style_redefinition`; `old_style_redeclared` after `listed_typed`).
