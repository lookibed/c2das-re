options gen2
// the pipeline parses clang's JSON dump below the test's own frames
options stack = 1048576
require dastest/testing_boost public
require daslib/fio
require ../pipeline.das
require ../tiers.das
require ../dumper_a.das
require ../../frontend/diff.das

//! What a converted program wrote to its own file when it ends (`c_runtime/c_exit.das`): `exit`
//! and the return from `main` leave the native build's bytes, `abort` leaves what the native
//! build's leaves, under every tier through Dumper A and under the interpreter through Dumper C,
//! the C-IR of both dumpers one.

let FIXTURE = "converter/tests/fixtures/exit_flush.c"

// the bytes the program left in `<dir>/<name>.txt`, "" when it wrote none, after `run` ran it
// with that file and `way`
def private left_bytes(dir, name, way : string; run : block<(args : array<string>) : void>) : string {
    let file = path_join(dir, "{name}.txt")
    remove(file)
    invoke(run, [file, way])
    return stat(file).is_reg ? fread(file) : "<no file>"
}

[test(description = "exit, a return from main and abort: the file the program wrote holds the native build's bytes under interp, jit, exe and aot through Dumper A and under interp through Dumper C; the C-IR of both dumpers one", timeout = 1500)]
def test_exit_flush(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_exit_flush", dir_error)
    t |> equal(dir_error, "")
    let a <- convert(FIXTURE, path_join(dir, "a"), "linux")
    t |> equal(a.ok, true, a.error)
    let c <- convert(FIXTURE, path_join(dir, "c"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> equal(c.ok, true, c.error)
    t |> success(!empty(c.cir_text), c.error)
    t |> equal(cir_diff(c.cir_text, a.cir_text), "", "Dumper C gives Dumper A's C-IR")
    let a_das = a.das_path
    let c_das = c.das_path
    let no_flags : array<string>
    for (way, bytes in ["exit", "return", "abort"], ["hello\n", "hello\n", ""]) {
        let native = left_bytes(dir, "native_{way}", way) $(args) {
            native_run(default_clang(), ["-w", "-funsigned-char"], FIXTURE, path_join(dir, "native_bin"), 60.0, args)
        }
        t |> equal(native, bytes, "native {way}")
        for (tier in ["interp", "jit", "exe", "aot"]) {
            let have = left_bytes(dir, "{tier}_{way}", way) $(args) {
                var out : string
                run_tier(a_das, tier, path_join(dir, tier), out, CONVERTED_MODULES, 600.0, no_flags, args)
            }
            t |> equal(have, native, "Dumper A {tier} {way}")
        }
        let have_c = left_bytes(dir, "c_interp_{way}", way) $(args) {
            var out : string
            run_tier(c_das, "interp", path_join(dir, "c_interp"), out, CONVERTED_MODULES, 600.0, no_flags, args)
        }
        t |> equal(have_c, native, "Dumper C interp {way}")
    }
    rmdir_rec(dir)
}
