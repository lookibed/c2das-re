options gen2
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../pp_lexer.das
require ../pp_ucn_names.das

//! `frontend/pp_lexer.das`: C11 preprocessing tokens over a byte view, placed in the original file
//! through line splices, identifiers interned, nothing allocated per token.

// the class letter of a token kind: I identifier, N pp-number, C character constant, S string
// literal, H header name, O other, P punctuator
def private class_of(kind : int) : string {
    if (kind == int(PpTok.IDENTIFIER)) {
        return "I"
    } elif (kind == int(PpTok.PP_NUMBER)) {
        return "N"
    } elif (kind == int(PpTok.CHAR_CONSTANT)) {
        return "C"
    } elif (kind == int(PpTok.STRING_LITERAL)) {
        return "S"
    } elif (kind == int(PpTok.HEADER_NAME)) {
        return "H"
    } elif (kind == int(PpTok.OTHER)) {
        return "O"
    }
    return "P"
}

// the tokens of `bytes`, each `<class>:<spelling>` and a blank between them; with `flags`, a token
// at the start of a line gets `^` in front and one after skipped text `_`
def private lexed_bytes(var bytes : array<uint8>; flags : bool = false) : string {
    var lx : PpLexer
    pp_open(lx, bytes, 1)
    var parts : array<string>
    while (pp_next(lx)) {
        let mark = flags ? "{lx.tok.at_bol ? "^" : ""}{lx.tok.has_space ? "_" : ""}" : ""
        parts |> push("{mark}{class_of(lx.tok.kind)}:{pp_spelling(lx)}")
    }
    return join(parts, " ")
}

// `lexed_bytes` over the bytes of `text`
def private lexed(text : string; flags : bool = false) : string {
    var bytes <- [for (c in text); uint8(c)]
    return lexed_bytes(bytes, flags)
}

// every token of `text` placed in the file, `<spelling>@<offset>+<len>:<line>:<col>`
def private placed_tokens(text : string) : string {
    var lx : PpLexer
    pp_open_text(lx, text, 1)
    var parts : array<string>
    while (pp_next(lx)) {
        parts |> push("{pp_spelling(lx)}@{lx.tok.offset}+{lx.tok.len}:{lx.tok.line}:{lx.tok.col}")
    }
    return join(parts, " ")
}

[test(description = "every token class of C11 6.4 lexes as clang lexes it: identifiers, pp-numbers, character constants, string literals, punctuators and other characters")]
def test_token_classes(t : T?) {
    t |> run("identifiers take letters, digits, `_` and `$`") @(t : T?) {
        t |> equal(lexed("a _b c9 $x a$b"), "I:a I:_b I:c9 I:$x I:a$b")
        t |> equal(lexed("x\\U0001F600y"), "I:x\\U0001F600y")
    }
    t |> run("a pp-number continues with digits, letters, dots and an exponent sign (6.4.8)") @(t : T?) {
        t |> equal(lexed("1..2 1e-5 0x1.p-3 .5e 12abc 1e+ 1p- 1.e+5 0x1P+4f"), "N:1..2 N:1e-5 N:0x1.p-3 N:.5e N:12abc N:1e+ N:1p- N:1.e+5 N:0x1P+4f")
        t |> equal(lexed("1-2 1+e 1x-2"), "N:1 P:- N:2 N:1 P:+ I:e N:1x P:- N:2")
        t |> equal(lexed("1_000 0x_1"), "N:1_000 N:0x_1")
    }
    t |> run("a pp-number continues with UTF-8 letters and UCNs, not with `$`, as clang lexes it") @(t : T?) {
        t |> equal(lexed("1\u00e9 1\\u00e9 1$"), "N:1\u00e9 N:1\\u00e9 N:1 I:$")
        t |> equal(lexed("1\\U0001F600"), "N:1\\U0001F600")
    }
    t |> run("character constants and string literals take the C11 prefixes; u8 has no character constant") @(t : T?) {
        t |> equal(lexed("'a' L'b' u'c' U'd' u8'e'"), "C:'a' C:L'b' C:u'c' C:U'd' I:u8 C:'e'")
        t |> equal(lexed("\"s\" u8\"s\" u\"s\" U\"s\" L\"s\""), "S:\"s\" S:u8\"s\" S:u\"s\" S:U\"s\" S:L\"s\"")
    }
    t |> run("any escape is one character of a literal, so a quote after a backslash does not end it") @(t : T?) {
        t |> equal(lexed("\"a\\\"b\" '\\'' \"\\e\" '\\%'"), "S:\"a\\\"b\" C:'\\'' S:\"\\e\" C:'\\%'")
    }
    t |> run("an unterminated literal is one OTHER token to the end of its line, as clang lexes it") @(t : T?) {
        t |> equal(lexed("\"abc\nx 'y\nz"), "O:\"abc I:x O:'y I:z")
        t |> equal(lexed("L\"ab\nu8\"cd\nU'e\nx \"a\\\"b\ny"), "O:L\"ab O:u8\"cd O:U'e I:x O:\"a\\\"b I:y")
        t |> equal(lexed("'a\\'b\ny"), "O:'a\\'b I:y")
    }
    t |> run("an empty character constant is one OTHER token, as clang lexes it") @(t : T?) {
        t |> equal(lexed("'' x L''"), "O:'' I:x O:L''")
    }
    t |> run("an unterminated literal ending in a backslash at the end of the file is one OTHER token, as clang lexes it") @(t : T?) {
        t |> equal(lexed("x \"ab\\"), "I:x O:\"ab\\")
        t |> equal(lexed("x 'a\\"), "I:x O:'a\\")
    }
    t |> run("every punctuator of 6.4.6, the longest first, `#` and `##` among them") @(t : T?) {
        let puncts = "[ ] ( ) \{ \} . -> ++ -- & * + - ~ ! / % << >> < > <= >= == != ^ | && || ? : ; ... = *= /= %= += -= <<= >>= &= ^= |= , # ## ::"
        let expected <- [for (p in split(puncts, " ")); "P:{p}"]
        t |> equal(lexed(puncts), join(expected, " "))
        t |> equal(lexed("a...b ..c x->y a+++b"), "I:a P:... I:b P:. P:. I:c I:x P:-> I:y I:a P:++ P:+ I:b")
    }
    t |> run("`::` is one punctuator, as clang lexes it under gnu17; a third colon is a `:` of its own") @(t : T?) {
        t |> equal(lexed("a::b ::: ::> <::"), "I:a P::: I:b P::: P:: P::: P:> P:<: P::")
        var lx : PpLexer
        pp_open_text(lx, "::", 1)
        t |> success(pp_next(lx))
        t |> equal(lx.tok.kind, int(PpTok.COLONCOLON))
    }
    t |> run("a digraph has the kind of the punctuator it spells and keeps its spelling") @(t : T?) {
        t |> equal(lexed("<: :> <% %> %: %:%: %:%"), "P:<: P::> P:<% P:%> P:%: P:%:%: P:%: P:%")
        var lx : PpLexer
        pp_open_text(lx, "<: :> <% %> %: %:%:", 1)
        var kinds : array<int>
        while (pp_next(lx)) {
            kinds |> push(lx.tok.kind)
        }
        t |> equal(kinds, [int(PpTok.LBRACKET), int(PpTok.RBRACKET), int(PpTok.LBRACE), int(PpTok.RBRACE), int(PpTok.HASH), int(PpTok.HASHHASH)])
    }
    t |> run("any other character is one OTHER token (6.4p3): `@`, a backquote, a stray backslash, a code point no identifier takes") @(t : T?) {
        t |> equal(lexed("@ ` \\ a\\b \u00a0"), "O:@ O:` O:\\ I:a O:\\ I:b O:\u00a0")
    }
}

