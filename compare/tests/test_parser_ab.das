options gen2
options stack = 8388608
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../../frontend/c_defines.das
require ../parse/parser_ab.das

//! `compare/parse/parser_ab.das`: tiny units read by both parsers through the preprocessor (one
//! equal, one refused alike with its prefix), the classes of two readings, a forced difference
//! reported with its first differing line, and the corpora's enumeration.

// the unit `text` written as `name` under the test's scratch folder and compared by both parsers
def private ab_text(dir, name, text : string) : AbResult {
    let path = path_join(dir, name)
    fwrite(path, text)
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    return ab_unit(path, get_full_file_name(own_include_dir()), predefines)
}

[test(description = "tiny units through the preprocessor and both parsers: a unit with a typedef, a record and a function reads alike; a unit that fails reads alike with its prefix; a unit with a preprocessing error is PP-FAILS")]
def test_ab_units(t : T?) {
    let dir = "compare/work/parser_ab_test"
    mkdir_rec(dir)
    let equal_unit = ab_text(dir, "equal.c", "#include <stddef.h>\ntypedef struct S \{ int a : 3; \} S;\nstatic int f(S *s) \{ for (int i = 0; i < 2; i++) \{ if (i) continue; \} return sizeof(*s) + (int)offsetof(S, a); \}\n")
    t |> equal(equal_unit.verdict, AbClass.EQUAL, ab_line(equal_unit))
    t |> success(!equal_unit.differs)
    let refused = ab_text(dir, "refused.c", "int a[-1];\nint b = ;\n")
    t |> equal(refused.verdict, AbClass.BOTH_REFUSE_SAME, ab_line(refused))
    let pp = ab_text(dir, "pp.c", "#if\nint x;\n#endif\n")
    t |> equal(pp.verdict, AbClass.PP_FAILS, ab_line(pp))
    rmdir_rec(dir)
}

[test(description = "a unit opened under the msvc dialect, as Dumper C opens it for an msvc target: its predefines (_WIN32), its feature answers (__has_attribute(dllexport)) and its builtin typedef size_t, none of which the linux dialect has, and its declarations read alike")]
def test_ab_dialect(t : T?) {
    let dir = "compare/work/parser_ab_dialect"
    mkdir_rec(dir)
    let path = path_join(dir, "dialect.c")
    fwrite(path, "#if defined(_WIN32) && __has_attribute(dllexport)\nsize_t x;\n#else\nint y = ;\n#endif\n")
    var error = ""
    let headers = get_full_file_name(own_include_dir())
    let msvc_predefines <- read_predefined(predefined_path("msvc"), error)
    t |> equal(error, "")
    let msvc = ab_unit(path, headers, msvc_predefines, true)
    t |> equal(msvc.verdict, AbClass.EQUAL, ab_line(msvc))
    let linux_predefines <- read_predefined(predefined_path("linux"), error)
    let linux = ab_unit(path, headers, linux_predefines)
    t |> equal(linux.verdict, AbClass.BOTH_REFUSE_SAME, ab_line(linux))
    rmdir_rec(dir)
}

[test(description = "the class of two readings by which side failed and whether the texts differ; a forced difference names its first differing line, both sides")]
def test_ab_classes(t : T?) {
    let ok = AbReading(text = "a\nb\n")
    let other = AbReading(text = "a\nc\n")
    let failed = AbReading(failed = true, text = "error: x\n")
    let failed_other = AbReading(failed = true, text = "error: y\n")
    t |> equal(ab_class(ok, ok), AbClass.EQUAL)
    t |> equal(ab_class(ok, other), AbClass.DIFF)
    t |> equal(ab_class(failed, ok), AbClass.RD_REFUSES_ONLY)
    t |> equal(ab_class(ok, failed), AbClass.LR_REFUSES_ONLY)
    t |> equal(ab_class(failed, failed), AbClass.BOTH_REFUSE_SAME)
    t |> equal(ab_class(failed, failed_other), AbClass.BOTH_REFUSE_DIFFERENT)
    let r = ab_compare("u.c", ok, other)
    t |> success(r.differs)
    t |> equal(r.line, 2)
    t |> equal(ab_line(r), "DIFF u.c: line 2\n  rd: b\n  lr: c")
    var totals = AbTotals(listed = 3, differing = 1)
    totals.counts |> resize(int(AbClass.PP_FAILS) + 1)
    totals.counts[int(AbClass.EQUAL)] = 1
    totals.counts[int(AbClass.DIFF)] = 1
    totals.counts[int(AbClass.PP_FAILS)] = 1
    t |> equal(ab_bad(totals), 1)
    t |> success(starts_with(ab_summary("x", totals), "corpus x: listed 3 compared 2 pp-fails 1 differing 1\n"))
}

[test(description = "the corpora: fixtures lists the oracle's .c units, types-fixtures compare/types' units, converter-fixtures the converter tests' fixtures; an unknown corpus is an error, never an empty set")]
def test_ab_corpora(t : T?) {
    var error = ""
    let fixtures <- ab_corpus_units(get_full_file_name("."), "fixtures", error)
    t |> equal(error, "")
    t |> equal(length(fixtures), 17)
    let types <- ab_corpus_units(get_full_file_name("."), "types-fixtures", error)
    t |> equal(error, "")
    t |> equal(length(types), 13)
    let converter <- ab_corpus_units(get_full_file_name("."), "converter-fixtures", error)
    t |> equal(error, "")
    t |> success(length(converter) > 200, "{length(converter)}")
    let none <- ab_corpus_units(get_full_file_name("."), "nope", error)
    t |> equal(length(none), 0)
    t |> success(starts_with(error, "unknown corpus 'nope'"), error)
}
