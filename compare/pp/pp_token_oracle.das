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
//! section 5 over every corpus, with `gcc -E` as the second reference, the units where clang and
//! gcc disagree listed as implementation-defined.

//! A corpus of the token oracle: its units, and whether it is held to clang alone (`strict`: a
//! suite or a project, which must be clean) or may be implementation-defined where clang and gcc
//! disagree.
struct Pp6Corpus {
    name : string
    units : array<OracleUnit>
    strict : bool
}

//! The folder of the committed corpus lists of the preprocessor-loading inputs.
let PP6_LISTS = "compare/pp/corpus"

//! The list of implementation-defined units the runner reads, from the repository root.
let IMPLEMENTATION_DEFINED = "compare/pp/implementation_defined.txt"

//! The list of known differences: units of a corpus that is not strict where the preprocessor
//! differs from clang and gcc agrees with clang, each with its cause.
let KNOWN_DIFFERENCES = "compare/pp/known_differences.txt"

//! The corpora of the fast set: the fixtures, the own headers, c-testsuite and the committed lists
//! of the oracle's own fixtures, which need no fetch.
let PP6_FAST <- ["frontend", "pp2", "pp3", "pp4", "c-testsuite", "compare/pp/corpus/pp6.txt", "compare/pp/corpus/std.txt",
                 "compare/pp/corpus/hideset.txt", "compare/pp/corpus/hideset2.txt", "compare/pp/corpus/pragma_operands.txt"]

//! The named corpora the full set adds before every list of `PP6_LISTS`: gcc-torture and every
//! project's units.
let PP6_FULL <- ["gcc-torture", "lua", "doom", "chibicc", "projects"]

//! The gcc the second reference runs, and the file its pinned version is read from.
let PP6_GCC = "gcc-14"
let PP6_VERSIONS = "VERSIONS.md"

//! The C standard gcc is given when the unit names none: clang's default for C, which gcc-14's
//! default is too, written out so a gcc of another default reads the same dialect.
let GCC_DEFAULT_STD = "-std=gnu17"

//! The gcc flags of the clang flags `clang`: each flag gcc spells the same kept (`-undef`, `-D`,
//! `-funsigned-char`, `-w`, `-nostdinc`, `-isystem`, `-I`, `-x`, `-std=`, `-include`), `-std=gnu17`
//! first unless one is named; `-target` and its triple have no gcc twin and are dropped into
//! `dropped`, the native gcc-14 being that target, and so is any other flag.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def gcc_flags(clang : array<string>; var dropped : array<string>) : array<string> {
    var flags : array<string>
    let named_std = !empty([for (f in clang); f; where starts_with(f, "-std=")])
    if (!named_std) {
        flags |> push(GCC_DEFAULT_STD)
    }
    var i = 0
    while (i < length(clang)) {
        let f = clang[i]
        let has_operand = i + 1 < length(clang)
        if (f == "-target" && has_operand) {
            dropped |> push_from([f, clang[i + 1]])
            i++
        } elif ((f == "-isystem" || f == "-x" || f == "-include") && has_operand) {
            flags |> push_from([f, clang[i + 1]])
            i++
        } elif (f == "-undef" || f == "-funsigned-char" || f == "-w" || f == "-nostdinc" || starts_with(f, "-D")
                || starts_with(f, "-I") || starts_with(f, "-std=")) {
            flags |> push(f)
        } else {
            dropped |> push(f)
        }
        i++
    }
    return <- flags
}

//! The gcc version `PP6_VERSIONS`'s text `versions` pins on its `gcc:` line, "" when none.
def pinned_gcc(versions : string) : string {
    for (line in split(versions, "\n")) {
        if (starts_with(line, "gcc: ")) {
            let rest = strip(slice(line, 5))
            let blank = find(rest, " ")
            return blank < 0 ? rest : slice(rest, 0, blank)
        }
    }
    return ""
}

