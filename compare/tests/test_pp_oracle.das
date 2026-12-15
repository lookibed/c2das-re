options gen2
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pp/pp_oracle.das
require ../pp/pp_features.das
require ../pp/pp_ucn_gen.das
require ../pp/pp_macros.das
require ../pp/pp_token_oracle.das
require ../../frontend/c_defines.das
require ../../frontend/pp_lexer.das
require ../../frontend/pp_directives.das
require ../../frontend/pp_record.das
require ../../converter/tiers.das
require ../../converter/dumper_a.das

//! `compare/pp/pp_oracle.das`: clang's `-dump-tokens` read, its kinds mapped, two token streams
//! compared, and the edge-case unit through the pinned clang with no difference.

// two `-dump-tokens` records and the `eof` one: a keyword at the start of the first line, a token
// after a newline (no `[LeadingSpace]` from clang), a char constant holding a quote, and a token
// whose `[UnClean='...']` spells a line splice over two lines
let DUMP = "int 'int'\t [StartOfLine]\tLoc=<a.i:1:1>\nidentifier 'x'\t [LeadingSpace]\tLoc=<a.i:1:5>\nsemi ';'\t\tLoc=<a.i:1:6>\nchar_constant ''\\'''\t [StartOfLine]\tLoc=<a.i:2:1>\nidentifier 'ab'\t [LeadingSpace] [UnClean='a\\\nb']\tLoc=<a.i:2:6>\neof ''\t\tLoc=<a.i:3:2>\nidentifier 'z'\t\tLoc=<a.i:3:2>\n"

[test(description = "clang's -dump-tokens records read as tokens, a [StartOfLine] past the first byte counting as a space, an UnClean record over two lines one token, the eof record the end")]
def test_clang_tokens(t : T?) {
    let toks <- clang_tokens(DUMP)
    t |> equal(length(toks), 5)
    t |> equal(toks[0].kind, int(PpTok.IDENTIFIER))
    t |> success(toks[0].at_bol && !toks[0].has_space)
    t |> equal("{toks[1].spelling} {toks[1].line}:{toks[1].col} {toks[1].has_space}", "x 1:5 true")
    t |> equal(toks[2].kind, int(PpTok.SEMI))
    t |> equal(toks[3].kind, int(PpTok.CHAR_CONSTANT))
    t |> equal(toks[3].spelling, "'\\''")
    t |> success(toks[3].at_bol && toks[3].has_space)
    t |> equal("{toks[4].spelling} {toks[4].line}:{toks[4].col}", "ab 2:6")
    t |> equal(length(clang_tokens("junk\tLoc=<a.i:1:1>\nsemi ';'\t\tLoc=<a.i:1:2>\n")), 1)
    let raw <- clang_tokens("string_literal 'R\"(a\nb)\"'\t [StartOfLine]\tLoc=<a.i:1:1>\nsemi ';'\t\tLoc=<a.i:2:4>\n")
    t |> equal(length(raw), 2)
    t |> equal(raw[0].spelling, "R\"(a\nb)\"")
}

[test(description = "clang's own stream of a unit reads kind and spelling from records whose place is a macro's (`Loc=<file:l:c <Spelling=file:l:c>>`), a spelling holding quotes and a tab; an annotation record, which spells nothing, is no token")]
def test_clang_unit_records(t : T?) {
    let toks <- clang_tokens("colon ':'\t [StartOfLine]\tLoc=<a.c:3:1 <Spelling=a.c:3:5>>\nstring_literal '\"it's\tx'\"'\t\tLoc=<a.c:3:1 <Spelling=<scratch space>:2:3>>\nannot_embed\t\tLoc=<a.c:4:1>\nchar_constant ''\\\"''\t [LeadingSpace]\tLoc=<a.c:5:2>\neof ''\t\tLoc=<a.c:6:1>\n")
    t |> equal(length(toks), 3)
    t |> equal("{toks[0].kind} {toks[0].spelling}", "{int(PpTok.COLON)} :")
    t |> equal("{toks[1].kind} {toks[1].spelling}", "{int(PpTok.STRING_LITERAL)} \"it's\tx'\"")
    t |> equal("{toks[2].kind} {toks[2].spelling}", "{int(PpTok.CHAR_CONSTANT)} '\\\"'")
}

[test(description = "a token at the start of the file's first line has a space only from [LeadingSpace]: a byte order mark before it is none")]
def test_first_line_space(t : T?) {
    let toks <- clang_tokens("int 'int'\t [StartOfLine]\tLoc=<a.i:1:4>\nidentifier 'y'\t [StartOfLine] [LeadingSpace]\tLoc=<a.i:1:3>\n")
    t |> success(!toks[0].has_space)
    t |> success(toks[1].has_space)
}

[test(description = "a clang kind maps to its PpTok: punctuators, every literal class, unknown, and identifiers and keywords alike")]
def test_clang_kind(t : T?) {
    t |> equal(clang_kind("hashhash"), int(PpTok.HASHHASH))
    t |> equal(clang_kind("coloncolon"), int(PpTok.COLONCOLON))
    t |> equal(clang_kind("lesslessequal"), int(PpTok.SHL_ASSIGN))
    t |> equal(clang_kind("numeric_constant"), int(PpTok.PP_NUMBER))
    t |> equal(clang_kind("wide_char_constant"), int(PpTok.CHAR_CONSTANT))
    t |> equal(clang_kind("utf8_string_literal"), int(PpTok.STRING_LITERAL))
    t |> equal(clang_kind("unknown"), int(PpTok.OTHER))
    t |> equal(clang_kind("identifier"), int(PpTok.IDENTIFIER))
    t |> equal(clang_kind("typedef"), int(PpTok.IDENTIFIER))
}

// a token of `spelling` at line 1, column `col`, of kind `kind`, starting its line when `bol`, after a blank when `space`
def private tok(spelling : string; col : int; kind : int = int(PpTok.COLON); bol : bool = false; space : bool = false) : OracleToken =>
    OracleToken(kind = kind, spelling = spelling, line = 1, col = col, at_bol = bol, has_space = space)

// the tokens of `toks` as `spelling@col` with ` bol`, ` space` and the kind when not a colon, blank-separated
def private shown_tokens(toks : array<OracleToken>) : string {
    var parts : array<string>
    parts |> reserve(length(toks))
    for (x in toks) {
        let kind = x.kind != int(PpTok.COLON) ? " k{x.kind}" : ""
        parts |> push("{x.spelling}@{x.col}{x.at_bol ? " bol" : ""}{x.has_space ? " space" : ""}{kind}")
    }
    return join(parts, ", ")
}

[test(description = "clang's -E text read as its own token stream: tokens the printer set side by side that read back as one (`::`, `u\"s\"`) are parted as clang's own, at their bytes' columns, the first with the printed token's flags; a run the two part otherwise (`:::` as `::` `:` against `:` `::`, or one literal against two tokens) is regrouped; a token of one kind spelled otherwise with no common start stays as printed and the walk goes on; where the streams differ otherwise (an annotation clang's own stream holds for a list -E prints, a name that starts another), the printed tokens stand up to the next pair both spell alike, and to the end when none")]
def test_clang_as_own(t : T?) {
    let ident = int(PpTok.IDENTIFIER)
    let number = int(PpTok.PP_NUMBER)
    let colons <- clang_as_own([tok("::", 3, int(PpTok.COLONCOLON), true, true), tok("x", 6, ident, false, true)], [tok(":", 1), tok(":", 1), tok("x", 1, ident)])
    t |> equal(shown_tokens(colons), ":@3 bol space, :@4, x@6 space k{ident}")
    let three <- clang_as_own([tok("::", 1, int(PpTok.COLONCOLON)), tok(":", 3)], [tok(":", 1), tok("::", 1, int(PpTok.COLONCOLON))])
    t |> equal(shown_tokens(three), ":@1, ::@2 k{int(PpTok.COLONCOLON)}")
    let prefix <- clang_as_own([tok("u\"s\"", 2, int(PpTok.STRING_LITERAL), false, true)], [tok("u", 1, ident), tok("\"s\"", 1, int(PpTok.STRING_LITERAL))])
    t |> equal(shown_tokens(prefix), "u@2 space k{ident}, \"s\"@3 k{int(PpTok.STRING_LITERAL)}")
    let joined <- clang_as_own([tok("u8", 1, ident, true), tok("'a'", 3, int(PpTok.CHAR_CONSTANT))], [tok("u8'a'", 1, int(PpTok.CHAR_CONSTANT))])
    t |> equal(shown_tokens(joined), "u8'a'@1 bol k{int(PpTok.CHAR_CONSTANT)}")
    let ucn <- clang_as_own([tok("\xc3\x81", 1, ident), tok("::", 3)], [tok("\\u00c1", 1, ident), tok(":", 1), tok(":", 1)])
    t |> equal(shown_tokens(ucn), "\xc3\x81@1 k{ident}, :@3, :@4")
    let same <- clang_as_own([tok(":", 1), tok("=", 2, int(PpTok.ASSIGN))], [tok(":", 1), tok("=", 1, int(PpTok.ASSIGN))])
    t |> equal(shown_tokens(same), ":@1, =@2 k{int(PpTok.ASSIGN)}")
    let embed <- clang_as_own([tok("\{", 1), tok("1", 2, number), tok(",", 3), tok("2", 4, number), tok("\}", 5), tok("::", 6)],
                              [tok("\{", 1), tok("\}", 1), tok(":", 1), tok(":", 1)])
    t |> equal(shown_tokens(embed), "\{@1, 1@2 k{number}, ,@3, 2@4 k{number}, \}@5, :@6, :@7")
    let starts <- clang_as_own([tok("i", 1, ident), tok("x", 3, ident)], [tok("int", 1, ident), tok("x", 1, ident)])
    t |> equal(shown_tokens(starts), "i@1 k{ident}, x@3 k{ident}")
    let lone <- clang_as_own([tok("::", 1)], [tok(":", 1)])
    t |> equal(shown_tokens(lone), "::@1")
}

[test(description = "the comparison counts every differing position and every token past the shorter side, showing the first ones")]
def test_compare_tokens(t : T?) {
    let a <- [OracleToken(kind = 1, spelling = "a", line = 1, col = 1), OracleToken(kind = 2, spelling = "b", line = 1, col = 3)]
    let b <- [OracleToken(kind = 1, spelling = "a", line = 1, col = 1), OracleToken(kind = 2, spelling = "b", line = 1, col = 3, has_space = true),
              OracleToken(kind = 3, spelling = "c", line = 2, col = 1)]
    var shown : array<string>
    t |> equal(compare_tokens(a, a, 5, shown), 0)
    t |> equal(compare_tokens(a, b, 5, shown), 2)
    t |> equal(length(shown), 2)
    t |> success(starts_with(shown[0], "#1: "), shown[0])
    var few : array<string>
    t |> equal(compare_tokens(a, b, 1, few), 2)
    t |> equal(length(few), 1)
}

[test(description = "each compared field alone makes a difference: kind, spelling, at_bol and has_space one, a line or a column one unmatched token on each side")]
def test_each_field(t : T?) {
    let base = OracleToken(kind = 1, spelling = "a", line = 1, col = 1)
    var kind = base
    kind.kind = 2
    var spelling = base
    spelling.spelling = "b"
    var line = base
    line.line = 2
    var col = base
    col.col = 2
    var bol = base
    bol.at_bol = true
    var space = base
    space.has_space = true
    let names = fixed_array("kind", "spelling", "at_bol", "has_space", "line", "col")
    for (name, other, expected in names, fixed_array(kind, spelling, bol, space, line, col), fixed_array(1, 1, 1, 1, 2, 2)) {
        var inscope shown : array<string>
        var inscope clang <- [base]
        var inscope ours <- [other]
        t |> equal(compare_tokens(clang, ours, 0, shown), expected, name)
    }
}

[test(description = "a token split in two costs its own differences and no more: the comparison resyncs on the position")]
def test_compare_resyncs(t : T?) {
    let clang <- [OracleToken(kind = 1, spelling = "::", line = 1, col = 1), OracleToken(kind = 2, spelling = "x", line = 1, col = 3),
                  OracleToken(kind = 2, spelling = "y", line = 2, col = 1)]
    let ours <- [OracleToken(kind = 3, spelling = ":", line = 1, col = 1), OracleToken(kind = 3, spelling = ":", line = 1, col = 2),
                 OracleToken(kind = 2, spelling = "x", line = 1, col = 3), OracleToken(kind = 2, spelling = "y", line = 2, col = 1)]
    var shown : array<string>
    t |> equal(compare_tokens(clang, ours, 5, shown), 2)
    t |> equal(length(shown), 2)
    t |> equal(shown[1], "#1: pp only 3 ':' 1:2")
}

[test(description = "only the first `show` differences are described, each as both sides' kind, spelling, place and flags")]
def test_show_cap(t : T?) {
    let clang <- [OracleToken(kind = 1, spelling = "a", line = 1, col = 1), OracleToken(kind = 1, spelling = "b", line = 1, col = 3)]
    let ours <- [OracleToken(kind = 1, spelling = "x", line = 1, col = 1, at_bol = true), OracleToken(kind = 1, spelling = "y", line = 1, col = 3)]
    var shown : array<string>
    t |> equal(compare_tokens(clang, ours, 1, shown), 2)
    t |> equal(length(shown), 1)
    t |> equal(shown[0], "#0: clang 1 'a' 1:1 | pp 1 'x' 1:1 bol")
}

[test(description = "the edge-case unit gives clang's tokens through the pp lexer, lexed raw and after clang -E", timeout = 1200)]
def test_edge_unit_against_clang(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let unit = "compare/pp/fixtures/edge_tokens.c"
    let work = path_join(test_temp_dir(), "pp_oracle")
    mkdir_rec(work)
    let preprocessed = path_join(work, "edge_tokens.c.i")
    for (raw in fixed_array(true, false)) {
        let r <- compare_unit(unit, work, flags, 5, raw)
        t |> equal(r.error, "", "raw {raw}")
        t |> success(r.clang_tokens > 150, "raw {raw}: {r.clang_tokens} tokens")
        t |> equal(r.diffs, 0, "raw {raw}: {r.shown}")
        t |> equal(fexist(preprocessed), !raw, "raw {raw}: {preprocessed}")
    }
}

[test(description = "a file opening with a byte order mark, lexed raw, gives clang's tokens and flags", timeout = 600)]
def test_bom_raw(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    let r <- compare_unit("compare/pp/fixtures/bom_tokens.c", test_temp_dir(), flags, 5, true)
    t |> equal(r.error, "")
    t |> equal(r.clang_tokens, 5)
    t |> equal(r.diffs, 0, "{r.shown}")
}

// the file `name` under `work` holding `bytes`, its path
def private unit_of(work, name : string; bytes : array<uint8>) : string {
    let path = path_join(work, name)
    fopen(path, "wb") $(f) {
        fwrite(f, bytes)
    }
    return path
}

[test(description = "the lexer's choices that follow clang give clang's tokens raw: a lone CR, a CR splice, NUL, an empty character constant, a backslash at the end and invalid UTF-8", timeout = 600)]
def test_clang_choices_raw(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    let work = path_join(test_temp_dir(), "pp_choices")
    mkdir_rec(work)
    let names = fixed_array("cr", "empty_char", "backslash_end", "utf8")
    let texts = fixed_array("a\rb\\\rc d\n", "'' x L''\n", "x \"ab\\",
                            "a \xed\xa0\x80 b \xe0\x80\x80 c \xf0\x80\x80\x80 d \xf4\x90\x80\x80 e\n")
    for (name, text in names, texts) {
        var inscope bytes <- [for (ch in text); uint8(ch)]
        let r <- compare_unit(unit_of(work, "{name}.c", bytes), work, flags, 5, true)
        t |> equal(r.error, "", name)
        t |> success(r.clang_tokens > 1, "{name}: {r.clang_tokens} tokens")
        t |> equal(r.diffs, 0, "{name}: {r.shown}")
    }
    let nul <- [uint8('a'), 0u8, uint8('b'), uint8('\n')]
    let r <- compare_unit(unit_of(work, "nul.c", nul), work, flags, 5, true)
    t |> equal("{r.error}{r.clang_tokens} {r.diffs}", "2 0", "{r.shown}")
}

// `text` as bytes, each `~` a NUL byte
def private with_nuls(text : string) : array<uint8> => <- [for (ch in text); ch == '~' ? 0u8 : uint8(ch)]

