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

//! A floating expression in a function holds the value the pinned clang's -O0 build gives it
//! through Dumper A on every tier: an invalid operation of constant operands outside constrained
//! floating point is the positive NaN clang folds it to, a `const` scalar and a constant aggregate
//! under `#pragma STDC FENV_ROUND` are clang's fold in the pragma's mode, and everything else, a
//! `FENV_ACCESS` block's operations among them, computes at run time
//! (`ARCHITECTURE_DUMPER_FOLDS.md#local-folds`).

let FIXTURES = "converter/tests/fixtures"

// the lines of a tier's output a daslang defect parts from the native build on the AOT tier alone:
// a negative NaN das folds to a constant is written `NAN`, the positive one
// TEMPORARY: lookibed/daScript#115
let AOT_NAN_SIGN <- ["u_nan fff8000000000000 -nan", "a_nan fff8000000000000 -nan", "ap_local fff8000000000000 -nan", "ap_arg fff8000000000000 -nan", "p_sqrt fff8000000000000 -nan", "a_n_ptr fff8000000000000", "x_exc_local fff8000000000000 -nan", "x_fc_except fff8000000000000 -nan", "x_inner_local fff8000000000000 -nan", "x_after_local fff8000000000000 -nan", "x_acc_inner fff8000000000000 -nan", "x_acc_after fff8000000000000 -nan", "x_up_arg fff8000000000000 -nan", "fe_local fff8000000000000 -nan", "fe_arg fff8000000000000 -nan", "s_before fff8000000000000 -nan", "s_after_arg fff8000000000000 -nan"]

// the lines of a tier's output a daslang defect parts from the native build on the AOT tier, each as
// `<tier> <line>`: the C++ compiler folds a run-time division of two zeros it sees through an inlined
// argument to the positive NaN where the hardware's division gives the negative one
// TEMPORARY: queue row 276 (a daslang defect)
let BACKEND_ZERO_DIV <- ["aot ad_nonconst fff8000000000000"]

// `out` without the log's `[I] ` lines
def private program_lines(out : string) : string => join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")

// native output line `w` as `tier` prints it: the positive NaN where a daslang defect the two lists
// name flips the sign
def private tier_line(tier, w : string) : string {
    // TEMPORARY: lookibed/daScript#115 and queue row 276 - each flips to `w` when its defect is fixed
    let flipped = (tier == "aot" && AOT_NAN_SIGN |> has_value(w)) || BACKEND_ZERO_DIV |> has_value("{tier} {w}")
    return flipped ? replace(replace(w, "fff8000000000000", "7ff8000000000000"), " -nan", " nan") : w
}

