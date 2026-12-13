options gen2
// the root of a program whose modules hold splices writes what the converted C needs (`../ARCHITECTURE.md` section 2)
options stack = 8388608
options strict_aliasing = false

require dastest/testing_boost public
require dastest/testing_support
require strings
require daslib/fio
require daslib/strings_boost
require daslib/ast
require daslib/rtti
require ../c_import.das
require ../../converter/tiers.das
require ../../converter/emit.das
require import_sample
require import_defines
require import_pair
require import_math
require import_unsolid

//! `c_import/c_import.das`, the `%c_import~ ... %%` reader macro: C files beside a module converted
//! at its compile time and spliced into it, their functions and types callable from das, with no
//! require of the c_runtime modules in the module and no `main` of the C file's own.

// the module folders the tiers load: the C runtime, and dasFlex and dasBison, which the frontend the
// macro runs requires
let private TIER_MODULES <- ["dasCRuntime", "c_runtime", "fetch/dasFlex", "fetch/dasBison"]

// the errors of compiling a module `c_import/tests/<name>.das` (no file: its text given to the
// compiler) that imports `body`, "" when it compiles
def private import_errors(name, body : string) : string => module_errors(name, "%c_import~ {body} %%\n")

// the errors of compiling a module `c_import/tests/<name>.das` (no file: its text given to the
// compiler) whose text past its `require` of c_import is `imports`, "" when it compiles
def private module_errors(name, imports : string) : string => text_errors(name, "options gen2\noptions solid_context\nmodule {name} public\nrequire ../c_import.das public\n{imports}")

// the errors of compiling the file `c_import/tests/<name>.das` whose text is `text` (no file: the
// text given to the compiler), "" when it compiles
def private text_errors(name, text : string) : string {
    let path = "c_import/tests/{name}.das"
    var errors = ""
    var inscope access <- make_file_access("")
    set_file_source(access, path, text)
    using() $(var mg : ModuleGroup) {
        using() $(var cop : CodeOfPolicies) {
            compile_file(path, access, unsafe(addr(mg)), cop) $(ok, _program, issues) {
                errors = ok ? "" : string(issues)
            }
        }
    }
    return errors
}

[test(description = "the imported C functions, struct and static counter work from das, through the module's own das function too, with no c_runtime require in the module")]
def test_sample_splice(t : T?) {
    t |> equal(wrapped_sum(2, 3), 5)
    var p = point(x = 1, y = 2)
    t |> equal(add_points(unsafe(addr(p)), point(x = 3, y = 4)), 10)
    t |> equal(p.x, 4)
    t |> equal(calls(), 2)
    t |> equal(float_bits(1.0), 1065353216)
}

[test(description = "the definitions after `|` reach the C file's preprocessor")]
def test_defines(t : T?) {
    t |> equal(scaled(2), 6)
}

[test(description = "two C files are linked into one splice: the first calls the second's function")]
def test_two_files(t : T?) {
    t |> equal(pair_a_sum(5), 15)
}

[test(description = "the strip drops every `options` line and the `[export] def main` block, whatever its body, and keeps the rest")]
def test_strip(t : T?) {
    let emitted = "// banner\noptions gen2\noptions stack = 8\nrequire crt\n\ndef c_main : int \{\n    return 0\n\}\n\n[export]\ndef main : int \{\n    crt::c_set_errno(0)\n    return c_main()\n\}\n"
    t |> equal(c_import_strip(emitted), "// banner\nrequire crt\n\ndef c_main : int \{\n    return 0\n\}\n\n")
    let kept = "[export]\ndef helper \{\n\}\n"
    t |> equal(c_import_strip(kept), kept)
}

[test(description = "the body names files, then after `|` definitions; no file or a second `|` is an error")]
def test_body(t : T?) {
    var error : string
    let body <- c_import_body(" a.c\n b.c | X=1 Y ", error)
    t |> equal(error, "")
    t |> equal(join(body.files, ","), "a.c,b.c")
    t |> equal(join(body.defines, ","), "X=1,Y")
    c_import_body(" | X ", error)
    t |> equal(error, "the body names no C file")
    error = ""
    c_import_body("a.c | X | Y", error)
    t |> equal(error, "the body holds more than one `|`: the files, then `|` and the definitions")
}

