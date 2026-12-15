options gen2
// the pipeline parses clang's JSON dump below the test's own frames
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

//! C library functions called with no declaration where clang's `-Wimplicit-function-declaration`
//! is not an error - an ignored pragma, a system header's line, a pushed and popped pragma - through
//! Dumper C (`frontend/ARCHITECTURE_CLANG_ERRORS.md#c-exprs-implicit-call`): the C-IR Dumper A's
//! byte for byte, and the program prints what the native build of the pinned clang prints under
//! interp, jit, exe and aot.

let FIXTURES = "converter/tests/fixtures"

[test(description = "implicitly declared C library calls through Dumper C - `abs`, `strlen`, `sqrt`, variadic `printf`, under an ignored pragma, at a system header's line, after a pop and before a later declaration or definition - give Dumper A's C-IR and print what the native build prints on four tiers (clang 22.1.8 accepts the fixtures with no diagnostic on both triples: records row259a1-fd838bc4-s1, row259a1-auditfix-3cc7a730)", timeout = 1800)]
def test_implicit_library_calls(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_undeclared_calls", dir_error)
    t |> equal(dir_error, "")
    for (name in fixed_array("implicit_library_calls", "implicit_library_sys", "implicit_library_later")) {
        let c_path = "{FIXTURES}/{name}.c"
        var tu : CirTu
        var error : string
        dumper_c_tu(c_path, target_lp64_linux(), default_clang(), DumpInputs(), tu, error)
        var d = new Dumper
        dump_tu(*d, c_path, target_lp64_linux(), default_clang(), DumpInputs())
        t |> equal(error, "", name)
        t |> equal(d.error, "", name)
        t |> equal(empty(error) && empty(d.error) ? cir_diff(write_cir(tu), write_cir(d.tu)) : "", "", name)
        delete_tu(tu)
        delete_tu(d.tu)
        unsafe {
            delete d
        }
        let native = native_run(default_clang(), ["-w", "-funsigned-char", "-lm"], c_path, path_join(work_root, "{name}_native"), 60.0)
        t |> equal(native.built, true, native.output)
        let res <- convert(c_path, path_join(work_root, name), "linux", "", "", dumper = "c")
        t |> equal(res.error, "", name)
        continue if (!empty(res.error))
        for (tier in fixed_array("interp", "jit", "exe", "aot")) {
            var out : string
            let rc = run_tier(res.das_path, tier, path_join(work_root, "{name}_{tier}"), out, CONVERTED_MODULES)
            t |> equal(rc, native.rc, "{name} {tier}: {out}")
            let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(lines, native.output, "{name} {tier}")
        }
    }
    rmdir_rec(work_root)
}
