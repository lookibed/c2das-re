options gen2

module sidecar public

require strings
require daslib/strings_boost
require daslib/fio
require daslib/json_boost
require cir
require ../frontend/c_defines.das

//! The per-project `.c2das` file: every judgment the pipeline cannot derive from the C source
//! (docs/very-detailed-plan.md section 4.4). JSON; a key the row that needs it adds.

struct Sidecar {
    // records read and written as bytes at clang's offsets, never laid out by das: the packed
    // disk types, by tag or typedef name
    marshal : table<string>
    // the module's `options stack` when a function calls alloca (0: the default), and the bytes
    // of each such function's arena (0: the default)
    stack : int
    alloca_limit : int
    // how the body writes a scalar or pointer parameter it assigns, steps or takes the address
    // of: `in-place` (the parameter itself) or `copy` (a local copy); "" when the key is absent
    param_writes : string
    // how a canonical counting `for` is spelled: `range` (a das range loop) or `while` (the
    // `while` form every other `for` takes); "" when the key is absent
    loops : string
    // how the address of a member at offset 0 is spelled: `addr` (`addr(p.f)`) or `reinterpret` (the
    // containing pointer reinterpreted, `reinterpret<F?>(p)`); "" when the key is absent
    first_member : string
    // how a dense switch is dispatched: `chain` (its cases tested in turn) or `goto` (a jump table of
    // das labels, `goto int(_cond) + base`); "" when the key is absent
    switch_dispatch : string
    // whether converted functions keep das's null and range checks: `safe` (they panic on a null
    // dereference or an index past its array) or `off` (`unsafe_deref` and
    // `hint(unsafe_range_check)` on every converted function); "" when the key is absent
    checks : string
    // how `&a[k]` of an array spells an index that is a plain load: `call` (`addr(a[0]) +
    // end_index(k, N)`) or `inline` (`k == N ? addr(a[0]) + N : addr(a[k])`, no call per access);
    // "" when the key is absent
    past_end : string
    // how an expansion of a function-like macro is spelled: `fold` (a call of the macro's
    // `[c_macro] def` where its verdict allows) or `expand` (the expansion's C, every site); "" when
    // the key is absent
    fn_macros : string
    // the macros clang defines for the dump, each `NAME`, `NAME=value` or `NAME(params)=value`,
    // passed as `-D<entry>`
    defines : array<string>
    // the trailing array members the program indexes past their length (C89's `int a[1]` over a
    // larger allocation), each `Record.field`, by tag or typedef name: their accesses go through a
    // pointer with no range check
    over_indexed : array<string>
    // the array members the program indexes one element past either end, into the members on
    // either side of them (Doom's `visplane_t.top[-1]` is its `pad1`), each `Record.field`, by tag or
    // typedef name: their accesses go through a pointer with no range check
    padded : array<string>
    // the array-of-arrays members whose inner index the program takes past a row's end into the
    // next row (Quake's `texinfo_t.vecs[0][j]` for `j < 8` over `float vecs[2][4]`), each
    // `Record.field`, by tag or typedef name: an inner index goes through the row's decay with no
    // range check
    flat_indexed : array<string>
    // how a program of several files lays out its modules: `source` (a module per C file, mutually
    // dependent files one module of fragments), `source-cut` (a module per C file, the cycles cut
    // by late binding) or `single` (one module); "" when the key is absent
    layout : string
    // the cycle cut of the `source-cut` layout (`converter/ARCHITECTURE_LAYOUT.md`): the weight
    // above which an edge is never cut (-1: none), the symbols never cut, the groups of units kept
    // in one module, the symbols always cut, and the profile of call counts (a path beside the
    // sidecar, "" for none)
    layout_threshold : int64 = -1l
    layout_keep_symbols : array<string>
    layout_keep_units : array<array<string>>
    layout_cut : array<string>
    layout_profile : string
    // the folders clang searches for `#include`, each passed as `-I<dir>` to both passes of the
    // dumper, in order; absolute (a relative entry is read beside the sidecar)
    include_dirs : array<string>
    // the headers clang reads before the main file, each passed as `-include <file>` to both passes
    // of the dumper, in order; absolute (a relative entry is found as clang's `-include` finds it,
    // beside the sidecar, then in `include_dirs` in order)
    include_files : array<string>
    // for each of `include_files`, the entry of `include_dirs` it was found in, "" for one found
    // beside the sidecar; an absolute entry is found in the first include folder whose search for
    // its name past that folder reaches it, as the program's build that passes it by that name
    include_found_in : array<string>
    // the folder whose files are the program's (`converter/ARCHITECTURE_DUMPER.md`, the file
    // policy), absolute; "" for the main file's own folder
    program_root : string
    // whether every module of the program carries `options solid_context` (a global and a
    // function reached by index, never a lookup by name): false only for code another context
    // runs or a patch reloads, which the option forbids
    solid_context : bool = true
    // whether the entry module pins the cached JIT's build to one unit (`options
    // jit_split_modules = 0`, the piece `c_runtime/c_jit_build`), keeping inlining across modules
    jit_whole_program : bool = false
    // whether the program keeps the JIT's and the exe's typed aliasing model; false writes
    // `options strict_aliasing = false` into the entry module (`ARCHITECTURE_TIERS.md` section 9)
    strict_aliasing : bool = false
    // whether a direct call of a pure `static` helper (`return <expr>` or the clamp shape over
    // integer and floating parameters) is spelled as the helper's expression at the call site
    inline_helpers : bool = false
    // the function-like macros whose expansions stay expanded, never a call of their `[c_macro] def`
    no_fold : array<string>
    // the forms of `FORMS` spelled as before they were introduced
    // (`ARCHITECTURE_EMITTER_TEXT.md#forms-off`)
    forms_off : array<string>
}

