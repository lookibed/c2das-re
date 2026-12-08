options gen2
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_tokens.das

//! `frontend/c_tokens.das`: the C tokens of a preprocessed unit over the pp-lexer, keywords by
//! their interned symbol, pp-numbers classified, line markers placing the tokens after them.

// the class letter of a C token kind: I identifier, K keyword, N integer, F floating, C character
// constant, S string literal, P punctuator
def private class_of(kind : int) : string {
    if (kind == int(CTok.IDENTIFIER)) {
        return "I"
    } elif (kind >= int(CTok.VOID)) {
        return "K"
    } elif (kind == int(CTok.INT_CONSTANT)) {
        return "N"
    } elif (kind == int(CTok.FLOAT_CONSTANT)) {
        return "F"
    } elif (kind == int(CTok.CHAR_CONSTANT)) {
        return "C"
    } elif (kind == int(CTok.STRING_LITERAL)) {
        return "S"
    }
    return "P"
}

// the tokens of `text`, each `<class>:<spelling>`, or `error: <message>`
def private lexed(text : string) : string {
    var unit : CUnit
    if (!c_tokens_of_text(unit, text, "t.c")) {
        return "error: {unit.err}"
    }
    let parts <- [for (t in range(length(unit.toks) - 1)); "{class_of(unit.toks[t].kind)}:{c_spelling(unit, t)}"]
    return join(parts, " ")
}

// every token of `text` placed, `<spelling>@<file>:<line>:<col>`, the end of input last
def private placed(text : string) : string {
    var unit : CUnit
    if (!c_tokens_of_text(unit, text, "t.c")) {
        return "error: {unit.err}"
    }
    var parts : array<string>
    parts |> reserve(length(unit.toks))
    for (t in range(length(unit.toks))) {
        let spelling = unit.toks[t].kind == int(CTok.EOF) ? "$" : c_spelling(unit, t)
        parts |> push("{spelling}@{c_where(unit, t)}")
    }
    return join(parts, " ")
}

// the kind of the one token of `text`
def private kind_of(text : string) : int {
    var unit : CUnit
    c_tokens_of_text(unit, text, "t.c")
    return length(unit.toks) == 2 ? unit.toks[0].kind : -1
}

[test(description = "an identifier is a keyword by its interned symbol: every C99, C11 and GNU spelling has its kind, any other name stays an identifier")]
def test_keywords(t : T?) {
    t |> run("the C99 keywords") @(t : T?) {
        t |> equal(lexed("auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while _Bool _Complex _Imaginary"),
                   "K:auto K:break K:case K:char K:const K:continue K:default K:do K:double K:else K:enum K:extern K:float K:for K:goto K:if K:inline K:int K:long K:register K:restrict K:return K:short K:signed K:sizeof K:static K:struct K:switch K:typedef K:union K:unsigned K:void K:volatile K:while K:_Bool K:_Complex K:_Imaginary")
    }
    t |> run("the C11 keywords") @(t : T?) {
        t |> equal(lexed("_Alignas _Alignof _Atomic _Generic _Noreturn _Static_assert _Thread_local"),
                   "K:_Alignas K:_Alignof K:_Atomic K:_Generic K:_Noreturn K:_Static_assert K:_Thread_local")
    }
    t |> run("every spelling of the table lexes to its kind; a GNU alternate to its standard keyword's") @(t : T?) {
        for (kw in KEYWORDS) {
            t |> equal(kind_of(kw._0), int(kw._1), kw._0)
        }
        t |> equal(kind_of("__const__"), int(CTok.CONST))
        t |> equal(kind_of("__inline__"), int(CTok.INLINE))
        t |> equal(kind_of("__attribute"), int(CTok.ATTRIBUTE))
        t |> equal(kind_of("asm"), int(CTok.ASM))
        t |> equal(kind_of("typeof"), int(CTok.TYPEOF))
        t |> equal(kind_of("__PRETTY_FUNCTION__"), int(CTok.FUNC_NAME))
    }
    t |> run("a name near a keyword, a C23 or C++ keyword and a builtin function are identifiers") @(t : T?) {
        t |> equal(lexed("Int __attribute__x _bool bool true nullptr __builtin_expect __builtin_choose_expr typeof_ $int"),
                   "I:Int I:__attribute__x I:_bool I:bool I:true I:nullptr I:__builtin_expect I:__builtin_choose_expr I:typeof_ I:$int")
    }
    t |> run("a name interned before the unit opened keeps its symbol and is a keyword or not by its spelling") @(t : T?) {
        var unit : CUnit
        c_tokens_of_text(unit, "x int", "a.c")
        let x = unit.toks[0].sym
        c_tokens_of_text(unit, "int x", "b.c")
        t |> equal(unit.toks[0].kind, int(CTok.INT))
        t |> equal(unit.toks[1].kind, int(CTok.IDENTIFIER))
        t |> equal(unit.toks[1].sym, x)
    }
}

[test(description = "a universal character name naming a basic character - `$`, `@` and a backquote among them - or a surrogate, or digits past 32 bits, is the pp-lexer's error with clang's message, in either spelling and the delimited one, so no keyword or name is spelled through one; one past U+10FFFF or one Annex D.1 does not admit first is a token no C token is, as clang lexes it, one naming Unicode whitespace is whitespace, as clang's compile reads it; any other UCN stays in its name")]
def test_ucn_identifiers(t : T?) {
    t |> equal(lexed("\\u0069nt x"), "error: t.c:1:1: character 'i' cannot be specified by a universal character name")
    t |> equal(lexed("x \\U00000041"), "error: t.c:1:3: character 'A' cannot be specified by a universal character name")
    t |> equal(lexed("\\ud800"), "error: t.c:1:1: invalid universal character")
    t |> equal(lexed("\\U00110000"), "P:\\U00110000")
    t |> equal(lexed("\\u0080"), "error: t.c:1:1: universal character name refers to a control character")
    t |> equal(lexed("\\udfff"), "error: t.c:1:1: invalid universal character")
    t |> equal(lexed("\\U0010FFFF"), "P:\\U0010FFFF")
    t |> equal(lexed("\\u0024y"), "error: t.c:1:1: character '$' cannot be specified by a universal character name")
    t |> equal(lexed("a\\u0040"), "error: t.c:1:2: character '@' cannot be specified by a universal character name")
    t |> equal(lexed("a\\u00e9 \\U0001F600 x\\u\{e9\}"), "I:a\\u00e9 I:\\U0001F600 I:x\\u\{e9\}")
    t |> equal(lexed("x\\u00e9 x\\u00e9 \\u0069nt"), "error: t.c:1:17: character 'i' cannot be specified by a universal character name")
    t |> equal(lexed("a\\u\{110000\}"), "error: t.c:1:2: character <U+110000> not allowed in an identifier")
    t |> equal(lexed("a\\u\{D800\}"), "error: t.c:1:2: invalid universal character")
    t |> equal(lexed("a\\u\{24\}b"), "error: t.c:1:2: character '$' cannot be specified by a universal character name")
    t |> equal(lexed("int \\u\{69\}nt"), "error: t.c:1:5: character 'i' cannot be specified by a universal character name")
    t |> equal(lexed("caf\\u\{1000000e9\}"), "error: t.c:1:5: hex escape sequence out of range")
    t |> equal(lexed("x\\u00A0y"), "I:x I:y")
    t |> equal(lexed("int caf\\N\{LATIN SMALL LETTER E WITH ACUTE\} = caf\\u00e9;"), "K:int I:caf\\N\{LATIN SMALL LETTER E WITH ACUTE\} P:= I:caf\\u00e9 P:;")
    t |> equal(lexed("int caf\\N\{NOT A NAME\};"), "error: t.c:1:11: 'NOT A NAME' is not a valid Unicode character name")
}

