options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require daslib/rtti
require math
require ../emit.das
require ../cir.das

//! The tables of `emit.das` (`AOT_CXX_CONTEXT_NAMES`, `AOT_CXX_TYPE_NAMES`, `AOT_CXX_MODULE_NAMES`) are
//! re-derived here from daslang's AOT generator under DASLANG_ROOT, so a pin whose writers spell a
//! new name fails this test. The extraction rule (converter/ARCHITECTURE_EMITTER.md): every
//! identifier in a string literal the writers write, its interpolations `{..}`, its escapes, its
//! C++ comments, its C++ string literals and its `DAS_COMMENT(..)` removed, minus C++ keywords, names
//! that start with `__`, and names written after `.`, `->` or `::`. The context code's writers:
//! the `write(w, "..")` literals of `daslib/aot_standalone.das` and its `class_name = ".."`, every
//! literal of `daslib/c_api_header.das` `write_cpp_section`, the `write` literals of `daslib/aot_cpp.das`
//! `ArgsConverter`, `registerAotCpp`, `dumpRegisterAot`, `preVisitStructure` and `preVisitEnumeration`.
//! The type spellings: for each das type a converted program holds (`EMITTED_SCALARS`,
//! `EMITTED_CONSTRUCTORS`), its C++ spelling per `aot_cpp.das` `type_cpp_names` / `describeCppTypeEx`;
//! the table holds no other name. The module names: every c_runtime module, and the emitter's own `require`
//! pieces outside c_runtime.

let private CXX_KEYWORDS <- {"alignas", "alignof", "and", "auto", "bool", "break", "case", "catch", "char", "class", "const", "constexpr", "continue", "decltype", "default", "define", "delete", "do", "double", "else", "endif", "enum", "explicit", "extern", "false", "float", "for", "friend", "goto", "if", "ifdef", "ifndef", "include", "inline", "int", "long", "mutable", "namespace", "new", "noexcept", "not", "nullptr", "offsetof", "operator", "or", "pragma", "private", "protected", "public", "return", "short", "signed", "sizeof", "static", "static_assert", "struct", "switch", "template", "this", "throw", "true", "try", "typedef", "typename", "union", "unsigned", "using", "virtual", "void", "volatile", "while"}

// names the written code declares (locals, parameters, members, macros, preprocessor names): a
// record of the name does not take their place
let private DECLARED_NAMES <- {"DAS_VERIFYF", "DECLARE_MODULE", "FunctionStorage", "_MSC_VER", "anyPInvoke", "aotLib", "arg", "args", "cmres", "context", "ctx", "das_arg_slots", "debugInfo", "debug_info", "fn", "fn1", "fn2", "fn_lookup_table", "funcInfo", "func_info", "gvar", "hash", "i", "id_to_funcs", "idx", "index", "is", "is_cmres", "n", "off", "on", "optimize", "out", "policies", "tw", "u", "ull", "usedFunctions", "var_lookup_table", "wrappedFn", "write"}

// what an interpolation leaves in a literal's text: a token holding it is no whole identifier
let private INTERPOLATION_MARK = "Q0interpolationQ0"

let private STANDALONE = "daslib/aot_standalone.das"
let private CPP = "daslib/aot_cpp.das"
let private HEADER = "daslib/c_api_header.das"

def private source(rel : string) : string => fread(path_join(get_das_root(), rel))

// the end (the closing quote's index) of the das string literal opened at `at` of `d`, interpolations whole
def private literal_end(d : array<uint8> const# implicit; at : int) : int {
    var depth = 0
    var i = at + 1
    while (i < length(d)) {
        let c = int(d[i])
        if (c == '\\') {
            i += 2
            continue
        }
        if (c == '{') {
            depth++
        } elif (c == '}' && depth > 0) {
            depth--
        } elif (c == '"' && depth == 0) {
            return i
        }
        i++
    }
    return i
}

