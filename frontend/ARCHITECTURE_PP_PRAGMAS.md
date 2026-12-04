# frontend Architecture - the pragma and pack ledgers

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes what the directive layer (`ARCHITECTURE_PP.md`) does with a `#pragma` line or a `_Pragma`
operator: the pragmas it acts on, the pack ledger the layout reads, the ledger of the rest, and the
diagnostics clang gives for their operands.

## 13. The pragma and pack ledgers {#pp-pragmas}

`pp_pragma_line` does the pragma whose tokens are in `pp.line`, of a `#pragma` line or of a
`_Pragma` operator (`ARCHITECTURE_EXPAND.md` section 36). `#pragma once` marks the file;
`push_macro` and `pop_macro` act on the macro table (`ARCHITECTURE_PP.md` section 12). `GCC system_header` and `clang
system_header` warn in the main file. `#pragma pack(...)` is a `PpPack` in `pp.packs`: `pack(N)`
sets, `pack()` resets to the target's default (0), `push[, tag][, N]` saves the alignment, `pop[,
tag][, N]` restores the last one saved, or the one `tag` names and every one after it, and `show`
shows it (8 for none); each entry keeps the alignment in force after it (`current`) and the tokens
handed out before it (`emitted`), for the layout phase. Its form, macro-expanded, is clang's
grammar: `(`, then `N`, `show`, or `push` or `pop` alone or with `, N`, `, tag` or `, tag, N`, then
`)` and the end of the line; N is 1, 2, 4, 8 or 16. Any other form gets clang's warning at clang's
token (`missing ')'`, `missing '('`, `unknown action`, `expected integer or identifier`, `extra
tokens`, the alignment's) and is an `ignored` entry that keeps the alignment, as clang's `-E` still
prints its line. The operands are read macro-expanded as clang's compile reads them (section 104);
with no expansion set, a `_Pragma` they expand to makes its entry `unprinted`, as `-E` prints the
pack line unexpanded (`expand_unprinted_operands`, shared with `STDC FENV_ROUND`, whose line `-E`
prints unexpanded too; `push_macro`, `pop_macro` and `GCC warning`/`error` expand their operands in
`-E`, so an entry made there is printed). The print view (`Preprocessor.print_view`, set by the token oracle, which
reads clang's `-E` stream) reads those operands as written, as `-E` neither expands them nor runs a
`_Pragma` among them: no `_Pragma`, `push_macro` or poison there acts, and the pack is read from its
tokens as spelled. A `pop` on an empty stack warns and is still an entry, one
naming both a tag and a value warns first; each pack warning is clang's compile's, not `-E`'s
(`compile`), so the print view raises none (`diagnose_compile`, `raise_pack_warning`), and no
`STDC` one either.

`#pragma align=<value>` shares the pack stack, as clang's Sema does (`read_align`, a `PpPack` with
`align` set): read macro-expanded, `packed` pushes 1, `natural`, `native` and `power` push the
default, `reset` pops, or with an empty stack and an alignment set sets the default back, and with
neither warns "#pragma options align=reset failed: stack empty"; `mac68k` is clang's error "mac68k
alignment pragma is not supported on this target" at the word `align`. A missing `=`, a missing
name, another name or a token after it is clang's warning at that token, the pragma ignored. The
ledger keeps its line too; the print view reads none of it, as `-E` does not. `#pragma options
align=<value>` is the same handler (`read_align` from the token after `options`), its warnings naming
`'#pragma options align'` or `'#pragma options'` as clang's do, and "expected 'align' following
'#pragma options'" for any other token after `options`.

`#pragma ms_struct on`, `off` and `reset` (`read_ms_struct`, read macro-expanded) are `PpPack` entries of
action `ms_struct` that keep the alignment; every entry carries `ms_on`, whether `ms_struct` is in force
after it, which the record layout reads where a definition starts
(`ARCHITECTURE_RECORDS.md#c-records-attributes`). Any other word, none, or `=` is clang's warning
"incorrect use of '#pragma ms_struct on|off' - ignored" at that token, a token after the word "extra
tokens at end of '#pragma ms_struct' - ignored"; neither makes an entry, and the ledger keeps the line.

