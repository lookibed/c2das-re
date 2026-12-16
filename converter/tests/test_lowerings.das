options gen2
// the pipeline parses clang's JSON dump below the test's own frames: a deep expression tree
// overflows the default 16 KB context stack
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../pipeline.das
require ../tiers.das
require ../dumper_a.das
require ../cir.das
require ../emit.das
require ../sidecar.das

//! Every P1 lowering fixture is a C program whose output and exit code the converted module
//! must reproduce; the expectation is the native build of the same file by the pinned clang
//! under the same dialect, so the fixture is a differential test, not a golden text.

let FIXTURES = "converter/tests/fixtures"
let CLANG_DIALECT = "-funsigned-char"

struct Expectation {
    rc : int
    out : string
}

var work_root : string

def native(name : string; program_args : array<string> = array<string>()) : Expectation {
    let run = native_run(default_clang(), ["-w", CLANG_DIALECT, "-lm"], "{FIXTURES}/{name}.c", path_join(work_root, "{name}_native"), 60.0, program_args)
    return run.built ? Expectation(rc = run.rc, out = run.output) : Expectation(rc = -1, out = "clang failed:\n{run.output}")
}

// `param_writes` is the converter's `--param-writes` and `loops` its `--loops`, "" for their
// defaults; the program gets `program_args` after its name
def converted(t : T?; name : string; var das_text : string&; param_writes : string = ""; loops : string = ""; first_member : string = ""; program_args : array<string> = array<string>()) : Expectation {
    let work = path_join(work_root, "{name}{empty(param_writes) ? "" : "_" + param_writes}{empty(loops) ? "" : "_" + loops}{empty(first_member) ? "" : "_" + first_member}")
    let res <- convert("{FIXTURES}/{name}.c", work, "linux", "", "", param_writes, loops, first_member)
    if (!res.ok) {
        t |> failure(res.error)
        return Expectation(rc = -2, out = "")
    }
    das_text = res.das_text
    var out : string
    let no_flags : array<string>
    let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0, no_flags, program_args)
    return Expectation(rc = rc, out = out)
}

// a substring the converted text must carry, reported by the needle when it is missing
def has_text(t : T?; text : string; needle : string) {
    t |> equal(text |> find(needle) >= 0, true, "missing `{needle}` in:\n{text}")
}


// `source` written as `<dir>/<name>.c` under the work root, and `sidecar`, when given, as the
// `.c2das` beside it: the C file's path
def written_source(dir, name, source, sidecar : string) : string {
    let at = path_join(work_root, dir)
    mkdir(at)
    let c_path = path_join(at, "{name}.c")
    fwrite(c_path, source)
    if (!empty(sidecar)) {
        fwrite(path_join(at, "{name}.c2das"), sidecar)
    }
    return c_path
}

// a C source the converter must refuse, with the error naming the construct; `sidecar` is
// the `.c2das` text beside it, when the shape needs one, and `param_writes` the converter's
// `--param-writes`
def rejects(t : T?; name : string; source : string; needle : string; sidecar : string = ""; param_writes : string = "") {
    let dir = path_join(work_root, "rejected")
    let c_path = written_source("rejected", name, source, sidecar)
    let res <- convert(c_path, path_join(dir, name), "linux", "", "", param_writes)
    t |> equal(res.ok, false, "{name} converted:\n{res.das_text}")
    t |> equal(res.error |> find(needle) >= 0, true, "{name}: `{needle}` not in `{res.error}`")
}


// C file `c_path` built natively and converted into `work` print alike in the interpreter
def as_native(t : T?; c_path, work : string) {
    let want = native_run(default_clang(), ["-w", CLANG_DIALECT, "-lm"], c_path, "{work}_native", 60.0)
    t |> equal(want.built, true, want.output)
    let res <- convert(c_path, work, "linux")
    t |> equal(res.ok, true, res.error)
    var out : string
    let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, want.rc, out)
    t |> equal(out, want.output)
}

// a C source the converter must take: its das text, "" with a failure when it refuses;
// `sidecar` and `param_writes` as for `rejects`
def converts(t : T?; name : string; source : string; sidecar : string = ""; param_writes : string = "") : string {
    let dir = path_join(work_root, "converted")
    let c_path = written_source("converted", name, source, sidecar)
    let res <- convert(c_path, path_join(dir, name), "linux", "", "", param_writes)
    t |> equal(res.ok, true, "{name}: {res.error}")
    return res.das_text
}

// both builds of the fixture `name` agree, each run with `program_args` after its name
def check_fixture(t : T?; name : string; var das_text : string&; param_writes : string = ""; loops : string = ""; first_member : string = ""; program_args : array<string> = array<string>()) {
    let want = native(name, program_args)
    t |> equal(want.rc >= 0, true, want.out)
    let have = converted(t, name, das_text, param_writes, loops, first_member, program_args)
    t |> equal(have.out, want.out)
    t |> equal(have.rc, want.rc)
}

[test]
def test_lowerings(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_lowerings", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("scalars: promotions, usual conversions, operators and the cast table") @(t : T?) {
        var text : string
        check_fixture(t, "p1_scalars", text)
        t |> equal(text |> find("b = uint8(int(b) + 1)") >= 0, true, text)
        t |> equal(text |> find("ub = uint8(int(ub) + 1)") >= 0, true, text)
        t |> equal(text |> find("uint(i) < u") >= 0, true, text)
        t |> equal(text |> find("n : int = -(-i)") >= 0, true, text)
        t |> equal(text |> find("-(-(-i))") >= 0, true, text)
        t |> equal(text |> find("--") >= 0, false, text)
    }
    t |> run("statement-ification: assignment as expression, steps, comma, side-effecting arms") @(t : T?) {
        var text : string
        check_fixture(t, "p1_statements", text)
        t |> equal(text |> find("let _t0 = x") >= 0, true, text)
        t |> equal(text |> find("c = next()\n    if (c != 5)") >= 0, true, text)
        t |> equal(text |> find("var _t") >= 0 && text |> find("\} else \{") >= 0, true, text)
    }
    t |> run("loops: while, do-while as c_do_while with a continue in the body, for with the finally block and the trailing increment, if chains") @(t : T?) {
        var text : string
        check_fixture(t, "p1_loops", text)
        has_text(t, text, "    c_do_while(cond(i) != 0) \{\n        i++\n        if (i == 2) \{\n            continue\n")
        t |> equal(text |> find("} elif (") >= 0, true, text)
        // a canonical counting loop is a range loop, a C89 one whose counter is dead after it in
        // a free name; a body with `continue` that never leaves the loop takes the `finally`, one
        // with no `continue` the increment as its last statement
        has_text(t, text, "    for (j in range(10)) \{\n        if (j == 1) \{\n            continue\n")
        has_text(t, text, "    for (i1 in range(6)) \{\n        if (i1 == 1) \{\n            continue\n")
        has_text(t, text, "        \} finally \{\n            i++\n")
        has_text(t, text, "    while (i < n) \{\n        i += 3\n        n--\n")
    }
    t |> run("loops under `--loops while`: the canonical loop keeps the while form") @(t : T?) {
        var text : string
        check_fixture(t, "p1_loops", text, "", "while")
        t |> equal(text |> find(" in range(") < 0, true, text)
        has_text(t, text, "        var j : int = 0\n        var _f = false\n        while (true) \{\n            if (_f) \{\n                j++\n")
    }
    t |> run("functions: written parameters in place, statics, globals, exit") @(t : T?) {
        var text : string
        check_fixture(t, "p1_functions", text)
        has_text(t, text, "def twice(var v : int) : int \{\n    v *= 2\n")
        t |> equal(text |> find("def private p1_functions__bump(") >= 0, true, text)
        t |> equal(text |> find("c_exit(42)") >= 0, true, text)
        t |> equal(text |> find("require c_runtime/c_exit") >= 0, true, text)
    }
    p2_fixtures(t)
    p9_pointer_relation_fixtures(t)
    p4_csmith_fixtures(t)
    p4_csmith_more_fixtures(t)
    p4_scope_fidelity_fixtures(t)
    p4_matrix_fixtures(t)
    p4_matrix_leftover_fixtures(t)
    p4_matrix_leftover_shapes(t)
    p6_padded_fixture(t)
    p4_matrix_leftover_rejects(t)
    p5_program_fixtures(t)
    p5_lua_fixtures(t)
    p5_lua_library_fixtures(t)
    p7_fixtures(t)
    p7_c99_fixtures(t)
    p7_volatile_fixtures(t)
    p7_expect_fixtures(t)
    p7_wrap_fixtures(t)
    p7_first_member_fixtures(t)
    p5_lua_expression_fixtures(t)
    p7_restart_sentinel_fixtures(t)
    p7_goto_dispatch_fixtures(t)
    p5_lua_review_fixtures(t)
    p5_skip_audit_fixtures(t)
    p8_input_fixtures(t)
    p8_refusal_fixtures(t)
    readability_fixtures(t)
    rmdir_rec(work_root)
}

[test]
def test_end_index(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_end_index", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    p7_end_index_fixtures(t)
    rmdir_rec(work_root)
}

[test(description = "a null pointer constant of a known pointee type is that type's pointer as the operand of a sum, a difference, a relation and an index, as native")]
def test_null_pointer_operands(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_null_operands", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    var text : string
    check_fixture(t, "p9_null_pointer_operands", text)
    has_text(t, text, "int64(intptr(default<int?> + 1))")
    has_text(t, text, "int64(intptr(default<int16?> + 5))")
    has_text(t, text, "int64(intptr(default<int?> + 2))")
    rmdir_rec(work_root)
}

[test(description = "a `section` the target's C runtime calls through at startup or exit - linux's `.init_array`, `.fini_array`, `.preinit_array`, `.ctors`, `.dtors`, `.init`, `.fini`, alone or `.`-suffixed, msvc's `.CRT$X*` - on a function or a variable clang emits is refused at the attribute's name, the name read with macros expanded and literals joined; the latest declaration's section decides; one clang does not emit, a declaration that defines nothing, another target's table and another section name convert as native")]
def test_startup_sections(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_startup_sections", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let tail = ": the attribute 'section', which acts outside the C-IR, is not lowered (the C runtime calls through the section '"
    let k = "static void k(void) \{ \}\n"
    let m42 = "\nint main(void) \{ return 42; \}\n"
    // probes: records fix-silent-121 init1, fini1, preinit1, ctors1, dtors1, init_prio, init_ctor, emit, d_second, d_none_later (native runs the entry; main converts without it)
    // queue row 121: the converter has no startup or exit call, as for `constructor`
    for (row in [("init_used", "{k}__attribute__((used, section(\".init_array\"))) static void (*fp)(void) = k;", "2:22", ".init_array"),
                 ("fini_used", "{k}__attribute__((used, section(\".fini_array\"))) static void (*fp)(void) = k;", "2:22", ".fini_array"),
                 ("preinit_extern", "{k}__attribute__((section(\".preinit_array\"))) void (*fp)(void) = k;", "2:16", ".preinit_array"),
                 ("ctors_after", "{k}static void (*fp)(void) __attribute__((used, section(\".ctors\"))) = k;", "2:46", ".ctors"),
                 ("dtors_first", "{k}__attribute__((section(\".dtors\"), used)) static void (*fp)(void) = k;", "2:16", ".dtors"),
                 ("init_priority", "{k}__attribute__((used, section(\".init_array.00101\"))) static void (*fp)(void) = k;", "2:22", ".init_array.00101"),
                 ("init_joined", "{k}__attribute__((used, section(\".ini\" \"t_array\"))) static void (*fp)(void) = k;", "2:22", ".init_array"),
                 ("init_macro", "#define SEC \".fini\" \"_array.5\"\n{k}__attribute__((used, section(SEC))) static void (*fp)(void) = k;", "3:22", ".fini_array.5"),
                 ("init_function", "__attribute__((section(\".init\"))) void h(void) \{ \}", "1:16", ".init"),
                 ("fini_prototype", "void h(void) __attribute__((section(\".fini\")));\nvoid h(void) \{ \}", "1:29", ".fini"),
                 ("init_block", "{k}int f(void) \{ __attribute__((section(\".init_array\"))) static void (*fp)(void) = k; return fp != 0; \}", "2:30", ".init_array"),
                 ("init_referenced", "{k}__attribute__((section(\".init_array\"))) static void (*fp)(void) = k;\nint g(void) \{ return fp != 0; \}", "2:16", ".init_array"),
                 ("init_used_earlier", "{k}static void (*fp)(void) __attribute__((used));\n__attribute__((section(\".init_array\"))) static void (*fp)(void) = k;", "3:16", ".init_array"),
                 ("init_later", "{k}extern void (*fp)(void) __attribute__((section(\"mydata\")));\nvoid (*fp)(void) __attribute__((section(\".init_array\"))) = k;", "3:33", ".init_array"),
                 // a tentative definition is one: clang emits a null entry (probe fix-silent-12x s11 f6/p3_tentative, native crashes)
                 ("init_tentative", "{k}void (*fp)(void) __attribute__((section(\".init_array\")));", "2:33", ".init_array"),
                 ("init_earlier_inherited", "{k}extern void (*fp)(void) __attribute__((section(\".init_array\")));\nvoid (*fp)(void) = k;", "2:40", ".init_array"),
                 // queue row 121: the listed exception - a non-pointer `int x = 0` there, native 42 and main 42 (step 1's var_in_init), is refused with the table
                 ("init_int", "__attribute__((section(\".init_array\"))) int x = 0;", "1:16", ".init_array"),
                 // queue row 121: a simple escape after a table's `.` decodes to a table name the linker's `.init_array.*` takes (native 7|42)
                 ("init_dot_backslash", "{k}__attribute__((used, section(\".init_array.\\\\x\"))) static void (*fp)(void) = k;", "2:22", ".init_array.\\x"),
                 ("init_dot_tab", "{k}__attribute__((used, section(\".init_array.\\t\"))) static void (*fp)(void) = k;", "2:22", ".init_array.\t")]) {
        // queue row 121: refused until a startup and exit call is lowered
        rejects(t, "section_{row._0}", "{row._1}{m42}", ".c:{row._2}{tail}{row._3}' at startup or exit")
    }
    // probes: records fix-silent-121 p24, r02, r03, pr_op (native runs the entry or crashes; main converts without it)
    for (row in [("pragma_data", "{k}#pragma clang section data=\".init_array\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"", "2:23", "fp", ".init_array"),
                 ("pragma_fini", "{k}#pragma clang section bss=\"b\" data=\".fini_array\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"", "2:31", "fp", ".fini_array"),
                 ("pragma_text", "#pragma clang section text=\".init\"\nvoid hook(void) \{ \}\n#pragma clang section text=\"\"", "1:23", "hook", ".init"),
                 ("pragma_operator", "{k}_Pragma(\"clang section data=\\\".init\\\" \\\"_array\\\"\")\nvoid (*fp)(void) = k;", "2:1", "fp", ".init_array"),
                 // a pragma's literal is decoded, a hexadecimal escape too (probe fix-silent-12x s7 d_pragma_hex, native 7|42)
                 ("pragma_hex", "{k}#pragma clang section data=\".init_arr\\x61y\"\nvoid (*fp)(void) = k;\n#pragma clang section data=\"\"", "2:23", "fp", ".init_array")]) {
        // queue row 121: a pragma-placed table entry is refused at the pragma as a `section` one
        rejects(t, "section_{row._0}", "{row._1}{m42}", ".c:{row._2}: `{row._3}`: the section '{row._4}' a `#pragma clang section` gives it, which acts outside the C-IR, is not lowered (the C runtime calls through the section '{row._4}' at startup or exit")
    }
    // queue row 121: msvc's CRT runs the `.CRT$X*` tables (`XI`, `XC` at startup, `XP`, `XT` at exit, `XL`, `XD` for threads)
    for (row in [("crt_xcu", "__attribute__((used, section(\".CRT$XCU\")))", "2:22", ".CRT$XCU"), ("crt_xia", "__attribute__((used, section(\".CRT$XIA\")))", "2:22", ".CRT$XIA"),
                 ("crt_xpz", "__attribute__((used, section(\".CRT$XPZ\")))", "2:22", ".CRT$XPZ"), ("crt_xtz", "__attribute__((used, section(\".CRT$XTZ\")))", "2:22", ".CRT$XTZ"),
                 ("crt_xlb", "__attribute__((used, section(\".CRT$XLB\")))", "2:22", ".CRT$XLB"), ("crt_xdu", "__attribute__((used, section(\".CRT$XDU\")))", "2:22", ".CRT$XDU"),
                 ("crt_pragma", "#pragma clang section data=\".CRT$XCU\"\n", "2:23", ".CRT$XCU")]) {
        let c_path = written_source("msvc", row._0, "{k}{row._1} void (*fp)(void) = k;{m42}", "")
        let res <- convert(c_path, path_join(work_root, "msvc_{row._0}"), "msvc")
        // queue row 121: refused on the msvc target
        t |> equal(res.ok, false, "{row._0} converted:\n{res.das_text}")
        t |> equal(res.error |> find(".c:{row._2}: ") >= 0 && res.error |> find("the section '{row._3}' at startup or exit") >= 0, true, "{row._0}: {res.error}")
    }
    // probes: records fix-silent-121 init1 --target msvc: COFF has no `.init_array` table, main converts it and the run prints main's line alone
    let elf_on_msvc = "#include <stdio.h>\nstatic void k(void) \{ printf(\"7|\"); \}\n__attribute__((used, section(\".init_array\"))) static void (*fp)(void) = k;\n#pragma clang section data=\".fini_array\"\nvoid (*gp)(void) = k;\n#pragma clang section data=\"\"\nint main(void) \{ printf(\"42\\n\"); return 0; \}\n"
    let msvc_res <- convert(written_source("msvc", "elf_on_msvc", elf_on_msvc, ""), path_join(work_root, "msvc_elf"), "msvc")
    t |> equal(msvc_res.ok, true, msvc_res.error)
    if (msvc_res.ok) {
        var msvc_out : string
        let msvc_rc = run_tier(msvc_res.das_path, "interp", path_join(work_root, "msvc_elf"), msvc_out, CONVERTED_MODULES, 600.0)
        t |> equal(msvc_rc, 0, msvc_out)
        t |> equal(msvc_out, "42\n")
    }
    // probes: records fix-silent-121 init_noused, emit (clang emits no unused static at -O0 or -O2), other_sec, fn_sec: converted output = native
    let source = "#include <stdio.h>\nstatic void k(void) \{ printf(\"k|\"); \}\n__attribute__((section(\".init_array\"))) static void (*a)(void) = k;\n__attribute__((section(\".init\"))) static void quiet(void) \{ \}\n__attribute__((used, section(\".init_arrayx\"))) static void (*b)(void) = k;\n__attribute__((used, section(\".ctorsfoo\"))) static void (*c)(void) = k;\n__attribute__((used, section(\".initx\"))) static void (*e)(void) = k;\n__attribute__((section(\"mydata\"))) void (*fp)(void) = k;\n__attribute__((section(\".data.x\"))) int g = 35;\n__attribute__((section(\".text.boot\"))) static int boot(void) \{ return 7; \}\nint main(void) \{ fp(); printf(\"%d|42\\n\", boot() + g); return 0; \}\n"
    as_native(t, written_source("kept", "sections_kept", source, ""), path_join(work_root, "sections_kept"))
    // probes: records fix-silent-121 crt_xcu (linux: an ordinary section, native 42, main 42)
    let crt_linux = "#include <stdio.h>\nstatic void k(void) \{ printf(\"7|\"); \}\n__attribute__((used, section(\".CRT$XCU\"))) static void (*fp)(void) = k;\n#pragma clang section data=\".CRT$XIA\"\nvoid (*gp)(void) = k;\n#pragma clang section data=\"\"\nint main(void) \{ printf(\"42\\n\"); return 0; \}\n"
    as_native(t, written_source("kept", "crt_linux", crt_linux, ""), path_join(work_root, "crt_linux"))
    // probes: records fix-silent-121 d_first (a later `section` moves the object out of the table, native 42), a pragma naming another section, an unemitted static, a pragma in `#if 0` or a comment, a `section` over the pragma
    let pragma_kept = "#include <stdio.h>\nstatic void k(void) \{ printf(\"k|\"); \}\nextern void (*fp)(void) __attribute__((section(\".init_array\")));\nvoid (*fp)(void) __attribute__((section(\"mydata\"))) = k;\n#pragma clang section data=\"mydata\" text=\".text.boot\"\nvoid (*gp)(void) = k;\nstatic int boot(void) \{ return 7; \}\n#pragma clang section data=\".init_array\" text=\"\"\nstatic void (*quiet)(void) = k;\n__attribute__((section(\"mydata\"))) void (*hp)(void) = k;\n#pragma clang section data=\"\"\n#if 0\n#pragma clang section data=\".init_array\"\n#endif\n/* #pragma clang section data=\".init_array\" */\nvoid (*ip)(void) = k;\nint main(void) \{ fp(); gp(); hp(); ip(); printf(\"%d|42\\n\", boot()); return 0; \}\n"
    as_native(t, written_source("kept", "pragma_kept", pragma_kept, ""), path_join(work_root, "pragma_kept"))
    rmdir_rec(work_root)
}

[test(description = "a `section` naming a startup table on a declaration that defines nothing places nothing: an `extern` one the unit never defines, a function's prototype, a block's `extern`, and one another unit defines without a section convert as native")]
def test_startup_section_declarations(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_section_declarations", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    // a declaration that defines nothing places nothing: an `extern` one never defined, a function's, a block's `extern`
    // (probes: records fix-silent-121-122-567c574e-review s06 native 42; fix-silent-12x s11 f6/p4_fn_decl, p5_block_extern native 42)
    let declared = "#include <stdio.h>\nstatic void boot(void) \{ printf(\"7|\"); \}\nextern void (*fp)(void) __attribute__((section(\".init_array\")));\nvoid hook(void) __attribute__((section(\".init_array\")));\nint main(void) \{ extern void (*gp)(void) __attribute__((section(\".fini_array\"))); printf(\"42\\n\"); return 0; \}\n"
    as_native(t, written_source("kept", "declared_only", declared, ""), path_join(work_root, "declared_only"))
    // the unit that defines the object without a section places it in no table (probe s06b, native 1)
    let units <- [written_source("kept", "extern_unit", "#include <stdio.h>\nextern void (*fp)(void) __attribute__((section(\".init_array\")));\nint main(void) \{ printf(\"%d\\n\", fp != 0); return 0; \}\n", ""),
        written_source("kept", "defining_unit", "#include <stdio.h>\nstatic void boot(void) \{ printf(\"7|\"); \}\nvoid (*fp)(void) = boot;\n", "")]
    let want = native_run(default_clang(), ["-w", CLANG_DIALECT], units, path_join(work_root, "extern_units_native"), 60.0, array<string>())
    t |> equal(want.built, true, want.output)
    let res <- convert_program(units, path_join(work_root, "extern_units"), "linux")
    t |> equal(res.ok, true, res.error)
    var units_out : string
    t |> equal(run_tier(res.das_path, "interp", path_join(work_root, "extern_units"), units_out, CONVERTED_MODULES, 600.0), want.rc)
    t |> equal(units_out, want.output)
    rmdir_rec(work_root)
}

// C source `source` converted on msvc as `name` prints `want` in the interpreter (msvc builds no native here)
def msvc_prints(t : T?; name, source, want : string) {
    let res <- convert(written_source("msvc", name, source, ""), path_join(work_root, "msvc_{name}"), "msvc")
    t |> equal(res.ok, true, "{name}: {res.error}")
    return if (!res.ok)
    var out : string
    let rc = run_tier(res.das_path, "interp", path_join(work_root, "msvc_{name}"), out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, 0, out)
    t |> equal(out, want, name)
}

[test(description = "msvc's `__declspec(allocate(...))` names its section as `section` does: an ordinary section converts (the object's value as written), a `.CRT$X*` table is refused at the attribute; on linux clang refuses `__declspec` itself")]
def test_startup_section_allocate(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_section_allocate", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    // probes: records fix-silent-121-122-567c574e-review s17 (main converts it), fix-silent-12x s12 s20_struct_alloc
    msvc_prints(t, "allocate_plain", "#include <stdio.h>\nstatic int r = 42;\n#pragma section(\".mydata\", read, write)\n__declspec(allocate(\".mydata\")) int x = 5;\nint main(void) \{ printf(\"%d|%d\\n\", x, r); return 0; \}\n", "5|42\n")
    msvc_prints(t, "allocate_struct", "#include <stdio.h>\nstruct P \{ int a, b; \};\n#pragma section(\".mydata\", read)\n__declspec(allocate(\".mydata\")) const struct P pt = \{ 3, 4 \};\nint main(void) \{ printf(\"%d|%d\\n\", pt.a, pt.b); return 0; \}\n", "3|4\n")
    // probe: records fix-silent-121-122-567c574e-review s02 (clang places the pointer in the CRT's XCU table)
    let crt = "static void k(void) \{ \}\n#pragma section(\".CRT$XCU\", read)\n__declspec(allocate(\".CRT$XCU\")) void (*fp)(void) = k;\nint main(void) \{ return 42; \}\n"
    let res <- convert(written_source("msvc", "allocate_crt", crt, ""), path_join(work_root, "msvc_allocate_crt"), "msvc")
    // queue row 121: refused on the msvc target, at the attribute
    t |> equal(res.ok, false, "allocate_crt converted:\n{res.das_text}")
    t |> equal(res.error |> find(".c:3:12: the attribute 'section', which acts outside the C-IR, is not lowered (the C runtime calls through the section '.CRT$XCU' at startup or exit") >= 0, true, res.error)
    // clang refuses: `__declspec` is not enabled on linux (probe fix-silent-12x s12 s17.linux)
    rejects(t, "allocate_linux", "#pragma section(\".mydata\", read)\n__declspec(allocate(\".mydata\")) int x = 5;\nint main(void) \{ return x; \}\n", ".c:2:1: error: '__declspec' attributes are not enabled")
    rmdir_rec(work_root)
}

[test(description = "msvc's `#pragma data_seg`, `const_seg`, `bss_seg` naming a `.CRT$X*` table, for an object clang gives the pragma's implicit attribute, are refused at the pragma; an ordinary segment, a reset, a popped segment, `code_seg` on a function, `init_seg` and an object clang leaves out convert to the C-IR the unit gives without the pragma lines")]
def test_startup_section_segments(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_section_segments", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let k = "static void k(void) \{ \}\n"
    let m42 = "\nint main(void) \{ return 42; \}\n"
    // probes: records fix-silent-121-122-567c574e-review s03, fix-silent-12x s12 s21_segs (clang's msvc AST: `SectionAttr ... Implicit allocate ".CRT$XCU"` on the object)
    for (row in [("data_seg", "#pragma data_seg(\".CRT$XCU\")\nvoid (*fp)(void) = k;\n#pragma data_seg()", "fp"),
                 ("const_seg", "#pragma const_seg(\".CRT$XIA\")\nvoid (* const fp)(void) = k;", "fp"),
                 ("push", "#pragma data_seg(push, \".CRT$XCU\")\nvoid (*fp)(void) = k;\n#pragma data_seg(pop)", "fp"),
                 ("block_static", "#pragma data_seg(\".CRT$XCU\")\nint g(void) \{ static void (*fp)(void) = k; return fp != 0; \}", "fp")]) {
        let res <- convert(written_source("msvc", "seg_{row._0}", "{k}{row._1}{m42}", ""), path_join(work_root, "msvc_seg_{row._0}"), "msvc")
        // queue row 121: a pragma-placed CRT table entry is refused at the pragma, the startup call lost otherwise
        t |> equal(res.ok, false, "{row._0} converted:\n{res.das_text}")
        t |> equal(res.error |> find(".c:2:9: `{row._2}`: the section '") >= 0 && res.error |> find("a `#pragma data_seg`, `bss_seg` or `const_seg` gives it") >= 0, true, "{row._0}: {res.error}")
    }
    // converting: the C-IR equals the unit's with the pragma lines blank (msvc builds no native here)
    let kept = "{k}#pragma data_seg(\".mine\")\nvoid (*a)(void) = k;\n#pragma data_seg()\n#pragma data_seg(\".CRT$XCU\")\n#pragma data_seg()\nvoid (*b)(void) = k;\n#pragma data_seg(push, \".CRT$XCU\")\n#pragma data_seg(pop)\nvoid (*c)(void) = k;\n#pragma bss_seg(\".CRT$XCU\")\nvoid (*e)(void);\n#pragma bss_seg()\n#pragma code_seg(\".CRT$XCU\")\nvoid h(void) \{ \}\n#pragma code_seg()\n#pragma init_seg(\".CRT$XCU\")\nint main(void) \{ a(); h(); return 42; \}\n"
    let blank = join([for (line in split(kept, "\n")); starts_with(line, "#pragma") ? "" : line], "\n")
    let with_res <- convert(written_source("seg_with", "kept", kept, ""), path_join(work_root, "seg_with"), "msvc")
    let without_res <- convert(written_source("seg_without", "kept", blank, ""), path_join(work_root, "seg_without"), "msvc")
    t |> equal(with_res.ok && without_res.ok, true, "{with_res.error}{without_res.error}")
    t |> equal(with_res.cir_text |> replace("/seg_with/", "/seg_without/"), without_res.cir_text)
    rmdir_rec(work_root)
}

[test(description = "a `section` name's escapes are decoded before the table test: one that decodes to no table converts as native; a numeric escape, which clang refuses in the attribute, fails with clang's error at clang's place", timeout = 1200)]
def test_startup_section_escapes(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_startup_section_escapes", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let k = "static void k(void) \{ \}\n"
    let m42 = "\nint main(void) \{ return 42; \}\n"
    // probes: records fix-silent-121 esc_bs, fix-silent-12x s7 d_init_bs, d_pragma_bs: a name whose escapes decode to no table is an ordinary section (native 7|42)
    let escaped_kept = "#include <stdio.h>\nstatic void k(void) \{ printf(\"7|\"); \}\n__attribute__((used, section(\"my\\\\data\"))) static void (*a)(void) = k;\n__attribute__((used, section(\".init\\\\_array\"))) static void (*b)(void) = k;\n#pragma clang section data=\"my\\\\data\"\nvoid (*c)(void) = k;\n#pragma clang section data=\"\"\nint main(void) \{ a(); printf(\"%d\\n\", 42); return 0; \}\n"
    as_native(t, written_source("kept", "escaped_kept", escaped_kept, ""), path_join(work_root, "escaped_kept"))
    // clang refuses: a numeric escape in a `section` name (`invalid escape sequence '\x5f' in an unevaluated string literal`), at clang's place
    rejects(t, "section_hex_escape", "{k}__attribute__((used, section(\".init\\x5f\" \"array\"))) static void (*fp)(void) = k;{m42}", ".c:2:36: error: invalid escape sequence '\\x5f' in an unevaluated string literal")
    rmdir_rec(work_root)
}

[test(description = "a `#pragma clang section` a macro's `_Pragma` spells - plain, nested, `_Pragma(#x)` of the argument, redefined between uses - or whose operands macros spell on the `#pragma` line - a pair, a keyword, `=`, function-like, nested, pasted, stringized - is placed by the section the expansion names: a startup table is refused at the macro's use, another section converts as native; a macro after `=` is clang's error")]
def test_startup_section_macros(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_startup_section_macros", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let k = "static void k(void) \{ \}\n"
    let m42 = "\nint main(void) \{ return 42; \}\n"
    // probes: records fix-silent-122 s2 pm, pn_nested, pf_arg, pr_redef (native runs the entry; the JSON puts the pragma at the macro's use, the name read from the definition libclang gives)
    let sec = "#define SEC _Pragma(\"clang section data=\\\".init_array\\\"\")\n"
    let mydata = "#define SEC _Pragma(\"clang section data=\\\"mydata\\\"\")\n"
    for (row in [("macro", "{sec}SEC\n", "3:1"), ("macro_nested", "{sec}#define S2 SEC\nS2\n", "4:1"),
                 ("macro_argument", "#define P(x) _Pragma(#x)\nP(clang section data=\".init_array\")\n", "3:1"),
                 ("macro_redefined", "{mydata}SEC\nint a = 1;\n#undef SEC\n{sec}SEC\n", "7:1")]) {
        // queue row 121: a table entry a macro's `_Pragma` places is refused at the macro's use as a `section` one
        rejects(t, "section_pragma_{row._0}", "{k}{row._1}void (*fp)(void) = k;{m42}", ".c:{row._2}: `fp`: the section '.init_array' a `#pragma clang section` gives it, which acts outside the C-IR, is not lowered (the C runtime calls through the section '.init_array' at startup or exit")
    }
    // probes: records fix-silent-122 s2 pm_mydata, pn_nested_mydata, pf_arg_mydata (a macro's `_Pragma` naming another section, native k|k|k|42)
    let macro_kept = "#include <stdio.h>\nstatic void k(void) \{ printf(\"k|\"); \}\n#define SEC _Pragma(\"clang section data=\\\"mydata\\\"\")\nSEC\nvoid (*fp)(void) = k;\n#define S2 SEC\nS2\nvoid (*gp)(void) = k;\n#define P(x) _Pragma(#x)\nP(clang section data=\"mydata\")\nvoid (*hp)(void) = k;\nint main(void) \{ fp(); gp(); hp(); printf(\"42\\n\"); return 0; \}\n"
    as_native(t, written_source("kept", "macro_kept", macro_kept, ""), path_join(work_root, "macro_kept"))
    // probes: records fix-silent-12x s8 d2_table_macro, d2_head, d2_eq, d2_fn, d2_nested, d2_nested_fn, d2_residual_paste, d2_stringize (a `#pragma clang section` whose operands a macro spells, read after expansion; native 7|42, d2_nested_fn native 42 then 7| at exit)
    for (row in [("pair", "#define SP data=\".init_array\"\n#pragma clang section SP", "3:23", ".init_array"),
                 ("head", "#define H data=\n#pragma clang section H \".init_array\"", "3:23", ".init_array"),
                 ("equals", "#define EQ =\n#pragma clang section data EQ \".init_array\"", "3:23", ".init_array"),
                 ("function_like", "#define ID(x) x\n#pragma clang section ID(data)=\".init_array\"", "3:23", ".init_array"),
                 ("nested", "#define SP data=\".init_array\"\n#define SP2 SP\n#pragma clang section SP2", "4:23", ".init_array"),
                 ("nested_function_like", "#define ID(x) x\n#define KW ID(data)\n#pragma clang section KW = \".fini_array\"", "4:23", ".fini_array"),
                 ("pasted", "#define CAT(a, b) a##b\n#pragma clang section CAT(da, ta)=\".init_array\"", "3:23", ".init_array"),
                 ("stringized", "#define P(k, v) k = #v\n#pragma clang section P(data, .init_array)", "3:23", ".init_array")]) {
        // queue row 121: a table entry a pragma's macro-spelled operands place is refused at the pragma as a `section` one
        rejects(t, "section_pragma_operands_{row._0}", "{k}{row._1}\nvoid (*fp)(void) = k;{m42}", ".c:{row._2}: `fp`: the section '{row._3}' a `#pragma clang section` gives it, which acts outside the C-IR, is not lowered (the C runtime calls through the section '{row._3}' at startup or exit")
    }
    // clang refuses: a macro after `=` is not expanded (probe fix-silent-12x s8 d2_name_macro)
    rejects(t, "section_pragma_name_macro", "{k}#define NAME \".init_array\"\n#pragma clang section data=NAME\nvoid (*fp)(void) = k;{m42}", ".c:3:28: error: expected string literal in pragma clang section")
    // probes: records fix-silent-12x s8 d2_macro_pair, d2_redef, d2_operands_kept: macro-spelled operands naming another section convert as native
    let operands_kept = "#include <stdio.h>\nstatic void k(void) \{ printf(\"k|\"); \}\n#define SP data=\"mydata\"\n#define ID(x) x\n#define CAT(a, b) a##b\n#pragma clang section SP\nvoid (*fp)(void) = k;\n#pragma clang section ID(data)=\".md\"\nvoid (*gp)(void) = k;\n#pragma clang section CAT(b, ss)=\".mb\"\nint z;\n#pragma clang section data=\"\" bss=\"\"\nint main(void) \{ fp(); gp(); printf(\"%d|42\\n\", z); return 0; \}\n"
    as_native(t, written_source("kept", "operands_kept", operands_kept, ""), path_join(work_root, "operands_kept"))
    rmdir_rec(work_root)
}

[test(description = "a `#pragma clang section` whose operands give the dumper no text - `_Pragma(#x)` of a macro argument, a pasted operand, a pasted `_Pragma` - is placed by the name clang's text dump gives the declaration: a startup table is refused at the macro's use, on linux and msvc, in a header or the main file, another name converts as native")]
def test_startup_section_dumped(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_startup_section_dumped", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let k = "#include <stdio.h>\nstatic void k(void) \{ printf(\"7|\"); \}\n"
    let pr = "#define PR(x) _Pragma(#x)\n"
    let m42 = "\n#pragma clang section data=\"\"\nint main(void) \{ printf(\"42\\n\"); return 0; \}\n"
    // probes: records fix-silent-12x s9 i2_sec_tbl, i2_paste, i2_paste_op (native 7|42; main converts to 42)
    for (row in [("argument", "{pr}#define TBL data=\".init_array\"\n#define SEC(x) PR(clang section x)\nSEC(TBL)", "6:1", ".init_array"),
                 ("pasted_operand", "{pr}#define SEC(a, b) PR(clang section a##b=\".init_array\")\nSEC(da, ta)", "5:1", ".init_array"),
                 ("pasted_operator", "#define CAT(a, b) a##b\n#define SEC CAT(_Pra, gma)(\"clang section data=\\\".fini_array\\\"\")\nSEC", "5:1", ".fini_array")]) {
        // queue row 121: a table entry such a pragma places is refused at the macro's use as a `section` one
        rejects(t, "section_dumped_{row._0}", "{k}{row._1}\nvoid (*fp)(void) = k;{m42}", ".c:{row._2}: `fp`: the section '{row._3}' a `#pragma clang section` gives it, which acts outside the C-IR, is not lowered (the C runtime calls through the section '{row._3}' at startup or exit")
    }
    // probes: records fix-silent-12x s9 i2_sec_mydata, i2_paste_mydata (native 7|42)
    let kept = "{k}{pr}#define MYD data=\"mydata\"\n#define SEC(x) PR(clang section x)\nSEC(MYD)\nvoid (*fp)(void) = k;\n#define SEC2(a, b) PR(clang section a##b=\".md\")\nSEC2(da, ta)\nvoid (*gp)(void) = k;\n#define CAT(a, b) a##b\nCAT(_Pra, gma)(\"clang section bss=\\\".mb\\\"\")\nint z;\n#pragma clang section data=\"\" bss=\"\"\nint main(void) \{ fp(); gp(); printf(\"%d|42\\n\", z); return 0; \}\n"
    as_native(t, written_source("kept", "dumped_kept", kept, ""), path_join(work_root, "dumped_kept"))
    // two such pragmas, one in a header with two declarations (one a macro spells), one in the main file: each
    // declaration takes its own pragma's name (probe fix-silent-12x s9 i2_two, native 7|7|7|7|42)
    let header = "{pr}#define SEC(x) PR(clang section x)\n#define MYD data=\"mydata\"\n#define TBL data=\".init_array\"\nstatic void k(void);\nSEC(HSEC)\nvoid (*hp)(void) = k;\n#define DECL(n) void (*n)(void) = k;\nDECL(ip)\n#pragma clang section data=\"\"\n"
    let two_main = "#include <stdio.h>\n#include \"two.h\"\nstatic void k(void) \{ printf(\"7|\"); \}\nSEC(MSEC)\nvoid (*fp)(void) = k; void (*gp)(void) = k;\n#pragma clang section data=\"\"\nint main(void) \{ hp(); ip(); fp(); gp(); printf(\"42\\n\"); return 0; \}\n"
    mkdir(path_join(work_root, "rejected"))
    fwrite(path_join(path_join(work_root, "rejected"), "two.h"), "#define HSEC MYD\n{header}")
    // queue row 121: the main file's table, the header's other name read first
    rejects(t, "section_dumped_main", two_main |> replace("SEC(MSEC)", "SEC(TBL)"), ".c:4:1: `fp`: the section '.init_array' a `#pragma clang section` gives it")
    mkdir(path_join(work_root, "kept"))
    fwrite(path_join(path_join(work_root, "kept"), "two.h"), "#define HSEC MYD\n{header}")
    as_native(t, written_source("kept", "dumped_two", two_main |> replace("SEC(MSEC)", "SEC(MYD)"), ""), path_join(work_root, "dumped_two"))
    let header_dir = path_join(work_root, "header")
    mkdir(header_dir)
    fwrite(path_join(header_dir, "two.h"), "#define HSEC TBL\n{header}")
    let header_res <- convert(written_source("header", "dumped_header", two_main |> replace("SEC(MSEC)", "SEC(MYD)"), ""), path_join(work_root, "dumped_header"), "linux")
    // queue row 121: the header's table, the declaration a macro spells after the one written out
    t |> equal(header_res.ok, false, "dumped_header converted:\n{header_res.das_text}")
    t |> equal(header_res.error |> find("two.h:7:1: `hp`: the section '.init_array' a `#pragma clang section` gives it") >= 0, true, header_res.error)
    // msvc: its CRT table through such a macro is refused, an ELF table name is an ordinary section (probe fix-silent-12x s9 i2_msvc, main 42)
    let crt = "{k}{pr}#define TBL data=\".CRT$XCU\"\n#define SEC(x) PR(clang section x)\nSEC(TBL)\nvoid (*fp)(void) = k;{m42}"
    let crt_res <- convert(written_source("msvc", "dumped_crt", crt, ""), path_join(work_root, "msvc_dumped_crt"), "msvc")
    // queue row 121: refused on the msvc target
    t |> equal(crt_res.ok, false, "dumped_crt converted:\n{crt_res.das_text}")
    t |> equal(crt_res.error |> find(".c:6:1: `fp`: the section '.CRT$XCU' a `#pragma clang section`") >= 0, true, crt_res.error)
    let elf_res <- convert(written_source("msvc", "dumped_elf", crt |> replace(".CRT$XCU", ".init_array"), ""), path_join(work_root, "msvc_dumped_elf"), "msvc")
    t |> equal(elf_res.ok, true, elf_res.error)
    if (elf_res.ok) {
        var elf_out : string
        let elf_rc = run_tier(elf_res.das_path, "interp", path_join(work_root, "msvc_dumped_elf"), elf_out, CONVERTED_MODULES, 600.0)
        t |> equal(elf_rc, 0, elf_out)
        t |> equal(elf_out, "42\n")
    }
    rmdir_rec(work_root)
}

// the helpers the entry-size tests call: `t(k)` appends a digit to `r`, `h()` adds 101
let private ENTRY_HEAD = "#include <stdio.h>\nstatic int r = 42;\nstatic int t(int k) \{ r = r * 10 + k; return 1; \}\nstatic int h(void) \{ r += 101; return 1; \}\n"

[test]
def test_entry_size_expressions(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_entry_sizes", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    // queue row 122: a definition's parameter size expressions run on every entry, in parameter
    // order (C99 6.9.1p10); probes: records fix-silent-122 s1 m01-m18 and s3
    let head = ENTRY_HEAD
    for (row in [
        ("call", "static int f(int a[h()]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("incdec", "static int f(int n, int a[n++]) \{ return n + a[0]; \}\nstatic int g(int n, int a[n = 7]) \{ return n + a[0]; \}\nstatic int k(int n, int a[n += 2]) \{ return n + a[0]; \}\nint main(void) \{ int b[9] = \{0\}; printf(\"%d %d %d\\n\", f(3, b), g(1, b), k(1, b)); return 0; \}\n"),
        ("comma_ternary", "static int x = 1;\nstatic int f(int a[(t(1), 2)]) \{ return a[0]; \}\nstatic int g(int a[x ? t(2) : t(3)]) \{ return a[0]; \}\nint main(void) \{ int b[3] = \{0\}; f(b); g(b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("earlier_param", "static int g(int n) \{ r += n; return 1; \}\nstatic int f(int n, int a[g(n)]) \{ return a[0]; \}\nint main(void) \{ int b[3] = \{0\}; f(5, b); f(7, b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("static_qualifiers", "static int f(int a[static t(1)]) \{ return a[0]; \}\nstatic int g(int a[const t(2)]) \{ return a[0]; \}\nstatic int k(int a[volatile restrict t(3)]) \{ return a[0]; \}\nint main(void) \{ int b[3] = \{0\}; f(b); g(b); k(b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("star_prototype", "static int f(int a[*]);\nstatic int f(int a[h()]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("sizeof", "static int f(int a[t(1)]) \{ return (int)sizeof(a) + (int)sizeof(*a); \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b)); printf(\"%d\\n\", r); return 0; \}\n"),
        ("order", "static int f(int a[t(1)], int b[t(2)], int c[t(3)]) \{ return a[0] + b[0] + c[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b, b, b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("twice_pointer", "static int f(int a[t(1)]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; int (*fp)(int *) = f; f(b); fp(b); f(b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("definition_only", "int f(int a[t(1)]);\nint g(int a[]);\nint main(void) \{ int b[1] = \{0\}; f(b); g(b); printf(\"%d\\n\", r); return 0; \}\nint f(int a[]) \{ return a[0]; \}\nint g(int a[t(2)]) \{ return a[0]; \}\n"),
        ("knr", "static int f(a) int a[t(1)]; \{ return a[0]; \}\nstatic int g(a, b) int b[t(3)]; int a[t(2)]; \{ return a[0] + b[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); g(b, b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("returns_function_pointer", "static int f(int n, int a[t(n)]) \{ typedef int T; T z = a[0]; return z; \}\nstatic void (*ret_vm(int a[t(7)]))(void) \{ return 0; \}\nint main(void) \{ int b[1] = \{0\}; f(4, b); ret_vm(b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("prototype_scope", "static int cb(int *a) \{ return a[0]; \}\nstatic int f(int (*c)(int a[t(1)]), int *b) \{ return c(b); \}\nint main(void) \{ int b[1] = \{0\}; f(cb, b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("same_line_body", "#define TWICE(x) ((x) + (x))\nstatic int f(int a[h()]) \{ static int s = 3 * 4; int z = TWICE(a[0]) + s; return z; \}\nint main(void) \{ int b[1] = \{1\}; printf(\"%d \", f(b)); printf(\"%d\\n\", r); return 0; \}\n"),
        ("shadow_global", "static int g = 2;\nstatic int f(int a[t(g)], int g) \{ return a[0] + g; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}\n"),
        ("shadow_global_knr", "int g = 2;\nstatic int f(a, g) int a[t(g)]; int g; \{ return g + a[0]; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b, 5)); printf(\"%d\\n\", r); return 0; \}\n"),
        ("knr_scope", "static int f(a, n) int n; int a[t(n)]; \{ return a[0] + n; \}\nstatic int g(a, b) int a[t(1)], b[t(2)]; \{ return a[0] + b[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b, 3); g(b, b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("macro_after", "#define H() t(1)\nstatic int f(int a[H()]) \{ return a[0]; \}\n#undef H\n#define H() t(9)\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r + H() * 0); return 0; \}\n"),
        ("several_definitions", "static int f(int a[t(1)], int b[t(2)]) \{ return a[0] + b[0]; \}\nstatic int g(int n, int a[t(n)], int b[t(4)]) \{ return a[0] + b[0]; \}\nstatic int k(int a[t(5)]) \{ return a[0]; \} static int m(int a[t(6)], int b[t(7)]) \{ return a[0] + b[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b, b); g(3, b, b); k(b); m(b, b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("bound_tokens", "static int u(const char *s) \{ r += s[0]; return 1; \}\nstatic int f(int a[ /* ] */ t(1)]) \{ return a[0]; \}\nstatic int g(int a[u(\"]\") + u(\"[\")]) \{ return a[0]; \}\nstatic int k(int a<: t(2) :>) \{ return a[0]; \}\nstatic int m(int a[t\\\n(3)], int c[static /* [ */ const t(4)]) \{ return a[0] + c[0]; \}\nstatic int p(int (a)[t(5)]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); g(b); k(b); m(b, b); p(b); printf(\"%d\\n\", r); return 0; \}\n"),
        ("pure", "#define N 4\ntypedef double D;\nstatic int f(int n, int a[n]) \{ return a[0] + n; \}\nstatic int g(int a[N + 1]) \{ return a[1]; \}\nstatic int k(int n, int a[n * 2 + r]) \{ return a[0]; \}\nstatic int m(int a[sizeof(D)], int n, int c[n > 0 ? n : 1]) \{ return a[0] + c[0]; \}\nstatic int p(int a[], int c[static 4]) \{ return a[0] + c[1]; \}\nint main(void) \{ int b[5] = \{1, 2, 0, 0, 0\}; printf(\"%d %d %d %d %d %d\\n\", f(2, b), g(b), k(1, b), m(b, 2, b), p(b, b), r); return 0; \}\n")]) {
        as_native(t, written_source("entry", row._0, "{head}{row._1}", ""), path_join(work_root, "entry_{row._0}"))
    }
    // a header's definition and the main file's, or two headers', with a parameter at one offset (39),
    // and one header two units include (native 4212, 4213, `422 422`)
    let entry_dir = path_join(work_root, "entry")
    fwrite(path_join(entry_dir, "t_entry.h"), "#ifndef T_ENTRY_H\n#define T_ENTRY_H\n{head}#endif\n")
    for (h, at in ["h1_entry.h", "h2_entry.h", "h3_entry.h"], range(1, 4)) {
        fwrite(path_join(entry_dir, h), "#include \"t_entry.h\"\nstatic int f{at}(int a[t({at})]) \{ return a[0]; \}\n")
    }
    as_native(t, written_source("entry", "header_and_main", "#include \"t_entry.h\"\nstatic int g9(int a[t(2)]) \{ return a[0]; \}\n#include \"h1_entry.h\"\nint main(void) \{ int b[1] = \{0\}; f1(b); g9(b); printf(\"%d\\n\", r); return 0; \}\n", ""), path_join(work_root, "entry_header_and_main"))
    as_native(t, written_source("entry", "two_headers", "#include \"h3_entry.h\"\n#include \"h1_entry.h\"\nint main(void) \{ int b[1] = \{0\}; f1(b); f3(b); printf(\"%d\\n\", r); return 0; \}\n", ""), path_join(work_root, "entry_two_headers"))
    let units <- [written_source("entry", "unit_a", "#include \"h2_entry.h\"\nint other(void);\nint main(void) \{ int b[1] = \{0\}; f2(b); other(); printf(\"%d\\n\", r); return 0; \}\n", ""),
        written_source("entry", "unit_b", "#include \"h2_entry.h\"\nint other(void) \{ int b[1] = \{0\}; f2(b); return printf(\"%d \", r); \}\n", "")]
    let want = native_run(default_clang(), ["-w", CLANG_DIALECT], units, path_join(work_root, "entry_units_native"), 60.0, array<string>())
    t |> equal(want.built, true, want.output)
    let res <- convert_program(units, path_join(work_root, "entry_units"), "linux")
    t |> equal(res.ok, true, res.error)
    var units_out : string
    t |> equal(run_tier(res.das_path, "interp", path_join(work_root, "entry_units"), units_out, CONVERTED_MODULES, 600.0), want.rc)
    t |> equal(units_out, want.output)
    // a column past the inserted statements on the body's line is the source's (`{` at 26, `__asm__` at 28);
    // spec: docs/c-ir-spec.md:184 (inline asm out of scope)
    rejects(t, "entry_column", "{head}static int f(int a[h()]) \{ __asm__(\"nop\"); return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; return f(b); \}\n", ".c:5:28: ")
    // spec: docs/very-detailed-plan.md:33 (C99 minus VLAs): an inner bound or a pointer to a VLA stays a variably modified type
    rejects(t, "entry_inner_bound", "{head}static int f(int a[h()][t(2)]) \{ return a[1][0]; \}\nint main(void) \{ int b[4] = \{0\}; return f((void *)b); \}\n", "a variable-length array is not lowered (out of scope in v1)")
    // spec: docs/very-detailed-plan.md:33 (C99 minus VLAs)
    rejects(t, "entry_inner_only", "{head}static int f(int a[][t(2) + 1]) \{ return a[1][0]; \}\nint main(void) \{ int b[6] = \{0\}; return f((void *)b); \}\n", "a variable-length array is not lowered (out of scope in v1)")
    // spec: docs/very-detailed-plan.md:33 (C99 minus VLAs)
    rejects(t, "entry_pointer_to_vla", "{head}static int f(int (*p)[t(3) + 1]) \{ return p[1][0]; \}\nint main(void) \{ int b[4] = \{0\}; return f((void *)b); \}\n", "a variable-length array is not lowered (out of scope in v1)")
    // spec: docs/very-detailed-plan.md:33 (C99 minus VLAs): the size names a VLA type
    rejects(t, "entry_sizeof_vla", "{head}static int f(int n, int a[sizeof(int[t(n)])]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; return f(3, b); \}\n", ".c:5:38: `int[t(n)]`: a variable-length array is not lowered (out of scope in v1)")
    // spec: docs/very-detailed-plan.md:33 (C99 minus VLAs): in a body too the place is the VLA's size
    rejects(t, "sizeof_vla_body", "{head}static int f(int n) \{ return (int)sizeof(int[t(n)]); \}\nint main(void) \{ return f(3); \}\n", ".c:5:46: `int[t(n)]`: a variable-length array is not lowered (out of scope in v1)")
    // clang refuses: a size clang rejects fails at clang's place in the source, never in a helper's text
    rejects(t, "entry_undeclared", "{head}static int f(int a[u(1)]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; return f(b); \}\n", ".c:5:20: error: call to undeclared function 'u'")
    // clang refuses
    rejects(t, "entry_incomplete", "{head}struct S;\nstatic int f(int a[sizeof(struct S) + t(1)]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; return f(b); \}\n", ".c:6:20: error: invalid application of 'sizeof' to an incomplete type 'struct S'")
    // a diagnostic a pragma makes an error is no error in a helper either (native 421)
    as_native(t, written_source("entry", "pragma_error", "{head}#pragma clang diagnostic error \"-Wunused-value\"\nstatic int f(int a[(t(1), 2)]) \{ return a[0]; \}\nint main(void) \{ int b[2] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n", ""), path_join(work_root, "entry_pragma_error"))
    // queue row 129: a macro defined again inside the body expands another size after the `}` (native 421)
    rejects(t, "entry_macro_redefined", "{head}#define H() t(1)\nstatic int f(int a[H()]) \{\n#undef H\n#define H() t(9)\n  return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n", ".c:6:20: a parameter size spelled through a macro defined again")
    // queue row 129: a definition a macro expands has no `}` of the file to append to
    rejects(t, "entry_macro_definition", "{head}#define DEF(name) static int name(int a[h()]) \{ return a[0]; \}\nDEF(f)\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n", "a parameter size whose brackets or definition a macro expands")
    // queue row 129: brackets a macro spells are no tokens of the file
    rejects(t, "entry_macro_brackets", "{head}#define SIZE(x) [x]\nstatic int f(int a SIZE(h())) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n", "a parameter size whose brackets or definition a macro expands")
    rmdir_rec(work_root)
}

[test(description = "a K&R definition whose declaration list orders its parameters unlike its identifier list, and code after a sized definition's `}` on its line - another definition, a macro use, a tab, `};` with no line break at the end, CRLF lines - convert as native; a table entry there is refused at clang's place")]
def test_entry_size_order_and_line(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_entry_order", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let head = ENTRY_HEAD
    // queue row 122: probes records fix-silent-121-122-567c574e-review n01, n02, n36 (native `35 423`, `35 4235`, `35 425`), n35
    for (row in [
        ("knr_decl_order", "static int f(a, n, m) int m; int n; int a[t(n)]; \{ return n * 10 + m; \}\nstatic int g(a, n, m) int m; int n; int a[t(n) + t(m)]; \{ return n * 10 + m; \}\nstatic int k(a, n, m) int m; int n; int a[t(m)]; \{ return n * 10 + m; \}\nint main(void) \{ int b[1] = \{0\}; int v = f(b, 3, 5); printf(\"%d %d|\", v, r); r = 42; v = g(b, 3, 5); printf(\"%d %d|\", v, r); r = 42; v = k(b, 3, 5); printf(\"%d %d\\n\", v, r); return 0; \}\n"),
        ("knr_permutations", "static int f0(a, n, m) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f1(a, n, m) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f2(a, m, n) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f3(a, m, n) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f4(n, a, m) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f5(n, a, m) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f6(n, m, a) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f7(n, m, a) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f8(m, a, n) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f9(m, a, n) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f10(m, n, a) int m; int n; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nstatic int f11(m, n, a) int n; int m; int a[(t(n), t(m))]; \{ return n * 10 + m; \}\nint main(void) \{ int b[1] = \{0\}; int v; v = f0(b, 3, 5); printf(\"%d %d|\", v, r); r = 42; v = f1(b, 3, 5); printf(\"%d %d|\", v, r); r = 42; v = f2(b, 5, 3); printf(\"%d %d|\", v, r); r = 42; v = f3(b, 5, 3); printf(\"%d %d|\", v, r); r = 42; v = f4(3, b, 5); printf(\"%d %d|\", v, r); r = 42; v = f5(3, b, 5); printf(\"%d %d|\", v, r); r = 42; v = f6(3, 5, b); printf(\"%d %d|\", v, r); r = 42; v = f7(3, 5, b); printf(\"%d %d|\", v, r); r = 42; v = f8(5, b, 3); printf(\"%d %d|\", v, r); r = 42; v = f9(5, b, 3); printf(\"%d %d|\", v, r); r = 42; v = f10(5, 3, b); printf(\"%d %d|\", v, r); r = 42; v = f11(5, 3, b); printf(\"%d %d|\", v, r); r = 42; printf(\"\\n\"); return 0; \}\n"),
        ("n35_after_close", "static int f(int a[t(1)]) \{ return a[0]; \} static int g(int n) \{ return n + 1; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g(1)); printf(\"%d\\n\", r); return 0; \}\n"),
        ("two_on_line", "static int f(int a[t(1)]) \{ return a[0]; \} static int g(int a[t(2)]) \{ return a[0]; \} static int k(int n) \{ return n * 2; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g(b) + k(3)); printf(\"%d\\n\", r); return 0; \}\n"),
        ("three_on_line", "static int f(int a[t(1)]) \{ return a[0]; \} static int g(int a[t(2)]) \{ return a[0]; \} static int k(int a[t(3)], int n) \{ return a[0] + n; \} static int z = 9;\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g(b) + k(b, z)); printf(\"%d\\n\", r); return 0; \}\n"),
        ("macro_after_close", "#define TWO (1 + 1)\nstatic int f(int a[t(1)]) \{ return a[0]; \} static int g(void) \{ return TWO; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g()); printf(\"%d\\n\", r); return 0; \}\n"),
        ("tab_after_close", "static int f(int a[t(1)]) \{ return a[0]; \}\tstatic int g(int n) \{ return n + 1; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g(1)); printf(\"%d\\n\", r); return 0; \}\n")]) {
        as_native(t, written_source("entry", row._0, "{head}{row._1}", ""), path_join(work_root, "entry_{row._0}"))
    }
    // a column past a helper on its line is the source's, a place there clang's; `};` and no line break at the end, CRLF lines
    // (probes: records fix-silent-121-122-567c574e-review n28 native `5 421`, n29 `2 4225`, n10)
    as_native(t, written_source("entry", "n28_noeol", "{head}int main(void);\nstatic int f(int a[t(1)]) \{ return a[0]; \}; static int g = 5;\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b) + g); printf(\"%d\\n\", r); return 0; \}\nstatic int k(int a[t(3)]) \{ return a[0]; \}", ""), path_join(work_root, "entry_n28_noeol"))
    as_native(t, written_source("entry", "n29_crlf", "#include <stdio.h>\r\nstatic int r = 42;\r\nstatic int t(int k) \{ r = r * 10 + k; return 1; \}\r\nstatic int f(int n,\r\n    int a[t(n)]) \{ return n; \} static int g(int a[t(5)]) \{ return a[0]; \}\r\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(2, b) + g(b)); printf(\"%d\\n\", r); return 0; \}\r\n", ""), path_join(work_root, "entry_n29_crlf"))
    // queue row 121: a startup table entry after a sized definition on its line, refused at clang's place of the attribute
    rejects(t, "entry_after_close_place", "{head}static void boot(void) \{ r = 7; \}\nstatic int f(int a[t(1)]) \{ return a[0]; \} static void (*fp)(void) __attribute__((used, section(\".init_array\"))) = boot;\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n", ".c:6:89: the attribute 'section'")
    rmdir_rec(work_root)
}

[test(description = "a sized definition whose body defines again or undefines a macro its parameters spell outside the size, or that lies in a file the unit includes more than once, is refused at the size when the size may have an effect, never with clang's error of the helper; with pure sizes it converts as native")]
def test_entry_size_redefined(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_entry_redefined", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let head = ENTRY_HEAD
    let tail = "a parameter size that may have an effect is not lowered where a macro the definition's parameters spell is defined again before the end of its body"
    let main_n = "int main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(3, b)); printf(\"%d\\n\", r); return 0; \}\n"
    let main_b = "int main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(b)); printf(\"%d\\n\", r); return 0; \}\n"
    // probes: records fix-silent-121-122-567c574e-review n05, n06, n07 (native `4 424`, `5 423`, `0 422`); a macro a parameter's macro expands (fix-silent-12x s12)
    for (row in [("n05_type", "#define T int\nstatic int f(T n, int a[t(sizeof n)]) \{\n#undef T\n#define T char\n  T c = 1; return n + c; \}\n{main_n}", "6:25"),
                 ("n06_name", "static int f(int n, int a[t(n)]) \{\n#define n 5\n  return n; \}\n#undef n\n{main_n}", "5:27"),
                 ("n07_undef", "#define SZ t(2)\nstatic int f(int a[SZ]) \{\n#undef SZ\n  return a[0]; \}\n{main_b}", "6:20"),
                 ("nested_type", "#define U int\n#define T U\nstatic int f(T n, int a[t(sizeof n)]) \{\n#undef U\n#define U char\n  return n; \}\n{main_n}", "7:25")]) {
        // queue row 129: the sizes are not read from the cursor tree
        rejects(t, "entry_redefined_{row._0}", "{head}{row._1}", ".c:{row._2}: {tail}")
    }
    // pure sizes add no entry statement: no helper, converted as native
    for (row in [("n05_pure", "#define T int\nstatic int f(T n, int a[sizeof n]) \{\n#undef T\n#define T char\n  T c = 1; return n + c; \}\n{main_n}"),
                 // the body reads no `n`: a macro `n` read where a parameter `n` is in scope is another divergence (probe fix-silent-12x s12 d1)
                 ("n06_pure", "static int f(int n, int a[n]) \{\n#define n 5\n  return a[0] + 1; \}\n#undef n\n{main_n}"),
                 ("n07_pure", "#define SZ 2\nstatic int f(int a[SZ]) \{\n#undef SZ\n  return a[0]; \}\n{main_b}")]) {
        as_native(t, written_source("entry", row._0, "{head}{row._1}", ""), path_join(work_root, "entry_{row._0}"))
    }
    // probe n31: a sized definition in a file included twice (native `4212`); its pure form converts as native
    let twice = "{head}#define NAME f1\n#define K 1\n#include \"n31.def\"\n#undef NAME\n#undef K\n#define NAME f2\n#define K 2\n#include \"n31.def\"\nint main(void) \{ int b[1] = \{0\}; f1(b); f2(b); printf(\"%d\\n\", r); return 0; \}\n"
    mkdir(path_join(work_root, "twice"))
    fwrite(path_join(work_root, "twice/n31.def"), "static int NAME(int a[t(K)]) \{ return a[0]; \}\n")
    fwrite(path_join(work_root, "twice/n31_pure.def"), "static int NAME(int a[K]) \{ return a[0] + K; \}\n")
    let res <- convert(written_source("twice", "n31_twice", twice, ""), path_join(work_root, "n31_twice"), "linux")
    // queue row 129: the sizes are not read from the cursor tree
    t |> equal(res.ok, false, "n31_twice converted:\n{res.das_text}")
    t |> equal(res.error |> find("n31.def:1:23: a parameter size that may have an effect is not lowered where the definition lies in a file the unit includes more than once") >= 0 && res.error |> find("__c2das") < 0, true, res.error)
    as_native(t, written_source("twice", "n31_pure", twice |> replace("n31.def", "n31_pure.def") |> replace("f1(b); f2(b); printf(\"%d\\n\", r)", "printf(\"%d %d\\n\", f1(b), f2(b))"), ""), path_join(work_root, "n31_pure"))
    // a macro a header included in the body defines again, which no text of the definition's file shows: a parameter it retypes is
    // refused by the helper's parameter types; clang's error of the helper becomes the refusal at the size, no helper name or column of
    // the copy in it
    mkdir(path_join(work_root, "rejected"))
    fwrite(path_join(work_root, "rejected/redef_n.h"), "#define n 5\n")
    fwrite(path_join(work_root, "rejected/redef_t.h"), "#undef T\n#define T long\n")
    // queue row 129: the sizes are not read from the cursor tree
    rejects(t, "entry_redefined_header_type", "{head}#define T int\nstatic int f(const T n, int a[t(sizeof n)]) \{\n#include \"redef_t.h\"\n  return n; \}\n{main_n}", ".c:6:31: {tail}")
    // the same parameter with no header converts as native (`3 424`)
    as_native(t, written_source("entry", "const_type_kept", "{head}#define T int\nstatic int f(const T n, int a[t(sizeof n)]) \{\n  return n; \}\n{main_n}", ""), path_join(work_root, "entry_const_type_kept"))
    // queue row 129: the sizes are not read from the cursor tree
    rejects(t, "entry_redefined_header", "{head}static int f(int n, int a[t(n)]) \{\n#include \"redef_n.h\"\n  return n; \}\n#undef n\n{main_n}", ".c:5:27: a parameter size is not lowered where clang cannot read it after the definition's `}`")
    rmdir_rec(work_root)
}

[test(description = "the overlay of the entry statements names any file path: a main file whose name holds a quote, a double quote, a backslash, a blank, a tab, UTF-8, `#`, `:` or `\{` converts as native")]
def test_entry_overlay_paths(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_entry_paths", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    // probe: records fix-silent-121-122-567c574e-review n33 (`it's.c`, native `143`, refused as an invalid overlay file)
    let source = "{ENTRY_HEAD}static int f(int a[h()]) \{ return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; f(b); printf(\"%d\\n\", r); return 0; \}\n"
    for (name in ["it's", "dq\"uote", "back\\slash", "sp ace", "tab\tbed", "ünï", "#hash", "co:lon", "\{brace"]) {
        as_native(t, written_source("paths", name, source, ""), path_join(work_root, "out_{length(name)}_{name |> replace("\"", "q") |> replace("\\", "b") |> replace("\t", "t")}"))
    }
    rmdir_rec(work_root)
}

[test(description = "an entry helper is written on one line: an earlier parameter or a size spread over lines moves no later line, and `__LINE__` or `__COUNTER__` inside a size, which the helper's copy would read anew, is refused by the bound comparison; `__func__`, `__FUNCTION__` or `__PRETTY_FUNCTION__` in a size with an effect, which would read the helper's name, is refused at the size, a pure one and the body's convert as native")]
def test_entry_size_lines(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_entry_lines", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let head = ENTRY_HEAD
    // an earlier parameter or a size spread over lines, by a line break, a comment or a splice, is copied on one line: `__LINE__` after it reads the source's line (probes: records fix-silent-12x s8 d1_newline_param, d1_comment_param, d1_size_lines, d1_splice_param)
    as_native(t, written_source("entry", "multi_line_params", "{head}static int f(int\nn, int a[t(n)]) \{ return a[0]; \}\nstatic int g(int n /* a\n comment */, int a[t(\n n)]) \{ return a[0] + __LINE__; \}\nstatic int k(int\\\n n, int a[t(n)]) \{ return a[0] + __LINE__; \}\nint main(void) \{ int b[1] = \{0\}; f(3, b); int v = g(4, b); int w = k(5, b); printf(\"%d %d %d %d\\n\", r, v, w, __LINE__); return 0; \}\n", ""), path_join(work_root, "entry_multi_line_params"))
    // queue row 129: `__LINE__` or `__COUNTER__` in a size reads another value in the helper's copy, which the bound comparison sees (probes: records fix-silent-12x s8 d1_line_in_size native 424 7, d1_counter_in_size native 420 1 2)
    rejects(t, "entry_line_in_size", "{head}static int f(int n, int a[t(__LINE__)]) \{\n  return a[0];\n\}\nint main(void) \{ int b[1] = \{0\}; f(3, b); printf(\"%d %d\\n\", r, __LINE__); return 0; \}\n", ".c:5:27: a parameter size that holds `__LINE__` is not lowered: the conversion does not read its value at the size's place")
    // queue row 129
    rejects(t, "entry_counter_in_size", "{head}static int f(int n, int a[t(__COUNTER__)]) \{ return a[0] + __COUNTER__; \}\nint main(void) \{ int b[1] = \{0\}; int v = f(3, b); printf(\"%d %d %d\\n\", r, v, __COUNTER__); return 0; \}\n", ".c:5:27: a parameter size that holds `__COUNTER__` is not lowered: the conversion does not read its value at the size's place")
    // queue row 129: a function's name in a size reads the helper's name, where clang gives the name outside any function (probes: records fix-silent-12x s9 d1_func_in_size native 421, i1_function 421, i1_pretty 430, i1_macro 421)
    let main_f = "int main(void) \{ int b[1] = \{0\}; f(3, b); printf(\"%d\\n\", r); return 0; \}\n"
    for (row in [("func", "sizeof(__func__)"), ("function", "sizeof(__FUNCTION__)"), ("pretty_function", "sizeof(__PRETTY_FUNCTION__)"), ("macro", "sizeof(FN)")]) {
        // queue row 129
        rejects(t, "entry_{row._0}_in_size", "{head}#define FN __func__\nstatic int f(int n, int a[t({row._1})]) \{ return a[0]; \}\n{main_f}", ".c:6:27: a parameter size that may have an effect and spells `__func__`")
    }
    // a pure size adds no statement, and the body's `__func__` is its function's (probes: records fix-silent-12x s9 i1_pure native `2 42`, i1_body native `f 2|423`)
    as_native(t, written_source("entry", "func_kept", "{head}static int f(int n, int a[sizeof(__func__)]) \{ return a[0] + (int)sizeof(__func__); \}\nstatic int g(int n, int a[t(n)]) \{ printf(\"%s %d|\", __func__, (int)sizeof(__func__)); return a[0]; \}\nint main(void) \{ int b[1] = \{0\}; printf(\"%d \", f(3, b)); g(3, b); printf(\"%d\\n\", r); return 0; \}\n", ""), path_join(work_root, "entry_func_kept"))
    rmdir_rec(work_root)
}

[test]
def test_inline_helpers(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_inline_helpers", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    p7_inline_helpers_fixtures(t)
    p7_inline_refused_fixtures(t)
    rmdir_rec(work_root)
}

[test]
def test_flat_cases(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_flat_cases", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    p7_flat_case_fixtures(t)
    rmdir_rec(work_root)
}

[test]
def test_crt_writes(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_crt_writes", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    p7_crt_writes_fixtures(t)
    rmdir_rec(work_root)
}

[test]
def test_setjmp_returns(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_setjmp_returns", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    p8_setjmp_return_fixtures(t)
    rmdir_rec(work_root)
}

// a C source of the setjmp protocol whose callees take the buffer through every spelling that
// mentions glibc's tag: a function, its prototype, a pointer to it, a record's field of that
// pointer type, and a parameter of a pointer to the tag's pointer
let private JMP_BUF_CALLEES = "#include <setjmp.h>\nint printf(const char *, ...);\nstatic void jump(jmp_buf b, int v);\nstatic void (*via)(jmp_buf, int) = jump;\nstruct Hook \{ void (*fire)(jmp_buf, int); int code; \};\nstatic struct Hook hook = \{ jump, 7 \};\nstatic void jump(jmp_buf b, int v) \{ longjmp(b, v); \}\nstatic void pick(struct __jmp_buf_tag **bufs, int v) \{ longjmp(bufs[1], v); \}\nstatic int run(int which) \{\n    jmp_buf env;\n    struct __jmp_buf_tag *bufs[2];\n    bufs[0] = env;\n    bufs[1] = env;\n    if (setjmp(env) == 0) \{\n        if (which == 0) via(env, 1);\n        else if (which == 1) hook.fire(env, hook.code);\n        else pick(bufs, 1);\n        return 0;\n    \}\n    return which + 10;\n\}\nint main(void) \{ printf(\"%d %d %d\\n\", run(0), run(1), run(2)); return 0; \}\n"

[test(description = "a function taking a `jmp_buf` is a function of a pointer to the opaque record, not the record: its pointer, a field of that type and a `struct __jmp_buf_tag **` parameter convert and run as natively", timeout = 1200)]
def test_jmp_buf_callees(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_jmp_buf_callees", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let c_path = written_source("jmp_buf_callees", "jmp_buf_callees", JMP_BUF_CALLEES, "")
    let want = native_run(default_clang(), ["-w", CLANG_DIALECT], c_path, path_join(work_root, "jmp_buf_callees_native"), 60.0)
    t |> equal(want.output, "10 11 12\n")
    let res <- convert(c_path, path_join(work_root, "jmp_buf_callees_out"), "linux")
    t |> equal(res.ok, true, res.error)
    if (res.ok) {
        has_text(t, res.das_text, "def private jmp_buf_callees__jump(var b : CJmpBuf?; v : int) \{\n")
        var out : string
        let rc = run_tier(res.das_path, "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
        t |> equal(out, want.output)
    }
    rmdir_rec(work_root)
}

// P8.7: setjmp arms that return, which das refuses inside a `try` or `recover` (F96)
def p8_setjmp_return_fixtures(t : T?) {
    t |> run("setjmp arms that return are blocks answering whether they returned, the value returned after the pair; under interp, jit and exe as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p8_setjmp_return", text)
        // the idiom: the longjmp return's `return -1` and the tail's `return 7` both in the block
        has_text(t, text, "def private p8_setjmp_return__idiom(fail : int) : int \{\n    var _sj_ret : int\n    var _sj_returned = false\n    var _sj_run = true\n    var _sj_val = 0\n    while (_sj_run) \{\n        _sj_run = false\n        try \{\n            _sj_returned = invoke($() : bool \{\n                if (_sj_val != 0) \{\n                    _sj_ret = -1\n                    return true\n                \}\n")
        // the contained site: each arm its own block, one result after the pair
        has_text(t, text, "            _sj_ret = 1\n            return true\n        \})\n    \} recover \{\n        if (c_jmp_target != addr(p8_setjmp_return__outer_buf)) \{\n            c_jmp_rethrow()\n        \}\n        c_jmp_target = null\n        _sj_returned = invoke($() : bool \{\n            _sj_ret = 2\n            return true\n        \})\n    \}\n    if (_sj_returned) \{\n        return _sj_ret\n    \}\n")
        // the inner site in the outer block shares the result and answers the outer block
        has_text(t, text, "                        _sj_run2 = true\n                    \}\n                \}\n                if (_sj_returned) \{\n                    return true\n                \}\n                return false\n            \})\n")
        // a void function has no value, and a block falling off its end answers false
        has_text(t, text, "def private p8_setjmp_return__void_return(fail : int; var out : int?) \{\n    var _sj_returned = false\n")
        has_text(t, text, "                *out += 10\n                return false\n            \})")
        has_text(t, text, "    if (_sj_returned) \{\n        return\n    \}\n")
        // a record is the value
        has_text(t, text, "    var _sj_ret : _c_pair\n")
        // the flat site: the block, then the tail once
        has_text(t, text, "            n = 5\n            return false\n        \})\n")
        let want = native("p8_setjmp_return")
        for (tier in ["jit", "exe"]) {
            var out : string
            let rc = run_tier(path_join(path_join(work_root, "p8_setjmp_return"), "p8_setjmp_return.das"), tier, path_join(work_root, "p8_setjmp_return_{tier}"), out, CONVERTED_MODULES)
            t |> equal(rc, want.rc, "{tier}: {out}")
            let program = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(program, want.out, tier)
        }
    }
    t |> run("an arm that leaves the site's enclosing loop, returning or not, and a returning arm a goto crosses are refused") @(t : T?) {
        let sj = "#include <setjmp.h>\nstatic jmp_buf b;\n"
        rejects(t, "setjmp_return_arm_break", sj + "int main(void) \{ int i; for (i = 0; i < 3; i++) \{ if (setjmp(b) == 0) \{ if (i == 1) break; if (i == 2) return 5; \} else \{ return 1; \} \} return 0; \}\n", "a setjmp arm that leaves an enclosing loop is not lowered yet")
        rejects(t, "setjmp_return_arm_continue", sj + "int main(void) \{ int i; for (i = 0; i < 3; i++) \{ if (setjmp(b) == 0) \{ if (i == 1) continue; return 5; \} else \{ return 1; \} \} return 0; \}\n", "a setjmp arm that leaves an enclosing loop is not lowered yet")
        // no return: the JIT takes the break as leaving the `try` alone (F97)
        rejects(t, "setjmp_arm_break", sj + "int main(void) \{ int i, s = 0; for (i = 0; i < 5; i++) \{ if (setjmp(b) == 0) \{ if (i == 2) break; s++; \} else \{ s = 9; \} \} return s; \}\n", "a setjmp arm that leaves an enclosing loop is not lowered yet")
        rejects(t, "setjmp_recover_arm_continue", sj + "int main(void) \{ int i, s = 0; for (i = 0; i < 5; i++) \{ if (setjmp(b) == 0) \{ s++; \} else \{ continue; \} s += 10; \} return s; \}\n", "a setjmp arm that leaves an enclosing loop is not lowered yet")
        // a break after a label in the arm (the dumper flattens the label beside its statement)
        rejects(t, "setjmp_labelled_break", sj + "int main(void) \{ int i, s = 0; for (i = 0; i < 5; i++) \{ if (setjmp(b) == 0) \{ if (i == 2) \{ L: break; \} s++; \} else \{ return 5; \} \} return s; \}\n", "a setjmp arm that leaves an enclosing loop is not lowered yet")
        rejects(t, "setjmp_return_goto_out", sj + "int main(void) \{ int n = 0; again: n++; if (setjmp(b)) \{ return 1; \} if (n < 3) goto again; return n; \}\n", "a setjmp arm that returns and a goto across its edge is not lowered yet")
    }
    t |> run("a break and a continue inside a loop of the arm stay the arm's own; under interp, jit and exe as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p8_setjmp_arm_loop", text)
        let want = native("p8_setjmp_arm_loop")
        for (tier in ["jit", "exe"]) {
            var out : string
            let rc = run_tier(path_join(path_join(work_root, "p8_setjmp_arm_loop"), "p8_setjmp_arm_loop.das"), tier, path_join(work_root, "p8_setjmp_arm_loop_{tier}"), out, CONVERTED_MODULES)
            t |> equal(rc, want.rc, "{tier}: {out}")
            let program = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(program, want.out, tier)
        }
    }
}

def p7_crt_writes_fixtures(t : T?) {
    t |> run("CRT calls that write through a pointer, each in a helper on its caller's local, reach the caller under interp, jit, exe and aot as natively (F85)") @(t : T?) {
        var text : string
        check_fixture(t, "p7_crt_writes", text)
        check_compiled_tiers(t, "p7_crt_writes")
    }
}

// the fixture `name`, converted by `check_fixture`, gives the native rc and output under jit, exe and aot
def check_compiled_tiers(t : T?; name : string) {
    let want = native(name)
    for (tier in ["jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(path_join(path_join(work_root, name), "{name}.das"), tier, path_join(work_root, "{name}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, want.rc, "{tier}: {out}")
        // the JIT's `info` lines and the aot host's compiler and linker warnings are no program output
        let program = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] ") || ln |> starts_with("/usr/bin/ld:") || ln |> contains("): warning: ") || ln |> contains(": warning: ") || ln |> starts_with(" ") || ln |> ends_with("warning generated."))], "\n")
        t |> equal(program, want.out, tier)
    }
}

[test]
def test_literal_nul(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_literal_nul", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    p8_literal_nul_fixtures(t)
    rmdir_rec(work_root)
}

[test]
def test_stdio_c99(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_stdio_c99", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("the C99 stdio calls the crt module binds (fix queue 193): puts, putchar, putc, getchar, perror, rewind, setbuf, and the c_runtime scanf and vscanf over stdin, on interp, jit, exe and aot as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_stdio_c99", text)
        check_compiled_tiers(t, "p9_stdio_c99")
        has_text(t, text, "crt::setbuf(crt::c_stdout(), ")
        has_text(t, text, "crt::puts(cstr(\"puts line\"))")
        has_text(t, text, "crt::putchar('p')")
        has_text(t, text, "crt::putc('\\n', crt::c_stdout())")
        has_text(t, text, "crt::perror(cstr(\"perror prefix\"))")
        has_text(t, text, "crt::getchar()")
        has_text(t, text, "crt::rewind(reinterpret<void?>(f))")
        has_text(t, text, "scanf(cstr(\"%d\"), ")
        has_text(t, text, "c_vscanf(fmt, va_rest(ap))")
        has_text(t, text, "= @@scanf__va_list\n")
    }
    t |> run("errno is zero when C `main` starts (C99 7.5p3), on interp, jit, exe and aot as natively: the wrapper clears what the tier's host left") @(t : T?) {
        var text : string
        check_fixture(t, "p9_errno_start", text)
        check_compiled_tiers(t, "p9_errno_start")
        has_text(t, text, "def main : int \{\n    crt::c_set_errno(0)\n    return c_main()\n")
    }
    t |> run("puts, putchar and putc declared with a `signed char` result: each call is the library's `int` converted, on interp, jit, exe and aot as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_stdio_redecl", text)
        check_compiled_tiers(t, "p9_stdio_redecl")
    }
    t |> run("a variadic library function redeclared with another result: its value through a pointer passes the trailing arguments on through the list twin, a parenthesized callee calls the library; on interp, jit, exe and aot as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_redecl_va", text)
        check_compiled_tiers(t, "p9_redecl_va")
        has_text(t, text, "c_vsscanf(a0, a1, va)")
        has_text(t, text, "c_vscanf(a0, va)")
    }
    t |> run("the value of each va_list twin, vprintf, vfprintf, vsprintf, vsnprintf, vscanf, vfscanf and vsscanf, called through a pointer with a va_list; on interp, jit, exe and aot as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_va_values", text)
        check_compiled_tiers(t, "p9_va_values")
        for (twin in fixed_array("vprintf", "vfprintf", "vsprintf", "vsnprintf", "vscanf", "vfscanf", "vsscanf")) {
            has_text(t, text, "@@{twin}__fn")
        }
    }
    t |> run("fprintf, fscanf and the rest of the printf and scanf families redeclared with a narrow result: a direct and a parenthesized call and a value through a pointer narrow the c_runtime result to the declared type; on interp, jit, exe and aot as natively") @(t : T?) {
        for (name in fixed_array("p9_b1_fprintf_redecl", "p9_b1_fscanf_value", "p9_b1_redecl_direct_all", "p9_b1_fprintf_direct")) {
            var text : string
            check_fixture(t, name, text)
            check_compiled_tiers(t, name)
        }
    }
    t |> run("fgetpos and fsetpos over the own fpos_t: restore after reads, after ungetc, at the end, through an array, a struct member and a copy; sizeof(fpos_t) is glibc's 16; on interp, jit, exe and aot as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fpos", text)
        check_compiled_tiers(t, "p9_fpos")
        has_text(t, text, "crt::fgetpos(")
        has_text(t, text, "crt::fsetpos(")
    }
    rmdir_rec(work_root)
}

// ruling 37 B: the C escape set of daslang abf1d40e35 (docs/probe-findings.md F94)
def p8_literal_nul_fixtures(t : T?) {
    t |> run("every byte of a literal survives, an interior NUL and the bytes after it, under interp, jit, exe and aot as natively; the character constants are das escapes") @(t : T?) {
        var text : string
        check_fixture(t, "p8_literal_nul", text)
        check_compiled_tiers(t, "p8_literal_nul")
        // a NUL is `\0`, `\x00` where an octal digit follows; `\x0` before a hex letter is `\0f`
        has_text(t, text, "cstr(\"ab\\0cd\\0\\0e\")")
        has_text(t, text, "var joined : uint8? = cstr(\"ab\\0cd\")")
        has_text(t, text, "var octal_split : uint8? = cstr(\"\\x0012\")")
        has_text(t, text, "var hex_split : uint8? = cstr(\"\\0f\")")
        has_text(t, text, "\"\\0\\x01\\x02\\x03\\x04\\x05\\x06\\a\\b\\t\\n\\v\\f\\r\\x0e")
        has_text(t, text, "\\x1f !\\\"#$%&'()*+,-./0123456789:;<=>?@ABC")
        has_text(t, text, "[\\\\]^_`abc")
        has_text(t, text, "xyz\\\{|\\\}~\\x7f\\x80")
        // an array with no NUL before its end is `cstr_array` of every other byte, one holding a
        // NUL the row of its bytes
        has_text(t, text, "var private p8_literal_nul__no_nul : uint8[256] = cstr_array(\"\\x01\\x02")
        has_text(t, text, "\\xfe\\xff\", 256)\n")
        has_text(t, text, "var private p8_literal_nul__exact : uint8[3] = fixed_array(uint8(97), uint8(0), uint8(98))\n")
        // a character constant is its das escape, a case label too
        has_text(t, text, "    c_switch(c) \{\n        case('\\0') \{\n")
        has_text(t, text, "        case('\\x1b') \{\n")
        has_text(t, text, "'\\0', '\\a', '\\v', '\\x7f', '\\x1b', '\\xff', '\\x01')")
    }
}

def p2_fixtures(t : T?) {
    t |> run("structs: records with grouped fields, initializer lists, by-value copies, writes through a pointer, sizeof and offsetof as typeinfo, the layout assertion") @(t : T?) {
        var text : string
        check_fixture(t, "p2_structs", text)
        t |> equal(text |> find("struct mobj_t \{\n    thinker : thinker_t\n    x, y : int\n\}") >= 0, true, text)
        t |> equal(text |> find("mobj_t(thinker = thinker_t(fn = 7), x = 1)") >= 0, true, text)
        t |> equal(text |> find("scale(p_in : P; k : int) : P \{\n    var p = p_in") >= 0, true, text)
        t |> equal(text |> find("bump(var m : mobj_t?)") >= 0, true, text)
        t |> equal(text |> find("typeinfo offsetof < x > (type<mobj_t>)") >= 0, true, text)
        t |> equal(text |> find("[init]\ndef private c2das_layout_check") >= 0, true, text)
        t |> equal(text |> find("typeinfo sizeof(type<P>) == 16 && typeinfo alignof(type<P>) == 8") >= 0, true, text)
    }
    t |> run("arrays: padded fixed_array literals, sparse stores at init, cstr_array, multi-dim and row pointers, decay, direct subscripts") @(t : T?) {
        var text : string
        check_fixture(t, "p2_arrays", text)
        t |> equal(text |> find("var part : int[6] = fixed_array(1, 2, 0, 0, 0, 0)") >= 0, true, text)
        t |> equal(text |> find("var sparse : int[40]\n") >= 0, true, text)
        t |> equal(text |> find("def private c2das_init_globals \{\n    sparse[5] = 9") >= 0, true, text)
        t |> equal(text |> find("var name : uint8[8] = cstr_array(\"abc\", 8)") >= 0, true, text)
        t |> equal(text |> find("var m : int[2][3] = fixed_array(fixed_array(1, 2, 3), fixed_array(4, 5, 6))") >= 0, true, text)
        t |> equal(text |> find("var ptrs : int? [2] = fixed_array<int?>(unsafe(addr(full[1])), null)") >= 0, true, text)
        t |> equal(text |> find("var row : int[3]? = addr(m[1])") >= 0, true, text)
        t |> equal(text |> find("(*row)[2]") >= 0, true, text)
        // an address that may be one past the end is the decayed array plus the checked index (F45)
        has_text(t, text, "addr(full[0]) + 3")
        has_text(t, text, "addr(local[1]), addr(local[0]) + end_index(n, 4)")
        has_text(t, text, "require c_runtime/c_bounds")
        // in a global initializer the decay and the sum each take their own unsafe (F48)
        has_text(t, text, "var gend : int? = unsafe(unsafe(addr(full[0])) + 3)")
        has_text(t, text, "var ends : int? [2] = fixed_array<int?>(unsafe(addr(full[0])), unsafe(unsafe(addr(full[0])) + 3))")
        has_text(t, text, "addr(m[1][0]) + 3")
        has_text(t, text, "int64(addr(m[0]) + 2 - addr(m[0]))")
        t |> equal(text |> find("m[0][i] *= 2") >= 0, true, text)
        t |> equal(text |> find("total(addr(full[0]), 3)") >= 0, true, text)
    }
    t |> run("pointers: the blit shape, function values and invoke, pointer differences, the CRT memory functions, [c_function] only where unsafe") @(t : T?) {
        var text : string
        check_fixture(t, "p2_pointers", text)
        t |> equal(text |> find("def private p2_pointers__blit(var src : uint8?; var dst : uint8?; var n : int)") >= 0, true, text)
        t |> equal(text |> find("*_t1 = *_t2") >= 0, true, text)
        t |> equal(text |> find("f : function<(a0 : int) : int>") >= 0, true, text)
        t |> equal(text |> find("invoke(f, x) + invoke(f, 1)") >= 0, true, text)
        t |> equal(text |> find("fixed_array(@@p2_pointers__twice, @@p2_pointers__thrice)") >= 0, true, text)
        t |> equal(text |> find("invoke(p2_pointers__table[1], 4)") >= 0, true, text)
        t |> equal(text |> find("return int64(hi - lo)") >= 0, true, text)
        t |> equal(text |> find("var raw : void? = crt::malloc(16ul)") >= 0 && text |> find("reinterpret<int?>(raw)") >= 0, true, text)
        t |> equal(text |> find("int_of(reinterpret<uint64>(p) > reinterpret<uint64>(q))") >= 0, true, text)
        t |> equal(text |> find("[c_function]\ndef private p2_pointers__twice") < 0, true, text)
    }
    p2_enum_fixtures(t)
    t |> run("strings: literals stay literals, the empty literal has its byte, char arrays are cstr_array, string.h and ctype through crt, sprintf through c_runtime") @(t : T?) {
        var text : string
        check_fixture(t, "p2_strings", text)
        has_text(t, text, "var private c2das_empty : uint8[1] = fixed_array(uint8(0))")
        has_text(t, text, "var private p2_strings__greeting : uint8? = cstr(\"hello\")")
        has_text(t, text, "var private p2_strings__buf : uint8[16] = cstr_array(\"abc\", 16)")
        has_text(t, text, "unsafe(addr(c2das_empty[0])), cstr(\"three\")")
        has_text(t, text, "var private p2_strings__empty : uint8[1] = cstr_array(\"\", 1)")
        has_text(t, text, "crt::strcpy(addr(local[0]), p2_strings__greeting)")
        has_text(t, text, "crt::strncpy(addr(local[0]) + crt::strlen(addr(local[0])), p2_strings__names[1], 3ul)")
        has_text(t, text, "int64(crt::strchr(addr(local[0]), ',') - addr(local[0]))")
        has_text(t, text, "*reinterpret<uint8?>(crt::memchr(reinterpret<void?>(p2_strings__greeting), 'e', 5ul))")
        has_text(t, text, "crt::atoi(addr(num[0])) + int(crt::atol(cstr(\"100\")))")
        has_text(t, text, "cstr(\"abcdef\")[2]")
        has_text(t, text, "typeinfo sizeof(type<uint8[4]>)")
        has_text(t, text, "sprintf(addr(local[0]), cstr(\"%d-%s\"), 7, addr(p2_strings__buf[0]))")
        has_text(t, text, "crt::isdigit(int(num[0])) != 0")
        has_text(t, text, "require crt\n")
    }
    p2_memory_fixtures(t)
    p3_fixtures(t)
    p4_fixtures(t)
    p4_bitfield_rejects(t)
    p4_union_fixtures(t)
    p4_layout_leftovers(t)
    p4_function_fixtures(t)
    p4_pointer_policy_fixtures(t)
    p4_varargs_fixtures(t)
    p4_param_writes_fixtures(t)
}

// the review of #251: every pointer relation over `reinterpret<uint64>`, the operand kinds and the global initializer
def p9_pointer_relation_fixtures(t : T?) {
    t |> run("pointer relations: every relation of two data pointers over reinterpret<uint64>, a T* against a void*, two function pointers, and one in a global initializer under unsafe; != stays das's own") @(t : T?) {
        var text : string
        check_fixture(t, "p9_pointer_relations", text)
        has_text(t, text, "int_of(reinterpret<uint64>(p) < reinterpret<uint64>(q))")
        has_text(t, text, "int_of(reinterpret<uint64>(p) <= reinterpret<uint64>(q))")
        has_text(t, text, "int_of(reinterpret<uint64>(p) >= reinterpret<uint64>(q))")
        has_text(t, text, "int_of(p != q)")
        has_text(t, text, "int_of(reinterpret<uint64>(p) > reinterpret<uint64>(v))")
        has_text(t, text, "int_of(v != reinterpret<void?>(p))")
        has_text(t, text, "int_of(reinterpret<uint64>(v) <= reinterpret<uint64>(q))")
        has_text(t, text, "int_of(reinterpret<uint64>(f) < reinterpret<uint64>(f))")
        has_text(t, text, "int_of(reinterpret<uint64>(g) >= reinterpret<uint64>(g))")
        has_text(t, text, "int_of(unsafe(reinterpret<uint64>(unsafe(addr(p9_pointer_relations__cells[2])))) >")
        // a cast between pointer types is not spelled under the relation: the interpreter refuses
        // `reinterpret<uint64>` over `reinterpret<void?>` of a pointer sum (typed eval, i_das_ptr_add)
        has_text(t, text, "int_of(reinterpret<uint64>(p - 1) < reinterpret<uint64>(v))")
        has_text(t, text, "int_of(reinterpret<uint64>(q + 1) >= reinterpret<uint64>(v))")
        has_text(t, text, "int_of(reinterpret<uint64>(q + n) < reinterpret<uint64>(v))")
        has_text(t, text, "int_of(reinterpret<uint64>(v) < reinterpret<uint64>(q + n))")
        // a cast from an integer is no cast between pointers: it stays
        has_text(t, text, "int_of(reinterpret<uint64>(reinterpret<uint8?>(uint64(x))) < reinterpret<uint64>(p))")
    }
}

def p2_enum_fixtures(t : T?) {
    t |> run("enums: das enums with default base, symbolic enumerators, int() at relational and index sites, enum_from_int at int-to-enum sites, the count as a dimension") @(t : T?) {
        var text : string
        check_fixture(t, "p2_enums", text)
        t |> equal(text |> find("enum mobjtype_t \{\n    MT_PLAYER\n    MT_SHOTGUN = 5\n    NUMMOBJTYPES\n\}") >= 0, true, text)
        t |> equal(text |> find("enum color \{\n    RED = -1\n    GREEN = 8\n    BLUE\n    CYAN = 8\n\}") >= 0, true, text)
        t |> equal(text |> find("var private p2_enums__mobjinfo : mobjinfo_t[int(mobjtype_t.NUMMOBJTYPES)]") >= 0, true, text)
        t |> equal(text |> find("hits : int[int(color.BLUE)]") >= 0, true, text)
        t |> equal(text |> find("if (t == mobjtype_t.MT_SHOTGUN)") >= 0, true, text)
        t |> equal(text |> find("if (c == color.RED)") >= 0, true, text)
        t |> equal(text |> find("uint(t) < uint(mobjtype_t.MT_SHOTGUN)") >= 0, true, text)
        t |> equal(text |> find("p2_enums__mobjinfo[int(t)].speed = 3") >= 0, true, text)
        t |> equal(text |> find("p._c_type = mobjtype_t.MT_PLAYER") >= 0, true, text)
        t |> equal(text |> find("t = enum_from_int(type<mobjtype_t>, int(t) + 1)") >= 0, true, text)
        t |> equal(text |> find("return i > 0 ? color.GREEN : color.RED") >= 0, true, text)
        t |> equal(text |> find("mobj(_c_type = mobjtype_t.MT_SHOTGUN, c = color.BLUE, hp = 7)") >= 0, true, text)
        t |> equal(text |> find("let inner : anon_") >= 0 && text |> find(".INNER_Y\n") >= 0, true, text)
        t |> equal(text |> find("require c_runtime/enum_from_int") >= 0, true, text)
        has_text(t, text, "let local : anon_")
        has_text(t, text, "return int(uint(local) + uint(anon_")
        has_text(t, text, "int(uint8(w)) == int(wide.W_LOW)")
        has_text(t, text, "enum_from_int(type<wide>, int(uint8(w)))")
        has_text(t, text, "F_TOP = -2147483647 - 1")
        has_text(t, text, "let x : uint64 = uint64(uint(f))")
        has_text(t, text, "let d : double = double(uint(f))")
        has_text(t, text, "g = enum_from_int(type<flags>, int(uint(g) >> 4u))")
        has_text(t, text, "w >>= 28u")
        has_text(t, text, "int64(c) == int64(uint(color.RED))")
        has_text(t, text, "u = wide.W_LOW\n        _t0 = uint(u)\n    } else \{\n        _t0 = uint(wide.W_HIGH)")
        has_text(t, text, "enum_from_int(type<wide>, int(uint8(c != 0 ? int(wide.W_LOW) : int(wide.W_HIGH))))")
        has_text(t, text, "var b : int[int(color.BLUE)]")
        has_text(t, text, "var grid : int[int(wide.W_LOW)][int(color.BLUE)]")
        has_text(t, text, "var private lines_filled : int[int(color.BLUE)] = fixed_array(5, 0, 0, 0, 0, 0, 0, 0, 0)")
        has_text(t, text, "int(anon_18.L_A)\n}")
        has_text(t, text, "let same : color = c")
        has_text(t, text, "let fromd : color = enum_from_int(type<color>, int(d))")
        has_text(t, text, "p[int(t)]")
        has_text(t, text, "fixed_array(neg.N_HIGH, enum_from_int(type<neg>, 0))")
    }
    t |> run("an object-like macro named like a parameter, a local, a global, an enumerator or a function of the unit is spelled by its value, never by a name das resolves to that declaration: inside the body that defines it, after an `#undef`, and in a later function whose parameter has the name, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "macro_name_clash", text)
        has_text(t, text, "def private macro_name_clash__f_param(n : int) : int \{\n    return 5\n")
        t |> equal(text |> find("let private g = ") < 0, true, text)
    }
    t |> run("a double or float converted into an enum with an unsigned underlying type goes through `uint`, as C converts to that type: 3e9 by a cast, an implicit conversion, a static, a return, an argument, a ternary, `+=` and `*=`; a signed enum, integer and `_Bool` sources and the enum read back as a double, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "enum_float_unsigned", text)
        has_text(t, text, "enum_from_int(type<U>, int(uint(c_volatile_load(enum_float_unsigned__d))))")
        has_text(t, text, "enum_from_int(type<S>, int(c_volatile_load(enum_float_unsigned__dn)))")
    }
    t |> run("two functions' block enums of one tag are each block's own enum") @(t : T?) {
        converts(t, "same_tag", "static int f(void) \{ enum e \{ A = 1 \}; return A; \}\nstatic int g(void) \{ enum e \{ B = 2 \}; return B; \}\nint main(void) \{ return f() + g(); \}\n")
        var out : string
        t |> equal(run_tier(converted_path("same_tag"), "interp", work_root, out, CONVERTED_MODULES), 3, out)
    }
    t |> run("enums the dumper refuses, each with a located message naming the construct") @(t : T?) {
        rejects(t, "packed", "enum __attribute__((packed)) P \{ P1 = 1 \};\nint main(void) \{ enum P p = P1; return p; \}\n", "bits wide")
    }
    t |> run("an enum a `sizeof` defines in a block is declared where it is first used") @(t : T?) {
        converts(t, "in_sizeof", "int main(void) \{ return (int) sizeof(enum Q \{ Q1 = 5 \}) - 4 + Q1 - 5; \}\n")
        var out : string
        t |> equal(run_tier(converted_path("in_sizeof"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
    }
    t |> run("enumerators reached through a macro bind by their spellings' locations") @(t : T?) {
        let text = converts(t, "macro_constant", "enum E \{ A = 1, B = 2 \};\n#define BOTH (A + B)\n#define TWICE(x) ((x) + (x))\nint main(void) \{ return BOTH + TWICE(B); \}\n")
        // TWICE folds into its def (P9.19), its argument the enumerator's value
        has_text(t, text, "return BOTH + TWICE(int(E.B))")
        var out : string
        t |> equal(run_tier(converted_path("macro_constant"), "interp", work_root, out, CONVERTED_MODULES), 7, out)
    }
}

def p2_memory_fixtures(t : T?) {
    t |> run("globals: zero-init pass-through, value inits, address inits inline where legal else [init], function values, statics") @(t : T?) {
        var text : string
        check_fixture(t, "p2_globals", text)
        has_text(t, text, "var leveltime : int\n")
        has_text(t, text, "var private p2_globals__p : int?\n")
        has_text(t, text, "var private p2_globals__q : int? = unsafe(addr(p2_globals__ready))")
        has_text(t, text, "var later : int = 5\nvar private p2_globals__r : int? = unsafe(addr(later))")
        has_text(t, text, "def private c2das_init_globals \{\n    p2_globals__p = unsafe(addr(p2_globals__data[1]))\n    p2_globals__s = S(fn = @@p2_globals__zero, at = unsafe(addr(p2_globals__data[2])))")
        has_text(t, text, "var private p2_globals__fptr : function<() : int> = default<function<() : int>>")
        has_text(t, text, "fixed_array(@@p2_globals__zero, @@p2_globals__one)")
        has_text(t, text, "var x : int = 3\n")
        has_text(t, text, "var private tick_count : int = 4567")
        has_text(t, text, "def private p2_globals__sum(var a : int?; n : int) : int")
        has_text(t, text, "p2_globals__fptr = default<function<() : int>>")
        has_text(t, text, "int_of(p2_globals__fptr != null)")
        has_text(t, text, "return p2_globals__fptr == null ? 3 : 4")
    }
    p2_marshal_fixtures(t)
    p6_marshal_fixtures(t)
    p6_pointer_fixtures(t)
}

// the converted fixture `name` under the JIT, exe and AOT tiers, each as the native build runs
def each_marshal_tier(t : T?; name : string) {
    let want = native(name)
    for (tier in ["jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(path_join(path_join(work_root, name), "{name}.das"), tier, path_join(work_root, "{name}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, want.rc, "{tier}: {out}")
        t |> equal(out |> find(want.out) >= 0, true, "{tier}: {out}")
    }
}

def p2_marshal_fixtures(t : T?) {
    t |> run("marshal: a sidecar-flagged packed record is bytes in C memory, a natural struct as a value, with generated readers and writers at clang's offsets") @(t : T?) {
        var text : string
        check_fixture(t, "p2_marshal", text)
        has_text(t, text, "struct disk_t \{\n    width : int16\n    ofs : int\n    tag : uint8\n\}")
        has_text(t, text, "def read_disk_t(bytes : uint8?; ofs : int) : disk_t \{\n    var r : disk_t\n    memcpy(reinterpret<void?>(addr(r.width)), reinterpret<void?>(bytes + (ofs + 0)), 2)\n    memcpy(reinterpret<void?>(addr(r.ofs)), reinterpret<void?>(bytes + (ofs + 2)), 4)\n    memcpy(reinterpret<void?>(addr(r.tag)), reinterpret<void?>(bytes + (ofs + 6)), 1)\n")
        // each field through daslang's builtin `memcpy` with an `int` size, which the JIT folds to one
        // load or store; the crt module is no longer needed for it (docs/probe-findings.md F81)
        has_text(t, text, "    memcpy(reinterpret<void?>(addr(r.p)), reinterpret<void?>(bytes + (ofs + 1)), 8)\n")
        has_text(t, text, "    var r : int\n    memcpy(reinterpret<void?>(addr(r)), reinterpret<void?>(bytes + (ofs + 2)), 4)\n")
        has_text(t, text, "    memcpy(reinterpret<void?>(bytes + (ofs + 0)), reinterpret<void?>(addr(copy.width)), 2)\n")
        has_text(t, text, "    var copy = v\n    memcpy(reinterpret<void?>(bytes + (ofs + 2)), reinterpret<void?>(addr(copy)), 4)\n")
        t |> equal(text |> find("crt::memcpy") < 0 && text |> find("require crt\n") < 0, true, text)
        each_marshal_tier(t, "p2_marshal")
        has_text(t, text, "def write_disk_t_ofs(bytes : uint8?; ofs : int; v : int)")
        // a packed record holding a pointer is a `var` record parameter of its writer (F3)
        has_text(t, text, "def write_pref_t(bytes : uint8?; ofs : int; var v : pref_t)")
        has_text(t, text, "def write_pref_t_p(bytes : uint8?; ofs : int; var v : int?)")
        has_text(t, text, "typeinfo sizeof(type<natural_t>) == 8")
        t |> equal(text |> find("type<disk_t>") < 0, true, "disk_t carries a layout assertion:\n{text}")
        has_text(t, text, "var first : uint8? = reinterpret<uint8?>(addr(p2_marshal__lump[0]) + 2)")
        has_text(t, text, "write_disk_t(first, 0, local)")
        has_text(t, text, "write_disk_t_width(w, 0, int16(300 + i))")
        has_text(t, text, "write_disk_t_width(first + 1 * 7, 0, int16(9))")
        has_text(t, text, "write_disk_t_ofs(first + 2 * 7, 0, read_disk_t_ofs(first + 2 * 7, 0) + 5)")
        has_text(t, text, "var copy : disk_t = read_disk_t(first, 0)")
        has_text(t, text, "7, 7, typeinfo sizeof(type<natural_t>)")
        has_text(t, text, "var end : uint8? = entries + n * 7")
        has_text(t, text, "entries += 7")
        has_text(t, text, "read_disk_t_width(entries, 0)")
    }
    t |> run("marshal: an array of arrays of scalars in a marshal-only record is one block the record's readers copy, its elements read where they lie") @(t : T?) {
        var text : string
        check_fixture(t, "p2_marshal_rows", text)
        has_text(t, text, "def ptr_node_t_bbox(bytes : uint8?; ofs : int) : int16[4]? \{\n    return reinterpret<int16[4]?>(bytes + (ofs + 2))\n")
        has_text(t, text, "memcpy(reinterpret<void?>(addr(r.bbox)), reinterpret<void?>(bytes + (ofs + 2)), 16)")
        each_marshal_tier(t, "p2_marshal_rows")
        has_text(t, text, "total += int(ptr_node_t_bbox(nodes + i * 22, 0)[j][k]) * (k + 1)")
        t |> equal(text |> find("read_node_t_bbox") < 0, true, "an array field keeps a copying reader:\n{text}")
    }
}

// the pointer sum with its count on the left and the offset idiom through a null pointer,
// over natural and marshal-only records
def p6_pointer_fixtures(t : T?) {
    t |> run("a global initializer das reads as reaching its own global is stored at module init; an acyclic one stays inline") @(t : T?) {
        var text : string
        check_fixture(t, "p6_global_init_loop", text)
        // through a function value to a later menu pointing back, to itself, through a call
        has_text(t, text, "var main_menu : Menu\nvar episode_menu : Menu\nvar self_menu : Menu\nvar read_menu : Menu\n")
        has_text(t, text, "def private c2das_init_globals \{\n    main_menu = Menu(go = @@go_episode, prev = null, items = 3)\n")
        has_text(t, text, "    self_menu = Menu(go = @@go_self, prev = null, items = 1)\n    read_menu = Menu(go = @@go_read, prev = null, items = 6)\n")
        // the address link forward, the function link back
        has_text(t, text, "    options_menu_fwd = Menu(go = @@go_sound, prev = null, items = 5)\n    sound_menu = Menu(")
        // no cycle, and a cycle the first stored menu ends
        has_text(t, text, "var help_menu : Menu = Menu(go = @@go_help, prev = unsafe(addr(plain)), items = 8)\n")
        has_text(t, text, "var x_menu : Menu\nvar y_menu : Menu = Menu(go = @@go_y, prev = null, items = 20)\n")
    }
    t |> run("a pointer sum with the count on the left, `n + p`, is `p + n`; a marshal pointer scales the count") @(t : T?) {
        var text : string
        check_fixture(t, "p6_commuted_sum", text)
        has_text(t, text, "var ip : int? = addr(p6_commuted_sum__ia[0]) + 1\n")
        has_text(t, text, "var sp : uint8? = addr(p6_commuted_sum__cs[0]) + i\n")
        has_text(t, text, "var rp : rec_t? = addr(p6_commuted_sum__states[0]) + n\n")
        has_text(t, text, "addr(p6_commuted_sum__cs[0])[u]")
        // `*(p + i)` and `*(i + p)` are das's pointer index; a marshal-only record's is its reader, a difference the sum
        has_text(t, text, "*ip, addr(p6_commuted_sum__ia[0])[i], int(*sp)")
        has_text(t, text, "printf(cstr(\"%d %d\\n\"), addr(p6_commuted_sum__ia[0])[i], int(addr(p6_commuted_sum__cs[0])[u]))")
        has_text(t, text, "var whole : cell_t = read_cell_t(cp + 2 * 3, 0)")
        has_text(t, text, "*(addr(p6_commuted_sum__ia[0]) + 5 + -(i))")
        has_text(t, text, "var third : uint8? = cp + 2 * 3\n")
        has_text(t, text, "read_cell_t_v(cp + 1 * 3 + 1 * 3, 0)")
        // p_pspr.c's state offset, an enum plus a pointer less a pointer, converted to the enum
        has_text(t, text, "enum_from_int(type<st_t>, int(int64(psp.state + uint(p6_commuted_sum__info.flash) - addr(p6_commuted_sum__states[int(st_t.S_A)]))))")
    }
    t |> run("the offset idiom `(integer)&((T *)0)->f[i]` is the offset as an integer, a marshal record's clang's; `offsetof` beside it") @(t : T?) {
        var text : string
        check_fixture(t, "p6_null_offset", text)
        // d_net.c's packet size: a variable index, through `long long` to `int`
        has_text(t, text, "return int(int64(int64(typeinfo offsetof < cmds > (type<data_t>)) + int64(int(p6_null_offset__nb.numtics)) * int64(typeinfo sizeof(type<cmd_t>))))")
        // a lone field, a constant index as `size_t`, a nested record, a row of a matrix, a union
        has_text(t, text, "int(int64(typeinfo offsetof < retrans > (type<data_t>)))")
        has_text(t, text, "int(uint64(int64(typeinfo offsetof < cmds > (type<data_t>)) + 3l * int64(typeinfo sizeof(type<cmd_t>))))")
        has_text(t, text, "int64(typeinfo offsetof < at > (type<data_t>)) + int64(typeinfo offsetof < y > (type<anon_")
        has_text(t, text, "int64(typeinfo offsetof < grid > (type<data_t>)) + 1l * int64(typeinfo sizeof(type<int[5]>)) + int64(i) * int64(typeinfo sizeof(type<int>))")
        has_text(t, text, "int(uint64(typeinfo offsetof < n > (type<data_t>)))")
        // through `(void *)0`, a 64-bit unsigned index, a field past the element
        has_text(t, text, "int64(n) * int64(typeinfo sizeof(type<cmd_t>)) + int64(typeinfo offsetof < s > (type<cmd_t>))")
        // a marshal record: clang's packed offsets, folded where constant
        has_text(t, text, "int(uint64(1)), int(uint64(12)), int(uint64(int64(read_lump_t_count(l, 0)) * 3l + 5l))")
        // `offsetof` of a marshal record is clang's offset, of a natural one das's
        has_text(t, text, "int(uint64(typeinfo offsetof < n > (type<data_t>))), int(uint64(1)),\n            int(uint64(5))")
    }
    t |> run("the offset idiom by difference `(char *)&((T *)0)->f - (char *)0` is the offsets' difference, folded in a static initializer as clang folds it") @(t : T?) {
        var text : string
        check_fixture(t, "p6_null_offset_difference", text)
        has_text(t, text, "var private p6_null_offset_difference__by_null : int64 = int64(int64(typeinfo offsetof < f > (type<S>)) - 0l)")
        has_text(t, text, "var private p6_null_offset_difference__by_member : int64 = int64(int64(typeinfo offsetof < f > (type<S>)) - int64(typeinfo offsetof < a > (type<S>)))")
        has_text(t, text, "let n : int64 = int64(int64(int64(typeinfo offsetof < nest > (type<S>)) + int64(typeinfo offsetof < y > (type<_c_in>))) - 0l)")
        // two elements of an `int` array differ in elements, the bytes over the pointee's size
        has_text(t, text, "- int64(int64(typeinfo offsetof < arr > (type<S>)) + 1l * int64(typeinfo sizeof(type<int>)))) / 4l)")
    }
    t |> run("a member of a null pointer constant outside the offset idiom is refused, named") @(t : T?) {
        let rec = "typedef struct \{ int a; char c; char *p; \} rec_t;\n"
        let needle = "a member of a null pointer constant (`((T *)0)->f`) is lowered only as the offset idiom"
        rejects(t, "null_member_pointer", rec + "int main(void) \{ char *p = (char *) &((rec_t *) 0)->c; return p != 0; \}\n", needle)
        rejects(t, "null_member_read", rec + "int main(void) \{ return ((rec_t *) 0)->c; \}\n", needle)
        rejects(t, "null_member_pointer_field", rec + "int main(void) \{ return (int) (long) &((rec_t *) 0)->p[1]; \}\n", needle)
        let packed = "#pragma pack(1)\ntypedef struct \{ char k; int n; \} lump_t;\n#pragma pack()\n"
        rejects(t, "null_member_marshal_read", packed + "int main(void) \{ return ((lump_t *) 0)->n; \}\n", needle, "\{ \"marshal\": [\"lump_t\"] \}\n")
    }
}

def p6_marshal_fixtures(t : T?) {
    t |> run("marshal: an array field's elements are stored, addressed, decayed and stepped through its `ptr_T_f` pointer") @(t : T?) {
        var text : string
        check_fixture(t, "p6_marshal_lvalues", text)
        has_text(t, text, "def ptr_lump_t_name(bytes : uint8?; ofs : int) : uint8? \{\n    return reinterpret<uint8?>(bytes + (ofs + 1))\n")
        has_text(t, text, "def ptr_pic_t_columnofs(bytes : uint8?; ofs : int) : int? \{")
        // a store into an element, `op=` and a step
        has_text(t, text, "ptr_lump_t_name(l, 0)[i] = uint8('a' + i)")
        has_text(t, text, "ptr_lump_t_name(l + 1 * 25, 0)[1] = uint8(int(ptr_lump_t_name(l + 1 * 25, 0)[1]) + 1)")
        has_text(t, text, "ptr_lump_t_name(l, 0)[6] = uint8(uint(ptr_lump_t_name(l, 0)[6]) + 1)")
        // a target with an effect is pinned once
        has_text(t, text, "ptr_lump_t_name(_t0, 0)[2] = uint8(int(ptr_lump_t_name(_t0, 0)[2]) + 1)")
        has_text(t, text, "ptr_lump_t_bbox(_t1, 0)[0][0] = int16(int(ptr_lump_t_bbox(_t1, 0)[0][0]) + 1)")
        // the decay, walked and stored through, passed, and of a 2-D field
        has_text(t, text, "walk = ptr_lump_t_name(l, 0)\n")
        has_text(t, text, "*walk = uint8('B')")
        has_text(t, text, "p6_marshal_lvalues__name_sum(ptr_lump_t_name(l, 0))")
        has_text(t, text, "rows = ptr_lump_t_bbox(l, 0)\n")
        has_text(t, text, "ptr_lump_t_bbox(l, 0)[i / 3][i % 3] = int16(100 * i)")
        // the address of an element, of an element of a row, and of the field
        has_text(t, text, "var col : int? = ptr_pic_t_columnofs(pic, 0) + 2")
        has_text(t, text, "cell = addr(ptr_lump_t_bbox(l, 0)[1][2])")
        has_text(t, text, "whole = reinterpret<uint8[8]?>(ptr_lump_t_name(l, 0))")
        has_text(t, text, "ptr_lump_t_name(l, 0) + 8 - ptr_lump_t_name(l, 0)")
        // a `const` field, and an over-indexed trailing one read past its length
        has_text(t, text, "ptr_lump_t_code(l, 0)[2] = uint8('q')")
        has_text(t, text, "ptr_pic_t_columnofs(pic, 0)[i] = 10 * (i + 1)")
    }
    t |> run("marshal: a record field and an array-of-records field are the inner record's bytes through `ptr_T_f`, read, stored, addressed and copied whole") @(t : T?) {
        var text : string
        check_fixture(t, "p6_marshal_records", text)
        each_marshal_tier(t, "p6_marshal_records")
        has_text(t, text, "struct maptexture_t \{\n    name : uint8[8]\n    masked : int\n    outer : wrap_t\n    patchcount : int16\n    patches : mappatch_t[1]\n\}")
        has_text(t, text, "def ptr_maptexture_t_patches(bytes : uint8?; ofs : int) : uint8? \{\n    return reinterpret<uint8?>(bytes + (ofs + 21))\n")
        // the whole record's reader and writer copy an inner record through its own
        has_text(t, text, "    r.first = read_mappatch_t(bytes, ofs + 1)\n")
        has_text(t, text, "    write_mappatch_t(bytes, ofs + 1, copy.first)\n")
        has_text(t, text, "    for (k in range(1)) \{\n        r.patches[k] = read_mappatch_t(bytes, ofs + 21 + k * 6)\n")
        has_text(t, text, "        write_mappatch_t(bytes, ofs + 21 + k * 6, copy.patches[k])\n")
        // a field two records deep, stored, `op=` and stepped
        has_text(t, text, "write_mappatch_t_originx(ptr_wrap_t_first(ptr_maptexture_t_outer(t, 0), 0), 0, int16(5))")
        has_text(t, text, "write_mappatch_t_originy(ptr_wrap_t_first(ptr_maptexture_t_outer(t, 0), 0), 0, int16(int(read_mappatch_t_originy(ptr_wrap_t_first(ptr_maptexture_t_outer(t, 0), 0), 0)) + 2))")
        // an element of an array of records indexed by a variable, past its declared length
        has_text(t, text, "write_mappatch_t_patch(ptr_maptexture_t_patches(t, 0) + i * 6, 0, int16(i + 100))")
        // the address of an element, of a record field, and the decay passed as a pointer
        has_text(t, text, "mp = ptr_maptexture_t_patches(t, 0) + 1 * 6\n")
        has_text(t, text, "w = ptr_maptexture_t_outer(t, 0)\n")
        has_text(t, text, "p6_marshal_records__origin_sum(ptr_wrap_t_first(ptr_maptexture_t_outer(t, 0), 0))")
        has_text(t, text, "p6_marshal_records__origin_sum(ptr_maptexture_t_patches(t, 0))")
        // a whole inner record copied, read and written
        has_text(t, text, "write_mappatch_t(ptr_wrap_t_first(ptr_maptexture_t_outer(t + 3 * 27, 0), 0), 0, read_mappatch_t(ptr_maptexture_t_patches(t, 0) + 3 * 6, 0))")
        has_text(t, text, "var copy : mappatch_t = read_mappatch_t(ptr_maptexture_t_patches(t, 0) + 1 * 6, 0)")
        has_text(t, text, "write_mappatch_t(ptr_wrap_t_first(ptr_maptexture_t_outer(t, 0), 0), 0, copy)")
        has_text(t, text, "var held : wrap_t = read_wrap_t(ptr_maptexture_t_outer(t + 3 * 27, 0), 0)")
        has_text(t, text, "var inner : mappatch_t = read_mappatch_t(ptr_wrap_t_first(ptr_maptexture_t_outer(t, 0), 0), 0)")
        has_text(t, text, "7, 6, 27")
        // an array of records held by value is the das array, indexed directly
        has_text(t, text, "pv.two[1].patch = int16(int(pv.two[1].patch) + 2)")
        has_text(t, text, "var picked : mappatch_t = pv.two[1]")
        has_text(t, text, "pv.two[0] = held.first")
        has_text(t, text, "int(pv.two[i % 2].originx), 6")
    }
    t |> run("marshal: the shapes the emitter refuses, each naming the record") @(t : T?) {
        let packed = "#pragma pack(1)\ntypedef struct \{ short w; int o; \} disk_t;\nint main(void) \{ disk_t d; d.w = 1; return d.w; \}\n"
        rejects(t, "packed_unlisted", packed, "listed under `marshal`")
        rejects(t, "marshal_addr", "#pragma pack(1)\ntypedef struct \{ short w; int o; \} disk_t;\nint main(void) \{ disk_t d; disk_t *p = &d; return p->w; \}\n", "address of a value of the marshal-only record", "\{ \"marshal\": [\"disk_t\"] \}\n")
        let rows = "#pragma pack(1)\ntypedef struct \{ short x; short bbox[2][4]; \} node_t;\n#pragma pack()\nstatic unsigned char lump[2 * 18];\n"
        let row = converts(t, "marshal_row_pointer", rows + "int main(void) \{ node_t *n = (node_t *) lump; short *row = n[1].bbox[1]; row[0] = 9; return row[0]; \}\n", "\{ \"marshal\": [\"node_t\"] \}\n")
        has_text(t, row, "var row : int16? = addr(ptr_node_t_bbox(n + 1 * 18, 0)[1][0])")
        let use_out = "static unsigned char lump[64];\nint main(void) \{ out_t *o = (out_t *) lump; return o->x; \}\n"
        let in_t = "#pragma pack(1)\ntypedef struct \{ short a; \} in_t;\n"
        rejects(t, "marshal_record_field", "typedef struct \{ short a; \} in_t;\n#pragma pack(1)\ntypedef struct \{ short x; in_t rows[2]; \} out_t;\n#pragma pack()\n{use_out}", "field `out_t.rows` of a marshal-only record holds the record `in_t`, which is not listed under `marshal`", "\{ \"marshal\": [\"out_t\"] \}\n")
        rejects(t, "marshal_union_field", "typedef union \{ short a; int b; \} in_u;\n#pragma pack(1)\ntypedef struct \{ short x; in_u u; \} out_t;\n#pragma pack()\n{use_out}", "field `out_t.u` of a marshal-only record holds a union", "\{ \"marshal\": [\"out_t\"] \}\n")
        rejects(t, "marshal_record_rows", "{in_t}typedef struct \{ short x; in_t rows[2][2]; \} out_t;\n#pragma pack()\n{use_out}", "field `out_t.rows` of a marshal-only record is an array of arrays of records", "\{ \"marshal\": [\"in_t\", \"out_t\"] \}\n")
        rejects(t, "marshal_pointer_array", "#pragma pack(1)\ntypedef struct \{ short x; char *names[2]; \} out_t;\n#pragma pack()\n{use_out}", "field `out_t.names` of a marshal-only record is an array of `ptr`", "\{ \"marshal\": [\"out_t\"] \}\n")
        rejects(t, "marshal_records_address", "{in_t}typedef struct \{ short x; in_t rows[2]; \} out_t;\n#pragma pack()\nstatic unsigned char lump[64];\nint main(void) \{ out_t *o = (out_t *) lump; return ((in_t *) &o->rows)[1].a; \}\n", "the address of `out_t.rows`, an array of marshal-only records", "\{ \"marshal\": [\"in_t\", \"out_t\"] \}\n")
        rejects(t, "marshal_records_by_value", "{in_t}typedef struct \{ short x; in_t rows[2]; \} out_t;\n#pragma pack()\nint main(void) \{ out_t v; in_t *p = v.rows; return p->a; \}\n", "the decay of an array of the marshal-only record `in_t` held by value", "\{ \"marshal\": [\"in_t\", \"out_t\"] \}\n")
        rejects(t, "marshal_array", "#pragma pack(1)\ntypedef struct \{ short w; int o; \} disk_t;\nstatic disk_t table[3];\nint main(void) \{ return table[1].w; \}\n", "array of the marshal-only record", "\{ \"marshal\": [\"disk_t\"] \}\n")
    }
}

def p3_fixtures(t : T?) {
    t |> run("switch: the if-chain where no case falls through and breaks are tail-only, the matched-flag loop otherwise, enum compares, the cont epilogue, nested switches") @(t : T?) {
        var text : string
        check_fixture(t, "p3_switch", text)
        // c_switch: C's arms, tail breaks and all, the value read in place (P9.12)
        has_text(t, text, "    c_switch(x) \{\n        case(1) \{\n            r = 10\n            break\n        \}\n        case(2, 3) \{\n            r = 20\n            break\n        \}\n        case(-4) \{\n            \{\n                let k : int = x * 2\n")
        // every arm returns and one is the default: no trailing zero return
        has_text(t, text, "    c_switch(u) \{\n        case(_) \{\n            return 99\n        \}\n        case(1u) \{\n            return 1\n        \}\n        case(7u) \{\n            return 7\n        \}\n    \}\n\}\n")
        has_text(t, text, "    c_switch(t) \{\n        case(mobjtype_t.MT_PLAYER) \{")
        // falling into the next arm: no break at the arm's end
        has_text(t, text, "        case(5) \{\n            let _t1 = n\n            n++\n            trace[_t1] = 5\n        \}\n        case(9) \{")
        has_text(t, text, "        case(1) \{\n            r += 1\n        \}\n        case(2) \{\n            r += 2\n            break\n        \}\n        case(_) \{\n            r += 50\n            break\n        \}\n        case(3) \{\n")
        has_text(t, text, "            r += 1\n            if (y != 0) \{\n                break\n            \}\n            r += 10\n            break\n")
        has_text(t, text, "    for (i in range(6)) \{\n        c_switch(i % 3) \{\n            case(1) \{\n                continue\n            \}\n")
        has_text(t, text, "            c_switch(b) \{\n                case(1) \{\n                    r = 11\n                    break\n")
        has_text(t, text, "    c_switch(v) \{\n        case(8589934592l) \{")
        has_text(t, text, "if (b == 2) \{\n                    break\n                \}")
        t |> equal(text |> find("_flag") < 0 && text |> find("_cond") < 0, true, text)
    }
    t |> run("goto: labels numbered per function with the C name as a comment, forward and backward jumps, a jump out of nested loops, a block flattened for a goto into it") @(t : T?) {
        var text : string
        check_fixture(t, "p3_goto", text)
        has_text(t, text, "label 1:  // retry\n    if (p3_goto__try_lock() == 0) \{\n        n++\n        goto label 1\n    \}")
        has_text(t, text, "return n\n    label 2:  // fail\n    n = -n")
        has_text(t, text, "found = i * 10 + j\n                goto label 1\n")
        has_text(t, text, "    label 1:  // done\n    return found")
        has_text(t, text, "r += 1\n    r += 10\n    label 1:  // inside\n    r += 100")
        has_text(t, text, "r = 2\n    \{\n        let unused : int = 7\n        r += unused\n    \}\n    label 1:  // skip")
        has_text(t, text, "label 1:  // again\n    n += 2\n    if (n < 7) \{\n        goto label 1")
    }
    t |> run("setjmp: the contained site as try/recover with the target check, the single-branch site flat when its tail calls nothing and the rerun loop otherwise, longjmp as c_longjmp") @(t : T?) {
        var text : string
        check_fixture(t, "p3_setjmp", text)
        has_text(t, text, "require c_runtime/setjmp")
        has_text(t, text, "var private p3_setjmp__outer : CJmpBuf")
        has_text(t, text, "def private p3_setjmp__deep(n : int; var target : CJmpBuf?; v : int) \{\n    p3_setjmp__depth_reached = n\n    if (n == 0) \{\n        c_longjmp(target, v)")
        has_text(t, text, "    try \{\n        if (fail_at != 0) \{\n            p3_setjmp__deep(fail_at, addr(buf), value)\n        \}\n        status = 100\n    \} recover \{\n        if (c_jmp_target != addr(buf)) \{\n            c_jmp_rethrow()\n        \}\n        c_jmp_target = null\n        status = -1\n    \}")
        // the tail returns, which das refuses in an arm: the arm is a block answering whether it returned
        has_text(t, text, "    var _sj_ret : int\n    var _sj_returned = false\n    var _sj_run = true\n    var _sj_val = 0\n    while (_sj_run) \{\n        _sj_run = false\n        try \{\n            _sj_returned = invoke($() : bool \{\n                if (_sj_val != 0) \{\n                    _sj_ret = 1\n                    return true\n                \}\n                c_longjmp(addr(buf), 0)\n                _sj_ret = 2\n                return true\n            \})\n        \} recover \{")
        has_text(t, text, "            _sj_run = true\n        \}\n    \}\n    if (_sj_returned) \{\n        return _sj_ret\n    \}\n")
        has_text(t, text, "_sj_val = buf.val\n            _sj_run = true")
        // a single-branch site whose tail calls nothing is flat, the tail once after the `try`
        has_text(t, text, "    var st : int = 0\n    try \{\n        if (fail != 0) \{\n            p3_setjmp__deep(2, addr(buf), 0)\n        \}\n        c_volatile_store(st, 1)\n    \} recover \{\n        if (c_jmp_target != addr(buf)) \{\n            c_jmp_rethrow()\n        \}\n        c_jmp_target = null\n    \}\n    c_volatile_store(st, c_volatile_load(st) + 20)\n    return c_volatile_load(st) + p3_setjmp__depth_reached\n\}")
        // one whose tail longjmps to its own buffer keeps the rerun loop
        has_text(t, text, "    var passes : int = 0\n    var _sj_ret : int\n    var _sj_returned = false\n    var _sj_run = true\n    var _sj_val = 0\n    while (_sj_run) \{\n        _sj_run = false\n        try \{\n            _sj_returned = invoke($() : bool \{\n                if (_sj_val == 0) \{\n")
        rejects(t, "setjmp_value", "#include <setjmp.h>\nint main(void) \{ jmp_buf b; int n = 0; while (setjmp(b) < 2) n++; return n; \}\n", "trampoline form")
        rejects(t, "setjmp_flat_branch_break", "#include <setjmp.h>\nint main(void) \{ jmp_buf b; int i = 0, n = 0; while (i < 5) \{ i++; if (!setjmp(b)) \{ if (i == 3) break; n++; \} n += 100; \} return n; \}\n", "tail leaves an enclosing loop")
        rejects(t, "setjmp_flat_tail_continue", "#include <setjmp.h>\nint main(void) \{ jmp_buf b; int i = 0, n = 0; while (i < 5) \{ i++; if (setjmp(b) == 0) \{ n++; \} if (i == 2) continue; n += 100; \} return n; \}\n", "tail leaves an enclosing loop")
        rejects(t, "setjmp_tail_break", "#include <setjmp.h>\nint main(void) \{ jmp_buf b; int i = 0; while (i < 3) \{ if (setjmp(b)) \{ i = 9; \} i++; if (i > 1) break; \} return i; \}\n", "tail leaves an enclosing loop")
    }
    t |> run("alloca: the per-function arena with its guard, allocations accumulating to the function's exit, __builtin_ names through the shim list, options stack") @(t : T?) {
        var text : string
        check_fixture(t, "p3_alloca", text)
        has_text(t, text, "options indenting = 4\noptions solid_context\noptions stack = 8388608\n")
        has_text(t, text, "def private p3_alloca__variable(n : int) : int \{\n    var _c_astack : uint8[65536]\n    var _c_aoff = 0")
        has_text(t, text, "if (_c_aoff + int(uint64(n)) > 65536) \{\n        panic(\"alloca past the function's 65536 byte arena\")\n    \}\n    var _t0 = reinterpret<void?>(addr(_c_astack[_c_aoff]))\n    _c_aoff += (int(uint64(n)) + 15) & ~15")
        has_text(t, text, "crt::memset(reinterpret<void?>(buf), 3, uint64(n))")
        has_text(t, text, "var slot : int? = reinterpret<int?>(_t0)")
        t |> equal(text |> find("__builtin_alloca") < 0, true, "a builtin name survived:\n{text}")
        t |> equal(text |> find("def private p3_alloca__sum_bytes(var p : uint8?; n : int) : int \{\n    var s : int = 0") >= 0, true, text)
    }
}

def p4_fixtures(t : T?) {
    t |> run("bitfields: [c_bitfields] with clang's units, openers and padding, folded initializers, steps and compound stores spelled `x += 1`, F5's alignment") @(t : T?) {
        var text : string
        check_fixture(t, "p4_bitfields", text)
        has_text(t, text, "require c_runtime/c_bitfields")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8\", a = 3, b = 5)]\nstruct BF \{\n    a : uint\n    b : int\n    e : int16\n\}")
        has_text(t, text, "[c_bitfields(lo = 3, _0 = 2, mid = 4, _bits1 = \"uint\", hi = 6)]\nstruct Pad \{\n    lo, mid, hi : uint\n\}")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint64\", a = 3, b = 5, wide = 40, flag = 1, neg = 1)]")
        has_text(t, text, "typeinfo alignof(type<BF>) == 2, \"BF: clang lays it out as size 4, align 4, its bitfield units align 2\")")
        has_text(t, text, "static_assert(typeinfo offsetof < _bits1 > (type<Pad>) == 4")
        has_text(t, text, "var private p4_bitfields__g : BF = BF(_bits0 = uint8((9u & 0x7u) | ((uint(-3) & 0x1fu) << 3u)), e = int16(7))")
        has_text(t, text, "BF(_bits0 = uint8((uint(-1) & 0x1fu) << 3u))")
        has_text(t, text, "var r : BF = BF(_bits0 = uint8((uint(v) & 0x7u) | ((uint(v - 20) & 0x1fu) << 3u)), e = int16(v))")
        has_text(t, text, "Mixed(_bits0 = (uint64(6u8) & 0x7ul) | ((uint64(3) & 0x1ful) << 3ul) | ((uint64(-5l) & 0xfffffffffful) << 8ul))")
        has_text(t, text, "p.a += 1u\n    p.b += 1\n")
        has_text(t, text, "let _t0 = s.a\n    s.a += 1u\n")
        has_text(t, text, "m.flag = 1 != 0\n")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint16\", a = 8, b = 8)]\nstruct R \{")
        has_text(t, text, "\"W: clang lays it out as size 8, align 4, its das alignment is 2\")")
        has_text(t, text, "\n\nstruct T \{\n    x, y : int\n\}")
        has_text(t, text, "Full(_bits0 = 18364758544493064720ul, _bits1 = (100ul & 0x7ful) | (((1 != 0 ? 1ul : 0ul) & 0x1ul) << 7ul))")
        has_text(t, text, "f.all += 1ul\n    f.top -= 1ul\n")
        has_text(t, text, "ll.q -= 1l\n")
        has_text(t, text, "h.bf.b += 3\n")
        has_text(t, text, "p.hi <<= 1u\n")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8\", a = 3)]\nstruct Narrow")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8\", q = 4)]\nstruct LL")
        has_text(t, text, "[c_bitfields(f = 3)]\nstruct Names \{\n    _1, _bits9 : int\n    f : uint\n\}")
        t |> equal(text |> find("_pad") < 0 && text |> find("\"uint8[") < 0, true, "naturally aligned units place every record here, with no padding field and no byte unit:\n{text}")
        has_text(t, text, "struct W \{\n    x : uint8[3]\n    r : R\n\}")
        let msvc <- convert("{FIXTURES}/p4_bitfields.c", path_join(work_root, "p4_bitfields_msvc"), "msvc")
        t |> equal(msvc.ok, true, msvc.error)
        has_text(t, msvc.das_text, "[c_bitfields(a = 3, b = 5)]\nstruct BF \{")
        has_text(t, msvc.das_text, "[c_bitfields(lo = 3, _0 = 2, mid = 4, _bits1 = \"uint\", hi = 6)]\nstruct Pad \{")
    }
    t |> run("bitfields: the layout law measures each record once, so a 20-deep nest and a 12-deep F5 chain convert within 30 s (HEAD before the memo: 20 s for the plain nest alone)") @(t : T?) {
        let nest = build_string() $(var w) {
            w |> write("struct D0 \{ int k; \};\n")
            for (i in range(1, 20)) {
                w |> write("struct D{i} \{ struct D{i - 1} a; struct D{i - 1} b; int k; \};\n")
            }
            w |> write("struct L0 \{ unsigned a : 3; int b : 5; short e; \};\n")
            for (i in range(1, 12)) {
                w |> write("struct L{i} \{ struct L{i - 1} a; struct L{i - 1} b; \};\n")
            }
            w |> write("int main(void) \{ return (int) (sizeof(struct D19) > sizeof(struct L11)); \}\n")
        }
        let dir = path_join(work_root, "nest")
        mkdir(dir)
        let c_path = path_join(dir, "nest.c")
        fwrite(c_path, nest)
        let started = ref_time_ticks()
        let res <- convert(c_path, path_join(dir, "out"), "linux")
        let seconds = get_time_usec(started) / 1000000
        t |> equal(res.ok, true, res.error)
        t |> equal(seconds < 30, true, "{seconds} s")
        has_text(t, res.das_text, "typeinfo alignof(type<L11>) == 2,\n            \"L11: clang lays it out as size 8192, align 4, its das alignment is 2\")")
    }
    t |> run("_Bool: a das bool everywhere, `int_of(b)` where C reads a number, the truth of the result on a compound store") @(t : T?) {
        var text : string
        check_fixture(t, "p4_bool", text)
        has_text(t, text, "    if (b) \{\n        x += 100\n")
        has_text(t, text, "b = (int(int_of(b)) + 1) != 0\n")
        has_text(t, text, "c = (int(int_of(c)) | 0) != 0\n")
        has_text(t, text, "p4_bool__take(b), p4_bool__take(x > 9), p4_bool__take(x != 0)")
        has_text(t, text, "arr[int_of(b)]")
        has_text(t, text, "return int_of(b)\n")
        has_text(t, text, "var p : bool? = addr(b)")
        has_text(t, text, "if (!f.on) \{")
        rejects(t, "bool_step", "int main(void) \{ _Bool b = 0; b++; return b; \}\n", "a `_Bool` step (`b++`, `s.f++`) is not lowered yet")
        rejects(t, "bool_bitfield_step", "struct F \{ _Bool on : 1; \};\nint main(void) \{ struct F f = \{ 0 \}; f.on++; return f.on; \}\n", "a `_Bool` step (`b++`, `s.f++`) is not lowered yet")
    }
}

def p4_union_fixtures(t : T?) {
    t |> run("unions: [c_union] over one storage, members through ref operators, initializers as stores, anonymous members as `_anon<N>`") @(t : T?) {
        var text : string
        check_fixture(t, "p4_unions", text)
        has_text(t, text, "require c_runtime/c_union")
        has_text(t, text, "[c_union]\nstruct Value \{\n    gc : GCObject?\n    p : void?\n    n : double\n    i : int64\n\}")
        has_text(t, text, "[c_union]\nstruct Mix \{\n    pt : Point\n    bytes : uint8[12]\n    i : int\n\}")
        has_text(t, text, "[c_union(size = 4, align = 4)]\nstruct Wrap \{")
        has_text(t, text, "[c_union(size = 12, align = 4)]\nstruct Slots \{\n    slot : int[int(anon_26.SLOTS)]")
        has_text(t, text, "[c_union(size = 12, align = 4)]\nstruct Nested \{")
        has_text(t, text, "[c_union]\nstruct Ragged \{")
        has_text(t, text, "static_assert(typeinfo offsetof < _storage > (type<Mix>) == 0, \"Mix: every member sits at 0\")")
        has_text(t, text, "var m : Mix\n    m.pt = Point(x = 1, y = 2)\n")
        has_text(t, text, "m.i++\n")
        has_text(t, text, "p4_unions__bump(addr(m.i))")
        has_text(t, text, "var h : Half\n    p4_unions__fill(")
        has_text(t, text, "var gtags : Tagged[2] = fixed_array(Tagged(tag = 1), Tagged(tag = 2))")
        has_text(t, text, "    p4_unions__gmix.i = 16909060\n    gtags[0].m.i = 7\n    gtags[1].m.pt = Point(x = 3, y = 4)\n")
        has_text(t, text, "    pbits = unsafe(addr(p4_unions__gbits.u))\n")
        has_text(t, text, "    pbig = unsafe(addr(big[5]))\n")
        has_text(t, text, "    later = Later(p = unsafe(addr(later_target)))\n    later.u.u = 3u\n")
        has_text(t, text, "var t : Tagged = Tagged(tag = 5)\n    t.m.i = 9\n")
        has_text(t, text, "var arr : Mix[2] = fixed_array(Mix(), Mix())\n    arr[0].i = 1\n    arr[1].pt = Point(x = 5, y = 6)\n")
        has_text(t, text, "var o1 : Order = Order(a = _t")
        has_text(t, text, "var out : Out\n    out._c_in.s = int16(5)\n")
        has_text(t, text, "var sparse : Bits[40]\n    sparse[3].u = 4u\n")
        has_text(t, text, "def private p4_unions__decay_read(h_in : Half) : int \{\n    var h = h_in\n")
        has_text(t, text, "def private p4_unions__store_struct(q_in : Q) : int \{\n    var q = q_in\n")
        has_text(t, text, "def private p4_unions__step_union(h_in : Half) : int \{\n    var h = h_in\n")
        has_text(t, text, "var zero : Mix\n")
        has_text(t, text, "int(uint64(0))")
        has_text(t, text, "struct Shape \{\n    kind : int\n    _anon1 : anon_29\n    _anon2 : anon_30\n\}")
        has_text(t, text, "var sh : Shape = Shape(kind = 1, _anon2 = anon_30(w = int16(3), h = int16(4)))\n    sh._anon1.radius = 2.5lf\n")
        let msvc <- convert("{FIXTURES}/p4_unions.c", path_join(work_root, "p4_unions_msvc"), "msvc")
        t |> equal(msvc.ok, true, msvc.error)
        has_text(t, msvc.das_text, "[c_union]\nstruct Value \{")
        has_text(t, msvc.das_text, "[c_union]\nstruct Wrap \{")
        has_text(t, msvc.das_text, "static_assert(typeinfo sizeof(type<Wrap>) == 8 && typeinfo alignof(type<Wrap>) == 4")
    }
    p4_union_rejects(t)
}

def p4_bitfield_rejects(t : T?) {
    t |> run("bitfields: what the lowering refuses, each with its reason") @(t : T?) {
        rejects(t, "bitfield_enum", "enum E \{ A, B \};\nstruct S \{ enum E k : 2; int n; \};\nint main(void) \{ struct S s = \{ B, 2 \}; return s.k + s.n; \}\n", "bitfield `S.k` of enum type is not lowered yet")
        rejects(t, "bitfield_opener_name", "struct S \{ unsigned _bits0 : 3; int n; \};\nint main(void) \{ struct S s = \{ 1, 2 \}; return s._bits0 + s.n; \}\n", "field `S._bits0` is spelled like a storage or padding name")
        rejects(t, "bitfield_padding_name", "struct S \{ unsigned _1 : 3; int n; \};\nint main(void) \{ struct S s = \{ 1, 2 \}; return s._1 + s.n; \}\n", "field `S._1` is spelled like a storage or padding name")
        rejects(t, "bitfield_unit_name", "struct S \{ unsigned a : 3; int _bits0; \};\nint main(void) \{ struct S s = \{ 1, 2 \}; return s.a + s._bits0; \}\n", "field `S._bits0` is spelled like a storage or padding name")
        rejects(t, "bitfield_marshal", "struct S \{ unsigned a : 3; int n; \};\nint main(void) \{ struct S s = \{ 1, 2 \}; return s.a + s.n; \}\n", "bitfields of the marshal-only record `S`", "\{\"marshal\": [\"S\"]\}\n")
        rejects(t, "bitfield_aligned", "struct A16 \{ int a : 3; char pad[15]; \} __attribute__((aligned(16)));\nint main(void) \{ struct A16 s = \{ 1 \}; return s.a; \}\n", "record `A16` has an alignment attribute das cannot spell: clang aligns it to 16, its members to 4; not lowered yet")
        rejects(t, "unnamed_aligned4", "struct __attribute__((aligned(4))) A \{ char a; int : 20; \};\nint main(void) \{ struct A s = \{ 1 \}; return s.a - 1; \}\n", "record `A` has an alignment attribute das cannot spell: clang aligns it to 4, its members to 1; not lowered yet")
        rejects(t, "unnamed_aligned8", "struct __attribute__((aligned(8))) A \{ char a; int : 20; \};\nint main(void) \{ struct A s = \{ 1 \}; return s.a - 1; \}\n", "record `A` has an alignment attribute das cannot spell: clang aligns it to 8, its members to 1; not lowered yet")
        rejects(t, "f5_holder_aligned", "struct N \{ char a; unsigned b : 20; \};\nstruct __attribute__((aligned(8))) H \{ char c; struct N n; \};\nint main(void) \{ struct H h = \{ 1, \{ 2, 3 \} \}; return h.n.b - 3; \}\n", "record `H` has an alignment attribute das cannot spell: clang aligns it to 8, its members to 4; not lowered yet")
        rejects(t, "unnamed_marshal", "struct __attribute__((aligned(16))) S \{ char a; long long : 20; \};\nint main(void) \{ struct S v; v.a = 7; return v.a - 7; \}\n", "bitfields of the marshal-only record `S` are not lowered yet", "\{\"marshal\": [\"S\"]\}\n")
        rejects(t, "packed_int_first", "struct __attribute__((packed)) P \{ int n; unsigned a : 3; \};\nint main(void) \{ struct P s = \{ 1, 2 \}; return s.a + s.n; \}\n", "record `P` has bitfields and das cannot lay it out as clang does; not lowered yet")
        rejects(t, "pack1_int_at_2", "#pragma pack(1)\nstruct P \{ unsigned a : 3; char c; int x; \};\n#pragma pack()\nint main(void) \{ struct P s = \{ 1, 2, 3 \}; return s.a + s.x; \}\n", "record `P` has bitfields and das cannot lay it out as clang does; not lowered yet")
        rejects(t, "packed_nine_bytes", "struct __attribute__((packed)) P \{ char c; unsigned x : 7; unsigned long long a : 60; \};\nint main(void) \{ struct P s = \{ 1, 2, 3 \}; return (int) s.a + s.c; \}\n", "record `P` has bitfields and das cannot lay it out as clang does; not lowered yet")
        let msvc <- convert(path_join(work_root, "rejected/packed_int_first.c"), path_join(work_root, "rejected/packed_int_first_msvc"), "msvc")
        t |> equal(msvc.ok, false, msvc.das_text)
        t |> equal(msvc.error |> find("record `P` has bitfields and das cannot lay it out as clang does") >= 0, true, msvc.error)
        rejects(t, "bitfield_packed_attribute", "struct __attribute__((packed)) P \{ char c; int n; unsigned a : 3; \};\nint main(void) \{ struct P s = \{ 1, 2, 3 \}; return s.a + s.c; \}\n", "record `P` has bitfields and das cannot lay it out as clang does; not lowered yet")
        rejects(t, "aligned_container", "struct P8 \{ int x; int y; \} __attribute__((aligned(8)));\nstruct C3 \{ char c; struct P8 p; \};\nint main(void) \{ struct C3 s = \{ 1, \{ 2, 3 \} \}; return s.p.y; \}\n", "record `P8` is not laid out naturally")
    }
}

def p4_layout_leftovers(t : T?) {
    t |> run("a union's bitfield member is a property pair; byte units and padding fields reproduce clang where no naturally aligned unit does") @(t : T?) {
        var text : string
        check_fixture(t, "p4_layout_leftovers", text)
        has_text(t, text, "[c_union(f0 = 8)]\nstruct Pun \{\n    f0 : int\n    f1 : uint\n\}")
        has_text(t, text, "[c_union(f = 5)]\nstruct Wide \{")
        has_text(t, text, "[c_union(size = 2, align = 1)]\nstruct Gap \{\n    c : uint8\n\}")
        has_text(t, text, "[c_union]\nstruct Zero \{\n    a : int16\n    b, c : int\n\}")
        has_text(t, text, "[c_bitfields(f0 = 16, f1 = 14, _bits1 = \"uint8[2]\", f3 = 12, _bits2 = \"uint\", f5 = 19, _bits3 = \"uint\", f6 = 30, _bits4 = \"uint\", f7 = 27)]\nstruct Cramped \{")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8[3]\", f0 = 24, _bits1 = \"uint\", f2 = 20)]\nstruct Lead3 \{")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8[5]\", x = 40)]\nstruct Five \{\n    c : uint8\n    x : uint64\n    _pad0 : uint8[2]\n\}")
        has_text(t, text, "struct Tail3 \{\n    f0 : uint\n    f1 : int16\n    f2, f3, f4 : uint\n")
        has_text(t, text, "struct HoldBF \{\n    bf : BF\n    y : int16\n    _pad0 : uint8[2]\n\}")
        has_text(t, text, "struct CharBF \{\n    c : uint8\n    _pad0 : uint8[3]\n    bf : BF\n\}")
        has_text(t, text, "struct OnlyPad \{\n    a : uint8\n    _pad0 : uint8[3]\n\}")
        has_text(t, text, "_bits1 = c_unit_bytes(4000u & 0xfffu, default<uint8[2]>)")
        has_text(t, text, "typeinfo alignof(type<HoldBF>) == 2,\n            \"HoldBF: clang lays it out as size 8, align 4, its das alignment is 2\")")
        has_text(t, text, "typeinfo alignof(type<Narrow>) == 1,\n            \"Narrow: clang lays it out as size 4, align 4, its bitfield units align 1\")")
        has_text(t, text, "static_assert(typeinfo offsetof < _bits1 > (type<Cramped>) == 5")
        has_text(t, text, "    p4_layout_leftovers__gpun.f0 = -3\n")
        has_text(t, text, "a.f0 += 1\n    a.f0 += 3\n    a.f0 -= 1\n")
        has_text(t, text, "pin.u.f0 -= 1\n")
        has_text(t, text, "p[2].bf.a += 1u\n")
        has_text(t, text, "p[2].u.s += 1u\n")
        has_text(t, text, "p[2].bf.b += 3\n")
        has_text(t, text, "p[1].u.s |= 2\n")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8[6]\", a = 3, b = 40)]\nstruct WideJoin \{")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8[3]\", a = 12, b = 12, _bits1 = \"uint\", d = 7, e = 20)]\nstruct SplitJoin \{")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8[2]\", a = 9)]\nstruct ZeroSkip \{\n    c : uint8\n    a : uint\n    _pad0 : uint8[1]\n    d : uint8\n    _pad1 : uint8[3]\n\}")
        has_text(t, text, "struct ZeroTail \{\n    p0 : int16\n    _pad0 : uint8[2]\n\}")
        has_text(t, text, "[c_bitfields(a = 3)]\nstruct FloorUnit \{\n    c : uint8\n    _pad0 : uint8[7]\n    a : uint\n\}")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8[8]\", a = 64)]\nstruct Wide64 \{")
        has_text(t, text, "[c_bitfields(_bits0 = \"uint8\", a = 3, _bits1 = \"uint8[3]\", b = 20)]\nstruct PackedBits \{")
        has_text(t, text, "[c_union(f = 5, size = 1, align = 1)]\nstruct PackedUnion \{")
        has_text(t, text, "[c_union(b = 1)]\nstruct Flag \{")
        has_text(t, text, "struct PadName \{\n    _pad0, x : int\n\}")
        let msvc <- convert("{FIXTURES}/p4_layout_leftovers.c", path_join(work_root, "p4_layout_leftovers_msvc"), "msvc")
        t |> equal(msvc.ok, true, msvc.error)
        has_text(t, msvc.das_text, "[c_union(f0 = 2, size = 4, align = 1)]\nstruct Only \{")
        has_text(t, msvc.das_text, "struct OnlyPad \{\n    a : uint8\n    _pad0 : uint8[7]\n\}")
        has_text(t, msvc.das_text, "[c_union(f = 5, size = 8, align = 1)]\nstruct Wide \{")
        has_text(t, msvc.das_text, "[c_union(f0 = 8)]\nstruct Pun \{")
        has_text(t, msvc.das_text, "[c_bitfields(a = 9)]\nstruct ZeroAfterBits \{\n    c : uint8\n    a : uint\n    d : uint8\n    _pad0 : uint8[7]\n\}")
        has_text(t, msvc.das_text, "typeinfo alignof(type<ZeroAfterBits>) == 4,\n            \"ZeroAfterBits: clang lays it out as size 16, align 8, its bitfield units align 4\")")
        has_text(t, msvc.das_text, "[c_bitfields(x = 3)]\nstruct ZeroAfterPlain \{\n    x, y, d : uint8\n\}")
        rejects(t, "pad_name", "struct S \{ char _pad0; struct \{ unsigned a : 3; int b : 5; short e; \} bf; short y; \};\nint main(void) \{ struct S s = \{ 1 \}; return s._pad0 - 1; \}\n", "field `S._pad0` is spelled like a padding field")
    }
}

def p4_union_rejects(t : T?) {
    t |> run("unions: what the union lowering refuses, each with its reason") @(t : T?) {
        rejects(t, "union_bitfield_enum", "enum E \{ A, B \};\nunion U \{ enum E k : 2; int n; \};\nint main(void) \{ union U u; u.n = 1; return u.k; \}\n", "bitfield `U.k` of enum type is not lowered yet")
        rejects(t, "union_bitfield_align", "union U \{ unsigned align : 3; int n; \};\nint main(void) \{ union U u; u.n = 1; return u.align; \}\n", "bitfield `U.align` is spelled like an argument of `[c_union]`")
        rejects(t, "union_unnamed_only", "union U \{ int : 4; \};\nint main(void) \{ union U u; return (int) sizeof u - 1; \}\n", "union `U` has no member; not lowered yet")
        rejects(t, "union_bitfield_size", "union U \{ unsigned size : 3; int n; \};\nint main(void) \{ union U u; u.n = 1; return u.size; \}\n", "bitfield `U.size` is spelled like an argument of `[c_union]`")
        rejects(t, "union_aligned", "union A \{ int i; char c; \} __attribute__((aligned(16)));\nint main(void) \{ union A a; a.i = 1; return a.c; \}\n", "union `A` of size 16 and alignment 16 is not laid out naturally")
        rejects(t, "union_packed", "union __attribute__((packed)) P \{ char c; int i; \};\nint main(void) \{ union P p; p.i = 1; return p.c - 1; \}\n", "union `P` aligns to 1, below member `i`'s alignment 4; not lowered yet")
        rejects(t, "union_empty", "union E \{\};\nint main(void) \{ union E e; return (int) sizeof e; \}\n", "union `E` has no member; not lowered yet")
        rejects(t, "union_marshal", "#pragma pack(1)\ntypedef struct \{ short w; int o; \} disk_t;\n#pragma pack()\nunion DU \{ disk_t d; char c; \};\nint main(void) \{ union DU u; u.c = 0; return u.c; \}\n", "union `DU` holds the marshal-only record `disk_t`; not lowered yet", "\{ \"marshal\": [\"disk_t\"] \}\n")
        rejects(t, "union_storage_name", "union S \{ int _storage; char c; \};\nint main(void) \{ union S s; s.c = 1; return s.c; \}\n", "member `S._storage` is spelled like the storage field of `[c_union]`")
        rejects(t, "anon_name", "struct S \{ int _anon1; union \{ int i; \}; \};\nint main(void) \{ struct S s; s.i = 1; return s.i - 1; \}\n", "field `S._anon1` is spelled like the name of an anonymous member")
        rejects(t, "anon_no_name", "struct S \{ int t; struct \{ int : 4; \}; \};\nint main(void) \{ struct S s; s.t = 0; return s.t; \}\n", "anonymous member of `struct S` exposes no field name; not dumped yet")
        // an anonymous member takes the union's initializer (row 296; the tiers: test_union_anon_init.das)
        as_native(t, written_source("kept", "anon_init", "#include <stdio.h>\nunion U \{ struct \{ int a; \}; int b; \};\nint main(void) \{ union U u = \{ \{ 1 \} \}; printf(\"%d\\n\", u.a); return u.a - 1; \}\n", ""), path_join(work_root, "anon_init"))
        rejects(t, "zero_length", "struct Z \{ int n; char z[0]; \};\nint main(void) \{ struct Z s; s.n = 0; return s.n; \}\n", "a zero-length array (a GNU extension) is not lowered yet")
    }
}

// P9.32: function pointers C types loosely: a function declared without a prototype, a call
// through `T (*)()`, a pointer to a variadic function
def p9_function_pointer_fixtures(t : T?) {
    t |> run("a pointer to a variadic function is its list-taking adapter; a call through it passes the trailing arguments as one list") @(t : T?) {
        var text : string
        check_fixture(t, "p9_variadic_pointer", text)
        check_compiled_tiers(t, "p9_variadic_pointer")
        has_text(t, text, "var _c_print : function<(var a0 : uint8?; a1 : CVaList) : void>")
        has_text(t, text, "_c_print = @@p9_variadic_pointer__to_console__va_list")
        has_text(t, text, "invoke(_c_print, cstr(\"version: %4.2f %d\\n\"), to_cvalist((1.09lf, 7)))")
        has_text(t, text, "invoke(_c_print, cstr(\"plain\\n\"), to_cvalist(VaNone()))")
        has_text(t, text, "def sum__va_list(a0 : int; a1 : CVaList) : int \{\n    return sum`va(a0, a1)\n\}\n")
        has_text(t, text, "var back : function<(a0 : int; a1 : CVaList) : int> = @@sum__va_list")
        let say = "#include <stdarg.h>\nstatic int say(const char *f, ...) \{ va_list a; va_start(a, f); va_end(a); return f[0]; \}\nstatic int plain(const char *f, int x) \{ return f[0] + x; \}\n"
        rejects(t, "variadic_to_plain", say + "typedef struct \{ int (*fn)(); \} cmd_t;\ncmd_t cmds[] = \{\{(int (*)()) say\}\};\nint main(void) \{ return cmds[0].fn(\"a\", 5) - 'a'; \}\n", "a cast between pointers to a variadic and a non-variadic function is not lowered yet")
        rejects(t, "plain_to_variadic", say + "int main(void) \{ int (*p)(const char *, ...) = (int (*)(const char *, ...)) plain; return p(\"a\", 1) - 'a' - 1 + say(\"\"); \}\n", "a cast between pointers to a variadic and a non-variadic function is not lowered yet")
    }
    t |> run("unprototyped function pointers: a reference typed `void ()` before its definition is reinterpreted, a call with arguments through `T (*)()` goes through the promoted arguments' type") @(t : T?) {
        var text : string
        check_fixture(t, "p9_unprototyped", text)
        check_compiled_tiers(t, "p9_unprototyped")
        has_text(t, text, "states[0].action.acv = unsafe(reinterpret<function<() : void>>(@@A_Hurt))")
        has_text(t, text, "invoke(reinterpret<function<(var a0 : int?; a1 : int; a2 : double) : void>>(step), addr(total), int(small), double(half))")
        has_text(t, text, "invoke(reinterpret<function<(var a0 : void?) : void>>(poll.procedure), poll.arg)")
    }
    t |> run("declarator groups (P7.5): a parenthesized pointer `int (*const)`, a function returning a function pointer, a pointer to one and an array of those") @(t : T?) {
        var text : string
        check_fixture(t, "p7_declarator_groups", text)
        has_text(t, text, "def private p7_declarator_groups__pick(a : int; b : int) : function<(a0 : int; a1 : int) : int> \{")
        has_text(t, text, "def private p7_declarator_groups__store(var x : int?; v : int) \{")
        has_text(t, text, "var p : int? = addr(cells[0])")
        has_text(t, text, "var choose : function<(a0 : int; a1 : int) : function<(a0 : int; a1 : int) : int>> = @@p7_declarator_groups__pick")
        has_text(t, text, "var _c_table : function<(a0 : int) : function<(a0 : int; a1 : int) : int>> [2]")
        // C calls the first returned pointer before it calls the table's entry (`pick add get sub`)
        has_text(t, text, "    let _t2 = p7_declarator_groups__pick(1, 1)\n    let _t4 = invoke(_t2, 3, 4)\n    let _t3 = invoke(_c_table[1], 0)\n")
        has_text(t, text, "printf(cstr(\"%d %d\\n\"), _t4, invoke(_t3, 9, 4))")
        has_text(t, text, "def private p7_declarator_groups__row0 : int[3]? \{")
        has_text(t, text, "var row_of : function<() : int[3]?> = @@p7_declarator_groups__row1")
        has_text(t, text, "var row_table : function<() : int[3]?>[2] = fixed_array(@@p7_declarator_groups__row0, @@p7_declarator_groups__row1)")
        has_text(t, text, "var last : int[3]? = addr(p7_declarator_groups__rows[1])")
        // a variable-length dimension inside a group (`int (*(*[n])(int))(int)`) fails closed
        rejects(t, "group_vla", "int f(int n) \{ int (*(*g[n])(int))(int); g[0] = 0; return g[0] == 0; \}\nint main(void) \{ return f(2); \}\n", "`*[n]`: a variable-length array is not lowered")
    }
    t |> run("an unnamed record under a declarator (the decay of an array of its rows, a pointer to a pointer, a parameter of the decayed type) is the one complete record") @(t : T?) {
        var text : string
        check_fixture(t, "p9_unnamed_rows", text)
        let res <- convert("{FIXTURES}/p9_unnamed_rows.c", path_join(work_root, "p9_unnamed_rows_cir"), "linux")
        t |> equal(res.cir_text |> find("\"size\": -1") < 0, true, "an incomplete record in:\n{res.cir_text}")
    }
    t |> run("a block's typedef taking a file-scope typedef's name is that name from its declarator on; a type spelled by the outer name stays the outer one's") @(t : T?) {
        var text : string
        check_fixture(t, "p9_shadowed_typedefs", text)
        has_text(t, text, "var z : int? = addr(v)")
        has_text(t, text, "var w : int ?? = addr(pv)")
        has_text(t, text, "var q : int? = addr(v)")
    }
}

// P7.5's C99 completeness fixtures
def p7_c99_fixtures(t : T?) {
    p7_block_tag_fixtures(t)
    p7_va_record_fixtures(t)
}

// P7.5: a tag defined again in a block hides the outer definition (c-testsuite 00044, 00053)
def p7_block_tag_fixtures(t : T?) {
    t |> run("a struct or union tag defined again in a block is its own record, named by the first free numbered tag; an expression of the hidden type keeps the outer record") @(t : T?) {
        var text : string
        check_fixture(t, "p7_block_tags", text)
        // the program's own `T1` is taken: the hiding `T` is `T2`, the hiding `T1` is `T11`
        has_text(t, text, "struct T2 \{\n    w : double\n    next : T2?\n\}\n")
        has_text(t, text, "struct T11 \{\n    deep : int\n\}\n")
        has_text(t, text, "[c_union]\nstruct V1 \{\n    wide : int64\n")
        // `struct B` nests in `struct A` but is file scope, so a block's `struct B` hides it
        has_text(t, text, "struct B1 \{\n    only : uint8\n\}\n")
        // two functions' `struct S`, neither hiding the other; the function `S1` takes that name
        has_text(t, text, "var s : S2 = S2(d = 0.5lf, b = 4)")
        has_text(t, text, "var inner : T2 = T2(w = 1.5lf, next = null)")
        has_text(t, text, "var head : T2? = addr(list[0])")
        has_text(t, text, "total += outer.x + op.x + int(head.next.w * 2.0lf)")
        has_text(t, text, "total += outer.x + X_OF(outer) + op.x")
        // a `for`'s tag is `T3` inside the statement; after it `struct T` is the file scope's again
        has_text(t, text, "        var a1 : T3 = T3(c = 1u8)\n")
        has_text(t, text, "total += int(a1.c) + typeinfo sizeof(type<T3>)")
        has_text(t, text, "total += int(one.tag) + typeinfo sizeof(type<T>) + typeinfo sizeof(type<V>) + v.i")
        has_text(t, text, "total += typeinfo sizeof(type<T2>) + typeinfo sizeof(type<T>) + int(w.wide) + int(b.only)")
        // `struct U`, first reached inside the block, names the file-scope `struct T`
        has_text(t, text, "struct U \{\n    t : T?\n")
        // a block's `struct W *` ahead of W's one definition is that definition
        has_text(t, text, "    var b : W? = null\n")
        rejects(t, "tag_outside_blocks", "static int f(void) \{ struct S \{ int a; \} s = \{1\}; return s.a; \}\nstatic int g(void) \{ struct S \{ int b; \} s = \{2\}; return s.b; \}\nstruct S *h(void) \{ return 0; \}\nint main(void) \{ return f() + g() - 3 + (h() != 0); \}\n", "`struct S` names no definition in scope here, while blocks define it more than once")
        rejects(t, "tag_block_forward", "struct T \{ int x; \};\nint main(void) \{\n    struct T o = \{1\};\n    \{\n        struct T;\n        struct T *q = 0;\n        return o.x - 1 + (q != 0);\n    \}\n\}\n", "`struct T` declared in a block hides its definitions elsewhere in this file with a new incomplete type")
        rejects(t, "tag_parameter_list", "struct T \{ int x; \};\nstatic int f(struct T \{ int y; \} *p) \{ return p ? p->y : 0; \}\nint main(void) \{ struct T o = \{0\}; return o.x + f(0); \}\n", "`struct T` defined in a parameter list, while the file defines it elsewhere too")
    }
}

// P7.5: a record through `...` and `va_arg` of a record (c-testsuite 00140, 00204)
def p7_va_record_fixtures(t : T?) {
    t |> run("a record passes through `...` as the tuple's copy and `va_arg` of a record reads it back through `va_r`; `f().a` reads a member of the record a call returns") @(t : T?) {
        var text : string
        check_fixture(t, "p7_va_records", text)
        check_compiled_tiers(t, "p7_va_records")
        has_text(t, text, "var s : s3 = *reinterpret<s3?>(va_r(ap, typeinfo sizeof(type<s3>)))")
        has_text(t, text, "var w : word = *reinterpret<word?>(va_r(ap, typeinfo sizeof(type<word>)))")
        has_text(t, text, "total = p7_va_records__sum`va(cstr(\"sps\"), (abc, q, xyz))")
        has_text(t, text, "total += invoke(fp, cstr(\"s\"), to_cvalist((abc,)))")
        has_text(t, text, "total += p7_va_records__skip`va(q, 1, (q, abc, w))")
        has_text(t, text, "double(p7_va_records__get_pt().a), p7_va_records__get_pt().c, total)")
    }
}

def p4_function_fixtures(t : T?) {
    t |> run("function pointers: qsort and bsearch through c_sort, a type's `var` positions, casts as reinterpret, a union of function pointers as one storage") @(t : T?) {
        var text : string
        check_fixture(t, "p4_fnptr", text)
        has_text(t, text, "require c_runtime/c_sort\n")
        // every data pointer position of a function type is `var`, c_sort's comparator's too
        has_text(t, text, "def private p4_fnptr__cmp_int(var a : void?; var b : void?) : int")
        has_text(t, text, "def private p4_fnptr__cmp_desc(var a : void?; var b : void?) : int")
        has_text(t, text, "c_qsort(reinterpret<void?>(addr(arr[0])), uint64(n), uint64(typeinfo sizeof(type<int>)), @@p4_fnptr__cmp_int)")
        has_text(t, text, "reinterpret<int?>(c_bsearch(reinterpret<void?>(addr(key)), reinterpret<void?>(addr(arr[0])), uint64(n), uint64(typeinfo sizeof(type<int>)),\n            @@p4_fnptr__cmp_int))")
        has_text(t, text, "def private p4_fnptr__apply_to(f : function<(var a0 : Counter?) : void>; var c : Counter?) \{")
        has_text(t, text, "def private p4_fnptr__twice(v : int) : int")
        has_text(t, text, "invoke(pc.step, pc)")
        // a reading chain passes `var` pointers on; a record parameter is copied on entry
        has_text(t, text, "def private p4_fnptr__leaf(var p : int?) : int")
        has_text(t, text, "def private p4_fnptr__mid(var p : int?; var q : int?; c : int) : int \{\n    return p4_fnptr__leaf(c != 0 ? p : q)\n")
        has_text(t, text, "def private p4_fnptr__field(var s_in : Holder) : int \{\n    var s = s_in\n")
        // a stepped pointer parameter is written in place, whatever names the body spells
        has_text(t, text, "def private p4_fnptr__put(var p : int?; p_in : int) \{\n    var _t0 = p\n")
        has_text(t, text, "def private p4_fnptr__put_local(var q : int?) : int \{\n    let q_in : int = 4\n")
        has_text(t, text, "var erased : function<() : void> = reinterpret<function<() : void>>(@@p4_fnptr__add3)")
        has_text(t, text, "[c_union]\nstruct handler_t \{\n    h1 : function<(var a0 : void?) : void>\n    h0 : function<() : void>\n    h2 : function<(var a0 : void?; var a1 : void?) : void>\n\}")
        has_text(t, text, "[c_union]\nstruct Slots \{\n    fns : function<(var a0 : Counter?) : void>[2]\n")
        has_text(t, text, "static_assert(typeinfo offsetof < run > (type<task>) == 8")
        has_text(t, text, "p4_fnptr__steps[0].action.h1 = unsafe(reinterpret<function<(var a0 : void?) : void>>(@@p4_fnptr__gun_fire))")
        has_text(t, text, "invoke(p4_fnptr__steps[s].action.h2, reinterpret<void?>(addr(gn)), reinterpret<void?>(addr(fr)))")
        has_text(t, text, "un.task.run.h0 = reinterpret<function<() : void>>(uint64(-1))")
        // a zero function pointer is `default<...>`, in an array's fill and a fall-off return
        has_text(t, text, "var zeros : function<(a0 : int) : int>[3] = fixed_array(default<function<(a0 : int) : int>>, default<function<(a0 : int) : int>>,\n            default<function<(a0 : int) : int>>)")
        has_text(t, text, "var sparse : function<(a0 : int) : int>[3] = fixed_array(default<function<(a0 : int) : int>>, default<function<(a0 : int) : int>>, @@p4_fnptr__inc)")
        has_text(t, text, "var pair2 : function<(a0 : int) : int>[2] = fixed_array(@@p4_fnptr__inc, default<function<(a0 : int) : int>>)")
        has_text(t, text, "    return default<function<(a0 : int) : int>>\n")
        // an invoke of an invoke goes through a temporary (the JIT crash)
        has_text(t, text, "let _t0 = invoke(getter, 1)")
        has_text(t, text, "invoke(_t0, 5)")
        has_text(t, text, "if (un.task.run.h0 != null)")
        // a function pointer parameter has no pointee: copied it stays `let`, reassigned it is
        // `var` in place
        has_text(t, text, "def private p4_fnptr__call_copy(g : function<(a0 : int) : int>; v : int) : int")
        has_text(t, text, "def private p4_fnptr__call_default(var f : function<(a0 : int) : int>; v : int) : int \{\n    if (f == null) \{\n")
    }
    t |> run("the library renames: `_longjmp` is `c_longjmp`") @(t : T?) {
        let text = converts(t, "underscore_longjmp", "#include <setjmp.h>\nstatic jmp_buf env;\nint main(void) \{ if (setjmp(env) == 0) \{ _longjmp(env, 1); \} return 0; \}\n")
        has_text(t, text, "c_longjmp(addr(")
    }
    t |> run("function pointers: what the lowering refuses, each with its reason") @(t : T?) {
        // a libc function c_runtime does not map has no value (a mapped one's is its wrapper, P7.5);
        // the own headers declare no such function, so the program does
        rejects(t, "external_function_value", "#include <stddef.h>\nsize_t strxfrm(char *, const char *, size_t);\nint main(void) \{ size_t (*c)(char *, const char *, size_t) = strxfrm; return c(0, \"a\", 0) != 1; \}\n", "the value of external function `strxfrm` (a pointer to a function this file does not define) is not lowered yet")
        rejects(t, "external_function_address", "#include <stddef.h>\nsize_t strxfrm(char *, const char *, size_t);\nint main(void) \{ size_t (*c)(char *, const char *, size_t) = &strxfrm; return c(0, \"a\", 0) != 1; \}\n", "the value of external function `strxfrm`")
    }
    t |> run("the dumper's libclang pass: an error libclang meets fails the dump with its text") @(t : T?) {
        rejects(t, "libclang_error", "#include \"c2das_no_such_header.h\"\nint main(void) \{ return 0; \}\n", "libclang: ")
    }
    t |> run("a wide string literal fails closed") @(t : T?) {
        rejects(t, "wide_literal", "int main(void) \{ const int *w = (const int *) L\"ab\"; return w[1] == 98 ? 0 : 1; \}\n", "a wide string literal")
    }
    p9_function_pointer_fixtures(t)
}

def p4_pointer_policy_fixtures(t : T?) {
    t |> run("pointer constness: every data pointer and pointer-holding record parameter is `var`, every record parameter copied on entry") @(t : T?) {
        var text : string
        check_fixture(t, "p4_pointer_policy", text)
        // a pointer the function only reads is `var` and passes on to one that writes through it
        has_text(t, text, "def private p4_pointer_policy__chain(var p : int?) \{\n    p4_pointer_policy__deep(p)\n")
        has_text(t, text, "def private p4_pointer_policy__ident(var p : int?) : int? \{\n    return p\n")
        has_text(t, text, "def private p4_pointer_policy__through(var pp : int ??)")
        has_text(t, text, "def private p4_pointer_policy__arrow(var hp : H?)")
        has_text(t, text, "var private p4_pointer_policy__sink : function<(var a0 : int?) : void> = @@p4_pointer_policy__deep")
        // a record holding a pointer is `var`, one holding none `let`, and both are copied
        has_text(t, text, "def private p4_pointer_policy__fld(var s_in : S) : int? \{\n    var s = s_in\n    return s.p\n")
        has_text(t, text, "def private p4_pointer_policy__alias_plain(s_in : P; var q : P?) : int \{\n    var s = s_in\n")
        has_text(t, text, "var private p4_pointer_policy__rec_sink : function<(var a0 : S) : void> = @@p4_pointer_policy__bump_rec")
        // a record holding a pointer in an array field or a nested record is `var`, and the
        // copy's parameter takes a name the body leaves free
        has_text(t, text, "def private p4_pointer_policy__arr_field(var a_in : A) : int")
        has_text(t, text, "def private p4_pointer_policy__nested(var n_in : N) : int")
        has_text(t, text, "def private p4_pointer_policy__renamed(var s_in1 : S; s_in : int) : int \{\n    var s = s_in1\n")
        // a cast between function pointer types that spell one das type is the value itself
        has_text(t, text, "var same : function<(var a0 : int?) : int> = @@p4_pointer_policy__read_const\n")
        has_text(t, text, "var other : function<(var a0 : uint8?) : int> = reinterpret<function<(var a0 : uint8?) : int>>(@@p4_pointer_policy__read_const)")
        // a hoisted temporary holding a pointer is `var`
        has_text(t, text, "var _t0 = p4_pointer_policy__next_pick(addr(a[0]))")
        has_text(t, text, "var _t2 = reinterpret<void?>(addr(_c_astack[_c_aoff]))")
    }
}

def p4_param_writes_fixtures(t : T?) {
    t |> run("parameter writes: in place by default, a local copy under --param-writes copy, the same output both ways") @(t : T?) {
        var text, copied : string
        check_fixture(t, "p4_param_writes", text)
        check_fixture(t, "p4_param_writes", copied, "in-place")
        t |> equal(copied, text)
        check_fixture(t, "p4_param_writes", copied, "copy")
        // in place: the written scalar or pointer parameter is `var`, no copy opens the body; one
        // whose address the body takes is copied in both modes (lookibed/daScript#99)
        has_text(t, text, "def private p4_param_writes__count_down(var n : int) : int \{\n    var steps : int = 0\n")
        has_text(t, text, "def private p4_param_writes__reassigned(var q : int?; k : int) : int \{\n    q = q + k\n")
        has_text(t, text, "def private p4_param_writes__through_address(x_in : int) : int \{\n    var x = x_in\n    p4_param_writes__set_to(addr(x), x * 3)\n")
        has_text(t, text, "def private p4_param_writes__shadowed(v_in : int; v_in1 : int) : int \{\n    var v = v_in1\n")
        t |> equal(count(text, "_in1"), 2)
        // copy: the parameter keeps its own mode under a free name, a scalar `let`, a pointer
        // `var` (F3), and the body opens with its `var` copy
        has_text(t, copied, "def private p4_param_writes__count_down(n_in : int) : int \{\n    var n = n_in\n    var steps : int = 0\n")
        has_text(t, copied, "def private p4_param_writes__sum_walk(var p_in : int?; n : int) : int \{\n    var p = p_in\n")
        has_text(t, copied, "def private p4_param_writes__reassigned(var q_in : int?; k : int) : int \{\n    var q = q_in\n    q = q + k\n")
        has_text(t, copied, "def private p4_param_writes__through_address(x_in : int) : int \{\n    var x = x_in\n    p4_param_writes__set_to(addr(x), x * 3)\n")
        has_text(t, copied, "def private p4_param_writes__apply(fn : function<(a0 : int) : int>; v_in : int) : int \{\n    var v = v_in\n")
        has_text(t, copied, "def private p4_param_writes__shadowed(v_in : int; v_in1 : int) : int \{\n    var v = v_in1\n")
        // a parameter only read and the record copy are the same in both modes
        has_text(t, copied, "def private p4_param_writes__read_at(var q : int?) : int \{\n    return *q\n")
        has_text(t, text, "def private p4_param_writes__record_param(var h_in : holder) : int \{\n    var h = h_in\n")
        has_text(t, copied, "def private p4_param_writes__record_param(var h_in : holder) : int \{\n    var h = h_in\n")
        has_text(t, copied, "def private p4_param_writes__aliased(var a_in : holder; var b : holder?) : int \{\n    var a = a_in\n")
        // a `va_list` parameter is the caller's cursor, in place in both modes
        var va_text : string
        check_fixture(t, "p4_varargs", va_text, "copy")
        has_text(t, va_text, "def private p4_varargs__take_two(var ap : CVaCursor) : int")
    }
    t |> run("parameter writes: the sidecar's `param_writes`, refused when it is not a mode, and the converter's option over it") @(t : T?) {
        let source = "static int dec(int n) \{ n--; return n; \}\nint main(void) \{ return dec(1); \}\n"
        rejects(t, "param_writes_bad", source, "`param_writes` is \"in-place\" or \"copy\", not \"local\"", "\{\"param_writes\": \"local\"\}\n")
        rejects(t, "param_writes_number", source, "`param_writes` is \"in-place\" or \"copy\", not 1", "\{\"param_writes\": 1\}\n")
        rejects(t, "param_writes_option", source, "--param-writes is in-place or copy, not `local`", "", "local")
        // a sidecar holding no `marshal` key is taken
        let by_sidecar = converts(t, "param_writes_copy", source, "\{\"param_writes\": \"copy\"\}\n")
        has_text(t, by_sidecar, "def private param_writes_copy__dec(n_in : int) : int \{\n    var n = n_in\n")
        let in_place = converts(t, "param_writes_in_place", source, "\{\"param_writes\": \"in-place\"\}\n")
        has_text(t, in_place, "def private param_writes_in_place__dec(var n : int) : int \{\n")
        // the option wins over the sidecar, both ways
        let over_copy = converts(t, "param_writes_over_copy", source, "\{\"param_writes\": \"copy\"\}\n", "in-place")
        has_text(t, over_copy, "def private param_writes_over_copy__dec(var n : int) : int \{\n")
        let over_in_place = converts(t, "param_writes_over_in_place", source, "\{\"param_writes\": \"in-place\"\}\n", "copy")
        has_text(t, over_in_place, "def private param_writes_over_in_place__dec(n_in : int) : int \{\n    var n = n_in\n")
    }
}

def p4_varargs_fixtures(t : T?) {
    t |> run("varargs: [variadic] definitions, the va_list cursor, va_copy, forwarding to the printf family, sscanf") @(t : T?) {
        var text : string
        check_fixture(t, "p4_varargs", text)
        has_text(t, text, "require c_runtime/variadic\n")
        has_text(t, text, "require c_runtime/scanf\n")
        has_text(t, text, "[variadic]\ndef sum(var n : int; va : va_args) : double \{")
        has_text(t, text, "[c_function, variadic]\ndef private p4_varargs__mix(var kinds : uint8?; va : va_args) : double \{\n    var ap : CVaCursor\n")
        has_text(t, text, "    ap = va_begin(va)\n")
        has_text(t, text, "acc += double(int(va_i(ap)))")
        has_text(t, text, "acc += va_d(ap)")
        has_text(t, text, "acc += double(uint(va_i(ap)))")
        has_text(t, text, "var s : uint8? = reinterpret<uint8?>(va_p(ap))")
        has_text(t, text, "let c : color = enum_from_int(type<color>, int(va_i(ap)))")
        // va_copy is the cursor's assignment, va_end no statement
        has_text(t, text, "    b = a\n")
        has_text(t, text, "def private p4_varargs__take_two(var ap : CVaCursor) : int")
        has_text(t, text, "c_vprintf(fmt, va_rest(ap))")
        has_text(t, text, "n = c_vsnprintf(buf, size, fmt, va_rest(ap))")
        has_text(t, text, "n = c_vsprintf(buf, fmt, va_rest(ap))")
        // every data pointer parameter is `var` (F3)
        has_text(t, text, "def private p4_varargs__bounded(var buf : uint8?; size : uint64; var fmt : uint8?; va : va_args) : int")
        has_text(t, text, "let _t0 = int(va_i(ap))")
        has_text(t, text, "ok = int_of(int(va_i(ap)) == 7 || int(va_i(ap)) == 8)")
        // `sizeof(va_list)` is clang's size: the cursor is never laid out
        has_text(t, text, "printf(cstr(\"sizeof %d\\n\"), 24)")
        has_text(t, text, "sscanf(cstr(\"  12,-7 2.5e1 hello\")")
        // `va_end` is no statement: the text starts a cursor exactly where C calls `va_start`
        let c_source = fread("{FIXTURES}/p4_varargs.c")
        t |> equal(count(text, "= va_begin("), count(c_source, "va_start("), text)
        // a `va_list` parameter reassigned and passed on stays the caller's `var` cursor
        has_text(t, text, "def private p4_varargs__relay(var ap : CVaCursor) : int \{\n    var mine : CVaCursor\n    mine = ap\n    ap = mine\n")
        // a pop is an effect: an initializer holding a union evaluates its items first
        has_text(t, text, "    let _t0 = int(va_i(ap))\n    let _t1 = int(va_i(ap))\n    var t : tagged = tagged(tag = _t0)\n    t.u.i = _t1\n")
        has_text(t, text, "def private p4_varargs__put_number(var buf : uint8?; v : int)")
        has_text(t, text, "n = c_vsscanf(src, fmt, va_rest(ap))")
        // a call of the module's own variadic is the macro's expansion, the library's keeps C's
        has_text(t, text, "return p4_varargs__late`va(2, (first, n))")
        has_text(t, text, "return p4_varargs__shared_third`va(1, (n,))")
        has_text(t, text, "sum`va(0, VaNone())")
        // the spelled call resolves at inference: above its definition and inside it
        has_text(t, text, "return n > 0 ? n + p4_varargs__countdown`va(n - 1, VaNone()) : 0")
        has_text(t, text, "p4_varargs__ping`va(n - 1, VaNone())")
        has_text(t, text, "printf(cstr(\"pairs %d\\n\"), p4_varargs__pairs`va(1, (4, 2, 9)))")
        // a `va_list` position is `var` in a function type as in the function
        has_text(t, text, "var t : function<(var a0 : CVaCursor) : int> = @@p4_varargs__take_two")
        has_text(t, text, "first = invoke(t, ap)")
        has_text(t, text, "[init]\ndef private c2das_dialect \{\n    c_long_bits = 64\n")
        // the module's first `[init]`
        t |> equal(text |> find("def private c2das_dialect") < text |> find("[init]\ndef private c2das_layout_check"), true, text)
        let msvc <- convert("{FIXTURES}/p4_varargs.c", path_join(work_root, "p4_varargs_msvc"), "msvc")
        t |> equal(msvc.ok, true, msvc.error)
        has_text(t, msvc.das_text, "def private p4_varargs__take_two(var ap : CVaCursor) : int")
        has_text(t, msvc.das_text, "    b = a\n")
        has_text(t, msvc.das_text, "    c_long_bits = 32\n")
        has_text(t, msvc.das_text, "printf(cstr(\"sizeof %d\\n\"), 8)")
    }
    t |> run("varargs: the converted module runs from a cold module cache under the interpreter and the JIT") @(t : T?) {
        let res <- convert("{FIXTURES}/p4_varargs.c", path_join(work_root, "p4_varargs_cold"), "linux")
        t |> equal(res.ok, true, res.error)
        for (tier_flags in [["-module-cache"], ["-jit", "-module-cache"]]) {
            let cache = path_join(work_root, "p4_varargs_cold.dascache")
            remove(cache)
            var inscope args <- [get_das_root() + "/bin/daslang", "-load_module", "dasCRuntime", "-load_module", "c_runtime"]
            args |> push_from(tier_flags, [cache, res.das_path])
            var out : string
            let rc = run_and_capture(args, out, 600.0)
            t |> equal(rc, 0, out)
            t |> equal(out |> find("outer 42") >= 0, true, out)
            remove(cache)
        }
    }
    p4_varargs_shapes(t)
}

def p4_varargs_shapes(t : T?) {
    t |> run("varargs: the undefined reads of a promoted type pop the promoted class and narrow") @(t : T?) {
        let text = converts(t, "va_narrow", "#include <stdarg.h>\nstatic int f(int n, ...) \{ va_list ap; va_start(ap, n); char c = va_arg(ap, char); short s = va_arg(ap, short); float x = va_arg(ap, float); _Bool b = va_arg(ap, _Bool); va_end(ap); return c + s + (int) x + b; \}\nint main(void) \{ return f(0, 1, 2, 3.0, 1) - 7; \}\n")
        has_text(t, text, "let c : uint8 = uint8(va_i(ap))")
        has_text(t, text, "let s : int16 = int16(va_i(ap))")
        has_text(t, text, "let x : float = float(va_d(ap))")
        has_text(t, text, "let b : bool = va_i(ap) != 0l")
        // a function pointer pops as a pointer; a body that takes `va` binds the list as `va1`
        let named = converts(t, "va_fn_and_name", "#include <stdarg.h>\nstatic int twice(int v) \{ return 2 * v; \}\nstatic int f(int n, ...) \{ va_list va; va_start(va, n); int (*g)(int) = va_arg(va, int (*)(int)); va_end(va); return g(n); \}\nint main(void) \{ return f(3, twice) - 6; \}\n")
        has_text(t, named, "def private va_fn_and_name__f(n : int; va1 : va_args) : int")
        has_text(t, named, "va = va_begin(va1)")
        has_text(t, named, "var g : function<(a0 : int) : int> = reinterpret<function<(a0 : int) : int>>(va_p(va))")
    }
    t |> run("varargs: a name that is no `va_list` converts as before, under both dialects") @(t : T?) {
        let shapes <- [
            ("user_va_list_typedef", "typedef int va_list;\nint main(void) \{ va_list v = 3; return v - 3; \}\n", "let v : int = 3"),
            ("user_va_list_tag", "#include <stdarg.h>\nstruct va_list \{ int a, b; \};\nint main(void) \{ struct va_list s = \{ 1, 2 \}; return s.a + s.b - 3; \}\n", "struct va_list \{"),
            ("local_typedef_char", "#include <stdarg.h>\nstatic int f(int n, ...) \{ typedef va_list L; L ap; va_start(ap, n); int v = va_arg(ap, int); va_end(ap); return v; \}\nstatic int g(void) \{ typedef char *L; L x = 0; return x == 0; \}\nint main(void) \{ return f(1, 4) + g() - 5; \}\n", "var x : uint8? = null"),
            ("local_typedef_shadow", "#include <stdarg.h>\nstatic int f(int n, ...) \{ typedef va_list L; L ap; va_start(ap, n); int v = va_arg(ap, int); va_end(ap); return v; \}\nstatic int g(void) \{ typedef int L; L x = 3; return x; \}\nint main(void) \{ return f(1, 4) + g() - 7; \}\n", "let x : int = 3")
        ]
        let dir = path_join(work_root, "converted")
        mkdir(dir)
        for (shape in shapes) {
            let c_path = path_join(dir, "{shape._0}.c")
            fwrite(c_path, shape._1)
            for (target in ["linux", "msvc"]) {
                let res <- convert(c_path, path_join(dir, "{shape._0}_{target}"), target)
                t |> equal(res.ok, true, "{shape._0} {target}: {res.error}")
                has_text(t, res.das_text, shape._2)
            }
        }
    }
    t |> run("varargs under msvc: a `va_list` is known by its name, a typedef of it included, where the type is a `char *`") @(t : T?) {
        let dir = path_join(work_root, "converted")
        mkdir(dir)
        let c_path = path_join(dir, "va_msvc_typedef.c")
        fwrite(c_path, "#include <stdarg.h>\ntypedef va_list my_list;\nstatic int f(int n, ...) \{ my_list ap; va_start(ap, n); int v = va_arg(ap, int); va_end(ap); return v + n; \}\nint main(void) \{ return f(1, 2) - 3; \}\n")
        let res <- convert(c_path, path_join(dir, "va_msvc_typedef"), "msvc")
        t |> equal(res.ok, true, res.error)
        has_text(t, res.das_text, "var ap : CVaCursor")
        let field_path = path_join(dir, "va_msvc_field.c")
        fwrite(field_path, "#include <stdarg.h>\nstruct S \{ va_list ap; int n; \};\nint main(void) \{ struct S s; s.n = 0; return s.n; \}\n")
        let field <- convert(field_path, path_join(dir, "va_msvc_field"), "msvc")
        t |> equal(field.error |> find("a `va_list` field (`S.ap`) is not lowered yet") >= 0, true, field.error)
        // msvc's `va_list` is a `char *`, so C reads one through `...`
        let nested_path = path_join(dir, "va_msvc_nested.c")
        fwrite(nested_path, "#include <stdarg.h>\nstatic int f(int n, ...) \{ va_list ap; va_start(ap, n); va_list inner = va_arg(ap, va_list); (void) inner; va_end(ap); return n; \}\nint main(void) \{ return f(0); \}\n")
        let nested <- convert(nested_path, path_join(dir, "va_msvc_nested"), "msvc")
        t |> equal(nested.error |> find("va_arg of a `va_list` is not lowered yet") >= 0, true, nested.error)
    }
    p4_varargs_rejects(t)
}

def p4_varargs_rejects(t : T?) {
    t |> run("varargs: what the lowering refuses, each with its reason") @(t : T?) {
        // a marshal-only record is bytes at clang's offsets, which no tuple field carries
        let disk = "#include <stdarg.h>\n#pragma pack(1)\ntypedef struct \{ short w; int o; \} disk_t;\n#pragma pack()\n"
        let marshal = "\{ \"marshal\": [\"disk_t\"] \}\n"
        rejects(t, "va_arg_marshal", disk + "static int f(int n, ...) \{ va_list ap; va_start(ap, n); disk_t d = va_arg(ap, disk_t); va_end(ap); return d.w; \}\nint main(void) \{ return f(0); \}\n", "va_arg of a marshal-only record is not lowered yet", marshal)
        rejects(t, "va_marshal_argument", disk + "static int f(int n, ...) \{ return n; \}\nint main(void) \{ disk_t d; d.w = 0; return f(0, d); \}\n", "a marshal-only record passed through `...` (argument 1 of `f`) is not lowered yet", marshal)
        rejects(t, "va_list_field", "#include <stdarg.h>\nstruct S \{ va_list ap; int n; \};\nint main(void) \{ struct S s; s.n = 0; return s.n; \}\n", "a `va_list` field (`S.ap`) is not lowered yet")
        rejects(t, "va_list_global", "#include <stdarg.h>\nva_list g;\nint main(void) \{ return 0; \}\n", "a `va_list` global (`g`) is not lowered yet")
        rejects(t, "va_list_array", "#include <stdarg.h>\nint main(void) \{ va_list two[2]; (void) two; return 0; \}\n", "a pointer to a `va_list` or an array of them is not lowered yet")
        rejects(t, "va_list_pointer", "#include <stdarg.h>\nstatic int f(int n, ...) \{ va_list ap; va_list *p = &ap; va_start(*p, n); int v = va_arg(*p, int); va_end(ap); return v; \}\nint main(void) \{ return f(1, 0); \}\n", "a pointer to a `va_list` or an array of them is not lowered yet")
        rejects(t, "va_arg_array", "#include <stdarg.h>\nstatic int f(int n, ...) \{ va_list ap; va_start(ap, n); int x = va_arg(ap, int[2])[0]; va_end(ap); return x; \}\nint main(void) \{ return f(0); \}\n", "va_arg of type kind `array` is not lowered yet")
        rejects(t, "va_list_through_dots", "#include <stdarg.h>\nstatic int g(int n, ...) \{ return n; \}\nstatic int f(int n, ...) \{ va_list ap; va_start(ap, n); int r = g(1, ap); va_end(ap); return r; \}\nint main(void) \{ return f(1, 2) - 1; \}\n", "a `va_list` passed through `...` (argument 1 of `g`) is not lowered yet")
        rejects(t, "va_end_value", "#include <stdarg.h>\nstatic void f(int n, ...) \{ va_list ap; va_start(ap, n); return va_end(ap); \}\nint main(void) \{ f(0); return 0; \}\n", "`va_end` used as a value is not lowered yet")
        rejects(t, "va_tuple_param", "#include <stdarg.h>\nstatic int f(int _va_tuple, ...) \{ return _va_tuple; \}\nint main(void) \{ return f(0); \}\n", "a C name `_va_tuple` in variadic function `f`")
        rejects(t, "va_tuple_local", "#include <stdarg.h>\nstatic int f(int n, ...) \{ int _va_tuple = n; return _va_tuple; \}\nint main(void) \{ return f(0); \}\n", "a C name `_va_tuple` in variadic function `f`")
        // spec: frontend/include/ARCHITECTURE.md:11 - POSIX `execl` is no C99 function and nothing binds it
        rejects(t, "execl_call", "int execl(const char *, const char *, ...);\nint main(void) \{ return execl(\"/bin/true\", \"true\", (char *)0); \}\n", "external function `execl` has no c_runtime mapping")
        rejects(t, "fwscanf_stream", "typedef struct F F;\nextern F *stdin;\nint fwscanf(F *, const int *, ...);\nint main(void) \{ int x = 0; fwscanf(stdin, 0, &x); return x; \}\n", "external function `fwscanf` has no c_runtime mapping")
    }
}

// the shapes the csmith differential found (docs/implementation_order.md P4.5)
def p4_csmith_fixtures(t : T?) {
    t |> run("csmith shapes: a shift's count takes the type of its left side") @(t : T?) {
        var text : string
        check_fixture(t, "p4_csmith_shifts", text)
        // das shifts a value only by a count of its own type (F40)
        has_text(t, text, "(int(left) > (127 >> int(right)))) ? int(left) : (int(left) << int(right))")
        has_text(t, text, "return (v << int64(n)) >> int64(n / 2)")
        has_text(t, text, "return v >> uint64(int(n))")
        has_text(t, text, "    a <<= int(b)\n    u >>= uint(int(1u8))\n    b <<= int64(u)\n    b >>= 1l\n")
        has_text(t, text, "b << 2l")
    }
    t |> run("csmith shapes: pointers returned, copied out, compared across constness, null arrays") @(t : T?) {
        var text : string
        check_fixture(t, "p4_csmith_pointers", text)
        // a returned or copied-out pointer parameter is `var` (F3), through `*pp` and `?:` arms
        has_text(t, text, "def private p4_csmith_pointers__pass_back(var p : int?) : int?")
        has_text(t, text, "def private p4_csmith_pointers__pick(k : int; var p : int?; var q : int?) : int?")
        has_text(t, text, "def private p4_csmith_pointers__keep(var pp : int ??; var out : int ??)")
        has_text(t, text, "def private p4_csmith_pointers__write_either(var b : uint8?; var e : uint8?; k : int) : int")
        has_text(t, text, "def private p4_csmith_pointers__via_alias(var p_in : int?) : int \{\n    var p = p_in\n")
        has_text(t, text, "def private p4_csmith_pointers__chained(var p : int?) : int")
        // pointers compare with das's own `==`, a null constant as `null` on either side (F44)
        has_text(t, text, "return int_of(p == reinterpret<int?>(q))")
        has_text(t, text, "return int_of(reinterpret<int?>(p) == null)")
        has_text(t, text, "int_of(local[0] == null)")
        // an array of pointers names its element type (F41)
        has_text(t, text, "var private p4_csmith_pointers__table : int? [3] = fixed_array<int?>(null, null, null)")
        has_text(t, text, "= fixed_array(fixed_array<int?>(null, null), fixed_array<int?>(unsafe(addr(p4_csmith_pointers__g)), null))")
        // a row the initializer leaves out is a typed zero literal
        has_text(t, text, "var private p4_csmith_pointers__partial : int? [2][2] = fixed_array(fixed_array<int?>(unsafe(addr(p4_csmith_pointers__g)), null), fixed_array<int?>(null, null))")
        has_text(t, text, "var local : int? [2] = fixed_array<int?>(null, null)")
    }
    t |> run("csmith shapes: a local hiding another takes a free name, discards are fresh, small subscripts widen") @(t : T?) {
        var text : string
        check_fixture(t, "p4_csmith_scopes", text)
        // das refuses a local that shadows another (F42), `_` included
        has_text(t, text, "let i1 : int = 5")
        has_text(t, text, "let i2 : int = 7")
        has_text(t, text, "let _t0 = p4_csmith_scopes__g[0]")
        has_text(t, text, "let p1 : int = 3")
        has_text(t, text, "let v1 : int = 100")
        has_text(t, text, "for (i3 in range(1, 3)) \{")
        // das indexes by `int`, `int64`, `uint` or `uint64` alone (F43)
        has_text(t, text, "p4_csmith_scopes__g[int(k)] + p4_csmith_scopes__g[int(m)] + p4_csmith_scopes__g[int(n)]")
        has_text(t, text, "def private p4_csmith_scopes__at(var p : int?; c : uint8) : int \{\n    return p[int(c)]")
    }
}

// the csmith shapes of the fix round: bindings, pointer walks and the refusals
def p4_csmith_more_fixtures(t : T?) {
    t |> run("csmith shapes: a reference binds to the declaration clang resolved, never to its spelling") @(t : T?) {
        var text : string
        check_fixture(t, "p4_csmith_bindings", text)
        // a local hiding a static keeps its own binding (F47)
        has_text(t, text, "let g1 : int = 5\n            n += g1\n        \}\n    \}\n    return n + p4_csmith_bindings__g")
        // two static locals of one name hoist under two names; a later block's local is its own
        has_text(t, text, "var private static_then_local_s : int = 5\nvar private static_then_local_s1 : int = 9")
        has_text(t, text, "let s : int = 1")
        // a block-scope extern declares nothing and binds to the global
        has_text(t, text, "def private p4_csmith_bindings__block_extern : int \{\n    return x\n\}\n")
        // a temporary skips a name the function spells
        has_text(t, text, "let _t0 : int = 7")
        has_text(t, text, "let _t1 = a[0]")
    }
    t |> run("csmith shapes: every pointer parameter is `var`, a stepped scalar or pointer written in place") @(t : T?) {
        var text : string
        check_fixture(t, "p4_csmith_walks", text)
        has_text(t, text, "def private p4_csmith_walks__say(var s : uint8?) : int")
        has_text(t, text, "def private p4_csmith_walks__say2(var s : uint8?) : int")
        has_text(t, text, "def private p4_csmith_walks__show(var p : int?; var n : int)")
        has_text(t, text, "def private p4_csmith_walks__comma(var k : int; var p : int?) : int?")
        // a `_Bool` shift computes in `int`
        has_text(t, text, "b = (int(int_of(b)) << n) != 0")
    }
    t |> run("an array declared without a length takes the length of its later definition") @(t : T?) {
        var text : string
        check_fixture(t, "p6_extern_array", text)
        // a function and a file-scope initializer before the definition index and decay its storage
        has_text(t, text, "    return addr(_c_table[0]) + end_index(k, 4)\n")
        has_text(t, text, "var private p6_extern_array__third : int? = unsafe(addr(_c_table[2]))\n")
        has_text(t, text, "    return grid[1][1] + grid[0][1]\n")
        // the address of the whole array converts to the definition's row pointer
        has_text(t, text, "    var w : int[4]? = reinterpret<int[4]?>(addr(_c_table))\n")
    }
    t |> run("a file-scope empty declaration, `;;` or the `;` after a function's `}`, declares nothing") @(t : T?) {
        var text : string
        check_fixture(t, "p6_empty_decl", text)
        has_text(t, text, "var private p6_empty_decl__n : int = 3\n")
    }
    t |> run("a block-scope `extern` or prototype with no file-scope declaration declares the unit-level entity") @(t : T?) {
        var text : string
        check_fixture(t, "p6_block_extern", text)
        // the first declaration is the unit's, before the function; the later definition completes it
        has_text(t, text, "var counter : int = 40\nvar limit : int = 2\nvar squares : int[4] = fixed_array(0, 1, 4, 9)\n")
        // a local and a parameter named like the function's block-scope `extern` take free names
        has_text(t, text, "def private p6_block_extern__hidden(limit1 : int) : int \{\n    let counter1 : int = 100\n    counter += limit\n")
        has_text(t, text, "    return squares[3] + int(int64(addr(squares[3]) - addr(squares[0])))\n")
        // a prototype hides a local too, and a static after it hoists under the enclosing function
        has_text(t, text, "    let scale1 : int = 2\n    twice_calls++\n    return scale(k) * twice_calls + scale(1)\n\}\n")
        // a name declared outside the program binds by its file-scope name
        has_text(t, text, "fprintf(crt::c_stdout(), ")
        // a hoisted static skips the name a block-scope `extern` gives a global
        has_text(t, text, "var private tally_n1 : int = 5\nvar tally_n : int = 7\n")
    }
    t |> run("csmith shapes: what the lowering refuses, and the addresses it keeps checked") @(t : T?) {
        rejects(t, "extern_never_defined", "extern int arr[];\nint main(void) \{ return arr[0]; \}\n", "`arr` is an array of unknown length (`extern int a[];`) that no unit of the program defines")
        rejects(t, "extern_never_defined_init", "extern int arr[];\nint *p = arr;\nint main(void) \{ return 0; \}\n", "`arr` is an array of unknown length (`extern int a[];`) that no unit of the program defines")
        rejects(t, "extern_never_defined_addr", "extern int arr[];\nint main(void) \{ int (*p)[4] = &arr; return (*p)[0]; \}\n", "`arr` is an array of unknown length (`extern int a[];`) that no unit of the program defines")
        rejects(t, "pointer_to_unknown_length", "int arr[2];\nint main(void) \{ int (*p)[] = &arr; return (*p)[0]; \}\n", "an array of unknown length (`extern int a[];`) is not lowered yet")
        rejects(t, "block_extern_never_defined", "int main(void) \{ extern int arr[]; return arr[0]; \}\n", "`arr` is an array of unknown length (`extern int a[];`) that no unit of the program defines")
        // a literal past `int64` is no constant below the length: it takes the checked form
        let huge = converts(t, "past_int64_index", "static int a[3];\nstatic int *far(void) \{ return &a[18446744073709551615ULL]; \}\nint main(void) \{ return far() == 0; \}\n")
        has_text(t, huge, "addr(past_int64_index__a[0]) + end_index(18446744073709551615ul, 3)")
        // a 19-digit literal within `int64` is a constant past the length: das's range check stands
        let far = converts(t, "int64_index", "static int a[3];\nstatic int *far(void) \{ return &a[1000000000000000000]; \}\nint main(void) \{ return far() == 0; \}\n")
        has_text(t, far, "return addr(int64_index__a[1000000000000000000l])")
        // a string literal's address is through its pointer, never the decayed array
        let literal = converts(t, "literal_address", "static const char *at(int k) \{ return &\"abcdef\"[k]; \}\nint main(void) \{ return at(6) - at(0) - 6; \}\n")
        has_text(t, literal, "return addr(cstr(\"abcdef\")[k])")
    }
}

// a local the lowering moves out of its C block, and an lvalue with an effect evaluated once
def p4_scope_fidelity_fixtures(t : T?) {
    t |> run("scope fidelity: a moved local takes a free name, a case's local is the switch's, a target with an effect is pinned") @(t : T?) {
        var text : string
        check_fixture(t, "p4_scope_fidelity", text)
        // a block a goto enters loses its braces: its local leaves the global and a later
        // block's local their names
        has_text(t, text, "    let g1 : int = 3\n    n += g1\n    label 1:  // in\n    n += 1\n    return n * 100 + g\n")
        has_text(t, text, "    let t1 : int = 2\n    n += t1\n")
        // a local a later case reaches is declared before the lowered switch
        has_text(t, text, "    var v : int\n    c_switch(k) \{\n        case(0) \{\n            v = 1\n            r += v\n        \}\n        case(1) \{\n")
        has_text(t, text, "    var w : int\n    c_switch(k) \{\n        case(0) \{\n            w = 5\n")
        // a later case's block or `for` declaring the name binds its own references: the
        // switch's union stays in its branch, the `int` a later label names is carried
        has_text(t, text, "    var v1 : int\n    c_switch(k) \{\n        case(0) \{\n            var u : un\n            u.i = 5\n            v1 = 1\n")
        has_text(t, text, "                var u1 : un\n                u1.i = 9\n")
        has_text(t, text, "            for (v2 in range(3)) \{\n                r += v2\n")
        has_text(t, text, "            v1 = 7\n            r = v1\n")
        // a step's value reads the index the step used
        has_text(t, text, "    let _t0 = k\n    k++\n    let _t1 = arr[_t0].a\n    arr[_t0].a++\n    let v : int = _t1\n")
        has_text(t, text, "    arr[_t2].a++\n    let w : int = arr[_t2].a\n")
        // a target through a call holds the call's pointer
        has_text(t, text, "    var _t0 = p4_scope_fidelity__next()\n    (*_t0)++\n    var _t1 = p4_scope_fidelity__next()\n    *_t1 += 5\n")
        has_text(t, text, "    var _t5 = p4_scope_fidelity__cell_at()\n    _t5.a += 3\n")
        // an assignment read as a value reads the target the store used
        has_text(t, text, "        *_t0 = *_t1\n        if ((*_t0) == 0) \{\n            break\n")
        has_text(t, text, "    *_t2 = *_t3\n    if ((*_t2) != 0) \{\n")
        has_text(t, text, "    a[_t6] = 9\n    let got : int = a[_t6]\n")
        // a bitfield widened to int, its getter and setter spelled apart, share the pinned index
        has_text(t, text, "    let _t0 = p4_scope_fidelity__pick(1)\n    p[_t0].bf = uint(int(p[_t0].bf) + 5)\n")
        has_text(t, text, "    bytes[_t3] = int8(int(bytes[_t3]) + 7)\n")
        // the right side runs first, as clang runs a scalar store's (its call changes the variable
        // the target names), then the target's operands, a variable's own name pinned too
        has_text(t, text, "    let _t0 = p4_scope_fidelity__gi_to_one()\n    p4_scope_fidelity__gi++\n    let _t1 = p4_scope_fidelity__gi\n    uc[_t1] += _t0\n")
        has_text(t, text, "    let _t2 = p4_scope_fidelity__gp_away()\n    p4_scope_fidelity__gp = addr(q[0]) + 1\n    var _t3 = p4_scope_fidelity__gp\n    *_t3 += _t2\n")
        has_text(t, text, "    let _t4 = p4_scope_fidelity__gi_to_zero()\n    p4_scope_fidelity__gi = 2\n    let _t5 = p4_scope_fidelity__gi\n    uc[_t5] += _t4\n    let v : int = uc[_t5]\n")
        rejects(t, "carried_union_local", "union U \{ int i; float f; \};\nint main(void) \{\n    int r = 0;\n    switch (r) \{\n    case 0:;\n        union U u = \{5\};\n        r = u.i;\n    case 1:\n        u.i = 2;\n        r += u.i;\n    \}\n    return r - 7;\n\}\n", "a declaration under a case label filled by stores (a union or a sparse array) and used under a later label is not lowered yet")
    }
    t |> run("scope fidelity edges: array members and pointer bases with effects, an else-if step, a C name spelled like a temporary, carried declarations of every shape, the names a later label resolves") @(t : T?) {
        var text : string
        check_fixture(t, "p4_scope_edges", text)
        // a C variable named like a temporary is pinned like any other
        has_text(t, text, "    let _t0 = p4_scope_edges__t1_to_zero()\n    _t1 = 2\n    let _t2 = _t1\n    p4_scope_edges__uc[_t2] += _t0\n")
        // a plain `=` statement pins nothing
        has_text(t, text, "    *p4_scope_edges__sink() = 21\n")
        // a carried declaration without an initializer, and one under a nested `if`
        has_text(t, text, "p4_scope_edges__carried_bare(k : int) : int \{\n    var r : int = 0\n    var v : int\n    c_switch(k) \{\n")
        has_text(t, text, "p4_scope_edges__nested_use(k : int) : int \{\n    var r : int = 0\n    var v : int\n    c_switch(k) \{\n")
        // a `for` declaring the name among others binds its own: the union stays in its branch
        has_text(t, text, "p4_scope_edges__for_declares_two(k : int) : int \{\n    var r : int = 0\n    c_switch(k) \{\n        case(0) \{\n            var u : un\n")
        has_text(t, text, "                let a : int = 1\n                var u1 : int = 0\n")
    }
}

// the c-feature-matrix rows the P4 phase-end audit found without a green fixture
// P9.32: packed records whose packing changes only clang's alignment are plain structs, and the
// address of a marshal-only record's scalar field
def p9_packed_record_fixtures(t : T?) {
    t |> run("an alignment-only packed record is a plain struct aligned above clang's 1, read at odd addresses under every tier; a record holding one where das would move it, and a union holding one, are refused") @(t : T?) {
        var text : string
        check_fixture(t, "p9_packed_plain", text)
        check_compiled_tiers(t, "p9_packed_plain")
        has_text(t, text, "struct thing_t \{\n    x, y, angle, _c_type, _c_options : int16\n\}\n")
        has_text(t, text, "typeinfo alignof(type<thing_t>) == 2,")
        has_text(t, text, "\"thing_t: clang lays it out as size 10, align 1, its das alignment is 2\"")
        has_text(t, text, "typeinfo alignof(type<holder_t>) == 2, \"holder_t: clang lays it out as size 12, align 2\"")
        // `_Alignof` at run time is clang's, not das's higher alignment
        has_text(t, text, "printf(cstr(\"%d %d %d %d %d %d\\n\"), int(uint64(1)), int(uint64(2)), int(uint64(2)), int(uint64(1)), int(uint64(1)), int(uint64(1)))")
        let thing = "typedef struct \{ short x, y; \} __attribute__((packed)) thing_t;\n"
        rejects(t, "packed_plain_moved", thing + "struct holder \{ char c; thing_t t; \};\nint main(void) \{ struct holder h; h.c = 0; return h.c; \}\n", "record `holder` holds `t`, which das aligns to 2 by an alignment-only packed record, where das cannot place it as clang does; not lowered yet")
        rejects(t, "packed_plain_size", thing + "struct tail \{ thing_t t; char c; \};\nint main(void) \{ struct tail h; h.c = 0; return h.c; \}\n", "record `tail` holds `t`, which das aligns to 2")
        rejects(t, "packed_plain_union", thing + "union either \{ thing_t t; char c; \};\nint main(void) \{ union either e; e.c = 0; return e.c; \}\n", "union `either` holds member `t`, a record das cannot lay out as clang does")
        rejects(t, "packed_plain_union_holder", thing + "struct pair \{ char c, d; thing_t t; \};\nunion either \{ struct pair p; char c; \};\nint main(void) \{ union either e; e.c = 0; return e.c; \}\n", "record `either` holds `p`, which das aligns to 2")
        rejects(t, "packed_unaligned_field", "struct __attribute__((packed)) odd \{ char c; short s; \};\nint main(void) \{ struct odd o; o.c = 0; return o.c; \}\n", "record `odd` is not laid out naturally: a packed record is marshal-only")
    }
    t |> run("marshal: the address of a scalar field is the record's bytes plus the field's offset, never `addr` of its reader") @(t : T?) {
        var text : string
        check_fixture(t, "p9_marshal_address", text)
        has_text(t, text, "var pack : uint8? = reinterpret<uint8?>(h + 3)")
        has_text(t, text, "var w : uint16? = reinterpret<uint16?>(h + 1)")
    }
}

// P9.32: an inner index the program runs past its row, under the sidecar's `flat_indexed`
def p9_flat_indexed_fixtures(t : T?) {
    t |> run("a `flat_indexed` member's inner index runs unchecked into the next row through the row's decay, under every tier (the AOT host's range check included)") @(t : T?) {
        var text : string
        check_fixture(t, "p9_flat_indexed", text)
        check_compiled_tiers(t, "p9_flat_indexed")
        has_text(t, text, "addr(out.vecs[0][0])[j] = addr(_c_in.vecs[0][0])[j] * 2.0f")
        has_text(t, text, "double(addr(out.vecs[1][0])[3])")
    }
}

def p4_matrix_fixtures(t : T?) {
    t |> run("matrix shapes: an opaque struct pointer, _Alignof, char rows from string literals, _Alignas, ~ and ^, restrict, K&R parameters, inline, long double, volatile, the comma's value, exit from deep") @(t : T?) {
        var text : string
        check_fixture(t, "p4_matrix_shapes", text)
        // a struct the unit never defines is an empty struct, reached through pointers alone
        has_text(t, text, "struct opaque \{\}\n")
        has_text(t, text, "var slots : opaque? [3]\n")
        has_text(t, text, "def private p4_matrix_shapes__wrap(var r : real?) : opaque? \{\n    return reinterpret<opaque?>(r)\n")
        // `_Alignof` is das's alignment where it is clang's, clang's value where das aligns lower (F5)
        has_text(t, text, "int(uint64(typeinfo alignof(type<S>))), int(uint64(typeinfo alignof(type<double>))),\n            int(uint64(typeinfo alignof(type<int[4]>))), int(uint64(4)))")
        // a row of a char array from a string literal is `cstr_array`, a missing row zeros
        has_text(t, text, "var private p4_matrix_shapes__s4_2 : uint8[2][4] = fixed_array(cstr_array(\"1234\", 4), cstr_array(\"5678\", 4))")
        has_text(t, text, "var part : uint8[3][4] = fixed_array(cstr_array(\"ab\", 4), fixed_array(uint8(0), uint8(0), uint8(0), uint8(0)),\n            fixed_array(uint8(0), uint8(0), uint8(0), uint8(0)))")
        has_text(t, text, "var cube : uint8[2][2][3] = fixed_array(fixed_array(cstr_array(\"a\", 3), cstr_array(\"bc\", 3)),\n            fixed_array(cstr_array(\"de\", 3), fixed_array(uint8(0), uint8(0), uint8(0))))")
        has_text(t, text, "var private p4_matrix_shapes__nm : named = named(name = cstr_array(\"abc\", 6), id = 3)")
        // a union's member is stored after the declaration; one evaluated ahead is read back
        has_text(t, text, "    var tx : text4\n    tx.s = cstr_array(\"abc\", 4)\n    let _t0 = cstr_array(\"xy\", 4)\n")
        has_text(t, text, "    h.t.s = _t0\n")
        // `_Alignas` on a field at its own alignment changes nothing das spells
        has_text(t, text, "struct aligned_nat \{\n    x : int\n    c : uint8\n\}")
        has_text(t, text, "~u, ~i, u ^ 240u, i ^ ~i")
        has_text(t, text, "def private p4_matrix_shapes__copy_r(var dst : int?; var src : int?; n : int)")
        // a K&R parameter arrives promoted and converts on entry, `var` where the body writes it
        has_text(t, text, "def private p4_matrix_shapes__knr(a : int; b_in : int; s_in : int; f_in : double; e_in : uint; ok_in : int) : int \{\n    let b = uint8(b_in)\n    var s = int16(s_in)\n    let f = float(f_in)\n    let e = enum_from_int(type<level>, int(e_in))\n    let ok = ok_in != 0\n")
        has_text(t, text, "def private p4_matrix_shapes__sq(v : int) : int \{\n    return v * v\n")
        has_text(t, text, "def private p4_matrix_shapes__half(x : double) : double \{\n    return x / 2.0lf\n")
        has_text(t, text, "struct vol \{\n    ticks, other : int\n\}")
        has_text(t, text, "    c_volatile_store(p4_matrix_shapes__clock_v.ticks, c_volatile_load(p4_matrix_shapes__clock_v.ticks) + 2)\n")
        has_text(t, text, "    a++\n    let x : int = b + a\n")
        has_text(t, text, "        c_exit(3)\n")
    }
    t |> run("matrix shapes: _Alignof of a record das never lays out is clang's value") @(t : T?) {
        let va = converts(t, "alignof_va_list", "#include <stdarg.h>\nint main(void) \{ return (int) _Alignof(va_list) - 8; \}\n")
        has_text(t, va, "return int(uint64(8)) - 8")
        let marshal = converts(t, "alignof_marshal", "struct __attribute__((packed)) P \{ char c; int x; \};\nint main(void) \{ struct P p; p.x = 1; return (int) _Alignof(struct P) - p.x; \}\n", "\{\"marshal\": [\"P\"]\}\n")
        has_text(t, marshal, "return int(uint64(1)) - p.x")
    }
    t |> run("matrix shapes: _Alignof of a typedef an `aligned` attribute sets is the attribute's value") @(t : T?) {
        let source = "typedef int aint __attribute__((aligned(16)));\nstruct S \{ int a; \};\ntypedef struct S as __attribute__((aligned(32)));\ntypedef int arr[3] __attribute__((aligned(8)));\ntypedef int *ap __attribute__((aligned(16)));\ntypedef aint aint2;\ntypedef long low __attribute__((aligned(2)));\nint main(void) \{ return (int) (_Alignof(aint) + _Alignof(as) + _Alignof(arr) + _Alignof(ap) + _Alignof(aint2) + _Alignof(low) + _Alignof(aint *)) - 98; \}\n"
        let text = converts(t, "alignof_aligned_typedef", source)
        has_text(t, text, "uint64(16) + uint64(32) + uint64(8) + uint64(16) + uint64(16) + uint64(2) + uint64(typeinfo alignof(type<int?>))")
        var out : string
        let rc = run_tier(converted_path("alignof_aligned_typedef"), "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
    }
    t |> run("matrix shapes: `long double` is `double` throughout, its size and alignment too (F54)") @(t : T?) {
        let text = converts(t, "long_double_layout", "int main(void) \{ return (int) (sizeof(long double) + _Alignof(long double)) - 16; \}\n")
        has_text(t, text, "typeinfo sizeof(type<double>)")
        has_text(t, text, "typeinfo alignof(type<double>)")
        var out : string
        let rc = run_tier(converted_path("long_double_layout"), "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
    }
    t |> run("matrix shapes: a literal longer than its row keeps the row's bytes, as clang initializes the array") @(t : T?) {
        let long_row = converts(t, "literal_past_row", "static const char a[2][3] = \{ \"1234\", \"xyz\" \};\nint main(void) \{ return a[0][2] - '3'; \}\n")
        has_text(t, long_row, "fixed_array(cstr_array(\"123\", 3), cstr_array(\"xyz\", 3))")
    }
    t |> run("matrix shapes: what the lowering refuses, each naming the construct") @(t : T?) {
        rejects(t, "alignas_over", "struct over \{ char c; _Alignas(8) char d; \};\nint main(void) \{ struct over o = \{ 1, 2 \}; return o.d - 2; \}\n", "record `over` is not laid out naturally: a packed record is marshal-only")
        let aligned_rows = "typedef struct \{ char c[16]; \} B __attribute__((aligned(16)));\n"
        rejects(t, "alignof_aligned_rows", aligned_rows + "int main(void) \{ return (int) _Alignof(B[2]) - 16; \}\n", "`_Alignof(B[2])`: an `aligned` typedef whose alignment the dump does not give (an array's element, or one with no value) is not lowered yet; an aligned type is marshal-only")
        has_text(t, converts(t, "alignof_aligned_rows_typedef", aligned_rows + "typedef B B2[2];\nint main(void) \{ return (int) _Alignof(B2) - 16; \}\n"), "return int(uint64(16)) - 16") // clang 22.1.8: 16, native exit 0
        // `cstr_array` gives `uint8` bytes: a `signed char` array from a literal, a row, a field, a
        // whole declaration and a compound literal's
        rejects(t, "signed_char_rows", "int main(void) \{ signed char m[2][3] = \{ \"ab\", \"cd\" \}; return m[1][0]; \}\n", "`m`: a string literal initializing a `signed char` array is not lowered yet")
        rejects(t, "signed_char_field", "struct F \{ int n; signed char t[3]; \};\nint main(void) \{ struct F f = \{ 1, \"xy\" \}; return f.t[0]; \}\n", "`f`: a string literal initializing a `signed char` array is not lowered yet")
        rejects(t, "signed_char_whole", "int main(void) \{ signed char s[3] = \"ab\"; return s[0]; \}\n", "`s`: a string literal initializing a `signed char` array is not lowered yet")
        rejects(t, "signed_char_literal", "struct F \{ int n; signed char t[3]; \};\nint main(void) \{ return (struct F)\{ 1, \"xy\" \}.t[0]; \}\n", "a compound literal: a string literal initializing a `signed char` array is not lowered yet")
        rejects(t, "vla", "int main(void) \{ int n = 3; int a[n]; a[0] = 0; return a[0]; \}\n", "`int a[n]`: a variable-length array is not lowered (out of scope in v1)")
        rejects(t, "vla_rows", "int main(void) \{ int n = 3; int a[n][2]; a[0][0] = 0; return a[0][0]; \}\n", "`int a[n][2]`: a variable-length array is not lowered (out of scope in v1)")
        rejects(t, "vla_row_pointer", "int main(void) \{ int n = 2; int (*rp)[n] = 0; return rp != 0; \}\n", "`int[n]`: a variable-length array is not lowered (out of scope in v1)")
        rejects(t, "vla_function_pointers", "int main(void) \{ int n = 2; void (*fps[n])(void); fps[0] = 0; return fps[0] != 0; \}\n", "`void (*[n])(void)`: a variable-length array is not lowered (out of scope in v1)")
        rejects(t, "vla_unnamed_records", "int main(void) \{ int n = 2; struct \{ int x; \} rs[n]; rs[0].x = 0; return rs[0].x; \}\n", ")[n]`: a variable-length array is not lowered (out of scope in v1)")
        rejects(t, "zero_length_local", "int main(void) \{ int a[0]; return 0; \}\n", "a zero-length array (a GNU extension) is not lowered yet")
    }
    p9_packed_record_fixtures(t)
    p9_flat_indexed_fixtures(t)
}

// the das path `converts` wrote for the source it took under `name`
def converted_path(name : string) : string => path_join(path_join(path_join(work_root, "converted"), name), "{name}.das")

// the matrix rows P4.9's second phase lowers: compound literals, `main(argc, argv)`, the general
// setjmp form, flexible and over-indexed trailing arrays, the `void` conditional
def p4_matrix_leftover_fixtures(t : T?) {
    t |> run("compound literals: values, objects in the enclosing block, file-scope globals, arms, loops") @(t : T?) {
        var text : string
        check_fixture(t, "p4_compound_lit", text)
        // a file-scope literal is a global before the one that reads it; one filled by stores, or
        // taking a zero-initialized global's address, moves to the module's init with its reader
        has_text(t, text, "var private _cl0 : P = P(x = 3, y = 4)\nvar private p4_compound_lit__origin : P? = unsafe(addr(_cl0))\n")
        has_text(t, text, "var private _cl1 : int[4] = fixed_array(2, 3, 5, 7)\nvar private p4_compound_lit__primes : int? = unsafe(addr(_cl1[0]))\n")
        has_text(t, text, "var private _cl2 : num\nvar private p4_compound_lit__shared : num?\n")
        has_text(t, text, "    _cl2.i = 7\n    p4_compound_lit__shared = unsafe(addr(_cl2))\n    _cl3 = fixed_array<int?>(unsafe(addr(p4_compound_lit__zeroed)), null)\n    p4_compound_lit__zero_ref = unsafe(addr(_cl3[0]))\n")
        // a struct's value is its literal; an array or an address is an object before the statement
        has_text(t, text, "    p = P(y = 9)\n")
        has_text(t, text, "p4_compound_lit__dot(P(x = 2, y = 3), p)")
        has_text(t, text, "    var _cl4 : P = P(x = 3, y = 4)\n    printf(cstr(\"address %d\\n\"), p4_compound_lit__len2(addr(_cl4)))\n")
        has_text(t, text, "    var _cl4 : int[3] = fixed_array(1, 2, 3)\n    printf(cstr(\"array %d\\n\"), p4_compound_lit__sum(addr(_cl4[0]), 3))\n")
        has_text(t, text, "    var p : P = P(x = p4_compound_lit__note(1), y = p4_compound_lit__note(2))\n")
        // a union's literal is a declaration and its store, a scalar's its value
        has_text(t, text, "    var _cl4 : num\n    _cl4.f = 1.5f\n    var u : num? = addr(_cl4)\n")
        has_text(t, text, "    var _cl5 : tagged = tagged(tag = 7)\n    _cl5.n.i = 9\n    var t : tagged = _cl5\n")
        has_text(t, text, "    let s : int = 5 + 0\n    var _cl6 : int = 11\n")
        // under a conditional arm the object is declared before the statement, assigned in the arm
        has_text(t, text, "    var _cl7 : int[2]\n    var _cl8 : int[2]\n    var _t0 : int?\n    if (c != 0) \{\n        _cl7 = fixed_array(1, 2)\n")
        has_text(t, text, "        _cl9 = num()\n        _cl9.i = 3\n")
        has_text(t, text, "        _cl11 = 0\n        _t2 = addr(_cl11)\n")
        has_text(t, text, "    for (i in range(3)) \{\n        var _cl4 : int[2] = fixed_array(i, i * 10)\n")
        // a loop whose condition moves into its body keeps the arms' objects before the loop
        has_text(t, text, "    var _cl5 : int[1]\n    var _cl6 : int[1]\n    while (true) \{\n")
        // an increment's object is declared in the `for`'s block and assigned by each increment
        has_text(t, text, "        var _cl4 : int[3]\n        while (i < 3) \{\n")
        has_text(t, text, "            \} finally \{\n                _cl4 = fixed_array(i, i, i)\n                p = addr(_cl4[0])\n")
        has_text(t, text, "        var _cl5 : int[3]\n        var _f = false\n        while (true) \{\n            if (_f) \{\n                _cl5 = fixed_array(i, 1, 1)\n")
        has_text(t, text, "        var _cl6 : int[3]\n        var _cl7 : int[3]\n        while (i < 3) \{\n")
        // with no `continue` in the body the increment's statements end it
        has_text(t, text, "                _t0 = addr(_cl7[0])\n            \}\n            p = _t0\n            i++\n        \}\n")
        // a case group's object is declared before the matched-flag loop and assigned in its group
        has_text(t, text, "    var _cl4 : int[3]\n    var _cl5 : int[3]\n    c_switch(j) \{\n        case(0) \{\n            _cl4 = fixed_array(1, 2, 3)\n            q = addr(_cl4[0])\n        \}\n")
        // the arms of a `for` head, `&&` and a `void` conditional declare their objects before it
        has_text(t, text, "    \{\n        var _cl4 : int[2]\n        var _cl5 : int[2]\n        while (true) \{\n            var _t1 = k < 3\n")
        has_text(t, text, "    var _cl6 : int[2]\n    var _t2 = c != 0\n    if (_t2) \{\n        _cl6 = fixed_array(7, 8)\n")
        has_text(t, text, "    var _cl7 : int[2]\n    if (c != 0) \{\n        _cl7 = fixed_array(3, 4)\n")
        // the `else if` probe leaves no declaration of its own before the chain
        has_text(t, text, "    var r : int = 0\n    if (c == 5) \{\n")
        // an array filled sparsely under an arm starts from its zero
        has_text(t, text, "        _cl12 = default<int[40]>\n        _cl12[30] = 1\n")
        has_text(t, text, "printf(cstr(\"empty %d\\n\"), 0 + 2)")
        // a union's list with effects: every item evaluated first, the literal reading the temporaries
        has_text(t, text, "    let _t0 = p4_compound_lit__note(5)\n    let _t1 = p4_compound_lit__note(6)\n    var _cl4 : tagged = tagged(tag = _t0)\n    _cl4.n.i = _t1\n")
    }
    t |> run("main(argc, argv): c_main takes them and the wrapper builds argv from the program's arguments") @(t : T?) {
        var text : string
        check_fixture(t, "p4_main_args", text)
        has_text(t, text, "def c_main(argc : int; var argv : uint8 ??) : int \{\n")
        has_text(t, text, "def main : int \{\n    crt::c_set_errno(0)\n    c_runtime_init(\"p4_main_args\")\n    return c_main(c_argc(), c_argv())\n")
        has_text(t, text, "require c_runtime/c_args\n")
    }
    t |> run("main(argc, argv): a function named like one the wrapper calls takes a free name") @(t : T?) {
        var text : string
        check_fixture(t, "p4_main_names", text)
        has_text(t, text, "def c_argc1 : int \{\n")
        has_text(t, text, "def c_argv1 : uint8 ?? \{\n")
        has_text(t, text, "def c_runtime_init1(var what : uint8?) \{\n")
        has_text(t, text, "def c_main1(x : int) : int \{\n")
        has_text(t, text, "= @@c_argc1\n")
        has_text(t, text, "    c_runtime_init1(cstr(\"own\"))\n")
        has_text(t, text, "def main : int \{\n    c_runtime_init(\"p4_main_names\")\n    return c_main(c_argc(), c_argv())\n")
    }
}

// P6.4a: array members the sidecar lists under `padded`, indexed one past either end into the
// members beside them
def p6_padded_fixture(t : T?) {
    t |> run("a sidecar-listed padded array reaches the members beside it, unchecked") @(t : T?) {
        var text : string
        check_fixture(t, "p6_padded", text)
        has_text(t, text, "addr(pl.top[0])[pl.minx - 1] = 77u8")
        has_text(t, text, "addr(pl.bottom[0])[8] = 6u8")
        has_text(t, text, "sum += int(addr(pl.top[0])[x - 1]) + int(addr(pl.bottom[0])[x - 1])")
        has_text(t, text, "addr(c.clip[0])[k] = int16(int(addr(c.clip[0])[k]) + 1000)")
        has_text(t, text, "pl.shade[2] = 1u8")
    }
}

// the rest of the P4.9 fixtures and the shapes beside them: the general setjmp form, flexible
// members, the void conditional, the jmp_buf tag, the sidecar's over_indexed, literal names, argv[0]
def p4_matrix_leftover_shapes(t : T?) {
    t |> run("the general setjmp form: the site's statement opens the trampoline's tail, the value read as _sj_val") @(t : T?) {
        var text : string
        check_fixture(t, "p4_setjmp_general", text)
        has_text(t, text, "        try \{\n            r = _sj_val\n            p4_setjmp_general__sum += r\n")
        has_text(t, text, "        try \{\n            let r : int = _sj_val\n")
        has_text(t, text, "        try \{\n            c_switch(_sj_val) \{\n                case(0) \{\n")
        has_text(t, text, "        try \{\n            _sj_returned = invoke($() : bool \{\n                if (_sj_val == 4) \{\n")
        has_text(t, text, "        try \{\n            _sj_returned = invoke($() : bool \{\n                if (2 == _sj_val) \{\n")
        has_text(t, text, "        try \{\n            let c : uint8 = uint8(_sj_val)\n")
        has_text(t, text, "        try \{\n            _sj_returned = invoke($() : bool \{\n                if (discarded_stop == 0) \{\n")
        has_text(t, text, "        try \{\n            _sj_returned = invoke($() : bool \{\n                _sj_ret = _sj_val\n                return true\n            \})\n")
    }
    t |> run("flexible array members read past the record; a sidecar-listed trailing array goes unchecked") @(t : T?) {
        var text : string
        check_fixture(t, "p4_flexible", text)
        has_text(t, text, "struct samples \{\n    n : int\n\}\n")
        has_text(t, text, "reinterpret<int?>(reinterpret<uint8?>(s) + 4)[i] = i * i")
        has_text(t, text, "reinterpret<int?>(reinterpret<uint8?>(s) + 4)[0] += 100")
        has_text(t, text, "var row : int? = reinterpret<int?>(reinterpret<uint8?>(s) + 4)")
        has_text(t, text, "struct patch \{\n    width, height : int16\n    columnofs : int[8]\n\}\n")
        has_text(t, text, "addr(p.columnofs[0])[x] = 1000 + x")
        has_text(t, text, "var col : int? = addr(addr(p.columnofs[0])[width - 1])")
    }
    t |> run("a flexible array member in the record's tail padding: the record keeps clang's size, the decay its offset") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fam_tail", text)
        has_text(t, text, "var types : uint16? = reinterpret<uint16?>(reinterpret<uint8?>(t) + 14)")
        has_text(t, text, "reinterpret<uint8?>(reinterpret<uint8?>(g) + 5)")
    }
    t |> run("a flexible array member of a record value decays from the record's address") @(t : T?) {
        let value = converts(t, "flexible_value", "struct S \{ int n; int d[]; \};\nstatic int first(struct S *p) \{ struct S s = *p; int *q = s.d; return s.n + (q == 0); \}\nint main(void) \{ struct S s = \{ 2 \}; return first(&s) - 2; \}\n")
        has_text(t, value, "var q : int? = reinterpret<int?>(reinterpret<uint8?>(addr(s)) + 4)")
    }
    t |> run("the void conditional is an if/else of its arms' statements") @(t : T?) {
        var text : string
        check_fixture(t, "p4_void_cond", text)
        has_text(t, text, "    if (!(n == 3)) \{\n        printf(cstr(\"check failed: %s\\n\"), cstr(\"n == 3\"))\n        c_abort()\n    \}\n")
        has_text(t, text, "    if (n > 10) \{\n        p4_void_cond__hit(100)\n    \}\n    if (n > 2) \{\n")
        has_text(t, text, "    \} else \{\n        p4_void_cond__hit(20)\n        p4_void_cond__hit(30)\n    \}\n")
    }
    t |> run("glibc's jmp_buf tag defined in a file that includes no header adds no record") @(t : T?) {
        let own = converts(t, "own_jmp_buf_tag", "struct __jmp_buf_tag \{ long long words[25]; \};\ntypedef struct __jmp_buf_tag jmp_buf[1];\nint _setjmp(jmp_buf);\nstatic jmp_buf b;\nint main(void) \{ int r = _setjmp(b); return r; \}\n")
        has_text(t, own, "var private own_jmp_buf_tag__b : CJmpBuf\n")
        t |> success(!(own |> contains("__jmp_buf_tag")), own)
    }
    t |> run("an over-indexed trailing array the sidecar does not list keeps its range check, which panics") @(t : T?) {
        converts(t, "over_unlisted", "void *malloc(unsigned long);\nstruct patch \{ int w; int cols[2]; \};\nint main(void) \{ struct patch *p = malloc(sizeof(struct patch) + 8 * sizeof(int)); int i; for (i = 0; i < 4; i++) p->cols[i] = i; return p->cols[3]; \}\n")
        var out : string
        let rc = run_tier(converted_path("over_unlisted"), "interp", work_root, out, CONVERTED_MODULES)
        t |> success(rc != 0 && out |> contains("index out of range"), "{rc}: {out}")
    }
    t |> run("over_indexed names a record by its typedef name too") @(t : T?) {
        let text = converts(t, "over_typedef", "void *malloc(unsigned long);\ntypedef struct \{ int w; int cols[2]; \} patch_t;\nint main(void) \{ patch_t *p = malloc(sizeof(patch_t) + 8 * sizeof(int)); int i; for (i = 0; i < 4; i++) p->cols[i] = i; return p->cols[3] - 3; \}\n", "\{\"over_indexed\": [\"patch_t.cols\"]\}\n")
        has_text(t, text, "addr(p.cols[0])")
        var out : string
        let rc = run_tier(converted_path("over_typedef"), "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
    }
    t |> run("a compound literal's object skips a name the unit spells") @(t : T?) {
        let text = converts(t, "literal_name_taken", "int _cl0 = 3;\nstatic int sum(const int *a) \{ return a[0] + a[1]; \}\nint main(void) \{ return sum((int[])\{ _cl0, 1 \}) - 4; \}\n")
        has_text(t, text, "    var _cl1 : int[2] = fixed_array(_cl0, 1)\n")
        var out : string
        let rc = run_tier(converted_path("literal_name_taken"), "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
    }
    t |> run("argv[0] is the source's stem, escaped in the wrapper's string") @(t : T?) {
        let name = "stem\{b\}\"c\\d"
        let text = converts(t, name, "int printf(const char *, ...);\nunsigned long strlen(const char *);\nint main(int argc, char **argv) \{ printf(\"%s %d\\n\", argv[0], (int) strlen(argv[0])); return 0; \}\n")
        has_text(t, text, "    c_runtime_init(\"stem\\\{b\\\}\\\"c\\\\d\")\n")
        var out : string
        let rc = run_tier(converted_path(name), "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
        has_text(t, out, "{name} {length(name)}")
    }
    t |> run("a `void` conditional whose arms have no effect is no statement") @(t : T?) {
        let text = converts(t, "void_cond_empty", "static void f(int c) \{ c ? (void) 0 : (void) 0; \}\nint main(void) \{ f(1); return 0; \}\n")
        t |> success(!(text |> contains("if (")), text)
    }
}

def p4_matrix_leftover_rejects(t : T?) {
    t |> run("matrix leftovers: what the lowering refuses, each naming the construct") @(t : T?) {
        rejects(t, "void_cond_value", "void g(void);\nvoid h(void);\nvoid f(int c) \{ return c ? g() : h(); \}\nint main(void) \{ f(1); return 0; \}\n", "a `void` conditional (`c ? f() : g()`) used as a value is not lowered yet")
        rejects(t, "main_envp", "int main(int argc, char **argv, char **envp) \{ return argc; \}\n", "main with an environment parameter (`char **envp`) is not lowered yet")
        rejects(t, "main_static", "static int main(void) \{ return 0; \}\n", "`main` is static: no entry point is synthesized")
        rejects(t, "main_static_args", "static int main(int argc, char **argv) \{ return argc; \}\n", "`main` is static: no entry point is synthesized")
        rejects(t, "main_one", "int main(int argc) \{ return argc; \}\n", "main whose parameters are not `int argc, char **argv` is not lowered yet")
        let sj = "#include <setjmp.h>\nstatic jmp_buf b;\nstatic int f(void) \{ return 1; \}\n"
        rejects(t, "setjmp_with_effect", sj + "int main(void) \{ int x; x = f() + setjmp(b); return x; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_two", sj + "int main(void) \{ int x; x = setjmp(b) + setjmp(b); return x; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_stepped_target", sj + "int main(void) \{ int a[2]; int i = 0; a[i++] = setjmp(b); return a[0]; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_compound_store", sj + "int main(void) \{ int x = 0; x += setjmp(b); return x; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        // ISO C 7.13.1.1 gives setjmp no operand read before the call, which a rerun would read again
        rejects(t, "setjmp_read_operand", sj + "static int g = 10;\nint main(void) \{ int r; r = g + setjmp(b); return r; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_switch_operand", sj + "int main(void) \{ int x = 1; switch (x + setjmp(b)) \{ case 1: return 0; \} return 1; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_compared_variable", sj + "int main(void) \{ int v = 4; if (setjmp(b) == v) \{ return 0; \} return 1; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_unbraced", sj + "int main(void) \{ int x = 0; if (f()) x = setjmp(b); return x; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_step_operand", sj + "int main(void) \{ int x; int i = 0; x = setjmp(b) + i++; return x + i; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_nested_store", sj + "int main(void) \{ int x, y; x = (y = setjmp(b)); return x + y; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_argument_store", sj + "int main(void) \{ int x; f(); (void) (f() + (x = setjmp(b))); return x; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_not_stored", sj + "int main(void) \{ int x = !setjmp(b); return x; \}\n", "setjmp whose value is not tested against zero by the `if` around it (the general trampoline form) is not lowered yet")
        rejects(t, "setjmp_switch_continue", sj + "int main(void) \{ int i, n = 0; for (i = 0; i < 2; i++) \{ switch (setjmp(b)) \{ case 0: continue; \} n++; \} return n; \}\n", "a setjmp site whose tail leaves an enclosing loop is not lowered yet")
        // the branch of the `if` form runs in the trampoline's loop too: its `break` would leave that one
        rejects(t, "setjmp_branch_break", sj + "int main(void) \{ int i, n = 0; for (i = 0; i < 2; i++) \{ if (setjmp(b)) break; n++; \} return n; \}\n", "a setjmp site whose tail leaves an enclosing loop is not lowered yet")
        rejects(t, "setjmp_loop_tail", sj + "int main(void) \{ int i; for (i = 0; i < 2; i++) \{ int r = setjmp(b); if (r) break; \} return 0; \}\n", "a setjmp site whose tail leaves an enclosing loop is not lowered yet")
        rejects(t, "flexible_padding", "struct C \{ char c; int d[]; \};\nint main(void) \{ return (int) sizeof(struct C) - 4; \}\n", "flexible array member `C.d`, which pads the record or raises its alignment, is not lowered yet")
        rejects(t, "flexible_marshal", "struct __attribute__((packed)) M \{ char c; int d[]; \};\nint main(void) \{ return (int) sizeof(struct M) - 1; \}\n", "flexible array member `M.d` of a marshal-only record is not lowered yet", "\{\"marshal\": [\"M\"]\}\n")
        rejects(t, "flexible_initializer", "struct S \{ int n; int d[]; \};\nstatic struct S s = \{ 1, \{ 2, 3 \} \};\nint main(void) \{ return s.n - 1; \}\n", "an initializer of flexible array member `S.d` (a GNU extension) is not lowered yet")
        let patch = "struct patch \{ short w; int cols[8]; \};\nstruct holder \{ int cols[8]; int n; \};\nint main(void) \{ struct patch p; struct holder h; p.w = 0; h.n = 0; return p.w + h.n; \}\n"
        rejects(t, "over_indexed_not_trailing", patch, "sidecar `over_indexed`: `holder.cols` names no record's trailing array member of a fixed length", "\{\"over_indexed\": [\"holder.cols\"]\}\n")
        rejects(t, "over_indexed_no_record", patch, "sidecar `over_indexed`: `nothing.cols` names no record's trailing array member of a fixed length", "\{\"over_indexed\": [\"nothing.cols\"]\}\n")
        rejects(t, "over_indexed_scalar", patch, "sidecar `over_indexed`: `patch.w` names no record's trailing array member of a fixed length", "\{\"over_indexed\": [\"patch.w\"]\}\n")
        let plane = "struct plane \{ char pad1; char top[4]; char pad2; short wide[2]; char edge[2]; \};\nstruct odd \{ unsigned char lo : 8; unsigned char bits[2]; unsigned char hi; float f; int reals[2]; float g; \};\nstruct __attribute__((packed)) M \{ char a; char top[4]; char b; int n; \};\nint main(void) \{ struct plane p; struct M m; struct odd o; o.hi = 0; p.pad1 = 0; m.a = 0; return p.pad1 + m.a + o.hi; \}\n"
        rejects(t, "padded_misspelled", plane, "sidecar `padded`: `plane.tops` names no record's array member of integers", "\{\"padded\": [\"plane.tops\"]\}\n")
        rejects(t, "padded_scalar", plane, "sidecar `padded`: `plane.pad1` names no record's array member of integers", "\{\"padded\": [\"plane.pad1\"]\}\n")
        rejects(t, "padded_no_record", plane, "sidecar `padded`: `nothing.top` names no record's array member of integers", "\{\"padded\": [\"nothing.top\"]\}\n")
        rejects(t, "flat_indexed_one_dimension", plane, "sidecar `flat_indexed`: `plane.top` names no array-of-arrays member of a record that is not marshal-only", "\{\"flat_indexed\": [\"plane.top\"]\}\n")
        rejects(t, "flat_indexed_marshal", "struct __attribute__((packed)) M \{ char c; short v[2][2]; \};\nint main(void) \{ return (int) sizeof(struct M) - 9; \}\n", "sidecar `flat_indexed`: `M.v` names no array-of-arrays member of a record that is not marshal-only", "\{\"marshal\": [\"M\"], \"flat_indexed\": [\"M.v\"]\}\n")
        rejects(t, "flat_indexed_no_record", plane, "sidecar `flat_indexed`: `nothing.top` names no array-of-arrays member", "\{\"flat_indexed\": [\"nothing.top\"]\}\n")
        rejects(t, "padded_marshal", plane, "sidecar `padded`: `M.top` is a member of a marshal-only record, which das reads through its readers", "\{\"marshal\": [\"M\"], \"padded\": [\"M.top\"]\}\n")
        rejects(t, "padded_narrow_neighbour", plane, "sidecar `padded`: `plane.wide` has no integer member of its element's width right before and right after it", "\{\"padded\": [\"plane.wide\"]\}\n")
        rejects(t, "padded_last", plane, "sidecar `padded`: `plane.edge` has no integer member of its element's width right before and right after it", "\{\"padded\": [\"plane.edge\"]\}\n")
        rejects(t, "padded_bitfield", plane, "sidecar `padded`: `odd.bits` has no integer member of its element's width right before and right after it", "\{\"padded\": [\"odd.bits\"]\}\n")
        rejects(t, "padded_float_neighbour", plane, "sidecar `padded`: `odd.reals` has no integer member of its element's width right before and right after it", "\{\"padded\": [\"odd.reals\"]\}\n")
    }
}

// P5.1's whole program: a header under the main file's directory belongs to the program, a file
// elsewhere stays external
def p5_program_fixtures(t : T?) {
    t |> run("a header beside the file: its record, typedefs, enum, prototype, extern object, static function and table convert") @(t : T?) {
        var text : string
        check_fixture(t, "p5_project_header", text)
        has_text(t, text, "enum shape \{\n    CIRCLE\n    SQUARE = 4\n    TRIANGLE\n\}\n")
        has_text(t, text, "struct figure \{\n    kind : shape\n    corner : point\n    name : uint8?\n\}\n")
        has_text(t, text, "var figures_made : int = 0\n")
        has_text(t, text, "var private p5_project_header__weights : int[4] = fixed_array(1, 2, 4, 8)\n")
        has_text(t, text, "def private p5_project_header__clamp(v : int; lo : int; hi : int) : int \{\n")
        has_text(t, text, "def area(var f : figure?) : int \{\n")
        // <string.h> is a system header: strlen binds to the CRT by name
        has_text(t, text, "int(crt::strlen(all[i].name))")
    }
    t |> run("a string literal in braces filling a whole `char` array, a local's or a field's, is the literal") @(t : T?) {
        let text = converts(t, "braced_string", "struct F \{ int n; char t[4]; \};\nint main(void) \{ char s[3] = \{ \"ab\" \}; struct F f = \{ 1, \{ \"xyz\" \} \}; return s[0] + f.t[2] - 219; \}\n")
        has_text(t, text, "    var s : uint8[3] = cstr_array(\"ab\", 3)\n")
        has_text(t, text, "t = cstr_array(\"xyz\", 4)")
        var out : string
        t |> equal(run_tier(converted_path("braced_string"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
    }
    t |> run("a header in a subfolder of the file's folder belongs to the program") @(t : T?) {
        let c_path = written_source("p5_sub", "nested", "#include \"sub/inside.h\"\nint main(void) \{ struct deep d; d.a = 1; return inside_table[1] - 8 + d.a - 1; \}\n", "")
        mkdir(path_join(dir_name(c_path), "sub"))
        fwrite(path_join(dir_name(c_path), "sub/inside.h"), "static const int inside_table[2] = \{7, 8\};\nstruct deep \{ int a; \};\n")
        let res <- convert(c_path, path_join(work_root, "p5_sub_out"), "linux", "", "", "")
        t |> equal(res.ok, true, res.error)
        has_text(t, res.das_text, "struct deep \{\n    a : int\n\}\n")
        var out : string
        t |> equal(run_tier(res.das_path, "interp", work_root, out, CONVERTED_MODULES), 0, out)
    }
    t |> run("a header outside the file's folder stays external: its table is not declared") @(t : T?) {
        fwrite(path_join(work_root, "outside.h"), "static const int outside_table[2] = \{5, 6\};\n")
        let c_path = written_source("p5_out", "outer", "#include \"../outside.h\"\nint main(void) \{ return outside_table[1] - 6; \}\n", "")
        let res <- convert(c_path, path_join(work_root, "p5_out_out"), "linux", "", "", "")
        t |> equal(res.ok, false, res.das_text)
        has_text(t, res.error, "can't locate variable 'outside_table'")
    }
}

// the shapes of lua 5.4.8 the conversion met, each with the lua line in the fixture
def p5_lua_fixtures(t : T?) {
    t |> run("lua's error recovery: a record holding a jmp_buf padded to clang's layout, the protected runner's flat try, the throw through the chained handler") @(t : T?) {
        var text : string
        check_fixture(t, "p5_lua_protect", text)
        has_text(t, text, "struct lua_longjmp \{\n    previous : lua_longjmp?\n    b : CJmpBuf\n    _pad0 : uint8[196]\n    status : int\n\}")
        has_text(t, text, "static_assert(typeinfo sizeof(type<lua_longjmp>) == 216")
        has_text(t, text, "        c_volatile_store(L.errorJmp.status, errcode)\n        c_longjmp(addr(L.errorJmp.b), 1)\n")
        has_text(t, text, "    try \{\n        invoke(f, L, ud)\n    \} recover \{\n        if (c_jmp_target != addr(addr(lj).b)) \{\n            c_jmp_rethrow()\n        \}\n        c_jmp_target = null\n    \}\n    L.errorJmp = lj.previous\n    L.calls = old_calls\n    return c_volatile_load(lj.status)\n\}")
    }
    t |> run("lua's shapes: one per defect the conversion of lua 5.4.8 met") @(t : T?) {
        var text : string
        check_fixture(t, "p5_lua_shapes", text)
        // a `volatile` on a function pointer, as on any pointer, is no part of the das type
        has_text(t, text, "    hook : function<(a0 : int) : int>\n")
        has_text(t, text, "    var local : function<(a0 : int) : int> = @@p5_lua_shapes__twice\n")
        // an attribute on an extern declaration is no initializer: the definition's list is
        has_text(t, text, "var shape_names : uint8? [3] = fixed_array<uint8?>(cstr(\"nil\"), ")
        // offsetof spelled inside a header's macro, two in one expansion, each its own
        has_text(t, text, "int(0 == 0 ? uint64(typeinfo offsetof < payload > (type<cell0>)) :\n                uint64(typeinfo offsetof < slots > (type<cell>))")
        // das subtracts from a pointer variable only: a computed pointer adds the negated count
        has_text(t, text, "    var last : uint8? = addr(buff[0]) + DIBS + -(n)\n")
        has_text(t, text, "    var first : uint8? = addr(buff[0]) + DIBS + -int64(k)\n")
        // GCC's branch hint is its first operand, and a truth test of it the comparison inside
        has_text(t, text, "    if (x > 2) \{\n")
        // <ctype.h> without glibc's table macros: the functions the crt module binds
        has_text(t, text, "crt::isalnum(int(*s))")
        // <math.h>: das math for the surface, the crt module for the exotica
        has_text(t, text, "math::floor(x), math::ceil(x), math::abs(-x), math::sqrt(x), math::pow(x, 2.0lf), crt::fmod(x, 2.0lf)")
        has_text(t, text, "    let m : double = crt::frexp(x, addr(e))\n")
        has_text(t, text, "require math\n")
        // an `extern` array of unknown length takes its definition's type; a braced literal is the literal
        has_text(t, text, "var shapes_ident : uint8[15] = cstr_array(\"$Shapes: 5.4 $\", 15)\n")
        has_text(t, text, "var private p5_lua_shapes__output : uint8[9] = cstr_array(\"luac.out\", 9)\n")
        // a record of a function whose signature spells pointers keeps its layout
        has_text(t, text, "    var probe : cD\n")
        // string.h and ctype.h completions, glibc's errno and HUGE_VAL through the crt module
        has_text(t, text, "int(int64(crt::strpbrk(s, cstr(\"^$*\")) - s)), int(crt::strspn(s, cstr(\"abc\"))),\n            int_of(crt::strcoll(")
        has_text(t, text, "crt::isgraph('!')")
        has_text(t, text, "    *crt::c_errno_location() = 0\n")
        has_text(t, text, "crt::HUGE_VAL > 1e+308lf && -crt::HUGE_VAL < -1e+308lf")
        // a do-while condition with an effect runs at the top of every pass but the first
        has_text(t, text, "    var _first = true\n    while (true) \{\n        if (!_first) \{\n            n--\n            if (!(n > 0)) \{\n                break\n            \}\n        \}\n        _first = false\n")
    }
    t |> run("lua's shapes the converter refuses, each naming the construct") @(t : T?) {
        rejects(t, "aligned_global", "_Alignas(16) static int g;\nint main(void) \{ return g; \}\n", "`g`: an alignment on a variable (`_Alignas`, `aligned`) is not lowered yet")
        rejects(t, "aligned_local", "int main(void) \{ int x __attribute__((aligned(32))) = 1; return x - 1; \}\n", "`x`: an alignment of 32 past the 4 an automatic object of its type is placed at (fix queue row 295) is not lowered yet")
        rejects(t, "aligned_typedef_local", "typedef int I8 __attribute__((aligned(8)));\nint main(void) \{ I8 x = 1; return x - 1; \}\n", "`x`: an alignment of 8 past the 4 an automatic object of its type is placed at (fix queue row 295) is not lowered yet")
        rejects(t, "aligned_typedef_global", "typedef int I32 __attribute__((aligned(32)));\nI32 g;\nint main(void) \{ return g; \}\n", "`g`: an alignment of 32 past the 16 a static object is placed at (fix queue row 295) is not lowered yet")
        rejects(t, "aligned_bare_local", "int main(void) \{ int x __attribute__((aligned)) = 1; return x - 1; \}\n", "`x`: an alignment of 16 past the 4 an automatic object of its type is placed at (fix queue row 295) is not lowered yet")
        rejects(t, "aligned_static_local", "int main(void) \{ static _Alignas(8) int s = 2; return s - 2; \}\n", "`s`: an alignment on a variable (`_Alignas`, `aligned`) is not lowered yet")
        rejects(t, "jmp_buf_member", "#include <setjmp.h>\nstruct __attribute__((packed)) lj \{ char c; jmp_buf b; int status; \};\nint main(void) \{ struct lj l; l.status = 0; return l.status; \}\n", "record `lj` holds a `jmp_buf` (`b`), which das spells as `CJmpBuf`, not at the C library's size; not lowered yet")
    }
    t |> run("an `offsetof` member path (`in.q`, `b[1]`) is clang's offset (queue row 105)") @(t : T?) {
        for (name, source in fixed_array("offsetof_path", "offsetof_index"), fixed_array("#include <stddef.h>\nstruct P \{ int a; struct \{ int q; \} in; \};\nint main(void) \{ return (int) offsetof(struct P, in.q) - 4; \}\n", "#include <stddef.h>\nstruct P \{ int a; int b[3]; \};\nint main(void) \{ return (int) offsetof(struct P, b[1]) - 8; \}\n")) {
            let text = converts(t, name, source)
            has_text(t, text, name == "offsetof_path" ? "return int(4ul)" : "return int(8ul)")
            var out : string
            t |> equal(run_tier(converted_path(name), "interp", work_root, out, CONVERTED_MODULES), 0, "{name}: {out}")
        }
    }
}

// the C library lua 5.4.8 reaches: stdio through a FILE * the crt module takes as void?, the
// standard streams, fprintf, struct tm and struct lconv laid out from the system headers
def p5_lua_library_fixtures(t : T?) {
    t |> run("lua's C library: stdio, the standard streams, fprintf, time.h, locale.h and signal.h") @(t : T?) {
        // every file the program names lives under this directory, which the test removes
        let files = path_join(work_root, "p5_lua_stdio_files")
        mkdir(files)
        var text : string
        check_fixture(t, "p5_lua_stdio", text, program_args = [files])
        var left = 0
        dir(files) $(name) {
            if (name != "." && name != "..") {
                left++
            }
        }
        t |> equal(left, 0)
        rmdir_rec(files)
        // a FILE * is the opaque record, passed to the crt as void?
        has_text(t, text, "struct _IO_FILE \{\}\n")
        has_text(t, text, "    let c : int = crt::getc(reinterpret<void?>(f))\n")
        has_text(t, text, "s.f = reinterpret<_IO_FILE?>(crt::freopen(")
        // the standard streams are crt accessors, passed on as they are
        has_text(t, text, "fprintf(crt::c_stderr(), cstr(\"to %s\\n\"), cstr(\"stderr\"))\n")
        has_text(t, text, "    var out : _IO_FILE? = reinterpret<_IO_FILE?>(crt::c_stdout())\n")
        // struct tm and struct lconv from the system headers, layout-checked like the program's
        // das reserves a name that starts with `__`, as it does a keyword
        has_text(t, text, "struct tm \{\n    tm_sec, tm_min, tm_hour, tm_mday, tm_mon, tm_year, tm_wday, tm_yday, tm_isdst : int\n    _c___tm_gmtoff : int64\n    _c___tm_zone : uint8?\n\}\n")
        has_text(t, text, "static_assert(typeinfo sizeof(type<tm>) == 56 && typeinfo alignof(type<tm>) == 8")
        has_text(t, text, "static_assert(typeinfo offsetof < decimal_point > (type<lconv>) == 0")
        has_text(t, text, "    stm = reinterpret<tm?>(crt::gmtime(addr(t)))\n")
        has_text(t, text, "crt::mktime(reinterpret<void?>(addr(ts)))")
        has_text(t, text, "reinterpret<lconv?>(crt::localeconv()).decimal_point[0]")
        has_text(t, text, "crt::time(null)")
        // signal keeps the handler and returns the one before; SIG_DFL is the null function value
        has_text(t, text, "    var prev : function<(a0 : int) : void> = c_signal(2, @@p5_lua_stdio__laction)\n")
        has_text(t, text, "    prev = c_signal(2, default<function<(a0 : int) : void>>)\n")
        // SIG_IGN is the integer sentinel a function value holds and compares, never called
        has_text(t, text, "c_signal(2, reinterpret<function<(a0 : int) : void>>(uint64(1)))")
        // a record pointer among the trailing arguments stays the program's pointer
        has_text(t, text, "snprintf(addr(p5_lua_stdio__path[0]), uint64(typeinfo sizeof(type<uint8[512]>)), cstr(\"%p\"), out)\n")
    }
    t |> run("a system record the program only points to stays opaque; one it reaches a member of by sizeof is laid out") @(t : T?) {
        let text = converts(t, "system_sizeof", "#include <time.h>\nint main(void) \{ struct tm *p = 0; return (int) sizeof(struct tm) < 36 || p != 0; \}\n")
        has_text(t, text, "struct tm \{\n")
        let opaque = converts(t, "system_pointer", "#include <stdio.h>\nint main(void) \{ FILE *f = 0; return f != 0; \}\n")
        has_text(t, opaque, "struct _IO_FILE \{\}\n")
        t |> equal(opaque |> find("struct tm") >= 0, false, opaque)
        // an array of an external record, and the external records one holds by value: a header
        // of a folder of `include_dirs` outside the program root
        let headers = path_join(work_root, "nested_headers")
        mkdir(headers)
        fwrite(path_join(headers, "interval.h"), "struct timeval \{ long tv_sec; long tv_usec; \};\nstruct itimerval \{ struct timeval it_interval; struct timeval it_value; \};\n")
        let nested = converts(t, "system_nested", "#include <interval.h>\n#include <time.h>\nint main(void) \{ struct tm a[2]; struct itimerval v; a[1].tm_year = 5; return (int) sizeof(v) != 32 || a[1].tm_year != 5; \}\n", "\{\"include_dirs\": [\"{headers}\"]\}\n")
        has_text(t, nested, "struct timeval \{\n")
        has_text(t, nested, "struct itimerval \{\n    it_interval, it_value : timeval\n\}\n")
        var out : string
        t |> equal(run_tier(converted_path("system_nested"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
        // a program's own global named like a libc object is that global
        let own = converts(t, "own_stdout", "int stdout = 3;\nint main(void) \{ return stdout - 3; \}\n")
        has_text(t, own, "    return stdout - 3\n")
    }
    t |> run("a C `long` to and from a crt function under msvc's 32-bit `long`: widened on the way in, narrowed on the way out") @(t : T?) {
        // msvc's headers are not on this host: the prototypes spell what <stdio.h>, <stdlib.h>
        // and <time.h> declare
        let c_path = written_source("converted", "msvc_long_crt", "typedef struct _iobuf FILE;\ntypedef long clock_t;\nFILE *tmpfile(void);\nint fputs(const char *, FILE *);\nint fseek(FILE *, long, int);\nlong ftell(FILE *);\nint fclose(FILE *);\nlong strtol(const char *, char **, int);\nunsigned long strtoul(const char *, char **, int);\nclock_t clock(void);\nint main(void) \{\n    FILE *f = tmpfile();\n    long off = 3, pos;\n    unsigned long u = strtoul(\"40\", 0, 10);\n    if (f == 0)\n        return 1;\n    fputs(\"hello\", f);\n    fseek(f, off - 1L, 0);\n    pos = ftell(f);\n    fclose(f);\n    return (int) (pos + strtol(\"-42\", 0, 10) + (long) u) + (clock() < 0);\n\}\n", "")
        for (target in ["msvc", "linux"]) {
            let res <- convert(c_path, path_join(path_join(work_root, "converted"), "msvc_long_crt_{target}"), target)
            t |> equal(res.ok, true, "{target}: {res.error}")
            var out : string
            t |> equal(run_tier(res.das_path, "interp", work_root, out, CONVERTED_MODULES), 0, out)
            if (target == "msvc") {
                has_text(t, res.das_text, "crt::fseek(reinterpret<void?>(f), int64(off - 1), 0)\n")
                // a parse or a position C ranges at 32 bits: the crt forwarder of C's range rule
                has_text(t, res.das_text, "pos = crt::c_ftell32(reinterpret<void?>(f))\n")
                has_text(t, res.das_text, "let u : uint = crt::c_strtoul32(")
                has_text(t, res.das_text, "int(crt::clock()) < 0")
            } else {
                has_text(t, res.das_text, "crt::fseek(reinterpret<void?>(f), off - 1l, 0)\n")
            }
        }
    }
}

// the expression and statement shapes of lua 5.4.8 the phase-B conversion met
def p5_lua_expression_fixtures(t : T?) {
    t |> run("lua's expressions: a null conditional arm, a pointer difference of a sum, an interior NUL, gotos into other cases") @(t : T?) {
        var text : string
        check_fixture(t, "p5_lua_exprs", text)
        // das types `?:` by its first arm: a null one is the conditional's pointer type
        has_text(t, text, "return (et == null) ? default<int?> : ((uint(et.flags) & (1u << uint(e))) != 0 ? default<int?> : et.slots + e)\n")
        has_text(t, text, "? et.slots + e : null\n")
        // the subtrahend of a pointer difference keeps its parentheses
        has_text(t, text, "int(int64(top - 1 - (base + k)))")
        has_text(t, text, "int(int64(top - (addr(a[0]) + int(h))))")
        // an interior NUL: `\\0` in a pointer's literal, a byte row in an array
        has_text(t, text, "cstr(\"[\\0-\\x7f\\xc2-\\xfd][\\x80-\\xbf]*\")")
        has_text(t, text, "var row : uint8[6] = fixed_array(uint8(97), uint8(0), uint8(98), uint8(0), uint8(99), uint8(0))\n")
        // a goto into another case re-dispatches: the label is a case of its number in the
        // switch's goto variable, which `default` requires unset, while the goto stores a value no case
        // holds into the condition
        has_text(t, text, "        var _cond = int(*p)\n        var _goto = 0\n        while (true) \{\n            label 3:  // re-dispatch\n")
        has_text(t, text, "                        _goto = 1\n                        _cond = 35\n                        goto label 3\n")
        has_text(t, text, "            _flag ||= _goto == 0 && !(_cond == '(' || _cond == '$' || _cond == '%')\n            _flag ||= _goto == 1  // dflt\n            if (_flag) \{\n                _goto = 0\n")
        has_text(t, text, "        _flag ||= _goto == 3  // ret\n")
        // an enum condition's sentinel: an int no enumerator of the cases holds, through enum_from_int
        has_text(t, text, "                _goto = 1\n                _cond = enum_from_int(type<OpCode>, -1)\n                goto label 6\n")
        has_text(t, text, "            _flag ||= _cond == OpCode.OP_TFORCALL\n            _flag ||= _goto == 1  // l_tforcall\n")
        // an inner switch's re-dispatch label is numbered below the outer one's, each switch
        // with its own goto variable
        has_text(t, text, "    var _cond = a\n    var _goto = 0\n    while (true) \{\n        label 4:  // re-dispatch\n")
        has_text(t, text, "            var _cond2 = b\n            var _goto2 = 0\n            while (true) \{\n                label 3:  // re-dispatch\n")
        // a label stands bare, at a branch's or the function body's end too: no `c_label_end()`
        // statement, no module no-op (P8.10)
        t |> equal(text |> find("c_label_end") >= 0, false, text)
        has_text(t, text, "                    label 3:  // no_save\n                    break\n                \}\n")
        has_text(t, text, "    label 1:  // done\n\}\n")
        has_text(t, text, "    label 2:  // returning\n    acc += 1000\n")
        // a `void *` among the trailing arguments stays a `void?`, after tuples of other pointers too (F61 fixed)
        has_text(t, text, "p5_lua_exprs__count_set`va(3, (reinterpret<void?>(addr(slots[0])), null, reinterpret<void?>(addr(t))))")
        has_text(t, text, "p5_lua_exprs__first_set`va(3, (reinterpret<void?>(addr(f)),))")
        t |> equal(text |> find("reinterpret<uint8?>(reinterpret<void?>") >= 0, false, text)
    }
    t |> run("a label that ends a loop's body is a goto target: the loop takes the jump as its next iteration") @(t : T?) {
        let text = converts(t, "label_loop_end", "int main(void) \{ int i = 0, r = 0; while (i < 4) \{ i++; if (i == 2) goto next; r++; next: ; \} return r - 3; \}\n")
        has_text(t, text, "        label 1:  // next\n    \}\n")
        t |> equal(text |> find("c_label_end") >= 0, false, text)
        var out : string
        t |> equal(run_tier(converted_path("label_loop_end"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
    }
    t |> run("an interior NUL past a `char` array's length leaves the literal") @(t : T?) {
        let text = converts(t, "nul_past_length", "int main(void) \{ char s[2] = \"ab\\0c\"; return s[1] - 98; \}\n")
        has_text(t, text, "var s : uint8[2] = cstr_array(\"ab\", 2)\n")
    }
    t |> run("a goto into another case the re-dispatch cannot express fails closed, naming the label") @(t : T?) {
        rejects(t, "cross_label_after_decl", "int main(void) \{ int r = 0; switch (r) \{ case 0: goto L; case 1: \{ int k = 2; r = k; L: r++; break; \} \} return r - 1; \}\n", "label `L`, which a goto from another case reaches, follows the declaration of `k` in its case; not lowered yet")
    }
    t |> run("a re-dispatch takes no value of the condition: one past the largest case or the smallest of the type still reaches default") @(t : T?) {
        let top = converts(t, "cross_label_top", "int f(int x) \{ int r = 0; switch (x) \{ case 2147483647: goto L; case 5: r = 1; break; default: L: r += 2; \} return r; \}\nint main(void) \{ return f(2147483647) + f(5) * 10 + f(4) * 100 + f(-2147483647 - 1) * 1000 - 2212; \}\n")
        has_text(t, top, "_flag ||= _goto == 0 && !(_cond == 2147483647 || _cond == 5)\n")
        var out : string
        t |> equal(run_tier(converted_path("cross_label_top"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
        // a plain case of several labels tests them alone: the re-dispatch stores a value no case holds
        let paired = converts(t, "cross_label_shared", "int f(int x) \{ int r = 0; switch (x) \{ case 1: case 2: r = 1; break; case 3: goto L; default: L: r += 2; \} return r; \}\nint main(void) \{ return f(1) + f(2) * 10 + f(3) * 100 + f(4) * 1000 - 2211; \}\n")
        has_text(t, paired, "        if (_cond == 1 || _cond == 2) \{\n            r = 1\n            break\n")
        t |> equal(run_tier(converted_path("cross_label_shared"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
    }
}

// P7.0c2: `switch_dispatch` `goto`, a dense switch's jump table, against the default chain
def p7_goto_dispatch_fixtures(t : T?) {
    t |> run("switch_dispatch goto: a dense switch jumps to its case past a bounds guard, its labels below the function's, an else after every case; an open one takes its own table; the rest keep their forms") @(t : T?) {
        let source = fread(path_join(FIXTURES, "p7_goto_dispatch.c"))
        let text = converts(t, "p7_goto_dispatch", source, "\{\"switch_dispatch\": \"goto\"\}\n")
        // the enum dispatch: the guard to the out-of-range label, the jump, a label per case value
        has_text(t, text, "            var _flag = false\n            if (int(_cond) < 0 || int(_cond) > 9) \{\n                goto label 12\n            \}\n            goto int(_cond) + 2\n            label 2:  // case 0\n            if (_cond == Op.A) \{\n                acc += 1\n                break\n            \}\n")
        // a goto into another case jumps to that label's own das label, no re-dispatch, no sentinel
        has_text(t, text, "                acc -= 4\n                _goto = 1\n                goto label 13\n")
        has_text(t, text, "            _flag ||= _cond == Op.F\n            label 13:  // shared\n            _flag ||= _goto == 1  // shared\n")
        let run_at = text |> find("def private p7_goto_dispatch__run(")
        let restart = text |> find("re-dispatch", run_at)
        t |> success(run_at >= 0 && (restart < 0 || restart > text |> find("\n\}\n", run_at)), text)
        // a value no case holds lands at default with the out-of-range ones
        has_text(t, text, "            label 10:  // no case 8\n            label 12:  // default\n")
        // an int condition jumps by itself, a switch without default to its end
        has_text(t, text, "    let _cond = x\n    while (true) \{\n        if (_cond < 3 || _cond > 11) \{\n            goto label 10\n        \}\n        goto _cond - 2\n")
        has_text(t, text, "        label 10:  // no case: switch end\n        break\n")
        // an unsigned one compares in its type and jumps by its int value
        has_text(t, text, "        if (_cond < 1u || _cond > 8u) \{\n            goto label 9\n        \}\n        goto int(_cond)\n")
        // an inner switch's labels below the outer one's
        has_text(t, text, "        goto _cond + 10\n")
        has_text(t, text, "                goto _cond2 + 1\n")
        // an open switch beside a jump table in a function without C labels numbers after the table
        has_text(t, text, "        label 9:  // no case: switch end\n        break\n")
        has_text(t, text, "    label 10:  // case 0\n    label 15:  // do\n")
        // sparse, falling through, under 8 values, past int and Duff's device keep their forms
        has_text(t, text, "        case(2) \{\n            return 3\n")
        // a label that does not open its case: the branch before it ends in an `else` too
        has_text(t, text, "            r += 1\n            break\n        \}\n        label 11:  // mid\n        _flag ||= _goto == 1  // mid\n")
        // a C label numbers above the table's labels and their goto-target slot, and a goto out of
        // the dispatch loop reaches it
        has_text(t, text, "    label 1:  // again\n")
        has_text(t, text, "            _goto = 1\n            goto label 11\n")
        has_text(t, text, "            if (n < 3) \{\n                goto label 1\n")
        // a switch a goto from another case re-dispatches that the table refuses is spelled open
        // (P7.0t), Duff's device and a switch a goto enters take their own table
        has_text(t, text, "    \} elif (_cond == 50) \{\n        goto label 4\n")
        has_text(t, text, "    goto _cond + 1\n    label 1:  // case 0\n    label 10:  // do\n")
        for (fn in ["fall", "small", "wide", "wide_low", "sparse_shared"]) {
            let at = text |> find("def private p7_goto_dispatch__{fn}(")
            let end = text |> find("\n\}\n", at)
            let plain = text |> find("goto _cond", at)
            let converted = text |> find("goto int(_cond", at)
            t |> success(at >= 0 && (plain < 0 || plain > end) && (converted < 0 || converted > end), fn)
        }
        let goto_path = converted_path("p7_goto_dispatch")
        for (tier in ["interp", "jit"]) {
            var out : string
            t |> equal(run_tier(goto_path, tier, path_join(work_root, "goto_dispatch_{tier}"), out, CONVERTED_MODULES), 0, "{tier}: {out}")
        }
        let refused <- convert("{FIXTURES}/p7_goto_dispatch.c", path_join(work_root, "goto_dispatch_bad"), "linux", "", "", "", "", "", "jump")
        t |> success(refused.error |> contains("--switch-dispatch is chain, goto or table, not `jump`"), refused.error)
        // a program of several files takes the option to every file
        let cases = join([for (v in range(8)); "case {v}: return {v + 1};"], " ")
        let first = written_source("goto_dispatch_two", "two_main", "int pick(int x);\nstatic int local(int x) \{ switch (x) \{ {cases} \} return 0; \}\nint main(void) \{ return pick(3) + local(4) == 9 ? 0 : 1; \}\n", "")
        let second = written_source("goto_dispatch_two", "two_pick", "int pick(int x) \{ switch (x) \{ {cases} \} return 0; \}\n", "")
        let two <- convert_program([first, second], path_join(work_root, "goto_dispatch_two_out"), "linux", "", "", "", "", "main", "single", false, "", "goto")
        t |> equal(two.ok, true, two.error)
        t |> equal(length(split(two.das_text, "goto _cond + 1\n")) - 1, 2, two.das_text)
        // the default: no jump table
        let chain = converts(t, "goto_dispatch_chain", source)
        t |> equal(chain |> find("goto _cond") >= 0 || chain |> find("goto int(_cond") >= 0, false, chain)
        var out : string
        t |> equal(run_tier(converted_path("goto_dispatch_chain"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
    }
    p7_empty_case_fixtures(t)
}

// P7.0c3: the value a re-dispatch stores into the condition, so a case tests its value alone
def p7_restart_sentinel_fixtures(t : T?) {
    t |> run("a re-dispatch stores a value no case holds into the condition, so a case tests its value alone and the case the goto left never matches again") @(t : T?) {
        // the goto's own case would match the unchanged condition and loop forever
        let left = converts(t, "restart_sentinel", "int f(int x) \{ int r = 0; switch (x) \{ case 1: r += 1; goto L; case 2: r += 10; L: r += 100; break; default: r += 1000; \} return r; \}\nint main(void) \{ return f(1) - 101 + f(2) - 110 + f(3) - 1000; \}\n")
        has_text(t, left, "    var _cond = x\n    var _goto = 0\n")
        has_text(t, left, "        if (_cond == 1) \{\n            r += 1\n            _goto = 1\n            _cond = 0\n            goto label 2\n")
        has_text(t, left, "        _flag ||= _cond == 2\n        if (_flag) \{\n            r += 10\n        \}\n        _flag ||= _goto == 1  // L\n")
        has_text(t, left, "        if (_goto == 0 && !(_cond == 1 || _cond == 2)) \{\n")
        var out : string
        t |> equal(run_tier(converted_path("restart_sentinel"), "interp", work_root, out, CONVERTED_MODULES, 60.0), 0, out)
        // no value below the smallest case in the type: one above the largest
        let above = converts(t, "restart_sentinel_above", "int f(unsigned x) \{ int r = 0; switch (x) \{ case 0: r += 1; goto L; case 1: L: r += 100; break; \} return r; \}\nint main(void) \{ return f(0) - 101 + f(1) - 100 + f(2); \}\n")
        has_text(t, above, "            _cond = 2u\n            goto label 2\n")
        t |> equal(run_tier(converted_path("restart_sentinel_above"), "interp", work_root, out, CONVERTED_MODULES, 60.0), 0, out)
        // the cases span the type: every case test keeps the pending goto's test
        let span = converts(t, "restart_sentinel_span", "int f(int x) \{ int r = 0; switch (x) \{ case -2147483647 - 1: r += 1; goto L; case 2147483647: L: r += 100; break; \} return r; \}\nint main(void) \{ return f(-2147483647 - 1) - 101 + f(2147483647) - 100 + f(0); \}\n")
        has_text(t, span, "    let _cond = x\n")
        has_text(t, span, "        if (_goto == 0 && _cond == -2147483647 - 1) \{\n")
        has_text(t, span, "            _goto = 1\n            goto label 2\n")
        t |> equal(run_tier(converted_path("restart_sentinel_span"), "interp", work_root, out, CONVERTED_MODULES, 60.0), 0, out)
        // an unsigned condition whose cases reach both of its ends keeps the old form
        let uspan = converts(t, "restart_sentinel_uspan", "int f(unsigned x) \{ int r = 0; switch (x) \{ case 0: r += 1; goto L; case 4294967295u: L: r += 100; break; \} return r; \}\nint main(void) \{ return f(0) - 101 + f(4294967295u) - 100 + f(7); \}\n")
        has_text(t, uspan, "    let _cond = x\n")
        has_text(t, uspan, "        if (_goto == 0 && _cond == 0u) \{\n")
        t |> equal(run_tier(converted_path("restart_sentinel_uspan"), "interp", work_root, out, CONVERTED_MODULES, 60.0), 0, out)
        // a 64-bit condition's sentinel below its smallest case
        let wide = converts(t, "restart_sentinel_wide", "int f(long long x) \{ int r = 0; switch (x) \{ case 0: r += 1; goto L; case 5: L: r += 100; break; \} return r; \}\nint main(void) \{ return f(0) - 101 + f(5) - 100; \}\n")
        has_text(t, wide, "            _cond = -1l\n")
        t |> equal(run_tier(converted_path("restart_sentinel_wide"), "interp", work_root, out, CONVERTED_MODULES, 60.0), 0, out)
        // an enum's sentinel at `int`'s smallest value is spelled so daslang reads it as an `int`
        let low_enum = converts(t, "restart_sentinel_enum_min", "enum E \{ LO = -2147483647, HI = 3 \};\nint f(enum E e) \{ int r = 0; switch (e) \{ case LO: r += 1; goto L; case HI: L: r += 100; break; \} return r; \}\nint main(void) \{ return f(LO) - 101 + f(HI) - 100; \}\n")
        has_text(t, low_enum, "_cond = enum_from_int(type<E>, -2147483647 - 1)\n")
        t |> equal(run_tier(converted_path("restart_sentinel_enum_min"), "interp", work_root, out, CONVERTED_MODULES, 60.0), 0, out)
    }
}

// the shapes P5.1's review found: each against the native build, or refused with the construct named
def p5_lua_review_fixtures(t : T?) {
    t |> run("P5.1's review shapes: re-dispatch by a goto variable, stream names a program binds, a program's stdout buffer, signal, folded labels, libc records") @(t : T?) {
        var text : string
        check_fixture(t, "p5_lua_review", text)
        // the condition is no stand-in for a label: the goto variable selects it, 0 while none is pending
        has_text(t, text, "    var _cond = x\n    var _goto = 0\n    while (true) \{\n        label 2:  // re-dispatch\n        var _flag = false\n        if (_cond == 1) \{\n")
        has_text(t, text, "        if (_goto == 0 && !(_cond == 1 || _cond == 2)) \{\n")
        // a goto to such a label from its own case re-dispatches too
        has_text(t, text, "            if (_t0 > 0) \{\n                _goto = 1\n                _cond = 0\n                goto label 2\n")
        // a parameter and a local named like a standard stream are the program's
        has_text(t, text, "    while (stdin[n] != 0) \{\n")
        has_text(t, text, "    var stderr : uint8? = cstr(\"hello\")\n")
        has_text(t, text, "int(stderr[1])")
        // setvbuf takes c_exit, which flushes the streams while the program's buffer lives
        has_text(t, text, "require c_runtime/c_exit\n")
        // a label before a statement the optimizer folds stands bare
        has_text(t, text, "        label 1:  // L\n        if (DEBUG != 0) \{\n")
        // a program record holding `struct tm`
        has_text(t, text, "struct stamped \{\n    k : int\n    t : tm\n\}\n")
        has_text(t, text, "    var after : tm? = g + 1\n")
        // errno alone is a crt use: the function takes [c_function]
        has_text(t, text, "[c_function]\ndef private p5_lua_review__errno_now : int \{\n")
        // a label after a declaration the switch carries splits its group
        has_text(t, text, "    var k : int\n    var _goto = 0\n")
        has_text(t, text, "        _flag ||= _goto == 1  // L\n        if (_flag) \{\n            _goto = 0\n            k = 7\n")
        // <math.h> beyond das math goes through the crt
        for (name in ["modf", "nextafter", "hypot", "cbrt", "expm1", "log1p", "copysign", "remainder", "trunc", "round", "erf", "erfc", "tgamma", "lgamma", "fma"]) {
            has_text(t, text, "crt::{name}(")
        }
    }
    t |> run("the dumper's joins: a location after a range's end in another file, a header's declaration at a main-file offset, offsetof under a designator, libc records reached whole, attributed locals") @(t : T?) {
        // the literal's range follows the declaration's `range.end` in the header, which clang
        // writes once: the enum reference joins only when the replay moved to that file
        let tail_c = written_source("range_end", "main", "enum hue \{ RED = 4 \};\nint off =\n#include \"tail.h\"\n;\nint main(void) \{ return off - 4; \}\n", "")
        fwrite(path_join(path_join(work_root, "range_end"), "tail.h"), "RED\n")
        // the header's enum at the main file's byte offsets: the key holds the file
        let same_c = written_source("same_offsets", "main", "enum aaaa \{ AAAA = 9 \};\n#include \"same.h\"\nint main(void) \{ enum aaaa x = AAAA; enum bbbb y = BBBB; return x * 10 + y - 95; \}\n", "")
        fwrite(path_join(path_join(work_root, "same_offsets"), "same.h"), "enum bbbb \{ BBBB = 5 \};\n")
        for (c_path in [tail_c, same_c]) {
            let res <- convert(c_path, path_join(dir_name(c_path), "out"), "linux")
            t |> equal(res.ok, true, res.error)
            var out : string
            t |> equal(run_tier(res.das_path, "interp", work_root, out, CONVERTED_MODULES), 0, out)
        }
        let shapes <- [
            ("designated_offsetof", "#include <stddef.h>\nstruct s \{ int a; int b; \};\nstruct d \{ int first; int second; \};\n#define DESC \{ .second = offsetof(struct s, b) \}\nint main(void) \{ struct d x = DESC; struct d y = \{ .first = offsetof(struct s, b), .second = 1 \}; return x.second + x.first + y.first + y.second - 9; \}\n"),
            ("libc_array_whole", "#include <time.h>\nint main(void) \{ struct tm a[2]; return sizeof a < 72; \}\n"),
            ("libc_array_field", "#include <time.h>\nstruct hold \{ struct tm a[2]; \};\nint main(void) \{ struct hold h; return (int) sizeof(h) != 112; \}\n"),
            ("attributed_locals", "int main(void) \{ int x __attribute__((unused)) = 1; static int y __attribute__((unused)) = 2; return x + y - 3; \}\n")
        ]
        for (shape in shapes) {
            converts(t, shape._0, shape._1)
            var out : string
            t |> equal(run_tier(converted_path(shape._0), "interp", work_root, out, CONVERTED_MODULES), 0, "{shape._0}: {out}")
        }
    }
    t |> run("records of a header outside the program root (a folder of `include_dirs`): one with an anonymous union under a reserved tag, one reached by its members, laid out with the program's") @(t : T?) {
        let headers = path_join(work_root, "external_headers")
        mkdir(headers)
        fwrite(path_join(headers, "ext.h"), "typedef struct \{ int __count; union \{ unsigned int __wch; char __wchb[4]; \} __value; \} __mbstate_t;\ntypedef __mbstate_t mbstate_t;\ntypedef struct \{ int quot; int rem; \} div_t;\n")
        let text = converts(t, "external_records", "#include <ext.h>\nint printf(const char *, ...);\nint main(void) \{ mbstate_t st; st.__count = 2; st.__value.__wch = 7u; div_t dv; dv.quot = 3; dv.rem = 1; printf(\"%d %d %d %d %d\\n\", (int) sizeof st, st.__count, (int) st.__value.__wchb[0], dv.quot, dv.rem); return 0; \}\n", "\{\"include_dirs\": [\"{headers}\"]\}\n")
        has_text(t, text, "    var st : _c___mbstate_t\n")
        var out : string
        t |> equal(run_tier(converted_path("external_records"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
        t |> equal(out, "8 2 7 3 1\n")
    }
    p5_lua_review_refusals(t)
    p5_lua_review_dumper(t)
}

// `source`, a program whose `main` returns 0 when a case group holding a plain label and a goto
// that leaves it computes C's value, converted with the switch re-dispatched and run under the
// interpreter and the JIT; the earlier daslang lost such a goto, and the emitter refused the shape
def labelled_group_runs(t : T?; name, source : string) {
    let text = converts(t, name, source)
    has_text(t, text, "re-dispatch")
    for (tier in ["interp", "jit"]) {
        var out : string
        let rc = run_tier(converted_path(name), tier, path_join(work_root, "{name}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, "{name} {tier}: {out}")
    }
}

// the review shapes P5.1's conversion refuses, each naming the construct
def p5_lua_review_refusals(t : T?) {
    t |> run("a case group of a re-dispatched switch holding a plain label and a goto that leaves the group is lowered, and runs native-equal under the interpreter and the JIT (F60, F63 fixed upstream, P8.10)") @(t : T?) {
        labelled_group_runs(t, "labelled_loop_group", "int f(int c, int n) \{ int r = 0; switch (c) \{ case 1: while (n > 0) \{ top: r += 1; n--; if (n == 3) goto top; if (n == 1) goto dflt; \} r += 100; break; default: dflt: r += 1000; break; \} return r; \}\nint main(void) \{ return f(1, 5) - 1004; \}\n")
        labelled_group_runs(t, "labelled_block_group", "int f(int c, int n) \{ int r = 0; switch (c) \{ case 1: a: r += 1; if (n-- > 0) goto a; goto dflt; case 2: r += 50; break; default: dflt: r += 1000; break; \} return r; \}\nint main(void) \{ return f(1, 2) - 1003; \}\n")
        labelled_group_runs(t, "labelled_group_outward", "int f(int c) \{ int r = 0; init: r++; switch (c) \{ case 1: goto dflt; case 2: a: r += 10; if (r < 30) goto a; c = 3; goto init; default: dflt: r += 100; \} return r; \}\nint main(void) \{ return f(2) - 132; \}\n")
    }
    t |> run("two offsetofs in one macro expansion in a designated list pair by their places in the object, the dump's order; one in an array dimension, which the dump holds no node of, leaves the other paired") @(t : T?) {
        let head = "#include <stddef.h>\nstruct s \{ int a; char pad[20]; int b; int c; \};\n#define OFF(f) offsetof(struct s, f)\n"
        let dimension = converts(t, "offsetof_dimension", head + "#define TWO char buf[OFF(b)]; int v = OFF(c);\nint main(void) \{ TWO return (int) sizeof(buf) + v - 52; \}\n")
        var dim_out : string
        t |> equal(run_tier(converted_path("offsetof_dimension"), "interp", work_root, dim_out, CONVERTED_MODULES), 0, dim_out)
        let designators = converts(t, "offsetof_designators", head + "struct desc \{ int first; int second; \};\n#define DESC \{ .second = OFF(c), .first = OFF(a) \}\nint main(void) \{ struct desc d = DESC; return d.first * 100 + d.second - 28; \}\n")
        var designators_out : string
        t |> equal(run_tier(converted_path("offsetof_designators"), "interp", work_root, designators_out, CONVERTED_MODULES), 0, designators_out)
        // alike offsetofs pair either way
        let alike = converts(t, "offsetof_alike", head + "#define SAME \{ OFF(c), OFF(c) \}\nint main(void) \{ int v[2] = SAME; return v[0] + v[1] - 56; \}\n")
        var out : string
        t |> equal(run_tier(converted_path("offsetof_alike"), "interp", work_root, out, CONVERTED_MODULES), 0, out)
    }
    t |> run("a C name das reserves that renames onto another identifier of the program fails closed, naming both") @(t : T?) {
        rejects(t, "reserved_underscores", "int __h;\nstatic int f5(int v) \{ int _c___h = v; __h = 3; return _c___h + __h; \}\nint main(void) \{ return f5(5) - 8; \}\n", "C names `__h` and `_c___h` are both `_c___h` in das")
        rejects(t, "reserved_keyword", "int let;\nstatic int f5(int v) \{ int _c_let = v; let = 3; return _c_let + let; \}\nint main(void) \{ return f5(5) - 8; \}\n", "C names `let` and `_c_let` are both `_c_let` in das")
        // `c_label_end` is a program's own name since the module spells no label statement (P8.10)
        let text = converts(t, "own_label_end", "int c_label_end(void) \{ return 1; \}\nint main(void) \{ return c_label_end() - 1; \}\n")
        has_text(t, text, "def c_label_end : int \{\n    return 1\n\}\n")
    }
}

// the review shapes of the msvc `long`, the dumper's file policy and its joins
def p5_lua_review_dumper(t : T?) {
    t |> run("msvc's 32-bit `long`: strtol, strtoul, atol and ftell range at 32 bits with ERANGE, never wrap") @(t : T?) {
        // msvc's headers are not on this host: the prototypes spell what <stdlib.h> declares, and
        // `errno` is reached as glibc spells it
        let c_path = written_source("converted", "msvc_long_range", "long strtol(const char *, char **, int);\nunsigned long strtoul(const char *, char **, int);\nlong atol(const char *);\nint *__errno_location(void);\nint printf(const char *, ...);\nint main(void) \{\n    *__errno_location() = 0;\n    long a = strtol(\"3000000000\", 0, 10);\n    int ea = *__errno_location();\n    unsigned long b = strtoul(\"4294967296\", 0, 10);\n    unsigned long c = strtoul(\"-1\", 0, 10);\n    long d = atol(\"3000000000\");\n    long e = strtol(\"-3000000000\", 0, 10);\n    printf(\"%ld %lu %lu %ld %ld %d\\n\", a, b, c, d, e, ea);\n    return 0;\n\}\n", "")
        let res <- convert(c_path, path_join(path_join(work_root, "converted"), "msvc_long_range"), "msvc")
        t |> equal(res.ok, true, res.error)
        has_text(t, res.das_text, "let a : int = crt::c_strtol32(")
        has_text(t, res.das_text, "let b : uint = crt::c_strtoul32(")
        has_text(t, res.das_text, "let d : int = crt::c_atol32(")
        var out : string
        t |> equal(run_tier(res.das_path, "interp", work_root, out, CONVERTED_MODULES), 0, out)
        // C11 7.22.1.4p8 at a 32-bit `long`, ERANGE 34
        t |> equal(out |> find("2147483647 4294967295 4294967295 2147483647 -2147483648 34\n") >= 0, true, out)
    }
}

// P7.0: the range rewrite of a canonical `for` and the loops it leaves alone, the increment as the
// body's last statement, `x = x op y` as `x op= y`, and C's wrapping signed sum
def p7_fixtures(t : T?) {
    t |> run("canonical counting loops are range loops; the rest keep the while forms; x = x op y is x op= y; a wrapping sum is the plain one") @(t : T?) {
        var text : string
        check_fixture(t, "p7_loops", text)
        has_text(t, text, "    for (i in range(n)) \{\n        total += i\n    \}\n")
        has_text(t, text, "    for (i in range(2, n + 3)) \{\n        if (i == 3) \{\n            continue\n")
        has_text(t, text, "    for (k in range64(1l, m)) \{")
        has_text(t, text, "    for (v in urange(u)) \{")
        has_text(t, text, "    for (i in range(n, 2)) \{")
        has_text(t, text, "    for (z in urange64(uint64(u))) \{")
        // each loop of `kept` keeps the while form: the body writes the counter or the bound, the
        // bound is a global, the test is not `<`, the step not one, the counter not declared, an
        // address taken; so does each but the last of `bounds`: the bound reads the counter, a
        // member, a call. The addresses `kept` takes are its own
        t |> equal(count(text, " in range("), 5, text)
        has_text(t, text, "    for (j in range(b)) \{\n        total += j\n")
        has_text(t, text, "        while (i < n - i) \{")
        has_text(t, text, "        while (i < b.n) \{")
        has_text(t, text, "        while (i < p7_loops__lim()) \{")
        // a start with an effect hoists into a block of its own before the loop
        has_text(t, text, "    \{\n        let _t0 = j\n        j++\n        for (i in range(_t0, n)) \{\n")
        has_text(t, text, "        while (j < p7_loops__limit) \{\n            total += j\n            j++\n")
        has_text(t, text, "        while (j <= n) \{")
        has_text(t, text, "            total += p7_loops__bump(addr(j))\n            j++\n")
        // a body with no `continue` takes the increment last, `break` and `return` skipping it
        has_text(t, text, "        if (j == 7) \{\n            break\n        \}\n        total += j\n        j++\n")
        has_text(t, text, "        if (j == 3) \{\n            return total + j * 1000\n        \}\n        total += j\n        j++\n")
        // a body ending in the jump never reaches the increment, which is then not spelled
        has_text(t, text, "        total += 5\n        break\n")
        has_text(t, text, "        total += 7\n        goto label 1\n")
        has_text(t, text, "        total += j\n        return total * 10 + j\n")
        has_text(t, text, "            return 2000 + j\n        \}\n    \}\n    return j\n")
        // a `continue` of a nested loop is not the outer loop's: the outer takes the increment last
        has_text(t, text, "        total += j\n        j++\n    \}\n    // both counters read after\n    return total + j * 100 + k\n")
        t |> equal(count(text, "finally"), 1, text)
        has_text(t, text, "    x += n\n    x -= 2\n    x *= 3\n    x &= 255\n    x |= 256\n    x ^= 1\n    y *= 5l\n    u += 3u\n    d *= 4.0lf\n")
        has_text(t, text, "    a.sum += x\n    a.cells[1] += 7\n    a.mean += d\n")
        has_text(t, text, "    c = uint8(int(c) + 1)\n    // the variable on the right\n    x = n + x\n    // not one of the six\n    x = x / 2\n")
        // an effect on the right keeps the plain store, its step made once
        has_text(t, text, "    let _t0 = z\n    z++\n    x = x + _t0\n")
        has_text(t, text, "    *pz += 4\n")
        // a truth value is the int C adds; the right side is spelled once
        has_text(t, text, "    x += int_of(a < b)\n    x |= int_of(a == 0)\n    x *= int_of(a != 0 && b != 0)\n    d += double(int_of(a > b))\n    var _cl0 : int[2] = fixed_array(7, 8)\n    x += *addr(_cl0[0])\n")
        t |> equal(text |> find("_cl1") < 0, true, text)
        // a bitfield and a `[c_union]` member take `op=` too (F52 fixed); a bitfield computing wider keeps the plain store
        has_text(t, text, "    p[2].bf.b = uint(int(p[2].bf.b) + 3)\n    p[2].bf.c += 3u\n")
        has_text(t, text, "    pu[1].i += 5\n")
        has_text(t, text, "    let s : int = a + b\n    let t : int = a - b\n    let w : int64 = p + q\n    let m : uint = uint(a) * uint(b)\n")
        has_text(t, text, "    cur += b\n")
        // a small integer's sum is no wrapping pair; a truth value in one is the int
        has_text(t, text, "    let ss : int16 = int16(int(s1) + int(s2))\n")
        has_text(t, text, "    let cs : uint8 = uint8(int(c1) + int(c2))\n")
        has_text(t, text, "    let tw : int = int_of(a < b) + b\n    let tw2 : int = b - int_of(a == 0)\n")
    }
    t |> run("under `--loops while` no loop is a range loop, and the program prints the same") @(t : T?) {
        var text : string
        check_fixture(t, "p7_loops", text, "", "while")
        t |> equal(text |> find(" in range") < 0 && text |> find(" in urange") < 0, true, text)
        has_text(t, text, "        var i : int = 0\n        while (i < n) \{\n            total += i\n            i++\n")
    }
    t |> run("the sidecar's `loops` while keeps the while form; the option overrides it") @(t : T?) {
        let source = "int printf(const char *, ...);\nint main(void) \{ int s = 0; for (int i = 0; i < 4; i++) s += i; printf(\"%d\\n\", s); return 0; \}\n"
        let kept = converts(t, "loops_sidecar", source, "\{\"loops\": \"while\"\}\n")
        t |> success(!(kept |> contains(" in range(")), kept)
        let c_path = path_join(path_join(work_root, "converted"), "loops_sidecar.c")
        let res <- convert(c_path, path_join(work_root, "loops_sidecar_range"), "linux", "", "", "", "range")
        t |> equal(res.ok, true, res.error)
        t |> success(res.das_text |> contains("for (i in range(4)) \{"), res.das_text)
        let refused <- convert(c_path, path_join(work_root, "loops_sidecar_for"), "linux", "", "", "", "for")
        t |> equal(refused.ok, false, refused.das_text)
        t |> success(refused.error |> contains("--loops is range or while, not `for`"), refused.error)
    }
    p7_fused_loop_fixtures(t)
    p7_fused_loop_while_fixtures(t)
}

// P7.0d: C's wrapping arithmetic through the unsigned twin with a narrower operand or `* & | ^`
def p7_wrap_fixtures(t : T?) {
    t |> run("lua's intop folds: a narrower operand widened in the signed type, * & | ^ beside + -, the compound store") @(t : T?) {
        var text : string
        check_fixture(t, "p7_wrap", text)
        has_text(t, text, "    acc += int64(imm)\n    acc ^= p7_wrap__regs[0] * int64(3)\n")
        has_text(t, text, "    let p : int64 = p7_wrap__regs[2] * p7_wrap__regs[2]\n")
        has_text(t, text, "    let q : int64 = p - int64(u) + (p7_wrap__regs[1] & int64(s)) + (int64(c) | int64(1))\n")
        // an operand already unsigned is no wrap pair: the casts stay
        has_text(t, text, "    let x : int = int(uint(imm) * 2654435761u) + int(uint(s) + 3u)\n")
        t |> equal(text |> find("int64(uint64(") < 0, true, text)
    }
}

// the fused loops under `--loops while`
def p7_fused_loop_while_fixtures(t : T?) {
    t |> run("fused loops under `--loops while`: no range loop, every `do` the first-pass flag") @(t : T?) {
        var text : string
        check_fixture(t, "p7_fused_loops", text, "", "while")
        t |> equal(text |> find(" in range(") < 0 && text |> find(" in urange64(") < 0, true, text)
        has_text(t, text, "    var _first = true\n    while (true) \{\n        if (!_first) \{\n            n--\n")
        has_text(t, text, "    var _first3 = true\n    while (_first3 || 0 != 0) \{\n")
    }
}

// the fused loops of P7.0s: the C89 range loop, the bottom-tested `do`, the count-down range,
// each exclusion, and none of them under `--loops while`
def p7_fused_loop_fixtures(t : T?) {
    t |> run("fused loops: a C89 counter dead after its loop counts in a range, `do` tests at the bottom, `do while (count--)` is a range over count + 1") @(t : T?) {
        var text : string
        check_fixture(t, "p7_fused_loops", text)
        // every reference in counted loops: the declaration goes, the loops count in the C name,
        // a loop after the last one that names `j` only inside its body included
        has_text(t, text, "def c89_only(n : int) : int \{\n    var total : int = 0\n    for (i in range(n)) \{\n        for (j in range(2, n)) \{\n")
        has_text(t, text, "    for (i in range(2)) \{\n        for (j in range(2)) \{\n")
        // dead after the loop but read elsewhere: a free name (`i2`, the global `i1` taken), the
        // declaration stays
        has_text(t, text, "    for (_c_block1 in range(n)) \{\n        total += _c_block1\n")
        has_text(t, text, "    var i : int = sink(n)\n    var total : int = i\n    for (i2 in range(n)) \{\n        total += i2\n")
        // read after, address taken, a goto out, the next pass reads, a `do` left early by its
        // `break`, a switch's `continue`, an `if` arm: the loop keeps its `while` form
        has_text(t, text, "        i = 0\n        var _f = false\n")
        has_text(t, text, "    while (i < n) \{\n        t += *p\n")
        has_text(t, text, "    while (i < n) \{\n        if (a[i] == 2) \{\n")
        has_text(t, text, "        t += i\n        i = 0\n        while (i < n) \{\n            t++\n            i++\n        \}\n    \}\n")
        has_text(t, text, "    while (i < n) \{\n        t++\n        i++\n    \}\n    while (true) \{\n        if (t > 2) \{\n")
        has_text(t, text, "        \}\n        c_switch(k) \{\n            case(0) \{\n                continue\n")
        has_text(t, text, "    while (i < n) \{\n        t += 2\n")
        // a later `do` or `while` whose `continue` skips the store, a volatile counter, an enclosing
        // loop's test or step reading it, a loop under a case label followed by `break`: `while`
        has_text(t, text, "def do_continue(n : int; x : int) : int \{\n    var i : int = 0\n    i = 0\n    while (i < n) \{\n")
        has_text(t, text, "def while_continue(n : int; x : int) : int \{\n    var i : int = 0\n    var k : int = 0\n    i = 0\n    while (i < n) \{\n")
        has_text(t, text, "    c_volatile_store(i, 0)\n    while (c_volatile_load(i) < n) \{\n")
        has_text(t, text, "    while (k < 3 + i) \{\n        i = 0\n        while (i < n) \{\n")
        has_text(t, text, "    k += i + 2\n")
        has_text(t, text, "        case(1) \{\n            i = 0\n            while (i < n) \{\n")
        // a `break` or `continue` in a statement that never names the counter, a body that writes
        // it, two declarations of the name, a later loop's first pass or a later `do`'s test
        // reading it, a store that reads it or a compound one, Duff's device: `while`
        has_text(t, text, "        if (k == 1) \{\n            break\n        \}\n        i = 0\n    \}\n    return i * 100 + t\n")
        has_text(t, text, "        while (i < n) \{\n            t++\n            i++\n        \}\n        if (k == 1) \{\n            continue\n")
        has_text(t, text, "        if (i == 1) \{\n            i++\n")
        has_text(t, text, "    \{\n        var i : int\n        i = 1\n        while (i < n) \{\n")
        has_text(t, text, "        t++\n        i++\n    \}\n    while (k < 2) \{\n        t += i\n")
        has_text(t, text, "    \}\n    c_do_while(k < i) \{\n        k++\n    \}\n")
        has_text(t, text, "def self_store(n : int) : int \{\n    var i : int = 0\n    i = 0\n    while (i < n) \{\n")
        has_text(t, text, "def compound_store(n : int) : int \{\n    var i : int = 0\n    i = 0\n    while (i < n) \{\n")
        has_text(t, text, "    var i : int = 0\n    var t : int = 0\n    let _cond = c\n    if (_cond == 0) \{\n        goto label 2\n")
        // an initializer with an effect or a switch's carried declaration stays: a free name;
        // a global `i1` is skipped, and each loop of the counter takes the same free name
        has_text(t, text, "    var i : int = sink(9)\n    var t : int = 0\n    for (i2 in range(n)) \{\n")
        has_text(t, text, "        case(1) \{\n            for (i2 in range(n)) \{\n                t += i2\n")
        has_text(t, text, "    for (i2 in range(n)) \{\n        t += i2\n    \}\n    for (i2 in range(2, n)) \{\n")
        // count-down kept: a volatile count, a 64-bit count
        has_text(t, text, "        let _t0 = c_volatile_load(v)\n")
        has_text(t, text, "        t += 10\n        let _t1 = w\n")
        // count-down kept: a cast on the test, the address taken, a goto in the function
        has_text(t, text, "        n--\n        if (uint8(_t0) == 0) \{\n")
        has_text(t, text, "        t += 2\n        let _t0 = m\n")
        has_text(t, text, "        t += 3\n        let _t0 = g\n")
        // `do while (0)` with a `continue` is `c_do_while (false)`, with a `return` the loop
        has_text(t, text, "    c_do_while(false) \{\n        t++\n        if (n > 1) \{\n            continue\n")
        has_text(t, text, "            return t\n        \}\n        t++\n        break\n    \}\n")
        // `do`: the test at the bottom, `c_do_while` with a `continue`, `while (0)` a block, a body
        // that always leaves no test, a condition's effects before the test
        has_text(t, text, "    while (true) \{\n        t += n\n        n--\n        if (!(n > 0)) \{\n            break\n")
        has_text(t, text, "    c_do_while(k < 4) \{\n        k++\n        if (k == 2) \{\n            continue\n")
        has_text(t, text, "    \{\n        i = 7\n    \}\n")
        has_text(t, text, "    \{\n        t++\n    \}\n")
        has_text(t, text, "    while (true) \{\n        n--\n        break\n    \}\n")
        has_text(t, text, "        t += 100\n        break\n    \}\n")
        has_text(t, text, "        k--\n        if (!(sink(k) > 1)) \{\n")
        // `count--`: from any start and unsigned, the exact pass count; kept when read after or
        // named in the body
        has_text(t, text, "    for (_t0 in urange64(uint64(uint(count)) + 1ul)) \{\n        t++\n")
        has_text(t, text, "    for (_t1 in urange64(uint64(uint(count)) + 1ul)) \{\n        guard++\n")
        has_text(t, text, "    for (_t2 in urange64(uint64(u) + 1ul)) \{\n")
        has_text(t, text, "        let _t3 = kept\n")
        has_text(t, text, "        let _t4 = named\n")
    }
}

// P7.0f: the address of a member at offset 0 is `addr(...)` by default and its record's pointer
// reinterpreted under `first_member` `reinterpret`; an address no offset proves keeps `addr(...)`
def p7_first_member_fixtures(t : T?) {
    t |> run("by default the address of a first member, a union member or a decayed array member is `addr(...)`") @(t : T?) {
        var text : string
        check_fixture(t, "p7_first_member", text)
        has_text(t, text, "    return addr((base + a).val)\n")
        has_text(t, text, "    return addr(reinterpret<GCUnion?>(o).h)\n")
        has_text(t, text, "    return addr(reinterpret<Cell?>(ip).i)\n")
        has_text(t, text, "    return addr(p[i].a)\n")
        has_text(t, text, "    return addr(r.cells[0])\n")
        has_text(t, text, "    var all : int[4]? = addr(rp.cells)\n")
        t |> equal(text |> find("reinterpret<int?>(") < 0, true, text)
    }
    t |> run("under `--first-member reinterpret` the record's pointer is reinterpreted, and the program prints the same") @(t : T?) {
        var text : string
        check_fixture(t, "p7_first_member", text, "", "", "reinterpret")
        // an arrow member, a union's member under its pointer cast, a pointer of the member's type as it is
        has_text(t, text, "    return reinterpret<TValue?>(base + a)\n")
        has_text(t, text, "    return reinterpret<Table?>(o)\n")
        has_text(t, text, "def private p7_first_member__as_cell(var ip : int?) : int? \{\n    return ip\n")
        // nested first members through `p->` and `(*p).`, a subscripted pointer, an array's decay and address
        has_text(t, text, "def private p7_first_member__nested(var p : Outer?) : int? \{\n    return reinterpret<int?>(p)\n")
        has_text(t, text, "def private p7_first_member__deref_first(var p : Outer?) : int? \{\n    return reinterpret<int?>(p)\n")
        has_text(t, text, "    return reinterpret<Inner?>(p + i)\n")
        has_text(t, text, "def private p7_first_member__decayed(var r : Row?) : int? \{\n    return reinterpret<int?>(r)\n")
        has_text(t, text, "    var all : int[4]? = reinterpret<int[4]?>(rp)\n")
        // a `const` and a volatile member take the pointer type das spells for them
        has_text(t, text, "def private p7_first_member__constant(var f : Fixed?) : int? \{\n    return reinterpret<int?>(f)\n")
        has_text(t, text, "def private p7_first_member__ticking(var t : Ticker?) : int? \{\n    return reinterpret<int?>(t)\n")
        // a later member, a record held by value and an element of an array keep `addr(...)`
        has_text(t, text, "    return addr(p.d)\n")
        has_text(t, text, "    return addr(p.a.c)\n")
        has_text(t, text, "    var kept : int? = addr(held.a.b)\n")
        has_text(t, text, "    var elem : Inner? = addr(outs[1].a)\n")
        // a pointer, a function value, a union and a `char` first member; a stepped subscript's temporary
        has_text(t, text, "def private p7_first_member__link(var p : Node?) : Node ?? \{\n    return reinterpret<Node ??>(p)\n")
        has_text(t, text, "    return reinterpret<function<(a0 : int) : int>?>(o)\n")
        has_text(t, text, "def private p7_first_member__cell_of(var t : Tagged?) : Cell? \{\n    return reinterpret<Cell?>(t)\n")
        has_text(t, text, "def private p7_first_member__byte_of(var m : Mixed?) : uint8? \{\n    return reinterpret<uint8?>(m)\n")
        has_text(t, text, "    let _t0 = k\n    k++\n    var r : int? = reinterpret<int?>(p + _t0)\n")
        // an anonymous union's member past offset 0 keeps `addr(...)`
        has_text(t, text, "    return addr(p._anon1.b)\n")
    }
    t |> run("`first_member` reinterpret leaves a marshal-only record and a member of a marshal-only type to the default") @(t : T?) {
        let disk = "#pragma pack(1)\ntypedef struct Disk \{ int first; char c; \} Disk;\n#pragma pack()\n"
        let sidecar = "\{\"marshal\": [\"Disk\"], \"first_member\": \"reinterpret\"\}\n"
        // a scalar field's address is the record's bytes at its offset, here 0
        let first = converts(t, "first_member_marshal_record", "{disk}int *first_of(Disk *p) \{ return &p->first; \}\nint main(void) \{ return 0; \}\n", sidecar)
        has_text(t, first, "return reinterpret<int?>(p)")
        let holder = "typedef struct Holder \{ Disk d; int n; \} Holder;\nDisk *disk_of(Holder *h) \{ return &h->d; \}\nint main(void) \{ return 0; \}\n"
        rejects(t, "first_member_marshal_field", "{disk}{holder}", "the address of a value of the marshal-only record `Disk`", sidecar)
    }
    t |> run("`--first-member` other than addr or reinterpret is refused naming the option") @(t : T?) {
        let res <- convert("{FIXTURES}/p7_first_member.c", path_join(work_root, "first_member_bad"), "linux", "", "", "", "", "offset")
        t |> equal(res.ok, false, res.das_text)
        t |> success(res.error |> contains("--first-member is addr or reinterpret, not `offset`"), res.error)
    }
}

// P7.0e: a truth test past `__builtin_expect` and an integer widening tests the operand itself
def p7_expect_fixtures(t : T?) {
    t |> run("`l_likely`/`l_unlikely` in a truth test is the comparison inside; a narrowing cast and a hint read as a number stay") @(t : T?) {
        var text : string
        check_fixture(t, "p7_expect", text)
        has_text(t, text, "    if (trap != 0) \{\n        r += 1\n")
        has_text(t, text, "    if (wide != 0l) \{\n")
        has_text(t, text, "    while (n > 0) \{\n")
        has_text(t, text, "r += int(c) == 0 ? 1000 : 0")
        has_text(t, text, "    if (c != 0 && trap != 0) \{\n")
        // a narrowing conversion can turn a value into zero: its test keeps the cast
        has_text(t, text, "    if (uint8(trap) != 0) \{\n")
        t |> equal(text |> find("? 1 : 0) != 0") < 0, true, text)
        // a hint read as a number is its first operand's value
        // read as a number, `l_likely` folds into its def (P9.19)
        has_text(t, text, "def private l_likely(x) => int64(int_of(x != 0))\n")
        has_text(t, text, "    let hint : int64 = 7l\n    let truth : int64 = l_likely(3)\n")
    }
}

// P7.0: volatile access, each kept read and write one `c_volatile_load` or `c_volatile_store`
def p7_volatile_fixtures(t : T?) {
    t |> run("a volatile object is read and written through c_volatile_load and c_volatile_store, on every tier") @(t : T?) {
        var text : string
        check_fixture(t, "p7_volatile", text)
        has_text(t, text, "require c_runtime/c_volatile")
        has_text(t, text, "    return c_volatile_load(p7_volatile__a) + c_volatile_load(p7_volatile__b) + *c_volatile_load(p7_volatile__p) + c_volatile_load(p7_volatile__arr[1]) + c_volatile_load(*q) + c_volatile_load(s.f) + s.g\n")
        has_text(t, text, "    c_volatile_store(p7_volatile__a, c_volatile_load(p7_volatile__a) + 5)\n")
        has_text(t, text, "    c_volatile_store(p7_volatile__vc, uint8(int(c_volatile_load(p7_volatile__vc)) + 10))\n")
        has_text(t, text, "    c_volatile_store(ps.f, c_volatile_load(ps.f) + 1)\n")
        // a discarded volatile read still reads
        has_text(t, text, "    let _t0 = c_volatile_load(p7_volatile__a)\n")
        has_text(t, text, "    c_volatile_store(local, c_volatile_load(h.hook))\n")
        // a pointer steps back as the sum of the negated count, a `_Bool` stores the truth
        has_text(t, text, "    c_volatile_store(p7_volatile__walker, c_volatile_load(p7_volatile__walker) + -1)\n    c_volatile_store(p7_volatile__walker, c_volatile_load(p7_volatile__walker) + -(1))\n")
        has_text(t, text, "    c_volatile_store(p7_volatile__seen, (int(c_volatile_load(p7_volatile__seen) ? 1 : 0) | 1) != 0)\n")
        // the value of an assignment read back is a load
        has_text(t, text, "    c_volatile_store(p7_volatile__a, 4)\n    let u : int = c_volatile_load(p7_volatile__a) + 4\n")
        // a volatile read in a store's target is made once, into a temporary, and both reads of
        // `x = x + y` are made: as many loads as C makes reads
        has_text(t, text, "    let _t0 = c_volatile_load(p7_volatile__vi)\n    p7_volatile__cb[_t0] = uint8(int(p7_volatile__cb[_t0]) + 1)\n")
        has_text(t, text, "    let _t2 = c_volatile_load(p7_volatile__vi)\n    p7_volatile__cb[_t2] = 7u8\n    let a2 : int = int(p7_volatile__cb[_t2])\n")
        has_text(t, text, "    *c_volatile_load(p7_volatile__vbp) = *c_volatile_load(p7_volatile__vbp) + y\n")
        has_text(t, text, "    c_volatile_load(vp).v = c_volatile_load(vp).v + 2\n")
        t |> equal(count(text, "c_volatile_load(p7_volatile__vi)"), 5, text)
        t |> equal(count(text, "c_volatile_load(p7_volatile__vbp)"), 2, text)
        // a used old value is the step's one load
        has_text(t, text, "    let _t3 = c_volatile_load(p7_volatile__va[5])\n    c_volatile_store(p7_volatile__va[5], _t3 + 1)\n    let x : int = _t3\n")
        // a shift computes in the promoted left side; a float and a small integer step
        has_text(t, text, "    c_volatile_store(p7_volatile__vbig, c_volatile_load(p7_volatile__vbig) << int64(n))\n")
        has_text(t, text, "    c_volatile_store(p7_volatile__vd, c_volatile_load(p7_volatile__vd) + 1.0lf)\n    c_volatile_store(p7_volatile__vc, uint8(uint(c_volatile_load(p7_volatile__vc)) + 1))\n")
        // a volatile function pointer whose parameters hold a `*` is kept; a plain one whose
        // parameter is a volatile pointer is not
        has_text(t, text, "    invoke(f, addr(y))\n    let r : int = invoke(c_volatile_load(p7_volatile__hook), null) + invoke(c_volatile_load(p7_volatile__raw), addr(y))\n")
        // a volatile counter or bound keeps the while form
        has_text(t, text, "        while (c_volatile_load(i) < 3) \{")
        has_text(t, text, "        while (i < c_volatile_load(bound)) \{")
        // a plain pointer to a volatile anonymous record is no volatile object; a volatile
        // pointer to one (`struct \{..\} *volatile`) meets the older anonymous-pointer type defect
        // first (P7.0 ledger row) and is covered by the spelling arm below
        has_text(t, text, "    y += c_volatile_load(p7_volatile__pvr.a) + *gret() + vret()\n    p7_volatile__pvr++\n")
        // the C-IR the dumper writes carries the flag, never on a function whose return value is volatile
        let cir = fread(path_join(path_join(work_root, "p7_volatile"), "p7_volatile.cir.json"))
        t |> success(cir |> contains("\"vol\": true"), "no `vol` in the written C-IR")
        let packed = replace(replace(cir, "\n", ""), " ", "")
        for (fn in ["gret", "vret"]) {
            t |> success(!(packed |> contains("\"name\":\"{fn}\",\"vol\":true")), "{fn} marked volatile")
        }
        let want = native("p7_volatile")
        for (tier in ["jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(path_join(path_join(work_root, "p7_volatile"), "p7_volatile.das"), tier, path_join(work_root, "p7_volatile_{tier}"), out, CONVERTED_MODULES)
            t |> equal(rc, want.rc, "{tier}: {out}")
            t |> equal(out |> find(want.out) >= 0, true, "{tier}: {out}")
        }
    }
    t |> run("a type spelling's own volatile is the innermost declarator group's, never a pointee's or a parameter's") @(t : T?) {
        for (spelled in ["volatile int", "int *volatile", "int *volatile[4]", "volatile int[3]", "void (*volatile)(int)", "void (*volatile)(const char *)", "int (*volatile)(struct L *)", "int *(*volatile)(int)", "int (*volatile)[4]", "int ( *volatile)(int *)", "struct (unnamed struct at x.c:3:10) *volatile", "volatile union (unnamed at a.c:1:1)"]) {
            t |> success(own_volatile(spelled), spelled)
        }
        for (spelled in ["volatile int *", "const char *", "void (*)(volatile int)", "void (*)(int *volatile)", "void (int *volatile)", "int (*)[4]", "int (*)(int *volatile)", "volatile struct (unnamed struct at x.c:3:10) *", "volatile int (void)", "int *volatile (void)"]) {
            t |> success(!own_volatile(spelled), spelled)
        }
    }
    t |> run("a volatile `_Bool` step fails closed as the plain one does") @(t : T?) {
        rejects(t, "volatile_bool_step", "static volatile _Bool b;\nint main(void) \{ b++; return b; \}\n", "a `_Bool` step")
    }
    t |> run("a volatile member of a `[c_union]` or a marshal-only record is the plain access; a volatile pointer to a marshal-only record steps by its C size") @(t : T?) {
        let pun = converts(t, "volatile_union", "union U \{ volatile int a; float f; \};\nint main(void) \{ union U u; u.a = 3; u.a += 2; return u.a; \}\n")
        has_text(t, pun, "    u.a = 3\n    u.a += 2\n    return u.a\n")
        let source = "typedef struct \{ short w; volatile int ofs; \} mrec;\nstatic unsigned char lump[64];\nint main(void) \{ mrec *volatile vm = (mrec *) lump; mrec *m = (mrec *) lump; m->ofs = 5; m->ofs += 2; vm++; vm += 2; vm -= 1; return m->ofs + (int) ((unsigned char *) vm - lump); \}\n"
        let marshal = converts(t, "volatile_marshal", source, "\{\"marshal\": [\"mrec\"]\}\n")
        has_text(t, marshal, "    write_mrec_ofs(m, 0, 5)\n    write_mrec_ofs(m, 0, read_mrec_ofs(m, 0) + 2)\n")
        has_text(t, marshal, "    c_volatile_store(vm, c_volatile_load(vm) + 8)\n    c_volatile_store(vm, c_volatile_load(vm) + 2 * 8)\n    c_volatile_store(vm, c_volatile_load(vm) + -(1 * 8))\n")
    }
    t |> run("a whole volatile record copied at once is the plain copy; its scalar field is kept") @(t : T?) {
        let text = converts(t, "volatile_record", "struct P \{ int x; \};\nstatic volatile struct P g;\nint main(void) \{ struct P c = g; g = c; return c.x + g.x; \}\n")
        has_text(t, text, "var c : P = volatile_record__g\n    volatile_record__g = c\n")
        has_text(t, text, "c_volatile_load(volatile_record__g.x)")
    }
}

def p5_skip_audit_fixtures(t : T?) {
    t |> run("the skip audit's shims: dropped attributes, mode, asm barriers as nothing, the builtins with a direct meaning, clang's constant_p") @(t : T?) {
        var text : string
        check_fixture(t, "p5_gnu_shims", text)
        has_text(t, text, "require c_runtime/c_builtins")
        has_text(t, text, "c_ffs(")
        has_text(t, text, "c_bswap64(")
        has_text(t, text, "c_prefetch(")
        has_text(t, text, "c_abort()")
        t |> equal(text |> find("asm") < 0, true, text)
        t |> equal(text |> find("__builtin_constant_p") < 0, true, text)
    }
    t |> run("an attribute outside the dropped and read lists fails closed naming it") @(t : T?) {
        rejects(t, "attr_alias", "int f(void) \{ return 0; \}\nint g(void) __attribute__((alias(\"f\")));\nint main(void) \{ return g(); \}\n", "the attribute `alias` is not lowered")
        rejects(t, "attr_cleanup", "static void done(int *p) \{ (void)p; \}\nint main(void) \{ int c __attribute__((cleanup(done))) = 0; return c; \}\n", "the attribute `cleanup` is not lowered")
        rejects(t, "attr_transparent", "union __attribute__((transparent_union)) U \{ int *a; long *b; \};\nint main(void) \{ return 0; \}\n", "the attribute `transparent_union` is not lowered")
        rejects(t, "attr_weak_undefined", "extern int w __attribute__((weak));\nint main(void) \{ return &w != 0; \}\n", "`weak` on `w`, which the unit never defines")
        rejects(t, "attr_statement", "int f(int x) \{ if (x) \{ __attribute__((nomerge)) f(x - 1); \} return 0; \}\nint main(void) \{ return f(2); \}\n", "the attribute `no_merge` is not lowered")
    }
    t |> run("an attribute clang wrote itself or carried from an earlier declaration is not judged") @(t : T?) {
        converts(t, "attr_implicit", "#pragma clang optimize off\nstatic int f(void) \{ return 0; \}\n#pragma clang optimize on\nint main(void) \{ return f(); \}\n")
        converts(t, "attr_inherited", "#include <stdio.h>\nint sscanf(const char *, const char *, ...);\nint main(void) \{ int x = 0; sscanf(\"7\", \"%d\", &x); return x - 7; \}\n")
    }
    t |> run("an attribute's spelling breaks words before a capital that follows no capital") @(t : T?) {
        t |> equal(attribute_spelling("TransparentUnionAttr"), "transparent_union")
        t |> equal(attribute_spelling("CXX11NoReturnAttr"), "cxx11_no_return")
        t |> equal(attribute_spelling("AliasAttr"), "alias")
    }
    t |> run("asm with template text, operands or a goto fails closed naming why") @(t : T?) {
        rejects(t, "asm_text", "int main(void) \{ asm(\"nop\"); return 0; \}\n", "inline asm with template text is machine code")
        rejects(t, "asm_macro_text", "#define TEMPLATED(s) __asm__ volatile(s ::: \"memory\")\nint main(void) \{ TEMPLATED(\"nop\"); return 0; \}\n", "inline asm with template text is machine code")
        rejects(t, "asm_operands", "int main(void) \{ int x = 1; asm volatile(\"\" : \"+r\"(x)); return x - 1; \}\n", "inline asm with operands is a register binding")
        rejects(t, "asm_inputs", "int main(void) \{ int x = 0; asm(\"\" : : \"r\"(x) : \"memory\"); return x; \}\n", "inline asm with operands is a register binding")
        rejects(t, "asm_goto", "int main(void) \{ asm goto(\"\" : : : : out); return 1;\nout:\n    return 0; \}\n", "`asm goto` jumps to a label from machine code")
        rejects(t, "asm_file_scope", "asm(\".globl marker\");\nint main(void) \{ return 0; \}\n", "a file-scope asm is machine code")
    }
    t |> run("a __builtin_constant_p over a comma operator clang cannot fold fails closed, through a cast too") @(t : T?) {
        rejects(t, "constant_p_comma", "int main(int argc, char **argv) \{ (void)argv; int x = argc; return __builtin_constant_p((x, 5)) - 1; \}\n", "a `__builtin_constant_p` over a comma operator clang cannot fold")
        rejects(t, "constant_p_comma_cast", "int main(int argc, char **argv) \{ (void)argv; int x = argc; return __builtin_constant_p((double)(x, 2.5)) - 1; \}\n", "a `__builtin_constant_p` over a comma operator clang cannot fold")
    }
    t |> run("a __builtin_constant_p over another one clang cannot fold fails closed") @(t : T?) {
        rejects(t, "constant_p_nested", "int main(int argc, char **argv) \{ (void)argv; return __builtin_constant_p(__builtin_constant_p(argc)) - 1; \}\n", "a `__builtin_constant_p` whose argument holds another one clang cannot fold")
    }
}

// P8.4's input gaps: C the real projects of P8.2 spell that the converter refused
def p8_input_fixtures(t : T?) {
    t |> run("a braced scalar initializer is the unbraced one: a pointer's `\{ NULL \}`, an int's, a double's, an enum's, a record's scalar members") @(t : T?) {
        var text : string
        check_fixture(t, "p8_braced_scalar", text)
        has_text(t, text, "var private p8_braced_scalar__err_none : uint8? = null\n")
        has_text(t, text, "var private p8_braced_scalar__counter : int = 3\n")
        has_text(t, text, "    let c : color = color.BLUE\n")
        has_text(t, text, "    var msg : uint8? = null\n")
    }
    t |> run("a C name that is a das builtin type or keyword takes the `_c_` prefix: a record member, a local, a global, a parameter") @(t : T?) {
        var text : string
        check_fixture(t, "p8_das_type_names", text)
        has_text(t, text, "byte0, byte1, _c_byte2, _c_byte3 : uint8\n")
        has_text(t, text, "int(o._c_byte3) + o._c_int2")
        has_text(t, text, "var _c_include : int = 4\n")
        has_text(t, text, "def private p8_das_type_names__half2(_c_short8 : int) : int \{")
        has_text(t, text, "let _c_fixed_array : int = ")
    }
    t |> run("`assert` without NDEBUG is a test and a call of c_assert_fail with the expression's text, the file, the line and `__func__` as the name's literal; with NDEBUG nothing") @(t : T?) {
        var text : string
        check_fixture(t, "p8_assert", text)
        has_text(t, text, "    if (!(total == 14)) \{\n        c_assert_fail(cstr(\"total == 14\"), ")
        has_text(t, text, ", cstr(\"main\"))")
        has_text(t, text, "require c_runtime/c_exit")
        // GNU `__PRETTY_FUNCTION__` is the function's signature as a literal
        let pretty = converts(t, "pretty_function", "int printf(const char *, ...);\nint main(void) \{ printf(\"%s\\n\", __PRETTY_FUNCTION__); return 0; \}\n")
        has_text(t, pretty, "cstr(\"int main(void)\")")
        let silent = converts(t, "assert_ndebug", "#define NDEBUG\n#include <assert.h>\nint main(void) \{ int n = 0; assert(n++ > 5); return n; \}\n")
        t |> success(!(silent |> contains("c_assert_fail")) && !(silent |> contains("n++")), silent)
    }
    t |> run("clock_gettime binds to the crt over a timespec the program lays out: both clocks, an unknown one refused") @(t : T?) {
        var text : string
        check_fixture(t, "p8_clock_gettime", text)
        has_text(t, text, "struct timespec \{\n    tv_sec, tv_nsec : int64\n\}\n")
        has_text(t, text, "crt::clock_gettime(1, reinterpret<void?>(addr(a)))")
    }
    t |> run("`musttail` on a return converts as a plain call whose value is returned: through a function pointer and direct") @(t : T?) {
        var text : string
        check_fixture(t, "p8_musttail", text)
        has_text(t, text, "    return invoke(next, code, pc + 1, acc)\n")
        has_text(t, text, "    return p8_musttail__count_down(n - 1, acc + n)\n")
    }
    t |> run("a hook a host defines elsewhere (plmpeg's `c2da_rt_reset`) becomes nothing through a variadic define of no value in the sidecar") @(t : T?) {
        let text = converts(t, "hook_define", "#include <stdio.h>\nvoid c2da_rt_reset(void);\nint main(void) \{ c2da_rt_reset(); printf(\"reset\\n\"); return 0; \}\n", "\{\"defines\": [\"c2da_rt_reset(...)=\"]\}\n")
        t |> success(!(text |> contains("c2da_rt_reset")), text)
    }
    t |> run("clang's `bool` spelling of `_Bool` (stdbool's macro in scope after a diagnostic) is the C bool: a parameter, a pointer, a return") @(t : T?) {
        var text : string
        check_fixture(t, "p8_stdbool", text)
        has_text(t, text, "def set_flag(var flag : bool?; value : bool) \{\n")
        has_text(t, text, "def private p8_stdbool__both(a : bool; b : bool) : bool \{\n")
    }
    t |> run("`__STDC_NO_VLA__` is predefined: a program testing it takes its fixed-size array, the native build its VLA") @(t : T?) {
        var text : string
        check_fixture(t, "p9_no_vla", text)
        has_text(t, text, "squares : int[9]")
    }
    t |> run("fscanf over a stream is c_runtime's `fscanf`, each directive the CRT's own") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fscanf", text)
        has_text(t, text, "fscanf(reinterpret<void?>(f), cstr(\"%i\\n\"), addr(version))")
    }
    t |> run("a bare statement expression as a statement, and one under `__extension__` or a cast to void, is its block; one as a comma's operand is refused") @(t : T?) {
        let text = converts(t, "bare_stmt_expr", "int main(void) \{ int x = 1; (\{ x += 2; \}); __extension__ (\{ x++; \}); (void) (\{ x *= 2; \}); return x - 8; \}\n")
        has_text(t, text, "x += 2")
        has_text(t, text, "x++")
        has_text(t, text, "x *= 2")
        rejects(t, "comma_stmt_expr", "int main(void) \{ int x = 1; ((void) sizeof(x), __extension__ (\{ if (x) ; else x = 2; \})); return x - 1; \}\n", "StmtExpr")
    }
    t |> run("a documentation comment clang attaches to a function (`FullComment`) is dropped") @(t : T?) {
        let text = converts(t, "doc_comment", "/**\n * Twice the value.\n * @param v the value\n */\nstatic int twice(int v) \{ return v * 2; \}\nint main(void) \{ return twice(2) - 4; \}\n")
        has_text(t, text, "return v * 2")
    }
    t |> run("a documentation comment on a global (`FullComment`, doomgeneric's `//!`) is no initializer: an array its initializer sizes, a scalar, one without") @(t : T?) {
        let text = converts(t, "doc_global", "typedef struct \{ char *name; int v; \} default_t;\n//! @begin_config_file default\nstatic default_t list[] = \{ \{ \"a\", 1 \} \};\n/// two\nstatic int k = 2;\n//! zero\nstatic int u;\nint main(void) \{ return list[0].v + k + u - 3; \}\n")
        has_text(t, text, "var private doc_global__list : default_t[1] = fixed_array(default_t(name = ")
        has_text(t, text, "var private doc_global__k : int = 2\n")
        has_text(t, text, "var private doc_global__u : int\n")
    }
}

// the holes the real projects of P8.4 found (ruling 29): each a project the Rust translator passes
def p8_refusal_fixtures(t : T?) {
    t |> run("vfprintf forwards its va_list to c_vfprintf, the stream a `void?`, in order with printf (quakegeneric's `Sys_Error`)") @(t : T?) {
        var text : string
        check_fixture(t, "p8_vfprintf", text)
        has_text(t, text, "    n = c_vfprintf(reinterpret<void?>(f), fmt, va_rest(ap))\n")
        has_text(t, text, "p8_vfprintf__report`va(reinterpret<_IO_FILE?>(crt::c_stdout()), ")
    }
    t |> run("the POSIX and stdio calls the crt module binds: strcasecmp, strncasecmp, strdup, fputc, fgetc, mkdir") @(t : T?) {
        var text : string
        check_fixture(t, "p9_libc_more", text)
        has_text(t, text, "var d : uint8? = crt::strdup(cstr(\"Abc\"))")
        has_text(t, text, "crt::strncasecmp(d, cstr(\"abx\"), 2ul)")
        has_text(t, text, "crt::fputc('\\n', crt::c_stdout())")
        has_text(t, text, "let first : int = crt::fgetc(reinterpret<void?>(f))")
        has_text(t, text, "crt::mkdir(cstr(\".\"), 493u)")
    }
    t |> run("a function the program defines named like a mapped libc one (h264bsd's `malloc`) takes a free name its calls bind to, through a pointer too") @(t : T?) {
        var text : string
        check_fixture(t, "p8_libc_shadow", text)
        has_text(t, text, "def malloc1(size : uint64) : void? \{\n")
        has_text(t, text, "def strlen1(")
        has_text(t, text, "= @@malloc1\n")
        has_text(t, text, "calloc1(4ul, ")
        has_text(t, text, "crt::strcpy(")
        has_text(t, text, "crt::memcpy(")
    }
    t |> run("the value of a libc function (P7.5): a private wrapper per function the module takes, passing and returning as a direct call does; a variadic one's the list-taking adapter calling its `v` twin") @(t : T?) {
        var text : string
        check_fixture(t, "p7_libc_values", text)
        has_text(t, text, "var private p7_libc_values__measure : function<(var a0 : uint8?) : uint64> = @@strlen__fn\n")
        has_text(t, text, "= @@fprintf__va_list\n")
        has_text(t, text, "p7_libc_values__apply(@@toupper__fn, 'q')")
        has_text(t, text, "[c_function]\ndef private fprintf__va_list(var a0 : _IO_FILE?; var a1 : uint8?; a2 : CVaList) : int \{\n    return c_vfprintf(reinterpret<void?>(a0), a1, a2)\n\}\n")
        has_text(t, text, "[c_function]\ndef private fscanf__va_list(var a0 : _IO_FILE?; var a1 : uint8?; a2 : CVaList) : int \{\n    return c_vfscanf(reinterpret<void?>(a0), a1, a2)\n\}\n")
        has_text(t, text, "def private snprintf__va_list(var a0 : uint8?; a1 : uint64; var a2 : uint8?; a3 : CVaList) : int \{\n    return c_vsnprintf(a0, a1, a2, a3)\n\}\n")
        has_text(t, text, "def private sscanf__va_list(var a0 : uint8?; var a1 : uint8?; a2 : CVaList) : int \{\n    return c_vsscanf(a0, a1, a2)\n\}\n")
        has_text(t, text, "[c_function]\ndef private strlen__fn(var a0 : uint8?) : uint64 \{\n    return crt::strlen(a0)\n\}\n")
        has_text(t, text, "def private tmpfile__fn() : _IO_FILE? \{\n    return reinterpret<_IO_FILE?>(crt::tmpfile())\n\}\n")
        has_text(t, text, "def private fputs__fn(var a0 : uint8?; var a1 : _IO_FILE?) : int \{\n    return crt::fputs(a0, reinterpret<void?>(a1))\n\}\n")
        // a variadic function with no list-taking twin has no value; spec: converter/ARCHITECTURE_EMITTER_AGGREGATES.md:238
        rejects(t, "libc_value_unmapped", "int execl(const char *, const char *, ...);\nint main(void) \{ int (*f)(const char *, const char *, ...) = execl; return f == 0; \}\n", "the value of external function `execl`")
        // a callback parameter (`qsort`'s comparator) and a c_runtime lowering of its own
        rejects(t, "libc_value_callback", "#include <stdlib.h>\nint main(void) \{ void (*s)(void *, size_t, size_t, int (*)(const void *, const void *)) = qsort; return s == 0; \}\n", "the value of libc function `qsort` (a callback parameter")
    }
    t |> run("a libc function declared with another result (P7.5, C99 6.2.7's undefined behaviour): a call and the function's value keep the library's result, converted to the declared type; any other difference fails closed") @(t : T?) {
        var text : string
        check_fixture(t, "p7_libc_redeclared", text)
        has_text(t, text, "int(crt::strlen(p)) - 5 + int(int16(crt::strspn(cstr(\"aab\"), cstr(\"a\")))) - 2")
        has_text(t, text, "def private p7_libc_redeclared__strlen__fn(var a0 : uint8?) : int \{\n    return int(crt::strlen(a0))\n\}\n")
        has_text(t, text, "var measure : function<(var a0 : uint8?) : int> = @@p7_libc_redeclared__strlen__fn\n")
        // a declaration of the library's own type converts nothing, in a block too
        let same = converts(t, "libc_same_result", "unsigned long strlen(const char *);\nint main(void) \{ unsigned long strspn(const char *, const char *); return (int)strlen(\"ab\") - 2 + (int)strspn(\"a\", \"a\") - 1; \}\n")
        has_text(t, same, "return int(crt::strlen(cstr(\"ab\"))) - 2 + int(crt::strspn(cstr(\"a\"), cstr(\"a\"))) - 1\n")
        // a K&R declaration differing in its result is called as the library's, its value refused
        let kr = converts(t, "libc_kr_result", "int strlen();\nint main(void) \{ return strlen(\"ab\") - 2; \}\n")
        has_text(t, kr, "return int(crt::strlen(cstr(\"ab\"))) - 2\n")
        rejects(t, "libc_kr_value", "int strlen();\nint main(void) \{ int (*f)() = strlen; return f == 0; \}\n", "the value of `strlen`, declared without a prototype and with another result than the C library's, is not lowered")
        rejects(t, "libc_pointer_result", "char *strlen(char *);\nint main(void) \{ return strlen(\"a\") == 0; \}\n", "`strlen` declared with another result than the C library's `__size_t (const char *)`, other than one integer for another, is not lowered")
        rejects(t, "libc_bool_result", "_Bool strlen(char *);\nint main(void) \{ return !strlen(\"ab\"); \}\n", "`strlen` declared with another result than the C library's")
        // a data pointer for a data pointer parameter is passed alike (gcc-torture 20050502-2's `memcmp`)
        let ptr_params = converts(t, "libc_pointer_parameters", "typedef __SIZE_TYPE__ size_t;\nextern int memcmp(const char *, const char *, size_t);\nint main(void) \{ return memcmp(\"ab\", \"ab\", 2); \}\n")
        has_text(t, ptr_params, "return crt::memcmp(cstr(\"ab\"), cstr(\"ab\"), 2ul)\n")
        rejects(t, "libc_other_parameters", "int strlen(int);\nint main(void) \{ return strlen(1) != 1; \}\n", "`strlen` declared with other parameters than the C library's `__size_t (const char *)` is not lowered")
        rejects(t, "libc_block_redeclared", "int main(void) \{ int strlen(char *); return strlen(\"ab\") - 2; \}\n", "`strlen` redeclared in a block with another type than the C library's is not lowered")
    }
    t |> run("a calling convention in a type (wasm3's `vectorcall` macro over `preserve_none`, the attribute itself) drops: the function type keeps its result and parameters") @(t : T?) {
        var text : string
        check_fixture(t, "p8_vectorcall", text)
        has_text(t, text, "var private p8_vectorcall__direct : function<(var a0 : int?; a1 : int) : int> = @@p8_vectorcall__op_mul\n")
        has_text(t, text, "var private p8_vectorcall__by_macro : function<(var a0 : int?; a1 : int) : int> = @@p8_vectorcall__op_add\n")
        has_text(t, text, "def private p8_vectorcall__op_add(var pc : int?; acc : int) : int \{\n")
        has_text(t, text, "def private p8_vectorcall__run(f : function<(var a0 : int?; a1 : int) : int>; ")
    }
    t |> run("a `_Static_assert` at file and block scope (wasm3's table sizes) is clang's check alone: it leaves nothing in the module") @(t : T?) {
        let text = converts(t, "file_asserts", "static const int tab[3] = \{ 1, 2, 3 \};\n_Static_assert(sizeof(tab) / sizeof(*tab) == 3, \"one entry per type\");\nint main(void) \{\n    _Static_assert(sizeof(int) == 4, \"int\");\n    return tab[2] - 3;\n\}\n")
        has_text(t, text, "def c_main : int \{\n    return file_asserts__tab[2] - 3\n\}\n")
        t |> success(!(text |> contains("one entry")), text)
    }
}

// the readable spellings: character literals and comments, gotos into bodies, the P9 forms
def readability_fixtures(t : T?) {
    p7_readable_fixtures(t)
    p7_goto_into_fixtures(t)
    p9_plain_block_fixtures(t)
    p9_paren_fixtures(t)
    p9_literal_fixtures(t)
    p9_compound_define_fixtures(t)
    p9_cstr_fixtures(t)
    p9_ptr_step_fixtures(t)
    p9_truth_fixtures(t)
    p9_do_while_fixtures(t)
    p9_switch_fixtures(t)
    p9_conversion_fixtures(t)
    p9_narrow_fixtures(t)
    p9_long_line_fixtures(t)
    p9_let_local_fixtures(t)
    p9_counted_for_fixtures(t)
    p9_summaries_fixtures(t)
    p9_fn_fold_fixtures(t)
    p9_fn_var_fixtures(t)
    p9_fold_review_fixtures(t)
    p9_fn_macros_option_fixtures(t)
}

// P9.23: `<=` counts to `n + 1` where it cannot wrap; a bound over globals and members is invariant
// where no call and no store of the body may change it, C's type-based aliasing proving a store
// apart only under the sidecar's `strict_aliasing: true`
def p9_counted_for_fixtures(t : T?) {
    t |> run("<= is a range to n + 1 for a constant below the maximum or a body that cannot end early; a global or member bound no call or store reaches is a range; a callee, a char store, a pointer from an initializer or a decay, a volatile bound, a break against INT_MAX, a call, an endless inner loop, a read after stay while; as natively under interp and jit") @(t : T?) {
        var text : string
        check_fixture(t, "p9_counted_for", text)
        has_text(t, text, "    for (i in range(p9_counted_for__count)) \{\n        total += i\n")
        has_text(t, text, "    for (i in range(p9_counted_for__count)) \{\n        out[i] = i * 3\n")
        has_text(t, text, "    for (i in range(p9_counted_for__count - 1)) \{\n")
        has_text(t, text, "    for (i in range(b.n)) \{\n        total += i * 10\n")
        has_text(t, text, "    for (i in range(s.n)) \{\n        total += p9_counted_for__twice(i)\n")
        has_text(t, text, "    for (i in range(11)) \{\n")
        has_text(t, text, "    for (i in range(2, n + 1)) \{\n")
        has_text(t, text, "    for (v in urange(1u, 10u)) \{\n")
        has_text(t, text, "    for (k in range64(int64(n) + 1l)) \{\n")
        has_text(t, text, "        while (v <= u) \{\n")
        has_text(t, text, "        while (i < p9_counted_for__lim) \{\n            p9_counted_for__shrink()\n")
        has_text(t, text, "        while (i < p9_counted_for__bytes_n) \{\n            total += i\n            cp[0] = 2u8\n")
        has_text(t, text, "        while (i <= big) \{\n            if (i == 5) \{\n                break\n")
        // twice returns and prints nothing (P9.24): its call cannot end the run early
        has_text(t, text, "    for (i in range(b.n + 1)) \{\n        total += p9_counted_for__twice(i)\n")
        has_text(t, text, "    j = 0\n    while (j <= 3) \{\n")
        has_text(t, text, "        while (i < b.n) \{\n            b.f[i] = 0.5f\n")
        has_text(t, text, "        while (i < b.n) \{\n            total += i\n            b.n--\n")
        has_text(t, text, "        while (i < u.n) \{\n            total += 1000\n")
        // a call may write a member bound; pointers from initializers and a union member's decay reach
        // the global bound; a volatile member bound; `<=` over endless inner loops (`while (!0)`, an
        // enumerator test) and a volatile store; a constant bound at the maximum; `<=` with a call
        has_text(t, text, "        while (i < b.n) \{\n            p9_counted_for__shrink_b(b)\n")
        has_text(t, text, "        while (i < p9_counted_for__g1) \{\n")
        has_text(t, text, "        while (i < p9_counted_for__g2) \{\n")
        has_text(t, text, "        while (i < p9_counted_for__gu.n) \{\n")
        has_text(t, text, "        while (i < c_volatile_load(v.n)) \{\n")
        has_text(t, text, "        while (i <= n) \{\n            t += i\n            if (i == 99) \{\n                while (0 == 0) \{\n")
        has_text(t, text, "        while (i <= n) \{\n            t += i\n            if (i == 99) \{\n                while (int(color.BLUE) != 0) \{\n")
        has_text(t, text, "        while (i <= n) \{\n            t += i\n            if (i == 99) \{\n                c_volatile_store(v.n, 1)\n")
        has_text(t, text, "        while (i <= 2147483647) \{\n")
        has_text(t, text, "        while (i <= n) \{\n            t += i\n            if (i == 3) \{\n                p9_counted_for__quit(t)\n")
        t |> equal(count(text, " in range(") + count(text, " in range64(") + count(text, " in urange("), 10, text)
        let want = native("p9_counted_for")
        var out : string
        t |> equal(run_tier(path_join(path_join(work_root, "p9_counted_for"), "p9_counted_for.das"), "jit", path_join(work_root, "p9_counted_for_jit"), out, CONVERTED_MODULES), want.rc, out)
        t |> success(out |> ends_with(want.out), "jit: {out}\nnative: {want.out}")
    }
    t |> run("under the sidecar's strict_aliasing a float store through a pointer misses an int member bound, a char, union or enum store does not; as natively under interp and jit") @(t : T?) {
        let c_path = written_source("counted_for_strict", "p9_counted_for", fread("{FIXTURES}/p9_counted_for.c"), "\{\"strict_aliasing\": true\}\n")
        let res <- convert(c_path, path_join(work_root, "counted_for_strict_out"), "linux", "", path_join(path_join(work_root, "counted_for_strict"), "p9_counted_for.c2das"))
        t |> equal(res.ok, true, res.error)
        has_text(t, res.das_text, "    for (i in range(b.n)) \{\n        b.f[i] = 0.5f\n")
        has_text(t, res.das_text, "        while (i < p9_counted_for__bytes_n) \{\n")
        has_text(t, res.das_text, "        while (i < b.n) \{\n            total += i\n            b.n--\n")
        has_text(t, res.das_text, "        while (i < u.n) \{\n            total += 1000\n")
        // an enum store may change an int bound: an enum's compatible type is an integer
        has_text(t, res.das_text, "        while (i < e.n) \{\n            t += 1\n            *ep = color.GREEN\n")
        let want = native("p9_counted_for")
        for (tier in ["interp", "jit"]) {
            var out : string
            t |> equal(run_tier(res.das_path, tier, path_join(work_root, "counted_for_strict_{tier}"), out, CONVERTED_MODULES), want.rc, out)
            t |> success(out |> ends_with(want.out), "{tier}: {out}\nnative: {want.out}")
        }
    }
}

// P9.24: a bound over globals or members with calls in the body is invariant where the program's
// summaries prove no callee stores to it; `<=` with calls where every callee returns and prints nothing
def p9_summaries_fixtures(t : T?) {
    t |> run("a callee two levels down, through a pointer, an out-parameter, libc, a cycle or an unknown libc function storing to the bound keeps while; its control is a range; noescape lets str_reverse's length bound a range; as natively under interp and jit") @(t : T?) {
        var text : string
        check_fixture(t, "p9_summaries", text)
        for (kept in ["lim_a", "lim_fp", "lim_out", "gx.n", "r.n", "lim_env", "lim_rec", "b.n"]) {
            has_text(t, text, "        while (i < {kept}) \{\n")
        }
        for (ranged in ["lim_b", "lim_ro", "lim_libc", "lim_norec"]) {
            has_text(t, text, "    for (i in range({ranged})) \{\n")
        }
        has_text(t, text, "    for (i in urange64(l)) \{\n        p[i] = s[l - i - 1ul]\n")
        has_text(t, text, "    while (i < l) \{\n        p[i] = s[l - i - 1ul]\n")
        has_text(t, text, "    for (i in range(n + 1)) \{\n        t += twice(i)\n")
        has_text(t, text, "        while (i <= n) \{\n            t += i\n            if (i == 3) \{\n                quit1(t)\n")
        // the body forms the address of the bound's variable: kept, whatever the callee
        for (kept in ["b.n", "c.n", "d.n", "u.n", "s.n", "other.n"]) {
            has_text(t, text, "        while (i < {kept}) \{\n")
        }
        has_text(t, text, "        while (i <= e.n) \{\n")
        has_text(t, text, "    for (i in range(b.k + 3)) \{\n")
        has_text(t, text, "    for (i in range(c.n + 4)) \{\n")
        t |> equal(count(text, " in range(") + count(text, " in urange64("), 10, text)
        let want = native("p9_summaries")
        var out : string
        t |> equal(run_tier(path_join(path_join(work_root, "p9_summaries"), "p9_summaries.das"), "jit", path_join(work_root, "p9_summaries_jit"), out, CONVERTED_MODULES), want.rc, out)
        t |> success(out |> ends_with(want.out), "jit: {out}\nnative: {want.out}")
    }
    t |> run("under the sidecar's strict_aliasing a callee's float store misses an int member bound, its other stores do not; as natively under interp and jit") @(t : T?) {
        let c_path = written_source("summaries_strict", "p9_summaries", fread("{FIXTURES}/p9_summaries.c"), "\{\"strict_aliasing\": true\}\n")
        let res <- convert(c_path, path_join(work_root, "summaries_strict_out"), "linux", "", path_join(path_join(work_root, "summaries_strict"), "p9_summaries.c2das"))
        t |> equal(res.ok, true, res.error)
        has_text(t, res.das_text, "    for (i in range(b.n)) \{\n        t += i\n        put_f(addr(b.f[0]) + end_index(i, 8))\n")
        for (kept in ["lim_a", "lim_fp", "lim_out", "gx.n", "r.n", "lim_env", "lim_rec", "c.n", "d.n", "u.n", "s.n", "other.n"]) {
            has_text(t, res.das_text, "        while (i < {kept}) \{\n")
        }
        has_text(t, res.das_text, "        while (i <= e.n) \{\n")
        let want = native("p9_summaries")
        for (tier in ["interp", "jit"]) {
            var out : string
            t |> equal(run_tier(res.das_path, tier, path_join(work_root, "summaries_strict_{tier}"), out, CONVERTED_MODULES), want.rc, out)
            t |> success(out |> ends_with(want.out), "{tier}: {out}\nnative: {want.out}")
        }
    }
    t |> run("a program of several files: a callee another file defines stores to the bound or only reads it; as natively under interp and jit, by default and under strict_aliasing") @(t : T?) {
        let main_c = "int printf(const char *, ...);\nint lim = 4, lim2 = 4;\nvoid bump(void);\nint look(void);\nint main(void) \{\n    int t = 0;\n    for (int i = 0; i < lim; i++) \{ t += i; bump(); \}\n    for (int i = 0; i < lim2; i++) t += look();\n    printf(\"%d %d\\n\", t, lim);\n    return 0;\n\}\n"
        for (mode, sidecar in ["default", "strict"], ["", "\{\"strict_aliasing\": true\}\n"]) {
            let dir = "summaries_two_{mode}"
            let first = written_source(dir, "two_main", main_c, sidecar)
            let second = written_source(dir, "two_callee", "extern int lim, lim2;\nvoid bump(void) \{ lim--; \}\nint look(void) \{ return lim2; \}\n", "")
            let two <- convert_program([first, second], path_join(work_root, "{dir}_out"), "linux", "", "", "", "", "main", "single")
            t |> equal(two.ok, true, two.error)
            has_text(t, two.das_text, "        while (i < lim) \{\n            t += i\n            bump()\n")
            has_text(t, two.das_text, "    for (i in range(lim2)) \{\n        t += look()\n")
            t |> equal(two.das_text |> find("options strict_aliasing = false") >= 0, mode == "default", mode)
            let want = native_run(default_clang(), ["-w"], [first, second], path_join(work_root, "{dir}_native"), 60.0, array<string>())
            t |> equal(want.built, true, want.output)
            for (tier in ["interp", "jit"]) {
                var out : string
                t |> equal(run_tier(two.das_path, tier, path_join(work_root, "{dir}_{tier}"), out, CONVERTED_MODULES), 0, out)
                t |> success(out |> ends_with(want.output), "{mode} {tier}: {out}\nnative: {want.output}")
            }
        }
    }
}

// P9.19, P9.25: a function-like macro's expansion is a call of its `[c_macro] def` where the call
// means what the expansion means; every guard keeps its expansion expanded
def p9_fn_fold_fixtures(t : T?) {
    t |> run("a macro folded over typed pointers keeps a site passing a `void *` expanded: das finds `T?` ambiguous beside a `void?` overload") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_void", text)
        has_text(t, text, "def private RELEASE(var P : auto&) \{\n    crt::free(reinterpret<void?>(P))\n    P = null\n\}\n")
        has_text(t, text, "    \{\n        crt::free(raw)\n        raw = null\n    \}\n    RELEASE(n)\n    RELEASE(counts)\n")
    }
    t |> run("folded macros: classes A, B and D, nested, swapped, typed overloads, a statement with a loop; every guard keeps its site expanded; under interp, jit, exe and aot as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fn_fold", text)
        check_compiled_tiers(t, "p9_fn_fold")
        // A, swapped arguments, a chain whose inner def bakes its literals stays one def, a nested call
        has_text(t, text, "// p9_fn_fold.c:18: #define ADD1(x) ((x) + 1)\n[c_macro]\ndef private ADD1(x) => x + 1\n")
        has_text(t, text, "var sum : int = ADD1(i) + SUB(i, j) + SUB(j, i) + int(GETA(u)) + OUTER(j)\n")
        has_text(t, text, "def private GETA(i) => (i >> 3u) & ~(~0u << 4u)\n")
        t |> equal(text |> find("def private GETBITS") >= 0, false, text)
        has_text(t, text, "def private OUTER(x) => ADD1(x) * 3\n")
        // B: a local, a field of a local, arithmetic, a never-read argument as its text, an arm
        has_text(t, text, "sum = SQ(i) + SQ(n1.v) + SQ(i + j) + KEEP(i, 7) + KEEP(i, j) + PICK(k, i, j)\n")
        // B guards: an element, a field through ->, a division, read twice, on an arm or never
        has_text(t, text, "sum = arr[1] * arr[1] + p.v * p.v + i / j * (i / j) + (k != 0 ? p.v : j) + (i * 2 + 1)\n")
        // an effectful argument read once folds; read twice, or beside another, stays
        has_text(t, text, "sum = ADD1(p9_fn_fold__next()) + p9_fn_fold__next() * p9_fn_fold__next() + (p9_fn_fold__next() + p9_fn_fold__next())\n")
        // one text per argument type: typed overloads, a truth value a bool
        has_text(t, text, "def private TWICE(x : int) => x * 2\n")
        has_text(t, text, "def private TWICE(x : double) => x * 2.0lf\n")
        has_text(t, text, "def private TWICE(x : bool) => int_of(x) * 2\n")
        // D: the do-while(0) dropped, a loop over a parameter, an expression statement
        has_text(t, text, "[c_macro, c_function]\ndef private BUMP(var p; n) \{\n    for (i_ in range(n)) \{\n        p[i_] += 1\n    \}\n\}\n")
        has_text(t, text, "    SETV(p, 30)\n    BUMP(ap, j)\n    SETLEN(p, 6)\n")
        // a store into a field macro stays expanded, its load folds; a pointer result names its type;
        // the arms of a null-armed ?: stay expanded
        has_text(t, text, "    p.v += 1\n")
        has_text(t, text, "def private NEXT(var p) : node? => p.next\n")
        has_text(t, text, "FLD(p), NEXT(p) != null ? NEXT(p).v : 0)")
        has_text(t, text, "var q : node? = k != 0 ? p.next : null\n")
        // an argument read after the body's store, a captured local, a return; a swap of locals
        has_text(t, text, "    p.v = 1\n")
        has_text(t, text, "sum = i + local + p9_fn_fold__ret_if(k)")
        has_text(t, text, "        if (c != 0) \{\n            return 7\n")
        has_text(t, text, "def private SWAP(var a : auto&; var b : auto&) \{\n    let t_ : int = a\n    a = b\n    b = t_\n\}\n")
        has_text(t, text, "    SWAP(i, j)\n")
        has_text(t, text, "        let t_ : int = m2\n        m2 = m2\n")
        // a name das takes, a macro defined twice
        has_text(t, text, "def private length_m(p) => p.len + 0\n")
        has_text(t, text, "printf(cstr(\"k %d\\n\"), TAG_2(i))")
        // a caller's local the body writes is a reference parameter, unless another argument reads it;
        // a value returned after statements (TONUM's comma arms) has no [c_macro] shape and stays expanded
        t |> equal(text |> find("def private TONUM") >= 0, false, text)
        has_text(t, text, "        if (addr(t1).len == 2) \{\n            m1 = -addr(t1).v\n")
        has_text(t, text, "    let ok : int = int_of(_t4)\n    INC(m3)\n    m3 = 1\n    let z : int = m3 + m3\n")
        // #184 review: an effectful argument after the body's declaration, a global a parameter is
        // named like, a volatile copy and a faulting argument after a body call stay expanded
        has_text(t, text, "        let t_ : int = k\n        k = 10\n        p9_fn_fold__g1 = t_ * 100 + k\n")
        has_text(t, text, "        let c_ : int = p9_fn_fold__cnt\n        p9_fn_fold__g1 = c_ * 100 + p9_fn_fold__bump()\n")
        has_text(t, text, "    DSEQ(i, 3)\n")
        has_text(t, text, "    BEF(7)\n")
        has_text(t, text, "printf(cstr(\"n %d %d %d %d %d %d\"), 3 + off, ADDOFF2(3), ")
        has_text(t, text, "c_volatile_load(vv) * c_volatile_load(vv)")
        has_text(t, text, "    p9_fn_fold__check(int_of(d != 0))\n    return n / d\n")
        has_text(t, text, "            let nn1 : int = 2\n            p9_fn_fold__g1 += nn1\n        \}\n        p9_fn_fold__g1 += nn\n")
    }
    t |> run("each outermost expansion site counts once: folded, or the reason it stays expanded") @(t : T?) {
        let res <- convert("{FIXTURES}/p9_fn_fold.c", path_join(work_root, "p9_fn_fold_counts"), "linux")
        t |> equal(res.ok, true, res.error)
        t |> equal(fold_report(res), "folded 29, expanded: capture 3, effects 2, faulting 6, flow 1, incomplete 1, lvalue 1, never 1, order 9, shape 1, statements 2, ternary 1")
    }
    t |> run("the sidecar's no_fold keeps a macro expanded; a name no macro of the program takes is refused") @(t : T?) {
        let source = "#define ADD1(x) ((x) + 1)\n#define SQ(x) ((x) * (x))\nint main(void) \{\n    int i = 3;\n    return ADD1(i) + SQ(i) - 13;\n\}\n"
        let text = converts(t, "p9_no_fold", source, "\{\"no_fold\": [\"SQ\"]\}")
        has_text(t, text, "return ADD1(i) + i * i - 13\n")
        t |> equal(text |> find("def private SQ") >= 0, false, text)
        rejects(t, "p9_no_fold_unknown", source, "the sidecar's `no_fold` names `SQUARE`, which is no function-like macro the program expands", "\{\"no_fold\": [\"SQUARE\"]\}")
    }
}

// P9.25: a pointer parameter of a folded def is `var` only where its body needs it writable
def p9_fn_var_fixtures(t : T?) {
    t |> run("a pointer parameter is var only when written through, passed on, stored or the result, through a cast or a nested def too; under interp, jit, exe and aot as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fn_var", text)
        check_compiled_tiers(t, "p9_fn_var")
        // read only: a field, a loaded pointer's field, a null test, through a nested def, after a cast
        has_text(t, text, "def private RAWTT(o) => o.tt\n")
        has_text(t, text, "def private CHECKTAG(o; t) => RAWTT(o) == t\n")
        has_text(t, text, "def private ISINT(o) => CHECKTAG(o, 3)\n")
        has_text(t, text, "def private NEXTTT(o) => o.next.tt\n")
        has_text(t, text, "def private ISNULL(o) => o == null\n")
        has_text(t, text, "def private CASTREAD(o) => reinterpret<sv?>(o).val.v\n")
        // written through, after a cast too; the result; passed to a C function; stored; copied into
        // a local written through; passed to a nested def's var parameter, or its result's
        has_text(t, text, "def private SETTT(var o; t) \{\n")
        has_text(t, text, "def private CASTWRITE(var o; x) \{\n")
        has_text(t, text, "def private S2V(var o) : tv? => addr(o.val)\n")
        has_text(t, text, "def private NOTE(var o) \{\n")
        has_text(t, text, "def private REMEMBER(var o) \{\n")
        has_text(t, text, "def private SETV(var obj; x) \{\n")
        has_text(t, text, "def private MARK(var o) \{\n")
        has_text(t, text, "def private S2VTT(var o) => S2V(o).tt\n")
    }
}

// #185's criteria sweep: das inlines no call declared in a block with a label, and a def takes
// the reserved-name rename a macro starting with `__` needs
def p9_fold_review_fixtures(t : T?) {
    t |> run("a function declaring a folded call in a block with a label keeps every expansion expanded; the others fold") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_labels", text)
        has_text(t, text, "    label 1:  // again\n    n++\n    let v : int = n + 8 - 1 & ~(8 - 1)\n")
        has_text(t, text, "    let v : int = ALIGN_UP(n, 8)\n")
    }
    t |> run("a macro named with a leading `__` folds into a def under the reserved-name rename") @(t : T?) {
        let text = converts(t, "p9_fold_reserved", "#define __swab(x) ((x) + 1)\nint main(void) \{\n    int i = 3;\n    return __swab(i) - 4;\n\}\n")
        has_text(t, text, "def private _c___swab(x) => x + 1\n")
        has_text(t, text, "return _c___swab(i) - 4\n")
    }
}

// P9.16: a scalar local the function never assigns, steps or takes the address of is `let`
def p9_let_local_fixtures(t : T?) {
    t |> run("a never-written integer, floating or enum local is let; a written, stepped, addressed, uninitialized, pointer, record or array local stays var; sibling blocks plan apart") @(t : T?) {
        var text : string
        check_fixture(t, "p9_let_locals", text)
        has_text(t, text, "    let fixed : int = p9_let_locals__twice(x) + 1\n    let limit : int = 7\n    let half : double = double(x) / 2.0lf\n")
        has_text(t, text, "    let c : color = x > 2 ? color.BLUE : color.GREEN\n    let first : uint8 = s[0]\n    let big : bool = x > limit\n    var sum : int = 0\n")
        has_text(t, text, "        let sq : int = i * i\n")
        // a for's first clause is planned over the whole loop: the stepped `j` var, the read `lim` let
        has_text(t, text, "        var j : int = 1\n        let lim : int = x * 4\n        while (j < lim) \{\n")
        has_text(t, text, "    var stepped : int = x\n    stepped++\n    var stored : int = 1\n    stored = stored * 3 + x\n    var late : int\n")
        has_text(t, text, "    var seen : int = 4\n    var at : int? = addr(seen)\n")
        // the inner `n`, renamed past the outer one, is read only; the outer one is written
        has_text(t, text, "    var n : int = x\n    \{\n        let n1 : int = 5\n")
        has_text(t, text, "    var arr : int[3] = fixed_array(x, x + 1, x + 2)\n    var p : _c_pair = _c_pair(a = x, b = 2 * x)\n    var row : int? = addr(arr[0])\n")
        // two sibling blocks' `t` are planned apart: the read-only one is let, the addressed one var
        has_text(t, text, "    if (x > 0) \{\n        let t : int = x * 2\n        r += t\n    \} else \{\n        var t : int = x\n")
    }
    t |> run("a for's first clause that is one bare declaration, which another C-IR producer may write, is planned over the loop too") @(t : T?) {
        let res <- convert("{FIXTURES}/p9_let_locals.c", path_join(work_root, "p9_let_locals_bare"), "linux")
        t |> equal(res.ok, true, res.error)
        var error : string
        var tu <- read_cir(res.cir_text, error)
        t |> equal(error, "")
        var bared = 0
        for (d in tu.decls) {
            if (d.body != null) {
                bared += bare_loop_heads(d.body)
            }
        }
        t |> equal(bared, 2)
        var em : Emitter
        emit_tu(em, tu, Sidecar())
        t |> equal(em.error, "")
        has_text(t, em.text, "        let step : int = x + 1\n        while (sum < 100) \{\n")
    }
}

// the `fn_macros` option: `fold`, the default's text, and `expand`, no def at all
def p9_fn_macros_option_fixtures(t : T?) {
    t |> run("fn_macros: fold folds as the default does, expand keeps every site expanded and the program runs as natively") @(t : T?) {
        let source = "#define ADD1(x) ((x) + 1)\n#define SQ(x) ((x) * (x))\nint main(void) \{\n    int i = 3;\n    return ADD1(i) + SQ(i) - 13;\n\}\n"
        has_text(t, converts(t, "p9_fn_macros_fold", source, "\{\"fn_macros\": \"fold\"\}"), "return ADD1(i) + SQ(i) - 13\n")
        let expanded = converts(t, "p9_fn_macros_expand", source, "\{\"fn_macros\": \"expand\"\}")
        has_text(t, expanded, "return i + 1 + i * i - 13\n")
        t |> equal(expanded |> find("[c_macro]") >= 0, false, expanded)
        let want = native("p9_fn_fold")
        let work = path_join(work_root, "p9_fn_fold_expand")
        let res <- convert("{FIXTURES}/p9_fn_fold.c", work, "linux", "", "", "", "", "", "", false, "", "", false, "expand")
        t |> equal(res.ok, true, res.error)
        t |> equal(res.das_text |> find("[c_macro]") >= 0, false, res.das_text)
        // every site is counted, each under `expand`
        let sites = res.fold_counts?["expand"] ?? 0
        t |> success(sites > 0, fold_report(res))
        t |> equal(fold_report(res), "folded 0, expanded: expand {sites}")
        var out : string
        let no_flags : array<string>
        t |> equal(run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0, no_flags), want.rc, out)
        t |> equal(out, want.out)
    }
}

// every `for` under `st` whose first clause is a block of one declaration takes the declaration
// itself as its first clause; how many did
def bare_loop_heads(var st : CirStmt?) : int {
    if (st == null) {
        return 0
    }
    var n = 0
    if (st.s == "for" && st.init_s != null && st.init_s.s == "compound" && length(st.init_s.body) == 1 && st.init_s.body[0].s == "decl") {
        st.init_s = st.init_s.body[0]
        n++
    }
    for (child in st.body) {
        n += bare_loop_heads(child)
    }
    for (child in [st.then_s, st.else_s, st.body_s]) {
        n += bare_loop_heads(child)
    }
    return n
}

// P9.14: a promoted storage integer's `==` against a literal in its range or a value of its type is
// narrow; an enum converts to an integer type directly
def p9_narrow_fixtures(t : T?) {
    t |> run("a narrow == against a literal in range or a value of its type compares narrow; out of range, ordering and mixed types stay promoted; an enum converts directly") @(t : T?) {
        var text : string
        check_fixture(t, "p9_narrow", text)
        has_text(t, text, "    if (t.extra == 0) \{\n")
        has_text(t, text, "    if (0 == t.s) \{\n")
        has_text(t, text, "    if (t.s == -128) \{\n")
        has_text(t, text, "    if (t.h == -1) \{\n")
        has_text(t, text, "    if (t.w == 65535) \{\n")
        has_text(t, text, "    if (*s == 'a') \{\n")
        has_text(t, text, "    if (t.bits == 5) \{\n")
        has_text(t, text, "    return int_of(a.extra == b.extra) + 2 * int_of(a.h != b.h)\n")
        // the literal past the range, an ordering, two storage types: C's promoted compare
        has_text(t, text, "    if (int(t.extra) == 256) \{\n")
        has_text(t, text, "    if (int(t.extra) == -1) \{\n")
        has_text(t, text, "    if (int(t.h) == 65535) \{\n")
        has_text(t, text, "    if (int(s[1]) == -128) \{\n")
        has_text(t, text, "    if (int(t.extra) < 5) \{\n")
        has_text(t, text, "    if (int(t.extra) == int(t.s)) \{\n")
        // a #define's name stays, which das reads as an int
        has_text(t, text, "    if (int(t.extra) == STATUS_OK) \{\n")
        // C's `-1u` is UINT_MAX, no negative value; a literal a narrowing changes (`(signed char)200`
        // is -56) and a narrowing below the promotion stay as C converts them
        has_text(t, text, "    if (int64(t.s) == int64(-1u)) \{\n        r += 256\n")
        has_text(t, text, "    if (int64(t.s) == int64(-1u)) \{\n        r += 512\n")
        has_text(t, text, "    if (int(t.h) == int(int8(200))) \{\n")
        has_text(t, text, "    if (uint8(t.h) == 5) \{\n")
        has_text(t, text, "uint(d), int64(d), uint64(d), uint(uint8(d)), int(int16(d)), double(int(d)))\n")
        has_text(t, text, "uint(m), int64(uint(m)), uint64(uint(m)), double(uint(m)))\n")
        has_text(t, text, "1ul << uint64(dir.NORTH))\n")
        t |> equal(text |> find("uint(int(d)") < 0 && text |> find("int64(int(") < 0 && text |> find("uint(int(m") < 0, true, text)
    }
}

// P9.15: a line past 160 bytes breaks after an argument's comma or a binary operator inside parentheses
def p9_long_line_fixtures(t : T?) {
    t |> run("a long line breaks at the marks of its shallowest parentheses, commas before && before the other operators, and runs as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_long_lines", text)
        has_text(t, text, "fixed_array(101, 202, 303, 404, 505, 606, 707, 808, 909, 1010, 1111, 1212, 1313, 1414, 1515, 1616, 1717,\n        1818, 1919, ")
        has_text(t, text, "third_argument_value_long : int;\n                                   fourth_argument_value : int) : int \{\n")
        has_text(t, text, "beta_value + gamma_value > alpha_value &&\n            alpha_value - gamma_value < beta_value) \{\n")
        has_text(t, text, "beta_value * gamma_value - alpha_value,\n                (alpha_value + beta_value) * (gamma_value - 1),\n                p9_long_lines__table_of_values[")
        has_text(t, text, "p9_long_lines__check(5, 5, 5),\n            p9_long_lines__check(1, 1, 9), ")
        has_text(t, text, "selector_value_second * 7 - 11 :\n                selector_value_second * 5 - selector_value_first,\n            1, 2, 3)\n")
        for (l in split(text, "\n")) {
            t |> equal(length(l) <= 160, true, l)
        }
    }
}

// P9.13: a conversion between types das spells alike is none, a `sizeof` read as an int is das's
def p9_conversion_fixtures(t : T?) {
    t |> run("a conversion between types das spells alike is none; a sizeof read as an int is typeinfo sizeof; a widening that changes the das type stays") @(t : T?) {
        var text : string
        check_fixture(t, "p9_conversions", text)
        has_text(t, text, "        h ^= (h << 5u) + (h >> 2u) + uint(str[l - 1ul])\n")
        has_text(t, text, "    let a : uint8 = s[0]\n    let b : uint = uint(s[1])\n")
        has_text(t, text, "    let n : int = typeinfo sizeof(type<rec>)\n    let m : int = typeinfo sizeof(type<int>) * 2\n")
        has_text(t, text, "    let z : uint64 = uint64(typeinfo sizeof(type<ts>))\n")
        has_text(t, text, "    return uint64(uint(i))\n")
        t |> equal(text |> find("uint8(str[") < 0 && text |> find("int(uint64(typeinfo") < 0, true, text)
    }
}

// P9.12: a C switch is `c_switch (c) { case (A, B) { ... } case (_) { ... } }`, c_runtime's shape
// macro with C's meaning
def p9_switch_fixtures(t : T?) {
    t |> run("a switch is c_switch with C's arms: falling into the next arm, default anywhere, break, continue through nested switches and a do; the value is read once") @(t : T?) {
        var text : string
        check_fixture(t, "p9_switch", text)
        has_text(t, text, "require c_runtime/c_switch\n")
        has_text(t, text, "    c_switch(p9_switch__next(k)) \{\n        case(0) \{\n            r = 1\n        \}\n        case(1) \{\n            r += 10\n            break\n        \}\n        case(_) \{\n            r = -1\n")
        has_text(t, text, "    c_switch(s.kind) \{\n        case(3) \{\n            r += 300\n            break\n")
        // every arm returns and one is the default: das reads the if-chain it expands to as returning
        has_text(t, text, "        case(_) \{\n            return cstr(\"none\")\n        \}\n    \}\n\}\n")
        has_text(t, text, "        case(color.GREEN, color.BLUE) \{\n")
        // an arm ending in an `if` whose arms return falls through for the macro: the zero return stays
        has_text(t, text, "        case(_) \{\n            return 7\n        \}\n    \}\n    return 0\n\}\n")
        // an enum value with no enumerator keeps the spelled chain
        has_text(t, text, "    let _cond = c\n    if (_cond == color.RED) \{\n")
        has_text(t, text, "                    case(0) \{\n                        continue\n                    \}\n")
        has_text(t, text, "                acc += 100\n            \}\n            case(_) \{\n                acc += 1000\n")
        has_text(t, text, "            case(7) \{\n                return acc + i\n")
        // `_` is the macro's default, so a C name `_` is no das one
        has_text(t, text, "(var fallthrough : int; var _c__ : int)")
        t |> equal(text |> find("_flag") < 0, true, text)
    }
}

// P9.11: a `do` whose test hoists nothing is `c_do_while (c) { body }`, c_runtime's shape macro
def p9_do_while_fixtures(t : T?) {
    t |> run("a do whose test hoists nothing is c_do_while (c) \{ body \}; break, continue, return and goto in the body keep C's meaning; a test that hoists keeps the spelled loop") @(t : T?) {
        var text : string
        check_fixture(t, "p9_do_while", text)
        has_text(t, text, "require c_runtime/c_do_while\n")
        has_text(t, text, "    c_do_while(i < n) \{\n        i++\n        if (i == stop) \{\n            break\n        \}\n        if (i == bail) \{\n            return -1\n")
        // an inner do's continue is its own; the switch's continue reaches the do's test
        has_text(t, text, "        var j : int = 0\n        c_do_while(j < 2) \{\n            j++\n            if (j == 1) \{\n                continue\n")
        has_text(t, text, "        c_switch(i % 4) \{\n            case(0) \{\n                continue\n            \}\n")
        has_text(t, text, "                acc += 1\n                break\n            \}\n        \}\n        acc += 1000\n    \}\n")
        has_text(t, text, "    c_do_while(c != '\\n' && c != 0) \{\n")
        has_text(t, text, "    c_do_while(p9_do_while__next(addr(k)) < n) \{\n        passes++\n    \}\n")
        // a test that hoists statements: the bottom test without a continue, the flag with one
        has_text(t, text, "    while (true) \{\n        passes += 2\n        let _t0 = j\n        j++\n        if (!(_t0 < n)) \{\n            break\n")
        has_text(t, text, "    var _first = true\n    while (true) \{\n        if (!_first) \{\n            q--\n")
        // a body that always leaves, and `while (0)`, take no test
        has_text(t, text, "    while (true) \{\n        r = n * 2\n        break\n    \}\n")
        has_text(t, text, "        r += 7\n        break\n    \}\n")
        has_text(t, text, "    c_do_while(i < n) \{\n        i++\n        if (i == 3) \{\n            goto label 1\n")
    }
}

// P9.10: `!x` of a value that is no truth value is the inverted zero test; a truth value read as
// an int is `int_of(c)`
def p9_truth_fixtures(t : T?) {
    t |> run("!x is x == 0, p == null, f == 0.0f, int(e) == 0 for every scalar, NaN and volatile included; !!x is x != 0; a loop exit is the inverse test; a truth read as an int is int_of(c)") @(t : T?) {
        var text : string
        check_fixture(t, "p9_truth", text)
        has_text(t, text, "require c_runtime/int_of\n")
        has_text(t, text, "    if (l.dx == 0) \{\n        return int_of(l.dy > 0)\n    \}\n")
        has_text(t, text, "    return int_of(a == 0) + 2 * int_of(u == 0) + 4 * int_of(p == null) + 8 * int_of(f == 0.0f) + 16 * int_of(d == 0.0lf) + 32 * int_of(int(c) == 0) + 64 * int_of(ch == 0) + 128 * int_of(c_volatile_load(p9_truth__vol) == 0)\n")
        has_text(t, text, "    x += int_of(a < b)\n    x |= int_of(!(a < b))\n    x += int_of(a != 0) * 10\n")
        has_text(t, text, "let flag : boolean = enum_from_int(type<boolean>, int_of(a > b))\n")
        has_text(t, text, "    let from_bool : int = int_of(t)\n")
        has_text(t, text, "    return int_of(!t)\n")
        // a loop's exit test is the inverse zero test
        has_text(t, text, "        n--\n        if (_t0 == 0) \{\n            break\n")
        t |> equal(text |> find("? 1 : 0") < 0, true, text)
        t |> equal(text |> find("!(l.dx != 0)") < 0 && text |> find("!(a != 0)") < 0, true, text)
    }
}

// P9.9: a pointer step is `p++`/`p--`, a pointer's compound store `p += n`/`p -= n`, a
// dereference `*p`, parenthesized under a postfix
def p9_ptr_step_fixtures(t : T?) {
    t |> run("a pointer step and a pointer's compound store are das's own on every lvalue kind and count type; a dereference is *p, (*p) under a postfix") @(t : T?) {
        var text : string
        check_fixture(t, "p9_ptr_steps", text)
        has_text(t, text, "    p += n\n    p += k\n    p += u\n    p += l\n    p -= n + 1\n    p -= 2\n    p -= k\n    p++\n    p--\n")
        has_text(t, text, "    var _t0 = p\n    p++\n    var before : int? = _t0\n    p--\n    var after : int? = p\n")
        has_text(t, text, "    s.p += 4\n    s.p++\n    sp.p -= 1\n    sp.p++\n")
        has_text(t, text, "    arr[1] += 6\n    arr[1]--\n")
        has_text(t, text, "    *pp += 3\n    (*pp)++\n")
        has_text(t, text, "    un.p += 7\n    un.p++\n")
        has_text(t, text, "    *q = 40\n    (*q)++\n    *q += 2\n    let a : int = 86 / *q + 3 * *q - *q\n")
        has_text(t, text, "    let b : int = *(r - 1) + **pp\n")
        has_text(t, text, "(*row)[2])\n")
        has_text(t, text, "        dst++\n        var _t2 = src\n        src++\n        *_t1 = *_t2\n")
        // the decay of a dereferenced row is the row pointer itself, no element read
        has_text(t, text, "int(crt::strlen(reinterpret<uint8?>(addr(p9_ptr_steps__rows[1]) + -(1))))")
        t |> equal(text |> find("deref(") < 0, true, text)
    }
}

// P9.7: a string literal is `cstr("...")`, which expands in place to the literal's reinterpret
def p9_cstr_fixtures(t : T?) {
    t |> run("a string literal is cstr(\"...\") in a function and a global initializer, no unsafe around it; a C function named cstr is cstr1, its calls with it") @(t : T?) {
        var text : string
        check_fixture(t, "p9_cstr", text)
        has_text(t, text, "require c_runtime/cstr\n")
        has_text(t, text, "fixed_array<uint8?>(cstr(\"zero\"), cstr(\"one\"), unsafe(addr(c2das_empty[0])))\n")
        has_text(t, text, "    var p : uint8? = cstr(\"lit\\tab\")\n")
        // the program's own `cstr` takes the first free name and the literal (`ARCHITECTURE_EMITTER_TEXT.md#emitted-names`)
        has_text(t, text, "printf(cstr(\"%s %s %s [%s] %d\\n\"), p, cstr1(cstr(\"xyz\")), ")
        has_text(t, text, "int(cstr(\"abc\")[1])")
        t |> equal(text |> find("reinterpret<uint8?>(\"") < 0, true, text)
    }
}

// P9.5: a `#define` constant whose body names other constants is a `let` over their names,
// recursively, and a constant a function-like macro's body names is its name
def p9_compound_define_fixtures(t : T?) {
    t |> run("a compound #define is a let over the names of the constants its body names, each declared before it; one in a function-like macro's body is named; two expansions side by side, a piece of a body, a function-like macro's body and a system header's macro are not") @(t : T?) {
        var text : string
        check_fixture(t, "p9_compound_defines", text)
        has_text(t, text, "let private POS_OP = 0\nlet private SIZE_OP = 7\nlet private POS_A = POS_OP + SIZE_OP\nlet private SIZE_A = 8\nlet private MASK_A = ~(~0u << uint(SIZE_A))\nlet private POS_K = POS_A + SIZE_A\n")
        // a constant inside a function-like macro's expansion is named, a shift count in a conversion
        has_text(t, text, "def private GETARG_A(i) => int((i >> uint(POS_A)) & MASK_A)\n")
        has_text(t, text, "    return GETARG_A(i) + POS_K\n")
        // `#define TWO_ONES (ONE + ONE)`: the sum is two expansions of `ONE`, never `ONE` itself
        has_text(t, text, "let private ONE = 1\nlet private TWO_ONES = ONE + ONE\nlet private ONES_PLUS = ONE + ONE + 3\nlet private MIX = POS_K + SIZE_OP + 1\n")
        // the C-IR names the literals alone: `ONE + ONE` and `POS_K + SIZE_OP` (spelled from a later
        // `#define` to an earlier one) are no macro's body, which the emitter's first-use value hides
        let cir = fread(path_join(work_root, "p9_compound_defines/p9_compound_defines.cir.json"))
        t |> equal(length(split(cir, "\"macro\": \"ONE\"")) - 1, 4, "ONE")
        t |> equal(length(split(cir, "\"macro\": \"POS_K\"")) - 1, 4, "POS_K")
        // a piece of `#define SUM 1 + 2`, the body of `ZERO()` and stdio's `EOF` keep their values
        has_text(t, text, "let private SUM_TIMES = 1 + 2 * 3\nlet private AFTER_ZERO = 0 + 5\nlet private BELOW_EOF = -1 - 1\n")
        // a body on a continued line, before a comment, named inside another body
        has_text(t, text, "let private SPREAD = POS_K * 2\nlet private SPREAD_PLUS = SPREAD + 1\n")
        // a global's initializer keeps the value
        has_text(t, text, "var private p9_compound_defines__start : int = 0 + 7 + 1\n")
    }
}

// P9.4: a literal converted to a type das spells with a suffix is the suffixed literal
def p9_literal_fixtures(t : T?) {
    t |> run("a literal converted to int64, uint64, uint, uint8, double or float is the suffixed literal; int16, uint16 and int8, a value out of range, a named constant and a character literal keep the conversion") @(t : T?) {
        var text : string
        check_fixture(t, "p9_literals", text)
        has_text(t, text, "    let a : int64 = 0l\n    let b : int64 = -1l\n    let c : int64 = 4096l\n    let d : uint64 = 1ul\n    let u : uint = 333772u\n    let k : uint8 = 7u8\n")
        has_text(t, text, "    let ch : uint8 = uint8('a')\n    let s : int16 = int16(5)\n    let us : uint16 = uint16(9)\n    let sc : int8 = int8(-3)\n")
        has_text(t, text, "    let h : double = p9_literals__half(10.0lf)\n    let f : float = 3.0f\n    let sh : int64 = int64(SHIFT)\n")
        has_text(t, text, "    let neg : uint = uint(-1)\n    let wide : uint8 = uint8(300)\n")
        has_text(t, text, "int_of(n > 4ul), m - -1l, flip, double(exact), double(past))")
        // a negated negative literal is no decrement
        has_text(t, text, "    let flip : int64 = -(-1l)\n")
        // a float holds every integer to 2^24 exactly; past it the conversion stays
        has_text(t, text, "    let exact : float = 16777216.0f\n    let past : float = float(16777217)\n")
    }
}

// P9.3: the C author's parentheses around an operand stay; a macro body's only around a shift or a
// bitwise operator
def p9_paren_fixtures(t : T?) {
    t |> run("an operand the C source parenthesizes keeps its parentheses, a lone name and a whole right-hand side do not; a macro body keeps them around a shift or a bitwise operator only") @(t : T?) {
        var text : string
        check_fixture(t, "p9_parens", text)
        has_text(t, text, "let s : int = 1 << (b - 1)\n")
        has_text(t, text, "let v : int = a + (b * c)\n")
        has_text(t, text, "let q : int = (a < b) ? (a + 1) : (b - 1)\n")
        has_text(t, text, "let w : int = a\n")
        has_text(t, text, "let x : int = a + b\n")
        has_text(t, text, "let r : int = a * c\n")
        has_text(t, text, "let m : uint = (u & (~(~0u << 4u) << 4u)) >> 4u\n")
        // the macros fold (P9.19): their defs' bodies keep the parentheses around a shift alone
        has_text(t, text, "def private TWICE(x) => x * 2\n")
        has_text(t, text, "def private IS(o; t) => o == t\n")
        has_text(t, text, "def private VARIANT(t; v) => t | (v << 4)\n")
        has_text(t, text, "let y : int = TWICE(a + 1)\n")
        has_text(t, text, "let k : int = int_of(IS(a, 3) && IS(b, 4))\n")
        has_text(t, text, "let z : int = VARIANT(3, 1) + 1\n")
    }
}

// P9.2: a block that declares nothing is its statements, and a zero `return` das reads as dead goes
def p9_plain_block_fixtures(t : T?) {
    t |> run("a plain block, a case arm's and a `for`'s scope block lose their braces; one that declares or holds a label keeps them") @(t : T?) {
        var text : string
        check_fixture(t, "p9_plain_blocks", text)
        has_text(t, text, "    var s : int = 0\n    s += a\n    s += b\n    \{\n")
        has_text(t, text, "    \{\n        // a block that declares keeps its braces\n        let t : int = s * 2\n        s += t\n    \}\n")
        has_text(t, text, "        case(1) \{\n            return b\n        \}\n")
        has_text(t, text, "    i = 1\n    while (i < 50) \{\n")
        has_text(t, text, "    \{\n        var j : int = 1\n        while (j < 50) \{\n")
        has_text(t, text, "    var t : int = 0\n    \{\n        label 1:  // again\n")
    }
    t |> run("a zero `return` after an `if` chain whose arms return, or a loop whose body returns, goes; after a nested return or a `break` it stays (F101)") @(t : T?) {
        var text : string
        check_fixture(t, "p9_plain_blocks", text)
        has_text(t, text, "            return null\n        \}\n    \}\n\}\n")
        has_text(t, text, "            return -n\n        \}\n    \}\n\}\n")
        has_text(t, text, "        n += 3\n    \}\n    return 0\n\}\n")
        has_text(t, text, "        return 1\n    \}\n    return 0\n\}\n")
    }
}

def p7_readable_fixtures(t : T?) {
    t |> run("a C character literal is a das one, a case label too, escapes included; a case a number labels and a multi-character constant stay numbers") @(t : T?) {
        var text : string
        check_fixture(t, "p7_chars", text)
        has_text(t, text, "    c_switch(c) \{\n        case('s') \{\n            return 1\n        \}\n        case('%') \{\n")
        has_text(t, text, "        case('\\n') \{\n")
        has_text(t, text, "        case('\\\\') \{\n")
        has_text(t, text, "        case('\\'') \{\n")
        has_text(t, text, "        case(38) \{\n")
        has_text(t, text, "        case('\\a') \{\n")
        has_text(t, text, "crt::strchr(fmt, '%')")
        has_text(t, text, "let q : uint8 = uint8('\\'')")
        has_text(t, text, "*p == '\{' || *p == '\}'")
        has_text(t, text, "*p != '\\0'")
        has_text(t, text, "'\\t', p7_chars__kind('&'), '\\x7f')")
        has_text(t, text, "'7' - '0'")
        has_text(t, text, "let digit : int = fmt[0] == 'a' ? '7' - '0' : 0")
        has_text(t, text, "\"), '\\xff', 24930, 'x', digit)")
    }
    t |> run("the C comments land as `//` lines above the statement of their line, a block comment line by line") @(t : T?) {
        var text : string
        check_fixture(t, "p7_comments", text)
        has_text(t, text, "var private p7_comments__unused_global : int = 3\n\n// sum of the odd numbers below n\n// (a block comment over lines, right above the function)\ndef private p7_comments__odd_sum(n : int) : int \{\n    // the running sum\n    var s : int = 0\n    // walk every number\n    for (i in range(n)) \{\n")
        has_text(t, text, "            // skip the even ones\n            continue\n")
        has_text(t, text, "        // add the odd one,\n        // over two lines\n        s += i\n")
        has_text(t, text, "    // \"a // inside\" stays one comment\n    return s\n")
        has_text(t, text, "    var t : uint8? = cstr(\"not /* a comment */ here\")\n    // print it\n")
        // an apostrophe in `#if 0` prose leaves the later lines' comments on their own lines; a
        // GNU-style header's comment stands above the specifiers' line
        has_text(t, text, "// the sign of n, in GNU style\ndef private p7_comments__sign_of(n : int) : int \{\n")
        has_text(t, text, "        case(0) \{\n            // zero\n            r = 0\n            break\n        \}\n        case(_) \{\n            // the rest\n            if (n > 0) \{\n")
        has_text(t, text, "            \} else \{\n                // not positive\n                // negative\n                r = -1\n")
        has_text(t, text, "    // the sign\n    return r\n")
        t |> equal(text |> find("a global's comment") < 0, true, text)
        t |> equal(text |> find("P7.0j") < 0, true, text)
    }
    t |> run("a #define constant a function uses is a module let of its name; a function-like macro, a system header's, a das builtin's name and a global's initializer keep the value") @(t : T?) {
        var text : string
        check_fixture(t, "p7_defines", text)
        has_text(t, text, "let private TNUMBER = 3\nlet private VNUMINT = TNUMBER | (0 << 4)\nlet private MAXCALLS = 200\nlet private VNUMFLT = TNUMBER | (1 << 4)\nlet private _c_match = 7\nlet private HALF = 0.5lf\n\n")
        has_text(t, text, "    if (tt == VNUMINT) \{\n        return calls >= uint(MAXCALLS) ? 1 : 2\n")
        has_text(t, text, "        return _c_match\n")
        has_text(t, text, "def private makevariant(t; v) => t | (v << 4)\n")
        has_text(t, text, "    return makevariant(1, 2)\n")
        has_text(t, text, "let h : double = HALF * 4.0lf + 3.0lf")
        has_text(t, text, "var private p7_defines__start : int = 11\n")
        has_text(t, text, "return 2147483647 == 2147483647 ? 0 : 1")
        // `#define SUM 1 + 2` in `SUM * 3`: no piece of the body takes the name
        has_text(t, text, "        return 1 + 2 * 3 + 1 + 2\n")
        t |> equal(text |> find("SUM") < 0, true, text)
    }
}

def p7_goto_into_fixtures(t : T?) {
    t |> run("goto into a body: an if, loop or switch on the way spelled open with das labels and gotos, Duff's device a goto chain into its case labels") @(t : T?) {
        var text : string
        check_fixture(t, "p7_goto_into", text)
        // Duff's device: the condition once, a goto per case label, the do-while open
        has_text(t, text, "    let _cond = count % 8\n    if (_cond == 0) \{\n        goto label 2\n    \} elif (_cond == 7) \{\n        goto label 3\n")
        has_text(t, text, "    \} else \{\n        goto label 1\n    \}\n    label 2:  // case 0\n    label 10:  // do\n")
        has_text(t, text, "    copied++\n    n--\n    if (n > 0) \{\n        goto label 10\n    \}\n    label 1:  // switch end\n")
        // a for entered mid-body: `continue` a goto to the increment, `break` one to the end
        has_text(t, text, "    i = 0\n    label 2:  // for\n    if (!(i < 10)) \{\n        goto label 4\n    \}\n    if (i == 2) \{\n        goto label 3\n    \}\n")
        has_text(t, text, "    if (sum > 600) \{\n        goto label 4\n    \}\n    label 3:  // for next\n    i++\n    goto label 2\n    label 4:  // for end\n")
        // the arm no goto enters stays a branch that jumps past the entered one
        has_text(t, text, "    if (x > 0) \{\n        r = 1\n        goto label 2\n    \}\n    r = 2\n    label 1:  // other\n")
        // two loops down: both open, the inner one's end the outer one's increment
        has_text(t, text, "    label 4:  // while\n    if (!(j < 3)) \{\n        goto label 5\n    \}\n    label 1:  // deep\n")
        has_text(t, text, "    label 5:  // while end\n    i++\n    goto label 2\n")
        // F_CastTicker: two `if` levels open, the arm the goto leaves from keeps its branch
        has_text(t, text, "    if (p7_goto_into__attacking == 0) \{\n        goto label 2\n    \}\n    if (!(p7_goto_into__frames == 5 || p7_goto_into__state == 9)) \{\n        goto label 3\n    \}\n    label 1:  // stopattack\n")
        // P_SlideMove: the entered arm returns, the code after the `if` its end label's
        has_text(t, text, "    return hits * 100 + v\n    label 3:  // end if\n    v++\n")
        // a goto that enters no body leaves every construct structured
        has_text(t, text, "    if (tics == 0) \{\n        p7_goto_into__frames = 0\n    \} else \{\n")
        // a goto into a case body: `default` a label, `break` a goto to the end, the declaration a
        // later case reads declared ahead of the gotos
        has_text(t, text, "    let _cond = x\n    var v : int\n    if (_cond == 1) \{\n        goto label 3\n    \} elif (_cond == 2) \{\n        goto label 4\n    \} else \{\n        goto label 5\n    \}\n")
        has_text(t, text, "    r = 1\n    v = 4\n    goto label 2\n    label 4:  // case 2\n")
        has_text(t, text, "    label 5:  // default\n    r = 7\n    label 2:  // switch end\n")
        // both arms entered: both flat; an unentered arm that returns or holds a label keeps its
        // braces (P8.11: F63 and lookibed/daScript#8 fixed), one that returns jumps nowhere after
        has_text(t, text, "    r += 2\n    goto label 3\n    label 4:  // else\n    r = 3\n    label 2:  // b\n")
        has_text(t, text, "    if (!(x > 0)) \{\n        return -1\n    \}\n    label 1:  // in\n    r += x\n    return r\n")
        has_text(t, text, "    if (!(x > 0)) \{\n        r = 2\n        label 2:  // again\n        r++\n        if (r < 5) \{\n            goto label 2\n        \}\n        goto label 3\n    \}\n")
        // a for with no test ends only where `break` goes; a do's `continue` reaches its test
        has_text(t, text, "    goto label 1\n    label 2:  // for\n    n += 2\n")
        has_text(t, text, "        i++\n        goto label 3\n    \}\n    n += 10\n")
        has_text(t, text, "    label 3:  // do next\n    if (i < k) \{\n        goto label 2\n    \}\n    return n\n")
        // the open for's counter lands in the function's scope under a name of its own
        has_text(t, text, "    var i1 : int = 0\n    label 2:  // for\n")
        // an arm that is a loop with no block around it: the `if` and the loop both open
        has_text(t, text, "    if (!(x > 0)) \{\n        goto label 2\n    \}\n    label 3:  // while\n")
        // an `if` that returns, with a label after it a goto from before reaches, keeps an `else`
        // the optimizer cannot fold the label into (lookibed/daScript#8); one with no such goto
        // (Duff's `if (count <= 0)`, its gotos after it) does not
        has_text(t, text, "    if (i > k) \{\n        return -i\n    \}\n    label 1:  // mid\n")
        has_text(t, text, "    if (c == 2) \{\n        return 5\n    \}\n    r = 7\n")
        has_text(t, text, "    if (count <= 0) \{\n        return 0\n    \}\n    let _cond = count % 8\n")
        // a goto out of a das loop's body, or an `if`'s arm, holding an open loop leaves that loop
        // or `if` structured: the braced block holds the open loop's labels (P8.11: F60, F63 fixed)
        has_text(t, text, "    for (r in range(3)) \{\n        var i : int = 0\n        if (k != 0) \{\n            goto label 1\n        \}\n        label 3:  // while\n")
        has_text(t, text, "    if (z != 0) \{\n        if (k != 0) \{\n            goto label 1\n        \}\n        label 3:  // while\n")
        // a branch ending in an `if` whose arms all return is guarded like one ending in `return`
        has_text(t, text, "            return 7\n        \}\n    \}\n    s = 3\n")
        // and one ending in a switch with a `default` whose every case returns
        has_text(t, text, "            case(_) \{\n                return 12\n            \}\n        \}\n    \}\n    label 1:  // out\n")
        rejects(t, "goto_into_setjmp", "#include <setjmp.h>\nstatic jmp_buf b;\nint main(void) \{ int n = 0; goto in; if (setjmp(b) == 0) \{ in: n = 5; \} else \{ n = 1; \} return n; \}\n", "a goto into an arm of a setjmp `if` is not lowered")
        rejects(t, "goto_open_redispatch", "int main(void) \{ int x = 1, n = 0; switch (x) \{ case 1: goto two; case 2: do \{ two: n++; case 3: n += 2; \} while (0); \} return n; \}\n", "that a goto from another case re-dispatches is not lowered")
    }
}

// P7.0zb: `&a[k]` of an array without the `end_index` call where the index allows it
def p7_end_index_fixtures(t : T?) {
    t |> run("`&a[k]` by default: a constant folds, any other index takes end_index; as natively under interp") @(t : T?) {
        var text : string
        check_fixture(t, "p7_end_index", text)
        // an enumerator and a literal under a cast that holds it fold as a literal does
        has_text(t, text, "    return addr(p7_end_index__a[int(Ch.CH2)])\n")
        has_text(t, text, "    return addr(p7_end_index__a[0]) + int(Ch.CH_COUNT)\n")
        has_text(t, text, "    return addr(p7_end_index__a[int(3u8)])\n")
        // a cast that changes the value keeps the call; a `_Bool` cast makes any nonzero 1, so it
        // is no constant: C means `a + 1`
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(int(uint8(260)), 4)\n")
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(int_of(4 != 0), 4)\n")
        // a plain load keeps the call unless `past_end` is `inline`
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(k, 4)\n")
        has_text(t, text, "    return addr(e.oam[0]) + end_index(e.k, 4)\n")
        t |> equal(text |> find(" == 4 ?"), -1, text)
    }
    t |> run("`&a[k]` under past_end inline: a plain load is das's own index but at the length; one past the end as natively under interp and jit, a panic past it under interp, jit and aot") @(t : T?) {
        let work = path_join(work_root, "p7_end_index_inline")
        let res <- convert("{FIXTURES}/p7_end_index.c", work, "linux", "", "", "", "", "", "", false, "", "inline")
        t |> equal(res.ok, true, res.error)
        let text = res.das_text
        // a plain load in each index type compares with the length in its own type
        has_text(t, text, "    return k == 4 ? addr(p7_end_index__a[0]) + 4 : addr(p7_end_index__a[k])\n")
        has_text(t, text, "    return k == 4u ? addr(p7_end_index__a[0]) + 4 : addr(p7_end_index__a[k])\n")
        has_text(t, text, "    return k == 4l ? addr(p7_end_index__a[0]) + 4 : addr(p7_end_index__a[k])\n")
        has_text(t, text, "    return k == 4ul ? addr(p7_end_index__a[0]) + 4 : addr(p7_end_index__a[k])\n")
        // a field, through a pointer and widened from a small integer
        has_text(t, text, "    return int(e.small) == 4 ? addr(e.oam[0]) + 4 : addr(e.oam[int(e.small)])\n")
        has_text(t, text, "    return e.k == 4 ? addr(e.oam[0]) + 4 : addr(e.oam[e.k])\n")
        // an enum variable compares as the `int` its index spells
        has_text(t, text, "    return int(c) == 4 ? addr(p7_end_index__a[0]) + 4 : addr(p7_end_index__a[int(c)])\n")
        // constants fold as by default
        has_text(t, text, "    return addr(p7_end_index__a[0]) + int(Ch.CH_COUNT)\n")
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(int_of(4 != 0), 4)\n")
        // a bitfield or a union member reads through an accessor call, and a compound, a `_Bool`
        // or a volatile index, an array with an effect or behind a volatile load keep the call
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(b.lo, 4)\n")
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(p.k, 4)\n")
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(i + j, 4)\n")
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(int_of(b), 4)\n")
        has_text(t, text, "    return addr(p7_end_index__a[0]) + end_index(c_volatile_load(vk), 4)\n")
        has_text(t, text, "    return addr(p7_end_index__next_emu().oam[0]) + end_index(k, 4)\n")
        has_text(t, text, "    return addr(c_volatile_load(vp).oam[0]) + end_index(k, 4)\n")
        // as an operand the conditional takes parentheses
        has_text(t, text, "int(int64((p7_end_index__g_emu.k == 4 ? addr(p7_end_index__a[0]) + 4 : addr(p7_end_index__a[p7_end_index__g_emu.k])) - addr(p7_end_index__a[1])))")
        let want = native("p7_end_index")
        let no_flags : array<string>
        for (tier in ["interp", "jit"]) {
            var out : string
            t |> equal(run_tier(res.das_path, tier, path_join(work_root, "end_index_{tier}"), out, CONVERTED_MODULES), want.rc, out)
            let program = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(program, want.out, tier)
        }
        // past the end (`int`, `uint`, `int64`) and below zero the conditional's own index panics
        // as the range check
        for (tier in ["interp", "jit", "aot"]) {
            for (args in [["int"], ["int", "below"], ["uint", "past", "end"], ["int64", "past", "the", "end"]]) {
                if (tier == "aot" && length(args) < 3) {
                    continue
                }
                var panicked : string
                let rc = run_tier(res.das_path, tier, path_join(work_root, "end_index_{tier}_{length(args)}"), panicked, CONVERTED_MODULES, 600.0, no_flags, args)
                t |> success(rc != 0 && panicked |> contains("out of range"), "{tier} {args}: {rc} {panicked}")
            }
        }
        let refused <- convert("{FIXTURES}/p7_end_index.c", path_join(work_root, "p7_end_index_bad"), "linux", "", "", "", "", "", "", false, "", "fast")
        t |> success(refused.error |> contains("--past-end is call or inline, not `fast`"), refused.error)
    }
    t |> run("`&a[k]`: a constant that its casts change, a cast to an enum, a floating cast or a negative enumerator keeps the call; a wide cast folds") @(t : T?) {
        let source = "enum Ch \{ CH0, CH1, CH2 \};\nenum Neg \{ NEG = -1 \};\nstatic int a[4];\nstatic int *sc(void) \{ return &a[(signed char)128]; \}\nstatic int *en(void) \{ return &a[(enum Ch)2]; \}\nstatic int *ng(void) \{ return &a[NEG]; \}\nstatic int *wide(void) \{ return &a[(long)4]; \}\nstatic int *dbl(void) \{ return &a[(long)(double)4]; \}\nint main(void) \{ return (sc() != 0) + (en() != 0) + (ng() != 0) - 3 + (wide() == &a[4]) + (dbl() == &a[4]) - 1; \}\n"
        let text = converts(t, "end_index_casts", source)
        has_text(t, text, "    return addr(end_index_casts__a[0]) + end_index(int(int8(128)), 4)\n")
        has_text(t, text, "end_index(int(Ch.CH2), 4)")
        has_text(t, text, "end_index(int(Neg.NEG), 4)")
        has_text(t, text, "    return addr(end_index_casts__a[0]) + 4\n")
        // a floating cast between them is no integer cast: the value keeps the call
        has_text(t, text, "end_index(int64(4.0lf), 4)")
    }
}

def p7_empty_case_fixtures(t : T?) {
    t |> run("a case whose body does nothing joins the next case's labels; default, a C label, a declaration, a volatile read and a nested case label keep their forms") @(t : T?) {
        var text : string
        check_fixture(t, "p7_empty_case", text)
        // an NDEBUG assert: its case joins the next one's labels
        has_text(t, text, "    c_switch(s) \{\n        case(State.NORMAL, State.STOP) \{\n            r = 1\n            break\n        \}\n        case(State.IME) \{\n")
        // a `;`, a discarded read and an empty block in a run join the first case that acts
        has_text(t, text, "    c_switch(x) \{\n        case(1, 2, 3, 4) \{\n            r = 4\n            break\n        \}\n        case(5) \{\n")
        // a default in either group, a declaration, a volatile read: an arm of its own, which falls
        // into the next (an empty one sets the flag its values match, c_runtime/c_switch.das)
        has_text(t, text, "        case(1) \{\n        \}\n        case(_) \{\n            r = 9\n            break\n        \}\n")
        has_text(t, text, "        case(_) \{\n        \}\n        case(2) \{\n            r = 2\n            break\n")
        has_text(t, text, "        case(1) \{\n            \{\n                var k : int\n            \}\n        \}\n")
        has_text(t, text, "        case(1) \{\n            let _t0 = c_volatile_load(p7_empty_case__port)\n        \}\n")
        // a label another case's goto re-dispatches to keeps the flag loop
        has_text(t, text, "        _flag ||= _cond == 1\n        _flag ||= _goto == 1  // here\n")
        // a `break` alone, a step, a call and a comma act or leave: their groups keep their arms
        has_text(t, text, "        case(1) \{\n            break\n        \}\n        case(2) \{\n            r += 10\n")
        has_text(t, text, "        case(1) \{\n            n++\n        \}\n")
        has_text(t, text, "        case(1) \{\n            p7_empty_case__bump()\n        \}\n")
        has_text(t, text, "    let n : int = 4\n    c_switch(x) \{\n        case(1) \{\n        \}\n")
        // an inert group joins the last group
        has_text(t, text, "            r = 1\n            break\n        \}\n        case(2, 3) \{\n            r = 3\n")
        // a case label in a nested block: the switch spelled open before any grouping
        has_text(t, text, "    label 2:  // case 1\n    label 3:  // case 2\n")
        let want = native("p7_empty_case")
        var out : string
        t |> equal(run_tier(path_join(path_join(work_root, "p7_empty_case"), "p7_empty_case.das"), "jit", path_join(work_root, "empty_case_jit"), out, CONVERTED_MODULES), 0, out)
        // the JIT's own log lines come first
        t |> success(out |> ends_with(want.out), "jit: {out}\nnative: {want.out}")
        // a dense switch the join leaves with no fall-through takes the jump table
        let cases = join([for (v in range(1, 9)); "case {v}: return {v * 3};"], " ")
        let dense = written_source("empty_case_dense", "empty_case_dense", "static int f(int x) \{ switch (x) \{ case 0: (void)0; {cases} \} return -1; \}\nint main(void) \{ return f(0) == 3 && f(8) == 24 && f(9) == -1 ? 0 : 1; \}\n", "")
        let jumped <- convert(dense, path_join(work_root, "empty_case_dense_out"), "linux", "", "", "", "", "", "goto")
        t |> equal(jumped.ok, true, jumped.error)
        has_text(t, jumped.das_text, "        label 1:  // case 0\n        label 2:  // case 1\n        if (_cond == 0 || _cond == 1) \{\n")
        for (tier in ["interp", "jit"]) {
            t |> equal(run_tier(jumped.das_path, tier, path_join(work_root, "empty_case_dense_{tier}"), out, CONVERTED_MODULES), 0, "{tier}: {out}")
        }
    }
}

// P7.0w: the pure `static` helpers under `inline_helpers`
def p7_inline_helpers_fixtures(t : T?) {
    t |> run("pure helpers by default: every call stays; as natively under interp") @(t : T?) {
        var text : string
        check_fixture(t, "p7_inline_helpers", text)
        has_text(t, text, "    buf[0] = p7_inline_helpers__clamp8(i)\n")
        has_text(t, text, "p7_inline_helpers__sum_sq(k, i)")
        t |> equal(text |> find(" > 255 ? "), -1, text)
    }
    t |> run("pure helpers under inline_helpers: the expression at the site, arguments evaluated once; as natively under interp, jit, exe and aot") @(t : T?) {
        let work = path_join(work_root, "p7_inline_helpers_on")
        let res <- convert("{FIXTURES}/p7_inline_helpers.c", work, "linux", "", "", "", "", "", "", false, "", "", true)
        t |> equal(res.ok, true, res.error)
        let text = res.das_text
        // the clamp is a chain of conditionals under the result's conversion; a plain argument is
        // read in place, a compound one or one with an effect lands in a temporary first
        has_text(t, text, "    buf[0] = uint8(i > 255 ? 255 : (i < 0 ? 0 : i))\n")
        has_text(t, text, "    let _t0 = -5 + i - 400\n    buf[1] = uint8(_t0 > 255 ? 255 : (_t0 < 0 ? 0 : _t0))\n")
        has_text(t, text, "    let _t1 = p7_inline_helpers__next() * 100\n    buf[2] = uint8(_t1 > 255 ? 255 : (_t1 < 0 ? 0 : _t1))\n")
        // the argument crosses at the parameter's type
        has_text(t, text, "    buf[3] = uint8(int(small) > 255 ? 255 : (int(small) < 0 ? 0 : int(small)))\n")
        // a bare `else` ends the chain, an enumerator keeps its name
        has_text(t, text, "(k > int(Lim.LIM_HI) ? int(Lim.LIM_HI) : (k < int(Lim.LIM_LO) ? int(Lim.LIM_LO) : k * 2))")
        // `return <expr>` under its own conversions
        has_text(t, text, "int((int64(int(small)) * int64(k << 16)) >> 16l)")
        has_text(t, text, "int(double(small) / 2.0lf)")
        has_text(t, text, "int((4000000000u + 500000000u) % 1000u)")
        // a helper calling a helper: the inner call's argument, a sum the outer one reads as its
        // parameter, takes a temporary when the inner body reads it twice
        has_text(t, text, "    let _t5 = k + 1\n    let _t6 = k - 1\n")
        has_text(t, text, "(k * k + i * i + k * k) + (_t5 * _t5 + _t6 * _t6 + _t5 * _t5)")
        // an argument the body never reads still runs; a truth value as the `int` it is in C
        has_text(t, text, "    let _t7 = p7_inline_helpers__next()\n    let _t8 = p7_inline_helpers__next()\n    s += (_t7 != 0 ? 1 : 2) + k + int_of(k < i && i < 100)\n")
        // a conditional arm keeps a call that would need a temporary, and inlines a plain one
        has_text(t, text, "    s += k > 1 ? p7_inline_helpers__sq(p7_inline_helpers__next()) : k * k\n")
        has_text(t, text, "    s += int_of(k > 1 && k * k > 3)\n")
        // a taken value, a global read, recursion and a pointer parameter keep their calls, and so
        // does a call evaluated for its effect alone
        has_text(t, text, "invoke(fp, 1) + p7_inline_helpers__taken(2) + p7_inline_helpers__reads_global(k) + p7_inline_helpers__fact(5) + p7_inline_helpers__deref(addr(k))")
        has_text(t, text, "    p7_inline_helpers__clamp8(i)\n")
        // an argument that is itself a call of a helper, directly or through another helper, is spelled
        // before the outer helper's parameters are bound: none of them reads the caller's `a`
        has_text(t, text, "        let _t9 = 2 + 3\n        let _t10 = 2 + 2\n        s += 1 + _t9 + (1 + _t10) + a\n")
        // a truth value crosses as C's `int`, a volatile read is one load even where the body never
        // reads its parameter, the clamp's values take the parameter's type and the result its own
        has_text(t, text, "        let _t11 = int_of(k < i)\n        let _t12 = c_volatile_load(vv)\n        let _t13 = c_volatile_load(vv)\n")
        has_text(t, text, "_t11 * _t11 + _t12 * _t12 + int(int(small) > 200 ? uint8(300) : small) + int(int(150u8) > 200 ? uint8(300) : 150u8) + int(int16(i * 1000)) + k\n")
        // the definitions stay
        has_text(t, text, "def private p7_inline_helpers__clamp8(var n : int) : uint8 \{")
        let want = native("p7_inline_helpers")
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(res.das_path, tier, path_join(work_root, "inline_helpers_{tier}"), out, CONVERTED_MODULES)
            t |> equal(rc, want.rc, "{tier}: {out}")
            t |> equal(out |> find(want.out) >= 0, true, "{tier}: {out}")
        }
    }
}

// P7.0w: the functions `inline_helpers` refuses, and a program of several files
def p7_inline_refused_fixtures(t : T?) {
    t |> run("functions that are no pure helper keep their calls under inline_helpers, each refused by one rule; as natively under interp") @(t : T?) {
        let res <- convert("{FIXTURES}/p7_inline_refused.c", path_join(work_root, "p7_inline_refused"), "linux", "", "", "", "", "", "", false, "", "", true)
        t |> equal(res.ok, true, res.error)
        let text = res.das_text
        let body = slice(text, text |> find("def c_main"))
        for (name in ["r_preinc", "r_assign", "r_comma", "r_cast", "r_three", "r_first_expr", "r_ret_sum", "r_two_assign", "r_compound", "r_other", "r_else_block", "r_else_step", "r_clamp_call", "r_kr", "r_bool", "r_bool_ret", "r_enum", "r_ptr", "r_libc", "r_odd", "r_gtaken", "r_var`va", "r_five"]) {
            has_text(t, body, "p7_inline_refused__{name}(")
        }
        has_text(t, body, " + r_extern(k)")
        // a variadic function keeps its call with no trailing argument too
        has_text(t, body, "p7_inline_refused__r_var`va(k, VaNone())")
        let want = native("p7_inline_refused")
        var out : string
        t |> equal(run_tier(res.das_path, "interp", path_join(work_root, "inline_refused_interp"), out, CONVERTED_MODULES), want.rc, out)
        t |> equal(out |> find(want.out) >= 0, true, out)
    }
    t |> run("a program of several files takes inline_helpers to each file's own helpers, but not to a name two files define; as natively under interp") @(t : T?) {
        let first = written_source("inline_two", "two_main", "int scaled(int x);\nstatic int sq(int a) \{ return a * a; \}\nstatic int cube(int a) \{ return a * a * a; \}\nint main(void) \{ return sq(3) + cube(2) + scaled(2) == 37 ? 0 : 1; \}\n", "")
        let second = written_source("inline_two", "two_scaled", "static int sq(int a) \{ return a * a * 5; \}\nstatic int inc(int a) \{ return a + 1; \}\nint scaled(int x) \{ return sq(inc(x) - 1); \}\n", "")
        let out_dir = path_join(work_root, "inline_two_out")
        let two <- convert_program([first, second], out_dir, "linux", "", "", "", "", "main", "", false, "", "", false, "", "", true)
        t |> equal(two.ok, true, two.error)
        has_text(t, two.das_text, "return sq(3) + 2 * 2 * 2 + scaled(2) == 37 ? 0 : 1")
        has_text(t, fread(path_join(out_dir, "two_scaled.das")), "    return sq(x + 1 - 1)\n")
        var out : string
        t |> equal(run_tier(two.das_path, "interp", path_join(work_root, "inline_two_interp"), out, CONVERTED_MODULES), 0, out)
    }
}

// P7.0t: under `switch_dispatch` `goto` a switch a goto from another case group re-dispatches, which
// the jump table refuses, is spelled open
def p7_flat_case_fixtures(t : T?) {
    t |> run("switch_dispatch goto: a switch a goto from another case re-dispatches is spelled open, a jump table where its values fill half their range, an elif chain elsewhere; runs as C under the interpreter and the JIT") @(t : T?) {
        let want = native("p7_flat_cases")
        t |> equal(want.rc, 0, want.out)
        let res <- convert("{FIXTURES}/p7_flat_cases.c", path_join(work_root, "flat_cases"), "linux", "", "", "", "", "", "goto")
        t |> equal(res.ok, true, res.error)
        let text = res.das_text
        t |> equal(text |> find("re-dispatch") < 0 && text |> find("_goto") < 0, true, text)
        // switch_goto's loop: a bounds guard, the jump, a goto into another case's block to its C
        // label, the last group's goto from outside the switch, the end at the loop body's end
        has_text(t, text, "        let _cond = int(p7_flat_cases__code[_t0])\n        if (_cond < 0 || _cond > 4) \{\n            goto label 9\n        \}\n        goto _cond + 4\n        label 4:  // case 0\n")
        has_text(t, text, "        label 5:  // case 1\n        acc ^= pc\n        goto label 1\n        label 6:  // case 2\n        label 1:  // l_call\n")
        has_text(t, text, "        label 9:  // no case: switch end\n        if (acc == 12345) \{\n            goto label 3\n")
        // an `if` that returns before a case label keeps an `else`: the jump names every label of
        // its table (lookibed/daScript#35)
        has_text(t, text, "            return -1\n        \}\n        goto label 9\n        label 5:  // case 1\n")
        // only the jump reaches the case labels after such an `if` when `default` comes first and
        // returns
        has_text(t, text, "    return 9\n    label 3:  // case 0\n    if (k != 0) \{\n        return 100\n    \}\n")
        // an enum jumps by its value; a value no case holds lands at default
        has_text(t, text, "    goto int(_cond) + 2\n")
        has_text(t, text, "    label 5:  // no case 3\n    label 8:  // default\n")
        // a `continue` is the loop's own
        has_text(t, text, "        if ((i & 1) != 0) \{\n            continue\n")
        // a goto from a nested switch's default to the outer one's label
        has_text(t, text, "        case(_) \{\n            goto label 1\n        \}\n    \}\n    goto label 2\n    label 5:  // case 2\n")
        // sparse, a single case value, past int: an elif chain to the case labels
        has_text(t, text, "    if (_cond == 1) \{\n        goto label 3\n    \} elif (_cond == 50) \{\n")
        has_text(t, text, "    if (_cond == 7) \{\n        goto label 3\n    \} else \{\n        goto label 4\n")
        has_text(t, text, "    if (_cond == 4000000000l) \{\n        goto label 3\n")
        for (fn in ["sparse", "single", "wide"]) {
            let at = text |> find("def private p7_flat_cases__{fn}(")
            let plain = text |> find("goto _cond", at)
            t |> success(at >= 0 && (plain < 0 || plain > text |> find("\n\}\n", at)), fn)
        }
        // holes and no default in a switch inside another: each switch's own holes before its end
        has_text(t, text, "    label 9:  // no case 1\n    label 12:  // no case: switch end\n")
        has_text(t, text, "    label 4:  // no case 1\n    label 7:  // no case: switch end\n")
        // an unsigned subject's `case -1` is its largest value, past `int`: no table, the open one's
        // elif chain and the dense one's c_switch
        for (fn, first in ["e1", "udense"], ["if (_cond == -1u) \{\n", "c_switch(u) \{\n        case(-1u) \{\n"]) {
            let at = text |> find("def private p7_flat_cases__{fn}(")
            let jump = text |> find("goto int(_cond)", at)
            t |> success(at >= 0 && text |> find(first, at) > at && (jump < 0 || jump > text |> find("\n\}\n", at)), fn)
        }
        // a table from INT_MIN jumps by the value's distance from it, open and dense
        has_text(t, text, "    goto(_cond - (-2147483647 - 1)) + 2\n")
        has_text(t, text, "        goto(_cond - (-2147483647 - 1)) + 1\n")
        // below int: the elif chain
        has_text(t, text, "    if (_cond == -3000000002l) \{\n        goto label 3\n")
        // a nested switch's `continue` above a case label: c_switch's own epilogue
        has_text(t, text, "                if (i > 3) \{\n                    continue\n                \}\n                break\n            \}\n")
        // no end label where no break reaches the end
        let nb = text |> find("def private p7_flat_cases__no_break(")
        let nb_end = text |> find("switch end", nb)
        t |> success(nb >= 0 && (nb_end < 0 || nb_end > text |> find("\n\}\n", nb)), "no_break")
        // a case group's declaration moved to the switch's level is renamed past a later block's
        has_text(t, text, "    let k1 : int = r + 3\n")
        // a switch a goto enters from outside and a goto from another case re-dispatches
        has_text(t, text, "    if (k != 0) \{\n        goto label 1\n    \}\n    let _cond = x\n")
        for (tier in ["interp", "jit"]) {
            var out : string
            t |> equal(run_tier(res.das_path, tier, path_join(work_root, "flat_cases_{tier}"), out, CONVERTED_MODULES), 0, "{tier}: {out}")
            t |> success(out |> ends_with(want.out), "{tier}: {out}")
        }
    }
}

// the shapes chibicc's sources brought (P10.0)
[test]
def test_p10_chibicc_shapes(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_p10_shapes", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("a file-scope compound literal zeroes the record members its list leaves out, the list empty or naming one member") @(t : T?) {
        for (name, source in ["p10_empty_literal", "p10_mixed_literal"], [
            "typedef struct \{ int cap; int used; \} Map;\nstruct Scope \{ struct Scope *next; Map vars; Map tags; \};\nstatic struct Scope *scope = &(struct Scope)\{\};\nint main(void) \{ return scope->vars.cap + scope->tags.used; \}\n",
            "typedef struct \{ int cap; int used; \} Map;\nstruct S \{ int n; Map m; double d; struct S *next; \};\nstatic struct S *s = &(struct S)\{.d = 1.5\};\nint main(void) \{ return s->n + s->m.used + (int)(s->d * 2) - 3 + (s->next != 0); \}\n"
        ]) {
            converts(t, name, source)
            var out : string
            let rc = run_tier(converted_path(name), "interp", work_root, out, CONVERTED_MODULES)
            t |> equal(rc, 0, "{name}: {out}")
        }
    }
    t |> run("one file's `count()` is renamed past das's `count(start = 0, step = 1)` and runs; `breakpoint(int)` keeps its name") @(t : T?) {
        let text = converts(t, "p10_no_argument", "int count(void) \{ static int i = 1; return i++; \}\nstatic int terminate(void) \{ return 2; \}\nstatic int ucount = 5;\nint breakpoint(int x) \{ return x; \}\nint main(void) \{ return count() + count() + terminate() + ucount + breakpoint(1) - 11; \}\n")
        has_text(t, text, "def count1 : int \{")
        has_text(t, text, "def breakpoint(x : int) : int \{")
        has_text(t, text, "var private p10_no_argument__ucount : int = 5\n")
        var out : string
        let rc = run_tier(converted_path("p10_no_argument"), "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
    }
    rmdir_rec(work_root)
}

[test]
def test_unnamed_record_paths(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_record_paths", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    // p7_typeof_records spells a `typeof` of an unnamed record under a declarator, whose parenthesis closes past the location
    t |> run("an unnamed record in a file whose path holds an unmatched `(` or `)` ends at its location's `:<line>:<col>)`") @(t : T?) {
        for (name in ["p9_unnamed_rows", "p7_typeof_records"]) {
            let source = fread("{FIXTURES}/{name}.c")
            for (folder in ["open(", "close)"]) {
                let at = path_join(work_root, "{name}_{folder}")
                mkdir(at)
                let c_path = path_join(at, "{name}.c")
                fwrite(c_path, source)
                let want = native_run(default_clang(), ["-w", CLANG_DIALECT, "-lm"], c_path, path_join(at, "native"), 60.0)
                t |> equal(want.built, true, want.output)
                let res <- convert(c_path, path_join(at, "das"), "linux")
                t |> equal(res.ok, true, "{name} in {folder}: {res.error}")
                var out : string
                let rc = run_tier(res.das_path, "interp", path_join(at, "das"), out, CONVERTED_MODULES, 600.0)
                t |> equal(rc, want.rc, out)
                t |> equal(out, want.output)
            }
        }
    }
    rmdir_rec(work_root)
}

[test]
def test_block_typedefs(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_block_typedefs", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("a block's typedef taking a file-scope typedef's name ends with its block: `T *` after it is the outer `T`'s pointer") @(t : T?) {
        let c_path = written_source("after_block", "td_after_block", "#include <stdio.h>\ntypedef int T;\nint main(void) \{\n    int v = 5;\n    \{\n        typedef T *T;\n        T z = &v;\n        printf(\"%d\\n\", *z);\n    \}\n    T after = 6;\n    T *pa = &after;\n    printf(\"%d %d\\n\", *pa, (int) sizeof(*pa));\n    return 0;\n\}\n", "")
        let want = native_run(default_clang(), ["-w", CLANG_DIALECT, "-lm"], c_path, path_join(work_root, "after_block_native"), 60.0)
        t |> equal(want.built, true, want.output)
        let res <- convert(c_path, path_join(work_root, "after_block_das"), "linux")
        t |> equal(res.ok, true, res.error)
        var out : string
        let rc = run_tier(res.das_path, "interp", path_join(work_root, "after_block_das"), out, CONVERTED_MODULES, 600.0)
        t |> equal(rc, want.rc, out)
        t |> equal(out, want.output)
    }
    t |> run("one expression text under a typedef name two declarations give two types, in two functions or two blocks of one, is clang's type of each") @(t : T?) {
        let at = path_join(work_root, "def_twice")
        mkdir(at)
        fwrite(path_join(at, "e3.def"), "((char *) ((T *) buf + 1) - buf)\n")
        let two_fns = written_source("def_twice", "td_def_twice3", "#include <stdio.h>\ntypedef int T;\nstatic char buf[64];\nlong f(void) \{ return (long)\n#include \"e3.def\"\n; \}\nlong g(void) \{ typedef T *T; return (long)\n#include \"e3.def\"\n; \}\nint main(void) \{ printf(\"%ld %ld\\n\", f(), g()); return (int) (f() + g()); \}\n", "")
        as_native(t, two_fns, path_join(at, "fns"))
        let one_fn = written_source("def_twice", "td_def_twice_one", "#include <stdio.h>\ntypedef int T;\nstatic char buf[64];\nlong h(void) \{ long a = (long)\n#include \"e3.def\"\n; \{ typedef T *T; return a * 100 + (long)\n#include \"e3.def\"\n; \} \}\nint main(void) \{ printf(\"%ld\\n\", h()); return 0; \}\n", "")
        as_native(t, one_fn, path_join(at, "one"))
        // an array's designated initializer lists its elements beside clang's filler
        let filled = written_source("def_twice", "td_filled", "#include <stdio.h>\ntypedef int T;\nint main(void) \{\n    T v = 7;\n    \{\n        typedef T *T;\n        T arr[3] = \{ [2] = &v \};\n        T q = arr[0] ? arr[0] : arr[2];\n        struct \{ T a; T b; \} s = \{ .b = &v \};\n        printf(\"%d %d %d\\n\", arr[0] == 0, *q, *s.b + (s.a == 0));\n    \}\n    return 0;\n\}\n", "")
        as_native(t, filled, path_join(at, "filled"))
        // a designator past a row's braces gives clang's semantic form a list of its own, which the
        // source and libclang's walk do not have: a list is its object's type, numbered by neither walk
        let elided = written_source("def_twice", "td_elided", "#include <stdio.h>\ntypedef int T;\nint main(void) \{\n    T v = 7;\n    \{\n        typedef T *T;\n        T q = &v;\n        T *arr2[2][2] = \{ [1][1] = &q \};\n        struct \{ T *a[2]; T *b; \} s = \{ .a[1] = &q, .b = arr2[1][1] \};\n        printf(\"%d %d %d\\n\", **arr2[1][1], arr2[0][0] == 0, **s.a[1] + **s.b);\n    \}\n    return 0;\n\}\n", "")
        as_native(t, elided, path_join(at, "elided"))
        // a null constant of `T *` steps by the `T` each inclusion names
        fwrite(path_join(at, "e3_null.def"), "return (long)((T *) 0 + 1);\n")
        let null_step = written_source("def_twice", "td_null_step", "#include <stdio.h>\nlong f(void) \{\n    typedef int T;\n#include \"e3_null.def\"\n\}\nlong g(void) \{\n    typedef double T;\n#include \"e3_null.def\"\n\}\nint main(void) \{ printf(\"%ld %ld\\n\", f(), g()); return 0; \}\n", "")
        as_native(t, null_step, path_join(at, "null_step"))
    }
    t |> run("a block's typedef of a twice-declared name in a file outside the program is the block's") @(t : T?) {
        let outside = path_join(work_root, "shared")
        mkdir(outside)
        fwrite(path_join(outside, "blk.inc"), "    \{ typedef T *T; T w = &v; printf(\"%d\\n\", *w + 1); \}\n")
        let prog = path_join(work_root, "prog")
        mkdir(prog)
        let c_path = path_join(prog, "outside_block.c")
        fwrite(c_path, "#include <stdio.h>\ntypedef int T;\nint main(void) \{\n    T v = 5;\n    \{ typedef T *T; T z = &v; printf(\"%d\\n\", *z); \}\n#include \"../shared/blk.inc\"\n    return 0;\n\}\n")
        as_native(t, c_path, path_join(prog, "das"))
    }
    rmdir_rec(work_root)
}

[test]
def test_fenv_round(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_fenv_round", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("a static initializer under `#pragma STDC FENV_ROUND` holds clang's fold in the pragma's mode, at file scope and in a block, through macros, lists, compound literals and integer conversions; in a function a const scalar's direct reads and a constant aggregate under the pragma hold clang's fold; everything else computes at run time in the default mode, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fenv_round", text)
        // before the pragma, and in a mode giving the default mode's value, the expression stays
        has_text(t, text, "p9_fenv_round__before : double = 1.0lf / 3.0lf\n")
        has_text(t, text, "p9_fenv_round__ne : double = 2.0lf / 3.0lf\n")
        has_text(t, text, "p9_fenv_round__up : double = 0.33333333333333337lf\n")
        has_text(t, text, "P(p = unsafe(addr(g0)), v = 0.33333333333333337lf, f = 2f / 3f)")
        has_text(t, text, "p9_fenv_round__one : double = 1.0000000000000002lf\n")
        // a floating `?:` reads no value: clang's fold of it under the pragma
        has_text(t, text, "p9_fenv_round__sel : double = 0.33333333333333337lf\n")
        has_text(t, text, "p9_fenv_round__lt : int = int_of(1.0lf / 2.0lf < 0.75lf)\n")
        has_text(t, text, "p9_fenv_round__half : double = -(1.0lf / 2.0lf)\n")
        has_text(t, text, "p9_fenv_round__sz : double = double(uint64(typeinfo sizeof(type<int>))) * 0.5lf\n")
        has_text(t, text, "p9_fenv_round__fc : float = float(0.5lf)\n")
        has_text(t, text, "p9_fenv_round__ic : int = int(0.5lf * 4.0lf)\n")
        // an unsigned fold past `int64` is spelled unsigned
        has_text(t, text, "p9_fenv_round__ubig : uint64 = 10000000000000002048ul\n")
    }
    t |> run("under `#pragma STDC FENV_ACCESS ON`, whose expressions libclang's evaluator does not fold, and `FP_CONTRACT` on and off, a static initializer is clang's fold in the pragma's mode, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fenv_round_access", text)
    }
    t |> run("a `FENV_ROUND` a header sets holds in the file including it, a `sizeof` operand included; a `.def` included as two initializers, or as a block's static in two functions and two blocks, folds in each inclusion's mode") @(t : T?) {
        as_native(t, "{FIXTURES}/p9_fenv_round_header/main.c", path_join(work_root, "fenv_round_header"))
        as_native(t, "{FIXTURES}/p9_fenv_round_header/header_only.c", path_join(work_root, "fenv_round_header_only"))
    }
    t |> run("under `FENV_ROUND` a static initializer built by macros holds clang's fold of each of its own nodes in the pragma's mode; an infinite fold is `HUGE_VAL`; a name spelling `FENV_ACCESS` is no pragma, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_macros_round", text)
        has_text(t, text, "p9_fold_macros_round__big : double = crt::HUGE_VAL\n")
        has_text(t, text, "p9_fold_macros_round__bigf : float = float(crt::HUGE_VAL)\n")
        has_text(t, text, "p9_fold_macros_round__v : double = 7.1000000000000005lf\n")
        // a NaN's payload is clang's, written as its fold (`ARCHITECTURE_DUMPER_FOLDS.md`: a NaN node is its bits)
        has_text(t, text, "p9_fold_macros_round__nanp : double = unsafe(reinterpret<double>(0x7ff8000000000005ul))\n")
    }
    t |> run("only the `FENV_ACCESS` of a `#pragma STDC` directive, across a line continuation, or of a `_Pragma` a macro gives is the pragma: an enumerator, a macro or a string spelling it keeps its text, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_access_names", text)
        has_text(t, text, "p9_fold_access_names__v : double = 7.1000000000000005lf\n")
        has_text(t, text, "p9_fold_access_names__v2 : double = 0.33333333333333337lf\n")
        has_text(t, text, "p9_fold_access_names__nan2 : double = unsafe(reinterpret<double>(0x7ff8000000000000ul))\n")
    }
    t |> run("a unit without the pragma keeps every static initializer's expression") @(t : T?) {
        let text = converts(t, "fenv_round_none", "static double a = 1.0 / 3.0;\nstatic float b = 2.0f / 3.0f;\nstatic double c = sizeof(int) / 3.0;\nstatic int k = (int)((1.0 - 1e-17) * 10);\nstatic float fb = 9007199791611905LL;\nenum \{ N3 = 3 \};\nstatic double en = N3 / 2.0;\nstatic unsigned long long u = (unsigned long long)1e19;\nint main(void) \{ return (int)(a * 3 + b * 3 + c) + k - 14 + (fb > 9007199254740992.0f) - 1 + (en == 1.5) - 1; \}\n")
        has_text(t, text, "fenv_round_none__a : double = 1.0lf / 3.0lf\n")
        has_text(t, text, "fenv_round_none__b : float = 2f / 3f\n")
        has_text(t, text, "fenv_round_none__c : double = double(uint64(typeinfo sizeof(type<int>))) / 3.0lf\n")
        has_text(t, text, "fenv_round_none__k : int = int((1.0lf - 1e-17lf) * 10.0lf)\n")
        // an integer past 2^53 the evaluation would round twice through `double`
        has_text(t, text, "fenv_round_none__fb : float = float(9007199791611905l)\n")
        has_text(t, text, "fenv_round_none__en : double = double(uint(anon_5.N3)) / 2.0lf\n")
        // a `double` past `int64` the evaluation does not convert
        has_text(t, text, "fenv_round_none__u : uint64 = uint64(1e+19lf)\n")
        var out : string
        let rc = run_tier(converted_path("fenv_round_none"), "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
    }
    rmdir_rec(work_root)
}

[test]
def test_fenv_access(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_fenv_access", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("a `FENV_ROUND` and a `FENV_ACCESS ON` a header holds fold the main file's static in the header's mode, as natively (0.33333333333333337)") @(t : T?) {
        as_native(t, "{FIXTURES}/p9_fenv_round_header/access_header.c", path_join(work_root, "fenv_round_access_header"))
    }
    t |> run("a string spelling `FENV_ACCESS` after `#pragma`, as a macro `X_Pragma`'s argument, at its start or behind other text is no pragma: its character folds in the pragma's mode, as natively (23.333333333333336)") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_access_strings", text)
    }
    t |> run("a `#pragma STDC FENV_ACCESS ON` split by a CRLF line continuation, or with tabs between its words, is the pragma, as natively") @(t : T?) {
        let dir = path_join(work_root, "access_blanks")
        mkdir(dir)
        let main = "static double third = 1.0 / 3.0;\nint main(void) \{ printf(\"%.17g\\n\", third); return 0; \}\n"
        let crlf = path_join(dir, "crlf.c")
        fwrite(crlf, replace("#include <stdio.h>\n#pragma STDC FENV_ROUND FE_UPWARD\n#pragma STDC \\\n  FENV_ACCESS ON\n{main}", "\n", "\r\n"))
        as_native(t, crlf, path_join(dir, "crlf"))
        let tabs = path_join(dir, "tabs.c")
        fwrite(tabs, "#include <stdio.h>\n#pragma STDC FENV_ROUND FE_UPWARD\n#pragma\tSTDC\tFENV_ACCESS ON\n{main}")
        as_native(t, tabs, path_join(dir, "tabs"))
    }
    t |> run("a `#pragma STDC FENV_ACCESS ON` a macro gives through `_Pragma(#x)`, in a block and at file scope, is the pragma: the statics after it fold in FE_UPWARD, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_access_macro", text)
        has_text(t, text, "p9_fold_access_macro__third : double = 0.6666666666666667lf\n")
    }
    t |> run("under `FENV_ACCESS ON` a static-storage variable of a header outside the program, which the unit's walk does not register, leaves the program's statics joined to their own folds, as natively") @(t : T?) {
        let outside = path_join(work_root, "access_shared")
        mkdir(outside)
        fwrite(path_join(outside, "k.h"), "static int k_outside = 3;\n")
        let prog = path_join(work_root, "access_prog")
        mkdir(prog)
        let c_path = path_join(prog, "main.c")
        fwrite(c_path, "#include <stdio.h>\n#include \"../access_shared/k.h\"\n#pragma STDC FENV_ROUND FE_UPWARD\n#pragma STDC FENV_ACCESS ON\nstatic double third = 1.0 / 3.0;\nint main(void) \{ printf(\"%.17g\\n\", third); return 0; \}\n")
        as_native(t, c_path, path_join(prog, "das"))
    }
    t |> run("a static fold to negative infinity (FE_DOWNWARD `-3.4028235e38` as `float`) and a negative NaN fold keep their sign, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_neg_inf", text)
        check_fixture(t, "p9_fold_neg_nan", text)
    }
    rmdir_rec(work_root)
}

[test]
def test_const_shift(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_const_shift", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("an integer static initializer holds clang's fold where das computes another value: a shift count past the width or negative, `INT_MIN / -1`, at file scope, in a block, in a `const` global, struct, array and compound-literal items, through enumerators and `?:`; an initializer das computes as clang folds keeps its spelling; run-time shifts mask the count as the hardware does, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_const_shift", text)
        has_text(t, text, "p9_const_shift__s1 : int = -2147483647 - 1\n")
        has_text(t, text, "p9_const_shift__u1 : uint = 2147483648u\n")
        has_text(t, text, "p9_const_shift__m3 : int = -2147483647 - 1\n")
        has_text(t, text, "p9_const_shift__o5 : int = -2147483647 - 1\n")
        // a value das computes as clang folds it keeps the expression
        has_text(t, text, "p9_const_shift__s3 : int = 1 << 31\n")
        has_text(t, text, "p9_const_shift__r3 : int = int(1u8) << 9\n")
        has_text(t, text, "p9_const_shift__o6 : int = (-2147483647 - 1) % -1\n")
        has_text(t, text, "p9_const_shift__d1 : int = -7 / 2\n")
        has_text(t, text, "p9_const_shift__m1 : int = (-2147483647 - 1) | 1\n")
        has_text(t, text, "p9_const_shift__m5 : int = int(anon_0.E3) | 4\n")
        has_text(t, text, "p9_const_shift__m6 : uint64 = uint64(typeinfo sizeof(type<int>)) * 2ul\n")
        has_text(t, text, "p9_const_shift__w1 : uint64 = (18446744073709551615ul / 3ul) >> 62ul\n")
        has_text(t, text, "p9_const_shift__w2 : uint64 = 18446744073709551615ul % 10ul\n")
        has_text(t, text, "p9_const_shift__w3 : int = int_of(18446744073709551615ul > 1ul) + int_of(1ul < 18446744073709551615ul) + int_of(18446744073709551615ul <=")
        has_text(t, text, "1ul) + int_of(5 == 0) + (~3 & 15) + int_of(1 != 0 &&")
        has_text(t, text, "p9_const_shift__w4 : int = int(int8(300)) + int(uint8(-1 % 7)) + (-5 >> 1) + (int(anon_0.E3) ^ 1)\n")
        has_text(t, text, "p9_const_shift__w5 : uint64 = uint64(1e+19lf)\n")
        has_text(t, text, "p9_const_shift__w6 : uint64 = 18446744073709551615ul >> 60ul\n")
        has_text(t, text, "p9_const_shift__m4 : int = 1 != 0 ? -2147483647 - 1 : 2\n")
        has_text(t, text, "p9_const_shift__o1 : int = 2147483647 + 1\n")
        has_text(t, text, "p9_const_shift__o4 : int = -(-2147483647 - 1)\n")
    }
    t |> run("a static initializer built by macros holds clang's fold of each of its own nodes, joined by tree position under its variable: X-macro tables, a macro body over an argument, shifts through macro arguments three deep, token pasting, designators out of order, elided braces, `?:`, `.def` inclusions and block statics expanded twice, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_macros", text)
        // each X-macro item keeps its own expression; a macro body keeps its operator
        has_text(t, text, "p9_fold_macros__t : int[3] = fixed_array(10 * 1 + 1, 10 * 2 + 1, 10 * 3 + 1)\n")
        has_text(t, text, "p9_fold_macros__u : double[3] = fixed_array(1.5lf * 1.0lf, 1.5lf * 2.0lf, 1.5lf * 3.0lf)\n")
        has_text(t, text, "p9_fold_macros__w : int = 4 * 2\n")
        has_text(t, text, "p9_fold_macros__mk : int = 1 + 3\n")
        // a shift through a macro argument is clang's fold
        has_text(t, text, "p9_fold_macros__a1 : int = -2147483647 - 1\n")
        has_text(t, text, "p9_fold_macros__a2 : int = -2147483647 - 1\n")
        has_text(t, text, "p9_fold_macros__a3 : int = -2147483647 - 1\n")
        has_text(t, text, "p9_fold_macros__arr : int[3] = fixed_array(1 << 3, 0, 4)\n")
        has_text(t, text, "p9_fold_macros__o : Out = Out(h = -2147483647 - 1, _c_in = fixed_array(In(), In(p = 5, q = -2147483647 - 1)), z = -2147483647 - 1)\n")
        has_text(t, text, "p9_fold_macros__cond2 : int = -2147483647 - 1\n")
    }
    t |> run("a list item whose node libclang exposes otherwise (`__builtin_choose_expr`, `__builtin_expect`) is paired by tree position, or takes the fold of the node enclosing it; a designated X-macro table whose items share every token's place is clang's fold") @(t : T?) {
        let text = converts(t, "fold_join_unexposed", "#define LIST X(0) X(1) X(2)\n#define X(n) [2 - n] = 1 << 40,\nstatic int t[] = \{ LIST \};\nstatic int c0 = __builtin_choose_expr(1, 1 << 40, 0);\nstatic int c2[] = \{ 2, __builtin_choose_expr(0, 0, 3 << 33) \};\nstatic int e1 = __builtin_expect(1 << 40, 0) + 1;\nint main(void) \{ return (t[0] == t[2]) + (c0 < 0) + (c2[1] < 0) + (e1 < 0) - 4; \}\n")
        has_text(t, text, "fold_join_unexposed__t : int[3] = fixed_array(-2147483647 - 1, -2147483647 - 1, -2147483647 - 1)\n")
        has_text(t, text, "fold_join_unexposed__c0 : int = -2147483647 - 1\n")
        has_text(t, text, "fold_join_unexposed__c2 : int[2] = fixed_array(2, -2147483647 - 1)\n")
        has_text(t, text, "fold_join_unexposed__e1 : int = int(int64(-2147483647 - 1) + 1l)\n")
        var out : string
        let rc = run_tier(converted_path("fold_join_unexposed"), "interp", work_root, out, CONVERTED_MODULES)
        t |> equal(rc, 0, out)
    }
    t |> run("a static NaN or infinite fold is spelled as das compiles it with native's bits: `0.0 / 0.0` the positive quiet NaN, `NaN * -1.0` (das's own folding flips its sign) the NaN operand's sign, an overflow `HUGE_VAL`, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_nan", text)
        has_text(t, text, "p9_fold_nan__d2 : double = unsafe(reinterpret<double>(0x7ff8000000000000ul))\n")
        has_text(t, text, "p9_fold_nan__f2 : float = unsafe(reinterpret<float>(0x7fc00000u))\n")
        has_text(t, text, "p9_fold_nan__lit : double = crt::HUGE_VAL\n")
    }
    t |> run("a `long double` static folds as the `double` it is (docs/c-ir-spec.md:65) in every FENV_ROUND mode, as the `-mlong-double-64` native build gives: `1.0L / 3.0L` upward 0.33333333333333337, not the 80-bit fold's 0.33333333333333331") @(t : T?) {
        let name = "p9_fold_long_double"
        let want = native_run(default_clang(), ["-w", CLANG_DIALECT, "-mlong-double-64", "-lm"], "{FIXTURES}/{name}.c", path_join(work_root, "{name}_native"), 60.0, array<string>())
        t |> equal(want.built, true, want.output)
        var text : string
        let have = converted(t, name, text)
        t |> equal(have.out, want.output)
        t |> equal(have.rc, want.rc)
        has_text(t, text, "p9_fold_long_double__x : double = 0.33333333333333337lf\n")
        has_text(t, text, "p9_fold_long_double__one : double = 1.0lf\n")
    }
    rmdir_rec(work_root)
}

[test]
def test_static_conversions(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_static_conversions", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("a static conversion of a floating operand to an integer or enum type is clang's fold in a unit without FENV_ROUND: a value outside the type saturates, a NaN is 0, a `_Bool` compares with zero; at every boundary of every width, in lists, bit-fields, block statics and X-macro twins, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_float_int", text)
        has_text(t, text, "p9_fold_float_int__l3 : int64 = 9223372036854775807l\n")
        has_text(t, text, "p9_fold_float_int__c5 : uint8 = uint8(255)\n")
        has_text(t, text, "p9_fold_float_int__e1 : U = enum_from_int(type<U>, int(4294967295u))\n")
    }
    t |> run("a static cast or compound literal of a type named by `__typeof__` or `typeof` takes clang's fold under FE_UPWARD and of a NaN in any unit: the type's own expressions (of nested typeof, an array bound, X-macro twins) are no operand, and an unevaluated `__typeof__(1 << 40)` gives no fold, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_typeof", text)
        has_text(t, text, "p9_fold_typeof__g1 : double = 0.33333333333333337lf\n")
        check_fixture(t, "p9_fold_typeof_nan", text)
        has_text(t, text, "p9_fold_typeof_nan__n : double = unsafe(reinterpret<double>(0x7ff8000000000000ul))\n")
    }
    t |> run("a static signaling NaN `double` keeps its quiet bit clear (`__builtin_nans`, a payload, a negation, a list item), an operation on it is quiet, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_nans", text)
        has_text(t, text, "p9_fold_nans__a : double = unsafe(reinterpret<double>(0x7ff4000000000000ul))\n")
    }
    rmdir_rec(work_root)
}

[test]
def test_fold_places(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_fold_places", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("two designated items ending at one token whose first tokens differ (`[1] = A TAIL, [0] = B TAIL`) each hold their own fold, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_same_end", text)
    }
    t |> run("list items alike in shape, first token and end whose folds differ are placed as C places them: by a designation's index or member, a union's one member, a later designation over an earlier one, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_designated", text)
    }
    t |> run("list items whose folds differ are paired leaf by leaf, by shape, type and token places, wherever C places them: a range, two designators, a member path, an anonymous member, elided braces, overlapping ranges, an enumerator spelled twice in an item, once in its designation (a10), a cast's type, an `offsetof`'s member, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_leaves", text)
    }
    t |> run("a floating builtin call in a static initializer (`-__builtin_nan(\"5\") * 1.0`) is clang's fold of it, sign and payload kept, without FENV_ROUND too, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_builtin_calls", text)
    }
    t |> run("a static initializer reading the layout of `long double` (`sizeof`, `_Alignof`) folds with `long double` as `double`, as the `-mlong-double-64` native build gives: `sizeof(long double) << 40 >> 40` is 8") @(t : T?) {
        let name = "p9_fold_layout"
        let want = native_run(default_clang(), ["-w", CLANG_DIALECT, "-mlong-double-64", "-lm"], "{FIXTURES}/{name}.c", path_join(work_root, "{name}_native"), 60.0, array<string>())
        t |> equal(want.built, true, want.output)
        var text : string
        let have = converted(t, name, text)
        t |> equal(have.out, want.output)
        t |> equal(have.rc, want.rc)
    }
    rmdir_rec(work_root)
}

[test]
def test_fold_trait_leaves(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_fold_trait_leaves", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    t |> run("list leaves alike in shape and places are told apart by the values of `__alignof__`, `__builtin_types_compatible_p` and `__builtin_classify_type`; a compound literal's list overriding an item at two levels and one with an implicit member pair the kept initializers; an enumerator inside a type operand of a designated item (`[n] = sizeof(char[n]) + n`) is no reference the dump holds: each as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_fold_trait_leaves", text)
    }
    t |> run("`offsetof`s of different records one macro expansion spells pair each node with its own cursor: two, three and one record twice in an initializer list, in an enum constant, an array bound, a case label, a block-scope expression, an automatic list and through a `.def` included twice, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_offsetof_twins", text)
    }
    t |> run("`__builtin_constant_p` calls one macro expansion spells that clang answers apart take each its instance's answer, in a static list, an enum constant, a case label, a block-scope expression and condition, an automatic list, never evaluating the argument; a static's shift over a call the evaluator leaves unfolded is clang's fold: each as the -O0 native build") @(t : T?) {
        var text : string
        check_fixture(t, "p9_constant_p_instances", text)
    }
    t |> run("`offsetof`s, `__builtin_constant_p` calls and type traits one macro expansion spells apart in an initializer list holding a designation pair by their places in the object, the dump's order, static and automatic, as natively") @(t : T?) {
        as_native(t, written_source("converted", "offsetof_designated_twins", "#include <stdio.h>\n#include <stddef.h>\nstruct S \{ char a; int c; \};\nstruct T \{ char a; long b; short c; \};\n#define L [1] = offsetof(struct S, c), [0] = offsetof(struct T, c),\nstatic int f[] = \{ L \};\nint main(void) \{ int g[] = \{ L \}; printf(\"%d %d %d %d\\n\", f[0], f[1], g[0], g[1]); return 0; \}\n", ""), path_join(work_root, "offsetof_designated_twins"))
        as_native(t, written_source("converted", "constant_p_designated_twins", "#include <stdio.h>\nstatic int a[] = \{ 5, 6 \};\n#define D(i, x) [i] = __builtin_constant_p(x),\n#define L D(1, a[0]) D(0, 3)\nstatic int f[] = \{ L \};\nint main(void) \{ int g[] = \{ L \}; printf(\"%d %d %d %d\\n\", f[0], f[1], g[0], g[1]); return 0; \}\n", ""), path_join(work_root, "constant_p_designated_twins"))
        as_native(t, written_source("converted", "trait_designated_twins", "#include <stdio.h>\n#define D(i, T) [i] = __builtin_types_compatible_p(T, int) + 2 * i,\n#define LIST D(2, char) D(0, int) D(1, short)\nstatic int f[] = \{ LIST \};\nint main(void) \{ int g[] = \{ LIST \}; printf(\"%d %d %d %d %d %d\\n\", f[0], f[1], f[2], g[0], g[1], g[2]); return 0; \}\n", ""), path_join(work_root, "trait_designated_twins"))
    }
    t |> run("twins in designated lists of every form pair by their places: array designators by enum constants, macros and expressions, member, nested and old GNU member designators, items after a designation, elided and nested braces, unions, an anonymous member, overriding items, GNU ranges (one overridden in part, over rows by macros, nested, of braced lists overridden in part), string items, a compound literal, a `.def` included twice; static and automatic, as natively") @(t : T?) {
        var text : string
        check_fixture(t, "p9_designated_twins", text)
    }
    t |> run("twins in a designated list with an excess item, which clang drops with the items after it, fail closed") @(t : T?) {
        // queue row 138: clang accepts it; the places of the items after an excess one are not computed yet
        rejects(t, "excess_item_twins", "#define TT(T) __builtin_types_compatible_p(T, int)\n#define L [1] = TT(int) + 1, TT(char) + 2, [0] = TT(int) + 3\nstatic int s[2] = \{ L \};\nint main(void) \{ return s[1] - 2; \}\n", "whose place in the object is not computed")
    }
    rmdir_rec(work_root)
}

[test(description = "character constants run as natively: a wide one past `int` held in `int` (`L'\\x80000000'` -2147483648), multi-character ones, the escapes, UCNs, in every position, and msvc's 16-bit unsigned `wchar_t` (the native build's `-fshort-wchar`)", timeout = 900)]
def test_char_constants(t : T?) {
    var dir_error : string
    work_root = create_temp_directory("c2das_char_constants", dir_error)
    if (!empty(dir_error)) {
        t |> failure(dir_error)
        return
    }
    let runs <- [("p9_char_constants", "linux"), ("p9_char_constants_wide16", "linux"), ("p9_char_constants_wide16", "msvc")]
    for (r in runs) {
        let fixture = "{FIXTURES}/{r._0}.c"
        var inscope flags <- r._1 == "msvc" ? ["-w", CLANG_DIALECT, "-fshort-wchar"] : ["-w", CLANG_DIALECT]
        let native = native_run(default_clang(), flags, fixture, path_join(work_root, "{r._0}_{r._1}_native"), 60.0)
        t |> success(native.built && native.rc == 0, native.output)
        let work = path_join(work_root, "{r._0}_{r._1}")
        let res <- convert(fixture, work, r._1)
        t |> success(res.ok, "{r._0} {r._1}: {res.error}")
        var out : string
        let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
        t |> equal(rc, 0, out)
        t |> equal(out, native.output, "{r._0} {r._1}")
    }
    rmdir_rec(work_root)
}