[test(description = "a raw string literal is one token with its prefixes, as the pinned clang lexes it under gnu17; a malformed delimiter or a missing `)delim\"` makes it one OTHER token")]
def test_raw_strings(t : T?) {
    t |> run("a quote inside the parentheses does not end it") @(t : T?) {
        t |> equal(lexed("x R\"(a\"b)\" y"), "I:x S:R\"(a\"b)\" I:y")
    }
    t |> run("every prefix, a delimiter of up to 16 characters, and a newline inside") @(t : T?) {
        t |> equal(lexed("LR\"ab(x)ab\" u8R\"q()q\" uR\"()\" UR\"$(a\nb)$\" R\"0123456789abcdef(z)0123456789abcdef\""),
                   "S:LR\"ab(x)ab\" S:u8R\"q()q\" S:uR\"()\" S:UR\"$(a\nb)$\" S:R\"0123456789abcdef(z)0123456789abcdef\"")
        t |> equal(placed_tokens("R\"(a\nb)\" c"), "R\"(a\nb)\"@0+8:1:1 c@9+1:2:5")
    }
    t |> run("only `)delim\"` ends it: a `)` with another delimiter or no quote is part of it") @(t : T?) {
        t |> equal(lexed("R\"a()b\")\")a\" x"), "S:R\"a()b\")\")a\" I:x")
    }
    t |> run("without the `R\"` right after the prefix it is an identifier and a string") @(t : T?) {
        t |> equal(lexed("Rx\"a\" r\"(a)\" u8 R \"(a)\""), "I:Rx S:\"a\" I:r S:\"(a)\" I:u8 I:R S:\"(a)\"")
    }
    t |> run("a delimiter past 16 characters or holding a character no delimiter takes is OTHER to the next quote") @(t : T?) {
        t |> equal(lexed("R\"0123456789abcdefg(z)0123456789abcdefg\" k"), "O:R\"0123456789abcdefg(z)0123456789abcdefg\" I:k")
        t |> equal(lexed("R\"x\" k R\"a b(c)a b\""), "O:R\"x\" I:k O:R\"a b(c)a b\"")
        t |> equal(lexed("R\"x y"), "O:R\"x y")
        t |> equal(lexed("R\"\\(a)\\\" x"), "O:R\"\\(a)\\\" I:x")
    }
    t |> run("a raw string no `)delim\"` closes is OTHER to the end of the file") @(t : T?) {
        t |> equal(lexed("a R\"(abc\nd"), "I:a O:R\"(abc\nd")
        t |> equal(lexed("R\"ab(c)a\""), "O:R\"ab(c)a\"")
    }
}

[test(description = "a raw string is read in the file's own bytes past its delimiter: a line splice in its body - before a newline, after blanks, before `\\r\\n`, right before its `)`, inside its `)delim\"` - and a lone `\\r` stay in its spelling, a splice inside `)delim\"` does not close it, and the lines after it count them (clang 22 -dump-tokens)")]
def test_raw_string_splices(t : T?) {
    let text = ("a R\"(x\\\ny)\" b\nR\"q(1)q\\\n\")q\" c\nu8R\"(\\  \nz)\" LR\"(w\\\r\nv)\" d\nR\"(\\\n)\" R\"(m\rn)\" e\n")
    t |> equal(placed_tokens(text),
               ("a@0+1:1:1 R\"(x\\\ny)\"@2+9:1:3 b@12+1:2:5 R\"q(1)q\\\n\")q\"@14+13:3:1 c@28+1:4:6 " +
                "u8R\"(\\  \nz)\"@30+12:5:1 LR\"(w\\\r\nv)\"@43+11:6:5 d@55+1:7:5 R\"(\\\n)\"@57+7:8:1 R\"(m\rn)\"@65+8:9:4 e@74+1:10:5"))
    t |> equal(placed_tokens("x\\\ny R\"(a\\\nb)\" z\\\nw"), "xy@0+4:1:1 R\"(a\\\nb)\"@5+9:2:3 zw@15+4:3:5")
    t |> equal(lexed_with_diags("x R\"(a)\\\n\" y\n"), "I:x O:R\"(a)\\\n\" y\n | 1:3 raw string missing terminating delimiter )\"")
}

[test(description = "a UCN is part of an identifier and of a literal; an incomplete one is a backslash token and an identifier")]
def test_ucn(t : T?) {
    t |> equal(lexed("\\u00e9x x\\u00e9 \\U0001F600 \\u12 \"\\u00e9\" '\\U0001F600'"), "I:\\u00e9x I:x\\u00e9 I:\\U0001F600 O:\\ I:u12 S:\"\\u00e9\" C:'\\U0001F600'")
    t |> equal(lexed("\u00e9t\u00e9 \u0301x x\u0301"), "I:\u00e9t\u00e9 O:\u0301 I:x I:x\u0301")
}

// the name of each identifier of `text`, and `=` before one whose symbol is the previous one's
def private names(text : string) : string {
    var lx : PpLexer
    pp_open_text(lx, text, 0)
    var parts : array<string>
    var last = -1
    while (pp_next(lx)) {
        if (lx.tok.kind == int(PpTok.IDENTIFIER)) {
            parts |> push(lx.tok.sym == last ? "={pp_symbol_text(lx, lx.tok.sym)}" : pp_symbol_text(lx, lx.tok.sym))
            last = lx.tok.sym
        }
    }
    return join(parts, " ")
}

[test(description = "a UCN in an identifier is the code point it names (C11 6.4.3): `caf\\u00e9`, `caf\\U000000E9`, `caf\\u\{e9\}` and `café` are one name in UTF-8, as clang reads them; a name with a UCN 6.4.3p2 forbids keeps its bytes, one past U+10FFFF is the name without it, as clang's -E prints `a\\U00110000b` as `ab`, and a literal keeps its UCN; a UCN first that Annex D.1 does not admit is an OTHER token, as clang lexes it")]
def test_ucn_names(t : T?) {
    t |> equal(names("caf\\u00e9 caf\\U000000E9 caf\\u\{e9\} caf\u00e9 x\\u0531\\u00aay \\U0001F600"),
               "caf\u00e9 =caf\u00e9 =caf\u00e9 =caf\u00e9 x\u0531\u00aay \U0001F600")
    t |> equal(names("\\u0069nt int a\\ud800 \\U00110000"), "nt int a")
    t |> equal(names("a\\u\{110000\}b a\\U00110000b ab a\\UFFFFFFFF"), "ab =ab =ab a")
    t |> equal(lexed("\\u00AB a\\u00ABb \\u0300x x\\u0300 \\U0001F600"), "O:\\u00AB I:a\\u00ABb O:\\u0300 I:x I:x\\u0300 I:\\U0001F600")
    t |> equal(lexed("a\\u\{e9\}b \\u\{ \\u00e9\\u\{4e00\} \"\\u00e9\""), "I:a\\u\{e9\}b O:\\ I:u P:\{ I:\\u00e9\\u\{4e00\} S:\"\\u00e9\"")
}

[test(description = "a raw string clang refuses is its error: a delimiter a newline, the file's end or a character no delimiter takes ends, or one past 16 characters, at that character; a raw string no `)delim\"` closes, at its start (clang 22 -dump-tokens: unknown, with each error)")]
def test_raw_string_errors(t : T?) {
    let use = " in raw string delimiter; use PREFIX( )PREFIX to delimit raw string"
    t |> equal(lexed_with_diags(("a = R\"a\";\nb = R\"a b(x)a b\";\nc = R\"aaaaaaaaaaaaaaaaa(x)aaaaaaaaaaaaaaaaa\";\nd = u8R\"a\\(x)a\\\";\n" +
                                 "e = LR\"\tq(x)\tq\";\nf = R\"\x7f(x)\x7f\" uR\"\xc3\xa9(x)\xc3\xa9\" UR\"\x01(x)\x01\";\n" +
                                 "g = R\"0123456789abcdef(x)0123456789abcdef\" R\"@$`(x)@$`\";\nh = R\"q(x)q\n")),
               ("I:a P:= O:R\"a\" P:; I:b P:= O:R\"a b(x)a b\" P:; I:c P:= O:R\"aaaaaaaaaaaaaaaaa(x)aaaaaaaaaaaaaaaaa\" P:; " +
                "I:d P:= O:u8R\"a\\(x)a\\\" P:; I:e P:= O:LR\"\tq(x)\tq\" P:; " +
                "I:f P:= O:R\"\x7f(x)\x7f\" O:uR\"\xc3\xa9(x)\xc3\xa9\" O:UR\"\x01(x)\x01\" P:; " +
                "I:g P:= S:R\"0123456789abcdef(x)0123456789abcdef\" S:R\"@$`(x)@$`\" P:; I:h P:= O:R\"q(x)q\n " +
                "| 1:10 invalid newline character{use} | 2:8 invalid character ' '{use} | 3:23 raw string delimiter longer than 16 characters; use PREFIX( )PREFIX to delimit raw string " +
                "| 4:10 invalid character '\\'{use} | 5:8 invalid character '\t'{use} | 6:7 invalid character '<U+007F>'{use} " +
                "| 6:17 invalid character '<C3>'{use} | 6:29 invalid character '<U+0001>'{use} | 8:5 raw string missing terminating delimiter )q\""))
    t |> equal(lexed_with_diags("i = R\"abc"), "I:i P:= O:R\"abc | 1:10 invalid character '<U+0000>'{use}")
    t |> equal(lexed_with_diags("x\\\ny R\"a b\";\n"), "I:xy O:R\"a b\" P:; | 2:6 invalid character ' '{use}")
}

