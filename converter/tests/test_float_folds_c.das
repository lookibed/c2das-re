options gen2
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../tiers.das
require ../dumper_a.das

//! A floating expression in a function holds the value the pinned clang's -O0 build gives it
//! through Dumper C on every tier: a `const` scalar's storage holds its initializer's run-time value
//! and its direct reads are clang's fold, a constant aggregate holds the fold in memory, an
//! initializer with a side effect computes at run time, a function is constrained as a whole, and
//! under `FENV_ACCESS ON` an inexact operation is no fold (`frontend/ARCHITECTURE_EXPRS.md`
//! sections 116 and 117); a NaN result's sign is the exception the lists below name (section 118).
//! The fixtures are Dumper A's (`test_float_folds.das`).

let FIXTURES = "converter/tests/fixtures"

// the lines of a tier's output a daslang defect parts from the native build on the AOT tier alone:
// a negative NaN das folds to a constant is written `NAN`, the positive one
// TEMPORARY: lookibed/daScript#115
let AOT_NAN_SIGN <- ["u_nan fff8000000000000 -nan", "a_nan fff8000000000000 -nan", "ap_local fff8000000000000 -nan", "ap_arg fff8000000000000 -nan", "p_sqrt fff8000000000000 -nan", "a_n_ptr fff8000000000000", "x_exc_local fff8000000000000 -nan", "x_fc_except fff8000000000000 -nan", "x_inner_local fff8000000000000 -nan", "x_after_local fff8000000000000 -nan", "x_acc_inner fff8000000000000 -nan", "x_acc_after fff8000000000000 -nan", "x_up_arg fff8000000000000 -nan", "fe_local fff8000000000000 -nan", "fe_arg fff8000000000000 -nan", "s_before fff8000000000000 -nan", "s_after_arg fff8000000000000 -nan",
    // Dumper C writes these negative NaN folds as das expressions (frontend section 118), which das folds to a constant
    "p_neg fff8000000000000 -nan", "nm_mul fff8000000000000", "nm_rmul fff8000000000000", "nm_div fff8000000000000", "nm_rdiv fff8000000000000", "nm_add fff8000000000000", "nm_radd fff8000000000000", "nm_sub fff8000000000000", "nm_rsub fff8000000000000", "nn_mul fff8000000000000", "nn_add fff8000000000000", "sg_zn fff8000000000000",
    // a copysign call of constants and a fold of one, which das folds to the negative NaN
    "c_d_nan_neg_copysign fff8000000000000", "k_fnan_neg ffc00000", "k_lnan_neg fff8000000000000"]

// the lines Dumper C prints apart from the native build on every tier, a NaN fold kept as
// `-(0.0 / 0.0)` (frontend section 118): a constrained function's const NaN local holds clang's
// positive NaN where the native storage holds the run-time negative one; differs, waits for fix queue
// row 307 (a NaN result's sign)
let NAN_FOLD_ROW307 <- ["a_n_ptr fff8000000000000"]

// native output line `w` as `tier` prints it: the positive NaN where a list above names it
def private tier_line(tier, w : string) : string {
    // TEMPORARY: lookibed/daScript#115 (aot) - flips to `w` when daslang writes a NaN by its bits
    let flipped = NAN_FOLD_ROW307 |> has_value(w) || (tier == "aot" && AOT_NAN_SIGN |> has_value(w))
    return flipped ? replace(replace(replace(w, "fff8000000000000", "7ff8000000000000"), "ffc00000", "7fc00000"), " -nan", " nan") : w
}

// `out` without the log's `[I] ` lines
def private program_lines(out : string) : string => join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")

