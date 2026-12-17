options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require dastest/review_gate
require ../import_closure_gate.das
require ../int_lit_gate.das

//! `converter/REVIEW.das`, the import's closure gate: a stand-in closure that requires the clang
//! binding or Dumper A, by name or path, or names a process-starting function, is reported with
//! the file and the entry it was reached from; a name in a comment or a string is not; the real
//! closures from every entry are clean, and the engine c_import's macro names is an entry. The
//! `int_lit` writers' check of `converter/REVIEW.das` and `frontend/REVIEW.das`: a line building an
//! `int_lit` whose value interpolates a `uint64` is reported; both folders are clean.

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

[test(description = "the real closures from converter/dumper_c.das, c_import/c_import.das and c_import/c_import_engine.das are clean")]
def test_real_closure(t : T?) {
    for (entry in IMPORT_ENTRIES) {
        gate_reset()
        var inscope checked : table<string>
        check_closure(entry, entry, checked)
        var inscope found <- gate_findings()
        gate_reset()
        t |> equal(join(found, "\n"), "", entry)
        t |> success(length(checked) > 10, "{entry}: {length(checked)} files read")
    }
}

[test(description = "the engine the macro module names is an entry of the closure; a macro naming another engine, or none, is reported")]
def test_engine_entry(t : T?) {
    gate_reset()
    check_engine_entry(IMPORT_MACRO, IMPORT_ENTRIES)
    t |> equal(join(gate_findings(), "\n"), "")
    let folder = path_join(test_temp_dir(), "engine_entry")
    mkdir_rec(folder)
    let other = path_join(folder, "other.das")
    fwrite(other, "let public C_IMPORT_ENGINE = \"elsewhere.das\"\n")
    let none = path_join(folder, "none.das")
    fwrite(none, "let public ENGINE = \"c_import_engine.das\"\n")
    gate_reset()
    check_engine_entry(other, IMPORT_ENTRIES)
    check_engine_entry(none, IMPORT_ENTRIES)
    let found = join(gate_findings(), "\n")
    gate_reset()
    t |> success(find(found, "other.das:1: names the engine `{folder}/elsewhere.das`, which is no entry of the import's closure") >= 0, found)
    t |> success(find(found, "none.das: names no engine with `C_IMPORT_ENGINE = \"<file>\"`") >= 0, found)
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

[test(description = "a require of a module folder's module (flex/..., daslib/...) is followed into the folder's source; daslib/fio, which defines the process functions, is not")]
def test_module_folders(t : T?) {
    let folder = path_join(test_temp_dir(), "closure_folders")
    mkdir_rec(folder)
    let entry = path_join(folder, "entry.das")
    fwrite(entry, "require flex/flex_macro\nrequire daslib/fio\nrequire daslib/cmp\n")
    gate_reset()
    var checked : table<string>
    check_closure(entry, entry, checked)
    let found <- gate_findings()
    gate_reset()
    t |> equal(join(found, "\n"), "")
    t |> success(key_exists(checked, get_full_file_name("fetch/dasFlex/flex/flex_macro.das")), "flex_macro.das not read")
    t |> success(key_exists(checked, get_full_file_name(path_join(get_das_root(), "daslib/cmp.das"))), "daslib/cmp.das not read")
    t |> success(!key_exists(checked, get_full_file_name(path_join(get_das_root(), "daslib/fio.das"))), "daslib/fio.das read")
}

[test(description = "a require of a c_runtime piece (c_runtime/printf) is followed into c_runtime/c_runtime, where c_runtime's .das_module registers it, and on through the piece's own c_runtime require")]
def test_c_runtime_pieces(t : T?) {
    let folder = path_join(test_temp_dir(), "closure_c_runtime")
    mkdir_rec(folder)
    let entry = path_join(folder, "entry.das")
    fwrite(entry, "require c_runtime/printf\n")
    gate_reset()
    var inscope checked : table<string>
    check_closure(entry, entry, checked)
    var inscope found <- gate_findings()
    gate_reset()
    t |> equal(join(found, "\n"), "")
    t |> success(key_exists(checked, get_full_file_name("c_runtime/c_runtime/printf.das")), "c_runtime/c_runtime/printf.das not read")
    t |> success(key_exists(checked, get_full_file_name("c_runtime/c_runtime/variadic.das")), "c_runtime/c_runtime/variadic.das not read")
}

[test(description = "a require past a ?guard is read: `require ?math cbind` and a guarded Dumper A path are reported")]
def test_guarded_requires(t : T?) {
    let found = closure_findings([(name = "guard.das", text = "require ?math cbind\nrequire ?strings ../converter/dumper_a.das\n")], "guard.das")
    t |> success(find(found, "guard.das: requires `cbind`: nothing the import runs requires clang or Dumper A") >= 0, found)
    t |> success(find(found, "guard.das: requires `../converter/dumper_a.das`: nothing the import runs requires clang or Dumper A") >= 0, found)
}

[test(description = "a require under a module root the gate does not read (dastest) is reported: dastest/file_census starts git through run_and_capture")]
def test_unread_roots(t : T?) {
    let found = closure_findings([(name = "roots.das", text = "require dastest/file_census\n")], "roots.das")
    t |> equal(found, "roots.das: requires `dastest/file_census`: its module root is no folder the gate reads, so nothing the import runs requires it")
}

[test(description = "a character literal '\"' and a string over two lines do not hide a process start after them")]
def test_literal_shapes(t : T?) {
    let quote = "def f() \{ let q = '\"'; let r = unsafe(system(\"true\")) \}\n"
    t |> equal(closure_findings([(name = "quote.das", text = quote)], "quote.das"), "quote.das:1: names `system`: nothing the import runs starts a process")
    let lines = "def f() \{ let s = \"a\nb\"; let r = unsafe(system(\"true\")) \}\n"
    t |> equal(closure_findings([(name = "lines.das", text = lines)], "lines.das"), "lines.das:2: names `system`: nothing the import runs starts a process")
}

[test(description = "a require of dasbind and an [extern] annotation, which bind libc's system under any name, are reported")]
def test_foreign_functions(t : T?) {
    let text = "require dasbind\n[extern(cdecl, name=\"system\", library=\"libc.so.6\")] def run_it(cmd : string) : int => 0\n"
    let found = closure_findings([(name = "foreign.das", text = text)], "foreign.das")
    t |> success(find(found, "foreign.das:2: names `extern`: nothing the import runs binds a native function, which can start a process") >= 0, found)
    t |> success(find(found, "foreign.das: requires `dasbind`: nothing the import runs binds a native function, which can start a process") >= 0, found)
}

[test(description = "a require after a block comment or a `;` is read; a require in a string or a comment is not")]
def test_require_statements(t : T?) {
    let found = closure_findings([(name = "stmts.das", text = "/* x */ require cbind\nrequire strings; require dumper_a\n")], "stmts.das")
    t |> success(find(found, "stmts.das: requires `cbind`: nothing the import runs requires clang or Dumper A") >= 0, found)
    t |> success(find(found, "stmts.das: requires `dumper_a`: nothing the import runs requires clang or Dumper A") >= 0, found)
    let quiet = "let s = \"require cbind\"\n// require cbind\n/* require dumper_a */\n"
    t |> equal(closure_findings([(name = "quiet.das", text = quiet)], "quiet.das"), "")
}

[test(description = "a file with CRLF line ends: its requires read without the carriage return")]
def test_crlf_requires(t : T?) {
    let found = closure_findings([(name = "crlf.das", text = "require cbind\r\nrequire daslib/cmp\r\n")], "crlf.das")
    t |> equal(found, "crlf.das: requires `cbind`: nothing the import runs requires clang or Dumper A")
}

// the int_lit writers' findings over the stand-in file text `text`, the folder cut off
def private int_lit_findings(text : string) : string {
    let folder = path_join(test_temp_dir(), "int_lit_writers")
    mkdir_rec(folder)
    fwrite(path_join(folder, "writer.das"), text)
    gate_reset()
    check_int_lit_writers(folder)
    var found <- gate_findings()
    gate_reset()
    return join([for (finding in found); replace(finding, "{folder}/", "")], "\n")
}

[test(description = "a line building an int_lit whose value interpolates a uint64 conversion is reported with its line; a decimal int_lit_text value, a uint64 interpolation on another line and another node kind are not; converter/ and frontend/ are clean")]
def test_int_lit_writers(t : T?) {
    let hex = "let a = new CirExpr(e = \"int_lit\", t = 0, v = \"\{uint64(bits)\}\")\n"
    t |> equal(int_lit_findings("let x = 1\n" + hex), "writer.das:2: builds an `int_lit` whose value interpolates a `uint64`, which das writes `0x` hexadecimal: write `int_lit_text`'s decimal text (docs/c-ir-spec.md:137)")
    let decimal = "let a = new CirExpr(e = \"int_lit\", t = 0, v = int_lit_text(bits, 64, false))\nlet b = \"\{uint64(bits)\}\"\nlet c = new CirExpr(e = \"float_lit\", t = 0, v = \"\{uint64(bits)\}\")\n"
    t |> equal(int_lit_findings(decimal), "")
    for (root in ["converter", "frontend"]) {
        gate_reset()
        check_int_lit_writers(root)
        var inscope found <- gate_findings()
        gate_reset()
        t |> equal(join(found, "\n"), "", root)
    }
}
