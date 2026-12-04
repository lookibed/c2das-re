options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost

//! `scripts/shortcut_check.sh` and the preflight `shortcut` gate over stand-in git repositories, a
//! base commit tagged `base` and a head commit: which added lines the check counts, which citation
//! lets one pass, and the gate's verdict. The check is a shell script over git's output, so git and
//! the script run as child processes.

// the stand-in arms are spelled through `dot_ok` and `paren` so that this file's own lines are test
// data to the check, never refusal arms of this repository
let dot_ok = ".ok"
let paren = "("
let refusal = "    t |> success(!res{dot_ok}, \"refused\")"

// `script` run by `sh -c` with its stdout and stderr in `out`
def private shell(script : string; var out : string&) : int => run_and_capture(["sh", "-c", "{script} 2>&1"], out, 120.0)

// `path` under `dir` holding `text`, its folder made first
def private put(dir, path, text : string) {
    let file = path_join(dir, path)
    mkdir_rec(dir_name(file))
    fwrite(file, text)
}

// all of `dir` committed with the message `message`
def private commit(t : T?; dir, message : string) {
    var out : string
    let rc = shell("cd '{dir}' && git add -A && git -c user.name=stand-in -c user.email=stand-in@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m {message}", out)
    t |> equal(rc, 0, out)
}

// a fresh repository `name` under the test's temp folder whose `base` tag holds `path` with `before`,
// its HEAD the commit after it holding `after`
def private stand_in(t : T?; name, path, before, after : string) : string {
    let dir = path_join(test_temp_dir(), name)
    mkdir_rec(dir)
    var out : string
    let rc = shell("cd '{dir}' && git init -q && git config core.autocrlf false", out)
    t |> equal(rc, 0, out)
    put(dir, path, before)
    commit(t, dir, "base")
    let tagged = shell("cd '{dir}' && git tag base", out)
    t |> equal(tagged, 0, out)
    put(dir, path, after)
    commit(t, dir, "head")
    return dir
}

// the check over `base...HEAD` of a stand-in `name`: its exit code, its output in `out`
def private check(t : T?; name, path, before, after : string; var out : string&) : int {
    let dir = stand_in(t, name, path, before, after)
    return run_and_capture(["bash", "scripts/shortcut_check.sh", "--repo", dir, "base", "HEAD"], out, 120.0)
}

[test(description = "an added refusal arm of a test under any `tests` folder counts until a citation sits on it or within the 3 diff lines above; a removed, an unchanged or a `def` line, or one outside those tests, never counts", timeout = 1200)]
def test_refusal_arms(t : T?) {
    let path = "converter/tests/test_stand_in.das"
    t |> run("an uncited arm is printed with its file and line, the count last, exit 1") @(t : T?) {
        var out : string
        t |> equal(check(t, "uncited", path, "a\nb\nc\n", "a\nb\n{refusal}\nc\n", out), 1, out)
        t |> success(out |> contains("{path}:3: new refusal arm without `spec: <file>:<line>` / `queue row N` / `clang refuses`\n    t |> success(!res.ok, \"refused\")\n"), out)
        t |> success(out |> ends_with("shortcut-check base...HEAD: 1 uncited line(s)\n"), out)
    }
    t |> run("each refusal form counts, in each tests folder") @(t : T?) {
        var n = 0
        for (form in ["    rejects{paren}\"a.c\", \"msg\")", "    t |> equal(res{dot_ok} , false)", "    t |> success( ! res{dot_ok})", "    refuse{paren}src)", "    refuses {paren}src)"]) {
            for (folder in ["converter", "frontend", "compare", "doom"]) {
                var out : string
                n++
                t |> equal(check(t, "form{n}", "{folder}/tests/test_x.das", "a\n", "a\n{form}\n", out), 1, "{folder}: {form}: {out}")
            }
        }
    }
    t |> run("a citation on the line, or within the 3 lines above, added or unchanged, lets the arm pass") @(t : T?) {
        let cited = [
            "a\n{refusal} // spec: docs/very-detailed-plan.md:120\n",
            "a\n// Spec:  docs/lowering-examples.md:7\n{refusal}\n",
            "a\n// queue row 97\nx\n{refusal}\n",
            "a\n// clang refuses this input\nx\ny\n{refusal}\n",
            "a\n// CLANG REFUSES\nx\ny\n{refusal}\n"
        ]
        var n = 0
        for (after in cited) {
            var out : string
            n++
            t |> equal(check(t, "cited{n}", path, "a\n", after, out), 0, "{after}: {out}")
            t |> success(out |> ends_with(": 0 uncited line(s)\n"), out)
        }
        var out : string
        t |> equal(check(t, "cited_context", path, "// queue row 5\na\n", "// queue row 5\na\n{refusal}\n", out), 0, out)
    }
    t |> run("a citation four lines above does not count, nor a citation without its line number or row number") @(t : T?) {
        var n = 0
        for (after in ["// clang refuses\nx\ny\nz\n{refusal}\n", "// spec: docs/x.md\n{refusal}\n", "// queue row\n{refusal}\n"]) {
            var out : string
            n++
            t |> equal(check(t, "far{n}", path, "a\n", "a\n{after}", out), 1, "{after}: {out}")
        }
    }
    t |> run("a removed arm, an unchanged arm, an added `def` line and an arm outside the tests folders are not counted") @(t : T?) {
        var out : string
        t |> equal(check(t, "removed", path, "a\n{refusal}\nb\n", "a\nb\n", out), 0, out)
        t |> equal(check(t, "unchanged", path, "a\n{refusal}\nb\n", "a\n{refusal}\nb\nc\n", out), 0, out)
        t |> equal(check(t, "def", path, "a\n", "a\ndef rejects{paren}src : string) : bool\n", out), 0, out)
        t |> equal(check(t, "outside", "converter/emit_stand_in.das", "a\n", "a\n{refusal}\n", out), 0, out)
        t |> equal(check(t, "not_das", "converter/tests/notes.txt", "a\n", "a\n{refusal}\n", out), 0, out)
    }
    t |> run("removed lines take no place in the 3-line window nor in the head's line numbers") @(t : T?) {
        var out : string
        t |> equal(check(t, "removed_window", path, "a\n// queue row 4\nold1\nold2\nold3\n", "a\n// queue row 4\n{refusal}\n", out), 0, out)
        t |> equal(check(t, "removed_lineno", path, "a\nold1\nold2\nb\n", "a\n{refusal}\nb\n", out), 1, out)
        t |> success(out |> contains("{path}:2: new refusal arm"), out)
    }
    t |> run("a file whose `+++` header git ends with a tab (a path with a space) or quotes (a path past ASCII) is read: its uncited arm counts under its own path, a cited one passes") @(t : T?) {
        for (named in ["converter/tests/test stand in.das", "converter/tests/test_\u00e9t\u00e9.das"]) {
            var out : string
            t |> equal(check(t, "named_{length(named)}", named, "a\n", "a\n{refusal}\n", out), 1, out)
            t |> success(out |> contains("{named}:2: new refusal arm"), out)
            t |> equal(check(t, "named_cited_{length(named)}", named, "a\n", "a\n// queue row 5\n{refusal}\n", out), 0, out)
        }
    }
}

