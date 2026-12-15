options gen2
// the pipeline parses clang's JSON dump below the test's own frames
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../tiers.das
require ../dumper_a.das
require ../../frontend/diff.das

//! An object of static storage whose `aligned` - its own, an `aligned` typedef's, an array of one -
//! asks 8 or 16 is placed so by das on every tier (`converter/ARCHITECTURE_OBJECT_ALIGNMENT.md`), so
//! both dumpers convert it with the same C-IR and the program prints the native build's addresses;
//! so is a compound literal outside a function, and an automatic one or a parameter at its type's
//! own alignment, and an object whose type a `typeof` of an `aligned` typedef names.

let FIXTURE = "converter/tests/fixtures/aligned_objects.c"

[test(description = "file-scope objects, a file-scope `static`, a `_Thread_local`, block statics and an array of an aligned typedef, aligned 8 or 16 by their own `aligned` or an `aligned` typedef's (a bare one's 16 too), with their addresses taken, convert through Dumper A and Dumper C to the same C-IR, and every address modulo its alignment is the native build's 0 under interp, jit, exe and aot; block compound literals of those typedefs read only as values (an initializer, a call's argument, an operand) literals read through a subscript or an arrow, literals of 32 and 64 under `sizeof` and `typeof` at file and block scope, addressed or decayed there too (nested too), which place no object, convert and print the native values (row292 fixture aligned_objects; clang 22.1.8 native)", timeout = 3600)]
def test_aligned_objects(t : T?) {
    converts_to_native(t, FIXTURE, 13)
}

[test(description = "compound literals outside a function aligned 8 or 16 by an `aligned` typedef, an array one among them, a block's compound literal and parameters of a definition at their type's own alignment (typedef and own `aligned`), and objects whose type a `typeof` of an `aligned` typedef names - by name, a dereference, an expression, a typedef of the `typeof`, file scope, `static` and a block's `static`, and a cast, a call, a comma, a conditional, a subscript, an assignment, a cast to a pointer to a `typeof`, a block's cast, unary `+`, an increment, a sum, a shift, a sum and a conditional over typedefs of a typedef - at 8 or 16, and ones whose `typeof` expression converts to `int` (alignment 4, no typedef: a sum with 0, a cast to int, `!`, `==`, an int shifted), with their addresses taken, convert through Dumper A and Dumper C to the same C-IR, and every address modulo its alignment is the native build's 0 under interp, jit, exe and aot; block compound literals of those typedefs read only as values (an initializer, a call's argument, an operand) literals read through a subscript or an arrow, literals of 32 and 64 under `sizeof` and `typeof` at file and block scope, addressed or decayed there too (nested too), which place no object, convert and print the native values (row302-312 probe conv.c, row316 ok8 and ok16; clang 22.1.8 native)", timeout = 3600)]
def test_aligned_literals_params(t : T?) {
    converts_to_native(t, "converter/tests/fixtures/aligned_literals_params.c", 36)
}

// `fixture` converts through both dumpers to one C-IR and prints, on every tier, what its native build
// prints: `rows` lines each ending in eight zeros
def private converts_to_native(t : T?; fixture : string; rows : int) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_aligned_objects", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-O0", "-w", "-funsigned-char"], fixture, path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(length([for (ln in split(native.output, "\n")); ln; where ends_with(ln, ": 0 0 0 0 0 0 0 0")]), rows, native.output)
    var cirs : array<string>
    cirs |> reserve(2)
    for (dumper in ["a", "c"]) {
        let res <- convert(fixture, path_join(work_root, dumper), "linux", "", "", dumper = dumper)
        t |> equal(res.error, "", dumper)
        cirs |> push(res.cir_text)
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(res.das_path, tier, path_join(work_root, "{dumper}_{tier}"), out, CONVERTED_MODULES)
            t |> equal(rc, 0, "{dumper} {tier}: {out}")
            let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(lines, native.output, "{dumper} {tier}")
        }
    }
    t |> equal(cir_diff(cirs[1], cirs[0]), "")
    rmdir_rec(work_root)
}