// the literals of `src`: all of them, or those passed as `write`'s second argument, or after `key`
def private literals(src : string; key : string = "") : array<string> {
    var out : array<string>
    peek_data(src) $(d) {
        var i = 0
        while (i < length(d)) {
            let c = int(d[i])
            if (c == '"') {
                let e = literal_end(d, i)
                if (empty(key) || ends_with(strip_right(slice(d, max(0, i - 60), i)), key) || (key == "write(" && write_argument(slice(d, max(0, i - 60), i)))) {
                    out |> push(slice(d, i + 1, min(e, length(d))))
                }
                i = e + 1
            } elif (c == '/' && i + 1 < length(d) && int(d[i + 1]) == '/') {
                let nl = find(d, "\n", i)
                i = nl < 0 ? length(d) : nl
            } else {
                i++
            }
        }
    }
    return <- out
}

// whether a literal after `window`, the text just before it, is `write(<target>, "..")`'s text: the
// last `write(` in it, its target's parentheses balanced, a comma and no quote between
def private write_argument(window : string) : bool {
    var open = -1
    var next = find(window, "write(")
    while (next >= 0) {
        open = next
        next = find(window, "write(", next + 1)
    }
    if (open < 0) {
        return false
    }
    var balanced = true
    var depth = 0
    peek_data(window) $(d) {
        for (i in range(open + 6, length(d))) {
            let ch = int(d[i])
            depth += ch == '(' ? 1 : ch == ')' ? -1 : 0
            if (depth < 0 || ch == '"') {
                balanced = false
                break
            }
        }
    }
    return balanced && depth == 0 && find(window, ",", open + 6) >= 0
}

// `lit` without its interpolations `{..}`, each leaving `INTERPOLATION_MARK`, escapes skipped while scanning
def private drop_interpolations(lit : string) : string {
    return build_string() $(w) {
        peek_data(lit) $(d) {
            var depth = 0
            var i = 0
            while (i < length(d)) {
                let c = int(d[i])
                if (c == '\\' && i + 1 < length(d)) {
                    if (depth == 0) {
                        w |> write(slice(d, i, i + 2))
                    }
                    i += 2
                    continue
                }
                if (c == '{') {
                    depth++
                } elif (c == '}' && depth > 0) {
                    depth--
                    w |> write(INTERPOLATION_MARK)
                } elif (depth == 0) {
                    w |> write_char(c)
                }
                i++
            }
        }
    }
}

// `text` without its parts matched by `open` .. `close` (an unclosed one to the end), each replaced by a space
def private cut(text, open, close : string) : string {
    return build_string() $(w) {
        peek_data(text) $(d) {
            var pos = 0
            var at = find(d, open, 0)
            while (at >= 0) {
                w |> write(slice(d, pos, at))
                w |> write(" ")
                let e = find(d, close, at + length(open))
                pos = e < 0 ? length(d) : e + length(close)
                at = e < 0 ? -1 : find(d, open, pos)
            }
            w |> write(slice(d, pos, length(d)))
        }
    }
}

// the bare identifiers of one literal's text under the rule in the module comment
def private identifiers_of(lit : string; var into : table<string>) {
    var text = cut(drop_interpolations(lit), "\\\"", "\\\"")
    text = replace(replace(replace(replace(text, "\\n", " "), "\\t", " "), "\\\{", "\{"), "\\\}", "\}")
    text = cut(cut(cut(text, "/*", "*/"), "DAS_COMMENT(", ")"), "//", "\n") + " "
    peek_data(text) $(d) {
        var start = -1
        var gap_from = 0
        for (i in range(length(d))) {
            let ch = int(d[i])
            let in_word = is_alnum(ch) || ch == '_'
            if (in_word && start < 0) {
                start = i
            } elif (!in_word && start >= 0) {
                let word = slice(d, start, i)
                let prev = strip(slice(d, gap_from, start))
                if (!is_number(first_character(word)) && !(word |> starts_with("__")) && find(word, INTERPOLATION_MARK) < 0 && !key_exists(CXX_KEYWORDS, word) && !(prev |> ends_with(".") || prev |> ends_with("->") || prev |> ends_with("::"))) {
                    into |> insert(word)
                }
                gap_from = i
                start = -1
            }
        }
    }
}

