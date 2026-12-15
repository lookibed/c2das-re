# frontend Architecture - macro expansion

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family
(`ARCHITECTURE_PP.md` holds sections 5 to 12, 53 and 54, `ARCHITECTURE_PP_PRAGMAS.md` 13; this file 29 to 37 and 55 to 57).

## 29. The expansion over the directive layer {#pp-expansion}

`pp_expand.das` expands the macros of C11 6.10.3 between the directive layer and its caller.
`pp_expand_start` starts a unit as `pp_start` does and sets `pp.expansion` to a `PpExpander`, a
class of `PpExpansion`, the directive layer's interface for it; from then on `pp_next_token`
hands out expanded tokens, and `#include`, `#line`, `#if` and `#elif` lines are expanded before
the directive reads them (section 33). A preprocessor started by `pp_start` alone expands nothing.
The directive layer's raw read is `pp_next_directive_token`; the expander calls it whenever its
own contexts are empty, so a directive between the lines of a call's arguments is done when the
arguments are read, as in clang.

A handed-out token is a `PpOutToken`: the token in its spelling place (a macro body's token in its
`#define`, an argument's token where it was written), its `call`, the argument copy it is in
(`copy`, section 56), and where its spelling lies (`spelled`): its file's buffer, which the unit
keeps (`ARCHITECTURE_PP.md` section 5), the macro body pool, its identifier's symbol, or the
expansion's `text` pool for a pasted, stringified or directive-line token. A source token kept in a
context, an argument or a lookahead needs no copy. `pp_span_of` and `pp_spelling_of` read any of
them. A spelling in the `text` pool is valid until the next `pp_next_token`: that read first leaves
the contexts already read to their end, and clears the pool when no context and no call is open, so
back-to-back expansions keep it flat and a reader that keeps tokens copies those spellings.

## 30. Rescanning: the context model {#pp-context}

The expander keeps a stack of contexts, token lists it reads from before the source: a macro's
replacement, a token read past and given back, an argument being expanded, a directive's line. A
context of a macro's replacement disables that macro while it is on the stack, counted per
definition (`disabled`, by index of `pp.macros`). A name read while its macro is disabled is painted
(`painted`) and never expands again, wherever the token goes - into an argument, a replacement, the
output. This is clang's and gcc's model, not Prosser's per-token hide sets: a context is left only
when a read goes past its end, so a macro stays disabled until its last token is read and enabled
again as soon as the read passes it. So `EXPAND(REPEAT(1))` of the deferred-recursion idiom gives `1
1 REPEAT_INDIRECT ()(1)` as clang and gcc give it, and map-macro, Cloak, metalang99 and Boost.PP
expand as there; a per-token hide set gives `1 REPEAT(1)` and grows without bound on Boost.PP.

`read_raw` reads the next token unexpanded: from the top context, popping each exhausted one, or
from the source. A barrier context (an argument, a line) ends the input when read past instead of
reading below it. `next_expanded` reads with expansion: a painted name or a non-name is handed
out; a name of a disabled macro is painted and handed out; a function-like macro's name expands
only when `(` comes next (`next_is_lparen` reads past exhausted contexts and gives back any other
token, and a `(` of the source read past a directive line, counted by `pp.directives_read`: clang's
`-E` gives `g` then `(2)` for a directive between them); an object-like macro always does. The memory the expander holds is the open contexts and
calls, each a token list from a pool of reused buffers, so a deep expansion keeps it flat; the
call record (section 34) grows with the calls.

Deep macro libraries need `options stack` of 1 MB in the main module, as the tests and the oracle
declare: the expander recurses once per argument expanded inside another (section 32).

## 31. Calls and their arguments {#pp-calls}

The arguments of a call are read unexpanded up to the `)` that closes its `(`, split at commas
outside parentheses, every comma after the named parameters belonging to the variadic one; a
token of the source keeps its place, and a newline in the call is a space (`at_bol` becomes
`has_space`), as clang prints it. A name read there whose macro is disabled at that moment is
painted (6.10.3.4p2, clang's `ReadMacroCallArgumentList`): reading on can leave the macro's
context, so `#define kk k(kk` gives `kk 1` for `kk 1)`, not a new expansion of `kk`. A call reads
at most to the end of its input: the end of the unit, or of the directive line it is in, is the
error "unterminated function-like macro invocation", and the name and the call's tokens are
dropped, as clang's `-E` prints it. The count follows clang under gnu17: `f()` of a macro with no
parameter is a call with none, of a macro with one an empty argument; a missing variadic argument
is an empty one, marked elided; fewer arguments than named parameters, or more than the
parameters, is clang's error - too many at the first argument past them (or the `(` or `,` before
an empty one), too few at the `)` - and the name is handed out as itself and the call's tokens are
dropped. A call's arguments live in an invocation slot (`PpInvocation`), one per nesting depth.

## 32. Substitution {#pp-substitute}

The replacement is built from the body in one pass (C11 6.10.3.1): a parameter that is an operand of
neither `#` nor `##` is replaced by its argument fully expanded, alone, as a barrier context, with
the called macro still enabled (it is disabled only when its replacement is pushed); an argument is
expanded once, when first needed. An operand of `##` is the argument as written, and `#` stringifies
it as written (section 35). `__VA_OPT__ ( ... )` in a variadic macro is its content, replaced the
same way, when the variadic argument expands to at least one token, as clang 22 decides under gnu17
(`F(EMPTY)` gives none), an empty argument in it a placemarker that the content keeps (C23 6.10.5.1:
`a ## __VA_OPT__(x 1)` of an empty `x` gives `a 1`), and it can be an operand of `#` and `##`. In a
function-like macro that is not variadic (clang's warning at the `#define`) `__VA_OPT__ ( ... )` is
empty and `# __VA_OPT__ ( ... )` is `""`; in an object-like macro it is no operator and stays as
written. The GNU `, ## __VA_ARGS__` removes the comma when the call wrote no variadic argument
(`G(1)`, and `F()` of a macro whose only parameter is variadic), with a `##` pasting the comma onto
the token before it (`elided_comma`); a written one keeps the comma and is not pasted onto it, and
an empty one, written or not, with a `##` after `__VA_ARGS__` keeps it pasted both ways (gnu17).

A token's space follows clang: a body token keeps its own, an argument's first token takes the
parameter's, an empty argument passes its space to the next token, and the replacement's first token
takes the macro name's `at_bol` and `has_space`. In `__VA_OPT__ ( ... )` the first token keeps its
own space and the token after it takes the `)`'s, a final placemarker's or, the contents dropped,
any space inside (`va_opt_tail_space`). An empty replacement gives both to the next token read
(`carry_bol`, `carry_space`), so `EMPTY x` at a line start leaves `x` starting it. Every token of
the replacement gets the call's index and the presumed place of the outermost name (`pline`,
`pname`), where clang's `-E` prints it.

## 33. Directive lines {#pp-expand-line}

`expand_line` expands the tokens of `pp.line` in place, as a barrier context, so a call in the
line cannot read past its end. `#include` then takes one `"..."` string literal, or the spellings
from `<` to `>` joined with a blank where a token has space (6.10.2p4, clang's choice: `LT a.h >`
names ` a.h `), a `<` with no `>` being clang's "expected '>'"; `#line` takes a number and an
optional name, anything but a number asking for "a positive integer argument" as clang does. In
an `#if` or `#elif` line the operand of `defined` - `defined X` and `defined ( X )`, written or
produced by a macro - is left as written, and so is the `< ... >` of `__has_include ( < ... > )`
and `__has_include_next`, which clang lexes as a header name (`#define linux 1` leaves
`<linux/version.h>`), and `__has_embed`'s - when a `>` follows on the line (`closed_ahead`; a `>>` or `>=` there splits, `ARCHITECTURE_EVAL.md` section 90); with
none the tokens after `<` are expanded, so a macro can bring the `>`. The parenthesized operand of the queries clang reads
unexpanded - `__has_feature`, `__has_extension`, `__has_builtin`, `__has_constexpr_builtin`,
`__has_warning`, `__is_identifier`, `__is_target_*`, `__building_module` - is left as written too
(`PP_UNEXPANDED_QUERIES`); any other operand, `__has_include`'s macro name and the attribute queries'
among them, is expanded, as clang expands it. An argument of a call in the line is pre-expanded
as anywhere else, with no operand left: `F(defined X)` of a defined `X` gives clang's `defined 1`.
The expanded line goes to the evaluator hook (`ARCHITECTURE_PP.md` section 11). A `_Pragma` in
the line is done there, as clang does it, and the rest of the line read on: `#if _Pragma("x") 1`
takes its group; in an `#include` line it is done too and leaves nothing behind, which no header
name can hold.

## 34. The expansion record {#pp-record}

Every expansion is a `PpCall` in `pp.expansion.calls`, in the order the calls are read; its index
is the C-IR's site id, unique in the unit. A call holds the macro, the name token's place, the call
the name came from (`parent`, -1 for the source: the call is written in that call's body), the call
whose argument `arg_k` was being macro-expanded when the name was read (`arg_of`, section 32), the
outermost call through both links (`outer`, itself at the top), whether it stands in a directive's
line (`in_line`: its tokens reach no reader, so no node is ever one), the presumed place of the
outermost name, and its end - the presumed line, and the physical line and column, of the `)` that
closes it, or of an object-like macro's name; of the call it came from when that token came from a
replacement, as a `)` a macro hands out ends the outer call there. A body's call is reached by
`parent` (`#define GET(i) CAST(int, i)`: `CAST`'s parent is `GET`, so a node both expand to lists
them outermost first by walking `parent`), and a call an argument writes by `arg_of`.

Its arguments are `PpCallArg` entries of `call_args`, each the file and byte range from its first
token to the end of its last (-1 when it is empty or not one stretch of a file), and where its text
as written lies (`text`), which `pp_call_arg_text` appends to a caller's buffer and
`pp_call_arg_view` gives in place for a `source` argument alone, its bytes valid for the whole unit
(a file buffer lives as long as the unit); for a `body` or `pooled` argument the view is null data,
since the `arg_text` pool moves as later arguments grow it:

- `source`: one stretch of a file buffer (`ARCHITECTURE_PP.md` section 5), when both ends are
  tokens of the source in one buffer and no directive line was read inside the argument
  (`PpInvocation.dirs`), nor inside the argument it is read in when an enclosing call's argument
  is being macro-expanded (`arg_of`): that argument's tokens were read before, so a call nested in
  it is a stretch only when the enclosing argument is one; the text is the file's, line splices
  removed.
- `body`: the call is written in one `#define` - its name and its `)` are tokens of the body of the
  macro whose replacement they stand in, and that `(` closes at that `)` - and the body splits into
  the arguments as read; the argument is a range of body tokens, the text their spellings with a
  blank where one has space. So `B(x)` in `#define A(x) B(x)` has the text `x`, as the call writes
  it, whatever argument `A` was given.
- `pooled`: any other argument - one a directive splits, or one whose tokens came from different
  places - spelled once, when the call is recorded, into the expansion's `arg_text` pool, a blank
  where a token has space, as the C-IR's `text` rule joins tokens.

The record's arrays grow geometrically, so a unit of a million calls makes a few dozen heap blocks
for it, and its readers (`pp_record.das`) allocate nothing for a token or a call. It is the one
source of macro facts Dumper C writes the C-IR's macro fields from (`docs/c-ir-spec.md` sections
6.2 and 6.3): a token gives its call (`PpOutToken.call`), its expansion place (section 55) and the
arguments it copies (section 56), a macro its `macros` entry (section 57). `compare/pp/`'s `--pp5`
holds the record against Dumper A's marks (`compare/pp/ARCHITECTURE.md#pp5`).

## 35. `#` and `##` {#pp-stringify}

`#` makes a string literal of its argument as written (6.10.3.2): the tokens' spellings with one
blank where a token has space (a newline in a call is one, section 31), none at either end, and `\`
and `"` escaped inside string and character literals, and a newline there (a raw string's: `\n`,
`\r`, `\r\n` or `\n\r`) the escape `\n`, as clang's `Lexer::Stringify` writes them; a final `\` left
unescaped is dropped with clang's warning "invalid string literal, ignoring final '\'" (`q(\)` is
`""`). The result is spelled in the `text` pool at the place of the `#`.

