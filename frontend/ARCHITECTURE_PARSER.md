# frontend Architecture - the C parser

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes Dumper C's parser: the C tokens it reads, the tree it builds, and how it decides what it
reads. The parser reads expressions, type names, declarations with their record and enum bodies,
function definitions and whole units; its statements are `ARCHITECTURE_STATEMENTS.md`, and how it reads a
record's or an enum's specifier and body is `ARCHITECTURE_RECORDS.md` section 21.

## 14. The C tokens {#c-tokens}

`c_tokens.das` turns the tokens the preprocessor hands out into C tokens (C11 5.1.1.2, translation
phase 7). The unit holds a `Preprocessor` (`ARCHITECTURE_PP.md`) read with `pp_next_token`: over a
preprocessed unit, the text `clang -E` prints (`c_tokens_open`: `pp_start` over one file in memory),
or over C source with macro expansion (`c_tokens_expand_open`: `pp_expand_start` over a file
provider). `c_tokens_read` reads every token into `unit.toks`, small plain structs, then one EOF.
A token is its kind (`CTok`), its symbol, where its spelling lies, and its presumed place: a file name id
(an index of the preprocessor's `names`: 0 the unit's own name, 1 the predefined macros' buffer,
then each name a file, `#line` or a line marker gives), a line and a column. A token of the source
stands at its own place; a token an expansion makes, a macro body's or an argument's, stands at the
outermost macro name of its call, line and column, as clang's expansion location does, and is
marked `expanded`; `read_file` and `read_line` place it in the file as read, `#line` aside (over
`-E` text, its presumed place). The end after an expansion stands after the call's `)`. `made_by` and `copy` are the token's innermost call (-1: the source) and argument copy (0: none) in the expansion record (`ARCHITECTURE_EXPAND.md#pp-record`).

The spelling is kept where the preprocessor keeps it (`PpSpelled`): a file's working buffer, the
macro body pool or a symbol, all valid for the unit's life, read through `pp_span_of`. A pasted or
stringified token's spelling lies in the expansion's pool, which the next `pp_next_token` may
clear, so it is copied into the unit's own `pool` as it is read. `c_span` gives a token's bytes,
`c_spelling` a string of them, and `c_range_text` the text of a run of tokens: the bytes between
its ends as written when the tokens cover them - each read from one file, none an expansion's, with
nothing but blanks between, so no directive, skipped group, comment or dropped argument - else the
spellings with a blank between each two.

