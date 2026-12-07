options gen2
options stack = 1048576
require dastest/testing_boost public
require daslib/fio
require strings
require ../pipeline.das
require ../tiers.das
require ../cir.das

// C file `path` converted under `target` through Dumper A and through `dumper` and run under
// interp: the second exit code and output are the first's
def private runs_as_dumper_a(t : T?; path, target, dumper : string) {
    var rc : array<int>
    var out : array<string>
    rc |> reserve(2)
    out |> reserve(2)
    for (each in fixed_array("a", dumper)) {
        let dir = path_join(test_temp_dir(), "{file_stem(path)}-{target}-{each}")
        let res <- convert(path, dir, target, "", "", "", "", "", "", false, "", "", false, "", "", each)
        t |> success(res.ok, "{path} {target} {each}: {res.error}")
        var have : string
        rc |> push(res.ok ? run_tier(res.das_path, "interp", dir, have, CONVERTED_MODULES, 600.0) : -1)
        out |> push(have)
    }
    t |> equal(rc[1], rc[0], "{path} {target} {dumper}: {out[1]}")
    t |> equal(out[1], out[0], "{path} {target} {dumper}")
}

let VA_SOURCES = fixed_array(
    ("va_typeof_sub", "#include <stdarg.h>\nint f(int n, ...) \{ va_list ap; typeof(ap[0]) x[2]; x[0] = 1; return x[0]; \}\nint main(void) \{ return f(1); \}\n"),
    ("va_sizeof", "#include <stdarg.h>\nunsigned long long n = sizeof(va_list);\nint f(int k, ...) \{ va_list ap; return (int)sizeof(ap); \}\nint main(void) \{ return f(1) - 8; \}\n"),
    ("va_typeof_star", "#include <stdarg.h>\nint f(int n, ...) \{ va_list ap; typeof(*ap) c = 3; return c; \}\nint main(void) \{ return f(1); \}\n"))

[test(description = "a `va_list` through Dumper C: the C-IR marks the target's builtin record, so the das compiles and runs as Dumper A's - linux and msvc variadic walks and forwarders, msvc's `char *` forms", timeout = 1800)]
def test_dumper_c_va_list_runs(t : T?) {
    for (target in fixed_array("linux", "msvc")) {
        runs_as_dumper_a(t, "converter/tests/fixtures/p4_varargs.c", target, "c")
        runs_as_dumper_a(t, "converter/tests/fixtures/p3_setjmp.c", target, "c")
    }
    for (src in VA_SOURCES) {
        let path = path_join(test_temp_dir(), "{src._0}.c")
        fwrite(path, src._1)
        runs_as_dumper_a(t, path, "msvc", "c")
    }
}

[test(description = "Dumper A's C-IR saved and read back emits the das text its own tree emits: a `va_list` unit, a `setjmp` unit and ordinary ones, both targets", timeout = 1800)]
def test_dumper_a_cir_round_trip(t : T?) {
    for (target in fixed_array("linux", "msvc")) {
        for (name in fixed_array("p4_varargs", "p3_setjmp", "p2_structs", "p4_unions", "p7_typeof_anon_tag", "p4_bitfields")) {
            let path = "converter/tests/fixtures/{name}.c"
            let dir = path_join(test_temp_dir(), "round-{target}-{name}")
            let own <- convert(path, path_join(dir, "a"), target)
            let reread <- convert(path, path_join(dir, "reread"), target, "", "", "", "", "", "", false, "", "", false, "", "", DUMPER_A_REREAD)
            t |> success(own.ok, "{name} {target}: {own.error}")
            t |> equal(reread.das_text, own.das_text, "{name} {target}: {reread.error}")
        }
    }
}

[test(description = "a C `struct va_list` beside the builtin `va_list` through the command line, whose link keeps the mark on the merged record: both dumpers' das returns what the C program returns", timeout = 900)]
def test_va_list_beside_c_record(t : T?) {
    let path = path_join(test_temp_dir(), "va_beside.c")
    fwrite(path, "#include <stdarg.h>\nstruct va_list \{ int a; int b; \};\nint sum(int n, ...) \{ va_list ap; int s = 0; va_start(ap, n); while (n-- > 0) s += va_arg(ap, int); va_end(ap); return s; \}\nint main(void) \{ struct va_list r = \{ 3, 4 \}; return sum(2, r.a, r.b) + r.b; \}\n")
    for (target in fixed_array("linux", "msvc")) {
        for (dumper in fixed_array("a", "c")) {
            var inscope argv <- daslang_cmd(CONVERTED_MODULES)
            argv |> push_from(["converter/main.das", "--", path, "--out", path_join(test_temp_dir(), "beside-{target}-{dumper}"), "--target", target, "--dumper", dumper, "--run", "interp"])
            var out : string
            let rc = run_and_capture(argv, out, 600.0)
            t |> equal(rc, 11, "{target} {dumper}: {out}")
        }
    }
}

[test(description = "the setjmp header's `jmp_buf` record carries the `jmp_buf` mark in both dumpers' C-IR, once", timeout = 900)]
def test_jmp_buf_mark(t : T?) {
    for (target in fixed_array("linux", "msvc")) {
        for (dumper in fixed_array("a", "c")) {
            let res <- convert("converter/tests/fixtures/p3_setjmp.c", path_join(test_temp_dir(), "mark-{target}-{dumper}"), target, "", "", "", "", "", "", false, "", "", false, "", "", dumper)
            t |> success(res.ok, "{target} {dumper}: {res.error}")
            let mark = "\"builtin\": \"jmp_buf\""
            let at = find(res.cir_text, mark)
            t |> success(at >= 0 && find(res.cir_text, mark, at + 1) < 0, "{target} {dumper}")
        }
    }
}

let OWN_JMP_RECORDS = fixed_array(
    ("own_jmp_buf", "struct jmp_buf \{ int a; int b; \};\nint main(void) \{ struct jmp_buf t = \{ 7, 8 \}; return t.a + t.b; \}\n", 15),
    ("own_jmp_tag", "struct __jmp_buf_tag \{ int x; \};\nint main(void) \{ struct __jmp_buf_tag t = \{ 7 \}; return t.x; \}\n", 7))

[test(description = "a program's own `struct jmp_buf` and `struct __jmp_buf_tag`, no setjmp header included, are ordinary records: both dumpers' das returns what the C program returns", timeout = 900)]
def test_own_jmp_records(t : T?) {
    for (src in OWN_JMP_RECORDS) {
        let path = path_join(test_temp_dir(), "{src._0}.c")
        fwrite(path, src._1)
        for (target in fixed_array("linux", "msvc")) {
            for (dumper in fixed_array("a", "c")) {
                var inscope argv <- daslang_cmd(CONVERTED_MODULES)
                argv |> push_from(["converter/main.das", "--", path, "--out", path_join(test_temp_dir(), "{src._0}-{target}-{dumper}"), "--target", target, "--dumper", dumper, "--run", "interp"])
                var out : string
                let rc = run_and_capture(argv, out, 600.0)
                t |> equal(rc, src._2, "{src._0} {target} {dumper}: {out}")
            }
        }
    }
}
