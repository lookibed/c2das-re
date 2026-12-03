# frontend Architecture - named universal character names

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes how the pp-token lexer (section 4) and the `#if` evaluator (`ARCHITECTURE_EVAL.md`) read a
named UCN, `\N{NAME}`: a C23 form clang 22 also takes under the project's `-std=gnu17`, where its
preprocessor reads the name in an identifier, a pp-number, an `#if` character constant and a `#line`
or line-marker file name, and passes every other literal through as spelled. The preprocessor reads
the first three as clang does, and not the last (section 92).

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
and last code point a row, in code point order.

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
name` at the name's first byte - the name as clang prints it (`pp_printable_name`): a control,
separator, private-use or noncharacter code point as `<U+XXXX>`, a byte that starts no UTF-8
character as `<XX>`, but an unassigned code point as itself, which clang escapes too - on a
directive's line too and not in a skipped group, where clang does not look the name up. `\N{}`, a
`\N{` no `}` closes on its line and a `\N` with no `{` are no UCN: the name ends before the
backslash, which first is an OTHER token alone, with no error.

A pp-number (`pp_number`) reads a UCN of every spelling - `\uXXXX`, `\UXXXXXXXX`, `\u{...}`,
`\N{...}` - by the identifier's checks: one clang refuses (`UcnFault`) or one naming Unicode
whitespace ends the number before its backslash - whose UCN is then read as the identifier rule
reads one first, so for delimited digits past 32 bits the backslash alone - and any other continues
it, a code point past U+10FFFF too, as clang lexes them. In an `#if` character constant (`named_escape`, `pp_eval.das`)
the escape's value is the code point, checked as a numeric UCN's; a missing `{`, a missing `}`, an
empty name and an unknown one are clang's four errors. The C-token stage sees the identifier's
symbol, the decoded name. A named escape in any other literal stays unread (`compare/pp`
`impl_ucn.c`), and so does a UCN, numeric or named, in a `#line` or line-marker file name
(`unescape_line_name`, section 10): its letter stands for itself as an unknown escape's does
(`a\u03b1` names `au03b1`), where clang decodes it and, refusing it, ignores the directive with its
error.