// fixture `name` converted through `dumper`, Dumper C unless named, and run on the four tiers
// against its native build (the pinned clang, -O0): each tier prints what it prints but for the
// lines `tier_line` flips
def private tiers_native(t : T?; work_root, name : string; dumper : string = "c") {
    let native = native_run(default_clang(), ["-w", "-funsigned-char", "-mlong-double-64", "-lm"], "{FIXTURES}/{name}.c", path_join(work_root, "{name}_native"), 60.0)
    t |> equal(native.built, true, native.output)
    let res <- convert("{FIXTURES}/{name}.c", path_join(work_root, "{name}_{dumper}"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", dumper)
    t |> equal(res.error, "")
    let want <- split(native.output, "\n")
    for (tier in ["interp", "jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(res.das_path, tier, path_join(work_root, "{name}_{dumper}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, "{name} {tier}: {out}")
        var inscope have <- split(program_lines(out), "\n")
        t |> equal(length(have), length(want), "{name} {tier}: {out}")
        for (w, h in want, have) {
            t |> equal(h, tier_line(tier, w), "{name} {tier}")
        }
    }
}

[test]
def test_float_folds_c(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_float_folds_c", dir_error)
    t |> equal(dir_error, "")
    t |> run("a const scalar under FENV_ROUND holds its run-time value and reads as clang's fold, a long double one and FENV_ACCESS's inexact operations are no fold, a constant aggregate holds the fold, as natively on the four tiers (aot's negative NaN constants: TEMPORARY lookibed/daScript#115)") @(t : T?) {
        tiers_native(t, work_root, "float_folds")
    }
    t |> run("an operation of a constant NaN operand computes on the NaN fold's `-(0.0 / 0.0)`, as natively on interp, jit and exe (aot's negative NaN constants: TEMPORARY lookibed/daScript#115)") @(t : T?) {
        tiers_native(t, work_root, "float_nan_operands")
    }
    t |> run("a const scalar's storage holds its initializer's run-time value and only its direct reads are clang's fold, an initializer with a side effect none; a constant aggregate holds the fold in memory, as natively on the four tiers but a NaN const's storage (waits for fix queue row 307)") @(t : T?) {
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
    t |> run("an operand clang does not evaluate holds no side effect: a sizeof or _Alignof operand, the untaken arm of a constant ?:, a decided && or ||; an evaluated call and a discarded operand that does not fold block the fold, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_uneval")
    }
    t |> run("a comparison, `!`, `&&` and `||` with a floating operand, a ?: condition and a conversion to _Bool of float, double and long double constants fold with the operands rounded in each FENV_ROUND direction, in const locals and statics, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_cmp")
    }
    t |> run("an aggregate or a const scalar initialized by a compound literal of constants holds clang's fold; a compound literal assigned, passed, addressed or read by member computes at run time, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_cliteral")
    }
    t |> run("a constant aggregate with designators, implicit zero fill, a 1000-item array, string, function and static addresses and a null pointer among its items holds clang's fold; the address of a local leaves it to run time, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_designated")
    }
    t |> run("a const scalar or a constant aggregate's item read from a compound literal - the literal, its member by designator, its union's member, its element - or after a comma's discarded constant reads as clang's fold, its storage the run-time value; a comma after a variable and a plain scalar compute at run time, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_cliteral_reads")
    }
    t |> run("const integer locals of conversions and shifts clang folds, a `_Bool` from a floating constant among them in a unit spelling FENV_ROUND, convert and read as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_int")
    }
    t |> run("a function's long double const scalars and constant aggregates fold as the double they are in each FENV_ROUND direction, a sizeof of the type 8, an inexact one under FENV_ACCESS ON computed at run time, one whose truth a comparison or `!` tests among them, as the -mlong-double-64 native build on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_long_double")
    }
    t |> run("`__builtin_copysign`, `f` and `l` give the first operand's magnitude the second's sign, a zero's and a NaN's included; the quiet comparisons `__builtin_isgreater` to `__builtin_isunordered` are 0 or 1 with a NaN operand, mixed operands converted; a call of constant operands is clang's fold, a negated NaN's sign and each FENV_ROUND direction its, `long double` ones included, no inexact one under FENV_ACCESS ON, as natively on the four tiers (aot's negative NaN constants: TEMPORARY lookibed/daScript#115)") @(t : T?) {
        tiers_native(t, work_root, "builtin_copysign_cmp")
        tiers_native(t, work_root, "builtin_copysign_cmp_ld")
    }
    t |> run("a const integer local whose initializer clang folds in a FENV_ROUND direction - a conversion of a floating `?:` to unsigned among them - reads as the fold beside its double twin, an inexact one under FENV_ACCESS ON computed at run time, as the -mlong-double-64 native build on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_int_reads")
    }
    t |> run("long double's sizeof, its _Alignof and GNU __alignof__ of the type, a variable, an expression, an array and a typedef, and a struct's and a union's alignment, size, member offset and values equal its double twin's, as the -mlong-double-64 native build on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "long_double_align")
    }
    t |> run("an integer constant expression with a long double operand - an enumerator, an array bound, a case label - the layout of the type as an array bound and in an expression, and a long double literal under each FENV_ROUND direction, FENV_ACCESS ON or not, are the -mlong-double-64 native build's on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_ld64")
    }
    t |> run("the predefined long double macros held against the type's size - a _Static_assert, __builtin_choose_expr, an enumerator, a static - read as values and tested in an `#if` are the -mlong-double-64 native build's on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_ld_macros")
    }
    t |> run("a union holding a long double, chosen by the predefined macros, lays out, reads and writes as the -mlong-double-64 native build on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_ld_union")
    }
    t |> run("an integer condition clang folds in the FENV_ROUND direction - an if's or a switch's whole, a ?: value's, the left operand of && and ||, a right one in a branch folding to its identity - takes the folded path - a switch's where clang cuts its body to the reached statements, with a break in a skipped case, a loop or nested switch in the taken one, fall-through, a default, no label at all; an if's past a case or default of a switch nested in the dropped arm; a while, do or for condition, a ! value, a floating condition, a label in the dropped arm, a switch whose taken case holds a break under an if, skips a declaration, falls out past one, or meets a label after its break, a side effect, FENV_ACCESS ON and FE_DYNAMIC, a member read through a pointer to a union whose object the evaluator does not know leave it to run time, to nearest, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_conditions")
    }
    t |> run("a file-scope array bound reading a volatile member of a const struct is refused as clang refuses it: a volatile read is no constant") @(t : T?) {
        let res <- convert("{FIXTURES}/float_folds_volatile_bound.c", path_join(work_root, "float_folds_volatile_bound"), "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
        t |> success(find(res.error, "float_folds_volatile_bound.c:4:13: variable length array declaration not allowed at file scope") >= 0, res.error)
    }
    t |> run("`a * b - c`, `a * b + c`, `c - a * b` and `x += a * b` round twice, double and float, a const array's element operand among them, as the native build, which never contracts, on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "fp_contract")
    }
    t |> run("the offset idiom through a null or integer pointer - a member, nested, an element, a union's, after a bit-field, cast to each integer type, by difference, as a truth value, compared - in file-scope array sizes, a typedef, conditions and run-time expressions is the member's offset, beside offsetof, through both dumpers as natively on the four tiers (fix queue row 421)") @(t : T?) {
        tiers_native(t, work_root, "null_member_offsets")
        tiers_native(t, work_root, "null_member_offsets", "a")
    }
    rmdir_rec(work_root)
}
