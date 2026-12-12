options gen2
options indenting = 4

module dumper_c public

require strings
require daslib/strings_boost
require daslib/fio
require cir
require dumper_inputs
require ../frontend/c_ir.das
require ../frontend/c_defines.das

//! Dumper C behind `--dumper c` (`ARCHITECTURE_DUMPER_C.md`): a unit preprocessed by the frontend's
//! own preprocessor under Dumper A's predefined macros, feature tables and own headers, and the C-IR
//! built over its tokens by the frontend's clang-free parser and builder, `frontend/c_ir.das`, which
//! place each node by its own tokens. No clang runs.

//! Dumper C's C-IR of `c_path` under `target` into `tu`: the frontend's preprocessor over the file
//! (the predefined-macro and feature tables of `target`, the own headers' folder searched), then
//! the parser and the builder, which leaves out the declarations of files outside the program root
//! (the sidecar's `program_root`, else the file's folder) and of the own headers, as Dumper A does;
//! `error` names the step that failed. `clang` is Dumper A's, which Dumper C does not run. The
//! sidecar's `defines` follow the table's entries, as Dumper A's `-D` flags follow the table's, and
//! its `include_dirs` are searched before the own headers, as `-I` folders before `-isystem`; its
//! `include_files` are refused by name, since the preprocessor reads no forced include.
//! `C2DAS_PARSER` names the parser that reads the unit and its prefix (`c_parser_named`).
[arch(at="ARCHITECTURE_DUMPER_C.md#dumper-c"), unused_argument(clang)]
def dumper_c_tu_files(c_path : string; target : CirTarget; clang : string; inputs : DumpInputs; var tu : CirTu; var files : array<string>; var absent : array<string>; var error : string&) {
    if (!empty(inputs.include_files)) {
        error = "Dumper C reads no forced include: the sidecar's `include_files` ({join(inputs.include_files, ", ")}) has no preprocessor support yet"
        return
    }
    var predefines <- read_predefined(predefined_table(target), error)
    return if (!empty(error))
    predefines |> push_from(inputs.defines)
    let headers = get_full_file_name(own_include_dir())
    let root = empty(inputs.program_root) ? dir_name(get_full_file_name(c_path)) : get_full_file_name(inputs.program_root)
    let program_dir = ends_with(root, "/") ? root : root + "/"
    let main = get_full_file_name(c_path)
    if (!starts_with(main, program_dir) || starts_with(main, headers + "/")) {
        error = "the main file {main} is no file of the program: it lies outside the program root {program_dir} or under the own libc headers' folder {headers}/"
        return
    }
    let named = c_parser_named()
    if (!empty(named.error)) {
        error = named.error
        return
    }
    var p = new CParser
    p.unit.pp.target_entries = length(predefines) - length(inputs.defines)
    let spelled_root = empty(inputs.program_root) ? dir_name(c_path) : inputs.program_root
    p.unit.pp.file_macro_map <- program_macro_map(c_path, spelled_root, program_dir, inputs.include_dirs)
    var search <- include_search(c_path, spelled_root, program_dir, inputs.include_dirs)
    search |> push(headers)
    var provider = new PpFioProvider()
    c_parser_open_source(*p, provider, c_path, predefines, search, is_msvc(target), -1l, features_path(is_msvc(target) ? "msvc" : "linux"), length(search) - 1)
    let u = c_unit_by(*p, named.parser)
    let parsed = !p.failed
    var r = new CIr
    c_ir_open(*r, target, headers + "/", program_dir)
    error = c_ir_unit_error(*r, *p, u, named.parser)
    if (parsed) {
        swap(tu, r.tu)
    }
    files |> push_from(p.unit.pp.read_files)
    absent |> push_from(p.unit.pp.absent_files)
    unsafe {
        delete r
    }
    unsafe {
        delete p
    }
}

//! `dumper_c_tu_files` without the lists of the files the preprocessor read and the paths it found
//! absent (`ARCHITECTURE_DUMPER_C.md` section 2, the files read).
def dumper_c_tu(c_path : string; target : CirTarget; clang : string; inputs : DumpInputs; var tu : CirTu; var error : string&) {
    var files, absent : array<string>
    dumper_c_tu_files(c_path, target, clang, inputs, tu, files, absent, error)
}