[test(description = "an arm of any `tests` folder counts; the `\\ No newline at end of file` marker is no line; an unreadable diff exits 1 with no count; a quoted path's named escapes are read", timeout = 1200)]
def test_refusal_arm_reading(t : T?) {
    let path = "converter/tests/test_stand_in.das"
    t |> run("an arm of a `tests` folder at the root or under any folder counts uncited and passes cited") @(t : T?) {
        for (named in ["tests/x.das", "doom/tests/x.das"]) {
            var out : string
            t |> equal(check(t, "any_{length(named)}", named, "a\n", "a\n{refusal}\n", out), 1, out)
            t |> success(out |> contains("{named}:2: new refusal arm"), out)
            t |> equal(check(t, "any_cited_{length(named)}", named, "a\n", "a\n// clang refuses\n{refusal}\n", out), 0, out)
        }
    }
    t |> run("git's `\\ No newline at end of file` marker takes no place in the 3-line window nor in the head's line numbers") @(t : T?) {
        var out : string
        t |> equal(check(t, "no_newline", path, "// queue row 5\nx\nb", "// queue row 5\nx\nb\n{refusal}\n", out), 0, out)
        t |> success(out |> ends_with(": 0 uncited line(s)\n"), out)
        t |> equal(check(t, "no_newline_lineno", path, "a\nb", "a\nb\n{refusal}\n", out), 1, out)
        t |> success(out |> contains("{path}:3: new refusal arm"), out)
    }
    t |> run("an unreadable diff (an unknown ref) exits 1 and never prints a count") @(t : T?) {
        let dir = stand_in(t, "no_ref", path, "a\n", "a\nb\n")
        var out : string
        t |> equal(run_and_capture(["bash", "scripts/shortcut_check.sh", "--repo", dir, "nosuchref", "HEAD"], out, 120.0), 1, out)
        t |> success(!(out |> contains("uncited line(s)")), out)
    }
    t |> run("a quoted `+++` path's named escapes (`\\t`) are read as their byte") @(t : T?) {
        let named = "converter/tests/test\ttab.das"
        var out : string
        t |> equal(check(t, "named_tab", named, "a\n", "a\n{refusal}\n", out), 1, out)
        t |> success(out |> contains("{named}:2: new refusal arm"), out)
    }
}

