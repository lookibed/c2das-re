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

// the operations whose NaN result has the sign C defines, as a line's name ends: `<rows>_<operation>`
let KNOWN_NAN_SIGN <- ["neg", "copysign", "fabs"]

// whether word `w` is the bits of a NaN, 16 hex digits a double's or 8 a float's: its exponent bits all
// set, its fraction not zero
def private nan_bits(w : string) : bool {
    let n = length(w)
    return false if (n != 16 && n != 8)
    var bits = 0ul
    var digits = true
    peek_data(w) $(b) {
        for (ch in b) {
            let c = int(ch)
            let d = is_number(c) ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1
            digits = digits && d >= 0
            bits = bits * 16ul + uint64(d >= 0 ? d : 0)
        }
    }
    let exp = n == 16 ? 0x7ff0000000000000ul : 0x7f800000ul
    let frac = n == 16 ? 0x000ffffffffffffful : 0x007ffffful
    return digits && (bits & exp) == exp && (bits & frac) != 0ul
}

// word `w` of an output line with a NaN's sign cleared: its bits' and `-nan`'s
def private nan_word(w : string) : string => w == "-nan" ? "nan" : nan_bits(w) ? "7{slice(w, 1)}" : w

// output line `ln` with the sign of each NaN it prints cleared (`nan_word`): C leaves the sign of a NaN
// result unspecified but where its operation is one of `KNOWN_NAN_SIGN`, whose line stays as is
def private nan_sign_free(ln : string) : string {
    var words <- split(ln, " ")
    let name <- split(words[0], "_")
    return ln if (KNOWN_NAN_SIGN |> has_value(name.back()))
    for (i in range(1, length(words))) {
        words[i] = nan_word(words[i])
    }
    return join(words, " ")
}

// the lines whose NaN result das and the -mlong-double-64 build sign apart, by name, compared through
// `nan_sign_free`: the sign of a NaN result is not held, and fix queue rows 294 and 307 wait for the
// owner's ruling (`ARCHITECTURE_EMITTER_TEXT.md#fp-constant-kept`, `frontend/ARCHITECTURE_EXPRS.md#c-exprs-nan-signs`)
// TEMPORARY: fix queue rows 294 and 307
let NAN_SIGN_ROWS_294_307 <- ["lnan_mulm1"]

// the name output line `ln` begins with
def private line_name(ln : string) : string {
    let at = find(ln, " ")
    return at < 0 ? ln : slice(ln, 0, at)
}

// fixture `name` converted through `dumper` (Dumper A by default) and run on the four tiers against its native build
// (the pinned clang, -O0, `long double` the C-IR's double): each tier prints what it prints but for the lines
// `AOT_NAN_SIGN`, `BACKEND_ZERO_DIV` and `NAN_SIGN_ROWS_294_307` name
def private tiers_native(t : T?; work_root, name : string; dumper : string = "a") {
    let compared : array<string>
    tiers_native_except(t, work_root, name, dumper, compared)
}

