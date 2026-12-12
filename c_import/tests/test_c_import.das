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
require ../../converter/emit.das
require import_sample
require import_defines
require import_pair
require import_math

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

[test(description = "a C file calling <math.h> functions imports, and they return what the C library returns")]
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
    t |> success(find(twice, "c_import: one import per module: c_import/tests/refuse_twice.das imports at line 4 already; name every C file in that one body, which links them as one program") >= 0, twice)
    let linked = import_errors("refuse_link", "sample.c sample.c")
    t |> success(find(linked, "c_import: link: ") >= 0 && find(linked, "share the stem `sample`") >= 0, linked)
    let emitted = import_errors("refuse_emitter", "emitter_refused.c")
    t |> success(find(emitted, "c_import: emitter: ") >= 0 && find(emitted, "not_defined_here") >= 0, emitted)
}

[test(description = "a C file named by an absolute path imports")]
def test_absolute_path(t : T?) {
    t |> equal(import_errors("absolute_path", get_full_file_name("c_import/tests/pair_b.c")), "")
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
    fwrite(path_join(dir, "hdr_mod.das"), "options gen2\n\nmodule hdr_mod public\n\nrequire ../../c_import/c_import.das\n\n%c_import~ hdr.c %%\n")
    fwrite(path_join(dir, "root.das"), "options gen2\n\nrequire hdr_mod\n\n[export]\ndef main \{\n    print(\"value=\{value()\}\\n\")\n\}\n")
    let first = cached_run(dir)
    t |> success(find(first, "value=1") >= 0, first)
    fwrite(path_join(dir, "hdr.h"), "#define VALUE 2\n")
    let second = cached_run(dir)
    t |> success(find(second, "value=2") >= 0, second)
}
