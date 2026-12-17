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

//! Every `int_lit` value both dumpers fold - an `offsetof` member path in each reader of the value
//! text, a saturated static, a wide shift, a `const` local's fold, a `_Bool` and an unsigned enum
//! under `FE_UPWARD` - is decimal text (docs/c-ir-spec.md:137), and the converted program prints
//! what the pinned clang's -O0 build prints on the four tiers through Dumper A and Dumper C (row 269).

let FIXTURES = "converter/tests/fixtures"

// `out` without the log's `[I] ` lines
def private program_lines(out : string) : string => join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")

// fixture `name` converted through `dumper` and run on the four tiers against its native build
def private tiers_native(t : T?; work_root, name, dumper : string) {
    let native = native_run(default_clang(), ["-w", "-funsigned-char"], "{FIXTURES}/{name}.c", path_join(work_root, "{name}_native"), 60.0)
    t |> equal(native.built, true, native.output)
    let res <- convert("{FIXTURES}/{name}.c", path_join(work_root, "{name}_{dumper}"), "linux", "", "", dumper = dumper)
    t |> equal(res.error, "", "{name} {dumper}")
    return if (!empty(res.error))
    let want = program_lines(native.output)
    for (tier in ["interp", "jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(res.das_path, tier, path_join(work_root, "{name}_{dumper}_{tier}"), out, CONVERTED_MODULES)
        t |> equal(rc, 0, "{name} {dumper} {tier}: {out}")
        t |> equal(program_lines(out), want, "{name} {dumper} {tier}")
    }
}

[test(description = "offsetof member paths in every reader of an int_lit's value text, and folded values of unsigned types - saturated, wide shifts, a const _Bool local, unsigned int, long and long long extremes under FE_UPWARD - print as natively on the four tiers through Dumper A and Dumper C", timeout = 1800)]
def test_int_lit_spellings(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_int_lit_spellings", dir_error)
    t |> equal(dir_error, "")
    for (name in ["int_lit_offsetof", "int_lit_folds"]) {
        for (dumper in ["a", "c"]) {
            tiers_native(t, work_root, name, dumper)
        }
    }
    rmdir_rec(work_root)
}

[test(description = "a static _Bool clang folds under FE_UPWARD to 0 and 1 is false and true through Dumper C, the reads of const unsigned locals clang folds under FE_UPWARD are their folds through Dumper C, and an unsigned enum's static folded past INT_MAX is its value through Dumper A, on the four tiers, as natively", timeout = 900)]
def test_int_lit_one_dumper(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_int_lit_one_dumper", dir_error)
    t |> equal(dir_error, "")
    // Dumper A refuses the `_Bool` static: a fold it pairs with no node of clang's
    tiers_native(t, work_root, "int_lit_bool_static", "c")
    // Dumper A reads the const locals' storage, the value das computes to nearest: a fix queue row of
    // its own
    tiers_native(t, work_root, "int_lit_read_folds", "c")
    // Dumper C writes the enum's fold as an `int_lit` of the enum type, `U(3000000000)` in das, which
    // does not compile
    tiers_native(t, work_root, "int_lit_enum_fold", "a")
    rmdir_rec(work_root)
}
