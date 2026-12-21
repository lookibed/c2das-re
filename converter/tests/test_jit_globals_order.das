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

//! The JIT tier runs the program it was given: a C file converted, run under the JIT, then
//! changed so only the order of two file-scope globals differs and converted again to the same
//! module, run under the JIT in the same folder, prints what the pinned clang's build prints
//! (`ARCHITECTURE_TIERS.md` section 5).

let FIXTURES = "converter/tests/fixtures"

// `out` without the log's `[I] ` lines
def private program_lines(out : string) : string => join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")

[test]
def test_jit_globals_order(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_jit_globals_order", dir_error)
    t |> equal(dir_error, "")
    t |> run("two file-scope globals swapped in the C file and converted to the same module read each its own value under the JIT, as natively") @(t : T?) {
        // both versions converted from one path into one folder, so they make one module the JIT caches by name
        let c_path = path_join(work_root, "s.c")
        let out_dir = path_join(work_root, "conv")
        let no_args : array<string>
        for (step in ["jit_globals_order_1", "jit_globals_order_2"]) {
            fwrite(c_path, fread("{FIXTURES}/{step}.c"))
            let native = native_run(default_clang(), ["-w", "-funsigned-char"], c_path, path_join(work_root, "{step}_native"), 60.0)
            t |> equal(native.built, true, native.output)
            t |> equal(native.output, "read_main 3 read_other 5\n", step)
            let res <- convert(c_path, out_dir, "linux", "", "", "", "", "", "", false, "", "", false, "", "", "a")
            t |> equal(res.error, "", step)
            var out : string
            let rc = run_tier(res.das_path, "jit", path_join(work_root, "{step}_jit"), out, CONVERTED_MODULES, 600.0, no_args, no_args, no_args, work_root)
            t |> equal(rc, 0, "{step}: {out}")
            t |> equal(program_lines(out), native.output, step)
        }
    }
}