//! The keys a sidecar may hold; any other is refused naming it.
let SIDECAR_KEYS <- ["marshal", "stack", "alloca_limit", "param_writes", "loops", "first_member", "switch_dispatch", "layout", "defines", "over_indexed", "padded", "flat_indexed", "include_dirs", "include_files", "program_root", "solid_context", "checks", "jit_whole_program", "past_end", "inline_helpers", "strict_aliasing", "no_fold", "fn_macros", "forms_off"]

//! The values of the `param_writes` key and of the converter's `--param-writes`.
let PARAM_WRITES <- ["in-place", "copy"]

//! Whether `mode` is a value of `param_writes`.
def is_param_writes(mode : string) : bool => has_value(PARAM_WRITES, mode)

//! The values of the `loops` key and of the converter's `--loops`.
let LOOPS <- ["range", "while"]

//! Whether `mode` is a value of `loops`.
def is_loops(mode : string) : bool => has_value(LOOPS, mode)

//! The values of the `first_member` key and of the converter's `--first-member`.
let FIRST_MEMBER <- ["addr", "reinterpret"]

//! Whether `mode` is a value of `first_member`.
def is_first_member(mode : string) : bool => has_value(FIRST_MEMBER, mode)

//! The values of the `switch_dispatch` key and of the converter's `--switch-dispatch`.
let SWITCH_DISPATCH <- ["chain", "goto", "table"]

//! Whether `mode` is a value of `switch_dispatch`.
def is_switch_dispatch(mode : string) : bool => has_value(SWITCH_DISPATCH, mode)

//! The values of the `checks` key and of the converter's `--checks`.
let CHECKS <- ["safe", "off"]

//! Whether `mode` is a value of `checks`.
def is_checks(mode : string) : bool => has_value(CHECKS, mode)

//! The values of the `past_end` key and of the converter's `--past-end`.
let PAST_END <- ["call", "inline"]

//! Whether `mode` is a value of `past_end`.
def is_past_end(mode : string) : bool => has_value(PAST_END, mode)

//! The values of the `fn_macros` key and of the converter's `--fn-macros`.
let FN_MACROS <- ["fold", "expand"]

//! The `fn_macros` value a conversion takes when neither `--fn-macros` nor the sidecar gives one.
let FN_MACROS_DEFAULT = "fold"

//! Whether `mode` is a value of `fn_macros`.
def is_fn_macros(mode : string) : bool => has_value(FN_MACROS, mode)