// a NUL byte in a string literal, a character constant, a comment, between tokens, inside a name, in
// a stringified argument and inside a literal it stringifies, and a 0x01 byte in a literal
let private NUL_CONTEXTS = ("char s[] = \"a~b\" \"~\";\nint c = '~';\nint d /* x~y */ = 1;\nint e = 1 ~ + 2;\nint f~g = 3;\n" +
                            "#define S(x) #x\nchar *t = S(~ a \"~\");\nchar *u = \"\x01~\x01\";\nint z;\n")

[test(description = "a NUL byte compares as the byte it is on both sides, past it too: clang's token dump is read as bytes and every spelling writes a NUL alike, so a unit with one in a literal, a comment, between tokens or in a name is clean against clang -E, PP.2's stream and the lexer's alike", timeout = 1200)]
def test_nul_bytes_compared(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp_nul")
    mkdir_rec(work)
    let unit = unit_of(work, "nul_contexts.c", with_nuls(NUL_CONTEXTS))
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.error, "")
    t |> equal(r.clang_tokens, 46)
    t |> equal(r.cls, Pp2Class.clean, "{r.shown}")
    let lexed <- compare_unit(unit, work, flags, 5)
    t |> equal("{lexed.error}{lexed.clang_tokens} {lexed.diffs}", "46 0", "{lexed.shown}")
    var inscope raw_bytes <- with_nuls("char s[] = \"a~b\" \"~\";\nint c = '~';\nint d /* x~y */ = 1;\nint e = 1 ~ + 2;\nint f~g = 3;\nchar *u = \"\x01~\x01\";\n")
    let raw <- compare_unit(unit_of(work, "nul_raw.c", raw_bytes), work, flags, 5, true)
    t |> equal("{raw.error}{raw.clang_tokens} {raw.diffs}", "37 0", "{raw.shown}")
    var dump : string
    var inscope clang : array<OracleToken>
    let rc = clang_output_tokens(path_join(work, "nul_contexts.c.i"), dump, clang)
    t |> equal(length(clang), 46, "clang's exit code {rc}: `f g` is no declaration, its tokens are dumped")
    t |> equal(clang[5].spelling, "\"a\x010b\"")
    t |> equal(clang[41].spelling, "\"\x011\x010\x011\"")
}

[test(description = "a name spelled with a UCN or a splice compares as clang spells it: PP.2's stream of such names is clean against clang -E's dump, the oracle spelling a name by its symbol, not its source bytes, a macro body's and an argument's too (clang 22 -E: probes fixup_b/t13)", timeout = 1200)]
def test_ucn_and_spliced_names_compared(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp_names")
    mkdir_rec(work)
    var inscope bytes <- [for (ch in "int caf\\u00e9 = 1;\nint ab\\\ncd = caf\\U000000e9;\nint \\u00e9x\\u00e9 = 2;\n"); uint8(ch)]
    let unit = unit_of(work, "names.c", bytes)
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.error, "")
    t |> equal(r.clang_tokens, 15)
    t |> equal(r.cls, Pp2Class.clean, "{r.shown}")
    var inscope body_bytes <- [for (ch in "#define N caf\\u00e9\n#define M ab\\\ncd\n#define ID(x) x\nint N = 1;\nint M = ID(caf\\u00e9);\nint ID(x\\u00e9) = 2;\n"); uint8(ch)]
    let body <- compare_unit_pp2(unit_of(work, "body_names.c", body_bytes), work, flags, setup.entries, setup.search, 5, true)
    t |> equal(body.error, "")
    t |> equal(body.clang_tokens, 15)
    t |> equal(body.cls, Pp2Class.clean, "{body.shown}")
}

[test(description = "a unit clang -E refuses is a clang failure, counted apart from the differences", timeout = 600)]
def test_clang_failure(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    let r <- compare_unit("compare/pp/fixtures/no_such_unit.c", test_temp_dir(), flags, 5)
    t |> success(starts_with(r.error, "clang -E: "), r.error)
    let units <- ["compare/pp/fixtures/no_such_unit.c", "compare/pp/fixtures/bom_tokens.c"]
    let none : array<ReferenceFailure>
    let totals = run_set("missing", units, test_temp_dir(), flags, none, 5, true)
    t |> equal(describe_totals("t", totals), "t: 5 tokens, 0 diffs, 0 reference failures (listed), 1 reference failures (unlisted), 0 listed units preprocessed")
}

[test(description = "the list of units the reference cannot preprocess: every line read with its reason, a unit matched by the end of its path")]
def test_reference_failures(t : T?) {
    let listed <- reference_failures(fread(REFERENCE_FAILURES))
    t |> equal(length(listed), 7)
    for (f in listed) {
        let corpus = starts_with(f.suffix, "gcc.c-torture/execute/") || starts_with(f.suffix, "chibicc/fetch/chibicc/")
        t |> success(corpus && ends_with(f.suffix, ".c"), f.suffix)
        t |> success(!empty(f.reason), f.suffix)
    }
    let one <- reference_failures("# a comment\n\nx/a.c\twhy\nno tab\n")
    t |> equal(length(one), 1)
    t |> equal(listed_reason(one, "/r/x/a.c"), "why")
    t |> equal(listed_reason(one, "x/a.c"), "why")
    t |> equal(listed_reason(one, "/r/xx/a.c"), "")
    t |> equal(listed_reason(one, "/r/x/a.cc"), "")
}

[test(description = "a set counts a listed reference failure apart from an unlisted one, and a listed unit the reference preprocessed as stale", timeout = 600)]
def test_listed_failures(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    let listed <- reference_failures("pp/fixtures/no_such_listed.c\tby decision\npp/fixtures/bom_tokens.c\tnot really\n")
    let units <- ["compare/pp/fixtures/no_such_listed.c", "compare/pp/fixtures/no_such_unit.c", "compare/pp/fixtures/bom_tokens.c"]
    let totals = run_set("listed", units, test_temp_dir(), flags, listed, 5)
    t |> equal(describe_totals("t", totals), "t: 5 tokens, 0 diffs, 1 reference failures (listed), 1 reference failures (unlisted), 1 listed units preprocessed")
}

[test(description = "the corpora: every header of the own set, the fetched single-exec suite and gcc-torture's execute folder")]
def test_corpus_units(t : T?) {
    let root = getcwd()
    var error : string
    let headers <- corpus_units(root, "frontend", error)
    t |> equal(error, "")
    t |> success(length(headers) > 10, "{length(headers)} headers")
    t |> equal(find_index_if(headers, $(u) => !ends_with(u, ".h")), -1)
    t |> success(find_index_if(headers, $(u) => ends_with(u, "/stdio.h")) >= 0)
    for (corpus in fixed_array("c-testsuite", "gcc-torture")) {
        error = ""
        var inscope suite <- corpus_units(root, corpus, error)
        if (!empty(error)) {
            to_log(LOG_INFO, "{error}: its corpus is not checked\n")
            continue
        }
        t |> success(length(suite) > 100, "{corpus}: {length(suite)} units")
        t |> equal(find_index_if(suite, $(u) => !ends_with(u, ".c")), -1, corpus)
    }
}

[test(description = "the command line's run: units compared raw or after clang -E, the exit code 0 only when no unit differs", timeout = 600)]
def test_run_oracle(t : T?) {
    let work = path_join(test_temp_dir(), "pp_run")
    mkdir_rec(work)
    let unit = unit_of(work, "directive.c", [for (ch in "#define X 1\nint y = X;\n"); uint8(ch)])
    var preprocessed = OracleArgs(work = work)
    preprocessed.units |> push(unit)
    t |> equal(run_oracle(preprocessed), 0)
    var raw = OracleArgs(work = work, raw = true)
    raw.units |> push(unit)
    t |> equal(run_oracle(raw), 1)
}

[test(description = "the #pragma and #ident lines of clang's -E output are counted, a blank after the # included, and no other line: a #pragma GCC warning or GCC error line is a diagnostic of PP.2's, not a ledger entry, its kind matched as a whole word")]
def test_pragma_lines(t : T?) {
    t |> equal(pragma_lines("int x;\n#pragma pack(1)\n  #  pragma weak w\n# 3 \"a.c\"\npragma;\n#ident \"v\"\nident;\n"), 3)
    t |> equal(pragma_lines("#pragma GCC warning \"w\"\n#pragma GCC error \"e\"\n#pragma GCC diagnostic push\n#pragma clang warning \"k\"\n"), 2)
    t |> equal(pragma_lines("#pragma GCC warningfoo\n#pragma GCC errors x\n#pragma GCC warning \"p\"\n#pragma GCC error\n"), 2)
}

[test(description = "a line a raw string of clang's -E output holds is no #pragma or #ident line, whatever it reads: the raw string's delimiter, encoding prefix and closing are read as clang prints them; an R ending an identifier, a quote in an ordinary literal and a raw string closed on its own line open none (clang 22 -E)")]
def test_pragma_lines_in_raw_strings(t : T?) {
    t |> equal(pragma_lines("int a;\nconst char *s = R\"x(\n#pragma inside\n  # ident \"no\"\n)x\";\n#pragma once_not\n#ident \"yes\"\n"), 2)
    t |> equal(pragma_lines("u8R\"(\n#pragma a\n)\" LR\"d(\n)\"\n#pragma b\n)d\"\n#pragma c\n"), 1)
    t |> equal(pragma_lines("R\"(a)\" fooR\"(\" '\\'' \"R\\\"(\"\n#pragma d\n"), 1)
    t |> equal(pragma_lines("s = \"a\\\"R\" (1);\n#pragma g\n"), 1)
    t |> equal(pragma_lines("x = R\"y(\n)x\"\n#pragma e\n)y\";\n#pragma f\n"), 1)
}

// clang-side tokens of `spellings`, a blank between them, each an identifier
def private clang_side(spellings : string) : array<OracleToken> =>
    <- [for (s in split(spellings, " ")); OracleToken(kind = int(PpTok.IDENTIFIER), spelling = s); where !empty(s)]

// PP.2-side tokens of `spellings`: a token ending in `!` names a macro PP.2 defined, one ending in
// `&` stands in a function-like macro's call, one ending in `?` in a group an undecided conditional chose
def private pp_side(spellings : string) : array<Pp2Token> {
    var toks : array<Pp2Token>
    for (s in split(spellings, " ")) {
        continue if (empty(s))
        let marked = ends_with(s, "!") || ends_with(s, "&") || ends_with(s, "?")
        toks |> push(Pp2Token(tok = OracleToken(kind = int(PpTok.IDENTIFIER), spelling = marked ? slice(s, 0, length(s) - 1) : s),
                              macro = ends_with(s, "!"), in_call = ends_with(s, "&"), undecided = ends_with(s, "?")))
    }
    return <- toks
}

// the differences of the two sides, classed: `<class> c<at>+<count> p<at>+<count>` each
def private classed(clang_spellings, pp_spellings : string; pp3_at : array<int>; undecided_at : array<int> = array<int>()) : string {
    let clang <- clang_side(clang_spellings)
    let ours <- pp_side(pp_spellings)
    var r = Pp2Result()
    r.pp3_at := pp3_at
    r.undecided_at := undecided_at
    var gave_up = false
    r.differences <- pp2_differences(clang, ours, 100, gave_up)
    let parts <- [for (d in r.differences); "{pp2_difference_class(r, d, clang, ours)} c{d.clang_at}+{d.clang_count} p{d.pp_at}+{d.pp_count}"]
    return join(parts, " | ")
}

[test(description = "the alignment reports every difference, not the first: a non-macro difference after a macro's is its own, a difference before every macro differs, an insertion is one run")]
def test_pp2_differences(t : T?) {
    let none <- array<int>()
    t |> equal(classed("a b c", "a b c", none), "")
    t |> equal(classed("a 1 b x c", "a M! b y c", none), "needs_pp3 c1+1 p1+1 | differs c3+1 p3+1")
    t |> equal(classed("x a 1", "y a M!", none), "differs c0+1 p0+1 | needs_pp3 c2+1 p2+1")
    t |> equal(classed("a b c d", "a d", none), "differs c1+2 p1+0")
    t |> equal(classed("a 1 2 3 b", "a F! ( x ) b", none), "needs_pp3 c1+3 p1+4")
    var gave_up = false
    let far <- pp2_differences(clang_side("a b c d"), pp_side("w x y z"), 1, gave_up)
    t |> success(gave_up)
    t |> equal(length(far), 1)
    t |> equal("{far[0].clang_at}+{far[0].clang_count} {far[0].pp_at}+{far[0].pp_count}", "0+4 0+4")
}

[test(description = "the comparison's verdict on two hand-made streams of the expansion oracle, ours with one perturbed token: the unit differs, its difference line is `clang [...] | pp [...]` at that token, and in a strict corpus it fails the run as a difference even when the known differences name it with that line; outside one, unlisted, it fails as a difference, and listed with that line it passes as known")]
def test_pp6_strict_difference_verdict(t : T?) {
    let clang <- clang_side("int a = b : : c ;")
    let ours <- pp_side("int a = b : x c ;")
    var r = Pp2Result(unit = "compare/pp/fixtures/pp6/perturbed.c", expanded = true)
    var gave_up = false
    r.differences <- pp2_differences(clang, ours, 100, gave_up)
    t |> equal(length(r.differences), 1)
    let pp_toks <- [for (o in ours); o.tok]
    r.shown |> reserve(length(r.differences))
    for (d in r.differences) {
        d.cls = pp2_difference_class(r, d, clang, ours)
        r.shown |> push("{d.cls} at pp #{d.pp_at}: clang [{oracle_spellings(clang, d.clang_at, d.clang_count)}] | pp [{oracle_spellings(pp_toks, d.pp_at, d.pp_count)}]")
    }
    r.cls = pp2_class(r)
    t |> equal(r.cls, Pp2Class.differs)
    let difference = pp6_difference(r)
    t |> equal(difference, "clang [:] | pp [x]")
    t |> equal(list_suffix(r.unit), "fixtures/pp6/perturbed.c")
    let lists <- Pp6Lists(known <- reference_failures("fixtures/pp6/perturbed.c\t{difference}\tthe cause; queue row 1\n"))
    var strict : Pp6Totals
    t |> equal(count_pp6(lists, r.unit, difference, Pp6Class.differs, true, strict), "{r.unit}: differs")
    t |> equal("{strict.differs} {strict.known} {pp6_exit_code(strict)}", "1 0 1")
    let none <- Pp6Lists()
    var unlisted : Pp6Totals
    t |> equal(count_pp6(none, r.unit, difference, Pp6Class.differs, false, unlisted), "{r.unit}: differs")
    t |> equal("{unlisted.differs} {pp6_exit_code(unlisted)}", "1 1")
    var known : Pp6Totals
    t |> equal(count_pp6(lists, r.unit, difference, Pp6Class.differs, false, known), "{r.unit}: differs (known): the cause; queue row 1")
    t |> equal("{known.known} {pp6_exit_code(known)}", "1 0")
}

[test(description = "the directive oracle's tokens are the same by kind, spelling and at_bol alone; line, column and space do not count")]
def test_same_pp2_token(t : T?) {
    let a = OracleToken(kind = 1, spelling = "a", at_bol = true)
    t |> success(same_pp2_token(a, OracleToken(kind = 1, spelling = "a", at_bol = true, line = 9, col = 9, has_space = true)))
    t |> success(!same_pp2_token(a, OracleToken(kind = 2, spelling = "a", at_bol = true)))
    t |> success(!same_pp2_token(a, OracleToken(kind = 1, spelling = "b", at_bol = true)))
    t |> success(!same_pp2_token(a, OracleToken(kind = 1, spelling = "a")))
}

[test(description = "a difference needs PP.3 for PP.2's macro, a builtin macro, a call's tokens or a place left to PP.3; else it differs")]
def test_pp2_difference_class(t : T?) {
    let none <- array<int>()
    t |> equal(classed("a b c", "a c", none), "differs c1+1 p1+0")
    t |> equal(classed("a x b", "a y b", none), "differs c1+1 p1+1")
    t |> equal(classed("a 1 b", "a N b", none), "differs c1+1 p1+1")
    t |> equal(classed("a h1 h2 b", "a b", [1]), "needs_pp3 c1+2 p1+0")
    t |> equal(classed("a 7 b", "a __LINE__ b", none), "needs_pp3 c1+1 p1+1")
    t |> equal(classed("s a + b ;", "s F! (& a& ,& b& )& ;", none), "needs_pp3 c1+0 p1+2 | needs_pp3 c2+1 p4+1 | needs_pp3 c4+0 p6+1")
    t |> equal(classed("s 2 * f ;", "s f! (& 2& )& ;", none), "needs_pp3 c1+2 p1+0 | needs_pp3 c4+0 p2+3")
    t |> equal(classed("s a + b ; x", "s F! (& a& ,& b& )& ; y", none), "needs_pp3 c1+0 p1+2 | needs_pp3 c2+1 p4+1 | needs_pp3 c4+0 p6+1 | differs c5+1 p8+1")
}