[test(description = "an added line of a known-difference, implementation-defined, reference-failure or skip list counts unless blank, a `#` line or cited; an UNKNOWN of a .md or .txt counts unless a `probe:` sits within the 3 lines above", timeout = 1200)]
def test_lists_and_unknowns(t : T?) {
    t |> run("an added list line is printed and counted in each list") @(t : T?) {
        var n = 0
        for (list in ["compare/pp/known_differences.txt", "compare/pp/implementation_defined.txt", "compare/pp/reference_failures.txt", "suites/gcc_torture/skip.txt"]) {
            var out : string
            n++
            t |> equal(check(t, "list{n}", list, "# head\n", "# head\nunit.c differs\n", out), 1, "{list}: {out}")
            t |> success(out |> contains("{list}:2: new list line without `spec:` / `queue row N` / `clang refuses`\n    unit.c differs\n"), out)
        }
    }
    t |> run("a blank or `#` list line, a cited one and a line of another file are not counted") @(t : T?) {
        let list = "suites/c_testsuite/skip.txt"
        var out : string
        t |> equal(check(t, "list_blank", list, "# head\n", "# head\n\n   \n# a comment\n", out), 0, out)
        t |> equal(check(t, "list_cited", list, "# head\n", "# head\n# queue row 12\nunit.c differs\n", out), 0, out)
        t |> equal(check(t, "list_other", "compare/pp/notes.txt", "# head\n", "# head\nunit.c differs\n", out), 0, out)
    }
    t |> run("an added UNKNOWN of a .md or .txt is printed and counted") @(t : T?) {
        var out : string
        t |> equal(check(t, "unknown_md", "notes/status.md", "a\n", "a\nresult: UNKNOWN\n", out), 1, out)
        t |> success(out |> contains("notes/status.md:2: UNKNOWN without `probe: ...`\n    result: UNKNOWN\n"), out)
        t |> equal(check(t, "unknown_txt", "status.txt", "a\n", "a\nUNKNOWN, see below\n", out), 1, out)
    }
    t |> run("an UNKNOWN with a probe within 3 lines above, inside a longer word, before `(` or `.`, or outside a .md or .txt is not counted") @(t : T?) {
        var n = 0
        for (after in ["probe: probes/test_x.das\nx\ny\nresult: UNKNOWN\n", "UNKNOWN_KIND\n", "x.UNKNOWN\n", "UNKNOWN(1)\n", "UNKNOWN.value\n"]) {
            var out : string
            n++
            t |> equal(check(t, "unknown_pass{n}", "status.md", "a\n", "a\n{after}", out), 0, "{after}: {out}")
        }
        var out : string
        t |> equal(check(t, "unknown_das", "converter/emit_stand_in.das", "a\n", "a\nresult: UNKNOWN\n", out), 0, out)
        t |> equal(check(t, "unknown_far", "status.md", "a\n", "a\nprobe: probes/test_x.das\nx\ny\nz\nresult: UNKNOWN\n", out), 1, out)
    }
}

// `scripts/preflight.sh` with `args`, the shortcut gate reading the repository `dir` against its
// `origin/main`: the exit code, the output in `out`
def private preflight(dir, args : string; var out : string&) : int {
    let cmd = "PREFLIGHT_BASE=origin/main PREFLIGHT_SHORTCUT_REPO=\"$1\" exec bash scripts/preflight.sh {args} 2>&1"
    return run_and_capture(["bash", "-c", cmd, "preflight", dir], out, 300.0)
}

[test(description = "the preflight shortcut gate is in the fast table, red on an uncited added line with the line printed, green on a cited one and on a branch with no diff", timeout = 1200)]
def test_shortcut_gate(t : T?) {
    t |> run("--list-gates names the gate in the fast tier") @(t : T?) {
        var out : string
        t |> equal(preflight(".", "--list-gates", out), 0, out)
        t |> success(out |> contains("\nshortcut     fast   scripts/shortcut_check.sh "), out)
    }
    t |> run("an uncited added arm turns the gate red, the arm printed") @(t : T?) {
        let dir = stand_in(t, "gate_red", "frontend/tests/test_x.das", "a\n", "a\n{refusal}\n")
        var out : string
        let ref_rc = shell("cd '{dir}' && git update-ref refs/remotes/origin/main base", out)
        t |> equal(ref_rc, 0, out)
        t |> equal(preflight(dir, "--only shortcut", out), 1, out)
        t |> success(out |> contains("frontend/tests/test_x.das:2: new refusal arm"), out)
        t |> success(out |> contains("shortcut-check origin/main...HEAD: 1 uncited line(s)"), out)
        t |> success(out |> contains("[FAIL] shortcut - "), out)
    }
    t |> run("a cited arm passes the gate") @(t : T?) {
        let dir = stand_in(t, "gate_green", "frontend/tests/test_x.das", "a\n", "a\n// queue row 3\n{refusal}\n")
        var out : string
        let ref_rc = shell("cd '{dir}' && git update-ref refs/remotes/origin/main base", out)
        t |> equal(ref_rc, 0, out)
        t |> equal(preflight(dir, "--only shortcut", out), 0, out)
        t |> success(out |> contains("shortcut-check origin/main...HEAD: 0 uncited line(s)\n[PASS] shortcut\n"), out)
    }
    t |> run("a branch with no diff against its base passes the gate") @(t : T?) {
        let dir = stand_in(t, "gate_main", "frontend/tests/test_x.das", "a\n", "a\n{refusal}\n")
        var out : string
        let ref_rc = shell("cd '{dir}' && git update-ref refs/remotes/origin/main HEAD", out)
        t |> equal(ref_rc, 0, out)
        t |> equal(preflight(dir, "--only shortcut", out), 0, out)
        t |> success(out |> contains("[PASS] shortcut"), out)
    }
}
