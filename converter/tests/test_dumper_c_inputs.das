options gen2
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../dumper_c.das
require ../dumper_inputs.das
require ../dumper_a.das
require ../cir.das
require ../../frontend/diff.das

//! Dumper C's inputs (`converter/ARCHITECTURE_DUMPER_C.md`, the inputs): a sidecar's define that
//! decides what compiles and an include folder that resolves a header give Dumper A's C-IR through
//! Dumper C in the converter's process and in its child; `__FILE__` in a header of an include folder
//! is the text clang run from the root prints; a sidecar define of a target fact leaves `#if` as
//! clang's target has it; the child's command line refuses an unknown option.

// a unit that compiles only under the sidecar's `WIDTH` and `FLAG`, through the header `cfg.h` of
// the sidecar's include folder `inc`, written under `dir` with its sidecar; the unit's path
def private write_unit(dir : string) : string {
    mkdir_rec(path_join(dir, "inc"))
    fwrite(path_join(dir, "inc/cfg.h"), "#define CFG_SCALE (WIDTH * 2)\n")
    fwrite(path_join(dir, "u.c2das"), "\{\"defines\": [\"WIDTH=3\", \"FLAG\"], \"include_dirs\": [\"inc\"]\}\n")
    let unit = path_join(dir, "u.c")
    fwrite(unit, "#include \"cfg.h\"\n#if !FLAG || !defined(WIDTH)\n#error no inputs\n#endif\nint scaled(void) \{ return CFG_SCALE + FLAG; \}\n")
    return unit
}