// fixture `name` converted through `dumper` (Dumper A by default) and run on the four tiers against its native build
// (the pinned clang, -O0): each tier prints what it prints but for the lines `AOT_NAN_SIGN` and
// `BACKEND_ZERO_DIV` name
def private tiers_native(t : T?; work_root, name : string; dumper : string = "a") {
    let native = native_run(default_clang(), ["-w", "-funsigned-char", "-lm"], "{FIXTURES}/{name}.c", path_join(work_root, "{name}_native"), 60.0)
    t |> equal(native.built, true, native.output)
    let res <- convert("{FIXTURES}/{name}.c", path_join(work_root, "{name}_{dumper}"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
    t |> equal(res.error, "")
    let want <- split(native.output, "\n")
    for (tier in ["interp", "jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(res.das_path, tier, path_join(work_root, "{name}_{dumper}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, "{name} {dumper} {tier}: {out}")
        var inscope have <- split(program_lines(out), "\n")
        t |> equal(length(have), length(want), "{name} {dumper} {tier}: {out}")
        for (w, h in want, have) {
            t |> equal(h, tier_line(tier, w), "{name} {dumper} {tier}")
        }
    }
}

[test]
def test_float_folds(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_float_folds", dir_error)
    t |> equal(dir_error, "")
    t |> run("an invalid operation of constants is clang's positive NaN outside constrained blocks; a const scalar and a constant aggregate under FENV_ROUND are clang's fold; the rest computes at run time, FENV_ACCESS blocks included, as natively on the four tiers (aot's negative NaN constants: TEMPORARY lookibed/daScript#115)") @(t : T?) {
        tiers_native(t, work_root, "float_folds")
    }
    t |> run("an operation of a constant NaN operand is that operand, the left one first, its sign kept, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_nan_operands")
    }
    t |> run("a const scalar's storage holds its initializer's run-time value and only its direct reads are clang's fold, an initializer with a side effect none; a constant aggregate holds the fold in memory, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_reads")
    }
    t |> run("a function is constrained whole: a FENV_ROUND or FENV_ACCESS block anywhere in it, an inner FE_TONEAREST block, exceptions(strict) and float_control(except, on) leave its invalid operations to run time, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_pragma")
        tiers_native(t, work_root, "float_folds_fileexc")
        tiers_native(t, work_root, "float_folds_fnscope")
    }
    t |> run("an operation of direct reads of a const local clang folds is clang's fold, the positive NaN of an invalid one; a volatile const and a non-constant operand compute at run time, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_const_reads")
    }
    t |> run("a run-time division of two zeros, an argument's product, among the const-read forms is the hardware's negative NaN as natively on the four tiers (aot folds it in this program to the positive one: TEMPORARY queue row 276)") @(t : T?) {
        tiers_native(t, work_root, "float_folds_arg_div")
    }
    t |> run("an operand clang does not evaluate holds no side effect: a sizeof or _Alignof operand, the untaken arm of a constant ?:, a decided && or ||; an evaluated call and a discarded operand that does not fold block the fold, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_uneval")
    }
    t |> run("an aggregate or a const scalar initialized by a compound literal of constants holds clang's fold; a compound literal assigned, passed, addressed or read by member computes at run time, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_cliteral")
    }
    t |> run("a constant aggregate with designators, implicit zero fill, a 1000-item array, string, function and static addresses and a null pointer among its items holds clang's fold; the address of a local leaves it to run time, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_designated")
    }
    t |> run("const integer locals of conversions and shifts clang folds, a `_Bool` from a floating constant among them in a unit spelling FENV_ROUND, convert and read as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_int")
    }
    rmdir_rec(work_root)
}

// the text occurs `n` times in `text`
def private occurs(t : T?; text, needle : string; n : int) {
    t |> equal(length(split(text, needle)) - 1, n, "`{needle}` {n} times in:\n{text}")
}

// `files` (name, text pairs) written into the work root's `dir`: their paths, in order
def private written(work_root, dir : string; files : array<tuple<string; string>>) : array<string> {
    let at = path_join(work_root, dir)
    mkdir_rec(at)
    var paths : array<string>
    paths |> reserve(length(files))
    for (f in files) {
        fwrite(path_join(at, f._0), f._1)
        paths |> push(path_join(at, f._0))
    }
    return <- paths
}

// TEMPORARY: lookibed/daScript#98 - the arms hold the emitter's workaround
[test]
def test_fp_kept_tiers(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_fp_kept", dir_error)
    t |> equal(dir_error, "")
    t |> run("a zero operand of a float `x + 0.0f`, `0.0f + x`, `0.0f - x`, `x - -0.0f` and a volatile `v += 0.0f`, `v -= -0.0f` gives the zero result C's sign, run-time and literal operands, integer operands past INT64_MAX, at its edges and an offsetof the C-IR spells in hex, which are no zero, a block clang's full instruction selector takes among them; double, compound, long double and control rows, a program global on the variable's name, as natively on the four tiers through both dumpers") @(t : T?) {
        for (dumper in ["a", "c"]) {
            tiers_native(t, work_root, "float_folds_zero_ops", dumper)
        }
    }
    rmdir_rec(work_root)
}

