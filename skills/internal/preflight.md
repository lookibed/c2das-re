# Preflight - the gates a change clears before it is pushed

`scripts/preflight.sh` runs the **fast tier** serially and stops at the first red:
`env`, `native`, `untracked`, `format`, `lint`, `shortcut`, `compile`, `ast-verify`,
`md-ascii`, `review-md`, `pp-oracle`, `parse-counts`, `criteria`. `--full` adds the **tests lane**, the token oracle's
**`pp-oracle-full` lane** and the **`parser-ab` lane** after it. The tests lane is every dastest suite folder `suite_order` in the
script lists, which `--list-gates` prints (`probes/`, `dasCRuntime/tests`, `c_runtime/tests`,
`frontend/tests`, `frontend/include/tests`, `converter/tests`, `lua/tests`, `perf/tests`,
`ports/tests`, `metrics/tests`, `compare/tests`, `doom/tests`, `tests/`; a folder that does not exist is skipped); a diff to that list changes this
paragraph. The lane runs up to `--jobs N` suites at once (default 4) inside the preflight's own
process tree, so one `heavy` job covers it; each suite's output is buffered and printed in
`suite_order` once it and every suite before it have ended, and the lane is red when any suite
is. At `--jobs 4` the full tier's job peaked at 3.6 GB under an 8 GB cap and 4.0 GB under
the default 4 GB one (cgroup `memory.peak`; 2.0 GB sequential), so its `heavy` job takes `--max 6G`. `--jobs 1` is the sequential lane: one suite after another, single-threaded, output
streamed. `PREFLIGHT_TEST_GROUPS="<a> <b>;<c>"` replaces the lane's suites (`;` between groups
that may run at once, a space between suites that run one after another, printed in the order
named): the way a pull request runs only the suites its diff touches (`AGENTS.md`), and the hook
`tests/test_preflight.das` drives with stand-in suites. `--only <gate>` runs one gate (`--only
tests` runs the lane alone), `--skip <gate>` drops one. `PREFLIGHT_BASE` names the diff base
(default `origin/main`; the root commit when that ref is absent). The format, lint and compile
gates cover the `.das` files under the folders `das_dirs` in the script lists, outside `fetch/`
and `work/` (`PREFLIGHT_DAS_DIRS` replaces that list, the hook `tests/test_preflight.das` drives the
lint gate with); a folder of house `.das` code outside that list is a defect of the script.