// `tiers_native` but for the lines whose first two words, a mode and a row, `skipped` names
def private tiers_native_except(t : T?; work_root, name, dumper : string; skipped : array<string>) {
    let native = native_run(default_clang(), ["-w", "-funsigned-char", "-mlong-double-64", "-lm"], "{FIXTURES}/{name}.c", path_join(work_root, "{name}_native"), 60.0)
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
            var inscope words <- split(w, " ")
            if (length(words) > 1 && skipped |> has_value("{words[0]} {words[1]}")) {
                continue
            }
            let sign_free = NAN_SIGN_ROWS_294_307 |> has_value(line_name(w))
            let line = tier_line(tier, w)
            t |> equal(sign_free ? nan_sign_free(h) : h, sign_free ? nan_sign_free(line) : line, "{name} {dumper} {tier}")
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
    t |> run("a function's long double const scalars and constant aggregates fold as the double they are in each FENV_ROUND direction, a sizeof of the type 8, an inexact one under FENV_ACCESS ON computed at run time as its double twin, a comparison of long double literals under FE_UPWARD folded to a `_Bool` read among them, as the -mlong-double-64 native build on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_long_double")
    }
    t |> run("a const integer local whose initializer clang folds in a FENV_ROUND direction - a conversion of a floating `?:` to unsigned among them - reads as the fold beside its double twin, an inexact one under FENV_ACCESS ON computed at run time, as the -mlong-double-64 native build on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_int_reads")
    }
    t |> run("an integer constant expression with a long double operand - an enumerator, an array bound, a case label - the layout of the type as an array bound and in an expression, and a long double literal under each FENV_ROUND direction, FENV_ACCESS ON or not, are the -mlong-double-64 native build's on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_ld64")
    }
    t |> run("the predefined long double macros held against the type's size - a _Static_assert, __builtin_choose_expr, an enumerator, a static - read as values and tested in an `#if`, and a union chosen by them, are the -mlong-double-64 native build's on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_ld_macros")
        tiers_native(t, work_root, "float_folds_ld_union")
    }
    t |> run("a const enum local whose initializer clang folds in a FENV_ROUND direction reads as the fold, an inexact one under FENV_ACCESS ON computed at run time, as the -mlong-double-64 native build on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_enum_reads")
    }
    t |> run("`a * b - c`, `a * b + c`, `c - a * b` and `x += a * b` round twice, double and float, a const array's element operand among them, as the native build, which never contracts, on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "fp_contract")
    }
    rmdir_rec(work_root)
}