### Pasting {#pp-paste}

`##` joins the spellings of its left-hand token and its right-hand side's first token (6.10.3.3) into
one token in the left one's place: a run of letters, digits and `_` is a name or pp-number, other text
is lexed from the pp lexer's own buffer and must be one token, not OTHER; else clang's error "pasting
formed 'X', an invalid preprocessing token" stands at the operator and both tokens stay. Which `##`
pastes is clang's stream rule (`HashRun`): a body `##` after a token that is no operator's right-hand
side is an operator, its right-hand side the next token, a `##` included, and the next left-hand token
after a failed paste (`a ## ## ## b`: 'a##', '##b'); an argument's `##` is a token. An empty argument
or `__VA_OPT__` takes the `##` after it, else the last before it, by kind (`N(,2)` of `a ## ## b` is
`## 2`); an operator left last pastes nothing (C17 UB); else an empty operand is a placemarker. A pasted
name, interned, expands on rescan unless disabled; poisoned, clang's error (`ARCHITECTURE_PP.md` 54).

## 36. The builtin names {#pp-builtins}

A name with no macro definition that the preprocessor answers itself becomes one token, not
rescanned: `__LINE__` the presumed line of the end of its outermost call (the `)`, clang's rule for
a call over several lines) or, read from the source, its own; `__FILE__` the presumed file name of
the outermost call's name, `\` and `"` escaped, a newline or CR `\n`; `__FILE_NAME__` its last component; `__BASE_FILE__`
the main file's presumed name as clang walks the include stack to its top (`base_name_id`): its `#line` or line-marker name where the main file is, at the `#include` of the current file, or the name before its first open flag-1 line marker; `__FILE__` and `__BASE_FILE__` of a file's own path with the first entry of the caller's `file_macro_map` that names it replaced and every `.` component kept, as the native build from the root names it, a name a `#line` or line marker writes kept as written (`macro_path`); `__INCLUDE_LEVEL__` the files open below the current one; `__COUNTER__` 0, 1, ... in
the order read. Each value is spelled into the `text` pool directly, no string made. `__DATE__`,
`__TIME__` and `__TIMESTAMP__` show the time `pp_expand_start` is given, in UTC (`"Sep 9 2001"`,
`"01:46:40"`, `"Sun Sep 9 01:46:40 2001"`), the current time by default: clang shows
`SOURCE_DATE_EPOCH` the same way, which makes a unit's output reproducible and the oracle's
comparison exact; `__TIMESTAMP__` shows that time, not the file's, since the file provider has no
file times. clang's other builtin names, the `__has_*` family but `__has_cpp_attribute`, which clang
under C does not have, `__is_identifier`, `__is_target_*` and `__building_module`, are the `#if`
evaluator's (`ARCHITECTURE_EVAL.md` section 50): PP.3 hands them out as names in a directive line,
and `PpExpansion.is_builtin` tells `defined` they are there. In the text a feature query is replaced
by its answer (`text_query`, `pp_eval_query`), as clang does - its `(` read unexpanded, the operand
with expansion but for the queries clang reads unexpanded, `__has_c_attribute`'s answer with clang's
`L`, one the input ends in clang's error where the reader stands, with no answer - and an include
query is clang's error "must be used within a preprocessing directive", handed out as it is. A
`#define` of a builtin name no macro defines, or of a predefined `__STDC...` one (`language_builtin`), is clang's
warning "redefining builtin macro" (not "macro redefined") and the definition takes over; an `#undef` of one is
"undefining builtin macro" and removes the builtin for the rest of the unit, so `__LINE__` after `#undef __LINE__` is a name, as it is after a `#define`
and `#undef` of it (the directive layer calls `PpExpansion.macro_changed`).

