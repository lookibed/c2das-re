options gen2
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../../suites/suite_runner.das
require ../dumper_a.das
require ../cir.das

//! The runner's skip audit (`--audit-skips`) over a stand-in suite: only the ledgered ids run,
//! each outcome lands in `work/skip_audit.tsv` with its feature, and the ratchet is untouched but
//! under `--update`, which only adds the ids that passed. The runner's `--tier`: each tier runs
//! the suite, judged by the tier's own ratchet once recorded (`--update` under the JIT writes
//! `expected_pass_jit.txt`, under exe `expected_pass_exe.txt`), an unknown tier is refused. A module
//! runs in its work folder: what the C program writes lands there, never in the tree.

def torture_verdict(id : string; _c_path : string; rc : int; output : string) : Outcome =>
    rc != 0 ? Outcome(id = id, status = "exit", reason = "exited {rc}: {first_line(output)}") : Outcome(id = id, status = "pass", reason = "")

let RATCHET_TEXT = "# stand-in\nplain\n"

// a stand-in suite under `dir`: tests/<id>.c for each program, the ledger and the ratchet; the
// ledgered `spin` has no program until a test writes one
def make_suite(dir : string; run_timeout : float) : SuiteSpec {
    let spec = SuiteSpec(name = "standin", tests_dir = path_join(dir, "tests"), work_dir = path_join(dir, "work"), expected_pass = path_join(dir, "expected_pass.txt"), skip_ledger = path_join(dir, "skip.txt"), run_timeout = run_timeout)
    mkdir_rec(spec.tests_dir)
    fwrite(path_join(spec.tests_dir, "ok.c"), "int main(void) \{ return 0; \}\n")
    fwrite(path_join(spec.tests_dir, "bad.c"), "int main(void) \{ return 3; \}\n")
    fwrite(path_join(spec.tests_dir, "plain.c"), "int main(void) \{ return 0; \}\n")
    fwrite(spec.skip_ledger, "# ledger\nok\tfeature a\treason\tP9.1\nbad\tfeature b\treason\tnever\nghost\tfeature a\treason\tnever\nspin\tfeature c\treason\tnever\n")
    fwrite(spec.expected_pass, RATCHET_TEXT)
    return spec
}

[test]
def test_audit_status(t : T?) {
    t |> run("a conversion error is split by the stage its prefix names, an output mismatch renamed") @(t : T?) {
        t |> equal(audit_status(Outcome(id = "a", status = "convert", reason = "dumper: clang refused it")), "dumper")
        t |> equal(audit_status(Outcome(id = "a", status = "convert", reason = "emitter: no lowering")), "emitter")
        t |> equal(audit_status(Outcome(id = "a", status = "convert", reason = "compile check: error[30304]")), "compile")
        t |> equal(audit_status(Outcome(id = "a", status = "convert", reason = "reader: bad C-IR")), "convert")
        t |> equal(audit_status(Outcome(id = "a", status = "output", reason = "got `1`")), "mismatch")
        t |> equal(audit_status(Outcome(id = "a", status = "exit", reason = "exited 1")), "exit")
        t |> equal(audit_status(Outcome(id = "a", status = "timeout", reason = "")), "timeout")
    }
    t |> run("a skip line of an id alone names no feature") @(t : T?) {
        t |> equal(skip_line("lonely").feature, "")
        t |> equal(skip_line("lonely").id, "lonely")
    }
    t |> run("an audit row keeps the reason's first line, tabs spelled as spaces") @(t : T?) {
        let row = audit_row("f", Outcome(id = "a", status = "exit", reason = "exited 1:\tx\nmore"))
        t |> equal(row.reason, "exited 1: x")
        t |> equal(row.feature, "f")
    }
    t |> run("the tally counts each status per feature, both sorted") @(t : T?) {
        let rows <- [AuditRow(id = "1", feature = "z", status = "pass"), AuditRow(id = "2", feature = "a", status = "exit"), AuditRow(id = "3", feature = "a", status = "dumper"), AuditRow(id = "4", feature = "a", status = "exit")]
        let lines <- audit_tally(rows)
        t |> equal(join(lines, "|"), "a: dumper 1, exit 2|z: pass 1")
    }
}