| Gate | What it runs | Red means |
|---|---|---|
| env | `scripts/verify_daslang.sh`; `$PATH_TO_LIBCLANG/bin/clang --version` equal to the `libclang:` line of `VERSIONS.md` (every clang oracle reads that clang's dump, and another version's dump differs: a wrong clang shows up as fake oracle differences); `fetch/dasFlex` no symlink, then `scripts/fetch_dasflex.sh` (dasFlex into `fetch/dasFlex/` at its `VERSIONS.md` pin, the module folder `das` loads); `fetch/dasBison` no symlink, then `scripts/fetch_dasbison.sh` (dasBison into `fetch/dasBison/` at its pin, likewise); under the tests lane also `lua/fetch.sh`, `scripts/fetch_unicode.sh` (the Unicode data `compare/tests` regenerates the named-UCN table from) and `chibicc/fetch.sh` (the native chibicc `chibicc/tests` compares the converted one with), so a missing fetch stops the run before the first suite, not at the last | the toolchain lacks a part, `DASLANG_ROOT` is behind the `VERSIONS.md` pin, or the dasFlex or dasBison checkout has local changes |
| native | `scripts/build_crt.sh` | `dasCRuntime/` (the `crt` module) does not build against `DASLANG_ROOT` |
| untracked | `git ls-files --others --exclude-standard` | an untracked file exists: commit it, ignore it with a reason, or delete it |
| format | `utils/das-fmt/dasfmt.das -- --verify` per `.das` file of every `.das` folder outside `fetch/` and `work/`; the first unformatted file is named | a file is not formatted: run the formatter (MCP `format_file` or the CLI) |
| lint | each corpus a `%c_import~` module of the tree imports a C file from (`import_fetches` in the script, `PREFLIGHT_IMPORT_FETCHES` replacing it: `suites/c_testsuite/fetch.sh`, for the `c_import/tests` modules that import c-testsuite files) fetched first, then `utils/lint/main.das` over every `.das` folder outside `fetch/` and `work/`, LINT019 off, under `DAS_LOG_LEVEL=warning` (any output is read as findings, and a compile's LOG_INFO lines are none) | a fetch fails (`<script> cannot fetch the corpus a %c_import~ module of the tree imports`); a finding: fix it; a `// nolint:CODE` needs its reason and is for a known false positive only |
| shortcut | `scripts/shortcut_check.sh --repo <repo> <base> HEAD`: `git diff -U3 <base>...HEAD` (the diff from the merge base, committed work only), every added line that is a refusal arm of a `converter/`, `frontend/` or `compare/` test (`rejects(`, `.ok, false`, `success(!x.ok`, `refuse(` / `refuses(`, a `def` line aside), a line of `compare/pp/known_differences.txt`, `implementation_defined.txt`, `reference_failures.txt` or a `suites/*/skip.txt` (a blank or `#` line aside), or an `UNKNOWN` of a `.md` or `.txt`; the uncited lines and the count `N uncited line(s)` printed. `PREFLIGHT_SHORTCUT_REPO` names the repository the check reads (default this one), the hook `tests/test_shortcut_check.das` drives the gate with | such a line carries no citation on it or within the 3 diff lines above: `spec: <file>:<line>`, `queue row N` or `clang refuses`, for an `UNKNOWN` `probe: <path or command>`; or the diff cannot be read |
| compile | the same fetches, then `daslang -compile-only` per `.das` outside `fixtures/`, `fetch/` and `work/` | a fetch fails, or a file does not compile |
| ast-verify | the same fetches, then `daslang -dry-run --ast-verify` per changed `.das` outside `fixtures/`, `web/translator/main_web.das` in the stage `scripts/web_common.sh`'s `stage_translator` lays out for the site script (its bare requires of the converter's modules resolve only there) (`PREFLIGHT_AST_VERIFY` replacing the command, `PREFLIGHT_CHANGED_DAS` the changed files, for `tests/test_preflight.das`) | an AST verify line (its lines shown, the file named): a bug in what built the node; any other nonzero exit, a crash or a changed module that does not compile or requires a missing module (`<file> does not compile or cannot be verified (exit N)`, the tool's first 10 lines shown): a module the gate cannot verify fails it, never passes unverified |
| md-ascii | added lines of every `REVIEW*.md`, `ARCHITECTURE*.md`, `CLAUDE.md` and `AGENTS.md` in the tree and of `skills/internal/*.md` (`docs/` is never checked) | an em-dash, arrow or ellipsis in one of them |
| review-md | `utils/internal/review-md/main.das -- --base <base>` | a `REVIEW.das` gate of a touched folder fired |
| pp-oracle | `suites/c_testsuite/fetch.sh`, then each corpus `--pp6 --fast --print-corpora` names (read under `DAS_LOG_LEVEL=warning`: a LOG_INFO line on its stdout would be read as corpus names) as a `--pp6 --corpus` process of its own under a 600 s budget (`compare/pp/ARCHITECTURE_TOKEN_ORACLE.md#pp6`): the fixtures, the own headers, c-testsuite and the oracle's committed fixture lists, about a minute; a green corpus prints its totals line and each known difference with its cause | a unit differs from `clang -E` and `compare/pp/known_differences.txt` does not list it, a reference failure is unlisted, a list line pins another difference than the run's or names a unit now clean or refused by both, a corpus is missing or empty |
| pp-oracle-full | under `--full` or `--only pp-oracle-full`: every corpus's fetch (c-testsuite, gcc-torture, Lua, PureDOOM, chibicc, `compare/pp/fetch.sh`), then `--pp6 --check-lists` (every list line names a unit of the full set), then each corpus `--pp6 --full --print-corpora` names as a `--pp6 --corpus` process of its own (one process over all of them holds every unit's heap and passes 4 GB), the corpora under one 1800 s budget | as `pp-oracle`, over every suite file, every project unit and every corpus list; a corpus list's unit that differs passes only as a line of `compare/pp/known_differences.txt` pinning its difference; a list line naming no unit of the full set |
| parser-ab | under `--full` or `--only parser-ab`: the c-testsuite, gcc-torture, Lua, PureDOOM, chibicc and csmith fetches, then `compare/parse/ab.das -- --quiet --corpus <c>` for `fixtures`, `types-fixtures`, `converter-fixtures`, `c-testsuite`, `gcc-torture`, `lua`, `doom`, `chibicc`, `chibicc-tests`, `projects` (the Rust checkout's) and `csmith` (the ratchet's seeds, generated into a scratch folder), each unit under its lane's flags, then `--dialect msvc` for `types-fixtures`, `c-testsuite` and `gcc-torture`, a process per 200 units (csmith 50), under one 3600 s budget (`compare/parse/ARCHITECTURE.md#parser-ab`) | a unit's RD and LR readings differ (tree, end cursor, typedef table, side tables, error, prefix), one side alone refuses, a corpus is missing or empty |
| parse-counts | when a `.das` directly in `frontend/`, `frontend/tests/_parse_counts.das` or `VERSIONS.md` differs from the base, else `[SKIP]` (under `--only` too): `RISE` and every `REFERENCE` entry that differ from the merge base's, old -> new with the change in percent, then `lua/fetch.sh` and `doom/fetch.sh`, then `frontend/tests/_parse_counts.das`, which parses the PureDOOM and Lua units with the RD parser and with the LR grammar and prints, per corpus and parser, the function entries and the executed statements per token beside its `REFERENCE` (its last 8 output lines shown). `PREFLIGHT_PARSE_COUNTS_REPO` names the repository whose diff, `RISE` and `REFERENCE` are read (default this one) and `PREFLIGHT_PARSE_COUNTS_FETCHES` replaces the two fetches, the hooks `tests/test_preflight.das` drives the gate with | `RISE` or a `REFERENCE` number is raised, by any amount, or a key is added (each key is, when the merge base has no counter) or removed, and no commit message since the merge base has a line `parse-counts-raise: <reason>`; a fetch fails (`<script> cannot fetch its corpus at the VERSIONS.md pin`); or the counter exits nonzero: entries or statements per token over 1 % above `REFERENCE` (`RISE over 1 %` on the line), a unit refused, a corpus with no unit, or the counter itself does not compile or run. Take the added calls out; a rise that is meant writes the printed numbers into `REFERENCE`, and the `parse-counts-raise: <reason>` line into the commit message and the PR body. |
| criteria | `metrics/criteria.das -- --report --delta-ref <base>`: prints the readability criteria table of the committed `metrics/criteria_linux.json`, its delta against the base's, and a `stale:` line per sample input that measures differently now | the capture is missing or unreadable; a stale sample or a fallen percentage is reported, never red: re-record with `scripts/run_criteria.sh` |
| tests | `dastest -- --test <suite> --failures-only` per suite, `--jobs` suites at once, the isolated suites under `--isolated-mode` without `--failures-only` (under it dastest prints a worker's log only for a failing file, and a skip's reason would never reach the lane), a suite listed in `suite_timeouts` (`PREFLIGHT_SUITE_TIMEOUTS`, `suite=seconds`) under that whole-run `--timeout` instead of dastest's 1200 s - `compare/tests=3600`: its real-project conversions take 13 minutes alone on a loaded box and its files share a work folder, so it cannot run isolated; a limit is about twice the suite's wall time under load, read from its `[tests]` line; `converter/tests=4800`: 36 test files, about 1100 tests, on two isolated workers ran past the old 2400 s limit in two full runs, and the only measured walls are 1810 s beside one other job (a whole-folder run at 974f8e35, 2026-12-12) and about 1310 s alone, so the limit is twice the old one and its margin is read from the `[tests] converter/tests ... s of 4800 s` line of each full run; `ports/tests=3300`: `test_publish.das` runs whole stand-in publishes, 1560 to 1650 s under the full lane; `perf/tests` and `metrics/tests` took about 600 s of 1200 under the full lane, the next to watch; an entry that is no `suite=<positive count>` or names no suite of the lane is refused before any gate runs (`PREFLIGHT_SUITE_TIMEOUTS entry '<entry>': ...`); a suite listed in `per_file_suites` (`PREFLIGHT_PER_FILE_SUITES`) - `lua/tests` - runs one dastest per test file (every `.das` outside a name starting `_`), one after another, each file under the suite's whole-run budget of its own, a red file not stopping the files after it; every suite runs before the lane fails. dastest runs at `DAS_LOG_LEVEL=info`, where a skip's reason prints; after each suite's output the lane prints `[tests] <suite> <wall> s of <limit> s` (`per file` after a per-file suite's), the limit dastest's 1200 s where `suite_timeouts` names none | `timeout: <suite> ran past its limit of <n> s` (dastest's exit 124, also printed as `[tests] <suite> timeout: ...` under the suite's output): the limit is raised by the rule above or the suite made faster; `a test skipped for a missing fetch, <suite>: <reason>`: a skip whose reason names a fetch script (`<x>/fetch.sh`, `scripts/fetch_<x>.sh`), run that script (a test whose fetched input is missing skips naming the script that makes it; a skip by design names none and passes); `a suite is red: <suites>` (a per-file suite with a red file beside a timed-out one is named under both): the failing test is fixed or its expectation corrected; a per-file suite whose file list is empty or could not be listed is red, the reason printed |