`_Pragma ( string-literal )` reads its `(`, its operand and its `)` with expansion, as clang's
`Handle_Pragma` lexes them (6.10.9): `_Pragma(S)` of `#define S "pack(1)"` and
`_Pragma(STRINGIFY(...))` are pragmas. The literal's prefix and quotes are taken off, `\"` and
`\\` read as one character each, into the scratch lexer's buffer, and the text is lexed and done
as a `#pragma` line (`pp_pragma_line`) - into the pragma or pack ledger at the tokens handed out
before it, or `once`, `push_macro`, `pop_macro`. A `_Pragma` written in a macro's replacement
takes its place - the ledger entry's and its diagnostics' - from the expansion location, the
outermost call's name (section 55), where clang places it; one written in the source, a call's
argument included, keeps its own place, where clang's diagnostic shows it. The token after it
starts a line, as after the directive. While an argument is pre-expanded (section 32) a `_Pragma` is not done: its operand is
checked, given back unexpanded and handed out after the name, so the pragma is done at the
rescan, once for each use of the argument and at its place among the tokens, as clang delays it
(6.10.3.4p3): `TWICE(_Pragma("pack(8)"))` is two pragmas, and the pack of
`WRAP(struct A ...; _Pragma("pack(1)") struct B ...;)` stands after `A`. An argument `#` or `##`
takes as written does no pragma. Malformed, it is clang's error "_Pragma takes a parenthesized
string literal", and the token read where the `(`, the string or the `)` was expected is handed out
in its place - for a missing string after the tokens up to the `)` or a line start, the token
after them - as clang recovers: `_Pragma("x" y) z` leaves `y ) z`.

