options gen2
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../cir.das

//! The C-IR 0.4 `index` node's optional `i_first` through the reader and the canonical writer:
//! after `i`, written only when true; a 0.3 file without it still reads and keeps its version, one
//! with it is refused.

// `return 1[p];` of `int f(int *p)`: one TU in the canonical spelling
let UNIT = "\{\n \"cir\": \"0.4\",\n \"producer\": \"test\",\n \"target\": \{\n  \"triple\": \"x86_64-unknown-linux-gnu\",\n  \"int\": 32,\n  \"long\": 64,\n  \"llong\": 64,\n  \"ptr\": 64,\n  \"char_signed\": false\n \},\n \"tu\": \"i.c\",\n \"types\": [\n  \{\n   \"k\": \"int\",\n   \"w\": 32,\n   \"signed\": true,\n   \"spell\": \"int\"\n  \},\n  \{\n   \"k\": \"ptr\",\n   \"to\": 0\n  \}\n ],\n \"decls\": [\n  \{\n   \"k\": \"func\",\n   \"name\": \"f\",\n   \"c_name\": \"f\",\n   \"t\": 0,\n   \"static\": false,\n   \"params\": [],\n   \"body\": \{\n    \"s\": \"return\",\n    \"e\": \{\n     \"e\": \"index\",\n     \"t\": 0,\n     \"base\": \{\n      \"e\": \"ref\",\n      \"t\": 1,\n      \"name\": \"p\"\n     \},\n     \"i\": \{\n      \"e\": \"int_lit\",\n      \"t\": 0,\n      \"v\": \"1\"\n     \},\n     \"i_first\": true\n    \},\n    \"loc\": \{\n     \"file\": \"i.c\",\n     \"line\": 1,\n     \"col\": 1\n    \}\n   \},\n   \"loc\": \{\n    \"file\": \"i.c\",\n    \"line\": 1,\n    \"col\": 1\n   \}\n  \}\n ]\n\}\n"

// the same unit written `p[1]`, without the field
let PLAIN = replace(UNIT, ",\n     \"i_first\": true", "")

[test]
def test_cir_index(t : T?) {
    t |> run("a 0.4 index node with `i_first` reads it, and the writer spells it back byte for byte") @(t : T?) {
        var error : string
        var tu <- read_cir(UNIT, error)
        t |> equal(error, "")
        t |> equal(tu.decls[0].body.e.i_first, true)
        t |> equal(write_cir(tu), UNIT)
        delete_tu(tu)
    }
    t |> run("an index node without it reads as false, and the writer spells none") @(t : T?) {
        var error : string
        var tu <- read_cir(PLAIN, error)
        t |> equal(error, "")
        t |> equal(tu.decls[0].body.e.i_first, false)
        t |> equal(write_cir(tu), PLAIN)
        delete_tu(tu)
    }
    t |> run("a 0.3 file reads as before, and the writer spells it back byte for byte") @(t : T?) {
        var error : string
        let old = replace(PLAIN, "\"cir\": \"0.4\"", "\"cir\": \"0.3\"")
        var tu <- read_cir(old, error)
        t |> equal(error, "")
        t |> equal(tu.decls[0].body.e.i_first, false)
        t |> equal(write_cir(tu), old)
        delete_tu(tu)
    }
    t |> run("a 0.3 file carrying `i_first` is refused, naming the member and the version, and read as nothing") @(t : T?) {
        var error : string
        var tu <- read_cir(replace(UNIT, "\"cir\": \"0.4\"", "\"cir\": \"0.3\""), error)
        t |> equal(error, "c-ir version 0.3 has no `i_first`: an `index` node carries it from 0.4")
        t |> equal(length(tu.decls), 0)
        delete_tu(tu)
    }
    t |> run("any other version is refused, naming the two read") @(t : T?) {
        var error : string
        var tu <- read_cir(replace(UNIT, "\"cir\": \"0.4\"", "\"cir\": \"0.2\""), error)
        t |> equal(error, "c-ir version 0.2, expected 0.3 or 0.4")
        delete_tu(tu)
    }
}