//! Why gcc cannot be the second reference: "" when `PP6_GCC -dumpfullversion` answers the version
//! `PP6_VERSIONS` pins; asked once, at the first unit gcc reads, so a run whose units are all clean
//! needs no gcc.
var private gcc_refusal = "unasked"

def private checked_gcc : string {
    if (gcc_refusal == "unasked") {
        var version : string
        let rc = run_and_capture([PP6_GCC, "-dumpfullversion"], version, 30.0)
        let pin = pinned_gcc(fread(PP6_VERSIONS))
        let ok = rc == 0 && !empty(pin) && strip(version) == pin
        gcc_refusal = ok ? "" : "{PP6_GCC} -dumpfullversion gives '{strip(version)}', {PP6_VERSIONS} pins gcc '{pin}': the second reference runs the pinned gcc"
    }
    return gcc_refusal
}

//! clang's `__TIMESTAMP__` at `ORACLE_EPOCH`, given to gcc as a definition: gcc takes the name from
//! the file's modification time, which no `SOURCE_DATE_EPOCH` fixes.
let GCC_TIMESTAMP = "Sun Sep  9 01:46:40 2001"

//! What gcc gave on a unit clang and the preprocessor disagree on: `error` when it gave no answer
//! (not the pinned gcc, or it refused the unit); whether clang's and gcc's streams disagree; the
//! clang/gcc part of the unit's difference line; and whether the preprocessor's stream is gcc's.
struct GccAnswer {
    error : string
    disagrees : bool
    shown : string
    pp_agrees : bool
}

// the tokens `toks` with no line starts: `-P` lays lines out as each printer likes
def private without_bol(toks : array<OracleToken>) : array<Pp2Token> =>
    <- [for (t in toks); Pp2Token(tok = OracleToken(kind = t.kind, spelling = t.spelling))]

// the first difference of `a` and `b` as `clang [...] | <side> [...]`, "" when the streams are equal
def private first_difference(a : array<OracleToken>; b : array<Pp2Token>; side : string) : string {
    var gave_up = false
    var inscope differences <- pp2_differences(a, b, PP2_ALIGN_LIMIT, gave_up)
    return "" if (empty(differences))
    let d = differences[0]
    var inscope b_side <- [for (t in b); t.tok]
    return "clang [{oracle_spellings(a, d.clang_at, d.clang_count)}] | {side} [{oracle_spellings(b_side, d.pp_at, d.pp_count)}]"
}

