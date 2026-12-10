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

//! The module folders whose sources the gate reads, by the first part of a `require` path: the
//! fetched dasFlex and dasBison and the repository's c_runtime. daslib is not read: it requires no
//! clang binding, and its process functions are banned by name where the closure calls them.
let MODULE_FOLDERS <- [(root = "flex", folder = "fetch/dasFlex/flex"), (root = "bison", folder = "fetch/dasBison/bison"), (root = "c_runtime", folder = "c_runtime")]

// `line` of code with its `//` comment cut and the text of its string literals blanked; the code
// inside a string's `{...}` interpolation stays, since it runs
def private code_line(line : string) : string {
    return build_string() $(var writer) {
        peek_data(line) $(chars) {
            let count = length(chars)
            var in_string = false
            var depth = 0
            var at = 0
            while (at < count) {
                let ch = int(chars[at])
                if (in_string && ch == '\\' && at + 1 < count) {
                    at += 2
                    continue
                }
                if (!in_string && ch == '/' && at + 1 < count && int(chars[at + 1]) == '/') {
                    break
                }
                if (ch == '"' && depth == 0) {
                    in_string = !in_string
                } elif (in_string && ch == '{') {
                    in_string = false
                    depth++
                } elif (!in_string && depth > 0 && ch == '}') {
                    depth--
                    in_string = true
                } elif (!in_string) {
                    writer |> write_char(ch)
                }
                at++
            }
        }
    }
}

// the module paths of the `require` lines of `text`, a blank or a tab after `require`
def private required_paths(text : string) : array<string> {
    var paths : array<string>
    for (line in split(text, "\n")) {
        var inscope parts <- [for (part in split_by_chars(line, " \t")); part; where !empty(part)]
        if (length(parts) >= 2 && parts[0] == "require") {
            paths |> push(parts[1])
        }
    }
    return <- paths
}

// the file a `require` of `target` in a file of folder `folder` names by path, as a sibling module
// or in a module folder of `MODULE_FOLDERS`; "" when none holds it (daslib, a native module)
def private required_file(folder, target : string) : string {
    let name = target |> ends_with(".das") ? target : "{target}.das"
    let sibling = path_join(folder, name)
    return sibling if (fexist(sibling))
    for (module_folder in MODULE_FOLDERS) {
        let prefix = "{module_folder.root}/"
        if (starts_with(name, prefix)) {
            let file = path_join(module_folder.folder, trim_prefix(name, prefix))
            return file if (fexist(file))
        }
    }
    return ""
}

//! Findings of the file `path` and of every file it requires by path or as a sibling module,
//! and in a module folder of `MODULE_FOLDERS`, transitively, each named with `via`, the entry the
//! chain starts at: a `require` any part of whose path (`.das` dropped) is a module of
//! `BANNED_MODULES` (`cbind/cbind_boost` too), and outside comments and string literals, an
//! interpolation's code included, the name of a function of `SPAWNERS` as a whole identifier.
def check_closure(path, via : string; var checked : table<string>) {
    let canonical = get_full_file_name(path)
    return if (key_exists(checked, canonical))
    checked |> insert(canonical)
    let reached = path == via ? "" : " (required from {via})"
    let text = fread(path)
    var inscope lines <- split(text, "\n")
    for (line, line_no in lines, count(1)) {
        let code = code_line(line)
        for (spawner in SPAWNERS) {
            if (contains_word(code, spawner)) {
                gate_finding(path, line_no, "names `{spawner}`{reached}: nothing the import runs starts a process")
            }
        }
    }
    var inscope targets <- required_paths(text)
    for (target in targets) {
        var inscope parts <- [for (part in split(target, "/")); trim_suffix(part, ".das")]
        if (has_any(parts, BANNED_MODULES)) {
            gate_finding(path, "requires `{target}`{reached}: nothing the import runs requires clang or Dumper A")
        } else {
            let file = required_file(dir_name(path), target)
            if (!empty(file)) {
                check_closure(file, via, checked)
            }
        }
    }
}

// whether `parts` holds a name of `names`
def private has_any(parts, names : array<string>) : bool {
    for (part in parts) {
        return true if (has_value(names, part))
    }
    return false
}

[export]
def main : int {
    var inscope checked : table<string>
    check_closure(IMPORT_ENTRY, IMPORT_ENTRY, checked)
    return gate_verdict(ROOT)
}
