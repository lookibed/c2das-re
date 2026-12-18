options gen2
options indenting = 4
// the frontend's walks run deeper than das's default stack, as in `converter/dumper_c_main.das`
options stack = 1048576

//! The translator page's program (web/ARCHITECTURE.md section 8): Dumper C, c2das-re's own C
//! frontend, and the emitter behind a request in the in-memory file system, compiled to wasm64 and
//! driven by daslang's web lifecycle (the build stages this file beside the converter's and the
//! frontend's modules). It has no window: each animation frame it looks for `/io/go`, reads the C
//! unit `/io/<name>` (`/io/name` holds the file's own name: its stem prefixes the unit's static
//! functions), dumps it under the sidecar `/io/sidecar.c2das`, emits from the tree as the CLI does,
//! and answers with `/io/out.das` or `/io/out.err`, then `/io/done`; with `/io/want_cir` present it
//! also writes the unit's C-IR text to `/io/out.cir.json`. A desktop run (`main`) answers one
//! request in the folder its first argument names, `/io` without one, and ends.

require daslib/clargs
require daslib/fio
require strings
require cir
require dumper_inputs
require dumper_c
require cir_emit
require sidecar

var private io_dir = "/io"

def private io(name : string) : string => "{io_dir}/{name}"

// why `name` cannot name the request's C unit, "" when it can: a plain `.c` file name in the folder
def private name_error(name : string) : string {
    if (length(name) < 3 || find(name, "/") >= 0 || !ends_with(name, ".c")) {
        return "request: /io/name holds `{name}`, not a C file's plain name (x.c)"
    }
    return fexist(io(name)) ? "" : "request: no C unit at {io(name)}"
}

// the C unit dumped and emitted under `side`; the module, or `error`; its C-IR in `cir_text` when
// `want_cir`
def private convert_unit(c_path : string; side : Sidecar; want_cir : bool; var cir_text : string&; var error : string&) : string {
    let inputs = DumpInputs(defines := side.defines, include_dirs := side.include_dirs, include_files := side.include_files, include_found_in := side.include_found_in, program_root = side.program_root)
    var tu : CirTu
    var dump_error : string
    dumper_c_tu(c_path, target_by_name("linux"), "", inputs, tu, dump_error)
    if (!empty(dump_error)) {
        delete_tu(tu)
        error = "dumper: {dump_error}"
        return ""
    }
    if (want_cir) {
        cir_text = write_cir(tu)
    }
    let emitted <- tu_to_das(tu, side)
    error = emitted.error
    return emitted.das_text
}

// one request: the C unit and the sidecar the page wrote, the module or the error back
def private answer {
    for (f in fixed_array("go", "out.das", "out.err", "out.cir.json")) {
        remove(io(f))
    }
    let started = ref_time_ticks()
    let name = fexist(io("name")) ? fread(io("name")) : ""
    var error = name_error(name)
    var side_error : string
    let side <- read_sidecar(io("sidecar.c2das"), side_error)
    if (empty(error) && !empty(side_error)) {
        error = "sidecar: {side_error}"
    }
    if (empty(error)) {
        var cir_text : string
        let das_text = convert_unit(io(name), side, fexist(io("want_cir")), cir_text, error)
        if (!empty(cir_text)) {
            fwrite(io("out.cir.json"), cir_text)
        }
        if (empty(error)) {
            fwrite(io("out.das"), das_text)
        }
    }
    if (!empty(error)) {
        fwrite(io("out.err"), error)
    }
    fwrite(io("done"), "{get_time_usec(started)}\n")
}

[export]
def init {
    mkdir_rec(io_dir)
    print("translator: ready\n")
}

[export]
def update : bool {
    if (fexist(io("go"))) {
        answer()
    }
    return true
}

[export]
def shutdown {
    pass
}

// a desktop run answers one request already in the folder and ends
[export]
def main {
    let args <- get_user_args()
    if (!empty(args)) {
        io_dir = args[0]
    }
    init()
    update()
}