## 37. Known differences from clang

A nesting deeper than section 30's 1 MB stack holds overflows it where clang's own stack still
holds. A directive met while looking for a call's `(` is done before the name is handed out, so a
`#pragma` there is placed one token earlier than clang's `-E` prints it.

## 55. Expansion places {#pp-places}

A token has two places, as clang's `SourceManager` gives them: its spelling place, `tok` - where
its spelling was written, a body token in its `#define`, an argument's token in the call
(`pp_spelling_place`) - and its expansion place, the place of the outermost call's name
(`pp_expansion_place`): `calls[calls[call].outer].name`, two reads, or the token's own place for a
token of the source. Every token of a replacement carries the call whose replacement it is in, the
tokens of an expanded argument included, so `F(G(b))` hands out `G`'s tokens under `F`'s call and
places them at `F`; and since `outer` follows `arg_of` as well as `parent`, `G`'s call itself has
`F` as its outermost, as Dumper A nests a call its outermost call's arguments write. The presumed
place of the same name is already on the token (`pline`, `pname`, section 32).

A diagnostic stands where clang's `getFileLoc` puts it: a token of the source, and an argument's
token written there, at its own place; a token a macro's body wrote at that macro's use - the name
at the top of the body's `parent` links (`use_place`), so `F(G(a))` with a bad paste in `G` stands
at `G`. A body's token copied into an argument is the body's of a call made while that argument was
macro-expanded whose macro holds it, else of the call the argument is written in (`body_of_copy`); a
token a `#` or `##` made (`made`) is its maker's, the call spanning it for a paste keeping a written
operand's place. A paste error stands at its call's use, `##` the spelling. The token's own place is
kept as `spelling`, and a directive line's token carries its place the same way (`PpHeld.spelling`),
so an `#if` error at a macro's token - one made through an argument too (`FF(S(a))`) - stands at
that macro in the line.

