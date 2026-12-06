# frontend Architecture - named universal character names

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes how the pp-token lexer (section 4) and the `#if` evaluator (`ARCHITECTURE_EVAL.md`) read a
named UCN, `\N{NAME}`: a C23 form clang 22 also takes under the project's `-std=gnu17`, where its
preprocessor reads the name in an identifier, a pp-number, an `#if` character constant and a `#line`
or line-marker file name, and passes every other literal through as spelled. The preprocessor reads
all four as clang does (section 92).

## 91. The name table {#pp-ucn-table}

`pp_ucn_names.das` is generated, never written by hand: `das compare/pp/run.das -- --ucn-names`
(`compare/pp/pp_ucn_gen.das`) reads `UnicodeData.txt` and `NameAliases.txt` of the Unicode version
the `VERSIONS.md` `unicode:` line pins - 15.1.0, the version of clang 22.1.8's own table - from
`fetch/unicode/<version>/`, where `scripts/fetch_unicode.sh` downloads them at their pinned hashes;
the data itself is never committed. A test of `compare/tests/test_pp_oracle.das` regenerates the
table and fails when the committed one differs, and skips where the data is not fetched; the
preflight `env` gate fetches it under the tests lane.

The table holds the names clang's holds: every explicit name of `UnicodeData.txt` and the
correction, control and alternate aliases - not the abbreviations (`BOM`) nor the figments
(`PADDING CHARACTER`), which clang does not know, nor the Unicode 1 names. Names derived from a code
point are not rows: a range row pair `<CJK Ideograph..., First/Last>` or `<Tangut Ideograph...>`
gives a range of `CJK UNIFIED IDEOGRAPH-` or `TANGUT IDEOGRAPH-` names (the Unicode rule NR2),
explicit names spelled `<prefix>-<their own code point in hex>` - the compatibility ideographs,
Khitan, Nushu - are gathered into ranges of their prefix, Hangul syllables are derived by rule
(section 92), and the other range pairs (surrogates, private use) name nothing. A range pair the
generator has no rule for, or a name given twice, stops it.

`UCN_NAME_BLOCKS` holds the names sorted by their bytes, 16 to a string, front-coded: each name is
one byte `#` + n, n the bytes it shares with the name before it in the block (0 for the first, at
most 56 so the byte stays printable and needs no escape in a das string), the rest of the name, `:`
and its code point in hex, a `,` between two. That is a third of the bytes of the same names as a
`table<string; uint>` literal, and a lookup needs no index built at load: it binary-searches the
blocks by their first name, which each spells whole, then reads one block (`pp_ucn_name`).
`UCN_DERIVED_PREFIXES` and `UCN_DERIVED_RANGES` hold the derived ranges, one prefix and its first
and last code point a row, in code point order. `UCN_ESCAPED_RANGES` holds the code points from U+0080 on that clang's diagnostics print
as `<U+XXXX>` (section 93), from the same `UnicodeData.txt`: every one whose general category is no
letter, mark, number, punctuation, symbol, space separator or format character - controls, line and
paragraph separators, surrogates, private use and the unassigned - in ordered first-last ranges.

## 92. Reading a name {#pp-ucn-names}

`pp_ucn_name` maps a name's bytes to its code point as clang 22 does, by the exact bytes - case and
blanks count, so `cjk unified ideograph-4e00` and ` LATIN ...` name nothing. A Hangul syllable is
`HANGUL SYLLABLE ` and the longest leading consonant, vowel and trailing consonant short names in
turn (the Unicode 3.12 jamo tables), with nothing after them; a derived name is its prefix and
upper-case hex digits, leading zeros allowed, at most 64 bits, in its prefix's range; any other name
is looked up in the table (section 91). Clang's recovery of a loosely matching name - an identifier
and a note after its error - follows an error, so the pp-token stream does not carry it.