[test(description = "a raw string's delimiter is read past its prefix (u8R, LR) and as clang reads its bytes: a vertical tab, a form feed and a carriage return - of a CRLF or a lone one - printed raw, a line splice in it the character '\\' or, as its 17th, a delimiter too long, the token then ending at the next quote, a quote no other closes on its line then clang's warning; the refused token spells the file's bytes, its line splices and a lone carriage return as written, and keeps its own place (clang 22 -dump-tokens)")]
def test_raw_string_delimiter_bytes(t : T?) {
    let use = " in raw string delimiter; use PREFIX( )PREFIX to delimit raw string"
    t |> equal(lexed_with_diags("a = u8R\"aaaaaaaaaaaaaaaaa(x)\";\nb = LR\"q(x)\n"),
               ("I:a P:= O:u8R\"aaaaaaaaaaaaaaaaa(x)\" P:; I:b P:= O:LR\"q(x)\n " +
                "| 1:25 raw string delimiter longer than 16 characters; use PREFIX( )PREFIX to delimit raw string | 2:5 raw string missing terminating delimiter )q\""))
    t |> equal(lexed_with_diags("v = R\"\v(x)\v\";\nf = R\"\f(x)\f\";\n"),
               "I:v P:= O:R\"\v(x)\v\" P:; I:f P:= O:R\"\f(x)\f\" P:; | 1:7 invalid character '\v'{use} | 2:7 invalid character '\f'{use}")
    t |> equal(lexed_with_diags("x = R\"a\r\n"), "I:x P:= O:R\"a\r\n | 1:8 invalid character '\r'{use}")
    // clang 22 -dump-tokens: the unknown token spells the file's bytes, a lone \r and a line splice as written
    t |> equal(lexed_with_diags("y = R\"a\rb\"\n"), "I:y P:= O:R\"a\rb\" | 1:8 invalid character '\r'{use}")
    t |> equal(lexed_with_diags(("a R\"a\\\nb(x)a\\\nb\" z\nc R\"\\\nq(x)q\" w\nd R\"a\\\n b(x)\" v\ne R\"0123456789abcde\\\nf(x)0123456789abcdef\" u\n" +
                                 "f R\"0123456789abcdef\\\n(x)0123456789abcdef\" s\ng R\"a\\\nb(\")ab\" t\n")),
               ("I:a O:R\"a\\\nb(x)a\\\nb\" I:z I:c O:R\"\\\nq(x)q\" I:w I:d O:R\"a\\\n b(x)\" I:v I:e O:R\"0123456789abcde\\\nf(x)0123456789abcdef\" I:u " +
                "I:f O:R\"0123456789abcdef\\\n(x)0123456789abcdef\" I:s I:g O:R\"a\\\nb(\" P:) I:ab O:\" t " +
                "| 1:6 invalid character '\\'{use} | 4:5 invalid character '\\'{use} | 6:6 invalid character '\\'{use} | 8:20 invalid character '\\'{use} " +
                "| 10:21 raw string delimiter longer than 16 characters; use PREFIX( )PREFIX to delimit raw string | 12:6 invalid character '\\'{use} | " +
                "13:7 missing terminating '\"' character"))
    t |> equal(placed_tokens("a = R\"a b\";\n"), "a@0+1:1:1 =@2+1:1:3 R\"a b\"@4+6:1:5 ;@10+1:1:11")
    t |> equal(placed_tokens("a R\"a\\\nb(x)a\\\nb\" z\ny R\"a\rb\" w\n"),
               "a@0+1:1:1 R\"a\\\nb(x)a\\\nb\"@2+14:1:3 z@17+1:3:4 y@19+1:4:1 R\"a\rb\"@21+6:4:3 w@28+1:5:4")
}

[test(description = "a raw UTF-8 character past an identifier's first one continues it unless it is Unicode whitespace, whether Annex D admits it or not, as clang's lexer carries on for recovery: a\u00abb, a\u2030b, a C1 control, a private-use character, U+FFFE and U+10FFFF are each one name; U+00A0, U+0085, U+2028 and U+3000 end it (clang 22 -E)")]
def test_raw_utf8_name_continuation(t : T?) {
    t |> equal(names("a\u00abb a\u2030b a\u0080b a\u009fb a\ue000b a\ufffeb a\U0010FFFFb a\ud7ffb"),
               "a\u00abb a\u2030b a\u0080b a\u009fb a\ue000b a\ufffeb a\U0010FFFFb a\ud7ffb")
    t |> equal(names("a\u00a0b a\u0085b a\u2028b a\u3000b a\u1680b"), "a b a b a b a b a b")
    t |> equal(lexed("x\u00ab y\u00ab1"), "I:x\u00ab I:y\u00ab1")
}

[test(description = "U+180E (Mongolian vowel separator) is in clang's Unicode whitespace list and ends a name as U+1680 does: a<U+180E>b is a, an OTHER token, b; U+200B and U+FEFF are not whitespace and continue the name (clang 22 -dump-tokens: identifier a, unknown, identifier b; a<U+200B>b and a<U+FEFF>b one identifier each)")]
def test_u180e_ends_a_name(t : T?) {
    t |> equal(names("a\u180eb a\u1680b"), "a b a b")
    t |> equal(lexed("a\u180eb"), "I:a O:\u180e I:b")
    t |> equal(names("a\u200bb a\ufeffb"), "a\u200bb a\ufeffb")
}

[test(description = "an ill-formed UTF-8 sequence right after a name's character ends the name and is one OTHER token per byte, as clang's lexer splits it: a<FF>b is a, <FF>, b; a surrogate's three bytes are three (clang 22 -dump-tokens: identifier, unknown per byte, identifier)")]
def test_ill_formed_utf8_after_a_name_ends_it(t : T?) {
    t |> equal(lexed("a\xffb a\xed\xa0\x80b"), "I:a O:\xff I:b I:a O:\xed O:\xa0 O:\x80 I:b")
}

[test(description = "a raw UTF-8 character continues a pp-number unless it is Unicode whitespace, whether Annex D admits it or not, as it continues a name: 1\u00ab, 1.5\u00ab, 0x1\u00ab, 1e\u00ab, .5\u00ab, 1\u2030b, a C1 control, U+FFFF are one pp-number each; every character of clang's Unicode whitespace list ends it, an OTHER token; an ill-formed byte, a surrogate, an overlong form or a cut sequence ends it as one OTHER token per byte (clang 22 -dump-tokens: one numeric_constant; numeric_constant 1, unknown per character or byte, identifier b)")]
def test_raw_utf8_pp_number_continuation(t : T?) {
    t |> equal(lexed("1\u00ab 1.5\u00ab 0x1\u00ab 1e\u00ab .5\u00ab 1\u2030b 1\u0080b 1\uffffb"),
               "N:1\u00ab N:1.5\u00ab N:0x1\u00ab N:1e\u00ab N:.5\u00ab N:1\u2030b N:1\u0080b N:1\uffffb")
    t |> equal(lexed("1\u0085b 1\u00a0b 1\u1680b 1\u180eb 1\u2000b 1\u200ab 1\u2028b 1\u2029b 1\u202fb 1\u205fb 1\u3000b"),
               "N:1 O:\u0085 I:b N:1 O:\u00a0 I:b N:1 O:\u1680 I:b N:1 O:\u180e I:b N:1 O:\u2000 I:b N:1 O:\u200a I:b N:1 O:\u2028 I:b N:1 O:\u2029 I:b N:1 O:\u202f I:b N:1 O:\u205f I:b N:1 O:\u3000 I:b")
    t |> equal(lexed("1\xffb 1\xed\xa0\x80b 1\xc0\x80b 1\xe2\x80b"),
               "N:1 O:\xff I:b N:1 O:\xed O:\xa0 O:\x80 I:b N:1 O:\xc0 O:\x80 I:b N:1 O:\xe2 O:\x80 I:b")
}

// every token of `text`, as `lexed` gives them, then each lexer diagnostic, `<line>:<col> <what>`
def private lexed_with_diags(text : string) : string {
    var lx : PpLexer
    pp_open_text(lx, text, 1)
    var parts : array<string>
    while (pp_next(lx)) {
        parts |> push("{class_of(lx.tok.kind)}:{pp_spelling(lx)}")
    }
    let diags <- [for (d in lx.diags); "| {d.line}:{d.col} {d.what}"]
    parts |> push_from(diags)
    return join(parts, " ")
}

