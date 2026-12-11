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
//! fetched dasFlex and dasBison, the repository's c_runtime and daslib under DASLANG_ROOT.
let MODULE_FOLDERS <- [(root = "flex", folder = "fetch/dasFlex/flex"), (root = "bison", folder = "fetch/dasBison/bison"), (root = "c_runtime", folder = "c_runtime"), (root = "daslib", folder = "{get_das_root()}/daslib")]

//! The one module of a read root the gate does not read: daslib/fio defines the process functions
//! of `SPAWNERS` themselves, so a file that calls one names it.
let UNREAD_MODULES <- ["daslib/fio"]

// what the scanner of `code_text` stands in: code, a string literal, a character literal, a `//`
// comment or a `/* */` comment
enum private Scan {
    code
    text
    character
    line_comment
    block_comment
}

// the scan state `state` past the byte `ch` (`next` the byte after it) of code, with `interpolations`
// the brace depth of each open string interpolation; true when `ch` is code
def private scan_code(ch, next : int; var state : Scan&; var interpolations : array<int>) : bool {
    if (ch == '"') {
        state = Scan.text
    } elif (ch == '\'') {
        state = Scan.character
    } elif (ch == '/' && next == '/') {
        state = Scan.line_comment
    } elif (ch == '/' && next == '*') {
        state = Scan.block_comment
    } elif (ch == '{' && !empty(interpolations)) {
        interpolations[length(interpolations) - 1]++
    } elif (ch == '}' && !empty(interpolations)) {
        let top = length(interpolations) - 1
        if (interpolations[top] == 0) {
            interpolations |> pop()
            state = Scan.text
            return false
        }
        interpolations[top]--
    }
    return state == Scan.code
}

//! `text` with its comments and the bytes of its string and character literals blanked, its line
//! breaks kept, across lines; the code of a string's `{...}` interpolation stays, since it runs.
def code_text(text : string) : string {
    return build_string() $(var writer) {
        peek_data(text) $(chars) {
            let count = length(chars)
            var state = Scan.code
            var inscope interpolations : array<int>
            var at = 0
            while (at < count) {
                let ch = int(chars[at])
                let next = at + 1 < count ? int(chars[at + 1]) : 0
                var keep = ch == '\n'
                if (state == Scan.code) {
                    keep = scan_code(ch, next, state, interpolations) || keep
                } elif ((state == Scan.text || state == Scan.character) && ch == '\\') {
                    at++
                } elif (state == Scan.text && ch == '{') {
                    interpolations |> push(0)
                    state = Scan.code
                } elif ((state == Scan.text && ch == '"') || (state == Scan.character && ch == '\'') || (state == Scan.line_comment && ch == '\n')) {
                    state = Scan.code
                } elif (state == Scan.block_comment && ch == '*' && next == '/') {
                    state = Scan.code
                    at++
                }
                writer |> write_char(keep ? ch : ' ')
                at++
            }
        }
    }
}

// the module paths of the `require` lines of `text`, a blank or a tab after `require`, the path
// past an optional `?guard` (`require ?math cbind` loads `cbind` when `math` exists)
def private required_paths(text : string) : array<string> {
    var paths : array<string>
    for (line in split(text, "\n")) {
        var inscope parts <- [for (part in split_by_chars(line, " \t")); part; where !empty(part)]
        if (length(parts) >= 2 && parts[0] == "require") {
            let guarded = starts_with(parts[1], "?")
            if (!guarded || length(parts) >= 3) {
                paths |> push(guarded ? parts[2] : parts[1])
            }
        }
    }
    return <- paths
}

// the file a `require` of `target` in a file of folder `folder` names: by path or as a sibling
// module, else in a module folder of `MODULE_FOLDERS`; "" for a bare module name no sibling file
// holds (a native module), "-" for a module path the gate does not read
def private required_file(folder, target : string) : string {
    let name = target |> ends_with(".das") ? target : "{target}.das"
    let sibling = path_join(folder, name)
    return sibling if (fexist(sibling))
    return "" if (find(target, "/") < 0 || has_value(UNREAD_MODULES, trim_suffix(target, ".das")))
    for (module_folder in MODULE_FOLDERS) {
        let prefix = "{module_folder.root}/"
        if (starts_with(name, prefix)) {
            let file = path_join(module_folder.folder, trim_prefix(name, prefix))
            return fexist(file) ? file : "-"
        }
    }
    return "-"
}

//! Findings of the file `path` and of every file it requires by path or as a sibling module,
//! and in a module folder of `MODULE_FOLDERS`, transitively, each named with `via`, the entry the
//! chain starts at: a `require` any part of whose path (`.das` dropped) is a module of
//! `BANNED_MODULES` (`cbind/cbind_boost` too, a `?guard` read past); a `require` of a module path
//! under a root the gate does not read (`dastest/...`); and outside comments and string and
//! character literals, an interpolation's code included, the name of a function of `SPAWNERS` as
//! a whole identifier.
def check_closure(path, via : string; var checked : table<string>) {
    let canonical = get_full_file_name(path)
    return if (key_exists(checked, canonical))
    checked |> insert(canonical)
    let reached = path == via ? "" : " (required from {via})"
    let text = fread(path)
    var inscope lines <- split(code_text(text), "\n")
    for (code, line_no in lines, count(1)) {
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
            if (file == "-") {
                gate_finding(path, "requires `{target}`{reached}: its module root is no folder the gate reads, so nothing the import runs requires it")
            } elif (!empty(file)) {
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