[test(description = "a double-quoted stretch of a body word keeps its blanks and `|` and loses its quotes, as in a shell word; a quote left open or a line break inside one is an error")]
def test_body_quoted(t : T?) {
    var error : string
    let body <- c_import_body("\"my file.c\" b\"|\"c.c | X=\"a b\" \"Y=1 | 2\" \"\"Z", error)
    t |> equal(error, "")
    t |> equal(join(body.files, ","), "my file.c,b|c.c")
    t |> equal(join(body.defines, ","), "X=a b,Y=1 | 2,Z")
    c_import_body("\"a.c", error)
    t |> equal(error, "the body leaves a double quote open")
    error = ""
    c_import_body("\"a\nb.c\"", error)
    t |> equal(error, "a double-quoted word holds a line break")
}

// every module the emitter writes a `require` for in a single-layout module without a sidecar:
// `crt`, each piece of its `C_RUNTIME_CALLS`, and each name its `requires |> insert("...")` sites
// spell, `c_runtime/c_jit_build` left out (only a sidecar's `jit_whole_program` writes it, and an
// import passes no sidecar)
def private emitter_requires : array<string> {
    var inscope names : table<string>
    names |> insert("crt")
    for (call in values(C_RUNTIME_CALLS)) {
        names |> insert(call.piece)
    }
    let marker = "requires |> insert(\""
    let source = replace(replace(fread("converter/emit.das"), "\{DO_WHILE\}", DO_WHILE), "\{C_SWITCH\}", C_SWITCH)
    for (line in split(source, "\n")) {
        let at = find(line, marker)
        if (at >= 0) {
            let start = at + length(marker)
            names |> insert(slice(line, start, find(line, "\"", start)))
        }
    }
    names |> erase("c_runtime/c_jit_build")
    var sorted <- [for (name in keys(names)); name]
    sort(sorted)
    return <- sorted
}

[test(description = "every module the emitter writes a `require` for is one c_import loads")]
def test_emitter_requires(t : T?) {
    let missing <- [for (name in emitter_requires()); name; where !has_value(C_IMPORT_REQUIRES, name)]
    t |> equal(join(missing, ","), "")
}

[test(description = "C_IMPORT_REQUIRES names exactly the math, crt and c_runtime modules c_import.das requires")]
def test_requires_list(t : T?) {
    let required <- [for (line in split(fread("c_import/c_import.das"), "\n")); slice(line, length("require ")); where line == "require math" || line == "require crt" || starts_with(line, "require c_runtime/")]
    t |> equal(join(required, ","), join(C_IMPORT_REQUIRES, ","))
}

[test(description = "a C file calling <math.h> functions imports, and they return what the C library returns (clang 22.1.8 -O0 native: 1.4142135623730951 and -3, probe i.1-c-import-761f4391-s6/p/math_main.c)")]
def test_math(t : T?) {
    t |> equal(root_two(), 1.4142135623730951lf)
    t |> equal(floor_neg(), -3.0lf)
}

[test(description = "each refusal of the macro fails the module's compile with its text, the C file's line where the frontend gives one")]
def test_refusals(t : T?) {
    t |> success(find(import_errors("refuse_empty", " "), "c_import: the body names no C file") >= 0)
    t |> success(find(import_errors("refuse_bars", "sample.c | A | B"), "c_import: the body holds more than one `|`") >= 0)
    t |> success(find(import_errors("refuse_missing", "no_such.c"), "c_import: c_import/tests/no_such.c: no such C file beside the module") >= 0)
    let broken = import_errors("refuse_broken", "broken.c")
    t |> success(find(broken, "c_import: dumper: ") >= 0 && find(broken, "broken.c:2") >= 0, broken)
    let undefined = import_errors("refuse_undefined", "scaled.c")
    t |> success(find(undefined, "c_import: dumper: ") >= 0 && find(undefined, "SCALE is defined by the import") >= 0, undefined)
    let twice = module_errors("refuse_twice", "%c_import~ sample.c %%\n%c_import~ second.c %%\n")
    t |> success(find(twice, "c_import: one import per module: c_import/tests/refuse_twice.das imports at line 5 already; name every C file in that one body, which links them as one program") >= 0, twice)
    let linked = import_errors("refuse_link", "sample.c sample.c")
    t |> success(find(linked, "c_import: link: ") >= 0 && find(linked, "share the stem `sample`") >= 0, linked)
    let emitted = import_errors("refuse_emitter", "emitter_refused.c")
    t |> success(find(emitted, "c_import: emitter: ") >= 0 && find(emitted, "not_defined_here") >= 0, emitted)
}

