# compare/pp Architecture - the token oracle

Companion to `ARCHITECTURE.md` in this folder, its section 8.

## The token oracle {#pp6}

`--pp6` is the expansion oracle of section 5 over every corpus, with `gcc -E` as a second
reference. `--fast` names the fixtures, the own headers, c-testsuite and the committed lists of
the oracle's own fixtures, which need no fetch (`corpus/pp6.txt`, `std.txt`, `hideset.txt`,
`hideset2.txt`; `PP6_FAST`); `--full` adds gcc-torture, every project's units - Lua under its
sidecar's defines, PureDOOM's units and host and chibicc's units under theirs, the Rust checkout's
projects (each translation unit and its bench twin under `clang_args` and both sides' defines) -
and every other list of `corpus/`: mcpp's `n.*`, `e.*`, `i.*` and `u.*`, `gcc.dg/cpp` with
`c-c++-common/cpp`, tcc's `tests/pp`, sqlite's amalgamation and shell and ten macro-library units.
csmith has no fixed input, so no csmith unit is in a corpus. A corpus that is unknown, missing or
empty, a list unit whose file or `-I` folder is missing - a fetch not run, a pin moved past the
list - and a unit the preprocessor cannot open are errors (`pp6_corpus`, `run_set_pp6`), never a
unit refused by both; so is a run that names no corpus and no unit (`run_pp6`), which would compare
nothing.

A unit the preprocessor reads as clang does is clean. One it does not is read once more by
`gcc-14 -E -P` under `gcc_flags` of clang's flags: every flag gcc spells the same is kept,
`-std=gnu17` (clang's default C, written out) is added unless a standard is named, and `-target`
with its triple, which gcc has no twin of, is dropped - the native gcc-14 is that target.
`__TIMESTAMP__` is defined to clang's value at `ORACLE_EPOCH` (`GCC_TIMESTAMP`), as gcc takes it
from the file's time. gcc's output is token-dumped by clang (`gcc_answer`). clang and gcc
disagree when their streams differ by kind or spelling - line starts left out, as `-P` lays lines
out as each printer likes - or their `#pragma` line counts differ, or clang refuses the unit and gcc
accepts it. The unit is implementation-defined only when they disagree and the preprocessor's
stream is gcc's, compared as it is with clang's - kind, spelling and line start, the same pragma
count, no error of its own: the standard leaves the answer open, and the preprocessor gives one of
the two. A preprocessor that is neither clang nor gcc differs, whatever clang and gcc do, and so
does a unit gcc agrees with clang on or refuses.

In a corpus list, a unit clang refuses is no reference failure. It is refused by both only when
the preprocessor's first error stands where clang's first error does, the same presumed file base
name and line (`refused_alike`): an error elsewhere is another refusal, which hides whatever the
preprocessor accepted up to clang's. Otherwise the unit goes to gcc as any other, and is
implementation-defined only when gcc accepts it and the preprocessor's stream is gcc's. Each unit
refused by both is printed with both first errors. The suites and projects are `strict`: there a
unit must be clean, and neither list excuses anything.

clang's `-E` consumes `#pragma GCC system_header` and `#pragma GCC dependency` and prints no line
for them, and the preprocessor's ledger keeps them as it keeps every pragma
(`frontend/ARCHITECTURE_PP.md#pp-pragmas`), so the oracle counts them on neither side
(`clang_consumes_pragma`).

A unit's difference line is gcc's part - clang's and gcc's first difference, `clang refuses, gcc
accepts`, `gcc agrees with clang` or `gcc refuses` - then the preprocessor's (`pp_answer`): its
first difference from clang, that it accepts what clang refuses, where both first errors stand,
its first error, or its pragma count (`pp6_difference`). `implementation_defined.txt` holds a path
suffix, a tab and that line; `known_differences.txt` - the preprocessor's own differences on the
corpus lists, its debt - a path suffix, the line and its cause, tab-separated. Both pin the line:
an entry passes its unit only when the run gives that line (`count_pp6`), so a listed unit whose
difference changed fails, printed with the line that lists it now (`list it:`, `known
difference:`). Both fail closed: an implementation-defined unit or a difference neither names
fails the run, and so does a line naming a unit that is clean or refused by both, and - in a
`--full` run, or `--check-lists`, which compares nothing - a line of either list or of
`reference_failures.txt` naming no unit of the full set (`pp6_lines_in_no_corpus`).

The run prints each unit not clean with the preprocessor's differences, its errors and gcc's
answer, a line per corpus (clean, refused by both, implementation-defined listed and unlisted,
known differences, listed with another difference, differ, reference failures, listed units
clean, list lines in no corpus) and the total; it exits 1 on any failure above (`pp6_exit_code`).
gcc runs only on a unit that is not clean, and a `gcc-14` whose `-dumpfullversion` is not
`VERSIONS.md`'s `gcc:` pin answers nothing there, so the unit differs. Preflight runs the `--fast`
set as its `pp-oracle` gate and the `--full` set as its `pp-oracle-full` lane, `--check-lists`
first, each corpus `--print-corpora` names in a process of its own.

Open points - corpora that compare nothing yet. chibicc's ten units all stop at `<glob.h>` and
`<libgen.h>`, which the own header set lacks, so `reference_failures.txt` lists every one and the
strict corpus compares no token. sqlite's amalgamation stops at `<pthread.h>` and its shell at
`<pwd.h>`, and p99's unit at `<iso646.h>`; clang and gcc stop there too, so each is refused by
both. `<iso646.h>` is a standard header (C95) the own set is to add; the others are POSIX headers
outside it by decision.

A NUL byte inside a literal is a token clang's lexer and the preprocessor both keep whole (a
`string_literal` of the byte's quotes), and `clang -E` prints it; but a das string ends at its first
NUL, so the oracle's capture of clang's `-dump-tokens` text stops at the byte and each spelling of
the preprocessor's ends there. A unit holding one compares no clang token past it: its difference
is the oracle's reading, not the preprocessor's, and `known_differences.txt` names it as that
(`warning-zero-in-literals-1.c`). The capture (`run_and_capture`) and the spellings (`pp_spelling`)
are das strings; the copy `clang_output_tokens` dumps for a `#` line is written from the bytes.
