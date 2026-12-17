options gen2
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../cir.das

//! An `int_lit`'s value is decimal text in the range of its type (docs/c-ir-spec.md:137):
//! `int_lit_text` cuts the bits to the type's width and writes them in decimal, a negative value of
//! a signed type with its minus sign; `read_cir` refuses a unit holding any other spelling.

// `unsigned g = 7;` and `int f(void) { return 1; }`: one TU in the canonical spelling, its two
// values replaced by the tests
let UNIT = "\{\n \"cir\": \"0.4\",\n \"producer\": \"test\",\n \"target\": \{\n  \"triple\": \"x86_64-unknown-linux-gnu\",\n  \"int\": 32,\n  \"long\": 64,\n  \"llong\": 64,\n  \"ptr\": 64,\n  \"char_signed\": false\n \},\n \"tu\": \"i.c\",\n \"types\": [\n  \{\n   \"k\": \"int\",\n   \"w\": 32,\n   \"signed\": true,\n   \"spell\": \"int\"\n  \}\n ],\n \"decls\": [\n  \{\n   \"k\": \"global\",\n   \"name\": \"g\",\n   \"c_name\": \"g\",\n   \"t\": 0,\n   \"static\": false,\n   \"extern\": false,\n   \"init\": \{\n    \"e\": \"int_lit\",\n    \"t\": 0,\n    \"v\": \"7\"\n   \},\n   \"loc\": \{\n    \"file\": \"i.c\",\n    \"line\": 1,\n    \"col\": 1\n   \}\n  \},\n  \{\n   \"k\": \"func\",\n   \"name\": \"f\",\n   \"c_name\": \"f\",\n   \"t\": 0,\n   \"static\": false,\n   \"params\": [],\n   \"body\": \{\n    \"s\": \"return\",\n    \"e\": \{\n     \"e\": \"int_lit\",\n     \"t\": 0,\n     \"v\": \"1\"\n    \},\n    \"loc\": \{\n     \"file\": \"i.c\",\n     \"line\": 1,\n     \"col\": 1\n    \}\n   \},\n   \"loc\": \{\n    \"file\": \"i.c\",\n    \"line\": 1,\n    \"col\": 1\n   \}\n  \}\n ]\n\}\n"

[test(description = "int_lit_text: 0, 1, 2^31 and UINT32_MAX in an unsigned 32-bit type, 2^63 and UINT64_MAX in an unsigned 64-bit one, -1 and INT64_MIN in a signed 64-bit one, a value cut to an 8-, 16- or 32-bit type's width, signed and unsigned")]
def test_int_lit_text(t : T?) {
    t |> equal(int_lit_text(0l, 32, false), "0")
    t |> equal(int_lit_text(1l, 32, false), "1")
    t |> equal(int_lit_text(2147483648l, 32, false), "2147483648")
    t |> equal(int_lit_text(4294967295l, 32, false), "4294967295")
    t |> equal(int_lit_text(-1l, 32, false), "4294967295")
    t |> equal(int_lit_text(int64(0x8000000000000000ul), 64, false), "9223372036854775808")
    t |> equal(int_lit_text(-1l, 64, false), "18446744073709551615")
    t |> equal(int_lit_text(-1l, 64, true), "-1")
    t |> equal(int_lit_text(int64(0x8000000000000000ul), 64, true), "-9223372036854775808")
    t |> equal(int_lit_text(9223372036854775807l, 64, true), "9223372036854775807")
    t |> equal(int_lit_text(128l, 8, true), "-128")
    t |> equal(int_lit_text(255l, 8, false), "255")
    t |> equal(int_lit_text(256l, 8, false), "0")
    t |> equal(int_lit_text(98304l, 16, true), "-32768")
    t |> equal(int_lit_text(2147483648l, 32, true), "-2147483648")
    t |> equal(int_lit_text(8589934591l, 32, false), "4294967295")
}

[test(description = "is_int_lit_text: 0, a nonzero digit run with or without a minus sign is decimal text; 0x0, a leading zero, -0, a bare minus sign, the empty text, a suffix and a space are not")]
def test_is_int_lit_text(t : T?) {
    for (text in ["0", "1", "-1", "42", "18446744073709551615", "-9223372036854775808"]) {
        t |> equal(is_int_lit_text(text), true, text)
    }
    for (text in ["0x0", "0x1f", "00", "07", "-0", "-", "", "1u", " 1", "1 ", "--1", "+1"]) {
        t |> equal(is_int_lit_text(text), false, text)
    }
}

[test(description = "read_cir refuses a unit whose int_lit value is no decimal text - 0x0, 00, -0, the empty text - in a static initializer and in a function body, naming the text, and reads it as nothing; a decimal value reads")]
def test_read_cir_refuses_non_decimal(t : T?) {
    var error : string
    var tu <- read_cir(replace(UNIT, "\"v\": \"7\"", "\"v\": \"18446744073709551615\""), error)
    t |> equal(error, "")
    t |> equal(tu.decls[0].init.v, "18446744073709551615")
    delete_tu(tu)
    for (text in ["0x0", "00", "-0", ""]) {
        for (was in ["\"v\": \"7\"", "\"v\": \"1\""]) {
            var refused <- read_cir(replace(UNIT, was, "\"v\": \"{text}\""), error)
            t |> equal(error, "an int_lit's value `{text}` is no decimal text (docs/c-ir-spec.md:137)", "{was} -> {text}")
            t |> equal(length(refused.decls), 0)
            delete_tu(refused)
        }
    }
}
