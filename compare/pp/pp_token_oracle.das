options gen2

module pp_token_oracle public

require strings
require daslib/strings_boost
require daslib/fio
require daslib/json_boost
require pp_oracle
require ../../converter/sidecar.das
require ../../doom/doom_sources.das
require ../../chibicc/sources.das
require ../projects.das
require ../rust_translator.das

//! The token oracle of the whole preprocessor (`ARCHITECTURE_TOKEN_ORACLE.md#pp6`): the expansion oracle of
//! section 5 over every corpus, clang the one reference: a unit the preprocessor reads otherwise
//! fails the run unless the known differences name it with its difference and cause.

//! A corpus of the token oracle: its units, and whether it must be clean (`strict`: a suite or a
//! project) or may hold known differences (a corpus list).
struct Pp6Corpus {
    name : string
    units : array<OracleUnit>
    strict : bool
}

//! The folder of the committed corpus lists of the preprocessor-loading inputs.
let PP6_LISTS = "compare/pp/corpus"

//! The list of known differences: units of a corpus that is not strict where the preprocessor
//! differs from clang, each with its difference line and cause.
let KNOWN_DIFFERENCES = "compare/pp/known_differences.txt"

//! The corpora of the fast set: the fixtures, the own headers, c-testsuite and the committed lists
//! of the oracle's own fixtures, which need no fetch.
let PP6_FAST <- ["frontend", "pp2", "pp3", "pp4", "c-testsuite", "compare/pp/corpus/pp6.txt", "compare/pp/corpus/std.txt",
                 "compare/pp/corpus/hideset.txt", "compare/pp/corpus/hideset2.txt", "compare/pp/corpus/pragma_operands.txt"]

//! The named corpora the full set adds before every list of `PP6_LISTS`: gcc-torture and every
//! project's units.
let PP6_FULL <- ["gcc-torture", "lua", "doom", "chibicc", "projects"]

//! Whether a unit `clang -E` refuses, in a corpus that is not strict, is refused alike by the
//! preprocessor: its first error stands where clang's does, the same presumed file and line.
//! An error elsewhere is another refusal, which hides whatever the preprocessor accepted up to it.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def refused_alike(r : Pp2Result) : bool => !empty(r.errors) && !empty(r.clang_error_at) && r.pp_error_at == r.clang_error_at

//! The class of a unit to the token oracle.
enum Pp6Class {
    clean       //!< the preprocessor's stream is clang's
    refused     //!< clang refuses the unit and the preprocessor's first error stands at clang's: nothing to compare
    differs     //!< it is not: the streams differ, or clang refuses the unit and the preprocessor accepts it or stops elsewhere
}

//! What a set gave the token oracle: the units of each verdict, and the tokens and reference
//! failures as `OracleTotals` counts them.
struct Pp6Totals {
    clean : int
    refused : int
    known : int             //!< differs, and the known differences name it with this difference in a corpus that is not strict
    changed : int           //!< the known differences name it with another difference: fails the run
    differs : int
    stale : int             //!< the known differences name it, and it is clean or refused by both: fails the run
    missing : int           //!< a list line naming no unit of the full set: fails the run
    oracle : OracleTotals
}

def operator +=(var a : Pp6Totals; b : Pp6Totals) {
    a.clean += b.clean
    a.refused += b.refused
    a.known += b.known
    a.changed += b.changed
    a.differs += b.differs
    a.stale += b.stale
    a.missing += b.missing
    a.oracle += b.oracle
}

//! The totals line of `t` headed `name`.
def describe_pp6_totals(name : string; t : Pp6Totals) : string {
    let o = t.oracle
    return "{name} {t.clean} clean, {t.refused} refused by both, {t.known} known differences, {t.changed} listed with another difference, {t.differs} differ, {o.listed} reference failures (listed), {o.unlisted} reference failures (unlisted), {t.stale} listed units clean, {o.stale} listed reference failures preprocessed, {t.missing} list lines in no corpus; {o.tokens} tokens"
}