The tests lane reads inputs no gate makes, and a test whose input is missing skips. Among them:
`dasCRuntime/tests/test_crt_wasm.das` needs `emcmake`, `emcc`, `emnm`, `cmake` and `ninja` on `PATH`;
`tests/test_build_web.das` needs the running daslang at the `VERSIONS.md` pin for one case and a
compiler that builds against libc++ for another; `tests/test_web_translator.das`'s
`test_run_in_interpreter` runs a converted example in the translator page's interpreter, the folder
the environment variable `C2DAS_INTERP` names. That folder is the `out/` of
`web/translator/interp/build_interp.sh <work dir>`, a manual build (emscripten and daScript at the
`VERSIONS.md` pin fetched into `<work dir>`, then daScript's wasm interpreter with this tree's crt
linked in; `web/ARCHITECTURE.md` section 9), and the run needs `node` 22 or later (`VERSIONS.md`).
`C2DAS_INTERP=<work dir>/out` exported before the lane runs covers the test; without it the skip is
the lane's expected state.

A red gate is fixed and re-run alone with `--only`; the full run happens once per PR. The
suites under `suites/` (c-testsuite, torture, csmith) are not preflight gates: their runners
keep their own ratchet state and run on their own schedule (`docs/very-detailed-plan.md`,
section 8).

