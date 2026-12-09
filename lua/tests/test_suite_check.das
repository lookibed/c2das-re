options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require _stand_in

//! `--suite-check`: the release's test suite file by file, its verdicts, caps and environment.

// a stand-in interpreter for the test suite: its last argument names a script whose first word
// says what to do - `spin` returns at once natively and counts forever converted (the process name
// tells them apart, as `self` reads it), so only the suite's timeout ends the converted run, `grow` allocates until a cap kills it or, under an address-space limit, until `malloc`
// fails, which it reports as `lua.c` does and exits 4, `oracle` prints a traceback to stderr and
// exits 5, `runs` prints an `x` per run so far, `stream`
// prints one line to stderr on an odd run and to stdout on an even one, `port` prints the `-e`
// string before the script and fails unless it is `_port=false`, `seek` seeks its stdin and exits 7
// when that succeeds, `self` writes the name its process runs under (`/proc/self/cmdline`'s first
// word, `lua` natively, `daslang` converted) to `self.txt`, `launch` runs `lua self.lua` through
// `system` and prints `same` when that name is its own, `shape`
// prints a time in `%g`'s other notation and sign on a later run, with all.lua's time warning, a
// word starting `dot` prints progress dots and a line after them to stderr, the first run (the
// native one) differing from the later: `dotwarn` with the time warning among its dots, the dots
// going on on the next line, `dotrun` with more dots, `dotmid` with the warning and one dot more
// after it, `dotdiff` as `dotmid` with another line after, `dottext` with more dots inside text, any
// other word prints itself with digits that differ from run to run
let LUA_SUITE_C = "#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>\n#include <time.h>\n#include \"lua.h\"\nstatic void own_name(char *name, size_t size) \{\n    char line[4096];\n    FILE *f = fopen(\"/proc/self/cmdline\", \"rb\");\n    size_t n = f ? fread(line, 1, sizeof line - 1, f) : 0;\n    if (f) fclose(f);\n    line[n] = 0;\n    char *slash = strrchr(line, '/');\n    snprintf(name, size, \"%s\", slash ? slash + 1 : line);\n\}\nint main(int argc, char **argv) \{\n    char word[64];\n    FILE *f = fopen(argv[argc - 1], \"r\");\n    if (f == 0 || fgets(word, sizeof word, f) == 0) return 3;\n    fclose(f);\n    for (char *c = word; *c; c++) if (*c == '\\n') *c = 0;\n    if (strcmp(word, \"oracle\") == 0) \{\n        fprintf(stderr, \"\\nbroken\\ntraceback\\n\");\n        return 5;\n    \}\n    if (strcmp(word, \"spin\") == 0) \{\n        char name[256];\n        own_name(name, sizeof name);\n        volatile long n = 0;\n        if (strcmp(name, \"lua\") != 0) for (;;) n++;\n    \}\n    if (strcmp(word, \"grow\") == 0) \{\n        for (;;) \{\n            char *p = malloc(1 << 24);\n            if (p == 0) \{ fputs(\"not enough memory\\n\", stderr); return 4; \}\n            memset(p, 1, 1 << 24);\n        \}\n    \}\n    if (strcmp(word, \"runs\") == 0) \{\n        FILE *g = fopen(\"runs.bin\", \"ab\");\n        fwrite(\"x\", 1, 1, g);\n        long size = ftell(g);\n        fclose(g);\n        for (long i = 0; i < size; i++) printf(\"x\");\n        printf(\"\\n\");\n        return 0;\n    \}\n    if (strcmp(word, \"stream\") == 0) \{\n        FILE *g = fopen(\"stream.bin\", \"ab\");\n        fwrite(\"x\", 1, 1, g);\n        long size = ftell(g);\n        fclose(g);\n        fprintf(size % 2 ? stderr : stdout, \"streamed\\n\");\n        return 0;\n    \}\n    if (strcmp(word, \"port\") == 0) \{\n        if (strcmp(argv[argc - 2], \"_port=false\") != 0) return 6;\n        printf(\"%s\\n\", argv[argc - 2]);\n        return 0;\n    \}\n    if (strcmp(word, \"self\") == 0) \{\n        char name[256];\n        own_name(name, sizeof name);\n        FILE *g = fopen(\"self.txt\", \"w\");\n        fprintf(g, \"%s\", name);\n        fclose(g);\n        return 0;\n    \}\n    if (strcmp(word, \"launch\") == 0) \{\n        char name[256], nested[256] = \"\";\n        own_name(name, sizeof name);\n        if (system(\"lua self.lua\") != 0) return 8;\n        FILE *g = fopen(\"self.txt\", \"r\");\n        if (g == 0 || fgets(nested, sizeof nested, g) == 0) return 9;\n        fclose(g);\n        printf(strcmp(name, nested) == 0 ? \"same\\n\" : \"other %s %s\\n\", name, nested);\n        return 0;\n    \}\n    if (strcmp(word, \"seek\") == 0) \{\n        if (fseek(stdin, 1000L, SEEK_SET) == 0) return 7;\n        printf(\"unseekable\\n\");\n        return 0;\n    \}\n    if (strncmp(word, \"dot\", 3) == 0) \{\n        char bin[80];\n        snprintf(bin, sizeof bin, \"%s.bin\", word);\n        FILE *g = fopen(bin, \"ab\");\n        fwrite(\"x\", 1, 1, g);\n        int first = ftell(g) == 1;\n        fclose(g);\n        if (strcmp(word, \"dotwarn\") == 0) fputs(first ? \"...Lua warning: #time difference from previous test: -94.3%\\n...\\nfinal\\n\" : \"......\\nfinal\\n\", stderr);\n        if (strcmp(word, \"dotrun\") == 0) fputs(first ? \"....\\nfinal\\n\" : \"..\\nfinal\\n\", stderr);\n        if (strcmp(word, \"dotmid\") == 0) fputs(first ? \"......Lua warning: #time difference from previous test: -94.3%\\n.\\nfinal\\n\" : \"......\\nfinal\\n\", stderr);\n        if (strcmp(word, \"dotdiff\") == 0) fputs(first ? \"......Lua warning: #time difference from previous test: -94.3%\\n.\\n.a\\n\" : \".......\\n.b\\n\", stderr);\n        if (strcmp(word, \"dottext\") == 0) fputs(first ? \"see ...x\\n\" : \"see ..x\\n\", stderr);\n        return 0;\n    \}\n    if (strcmp(word, \"shape\") == 0) \{\n        FILE *g = fopen(\"shape.bin\", \"ab\");\n        fwrite(\"x\", 1, 1, g);\n        long size = ftell(g);\n        fclose(g);\n        if (size > 1) printf(\"Lua warning: #time difference from previous test: +5.0%%\\n\");\n        printf(size > 1 ? \"time: 0.000643 (-0.000643)\\n\" : \"time: 2.7e-05 (+2.7e-05)\\n\");\n        return 0;\n    \}\n    printf(\"%s %d %ld\\n\", word, lua_answer(), (long)clock() + (long)time(0));\n    return 0;\n\}\n"