[test(description = "a module that writes no `options solid_context` and requires c_import without `public` imports, and its C returns what the native build returns (clang 22.1.8 -O0: 55, record import-prb-auditfix p/unsolid_main.c)")]
def test_without_solid_context(t : T?) {
    t |> equal(unsolid_sum(10), 55)
}

// the errors of compiling a program `c_import/tests/<name>.das` that requires the importing module
// `import_sample` and whose root writes the lines `root_options`, "" when it compiles
def private root_errors(name, root_options : string) : string => text_errors(name, "options gen2\n{root_options}require import_sample\n\n[export]\ndef main \{\n    print(\"\{calls()\}\\n\")\n\}\n")

// the errors of compiling a program `c_import/tests/<name>.das` whose root writes no option and
// requires `required`, calling its `call`, "" when it compiles
def private bare_root_errors(name, required, call : string) : string => text_errors(name, "options gen2\nrequire {required}\n\n[export]\ndef main \{\n    print(\"\{{call}\}\\n\")\n\}\n")

[test(description = "a program whose root does not write `options stack` or `options strict_aliasing = false` and runs imported C is refused, naming the lines to add; `options lint = false` does not turn the check off")]
def test_root_options_refused(t : T?) {
    let stack = root_errors("root_no_stack", "options strict_aliasing = false\n")
    t |> success(find(stack, "c_import: the program c_import/tests/root_no_stack.das runs imported C and its root does not write `options stack = 8388608`: add to c_import/tests/root_no_stack.das `options stack = 8388608`") >= 0, stack)
    let small = root_errors("root_small_stack", "options stack = 65536\noptions strict_aliasing = false\n")
    t |> success(find(small, "does not write `options stack = 8388608`") >= 0, small)
    let aliasing = root_errors("root_no_aliasing", "options stack = 8388608\n")
    t |> success(find(aliasing, "c_import: the program c_import/tests/root_no_aliasing.das runs imported C and its root does not write `options strict_aliasing = false`: add to c_import/tests/root_no_aliasing.das `options strict_aliasing = false`") >= 0, aliasing)
    let strict = root_errors("root_strict", "options stack = 8388608\noptions strict_aliasing = true\n")
    t |> success(find(strict, "does not write `options strict_aliasing = false`") >= 0, strict)
    let unlinted = root_errors("root_unlinted", "options lint = false\n")
    t |> success(find(unlinted, "does not write `options stack = 8388608` and `options strict_aliasing = false`") >= 0, unlinted)
    t |> equal(root_errors("root_complete", "options stack = 8388608\noptions strict_aliasing = false\n"), "")
}

[test(description = "the root-option check reaches a program over a C file with no `struct` or `union`, required directly or through a module that requires the importing one without `public`, and a module requiring c_import without `public`")]
def test_root_options_every_chain(t : T?) {
    let wanted = "runs imported C and its root does not write `options stack = 8388608` and `options strict_aliasing = false`"
    let direct = bare_root_errors("root_recordless", "import_plain", "plain_depth(3)")
    t |> success(find(direct, "c_import: the program c_import/tests/root_recordless.das {wanted}") >= 0, direct)
    let chained = bare_root_errors("root_private_chain", "mid_private", "mid_depth(3)")
    t |> success(find(chained, "c_import: the program c_import/tests/root_private_chain.das {wanted}") >= 0, chained)
    let unsolid = bare_root_errors("root_unsolid", "import_unsolid", "unsolid_sum(3)")
    t |> success(find(unsolid, "c_import: the program c_import/tests/root_unsolid.das {wanted}") >= 0, unsolid)
}

[test(description = "a C file named by an absolute path imports")]
def test_absolute_path(t : T?) {
    t |> equal(import_errors("absolute_path", get_full_file_name("c_import/tests/pair_b.c")), "")
}