//! The run's exit code: 0 when no unit differs but those the known differences name with the
//! difference the run gives, every reference failure is listed and every list line names a unit
//! that is neither clean nor refused by both; else 1.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def pp6_exit_code(t : Pp6Totals) : int {
    let failed = t.differs + t.changed + t.stale + t.missing + t.oracle.unlisted
    return failed == 0 ? 0 : 1
}

//! The preprocessor's part of a unit's difference line: on a unit clang refuses, that it accepts
//! what clang refuses with clang's first error place and text, or where both first errors stand;
//! else its first difference from clang, its first error, or its pragma lines.
def pp_answer(r : Pp2Result) : string {
    if (r.clang_refused) {
        return "pp accepts what clang refuses at {r.clang_error_at}: {clang_error_text(r.error)}" if (empty(r.errors))
        return "clang refuses at {r.clang_error_at}, pp at {r.pp_error_at}: {r.errors[0]}"
    }
    for (s in r.shown) {
        let at = find(s, "clang [")
        return slice(s, at) if (at >= 0)
    }
    return "pp error: {r.errors[0]}" if (!empty(r.errors))
    return "pp: pragma lines {r.pp_pragmas}, clang {r.clang_pragmas}"
}

//! A unit's difference line, what a list line pins: the preprocessor's part (`pp_answer`), a tab
//! in a spelling written `\t`, the list's separator.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def pp6_difference(r : Pp2Result) : string => replace(pp_answer(r), "\t", "\\t")

//! The path suffix a list line names `unit` by: the path from the fetched tree's own root for a
//! fetched unit (`c-c++-common/cpp/x.c`, `mcpp/test-t/n_1.t`), from this folder for a fixture.
def list_suffix(unit : string) : string {
    for (root in ["compare/pp/fetch/gcc/gcc/testsuite/", "compare/pp/fetch/", "compare/pp/"]) {
        return slice(unit, length(root)) if (starts_with(unit, root))
    }
    return unit
}

//! A line of `known_differences.txt` read: the difference it pins and its cause, tab-separated.
struct KnownDifference {
    difference : string
    cause : string
}

//! The pinned difference and the cause of a known-differences entry's text `reason`.
def known_difference(reason : string) : KnownDifference {
    let tab = find(reason, "\t")
    return KnownDifference(cause = reason) if (tab < 0)
    return KnownDifference(difference = slice(reason, 0, tab), cause = slice(reason, tab + 1))
}

//! The list a unit's verdict is read against: the known differences.
struct Pp6Lists {
    known : array<ReferenceFailure>
}

//! A unit of class `cls` whose difference line is `difference` counted into `totals` against
//! `lists`, and the line printed for it. A unit that differs is a known difference when the known
//! differences name it with `difference` and the corpus is not `strict`, changed when they name it
//! with another, else it differs; a clean or refused unit they name is stale. A refused unit is
//! printed with both first errors.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def count_pp6(lists : Pp6Lists; unit, difference : string; cls : Pp6Class; strict : bool; var totals : Pp6Totals) : string {
    let known = known_difference(listed_reason(lists.known, unit))
    let is_known = !empty(known.cause)
    if (cls == Pp6Class.differs) {
        if (is_known && !strict) {
            if (known.difference == difference) {
                totals.known++
                return "{unit}: differs (known): {known.cause}"
            }
            totals.changed++
            return "{unit}: differs, listed as a known difference with another one: {known.difference}"
        }
        totals.differs++
        return "{unit}: differs"
    }
    if (cls == Pp6Class.clean) {
        totals.clean++
    } else {
        totals.refused++
    }
    if (is_known) {
        totals.stale++
        return "{unit}: listed as a known difference ({known.cause}), {cls}: drop its line"
    }
    return cls == Pp6Class.refused ? "{unit}: refused by both: {difference}" : ""
}

