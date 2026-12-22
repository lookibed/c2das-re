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

//! GNU pointer arithmetic over a function and over `void` in an array size clang folds steps by
//! 1 byte, and an array of function pointers by 8: the converted program prints the pinned clang's
//! -O0 sizes on the four tiers through Dumper A and Dumper C (fix queue row 422).

let FIXTURES = "converter/tests/fixtures"

// function_pointer_steps.c's native output (clang 22.1.8 -O0)
let NATIVE = "eq_step 2\neq_back 2\nbytes 2\nbytes_addr 2\nbytes_left 2\nbytes_typedef 2\nbytes_back 3\ncount 3\nother_fn 2\nordered 2\nfn_array 8\nfn_array_count 2\nfn_pointer_size 8\nvoid_count 4\nvoid_bytes 3\nvoid_ordered 2\ncall 2\n"

// `out` without the log's `[I] ` lines
def private program_lines(out : string) : string => join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")

[test(description = "a function pointer and a `void *` step by 1 byte in a folded array size - a step, a step back, a byte and an element difference, the designator, its address, a typedef'd pointer, another function's address compared, an order at offset 0 - and an array of function pointers by 8, as natively on the four tiers through Dumper A and Dumper C", timeout = 1800)]
def test_function_pointer_steps(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_function_pointer_steps", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/function_pointer_steps.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(program_lines(native.output), NATIVE)
    for (dumper in ["a", "c"]) {
        let res <- convert("{FIXTURES}/function_pointer_steps.c", path_join(work_root, "out_{dumper}"), "linux", "", "", dumper = dumper)
        t |> equal(res.error, "", dumper)
        continue if (!empty(res.error))
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(res.das_path, tier, path_join(work_root, "{dumper}_{tier}"), out, CONVERTED_MODULES)
            t |> equal(rc, 0, "{dumper} {tier}: {out}")
            t |> equal(program_lines(out), NATIVE, "{dumper} {tier}")
        }
    }
    rmdir_rec(work_root)
}