[test(description = "a pp-number is an integer or a floating constant by C11 6.4.4, its suffix checked; one that is neither is an error naming it")]
def test_numbers(t : T?) {
    t |> run("integer constants: decimal, octal, hexadecimal, GNU binary, every suffix") @(t : T?) {
        t |> equal(lexed("0 42 017 0x1F 0X1f 0b101 0B1 42u 42U 42l 42L 42ul 42Lu 42ll 42LL 42ull 42LLU 42llu 0x1fULL 07lu"),
                   "N:0 N:42 N:017 N:0x1F N:0X1f N:0b101 N:0B1 N:42u N:42U N:42l N:42L N:42ul N:42Lu N:42ll N:42LL N:42ull N:42LLU N:42llu N:0x1fULL N:07lu")
    }
    t |> run("floating constants: decimal and hexadecimal, every suffix") @(t : T?) {
        t |> equal(lexed("1.0 .5 1. 1e10 1E-3 1.5f 1.5F 1.5l 2e+3L 09.5 0x1p3 0x1.8p-2 0x.8P1f 0X1P+4L 1.e5"),
                   "F:1.0 F:.5 F:1. F:1e10 F:1E-3 F:1.5f F:1.5F F:1.5l F:2e+3L F:09.5 F:0x1p3 F:0x1.8p-2 F:0x.8P1f F:0X1P+4L F:1.e5")
    }
    t |> run("a pp-number that is no constant is clang's error at clang's byte") @(t : T?) {
        let bad = fixed_array(("09", 1, "invalid digit '9' in octal constant"), ("0b2", 1, "invalid digit 'b' in octal constant"),
                              ("0x", 1, "invalid suffix 'x' on integer constant"), ("0xg", 1, "invalid suffix 'xg' on integer constant"),
                              ("1lL", 1, "invalid suffix 'lL' on integer constant"), ("1uu", 1, "invalid suffix 'uu' on integer constant"),
                              ("1lul", 1, "invalid suffix 'lul' on integer constant"), ("1lll", 1, "invalid suffix 'lll' on integer constant"),
                              ("1.5ff", 3, "invalid suffix 'ff' on floating constant"), ("1.5u", 3, "invalid suffix 'u' on floating constant"),
                              ("0x1.8", 5, "hexadecimal floating constant requires an exponent"), ("1e", 1, "exponent has no digits"),
                              ("1e+", 1, "exponent has no digits"), ("0x1p", 3, "exponent has no digits"),
                              ("12abc", 2, "invalid digit 'a' in decimal constant"), ("1..2", 2, "invalid suffix '.2' on floating constant"),
                              ("0b", 1, "invalid digit 'b' in octal constant"), (".5e3x", 4, "invalid suffix 'x' on floating constant"),
                              ("0xp1", 1, "invalid suffix 'xp1' on integer constant"), ("0x.p1", 3, "hexadecimal floating constant requires a significand"),
                              ("0b12", 3, "invalid digit '2' in binary constant"), ("0b1z", 0, "'size_t' suffix for literals is a C++23 feature"),
                              ("08", 1, "invalid digit '8' in octal constant"), ("08u", 1, "invalid digit '8' in octal constant"),
                              ("0x1g", 3, "invalid suffix 'g' on integer constant"), ("1z", 0, "'size_t' suffix for literals is a C++23 feature"),
                              ("0o8", 1, "invalid suffix 'o8' on integer constant"), ("1i64", 1, "invalid suffix 'i64' on integer constant"),
                              ("1.5e3ll", 5, "invalid suffix 'll' on floating constant"), ("0e", 1, "exponent has no digits"),
                              ("0x1pz", 3, "exponent has no digits"), ("1.5ii", 3, "invalid suffix 'ii' on floating constant"),
                              ("1\\u00e9", 1, "invalid suffix '\\u00e9' on integer constant"), ("1.0\\u00e9", 3, "invalid suffix '\\u00e9' on floating constant"),
                              ("1\xC3\xA9", 1, "invalid suffix '\xC3\xA9' on integer constant"), ("1\xCD\xB8", 1, "invalid suffix '<U+0378>' on integer constant"),
                              ("18446744073709551616", 0, "integer literal is too large to be represented in any integer type"),
                              ("1Z", 0, "'size_t' suffix for literals is a C++23 feature"), ("1.0f1", 3, "invalid suffix 'f1' on floating constant"))
        for (b in bad) {
            t |> equal(lexed("x {b._0}"), "error: t.c:1:{3 + b._1}: {b._2}", b._0)
        }
    }
    t |> run("the forms clang takes beyond C17's: imaginary, `q`, `f16`, `wb`, `0o`") @(t : T?) {
        t |> equal(lexed("1i 1j 1ui 0x1i 1.5i 1.5fi 1.5if 1.5fj 1.5q 1.0f16 1e5q 1wb 1uwb 0o17 0x1.p1"),
                   "N:1i N:1j N:1ui N:0x1i F:1.5i F:1.5fi F:1.5if F:1.5fj F:1.5q F:1.0f16 F:1e5q N:1wb N:1uwb N:0o17 F:0x1.p1")
    }
    t |> run("a macro body's number errs at the macro name, an argument's at its byte") @(t : T?) {
        t |> equal(expanded([("main.c", "#define N 2\xC3\xA9\nint e = N;")]), "error: main.c:2:9: invalid suffix '\xC3\xA9' on integer constant")
        t |> equal(expanded([("main.c", "#define ID(x) x\nint f = ID(3\xC3\xA9);")]), "error: main.c:2:13: invalid suffix '\xC3\xA9' on integer constant")
    }
}

[test(description = "character constants and string literals keep their prefixes, and adjacent string literals stay separate tokens for the parser to join")]
def test_literals(t : T?) {
    t |> equal(lexed("'a' L'b' u'c' U'd' '\\n' \"s\" u8\"s\" L\"s\" \"a\" \"b\""),
               "C:'a' C:L'b' C:u'c' C:U'd' C:'\\n' S:\"s\" S:u8\"s\" S:L\"s\" S:\"a\" S:\"b\"")
}

