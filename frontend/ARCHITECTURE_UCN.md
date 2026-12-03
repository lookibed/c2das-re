# frontend Architecture - named universal character names

Companion to `ARCHITECTURE.md` in this folder; section numbers are unique across the family. It
describes how the pp-token lexer (section 4) and the `#if` evaluator (`ARCHITECTURE_EVAL.md`) read
a named UCN, `\N{NAME}`: a C23 form clang 22 also takes under the project's `-std=gnu17`, where it
reads the name in an identifier, a pp-number and an `#if` character constant, and leaves it unread
in every other literal.

## 91. The name table {#pp-ucn-table}

`pp_ucn_names.das` is generated, never written by hand: `das compare/pp/run.das -- --ucn-names`
(`compare/pp/pp_ucn_names.das`) reads `UnicodeData.txt` and `NameAliases.txt` of the Unicode version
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