[test(description = "a c-testsuite file imported into a program with its own `main` prints the expected output and exits 0 on the interpreter, the JIT, the exe and the AOT tiers; the AOT context holds no symbol of the converter", timeout = 1200)]
def test_testsuite_tiers(t : T?) {
    let c_file = "suites/c_testsuite/fetch/c-testsuite/tests/single-exec/00170.c"
    if (!fexist(c_file)) {
        t |> failure("{c_file} is missing: run suites/c_testsuite/fetch.sh")
        return
    }
    let expected = fread(c_file + ".expected")
    for (tier in ["interp", "jit", "exe", "aot"]) {
        t |> run(tier) @(t : T?) {
            var output : string
            let work = path_join(test_temp_dir(), "tiers_{tier}")
            let rc = run_tier("c_import/tests/testsuite_program.das", tier, work, output, TIER_MODULES, 600.0)
            t |> equal(rc, 0, output)
            t |> success(find(output, expected) >= 0, output)
            if (tier == "aot") {
                let context = fread(path_join(work, "ctx/testsuite_program.das.cpp")) + fread(path_join(work, "ctx/testsuite_program.das.h"))
                t |> success(!empty(context), "no AOT context in {work}/ctx")
                for (foreign in ["EOF = int32_t", "flex::", "c_import_engine", "dumper_c", "pp_directives"]) {
                    t |> equal(find(context, foreign), -1, foreign)
                }
            }
        }
    }
}

[test(description = "c-testsuite 00205, whose conversion needs more than the default stack of the macro's context, imports and prints its expected output", timeout = 1200)]
def test_deep_conversion(t : T?) {
    let c_file = "suites/c_testsuite/fetch/c-testsuite/tests/single-exec/00205.c"
    if (!fexist(c_file)) {
        t |> failure("{c_file} is missing: run suites/c_testsuite/fetch.sh")
        return
    }
    var output : string
    let rc = run_tier("c_import/tests/s00205_program.das", "interp", path_join(test_temp_dir(), "s00205"), output, TIER_MODULES, 600.0)
    t |> equal(rc, 0, output)
    t |> success(find(output, fread(c_file + ".expected")) >= 0, output)
}

// the errors of compiling the file `path` as it lies on disk, "" when it compiles
def private file_errors(path : string) : string {
    var errors = ""
    var inscope access <- make_file_access("")
    using() $(var mg : ModuleGroup) {
        using() $(var cop : CodeOfPolicies) {
            compile_file(path, access, unsafe(addr(mg)), cop) $(ok, _program, issues) {
                errors = ok ? "" : string(issues)
            }
        }
    }
    return errors
}

// `text` with every `[arch(...)]` line left out: a copy outside the folder has no `ARCHITECTURE.md`
def private without_arch(text : string) : string => join([for (line in split(text, "\n")); line; where !starts_with(strip(line), "[arch(")], "\n")

[test(description = "a failure inside the engine at run time, its stack overflowing on 00205 in a copy whose engine has a 16 KB stack, is the import's error naming the C file, never a silent empty splice", timeout = 1200)]
def test_engine_failure(t : T?) {
    let c_file = "suites/c_testsuite/fetch/c-testsuite/tests/single-exec/00205.c"
    if (!fexist(c_file)) {
        t |> failure("{c_file} is missing: run suites/c_testsuite/fetch.sh")
        return
    }
    let dir = "out/c_import_engine_failure"
    mkdir_rec(dir)
    var macro_text = without_arch(fread("c_import/c_import.das"))
    macro_text = replace(macro_text, "module c_import private", "module failing_import private")
    macro_text = replace(macro_text, "require c_import_root", "require ../../c_import/c_import_root.das")
    macro_text = replace(macro_text, "find_module_via_rtti(prog, \"c_import\")", "find_module_via_rtti(prog, \"failing_import\")")
    macro_text = replace(macro_text, "C_IMPORT_ENGINE = \"c_import_engine.das\"", "C_IMPORT_ENGINE = \"failing_engine.das\"")
    macro_text = replace(macro_text, "[reader_macro(name=\"c_import\")]", "[reader_macro(name=\"failing_import\")]")
    fwrite(path_join(dir, "failing_import.das"), macro_text)
    let engine_text = replace(replace(without_arch(fread("c_import/c_import_engine.das")), "options stack = 1048576", "options stack = 16384"), "require ../converter/", "require ../../converter/")
    fwrite(path_join(dir, "failing_engine.das"), engine_text)
    fwrite(path_join(dir, "failing_mod.das"), "options gen2\noptions solid_context\n\nmodule failing_mod public\n\nrequire failing_import public\n\n%failing_import~ ../../{c_file} %%\n")
    let errors = file_errors(path_join(dir, "failing_mod.das"))
    t |> success(find(errors, "c_import: the engine ") >= 0 && find(errors, "failing_engine.das failed converting ") >= 0 && find(errors, "00205.c") >= 0, errors)
}

