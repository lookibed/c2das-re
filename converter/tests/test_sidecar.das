options gen2
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../sidecar.das
require ../../frontend/c_defines.das

// the sidecar `text` written to a fresh `.c2das` file under `dir`, read back
def read_text(dir, name, text : string; var error : string&) : Sidecar {
    let path = path_join(dir, "{name}.c2das")
    fwrite(path, text)
    return <- read_sidecar(path, error)
}

[test]
def test_sidecar_defines(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`defines` is a list of strings, each `NAME`, `NAME=value` or `NAME(params)=value`, kept in order") @(t : T?) {
        var error : string
        let side <- read_text(dir, "good", "\{\"defines\": [\"FOO=2\", \"BAR\"]\}\n", error)
        t |> equal(error, "")
        t |> equal(length(side.defines), 2)
        t |> equal(side.defines[0], "FOO=2")
        t |> equal(side.defines[1], "BAR")
    }
    t |> run("a sidecar without `defines` defines nothing") @(t : T?) {
        var error : string
        let side <- read_text(dir, "absent", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(length(side.defines), 0)
    }
    t |> run("`defines` that is no list is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "string", "\{\"defines\": \"FOO=2\"\}\n", error)
        t |> success(error |> ends_with("string.c2das: `defines` is a list of strings `NAME`, `NAME=value` or `NAME(params)=value`, not \"FOO=2\""), error)
        t |> equal(length(side.defines), 0)
    }
    t |> run("an entry that is no string is refused, naming the entry") @(t : T?) {
        var error : string
        let side <- read_text(dir, "number", "\{\"defines\": [\"FOO=2\", 3]\}\n", error)
        t |> success(error |> ends_with("number.c2das: `defines` holds strings `NAME`, `NAME=value` or `NAME(params)=value`, not 3"), error)
    }
    t |> run("an entry whose head is no identifier is refused, naming the entry") @(t : T?) {
        for (bad in fixed_array("\"\"", "\"-UN\"", "\"=x\"", "\"1N\"", "\"A-B=1\"")) {
            var error : string
            let side <- read_text(dir, "bad", "\{\"defines\": [\"FOO=2\", {bad}]\}\n", error)
            t |> success(error |> ends_with("bad.c2das: `defines` holds strings `NAME`, `NAME=value` or `NAME(params)=value`, not {bad}"), error)
        }
    }
    t |> run("a function-like macro: identifier params separated by commas, `...` last, a value required") @(t : T?) {
        var error : string
        let side <- read_text(dir, "function_like", "\{\"defines\": [\"LUAI_THROW(L,c)=abort()\", \"LUAI_TRY(L, c, a)=\{ a \}\", \"NONE()=0\", \"LOG(fmt, ...)=f(fmt)\"]\}\n", error)
        t |> equal(error, "")
        t |> equal(length(side.defines), 4)
        t |> equal(side.defines[1], "LUAI_TRY(L, c, a)=\{ a \}")
        for (bad in fixed_array("\"F(x)\"", "\"F(1x)=0\"", "\"F(x,)=0\"", "\"F(..., x)=0\"", "\"F(x=0\"", "\"(x)=0\"", "\"F(x)y=0\"")) {
            var bad_error : string
            let refused <- read_text(dir, "bad_function_like", "\{\"defines\": [{bad}]\}\n", bad_error)
            t |> success(bad_error |> ends_with("bad_function_like.c2das: `defines` holds strings `NAME`, `NAME=value` or `NAME(params)=value`, not {bad}"), bad_error)
        }
    }
    t |> run("an identifier head takes any value, `=` and spaces included") @(t : T?) {
        var error : string
        let side <- read_text(dir, "values", "\{\"defines\": [\"_N1\", \"M=a=b c\", \"E=\"]\}\n", error)
        t |> equal(error, "")
        t |> equal(length(side.defines), 3)
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_over_indexed(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_over", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`over_indexed` is a list of strings `Record.field`, kept in order") @(t : T?) {
        var error : string
        let side <- read_text(dir, "good", "\{\"over_indexed\": [\"patch.columnofs\", \"vis.cols\"]\}\n", error)
        t |> equal(error, "")
        t |> equal(length(side.over_indexed), 2)
        t |> equal(side.over_indexed[0], "patch.columnofs")
        t |> equal(side.over_indexed[1], "vis.cols")
    }
    t |> run("`flat_indexed` is a list of strings `Record.field` as well") @(t : T?) {
        var error : string
        let side <- read_text(dir, "flat", "\{\"flat_indexed\": [\"texinfo_t.vecs\"]\}\n", error)
        t |> equal(error, "")
        t |> equal(join(side.flat_indexed, " "), "texinfo_t.vecs")
        let bad <- read_text(dir, "flat_string", "\{\"flat_indexed\": \"texinfo_t.vecs\"\}\n", error)
        t |> success(error |> ends_with("flat_string.c2das: `flat_indexed` is a list of strings `Record.field`, not \"texinfo_t.vecs\""), error)
    }
    t |> run("`over_indexed` that is no list is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "string", "\{\"over_indexed\": \"patch.columnofs\"\}\n", error)
        t |> success(error |> ends_with("string.c2das: `over_indexed` is a list of strings `Record.field`, not \"patch.columnofs\""), error)
        t |> equal(length(side.over_indexed), 0)
    }
    t |> run("an entry that is no string or not `Record.field` is refused, naming the entry") @(t : T?) {
        for (bad in fixed_array("3", "\"columnofs\"", "\".columnofs\"", "\"patch.\"", "\"a.b.c\"")) {
            var error : string
            let side <- read_text(dir, "bad", "\{\"over_indexed\": [\"patch.columnofs\", {bad}]\}\n", error)
            t |> success(error |> ends_with("bad.c2das: `over_indexed` holds strings `Record.field`, not {bad}"), error)
        }
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_padded(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_padded", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`padded` is a list of strings `Record.field`, kept in order, apart from `over_indexed`") @(t : T?) {
        var error : string
        let side <- read_text(dir, "good", "\{\"padded\": [\"visplane_t.top\", \"visplane_t.bottom\"]\}\n", error)
        t |> equal(error, "")
        t |> equal(length(side.padded), 2)
        t |> equal(side.padded[0], "visplane_t.top")
        t |> equal(side.padded[1], "visplane_t.bottom")
        t |> equal(length(side.over_indexed), 0)
    }
    t |> run("`padded` that is no list is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "string", "\{\"padded\": \"visplane_t.top\"\}\n", error)
        t |> success(error |> ends_with("string.c2das: `padded` is a list of strings `Record.field`, not \"visplane_t.top\""), error)
        t |> equal(length(side.padded), 0)
    }
    t |> run("a `padded` entry that is not `Record.field` is refused, naming the key and the entry") @(t : T?) {
        var error : string
        let side <- read_text(dir, "bad", "\{\"padded\": [\"visplane_t.top\", \"top\"]\}\n", error)
        t |> success(error |> ends_with("bad.c2das: `padded` holds strings `Record.field`, not \"top\""), error)
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_no_fold(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_no_fold", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`no_fold` is a list of macro names, kept in order") @(t : T?) {
        var error : string
        let side <- read_text(dir, "good", "\{\"no_fold\": [\"ttisinteger\", \"setobj2s\"]\}\n", error)
        t |> equal(error, "")
        t |> equal(join(side.no_fold, " "), "ttisinteger setobj2s")
    }
    t |> run("`no_fold` that is no list, or holds no identifier, is refused naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "string", "\{\"no_fold\": \"SQ\"\}\n", error)
        t |> success(error |> ends_with("string.c2das: `no_fold` is a list of macro names, not \"SQ\""), error)
        t |> equal(length(side.no_fold), 0)
        let bad <- read_text(dir, "bad", "\{\"no_fold\": [\"SQ\", \"2x\"]\}\n", error)
        t |> success(error |> ends_with("bad.c2das: `no_fold` holds macro names, not \"2x\""), error)
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_loops(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_loops", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`loops` is \"range\" or \"while\"; absent it is empty, the emitter's range default") @(t : T?) {
        for (mode in ["range", "while"]) {
            var error : string
            let side <- read_text(dir, mode, "\{\"loops\": \"{mode}\"\}\n", error)
            t |> equal(error, "")
            t |> equal(side.loops, mode)
        }
        var error : string
        let side <- read_text(dir, "no_loops", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(side.loops, "")
    }
    t |> run("any other `loops` value is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "bad_loops", "\{\"loops\": \"for\"\}\n", error)
        t |> success(error |> ends_with("bad_loops.c2das: `loops` is \"range\" or \"while\", not \"for\""), error)
        t |> equal(side.loops, "")
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_first_member(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_first_member", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`first_member` is \"addr\" or \"reinterpret\"; absent it is empty, the emitter's addr default") @(t : T?) {
        for (mode in ["addr", "reinterpret"]) {
            var error : string
            let side <- read_text(dir, mode, "\{\"first_member\": \"{mode}\"\}\n", error)
            t |> equal(error, "")
            t |> equal(side.first_member, mode)
        }
        var error : string
        let side <- read_text(dir, "no_first_member", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(side.first_member, "")
    }
    t |> run("any other `first_member` value is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "bad_first_member", "\{\"first_member\": \"offset\"\}\n", error)
        t |> success(error |> ends_with("bad_first_member.c2das: `first_member` is \"addr\" or \"reinterpret\", not \"offset\""), error)
        t |> equal(side.first_member, "")
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_switch_dispatch(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_switch_dispatch", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`switch_dispatch` is \"chain\", \"goto\" or \"table\"; absent it is empty, the emitter's chain default; any other value is refused") @(t : T?) {
        for (mode in ["chain", "goto", "table"]) {
            var error : string
            let side <- read_text(dir, mode, "\{\"switch_dispatch\": \"{mode}\"\}\n", error)
            t |> equal(error, "")
            t |> equal(side.switch_dispatch, mode)
        }
        var error : string
        let side <- read_text(dir, "bad_switch_dispatch", "\{\"switch_dispatch\": \"jump\"\}\n", error)
        t |> success(error |> ends_with("bad_switch_dispatch.c2das: `switch_dispatch` is \"chain\" or \"goto\" or \"table\", not \"jump\""), error)
        t |> equal(side.switch_dispatch, "")
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_past_end(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_past_end", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`past_end` is \"call\" or \"inline\"; absent it is empty, the emitter's call default; any other value is refused") @(t : T?) {
        for (mode in ["call", "inline"]) {
            var error : string
            let side <- read_text(dir, mode, "\{\"past_end\": \"{mode}\"\}\n", error)
            t |> equal(error, "")
            t |> equal(side.past_end, mode)
        }
        var error : string
        let side <- read_text(dir, "bad_past_end", "\{\"past_end\": \"fast\"\}\n", error)
        t |> success(error |> ends_with("bad_past_end.c2das: `past_end` is \"call\" or \"inline\", not \"fast\""), error)
        t |> equal(side.past_end, "")
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_fn_macros(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_fn_macros", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`fn_macros` is \"fold\" or \"expand\"; absent it is empty, the emitter's fold default; any other value is refused") @(t : T?) {
        for (mode in ["fold", "expand"]) {
            var error : string
            let side <- read_text(dir, mode, "\{\"fn_macros\": \"{mode}\"\}\n", error)
            t |> equal(error, "")
            t |> equal(side.fn_macros, mode)
        }
        var none_error : string
        let none <- read_text(dir, "no_fn_macros", "\{\}\n", none_error)
        t |> equal(none.fn_macros, "")
        var error : string
        let side <- read_text(dir, "bad_fn_macros", "\{\"fn_macros\": \"inline\"\}\n", error)
        t |> success(error |> ends_with("bad_fn_macros.c2das: `fn_macros` is \"fold\" or \"expand\", not \"inline\""), error)
        t |> equal(side.fn_macros, "")
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_checks(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_checks", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`checks` is \"safe\" or \"off\"; absent it is empty, the emitter's safe default; any other value is refused") @(t : T?) {
        for (mode in ["safe", "off"]) {
            var error : string
            let side <- read_text(dir, "checks_{mode}", "\{\"checks\": \"{mode}\"\}\n", error)
            t |> equal(error, "")
            t |> equal(side.checks, mode)
        }
        var error : string
        let absent <- read_text(dir, "no_checks", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(absent.checks, "")
        let side <- read_text(dir, "bad_checks", "\{\"checks\": false\}\n", error)
        t |> success(error |> ends_with("bad_checks.c2das: `checks` is \"safe\" or \"off\", not false"), error)
        t |> equal(side.checks, "")
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_jit_whole_program(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_jit_pin", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`jit_whole_program` is true or false; absent it is false") @(t : T?) {
        for (on in [true, false]) {
            var error : string
            let side <- read_text(dir, "pin_{on}", "\{\"jit_whole_program\": {on}\}\n", error)
            t |> equal(error, "")
            t |> equal(side.jit_whole_program, on)
        }
        var error : string
        let side <- read_text(dir, "no_pin", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(side.jit_whole_program, false)
    }
    t |> run("a `jit_whole_program` that is no boolean is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "bad_pin", "\{\"jit_whole_program\": 1\}\n", error)
        t |> success(error |> ends_with("bad_pin.c2das: `jit_whole_program` is true or false, not 1"), error)
        t |> equal(side.jit_whole_program, false)
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_strict_aliasing(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_strict_aliasing", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`strict_aliasing` is true or false; absent it is false, the model off") @(t : T?) {
        for (on in [true, false]) {
            var error : string
            let side <- read_text(dir, "alias_{on}", "\{\"strict_aliasing\": {on}\}\n", error)
            t |> equal(error, "")
            t |> equal(side.strict_aliasing, on)
        }
        var error : string
        let side <- read_text(dir, "no_alias", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(side.strict_aliasing, false)
    }
    t |> run("a `strict_aliasing` that is no boolean is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "bad_alias", "\{\"strict_aliasing\": \"on\"\}\n", error)
        t |> success(error |> ends_with("bad_alias.c2das: `strict_aliasing` is true or false, not \"on\""), error)
        t |> equal(side.strict_aliasing, false)
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_inline_helpers(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_inline_helpers", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`inline_helpers` is true or false; absent it is false, the calls' default") @(t : T?) {
        for (on in [true, false]) {
            var error : string
            let side <- read_text(dir, "inline_{on}", "\{\"inline_helpers\": {on}\}\n", error)
            t |> equal(error, "")
            t |> equal(side.inline_helpers, on)
        }
        var error : string
        let side <- read_text(dir, "no_inline", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(side.inline_helpers, false)
    }
    t |> run("an `inline_helpers` that is no boolean is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "bad_inline", "\{\"inline_helpers\": \"on\"\}\n", error)
        t |> success(error |> ends_with("bad_inline.c2das: `inline_helpers` is true or false, not \"on\""), error)
        t |> equal(side.inline_helpers, false)
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_solid_context(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_solid", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`solid_context` is true or false; absent it is true, the converter's default") @(t : T?) {
        for (on in [true, false]) {
            var error : string
            let side <- read_text(dir, "solid_{on}", "\{\"solid_context\": {on}\}\n", error)
            t |> equal(error, "")
            t |> equal(side.solid_context, on)
        }
        var error : string
        let side <- read_text(dir, "no_solid", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(side.solid_context, true)
    }
    t |> run("a `solid_context` that is no boolean is refused, naming the key and the value") @(t : T?) {
        var error : string
        let side <- read_text(dir, "bad_solid", "\{\"solid_context\": \"no\"\}\n", error)
        t |> success(error |> ends_with("bad_solid.c2das: `solid_context` is true or false, not \"no\""), error)
        t |> equal(side.solid_context, true)
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_layout(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_layout", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`layout` is \"source\", \"source-cut\" or \"single\"; absent it is empty, the converter's source default") @(t : T?) {
        for (mode in ["source", "source-cut", "single"]) {
            var error : string
            let side <- read_text(dir, mode, "\{\"layout\": \"{mode}\"\}\n", error)
            t |> equal(error, "")
            t |> equal(side.layout, mode)
        }
        var error : string
        let side <- read_text(dir, "no_layout", "\{\"stack\": 65536\}\n", error)
        t |> equal(error, "")
        t |> equal(side.layout, "")
        t |> equal(side.layout_threshold, -1l)
    }
    t |> run("`layout` as an object: its mode, the cut's threshold, the symbols and file groups kept together, the symbols cut, the profile beside the sidecar") @(t : T?) {
        var error : string
        let side <- read_text(dir, "object", "\{\"layout\": \{\"mode\": \"source-cut\", \"threshold\": 1000, \"keep_together\": [\"luaV_execute\", [\"ldo\", \"lvm\"]], \"cut\": [\"luaG_runerror\"], \"profile\": \"lua.profile.json\"\}\}\n", error)
        t |> equal(error, "")
        t |> equal(side.layout, "source-cut")
        t |> equal(side.layout_threshold, 1000l)
        t |> equal(join(side.layout_keep_symbols, " "), "luaV_execute")
        t |> equal(length(side.layout_keep_units), 1)
        t |> equal(join(side.layout_keep_units[0], " "), "ldo lvm")
        t |> equal(join(side.layout_cut, " "), "luaG_runerror")
        t |> equal(side.layout_profile, path_join(dir, "lua.profile.json"))
    }
    t |> run("any other `layout` value or key, and a key of the wrong shape, is refused naming it") @(t : T?) {
        let cases <- [
            ("flat", "\{\"layout\": \"flat\"\}", "`layout` is \"source\", \"source-cut\" or \"single\", or an object, not \"flat\""),
            ("old", "\{\"layout\": \"scc\"\}", "`layout` is \"source\", \"source-cut\" or \"single\", or an object, not \"scc\""),
            ("number", "\{\"layout\": 3\}", "`layout` is \"source\", \"source-cut\" or \"single\", or an object, not 3"),
            ("mode", "\{\"layout\": \{\"mode\": \"flat\"\}\}", "`layout.mode` is \"source\", \"source-cut\" or \"single\", not \"flat\""),
            ("key", "\{\"layout\": \{\"depth\": 1\}\}", "`layout.depth` is no key of `layout`"),
            ("threshold", "\{\"layout\": \{\"threshold\": 1.5\}\}", "`layout.threshold` is a count of 0 or more, not 1.5"),
            ("negative", "\{\"layout\": \{\"threshold\": -1\}\}", "`layout.threshold` is a count of 0 or more, not -1"),
            ("keep", "\{\"layout\": \{\"keep_together\": \"ldo\"\}\}", "`layout.keep_together` is a list of symbols and lists of file stems"),
            ("group", "\{\"layout\": \{\"keep_together\": [[1]]\}\}", "`layout.keep_together`'s group holds strings, not 1"),
            ("cut", "\{\"layout\": \{\"cut\": \"x\"\}\}", "`layout.cut` is a list of strings, not \"x\""),
            ("profile", "\{\"layout\": \{\"profile\": 2\}\}", "`layout.profile` is a file name, not 2")
        ]
        for (c in cases) {
            var error : string
            read_text(dir, "bad_{c._0}", c._1, error)
            t |> success(error |> contains("bad_{c._0}.c2das: {c._2}"), "{c._0}: `{c._2}` not in `{error}`")
        }
    }
    rmdir_rec(dir)
}

[test]
def test_sidecar_inputs(t : T?) {
    var dir_error : string
    let dir = create_temp_directory("c2das_sidecar_inputs", dir_error)
    if (!empty(dir_error)) {
        t |> failure("no temp directory: {dir_error}")
        return
    }
    t |> run("`include_dirs` is a list of folders and `program_root` a folder, each read beside the sidecar unless absolute") @(t : T?) {
        var error : string
        let side <- read_text(dir, "inputs", "\{\"include_dirs\": [\"inc\", \"/abs/inc\"], \"include_files\": [\"config.h\"], \"program_root\": \"..\"\}\n", error)
        t |> equal(error, "")
        t |> equal(join(side.include_dirs, " "), "{path_join(dir, "inc")} /abs/inc")
        t |> equal(join(side.include_files, " "), path_join(dir, "config.h"))
        t |> equal(side.program_root, path_join(dir, ".."))
        let plain <- read_text(dir, "no_inputs", "\{\}\n", error)
        t |> equal(length(plain.include_dirs), 0)
        t |> equal(plain.program_root, "")
    }
    t |> run("`include_files` entries are found as clang's `-include` finds them: beside the sidecar first, then in `include_dirs` in order, then among the own libc headers; an absolute entry in the first include folder whose search for its name reaches it") @(t : T?) {
        for (folder in ["a", "b", "b/sub"]) {
            mkdir_rec(path_join(dir, folder))
        }
        for (file in ["both.h", "a/both.h", "b/both.h", "b/only.h", "a/sub.h", "b/sub/sub.h"]) {
            fwrite(path_join(dir, file), "\n")
        }
        var error : string
        let side <- read_text(dir, "found", "\{\"include_dirs\": [\"a\", \"b\", \"b/sub\"], \"include_files\": [\"both.h\", \"only.h\", \"stdint.h\", \"none.h\", \"{dir}/b/only.h\", \"{dir}/b/both.h\", \"{dir}/b/sub/sub.h\"]\}\n", error)
        t |> equal(error, "")
        let own = path_join(get_full_file_name(own_include_dir()), "stdint.h")
        t |> equal(join(side.include_files, " "), "{path_join(dir, "both.h")} {path_join(dir, "b/only.h")} {own} {path_join(dir, "none.h")} {dir}/b/only.h {dir}/b/both.h {dir}/b/sub/sub.h")
        t |> equal(join([for (found in side.include_found_in); empty(found) ? "-" : found], " "), "- {path_join(dir, "b")} - - {path_join(dir, "b")} - {path_join(dir, "b")}")
    }
    t |> run("`include_dirs` or `program_root` of the wrong shape, an unknown key and a sidecar that is no object are refused naming them") @(t : T?) {
        let cases <- [
            ("dirs", "\{\"include_dirs\": \"inc\"\}", "`include_dirs` is a list of strings, not \"inc\""),
            ("dir", "\{\"include_dirs\": [2]\}", "`include_dirs` holds strings, not 2"),
            ("files", "\{\"include_files\": \"a.h\"\}", "`include_files` is a list of strings, not \"a.h\""),
            ("root", "\{\"program_root\": 3\}", "`program_root` is a folder name, not 3"),
            ("empty_root", "\{\"program_root\": \"\"\}", "`program_root` is a folder name, not \"\""),
            ("unknown", "\{\"includes\": []\}", "`includes` is no sidecar key (marshal, stack"),
            ("list", "[1]", "a sidecar is a JSON object, not ")
        ]
        for (c in cases) {
            var error : string
            read_text(dir, "bad_{c._0}", c._1, error)
            t |> success(error |> contains("bad_{c._0}.c2das: {c._2}"), "{c._0}: `{c._2}` not in `{error}`")
        }
    }
    rmdir_rec(dir)
}
