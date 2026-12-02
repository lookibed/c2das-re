options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require _stand_in

//! `lua/fetch.sh`'s refusals over a scratch `VERSIONS.md` and tarballs, and `lua/REVIEW.das` over a
//! scratch git index.

// a scratch copy of fetch.sh under `root/lua`, with `versions` as the root's VERSIONS.md: its exit
// code and output
def private fetch_in(root, versions : string; var out : string&) : int {
    mkdir_rec(path_join(root, "lua"))
    fwrite(path_join(root, "lua/fetch.sh"), fread("lua/fetch.sh"))
    fwrite(path_join(root, "VERSIONS.md"), versions)
    return run_and_capture(["bash", path_join(root, "lua/fetch.sh")], out, 60.0)
}

[test]
def test_fetch_refusals(t : T?) {
    t |> run("fetch.sh refuses a missing pin, a pin naming other than two tarballs, and a tarball whose sha256 differs") @(t : T?) {
        var dir_error : string
        let root = create_temp_directory("c2das_lua_fetch", dir_error)
        t |> equal(dir_error, "")
        var out : string
        t |> equal(fetch_in(root, "# no pin\n", out), 1, out)
        t |> success(out |> contains("VERSIONS.md names no lua pin"), out)
        let hash = repeat("0", 64)
        t |> equal(fetch_in(root, "lua: https://example.invalid/a.tar.gz (sha256 {hash})\n", out), 1, out)
        t |> success(out |> contains("names two tarballs"), out)
        // both tarballs present, so nothing is downloaded
        mkdir_rec(path_join(root, "lua/fetch"))
        fwrite(path_join(root, "lua/fetch/a.tar.gz"), "not the pinned bytes")
        fwrite(path_join(root, "lua/fetch/b.tar.gz"), "not the pinned bytes")
        t |> equal(fetch_in(root, "lua: https://example.invalid/a.tar.gz (sha256 {hash}), https://example.invalid/b.tar.gz (sha256 {hash})\n", out), 1, out)
        t |> success(out |> contains("a.tar.gz has sha256 ") && out |> contains("VERSIONS.md pins {hash}"), out)
        rmdir_rec(root)
    }
}

// a scratch `VERSIONS.md` pinning `pinned` on its `lua:` line and a `lua/sources.das` whose
// `SOURCES` names the folder of `fetched`
def private stage_release_pair(root : string; pinned : string; fetched : string) {
    mkdir_rec(path_join(root, "lua"))
    fwrite(path_join(root, "VERSIONS.md"), "lua: {pinned} (the lua.org release)\n")
    fwrite(path_join(root, "lua/sources.das"), "let SOURCES = \"lua/fetch/lua-{fetched}/src\"\n")
}

[test]
def test_review_gate(t : T?) {
    t |> run("lua/REVIEW.das finds a tracked file under lua/fetch or lua/work, and passes a tree with none") @(t : T?) {
        var dir_error : string
        let root = create_temp_directory("c2das_lua_gate", dir_error)
        t |> equal(dir_error, "")
        var out : string
        t |> equal(run_in(root, ["git", "init", "-q"], out), 0, out)
        mkdir_rec(path_join(root, "lua/work"))
        stage_release_pair(root, "5.4.8", "5.4.8")
        fwrite(path_join(root, "lua/run.das"), "// tracked\n")
        fwrite(path_join(root, "lua/work/lua.program.json"), "\{\}\n")
        t |> equal(run_in(root, ["git", "add", "lua/run.das"], out), 0, out)
        let gate <- daslang_argv("lua/REVIEW.das", array<string>())
        t |> equal(run_in(root, gate, out), 0, out)
        t |> equal(run_in(root, ["git", "add", "-f", "lua/work/lua.program.json"], out), 0, out)
        t |> equal(run_in(root, gate, out), 1, out)
        t |> success(out |> contains("lua/work/lua.program.json") && out |> contains("never committed"), out)
        rmdir_rec(root)
    }
    t |> run("lua/REVIEW.das finds a SOURCES folder of another release than the lua: line pins") @(t : T?) {
        var dir_error : string
        let root = create_temp_directory("c2das_lua_gate", dir_error)
        t |> equal(dir_error, "")
        var out : string
        t |> equal(run_in(root, ["git", "init", "-q"], out), 0, out)
        stage_release_pair(root, "5.4.8", "5.4.8")
        let gate <- daslang_argv("lua/REVIEW.das", array<string>())
        t |> equal(run_in(root, gate, out), 0, out)
        stage_release_pair(root, "5.4.9", "5.4.8")
        t |> equal(run_in(root, gate, out), 1, out)
        t |> success(out |> contains("lua/sources.das") && out |> contains("lua/fetch/lua-5.4.9/src"), out)
        rmdir_rec(root)
    }
}