// a run of the program `root.das` of `dir` on the interpreter with the module cache on (daslang's
// default): its output
def private cached_run(dir : string) : string {
    var output : string
    run_tier(path_join(dir, "root.das"), "interp", path_join(dir, "work"), output, TIER_MODULES, 600.0)
    return output
}

[test(description = "a header the imported C file includes is a module-cache dependency: after the header changes, the cached importing module is converted again and the program sees the new value", timeout = 1200)]
def test_header_dependency(t : T?) {
    let dir = "out/c_import_cache"
    mkdir_rec(dir)
    fwrite(path_join(dir, "hdr.c"), "#include \"hdr.h\"\nint value(void) \{ return VALUE; \}\n")
    fwrite(path_join(dir, "hdr.h"), "#define VALUE 1\n")
    fwrite(path_join(dir, "hdr_mod.das"), "options gen2\noptions solid_context\n\nmodule hdr_mod public\n\nrequire ../../c_import/c_import.das public\n\n%c_import~ hdr.c %%\n")
    fwrite(path_join(dir, "root.das"), "options gen2\noptions stack = 8388608\noptions strict_aliasing = false\n\nrequire hdr_mod\n\n[export]\ndef main \{\n    print(\"value=\{value()\}\\n\")\n\}\n")
    let first = cached_run(dir)
    t |> success(find(first, "value=1") >= 0, first)
    fwrite(path_join(dir, "hdr.h"), "#define VALUE 2\n")
    let second = cached_run(dir)
    t |> success(find(second, "value=2") >= 0, second)
}

[test(description = "an untouched import stays warm: the second run of a program is served from the module cache and the macro converts nothing, while the first run converts", timeout = 1200)]
def test_warm_cache(t : T?) {
    let dir = "out/c_import_warm"
    // a comment new on every run of the test, so its first run misses whatever cache an earlier one left
    write_cached_program(dir, "warm", "// {ref_time_ticks()}\nint value(void) \{ return 4; \}\n")
    let logged <- ["env", "DAS_LOG_LEVEL=info"]
    let no_flags, no_args : array<string>
    for (run_index in range(2)) {
        var output : string
        let rc = run_tier(path_join(dir, "root.das"), "interp", path_join(dir, "work"), output, TIER_MODULES, 600.0, no_flags, no_args, logged)
        t |> equal(rc, 0, output)
        t |> success(find(output, "value=4") >= 0, output)
        let converted = find(output, "c_import: converting ") >= 0
        t |> equal(converted, run_index == 0, output)
    }
}

// the module `<name>_mod` and the program `root.das` of `dir` over the C file `<name>.c`, written
// there: the program prints the C file's `value()`
def private write_cached_program(dir, name, c_text : string) {
    mkdir_rec(dir)
    fwrite(path_join(dir, "{name}.c"), c_text)
    fwrite(path_join(dir, "{name}_mod.das"), "options gen2\noptions solid_context\n\nmodule {name}_mod public\n\nrequire ../../c_import/c_import.das public\n\n%c_import~ {name}.c %%\n")
    fwrite(path_join(dir, "root.das"), "options gen2\noptions stack = 8388608\noptions strict_aliasing = false\n\nrequire {name}_mod\n\n[export]\ndef main \{\n    print(\"value=\{value()\}\\n\")\n\}\n")
}

[test(description = "a path a false `__has_include` probed is a module-cache dependency: after the header appears there, the cached importing module is converted again and the program sees the other branch", timeout = 1200)]
def test_absent_dependency(t : T?) {
    let dir = "out/c_import_absent"
    write_cached_program(dir, "probe", "#if __has_include(\"absent.h\")\n#include \"absent.h\"\n#else\n#define VALUE 1\n#endif\nint value(void) \{ return VALUE; \}\n")
    remove(path_join(dir, "absent.h"))
    let first = cached_run(dir)
    t |> success(find(first, "value=1") >= 0, first)
    fwrite(path_join(dir, "absent.h"), "#define VALUE 2\n")
    let second = cached_run(dir)
    t |> success(find(second, "value=2") >= 0, second)
}