Clang's compile checks the pack stack at two more places, each a `compile` warning that
`raise_pack_warning` keeps as the reader stands, so a system header's place shows none. When an
included file ends with an alignment other than the one in force at its `#include`, the warning
"the current #pragma pack alignment value is modified in the included file" stands at the
`#include`'s name (`PpFrame.pack_on_entry`, `include_at`): a value set back before the end, or the
same value set again, warns nothing, and each nesting level compares its own entry. At the end of the
translation unit every push still open (`PpPackSlot.pushed`, the place of its `pack` token or its
`_Pragma`'s) is "unterminated '#pragma pack (push, ...)' at end of file", the innermost first.
Clang's notes on both (the pragma that set the value, a `pack()` that a `pop` was meant for) are not
kept, as no PP diagnostic carries a note.

`#pragma GCC poison` and `clang poison`, `#pragma GCC error` and `GCC warning` are done
as `ARCHITECTURE_PP.md` section 54 says and are no entry: clang's `-E` prints no poison line, and a message is a
diagnostic. Every other pragma (`#pragma warning(...)`, `#pragma GCC ...`, `#pragma` alone) is a
`PpPragma` in `pp.pragmas`. `#pragma message` expands its operands first, as clang's `-E` prints them
expanded, so the entry of a `_Pragma` among them comes before its own. An entry keeps its place, the tokens handed out before it, and its tokens spelled with
a blank where the source had space, for the C-IR's ledger. `#pragma GCC dependency` checks its file
first (`dependency`), at the name: no `"name"` or `<name>` and an empty one are errors, a file the
search does not find fatal; the file's time goes uncompared, as the provider has none.

`#ident "text"` and `#sccs "text"` are directives clang's `-E` passes through as a line
`#ident "text"`. PP.2 keeps each as a `PpPragma` with `ident` set and `text` its string literal, so
an `-E`-style printer writes `#ident <text>` where `emitted` places it, and the C-IR's ledger sees
it among the pragmas. Anything but a plain or wide string literal after it is clang's error.

## 102. Diagnostic pragmas {#pp-pragma-diagnostic}

`#pragma clang diagnostic` and `#pragma GCC diagnostic` stay ledger entries, and their operands are
checked as clang's handler reads them, unexpanded (a macro naming an action or a string is not
replaced), each check a warning of clang's `-E` and compile alike (`diagnostic_operands`). Only one
that acts is an entry - a `push`, a `pop` that takes one, a severity with a known group and nothing
after it -, as clang's `-E` prints no line of the rest (`check_ledger_operands`); its text is the
line `-E` prints, the namespace, `diagnostic` and the action, a severity's joined string after them
in quotes, tokens after a `push` or `pop` dropped. The
word after `diagnostic` must be `push`, `pop`, `ignored`, `warning`, `error` or `fatal`: a token
that is no name warns "pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or
'pop'" at itself, a name that is none of them at the token after it, and none at all at the line's
end. `push` counts one (`diagnostic_pushes`); `pop` takes one, and with none to take warns "pragma
diagnostic pop could not pop, no matching push" at the token after it or the line's end; a token
after either is "unexpected token in pragma diagnostic". After a severity, plain string literals
are joined with their escapes read: none (a prefixed literal, a name, the line's end) is the error
"expected string literal in pragma diagnostic", a token after them "unexpected token", a value
shorter than three bytes or not `-W` or `-R` "pragma diagnostic expected option name (e.g.
\"-Wundef\")" at the first string, and a group clang does not know "unknown warning group
'<option>', ignored" there, the option printed as clang prints source text. An escape error in a
string is still read on, a missing hex digit a NUL that no group holds. A `-W` group is known when
the dialect's feature table answers `__has_warning` 1 for it (`frontend/predefined/`, generated from
the pinned clang), so with no table every `-W` group is unknown, as every `__has_warning` answers 0;
a `-R` group is known when it is one of clang's remark groups (`PP_REMARK_GROUPS`); `everything` is
known to both. A warning in a system header is dropped as any (`ARCHITECTURE_PP_SYSTEM.md`). The
severity a pragma sets does not change the PP's own diagnostics: the PP gives each warning as
clang's defaults do.

