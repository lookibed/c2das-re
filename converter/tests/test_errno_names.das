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
require ../../frontend/diff.das

//! The error numbers of the own `<errno.h>` (`frontend/include/ARCHITECTURE.md` section 2): a
//! program that names them and reads `errno` after failing calls converts through both dumpers to
//! one C-IR and prints what its native build prints, under every tier through Dumper A and under
//! the interpreter through Dumper C.

let FIXTURE = "converter/tests/fixtures/errno_names.c"

// the program's own lines of a run's output, without the converter's `[I]` lines
def private program_lines(out : string) : string => join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")

[test(description = "ENOENT, EEXIST, EACCES, ENOMEM, EAGAIN and the aliases: the C-IR of both dumpers byte for byte, the native output under interp, jit, exe and aot through Dumper A and under interp through Dumper C", timeout = 1500)]
def test_errno_names(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_errno_names", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-funsigned-char"], FIXTURE, path_join(dir, "native"), 60.0)
    t |> success(native.built && native.rc == 0, native.output)
    t |> equal(native.output |> starts_with("1 1 -1 1 -1 1\n2 2 17 13 12\n11 1 1 133\n"), true, native.output)
    let a <- convert(FIXTURE, path_join(dir, "a"), "linux")
    t |> equal(a.ok, true, a.error)
    let c <- convert(FIXTURE, path_join(dir, "c"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> equal(c.ok, true, c.error)
    let a_das = a.das_path
    let c_das = c.das_path
    t |> success(!empty(c.cir_text), c.error)
    t |> equal(cir_diff(c.cir_text, a.cir_text), "", "Dumper C gives Dumper A's C-IR")
    t |> run("through Dumper A the program prints the native output under interp, jit, exe and aot") @(t : T?) {
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(a_das, tier, path_join(dir, tier), out, CONVERTED_MODULES)
            t |> equal(rc, native.rc, "{tier}: {out}")
            t |> equal(program_lines(out), native.output, tier)
        }
    }
    t |> run("through Dumper C the program prints the native output under interp") @(t : T?) {
        var out : string
        let rc = run_tier(c_das, "interp", path_join(dir, "c_interp"), out, CONVERTED_MODULES)
        t |> equal(rc, native.rc, out)
        t |> equal(program_lines(out), native.output)
    }
    rmdir_rec(dir)
}