[test(description = "an undecided conditional explains only the groups it chose: a difference in them, or one spanning its line's place, needs PP.3, and a difference past its #endif still differs")]
def test_pp2_undecided_groups(t : T?) {
    let none <- array<int>()
    t |> equal(classed("a x b", "a y? b", none), "needs_pp3 c1+1 p1+1")
    t |> equal(classed("a x b", "a b", none, [1]), "needs_pp3 c1+1 p1+0")
    t |> equal(classed("a x b w", "a y? b z", none, [1]), "needs_pp3 c1+1 p1+1 | differs c3+1 p3+1")
    t |> equal(classed("a x b w", "a b z", none, [1]), "needs_pp3 c1+1 p1+0 | differs c3+1 p2+1")
}

[test(description = "an undecided line's place bounds what it explains: a difference wholly before it, the last token before it among them, and one past its group still differ; tokens clang alone has at the place need PP.3")]
def test_undecided_place_bounds_the_class(t : T?) {
    let none <- array<int>()
    t |> equal(classed("a x b c d e", "a y b c? d f", none, [3]), "differs c1+1 p1+1 | differs c5+1 p5+1")
    t |> equal(classed("a b c x d", "a b c d", none, [3]), "needs_pp3 c3+1 p3+0")
    t |> equal(classed("a x c", "a y c", none, [2]), "differs c1+1 p1+1")
    t |> equal(classed("a x b c", "a y b c", none), "differs c1+1 p1+1")
}

// a result whose differences are of `classes`
def private with_classes(classes : array<Pp2Class>) : Pp2Result {
    var r = Pp2Result()
    r.differences |> reserve(length(classes))
    for (cls in classes) {
        r.differences |> push(Pp2Difference(cls = cls))
    }
    return <- r
}

[test(description = "a unit's class is the latest its differences and places left over wait for; an error of the preprocessor's own, a difference that differs, or a pragma count PP.3 does not explain makes it differ")]
def test_pp2_class(t : T?) {
    t |> equal(pp2_class(with_classes(array<Pp2Class>())), Pp2Class.clean)
    t |> equal(pp2_class(with_classes([Pp2Class.needs_pp3, Pp2Class.needs_pp3])), Pp2Class.needs_pp3)
    t |> equal(pp2_class(with_classes([Pp2Class.needs_pp3, Pp2Class.differs])), Pp2Class.differs)
    var pp3 <- with_classes(array<Pp2Class>())
    pp3.pp3_at |> push(0)
    t |> equal(pp2_class(pp3), Pp2Class.needs_pp3)
    var own <- with_classes(array<Pp2Class>())
    own.errors |> push("1:2 invalid preprocessing directive")
    t |> equal(pp2_class(own), Pp2Class.differs)
    var pragmas <- with_classes(array<Pp2Class>())
    pragmas.clang_pragmas = 1
    t |> equal(pp2_class(pragmas), Pp2Class.differs)
    var expanded <- with_classes([Pp2Class.needs_pp3])
    expanded.clang_pragmas = 2
    expanded.pp_pragmas = 1
    t |> equal(pp2_class(expanded), Pp2Class.needs_pp3)
    expanded.pp_pragmas = 3
    t |> equal(pp2_class(expanded), Pp2Class.differs)
}

// `text` written to `name` under the test's temporary folder; its path
def private unit_file(name, text : string) : string {
    let dir = path_join(test_temp_dir(), "pp2_units")
    mkdir_rec(dir)
    return unit_of(dir, name, [for (ch in text); uint8(ch)])
}

[test(description = "PP.2's side of a unit marks its macro names and call tokens, takes the group its #if chooses, places what it left to PP.3, counts its pragma and pack entries, and keeps its errors")]
def test_pp2_tokens_bookkeeping(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let unit = unit_file("mixed.c", "#define M 1\n#define F(x) x\nint a;\nM;\nF((a), b) F c;\n#if X > 1\nint b;\n#else\nint e;\n#error inside\n#endif\nint c;\n#include NAME\n#pragma pack(1)\n#pragma weak w\n#warning w\n#bogus\n")
    var r = Pp2Result(unit = unit)
    let toks <- pp2_tokens(unit, setup.entries, setup.search, r)
    t |> equal(join([for (o in toks); "{o.tok.spelling}{o.macro ? "!" : ""}{o.in_call ? "&" : ""}"], " "),
               "int a ; M! ; F! (& (& a& )& ,& b& )& F! c ; int e ; int c ;")
    t |> equal(r.pp3_at |> length, 1)
    t |> equal(r.pp3_at[0], 22)
    t |> equal(r.pp_pragmas, 2)
    t |> equal(join(r.errors, " | "), "10:2 inside | 17:2 invalid preprocessing directive")
    let queries = unit_file("queries.c", "#if __has_builtin(__builtin_expect) && !__has_feature(nope)\nint q;\n#endif\n")
    var rq = Pp2Result(unit = queries)
    let query_toks <- pp2_tokens(queries, setup.entries, setup.search, rq)
    t |> equal(length(query_toks), 3)
    var rm = Pp2Result()
    let none <- pp2_tokens("compare/pp/fixtures/pp2/no_such_unit.c", setup.entries, setup.search, rm)
    t |> equal(length(none), 0)
    t |> equal(join(rm.errors, " | "), "cannot read compare/pp/fixtures/pp2/no_such_unit.c")
}

[test(description = "in PP.2's stream alone an #if naming a macro is undecided: a difference in the group it chose, and an error met there, wait for PP.3, so the unit needs PP.3; an error past its #endif, an evaluator's among them, stays the preprocessor's own", timeout = 1200)]
def test_pp2_macro_condition_needs_pp3(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp2_macro_if")
    mkdir_rec(work)
    let unit = unit_file("macro_if.c", "int z;\n#define N 2\n#if defined N && N > 1\nint a;\n#else\nint b;\n#error PP.2 alone takes this group\n#endif\n")
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5)
    t |> equal(r.error, "")
    t |> equal(join([for (p in r.undecided_at); "{p}"], " "), "3")
    t |> equal(join(r.errors, " | "), "")
    t |> equal(r.cls, Pp2Class.needs_pp3, "{r.shown}")
    let defined_only = unit_file("defined_only.c", "#define N 2\n#if defined N || defined(N)\nint a;\n#endif\n")
    let rd <- compare_unit_pp2(defined_only, work, flags, setup.entries, setup.search, 5)
    t |> equal(length(rd.undecided_at), 0)
    t |> equal(rd.cls, Pp2Class.clean, "{rd.shown}")
    let after = unit_file("after_endif.c", "#define N 2\n#if N > 1\nint a;\n#else\n#error explained\n#endif\n#if 1 +\n#endif\n#bogus\n")
    var ra = Pp2Result(unit = after)
    let after_toks <- pp2_tokens(after, setup.entries, setup.search, ra)
    t |> equal(length(after_toks), 0)
    t |> equal(join(ra.errors, " | "), "7:8 expected value in expression | 9:2 invalid preprocessing directive")
    t |> equal(pp2_class(ra), Pp2Class.differs)
}

[test(description = "an error met before an undecided conditional is the preprocessor's own though the same read reaches the conditional's line")]
def test_error_before_the_mark_in_the_same_read(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let unit = unit_file("error_before_mark.c", "#define N 1\n#error before\n#if N\n#endif\nint a;\n")
    var r = Pp2Result(unit = unit)
    let toks <- pp2_tokens(unit, setup.entries, setup.search, r)
    t |> equal(length(toks), 3)
    t |> equal(join([for (p in r.undecided_at); "{p}"], " "), "0")
    t |> equal(length(r.pp3_at), 0)
    t |> equal(join(r.errors, " | "), "2:2 before")
}

[test(description = "in an undecided group only an error is left to PP.3: a warning in the group PP.2 alone takes places nothing")]
def test_warning_in_undecided_group_places_nothing(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let unit = unit_file("warning_in_group.c", "#define N 1\n#if N\n#else\nint a;\n#warning inside\n#endif\nint b;\n")
    var r = Pp2Result(unit = unit)
    let toks <- pp2_tokens(unit, setup.entries, setup.search, r)
    t |> equal(length(toks), 6)
    t |> equal(join([for (p in r.undecided_at); "{p}"], " "), "0")
    t |> equal(length(r.pp3_at), 0)
    t |> equal(join(r.errors, " | "), "")
}

[test(description = "in PP.3's expanded stream an #if or #line naming a macro is read as clang reads it - a painted name stays a name worth 0 there - so nothing is undecided and an error in the group or past it stays the preprocessor's own")]
def test_pp3_stream_never_marked(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let unit = unit_file("pp3_macro_if.c", "#define N 1\n#define L 30\n#define P P\n#if N && !P\n#error taken\n#endif\n#line L\nint a;\n#error after\n")
    var r = Pp2Result(unit = unit, expanded = true)
    let toks <- pp2_tokens(unit, setup.entries, setup.search, r)
    t |> equal(length(toks), 3)
    t |> equal(length(r.undecided_at), 0)
    t |> equal(length(r.pp3_at), 0)
    t |> equal(join(r.errors, " | "), "5:2 taken | 9:2 after")
}

[test(description = "a corpus that is unknown or whose folder is missing, a suite not fetched among them, is an error, never an empty corpus")]
def test_corpus_units_errors(t : T?) {
    var error : string
    let root = path_join(test_temp_dir(), "empty_root")
    mkdir_rec(root)
    let suite <- corpus_units(root, "c-testsuite", error)
    t |> equal(length(suite), 0)
    t |> success(find(error, "corpus c-testsuite: ") >= 0 && find(error, "suites/c_testsuite/fetch.sh") >= 0, error)
    error = ""
    let torture <- corpus_units(root, "gcc-torture", error)
    t |> equal(length(torture), 0)
    t |> success(find(error, "corpus gcc-torture: ") >= 0 && find(error, "suites/gcc_torture/fetch.sh") >= 0, error)
    error = ""
    let own <- corpus_units(root, "frontend", error)
    t |> equal(length(own), 0)
    t |> success(starts_with(error, "corpus frontend: ") && ends_with(error, " is missing"), error)
    error = ""
    let unknown <- corpus_units(getcwd(), "nosuch", error)
    t |> equal(error, "unknown corpus 'nosuch': frontend, c-testsuite, gcc-torture, pp2, pp3 or pp4")
    error = ""
    let fixtures <- corpus_units(getcwd(), "pp2", error)
    t |> equal(error, "")
    t |> equal(length(fixtures), 5)
}

[test(description = "the directive fixtures give clang's -E token stream through PP.2: guards, pragma once, #line, nested #if 0, pragmas, #import and #ident", timeout = 1200)]
def test_pp2_fixtures_against_clang(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp2_oracle")
    mkdir_rec(work)
    let units <- corpus_units(getcwd(), "pp2", error)
    t |> equal(error, "")
    for (unit in units) {
        let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5)
        t |> equal(r.error, "", unit)
        t |> equal(r.cls, Pp2Class.clean, "{unit}: {r.shown} {r.errors}")
        t |> equal(length(r.differences), 0, unit)
        t |> success(r.clang_tokens > 2, unit)
    }
}

[test(description = "the directive oracle's set run counts each class, and each reference failure listed or unlisted as the lexer's run does", timeout = 1200)]
def test_run_set_pp2_counts(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp2_set")
    mkdir_rec(work)
    var units <- corpus_units(getcwd(), "pp2", error)
    units |> push(unit_file("pp3.c", "#define M 1\nint x = M;\n"))
    units |> push(unit_file("pp4.c", "#if 2 > 1\nint x;\n#endif\n"))
    units |> push(unit_file("rejected.c", "#bogus\nint x;\n"))
    units |> push("compare/pp/fixtures/pp2/no_such_unit.c")
    var inscope set <- oracle_units(units)
    set |> emplace(OracleUnit(path = unit_file("differs.c", "int a = 4 //**/ 2;\n"), flags <- ["-std=c89"]))
    let listed <- reference_failures("pp2_units/rejected.c\tby decision\n")
    let totals = run_set_pp2("t", set, work, flags, listed, setup.entries, setup.search, 0)
    t |> equal("{totals.units}", "6,1,1")
    t |> equal("{totals.oracle.listed} {totals.oracle.unlisted} {totals.oracle.stale}", "1 1 0")
}

[test(description = "run.das --pp2 runs the directive oracle: exit 0 over the clean fixture set and past a listed reference failure, 1 past an unlisted one, when a unit differs or a corpus is unknown", timeout = 1200)]
def test_run_pp2_command_line(t : T?) {
    let work = path_join(test_temp_dir(), "pp2_cli")
    var argv <- daslang_cmd(["dasCRuntime", "c_runtime", "fetch/dasFlex"])
    argv |> push_from(["compare/pp/run.das", "--", "--pp2", "--corpus", "pp2", "--work", work])
    var out : string
    let clean_rc = run_and_capture(argv, out, 600.0)
    t |> equal(clean_rc, 0, out)
    t |> success(find(out, "total (pp2): 5 clean, 0 need PP.3, 0 differ, 0 reference failures (listed), 0 reference failures (unlisted), 0 listed units preprocessed") >= 0, out)
    var missing := argv
    missing |> push("compare/pp/fixtures/pp2/no_such_unit.c")
    let missing_rc = run_and_capture(missing, out, 600.0)
    t |> equal(missing_rc, 1, out)
    t |> success(find(out, "0 differ, 0 reference failures (listed), 1 reference failures (unlisted)") >= 0, out)
    let torture = path_join(test_temp_dir(), "pp2_listed/gcc.c-torture/execute")
    mkdir_rec(torture)
    let listed_unit = path_join(torture, "loop-2f.c")
    fwrite(listed_unit, "#include <sys/mman.h>\nint x;\n")
    var listed := argv
    listed |> push(listed_unit)
    let listed_rc = run_and_capture(listed, out, 600.0)
    t |> equal(listed_rc, 0, out)
    t |> success(find(out, "0 differ, 1 reference failures (listed), 0 reference failures (unlisted)") >= 0, out)
    mkdir_rec(work)
    let differs_list = path_join(work, "differs.txt")
    fwrite(differs_list, "{unit_file("cli_differs.c", "int a = 4 //**/ 2;\n")} -std=c89\n")
    var differs := argv
    differs |> push_from(["--list", differs_list])
    let differs_rc = run_and_capture(differs, out, 600.0)
    t |> equal(differs_rc, 1, out)
    var unknown := argv
    unknown |> push_from(["--corpus", "nosuch"])
    let unknown_rc = run_and_capture(unknown, out, 600.0)
    t |> equal(unknown_rc, 1, out)
    t |> success(find(out, "unknown corpus 'nosuch'") >= 0, out)
}

[test(description = "through a symbolic link to a folder, `..` leads where the file system says, so PP.2 over fio reads the file clang reads", timeout = 1200)]
def test_pp2_symlinked_folder(t : T?) {
    let root = get_full_file_name(path_join(test_temp_dir(), "pp2_link"))
    mkdir_rec(path_join(root, "real/deep"))
    mkdir_rec(path_join(root, "inc"))
    let files <- [("real/deep/x.h", "#pragma once\n#include \"../y.h\"\n"), ("real/y.h", "int real_y;\n"), ("inc/y.h", "int inc_y;\n"),
                  ("main.c", "#include <l/x.h>\n#include \"real/deep/x.h\"\nint end_of_main;\n")]
    for (f in files) {
        fopen(path_join(root, f._0), "wb") $(h) {
            fwrite(h, f._1)
        }
    }
    let link = path_join(root, "inc/l")
    if (!stat(link).is_dir) {
        var out : string
        let ln_rc = run_and_capture(["ln", "-s", path_join(root, "real/deep"), link], out, 60.0)
        t |> equal(ln_rc, 0, out)
    }
    let main = path_join(root, "main.c")
    var pp : Preprocessor
    t |> success(pp_start(pp, new PpFioProvider(), main, array<string>(), [path_join(root, "inc")]))
    var ours : array<string>
    while (pp_next_token(pp)) {
        ours |> push(pp_token_spelling(pp))
    }
    t |> equal(join(ours, " "), "int real_y ; int end_of_main ;")
    var clang_out : string
    let clang_rc = run_and_capture([default_clang(), "-E", "-P", "-nostdinc", "-I", path_join(root, "inc"), main], clang_out, 300.0)
    t |> equal(clang_rc, 0, clang_out)
    t |> success(find(clang_out, "real_y") >= 0 && find(clang_out, "inc_y") < 0, clang_out)
}

[test(description = "a corpus list reads a unit a line, its path then its flags; blank lines are skipped")]
def test_list_units(t : T?) {
    let list = path_join(test_temp_dir(), "corpus.txt")
    fwrite(list, "/a/x.c -I/a -DN=1\n\n/b/y.t -x c\n")
    let units <- list_units(list)
    t |> equal(length(units), 2)
    t |> equal("{units[0].path} {join(units[0].flags, " ")}", "/a/x.c -I/a -DN=1")
    t |> equal("{units[1].path} {join(units[1].flags, " ")}", "/b/y.t -x c")
}

[test(description = "a unit's own flags reach both sides: -I before the include path, -D after the table, -x to clang; any other flag fails the unit", timeout = 1200)]
def test_pp3_unit_flags(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp3_flags")
    mkdir_rec(work)
    let inc = path_join(test_temp_dir(), "pp3_inc")
    mkdir_rec(inc)
    fwrite(path_join(inc, "own_header.h"), "int from_header = N;\n")
    let unit = unit_file("flags.c", "#include <own_header.h>\nint x = N + 1;\n")
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true, ["-I{inc}", "-DN=7", "-x", "c"])
    t |> equal(r.error, "")
    t |> equal(r.cls, Pp2Class.clean, "{r.shown} {r.errors}")
    t |> equal(r.clang_tokens, 12)
    let bad <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true, ["-O2"])
    t |> equal(bad.error, "unsupported unit flag -O2")
}

