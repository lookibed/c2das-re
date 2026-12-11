options gen2
options indenting = 4

module dumper_inputs public

require strings
require daslib/strings_boost
require daslib/fio
require daslib/cmp
require cir
require ../frontend/c_defines.das

//! What both dumpers take besides the unit (`ARCHITECTURE_DUMPER_C.md`, the inputs): the sidecar's
//! inputs, the dialect's predefined-macro table and the program root's spelling of a path. Neither
//! clang nor a process: Dumper C's closure holds this module, never `dumper_a` (`REVIEW.das`).

//! What a unit is dumped under beyond its file and dialect: the sidecar's `defines` (`-D<entry>`
//! each), its `include_dirs` (`-I<dir>` each, both passes), its `include_files` (`-include <file>`
//! each) with the entry of `include_dirs` each was found in ("" for none, the sidecar's
//! `include_found_in`) and its `program_root` ("" for the main
//! file's folder).
struct DumpInputs {
    defines : array<string>
    include_dirs : array<string>
    include_files : array<string>
    include_found_in : array<string>
    program_root : string
}

//! The file of the predefined-macro table `target` is dumped under, its dialect's.
def predefined_table(target : CirTarget) : string => predefined_path(is_msvc(target) ? "msvc" : "linux")

// `path`, a folder or a file the converter names, as clang is given it run from the root spelled
// `root`: its spelling from the root, its absolute path outside the root
def from_root(path, root, program_dir : string) : string {
    let spelled = root_spelling(path, root, program_dir)
    return empty(spelled) ? spelled_absolute(path) : spelled
}

// `path` made absolute against the working folder, its spelling kept: no link resolved, no `.` or
// `..` component dropped; a run of `/` is one separator (`<root>//main.c` is `main.c` from the root)
def spelled_absolute(path : string) : string {
    var spelled = is_absolute(path) ? path : empty(path) ? getcwd() : "{getcwd()}/{path}"
    while (find(spelled, "//") >= 0) {
        spelled = replace(spelled, "//", "/")
    }
    return spelled
}

// `path` as the build from the program root spells it: its text past the root spelled `root`
// (no `/` or `/.` at its end), then past the canonical root `program_dir`; "." for the root itself, "" for
// a path outside the root
def root_spelling(path, root, program_dir : string) : string {
    let spelled = trim_suffix(spelled_absolute(path), "/")
    var root_parts <- split(trim_suffix(spelled_absolute(root), "/"), "/")
    while (length(root_parts) > 1 && root_parts[length(root_parts) - 1] == ".") {
        root_parts |> pop()
    }
    let top_spelled = join(root_parts, "/")
    for (top in [top_spelled, trim_suffix(program_dir, "/")]) {
        if (spelled == top) {
            return "."
        } elif (starts_with(spelled, "{top}/")) {
            return slice(spelled, length(top) + 1)
        }
    }
    // a path that reaches the root by another spelling (`../wt/../root/./src/m.c`): its text past
    // the first of its folders that is the root
    let parts <- split(spelled, "/")
    for (count in range(2, length(parts))) {
        let head = join([for (at in range(count)); parts[at]], "/")
        return join([for (at in range(count, length(parts))); parts[at]], "/") if (get_full_file_name(head) == trim_suffix(program_dir, "/"))
    }
    let full = get_full_file_name(path)
    return full == trim_suffix(program_dir, "/") ? "." : starts_with(full, program_dir) ? slice(full, length(program_dir)) : ""
}

// `path`, the main file or its folder as the converter was given it, as the build from the root
// spells it given that path: its text past the canonical root `program_dir` when its spelling from
// the working folder lies there (`b/../a/main.c` from `b`), however the root is spelled; else
// `root_spelling`
def main_spelling(path, root, program_dir : string) : string {
    let spelled = trim_suffix(spelled_absolute(path), "/")
    let top = trim_suffix(program_dir, "/")
    return spelled == top ? "." : starts_with(spelled, "{top}/") ? slice(spelled, length(top) + 1) : root_spelling(path, root, program_dir)
}

