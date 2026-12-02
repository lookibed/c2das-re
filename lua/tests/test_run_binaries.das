options gen2
require dastest/testing_boost public
require daslib/fio
require daslib/strings_boost
require ../../converter/tiers.das
require _stand_in

//! `lua/run.das --run` under exe and aot: one binary per layout, built once and reused.

[test(timeout = 1200)]
def test_run_binaries(t : T?) {
    t |> run("--run under exe and aot builds one binary per layout, each in its layout's folder, and a second run reuses each") @(t : T?) {
        let root = stand_in_root("c2das_lua_binaries", LOBJECT)
        t |> success(!empty(root))
        for (tier in ["exe", "aot"]) {
            var out : string
            for (verdict in ["built", "reused"]) {
                t |> equal(run_in(root, daslang_argv("lua/run.das", ["--run", "--tier", tier, "--filter", "lua", "--arg", "word"]), out), 0, out)
                t |> equal(length(split(out, "lua: {tier} exited 0: 43 word\n")) - 1, 3, out)
                t |> equal(length(split(out, ": {tier} binary {verdict} at ")) - 1, 3, out)
            }
            for (dir in ["lua/work/lua", "lua/work/source-cut/lua", "lua/work/single/lua"]) {
                t |> success(fexist(path_join(root, tier_binary(path_join(dir, "lua.das"), tier, dir))), "{tier}: {dir}")
            }
        }
        rmdir_rec(root)
    }
}
