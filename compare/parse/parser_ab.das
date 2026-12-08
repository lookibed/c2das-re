options gen2
options indenting = 4

module parser_ab public

require strings
require math
require daslib/strings_boost
require daslib/fio
require daslib/clargs
require ../../frontend/c_grammar.das
require ../../frontend/c_dump.das
require ../../frontend/c_defines.das
require ../../frontend/pp_eval.das
require ../../converter/dumper_a.das

//! The parser A/B comparison (`compare/parse/ARCHITECTURE.md#parser-ab`): each unit preprocessed by
//! the repository's own preprocessor as Dumper C opens it, read by the RD parser (`c_unit`) and by
//! the LR grammar (`c_lr_unit`), and the two readings compared: the tree, the end cursor, the
//! typedef-name table, the side tables, the error and, after an error, the prefix Dumper C re-reads.

//! A unit's verdict, in the order the summary prints the classes.
enum AbClass {
    EQUAL
    DIFF
    RD_REFUSES_ONLY
    LR_REFUSES_ONLY
    BOTH_REFUSE_SAME
    BOTH_REFUSE_DIFFERENT
    PP_FAILS
}

//! The verdict of one unit: its class, the first differing line of the two readings (both sides,
//! truncated) when they differ, and whether they differ at all.
struct AbResult {
    unit : string
    verdict : AbClass
    differs : bool
    line : int
    rd : string
    lr : string
}

//! One reading of a unit: whether the parser failed, and its whole text.
struct AbReading {
    failed : bool
    text : string
}

// the typedef-name table over every identifier of the unit: `1` where it binds a typedef name
def private typedef_table(p : CParser) : string {
    return build_string() $(var w) {
        for (tok in p.unit.toks) {
            if (tok.kind == int(CTok.IDENTIFIER)) {
                w |> write(c_is_typedef(p, tok.sym) ? "1" : "0")
            }
        }
    }
}

// the token stream's fingerprint: what each token is and where it stands, one line per token
def private token_stream(p : CParser) : string {
    return build_string() $(var w) {
        for (tok in p.unit.toks) {
            w |> write("{tok.kind} {tok.sym} {tok.file}:{tok.line}:{tok.col} {tok.len} {tok.call}\n")
        }
    }
}

// the reading's text: the tree, the end cursor, the table and side tables, or the error with them
def private reading_text(p : CParser; u : int) : string {
    let head = p.failed ? "error: {p.err}" : c_tree_dump(p.ast, u)
    return "{head}\nend={p.pos}\ntable={typedef_table(p)}\nscopes={length(p.scopes.binding)}\n{c_side_dump(p)}"
}

//! The unit at `p`'s cursor read by `lr` or the RD parser, and after a failure the prefix Dumper C
//! re-reads (`c_parse_prefix`, under the dialect `msvc` names) by the same parser, its tree appended.
def ab_read(var p : CParser; lr : bool; msvc : bool = false) : AbReading {
    let u = lr ? c_lr_unit_of(p) : c_unit(p)
    var r = AbReading(failed = p.failed, text = reading_text(p, u))
    if (p.failed) {
        let prefix = c_parse_prefix(p, msvc) $(var q) => lr ? c_lr_unit_of(q) : c_unit(q)
        let tree = prefix >= 0 ? c_tree_dump(p.ast, prefix) : "none\n"
        r.text = "{r.text}prefix:\n{tree}"
    }
    return <- r
}

// the parser opened over the C file `path` as Dumper C opens it (`dumper_c_tu`) under the dialect
// `msvc` names: its predefines and features, the own headers searched as system ones, the file's
// folder its program root
def private open_unit(var p : CParser; path, headers : string; predefines : array<string>; msvc : bool) : bool {
    let main = get_full_file_name(path)
    let root = dir_name(main)
    p.unit.pp.file_macro_map <- file_macro_map(path, dir_name(path), ends_with(root, "/") ? root : root + "/")
    var provider = new PpFioProvider()
    return c_parser_open_source(p, provider, path, predefines, [headers], msvc, -1l, features_path(msvc ? "msvc" : "linux"), 0)
}

// the first line where `a` and `b` differ, both lines cut to `width`
def private first_difference(a, b : string; width : int) : tuple<line : int; rd : string; lr : string> {
    var inscope x <- split(a, "\n")
    var inscope y <- split(b, "\n")
    var i = 0
    while (i < length(x) && i < length(y) && x[i] == y[i]) {
        i++
    }
    let l = i < length(x) ? x[i] : "<end>"
    let r = i < length(y) ? y[i] : "<end>"
    return (line = i + 1, rd = length(l) > width ? slice(l, 0, width) : l, lr = length(r) > width ? slice(r, 0, width) : r)
}

