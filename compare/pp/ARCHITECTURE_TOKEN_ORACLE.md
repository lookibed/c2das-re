# compare/pp Architecture - the token oracle

Companion to `ARCHITECTURE.md` in this folder, its section 8.

## The token oracle {#pp6}

`--pp6` is the expansion oracle of section 5 over every corpus, clang the one reference.
`--fast` names the fixtures, the own headers, c-testsuite and the committed lists of
the oracle's own fixtures, which need no fetch (`corpus/pp6.txt`, `std.txt`, `hideset.txt`,
`hideset2.txt`, `pragma_operands.txt` - pragmas whose operands come from a macro; `PP6_FAST`); `--full` adds gcc-torture, every project's units - Lua under its
sidecar's defines, PureDOOM's units and host and chibicc's units under theirs, the Rust checkout's
projects (each translation unit and its bench twin under `clang_args` and both sides' defines) -
and every other list of `corpus/`: mcpp's `n.*`, `e.*`, `i.*` and `u.*`, `gcc.dg/cpp` with
`c-c++-common/cpp`, tcc's `tests/pp`, sqlite's amalgamation and shell and ten macro-library units.
csmith has no fixed input, so no csmith unit is in a corpus. A corpus that is unknown, missing or
empty, a list unit whose file or `-I` folder is missing - a fetch not run, a pin moved past the
list - and a unit the preprocessor cannot open are errors (`pp6_corpus`, `run_set_pp6`), never a
unit refused by both; so is a run that names no corpus and no unit (`run_pp6`), which would compare
nothing.

A unit the preprocessor reads as clang does is clean; one it reads otherwise differs. The clang
is Dumper A's (`default_clang`, `$PATH_TO_LIBCLANG/bin/clang`), and nothing here checks its
version against `VERSIONS.md`'s pin yet (queue row 272b). No other preprocessor votes: where clang
and the preprocessor disagree the difference is the preprocessor's defect, a line of
`known_differences.txt` whose cause names the queue row that closes it.

clang's side is clang's own token stream, the one its preprocessor hands out. Its `-E -P` text,
re-lexed by `-dump-tokens` (`ARCHITECTURE.md#flags`), gives each token its printed line, `at_bol`
and the pragma lines, but the printer sets two tokens side by side where its rule for C sees no
paste and the lexer reads one: two colons print as `::`, and a name `u`, `U`, `u8`, `R` or `LR`
beside a literal as one prefixed literal - prefixes the rule knows only in C++ (`L` gets its
blank). So every unit is also token-dumped itself under the same flags at `ORACLE_EPOCH`
(`clang_unit_tokens`, three clang processes a unit), and where the two part the same bytes
otherwise the printed run takes the own stream's tokens, placed at their bytes (`clang_as_own`).
Elsewhere the printed tokens stand, as `-E` is the stream the preprocessor's print view follows: a
name the printer writes otherwise (a UCN as UTF-8), and a stretch where the two streams differ -
`#embed`'s list, which the own stream holds as one annotation, or a pragma `-E` prints and leaves
unrun - up to the next pair of tokens they spell alike.

In a corpus list, a unit clang refuses is no reference failure. It is refused by both only when
the preprocessor's first error stands where clang's first error does, the same presumed file base
name and line (`refused_alike`): an error elsewhere is another refusal, which hides whatever the
preprocessor accepted up to clang's. Otherwise the unit differs, and so does one the preprocessor
accepts. Each unit refused by both is printed with both first errors. The suites and projects are
`strict`: there a unit must be clean, and the list excuses nothing.

clang's `-E` consumes `#pragma GCC system_header` and `#pragma GCC dependency` and prints no line
for them, and the preprocessor's ledger keeps them as it keeps every pragma
(`frontend/ARCHITECTURE_PP_PRAGMAS.md#pp-pragmas`), so the oracle counts them on neither side
(`clang_consumes_pragma`).

A unit's difference line is the preprocessor's part alone (`pp_answer`, `pp6_difference`): its
first difference from clang, `clang [...] | pp [...]`; on a unit clang refuses, `pp accepts what
clang refuses at <file>:<line>: <clang's error text>` - clang's first error place and text, so a
change in clang's refusal changes the line - or where both first errors stand; its first error; or
its pragma count. `known_differences.txt` - the preprocessor's own differences on the corpus lists,
its debt - holds a path suffix, the line and its cause,
tab-separated (`--known-differences` reads another file in its place, the way a test pins the class
with no debt committed). It pins the line: an entry passes its unit only when the run gives that
line (`count_pp6`), so a listed unit whose difference changed fails, printed with the line that
would list it now (`known difference:`). It fails closed: a difference it does not name fails the
run, and so does a line naming a unit that is clean or refused by both, and - in a `--full` run,
or `--check-lists`, which compares nothing - a line of it or of `reference_failures.txt` naming no
unit of the full set (`pp6_lines_in_no_corpus`).

The run prints each unit not clean with the preprocessor's differences and its errors, each known
difference with its cause, a line per corpus (clean, refused by both, known differences, listed with
another difference, differ, reference failures, listed units clean, list lines in no corpus) and the
total; it exits 1 on any failure above (`pp6_exit_code`). No gcc runs. Preflight runs the `--fast`
set as its `pp-oracle` gate and the `--full` set as its `pp-oracle-full` lane, `--check-lists`
first, each corpus `--print-corpora` names in a process of its own; a green corpus's log keeps its
totals line and every known difference with its cause.

Open points - corpora that compare nothing yet. sqlite's amalgamation stops at `<pthread.h>` and its shell at
`<pwd.h>`, and p99's unit at `<iso646.h>`; clang stops there too, so each is refused by both. `<iso646.h>` is a standard header (C95) the own set is to add; the others are POSIX headers
outside it by decision.

A NUL byte inside a literal is a token clang's lexer and the preprocessor both keep whole (a
`string_literal` of the byte's quotes), and `clang -E` prints it; elsewhere both read it as
whitespace. Each side reaches the comparison through the oracle's text (`ARCHITECTURE.md#flags`), so
a unit holding one compares past it like any other byte.