[test(description = "the expansion fixtures give clang's -E token stream through PP.3, each pragma at clang's place: the C11 examples, rescanning, GNU variadics, # and ##, the builtins, directive lines, _Pragma in arguments, #pragma pack lines clang's compile ignores and the edges clang settles", timeout = 1200)]
def test_pp3_fixtures_against_clang(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp3_oracle")
    mkdir_rec(work)
    let units <- corpus_units(getcwd(), "pp3", error)
    t |> equal(error, "")
    t |> equal(length(units), 10)
    for (unit in units) {
        let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true)
        t |> equal(r.error, "", unit)
        t |> equal(r.cls, Pp2Class.clean, "{unit}: {r.shown} {r.errors}")
        t |> success(r.clang_tokens > 10, unit)
    }
}

[test(description = "a # an expansion leaves at a line start of clang's -E output is a token, as it is in the output's text, never a directive of the token dump: the lexer oracle and the expansion oracle read it with clang's place, line start and space; a #pragma line clang prints is still no token", timeout = 1200)]
def test_hash_at_line_start_of_clang_output(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "hash_bol")
    mkdir_rec(work)
    let text = "#define E\n#define H #\nH include \"no_such_file\"\nint a;\nE # define X 1\nX;\n  E E # not_a_directive\n"
    let lexed = compare_unit(unit_file("hash_bol_lexer.c", text), work, flags, 5)
    t |> equal(lexed.error, "")
    t |> equal(lexed.diffs, 0, "{lexed.shown}")
    t |> equal(lexed.clang_tokens, 14)
    let unit = unit_file("hash_bol.c", "{text}#pragma foo\nx _Pragma(\"bar\") y\n")
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.error, "")
    t |> equal(r.cls, Pp2Class.clean, "{r.shown} {r.errors}")
    t |> equal(r.clang_tokens, 16)
    t |> equal(r.clang_pragmas, 2)
}

[test(description = "a line of clang's -E output is a directive to the token dump only where a # token starts it: a raw string's line that starts with # is the string's, a %: line is one like a # line, and only the words pragma and ident whole are the printer's lines; a # at column 1 past the first line, which no printer writes but text may hold, starts its line with a space as clang's dump reads it", timeout = 1200)]
def test_hash_line_is_a_hash_token(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "hash_tok")
    mkdir_rec(work)
    let text = "const char *s = R\"x(\n#not a directive\n  # nor this\n)x\";\n#define E\nE %: define Y 1\nY;\nE # identity x\nE # pragmatic y\n"
    let lexed = compare_unit(unit_file("hash_tok_lexer.c", text), work, flags, 5)
    t |> equal(lexed.error, "")
    t |> equal(lexed.diffs, 0, "{lexed.shown}")
    t |> equal(lexed.clang_tokens, 19)
    let r <- compare_unit_pp2(unit_file("hash_tok.c", text), work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.error, "")
    t |> equal(r.cls, Pp2Class.clean, "{r.shown} {r.errors}")
    t |> equal(r.clang_tokens, 19)
    t |> equal(r.clang_pragmas, 0)
    let col1 = path_join(work, "hash_col1.i")
    fwrite(col1, "a\n# b\nc\n#\n")
    var dump : string
    var clang : array<OracleToken>
    let rc = clang_output_tokens(col1, dump, clang)
    t |> equal(rc, 0, dump)
    var bytes : array<uint8>
    t |> success(pp_read_file(col1, bytes))
    let ours <- lexed_tokens(bytes)
    var shown : array<string>
    let diffs = compare_tokens(clang, ours, 5, shown)
    t |> equal(diffs, 0, "{shown}")
    t |> equal(length(clang), 5)
}

[test(description = "in PP.3's expanded stream no difference waits for PP.3: a name left as it is differs, where PP.2's stream would need PP.3")]
def test_pp3_no_needs_pp3(t : T?) {
    let clang <- [OracleToken(kind = int(PpTok.IDENTIFIER), spelling = "one"), OracleToken(kind = int(PpTok.SEMI), spelling = ";")]
    let ours <- [Pp2Token(tok = OracleToken(kind = int(PpTok.IDENTIFIER), spelling = "__LINE__")), Pp2Token(tok = OracleToken(kind = int(PpTok.SEMI), spelling = ";"))]
    let d = Pp2Difference(clang_at = 0, clang_count = 1, pp_at = 0, pp_count = 1)
    t |> equal(pp2_difference_class(Pp2Result(), d, clang, ours), Pp2Class.needs_pp3)
    t |> equal(pp2_difference_class(Pp2Result(expanded = true), d, clang, ours), Pp2Class.differs)
}

[test(description = "run_oracle --pp3 runs the expansion oracle: exit 0 over the fixture set; a corpus list that is missing, or an unlisted reference failure, is exit 1", timeout = 1200)]
def test_run_oracle_pp3(t : T?) {
    let work = path_join(test_temp_dir(), "pp3_run")
    var fixtures = OracleArgs(work = work, pp3 = true)
    fixtures.corpus |> push("pp3")
    t |> equal(run_oracle(fixtures), 0)
    var missing = OracleArgs(work = work, pp3 = true)
    missing.list |> push(path_join(test_temp_dir(), "no_such_list.txt"))
    t |> equal(run_oracle(missing), 1)
    var unlisted = OracleArgs(work = work, pp3 = true)
    unlisted.units |> push("compare/pp/fixtures/pp2/no_such_unit.c")
    t |> equal(run_oracle(unlisted), 1)
}

[test(description = "in PP.3's stream a macro defined in the group an #if chooses expands to that definition, through the call its name came from; a difference there is the preprocessor's own")]
def test_pp3_chosen_definition(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let unit = unit_file("chosen.c", "#define U int\nU a;\n#if 2 > 1\n#define T long\n#else\n#define T short\n#endif\n#define W T\nT x; W y; U z;\n")
    var r = Pp2Result(unit = unit, expanded = true)
    let toks <- pp2_tokens(unit, setup.entries, setup.search, r)
    t |> equal(join([for (o in toks); o.tok.spelling], " "), "int a ; long x ; long y ; int z ;")
    let clang <- [OracleToken(kind = int(PpTok.IDENTIFIER), spelling = "short")]
    let d = Pp2Difference(clang_at = 0, clang_count = 1, pp_at = 3, pp_count = 1)
    t |> equal(pp2_difference_class(r, d, clang, toks), Pp2Class.differs)
}

[test(description = "in PP.3's stream no token is marked a macro name, a painted name of a defined macro included")]
def test_pp3_no_macro_marks(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let unit = unit_file("painted.c", "#define AA BB\n#define BB AA\nAA ;\n")
    var r = Pp2Result(unit = unit, expanded = true)
    let toks <- pp2_tokens(unit, setup.entries, setup.search, r)
    t |> equal(join([for (o in toks); "{o.tok.spelling}{o.macro ? "?" : ""}"], " "), "AA ;")
}

[test(description = "a unit's -I is searched before the include path, on PP.3's side as clang searches it: a header of the same name there wins", timeout = 1200)]
def test_pp3_unit_include_first(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp3_order")
    mkdir_rec(work)
    let inc = path_join(test_temp_dir(), "pp3_shadow")
    mkdir_rec(inc)
    fwrite(path_join(inc, "stddef.h"), "int from_shadow;\n")
    let unit = unit_file("order.c", "#include <stddef.h>\nint x;\n")
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true, ["-I{inc}"])
    t |> equal(r.error, "")
    t |> equal(r.cls, Pp2Class.clean, "{r.shown} {r.errors}")
    t |> equal(r.clang_tokens, 6)
}

[test(description = "run.das --pp3 runs a corpus list and units through PP.3: each set's line and the total are headed pp3, and a listed fixture is clean; --pp4 runs the PP.4 fixtures clean under its own heading", timeout = 1200)]
def test_run_pp3_command_line(t : T?) {
    let work = path_join(test_temp_dir(), "pp3_cli")
    let list = path_join(test_temp_dir(), "pp3_list.txt")
    fwrite(list, "compare/pp/fixtures/pp3/gnu.c\n")
    var argv <- daslang_cmd(["dasCRuntime", "c_runtime", "fetch/dasFlex"])
    argv |> push_from(["compare/pp/run.das", "--", "--pp3", "--list", list, "--work", work, "compare/pp/fixtures/pp3/rescan.c"])
    var out : string
    let rc = run_and_capture(argv, out, 600.0)
    t |> equal(rc, 0, out)
    t |> success(find(out, "pp3_list.txt (pp3): 1 units, 1 clean,") >= 0, out)
    t |> success(find(out, "units (pp3): 1 units, 1 clean,") >= 0, out)
    t |> success(find(out, "total (pp3): 2 clean,") >= 0, out)
    var pp4 <- daslang_cmd(["dasCRuntime", "c_runtime", "fetch/dasFlex"])
    pp4 |> push_from(["compare/pp/run.das", "--", "--pp4", "--corpus", "pp4", "--work", work])
    let rc4 = run_and_capture(pp4, out, 600.0)
    t |> equal(rc4, 0, out)
    t |> success(find(out, "pp4 (pp4): ") >= 0 && find(out, "total (pp4): ") >= 0 && find(out, " 0 differ,") >= 0, out)
}

[test(description = "an error in the group an #if chooses, in PP.2's stream and in PP.3's, is the preprocessor's own; one in a skipped group is never met")]
def test_errors_in_chosen_groups(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let own = unit_file("chosen_own.c", "#if 2 > 1\n#error taken\n#else\n#error skipped\n#endif\n#error boom\nx\n")
    var r = Pp2Result(unit = own)
    pp2_tokens(own, setup.entries, setup.search, r)
    t |> equal(join(r.errors, " | "), "2:2 taken | 6:2 boom")
    let paste = unit_file("chosen_paste.c", "#if 2 > 1\n#define C(a,b) a##b\n#else\n#define C(a,b) a b\n#endif\nC(+,/) x\n")
    var rl = Pp2Result(unit = paste, expanded = true)
    pp2_tokens(paste, setup.entries, setup.search, rl)
    t |> equal(join(rl.errors, " | "), "6:1 pasting formed '+/', an invalid preprocessing token")
}

[test(description = "a bad byte, a UCN past 32 bits and an unterminated character constant in a skipped group are no error, as clang reads nothing there: the unit is clean against clang; outside one the UCN is an error of the preprocessor's own and the bad byte none, as clang's -E passes it through", timeout = 1200)]
def test_lexer_diag_in_skipped_group(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp_skipped_lexer")
    mkdir_rec(work)
    let skipped = unit_file("skipped_bad_byte.c", "int a;\n#if 0\nx \xff y \\u\{100000000\}\nchar c = 'ab\n#endif\nint b;\n")
    let r <- compare_unit_pp2(skipped, work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.error, "")
    t |> equal(join(r.errors, " | "), "")
    t |> equal(r.cls, Pp2Class.clean, "{r.shown}")
    let active = unit_file("active_bad_byte.c", "int a \xff \\u\{100000000\};\n")
    var ra = Pp2Result(unit = active, expanded = true)
    pp2_tokens(active, setup.entries, setup.search, ra)
    t |> equal(join(ra.errors, " | "), "1:10 hex escape sequence out of range")
    t |> equal(pp2_class(ra), Pp2Class.differs)
}

[test(description = "a byte that starts no UTF-8 character, and a character past ASCII no name takes, are passed through as clang -E passes them - between tokens, in a name, a pp-number, a prefixed literal, a call's argument kept, dropped or stringified - with no error of the preprocessor's own: the unit is clean against clang", timeout = 1200)]
def test_bad_bytes_pass_as_clang_e(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp_bad_bytes")
    mkdir_rec(work)
    let unit = unit_file("bad_bytes.c", ("#define I(x)\n#define ID(x) x\n#define S(x) #x\na \x80 b ab\x80cd 1\x80 2 \xc0\x80 \xed\xa0\x80 \xc2\n" +
                                         "L\"\x80\" u8\"\x80\" L'\x80' \"s\x80\" I(\x80) ID(\x80) S(a \x80 b)\n" +
                                         "I(\xc2\x80\xdf\xbf\xe0\xa0\x80\xed\x9f\xbf\xee\x80\x80\xf0\x90\x80\x80\xf4\x8f\xbf\xbf) \xc2\x80 a\xee\x80\x80b\n"))
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.error, "")
    t |> equal(join(r.errors, " | "), "")
    t |> success(r.clang_tokens > 20, "{r.clang_tokens} tokens")
    t |> equal(r.cls, Pp2Class.clean, "{r.shown}")
}

[test(description = "a bad byte on a directive's line is no error, as clang does not diagnose it there: the unit is clean against clang; an unterminated comment on a directive's line is one", timeout = 1200)]
def test_lexer_diag_on_directive_line(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp_directive_lexer")
    mkdir_rec(work)
    let unit = unit_file("directive_bad_byte.c", "#define X 1 \xff\n#pragma foo \xff\nint a;\n")
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.error, "")
    t |> equal(join(r.errors, " | "), "")
    t |> equal(r.cls, Pp2Class.clean, "{r.shown}")
    let unclosed = unit_file("directive_open_comment.c", "int a;\n#define Y /* open\n")
    var ro = Pp2Result(unit = unclosed, expanded = true)
    pp2_tokens(unclosed, setup.entries, setup.search, ro)
    t |> equal(join(ro.errors, " | "), "2:11 unterminated /* comment")
}

[test(description = "a lexer error in a group an undecided conditional chose is left to PP.3, as an undecided directive error is, not an error of the preprocessor's own; one after the #endif is; a bad byte is none in either, as clang's -E passes it through")]
def test_lexer_diag_in_undecided_group(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let unit = unit_file("undecided_bad_byte.c", "#define N 1\n#if N\n\\u\{100000000\} \xff a\n#endif\nint b;\n")
    var r = Pp2Result(unit = unit)
    pp2_tokens(unit, setup.entries, setup.search, r)
    t |> equal(join(r.errors, " | "), "")
    t |> equal(length(r.pp3_at), 1)
    let after = unit_file("decided_bad_byte.c", "#define N 1\n#if N\n#endif\n\\u\{100000000\} \xff\n")
    var ra = Pp2Result(unit = after)
    pp2_tokens(after, setup.entries, setup.search, ra)
    t |> equal(join(ra.errors, " | "), "4:2 hex escape sequence out of range")
}