[test(description = "a quoted header found among the own headers after the includer's folder: after a header of that name appears in the includer's folder, the cached importing module is converted again and the program reads the new one", timeout = 1200)]
def test_search_order_dependency(t : T?) {
    let dir = "out/c_import_search"
    write_cached_program(dir, "order", "#include \"limits.h\"\n#ifdef SHADOWED\nint value(void) \{ return SHADOWED; \}\n#else\nint value(void) \{ return 1; \}\n#endif\n")
    remove(path_join(dir, "limits.h"))
    let first = cached_run(dir)
    t |> success(find(first, "value=1") >= 0, first)
    fwrite(path_join(dir, "limits.h"), "#define SHADOWED 2\n")
    let second = cached_run(dir)
    t |> success(find(second, "value=2") >= 0, second)
}

[test(description = "a double-quoted file name with a blank and a double-quoted definition value with blanks import: the program sees the definition", timeout = 1200)]
def test_quoted_names(t : T?) {
    let dir = "out/c_import_quoted"
    mkdir_rec(dir)
    fwrite(path_join(dir, "my file.c"), "int value(void) \{ return GREETING; \}\n")
    fwrite(path_join(dir, "quoted_mod.das"), "options gen2\n\nmodule quoted_mod public\n\nrequire ../../c_import/c_import.das\n\n%c_import~ \"my file.c\" | \"GREETING=1 + 2\" %%\n")
    fwrite(path_join(dir, "root.das"), "options gen2\noptions stack = 8388608\noptions strict_aliasing = false\n\nrequire quoted_mod\n\n[export]\ndef main \{\n    print(\"value=\{value()\}\\n\")\n\}\n")
    let output = cached_run(dir)
    t |> success(find(output, "value=3") >= 0, output)
}

// the public symbols of the modules `c_import` and `c_import_root`, each kind as the text a root
// writes to define its own of that name, and the text adding its own's value to `total` in `main`;
// `other` names a public symbol of a kind no root here defines (an enumeration, a typedef, a generic)
struct private OwnDefinitions {
    names : array<string>
    definitions : array<string>
    uses : array<string>
    other : array<string>
}

// the definitions of `OwnDefinitions` for the public symbols of the module `mod`
def private collect_own(mod : Module?; var own : OwnDefinitions) {
    mod |> for_each_structure() $(st) {
        if (!st.flags.privateStructure && !st.flags.generated) {
            let name = string(st.name)
            own.names |> push(name)
            if (st.flags.isClass) {
                own.definitions |> push("class {name} \{\n    mine : int = 1\n\}\n")
                own.uses |> push("    var own_{name} = new {name}()\n    total += own_{name}.mine\n")
            } else {
                own.definitions |> push("struct {name} \{\n    mine : int\n\}\n")
                own.uses |> push("    total += {name}(mine = 1).mine\n")
            }
        }
    }
    mod |> for_each_module_function() $(fn) {
        let name = string(fn.name)
        if (!fn.flags.privateFunction && !fn.flags.generated && !fn.flags.isClassMethod && find(name, "`") < 0) {
            own.names |> push(name)
            var params, locals, args : array<string>
            for (arg, index in fn.arguments, count()) {
                let decl = arg._type.flags.constant ? "" : "var "
                params |> push("{decl}a{index} : {describe(arg._type, true, true, false)}")
                let local_type = replace(replace(describe(arg._type, false, false, false), "&", ""), " const", "")
                locals |> push("    var {name}_{index} : {local_type}\n")
                args |> push("{name}_{index}")
            }
            own.definitions |> push("def {name}({join(params, "; ")}) : int \{\n    return 1\n\}\n")
            own.uses |> push("{join(locals, "")}    total += {name}({join(args, ", ")})\n")
        }
    }
    mod |> for_each_global() $(value) {
        if (!value.flags.private_variable && !value.flags.generated) {
            let name = string(value.name)
            own.names |> push(name)
            own.definitions |> push("let {name} = 1\n")
            own.uses |> push("    total += {name}\n")
        }
    }
    mod |> for_each_enumeration() $(en) {
        if (!en.isPrivate) {
            own.other |> push("enum {en.name}")
        }
    }
    mod |> for_each_typedef() $(name, _value) {
        own.other |> push("typedef {name}")
    }
    mod |> for_each_generic() $(fn) {
        if (!fn.flags.privateFunction && !fn.flags.generated) {
            own.other |> push("generic {fn.name}")
        }
    }
}

