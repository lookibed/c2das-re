options gen2
options indenting = 4
// the frontend's recursive descent, as `converter/main.das` runs it; the default stack overflows on
// c-testsuite 00205 (`ARCHITECTURE.md` section 4)
options stack = 1048576

require strings
require daslib/strings_boost
require ../converter/cir.das
require ../converter/dumper_inputs.das
require ../converter/dumper_c.das
require ../converter/link.das
require ../converter/emit.das
require ../converter/sidecar.das
require ../converter/cir_emit.das

//! The import's conversion as a program of its own (`ARCHITECTURE.md` section 4): `c_import.das`
//! compiles this file while the importing module compiles and calls `c_import_engine_convert` in
//! its context, so no module of the converter is a dependency of a program that imports C.

//! The das text the C files `paths` convert to in the single layout (Dumper C, the link when there
//! are several, the emitter), as `convert_program` spells it; `opened` gets every file the
//! preprocessor read or found, `absent` every path it probed and found nothing at, a failed run's
//! too (`dumper_c_tu_files`'s two lists); `error` names the step that failed.
[arch(at="ARCHITECTURE.md#pipeline")]
def c_import_text(paths, defines : array<string>; var opened, absent : array<string>; var error : string&) : string {
    let target = target_by_name("linux")
    var inputs : DumpInputs
    inputs.defines := defines
    var units : array<CirTu>
    units |> reserve(length(paths))
    for (path in paths) {
        var tu : CirTu
        var dump_error : string
        var inscope files, missing : array<string>
        dumper_c_tu_files(path, target, "", inputs, tu, files, missing, dump_error)
        opened |> push_from(files)
        absent |> push_from(missing)
        units |> emplace(tu)
        if (!empty(dump_error)) {
            error = "dumper: {dump_error}"
            break
        }
    }
    var text = ""
    if (empty(error) && length(units) == 1) {
        let emitted <- tu_to_das(units[0], Sidecar())
        error = emitted.error
        text = emitted.das_text
    } elif (empty(error)) {
        var linked <- link_tus(units, "main", reserved_das_names())
        if (empty(linked.error)) {
            let emitted <- tu_to_das(linked.program, Sidecar())
            error = emitted.error
            text = emitted.das_text
        } else {
            error = "link: {linked.error}"
            delete_tu(linked.program)
        }
    }
    for (tu in units) {
        delete_tu(tu)
    }
    return text
}

//! The entry `c_import.das` calls by name: `paths` and `defines` each one name per line, `text`
//! the converted das text, `error` the failure, `opened` the files the preprocessor read or found and
//! `absent` the paths it probed and found nothing at, one per line. Strings alone cross the boundary
//! of the two contexts.
[export]
def c_import_engine_convert(paths, defines : string; var text : string?; var error : string?; var opened : string?; var absent : string?) {
    let path_list <- [for (line in split(paths, "\n")); line; where !empty(line)]
    let define_list <- [for (line in split(defines, "\n")); line; where !empty(line)]
    var opened_list, absent_list : array<string>
    var failure = ""
    *text = c_import_text(path_list, define_list, opened_list, absent_list, failure)
    *error = failure
    *opened = join(opened_list, "\n")
    *absent = join(absent_list, "\n")
}
