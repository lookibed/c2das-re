#!/usr/bin/env bash
# Preflight: the gates a change clears before it is pushed, the same gates CI would run.
# `scripts/preflight.sh` runs the fast tier; `--full` adds the test lanes; `--only <gate>`
# runs one gate whatever changed; `--skip <gate>` drops one; `--list-gates` prints the table;
# `--jobs N` runs up to N test suites at once (1: one after another).
# Every gate prints `[PASS] name`, `[FAIL] name` or `[SKIP] name - reason`; the run exits
# nonzero on the first FAIL of the fast tier and after the lanes otherwise.
set -uo pipefail
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
. scripts/env.sh
base="${PREFLIGHT_BASE:-origin/main}"
git rev-parse --verify -q "$base" >/dev/null 2>&1 || base="$(git rev-list --max-parents=0 HEAD 2>/dev/null | tail -1)"
full=0; jobs=4; only=(); skip=()
while [ $# -gt 0 ]; do
    case "$1" in
        --full) full=1 ;;
        --only) only+=("$2"); shift ;;
        --skip) skip+=("$2"); shift ;;
        --jobs)
            case "${2:-}" in ""|*[!0-9]*|0*) echo "preflight: --jobs takes a positive count" >&2; exit 2 ;; esac
            jobs="$2"; shift ;;
        --list-gates)
            cat <<'TABLE'