[test(description = "#pragma GCC poison and GCC warning are no ledger entries, as clang's -E prints no poison line and PP.2 raises the warning: a unit with both, and a pragma kept, is clean against clang", timeout = 1200)]
def test_poison_and_gcc_warning_against_clang(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    t |> equal(error, "")
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp_poison")
    mkdir_rec(work)
    let unit = unit_file("poison_warning.c", "#define CAT(a,b) a##b\n#pragma GCC poison zap\n#pragma GCC warning \"careful\"\n#pragma weird x\nint CAT(za,q);\n")
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.error, "")
    t |> equal(join(r.errors, " | "), "")
    t |> equal(r.pp_pragmas, 1)
    t |> equal(r.cls, Pp2Class.clean, "{r.shown}")
    let used = unit_file("poison_used.c", "#pragma GCC poison zap\nint zap;\n")
    let ru <- compare_unit_pp2(used, work, flags, setup.entries, setup.search, 5, true)
    t |> success(starts_with(ru.error, "clang -E: "), ru.error)
    var ours = Pp2Result(unit = used, expanded = true)
    pp2_tokens(used, setup.entries, setup.search, ours)
    t |> equal(join(ours.errors, " | "), "2:5 attempt to use a poisoned identifier")
}

[test(description = "the place of a #pragma or #ident line of clang's output is the count of its tokens on the lines before it")]
def test_pragma_places(t : T?) {
    let clang <- [for (line in [1, 1, 3, 5]); OracleToken(kind = int(PpTok.IDENTIFIER), spelling = "a", line = line)]
    t |> equal(join([for (p in pragma_places("a a\n#pragma x\na\n#ident \"v\"\na\n#pragma y\n", clang)); "{p}"], " "), "2 3 4")
}

[test(description = "a unit whose streams are equal differs when a pragma stands at another place than clang's, though the counts agree")]
def test_pragma_place_class(t : T?) {
    var r <- with_classes(array<Pp2Class>())
    r.clang_pragmas = 2
    r.pp_pragmas = 2
    r.clang_pragma_at <- [0, 11]
    r.pp_pragma_at <- [0, 11]
    t |> equal(pp2_class(r), Pp2Class.clean)
    r.pp_pragma_at <- [0, 7]
    t |> equal(pp2_class(r), Pp2Class.differs)
    var moved <- with_classes([Pp2Class.needs_pp3])
    moved.clang_pragmas = 1
    moved.pp_pragmas = 1
    moved.clang_pragma_at <- [3]
    moved.pp_pragma_at <- [5]
    t |> equal(pp2_class(moved), Pp2Class.needs_pp3)
}

[test(description = "each committed feature-query table is what the pinned clang answers now under the dialect's dumper flags: a table edited by hand, or a clang bump, fails here", timeout = 1200)]
def test_feature_tables_match_clang(t : T?) {
    var error = ""
    let headers = has_env_variable("DAS_CLANG_INCLUDE") ? get_env_variable("DAS_CLANG_INCLUDE") : path_join(dir_name(dir_name(default_clang())), "include")
    let candidates <- feature_candidates(headers, error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "features")
    mkdir_rec(work)
    for (dialect in DIALECTS) {
        var inscope flags <- dialect_flags(dialect, error)
        let text = generate_features(dialect, flags, candidates, work, error)
        t |> equal(error, "")
        t |> success(text == fread(features_path(dialect)), "{features_path(dialect)} differs from the pinned clang's answers: regenerate it with `das compare/pp/run.das -- --features`")
        var table_error = ""
        let answers <- parse_features(text, dialect, table_error)
        t |> equal(table_error, "")
        t |> success(length(answers.answers) > 1000)
    }
    var bad = ""
    parse_features("__has_builtin x 1\n__has_builtin x 2\n", "t.defs", bad)
    t |> equal(bad, "t.defs:2: `__has_builtin x 2` is no entry `<query> <operand> <value>`, or repeats one")
    bad = ""
    parse_features("# c\n\n__has_builtin x\n", "t.defs", bad)
    t |> equal(bad, "t.defs:3: `__has_builtin x` is no entry `<query> <operand> <value>`, or repeats one")
    bad = ""
    read_features(path_join(work, "missing.defs"), bad)
    t |> equal(bad, "{path_join(work, "missing.defs")}: no such feature-query table")
}

[test(description = "the committed named-UCN table is what the generator makes of the Unicode data the `unicode:` line of VERSIONS.md pins: a table edited by hand, or a pin moved without regenerating, fails here; skipped where the data is not fetched")]
def test_ucn_names_match_unicode_data(t : T?) {
    let version = ucn_unicode_pin(fread("VERSIONS.md"))
    t |> success(!empty(version), "VERSIONS.md names no unicode pin")
    let folder = ucn_fetch_folder(version)
    if (!fexist(path_join(folder, "UnicodeData.txt")) || !fexist(path_join(folder, "NameAliases.txt"))) {
        t |> skip("no {folder}: scripts/fetch_unicode.sh")
        return
    }
    var error = ""
    let text = generate_ucn_names(fread(path_join(folder, "UnicodeData.txt")), fread(path_join(folder, "NameAliases.txt")), version, error)
    t |> equal(error, "")
    t |> success(text == fread(UCN_NAMES_PATH), "{UCN_NAMES_PATH} differs from the Unicode {version} data: regenerate it with `das compare/pp/run.das -- --ucn-names`")
}

// a UnicodeData.txt of a few rows: names, a control, a derived CJK range, Hangul's range, a family
// spelled by its own code points with a gap, and two names sharing more bytes than a prefix byte holds
let UCN_DATA_ROWS = ("0000;<control>;Cc;0;BN;;;;;N;NULL;;;;\n0041;LATIN CAPITAL LETTER A;Lu;0;L;;;;;N;;;;0061;\n" +
                     "00E9;LATIN SMALL LETTER E WITH ACUTE;Ll;0;L;0065 0301;;;;N;;;00C9;;00C9\n3400;<CJK Ideograph Extension A, First>;Lo;0;L;;;;;N;;;;;\n" +
                     "4DBF;<CJK Ideograph Extension A, Last>;Lo;0;L;;;;;N;;;;;\nAC00;<Hangul Syllable, First>;Lo;0;L;;;;;N;;;;;\n" +
                     "D7A3;<Hangul Syllable, Last>;Lo;0;L;;;;;N;;;;;\nE000;<Private Use, First>;Co;0;L;;;;;N;;;;;\nF8FF;<Private Use, Last>;Co;0;L;;;;;N;;;;;\n" +
                     "F900;CJK COMPATIBILITY IDEOGRAPH-F900;Lo;0;L;8C48;;;;N;;;;;\nF901;CJK COMPATIBILITY IDEOGRAPH-F901;Lo;0;L;66F4;;;;N;;;;;\n" +
                     "FA70;CJK COMPATIBILITY IDEOGRAPH-FA70;Lo;0;L;4E26;;;;N;;;;;\n" +
                     "10000;XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXA;Lo;0;L;;;;;N;;;;;\n" +
                     "10001;XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXB;Lo;0;L;;;;;N;;;;;\n")

// a NameAliases.txt of one alias of each kind
let UCN_ALIAS_ROWS = "# NameAliases\n\n01A2;LATIN CAPITAL LETTER GHA;correction\n0000;NULL;control\nFEFF;BOM;abbreviation\n0080;PADDING CHARACTER;figment\nFEFF;BYTE ORDER MARK;alternate\n"

[test(description = "--ucn-names' writer in a stand-in root: no unicode pin, a pinned folder missing either file and data the generator refuses each write nothing and return 1; the pinned files' table is written to frontend/pp_ucn_names.das and 0 returned")]
def test_write_ucn_names(t : T?) {
    let root = path_join(test_temp_dir(), "ucn_writer")
    let folder = path_join(root, ucn_fetch_folder("9.9.9"))
    let written = path_join(root, UCN_NAMES_PATH)
    mkdir_rec(folder)
    mkdir_rec(path_join(root, "frontend"))
    let unpinned = path_join(root, ucn_fetch_folder(""))
    fwrite(path_join(unpinned, "UnicodeData.txt"), UCN_DATA_ROWS)
    fwrite(path_join(unpinned, "NameAliases.txt"), UCN_ALIAS_ROWS)
    fwrite(path_join(root, "VERSIONS.md"), "lua: 5.4.8\n")
    t |> equal(write_ucn_names(root), 1)
    fwrite(path_join(root, "VERSIONS.md"), "unicode: 9.9.9 (a stand-in)\n")
    fwrite(path_join(folder, "NameAliases.txt"), UCN_ALIAS_ROWS)
    t |> equal(write_ucn_names(root), 1)
    fwrite(path_join(folder, "UnicodeData.txt"), UCN_DATA_ROWS)
    t |> success(remove(path_join(folder, "NameAliases.txt")), "NameAliases.txt not removed")
    t |> equal(write_ucn_names(root), 1)
    fwrite(path_join(folder, "NameAliases.txt"), "FEFF;BOM\n")
    t |> equal(write_ucn_names(root), 1)
    t |> success(!fexist(written), "a refused run wrote {written}")
    fwrite(path_join(folder, "NameAliases.txt"), UCN_ALIAS_ROWS)
    t |> equal(write_ucn_names(root), 0)
    var error = ""
    let text = generate_ucn_names(UCN_DATA_ROWS, UCN_ALIAS_ROWS, "9.9.9", error)
    t |> equal(error, "")
    t |> equal(fread(written), text)
}

[test(description = "the named-UCN generator: the explicit names and the correction, control and alternate aliases sorted and front-coded in one block - no abbreviation, no figment -, a shared prefix past the byte's reach held at its cap, the NR2 ranges and a family spelled by its own code points as derived ranges, Hangul's and the unnamed ranges none; the code points past ASCII of no letter, mark, number, punctuation, symbol, space or format category - a control, a private-use range, the unassigned - the escaped ranges; an unknown range, a repeated name or a malformed row an error")]
def test_ucn_names_generator(t : T?) {
    var error = ""
    let text = generate_ucn_names(UCN_DATA_ROWS, UCN_ALIAS_ROWS, "9.9.9", error)
    t |> equal(error, "")
    t |> success(text |> contains("let UCN_NAMES_UNICODE = \"9.9.9\"\n"), text)
    let first_block = ("    \"#BYTE ORDER MARK:FEFF,#LATIN CAPITAL LETTER A:41,8GHA:1A2,)SMALL LETTER E WITH ACUTE:E9,#NULL:0," +
                 "#XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXA:10000,[XXXXB:10001\"\n)")
    t |> success(text |> contains("let UCN_NAME_BLOCKS = fixed_array<string>(\n{first_block}"), text)
    t |> success(text |> contains("let UCN_DERIVED_PREFIXES = fixed_array<string>(\n    \"CJK UNIFIED IDEOGRAPH-\",\n    \"CJK COMPATIBILITY IDEOGRAPH-\",\n    \"CJK COMPATIBILITY IDEOGRAPH-\"\n)"), text)
    t |> success(text |> contains("let UCN_DERIVED_RANGES = fixed_array<uint2>(\n    uint2(0x3400u, 0x4DBFu),\n    uint2(0xF900u, 0xF901u),\n    uint2(0xFA70u, 0xFA70u)\n)"), text)
    t |> success(text |> contains(("let UCN_ESCAPED_RANGES = fixed_array<uint2>(\n    uint2(0x0080u, 0x00E8u),\n    uint2(0x00EAu, 0x33FFu),\n    uint2(0x4DC0u, 0xABFFu),\n" +
                                   "    uint2(0xD7A4u, 0xF8FFu),\n    uint2(0xF902u, 0xFA6Fu),\n    uint2(0xFA71u, 0xFFFFu),\n    uint2(0x10002u, 0x10FFFFu)\n)")), text)
    error = ""
    generate_ucn_names("13460;<Egyptian Hieroglyph, First>;Lo;;\n143FA;<Egyptian Hieroglyph, Last>;Lo;;\n", "", "9.9.9", error)
    t |> equal(error, "UnicodeData.txt: no name rule for the range <Egyptian Hieroglyph, Last>")
    error = ""
    generate_ucn_names("FEFF;BYTE ORDER MARK;Cf;;\n", "FEFF;BYTE ORDER MARK;alternate\n", "9.9.9", error)
    t |> equal(error, "the name BYTE ORDER MARK is given twice")
    error = ""
    generate_ucn_names("XYZ;NAME;Lo;;\n", "", "9.9.9", error)
    t |> equal(error, "UnicodeData.txt: `XYZ;NAME;Lo;;` is no `<code point>;<name>;...` row")
    error = ""
    generate_ucn_names(";NAME;Lo;;\n", "", "9.9.9", error)
    t |> equal(error, "UnicodeData.txt: `;NAME;Lo;;` is no `<code point>;<name>;...` row")
    error = ""
    generate_ucn_names("1000000;NAME;Lo;;\n", "", "9.9.9", error)
    t |> equal(error, "UnicodeData.txt: `1000000;NAME;Lo;;` is no `<code point>;<name>;...` row")
    error = ""
    generate_ucn_names("", "FEFF;BOM\n", "9.9.9", error)
    t |> equal(error, "NameAliases.txt: `FEFF;BOM` is no `<code point>;<alias>;<kind>` row")
    error = ""
    generate_ucn_names("4DBF;<CJK Ideograph Extension A, Last>;Lo;;\n", "", "9.9.9", error)
    t |> equal(error, "UnicodeData.txt: range row 4DBF <CJK Ideograph Extension A, Last> has no First before it")
}

[test(description = "a lexer error in the group an #else takes, or in the group a true #if takes, is an error of the preprocessor's own: the unit differs; one in the group the #if skips is none", timeout = 1200)]
def test_lexer_diag_live_inside_a_conditional(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let unit = unit_file("live_in_else.c", "#if 0\nint s \\u\{100000000\};\n#else\nint a \\u\{100000000\};\n#endif\n#if 1\nint b \\u\{100000000\};\n#endif\n")
    var r = Pp2Result(unit = unit, expanded = true)
    pp2_tokens(unit, setup.entries, setup.search, r)
    t |> equal(join(r.errors, " | "), "4:8 hex escape sequence out of range | 7:8 hex escape sequence out of range")
    t |> equal(pp2_class(r), Pp2Class.differs)
}

[test(description = "the record oracle's text normalization takes out only spellings: line splices, comments and runs of blanks become one blank, none at either end; tokens stay apart or joined as written")]
def test_pp5_normalized(t : T?) {
    t |> equal(pp5_normalized("  a\\\n+  b/* c */(x)\n\t"), "a+ b (x)")
    t |> equal(pp5_normalized("a/**/b"), "a b")
    t |> equal(pp5_normalized("ab"), "ab")
    t |> equal(pp5_normalized("a\\\r\n+b"), "a+b")
}

[test(description = "the record oracle's macro text: the record's #define agrees with Dumper A's when the only difference is a blank Dumper A writes at a line splice, at most one per splice; any other difference disagrees")]
def test_pp5_macro_text_agrees(t : T?) {
    t |> success(pp5_macro_text_agrees("#define G(x) a+x", "#define G(x) a+x", 0))
    t |> success(pp5_macro_text_agrees("#define G(x) a+x", "#define G(x) a +x", 1))
    t |> success(!pp5_macro_text_agrees("#define G(x) a+x", "#define G(x) a +x", 0))
    t |> success(!pp5_macro_text_agrees("#define G(x) a+x", "#define G(x) a + x", 1))
    t |> success(!pp5_macro_text_agrees("#define G(x) a +x", "#define G(x) a+x", 1))
    t |> success(!pp5_macro_text_agrees("#define G(x) a+x", "#define G(x) a+y", 1))
}

[test(description = "the record oracle fails a run that compared nothing - every unit refused by Dumper A or in error - as it fails one with a disagreement or an error")]
def test_pp5_exit_code(t : T?) {
    t |> equal(pp5_exit_code(Pp5Totals(units = 2, refused = 1)), 0)
    t |> equal(pp5_exit_code(Pp5Totals(units = 2, refused = 2)), 1)
    t |> equal(pp5_exit_code(Pp5Totals(units = 2, refused = 1, errors = 1)), 1)
    t |> equal(pp5_exit_code(Pp5Totals(units = 0)), 1)
    t |> equal(pp5_exit_code(Pp5Totals(units = 2, differing = 1)), 1)
}