//! The token oracle over `corpus`: each unit through the expansion oracle; a unit clang refuses in a
//! corpus that is not strict refused by both when `refused_alike`, else it differs, and so does each
//! other unit that is not clean; each classed and counted against `lists`, each not clean printed
//! with its differences, and one the known differences do not pin with the line that pins it;
//! then the corpus's totals line. `error` names a unit the preprocessor cannot read.
def run_set_pp6(corpus : Pp6Corpus; work : string; flags : array<string>; refs : array<ReferenceFailure>; lists : Pp6Lists;
                entries, search : array<string>; show : int; var error : string&) : Pp6Totals {
    var totals : Pp6Totals
    for (u in corpus.units) {
        var inscope r <- compare_unit_pp2(u.path, work, flags, entries, search, show, true, u.flags)
        if (r.unreadable) {
            error = "corpus {corpus.name}: the preprocessor cannot read {u.path}"
            return totals
        }
        let both_read = !r.clang_refused || corpus.strict
        continue if (both_read && reference_failure(refs, u.path, r.error, totals.oracle))
        totals.oracle.tokens += r.clang_tokens
        var cls = Pp6Class.clean
        if (!both_read && refused_alike(r)) {
            cls = Pp6Class.refused
        } elif (!both_read || r.cls != Pp2Class.clean) {
            cls = Pp6Class.differs
        }
        let difference = cls == Pp6Class.clean ? "" : pp6_difference(r)
        let line = count_pp6(lists, u.path, difference, cls, corpus.strict, totals)
        continue if (empty(line))
        print("{line}\n")
        continue if (cls == Pp6Class.clean || cls == Pp6Class.refused)
        if (r.clang_refused) {
            let refusal = empty(r.errors) ? "accepts what clang refuses" : "refuses at {r.pp_error_at}, clang at {r.clang_error_at}"
            print("    pp: {refusal}\n    clang: {clang_error_line(r.error)}\n")
        } else {
            print("    pp: {length(r.differences)} differences, pragmas {r.clang_pragmas} clang / {r.pp_pragmas} pp\n")
        }
        for (s in r.shown) {
            print("    {s}\n")
        }
        for (e in r.errors) {
            print("    pp error: {e}\n")
        }
        print_known_line(lists, u.path, difference, corpus.strict)
    }
    let head = "{corpus.name} (pp6{corpus.strict ? ", strict" : ""}): {length(corpus.units)} units,"
    print("{describe_pp6_totals(head, totals)}\n")
    return totals
}

// the first error line of clang's diagnostics `out`, "" when none
def private clang_error_line(out : string) : string {
    for (line in split(out, "\n")) {
        return line if (find(line, ": error:") >= 0 || find(line, ": fatal error:") >= 0)
    }
    return ""
}

// the error text of clang's first error line in `out`, past its place and `error: `, "" when none
def private clang_error_text(out : string) : string {
    let line = clang_error_line(out)
    let at = find(line, "error: ")
    return at < 0 ? "" : slice(line, at + 7)
}

// the known-difference line that pins `unit` with `difference`, printed for a unit that differs
// outside a strict corpus when the known differences do not pin it, its cause the listed one or
// one to read from the differences
def private print_known_line(lists : Pp6Lists; unit, difference : string; strict : bool) {
    return if (strict)
    let known = known_difference(listed_reason(lists.known, unit))
    return if (known.difference == difference)
    let cause = empty(known.cause) ? "<the cause, read from the differences>" : known.cause
    print("    known difference: {list_suffix(unit)}\t{difference}\t{cause}\n")
}

// the units of the C files `paths` under the sidecar `sidecar`'s defines, include folders and
// forced includes, as the converter dumps them
def private sidecar_units(paths : array<string>; sidecar : string; var error : string&) : array<OracleUnit> {
    let side = read_sidecar(sidecar, error)
    var flags <- [for (d in side.defines); "-D{d}"]
    flags |> push_from([for (d in side.include_dirs); "-I{d}"])
    for (f in side.include_files) {
        flags |> push_from(["-include", f])
    }
    return <- [for (p in paths); OracleUnit(path = p, flags := flags)]
}