[test]
def test_audit_suite(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_skip_audit", dir_error)
    t |> equal(dir_error, "")
    if (empty(dir)) {
        return
    }
    t |> run("only the ledgered ids run, each with its feature, into work/skip_audit.tsv; a ledgered id with no file is missing") @(t : T?) {
        let spec = make_suite(dir, 60.0)
        let rows <- audit_suite(spec, "", "linux", "interp", @@torture_verdict)
        let seen = join([for (r in rows); "{r.id}:{r.feature}:{r.status}"], " ")
        t |> equal(seen, "bad:feature b:exit ghost:feature a:missing ok:feature a:pass spin:feature c:missing")
        t |> success(find(fread(path_join(spec.work_dir, "skip_audit.tsv")), "ghost\tfeature a\tmissing\tno ghost.c in ") >= 0)
        let tsv = fread(path_join(spec.work_dir, "skip_audit.tsv"))
        t |> success(find(tsv, "bad\tfeature b\texit\texited 3: \n") >= 0, tsv)
        t |> success(find(tsv, "ok\tfeature a\tpass\t\n") >= 0, tsv)
        t |> success(find(tsv, "bad\t") < find(tsv, "ok\t"), "rows are sorted by id: {tsv}")
        t |> equal(fexist(path_join(spec.work_dir, "plain")), false, "an unlisted id never runs")
        t |> equal(fread(spec.expected_pass), RATCHET_TEXT)
    }
    t |> run("a filter narrows the missing ids too") @(t : T?) {
        let spec = make_suite(dir, 60.0)
        let rows <- audit_suite(spec, "ok", "linux", "interp", @@torture_verdict)
        t |> equal(join([for (r in rows); "{r.id}:{r.status}"], " "), "ok:pass")
    }
    t |> run("--update joins the audited ids that pass to the ratchet, sorted; a failure, a timeout or a missing file joins nothing") @(t : T?) {
        let spec = make_suite(dir, 60.0)
        let rows <- [AuditRow(id = "zeta", status = "pass"), AuditRow(id = "alpha", status = "pass"), AuditRow(id = "plain", status = "pass"), AuditRow(id = "bad", status = "exit"), AuditRow(id = "slow", status = "timeout"), AuditRow(id = "ghost", status = "missing")]
        t |> equal(join_audit_passes("standin", spec.expected_pass, rows, "interp"), 2)
        t |> equal(fread(spec.expected_pass), "# standin tests that pass under the interpreter; the ratchet, kept sorted\nalpha\nplain\nzeta\n")
        t |> equal(join_audit_passes("standin", spec.expected_pass, rows, "interp"), 0)
    }
    t |> run("--audit-skips --update under the JIT joins the list the JIT is judged by into the JIT's, the interpreter's untouched") @(t : T?) {
        let spec = make_suite(dir, 60.0)
        let jit = path_join(dir, "expected_pass_jit.txt")
        remove(jit)
        let rows <- [AuditRow(id = "alpha", status = "pass"), AuditRow(id = "bad", status = "exit")]
        t |> equal(join_audit_passes("standin", spec.expected_pass, rows, "jit"), 1)
        t |> equal(fread(jit), "# standin tests that pass under the jit tier; the ratchet, kept sorted\nalpha\nplain\n")
        t |> equal(fread(spec.expected_pass), RATCHET_TEXT)
        fwrite(jit, "# jit\nzeta\n")
        t |> equal(join_audit_passes("standin", spec.expected_pass, rows, "jit"), 1)
        t |> equal(fread(jit), "# standin tests that pass under the jit tier; the ratchet, kept sorted\nalpha\nzeta\n")
        remove(jit)
    }
    t |> run("--audit-skips --update under exe joins into the exe's list, the interpreter's untouched") @(t : T?) {
        let spec = make_suite(dir, 60.0)
        let exe = path_join(dir, "expected_pass_exe.txt")
        remove(exe)
        let rows <- [AuditRow(id = "alpha", status = "pass"), AuditRow(id = "bad", status = "exit")]
        t |> equal(join_audit_passes("standin", spec.expected_pass, rows, "exe"), 1)
        t |> equal(fread(exe), "# standin tests that pass under the exe tier; the ratchet, kept sorted\nalpha\nplain\n")
        t |> equal(fread(spec.expected_pass), RATCHET_TEXT)
        remove(exe)
    }
    t |> run("a run past the suite's timeout is `timeout`, not `exit`") @(t : T?) {
        let spec = make_suite(dir, 3.0)
        fwrite(path_join(spec.tests_dir, "spin.c"), "int main(void) \{ volatile int x = 1; while (x) \{ \} return 0; \}\n")
        let rows <- audit_suite(spec, "spin", "linux", "interp", @@torture_verdict)
        t |> equal(length(rows), 1)
        if (length(rows) == 1) {
            t |> equal(rows[0].status, "timeout")
            t |> equal(rows[0].reason, "ran longer than 3 s")
        }
    }
    rmdir_rec(dir)
}