## The tests lane's collision map

Which shared paths each suite writes, found by a full run under a write watcher (every 15 s, the
tree and `/tmp` against the suite then running) and by reading the tests. A suite that writes a
path another suite writes or reads runs in one `test_groups` entry with it; today no two suites
collide, so every group is one suite. A new suite, or a test that writes a fixed path outside a
`create_temp_directory` folder, updates this table and `test_groups` in the same change.

| Suite | Writes | Conflicts with |
|---|---|---|
| `probes` | temp folders | none |
| `dasCRuntime/tests` | temp folders | none |
| `c_runtime/tests` | temp folders (its JIT cache under one) | none |
| `frontend/tests` | a temp folder (stand-in files for the gate) | none |
| `frontend/include/tests` | nothing | none |
| `converter/tests` | temp folders (stand-in roots for the suite runners) | none |
| `lua/tests` | a temp stand-in root (`lua/work`, `lua/fetch` inside it) | none |
| `chibicc/tests` | a temp folder (the conversion and both compilers' outputs); reads `chibicc/fetch/` | none |
| `perf/tests` | `perf/work/` (`audit`, `blit`, `fib_loop`, `fib_recursive`, `first_member`, `lanes_*`) | none; its own files share `perf/work/audit` |
| `ports/tests` | temp stand-in roots | none |
| `metrics/tests` | `metrics/work/` (`perf`, `c_testsuite`, `csmith`); `test_switch_census.das` a temp folder | none; its criteria and readability files share `metrics/work` |
| `compare/tests` | `compare/work/` (`perf`, `quality`, `gcc_torture`, `cmp_quality_*`), temp folders | none; `test_quality` and `test_rust_translator` share `compare/work/quality` |
| `doom/tests` | temp folders (`doom_demo_run_*`, `doom_convert_*`) | none |
| `tests` | temp stand-in suites | none |

Every suite also writes three shared caches. `.cache/daslang/` (the JIT's objects, named by
content hash, and the module cache) is safe under concurrency. `dasCRuntime/.das_module.manifest`
and `c_runtime/.das_module.manifest` are rewritten through one fixed temp name and a rename
(daScript `src/ast/dyn_modules.cpp`, `write_manifest`): two writers at once can collide on that
name, and a reader that then finds the manifest missing or torn recompiles the descriptor. That
costs a compile, never a wrong result, and every writer writes the same rows. No suite binds a port.

`isolated_suites` run each test file in its own dastest worker (`--isolated-mode`, `iso_threads`
workers): `probes`, `converter/tests`, `c_runtime/tests` and `doom/tests`, whose files write only
their own temp folders. `perf/tests`, `metrics/tests` and `compare/tests` do not: their files share
a work folder, named above. `ports/tests` and `dasCRuntime/tests` are not listed and run as one
dastest each. `lua/tests` is the `per_file_suites` entry: its files build and run whole stand-in
conversions under every tier, together past dastest's 1200 s whole-run `--timeout` on a loaded box,
so each runs as a dastest of its own with that budget to itself, sequentially, its memory that of
one file; its shared stand-in tree is `lua/tests/_stand_in.das`, which dastest does not collect. A
per-file suite's file list is the folder's `.das` files minus those under a name starting `_`; it
does not read a `.das_test` filter.