[test(description = "a UCN clang refuses - one naming a control or another basic character (`$`, `@` and a backquote among them), a surrogate - ends the name before it and is an OTHER token of its own with clang's error, in every spelling; delimited digits past 32 bits leave the backslash alone an OTHER token with clang's error at the `u`, the lexer reading on there; Unicode whitespace ends the name with none; a code point past U+10FFFF continues it, as clang's -E lexes them (clang 22 -dump-tokens: unknown '\\', identifier u, l_brace; identifier 'a\\u\{110000\}b'); one past U+10FFFF or one Annex D does not admit past the start is clang's compile error at its backslash, marked as one -E does not raise")]
def test_ucn_refused(t : T?) {
    t |> equal(lexed_with_diags("a\\u0024b a\\u\{24\}b a\\u0040b a\\u0060b \\u0024x"),
               ("I:a O:\\u0024 I:b I:a O:\\u\{24\} I:b I:a O:\\u0040 I:b I:a O:\\u0060 I:b O:\\u0024 I:x " +
                "| 1:2 character '$' cannot be specified by a universal character name | 1:11 character '$' cannot be specified by a universal character name " +
                "| 1:20 character '@' cannot be specified by a universal character name | 1:29 character '`' cannot be specified by a universal character name " +
                "| 1:37 character '$' cannot be specified by a universal character name"))
    t |> equal(lexed_with_diags("a\\u\{D800\}b a\\uD800b \\u\{69\}nt a\\u0001b a\\u009Fb"),
               ("I:a O:\\u\{D800\} I:b I:a O:\\uD800 I:b O:\\u\{69\} I:nt I:a O:\\u0001 I:b I:a O:\\u009F I:b " +
                "| 1:2 invalid universal character | 1:13 invalid universal character | 1:21 character 'i' cannot be specified by a universal character name " +
                "| 1:31 universal character name refers to a control character | 1:40 universal character name refers to a control character"))
    t |> equal(lexed_with_diags("caf\\u\{1000000e9\} caf\\u\{100000000\}x a\\u\{FFFFFFFF\}b caf\\u\{0000000000e9\}"),
               ("I:caf O:\\ I:u P:\{ N:1000000e9 P:\} I:caf O:\\ I:u P:\{ N:100000000 P:\} I:x I:a\\u\{FFFFFFFF\}b I:caf\\u\{0000000000e9\} " +
                "| 1:5 hex escape sequence out of range | 1:22 hex escape sequence out of range | 1:37 character <U+FFFFFFFF> not allowed in an identifier"))
    t |> equal(lexed_with_diags("x\\u00A0y x\\u2028y x\\u3000y x\\u\{A0\}y x\\u00A9y a\\u\{110000\}b a\\U00110000b"),
               "I:x O:\\u00A0 I:y I:x O:\\u2028 I:y I:x O:\\u3000 I:y I:x O:\\u\{A0\} I:y I:x\\u00A9y I:a\\u\{110000\}b I:a\\U00110000b" +
               " | 1:38 character <U+00A9> not allowed in an identifier | 1:47 character <U+110000> not allowed in an identifier | 1:60 character <U+110000> not allowed in an identifier")
}

[test(description = "a UCN naming U+180E, clang's Unicode whitespace, ends the name before it as \\u1680 does, an OTHER token with no diagnostic, in every spelling (clang 22 -dump-tokens with a defined: numeric_constant 1, unknown, identifier b)")]
def test_ucn_u180e_ends_a_name(t : T?) {
    t |> equal(lexed_with_diags("a\\u180Eb a\\u\{180e\}b a\\U0000180Eb a\\u1680b"),
               "I:a O:\\u180E I:b I:a O:\\u\{180e\} I:b I:a O:\\U0000180E I:b I:a O:\\u1680 I:b")
}

[test(description = "a named UCN is the UCN of the code point it names, as clang 22 reads it at Unicode 15.1: an explicit name, a correction or an alternate alias, a Hangul syllable, a CJK, Tangut, Khitan, Nushu or compatibility ideograph by its code point (leading zeros too), first in a name or past it - one name with its numeric spelling and its UTF-8")]
def test_ucn_named(t : T?) {
    t |> equal(names("caf\\N\{LATIN SMALL LETTER E WITH ACUTE\} caf\\u00e9 g\\N\{LATIN CAPITAL LETTER GHA\} g\\u01A2 b\\N\{BYTE ORDER MARK\}x b\\uFEFFx h\\N\{HANGUL SYLLABLE GAGG\} h\\uAC02 h\\N\{HANGUL SYLLABLE A\} h\\uC544 h\\N\{HANGUL SYLLABLE HIH\} h\\uD7A3 c\\N\{CJK UNIFIED IDEOGRAPH-4E00\} c\\u4E00 d\\N\{CJK UNIFIED IDEOGRAPH-00004E00\} d\\u4E00 e\\N\{CJK UNIFIED IDEOGRAPH-2EE5D\} e\\U0002EE5D t\\N\{TANGUT IDEOGRAPH-18D08\} t\\U00018D08 t\\N\{TANGUT COMPONENT-001\} t\\U00018800 k\\N\{KHITAN SMALL SCRIPT CHARACTER-018B00\} k\\U00018B00 n\\N\{NUSHU CHARACTER-1B2FB\} n\\U0001B2FB p\\N\{CJK COMPATIBILITY IDEOGRAPH-2FA1D\} p\\U0002FA1D \\N\{GREEK SMALL LETTER ALPHA\}first \\u03B1first s\\N\{IDEOGRAPHIC DESCRIPTION CHARACTER SURROUND FROM RIGHT\} s\\u2FFC x\\N\{COMBINING ACUTE ACCENT\} x\\u0301"),
               "caf\u00E9 =caf\u00E9 g\u01A2 =g\u01A2 b\uFEFFx =b\uFEFFx h\uAC02 =h\uAC02 h\uC544 =h\uC544 h\uD7A3 =h\uD7A3 c\u4E00 =c\u4E00 d\u4E00 =d\u4E00 e\U0002EE5D =e\U0002EE5D t\U00018D08 =t\U00018D08 t\U00018800 =t\U00018800 k\U00018B00 =k\U00018B00 n\U0001B2FB =n\U0001B2FB p\U0002FA1D =p\U0002FA1D \u03B1first =\u03B1first s\u2FFC =s\u2FFC x\u0301 =x\u0301")
}

