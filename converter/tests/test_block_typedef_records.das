options gen2
// the pipeline parses clang's JSON dump below the test's own frames
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../tiers.das
require ../dumper_c.das
require ../cir.das
require ../dumper_a.das
require ../../frontend/diff.das

//! A record or enum with no tag that a typedef names in a block, the same typedef name naming
//! another one in another function or block, through Dumper C: named as Dumper A names them (`R`,
//! then `R1`, `R2`, the first numbered name the unit does not spell), the C-IR Dumper A's byte for
//! byte, the program what its native build prints under interp, jit, exe and aot.

let FIXTURES = "converter/tests/fixtures"

// the byte diff of Dumper C's and Dumper A's C-IR of `c_path`, or the error of either
def private both_dumpers(c_path : string) : string {
    var tu : CirTu
    var error : string
    dumper_c_tu(c_path, target_lp64_linux(), default_clang(), DumpInputs(), tu, error)
    var d = new Dumper
    dump_tu(*d, c_path, target_lp64_linux(), default_clang(), DumpInputs())
    let listed = !empty(error) ? "C: {error}" : !empty(d.error) ? "A: {d.error}" : cir_diff(write_cir(tu), write_cir(d.tu))
    delete_tu(tu)
    delete_tu(d.tu)
    unsafe {
        delete d
    }
    return listed
}

// fixture `name` converted through Dumper C prints what its native build prints under the four
// tiers; its das text
def private dumper_c_as_native(t : T?; work_root, name : string) : string {
    let c_path = "{FIXTURES}/{name}.c"
    let native = native_run(default_clang(), ["-w", "-O0", "-funsigned-char"], c_path, path_join(work_root, "{name}_native"), 60.0)
    t |> success(native.built && native.rc == 0, native.output)
    let work = path_join(work_root, name)
    let res <- convert(c_path, work, "linux", "", "", "", "", "", "", false, "", "", false, "", "", "c")
    t |> equal(res.error, "")
    return "" if (!res.ok)
    for (tier in ["interp", "jit", "exe", "aot"]) {
        var out : string
        let rc = run_tier(res.das_path, tier, path_join(work, tier), out, CONVERTED_MODULES)
        t |> equal(rc, native.rc, "{name} {tier}: {out}")
        let lines = join([for (ln in split(out, "\n")); ln; where !(ln |> starts_with("[I] "))], "\n")
        t |> equal(lines, native.output, "{name} {tier}")
    }
    return res.das_text
}

[test(description = "an untagged record a typedef names in two functions, sibling and nested blocks, beside a file-scope one, three and more times, between tags of its spelling, beside a user `struct R1`, an identical layout twice, a union, a pointer typedef and a macro's block expanded twice: Dumper C's C-IR Dumper A's byte for byte, each its own das struct, the program what clang 22.1.8 -O0 prints under the four tiers", timeout = 1800)]
def test_block_typedef_records(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_block_typedef_records", dir_error)
    t |> equal(dir_error, "")
    t |> run("the C-IR of Dumper C equals Dumper A's") @(t : T?) {
        for (name in ["block_typedef_records", "block_typedef_forms"]) {
            t |> equal(both_dumpers("{FIXTURES}/{name}.c"), "", name)
        }
    }
    t |> run("two functions' `typedef struct \{...\} R` are `struct R` and `struct R1`") @(t : T?) {
        let text = dumper_c_as_native(t, work_root, "block_typedef_records")
        t |> success(text |> contains("struct R \{") && text |> contains("struct R1 \{"), text)
    }
    t |> run("every probed form through Dumper C") @(t : T?) {
        dumper_c_as_native(t, work_root, "block_typedef_forms")
    }
    t |> run("the records a `.def` included in two functions and blocks defines, through Dumper C") @(t : T?) {
        dumper_c_as_native(t, work_root, "p9_instance_record_blocks")
    }
    rmdir_rec(work_root)
}
