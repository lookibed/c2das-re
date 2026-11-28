# compare/pp Architecture - the token oracle

Companion to `ARCHITECTURE.md` in this folder, its section 8.

## The token oracle {#pp6}

`--pp6` is the expansion oracle of section 5 over every corpus, with `gcc -E` as a second
reference. `--fast` names the fixtures, the own headers and c-testsuite (`PP6_FAST`); `--full`
adds gcc-torture, every project's units - Lua under its sidecar's defines, PureDOOM's units and
host and chibicc's units under theirs, the Rust checkout's projects (each translation unit and its
bench twin under `clang_args` and both sides' defines) - and every list of `corpus/`: mcpp's
`n.*`, `e.*`, `i.*` and `u.*`, `gcc.dg/cpp` with `c-c++-common/cpp`, tcc's `tests/pp`, sqlite's
amalgamation and shell, the 6.10.3.5 examples, the hide-set tests and ten macro-library units.
csmith has no fixed input, so no csmith unit is in a corpus.

A unit the preprocessor reads as clang does is clean. One it does not is read once more by
`gcc-14 -E -P` under `gcc_flags` of clang's flags: every flag gcc spells the same is kept,
`-std=gnu17` (clang's default C, written out) is added unless a standard is named, and `-target`
with its triple, which gcc has no twin of, is dropped - the native gcc-14 is that target. gcc's
output is token-dumped by clang and aligned with clang's stream as PP's is, its `#pragma` lines
counted against clang's. When clang and gcc disagree, the unit is implementation-defined: the
standard leaves the answer open and the preprocessor following clang there or not is no defect.
When gcc agrees with clang, or refuses the unit, the unit differs. In a corpus list, a unit clang
refuses is no reference failure: the preprocessor must refuse it too (`refusal_class`), else it
differs, unless gcc accepts it, which makes it implementation-defined; one both refuse is counted
apart, as nothing was compared. The suites and projects are `strict`: there a unit must be clean,
and neither list excuses anything.

`implementation_defined.txt` has `reference_failures.txt`'s shape - a path suffix, a tab, the
first difference as clang and gcc give it and the preprocessor's (`pp_answer`) - and fails closed
like it (`count_pp6`): an implementation-defined unit it does not name fails the run, printed with
the line that names it. `known_differences.txt`, of the same shape with a cause, names the
preprocessor's own differences on the corpus lists, its debt: a unit that differs passes only when
named there. A unit either list names that is clean is printed so the line is dropped. The run prints each unit not
clean with the preprocessor's differences, its errors and gcc's answer, a line per corpus (clean,
refused by both, implementation-defined listed and unlisted, known differences, differ, reference
failures, listed units clean) and
the total; it exits 1 when a unit differs or a disagreement or a reference failure is unlisted
(`pp6_exit_code`). gcc runs only on a unit that is not clean, and a `gcc-14` whose
`-dumpfullversion` is not `VERSIONS.md`'s `gcc:` pin answers nothing there, so the unit differs.
Preflight runs the `--fast` set as its `pp-oracle` gate and the `--full` set as its
`pp-oracle-full` lane, each corpus `--print-corpora` names in a process of its own.
