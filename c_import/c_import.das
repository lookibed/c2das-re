options gen2
options indenting = 4
options _nolint = "STYLE030" // the crt, c_runtime and math requires load the modules the splice names (`ARCHITECTURE.md` section 6)

// `!inscope`: every module of a program that loads c_import sees it, its infer macro included,
// whatever the require chain (`ARCHITECTURE.md` section 8)
module c_import private !inscope

require daslib/ast
require daslib/ast_boost
require strings
require daslib/strings_boost
require daslib/fio
require debugapi
require daslib/rtti
require math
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
//! the `require` lines of this file and to every module the emitter writes a `require` for.
let public C_IMPORT_REQUIRES <- ["math", "crt", "c_runtime/c_args", "c_runtime/c_bitfields", "c_runtime/c_bounds", "c_runtime/c_builtins", "c_runtime/c_do_while", "c_runtime/c_exit", "c_runtime/c_function", "c_runtime/c_macro", "c_runtime/c_signal", "c_runtime/c_sort", "c_runtime/c_switch", "c_runtime/c_union", "c_runtime/c_volatile", "c_runtime/cstr", "c_runtime/cstr_array", "c_runtime/enum_from_int", "c_runtime/int_of", "c_runtime/printf", "c_runtime/scanf", "c_runtime/setjmp", "c_runtime/variadic"]

//! What the body of one import names: its C files, beside the module holding it, and the
//! definitions its preprocessor starts with, each `NAME` or `NAME=value`.
struct public CImportBody {
    files : array<string>
    defines : array<string>
}

//! The body `text` read: file names, then optionally `|` and definitions, each a word; words part at
//! blanks, a double-quoted stretch of a word keeps its blanks and `|` and loses its quotes, as in a
//! shell word; `error` when it names no file, holds a second `|`, leaves a quote open or breaks a
//! line inside one.
[arch(at="ARCHITECTURE.md#body")]
def public c_import_body(text : string; var error : string&) : CImportBody {
    var body : CImportBody
    var words : array<string>
    var inscope word : array<uint8>
    var in_word = false
    var quoted = false
    var bars = 0
    for (ch in text) {
        if (quoted) {
            if (ch == '"') {
                quoted = false
            } elif (ch == '\n') {
                error = "a double-quoted word holds a line break"
                return <- body
            } else {
                word |> push(uint8(ch))
            }
        } elif (ch == '"') {
            quoted = true
            in_word = true
        } elif (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' || ch == '|') {
            if (in_word) {
                words |> push(string(word))
                word |> clear()
                in_word = false
            }
            if (ch == '|') {
                bars++
                if (bars > 1) {
                    error = "the body holds more than one `|`: the files, then `|` and the definitions"
                    return <- body
                }
                body.files <- words
            }
        } else {
            word |> push(uint8(ch))
            in_word = true
        }
    }
    if (quoted) {
        error = "the body leaves a double quote open"
        return <- body
    }
    if (in_word) {
        words |> push(string(word))
    }
    if (bars == 0) {
        body.files <- words
    } else {
        body.defines <- words
    }
    if (empty(body.files)) {
        error = "the body names no C file"
    }
    return <- body
}

//! The file of the import's engine, beside this one: the program `suffix` compiles and calls, which
//! converts (`ARCHITECTURE.md` section 4). `converter/import_closure_gate.das` holds it to an entry
//! of its `IMPORT_ENTRIES`.
let public C_IMPORT_ENGINE = "c_import_engine.das"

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

// the engine's program compiled from `engine` and simulated, its `c_import_engine_convert` called
// with `paths` and `defines`: the converted text; `opened` gets the files the preprocessor read or
// found and every file of the engine's program, `absent` the paths the preprocessor probed and found
// nothing at, `error` the failure of any step
def private run_engine(engine : string; paths, defines : array<string>; var opened, absent : array<string>; var error : string&) : string {
    let path_lines = join(paths, "\n")
    let path_words = join(paths, " ")
    let define_lines = join(defines, "\n")
    var text = ""
    var inscope access <- make_file_access("")
    using() $(var mg : ModuleGroup) {
        using() $(var cop : CodeOfPolicies) {
            cop.threadlock_context = true
            compile_file(engine, access, unsafe(addr(mg)), cop) $(ok, program, issues) {
                if (!ok) {
                    error = "the engine {engine} does not compile:\n{issues}"
                    return
                }
                get_ptr(program) |> for_each_module() $(var mod : Module?) {
                    let file = string(mod.fileName)
                    if (!empty(file)) {
                        opened |> push(file)
                    }
                }
                simulate(program) $(sok, context, serrors) {
                    if (!sok) {
                        error = "the engine {engine} does not simulate:\n{serrors}"
                        return
                    }
                    var converted = ""
                    var failure = ""
                    var files = ""
                    var missing = ""
                    // a failure inside the engine (a panic, a stack overflow) comes back as this
                    // context's exception, which without the recover ends the macro with no error
                    try {
                        unsafe {
                            *context |> invoke_in_context("c_import_engine_convert", path_lines, define_lines, addr(converted), addr(failure), addr(files), addr(missing))
                        }
                    } recover {
                        error = "the engine {engine} failed converting {path_words}: {this_context().last_exception}"
                        return
                    }
                    text = clone_string(converted)
                    error = clone_string(failure)
                    opened |> push_from([for (line in split(files, "\n")); clone_string(line); where !empty(line)])
                    absent |> push_from([for (line in split(missing, "\n")); clone_string(line); where !empty(line)])
                }
            }
        }
    }
    if (empty(text) && empty(error)) {
        error = "the engine {engine} returned no text and no error: its run failed"
    }
    return text
}

