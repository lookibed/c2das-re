options gen2
options stack = 1048576

require strings
require daslib/fio
require cir
require dumper_inputs
require dumper_c

//! The child `pipeline.das` runs for `--dumper c` (`ARCHITECTURE_DUMPER_C.md`), a thin command line
//! over `dumper_c_tu`: `daslang -load_module dasCRuntime -load_module c_runtime -load_module
//! fetch/dasFlex -load_module fetch/dasBison converter/dumper_c_main.das -- <file.c> <linux|msvc>
//! <clang> <out.cir.json> [<program root>] [--define <entry>] [--include-dir <folder>]
//! [--include-file <file>]` writes the unit's C-IR text to `<out.cir.json>` and exits 0, or prints
//! why it failed and exits 1; the program root is the sidecar's `program_root` ("" or none: the
//! file's folder), and each option, repeated in order, one entry of the sidecar's `defines`,
//! `include_dirs` or `include_files`.

let USAGE = "usage: dumper_c_main.das -- <file.c> <linux|msvc> <clang> <out.cir.json> [<program root>] [--define <entry>] [--include-dir <folder>] [--include-file <file>]\n"

// the inputs the arguments past the four positional ones at `from` of `args` name: the program
// root when the first does not start with `--`, then the options; false on an unknown option or
// one without its value
def private parse_inputs(args : array<string>; from : int; var inputs : DumpInputs) : bool {
    var at = from
    if (at < length(args) && !starts_with(args[at], "--")) {
        inputs.program_root = args[at]
        at++
    }
    while (at + 1 < length(args)) {
        if (args[at] == "--define") {
            inputs.defines |> push(args[at + 1])
        } elif (args[at] == "--include-dir") {
            inputs.include_dirs |> push(args[at + 1])
        } elif (args[at] == "--include-file") {
            inputs.include_files |> push(args[at + 1])
        } else {
            return false
        }
        at += 2
    }
    return at == length(args)
}

[export]
def main : int {
    let args <- get_command_line_arguments()
    var at = 0
    while (at < length(args) && args[at] != "--") {
        at++
    }
    var inputs : DumpInputs
    if (at + 4 >= length(args) || !parse_inputs(args, at + 5, inputs)) {
        print(USAGE)
        return 1
    }
    var tu : CirTu
    var error : string
    dumper_c_tu(args[at + 1], target_by_name(args[at + 2]), args[at + 3], inputs, tu, error)
    if (!empty(error)) {
        print("dumper C: {error}\n")
        delete_tu(tu)
        return 1
    }
    let written = fwrite(args[at + 4], write_cir(tu))
    delete_tu(tu)
    if (!written) {
        print("dumper C: cannot write {args[at + 4]}\n")
    }
    return written ? 0 : 1
}
