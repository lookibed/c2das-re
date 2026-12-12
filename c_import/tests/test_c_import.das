options gen2

require dastest/testing_boost public
require dastest/testing_support
require strings
require daslib/fio
require daslib/strings_boost
require daslib/ast
require daslib/rtti
require ../c_import.das
require ../../converter/tiers.das
require import_sample
require import_defines
require import_pair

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
def private module_errors(name, imports : string) : string {
    let path = "c_import/tests/{name}.das"
    var errors = ""
    var inscope access <- make_file_access("")
    set_file_source(access, path, "options gen2\nmodule {name} public\nrequire ../c_import.das\n{imports}")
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

[test(description = "a require the converted text names that c_import does not load is reported; the loaded ones are not")]
def test_unloaded_requires(t : T?) {
    let missing <- c_import_unloaded("require crt\nrequire c_runtime/printf\nrequire c_runtime/c_jit_build\n")
    t |> equal(join(missing, ","), "c_runtime/c_jit_build")
}

[test(description = "C_IMPORT_REQUIRES names exactly the crt and c_runtime modules c_import.das requires")]
def test_requires_list(t : T?) {
    let required <- [for (line in split(fread("c_import/c_import.das"), "\n")); slice(line, length("require ")); where line == "require crt" || starts_with(line, "require c_runtime/")]
    t |> equal(join(required, ","), join(C_IMPORT_REQUIRES, ","))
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
    t |> success(find(twice, "c_import: one import per module: c_import/tests/refuse_twice.das imports at line 4 already; name every C file in that one body, which links them as one program") >= 0, twice)
}

[test(description = "a c-testsuite file imported into a program with its own `main` prints the expected output and exits 0 on the interpreter, the JIT and the exe tiers", timeout = 1200)]
def test_testsuite_tiers(t : T?) {
    let c_file = "suites/c_testsuite/fetch/c-testsuite/tests/single-exec/00170.c"
    if (!fexist(c_file)) {
        t |> failure("{c_file} is missing: run suites/c_testsuite/fetch.sh")
        return
    }
    let expected = fread(c_file + ".expected")
    for (tier in ["interp", "jit", "exe"]) {
        t |> run(tier) @(t : T?) {
            var output : string
            let rc = run_tier("c_import/tests/testsuite_program.das", tier, path_join(test_temp_dir(), "tiers_{tier}"), output, TIER_MODULES, 600.0)
            t |> equal(rc, 0, output)
            t |> success(find(output, expected) >= 0, output)
        }
    }
}