// the converted text of `paths` with `defines`, by the engine beside this module's file in `prog`
def private c_import_convert(prog : ProgramPtr; paths, defines : array<string>; var opened, absent : array<string>; var error : string&) : string {
    let engine = path_join(dir_name(string(find_module_via_rtti(prog, "c_import").fileName)), C_IMPORT_ENGINE)
    add_module_cache_dependency(engine)
    return run_engine(engine, paths, defines, opened, absent, error)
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

//! The `options stack` a converted program's root writes, the emitter's `MODULE_STACK`
//! (`converter/emit.das`): the converted C's recursion and locals run on the root's context stack.
let public C_IMPORT_ROOT_STACK = 8388608

// the function the macro appends to every splice, which marks a module holding one (section 8): an
// underscore and a capital, a name C99 7.1.3 reserves to the implementation, so no C program
// defines it (daslang reserves names starting `__` to itself)
let private SPLICE_MARKER = "_Cimport_splice"

// the text of the marker's definition: an `[init]` function, which no compile removes as unused
let private SPLICE_MARKER_TEXT = "[init]\ndef private {SPLICE_MARKER} \{\n\}\n"

// whether a module of the program `prog` holds a splice: defines `SPLICE_MARKER`
def private holds_splice(prog : ProgramPtr) : bool {
    var found = false
    get_ptr(prog) |> for_each_module() $(var mod : Module?) {
        if (!found) {
            mod |> for_each_module_function() $(var fn : FunctionPtr) {
                found = found || fn.name == SPLICE_MARKER
            }
        }
    }
    return found
}

// the root options of `prog`, a program's root, the converted C needs and the root does not write,
// each as the line that adds it
def private missing_root_options(prog : ProgramPtr) : array<string> {
    var missing : array<string>
    let stack = prog._options |> find_arg("stack")
    if (!(stack is tInt) || stack as tInt < C_IMPORT_ROOT_STACK) {
        missing |> push("options stack = {C_IMPORT_ROOT_STACK}")
    }
    let aliasing = prog._options |> find_arg("strict_aliasing")
    if (!(aliasing is tBool) || aliasing as tBool) {
        missing |> push("options strict_aliasing = false")
    }
    return <- missing
}

//! The check of the root's options (`ARCHITECTURE.md` section 8): a program one of whose modules
//! holds a splice fails to compile when its root does not write an option the converted C needs;
//! the root sees this macro through `!inscope`, whatever its require chain. An infer macro, not a
//! lint macro: a root's `options lint = false` turns lint macros off. TEMPORARY (lookibed/daScript#116):
//! a sticky error, since inference drops a plain `macro_error` an infer macro raises.
[infer_macro]
class CImportRootOptions : AstPassMacro {
    [arch(at="ARCHITECTURE.md#root-options")]
    def override apply(prog : ProgramPtr; mod : Module?) : bool {
        if (prog.getThisModule.moduleFlags.isModule || !holds_splice(prog)) {
            return false
        }
        let missing <- missing_root_options(prog)
        if (!empty(missing)) {
            let root = string(prog.getThisModule.fileName)
            let lines = join([for (line in missing); "`{line}`"], " and ")
            macro_sticky_error(prog, LineInfo(), "c_import: the program {root} runs imported C and its root does not write {lines}: add to {root} {lines}")
        }
        return false
    }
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
        to_log(LOG_INFO, "c_import: converting {join(paths, " ")}\n")
        var opened, absent : array<string>
        let text = c_import_convert(prog, paths, body.defines, opened, absent, error)
        // a path probed and not found is pinned absent: a file created there misses the cache
        for (file in opened) {
            add_module_cache_dependency(file)
        }
        for (path in absent) {
            add_module_cache_dependency(path)
        }
        if (!empty(error)) {
            macro_error(prog, info, "c_import: {error}")
            return ""
        }
        return "\n" + c_import_strip(text) + "\n\n" + SPLICE_MARKER_TEXT
    }
}
