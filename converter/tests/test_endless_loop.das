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

//! C keeps a loop whose controlling expression is a constant (C11 6.8.5p6): a converted
//! `for (;;) i = (i + 1) % 7;` runs until it is stopped, under the interpreter and under AOT, whose
//! host compiles with `-fno-finite-loops` (`ARCHITECTURE_TIERS.md`). The exe and JIT tiers are not
//! run: lookibed/daScript#100 crashes them on such a loop (queue row 189).

let FIXTURE = "converter/tests/fixtures/endless_mod7.c"
// seconds the program runs before it is stopped
let LIMIT = 3.0

[test]
def test_endless_loop(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_endless_loop", dir_error)
    t |> equal(dir_error, "")
    let res <- convert(FIXTURE, path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let das_path = res.das_path
    t |> run("the program prints `before` and still runs at the limit under interp and aot") @(t : T?) {
        let no_flags : array<string>
        for (tier in ["interp", "aot"]) {
            let work = path_join(work_root, tier)
            if (tier == "aot") {
                var log : string
                let built = build_tier(das_path, tier, work, log, CONVERTED_MODULES, 600.0, no_flags)
                t |> equal(built.rc, 0, log)
            }
            var out : string
            let rc = run_tier(das_path, tier, work, out, CONVERTED_MODULES, LIMIT)
            let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(rc, popen_timed_out, "{tier}: exited {rc}: {out}")
            t |> equal(lines, "before\n", tier)
        }
    }
    rmdir_rec(work_root)
}
