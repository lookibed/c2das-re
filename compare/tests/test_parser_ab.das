options gen2
options stack = 8388608
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../../frontend/c_defines.das
require ../parse/parser_ab.das
require ../pp/pp_oracle.das
require ../rust_translator.das

//! `compare/parse/parser_ab.das`: tiny units read by both parsers through the preprocessor (one
//! equal, one refused alike with its prefix), the classes of two readings, a forced difference
//! reported with its first differing line, and the corpora's enumeration.

// the unit `text` written as `name` under the test's scratch folder and compared by both parsers
def private ab_text(dir, name, text : string) : AbResult {
    let path = path_join(dir, name)
    fwrite(path, text)
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    return ab_unit(OracleUnit(path = path), get_full_file_name(own_include_dir()), dir, predefines)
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
    t |> success(!empty(pp.pp_error) && find(ab_line(pp), pp.pp_error) >= 0, ab_line(pp))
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
    let msvc = ab_unit(OracleUnit(path = path), headers, dir, msvc_predefines, true)
    t |> equal(msvc.verdict, AbClass.EQUAL, ab_line(msvc))
    let linux_predefines <- read_predefined(predefined_path("linux"), error)
    let linux = ab_unit(OracleUnit(path = path), headers, dir, linux_predefines)
    t |> equal(linux.verdict, AbClass.BOTH_REFUSE_SAME, ab_line(linux))
    rmdir_rec(dir)
}

[test(description = "a unit's own flags reach the preprocessor as the converter's sidecar gives them: -D after the predefines, -I before the own headers, -include read first through a wrapper; without them the unit fails; an unknown flag is a difference, never a pass")]
def test_ab_unit_flags(t : T?) {
    mkdir_rec("compare/work/parser_ab_flags/inc")
    let dir = get_full_file_name("compare/work/parser_ab_flags")
    fwrite(path_join(dir, "inc/h.h"), "typedef int T;\n")
    fwrite(path_join(dir, "forced.h"), "typedef long U;\n")
    let path = path_join(dir, "flags.c")
    fwrite(path, "#include <h.h>\n#if WANT != 3\n#error no WANT\n#endif\nT a; U b;\n")
    var error = ""
    let headers = get_full_file_name(own_include_dir())
    let predefines <- read_predefined(predefined_path("linux"), error)
    let flagged = ab_unit(OracleUnit(path = path, flags <- ["-DWANT=3", "-I{dir}/inc", "-include", path_join(dir, "forced.h"), "-std=c11"]), headers, dir, predefines)
    t |> equal(flagged.verdict, AbClass.EQUAL, ab_line(flagged))
    let bare = ab_unit(OracleUnit(path = path), headers, dir, predefines)
    t |> equal(bare.verdict, AbClass.PP_FAILS, ab_line(bare))
    let unknown = ab_unit(OracleUnit(path = path, flags <- ["-fwhat"]), headers, dir, predefines)
    t |> equal(unknown.verdict, AbClass.DIFF, ab_line(unknown))
    t |> success(unknown.differs)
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

// the number of `.c` files directly in folder `folder` of the tree
def private c_file_count(folder : string) : int {
    var count = 0
    dir(folder) $(name) {
        count += ends_with(name, ".c") ? 1 : 0
    }
    return count
}

[test(description = "the corpora: fixtures lists the oracle's .c units and types-fixtures compare/types' units (each as many as its folder's .c files counted from the tree, and at least 17 and 15), converter-fixtures the converter tests' fixtures, the program corpora their units with the lane's flags; an unknown corpus is an error, never an empty set")]
def test_ab_corpora(t : T?) {
    var error = ""
    let work = "compare/work/parser_ab_corpora"
    let fixtures <- ab_corpus_units(get_full_file_name("."), "fixtures", work, error)
    t |> equal(error, "")
    let fixture_files = c_file_count("compare/parse/fixtures")
    t |> success(fixture_files >= 17, "compare/parse/fixtures .c files: {fixture_files}")
    t |> equal(length(fixtures), fixture_files)
    let types <- ab_corpus_units(get_full_file_name("."), "types-fixtures", work, error)
    t |> equal(error, "")
    let type_files = c_file_count("compare/types/fixtures")
    t |> success(type_files >= 15, "compare/types/fixtures .c files: {type_files}")
    t |> equal(length(types), type_files)
    let converter <- ab_corpus_units(get_full_file_name("."), "converter-fixtures", work, error)
    t |> equal(error, "")
    t |> success(length(converter) > 200, "{length(converter)}")
    for (c in [("lua", "lua/fetch/lua-5.4.8", 34, "-DLUA_USE_JUMPTABLE=0"), ("doom", "doom/fetch/PureDOOM", 63, "-DDOOM_IMPLEMENT_MALLOC"),
               ("chibicc", "chibicc/fetch/chibicc", 10, ""), ("chibicc-tests", "chibicc/fetch/chibicc", 41, ""),
               ("projects", path_join(rust_checkout(), "tests/manual"), 11, ""), ("csmith", "suites/csmith/fetch/csmith/build/src", 182, "")]) {
        error = ""
        var inscope units <- ab_corpus_units(get_full_file_name("."), c._0, work, error)
        if (!stat(c._1).is_dir) {
            t |> success(empty(units) && find(error, "missing") >= 0, "{c._0}: {error}")
            continue
        }
        t |> equal(error, "", c._0)
        t |> equal(length(units), c._2, c._0)
        t |> success(empty(c._3) || has_value(units[0].flags, c._3), "{c._0}: {c._3}")
    }
    error = ""
    let none <- ab_corpus_units(get_full_file_name("."), "nope", work, error)
    t |> equal(length(none), 0)
    t |> success(starts_with(error, "unknown corpus 'nope'"), error)
}
