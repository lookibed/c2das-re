options gen2

module _stand_in public

require daslib/fio
require ../../perf/perf_lanes.das

//! The stand-in tree the lua harness's tests run `lua/run.das` over: a scratch root holding a
//! stand-in `lua/fetch/lua-5.4.8/src` of small C files, and the command lines that run a script there.

// the sources run.das links, each a stand-in here
let CORE <- ["lapi", "lcode", "lctype", "ldebug", "ldo", "ldump", "lfunc", "lgc", "llex", "lmem", "lobject", "lopcodes", "lparser", "lstate", "lstring", "ltable", "ltm", "lundump", "lvm", "lzio", "lauxlib", "lbaselib", "lcorolib", "ldblib", "liolib", "lmathlib", "loadlib", "loslib", "lstrlib", "ltablib", "lutf8lib", "linit"]

def run_in(dir : string; argv : array<string>; var out : string&) : int => run_and_capture(in_folder(dir, argv), out, 600.0)

def daslang_argv(script : string; args : array<string>) : array<string> {
    var argv <- [get_das_root() + "/bin/daslang", "-load_module", get_full_file_name("dasCRuntime"), "-load_module", get_full_file_name("c_runtime"), get_full_file_name(script), "--"]
    argv |> push_from(args)
    return <- argv
}

// a scratch root for run.das: the module folders its tiers load by relative path linked, the
// stand-in sources, `lobject.c` holding `lobject`, and an empty sidecar
def stand_in_root(name, lobject : string) : string {
    var dir_error : string
    let root = create_temp_directory(name, dir_error)
    if (!empty(dir_error)) {
        return ""
    }
    var out : string
    for (folder in ["c_runtime", "dasCRuntime"]) {
        run_and_capture(["ln", "-s", get_full_file_name(folder), path_join(root, folder)], out, 30.0)
    }
    let src = path_join(root, "lua/fetch/lua-5.4.8/src")
    mkdir_rec(src)
    fwrite(path_join(root, "lua/lua.c2das"), "\{\}\n")
    fwrite(path_join(src, "lua.h"), "int lua_answer(void);\n")
    for (source in CORE) {
        fwrite(path_join(src, "{source}.c"), source == "lobject" ? lobject : "/* {source} */\n")
    }
    fwrite(path_join(src, "lua.c"), "#include <stdio.h>\n#include \"lua.h\"\nint main(int argc, char **argv) \{ printf(\"%d %s\\n\", lua_answer() + argc, argv[argc - 1]); return 0; \}\n")
    fwrite(path_join(src, "luac.c"), LUAC_C)
    return root
}

// a stand-in compiler: `luac -o <out> <in>` writes the input's bytes, each xored, to the output
let LUAC_C = "#include <stdio.h>\nint main(int argc, char **argv) \{\n    char buf[256];\n    FILE *in, *out;\n    size_t n;\n    if (argc != 4) return 2;\n    in = fopen(argv[3], \"rb\");\n    out = fopen(argv[2], \"wb\");\n    if (in == 0 || out == 0) return 1;\n    n = fread(buf, 1, sizeof buf, in);\n    for (size_t i = 0; i < n; i++) buf[i] = (char)(buf[i] ^ 0x5a);\n    fwrite(buf, 1, n, out);\n    fclose(in);\n    fclose(out);\n    return 0;\n\}\n"

let LOBJECT = "#include \"lua.h\"\nint lua_answer(void) \{ return 41; \}\n"