[test]
def test_audited_lines(t : T?) {
    t |> run("an audit judges each ledgered id once, by its first line, those the filter holds, sorted") @(t : T?) {
        let lines <- [skip_line("30\tgoto\tr\tP7.7"), skip_line("100\tgoto\tr\tP7.7"), skip_line("30\tother\tr\tnever"), skip_line("200")]
        let all <- audited_lines(lines, "")
        t |> equal(join([for (l in all); "{l.id}:{l.feature}"], " "), "100:goto 200: 30:goto")
        let some <- audited_lines(lines, "0")
        t |> equal(length(some), 3)
        let one <- audited_lines(lines, "20")
        t |> equal(join([for (l in one); l.id], " "), "200")
    }
}

// the stand-in tree a child run of `suites/gcc_torture/run.das` reads from its working folder:
// the tests, the ledger, the ratchet, and the module folders the converted run loads
def make_torture_tree(root : string) : string {
    let tests = path_join(root, "suites/gcc_torture/fetch/gcc/gcc/testsuite/gcc.c-torture/execute")
    mkdir_rec(tests)
    fwrite(path_join(tests, "ok.c"), "int main(void) \{ return 0; \}\n")
    fwrite(path_join(tests, "bad.c"), "int main(void) \{ return 3; \}\n")
    fwrite(path_join(tests, "plain.c"), "int main(void) \{ return 0; \}\n")
    fwrite(path_join(root, "suites/gcc_torture/skip.txt"), "# ledger\nok\tfeature a\treason\tP9.1\nbad\tfeature b\treason\tnever\n")
    fwrite(path_join(root, "suites/gcc_torture/expected_pass.txt"), RATCHET_TEXT)
    var out : string
    run_and_capture(["bash", "-c", "ln -s \"$(pwd)/c_runtime\" \"$(pwd)/dasCRuntime\" \"$1\"", "links", root], out, 60.0)
    return path_join(root, "suites/gcc_torture/expected_pass.txt")
}

// `suites/gcc_torture/run.das -- <flags>` run in `root`: its exit code, its output in `out`
def run_torture(root : string; flags : string; var out : string&) : int {
    let daslang = get_das_root() + "/bin/daslang"
    return run_and_capture(["bash", "-c", "repo=$(pwd); cd \"$1\" && \"$2\" -load_module \"$repo/dasCRuntime\" -load_module \"$repo/c_runtime\" \"$repo/suites/gcc_torture/run.das\" -- $3", "torture", root, daslang, flags], out, 600.0)
}

[test]
def test_audit_cli(t : T?) {
    var dir_error : string
    let root = create_temp_directory("c2das_audit_cli", dir_error)
    t |> equal(dir_error, "")
    if (empty(root)) {
        return
    }
    let ratchet = make_torture_tree(root)
    t |> run("--audit-skips runs the ledger alone and exits 0, the ratchet untouched and never run") @(t : T?) {
        var out : string
        t |> equal(run_torture(root, "--audit-skips", out), 0, out)
        t |> success(fexist(path_join(root, "suites/gcc_torture/work/skip_audit.tsv")), out)
        t |> equal(fexist(path_join(root, "suites/gcc_torture/work/plain")), false, "the ratchet's id ran: {out}")
        t |> equal(fread(ratchet), RATCHET_TEXT)
    }
    t |> run("--audit-skips --update joins the passing ledgered id, not the failing one") @(t : T?) {
        var out : string
        t |> equal(run_torture(root, "--audit-skips --update", out), 0, out)
        t |> equal(fread(ratchet), "# gcc_torture tests that pass under the interpreter; the ratchet, kept sorted\nok\nplain\n")
    }
    rmdir_rec(root)
}

