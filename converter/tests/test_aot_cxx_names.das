options gen2
// the pipeline parses clang's JSON dump below the test's own frames
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../tiers.das
require ../dumper_a.das

//! A record or enum whose C name daslang's AOT context code spells unqualified in the namespace
//! that holds the program's records and enums (`pair`, `vector`, `Context`, ...) takes the `_c_`
//! prefix (`emit.das` `AOT_CXX_NAMES`), so the AOT host compiles; a function, a global or an
//! enumerator of such a name, and an ordinary record, keep their names.

let FIXTURES = "converter/tests/fixtures"

[test]
def test_aot_cxx_names(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_aot_cxx_names", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/aot_cxx_names.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "3 2 14\n5 2 1 9 45\n6 12 7 8 9 10\n11 12 13 14\n")
    let res <- convert("{FIXTURES}/aot_cxx_names.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    let das_path = res.das_path
    t |> run("a record, a typedef'd record and an enum of a name the AOT context spells take the `_c_` prefix") @(t : T?) {
        for (renamed in ["struct _c_pair \{", "struct _c_vector \{", "items : _c_pair[2]", "struct _c_Context \{", "enum _c_TArray \{", "var c : _c_Context", "_c_TArray.T_TWO", "struct _c_TDim \{", "struct _c_Func \{", "struct _c_printf \{", "struct _c_init \{", "struct _c_hint \{", "struct _c_variadic \{", "struct _c_llvm_env \{", "struct _c_ctx_aot_cxx_names \{", "c : _c_ctx_aot_cxx_names"]) {
            t |> equal(text |> contains(renamed), true, renamed)
        }
        for (gone in ["struct pair \{", "struct vector \{", "struct Context \{", "enum TArray \{"]) {
            t |> equal(text |> contains(gone), false, gone)
        }
    }
    t |> run("a function, a global, an enumerator and an ordinary record keep their names") @(t : T?) {
        for (kept in ["struct ordinary \{", "def NameLookup(", "var SimFunction : int = 40", "    make_shared\n    vec4f\n", "side.vec4f", "enum side \{"]) {
            t |> equal(text |> contains(kept), true, kept)
        }
        t |> equal(text |> contains("_c_ordinary"), false, text)
        t |> equal(text |> contains("_c_NameLookup") || text |> contains("_c_SimFunction") || text |> contains("_c_side") || text |> contains("_c_make_shared"), false, text)
    }
    t |> run("the program prints what the native build prints under interp, jit, exe and aot") @(t : T?) {
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(das_path, tier, path_join(work_root, tier), out, CONVERTED_MODULES)
            t |> equal(rc, 0, "{tier}: {out}")
            let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(lines, native.output, tier)
        }
    }
    t |> run("a record whose reserved name renames onto another record's is refused with both names") @(t : T?) {
        let c_path = path_join(work_root, "tag_clash.c")
        fwrite(c_path, "struct pair \{ int a; \};\nstruct _c_pair \{ int b; \};\nint main(void) \{ struct pair p = \{1\}; struct _c_pair q = \{2\}; return p.a + q.b - 3; \}\n")
        let clash <- convert(c_path, path_join(work_root, "tag_clash"), "linux", "", "")
        t |> success(clash.error |> contains("C record or enum names `pair` and `_c_pair` are both `_c_pair` in das, which reserves `pair`; not lowered"), clash.error)
    }
    rmdir_rec(work_root)
}

