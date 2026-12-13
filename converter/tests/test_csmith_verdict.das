options gen2
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../../suites/csmith/verdict.das
require ../../suites/suite_runner.das
require ../../suites/csmith/run.das
require ../../suites/native_reference.das
require ../dumper_a.das

//! The csmith driver's reading of a worker that ended: its verdict, `timeout` when killed,
//! `crash` when it exited on its own without a verdict file.

[test]
def test_csmith_verdict(t : T?) {
    t |> run("a worker that exits without a verdict is a crash, one the driver killed a timeout") @(t : T?) {
        var dir_error : string
        let dir = create_temp_directory("c2das_csmith_verdict", dir_error)
        t |> equal(dir_error, "")
        let c_path = path_join(dir, "7.c")
        let none = read_verdict(c_path)
        t |> equal(none.status, "")
        let crash = worker_outcome("7", false, 3, 900.0, none)
        t |> equal(crash.status, "crash")
        t |> equal(crash.reason, "the worker exited 3 without a verdict")
        let oom = worker_outcome("7", false, 137, 900.0, none)
        t |> equal(oom.status, "crash")
        t |> equal(oom.reason, "the worker exited 137 without a verdict: killed (out of memory?)")
        let killed = worker_outcome("7", true, -1, 900.0, none)
        t |> equal(killed.status, "timeout")
        t |> equal(killed.reason, "the worker took longer than 900 s")
        write_verdict(c_path, Verdict(status = "output", signature = "output", reason = "got `a`"))
        let written = worker_outcome("7", false, 0, 900.0, read_verdict(c_path))
        t |> equal(written.status, "output")
        t |> equal(written.reason, "got `a`")
        if (!empty(dir)) {
            rmdir_rec(dir)
        }
    }
    t |> run("a worker that left no verdict leaves no daslang cache in its seed's folder; one with a verdict is read as it is") @(t : T?) {
        var dir_error : string
        let dir = create_temp_directory("c2das_csmith_unit_cache", dir_error)
        t |> equal(dir_error, "")
        let c_path = path_join(dir, "7.c")
        let cache = path_join(dir, "das/.cache")
        for (killed in [true, false]) {
            mkdir_rec(path_join(cache, "daslang"))
            fwrite(path_join(cache, "daslang/m.dascache"), "planted\n")
            let o = unit_outcome(c_path, killed, killed ? -1 : 137, 900.0, Verdict())
            t |> equal(o.status, killed ? "timeout" : "crash")
            t |> equal(o.id, "7")
            t |> equal(stat(cache).is_dir, false, o.status)
        }
        write_verdict(c_path, Verdict(status = "pass", signature = "pass", reason = ""))
        let judged = unit_outcome(c_path, false, 0, 900.0, read_verdict(c_path))
        t |> equal(judged.status, "pass")
        if (!empty(dir)) {
            rmdir_rec(dir)
        }
    }
    t |> run("the skip audit reads a worker's verdict by its stage: a convert verdict is the stage its reason names") @(t : T?) {
        var dir_error : string
        let dir = create_temp_directory("c2das_csmith_audit", dir_error)
        t |> equal(dir_error, "")
        let c_path = path_join(dir, "9.c")
        write_verdict(c_path, Verdict(status = "convert", signature = "x", reason = "emitter: 9.c:3:1: goto into a loop, branch or switch body"))
        let row = audit_row("goto into a loop, branch or switch body", worker_outcome("9", false, 0, 900.0, read_verdict(c_path)))
        t |> equal(row.status, "emitter")
        t |> equal(row.id, "9")
        let killed = audit_row("f", worker_outcome("9", true, -1, 900.0, Verdict()))
        t |> equal(killed.status, "timeout")
        // the driver's own statuses pass through: a native side that failed, a worker with no verdict
        write_verdict(c_path, Verdict(status = "native", signature = "native", reason = "clang exited 1"))
        t |> equal(audit_row("f", worker_outcome("9", false, 0, 900.0, read_verdict(c_path))).status, "native")
        t |> equal(audit_row("f", worker_outcome("9", false, 3, 900.0, Verdict())).status, "crash")
        if (!empty(dir)) {
            rmdir_rec(dir)
        }
    }
}