// a stand-in root whose interpreter is `LUA_SUITE_C` and whose test folder holds `scripts`, each
// a file name of the suite and the word its script holds
def private suite_root(name : string; scripts : array<tuple<string; string>>) : string {
    let root = stand_in_root(name, LOBJECT)
    fwrite(path_join(root, "lua/fetch/lua-5.4.8/src/lua.c"), LUA_SUITE_C)
    let tests = path_join(root, "lua/fetch/lua-5.4.8-tests")
    mkdir_rec(tests)
    for (script in scripts) {
        fwrite(path_join(tests, script._0), "{script._1}\n")
    }
    return root
}

[test]
def test_suite_check(t : T?) {
    t |> run("--suite-check runs each file of the suite with both builds, capped and timed, and writes a verdict per file: pass, fail with the first difference, timeout, memory, oracle, missing") @(t : T?) {
        let root = suite_root("c2das_lua_suite", [("pm.lua", "hello"), ("db.lua", "shape"), ("math.lua", "runs"), ("sort.lua", "spin"), ("gc.lua", "grow"), ("tpack.lua", "oracle")])
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--filter", "lua", "--layout", "single", "--suite-timeout", "5", "--suite-memory", "1G"]), out), 1, out)
        let suite = fread(path_join(root, "lua/work/single/suite.txt"))
        let lines <- split(suite, "\n")
        t |> equal(length(lines), 31, suite)
        t |> equal(lines[0], "main.lua missing 0.0", suite)
        // the digits of `hello`'s line differ from run to run, which the comparison ignores
        t |> success(find_index_if(lines, $(line) => line |> starts_with("pm.lua pass ")) >= 0, suite)
        // a number in another notation and sign, and the time warning of the later run, compare equal
        t |> success(find_index_if(lines, $(line) => line |> starts_with("db.lua pass ")) >= 0, suite)
        t |> success(suite |> contains("math.lua fail ") && suite |> contains(" line 1: native `x`, interp `xx`\n"), suite)
        // the native build counts in time, the converted one past it
        t |> success(suite |> contains("sort.lua timeout ") && suite |> contains(" timeout interp past 5 s\n"), suite)
        // the native build is killed at the cap, and the converted one is not run; the cap is 1G, not
        // less, because under the prlimit tier it bounds the address space, and daslang with the
        // modules loaded aborts under 256M
        t |> success(suite |> contains("gc.lua memory ") && suite |> contains(" memory native over 1G\n"), suite)
        // the native build fails on its own: no pass by agreement, the converted one is not run, and
        // the verdict quotes the first line of the native stderr
        t |> success(suite |> contains("tpack.lua oracle ") && suite |> contains(" native exited 5: broken\n"), suite)
        t |> success(out |> contains("lua: suite under interp (single): 2 pass, 1 fail, 1 timeout, 1 memory, 1 oracle, 24 missing of 30 files in "), out)
        rmdir_rec(root)
    }
    t |> run("--suite-check compares stdout and stderr apart: the same line on the other stream fails, naming the stream") @(t : T?) {
        let root = suite_root("c2das_lua_suite_stream", [("pm.lua", "stream")])
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "pm.lua", "--filter", "lua", "--layout", "single"]), out), 1, out)
        let suite = fread(path_join(root, "lua/work/single/suite.txt"))
        t |> success(suite |> starts_with("pm.lua fail ") && suite |> contains(" stdout line 1: native ``, interp `streamed`\n"), suite)
        rmdir_rec(root)
    }
    t |> run("--suite-check strips all.lua's time warning with its newline, the progress dots around it joined, and reads a line of dots alone as one dot") @(t : T?) {
        let root = suite_root("c2das_lua_suite_dots", [("pm.lua", "dotwarn"), ("db.lua", "dotrun"), ("math.lua", "dotmid"), ("sort.lua", "dotdiff"), ("gc.lua", "dottext")])
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--filter", "lua", "--layout", "single"]), out), 1, out)
        let lines <- split(fread(path_join(root, "lua/work/single/suite.txt")), "\n")
        // the warning interrupts the native dots, which go on on the next line
        t |> success(find_index_if(lines, $(line) => line |> starts_with("pm.lua pass ")) >= 0, out)
        // four dots natively, two converted
        t |> success(find_index_if(lines, $(line) => line |> starts_with("db.lua pass ")) >= 0, out)
        // the warning's newline goes with it, else the dot after it is a line of its own
        t |> success(find_index_if(lines, $(line) => line |> starts_with("math.lua pass ")) >= 0, out)
        // the line after the dots still differs, and the dots line before it aligns
        t |> success(find_index_if(lines, $(line) => line |> starts_with("sort.lua fail ") && line |> ends_with(" stderr line 2: native `.a`, interp `.b`")) >= 0, out)
        // a line of dots alone compares as one dot, dots inside text as they are
        t |> success(find_index_if(lines, $(line) => line |> starts_with("gc.lua fail ") && line |> ends_with(" stderr line 1: native `see ...x`, interp `see ..x`")) >= 0, out)
        rmdir_rec(root)
    }
    t |> run("--suite-port sets the global `_port` each test file gets, true by default") @(t : T?) {
        let root = suite_root("c2das_lua_suite_port", [("pm.lua", "port")])
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "pm.lua", "--suite-port", "false", "--filter", "lua", "--layout", "single"]), out), 0, out)
        t |> success(fread(path_join(root, "lua/work/single/suite.txt")) |> starts_with("pm.lua pass "), out)
        // under the default the stand-in sees `_port=true` and fails natively
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "pm.lua", "--filter", "lua", "--layout", "single"]), out), 1, out)
        let suite = fread(path_join(root, "lua/work/single/suite.txt"))
        t |> success(suite |> starts_with("pm.lua oracle ") && suite |> contains(" native exited 6\n"), suite)
        rmdir_rec(root)
    }
    t |> run("--suite-filter runs one file under the interpreter, the JIT and aot, passing; a file outside the suite and a cap no tier applies are refused") @(t : T?) {
        let root = suite_root("c2das_lua_suite_one", [("pm.lua", "hello")])
        for (tier in ["interp", "jit", "aot"]) {
            var out : string
            t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "pm.lua", "--tier", tier, "--filter", "lua", "--layout", "source"]), out), 0, out)
            t |> success(out |> contains("lua: suite under {tier} (source): 1 pass, 0 fail, 0 timeout, 0 memory, 0 oracle, 0 missing of 1 files in "), out)
            t |> success(fread(path_join(root, "lua/work/source/suite.txt")) |> starts_with("pm.lua pass "))
        }
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "heavy.lua"]), out), 1, out)
        t |> success(out |> contains("--suite-filter names a file of the suite, not `heavy.lua`"), out)
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-port", "maybe"]), out), 1, out)
        t |> success(out |> contains("--suite-port is true or false, not `maybe`"), out)
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-memory", "lots"]), out), 1, out)
        t |> success(out |> contains("MemoryMax=lots") && out |> contains("which fails") && out |> contains("not `lots`"), out)
        rmdir_rec(root)
    }
}

