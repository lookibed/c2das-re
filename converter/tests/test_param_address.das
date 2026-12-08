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

//! A parameter whose address the body takes is a local copy of the argument (`emit.das`
//! `function_params`): daslang d1a56bff29's interpreter reads `int64(intptr(addr(<argument>)))`
//! as the argument's value (`SimNode_GetArgumentRef` inherits `SimNode_GetArgument`'s typed evals,
//! which `SimNode_Cast` asks since daScript da6ba90072), so the address of the argument slot itself
//! is never spelled. gcc-torture pr38051 is the suite's instance. The copy is the TEMPORARY workaround
//! for lookibed/daScript#99, removed when that issue is fixed; this test holds it.

let FIXTURES = "converter/tests/fixtures"

[test]
def test_param_address(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_param_address", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/param_address_int.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "52\n")
    let res <- convert("{FIXTURES}/param_address_int.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    let das_path = res.das_path
    t |> run("the addressed parameter is a local copy of the argument") @(t : T?) {
        t |> equal(text |> contains("var a = a_in"), true, text)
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
    rmdir_rec(work_root)
}