[test(description = "every C punctuator keeps the pp-lexer's kind, a digraph the kind of what it spells, `::` is two colons; `#`, `##` and any other character are tokens no C token is, which clang's parser refuses")]
def test_punctuators(t : T?) {
    t |> run("every punctuator of 6.4.6 but `#` and `##`") @(t : T?) {
        let puncts = "[ ] ( ) \{ \} . -> ++ -- & * + - ~ ! / % << >> < > <= >= == != ^ | && || ? : ; ... = *= /= %= += -= <<= >>= &= ^= |= ,"
        let expected <- [for (p in split(puncts, " ")); "P:{p}"]
        t |> equal(lexed(puncts), join(expected, " "))
    }
    t |> run("a punctuator's kind names it in a message") @(t : T?) {
        t |> equal(kind_of("<<="), int(CTok.SHL_ASSIGN))
        t |> equal(c_kind_name(int(CTok.SHL_ASSIGN)), "<<=")
        t |> equal(c_kind_name(int(CTok.LBRACE)), "\{")
        t |> equal(c_kind_name(int(CTok.GNU_ALIGNOF)), "__alignof__")
        t |> equal(c_kind_name(int(CTok.IDENTIFIER)), "token kind 256")
    }
    t |> run("`::` is two colons, as C17 has no `::` and GNU asm spells `:` twice") @(t : T?) {
        t |> equal(placed("a::b"), "a@t.c:1:1 :@t.c:1:2 :@t.c:1:3 b@t.c:1:4 $@t.c:1:5")
    }
    t |> run("a digraph") @(t : T?) {
        t |> equal(kind_of("<:"), int(CTok.LBRACKET))
        t |> equal(kind_of("%>"), int(CTok.RBRACE))
    }
    t |> run("a preprocessor-only punctuator, an unterminated quote, a bad byte or a control byte is a token, which clang's parser refuses") @(t : T?) {
        t |> equal(lexed("a # b"), "I:a P:# I:b")
        t |> equal(lexed("a ## b"), "I:a P:## I:b")
        t |> equal(lexed("a @"), "I:a P:@")
        t |> equal(lexed("\\"), "P:\\")
        t |> equal(lexed("`"), "P:`")
        t |> equal(lexed("x \"abc"), "I:x P:\"abc")
        t |> equal(lexed("a \x01 b \x7F"), "I:a P:\x01 I:b P:\x7F")
    }
    t |> run("an unterminated comment is an error at its `/*`") @(t : T?) {
        t |> equal(lexed("a /* b"), "error: t.c:1:3: unterminated /* comment")
    }
}

[test(description = "a line marker places the lines after it in the file and at the line it names; any other directive is an error")]
def test_line_markers(t : T?) {
    t |> run("markers with and without flags, `#line`, and a marker that keeps the file") @(t : T?) {
        t |> equal(placed("a\n# 1 \"a.c\"\nb\n# 10 \"b.h\" 1 3 4\n  c d\n\ne\n# 3 \"a.c\" 2\nf\n#line 20 \"c.h\"\ng\n# 5\nh"),
                   "a@t.c:1:1 b@a.c:1:1 c@b.h:10:3 d@b.h:10:5 e@b.h:12:1 f@a.c:3:1 g@c.h:20:1 h@c.h:5:1 $@c.h:5:2")
    }
    t |> run("a file a marker names again has the id it had; file 1 is the predefined macros' buffer") @(t : T?) {
        var unit : CUnit
        c_tokens_of_text(unit, "# 1 \"a.c\"\nb\n# 1 \"b.h\"\nc\n# 2 \"a.c\"\nd", "t.c")
        t |> equal(unit.toks[0].file, 2)
        t |> equal(unit.toks[1].file, 3)
        t |> equal(unit.toks[2].file, 2)
        t |> equal(c_file_name(unit, 1), "<built-in>")
        t |> equal(c_file_name(unit, 3), "b.h")
    }
    t |> run("a marker at the end of the unit leaves the end placed after the last token") @(t : T?) {
        t |> equal(placed("x\n# 4 \"y.h\""), "x@t.c:1:1 $@t.c:1:2")
        t |> equal(placed(""), "$@t.c:1:1")
        t |> equal(placed("# 5\n\"s\""), "\"s\"@t.c:5:1 $@t.c:5:4")
    }
    t |> run("any other directive is the preprocessor's: done, a `#define` expanding nothing here") @(t : T?) {
        t |> equal(lexed("x\n#pragma once\ny"), "I:x I:y")
        t |> equal(lexed("# 1 \"h.h\"\n#define A 1\nA"), "I:A")
        t |> equal(lexed("x\n#\ny"), "I:x I:y")
        t |> equal(lexed("x\n#\nline 7\ny"), "I:x I:line N:7 I:y")
        t |> equal(lexed("x\n#\n5\ny"), "I:x N:5 I:y")
    }
    t |> run("a malformed directive is the preprocessor's error at its place") @(t : T?) {
        t |> equal(lexed("x\n#assert y\nz"), "error: t.c:2:2: invalid preprocessing directive")
        t |> equal(lexed("# 0x10 \"a.c\""), "error: t.c:1:4: GNU line marker directive requires a simple digit sequence")
        t |> equal(lexed("# 3 L\"w.h\"\nx"), "error: t.c:1:5: invalid filename for line marker directive")
        t |> equal(lexed("# 3 u8\"w.h\"\nx"), "error: t.c:1:5: invalid filename for line marker directive")
        t |> equal(lexed("# 4294967296 \"a.c\""), "error: t.c:1:3: line marker directive requires a positive integer argument")
        t |> equal(lexed("x\n# 4 \"a.c\" 2\ny"), "error: t.c:2:11: invalid line marker flag '2': cannot pop empty include stack")
        t |> equal(lexed("#line x"), "error: t.c:1:7: #line directive requires a positive integer argument")
        t |> equal(lexed("#include \"other.h\"\nx"), "error: t.c:1:10: 'other.h' file not found")
    }
    t |> run("a warning is no error") @(t : T?) {
        t |> equal(lexed("#ifdef A\n#endif B\nx"), "I:x")
    }
}

// the heap and string-heap allocations of a read of `text` in `unit`, opened again first: the C tokens
// read (`c_tokens`), or the preprocessor alone, its tokens read and dropped; and the tokens' count
def private allocations_of_read(var unit : CUnit; text : string; c_tokens : bool) : int3 {
    var bytes : array<uint8>
    bytes |> reserve(length(text) + 1)
    for (c in text) {
        bytes |> push(uint8(c))
    }
    c_tokens_open(unit, bytes, "t.c")
    let heap = int(heap_allocation_count())
    let strings = int(string_heap_allocation_count())
    var count = 0
    if (c_tokens) {
        c_tokens_read(unit)
        count = length(unit.toks)
    } else {
        while (pp_next_token(unit.pp)) {
            count++
        }
        count++
    }
    return int3(count, int(heap_allocation_count()) - heap, int(string_heap_allocation_count()) - strings)
}

[test(description = "reading a unit's C tokens allocates nothing on top of what the preprocessor alone allocates over the same text, a line marker's cost included: no string, the token array's doublings and the new names on a first read, nothing on a second")]
def test_no_allocation(t : T?) {
    let line = "x = y[0x10] * (z - 1.5f) + sizeof(int) ; s = \"a\" ;\n"
    let plain = build_string() $(var w) {
        for (_i in range(400)) {
            w |> write(line)
        }
    }
    let marked = build_string() $(var w) {
        for (i in range(400)) {
            if (i % 50 == 0) {
                w |> write("# {i + 1} \"{i % 100 == 0 ? "a.h" : "b.h"}\" 1\n")
            }
            w |> write(line)
        }
    }
    for (text, what in fixed_array(plain, marked), fixed_array("plain", "8 line markers")) {
        var alone, unit : CUnit
        let pp_first = allocations_of_read(alone, text, false)
        let first = allocations_of_read(unit, text, true)
        t |> success(first.x > 8000, "{what}: {first.x} tokens")
        t |> equal(first.x, pp_first.x, "{what}: a C token per preprocessor token")
        t |> equal(first.z - pp_first.z, 0, "{what}: string allocations past the preprocessor's {pp_first.z}, first read")
        t |> success(first.y - pp_first.y <= 20, "{what}: heap allocations {first.y} past the preprocessor's {pp_first.y} for {first.x} tokens: the array's doublings and the new names")
        let pp_again = allocations_of_read(alone, text, false)
        let again = allocations_of_read(unit, text, true)
        t |> equal(again.x, first.x)
        t |> equal(again.y - pp_again.y, 0, "{what}: heap allocations past the preprocessor's {pp_again.y}, the array grown and every name known")
        t |> equal(again.z - pp_again.z, 0, "{what}: string allocations past the preprocessor's {pp_again.z}, every name known")
    }
    // the whole read of the marked text: a line marker costs what the preprocessor's `#line` costs,
    // pinned at today's ceiling, which may only go down (PP request: a marker read allocates nothing)
    var alone : CUnit
    allocations_of_read(alone, marked, false)
    let markers = allocations_of_read(alone, marked, false)
    t |> success(markers.z <= 5 * 8, "string allocations {markers.z} of the preprocessor for 8 line markers")
    t |> success(markers.y <= 1 + 2 * 8, "heap allocations {markers.y} of the preprocessor for 8 line markers, one of them the unit's")
}