[test(description = "Dumper A's macro fixture through the record oracle: every site Dumper A marks is a call of the record at the same outermost place with the same macro and argument texts, every argument copy a copy the record holds, every macros entry the record's - and the record marks more calls", timeout = 1200)]
def test_pp5_fixture(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let r <- compare_unit_pp5(OracleUnit(path = "converter/tests/fixtures/p9_fn_macros.c"), setup.entries, setup.search)
    t |> equal("{r.error}{r.refused}", "")
    t |> equal(join(r.shown, "\n"), "")
    t |> equal("sites {r.matched}/{r.sites} copies {r.copies_matched}/{r.copies} macros {r.macros_equal}/{r.macros}", "sites 50/50 copies 85/85 macros 26/26")
    t |> success(pp5_agrees(r))
    t |> success(r.candidates > r.marked && r.marked > 0, "{r.marked} of {r.candidates}")
    t |> equal(length(r.record_calls), r.candidates - r.marked)
    t |> equal(r.copies_stray, 0)
    t |> equal(length(r.record_copies), r.copies_record_only)
    t |> equal(join(r.known, "; "), "BIGGER uses[0] = 2, Dumper A -1; BIGGER uses[1] = 2, Dumper A -1")
    let copies <- compare_unit_pp5(OracleUnit(path = "compare/pp/fixtures/pp5/copies.c"), setup.entries, setup.search)
    t |> equal("{copies.error}{copies.refused}{join(copies.shown, "; ")}", "")
    t |> equal("sites {copies.matched}/{copies.sites} copies {copies.copies_matched}/{copies.copies} stray {copies.copies_stray}", "sites 3/3 copies 4/4 stray 0")
    let flagged <- compare_unit_pp5(OracleUnit(path = "converter/tests/fixtures/p9_fn_macros.c", flags <- ["-std=c99"]), setup.entries, setup.search)
    t |> equal(flagged.error, "unsupported unit flag -std=c99")
}

// the oracle's predefines plus `more`, which only the record reads: the two sides then read a
// different macro on purpose
def private record_setup(more : array<string>) : tuple<entries : array<string>; search : array<string>> {
    var error : string
    var setup <- pp2_setup(error)
    setup.entries |> push_from(more)
    return <- setup
}

[test(description = "the record oracle fails closed on a missing call and a missing macro: a site Dumper A marks that no call of the record is, and a Dumper A macro the record has no definition of, are shown and the unit disagrees", timeout = 1200)]
def test_pp5_record_missing_a_site(t : T?) {
    let setup <- record_setup(["REC"])
    let unit = unit_file("pp5_missing.c", "#ifdef REC\n#define W(x) (x)\n#endif\n#ifndef REC\n#define W(x) x\n#endif\nint f(int a) \{ return W(a); \}\n")
    let r <- compare_unit_pp5(OracleUnit(path = unit), setup.entries, setup.search)
    t |> equal("{r.error}{r.refused}", "")
    t |> equal("sites {r.matched}/{r.sites} macros {r.macros_equal}/{r.macros}", "sites 0/1 macros 0/1")
    let shown = join(r.shown, "\n")
    t |> success(find(shown, "no call of the record") >= 0, shown)
    t |> success(find(shown, "no definition of the record") >= 0, shown)
    t |> success(!pp5_agrees(r))
}

[test(description = "the record oracle fails closed on a missing copy: an argument copy Dumper A marks on a matched site that the record holds no token of is shown and the unit disagrees", timeout = 1200)]
def test_pp5_record_missing_a_copy(t : T?) {
    let setup <- record_setup(["BODY(x)=0"])
    let unit = unit_file("pp5_copyless.c", "#define W(x) BODY(x)\nint BODY(int);\nint g(int a) \{ return W(a); \}\n")
    let r <- compare_unit_pp5(OracleUnit(path = unit), setup.entries, setup.search)
    t |> equal("{r.error}{r.refused}", "")
    t |> equal("sites {r.matched}/{r.sites} copies {r.copies_matched}/{r.copies}", "sites 1/1 copies 0/1")
    let shown = join(r.shown, "\n")
    t |> success(find(shown, "the record has no token copied") >= 0, shown)
    t |> success(!pp5_agrees(r))
}

[test(description = "the record oracle's candidates leave out a directive line's calls; a definition over a line splice agrees with Dumper A's blank at the splice; a unit's -D flag reaches both sides (a unit that #errors without it is refused)", timeout = 1200)]
def test_pp5_candidates_splices_and_flags(t : T?) {
    var error : string
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let lines = unit_file("pp5_in_line.c", "#define W(x) x\n#if W(1)\n#endif\nint f(int a) \{ return W(a); \}\n")
    let r <- compare_unit_pp5(OracleUnit(path = lines), setup.entries, setup.search)
    t |> equal("{r.error}{r.refused}{join(r.shown, "; ")}", "")
    t |> equal("candidates {r.candidates} marked {r.marked} listed {length(r.record_calls)}", "candidates 1 marked 1 listed 0")
    let spliced = unit_file("pp5_spliced.c", "#define G(x) (x\\\n+1)\nint f(int v) \{ return G(v); \}\n")
    let s <- compare_unit_pp5(OracleUnit(path = spliced), setup.entries, setup.search)
    t |> equal("{s.error}{s.refused}{join(s.shown, "; ")}", "")
    t |> equal("macros {s.macros_equal}/{s.macros}", "macros 1/1")
    let flagged = unit_file("pp5_flagged.c", "#ifndef KNOB\n#error KNOB missing\n#endif\n#define W(x) x\nint f(int a) \{ return W(a); \}\n")
    let d <- compare_unit_pp5(OracleUnit(path = flagged, flags <- ["-DKNOB"]), setup.entries, setup.search)
    t |> equal("{d.error}{d.refused}{join(d.shown, "; ")}", "")
    t |> equal("sites {d.matched}/{d.sites}", "sites 1/1")
}

[test(description = "run.das --pp5 runs the record oracle: a unit that agrees exits 0 under the pp5 heading; a run whose every unit Dumper A refuses says it compared nothing and exits 1; the fixtures corpus holds Dumper A's macro fixture", timeout = 1200)]
def test_run_pp5_command_line(t : T?) {
    var argv <- daslang_cmd(["dasCRuntime", "c_runtime", "fetch/dasFlex"])
    argv |> push_from(["compare/pp/run.das", "--", "--pp5", "compare/pp/fixtures/pp5/copies.c"])
    var out : string
    let rc = run_and_capture(argv, out, 600.0)
    t |> equal(rc, 0, out)
    t |> success(find(out, "units (pp5): 1 units, 0 refused by Dumper A, 0 errors, 0 differ; sites 3/3") >= 0, out)
    var refused <- daslang_cmd(["dasCRuntime", "c_runtime", "fetch/dasFlex"])
    refused |> push_from(["compare/pp/run.das", "--", "--pp5", unit_file("pp5_refused.c", "int f( \{\n")])
    let rc_refused = run_and_capture(refused, out, 600.0)
    t |> equal(rc_refused, 1, out)
    t |> success(find(out, "1 units, 1 refused by Dumper A") >= 0 && find(out, "total (pp5): nothing compared") >= 0, out)
    var error : string
    let fixtures <- pp5_corpus_units(getcwd(), "fixtures", error)
    t |> equal(error, "")
    t |> success(has_value([for (u in fixtures); base_name(u)], "p9_fn_macros.c"), "{length(fixtures)} fixture units")
}

// the stray copies among the copies the handed-out token is in
def private stray_copies(var pp : Preprocessor) : int {
    var stray = 0
    pp_each_copy(pp, pp.tok.copy) $(call, k) {
        stray += pp5_stray_copy(pp, call, k) ? 1 : 0
    }
    return stray
}

[test(description = "a stray copy is a source token outside the stretch of the argument it is a copy of: a token of the argument is none; a source token after the call carrying the argument's copy is one, after an argument a directive splits too; a token of a macro body is none")]
def test_pp5_stray_copy(t : T?) {
    var mem = new PpMemoryProvider()
    mem->add("main.c", "#define W(x) x\n#define B(y) [y]\nW(a) b\nW(c\n#define N\nd) e B(f)\n")
    var pp : Preprocessor
    t |> success(pp_expand_start(pp, mem, "main.c", array<string>(), array<string>(), 1000000000l))
    t |> success(pp_next_token(pp) && pp_token_spelling(pp) == "a")
    t |> success(pp_is_copy_of(pp, pp.tok.copy, 0, 0))
    t |> equal(stray_copies(pp), 0)
    let copy_of_a = pp.tok.copy
    t |> success(pp_next_token(pp) && pp_token_spelling(pp) == "b")
    t |> equal(stray_copies(pp), 0)
    pp.tok.copy = copy_of_a
    t |> equal(stray_copies(pp), 1)
    t |> success(pp_next_token(pp) && pp_token_spelling(pp) == "c")
    let copy_of_c = pp.tok.copy
    t |> equal(stray_copies(pp), 0)
    t |> success(pp_next_token(pp) && pp_token_spelling(pp) == "d")
    t |> equal(stray_copies(pp), 0)
    t |> success(pp_next_token(pp) && pp_token_spelling(pp) == "e")
    pp.tok.copy = copy_of_c
    t |> equal(stray_copies(pp), 1)
    t |> success(pp_next_token(pp) && pp_token_spelling(pp) == "[")
    pp.tok.copy = copy_of_a
    t |> equal(stray_copies(pp), 0)
}

[test(description = "a unit clang refuses is refused alike only when the preprocessor's first error stands at clang's: no error, an error at another line, or no clang place is no refusal alike")]
def test_refused_alike(t : T?) {
    var r = Pp2Result(clang_refused = true, clang_error_at = "u.c:2")
    t |> success(!refused_alike(r))
    r.errors |> push("1:2 #line number out of range")
    r.pp_error_at = "u.c:1"
    t |> success(!refused_alike(r))
    r.pp_error_at = "u.c:2"
    t |> success(refused_alike(r))
    r.clang_error_at = ""
    t |> success(!refused_alike(r))
}

[test(description = "clang's first error place is the presumed file's base name and line of its first error or fatal error line; notes, warnings and include lines are skipped; none gives empty")]
def test_clang_error_place(t : T?) {
    let out = "In file included from a/w.c:1:\nsub/x.h:3:9: warning: w\nsub/x.h:7:2: error: bad\nx.c:9:1: error: later\n"
    t |> equal(clang_error_place(out), "x.h:7")
    t |> equal(clang_error_place("u.c:4:10: fatal error: 'h.h' file not found\n"), "u.c:4")
    t |> equal(clang_error_place("u.c:4:10: warning: only\n"), "")
}

[test(description = "the pragmas clang consumes are GCC system_header and GCC dependency, each as a whole word; any other pragma is counted: a unit with a GCC dependency and a weak pragma has one pragma on each side and is clean", timeout = 1200)]
def test_clang_consumes_pragma(t : T?) {
    t |> success(clang_consumes_pragma("GCC system_header"))
    t |> success(clang_consumes_pragma("GCC dependency \"x.c\" extra"))
    t |> success(!clang_consumes_pragma("GCC system_headers"))
    t |> success(!clang_consumes_pragma("GCC visibility push ( default )"))
    t |> success(!clang_consumes_pragma("once"))
    var error : string
    let flags <- preprocess_flags(error)
    let setup <- pp2_setup(error)
    let work = path_join(test_temp_dir(), "pp6_consumed")
    mkdir_rec(work)
    let r <- compare_unit_pp2(unit_file("pp6_consumed.c", "#pragma GCC dependency \"pp6_consumed.c\"\n#pragma weak x\nint x;\n"), work, flags,
                              setup.entries, setup.search, 5, true)
    t |> equal("{r.clang_pragmas} {r.pp_pragmas} {r.cls}", "1 1 clean", "{r.shown} {r.errors}")
}

[test(description = "a list line's suffix: a gcc unit from the testsuite root, another fetched one from the fetch root, a fixture from compare/pp; a known-difference entry splits into its pinned difference and its cause")]
def test_list_suffix(t : T?) {
    t |> equal(list_suffix("compare/pp/fetch/gcc/gcc/testsuite/gcc.dg/cpp/x.c"), "gcc.dg/cpp/x.c")
    t |> equal(list_suffix("compare/pp/fetch/mcpp/test-t/n_1.t"), "mcpp/test-t/n_1.t")
    t |> equal(list_suffix("compare/pp/fixtures/pp6/std/misc.c"), "fixtures/pp6/std/misc.c")
    t |> equal(list_suffix("other/u.c"), "other/u.c")
    let k = known_difference("clang [a] | pp [b]\tthe cause")
    t |> equal("{k.difference}|{k.cause}", "clang [a] | pp [b]|the cause")
}

[test(description = "the known differences fail closed and pin the difference: a unit that differs passes only listed with the run's difference and outside a strict corpus, listed with another it fails as changed, unlisted it differs; a listed unit that is clean or refused by both fails as stale; a refused unit prints both first errors; a difference or an unlisted reference failure fails the run")]
def test_count_pp6(t : T?) {
    let known_line = "clang [a] | pp [b]"
    let lists <- Pp6Lists(known <- reference_failures("# comment\ncpp/known.c\t{known_line}\ta cause; queue row 1\n"))
    var totals : Pp6Totals
    t |> equal(count_pp6(lists, "other.c", "", Pp6Class.clean, false, totals), "")
    t |> equal(count_pp6(lists, "x/cpp/known.c", known_line, Pp6Class.differs, false, totals), "x/cpp/known.c: differs (known): a cause; queue row 1")
    t |> equal(count_pp6(lists, "r.c", "clang refuses at r.c:1, pp at r.c:1: 1:2 stop", Pp6Class.refused, false, totals),
               "r.c: refused by both: clang refuses at r.c:1, pp at r.c:1: 1:2 stop")
    t |> equal("{totals.clean} {totals.refused} {totals.known} {pp6_exit_code(totals)}", "1 1 1 0")
    var stale : Pp6Totals
    t |> equal(count_pp6(lists, "a/cpp/known.c", "", Pp6Class.clean, false, stale),
               "a/cpp/known.c: listed as a known difference (a cause; queue row 1), clean: drop its line")
    t |> equal(count_pp6(lists, "x/cpp/known.c", "r", Pp6Class.refused, false, stale),
               "x/cpp/known.c: listed as a known difference (a cause; queue row 1), refused: drop its line")
    t |> equal("{stale.clean} {stale.refused} {stale.stale} {pp6_exit_code(stale)}", "1 1 2 1")
    var changed : Pp6Totals
    t |> equal(count_pp6(lists, "cpp/known.c", "clang [a] | pp [c]", Pp6Class.differs, false, changed),
               "cpp/known.c: differs, listed as a known difference with another one: {known_line}")
    t |> equal("{changed.changed} {pp6_exit_code(changed)}", "1 1")
    var unlisted : Pp6Totals
    t |> equal(count_pp6(lists, "new.c", "d", Pp6Class.differs, false, unlisted), "new.c: differs")
    t |> equal("{unlisted.differs} {pp6_exit_code(unlisted)}", "1 1")
    var strict : Pp6Totals
    t |> equal(count_pp6(lists, "x/cpp/known.c", known_line, Pp6Class.differs, true, strict), "x/cpp/known.c: differs")
    t |> equal(pp6_exit_code(strict), 1)
    var unlisted_ref : Pp6Totals
    unlisted_ref.oracle.unlisted = 1
    t |> equal(pp6_exit_code(unlisted_ref), 1)
    var missing : Pp6Totals
    missing.missing = 1
    t |> equal(pp6_exit_code(missing), 1)
}