//! The forms the `forms_off` key and the converter's `--forms-off` take: `pointer_steps` spells a
//! pointer's step and compound store `p = p + n` (P9.9's `p++` and `p += n` off), `ranged_loops`
//! keeps a range loop to `<` over locals and constants (P9.23's `<=` and global or member bounds
//! off, P9.24's summaries with them), `c_switch` spells a switch's tiers (P9.12's `c_switch` off).
let FORMS <- ["pointer_steps", "ranged_loops", "c_switch"]

//! Whether `form` is a value of `forms_off`.
def is_form(form : string) : bool => has_value(FORMS, form)

//! Why the comma-separated `forms` the converter's `--forms-off` takes is refused, "" when each is a
//! value of `FORMS` (or `forms` is empty).
def forms_off_error(forms : string) : string {
    for (form in split(forms, ",")) {
        if (!empty(forms) && !is_form(form)) {
            return "--forms-off takes {join(FORMS, ", ")}, comma-separated, not `{form}`"
        }
    }
    return ""
}

//! The values of the `layout` key and of the converter's `--layout`.
let LAYOUTS <- ["source", "source-cut", "single"]

//! Whether `mode` is a value of `layout`.
def is_layout(mode : string) : bool => has_value(LAYOUTS, mode)

//! The sidecar a C file converts under: `given` when it is not empty, else `<stem>.c2das` beside the
//! file, else `.c2das` in its folder; "" when none exists.
def find_sidecar(c_path : string; given : string) : string {
    if (!empty(given)) {
        return given
    }
    let dir = dir_name(c_path)
    let name = base_name(c_path)
    let dot = find(name, ".")
    let own = path_join(dir, "{dot < 0 ? name : slice(name, 0, dot)}.c2das")
    if (fexist(own)) {
        return own
    }
    let folder_wide = path_join(dir, ".c2das")
    return fexist(folder_wide) ? folder_wide : ""
}

//! The JSON document in the file at `path`; null with `error` naming the path when the file
//! is missing, empty or not JSON.
def read_json_file(path : string; var error : string&) : JsonValue? {
    var js = read_json(fread(path), error)
    if (js == null) {
        error = "{path}: {error}"
    }
    return js
}

//! The count a JSON value spells as one or more decimal digits, else -1.
def json_count(js : JsonValue?) : int64 {
    let text = write_json(js)
    return is_digit_run(text, 0) ? to_int64(text) : -1l
}

// the strings of the list `js` appended to `out`, else in `error` what `what` holds instead
def private strings_of(js : JsonValue?; what : string; var out : array<string>; var error : string&) {
    if (!(js is _array)) {
        error = "{what} is a list of strings, not {write_json(js)}"
        return
    }
    out |> reserve(length(out) + length(js as _array))
    for (item in js as _array) {
        if (!(item is _string) || empty(item ?? "")) {
            error = "{what} holds strings, not {write_json(item)}"
            return
        }
        out |> push(item ?? "")
    }
}