// a unit of C source over the in-memory `files` (path, text pairs), read from `main.c` with macro
// expansion
def private expanded_unit(var unit : CUnit; files : array<tuple<string; string>>) : bool {
    var mem = new PpMemoryProvider()
    for (f in files) {
        mem->add(f._0, f._1)
    }
    return c_tokens_expand(unit, mem, "main.c", array<string>(), array<string>(), 1000000000l)
}

// every token of the expanded `main.c` placed as `placed` writes them, or `error: <message>`
def private expanded(files : array<tuple<string; string>>) : string {
    var unit : CUnit
    if (!expanded_unit(unit, files)) {
        return "error: {unit.err}"
    }
    var parts : array<string>
    parts |> reserve(length(unit.toks))
    for (t in range(length(unit.toks))) {
        let spelling = unit.toks[t].kind == int(CTok.EOF) ? "$" : c_spelling(unit, t)
        parts |> push("{spelling}@{c_where(unit, t)}")
    }
    return join(parts, " ")
}

[test(description = "a C token keeps its place in the expansion record: the call it was handed out under (-1 for the source, the `::` split's second colon its first's) and the argument copy it is in (0 for none), as the preprocessor handed it out")]
def test_expansion_record_of_tokens(t : T?) {
    var unit : CUnit
    t |> success(expanded_unit(unit, [("main.c", "#define F(x) [x]\n#define C(x) x\nF(a) b C(::)")]))
    var parts : array<string>
    for (tok in unit.toks) {
        continue if (tok.kind == int(CTok.EOF))
        let copy = tok.copy == 0 ? "-" : "{unit.pp.expansion.copies[tok.copy].call}.{unit.pp.expansion.copies[tok.copy].k}"
        parts |> push("{tok.made_by}/{copy}")
    }
    t |> equal(join(parts, " "), "0/- 0/0.0 0/- -1/- 1/1.0 1/1.0")
}

[test(description = "C source read with macro expansion: a token an expansion makes stands at the outermost macro name, as clang's expansion location does; a source token at its own place")]
def test_expansion_places(t : T?) {
    t |> run("an object-like and a function-like call, an argument on a later line") @(t : T?) {
        t |> equal(expanded([("main.c", "#define N 4\n#define ADD(a, b) a + b\nint x = ADD(N,\n  2);")]),
                   "int@main.c:3:1 x@main.c:3:5 =@main.c:3:7 4@main.c:3:9 +@main.c:3:9 2@main.c:3:9 ;@main.c:4:5 $@main.c:4:6")
    }
    t |> run("a call inside a call's replacement stands at the outer name") @(t : T?) {
        t |> equal(expanded([("main.c", "#define ONE 1\n#define F(v) v + ONE\n  F(2)")]),
                   "2@main.c:3:3 +@main.c:3:3 1@main.c:3:3 $@main.c:3:7")
    }
    t |> run("a token of an included file names that file, and `#line` moves the place") @(t : T?) {
        t |> equal(expanded([("main.c", "#include \"h.h\"\n#line 40 \"m.c\"\nb"), ("h.h", "a")]),
                   "a@./h.h:1:1 b@m.c:40:1 $@m.c:40:2")
    }
}

[test(description = "a pasted or stringified token keeps its spelling after the preprocessor reuses its pool: the unit copies it")]
def test_scratch_spellings(t : T?) {
    var unit : CUnit
    let clean = expanded_unit(unit, [("main.c", "#define CAT(a, b) a ## b\n#define S(x) #x\nint CAT(fo, o) = CAT(1, 2); char *p = S(a  b); int CAT(x, y);")])
    t |> success(clean, unit.err)
    let spellings <- [for (k in range(length(unit.toks) - 1)); c_spelling(unit, k)]
    t |> equal(join(spellings, " "), "int foo = 12 ; char * p = \"a b\" ; int xy ;")
    t |> equal(unit.toks[1].kind, int(CTok.IDENTIFIER))
    t |> equal(unit.toks[3].kind, int(CTok.INT_CONSTANT))
    t |> equal(unit.toks[9].kind, int(CTok.STRING_LITERAL))
    let foo = c_symbol(unit, "foo")
    t |> equal(unit.toks[1].sym, foo)
}