[test]
def test_tier_refusal(t : T?) {
    t |> run("every tier of SUITE_TIERS runs, and its --update records its own ratchet; any other tier is refused by name") @(t : T?) {
        for (tier in SUITE_TIERS) {
            t |> equal(tier_refusal(tier), "", tier)
        }
        t |> equal(tier_refusal("aot"), "unknown tier `aot`: one of interp, jit, exe")
    }
    t |> run("a tier's ratchet sits beside the interpreter's, and a tier whose file is missing is judged by the interpreter's") @(t : T?) {
        t |> equal(tier_ratchet("s/expected_pass.txt", "interp"), "s/expected_pass.txt")
        t |> equal(tier_ratchet("s/expected_pass.txt", "jit"), "s/expected_pass_jit.txt")
        t |> equal(tier_ratchet("s/expected_pass.txt", "exe"), "s/expected_pass_exe.txt")
        t |> equal(judged_ratchet("no_such_suite/expected_pass.txt", "jit"), "no_such_suite/expected_pass.txt")
        t |> equal(judged_ratchet("no_such_suite/expected_pass.txt", "exe"), "no_such_suite/expected_pass.txt")
        t |> equal(tier_refusal(""), "unknown tier ``: one of interp, jit, exe")
    }
    t |> run("each dumper keeps its own lists: Dumper C's interpreter list is <stem>_c.txt, its tiers' <stem>_c_<tier>.txt") @(t : T?) {
        t |> equal(dumper_ratchet("s/expected_pass.txt", "a"), "s/expected_pass.txt")
        t |> equal(dumper_ratchet("s/expected_pass.txt", "c"), "s/expected_pass_c.txt")
        t |> equal(tier_ratchet(dumper_ratchet("s/expected_pass.txt", "c"), "jit"), "s/expected_pass_c_jit.txt")
        t |> equal(tier_ratchet(dumper_ratchet("s/expected_pass.txt", "c"), "exe"), "s/expected_pass_c_exe.txt")
        t |> equal(judged_ratchet(dumper_ratchet("no_such_suite/expected_pass.txt", "c"), "jit"), "no_such_suite/expected_pass_c.txt")
    }
    t |> run("a run whose judged list is missing says so by tier and dumper; one whose list exists says nothing") @(t : T?) {
        t |> equal(missing_ratchet_note("no_such_suite/expected_pass_c.txt", "interp", "c"), "no ratchet for the interp tier under Dumper C: no_such_suite/expected_pass_c.txt does not exist, so only the counts are reported")
        t |> equal(missing_ratchet_note("suites/c_testsuite/expected_pass.txt", "interp", "a"), "")
    }
}

[test]
def test_dumper_refusal(t : T?) {
    t |> run("--dumper a or c runs; c never audits the skip ledger; any other dumper is refused by name") @(t : T?) {
        t |> equal(dumper_refusal("a", false), "")
        t |> equal(dumper_refusal("a", true), "")
        t |> equal(dumper_refusal("c", false), "")
        t |> equal(dumper_refusal("c", true), "--audit-skips audits Dumper A's skip ledger into Dumper A's ratchet; run it with --dumper a")
        t |> equal(dumper_refusal("b", false), "unknown dumper `b`: a or c")
    }
}

[test]
def test_dumper_args_line(t : T?) {
    t |> run("Dumper A's line is the vector dumper_frontend_flags builds, its -D entries summed as their count and table") @(t : T?) {
        for (target in ["linux", "msvc"]) {
            var error : string
            var inscope flags <- dumper_frontend_flags(target_by_name(target), error)
            t |> equal(error, "")
            let defines = length([for (flag in flags); flag; where flag |> starts_with("-D")])
            t |> success(defines > 0, target)
            let line = dumper_args_line(target, "a")
            t |> equal(line, "dumper A clang args ({target}): -target {target_by_name(target).triple} -funsigned-char -w -undef{target == "linux" ? " -mlong-double-64" : ""} {defines} -D entries of frontend/predefined/{target}.defs -nostdinc -isystem frontend/include")
        }
    }
    t |> run("a run under Dumper C has no such line") @(t : T?) {
        t |> equal(dumper_args_line("linux", "c"), "")
    }
}

// `suites/gcc_torture/run.das -- <flags>` run in `root` at DAS_LOG_LEVEL=info with `env` (`NAME=value` words) set:
// its exit code, its output in `out`
def run_torture_env(root, env, flags : string; var out : string&) : int {
    let daslang = get_das_root() + "/bin/daslang"
    return run_and_capture(["bash", "-c", "repo=$(pwd); cd \"$1\" && env DAS_LOG_LEVEL=info $4 \"$2\" -load_module \"$repo/dasCRuntime\" -load_module \"$repo/c_runtime\" \"$repo/suites/gcc_torture/run.das\" -- $3", "torture", root, daslang, flags, env], out, 600.0)
}