// `root/shim`, holding a stand-in for each of `commands` that refuses whatever it is asked: the
// folder, to lead the lane's `PATH`
def private refusing_shims(root : string; commands : array<string>) : string {
    let dir = path_join(root, "shim")
    mkdir_rec(dir)
    var out : string
    for (command in commands) {
        let path = path_join(dir, command)
        fwrite(path, "#!/bin/sh\necho \"$0: refused\" >&2\nexit 1\n")
        run_and_capture(["chmod", "+x", path], out, 30.0)
    }
    return dir
}

// `root/shim_user`, holding a `systemd-run` that refuses a system scope and runs a user scope's
// command uncapped, as a manager would for a user with one of its own: the folder
def private user_scope_shim(root : string) : string {
    let dir = path_join(root, "shim_user")
    mkdir_rec(dir)
    let path = path_join(dir, "systemd-run")
    fwrite(path, "#!/bin/sh\n[ \"$1\" = --user ] || \{ echo \"$0: refused\" >&2; exit 1; \}\nwhile [ \"$1\" != --quiet ]; do shift; done\nshift\nexec \"$@\"\n")
    var out : string
    run_and_capture(["chmod", "+x", path], out, 30.0)
    return dir
}

// `argv` run with `dir` leading its `PATH`
def private with_path(dir : string; argv : array<string>) : array<string> {
    var shell <- ["sh", "-c", "PATH=\"$0:$PATH\"; export PATH; exec \"$@\"", dir]
    shell |> push_from(argv)
    return <- shell
}

