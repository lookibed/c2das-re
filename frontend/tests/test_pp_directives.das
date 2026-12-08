options gen2
require dastest/testing_boost public
require strings
require daslib/strings_boost
require daslib/fio
require ../pp_directives.das
require ../c_defines.das

//! `frontend/pp_directives.das`: the directives and the `#include` stack over in-memory files, the
//! predefined-macro table and the own headers through `fio`.

// a preprocessor over the in-memory `files` (path, text pairs), started at `main`
def private started(files : array<tuple<string; string>>; main : string = "main.c"; predefines : array<string> = array<string>();
                    search : array<string> = array<string>(); system_from : int = -1) : Preprocessor {
    var mem = new PpMemoryProvider()
    for (f in files) {
        mem->add(f._0, f._1)
    }
    var pp : Preprocessor
    pp_start(pp, mem, main, predefines, search, system_from)
    return <- pp
}

// every token the preprocessor hands out, spelled, a blank between them
def private stream(var pp : Preprocessor) : string {
    var parts : array<string>
    while (pp_next_token(pp)) {
        parts |> push(pp_token_spelling(pp))
    }
    return join(parts, " ")
}

// the tokens of `main.c` holding `text` and of the other `files`
def private preprocessed(text : string; files : array<tuple<string; string>> = array<tuple<string; string>>()) : string {
    var all <- [("main.c", text)]
    all |> push_from(files)
    var pp <- started(all)
    return stream(pp)
}

// every diagnostic, `<W|E|F> <line>:<col> <what>`, a `|` between them
def private diagnostics(pp : Preprocessor) : string {
    let parts <- [for (d in pp.diags); "{d.severity == PpSeverity.fatal ? "F" : d.severity == PpSeverity.error ? "E" : "W"} {d.line}:{d.col} {d.what}"]
    return join(parts, " | ")
}

// the pragma ledger, `<line>:<col>@<emitted> <text>` each, an `#ident` entry marked so
def private pragma_rows(pp : Preprocessor) : string {
    let rows <- [for (p in pp.pragmas); "{p.line}:{p.col}@{p.emitted} {p.ident ? "ident " : ""}{p.text}"]
    return join(rows, " | ")
}

// the pack ledger, `<action> <value> <tag> -> <current>` each
def private pack_rows(pp : Preprocessor) : string {
    let rows <- [for (p in pp.packs); "{p.action} {p.value} {p.tag} -> {p.current}"]
    return join(rows, " | ")
}

// `text` written to the file `path`
def private write_text(path, text : string) {
    fopen(path, "wb") $(f) {
        fwrite(f, text)
    }
}

// a provider whose files all exist and only `main.c` reads: an #include of any other name finds a
// file it cannot read
class ReadFailsProvider : PpFileProvider {
    def override exists(path : string) : bool => true
    def override identity(path : string) : string => path
    def override read(path : string; var bytes : array<uint8>) : bool {
        return false if (path != "main.c")
        let text = "#include \"x.h\"\nafter\n"
        bytes |> reserve(length(text) + 1)
        peek_data(text) $(chars) {
            for (c in chars) {
                bytes |> push(c)
            }
        }
        return true
    }
}

// the inclusions, `<spelled>:<path or ->:<skip>`
def private inclusions(pp : Preprocessor) : string {
    let parts <- [for (inc in pp.inclusions); "{inc.spelled}:{inc.file >= 0 ? pp.files[inc.file].path : "-"}:{inc.skip}"]
    return join(parts, " ")
}

[test(description = "a line that is no directive passes through as its tokens, placed in their physical file, and a directive line leaves no token")]
def test_pass_through(t : T?) {
    var pp <- started([("main.c", "int x;\n#define A 1\n  y = A;\n")])
    var placed : array<string>
    while (pp_next_token(pp)) {
        placed |> push("{pp_token_spelling(pp)}@{pp.tok.tok.line}:{pp.tok.tok.col}{pp.tok.tok.at_bol ? "^" : ""}")
    }
    t |> equal(join(placed, " "), "int@1:1^ x@1:5 ;@1:6 y@3:3^ =@3:5 A@3:7 ;@3:8")
    t |> equal(pp.emitted, 7)
    t |> equal(diagnostics(pp), "")
}

[test(description = "a quoted name is searched in the includer's directory first, then the include path in order; an angled name skips the includer's directory")]
def test_search_order(t : T?) {
    let files <- [("src/main.c", "#include \"x.h\"\n#include <x.h>\n#include <y.h>\n#include \"sub/z.h\"\n"),
                  ("src/x.h", "src_x\n"), ("inc1/x.h", "inc1_x\n"), ("inc2/x.h", "inc2_x\n"), ("inc2/y.h", "inc2_y\n"),
                  ("src/sub/z.h", "#include \"w.h\"\n"), ("src/sub/w.h", "sub_w\n"), ("src/w.h", "src_w\n")]
    var pp <- started(files, "src/main.c", array<string>(), ["inc1", "inc2"])
    t |> equal(stream(pp), "src_x inc1_x inc2_y sub_w")
    t |> equal(inclusions(pp), "\"x.h\":src/x.h:none <x.h>:inc1/x.h:none <y.h>:inc2/y.h:none \"sub/z.h\":src/sub/z.h:none \"w.h\":src/sub/w.h:none")
}

[test(description = "#include_next searches the include path after the folder the including file was found in")]
def test_include_next(t : T?) {
    let files <- [("main.c", "#include <x.h>\n"), ("a/x.h", "a_x\n#include_next <x.h>\n"), ("b/x.h", "b_x\n")]
    var pp <- started(files, "main.c", array<string>(), ["a", "b"])
    t |> equal(stream(pp), "a_x b_x")
    var main_next <- started([("main.c", "#include_next <x.h>\n"), ("a/x.h", "a_x\n")], "main.c", array<string>(), ["a"])
    t |> equal(stream(main_next), "a_x")
    t |> equal(diagnostics(main_next), "W 1:2 #include_next in primary source file; will search from start of include path")
}

[test(description = "a missing file is clang's fatal error, its text clang's, and the unit ends there, as clang's compile ends")]
def test_missing_file(t : T?) {
    var pp <- started([("src/main.c", "before\n#include \"nope.h\"\nafter\n#error never\n#if 1\n")], "src/main.c", array<string>(), ["inc"])
    t |> equal(stream(pp), "before")
    t |> equal(diagnostics(pp), "F 2:10 'nope.h' file not found")
    t |> equal(inclusions(pp), "\"nope.h\":-:not_found")
    var angled <- started([("src/main.c", "#include <gone.h>\nafter\n")], "src/main.c", array<string>(), ["inc"])
    t |> equal(stream(angled), "")
    t |> equal(diagnostics(angled), "F 1:10 'gone.h' file not found")
    var empty_name <- started([("main.c", "#include \"\"\n#include\n#include \"a.h\" extra\n"), ("a.h", "a\n")])
    t |> equal(stream(empty_name), "a")
    t |> equal(diagnostics(empty_name), "E 1:10 empty filename | E 2:9 expected \"FILENAME\" or <FILENAME> | W 3:16 extra tokens at end of #include directive")
}

[test(description = "an #include's <...> ends at the first > byte, as clang lexes a header name: the rest of a >> or >= after it is the extra tokens' warning, the header read (clang 22: W 1:15)")]
def test_include_angled_closed_by_shr_and_ge(t : T?) {
    for (line in ["#include <a.h>>\nx\n", "#include <a.h>=\nx\n"]) {
        var pp <- started([("main.c", line), ("inc/a.h", "int h;\n")], "main.c", array<string>(), ["inc"])
        t |> equal(stream(pp), "int h ; x")
        t |> equal(diagnostics(pp), "W 1:15 extra tokens at end of #include directive")
    }
}

[test(description = "with no macro expansion, an #if's include query ends its <...> at the first > byte of a >>, >= or >>=, as clang lexes a header name on the line (clang 22: E 1:20, then E 1:22 at what is left of the token)")]
def test_if_include_query_closed_by_shr_and_ge(t : T?) {
    for (src in ["#if __has_include(<a>>)\nyes\n#endif\n", "#if __has_include(<a>=b>)\nyes\n#endif\n", "#if __has_include(<a>>=b)\nyes\n#endif\n"]) {
        var pp <- started([("main.c", src)])
        t |> equal(stream(pp), "")
        t |> equal(diagnostics(pp), "E 1:20 missing ')' after '__has_include' | E 1:22 invalid token at start of a preprocessor expression")
    }
}

[test(description = "with no macro expansion, a >> or >= after an include query's closed <...> is the operator it reads as, not a header name's end: __has_include(<a.h>) >= 1 and (__has_include(<a.h>) >> 1) == 0 are true with no diagnostic (clang 22 -E: yes2, yes3)")]
def test_if_closed_angled_query_then_shift_not_split(t : T?) {
    var pp <- started([("main.c", "#if __has_include(<a.h>) >= 1\nyes2\n#endif\n#if (__has_include(<a.h>) >> 1) == 0\nyes3\n#endif\n"), ("inc/a.h", "int h;\n")], "main.c", array<string>(), ["inc"])
    t |> equal(stream(pp), "yes2 yes3")
    t |> equal(diagnostics(pp), "")
}

[test(description = "with no macro expansion, a >> after an include query's \"...\" name is the shift operator: __has_include(\"a.h\")>>1 is 0, no header name is split (clang 22 -E: no1)")]
def test_if_string_query_then_shift_not_split(t : T?) {
    var pp <- started([("main.c", "#if __has_include(\"a.h\")>>1\nyes1\n#else\nno1\n#endif\n"), ("inc/a.h", "int h;\n")], "main.c", array<string>(), ["inc"])
    t |> equal(stream(pp), "no1")
    t |> equal(diagnostics(pp), "")
}

[test(description = "with no macro expansion, __has_include_next's and __has_embed's <...> end at the first > byte of a >> too (clang 22: __has_include_next E 1:25 missing ')' then E 1:27; __has_embed E 1:20 expected identifier then E 1:22 expected value)")]
def test_if_include_next_and_embed_query_closed_by_shr(t : T?) {
    var next <- started([("main.c", "#if __has_include_next(<a>>)\nyes\n#endif\n")])
    t |> equal(stream(next), "")
    t |> equal(diagnostics(next), "W 1:5 #include_next in primary source file; will search from start of include path | E 1:25 missing ')' after '__has_include_next' | E 1:27 invalid token at start of a preprocessor expression")
    var embed <- started([("main.c", "#if __has_embed(<a>>)\nyes\n#endif\n")])
    t |> equal(stream(embed), "")
    t |> equal(diagnostics(embed), "E 1:20 expected identifier | E 1:22 expected value in expression")
}

[test(description = "a file with #pragma once is read once; a second #include of it is skipped and recorded so")]
def test_pragma_once(t : T?) {
    let files <- [("main.c", "#include \"a.h\"\n#include \"./a.h\"\n#include \"a.h\"\nend\n"), ("a.h", "#pragma once\nonce_a\n")]
    var pp <- started(files)
    t |> equal(stream(pp), "once_a end")
    t |> equal(inclusions(pp), "\"a.h\":./a.h:none \"./a.h\":./a.h:pragma_once \"a.h\":./a.h:pragma_once")
    t |> equal(length(pp.pragmas), 0)
    var main_once <- started([("main.c", "#pragma once\nx\n")])
    t |> equal(stream(main_once), "x")
    t |> equal(diagnostics(main_once), "W 1:9 #pragma once in main file")
}

[test(description = "a whole-file #ifndef/#define/#endif guard is recorded, so a second #include is skipped unopened while the macro is defined")]
def test_include_guards(t : T?) {
    t |> run("the #ifndef guard and the !defined forms") @(t : T?) {
        let files <- [("main.c", "#include \"a.h\"\n#include \"a.h\"\n#include \"b.h\"\n#include \"b.h\"\n#include \"c.h\"\n#include \"c.h\"\n"),
                      ("a.h", "// leading comment\n#ifndef A_H\n#define A_H\na\n#endif\n// trailing comment\n"),
                      ("b.h", "#if !defined(B_H)\n#define B_H\nb\n#endif\n"), ("c.h", "#if !defined C_H\n#define C_H\nc\n#endif\n")]
        var pp <- started(files)
        t |> equal(stream(pp), "a b c")
        t |> equal(inclusions(pp), "\"a.h\":./a.h:none \"a.h\":./a.h:guard \"b.h\":./b.h:none \"b.h\":./b.h:guard \"c.h\":./c.h:none \"c.h\":./c.h:guard")
        let a_h = pp.file_of?["a.h"] ?? -1
        t |> equal(pp_name(pp, pp.files[a_h].guard), "A_H")
        t |> equal(pp.files[a_h].entered, 1)
    }
    t |> run("a file with a token or a directive outside the group, or an #else of it, has no guard and is read again") @(t : T?) {
        let files <- [("main.c", "#include \"t.h\"\n#include \"t.h\"\n#include \"d.h\"\n#include \"d.h\"\n#include \"e.h\"\n#include \"e.h\"\n"),
                      ("t.h", "#ifndef T_H\n#define T_H\n#endif\nt\n"), ("d.h", "#define D 1\n#ifndef D_H\n#define D_H\n#endif\nd\n"),
                      ("e.h", "#ifndef E_H\n#define E_H\n#else\ne\n#endif\n")]
        var pp <- started(files)
        t |> equal(stream(pp), "t t d d e")
        t |> equal(inclusions(pp), "\"t.h\":./t.h:none \"t.h\":./t.h:none \"d.h\":./d.h:none \"d.h\":./d.h:none \"e.h\":./e.h:none \"e.h\":./e.h:none")
        for (f in pp.files) {
            t |> equal(f.guard, -1, f.path)
        }
    }
    t |> run("a nested conditional inside the guard keeps it; an #undef of the guard macro reopens the file") @(t : T?) {
        let files <- [("main.c", "#include \"n.h\"\n#include \"n.h\"\n#undef N_H\n#include \"n.h\"\n"),
                      ("n.h", "#ifndef N_H\n#define N_H\n#if 1\nn\n#else\nm\n#endif\n#endif\n")]
        var pp <- started(files)
        t |> equal(stream(pp), "n n")
        t |> equal(inclusions(pp), "\"n.h\":./n.h:none \"n.h\":./n.h:guard \"n.h\":./n.h:none")
    }
}

[test(description = "#include nests at most 200 files deep, as clang allows; the include past it is an error and skipped")]
def test_depth_limit(t : T?) {
    var pp <- started([("main.c", "#include \"self.h\"\nend\n"), ("self.h", "x\n#include \"self.h\"\n")])
    var x = 0
    var last = ""
    while (pp_next_token(pp)) {
        last = pp_token_spelling(pp)
        x += last == "x" ? 1 : 0
    }
    t |> equal(x, PP_MAX_INCLUDE_DEPTH - 1)
    t |> equal(last, "end")
    t |> equal(length(pp.diags), 1)
    t |> equal(pp.diags[0].what, "#include nested too deeply")
    t |> equal(pp.inclusions[length(pp.inclusions) - 1].skip, PpIncludeSkip.too_deep)
}

[test(description = "#line N \"name\" makes the next line report line N of the file name, a GNU line marker too, until the file ends; the physical place stays")]
def test_line(t : T?) {
    let files <- [("main.c", "a\n#line 100\nb\n\nc\n#line 7 \"other.c\"\nd\n# 40 \"marked.c\" 1 3\ne\n#include \"h.h\"\nf\n"), ("h.h", "h\n")]
    var pp <- started(files)
    var placed : array<string>
    while (pp_next_token(pp)) {
        placed |> push("{pp_token_spelling(pp)}:{pp.names[pp.tok.pname]}:{int64(pp.tok.pline)}/{pp.tok.tok.line}")
    }
    t |> equal(join(placed, " "), "a:main.c:1/1 b:main.c:100/3 c:main.c:102/5 d:other.c:7/7 e:marked.c:40/9 h:./h.h:1/1 f:marked.c:42/11")
    var bad <- started([("main.c", "#line 0x10\n#line 4294967296\n#line 5 L\"w\"\n#line\n#line 9 \"n\" z\n#line N\n# 4294967296 \"m\"\ny\n")])
    t |> equal(stream(bad), "y")
    t |> equal(diagnostics(bad), "E 1:8 #line directive requires a simple digit sequence | E 2:7 #line directive requires a positive integer argument | E 3:9 invalid filename for #line directive | E 4:6 #line directive requires a positive integer argument | W 5:13 extra tokens at end of #line directive | E 6:7 #line directive requires a positive integer argument | E 7:3 line marker directive requires a positive integer argument")
    t |> equal(pp.diags |> length, 0)
}

