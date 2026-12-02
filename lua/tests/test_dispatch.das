options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require _stand_in

//! `--switch-dispatch` and `--variant`: conversions under other knobs, each in a folder of its own.

[test]
def test_switch_dispatch(t : T?) {
    t |> run("--switch-dispatch goto and table reach the converter: a dense switch of the program takes the jump table or the flat form, each in a folder of its own, which the default leaves out") @(t : T?) {
        let cases = join([for (v in range(8)); "case {v}: return {v + 40};"], " ")
        let root = stand_in_root("c2das_lua_dispatch", "#include \"lua.h\"\nstatic int pick(int x) \{ switch (x) \{ {cases} \} return 0; \}\nint lua_answer(void) \{ return pick(1); \}\n")
        t |> success(!empty(root))
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "lua", "--layout", "single", "--switch-dispatch", "goto"]), out), 0, out)
        // the goto conversion lands under work/goto/, beside the default one, never over it
        t |> success(fread(path_join(root, "lua/work/goto/single/lua/lua.das")) |> contains("goto _cond + 1\n"), out)
        t |> success(!fexist(path_join(root, "lua/work/single/lua/lua.das")), out)
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "lua", "--layout", "single"]), out), 0, out)
        t |> success(!(fread(path_join(root, "lua/work/single/lua/lua.das")) |> contains("goto _cond")), out)
        t |> success(fread(path_join(root, "lua/work/goto/single/lua/lua.das")) |> contains("goto _cond + 1\n"), out)
        // table lands under work/table/, the switch flat: a label per case and no loop around them
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "lua", "--layout", "single", "--switch-dispatch", "table"]), out), 0, out)
        t |> success(fread(path_join(root, "lua/work/table/single/lua/lua.das")) |> contains("    goto _cond + 1\n    label 1:  // case 0\n    return 40\n"), out)
        t |> success(fread(path_join(root, "lua/work/goto/single/lua/lua.das")) |> contains("        goto _cond + 1\n"), out)
        rmdir_rec(root)
    }
}

[test]
def test_variant(t : T?) {
    t |> run("--variant converts under lua.c2das with the variant's knobs set, into work/variants/<variant>/, never over the default conversion") @(t : T?) {
        let cases = join([for (v in range(8)); "case {v}: return {v + 40};"], " ")
        let root = stand_in_root("c2das_lua_variant", "#include \"lua.h\"\nstatic int pick(int x) \{ switch (x) \{ {cases} \} return 0; \}\nint lua_answer(void) \{ return pick(1); \}\n")
        t |> success(!empty(root))
        fwrite(path_join(root, "lua.fast.json"), "\{\"knobs\": \{\"switch_dispatch\": \{\"value\": \"goto\", \"reason\": \"r\"\}\}\}")
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "lua", "--layout", "single", "--variant", "lua.fast.json"]), out), 0, out)
        t |> success(fread(path_join(root, "lua/work/variants/fast/single/lua/lua.das")) |> contains("goto _cond + 1\n"), out)
        t |> success(fread(path_join(root, "lua/work/variants/fast/lua.c2das")) |> contains("\"switch_dispatch\" : \"goto\""), out)
        t |> success(!fexist(path_join(root, "lua/work/single/lua/lua.das")), out)
        rmdir_rec(root)
    }
    t |> run("a variant of another program, or a value the converter refuses, is refused before any conversion") @(t : T?) {
        let root = stand_in_root("c2das_lua_variant_refused", LOBJECT)
        t |> success(!empty(root))
        fwrite(path_join(root, "doom.fast.json"), "\{\"knobs\": \{\}\}")
        fwrite(path_join(root, "lua.readable.json"), "\{\"knobs\": \{\"checks\": \{\"value\": \"never\", \"reason\": \"r\"\}\}\}")
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "lua", "--variant", "doom.fast.json"]), out), 1, out)
        t |> success(out |> contains("lua: --variant: doom.fast.json is a variant of doom, not of lua"), out)
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "lua", "--variant", "lua.readable.json"]), out), 1, out)
        t |> success(out |> contains("lua: --variant: lua.readable.json: ") && out |> contains("`checks`"), out)
        t |> success(!fexist(path_join(root, "lua/work/lua")) && !fexist(path_join(root, "lua/work/variants/readable/lua")), out)
        rmdir_rec(root)
    }
}
