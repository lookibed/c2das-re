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

//! A union initializer whose `field` clang names `""` initializes the anonymous member of its
//! value's record type (`converter/ARCHITECTURE_DUMPER.md`), so both dumpers convert gcc-torture
//! pr87053's form and its neighbours with the same C-IR and the program prints the native build's
//! lines.

let FIXTURE = "converter/tests/fixtures/union_anon_init.c"

[test(description = "a union initializer of an anonymous member - pr87053's const object with two anonymous structs, the second by a designator, nested anonymous members, a volatile object read whole, a union in a record's and an array's initializer, a compound literal as a call argument, constant expressions as values - converts through Dumper A and Dumper C to the same C-IR and prints the native build's lines under interp, jit, exe and aot (row 296 fixture union_anon_init; clang 22.1.8 native)", timeout = 3600)]
def test_union_anon_init(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_union_anon_init", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-O0", "-w", "-funsigned-char"], FIXTURE, path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output |> starts_with("7 4 567\n7 ab ef cd 1\n"), true, native.output)
    var cirs : array<string>
    cirs |> reserve(2)
    for (dumper in ["a", "c"]) {
        let res <- convert(FIXTURE, path_join(work_root, dumper), "linux", "", "", dumper = dumper)
        t |> equal(res.error, "", dumper)
        cirs |> push(res.cir_text)
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(res.das_path, tier, path_join(work_root, "{dumper}_{tier}"), out, CONVERTED_MODULES)
            t |> equal(rc, 0, "{dumper} {tier}: {out}")
            let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(lines, native.output, "{dumper} {tier}")
        }
    }
    t |> equal(cir_diff(cirs[1], cirs[0]), "")
    rmdir_rec(work_root)
}
