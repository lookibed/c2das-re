options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require dastest/review_gate
require ../REVIEW.das

//! `converter/REVIEW.das`, the import's closure gate: a stand-in closure that requires the clang
//! binding or Dumper A, by name or path, or names a process-starting function, is reported with
//! the file and the entry it was reached from; a name in a comment or a string is not; the real
//! closure from `dumper_c.das` is clean.

// the gate's findings over the stand-in files `files` (name, text) written under a fresh folder,
// from `entry`, each with the folder cut off
def private closure_findings(files : array<tuple<name : string; text : string>>; entry : string) : string {
    let folder = path_join(test_temp_dir(), "closure_{entry}")
    mkdir_rec(folder)
    for (file in files) {
        fwrite(path_join(folder, file.name), file.text)
    }
    gate_reset()
    var checked : table<string>
    check_closure(path_join(folder, entry), path_join(folder, entry), checked)
    var found <- gate_findings()
    gate_reset()
    return join([for (finding in found); replace(finding, "{folder}/", "")], "\n")
}

[test(description = "a closure file that requires cbind, or Dumper A by path through a sibling, is reported with the entry it was reached from")]
def test_banned_requires(t : T?) {
    let found = closure_findings([(name = "entry.das", text = "require cir_like\nrequire cbind\n"),
                                  (name = "cir_like.das", text = "require ../converter/dumper_a.das public\n")], "entry.das")
    t |> success(find(found, "entry.das: requires `cbind`: nothing the import runs requires clang or Dumper A") >= 0, found)
    t |> success(find(found, "cir_like.das: requires `../converter/dumper_a.das` (required from ") >= 0, found)
}

[test(description = "a closure file that names a process-starting function is reported; the name in a comment or a string is not")]
def test_spawners(t : T?) {
    let text = "def f \{\n    run_and_capture(argv, out, 1.0)\n\}\n// popen here\nlet s = \"system\"\n"
    let found = closure_findings([(name = "spawn.das", text = text)], "spawn.das")
    t |> equal(found, "spawn.das:2: names `run_and_capture`: nothing the import runs starts a process")
}

[test(description = "the real closure from converter/dumper_c.das is clean")]
def test_real_closure(t : T?) {
    gate_reset()
    var checked : table<string>
    check_closure(IMPORT_ENTRY, IMPORT_ENTRY, checked)
    let found <- gate_findings()
    gate_reset()
    t |> equal(join(found, "\n"), "")
    t |> success(length(checked) > 10, "{length(checked)} files read")
}

[test(description = "a require of a module under cbind's folder (cbind/cbind_boost) and a tab after require are reported")]
def test_module_paths(t : T?) {
    let found = closure_findings([(name = "paths.das", text = "require cbind/cbind_boost\nrequire\tdumper_a public\n")], "paths.das")
    t |> success(find(found, "paths.das: requires `cbind/cbind_boost`: nothing the import runs requires clang or Dumper A") >= 0, found)
    t |> success(find(found, "paths.das: requires `dumper_a`: nothing the import runs requires clang or Dumper A") >= 0, found)
}

[test(description = "a process start inside a string's interpolation is reported; an escaped brace opens none")]
def test_interpolation(t : T?) {
    let text = "let a = \"x \{system(\"ls\")\} y\"\nlet b = \"\\\{popen\\\}\"\n"
    t |> equal(closure_findings([(name = "interp.das", text = text)], "interp.das"), "interp.das:1: names `system`: nothing the import runs starts a process")
}

[test(description = "a require of a module folder's module (flex/..., c_runtime/...) is followed into the folder's source; daslib is not")]
def test_module_folders(t : T?) {
    let folder = path_join(test_temp_dir(), "closure_folders")
    mkdir_rec(folder)
    let entry = path_join(folder, "entry.das")
    fwrite(entry, "require flex/flex_macro\nrequire daslib/fio\n")
    gate_reset()
    var checked : table<string>
    check_closure(entry, entry, checked)
    gate_reset()
    t |> success(key_exists(checked, get_full_file_name("fetch/dasFlex/flex/flex_macro.das")), "flex_macro.das not read")
    t |> success(!key_exists(checked, get_full_file_name(path_join(get_das_root(), "daslib/fio.das"))), "daslib read")
}
