options gen2
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio

//! `scripts/preflight.sh --only tests` over stand-in suites in a scratch folder: `PREFLIGHT_TEST_GROUPS`
//! replaces the lane's groups, so the lane's scheduling, its output order and its verdict are the
//! script's own, the suites small

// a stand-in suite `name` under `dir`: one test file whose test runs `body`
def private stand_in(dir, name, body : string) {
    mkdir_rec(path_join(dir, name))
    fwrite(path_join(dir, "{name}/test_{name}.das"), "options gen2\nrequire dastest/testing_boost public\nrequire daslib/fio\n\n[test]\ndef test_{name}(t : T?) \{\n{body}\}\n")
}

// the scratch suites: `slow` sleeps, prints a marker and leaves `slow_done`; `fast` records whether
// `slow_done` was there when it ran and where its stdout goes (a pipe stays `/proc/self/fd/1`, a
// buffered suite's log resolves to that file); `red` fails with a marker; `iso` holds two files; `per`
// holds two files that sleep and print a marker each, and `_per_shared.das`, red were it run as a test file;
// `perred` holds a red file and, sorting after it, a file printing a marker; `noper` holds only a `_` file
def private stand_ins(dir : string) {
    let done = path_join(dir, "slow_done")
    let saw = path_join(dir, "fast_saw")
    let fd1 = path_join(dir, "fast_fd1")
    stand_in(dir, "slow", "    sleep(3000u)\n    print(\"SLOW-AFTER-SLEEP\\n\")\n    fwrite(\"{done}\", \"\")\n    t |> success(true)\n")
    stand_in(dir, "fast", "    fwrite(\"{saw}\", fexist(\"{done}\") ? \"done\" : \"running\")\n    fwrite(\"{fd1}\", get_full_file_name(\"/proc/self/fd/1\"))\n    t |> success(true)\n")
    stand_in(dir, "red", "    t |> failure(\"STAND-IN-RED: the deliberately red suite\")\n")
    stand_in(dir, "iso", "    t |> success(true)\n")
    fwrite(path_join(dir, "iso/test_iso2.das"), fread(path_join(dir, "iso/test_iso.das")) |> replace("test_iso(", "test_iso2("))
    stand_in(dir, "per", "    sleep(4000u)\n    print(\"PER-1-DONE\\n\")\n    t |> success(true)\n")
    fwrite(path_join(dir, "per/test_per2.das"), fread(path_join(dir, "per/test_per.das")) |> replace("test_per(", "test_per2(") |> replace("PER-1", "PER-2"))
    fwrite(path_join(dir, "per/_per_shared.das"), "options gen2\nrequire dastest/testing_boost public\n\n[test]\ndef test_shared(t : T?) \{\n    t |> failure(\"STAND-IN-SHARED: a file starting _ ran as a test file\")\n\}\n")
    mkdir_rec(path_join(dir, "perred"))
    fwrite(path_join(dir, "perred/test_a_red.das"), "options gen2\nrequire dastest/testing_boost public\n\n[test]\ndef test_a_red(t : T?) \{\n    t |> failure(\"PERRED-A: the red file\")\n\}\n")
    fwrite(path_join(dir, "perred/test_b_after.das"), "options gen2\nrequire dastest/testing_boost public\n\n[test]\ndef test_b_after(t : T?) \{\n    print(\"PERRED-B-RAN\\n\")\n    t |> success(true)\n\}\n")
    mkdir_rec(path_join(dir, "noper"))
    fwrite(path_join(dir, "noper/_only.das"), fread(path_join(dir, "per/_per_shared.das")))
}

// the tests lane over `groups` (`;` between groups, a space between the suites of one) with `jobs`,
// `isolated` naming the suites that run under dastest's isolated mode
def private lane(groups, jobs, isolated : string; var out : string&) : int {
    let cmd = "PREFLIGHT_TEST_GROUPS=\"$1\" PREFLIGHT_ISOLATED_SUITES=\"$3\" exec bash scripts/preflight.sh --only tests --jobs \"$2\" 2>&1"
    return run_and_capture(["bash", "-c", cmd, "lane", groups, jobs, isolated], out, 300.0)
}

def private lane(groups : string; jobs : int; var out : string&) : int => lane(groups, "{jobs}", "", out)

// the tests lane over `groups` with `jobs`, `timeouts` the suites' whole-run budgets (`suite=seconds`, a space between),
// `per_file` naming the suites that run one dastest per file
def private budgeted_lane(groups, jobs, timeouts, per_file : string; var out : string&) : int {
    let cmd = "PREFLIGHT_TEST_GROUPS=\"$1\" PREFLIGHT_ISOLATED_SUITES= PREFLIGHT_SUITE_TIMEOUTS=\"$3\" PREFLIGHT_PER_FILE_SUITES=\"$4\" exec bash scripts/preflight.sh --only tests --jobs \"$2\" 2>&1"
    return run_and_capture(["bash", "-c", cmd, "lane", groups, jobs, timeouts, per_file], out, 300.0)
}

// whether `first` appears in `out` before `second`, both present
def private before(out, first, second : string) : bool {
    let a = find(out, first)
    let b = find(out, second)
    return a >= 0 && b >= 0 && a < b
}