[test(description = "a named UCN whose name clang does not know - an abbreviation or figment alias, a Unicode 1 name, a name not in 15.1, lower case or a blank out of place, a derived name out of its range or malformed - ends the name before it and is an OTHER token through its `}` with clang's error at the name's first byte, the name printed as clang prints it (a control, separator, private-use or noncharacter code point as `<U+XXXX>`, a byte no UTF-8 character starts as `<XX>`, a tab and the rest as themselves); clang recovers a loosely matching one as an identifier after the same error, the preprocessor keeps it OTHER")]
def test_ucn_named_unknown(t : T?) {
    t |> equal(lexed_with_diags("x\\N\{ARABIC PEPET\} x\\N\{BOM\}y x\\N\{PADDING CHARACTER\} x\\N\{LINE FEED (LF)\} x\\N\{cjk unified ideograph-4e00\} x\\N\{CJK UNIFIED IDEOGRAPH-4e00\}"),
               "I:x O:\\N\{ARABIC PEPET\} I:x O:\\N\{BOM\} I:y I:x O:\\N\{PADDING CHARACTER\} I:x O:\\N\{LINE FEED (LF)\} I:x O:\\N\{cjk unified ideograph-4e00\} I:x O:\\N\{CJK UNIFIED IDEOGRAPH-4e00\} | 1:5 'ARABIC PEPET' is not a valid Unicode character name | 1:23 'BOM' is not a valid Unicode character name | 1:33 'PADDING CHARACTER' is not a valid Unicode character name | 1:56 'LINE FEED (LF)' is not a valid Unicode character name | 1:76 'cjk unified ideograph-4e00' is not a valid Unicode character name | 1:108 'CJK UNIFIED IDEOGRAPH-4e00' is not a valid Unicode character name")
    t |> equal(lexed_with_diags("x\\N\{CJK UNIFIED IDEOGRAPH-4DC0\} x\\N\{CJK COMPATIBILITY IDEOGRAPH-FA6E\} x\\N\{TANGUT COMPONENT-0001\} x\\N\{HANGUL SYLLABLE GX\} x\\N\{HANGUL SYLLABLE \} x\\N\{CJK UNIFIED IDEOGRAPH-100000000000000004E00\} x\\N\{CJK UNIFIED IDEOGRAPH-+4E00\} x\\N\{ LATIN SMALL LETTER E WITH ACUTE\}"),
               "I:x O:\\N\{CJK UNIFIED IDEOGRAPH-4DC0\} I:x O:\\N\{CJK COMPATIBILITY IDEOGRAPH-FA6E\} I:x O:\\N\{TANGUT COMPONENT-0001\} I:x O:\\N\{HANGUL SYLLABLE GX\} I:x O:\\N\{HANGUL SYLLABLE \} I:x O:\\N\{CJK UNIFIED IDEOGRAPH-100000000000000004E00\} I:x O:\\N\{CJK UNIFIED IDEOGRAPH-+4E00\} I:x O:\\N\{ LATIN SMALL LETTER E WITH ACUTE\} | 1:5 'CJK UNIFIED IDEOGRAPH-4DC0' is not a valid Unicode character name | 1:37 'CJK COMPATIBILITY IDEOGRAPH-FA6E' is not a valid Unicode character name | 1:75 'TANGUT COMPONENT-0001' is not a valid Unicode character name | 1:102 'HANGUL SYLLABLE GX' is not a valid Unicode character name | 1:126 'HANGUL SYLLABLE ' is not a valid Unicode character name | 1:148 'CJK UNIFIED IDEOGRAPH-100000000000000004E00' is not a valid Unicode character name | 1:197 'CJK UNIFIED IDEOGRAPH-+4E00' is not a valid Unicode character name | 1:230 ' LATIN SMALL LETTER E WITH ACUTE' is not a valid Unicode character name")
    t |> equal(lexed_with_diags("x\\N\{ACCAUNT OF\} x\\N\{ACCOUNT OF\} x\\N\{HANGUL SYLLABLE GAX\} x\\N\{HANGUL SYLLABLE GA\}"),
               ("I:x O:\\N\{ACCAUNT OF\} I:x\\N\{ACCOUNT OF\} I:x O:\\N\{HANGUL SYLLABLE GAX\} I:x\\N\{HANGUL SYLLABLE GA\}" +
                " | 1:5 'ACCAUNT OF' is not a valid Unicode character name | 1:37 'HANGUL SYLLABLE GAX' is not a valid Unicode character name"))
    t |> equal(lexed_with_diags("\} b\\N\{LATIN SMALL LETTER E WITH\} c\\N\{LATIN SMALL LETTER E\}"),
               ("P:\} I:b O:\\N\{LATIN SMALL LETTER E WITH\} I:c O:\\N\{LATIN SMALL LETTER E\} | 1:7 'LATIN SMALL LETTER E WITH' is not a valid Unicode character name" +
                " | 1:35 character 'e' cannot be specified by a universal character name"))
    t |> equal(lexed_with_diags("a\\N\{);/* x \}"),
               "I:a O:\\N\{);/* x \} | 1:5 ');/* x ' is not a valid Unicode character name")
    t |> equal(lexed_with_diags("x\\N\{HANGUL SYLLABLX GA\}"),
               "I:x O:\\N\{HANGUL SYLLABLX GA\} | 1:5 'HANGUL SYLLABLX GA' is not a valid Unicode character name")
    t |> equal(lexed_with_diags("x\\N\{AB\x01C\} x\\N\{AB\tC\} x\\N\{AB\xc2\x85C\} x\\N\{AB\xee\x80\x80C\} x\\N\{AB\x80C\} x\\N\{AB\xc2\xa0C\} x\\N\{AB\x7fC\} x\\N\{AB\xef\xbf\xbeC\}"),
               ("I:x O:\\N\{AB\x01C\} I:x O:\\N\{AB\tC\} I:x O:\\N\{AB\xc2\x85C\} I:x O:\\N\{AB\xee\x80\x80C\} I:x O:\\N\{AB\x80C\} I:x O:\\N\{AB\xc2\xa0C\} I:x O:\\N\{AB\x7fC\} I:x O:\\N\{AB\xef\xbf\xbeC\}" +
                " | 1:5 'AB<U+0001>C' is not a valid Unicode character name | 1:15 'AB\tC' is not a valid Unicode character name | 1:25 'AB<U+0085>C' is not a valid Unicode character name" +
                " | 1:36 'AB<U+E000>C' is not a valid Unicode character name | 1:48 'AB<80>C' is not a valid Unicode character name | 1:58 'AB\xc2\xa0C' is not a valid Unicode character name" +
                " | 1:69 'AB<U+007F>C' is not a valid Unicode character name | 1:79 'AB<U+FFFE>C' is not a valid Unicode character name"))
}

[test(description = "a named UCN naming a control character or another character below U+00A0 (`$`, `@`, a backquote, a blank) is the numeric UCN's refusal: an OTHER token with clang's error at its backslash; one naming Unicode whitespace ends the name with none, and one Annex D.1 does not admit first is an OTHER token with none")]
def test_ucn_named_refused(t : T?) {
    t |> equal(lexed_with_diags("x\\N\{NULL\} x\\N\{DELETE\} x\\N\{LATIN CAPITAL LETTER A\} x\\N\{DOLLAR SIGN\} x\\N\{COMMERCIAL AT\} x\\N\{GRAVE ACCENT\} x\\N\{SPACE\} \\N\{LATIN CAPITAL LETTER A\}y"),
               "I:x O:\\N\{NULL\} I:x O:\\N\{DELETE\} I:x O:\\N\{LATIN CAPITAL LETTER A\} I:x O:\\N\{DOLLAR SIGN\} I:x O:\\N\{COMMERCIAL AT\} I:x O:\\N\{GRAVE ACCENT\} I:x O:\\N\{SPACE\} O:\\N\{LATIN CAPITAL LETTER A\} I:y | 1:2 universal character name refers to a control character | 1:12 universal character name refers to a control character | 1:24 character 'A' cannot be specified by a universal character name | 1:52 character '$' cannot be specified by a universal character name | 1:69 character '@' cannot be specified by a universal character name | 1:88 character '`' cannot be specified by a universal character name | 1:106 character ' ' cannot be specified by a universal character name | 1:116 character 'A' cannot be specified by a universal character name")
    t |> equal(lexed_with_diags("x\\N\{NO-BREAK SPACE\}y \\N\{COMBINING ACUTE ACCENT\}x"),
               "I:x O:\\N\{NO-BREAK SPACE\} I:y O:\\N\{COMBINING ACUTE ACCENT\} I:x")
}

[test(description = "`\\N\{\}`, a `\\N\{` no `\}` closes on its line and a `\\N` with no `\{` are no UCN: the backslash is an OTHER token alone with clang's -Wunicode warning at it, as clang 22 -E lexes them; the name ends at its line's end")]
def test_ucn_named_incomplete(t : T?) {
    t |> equal(lexed_with_diags("\\N\{\}"), "O:\\ I:N P:\{ P:\} | 1:1 empty delimited universal character name; treating as '\\' 'N' '\{' '\}'")
    t |> equal(lexed_with_diags("ab\\N\{\}"), "I:ab O:\\ I:N P:\{ P:\} | 1:3 empty delimited universal character name; treating as '\\' 'N' '\{' '\}'")
    t |> equal(lexed_with_diags("a\\N\{x\n\}"), "I:a O:\\ I:N P:\{ I:x P:\} | 1:2 incomplete delimited universal character name; treating as '\\' 'N' '\{' identifier")
    t |> equal(lexed_with_diags("a\\N\{\}) a\\N\{) a\\N) a\\NARG)"),
               ("I:a O:\\ I:N P:\{ P:\} P:) I:a O:\\ I:N P:\{ P:) I:a O:\\ I:N P:) I:a O:\\ I:NARG P:) | 1:2 empty delimited universal character name; treating as '\\' 'N' '\{' '\}' | " +
                "1:9 incomplete delimited universal character name; treating as '\\' 'N' '\{' identifier | 1:15 incomplete universal character name; treating as '\\' followed by identifier | " +
                "1:20 incomplete universal character name; treating as '\\' followed by identifier"))
}

[test(description = "a named UCN in a pp-number continues it when clang reads the name, its spelling kept; one it refuses ends the number before it, an OTHER token with clang's error, and so do one naming Unicode whitespace, with none, and `\\N\{\}`, which is no UCN, with clang's -Wunicode warning (clang 22 -dump-tokens, -E)")]
def test_ucn_named_in_pp_number(t : T?) {
    t |> equal(lexed_with_diags("1\\N\{GREEK SMALL LETTER ALPHA\} 0x1\\N\{GREEK SMALL LETTER ALPHA\}2 1\\N\{BOGUS\} 1\\N\{NULL\}"),
               "N:1\\N\{GREEK SMALL LETTER ALPHA\} N:0x1\\N\{GREEK SMALL LETTER ALPHA\}2 N:1 O:\\N\{BOGUS\} N:1 O:\\N\{NULL\} | 1:68 'BOGUS' is not a valid Unicode character name | 1:76 universal character name refers to a control character")
    t |> equal(lexed_with_diags("1\\N\{NO-BREAK SPACE\}b 1\\N\{\}b"), "N:1 O:\\N\{NO-BREAK SPACE\} I:b N:1 O:\\ I:N P:\{ P:\} I:b | 1:23 empty delimited universal character name; treating as '\\' 'N' '\{' '\}'")
}