//! The unit `r` compared once more, under gcc: `gcc -E -P` with `gcc_flags` of clang's flags, at
//! `ORACLE_EPOCH` and `GCC_TIMESTAMP`, its output token-dumped by clang as clang's own is. clang and
//! gcc disagree when their streams differ by kind or spelling - line starts left out, `-P` lays
//! lines out as each printer likes - or their `#pragma` line counts differ, or clang refuses the
//! unit and gcc accepts it. The preprocessor agrees with gcc when it raised no error and its stream
//! is gcc's as it is compared with clang's - kind, spelling and line start - with as many pragmas.
//! A gcc that is not the pinned one (`checked_gcc`) answers nothing: its error makes the unit differ.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def gcc_answer(r : Pp2Result; work : string) : GccAnswer {
    var answer = GccAnswer(error = checked_gcc())
    if (!empty(answer.error)) {
        answer.shown = answer.error
        return answer
    }
    var dropped : array<string>
    let out_path = path_join(work, "{base_name(r.unit)}.gcc.i")
    var argv <- [PP6_GCC, "-E", "-P", "-D__TIMESTAMP__=\"{GCC_TIMESTAMP}\""]
    argv |> push_from(gcc_flags(r.clang_flags, dropped), [r.read, "-o", out_path])
    var out : string
    let env <- ["SOURCE_DATE_EPOCH={ORACLE_EPOCH}"]
    if (run_and_capture(argv, "", env, out, 300.0) != 0) {
        answer.error = r.clang_refused ? "gcc -E refuses the unit too" : "gcc -E: {slice(out, 0, 400)}"
        answer.shown = "gcc refuses"
        return answer
    }
    var gcc_dump_text : string
    var inscope gcc : array<OracleToken>
    if (clang_output_tokens(out_path, gcc_dump_text, gcc) != 0) {
        answer.error = "clang -dump-tokens of gcc's output failed"
        answer.shown = answer.error
        return answer
    }
    let gcc_pragmas = pragma_lines(fread(out_path))
    var inscope pp <- [for (t in r.pp_stream); Pp2Token(tok = t)]
    answer.pp_agrees = empty(r.errors) && r.pp_pragmas == gcc_pragmas && empty(first_difference(gcc, pp, "pp"))
    if (r.clang_refused) {
        answer.disagrees = true
        answer.shown = "clang refuses, gcc accepts"
        return answer
    }
    var clang_dump_text : string
    var inscope clang : array<OracleToken>
    if (clang_output_tokens(r.preprocessed, clang_dump_text, clang) != 0) {
        answer.error = "clang -dump-tokens of clang's output failed"
        answer.shown = answer.error
        return answer
    }
    var inscope clang_flat <- [for (t in without_bol(clang)); t.tok]
    var inscope gcc_flat <- without_bol(gcc)
    answer.shown = first_difference(clang_flat, gcc_flat, "gcc")
    if (empty(answer.shown) && gcc_pragmas != r.clang_pragmas) {
        answer.shown = "pragma lines: clang {r.clang_pragmas} | gcc {gcc_pragmas}"
    }
    answer.disagrees = !empty(answer.shown)
    if (!answer.disagrees) {
        answer.shown = "gcc agrees with clang"
    }
    return answer
}

//! Whether a unit `clang -E` refuses, in a corpus that is not strict, is refused alike by the
//! preprocessor: its first error stands where clang's does, the same presumed file and line.
//! An error elsewhere is another refusal, which hides whatever the preprocessor accepted up to it.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def refused_alike(r : Pp2Result) : bool => !empty(r.errors) && !empty(r.clang_error_at) && r.pp_error_at == r.clang_error_at

//! The class of a unit to the token oracle.
enum Pp6Class {
    clean                   //!< the preprocessor's stream is clang's
    refused                 //!< clang refuses the unit and the preprocessor's first error stands at clang's: nothing to compare
    implementation_defined  //!< it is not, clang and gcc disagree on the unit, and the preprocessor's stream is gcc's
    differs                 //!< it is not, and gcc agrees with clang, refused the unit, the preprocessor is not gcc either, or the corpus is strict
}

//! The class of a unit whose expansion-oracle class is `cls`: clean when clean; else
//! implementation-defined when the corpus is not `strict`, gcc read the unit (`gcc.error` empty),
//! disagrees with clang and the preprocessor's stream is gcc's (`gcc.pp_agrees`); else it differs.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def pp6_class(cls : Pp2Class; gcc : GccAnswer; strict : bool) : Pp6Class {
    return Pp6Class.clean if (cls == Pp2Class.clean)
    return Pp6Class.implementation_defined if (!strict && empty(gcc.error) && gcc.disagrees && gcc.pp_agrees)
    return Pp6Class.differs
}

//! What a set gave the token oracle: the units of each verdict, and the tokens and reference
//! failures as `OracleTotals` counts them.
struct Pp6Totals {
    clean : int
    refused : int
    known : int             //!< differs, and the known differences name it with this difference in a corpus that is not strict
    listed : int            //!< implementation-defined, and the list names it with this difference
    unlisted : int          //!< implementation-defined, and the list does not name it: fails the run
    changed : int           //!< a list names it with another difference: fails the run
    differs : int
    stale : int             //!< a list names it, and it is clean or refused by both: fails the run
    missing : int           //!< a list line naming no unit of the full set: fails the run
    oracle : OracleTotals
}