[test]
def test_csmith_tier(t : T?) {
    t |> run("a worker gets its args after `--one <id>`") @(t : T?) {
        var dir_error : string
        let dir = create_temp_directory("c2das_csmith_worker", dir_error)
        t |> equal(dir_error, "")
        let script = path_join(dir, "echo.das")
        fwrite(script, "options gen2\nrequire daslib/strings_boost\n[export]\ndef main \{\n    let args <- get_command_line_arguments()\n    print(\"\{join(args, \" \")\}\\n\")\n\}\n")
        var seen : string
        run_workers(1, 1, 120.0, $(_index) => spawn_one(script, "7", path_join(dir, "stale"), ["--tier", "jit"])) $(_index, _killed, _rc, output) {
            seen = output
        }
        t |> success(seen |> contains("-- --one 7 --tier jit"), seen)
        if (!empty(dir)) {
            rmdir_rec(dir)
        }
    }
    t |> run("the version check runs the pinned clang: a PATH_TO_LIBCLANG with no clang exits 2 naming it, before any seed") @(t : T?) {
        var out : string
        let rc = run_and_capture(["bash", "-c", "PATH_TO_LIBCLANG=c2das_no_such_llvm \"$1\" -load_module dasCRuntime -load_module c_runtime suites/csmith/run.das -- --seeds 1", "csmith", get_das_root() + "/bin/daslang"], out, 120.0)
        t |> equal(rc, 2, out)
        t |> success(out |> contains("the native reference `c2das_no_such_llvm/bin/clang` failed to run `--version`, and VERSIONS.md pins `clang version 22.1.8 ("), out)
    }
    t |> run("the worker count defaults per tier, 3 under interp and 2 under jit and exe; a given --jobs wins") @(t : T?) {
        let parsed = CsmithArgs().jobs
        t |> equal(parsed, 0)
        t |> equal(csmith_jobs(parsed, "interp"), 3)
        t |> equal(csmith_jobs(parsed, "jit"), 2)
        t |> equal(csmith_jobs(parsed, "exe"), 2)
        t |> equal(csmith_jobs(3, "jit"), 3)
        t |> equal(csmith_jobs(1, "interp"), 1)
    }
}

[test]
def test_csmith_reference(t : T?) {
    t |> run("the native reference is the pinned clang build: its whole --version line runs; another minor, a vendor build or another build of 22.1.8 is refused") @(t : T?) {
        let pin = "clang version 22.1.8 (https://github.com/llvm/llvm-project ca7933e47d3a3451d81e72ac174dcb5aa28b59d1)"
        t |> equal(pinned_clang_line("x: 1\nclang --version: `{pin}` (why)\n"), pin)
        t |> equal(pinned_clang_line("x: 1\n"), "")
        t |> equal(native_reference_refusal("c", pin, pin), "")
        for (other in ["clang version 22.1.9 (x)", "Ubuntu clang version 22.1.8 (++20261201)", "clang version 22.1.8 (fake build, not the archive)"]) {
            let refusal = native_reference_refusal("c", other, pin)
            t |> success(refusal |> starts_with("the native reference `c` is `{other}`, and VERSIONS.md pins `{pin}`:"), refusal)
        }
        t |> success(!empty(native_reference_refusal("c", pin, "")), "no pin pins nothing")
        let missing = native_reference("c2das_no_such_clang", pin)
        t |> equal(missing.version, "")
        t |> success(missing.refusal |> starts_with("the native reference `c2das_no_such_clang` failed to run `--version`"), missing.refusal)
        t |> equal(pinned_clang_line(), pin)
        let pinned = native_reference(default_clang(), pinned_clang_line())
        t |> equal(pinned.refusal, "", pinned.version)
    }
    t |> run("a worker (--one) refuses a clang that is not the pin before it builds anything") @(t : T?) {
        var out : string
        let rc = run_and_capture(["bash", "-c", "PATH_TO_LIBCLANG=c2das_no_such_llvm \"$1\" -load_module dasCRuntime -load_module c_runtime suites/csmith/run.das -- --one 1", "csmith", get_das_root() + "/bin/daslang"], out, 120.0)
        t |> equal(rc, 2, out)
        t |> success(out |> contains("the native reference `c2das_no_such_llvm/bin/clang` failed to run `--version`"), out)
        t |> equal(stat("suites/csmith/work/1/1.verdict").is_reg && fread("suites/csmith/work/1/1.verdict") |> contains("c2das_no_such_llvm"), false)
    }
    t |> run("a negative --jobs is refused, 0 or more is not; the run exits 2 naming it, before any seed") @(t : T?) {
        t |> equal(jobs_refusal(0), "")
        t |> equal(jobs_refusal(1), "")
        t |> equal(jobs_refusal(-1), "--jobs -1 runs no worker: give a count of one or more, or 0 for the tier's default")
        var out : string
        let rc = run_and_capture(["bash", "-c", "\"$1\" -load_module dasCRuntime -load_module c_runtime suites/csmith/run.das -- --jobs -2", "csmith", get_das_root() + "/bin/daslang"], out, 120.0)
        t |> equal(rc, 2, out)
        t |> success(out |> contains("--jobs -2 runs no worker"), out)
    }
    t |> run("a converted run's reason carries the 137 note, any other exit code none") @(t : T?) {
        t |> equal(converted_run_reason("exited 137", 137), "exited 137 (137: killed, out of memory?)")
        t |> equal(converted_run_reason("exited 1", 1), "exited 1")
    }
    t |> run("a CC in the environment is named as ignored, an unset or empty one is not") @(t : T?) {
        t |> equal(cc_ignored("", "/x/bin/clang"), "")
        t |> equal(cc_ignored("gcc-14", "/x/bin/clang"), "CC=`gcc-14` is ignored: the csmith reference is the pinned clang `/x/bin/clang` (`native_reference`), whatever CC names")
    }
    t |> run("reduce.sh settles its filters first: with no gcc on PATH it says which are skipped and goes on to its usage, with gcc it says nothing of them") @(t : T?) {
        let strip_gcc = "d=$(mktemp -d); for f in /usr/bin/*; do n=$\{f##*/\}; case $n in *gcc*|cc|c89*|c99*) continue;; esac; ln -s \"$f\" \"$d/$n\"; done; PATH=\"$d\" bash suites/csmith/reduce.sh; rc=$?; rm -rf \"$\{d:?\}\"; exit $rc"
        var out : string
        let rc = run_and_capture(["bash", "-c", strip_gcc], out, 120.0)
        t |> equal(rc, 1, out)
        t |> success(out |> contains("reduce: no gcc on PATH: gcc's -Wsequence-point warnings and the gcc-vs-clang output agreement"), out)
        t |> success(out |> contains("usage: suites/csmith/reduce.sh <seed> [reducer]"), out)
        var with_gcc : string
        t |> equal(run_and_capture(["bash", "suites/csmith/reduce.sh"], with_gcc, 120.0), 1, with_gcc)
        t |> success(!(with_gcc |> contains("no gcc on PATH")) && with_gcc |> contains("usage:"), with_gcc)
    }
    t |> run("an unknown tier exits 2 naming the tiers, before any seed") @(t : T?) {
        var out : string
        let rc = run_and_capture(["bash", "-c", "\"$1\" -load_module dasCRuntime -load_module c_runtime suites/csmith/run.das -- --tier aot", "csmith", get_das_root() + "/bin/daslang"], out, 120.0)
        t |> equal(rc, 2, out)
        t |> success(out |> contains("unknown tier `aot`: one of interp, jit, exe"), out)
    }
}