Nothing is allocated per token. The token array and the pool grow by doubling; what a directive
costs (a line marker's name, say) is the preprocessor's. Each open starts a new preprocessor and
hands it the interner of the last one, so a name keeps its symbol from unit to unit. A keyword is
found by its symbol: each open interns every keyword spelling in the interner once and records each
one's kind in `kind_of_sym`, an array indexed by symbol, so an identifier's kind costs one index. A
symbol the array does not know yet is recorded as an identifier on its first token, the array
growing by doubling. No keyword is spelled through a UCN: the pp-lexer keeps out of an identifier
every UCN C11 6.4.3p2 forbids, a character below U+00A0 among them, and interns a name spelled with
one by its decoded UTF-8 (`ARCHITECTURE.md#pp-tokens`). The keyword table `KEYWORDS` holds every
spelling clang takes as a keyword under gnu17: the C99 and C11 keywords and the GNU alternates
(`__const`, `__inline__`, `__restrict`, `__signed__`, `__volatile__`, `__attribute`, `asm`,
`__typeof__`, `__alignof__`...), each alternate with its standard keyword's kind. It also holds the
words the parser refuses by name (`_Generic`, `__int128`, `__real__`...), so a refusal names the
construct instead of a stray identifier. `__builtin_va_arg`, `__builtin_offsetof` and
`__builtin_types_compatible_p` are keywords because they take a type name. Every other `__builtin_*`
name is an identifier and its use is a call.

A pp-number becomes an integer or a floating constant by the preprocessor's number reader
(`pp_number_read`, `ARCHITECTURE_EVAL.md#pp-eval-literals`), the one reader of a number's bytes, which
takes what clang takes: imaginary, `q`, `f16`, `wb` and `0o` forms too, and the Microsoft `i8` to
`i128` suffixes under msvc. A number it refuses is its error at its byte, by the place rule of a
literal's error (`ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags`); so is a `z` suffix's and a value
past 64 bits, at the number. A punctuator keeps the kind `PpTok` gives it, so a digraph has the kind of
the punctuator it spells. A character constant and a string literal stay one token each; adjacent
string literals are joined by the parser (two prefixes that differ: clang's `unsupported
non-standard concatenation of string literals` at the second). A `::` is two `:` tokens, as clang
reads it in C17, the second a column on (at the macro name for an expansion's); `unit.splits`
records each, so `c_token_index` maps a pragma's `emitted` count to a token. A `#`, a `##` and a
pp-token of kind OTHER are `CTok.UNKNOWN` tokens (`ARCHITECTURE_COMPILE_DIAGS.md#pp-compile-diags`).

Directives are the preprocessor's, and a `#` or `##` it hands out is a `CTok.UNKNOWN` token. A
pragma in `pp.pragmas` is passed by unless refused at its place, `the pragma '#pragma <text>' is not
parsed` (`REFUSED_PRAGMAS`: `comment`, refused by Dumper A, and those clang applies to a floating
expression or attributes, matched by its first tokens, `PpPragma.head`/`head2`); others change none. `pp.packs` holds the packs the layout
reads, `align=`, `options align=` and `ms_struct` among them; `GCC error`, `warning`, `poison` are the preprocessor's. An annotation is a
token the parser passes or refuses (`ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-annotations`).

The first error ends the read, `file:line:col: what` in `unit.err`: a token's, a pragma's, the
preprocessor's (`pp.diags`, a warning being none, where the read stood when it raised it) or the
lexer's of a consumed token (`pp.lx.diags` at its presumed place; none clang does not raise, in a
skipped group or on a directive's line). The first in reading order wins: in one file the earlier
place; across files the one the `#include` lines that entered them (`pp.inclusions`) reach first.

## 15. The tree {#c-ast}

`c_ast.das` holds the tree: every node of a unit in one array, `CNodeRec`, a small plain struct.
A node refers to its children by index and holds no heap object. Its fields `op`, `a`, `b`, `c`
and `d` have the roles `NODE_FORMS` gives its kind: a child node, a list, a symbol, a token, a
token kind, an integer, or a token range. A list is its first node, the rest chained through
`next`. `tok`, the index of the node's first token, places every node: the token holds the file,
line and column. `last` is the token an expression or a statement ends at as clang's range ends it: a statement's `;` outside it, the `;` of an empty statement inside, an `else if` chain at its last branch's end. `depth` is its expression depth (`#c-expression-depth`).

`c_dump` writes a tree as one line, `(<name> <fields>)`: a missing node is `-`, a list is `[...]`,
a symbol and a token are their spelling, and an attribute is its bytes as written. The roles drive
the dump, so a new node kind needs only its row in `NODE_FORMS`. With `places`, each name carries
`@line:col`. The tests compare trees through this text. The dump keeps its own stack of steps, a
node or a piece of text each, so a tree of any depth costs no recursion: a flat sum of n terms is a
left chain n nodes deep, though parsing it costs no recursion either (section 18).

## 16. The typedef-name table {#c-typedef-table}

An identifier in C is a type name or an ordinary name, and only the declarations in scope say which. The
parser asks `c_is_typedef`, one index into an array that holds one word per symbol: its binding now
(`CBinding`), whether an enumerator made it, its class, whether its type is a function type and the scope depth that
made it (`C_SCOPE_KIND`, `C_SCOPE_ENUMERATOR`, `C_SCOPE_CLASS`, `C_SCOPE_FUNCTION`, `C_SCOPE_LEVEL`). `c_declare` logs
the word it replaces and `c_scope_close` restores the log to the scope's mark: one step per name bound. A
prototype's parameter list is a scope. A name its scope binds again as another kind - typedef and ordinary, an
enumerator and anything - or as a parameter at all is clang's redefinition error at it (`c_redefinition`,
`c_parameter_redefinition`). Below file scope a name of one kind declared twice in one scope is legal only for two
functions, two typedefs or two `extern` objects (C17 6.7p3): the class (`CScopeClass`) tells a parameter or automatic
object, a `static` and an `extern` object and a function or typedef apart, set by `c_parameters_declare`,
`c_old_style_rescope` and `c_declaration_class`, and the pair of classes picks clang's text - `redefinition`, the
`extern` / `static` follows texts (after an `extern`, a `static` takes the `non-extern` one under msvc), or the
different-kind one between an object and a function. A declaration declares a
function when the derivation nearest its name is a function declarator, or when it derives nothing but parentheses
and its specifiers name a function type - a typedef name whose word holds `C_SCOPE_FUNCTION`, or `typeof` of such a
name or of a type name that declares a function (`c_type_facts`, `c_typeof_facts`); a parameter is an object
whatever its type. `typeof` of any other expression is neither to the parser, which carries no types: such a name's
class is the fifth one, of an untyped name (`C_SCOPE_UNKNOWN`), which clashes by kind only, on either side. The
RD parser checks a declaration's or an enumerator's name and binds it with one read and one write of the word, a
function's mark one more (`declare_checked`, `enumerator_checked`): a name its check refuses is not bound,
and `c_redefinition` words the error from the unchanged table.

The table decides each ambiguity at the token where it arises. A `(` opens a cast, a compound
literal or a `sizeof`/`_Alignof` type operand when the token after it starts a type name: a type
keyword or qualifier, a tag keyword, `typeof`, an attribute, a refused type word, or an identifier
bound as a typedef - not `_Alignas`, which clang reads as no type name there: each of those sites tests it
before `type_starts_at`, which counts `_Alignas` for the places a declaration starts. In a
list of specifiers an identifier is a typedef name only while no type specifier came before it, so in
`(long T)` the `T` is no type: it is left for the declarator, where a type name has no place for it.

## 17. Type names and declarators {#c-type-names}

A type name (C11 6.7.7) is a list of specifiers and qualifiers and an abstract declarator. The
specifiers are the builtin type keywords, the qualifiers, `_Atomic ( type-name )`, `struct`,
`union` and `enum` with a tag, a body and their attributes (`ARCHITECTURE_RECORDS.md` section 21), a typedef name, `typeof` of a
type name or an expression, `_Alignas`, and `__attribute__((...))`. An attribute is kept whole: its
node spans its tokens to the `)` that balances the first `(`, and nothing reads its content yet.

The parser checks the type specifiers of a list as it reads them, by C11 6.7.2p2: each one is a
bit of a set (a second `long` its own bit; a typedef name, a tag and `typeof` one bit for all), and
the set must stay inside one of the largest sets that combine, `SPEC_SETS`: `void`; `char` with
`signed` or `unsigned`; `short`, `int` and either sign; `long`, `long`, `int` and either sign;
each integer set with GNU's `_Complex` too; `float` with `_Complex`; `long`, `double` and
`_Complex`; `_Bool`; a typedef name, a tag or
`typeof` alone. A specifier already in the set, or one that takes the set outside them all, is an
error at its token, `expected a type specifier that combines with those before it` (`(int int)`,
`(short double)`, `(T int)`, `(int struct S)`, `(_Complex _Bool)`). `_Complex` alone stays, as
clang takes it for `_Complex double`. With no type specifier a list reads on as clang's: a block item of attributes alone before a name bound as an ordinary
identifier is `expected identifier or '('` at it (`attributed_name`), `static x ++` is `unknown type name`, else implicit `int` is an error at the name once the declarator is complete (an unnamed bit-field's at its `:`), where an abstract one would
hold it (`c_declarator_place`; `expected a type` past the list in `_Atomic(`, `_Alignas(` and the builtins), a
file-scope function keeps a typed one's order, and `const;` declares nothing. No combination check is left for types.

A declarator is parsed in one of three modes: named, abstract, or either, which a parameter takes. `*` with its
qualifiers and attributes wraps the declarator after it; then a name, or a parenthesised declarator, then any `[...]`
and `(...)` suffixes. In the abstract modes a `(` opens a list when the first token past its attributes is `)`, a
specifier word or a refused word, else a group, as clang's `isGrouping` (a name in a type name's group is
`type-id cannot have a name`; attributes alone, `argument required after attribute`). A `[...]` holds `static` once,
qualifiers, a size or `*`; `static` needs a size. As clang takes them (C11 6.7.6.2p1, 6.7.6.3p7), a qualifier or
`static` stands only in a parameter's outermost array, `[*]` only in a parameter's array at any level, and each array
declarator keeps its `[` (the node's `d`) to place the refusal of either elsewhere. A parameter list holds parameter
declarations, whose one storage class may be `register`, each with the attributes after its declarator (its name bound
after them, as clang binds it), and `...` after one of them: C23 takes `...` alone, gnu17 does not. In a named
declarator an identifier no typedef binds right after the `(` opens an old-style identifier list instead (C11
6.7.6.3p3): its names are `ident_param` nodes and the function declarator's flag is 2.

## 18. Expressions {#c-expressions}

Expressions follow C11 6.5 by recursive descent, but for the binary operators from `*` to `||`: those ten
left-associative levels go by operator precedence over two explicit stacks in the parser (`operators`, `operands`), so
`binary` is a loop. An operator waits on the stack until one that binds no tighter follows it; then it takes the two
operands on top. A binary expression of any shape and length costs no recursion, and a nested one shares the stacks
above the outer one's base. `?:` and the assignments bind to the right; the comma operator is a binary node of its own
operator. A cast is tried before a unary expression: `(` and a type name make a cast, or a compound literal when `{`
follows the `)`. Where a unary expression stands (the operand of `++`, `--` and `sizeof`) a `(` and a type name can
only open a compound literal, so the `{` is required there. An argument list takes no trailing comma: `f(a,)` is
`expected an expression`. `sizeof`, `_Alignof` and `__alignof__` take a parenthesised type name, a compound literal or
a unary expression; the alignment nodes keep which keyword was spelled. A unary expression takes no postfix operator,
so after the parenthesised type name `.` and `->`, and `[`, `(`, `++` and `--` unless first on their line (where clang
leaves the token to what follows, `CToken.at_bol`), are clang's `expression cannot be followed by a postfix '<op>'
operator; add parentheses` at the operator (`c_postfix_after_type_operand`); the LR grammar refuses the operator in
the state after the `)`, where only a `{` goes on, and its hook words it so. A compound literal's initializer list
holds positional items, `.member` and `[index]` designators, GNU `[first ... last]` ranges, the old GNU `member:`,
read as the field designator `.member =`, and nested lists.

The GNU forms are nodes of their own: `a ?: b` is a conditional with no middle operand, `__extension__` wraps its
operand, `__builtin_va_arg(e, T)`, `__builtin_offsetof(T, designators)` and `__builtin_types_compatible_p(T, U)` keep
their type names, and `__func__`, `__FUNCTION__` and `__PRETTY_FUNCTION__` are one node kind. A node starts at its
first token; a binary node at its left operand's.

## 19. Errors and the nesting bound {#c-parser-errors}

The parser stops at the first error: `failed` is set, `err` holds `file:line:col: what` at the token where it stopped,
and the cursor moves to the EOF token, so every loop ends; every loop consumes a token or stops. A missing `;`, label
`:`, `(`, `)`, `]`, builtin's `,` or expression is clang's error (`ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi`);
other malformed input reads `expected <what>, got '<token>'` (`got end of input` at the end), a `;` right before the
`)`, `]` or initializer list's `}` it expects clang's `unexpected ';' before ')'` - not before an asm statement's or
`__builtin_va_arg`'s `)` or a record or enum body's `}`, where clang reads the `;` as any token (`take_plain`). A
construct the parser does not take reads `<construct> is not parsed`: a label address `&&label`, a computed goto `goto
*`, `asm goto`, a nested function definition, `_Generic`, `__int128`, `_Imaginary`, `__auto_type`, `__real__`,
`__imag__` and `__label__`. `asm goto` is read whole first and its refusal held in `refusal` (`refuse_later`) until
the unit's end, so an error clang raises later comes first, the read's too
(`ARCHITECTURE_COMPILE_DIAGS.md#c-first-error`); a held refusal stands before any later one.