[test]
def test_dumper_args_logged(t : T?) {
    var dir_error : string
    let root = create_temp_directory("c2das_dumper_args", dir_error)
    t |> equal(dir_error, "")
    if (empty(root)) {
        return
    }
    make_torture_tree(root)
    t |> run("a suite run logs Dumper A's clang arguments once, -nostdinc and the own include folder among them; --dumper c logs none") @(t : T?) {
        var out : string
        run_torture_env(root, "", "--filter no_such_id", out)
        t |> equal(length(split(out, "[I] dumper A clang args (linux): ")), 2, out)
        t |> success(out |> contains(" -nostdinc -isystem frontend/include\n"), out)
        t |> success(!(out |> contains("{get_full_file_name(".")}")), "no machine path: {out}")
        run_torture_env(root, "", "--filter no_such_id --dumper c", out)
        t |> success(!(out |> contains("dumper A clang args")), out)
    }
    t |> run("a vector that cannot be built logs its error in place of the flags") @(t : T?) {
        var out : string
        run_torture_env(root, "CPATH=/no/such/folder", "--filter no_such_id", out)
        t |> success(out |> contains("[I] dumper A clang args (linux): none, the environment variable CPATH is set (/no/such/folder)"), out)
    }
    rmdir_rec(root)
}

// whether daslang left a cache folder in `dir`
def has_cache(dir : string) : bool => stat(path_join(dir, ".cache")).is_valid

// a program that prints `jit` when the daslang running it was started with `-jit`, `interp` otherwise
let TIER_SOURCE = "#include <stdio.h>\n#include <string.h>\nint main(void) \{\n    char buf[4096];\n    FILE *f = fopen(\"/proc/self/cmdline\", \"rb\");\n    if (!f) return 1;\n    size_t n = fread(buf, 1, sizeof buf - 1, f);\n    fclose(f);\n    buf[n] = 0;\n    for (size_t i = 0; i < n; i += strlen(buf + i) + 1) \{\n        if (strcmp(buf + i, \"-jit\") == 0) \{\n            printf(\"jit\\n\");\n            return 0;\n        \}\n    \}\n    printf(\"interp\\n\");\n    return 0;\n\}\n"

[test]
def test_unit_cache(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_unit_cache", dir_error)
    t |> equal(dir_error, "")
    if (empty(dir)) {
        return
    }
    let c_path = path_join(dir, "tier.c")
    fwrite(c_path, TIER_SOURCE)
    t |> run("a unit run under the interpreter and under the JIT, each in its own work folder, leaves no daslang cache there") @(t : T?) {
        let no_flags : array<string>
        for (tier in ["interp", "jit"]) {
            let work = path_join(dir, tier)
            let run = convert_and_run(c_path, work, "linux", tier, 120.0, no_flags)
            t |> equal(run.converted, true, run.error)
            t |> equal(run.rc, 0, run.output)
            t |> equal(run.output, "{tier}\n", tier)
            t |> equal(has_cache(work), false, tier)
        }
    }
    rmdir_rec(dir)
}

[test]
def test_tier_output(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_tier_output", dir_error)
    t |> equal(dir_error, "")
    if (empty(dir)) {
        return
    }
    let c_path = path_join(dir, "hello.c")
    fwrite(c_path, "int printf(const char *, ...);\nint main(void) \{ printf(\"hi\\n\"); return 0; \}\n")
    t |> run("under DAS_LOG_LEVEL=info every tier's output is the program's alone, no JIT or exe build line in it, and the level is restored") @(t : T?) {
        let level = get_env_variable("DAS_LOG_LEVEL")
        set_env_variable("DAS_LOG_LEVEL", "info")
        let no_flags : array<string>
        for (tier in SUITE_TIERS) {
            let run = convert_and_run(c_path, path_join(dir, tier), "linux", tier, 120.0, no_flags)
            t |> equal(run.converted, true, run.error)
            t |> equal(run.rc, 0, run.output)
            t |> equal(run.output, "hi\n", tier)
        }
        t |> equal(get_env_variable("DAS_LOG_LEVEL"), "info")
        set_env_variable("DAS_LOG_LEVEL", level)
    }
    rmdir_rec(dir)
}

// a program that writes `WRITTEN` into its working folder
let WRITER_SOURCE = "#include <stdio.h>\nint main(void) \{\n    FILE *f = fopen(\"c2das_written.txt\", \"w\");\n    if (!f) return 1;\n    fputs(\"written\\n\", f);\n    return fclose(f);\n\}\n"

