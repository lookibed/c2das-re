options gen2
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../tiers.das
require ../dumper_c.das
require ../cir.das
require ../dumper_a.das
require ../../frontend/diff.das
require ../../frontend/c_defines.das
require ../../frontend/pp_expand.das
require ../../frontend/c_ir.das

//! `converter/dumper_c.das` and `--dumper` (`converter/ARCHITECTURE_DUMPER_C.md`): a scalar unit
//! converted with Dumper C gives the C-IR Dumper A gives, byte for byte past the macro fields and
//! the producer, and converts on to a module; the command line takes a or c only; a sidecar's
//! forced includes refused.

let FIXTURE = "compare/types/fixtures/conversions.c"

[test(description = "a scalar unit through convert with Dumper C: the C-IR of Dumper A, then the das module", timeout = 600)]
def test_convert_with_dumper_c(t : T?) {
    let dir = path_join(test_temp_dir(), "dumper_c")
    let a <- convert(FIXTURE, path_join(dir, "a"), "linux")
    let c <- convert(FIXTURE, path_join(dir, "c"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(a.ok, a.error)
    t |> success(c.ok, c.error)
    t |> equal(cir_diff(c.cir_text, a.cir_text), "")
    t |> success(find(c.cir_text, "\"producer\": \"c2das-dumper-c 0.1\"") >= 0)
}

[test(description = "the command line's --dumper: a or c, any other refused with exit 2", timeout = 300)]
def test_dumper_flag(t : T?) {
    var argv <- daslang_cmd(CONVERTED_MODULES)
    argv |> push_from(["converter/main.das", "--", FIXTURE, "--out", path_join(test_temp_dir(), "flag"), "--dumper", "b"])
    var out : string
    t |> equal(run_and_capture(argv, out, 300.0), 2)
    t |> success(find(out, "--dumper is a or c, not `b`") >= 0, out)
}

[test(description = "a sidecar's forced includes are refused by name: the preprocessor reads none (queued as PR.1g)")]
def test_inputs_refused(t : T?) {
    var tu : CirTu
    var error : string
    dumper_c_tu(FIXTURE, target_lp64_linux(), default_clang(), DumpInputs(defines <- ["X=1"], include_files <- ["cfg.h", "b.h"]), tu, error)
    t |> equal(error, "Dumper C reads no forced include: the sidecar's `include_files` (cfg.h, b.h) has no preprocessor support yet")
}

[test(description = "Dumper C's child needs dasFlex and dasBison: a repository without fetch/dasFlex, or with it and without fetch/dasBison, refused by name, this one's taken")]
def test_frontend_modules_missing(t : T?) {
    let bare = path_join(test_temp_dir(), "bare")
    mkdir_rec(bare)
    t |> equal(frontend_modules_missing(bare), "--dumper c needs dasFlex at {bare}/fetch/dasFlex: scripts/fetch_dasflex.sh fetches it")
    mkdir_rec(path_join(bare, "fetch/dasFlex"))
    t |> equal(frontend_modules_missing(bare), "--dumper c needs dasBison at {bare}/fetch/dasBison: scripts/fetch_dasbison.sh fetches it")
    t |> equal(frontend_modules_missing(getcwd()), "")
}

[test(description = "Dumper C's child loads dasCRuntime, c_runtime, dasFlex and dasBison")]
def test_dumper_c_module_args(t : T?) {
    let root = path_join(test_temp_dir(), "modules")
    t |> equal(join(dumper_c_module_args(root), " "), "-load_module {root}/dasCRuntime -load_module {root}/c_runtime -load_module {root}/fetch/dasFlex -load_module {root}/fetch/dasBison")
}

// the C-IR text Dumper C gives unit `text` written as `<name>` under the test folder with
// `C2DAS_PARSER` set to `parser`, or `error: ` and the error; the variable restored after
def private dumped_c_by(name, text, parser : string) : string {
    let path = path_join(test_temp_dir(), name)
    fwrite(path, text)
    let saved = get_env_variable("C2DAS_PARSER")
    set_env_variable("C2DAS_PARSER", parser)
    var tu : CirTu
    var error : string
    dumper_c_tu(path, target_lp64_linux(), default_clang(), DumpInputs(), tu, error)
    set_env_variable("C2DAS_PARSER", saved)
    let listed = empty(error) ? write_cir(tu) : "error: {error}"
    delete_tu(tu)
    return listed
}

[test(description = "C2DAS_PARSER picks Dumper C's parser: unset, `rd` and `lr` give one C-IR for a unit past the producer, which names the LR grammar under `lr`, and one error for a unit whose builder error in the prefix before a parse error is clang's - the parse error at a declaration's end or at a block's `}`; any other value is refused by name", timeout = 600)]
def test_parser_switch(t : T?) {
    let units = fixed_array(
        ("switch_plain.c", "#include <stddef.h>\ntypedef int T;\nstruct S \{ int a : 3; T b; \};\nstatic int g(int x) \{ return x * 2 + 1; \}\nint main(void) \{\n  struct S s = \{ 1, 2 \};\n  for (int i = 0; i < 3; i++) \{ if (i) s.b += g(i); else continue; \}\n  return s.a + s.b - (int)sizeof(size_t);\n\}\n"),
        ("switch_prefix.c", "int a[-1];\nint b = ;\n"), ("switch_brace.c", "int g(void) \{\n  int a[-1];\n  switch\n\}\n"),
        ("switch_brace_stmt.c", "int g(void) \{\n  int a[-1];\n  int x;\n  x = 1\n\}\n"))
    for (unit in units) {
        let rd = dumped_c_by(unit._0, unit._1, "")
        let lr = dumped_c_by(unit._0, unit._1, "lr")
        t |> equal(dumped_c_by(unit._0, unit._1, "rd"), rd, unit._0)
        if (starts_with(rd, "error: ")) {
            t |> equal(lr, rd, unit._0)
            let place = unit._0 == "switch_prefix.c" ? "1:7" : "2:9"
            t |> success(starts_with(lr, "error: builder: ") && find(lr, "{unit._0}:{place}: 'a' declared as an array with a negative size") >= 0, lr)
        } else {
            t |> equal(cir_diff(lr, rd), "", unit._0)
            t |> success(find(rd, "\"producer\": \"c2das-dumper-c 0.1\"") >= 0, "the RD parser's producer")
            t |> success(find(lr, "\"producer\": \"c2das-dumper-c 0.1 / lr\"") >= 0, "the LR grammar's producer")
        }
    }
    t |> equal(dumped_c_by("switch_plain.c", units[0]._1, "LR"), "error: C2DAS_PARSER is 'LR': it names a parser, 'rd' (the default) or 'lr'")
}

[test(description = "c_parser_named reads C2DAS_PARSER: unset or empty and `rd` name the RD parser, `lr` the LR grammar, any other value the RD parser with an error naming the value")]
def test_parser_named(t : T?) {
    let saved = get_env_variable("C2DAS_PARSER")
    let rows = fixed_array(("", CParserKind.RD, ""), ("rd", CParserKind.RD, ""), ("lr", CParserKind.LR, ""),
        ("LR", CParserKind.RD, "C2DAS_PARSER is 'LR': it names a parser, 'rd' (the default) or 'lr'"),
        ("ll", CParserKind.RD, "C2DAS_PARSER is 'll': it names a parser, 'rd' (the default) or 'lr'"))
    for (row in rows) {
        set_env_variable("C2DAS_PARSER", row._0)
        let named = c_parser_named()
        t |> equal(named.parser, row._1, row._0)
        t |> equal(named.error, row._2, row._0)
    }
    set_env_variable("C2DAS_PARSER", saved)
}

// Dumper C's C-IR of unit `text` written as `<name>` under the test folder: its first function's
// first statement's place and the C-IR text past the producer, or `error: ` and the error
def private dumped_c(name, text : string; msvc : bool = false) : string {
    let path = path_join(test_temp_dir(), name)
    fwrite(path, text)
    var tu : CirTu
    var error : string
    dumper_c_tu(path, msvc ? target_llp64_msvc() : target_lp64_linux(), default_clang(), DumpInputs(), tu, error)
    var listed = "error: {error}"
    if (empty(error)) {
        let last = tu.decls[length(tu.decls) - 1]
        listed = "{last.name}@{last.loc.line}:{last.loc.col} body@{last.body.body[0].loc.line}:{last.body.body[0].loc.col}"
    }
    delete_tu(tu)
    return listed
}

[test(description = "Dumper C reads C source through the frontend's preprocessor, the own headers searched, the predefined macros defined and the dialect's feature table loaded, so a node an expansion made stands at its macro name; every place in the file as read, `#line` aside, an #if evaluated", timeout = 600)]
def test_dumper_c_source(t : T?) {
    t |> equal(dumped_c("raw.c", "#include <stddef.h>\n#define RET(v) return (v)\n#line 50\nint f(void) \{\n  RET(\n__LP64__);\n\}\n"), "f@4:5 body@5:3")
    t |> equal(dumped_c("pp4.c", "#if __LINE__ > 0\n#line 90\n#define RET(v) return (v)\n#endif\nint f(void) \{\n  RET(\n1);\n\}\n"), "f@5:5 body@6:3")
    t |> equal(dumped_c("feature.c", "#if !__has_builtin(__builtin_expect)\n#error no feature table\n#endif\nint f(void) \{\n  return 1;\n\}\n"), "f@4:5 body@5:3")
}

[test(description = "main.das --dumper c on one file runs Dumper C: its C-IR file beside the module and its producer; a unit with no macro converts to the module --dumper a gives", timeout = 600)]
def test_main_dumper_c(t : T?) {
    let dir = path_join(test_temp_dir(), "main_c")
    mkdir_rec(dir)
    let unit = path_join(dir, "plain.c")
    fwrite(unit, "static int g(int x) \{ return x * 2 + 1; \}\nint main(void) \{ return g(1) - 3; \}\n")
    var modules : array<string>
    modules |> reserve(2)
    for (dumper in ["a", "c"]) {
        let out = path_join(dir, dumper)
        var inscope argv <- daslang_cmd(CONVERTED_MODULES)
        argv |> push_from(["converter/main.das", "--", unit, "--out", out, "--target", "linux", "--dumper", dumper])
        var text : string
        let rc = run_and_capture(argv, text, 300.0)
        t |> equal(rc, 0, text)
        modules |> push(fread(path_join(out, "plain.das")))
        let cir = fread(path_join(out, "plain.cir.json"))
        t |> success(find(cir, "\"producer\": \"c2das-dumper-{dumper} 0.1") >= 0, dumper)
        t |> equal(stat(path_join(out, "plain.dumper_c.cir.json")).is_reg, dumper == "c")
    }
    t |> success(!empty(modules[0]))
    t |> equal(modules[1], modules[0])
}

// the byte diff of Dumper C's and Dumper A's C-IR of `c_path` under `inputs`, or the error of either
def private both_dumpers(c_path : string; inputs : DumpInputs) : string {
    var tu : CirTu
    var error : string
    dumper_c_tu(c_path, target_lp64_linux(), default_clang(), inputs, tu, error)
    var d = new Dumper
    dump_tu(*d, c_path, target_lp64_linux(), default_clang(), inputs)
    let listed = !empty(error) ? "C: {error}" : !empty(d.error) ? "A: {d.error}" : cir_diff(write_cir(tu), write_cir(d.tu))
    delete_tu(tu)
    delete_tu(d.tu)
    unsafe {
        delete d
    }
    return listed
}

[test(description = "Dumper C leaves out the declarations of a header outside the program root as Dumper A does, takes them under a wider sidecar root, and refuses a C file outside the root and a main file outside it; a `#line` naming a file is no file outside the root", timeout = 600)]
def test_dumper_c_program_root(t : T?) {
    mkdir_rec(path_join(test_temp_dir(), "root/d"))
    let top = get_full_file_name(path_join(test_temp_dir(), "root"))
    fwrite(path_join(top, "hdr.h"), "int shared_count;\nint twice(int v);\n")
    fwrite(path_join(top, "d/q.c"), "#include \"../hdr.h\"\nint main(void) \{ return shared_count + twice(1); \}\n")
    let q = path_join(top, "d/q.c")
    t |> equal(both_dumpers(q, DumpInputs()), "")
    t |> equal(both_dumpers(q, DumpInputs(program_root = top)), "")
    var tu : CirTu
    var error : string
    dumper_c_tu(q, target_lp64_linux(), default_clang(), DumpInputs(), tu, error)
    t |> equal(length([for (d in tu.decls); d; where d.name == "shared_count"]), 0)
    delete_tu(tu)
    dumper_c_tu(q, target_lp64_linux(), default_clang(), DumpInputs(program_root = top), tu, error)
    t |> equal(length([for (d in tu.decls); d; where d.name == "shared_count"]), 1)
    delete_tu(tu)
    fwrite(path_join(top, "d/renamed.c"), "int foo(void) \{\n#line 1 \"renamed.c\"\n  return 26;\n\}\nint main(void) \{ return foo(); \}\n")
    t |> equal(both_dumpers(path_join(top, "d/renamed.c"), DumpInputs()), "")
    fwrite(path_join(top, "other.c"), "int other(void) \{ return 1; \}\n")
    fwrite(path_join(top, "d/r.c"), "#include \"../other.c\"\nint main(void) \{ return other(); \}\n")
    error = ""
    dumper_c_tu(path_join(top, "d/r.c"), target_lp64_linux(), default_clang(), DumpInputs(), tu, error)
    t |> success(find(error, "other.c is a C file outside the program root {top}/d/: its definitions would stay external") >= 0, error)
    delete_tu(tu)
    mkdir_rec(path_join(top, "elsewhere"))
    error = ""
    dumper_c_tu(q, target_lp64_linux(), default_clang(), DumpInputs(program_root = path_join(top, "elsewhere")), tu, error)
    t |> success(starts_with(error, "the main file {q} is no file of the program"), error)
    delete_tu(tu)
}

// the error dumper_c_tu gives `c_path` under `inputs`, "" for none
def private dumper_c_error(c_path : string; inputs : DumpInputs) : string {
    var tu : CirTu
    var error : string
    dumper_c_tu(c_path, target_lp64_linux(), default_clang(), inputs, tu, error)
    delete_tu(tu)
    return error
}

[test(description = "dumper_c_tu takes a sidecar's include folder that does not exist, as clang does, refuses its forced includes, takes the root `/`, refuses a main file under the own headers' folder, and reads the msvc feature table under msvc", timeout = 600)]
def test_dumper_c_inputs(t : T?) {
    t |> equal(dumper_c_error(FIXTURE, DumpInputs(include_dirs <- ["x"])), "")
    t |> equal(dumper_c_error(FIXTURE, DumpInputs(include_files <- ["x.h"])), "Dumper C reads no forced include: the sidecar's `include_files` (x.h) has no preprocessor support yet")
    t |> equal(dumper_c_error(FIXTURE, DumpInputs(program_root = "/")), "")
    let header = get_full_file_name(path_join(own_include_dir(), "stddef.h"))
    let under = dumper_c_error(header, DumpInputs())
    t |> success(starts_with(under, "the main file {header} is no file of the program") && find(under, "under the own libc headers' folder") >= 0, under)
    t |> equal(dumped_c("msvc_table.c", "#if !__has_attribute(dllexport)\n#error linux table\n#endif\nint f(void) \{\n  return 0;\n\}\n", true), "f@4:5 body@5:3")
}

// the exit code and output of `converter/dumper_c_main.das` run as the pipeline runs it, on `args`
def private dumper_c_main(args : array<string>) : tuple<rc : int; out : string> {
    var argv <- [get_das_root() + "/bin/daslang", "-load_module", "dasCRuntime", "-load_module", "c_runtime", "-load_module", "fetch/dasFlex", "-load_module", "fetch/dasBison", "converter/dumper_c_main.das", "--"]
    argv |> push_from(args)
    var out : string
    let rc = run_and_capture(argv, out, 300.0)
    return (rc = rc, out = out)
}

[test(description = "the Dumper C child: too few arguments print its usage, a refused unit and an unwritable output print why, each with exit 1", timeout = 600)]
def test_dumper_c_main(t : T?) {
    let usage = dumper_c_main(["x.c", "linux"])
    t |> equal(usage.rc, 1)
    t |> success(find(usage.out, "usage: dumper_c_main.das -- <file.c> <linux|msvc> <clang> <out.cir.json> [<program root>]") >= 0, usage.out)
    let refused = dumper_c_main(["compare/types/fixtures/refused.c", "linux", default_clang(), path_join(test_temp_dir(), "refused.cir.json")])
    t |> equal(refused.rc, 1)
    t |> success(find(refused.out, "dumper C: builder: ") >= 0 && find(refused.out, "a wide string literal is not typed yet") >= 0, refused.out)
    let unwritable = dumper_c_main([FIXTURE, "linux", default_clang(), path_join(test_temp_dir(), "no/such/dir/x.cir.json")])
    t |> equal(unwritable.rc, 1)
    t |> success(find(unwritable.out, "dumper C: cannot write ") >= 0, unwritable.out)
}

[test(description = "convert with Dumper C: a sidecar's defines carried to the child, the child's refusal named, the sidecar's program root carried to the child, and a program of two files each through Dumper C", timeout = 900)]
def test_pipeline_dumper_c(t : T?) {
    let dir = path_join(test_temp_dir(), "pipe")
    mkdir_rec(path_join(dir, "d"))
    let defines = path_join(dir, "defines.c2das")
    fwrite(defines, "\{\"defines\": [\"X=1\"]\}\n")
    let uses_x = path_join(dir, "uses_x.c")
    fwrite(uses_x, "int x_value(void) \{ return X; \}\n")
    let with_defines <- convert(uses_x, path_join(dir, "o1"), "linux", "", defines, "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(with_defines.ok, with_defines.error)
    fwrite(path_join(dir, "none.c2das"), "\{\}\n")
    let without <- convert(uses_x, path_join(dir, "o1n"), "linux", "", path_join(dir, "none.c2das"), "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(find(without.error, "dumper C:") >= 0 && find(without.error, "X") >= 0, without.error)
    let refused <- convert("compare/types/fixtures/refused.c", path_join(dir, "o2"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(find(refused.error, "dumper C: builder: ") >= 0 && find(refused.error, "a wide string literal") >= 0, refused.error)
    let top = get_full_file_name(dir)
    fwrite(path_join(dir, "hdr.h"), "int shared_count;\n")
    fwrite(path_join(dir, "d/q.c"), "#include \"../hdr.h\"\nint main(void) \{ return shared_count; \}\n")
    let rooted = path_join(dir, "root.c2das")
    fwrite(rooted, "\{\"program_root\": \"{top}\"\}\n")
    let a <- convert(path_join(dir, "d/q.c"), path_join(dir, "oa"), "linux", "", rooted, "", "", "", "", false, "", "", false, "", "", "a")
    let c <- convert(path_join(dir, "d/q.c"), path_join(dir, "oc"), "linux", "", rooted, "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(!empty(c.cir_text), c.error)
    t |> equal(cir_diff(c.cir_text, a.cir_text), "")
    t |> success(find(c.cir_text, "\"shared_count\"") >= 0)
    fwrite(path_join(dir, "m1.c"), "int twice(int v);\nint main(void) \{ return twice(0); \}\n")
    fwrite(path_join(dir, "m2.c"), "int twice(int v) \{ return 2 * v; \}\n")
    var argv <- daslang_cmd(CONVERTED_MODULES)
    argv |> push_from(["converter/main.das", "--", path_join(dir, "m1.c"), path_join(dir, "m2.c"), "--out", path_join(dir, "om"), "--target", "linux", "--dumper", "c"])
    var out : string
    let rc = run_and_capture(argv, out, 600.0)
    t |> equal(rc, 0, out)
    for (stem in fixed_array("m1", "m2")) {
        t |> success(find(fread(path_join(dir, "om/{stem}.cir.json")), "\"producer\": \"c2das-dumper-c 0.1") >= 0, stem)
        t |> success(stat(path_join(dir, "om/{stem}.dumper_c.cir.json")).is_reg, stem)
    }
}

// C fixture `name` under converter/tests/fixtures through Dumper C and interp: its exit code and
// output against the native build's
def private matches_native(t : T?; name : string) {
    matches_native(t, name, array<string>())
}

//! the same, the native build given `flags` beside the defaults: `-mlong-double-64` for a fixture whose values
//! the C-IR's double `long double` decides (docs/c-ir-spec.md:65)
def private matches_native(t : T?; name : string; flags : array<string>) {
    let dir = path_join(test_temp_dir(), name)
    mkdir_rec(dir)
    let fixture = "converter/tests/fixtures/{name}.c"
    let bin = path_join(dir, "native")
    var want, have : string
    var cc <- [default_clang(), "-w", "-funsigned-char"]
    cc |> push_from(flags, ["-o", bin, fixture])
    let built = run_and_capture(cc, want, 120.0)
    t |> equal(built, 0, want)
    let want_rc = run_and_capture([bin], want, 120.0)
    var argv <- daslang_cmd(CONVERTED_MODULES)
    argv |> push_from(["converter/main.das", "--", fixture, "--out", path_join(dir, "c"), "--target", "linux", "--dumper", "c", "--run", "interp"])
    let have_rc = run_and_capture(argv, have, 600.0)
    t |> equal(have_rc, want_rc, have)
    t |> equal(join([for (ln in split(have, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n"), want)
}

[test(description = "the value of a C library function redeclared with another integer result through Dumper C - an initializer, an assignment, an argument, `&`, a comparison, two values of one function and of two, beside a direct call - is Dumper A's static wrapper, and a `short` result's conversion is its own cast under the promotion after it: the C-IR Dumper A's byte for byte, the das as the native build", timeout = 600)]
def test_dumper_c_library_values(t : T?) {
    t |> equal(both_dumpers("converter/tests/fixtures/library_values.c", DumpInputs()), "")
    t |> equal(both_dumpers("converter/tests/fixtures/p7_libc_redeclared.c", DumpInputs()), "")
    matches_native(t, "library_values")
}

[test(description = "`__PRETTY_FUNCTION__` through Dumper C prints every basic type as clang does - a `void` result, `void *`, `const void *`, `void **` and `volatile void *` results and parameters, `long double`, `_Bool`, the three chars, `long long`, unsigned ones, `float`, enum and struct results - and its `sizeof` is clang's: the C-IR Dumper A's byte for byte, the output the native build's", timeout = 600)]
def test_dumper_c_pretty_function_types(t : T?) {
    t |> equal(both_dumpers("converter/tests/fixtures/pretty_function_types.c", DumpInputs()), "")
    matches_native(t, "pretty_function_types")
}

[test(description = "`__PRETTY_FUNCTION__` through Dumper C prints typedef names as clang does - a typedef of a qualified type, a qualifier written again over it, a typedef of an array as an adjusted parameter, under a pointer and a qualifier, of two dimensions and through a second typedef, a typedef of a function type adjusted, `restrict` over a typedef - the C-IR Dumper A's byte for byte, the output the native build's (clang 22.1.8: s14 fixture, probes y2, y7)", timeout = 600)]
def test_dumper_c_pretty_function_typedefs(t : T?) {
    t |> equal(both_dumpers("converter/tests/fixtures/pretty_function_typedefs.c", DumpInputs()), "")
    matches_native(t, "pretty_function_typedefs")
}

[test(description = "the C99 stdio calls the crt module binds beside fputs and fputc - `puts`, `putchar`, `putc`, `getchar`, `perror`, `rewind`, `setbuf`, `fgetpos`, `fsetpos` over the own `fpos_t`, c_runtime's `scanf` and `vscanf` and `scanf`'s value, the same functions declared with a `signed char` result, and errno zero at `main`'s start - through Dumper C: the C-IR Dumper A's byte for byte, the output the native build's (fix queue 193)", timeout = 1800)]
def test_dumper_c_stdio_c99(t : T?) {
    for (name in fixed_array("p9_stdio_c99", "p9_errno_start", "p9_stdio_redecl", "p9_fpos", "p9_redecl_va", "p9_va_values", "p9_b1_fprintf_redecl", "p9_b1_fscanf_value", "p9_b1_redecl_direct_all", "p9_b1_fprintf_direct")) {
        t |> equal(both_dumpers("converter/tests/fixtures/{name}.c", DumpInputs()), "", name)
        matches_native(t, name)
    }
}

[test(description = "a C library function clang declares no builtin of (`atoi`) redeclared without a prototype with another integer result - `short`, `char`, `unsigned char`, `unsigned short`, `long long` - beside `strlen` and `abs`, which clang does declare, given the same narrower and wider results: the call's value converted from the library's result as the native build reads it, in an initializer, an assignment, an argument, a return, an expression, a comparison and an ignored call; the C-IR Dumper A's byte for byte, the output the native build's (clang 22.1.8 native: s13 probes l09, n1-n4, n6)", timeout = 1800)]
def test_dumper_c_library_results(t : T?) {
    for (name in fixed_array("library_results_short", "library_results_char", "library_results_uchar", "library_results_ushort", "library_results_wide")) {
        t |> equal(both_dumpers("converter/tests/fixtures/{name}.c", DumpInputs()), "", name)
        matches_native(t, name)
    }
}

[test(description = "a `_Bool` or a pointer result given to `atoi`, whose library result is `int`, is refused by the emitter after either dumper, as Dumper A refuses it for a library function clang declares itself (C99 6.2.7)", timeout = 600)]
def test_library_result_refused(t : T?) {
    for (row in fixed_array(("bool", "_Bool"), ("ptr", "char *"))) {
        let path = path_join(test_temp_dir(), "atoi_{row._0}.c")
        fwrite(path, "{row._1} atoi();\nint main(void) \{ return atoi(\"3\") != 0; \}\n")
        for (dumper in fixed_array("a", "c")) {
            // spec: docs/implementation_order.md:4116 - another redeclared difference of a libc function fails closed, as Dumper A's for strlen (probe n5)
            let res <- convert(path, path_join(test_temp_dir(), "atoi-{row._0}-{dumper}"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
            t |> success(!res.ok && find(res.error, "`atoi` declared with another result than the C library's `int`, other than one integer for another, is not lowered (C99 6.2.7)") >= 0, "{row._0} {dumper}: {res.error}")
        }
    }
}

[test(description = "`fprintf` and `fscanf` redeclared with a `double` result: over <stdio.h> clang 22.1.8 refuses it (`2:8: error: conflicting types for 'fprintf'`), Dumper A with libclang's own line and Dumper C with its builder's; without the header clang accepts it (only -Wbuiltin-requires-header, silent under -w) and the emitter refuses the call after either dumper, BY-DESIGN: an int result read through a double declaration is undefined (C99 6.2.7)", timeout = 600)]
def test_stdio_family_non_integer_result(t : T?) {
    for (fn in fixed_array("fprintf", "fscanf")) {
        let header = path_join(test_temp_dir(), "{fn}_double_header.c")
        fwrite(header, "#include <stdio.h>\ndouble {fn}(FILE *, const char *, ...);\nint main(void) \{ return {fn}(stdout, \"x\") > 0.0; \}\n")
        let plain = path_join(test_temp_dir(), "{fn}_double_plain.c")
        fwrite(plain, "struct _IO_FILE;\nextern struct _IO_FILE *stdout;\ndouble {fn}(struct _IO_FILE *, const char *, ...);\nint main(void) \{ return {fn}(stdout, \"x\") > 0.0; \}\n")
        for (dumper in fixed_array("a", "c")) {
            // clang refuses: clang 22.1.8, the dumpers' flags: `2:8: error: conflicting types for '<fn>'`
            let refused <- convert(header, path_join(test_temp_dir(), "{fn}-header-{dumper}"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
            let said = dumper == "a" ? "2:8: error: conflicting types for '{fn}'" : "2:8: a redeclaration of '{fn}' whose type differs from the earlier one's is not typed yet"
            t |> success(!refused.ok && find(refused.error, said) >= 0, "header {fn} {dumper}: {refused.error}")
            // spec: converter/ARCHITECTURE_EMITTER_TEXT.md:227 - the emitter's own refusal, BY-DESIGN (C99 6.2.7)
            let ours <- convert(plain, path_join(test_temp_dir(), "{fn}-plain-{dumper}"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
            t |> success(!ours.ok && find(ours.error, "4:18: `{fn}` declared with another result than the C library's `int`, other than one integer for another, is not lowered (C99 6.2.7)") >= 0, "plain {fn} {dumper}: {ours.error}")
        }
    }
}

[test(description = "every integer type's minimum through Dumper C - a wide character constant, `-2147483647 - 1`, a cast of `0x80000000`, LLONG_MIN, an enumerator, a static initializer, a case label, a wide character case label - converts to das that compiles and prints what the native build prints", timeout = 600)]
def test_dumper_c_int_minimums(t : T?) {
    matches_native(t, "int_minimums")
}

[test(description = "wide, u and U character constants through Dumper C - top bit set, negative, past 0xFFFF - as case labels, enumerators, an array size, static initializers, bit-field widths and operands of -, casts, ?: and <, and case labels a narrowing cast, an int overflow or unsigned 64-bit arithmetic decides, print what the native build prints", timeout = 600)]
def test_dumper_c_wide_char_constants(t : T?) {
    matches_native(t, "wide_char_constants")
}

[test(description = "GNU case ranges through Dumper C - an enumerator and a wide character end, an empty range, ends a char switch converts, an unsigned 64-bit range - give Dumper A's C-IR and print what the native build prints", timeout = 600)]
def test_dumper_c_case_ranges(t : T?) {
    t |> equal(both_dumpers("converter/tests/fixtures/case_ranges.c", DumpInputs()), "")
    matches_native(t, "case_ranges")
}

[test(description = "a definition's parameter array sizes are evaluated at its entry, once per call, in parameter order, the outer bound only: calls, ++, assignments, comma and ?: in them, `static` and qualifiers in the brackets, a `[*]` or other prototype before, K&R definitions in identifier-list order, a function returning a function pointer, an earlier parameter in a later size, a global a later parameter shadows; a prototype's sizes and a function pointer parameter's own never - through Dumper C print what the native build prints (clang 22.1.8 native: r126 probes m01-m18, p03-p25)", timeout = 600)]
def test_dumper_c_param_size_effects(t : T?) {
    matches_native(t, "param_size_effects")
}

[test(description = "an object-like macro defined inside a function body under the name of a parameter, a local, a global, an enumerator or a function, and the name used again after an `#undef`, through Dumper C prints what the native build prints", timeout = 600)]
def test_dumper_c_macro_name_clash(t : T?) {
    matches_native(t, "macro_name_clash")
}

[test(description = "a double or float converted into an enum with an unsigned underlying type through Dumper C keeps the value C's conversion to that type gives, at every conversion site", timeout = 600)]
def test_dumper_c_enum_float_unsigned(t : T?) {
    matches_native(t, "enum_float_unsigned")
}

// the error Dumper C gives unit `text`, written as `<name>` under the test folder, when Dumper A
// refuses it too, else what each gives
def private both_refuse(name, text : string) : string {
    let path = path_join(test_temp_dir(), name)
    fwrite(path, text)
    var d = new Dumper
    dump_tu(*d, path, target_lp64_linux(), default_clang(), DumpInputs())
    let refused_a = !empty(d.error)
    delete_tu(d.tu)
    unsafe {
        delete d
    }
    let c_error = dumper_c_error(path, DumpInputs())
    return refused_a ? replace(replace(c_error, "parser: {path}:", ""), "builder: {path}:", "") : "A converts; C: {c_error}"
}

[test(description = "pragmas clang ignores or applies to nothing Dumper A writes - an unknown one, one inside a pack's operands or a nested FENV_ROUND's, `GCC system_header` in the main file, `GCC visibility`, `GCC optimize`, `omp` without -fopenmp, `region`, `mark`, `weak` - pass through Dumper C, which prints what the native build prints", timeout = 600)]
def test_dumper_c_pragmas_passed(t : T?) {
    matches_native(t, "pragma_passed")
}

[test(description = "#pragma align= through Dumper C: applied as clang applies it - a natural layout's unit prints what the native build prints, a packed one gives Dumper A's C-IR (its record then marshal-only, as a pack(1) one), mac68k clang's error at its place (clang 22.1.8: probes d2/layout.c, align_eq.c, a5.c)", timeout = 600)]
def test_dumper_c_pragma_align(t : T?) {
    matches_native(t, "pragma_align")
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_align_packed.c", DumpInputs()), "")
    // clang refuses: clang 22.1.8 -fsyntax-only gives the error at the same line and column
    t |> equal(both_refuse("mac68k.c", "#pragma align=mac68k\nstruct S \{ char a; int b; \};\n"), "1:9: mac68k alignment pragma is not supported on this target")
}

[test(description = "#pragma ms_struct and #pragma options align= through Dumper C, applied as clang applies them: ms_struct bit-field layouts (mixed unit sizes, zero-width, unnamed, nested, a union, under pack, a macro's `on`, a forward declaration, in a function), `options align=` on the pack stack, the malformed forms clang warns about and ignores (`ms_struct=on`, a spliced name) print what the native build prints and give Dumper A's C-IR; a packed record by `options align=packed` is Dumper A's marshal-only refusal; a ms_struct pragma among a record's members, in specifiers, a parameter list or an expression is clang's error at its place (clang 22.1.8: probes d1/pragma_ms_struct.c, ms_eq.c, ms_splice.c, ms2.c, ms9.c, ms13.c, ms14.c)", timeout = 600)]
def test_dumper_c_pragma_ms_struct(t : T?) {
    matches_native(t, "pragma_ms_struct")
    matches_native(t, "pragma_ms_struct_malformed")
    matches_native(t, "pragma_ms_struct_splice")
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_ms_struct.c", DumpInputs()), "")
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_options_packed.c", DumpInputs()), "")
    // clang refuses each: clang 22.1.8 -fsyntax-only gives the error at the same line and column
    t |> equal(both_refuse("ms_member.c", "struct S \{ char a : 4;\n#pragma ms_struct on\n int b : 4; char c; \};\n"), "2:9: this pragma cannot appear in struct declaration")
    t |> equal(both_refuse("ms_expr.c", "int f(int a) \{ return a +\n#pragma ms_struct on\n 1; \}\n"), "2:9: expected expression")
    t |> equal(both_refuse("ms_param.c", "int f(\n#pragma ms_struct on\n int a);\n"), "2:9: expected parameter declarator")
    t |> equal(both_refuse("ms_spec.c", "static\n#pragma ms_struct on\n int x;\n"), "2:9: expected identifier or '('")
    t |> equal(both_refuse("options_member.c", "struct S \{ char a;\n#pragma options align=mac68k\n int b; \};\n"), "2:9: mac68k alignment pragma is not supported on this target")
}

[test(description = "aligned under #pragma ms_struct on through Dumper C - an aligned typedef as a member's type, raising or lowering its alignment, through a typedef and an array, `aligned` on a member, on a bit-field and on the record, with `#pragma pack`, `packed` and zero-width bit-fields: a member of an integer or floating type is aligned to at least its type's size, as clang lays ms_struct records out; print what the native build prints and give Dumper A's C-IR, bit offsets included (clang 22.1.8: probes zz/ms/msa.c, msc.c)", timeout = 600)]
def test_dumper_c_pragma_ms_struct_aligned(t : T?) {
    matches_native(t, "pragma_ms_struct_aligned")
    // Dumper A lays `struct M3 { char a; long double b; }` out as the -mlong-double-64 build does (16
    // bytes), Dumper C as the 80-bit one (32); TEMPORARY: fix queue row 83, then ""
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_ms_struct_aligned.c", DumpInputs()), "line 184: ours \"size\": 32, | theirs \"size\": 16,")
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_ms_struct_aligned_layout.c", DumpInputs()), "")
}

[test(description = "#pragma clang section through Dumper C: every kind, a concatenated name, an empty one, inside a function and a record body, alone, print what the native build prints and give Dumper A's C-IR; a malformed pair and a section type conflict are clang's errors at clang's token (clang 22.1.8: probes d1/pragma_clang_section.c, cs1.c, cs2.c, cs3.c)", timeout = 600)]
def test_dumper_c_pragma_clang_section(t : T?) {
    matches_native(t, "pragma_clang_section")
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_clang_section.c", DumpInputs()), "")
    // clang refuses each: clang 22.1.8 -fsyntax-only gives the error at the same line and column
    t |> equal(both_refuse("cs_kind.c", "#pragma clang section data=\".x\",\nint g;\n"), "1:32: expected one of [bss|data|rodata|text|relro] section kind in '#pragma clang section'")
    t |> equal(both_refuse("cs_equal.c", "#pragma clang section data=\".x\" bss\nint g;\n"), "1:36: expected '=' following '#pragma clang section bss'")
    t |> equal(both_refuse("cs_macro.c", "#define D \".d\"\n#pragma clang section data=D\nint g;\n"), "2:28: expected string literal in pragma clang section")
    t |> equal(both_refuse("cs_wide.c", "#pragma clang section data=L\".w\"\nint g;\n"), "1:28: expected string literal in pragma clang section")
    t |> equal(both_refuse("cs_conflict.c", "#pragma clang section data=\".s\" bss=\".s\"\nint g = 1;\n"), "1:33: this causes a section type conflict with a prior #pragma section")
    // clang refuses each: its first kind and every `=` read macro-expanded, a name and the kind after it unexpanded (clang 22.1.8 -fsyntax-only: probes zz/s06.c, s07.c, s11.c, s12.c, s14.c)
    t |> equal(both_refuse("cs_kind_after.c", "#define K data\n#pragma clang section bss=\".b\" K=\".k\"\nint g;\n"), "2:32: expected one of [bss|data|rodata|text|relro] section kind in '#pragma clang section'")
    t |> equal(both_refuse("cs_kind_bad.c", "#define B foo\n#pragma clang section B=\".k\"\nint g;\n"), "2:23: expected one of [bss|data|rodata|text|relro] section kind in '#pragma clang section'")
    t |> equal(both_refuse("cs_name_after.c", "#define S \".k\"\n#pragma clang section data=\".a\" S\nint g;\n"), "2:33: expected one of [bss|data|rodata|text|relro] section kind in '#pragma clang section'")
    t |> equal(both_refuse("cs_kind_conflict.c", "#define K data\n#pragma clang section bss=\".c\"\n#pragma clang section K=\".c\"\nint g;\n"), "3:23: this causes a section type conflict with a prior #pragma section")
    t |> equal(both_refuse("cs_equal_macro.c", "#define EQ =\n#define S \".k\"\n#pragma clang section data EQ S\nint g;\n"), "3:31: expected string literal in pragma clang section")
}

//! Dumper A's C-IR beside Dumper C's for a unit written to the test folder, "" when they agree
def private both_convert(name, text : string) : string {
    let path = path_join(test_temp_dir(), name)
    fwrite(path, text)
    return both_dumpers(path, DumpInputs())
}

[test(description = "`#pragma clang assume_nonnull`, `#pragma clang __debug` and `#pragma clang module` through Dumper C: the forms clang passes, warns about or ignores convert as Dumper A converts them; clang's errors - a word other than begin or end, a nested begin, an end outside a region, a region unended at its file's end or around an `#include`, a module command without a module map - at clang's place; the debug commands that crash, hang or stop clang or write to its streams, `captured` and `module build` are refused as Dumper A refuses them (clang 22.1.8: probes zz/cl d01-d34, m01-m19, n01-n17)", timeout = 600)]
def test_dumper_c_pragma_nonnull_debug_module(t : T?) {
    let tail = "int g = 1;\nint main(void) \{ return g - 1; \}\n"
    for (row in fixed_array(("n_pair.c", "#pragma clang assume_nonnull begin\nint *p0;\n#pragma clang assume_nonnull end\n"),
                            ("n_extra.c", "#pragma clang assume_nonnull begin x\n#pragma clang assume_nonnull end\n"),
                            ("n_pragma.c", "_Pragma(\"clang assume_nonnull begin\") _Pragma(\"clang assume_nonnull end\")\n"),
                            ("n_fn.c", "void f(void) \{\n#pragma clang assume_nonnull begin\n\}\n#pragma clang assume_nonnull end\n"),
                            ("d_bogus.c", "#pragma clang __debug bogus x\n"), ("d_none.c", "#pragma clang __debug\n"),
                            ("d_num.c", "#pragma clang __debug 1\n"), ("d_map.c", "#pragma clang __debug module_map M x\n"),
                            ("d_lookup.c", "#pragma clang __debug module_lookup M\n"), ("d_dump.c", "#pragma clang __debug dump\n"),
                            ("d_macro.c", "#pragma clang __debug macro\n"), ("d_assert.c", "#pragma clang __debug assert x\n"),
                            ("d_unreach.c", "#pragma clang __debug llvm_unreachable\n"),
                            ("d_cmd_macro.c", "#define CMD dump\n#pragma clang __debug CMD\n"),
                            ("m_none.c", "#pragma clang module\n"), ("m_bogus.c", "#pragma clang module bogus\n"),
                            ("m_endbuild.c", "#pragma clang module endbuild\n"))) {
        t |> equal(both_convert(row._0, row._1 + tail), "", row._0)
    }
    // clang refuses each: clang 22.1.8 -fsyntax-only gives the error at the same line and column
    t |> equal(both_refuse("n_end.c", "#pragma clang assume_nonnull end\n" + tail), "1:15: not currently inside '#pragma clang assume_nonnull'")
    t |> equal(both_refuse("n_nest.c", "#pragma clang assume_nonnull begin\n#pragma clang assume_nonnull begin\n" + tail), "2:15: already inside '#pragma clang assume_nonnull'")
    t |> equal(both_refuse("n_open.c", "#pragma clang assume_nonnull begin\n" + tail), "1:15: '#pragma clang assume_nonnull' was not ended within this file")
    t |> equal(both_refuse("n_bare.c", "#pragma clang assume_nonnull\n" + tail), "1:29: expected 'begin' or 'end'")
    t |> equal(both_refuse("n_macro.c", "#define B begin\n#pragma clang assume_nonnull B\n" + tail), "2:30: expected 'begin' or 'end'")
    t |> equal(both_refuse("n_incl.c", "#pragma clang assume_nonnull begin\n#include \"absent.h\"\n" + tail), "2:1: cannot #include files inside '#pragma clang assume_nonnull'")
    t |> equal(both_refuse("m_begin.c", "#pragma clang module begin M\n" + tail), "1:28: must specify '-fmodule-name='M'' to enter this module")
    t |> equal(both_refuse("m_sub.c", "#pragma clang module begin M.N\n" + tail), "1:28: must specify '-fmodule-name='M'' to enter submodule of this module")
    t |> equal(both_refuse("m_end.c", "#pragma clang module end x\n" + tail), "1:22: no matching '#pragma clang module begin' for this '#pragma clang module end'")
    t |> equal(both_refuse("m_import.c", "#define MOD M\n#pragma clang module import MOD\n" + tail), "2:29: module 'MOD' not found")
    t |> equal(both_refuse("m_load.c", "#pragma clang module load\n" + tail), "1:26: expected module name")
    t |> equal(both_refuse("d_map_none.c", "#pragma clang __debug module_map\n" + tail), "1:33: expected module name")
    // clang refuses each, or Dumper A refuses what clang prints or does: probes zz/cl d01 d03 d06 d08 d20 d23 m17
    t |> equal(both_refuse("d_dump_g.c", "#pragma clang __debug dump g\n" + tail), "1:2: the pragma '#pragma clang __debug dump g' is not parsed")
    t |> equal(both_refuse("d_diag.c", "#pragma clang __debug diag_mapping\n" + tail), "1:2: the pragma '#pragma clang __debug diag_mapping' is not parsed")
    t |> equal(both_refuse("d_sloc.c", "#pragma clang __debug sloc_usage\n" + tail), "1:2: the pragma '#pragma clang __debug sloc_usage' is not parsed")
    t |> equal(both_refuse("d_capt.c", "int g;\nint f(void) \{\n#pragma clang __debug captured\n \{ g = 2; \}\n return g; \}\n"), "3:2: the pragma '#pragma clang __debug captured' is not parsed")
    t |> equal(both_refuse("m_build.c", "#pragma clang module build M\nmodule M \{ \}\n#pragma clang module endbuild\n" + tail), "1:2: the pragma '#pragma clang module build M' is not parsed")
    // clang crashes, hangs or stops on each, and Dumper A refuses: probes zz/cl d11 d12 d13 d16
    for (command in fixed_array("crash", "parser_crash", "llvm_fatal_error", "overflow_stack")) {
        let path = path_join(test_temp_dir(), "d_{command}.c")
        fwrite(path, "#pragma clang __debug {command}\n" + tail)
        t |> equal(replace(dumper_c_error(path, DumpInputs()), "parser: {path}:", ""), "1:2: the pragma '#pragma clang __debug {command}' is not parsed")
    }
}

[test(description = "loop hints through Dumper C - `clang loop` options, `unroll` with and without a count (a macro's too), `GCC unroll`, `nounroll`, `unroll_and_jam`, `nounroll_and_jam`, `_Pragma`, after a label and an `if`, malformed forms clang ignores - print what the native build prints and give Dumper A's C-IR; a hint before no loop and a duplicate option are clang's error at clang's place (clang 22.1.8: probes d1/pragma_loop_hints.c, lh2.c, lh/c01.c)", timeout = 600)]
def test_dumper_c_pragma_loop_hints(t : T?) {
    matches_native(t, "pragma_loop_hints")
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_loop_hints.c", DumpInputs()), "")
    // clang refuses each: clang 22.1.8 -fsyntax-only gives the error at the same line and column
    t |> equal(both_refuse("lh_noloop.c", "int f(void) \{ int s = 0;\n#pragma clang loop unroll(enable)\n s++; return s; \}\n"), "3:2: expected a for, while, or do-while loop to follow '#pragma clang loop'")
    t |> equal(both_refuse("lh_dup.c", "int f(void) \{ int s = 0;\n#pragma unroll 4\n#pragma unroll 8\n for (;;) break; return s; \}\n"), "3:9: duplicate directives '#pragma unroll(4)' and '#pragma unroll(8)'")
}

[test(description = "loop-hint counts spelled as hex, octal, binary and suffixed integer literals and `vectorize_width(X, scalable|fixed)` through Dumper C print what the native build prints and give Dumper A's C-IR; a literal clang's lexer rejects, one of no integer type, a negative, zero or too large one and a malformed second operand are clang's errors at clang's place (clang 22.1.8: probes d1b/c20-c62)", timeout = 600)]
def test_dumper_c_pragma_loop_counts(t : T?) {
    matches_native(t, "pragma_loop_counts")
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_loop_counts.c", DumpInputs()), "")
    // clang refuses each: clang 22.1.8 -fsyntax-only gives the error at the same line and column
    t |> equal(both_refuse("lc_octal.c", "int f(void) \{ int s = 0;\n#pragma unroll 08\n for (;;) break; return s; \}\n"), "2:17: invalid digit '8' in octal constant")
    t |> equal(both_refuse("lc_size.c", "int f(void) \{ int s = 0;\n#pragma unroll 4z\n for (;;) break; return s; \}\n"), "2:16: 'size_t' suffix for literals is a C++23 feature")
    t |> equal(both_refuse("lc_float.c", "int f(void) \{ int s = 0;\n#pragma unroll (4.0)\n for (;;) break; return s; \}\n"), "2:17: invalid argument of type 'double'; expected an integer type")
    t |> equal(both_refuse("lc_imag.c", "int f(void) \{ int s = 0;\n#pragma unroll 4i\n for (;;) break; return s; \}\n"), "2:16: invalid argument of type '_Complex int'; expected an integer type")
    t |> equal(both_refuse("lc_neg.c", "int f(void) \{ int s = 0;\n#pragma unroll -0x4\n for (;;) break; return s; \}\n"), "2:16: invalid value '-4'; must be positive")
    t |> equal(both_refuse("lc_zero.c", "int f(void) \{ int s = 0;\n#pragma clang loop unroll_count(0x0)\n for (;;) break; return s; \}\n"), "2:33: invalid value '0'; must be positive")
    t |> equal(both_refuse("lc_big.c", "int f(void) \{ int s = 0;\n#pragma unroll 18446744073709551615u\n for (;;) break; return s; \}\n"), "2:16: value '18446744073709551615' is too large")
    t |> equal(both_refuse("lc_huge.c", "int f(void) \{ int s = 0;\n#pragma unroll 0xffffffffffffffffff\n for (;;) break; return s; \}\n"), "2:16: integer literal is too large to be represented in any integer type")
    t |> equal(both_refuse("lc_vw.c", "int f(void) \{ int s = 0;\n#pragma clang loop vectorize_width(4, foo)\n for (;;) break; return s; \}\n"),
               "2:39: vectorize_width loop hint malformed; use vectorize_width(X, fixed) or vectorize_width(X, scalable) where X is an integer, or vectorize_width('fixed' or 'scalable')")
    t |> equal(both_refuse("lc_vw_dup.c", "int f(void) \{ int s = 0;\n#pragma clang loop vectorize_width(4, scalable)\n#pragma clang loop vectorize_width(8)\n for (;;) break; return s; \}\n"),
               "3:15: duplicate directives 'vectorize_width(4, scalable)' and 'vectorize_width(8)'")
}

[test(description = "loop-hint counts written as constant expressions through Dumper C - parenthesized and bare arithmetic, enum constants, macros, sizeof, a character constant, a conditional, for every hint that takes a count - print what the native build prints and give Dumper A's C-IR; clang's errors for a count of a wrong type, no integer constant expression, out of range, missing, malformed, and the option check over counts' values, each at clang's place; clang's integer-constant-expression check - operands left unevaluated, a floating constant cast at once, shift counts past the width or below 0, `__builtin_expect` - and the place its evaluator stops at (clang 22.1.8: probes d1c/e01-e60, d1d/u01-u62, sh2)", timeout = 600)]
def test_dumper_c_pragma_loop_exprs(t : T?) {
    matches_native(t, "pragma_loop_exprs")
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_loop_exprs.c", DumpInputs()), "")
    let head = "enum \{ E4 = 4, EZ = 0 \};\nint f(int n) \{ int s = 0;\n"
    let tail = "\n for (int i = 0; i < n; i++) s += i;\n return s; \}\n"
    // clang refuses each: clang 22.1.8 -fsyntax-only gives the error at the same line and column (probes d1c/e06-e60)
    let rows <- [
        ("#pragma unroll ((char)260)", "3:17: invalid argument of type 'char'; expected an integer type"),
        ("#pragma unroll ((_Bool)1)", "3:17: invalid argument of type '_Bool'; expected an integer type"),
        ("#pragma unroll (1.0 * 2)", "3:21: invalid argument of type 'double'; expected an integer type"),
        ("#pragma unroll (1 + (int*)0)", "3:19: invalid argument of type 'int *'; expected an integer type"),
        ("#pragma unroll (1 + n)", "3:21: expression is not an integer constant expression"),
        ("#pragma unroll ((void*)0 == 0)", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll (1 / 0)", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll (1 ? 2 : n)", "3:17: expression is not an integer constant expression"),
        ("#pragma clang loop vectorize_width(n, fixed)", "3:36: expression is not an integer constant expression"),
        ("#pragma unroll (2 * 0 - 1)", "3:23: invalid value '-1'; must be positive"),
        ("#pragma unroll (-E4)", "3:17: invalid value '-4'; must be positive"),
        ("#pragma clang loop unroll_count(E4 - 4)", "3:36: invalid value '0'; must be positive"),
        ("#pragma unroll (0x7fffffff + 1u)", "3:28: value '2147483648' is too large"),
        ("#pragma unroll (-1 + 0u)", "3:20: value '4294967295' is too large"),
        ("#pragma unroll (E4", "3:19: expected ')'"),
        ("#pragma clang loop unroll_count((4)", "3:36: expected ')'"),
        ("#pragma clang loop unroll_count()", "3:34: missing argument; expected an integer value"),
        ("#pragma unroll ()", "3:18: missing argument; expected an integer value"),
        ("#pragma clang loop unroll_count() interleave(enable)", "3:35: missing argument; expected an integer value"),
        ("#pragma clang loop unroll()", "3:28: missing argument; expected 'enable', 'full' or 'disable'"),
        ("#pragma clang loop unroll_count(+)", "3:35: expected expression"),
        ("#pragma unroll (E4 +)", "3:22: expected expression"),
        ("#pragma clang loop vectorize_width(E4 +, fixed)", "3:40: expected expression"),
        ("#pragma clang loop unroll_count(E4)\n#pragma clang loop unroll_count(2*2)", "4:15: duplicate directives 'unroll_count(E4)' and 'unroll_count(2 * 2)'"),
        ("#pragma unroll (2 * 2)\n#pragma clang loop unroll(disable)", "4:15: incompatible directives 'unroll(disable)' and '#pragma unroll(2 * 2)'"),
        ("#pragma unroll (1 * 1)\n#pragma clang loop unroll_count(4)", "4:15: incompatible directives '#pragma unroll' and 'unroll_count(4)'"),
        // clang refuses each: clang's CheckICE and its evaluator's stop (probes d1d/u05-u58)
        ("#pragma unroll (1 || n)", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll ((int)(4.0 + 1.0))", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll ((int)1e10)", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll ((-2147483647 - 1) / -1)", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll (1 || (n, 1))", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll (0 || (n, 1))", "3:23: expression is not an integer constant expression"),
        ("#pragma unroll (1 << 40)", "3:19: invalid value '-2147483648'; must be positive"),
        ("#pragma unroll (0 && f(1))", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll ((1 / 0) + n)", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll (2 + (s = 1))", "3:24: expression is not an integer constant expression"),
        ("#pragma unroll ((int)(1.5 * n))", "3:29: expression is not an integer constant expression"),
        ("#pragma unroll (n || 1)", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll (-8 >> -1)", "3:20: invalid value '-16'; must be positive"),
        ("#pragma unroll (1u << 33)", "3:20: value '2147483648' is too large")
    ]
    for (row, k in rows, range(100)) {
        t |> equal(both_refuse("le{k}.c", head + row._0 + tail), row._1)
    }
    // clang accepts each with its warning, the hint kept (probes d1c/e28-e30, e51, e52, e57, e58)
    for (form, k in fixed_array("#pragma clang loop unroll_count(4, 2)", "#pragma clang loop unroll_count(4 4)", "#pragma unroll (int)4",
                                "#pragma clang loop vectorize(enable x)", "#pragma clang loop vectorize_width(4, fixed x)", "#pragma unroll (2) * 2",
                                "#pragma clang loop vectorize_width(fixed x)"), range(100)) {
        let path = path_join(test_temp_dir(), "lw{k}.c")
        fwrite(path, head + form + tail + "int main(void) \{ return f(10) - 45; \}\n")
        t |> equal(both_dumpers(path, DumpInputs()), "")
    }
    // clang accepts each: an operand left unevaluated, a floating constant cast at once, a shift count past
    // the width or below 0, `__builtin_expect` whose second argument clang's evaluator never reads, a variable-length
    // array's alignment (probes d1d/u01-u56, ctl2/h14-h66)
    for (form, k in fixed_array("#pragma unroll (1 ? 2 : 1 / 0)", "#pragma unroll (0 ? 1 / 0 : 2)", "#pragma unroll (1 || 1 / 0)",
                                "#pragma unroll (0 && 1 / 0)", "#pragma unroll (1 ? 2 : 2147483647 + 1)", "#pragma unroll ((int)4.0)",
                                "#pragma unroll ((int)4.5)", "#pragma unroll (1 ? 2 : 1 % 0)", "#pragma unroll (1 ? 2 : (-2147483647 - 1) / -1)",
                                "#pragma unroll (1 ? 2 : 1 << 40)", "#pragma unroll ((1 || 1 / 0) + 1)", "#pragma clang loop unroll_count(1 ? 2 : 1 / 0)",
                                "#pragma clang loop vectorize_width(1 ? 4 : 1 / 0, fixed)", "#pragma GCC unroll 1 ? 2 : 1 / 0",
                                "#pragma unroll (0 ? 2 : 1 ? 3 : 1 / 0)", "#pragma unroll (1 ? 2 : 0 / 0)", "#pragma unroll (__builtin_expect(4, 1))",
                                "#pragma unroll (1 << -1)", "#pragma unroll (1 || (1, 2))", "#pragma unroll (!0 + 3)",
                                "#pragma unroll (__builtin_expect(4, n))", "#pragma unroll (__builtin_expect(4, 1 / 0))",
                                "#pragma unroll (__builtin_expect(4, s = 1))", "#pragma unroll (__builtin_expect(4, f(1)))",
                                "#pragma unroll (2 + _Alignof(int[n]))", "#pragma unroll (1 ? 2 : ((-2147483647 - 1) / -1, 2))"), range(100)) {
        let path = path_join(test_temp_dir(), "la{k}.c")
        fwrite(path, head + form + tail + "int main(void) \{ return f(10) - 45; \}\n")
        t |> equal(both_dumpers(path, DumpInputs()), "")
    }
    matches_native(t, "shift_counts")
    t |> equal(both_dumpers("converter/tests/fixtures/shift_counts.c", DumpInputs()), "")
}

[test(description = "a static initializer's, an automatic constant's shift whose count is past its left operand's width or below 0 is handed on as the value clang's evaluator folds it to, an integer literal of its type, where das's run-time shift would mask the count: under casts, a bit-field, a ?: and its condition, a comparison, an operand, an address's index, __builtin_expect's argument in an automatic constant (clang 22.1.8 -O0 native: probes d1d/sh2.c, d1d/st1.c, g1b/red_f8_int_types.c, c4fix p3/sh3.c)")]
def test_dumper_c_shift_statics(t : T?) {
    matches_native(t, "shift_statics")
}

[test(description = "a loop-hint count clang refuses through Dumper C, refused by both at clang's place: an evaluated comma or INT_MIN / -1, a value past 31 bits, where clang's evaluator stops - `__builtin_expect`'s first argument, the left operand of && and ||, an address cast to a narrower integer, a difference of pointers into two objects - and a variable-length array's sizeof", timeout = 600)]
def test_dumper_c_pragma_loop_count_stops(t : T?) {
    let head = "enum \{ E4 = 4, EZ = 0 \};\nint f(int n) \{ int s = 0;\n"
    let tail = "\n for (int i = 0; i < n; i++) s += i;\n return s; \}\n"
    // clang refuses each: its CheckICE, the evaluator's stop, a variable-length array's sizeof (probes ctl2/h08-h64)
    let rows <- [
        ("#pragma unroll ((1, 2))", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll ((1 / 0) ? 1 : 2)", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll (1L << 31)", "3:20: value '2147483648' is too large"),
        ("#pragma unroll (0ul - 1)", "3:21: value '18446744073709551615' is too large"),
        ("#pragma unroll (__builtin_expect(n, 4))", "3:34: expression is not an integer constant expression"),
        ("#pragma unroll (__builtin_expect(4 + n, 4))", "3:38: expression is not an integer constant expression"),
        ("#pragma unroll (4 + n || 1)", "3:21: expression is not an integer constant expression"),
        ("#pragma unroll (4 + n && 0)", "3:21: expression is not an integer constant expression"),
        ("#pragma unroll ((int)(long)((char*)0 + 1) + n)", "3:45: expression is not an integer constant expression"),
        ("static const int K = 4;\n#pragma unroll (K + n)", "4:21: expression is not an integer constant expression"),
        ("static int g2;\n#pragma unroll ((int)(long)(&g2 + 1) + n)", "4:17: expression is not an integer constant expression"),
        ("static int g2;\n#pragma unroll ((int)(&g2 - &s) + n)", "4:17: expression is not an integer constant expression"),
        ("static int g2[4];\n#pragma unroll ((int)(g2 + 9 - g2) + n)", "4:38: expression is not an integer constant expression"),
        ("#pragma unroll (1 + 08)", "3:22: invalid digit '8' in octal constant"),
        ("#pragma unroll (sizeof(int[n]))", "3:17: expression is not an integer constant expression"),
        ("#pragma unroll (2 + sizeof(int[n]))", "3:21: expression is not an integer constant expression"),
        ("#pragma unroll (4 + 0 * sizeof(int[n]))", "3:25: expression is not an integer constant expression"),
        ("#pragma unroll (1.0 * sizeof(int[n]))", "3:21: invalid argument of type 'double'; expected an integer type"),
        ("#pragma unroll ((int)sizeof(int[4][n]))", "3:22: expression is not an integer constant expression"),
        ("#pragma unroll (((-2147483647 - 1) / -1) ? 1 : 2)", "3:17: expression is not an integer constant expression"),
        ("static int g2[4];\n#pragma unroll ((int)(&g2[1] - &g2[0]) + n)", "4:42: expression is not an integer constant expression")
    ]
    for (row, k in rows, range(100)) {
        t |> equal(both_refuse("ls{k}.c", head + row._0 + tail), row._1)
    }
}

[test(description = "a case label's own type enters the C-IR's type table where Dumper A interns it, a GNU range's first end aside; `__builtin_expect` folds in an enumerator and a case label to its first argument, the second never read", timeout = 600)]
def test_dumper_c_case_label_types(t : T?) {
    // the labels of probes ctl2/c1-c10 and e1.c; Dumper A is clang's
    for (form, k in fixed_array("3L", "E3", "(char)3", "(short)3", "1 ? 3 : 4", "sizeof(int)", "__builtin_expect(3, 0)", "3 ... 4L", "3L ... 4",
                                 "(unsigned char)3 + 0"), range(100)) {
        let path = path_join(test_temp_dir(), "cl{k}.c")
        fwrite(path, "enum E \{ E3 = 3 \};\nint g(int k) \{ switch (k) \{ case {form}: return 1; default: return 0; \} \}\nint main(void) \{ return g(3) - 1; \}\n")
        t |> equal(both_dumpers(path, DumpInputs()), "", form)
    }
    let path = path_join(test_temp_dir(), "expect_enum.c")
    fwrite(path, "int g;\nenum \{ A = __builtin_expect(4, g), B = __builtin_expect(5, 1 / 0) \};\nint main(void) \{ switch (g) \{ case __builtin_expect(3, g): return 1; \} return A + B - 9; \}\n")
    t |> equal(both_dumpers(path, DumpInputs()), "")
}

[test(description = "the ms_struct attribute before and after a record's body through Dumper C prints what the native build prints (Dumper A refuses the attribute: audit probes a8.c, a9.c)", timeout = 600)]
def test_dumper_c_ms_struct_attribute(t : T?) {
    matches_native(t, "ms_struct_attribute")
}

[test(description = "#pragma STDC through Dumper C: every switch with each value, FENV_ROUND with each mode and a macro's, at file scope and at a compound statement's start, and the malformed forms anywhere give Dumper A's C-IR; a well-formed one anywhere else is clang's error at its place, refused by Dumper A too", timeout = 600)]
def test_dumper_c_pragma_stdc(t : T?) {
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_stdc.c", DumpInputs()), "")
    // clang refuses each: clang 22.1.8 -fsyntax-only gives the error at the same line and column
    t |> equal(both_refuse("late.c", "int main(void) \{\n    int x = 1;\n#pragma STDC FP_CONTRACT ON\n    return x - 1;\n\}\n"),
               "3:14: '#pragma fp_contract' can only appear at file scope or at the start of a compound statement")
    t |> equal(both_refuse("late_round.c", "int main(void) \{\n    int x = 1;\n#pragma STDC FENV_ROUND FE_UPWARD\n    return x - 1;\n\}\n"),
               "3:34: '#pragma STDC FENV_ROUND' can only appear at file scope or at the start of a compound statement")
    t |> equal(both_refuse("substmt.c", "int main(void) \{\n    if (1)\n#pragma STDC FENV_ACCESS ON\n        return 0;\n    return 1;\n\}\n"),
               "3:14: '#pragma STDC FENV_ACCESS' can only appear at file scope or at the start of a compound statement")
    t |> equal(both_refuse("label.c", "int main(void) \{\n    switch (0) \{\n    case 0:\n#pragma STDC CX_LIMITED_RANGE ON\n        return 0;\n    \}\n    return 1;\n\}\n"),
               "4:14: '#pragma STDC CX_LIMITED_RANGE' can only appear at file scope or at the start of a compound statement")
    t |> equal(both_refuse("member.c", "struct S \{\n    int a;\n#pragma STDC FENV_ROUND FE_UPWARD\n    int b;\n\};\nint main(void) \{ return 0; \}\n"),
               "3:34: this pragma cannot appear in struct declaration")
    t |> equal(both_refuse("junk.c", "int main(void) \{\n    int x = 1;\n#pragma STDC FP_CONTRACT ON junk\n    return x - 1;\n\}\n"),
               "3:14: '#pragma fp_contract' can only appear at file scope or at the start of a compound statement")
    t |> equal(both_refuse("operator.c", "int main(void) \{\n    int x = 1;\n    _Pragma(\"STDC FENV_ACCESS OFF\") return x - 1;\n\}\n"),
               "3:5: '#pragma STDC FENV_ACCESS' can only appear at file scope or at the start of a compound statement")
    // clang refuses each: the annotation where no parameter or expression may stand
    t |> equal(both_refuse("param.c", "int f(int a,\n#pragma STDC FENV_ACCESS ON\n    int b) \{ return a + b; \}\n"),
               "2:14: expected parameter declarator")
    t |> equal(both_refuse("initializer.c", "int a[] = \{\n#pragma STDC FP_CONTRACT ON\n1, 2 \};\n"),
               "2:14: expected expression")
}

// the units clang accepts, warnings aside (clang 22.1.8 -fsyntax-only: probes fp1/e*.c, d1/fp/f*.c), each named after its probe
let private FP_FORMS = fixed_array(
    ("fp_e13.c", "#pragma float_control(pop)\n#include <stdio.h>\nint main(void) \{ printf(\"%a\\n\", 0.1 * 3.0); return 0; \}\n"),
    ("fp_e15.c", "double f(double a, double b) \{\n#pragma STDC FENV_ACCESS ON\n#pragma STDC FENV_ACCESS OFF\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e16.c", "double f(double a, double b) \{\n#pragma clang fp exceptions(strict)\n#pragma clang fp exceptions(ignore)\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e19.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma float_control(precise, on)\n#pragma float_control(except, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e21.c", "double f(double a, double b) \{\n#pragma clang fp eval_method(double) reassociate(on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e23.c", "int f(void) \{\n    \{\n#pragma clang fp eval_method(double)\n    \}\n    return __FLT_EVAL_METHOD__;\n\}\nint main(void) \{ return f(); \}\n"),
    ("fp_e31b.c", "double f(double a, double b) \{\n    \{\n#pragma STDC FENV_ACCESS ON\n    \}\n    \{\n#pragma float_control(precise, off)\n    return a * b + a;\n    \}\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e32.c", "double f(double a) \{\n#pragma float_control(except, on)\n    return a;\n\}\ndouble g(double a) \{\n#pragma float_control(precise, off)\n    return a;\n\}\nint main(void) \{ return f(1.0) + g(1.0) != 2.0; \}\n"),
    ("fp_e34.c", "#pragma float_control(except, on, push)\n#pragma float_control(pop)\ndouble g(double a) \{\n#pragma float_control(precise, off)\n    return a;\n\}\nint main(void) \{ return g(1.0) != 1.0; \}\n"),
    ("fp_e35.c", "#define ON fast\n#define CON contract(fast)\ndouble f(double a, double b) \{\n#pragma clang fp contract(ON)\n    return a * b + a;\n\}\ndouble g(double a, double b) \{\n#pragma clang fp CON\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) + g(1.0, 2.0) != 6.0; \}\n"),
    ("fp_e36.c", "#define P precise\n#define OFF off\ndouble f(double a, double b) \{\n#pragma float_control(P, OFF)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e39.c", "double f(double a, double b) \{\n#pragma float_control(except)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e47b.c", "double f(double a, double b) \{\n    \{\n#pragma clang fp exceptions(strict)\n        a = a + 1;\n    \}\n    \{\n#pragma float_control(precise, off)\n        return a * b + a;\n    \}\n\}\nint main(void) \{ return f(0.0, 2.0) != 3.0; \}\n"),
    ("fp_e51.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma clang fp exceptions(strict)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e55.c", "#pragma float_control(push)\n#pragma float_control(push)\n#pragma float_control(pop)\n#pragma float_control(pop)\n#pragma float_control(pop)\n#pragma float_control(pop)\nint main(void) \{ return 0; \}\n"),
    ("fp_e58.c", "double f(double a, double b) \{\n#pragma float_control(except, on)\n#pragma clang fp exceptions(ignore)\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e59.c", "double f(double a, double b) \{\n#pragma clang fp contract(fast)\n#pragma float_control(except, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e60.c", "#include <stdio.h>\nfloat g(float a, float b, float c) \{\n#pragma clang fp eval_method(double) ,\n    return a * b * c;\n\}\nint main(void) \{ volatile float a = 1e-30f, c = 1e30f; printf(\"%a\\n\", g(a, a, c)); return 0; \}\n"),
    ("fp_e61.c", "double f(double a, double b) \{\n#pragma float_control(except, on) x\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e66.c", "void f(void) \{\n#pragma clang fp eval_method(double)\n\}\nint y[__FLT_EVAL_METHOD__ + 1];\nint main(void) \{ return sizeof y != sizeof(int); \}\n"),
    ("fp_e68.c", "double f(double a, double b) \{\n#pragma clang fp contract(on) int\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e69.c", "#define FC float_control(push)\n_Pragma(\"clang fp contract(fast)\")\n#pragma FC\nint main(void) \{ return 0; \}\n"),
    ("fp_e74.c", "void f(void) \{\n    \{\n#pragma clang fp eval_method(double)\n    \}\n    \{\n#pragma clang fp reassociate(on)\n    \}\n\}\nint main(void) \{ f(); return 0; \}\n"),
    ("fp_e75.c", "double f(double a, double b) \{\n#pragma clang fp reassociate(on)\n#pragma clang fp eval_method(double)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n"),
    ("fp_e76.c", "struct S \{ int a; \};\n#pragma float_control(push)\nstruct T \{ int b; \};\n#pragma float_control(pop)\nint main(void) \{ return 0; \}\n"),
    ("fp_e84.c", "#define FP _Pragma(\"clang fp eval_method(double)\")\nfloat f(float a, float b, float c) \{\n    FP\n    return a * b * c;\n\}\n#include <stdio.h>\nint main(void) \{ volatile float a = 1e-30f, c = 1e30f; printf(\"%a\\n\", f(a, a, c)); return 0; \}\n"),
    ("fp_f00.c", "double f(double a, double b) \{\n#pragma clang fp contract(fast)\n    return a * b + a;\n\}\n"),
    ("fp_f01.c", "double f(double a, double b) \{\n#pragma clang fp contract(on) reassociate(off) reciprocal(on) exceptions(maytrap)\n    return a * b + a;\n\}\n"),
    ("fp_f11.c", "double f(double a, double b) \{\n#pragma clang fp eval_method(source)\n    return a * b + a;\n\}\n"),
    ("fp_f12.c", "double f(double a, double b) \{\n#pragma clang fp eval_method(source) reassociate(on)\n    return a * b + a;\n\}\n"),
    ("fp_f13.c", "double f(double a, double b) \{\n#pragma clang fp reassociate(on) eval_method(source)\n    return a * b + a;\n\}\n"),
    ("fp_f14.c", "double f(double a, double b) \{\n#pragma clang fp reciprocal(on) eval_method(source)\n    return a * b + a;\n\}\n"),
    ("fp_f15.c", "double f(double a, double b) \{\n#pragma clang fp contract(on) contract(off)\n    return a * b + a;\n\}\n"),
    ("fp_f17.c", "double f(double a, double b) \{\n#pragma clang fp contract(on),\n    return a * b + a;\n\}\n"),
    ("fp_f18.c", "#pragma clang fp contract(fast)\ndouble f(double a, double b) \{\n    return a * b + a;\n\}\n"),
    ("fp_f19.c", "double f(double a, double b) \{\n#pragma float_control(precise, on)\n    return a * b + a;\n\}\n"),
    ("fp_f20.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\n"),
    ("fp_f21.c", "double f(double a, double b) \{\n#pragma float_control(except, on)\n    return a * b + a;\n\}\n"),
    ("fp_f22.c", "double f(double a, double b) \{\n#pragma float_control(except, off)\n    return a * b + a;\n\}\n"),
    ("fp_f30.c", "double f(double a, double b) \{\n#pragma float_control(precise)\n    return a * b + a;\n\}\n"),
    ("fp_f31.c", "double f(double a, double b) \{\n#pragma float_control(precise, on) x\n    return a * b + a;\n\}\n"),
    ("fp_f34.c", "double f(double a, double b) \{\n#pragma float_control(precise, on, push) x\n    return a * b + a;\n\}\n"),
    ("fp_f38.c", "#pragma float_control(push)\n#pragma float_control(pop)\n#pragma float_control(pop)\ndouble f(double a, double b) \{\n    return a * b + a;\n\}\n"),
    ("fp_f39.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma clang fp eval_method(source)\n    return a * b + a;\n\}\n"),
    ("fp_f40.c", "double f(double a, double b) \{\n#pragma clang fp eval_method(source)\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\n"),
    ("fp_f42.c", "double f(double a, double b) \{\n#pragma clang fp exceptions(strict) reassociate(on)\n    return a * b + a;\n\}\n"),
    ("fp_f44.c", "double f(double a, double b) \{\n#pragma float_control(except, on)\n#pragma clang fp reassociate(on)\n    return a * b + a;\n\}\n"),
    ("fp_f45.c", "double f(double a, double b) \{\n#pragma clang fp contract(fast)\n#pragma float_control(precise, on)\n    return a * b + a;\n\}\n"))

// the units clang refuses, each with the first error clang 22.1.8 -fsyntax-only gives, at its line and column (probes fp1/e*.c, d1/fp/f*.c)
let private FP_ERRORS = fixed_array(
    ("fp_e01.c", "double f(double a, double b) \{\n    double c = a;\n#pragma clang fp contract(on)\n    return a * b + c;\n\}\n",
     "3:15: '#pragma clang fp' can only appear at file scope or at the start of a compound statement"), // clang refuses e01
    ("fp_e02.c", "double f(double a, double b) \{\n    double c = a;\n#pragma float_control(precise, on)\n    return a * b + c;\n\}\n",
     "3:9: '#pragma float_control' can only appear at file scope or at the start of a compound statement"), // clang refuses e02
    ("fp_e04.c", "struct S \{\n    int a;\n#pragma clang fp contract(on)\n    int b;\n\};\n",
     "3:15: this pragma cannot appear in struct declaration"), // clang refuses e04
    ("fp_e05.c", "struct S \{\n    int a;\n#pragma float_control(precise, on)\n    int b;\n\};\n",
     "3:9: this pragma cannot appear in struct declaration"), // clang refuses e05
    ("fp_e06.c", "struct S \{\n    int a;\n#pragma float_control(push)\n    int b;\n\};\n",
     "3:9: this pragma cannot appear in struct declaration"), // clang refuses e06
    ("fp_e07.c", "double f(double a) \{\n    if (a)\n#pragma clang fp contract(on)\n        return a;\n    return 0;\n\}\n",
     "3:15: '#pragma clang fp' can only appear at file scope or at the start of a compound statement"), // clang refuses e07
    ("fp_e08.c", "double f(double a) \{\n    if (a)\n#pragma float_control(precise, on)\n        return a;\n    return 0;\n\}\n",
     "3:9: '#pragma float_control' can only appear at file scope or at the start of a compound statement"), // clang refuses e08
    ("fp_e09.c", "double a[] = \{\n#pragma clang fp contract(on)\n1.0 \};\n",
     "2:15: expected expression"), // clang refuses e09
    ("fp_e10.c", "double f(double a, double b) \{\n    double c = a _Pragma(\"clang fp contract(fast)\") * b;\n    return c;\n\}\n",
     "2:17: expected ';' at end of declaration"), // clang refuses e10
    ("fp_e11.c", "double f(double a,\n#pragma float_control(precise, on)\n    double b) \{ return a + b; \}\n",
     "2:9: expected parameter declarator"), // clang refuses e11
    ("fp_e12.c", "static\n#pragma float_control(precise, on)\ndouble x;\n",
     "2:9: expected identifier or '('"), // clang refuses e12
    ("fp_e14.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma STDC FENV_ACCESS ON\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "3:14: '#pragma STDC FENV_ACCESS ON' is illegal when precise is disabled"), // clang refuses e14
    ("fp_e17.c", "double f(double a, double b) \{\n#pragma clang fp reassociate(on)\n#pragma float_control(except, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "3:9: '#pragma float_control(except, on)' is illegal when precise is disabled"), // clang refuses e17
    ("fp_e18.c", "double f(double a, double b) \{\n#pragma clang fp reciprocal(on)\n#pragma float_control(except, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "3:9: '#pragma float_control(except, on)' is illegal when precise is disabled"), // clang refuses e18
    ("fp_e20.c", "double f(double a, double b) \{\n#pragma clang fp eval_method(double)\n#pragma clang fp reassociate(on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "3:15: '#pragma clang fp eval_method' cannot be used with '#pragma clang fp reassociate'"), // clang refuses e20
    ("fp_e22.c", "int f(void) \{\n#pragma clang fp eval_method(double)\n    return __FLT_EVAL_METHOD__;\n\}\n",
     "3:12: '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'"), // clang refuses e22
    ("fp_e24.c", "#pragma float_control(push)\ndouble f(double a) \{\n#pragma float_control(pop)\n    return a;\n\}\n",
     "3:9: '#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification"), // clang refuses e24
    ("fp_e25.c", "double f(double a, int k) \{\n    switch (k) \{\n    case 0:\n#pragma float_control(precise, on)\n        return a;\n    \}\n    return 0;\n\}\n",
     "4:9: '#pragma float_control' can only appear at file scope or at the start of a compound statement"), // clang refuses e25
    ("fp_e26.c", "double f(double a, double b) \{\n#pragma float_control(except, on, push)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:9: '#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification"), // clang refuses e26
    ("fp_e28.c", "double f(double a, double b) \{\n#pragma STDC FENV_ACCESS ON\n#pragma clang fp exceptions(ignore)\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "4:9: '#pragma float_control(precise, off)' is illegal when fenv_access is enabled"), // clang refuses e28
    ("fp_e31.c", "double f(double a, double b) \{\n    \{\n#pragma STDC FENV_ACCESS ON\n    \}\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\n",
     "5:9: '#pragma float_control' can only appear at file scope or at the start of a compound statement"), // clang refuses e31
    ("fp_e33.c", "#pragma float_control(except, on)\ndouble g(double a) \{\n#pragma float_control(precise, off)\n    return a;\n\}\n",
     "3:9: '#pragma float_control(precise, off)' is illegal when except is enabled"), // clang refuses e33
    ("fp_e41.c", "double f(double a, double b) \{\n#pragma float_control()\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:23: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses e41
    ("fp_e42.c", "double f(double a, double b) \{\n#pragma float_control(precise, on, push, x)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:40: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses e42
    ("fp_e44.c", "double f(double a, double b) \{\n#pragma clang fp contract(on)\n    a = a + 1;\n#pragma clang fp contract(off)\n    return a * b + a;\n\}\n",
     "4:15: '#pragma clang fp' can only appear at file scope or at the start of a compound statement"), // clang refuses e44
    ("fp_e45.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma STDC FENV_ACCESS ON\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "3:14: '#pragma STDC FENV_ACCESS ON' is illegal when precise is disabled"), // clang refuses e45
    ("fp_e46.c", "double f(double a, double b) \{\n#pragma clang fp reassociate(on)\n#pragma STDC FENV_ACCESS ON\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "3:14: '#pragma STDC FENV_ACCESS ON' is illegal when precise is disabled"), // clang refuses e46
    ("fp_e47.c", "double f(double a, double b) \{\n    \{\n#pragma clang fp exceptions(strict)\n        a = a + 1;\n    \}\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\n",
     "6:9: '#pragma float_control' can only appear at file scope or at the start of a compound statement"), // clang refuses e47
    ("fp_e48.c", "#define PUSH _Pragma(\"float_control(push)\")\ndouble f(double a) \{\n    PUSH\n    return a;\n\}\n",
     "3:5: '#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification"), // clang refuses e48
    ("fp_e49.c", "#pragma float_control(push)\n#pragma clang fp eval_method(double)\n#pragma float_control(pop)\nint main(void) \{ return __FLT_EVAL_METHOD__; \}\n",
     "4:25: '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'"), // clang refuses e49
    ("fp_e50.c", "double f(double a, double b) \{\n#pragma clang fp exceptions(strict)\n#pragma STDC FENV_ACCESS OFF\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "4:9: '#pragma float_control(precise, off)' is illegal when except is enabled"), // clang refuses e50
    ("fp_e52.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma clang fp reassociate(off) reciprocal(off)\n#pragma float_control(except, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "4:9: '#pragma float_control(except, on)' is illegal when precise is disabled"), // clang refuses e52
    ("fp_e53.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma STDC FP_CONTRACT ON\n#pragma float_control(except, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "4:9: '#pragma float_control(except, on)' is illegal when precise is disabled"), // clang refuses e53
    ("fp_e54.c", "void g(void);\ndouble f(double a) \{\n    g();\n#pragma float_control(precise, on)\n    return a;\n\}\n",
     "4:9: '#pragma float_control' can only appear at file scope or at the start of a compound statement"), // clang refuses e54
    ("fp_e56.c", "double f(double a, double b) \{\n#pragma clang fp eval_method(double)\n#pragma clang fp reciprocal(on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "3:15: '#pragma clang fp eval_method' cannot be used with '#pragma clang fp reciprocal'"), // clang refuses e56
    ("fp_e57.c", "int main(void) \{\n#pragma clang fp eval_method(source)\n    return __FLT_EVAL_METHOD__;\n\}\n",
     "3:12: '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'"), // clang refuses e57
    ("fp_e62.c", "double f(double a, double b) \{\n#pragma clang fp int(on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:18: missing option; expected 'contract', 'reassociate', 'reciprocal', or 'exceptions'"), // clang refuses e62
    ("fp_e63.c", "double f(double a, double b) \{\n#pragma clang fp contract(default)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:27: unexpected argument 'default' to '#pragma clang fp contract'; expected 'fast' or 'on' or 'off'"), // clang refuses e63
    ("fp_e64.c", "double f(double a, double b) \{\n#pragma clang fp eval_method(float)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:30: unexpected argument 'float' to '#pragma clang fp eval_method'; expected 'source', 'double' or 'extended'"), // clang refuses e64
    ("fp_e65.c", "int f(void) \{\n    int x;\n    \{\n#pragma clang fp eval_method(double)\n    \} __FLT_EVAL_METHOD__;\n    x = 0;\n    return x;\n\}\n",
     "5:7: '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'"), // clang refuses e65
    ("fp_e67.c", "int f(void) \{\n#pragma clang fp eval_method(source)\n#if __FLT_EVAL_METHOD__ == 0\n    return 1;\n#endif\n    return 0;\n\}\n",
     "3:5: '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'"), // clang refuses e67
    ("fp_e70.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma clang fp exceptions(strict)\n#pragma float_control(except, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "4:9: '#pragma float_control(except, on)' is illegal when precise is disabled"), // clang refuses e70
    ("fp_e71.c", "double f(double a, double b) \{\n#pragma STDC FENV_ACCESS ON\n#pragma clang fp reassociate(on)\n#pragma float_control(except, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "4:9: '#pragma float_control(except, on)' is illegal when precise is disabled"), // clang refuses e71
    ("fp_e72.c", "double f(double a, double b) \{\n#pragma STDC FENV_ROUND FE_UPWARD\n#pragma float_control(precise, off)\n#pragma STDC FENV_ACCESS ON\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "4:14: '#pragma STDC FENV_ACCESS ON' is illegal when precise is disabled"), // clang refuses e72
    ("fp_e73.c", "#pragma clang fp eval_method(double)\nvoid f(void) \{\n#pragma clang fp reassociate(on)\n\}\n",
     "3:15: '#pragma clang fp eval_method' cannot be used with '#pragma clang fp reassociate'"), // clang refuses e73
    ("fp_e77.c", "int f(int a) \{\n    for (;;)\n#pragma clang fp contract(on)\n        return a;\n\}\n",
     "3:15: '#pragma clang fp' can only appear at file scope or at the start of a compound statement"), // clang refuses e77
    ("fp_e78.c", "double f(double a, double b) \{\n#pragma clang fp contract(\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:27: unexpected argument '\n' to '#pragma clang fp contract'; expected 'fast' or 'on' or 'off'"), // clang refuses e78
    ("fp_e79.c", "double f(double a, double b) \{\n#pragma float_control(precise,\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:31: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses e79
    ("fp_e80.c", "double f(double a, double b) \{\n#pragma float_control(int, on)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:23: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses e80
    ("fp_e81.c", "double f(double a, double b) \{\n#pragma clang fp contract(1)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:27: unexpected argument '1' to '#pragma clang fp contract'; expected 'fast' or 'on' or 'off'"), // clang refuses e81
    ("fp_e82.c", "#pragma clang fp eval_method(double)\n#if __FLT_EVAL_METHOD__\nint x;\n#endif\n",
     "2:5: '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'"), // clang refuses e82
    ("fp_e83.c", "double f(double a, double b) \{\n#pragma float_control(precise, int)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:32: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses e83
    ("fp_f02.c", "double f(double a, double b) \{\n#pragma clang fp contract(bogus)\n    return a * b + a;\n\}\n",
     "2:27: unexpected argument 'bogus' to '#pragma clang fp contract'; expected 'fast' or 'on' or 'off'"), // clang refuses f02
    ("fp_f03.c", "double f(double a, double b) \{\n#pragma clang fp\n    return a * b + a;\n\}\n",
     "2:17: missing option; expected 'contract', 'reassociate', 'reciprocal', or 'exceptions'"), // clang refuses f03
    ("fp_f04.c", "double f(double a, double b) \{\n#pragma clang fp foo(on)\n    return a * b + a;\n\}\n",
     "2:18: invalid option 'foo'; expected 'contract', 'reassociate', 'reciprocal', or 'exceptions'"), // clang refuses f04
    ("fp_f05.c", "double f(double a, double b) \{\n#pragma clang fp contract(on) x\n    return a * b + a;\n\}\n",
     "2:31: invalid option 'x'; expected 'contract', 'reassociate', 'reciprocal', or 'exceptions'"), // clang refuses f05
    ("fp_f06.c", "double f(double a, double b) \{\n#pragma clang fp contract\n    return a * b + a;\n\}\n",
     "2:26: expected '('"), // clang refuses f06
    ("fp_f07.c", "double f(double a, double b) \{\n#pragma clang fp contract(on\n    return a * b + a;\n\}\n",
     "2:29: expected ')'"), // clang refuses f07
    ("fp_f08.c", "double f(double a, double b) \{\n#pragma clang fp reassociate(maybe)\n    return a * b + a;\n\}\n",
     "2:30: unexpected argument 'maybe' to '#pragma clang fp reassociate'; expected 'on' or 'off'"), // clang refuses f08
    ("fp_f09.c", "double f(double a, double b) \{\n#pragma clang fp exceptions(bogus)\n    return a * b + a;\n\}\n",
     "2:29: unexpected argument 'bogus' to '#pragma clang fp exceptions'; expected 'ignore', 'maytrap' or 'strict'"), // clang refuses f09
    ("fp_f10.c", "double f(double a, double b) \{\n#pragma clang fp eval_method(bogus)\n    return a * b + a;\n\}\n",
     "2:30: unexpected argument 'bogus' to '#pragma clang fp eval_method'; expected 'source', 'double' or 'extended'"), // clang refuses f10
    ("fp_f16.c", "double f(double a, double b) \{\n#pragma clang fp contract(fast-honor-pragmas)\n    return a * b + a;\n\}\n",
     "2:31: expected ')'"), // clang refuses f16
    ("fp_f23.c", "double f(double a, double b) \{\n#pragma float_control(push)\n    return a * b + a;\n\}\n",
     "2:9: '#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification"), // clang refuses f23
    ("fp_f24.c", "double f(double a, double b) \{\n#pragma float_control(pop)\n    return a * b + a;\n\}\n",
     "2:9: '#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification"), // clang refuses f24
    ("fp_f25.c", "double f(double a, double b) \{\n#pragma float_control(precise, off, push)\n    return a * b + a;\n\}\n",
     "2:9: '#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification"), // clang refuses f25
    ("fp_f26.c", "double f(double a, double b) \{\n#pragma float_control(precise, off)\n#pragma float_control(except, on)\n    return a * b + a;\n\}\n",
     "3:9: '#pragma float_control(except, on)' is illegal when precise is disabled"), // clang refuses f26
    ("fp_f27.c", "double f(double a, double b) \{\n#pragma float_control(except, on)\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\n",
     "3:9: '#pragma float_control(precise, off)' is illegal when except is enabled"), // clang refuses f27
    ("fp_f28.c", "double f(double a, double b) \{\n#pragma float_control(bogus, on)\n    return a * b + a;\n\}\n",
     "2:28: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses f28
    ("fp_f29.c", "double f(double a, double b) \{\n#pragma float_control\n    return a * b + a;\n\}\n",
     "2:9: expected '('"), // clang refuses f29
    ("fp_f32.c", "double f(double a, double b) \{\n#pragma float_control(precise, maybe)\n    return a * b + a;\n\}\n",
     "2:32: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses f32
    ("fp_f33.c", "double f(double a, double b) \{\n#pragma float_control(precise, on, pop)\n    return a * b + a;\n\}\n",
     "2:36: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses f33
    ("fp_f35.c", "double f(double a, double b) \{\n#pragma float_control(push, x)\n    return a * b + a;\n\}\n",
     "2:27: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses f35
    ("fp_f36.c", "double f(double a, double b) \{\n#pragma float_control(precise on)\n    return a * b + a;\n\}\n",
     "2:31: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses f36
    ("fp_f37.c", "double f(double a, double b) \{\n#pragma float_control(precise, on\n    return a * b + a;\n\}\n",
     "2:34: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses f37
    ("fp_f41.c", "double f(double a, double b) \{\n#pragma clang fp exceptions(strict)\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\n",
     "3:9: '#pragma float_control(precise, off)' is illegal when except is enabled"), // clang refuses f41
    ("fp_f43.c", "double f(double a, double b) \{\n#pragma STDC FENV_ACCESS ON\n#pragma float_control(precise, off)\n    return a * b + a;\n\}\n",
     "3:9: '#pragma float_control(precise, off)' is illegal when except is enabled"), // clang refuses f43
    ("fp_e85.c", "double f(double a, double b) \{\n#pragma float_control(except, push)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:9: '#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification"), // clang refuses e85
    ("fp_e86.c", "double f(double a, double b) \{\n#pragma float_control(bogus)\n    return a * b + a;\n\}\nint main(void) \{ return f(1.0, 2.0) != 3.0; \}\n",
     "2:28: pragma float_control is malformed; use 'float_control(\{push|pop\})' or 'float_control(\{precise|except\}, \{on|off\} [,push])'"), // clang refuses e86
    ("fp_e88.c", "#pragma float_control(except, push)\n#pragma float_control(precise, off)\nint main(void) \{ return 0; \}\n",
     "2:9: '#pragma float_control(precise, off)' is illegal when except is enabled")) // clang refuses e88

[test(description = "#pragma clang fp and #pragma float_control through Dumper C: every option and form clang accepts, at file scope and at a compound statement's start, macro-expanded and by _Pragma, with the STDC pragmas on the same options, their scopes and the float_control stack, print what the native build prints and give Dumper A's C-IR - eval_method(double) widening float operands to double, eval_method(extended) to the C-IR's double long double, so the native build is -mlong-double-64, at a function's start, at file scope, by _Pragma and inside a float_control push, an inner block's options ending at its `}` (clang 22.1.8: probes fp1/v01-v15, e*.c, s2fix/ext_*.c)", timeout = 600)]
def test_dumper_c_pragma_fp(t : T?) {
    t |> equal(both_dumpers("converter/tests/fixtures/pragma_fp.c", DumpInputs()), "")
    matches_native(t, "pragma_fp", ["-mlong-double-64"])
    for (row in fixed_array(("fp_extended.c", "double ext(double a, double b) \{\n#pragma clang fp eval_method(extended)\n    return a * b / a;\n\}\n#pragma clang fp eval_method(extended)\ndouble d = 1e300 * 1e300 / 1e300;\nfloat f = 1e30f * 1e30f / 1e30f;\n"),
                            ("fp_extended_file.c", "#pragma clang fp eval_method(extended)\nfloat f = 1e30f * 1e30f / 1e30f;\n"),
                            ("fp_extended_op.c", "float g(float a) \{\n    _Pragma(\"clang fp eval_method(extended)\") return a * a;\n\}\n"),
                            ("fp_extended_push.c", "#pragma float_control(push)\n#pragma clang fp eval_method(double) eval_method(extended)\n#pragma float_control(pop)\nint x;\n"))) {
        t |> equal(both_convert(row._0, row._1), "", row._0)
    }
    // clang refuses: its error at 2:9
    let late = both_refuse("fp_extended_late.c", "#pragma clang fp eval_method(extended)\nint x = ;\n")
    t |> success(starts_with(late, "2:9: "), late)
}

[test(description = "#pragma STDC FENV_ROUND through Dumper C: literals rounded in the mode in every context, file-scope and block-scope pragmas with a nested block's mode ending at its `}`, static initializers, enumerators, array sizes and case labels folded in each mode, automatic `const` scalars and constant aggregates folded where clang's code generation writes them as constants while run-time arithmetic stays nearest, a `const` object's value read, X-macro tables, a .def table, macro arguments and identifiers spelled like the pragma's words, NaN, infinity (a literal past the largest double, a directed fold past it), -0, the largest finite under directed rounding and a clamped conversion, print what the native -O0 build prints (clang 22.1.8: probes g1b/*.c, g1/*.c)", timeout = 600)]
def test_dumper_c_fenv_round(t : T?) {
    matches_native(t, "fenv_round")
}

[test(description = "an array size clang's evaluator folds from floating arithmetic (GNU: a variable-length array folded to a constant array) converts through Dumper C with Dumper A's C-IR in a struct, an enumerator and a block's static array, with and without eval_method(double); a block's automatic array with the same size is a variable-length array, refused by both (clang 22.1.8: probes fp1/v14.c, v14n.c, g1b/vla.c, vla14.c)", timeout = 600)]
def test_dumper_c_folded_array_sizes(t : T?) {
    let body = "struct S \{ int a[(int)(1e-30f * 1e-30f * 1e30f * 1e30f) + 1]; \};\nenum E \{ K = (int)(1e-30f * 1e-30f * 1e30f * 1e30f) \};\nint f(void) \{\n    static char g[(int)(1e-30f * 1e-30f * 1e30f * 1e30f) + 1];\n    return (int)sizeof(struct S) + K + (int)sizeof g;\n\}\n"
    t |> equal(both_convert("v14.c", "#pragma clang fp eval_method(double)\n" + body), "")
    t |> equal(both_convert("v14n.c", body), "")
    t |> equal(both_convert("fenv_sizes.c", "#pragma STDC FENV_ROUND FE_DOWNWARD\nstatic char g[(int)(0.1 * 3.0 * 10.0)];\nstruct T \{ char c[(int)(0.1 * 3.0 * 10.0)]; \};\nint f(void) \{ static char s[(int)(0.1 * 3.0 * 10.0)]; return (int)sizeof s + (int)sizeof g; \}\n"), "")
    // spec: docs/c-ir-spec.md:184 - a variable-length array is out of scope; Dumper A refuses it too (probes g1b/vla.c, vla14.c)
    let vla = both_convert("fenv_vla.c", "int f(void) \{\n  char a[(int)(1e-30f * 1e-30f * 1e30f * 1e30f) + 1];\n  return (int)sizeof a;\n\}\n")
    t |> success(starts_with(vla, "C: ") && find(vla, "fenv_vla.c:2:10: an array size other than an integer constant expression") >= 0, vla)
}

[test(description = "#pragma clang fp, #pragma float_control and the STDC pragmas through Dumper C, unit by unit: the forms clang accepts give Dumper A's C-IR - each option and value, an option twice, a nested block's options, a block after one that set eval_method, push and pop across functions, a pop of an empty stack and malformed forms clang ignores after its warning (clang 22.1.8: probes fp1/e*.c, d1/fp/f*.c)", timeout = 600)]
def test_dumper_c_pragma_fp_forms(t : T?) {
    for (c in FP_FORMS) {
        t |> equal(both_convert(c._0, c._1), "", c._0)
    }
}

[test(description = "#pragma clang fp, #pragma float_control, the STDC pragmas and __FLT_EVAL_METHOD__ clang refuses through Dumper C, refused by both at clang's place with clang's text: a malformed operand, an option or value no form takes, a misplaced pragma (after a statement, in a substatement, among members, in an expression, a parameter list or declaration specifiers), float_control push or pop in a function, options the options in force forbid (except on without precise, precise off under except or FENV_ACCESS, FENV_ACCESS ON without precise, eval_method with reassociate or reciprocal), __FLT_EVAL_METHOD__ in a scope holding an eval_method pragma (clang 22.1.8: probes fp1/e*.c, d1/fp/f*.c)", timeout = 600)]
def test_dumper_c_pragma_fp_errors(t : T?) {
    for (c in FP_ERRORS) {
        t |> equal(both_refuse(c._0, c._1), c._2, c._0)
    }
    // clang refuses e87, e89 at 1:51 and 1:54 "expected identifier or '('": the annotation a well-formed _Pragma inside
    // a pack's pulled operands becomes ends the pack's operands; the parser's text there is queue row E1's
    t |> equal(split(both_refuse("fp_e87.c", "#pragma pack(_Pragma(\"float_control(except, on)\") 2)\n#pragma float_control(precise, off)\nint main(void) \{ return 0; \}\n"), ": ")[0], "1:51")
    t |> equal(split(both_refuse("fp_e89.c", "#pragma pack(_Pragma(\"clang fp eval_method(double)\") 2)\nint main(void) \{ return __FLT_EVAL_METHOD__; \}\n"), ": ")[0], "1:54")
}

// the first error Dumper C reports for C file `name` written into a folder of its own, with the
// headers `headers` beside it: its place and text, the folder and the stage left out
def private first_error(name, text : string; headers : array<tuple<string; string>>) : string {
    let dir = path_join(test_temp_dir(), "ord")
    mkdir(dir)
    for (h in headers) {
        fwrite(path_join(dir, h._0), h._1)
    }
    let path = path_join(dir, name)
    fwrite(path, text)
    let error = dumper_c_error(path, DumpInputs())
    return replace(replace(replace(error, "parser: ", ""), "builder: ", ""), "{dir}/", "")
}

[test(description = "a unit clang refuses reports clang's first error through Dumper C: a preprocessor's, a lexer's or a literal's error and a parse error in the order clang's parser reaches their tokens, an included file's at its #include, a loop hint's operand and count errors at the hint, its options' check once the loop is read, and a count's or a construct's error found by the builder before a later parse or preprocessor error, a refusal of the builder's there not (clang 22.1.8 -fsyntax-only: probes ord/o*.c, t*.c)", timeout = 600)]
def test_dumper_c_first_error_order(t : T?) {
    let headers <- [("inc_bad.h", "int h(void) \{ return 2 @ \}\n"), ("inc_pp.h", "#if\n#endif\nint k;\n")]
    // clang refuses each row: its first error, in clang's words at clang's place (probes ord, clang_out.txt, clang_out_t.txt)
    let rows <- [
        ("o02.c", "#if\n#endif\nint f(void) \{ return 1 \}\n", "o02.c:1:4: expected value in expression"),
        ("o04.c", "#define F(x) x\nint b = F(2, 3); int a = 1 int c;\n", "o04.c:2:14: too many arguments provided to function-like macro invocation"),
        ("o05.c", "int f(int n) \{ int s = 0;\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i;\n#pragma GCC error \"late\"\n return s; \}\n", "o05.c:2:21: expression is not an integer constant expression"),
        ("o06.c", "int f(int n) \{ int s = 0;\n#pragma clang loop vectorize(bogus)\n for (int i = 0; i < n; i++) s += i\n return s; \}\n", "o06.c:2:30: invalid argument; expected 'enable', 'assume_safety' or 'disable'"),
        ("o08.c", "int f(int n) \{ int s = 0;\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i;\n return s \}\nint main(void) \{ return f(10) - 45; \}\n", "o08.c:2:21: expression is not an integer constant expression"),
        ("o14.c", "int c = 08;\nint a = 1 int b;\n", "o14.c:1:10: invalid digit '8' in octal constant"),
        ("o19.c", "int f(void) \{ return 1 +\n#if\n#endif\n 2 \}\n", "o19.c:2:4: expected value in expression"),
        ("o25.c", "int f(int n) \{ int s = 0;\n#pragma unroll 4\n#pragma unroll 8\n for (int i = 0; i < n; i++) s += i;\n return s \}\n", "o25.c:3:9: duplicate directives '#pragma unroll(4)' and '#pragma unroll(8)'"),
        ("t01.c", "int f(void) \{ return 1 @ \}\n#if\n#endif\nint g;\n", "t01.c:1:23: expected ';' after return statement"),
        ("t03.c", "#define F(x) x\nint a = 1 @ int b = F(2, 3);\n", "t03.c:2:10: expected ';' after top level declarator"),
        ("t07.c", "int g(void) \{ return 1 @ \}\nint f(int n) \{ int s = 0;\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i;\n return s; \}\n", "t07.c:1:23: expected ';' after return statement"),
        ("t09.c", "int a = 1 @ int b;\n#include \"inc_bad.h\"\n", "t09.c:1:10: expected ';' after top level declarator"),
        ("t10.c", "#include \"inc_bad.h\"\nint a = 1 @ int b;\n", "inc_bad.h:1:23: expected ';' after return statement"),
        ("t11.c", "int f(void) \{ return 1 @ \}\n#include \"inc_pp.h\"\n", "t11.c:1:23: expected ';' after return statement"),
        ("t12.c", "int f(void) \{ return 1 @ \}\n#error stop here\nint g;\n", "t12.c:1:23: expected ';' after return statement"),
        ("t13.c", "int a = 1 @ int b;\nint c = 08;\nint d = 2 @ int e;\n", "t13.c:1:10: expected ';' after top level declarator"),
        ("t15.c", "int f(int n) \{ int s = 0;\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i;\n return s; \}\nint g(void) \{ return 1 @ \}\n", "t15.c:2:21: expression is not an integer constant expression"),
        ("t16.c", "int f(int n) \{ int s = 0;\n#pragma clang loop unroll(enable) unroll(full)\n for (int i = 0; i < n; i++) s += i @\n return s; \}\n", "t16.c:3:36: expected ';' after expression"),
        ("t17.c", "int f(void) \{ return 1 @ \}\nint g(void) \{ return 2 @ \}\n#pragma GCC error \"x\"\n", "t17.c:1:23: expected ';' after return statement"),
        ("t18.c", "#define G(x) x\nint f(void) \{ return 1 @ \}\nint y = G(1, 2);\n", "t18.c:2:23: expected ';' after return statement"),
        ("t20.c", "int f(void) \{ int x = 1 @ return x; \}\nint c = 1.0e;\n", "t20.c:1:24: expected ';' at end of declaration"),
        ("t21.c", "int f(int n) \{ int s = 0;\n#pragma clang loop unroll(enable) unroll(full)\n for (int i = 0; i < n; i++) \{\n#pragma unroll (1 + n)\n  for (int j = 0; j < n; j++) s += j;\n \}\n return s; \}\n", "t21.c:4:21: expression is not an integer constant expression"),
        ("t23.c", "int f(int n) \{ int s = 0; \{\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i; \}\n return s @ \}\n", "t23.c:2:21: expression is not an integer constant expression"),
        ("t24.c", "int f(int n) \{ int s = 0; \{\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i;\n return s @ \} \}\n", "t24.c:2:21: expression is not an integer constant expression"),
        ("t25.c", "int f(int n) \{ int s = 0;\n#pragma unroll 4\n#pragma unroll 8\n for (int i = 0; i < n; i++) s += i;\n return s @ \}\n", "t25.c:3:9: duplicate directives '#pragma unroll(4)' and '#pragma unroll(8)'"),
        ("t27.c", "void g(void) \{ const int *w = L\"ab\"; (void)w; \}\nint f(void) \{ return 1 @ \}\n", "t27.c:2:23: expected ';' after return statement"),
        ("t28.c", "int f(int n) \{ int s = 0;\n#pragma unroll (2)\n#pragma unroll (1 + 1)\n for (int i = 0; i < n; i++) \{\n#pragma unroll (1 + n)\n  for (int j = 0; j < n; j++) s += j;\n \}\n return s; \}\n", "t28.c:5:21: expression is not an integer constant expression")
    ]
    for (row in rows) {
        t |> equal(first_error(row._0, row._1, headers), row._2)
    }
}

[test(description = "a unit clang refuses reports clang's first error where a parse error stands inside a construct: an open statement expression, a do, if, switch or for body, a nested block, an initializer list, a struct definition, a parameter list, a call's arguments, a declarator list, an operator waiting on its right operand; the construct Sema read before the error - a declaration, a member, a parameter, an expression, a loop hint's count - reports first, one it never completed (a list, a call, a subscript, a function body's labels, the unit's end) does not (clang 22.1.8 -fsyntax-only: probes zz/p*.c, c06.c)", timeout = 600)]
def test_dumper_c_first_error_inside(t : T?) {
    let headers : array<tuple<string; string>>
    // clang refuses each row: its first error, in clang's words at clang's place (probes zz/<row>.clang.txt)
    let rows <- [
        ("p02.c", "int f(int n) \{ int s = 0; int x = (\{\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i;\n s @ }); return x; }\n", "p02.c:2:21: expression is not an integer constant expression"),
        ("p02b.c", "int f(int n) \{ int s = 0; (\{\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i;\n s @ }); return s; }\n", "p02b.c:2:21: expression is not an integer constant expression"),
        ("p03.c", "int f(int n) \{ int s = 0; do \{\n#pragma unroll (1 + n)\n for (int i = 0; i < n; i++) s += i;\n s @ } while (0); return s; }\n", "p03.c:2:21: expression is not an integer constant expression"),
        ("p05.c", "struct S \{ int a : 40; int b @ };\nint g;\n", "p05.c:1:16: width of bit-field 'a' (40 bits) exceeds the width of its type (32 bits)"),
        ("p05b.c", "int f(int n) \{ struct T \{ int a : 40; int b @ }; return n; }\n", "p05b.c:1:31: width of bit-field 'a' (40 bits) exceeds the width of its type (32 bits)"),
        ("p06b.c", "int *b[2] = \{ 1.0, 2 @ };\n", "p06b.c:1:22: expected '}'"),
        ("p07.c", "void f(int a[-1], int b @);\n", "p07.c:1:14: 'a' declared as an array with a negative size"),
        ("p07b.c", "void f(int a[-1], @);\n", "p07b.c:1:14: 'a' declared as an array with a negative size"),
        ("p08.c", "struct S s;\nint f(void) \{ return 1 @ }\nstruct S \{ int a; };\n", "p08.c:2:23: expected ';' after return statement"),
        ("p09.c", "int f(void) \{ goto L; return 1 @ L: return 0; }\n", "p09.c:1:31: expected ';' after return statement"),
        ("p10.c", "static int g(void);\nint f(void) \{ int x = 1; x @ }\n", "p10.c:2:27: expected ';' after expression"),
        ("p15.c", "struct S s;\nint f(void) \{ int x = (\{ 1 @ }); return x; }\n", "p15.c:2:27: expected ';' after expression"),
        ("p23.c", "int f(void) \{ int; return 1 @ }\n", "p23.c:1:28: expected ';' after return statement"),
        ("p24.c", "struct S \{ int fam[]; int b @ };\n", "p24.c:1:28: expected ';' at end of declaration list"),
        ("p25.c", "int g(int *, int);\nint f(void) \{ return g(1.0, 2 @); }\n", "p25.c:2:31: expected ')'"),
        ("p27.c", "int f(void) \{ int a[2]; return a[1.0 @; }\n", "p27.c:1:38: expected ']'"),
        ("p29.c", "int a[-1 @;\n", "p29.c:1:10: expected ']'"),
        ("p31.c", "int g(int, int);\nint *f(void) \{ return g(1, 2 @); }\n", "p31.c:2:30: expected ')'"),
        ("p33.c", "int f(void) \{ int x; x = 1.0 + \"a\" * @; return x; }\n", "p33.c:1:38: expected expression"),
        ("p36.c", "int f(void) \{ const int c = 1; c = @; return c; }\n", "p36.c:1:36: expected expression"),
        ("p39.c", "int f(void) \{ int *x = (1.0 @; return 0; }\n", "p39.c:1:29: expected ')'"),
    ]
    for (row in rows) {
        t |> equal(first_error(row._0, row._1, headers), row._2)
    }
    // clang refuses each row: its first error a construct the builder rejects, at clang's line in the builder's words (probes zz/<row>.clang.txt)
    let builder_rows <- [
        ("c06.c", "int a[2] = \{ 1.0 + \"x\", 2 };\n", "c06.c:1:"),
        ("p01.c", "int f(int n) \{ int *q = 1.0; int x = (\{ int y = 2; y @ }); return x; }\n", "p01.c:1:"),
        ("p04.c", "int f(int n) \{ int s = 0; if (n) \{ int *q = 1.0; s @ } return s; }\n", "p04.c:1:"),
        ("p04b.c", "int f(int n) \{ int s = 0; switch (n) \{ case 1: \{ int *q = 1.0; s @ } } return s; }\n", "p04b.c:1:"),
        ("p04c.c", "int f(int n) \{ int s = 0; for (;;) \{ int *q = 1.0; s @ } return s; }\n", "p04c.c:1:"),
        ("p06.c", "int a[2] = \{ 1.0 + \"x\", 2 @ };\n", "p06.c:1:"),
        ("p11.c", "int f(void) \{ int *p = 1.0, x = 2 @; return x; }\n", "p11.c:1:"),
        ("p12.c", "int f(void) \{ int x = (1.0 + \"a\") + 2 @; return x; }\n", "p12.c:1:"),
        ("p13.c", "int g(int, int);\nint f(void) \{ return g(1.0 + \"a\", 2 @); }\n", "p13.c:2:"),
        ("p14.c", "int f(void) \{ int *q = 1.0; return 1 @ }\n", "p14.c:1:"),
        ("p16.c", "int f(void) \{ int *p = 1.0 @ return 0; }\n", "p16.c:1:"),
        ("p17.c", "int *f(void) \{ return 1.0 @ }\n", "p17.c:1:"),
        ("p18.c", "int *b[2] = \{ 1.0 } @\n", "p18.c:1:"),
        ("p19.c", "int f(void) \{ int x; x = 1.0 + \"a\" @ return 0; }\n", "p19.c:1:"),
        ("p20.c", "int f(void) \{ int s = 0; do s = 1.0 + \"a\" @ while (0); return s; }\n", "p20.c:1:"),
        ("p21.c", "int f(int n) \{ if (n) n = 1.0 + \"a\" @ return n; }\n", "p21.c:1:"),
        ("p22.c", "int f(int n) \{ int x = (2 * (\{ int *q = 1.0; n @ })); return x; }\n", "p22.c:1:"),
        ("p26.c", "int g(int *, int);\nint f(void) \{ return g(1.0 + \"a\", @); }\n", "p26.c:2:"),
        ("p28.c", "int f(void) \{ int *p = 1.0, @; return 0; }\n", "p28.c:1:"),
        ("p30.c", "int f(void) \{ int x = (1.0 + \"a\" @; return x; }\n", "p30.c:1:"),
        ("p32.c", "int f(void) \{ int x; x = 1.0 + \"a\" + @; return x; }\n", "p32.c:1:"),
        ("p34.c", "int f(void) \{ int x; x = (1.0 + \"a\"), @; return x; }\n", "p34.c:1:"),
        ("p35.c", "int f(int c) \{ int x; x = c ? 1.0 + \"a\" : @; return x; }\n", "p35.c:1:"),
        ("p37.c", "int f(int n) \{ if (n == 1.0 + \"a\" @ return n; }\n", "p37.c:1:"),
        ("p38.c", "int f(int n) \{ for (int *q = 1.0; @) n++; return n; }\n", "p38.c:1:"),
        ("p40.c", "int f(void) \{ int x; x = 1.0 + \"a\" ? @; return x; }\n", "p40.c:1:"),
    ]
    for (row in builder_rows) {
        let error = first_error(row._0, row._1, headers)
        t |> equal(starts_with(error, row._2) && ends_with(error, "which clang rejects"), true, "{row._0}: {error}")
    }
}

[test(description = "Dumper C writes every case label as Dumper A does, clang's value held in the controlling type and a signed label's own value under an unsigned one where it fits: the case-label fixtures give one C-IR", timeout = 600)]
def test_dumper_c_case_labels(t : T?) {
    for (name in ["p7_case_labels", "p7_flat_cases"]) {
        t |> equal(both_dumpers("converter/tests/fixtures/{name}.c", DumpInputs()), "", name)
    }
    // signed labels wider than the controlling type, under `unsigned`, a promoted `unsigned char`
    // and `unsigned long`
    let wide = path_join(test_temp_dir(), "case_wide.c")
    fwrite(wide, "int f(unsigned v) \{ switch (v) \{ case -2L: return 1; case -3LL: return 2; case -5000000000LL: return 3; case 4294967290L: return 4; \} return 0; \}\nint g(unsigned char v) \{ switch (v) \{ case -2L: return 1; case 254: return 2; \} return 0; \}\nint h(unsigned long v) \{ switch (v) \{ case -2LL: return 1; case -3L: return 2; \} return 0; \}\n")
    t |> equal(both_dumpers(wide, DumpInputs()), "")
    // and through Dumper C the narrowing casts' labels run as the native build does
    let fixture = "converter/tests/fixtures/p7_case_labels.c"
    let native = native_run(default_clang(), ["-w", "-funsigned-char"], fixture, path_join(test_temp_dir(), "case_labels_native"), 60.0)
    t |> success(native.built && native.rc == 0, native.output)
    let work = path_join(test_temp_dir(), "case_labels_c")
    let res <- convert(fixture, work, "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(res.ok, res.error)
    var out : string
    let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, 0, out)
    t |> equal(out, native.output)
}

[test(description = "`__FILE__` and `__BASE_FILE__` in the main file and in headers its folder resolves name each file by its path under the program root, both dumpers alike, as the program's own build from the root prints them, the file given by a relative or an absolute path or under a wider sidecar root: no path of the build machine left in the module", timeout = 900)]
def test_file_macro(t : T?) {
    let root = "converter/tests/fixtures/p9_file_macro"
    let dir = path_join(test_temp_dir(), "file_macro")
    mkdir_rec(dir)
    let native = native_run(default_clang(), ["-w", "-working-directory", get_full_file_name(root)], "main.c", path_join(get_full_file_name(dir), "native"), 60.0)
    t |> success(native.built && native.rc == 0, native.output)
    t |> success(find(native.output, "header ./inc/where.h ./inc/beside.h main.c ././inc/../inc/dots.h\n") >= 0, native.output)
    t |> success(find(native.output, "dots ./x/../y.c 60\n") >= 0, native.output)
    for (dumper in ["a", "c"]) {
        for (c_path in [path_join(root, "main.c"), get_full_file_name(path_join(root, "main.c"))]) {
            let work = path_join(dir, "{dumper}{length(c_path)}")
            let res <- convert(c_path, work, "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
            t |> equal(res.ok, true, res.error)
            var out : string
            let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
            t |> equal(rc, 0, out)
            t |> equal(out, native.output, "{dumper} {c_path}")
            for (machine in ["/root/", getcwd(), get_full_file_name(dir)]) {
                t |> equal(find(res.das_text, machine), -1, "{dumper} {c_path}: `{machine}` in the module")
            }
        }
    }
    // the file the own `assert` names, Dumper A's: Dumper C types no `assert` yet
    let asserted <- convert(get_full_file_name(path_join(root, "inc/asserted.c")), path_join(dir, "asserted"), "linux")
    t |> success(find(asserted.das_text, "c_assert_fail(cstr(\"n > 0\"), cstr(\"asserted.c\"), 5u") >= 0, "{asserted.error}{asserted.das_text}")
    t |> equal(both_dumpers(path_join(root, "agree.c"), DumpInputs()), "")
    t |> equal(both_dumpers(get_full_file_name(path_join(root, "agree.c")), DumpInputs()), "")
    // under the fixtures' folder as the root, the names carry the program's folder
    let wider = DumpInputs(program_root = "converter/tests/fixtures")
    t |> equal(both_dumpers(path_join(root, "agree.c"), wider), "")
    var d = new Dumper
    dump_tu(*d, path_join(root, "agree.c"), target_lp64_linux(), default_clang(), wider)
    let cir = write_cir(d.tu)
    t |> success(find(cir, "p9_file_macro/inc/where.h") >= 0 && find(cir, "/root/") < 0, cir)
    delete_tu(d.tu)
    unsafe {
        delete d
    }
}

[test(description = "an attribute whose effect the converted program would not have - constructor, destructor, cleanup on an automatic variable, alias, ifunc, naked, weakref, transparent_union on a union, weak on a name the unit never defines, overloadable on a name declared again with another type, aligned on a variable an alignment operator reads, a type-changing attribute after a declarator, packed on an enum - refused by Dumper C where Dumper A refuses it, at the attribute's name as the source spells it", timeout = 600)]
def test_dumper_c_attributes_refused(t : T?) {
    let rows = [
        // probe: d1b_ctor, Dumper A refuses at 3:16
        ("d1b_ctor.c", "#include <stdio.h>\nint g = 1;\n__attribute__((constructor)) static void init(void) \{ g = 7; \}\nint main(void)\{ printf(\"%d\\n\", g); return 0; \}\n", "3:16: the attribute 'constructor', which acts outside the C-IR, is not typed yet"),
        // probe: ctor_proto, Dumper A refuses at 4:39
        ("ctor_proto.c", "#include <stdio.h>\n#include <stdlib.h>\nint g = 1;\nstatic void init(void) __attribute__((constructor));\nstatic void init(void) \{ g = 7; \}\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "4:39: the attribute 'constructor', which acts outside the C-IR, is not typed yet"),
        // probe: ctor_defafter, Dumper A refuses at 4:39
        ("ctor_defafter.c", "#include <stdio.h>\n#include <stdlib.h>\nint g = 1;\nstatic void init(void) __attribute__((constructor)) \{ g = 7; \}\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "4:39: the attribute 'constructor', which acts outside the C-IR, is not typed yet"),
        // probe: ctor_prio, Dumper A refuses at 4:16
        ("ctor_prio.c", "#include <stdio.h>\n#include <stdlib.h>\nint g = 1;\n__attribute__((constructor(200))) static void b(void) \{ g = g * 10 + 2; \}\n__attribute__((constructor(150))) static void a(void) \{ g = g * 10 + 1; \}\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "4:16: the attribute 'constructor', which acts outside the C-IR, is not typed yet"),
        // probe: ctor_prio_reserved, Dumper A refuses at 4:16
        ("ctor_prio_reserved.c", "#include <stdio.h>\n#include <stdlib.h>\nint g = 1;\n__attribute__((constructor(50))) static void a(void) \{ g = 9; \}\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "4:16: the attribute 'constructor', which acts outside the C-IR, is not typed yet"),
        // probe: ctor_macro, Dumper A refuses at 5:1
        ("ctor_macro.c", "#include <stdio.h>\n#include <stdlib.h>\n#define CTOR __attribute__((constructor))\nint g = 1;\nCTOR static void init(void) \{ g = 7; \}\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "5:1: the attribute 'constructor', which acts outside the C-IR, is not typed yet"),
        // probe: ctor_multi, Dumper A refuses at 4:22
        ("ctor_multi.c", "#include <stdio.h>\n#include <stdlib.h>\nint g = 1;\n__attribute__((cold, constructor)) static void init(void) \{ g = 7; \}\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "4:22: the attribute 'constructor', which acts outside the C-IR, is not typed yet"),
        // probe: ctor_uscore, Dumper A refuses at 4:16
        ("ctor_uscore.c", "#include <stdio.h>\n#include <stdlib.h>\nint g = 1;\n__attribute__((__constructor__)) static void init(void) \{ g = 7; \}\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "4:16: the attribute '__constructor__', which acts outside the C-IR, is not typed yet"),
        // probe: ctor_attr_kw, Dumper A refuses at 4:14
        ("ctor_attr_kw.c", "#include <stdio.h>\n#include <stdlib.h>\nint g = 1;\n__attribute((constructor)) static void init(void) \{ g = 7; \}\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "4:14: the attribute 'constructor', which acts outside the C-IR, is not typed yet"),
        // probe: dtor, Dumper A refuses at 3:16
        ("dtor.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((destructor)) static void fin(void) \{ printf(\"bye\\n\"); \}\nint main(void) \{ printf(\"hi\\n\"); return 0; \}\n", "3:16: the attribute 'destructor', which acts outside the C-IR, is not typed yet"),
        // probe: dtor_proto, Dumper A refuses at 3:38
        ("dtor_proto.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic void fin(void) __attribute__((destructor));\nstatic void fin(void) \{ printf(\"bye\\n\"); \}\nint main(void) \{ printf(\"hi\\n\"); return 0; \}\n", "3:38: the attribute 'destructor', which acts outside the C-IR, is not typed yet"),
        // probe: dtor_prio, Dumper A refuses at 3:16
        ("dtor_prio.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((destructor(200))) static void b(void) \{ printf(\"b\\n\"); \}\n__attribute__((destructor(150))) static void a(void) \{ printf(\"a\\n\"); \}\nint main(void) \{ printf(\"hi\\n\"); return 0; \}\n", "3:16: the attribute 'destructor', which acts outside the C-IR, is not typed yet"),
        // probe: cleanup_local, Dumper A refuses at 4:41
        ("cleanup_local.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic void done(int *p) \{ printf(\"cleanup %d\\n\", *p); \}\nint main(void) \{ \{ int v __attribute__((cleanup(done))) = 3; printf(\"in %d\\n\", v); v = 4; \} printf(\"out\\n\"); return 0; \}\n", "4:41: the attribute 'cleanup', which acts outside the C-IR, is not typed yet"),
        // probe: cleanup_early_ret, Dumper A refuses at 4:44
        ("cleanup_early_ret.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic void done(int *p) \{ printf(\"cleanup %d\\n\", *p); \}\nstatic int f(int x) \{ int v __attribute__((cleanup(done))) = x; if (x > 1) return 10; return 20; \}\nint main(void) \{ printf(\"%d\\n\", f(2)); return 0; \}\n", "4:44: the attribute 'cleanup', which acts outside the C-IR, is not typed yet"),
        // probe: alias_fn, Dumper A refuses at 4:28
        ("alias_fn.c", "#include <stdio.h>\n#include <stdlib.h>\nint f(void) \{ return 3; \}\nint g(void) __attribute__((alias(\"f\")));\nint main(void) \{ printf(\"%d\\n\", g()); return 0; \}\n", "4:28: the attribute 'alias', which acts outside the C-IR, is not typed yet"),
        // probe: alias_var, Dumper A refuses at 4:29
        ("alias_var.c", "#include <stdio.h>\n#include <stdlib.h>\nint v = 8;\nextern int w __attribute__((alias(\"v\")));\nint main(void) \{ w = 9; printf(\"%d\\n\", v); return 0; \}\n", "4:29: the attribute 'alias', which acts outside the C-IR, is not typed yet"),
        // probe: alias_missing, Dumper A refuses at 3:28
        ("alias_missing.c", "#include <stdio.h>\n#include <stdlib.h>\nint g(void) __attribute__((alias(\"nosuch\")));\nint main(void) \{ printf(\"%d\\n\", g()); return 0; \}\n", "3:28: the attribute 'alias', which acts outside the C-IR, is not typed yet"),
        // probe: ifunc_fn, Dumper A refuses at 5:28
        ("ifunc_fn.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic int impl(void) \{ return 5; \}\nstatic void *resolve(void) \{ return (void *)impl; \}\nint f(void) __attribute__((ifunc(\"resolve\")));\nint main(void) \{ printf(\"%d\\n\", f()); return 0; \}\n", "5:28: the attribute 'ifunc', which acts outside the C-IR, is not typed yet"),
        // probe: naked_fn, Dumper A refuses at 3:16
        ("naked_fn.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((naked)) static int f(void) \{ __asm__(\"movl $5, %eax\\n\\tret\"); \}\nint main(void) \{ printf(\"%d\\n\", f()); return 0; \}\n", "3:16: the attribute 'naked', which acts outside the C-IR, is not typed yet"),
        // probe: weakref_fn, Dumper A refuses at 4:36
        ("weakref_fn.c", "#include <stdio.h>\n#include <stdlib.h>\nint impl(void) \{ return 6; \}\nstatic int wr(void) __attribute__((weakref(\"impl\")));\nint main(void) \{ printf(\"%d\\n\", wr()); return 0; \}\n", "4:36: the attribute 'weakref', which acts outside the C-IR, is not typed yet"),
        // probe: weak_undef, Dumper A refuses at 3:35
        ("weak_undef.c", "#include <stdio.h>\n#include <stdlib.h>\nextern int w(void) __attribute__((weak));\nint main(void) \{ printf(\"%d\\n\", w ? 1 : 0); return 0; \}\n", "3:35: the attribute 'weak', which acts outside the C-IR, is not typed yet"),
        // probe: vector_size_typedef, Dumper A refuses at 3:13
        ("vector_size_typedef.c", "#include <stdio.h>\n#include <stdlib.h>\ntypedef int v4 __attribute__((vector_size(16)));\nint main(void) \{ v4 a = \{ 1, 2, 3, 4 \}; v4 b = a + a; printf(\"%d %d\\n\", b[1], (int)sizeof(v4)); return 0; \}\n", "3:13: the attribute 'vector_size', which changes a type, is not typed yet"),
        // probe: vector_size_var, Dumper A refuses at 3:22
        ("vector_size_var.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int v __attribute__((vector_size(8))) = \{ 1, 2 \}; printf(\"%d\\n\", v[1]); return 0; \}\n", "3:22: the attribute 'vector_size', which changes a type, is not typed yet"),
        // probe: packed_enum, Dumper A refuses at 3:30
        ("packed_enum.c", "#include <stdio.h>\n#include <stdlib.h>\nenum __attribute__((packed)) E \{ E1 = 1, E2 = 2, E4 = 4 \};\nint main(void) \{ enum E e = E2; printf(\"%d %d\\n\", (int)e, (int)sizeof(enum E)); return 0; \}\n", "3:30: a packed or aligned enum is not typed yet"),
        // probe: overloadable_fn, Dumper A refuses at 3:16
        ("overloadable_fn.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((overloadable)) static int f(int x) \{ return x + 1; \}\n__attribute__((overloadable)) static int f(double x) \{ return 100; \}\nint main(void) \{ printf(\"%d %d\\n\", f(41), f(1.0)); return 0; \}\n", "3:16: the attribute 'overloadable', which acts outside the C-IR, is not typed yet"),
        // probe: aligned_var, Dumper A refuses at 3:5
        ("aligned_var.c", "#include <stdio.h>\n#include <stdlib.h>\nint g __attribute__((aligned(64))) = 5;\nint main(void) \{ printf(\"%d %d\\n\", g, (int)__alignof__(g)); return 0; \}\n", "3:5: `g`: the attribute 'aligned' on a variable an alignment operator reads is not typed yet"),
        // probe: aligned_expr; a static object aligned 16 Dumper A converts under queue row 292's rule (native and A print 5 16), Dumper C's alignment operator gap is that row's hand-in
        ("aligned_expr.c", "#include <stdio.h>\n#include <stdlib.h>\nint g __attribute__((aligned(4 * 4))) = 5;\nint main(void) \{ printf(\"%d %d\\n\", g, (int)__alignof__(g)); return 0; \}\n", "A converts; C: builder: {test_temp_dir()}/aligned_expr.c:3:5: `g`: the attribute 'aligned' on a variable an alignment operator reads is not typed yet"),
        // probe: aligned_local, Dumper A refuses at 3:22
        ("aligned_local.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int v __attribute__((aligned(32))) = 5; printf(\"%d %d\\n\", v, (int)__alignof__(v)); return 0; \}\n", "3:22: `v`: the attribute 'aligned' on a variable an alignment operator reads is not typed yet"),
        // probe: aligned_typespec_local, Dumper A refuses at 3:51
        ("aligned_typespec_local.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int __attribute__((aligned(16))) v = 4; printf(\"%d %d\\n\", v, (int)__alignof__(v)); return 0; \}\n", "3:51: `v`: the attribute 'aligned' on a variable an alignment operator reads is not typed yet"),
        // probe: aligned_ptr_alignof, Dumper A refuses at 3:64
        ("aligned_ptr_alignof.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int x = 6; int * __attribute__((aligned(16))) p = &x; printf(\"%d %d\\n\", *p, (int)__alignof__(p)); return 0; \}\n", "3:64: `p`: the attribute 'aligned' on a variable an alignment operator reads is not typed yet"),
        // probe: tunion_tag, Dumper A refuses at 3:47
        ("tunion_tag.c", "#include <stdio.h>\n#include <stdlib.h>\nunion U \{ int *ip; long *lp; \} __attribute__((transparent_union));\nstatic int f(union U u) \{ return *u.ip + 1; \}\nint main(void) \{ int x = 41; printf(\"%d\\n\", f(&x)); return 0; \}\n", "3:47: the attribute 'transparent_union', which acts outside the C-IR, is not typed yet"),
        // probe: j2b_weakref_param, Dumper A refuses at 3:35
        ("j2b_weakref_param.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic int f(int x __attribute__((weakref(\"y\")))) \{ return x; \}\nint main(void) \{ printf(\"%d\\n\", f(5)); return 0; \}\n", "3:35: the attribute 'weakref', which acts outside the C-IR, is not typed yet"),
        // probe: tunion_typedef, Dumper A refuses at 3:55
        ("tunion_typedef.c", "#include <stdio.h>\n#include <stdlib.h>\ntypedef union \{ int *ip; long *lp; \} U __attribute__((transparent_union));\nstatic int f(U u) \{ return *u.ip + 1; \}\nint main(void) \{ int x = 41; printf(\"%d\\n\", f(&x)); return 0; \}\n", "3:55: the attribute 'transparent_union', which acts outside the C-IR, is not typed yet")
    ]
    for (row in rows) {
        t |> equal(both_refuse(row._0, row._1), row._2)
    }
}

[test(description = "a type-changing attribute in the specifiers, around a parenthesised declarator, on a parameter or a member is refused where Dumper A refuses the type's spelling: the declaration's name, the function's, the record's tag", timeout = 600)]
def test_dumper_c_type_attribute_places(t : T?) {
    let rows = [
        // probe: vector_size_spec, Dumper A refuses at 2:46
        ("vector_size_spec.c", "#include <stdio.h>\ntypedef int __attribute__((vector_size(16))) v4;\nint main(void) \{ v4 a = \{ 1, 2, 3, 4 \}; printf(\"%d\\n\", a[1]); return 0; \}\n", "2:46: the attribute 'vector_size', which changes a type, is not typed yet"),
        // probe: j2b_vector_size_param, Dumper A refuses at 3:12
        ("j2b_vector_size_param.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic int f(int x __attribute__((vector_size(16)))) \{ return 0; \}\nint main(void) \{ printf(\"%d\\n\", 42); return 0; \}\n", "3:12: the attribute 'vector_size', which changes a type, is not typed yet"),
        // probe: j2b_vector_size_member, Dumper A refuses at 3:8
        ("j2b_vector_size_member.c", "#include <stdio.h>\n#include <stdlib.h>\nstruct S \{ int a __attribute__((vector_size(16))); \};\nint main(void) \{ printf(\"%d\\n\", 42); return 0; \}\n", "3:8: the attribute 'vector_size', which changes a type, is not typed yet"),
        // probe: j2b_vector_size_paren, Dumper A refuses at 3:39
        ("j2b_vector_size_paren.c", "#include <stdio.h>\n#include <stdlib.h>\nint (__attribute__((vector_size(16))) g);\nint main(void) \{ printf(\"%d\\n\", 42); return 0; \}\n", "3:39: the attribute 'vector_size', which changes a type, is not typed yet"),
        // probe: j2b_ext_vector_spec, Dumper A refuses at 3:41
        ("j2b_ext_vector_spec.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((ext_vector_type(4))) int g;\nint main(void) \{ printf(\"%d\\n\", 42); return 0; \}\n", "3:41: the attribute 'ext_vector_type', which changes a type, is not typed yet")
    ]
    for (row in rows) {
        t |> equal(both_refuse(row._0, row._1), row._2)
    }
}

[test(description = "a program clang rejects for an attribute - a non-string argument where clang wants a string literal, a wrong argument count, an alignment no power of two, an unknown TLS model, a declaration kind clang errors on, a fallthrough outside a switch, a nonnull or format index out of the parameters - is refused by Dumper C with clang's error at clang's place", timeout = 600)]
def test_dumper_c_attributes_rejected(t : T?) {
    let rows = [
        // clang refuses, probe: aligned_np2
        ("aligned_np2.c", "#include <stdio.h>\n#include <stdlib.h>\nint g __attribute__((aligned(3))) = 5;\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "3:22: requested alignment is not a power of 2"),
        // clang refuses, probe: aligned_str
        ("aligned_str.c", "#include <stdio.h>\n#include <stdlib.h>\nint g __attribute__((aligned(\"x\"))) = 5;\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "3:30: 'aligned' attribute requires integer constant"),
        // clang refuses, probe: j2b_aligned_expr_np2
        ("j2b_aligned_expr_np2.c", "#include <stdio.h>\n#include <stdlib.h>\nint g __attribute__((aligned(1 + 2))) = 5;\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "3:22: requested alignment is not a power of 2"),
        // clang refuses, probe: j2b_aligned_ident
        ("j2b_aligned_ident.c", "#include <stdio.h>\n#include <stdlib.h>\nint g __attribute__((aligned(g))) = 5;\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "3:30: use of undeclared identifier 'g'"),
        // clang refuses, probe: illformed_unclosed
        ("illformed_unclosed.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((cold) static int f(int x) \{ return x + 1; \}\nint main(void) \{ printf(\"%d\\n\", f(41)); return 0; \}\n", "3:21: expected ')'"),
        // clang refuses, probe: annot_badarg
        ("annot_badarg.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((annotate(3))) static int f(int x) \{ return x + 1; \}\nint main(void) \{ printf(\"%d\\n\", f(41)); return 0; \}\n", "3:25: expected string literal as argument of 'annotate' attribute"),
        // clang refuses, probe: cleanup_badfn
        ("cleanup_badfn.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic void done(double *p) \{ \}\nint main(void) \{ int v __attribute__((cleanup(done))) = 3; printf(\"%d\\n\", v); return 0; \}\n", "4:47: 'cleanup' function 'done' parameter has type 'double *' which is incompatible with type 'int *'"),
        // clang refuses, probe: fallthrough_fn
        ("fallthrough_fn.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((fallthrough)) static int f(int x) \{ return x + 1; \}\nint main(void) \{ printf(\"%d\\n\", f(41)); return 0; \}\n", "3:16: 'fallthrough' attribute cannot be applied to a declaration"),
        // clang refuses, probe: fallthrough_wrong
        ("fallthrough_wrong.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int r = 0;\n  __attribute__((fallthrough));\n  r = 4; printf(\"%d\\n\", r); return 0; \}\n", "4:18: fallthrough annotation is outside switch statement"),
        // clang refuses, probe: format_badidx
        ("format_badidx.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic void lg(const char *f, ...) __attribute__((format(printf, 3, 4)));\nstatic void lg(const char *f, ...) \{ printf(\"%s\", f); \}\nint main(void) \{ lg(\"x\\n\"); return 0; \}\n", "3:51: 'format' attribute parameter 2 is out of bounds"),
        // clang refuses, probe: illformed_noarg
        ("illformed_noarg.c", "#include <stdio.h>\n#include <stdlib.h>\nint g __attribute__((aligned(1, 2))) = 5;\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "3:22: 'aligned' attribute takes no more than 1 argument"),
        // clang refuses, probe: no_sanitize_local
        ("no_sanitize_local.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int v __attribute__((no_sanitize(\"address\"))) = 5; printf(\"%d\\n\", v); return 0; \}\n", "3:39: 'no_sanitize' attribute only applies to functions, Objective-C methods, and global variables"),
        // clang refuses, probe: nonnull_badidx
        ("nonnull_badidx.c", "#include <stdio.h>\n#include <stdlib.h>\nstatic int f(int *p) __attribute__((nonnull(5)));\nstatic int f(int *p) \{ return *p + 1; \}\nint main(void) \{ int x = 41; printf(\"%d\\n\", f(&x)); return 0; \}\n", "3:37: 'nonnull' attribute parameter 1 is out of bounds"),
        // clang refuses, probe: section_badarg
        ("section_badarg.c", "#include <stdio.h>\n#include <stdlib.h>\nint g __attribute__((section(3))) = 5;\nint main(void) \{ printf(\"%d\\n\", g); return 0; \}\n", "3:30: expected string literal as argument of 'section' attribute"),
        // clang refuses, probe: section_local
        ("section_local.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int v __attribute__((section(\"x\"))) = 5; printf(\"%d\\n\", v); return 0; \}\n", "3:39: 'section' attribute only applies to functions, global variables, Objective-C methods, and Objective-C properties"),
        // clang refuses, probe: tls_model_bad
        ("tls_model_bad.c", "#include <stdio.h>\n#include <stdlib.h>\n__thread int t __attribute__((tls_model(\"bogus\"))) = 4;\nint main(void) \{ printf(\"%d\\n\", t); return 0; \}\n", "3:41: tls_model must be \"global-dynamic\", \"local-dynamic\", \"initial-exec\" or \"local-exec\""),
        // clang refuses, probe: tls_model_nontls
        ("tls_model_nontls.c", "#include <stdio.h>\n#include <stdlib.h>\nint t __attribute__((tls_model(\"initial-exec\"))) = 4;\nint main(void) \{ printf(\"%d\\n\", t); return 0; \}\n", "3:22: 'tls_model' attribute only applies to thread-local variables"),
        // clang refuses, probe: unavailable_used
        ("unavailable_used.c", "#include <stdio.h>\n#include <stdlib.h>\nint g(void) __attribute__((unavailable));\nint main(void) \{ printf(\"%d\\n\", g()); return 0; \}\n", "4:33: 'g' is unavailable"),
        // clang refuses, probe: vector_size_bad
        ("vector_size_bad.c", "#include <stdio.h>\n#include <stdlib.h>\ntypedef int v3 __attribute__((vector_size(6)));\nint main(void) \{ printf(\"%d\\n\", (int)sizeof(v3)); return 0; \}\n", "3:31: vector size not an integral multiple of component size"),
        // clang refuses, probe: weak_def
        ("weak_def.c", "#include <stdio.h>\n#include <stdlib.h>\n__attribute__((weak)) static int f(int x) \{ return x + 1; \}\nint main(void) \{ printf(\"%d\\n\", f(41)); return 0; \}\n", "3:16: weak declaration cannot have internal linkage"),
        // clang refuses, probe: weak_local
        ("weak_local.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int v __attribute__((weak)) = 5; printf(\"%d\\n\", v); return 0; \}\n", "3:39: weak declaration cannot have internal linkage"),
        // clang refuses, probe: weakref_local
        ("weakref_local.c", "#include <stdio.h>\n#include <stdlib.h>\nint main(void) \{ int v __attribute__((weakref(\"x\"))) = 5; printf(\"%d\\n\", v); return 0; \}\n", "3:39: weakref declaration of 'v' must be in a global context")
    ]
    for (row in rows) {
        t |> equal(both_refuse(row._0, row._1), row._2)
    }
}

[test(description = "an object its `aligned`, its own or an `aligned` typedef's, places past what das places it at whose address the program takes - a global past 16 under `&`, an array, which decays, a block's array past its type's alignment and a `static` past 16, an aligned typedef's global past 16 and local past its type's - is refused at its name with the text Dumper A refuses it with, naming fix queue row 295: the converted program would print another address; an object of external linkage, whose address another unit may take, is refused by both; one of internal or no linkage whose address the program never takes converts through Dumper C where Dumper A refuses it, the named divergence (probes: audit p/mtu, p/ibloc, j2i_p30_aligned_global_addr, j2i_q17_aligned_global_arr, j2i_p15_aligned_local_addr, row292 typedef_over, no_address)", timeout = 600)]
def test_dumper_c_aligned_objects_refused(t : T?) {
    let tail = " (fix queue row 295) is not typed yet"
    let static_at = "a static object is placed at"
    let automatic_at = "an automatic object of its type is placed at"
    let rows = [
        ("j2i_p30.c", "#include <stdio.h>\n#include <stdint.h>\nchar c1 = 1;\nint big __attribute__((aligned(4096))) = 5;\nint main(void)\{ printf(\"%d %d\\n\", (int)((uintptr_t)&big % 4096), big + c1); return 0; \}\n", "4:5: `big`: an alignment of 4096 past the 16 {static_at}{tail}"),
        ("j2i_q17.c", "#include <stdio.h>\n#include <stdint.h>\nchar c0 = 1;\nlong arr[2] __attribute__((aligned(64))) = \{1, 2\};\nchar c1 = 2;\nint main(void)\{ printf(\"%d %ld\\n\", (int)((uintptr_t)arr % 64), arr[1] + c0 + c1); return 0; \}\n", "4:6: `arr`: an alignment of 64 past the 16 {static_at}{tail}"),
        ("j2i_p15.c", "#include <stdio.h>\n#include <stdint.h>\nint main(void)\{ char pad = 1; char buf[3] __attribute__((aligned(64))) = \{1,2,3\}; static char sb __attribute__((aligned(256)));\n  printf(\"%d %d %d\\n\", (int)((uintptr_t)buf % 64), (int)((uintptr_t)&sb % 256), pad + buf[2]); return 0; \}\n", "3:36: `buf`: an alignment of 64 past the 1 {automatic_at}{tail}"),
        ("r292_t64.c", "#include <stdio.h>\n#include <stdint.h>\ntypedef struct \{ char c[64]; \} T64 __attribute__((aligned(64)));\nchar c0 = 1;\nT64 v;\nint main(void)\{ printf(\"%d\\n\", (int)((uintptr_t)&v % 64) + c0); return 0; \}\n", "5:5: `v`: an alignment of 64 past the 16 {static_at}{tail}"),
        ("r292_t8_local.c", "#include <stdio.h>\n#include <stdint.h>\ntypedef struct \{ char c[8]; \} T8 __attribute__((aligned(8)));\nint main(void)\{ char pad = 1; T8 v; printf(\"%d\\n\", (int)((uintptr_t)&v % 8) + pad); return 0; \}\n", "4:34: `v`: an alignment of 8 past the 1 {automatic_at}{tail}"),
        // audit probes p/mtu and p/ibloc: an object of external linkage another unit may take the address of; a local of a bare `aligned` typedef
        ("r292_external.c", "int big __attribute__((aligned(64))) = 5;\nint main(void)\{ return big - 5; \}\n", "1:5: `big`: an alignment of 64 past the 16 {static_at}{tail}"),
        ("r292_bare_local.c", "#include <stdint.h>\ntypedef short IB __attribute__((aligned));\nint main(void)\{ IB l = 7; return (int)((uintptr_t)&l % 16) + l - 7; \}\n", "3:20: `l`: an alignment of 16 past the 2 {automatic_at}{tail}"),
        // the named divergence: Dumper A refuses at the declaration, Dumper C converts an object of internal or no linkage whose address nothing takes
        ("r292_no_address.c", "static int big __attribute__((aligned(64))) = 5;\ntypedef int I64 __attribute__((aligned(64)));\nint main(void)\{ I64 x = 2; return big + x - 7; \}\n", "")
    ]
    for (row in rows) {
        t |> equal(both_refuse(row._0, row._1), row._2)
        let a_error = dumper_a_error(row._0)
        t |> equal(a_error, empty(row._2) ? "1:12: `big`: an alignment of 64 past the 16 {static_at} (fix queue row 295) is not lowered yet" : replace(row._2, " is not typed yet", " is not lowered yet"), row._0)
    }
}

[test(description = "a compound literal its `aligned` typedef places past what das places it at - outside a function past 16, in a block past its type's alignment, as `&`, an array's decay, a member's address or decay or an element's address (a literal read only as a value, an element or member read through it, or in an unevaluated operand, converts: test_aligned_objects) - a parameter of a definition so placed by its own `aligned` (refused at the attribute) or an `aligned` typedef's, and an object whose type a `typeof` of an `aligned` typedef names - of the typedef's name, of a dereference of a pointer to it, through a typedef of the `typeof`, or of an expression whose type clang writes with it (a cast, a call, a comma, a conditional, a subscript, an assignment, a cast to a pointer to a `typeof`, unary `+` and `-`, an increment, a sum, a shift, a compound assignment, a long's sum with an int, pointer arithmetic, a sum or a conditional of a typedef and a typedef of it, or of two typedefs of one, a block's cast) - are refused by both dumpers at one place with one text naming fix queue row 295; an unnamed one neither refuses; a raised parameter whose address the body never takes converts through Dumper C where Dumper A refuses it, the named divergence (probes: row302-312 over_lit, over_par, over_typeof; row316 ov32_*; row292 r5_literals, r5_params; audit p/typeof8)", timeout = 600)]
def test_dumper_c_aligned_literals_params_typeof_refused(t : T?) {
    let static_at = "a static object is placed at (fix queue row 295) is not typed yet"
    let automatic_at = "an automatic object of its type is placed at (fix queue row 295) is not typed yet"
    let head = "#include <stdint.h>\ntypedef int I16 __attribute__((aligned(16)));\ntypedef int I32 __attribute__((aligned(32)));\ntypedef struct \{ char c[8]; \} T8 __attribute__((aligned(8)));\n"
    let main32 = "int main(void)\{ return (int)((uintptr_t)&v % 32); \}\n"
    let rows = [
        ("r302_file_literal.c", "{head}typedef int I64 __attribute__((aligned(64)));\nint *g = &(I64)\{1\};\nint main(void)\{ return (int)((uintptr_t)g % 64); \}\n", "6:11: a compound literal: an alignment of 64 past the 16 {static_at}", ""),
        ("r302_block_literal.c", "{head}int main(void)\{ int *p = &(I16)\{1\}; return (int)((uintptr_t)p % 16); \}\n", "5:27: a compound literal: an alignment of 16 past the 4 {automatic_at}", ""),
        ("r302_block_array.c", "{head}int main(void)\{ T8 *p = (T8[2])\{\{\{1\}\}\}; return (int)((uintptr_t)p % 8); \}\n", "5:25: a compound literal: an alignment of 8 past the 1 {automatic_at}", ""),
        ("r302_block_member_decay.c", "{head}typedef struct \{ char c[16]; \} T16 __attribute__((aligned(16)));\nint main(void)\{ char *p = (T16)\{\{1\}\}.c; return (int)((uintptr_t)p % 16); \}\n", "6:27: a compound literal: an alignment of 16 past the 1 {automatic_at}", ""),
        ("r302_block_member_addr.c", "{head}typedef struct \{ char c[16]; \} T16 __attribute__((aligned(16)));\nint main(void)\{ char *p = &(T16)\{\{1\}\}.c[0]; return (int)((uintptr_t)p % 16); \}\n", "6:28: a compound literal: an alignment of 16 past the 1 {automatic_at}", ""),
        ("r302_param_typedef.c", "{head}static int f(I16 v)\{ return (int)((uintptr_t)&v % 16); \}\nint main(void)\{ return f(1); \}\n", "5:18: `v`: an alignment of 16 past the 4 {automatic_at}", ""),
        ("r302_param_own.c", "{head}static int f(int v __attribute__((aligned(16))))\{ return (int)((uintptr_t)&v % 16); \}\nint main(void)\{ return f(1); \}\n", "5:35: `v`: an alignment of 16 past the 4 {automatic_at}", ""),
        ("r312_typeof_type.c", "{head}__typeof__(I32) v;\nint main(void)\{ return (int)((uintptr_t)&v % 32); \}\n", "5:17: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r312_typeof_deref.c", "{head}typedef struct \{ char c[32]; \} T32 __attribute__((aligned(32)));\nT32 *q;\nstatic __typeof__(*q) w;\nint main(void)\{ return (int)((uintptr_t)&w % 32); \}\n", "7:23: `w`: an alignment of 32 past the 16 {static_at}", ""),
        ("r312_typeof_typedef.c", "{head}typedef __typeof__(I32) TY;\nstatic TY v;\nint main(void)\{ return (int)((uintptr_t)&v % 32); \}\n", "6:11: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r312_typeof_local.c", "{head}int main(void)\{ __typeof__(I16) l = 1; return (int)((uintptr_t)&l % 16); \}\n", "5:33: `l`: an alignment of 16 past the 4 {automatic_at}", ""),
        // a `typeof` of an expression names the typedef its type is written with, as clang's type of it does
        ("r316_typeof_cast.c", "{head}static __typeof__((I32)0) v;\n{main32}", "5:27: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_call.c", "{head}I32 f(void);\nstatic __typeof__(f()) v;\n{main32}", "6:24: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_comma.c", "{head}I32 *q;\nstatic __typeof__((0, *q)) v;\n{main32}", "6:28: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_cond.c", "{head}I32 *q; int c;\nstatic __typeof__(c ? *q : *q) v;\n{main32}", "6:32: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_index.c", "{head}I32 *q;\nstatic __typeof__(q[0]) v;\n{main32}", "6:25: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_assign.c", "{head}I32 *q;\nstatic __typeof__((*q = 0)) v;\n{main32}", "6:29: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_typeof_cast.c", "{head}I32 *q;\nstatic __typeof__(*(__typeof__(*q) *)0) v;\n{main32}", "6:41: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_plus.c", "{head}I32 *q;\nstatic __typeof__(+*q) v;\n{main32}", "6:24: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_neg.c", "{head}I32 *q;\nstatic __typeof__(-*q) v;\n{main32}", "6:24: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_postinc.c", "{head}I32 *q;\nstatic __typeof__((*q)++) v;\n{main32}", "6:27: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_sum.c", "{head}I32 *q;\nstatic __typeof__(*q + *q) v;\n{main32}", "6:28: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_shift.c", "{head}I32 *q;\nstatic __typeof__(*q << 1) v;\n{main32}", "6:28: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_compound_assign.c", "{head}I32 *q;\nstatic __typeof__(*q += 1) v;\n{main32}", "6:28: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_long_sum.c", "{head}typedef long LN __attribute__((aligned(32)));\nLN *pl;\nstatic __typeof__(*pl + 1) v;\n{main32}", "7:28: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_pointer_sum.c", "{head}typedef char *PN __attribute__((aligned(32)));\nPN *pp;\nstatic __typeof__(*pp + 1) v;\n{main32}", "7:28: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_chain_sum12.c", "{head}typedef I32 A2;\ntypedef I32 A3;\nI32 *p1; A2 *p2; A3 *p3; int c;\nstatic __typeof__(*p1 + *p2) v;\n{main32}", "8:30: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_chain_cond12.c", "{head}typedef I32 A2;\ntypedef I32 A3;\nI32 *p1; A2 *p2; A3 *p3; int c;\nstatic __typeof__(c ? *p1 : *p2) v;\n{main32}", "8:34: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_chain_sum23.c", "{head}typedef I32 A2;\ntypedef I32 A3;\nI32 *p1; A2 *p2; A3 *p3; int c;\nstatic __typeof__(*p2 + *p3) v;\n{main32}", "8:30: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_typeof_chain_cond23.c", "{head}typedef I32 A2;\ntypedef I32 A3;\nI32 *p1; A2 *p2; A3 *p3; int c;\nstatic __typeof__(c ? *p2 : *p3) v;\n{main32}", "8:34: `v`: an alignment of 32 past the 16 {static_at}", ""),
        ("r316_block_element_addr.c", "{head}int main(void)\{ T8 *p = &(T8[2])\{\{\{1\}\},\{\{2\}\}\}[1]; return (int)((uintptr_t)p % 8); \}\n", "5:26: a compound literal: an alignment of 8 past the 1 {automatic_at}", ""),
        ("r316_typeof_cast_local.c", "{head}int main(void)\{ __typeof__((I16)0) l = 1; return (int)((uintptr_t)&l % 16); \}\n", "5:36: `l`: an alignment of 16 past the 4 {automatic_at}", ""),
        // the named divergence: Dumper A has no address analysis and refuses the parameter at its declaration
        ("r302_param_no_address.c", "{head}static int f(I16 v)\{ return v - 1; \}\nint main(void)\{ return f(1); \}\n", "", "5:18: `v`: an alignment of 16 past the 4 an automatic object of its type is placed at (fix queue row 295) is not lowered yet")
    ]
    for (row in rows) {
        t |> equal(both_refuse(row._0, row._1), row._2, row._0)
        t |> equal(dumper_a_error(row._0), empty(row._2) ? row._3 : replace(row._2, " is not typed yet", " is not lowered yet"), row._0)
    }
    // an unnamed parameter is no object anything addresses: neither dumper refuses it
    t |> equal(both_refuse("r302_param_unnamed.c", "{head}static int f(I16, int k)\{ return k; \}\nint main(void)\{ return f(1, 2); \}\n"), "A converts; C: ")
}

// the error Dumper A gives the unit `name` under the test folder, its path left out
def private dumper_a_error(name : string) : string {
    let path = path_join(test_temp_dir(), name)
    var d = new Dumper
    dump_tu(*d, path, target_lp64_linux(), default_clang(), DumpInputs())
    let error = replace(d.error, "{path}:", "")
    delete_tu(d.tu)
    unsafe {
        delete d
    }
    return error
}

[test(description = "attributes clang ignores at their site or that change nothing for a run - constructor, cleanup, naked and ms_struct on a variable, transparent_union on a struct, annotate, enum_extensibility, flag_enum, format_arg, gcc_struct, no_sanitize, noescape, overloadable, returns_twice, tls_model, unavailable, cold, noinline, always_inline, weak on a definition, section; the neighbours clang accepts of the attributes it rejects - aligned(1), a concatenated section, section, no_sanitize and tls_model on a block's static, weak and cleanup on a parameter, a weak typedef, format and nonnull indexes in bounds, fallthrough before a label, a `weakref` or `alias` the unit never names outside a `sizeof` operand, a shadowing block object or a redeclaration, an object in a section named by a C identifier, an object an `aligned` places past its type's alignment whose address the program never takes - pass through Dumper C, which prints what the native build prints", timeout = 600)]
def test_dumper_c_attributes_dropped(t : T?) {
    matches_native(t, "attributes")
}

[test(description = "a `weakref` an external function reads is refused at its name in a program of several units, whether another unit calls that function or not (probes: j2g_two_units, p.c and n.c), and in the unit converted alone, as compare's per-file path converts it (j2h_s4_per_file); a reference no run reaches refuses it too (j2e_wr_dead_read)", timeout = 600)]
def test_dumper_c_weakref_program_of_two(t : T?) {
    let top = get_full_file_name(path_join(test_temp_dir(), "weakref_two"))
    mkdir_rec(top)
    fwrite("{top}/p.c", "#include <stdio.h>\nstatic int v __attribute__((weakref(\"x\")));\nint h(void) \{ return &v != 0; \}\nint k(void);\nint main(void) \{ printf(\"%d\\n\", k()); return 0; \}\n")
    for (row in [("n.c", "int h(void);\nint k(void) \{ return h() + 42; \}\n"), ("m.c", "int k(void) \{ return 42; \}\n")]) {
        fwrite("{top}/{row._0}", row._1)
        let res <- convert_program(["{top}/p.c", "{top}/{row._0}"], "{top}/o_{row._0}", "linux", "", "", "", "", "main", "single", false, "", "", false, "", "", false, "", "", "c")
        t |> success(find(res.error, "p.c:2:29: the attribute 'weakref', which acts outside the C-IR, is not typed yet") >= 0, res.error)
    }
    let alone <- convert("{top}/p.c", "{top}/o_alone", "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(find(alone.error, "p.c:2:29: the attribute 'weakref', which acts outside the C-IR, is not typed yet") >= 0, alone.error)
    t |> equal(both_refuse("j2e_wr_dead_read.c", "#include <stdio.h>\nstatic int v __attribute__((weakref(\"x\")));\nint main(void) \{ if (0) printf(\"%d\\n\", v); printf(\"42\\n\"); return 0; \}\n"), "2:29: the attribute 'weakref', which acts outside the C-IR, is not typed yet")
}

[test(description = "`__FILE__` of a file an include folder under the program root resolves, the main file in a subfolder: its path under the root, as the build from the root with relative `-I` prints it, the folders absolute as compare's sidecars give them or beside a sidecar named relative; a header included by its absolute name keeps that name, both dumpers alike: no other path of the build machine left", timeout = 900)]
def test_file_macro_include_dirs(t : T?) {
    let root = "converter/tests/fixtures/p9_file_macro_dirs"
    let top = get_full_file_name(root)
    let dir = path_join(test_temp_dir(), "file_macro_dirs")
    mkdir_rec(dir)
    let native = native_run(default_clang(), ["-w", "-working-directory", top, "-Iinclude", "-Iup/lib"], "src/main.c", path_join(get_full_file_name(dir), "native"), 60.0)
    t |> success(native.built && native.rc == 0, native.output)
    t |> equal(native.output, "main src/main.c src/main.c\ncheck 2 > 1 at up/lib/unit.c:2\nunit up/lib/unit.c header include/check.h\ncheck 1 at src/main.c:10\n")
    let absolute = path_join(dir, "absolute.c2das")
    fwrite(absolute, "\{\"include_dirs\": [\"{top}/include\", \"{top}/up/lib\"], \"program_root\": \"{top}\"\}\n")
    for (sidecar in [absolute, path_join(root, "dirs.c2das")]) {
        let work = path_join(dir, "w{length(sidecar)}")
        let res <- convert(path_join(root, "src/main.c"), work, "linux", "", sidecar)
        t |> equal(res.ok, true, res.error)
        var out : string
        let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
        t |> equal(rc, 0, out)
        t |> equal(out, native.output, sidecar)
        for (machine in ["/root/", top, root]) {
            t |> equal(find(res.das_text, machine), -1, "{sidecar}: `{machine}` in the module")
        }
    }
    let abs_root = get_full_file_name(dir) + "/abs"
    mkdir_rec(path_join(abs_root, "src"))
    mkdir_rec(path_join(abs_root, "inc"))
    fwrite(path_join(abs_root, "inc/h.h"), "static const char *name(void) \{ return __FILE__; \}\n")
    fwrite(path_join(abs_root, "src/m.c"), "#include \"{abs_root}/inc/h.h\"\nint main(void) \{ return name()[0]; \}\n")
    let inputs = DumpInputs(program_root = abs_root)
    t |> equal(both_dumpers(path_join(abs_root, "src/m.c"), inputs), "")
    var d = new Dumper
    dump_tu(*d, path_join(abs_root, "src/m.c"), target_lp64_linux(), default_clang(), inputs)
    let cir = write_cir(d.tu)
    // `__FILE__`'s bytes: the name the program's own text gives, as the native build prints it
    let bytes = join([for (c in "{abs_root}/inc/h.h"); "{c}"], ", ")
    t |> success(find(cir, "\"bytes\": [{bytes}, 0]") >= 0, cir)
    delete_tu(d.tu)
    unsafe {
        delete d
    }
}

[test(description = "`__FILE__` of a file an include folder resolves is the name the build from the root gives it with the folders spelled as the sidecar spells them: `.`, a symlinked folder by its own name, `./inc`, `inc/`, `inc/../inc`, `inc/.`, the root itself reached through a symlink; a header outside the root adds no name, its macro expanding `__FILE__` in the program names the program's file; an absolute `#line` name stays as written", timeout = 900)]
def test_file_macro_roots(t : T?) {
    let root = "converter/tests/fixtures/p9_file_macro_roots"
    let top = get_full_file_name(root)
    let dir = path_join(test_temp_dir(), "file_macro_roots")
    mkdir_rec(dir)
    for (spelled, tag in ["inc", "./inc", "inc/", "inc/../inc", "inc/.", "lnk"], count()) {
        let native = native_run(default_clang(), ["-w", "-working-directory", top, "-I.", "-I{spelled}", "-I../p9_file_macro_roots_ext"], "src/main.c", path_join(get_full_file_name(dir), "native{tag}"), 60.0)
        t |> success(native.built && native.rc == 0, native.output)
        let x_name = spelled == "inc/" ? "inc/x.h" : "{spelled}/x.h"
        t |> equal(native.output, "src/main.c ./top.h {x_name} src/../include/check.h src/main.c\n", spelled)
        // the root as it is, and reached through a symlink to it
        for (base in [top, "{dir_name(top)}/p9_file_macro_roots_via"]) {
            let sidecar = path_join(dir, "s{tag}{length(base)}.c2das")
            fwrite(sidecar, "\{\"include_dirs\": [\"{base}/.\", \"{base}/{spelled}\", \"{base}/../p9_file_macro_roots_ext\"], \"program_root\": \"{base}\"\}\n")
            let work = path_join(dir, "w{tag}{length(base)}")
            let res <- convert("{base}/src/main.c", work, "linux", "", sidecar)
            t |> equal(res.ok, true, res.error)
            var out : string
            let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
            t |> equal(rc, 0, out)
            t |> equal(out, native.output, "{base} {spelled}")
        }
    }
    // a `#line` naming an absolute path under the root: the program's own text, kept as written
    let line_root = get_full_file_name(dir) + "/line"
    mkdir_rec(path_join(line_root, "src"))
    fwrite(path_join(line_root, "src/m.c"), "#include <stdio.h>\nint main(void) \{\n#line 50 \"{line_root}/src/ren.c\"\n    printf(\"%s %d\\n\", __FILE__, __LINE__);\n    return 0;\n\}\n")
    let native = native_run(default_clang(), ["-w", "-working-directory", line_root], "src/m.c", path_join(get_full_file_name(dir), "native_line"), 60.0)
    t |> equal(native.output, "{line_root}/src/ren.c 50\n")
    // the main file by a relative path, so no prefix of the map starts the absolute `#line` name
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    let c_path = "{up}{line_root}/src/m.c"
    let work = path_join(dir, "wline")
    let res <- convert(c_path, work, "linux", "", "", "", "", "", "", false, "", "", false, "", "", "a")
    t |> equal(res.ok, true, res.error)
    var out : string
    let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, 0, out)
    t |> equal(out, native.output, c_path)
}

// the output of `c_path` converted by `dumper` with `sidecar` ("" for the file's own) into `work`
// and run on interp, against `want`; the conversion's result
def private runs_as(t : T?; c_path, sidecar, dumper, work, want : string) : ConvertResult {
    var res <- convert(c_path, work, "linux", "", sidecar, "", "", "", "", false, "", "", false, "", "", dumper)
    t |> equal(res.ok, true, res.error)
    var out : string
    let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, 0, out)
    t |> equal(out, want, "{dumper} {c_path} {sidecar}")
    return <- res
}

// the output of `c_path` converted by `dumper` with `sidecar` ("" for the file's own) and run on
// interp, against `want`; no path of the build machine left in the module, nor the folder `work` lies in
def private runs_as_native(t : T?; c_path, sidecar, dumper, work, want : string) {
    let res <- runs_as(t, c_path, sidecar, dumper, work, want)
    for (machine in ["/root/", getcwd(), "{dir_name(get_full_file_name(work))}/"]) {
        t |> equal(find(res.das_text, machine), -1, "{dumper} {c_path} {sidecar}: `{machine}` in the module")
    }
}

[test(description = "`__FILE__` of a file an include folder resolves, the main file and the folders spelled through a symlink to the root: the name the build from the root gives it, the program root spelled as the real folder, or through the symlink with a trailing `.`, `lnk/x.h` for a symlinked folder", timeout = 900)]
def test_file_macro_roots_spelled(t : T?) {
    let top = get_full_file_name("converter/tests/fixtures/p9_file_macro_roots")
    let via = "{dir_name(top)}/p9_file_macro_roots_via"
    let dir = path_join(test_temp_dir(), "file_macro_roots_spelled")
    mkdir_rec(dir)
    let rows = [
        ("inc", top),
        ("lnk", "{via}/.")
    ]
    for (row, tag in rows, count()) {
        let native = native_run(default_clang(), ["-w", "-working-directory", top, "-I.", "-I{row._0}", "-I../p9_file_macro_roots_ext"], "src/main.c", path_join(get_full_file_name(dir), "native{tag}"), 60.0)
        t |> equal(native.output, "src/main.c ./top.h {row._0}/x.h src/../include/check.h src/main.c\n", row._0)
        let sidecar = path_join(dir, "s{tag}.c2das")
        fwrite(sidecar, "\{\"include_dirs\": [\"{via}/.\", \"{via}/{row._0}\", \"{via}/../p9_file_macro_roots_ext\"], \"program_root\": \"{row._1}\"\}\n")
        runs_as_native(t, "{via}/src/main.c", sidecar, "a", path_join(dir, "w{tag}"), native.output)
    }
}

[test(description = "the frontend names a header a main file `main.c` in its own folder includes as clang does: `__FILE__` in `h.h` is `./h.h`, the native build from that folder's", timeout = 600)]
def test_file_macro_bare_main(t : T?) {
    let dir = get_full_file_name(path_join(test_temp_dir(), "file_macro_bare_main"))
    mkdir_rec(dir)
    let files <- [
        ("main.c", "int puts(const char *s);\n#include \"h.h\"\nint main(void) \{ puts(header); return 0; \}\n"),
        ("h.h", "static const char *header = __FILE__;\n")
    ]
    var mem = new PpMemoryProvider()
    for (f in files) {
        fwrite(path_join(dir, f._0), f._1)
        mem->add(f._0, f._1)
    }
    let native = native_run(default_clang(), ["-w", "-working-directory", dir], "main.c", path_join(dir, "native"), 60.0)
    t |> equal(native.output, "./h.h\n")
    var pp : Preprocessor
    pp_expand_start(pp, mem, "main.c", array<string>(), array<string>(), 0l)
    var spellings : array<string>
    while (pp_next_token(pp)) {
        spellings |> push(pp_token_spelling(pp))
    }
    let at = find_index(spellings, "=")
    t |> equal(at >= 0 ? spellings[at + 1] : "", "\"{trim_suffix(native.output, "\n")}\"")
}

// the fixture p9_file_macro_moved copied into `top`: its C files and its include folder
def private copy_moved(top : string) {
    mkdir_rec(path_join(top, "inc"))
    for (name in ["main.c", "util.c", "one.c", "inc/check.h", "inc/force.h"]) {
        fwrite(path_join(top, name), fread(path_join("converter/tests/fixtures/p9_file_macro_moved", name)))
    }
}

// every file a conversion wrote into `out` but its C-IR (whose locations name the folder), by its
// name under `out`, then its text
def private written_text(out : string) : string {
    var names : array<string>
    dir_rec(out) $(name, is_dir) {
        if (!is_dir && !ends_with(name, ".json")) {
            names |> push(name)
        }
    }
    sort(names)
    return join([for (name in names); "{name}\n{fread(path_join(out, name))}"], "\n")
}

[test(description = "a program converted from two folders whose absolute paths differ in length gives byte-equal modules, every file of the source, source-cut and single layouts: `__FILE__` in a header and in the main file is named from the program root, so a string literal's array type and the unnamed records declared after it keep their `anon_<n>` numbers; the sidecar's include folder and forced include absolute; the main files given as `<root>//main.c` too; Dumper C alike over one file", timeout = 900)]
def test_file_macro_moved(t : T?) {
    let dir = get_full_file_name(test_temp_dir())
    var texts : array<string>
    texts |> reserve(2)
    for (top in [path_join(dir, "m"), path_join(dir, "moved_into_a_much_longer_folder_name")]) {
        copy_moved(top)
        let sidecar = path_join(top, "out.c2das")
        fwrite(sidecar, "\{\"include_dirs\": [\"{top}/inc\"], \"include_files\": [\"{top}/inc/force.h\"], \"program_root\": \"{top}\"\}\n")
        var inscope parts : array<string>
        parts |> reserve(8)
        for (layout in ["source", "source-cut", "single"]) {
            for (sep in ["/", "//"]) {
                let out = path_join(dir, "w{length(top)}{layout}{length(sep)}")
                let res <- convert_program([for (f in ["main.c", "util.c"]); "{top}{sep}{f}"], out, "linux", "", sidecar, "", "", "main", layout)
                t |> equal(res.ok, true, "{layout} {sep}: {res.error}")
                let written = written_text(out)
                t |> equal(find(written, "anon_") >= 0, true, written)
                parts |> push("{layout}\n{written}")
            }
        }
        for (sep in ["/", "//"]) {
            let one <- convert("{top}{sep}one.c", path_join(dir, "c{length(top)}{length(sep)}"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
            t |> equal(one.ok, true, "{sep}: {one.error}")
            parts |> push("c\n{one.das_text}")
        }
        texts |> push(join(parts, ""))
        t |> equal(find(texts[length(texts) - 1], dir), -1, "the test's folder in the modules")
    }
    t |> equal(texts[0], texts[1])
}

[test(description = "`__FILE__` of a file whose name starts with the main file's name, a sibling `m.c.h`, `m.c2`, `m.cc` or a folder `m.c.inc`, is the name the build from the root gives a file beside the main file (`./m.c.h`), both dumpers alike, the main file in the root or in a subfolder, given by a relative or an absolute path", timeout = 900)]
def test_file_macro_siblings(t : T?) {
    let root = "converter/tests/fixtures/p9_file_macro_siblings"
    let top = get_full_file_name(root)
    let dir = path_join(test_temp_dir(), "file_macro_siblings")
    mkdir_rec(dir)
    let native = native_run(default_clang(), ["-w", "-working-directory", top], "m.c", path_join(get_full_file_name(dir), "native"), 60.0)
    t |> equal(native.output, "main m.c 4\nsiblings ./m.c.h 8 ./m.c2 ./m.cc ./m.c.inc/x.h\n")
    let unit = native_run(default_clang(), ["-w", "-working-directory", top], "src/a.c", path_join(get_full_file_name(dir), "native_a"), 60.0)
    t |> equal(unit.output, "a src/a.c src/a.c.h 10\n")
    for (dumper in ["a", "c"]) {
        for (c_path in [path_join(root, "m.c"), "{top}/m.c"]) {
            runs_as_native(t, c_path, "", dumper, path_join(dir, "{dumper}{length(c_path)}"), native.output)
        }
        runs_as_native(t, path_join(root, "src/a.c"), "", dumper, path_join(dir, "{dumper}a"), unit.output)
    }
}

[test(description = "`__FILE__` of a sidecar's forced include, and of the header beside it, is the name `-include` gives it in the build from the root: `./f.h` for `f.h`, `././f.h` for `./f.h`, `./src/../f.h` for `src/../f.h`, and `./f.h` for the absolute path under the root, the main file given by an absolute or a relative path; Dumper A, Dumper C refusing forced includes", timeout = 900)]
def test_file_macro_forced_include(t : T?) {
    let root = "converter/tests/fixtures/p9_file_macro_siblings"
    let top = get_full_file_name(root)
    let dir = path_join(test_temp_dir(), "file_macro_forced")
    mkdir_rec(dir)
    let absolute = path_join(dir, "absolute.c2das")
    fwrite(absolute, "\{\"include_files\": [\"{top}/f.h\"], \"program_root\": \"{top}\"\}\n")
    let rows = [
        ("f.h", path_join(root, "force_plain.c2das"), "./f.h 6 ./f.h.in"),
        ("./f.h", path_join(root, "force_dot.c2das"), "././f.h 8 ././f.h.in"),
        ("src/../f.h", path_join(root, "force_up.c2das"), "./src/../f.h 13 ./src/../f.h.in"),
        ("f.h", "{top}/force_plain.c2das", "./f.h 6 ./f.h.in"),
        ("f.h", absolute, "./f.h 6 ./f.h.in")
    ]
    for (row, tag in rows, count()) {
        let native = native_run(default_clang(), ["-w", "-working-directory", top, "-include", row._0], "m.c", path_join(get_full_file_name(dir), "native{tag}"), 60.0)
        t |> equal(native.output, "main m.c 4\nsiblings ./m.c.h 8 ./m.c2 ./m.cc ./m.c.inc/x.h\nforced {row._2}\n", row._0)
        let c_path = starts_with(row._1, "/") ? "{top}/m.c" : path_join(root, "m.c")
        runs_as_native(t, c_path, row._1, "a", path_join(dir, "w{tag}"), native.output)
    }
    // the absolute row with the main file by a relative path: the forced include's own entry names it
    let native = native_run(default_clang(), ["-w", "-working-directory", top, "-include", "f.h"], "m.c", path_join(get_full_file_name(dir), "native_rel"), 60.0)
    t |> equal(native.output, "main m.c 4\nsiblings ./m.c.h 8 ./m.c2 ./m.cc ./m.c.inc/x.h\nforced ./f.h 6 ./f.h.in\n")
    runs_as_native(t, path_join(root, "m.c"), absolute, "a", path_join(dir, "wrel"), native.output)
}

[test(description = "`__FILE__` of a header a quote include finds beside a header whose path has `.` components keeps them as clang names it (`src/sub/./h3.h`, `src/./inc/../sub/./h5.h`), both dumpers alike with one C-IR; a `#pragma once` header and a guarded one reached by three spellings each are one file", timeout = 900)]
def test_file_macro_includer_dots(t : T?) {
    let root = "converter/tests/fixtures/p9_file_macro_dots"
    let top = get_full_file_name(root)
    let dir = path_join(test_temp_dir(), "file_macro_dots")
    mkdir_rec(dir)
    let native = native_run(default_clang(), ["-w", "-working-directory", top], "src/m.c", path_join(get_full_file_name(dir), "native"), 60.0)
    t |> equal(native.output, "m src/m.c\nh2 src/sub/./h2.h h3 src/sub/./h3.h\nh4 src/./inc/../sub/h4.h h5 src/./inc/../sub/./h5.h\nonce 1 src/inc/once.h guarded 1 src/sub/guarded.h\n")
    for (dumper in ["a", "c"]) {
        runs_as_native(t, path_join(root, "src/m.c"), "", dumper, path_join(dir, dumper), native.output)
        // the main file by its bare name from its own folder
        t |> equal(converted_in(t, "{top}/src", "m.c", "m.c2das", "{get_full_file_name(dir)}/bare{dumper}", "m", dumper), native.output, dumper)
    }
    t |> equal(both_dumpers(path_join(root, "src/m.c"), DumpInputs(program_root = root)), "")
}

[test(description = "`__FILE__` of a header a sidecar's forced include finds beside itself, in its folder or a subfolder of it, is the name the build from the root gives it under the forced include's folder as `-include` spells it (`./inner.h`, `././inner.h`, `./cfg/sub/deep.h`), the forced include given relative, `./`-prefixed, in a subfolder, by its absolute path under the root, or two in two folders, the main file by a relative or an absolute path; a header the program's text names by its absolute path in that folder keeps it; Dumper A, Dumper C refusing forced includes", timeout = 900)]
def test_file_macro_forced_folder(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/forced_folder"
    mkdir_rec("{top}/cfg/sub")
    mkdir_rec("{top}/src")
    let files <- [
        ("force.h", "#include <stdio.h>\n#include \"inner.h\"\nstatic void f1(void) \{ printf(\"1 %s %d\\n\", __FILE__, (int)sizeof(__FILE__)); \}\n"),
        ("inner.h", "static void f2(void) \{ printf(\"2 %s %d\\n\", __FILE__, (int)sizeof(__FILE__)); \}\n"),
        ("cfg/force.h", "#include <stdio.h>\n#include \"inner.h\"\n#include \"sub/deep.h\"\nstatic void c1(void) \{ printf(\"c1 %s %d\\n\", __FILE__, (int)sizeof(__FILE__)); \}\n"),
        ("cfg/inner.h", "static void c2(void) \{ printf(\"c2 %s %d\\n\", __FILE__, (int)sizeof(__FILE__)); \}\n"),
        ("cfg/sub/deep.h", "static void c3(void) \{ printf(\"c3 %s %d\\n\", __FILE__, (int)sizeof(__FILE__)); \}\n"),
        ("src/main.c", "#include <stdio.h>\n#ifdef ROOTF\n#define R1 f1(); f2();\n#else\n#define R1\n#endif\n#ifdef CFGF\n#define R2 c1(); c2(); c3();\n#else\n#define R2\n#endif\nint main(void) \{ printf(\"main %s %s\\n\", __FILE__, __BASE_FILE__); R1 R2 return 0; \}\n")
    ]
    for (f in files) {
        fwrite(path_join(top, f._0), f._1)
    }
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    let rows = [
        ("force.h", "\"force.h\"", "\"ROOTF\"", "main src/main.c src/main.c\n1 ./force.h 10\n2 ./inner.h 10\n"),
        ("./force.h", "\"./force.h\"", "\"ROOTF\"", "main src/main.c src/main.c\n1 ././force.h 12\n2 ././inner.h 12\n"),
        ("cfg/force.h", "\"cfg/force.h\"", "\"CFGF\"", "main src/main.c src/main.c\nc1 ./cfg/force.h 14\nc2 ./cfg/inner.h 14\nc3 ./cfg/sub/deep.h 17\n"),
        ("force.h", "\"{top}/force.h\"", "\"ROOTF\"", "main src/main.c src/main.c\n1 ./force.h 10\n2 ./inner.h 10\n"),
        ("force.h cfg/force.h", "\"force.h\", \"cfg/force.h\"", "\"ROOTF\", \"CFGF\"", "main src/main.c src/main.c\n1 ./force.h 10\n2 ./inner.h 10\nc1 ./cfg/force.h 14\nc2 ./cfg/inner.h 14\nc3 ./cfg/sub/deep.h 17\n")
    ]
    for (row, tag in rows, count()) {
        var inscope flags <- ["-w"]
        flags |> reserve(16)
        for (define in split(replace(row._2, "\"", ""), ", ")) {
            flags |> push("-D{define}")
        }
        for (file in split(row._0, " ")) {
            flags |> push("-include")
            flags |> push(file)
        }
        flags |> push("-working-directory")
        flags |> push(top)
        let native = native_run(default_clang(), flags, "src/main.c", "{top}/native{tag}", 60.0)
        t |> equal(native.output, row._3, row._1)
        let sidecar = "{top}/s{tag}.c2das"
        fwrite(sidecar, "\{\"include_files\": [{row._1}], \"defines\": [{row._2}], \"program_root\": \".\"\}\n")
        for (c_path in ["{top}/src/main.c", "{up}{top}/src/main.c"]) {
            runs_as_native(t, c_path, sidecar, "a", "{top}/w{tag}{length(c_path)}", native.output)
        }
    }
    // the program's own absolute name of a header beside the absolute forced include stays as written
    fwrite("{top}/other.h", "static const char *other = __FILE__;\n")
    fwrite("{top}/src/abs.c", "#include <stdio.h>\n#include \"{top}/other.h\"\nint main(void) \{ printf(\"%s\\n\", other); f2(); return 0; \}\n")
    let native = native_run(default_clang(), ["-w", "-working-directory", top, "-include", "force.h"], "src/abs.c", "{top}/native_abs", 60.0)
    t |> equal(native.output, "{top}/other.h\n2 ./inner.h 10\n")
    let sidecar = "{top}/abs.c2das"
    fwrite(sidecar, "\{\"include_files\": [\"{top}/force.h\"], \"program_root\": \"{top}\"\}\n")
    let res <- convert("{top}/src/abs.c", "{top}/wabs", "linux", "", sidecar, "", "", "", "", false, "", "", false, "", "", "a")
    t |> equal(res.ok, true, res.error)
    var out : string
    let rc = run_tier(res.das_path, "interp", "{top}/wabs", out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, 0, out)
    t |> equal(out, native.output)
}

[test(description = "a sidecar's forced include is found as clang's `-include` finds it, beside the sidecar first, then in the include folders in order, then among the own libc headers, and `__FILE__` of it and of the header beside it is the name the build from the root gives it (`inc/cfg.h`, `./inc/cfg.h` under `-I./inc`, `inc2/cfg.h` before `inc`, `./cfg.h` beside the root's own); the forced include given absolute in an include folder (compare's form) is named as that folder finds it, one given by its path from the root as `-include` spells it; Dumper A, Dumper C refusing forced includes", timeout = 900)]
def test_file_macro_forced_found(t : T?) {
    let base = get_full_file_name(test_temp_dir()) + "/forced_found"
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    let cfg = "#include <stdio.h>\n#include \"inner.h\"\nstatic void show(void) \{ printf(\"%s %s %d\\n\", WHO, __FILE__, (int)sizeof(__FILE__)); inner(); \}\n"
    let inner = "static void inner(void) \{ printf(\"inner %s %d\\n\", __FILE__, (int)sizeof(__FILE__)); \}\n"
    for (tree in ["dirs", "root"]) {
        let top = "{base}/{tree}"
        for (folder in ["", "inc", "inc2"]) {
            continue if (folder == "" && tree == "dirs")
            mkdir_rec("{top}/{folder}")
            fwrite(path_join("{top}/{folder}", "cfg.h"), "#define WHO \"{empty(folder) ? "root" : folder}\"\n{cfg}")
            fwrite(path_join("{top}/{folder}", "inner.h"), inner)
        }
        mkdir_rec("{top}/src")
        fwrite("{top}/src/main.c", "#include <stdio.h>\nint main(void) \{ printf(\"main %s %s\\n\", __FILE__, __BASE_FILE__); show(); return 0; \}\n")
    }
    // the native build's flags from the root, the sidecar's `include_files` and `include_dirs`, the output
    let rows = [
        ("dirs", "-include cfg.h -Iinc", "\"cfg.h\"", "\"inc\"", "inc inc/cfg.h 10\ninner inc/inner.h 12\n"),
        ("dirs", "-include cfg.h -I./inc", "\"cfg.h\"", "\"./inc\"", "inc ./inc/cfg.h 12\ninner ./inc/inner.h 14\n"),
        ("dirs", "-include cfg.h -Iinc2 -Iinc", "\"cfg.h\"", "\"inc2\", \"inc\"", "inc2 inc2/cfg.h 11\ninner inc2/inner.h 13\n"),
        ("dirs", "-include inc/cfg.h -Iinc", "\"inc/cfg.h\"", "\"inc\"", "inc ./inc/cfg.h 12\ninner ./inc/inner.h 14\n"),
        ("dirs", "-include cfg.h -Iinc", "\"{base}/dirs/inc/cfg.h\"", "\"{base}/dirs/inc\"", "inc inc/cfg.h 10\ninner inc/inner.h 12\n"),
        ("dirs", "-include stdint.h -include cfg.h -Iinc", "\"stdint.h\", \"cfg.h\"", "\"inc\"", "inc inc/cfg.h 10\ninner inc/inner.h 12\n"),
        ("root", "-include cfg.h -Iinc", "\"cfg.h\"", "\"inc\"", "root ./cfg.h 8\ninner ./inner.h 10\n")
    ]
    for (row, tag in rows, count()) {
        let top = "{base}/{row._0}"
        var inscope flags <- ["-w", "-working-directory", top]
        flags |> push_from(split(row._1, " "))
        let native = native_run(default_clang(), flags, "src/main.c", "{top}/native{tag}", 60.0)
        t |> equal(native.output, "main src/main.c src/main.c\n{row._4}", row._1)
        let sidecar = "{top}/s{tag}.c2das"
        fwrite(sidecar, "\{\"include_files\": [{row._2}], \"include_dirs\": [{row._3}], \"program_root\": \".\"\}\n")
        for (c_path in ["{top}/src/main.c", "{up}{top}/src/main.c"]) {
            runs_as_native(t, c_path, sidecar, "a", "{top}/w{tag}{length(c_path)}", native.output)
        }
    }
}

[test(description = "`__BASE_FILE__` is the main file's presumed name, as clang walks the include stack: its `#line` or line-marker name in the main file, its name at the `#include` in a header (a header's own `#line` aside), the name before a flag-1 line marker inside the file it opens; `__FILE__` follows each `#line`; both dumpers alike with one C-IR", timeout = 900)]
def test_file_macro_base_after_line(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/base_after_line"
    mkdir_rec(top)
    let files <- [
        ("main.c", "#include <stdio.h>\n#include \"a.h\"\n#line 7 \"other.c\"\n#include \"b.h\"\nstatic void m1(void) \{ printf(\"m1 %s %s %d\\n\", __FILE__, __BASE_FILE__, (int)sizeof(__BASE_FILE__)); \}\n# 30 \"./dot/./y.c\"\nstatic void m2(void) \{ printf(\"m2 %s %s\\n\", __FILE__, __BASE_FILE__); \}\nint run2(void);\nint main(void) \{ a(); m1(); b(); m2(); return run2(); \}\n# 1 \"virt.h\" 1\nstatic void v(void) \{ printf(\"v %s %s\\n\", __FILE__, __BASE_FILE__); \}\n# 40 \"y2.c\" 2\nstatic void m3(void) \{ printf(\"m3 %s %s\\n\", __FILE__, __BASE_FILE__); v(); \}\nint run2(void) \{ m3(); return 0; \}\n"),
        ("a.h", "static void a0(void) \{ printf(\"a0 %s %s\\n\", __FILE__, __BASE_FILE__); \}\n#line 5 \"renamed.h\"\nstatic void a(void) \{ a0(); printf(\"a1 %s %s\\n\", __FILE__, __BASE_FILE__); \}\n"),
        ("b.h", "static void b(void) \{ printf(\"b %s %s\\n\", __FILE__, __BASE_FILE__); \}\n")
    ]
    for (f in files) {
        fwrite(path_join(top, f._0), f._1)
    }
    let native = native_run(default_clang(), ["-w", "-working-directory", top], "main.c", "{top}/native", 60.0)
    t |> equal(native.output, "a0 ./a.h main.c\na1 renamed.h main.c\nm1 other.c other.c 8\nb ./b.h other.c\nm2 ./dot/./y.c ./dot/./y.c\nm3 y2.c y2.c\nv virt.h ./dot/./y.c\n")
    for (dumper in ["a", "c"]) {
        runs_as_native(t, "{top}/main.c", "", dumper, "{top}/w{dumper}", native.output)
    }
    t |> equal(both_dumpers("{top}/main.c", DumpInputs()), "")
}

[test(description = "`__FILE__` and `__BASE_FILE__` of a main file whose path has a `.` or `..` component (`./src/m.c`, `src/./m.c`, `src/../src/m.c`), and of a header beside it, are the names the build from the root gives them, the components kept, the main file given by a relative or an absolute path, both dumpers alike with one C-IR", timeout = 900)]
def test_file_macro_main_dots(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/main_dots"
    mkdir_rec("{top}/src")
    fwrite("{top}/src/m.c", "#include <stdio.h>\n#include \"h.h\"\nint main(void) \{ printf(\"main %s %d %s\\n\", __FILE__, (int)sizeof(__FILE__), __BASE_FILE__); h(); return 0; \}\n")
    fwrite("{top}/src/h.h", "static void h(void) \{ printf(\"h %s %d %s\\n\", __FILE__, (int)sizeof(__FILE__), __BASE_FILE__); \}\n")
    let sidecar = "{top}/root.c2das"
    fwrite(sidecar, "\{\"program_root\": \"{top}\"\}\n")
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    for (spelled, tag in ["./src/m.c", "src/./m.c", "src/../src/m.c"], count()) {
        let native = native_run(default_clang(), ["-w", "-working-directory", top], spelled, "{top}/native{tag}", 60.0)
        let size = length(spelled) + 1
        t |> equal(native.output, "main {spelled} {size} {spelled}\nh {dir_name(spelled)}/h.h {size} {spelled}\n")
        for (dumper in ["a", "c"]) {
            for (c_path in ["{top}/{spelled}", "{up}{top}/{spelled}"]) {
                runs_as_native(t, c_path, sidecar, dumper, "{top}/w{dumper}{tag}{length(c_path)}", native.output)
                t |> equal(both_dumpers(c_path, DumpInputs(program_root = top)), "", c_path)
            }
        }
    }
}

[test(description = "Dumper A runs clang as the program's own build runs, from the root with every path spelled from it, so `__FILE__` names what the native build names: the main file and the include folders given absolute keep a `#line` name and an `#include` written absolute as written; a header a main file in the root includes as `inc/x.h`, `inc` also an include folder, is `./inc/x.h`; a header `m.c=x.h` beside the main file `m.c` is `./m.c=x.h`, both dumpers alike; Dumper C keeps an absolute `#line` name and a relative one as written", timeout = 900)]
def test_file_macro_from_root(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/from_root"
    mkdir_rec("{top}/o1/src")
    mkdir_rec("{top}/o1/inc")
    mkdir_rec("{top}/o1/include")
    mkdir_rec("{top}/o2/inc")
    mkdir_rec("{top}/eq")
    let files <- [
        ("o1/top.h", "static const char *top(void) \{ return __FILE__; \}\n"),
        ("o1/inc/x.h", "static const char *x(void) \{ return __FILE__; \}\n"),
        ("o1/include/check.h", "static const char *chk(void) \{ return __FILE__; \}\n"),
        ("o1/inc/abs.h", "static const char *ab(void) \{ return __FILE__; \}\n"),
        ("o1/src/m.c", "#include <stdio.h>\n#include \"top.h\"\n#include \"x.h\"\n#include \"../include/check.h\"\n#include \"{top}/o1/inc/abs.h\"\nint main(void) \{ printf(\"%s %s %s %s %s\\n\", __FILE__, top(), x(), chk(), ab());\n#line 50 \"{top}/o1/src/ren.c\"\nprintf(\"%s %d\\n\", __FILE__, __LINE__);\n#line 70 \"other.c\"\nprintf(\"%s %d\\n\", __FILE__, __LINE__); return 0; \}\n"),
        ("o1/abs.c2das", "\{\"include_dirs\": [\"{top}/o1\", \"{top}/o1/inc\"], \"program_root\": \"{top}/o1\"\}\n"),
        ("o2/inc/x.h", "static const char *x(void) \{ return __FILE__; \}\n"),
        ("o2/main.c", "#include <stdio.h>\n#include \"inc/x.h\"\nint main(void) \{ printf(\"%s %s\\n\", __FILE__, x()); return 0; \}\n"),
        ("o2/side.c2das", "\{\"include_dirs\": [\"inc\"], \"program_root\": \".\"\}\n"),
        ("eq/m.c=x.h", "static void show(void) \{ printf(\"eq %s\\n\", __FILE__); \}\n"),
        ("eq/m.c", "#include <stdio.h>\n#include \"m.c=x.h\"\nint main(void) \{ printf(\"main %s\\n\", __FILE__); show(); return 0; \}\n")
    ]
    for (f in files) {
        fwrite(path_join(top, f._0), f._1)
    }
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    // O1: the folders and the main file absolute; the absolute `#include` and `#line` names stay
    let o1 = native_run(default_clang(), ["-w", "-working-directory", "{top}/o1", "-I.", "-Iinc"], "src/m.c", "{top}/native_o1", 60.0)
    t |> equal(o1.output, "src/m.c ./top.h inc/x.h src/../include/check.h {top}/o1/inc/abs.h\n{top}/o1/src/ren.c 50\nother.c 70\n")
    runs_as(t, "{top}/o1/src/m.c", "{top}/o1/abs.c2das", "a", "{top}/wo1", o1.output)
    // a main file whose folder is the root, no sidecar: both dumpers
    fwrite("{top}/o1/src/line.c", "#include <stdio.h>\nint main(void) \{ printf(\"%s\\n\", __FILE__);\n#line 50 \"{top}/o1/src/ren.c\"\nprintf(\"%s %d\\n\", __FILE__, __LINE__);\n#line 70 \"other.c\"\nprintf(\"%s %d\\n\", __FILE__, __LINE__); return 0; \}\n")
    let line = native_run(default_clang(), ["-w", "-working-directory", "{top}/o1/src"], "line.c", "{top}/native_line", 60.0)
    t |> equal(line.output, "line.c\n{top}/o1/src/ren.c 50\nother.c 70\n")
    for (dumper in ["a", "c"]) {
        for (c_path in ["{top}/o1/src/line.c", "{up}{top}/o1/src/line.c"]) {
            runs_as(t, c_path, "", dumper, "{top}/wline{dumper}{length(c_path)}", line.output)
        }
    }
    // O2: a main file in the root includes `inc/x.h`, `inc` also an include folder
    let o2 = native_run(default_clang(), ["-w", "-working-directory", "{top}/o2", "-Iinc"], "main.c", "{top}/native_o2", 60.0)
    t |> equal(o2.output, "main.c ./inc/x.h\n")
    for (c_path in ["{top}/o2/main.c", "{up}{top}/o2/main.c"]) {
        runs_as_native(t, c_path, "{top}/o2/side.c2das", "a", "{top}/wo2{length(c_path)}", o2.output)
    }
    // `=`: a header whose name adds `=x.h` to the main file's
    let eq = native_run(default_clang(), ["-w", "-working-directory", "{top}/eq"], "m.c", "{top}/native_eq", 60.0)
    t |> equal(eq.output, "main m.c\neq ./m.c=x.h\n")
    for (dumper in ["a", "c"]) {
        for (c_path in ["{top}/eq/m.c", "{up}{top}/eq/m.c"]) {
            runs_as_native(t, c_path, "", dumper, "{top}/weq{dumper}{length(c_path)}", eq.output)
        }
    }
    t |> equal(both_dumpers("{top}/eq/m.c", DumpInputs()), "")
    t |> equal(both_dumpers("{top}/o1/src/line.c", DumpInputs()), "")
}

[test(description = "clang's own error text names a file by the path the converter was given, as the dumper's own refusals do: libclang's first error in a header two folders deep and in the main file, the layout guard's quoted error in a header and in the main file, a clang child's diagnostics with their include stack; the main file and the sidecar given relative and absolute; every named path exists as given", timeout = 900)]
def test_clang_text_names(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/clang_text"
    mkdir_rec("{top}/inc")
    mkdir_rec("{top}/src")
    let files <- [
        ("inc/mid.h", "#include \"bad.h\"\n"),
        ("inc/bad.h", "static int broken(void) \{ return undeclared_name; \}\n"),
        ("inc/arm.h", "#ifdef __clang__\n#error the clang arm\n#else\nstruct late \{ int v; \};\n#endif\n"),
        ("src/b.c", "#include \"mid.h\"\nint main(void) \{ return 0; \}\n"),
        ("src/c.c", "int main(void) \{ return missing_x; \}\n"),
        ("src/g.c", "#include \"arm.h\"\nint main(void) \{ return 0; \}\n"),
        ("src/h.c", "#ifdef __clang__\n#error the clang arm\n#else\nstruct late \{ int v; \};\n#endif\nint main(void) \{ return 0; \}\n"),
        ("p.c2das", "\{\"include_dirs\": [\"inc\"], \"program_root\": \".\"\}\n")
    ]
    for (f in files) {
        fwrite(path_join(top, f._0), f._1)
    }
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    for (given in [top, "{up}{top}"]) {
        var inscope rows = [
            ("b.c", "{given}/inc/bad.h", "libclang: {given}/inc/bad.h:1:34: error: use of undeclared identifier 'undeclared_name'"),
            ("c.c", "{given}/src/c.c", "libclang: {given}/src/c.c:1:25: error: use of undeclared identifier 'missing_x'"),
            ("g.c", "{given}/inc/arm.h", "(that pass met an error: {given}/inc/arm.h:2:2: error: the clang arm)"),
            ("h.c", "{given}/src/h.c", "(that pass met an error: {given}/src/h.c:2:2: error: the clang arm)")
        ]
        for (row in rows) {
            // clang refuses each unit: an undeclared name, or an `#error` under clang's own macros
            let res <- convert("{given}/src/{row._0}", "{top}/w{length(given)}{row._0}", "linux", "", "{given}/p.c2das")
            t |> equal(res.ok, false, row._0)
            t |> success(find(res.error, row._2) >= 0, "{row._2}\n{res.error}")
            t |> success(stat(row._1).is_reg, row._1)
        }
        // a clang child run from the root as the dump runs it: each diagnostic and include-stack line
        var d = new Dumper
        dump_tu(*d, "{given}/src/b.c", target_lp64_linux(), default_clang(), DumpInputs(include_dirs <- ["{given}/inc"], program_root = "{given}/."))
        var out : string
        let rc = run_and_capture([default_clang(), "-fsyntax-only", "-working-directory", top, "-Iinc", "src/b.c"], out, 60.0)
        t |> success(rc != 0, out)
        let text = clang_text(d.clang_names, out)
        for (line in ["In file included from {given}/src/b.c:1:", "In file included from {given}/inc/mid.h:1:", "{given}/inc/bad.h:1:34: error: use of undeclared identifier 'undeclared_name'"]) {
            t |> success(find(text, "{line}\n") >= 0, "{line}\n{text}")
        }
        t |> success(find(out, "In file included from src/b.c:1:\n") >= 0, out)
        unsafe {
            delete d
        }
    }
}

[test(description = "libclang's first error is placed as clang's own text places it, its file named as clang's text names it given the paths the converter was given: a macro's expansion place for a sidecar define and for a header's macro, a `#line` name and line as written (the file's own name too), the `<command line>` line of a sidecar define counted as the native build counts it, a forced include and a header it includes `./`-prefixed, a header an include folder `./inc` finds; the `fatal error` word and the `[-W...]` option kept", timeout = 900)]
def test_clang_text_places(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/clang_places"
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    // the folder, its main file, the sidecar's entries, the native flags (`@` where the folder goes),
    // clang's text from the folder
    let rows = [
        ("define", "int main(void) \{ int a = X; return a; \}\n", "\"defines\": [\"X=)\"], ", "-DX=)", "main.c:1:26: error: expected expression"),
        ("header", "#include \"h.h\"\nint main(void) \{ int a = BAD; return a; \}\n", "", "-w", "main.c:2:26: error: expected expression"),
        ("line", "#line 100 \"gen.c\"\nint main(void) \{ return missing_y; \}\n", "", "-w", "gen.c:100:25: error: use of undeclared identifier 'missing_y'"),
        ("own", "int main(void) \{\n#line 5 \"main.c\"\nreturn missing_z; \}\n", "", "-w", "main.c:5:8: error: use of undeclared identifier 'missing_z'"),
        ("option", "int main(void) \{ return foo(); \}\n", "", "-w", "main.c:1:25: error: call to undeclared function 'foo'; ISO C99 and later do not support implicit function declarations [-Wimplicit-function-declaration]"),
        ("fatal", "#include \"nope.h\"\nint main(void) \{ return 0; \}\n", "", "-w", "main.c:1:10: fatal error: 'nope.h' file not found"),
        ("command", "int main(void) \{ return 0; \}\n", "\"defines\": [\"F(a,a)=1\"], ", "-DF(a,a)=1", "<command line>:1:13: error: duplicate macro parameter name 'a'"),
        ("forced", "int main(void) \{ return 0; \}\n", "\"include_files\": [\"cfg/bad.h\"], ", "-w -include @cfg/bad.h", "./cfg/bad.h:1:16: error: use of undeclared identifier 'undeclared_in_cfg'"),
        ("forced_header", "int main(void) \{ return 0; \}\n", "\"include_files\": [\"cfg/inc.h\"], ", "-w -include @cfg/inc.h", "./cfg/bad.h:1:16: error: use of undeclared identifier 'undeclared_in_cfg'"),
        ("dot_folder", "#include \"x.h\"\nint main(void) \{ return 0; \}\n", "\"include_dirs\": [\"./inc\"], ", "-w -I@./inc", "./inc/x.h:1:16: error: use of undeclared identifier 'undeclared_in_inc'"),
        ("plain", "#include \"inc/x.h\"\nint main(void) \{ return 0; \}\n", "", "-w", "inc/x.h:1:16: error: use of undeclared identifier 'undeclared_in_inc'")
    ]
    for (row in rows) {
        let dir = "{top}/{row._0}"
        mkdir_rec("{dir}/cfg")
        mkdir_rec("{dir}/inc")
        fwrite("{dir}/main.c", row._1)
        fwrite("{dir}/h.h", "#define BAD )\n")
        fwrite("{dir}/cfg/bad.h", "static int z = undeclared_in_cfg;\n")
        fwrite("{dir}/cfg/inc.h", "#include \"bad.h\"\n")
        fwrite("{dir}/inc/x.h", "static int x = undeclared_in_inc;\n")
        fwrite("{dir}/p.c2das", "\{{row._2}\"program_root\": \".\"\}\n")
        var out : string
        var inscope native <- [default_clang(), "-fsyntax-only", "-working-directory", dir]
        native |> push_from([for (flag in split(row._3, " ")); replace(flag, "@", "")], ["main.c"])
        let rc = run_and_capture(native, out, 60.0)
        t |> success(rc != 0 && find(out, "{row._4}\n") >= 0, "{row._0}\n{out}")
        for (given in [dir, "{up}{dir}"]) {
            // clang's text given the converter's paths
            var inscope own <- [default_clang(), "-fsyntax-only"]
            own |> push_from([for (flag in split(row._3, " ")); replace(flag, "@", "{given}/")], ["{given}/main.c"])
            var given_out : string
            let own_rc = run_and_capture(own, given_out, 60.0)
            t |> success(own_rc != 0, given_out)
            var inscope lines <- [for (line in split(given_out, "\n")); line; where find(line, "error: ") >= 0]
            t |> success(!empty(lines), given_out)
            let res <- convert("{given}/main.c", "{dir}/w{length(given)}", "linux", "", "{given}/p.c2das")
            // clang refuses the unit, so the converter does
            t |> equal(res.ok, false, row._0)
            let text = "libclang: {!empty(lines) ? lines[0] : "?"}\n"
            t |> success(find("{res.error}\n", text) >= 0, "{text}{res.error}")
            continue if (!starts_with(row._3, "-w -"))
            // a clang child run from the root names each file as clang given the converter's paths
            var d = new Dumper
            var inputs <- DumpInputs(program_root = "{given}/.")
            if (row._0 == "dot_folder") {
                inputs.include_dirs |> push("{given}/./inc")
            } else {
                inputs.include_files |> push("{given}/{slice(row._3, length("-w -include @"))}")
            }
            dump_tu(*d, "{given}/main.c", target_lp64_linux(), default_clang(), inputs)
            var child : string
            let child_rc = run_and_capture(native, child, 60.0)
            t |> success(child_rc != 0, child)
            t |> equal(clang_text(d.clang_names, child), given_out, row._0)
            unsafe {
                delete d
            }
        }
    }
}

[test(description = "a forced include an include folder outside the root finds (`-include f.h -I../ext/inc`) is given to clang as the native build from the root finds it, that folder listed twice in `include_dirs` once named: the module runs as the native build", timeout = 900)]
def test_file_macro_folder_outside_root(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/outside_root"
    mkdir_rec("{top}/ext/inc")
    mkdir_rec("{top}/r/src")
    fwrite("{top}/ext/inc/f.h", "#define FV 7\n")
    fwrite("{top}/ext/inc/x.h", "#define XV 5\n")
    fwrite("{top}/r/src/m.c", "#include <stdio.h>\n#include \"x.h\"\nint main(void) \{ printf(\"%s %d %d %d\\n\", __FILE__, (int)sizeof(__FILE__), FV, XV); return 0; \}\n")
    fwrite("{top}/r/p.c2das", "\{\"include_dirs\": [\"../ext/inc\", \"../ext/inc\"], \"include_files\": [\"f.h\"], \"program_root\": \".\"\}\n")
    let native = native_run(default_clang(), ["-w", "-working-directory", "{top}/r", "-include", "f.h", "-I../ext/inc", "-I../ext/inc"], "src/m.c", "{top}/native", 60.0)
    t |> equal(native.output, "src/m.c 8 7 5\n")
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    for (c_path in ["{top}/r/src/m.c", "{up}{top}/r/src/m.c"]) {
        runs_as_native(t, c_path, "{top}/r/p.c2das", "a", "{top}/w{length(c_path)}", native.output)
    }
}

[test(description = "a `#line` name with the text of the main file's own path, absolute as the converter was given it or as the root spells it, stays as written: `__FILE__` is the native build's from the root, both dumpers alike with one C-IR", timeout = 900)]
def test_file_macro_line_own_path(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/line_own_path"
    mkdir_rec("{top}/src")
    fwrite("{top}/src/m.c", "#include <stdio.h>\nint main(void) \{ printf(\"%s\\n\", __FILE__);\n#line 5 \"{top}/src/m.c\"\nprintf(\"%s %d\\n\", __FILE__, __LINE__);\n#line 9 \"src/m.c\"\nprintf(\"%s %d\\n\", __FILE__, __LINE__); return 0; \}\n")
    let sidecar = "{top}/root.c2das"
    fwrite(sidecar, "\{\"program_root\": \"{top}\"\}\n")
    let native = native_run(default_clang(), ["-w", "-working-directory", top], "src/m.c", "{top}/native", 60.0)
    t |> equal(native.output, "src/m.c\n{top}/src/m.c 5\nsrc/m.c 9\n")
    // the program's own `#line` writes the machine path, so the module holds it
    for (dumper in ["a", "c"]) {
        runs_as(t, "{top}/src/m.c", sidecar, dumper, "{top}/w{dumper}", native.output)
    }
    t |> equal(both_dumpers("{top}/src/m.c", DumpInputs(program_root = top)), "")
}

[test(description = "a case label whose `__builtin_constant_p` sits under a builtin folds over the unit's preprocessed text holding `sizeof(__FILE__)`, the main file given relative from a folder other than the root: the label is the native build's", timeout = 900)]
def test_file_macro_case_refold(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/case_refold"
    mkdir_rec("{top}/src")
    fwrite("{top}/src/m.c", "#include <stdio.h>\nint main(void) \{ int n = 2 + (int)sizeof(__FILE__);\nswitch (n) \{ case __builtin_popcount(__builtin_constant_p(n) + 6) + (int)sizeof(__FILE__): printf(\"hit %s %d\\n\", __FILE__, n); break; default: printf(\"miss %d\\n\", n); \}\nreturn 0; \}\n")
    let sidecar = "{top}/root.c2das"
    fwrite(sidecar, "\{\"program_root\": \"{top}\"\}\n")
    let native = native_run(default_clang(), ["-w", "-working-directory", top], "src/m.c", "{top}/native", 60.0)
    t |> equal(native.output, "hit src/m.c 10\n")
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    runs_as_native(t, "{up}{top}/src/m.c", sidecar, "a", "{top}/w", native.output)
}

[test(description = "an unnamed struct and an unnamed enum in a header an include folder finds, clang's `(unnamed at <file>:<line>:<col>)` read as the converter names the file: the module runs as the native build from the root, the main file given relative and absolute", timeout = 900)]
def test_file_macro_unnamed_through_folder(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/unnamed_folder"
    mkdir_rec("{top}/inc")
    mkdir_rec("{top}/src")
    fwrite("{top}/inc/u.h", "static struct \{ int w; const char *f; \} shape = \{ 3, __FILE__ \};\nstatic enum \{ U_ONE = 1, U_TWO \} pick = U_TWO;\n")
    fwrite("{top}/src/m.c", "#include <stdio.h>\n#include \"u.h\"\nint main(void) \{ printf(\"%s %d %s %d\\n\", __FILE__, shape.w, shape.f, (int)pick); return 0; \}\n")
    fwrite("{top}/p.c2das", "\{\"include_dirs\": [\"inc\"], \"program_root\": \".\"\}\n")
    let native = native_run(default_clang(), ["-w", "-working-directory", top, "-Iinc"], "src/m.c", "{top}/native", 60.0)
    t |> equal(native.output, "src/m.c 3 inc/u.h 2\n")
    let up = join([for (part in split(getcwd(), "/")); ".."; where !empty(part)], "/")
    for (c_path in ["{top}/src/m.c", "{up}{top}/src/m.c"]) {
        runs_as_native(t, c_path, "{top}/p.c2das", "a", "{top}/w{length(c_path)}", native.output)
    }
    // the C-IR's spelling of the unnamed enum names the header as its own place does (the struct is
    // spelled through its owner `shape`)
    var d = new Dumper
    dump_tu(*d, "{top}/src/m.c", target_lp64_linux(), default_clang(), DumpInputs(include_dirs <- ["{top}/inc"], program_root = top))
    t |> equal(d.error, "")
    let cir = write_cir(d.tu)
    t |> success(find(cir, "unnamed at {top}/inc/u.h:2:8)") >= 0, cir)
    t |> equal(find(cir, " at inc/u.h"), -1)
    unsafe {
        delete d
    }
    // the header in two units of one program
    fwrite("{top}/src/n.c", "#include \"u.h\"\nconst char *nf(void) \{ return shape.f; \}\nint np(void) \{ return (int)pick + shape.w; \}\n")
    fwrite("{top}/src/p.c", "#include <stdio.h>\n#include \"u.h\"\nconst char *nf(void);\nint np(void);\nint main(void) \{ printf(\"%s %s %d %d\\n\", shape.f, nf(), np(), (int)pick); return 0; \}\n")
    let two = native_run(default_clang(), ["-w", "-working-directory", top, "-Iinc", "src/n.c"], "src/p.c", "{top}/native_two", 60.0)
    t |> equal(two.output, "inc/u.h inc/u.h 5 2\n")
    for (c_path in ["{top}/src", "{up}{top}/src"]) {
        let res <- convert_program(["{c_path}/p.c", "{c_path}/n.c"], "{top}/two{length(c_path)}", "linux", "", "{top}/p.c2das", "", "", "main", "single")
        t |> equal(res.ok, true, res.error)
        var out : string
        let rc = run_tier(res.das_path, "interp", "{top}/two{length(c_path)}", out, CONVERTED_MODULES, 600.0)
        t |> equal(rc, 0, out)
        t |> equal(out, two.output, c_path)
    }
}

// the output on interp of `c_path` converted by main.das's `dumper` run in the folder `cwd` with the
// sidecar `sidecar`, both as spelled there, into `work`, its module `<stem>.das`
def private converted_in(t : T?; cwd, c_path, sidecar, work, stem : string; dumper : string = "a") : string {
    var argv <- ["bash", "-c", "cd \"$1\" && shift && exec \"$@\"", "conv", cwd]
    argv |> push_from(daslang_cmd([for (dir in CONVERTED_MODULES); get_full_file_name(dir)]), [get_full_file_name("converter/main.das"), "--", c_path, "--sidecar", sidecar, "--out", work, "--target", "linux", "--dumper", dumper])
    var text : string
    let built = run_and_capture(argv, text, 600.0)
    t |> equal(built, 0, text)
    var out : string
    let rc = run_tier("{work}/{stem}.das", "interp", work, out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, 0, out)
    return out
}

[test(description = "a sidecar's relative `include_dirs`, `include_files` and `program_root` are spelled from the root as the sidecar writes them, however the sidecar's own path is spelled (bare, `./`, from another folder, absolute): `__FILE__` is the native build's from the root and the module one text", timeout = 900)]
def test_file_macro_sidecar_spelling(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/sidecar_spelling"
    mkdir_rec("{top}/inc")
    mkdir_rec("{top}/src")
    let files <- [
        ("inc/x.h", "static const char *x(void) \{ return __FILE__; \}\n"),
        ("f.h", "static const char *f(void) \{ return __FILE__; \}\n"),
        ("src/m.c", "#include <stdio.h>\n#include \"x.h\"\nint main(void) \{ printf(\"%s %s %s %d\\n\", __FILE__, x(), f(), (int)sizeof(__FILE__)); return 0; \}\n"),
        ("p.c2das", "\{\"include_dirs\": [\"inc\"], \"include_files\": [\"f.h\"], \"program_root\": \".\"\}\n")
    ]
    for (f in files) {
        fwrite(path_join(top, f._0), f._1)
    }
    let native = native_run(default_clang(), ["-w", "-working-directory", top, "-include", "f.h", "-Iinc"], "src/m.c", "{top}/native", 60.0)
    t |> equal(native.output, "src/m.c inc/x.h ./f.h 8\n")
    var inscope modules : array<string>
    let runs = [(top, "p.c2das"), (top, "./p.c2das"), ("{top}/src", "../p.c2das"), ("{top}/src", "{top}/p.c2das")]
    for (run, tag in runs, count()) {
        let work = "{top}/w{tag}"
        t |> equal(converted_in(t, run._0, "{top}/src/m.c", run._1, work, "m"), native.output, run._1)
        modules |> push(fread("{work}/m.das"))
        t |> equal(modules[tag], modules[0], run._1)
    }
}

[test(description = "a main file given by its bare name or as `./main.c` from its own folder below the root, or by its bare name in the root itself, is named as the native build from the root names it given `a/main.c`, `a/./main.c` or `main.c`, its headers `a/h.h`, `a/./h.h`, `./h.h`: both dumpers alike", timeout = 900)]
def test_file_macro_bare_main_below_root(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/bare_main"
    let main = "#include <stdio.h>\n#include \"h.h\"\n#include \"./d.h\"\nint main(void) \{ printf(\"%s %s %d\\n\", __FILE__, __BASE_FILE__, (int)sizeof(__FILE__)); h(); d(); return 0; \}\n"
    let h = "static void h(void) \{ printf(\"h %s %d\\n\", __FILE__, (int)sizeof(__FILE__)); \}\n"
    let d = "static void d(void) \{ printf(\"d %s %d\\n\", __FILE__, (int)sizeof(__FILE__)); \}\n"
    for (folder in ["{top}/a", "{top}/r"]) {
        mkdir_rec(folder)
        fwrite("{folder}/main.c", main)
        fwrite("{folder}/h.h", h)
        fwrite("{folder}/d.h", d)
    }
    fwrite("{top}/p.c2das", "\{\"program_root\": \".\"\}\n")
    fwrite("{top}/r/p.c2das", "\{\"program_root\": \".\"\}\n")
    // the root, the name the native build from it is given, the converter's folder, main file and sidecar
    let rows = [
        (top, "a/main.c", "{top}/a", "main.c", "../p.c2das", "a/main.c a/main.c 9\nh a/h.h 6\nd a/./d.h 8\n"),
        (top, "a/./main.c", "{top}/a", "./main.c", "../p.c2das", "a/./main.c a/./main.c 11\nh a/./h.h 8\nd a/././d.h 10\n"),
        ("{top}/r", "main.c", "{top}/r", "main.c", "p.c2das", "main.c main.c 7\nh ./h.h 6\nd ././d.h 8\n")
    ]
    for (row, tag in rows, count()) {
        let native = native_run(default_clang(), ["-w", "-working-directory", row._0], row._1, "{top}/native{tag}", 60.0)
        t |> equal(native.output, row._5, row._1)
        for (dumper in ["a", "c"]) {
            t |> equal(converted_in(t, row._2, row._3, row._4, "{top}/w{tag}{dumper}", "main", dumper), native.output, "{row._3} {dumper}")
        }
    }
}

[test(description = "a main file given through a folder outside its own (`../a/main.c` from `b`) is named by its spelling from the root as given, `b/../a/main.c`, which the native build from the root names so given that spelling, the sidecar given absolute or as `../p.c2das`; no normalising", timeout = 900)]
def test_file_macro_through_folder(t : T?) {
    let top = get_full_file_name(test_temp_dir()) + "/through_folder"
    mkdir_rec("{top}/a")
    mkdir_rec("{top}/b")
    fwrite("{top}/a/main.c", "#include <stdio.h>\nint main(void) \{ printf(\"%s %s %d\\n\", __FILE__, __BASE_FILE__, (int)sizeof(__FILE__)); return 0; \}\n")
    fwrite("{top}/p.c2das", "\{\"program_root\": \".\"\}\n")
    let native = native_run(default_clang(), ["-w", "-working-directory", top], "b/../a/main.c", "{top}/native", 60.0)
    t |> equal(native.output, "b/../a/main.c b/../a/main.c 14\n")
    for (sidecar, tag in ["{top}/p.c2das", "../p.c2das"], count()) {
        t |> equal(converted_in(t, "{top}/b", "../a/main.c", sidecar, "{top}/w{tag}", "main"), native.output, sidecar)
    }
}

// `refused at <line>:<col>` when Dumper A and Dumper C both refuse unit `text`, written as `<name>`
// under the test folder, on the target `msvc` names there, "" when both give it one C-IR; else what
// each gives
def private same_verdict(name, text : string; msvc : bool) : string {
    let path = path_join(test_temp_dir(), name)
    fwrite(path, text)
    let target = msvc ? target_llp64_msvc() : target_lp64_linux()
    var tu : CirTu
    var c_error : string
    dumper_c_tu(path, target, default_clang(), DumpInputs(), tu, c_error)
    var d = new Dumper
    dump_tu(*d, path, target, default_clang(), DumpInputs())
    let a_at = error_place(d.error, path)
    let both_convert = empty(d.error) && empty(c_error)
    let listed = both_convert ? cir_diff(write_cir(tu), write_cir(d.tu)) : !empty(a_at) && a_at == error_place(c_error, path) ? "refused at {a_at}" : "A: {d.error}; C: {c_error}"
    delete_tu(tu)
    delete_tu(d.tu)
    unsafe {
        delete d
    }
    return listed
}

// the `line:col` of the first place in file `path` error text `error` names, "" for none
def private error_place(error, path : string) : string {
    let at = find(error, "{path}:")
    return "" if (at < 0)
    let parts <- split(slice(error, at + length(path) + 1), ":")
    return length(parts) < 2 ? "" : "{parts[0]}:{parts[1]}"
}

// Dumper A's verdict on unit `text` written as `name` on linux: "converts", or the place and text of its error
def private a_verdict(name, text : string) : string {
    let path = path_join(test_temp_dir(), name)
    fwrite(path, text)
    var d = new Dumper
    dump_tu(*d, path, target_lp64_linux(), default_clang(), DumpInputs())
    let verdict = empty(d.error) ? "converts" : "refused at {error_place(d.error, path)}: {d.error}"
    delete_tu(d.tu)
    unsafe {
        delete d
    }
    return verdict
}

[test(description = "a `section` naming a table the target's C runtime calls through at startup or exit: Dumper A and Dumper C refuse it at one line and column on linux and on msvc, and convert another target's table, a near-miss name, an unemitted static and an overridden earlier table to one C-IR", timeout = 900)]
def test_startup_sections_both_dumpers(t : T?) {
    let k = "static void k(void) \{ \}\n"
    let m42 = "\nint main(void) \{ return 42; \}\n"
    // probes: records fix-silent-121 s4 (the two dumpers on both targets); queue row 121: both refuse a table entry clang emits
    for (row in [("used_static", "__attribute__((used, section(\".init_array\"))) static void (*fp)(void) = k;", false),
                 ("fini_extern", "__attribute__((section(\".fini_array\"))) void (*fp)(void) = k;", false),
                 ("preinit", "__attribute__((section(\".preinit_array\"))) void (*fp)(void) = k;", false),
                 ("ctors", "static void (*fp)(void) __attribute__((used, section(\".ctors\"))) = k;", false),
                 ("dtors", "__attribute__((section(\".dtors\"), used)) static void (*fp)(void) = k;", false),
                 ("priority", "__attribute__((used, section(\".init_array.00101\"))) static void (*fp)(void) = k;", false),
                 ("init_function", "__attribute__((section(\".init\"))) void h(void) \{ \}", false),
                 ("fini_suffix", "__attribute__((section(\".fini.x\"))) void h(void) \{ \}", false),
                 ("block_static", "int f(void) \{ __attribute__((section(\".init_array\"))) static void (*fp)(void) = k; return fp != 0; \}", false),
                 ("later_table", "extern void (*fp)(void) __attribute__((section(\"mydata\")));\nvoid (*fp)(void) __attribute__((section(\".init_array\"))) = k;", false),
                 ("earlier_inherited", "extern void (*fp)(void) __attribute__((section(\".init_array\")));\nvoid (*fp)(void) = k;", false),
                 ("int_zero", "__attribute__((section(\".init_array\"))) int x = 0;", false),
                 ("crt_xcu", "__attribute__((used, section(\".CRT$XCU\"))) static void (*fp)(void) = k;", true),
                 ("crt_xia", "__attribute__((section(\".CRT$XIA\"))) void (*fp)(void) = k;", true),
                 ("crt_xpz", "__attribute__((used, section(\".CRT$XPZ\"))) static void (*fp)(void) = k;", true),
                 ("crt_xtz", "__attribute__((used, section(\".CRT$XTZ\"))) static void (*fp)(void) = k;", true),
                 ("crt_xlb", "__attribute__((used, section(\".CRT$XLB\"))) static void (*fp)(void) = k;", true),
                 ("crt_xda", "__attribute__((used, section(\".CRT$XDA\"))) static void (*fp)(void) = k;", true)]) {
        let verdict = same_verdict("startup_{row._0}.c", "{k}{row._1}{m42}", row._2)
        t |> success(starts_with(verdict, "refused at "), "{row._0}: {verdict}")
    }
    // probes: records fix-silent-121 s4 crt_xcu linux, init1 and p24 msvc, init_noused, d_first, other_sec, fn_sec (native = converted on linux)
    for (row in [("crt_on_linux", "__attribute__((used, section(\".CRT$XCU\"))) static void (*fp)(void) = k;", false),
                 ("near_misses", "__attribute__((used, section(\".init_arrayx\"))) static void (*a)(void) = k;\n__attribute__((used, section(\".ctorsfoo\"))) static void (*b)(void) = k;\n__attribute__((used, section(\".initx\"))) static void (*c)(void) = k;\n__attribute__((used, section(\".finish\"))) static void (*e)(void) = k;\n__attribute__((used, section(\"init_array\"))) static void (*g)(void) = k;", false),
                 ("other_sections", "__attribute__((section(\"mydata\"))) void (*fp)(void) = k;\n__attribute__((section(\".text.boot\"))) int boot(void) \{ return 7; \}\n__attribute__((section(\".data.x\"))) int g = 35;", false),
                 ("unemitted_static", "__attribute__((section(\".init_array\"))) static void (*fp)(void) = k;", false),
                 ("table_overridden", "extern void (*fp)(void) __attribute__((section(\".init_array\")));\nvoid (*fp)(void) __attribute__((section(\"mydata\"))) = k;", false),
                 ("elf_on_msvc", "__attribute__((used, section(\".init_array\"))) static void (*fp)(void) = k;\n__attribute__((section(\".fini\"))) void h(void) \{ \}", true),
                 ("pragma_on_msvc", "#pragma clang section data=\".init_array\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"", true),
                 ("crt_near_misses", "__attribute__((used, section(\".CRT$A\"))) static void (*a)(void) = k;\n__attribute__((used, section(\".crt$xcu\"))) static void (*b)(void) = k;\n__attribute__((used, section(\".CRT\"))) static void (*c)(void) = k;", true)]) {
        t |> equal(same_verdict("startup_{row._0}.c", "{k}{row._1}{m42}", row._2), "", row._0)
    }
    // Dumper A alone where the two still differ (probes: records fix-silent-121 s4 p24, r03, pr_op, esc_init, esc_bs):
    // queue row 130 moves Dumper C's halves (a pragma-placed table refused at the pragma, clang's escape error)
    for (row in [("pragma_data", "{k}#pragma clang section data=\".init_array\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"", "refused at 2:23: "),
                 // queue row 130
                 ("pragma_text", "#pragma clang section text=\".init\"\nvoid hook(void) \{ \}\n#pragma clang section text=\"\"", "refused at 1:23: "),
                 // queue row 130
                 ("pragma_operator", "{k}_Pragma(\"clang section data=\\\".init_array\\\"\")\nvoid (*fp)(void) = k;", "refused at 2:1: "),
                 // queue row 130; clang refuses
                 ("numeric_escape", "{k}__attribute__((used, section(\".init\\x5f\" \"array\"))) static void (*fp)(void) = k;", "refused at 2:36: "),
                 // queue row 130
                 ("escaped_backslash", "{k}__attribute__((used, section(\"my\\\\data\"))) static void (*fp)(void) = k;", "converts")]) {
        let verdict = a_verdict("startup_a_{row._0}.c", "{row._1}{m42}")
        t |> success(starts_with(verdict, row._2), "{row._0}: {verdict}")
    }
    t |> success(find(a_verdict("startup_a_escape_text.c", "{k}__attribute__((section(\".init\\x5f\" \"array\"))) void (*fp)(void) = k;{m42}"), "error: invalid escape sequence '\\x5f' in an unevaluated string literal") >= 0, "clang's escape error")
}

[test(description = "a definition's parameter sizes with an effect - calls, ++, assignments, comma and ?:, `static` and qualifiers, a prototype elsewhere, K&R definitions, a function returning a function pointer, an earlier parameter, a global a later parameter or a K&R declaration shadows - give one C-IR through Dumper A and Dumper C: the entry statements at the body's `\{`, in parameter order, the renamed parameter, main's fixture whole; a size naming its own function or parameter refused by both where clang errs", timeout = 1200)]
def test_param_size_effects_both_dumpers(t : T?) {
    let prelude = "#include <stdio.h>\nstatic int r = 42;\nstatic int t(int k) \{ r = r * 10 + k; return 1; \}\n"
    // probes: records fix-silent-122 s1 (m01-m18) and r126 (p03-p25, q1-q6, c_a-c_h), linux; queue rows 122 and 126
    for (row in [("m01_call", "static int h(void) \{ r += 101; return 1; \}\nstatic int f(int a[h()]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m02_incdec", "static int f(int n, int a[n++]) \{ return n + a[0]; \}\nstatic int g(int n, int a[n = 7]) \{ return n + a[0]; \}\nint main(void) \{ int b[9] = \{0\}; printf(\"%d %d\\n\", f(3, b), g(1, b)); return 0; \}"),
                 ("m03_comma_ternary", "static int x = 1;\nstatic int f(int a[(t(1), 2)]) \{ return a[0]; \}\nstatic int g(int a[x ? t(2) : t(3)]) \{ return a[0]; \}\nint main(void) \{ int b[3] = \{0\}; f(b); g(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m04_earlier_param", "static int g(int n) \{ r += n; return 1; \}\nstatic int f(int n, int a[g(n)]) \{ return a[0]; \}\nint main(void) \{ int b[3] = \{0\}; f(5, b); f(7, b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m05_static_const", "static int f(int a[static t(1)]) \{ return a[0]; \}\nstatic int g(int a[const t(2)]) \{ return a[0]; \}\nstatic int k(int a[volatile restrict t(3)]) \{ return a[0]; \}\nint main(void) \{ int b[3] = \{0\}; f(b); g(b); k(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m08_star_proto", "static int h(void) \{ r += 101; return 1; \}\nstatic int f(int a[*]);\nstatic int f(int a[h()]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m10_sizeof", "static int f(int a[t(1)]) \{ return (int)sizeof(a) + (int)sizeof(*a); \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b)); printf(\"%d\\n\", r); return 0; \}"),
                 ("m11_no_effect", "#define N 4\nstatic int f(int n, int a[n]) \{ return a[0] + n; \}\nstatic int g(int a[N + 1]) \{ return a[1]; \}\nstatic int k(int n, int a[n * 2 + r]) \{ return a[0]; \}\nint main(void) \{ int b[5] = \{1, 2, 0, 0, 0\}; printf(\"%d %d %d %d\\n\", f(2, b), g(b), k(1, b), r); return 0; \}"),
                 ("m12_order", "static int f(int a[t(1)], int b[t(2)], int c[t(3)]) \{ return a[0] + b[0] + c[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b, b, b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m13_twice_fnptr", "static int f(int a[t(1)]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; int (*fp)(int *) = f; f(b); fp(b); f(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m14_proto_elsewhere", "int f(int a[t(1)]);\nint g(int a[]);\nint main(void) \{ int b[1] = \{0\}; f(b); g(b); printf(\"%d\\n\", r); return 0; \}\nint f(int a[]) \{ return a[0]; \}\nint g(int a[t(2)]) \{ return a[0]; \}"),
                 ("m15_knr", "static int f(a) int a[t(1)]; \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m17_fnptr_param", "static int cb(int *a) \{ return a[0]; \}\nstatic int f(int (*c)(int a[t(1)]), int *b) \{ return c(b); \}\nint main(void) \{ int b[1] = \{0\}; f(cb, b); printf(\"%d\\n\", r); return 0; \}"),
                 ("m18_typedef_param", "static int f(int n, int a[t(n)]) \{ typedef int T; T z = a[0]; return z; \}\nstatic void (*ret_vm(int a[t(7)]))(void) \{ return 0; \}\nint main(void) \{ int b[1] = \{0\}; f(4, b); ret_vm(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p03_shadow_global", "static int g = 2;\nstatic int f(int a[t(g)], int g) \{ return a[0] + g; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("p04b_recursion_proto", "static int f(int k, int *b, int a[]);\nstatic int f(int k, int *b, int a[k ? f(k - 1, b, b) + t(k) : t(9)]) \{ return a[0] + k; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(2, b, b)); printf(\"%d\\n\", r); return 0; \}"),
                 ("p05_ret_fnptr", "static int cb(int *a) \{ return a[0]; \}\nstatic int (*sel(int a[t(1)]))(int b[t(2)]) \{ return a[0] ? 0 : cb; \}\nint main(void) \{ int b[1] = \{0\}; int (*g)(int *) = sel(b); g(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p06_proto_diff", "static int f(int a[t(5)]);\nstatic int f(int a[t(1) + t(2)]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p07_unnamed_proto", "static int f(int [t(5)], int);\nstatic int f(int a[t(1)], int n) \{ return a[0] + n; \}\nint main(void) \{ int b[1] = \{0\}; f(b, 0); printf(\"%d\\n\", r); return 0; \}"),
                 ("p10_never_called", "static int f(int a[t(1)]) \{ return a[0]; \}\nint main(void) \{ printf(\"%d\\n\", r); return 0; \}"),
                 ("p11_macro_shared", "#define SZ t(1)\nstatic int f(int a[SZ]) \{ return a[0]; \}\nstatic int g(int a[SZ]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); g(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p12_knr_order", "static int f(a, b) int b[t(2)]; int a[t(1)]; \{ return a[0] + b[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b, b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p13_knr_scope", "static int f(n, a) int n; int a[t(n)]; \{ return a[0] + n; \}\nint main(void) \{ int b[1] = \{0\}; f(3, b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p14_volatile", "static volatile int vv = 1;\nstatic int f(int a[vv]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p15_compound_assign", "static int f(int n, int a[n += 2]) \{ return n + a[0]; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(5, b)); printf(\"%d\\n\", r); return 0; \}"),
                 ("p17_sizeof_pure", "static int f(int a[sizeof(t(1))]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p18_cast_paren", "static int f(int a[(int)(t(1))], int c[(t(2))]) \{ return a[0] + c[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b, b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p19_proto_earlier_param", "static int f(int n, int a[n * 2]);\nstatic int f(int n, int a[n * 2]) \{ return a[0] + n; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(3, b)); printf(\"%d\\n\", r); return 0; \}"),
                 ("p20_block_proto", "int f(int a[t(1)]);\nint main(void) \{ int b[1] = \{0\}; \{ extern int f(int a[t(9)]); f(b); \} printf(\"%d\\n\", r); return 0; \}\nint f(int a[]) \{ return a[0]; \}"),
                 ("p21_param_effect_body", "static int f(int n, int a[t(n)], int m) \{ r = r + m; return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(2, b, 1000); f(3, b, 0); printf(\"%d\\n\", r); return 0; \}"),
                 ("p22_star_proto_named", "static int f(int n, int a[*]);\nstatic int f(int n, int a[t(n)]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(4, b); printf(\"%d\\n\", r); return 0; \}"),
                 ("p24_knr_decl_order", "static int f(a, n) int n; int a[t(n)]; \{ return a[0] + n; \}\nint main(void) \{ int b[1] = \{0\}; f(b, 3); printf(\"%d\\n\", r); return 0; \}"),
                 ("p25_knr_two_one_decl", "static int f(a, b) int a[t(1)], b[t(2)]; \{ return a[0] + b[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b, b); printf(\"%d\\n\", r); return 0; \}"),
                 ("n01_knr_order3", "static int f(a, n, m) int m; int n; int a[t(n)]; \{ return n * 10 + m; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 3, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("n02_knr_order_two", "static int f(a, n, m) int m; int n; int a[t(n) + t(m)]; \{ return n * 10 + m; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 3, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("n36_knr_reads_m", "static int f(a, n, m) int m; int n; int a[t(m)]; \{ return n * 10 + m; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 3, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("knr_permutations", "static int f0(a, n, m) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f1(a, n, m) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f2(a, m, n) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f3(a, m, n) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f4(n, a, m) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f5(n, a, m) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f6(n, m, a) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f7(n, m, a) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f8(m, a, n) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f9(m, a, n) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f10(m, n, a) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f11(m, n, a) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nint main(void) \{ int b[1] = \{0\}; int v; v = f0(b, 3, 5); printf(\"%d %d|\", v, r); r = 42; v = f1(b, 3, 5); printf(\"%d %d|\", v, r); r = 42; v = f2(b, 5, 3); printf(\"%d %d|\", v, r); r = 42; v = f3(b, 5, 3); printf(\"%d %d|\", v, r); r = 42; v = f4(3, b, 5); printf(\"%d %d|\", v, r); r = 42; v = f5(3, b, 5); printf(\"%d %d|\", v, r); r = 42; v = f6(3, 5, b); printf(\"%d %d|\", v, r); r = 42; v = f7(3, 5, b); printf(\"%d %d|\", v, r); r = 42; v = f8(5, b, 3); printf(\"%d %d|\", v, r); r = 42; v = f9(5, b, 3); printf(\"%d %d|\", v, r); r = 42; v = f10(5, 3, b); printf(\"%d %d|\", v, r); r = 42; v = f11(5, 3, b); printf(\"%d %d|\", v, r); r = 42; printf(\"\\n\"); return 0; \}"),
                 ("n35_after_close", "static int f(int a[t(1)]) \{ return a[0]; \} static int g(int n) \{ return n + 1; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g(1)); printf(\"%d\\n\", r); return 0; \}"),
                 ("two_on_line", "static int f(int a[t(1)]) \{ return a[0]; \} static int g(int a[t(2)]) \{ return a[0]; \} static int k(int n) \{ return n * 2; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g(b) + k(3)); printf(\"%d\\n\", r); return 0; \}"),
                 ("three_on_line", "static int f(int a[t(1)]) \{ return a[0]; \} static int g(int a[t(2)]) \{ return a[0]; \} static int k(int a[t(3)], int n) \{ return a[0] + n; \} static int z = 9;\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g(b) + k(b, z)); printf(\"%d\\n\", r); return 0; \}"),
                 ("macro_after_close", "#define TWO (1 + 1)\nstatic int f(int a[t(1)]) \{ return a[0]; \} static int g(void) \{ return TWO; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g()); printf(\"%d\\n\", r); return 0; \}"),
                 ("tab_after_close", "static int f(int a[t(1)]) \{ return a[0]; \}\tstatic int g(int n) \{ return n + 1; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g(1)); printf(\"%d\\n\", r); return 0; \}"),
                 ("q1_fn", "int h(void) \{ return t(7); \}\nstatic int f(int a[h()], int h) \{ return a[0] + h; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("q2_g1", "int g = 2; int g1 = 3;\nstatic int f(int a[t(g)], int g) \{ int g2 = g1; return g + g2; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("q3_uses", "int g = 2;\nstatic int f(int a[t(g)], int g) \{ int s = sizeof g; int *p = &g; \{ int g = 9; s += g; \} return g + s + *p; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("q5_knr", "int g = 2;\nstatic int f(a, g) int a[t(g)]; int g; \{ return g + a[0]; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("q6_static", "int g = 2;\nstatic int k(void) \{ static int g = 7; return g; \}\nstatic int f(int a[t(g)], int n) \{ return n + k(); \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_a_enum", "enum \{ E = 3 \};\nstatic int f(int a[t(E)], int E) \{ return E * 10 + a[0]; \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_b_typedef", "typedef short T;\nstatic int f(int a[t(sizeof(T)) + (T)t(2)], int T) \{ return T; \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_c_earlier", "int g = 2;\nstatic int f(int a[t(g)], int g, int b[t(g)], int g1) \{ return g * 10 + g1; \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b, 5, b, 7)); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_d_label", "int g = 2;\nstatic int f(int a[t(g)], int g) \{ int k = 0; g1: k++; if (k < 2) goto g1; return g * 10 + k; \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_e2_later_global", "int g = 2;\nstatic int f(int a[t(g)], int g) \{ return g; \}\nint g1 = 7;\nint main(void) \{ int b[1] = \{1\}; printf(\"%d %d \", f(b, 5), g1); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_e_later_global", "int g = 2;\nstatic int f(int a[t(g)], int g);\nint g1 = 7;\nstatic int f(int a[t(g)], int g) \{ return g * 10 + g1; \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_f_member", "int g = 2;\nstruct g1 \{ int g1; \};\nstatic int f(int a[t(g)], int g) \{ struct g1 s = \{ 4 \}; return g * 10 + s.g1; \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_g_nested_macro", "#define S(x) #x\nint g = 2;\nstatic int f(int a[t(g)], int g) \{ int (*fp)(int g) = 0; printf(\"%s \", S(g)); return g + (fp == 0); \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}"),
                 ("c_h_two", "int g = 2, h = 3;\nstatic int f(int a[t(g) + t(h)], int g, int h) \{ return g * 10 + h; \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b, 5, 6)); printf(\"%d\\n\", r); return 0; \}")]) {
        t |> equal(same_verdict("size_{row._0}.c", "{prelude}{row._1}\n", false), "", row._0)
    }
    // a size naming the function or the parameter it bounds: clang refuses at the name, both dumpers there
    for (row in [("p04_recursion", "static int f(int k, int *b, int a[k ? f(k - 1, b, b) + t(k) : t(9)]) \{ return a[0] + k; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(2, b, b)); printf(\"%d\\n\", r); return 0; \}", "refused at 4:39"),
                 ("q4_own", "static int f(int a[sizeof a]) \{ return a[0]; \}\nint main(void) \{ int b[9] = \{0\}; printf(\"%d \", f(b)); printf(\"%d\\n\", r); return 0; \}", "refused at 4:27")]) {
        t |> equal(same_verdict("size_{row._0}.c", "{prelude}{row._1}\n", false), row._2, row._0)
    }
    // code after a sized definition's `}` on its line, `};` with no line break at the end, CRLF lines: one C-IR (probes: records
    // fix-silent-121-122-567c574e-review n28, n29); a table entry there refused by both at clang's place (n10)
    t |> equal(same_verdict("size_n28_noeol.c", "{prelude}int main(void);\nstatic int f(int a[t(1)]) \{ return a[0]; \}; static int g = 5;\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g); printf(\"%d\\n\", r); return 0; \}\nstatic int k(int a[t(3)]) \{ return a[0]; \}", false), "", "n28_noeol")
    t |> equal(same_verdict("size_n29_crlf.c", "#include <stdio.h>\r\nstatic int r = 42;\r\nstatic int t(int k) \{ r = r * 10 + k; return 1; \}\r\nstatic int f(int n,\r\n    int a[t(n)]) \{ return n; \} static int g(int a[t(5)]) \{ return a[0]; \}\r\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(2, b) + g(b)); printf(\"%d\\n\", r); return 0; \}\r\n", false), "", "n29_crlf")
    t |> equal(same_verdict("size_n10_after_close.c", "{prelude}static void boot(void) \{ r = 7; \}\nstatic int f(int a[t(1)]) \{ return a[0]; \} static void (*fp)(void) __attribute__((used, section(\".init_array\"))) = boot;\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n", false), "refused at 5:89", "n10_after_close")
    t |> equal(both_dumpers("converter/tests/fixtures/param_size_effects.c", DumpInputs()), "")
}

[test(description = "Dumper A makes one libclang pass and writes no overlay for a unit with no variably modified parameter - three ordinary fixtures - and two passes through one overlay copy for a unit with one, its sizes with or without an effect; sizes without one add no entry statement to the C-IR", timeout = 600)]
def test_dumper_a_entry_overlay_passes(t : T?) {
    let dir = test_temp_dir()
    let pure = "{dir}/entry_pure.c"
    fwrite(pure, "#define N 4\ntypedef double D;\nstatic int r = 1;\nstatic int f(int n, int a[n]) \{ return a[0] + n; \}\nstatic int g(int a[N + 1]) \{ return a[1]; \}\nstatic int k(int n, int a[n * 2 + r]) \{ return a[0]; \}\nstatic int m(int a[sizeof(D)], int n, int c[n > 0 ? n : 1]) \{ return a[0] + c[0]; \}\nstatic int p(int a[], int c[static 4]) \{ return a[0] + c[1]; \}\nstatic int q(int n, int a[const n]) \{ return a[0]; \}\nint main(void) \{ int b[5] = \{1, 2, 0, 0, 0\}; return f(2, b) + g(b) + k(1, b) + m(b, 2, b) + p(b, b) + q(1, b); \}\n")
    let effect = "{dir}/entry_effect.c"
    fwrite(effect, "static int r = 42;\nstatic int t(int k) \{ r = r * 10 + k; return 1; \}\nstatic int f(int a[t(1)]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; return f(b); \}\n")
    for (row in [("converter/tests/fixtures/p1_functions.c", 1), ("converter/tests/fixtures/p2_arrays.c", 1), ("converter/tests/fixtures/p1_loops.c", 1), (pure, 2), (effect, 2)]) {
        let path = row._0
        let passes = row._1
        var d = new Dumper
        dump_tu(*d, path, target_lp64_linux(), default_clang(), DumpInputs())
        t |> equal(d.error, "", path)
        t |> equal(d.libclang_passes, passes, "{path}: libclang passes")
        t |> equal(d.entry_overlays, passes - 1, "{path}: overlay copies")
        if (path == pure || path == effect) {
            // the pure unit's bodies hold returns and a declaration only, the effect one an entry statement
            t |> equal(find(write_cir(d.tu), "\"expr\"") >= 0, path == effect, "{path}: an expression statement")
        }
        if (path == effect) {
            for (decl in d.tu.decls) {
                if (decl.c_name == "f" && decl.body != null && !empty(decl.body.body)) {
                    // the entry statement stands at the body's `{`
                    t |> equal("{decl.body.body[0].s} {decl.body.body[0].loc.line}:{decl.body.body[0].loc.col}", "expr 3:27")
                }
            }
        }
        delete_tu(d.tu)
        unsafe {
            delete d
        }
    }
}

[test(description = "Dumper A runs clang's text dump only for a unit holding a `#pragma clang section` whose operands give it no name, once however many: none for ordinary pragmas, macro-spelled ones and a unit with none", timeout = 600)]
def test_dumper_a_text_dumps(t : T?) {
    let dir = test_temp_dir()
    let pr = "#define PR(x) _Pragma(#x)\n#define SEC(x) PR(clang section x)\n#define MYD data=\"mydata\"\nstatic void k(void) \{ \}\n"
    let one = "{dir}/dumped_one.c"
    fwrite(one, "{pr}SEC(MYD)\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"\nint main(void) \{ return fp != 0; \}\n")
    let two = "{dir}/dumped_two.c"
    fwrite(two, "{pr}SEC(MYD)\nvoid (*fp)(void) = k;\n#define CAT(a, b) a##b\nCAT(_Pra, gma)(\"clang section bss=\\\".mb\\\"\")\nint z;\n#pragma clang section data=\"\" bss=\"\"\nint main(void) \{ return fp != 0 && z == 0; \}\n")
    let spelled = "{dir}/dumped_none.c"
    fwrite(spelled, "#define SP data=\"mydata\"\n#pragma clang section SP\nint x = 1;\n#define S _Pragma(\"clang section bss=\\\".mb\\\"\")\nS\nint z;\n#pragma clang section data=\"\" bss=\"\"\nint main(void) \{ return x + z; \}\n")
    for (row in [("converter/tests/fixtures/pragma_clang_section.c", 0), ("converter/tests/fixtures/p1_functions.c", 0), (spelled, 0), (one, 1), (two, 1)]) {
        var d = new Dumper
        dump_tu(*d, row._0, target_lp64_linux(), default_clang(), DumpInputs())
        t |> equal(d.error, "", row._0)
        t |> equal(d.text_dumps, row._1, "{row._0}: text dumps")
        delete_tu(d.tu)
        unsafe {
            delete d
        }
    }
}

[test(description = "offsetof of a member path through Dumper C - a member's member, three deep, an element, two indices, a member an anonymous member holds, an index an enumerator, a macro sum or a sizeof makes, in an array size, a static initializer, a _Static_assert, a case label and an argument, an index of a narrow or unsigned type sign-extended from its width, an index clang's evaluator folds from a `const` object at file scope or in a block - is clang's offset as Dumper A writes it: the C-IR Dumper A's byte for byte, the output the native build's (queue row 249)", timeout = 600)]
def test_dumper_c_offsetof_paths(t : T?) {
    t |> equal(both_dumpers("converter/tests/fixtures/offsetof_paths.c", DumpInputs()), "")
    matches_native(t, "offsetof_paths")
    t |> equal(both_dumpers("converter/tests/fixtures/offsetof_index.c", DumpInputs()), "")
    matches_native(t, "offsetof_index")
}

[test(description = "an offsetof member path in every reader of an int_lit's value text - a negation, a truth value, an index, a narrow equality, a union store, a do-while and a macro's, a loop step and start, int and long long shift counts, a setjmp comparison, a large and a wrapped offset - is clang's offset in decimal through Dumper C: the C-IR Dumper A's byte for byte, the output the native build's (row 269)", timeout = 600)]
def test_dumper_c_int_lit_offsets(t : T?) {
    t |> equal(both_dumpers("converter/tests/fixtures/int_lit_offsetof.c", DumpInputs()), "")
    matches_native(t, "int_lit_offsetof")
}
