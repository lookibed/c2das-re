options gen2
// the pipeline parses clang's JSON dump below the test's own frames
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require ../pipeline.das
require ../cir.das
require ../../frontend/diff.das

//! An initializer list of a flexible array member (a GNU extension) is the array its items
//! complete, as clang types it (`struct S[2]`), never the member's incomplete type: both dumpers
//! write the same C-IR for c-testsuite 00216's `gw` and its neighbours, and the emitter refuses the
//! initializer by name through either.

let FIXTURE = "converter/tests/fixtures/flexible_init.c"

// the element count of the type of the list initializing field `pos` of the global C names `name` in C-IR
// `cir`, -2 where the C-IR holds no such list
def private member_list_count(cir, name : string; pos : int) : int {
    var error : string
    var tu <- read_cir(cir, error)
    var count = -2
    for (decl in tu.decls) {
        continue if (decl.c_name != name || decl.init == null)
        for (item in decl.init.init_items) {
            if (item.pos == pos) {
                count = tu.types[item.v.t].count
            }
        }
    }
    delete_tu(tu)
    return count
}

[test(description = "a flexible array member's initializer list - of records (00216's `gw`), of rows, of scalars, an empty one - is typed by clang's count through Dumper A and Dumper C alike, and the emitter refuses it by name through both (row 366, fixture flexible_init; clang 22.1.8 types 2, 3, 2, 0)", timeout = 1200)]
def test_flexible_init_cir(t : T?) {
    var dir_error : string
    let work_root = create_temp_directory("c2das_flexible_init", dir_error)
    t |> equal(dir_error, "")
    var cirs : array<string>
    cirs |> reserve(2)
    for (dumper in ["a", "c"]) {
        let res <- convert(FIXTURE, path_join(work_root, dumper), "linux", "", "", dumper = dumper)
        t |> success(res.error |> find("an initializer of flexible array member `W.s` (a GNU extension) is not lowered yet") >= 0, "{dumper}: {res.error}")
        t |> equal(member_list_count(res.cir_text, "gw", 1), 2, dumper)
        t |> equal(member_list_count(res.cir_text, "gr", 1), 3, dumper)
        t |> equal(member_list_count(res.cir_text, "gi", 1), 2, dumper)
        t |> equal(member_list_count(res.cir_text, "ge", 1), 0, dumper)
        cirs |> push(res.cir_text)
    }
    t |> equal(cir_diff(cirs[1], cirs[0]), "")
    rmdir_rec(work_root)
}