## 56. Argument copies {#pp-copies}

Substitution (section 32) marks each token it puts in for a parameter as a copy of that argument:
`copy` is an index of the expansion's `copies`, a `PpArgCopy` of the call, the parameter, the copy
the token was in before (`outer`) and the call it was handed out under before (`from_call`, -1: the
source), entry 0 standing for none. So a token keeps the chain of every argument it went through, the
latest substitution first: with `#define B(y) [y y]` and `#define A(x) B(x) x`, each `t` of `A(t)`
inside the brackets is in `B`'s argument 0 and then `A`'s, the last one in `A`'s alone, and the
brackets in none; `A(B(t))` substitutes `t` into `B` during `A`'s prescan and the copy into `A` after,
so its chain is `A`'s argument, then `B`'s. A token of the source carries no copy, whatever token was
handed out before it. One entry covers a run of tokens that were in one copy before and handed out
under one call, and each use of a parameter makes its own run, so the entries grow with the
substitutions, not the tokens, and geometrically. An operand of `##` kept whole is a copy too; a
pasted token, a stringified one and a body token are none. `pp_each_copy` walks a chain and
`pp_is_copy_of` asks for one call and parameter; which node is the topmost copy is Dumper C's to tell
from its tree. `F(G(b))` hands `G`'s tokens out under `F`'s call, their copy entry's `from_call` naming `G`: `pp_each_holder` gives every call whose expansion holds a token (the call it came under and those through `parent`, then the same from each `from_call` of its chain, a call maybe twice).