// the `layout` key: a mode, or an object with `mode`, `threshold`, `keep_together`, `cut` and
// `profile`
def private read_layout(js : JsonValue?; path : string; var side : Sidecar; var error : string&) {
    let modes = "\"source\", \"source-cut\" or \"single\""
    if (js is _string) {
        side.layout = js ?? ""
        if (!is_layout(side.layout)) {
            error = "{path}: `layout` is {modes}, or an object, not {write_json(js)}"
            side.layout = ""
        }
        return
    }
    if (!(js is _object)) {
        error = "{path}: `layout` is {modes}, or an object, not {write_json(js)}"
        return
    }
    for (key in keys(js as _object)) {
        if (!has_value(["mode", "threshold", "keep_together", "cut", "profile"], key)) {
            error = "{path}: `layout.{key}` is no key of `layout` (mode, threshold, keep_together, cut, profile)"
            return
        }
    }
    let mode = js?["mode"] ?? ""
    if (key_exists(js, "mode") && !is_layout(mode)) {
        error = "{path}: `layout.mode` is {modes}, not {write_json(js?["mode"])}"
        return
    }
    side.layout = mode
    if (key_exists(js, "threshold")) {
        let threshold = js?["threshold"]
        let count = json_count(threshold)
        if (count < 0l) {
            error = "{path}: `layout.threshold` is a count of 0 or more, not {write_json(threshold)}"
            return
        }
        side.layout_threshold = count
    }
    if (key_exists(js, "keep_together")) {
        let keep = js?["keep_together"]
        if (!(keep is _array)) {
            error = "{path}: `layout.keep_together` is a list of symbols and lists of file stems, not {write_json(keep)}"
            return
        }
        for (item in keep as _array) {
            if (item is _string && !empty(item ?? "")) {
                side.layout_keep_symbols |> push(item ?? "")
            } else {
                var inscope group : array<string>
                strings_of(item, "{path}: `layout.keep_together`'s group", group, error)
                if (!empty(error)) {
                    return
                }
                side.layout_keep_units |> emplace(group)
            }
        }
    }
    if (key_exists(js, "cut")) {
        strings_of(js?["cut"], "{path}: `layout.cut`", side.layout_cut, error)
        if (!empty(error)) {
            return
        }
    }
    if (key_exists(js, "profile")) {
        let profile = js?["profile"]
        if (!(profile is _string) || empty(profile ?? "")) {
            error = "{path}: `layout.profile` is a file name, not {write_json(profile)}"
            return
        }
        side.layout_profile = path_join(dir_name(path), profile ?? "")
    }
}

// `name` read beside the sidecar at `path`: itself when absolute; a relative one under the sidecar's
// folder with that folder's `.` components dropped, so an entry keeps the spelling the sidecar writes
// it by however the sidecar's own path is spelled (`inc` for `p.c2das`, `./p.c2das` and `sub/./p.c2das`
// alike, `./inc` where the sidecar writes `./inc`)
def private beside(path, name : string) : string {
    let folder = join([for (part in split(dir_name(path), "/")); part; where part != "."], "/")
    return is_absolute(name) || empty(folder) ? name : path_join(folder, name)
}

// the entry of `dirs` clang's `-include` search finds the forced include `name` in, read beside the
// sidecar at `path`, and the name past that folder: "" when the file is beside the sidecar (the
// working folder of the program's build, searched first), in no folder (clang's error names it) or
// only among the own libc headers, the system folder searched last (the name then that header's path);
// an absolute `name` is the path of a file in the first folder whose search for its name past that
// folder reaches the file, as the program's build that passes the file by that name finds it
def private forced_include_folder(path, name : string; dirs : array<string>) : tuple<dir : string; name : string> {
    if (!is_absolute(name)) {
        if (fexist(beside(path, name))) {
            return (dir = "", name = name)
        }
        let found = find_index_if(dirs) $(dir) => fexist(path_join(dir, name))
        let system = path_join(get_full_file_name(own_include_dir()), name)
        return (dir = found >= 0 ? dirs[found] : "", name = found < 0 && fexist(system) ? system : name)
    }
    for (dir in dirs) {
        let folder = "{trim_suffix(dir, "/")}/"
        continue if (!starts_with(name, folder))
        let rest = name |> trim_prefix(folder)
        let first = find_index_if(dirs) $(d) => fexist(path_join(d, rest))
        if (first >= 0 && get_full_file_name(path_join(dirs[first], rest)) == get_full_file_name(name)) {
            return (dir = dirs[first], name = rest)
        }
    }
    return (dir = "", name = name)
}

// the path of the forced include `found` of the sidecar at `path` (`forced_include_folder`)
def private forced_include_path(path : string; found : tuple<dir : string; name : string>) : string => empty(found.dir) ? beside(path, found.name) : path_join(found.dir, found.name)

//! The path of the forced include `name` of the sidecar at `path` whose include folders are `dirs`
//! (each read beside it): the file clang's `-include` search finds, beside the sidecar, in `dirs` in
//! order or among the own libc headers, else `name` read beside the sidecar.
def forced_include_file(path, name : string; dirs : array<string>) : string => forced_include_path(path, forced_include_folder(path, name, dirs))