def operator +=(var a : Pp6Totals; b : Pp6Totals) {
    a.clean += b.clean
    a.refused += b.refused
    a.known += b.known
    a.listed += b.listed
    a.unlisted += b.unlisted
    a.changed += b.changed
    a.differs += b.differs
    a.stale += b.stale
    a.missing += b.missing
    a.oracle += b.oracle
}

//! The totals line of `t` headed `name`.
def describe_pp6_totals(name : string; t : Pp6Totals) : string {
    let o = t.oracle
    return "{name} {t.clean} clean, {t.refused} refused by both, {t.listed} implementation-defined (listed), {t.unlisted} implementation-defined (unlisted), {t.known} known differences, {t.changed} listed with another difference, {t.differs} differ, {o.listed} reference failures (listed), {o.unlisted} reference failures (unlisted), {t.stale} listed units clean, {o.stale} listed reference failures preprocessed, {t.missing} list lines in no corpus; {o.tokens} tokens"
}

//! The run's exit code: 0 when no unit differs, every list line names its unit with the difference
//! the run gives, every implementation-defined unit and every reference failure is listed and every
//! list line names a unit; else 1.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def pp6_exit_code(t : Pp6Totals) : int {
    let failed = t.differs + t.unlisted + t.changed + t.stale + t.missing + t.oracle.unlisted
    return failed == 0 ? 0 : 1
}

//! The preprocessor's part of a unit's difference line: on a unit clang refuses, that it accepts it
//! or where both first errors stand; else its first difference from clang, its first error, or its
//! pragma lines.
def pp_answer(r : Pp2Result) : string {
    if (r.clang_refused) {
        return "pp accepts it" if (empty(r.errors))
        return "clang refuses at {r.clang_error_at}, pp at {r.pp_error_at}: {r.errors[0]}"
    }
    for (s in r.shown) {
        let at = find(s, "clang [")
        return slice(s, at) if (at >= 0)
    }
    return "pp error: {r.errors[0]}" if (!empty(r.errors))
    return "pp: pragma lines {r.pp_pragmas}, clang {r.clang_pragmas}"
}

//! A unit's difference line, what a list line pins: gcc's part (`GccAnswer.shown`), then the
//! preprocessor's (`pp_answer`); a tab in a spelling written `\t`, the list's separator.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def pp6_difference(r : Pp2Result; gcc : GccAnswer) : string {
    let text = empty(gcc.shown) ? pp_answer(r) : "{gcc.shown}; {pp_answer(r)}"
    return replace(text, "\t", "\\t")
}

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

//! The lists a unit's verdict is read against: the implementation-defined units and the known
//! differences.
struct Pp6Lists {
    impl : array<ReferenceFailure>
    known : array<ReferenceFailure>
}