// the text of the definition whose line starts with `head`, to the brace that closes it
def private body(src, head : string) : string {
    let at = find(src, "\n" + head)
    if (at < 0) {
        return ""
    }
    let indent = length(head) - length(strip_left(head))
    let close = find(src, "\n" + repeat(" ", indent) + "\}\n", at + 1)
    return slice(src, at, close < 0 ? length(src) : close)
}

//! The identifiers the context code's writers can write into the program's namespace.
def context_identifiers : table<string> {
    var ids : table<string>
    let standalone = source(STANDALONE)
    for (lit in literals(standalone, "write(")) {
        identifiers_of(lit, ids)
    }
    for (lit in literals(standalone, "class_name =")) {
        identifiers_of(lit, ids)
    }
    for (lit in literals(body(source(HEADER), "def private write_cpp_section"))) {
        identifiers_of(lit, ids)
    }
    let cpp = source(CPP)
    for (head in ["class ArgsConverter", "def registerAotCpp", "def public dumpRegisterAot", "    def override preVisitStructure", "    def override preVisitEnumeration"]) {
        for (lit in literals(body(cpp, head), "write(")) {
            identifiers_of(lit, ids)
        }
    }
    return <- ids
}

// the das types a converted program holds: the scalars and function types the emitter writes and
// the arrays, tuples and variants of c_runtime's variadic calls (fixed arrays and pointers below)
let private EMITTED_SCALARS <- ["tBool", "tInt8", "tUInt8", "tInt16", "tUInt16", "tInt", "tUInt", "tInt64", "tUInt64", "tFloat", "tDouble", "tFunction"]

let private EMITTED_CONSTRUCTORS <- ["TDim", "TArray", "TTuple", "TVariant"]

//! The identifiers of the C++ spellings of the das types a converted program holds: each scalar's
//! `cpp = ".."` in `aot_cpp.das` `type_cpp_names`, and each constructor `describeCppTypeEx` writes as
//! a `<Name><` literal (a fixed array's `TDim<`, c_runtime's `TArray<`, `TTuple<`, `TVariant<`).
def type_identifiers : table<string> {
    var ids : table<string>
    let cpp = source(CPP)
    let names = body(cpp, "def private type_cpp_names")
    peek_data(names) $(d) {
        for (ty in EMITTED_SCALARS) {
            let at = find(d, "Type.{ty} =>", 0)
            if (at >= 0) {
                for (lit in literals(slice(d, at, find(d, "\n", at)), "cpp =")) {
                    identifiers_of(lit, ids)
                }
            }
        }
    }
    let describe = body(cpp, "def describeCppTypeEx")
    for (name in EMITTED_CONSTRUCTORS) {
        if (find(describe, "\"{name}<") >= 0) {
            ids |> insert(name)
        }
    }
    return <- ids
}

//! Every module a converted program can require, by its C++ namespace name.
def module_identifiers : table<string> {
    var ids : table<string>
    dir("c_runtime/c_runtime") $(name) {
        if (name |> ends_with(".das")) {
            for (ln in split(fread(path_join("c_runtime/c_runtime", name)), "\n")) {
                if (ln |> starts_with("module ")) {
                    ids |> insert(split(slice(ln, 7), " ")[0])
                }
            }
        }
    }
    for (lit in literals(fread("converter/emit.das"))) {
        if (!empty(lit) && is_alpha(first_character(lit)) && get_module(lit) != null) {
            ids |> insert(lit)
        }
    }
    ids |> insert("_builtin_")
    return <- ids
}

