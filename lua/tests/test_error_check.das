options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require _stand_in

//! `--error-check`: the error-recovery checks, converted against native.

// a stand-in interpreter that recovers from its own error: an argument naming `error` longjmps out
// of the protected part, which prints `caught` instead of the answer and exits 1
let LUA_PROTECTED_C = "#include <stdio.h>\n#include <setjmp.h>\n#include <string.h>\n#include \"lua.h\"\nstatic jmp_buf b;\nstatic void raise_error(void) \{ longjmp(b, 1); \}\nint main(int argc, char **argv) \{\n    int status = 0;\n    if (setjmp(b) == 0) \{\n        if (strstr(argv[argc - 1], \"error\")) raise_error();\n        printf(\"%d %s\\n\", lua_answer() + argc, argv[argc - 1]);\n    \} else \{\n        printf(\"caught\\n\");\n        status = 1;\n    \}\n    return status;\n\}\n"

// a stand-in interpreter whose output differs from run to run: it appends a byte to the file at
// `path`, wherever the run's folder is, and prints the file's size
def private lua_runs_c(path : string) : string =>
    "#include <stdio.h>\nint main(void) \{\n    FILE *f = fopen(\"{path}\", \"ab\");\n    if (f == 0) return 2;\n    fwrite(\"x\", 1, 1, f);\n    printf(\"%ld\\n\", ftell(f));\n    fclose(f);\n    return 0;\n\}\n"

// a stand-in interpreter whose stream differs from run to run: it appends a byte to the file at
// `path` and prints its last argument, to stderr on an odd run (the native build's, which runs
// first) and to stdout on an even one: the merged outputs agree, the streams do not
def private lua_stream_c(path : string) : string =>
    "#include <stdio.h>\nint main(int argc, char **argv) \{\n    FILE *f = fopen(\"{path}\", \"ab\");\n    if (f == 0) return 2;\n    fwrite(\"x\", 1, 1, f);\n    long size = ftell(f);\n    fclose(f);\n    fprintf(size % 2 ? stderr : stdout, \"%s\\n\", argv[argc - 1]);\n    return 0;\n\}\n"

[test]
def test_error_check(t : T?) {
    t |> run("--error-check runs each error-recovery check with the converted interpreter of each layout under the interpreter and the JIT, each agreeing with the native build") @(t : T?) {
        let root = stand_in_root("c2das_lua_errors", LOBJECT)
        fwrite(path_join(root, "lua/fetch/lua-5.4.8/src/lua.c"), LUA_PROTECTED_C)
        for (tier in ["interp", "jit"]) {
            var out : string
            t |> equal(run_in(root, daslang_argv("lua/run.das", ["--error-check", "--tier", tier, "--filter", "lua"]), out), 0, out)
            t |> equal(length(split(out, "lua: error checks under {tier}: 8 of 8 agree with the native build\n")) - 1, 3, out)
            // a check naming `error` raises the stand-in's; the VM error's and the memory error's do not
            t |> success(out |> contains("lua: {tier} exited 1: caught\n") && out |> contains("lua: {tier} exited 0: 44 print(pcall(string.rep, 'x', 1 << 40))\n"), out)
        }
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--error-check", "--tier", "aot", "--filter", "lua", "--layout", "single"]), out), 0, out)
        t |> success(out |> contains("lua: error checks under aot: 8 of 8 agree with the native build\n"), out)
        rmdir_rec(root)
    }
    t |> run("--error-check fails, naming each check, when the converted interpreter's output differs from the native one's") @(t : T?) {
        let root = stand_in_root("c2das_lua_errors_differ", LOBJECT)
        fwrite(path_join(root, "lua/fetch/lua-5.4.8/src/lua.c"), lua_runs_c(path_join(root, "runs.bin")))
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--error-check", "--filter", "lua", "--layout", "single"]), out), 1, out)
        t |> success(out |> contains("lua: error check `-e print(pcall(error, 'boom'))` under interp differs from the native build"), out)
        t |> success(out |> contains("lua: error checks under interp: 0 of 8 agree with the native build"), out)
        rmdir_rec(root)
    }
    t |> run("--error-check compares stdout and stderr apart: the same text on the other stream differs, naming it") @(t : T?) {
        let root = stand_in_root("c2das_lua_errors_stream", LOBJECT)
        fwrite(path_join(root, "lua/fetch/lua-5.4.8/src/lua.c"), lua_stream_c(path_join(root, "stream.bin")))
        var out : string
        t |> equal(run_in(root, daslang_argv("lua/run.das", ["--error-check", "--filter", "lua", "--layout", "single"]), out), 1, out)
        t |> success(out |> contains("lua: error check `-e error('x')` under interp differs from the native build: stdout and stderr differ"), out)
        t |> success(out |> contains("lua: error checks under interp: 0 of 8 agree with the native build"), out)
        t |> success(!fexist(path_join(root, "lua/work/run.stderr")), out)
        rmdir_rec(root)
    }
}
