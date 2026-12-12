options gen2

require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../dumper_c.das
require ../dumper_inputs.das
require ../cir.das

//! `dumper_c_tu_files` (`converter/ARCHITECTURE_DUMPER_C.md` section 2): the files the preprocessor
//! opened for a unit, each once, by full path, the main file first.

let private FIXTURE = "converter/tests/fixtures/dumper_c_files"

[test(description = "the opened files are the main file, a header beside it read twice but listed once, a header it includes from a folder, and an own header; not a header named in a skipped branch")]
def test_opened_files(t : T?) {
    var tu : CirTu
    var files : array<string>
    var error : string
    let inputs = DumpInputs()
    dumper_c_tu_files("{FIXTURE}/main.c", target_by_name("linux"), "", inputs, tu, files, error)
    delete_tu(tu)
    t |> equal(error, "")
    let root = get_full_file_name(FIXTURE)
    let own = get_full_file_name("frontend/include")
    let local <- [for (f in files); replace(f, root, "<fixture>"); where starts_with(f, root)]
    t |> equal(join(local, ","), "<fixture>/main.c,<fixture>/beside.h,<fixture>/inc/nested.h")
    t |> success(has_value(files, "{own}/stddef.h"), join(files, ","))
    t |> equal(length([for (f in files); f; where !starts_with(f, root) && !starts_with(f, own)]), 0, join(files, ","))
}

[test(description = "a run whose header fails to parse lists the files opened up to the failure, the header included")]
def test_opened_files_on_failure(t : T?) {
    var tu : CirTu
    var files : array<string>
    var error : string
    let inputs = DumpInputs()
    dumper_c_tu_files("{FIXTURE}/bad_main.c", target_by_name("linux"), "", inputs, tu, files, error)
    delete_tu(tu)
    t |> success(find(error, "bad.h:2") >= 0, error)
    let root = get_full_file_name(FIXTURE)
    t |> equal(join(files, ","), "{root}/bad_main.c,{root}/bad.h")
}
