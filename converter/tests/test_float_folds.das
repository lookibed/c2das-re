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
let AOT_NAN_SIGN <- ["u_nan fff8000000000000 -nan", "a_nan fff8000000000000 -nan", "ap_local fff8000000000000 -nan", "ap_arg fff8000000000000 -nan", "p_sqrt fff8000000000000 -nan", "a_n_ptr fff8000000000000", "x_exc_local fff8000000000000 -nan", "x_fc_except fff8000000000000 -nan", "x_inner_local fff8000000000000 -nan", "x_after_local fff8000000000000 -nan", "x_acc_inner fff8000000000000 -nan", "x_acc_after fff8000000000000 -nan", "x_up_arg fff8000000000000 -nan", "fe_local fff8000000000000 -nan", "fe_arg fff8000000000000 -nan", "s_before fff8000000000000 -nan", "s_after_arg fff8000000000000 -nan", "pl_zsub fff8000000000000", "pl_nzsub fff8000000000000", "pl_m_add fff8000000000000", "pl_f_zsub ffc00000"]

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
    return flipped ? replace(replace(replace(w, "fff8000000000000", "7ff8000000000000"), " ffc00000", " 7fc00000"), " -nan", " nan") : w
}

// fixture `name` converted through Dumper A and run on the four tiers against its native build
// (the pinned clang, -O0): each tier prints what it prints but for the lines `AOT_NAN_SIGN` and
// `BACKEND_ZERO_DIV` name
def private tiers_native(t : T?; work_root, name : string) {
    let native = native_run(default_clang(), ["-w", "-funsigned-char", "-lm"], "{FIXTURES}/{name}.c", path_join(work_root, "{name}_native"), 60.0)
    t |> equal(native.built, true, native.output)
    let res <- convert("{FIXTURES}/{name}.c", path_join(work_root, name), "linux", "", "")
    t |> equal(res.error, "")
    let want <- split(native.output, "\n")
    for (tier in ["interp", "jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(res.das_path, tier, path_join(work_root, "{name}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, "{name} {tier}: {out}")
        var inscope have <- split(program_lines(out), "\n")
        t |> equal(length(have), length(want), "{name} {tier}: {out}")
        for (w, h in want, have) {
            t |> equal(h, tier_line(tier, w), "{name} {tier}")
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

// TEMPORARY: lookibed/daScript#98 and lookibed/daScript#119 - the arms hold the emitter's workaround
[test]
def test_fp_kept_tiers(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_fp_kept", dir_error)
    t |> equal(dir_error, "")
    t |> run("a floating `x * -1`, `-1 * x`, `x / -1`, `-0.0 - x` and float `0.0f - x` of a run-time or folded NaN or signed zero, compound forms among them, keep the operand's bits as natively on the four tiers; controls and integer `* -1` unchanged") @(t : T?) {
        tiers_native(t, work_root, "float_folds_runtime_ops")
    }
    rmdir_rec(work_root)
}

[test]
def test_fp_kept_text(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_fp_kept_text", dir_error)
    t |> equal(dir_error, "")
    t |> run("the constant of a guarded operation is one private module variable however many operations read it; an unguarded floating operation, a double's `0.0 - x`, a `-1` dividend and an integer operation keep their literal") @(t : T?) {
        let paths <- written(work_root, "one", [("one.c", "#include <stdio.h>\ndouble f(double x, double y, int i) \{ return x * -1.0 + y * -1.0 + x * 2.0 + i * -1 + -1.0 / y + (0.0 - x); \}\nint main(void) \{ printf(\"%g\\n\", f(1.0, 2.0, 3)); return 0; \}\n")])
        let res <- convert(paths[0], path_join(work_root, "one_out"), "linux", "", "")
        t |> equal(res.error, "")
        occurs(t, res.das_text, "var private c2das_fp_minus_one : double = -1.0lf\n", 1)
        occurs(t, res.das_text, "c2das_fp_minus_one", 3)
        // a double's `0.0 - x` and a `-1` dividend are no rewrite of das's
        for (kept in ["x * 2.0lf", "i * -1", "-1.0lf / y", "(0.0lf - x)"]) {
            t |> success(res.das_text |> contains(kept), "{kept} in:\n{res.das_text}")
        }
    }
    t |> run("a header macro's def its header's module holds declares the variable its body reads there; the module calling it declares it too, as `[c_macro]` spells the body at the call; the program prints as natively") @(t : T?) {
        let header = "struct flip_rec \{ double v; \};\n#define FLIP(v) ((v) * -1.0)\ndouble other(struct flip_rec *p);\n"
        let paths <- written(work_root, "hosted", [("main.c", "#include <stdio.h>\n#include <string.h>\n#include \"flip.h\"\nint main(void) \{ volatile double z = 0.0; double r = FLIP(z / z); unsigned long long u; memcpy(&u, &r, 8); struct flip_rec q = \{ 2.0 \}; printf(\"%016llx %g\\n\", u, other(&q)); return 0; \}\n"), ("other.c", "#include \"flip.h\"\ndouble other(struct flip_rec *p) \{ return FLIP(p->v); \}\n"), ("flip.h", header)])
        let c_paths <- [paths[0], paths[1]]
        let res <- convert_program(c_paths, path_join(work_root, "hosted_out"), "linux", "", "", "", "", "main", "source")
        t |> equal(res.error, "")
        let out_dir = path_join(work_root, "hosted_out")
        let flip_h = fread(path_join(out_dir, "flip_h.das"))
        t |> success(flip_h |> contains("def FLIP(v) => v * c2das_fp_minus_one\n"), flip_h)
        occurs(t, flip_h, "var private c2das_fp_minus_one : double = -1.0lf\n", 1)
        for (rel in ["main.das", "other.das"]) {
            occurs(t, fread(path_join(out_dir, rel)), "var private c2das_fp_minus_one : double = -1.0lf\n", 1)
        }
        let no_args : array<string>
        let native = native_run(default_clang(), ["-w", "-funsigned-char", "-lm"], c_paths, path_join(work_root, "hosted_native"), 60.0, no_args)
        var out : string
        t |> equal(run_tier(res.das_path, "interp", path_join(work_root, "hosted_interp"), out, CONVERTED_MODULES), 0, out)
        t |> equal(program_lines(out), native.output)
    }
    rmdir_rec(work_root)
}