env          fast   DASLANG_ROOT is a built daScript with dastest, lint, das-fmt, the review-md walker, the watchdog and dasClangBind, at or past the VERSIONS.md pin; PATH_TO_LIBCLANG's clang is the pinned version; dasFlex and dasBison each a checkout of its own at its pin; under the tests lane, Lua and the Unicode data fetched at their pins
native       fast   scripts/build_crt.sh builds dasCRuntime (the crt module) against DASLANG_ROOT
untracked    fast   `git ls-files --others --exclude-standard` prints nothing
format       fast   das-fmt --verify over every .das folder (mirrors daScript's CI format gate)
lint         fast   lint of every .das folder, zero findings under .lint_config; each corpus a %c_import~ module imports from (c-testsuite) fetched first
shortcut     fast   scripts/shortcut_check.sh over the diff from the merge base: every added refusal arm of a converter/frontend/compare test, known-difference or skip list line and UNKNOWN of a .md or .txt carries its citation (`spec: <file>:<line>`, `queue row N`, `clang refuses`; `probe:` for an UNKNOWN) on it or within the 3 lines above
compile      fast   -compile-only of every .das outside fixtures/, each corpus a %c_import~ module imports from fetched first
ast-verify   fast   -dry-run --ast-verify of every changed .das, web/translator/main_web.das in the translator's staged layout (a verify line or a crash fails), each corpus a %c_import~ module imports from fetched first
md-ascii     fast   no em-dash, arrow or ellipsis added to a rule document (docs/ is exempt: authored elsewhere)
review-md    fast   the REVIEW.das gates of every folder the diff touches
pp-oracle    fast   the token oracle's fast set, `compare/pp/run.das -- --pp6 --fast` (the fixtures, the own headers, c-testsuite, fetched by its fetch.sh, and the oracle's fixture lists): no unit differs from clang -E but those compare/pp/known_differences.txt lists with their difference and cause, each printed with its cause
parse-counts fast   when frontend/*.das, its counter or VERSIONS.md changed: frontend/tests/_parse_counts.das, the function entries and executed statements per token of both parsers over PureDOOM and Lua, each fetched first, at most 1 % over the reference numbers it holds; first its RISE and every REFERENCE number the branch changed, old -> new, a raised one or an added or removed key red unless a commit of the branch has a line `parse-counts-raise: <reason>`
criteria     fast   a report: the readability criteria of metrics/criteria_linux.json, the delta against the base's and the sample's freshness; red only when the capture is missing or unreadable
pp-oracle-full lane the token oracle's full set, `--pp6 --full` (the fast set, gcc-torture, Lua, PureDOOM, chibicc, the Rust checkout's projects, every list of compare/pp/corpus/), each corpus fetched by its fetch.sh first, every list line naming a unit of the set (--check-lists); budget 1800 s
parser-ab    lane   the RD parser and the LR grammar over one preprocessing per unit, `compare/parse/ab.das -- --quiet --corpus <c>` for fixtures, types-fixtures, converter-fixtures, c-testsuite, gcc-torture, lua, doom, chibicc, chibicc-tests, projects (the Rust checkout's) and csmith (the ratchet's seeds, generated) under linux, each unit under its lane's flags, and `--dialect msvc` for types-fixtures, c-testsuite and gcc-torture, each fetched first and run 200 units (csmith 50) to a das process: every unit's tree, end cursor, typedef table, side tables, error and prefix alike, every unit not EQUAL listed with its message; budget 3600 s
tests        lane   every dastest suite, --jobs N at once (default 4): probes/, dasCRuntime/tests, c_runtime/tests, frontend/tests, frontend/include/tests, converter/tests, c_import/tests, lua/tests, chibicc/tests, perf/tests, ports/tests, metrics/tests, compare/tests, doom/tests, tests/
TABLE
            exit 0 ;;
        *) echo "preflight: unknown flag $1" >&2; exit 2 ;;
    esac
    shift
done
wants() { local g="$1"; for s in "${skip[@]:-}"; do [ "$s" = "$g" ] && return 1; done; [ ${#only[@]} -eq 0 ] && return 0; for o in "${only[@]}"; do [ "$o" = "$g" ] && return 0; done; return 1; }
# PREFLIGHT_DAS_DIRS replaces the folder list (a space between folders), for a test of the gates
das_dirs=(); for d in ${PREFLIGHT_DAS_DIRS-chibicc c_import converter c_runtime compare dasCRuntime doom frontend lua metrics perf ports probes suites tests}; do [ -d "$d" ] && das_dirs+=("$d"); done
# a suite's fetch/ and work/, lua/fetch and lua/work, perf/work and metrics/work hold inputs and converted output, never house code
das_files() { [ ${#das_dirs[@]} -gt 0 ] && find "${das_dirs[@]}" -type d \( -name fetch -o -name work \) -prune -o -type f -name '*.das' -print | sort; }
changed_das() { git diff --name-only "$base" -- '*.das' 2>/dev/null; git ls-files --others --exclude-standard -- '*.das'; }
pass() { echo "[PASS] $1"; }
fail() { echo "[FAIL] $1 - $2"; return 1; }
skipped() { echo "[SKIP] $1 - $2"; }
# the fetch script of every corpus a `.das` module under das_dirs imports a C file from (`%c_import~`
# of a path under a `fetch/` folder): a gate that compiles those modules runs each first, the gate $1
# red when one fails. PREFLIGHT_IMPORT_FETCHES replaces the list (a space between scripts), for a test
read -ra import_fetches <<< "${PREFLIGHT_IMPORT_FETCHES-suites/c_testsuite/fetch.sh}"
fetch_imports() {
    local f
    for f in "${import_fetches[@]}"; do
        "$f" >/dev/null || { fail "$1" "$f cannot fetch the corpus a %c_import~ module of the tree imports"; return 1; }
    done
}
# the tests lane's inputs are checked here, before any gate runs: a missing fetch found by the last
# suite of a --full run costs the whole run
gate_env() {
    scripts/verify_daslang.sh >/dev/null || { fail env "scripts/verify_daslang.sh names what is missing"; return 1; }
    local want got
    want=$(grep -m1 '^libclang: ' VERSIONS.md | grep -o 'LLVM [0-9][0-9.]*' | cut -d' ' -f2)
    got=$("${PATH_TO_LIBCLANG:-}/bin/clang" --version 2>/dev/null | grep -o 'clang version [0-9][0-9.]*' | cut -d' ' -f3)
    [ -n "$want" ] && [ "$got" = "$want" ] || { fail env "PATH_TO_LIBCLANG=${PATH_TO_LIBCLANG:-} gives clang '${got:-none}', VERSIONS.md pins $want: every clang oracle reads its dump"; return 1; }
    [ -L fetch/dasFlex ] && { fail env "fetch/dasFlex is a symlink; scripts/fetch_dasflex.sh needs a checkout of its own at the pin"; return 1; }
    scripts/fetch_dasflex.sh >/dev/null || { fail env "scripts/fetch_dasflex.sh cannot put dasFlex at the VERSIONS.md pin"; return 1; }
    [ -L fetch/dasBison ] && { fail env "fetch/dasBison is a symlink; scripts/fetch_dasbison.sh needs a checkout of its own at the pin"; return 1; }
    scripts/fetch_dasbison.sh >/dev/null || { fail env "scripts/fetch_dasbison.sh cannot put dasBison at the VERSIONS.md pin"; return 1; }
    if { [ $full = 1 ] || [ ${#only[@]} -gt 0 ]; } && wants tests; then
        lua/fetch.sh >/dev/null || { fail env "lua/fetch.sh cannot put Lua at the VERSIONS.md pin, which lua/tests and compare/tests read"; return 1; }
        scripts/fetch_unicode.sh >/dev/null || { fail env "scripts/fetch_unicode.sh cannot put the Unicode data at the VERSIONS.md pin, which compare/tests reads"; return 1; }
        chibicc/fetch.sh >/dev/null || { fail env "chibicc/fetch.sh cannot put chibicc at the VERSIONS.md pin and build it, which chibicc/tests reads"; return 1; }
    fi
    pass env
}
gate_native() { local out; out=$(scripts/build_crt.sh 2>&1) && pass native || { echo "$out" | tail -20; fail native "dasCRuntime does not build"; }; }
gate_untracked() { local u; u=$(git ls-files --others --exclude-standard); [ -z "$u" ] && pass untracked || fail untracked "$(echo "$u" | tr '\n' ' ')"; }
gate_format() {
    [ ${#das_dirs[@]} -gt 0 ] || { skipped format "no .das folders"; return 0; }
    local f
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        das "$DASLANG_ROOT/utils/das-fmt/dasfmt.das" -- --path "$f" --verify >/dev/null 2>&1 || { fail format "unformatted $f (run the formatter)"; return 1; }
    done < <(das_files)
    pass format
}
gate_lint() {
    [ ${#das_dirs[@]} -gt 0 ] || { skipped lint "no .das folders"; return 0; }
    fetch_imports lint || return 1
    local files; mapfile -t files < <(das_files)
    # at env.sh's DAS_LOG_LEVEL=info a compile's own LOG_INFO lines (dasFlex's [flex] scanner shape
    # on a cold module cache) would print, and the gate reads any output as findings
    local out; out=$(DAS_LOG_LEVEL=warning das "$DASLANG_ROOT/utils/lint/main.das" -- "${files[@]}" --quiet --disable LINT019 2>&1) || { echo "$out" | tail -20; fail lint "findings above"; return 1; }
    # under --quiet a clean run prints nothing at all (daScript abf1d40e35), else its summary
    { [ -z "$out" ] || echo "$out" | grep -q " 0 issue(s)"; } && pass lint || { echo "$out" | tail -20; fail lint "findings above"; }
}
# PREFLIGHT_SHORTCUT_REPO names the repository the check reads (default this one), for a test of the gate
gate_shortcut() {
    local out; out=$(scripts/shortcut_check.sh --repo "${PREFLIGHT_SHORTCUT_REPO:-.}" "$base" HEAD 2>&1) || { echo "$out"; fail shortcut "an added line above lacks its citation, or the diff cannot be read"; return 1; }
    echo "$out" | tail -1
    pass shortcut
}
gate_compile() {
    local n=0 f
    fetch_imports compile || return 1
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        case "$f" in */fixtures/*) continue ;; esac
        das -compile-only "$f" >/dev/null 2>&1 || { fail compile "$f does not compile"; return 1; }
        n=$((n + 1))
    done < <(das_files)
    pass "compile ($n files)"
}
# PREFLIGHT_AST_VERIFY replaces the verifier command and PREFLIGHT_CHANGED_DAS the changed files (a space
# between words, between files), for a test of the gate
read -ra ast_verify <<< "${PREFLIGHT_AST_VERIFY-das -dry-run --ast-verify}"
# the translator's host requires the converter's modules by bare name: it is verified in the stage
# scripts/build_translator_site.sh builds (scripts/web_common.sh's stage_translator), every other file
# in place (a host at another root, for a test of the gate, too); sets `out` and `rc`
verify_one() {
    local stage
    case "$1" in
        web/translator/main_web.das | */web/translator/main_web.das)
            stage=$(mktemp -d) && [ -d "$stage" ] || { out="no scratch folder for the translator's stage"; rc=1; return; }
            (WEB_SCRIPT=preflight; . scripts/web_common.sh; stage_translator "$stage" "$1") \
                && { out=$("${ast_verify[@]}" "$stage/src/converter/main_web.das" 2>&1); rc=$?; } \
                || { out="the translator's stage cannot be built"; rc=1; }
            rm -rf "${stage:?}" ;;
        *) out=$("${ast_verify[@]}" "$1" 2>&1); rc=$? ;;
    esac
}
gate_ast_verify() {
    local n=0 f out rc
    fetch_imports ast-verify || return 1
    while IFS= read -r f; do
        [ -n "$f" ] && [ -f "$f" ] || continue
        case "$f" in */fixtures/*) continue ;; esac
        # a finding is a compile error, so the exit code alone cannot tell it from a module that does not compile
        verify_one "$f"
        echo "$out" | grep -q "AST verify" && { echo "$out" | grep "AST verify" | head -5; fail ast-verify "$f"; return 1; }
        [ $rc = 0 ] || { echo "$out" | head -10; fail ast-verify "$f does not compile or cannot be verified (exit $rc), its first lines above"; return 1; }
        n=$((n + 1))
    done < <(if [ -n "${PREFLIGHT_CHANGED_DAS+set}" ]; then printf '%s\n' $PREFLIGHT_CHANGED_DAS; else changed_das | sort -u; fi)
    pass "ast-verify ($n changed files)"
}
gate_md_ascii() {
    local bad; bad=$(git diff "$base" -- ':(glob)**/REVIEW*.md' ':(glob)**/ARCHITECTURE*.md' ':(glob)**/CLAUDE.md' ':(glob)**/AGENTS.md' 'skills/internal/*.md' 2>/dev/null | grep '^+' | grep -vP '^\+\+\+' | grep -P '[\x{2014}\x{2192}\x{2026}]' || true)
    [ -z "$bad" ] && pass md-ascii || { echo "$bad" | head -5; fail md-ascii "smart punctuation added to a rule document"; }
}
gate_review_md() {
    local out; out=$(das "$DASLANG_ROOT/utils/internal/review-md/main.das" -- --base "$base" 2>&1) || { echo "$out" | tail -20; fail review-md "a REVIEW.das gate fired"; return 1; }
    pass review-md
}
gate_criteria() {
    local out rc
    out=$(das metrics/criteria.das -- --report --delta-ref "$base" 2>&1); rc=$?
    echo "$out"
    [ $rc = 0 ] && pass criteria || fail criteria "metrics/criteria_linux.json is missing or unreadable: run scripts/run_criteria.sh"
}
# the counter's RISE and the entries of its REFERENCE table read from stdin, a `RISE|limit|` line and a
# `REFERENCE key|entries|statements` line each
parse_counts_table() {
    local source; source=$(cat)
    sed -nE 's:^[^/]*\bRISE *= *([0-9.]+)lf *(//.*)?$:RISE|\1|:p' <<< "$source"
    sed -n '/REFERENCE *<-/,/^}/p' <<< "$source" | sed 's://.*::' | tr '\n' ' ' \
        | grep -oE '"[^"]+" *=> *\( *[0-9.]+lf, *[0-9.]+lf *\)' | sed -E 's/"([^"]+)"[^(]*\( *([0-9.]+)lf, *([0-9.]+)lf *\)/REFERENCE \1|\2|\3/'
}
# prints RISE and each REFERENCE entry of the repository $1 that differ from the merge base; nonzero when
# a number rose or a key is added (no number to compare it with) or gone, and no commit since the merge
# base has a `parse-counts-raise: <reason>` line
parse_counts_reference() {
    local counter=frontend/tests/_parse_counts.das from reasons
    from=$(git -C "$1" merge-base "$base" HEAD) || from="$base"
    awk -F'|' '
        function moved(a, b) { return a " -> " b sprintf(" (%+.2f %%)", a > 0 ? (b / a - 1) * 100 : 0) }
        function shown(a, b) { return b == "" ? a : "entries " a ", statements " b }
        side == "old" { first[$1] = $2; second[$1] = $3; keys[++n] = $1; next }
        { seen[$1] = 1 }
        !($1 in first) { red = 1; print $1 ": ADDED, " shown($2, $3) ", no number at the merge base to compare with"; next }
        $2 + 0 != first[$1] + 0 || $3 + 0 != second[$1] + 0 {
            up = $2 + 0 > first[$1] + 0 || $3 + 0 > second[$1] + 0
            red = red || up
            print $1 ": " shown(moved(first[$1], $2), $3 == "" ? "" : moved(second[$1], $3)) (up ? " RAISED" : "")
        }
        END {
            for (i = 1; i <= n; i++) if (!(keys[i] in seen)) { red = 1; print keys[i] ": REMOVED, was " shown(first[keys[i]], second[keys[i]]) }
            exit red
        }' side=old <(git -C "$1" show "$from:$counter" 2>/dev/null | parse_counts_table) side=new <(parse_counts_table < "$1/$counter") && return 0
    reasons=$(git -C "$1" log --format=%B "$from..HEAD" | grep -E '^parse-counts-raise: +[^[:space:]]') || return 1
    echo "$reasons"
}
# PREFLIGHT_PARSE_COUNTS_REPO names the repository whose diff decides whether the counter runs and whose
# RISE and REFERENCE are compared (default this one) and PREFLIGHT_PARSE_COUNTS_FETCHES replaces the fetches (a space between scripts), for a test of the gate
gate_parse_counts() {
    local f out rc
    [ -n "$(git -C "${PREFLIGHT_PARSE_COUNTS_REPO:-.}" diff --name-only "$base" -- ':(glob)frontend/*.das' frontend/tests/_parse_counts.das VERSIONS.md)" ] || { skipped parse-counts "no frontend/*.das and no pin changed"; return 0; }
    parse_counts_reference "${PREFLIGHT_PARSE_COUNTS_REPO:-.}" || { fail parse-counts "RISE or a REFERENCE number of frontend/tests/_parse_counts.das is raised, or a key added or removed (above): take the added work out, or write a line 'parse-counts-raise: <reason>' in a commit message of the branch and the same line in the PR body"; return 1; }
    for f in ${PREFLIGHT_PARSE_COUNTS_FETCHES-lua/fetch.sh doom/fetch.sh}; do
        "$f" >/dev/null || { fail parse-counts "$f cannot fetch its corpus at the VERSIONS.md pin"; return 1; }
    done
    out=$(DAS_LOG_LEVEL=info das frontend/tests/_parse_counts.das 2>&1); rc=$?
    echo "$out" | tail -8
    [ $rc = 0 ] && pass parse-counts || fail parse-counts "a parser does over 1 % more work per token than frontend/tests/_parse_counts.das holds, or a unit is refused: take the added calls out, or write the new numbers there with a line 'parse-counts-raise: <reason>' in the commit message and the PR body"
}
gate_pp_oracle() {
    suites/c_testsuite/fetch.sh >/dev/null || { fail pp-oracle "suites/c_testsuite/fetch.sh cannot put c-testsuite at its pin"; return 1; }
    pp_oracle_run pp-oracle 600 --fast
}
gate_pp_oracle_full() {
    local f
    for f in suites/c_testsuite/fetch.sh suites/gcc_torture/fetch.sh lua/fetch.sh doom/fetch.sh chibicc/fetch.sh compare/pp/fetch.sh; do
        "$f" >/dev/null || { fail pp-oracle-full "$f cannot fetch its corpus at the VERSIONS.md pin"; return 1; }
    done
    pp_oracle_run pp-oracle-full 1800 --full
}
# the parser A/B lane: each corpus in a das process of its own under one budget, every unit that is
# not EQUAL and each corpus's summary printed
gate_parser_ab() {
    local c d f n from out rc=0 crc size work deadline=$((SECONDS + 3600))
    for f in suites/c_testsuite/fetch.sh suites/gcc_torture/fetch.sh lua/fetch.sh doom/fetch.sh chibicc/fetch.sh suites/csmith/fetch.sh; do
        "$f" >/dev/null || { fail parser-ab "$f cannot fetch its corpus at the VERSIONS.md pin"; return 1; }
    done
    # the csmith programs and forced-include wrappers, written afresh each run
    work=$(mktemp -d) || { fail parser-ab "no scratch folder for the csmith programs"; return 1; }
    # linux over every corpus; msvc over the ones compare/types gives Dumper C under msvc
    for c in fixtures types-fixtures converter-fixtures c-testsuite gcc-torture lua doom chibicc chibicc-tests projects csmith msvc:types-fixtures msvc:c-testsuite msvc:gcc-torture; do
        d=linux; [ "${c#msvc:}" != "$c" ] && { d=msvc; c="${c#msvc:}"; }
        [ $SECONDS -lt $deadline ] || { rm -rf -- "${work:?}"; fail parser-ab "the run passed its 3600 s budget before corpus $c ($d)"; return 1; }
        n=$(DAS_LOG_LEVEL=warning das compare/parse/ab.das -- --corpus "$c" --print-count --work "$work" 2>/dev/null | tail -1)
        case "$n" in ""|*[!0-9]*) rm -rf -- "${work:?}"; fail parser-ab "compare/parse/ab.das cannot count corpus $c"; return 1 ;; esac
        # a process per slice: one over a whole corpus holds every unit's heap past 3 GB; csmith's
        # generated programs are larger, 50 to a process
        size=200; [ "$c" = csmith ] && size=50
        for ((from = 0; from < n; from += size)); do
            [ $SECONDS -lt $deadline ] || { rm -rf -- "${work:?}"; fail parser-ab "the run passed its 3600 s budget in corpus $c ($d)"; return 1; }
            out=$(timeout $((deadline - SECONDS)) bash -c '. scripts/env.sh; das compare/parse/ab.das -- --quiet --corpus "$1" --from "$2" --count "$4" --dialect "$3" --work "$5"' _ "$c" "$from" "$d" "$size" "$work" 2>&1); crc=$?
            echo "$out" | grep -v '^\[I\]'
            [ $crc = 0 ] || rc=1
        done
    done
    rm -rf -- "${work:?}"
    [ $rc = 0 ] && pass parser-ab || fail parser-ab "a unit reads differently under the RD parser and the LR grammar, a corpus is missing or empty, or the run passed its 3600 s budget"
}
# the token oracle over a set under a time budget in seconds, each corpus in a das process of its
# own (one process over every corpus holds each unit's heap to the end and passes 4 GB): each
# corpus's line and every unit that is not clean printed, the whole output of a red corpus
pp_oracle_run() {
    local name="$1" budget="$2" set="$3" corpora c out rc=0 crc
    local deadline=$((SECONDS + budget))
    corpora=$(DAS_LOG_LEVEL=warning das compare/pp/run.das -- --pp6 "$set" --print-corpora 2>/dev/null) || { fail "$name" "compare/pp/run.das cannot name the $set set"; return 1; }
    [ -n "$corpora" ] || { fail "$name" "compare/pp/run.das names no corpus of the $set set"; return 1; }
    if [ "$set" = --full ]; then
        out=$(das compare/pp/run.das -- --pp6 --check-lists 2>&1) || { echo "$out" | tail -60; fail "$name" "a list line names no unit of the full set, or a corpus of it is missing"; return 1; }
    fi
    for c in $corpora; do
        [ $SECONDS -lt $deadline ] || { fail "$name" "the run passed its $budget s budget before corpus $c"; return 1; }
        out=$(timeout $((deadline - SECONDS)) bash -c '. scripts/env.sh; das compare/pp/run.das -- --pp6 --corpus "$1"' _ "$c" 2>&1); crc=$?
        if [ $crc = 0 ]; then
            echo "$out" | grep -E '\(pp6|drop its line|differs \(known\)'
        else
            echo "$out" | tail -60; rc=1
        fi
    done
    [ $rc = 0 ] && pass "$name" || fail "$name" "a unit differs from clang -E, a known difference or a reference failure is unlisted or listed with another difference, a listed unit is clean, a corpus is missing or empty, or a corpus passed the $budget s budget"
}
# The tests lane. suite_order is the order the suites' output prints in. A test_groups entry is the
# suites that run one after another because they write the same paths (the collision map,
# skills/internal/preflight.md); up to --jobs groups run at once, started longest first. The
# isolated_suites run each test file in its own dastest worker: their files share no path.
suite_order=(probes dasCRuntime/tests c_runtime/tests frontend/tests frontend/include/tests converter/tests c_import/tests lua/tests chibicc/tests perf/tests ports/tests metrics/tests compare/tests doom/tests tests)
test_groups=(converter/tests c_import/tests compare/tests lua/tests chibicc/tests ports/tests probes perf/tests c_runtime/tests doom/tests metrics/tests tests dasCRuntime/tests frontend/include/tests frontend/tests)
# PREFLIGHT_ISOLATED_SUITES replaces the list (a space between suites), for a test of the arm
read -ra isolated_suites <<< "${PREFLIGHT_ISOLATED_SUITES-probes converter/tests c_runtime/tests doom/tests}"
iso_threads=2
# the per_file_suites run one dastest per test file, one after another, so each file has the suite's
# whole-run budget to itself; PREFLIGHT_PER_FILE_SUITES replaces the list (a space between suites)
read -ra per_file_suites <<< "${PREFLIGHT_PER_FILE_SUITES-lua/tests}"
# a suite's whole-run budget in seconds where dastest's default (1200) is too short on a loaded box.
# A limit is about twice the suite's wall time under load, the wall read from the
# `[tests] <suite> <wall> s of <limit> s` line every run of the lane prints. compare/tests converts real
# projects in test_projects.das (13 minutes alone under load) and shares a work folder, so it cannot run
# isolated. converter/tests (36 test files, about 1100 tests, on two isolated workers) ran past the old
# 2400 s limit in two full runs; its only measured walls are 1810 s beside one other job (a whole-folder
# run at 974f8e35, 2026-12-12) and about 1310 s alone, so 4800 s is twice that old limit, and its margin
# is read from the `[tests] converter/tests ... s of 4800 s` line of each full run. ports/tests runs whole
# stand-in publishes in test_publish.das and took 1560 to 1650 s under the full lane, so 3300 s. perf/tests
# and metrics/tests took about 600 s of dastest's 1200 under the full lane, exactly twice: the next to
# watch. c_import/tests compiles the import's engine about 10 s per import, some 26 imports a run (about
# 260 s alone), about 800 s at three times that under the full lane, so 1800 s.
# PREFLIGHT_SUITE_TIMEOUTS replaces the list, `suite=seconds`, each a suite of the lane and a
# positive count (check_suite_timeouts)
read -ra suite_timeouts <<< "${PREFLIGHT_SUITE_TIMEOUTS-compare/tests=3600 converter/tests=4800 ports/tests=3300 c_import/tests=1800}"
suite_timeout() {
    local e
    for e in "${suite_timeouts[@]}"; do [ "${e%%=*}" = "$1" ] && { echo "${e#*=}"; return; }; done
}
# refuses, before any gate runs, a suite_timeouts entry that is no `suite=seconds` with a positive count
# (dastest reads 0 or a negative number as no limit at all) or that names no suite of the lane
# (suite_order, or the suites PREFLIGHT_TEST_GROUPS names)
check_suite_timeouts() {
    local e d name value known groups="${PREFLIGHT_TEST_GROUPS:-}"
    for e in "${suite_timeouts[@]}"; do
        name="${e%%=*}"; value="${e#*=}"
        case "$e" in *=*) ;; *) value="" ;; esac
        case "$value" in
            ""|*[!0-9]*|0*) fail tests "PREFLIGHT_SUITE_TIMEOUTS entry '$e': the limit is not a positive count of seconds"; return 1 ;;
        esac
        known=0
        for d in "${suite_order[@]}" ${groups//;/ }; do [ "$d" = "$name" ] && known=1; done
        [ $known = 1 ] || { fail tests "PREFLIGHT_SUITE_TIMEOUTS entry '$e': no suite of the lane is named $name"; return 1; }
    done
}
# dastest's own whole-run --timeout, the limit of a suite suite_timeouts does not list
dastest_timeout=1200
suite_limit() { local t; t=$(suite_timeout "$1"); echo "${t:-$dastest_timeout}"; }
is_per_file() { local s; for s in "${per_file_suites[@]}"; do [ "$s" = "$1" ] && return 0; done; return 1; }
is_isolated() { local s; for s in "${isolated_suites[@]}"; do [ "$s" = "$1" ] && return 0; done; return 1; }
# the test files dastest collects under a suite: every .das outside a name starting `_`; a .das_test
# filter is not read
suite_test_files() { find "$1" -name '_*' -prune -o -type f -name '*.das' -print | sort; }
# dastest's exit code for a suite that ran past its --timeout
timeout_rc=124
# one suite's dastest run; `serial` (the --jobs 1 lane) runs an isolated suite single-threaded. dastest
# runs at DAS_LOG_LEVEL=info, where a test's skip reason prints: the lane reads those lines. An isolated
# suite runs without --failures-only: under it dastest prints a worker's log only for a failing file
# (dastest.das, the isolated result loop, `if (!log::failuresOnly || !isoPassed)`), and a skip passes, so
# its reason would never reach the lane. A per-file suite prints `[tests] <suite> red file: <file>` for
# each red file and exits timeout_rc when a file ran past the limit, else 1 when a file is red
run_suite() {
    local opts=() s t f files rc=0 frc
    if [ "${2:-}" != serial ] && is_isolated "$1"; then
        opts+=(--isolated-mode --isolated-mode-threads "$iso_threads")
    else
        opts+=(--failures-only)
    fi
    t=$(suite_timeout "$1"); [ -n "$t" ] && opts+=(--timeout "$t")
    if is_per_file "$1"; then
        # an unlisted or empty file list is a red suite, never a green one that ran nothing
        files=$(suite_test_files "$1") || { echo "preflight: per-file suite $1: listing its test files failed"; return 1; }
        [ -n "$files" ] || { echo "preflight: per-file suite $1 holds no test file"; return 1; }
        while IFS= read -r f; do
            DAS_LOG_LEVEL=info das "$DASLANG_ROOT/dastest/dastest.das" -- --test "$f" "${opts[@]}"; frc=$?
            if [ $frc = $timeout_rc ]; then
                rc=$timeout_rc
            elif [ $frc != 0 ]; then
                echo "[tests] $1 red file: $f"
                [ $rc = 0 ] && rc=1
            fi
        done <<< "$files"
        return $rc
    fi
    DAS_LOG_LEVEL=info das "$DASLANG_ROOT/dastest/dastest.das" -- --test "$1" "${opts[@]}"
}
# run_suite with its wall time and limit printed after its output, `[tests] <suite> <wall> s of <limit> s`,
# and a timeout line when it ran past the limit
timed_suite() {
    local start=$SECONDS rc limit per=""
    run_suite "$@"; rc=$?
    limit=$(suite_limit "$1"); is_per_file "$1" && per=" per file"
    echo "[tests] $1 $((SECONDS - start)) s of $limit s$per"
    [ $rc = $timeout_rc ] && echo "[tests] $1 timeout: ran past its limit of $limit s$per"
    return $rc
}
# a skip line naming a fetch script (`<x>/fetch.sh`, `scripts/fetch_<x>.sh`): a test whose fetched input
# is missing skips with the script that makes it, and the lane fails on such a skip, since the env gate
# fetches every input the lane reads. A skip by design (an opt-in toolchain, no C2DAS_INTERP, no node)
# names no fetch script and passes
fetch_skip_lines() { grep -E 'skipped: .*fetch[[:alnum:]_]*\.sh' "$1"; }
# records suite $1's verdict from its exit code $2 and its output file $3 into the lane's lists: a
# timeout, and red when it exited otherwise nonzero or a per-file suite's file is red beside a timeout
judge_suite() {
    local line per=""
    is_per_file "$1" && per=" per file"
    if [ "$2" = $timeout_rc ]; then
        tests_timeouts+=("$1 ran past its limit of $(suite_limit "$1") s$per")
        grep -qF "[tests] $1 red file: " "$3" && tests_reds+=("$1")
    elif [ "$2" != 0 ]; then
        tests_reds+=("$1")
    fi
    while IFS= read -r line; do
        [ -n "$line" ] && tests_fetch_skips+=("$1:${line#*skipped: }")
    done < <(fetch_skip_lines "$3")
}
suite_file() { echo "$tests_logs/${1//\//_}.$2"; }
# prints, in suite_order, every suite whose run has ended and that no unfinished suite precedes; with
# `final`, every group has ended, so a suite without a status is reported and the printing goes on
print_ended_suites() {
    local d
    while [ "$tests_printed" -lt ${#tests_order[@]} ]; do
        d="${tests_order[$tests_printed]}"
        if [ -d "$d" ]; then
            if [ -f "$(suite_file "$d" rc)" ]; then
                cat "$(suite_file "$d" log)"
                judge_suite "$d" "$(cat "$(suite_file "$d" rc)")" "$(suite_file "$d" log)"
            elif [ "${1:-}" = final ]; then
                [ -f "$(suite_file "$d" log)" ] && cat "$(suite_file "$d" log)"
                echo "preflight: suite $d ended without a status"
                tests_reds+=("$d")
            else
                return 0
            fi
        fi
        tests_printed=$((tests_printed + 1))
    done
}
remove_tests_logs() { [ -n "${tests_logs:-}" ] && [ -d "$tests_logs" ] && find "$tests_logs" -mindepth 1 -delete && rmdir "$tests_logs"; tests_logs=""; }
gate_tests() {
    local groups d g running=0 next=0 rc reasons=() e
    tests_printed=0; tests_timeouts=(); tests_reds=(); tests_fetch_skips=()
    if [ -n "${PREFLIGHT_TEST_GROUPS:-}" ]; then
        # named groups replace the lane's: `;` between groups, a space between the suites of one, in
        # print order; a named folder that does not exist is a red lane (the default list skips one)
        IFS=';' read -ra groups <<< "$PREFLIGHT_TEST_GROUPS"
        tests_order=(); for g in "${groups[@]}"; do for d in $g; do tests_order+=("$d"); done; done
        for d in "${tests_order[@]}"; do
            [ -d "$d" ] || { fail tests "PREFLIGHT_TEST_GROUPS names $d, no such suite folder"; return 1; }
        done
    else
        groups=("${test_groups[@]}"); tests_order=("${suite_order[@]}")
    fi
    tests_logs=$(mktemp -d) || { fail tests "no scratch folder for the suites' output"; return 1; }
    trap remove_tests_logs EXIT
    if [ "$jobs" = 1 ]; then
        # one suite after another in print order, each single-threaded, its output streamed and kept
        for d in "${tests_order[@]}"; do
            [ -d "$d" ] || continue
            timed_suite "$d" serial 2>&1 | tee "$(suite_file "$d" log)"; rc=${PIPESTATUS[0]}
            judge_suite "$d" "$rc" "$(suite_file "$d" log)"
        done
        remove_tests_logs
        trap - EXIT
    else
        trap 'kill $(jobs -p) 2>/dev/null; remove_tests_logs; exit 130' INT TERM
        while [ $next -lt ${#groups[@]} ] || [ $running -gt 0 ]; do
            while [ $running -lt "$jobs" ] && [ $next -lt ${#groups[@]} ]; do
                (
                    for d in ${groups[$next]}; do
                        [ -d "$d" ] || continue
                        timed_suite "$d" > "$(suite_file "$d" log)" 2>&1
                        echo $? > "$(suite_file "$d" rc.tmp)" && mv "$(suite_file "$d" rc.tmp)" "$(suite_file "$d" rc)"
                    done
                ) &
                running=$((running + 1)); next=$((next + 1))
            done
            wait -n; running=$((running - 1))
            print_ended_suites
        done
        print_ended_suites final
        remove_tests_logs
        trap - EXIT INT TERM
    fi
    for e in "${tests_timeouts[@]}"; do reasons+=("timeout: $e"); done
    for e in "${tests_fetch_skips[@]}"; do reasons+=("a test skipped for a missing fetch, ${e%%:*}: ${e#*:}"); done
    [ ${#tests_reds[@]} -gt 0 ] && reasons+=("a suite is red: ${tests_reds[*]}")
    [ ${#reasons[@]} = 0 ] && { pass tests; return 0; }
    local msg; msg=$(printf '%s; ' "${reasons[@]}")
    fail tests "${msg%; }"
}
fast=(env native untracked format lint shortcut compile ast-verify md-ascii review-md pp-oracle parse-counts criteria)
red=0
if { [ $full = 1 ] || [ ${#only[@]} -gt 0 ]; } && wants tests; then
    check_suite_timeouts || { echo "preflight: red"; exit 1; }
fi
for g in "${fast[@]}"; do
    wants "$g" || continue
    "gate_${g//-/_}" || { red=1; break; }
done
if [ $red = 0 ] && { [ $full = 1 ] || [ ${#only[@]} -gt 0 ]; }; then
    wants tests && { gate_tests || red=1; }
    wants pp-oracle-full && { gate_pp_oracle_full || red=1; }
    wants parser-ab && { gate_parser_ab || red=1; }
fi
[ $red = 0 ] && echo "preflight: green" || { echo "preflight: red"; exit 1; }