// why the sidecar document `js` at `path` is refused before its keys are read: it is no object, or
// it holds a key outside `SIDECAR_KEYS`; "" when neither
def private shape_error(js : JsonValue?; path : string) : string {
    if (!(js is _object)) {
        return "{path}: a sidecar is a JSON object, not {write_json(js)}"
    }
    for (key in keys(js as _object)) {
        if (!has_value(SIDECAR_KEYS, key)) {
            return "{path}: `{key}` is no sidecar key ({join(SIDECAR_KEYS, ", ")})"
        }
    }
    return ""
}

// the list of strings `Record.field` under key `key` into `out`; a value that is no list or an entry
// of another shape is refused naming the key
def private read_members(js : JsonValue?; path, key : string; var out : array<string>; var error : string&) {
    if (!key_exists(js, key)) {
        return
    }
    let list = js?[key]
    if (!(list is _array)) {
        error = "{path}: `{key}` is a list of strings `Record.field`, not {write_json(list)}"
        return
    }
    out |> reserve(length(out) + length(list as _array))
    for (entry in list as _array) {
        let name = entry is _string ? entry ?? "" : ""
        let dot = find(name, ".")
        if (dot <= 0 || dot == length(name) - 1 || find(name, ".", dot + 1) >= 0) {
            error = "{path}: `{key}` holds strings `Record.field`, not {write_json(entry)}"
            return
        }
        out |> push(name)
    }
}

// the `no_fold` list of macro names into `out`; a value that is no list of identifiers is refused
// naming the key (a name no macro of the program takes is the emitter's refusal)
def private read_macro_names(js : JsonValue?; path : string; var out : array<string>; var error : string&) {
    if (!key_exists(js, "no_fold")) {
        return
    }
    let list = js?["no_fold"]
    if (!(list is _array)) {
        error = "{path}: `no_fold` is a list of macro names, not {write_json(list)}"
        return
    }
    out |> reserve(length(out) + length(list as _array))
    for (entry in list as _array) {
        let name = entry is _string ? entry ?? "" : ""
        var ident = !empty(name) && !is_number(first_character(name))
        peek_data(name) $(b) {
            for (c in b) {
                ident = ident && (is_alpha(int(c)) || is_number(int(c)) || int(c) == '_')
            }
        }
        if (!ident) {
            error = "{path}: `no_fold` holds macro names, not {write_json(entry)}"
            return
        }
        out |> push(name)
    }
}

// the `include_dirs`, `include_files` and `program_root` keys, each path read beside the sidecar at
// `path`
def private read_inputs(js : JsonValue?; path : string; var side : Sidecar; var error : string&) {
    if (key_exists(js, "include_dirs")) {
        var inscope dirs : array<string>
        strings_of(js?["include_dirs"], "{path}: `include_dirs`", dirs, error)
        side.include_dirs |> push_from([for (dir in dirs); beside(path, dir)])
    }
    if (key_exists(js, "include_files")) {
        var inscope files : array<string>
        strings_of(js?["include_files"], "{path}: `include_files`", files, error)
        side.include_files |> reserve(length(side.include_files) + length(files))
        side.include_found_in |> reserve(length(side.include_found_in) + length(files))
        for (f in files) {
            let found = forced_include_folder(path, f, side.include_dirs)
            side.include_files |> push(forced_include_path(path, found))
            side.include_found_in |> push(found.dir)
        }
    }
    if (key_exists(js, "program_root")) {
        let root = js?["program_root"]
        if (!(root is _string) || empty(root ?? "")) {
            error = "{path}: `program_root` is a folder name, not {write_json(root)}"
        } else {
            side.program_root = beside(path, root ?? "")
        }
    }
}

// the boolean `key` into `field` when present, else `field` kept; a value of another shape refused
// naming the key
def private read_flag(js : JsonValue?; path, key : string; var field : bool&; var error : string&) {
    let value = js?[key]
    if (key_exists(js, key) && !(value is _bool)) {
        error = "{path}: `{key}` is true or false, not {write_json(value)}"
    } elif (key_exists(js, key)) {
        field = value ?? field
    }
}