// the two-unit program converted under `layout`, checked against `kept` and `renamed` spellings in
// the module that defines the records, and run under the four tiers against its native build
def private units_agree(t : T?; work_root, layout : string; renamed, kept : array<string>) {
    let paths <- ["{FIXTURES}/aot_cxx_units/lexer.c", "{FIXTURES}/aot_cxx_units/main.c"]
    let native = native_run(default_clang(), ["-w"], paths, path_join(work_root, "{layout}_native"), 60.0, array<string>())
    t |> equal(native.output, "14\n", native.output)
    let res <- convert_program(paths, path_join(work_root, layout), "linux", "", "", "", "", "main", layout)
    t |> equal(res.error, "")
    let defining = path_join(path_join(work_root, layout), layout == "single" ? "main.das" : "lexer.das")
    let text = fread(defining)
    for (spelled in renamed) {
        t |> equal(text |> contains(spelled), true, "{layout}: {spelled}")
    }
    for (spelled in kept) {
        t |> equal(text |> contains(spelled), true, "{layout}: {spelled}")
    }
    for (tier in ["interp", "jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(res.das_path, tier, path_join(work_root, "{layout}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, "{layout} {tier}: {out}")
        t |> equal(join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n"), native.output, "{layout} {tier}")
    }
}

[test]
def test_aot_cxx_unit_names(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_aot_cxx_units", dir_error)
    t |> equal(dir_error, "")
    t |> run("under the source layouts a record named like its unit's module, or like the entry's AOT context, takes the `_c_` prefix") @(t : T?) {
        for (layout in ["source", "source-cut"]) {
            units_agree(t, work_root, layout, ["struct _c_lexer \{", "struct _c_ctx_main \{", "ctx : _c_ctx_main"], ["struct token \{"])
        }
    }
    t |> run("under the single layout only the entry's AOT context takes it: no module is named `lexer`") @(t : T?) {
        units_agree(t, work_root, "single", ["struct _c_ctx_main \{"], ["struct lexer \{", "struct token \{"])
    }
    rmdir_rec(work_root)
}

// a one-file program written as `<stem>.c` holding a record named like its AOT context, `ctx_<stem>`
// as daslang spells it (`ctx__1d` for a leading digit, `ctx_new_` for a C++ keyword), beside another
// record the context spells by its namespace; converted, the record renamed, the four tiers native
def private context_named(t : T?; work_root, stem, ctx : string) {
    let c_path = path_join(work_root, "{stem}.c")
    fwrite(c_path, "#include <stdio.h>\nstruct {ctx} \{ int a; \};\nstruct inner \{ int v; \};\nstruct outer \{ struct inner i; struct {ctx} c; \};\nint main(void) \{ struct outer o = \{\{3\}, \{4\}\}; printf(\"%d %d\\n\", o.i.v, o.c.a); return 0; \}\n")
    let native = native_run(default_clang(), ["-w"], c_path, path_join(work_root, "{stem}_native"), 60.0)
    t |> equal(native.output, "3 4\n", native.output)
    let res <- convert(c_path, path_join(work_root, "{stem}_out"), "linux", "", "")
    t |> equal(res.error, "")
    t |> equal(res.das_text |> contains("struct _c_{ctx} \{"), true, "{stem}: {ctx}")
    for (tier in ["interp", "jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(res.das_path, tier, path_join(work_root, "{stem}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, "{stem} {tier}: {out}")
        t |> equal(join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n"), native.output, "{stem} {tier}")
    }
}

[test]
def test_aot_cxx_context_names(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_aot_cxx_ctx", dir_error)
    t |> equal(dir_error, "")
    t |> run("a record named like the file's AOT context takes `_c_`, the context spelled as daslang spells it") @(t : T?) {
        context_named(t, work_root, "1d", "ctx__1d")
        context_named(t, work_root, "new", "ctx_new_")
    }
    t |> run("under the source layout a record named like its unit's module beside one spelling `_c_<module>` is refused with both names") @(t : T?) {
        let dir = path_join(work_root, "clash")
        mkdir_rec(dir)
        let lexer = path_join(dir, "lexer.c")
        let main_c = path_join(dir, "main.c")
        fwrite(lexer, "struct lexer \{ int a; \};\nstruct _c_lexer \{ int b; \};\nint lex_sum(int n) \{ struct lexer l = \{n\}; struct _c_lexer m = \{2\}; return l.a + m.b; \}\n")
        fwrite(main_c, "int lex_sum(int n);\nint main(void) \{ return lex_sum(1) - 3; \}\n")
        let res <- convert_program([lexer, main_c], path_join(dir, "out"), "linux", "", "", "", "", "main", "source")
        t |> success(res.error |> contains("C record or enum names `lexer` and `_c_lexer` are both `_c_lexer` in das, which reserves `lexer`; not lowered"), res.error)
    }
    rmdir_rec(work_root)
}