## 103. STDC pragmas {#pp-pragma-stdc}

`#pragma STDC ...` stays a ledger entry, and its operands are checked as clang's compile reads
them, each check a `compile` warning, as clang's `-E` gives none (`stdc_operands`). A name after
`STDC` that is not `FP_CONTRACT`, `FENV_ACCESS`, `CX_LIMITED_RANGE` or `FENV_ROUND` (case matters),
or no name, is "unknown pragma in STDC namespace" at it or the line's end. A switch takes `ON`,
`OFF` or `DEFAULT`, unexpanded: anything else, or nothing, is "expected 'ON' or 'OFF' or 'DEFAULT'
in pragma", a token after it "expected end of directive in pragma". `FENV_ROUND` reads its mode
macro-expanded (`fenv_round_mode`, after the ledger's text is taken, read as section 104 says; an
entry a `_Pragma` there makes is `unprinted`, as for a pack): no name is "expected
identifier in '#pragma FENV_ROUND' - ignored", a name no rounding mode spells "invalid or
unsupported rounding mode in '#pragma STDC FENV_ROUND' - ignored", a token after it "extra tokens at
end of '#pragma STDC FENV_ROUND' - ignored", and every mode read is "pragma STDC FENV_ROUND is not
supported" at the line's end, as clang does not implement it. A well-formed switch - its token
after the value aside - or `FENV_ROUND` with a mode alone is a pragma clang's parser takes only at
file scope or a compound statement's start: its entry's `scoped_col` is the column clang's error
names, the switch's name or the `FENV_ROUND` line's end; 0 for every other entry.

## 104. Operands read as clang's compile reads them {#pp-pragma-operands}