[test(description = "a #line number is read as clang 22 reads it, C99 6.10.4p3 leaving one past 2147483647 undefined: decimal digits into clang's 32-bit unsigned line, which wraps, an error only where a digit makes the value smaller - 5000000000 and 9999999999 read 705032704 and 1410065407, while 4294967296, 4294967300, 42949672950, 2^64 and 30 digits are errors; a leading 0 warns that the number is decimal; a byte that is no digit is the error at that byte, unless a digit before it made the value smaller; a line marker the same, in its own words")]
def test_line_number_as_clang_reads_it(t : T?) {
    var pp <- started([("main.c", ("#line 5000000000\na\n#line 9999999999\nb\n#line 0\nc\n#line 010\nd\n#line 000005000000000\ne\n" +
                                   "# 5000000000 \"m.c\"\nf\n# 010 \"m.c\"\ng\n"))])
    var placed : array<string>
    while (pp_next_token(pp)) {
        placed |> push("{pp_token_spelling(pp)}:{pp.names[pp.tok.pname]}:{int64(pp.tok.pline)}")
    }
    t |> equal(join(placed, " "), "a:main.c:705032704 b:main.c:1410065407 c:main.c:0 d:main.c:10 e:main.c:705032704 f:m.c:705032704 g:m.c:10")
    t |> equal(diagnostics(pp), ("W 7:7 #line directive interprets number as decimal, not octal | W 9:7 #line directive interprets number as decimal, not octal | " +
                                 "W 13:3 GNU line marker directive interprets number as decimal, not octal"))
    var bad <- started([("main.c", ("#line 4294967296\n#line 4294967300\n#line 42949672950\n#line 18446744073709551616\n#line 123456789012345678901234567890\n" +
                                    "#line 1u\n#line 12abc\n#line 1.5\n# 4294967296 \"m\"\n# 1u \"m\"\ny\n"))])
    t |> equal(stream(bad), "y")
    let positive = "#line directive requires a positive integer argument"
    t |> equal(diagnostics(bad), ("E 1:7 {positive} | E 2:7 {positive} | E 3:7 {positive} | E 4:7 {positive} | E 5:7 {positive} | " +
                                  "E 6:8 #line directive requires a simple digit sequence | E 7:9 #line directive requires a simple digit sequence | " +
                                  "E 8:8 #line directive requires a simple digit sequence | E 9:3 line marker directive requires a positive integer argument | " +
                                  "E 10:4 GNU line marker directive requires a simple digit sequence"))
    var late <- started([("main.c", "#line 99999999999x\n# 99999999999x \"f\"\nz\n")])
    t |> equal(stream(late), "z")
    t |> equal(diagnostics(late), "E 1:7 {positive} | E 2:3 line marker directive requires a positive integer argument")
}

[test(description = "#line takes any number up to 4294967295, clang's unsigned line, and the presumed line wraps past it as clang's does")]
def test_line_unsigned(t : T?) {
    var pp <- started([("main.c", "#line 2147483648\na\n#line 4294967295\nb\nc\n# 4294967295 \"q.c\"\nd\n")])
    var placed : array<string>
    while (pp_next_token(pp)) {
        placed |> push("{pp_token_spelling(pp)}:{pp.names[pp.tok.pname]}:{int64(pp.tok.pline)}")
    }
    t |> equal(join(placed, " "), "a:main.c:2147483648 b:main.c:4294967295 c:main.c:0 d:q.c:4294967295")
    t |> equal(diagnostics(pp), "")
}

[test(description = "a line marker's flag 1 enters a presumed file and its flag 2 leaves it; a flag 2 with no flag 1 before it in the file is an error and the marker is ignored, as clang ignores it")]
def test_line_marker_flags(t : T?) {
    var pp <- started([("main.c", "a\n# 5 \"x.h\" 2\nb\n# 6 \"y.h\" 1\nc\n# 7 \"z.h\" 2\nd\n# 8 \"w.h\" 2\ne\n")])
    var placed : array<string>
    while (pp_next_token(pp)) {
        placed |> push("{pp_token_spelling(pp)}:{pp.names[pp.tok.pname]}:{int64(pp.tok.pline)}")
    }
    t |> equal(join(placed, " "), "a:main.c:1 b:main.c:3 c:y.h:6 d:z.h:7 e:z.h:9")
    t |> equal(diagnostics(pp), "E 2:11 invalid line marker flag '2': cannot pop empty include stack | E 8:11 invalid line marker flag '2': cannot pop empty include stack")
}

[test(description = "a line marker's flags are clang's: 1 or 2, then 3, then 4, each at most once; any other flag, one out of that order and a token that is no number are clang's error at the flag and the marker is ignored, its flag 1 entering nothing; a flag is a #line number, its digit-sequence error and its leading-0 warning in #line's words (clang 22 -E)")]
def test_line_marker_flag_errors(t : T?) {
    var pp <- started([("main.c", ("# 5 \"f\" 1\na\n# 9 \"g\" 7\nb\n# 9 \"g\" 3 1\nc\n# 9 \"g\" 1 3 4 5\nd\n# 9 \"g\" 1 x\ne\n# 9 \"g\" 1.0\nf\n" +
                                   "# 9 \"g\" 4294967297\ng\n# 30 \"h\" 01 3\nh\n# 40 \"\" 2 3 4\ni\n# 60 \"\" 2\nj\n"))])
    var placed : array<string>
    while (pp_next_token(pp)) {
        placed |> push("{pp_token_spelling(pp)}:{pp.names[pp.tok.pname]}:{int64(pp.tok.pline)}")
    }
    t |> equal(join(placed, " "), "a:f:5 b:f:7 c:f:9 d:f:11 e:f:13 f:f:15 g:f:17 h:h:30 i:f:40 j:main.c:60")
    t |> equal(diagnostics(pp), ("E 3:9 invalid flag line marker directive | E 5:11 invalid flag line marker directive | E 7:15 invalid flag line marker directive | " +
                                  "E 9:11 invalid flag line marker directive | E 11:10 #line directive requires a simple digit sequence | " +
                                  "E 13:9 invalid flag line marker directive | W 15:10 #line directive interprets number as decimal, not octal"))
}

[test(description = "a line marker's flag 2 with an empty name returns to the name in force before the flag 1 it leaves, as clang does - the file's own name when none was - and a file's open flag-1 markers close with it; an empty name otherwise is the name \"\"")]
def test_line_marker_empty_name(t : T?) {
    let files <- [("main.c", ("a\n# 7 \"inner.h\" 1\nb\n# 9 \"inside.h\" 1\nc\n# 11 \"\" 2\nd\n#13 \"\" 2\ne\n# 15 \"\"\nf\n" +
                              "# 20 \"m.h\" 1\n#include \"h.h\"\ng\n# 30 \"\" 2\nk\n")),
                  ("h.h", "# 3 \"q.h\" 1\nh\n")]
    var pp <- started(files)
    var placed : array<string>
    while (pp_next_token(pp)) {
        placed |> push("{pp_token_spelling(pp)}:{pp.names[pp.tok.pname]}:{int64(pp.tok.pline)}")
    }
    t |> equal(join(placed, " "), "a:main.c:1 b:inner.h:7 c:inside.h:9 d:inner.h:11 e:main.c:13 f::15 h:q.h:3 g:m.h:21 k::30")
    t |> equal(diagnostics(pp), "")
}

[test(description = "a function-like macro's __VA_OPT__ is checked at the #define as clang checks it: a ( after it, a ) closing it, no __VA_OPT__ inside, no ## at either end of its contents and no # before a non-parameter inside; each is clang's error at clang's token, an operand named as clang names it, after the warning of a macro that is not variadic, and the macro is not defined")]
def test_va_opt_definition_errors(t : T?) {
    let text = ("#define A(x,...) __VA_OPT__\n#define B(x,...) __VA_OPT__ x\n#define C(x,...) __VA_OPT__(\n#define D(x,...) __VA_OPT__(()\n" +
                "#define E(x,...) __VA_OPT__(__VA_OPT__())\n#define F(x,y,...) x __VA_OPT__(##) y\n#define G(x,y,...) x __VA_OPT__(x ##) y\n" +
                "#define I(x) __VA_OPT__ x\n#define J(x,...) __VA_OPT__(a) __VA_OPT__() ok\n#define K __VA_OPT__\n" +
                "#define L(x,...) __VA_OPT__(# y)\n#define M(...) __VA_OPT__(#)\n#define N(...) __VA_OPT__(1\n#define O(...) __VA_OPT__(L\"s\"\n" +
                "#define P(...) __VA_OPT__(@\n#define Q(x,...) ## __VA_OPT__(# x)\n#define S(x) #x\n#define XS(x) S(x)\nA B J K L M XS(L(1,2))\n")
    var pp <- started([("main.c", text)])
    t |> equal(stream(pp), "A B J K L M XS ( L ( 1 , 2 ) )")
    t |> equal(join([for (m in pp.macros); pp_name(pp, m.name)], ","), "J,K,S,XS")
    t |> equal(diagnostics(pp),
               ("E 1:28 missing '(' following __VA_OPT__ | E 2:29 missing '(' following __VA_OPT__ | E 3:29 missing ')' after identifier | " +
                "E 4:31 missing ')' after ')' | E 5:29 __VA_OPT__ cannot be nested within its own replacement tokens | " +
                "E 6:33 '##' cannot appear at start of __VA_OPT__ argument | E 7:37 '##' cannot appear at end of __VA_OPT__ argument | " +
                "W 8:14 __VA_OPT__ can only appear in the expansion of a variadic macro | E 8:25 missing '(' following __VA_OPT__ | " +
                "W 10:11 __VA_OPT__ can only appear in the expansion of a variadic macro | E 11:31 '#' is not followed by a macro parameter | " +
                "E 12:28 '#' is not followed by a macro parameter | E 13:28 missing ')' after <numeric_constant> | " +
                "E 14:31 missing ')' after <wide_string_literal> | E 15:28 missing ')' after <unknown> | E 16:18 '##' cannot appear at start of macro expansion"))
}

[test(description = "#pragma GCC dependency checks its file as clang does: no \"name\" or <name> is an error at the token in its place or just past the line, an empty name is an error, a file not found is fatal at the name, extra tokens are no error, and the ledger keeps each line")]
def test_pragma_dependency(t : T?) {
    var pp <- started([("main.c", ("#pragma GCC dependency\n#pragma GCC dependency \"h.h\" extra words\n#pragma GCC dependency foo\n" +
                                   "#pragma GCC dependency L\"h.h\"\n#pragma GCC dependency <h.h\n#pragma GCC dependency \"\"\n#pragma GCC dependency <>\n" +
                                   "#pragma GCC dependency \"none.h\"\nx\n")), ("h.h", "")])
    t |> equal(stream(pp), "")
    t |> equal(join([for (d in pp.diags); "{d.line}:{d.col} {d.what}"], " | "),
               ("1:23 expected \"FILENAME\" or <FILENAME> | 3:24 expected \"FILENAME\" or <FILENAME> | 4:24 expected \"FILENAME\" or <FILENAME> | " +
                "5:24 expected \"FILENAME\" or <FILENAME> | 6:24 empty filename | 7:24 empty filename | 8:24 'none.h' file not found"))
    t |> equal(length(pp.pragmas), 8)
}

[test(description = "nested conditionals take one group each, a skipped group's directives only nest, and misplaced ones are errors")]
def test_conditionals(t : T?) {
    t |> run("groups taken and skipped, nesting inside a skipped group") @(t : T?) {
        let text = "#if 0\n#if 1\nno1\n#else\nno2\n#endif\n#define HIDDEN 1\n#error never\n#bogus\n#elif 1\nyes1\n#ifdef HIDDEN\nno3\n#elif 0\nno4\n#else\nyes2\n#endif\n#elif 1\nno5\n#else\nno6\n#endif\n"
        var pp <- started([("main.c", text)])
        t |> equal(stream(pp), "yes1 yes2")
        t |> equal(diagnostics(pp), "")
        t |> equal(pp_macro_index(pp, "HIDDEN"), -1)
    }
    t |> run("#ifdef, #ifndef, #elifdef and #elifndef ask the macro table") @(t : T?) {
        t |> equal(preprocessed("#define A\n#ifdef A\na\n#endif\n#ifndef A\nna\n#endif\n#ifdef B\nb\n#elifdef A\nea\n#endif\n#if 0\n#elifndef B\nenb\n#endif\n"), "a ea enb")
    }
    t |> run("an #else or #elif after #else, an #endif or #else without #if, and an open #if at the end are errors") @(t : T?) {
        var pp <- started([("main.c", "#if 1\na\n#else\nb\n#else\nc\n#elif 1\n#endif\n#endif\n#else\n#if 1\nd\n")])
        t |> equal(stream(pp), "a d")
        t |> equal(diagnostics(pp), "E 5:2 #else after #else | E 7:2 #elif after #else | E 9:2 #endif without #if | E 10:2 #else without #if | E 11:2 unterminated conditional directive")
    }
    t |> run("a conditional open at the end of an included file is closed there, not in its includer") @(t : T?) {
        var pp <- started([("main.c", "#include \"h.h\"\nm\n#endif\n"), ("h.h", "#if 0\n")])
        t |> equal(stream(pp), "m")
        t |> equal(diagnostics(pp), "E 1:2 unterminated conditional directive | E 3:2 #endif without #if")
    }
    t |> run("tokens after #endif, #else, #ifdef and #undef are a warning and never reach the stream") @(t : T?) {
        var pp <- started([("main.c", "#ifdef A B\n#else C\nx\n#endif D\n#undef A B\n")])
        t |> equal(stream(pp), "x")
        t |> equal(diagnostics(pp), "W 1:10 extra tokens at end of #ifdef directive | W 2:7 extra tokens at end of #else directive | W 4:8 extra tokens at end of #endif directive | W 5:10 extra tokens at end of #undef directive")
    }
}

[test(description = "#if and #elif ask the evaluator (frontend/pp_eval.das) with no expansion set: an undefined name is 0, and an error skips the group with its diagnostic")]
def test_if_hook(t : T?) {
    t |> equal(preprocessed("#define X\n#if defined X\na\n#endif\n#if defined(X)\nb\n#endif\n#if !defined(Y)\nc\n#endif\n#if !!1\nd\n#endif\n#if 0\ne\n#endif\n"), "a b c d")
    var pp <- started([("main.c", "#if X > 1\nno\n#elif 2 * 3 == 6\nyes\n#endif\n#if\n#endif\n")])
    t |> equal(stream(pp), "yes")
    t |> equal(diagnostics(pp), "E 6:4 expected value in expression")
}

[test(description = "a line marker and a #line read allocate nothing once their names are known: no string and no heap block per marker, a file name stored once, its simple, octal and hex escapes read as clang reads them")]
def test_line_markers_allocate_nothing(t : T?) {
    let markers = "# 5 \"a.c\"\nx\n# 7 \"b\\\\c\\x41\\101\\t.h\" 1\ny\n#line 9\nz\n# 3 \"a.c\" 2\nw\n#line 11 \"a.c\"\nv\n"
    var pp <- started([("main.c", "first\n" + repeat(markers, 500))])
    for (_ in range(6)) {
        t |> success(pp_next_token(pp))
    }
    let strings = int(string_heap_allocation_count())
    let heap = int(heap_allocation_count())
    var count = 0
    while (pp_next_token(pp)) {
        count++
    }
    let strings_used = int(string_heap_allocation_count()) - strings
    let heap_used = int(heap_allocation_count()) - heap
    t |> equal(count, 2495)
    t |> equal(diagnostics(pp), "")
    t |> equal("{strings_used} strings, {heap_used} heap blocks", "0 strings, 0 heap blocks")
    t |> equal(join([for (n in pp.names); n], " "), "main.c <built-in> a.c b\\cAA\t.h")
}

[test(description = "with no expansion set, an #if, #elif or #line naming a macro outside defined's operand records the tokens handed out before it")]
def test_unexpanded_lines(t : T?) {
    var pp <- started([("main.c", "#define N 1\na\n#if defined N || defined(N)\nb\n#endif\n#if N\n#elif N\n#endif\nc\n#line N\nd\n")])
    t |> equal(stream(pp), "a b c d")
    t |> equal(join([for (p in pp.unexpanded); "{p}"], " "), "2 2 3")
}

[test(description = "with no expansion set, a conditional is undecided when its line reads a macro otherwise than clang - never for a function-like name without (, a query operand clang reads unexpanded or __has_include's <...> -; its group marks its diagnostics and definitions, defined or #ifdef of such a definition is undecided too, a builtin name the expansion replaces makes it undecided, an evaluator error stays decided unless it stands at a macro name, and #line's error on a macro is marked")]
def test_undecided_conditionals(t : T?) {
    var pp <- started([("main.c", "#define F(x) x\n#define N 1\n#if F || __has_builtin(N) || __has_include(<N.h>)\n#endif\na\n#if !N\n#define D 1\n#error in\n#endif\n#ifdef D\nb\n#endif\n#if defined(D)\n#endif\n#if F(1)\n#endif\n#if 1 +\n#endif\n#define L 7\n#line L\n#if __LINE__ > 0\n#endif\n")])
    t |> equal(stream(pp), "a b")
    t |> equal(join([for (p in pp.unexpanded); "{p}"], " "), "1 1 2 2 2 2")
    t |> equal(join([for (d in pp.diags); "{d.line}:{d.undecided ? "undecided" : "decided"}"], " "), "8:undecided 15:undecided 17:decided 20:undecided")
    t |> success(pp.macros[pp_macro_index(pp, "D")].undecided)
    t |> success(!pp.macros[pp_macro_index(pp, "N")].undecided)
    t |> success(empty(pp.conds))
}

[test(description = "#ifdef sees the predefined-macro table of the linux dialect, defined before the first line")]
def test_predefined(t : T?) {
    var error : string
    var entries <- read_predefined(predefined_path("linux"), error)
    t |> equal(error, "")
    entries |> push("FROM_SIDECAR")
    var pp <- started([("main.c", "#ifdef __linux__\nlinux\n#endif\n#ifdef __clang__\nclang\n#endif\n#ifdef __STDC_NO_VLA__\nnovla\n#endif\n#ifdef FROM_SIDECAR\nsidecar\n#endif\n")], "main.c", entries)
    t |> equal(stream(pp), "linux novla sidecar")
    t |> equal(diagnostics(pp), "")
    let version = pp_macro_index(pp, "__STDC_VERSION__")
    t |> success(version >= 0)
    t |> equal(pp_macro_body_text(pp, pp.macros[version]), "201710L")
    t |> equal(pp.names[pp.files[pp.macros[version].file].name], PP_BUILTIN_NAME)
    t |> equal(pp_macro_body_text(pp, pp.macros[pp_macro_index(pp, "FROM_SIDECAR")]), "1")
}

