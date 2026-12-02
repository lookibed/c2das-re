options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../../converter/sidecar.das
require _stand_in

//! lua.c2das's pinned knob, and the refusals of `lua/run.das` and `lua/profile.das`.

[test]
def test_sidecar_pins_jit(t : T?) {
    t |> run("lua.c2das reads clean and sets jit_whole_program, the ports' jit lanes' one-unit build") @(t : T?) {
        var error : string
        let side <- read_sidecar("lua/lua.c2das", error)
        t |> equal(error, "")
        t |> equal(side.jit_whole_program, true)
    }
}

[test]
def test_run_refusals(t : T?) {
    t |> run("run.das refuses a tier other than interp, jit, exe or aot, a layout other than source, source-cut, single or all, and a tree with no fetched sources") @(t : T?) {
        var dir_error : string
        let empty_root = create_temp_directory("c2das_lua_empty", dir_error)
        t |> equal(dir_error, "")
        var out : string
        t |> equal(run_in(empty_root, daslang_argv("lua/run.das", ["--tier", "wasm"]), out), 1, out)
        t |> success(out |> contains("--tier is interp, jit, exe or aot, not `wasm`"), out)
        t |> equal(run_in(empty_root, daslang_argv("lua/run.das", ["--layout", "flat"]), out), 1, out)
        t |> success(out |> contains("--layout is source, source-cut, single or all, not `flat`"), out)
        t |> equal(run_in(empty_root, daslang_argv("lua/run.das", array<string>()), out), 1, out)
        t |> success(out |> contains("no lua/fetch/lua-5.4.8/src; run lua/fetch.sh first"), out)
        rmdir_rec(empty_root)
    }
}

// a stand-in `nm` under `root`: `--version` prints `version` as binutils does, any other run prints
// nothing and exits `listing_rc`
def private stand_in_nm(root, version : string; listing_rc : int) : string {
    let nm = path_join(get_full_file_name(root), "nm")
    fwrite(nm, "#!/bin/sh\nif [ \"$1\" = --version ]; then echo \"GNU nm (GNU Binutils for Debian) {version}\"; exit 0; fi\nexit {listing_rc}\n")
    var out : string
    run_and_capture(["chmod", "+x", nm], out, 30.0)
    return nm
}

[test]
def test_profile_refusals(t : T?) {
    t |> run("profile.das refuses an nm of a version VERSIONS.md does not list, a missing one, a failed listing and a binary listing no text symbol, and accepts an object holding data alone under every listed version") @(t : T?) {
        // the versions VERSIONS.md lists, as profile.das's `nm_pins` reads them: the comma-separated
        // words before the line's first parenthesis
        var nm_line = ""
        for (line in split(fread("VERSIONS.md"), "\n")) {
            if (line |> starts_with("nm: ")) {
                nm_line = split(slice(line, 4), " (")[0]
            }
        }
        let pins <- [for (word in split(nm_line, ",")); strip(word); where !empty(strip(word))]
        t |> success(!empty(pins), "VERSIONS.md names no nm version")
        let pin = pins[0]
        let listed = join(pins, ", ")
        let root = stand_in_root("c2das_lua_profile", LOBJECT)
        t |> success(!empty(root))
        fwrite(path_join(root, "VERSIONS.md"), "nm: {listed} (stand-in)\n")
        // the test suite and the benchmarks the profiled binary runs: the stand-in ignores its arguments
        mkdir_rec(path_join(root, "lua/fetch/lua-5.4.8-tests"))
        fwrite(path_join(root, "lua/fetch/lua-5.4.8-tests/all.lua"), "")
        mkdir_rec(path_join(root, "ports/lua/bench"))
        for (name in ["fib", "binary_trees", "nbody", "spectral_norm"]) {
            fwrite(path_join(root, "ports/lua/bench/{name}.lua"), "")
        }
        var out : string
        // no `nm:` line at all: refused before any nm runs
        fwrite(path_join(root, "VERSIONS.md"), "lua: 5.4.8 (stand-in)\n")
        t |> equal(run_in(root, daslang_argv("lua/profile.das", ["--nm", path_join(root, "missing_nm")]), out), 1, out)
        t |> success(out |> contains("VERSIONS.md has no `nm:` line"), out)
        fwrite(path_join(root, "VERSIONS.md"), "nm: {listed} (stand-in)\n")
        t |> equal(run_in(root, daslang_argv("lua/profile.das", ["--nm", path_join(root, "missing_nm")]), out), 1, out)
        t |> success(out |> contains("missing_nm --version` printed `` (exit ") && out |> contains("VERSIONS.md pins nm `{listed}`"), out)
        t |> equal(run_in(root, daslang_argv("lua/profile.das", ["--nm", stand_in_nm(root, "0.1", 1)]), out), 1, out)
        t |> success(out |> contains("printed `GNU nm (GNU Binutils for Debian) 0.1` (exit 0), VERSIONS.md pins nm `{listed}`"), out)
        // the last listed version passes the version check too: the run gets as far as the listings
        t |> equal(run_in(root, daslang_argv("lua/profile.das", ["--nm", stand_in_nm(root, pins[length(pins) - 1], 0)]), out), 1, out)
        t |> success(out |> contains("lua_profiled lists no text symbol") && !(out |> contains("VERSIONS.md pins nm")), out)
        // the pinned version, every listing failing: refused at the first object, no second one listed
        t |> equal(run_in(root, daslang_argv("lua/profile.das", ["--nm", stand_in_nm(root, pin, 1)]), out), 1, out)
        t |> success(out |> contains("nm -n ") && out |> contains("lapi.o exited 1") && !(out |> contains("lcode.o")), out)
        // every listing empty: each object passes as one holding data alone, the binary is refused
        t |> equal(run_in(root, daslang_argv("lua/profile.das", ["--nm", stand_in_nm(root, pin, 0)]), out), 1, out)
        t |> success(out |> contains("lua_profiled lists no text symbol") && !(out |> contains("lapi.o")), out)
        // the real nm: the stand-in `lapi.c`, a comment alone, passes; `lua_answer` is the one call
        // crossing files, once per run of the suite and each benchmark
        t |> equal(run_in(root, daslang_argv("lua/profile.das", array<string>()), out), 0, out)
        t |> equal(fread(path_join(root, "lua/lua.profile.json")), "\{\n  \"lua_answer\": \{\"lua\": 5\}\n\}\n")
        rmdir_rec(root)
    }
}