Recursion is bounded so that deep input ends in a located refusal, never in a stack overflow, which ends the daslang
context. A level is opened by each assignment expression, constant expression, `?:` arm after the `:`, prefix
operator, cast, compound literal where a unary expression stands, initializer list, type name, parameter list, record
or enum body, compound statement, the statement of a selection or iteration statement, and a declarator's `*` or
parentheses; every cycle of the parser's calls passes one of them. The 257th level is refused as `nesting deeper than
256 levels`. An expression in 255 parentheses is 256 levels.

The bound comes from the stack. Under the interpreter a level costs the frames between two openings, measured by the
deepest input of each form that fits a 1 MiB stack: 80 bytes for a cast, an assignment, a `?:` arm or a `*`; 112 for a
brace; 160 for a prefix operator; 269 for an `_Atomic(` type name; 320 for a `typeof`; 424 for a parameter list; 529
for a call; 593 for a parenthesis or a subscript; and 658, the most, for a `__builtin_offsetof` designator's index.
The declarator forms cost less: 80 bytes for a pointer or a parenthesised declarator, 112 for a parameter list with a
pointer declarator in it, 417 for a parameter list alone, 353 for a `typeof` in a declaration, 278 for a `sizeof` of
an array type in an array size. The record forms: 561 bytes for a record body in a member of a record body, and 449
for a record body in a parameter list of a member's function declarator, whose cycle holds two levels open, the body
and the parameter list. The statement forms: 224 bytes for a block in a block (a label before it costs nothing), 337
for an `if` statement's body, 305 for a `while`'s, 320 for a `for`'s, and 409 for a statement expression in a
statement expression, whose cycle holds two levels open, the block and the assignment expression. 256 levels of the
costliest form take about 165 KiB. The parser therefore runs on a context stack of at least 256 KiB (`options stack =
262144`), which leaves a third of it for the caller. A context's stack is the `options stack` of the program that made
it, 16 KiB when none is given (daslang's default): a test's context takes its test file's option; a macro runs at
compile time in the macro context of its own module, sized by that module's option, never by the module being
compiled. So the module whose macro or program runs the parser states the option; on the default 16 KiB 24 parentheses
fit.

## 149. The expression depth {#c-expression-depth}

The walks after the parser (record names, builder, C-IR, emitter) take a frame per node, and a chain of binary or
postfix operators opens no nesting level, so an expression's depth, the nodes on its longest path to a leaf, is
bounded: `C_MAX_EXPR_DEPTH`, 512. A node carries its own (`CNodeRec.depth`, `c_expr_depth`, spliced into both parsers'
node makers, so it adds no call; the RD parser's `node` gives a leaf 1 by its kind alone and `expr_node` (`quick_node` for a frequent kind) makes every expression with operands, so `node` stays one push the inliner splices): for an expression one more than its deepest operand or list item, else 0, so a
statement, a type name or an initializer list restarts it. Past it the node is the first error, `an expression deeper than 512 levels is not converted (a converter limit: clang accepts
it)`, at its operator (a member's name), else its first token; the nesting bound, met on the way down, comes first.

## 20. Declarations {#c-declarations}

`c_declaration` reads one declaration and its `;` (C11 6.7): any `__extension__`s (the node's
flag is 1 after one), the declaration specifiers, then the init-declarators. `_Static_assert` with
a condition and an optional message is a declaration of its own. A declaration may declare
nothing (`int;`), as clang takes it.

The specifiers of a declaration take storage classes and function specifiers. C11 6.7.1p2 allows one storage class, and `_Thread_local` (`__thread`) beside `static` or `extern` only; a storage class that breaks that rule is
`expected a storage class that combines with those before it` at its token. A repeated one stays, as clang takes it with a warning. The type specifiers follow section 17; a declaration with no type specifier is read as above.
A prototype parameter's specifiers combine by the same rule; its storage class other than `register`, `_Thread_local`, `inline` and `_Noreturn` are refused once its declarator and attributes are read, before its redefinition
check and the token after it, in that order of classes, each at its first word (`c_parameter_word_with`, recorded in `CParser.param_word` only when such a word is read), as clang's Sema does, so an error in a later specifier or inside the declarator comes first. An old-style declaration
list refuses such words in clang's order of section 22.

An init-declarator is a named declarator, a GNU asm label `__asm__("name")` of ordinary or raw string
literals (a wide or Unicode one clang's error, `ARCHITECTURE_STATEMENTS.md`), then attributes; the
attributes written before a later declarator of the list join them. Each name is bound in the
innermost scope right after its init-declarator, before its initializer: as a typedef name when the
specifiers hold `typedef`, else as an ordinary identifier. So `int T = T;` reads its own `T`, and in
`int x = sizeof(T), T = 1;` the first `T` is still the type. A typedef takes no initializer. A
typedef name declared again as the same typedef stays a typedef name. Before the first token the
table holds the typedef names clang declares in every C unit of the dialect's triples:
`__builtin_va_list`, `__builtin_ms_va_list`, `__NSConstantString`, `__int128_t` and
`__uint128_t`, and under msvc `size_t` (the `msvc` of `c_parser_open_text` and
`c_parser_open_source`). The two 128-bit names name a refused type, so a use of either is refused there, `the __int128 type is not parsed`.

`c_declaration` reads a declaration in a block. A function definition has no place there, so its
`{` is `expected ';'`; an old-style identifier list outside a definition is invalid C (C11
6.7.6.3p3), clang's error at its first name. The table's scope functions (`c_scope_open`,
`c_scope_close`) are public: a block, which the statement parser opens, and the tests that stand
in for it use them.

## 22. Function definitions and the unit {#c-definitions}

`c_unit` reads a unit to its end as a list of external declarations (C11 6.9). At file scope a
`;` alone, after `__extension__`s too, declares nothing and makes no node; a declaration of
attributes alone (`__attribute__((unused));`) is a declaration with no declarator, as clang takes
it; a file-scope asm, read to its `;` as clang reads it, is refused as Dumper A fails it closed.

The first declarator of a file-scope declaration starts a function definition when it declares a function through its
own function declarator, that declarator holds the only identifier list, there is no asm label and no `typedef`, and a
`{` follows, or, after an identifier list, anything but `;`, `,` or `=` (a prefix's end there stands for `;`).
Otherwise its `{` is a missing `;` (`ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi`), as for `int a, f(void) {}`, a
pointer to a function, or an asm label, which clang rejects on a definition; under `typedef` it is clang's
`function definition declared 'typedef'`. Attributes after the declarator stay, as clang takes them. A definition's
own parameters take no `[*]` at any level, as clang requires a bound there; a prototype inside one may.

The function's name is bound as an ordinary identifier around the definition, its redefinition refused before a parameter's `[*]`, or after an old-style declaration list as clang reads the list first - the name left unbound for the list then (`c_old_style_bind`, `c_old_style_redefinition`). Then a scope opens for the parameters. After an identifier list, the old-style
declaration list follows: each declaration takes `register` alone as its storage class, no initializer and no asm label (`;` wanted at either after the name's checks,
the label unread), an array in it a qualifier or `static` as a parameter's but no `[*]`; it declares at least one name (`declaration does not declare a parameter`, a tag or enum body alone included), and names of the identifier
list, each once and none a name the parameter scope binds already, an enumerator of the list included (`expected a name of the identifier list`, `expected a parameter declared once`, the latter for clang's redefinition of a parameter); a typedef name in it is a type as anywhere. Its specifiers combine
as a declaration's; a refused word (a storage class but `register`, `_Thread_local`, `inline`, `_Noreturn`) is kept as a parameter's (`old_style_word`) and refused
in clang's order (`old_style_start_refused`): after a `;` or an unknown type name right after the specifiers, a storage class or `_Thread_local` there; `inline` or
`_Noreturn` after a bad byte there and after the first declarator and its attributes, before any other check of it. A `_Noreturn` that is the list's first token is
refused once the attributes right after it are read. A name the list leaves untyped is an error at the body's `{`, since clang under gnu17 refuses the implicit
`int`. `__extension__` ends the list as a bad byte does, where clang wants the body (as its first token, before the name is bound). Each identifier names its declarator (the `ident_param` node's `b`).

A prototype's scope is kept as it closes: the function declarator's node holds the run of
bindings the scope made (`c` and `d` into `prototype_bindings`), the parameters and every
enumerator a parameter's type declared, as one. `c_parameters_declare` makes them again in the innermost
scope, so a body reads `typedef char T; int f(enum { T = 1 } x) { return sizeof(T); }` with `T` the
enumerator, as clang does. An identifier list opens no prototype scope: its names are bound by the declaration
list, in the definition's scope. Once the list is read that scope is closed and opened again at its level with the
identifier list's names alone bound, as ordinary identifiers (`c_old_style_rescope`): an enumerator the list declared
binds in the list's later declarations and not in the body, where a name it shadowed means again what it meant around
the definition, as clang reads `typedef int T; int g(a) enum { T } a; { T x = 0; return x; }`.

The body is a compound statement (`ARCHITECTURE_STATEMENTS.md` section 23) whose outermost block is
the scope the definition opens (C11 6.2.1p4), filled by `c_parameters_declare` with the definition's
own prototype scope: a parameter or an enumerator of a parameter's type shadows a typedef name in the
body and the name is a type again after it, but the body's own declaration of it is a redefinition (section 16).