[test(description = "a numeric UCN in a pp-number, delimited `\\u\{...\}` too, is read as a named one is: one clang refuses - a control or another basic character, a surrogate - ends the number before it, an OTHER token with clang's error at its backslash, and Unicode whitespace ends it with none; a code point past U+10FFFF and any other continue it, its spelling kept, and delimited digits past 32 bits end it before the backslash, an OTHER token alone, the lexer reading on at the `u` (clang 22 -dump-tokens), one Annex D does not admit with clang's compile error at its backslash")]
def test_ucn_in_pp_number(t : T?) {
    t |> equal(lexed_with_diags("1\\u3000b 1\\u0001b 1\\uD800b 1\\u0041b 1\\u0024b 1\\U00110000b 1\\u00C0b 0x1\\u0001p+1 1\\U0000180Eb"),
               ("N:1 O:\\u3000 I:b N:1 O:\\u0001 I:b N:1 O:\\uD800 I:b N:1 O:\\u0041 I:b N:1 O:\\u0024 I:b N:1\\U00110000b N:1\\u00C0b N:0x1 O:\\u0001 I:p P:+ N:1 N:1 O:\\U0000180E I:b" +
                " | 1:11 universal character name refers to a control character | 1:20 invalid universal character | 1:29 character 'A' cannot be specified by a universal character name" +
                " | 1:38 character '$' cannot be specified by a universal character name | 1:47 character <U+110000> not allowed in an identifier" +
                " | 1:71 universal character name refers to a control character"))
    t |> equal(lexed_with_diags("1\\u\{e9\}b 1\\u\{3000\}b 1\\u\{41\}b 1\\u\{110000\}b 1\\u\{D800\}b 0x1\\u\{e9\}p+1 1\\u\{100000000\}b"),
               ("N:1\\u\{e9\}b N:1 O:\\u\{3000\} I:b N:1 O:\\u\{41\} I:b N:1\\u\{110000\}b N:1 O:\\u\{D800\} I:b N:0x1\\u\{e9\}p+1" +
                " N:1 O:\\ I:u P:\{ N:100000000 P:\} I:b" +
                " | 1:22 character 'A' cannot be specified by a universal character name | 1:31 character <U+110000> not allowed in an identifier" +
                " | 1:44 invalid universal character | 1:69 hex escape sequence out of range"))
}

[test(description = "comments are skipped as one space: `has_space` follows them, `at_bol` only a newline outside them (C11 6.10p2)")]
def test_comments_and_flags(t : T?) {
    t |> run("the first token is at the start of a line; a token after a blank or a comment has a space") @(t : T?) {
        t |> equal(lexed("a b/**/c//x\nd", true), "^I:a _I:b _I:c ^_I:d")
    }
    t |> run("a newline inside a block comment does not start a line: `x /*\\n*/ # y` is no directive") @(t : T?) {
        t |> equal(lexed("x /* a\n b */ # y", true), "^I:x _P:# _I:y")
    }
    t |> run("a block comment opening after a newline leaves the token after it at the start of its line") @(t : T?) {
        t |> equal(lexed("x\n/* a\n*/ # y", true), "^I:x ^_P:# _I:y")
        t |> equal(lexed("x\n/**/#", true), "^I:x ^_P:#")
    }
    t |> run("a `//` comment ends at the newline, which starts the next line") @(t : T?) {
        t |> equal(lexed("a // b /* c\n# d", true), "^I:a ^_P:# _I:d")
    }
    t |> run("a `*` inside a block comment does not end it; `/*/` opens one") @(t : T?) {
        t |> equal(lexed("a /* * ** b */ c /*/ d */ e"), "I:a I:c I:e")
    }
    t |> run("an unterminated block comment ends the file with a diagnostic at its `/*`, and the next call adds none") @(t : T?) {
        var lx : PpLexer
        pp_open_text(lx, "a /* b", 7)
        t |> success(pp_next(lx))
        t |> success(!pp_next(lx))
        t |> equal(lx.tok.kind, int(PpTok.EOF))
        t |> equal(length(lx.diags), 1)
        let d = lx.diags[0]
        t |> equal("{d.file} {d.offset} {d.line}:{d.col} {d.what}", "7 2 1:3 unterminated /* comment")
        t |> success(!pp_next(lx))
        t |> equal(length(lx.diags), 1)
    }
    t |> run("the unterminated comment's diagnostic is placed in the file through a splice before it") @(t : T?) {
        var lx : PpLexer
        pp_open_text(lx, "a\\\nb /* c", 1)
        while (pp_next(lx)) {
            pass
        }
        t |> equal(length(lx.diags), 1)
        let d = lx.diags[0]
        t |> equal("{d.offset} {d.line}:{d.col}", "5 2:3")
    }
    t |> run("a NUL byte is whitespace, as clang takes it") @(t : T?) {
        var bytes <- [uint8('a'), 0u8, uint8('b')]
        t |> equal(lexed_bytes(bytes, true), "^I:a _I:b")
    }
    t |> run("a NUL byte inside a string literal or a character constant is part of it, as clang's lexer keeps it (clang 22 -dump-tokens: string_literal and char_constant, each three bytes)") @(t : T?) {
        var bytes <- [uint8('"'), 0u8, uint8('"'), uint8(' '), uint8('\''), 0u8, uint8('\'')]
        var lx : PpLexer
        pp_open(lx, bytes, 1)
        var parts : array<string>
        while (pp_next(lx)) {
            parts |> push("{class_of(lx.tok.kind)}@{lx.tok.offset}+{lx.tok.len}")
        }
        t |> equal(join(parts, " "), "S@0+3 C@4+3")
    }
}

[test(description = "line splices are removed before lexing, and every token is placed in the original file through them")]
def test_splices(t : T?) {
    t |> run("a token split by a splice is one token at its original offset and line, its length spanning the splice") @(t : T?) {
        t |> equal(placed_tokens("in\\\nt x"), "int@0+5:1:1 x@6+1:2:3")
    }
    t |> run("a token after a splice on its own line is placed on the line after the splice") @(t : T?) {
        t |> equal(placed_tokens("a \\\n  b\nc"), "a@0+1:1:1 b@6+1:2:3 c@8+1:3:1")
        t |> equal(placed_tokens("a\\\n\\\nb c"), "ab@0+6:1:1 c@7+1:3:3")
    }
    t |> run("a token right after a splice starts at the splice's backslash, as clang places it") @(t : T?) {
        t |> equal(placed_tokens("a \\\nb\n\\\n\\\nc s\\\n= 1"), "a@0+1:1:1 b@2+3:1:3 c@6+5:3:1 s@12+1:5:3 =@13+3:5:4 1@17+1:6:3")
    }
    t |> run("a splice ending in `\\r\\n` or with blanks before the newline is a splice, as clang and gcc take it") @(t : T?) {
        t |> equal(placed_tokens("a\\\r\nb c"), "ab@0+5:1:1 c@6+1:2:3")
        t |> equal(placed_tokens("a\\  \nb"), "ab@0+6:1:1")
        t |> equal(lexed("a\\\t\nb c\\\f\nd e\\\v\nf"), "I:ab I:cd I:ef")
    }
    t |> run("a lone `\\r` is a newline, and a backslash before one is a splice, as clang takes them") @(t : T?) {
        t |> equal(placed_tokens("a\rb\\\rc d"), "a@0+1:1:1 bc@2+4:2:1 d@7+1:3:3")
        t |> equal(lexed("a\rb\r\n# c", true), "^I:a ^_I:b ^_P:# _I:c")
        t |> equal(lexed("\"ab\rc"), "O:\"ab I:c")
        t |> equal(placed_tokens("a\\\r"), "a@0+1:1:1")
    }
    t |> run("a splice inside a literal and a comment joins it; one inside `//` continues the comment") @(t : T?) {
        t |> equal(lexed("\"a\\\nb\" /\\\n* c *\\\n/ d // e\\\nf\ng"), "S:\"ab\" I:d I:g")
    }
    t |> run("a backslash at the end of the file, with or without a newline, is no splice") @(t : T?) {
        t |> equal(placed_tokens("a\\"), "a@0+1:1:1 \\@1+1:1:2")
        t |> equal(placed_tokens("a\\\n"), "a@0+1:1:1")
        t |> equal(placed_tokens("a \\ b"), "a@0+1:1:1 \\@2+1:1:3 b@4+1:1:5")
    }
    t |> run("a splice does not start a line or leave a space") @(t : T?) {
        t |> equal(lexed("a\\\n+\\\n+ b", true), "^I:a P:++ _I:b")
    }
}

