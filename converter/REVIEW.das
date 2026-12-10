options gen2

require strings
require daslib/fio
require daslib/strings_boost
require dastest/review_gate

// The mechanical half of converter/REVIEW.md (contract: REVIEW_COMMON.md at the repo root).
// Run from the repo root: daslang converter/REVIEW.das - exit 0 clean, 1 with findings.

let private ROOT = "converter"

//! The entry of the import's closure: Dumper C's driver, whose `dumper_c_tu` the import calls.
let IMPORT_ENTRY = "converter/dumper_c.das"

//! The modules no file of the closure requires: the clang binding and Dumper A, which requires it.
let BANNED_MODULES <- ["cbind", "dumper_a"]

//! The functions that start a process, which no file of the closure names.
let SPAWNERS <- ["popen", "popen_binary", "popen_timeout", "popen_argv", "popen_argv_pipe", "spawn_process", "spawn_argv", "with_process", "run_and_capture", "executable_on_path", "system"]

// `line` of code with its comment cut and the text of its string literals dropped
def private code_line(line : string) : string {
    var inscope parts <- split(strip_line_comments(line), "\"")
    return join([for (part, at in parts, count()); at % 2 == 0 ? part : ""], "\"")
}

// the file a `require` of `target` in a file of folder `folder` names by path or as a sibling
// module, "" when a module folder or daslib resolves it
def private required_file(folder, target : string) : string {
    let file = path_join(folder, target |> ends_with(".das") ? target : "{target}.das")
    return fexist(file) ? file : ""
}

//! Findings of the file `path` and of every file it requires by path or as a sibling module,
//! transitively, each named with `via`, the entry the chain starts at: a `require` of a module of
//! `BANNED_MODULES` (its last path part, `.das` dropped), and outside comments and string literals
//! the name of a function of `SPAWNERS` as a whole identifier, called or not.
def check_closure(path, via : string; var checked : table<string>) {
    let canonical = get_full_file_name(path)
    return if (key_exists(checked, canonical))
    checked |> insert(canonical)
    let reached = path == via ? "" : " (required from {via})"
    var inscope lines <- split(fread(path), "\n")
    for (line, line_no in lines, count(1)) {
        let code = code_line(line)
        for (spawner in SPAWNERS) {
            if (contains_word(code, spawner)) {
                gate_finding(path, line_no, "names `{spawner}`{reached}: nothing the import runs starts a process")
            }
        }
    }
    for (target in das_requires(path)) {
        let module_name = trim_suffix(base_name(target), ".das")
        if (has_value(BANNED_MODULES, module_name)) {
            gate_finding(path, "requires `{target}`{reached}: nothing the import runs requires clang or Dumper A")
        } else {
            let file = required_file(dir_name(path), target)
            if (!empty(file)) {
                check_closure(file, via, checked)
            }
        }
    }
}

[export]
def main : int {
    var inscope checked : table<string>
    check_closure(IMPORT_ENTRY, IMPORT_ENTRY, checked)
    return gate_verdict(ROOT)
}