// the tree's `git status --porcelain`, run in the working folder
def private tree_status() : string {
    var out : string
    run_and_capture(["git", "status", "--porcelain"], out, 60.0)
    return out
}

[test]
def test_run_folder(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_run_folder", dir_error)
    t |> equal(dir_error, "")
    if (empty(dir)) {
        return
    }
    let c_path = path_join(dir, "writer.c")
    fwrite(c_path, WRITER_SOURCE)
    t |> run("under every tier the file a C program writes lands in its work folder, and the tree's git status is unchanged") @(t : T?) {
        let before = tree_status()
        let no_flags : array<string>
        for (tier in SUITE_TIERS) {
            let work = path_join(dir, tier)
            let run = convert_and_run(c_path, work, "linux", tier, 120.0, no_flags)
            t |> equal(run.converted, true, run.error)
            t |> equal(run.rc, 0, run.output)
            t |> equal(fread(path_join(work, "c2das_written.txt")), "written\n", tier)
        }
        t |> equal(fexist("c2das_written.txt"), false)
        t |> equal(tree_status(), before)
    }
    rmdir_rec(dir)
}

[test]
def test_tier_cli(t : T?) {
    var dir_error : string
    let root = create_temp_directory("c2das_tier_cli", dir_error)
    t |> equal(dir_error, "")
    if (empty(root)) {
        return
    }
    let ratchet = make_torture_tree(root)
    let plain_work = path_join(root, "suites/gcc_torture/work/plain")
    let exe = path_join(plain_work, "plain_exe")
    t |> run("--tier interp, the default, runs the ratchet's id: no daslang cache left in the test's work folder, no exe") @(t : T?) {
        var out : string
        t |> equal(run_torture(root, "--tier interp --filter plain", out), 0, out)
        t |> success(fexist(path_join(root, "suites/gcc_torture/work/plain/plain.das")), out)
        t |> equal(has_cache(plain_work), false, out)
        t |> equal(fexist(exe), false, out)
    }
    t |> run("--tier jit runs it under the JIT, whose library leaves the test's work folder with its cache, no exe") @(t : T?) {
        var out : string
        t |> equal(run_torture(root, "--tier jit --filter plain", out), 0, out)
        t |> equal(has_cache(plain_work), false, out)
        t |> equal(fexist(exe), false, out)
        fwrite(path_join(root, "suites/gcc_torture/fetch/gcc/gcc/testsuite/gcc.c-torture/execute/jitonly.c"), replace(TIER_SOURCE, "printf(\"interp\\n\");\n    return 0;", "return 1;"))
        t |> equal(run_torture(root, "--tier jit --filter jitonly", out), 0, out)
        t |> success(out |> contains("newly passing: jitonly"), out)
        t |> equal(has_cache(path_join(root, "suites/gcc_torture/work/jitonly")), false, out)
    }
    t |> run("--tier exe builds the module's executable beside it and runs that") @(t : T?) {
        var out : string
        t |> equal(run_torture(root, "--tier exe --filter plain", out), 0, out)
        t |> success(fexist(exe), out)
    }
    t |> run("a newly passing id under the JIT or exe is recorded by the tier's own --update") @(t : T?) {
        fwrite(path_join(root, "suites/gcc_torture/fetch/gcc/gcc/testsuite/gcc.c-torture/execute/fresh.c"), "int main(void) \{ return 0; \}\n")
        var out : string
        t |> equal(run_torture(root, "--tier jit --filter fresh", out), 0, out)
        t |> success(out |> contains("newly passing: fresh (run with --update to record)"), out)
        t |> equal(run_torture(root, "--tier exe --filter fresh", out), 0, out)
        t |> success(out |> contains("newly passing: fresh (run with --update to record)"), out)
        t |> equal(run_torture(root, "--filter fresh", out), 0, out)
        t |> success(out |> contains("newly passing: fresh (run with --update to record)"), out)
    }
    let jit_ratchet = path_join(root, "suites/gcc_torture/expected_pass_jit.txt")
    t |> run("--tier jit --update writes the JIT's ratchet from the run and leaves the interpreter's alone") @(t : T?) {
        var out : string
        t |> equal(run_torture(root, "--tier jit --update", out), 0, out)
        t |> equal(fread(jit_ratchet), "# gcc_torture tests that pass under the jit tier; the ratchet, kept sorted\nfresh\njitonly\nplain\n", out)
        t |> equal(fread(ratchet), RATCHET_TEXT)
    }
    t |> run("a JIT run is judged by the JIT's ratchet: an id only it lists breaks the JIT's run, not the interpreter's") @(t : T?) {
        fwrite(path_join(root, "suites/gcc_torture/fetch/gcc/gcc/testsuite/gcc.c-torture/execute/jitonly.c"), "int main(void) \{ return 4; \}\n")
        var out : string
        t |> equal(run_torture(root, "--tier jit --filter jitonly", out), 1, out)
        t |> success(out |> contains("ratchet broken, these passed before: jitonly"), out)
        t |> equal(run_torture(root, "--filter jitonly", out), 0, out)
    }
    t |> run("a listed id that fails under a tier breaks the ratchet under that tier") @(t : T?) {
        fwrite(path_join(root, "suites/gcc_torture/fetch/gcc/gcc/testsuite/gcc.c-torture/execute/plain.c"), "int main(void) \{ return 5; \}\n")
        var out : string
        t |> equal(run_torture(root, "--tier jit --filter plain", out), 1, out)
        t |> success(out |> contains("ratchet broken, these passed before: plain"), out)
    }
    t |> run("an unknown tier exits 2 naming the tiers and runs no test") @(t : T?) {
        rmdir_rec(path_join(root, "suites/gcc_torture/work"))
        var out : string
        t |> equal(run_torture(root, "--tier aot", out), 2, out)
        t |> success(out |> contains("unknown tier `aot`: one of interp, jit, exe"), out)
        t |> equal(fexist(path_join(root, "suites/gcc_torture/work")), false, out)
    }
    t |> run("--tier exe --update writes the exe's ratchet from the run, the interpreter's and the JIT's alone; judged by the interpreter's list until its own exists, it breaks on plain (exits 5 by now)") @(t : T?) {
        let jit_text = fread(jit_ratchet)
        var out : string
        t |> equal(run_torture(root, "--tier exe --update", out), 1, out)
        t |> success(out |> contains("ratchet broken, these passed before: plain"), out)
        t |> equal(fread(path_join(root, "suites/gcc_torture/expected_pass_exe.txt")), "# gcc_torture tests that pass under the exe tier; the ratchet, kept sorted\nfresh\n", out)
        t |> equal(fread(ratchet), RATCHET_TEXT)
        t |> equal(fread(jit_ratchet), jit_text)
    }
    rmdir_rec(root)
}