// the names of `found` that neither `table` nor `declared` holds, sorted
def missing(found, held : table<string>; declared : table<string>) : array<string> {
    var out <- [for (name in keys(found)); name; where !key_exists(held, name) && !key_exists(declared, name)]
    sort(out)
    return <- out
}

// the three tables as one
def private every_table : table<string> {
    var all : table<string>
    for (name in keys(AOT_CXX_CONTEXT_NAMES)) {
        all |> insert(name)
    }
    for (name in keys(AOT_CXX_TYPE_NAMES)) {
        all |> insert(name)
    }
    for (name in keys(AOT_CXX_MODULE_NAMES)) {
        all |> insert(name)
    }
    return <- all
}

// the check over the tables without `name`, the declared names and das's keywords set aside, reports `name` alone
def private dropped_one(t : T?; found : table<string>; name : string) {
    var fewer <- every_table()
    fewer |> erase(name)
    var aside := DECLARED_NAMES
    for (word in keys(DAS_KEYWORDS)) {
        aside |> insert(word)
    }
    t |> equal(join(missing(found, fewer, aside), " "), name)
}

[test]
def test_aot_cxx_tables(t : T?) {
    t |> run("every name the context code writes unqualified is in AOT_CXX_CONTEXT_NAMES or declared by that code") @(t : T?) {
        let found <- context_identifiers()
        t |> success(length(found) > 40, "the extraction reads the writers: {length(found)} names")
        t |> equal(join(missing(found, every_table(), DECLARED_NAMES), " "), "")
    }
    t |> run("every name a das type's C++ spelling writes is in AOT_CXX_TYPE_NAMES") @(t : T?) {
        let found <- type_identifiers()
        t |> success(key_exists(found, "TDim") && key_exists(found, "Func") && key_exists(found, "int16_t"), "the extraction reads the type writers")
        let context <- context_identifiers()
        var stale <- [for (name in keys(AOT_CXX_TYPE_NAMES)); name; where !key_exists(found, name) && !key_exists(context, name)]
        sort(stale)
        t |> equal(join(stale, " "), "")
        var keywords : table<string>
        for (name in keys(DAS_KEYWORDS)) {
            keywords |> insert(name)
        }
        t |> equal(join(missing(found, AOT_CXX_TYPE_NAMES, keywords), " "), "")
    }
    t |> run("every module a converted program can require is in AOT_CXX_MODULE_NAMES") @(t : T?) {
        let found <- module_identifiers()
        t |> success(key_exists(found, "variadic") && key_exists(found, "crt"), "the extraction reads the modules")
        let none : table<string>
        t |> equal(join(missing(found, AOT_CXX_MODULE_NAMES, none), " "), "")
    }
    t |> run("a name dropped from each table is the one name the check reports") @(t : T?) {
        dropped_one(t, context_identifiers(), "pair")
        dropped_one(t, type_identifiers(), "TDim")
        dropped_one(t, module_identifiers(), "printf")
    }
    t |> run("the annotation walk holds the builtin and c_runtime structure and function annotations, no handled type") @(t : T?) {
        let names <- annotation_names()
        for (name in ["export", "init", "hint", "unsafe_deref", "variadic"]) {
            t |> success(key_exists(names, name), name)
        }
        // a handled type's annotation (`Stream`) is no structure or function annotation: a record keeps its name
        t |> success(!key_exists(names, "Stream"), "Stream")
        var declared : array<string>
        dir("c_runtime/c_runtime") $(file) {
            for (ln in split(fread(path_join("c_runtime/c_runtime", file)), "\n")) {
                for (kind in ["[structure_macro(name = \"", "[function_macro(name = \""]) {
                    if (ln |> starts_with(kind)) {
                        declared |> push(slice(ln, length(kind), find(ln, "\"", length(kind))))
                    }
                }
            }
        }
        sort(declared)
        t |> equal(join(declared, " "), join(C_RUNTIME_ANNOTATIONS, " "))
    }
}