## 57. Macro facts {#pp-macro-facts}

The C-IR's `macros` table takes, for each macro a marked expansion uses, its name, parameters, file
and line from `PpMacro`, its text and its uses. `pp_macro_markable` is the spec's rule for which
macros those can be: function-like, not variadic, no `#` or `##` in the body. `pp_macro_text` spells
the `#define` on one line from the working buffer's bytes of its line, from the name
(`PpMacro.buffer`, `at`, `stop`): continuations are already joined there, so a splice is no
separator (`a\` and `+x` on the next line give `a+x`, as the spec's "one blank between tokens the
source separated" reads), and each comment or run of blanks between two tokens is one blank,
literals kept, so `#define F(a,b ,c)` keeps its own spacing. `pp_macro_uses(m, k)` counts how many
times the full expansion holds argument `k`: each use of the parameter in the body, and each
argument of a function-like macro the body calls times that macro's own count for it; the name a
body calls is its one definition among the definitions the unit has made when asked, and -1 when it
made two that differ (`pp_same_definition`), and a call of the macro itself is a name, as its
painted name is. The count is -1 - unknown - for a variadic macro, a parameter that is an operand of
`#` or `##` or is called as a function, an argument passed to a callee whose own count is unknown,
and a parameter inside parentheses that follow a callee whose replacement can end in a macro's name
(its last token a macro's name, a `)`, or a parameter whose argument ends in a macro's name, a `)`
or a parameter of the caller), since the rescan may call that name with them (`#define F TWICE` and
`F(x)`, `K(0)(x)` with `#define K(a) TWICE`), the callee object-like or function-like;
`ID(floor)(x)` with `#define ID(op) op` calls a function, and counts. A macro on a cycle of macros
whose counts ask each other gives -1 for every parameter, whichever of them is asked first: the
macros being computed are a stack (`uses_stack`), and a call that meets one of them marks it and
every macro above it (`uses_cyclic`). Counts are kept (`uses_at`, `uses`) while the unit makes no
definition (`uses_generation`): a `#define` drops them, an `#undef` keeps them, since every
definition stays one the rule reads; so a count asked mid-unit is the count of the definitions made
so far, and asked again after the unit, the count of all of them.

