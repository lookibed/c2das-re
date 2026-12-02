options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require _stand_in

//! `lua/run.das` converting and running the stand-in programs under the interpreter and the JIT,
//! and `--luac-check`.

// the standard libraries among them, which only the interpreter links
let STANDARD <- ["lbaselib", "lcorolib", "ldblib", "liolib", "lmathlib", "loadlib", "loslib", "lstrlib", "ltablib", "lutf8lib", "linit"]

// a stand-in compiler whose output differs from build to build: `luac -o <out> <in>` writes its own
// `argv[0]`, the native binary's path or the converted program's name, to the output
let LUAC_ARGV0_C = "#include <stdio.h>\n#include <string.h>\nint main(int argc, char **argv) \{\n    FILE *out;\n    if (argc != 4) return 2;\n    out = fopen(argv[2], \"wb\");\n    if (out == 0) return 1;\n    fwrite(argv[0], 1, strlen(argv[0]), out);\n    fclose(out);\n    return 0;\n\}\n"

// the full paths of the stand-in sources of `root`, each a JSON string, in link order
def private manifest_tus(root : string; sources : array<string>) : string {
    let src = get_full_file_name(path_join(root, "lua/fetch/lua-5.4.8/src"))
    return join([for (source in sources); "\"{src}/{source}.c\""], ", ")
}

[test]
def test_run_stand_in(t : T?) {
    t |> run("run.das converts each program from its separate sources through a manifest in all three layouts, and each agrees with the native build under the interpreter and the JIT") @(t : T?) {
        let root = stand_in_root("c2das_lua_stand_in", LOBJECT)
        t |> success(!empty(root))
        for (tier in ["interp", "jit"]) {
            var out : string
            t |> equal(run_in(root, daslang_argv("lua/run.das", ["--run", "--tier", tier, "--filter", "lua", "--arg", "word"]), out), 0, out)
            // the JIT's `[I]` lines are no part of the program's output; one run per layout
            t |> equal(length(split(out, "lua: {tier} exited 0: 43 word\n")) - 1, 3, out)
            t |> success(out |> contains("lua: lua (source): ") && out |> contains("lua: lua (source-cut): ") && out |> contains("lua: lua (single): "), out)
        }
        // the source layout's tree: the entry module and the module of the file defining
        // `lua_answer`, which it requires; the single layout's one module under `single/`
        t |> success(fexist(path_join(root, "lua/work/lua/lua.das")) && fexist(path_join(root, "lua/work/lua/lobject.das")), root)
        t |> success(fread(path_join(root, "lua/work/lua/lua.das")) |> contains("require lobject\n"))
        t |> success(fexist(path_join(root, "lua/work/single/lua/lua.das")) && !fexist(path_join(root, "lua/work/single/lua/lobject.das")), root)
        t |> success(fexist(path_join(root, "lua/work/source-cut/lua/lua.das")) && fexist(path_join(root, "lua/work/source-cut/lua/lobject.das")), root)
        var interpreter <- clone_to_move(CORE)
        interpreter |> push("lua")
        t |> equal(fread(path_join(root, "lua/work/lua.program.json")), "\{\n \"tus\": [{manifest_tus(root, interpreter)}],\n \"entry\": \"main\"\n\}\n")
        // `--filter` names one program's stem: `lua` is not `luac`
        t |> success(!fexist(path_join(root, "lua/work/luac.program.json")))
        // the converted module is the entry unit's, and no header is copied out of the release
        t |> success(fexist(path_join(root, "lua/work/lua/lua.das")) && !fexist(path_join(root, "lua/work/lua.h")))
        // the compiler links no standard library
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "luac", "--layout", "source"]), out), 0, out)
        t |> success(!fexist(path_join(root, "lua/work/single/luac/luac.das")), out)
        var compiler <- [for (source in CORE); source; where !has_value(STANDARD, source)]
        compiler |> push("luac")
        t |> equal(fread(path_join(root, "lua/work/luac.program.json")), "\{\n \"tus\": [{manifest_tus(root, compiler)}],\n \"entry\": \"main\"\n\}\n")
        t |> success(fexist(path_join(root, "lua/work/luac/luac.das")))
        rmdir_rec(root)
    }
    t |> run("--luac-check compiles every script of a folder with the converted compiler's -o in each layout, byte for byte the native compiler's, and refuses a folder with none") @(t : T?) {
        let root = stand_in_root("c2das_lua_luac", LOBJECT)
        let scripts = path_join(root, "scripts")
        mkdir_rec(scripts)
        // `Z` xors to a zero byte, past which a das string would compare nothing
        fwrite(path_join(scripts, "a.lua"), "print(\"Zebra\")\n")
        fwrite(path_join(scripts, "b.lua"), "return \"two\"\n")
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "luac", "--luac-check", "scripts"]), out), 0, out)
        t |> equal(length(split(out, "lua: luac -o under interp: 2 of 2 files byte for byte the native compiler's\n")) - 1, 3, out)
        t |> success(fexist(path_join(root, "lua/work/luac/luac_check/a.interp.luac")) && fexist(path_join(root, "lua/work/single/luac/luac_check/a.native.luac")), out)
        mkdir_rec(path_join(root, "none"))
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "luac", "--layout", "single", "--luac-check", "none"]), out), 1, out)
        t |> success(out |> contains("lua: luac -o: no .lua file in none"), out)
        // under aot the compiler is built once in its layout's folder for every script
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "luac", "--layout", "source", "--luac-check", "scripts", "--tier", "aot"]), out), 0, out)
        t |> success(out |> contains("lua: luac -o under aot: 2 of 2 files byte for byte the native compiler's\n"), out)
        t |> equal(length(split(out, ": aot binary built at lua/work/luac/ctx/luac_aot\n")) - 1, 1, out)
        t |> success(fexist(path_join(root, "lua/work/luac/luac_check/a.aot.luac")), out)
        rmdir_rec(root)
    }
    t |> run("--luac-check fails when the converted compiler writes other bytes than the native one, its exit code the same") @(t : T?) {
        let root = stand_in_root("c2das_lua_luac_differ", LOBJECT)
        fwrite(path_join(root, "lua/fetch/lua-5.4.8/src/luac.c"), LUAC_ARGV0_C)
        let scripts = path_join(root, "scripts")
        mkdir_rec(scripts)
        fwrite(path_join(scripts, "a.lua"), "return 1\n")
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "luac", "--layout", "source", "--luac-check", "scripts"]), out), 1, out)
        t |> success(out |> contains("lua: luac -o a.lua: native exited 0, interp 0; the bytes differ"), out)
        t |> success(out |> contains("lua: luac -o under interp: 0 of 1 files byte for byte the native compiler's"), out)
        rmdir_rec(root)
    }
    t |> run("a conversion error names the Lua source and line") @(t : T?) {
        let root = stand_in_root("c2das_lua_located", "#include \"lua.h\"\nint lua_answer(void) \{ return L\"x\"[0]; \}\n")
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--filter", "lua"]), out), 1, out)
        t |> success(out |> contains("lobject.c:2:"), out)
        rmdir_rec(root)
    }
}
