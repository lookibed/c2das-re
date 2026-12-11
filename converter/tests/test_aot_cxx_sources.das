options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require daslib/rtti
require math
require ../emit.das
require ../cir.das
require daslib/ast
require daslib/c_api_header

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
//! pieces outside c_runtime, and every module those require in turn (a compiled stub's closure);
//! a literal after a taken one and a `+` is taken too.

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
def private literals(src : string; key : string = ""; plus_continues : bool = true) : array<string> {
    var out : array<string>
    peek_data(src) $(d) {
        // the end of the last literal taken: a literal after it and a `+` continues it
        var taken_end = -1
        var i = 0
        while (i < length(d)) {
            let c = int(d[i])
            if (c == '"') {
                let e = literal_end(d, i)
                let continued = plus_continues && taken_end >= 0 && strip(slice(d, taken_end, i)) == "+"
                if (empty(key) || continued || ends_with(strip_right(slice(d, max(0, i - 60), i)), key) || (key == "write(" && write_argument(slice(d, max(0, i - 60), i)))) {
                    out |> push(slice(d, i + 1, min(e, length(d))))
                    taken_end = e + 1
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

// the modules the emitter can write a `require` of: every c_runtime module, and each module named
// after `piece = ` or `requires |> insert(` in `emit.das` outside c_runtime (`crt`, `math`)
def private requirable : array<string> {
    var out : array<string>
    dir("c_runtime/c_runtime") $(name) {
        if (name |> ends_with(".das")) {
            out |> push("c_runtime/{slice(name, 0, length(name) - 4)}")
        }
    }
    let emit = fread("converter/emit.das")
    for (key in ["piece =", "requires |> insert("]) {
        for (lit in literals(emit, key)) {
            if (!empty(lit) && find(lit, "/") < 0 && find(lit, "\{") < 0 && !has_value(out, lit)) {
                out |> push(lit)
            }
        }
    }
    sort(out)
    return <- out
}

//! The modules a converted program can load, by C++ namespace (`$` is `_builtin_`), and the
//! annotations of those it sees: a stub requiring every module the emitter can write is compiled,
//! and the require closure is walked from it; a module is seen through direct and public requires.
def program_modules(var modules : table<string>; var annotations : table<string>) : string {
    var dir_error : string
    let at = create_temp_directory("c2das_aot_modules", dir_error)
    if (!empty(dir_error)) {
        return dir_error
    }
    let stub = path_join(at, "aot_modules_stub.das")
    fwrite(stub, "options gen2\n" + join([for (name in requirable()); "require {name}\n"], "") + "\n[export]\ndef main \{\n\}\n")
    var error = ""
    var inscope access <- make_file_access("")
    using() $(var mg : ModuleGroup) {
        using() $(var cop : CodeOfPolicies) {
            compile_file(stub, access, unsafe(addr(mg)), cop) $(ok; var program : smart_ptr<Program>; issues) {
                if (!ok) {
                    error = "the stub does not compile: {issues}"
                    return
                }
                walk_requires(get_this_module(program), modules, annotations)
            }
        }
    }
    rmdir_rec(at)
    return error
}

// the closure of `root`'s requires into `modules`; the annotations of `$`, of `root`'s direct requires
// and of every module reached through public requires from them into `annotations`
def private walk_requires(root : Module?; var modules : table<string>; var annotations : table<string>) {
    var queue : array<tuple<m : Module?; seen : bool>>
    queue |> push((m = get_module("$"), seen = true))
    module_for_each_dependency(root) $(dep; _pub) {
        queue |> push((m = dep, seen = true))
    }
    var visited : table<string; bool>
    var i = 0
    while (i < length(queue)) {
        var m = queue[i].m
        let seen = queue[i].seen || m.moduleFlags.visibleEverywhere
        i++
        let name = "{m.name}"
        if (key_exists(visited, name) && ((visited?[name] ?? false) || !seen)) {
            continue
        }
        visited[name] = seen
        modules |> insert(name == "$" ? "_builtin_" : name)
        if (seen) {
            module_for_each_annotation(m) $(ann) {
                annotations |> insert("{ann.name}")
            }
        }
        module_for_each_dependency(m) $(dep; pub) {
            queue |> push((m = dep, seen = seen && pub))
        }
    }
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
        let none : table<string>
        t |> equal(join(missing(AOT_CXX_CONTEXT_NAMES, found, none), " "), "")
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
    t |> run("AOT_CXX_MODULE_NAMES is the require closure of every module a converted program can require, and DAS_VISIBLE_ANNOTATIONS the annotations it sees") @(t : T?) {
        var modules, annotations : table<string>
        t |> equal(program_modules(modules, annotations), "")
        t |> success(key_exists(modules, "llvm_env") && key_exists(modules, "variadic") && key_exists(modules, "crt"), "the walk reaches c_volatile's tune and its llvm_env")
        let none : table<string>
        t |> equal(join(missing(modules, AOT_CXX_MODULE_NAMES, none), " "), "")
        t |> equal(join(missing(AOT_CXX_MODULE_NAMES, modules, none), " "), "")
        t |> equal(join(missing(annotations, DAS_VISIBLE_ANNOTATIONS, none), " "), "")
        t |> equal(join(missing(DAS_VISIBLE_ANNOTATIONS, annotations, none), " "), "")
        for (name in ["init", "export", "hint", "variadic"]) {
            t |> success(key_exists(annotations, name), name)
        }
        for (name in ["macro", "tag_function", "function_macro"]) {
            t |> success(!key_exists(annotations, name), "`{name}` is not seen by a converted program")
        }
    }
    t |> run("a name dropped from each table is the one name the check reports") @(t : T?) {
        dropped_one(t, context_identifiers(), "pair")
        dropped_one(t, type_identifiers(), "TDim")
        var modules, annotations : table<string>
        program_modules(modules, annotations)
        dropped_one(t, modules, "printf")
    }
}

[test]
def test_aot_cxx_extraction(t : T?) {
    t |> run("a literal continued after `+` is scanned with the one before it: its name is reported, and not without the rule") @(t : T?) {
        let writer = "    write(tw, \"    vector<int> held;\\n\" +\n        \"    zz_unlisted_name(held);\\n\")\n"
        var with_rule, without_rule : table<string>
        for (lit in literals(writer, "write(")) {
            identifiers_of(lit, with_rule)
        }
        for (lit in literals(writer, "write(", false)) {
            identifiers_of(lit, without_rule)
        }
        t |> equal(join(missing(with_rule, every_table(), DECLARED_NAMES), " "), "held zz_unlisted_name")
        t |> equal(join(missing(without_rule, every_table(), DECLARED_NAMES), " "), "held")
    }
    t |> run("the context namespace the emitter reserves is daslang's own `cpp_context_ident`: a leading digit, a C++ keyword") @(t : T?) {
        t |> equal(cpp_context_ident("1d"), "ctx__1d")
        t |> equal(cpp_context_ident("new"), "ctx_new_")
        t |> equal(cpp_context_ident("lua"), "ctx_lua")
    }
}
