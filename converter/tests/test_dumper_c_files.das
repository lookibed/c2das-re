options gen2

require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../dumper_c.das
require ../dumper_inputs.das
require ../cir.das

//! `dumper_c_tu_files` (`converter/ARCHITECTURE_DUMPER_C.md` section 2): the files whose bytes or
//! existence a unit read, each once, by full path, the main file first, as clang's `-M` lists them;
//! and the paths a lookup tried and found nothing at, none of them a listed file.

let private FIXTURE = "converter/tests/fixtures/dumper_c_files"

[test(description = "the opened files are the main file, a header beside it read twice but listed once, a header it includes from a folder, and an own header; not a header named in a skipped branch")]
def test_opened_files(t : T?) {
    var tu : CirTu
    var files, absent : array<string>
    var error : string
    let inputs = DumpInputs()
    dumper_c_tu_files("{FIXTURE}/main.c", target_by_name("linux"), "", inputs, tu, files, absent, error)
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
    var files, absent : array<string>
    var error : string
    let inputs = DumpInputs()
    dumper_c_tu_files("{FIXTURE}/bad_main.c", target_by_name("linux"), "", inputs, tu, files, absent, error)
    delete_tu(tu)
    t |> success(find(error, "bad.h:2") >= 0, error)
    let root = get_full_file_name(FIXTURE)
    t |> equal(join(files, ","), "{root}/bad_main.c,{root}/bad.h")
}

// the run of the fixture unit `name` under the sidecar include folders `include_dirs`: its error,
// its files and its absent paths, the fixture folder's full path written `<fixture>`
def private touched(name : string; include_dirs : array<string>) : tuple<error : string; files : array<string>; absent : array<string>> {
    var tu : CirTu
    var files, absent : array<string>
    var error : string
    var inputs = DumpInputs()
    inputs.include_dirs := include_dirs
    dumper_c_tu_files("{FIXTURE}/{name}", target_by_name("linux"), "", inputs, tu, files, absent, error)
    delete_tu(tu)
    let root = get_full_file_name(FIXTURE)
    return <- (error = error, files = [for (f in files); replace(f, root, "<fixture>")], absent = [for (f in absent); replace(f, root, "<fixture>")])
}

[test(description = "an #embed resource is listed, read whole, under limit(0) and when empty under if_empty, as clang -M lists each")]
def test_embed_resources(t : T?) {
    let run <- touched("embed.c", array<string>())
    t |> equal(run.error, "")
    t |> equal(join(run.files, ","), "<fixture>/embed.c,<fixture>/blob.bin,<fixture>/limited.bin,<fixture>/empty.bin")
    t |> equal(join(run.absent, ","), "")
}

[test(description = "a file __has_include or __has_embed finds is listed, once when an #include opens it too; each candidate of a target they do not find is absent, not listed: the includer's folder and the include path for __has_include, the includer's folder and the working directory for __has_embed")]
def test_query_targets(t : T?) {
    let run <- touched("queries.c", array<string>())
    t |> equal(run.error, "")
    t |> equal(join(run.files, ","), "<fixture>/queries.c,<fixture>/present.h,<fixture>/blob.bin")
    let own = get_full_file_name("frontend/include")
    t |> equal(join(run.absent, ","), "<fixture>/absent.h,{own}/absent.h,<fixture>/absent.bin,{getcwd()}/absent.bin")
}

[test(description = "an include search lists the file it finds and leaves absent each earlier candidate: the includer's folder, an earlier include folder, the include folders before an own header; __has_include_next's found file is listed, its absent one absent")]
def test_search_candidates(t : T?) {
    let run <- touched("search/main.c", ["{FIXTURE}/search/s1", "{FIXTURE}/search/s2"])
    t |> equal(run.error, "")
    let own = get_full_file_name("frontend/include")
    t |> equal(join([for (f in run.files); f; where starts_with(f, "<fixture>")], ","), "<fixture>/search/main.c,<fixture>/search/s1/n.h,<fixture>/search/s2/n.h,<fixture>/search/s2/a.h")
    t |> success(has_value(run.files, "{own}/stddef.h"), join(run.files, ","))
    for (path in ["<fixture>/search/n.h", "<fixture>/search/s2/gone.h", "<fixture>/search/a.h", "<fixture>/search/s1/a.h", "<fixture>/search/s1/stddef.h", "<fixture>/search/s2/stddef.h"]) {
        t |> success(has_value(run.absent, path), "{path} not in {join(run.absent, ",")}")
    }
    t |> success(!has_value(run.absent, "<fixture>/search/s1/gone.h"), "s1, which __has_include_next in s1/n.h does not search, is absent")
    t |> success(!has_value(run.absent, "<fixture>/search/stddef.h"), "the includer's folder, which <stddef.h> does not search, is absent")
    for (path in run.absent) {
        t |> success(!has_value(run.files, path), "{path} both listed and absent")
        t |> success(!fexist(replace(path, "<fixture>", get_full_file_name(FIXTURE))), "{path} is absent but exists")
    }
    var inscope seen : table<string>
    for (path in run.absent) {
        t |> success(!key_exists(seen, path), "{path} absent twice")
        seen |> insert(path)
    }
}

[test(description = "a unit with no include and no query lists its main file and leaves nothing absent")]
def test_no_lookups(t : T?) {
    let run <- touched("plain.c", array<string>())
    t |> equal(run.error, "")
    t |> equal(join(run.files, ","), "<fixture>/plain.c")
    t |> equal(join(run.absent, ","), "")
}