//! The class of two readings: which side refused, and whether their texts differ.
def ab_class(rd, lr : AbReading) : AbClass {
    let same = rd.text == lr.text
    if (rd.failed && lr.failed) {
        return same ? AbClass.BOTH_REFUSE_SAME : AbClass.BOTH_REFUSE_DIFFERENT
    }
    if (rd.failed) {
        return AbClass.RD_REFUSES_ONLY
    }
    if (lr.failed) {
        return AbClass.LR_REFUSES_ONLY
    }
    return same ? AbClass.EQUAL : AbClass.DIFF
}

//! Two readings compared: the class, and the first differing line when the texts differ.
def ab_compare(unit : string; rd, lr : AbReading) : AbResult {
    var r = AbResult(unit = unit, verdict = ab_class(rd, lr), differs = rd.text != lr.text)
    if (r.differs) {
        let d = first_difference(rd.text, lr.text, 160)
        r.line = d.line
        r.rd = d.rd
        r.lr = d.lr
    }
    return r
}

//! The C file `path` preprocessed as Dumper C does and read by both parsers. The preprocessor runs
//! once per parser over the same file; the two token streams must be one, or the unit is a
//! difference. A unit whose preprocessing reports an error is `PP_FAILS`, its readings still
//! compared.
[arch(at="ARCHITECTURE.md#parser-ab")]
def ab_unit(path, headers : string; predefines : array<string>; msvc : bool = false) : AbResult {
    var rp = new CParser
    var lp = new CParser
    let clean = open_unit(*rp, path, headers, predefines, msvc)
    open_unit(*lp, path, headers, predefines, msvc)
    let rs = token_stream(*rp)
    let ls = token_stream(*lp)
    var r : AbResult
    if (rs != ls) {
        r = ab_compare(path, AbReading(text = rs), AbReading(text = ls))
        r.verdict = AbClass.DIFF
    } else {
        let rd = ab_read(*rp, false, msvc)
        let lr = ab_read(*lp, true, msvc)
        r = ab_compare(path, rd, lr)
        if (!clean) {
            r.verdict = AbClass.PP_FAILS
        }
    }
    unsafe {
        delete rp
        delete lp
    }
    return r
}

//! The line `ab_unit`'s result prints: the class and, when the readings differ, the first
//! differing line of each side.
def ab_line(r : AbResult) : string {
    let name = replace(string(r.verdict), "_", "-")
    return r.differs ? "{name} {r.unit}: line {r.line}\n  rd: {r.rd}\n  lr: {r.lr}" : "{name} {r.unit}"
}

//! The totals of a corpus: units listed, compared, each class, and the readings that differ.
struct AbTotals {
    listed : int
    counts : array<int>
    differing : int
}

//! The summary table of a corpus: listed = compared + PP-FAILS, and every class's count.
def ab_summary(name : string; t : AbTotals) : string {
    let pp = t.counts[int(AbClass.PP_FAILS)]
    return build_string() $(var w) {
        w |> write("corpus {name}: listed {t.listed} compared {t.listed - pp} pp-fails {pp} differing {t.differing}\n")
        for (c in each(AbClass.EQUAL)) {
            w |> write("  {replace(string(c), "_", "-")} {t.counts[int(c)]}\n")
        }
    }
}

//! The corpora the lane compares, each one's units sorted: `fixtures` (`compare/parse/fixtures`),
//! `c-testsuite` (single-exec, as `suites/c_testsuite/fetch.sh` fetches it), `gcc-torture`
//! (every execute unit, as `suites/gcc_torture/fetch.sh` fetches it), `types-fixtures` (the units
//! `compare/types` gives Dumper C) and `converter-fixtures` (`converter/tests/fixtures`, the units
//! the converter tests give Dumper C among them). `error` names an unknown corpus or a missing
//! folder: no corpus is empty by absence.
def ab_corpus_units(root, corpus : string; var error : string&) : array<string> {
    let folders = {"fixtures" => "compare/parse/fixtures",
                   "c-testsuite" => "suites/c_testsuite/fetch/c-testsuite/tests/single-exec",
                   "gcc-torture" => "suites/gcc_torture/fetch/gcc/gcc/testsuite/gcc.c-torture/execute",
                   "types-fixtures" => "compare/types/fixtures",
                   "converter-fixtures" => "converter/tests/fixtures"}
    var units : array<string>
    let relative = folders?[corpus] ?? ""
    if (empty(relative)) {
        error = "unknown corpus '{corpus}': fixtures, c-testsuite, gcc-torture, types-fixtures or converter-fixtures"
        return <- units
    }
    let folder = path_join(root, relative)
    if (!stat(folder).is_dir) {
        error = "corpus {corpus}: {folder} is missing"
        return <- units
    }
    dir(folder) $(name) {
        if (ends_with(name, ".c")) {
            units |> push(path_join(folder, name))
        }
    }
    sort(units)
    if (empty(units)) {
        error = "corpus {corpus}: {folder} holds no .c unit"
    }
    return <- units
}