// every project of the Rust checkout's table, each translation unit (and its bench twin) under the
// flags the converter dumps it with: the standard, include folders, defines of both sides, extras
def private project_units(var error : string&) : array<OracleUnit> {
    var units : array<OracleUnit>
    let checkout = rust_checkout()
    if (!stat(checkout).is_dir) {
        error = "corpus projects: the Rust checkout {checkout} is missing (scripts/build_c2das_rust.sh, C2DAS_RUST)"
        return <- units
    }
    for (p in project_table(checkout)) {
        var inscope flags <- clang_args(p)
        flags |> push_from([for (d in p.ours_defines); "-D{d}"])
        for (tu in [p.tu, p.bench_tu]) {
            if (!empty(tu)) {
                units |> emplace(OracleUnit(path = project_path(p, tu), flags := flags))
            }
        }
    }
    return <- units
}

//! The corpus `name` of the token oracle under `root`: a folder corpus of `corpus_units`, `lua`
//! (the list `fixtures/pp5/lua.txt`), `doom`, `chibicc` (each program's units under its sidecar),
//! `projects` (the Rust checkout's projects), each strict; or a list file of `PP6_LISTS`, by its
//! path, not strict. `error` names an unknown or missing corpus, a corpus with no unit, and a list
//! unit whose file or `-I` folder is missing - a fetch not run - never a unit refused by both.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def pp6_corpus(root, name : string; var error : string&) : Pp6Corpus {
    var corpus = Pp6Corpus(name = name, strict = true)
    if (ends_with(name, ".txt")) {
        corpus.name = base_name(name)
        corpus.strict = false
        if (!stat(name).is_reg) {
            error = "corpus list {name} is missing"
            return <- corpus
        }
        corpus.units <- list_units(name)
        error = empty(corpus.units) ? "corpus list {name} names no unit" : missing_list_input(name, corpus.units)
        return <- corpus
    }
    if (name == "lua") {
        let list = "compare/pp/fixtures/pp5/lua.txt"
        corpus.units <- list_units(list)
        let first = empty(corpus.units) ? "" : corpus.units[0].path
        if (empty(first) || !stat(first).is_reg) {
            error = "corpus lua: {first} is missing (fetch it with lua/fetch.sh)"
        }
    } elif (name == "doom" || name == "chibicc") {
        let folder = name == "doom" ? doom_sources::SOURCES : sources::SOURCES
        if (!stat(folder).is_dir) {
            error = "corpus {name}: {folder} is missing (fetch it with {name}/fetch.sh)"
            return <- corpus
        }
        let paths <- (name == "doom" ? doom_sources::program_sources()
                                     : [for (u in sources::UNITS); path_join(sources::SOURCES, "{u}.c")])
        corpus.units <- sidecar_units(paths, name == "doom" ? doom_sources::SIDECAR : sources::SIDECAR, error)
    } elif (name == "projects") {
        corpus.units <- project_units(error)
    } else {
        corpus.units <- oracle_units(corpus_units(root, name, error))
    }
    if (empty(error) && empty(corpus.units)) {
        error = "corpus {name} has no unit"
    }
    return <- corpus
}

// the error of the first unit of the list `name` whose file or `-I` folder is missing, "" when none
def private missing_list_input(name : string; units : array<OracleUnit>) : string {
    for (u in units) {
        return "corpus list {name}: unit {u.path} is missing (compare/pp/fetch.sh fetches the outside ones)" if (!stat(u.path).is_reg)
        for (f in u.flags) {
            let dir = slice(f, 2)
            if (starts_with(f, "-I") && !stat(dir).is_dir) {
                return "corpus list {name}: {u.path}'s include folder {dir} is missing (compare/pp/fetch.sh fetches the outside ones)"
            }
        }
    }
    return ""
}

//! The corpora of a set: the fast set (`PP6_FAST`), or with `full` the fast set, `PP6_FULL` and
//! every other list of `PP6_LISTS` in name order.
def pp6_set(full : bool) : array<string> {
    var names := PP6_FAST
    if (full) {
        names |> push_from(PP6_FULL)
        var lists : array<string>
        dir(PP6_LISTS) $(f) {
            let list = path_join(PP6_LISTS, f)
            if (ends_with(f, ".txt") && !has_value(PP6_FAST, list)) {
                lists |> push(list)
            }
        }
        sort(lists)
        names |> push_from(lists)
    }
    return <- names
}