// a key whose value is one of `modes` into `field`, left "" when the key is absent
def private read_mode(js : JsonValue?; path, key : string; modes : array<string>; var field : string&; var error : string&) {
    let value = js?[key] ?? ""
    if (key_exists(js, key) && !has_value(modes, value)) {
        let quoted = join([for (m in modes); "\"{m}\""], " or ")
        error = "{path}: `{key}` is {quoted}, not {write_json(js?[key])}"
    } else {
        field = value
    }
}

// the `forms_off` list into `out`; a value that is no list of `FORMS` is refused naming the key
def private read_forms(js : JsonValue?; path : string; var out : array<string>; var error : string&) {
    if (!key_exists(js, "forms_off")) {
        return
    }
    let list = js?["forms_off"]
    let quoted = join([for (f in FORMS); "\"{f}\""], ", ")
    if (!(list is _array)) {
        error = "{path}: `forms_off` is a list of {quoted}, not {write_json(list)}"
        return
    }
    out |> reserve(length(out) + length(list as _array))
    for (entry in list as _array) {
        if (!(entry is _string) || !is_form(entry ?? "")) {
            error = "{path}: `forms_off` holds {quoted}, not {write_json(entry)}"
            return
        }
        out |> push(entry ?? "")
    }
}

//! Reads a sidecar file; `error` names a file that is not JSON, a key it does not know or a key of
//! the wrong shape.
def read_sidecar(path : string; var error : string&) : Sidecar {
    var side = Sidecar()
    if (empty(path)) {
        return <- side
    }
    var js = read_json_file(path, error)
    if (js == null) {
        return <- side
    }
    error = shape_error(js, path)
    if (!empty(error)) {
        delete_json(js)
        return <- side
    }
    // `?[]` of a missing key is json_boost's null sentinel, never null: `key_exists` tells
    let marshal = js?["marshal"]
    if (key_exists(js, "marshal") && !(marshal is _array)) {
        error = "{path}: `marshal` is a list of type names"
    } elif (key_exists(js, "marshal")) {
        for (name in marshal as _array) {
            side.marshal |> insert(name ?? "")
        }
    }
    side.stack = int(js?["stack"] ?? 0l)
    side.alloca_limit = int(js?["alloca_limit"] ?? 0l)
    read_mode(js, path, "param_writes", PARAM_WRITES, side.param_writes, error)
    read_mode(js, path, "loops", LOOPS, side.loops, error)
    read_mode(js, path, "first_member", FIRST_MEMBER, side.first_member, error)
    read_mode(js, path, "switch_dispatch", SWITCH_DISPATCH, side.switch_dispatch, error)
    read_mode(js, path, "checks", CHECKS, side.checks, error)
    read_mode(js, path, "past_end", PAST_END, side.past_end, error)
    read_mode(js, path, "fn_macros", FN_MACROS, side.fn_macros, error)
    if (key_exists(js, "layout")) {
        read_layout(js?["layout"], path, side, error)
    }
    let defines = js?["defines"]
    if (key_exists(js, "defines") && !(defines is _array)) {
        error = "{path}: `defines` is a list of strings `NAME`, `NAME=value` or `NAME(params)=value`, not {write_json(defines)}"
    } elif (key_exists(js, "defines")) {
        for (entry in defines as _array) {
            if (!(entry is _string) || !is_define(entry ?? "")) {
                error = "{path}: `defines` holds strings `NAME`, `NAME=value` or `NAME(params)=value`, not {write_json(entry)}"
                break
            }
            side.defines |> push(entry ?? "")
        }
    }
    read_flag(js, path, "solid_context", side.solid_context, error)
    read_flag(js, path, "jit_whole_program", side.jit_whole_program, error)
    read_flag(js, path, "inline_helpers", side.inline_helpers, error)
    read_flag(js, path, "strict_aliasing", side.strict_aliasing, error)
    read_inputs(js, path, side, error)
    read_members(js, path, "over_indexed", side.over_indexed, error)
    read_members(js, path, "padded", side.padded, error)
    read_members(js, path, "flat_indexed", side.flat_indexed, error)
    read_macro_names(js, path, side.no_fold, error)
    read_forms(js, path, side.forms_off, error)
    delete_json(js)
    return <- side
}