// `ids` as the outcomes of a run: each passes but `failing`, which fails to convert
def private seed_outcomes(ids : array<string>; failing : string) : array<Outcome> =>
    <- [for (id in ids); Outcome(id = id, status = id == failing ? "convert" : "pass", reason = "")]

[test]
def test_csmith_tier_ratchet(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_csmith_ratchet", dir_error)
    t |> equal(dir_error, "")
    let interp_list = path_join(dir, "expected_pass.txt")
    let interp_text = "# csmith tests that pass under the interpreter; the ratchet, kept sorted\n1\n2\n"
    fwrite(interp_list, interp_text)
    for (tier in ["jit", "exe"]) {
        let own = path_join(dir, "expected_pass_{tier}.txt")
        t |> run("a run under {tier} is judged by the {tier} list once it exists: a seed only that list holds breaks the {tier} run and not the interpreter's") @(t : T?) {
            fwrite(own, "# {tier}\n1\n2\n3\n")
            let outcomes <- seed_outcomes(["1", "2", "3"], "3")
            t |> equal(finish_seeds(dir, tier, csmith_ratchet(dir, tier), outcomes, 0, false, false, false), 1, tier)
            t |> equal(finish_seeds(dir, "interp", csmith_ratchet(dir, "interp"), outcomes, 0, false, false, false), 0, tier)
            remove(own)
        }
        t |> run("a run under {tier} with no {tier} list is judged by the interpreter's") @(t : T?) {
            t |> equal(fexist(own), false, tier)
            t |> equal(finish_seeds(dir, tier, csmith_ratchet(dir, tier), seed_outcomes(["1", "2", "3"], "3"), 0, false, false, false), 0, tier)
            t |> equal(finish_seeds(dir, tier, csmith_ratchet(dir, tier), seed_outcomes(["1", "2", "3"], "2"), 0, false, false, false), 1, tier)
        }
        t |> run("--update under {tier} writes the {tier} list from the run and leaves the interpreter's byte-identical") @(t : T?) {
            t |> equal(finish_seeds(dir, tier, csmith_ratchet(dir, tier), seed_outcomes(["1", "2", "4"], ""), 0, true, false, false), 0, tier)
            t |> equal(fread(own), "# csmith tests that pass under the {tier} tier; the ratchet, kept sorted\n1\n2\n4\n", tier)
            t |> equal(fread(interp_list), interp_text, tier)
            remove(own)
        }
    }
    if (!empty(dir)) {
        rmdir_rec(dir)
    }
}