//! The lines of the lists - `KNOWN_DIFFERENCES` and the reference failures
//! `refs` - that name no unit of the full set's corpora under `root`, each printed; `error` names a
//! corpus that is unknown or missing.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def pp6_lines_in_no_corpus(root : string; lists : Pp6Lists; refs : array<ReferenceFailure>; var error : string&) : int {
    var paths : array<string>
    for (name in pp6_set(true)) {
        let corpus <- pp6_corpus(root, name, error)
        return 0 if (!empty(error))
        paths |> push_from([for (u in corpus.units); u.path])
    }
    return lines_in_no_unit(lists.known, KNOWN_DIFFERENCES, paths) + lines_in_no_unit(refs, REFERENCE_FAILURES, paths)
}

// the entries of the list `list` that name none of `paths`, each printed
def private lines_in_no_unit(entries : array<ReferenceFailure>; list : string; paths : array<string>) : int {
    var missing = 0
    for (e in entries) {
        var inscope one <- [e]
        var named = false
        for (p in paths) {
            named = !empty(listed_reason(one, p))
            break if (named)
        }
        if (!named) {
            missing++
            print("{e.suffix}: listed in {list}, a unit of no corpus of the full set: drop its line\n")
        }
    }
    return missing
}

//! The token oracle over the set `args.fast` or `args.full` names and the corpora, lists and units `args` names, from
//! `root`: each corpus's line and the total printed; with `full`, the list lines in no corpus
//! (`pp6_lines_in_no_corpus`) counted too, and with `check_lists` only they; `pp6_exit_code` of
//! the total, 1 also when a corpus is unknown, missing or empty, a unit cannot be read, or the run
//! names no corpus and no unit, which would compare nothing.
def run_pp6(args : OracleArgs; root : string; flags : array<string>; refs : array<ReferenceFailure>) : int {
    var error : string
    let setup <- pp2_setup(error)
    let lists <- Pp6Lists(known <- reference_failures(fread(empty(args.known_differences) ? KNOWN_DIFFERENCES : args.known_differences)))
    var names <- (args.fast || args.full) && !args.check_lists ? pp6_set(args.full) : array<string>()
    let named = !empty(names) || !empty(args.corpus) || !empty(args.list) || !empty(args.units)
    if (!named && !args.check_lists) {
        to_log(LOG_ERROR, "the token oracle names no corpus and no unit: give --fast, --full, --corpus, --list or units\n")
        return 1
    }
    if (args.print_corpora) {
        for (name in names) {
            print("{name}\n")
        }
        return 0
    }
    var total : Pp6Totals
    names |> push_from(args.corpus, args.list)
    for (name in names) {
        break if (!empty(error))
        let corpus <- pp6_corpus(root, name, error)
        if (empty(error)) {
            total += run_set_pp6(corpus, args.work, flags, refs, lists, setup.entries, setup.search, args.show, error)
        }
    }
    if (empty(error) && !empty(args.units)) {
        let corpus <- Pp6Corpus(name = "units", units <- oracle_units(args.units), strict = true)
        total += run_set_pp6(corpus, args.work, flags, refs, lists, setup.entries, setup.search, args.show, error)
    }
    if (empty(error) && (args.full || args.check_lists)) {
        total.missing += pp6_lines_in_no_corpus(root, lists, refs, error)
    }
    if (!empty(error)) {
        to_log(LOG_ERROR, "{error}\n")
        return 1
    }
    print("{describe_pp6_totals("total (pp6):", total)}\n")
    return pp6_exit_code(total)
}

//! The token oracle's command line, from the repository root: the dumper's flags and the
//! reference-failure list read as `run_oracle` reads them, then `run_pp6`.
def run_pp6_main(args : OracleArgs) : int {
    var error : string
    let flags <- preprocess_flags(error)
    let refs <- reference_failures(fread(REFERENCE_FAILURES))
    if (empty(error) && empty(refs)) {
        error = "{REFERENCE_FAILURES}: no entry read"
    }
    if (!empty(error)) {
        to_log(LOG_ERROR, "{error}\n")
        return 1
    }
    mkdir_rec(args.work)
    return run_pp6(args, getcwd(), flags, refs)
}