[test(description = "#define stores object-like and function-like macros as token lists with their parameters and variadic marker, unexpanded")]
def test_define(t : T?) {
    var pp <- started([("main.c", "#define OBJ (1 +  2)\n#define F(a, b, ...) a ## b # a __VA_ARGS__\n#define G(args...) g(args)\n#define H (x) x\n#define E\n#define Z() z\n#undef E\nOBJ F\n")])
    t |> equal(stream(pp), "OBJ F")
    t |> equal(diagnostics(pp), "")
    let obj := pp.macros[pp_macro_index(pp, "OBJ")]
    t |> success(!obj.function_like)
    t |> equal(pp_macro_body_text(pp, obj), "(1 + 2)")
    t |> equal("{obj.line}:{obj.col}", "1:9")
    let f := pp.macros[pp_macro_index(pp, "F")]
    t |> success(f.function_like && f.variadic)
    t |> equal(join([for (p in f.params); pp_name(pp, p)], ","), "a,b,__VA_ARGS__")
    t |> equal(pp_macro_body_text(pp, f), "a ## b # a __VA_ARGS__")
    let g := pp.macros[pp_macro_index(pp, "G")]
    t |> success(g.variadic)
    t |> equal(join([for (p in g.params); pp_name(pp, p)], ","), "args")
    let h := pp.macros[pp_macro_index(pp, "H")]
    t |> success(!h.function_like)
    t |> equal(pp_macro_body_text(pp, h), "(x) x")
    t |> equal(pp_macro_index(pp, "E"), -1)
    t |> equal(length(pp.macros[pp_macro_index(pp, "Z")].params), 0)
    t |> equal(length(pp.macros), 6)
}