[test]
def test_suite_check_cache(t : T?) {
    t |> run("--suite-check leaves no daslang cache in the suite's folder, where the converted runs start") @(t : T?) {
        let root = suite_root("c2das_lua_suite_cache", [("pm.lua", "hello")])
        let cache = path_join(root, "lua/fetch/lua-5.4.8-tests/.cache")
        mkdir_rec(path_join(cache, "daslang/module_cache"))
        fwrite(path_join(cache, "daslang/module_cache/m-0.dascache"), "planted\n")
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "pm.lua", "--filter", "lua", "--layout", "single"]), out), 0, out)
        t |> equal(stat(cache).is_dir, false, out)
        rmdir_rec(root)
    }
}

[test]
def test_suite_cap(t : T?) {
    t |> run("--suite-check caps each run with a system scope, else a user scope, else prlimit's address-space limit, as on a runner without root, under which a run out of memory says so and gets the memory verdict; a cap none of them applies, or past int64, refuses the lane") @(t : T?) {
        let root = suite_root("c2das_lua_suite_cap", [("pm.lua", "hello"), ("gc.lua", "grow")])
        var out : string
        // the manager refuses a system scope and gives a user scope
        t |> equal(run_in(root, with_path(user_scope_shim(root), daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "pm.lua", "--filter", "lua", "--layout", "single"])), out), 0, out)
        t |> success(out |> contains("caps each run with `systemd-run --user --scope --collect -p MemoryMax=4G"), out)
        // the manager refuses every scope (as it does a user without root): the address-space limit
        t |> equal(run_in(root, with_path(refusing_shims(root, ["systemd-run"]), daslang_argv("lua/run.das", ["--suite-check", "--filter", "lua", "--layout", "single", "--suite-memory", "1G"])), out), 1, out)
        t |> success(out |> contains("caps each run with `prlimit --as=1073741824 --`"), out)
        let suite = fread(path_join(root, "lua/work/single/suite.txt"))
        t |> success(suite |> contains("pm.lua pass ") && suite |> contains("gc.lua memory ") && suite |> contains(" memory native over 1G\n"), suite)
        // prlimit refusing too: no cap, so no run, every attempt named
        t |> equal(run_in(root, with_path(refusing_shims(root, ["systemd-run", "prlimit"]), daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "pm.lua", "--filter", "lua", "--layout", "source", "--suite-memory", "4096M"])), out), 1, out)
        t |> success(out |> contains("`systemd-run --user --scope --collect -p MemoryMax=4096M -p MemorySwapMax=0 --quiet true`, which fails: ") && out |> contains("`prlimit --as=4294967296 -- true`, which fails: ") && out |> contains("/shim/prlimit: refused"), out)
        t |> success(!fexist(path_join(root, "lua/work/source/suite.txt")), out)
        // a count past int64 is no byte count
        t |> equal(run_in(root, with_path(refusing_shims(root, ["systemd-run"]), daslang_argv("lua/run.das", ["--suite-check", "--suite-memory", "10000000T"])), out), 1, out)
        t |> success(out |> contains("not `10000000T`"), out)
        rmdir_rec(root)
    }
}

