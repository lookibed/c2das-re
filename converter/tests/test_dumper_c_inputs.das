options gen2
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../dumper_c.das
require ../dumper_inputs.das
require ../cir.das
require ../../frontend/diff.das

//! Dumper C's inputs (`converter/ARCHITECTURE_DUMPER_C.md`, the inputs): a sidecar's define that
//! decides what compiles and an include folder that resolves a header give Dumper A's C-IR through
//! Dumper C in the converter's process and in its child; the child's command line refuses an
//! unknown option.

// a unit that compiles only under the sidecar's `WIDTH` and `FLAG`, through the header `cfg.h` of
// the sidecar's include folder `inc`, written under `dir` with its sidecar; the unit's path
def private write_unit(dir : string) : string {
    mkdir_rec(path_join(dir, "inc"))
    fwrite(path_join(dir, "inc/cfg.h"), "#define CFG_SCALE (WIDTH * 2)\n")
    fwrite(path_join(dir, "u.c2das"), "\{\"defines\": [\"WIDTH=3\", \"FLAG\"], \"include_dirs\": [\"inc\"]\}\n")
    let unit = path_join(dir, "u.c")
    fwrite(unit, "#include \"cfg.h\"\n#if !FLAG || !defined(WIDTH)\n#error no inputs\n#endif\nint scaled(void) \{ return CFG_SCALE + FLAG; \}\n")
    return unit
}

[test(description = "a sidecar's defines and include folder through Dumper C in process: Dumper A's C-IR", timeout = 600)]
def test_inputs_in_process(t : T?) {
    let dir = path_join(test_temp_dir(), "inputs_in")
    let unit = write_unit(dir)
    let a <- convert(unit, path_join(dir, "a"), "linux")
    let c <- convert(unit, path_join(dir, "c"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c", @@dumper_c_tu)
    t |> success(a.ok, a.error)
    t |> success(c.ok, c.error)
    t |> equal(cir_diff(c.cir_text, a.cir_text), "")
}

[test(description = "a sidecar's defines and include folder through Dumper C's child: Dumper A's C-IR", timeout = 600)]
def test_inputs_child(t : T?) {
    let dir = path_join(test_temp_dir(), "inputs_child")
    let unit = write_unit(dir)
    let a <- convert(unit, path_join(dir, "a"), "linux")
    let c <- convert(unit, path_join(dir, "c"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(c.ok, c.error)
    t |> equal(cir_diff(c.cir_text, a.cir_text), "")
}

[test(description = "the child's options in order from a sidecar's inputs")]
def test_child_input_args(t : T?) {
    let args <- dumper_c_input_args(DumpInputs(defines <- ["A=1", "B"], include_dirs <- ["inc"], include_files <- ["cfg.h"]))
    t |> equal(join(args, " "), "--define A=1 --define B --include-dir inc --include-file cfg.h")
}

[test(description = "the child refuses an unknown option and an option without its value with its usage, exit 1", timeout = 300)]
def test_child_bad_option(t : T?) {
    for (tail in [["--defin", "X"], ["--define"]]) {
        var inscope argv <- [get_das_root() + "/bin/daslang", "-load_module", "dasCRuntime", "-load_module", "c_runtime", "-load_module", "fetch/dasFlex", "converter/dumper_c_main.das", "--",
                     "x.c", "linux", "clang", path_join(test_temp_dir(), "x.cir.json"), ""]
        argv |> push_from(tail)
        var out : string
        t |> equal(run_and_capture(argv, out, 300.0), 1)
        t |> success(find(out, "[--define <entry>] [--include-dir <folder>] [--include-file <file>]") >= 0, out)
    }
}