[test(description = "the preprocessor's part of a difference line, the whole line: its first difference with clang's side, that it accepts what clang refuses with clang's first error place and text, where both first errors stand, its first error, or its pragma lines; a tab written \\t")]
def test_pp_answer(t : T?) {
    var r = Pp2Result(clang_pragmas = 0, pp_pragmas = 1)
    t |> equal(pp_answer(r), "pp: pragma lines 1, clang 0")
    r.errors |> push("5:7 bad")
    t |> equal(pp_answer(r), "pp error: 5:7 bad")
    r.shown |> push("differs at pp #1: clang [a\tb] | pp [b c]")
    t |> equal(pp_answer(r), "clang [a\tb] | pp [b c]")
    t |> equal(pp6_difference(r), "clang [a\\tb] | pp [b c]")
    r.clang_refused = true
    r.clang_error_at = "u.c:2"
    r.pp_error_at = "u.c:5"
    r.error = "clang -E: d/u.c:2:5: warning: w\nd/u.c:2:5: error: pasting formed 'x##', an invalid preprocessing token\nd/u.c:3:1: error: later\n"
    t |> equal(pp_answer(r), "clang refuses at u.c:2, pp at u.c:5: 5:7 bad")
    t |> equal(pp6_difference(r), "clang refuses at u.c:2, pp at u.c:5: 5:7 bad")
    delete r.errors
    t |> equal(pp_answer(r), "pp accepts what clang refuses at u.c:2: pasting formed 'x##', an invalid preprocessing token")
    r.error = "clang -E: d/u.c:1:10: fatal error: 'h.h' file not found\n"
    r.clang_error_at = "u.c:1"
    t |> equal(pp_answer(r), "pp accepts what clang refuses at u.c:1: 'h.h' file not found")
}

[test(description = "the oracle's own units against clang alone: impl_line.c (__LINE__ in a call over two lines) and impl_ucn.c (a named UCN in a name) read as clang; impl_colons.c (colons -E prints as `:::`) and impl_prefixes.c (a name beside a literal it prefixes in C++, printed as one literal) read as clang's own tokens; an invalid paste of a `##` run, which clang and the preprocessor both refuse at the same line, is refused alike, as is an #error; one refused elsewhere is not", timeout = 1200)]
def test_pp6_own_units(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    let setup <- pp2_setup(error)
    t |> equal(error, "")
    let work = path_join(test_temp_dir(), "pp6_own")
    mkdir_rec(work)
    let r <- compare_unit_pp2("compare/pp/fixtures/pp6/impl_line.c", work, flags, setup.entries, setup.search, 5, true)
    t |> equal(r.cls, Pp2Class.clean, "{r.shown} {r.errors}")
    let colons <- compare_unit_pp2("compare/pp/fixtures/pp6/impl_colons.c", work, flags, setup.entries, setup.search, 5, true)
    t |> equal(colons.cls, Pp2Class.clean, "{colons.error} {colons.shown} {colons.errors}")
    t |> equal("{colons.clang_tokens} {colons.pp_tokens}", "5 5")
    let prefixes <- compare_unit_pp2("compare/pp/fixtures/pp6/impl_prefixes.c", work, flags, setup.entries, setup.search, 5, true)
    t |> equal(prefixes.cls, Pp2Class.clean, "{prefixes.error} {prefixes.shown} {prefixes.errors}")
    t |> equal("{prefixes.clang_tokens} {prefixes.pp_tokens}", "14 14")
    let ucn <- compare_unit_pp2("compare/pp/fixtures/pp6/impl_ucn.c", work, flags, setup.entries, setup.search, 5, true)
    t |> equal(ucn.cls, Pp2Class.clean, "{ucn.shown} {ucn.errors}")
    let paste <- compare_unit_pp2(unit_file("pp6_paste.c", "#define cat(x,y) x##########y\nint abcd;\nint *p = &cat(ab,cd);\n"), work, flags,
                                  setup.entries, setup.search, 5, true)
    t |> success(paste.clang_refused && !empty(paste.errors), "{paste.error} {paste.errors}")
    t |> equal("{paste.clang_error_at} {paste.pp_error_at}", "pp6_paste.c:3 pp6_paste.c:3")
    t |> success(refused_alike(paste))
    let stop <- compare_unit_pp2(unit_file("pp6_stop.c", "int x;\n#error stop\n"), work, flags, setup.entries, setup.search, 5, true)
    t |> success(stop.clang_refused && !empty(stop.errors), "{stop.error} {stop.errors}")
    t |> equal("{stop.clang_error_at} {stop.pp_error_at}", "pp6_stop.c:2 pp6_stop.c:2")
    t |> success(refused_alike(stop))
    let elsewhere <- compare_unit_pp2(unit_file("pp6_elsewhere.c", "char *s = R\"a b(x)a b\";\n#define F(...) __VA_OPT__ x\nint y = F(1);\n"), work, flags,
                                      setup.entries, setup.search, 5, true, ["-std=c99"])
    t |> success(elsewhere.clang_refused && !empty(elsewhere.errors), "{elsewhere.error} {elsewhere.errors}")
    t |> success(!refused_alike(elsewhere), "{elsewhere.clang_error_at} {elsewhere.pp_error_at}")
}

[test(description = "-std goes to clang alone and -include makes both sides read a wrapper that includes the file first; the unit through the wrapper compares clean", timeout = 1200)]
def test_forced_include(t : T?) {
    let own = split_unit_flags(["-std=c11", "-include", "cfg.h", "-Iinc", "-DN=2"])
    t |> equal(own.error, "")
    t |> equal("{join(own.clang, " ")}|{join(own.includes, " ")}|{join(own.search, " ")}|{join(own.entries, " ")}", "-std=c11 -Iinc -DN=2|cfg.h|inc|N=2")
    var error : string
    let flags <- preprocess_flags(error)
    let setup <- pp2_setup(error)
    let inc = path_join(test_temp_dir(), "pp6_inc")
    mkdir_rec(inc)
    fwrite(path_join(inc, "cfg.h"), "#define FROM_CFG 42\n")
    let unit = unit_file("pp6_forced.c", "int x = FROM_CFG + __INCLUDE_LEVEL__;\n")
    let work = path_join(test_temp_dir(), "pp6_forced")
    mkdir_rec(work)
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true, ["-include", "cfg.h", "-I{inc}", "-std=c11"])
    t |> equal(r.error, "")
    t |> success(ends_with(r.read, "pp6_forced.c.include.c"), r.read)
    t |> equal(r.cls, Pp2Class.clean, "{r.shown} {r.errors}")
    t |> equal(r.clang_tokens, 7)
}

[test(description = "the corpora and sets: the fast set's names, its fixture lists among them, the full set adding the programs and every other committed list in name order, a list corpus not strict, a named one strict; an unknown or missing corpus, a list with no unit, a list unit whose file or include folder is missing are errors")]
def test_pp6_corpora(t : T?) {
    t |> equal(join(pp6_set(false), " "),
               "frontend pp2 pp3 pp4 c-testsuite compare/pp/corpus/pp6.txt compare/pp/corpus/std.txt compare/pp/corpus/hideset.txt compare/pp/corpus/hideset2.txt compare/pp/corpus/pragma_operands.txt")
    let full <- pp6_set(true)
    t |> equal(join([for (i in range(10, 15)); full[i]], " "), "gcc-torture lua doom chibicc projects")
    t |> success(length(full) > 15 && full[15] == "compare/pp/corpus/gcc_dg_cpp.txt", join(full, " "))
    t |> equal(length([for (n in full); n; where n == "compare/pp/corpus/std.txt"]), 1)
    var error : string
    let hs <- pp6_corpus(getcwd(), "compare/pp/corpus/hideset.txt", error)
    t |> equal(error, "")
    t |> success(!hs.strict && length(hs.units) == 12 && hs.name == "hideset.txt")
    let pp4 <- pp6_corpus(getcwd(), "pp4", error)
    t |> success(pp4.strict && length(pp4.units) == 4)
    let missing <- pp6_corpus(getcwd(), "compare/pp/corpus/nosuch.txt", error)
    t |> equal(error, "corpus list compare/pp/corpus/nosuch.txt is missing")
    error = ""
    let unknown <- pp6_corpus(getcwd(), "nosuch", error)
    t |> success(starts_with(error, "unknown corpus 'nosuch'"), error)
    let dir = path_join(test_temp_dir(), "pp6_lists")
    mkdir_rec(dir)
    let empty_list = path_join(dir, "empty.txt")
    fwrite(empty_list, "\n")
    error = ""
    let none <- pp6_corpus(getcwd(), empty_list, error)
    t |> equal(error, "corpus list {empty_list} names no unit")
    let absent = path_join(dir, "absent.txt")
    fwrite(absent, "compare/pp/fixtures/pp6/impl_line.c\ncompare/pp/fetch_absent/mcpp/test-t/n_1.t\n")
    error = ""
    let gone <- pp6_corpus(getcwd(), absent, error)
    t |> success(starts_with(error, "corpus list {absent}: unit compare/pp/fetch_absent/mcpp/test-t/n_1.t is missing"), error)
    let no_dir = path_join(dir, "no_dir.txt")
    fwrite(no_dir, "compare/pp/fixtures/pp6/impl_line.c -Icompare/pp/fetch_absent/inc\n")
    error = ""
    let gone_dir <- pp6_corpus(getcwd(), no_dir, error)
    t |> success(find(error, "include folder compare/pp/fetch_absent/inc is missing") >= 0, error)
}

[test(description = "run.das --pp6: exit 0 over the fixtures, every one clean; a unit refused alike prints both first errors; exit 1 on a difference no list names, printed with the known-difference line that would pin it, on a unit listed with another difference, on a refusal at another line than clang's, on a missing unit or an empty list (never refused by both), on a unit of a strict corpus clang refuses even when the known differences name it, and on an unknown corpus", timeout = 1200)]
def test_run_pp6_command_line(t : T?) {
    let work = path_join(test_temp_dir(), "pp6_cli")
    var argv <- daslang_cmd(["dasCRuntime", "c_runtime", "fetch/dasFlex"])
    argv |> push_from(["compare/pp/run.das", "--", "--pp6", "--work", work])
    var out : string
    var fixtures := argv
    fixtures |> push_from(["--corpus", "pp4", "--corpus", "compare/pp/corpus/pp6.txt"])
    let fixtures_rc = run_and_capture(fixtures, out, 600.0)
    t |> equal(fixtures_rc, 0, out)
    t |> success(find(out, "total (pp6): 7 clean, 0 refused by both, 0 known differences, 0 listed with another difference, 0 differ") >= 0, out)
    let dir = path_join(test_temp_dir(), "pp6_cli_units")
    let list = path_join(test_temp_dir(), "pp6_list.txt")
    fwrite(list, "{unit_file("pp6_cli_stop.c", "int x;\n#error stop\n")}\n")
    var refused := argv
    refused |> push_from(["--list", list])
    let refused_rc = run_and_capture(refused, out, 600.0)
    t |> equal(refused_rc, 0, out)
    t |> success(find(out, "pp6_cli_stop.c: refused by both: clang refuses at pp6_cli_stop.c:2, pp at pp6_cli_stop.c:2: 2:2 ") >= 0, out)
    let elsewhere = path_join(test_temp_dir(), "pp6_elsewhere.txt")
    fwrite(elsewhere, "{unit_file("pp6_cli_line.c", "char *s = R\"a b(x)a b\";\n#define F(...) __VA_OPT__ x\nint y = F(1);\n")} -std=c99\n")
    var other_line := argv
    other_line |> push_from(["--list", elsewhere])
    let other_rc = run_and_capture(other_line, out, 600.0)
    t |> equal(other_rc, 1, out)
    t |> success(find(out, "pp6_cli_line.c: differs") >= 0 && find(out, "0 refused by both") >= 0, out)
    let fake_dir = path_join(dir, "fake/c-c++-common/cpp")
    mkdir_rec(fake_dir)
    let fake = path_join(fake_dir, "pr58844-1.c")
    fwrite(fake, "int z = 2 //* x */ 1;\n")
    let fake_list = path_join(test_temp_dir(), "pp6_fake.txt")
    fwrite(fake_list, "{fake} -std=c89\n")
    let fake_known = file_at("pp6_fake/known.txt", "c-c++-common/cpp/pr58844-1.c\tpp accepts what clang refuses at pr58844-1.c:6: pasting formed 'x##', an invalid preprocessing token\tqueue row 1\n")
    var changed := argv
    changed |> push_from(["--known-differences", fake_known, "--list", fake_list])
    let changed_rc = run_and_capture(changed, out, 600.0)
    t |> equal(changed_rc, 1, out)
    t |> success(find(out, "pr58844-1.c: differs, listed as a known difference with another one: pp accepts what clang refuses at pr58844-1.c:6: pasting formed 'x##', an invalid preprocessing token") >= 0, out)
    t |> success(find(out, "    known difference: {list_suffix(fake)}\t") >= 0, out)
    let absent = path_join(test_temp_dir(), "pp6_absent.txt")
    fwrite(absent, "compare/pp/fetch_absent/mcpp/test-t/n_1.t\n")
    var missing := argv
    missing |> push_from(["--list", absent])
    let missing_rc = run_and_capture(missing, out, 600.0)
    t |> equal(missing_rc, 1, out)
    t |> success(find(out, "unit compare/pp/fetch_absent/mcpp/test-t/n_1.t is missing") >= 0 && find(out, "refused by both") < 0, out)
    let empty_list = path_join(test_temp_dir(), "pp6_empty.txt")
    fwrite(empty_list, "")
    var none := argv
    none |> push_from(["--list", empty_list])
    let none_rc = run_and_capture(none, out, 600.0)
    t |> equal(none_rc, 1, out)
    t |> success(find(out, "names no unit") >= 0, out)
    let strict_unit = unit_file("pp6_cli_strict.c", "#define A x######x\nint A = 1;\n")
    let strict_known = file_at("pp6_cli_strict/known.txt", "pp6_cli_strict.c\tpp accepts what clang refuses at pp6_cli_strict.c:2: pasting formed 'x##', an invalid preprocessing token\tqueue row 1\n")
    var strict := argv
    strict |> push_from(["--known-differences", strict_known, strict_unit])
    let strict_rc = run_and_capture(strict, out, 600.0)
    t |> equal(strict_rc, 1, out)
    t |> success(find(out, "pp6_cli_strict.c: reference failure (unlisted)") >= 0 && find(out, "differs (known)") < 0, out)
    let unlisted_unit = unit_file("pp6_cli_c89.c", "int z = 2 //* x */ 1;\n")
    let unlisted_list = path_join(test_temp_dir(), "pp6_unlisted.txt")
    fwrite(unlisted_list, "{unlisted_unit} -std=c89\n")
    var unlisted := argv
    unlisted |> push_from(["--list", unlisted_list])
    let unlisted_rc = run_and_capture(unlisted, out, 600.0)
    t |> equal(unlisted_rc, 1, out)
    t |> success(find(out, "pp6_cli_c89.c: differs\n") >= 0 && find(out, "1 differ,") >= 0, out)
    t |> success(find(out, "    known difference: {list_suffix(unlisted_unit)}\tclang [/ 1 ;] | pp []\t") >= 0, out)
    var unknown := argv
    unknown |> push_from(["--corpus", "nosuch"])
    let unknown_rc = run_and_capture(unknown, out, 600.0)
    t |> equal(unknown_rc, 1, out)
}

// `text` written at `relative` under the test's temporary folder, its folders made; its path
def private file_at(relative, text : string) : string {
    let path = path_join(test_temp_dir(), relative)
    mkdir_rec(dir_name(path))
    fwrite(path, text)
    return path
}

// run.das -- --pp6 --work <w> and `more` under the environment overrides `env`; the exit code, the output in `out`
def private run_pp6_cli(more : array<string>; env : array<string>; var out : string&) : int {
    var argv <- daslang_cmd(["dasCRuntime", "c_runtime", "fetch/dasFlex"])
    argv |> push_from(["compare/pp/run.das", "--", "--pp6", "--work", path_join(test_temp_dir(), "pp6_runs")], more)
    return run_and_capture(argv, "", env, out, 600.0)
}

// the lines of `out` that are not daslang's log lines
def private printed(out : string) : array<string> => <- [for (l in split(out, "\n")); l; where !empty(l) && !starts_with(l, "[")]

[test(description = "--print-corpora names the fast set's corpora, and the full set's named corpora then every other committed list, exit 0; with no set it names nothing and exits 1, so preflight's gates never loop over an empty set", timeout = 1200)]
def test_pp6_print_corpora_cli(t : T?) {
    var out : string
    let rc1 = run_pp6_cli(["--fast", "--print-corpora"], array<string>(), out)
    t |> equal(rc1, 0, out)
    t |> equal(join(printed(out), " "), join(pp6_set(false), " "))
    t |> equal(length(printed(out)), 10, out)
    let rc2 = run_pp6_cli(["--full", "--print-corpora"], array<string>(), out)
    t |> equal(rc2, 0, out)
    t |> equal(join(printed(out), " "), join(pp6_set(true), " "))
    t |> equal(length(printed(out)), 10 + 5 + 8, out)
    let rc3 = run_pp6_cli(["--print-corpora"], array<string>(), out)
    t |> equal(rc3, 1, out)
}

