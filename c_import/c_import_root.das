options gen2
options indenting = 4

// `!inscope`: every module of a program that loads this module sees its infer macro, whatever the
// require chain; it holds the root-option check alone and no public symbol, so no name of a user's
// meets one of its own (`ARCHITECTURE.md` section 8)
module c_import_root private !inscope

require daslib/ast
require daslib/ast_boost
require daslib/strings_boost

// the name of the function the reader macro appends to every splice (`c_import.das`
// `SPLICE_MARKER_TEXT`), which marks a module holding one (`ARCHITECTURE.md` section 8): an
// underscore and a capital, a name C99 7.1.3 reserves to the implementation, so no C program
// defines it (daslang reserves names starting `__` to itself)
let private SPLICE_MARKER = "_Cimport_splice"

// the `options stack` a converted program's root writes, the emitter's `MODULE_STACK`
// (`converter/emit.das`): the converted C's recursion and locals run on the root's context stack
let private ROOT_STACK = 8388608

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
    if (!(stack is tInt) || stack as tInt < ROOT_STACK) {
        missing |> push("options stack = {ROOT_STACK}")
    }
    let aliasing = prog._options |> find_arg("strict_aliasing")
    if (!(aliasing is tBool) || aliasing as tBool) {
        missing |> push("options strict_aliasing = false")
    }
    return <- missing
}

// The check of the root's options (`ARCHITECTURE.md` section 8): a program one of whose modules
// holds a splice fails to compile when its root does not write an option the converted C needs.
// An infer macro, not a lint macro: a root's `options lint = false` turns lint macros off.
// TEMPORARY (lookibed/daScript#116): a sticky error, since inference drops a plain `macro_error` an
// infer macro raises.
[infer_macro]
class private RootOptions : AstPassMacro {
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