Clang's `-E` and its compile read a pragma's operands differently, and the two views follow them:
the print view (`Preprocessor.print_view`) is `-E`'s (section 13), and every other reader with an
expansion takes the compile's. There `pack`, `STDC FENV_ROUND`, `push_macro`, `pop_macro`,
`message`, `GCC warning`/`error` and `clang section` pull their operands one macro-expanded token at a time
(`pulled_operands`, the expansion's `operands_pull`), only as far as the handler's grammar looks
(`operand_at`, `operand_is`), so a `_Pragma` past the token a handler stops at never runs. A
`_Pragma` met while pulling is done as one, except a well-formed `pack` or `STDC` one - a pragma
clang's parser does, not its preprocessor (`parser_pragma`): that is one annotation token, an
operand the outer handler reads like any other, consumed and never applied, so it makes no entry
(`parser_pragma_well_formed`); a malformed one gives its warnings and the read goes on. An entry
another `_Pragma` makes while pulling is `unprinted`.

Where the reading ends decides what follows it (`operands_close`). When the last token read came from a macro or
is an annotation, and the line was not read to its end, the rest of the line, macro-expanded, and an OTHER token
at the line's end - clang's end of directive, which no C token is - go on to the token stream ahead of the next
line's tokens (`read_raw`), so the C parser meets them and refuses them by context at clang's place; else the
rest is dropped unread. A macro clang expands in place - one token, written in its body, that names no other
macro, called from the line itself (`expanded_in_place`, clang's trivial single-token expansion) - leaves no
expansion under way, so its token counts as the line's own. A `_Pragma` a macro's expansion made, and a pragma
run while an outer one's operands are pulled, drop their rest too, as clang does. A well-formed `STDC` switch
with a token after its value hands its line's end on alone, the token itself not. `push_macro`, `pop_macro`,
`message` and `GCC warning`/`error` meeting an annotation where their grammar wants another token are their
error there; `#pragma message` with no parenthesized string is clang's error in both views, a well-formed one
its warning, the text.

## 105. Pragma annotations in the C grammar {#pp-pragma-annotations}

clang's preprocessor hands its parser an annotation token for a pack that acts and for a well-formed
floating-point pragma (section 114); the C reader makes the same token (`CToken.annot`, a `CTok.UNKNOWN` token), placed where
clang places it - the word `pack`, a `_Pragma`, a `STDC` entry's `scoped_col` - and counted in
`unit.annots` so `c_token_index` maps an `emitted` count past it. The parser passes it by where clang's
does: a pack's at file scope, at a statement's place (a label then `}` with one between is clang's
`expected statement`), between a record's members and anywhere in declaration specifiers (a parameter's,
a member's, a type name's); an `align=` one's (`CAnnot.align`) where a pack's is but in declaration
specifiers; a `ms_struct` one's (`CAnnot.ms_struct`) at file scope and at any statement's place, while
between members it is clang's "this pragma cannot appear in struct declaration"; a floating-point one's at file
scope and a compound statement's start (section 115), while at
another statement's place or between members it is clang's placement error at its place. Anywhere else
it is refused as any `CTok.UNKNOWN` token is, with clang's text for that context: `expected expression`,
`expected identifier or '('`, `expected ';' after top level declarator` where clang places a missing
token, `expected parameter declarator`, `declaration of anonymous struct must be a definition`.

## 107. `#pragma clang section` {#pp-pragma-section}

`clang_section` reads `#pragma clang section` as clang's compile does, before its line goes into the
ledger: `kind = "name"` pairs to the line's end, the kind one of `bss`, `data`, `rodata`, `text` and
`relro`, the name one or more plain string literals concatenated. The operands are pulled one token at
a time (section 104) in the modes clang's handler lexes them: the first kind and every `=`
macro-expanded, so a macro may give a kind, an `=` or a whole pair; the name's literals and the token
after them, the next pair's kind, unexpanded (`raw_operand_at`, clang's `LexUnexpandedToken`), so a
macro there is no string literal or kind, while a macro's expansion under way goes on. A token that is
no kind, a kind without `=`, and a name that is no plain string literal are clang's errors at that
token ("expected one of [bss|data|rodata|text|relro] section kind in '#pragma clang section'",
"expected '=' following '#pragma clang section <kind>'", "expected string literal in pragma clang
section"), each ending the line. Each kind gives a name section flags (`section_kind_flags`), kept in
`pp.section_flags`; a name an earlier pair gave other flags is "this causes a section type conflict
with a prior #pragma section" at the kind, and an empty name gives none. Every error is the compile's,
so the print view raises none. The pragma changes no value a program computes, so the C-IR passes it
by, as Dumper A writes nothing for it.

## 108. Loop hints {#pp-pragma-loop-hints}

`#pragma clang loop`, `unroll`, `GCC unroll`, `nounroll`, `unroll_and_jam` and `nounroll_and_jam` are
read by `loop_hint` after their ledger entry is made, their operands macro-expanded as clang's compile
reads them (section 104). A well-formed one sets the entry's `hint` (the name clang's placement error
gives it; `GCC unroll`'s is `unroll`), its annotation column (the `#`'s, a `_Pragma`'s) and its options
in `pp.loop_options`, each with its category (vectorize, interleave, unroll, unroll_and_jam, pipeline,
distribute, vectorize_predicate), whether it is a count, a state's `disable`, and the name clang's
compatibility error gives it: `unroll(enable)`, `vectorize_width(4)`, `#pragma unroll(4)`, `#pragma
nounroll`, and `#pragma unroll` for a count of 0 or 1, which clang takes as `disable`. clang's handler
errors end the pragma with no hint, each at its token: "missing option; expected vectorize, ...",
"invalid option '<x>'; expected ...", "expected '('", "expected ')'"; a token after a complete form is
its warning "extra tokens at end of '#pragma <name>' - ignored", the pragma dropped, as is any operand
of `nounroll` and `nounroll_and_jam`. A count's tokens are read as clang's `ParseLoopHintValue` reads
them (`value_end`): to the `)` closing the option's or the `unroll`'s `(`, parentheses nesting, else to
the line's end; with no closing `)` it is "expected ')'" at the line's end, and an empty one the hint's
"missing argument; expected an integer value" (a state option's lists its states) at the token after
the `)`. A count that is an integer literal of any radix and suffix, a `-` before it allowed, is read
here by `pp_number_read` as the C reader reads one; `vectorize_width` also takes `(X, scalable)` and
`(X, fixed)` split at its first `,` outside parentheses, a second operand that is neither the
malformed-hint error at it (past a `)` there), and `scalable` or `fixed` followed by a `,` the
extra-tokens warning, the pragma ignored. A literal clang's lexer rejects (a bad digit, a `z` suffix,
past 64 bits), one of no integer type (a floating or imaginary one), one clang's parser rejects (0 for a
`clang loop` count, a negative one, one past `INT_MAX`, printed in decimal) and a state no option takes
("invalid argument; expected ...") are kept as the hint's `hint_error`, which the parser raises where it
takes the hint, as clang's parser does. Any other count is an expression clang's parser reads: its
tokens go to `pp.hint_tokens` (`hint_value`) with the place clang gives their end - the token after the
`)`, the `,` of a `vectorize_width` pair, else the line's end - and its option keeps them, the spelling
clang's errors print (`expression_text`), and whether 0 is allowed (`unroll`, `GCC unroll`,
`unroll_and_jam`) and decides a `disable` (`#pragma unroll`'s 0 or 1).

The C reader hands each such count on after the hint's annotation token, its tokens then a `hint_end`
annotation at the end's place (`hint_counts`). The parser takes the hints at a statement's place only
(`loop_hints`): each one's `hint_error` first, each count read as a constant expression to its
`hint_end` (a token left before it is clang's warning, passed by), then `expected statement` before a
`}`, "expected a for, while, or do-while loop to follow '#pragma <name>'" at a next token that is no
`for`, `while` or `do` (the first hint's name), and clang's check by category in hint order
(`c_loop_hint_conflict`): a second state or a second count of one category is "duplicate directives",
and a state with a count is "incompatible directives" when the state is `disable` or the category is
`unroll` or `unroll_and_jam`; each at the second option's pragma name, raised once the loop is read
(`loop_checked`), as clang's Sema checks the hints after its parser read the loop, while the errors
before it stand at the hint. When a count is an expression, the check waits for the builder, which has
its value (`ARCHITECTURE_CONSTS.md#c-consts-loop-hints`).
Between a record's members it is "this pragma cannot appear in struct declaration"; anywhere else it is
refused as any `CTok.UNKNOWN` token is. A hint changes no value a program computes, so the C-IR has no trace of it, as Dumper A's.

## 114. `#pragma clang fp` and `#pragma float_control` {#pp-pragma-fp}

Both read their operands macro-expanded, as clang's handlers do (`fp_pragma`), in the compile view
alone, keywords being no names (`pp.c_keywords`). `clang fp` takes options `contract`, `reassociate`,
`reciprocal`, `exceptions`, `eval_method` (whose `double` is a keyword), each `(value)`, a later value
of an option over an earlier one; `float_control` takes `(push)`, `(pop)` or `(precise|except[, on|off|push]
[, push])`. The first malformed token is clang's error with its text; a token past a whole form is its
warning and the pragma ignored. A well-formed one is an annotation at its name - a `_Pragma`'s operator -
as a `STDC` switch or `FENV_ROUND` is (`scoped_col`), carrying the options it sets (`PpPragma.fp`; a
`STDC` switch's `DEFAULT` is C's default). `__FLT_EVAL_METHOD__` is clang's builtin, 0; once an
`eval_method` pragma stands, its expansion is clang's error until the scope it stood in ends: the
brace depth of the tokens handed out marks it (`fp_eval_scope`), a block's at the token after its `}`,
as clang's compound statement restores its state once that token is read; `-E` acts on no pragma.

## 115. The floating-point options state {#pp-pragma-fp-state}

The parser holds clang's `FPOptions` (`CParser.fp`, a `CFpOptions`): every annotation above is acted on where it is
taken (`fp_act`) - file scope and a compound statement's start; elsewhere clang's placement error, `float_control`
push or pop outside file scope its Sema error. `float_control(precise, off)` sets the value-changing options and fast
contraction, `(precise, on)` clears them; it is refused under strict exceptions (the mode a pragma set, else strict
under `FENV_ACCESS ON`) or `FENV_ACCESS`, `(except, on)` and `FENV_ACCESS ON` while any of them is set,
`reassociate(on)` or `reciprocal(on)` once an `eval_method` pragma stands in an open scope (`fp_eval_set`). `clang fp`
options act in clang's order: reassociate, reciprocal, contract, exceptions, eval_method. The `float_control` stack
holds whole states (`fp_pushed`); a pop of an empty one is clang's warning. A compound statement restores the options
and `fp_eval_set` at its `}`. Each compound statement's `{` and external declaration's first token record the options
in force (`fp_mark`, `c_fp_at`); the builder reads them into `r.fp` there, so a constant expression and an operand
read the options of their place. Of them only `eval_method` changes the C-IR, as Dumper A's
(`ARCHITECTURE_EXPRS.md#c-exprs-operands`): `double` widens float operands to double, `extended` widens float and
double operands to `long double`, which is a double in the C-IR (docs/c-ir-spec.md), so its values are clang's
under `-mlong-double-64`. Contraction, reassociation and
exception modes change no value at -O0 but a folded NaN's sign (`ARCHITECTURE_EXPRS.md#c-exprs-nan-signs`).

## 111. `#pragma clang assume_nonnull` {#pp-pragma-nonnull}

`assume_nonnull` reads its word unexpanded, as clang's preprocessor does, and raises its errors in
both views, as `-E` raises them: a word other than `begin` or `end` is "expected 'begin' or 'end'"
at it or at the line's end, a token after the word "extra tokens at end of #pragma directive", a
`begin` inside a region "already inside '#pragma clang assume_nonnull'" and an `end` outside one
"not currently inside '#pragma clang assume_nonnull'", both at the pragma's name. A region
(`Preprocessor.nonnull_on`, its `begin` at `nonnull_at`) ends at its `end`; an `#include` inside it
is "cannot #include files inside '#pragma clang assume_nonnull'" at the `#`, found or not
(`nonnull_include`), and the end of the file inside it is "'#pragma clang assume_nonnull' was not
ended within this file" at the `begin`'s pragma name (`nonnull_file_end`); each ends the region.
The pragma changes no value a program computes, so the C-IR passes it by, as Dumper A writes nothing
for it.

## 112. `#pragma clang __debug` {#pp-pragma-debug}

`clang_debug` reads the command and its operand unexpanded, in both views but `dump`'s missing
operand, a warning of clang's parser. With no command, or a token that is no name, it is "missing
debug command"; `dump`, `macro` and `module_lookup` with no operand "missing argument to debug
command '<command>'"; `module_lookup X` "unable to find module 'X'" and `module_map X` "unknown
module 'X'", as the unit has no module map, `module_map` with no name the error "expected module
name"; any other command "unexpected debug command '<command>'". `llvm_unreachable` and `assert`
do nothing in a release clang. The C-IR passes each of these by, as Dumper A converts the unit. The
commands that crash, hang or stop clang (`crash`, `parser_crash`, `llvm_fatal_error`,
`overflow_stack`), those that write to clang's streams (`dump` and `macro` with an operand,
`diag_mapping`, `sloc_usage`) and `captured`, whose statement Dumper A does not convert, mark their
entry `refused`, refused as Dumper A refuses them (`ARCHITECTURE_PARSER.md#c-tokens`).

## 113. `#pragma clang module` {#pp-pragma-module}

`clang_module` reads its words unexpanded, in both views, as clang does with no module map and no
`-fmodules`, as Dumper A runs it: `begin M` is "must specify '-fmodule-name='M'' to enter this
module" (`submodule of this module` for a dotted name) at the name, `end` "no matching '#pragma
clang module begin' for this '#pragma clang module end'" at the word after "extra tokens at end of
#pragma directive" at a token after it, `import M` and `load M` the fatal "module 'M' not found" at
the name, and each with no name "expected module name" at the line's end. `build` marks its entry
`refused`, as clang compiles no module there and Dumper A refuses the unit; `endbuild`, another word
and none change nothing.