//! The command line of `ab.das`.
[CommandLineArgs]
struct AbArgs {
    @clarg_doc = "a corpus to compare: fixtures, c-testsuite, gcc-torture, types-fixtures or converter-fixtures (repeatable)"
    corpus : array<string>
    @clarg_doc = "print only the units whose readings differ"
    quiet : bool
    @clarg_doc = "the first unit of each corpus compared, an index into its sorted units (a slice keeps one process's heap bounded)"
    from : int
    @clarg_doc = "the units of each corpus compared from --from on, 0 for every one"
    count : int
    @clarg_doc = "the dialect the units are opened under, as Dumper C opens them: linux (the default) or msvc"
    dialect : string = "linux"
    @clarg_name = "print-count"
    @clarg_doc = "print each named corpus's unit count and compare nothing"
    print_count : bool
    @clarg_positional
    @clarg_doc = "C files compared besides the corpora"
    units : array<string>
}

// one set's units compared and printed, then its summary; the totals returned
def private ab_set(name : string; units : array<string>; headers : string; predefines : array<string>; msvc, quiet : bool) : AbTotals {
    var t = AbTotals(listed = length(units))
    t.counts |> resize(int(AbClass.PP_FAILS) + 1)
    for (u in units) {
        let r = ab_unit(u, headers, predefines, msvc)
        t.counts[int(r.verdict)]++
        t.differing += r.differs ? 1 : 0
        if (!quiet || r.differs) {
            print("{ab_line(r)}\n")
        }
    }
    print(ab_summary(name, t))
    return <- t
}

//! The run over the named corpora and units: exit 0 when no unit's readings differ and no unit is
//! classed other than EQUAL, BOTH-REFUSE-SAME or PP-FAILS; 1 otherwise or when a corpus is unknown
//! or missing.
def run_parser_ab(args : AbArgs) : int {
    var error = args.dialect == "linux" || args.dialect == "msvc" ? "" : "unknown dialect '{args.dialect}': linux or msvc"
    let msvc = args.dialect == "msvc"
    let predefines <- empty(error) ? read_predefined(predefined_path(args.dialect), error) : array<string>()
    if (!empty(error)) {
        print("parser-ab: {error}\n")
        return 1
    }
    let headers = get_full_file_name(own_include_dir())
    let root = get_full_file_name(".")
    var bad = 0
    for (corpus in args.corpus) {
        var inscope units <- ab_corpus_units(root, corpus, error)
        if (!empty(error)) {
            print("parser-ab: {error}\n")
            return 1
        }
        if (args.print_count) {
            print("{length(units)}\n")
            continue
        }
        let first = min(args.from, length(units))
        let last = args.count > 0 ? min(first + args.count, length(units)) : length(units)
        var inscope slice_units <- [for (i in range(first, last)); units[i]]
        let shown = msvc ? "{corpus} (msvc)" : corpus
        let t = ab_set(args.from > 0 || args.count > 0 ? "{shown}[{first}:{last}]" : shown, slice_units, headers, predefines, msvc, args.quiet)
        bad += ab_bad(t)
    }
    if (!empty(args.units)) {
        let t = ab_set(msvc ? "units (msvc)" : "units", args.units, headers, predefines, msvc, args.quiet)
        bad += ab_bad(t)
    }
    return bad > 0 ? 1 : 0
}

//! The units of totals `t` that fail the lane: every differing reading, and every class but EQUAL,
//! BOTH-REFUSE-SAME and PP-FAILS.
def ab_bad(t : AbTotals) : int {
    let off_class = t.counts[int(AbClass.DIFF)] + t.counts[int(AbClass.RD_REFUSES_ONLY)] + t.counts[int(AbClass.LR_REFUSES_ONLY)] + t.counts[int(AbClass.BOTH_REFUSE_DIFFERENT)]
    return max(off_class, t.differing)
}
