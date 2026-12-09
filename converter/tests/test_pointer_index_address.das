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

//! `&p[i]` of a data pointer is C's `p + i` (`emit.das` `pointer_index_address`): das's pointer
//! index `p[i]` under `addr` is null-checked by the JIT and `-exe` (`docs/probe-findings.md`
//! F100), where C reads no element. gcc-torture pr15296 is the suite's instance. An array's
//! element and the address one past its end keep their spelling.

let FIXTURES = "converter/tests/fixtures"

[test]
def test_pointer_index_address(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_pointer_index_address", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/pointer_index_address.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "1 3 2 2\n4 10 6 10 4\n1\n")
    let res <- convert("{FIXTURES}/pointer_index_address.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    let das_path = res.das_path
    t |> run("the address of a pointer's element is the pointer sum, whatever the pointee, a negative index included") @(t : T?) {
        for (sum in ["return v5 + 0", "return w5 + 0", "var q : int? = p + 3", "*(p + k)", "*(q + -2)", "(rp + 1).y", "invoke(*(fp + 1), 5)", "*(pp[1] + 2)", "var e : int? = a + n"]) {
            t |> equal(text |> contains(sum), true, sum)
        }
        t |> equal(text |> contains("addr(v5[0])"), false, text)
    }
    t |> run("an array's element keeps addr, and the address one past its end the decay plus the length") @(t : T?) {
        for (kept in ["var p : int? = addr(a[0])", "var pp : int ?? = addr(rows[0])", "fixed_array<int?>(addr(m[0][0]), addr(m[1][0]))", "var end : int? = addr(a[0]) + 4"]) {
            t |> equal(text |> contains(kept), true, kept)
        }
    }
    t |> run("the program prints what the native build prints under interp, jit, exe and aot") @(t : T?) {
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(das_path, tier, path_join(work_root, tier), out, CONVERTED_MODULES)
            t |> equal(rc, 0, "{tier}: {out}")
            let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(lines, native.output, tier)
        }
    }
    rmdir_rec(work_root)
}

[test]
def test_address_of_deref(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_address_of_deref", dir_error)
    t |> equal(dir_error, "")
    let native = native_run(default_clang(), ["-w", "-O0"], "{FIXTURES}/address_of_deref.c", path_join(work_root, "native"), 60.0)
    t |> equal(native.built, true, native.output)
    t |> equal(native.output, "1 2 7\n1\n1 5\n5 1\n1 1 1 2\n1 2\n")
    let res <- convert("{FIXTURES}/address_of_deref.c", path_join(work_root, "out"), "linux", "", "")
    t |> equal(res.error, "")
    let text = res.das_text
    let das_path = res.das_path
    t |> run("`&*E` is `E` itself: a pointer, a call, a cast, a function pointer, a stepped pointer, a read pointer, an array's decay") @(t : T?) {
        for (same in ["return p\n", "return address_of_deref__get()", "return reinterpret<r?>(q)", "return f\n", "var t : int? = _t0", "return *pp\n", "var first : int? = addr(a[0])"]) {
            t |> equal(text |> contains(same), true, same)
        }
        t |> equal(text |> contains("addr(*"), false, text)
    }
    t |> run("the program prints what the native build prints under interp, jit, exe and aot") @(t : T?) {
        for (tier in ["interp", "jit", "exe", "aot"]) {
            var out : string
            let rc = run_tier(das_path, tier, path_join(work_root, tier), out, CONVERTED_MODULES)
            t |> equal(rc, 0, "{tier}: {out}")
            let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
            t |> equal(lines, native.output, tier)
        }
    }
    rmdir_rec(work_root)
}