[test]
def test_parallel_lane(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_lane", dir_error)
    t |> equal(dir_error, "")
    stand_ins(dir)
    let slow = path_join(dir, "slow")
    let fast = path_join(dir, "fast")
    let red = path_join(dir, "red")
    let saw = path_join(dir, "fast_saw")
    let done = path_join(dir, "slow_done")
    t |> run("groups run at once; each suite's output prints in the listed order, not the finishing one") @(t : T?) {
        remove(done)
        var out : string
        t |> equal(lane("{slow};{fast}", 2, out), 0, out)
        t |> equal(fread(saw), "running", "fast ran while slow slept: {out}")
        t |> success(before(out, "SLOW-AFTER-SLEEP", "fast/test_fast.das"), "slow's output, printed after its sleep, comes first: {out}")
        t |> success(fread(path_join(dir, "fast_fd1")) |> ends_with(".log"), "a parallel suite's output is buffered in a file")
        t |> success(out |> contains("[PASS] tests"), out)
    }
    t |> run("the suites of one group run one after another") @(t : T?) {
        remove(done)
        var out : string
        t |> equal(lane("{slow} {fast}", 2, out), 0, out)
        t |> equal(fread(saw), "done", out)
    }
    t |> run("a red suite fails the lane under parallelism, its failure text printed, the others still run") @(t : T?) {
        remove(done)
        var out : string
        t |> equal(lane("{slow};{red};{fast}", 3, out), 1, out)
        t |> success(out |> contains("STAND-IN-RED: the deliberately red suite"), out)
        t |> success(out |> contains("[FAIL] tests - a suite is red"), out)
        t |> success(before(out, "SLOW-AFTER-SLEEP", "red/test_red.das") && before(out, "red/test_red.das", "fast/test_fast.das"), out)
        t |> equal(fread(saw), "running", out)
    }
    t |> run("--jobs 1 runs the suites one after another in the listed order, the red one still red") @(t : T?) {
        remove(done)
        var out : string
        t |> equal(lane("{slow};{red};{fast}", 1, out), 1, out)
        t |> equal(fread(saw), "done", out)
        t |> equal(fread(path_join(dir, "fast_fd1")), "/proc/self/fd/1", "a sequential suite's output streams")
        t |> success(out |> contains("STAND-IN-RED: the deliberately red suite"), out)
        t |> success(before(out, "slow/test_slow.das", "red/test_red.das") && before(out, "red/test_red.das", "fast/test_fast.das"), out)
    }
    t |> run("a --jobs that is not a positive count is refused") @(t : T?) {
        for (jobs in ["0", "00", "", "abc"]) {
            var out : string
            t |> equal(lane(fast, jobs, "", out), 2, "--jobs '{jobs}': {out}")
            t |> success(out |> contains("--jobs takes a positive count"), "--jobs '{jobs}': {out}")
        }
    }
    t |> run("a named suite folder that does not exist is a red lane naming it") @(t : T?) {
        let missing = path_join(dir, "no/such/suite")
        var out : string
        t |> equal(lane("{fast};{missing}", 2, out), 1, out)
        t |> success(out |> contains("[FAIL] tests - PREFLIGHT_TEST_GROUPS names {missing}, no such suite folder"), out)
    }
    t |> run("an isolated suite runs each file in its own worker; --jobs 1 runs it single-threaded") @(t : T?) {
        let iso = path_join(dir, "iso")
        var out : string
        t |> equal(lane("{iso};{fast}", "2", iso, out), 0, out)
        t |> success(out |> contains("Running 2 tests in isolated mode"), out)
        t |> equal(lane("{iso};{fast}", "2", "", out), 0, out)
        t |> success(!(out |> contains("isolated mode")), out)
        t |> equal(lane("{iso};{fast}", "1", iso, out), 0, out)
        t |> success(!(out |> contains("isolated mode")), out)
    }
    t |> run("a suite's budget bounds its whole run, in parallel and with --jobs 1; a suite without one keeps dastest's") @(t : T?) {
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(budgeted_lane("{slow};{fast}", jobs, "{slow}=1", "", out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - timeout: {slow} ran past its limit of 1 s"), "--jobs {jobs}: {out}")
            t |> success(!(out |> contains("SLOW-AFTER-SLEEP")), "--jobs {jobs}: {out}")
            t |> equal(budgeted_lane("{slow};{fast}", jobs, "{fast}=1", "", out), 0, "--jobs {jobs}: {out}")
            t |> success(out |> contains("SLOW-AFTER-SLEEP"), "--jobs {jobs}: {out}")
        }
    }
    rmdir_rec(dir)
}

[test]
def test_lane_verdicts(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_verdicts", dir_error)
    t |> equal(dir_error, "")
    stand_ins(dir)
    let slow = path_join(dir, "slow")
    let fast = path_join(dir, "fast")
    let red = path_join(dir, "red")

    t |> run("a suite past its limit is a timeout naming the suite and the limit, apart from a red suite; a red suite is named") @(t : T?) {
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(budgeted_lane("{slow};{red}", jobs, "{slow}=1", "", out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("[tests] {slow} timeout: ran past its limit of 1 s\n"), "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - timeout: {slow} ran past its limit of 1 s; a suite is red: {red}\n"), "--jobs {jobs}: {out}")
            t |> equal(budgeted_lane("{slow};{fast}", jobs, "{slow}=1", "", out), 1, "--jobs {jobs}: {out}")
            t |> success(!(out |> contains("a suite is red")), "--jobs {jobs}: {out}")
            t |> success(!(out |> contains("[tests] {fast} timeout")), "--jobs {jobs}: {out}")
        }
    }
    t |> run("every suite's wall time prints beside its limit, dastest's 1200 s where suite_timeouts names none") @(t : T?) {
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(budgeted_lane("{slow};{fast}", jobs, "{slow}=60", "", out), 0, "--jobs {jobs}: {out}")
            let slow_line = wall_line(out, slow)
            t |> success(slow_line |> ends_with(" s of 60 s") && slow_line != "[tests] {slow} 0 s of 60 s", "--jobs {jobs}: slow sleeps 3 s: {out}")
            t |> success(wall_line(out, fast) |> ends_with(" s of 1200 s"), "--jobs {jobs}: {out}")
            t |> success(before(out, "SLOW-AFTER-SLEEP", "[tests] {slow} "), "--jobs {jobs}: the line follows the suite's output: {out}")
        }
    }
    t |> run("the default limits are converter/tests 4800 s and ports/tests 3300 s, the env override replacing them") @(t : T?) {
        t |> success(fread("scripts/preflight.sh") |> contains("PREFLIGHT_SUITE_TIMEOUTS-compare/tests=3600 converter/tests=4800 ports/tests=3300 c_import/tests=1800}"), "the default suite_timeouts of scripts/preflight.sh")
    }
    rmdir_rec(dir)
}