[test]
def test_nan_sign_free(t : T?) {
    t |> run("a NaN prints equal to a NaN of the other sign, by its double or float bits or `-nan`") @(t : T?) {
        t |> equal(nan_sign_free("lnan_mulm1 fff8000000000000"), nan_sign_free("lnan_mulm1 7ff8000000000000"))
        t |> equal(nan_sign_free("f_nan ffc00001 -nan"), "f_nan 7fc00001 nan")
    }
    t |> run("a NaN and a number, two zeros, two infinities of other signs, two NaN payloads and a NaN of a known sign print apart") @(t : T?) {
        t |> success(nan_sign_free("x fff8000000000000") != nan_sign_free("x 3ff0000000000000"))
        t |> success(nan_sign_free("x 8000000000000000") != nan_sign_free("x 0000000000000000"))
        t |> success(nan_sign_free("x fff0000000000000") != nan_sign_free("x 7ff0000000000000"))
        t |> success(nan_sign_free("x ff800000 -inf") != nan_sign_free("x 7f800000 inf"))
        t |> success(nan_sign_free("x 7ff8000000000001") != nan_sign_free("x 7ff8000000000000"))
        t |> success(nan_sign_free("p_neg fff8000000000000 -nan") != nan_sign_free("p_neg 7ff8000000000000 nan"))
    }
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
    t |> run("a zero operand of a float `x + 0.0f`, `0.0f + x`, `0.0f - x`, `x - -0.0f` and a volatile `v += 0.0f`, `v -= -0.0f` gives the zero result C's sign, run-time and literal operands, integer operands past INT64_MAX, at its edges and an offsetof the C-IR spells in hex, which are no zero, a block clang's full instruction selector takes among them; double, compound, long double and control rows, a program global on the variable's name, as natively on the four tiers through both dumpers, `x * -1.0L` of a NaN a NaN of either sign (TEMPORARY fix queue rows 294 and 307)") @(t : T?) {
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

[test]
def test_copysign_quiet_compares(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_copysign_cmp", dir_error)
    t |> equal(dir_error, "")
    t |> run("`__builtin_copysign`, `f` and `l` give the first operand's magnitude the second's sign, a zero's and a NaN's included; the quiet comparisons `__builtin_isgreater`, `isgreaterequal`, `isless`, `islessequal`, `islessgreater` and `isunordered` are 0 or 1 with a NaN operand, run-time and constant operands of each floating type, mixed operands converted; a call of constant operands is clang's fold, a negated NaN's sign and each FENV_ROUND direction its, no inexact one under FENV_ACCESS ON, as natively on the four tiers (Dumper C: `test_float_folds_c.das`)") @(t : T?) {
        tiers_native(t, work_root, "builtin_copysign_cmp")
    }
    t |> run("a copysign or quiet-comparison call clang folds over a `long double` operand is the `double` fold, a negated NaN's sign and each FENV_ROUND direction its, as the -mlong-double-64 native build on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "builtin_copysign_cmp_ld")
    }
    rmdir_rec(work_root)
}

// the conditions fixture's rows clang folds at a site Dumper A leaves to run time: a `switch`'s controlling
// expression, and in a branch a `&&` or `||` right operand folding to its identity, a `?:` condition whose arms
// are not both constants, a nested `switch`'s label in the arm an `if` drops; each differs in the three directed
// modes, `u`, `d` and `z`, and equals native in the others
// TEMPORARY: fix queue row 362 PR 2 step 2 (the switch rows) and step 1b (the branch rows)
let CONDITION_ROWS_362_STEP_2 <- ["sw1", "sw3", "rg2", "q01", "q02", "q03", "q04", "q05", "q06", "q08", "q09", "q10", "q11", "q15", "q17", "q20", "q22", "q25", "q27", "q28", "q30", "q31", "q33", "q36", "q38", "q42", "q44"]
let CONDITION_ROWS_362_STEP_1B <- ["rbr1", "rbr2", "nl6", "ch2", "pa6", "nan5", "j01", "j02", "j09", "j10", "j11"]

// the conditions fixture's lines of rows `rows` in the directed modes, as `tiers_native_except` names them, into `lines`
def private directed_lines(rows : array<string>; var lines : array<string>) {
    lines |> reserve(length(lines) + 3 * length(rows))
    for (row in rows) {
        for (mode in ["u", "d", "z"]) {
            lines |> push("{mode} {row}")
        }
    }
}

// the lists fixture's line of the items the dump pairs to no semantic entry, upward where clang folds
// them: designated items one macro spells out of order, an item a designator path of more than one
// level names
// TEMPORARY: fix queue row 416
let LIST_ROWS_416 <- ["u dl"]

// the constant-context fixture's rows whose case label clang folds past a floating value converted outside
// its integer type (an infinity, past either bound, a 64-bit unsigned bound) and Dumper A's constant-context
// evaluator refuses, as on main, so `__builtin_constant_p` answers 0 where clang answers 1
// TEMPORARY: a new fix queue row, clang's evaluator semantics for a constant context's float-to-integer conversion
let CONSTANT_CONTEXT_ROWS <- ["n c03", "n c04", "n c08", "n c10", "n c12", "n c14", "n c15", "n c16", "n c17", "n c18", "n c19", "n c20", "n c21", "n c22", "n c27", "n c28", "n c31", "n c34", "n s1", "n s4", "n s5", "n s7"]

[test]
def test_condition_folds(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_condition_folds", dir_error)
    t |> equal(dir_error, "")
    t |> run("an if condition, a ?: value's condition and a && or || left operand clang folds in a FENV_ROUND direction - in a loop condition, an initializer, a call argument, through a const aggregate's item - are its fold through Dumper A, a whole loop condition, a value's right operand and every nearest, dynamic and FENV_ACCESS line computed at run time, as natively on the four tiers (TEMPORARY fix queue row 362 PR 2 steps 1b and 2: the switch and branch-right rows' directed lines)") @(t : T?) {
        var skipped : array<string>
        directed_lines(CONDITION_ROWS_362_STEP_2, skipped)
        directed_lines(CONDITION_ROWS_362_STEP_1B, skipped)
        tiers_native_except(t, work_root, "float_folds_conditions", "a", skipped)
    }
    t |> run("a label in the arm a whole if fold drops, a case label included, a signed + - * or unary - past int or long long, / and % of the minimum by -1, a shift by a negative count, past the width, of a negative value or past the sign bit, a NaN or a floating value converted outside its integer type (signed, unsigned, 8 to 64 bits) and an evaluated side effect keep the condition at run time, their defined twins and a label in the taken arm fold, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_conditions_a")
    }
    t |> run("an included header's file-scope FENV_ROUND pragma, the unit's only one (the main file spells none), folds the main file's conditions as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_conditions_hdr")
    }
    t |> run("a condition over a const object whose initializer comes later - an array, a tentative array, a scalar, through a block-scope extern, from a later included header - computes at run time in an external, an extern inline and a used static function, and folds in a static, a static inline, an address-taken static and a function after the initializer, as natively on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_folds_conditions_late")
    }
    t |> run("a fold is a decimal literal of the condition's type in a directed block only: an integer condition and a nearest function's condition keep their spelling") @(t : T?) {
        let paths <- written(work_root, "text", [("text.c", "static const int one = 1;\nint up(void) \{\n#pragma STDC FENV_ROUND FE_UPWARD\n    if (1.0 / 3 * 3 != 1) return 1;\n    if (one + 1 == 2) return 2;\n    return 3;\n\}\nint near(void) \{ if (1.0 / 3 * 3 != 1) return 1; return 3; \}\nint main(void) \{ return up() + near(); \}\n")])
        let res <- convert(paths[0], path_join(work_root, "text_out"), "linux", "", "")
        t |> equal(res.error, "")
        occurs(t, res.das_text, "if (1 != 0)", 1)
        occurs(t, res.das_text, "one + 1 == 2) \{", 1)
        occurs(t, res.das_text, "1.0lf / 3.0lf * 3.0lf != 1.0lf", 1)
    }
    t |> run("a condition clang folds in an initializer list item - a missing field, an array filler, designated items out of order, brace elision, nested and compound literal lists, beside a call - is its fold through Dumper A, as natively on the four tiers (TEMPORARY fix queue row 416: one macro's designated items out of order and a designator path of more than one level compute to nearest)") @(t : T?) {
        tiers_native_except(t, work_root, "float_folds_conditions_lists", "a", LIST_ROWS_416)
    }
    t |> run("a case label's __builtin_constant_p over a NaN or an unsigned value in (-2, -1] converted to an integer type answers 1 as clang's evaluator does, where the condition folds refuse that conversion, as natively on the four tiers (TEMPORARY new fix queue row: a conversion outside the type answers 0)") @(t : T?) {
        tiers_native_except(t, work_root, "float_folds_constant_p_case", "a", CONSTANT_CONTEXT_ROWS)
    }
    rmdir_rec(work_root)
}

