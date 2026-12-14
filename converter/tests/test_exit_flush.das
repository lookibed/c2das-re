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

//! What a converted program leaves when it ends (`c_runtime/c_exit.das`): the bytes of its own
//! file, its stdout and its exit code after `exit`, a return from `main` and `abort` are the native
//! build's (`abort`'s code 3 by design), under every tier through Dumper A and under the
//! interpreter through Dumper C, the C-IR of both dumpers one.

let FIXTURE = "converter/tests/fixtures/exit_flush.c"

// what one run of the program left: the bytes of the file it wrote ("<no file>" when none), its
// stdout and its exit code
struct Left {
    file : string
    out : string
    rc : int
}

// the program run by `run` with `<dir>/<name>.txt` and `way` as its arguments: what it left
def private left_by(dir, name, way : string; run : block<(args : array<string>; var out : string&) : int>) : Left {
    let file = path_join(dir, "{name}.txt")
    remove(file)
    var out : string
    let rc = invoke(run, [file, way], out)
    let bytes = stat(file).is_reg ? fread(file) : "<no file>"
    return Left(file = bytes, out = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n"), rc = rc)
}

// `have` left what `native` left; under `abort` the exit code is 3, the MSVC baseline's, where glibc
// raises SIGABRT (`c_runtime/ARCHITECTURE.md`, c_exit.das)
def private same_as_native(t : T?; have, native : Left; way, what : string) {
    t |> equal(have.file, native.file, "{what} {way}: file")
    t |> equal(have.out, native.out, "{what} {way}: stdout")
    t |> equal(have.rc, way == "abort" ? 3 : native.rc, "{what} {way}: exit code")
}

[test(description = "exit, a return from main and abort: the file the program wrote, its stdout and its exit code are the native build's under interp, jit, exe and aot through Dumper A and under interp through Dumper C, abort's code 3 by design; the C-IR of both dumpers one", timeout = 1500)]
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
    for (way, file, stdout_text, rc in ["exit", "return", "abort"], ["hello\n", "hello\n", ""], ["before exit", "before return", ""], [0, 0, 134]) {
        let native = left_by(dir, "native_{way}", way) $(args; var out) {
            let run = native_run(default_clang(), ["-w", "-funsigned-char"], FIXTURE, path_join(dir, "native_bin"), 60.0, args)
            out = run.output
            return run.rc
        }
        t |> equal(native.file, file, "native {way}: file")
        t |> equal(native.out, stdout_text, "native {way}: stdout")
        t |> equal(native.rc, rc, "native {way}: exit code")
        for (tier in ["interp", "jit", "exe", "aot"]) {
            let have = left_by(dir, "{tier}_{way}", way) $(args; var out) {
                return run_tier(a_das, tier, path_join(dir, tier), out, CONVERTED_MODULES, 600.0, no_flags, args)
            }
            same_as_native(t, have, native, way, "Dumper A {tier}")
        }
        let have_c = left_by(dir, "c_interp_{way}", way) $(args; var out) {
            return run_tier(c_das, "interp", path_join(dir, "c_interp"), out, CONVERTED_MODULES, 600.0, no_flags, args)
        }
        same_as_native(t, have_c, native, way, "Dumper C interp")
    }
    rmdir_rec(dir)
}
