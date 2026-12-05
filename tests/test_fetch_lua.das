options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost

//! `lua/fetch.sh` in a stand-in root: a download kept only at its pinned hash, then extracted, and a
//! present tarball checked, not fetched again. Its `curl` is a stand-in that copies the tarball from
//! a local folder, so no test reaches the network.

// `script` run by `sh -c` with its stdout and stderr in `out`
def private shell(script : string; var out : string&) : int => run_and_capture(["sh", "-c", "{script} 2>&1"], out, 120.0)

// the sha256 of the file at `path`
def private sha256_of(t : T?; path : string) : string {
    var out : string
    let rc = shell("sha256sum '{path}' | cut -d' ' -f1", out)
    t |> equal(rc, 0, out)
    return strip(out)
}

// a stand-in root at `dir`: the fetch script, a `curl` in `dir/bin` copying `<url's file name>` from
// `dir/src`, and the two tarballs there, each holding its `<name>/` folder
def private stand_in(t : T?; dir : string) {
    mkdir_rec(path_join(dir, "lua"))
    mkdir_rec(path_join(dir, "bin"))
    mkdir_rec(path_join(dir, "src/lua-9.9.9"))
    mkdir_rec(path_join(dir, "src/lua-9.9.9-tests"))
    var out : string
    var rc = run_and_capture(["cp", "lua/fetch.sh", path_join(dir, "lua")], out, 30.0)
    t |> equal(rc, 0, out)
    fwrite(path_join(dir, "bin/curl"), ("#!/bin/sh\nwhile [ $# -gt 0 ]; do case \"$1\" in -o) out=\"$2\"; shift 2 ;; -*) shift ;; *) url=\"$1\"; shift ;; esac; done\n" +
                                        "cp \"{dir}/src/$(basename \"$url\")\" \"$out\"\n"))
    rc = run_and_capture(["chmod", "+x", path_join(dir, "bin/curl")], out, 30.0)
    t |> equal(rc, 0, out)
    fwrite(path_join(dir, "src/lua-9.9.9/README"), "lua\n")
    fwrite(path_join(dir, "src/lua-9.9.9-tests/all.lua"), "-- tests\n")
    rc = shell("cd '{dir}/src' && tar -czf lua-9.9.9.tar.gz lua-9.9.9 && tar -czf lua-9.9.9-tests.tar.gz lua-9.9.9-tests", out)
    t |> equal(rc, 0, out)
}

// the `lua:` line pinning the two tarballs at `release` and `tests`
def private pin_line(release, tests : string) : string {
    return ("lua: 9.9.9 (a stand-in https://www.lua.org/ftp/lua-9.9.9.tar.gz (sha256 {release}) and " +
            "https://www.lua.org/tests/lua-9.9.9-tests.tar.gz (sha256 {tests}))\n")
}

// lua/fetch.sh in the stand-in root under a VERSIONS.md holding `versions`: its exit code, its output
// in `out`
def private fetch(dir, versions : string; var out : string&) : int {
    fwrite(path_join(dir, "VERSIONS.md"), versions)
    return shell("PATH='{dir}/bin':\"$PATH\" bash '{dir}/lua/fetch.sh'", out)
}

[test(description = "lua/fetch.sh refuses a download of another hash before it takes the tarball's name, keeping nothing of it; downloads and extracts both tarballs at their pins, then leaves them alone; refuses a present tarball of another hash", timeout = 120)]
def test_fetch_lua_script(t : T?) {
    let dir = path_join(test_temp_dir(), "fetch_lua")
    stand_in(t, dir)
    let release = sha256_of(t, path_join(dir, "src/lua-9.9.9.tar.gz"))
    let tests = sha256_of(t, path_join(dir, "src/lua-9.9.9-tests.tar.gz"))
    let fetched = path_join(dir, "lua/fetch")
    t |> run("a download of another hash: refused, nothing of it kept") @(t : T?) {
        var out : string
        t |> equal(fetch(dir, pin_line(tests, tests), out), 1, out)
        t |> success(find(out, "VERSIONS.md pins {tests}") >= 0, out)
        t |> success(!fexist(path_join(fetched, "lua-9.9.9.tar.gz")), out)
        t |> success(!fexist(path_join(fetched, "lua-9.9.9.tar.gz.part")), out)
        t |> success(!fexist(path_join(fetched, "lua-9.9.9")), out)
    }
    t |> run("both at their pins: downloaded and extracted, then left alone") @(t : T?) {
        var out : string
        t |> equal(fetch(dir, pin_line(release, tests), out), 0, out)
        t |> equal(out, "fetch: lua-9.9.9\nfetch: lua-9.9.9-tests\n")
        t |> equal(fread(path_join(fetched, "lua-9.9.9-tests/all.lua")), "-- tests\n")
        var rc = run_and_capture(["rm", "-f", "--", path_join(dir, "src/lua-9.9.9.tar.gz")], out, 30.0)
        t |> equal(rc, 0, out)
        rc = fetch(dir, pin_line(release, tests), out)
        t |> equal(rc, 0, out)
        t |> equal(out, "")
    }
    t |> run("a present tarball of another hash: refused") @(t : T?) {
        var out : string
        fwrite(path_join(fetched, "lua-9.9.9-tests.tar.gz"), "edited\n")
        t |> equal(fetch(dir, pin_line(release, tests), out), 1, out)
        t |> success(find(out, "has sha256") >= 0, out)
    }
}