//! A unit of class `cls` whose difference line is `difference` counted into `totals` against
//! `lists`, and the line printed for it. An implementation-defined unit is listed when the list
//! names it with `difference`, else unlisted or, named with another, changed; a unit that differs
//! is a known difference when the known differences name it with `difference` and the corpus is not
//! `strict`, changed when they name it with another; a clean or refused unit either list names is
//! stale. A refused unit is printed with both first errors.
[arch(at="ARCHITECTURE_TOKEN_ORACLE.md#pp6")]
def count_pp6(lists : Pp6Lists; unit, difference : string; cls : Pp6Class; strict : bool; var totals : Pp6Totals) : string {
    let reason = listed_reason(lists.impl, unit)
    let known = known_difference(listed_reason(lists.known, unit))
    let is_known = !empty(known.cause)
    if (cls == Pp6Class.clean || cls == Pp6Class.refused) {
        if (cls == Pp6Class.clean) {
            totals.clean++
        } else {
            totals.refused++
        }
        let seen = cls == Pp6Class.refused ? "{unit}: refused by both: {difference}" : ""
        if (!empty(reason) || is_known) {
            totals.stale++
            let what = !empty(reason) ? "implementation-defined ({reason})" : "a known difference ({known.cause})"
            return "{unit}: listed as {what}, {cls}: drop its line"
        }
        return seen
    } elif (cls == Pp6Class.differs) {
        if (is_known && !strict) {
            if (known.difference == difference) {
                totals.known++
                return "{unit}: differs (known): {known.cause}"
            }
            totals.changed++
            return "{unit}: differs, listed as a known difference with another one: {known.difference}"
        }
        totals.differs++
        return !empty(reason) ? "{unit}: differs, listed as implementation-defined: {reason}" : "{unit}: differs"
    } elif (empty(reason)) {
        totals.unlisted++
        return "{unit}: implementation-defined (unlisted)"
    } elif (reason != difference) {
        totals.changed++
        return "{unit}: implementation-defined, listed with another difference: {reason}"
    }
    totals.listed++
    return "{unit}: implementation-defined (listed): {reason}"
}

//! The token oracle over `corpus`: each unit through the expansion oracle; a unit clang refuses in a
//! corpus that is not strict refused by both when `refused_alike`, else through gcc; each other unit
//! that is not clean through gcc; each classed and counted against `lists`, each not clean printed
//! with its differences and gcc's answer, and one a list does not pin with the list line that
//! pins it; then the corpus's totals line. `error` names a unit the preprocessor cannot read.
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
        var gcc : GccAnswer
        var cls = Pp6Class.clean
        if (!both_read && refused_alike(r)) {
            cls = Pp6Class.refused
        } elif (!both_read || r.cls != Pp2Class.clean) {
            gcc = gcc_answer(r, work)
            cls = pp6_class(Pp2Class.differs, gcc, corpus.strict)
        }
        let difference = cls == Pp6Class.clean ? "" : pp6_difference(r, gcc)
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
        let gcc_line = (!empty(gcc.error) ? gcc.error : !gcc.disagrees ? "gcc agrees with clang"
                        : gcc.pp_agrees ? "clang and gcc disagree, pp is gcc: {gcc.shown}" : "clang and gcc disagree, pp is neither: {gcc.shown}")
        print("    gcc: {gcc_line}\n")
        print_list_line(lists, u.path, difference, cls, corpus.strict)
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

// the list line that pins `unit` with `difference`, printed when its list does not: an
// implementation-defined unit's line, or the known-difference line of a unit that differs outside
// a strict corpus, its cause the listed one or one to read from the differences
def private print_list_line(lists : Pp6Lists; unit, difference : string; cls : Pp6Class; strict : bool) {
    let suffix = list_suffix(unit)
    if (cls == Pp6Class.implementation_defined && listed_reason(lists.impl, unit) != difference) {
        print("    list it: {suffix}\t{difference}\n")
    } elif (cls == Pp6Class.differs && !strict) {
        let known = known_difference(listed_reason(lists.known, unit))
        if (known.difference != difference) {
            let cause = empty(known.cause) ? "<the cause, read from the differences>" : known.cause
            print("    known difference: {suffix}\t{difference}\t{cause}\n")
        }
    }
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

//! The lines of the lists - `IMPLEMENTATION_DEFINED`, `KNOWN_DIFFERENCES` and the reference failures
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
    return (lines_in_no_unit(lists.impl, IMPLEMENTATION_DEFINED, paths) + lines_in_no_unit(lists.known, KNOWN_DIFFERENCES, paths)
            + lines_in_no_unit(refs, REFERENCE_FAILURES, paths))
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
    let lists <- Pp6Lists(impl <- reference_failures(fread(IMPLEMENTATION_DEFINED)),
                          known <- reference_failures(fread(empty(args.known_differences) ? KNOWN_DIFFERENCES : args.known_differences)))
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