[test(description = "the file's own bytes are lexed in place when it holds no splice, and copied once into a working buffer when it does")]
def test_no_copy(t : T?) {
    t |> run("no splice: the scanner reads the array the caller handed over") @(t : T?) {
        var bytes : array<uint8>
        bytes |> reserve(8)
        for (c in "int x;") {
            bytes |> push(uint8(c))
        }
        let before = unsafe(addr(bytes[0]))
        var lx : PpLexer
        pp_open(lx, bytes, 1)
        t |> equal(intptr(lx.flex.data), intptr(before))
        t |> success(empty(lx.splices))
    }
    t |> run("a splice: the scanner reads a working buffer and the table holds one entry per splice") @(t : T?) {
        var bytes : array<uint8>
        bytes |> reserve(8)
        for (c in "a\\\nb\\\nc") {
            bytes |> push(uint8(c))
        }
        let before = unsafe(addr(bytes[0]))
        var lx : PpLexer
        pp_open(lx, bytes, 1)
        t |> success(intptr(lx.flex.data) != intptr(before))
        t |> equal(length(lx.splices), 2)
    }
    t |> run("a backslash that starts no splice and a `\\r\\n` leave the bytes in place; a lone `\\r` copies them") @(t : T?) {
        for (text, kept in fixed_array("a\\b c", "a\r\nb", "a\rb"), fixed_array(true, true, false)) {
            var bytes : array<uint8>
            bytes |> reserve(8)
            for (c in text) {
                bytes |> push(uint8(c))
            }
            let before = unsafe(addr(bytes[0]))
            var lx : PpLexer
            pp_open(lx, bytes, 1)
            t |> equal(intptr(lx.flex.data) == intptr(before), kept, text)
        }
    }
    t |> run("`pp_read_file` leaves the spare byte: `pp_open` takes its array without moving it") @(t : T?) {
        var bytes : array<uint8>
        t |> success(pp_read_file("frontend/include/stdio.h", bytes))
        let before = unsafe(addr(bytes[0]))
        var lx : PpLexer
        pp_open(lx, bytes, 1)
        t |> equal(intptr(lx.flex.data), intptr(before))
    }
    t |> run("`pp_read_file` answers false for a file it cannot open") @(t : T?) {
        var bytes : array<uint8>
        t |> success(!pp_read_file("frontend/include/no_such_header.h", bytes))
    }
}

[test(description = "a UTF-8 byte order mark is skipped: the first token keeps its byte offset and column, has no space and starts its line")]
def test_bom(t : T?) {
    var lx : PpLexer
    pp_open_text(lx, "\xef\xbb\xbfint a;", 1)
    t |> success(pp_next(lx))
    t |> equal(pp_spelling(lx), "int")
    t |> equal(lx.tok.offset, 3)
    t |> equal(lx.tok.col, 4)
    t |> success(lx.tok.at_bol && !lx.tok.has_space)
    t |> equal(lexed("a \xef\xbb\xbf"), "I:a I:\xef\xbb\xbf")
    t |> equal(lexed("\xef\xbc\xbfx \xef\xbb\xbex"), "I:\xef\xbc\xbfx I:\xef\xbb\xbex")
}

[test(description = "a byte that starts no UTF-8 character is an OTHER token, as clang's -E passes it through, and clang's compile error at its original offset, marked as one -E does not raise")]
def test_invalid_utf8(t : T?) {
    var lx : PpLexer
    pp_open_text(lx, "a\\\nb \xff c", 3)
    var kinds : array<int>
    while (pp_next(lx)) {
        kinds |> push(lx.tok.kind)
    }
    t |> equal(kinds, [int(PpTok.IDENTIFIER), int(PpTok.OTHER), int(PpTok.IDENTIFIER)])
    t |> equal(length(lx.diags), 1)
    let d = lx.diags[0]
    t |> equal("{d.file} {d.offset} {d.line}:{d.col} {d.what} {d.compile}", "3 5 2:3 source file is not valid UTF-8 true")
    t |> equal(lexed("\xc3\xa9 \xc3 \xe2\x82"), "I:\xc3\xa9 O:\xc3 O:\xe2 O:\x82")
}

// the diagnostics of `text`, each `<offset>:<what>`
def private diagnosed(text : string) : string {
    var lx : PpLexer
    pp_open_text(lx, text, 1)
    while (pp_next(lx)) {
        pass
    }
    let parts <- [for (d in lx.diags); "{d.offset}:{d.what}"]
    return join(parts, " ")
}

[test(description = "a surrogate, an overlong form and a code point past U+10FFFF, which the generator's `.` admits, are a byte each with clang's compile error, as clang splits them; a valid character no name starts is one OTHER token, clang's compile error unless it is Unicode whitespace")]
def test_invalid_utf8_sequences(t : T?) {
    t |> run("a surrogate (ED A0..BF)") @(t : T?) {
        t |> equal(lexed("a \xed\xa0\x80 b"), "I:a O:\xed O:\xa0 O:\x80 I:b")
        t |> equal(placed_tokens("\xed\xa0\x80 b"), "\xed@0+1:1:1 \xa0@1+1:1:2 \x80@2+1:1:3 b@4+1:1:5")
        t |> equal(diagnosed("a \xed\xa0\x80"), "2:source file is not valid UTF-8 3:source file is not valid UTF-8 4:source file is not valid UTF-8")
    }
    t |> run("an overlong form (E0 80..9F, F0 80..8F)") @(t : T?) {
        t |> equal(lexed("\xe0\x9f\xbf \xf0\x8f\xbf\xbf"), "O:\xe0 O:\x9f O:\xbf O:\xf0 O:\x8f O:\xbf O:\xbf")
        t |> equal(diagnosed("\xe0\x80\x80"), "0:source file is not valid UTF-8 1:source file is not valid UTF-8 2:source file is not valid UTF-8")
    }
    t |> run("past U+10FFFF (F4 90..BF)") @(t : T?) {
        t |> equal(lexed("\xf4\x90\x80\x80"), "O:\xf4 O:\x90 O:\x80 O:\x80")
    }
    t |> run("the valid neighbours stay one OTHER token: no diagnostic for the names and Unicode whitespace, clang's compile error for U+10FFFF") @(t : T?) {
        t |> equal(lexed("\xf4\x8f\xbf\xbf \xe3\x80\x80 \xc2\xa0"), "O:\xf4\x8f\xbf\xbf O:\xe3\x80\x80 O:\xc2\xa0")
        t |> equal(diagnosed("\xf4\x8f\xbf\xbf \xe3\x80\x80 \xed\x9f\xbf \xe0\xa0\x80 \xf0\x90\x80\x80"), "0:unexpected character <U+10FFFF>")
    }
}

[test(description = "a header name is one token only where the caller asks for one, and the lexer returns to pp-tokens after it")]
def test_header_name(t : T?) {
    var lx : PpLexer
    pp_open_text(lx, "<stdio.h> <a.h> \"a\\b.h\" <x", 1)
    t |> success(pp_next_header_name(lx))
    t |> equal("{class_of(lx.tok.kind)}:{pp_spelling(lx)}", "H:<stdio.h>")
    t |> success(pp_next(lx))
    t |> equal("{class_of(lx.tok.kind)}:{pp_spelling(lx)}", "P:<")
    while (pp_next(lx) && !pp_spelling_is(lx, ">")) {
        t |> success(lx.tok.kind != int(PpTok.HEADER_NAME))
    }
    t |> success(pp_next_header_name(lx))
    t |> equal("{class_of(lx.tok.kind)}:{pp_spelling(lx)}", "H:\"a\\b.h\"")
    t |> success(pp_next_header_name(lx))
    t |> equal("{class_of(lx.tok.kind)}:{pp_spelling(lx)}", "P:<")
    pp_open_text(lx, "/* c */ <a.h> /* d\n */ \"b.h\"", 1)
    t |> success(pp_next_header_name(lx))
    t |> equal("{class_of(lx.tok.kind)}:{pp_spelling(lx)}", "H:<a.h>")
    t |> success(pp_next_header_name(lx))
    t |> equal("{class_of(lx.tok.kind)}:{pp_spelling(lx)}", "H:\"b.h\"")
}