The name runs from `\N{` to the first `}` of its line. In an identifier (`identifier_or_ucn`) a
named UCN whose name resolves is the numeric UCN of its code point: the same checks end the name or
refuse it (section 4), the same symbol is interned (`decode_name`), and the token keeps its
spelling. A name clang does not know ends the identifier before the backslash; first, the `\N{...}`
through its `}` is one OTHER token with clang's error `'<name>' is not a valid Unicode character
name` at the name's first byte - the name printed as section 93 prints source text - on a
directive's line too and not in a skipped group, where clang does not look the name up. `\N{}`, a
`\N{` no `}` closes on its line and a `\N` with no `{` are no UCN: the name ends before the
backslash, which first is an OTHER token alone, with clang's warning (section 94).

A pp-number (`pp_number`) reads a UCN of every spelling - `\uXXXX`, `\UXXXXXXXX`, `\u{...}`,
`\N{...}` - by the identifier's checks: one clang refuses (`UcnFault`) or one naming Unicode
whitespace ends the number before its backslash - whose UCN is then read as the identifier rule
reads one first, so for delimited digits past 32 bits the backslash alone - and any other continues
it, a code point past U+10FFFF too, as clang lexes them. In an `#if` character constant, a `#line`
or line-marker file name and a `#pragma GCC warning` or `error` string (`pp_read_escape`,
`pp_eval.das`) the escape's value is the code point, checked as a numeric UCN's; a missing `{`, a
missing `}`, an empty name and an unknown one are clang's four errors. The C-token stage sees the
identifier's symbol, the decoded name. A named escape in any other literal stays unread
(`compare/pp` `impl_ucn.c`), as clang's `-E` passes it through.

## 93. Printing source text in a message {#pp-ucn-printing}

A diagnostic that quotes source bytes prints them as clang's `pushEscapedString` does, through one
function, `pp_printable_name` (`pp_printable_text` for a string): printable ASCII and the blanks -
space, tab, newline, vertical tab, form feed, carriage return - as themselves, any other ASCII byte
as `<U+XXXX>`, a well-formed UTF-8 character as itself unless `UCN_ESCAPED_RANGES` holds its code
point (section 91), then as `<U+XXXX>`, and a byte that starts no UTF-8 character as `<XX>`. The
quoting messages are an unknown name's, `#error` and `#warning` text, `#pragma GCC warning` and
`error` text, a pop_macro name, a header not found, a paste that forms no token and a number's
invalid suffix. A probe of every code point through `#pragma GCC warning` under clang 22.1.8 prints
exactly the table's code points escaped. An identifier clang quotes - a macro redefined, a
function-like macro not defined - is printed raw, as clang prints an identifier.

## 94. A backslash that spells no UCN {#pp-ucn-failed}

A backslash the lexer hands out alone as an OTHER token, before a `u`, `U` or `N`, is read again as
clang's `tryReadUCN` reads it (`failed_ucn`), and what clang says of it is a lexer diagnostic at the
backslash: no hex digit after `\u` or `\U`, fewer than four or eight, a delimited `\u{` or `\N{`
no `}` closes on its line, an empty `{}` and a `\N` with no `{` are clang's -Wunicode warnings
(`treating as '\' followed by identifier` and its delimited forms); a delimited `\U{` is clang's
error `\U used with no following hex digits`, and digits past 32 bits, closed or not, its error
`hex escape sequence out of range` at the letter. Each is given on a directive's line too and
none in a skipped group, which clang lexes raw.

## 95. Characters that look like others in a name {#pp-ucn-lookalikes}

Clang's lexer warns of a UTF-8 character it takes into a name or a pp-number past the token's first
character when its homoglyph table holds it (`ID_LOOKALIKES`, `diagnose_lookalikes`): the
invisible ones (U+00AD, U+200B to U+200D, U+2060 to U+2064, U+FEFF) "identifier contains Unicode
character <U+XXXX> that is invisible in some environments", the others "treating Unicode character
<U+XXXX> as an identifier character rather than as 'c' symbol" with the ASCII symbol each looks
like. The table is clang 22's, read off its `-E` over every code point; a code point Annex D does
not admit is no name character and so never reaches it. Its `-E` warns of none at a name's first
character, which it lexes as preprocessed output, nor of a UCN spelling one; the warning stands at
the character's byte, on a directive's line too and in no skipped group.