[test]
def test_suite_environment(t : T?) {
    t |> run("--suite-check gives each run a stdin that does not seek, as files.lua's invalid-seek check expects of a pipe") @(t : T?) {
        let root = suite_root("c2das_lua_suite_seek", [("files.lua", "seek")])
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "files.lua", "--filter", "lua", "--layout", "single"]), out), 0, out)
        let suite = fread(path_join(root, "lua/work/single/suite.txt"))
        t |> success(suite |> starts_with("files.lua pass "), suite)
        rmdir_rec(root)
    }
    t |> run("--suite-check puts a `lua` on each side's PATH: the native oracle for the native run, the converted interpreter under the tier for the converted one") @(t : T?) {
        let root = suite_root("c2das_lua_suite_launch", [("main.lua", "launch"), ("self.lua", "self")])
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "main.lua", "--filter", "lua", "--layout", "single"]), out), 0, out)
        let suite = fread(path_join(root, "lua/work/single/suite.txt"))
        t |> success(suite |> starts_with("main.lua pass "), suite)
        t |> success(fread(path_join(root, "lua/work/single/bin/lua")) |> contains("/lua/work/single/lua/lua.das' '--' \"$@\""), out)
        // a file where the launcher's folder goes: refused before any run
        mkdir_rec(path_join(root, "lua/work/source-cut"))
        fwrite(path_join(root, "lua/work/source-cut/bin"), "")
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "main.lua", "--filter", "lua", "--layout", "source-cut"]), out), 1, out)
        t |> success(out |> contains("cannot write the suite's `lua` launchers") && !fexist(path_join(root, "lua/work/source-cut/suite.txt")), out)
        // a file where the native link's folder goes: refused as well
        rmdir_rec(path_join(root, "lua/work/native_bin"))
        fwrite(path_join(root, "lua/work/native_bin"), "")
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--suite-check", "--suite-filter", "main.lua", "--filter", "lua", "--layout", "single"]), out), 1, out)
        t |> success(out |> contains("cannot write the suite's `lua` launchers"), out)
        rmdir_rec(root)
    }
}