[test(description = "a unit a known-differences line names with the run's difference line alone passes as known in a corpus list, its cause printed, and the gate's filter keeps that line in a green log; it differs as a unit of a strict corpus: the list never excuses a suite or project unit", timeout = 1200)]
def test_pp6_known_difference_not_in_strict(t : T?) {
    var out : string
    let c89 = clang_shim("pp6_c89_shim", "exec \"{default_clang()}\" \"$@\" -std=c89")
    let env <- ["PATH_TO_LIBCLANG={c89}"]
    let unit = file_at("pp6_known/cpp/c89_comment.c", "int z = 2 //* x */ 1;\n")
    let list = file_at("pp6_known/list.txt", "{unit}\n")
    let known = file_at("pp6_known/known.txt", "cpp/c89_comment.c\tclang [/ 1 ;] | pp []\tclang reads C89 here; queue row 1\n")
    let rc4 = run_pp6_cli(["--known-differences", known, "--list", list], env, out)
    t |> equal(rc4, 0, out)
    t |> success(find(out, "c89_comment.c: differs (known): clang reads C89 here; queue row 1") >= 0, out)
    let kept <- gate_kept(out)
    t |> equal(length(kept), 3, join(kept, "\n"))
    t |> equal(empty(kept) ? "" : kept[0], "{unit}: differs (known): clang reads C89 here; queue row 1", join(kept, "\n"))
    t |> success(length(kept) == 3 && starts_with(kept[1], "list.txt (pp6): 1 units, 0 clean, 0 refused by both, 1 known differences,")
                 && starts_with(kept[2], "total (pp6): 0 clean, 0 refused by both, 1 known differences,"), join(kept, "\n"))
    let rc5 = run_pp6_cli(["--known-differences", known, unit], env, out)
    t |> equal(rc5, 1, out)
    t |> success(find(out, "c89_comment.c: differs\n") >= 0 && find(out, "1 differ,") >= 0, out)
}

// a folder whose `bin/clang` is the shell script `script`, for PATH_TO_LIBCLANG
def private clang_shim(name, script : string) : string {
    let shim = path_join(test_temp_dir(), name)
    let clang = file_at("{name}/bin/clang", "#!/bin/sh\n{script}\n")
    var out : string
    run_and_capture(["chmod", "+x", clang], out)
    return shim
}

// a PATH_TO_LIBCLANG folder whose clang is the pinned one with the dumper's -w taken out and
// -Werror=#warnings added, so a #warning the preprocessor only warns at is clang's error
def private werror_shim(name : string) : string => clang_shim(name, "for a in \"$@\"; do shift; [ \"$a\" = -w ] || set -- \"$@\" \"$a\"; done\nexec \"{default_clang()}\" \"$@\" -Werror=#warnings")

// the lines of the run's output `out` that scripts/preflight.sh's pp_oracle_run prints for a green
// corpus, through the gate's own `grep -E` pattern read from the script
def private gate_kept(out : string) : array<string> {
    var pattern : string
    for (line in split(fread("scripts/preflight.sh"), "\n")) {
        let at = find(line, "grep -E '")
        if (at >= 0 && find(line, "pp6") >= 0) {
            let rest = slice(line, at + 9)
            pattern = slice(rest, 0, find(rest, "'"))
        }
    }
    var kept : string
    run_and_capture(["bash", "-c", "printf '%s\\n' \"$1\" | grep -E \"$2\"", "_", out, pattern], kept)
    return <- [for (l in split(kept, "\n")); l; where !empty(l)]
}

[test(description = "the pragma-operand units: a pragma clang's -E prints unexpanded (pack, STDC) keeps its operands as written, so no _Pragma, push_macro or poison among them acts; message expands, its inner pragma's line printed first; a diagnostic pragma that does not act prints no line; the six clang -E refuses are refused by both at clang's line", timeout = 1200)]
def test_pp6_pragma_operand_units(t : T?) {
    var out : string
    let rc = run_pp6_cli(["--list", "compare/pp/corpus/pragma_operands.txt"], array<string>(), out)
    t |> equal(rc, 0, out)
    t |> success(find(out, "pragma_operands.txt (pp6): 89 units, 83 clean, 6 refused by both,") >= 0, out)
    t |> success(find(out, " 0 differ,") >= 0, out)
}

[test(description = "a unit clang refuses in a strict corpus is a reference failure, unlisted here, and fails the run, though the preprocessor refuses it at the same line", timeout = 1200)]
def test_pp6_strict_refusal_is_reference_failure(t : T?) {
    let unit = unit_file("pp6_strict_stop.c", "#error stop\nint x;\n")
    var out : string
    let rc6 = run_pp6_cli([unit], array<string>(), out)
    t |> equal(rc6, 1, out)
    t |> success(find(out, "pp6_strict_stop.c: reference failure (unlisted)") >= 0, out)
    t |> success(find(out, "0 refused by both") >= 0, out)
}

[test(description = "every named corpus of the full set - suites and programs - is strict, fetched or not; lua's units are its list's, and a missing fetch is an error naming lua/fetch.sh")]
def test_pp6_named_corpora_strict(t : T?) {
    for (name in ["gcc-torture", "lua", "doom", "chibicc", "projects"]) {
        var error : string
        let c <- pp6_corpus(getcwd(), name, error)
        t |> success(c.strict, name)
    }
    var error : string
    let lua <- pp6_corpus(getcwd(), "lua", error)
    let list <- list_units("compare/pp/fixtures/pp5/lua.txt")
    t |> equal(length(lua.units), length(list))
    let fetched = !empty(list) && stat(list[0].path).is_reg
    t |> equal(empty(error), fetched, error)
    if (!fetched) {
        t |> success(find(error, "lua/fetch.sh") >= 0, error)
    }
}

[test(description = "the token oracle runs no gcc: with a gcc and a gcc-14 first on PATH that each leave a marker when run, a run over the oracle's fixture list passes and one over a unit clang refuses and the preprocessor accepts fails as a difference, and neither leaves a marker", timeout = 1200)]
def test_pp6_runs_no_gcc(t : T?) {
    let shim = path_join(test_temp_dir(), "pp6_gcc_marker")
    mkdir_rec(shim)
    let marker = path_join(shim, "ran")
    var out : string
    for (name in ["gcc", "gcc-14"]) {
        let path = path_join(shim, name)
        fwrite(path, "#!/bin/sh\necho {name} >> \"{marker}\"\nexec /usr/bin/{name} \"$@\"\n")
        run_and_capture(["chmod", "+x", path], out)
    }
    let env <- ["PATH={shim}:{get_env_variable("PATH")}"]
    let rc7 = run_pp6_cli(["--list", "compare/pp/corpus/pp6.txt"], env, out)
    t |> equal(rc7, 0, out)
    t |> success(find(out, "pp6.txt (pp6): 3 units, 3 clean, 0 refused by both, 0 known differences") >= 0, out)
    let list = file_at("pp6_no_gcc/list.txt", "{unit_file("pp6_no_gcc_warning.c", "#warning w\nint x;\n")}\n")
    let werror_clang = werror_shim("pp6_no_gcc_werror")
    let werror <- ["PATH={shim}:{get_env_variable("PATH")}", "PATH_TO_LIBCLANG={werror_clang}"]
    let rc8 = run_pp6_cli(["--list", list], werror, out)
    t |> equal(rc8, 1, out)
    t |> success(find(out, "pp6_no_gcc_warning.c: differs\n") >= 0, out)
    t |> success(!stat(marker).is_reg, stat(marker).is_reg ? fread(marker) : "")
}

[test(description = "-include's wrapper includes the forced file before the unit: a macro the forced file defines is expanded in the unit", timeout = 1200)]
def test_forced_include_first(t : T?) {
    var error : string
    let flags <- preprocess_flags(error)
    let setup <- pp2_setup(error)
    let inc = path_join(test_temp_dir(), "pp6_inc_first")
    mkdir_rec(inc)
    fwrite(path_join(inc, "cfg.h"), "#define FROM_CFG 42\n")
    let unit = unit_file("pp6_forced_first.c", "int x = FROM_CFG;\n")
    let work = path_join(test_temp_dir(), "pp6_forced_first")
    mkdir_rec(work)
    let r <- compare_unit_pp2(unit, work, flags, setup.entries, setup.search, 5, true, ["-include", "cfg.h", "-I{inc}"])
    t |> equal(r.cls, Pp2Class.clean, "{r.shown} {r.errors}")
    let text = fread(r.preprocessed)
    t |> success(find(text, "42") >= 0 && find(text, "FROM_CFG") < 0, text)
}

[test(description = "in a corpus list a unit clang refuses and the preprocessor accepts is never refused by both: unlisted it differs and fails the run, printed with the known-difference line naming clang's first error place and text; listed with that line it passes as known, its cause printed; listed with another clang refusal it fails as changed", timeout = 1200)]
def test_pp6_refusal_pp_accepts_cli(t : T?) {
    let unit = unit_file("pp6_cli_warning.c", "#warning w\nint x;\n")
    let list = file_at("pp6_refusal/list.txt", "{unit}\n")
    let line = "pp accepts what clang refuses at pp6_cli_warning.c:1: w [-Werror,-W#warnings]"
    let werror_clang = werror_shim("pp6_werror_shim")
    let env <- ["PATH_TO_LIBCLANG={werror_clang}"]
    var out : string
    let rc9 = run_pp6_cli(["--list", list], env, out)
    t |> equal(rc9, 1, out)
    t |> success(find(out, "pp6_cli_warning.c: differs\n") >= 0, out)
    t |> success(find(out, "    known difference: {unit}\t{line}\t<the cause, read from the differences>") >= 0, out)
    t |> success(find(out, "0 clean, 0 refused by both, 0 known differences, 0 listed with another difference, 1 differ") >= 0, out)
    let known = file_at("pp6_refusal/known.txt", "pp6_cli_warning.c\t{line}\tclang runs with -Werror here; queue row 1\n")
    let rc14 = run_pp6_cli(["--known-differences", known, "--list", list], env, out)
    t |> equal(rc14, 0, out)
    t |> success(find(out, "pp6_cli_warning.c: differs (known): clang runs with -Werror here; queue row 1") >= 0, out)
    let other = file_at("pp6_refusal/other.txt", "pp6_cli_warning.c\t{replace(line, ": w ", ": v ")}\tqueue row 1\n")
    let rc15 = run_pp6_cli(["--known-differences", other, "--list", list], env, out)
    t |> equal(rc15, 1, out)
    t |> success(find(out, "pp6_cli_warning.c: differs, listed as a known difference with another one: ") >= 0, out)
}

[test(description = "a token-oracle run that names no corpus and no unit, or whose corpus list has no unit, fails: no run passes having compared nothing", timeout = 1200)]
def test_pp6_nothing_compared_fails(t : T?) {
    var out : string
    let rc10 = run_pp6_cli(array<string>(), array<string>(), out)
    t |> equal(rc10, 1, out)
    let empty_list = file_at("pp6_empty/list.txt", "")
    let rc11 = run_pp6_cli(["--list", empty_list], array<string>(), out)
    t |> equal(rc11, 1, out)
}

[test(description = "a unit the known differences name whose difference is no longer the listed one fails the run, named as listed with its old difference", timeout = 1200)]
def test_pp6_listed_difference_pinned(t : T?) {
    let unit = file_at("pp6_changed/gcc.dg/cpp/paste16.c", "int z = 2 //* x */ 1;\n")
    let list = file_at("pp6_changed/list.txt", "{unit} -std=c89\n")
    let known = file_at("pp6_changed/known.txt", "gcc.dg/cpp/paste16.c\tpp accepts what clang refuses at paste16.c:6: pasting formed 'ab##', an invalid preprocessing token\tqueue row 1\n")
    var out : string
    let rc12 = run_pp6_cli(["--known-differences", known, "--list", list], array<string>(), out)
    t |> equal(rc12, 1, out)
    t |> success(find(out, "paste16.c: differs, listed as a known difference with another one: pp accepts what clang refuses at paste16.c:6: pasting formed 'ab##', an invalid preprocessing token") >= 0, out)
}

[test(description = "with no --known-differences the run reads compare/pp/known_differences.txt under its working folder: from a root whose own list names a unit's difference the unit passes as known, and with that line gone it differs", timeout = 1200)]
def test_pp6_default_known_differences_read(t : T?) {
    let repo = getcwd()
    let root = path_join(test_temp_dir(), "pp6_default_root")
    file_at("pp6_default_root/compare/pp/reference_failures.txt", fread("compare/pp/reference_failures.txt"))
    let header = "# a known-difference list of the test's own root\n"
    let unit = file_at("pp6_default/cpp/c89_comment.c", "int z = 2 //* x */ 1;\n")
    let list = file_at("pp6_default/list.txt", "{unit} -std=c89\n")
    var argv <- ["bash", "-c", "cd \"$0\" && exec \"$@\"", root]
    argv |> push_from(daslang_cmd([for (m in ["dasCRuntime", "c_runtime", "fetch/dasFlex"]); path_join(repo, m)]),
                      [path_join(repo, "compare/pp/run.das"), "--", "--pp6", "--work", path_join(test_temp_dir(), "pp6_default_work"), "--list", list])
    let known = "cpp/c89_comment.c\tclang [/ 1 ;] | pp []\tclang reads C89 here; queue row 1\n"
    file_at("pp6_default_root/compare/pp/known_differences.txt", "{header}{known}")
    var out : string
    let rc_listed = run_and_capture(argv, out, 600.0)
    t |> equal(rc_listed, 0, out)
    t |> success(find(out, "c89_comment.c: differs (known): clang reads C89 here; queue row 1") >= 0, out)
    file_at("pp6_default_root/compare/pp/known_differences.txt", header)
    let rc_unlisted = run_and_capture(argv, out, 600.0)
    t |> equal(rc_unlisted, 1, out)
    t |> success(find(out, "c89_comment.c: differs\n") >= 0, out)
}

// the pin line of `name` in the VERSIONS text `versions`
def private pin_line(versions, name : string) : string {
    for (l in split(versions, "\n")) {
        return l if (starts_with(l, "{name}: "))
    }
    return ""
}

[test(description = "compare/pp/fetch.sh refuses a VERSIONS file (PP_CORPUS_VERSIONS) missing a pin line, holding a pin that is not 40 hex, a gcc-torture pin cut short, or a sqlite hash cut short, before it touches compare/pp/fetch/", timeout = 300)]
def test_pp_fetch_refuses_bad_pins(t : T?) {
    let versions = fread("VERSIONS.md")
    let mcpp = pin_line(versions, "pp-mcpp")
    let mcpp_pin = slice(mcpp, 9, 49)
    let gcc = pin_line(versions, "gcc-torture")
    let gcc_pin = slice(gcc, 13, 53)
    let sqlite = pin_line(versions, "pp-sqlite")
    let sha_at = find(sqlite, "sha256 ") + 7
    let sha = slice(sqlite, sha_at, sha_at + 64)
    let bad <- {
        "missing" => join([for (l in split(versions, "\n")); l; where !starts_with(l, "pp-mcpp:")], "\n"),
        "short" => replace(versions, mcpp, replace(mcpp, mcpp_pin, slice(mcpp_pin, 0, 7))),
        "long" => replace(versions, mcpp, replace(mcpp, mcpp_pin, "{mcpp_pin}0")),
        "gcc" => replace(versions, gcc, replace(gcc, gcc_pin, slice(gcc_pin, 0, 7))),
        "sqlite" => replace(versions, sqlite, replace(sqlite, sha, slice(sha, 0, 8)))
    }
    let dir = path_join(test_temp_dir(), "pp6_fetch_pins")
    mkdir_rec(dir)
    for (name, text in keys(bad), values(bad)) {
        t |> success(text != versions, name)
        let path = path_join(dir, "{name}.md")
        fwrite(path, text)
        var out : string
        let before = stat("compare/pp/fetch").mtime
        let rc13 = run_and_capture(["bash", "compare/pp/fetch.sh"], "", ["PP_CORPUS_VERSIONS={path}"], out, 120.0)
        t |> equal(rc13, 1, "{name}: {out}")
        t |> success(find(out, "fetch: {path}") >= 0, "{name}: {out}")
        t |> equal(stat("compare/pp/fetch").mtime, before, "{name}: compare/pp/fetch untouched")
    }
}