//! The names Dumper C's preprocessor gives `__FILE__` and `__BASE_FILE__` another text under
//! (`frontend/ARCHITECTURE_EXPAND.md` section 36), as the program's own build from its root `root`
//! (spelled; canonical `program_dir`, `/`-ended) names them: the main file `c_path`'s name, standing
//! for that file alone, and its folder's prefix (`/`-ended), each its spelling from the root, a
//! folder `./` for the root itself, the file's first; a path outside the root keeps its name.
//! Dumper A's clang runs from the root and names them so itself (`clang_name`).
[arch(at="ARCHITECTURE_DUMPER_MACROS.md#file-macro")]
def file_macro_map(c_path, root, program_dir : string) : array<tuple<from : string; to : string>> {
    var map : array<tuple<from : string; to : string>>
    let main = main_spelling(c_path, root, program_dir)
    if (!empty(main)) {
        map |> push((from = c_path, to = main))
    }
    // a bare name's folder `.` is the frontend's alone: the native build names its headers from the folder itself
    let folder = main_spelling(find(c_path, "/") < 0 ? "" : dir_name(c_path), root, program_dir)
    if (!empty(dir_name(c_path)) && !empty(folder)) {
        map |> push((from = "{trim_suffix(dir_name(c_path), "/")}/", to = "{trim_suffix(folder, "/")}/"))
    }
    return <- map
}

//! Each sidecar include folder of `include_dirs` as the preprocessor searches it, which names the
//! headers found there as Dumper A names them: the folder as given, unless clang run from the root
//! `root` spells it as it spells the main file's folder or an earlier include folder (`.` and `./`
//! are the main folder's `.`), whose given spelling it then takes, as clang reports a header under
//! the first `-I` spelling it saw and Dumper A maps that spelling to the first folder's.
[arch(at="ARCHITECTURE_DUMPER_C.md#inputs")]
def include_search(c_path, root, program_dir : string; include_dirs : array<string>) : array<string> {
    let main_dir = dir_name(c_path)
    let main_clang = main_spelling(main_dir, root, program_dir)
    var inscope seen <- [(clang = trim_suffix(empty(main_clang) ? spelled_absolute(main_dir) : main_clang, "/"), given = empty(main_dir) ? "." : main_dir)]
    var search : array<string>
    search |> reserve(length(include_dirs))
    seen |> reserve(length(include_dirs) + 1)
    for (dir in include_dirs) {
        let clang = trim_suffix(from_root(dir, root, program_dir), "/")
        let earlier = find_index_if(seen) $(folder) => folder.clang == clang
        search |> push(earlier >= 0 ? seen[earlier].given : dir)
        seen |> push((clang = clang, given = dir))
    }
    return <- search
}

//! `file_macro_map` of the main file `c_path` with a prefix for each sidecar include folder of
//! `include_dirs` as the preprocessor searches it (`include_search`, `/`-ended) to its spelling
//! from the root `root` (`from_root`), the spelling clang run from the root with `-I<that>` gives
//! `__FILE__`; the main file's own entry first, then the prefixes the longest first, so a header is
//! named by the deepest folder that holds it, as Dumper A names a file by its longest prefix.
[arch(at="ARCHITECTURE_DUMPER_C.md#inputs")]
def program_macro_map(c_path, root, program_dir : string; include_dirs : array<string>) : array<tuple<from : string; to : string>> {
    var map <- file_macro_map(c_path, root, program_dir)
    let search <- include_search(c_path, root, program_dir, include_dirs)
    map |> reserve(length(map) + length(include_dirs))
    for (dir, searched in include_dirs, search) {
        map |> push((from = "{trim_suffix(searched, "/")}/", to = "{trim_suffix(from_root(dir, root, program_dir), "/")}/"))
    }
    // the whole-name entry of the main file stays first; the prefixes after it, the longest first
    let first = !empty(map) && !ends_with(map[0].from, "/") ? 1 : 0
    var inscope prefixes <- [for (at in range(first, length(map))); map[at]]
    sort(prefixes) <| cmp_by(-length(_.from))
    map |> resize(first)
    map |> push_from(prefixes)
    return <- map
}

//! A dumper run in the caller's process, given a unit, its target, Dumper A's clang (unused by Dumper
//! C) and its inputs, filling the tree or naming its failure: `dumper_c.das`'s `dumper_c_tu`, which a
//! host that loads dasFlex and dasBison hands `pipeline.das`'s `convert`.
typedef DumperCFn = function<(c_path : string; target : CirTarget; clang : string; inputs : DumpInputs; var tu : CirTu; var error : string&) : void>