[test(description = "a sidecar's defines and include folder through Dumper C in process: Dumper A's C-IR", timeout = 600)]
def test_inputs_in_process(t : T?) {
    let dir = path_join(test_temp_dir(), "inputs_in")
    let unit = write_unit(dir)
    let a <- convert(unit, path_join(dir, "a"), "linux")
    let c <- convert(unit, path_join(dir, "c"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c", @@dumper_c_tu)
    t |> success(a.ok, a.error)
    t |> success(c.ok, c.error)
    t |> equal(cir_diff(c.cir_text, a.cir_text), "")
}

[test(description = "a sidecar's defines and include folder through Dumper C's child: Dumper A's C-IR", timeout = 600)]
def test_inputs_child(t : T?) {
    let dir = path_join(test_temp_dir(), "inputs_child")
    let unit = write_unit(dir)
    let a <- convert(unit, path_join(dir, "a"), "linux")
    let c <- convert(unit, path_join(dir, "c"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> success(c.ok, c.error)
    t |> equal(cir_diff(c.cir_text, a.cir_text), "")
}

[test(description = "the child's options in order from a sidecar's inputs")]
def test_child_input_args(t : T?) {
    let args <- dumper_c_input_args(DumpInputs(defines <- ["A=1", "B"], include_dirs <- ["inc"], include_files <- ["cfg.h"]))
    t |> equal(join(args, " "), "--define A=1 --define B --include-dir inc --include-file cfg.h")
}

[test(description = "the child refuses an unknown option and an option without its value with its usage, exit 1", timeout = 300)]
def test_child_bad_option(t : T?) {
    for (tail in [["--defin", "X"], ["--define"]]) {
        var inscope argv <- [get_das_root() + "/bin/daslang", "-load_module", "dasCRuntime", "-load_module", "c_runtime", "-load_module", "fetch/dasFlex", "-load_module", "fetch/dasBison", "converter/dumper_c_main.das", "--",
                     "x.c", "linux", "clang", path_join(test_temp_dir(), "x.cir.json"), ""]
        argv |> push_from(tail)
        var out : string
        t |> equal(run_and_capture(argv, out, 300.0), 1)
        t |> success(find(out, "[--define <entry>] [--include-dir <folder>] [--include-file <file>]") >= 0, out)
    }
}

// what clang prints for `name` in `__FILE__`'s line `const char *<name> = "<text>";` of `out`
def private clang_string(out, name : string) : string {
    let at = find(out, "{name} = \"")
    return "clang printed no {name}: {out}" if (at < 0)
    let from = at + length(name) + 4
    return slice(out, from, find(out, "\"", from))
}

// the bytes of the first string literal past the declaration of `name` in the C-IR text `cir`, as text
def private cir_string(cir, name : string) : string {
    let at = find(cir, "\"name\": \"{name}\"")
    let open = at < 0 ? -1 : find(cir, "\"bytes\": [", at)
    return "no string of {name} in the C-IR" if (open < 0)
    let close = find(cir, "]", open)
    var inscope codes <- split(slice(cir, open + 10, close), ",")
    return build_string() $(var writer) {
        for (code in codes) {
            let byte = to_int(strip(code))
            if (byte != 0) {
                writer |> write_char(byte)
            }
        }
    }
}

// clang -E -P run from `root` under Dumper A's frontend flags of linux and `flags`, on `main`
def private clang_e(root, main : string; flags : array<string>) : string {
    var error : string
    var inscope argv <- [default_clang(), "-E", "-P", "-working-directory", root]
    argv |> push_from(dumper_frontend_flags(target_lp64_linux(), error), flags, [main])
    var out : string
    let rc = run_and_capture(argv, out, 60.0)
    return rc == 0 && empty(error) ? out : "exit {rc} {error}: {out}"
}

// `path`, absolute, spelled relative to the working folder
def private relative_to_cwd(path : string) : string {
    let ups = length(split(trim_prefix(getcwd(), "/"), "/"))
    return trim_suffix(repeat("../", ups), "/") + path
}

// one `__FILE__` arm: the program under `root` (`files`, name and text), the sidecar's include
// folders `dirs`, clang's `-I` spellings from the root `clang_dirs`, the main file absolute or
// relative; `hf` of Dumper C's C-IR is clang's, and Dumper C's C-IR is Dumper A's. A header outside
// the root writes no declaration to the C-IR (`outside`): its `hf` is clang's absolute text, no C-IR's
def private file_arm(t : T?; root : string; files : array<tuple<name : string; text : string>>; dirs, clang_dirs : array<string>; relative_main : bool; outside : bool = false) {
    for (file in files) {
        mkdir_rec(dir_name(path_join(root, file.name)))
        fwrite(path_join(root, file.name), file.text)
    }
    let quoted = join([for (dir in dirs); "\"{dir}\""], ", ")
    fwrite(path_join(root, "u.c2das"), "\{\"include_dirs\": [{quoted}], \"program_root\": \".\"\}\n")
    let main = relative_main ? relative_to_cwd(path_join(root, "u.c")) : path_join(root, "u.c")
    let clang = clang_string(clang_e(root, "u.c", [for (dir in clang_dirs); "-I{dir}"]), "hf")
    let a <- convert(main, path_join(root, "out_a"), "linux")
    let c <- convert(main, path_join(root, "out_c"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c", @@dumper_c_tu)
    t |> success(c.ok, c.error)
    if (outside) {
        t |> success(starts_with(clang, "{root}/../side/inc/f.h") && find(c.cir_text, "\"name\": \"hf\"") < 0, "{clang}")
    } else {
        t |> equal(cir_string(c.cir_text, "hf"), clang)
    }
    t |> equal(cir_diff(c.cir_text, a.cir_text), "")
}

let private HEADER_FILE = (name = "inc/f.h", text = "const char *hf = __FILE__;\n")
let private MAIN_ANGLE = (name = "u.c", text = "#include <f.h>\nint main(void) \{ return hf[0]; \}\n")

[test(description = "__FILE__ in a header of an include folder is clang's text (clang -E -P -working-directory <root> -I<folder>, Dumper A's flags) and Dumper C's C-IR is Dumper A's: main absolute and relative; the folder spelled inc, ./inc/, inc/, ., ./, inc/., inc/./sub; outside the root; nested folders; a header reached by ../", timeout = 1200)]
def test_include_folder_file_macro(t : T?) {
    let top = path_join(test_temp_dir(), "file_macro")
    t |> run("main absolute, folder inc") @(t : T?) {
        file_arm(t, path_join(top, "abs"), [HEADER_FILE, MAIN_ANGLE], ["inc"], ["inc"], false)
    }
    t |> run("main relative, folder inc") @(t : T?) {
        file_arm(t, path_join(top, "rel"), [HEADER_FILE, MAIN_ANGLE], ["inc"], ["inc"], true)
    }
    t |> run("folder ./inc/") @(t : T?) {
        file_arm(t, path_join(top, "dot"), [HEADER_FILE, MAIN_ANGLE], ["./inc/"], ["./inc/"], false)
    }
    t |> run("folder inc/, main relative") @(t : T?) {
        file_arm(t, path_join(top, "slash"), [HEADER_FILE, MAIN_ANGLE], ["inc/"], ["inc/"], true)
    }
    t |> run("folder outside the program root") @(t : T?) {
        let root = path_join(top, "out/root")
        mkdir_rec(path_join(top, "out/side/inc"))
        fwrite(path_join(top, "out/side/inc/f.h"), "const char *hf = __FILE__;\n")
        let main = (name = "u.c", text = "#include <f.h>\nint main(void) \{ return 0; \}\n")
        file_arm(t, root, [main], ["../side/inc"], ["{root}/../side/inc"], false, true)
    }
    t |> run("nested folders: the header named by the deepest") @(t : T?) {
        let deep = (name = "inc/sub/g.h", text = "const char *hf = __FILE__;\n")
        let main = (name = "u.c", text = "#include <g.h>\nint main(void) \{ return hf[0]; \}\n")
        file_arm(t, path_join(top, "nested"), [deep, main], ["inc", "inc/sub"], ["inc", "inc/sub"], false)
    }
    let beside = (name = "g.h", text = "const char *hf = __FILE__;\n")
    let main_g = (name = "u.c", text = "#include <g.h>\nint main(void) \{ return hf[0]; \}\n")
    t |> run("folder . : the main file's folder") @(t : T?) {
        file_arm(t, path_join(top, "dot_only"), [beside, main_g], ["."], ["."], false)
    }
    t |> run("folder ./ : the main file's folder") @(t : T?) {
        file_arm(t, path_join(top, "dot_slash"), [beside, main_g], ["./"], ["./"], false)
    }
    t |> run("folder inc/.") @(t : T?) {
        file_arm(t, path_join(top, "inc_dot"), [HEADER_FILE, MAIN_ANGLE], ["inc/."], ["inc/."], false)
    }
    t |> run("folder inc/./sub") @(t : T?) {
        let deep = (name = "inc/sub/g.h", text = "const char *hf = __FILE__;\n")
        file_arm(t, path_join(top, "inc_dot_sub"), [deep, main_g], ["inc/./sub"], ["inc/./sub"], false)
    }
    t |> run("a header reached by ../ from an include folder's header") @(t : T?) {
        let up = (name = "inc/f.h", text = "#include \"../x.h\"\n")
        let x = (name = "x.h", text = "const char *hf = __FILE__;\n")
        file_arm(t, path_join(top, "up"), [up, x, MAIN_ANGLE], ["inc"], ["inc"], false)
    }
}

// the evaluator's target facts (`frontend/pp_eval.das` `pp_eval_target`) each defined by a sidecar
// to a value the linux target contradicts, with an `#if` that reads the fact and clang's branch
// (clang -E -P, Dumper A's flags, the define as -D): each branch declares its own name
let private TARGET_FACTS <- [
    (define = "__WCHAR_UNSIGNED__", cond = "L'\\xffffffff' < 0"),
    (define = "__WCHAR_WIDTH__=16", cond = "L'\\x10000' == 0x10000"),
    (define = "__INT_WIDTH__=16", cond = "'abc' == 0x616263"),
    (define = "__CHAR_UNSIGNED__=0", cond = "'\\xff' > 0"),
    (define = "_M_X64", cond = "1i64 == 1"),
    (define = "_M_IX86", cond = "1i64 == 1"),
    (define = "_M_ARM64", cond = "1i64 == 1")
]

[test(description = "a sidecar define of each target fact pp_eval_target reads leaves Dumper C's #if as clang's target has it (clang -E -P -D<fact> under Dumper A's flags): the same branch (v_yes or v_no in the C-IR), or clang's error as Dumper C's error", timeout = 600)]
def test_target_fact_defines(t : T?) {
    let dir = path_join(test_temp_dir(), "facts")
    mkdir_rec(dir)
    for (fact, at in TARGET_FACTS, count()) {
        let unit = path_join(dir, "f{at}.c")
        fwrite(unit, "#if {fact.cond}\nint v_yes;\n#else\nint v_no;\n#endif\n")
        let clang = clang_e(dir, "f{at}.c", ["-D{fact.define}"])
        var tu : CirTu
        var error : string
        dumper_c_tu(unit, target_lp64_linux(), "", DumpInputs(defines <- [fact.define]), tu, error)
        let cir = empty(error) ? write_cir(tu) : ""
        delete_tu(tu)
        let clang_says = starts_with(clang, "exit ") ? "error" : find(clang, "v_yes") >= 0 ? "v_yes" : "v_no"
        let c_says = !empty(error) ? "error" : find(cir, "\"v_yes\"") >= 0 ? "v_yes" : "v_no"
        t |> equal(c_says, clang_says, "{fact.define} `{fact.cond}`: clang {clang}; Dumper C {error}")
    }
}