[test]
def test_timeout_overrides(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_overrides", dir_error)
    t |> equal(dir_error, "")
    stand_ins(dir)
    let fast = path_join(dir, "fast")
    t |> run("an override that is no positive count is refused before any suite runs, the entry named") @(t : T?) {
        for (value in ["0", "-1", "abc", "", "00"]) {
            let entry = "{fast}={value}"
            var out : string
            t |> equal(budgeted_lane(fast, "2", entry, "", out), 1, "'{entry}': {out}")
            t |> success(out |> contains("[FAIL] tests - PREFLIGHT_SUITE_TIMEOUTS entry '{entry}': the limit is not a positive count of seconds\n"), "'{entry}': {out}")
            t |> success(!(out |> contains("[tests] ")), "'{entry}': no suite ran: {out}")
        }
        var out : string
        t |> equal(budgeted_lane(fast, "2", fast, "", out), 1, out)
        t |> success(out |> contains("[FAIL] tests - PREFLIGHT_SUITE_TIMEOUTS entry '{fast}': the limit is not a positive count of seconds\n"), out)
    }
    t |> run("an override naming no suite of the lane is refused; a default suite's name is one") @(t : T?) {
        let unknown = path_join(dir, "no/such/suite")
        var out : string
        t |> equal(budgeted_lane(fast, "2", "{unknown}=5", "", out), 1, out)
        t |> success(out |> contains("[FAIL] tests - PREFLIGHT_SUITE_TIMEOUTS entry '{unknown}=5': no suite of the lane is named {unknown}\n"), out)
        t |> equal(budgeted_lane(fast, "2", "{fast}=60 converter/tests=4800", "", out), 0, out)
        t |> success(wall_line(out, fast) |> ends_with(" s of 60 s"), out)
    }
    rmdir_rec(dir)
}

// the `[tests] <suite> ...` wall-time line of `out`, empty when none
def private wall_line(out, suite : string) : string {
    for (line in split(out, "\n")) {
        if (line |> starts_with("[tests] {suite} ") && !(line |> contains(" timeout: "))) {
            return line
        }
    }
    return ""
}