[test(description = "a malformed #define is an error and defines nothing; a different redefinition warns, an identical one does not")]
def test_define_errors(t : T?) {
    var pp <- started([("main.c", "#define\n#define 1\n#define defined\n#define A(x, x)\n#define B(x\n#define C(x y)\n#define D(1)\n#define E(...) # __VA_ARGS__\n#define F(x) # y\n#define G ## x\n#define H x ##\n#define I(__VA_ARGS__)\n#define R 1\n#define R  1\n#define R 2\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "E 1:8 macro name missing | E 2:9 macro name must be an identifier | E 3:9 'defined' cannot be used as a macro name | E 4:14 duplicate macro parameter name 'x' | E 5:12 expected comma in macro parameter list | E 6:13 expected comma in macro parameter list | E 7:11 invalid token in macro parameter list | E 9:16 '#' is not followed by a macro parameter | E 10:11 '##' cannot appear at start of macro expansion | E 11:13 '##' cannot appear at end of macro expansion | W 12:11 __VA_ARGS__ can only appear in the expansion of a C99 variadic macro | W 15:9 'R' macro redefined")
    t |> equal(join([for (m in pp.macros); pp_name(pp, m.name)], ","), "E,I,R,R,R")
}

[test(description = "#error and #warning are diagnostics at their place carrying their text as clang words it - the line past its leading spaces, a splice taken out, no directive name - and the preprocessor reads on")]
def test_error_warning(t : T?) {
    var pp <- started([("main.c", "a\n  #error  bad   thing \"here\"\n#warning careful\nb\n")])
    t |> equal(stream(pp), "a b")
    t |> equal(diagnostics(pp), "E 2:4 bad   thing \"here\" | W 3:2 careful")
    var spliced <- started([("main.c", "#warning  hello   world  \n#error x \"y\" \\\n z\n")])
    t |> equal(stream(spliced), "")
    t |> equal(diagnostics(spliced), "W 1:2 hello   world   | E 2:2 x \"y\"  z")
}

[test(description = "the null directive is nothing, an unknown directive is an error and its line is dropped")]
def test_null_and_unknown(t : T?) {
    var pp <- started([("main.c", "#\n# /* c */\n#bogus x y\n#assert x\n# \"s\"\nz\n")])
    t |> equal(stream(pp), "z")
    t |> equal(diagnostics(pp), "E 3:2 invalid preprocessing directive | E 4:2 invalid preprocessing directive | E 5:3 invalid preprocessing directive")
}

[test(description = "#ident and #sccs take a string literal into the pragma ledger, marked as an #ident line, as clang's -E prints both; anything else is an error and tokens after it a warning")]
def test_ident(t : T?) {
    var pp <- started([("main.c", "a\n#ident \"v1\"\n#sccs L\"v2\"\n#ident x\n#ident\n#ident \"v3\" junk\n#ident u8\"v4\"\n#if 0\n#ident bad\n#endif\nb\n")])
    t |> equal(stream(pp), "a b")
    t |> equal(pragma_rows(pp), "2:2@1 ident \"v1\" | 3:2@1 ident L\"v2\" | 6:2@1 ident \"v3\"")
    t |> equal(diagnostics(pp), "E 4:8 invalid #ident directive | E 5:7 invalid #ident directive | W 6:13 extra tokens at end of #ident directive | E 7:8 invalid #ident directive")
}

[test(description = "an #include whose tokens are no header name is left for PP.3's expansion: a diagnostic, its tokens recorded")]
def test_include_needs_expansion(t : T?) {
    var pp <- started([("main.c", "#define HDR <a.h>\n#include HDR\nx\n"), ("a.h", "a\n")])
    t |> equal(stream(pp), "x")
    t |> equal(diagnostics(pp), "E 2:2 #include of macro-expanded tokens needs PP.3: HDR")
    t |> equal(inclusions(pp), "HDR:-:needs_expansion")
}

[test(description = "every #pragma but once and pack lands in the pragma ledger with its tokens, its place and the tokens before it")]
def test_pragma_ledger(t : T?) {
    var pp <- started([("main.c", "a b\n#pragma warning(disable : 4996)\nc\n#  pragma GCC system_header\n#pragma\n")])
    t |> equal(stream(pp), "a b c")
    let rows <- [for (p in pp.pragmas); "{p.line}:{p.col}@{p.emitted} {p.text}"]
    t |> equal(join(rows, " | "), "2:2@2 warning(disable : 4996) | 4:4@3 GCC system_header | 5:2@3 ")
}

[test(description = "#pragma push_macro and pop_macro save and restore a name's definition, an undefined name included, and stay out of the ledger")]
def test_push_pop_macro(t : T?) {
    var pp <- started([("main.c", "#define A 1\n#pragma push_macro(\"A\")\n#undef A\n#define A 2\n#pragma push_macro(\"A\")\n#pragma push_macro(\"U\")\n#define U\n#pragma pop_macro(\"U\")\n#pragma pop_macro(\"A\")\n#pragma pop_macro(\"A\")\n#pragma pop_macro(\"A\")\n#pragma push_macro(A)\n")])
    t |> equal(stream(pp), "")
    t |> equal(pp_macro_body_text(pp, pp.macros[pp_macro_index(pp, "A")]), "1")
    t |> equal(pp_macro_index(pp, "U"), -1)
    t |> equal(length(pp.pragmas), 0)
    t |> equal(diagnostics(pp), "W 11:9 pragma pop_macro could not pop 'A', no matching push_macro")
}

[test(description = "#pragma pack lands in the pack ledger: set, reset, push and pop with a tag or a value, the alignment in force after each; a malformed one is an ignored entry that keeps it")]
def test_pack_ledger(t : T?) {
    var pp <- started([("main.c", "#pragma pack(4)\n#pragma pack(push, 1)\n#pragma pack(push, outer, 2)\n#pragma pack(push)\n#pragma pack(pop, outer)\n#pragma pack(pop)\n#pragma pack()\n#pragma pack(show)\n#pragma pack(3)\n#pragma pack 1\n")])
    t |> equal(stream(pp), "")
    t |> equal(pack_rows(pp), "set 4  -> 4 | push 1  -> 1 | push 2 outer -> 2 | push 0  -> 2 | pop 0 outer -> 1 | pop 0  -> 4 | reset 0  -> 0 | show 0  -> 0 | ignored 0  -> 0 | ignored 0  -> 0")
    t |> equal(diagnostics(pp), "W 8:9 value of #pragma pack(show) == 8 | W 9:9 expected #pragma pack parameter to be '1', '2', '4', '8', or '16' | W 10:14 missing '(' after '#pragma pack' - ignoring")
    t |> equal(length(pp.pragmas), 0)
}

[test(description = "the fio provider reads the own headers: <stdio.h> through own_include_dir, each guarded header read once")]
def test_fio_own_headers(t : T?) {
    var error : string
    let entries <- read_predefined(predefined_path("linux"), error)
    let dir = own_include_dir()
    var pp : Preprocessor
    var provider = new PpFioProvider()
    let unit = "{dir}/stdio.h"
    t |> success(pp_start(pp, provider, unit, entries, [dir]))
    var count = 0
    while (pp_next_token(pp)) {
        count++
    }
    t |> success(count > 50)
    t |> equal(diagnostics(pp), "")
    t |> equal(inclusions(pp), "<stddef.h>:{dir}/stddef.h:none <bits/gnuc_va_list.h>:{dir}/bits/gnuc_va_list.h:none")
    t |> equal(pp_name(pp, pp.files[0].guard), "_STDIO_H")
    var missing : Preprocessor
    t |> success(!pp_start(missing, new PpMemoryProvider(), "none.c", array<string>(), array<string>()))
    t |> equal(missing.diags[0].what, "cannot read none.c")
}

[test(description = "a path loses its `.` components and doubled `/`, keeps every `..` and its root")]
def test_normalized_path(t : T?) {
    t |> equal(normalized_path("./a/./b/../c.h"), "a/b/../c.h")
    t |> equal(normalized_path("/x//y/../z"), "/x/y/../z")
    t |> equal(normalized_path("../a/../../b"), "../a/../../b")
    t |> equal(normalized_path("/"), "/")
    t |> equal(normalized_path("/../a"), "/../a")
}

[test(description = "#ifdef, #ifndef or #elifndef with no name or a non-identifier is an error, and its group is skipped as clang skips it")]
def test_ifdef_name_errors(t : T?) {
    var pp <- started([("main.c", "#ifdef\nno1\n#endif\n#ifndef 1\nno2\n#endif\n#if 0\n#elifndef\nno3\n#endif\nend\n")])
    t |> equal(stream(pp), "end")
    t |> equal(diagnostics(pp), "E 1:7 macro name missing | E 4:9 macro name must be an identifier | W 8:2 use of a '#elifndef' directive is a C23 extension | E 8:10 macro name missing")
}

[test(description = "tokens after an #else or #endif that close a group nested in a skipped one, or an #else after a taken group, are dropped without a warning")]
def test_skipped_trailing_tokens_quiet(t : T?) {
    var pp <- started([("main.c", "#if 1\na\n#elif 1\nb\n#else junk\nc\n#endif\n#if 0\n#if 1\n#else junk\n#endif junk\n#endif\n")])
    t |> equal(stream(pp), "a")
    t |> equal(diagnostics(pp), "")
}

[test(description = "tokens after the #endif of a top-level skipped conditional warn, as clang warns")]
def test_endif_of_skipped_top_level_warns(t : T?) {
    var pp <- started([("main.c", "#if 0\n#endif junk\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "W 2:8 extra tokens at end of #endif directive")
}

[test(description = "a stray #endif drops the rest of its line: its tokens never reach the stream")]
def test_stray_endif_drops_line(t : T?) {
    var pp <- started([("main.c", "#endif junk\nx\n")])
    t |> equal(stream(pp), "x")
    t |> equal(diagnostics(pp), "E 1:2 #endif without #if")
}

[test(description = "no include guard: a directive or a conditional before the #ifndef, an #elif of it, a second group after it, or an #if with more than !defined X; a file read again keeps one entry")]
def test_guard_negatives(t : T?) {
    let files <- [("main.c", "#include \"v.h\"\n#include \"v.h\"\n#include \"w.h\"\n#include \"w.h\"\n#include \"x.h\"\n#define X_H\n#include \"x.h\"\n#include \"y.h\"\n#define Y_H\n#include \"y.h\"\n#include \"z.h\"\n#define Z_H\n#include \"z.h\"\n#include \"d.h\"\n#include \"d.h\"\n#include \"f.h\"\n#include \"f.h\"\n"),
                  ("v.h", "#if 1\n#endif\n#ifndef V_H\n#define V_H\nv\n#endif\n"),
                  ("w.h", "#ifndef W1\n#define W1\nw\n#endif\n#ifndef W2\n#endif\n"),
                  ("x.h", "#if !defined(X_H) && 1\n#endif\n"),
                  ("y.h", "#if !defined Y_H || 0\n#endif\n"),
                  ("z.h", "#if ~defined Z_H\n#endif\n"),
                  ("d.h", "#define D 1\n#ifndef D_H\n#define D_H\nd\n#endif\n"),
                  ("f.h", "#ifndef F_H\n#define F_H\nf\n#elif 1\n#endif\n")]
    var pp <- started(files)
    t |> equal(stream(pp), "v w d f")
    t |> equal(inclusions(pp), "\"v.h\":./v.h:none \"v.h\":./v.h:none \"w.h\":./w.h:none \"w.h\":./w.h:none \"x.h\":./x.h:none \"x.h\":./x.h:none \"y.h\":./y.h:none \"y.h\":./y.h:none \"z.h\":./z.h:none \"z.h\":./z.h:none \"d.h\":./d.h:none \"d.h\":./d.h:none \"f.h\":./f.h:none \"f.h\":./f.h:none")
    let v_h = pp.file_of?["v.h"] ?? -1
    t |> equal(pp.files[v_h].entered, 2)
    t |> equal(length([for (f in pp.files); <- f; where f.path == "./v.h"]), 1)
}

[test(description = "a null directive before the #ifndef keeps the include guard, as clang's include-guard detection ignores it")]
def test_guard_after_null_directive(t : T?) {
    var pp <- started([("main.c", "#include \"u.h\"\n#include \"u.h\"\n"), ("u.h", "#\n#ifndef U_H\n#define U_H\nu\n#endif\n#\n")])
    t |> equal(stream(pp), "u")
    t |> equal(inclusions(pp), "\"u.h\":./u.h:none \"u.h\":./u.h:guard")
}

[test(description = "a diagnostic and a pragma ledger entry carry the presumed line and file #line gives their place")]
def test_presumed_place_of_ledgers(t : T?) {
    var pp <- started([("main.c", "#line 100 \"p.c\"\n#pragma foo\n#error e\n")])
    t |> equal(stream(pp), "")
    t |> equal("{pp.names[pp.pragmas[0].pname]}:{int64(pp.pragmas[0].pline)}", "p.c:100")
    t |> equal("{pp.names[pp.diags[0].pname]}:{int64(pp.diags[0].pline)}", "p.c:101")
}

[test(description = "a parameter list ending after '(', after a comma or after a GNU name..., or going on past a variadic parameter, is missing its ')'")]
def test_define_param_list_ends(t : T?) {
    var pp <- started([("main.c", "#define A(\n#define B(x,\n#define C(x...\n#define D(..., y)\n#define E(x... y)\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "E 1:11 missing ')' in macro parameter list | E 2:13 missing ')' in macro parameter list | E 3:15 missing ')' in macro parameter list | E 4:14 missing ')' in macro parameter list | E 5:16 missing ')' in macro parameter list")
    t |> equal(length(pp.macros), 0)
}

[test(description = "an object-like body may hold '#'; a function-like body ending in '#' is an error")]
def test_define_hash_in_body(t : T?) {
    var pp <- started([("main.c", "#define S # x\n#define T(x) x #\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "E 2:17 '#' is not followed by a macro parameter")
    t |> equal(join([for (m in pp.macros); pp_name(pp, m.name)], ","), "S")
}

[test(description = "an object-like body with no space after the name warns as clang's C99 mode does, and is defined")]
def test_define_no_space_after_name(t : T?) {
    var pp <- started([("main.c", "#define NOWS+\n#define NOWS2\"s\"\n#define SP +\n#define FN(x)x\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "W 1:13 ISO C99 requires whitespace after the macro name | W 2:14 ISO C99 requires whitespace after the macro name")
    t |> equal(pp_macro_body_text(pp, pp.macros[pp_macro_index(pp, "NOWS")]), "+")
}

[test(description = "a redefinition differing in kind, variadic marker, parameter count or names, token count, a spelling's length or inner whitespace warns")]
def test_redefinition_differences(t : T?) {
    var pp <- started([("main.c", "#define A() a\n#define A a\n#define V(a...) a\n#define V(a) a\n#define P(a) 1\n#define P(a, b) 1\n#define C 1\n#define C 1 2\n#define N(a) 1\n#define N(b) 1\n#define L 1\n#define L 12\n#define W a+b\n#define W a + b\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "W 2:9 'A' macro redefined | W 4:9 'V' macro redefined | W 6:9 'P' macro redefined | W 8:9 'C' macro redefined | W 10:9 'N' macro redefined | W 12:9 'L' macro redefined | W 14:9 'W' macro redefined")
}

[test(description = "#undef with no name, a non-identifier or `defined` is an error")]
def test_undef_errors(t : T?) {
    var pp <- started([("main.c", "#define defined_not 1\n#undef\n#undef 1\n#undef defined\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "E 2:7 macro name missing | E 3:8 macro name must be an identifier | E 4:8 'defined' cannot be used as a macro name")
}

[test(description = "an absolute name is read as it is, not under the includer's folder; a missing one is clang's fatal error naming it")]
def test_include_absolute(t : T?) {
    var pp <- started([("src/main.c", "#include \"/abs/./a.h\"\n#include \"/abs/none.h\"\n"), ("/abs/a.h", "abs_a\n")], "src/main.c")
    t |> equal(stream(pp), "abs_a")
    t |> equal(inclusions(pp), "\"/abs/./a.h\":/abs/a.h:none \"/abs/none.h\":-:not_found")
    t |> equal(diagnostics(pp), "F 2:10 '/abs/none.h' file not found")
}

[test(description = "a quoted #include_next skips the includer's folder; one in a file found by its quote folder warns and searches the whole path")]
def test_include_next_forms(t : T?) {
    var quoted <- started([("main.c", "#include <x.h>\n"), ("a/x.h", "a_x\n#include_next \"x.h\"\n"), ("b/x.h", "b_x\n")], "main.c", array<string>(), ["a", "b"])
    t |> equal(stream(quoted), "a_x b_x")
    t |> equal(diagnostics(quoted), "")
    var relative <- started([("main.c", "#include \"q.h\"\n"), ("q.h", "#include_next <r.h>\n"), ("inc/r.h", "r\n")], "main.c", array<string>(), ["inc"])
    t |> equal(stream(relative), "r")
    t |> equal(diagnostics(relative), "W 1:2 #include_next in file found relative to primary source file or found by absolute path; will search from start of include path")
}

[test(description = "#include_next searches after the folder of the inclusion, not of the file: a file found in its includer's folder inherits the includer's, as gcc's limits.h -> syslimits.h -> #include_next <limits.h> needs")]
def test_include_next_per_inclusion(t : T?) {
    t |> run("gcc's limits.h pattern reads the next limits.h once, as clang does") @(t : T?) {
        let files <- [("main.c", "#include <limits.h>\nend\n"),
                      ("g1/limits.h", "#ifndef _GCC_LIMITS_H_\n#ifndef _GCC_NEXT_LIMITS_H\n#include \"syslimits.h\"\n#endif\ngcc_limits\n#endif\n"),
                      ("g1/syslimits.h", "#define _GCC_NEXT_LIMITS_H\n#include_next <limits.h>\n#undef _GCC_NEXT_LIMITS_H\n"),
                      ("g2/limits.h", "libc_limits\n")]
        var pp <- started(files, "main.c", array<string>(), ["g1", "g2"])
        t |> equal(stream(pp), "libc_limits gcc_limits end")
        t |> equal(diagnostics(pp), "")
    }
    t |> run("a file found in its includer's folder searches after the includer's folder") @(t : T?) {
        let files <- [("main.c", "#include <x.h>\nend\n"), ("a/x.h", "a_x\n#include \"s.h\"\n"), ("a/s.h", "a_s\n#include_next <x.h>\n"), ("b/x.h", "b_x\n")]
        var pp <- started(files, "main.c", array<string>(), ["a", "b"])
        t |> equal(stream(pp), "a_x a_s b_x end")
        t |> equal(diagnostics(pp), "")
    }
    t |> run("one file reached by two inclusions searches after each inclusion's own folder") @(t : T?) {
        let files <- [("main.c", "#include \"b/y.h\"\n#include <y.h>\n"), ("b/y.h", "#include_next <z.h>\n"), ("a/z.h", "a_z\n"), ("c/z.h", "c_z\n")]
        var pp <- started(files, "main.c", array<string>(), ["a", "b", "c"])
        t |> equal(stream(pp), "a_z c_z")
        t |> equal(diagnostics(pp), "W 1:2 #include_next in file found relative to primary source file or found by absolute path; will search from start of include path")
        t |> equal(length(pp.files), 5)
    }
}

[test(description = "a `..` after a linked folder leads where the link's target says, and one file reached through a link and directly is one file")]
def test_identity_through_link(t : T?) {
    var mem = new PpMemoryProvider()
    mem->link("inc/l", "real/deep")
    mem->add("main.c", "#include <l/x.h>\n#include \"real/deep/x.h\"\n")
    mem->add("real/deep/x.h", "#pragma once\n#include \"../y.h\"\n")
    mem->add("real/y.h", "real_y\n")
    mem->add("inc/y.h", "inc_y\n")
    var pp : Preprocessor
    t |> success(pp_start(pp, mem, "main.c", array<string>(), ["inc"]))
    t |> equal(stream(pp), "real_y")
    t |> equal(inclusions(pp), "<l/x.h>:inc/l/x.h:none \"../y.h\":inc/l/../y.h:none \"real/deep/x.h\":inc/l/x.h:pragma_once")
    t |> equal(join([for (f in pp.files); f.identity], " "), "main.c  real/deep/x.h real/y.h")
}

[test(description = "the fio provider knows a file by its real path: one header reached by a relative and an absolute spelling is one file, for #pragma once and for an include guard")]
def test_identity_relative_absolute(t : T?) {
    let dir = get_full_file_name(path_join(test_temp_dir(), "pp2_identity"))
    mkdir_rec(path_join(dir, "sub"))
    write_text(path_join(dir, "once.h"), "#pragma once\nonce\n")
    write_text(path_join(dir, "guarded.h"), "#ifndef G_H\n#define G_H\nguarded\n#endif\n")
    write_text(path_join(dir, "main.c"), "#include <once.h>\n#include \"{dir}/once.h\"\n#include \"sub/../once.h\"\n#include <guarded.h>\n#include \"{dir}/guarded.h\"\nend\n")
    var error : string
    let rel = relative(dir, getcwd(), error)
    t |> equal(error, "")
    var pp : Preprocessor
    t |> success(pp_start(pp, new PpFioProvider(), path_join(dir, "main.c"), array<string>(), [rel]))
    t |> equal(stream(pp), "once guarded end")
    let skips <- [for (inc in pp.inclusions); "{inc.skip}"]
    t |> equal(join(skips, " "), "none pragma_once pragma_once none guard")
    t |> equal(length(pp.files), 4)
}

[test(description = "#import reads a file once: a later #import or #include of it is skipped, as clang marks it include-once")]
def test_import(t : T?) {
    var pp <- started([("main.c", "#include \"i.h\"\n#import \"i.h\"\n#import \"j.h\"\n#import \"j.h\"\n#include \"j.h\"\n#import\n#import \"k.h\"\n#include \"k.h\"\n"),
                       ("i.h", "i\n"), ("j.h", "j\n"), ("k.h", "k\n")])
    t |> equal(stream(pp), "i j k")
    t |> equal(inclusions(pp), "\"i.h\":./i.h:none \"i.h\":./i.h:pragma_once \"j.h\":./j.h:none \"j.h\":./j.h:pragma_once \"j.h\":./j.h:pragma_once \"k.h\":./k.h:none \"k.h\":./k.h:pragma_once")
    t |> equal(diagnostics(pp), "E 6:8 expected \"FILENAME\" or <FILENAME>")
}

[test(description = "a file that exists but cannot be read is a fatal error naming it, recorded as not found, and the unit ends there")]
def test_include_read_fails(t : T?) {
    var pp : Preprocessor
    t |> success(pp_start(pp, new ReadFailsProvider(), "main.c", array<string>(), array<string>()))
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "F 1:10 cannot read './x.h'")
    t |> equal(inclusions(pp), "\"x.h\":-:not_found")
}

[test(description = "with no expansion set, a macro in an #if line is a name worth 0, and the evaluator's errors - defined of a non-name, an unclosed defined(, trailing tokens - are placed at their tokens")]
def test_if_hook_errors(t : T?) {
    var pp <- started([("main.c", "#define X 2\n#if X\na\n#endif\n#if 10\nb\n#endif\n#if defined 1\nc\n#endif\n#if defined(X Y\nd\n#endif\n#if 1 && 0\ne\n#endif\n#if 1 2\nf\n#endif\n")])
    t |> equal(stream(pp), "b")
    t |> equal(diagnostics(pp), "E 8:13 macro name must be an identifier | E 11:15 missing ')' after 'defined' | E 17:7 token is not a valid binary operator in a preprocessor subexpression")
}

[test(description = "a #pragma pack read by clang's grammar: each malformed form gets clang's warning at clang's column and an ignored ledger entry, the line clang's -E prints, the alignment kept")]
def test_pack_malformed(t : T?) {
    var pp <- started([("main.c", "#pragma pack(push\n#pragma pack 4)\n#pragma pack(foo)\n#pragma pack(push 1 2)\n#pragma pack(push, \"s\")\n#pragma pack(4 4)\n#pragma pack(,)\n#pragma pack(push, 4, id2)\n#pragma pack(push, a, b)\n#pragma pack(4) x\n#pragma pack(show, 1)\n#pragma pack\n")])
    t |> equal(stream(pp), "")
    t |> equal(pack_rows(pp), join([for (_ in range(12)); "ignored 0  -> 0"], " | "))
    t |> equal(diagnostics(pp), "W 1:18 missing ')' after '#pragma pack' - ignoring | W 2:14 missing '(' after '#pragma pack' - ignoring | W 3:14 unknown action for '#pragma pack' - ignored | W 4:19 missing ')' after '#pragma pack' - ignoring | W 5:20 expected integer or identifier in '#pragma pack' - ignored | W 6:16 missing ')' after '#pragma pack' - ignoring | W 7:14 missing ')' after '#pragma pack' - ignoring | W 8:21 missing ')' after '#pragma pack' - ignoring | W 9:23 expected integer or identifier in '#pragma pack' - ignored | W 10:17 extra tokens at end of '#pragma pack' - ignored | W 11:18 missing ')' after '#pragma pack' - ignoring | W 12:13 missing '(' after '#pragma pack' - ignoring")
}

[test(description = "#pragma ms_struct and #pragma options align= read by clang's handlers: on, off and reset are entries that set or clear ms_struct and keep the alignment, `options align=` shares the pack stack as `align=` does, and each malformed form is clang's compile warning at clang's column and no entry (clang 22.1.8 -fsyntax-only, probe d1/malformed.c; -E raises none)")]
def test_ms_struct_and_options(t : T?) {
    var pp <- started([("main.c", "#pragma ms_struct=on\n#pragma ms_struct on x\n#pragma ms_struct\n#pragma ms_struct bogus\n#pragma ms_struct on\n#pragma ms_struct reset\n#pragma options align=bogus\n#pragma options\n#pragma options x\n#pragma options align\n#pragma options align=\n#pragma options align=packed x\n#pragma options=x\n#pragma options align=reset\n#pragma options align=packed\n#pragma options align=reset\n")])
    t |> equal(stream(pp), "")
    t |> equal(pack_rows(pp), "ms_struct 0  -> 0 | ms_struct 0  -> 0 | push 1  -> 1 | pop 0  -> 0")
    t |> equal([for (e in pp.packs); e.ms_on], [true, false, false, false])
    t |> equal(diagnostics(pp), ("W 1:18 incorrect use of '#pragma ms_struct on|off' - ignored | W 2:22 extra tokens at end of '#pragma ms_struct' - ignored | " +
                                 "W 3:18 incorrect use of '#pragma ms_struct on|off' - ignored | W 4:19 incorrect use of '#pragma ms_struct on|off' - ignored | " +
                                 "W 7:23 invalid alignment option in '#pragma options align' - ignored | W 8:16 expected 'align' following '#pragma options' - ignored | " +
                                 "W 9:17 expected 'align' following '#pragma options' - ignored | W 10:22 expected '=' following '#pragma options align' - ignored | " +
                                 "W 11:23 expected identifier in '#pragma options' - ignored | W 12:30 extra tokens at end of '#pragma options' - ignored | " +
                                 "W 13:16 expected 'align' following '#pragma options' - ignored | W 14:9 #pragma options align=reset failed: stack empty"))
}

[test(description = "pack(show) keeps the alignment in force and shows it, 8 for none, pop with a value sets it, a pop on an empty stack warns as clang does and keeps it, a pop of an unknown tag keeps it, a pop with both a tag and a value warns before the empty stack's; each a warning of clang's compile, which its -E does not raise (clang 22 -fsyntax-only)")]
def test_pack_stack_edges(t : T?) {
    var pp <- started([("main.c", "#pragma pack(pop)\n#pragma pack(8)\n#pragma pack(show)\n#pragma pack(push, 1)\n#pragma pack(pop, 2)\n#pragma pack(push, t, 4)\n#pragma pack(pop, nosuch)\n#pragma pack(pop, t, 1)\n")])
    t |> equal(stream(pp), "")
    t |> equal(pack_rows(pp), "pop 0  -> 0 | set 8  -> 8 | show 0  -> 8 | push 1  -> 1 | pop 2  -> 2 | push 4 t -> 4 | pop 0 nosuch -> 4 | pop 1 t -> 1")
    t |> equal(diagnostics(pp), "W 1:9 #pragma pack(pop, ...) failed: stack empty | W 3:9 value of #pragma pack(show) == 8 | W 8:9 specifying both a name and alignment to 'pop' is undefined")
    t |> equal([for (d in pp.diags); d.compile], [true, true, true])
    var empty_pop <- started([("main.c", "#pragma pack(pop, t, 1)\n#pragma pack(show)\n#pragma pack(2)\n#pragma pack(show)\n")])
    stream(empty_pop)
    t |> equal(diagnostics(empty_pop), ("W 1:9 specifying both a name and alignment to 'pop' is undefined | W 1:9 #pragma pack(pop, ...) failed: stack empty | " +
                                        "W 2:9 value of #pragma pack(show) == 1 | W 4:9 value of #pragma pack(show) == 2"))
}

[test(description = "push_macro of a wide string or with trailing tokens is malformed; popping a name saved undefined leaves it undefined to #ifdef")]
def test_push_pop_macro_edges(t : T?) {
    var pp <- started([("main.c", "#pragma push_macro(L\"A\")\n#pragma push_macro(\"A\") x\n#pragma push_macro(\"U\")\n#define U\n#pragma pop_macro(\"U\")\n#ifdef U\nu\n#endif\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "E 1:9 pragma push_macro requires a parenthesized string")
}

[test(description = "tokens after #pragma once warn, and the file is still read once")]
def test_pragma_once_extra_tokens(t : T?) {
    var pp <- started([("main.c", "#include \"a.h\"\n#include \"a.h\"\n"), ("a.h", "#pragma once junk\na\n")])
    t |> equal(stream(pp), "a")
    t |> equal(diagnostics(pp), "W 1:14 extra tokens at end of #pragma once directive")
}

[test(description = "a #line file name reads \\\\ and \\\" as one character each")]
def test_line_name_escapes(t : T?) {
    var pp <- started([("main.c", "#line 5 \"a\\\\b\\\".c\"\nx\n")])
    t |> success(pp_next_token(pp))
    t |> equal(pp.names[pp.tok.pname], "a\\b\".c")
    t |> equal(pp.tok.pline, 5u)
}

[test(description = "a function-like predefined entry is defined with its parameters; an entry that is no definition is an error and skipped")]
def test_predefined_entries(t : T?) {
    var pp <- started([("main.c", "x\n")], "main.c", ["F(a, b)=a+b", "1BAD", "OK"])
    t |> equal(stream(pp), "x")
    t |> equal(diagnostics(pp), "E 0:0 not a macro definition: 1BAD")
    let f := pp.macros[pp_macro_index(pp, "F")]
    t |> success(f.function_like)
    t |> equal(join([for (p in f.params); pp_name(pp, p)], ","), "a,b")
    t |> equal(pp_macro_body_text(pp, f), "a+b")
    t |> success(pp_macro_index(pp, "OK") >= 0)
}

[test(description = "the providers answer for their own files only: memory reads no unknown path, fio sees no folder as a file; the main path is normalized")]
def test_provider_edges(t : T?) {
    var mem = new PpMemoryProvider()
    mem->add("a.c", "a\n")
    var bytes : array<uint8>
    t |> success(!mem->read("b.c", bytes))
    t |> equal(mem->identity("/x/./y/../z.h"), "/x/z.h")
    var fio = new PpFioProvider()
    let dir = own_include_dir()
    t |> success(!fio->exists(dir))
    t |> success(fio->exists("{dir}/stdio.h"))
    var folder : Preprocessor
    t |> success(!pp_start(folder, fio, dir, array<string>(), array<string>()))
    var dotted <- started([("main.c", "m\n")], "./main.c")
    t |> equal(stream(dotted), "m")
    // clang names the main file as given, its `.` components kept (`__FILE__` is `./main.c`)
    t |> equal(dotted.files[0].path, "./main.c")
}

// the bytes of `span` as a string
def private span_text(span : tuple<data : uint8 const?; len : int>) : string {
    return build_string() $(var out) {
        for (i in range(span.len)) {
            out |> write_char(int(unsafe(span.data[i])))
        }
    }
}

[test(description = "a token's spelling outlives its file: the tokens of an included file, kept past the include's end and more reads, are spelled from the buffer the unit keeps, splices removed")]
def test_spelling_outlives_file(t : T?) {
    var pp <- started([("main.c", "#include \"h.h\"\nafter more\n"), ("h.h", "in\\\nside 42 \"s\"\n")])
    var kept : array<PpOutToken>
    while (pp_next_token(pp)) {
        kept |> push(pp.tok)
        let spelled = pp_token_spelling(pp)
        t |> equal(span_text(pp_token_span(pp)), spelled)
    }
    t |> equal(join([for (k in kept); pp_spelling_of(pp, k)], " "), "inside 42 \"s\" after more")
    t |> equal(join([for (k in kept); span_text(pp_span_of(pp, k))], " "), "inside 42 \"s\" after more")
    t |> equal(length(pp.closed), 2)
    t |> success(kept[0].buffer != kept[3].buffer)
    t |> equal(kept[0].spelled, PpSpelled.source)
    t |> equal("{kept[0].at} {kept[0].len} {kept[0].tok.len}", "0 6 8")
}

[test(description = "a preprocessed unit read as the C tokens read it: each token's presumed file and line from the line markers, its column and its kept spelling, with no marker re-read by the reader")]
def test_preprocessed_stream(t : T?) {
    var pp <- started([("x.i", "# 1 \"x.c\"\n# 1 \"<built-in>\" 1\n# 1 \"x.c\" 2\nint a;\n# 5 \"h.h\" 1\nlong  b;\n# 2 \"x.c\" 2\nc\n")], "x.i")
    var kept : array<PpOutToken>
    while (pp_next_token(pp)) {
        kept |> push(pp.tok)
    }
    let placed <- [for (k in kept); "{pp_spelling_of(pp, k)}@{pp.names[k.pname]}:{int64(k.pline)}:{k.tok.col}"]
    t |> equal(join(placed, " "), "int@x.c:1:1 a@x.c:1:5 ;@x.c:1:6 long@h.h:5:1 b@h.h:5:7 ;@h.h:5:8 c@x.c:2:1")
    t |> equal(diagnostics(pp), "")
}

[test(description = "the directive layer follows clang's diagnostics: a #line operand that is no number asks for a positive integer, __VA_OPT__ in a macro that is not variadic warns at each occurrence")]
def test_clang_directive_messages(t : T?) {
    var line <- started([("main.c", "#line \"x\"\n#line 0x10\n")])
    stream(line)
    t |> equal(diagnostics(line), "E 1:7 #line directive requires a positive integer argument | E 2:8 #line directive requires a simple digit sequence")
    var va_opt <- started([("main.c", "#define F(x) #__VA_OPT__(x) __VA_OPT__(y)\n#define G(...) __VA_OPT__(x)\n")])
    stream(va_opt)
    t |> equal(diagnostics(va_opt), "W 1:15 __VA_OPT__ can only appear in the expansion of a variadic macro | W 1:29 __VA_OPT__ can only appear in the expansion of a variadic macro")
}

[test(description = "a macro defined, and a diagnostic met, in a group an #if chose belong to that group alone; the directive lines are counted in skipped groups too")]
def test_chosen_groups(t : T?) {
    var pp <- started([("main.c", "#define A 1\n#if X > 1\n#define B 2\n#else\n#define C 3\n#error in\n#endif\n#define D 4\n#error out\nz\n")])
    t |> equal(stream(pp), "z")
    t |> equal(join([for (m in pp.macros); pp_name(pp, m.name)], " "), "A C D")
    t |> equal(join([for (d in pp.diags); d.what], " | "), "in | out")
    var counted <- started([("main.c", "#if 1\n#endif\n#define g(x) x\n#if 0\n#elif 1\n#endif\n")])
    stream(counted)
    t |> equal(counted.directives_read, 6)
}

[test(description = "with no expansion set, a #line whose operand names no macro is no unexpanded line: clang reads it the same, an error, so nothing is left to PP.3")]
def test_line_undefined_name_not_marked(t : T?) {
    var pp <- started([("main.c", "a\n#line N\nb\n")])
    t |> equal(stream(pp), "a b")
    t |> equal(diagnostics(pp), "E 2:7 #line directive requires a positive integer argument")
    t |> equal(length(pp.unexpanded), 0)
}

// every lexer diagnostic, `<file>:<line>:<col> <what>`, `skipped` after one met in a skipped group, a `|` between them
def private lexer_diagnostics(pp : Preprocessor) : string {
    let parts <- [for (d in pp.lx.diags); "{d.file}:{d.line}:{d.col} {d.what}{d.skipped ? " skipped" : ""}"]
    return join(parts, " | ")
}

[test(description = "a lexer diagnostic met in a skipped group is marked skipped, as clang does not diagnose a group it skips: a bad byte on the line after #if 0, inside it and in a nested conditional, an unterminated comment; one on the line after #else, in an included file and on the line after the #include is not, the header's met first (clang 22: h.h:1:3 before main.c:12:1)")]
def test_lexer_diags_in_skipped_groups(t : T?) {
    var pp <- started([("main.c", "a \xff\n#if 0\n\xff b\nc \xff\n#if 1\n\xff\n#endif\n#else\n\xff d\n#endif\n#include \"h.h\"\n\xff e\n#if 0\n/* open\n"),
                       ("h.h", "h \xff\n")])
    t |> equal(stream(pp), "a \xff \xff d h \xff \xff e")
    t |> equal(lexer_diagnostics(pp), ("0:1:3 source file is not valid UTF-8 | 0:3:1 source file is not valid UTF-8 skipped | 0:4:3 source file is not valid UTF-8 skipped | " +
                                       "0:6:1 source file is not valid UTF-8 skipped | 0:9:1 source file is not valid UTF-8 | 2:1:3 source file is not valid UTF-8 | " +
                                       "0:12:1 source file is not valid UTF-8 | 0:14:1 unterminated /* comment skipped"))
    t |> equal(diagnostics(pp), "E 13:2 unterminated conditional directive")
}

[test(description = "a lexer diagnostic on the line after an #include is met after the included file's, as clang reads the header before that line (clang 22: h.h:2:3 unterminated comment, h.h:1:2 unterminated conditional, then main.c:2:1)")]
def test_lexer_diag_after_include_met_after_the_header(t : T?) {
    var pp <- started([("main.c", "#include \"h.h\"\n\xff\n"), ("h.h", "#if 1\nx /* open\n")])
    t |> equal(stream(pp), "x \xff")
    t |> equal(lexer_diagnostics(pp), "2:2:3 unterminated /* comment | 0:2:1 source file is not valid UTF-8")
    t |> equal(diagnostics(pp), "E 1:2 unterminated conditional directive")
}

[test(description = "with nested includes, each includer's line after its #include is diagnosed after its header's and before its own includer's: main.c -> a.h -> b.h with a bad byte after each #include gives b.h's, then a.h's, then main.c's (clang 22: b.h:1:3, a.h:2:1, main.c:2:1)")]
def test_lexer_diags_nested_includes_held_per_frame(t : T?) {
    var pp <- started([("main.c", "#include \"a.h\"\n\xff\n"), ("a.h", "#include \"b.h\"\n\xff\n"), ("b.h", "h \xff\n")])
    t |> equal(stream(pp), "h \xff \xff \xff")
    t |> equal(lexer_diagnostics(pp), "3:1:3 source file is not valid UTF-8 | 2:2:1 source file is not valid UTF-8 | 0:2:1 source file is not valid UTF-8")
}

[test(description = "a lexer diagnostic carries the presumed line and file #line gives its place, kept when the header it was met in closes in the same read, and the includer's for the token after an #include line, met after the header's (clang 22: p.h:51:1, then m.c:21:1)")]
def test_lexer_diag_presumed_place(t : T?) {
    var pp <- started([("main.c", "#line 20 \"m.c\"\n#include \"h.h\"\n\xff z\n"), ("h.h", "#line 50 \"p.h\"\nh\n/* open")])
    t |> success(pp_next_token(pp))
    t |> equal(pp_token_spelling(pp), "h")
    t |> success(pp_next_token(pp))
    t |> equal(pp_token_spelling(pp), "\xff")
    let shown <- [for (d in pp.lx.diags); "{pp.names[d.pname]}:{int64(d.pline)} {d.line}:{d.col} {d.what}"]
    t |> equal(join(shown, " | "), "p.h:51 3:1 unterminated /* comment | m.c:21 3:1 source file is not valid UTF-8")
}

[test(description = "an unterminated conditional is placed at its #if and raised past the last byte of the file that left it open, an included one too; an unterminated comment's end counted; a directive diagnostic is raised at the token the reader stands on")]
def test_unterminated_conditional_raised_at_end(t : T?) {
    var pp <- started([("main.c", "#include \"h.h\"\n#if 1\nx\n"), ("h.h", "#ifdef A\n#else\n\n")])
    t |> equal(stream(pp), "x")
    let shown <- [for (d in pp.diags); "{d.file}:{d.line}:{d.col} raised {d.raised.file}:{d.raised.offset}:{d.raised.line}:{d.raised.col} {d.what}"]
    t |> equal(join(shown, " | "), ("2:1:2 raised 2:16:4:1 unterminated conditional directive | " +
                                    "0:2:2 raised 0:23:4:1 unterminated conditional directive"))
    var comment <- started([("main.c", "#if 1\n/* open\nmore")])
    stream(comment)
    t |> equal("{comment.diags[0].raised.offset}:{comment.diags[0].raised.line}:{comment.diags[0].raised.col}", "18:3:5")
    var direct <- started([("main.c", "#bogus x\ny\n")])
    stream(direct)
    t |> equal("{direct.diags[0].line}:{direct.diags[0].col} raised {direct.diags[0].raised.line}:{direct.diags[0].raised.col}", "1:2 raised 1:2")
}

[test(description = "#pragma GCC poison makes each later use of its names clang's error - in the text, a later macro body, #ifdef, defined, #undef, a #define's name, an #elif line evaluated and another pragma - but not in a skipped group or a repeated poison; a defined macro warns, a token that is no name is an error ending the list; no ledger entry")]
def test_pragma_poison(t : T?) {
    var pp <- started([("main.c", ("#define OLD foo\n#pragma GCC poison foo bar\nint foo;\n#define AFTER bar\n#ifdef foo\n#endif\n#if defined(bar)\n#endif\n" +
                                   "#undef foo\n#define foo 1\n#if 0\nfoo\n#endif\n#pragma GCC poison foo\n#pragma GCC poison OLD\n#pragma GCC poison a \"s\" c\n" +
                                   "c a\n#pragma weird foo\n#pragma GCC poison zz\n#if 0\n#elif defined(zz)\n#endif\n#pragma clang poison zed\nzed\n#pragma GCC poison\n"))])
    t |> equal(stream(pp), "int foo ; c a zed")
    t |> equal(diagnostics(pp), ("E 3:5 attempt to use a poisoned identifier | E 4:15 attempt to use a poisoned identifier | " +
                                 "E 5:8 attempt to use a poisoned identifier | E 7:13 attempt to use a poisoned identifier | " +
                                 "E 9:8 attempt to use a poisoned identifier | E 10:9 attempt to use a poisoned identifier | " +
                                 "W 15:20 poisoning existing macro | E 16:22 can only poison identifier tokens | " +
                                 "E 17:3 attempt to use a poisoned identifier | E 18:15 attempt to use a poisoned identifier | " +
                                 "E 21:15 attempt to use a poisoned identifier | E 24:1 attempt to use a poisoned identifier"))
    t |> equal(pragma_rows(pp), "18:2@5 weird foo")
}

// every lexer diagnostic, `<line>:<col> <what>` and its marks, `skipped`, `directive` and `undecided`, a `|` between them
def private lexer_marks(pp : Preprocessor) : string {
    let parts <- [for (d in pp.lx.diags); "{d.line}:{d.col} {d.what}{d.skipped ? " skipped" : ""}{d.directive ? " directive" : ""}{d.undecided ? " undecided" : ""}"]
    return join(parts, " | ")
}

[test(description = "a UCN clang refuses is its error on a directive's line too, and in a skipped group too but for digits past 32 bits, as clang diagnoses it; an invalid UTF-8 byte on a directive's line stays marked so")]
def test_refused_ucn_marks(t : T?) {
    var pp <- started([("main.c", "#define m\\u0024n 1\n#if 0\na\\u0024b caf\\u\{1000000e9\}\n#endif\n#define q \xff\n#ifdef r\\u\{D800\}\n#endif\n")])
    t |> equal(stream(pp), "")
    t |> equal(lexer_marks(pp), ("1:10 character '$' cannot be specified by a universal character name | " +
                                 "3:2 character '$' cannot be specified by a universal character name | 3:14 hex escape sequence out of range skipped | " +
                                 "5:11 source file is not valid UTF-8 directive | 6:9 invalid universal character"))
}

[test(description = "a named UCN clang does not know is its error on a directive's line and none in a skipped group, one naming a control or basic character is its error in a skipped group too (clang 22 -E: 1:13, 3:13, 3:22)")]
def test_named_ucn_marks(t : T?) {
    var pp <- started([("main.c", "#define Q\\N\{BOGUS\} 1\n#if 0\nx\\N\{BOGUS\} x\\N\{NULL\} \\N\{LATIN CAPITAL LETTER A\}\n#endif\n")])
    t |> equal(stream(pp), "")
    t |> equal(lexer_marks(pp), ("1:13 'BOGUS' is not a valid Unicode character name | 3:5 'BOGUS' is not a valid Unicode character name skipped | " +
                                 "3:13 universal character name refers to a control character | 3:22 character 'A' cannot be specified by a universal character name"))
}

[test(description = "a raw string clang refuses is its error on a directive's line too, and none in a skipped group, as clang lexes a skipped group raw (clang 22 -E: one error, 1:16)")]
def test_refused_raw_string_marks(t : T?) {
    var pp <- started([("main.c", "#define F R\"q\";\n#if 0\ne = R\"a\";\n#endif\nF\n")])
    t |> equal(stream(pp), "F")
    t |> equal(lexer_marks(pp), ("1:16 invalid newline character in raw string delimiter; use PREFIX( )PREFIX to delimit raw string | " +
                                 "3:10 invalid newline character in raw string delimiter; use PREFIX( )PREFIX to delimit raw string skipped"))
}

[test(description = "an #elif or #else line ending an active group is read as that group's, as clang reads it: a poisoned name on it is an error and its bad byte is not skipped; the line of one ending a skipped group or met in one stays quiet")]
def test_elif_else_after_active_group_read_active(t : T?) {
    var pp <- started([("main.c", ("#pragma GCC poison zap\n#if 1\n#elif zap \xff\n#endif\n#if 1\n#else zap \xff\n#endif\n#if 0\n#elif 1\n#else zap\n#endif\n" +
                                   "#if 1\n#elif 1\n#else zap \xff\n#endif\n#if 0\n#if 1\n#else zap\n#endif\n#endif\n"))])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), ("E 3:7 attempt to use a poisoned identifier | E 6:7 attempt to use a poisoned identifier | " +
                                 "W 6:7 extra tokens at end of #else directive | E 10:7 attempt to use a poisoned identifier | " +
                                 "W 10:7 extra tokens at end of #else directive"))
    t |> equal(lexer_marks(pp), ("3:11 source file is not valid UTF-8 directive | 6:11 source file is not valid UTF-8 directive | " +
                                 "14:11 source file is not valid UTF-8 skipped directive"))
}

[test(description = "an #error or #warning line is read raw, as clang reads it: a poisoned name in its message is no error")]
def test_error_warning_lines_raw(t : T?) {
    var pp <- started([("main.c", "#pragma GCC poison zap\n#warning zap here\n#error zap\nzap\n")])
    t |> equal(stream(pp), "zap")
    t |> equal(diagnostics(pp), "W 2:2 zap here | E 3:2 zap | E 4:1 attempt to use a poisoned identifier")
}

[test(description = "an #error or #warning line is read to its end as clang reads it, no token lexed: a raw string on it is no error and one nothing closes ends with the line, a comment opening on it is message text, the message is the line past its leading blanks (clang 22 -E)")]
def test_error_warning_lines_read_to_their_end(t : T?) {
    var pp <- started([("main.c", ("#warning R\"a b\"\nint x;\n#warning R\"q(\nint y;\n#warning    a   b  // c /* d\nint z; */ int w;\n" +
                                   "#error R\"a b\"\nint v;\n"))])
    t |> equal(stream(pp), "int x ; int y ; int z ; * / int w ; int v ;")
    t |> equal(diagnostics(pp), "W 1:2 R\"a b\" | W 3:2 R\"q( | W 5:2 a   b  // c /* d | E 7:2 R\"a b\"")
    t |> equal(lexer_marks(pp), "")
}

[test(description = "a bad byte on an active directive's line is marked directive, as clang does not diagnose it; one in the text is not, and an unterminated comment on a directive's line is no directive mark")]
def test_lexer_diag_directive_mark(t : T?) {
    var pp <- started([("main.c", "#define X 1 \xff\n#pragma foo \xff\n#include \xff\n\xff y\n#define Y /* open\n")])
    t |> equal(stream(pp), "\xff y")
    t |> equal(lexer_marks(pp), ("1:13 source file is not valid UTF-8 directive | 2:13 source file is not valid UTF-8 directive | " +
                                 "3:10 source file is not valid UTF-8 directive | 4:1 source file is not valid UTF-8 | 5:11 unterminated /* comment"))
}

[test(description = "a lexer diagnostic met on a #line line keeps the presumed place the line had; the next line's takes the new one")]
def test_lexer_diag_on_line_directive_old_place(t : T?) {
    var pp <- started([("main.c", "int a;\n#line 100 \"z.c\" /* open\nmore\n")])
    stream(pp)
    let shown <- [for (d in pp.lx.diags); "{pp.names[d.pname]}:{int64(d.pline)} {d.line}:{d.col} {d.what}"]
    t |> equal(join(shown, " | "), "main.c:2 2:17 unterminated /* comment")
    var next <- started([("main.c", "#line 100 \"z.c\"\n\xff\n")])
    stream(next)
    let moved <- [for (d in next.lx.diags); "{next.names[d.pname]}:{int64(d.pline)} {d.line}:{d.col}"]
    t |> equal(join(moved, " | "), "z.c:100 2:1")
}

[test(description = "an unterminated comment opening on a directive's line is the line's, as clang reads it with the line: not skipped though the directive opens a skipped group; one opening on the line after #if 0 is skipped")]
def test_unterminated_comment_on_directive_line(t : T?) {
    for (text in ["#if 0 /* open", "#ifdef NOPE /* open", "#if 1\n#else /* open", "#if 1\n#elif 1 /* open", "#if 0\n#else /* open"]) {
        var pp <- started([("main.c", text)])
        stream(pp)
        t |> equal(length(pp.lx.diags), 1, text)
        t |> success(!pp.lx.diags[0].skipped, "{text}: {lexer_marks(pp)}")
    }
    var after <- started([("main.c", "#if 0\n/* open")])
    stream(after)
    t |> equal(lexer_marks(after), "2:1 unterminated /* comment skipped")
}

[test(description = "a lexer diagnostic met in a group an undecided conditional chose is marked undecided, the skipped group too, since clang may read it; one after its #endif is not")]
def test_lexer_diag_undecided_mark(t : T?) {
    var pp <- started([("main.c", "#define N 1\n#if N\n\xff a\n#endif\n\xff b\n")])
    stream(pp)
    t |> equal(lexer_marks(pp), "3:1 source file is not valid UTF-8 skipped undecided | 5:1 source file is not valid UTF-8")
}

[test(description = "a lexer diagnostic on the line after an #include inside a group an undecided conditional took is marked undecided when the includer resumes, after the header's (also undecided); one after the #endif is not (the order is clang 22's with the group taken, #if N: h.h:1:3, main.c:4:1, main.c:6:1)")]
def test_lexer_diag_held_in_undecided_group(t : T?) {
    var pp <- started([("main.c", "#define N 1\n#if !N\n#include \"h.h\"\n\xff a\n#endif\n\xff b\n"), ("h.h", "h \xff\n")])
    t |> equal(stream(pp), "h \xff \xff a \xff b")
    t |> equal(lexer_marks(pp), "1:3 source file is not valid UTF-8 undecided | 4:1 source file is not valid UTF-8 undecided | 6:1 source file is not valid UTF-8")
}

[test(description = "#pragma GCC poison passes over __VA_ARGS__ and __VA_OPT__, as clang does: a variadic body using them is no error")]
def test_poison_va_args_passed_over(t : T?) {
    var pp <- started([("main.c", "#pragma GCC poison __VA_ARGS__ __VA_OPT__\n#define F(...) __VA_OPT__(,) __VA_ARGS__\nF(x)\n")])
    t |> equal(stream(pp), "F ( x )")
    t |> equal(diagnostics(pp), "")
}

[test(description = "#pragma GCC error and GCC warning are an error and a warning at the pragma's kind with the value of their plain string literals, joined, parenthesized or not; any other form is clang's error at clang's token; #pragma clang warning stays a ledger entry")]
def test_pragma_gcc_message(t : T?) {
    var pp <- started([("main.c", ("#pragma GCC error \"boom here\"\n#pragma GCC warning (\"x\\\"y\\tz\" \"!\")\n#pragma GCC error\n#pragma GCC warning L\"wide\"\n" +
                                   "#pragma GCC error (\"a\" x)\n#pragma GCC warning \"a\" )\n#pragma GCC warning (\n#pragma GCC error (\"a\"\n" +
                                   "#pragma GCC warning (42)\n#pragma clang warning \"kept\"\n#pragma GCC warning \"\\101\\x42\"\n"))])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), ("E 1:13 boom here | W 2:13 x\"y\tz! | E 3:13 pragma error requires parenthesized string | " +
                                 "E 4:13 pragma warning requires parenthesized string | E 5:24 pragma error requires parenthesized string | " +
                                 "E 6:25 pragma warning requires parenthesized string | E 7:22 expected string literal in pragma warning | " +
                                 "E 8:23 pragma error requires parenthesized string | E 9:22 expected string literal in pragma warning | W 11:13 AB"))
    t |> equal(pragma_rows(pp), "10:2@0 clang warning \"kept\"")
}

[test(description = "a bad byte on the line of a directive that opens a skipped group is read with that line, not the group: clang lexes it (its 'extra tokens at end of #ifdef' warning at 1:13), so the diagnostic is not skipped; the line after is")]
def test_lexer_diag_on_skip_opening_line(t : T?) {
    var pp <- started([("main.c", "#ifdef NOPE \xff\n\xff\n#endif\n")])
    t |> equal(stream(pp), "")
    t |> equal(lexer_diagnostics(pp), "0:1:13 source file is not valid UTF-8 | 0:2:1 source file is not valid UTF-8 skipped")
    t |> equal(diagnostics(pp), "W 1:13 extra tokens at end of #ifdef directive")
}

[test(description = "a poisoned name as an #include operand is clang's error at it: the header-name read passes its token through consumed")]
def test_poison_include_operand(t : T?) {
    var pp <- started([("main.c", "#pragma GCC poison foo\n#include foo\nx\n")])
    t |> equal(stream(pp), "x")
    t |> success(starts_with(diagnostics(pp), "E 2:10 attempt to use a poisoned identifier | "), diagnostics(pp))
}

[test(description = "#elifdef and #elifndef after an untaken group read their name as an active group's: a poisoned one is clang's error at it")]
def test_poison_elifdef_evaluated(t : T?) {
    var pp <- started([("main.c", "#pragma GCC poison foo\n#if 0\n#elifdef foo\n#endif\n#if 0\n#elifndef foo\n#endif\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "W 3:2 use of a '#elifdef' directive is a C23 extension | E 3:10 attempt to use a poisoned identifier | W 6:2 use of a '#elifndef' directive is a C23 extension | E 6:11 attempt to use a poisoned identifier")
}

[test(description = "#pragma GCC and #pragma clang alone are ledger entries, no poison or message: the two-token guards hold")]
def test_pragma_gcc_clang_alone(t : T?) {
    var pp <- started([("main.c", "#pragma GCC\n#pragma clang\nint x;\n")])
    t |> equal(stream(pp), "int x ;")
    t |> equal(diagnostics(pp), "")
    t |> equal(pragma_rows(pp), "1:2@0 GCC | 2:2@0 clang")
}

[test(description = "#pragma GCC dependency <name> searches the include path as #include <name> does: found in inc is no error, not found is fatal (clang -Iinc)")]
def test_pragma_dependency_angled(t : T?) {
    var pp <- started([("main.c", "#pragma GCC dependency <h.h>\n#pragma GCC dependency <none.h>\nx\n"), ("inc/h.h", "")], "main.c", array<string>(), array<string>("inc"))
    t |> equal(stream(pp), "")
    t |> equal(join([for (d in pp.diags); "{d.line} {d.what}"], " | "), "2 'none.h' file not found")
}


[test(description = "#pragma GCC dependency \"\" is clang's error 'empty filename' at the name, and the unit reads on")]
def test_pragma_dependency_empty_name(t : T?) {
    var pp <- started([("main.c", "#pragma GCC dependency \"\"\nx\n")])
    t |> equal(stream(pp), "x")
    t |> equal(join([for (d in pp.diags); "{d.line}:{d.col} {d.what}"], " | "), "1:24 empty filename")
}

[test(description = "#pragma GCC dependency's errors stand at the name as clang places them: a file not found at its name, an unclosed < at the <")]
def test_pragma_dependency_clang_columns(t : T?) {
    var pp <- started([("main.c", "#pragma GCC dependency <h.h\n#pragma GCC dependency \"none.h\"\n")])
    stream(pp)
    t |> equal(join([for (d in pp.diags); "{d.line}:{d.col} {d.what}"], " | "), "1:24 expected \"FILENAME\" or <FILENAME> | 2:24 'none.h' file not found")
}

[test(description = "a __VA_OPT__ whose ) is missing after a number: clang 22 names the token <numeric_constant>")]
def test_va_opt_missing_paren_after_number(t : T?) {
    var pp <- started([("main.c", "#define N(x,...) __VA_OPT__(1\n#define M(x,...) __VA_OPT__(a 1\n")])
    stream(pp)
    t |> equal(join([for (d in pp.diags); "{d.line} {d.what}"], " | "), "1 missing ')' after <numeric_constant> | 2 missing ')' after <numeric_constant>")
}

[test(description = "#pragma GCC warning and GCC error read their literals as clang's string parser reads them - an unknown escape's warning and an escape's error at its backslash, a raw invalid byte's warning at it, a refused UCN dropping the message - and print the value as clang prints source text: NUL as <U+0000>, a byte that starts no UTF-8 character as <FF> (clang 22 -E)")]
def test_pragma_gcc_message_read_as_clang(t : T?) {
    var pp <- started([("main.c", "#pragma GCC warning \"a\\qb\\0c\\777\\x80\"\n#pragma GCC error (\"x\\u0001\" \"y\")\n#pragma GCC warning \"\x80z\\u03b1\"\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), ("W 1:23 unknown escape sequence '\\q' | E 1:29 octal escape sequence out of range | W 1:13 aqb<U+0000>c<FF><80> | " +
                                 "E 2:22 universal character name refers to a control character | W 3:22 illegal character encoding in string literal | W 3:13 <80>z\xce\xb1"))
}

[test(description = "a diagnostic quoting source text prints it as clang does: a byte that starts no UTF-8 character as <80>, a control, separator or unassigned code point as <U+XXXX>, any other as itself - #error and #warning text, a pop_macro name, a header not found (clang 22 -E)")]
def test_quoted_source_printed_as_clang(t : T?) {
    var pp <- started([("main.c", "#error a\x80\xcd\xb8\x01\x7f\xe2\x80\xa8" + "b\n#warning \xcd\xb8\n#pragma pop_macro(\"a\x80\xcd\xb8\")\n#pragma push_macro(\"b\\x80\")\n#pragma pop_macro(\"b\\x80\")\n")])
    t |> equal(stream(pp), "")
    t |> equal(diagnostics(pp), "E 1:2 a<80><U+0378><U+0001><U+007F><U+2028>b | W 2:2 <U+0378> | W 3:9 pragma pop_macro could not pop 'a<80><U+0378>', no matching push_macro")
    var missing <- started([("main.c", "#include \"a\x80\xcd\xb8\xe2\x80\x8b\x01.h\"\n")])
    t |> equal(stream(missing), "")
    t |> equal(diagnostics(missing), "F 1:10 'a<80><U+0378>\xe2\x80\x8b<U+0001>.h' file not found")
}

[test(description = "a UTF-8 character of clang's homoglyph table past a name's first character, or in a pp-number, is clang's warning at its byte: invisible, or looking like an ASCII symbol; none at a name's start, for a UCN, in a literal or an #error line, and one in a skipped group is marked skipped (clang 22 -E)")]
def test_identifier_lookalike_warnings(t : T?) {
    var pp <- started([("main.c", "a\xe2\x80\x8bb\n\xe2\x80\x8bx\na\xc2\xadb\xef\xbc\x81c\na\\u200Bb\n1\xe2\x80\x8b2\n#define M m\xef\xbd\x9e\n#if 0\nx\xe2\x80\x8by\n#endif\n#error q\xe2\x80\x8bw\n\"s\xe2\x80\x8b\"\nn\xcd\xbe\n")])
    stream(pp)
    t |> equal(lexer_diagnostics(pp), "0:1:2 identifier contains Unicode character <U+200B> that is invisible in some environments | 0:3:2 identifier contains Unicode character <U+00AD> that is invisible in some environments | 0:3:5 treating Unicode character <U+FF01> as an identifier character rather than as '!' symbol | 0:5:2 identifier contains Unicode character <U+200B> that is invisible in some environments | 0:6:12 treating Unicode character <U+FF5E> as an identifier character rather than as '~' symbol | 0:8:2 identifier contains Unicode character <U+200B> that is invisible in some environments skipped | 0:12:2 treating Unicode character <U+037E> as an identifier character rather than as ';' symbol")
    t |> equal([for (d in pp.lx.diags); d.warning ? "W" : "E"], ["W", "W", "W", "W", "W", "W", "W"])
}

[test(description = "an unterminated literal, an empty character constant and a backslash before a u, U or N that spells no UCN are clang's lexer warnings - \\U\{ its error - on a directive's line too and none in a skipped group, an #error line read raw (clang 22 -E)")]
def test_lexer_literal_and_ucn_warnings(t : T?) {
    var pp <- started([("main.c", "#if 0\n\"ab\n\\u12 ''\n#endif\n#define S \"ab\n#define T \\u12 \\N\{\} \\U\{41\} ''\nx 'a\n#if 1 \\u\n#endif\n#error \"ab \\u12\n")])
    t |> equal(stream(pp), "x 'a")
    t |> equal(lexer_diagnostics(pp), ("0:2:1 missing terminating '\"' character skipped | 0:3:1 incomplete universal character name; treating as '\\' followed by identifier skipped | " +
                                       "0:3:6 empty character constant skipped | 0:5:11 missing terminating '\"' character | " +
                                       "0:6:11 incomplete universal character name; treating as '\\' followed by identifier | " +
                                       "0:6:16 empty delimited universal character name; treating as '\\' 'N' '\{' '\}' | 0:6:21 \\U used with no following hex digits | " +
                                       "0:6:28 empty character constant | 0:7:3 missing terminating ' character | " +
                                       "0:8:7 \\u used with no following hex digits; treating as '\\' followed by identifier"))
    t |> equal([for (d in pp.lx.diags); d.warning ? "W" : "E"], ["W", "W", "W", "W", "W", "W", "E", "W", "W", "W"])
    t |> equal(diagnostics(pp), "E 8:7 token is not a valid binary operator in a preprocessor subexpression | E 10:2 \"ab \\u12")
}

// every diagnostic, `<W|E|F> <file>:<line>:<col> <what>` at its physical place, a `|` between them
def private placed_diagnostics(pp : Preprocessor) : string {
    let parts <- [for (d in pp.diags); "{d.severity == PpSeverity.fatal ? "F" : d.severity == PpSeverity.error ? "E" : "W"} {pp.files[d.file].path}:{d.line}:{d.col} {d.what}"]
    return join(parts, " | ")
}

[test(description = "after #pragma GCC system_header (or clang system_header) in an included file, clang shows no warning placed from that line on - the extra token on the pragma's own line, a redefinition, a lookalike, an extra-token, pop_macro, __VA_OPT__ or poison warning - and keeps #warning and every error; a warning before the pragma stays (clang 22: probes s2f/i1 m.c, mc.c)")]
def test_pragma_system_header_hides_warnings(t : T?) {
    let h = "#define W0 1\n#define W0 2\n#pragma GCC system_header extra\n#define A 1\n#define A 2\n#warning hw\n#if 1 +\n#endif\nint a​b;\n#undef __FILE__\n#define __STDC__ 2\n#ifdef X y\n#endif\n#line 5 \"h.h\" z\n#pragma once\n#pragma pop_macro(\"nope\")\n#define M(x) x\n#define D defined(Q)\n#if D\n#endif\n#elifdef K\n#pragma GCC poison A\n#define V __VA_OPT__\nchar c = 'ab';\n#define Q()x\n#include_next <nothere.h>\n"
    for (spelling in ["GCC system_header extra", "clang system_header"]) {
        var pp <- started([("main.c", "#include \"h.h\"\n#define B 1\n#define B 2\n"), ("h.h", replace(h, "GCC system_header extra", spelling))])
        while (pp_next_token(pp)) {
            pass
        }
        t |> equal(placed_diagnostics(pp), "W ./h.h:2:9 'W0' macro redefined | W ./h.h:6:2 hw | E ./h.h:7:8 expected value in expression | E ./h.h:21:2 #elifdef without #if | F ./h.h:26:15 'nothere.h' file not found")
        var lexer_warnings = 0
        for (d in pp.lx.diags) {
            lexer_warnings += d.warning ? 1 : 0
        }
        t |> equal(lexer_warnings, 0)
    }
}

[test(description = "#pragma system_header in the main file is clang's warning and no system state: the main file's later warnings stay, #warning too (clang 22: probes s2f/i1 main_pragma.c)")]
def test_pragma_system_header_in_main_file(t : T?) {
    var pp <- started([("main.c", "#pragma GCC system_header\n#define B 1\n#define B 2\n#warning mw\n")])
    while (pp_next_token(pp)) {
        pass
    }
    t |> equal(placed_diagnostics(pp), "W main.c:1:13 #pragma system_header ignored in main file | W main.c:3:9 'B' macro redefined | W main.c:4:2 mw")
}

[test(description = "the system state is the inclusion's from the pragma's line: a second inclusion warns again before the pragma; a file a system header includes is a system header, its includer's lines past the include too (clang 22: probes s2f/i1 twice.c, nest.c)")]
def test_pragma_system_header_per_inclusion(t : T?) {
    var twice <- started([("main.c", "#include \"twice.h\"\n#include \"twice.h\"\n"),
                          ("twice.h", "#undef T\n#define T 1\n#define T 2\n#pragma GCC system_header\n#define U 1\n#define U 2\n")])
    while (pp_next_token(twice)) {
        pass
    }
    t |> equal(placed_diagnostics(twice), "W ./twice.h:3:9 'T' macro redefined | W ./twice.h:3:9 'T' macro redefined")
    var nest <- started([("main.c", "#include \"outer.h\"\n"), ("outer.h", "#pragma GCC system_header\n#include \"inner.h\"\n#define O 1\n#define O 2\n"),
                         ("inner.h", "#define I 1\n#define I 2\n")])
    while (pp_next_token(nest)) {
        pass
    }
    t |> equal(placed_diagnostics(nest), "")
}

[test(description = "a file found in a system folder of the include path (-isystem, the folders from system_from on) is a system header: its warnings hidden but #warning; a user folder's file warns (clang 22 -isystem sys -I usr: probes s2f/i1 isys.c)")]
def test_isystem_folder_hides_warnings(t : T?) {
    let header = "#define S 1\n#define S 2\n#warning sw\n#undef __FILE__\n"
    var pp <- started([("main.c", "#include <s.h>\n#include <u.h>\n"), ("sys/s.h", header), ("usr/u.h", header)], "main.c", array<string>(), ["usr", "sys"], 1)
    while (pp_next_token(pp)) {
        pass
    }
    t |> equal(placed_diagnostics(pp), "W sys/s.h:3:2 sw | W usr/u.h:1:9 'S' macro redefined | W usr/u.h:2:9 'S' macro redefined | W usr/u.h:3:2 sw")
}

[test(description = "#pragma GCC warning is hidden in a system header, #pragma GCC error kept; a line marker's flag 3 makes the lines after it a system header's and a named marker without it a user file's again, a nameless marker and #line keep the state (clang 22: probes s2f/i1 pw.c, marker.c, marker2.c)")]
def test_system_header_pragmas_and_markers(t : T?) {
    var pw <- started([("main.c", "#include \"pw.h\"\n"), ("pw.h", "#pragma GCC system_header\n#pragma GCC warning \"pw\"\n#pragma GCC error \"pe\"\n#pragma once x\n#pragma clang system_header\n#define E1 1\n#define E1 2\n")])
    while (pp_next_token(pw)) {
        pass
    }
    t |> equal(placed_diagnostics(pw), "E ./pw.h:3:13 pe")
    var marker <- started([("main.c", "# 1 \"marker.c\"\n# 1 \"x.h\" 1 3\n#define X 1\n#define X 2\n# 3 \"marker.c\" 2\n#define Y 1\n#define Y 2\n# 7 \"marker.c\" 3\n#define Z 1\n#define Z 2\n# 10 \"marker.c\"\n#define Q 1\n#define Q 2\n")])
    while (pp_next_token(marker)) {
        pass
    }
    t |> equal(placed_diagnostics(marker), "W main.c:7:9 'Y' macro redefined | W main.c:13:9 'Q' macro redefined")
    var kept <- started([("main.c", "# 1 \"marker2.c\" 3\n# 10\n#define X 1\n#define X 2\n#line 20 \"z.c\"\n#define Y 1\n#define Y 2\n# 30 \"w.c\"\n#define Z 1\n#define Z 2\n")])
    while (pp_next_token(kept)) {
        pass
    }
    t |> equal(placed_diagnostics(kept), "W main.c:10:9 'Z' macro redefined")
}

// the files every #embed test reads
def private embed_files(main : string) : array<tuple<string; string>> =>
    <- [("main.c", main), ("small.bin", "abc"), ("empty.bin", ""), ("high.bin", "\x7f\x80\xff\n"), ("inc/angled.bin", "xyz"), ("once.h", "#pragma once\n")]

// the stream of `main` over `embed_files`, a `^` before each token that starts a line, and its diagnostics
def private embed_run(main : string) : tuple<out : string; diags : string> {
    var pp <- started(embed_files(main))
    var parts : array<string>
    while (pp_next_token(pp)) {
        parts |> push("{pp.tok.tok.at_bol ? "^" : ""}{pp_token_spelling(pp)}")
    }
    return (out = join(parts, " "), diags = diagnostics(pp))
}

[test(description = "#embed hands out the kept bytes as decimal numbers with commas, its C23 extension warning at its name: a small file, an empty one with if_empty, limit(0), a limit under the size, prefix and suffix, clang::offset, offset with limit, bytes past 0x7f, one past the file's end, a 64-bit limit, an undefined name as a limit (clang 22 -E -P: probes s2f/i2 a.c, d_offlim.c, d_bigoff*.c, d_huge.c, d_undef_name.c)")]
def test_embed_bytes(t : T?) {
    let rows <- [
        ("int a[] = \{\n#embed \"small.bin\"\n\};\n", "^int a [ ] = \{ 97 , 98 , 99 \} ;"),
        ("int b[] = \{\n#embed \"empty.bin\" if_empty(42)\n\};\n", "^int b [ ] = \{ 42 \} ;"),
        ("int c[] = \{\n#embed \"small.bin\" limit(0) if_empty(7)\n\};\n", "^int c [ ] = \{ 7 \} ;"),
        ("int d[] = \{\n#embed \"small.bin\" limit(2)\n\};\n", "^int d [ ] = \{ 97 , 98 \} ;"),
        ("int e[] = \{\n#embed \"small.bin\" prefix(1, ) suffix(, 2)\n\};\n", "^int e [ ] = \{ 1 , 97 , 98 , 99 , 2 \} ;"),
        ("int f[] = \{\n#embed \"small.bin\" clang::offset(1)\n\};\n", "^int f [ ] = \{ 98 , 99 \} ;"),
        ("int g[] = \{\n#embed \"high.bin\"\n\};\n", "^int g [ ] = \{ 127 , 128 , 255 , 10 \} ;"),
        ("#embed \"small.bin\" clang::offset(1) limit(1)\nx\n", "^98 x"),
        ("#embed \"small.bin\" clang::offset(10)\nx\n", "^x"),
        ("#embed \"small.bin\" clang::offset(10) if_empty(e)\nx\n", "^e x"),
        ("#embed \"small.bin\" limit(4294967296)\nx\n", "^97 , 98 , 99 x"),
        ("#embed \"small.bin\" limit(Z)\nx\n", "^x"),
        ("#embed \"small.bin\" __limit__(1) __prefix__(p) __suffix__(s) __if_empty__(e)\nx\n", "^p 97 s x"),
        ("#embed <inc/angled.bin>\nx\n", "")
    ]
    for (row in rows) {
        let got = embed_run(row._0)
        t |> equal(got.out, row._1)
    }
    t |> equal(embed_run("int a[] = \{\n#embed \"small.bin\"\n\};\n").diags, "W 2:2 #embed is a C23 extension")
    t |> equal(embed_run("#if 0\n#embed \"nothere.bin\"\n#endif\nx\n").out, "^x")
    t |> equal(embed_run("#if 0\n#embed \"nothere.bin\"\n#endif\nx\n").diags, "")
}

[test(description = "clang's -E prints an #embed's tokens on the line before it and the first token of the line right after it on that line too; a blank line, a directive, the end of the included file or an embed that hands out nothing leaves the next token at a line start (clang 22 -E -P: probes s2f/i2 lay.c, l1.c-l9.c, after_pragma.c, after_pack.c, after_dep.c)")]
def test_embed_line_starts(t : T?) {
    let rows <- [
        ("#embed \"small.bin\"\nx\n#embed \"small.bin\"\n   y z\n#embed \"small.bin\"\n#embed \"small.bin\"\n#define Q 1\nw\n",
         "^97 , 98 , 99 x 97 , 98 , 99 y z 97 , 98 , 99 97 , 98 , 99 ^w"),
        ("a\n#embed \"small.bin\"\n\nb\n", "^a 97 , 98 , 99 ^b"),
        ("a\n#embed \"small.bin\"\n#if 1\nb\n#endif\n", "^a 97 , 98 , 99 ^b"),
        ("a\n#embed \"empty.bin\" if_empty(q)\nb\n", "^a q b"),
        ("a\n#embed \"empty.bin\" prefix(p) suffix(s)\nb\n", "^a ^b"),
        ("a\n#embed \"small.bin\" limit(0)\nb\n", "^a ^b"),
        ("a\n#embed \"small.bin\"\n  /* c */ b\n", "^a 97 , 98 , 99 b"),
        ("a\n#embed \"small.bin\" // c\nb\n#embed \"small.bin\"\n#pragma foo\nc\n", "^a 97 , 98 , 99 b 97 , 98 , 99 ^c"),
        ("int r[] = \{\n#embed \"empty.bin\"\n  \};\n", "^int r [ ] = \{ ^\} ;"),
        ("a\n#pragma foo\n#embed \"small.bin\"\nb\n", "^a ^97 , 98 , 99 b"),
        ("a\n#pragma pack(1)\n#embed \"small.bin\"\nb\n", "^a ^97 , 98 , 99 b"),
        ("a\n#pragma GCC dependency \"small.bin\"\n#embed \"small.bin\"\nb\n", "^a 97 , 98 , 99 b"),
        ("a\n#pragma GCC system_header\n#embed \"small.bin\"\nb\n", "^a 97 , 98 , 99 b"),
        ("a\n#pragma clang system_header\n#embed \"small.bin\"\nb\n", "^a 97 , 98 , 99 b"),
        ("a\n#line 10\n#embed \"small.bin\"\nb\n", "^a ^97 , 98 , 99 b"),
        ("a\n#line 10 \"x.c\"\n#embed \"small.bin\"\nb\n", "^a ^97 , 98 , 99 b"),
        ("a\n#include \"empty.bin\"\n#embed \"small.bin\"\nb\n", "^a ^97 , 98 , 99 b"),
        ("#include \"once.h\"\na\n#include \"once.h\"\n#embed \"small.bin\"\nb\n", "^a 97 , 98 , 99 b")
    ]
    for (row in rows) {
        t |> equal(embed_run(row._0).out, row._1)
    }
    var pp <- started([("main.c", "a\n#include \"l6.h\"\nb\n"), ("l6.h", "h\n#embed \"small.bin\"\n"), ("small.bin", "abc")])
    var parts : array<string>
    while (pp_next_token(pp)) {
        parts |> push("{pp.tok.tok.at_bol ? "^" : ""}{pp_token_spelling(pp)}")
    }
    t |> equal(join(parts, " "), "^a ^h 97 , 98 , 99 ^b")
    var sys <- started([("main.c", "a\n#include \"h.h\"\nc\n"), ("h.h", "h\n#pragma GCC system_header\n#embed \"small.bin\"\nb\n"), ("small.bin", "abc")])
    var sys_parts : array<string>
    while (pp_next_token(sys)) {
        sys_parts |> push("{sys.tok.tok.at_bol ? "^" : ""}{pp_token_spelling(sys)}")
    }
    t |> equal(join(sys_parts, " "), "^a ^h ^97 , 98 , 99 b ^c")
}

[test(description = "#embed's errors and their places are clang's: a missing or angled-only file is fatal at the name, no name, an empty name, a bad, negative, duplicate, unknown or vendor parameter, a parameter with no parentheses or an unclosed or unbalanced one, a comma in a limit, defined in a limit; a duplicate takes the later value and the embed stands, any other error drops it (clang 22 -E -P: probes s2f/i2 d_*.c)")]
def test_embed_errors(t : T?) {
    let ext = "W 1:2 #embed is a C23 extension | "
    let rows <- [
        ("#embed \"nothere.bin\"\nx\n", "", "F 1:8 'nothere.bin' file not found"),
        ("#embed <angled.bin>\nx\n", "", "F 1:8 'angled.bin' file not found"),
        ("#embed\nx\n", "^x", "E 1:7 expected \"FILENAME\" or <FILENAME>"),
        ("#embed \"\"\nx\n", "^x", "E 1:8 empty filename"),
        ("#embed <abc\nx\n", "^x", "E 1:12 expected '>'"),
        ("#embed \"small.bin\" limit(-1)\nx\n", "^x", "E 1:29 invalid value '-1'; must be positive"),
        ("#embed \"small.bin\" limit(1) limit(2)\nx\n", "^97 , 98 x", "E 1:34 cannot specify parameter 'limit' twice in the same '#embed' directive"),
        ("#embed \"small.bin\" foo(1)\nx\n", "^x", "E 1:20 unknown embed preprocessor parameter 'foo'"),
        ("#embed \"small.bin\" gnu::foo(1)\nx\n", "^x", "E 1:20 unknown embed preprocessor parameter 'gnu::foo'"),
        ("#embed \"small.bin\" clang::foo(1)\nx\n", "^x", "E 1:20 unknown embed preprocessor parameter 'clang::foo'"),
        ("#embed \"small.bin\" limit\nx\n", "^x", "E 1:25 expected '('"),
        ("#embed \"small.bin\" limit(\nx\n", "^x", "E 1:26 expected value in expression"),
        ("#embed \"small.bin\" limit()\nx\n", "^x", "E 1:26 expected value in expression"),
        ("#embed \"small.bin\" __limit__(1) __prefix__(p) __suffix__(s) __if_empty__(e) clang::__offset__(1)\nx\n", "^x",
         "E 1:77 unknown embed preprocessor parameter 'clang::__offset__'"),
        ("#embed \"small.bin\" limit(1) x\nx\n", "^x", "E 1:29 unknown embed preprocessor parameter 'x'"),
        ("#embed \"small.bin\" 5\nx\n", "^x", "E 1:20 expected identifier"),
        ("#embed \"small.bin\" clang::offset(-1)\nx\n", "^x", "E 1:37 invalid value '-1'; must be positive"),
        ("#embed \"small.bin\" limit(1, 2)\nx\n", "^x", "E 1:27 expected ')'"),
        ("#embed \"small.bin\" prefix(()\nx\n", "^x", "E 1:29 expected ')'"),
        ("#embed \"small.bin\" limit(defined(X))\nx\n", "^x", "E 1:37 'defined' cannot appear within this context"),
        ("#embed \"small.bin\" prefix([) suffix(])\nx\n", "^x", "E 1:37 expected ')'"),
        ("#embed \"small.bin\" prefix(])\nx\n", "^x", "E 1:27 expected ')'"),
        ("#embed \"small.bin\" prefix(\{])\nx\n", "^x", "E 1:28 expected '\}'"),
        ("#embed \"inc\"\nx\n", "", "F 1:8 'inc' file not found")
    ]
    for (row in rows) {
        let got = embed_run(row._0)
        t |> equal(got.out, row._1)
        t |> equal(got.diags, ext + row._2)
    }
}

[test(description = "__has_embed reads its parameters as #embed does: 1 for a file with bytes kept, 2 for none kept (limit(0), an offset past the end, an empty file whatever if_empty says), 0 for a missing file or an unknown parameter; a duplicate is an error that keeps the value, a negative value, a parameter with no ( or a token that names none fails the condition after clang's expected-value error (clang 22 -E -P: probes s2f/i2 h1.c-h10.c, a.c)")]
def test_has_embed_parameters(t : T?) {
    t |> equal(embed_run("#if __has_embed(\"small.bin\") == 1 && __has_embed(\"empty.bin\") == 2 && __has_embed(\"no.bin\") == 0\nok\n#endif\n").out, "^ok")
    let h1 = "#if __has_embed(\"small.bin\" limit(1)) == 1 && __has_embed(\"small.bin\" limit(0)) == 2 && __has_embed(\"small.bin\" foo(1)) == 0 && __has_embed(\"empty.bin\" if_empty(1)) == 2 && __has_embed(\"small.bin\" clang::offset(3)) == 2 && __has_embed(\"small.bin\" prefix(x) suffix(y)) == 1\nok\n#endif\n"
    t |> equal(embed_run(h1).out, "^ok")
    t |> equal(embed_run(h1).diags, "")
    let rows <- [
        ("#if __has_embed(\"small.bin\" limit(1) limit(2))\nA\n#endif\n", "^A", "E 1:43 cannot specify parameter 'limit' twice in the same '#embed' directive"),
        ("#if __has_embed(\"small.bin\" limit(-1))\nA\n#endif\n", "", "E 1:38 invalid value '-1'; must be positive | E 1:38 expected value in expression"),
        ("#if __has_embed(\"small.bin\" gnu::foo)\nA\n#else\nB\n#endif\n", "^B", ""),
        ("#if __has_embed(\"small.bin\" limit)\nA\n#endif\n", "", "E 1:34 expected '(' | E 1:35 expected value in expression"),
        ("#if __has_embed(<angled.bin>)\nA\n#else\nB\n#endif\n", "^B", ""),
        ("#if __has_embed(\"small.bin\" limit(1)\nA\n#endif\n", "", "E 1:28 missing ')' after '__has_embed' | E 1:37 expected value in expression"),
        ("#if __has_embed(\"nothere.bin\" foo)\nA\n#else\nB\n#endif\n", "^B", ""),
        ("#if __has_embed(\"small.bin\" limit(1) 3)\nA\n#endif\n", "", "E 1:38 expected identifier | E 1:40 expected value in expression")
    ]
    for (row in rows) {
        let got = embed_run(row._0)
        t |> equal(got.out, row._1)
        t |> equal(got.diags, row._2)
    }
}

[test(description = "with no macro expansion, an #embed line naming a macro is left to PP.3, as an #include of macro-expanded tokens is")]
def test_embed_macro_needs_expansion(t : T?) {
    let got = embed_run("#define NAME \"small.bin\"\n#embed NAME\nx\n")
    t |> equal(got.out, "^x")
    t |> equal(got.diags, "W 2:2 #embed is a C23 extension | E 2:2 #embed of macro-expanded tokens needs PP.3: NAME")
}

[test(description = "an #embed of a device file is clang's error at its name and hands out nothing, while __has_embed finds it, an empty file, 2 (clang 22 -E -P: probes s2f/i2 devnull2.c, d_devnull.c)")]
def test_embed_device_file(t : T?) {
    let dir = get_full_file_name(path_join(test_temp_dir(), "pp2_embed_device"))
    mkdir_rec(dir)
    write_text(path_join(dir, "main.c"), "#if __has_embed(\"/dev/null\") == 2\ntwo\n#endif\n#embed \"/dev/null\"\nx\n")
    var pp : Preprocessor
    t |> success(pp_start(pp, new PpFioProvider(), path_join(dir, "main.c"), array<string>(), array<string>()))
    t |> equal(stream(pp), "two x")
    t |> equal(diagnostics(pp), "W 4:2 #embed is a C23 extension | E 4:8 device files are not yet supported by '#embed' directive")
}

[test(description = "every entry of clang's homoglyph table past a name's first character is clang's warning, invisible or looking like its ASCII symbol (clang 22 -E: probe fixup_b/t10/all.c, one name per entry)")]
def test_every_identifier_lookalike(t : T?) {
    var pp <- started([("main.c", "a\xc2\xadb\na\xc7\x83b\na\xcd\xbeb\na\xe2\x80\x8bb\na\xe2\x80\x8cb\na\xe2\x80\x8db\na\xe2\x81\xa0b\na\xe2\x81\xa1b\na\xe2\x81\xa2b\na\xe2\x81\xa3b\na\xe2\x81\xa4b\na\xea\x9e\x89b\na\xef\xbb\xbfb\na\xef\xbc\x81b\na\xef\xbc\x83b\na\xef\xbc\x84b\na\xef\xbc\x85b\na\xef\xbc\x86b\na\xef\xbc\x88b\na\xef\xbc\x89b\na\xef\xbc\x8ab\na\xef\xbc\x8bb\na\xef\xbc\x8cb\na\xef\xbc\x8db\na\xef\xbc\x8eb\na\xef\xbc\x8fb\na\xef\xbc\x9ab\na\xef\xbc\x9bb\na\xef\xbc\x9cb\na\xef\xbc\x9db\na\xef\xbc\x9eb\na\xef\xbc\x9fb\na\xef\xbc\xa0b\na\xef\xbc\xbbb\na\xef\xbc\xbcb\na\xef\xbc\xbdb\na\xef\xbc\xbeb\na\xef\xbd\x9bb\na\xef\xbd\x9cb\na\xef\xbd\x9db\na\xef\xbd\x9eb\n")])
    stream(pp)
    t |> equal(lexer_diagnostics(pp), join([
        "0:1:2 identifier contains Unicode character <U+00AD> that is invisible in some environments | ",
        "0:2:2 treating Unicode character <U+01C3> as an identifier character rather than as '!' symbol | ",
        "0:3:2 treating Unicode character <U+037E> as an identifier character rather than as ';' symbol | ",
        "0:4:2 identifier contains Unicode character <U+200B> that is invisible in some environments | ",
        "0:5:2 identifier contains Unicode character <U+200C> that is invisible in some environments | ",
        "0:6:2 identifier contains Unicode character <U+200D> that is invisible in some environments | ",
        "0:7:2 identifier contains Unicode character <U+2060> that is invisible in some environments | ",
        "0:8:2 identifier contains Unicode character <U+2061> that is invisible in some environments | ",
        "0:9:2 identifier contains Unicode character <U+2062> that is invisible in some environments | ",
        "0:10:2 identifier contains Unicode character <U+2063> that is invisible in some environments | ",
        "0:11:2 identifier contains Unicode character <U+2064> that is invisible in some environments | ",
        "0:12:2 treating Unicode character <U+A789> as an identifier character rather than as ':' symbol | ",
        "0:13:2 identifier contains Unicode character <U+FEFF> that is invisible in some environments | ",
        "0:14:2 treating Unicode character <U+FF01> as an identifier character rather than as '!' symbol | ",
        "0:15:2 treating Unicode character <U+FF03> as an identifier character rather than as '#' symbol | ",
        "0:16:2 treating Unicode character <U+FF04> as an identifier character rather than as '$' symbol | ",
        "0:17:2 treating Unicode character <U+FF05> as an identifier character rather than as '%' symbol | ",
        "0:18:2 treating Unicode character <U+FF06> as an identifier character rather than as '&' symbol | ",
        "0:19:2 treating Unicode character <U+FF08> as an identifier character rather than as '(' symbol | ",
        "0:20:2 treating Unicode character <U+FF09> as an identifier character rather than as ')' symbol | ",
        "0:21:2 treating Unicode character <U+FF0A> as an identifier character rather than as '*' symbol | ",
        "0:22:2 treating Unicode character <U+FF0B> as an identifier character rather than as '+' symbol | ",
        "0:23:2 treating Unicode character <U+FF0C> as an identifier character rather than as ',' symbol | ",
        "0:24:2 treating Unicode character <U+FF0D> as an identifier character rather than as '-' symbol | ",
        "0:25:2 treating Unicode character <U+FF0E> as an identifier character rather than as '.' symbol | ",
        "0:26:2 treating Unicode character <U+FF0F> as an identifier character rather than as '/' symbol | ",
        "0:27:2 treating Unicode character <U+FF1A> as an identifier character rather than as ':' symbol | ",
        "0:28:2 treating Unicode character <U+FF1B> as an identifier character rather than as ';' symbol | ",
        "0:29:2 treating Unicode character <U+FF1C> as an identifier character rather than as '<' symbol | ",
        "0:30:2 treating Unicode character <U+FF1D> as an identifier character rather than as '=' symbol | ",
        "0:31:2 treating Unicode character <U+FF1E> as an identifier character rather than as '>' symbol | ",
        "0:32:2 treating Unicode character <U+FF1F> as an identifier character rather than as '?' symbol | ",
        "0:33:2 treating Unicode character <U+FF20> as an identifier character rather than as '@' symbol | ",
        "0:34:2 treating Unicode character <U+FF3B> as an identifier character rather than as '[' symbol | ",
        "0:35:2 treating Unicode character <U+FF3C> as an identifier character rather than as '\\' symbol | ",
        "0:36:2 treating Unicode character <U+FF3D> as an identifier character rather than as ']' symbol | ",
        "0:37:2 treating Unicode character <U+FF3E> as an identifier character rather than as '^' symbol | ",
        "0:38:2 treating Unicode character <U+FF5B> as an identifier character rather than as '\{' symbol | ",
        "0:39:2 treating Unicode character <U+FF5C> as an identifier character rather than as '|' symbol | ",
        "0:40:2 treating Unicode character <U+FF5D> as an identifier character rather than as '\}' symbol | ",
        "0:41:2 treating Unicode character <U+FF5E> as an identifier character rather than as '~' symbol"
    ], ""))
}

[test(description = "a lookalike's warning inside a name a line splice crosses stands at the character's own line and column (clang 22 -E: probes fixup_b/D1 s3.c, s4.c)")]
def test_lookalike_across_splices(t : T?) {
    let cases <- [
        ("int a\\\nb\xe2\x80\x8bc;\n", "0:2:2 identifier contains Unicode character <U+200B> that is invisible in some environments"),
        ("int ab\xe2\x80\x8b\\\nc\xe2\x80\x8bd;\n", "0:1:7 identifier contains Unicode character <U+200B> that is invisible in some environments | 0:2:2 identifier contains Unicode character <U+200B> that is invisible in some environments"),
    ]
    for (c in cases) {
        var pp <- started([("main.c", c._0)])
        stream(pp)
        t |> equal(lexer_diagnostics(pp), c._1)
    }
}

// every diagnostic whose text holds `part`, `<file> <line>:<col> <what>`, a `|` between them
def private diagnostics_of(pp : Preprocessor; part : string) : string {
    let parts <- [for (d in pp.diags); "{pp.names[d.pname]} {d.line}:{d.col} {d.what}"; where find(d.what, part) >= 0]
    return join(parts, " | ")
}

[test(description = "a #pragma pack(push, ...) still open at the end of the translation unit is clang's compile warning at its pack, the innermost first, one opened in an included file at its line there, a _Pragma's at the operator or the macro use, one in a system header none; a push popped warns nothing (clang 22 -fsyntax-only, -E none: probes fixup_c/i2; the _Pragma form in test_pp_expand)")]
def test_pack_unterminated(t : T?) {
    let what = "unterminated '#pragma pack (push, ...)' at end of file"
    t |> equal(pack_end_rows([("main.c", "#pragma pack(push, 2)\nint x;\n#pragma pack(push, 4)\n#pragma pack(push, r, 8)\n#pragma pack(pop)\n")]),
               "main.c 3:9 {what} | main.c 1:9 {what}")
    t |> equal(pack_end_rows([("main.c", "#pragma pack(push)\n#pragma pack(4)\n")]), "main.c 1:9 {what}")
    t |> equal(pack_end_rows([("main.c", "#include \"uh.h\"\nint y;\n"), ("uh.h", "#pragma pack(push, 1)\n")]), "./uh.h 1:9 {what}")
    t |> equal(pack_end_rows([("main.c", "#include \"sh.h\"\n"), ("sh.h", "#pragma clang system_header\n#pragma pack(push, 1)\n")]), "")
    t |> equal(pack_end_rows([("main.c", "#pragma pack(push, 2)\n#pragma pack(pop)\n#pragma pack(4)\n")]), "")
}

// the unterminated-push warnings of the files, `<file> <line>:<col> <what>` each, each checked to be clang's compile's
def private pack_end_rows(files : array<tuple<string; string>>) : string {
    var pp <- started(files)
    stream(pp)
    for (d in pp.diags) {
        return "not compile: {d.what}" if (!d.compile)
    }
    return diagnostics_of(pp, "unterminated")
}

[test(description = "an included file that leaves the pack alignment changed is clang's compile warning at the #include's name, raised as the file ends: set, reset to a different value, pushed and left open, or restored by a pop in the includer; a value restored before the end, the same value set again, or a nested change undone warns nothing at the outer #include, a nested one warns at its own; a system header's change warns at a user #include (clang 22 -fsyntax-only, -E none: probes fixup_c/i3)")]
def test_pack_modified_in_include(t : T?) {
    let what = "the current #pragma pack alignment value is modified in the included file"
    let files <- [("a.h", "#pragma pack(2)\n"), ("b.h", "#pragma pack(push, 4)\n#pragma pack(pop)\n"), ("c.h", "#include \"a.h\"\n"),
                  ("d.h", "#pragma pack(4)\n#pragma pack()\n"), ("e.h", "#pragma pack(push, 2)\n"), ("f.h", "#pragma pack(4)\n"),
                  ("g.h", "#pragma pack(1)\n#include \"a.h\"\n#pragma pack()\n"), ("s.h", "#pragma clang system_header\n#pragma pack(2)\n"),
                  ("r.h", "#pragma pack()\n"), ("e8.h", "#pragma pack(8)\n"), ("uh.h", "#pragma pack(push, 1)\n")]
    var cases <- [("#include \"a.h\"\nint x;\n#include \"b.h\"\n#include \"c.h\"\n#pragma pack()\n#include \"d.h\"\n", "main.c 1:10 {what}"),
                  ("#pragma pack(4)\n#include \"f.h\"\n#include \"a.h\"\n", "main.c 3:10 {what}"),
                  ("#include \"e.h\"\n", "main.c 1:10 {what}"),
                  ("#include \"g.h\"\n#include \"s.h\"\n", "./g.h 2:10 {what} | main.c 2:10 {what}"),
                  ("#pragma pack(2)\n#include \"d.h\"\n", "main.c 2:10 {what}"),
                  ("#include \"a.h\"\n#include \"a.h\"\n", "main.c 1:10 {what}"),
                  ("#include \"r.h\"\n#include \"e8.h\"\n", "main.c 2:10 {what}"),
                  ("#include \"uh.h\"\n#pragma pack(pop)\n", "main.c 1:10 {what}")]
    for (c in cases) {
        var inscope all <- [("main.c", c._0)]
        all |> push_from(files)
        var pp <- started(all)
        stream(pp)
        t |> equal(diagnostics_of(pp, "modified in the included"), c._1)
        t |> success(all_true([for (d in pp.diags); d.compile]))
    }
}

def private all_true(flags : array<bool>) : bool {
    for (f in flags) {
        return false if (!f)
    }
    return true
}

[test(description = "#pragma clang diagnostic and GCC diagnostic check their operands, unexpanded, as clang does, each a warning of -E and of the compile alike: no word or one not error, warning, ignored, fatal, push or pop; a token after push, pop or the string; no plain string literal (an error); a string not -W or -R with a name; a group clang does not know (the dialect's __has_warning answer for -W, clang's remark groups for -R), the strings joined and their escapes read; a pop with no push, at the token after it a string's escape error still names its group, a missing hex digit a NUL (clang 22: probes fixup_c/i1 t1.c, t2e.c, t3.c, d7.c)")]
def test_pragma_diagnostic_operands(t : T?) {
    t |> equal(diagnostic_rows(T1_TEXT), T1_DIAGS)
    t |> equal(diagnostic_rows(T2_TEXT), T2_DIAGS)
    t |> equal(diagnostic_rows(T3_TEXT), T3_DIAGS)
    var pp <- started([("main.c", T3_TEXT)])
    stream(pp)
    t |> equal(join([for (d in pp.lx.diags); "{d.line}:{d.col} {d.what}"], " | "), "20:34 missing terminating '\"' character")
    t |> equal(diagnostic_rows("#pragma clang diagnostic ignored \"-Wbog\\x\" junk\n#pragma clang diagnostic ignored \"-Wbog\\q\"\n#pragma clang diagnostic ignored \"-Wbog\\x\"\n#pragma clang diagnostic ignored \"-Wformat\\x\"\n#pragma clang diagnostic ignored \"-W\\x\"\n"),
               ("E 1:40 \\x used with no following hex digits | W 1:44 unexpected token in pragma diagnostic | W 2:40 unknown escape sequence '\\q' | " +
                "W 2:34 unknown warning group '-Wbogq', ignored | E 3:40 \\x used with no following hex digits | W 3:34 unknown warning group '-Wbog<U+0000>', ignored | " +
                "E 4:43 \\x used with no following hex digits | W 4:34 unknown warning group '-Wformat<U+0000>', ignored | E 5:37 \\x used with no following hex digits | " +
                "W 5:34 unknown warning group '-W<U+0000>', ignored"))
}

[test(description = "a #pragma clang diagnostic in a system header warns nothing, and a push left open at the end warns nothing (clang 22: probe fixup_c/i1 d3.c)")]
def test_pragma_diagnostic_system_header(t : T?) {
    var pp <- started([("main.c", "#include \"sys.h\"\n#include \"usr.h\"\n#pragma clang diagnostic push\n#pragma clang diagnostic push\n#pragma clang diagnostic pop\n"),
                       ("sys.h", "#pragma clang system_header\n#pragma clang diagnostic foo\n#pragma clang diagnostic ignored \"-Wbogus\"\n#pragma clang diagnostic pop\n#pragma clang diagnostic push x\n"),
                       ("usr.h", "#pragma clang diagnostic push\n")])
    stream(pp)
    t |> equal(diagnostics(pp), "")
}

let private T1_TEXT = "#pragma clang diagnostic\n#pragma clang diagnostic 1\n#pragma clang diagnostic \"x\"\n#pragma clang diagnostic foo\n#pragma clang diagnostic push x\n#pragma clang diagnostic pop y z\n#pragma clang diagnostic ignored\n#pragma clang diagnostic ignored foo\n#pragma clang diagnostic ignored \"-Wbogus\"\n#pragma clang diagnostic ignored \"Wformat\"\n#pragma clang diagnostic ignored \"-Wformat\" x\n#pragma clang diagnostic warning \"-W\"\n#pragma clang diagnostic error \"-Rbogus\"\n#pragma clang diagnostic fatal \"-Xfoo\"\n#pragma clang diagnostic ignored \"-Wformat\" \"-Wbogus2\"\n#pragma clang diagnostic ignored L\"-Wbogus3\"\n#pragma clang diagnostic ignored \"-Wbog\" \"us4\"\n"
let private T1_DIAGS = "W 1:25 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 2:26 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 3:26 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 4:29 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 5:31 unexpected token in pragma diagnostic | W 6:30 unexpected token in pragma diagnostic | E 7:33 expected string literal in pragma diagnostic | E 8:34 expected string literal in pragma diagnostic | W 9:34 unknown warning group '-Wbogus', ignored | W 10:34 pragma diagnostic expected option name (e.g. \"-Wundef\") | W 11:45 unexpected token in pragma diagnostic | W 12:34 pragma diagnostic expected option name (e.g. \"-Wundef\") | W 13:32 unknown warning group '-Rbogus', ignored | W 14:32 pragma diagnostic expected option name (e.g. \"-Wundef\") | W 15:34 unknown warning group '-Wformat-Wbogus2', ignored | E 16:34 expected string literal in pragma diagnostic | W 17:34 unknown warning group '-Wbogus4', ignored"
let private T2_TEXT = "#pragma clang diagnostic push x\n#pragma clang diagnostic pop\n#pragma clang diagnostic pop\n#pragma clang diagnostic push\n#pragma clang diagnostic pop y z\n#pragma clang diagnostic pop\n#pragma GCC diagnostic pop\n#pragma clang diagnostic ignored \"-Wformat\" \"-W\" \"bogus\"\n#pragma clang diagnostic ignored \"-Wpass\"\n#pragma clang diagnostic remark \"-Rpass\"\n#pragma clang diagnostic ignored \"-Rpass\"\n#pragma clang diagnostic ignored \"-Rformat\"\n#pragma clang diagnostic ignored \"-Wbogus\" junk\n#pragma clang diagnostic ignored \"\"\n#pragma clang diagnostic ignored \"-R\"\n#pragma clang diagnostic ignored \"-Wpragma-messages\"\n#pragma clang diagnostic ignored \"-Wcomment\"\n#pragma clang diagnostic warning \"-Reverything\"\n#pragma clang diagnostic ignored \"-Weverything\"\n"
let private T2_DIAGS = "W 1:31 unexpected token in pragma diagnostic | W 3:29 pragma diagnostic pop could not pop, no matching push | W 5:30 unexpected token in pragma diagnostic | W 6:29 pragma diagnostic pop could not pop, no matching push | W 7:27 pragma diagnostic pop could not pop, no matching push | W 8:34 unknown warning group '-Wformat-Wbogus', ignored | W 9:34 unknown warning group '-Wpass', ignored | W 10:33 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 12:34 unknown warning group '-Rformat', ignored | W 13:44 unexpected token in pragma diagnostic | W 14:34 pragma diagnostic expected option name (e.g. \"-Wundef\") | W 15:34 pragma diagnostic expected option name (e.g. \"-Wundef\") | W 16:34 unknown warning group '-Wpragma-messages', ignored"
let private T3_TEXT = "#define P push\n#define S \"-Wbogus\"\n#define IG ignored\n#pragma clang diagnostic P\n#pragma clang diagnostic ignored S\n#pragma clang diagnostic IG \"-Wbogus5\"\n#pragma GCC diagnostic foo\n#pragma GCC diagnostic ignored \"-Wbogus6\"\n#pragma GCC diagnostic push\n#pragma GCC diagnostic pop\n#pragma GCC diagnostic pop\n#pragma GCC diagnostic\n\n\n\n#pragma clang diagnostic ignored \"-W\" \"bogus8\"\n#pragma clang diagnostic ignored u8\"-Wbogus9\"\n#pragma clang diagnostic warning \"-Wno-format\"\n#pragma clang diagnostic ignored \"-Wbogus10\\n\"\n#pragma clang diagnostic ignored \"-Wformat\n"
let private T3_DIAGS = "W 4:27 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | E 5:34 expected string literal in pragma diagnostic | W 6:29 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 7:27 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 8:32 unknown warning group '-Wbogus6', ignored | W 11:27 pragma diagnostic pop could not pop, no matching push | W 12:23 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 16:34 unknown warning group '-Wbogus8', ignored | E 17:34 expected string literal in pragma diagnostic | W 18:34 unknown warning group '-Wno-format', ignored | W 19:34 unknown warning group '-Wbogus10\n', ignored | E 20:34 expected string literal in pragma diagnostic"

// the diagnostics of `main.c` holding `text`, read under a feature table that knows -Wformat and -Wcomment
def private diagnostic_rows(text : string) : string {
    var pp <- started([("main.c", text)])
    pp.eval.features.answers |> insert("__has_warning -Wformat", 1l)
    pp.eval.features.answers |> insert("__has_warning -Wcomment", 1l)
    stream(pp)
    return diagnostics(pp)
}


[test(description = "with no expansion set, a #pragma STDC FENV_ROUND whose mode names a macro is noted as a line only the expansion reads, and warns nothing")]
def test_pragma_stdc_unexpanded(t : T?) {
    var pp <- started([("main.c", "#define M FE_UPWARD\n#pragma STDC FENV_ROUND M\n")])
    stream(pp)
    t |> equal(diagnostics(pp), "")
    t |> equal(length(pp.unexpanded), 1)
}