[test]
def test_fp_kept_text(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_fp_kept_text", dir_error)
    t |> equal(dir_error, "")
    t |> run("the zero of a guarded operation is one private module variable however many operations read it, on a name a program global leaves free; an unguarded float operation, a double sum and an integer one keep their literal") @(t : T?) {
        let paths <- written(work_root, "one", [("one.c", "#include <stdio.h>\nfloat c2das_fp_zero_f = 1.0f;\nfloat f(float x, float y, double d, int i) \{ return (x + 0.0f) + (y + 0.0f) + (x - 0.0f) + (float)(d + 0.0) + (float)(i + 0) + c2das_fp_zero_f; \}\nint main(void) \{ printf(\"%g\\n\", f(1.0f, 2.0f, 3.0, 4)); return 0; \}\n")])
        let res <- convert(paths[0], path_join(work_root, "one_out"), "linux", "", "")
        t |> equal(res.error, "")
        occurs(t, res.das_text, "var private c2das_fp_zero_f1 : float = 0.0f\n", 1)
        occurs(t, res.das_text, "c2das_fp_zero_f1", 3)
        for (kept in ["x - 0f", "d + 0.0lf", "i + 0"]) {
            t |> success(res.das_text |> contains(kept), "{kept} in:\n{res.das_text}")
        }
    }
    t |> run("an integer operand past INT64_MAX or a nonzero offsetof (hex in the C-IR) in a float sum keeps its literal; an integer zero converts to +0.0 as `0.0f` does and takes the variable") @(t : T?) {
        let paths <- written(work_root, "ints", [("ints.c", "struct Z \{ char c; char d[4]; \};\nfloat f(float x) \{ return x + 18446744073709551615ull; \}\nfloat g(float x) \{ return x + __builtin_offsetof(struct Z, d[1]); \}\nfloat h(float x) \{ return x + 0; \}\nint main(void) \{ return (int)(f(1.0f) + g(1.0f) + h(1.0f)); \}\n")])
        let res <- convert(paths[0], path_join(work_root, "ints_out"), "linux", "", "")
        t |> equal(res.error, "")
        occurs(t, res.das_text, "var private c2das_fp_zero_f : float = 0.0f\n", 1)
        occurs(t, res.das_text, "c2das_fp_zero_f", 2)
        t |> success(res.das_text |> contains("x + float(18446744073709551615ul)"), res.das_text)
    }
    t |> run("a header macro's def its header's module holds declares the variable its body reads there; the module calling it declares it too, as `[c_macro]` spells the body at the call; the program prints as natively on the four tiers") @(t : T?) {
        let header = "struct zadd_rec \{ float v; \};\n#define ZADD(v) ((v) + 0.0f)\nfloat other(struct zadd_rec *p);\n"
        let paths <- written(work_root, "hosted", [("main.c", "#include <stdio.h>\n#include <string.h>\n#include \"zadd.h\"\nint main(void) \{ volatile float z = 0.0f; float r = ZADD(-z); unsigned u; memcpy(&u, &r, 4); struct zadd_rec q = \{ -0.0f \}; float s = other(&q); unsigned w; memcpy(&w, &s, 4); printf(\"%08x %08x\\n\", u, w); return 0; \}\n"), ("other.c", "#include \"zadd.h\"\nfloat other(struct zadd_rec *p) \{ return ZADD(p->v); \}\n"), ("zadd.h", header)])
        let c_paths <- [paths[0], paths[1]]
        let res <- convert_program(c_paths, path_join(work_root, "hosted_out"), "linux", "", "", "", "", "main", "source")
        t |> equal(res.error, "")
        let out_dir = path_join(work_root, "hosted_out")
        let zadd_h = fread(path_join(out_dir, "zadd_h.das"))
        t |> success(zadd_h |> contains("def ZADD(v) => v + c2das_fp_zero_f\n"), zadd_h)
        occurs(t, zadd_h, "var private c2das_fp_zero_f : float = 0.0f\n", 1)
        for (rel in ["main.das", "other.das"]) {
            occurs(t, fread(path_join(out_dir, rel)), "var private c2das_fp_zero_f : float = 0.0f\n", 1)
        }
        let no_args : array<string>
        let native = native_run(default_clang(), ["-w", "-funsigned-char", "-lm"], c_paths, path_join(work_root, "hosted_native"), 60.0, no_args)
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            t |> equal(run_tier(res.das_path, tier, path_join(work_root, "hosted_{tier}"), out, CONVERTED_MODULES), 0, out)
            t |> equal(program_lines(out), native.output, tier)
        }
    }
    rmdir_rec(work_root)
}