// the public symbols of the modules `c_import` and `c_import_root` as a compile of a program
// requiring c_import loads them
def private import_publics : OwnDefinitions {
    var own : OwnDefinitions
    let path = "c_import/tests/own_names_loader.das"
    var inscope access <- make_file_access("")
    set_file_source(access, path, "options gen2\nrequire ../c_import.das\n")
    using() $(var mg : ModuleGroup) {
        using() $(var cop : CodeOfPolicies) {
            compile_file(path, access, unsafe(addr(mg)), cop) $(ok, program, issues) {
                if (!ok) {
                    own.other |> push("the loader does not compile: {issues}")
                    return
                }
                get_ptr(program) |> for_each_module() $(mod) {
                    let name = string(mod.name)
                    if (name == "c_import" || name == "c_import_root") {
                        own.names |> push("module {name}")
                        collect_own(mod, own)
                    }
                }
            }
        }
    }
    return <- own
}

// a root requiring `required` (none when empty) and calling `call`, that defines its own symbol
// under each name of `own` and prints `own=<sum of its own values>` and the call's value
def private own_names_root(own : OwnDefinitions; required, call : string) : string {
    let require_line = empty(required) ? "" : "require {required}\n"
    let call_text = empty(call) ? "" : " call=\{{call}\}"
    return "options gen2\noptions stack = 8388608\noptions strict_aliasing = false\n\n{require_line}\n{join(own.definitions, "\n")}\n[export]\ndef main \{\n    var total = 0\n{join(own.uses, "")}    print(\"own=\{total\}{call_text}\\n\")\n\}\n"
}

[test(description = "a root defining its own struct, class, function or variable under every public name of c_import and of the always-visible module `c_import_root` compiles and gets its own, reaching the import through a module that requires c_import without `public` and through a module that requires an importing module without `public`; a program without the import that defines them is unaffected", timeout = 1200)]
def test_own_names(t : T?) {
    let own <- import_publics()
    t |> equal(join(own.other, "; "), "")
    t |> success(find(join(own.names, " "), "module c_import_root") >= 0 && find(join(own.names, " "), "CImportBody") >= 0, join(own.names, " "))
    let wanted = "own={length(own.definitions)}"
    let dir = "out/c_import_own_names"
    mkdir_rec(dir)
    for (arm in [("public_chain", "../../c_import/tests/import_unsolid.das", "unsolid_sum(3)"), ("private_chain", "../../c_import/tests/mid_private.das", "mid_depth(3)"), ("no_import", "", "")]) {
        let root = path_join(dir, "{arm._0}.das")
        fwrite(root, own_names_root(own, arm._1, arm._2))
        var output : string
        let rc = run_tier(root, "interp", path_join(dir, "work_{arm._0}"), output, TIER_MODULES, 600.0)
        t |> equal(rc, 0, "{arm._0}: {output}")
        t |> success(find(output, wanted) >= 0, "{arm._0}: wants {wanted}: {output}")
    }
}

[test(description = "a module of the program named like the always-visible module `c_import_root` is refused by daslang, naming both files")]
def test_root_module_name_taken(t : T?) {
    let dir = "out/c_import_root_name"
    mkdir_rec(path_join(dir, "user"))
    fwrite(path_join(dir, "user/c_import_root.das"), "options gen2\nmodule c_import_root public\n\ndef public user_value : int \{\n    return 5\n\}\n")
    let root = path_join(dir, "root.das")
    fwrite(root, "options gen2\noptions stack = 8388608\noptions strict_aliasing = false\n\nrequire ../../c_import/tests/import_unsolid.das\nrequire user/c_import_root\n\n[export]\ndef main \{\n    print(\"\{user_value()\} \{unsolid_sum(3)\}\\n\")\n\}\n")
    let errors = file_errors(root)
    t |> success(find(errors, "several modules with the same name") >= 0 && find(errors, "c_import_root.das") >= 0, errors)
}