[test]
def test_closed_phase(t : T?) {
    t |> run("the phase column parses to its phase number, never and other text to -1") @(t : T?) {
        t |> equal(phase_number("P7.5"), 7)
        t |> equal(phase_number("P3.3"), 3)
        t |> equal(phase_number("P4"), 4)
        t |> equal(phase_number("P12.1"), 12)
        t |> equal(phase_number("never"), -1)
        t |> equal(phase_number("P"), -1)
        t |> equal(phase_number("Px.1"), -1)
    }
    t |> run("the highest closed phase is the largest v0.<N>.0 tag, never below the floor") @(t : T?) {
        t |> equal(highest_closed_phase([""]), CLOSED_PHASE_FLOOR)
        t |> equal(highest_closed_phase(["v0.4.0", "v0.5.0", "v0.6.1", "v1.7.0", "v0.x.0"]), 5)
        t |> equal(highest_closed_phase(["v0.2.0"]), CLOSED_PHASE_FLOOR)
        t |> equal(highest_closed_phase(["v0.9.0.0", "v0.9"]), CLOSED_PHASE_FLOOR)
    }
    t |> run("a phase column is never or a row id; anything else is malformed") @(t : T?) {
        for (good in fixed_array("never", "P7", "P7.5", "P5.1c", "P12.10")) {
            t |> equal(phase_well_formed(good), true, good)
        }
        for (bad in fixed_array("P4a", "Px", "P7.", "P.5", "P7.5.1", "P7.c", "p7.5", "", "Never")) {
            t |> equal(phase_well_formed(bad), false, bad)
        }
    }
    t |> run("a phase at or below the highest closed one is closed; never and a later phase are not") @(t : T?) {
        t |> equal(names_closed_phase("P3.3", 4), true)
        t |> equal(names_closed_phase("P4", 4), true)
        t |> equal(names_closed_phase("P5.1c", 4), false)
        t |> equal(names_closed_phase("P7.5", 4), false)
        t |> equal(names_closed_phase("never", 4), false)
    }
}

