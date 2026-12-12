options gen2
options indenting = 4
options _nolint = "STYLE030" // the crt and c_runtime requires load the modules the splice names (`ARCHITECTURE.md` section 6)

module c_import private

require daslib/ast
require daslib/ast_boost
require strings
require daslib/strings_boost
require daslib/fio
require ../converter/cir.das
require ../converter/dumper_inputs.das
require ../converter/dumper_c.das
require ../converter/link.das
require ../converter/emit.das
require ../converter/sidecar.das
require ../converter/cir_emit.das
require crt
require c_runtime/c_args
require c_runtime/c_bitfields
require c_runtime/c_bounds
require c_runtime/c_builtins
require c_runtime/c_do_while
require c_runtime/c_exit
require c_runtime/c_function
require c_runtime/c_macro
require c_runtime/c_signal
require c_runtime/c_sort
require c_runtime/c_switch
require c_runtime/c_union
require c_runtime/c_volatile
require c_runtime/cstr
require c_runtime/cstr_array
require c_runtime/enum_from_int
require c_runtime/int_of
require c_runtime/printf
require c_runtime/scanf
require c_runtime/setjmp
require c_runtime/variadic

//! The reader macro `%c_import~ <files> [| <defines>] %%` (`ARCHITECTURE.md`): the C files the body
//! names converted at compile time of the module that holds it, their das text spliced there.

//! The modules the spliced text may require, each required above: daslang reads a file's `require`
//! lines before its reader macros run, so a module only the splice names never loads, and a spliced
//! `require` of a module loaded here resolves. `c_import/tests/test_c_import.das` holds the list to
//! the `require` lines of this file.
let public C_IMPORT_REQUIRES <- ["crt", "c_runtime/c_args", "c_runtime/c_bitfields", "c_runtime/c_bounds", "c_runtime/c_builtins", "c_runtime/c_do_while", "c_runtime/c_exit", "c_runtime/c_function", "c_runtime/c_macro", "c_runtime/c_signal", "c_runtime/c_sort", "c_runtime/c_switch", "c_runtime/c_union", "c_runtime/c_volatile", "c_runtime/cstr", "c_runtime/cstr_array", "c_runtime/enum_from_int", "c_runtime/int_of", "c_runtime/printf", "c_runtime/scanf", "c_runtime/setjmp", "c_runtime/variadic"]

//! What the body of one import names: its C files, beside the module holding it, and the
//! definitions its preprocessor starts with, each `NAME` or `NAME=value`.
struct public CImportBody {
    files : array<string>
    defines : array<string>
}

//! The body `text` read: blank-separated file names, then optionally `|` and blank-separated
//! definitions; `error` when it names no file or holds a second `|`.
[arch(at="ARCHITECTURE.md#body")]
def public c_import_body(text : string; var error : string&) : CImportBody {
    var body : CImportBody
    let parts <- split(text, "|")
    if (length(parts) > 2) {
        error = "the body holds more than one `|`: the files, then `|` and the definitions"
        return <- body
    }
    body.files <- [for (word in split_by_chars(parts[0], " \t\r\n")); word; where !empty(word)]
    if (length(parts) == 2) {
        body.defines <- [for (word in split_by_chars(parts[1], " \t\r\n")); word; where !empty(word)]
    }
    if (empty(body.files)) {
        error = "the body names no C file"
    }
    return <- body
}

//! The das text the C files `paths` convert to in the single layout (Dumper C, the link when there
//! are several, the emitter), as `convert_program` spells it; `error` names the step that failed.
[arch(at="ARCHITECTURE.md#pipeline")]
def public c_import_text(paths, defines : array<string>; var error : string&) : string {
    let target = target_by_name("linux")
    var inputs : DumpInputs
    inputs.defines := defines
    var units : array<CirTu>
    units |> reserve(length(paths))
    for (path in paths) {
        var tu : CirTu
        var dump_error : string
        dumper_c_tu(path, target, "", inputs, tu, dump_error)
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

//! The emitted module `text` with what belongs to a module of its own and not to the module the
//! text is spliced into left out: every `options` line, and the `[export] def main` that calls the
//! C `main` (its lines up to the `}` that closes it at column 0), the C `main` staying as `c_main`.
[arch(at="ARCHITECTURE.md#strip")]
def public c_import_strip(text : string) : string {
    var kept : array<string>
    var in_main = false
    var lines <- split(text, "\n")
    for (i, line in count(), lines) {
        if (in_main) {
            in_main = line != "}"
        } elif (line == "[export]" && i + 1 < length(lines) && starts_with(lines[i + 1], "def main")) {
            in_main = true
        } elif (!starts_with(line, "options ")) {
            kept |> push(line)
        }
    }
    return join(kept, "\n")
}

//! The modules the module text `text` requires that `C_IMPORT_REQUIRES` does not name.
[arch(at="ARCHITECTURE.md#requires")]
def public c_import_unloaded(text : string) : array<string> {
    var missing : array<string>
    for (line in split(text, "\n")) {
        if (starts_with(line, "require ")) {
            let name = strip(slice(line, length("require ")))
            if (!has_value(C_IMPORT_REQUIRES, name)) {
                missing |> push(name)
            }
        }
    }
    return <- missing
}

// per file of a module holding an import, the line of its import (`ARCHITECTURE.md` section 2)
var private imported_at : table<string; int>

// the reader's `accept`: every character but a carriage return kept until the body ends at `%%`
def private accept_until_double_percent(var expr : ExprReader?; ch : int) : bool {
    if (ch != '\r') {
        append(expr.sequence, ch)
    }
    if (ends_with(expr.sequence, "%%")) {
        resize(expr.sequence, length(expr.sequence) - 2)
        return false
    }
    return true
}

[reader_macro(name="c_import")]
class CImportReader : AstReaderMacro {
    def override accept(prog : ProgramPtr; mod : Module?; var expr : ExprReader?; ch : int; info : LineInfo) : bool =>
        accept_until_double_percent(expr, ch)

    [arch(at="ARCHITECTURE.md#c-import")]
    def override suffix(prog : ProgramPtr; mod : Module?; var expr : ExprReader?; info : LineInfo; var outLine : int&; var outFile : FileInfo?&) : string {
        outLine = int(info.line)
        let module_file = string(info.fileInfo.name)
        let first = imported_at?[module_file] ?? 0
        if (first != 0 && first != int(info.line)) {
            macro_error(prog, info, "c_import: one import per module: {module_file} imports at line {first} already; name every C file in that one body, which links them as one program")
            return ""
        }
        imported_at[module_file] = int(info.line)
        var error : string
        let body <- c_import_body(string(expr.sequence), error)
        if (!empty(error)) {
            macro_error(prog, info, "c_import: {error}")
            return ""
        }
        let folder = dir_name(string(info.fileInfo.name))
        var paths : array<string>
        paths |> reserve(length(body.files))
        for (file in body.files) {
            let path = path_join(folder, file)
            if (!stat(path).is_reg) {
                macro_error(prog, info, "c_import: {path}: no such C file beside the module")
                return ""
            }
            add_module_cache_dependency(path)
            paths |> push(path)
        }
        let text = c_import_text(paths, body.defines, error)
        if (!empty(error)) {
            macro_error(prog, info, "c_import: {error}")
            return ""
        }
        let missing <- c_import_unloaded(text)
        if (!empty(missing)) {
            macro_error(prog, info, "c_import: the converted text requires {join(missing, ", ")}, which c_import does not load")
            return ""
        }
        return "\n" + c_import_strip(text) + "\n"
    }
}