[test(description = "an error of the preprocessor ends the read at its place: a directive's, a fatal `#include`'s, the lexer's under `#line`, and a token an expansion makes")]
def test_preprocessor_errors(t : T?) {
    t |> equal(expanded([("main.c", "int a;\n#error boom\nint b;")]), "error: main.c:2:2: boom")
    t |> equal(expanded([("main.c", "int a;\n#include \"h.h\"")]), "error: main.c:2:10: 'h.h' file not found")
    t |> equal(expanded([("main.c", "#include \"h.h\""), ("h.h", "x\n#error inner")]), "error: ./h.h:2:2: inner")
    t |> equal(expanded([("main.c", "#line 10 \"q.c\"\nx /* b")]), "error: q.c:10:3: unterminated /* comment")
    t |> equal(expanded([("main.c", "#define AT(x) x @\nint a;\n  AT(1)")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 1@main.c:3:3 @@main.c:3:3 $@main.c:3:8")
    t |> equal(expanded([("main.c", "#define BAD 08\nint a = BAD;")]), "error: main.c:2:9: invalid digit '8' in octal constant")
}

[test(description = "the text of a token range: the bytes between its ends when they are source tokens of one file in order, else the spellings with a blank between")]
def test_range_text(t : T?) {
    var unit : CUnit
    expanded_unit(unit, [("main.c", "#define CALL f(1,2)\nint x = g( 3 ,4 ); int y = CALL;")])
    t |> equal(c_range_text(unit, 4, 8), "( 3 ,4 )")
    t |> equal(c_range_text(unit, 13, 18), "f ( 1 , 2 )")
    t |> equal(c_range_text(unit, 8, 13), ") ; int y = f")
}

// spec: docs/c-ir-spec.md:19 - the refused pragma is `comment`, which Dumper A also fails closed on (unsupported
// declaration PragmaCommentDecl, probes f3b/dumper_a_comment.log)
[test(description = "a pragma the C-IR refuses (`REFUSED_PRAGMAS`) is refused at its place; `pack`, `ms_struct` and a well-formed STDC one are an annotation token at clang's place (probes f3/n03, p04, p07, d1/ms1); `#pragma GCC error` is an error; `weak`, `redefine_extname`, a diagnostic, message or ident pragma, which change no Dumper A output, pass")]
def test_pragmas(t : T?) {
    t |> equal(expanded([("main.c", "int a;\n#pragma pack(1)\nint b;")]), "int@main.c:1:1 a@main.c:1:5 ;@main.c:1:6 @main.c:2:9 int@main.c:3:1 b@main.c:3:5 ;@main.c:3:6 $@main.c:3:7")
    t |> equal(expanded([("main.c", "int a;\n#pragma weak a\n")]), "int@main.c:1:1 a@main.c:1:5 ;@main.c:1:6 $@main.c:1:7")
    t |> equal(expanded([("main.c", "struct S \{ int a; \};\n#pragma ms_struct on\n")]), "struct@main.c:1:1 S@main.c:1:8 \{@main.c:1:10 int@main.c:1:12 a@main.c:1:16 ;@main.c:1:17 \}@main.c:1:19 ;@main.c:1:20 @main.c:2:9 $@main.c:2:9")
    // Dumper A refuses: unsupported declaration PragmaCommentDecl (probes f3b/dumper_a_comment.log)
    t |> equal(expanded([("main.c", "struct S \{ int a; \};\n#pragma comment(lib, \"m\")\n")]), "error: main.c:2:2: the pragma '#pragma comment(lib, \"m\")' is not parsed")
    t |> equal(expanded([("main.c", "#pragma redefine_extname a b\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "int a = 1;\n#pragma GCC error \"boom\"\nint x;")]), "error: main.c:2:13: boom")
    t |> equal(expanded([("main.c", "_Pragma(\"GCC poison z\") int z;")]), "error: main.c:1:29: attempt to use a poisoned identifier")
    t |> equal(expanded([("main.c", "#pragma STDC FP_CONTRACT ON\nint a;")]), "@main.c:1:14 int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#pragma GCC diagnostic push\n#pragma clang diagnostic ignored \"-Wall\"\n#pragma message(\"hi\")\n#pragma GCC warning \"w\"\n#ident \"v1\"\nint a;")]),
               "int@main.c:6:1 a@main.c:6:5 ;@main.c:6:6 $@main.c:6:7")
    t |> equal(lexed("x\n#pragma pack(2)\ny"), "I:x P: I:y")
}

[test(description = "a token the preprocessor counted is found in the unit's tokens past every `::` split before it, as a pragma's `emitted` count names it")]
def test_token_index(t : T?) {
    var unit : CUnit
    let clean = expanded_unit(unit, [("main.c", "a::b\n#pragma GCC diagnostic push\nc d::e f")])
    t |> success(clean, unit.err)
    t |> equal(length(unit.pp.pragmas), 1)
    let at = c_token_index(unit, unit.pp.pragmas[0].emitted)
    t |> equal(c_spelling(unit, at), "c")
    t |> equal(c_spelling(unit, c_token_index(unit, 6)), "e")
    t |> equal(c_spelling(unit, c_token_index(unit, 7)), "f")
    t |> equal(c_spelling(unit, c_token_index(unit, 0)), "a")
}

[test(description = "a lexer error takes its own file's place, a header's under the includer; one in a group the preprocessor skips is no error (clang lexes no skipped group's bytes as text)")]
def test_lexer_error_places(t : T?) {
    t |> equal(expanded([("main.c", "a\n#include \"h.h\"\n\n\n\nb"), ("h.h", "x\ny /* oops")]), "error: ./h.h:2:3: unterminated /* comment")
    t |> equal(expanded([("main.c", "#include \"h.h\"\nb"), ("h.h", "#line 40 \"q.h\"\nx /* oops")]), "error: q.h:40:3: unterminated /* comment")
    let skipped = expanded([("main.c", "#if 0\n\xff\n#endif\nint x;")])
    t |> equal(skipped, "int@main.c:4:1 x@main.c:4:5 ;@main.c:4:6 $@main.c:4:7")
}

[test(description = "the first error is the first the unit's reading meets: a lexer error inside a call before the call's own unterminated error")]
def test_error_order(t : T?) {
    t |> equal(expanded([("main.c", "#define F(x) x\nF(\xff\n")]), "error: main.c:2:3: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "#define F(x) x\nF(a /* open\n")]), "error: main.c:2:5: unterminated /* comment")
    t |> equal(expanded([("main.c", "int a;\n#error first\n\xff")]), "error: main.c:2:2: first")
}

[test(description = "a byte that starts no UTF-8 character is clang's compile error where its lexer reads text - between tokens, in a name, a pp-number, a call's argument, one stringified or pasted - at the byte; none in a comment, a plain literal, a skipped group or a macro body no expansion reads")]
def test_invalid_utf8_refused_as_clang_compiles(t : T?) {
    t |> equal(expanded([("main.c", "a \x80 b\n")]), "error: main.c:1:3: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "ab\x80cd\n")]), "error: main.c:1:3: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "ab\x80 \x80cd\n")]), "error: main.c:1:3: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "a \xc2 \xe2\x82 b\n")]), "error: main.c:1:3: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "int x = 1\x80;\n")]), "error: main.c:1:10: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "#define I(x)\nI(\x80)\nz\n")]), "error: main.c:2:3: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "#define S(x) #x\nS(a \x80 b)\nS(\x80)\n")]), "error: main.c:2:5: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "#define C(x,y) x##y\nC(a,\x80)\nC(\x80,b)\n")]), "error: main.c:2:5: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "/* \x80 */ int a; // \x80\n")]), "int@main.c:1:9 a@main.c:1:13 ;@main.c:1:14 $@main.c:1:15")
    t |> equal(expanded([("main.c", "char *s = \"s\x80t\";\nint c = '\x80';\n")]),
               "char@main.c:1:1 *@main.c:1:6 s@main.c:1:7 =@main.c:1:9 \"s\x80t\"@main.c:1:11 ;@main.c:1:16 int@main.c:2:1 c@main.c:2:5 =@main.c:2:7 '\x80'@main.c:2:9 ;@main.c:2:12 $@main.c:2:13")
    t |> equal(expanded([("main.c", "#if 0\n\x80\n#endif\nint a;\n")]), "int@main.c:4:1 a@main.c:4:5 ;@main.c:4:6 $@main.c:4:7")
    t |> equal(expanded([("main.c", "#define M a \x80 b\nint a;\n")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
}

[test(description = "a character past ASCII is clang's compile error where its lexer reads text, as its -E is not: one no name starts is unexpected, one Annex D admits only past a name's start is not allowed there, one Annex D does not admit in a name or a pp-number - in UTF-8 or a UCN - is not allowed in an identifier, the first in reading order; Unicode whitespace is whitespace; none in a comment, a literal, a skipped group or a macro body")]
def test_unicode_chars_refused_as_clang_compiles(t : T?) {
    let shape = "\xc2\x80\xdf\xbf\xe0\xa0\x80\xed\x9f\xbf\xee\x80\x80\xf0\x90\x80\x80\xf4\x8f\xbf\xbf"
    t |> equal(expanded([("main.c", "#define I(x)\nI({shape})\nI(\x80)\n")]), "error: main.c:2:3: unexpected character <U+0080>")
    t |> equal(expanded([("main.c", "#define I(x)\nI({slice(shape, 2)})\nI(\x80)\n")]), "error: main.c:2:11: character <U+E000> not allowed in an identifier")
    t |> equal(expanded([("main.c", "#define I(x)\nI(\xdf\xbf\xe0\xa0\x80\xed\x9f\xbf\xf0\x90\x80\x80)\nI(\x80)\n")]),
               "error: main.c:3:3: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "int a; \xc2\x80 int b;\n")]), "error: main.c:1:8: unexpected character <U+0080>")
    t |> equal(expanded([("main.c", "int a\xee\x80\x80b;\n")]), "error: main.c:1:6: character <U+E000> not allowed in an identifier")
    t |> equal(expanded([("main.c", "int a\xf4\x8f\xbf\xbf;\n")]), "error: main.c:1:6: character <U+10FFFF> not allowed in an identifier")
    t |> equal(expanded([("main.c", "int a\xee\x80\x80b\xee\x80\x81;\n")]), "error: main.c:1:6: character <U+E000> not allowed in an identifier")
    t |> equal(expanded([("main.c", "int a\\uE000b;\n")]), "error: main.c:1:6: character <U+E000> not allowed in an identifier")
    t |> equal(expanded([("main.c", "int a\\u\{E000\}b;\n")]), "error: main.c:1:6: character <U+E000> not allowed in an identifier")
    t |> equal(expanded([("main.c", "int \xcc\x81a;\n")]), "error: main.c:1:5: character <U+0301> not allowed at the start of an identifier")
    t |> equal(expanded([("main.c", "int a = 1\xee\x80\x80;\n")]), "error: main.c:1:10: character <U+E000> not allowed in an identifier")
    t |> equal(expanded([("main.c", "int a = 1\xc2\x80;\n")]), "error: main.c:1:10: character <U+0080> not allowed in an identifier")
    t |> equal(expanded([("main.c", "int a = 1\\uE000;\n")]), "error: main.c:1:10: character <U+E000> not allowed in an identifier")
    t |> equal(expanded([("main.c", "#define I(x)\nI(\xc2\x80\xdf\xbf\xee\x80\x80)\nint a;\n")]), "error: main.c:2:3: unexpected character <U+0080>")
    t |> equal(expanded([("main.c", "#define S(x) #x\nchar *s = S(\xc2\x80);\n")]), "error: main.c:2:13: unexpected character <U+0080>")
    t |> equal(expanded([("main.c", "int \xdf\xbf\xe0\xa0\x80;\n")]), "int@main.c:1:1 \xdf\xbf\xe0\xa0\x80@main.c:1:5 ;@main.c:1:10 $@main.c:1:11")
    t |> equal(expanded([("main.c", "int\xc2\xa0a;\n")]), "int@main.c:1:1 a@main.c:1:6 ;@main.c:1:7 $@main.c:1:8")
    t |> equal(expanded([("main.c", "int\\u00A0a;\n")]), "int@main.c:1:1 a@main.c:1:10 ;@main.c:1:11 $@main.c:1:12")
    t |> equal(expanded([("main.c", "int\xc2\x85a\xe1\x9a\x80b;\n")]), "int@main.c:1:1 a@main.c:1:6 b@main.c:1:10 ;@main.c:1:11 $@main.c:1:12")
    t |> equal(expanded([("main.c", "#define M \xc2\x80 a\xee\x80\x80\nint a;\n")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#if 0\n\xc2\x80 a\xee\x80\x80\n#endif\nint a;\n")]), "int@main.c:4:1 a@main.c:4:5 ;@main.c:4:6 $@main.c:4:7")
    t |> equal(expanded([("main.c", "char *s = \"\xc2\x80\xee\x80\x80\";\n")]), "char@main.c:1:1 *@main.c:1:6 s@main.c:1:7 =@main.c:1:9 \"\xc2\x80\xee\x80\x80\"@main.c:1:11 ;@main.c:1:18 $@main.c:1:19")
    t |> equal(expanded([("main.c", "/* \xc2\x80 */ int a;\n")]), "int@main.c:1:10 a@main.c:1:14 ;@main.c:1:15 $@main.c:1:16")
}

[test(description = "an escape error in a C literal is clang's compile error once read: at the escape's byte where the literal is spelled in the file, an argument's too, at the macro name for a macro body's (clang 22 -fsyntax-only)")]
def test_literal_escape_error_places(t : T?) {
    let defs = "#define S \"x\\N\{BOGUS\}\"\n#define ID(a) a\n"
    t |> equal(expanded([("main.c", "{defs}const char *p = S;\n")]), "error: main.c:3:17: 'BOGUS' is not a valid Unicode character name")
    t |> equal(expanded([("main.c", "{defs}const char *q = ID(\"ab\\N\{NULL\}\");\n")]), "error: main.c:3:23: universal character name refers to a control character")
    t |> equal(expanded([("main.c", "const char *q = \"\\N\{GREEK SMALL LETTER ALPHA\}\\q\";\n")]),
               "const@main.c:1:1 char@main.c:1:7 *@main.c:1:12 q@main.c:1:13 =@main.c:1:15 \"\\N\{GREEK SMALL LETTER ALPHA\}\\q\"@main.c:1:17 ;@main.c:1:49 $@main.c:1:50")
}

[test(description = "a prefixed literal holding a byte that starts no UTF-8 character is clang's compile error once read: at the byte where the literal is spelled in the file, an argument's too, at the macro name for a macro body's or a pasted one; none for one an expansion drops or no expansion reads, and none for a plain literal")]
def test_prefixed_literal_encoding(t : T?) {
    t |> equal(expanded([("main.c", "int a = sizeof(L\"x\x80\");\n")]), "error: main.c:1:19: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "int a = sizeof(u8\"x\x80\");\n")]), "error: main.c:1:20: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "int a = sizeof(u\"x\x80\");\n")]), "error: main.c:1:19: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "int a = sizeof(U\"x\x80\");\n")]), "error: main.c:1:19: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "#line 10 \"x.c\"\nchar *s = u\"\xff\";\n")]), "error: x.c:10:13: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "#define ID(x) x\nchar *s = ID(u\"\xff\"\n#line 50 \"y.c\"\n);\n")]), "error: main.c:2:16: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "int a = L'\x80';\n")]), "error: main.c:1:9: illegal character encoding in character literal")
    t |> equal(expanded([("main.c", "int a = u'\x80';\n")]), "error: main.c:1:9: illegal character encoding in character literal")
    t |> equal(expanded([("main.c", "int a = U'\x80';\n")]), "error: main.c:1:9: illegal character encoding in character literal")
    t |> equal(expanded([("main.c", "int a = sizeof(L\"x\x80\x81\");\n")]), "error: main.c:1:19: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "int a = sizeof(L\"\xc3\xa9\x80\");\n")]), "error: main.c:1:20: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "int a = sizeof(L\"x\\\n\x80\");\n")]), "error: main.c:2:1: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "int a = sizeof(L\"\x80\"); \x80\n")]), "error: main.c:1:18: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "#define W L\"x\x80\"\nint a = sizeof(W);\n")]), "error: main.c:2:16: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "#define ID(x) x\nint a = sizeof(ID(L\"x\x80\"));\n")]), "error: main.c:2:22: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "#define C(x,y) x##y\nint a = sizeof(C(L, \"\x80\"));\n")]), "error: main.c:2:16: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "#define I(x)\nI(L\"x\x80\")\nint a;\n")]), "int@main.c:3:1 a@main.c:3:5 ;@main.c:3:6 $@main.c:3:7")
    t |> equal(expanded([("main.c", "#define W L\"x\x80\"\nint a;\n")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
}

[test(description = "a literal's error from the body of a macro whose name an argument writes stands where that name is spelled in the argument, clang's file location; a name a body writes goes up to that body's use (clang 22 -fsyntax-only)")]
def test_literal_error_body_named_in_argument(t : T?) {
    let ids = "#define ID(a) a\n"
    t |> equal(expanded([("main.c", "#define S \"x\\N\{BOGUS\}\"\n{ids}const char *r = ID(S);\n")]), "error: main.c:3:20: 'BOGUS' is not a valid Unicode character name")
    t |> equal(expanded([("main.c", "#define N 08\n{ids}int r = ID(N);\n")]), "error: main.c:3:12: invalid digit '8' in octal constant")
    t |> equal(expanded([("main.c", "#define S \"x\\N\{BOGUS\}\"\n{ids}#define G ID(S)\nconst char *r = G;\n")]), "error: main.c:4:17: 'BOGUS' is not a valid Unicode character name")
    t |> equal(expanded([("main.c", "#define E L\"x\x80\"\n{ids}const void *p = 0;\nconst void *r = ID(E);\n")]), "error: main.c:4:20: illegal character encoding in string literal")
    t |> equal(expanded([("main.c", "#define E L\"x\x80\"\n{ids}#define ID2(a) ID(a)\nconst void *r = ID2(  E);\n")]), "error: main.c:4:23: illegal character encoding in string literal")
}

[test(description = "a token range's text is the source bytes only where its tokens cover them with nothing but blanks between: an expansion, a directive, a skipped group, a comment or a dropped argument gives the spellings")]
def test_range_text_contiguous(t : T?) {
    let cases = fixed_array(("#define E\n#define F(x) x\nint E y F(z) w;", "int y z w"), ("int a\n#define Q 1\n b;", "int a b"),
                            ("#if 1\nint a\n#if 0\n junk\n#endif\n b;\n#endif", "int a b"), ("int a /* c */ b;", "int a b"),
                            ("#define DROP(x)\na DROP(b c) d;", "a d"), ("int  a\n\t b;", "int  a\n\t b"),
                            ("#define F(x) x\nF(a  b);", "a b"))
    for (c in cases) {
        var unit : CUnit
        let clean = expanded_unit(unit, [("main.c", c._0)])
        t |> success(clean, unit.err)
        t |> equal(c_range_text(unit, 0, length(unit.toks) - 3), c._1, c._0)
    }
}

[test(description = "the second `:` of a `::` an expansion made stands at the macro name, and the end after an expansion stands after the call's `)`, as clang places them")]
def test_synthetic_places(t : T?) {
    t |> equal(expanded([("main.c", "#define C ::\n  a C b")]), "a@main.c:2:3 :@main.c:2:5 :@main.c:2:5 b@main.c:2:7 $@main.c:2:8")
    t |> equal(expanded([("main.c", "#define G(y) y\n#define F(x) x + G(x)\n  F(\n p\n )")]), "p@main.c:3:3 +@main.c:3:3 p@main.c:3:3 $@main.c:5:3")
}

[test(description = "an empty name's token spells nothing, and an error of the preprocessor with no place is its text alone: an unreadable main file, a malformed predefined macro")]
def test_unplaced_errors(t : T?) {
    var unit : CUnit
    var mem = new PpMemoryProvider()
    t |> success(!c_tokens_expand(unit, mem, "missing.c", array<string>(), array<string>()))
    t |> equal(unit.err, "cannot read missing.c")
    t |> equal(c_spelling(unit, 0), "")
    var mem2 = new PpMemoryProvider()
    mem2->add("main.c", "int a;")
    t |> success(!c_tokens_expand(unit, mem2, "main.c", ["1bad"], array<string>()))
    t |> equal(unit.err, "not a macro definition: 1bad")
}

[test(description = "a unit opened again keeps the interner, so a name keeps its symbol, and drops the `::` splits of the last read")]
def test_reopened_unit(t : T?) {
    var unit : CUnit
    c_tokens_of_text(unit, "zz", "a.c")
    let zz = unit.toks[0].sym
    c_tokens_of_text(unit, "yy zz", "b.c")
    t |> equal(unit.toks[1].sym, zz)
    let split = expanded_unit(unit, [("main.c", "a::b")])
    t |> success(split, unit.err)
    let plain = expanded_unit(unit, [("main.c", "c d e")])
    t |> success(plain, unit.err)
    t |> equal(c_token_index(unit, 2), 2)
    let clean = expanded_unit(unit, [("main.c", "a\n#pragma GCC diagnostic push\n::b")])
    t |> success(clean, unit.err)
    t |> equal(unit.pp.pragmas[0].emitted, 1)
    t |> equal(c_token_index(unit, 1), 1)
}

[test(description = "the refused pragmas match by the pragma's first tokens, a name spliced read as clang reads it; a name clang does not know passes, as clang ignores it (-Wunknown-pragmas); `GCC error` matches a whole name too; `align=` and `ms_struct` are applied, their annotation at the pragma's name, `mac68k` clang's error there, a malformed `ms_struct` ignored as clang ignores it (clang 22.1.8 -fsyntax-only: probes d2/a5, a6, a10, d1/ms5, ms_paren, ms_splice)")]
def test_pragma_names(t : T?) {
    t |> equal(expanded([("main.c", "#pragma message\nint a;")]), "error: main.c:1:9: pragma message requires parenthesized string") // clang refuses: probe f3/m1
    t |> equal(expanded([("main.c", "#pragma GCC diagnostic\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#pragma messagex\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#pragma ms_structx on\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#pragma ms_struct(on)\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    // Dumper A refuses: unsupported declaration PragmaCommentDecl (probes f3b/dumper_a_comment.log)
    t |> equal(expanded([("main.c", "#pragma comment(lib)\nint a;")]), "error: main.c:1:2: the pragma '#pragma comment(lib)' is not parsed")
    t |> equal(expanded([("main.c", "#pragma GCC diagnosticx\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#pragma GCC errorx\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#pragma GCC error\nint a;")]), "error: main.c:1:13: pragma error requires parenthesized string")
    t |> equal(expanded([("main.c", "#pragma ms_st\\\nruct on\nint a;")]), "@main.c:1:9 int@main.c:3:1 a@main.c:3:5 ;@main.c:3:6 $@main.c:3:7")
    t |> equal(expanded([("main.c", "#pragma ms_struct=on\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    // Dumper A refuses: unsupported declaration PragmaCommentDecl (probes f3b/dumper_a_comment.log); a name spliced is the name clang reads
    t |> equal(expanded([("main.c", "#pragma comm\\\nent(lib)\nint a;")]), "error: main.c:1:2: the pragma '#pragma comment(lib)' is not parsed")
    t |> equal(expanded([("main.c", "#pragma align=packed\nint a;")]), "@main.c:1:9 int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#pragma ali\\\ngn=packed\nint a;")]), "@main.c:1:9 int@main.c:3:1 a@main.c:3:5 ;@main.c:3:6 $@main.c:3:7")
    t |> equal(expanded([("main.c", "#pragma align=bogus\nint a;")]), "int@main.c:2:1 a@main.c:2:5 ;@main.c:2:6 $@main.c:2:7")
    t |> equal(expanded([("main.c", "#pragma align=mac68k\nint a;")]), "error: main.c:1:9: mac68k alignment pragma is not supported on this target") // clang refuses: probe d2/a5
    // queue row J2: `#pragma clang attribute`, which Dumper A converts (probes d1b/pa_*.c), stays refused
    t |> equal(expanded([("main.c", "#pragma clang attribute push (__attribute__((cold)), apply_to = function)\nvoid f(void);")]),
               "error: main.c:1:2: the pragma '#pragma clang attribute push (__attribute__((cold)), apply_to = function)' is not parsed")
    // a loop hint's count clang's parser reads as an expression, which clang 22.1.8 accepts (probes d1/lh/expr2.c, d1c/e01): its tokens after the annotation, then their end where clang's parser meets it
    t |> equal(expanded([("main.c", "void f(void) \{\n#pragma unroll (2 * 2)\nfor (;;) break; \}")]),
               "void@main.c:1:1 f@main.c:1:6 (@main.c:1:7 void@main.c:1:8 )@main.c:1:12 \{@main.c:1:14 @main.c:2:1 2@main.c:2:17 *@main.c:2:19 2@main.c:2:21 @main.c:2:23 for@main.c:3:1 (@main.c:3:5 ;@main.c:3:6 ;@main.c:3:7 )@main.c:3:8 break@main.c:3:10 ;@main.c:3:15 \}@main.c:3:17 $@main.c:3:18")
}

[test(description = "the first error in reading order: an unterminated conditional or call where the read stood at its file's end, the earlier column of one line, a bad byte on a directive's line no error, a file the read left for an include placed by its own state, and across files the one the read reaches first through its includes")]
def test_error_order_more(t : T?) {
    t |> equal(expanded([("main.c", "#if 1\nx /* open\n")]), "error: main.c:2:3: unterminated /* comment")
    t |> equal(expanded([("main.c", "#define F(x) x\nF(a\n#error boom\n")]), "error: main.c:3:2: boom")
    // Dumper A refuses: unsupported declaration PragmaCommentDecl (probes f3b/dumper_a_comment.log)
    t |> equal(expanded([("main.c", "_Pragma(\"comment(lib)\") \xff")]), "error: main.c:1:1: the pragma '#pragma comment(lib)' is not parsed")
    // Dumper A refuses: unsupported declaration PragmaCommentDecl (probes f3b/dumper_a_comment.log)
    t |> equal(expanded([("main.c", "int a; _Pragma(\"comment(lib)\") /* open")]), "error: main.c:1:8: the pragma '#pragma comment(lib)' is not parsed")
    t |> equal(expanded([("main.c", "_Pragma(\"pack(1)\") \xff")]), "error: main.c:1:20: source file is not valid UTF-8")
    t |> equal(expanded([("main.c", "#line 30 \"m.c\"\n#define A \xff\n#include \"h.h\"\n"), ("h.h", "int x;")]), "int@./h.h:1:1 x@./h.h:1:5 ;@./h.h:1:6 $@./h.h:1:7")
    t |> equal(expanded([("main.c", "#line 30 \"m.c\"\n#pragma pack(1)\n#include \"h.h\"\n"), ("h.h", "int x;")]), "@m.c:30:9 int@./h.h:1:1 x@./h.h:1:5 ;@./h.h:1:6 $@./h.h:1:7")
    t |> equal(expanded([("main.c", "#include \"h.h\"\nint y; \xff\n"), ("h.h", "#if 1\nx\n")]), "error: ./h.h:1:2: unterminated conditional directive")
    t |> equal(expanded([("main.c", "#include \"h.h\"\n#error m\n"), ("h.h", "x /* open")]), "error: ./h.h:1:3: unterminated /* comment")
}

[test(description = "a lexer error on the line after an #include is met after the header's errors, as clang meets it")]
def test_error_after_include(t : T?) {
    let after = expanded([("main.c", "#include \"h.h\"\n\xff\n"), ("h.h", "#if 1\nx /* open\n")])
    t |> equal(after, "error: ./h.h:2:3: unterminated /* comment")
}

[test(description = "tokens of two files are never in place, whatever bytes lie at the second's offset in the first's buffer; the end of an empty unit stands in its own file")]
def test_range_two_files(t : T?) {
    var unit : CUnit
    let clean = expanded_unit(unit, [("main.c", "#include \"h.h\"\nb"), ("h.h", "int a\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n\n")])
    t |> success(clean, unit.err)
    t |> equal(c_range_text(unit, 0, 2), "int a b")
    t |> equal(placed("# 4 \"y.h\"\n"), "$@t.c:1:1")
}

[test(description = "C source read with a feature table answers the #if queries by it; a table that cannot be read is the unit's error, the tokens read and ended")]
def test_feature_table(t : T?) {
    var unit : CUnit
    var mem = new PpMemoryProvider()
    mem->add("main.c", "#if __has_builtin(__builtin_expect)\nyes\n#else\nno\n#endif\n")
    let clean = c_tokens_expand(unit, mem, "main.c", array<string>(), array<string>(), -1l, features_path("linux"))
    t |> success(clean, unit.err)
    t |> equal(c_spelling(unit, 0), "yes")
    var bare = new PpMemoryProvider()
    bare->add("main.c", "#if __has_builtin(__builtin_expect)\nyes\n#else\nno\n#endif\n")
    t |> success(!c_tokens_expand(unit, bare, "main.c", array<string>(), array<string>(), -1l, "/no/such.defs"))
    t |> equal(unit.err, "/no/such.defs: no such feature-query table")
    t |> equal(c_spelling(unit, 0), "no")
    t |> equal(unit.toks[length(unit.toks) - 1].kind, int(CTok.EOF))
}

[test(description = "the places in the file as read of tokens the reader makes: the second `:` of a split `::` keeps the first's, the end takes the last token's, after an expansion the call's `)`")]
def test_read_places(t : T?) {
    var unit : CUnit
    let split = expanded_unit(unit, [("main.c", "int a;\n  a::b")])
    t |> success(split, unit.err)
    t |> equal("{unit.toks[4].read_file}:{unit.toks[4].read_line} {unit.toks[5].read_file}:{unit.toks[5].read_line}", "0:2 0:2")
    let last = unit.toks[length(unit.toks) - 1]
    t |> equal("{last.read_file}:{last.read_line}", "0:2")
    let expanded = expanded_unit(unit, [("main.c", "#define E(x) x\nE(\n1)")])
    t |> success(expanded, unit.err)
    let end = unit.toks[length(unit.toks) - 1]
    t |> equal("{end.read_file}:{end.read_line}", "0:3")
}

[test(description = "a _Pragma whose pragma the C-IR refuses is refused at the operator, as a #pragma line is")]
def test_pragma_operator_refused(t : T?) {
    // Dumper A refuses: unsupported declaration PragmaCommentDecl (probes f3b/dumper_a_comment.log)
    t |> equal(expanded([("main.c", "void f(void);\n_Pragma(\"comment(lib)\")\nvoid f(void) \{\}\n")]), "error: main.c:2:1: the pragma '#pragma comment(lib)' is not parsed")
}