[test]
def test_review_gate(t : T?) {
    var dir_error : string
    let root = create_temp_directory("c2das_suites_gate", dir_error)
    t |> equal(dir_error, "")
    if (empty(root)) {
        return
    }
    for (suite in fixed_array("c_testsuite", "gcc_torture", "csmith")) {
        mkdir_rec(path_join(root, "suites/{suite}"))
    }
    fwrite(path_join(root, "suites/gcc_torture/skip.txt"), "# ledger\nclosed\tf\tr\tP4\nlive\tf\tr\tP7.5\nnone\tf\tr\tnever\nodd\tf\tr\tP4a\n")
    t |> run("suites/REVIEW.das names a skip line of a closed phase and a malformed phase, and passes a live row and never") @(t : T?) {
        var out : string
        let daslang = get_das_root() + "/bin/daslang"
        let rc = run_and_capture(["bash", "-c", "repo=$(pwd); cd \"$1\" && \"$2\" \"$repo/suites/REVIEW.das\"", "gate", root, daslang], out, 120.0)
        t |> equal(rc, 1, out)
        t |> success(out |> contains("`closed` names P4, a closed phase"), out)
        t |> success(out |> contains("`odd\tf\tr\tP4a`: a skip line is id, feature, reason, ledger row id"), out)
        t |> success(!(out |> contains("`live`")), out)
        t |> success(!(out |> contains("`none`")), out)
        t |> success(!(out |> contains("filter_rules.das")), out)
    }
    t |> run("suites/REVIEW.das names a filter rule whose phase a v0.<N>.0 tag closed") @(t : T?) {
        var out : string
        let daslang = get_das_root() + "/bin/daslang"
        let git = "git -c user.name=gate -c user.email=gate@invalid"
        let script = "repo=$(pwd); cd \"$1\" && git init -q && {git} commit -q --allow-empty -m tag && git tag v0.7.0 && \"$2\" \"$repo/suites/REVIEW.das\""
        let rc = run_and_capture(["bash", "-c", script, "gate", root, daslang], out, 120.0)
        t |> equal(rc, 1, out)
        t |> success(out |> contains("suites/gcc_torture/filter_rules.das: the rule for `_Complex` names P7.5"), out)
        t |> success(!(out |> contains("names never")), out)
    }
    rmdir_rec(root)
}

[test(description = "the runner's run takes --dumper on: an unknown one and Dumper C with --audit-skips refused with exit 2, Dumper C converting each program it runs", timeout = 600)]
def test_runner_dumper(t : T?) {
    let spec = make_suite(path_join(test_temp_dir(), "dumper"), 60.0)
    t |> equal(run_suite_with(spec, Args(dumper = "z"), @@torture_verdict), 2)
    t |> equal(run_suite_with(spec, Args(dumper = "c", audit_skips = true), @@torture_verdict), 2)
    run_suite_with(spec, Args(dumper = "c", filter = "plain"), @@torture_verdict)
    t |> success(stat(path_join(spec.work_dir, "plain/plain.dumper_c.cir.json")).is_reg)
}

[test(description = "a Dumper C run is judged by Dumper C's list alone, and --update under it writes that list", timeout = 600)]
def test_runner_dumper_ratchet(t : T?) {
    let spec = make_suite(path_join(test_temp_dir(), "dumper_ratchet"), 60.0)
    fwrite(path_join(spec.tests_dir, "fails.c"), "int main(void) \{ return 3; \}\n")
    fwrite(spec.expected_pass, "# a\nfails\nplain\n")
    let own = path_join(dir_name(spec.expected_pass), "expected_pass_c.txt")
    t |> equal(run_suite_with(spec, Args(dumper = "a", filter = "fails"), @@torture_verdict), 1, "Dumper A's list breaks on fails")
    t |> equal(run_suite_with(spec, Args(dumper = "c", filter = "fails"), @@torture_verdict), 0, "with no list of its own Dumper C is judged by none, never by Dumper A's")
    t |> equal(run_suite_with(spec, Args(dumper = "c", update = true), @@torture_verdict), 0)
    t |> equal(fread(own), "# standin tests that pass under the interpreter converted by Dumper C; the ratchet, kept sorted\nplain\n")
    t |> equal(fread(spec.expected_pass), "# a\nfails\nplain\n", "Dumper A's list is untouched")
    fwrite(own, "# c\nfails\n")
    t |> equal(run_suite_with(spec, Args(dumper = "c", filter = "fails"), @@torture_verdict), 1, "Dumper C's own list breaks on fails")
}