[test(description = "an identifier's symbol is the same for every spelling of its name, in one file and across a reopen, which changes the file id")]
def test_interning(t : T?) {
    var lx : PpLexer
    pp_open_text(lx, "foo bar foo 1 foo", 1)
    var syms : array<int>
    while (pp_next(lx)) {
        syms |> push(lx.tok.sym)
    }
    t |> equal(syms[0], syms[2])
    t |> equal(syms[0], syms[4])
    t |> success(syms[0] != syms[1])
    t |> equal(syms[3], -1)
    t |> equal(pp_symbol_text(lx, syms[1]), "bar")
    pp_open_text(lx, "bar baz", 2)
    t |> success(pp_next(lx))
    t |> equal(lx.tok.file, 2)
    t |> equal(lx.tok.sym, syms[1])
    t |> equal(lx.tok.line, 1)
    t |> success(pp_next(lx))
    t |> success(lx.tok.sym != syms[0] && lx.tok.sym != syms[1])
    t |> equal(pp_symbol_text(lx, syms[0]), "foo")
    t |> success(!pp_next(lx))
    t |> equal(lx.tok.sym, -1)
}

[test(description = "a reopen starts the file afresh: the token is the end with no symbol, and a spliced file's tokens are placed as a new lexer places them")]
def test_reopen(t : T?) {
    let second = "x\\\ny z\\\n= 1"
    var lx : PpLexer
    pp_open_text(lx, "a\\\nb c\\\nd \\\n e", 1)
    for (_ in range(3)) {
        t |> success(pp_next(lx))
    }
    t |> equal("{pp_spelling(lx)} {lx.applied}", "e 3")
    pp_open_text(lx, second, 2)
    t |> equal(lx.tok.kind, int(PpTok.EOF))
    t |> equal(lx.tok.sym, -1)
    var parts : array<string>
    while (pp_next(lx)) {
        parts |> push("{pp_spelling(lx)}@{lx.tok.offset}+{lx.tok.len}:{lx.tok.line}:{lx.tok.col}")
    }
    t |> equal(join(parts, " "), placed_tokens(second))
}

// the tokens of the file at `path` lexed after `lx` already met every name in it, and the heap and
// string-heap allocations the scan made
def private allocations_of_scan(var lx : PpLexer; path : string; file : int) : int3 {
    var bytes : array<uint8>
    pp_read_file(path, bytes)
    pp_open(lx, bytes, file)
    let heap = int(heap_allocation_count())
    let strings = int(string_heap_allocation_count())
    var count = 0
    while (pp_next(lx)) {
        count++
    }
    return int3(count, int(heap_allocation_count()) - heap, int(string_heap_allocation_count()) - strings)
}

[test(description = "lexing a real unit allocates nothing per token: no string at all, and no heap block once every name is interned")]
def test_no_allocation(t : T?) {
    let path = "frontend/include/stdio.h"
    var lx : PpLexer
    let first = allocations_of_scan(lx, path, 1)
    t |> success(first.x > 300, "{path}: {first.x} tokens")
    t |> equal(first.z, 0, "string allocations, first pass")
    t |> success(first.y <= symbol_count(lx.flex.syms), "heap allocations {first.y} over {symbol_count(lx.flex.syms)} distinct names")
    let again = allocations_of_scan(lx, path, 2)
    t |> equal(again.x, first.x)
    t |> equal(again.y, 0, "heap allocations, every name known")
    t |> equal(again.z, 0, "string allocations, every name known")
}

[test(description = "the current token's range in the working buffer and the buffer's first byte: a token past a splice is read there with the splice removed")]
def test_token_range(t : T?) {
    var lx : PpLexer
    pp_open_text(lx, "ab c\\\nd e", 0)
    var seen : array<string>
    while (pp_next(lx)) {
        let r = pp_token_range(lx)
        let data = pp_buffer_data(lx)
        seen |> push(build_string() $(var out) {
            out |> write("{r.start}+{r.len}:")
            for (i in range(r.start, r.start + r.len)) {
                out |> write_char(int(unsafe(data[i])))
            }
        })
    }
    t |> equal(join(seen, " "), "0+2:ab 3+2:cd 6+1:e")
}

[test(description = "a UCN from U+0800 to U+FFFF is its three UTF-8 bytes: \\u4e00x, \\u\{4e00\} and the source's own character are one name, as clang reads them")]
def test_ucn_three_byte_names(t : T?) {
    t |> equal(names("\\u4e00x \\u\{4e00\} \u4e00 \\U00004E00"), "\u4e00x \u4e00 =\u4e00 =\u4e00")
}

[test(description = "every block's first name of the generated table, which the lookup's binary search compares a name with, is read to its own code point: a name equal to a block's first one is found in that block")]
def test_ucn_name_block_heads(t : T?) {
    var wrong = 0
    for (head in UCN_NAME_BLOCKS) {
        let colon = find(head, ":")
        let comma = find(head, ",")
        let name = slice(head, 1, colon)
        let cp = to_int(slice(head, colon + 1, comma < 0 ? length(head) : comma), true)
        wrong += pp_ucn_name(unsafe(reinterpret<uint8 const?>(name)), 0, length(name)) == cp ? 0 : 1
    }
    t |> equal(wrong, 0)
    t |> success(length(UCN_NAME_BLOCKS) > 1000)
}

[test(description = "lexing names spelled with UCNs allocates nothing once each name is interned: the name buffer is reused and no string is made per token")]
def test_ucn_names_allocate_nothing_once_known(t : T?) {
    let text = repeat("caf\\u00e9 x\\u4e00 \\U0001F600y \\u\{e9\}z ", 200)
    var lx : PpLexer
    pp_open_text(lx, text, 1)
    var first = 0
    while (pp_next(lx)) {
        first++
    }
    pp_open_text(lx, text, 2)
    let heap = int(heap_allocation_count())
    let strings = int(string_heap_allocation_count())
    var again = 0
    while (pp_next(lx)) {
        again++
    }
    let used = int3(again, int(heap_allocation_count()) - heap, int(string_heap_allocation_count()) - strings)
    t |> equal(first, 800)
    t |> equal("{used.x} tokens, {used.y} heap blocks, {used.z} strings", "800 tokens, 0 heap blocks, 0 strings")
}


[test(description = "a UCN naming $, @ or a backquote in a name is refused by clang 22 (character cannot be specified by a universal character name): the UCN is a token of its own, so the name after it is not the plain name")]
def test_basic_character_ucn_keeps_bytes(t : T?) {
    t |> equal(names("\\u0024y $y \\u0040b \\u0060c"), "y $y b c")
}

[test(description = "a backslash before a u, U or N that spells no UCN is clang's lexer diagnostic at the backslash, read as clang's tryReadUCN reads one: no digits, too few, a delimited one unclosed or empty, a \\U\{ - its error -, digits past 32 bits - the error at the letter, closed or not (clang 22 -E)")]
def test_failed_ucn_diagnostics(t : T?) {
    let text = "x \\u y\nx \\U0001F60 y\nx 1\\Ug y\nx \\u\{ y\nx \\U\{\} y\nx \\N\{abc y\nx \\u\{12g\} y\nx \\\\u12\nx \\u\{100000000 y\nx \\U\{1000000000\} y\n"
    var lx : PpLexer
    pp_open_text(lx, text, 1)
    while (pp_next(lx)) {
        pass
    }
    t |> equal(join([for (d in lx.diags); "{d.warning ? "W" : "E"} {d.line}:{d.col} {d.what}"], " | "),
               ("W 1:3 \\u used with no following hex digits; treating as '\\' followed by identifier | " +
                "W 2:3 incomplete universal character name; treating as '\\' followed by identifier | " +
                "W 3:4 \\U used with no following hex digits; treating as '\\' followed by identifier | " +
                "W 4:3 incomplete delimited universal character name; treating as '\\' 'u' '\{' identifier | " +
                "W 5:3 empty delimited universal character name; treating as '\\' 'U' '\{' '\}' | " +
                "W 6:3 incomplete delimited universal character name; treating as '\\' 'N' '\{' identifier | " +
                "W 7:3 incomplete delimited universal character name; treating as '\\' 'u' '\{' identifier | " +
                "W 8:4 incomplete universal character name; treating as '\\' followed by identifier | " +
                "E 9:4 hex escape sequence out of range | E 10:4 hex escape sequence out of range"))
}

[test(description = "a literal no quote closes on its line is clang's warning at its first byte, its prefix's, and an empty character constant too (clang 22 -E: missing terminating '\"' character, missing terminating ' character, empty character constant)")]
def test_open_literal_warnings(t : T?) {
    t |> equal(lexed_with_diags("x \"abc\ny 'abc\nz L\"ab\nw u8\"\nv '' u''\n"),
               ("I:x O:\"abc I:y O:'abc I:z O:L\"ab I:w O:u8\" I:v O:'' O:u'' | 1:3 missing terminating '\"' character | 2:3 missing terminating ' character | " +
                "3:3 missing terminating '\"' character | 4:3 missing terminating '\"' character | 5:3 empty character constant | 5:6 empty character constant"))
}