[test]
def test_fetch_skips(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_fetch_skip", dir_error)
    t |> equal(dir_error, "")
    stand_in(dir, "fast", "    t |> success(true)\n")
    stand_in(dir, "nofetch", "    t |> skip(\"no stand/fetch/x: run stand/fetch.sh\")\n")
    stand_in(dir, "noscript", "    t |> skip(\"no fetch/dasX: scripts/fetch_dasx.sh\")\n")
    stand_in(dir, "optin", "    t |> skip(\"emcmake is not on PATH: the wasm toolchain is opt-in, P9.35\")\n")
    let fast = path_join(dir, "fast")
    let nofetch = path_join(dir, "nofetch")
    let noscript = path_join(dir, "noscript")
    let optin = path_join(dir, "optin")
    t |> run("a test skipped for a missing fetch fails the lane, the suite and the skip named, in parallel and with --jobs 1") @(t : T?) {
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(lane("{nofetch};{fast}", "{jobs}", "", out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - a test skipped for a missing fetch, {nofetch}: no stand/fetch/x: run stand/fetch.sh\n"), "--jobs {jobs}: {out}")
            t |> success(!(out |> contains("a suite is red")), "--jobs {jobs}: {out}")
            t |> equal(lane("{noscript};{fast}", "{jobs}", "", out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - a test skipped for a missing fetch, {noscript}: no fetch/dasX: scripts/fetch_dasx.sh\n"), "--jobs {jobs}: {out}")
        }
    }
    t |> run("a missing-fetch skip in an isolated suite fails the lane, in parallel (isolated mode) and with --jobs 1") @(t : T?) {
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(lane("{nofetch};{fast}", jobs, nofetch, out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - a test skipped for a missing fetch, {nofetch}: no stand/fetch/x: run stand/fetch.sh\n"), "--jobs {jobs}: {out}")
        }
    }
    t |> run("a skip by design, naming no fetch script, passes the lane") @(t : T?) {
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(lane("{optin};{fast}", "{jobs}", "", out), 0, "--jobs {jobs}: {out}")
            t |> success(out |> contains("skipped: emcmake is not on PATH"), "--jobs {jobs}: {out}")
            t |> success(out |> contains("[PASS] tests"), "--jobs {jobs}: {out}")
        }
    }
    t |> run("the skip reason prints even when the caller's log level hides LOG_INFO") @(t : T?) {
        var out : string
        let cmd = "DAS_LOG_LEVEL=warning PREFLIGHT_TEST_GROUPS=\"$1\" PREFLIGHT_ISOLATED_SUITES= exec bash scripts/preflight.sh --only tests --jobs 2 2>&1"
        t |> equal(run_and_capture(["bash", "-c", cmd, "lane", nofetch], out, 300.0), 1, out)
        t |> success(out |> contains("a test skipped for a missing fetch, {nofetch}"), out)
    }
    t |> run("the env gate fetches chibicc under the tests lane, which chibicc/tests reads") @(t : T?) {
        t |> success(fread("scripts/preflight.sh") |> contains("chibicc/fetch.sh >/dev/null || \{ fail env"), "the env gate of scripts/preflight.sh")
    }
    rmdir_rec(dir)
}

[test]
def test_per_file_lane(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_per_file", dir_error)
    t |> equal(dir_error, "")
    stand_ins(dir)
    let fast = path_join(dir, "fast")
    t |> run("a per-file suite runs one dastest per test file, each with the suite's whole-run budget to itself, in parallel and with --jobs 1; a file starting `_` is no test file") @(t : T?) {
        let per = path_join(dir, "per")
        var out : string
        for (jobs in ["2", "1"]) {
            // both files' sleeps together pass the budget, each alone stays inside it
            t |> equal(budgeted_lane("{per};{fast}", jobs, "{per}=7", "", out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - timeout: {per} ran past its limit of 7 s"), "--jobs {jobs}: {out}")
            t |> equal(budgeted_lane("{per};{fast}", jobs, "{per}=7", per, out), 0, "--jobs {jobs}: {out}")
            t |> success(out |> contains("PER-1-DONE") && out |> contains("PER-2-DONE"), "--jobs {jobs}: {out}")
            t |> success(wall_line(out, per) |> ends_with(" s of 7 s per file"), "--jobs {jobs}: {out}")
            t |> success(!(out |> contains("STAND-IN-SHARED")), "--jobs {jobs}: {out}")
            // each file alone sleeps past this budget: the budget bounds every file, not only the suite
            t |> equal(budgeted_lane("{per};{fast}", jobs, "{per}=2", per, out), 1, "--jobs {jobs}: {out}")
            t |> success(!(out |> contains("PER-1-DONE")) && !(out |> contains("PER-2-DONE")), "--jobs {jobs}: {out}")
            t |> success(out |> contains("[tests] {per} timeout: ran past its limit of 2 s per file\n"), "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - timeout: {per} ran past its limit of 2 s"), "--jobs {jobs}: {out}")
        }
    }
    t |> run("a per-file suite with a red file and a timed-out file is named under both, in parallel and with --jobs 1") @(t : T?) {
        let perboth = path_join(dir, "perboth")
        mkdir_rec(perboth)
        fwrite(path_join(perboth, "test_a_red.das"), fread(path_join(dir, "perred/test_a_red.das")))
        fwrite(path_join(perboth, "test_b_slow.das"), fread(path_join(dir, "slow/test_slow.das")))
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(budgeted_lane("{perboth};{fast}", jobs, "{perboth}=1", perboth, out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - timeout: {perboth} ran past its limit of 1 s per file; a suite is red: {perboth}\n"), "--jobs {jobs}: {out}")
        }
    }
    t |> run("a red file reddens a per-file suite and the files after it still run, in parallel and with --jobs 1") @(t : T?) {
        let perred = path_join(dir, "perred")
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(budgeted_lane("{perred};{fast}", jobs, "", perred, out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - a suite is red"), "--jobs {jobs}: {out}")
            t |> success(out |> contains("PERRED-A: the red file"), "--jobs {jobs}: {out}")
            t |> success(out |> contains("PERRED-B-RAN"), "--jobs {jobs}: {out}")
        }
    }
    t |> run("a per-file suite with no test file is red, the reason printed, in parallel and with --jobs 1") @(t : T?) {
        let noper = path_join(dir, "noper")
        var out : string
        for (jobs in ["2", "1"]) {
            t |> equal(budgeted_lane("{noper};{fast}", jobs, "", noper, out), 1, "--jobs {jobs}: {out}")
            t |> success(out |> contains("preflight: per-file suite {noper} holds no test file"), "--jobs {jobs}: {out}")
            t |> success(out |> contains("[FAIL] tests - a suite is red"), "--jobs {jobs}: {out}")
        }
    }
    t |> run("lua/tests is the default per-file suite") @(t : T?) {
        t |> success(fread("scripts/preflight.sh") |> contains("PREFLIGHT_PER_FILE_SUITES-lua/tests}"), "the default per-file list of scripts/preflight.sh")
    }
    rmdir_rec(dir)
}

// the words of the line of `script` that starts `prefix`, up to the `close` byte that ends the list
def private listed_words(script, prefix, close : string) : array<string> {
    for (line in split(script, "\n")) {
        if (starts_with(line, prefix)) {
            let rest = slice(line, length(prefix))
            return <- [for (word in split(slice(rest, 0, find(rest, close)), " ")); word; where !empty(word)]
        }
    }
    return <- array<string>()
}

[test(description = "c_import/tests is a default suite of the tests lane with a budget of its own, and c_import a folder the format, lint and compile gates read")]
def test_c_import_in_lanes(t : T?) {
    let script = fread("scripts/preflight.sh")
    t |> success(has_value(listed_words(script, "suite_order=(", ")"), "c_import/tests"), "suite_order")
    t |> success(has_value(listed_words(script, "test_groups=(", ")"), "c_import/tests"), "test_groups")
    t |> success(has_value(listed_words(script, "read -ra suite_timeouts <<< \"$\{PREFLIGHT_SUITE_TIMEOUTS-", "\}"), "c_import/tests=1800"), "suite_timeouts")
    t |> success(has_value(listed_words(script, "das_dirs=(); for d in $\{PREFLIGHT_DAS_DIRS-", "\}"), "c_import"), "das_dirs")
}

// `scripts/preflight.sh --only lint` over the `.das` files of `dir` alone, at env.sh's log level, no corpus fetched
def private lint_gate(dir : string; var out : string&) : int {
    let cmd = "DAS_LOG_LEVEL=info PREFLIGHT_DAS_DIRS=\"$1\" PREFLIGHT_IMPORT_FETCHES=true exec bash scripts/preflight.sh --only lint 2>&1"
    return run_and_capture(["bash", "-c", cmd, "lint", dir], out, 300.0)
}

[test(description = "the lint gate reads any output as findings: a compile's LOG_INFO lines never reach it, a real finding still turns it red", timeout = 600)]
def test_lint_gate(t : T?) {
    var dir_error : string
    let root = create_temp_directory("c2das_preflight_lint", dir_error)
    t |> equal(dir_error, "")
    let clean = path_join(root, "clean")
    mkdir_rec(clean)
    let scanner = path_join(clean, "scanner.das")
    fwrite(scanner, "options gen2\n\nrequire flex/flex_macro\n\n//! a stand-in scanner\n[flex]\ndef scan(var lx : FlexLexer) : bool \{\n    rule(\"a\") \{\n        lx |> emit(1)\n    \}\n\}\n")
    let red = path_join(root, "red")
    mkdir_rec(red)
    fwrite(path_join(red, "finding.das"), "options gen2\n\n//! a stand-in with one finding\ndef probe : int \{\n    var x = 1\n    return x\n\}\n")
    t |> run("the stand-in's compile logs at LOG_INFO, which env.sh's level shows") @(t : T?) {
        var out : string
        let cmd = ". scripts/env.sh && DAS_LOG_LEVEL=info das \"$DASLANG_ROOT/utils/lint/main.das\" -- \"$1\" --quiet 2>&1"
        let rc = run_and_capture(["bash", "-c", cmd, "lint", scanner], out, 300.0)
        t |> equal(rc, 0, out)
        t |> success(out |> contains("[I] [flex] scan"), out)
    }
    t |> run("a clean folder whose compile logs at LOG_INFO passes the gate, no log line in its output") @(t : T?) {
        var out : string
        let rc = lint_gate(clean, out)
        t |> equal(rc, 0, out)
        t |> success(out |> contains("[PASS] lint"), out)
        t |> success(!(out |> contains("[I] ")), out)
    }
    t |> run("a planted finding turns the gate red, the finding printed") @(t : T?) {
        var out : string
        let rc = lint_gate(red, out)
        t |> equal(rc, 1, out)
        t |> success(out |> contains("LINT003"), out)
        t |> success(out |> contains("[FAIL] lint - findings above"), out)
    }
    rmdir_rec(root)
}

// `gate` alone over the `.das` files of `dir`, `fetches` (a space between commands) standing in for the
// fetches of the corpora a `%c_import~` module imports from
def private fetching_gate(gate, dir, fetches : string; var out : string&) : int {
    let cmd = "PREFLIGHT_DAS_DIRS=\"$1\" PREFLIGHT_IMPORT_FETCHES=\"$2\" exec bash scripts/preflight.sh --only \"$3\" 2>&1"
    return run_and_capture(["bash", "-c", cmd, "gate", dir, fetches, gate], out, 300.0)
}

// `path` with its `.` and `..` steps folded
def private folded(path : string) : string {
    var steps : array<string>
    for (step in split(path, "/")) {
        if (step == "..") {
            steps |> resize(empty(steps) ? 0 : length(steps) - 1)
        } elif (step != "." && !empty(step)) {
            steps |> push(step)
        }
    }
    return join(steps, "/")
}

// the fetch script, `<folder>/fetch.sh`, of every C file under a `<folder>/fetch/` that a `%c_import~` of a
// committed module under the gates' folders imports
def private imported_fetches(script : string) : array<string> {
    let dirs <- listed_words(script, "das_dirs=(); for d in $\{PREFLIGHT_DAS_DIRS-", "\}")
    var argv <- ["git", "ls-files", "--"]
    argv |> reserve(length(argv) + length(dirs))
    for (d in dirs) {
        argv |> push("{d}/*.das")
    }
    var listing : string
    run_and_capture(argv, listing, 60.0)
    var res : array<string>
    for (file in split(listing, "\n")) {
        for (line in split(empty(file) ? "" : fread(file), "\n")) {
            let at = find(line, "%c_import~ ")
            if (at < 0) {
                continue
            }
            let body = slice(line, at + 11)
            for (word in split(slice(body, 0, find(body, "|") >= 0 ? find(body, "|") : find(body, "%%")), " ")) {
                let c_file = folded("{dir_name(file)}/{word}")
                let cut = find(c_file, "/fetch/")
                if (cut >= 0 && !has_value(res, "{slice(c_file, 0, cut)}/fetch.sh")) {
                    res |> push("{slice(c_file, 0, cut)}/fetch.sh")
                }
            }
        }
    }
    return <- res
}

[test(description = "the gates that compile the tree's modules fetch every corpus a `%c_import~` module imports from before they compile, a failed fetch failing the gate", timeout = 600)]
def test_import_fetches(t : T?) {
    let script = fread("scripts/preflight.sh")
    t |> run("every fetched C file a committed module imports has its folder's fetch script in the default list") @(t : T?) {
        let needed <- imported_fetches(script)
        t |> success(has_value(needed, "suites/c_testsuite/fetch.sh"), "the c_import tests import c-testsuite files: {needed}")
        let listed <- listed_words(script, "read -ra import_fetches <<< \"$\{PREFLIGHT_IMPORT_FETCHES-", "\}")
        for (f in needed) {
            t |> success(has_value(listed, f), "{f} is not in import_fetches")
        }
    }
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_import_fetch", dir_error)
    t |> equal(dir_error, "")
    fwrite(path_join(dir, "clean.das"), "options gen2\n\n//! a stand-in module\ndef probe : int => 1\n")
    t |> run("a failed fetch fails the lint, compile and ast-verify gates, the fetch named") @(t : T?) {
        for (gate in ["lint", "compile", "ast-verify"]) {
            var out : string
            t |> equal(fetching_gate(gate, dir, "true false", out), 1, "{gate}: {out}")
            t |> success(out |> contains("[FAIL] {gate} - false cannot fetch the corpus a %c_import~ module of the tree imports"), "{gate}: {out}")
        }
    }
    t |> run("with every fetch done the gates run") @(t : T?) {
        for (gate in ["lint", "compile"]) {
            var out : string
            t |> equal(fetching_gate(gate, dir, "true", out), 0, "{gate}: {out}")
            t |> success(out |> contains("[PASS] {gate}"), "{gate}: {out}")
        }
    }
    rmdir_rec(dir)
}

// `scripts/preflight.sh --only ast-verify` over `files` (a space between) as the changed files, `verifier` (when not
// empty) standing in for the verifier command, no corpus fetched
def private ast_verify_gate(files, verifier : string; var out : string&) : int {
    let knob = empty(verifier) ? "" : "PREFLIGHT_AST_VERIFY=\"$2\" "
    let cmd = "PREFLIGHT_CHANGED_DAS=\"$1\" {knob}PREFLIGHT_IMPORT_FETCHES=true exec bash scripts/preflight.sh --only ast-verify 2>&1"
    return run_and_capture(["bash", "-c", cmd, "gate", files, verifier], out, 300.0)
}

[test(description = "the ast-verify gate fails a changed module that does not compile or that the verifier exits nonzero on, the file and the tool's first lines shown; a finding fails it as before; a clean module passes", timeout = 600)]
def test_ast_verify_gate(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_ast_verify", dir_error)
    t |> equal(dir_error, "")
    let clean = path_join(dir, "clean.das")
    fwrite(clean, "options gen2\n\n//! a stand-in module\ndef probe : int => 1\n")
    let broken = path_join(dir, "broken.das")
    fwrite(broken, "options gen2\n\ndef probe : int \{\n    return 1 +\n")
    let missing = path_join(dir, "missing.das")
    fwrite(missing, "options gen2\n\nrequire no_such_module_of_the_gate_test\n\ndef probe : int => 1\n")
    let finding = path_join(dir, "finding.sh")
    fwrite(finding, "echo 'AST verify: a stand-in finding'\nexit 1\n")
    t |> run("a clean changed module passes") @(t : T?) {
        var out : string
        t |> equal(ast_verify_gate(clean, "", out), 0, out)
        t |> success(out |> contains("[PASS] ast-verify (1 changed files)"), out)
    }
    t |> run("a changed module that does not compile or requires a missing module fails the gate, the file and the compile error shown") @(t : T?) {
        for (f in [broken, missing]) {
            var out : string
            t |> equal(ast_verify_gate("{clean} {f}", "", out), 1, "{f}: {out}")
            t |> success(out |> contains("[FAIL] ast-verify - {f} does not compile or cannot be verified (exit "), "{f}: {out}")
            t |> success(out |> contains("error["), "{f}: {out}")
        }
    }
    t |> run("a verifier that exits nonzero without a finding fails the gate") @(t : T?) {
        var out : string
        t |> equal(ast_verify_gate(clean, "false", out), 1, out)
        t |> success(out |> contains("[FAIL] ast-verify - {clean} does not compile or cannot be verified (exit 1), its first lines above"), out)
    }
    t |> run("a finding fails the gate, its line shown") @(t : T?) {
        var out : string
        t |> equal(ast_verify_gate(clean, "bash {finding}", out), 1, out)
        t |> success(out |> contains("AST verify: a stand-in finding\n[FAIL] ast-verify - {clean}\n"), out)
    }
    rmdir_rec(dir)
}

[test(description = "the ast-verify gate verifies the translator's host in the stage the site script builds, where its bare requires of the converter's modules resolve; a broken copy of it fails", timeout = 900)]
def test_ast_verify_gate_translator_stage(t : T?) {
    t |> run("the host passes in the stage") @(t : T?) {
        var out : string
        t |> equal(ast_verify_gate("web/translator/main_web.das", "", out), 0, out)
        t |> success(out |> contains("[PASS] ast-verify (1 changed files)"), out)
    }
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_translator_stage", dir_error)
    t |> equal(dir_error, "")
    let host = path_join(dir, "web/translator/main_web.das")
    mkdir_rec(path_join(dir, "web/translator"))
    fwrite(host, fread("web/translator/main_web.das") + "\ndef private broken_by_the_gate_test : int \{\n    return no_such_name\n\}\n")
    t |> run("a broken copy of the host fails in the stage, the compile error shown") @(t : T?) {
        var out : string
        t |> equal(ast_verify_gate(host, "", out), 1, out)
        t |> success(out |> contains("[FAIL] ast-verify - {host} does not compile or cannot be verified (exit "), out)
        t |> success(out |> contains("no_such_name"), out)
    }
    rmdir_rec(dir)
}

let private COUNTS_WATCHED = fixed_array("frontend/c_stand_in.das", "frontend/tests/_parse_counts.das", "VERSIONS.md")
let private COUNTS_UNWATCHED = fixed_array("frontend/tests/test_stand_in.das", "frontend/ARCHITECTURE.md", "converter/stand_in.das")

//! `--only parse-counts` over the uncommitted changes of the repository `repo`, `daslang` standing in for the binary that runs the counter, `fetches` for the corpus fetches, `base` the ref it is compared with, one this repository has too
def private parse_counts_gate(repo, daslang, fetches : string; var out : string&; base : string = "HEAD") : int {
    let cmd = "PREFLIGHT_BASE=\"$4\" PREFLIGHT_PARSE_COUNTS_REPO=\"$1\" DASLANG=\"$2\" PREFLIGHT_PARSE_COUNTS_FETCHES=\"$3\" exec bash scripts/preflight.sh --only parse-counts 2>&1"
    return run_and_capture(["bash", "-c", cmd, "gate", repo, daslang, fetches, base], out, 300.0)
}

[test(description = "the parse-counts gate is skipped until a frontend/*.das, its counter or VERSIONS.md changes, then passes or fails with the counter's exit code, and a failed corpus fetch fails it before the counter runs", timeout = 600)]
def test_parse_counts_gate(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_parse_counts", dir_error)
    t |> equal(dir_error, "")
    for (folder in ["frontend/tests", "converter"]) {
        mkdir_rec(path_join(dir, folder))
    }
    for (watched, unwatched in COUNTS_WATCHED, COUNTS_UNWATCHED) {
        fwrite(path_join(dir, watched), "before\n")
        fwrite(path_join(dir, unwatched), "before\n")
    }
    var git_out : string
    let git = "cd \"$1\" && git init -q && git add -A && git -c user.name=stand-in -c user.email=stand-in@example.invalid -c commit.gpgsign=false commit -q -m base 2>&1"
    let git_rc = run_and_capture(["bash", "-c", git, "git", dir], git_out, 60.0)
    t |> equal(git_rc, 0, git_out)
    t |> run("with none of its files changed the gate is skipped") @(t : T?) {
        for (file in COUNTS_UNWATCHED) {
            fwrite(path_join(dir, file), "after\n")
        }
        var out : string
        let rc = parse_counts_gate(dir, "false", "false", out)
        t |> equal(rc, 0, out)
        t |> success(out |> contains("[SKIP] parse-counts - no frontend/*.das and no pin changed\n"), out)
    }
    t |> run("a change of each of its files runs the counter, whose exit 0 passes the gate") @(t : T?) {
        for (file in COUNTS_WATCHED) {
            fwrite(path_join(dir, file), "after\n")
            var out : string
            let rc = parse_counts_gate(dir, "echo", "true", out)
            t |> equal(rc, 0, "{file}: {out}")
            t |> success(out |> contains(" frontend/tests/_parse_counts.das\n[PASS] parse-counts\n"), "{file}: {out}")
            fwrite(path_join(dir, file), "before\n")
        }
    }
    fwrite(path_join(dir, "VERSIONS.md"), "after\n")
    t |> run("a counter that exits nonzero fails the gate") @(t : T?) {
        var out : string
        let rc = parse_counts_gate(dir, "false", "true", out)
        t |> equal(rc, 1, out)
        t |> success(out |> contains("[FAIL] parse-counts - a parser does over 1 % more work per token than frontend/tests/_parse_counts.das holds, or a unit is refused"), out)
    }
    t |> run("a failed corpus fetch fails the gate, the fetch named, the counter not run") @(t : T?) {
        var out : string
        let rc = parse_counts_gate(dir, "echo", "true false", out)
        t |> equal(rc, 1, out)
        t |> success(out |> contains("[FAIL] parse-counts - false cannot fetch its corpus at the VERSIONS.md pin"), out)
        t |> success(!(out |> contains("_parse_counts.das\n")), out)
    }
    rmdir_rec(dir)
}

let private COUNTS_LR = "\"doom lr\" => (13.25lf, 270.5lf)"

//! a counter's source holding the `REFERENCE` entries `entries` and the limit `rise`
def private counts_source(entries, rise : string) : string =>
    "let RISE = {rise}\nlet REFERENCE <- \{\n    {entries}\n\}\n"

//! commits `entries` and `rise` as the counter's in the repository `repo` under `message`
def private commit_counts(t : T?; repo, entries, message : string; rise : string = "1.01lf") {
    mkdir_rec(path_join(repo, "frontend/tests"))
    fwrite(path_join(repo, "frontend/tests/_parse_counts.das"), counts_source(entries, rise))
    let git = "cd \"$1\" && git add -A && git -c user.name=stand-in -c user.email=stand-in@example.invalid -c commit.gpgsign=false commit -q -m \"$2\" 2>&1"
    var out : string
    let rc = run_and_capture(["bash", "-c", git, "git", repo, message], out, 60.0)
    t |> equal(rc, 0, out)
}

def private counts_git(t : T?; repo, command : string) {
    var out : string
    let rc = run_and_capture(["bash", "-c", "cd \"$1\" && {command} 2>&1", "git", repo], out, 60.0)
    t |> equal(rc, 0, out)
}

let private COUNTS_BEFORE = "\"doom rd\" => (14.00lf, 50.00lf), {COUNTS_LR}"
let private COUNTS_REFUSAL = "[FAIL] parse-counts - RISE or a REFERENCE number of frontend/tests/_parse_counts.das is raised, or a key added or removed (above): take the added work out, or write a line 'parse-counts-raise: <reason>' in a commit message of the branch and the same line in the PR body\n"

//! a scratch repository whose `start` tag and `origin/main` hold a counter with `COUNTS_BEFORE`
def private counts_repo(t : T?) : string {
    var dir_error : string
    let dir = create_temp_directory("c2das_preflight_parse_reference", dir_error)
    t |> equal(dir_error, "")
    counts_git(t, dir, "git init -q")
    commit_counts(t, dir, COUNTS_BEFORE, "base")
    counts_git(t, dir, "git tag start && git update-ref refs/remotes/origin/main start")
    return dir
}

//! the gate's output over one commit of `entries` and `rise` on `start`, its exit code `want`
def private counts_over_start(t : T?; dir, entries, message : string; want : int; rise : string = "1.01lf") : string {
    counts_git(t, dir, "git reset -q --hard start")
    commit_counts(t, dir, entries, message, rise)
    var out : string
    let rc = parse_counts_gate(dir, "echo", "true", out, "origin/main")
    t |> equal(rc, want, out)
    t |> equal(out |> contains("[PASS] parse-counts\n"), want == 0, out)
    to_log(LOG_INFO, "{message}:\n{out}\n")
    return out
}

[test(description = "the parse-counts gate prints each REFERENCE entry that differs from the merge base, and a raised number or a key added or removed fails it unless a commit of the branch has a parse-counts-raise line with a reason", timeout = 600)]
def test_parse_counts_reference(t : T?) {
    let dir = counts_repo(t)
    let raised = "\"doom rd\" => (14.00lf, 55.00lf), {COUNTS_LR}"
    let raised_line = "REFERENCE doom rd: entries 14.00 -> 14.00 (+0.00 %), statements 50.00 -> 55.00 (+10.00 %) RAISED\n"
    t |> run("a table whose numbers stay prints no entry and passes") @(t : T?) {
        let out = counts_over_start(t, dir, "{COUNTS_LR},\n    \"doom rd\" => (14.0lf, 50.0lf) // \"old rd\" => (1.0lf, 1.0lf)", "respelled", 0)
        t |> success(!(out |> contains("REFERENCE ")), out)
    }
    t |> run("a lowered number is printed and passes") @(t : T?) {
        let out = counts_over_start(t, dir, "\"doom rd\" => (14.00lf, 45.00lf), {COUNTS_LR}", "lowered", 0)
        t |> success(out |> contains("REFERENCE doom rd: entries 14.00 -> 14.00 (+0.00 %), statements 50.00 -> 45.00 (-10.00 %)\n"), out)
        t |> success(!(out |> contains("REFERENCE doom lr")), out)
    }
    t |> run("a raised number is printed and fails") @(t : T?) {
        let out = counts_over_start(t, dir, raised, "raised", 1)
        t |> success(out |> contains(raised_line), out)
        t |> success(out |> contains(COUNTS_REFUSAL), out)
    }
    t |> run("either number raised by any amount fails, the other lowered") @(t : T?) {
        let out = counts_over_start(t, dir, "\"doom rd\" => (14.01lf, 40.00lf), {COUNTS_LR}", "raised a little", 1)
        t |> success(out |> contains("entries 14.00 -> 14.01 (+0.07 %), statements 50.00 -> 40.00 (-20.00 %) RAISED\n"), out)
    }
    t |> run("a line with no reason, or not at the start of a line, justifies nothing") @(t : T?) {
        counts_over_start(t, dir, raised, "raised\n\nparse-counts-raise:", 1)
        counts_over_start(t, dir, raised, "raised\n\nsee parse-counts-raise: a reason", 1)
    }
    t |> run("a raised number with its reason in a commit is printed and passes") @(t : T?) {
        let out = counts_over_start(t, dir, raised, "raised\n\nparse-counts-raise: a depth per node", 0)
        t |> success(out |> contains(raised_line), out)
        t |> success(out |> contains("\nparse-counts-raise: a depth per node\n"), out)
    }
    t |> run("a removed key fails") @(t : T?) {
        let out = counts_over_start(t, dir, COUNTS_LR, "removed", 1)
        t |> success(out |> contains("REFERENCE doom rd: REMOVED, was entries 14.00, statements 50.00\n"), out)
        t |> success(out |> contains(COUNTS_REFUSAL), out)
    }
    t |> run("an added key fails, and passes with its reason") @(t : T?) {
        let added = "{COUNTS_BEFORE}, \"lua rd\" => (15.0lf, 60.0lf)"
        let added_line = "REFERENCE lua rd: ADDED, entries 15.0, statements 60.0, no number at the merge base to compare with\n"
        let out = counts_over_start(t, dir, added, "added", 1)
        t |> success(out |> contains(added_line), out)
        t |> success(out |> contains(COUNTS_REFUSAL), out)
        let reasoned = counts_over_start(t, dir, added, "added\n\nparse-counts-raise: a new corpus", 0)
        t |> success(reasoned |> contains(added_line), reasoned)
    }
    rmdir_rec(dir)
}

[test(description = "the parse-counts gate holds RISE as it holds a REFERENCE number, compares with the merge base and not the base's tip, and takes every key as added when the merge base has no counter", timeout = 600)]
def test_parse_counts_limit_and_base(t : T?) {
    let dir = counts_repo(t)
    t |> run("a raised RISE fails, and passes with its reason; a lowered one passes; one the gate cannot read fails") @(t : T?) {
        let out = counts_over_start(t, dir, COUNTS_BEFORE, "RISE raised", 1, "1.02lf")
        t |> success(out |> contains("RISE: 1.01 -> 1.02 (+0.99 %) RAISED\n"), out)
        t |> success(out |> contains(COUNTS_REFUSAL), out)
        counts_over_start(t, dir, COUNTS_BEFORE, "RISE raised\n\nparse-counts-raise: a noisy counter", 0, "1.02lf")
        let lowered = counts_over_start(t, dir, COUNTS_BEFORE, "RISE lowered", 0, "1.005lf")
        t |> success(lowered |> contains("RISE: 1.01 -> 1.005 (-0.50 %)\n"), lowered)
        let unread = counts_over_start(t, dir, COUNTS_BEFORE, "RISE computed", 1, "1.01lf * 2.0lf")
        t |> success(unread |> contains("RISE: REMOVED, was 1.01\n"), unread)
    }
    t |> run("a number the base lowered after the branch left it is no raise of the branch") @(t : T?) {
        counts_git(t, dir, "git reset -q --hard start && git checkout -q -b moved")
        commit_counts(t, dir, "\"doom rd\" => (14.00lf, 45.00lf), {COUNTS_LR}", "lowered on the base")
        counts_git(t, dir, "git update-ref refs/remotes/origin/main moved && git checkout -q -b behind start")
        var out : string
        let rc = parse_counts_gate(dir, "echo", "true", out, "origin/main")
        t |> equal(rc, 0, out)
        t |> success(!(out |> contains("REFERENCE ")), out)
        t |> success(out |> contains("[PASS] parse-counts\n"), out)
    }
    t |> run("with no counter at the merge base every key is added") @(t : T?) {
        counts_git(t, dir, "git checkout -q -b bare start && git rm -q frontend/tests/_parse_counts.das && git -c user.name=stand-in -c user.email=stand-in@example.invalid -c commit.gpgsign=false commit -q -m bare && git update-ref refs/remotes/origin/main bare")
        commit_counts(t, dir, COUNTS_BEFORE, "the first table")
        var out : string
        let rc = parse_counts_gate(dir, "echo", "true", out, "origin/main")
        t |> equal(rc, 1, out)
        for (key in ["RISE", "REFERENCE doom rd", "REFERENCE doom lr"]) {
            t |> success(out |> contains("{key}: ADDED, "), out)
        }
        t |> success(out |> contains(COUNTS_REFUSAL), out)
    }
    rmdir_rec(dir)
}