[test]
def test_float_h_limits(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_float_h_limits", dir_error)
    t |> equal(dir_error, "")
    t |> run("every <float.h> limit of C11 - FLT_EVAL_METHOD, DECIMAL_DIG, the float, double and long double ones with the TRUE_MIN, DECIMAL_DIG and HAS_SUBNORM additions and C23's NORM_MAX - is the -mlong-double-64 native build's value and type, in a static initializer, an array bound and a _Static_assert too, through both dumpers on the four tiers") @(t : T?) {
        tiers_native(t, work_root, "float_h_limits")
        tiers_native(t, work_root, "float_h_limits", "c")
    }
    rmdir_rec(work_root)
}

[test]
def test_float_builtins(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_float_builtins", dir_error)
    t |> equal(dir_error, "")
    t |> run("`__builtin_inf`, `__builtin_huge_val` and `HUGE_VALF` are the positive infinity of their type, `__builtin_fabs` and `fabsf` / `fabsl` the magnitude, a negative zero's included, and `__builtin_isinf`, `isfinite`, `isnan`, `isnormal` and `signbit` (`f`, `l`) classify a zero, a subnormal, an infinity and a NaN of each floating type, at run time and of constant operands, through both dumpers on the four tiers as the -mlong-double-64 native build") @(t : T?) {
        tiers_native(t, work_root, "builtin_inf_fabs_class")
        tiers_native(t, work_root, "builtin_inf_fabs_class", "c")
    }
    rmdir_rec(work_root)
}
