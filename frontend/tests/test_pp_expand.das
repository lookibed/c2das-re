options gen2
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/strings_boost
require math
require daslib/cmp
require ../pp_record.das

//! `frontend/pp_expand.das`: macro expansion over in-memory files - object-like and function-like
//! calls, `#` and `##`, the GNU variadics, rescanning with clang's context model, the builtins,
//! `_Pragma`, the macros of directive lines, and the call record.

// a preprocessor with expansion over the in-memory `files` (path, text pairs), started at `main.c`
// at the time 1000000000 (2001-09-09 01:46:40 UTC)
def private started(files : array<tuple<string; string>>; predefines : array<string> = array<string>()) : Preprocessor {
    var mem = new PpMemoryProvider()
    for (f in files) {
        mem->add(f._0, f._1)
    }
    var pp : Preprocessor
    pp_expand_start(pp, mem, "main.c", predefines, array<string>(), 1000000000l)
    return <- pp
}

// every token handed out, spelled, a blank between them and a `|` before a token that starts a line
def private stream(var pp : Preprocessor) : string {
    return build_string() $(var out) {
        var first = true
        while (pp_next_token(pp)) {
            if (!first) {
                out |> write(pp.tok.tok.at_bol ? " | " : " ")
            }
            first = false
            out |> write(pp_token_spelling(pp))
        }
    }
}

// every diagnostic, `<W|E|F> <line>:<col> <what>`, a `|` between them
def private diagnostics(pp : Preprocessor) : string {
    let parts <- [for (d in pp.diags); "{d.severity == PpSeverity.fatal ? "F" : d.severity == PpSeverity.error ? "E" : "W"} {d.line}:{d.col} {d.what}"]
    return join(parts, " | ")
}

// the stream of `main.c` holding `text`, and its diagnostics
def private expanded(text : string; files : array<tuple<string; string>> = array<tuple<string; string>>()) : tuple<out : string; diags : string> {
    var all <- [("main.c", text)]
    all |> push_from(files)
    var pp <- started(all)
    let out = stream(pp)
    return (out = out, diags = diagnostics(pp))
}

[test(description = "an object-like macro is replaced and rescanned; the first token of a replacement takes the name's place on its line, and an empty one gives it to the next token")]
def test_object_like(t : T?) {
    t |> equal(expanded("#define N 10\n#define M N + N\nint a[M];\n").out, "int a [ 10 + 10 ] ;")
    t |> equal(expanded("#define EMPTY\nEMPTY x\nq EMPTY\nr\n").out, "x | q | r")
    t |> equal(expanded("#define A x\nb\nA c\n").out, "b | x c")
}

[test(description = "a function-like macro takes its arguments across lines, the newlines read as spaces; a name with no ( after it stays")]
def test_function_like(t : T?) {
    t |> equal(expanded("#define f(x,y) [x|y]\nf(1,2) f (a, (b,c)) f\n(3,\n4) f;\n").out, "[ 1 | 2 ] [ a | ( b , c ) ] [ 3 | 4 ] f ;")
    t |> equal(expanded("#define str(s) #s\nstr(a\nb)\n").out, "\"a b\"")
    t |> equal(expanded("#define g(x) x\n#define EMPTY\ng EMPTY (1)\n").out, "g ( 1 )")
}

[test(description = "the number of arguments: an empty argument, f() of a macro of no parameter, and too few or too many - clang's error, the name handed out and the call dropped; a call the end of the unit cuts off hands out nothing")]
def test_argument_count(t : T?) {
    t |> equal(expanded("#define z() Z\n#define one(a) [a]\n#define two(a,b) a+b\nz() z( ) one() two(,) one((,))\n").out, "Z Z [ ] + [ ( , ) ]")
    let bad = expanded("#define z() Z\n#define two(a,b) a+b\nz(1) two(1) two(1,2,3) after\n")
    t |> equal(bad.out, "z two two after")
    t |> equal(bad.diags, "E 3:3 too many arguments provided to function-like macro invocation | E 3:11 too few arguments provided to function-like macro invocation | E 3:21 too many arguments provided to function-like macro invocation")
    t |> equal(expanded("#define F(a,b,c) a\nF(1, 2 )\n").diags, "E 2:8 too few arguments provided to function-like macro invocation")
    let open = expanded("#define f(x) x\na f(1, 2\n")
    t |> equal(open.out, "a")
    t |> equal(open.diags, "E 2:3 unterminated function-like macro invocation")
}

[test(description = "the arguments of a call in a directive line end with the line: an unterminated call there is clang's error")]
def test_call_ends_with_directive_line(t : T?) {
    let r = expanded("#define f(x) x\n#line f(\n7)\n__LINE__\n")
    t |> success(find(r.diags, "E 2:7 unterminated function-like macro invocation") >= 0, r.diags)
}

[test(description = "an argument is fully expanded before substitution, but not as an operand of # or ##")]
def test_argument_pre_expansion(t : T?) {
    let defs = "#define EMPTY\n#define str(s) #s\n#define xstr(s) str(s)\n#define cat(a,b) a##b\n#define xcat(a,b) cat(a,b)\n#define xy 42\n#define N 7\n"
    t |> equal(expanded("{defs}str(N) xstr(N) xstr(EMPTY) str(EMPTY) cat(x,y) cat(N,1) xcat(N,1)\n").out, "\"N\" \"7\" \"\" \"EMPTY\" 42 N1 71")
    t |> equal(expanded("#define f(a) a*g\n#define g(a) f(a)\n#define id(x) x\nid(f(1)) id(f)(2)\n").out, "1 * g 2 * g")
}

[test(description = "# spells its argument as written: one blank where it had space, none at either end, \\ and \" escaped inside string and character literals (C11 6.10.3.2)")]
def test_stringify(t : T?) {
    t |> equal(expanded("#define str(s) #s\nstr( a  +  \"b\\n\" 'c' '\"' L\"\\\\\" ) str() str(  )\n").out, "\"a + \\\"b\\\\n\\\" 'c' '\\\"' L\\\"\\\\\\\\\\\"\" \"\" \"\"")
    t |> equal(expanded("#define str(s) # s\n#define xstr(s) str(s)\n#define f(a) a+  a\nxstr(f(1)) xstr(  f( 1 ) )\n").out, "\"1+ 1\" \"1+ 1\"")
}

[test(description = "# writes a newline inside a raw string as the escape \\n, as clang's Lexer::Stringify does: a lone \\r, \\r\\n, \\n\\r, and a line splice's (clang 22 -E)")]
def test_stringify_raw_string_newlines(t : T?) {
    t |> equal(expanded("#define S(x) #x\nS(R\"(a\rb)\") S(R\"(c\r\nd)\") S(R\"(e\n\rf)\") S(R\"(g\\\r\nh)\")\n").out,
               "\"R\\\"(a\\nb)\\\"\" \"R\\\"(c\\nd)\\\"\" \"R\\\"(e\\nf)\\\"\" \"R\\\"(g\\\\\\nh)\\\"\"")
}

[test(description = "## pastes the two spellings into one token by the lexer's rules: names, numbers, punctuators, digraphs and literal prefixes; placemarkers for empty arguments")]
def test_paste(t : T?) {
    let defs = "#define cat(a,b) a##b\n"
    t |> equal(expanded("{defs}cat(1,) cat(,2) cat(,) [cat(,)] cat(x,y) cat(+,+) cat(<<,=) cat(-,>) cat(%:,%:) cat(<,:)\n").out, "1 2 [ ] xy ++ <<= -> %:%: <:")
    t |> equal(expanded("{defs}cat(L, \"s\") cat(u8,\"t\") cat(L,'c') cat(.,5) cat(1,e) cat(1e,+) cat(0x,1F) cat(1.,e5)\n").out, "L\"s\" u8\"t\" L'c' .5 1e 1e+ 0x1F 1.e5")
    t |> equal(expanded("{defs}#define xy 42\ncat(x,y) cat(x y,z) cat(a,b c)\n").out, "42 x yz ab c")
    t |> equal(expanded("#define t(x,y,z) x ## y ## z\nt(1,2,3) t(,4,5) t(6,,7) t(8,9,) t(10,,) t(,11,) t(,,12) [t(,,)]\n").out, "123 45 67 89 10 11 12 [ ]")
    t |> equal(expanded("#define AB done\n#define J a ## b ## c\n#define K A ## B\nJ K\n").out, "abc done")
}

[test(description = "a paste that forms no single token is clang's error, and both tokens stay")]
def test_paste_error(t : T?) {
    let r = expanded("#define cat(a,b) a##b\ncat(/,/) cat(.,.) cat(cat,(1)) end\n")
    t |> equal(r.out, "/ / . . cat ( 1 ) end")
    t |> equal(r.diags, "E 2:1 pasting formed '//', an invalid preprocessing token | E 2:10 pasting formed '..', an invalid preprocessing token | E 2:19 pasting formed 'cat(', an invalid preprocessing token")
}

[test(description = "variadic macros: __VA_ARGS__, a GNU named variadic parameter, and the comma before ## __VA_ARGS__ removed only when the call wrote no variadic argument, as clang does under gnu17")]
def test_variadic(t : T?) {
    t |> equal(expanded("#define d(...) f(__VA_ARGS__)\n#define s(...) #__VA_ARGS__\nd() d(1, 2 ,3) s(a,b,  c)\n").out, "f ( ) f ( 1 , 2 , 3 ) \"a,b, c\"")
    t |> equal(expanded("#define EMPTY\n#define G(a,...) g(a , ## __VA_ARGS__)\n#define X 9\nG(1) G(1,) G(1,X) G(1,EMPTY) G(1,2,3)\n").out, "g ( 1 ) g ( 1 , ) g ( 1 , 9 ) g ( 1 , ) g ( 1 , 2 , 3 )")
    t |> equal(expanded("#define EMPTY\n#define F2(...) f(0 , ## __VA_ARGS__)\nF2() F2(1) F2(EMPTY)\n").out, "f ( 0 ) f ( 0 , 1 ) f ( 0 , )")
    t |> equal(expanded("#define H(a,args...) h(a, ##args)\nH(1) H(1,2)\n").out, "h ( 1 ) h ( 1 , 2 )")
    t |> equal(expanded("#define F(a, b, ...) f\nF(1)\n").diags, "E 2:4 too few arguments provided to function-like macro invocation")
}

[test(description = "__VA_OPT__ takes its content when the variadic argument expands to a token, as clang 22 does under gnu17, with # and ## over it")]
def test_va_opt(t : T?) {
    t |> equal(expanded("#define EMPTY\n#define F(...) [__VA_OPT__(x)]\nF() F(EMPTY) F(a) F( )\n").out, "[ ] [ ] [ x ] [ ]")
    t |> equal(expanded("#define V(a, ...) v(a __VA_OPT__(,) __VA_ARGS__)\nV(1) V(1,2) V(1,2,3) V(1,)\n").out, "v ( 1 ) v ( 1 , 2 ) v ( 1 , 2 , 3 ) v ( 1 )")
    t |> equal(expanded("#define W(...) __VA_OPT__(x ## x) end\n#define S(x, ...) #__VA_OPT__(x ## x __VA_ARGS__)\nW() W(1) S(a) S(a,b)\n").out, "end xx end \"\" \"aa b\"")
}

// the stream of `main.c` holding `text`, and each paste error as `<line>:<col> '<formed>' @<line>:<col>`
// of the `##` that pasted
def private paste_errors(text : string) : tuple<out : string; diags : string> {
    var pp <- started([("main.c", text)])
    let out = stream(pp)
    let parts <- [for (d in pp.diags); "{d.line}:{d.col} {replace(replace(d.what, "pasting formed ", ""), ", an invalid preprocessing token", "")} @{d.spelling.line}:{d.spelling.col}"]
    return (out = out, diags = join(parts, " | "))
}

[test(description = "a body ## pastes by clang's stream rule: it is an operator after a token that is no operator's right-hand side, and that right-hand side is the next token, a ## included; a failed paste keeps both and its right-hand side is the next left-hand side; empty arguments and __VA_OPT__ drop a ## by kind; an argument's ## is a token (clang 22 -E -P, each row's tokens and errors at the use and the operator)", timeout = 60)]
def test_paste_runs_as_clang(t : T?) {
    let rows = [
        ("#define N(a,b) a ## ## b\nN(,2) N(,)\n", "## 2", ""),
        ("#define L(a,b) a ## ## b c\nL(1,)\n", "1c", ""),
        ("#define V2(a,...) __VA_OPT__(x) ## ## a\nV2(q,1) V2(q)\n", "x ## q ## q", "2:1 'x##' @1:33"),
        ("#define V3(a,...) a ## ## __VA_OPT__(z)\nV3(q,1)\n", "q ## z", "2:1 'q##' @1:21"),
        ("#define G2(a,args...) f(a , ## ## args)\nG2(1) G2(1,2)\n", "f ( 1 , ) f ( 1 , ## 2 )", "2:1 ',)' @1:29 | 2:7 ',##' @1:29"),
        ("#define G3(a,...) f(a , ## ## __VA_ARGS__)\nG3(1) G3(1,2)\n", "f ( 1 , ) f ( 1 , ## 2 )", "2:1 ',)' @1:25 | 2:7 ',##' @1:25"),
        ("#define G4(a,...) f(a ## ## , ## __VA_ARGS__)\nG4(1) G4(1,2)\n", "f ( 1 ) f ( 1 ## , 2 )", "2:1 '1)' @1:23 | 2:7 '1##' @1:23"),
        ("#define G1(a,args...) f(a , ## args)\nG1(1) G1(1,2)\n", "f ( 1 ) f ( 1 , 2 )", ""),
        ("#define F2(a,...) f(a ## , ## __VA_ARGS__)\nF2() F2(1)\n", "f ( ) f ( 1 )", ""),
        ("#define N3(a,b) a ## ## ## b\nN3(1,)\n", "1 ##", "2:1 '1##' @1:19"),
        ("#define S1(x,y) #x ## y\n#define S2(x,y) x ## #y\nS1(a,b) S2(a,b)\n", "\"a\" b a \"b\"", "3:1 '\"a\"b' @1:20 | 3:9 'a\"b\"' @2:19"),
        ("#define S3(x,y) #x ## ## y\n#define S4(x,y) x ## ## #y\nS3(a,b) S4(a,b)\n", "\"a\" ## b a ## \"b\"", "3:1 '\"a\"##' @1:20 | 3:9 'a##' @2:19"),
        ("#define HH # ## #\n#define HH2 # ## ## #\nHH HH2\n", "## # ## #", "3:4 '###' @2:15"),
        ("#define AB 5\n#define A 1\n#define B 2\n#define R(a,b) a ## ## b\nR(A,B)\n", "1 ## 2", "5:1 'A##' @4:18"),
        ("#define V1(a,...) __VA_OPT__(a ## ## b)\nV1(q,1)\n", "q ## b", "2:1 'q##' @1:32"),
        ("#define K(a,b) a ## ## b\nK(1,K(2,3))\n", "1 ## K ( 2 , 3 )", "2:1 '1##' @1:18"),
        ("#define O1 a ## ## ## b\n#define O2 a ## ## ## ## ## b\nO1 O2\n", "a ## b a ## ## b",
         "3:1 'a##' @1:14 | 3:1 '##b' @1:20 | 3:4 'a##' @2:14 | 3:4 '####' @2:20 | 3:4 '##b' @2:26"),
        ("#define I(a) a\n#define P(a,b) a ## b\n#define Q(a) a ## z\nI(x ## y) P(x, ## y) Q(y ##) P(##,##)\n", "x ## y x ## y y ## z ## ##",
         "4:11 'x##' @2:18 | 4:22 '##z' @3:16 | 4:30 '####' @2:18"),
        ("#define Z(a,b) x a ## ## b\nZ(,2)\n", "x2", ""),
        ("#define Y(a,b) x ## ## a ## b\nY(,2)\n", "x ## 2", "2:1 'x##' @1:18"),
        ("#define X2(a,b) x ## a ## ## b\nX2(,2)\n", "x ## 2", "2:1 'x##' @1:19"),
        ("#define AB2(a,b,c) a ## b ## ## c\nAB2(,,3)\n", "## 3", ""),
        ("#define PH(a,b) a b ## ## c\nPH(,)\n", "## c", "")
    ]
    for (row in rows) {
        let r = paste_errors(row._0)
        t |> equal(r.out, row._1, row._0)
        t |> equal(r.diags, row._2, row._0)
    }
}

[test(description = "an operator ## left with no right-hand side after an empty argument is dropped with no diagnostic: C17 6.10.3.3p3 leaves it undefined and clang 22 reads past the replacement there; a run of 64 ## alternates operator and operand with no rescan of the run", timeout = 60)]
def test_paste_run_ends(t : T?) {
    let tail = paste_errors("#define N(a,b) a ## ## b\n#define V3(a,...) a ## ## __VA_OPT__(z)\n#define Y(a,b) x ## ## a ## b\nN(1,) V3(q) Y(,)\n")
    t |> equal(tail.out, "1 q x")
    t |> equal(tail.diags, "")
    let ops = join([for (_k in range(64)); "##"], " ")
    let r = paste_errors("#define O64 a {ops} b\nO64\n")
    t |> equal(r.out, "a {join([for (_k in range(32)); "##"], " ")} b")
    let errors <- [for (k in range(32)); "2:1 '{k == 0 ? "a##" : "####"}' @1:{15 + 6 * k}"]
    t |> equal(r.diags, join(errors, " | "))
}

[test(description = "rescanning by the context model: a macro is disabled while its replacement is rescanned, a name read then is painted for good, and a context is left only when read past")]
def test_rescan_context_model(t : T?) {
    t |> equal(expanded("#define AA BB\n#define BB AA\nAA BB\n").out, "AA BB")
    t |> equal(expanded("#define foo() bar\n#define bar() foo\nfoo()()()()\n").out, "foo")
    t |> equal(expanded("#define obj(x) obj2 x\n#define obj2(x) [x] obj\nobj((1))(2)\n").out, "[ 1 ] obj ( 2 )")
    t |> equal(expanded("#define self self + 1\n#define id(x) x\nid(self) id(id(self))\n").out, "self + 1 self + 1")
    t |> equal(expanded("#define h(x) x h\n#define k(x) h(x)(k)\nk(1)(2)\n").out, "1 h ( k ) ( 2 )")
    t |> equal(expanded("#define LEFT (\n#define h(x) x h\n#define EXPAND(...) __VA_ARGS__\n#define APPLY(m, x) m LEFT x )\nAPPLY(h, 5) EXPAND(APPLY(h, 5))\n").out, "h ( 5 ) 5 h")
}

// the deferred-expansion idiom of the chibicc report: Prosser's hide sets give `1 REPEAT(1)` here
let private DEFER_DEFS = "#define EMPTY()\n#define DEFER(id) id EMPTY()\n#define OBSTRUCT(...) __VA_ARGS__ DEFER(EMPTY)()\n#define EXPAND(...) __VA_ARGS__\n#define A() 123\n#define REPEAT_INDIRECT() REPEAT\n#define REPEAT(n) n DEFER(REPEAT_INDIRECT)()(n)\n"

[test(description = "deferred recursion: EXPAND(REPEAT(1)) gives 1 1 REPEAT_INDIRECT ()(1), as clang and gcc give it")]
def test_deferred_recursion(t : T?) {
    t |> equal(expanded("{DEFER_DEFS}A ()\nDEFER(A)()\nEXPAND(DEFER(A)())\n").out, "123 | A ( ) | 123")
    t |> equal(expanded("{DEFER_DEFS}REPEAT(1)\nEXPAND(REPEAT(1))\nEXPAND(EXPAND(REPEAT(1)))\n").out, "1 REPEAT_INDIRECT ( ) ( 1 ) | 1 1 REPEAT_INDIRECT ( ) ( 1 ) | 1 1 1 REPEAT_INDIRECT ( ) ( 1 )")
}

// map-macro's MAP (William Swanson, CC0): deferred recursion under EVAL
let private MAP_DEFS = "#define EVAL0(...) __VA_ARGS__\n#define EVAL1(...) EVAL0(EVAL0(EVAL0(__VA_ARGS__)))\n#define EVAL2(...) EVAL1(EVAL1(EVAL1(__VA_ARGS__)))\n#define EVAL(...) EVAL2(EVAL2(__VA_ARGS__))\n#define MAP_END(...)\n#define MAP_OUT\n#define MAP_GET_END2() 0, MAP_END\n#define MAP_GET_END1(...) MAP_GET_END2\n#define MAP_GET_END(...) MAP_GET_END1\n#define MAP_NEXT0(test, next, ...) next MAP_OUT\n#define MAP_NEXT1(test, next) MAP_NEXT0(test, next, 0)\n#define MAP_NEXT(test, next) MAP_NEXT1(MAP_GET_END test, next)\n#define MAP0(f, x, peek, ...) f(x) MAP_NEXT(peek, MAP1)(f, peek, __VA_ARGS__)\n#define MAP1(f, x, peek, ...) f(x) MAP_NEXT(peek, MAP0)(f, peek, __VA_ARGS__)\n#define MAP(f, ...) EVAL(MAP1(f, __VA_ARGS__, ()()(), ()()(), ()()(), 0))\n"

[test(description = "map-macro's MAP over a list, Cloak's EVAL/REPEAT/WHEN and a Boost.PP-style counter: the libraries Prosser's hide sets break")]
def test_macro_libraries(t : T?) {
    t |> equal(expanded("{MAP_DEFS}#define STRING(x) char const *x##_string = #x;\nMAP(STRING, foo, bar, baz)\n").out,
               "char const * foo_string = \"foo\" ; char const * bar_string = \"bar\" ; char const * baz_string = \"baz\" ;")
    let cloak = "#define EVAL(...) EVAL1(EVAL1(EVAL1(__VA_ARGS__)))\n#define EVAL1(...) EVAL2(EVAL2(EVAL2(__VA_ARGS__)))\n#define EVAL2(...) __VA_ARGS__\n#define CAT(a, ...) a ## __VA_ARGS__\n#define IIF(c) CAT(IIF_, c)\n#define IIF_0(t, ...) __VA_ARGS__\n#define IIF_1(t, ...) t\n#define CHECK_N(x, n, ...) n\n#define CHECK(...) CHECK_N(__VA_ARGS__, 0,)\n#define PROBE(x) x, 1,\n#define NOT(x) CHECK(CAT(NOT_, x))\n#define NOT_0 PROBE(~)\n#define COMPL(b) CAT(COMPL_, b)\n#define COMPL_0 1\n#define COMPL_1 0\n#define BOOL(x) COMPL(NOT(x))\n#define IF(c) IIF(BOOL(c))\n#define DEC(x) CAT(DEC_, x)\n#define DEC_1 0\n#define DEC_2 1\n#define DEC_3 2\n#define DEC_4 3\n#define WHEN(c) IF(c)(EXPAND, EAT)\n#define EAT(...)\n#define COUNTDOWN(n) n WHEN(n)(OBSTRUCT(COUNTDOWN_INDIRECT)()(DEC(n)))\n#define COUNTDOWN_INDIRECT() COUNTDOWN\n"
    t |> equal(expanded("{DEFER_DEFS}{cloak}EVAL(COUNTDOWN(4))\n").out, "4 3 2 1 0")
    let boost = "#define PP_CAT(a, b) PP_CAT_I(a, b)\n#define PP_CAT_I(a, b) a ## b\n#define PP_INC(x) PP_CAT(PP_INC_, x)\n#define PP_INC_0 1\n#define PP_INC_1 2\n#define PP_INC_2 3\n#define PP_REPEAT(n, m) PP_CAT(PP_REPEAT_, n)(m)\n#define PP_REPEAT_0(m)\n#define PP_REPEAT_1(m) PP_REPEAT_0(m) m(0)\n#define PP_REPEAT_2(m) PP_REPEAT_1(m) m(1)\n#define PP_REPEAT_3(m) PP_REPEAT_2(m) m(2)\n#define DECL(n) int PP_CAT(x, n) = PP_INC(n);\n"
    t |> equal(expanded("{boost}PP_REPEAT(3, DECL)\n").out, "int x0 = 1 ; int x1 = 2 ; int x2 = 3 ;")
}

[test(description = "metalang99-style recursion through a trampoline of deferred calls keeps the context stack and the pools flat")]
def test_flat_memory(t : T?) {
    let defs = "{DEFER_DEFS}#define EVAL(...) EVAL1(EVAL1(EVAL1(EVAL1(__VA_ARGS__))))\n#define EVAL1(...) EVAL2(EVAL2(EVAL2(EVAL2(__VA_ARGS__))))\n#define EVAL2(...) EVAL3(EVAL3(EVAL3(EVAL3(__VA_ARGS__))))\n#define EVAL3(...) __VA_ARGS__\n#define LOOP(n) n DEFER(LOOP_INDIRECT)()(n)\n#define LOOP_INDIRECT() LOOP\n"
    let all <- [("main.c", "{defs}EVAL(LOOP(7))\n")]
    var pp <- started(all)
    var count = 0
    var pool = 0
    while (pp_next_token(pp)) {
        count++
        pool = max(pool, length(pp.expansion.text))
    }
    t |> equal(count, 92)
    t |> equal(diagnostics(pp), "")
    t |> success(pool < 64, "{pool}")
    t |> equal(length(pp.expansion.calls), 428)
}

[test(description = "the examples of C11 6.10.3.5 (1 to 7), 6.10.3.3 and 6.10.3.4, as the standard spells them")]
def test_c11_examples(t : T?) {
    t |> equal(expanded("#define hash_hash # ## #\n#define mkstr(a) # a\n#define in_between(a) mkstr(a)\n#define join(c, d) in_between(c hash_hash d)\nchar p[] = join(x, y);\n").out,
               "char p [ ] = \"x ## y\" ;")
    t |> equal(expanded("#define TABSIZE 100\nint table[TABSIZE];\n").out, "int table [ 100 ] ;")
    t |> equal(expanded("#define max(a, b) ((a) > (b) ? (a) : (b))\nmax(x, y)\n").out, "( ( x ) > ( y ) ? ( x ) : ( y ) )")
    let ex3 = "#define x 3\n#define f(a) f(x * (a))\n#undef x\n#define x 2\n#define g f\n#define z z[0]\n#define h g(~\n#define m(a) a(w)\n#define w 0,1\n#define t(a) a\n#define p() int\n#define q(x) x\n#define r(x,y) x ## y\n#define str(x) # x\nf(y+1) + f(f(z)) % t(t(g)(0) + t)(1);\ng(x+(3,4)-w) | h 5) & m\n(f)^m(m);\np() i[q()] = \{ q(1), r(2,3), r(4,), r(,5), r(,) \};\nchar c[2][6] = \{ str(hello), str() \};\n"
    t |> equal(expanded(ex3).out, "f ( 2 * ( y + 1 ) ) + f ( 2 * ( f ( 2 * ( z [ 0 ] ) ) ) ) % f ( 2 * ( 0 ) ) + t ( 1 ) ; | f ( 2 * ( 2 + ( 3 , 4 ) - 0 , 1 ) ) | f ( 2 * ( ~ 5 ) ) & f ( 2 * ( 0 , 1 ) ) ^ m ( 0 , 1 ) ; | int i [ ] = \{ 1 , 23 , 4 , 5 , \} ; | char c [ 2 ] [ 6 ] = \{ \"hello\" , \"\" \} ;")
    let ex4 = "#define str(s) # s\n#define xstr(s) str(s)\n#define debug(s, t) printf(\"x\" # s \"= %d, x\" # t \"= %s\", \\\n x ## s, x ## t)\n#define INCFILE(n) vers ## n\n#define glue(a, b) a ## b\n#define xglue(a, b) glue(a, b)\n#define HIGHLOW \"hello\"\n#define LOW LOW \", world\"\ndebug(1, 2);\nfputs(str(strncmp(\"abc\\0d\", \"abc\", '\\4') // this goes away\n == 0) str(: @\\n), s);\n#include xstr(INCFILE(2).h)\nglue(HIGH, LOW);\nxglue(HIGH, LOW)\n"
    t |> equal(expanded(ex4, [("vers2.h", "vers2_h\n")]).out, "printf ( \"x\" \"1\" \"= %d, x\" \"2\" \"= %s\" , x1 , x2 ) ; | fputs ( \"strncmp(\\\"abc\\\\0d\\\", \\\"abc\\\", '\\\\4') == 0\" \": @\\n\" , s ) ; | vers2_h | \"hello\" ; | \"hello\" \", world\"")
    let ex6 = "#define OBJ_LIKE (1-1)\n#define OBJ_LIKE /* white space */ (1-1) /* other */\n#define FUNC_LIKE(a) ( a )\n#define FUNC_LIKE( a )( /* note the white space */ \\\n a /* other stuff on this line\n */ )\n#define OBJ_LIKE (0)\n#define OBJ_LIKE (1 - 1)\n#define FUNC_LIKE(b) ( a )\n#define FUNC_LIKE(b) ( b )\n"
    t |> equal(expanded(ex6).diags, "W 7:9 'OBJ_LIKE' macro redefined | W 8:9 'OBJ_LIKE' macro redefined | W 9:9 'FUNC_LIKE' macro redefined | W 10:9 'FUNC_LIKE' macro redefined")
    let ex7 = "#define debug(...) fprintf(stderr, __VA_ARGS__)\n#define showlist(...) puts(#__VA_ARGS__)\n#define report(test, ...) ((test)?puts(#test):\\\n printf(__VA_ARGS__))\ndebug(\"Flag\");\ndebug(\"X = %d\\n\", x);\nshowlist(The first, second, and third items.);\nreport(x>y, \"x is %d but y is %d\", x, y);\n"
    t |> equal(expanded(ex7).out, "fprintf ( stderr , \"Flag\" ) ; | fprintf ( stderr , \"X = %d\\n\" , x ) ; | puts ( \"The first, second, and third items.\" ) ; | ( ( x > y ) ? puts ( \"x>y\" ) : printf ( \"x is %d but y is %d\" , x , y ) ) ;")
    t |> equal(expanded("#define f(a) a*g\n#define g(a) f(a)\nf(2)(9)\n").out, "2 * 9 * g")
}

[test(description = "__LINE__ is the presumed line of the end of the outermost call (its ), clang's rule), or of the name read in an argument; __FILE__ the presumed name, escaped")]
def test_line_and_file(t : T?) {
    t |> equal(expanded("#define f(x,y) x+y __LINE__\na f(1,\n2) b __LINE__\nf\n(3,4) e __LINE__\n").out, "a 1 + 2 3 b 3 | 3 + 4 5 e 5")
    t |> equal(expanded("#define id(x) x\n#define L2 __LINE__\nid(__LINE__\n__LINE__) __LINE__\nid(\nL2\n)\n").out, "3 4 4 | 6")
    t |> equal(expanded("__FILE__ __FILE_NAME__\n#line 100 \"dir/x\\\\y.c\"\n__LINE__ __FILE__ __FILE_NAME__\n").out, "\"main.c\" \"main.c\" | 100 \"dir/x\\\\y.c\" \"x\\\\y.c\"")
}

[test(description = "a UCN past U+10FFFF in a name is no part of the name's symbol, as clang's identifier drops the code point it cannot spell: `a\\u\{110000\}b` is the macro `ab`, `#` keeps its bytes, a paste forms such a name and `#ifdef` reads it; delimited digits past 32 bits leave the backslash alone, so a paste with it forms `1\\` (clang 22 -E: `1 1 | \"a\\u\{110000\}b\" | a b | 1 | yes | 1 \\ u \{ 100000000 \}`, pasting formed '1\\' at 11:1)")]
def test_ucn_past_the_code_points_in_names(t : T?) {
    let r = expanded("#define ab 1\n#define S(x) #x\n#define C(x,y) x##y\na\\u\{110000\}b a\\U00110000b\nS(a\\u\{110000\}b)\nC(a,\\U00110000b)\nC(a\\U00110000,b)\n#ifdef a\\U00110000b\nyes\n#endif\nC(1,\\u\{100000000\})\n")
    t |> equal(r.out, "1 1 | \"a\\u\{110000\}b\" | a b | 1 | yes | 1 \\ u \{ 100000000 \}")
    t |> equal(r.diags, "E 11:1 pasting formed '1\\', an invalid preprocessing token")
}

[test(description = "a #line or line-marker file name is read as clang's string literal parser reads it - octal, hex, simple, numeric, delimited and named escapes, a UCN as its UTF-8, an unknown escape its character with clang's warning at it -, its errors at the escape: a refused UCN, a hex escape past a byte, an empty or malformed delimited one ignore the directive, an octal one past a byte, \\x with no digits and an unclosed \\x\{ keep the name, the value cut; a byte that starts no UTF-8 character clang's warning at the first of its run; __FILE__ spells the name with a newline or a carriage return as \\n (clang 22 -E)")]
def test_line_name_read_as_clang(t : T?) {
    var r = expanded("#line 10 \"a\\101\\x42\\u03b1\\U0001F600\\u\{3b1\}\\x\{43\}\\o\{104\}\\N\{GREEK SMALL LETTER BETA\}\\u0024\\t\\e\\qz\"\n__FILE__ __LINE__\n")
    t |> equal(r.out, "\"aAB\xce\xb1\xf0\x9f\x98\x80\xce\xb1" + "CD\xce\xb2$\t\x1bqz\" 10")
    t |> equal(r.diags, "W 1:93 unknown escape sequence '\\q'")
    r = expanded(("#line 10 \"a\\u0001\\u0002\\N\{BOGUS\}\\x100b\"\n__FILE__ __LINE__\n# 20 \"\\uD800\" 3\n__FILE__ __LINE__\n#line 30 \"\\u\{110000\}\" x\n__FILE__ __LINE__\n" +
                  "#line 40 \"\\x\{4g\}\\o\{\}\\N\{\}\\N\\u\{\}\\u03\"\n__FILE__ __LINE__\n"))
    t |> equal(r.out, "\"main.c\" 2 | \"main.c\" 4 | \"main.c\" 6 | \"main.c\" 8")
    t |> equal(r.diags, ("E 1:12 universal character name refers to a control character | E 1:18 universal character name refers to a control character | " +
                         "E 1:27 'BOGUS' is not a valid Unicode character name | E 3:7 invalid universal character | E 5:11 invalid universal character | " +
                         "E 7:11 invalid digit 'g' in escape sequence | E 7:17 delimited escape sequence cannot be empty | E 7:21 delimited escape sequence cannot be empty | " +
                         "E 7:25 expected '\{' after '\\N' escape sequence | E 7:27 delimited escape sequence cannot be empty | E 7:31 incomplete universal character name"))
    r = expanded("#line 10 \"a\\777\\xg\\x\{41\"\n__FILE__ __LINE__\n#line 20 \"b\\400\\x\{42\"\n__FILE__ __LINE__\n")
    t |> equal(r.out, "\"a\xff\" 10 | \"b\" 20")
    t |> equal(r.diags, ("E 1:12 octal escape sequence out of range | E 1:16 \\x used with no following hex digits | E 1:19 expected '\}' | " +
                         "E 3:12 octal escape sequence out of range | E 3:16 expected '\}'"))
    r = expanded("#line 10 \"a\x80\x80\\n\xc3(b\xe9\"\n__FILE__ __LINE__\n# 20 \"\xff\"\n__FILE__ __LINE__\n")
    t |> equal(r.out, "\"a\x80\x80\\n\xc3(b\xe9\" 10 | \"\xff\" 20")
    t |> equal(r.diags, "W 1:12 illegal character encoding in string literal | W 1:16 illegal character encoding in string literal | W 3:7 illegal character encoding in string literal")
    r = expanded("#line 10 \"a\\r\\nb\\n\\rc\\r\\rd\"\n__FILE__ __LINE__\n#line 20 \"a\\\n\\u0001b\"\n__FILE__ __LINE__\n")
    t |> equal(r.out, "\"a\\nb\\nc\\n\\nd\" 10 | \"a\\nb\\nc\\n\\nd\" 13")
    t |> equal(r.diags, "E 4:1 universal character name refers to a control character")
}

[test(description = "everything after a #line or line-marker number is macro-expanded as clang expands it: the name and the flags, extra tokens warned only when the expansion leaves any, a name's escape errors at the macro body's literal placed at the use (clang 22 -E: extra tokens at 11:10, the control-character UCN at 16:10)")]
def test_line_operands_expanded(t : T?) {
    let r = expanded(("#define S \"f.c\"\n#define F 1\n#define E\n#define X \"g.c\" x\n# 5 S\n__FILE__ __LINE__\n# 10 \"h.c\" F\n__FILE__ __LINE__\n#line 15 S E\n__FILE__ __LINE__\n" +
                      "#line 20 X\n__FILE__ __LINE__\n#line 25 E\n__FILE__ __LINE__\n#define B \"\\u0001\"\n#line 30 B\n__FILE__ __LINE__\n"))
    t |> equal(r.out, "\"f.c\" 5 | \"h.c\" 10 | \"f.c\" 15 | \"g.c\" 20 | \"g.c\" 25 | \"g.c\" 28")
    t |> equal(r.diags, "W 11:10 extra tokens at end of #line directive | E 16:10 universal character name refers to a control character")
}

[test(description = "an operand the line's end cuts off is clang's error at its eod token, the newline past blanks, comments and a splice's backslash: #line, #include, #import, #define, #undef, #ifdef, #ifndef, #elifdef (with its C23 extension warning), #if, #ident and a parameter list, after a name expected comma; clang 22 -E gives these diagnostics")]
def test_empty_operands_at_line_end(t : T?) {
    t |> equal(expanded("#line   \n#line /* c */\n#line \\\n  \n#include\n#include   \n#import /* c */\n#define\n#undef  \n#ifdef \\\n\n#endif\n#ifndef /* c */ \n#endif\n#if\n#endif\n#if 1 + /* */ \n#endif\n#ident  \n#define F(a\n#define G(a, /* */ \n#define H(a...  \n#if 0\n#elifdef\n#endif\n").diags,
               "E 1:9 #line directive requires a positive integer argument | E 2:14 #line directive requires a positive integer argument | E 4:3 #line directive requires a positive integer argument | E 5:9 expected \"FILENAME\" or <FILENAME> | E 6:12 expected \"FILENAME\" or <FILENAME> | E 7:16 expected \"FILENAME\" or <FILENAME> | E 8:8 macro name missing | E 9:9 macro name missing | E 10:8 macro name missing | E 13:17 macro name missing | E 15:4 expected value in expression | E 17:15 expected value in expression | E 19:9 invalid #ident directive | E 20:12 expected comma in macro parameter list | E 21:20 missing ')' in macro parameter list | E 22:17 missing ')' in macro parameter list | W 24:2 use of a '#elifdef' directive is a C23 extension | E 24:9 macro name missing")
}

[test(description = "clang's wordings and places in a parameter list, at a # the line's end follows, for __has_warning's option, for an object-like expansion producing defined (a function-like one's is -pedantic only), for #ifdef and #define of no name, and for too many arguments - at the first extra one, or the ( or , before it when empty - and too few, at the ) (clang 22 -E)")]
def test_wordings_and_places_as_clang(t : T?) {
    t |> equal(expanded("#define F(1)\n#define G(a,a)\n#define H(a b)\n#define I(a,)\n#define J(x) # \n#define K(x) x # /**/ \n#if __has_warning(\"x\")\n#endif\n#define D defined(X)\n#if D\n#endif\n#define P() defined(X)\n#if P()\n#endif\n#define E D\n#if E || 1\n#endif\n#ifdef 1\n#endif\n#ifdef \\u0001\n#endif\n#ifdef \x80\n#endif\n#ifndef \x80\n#endif\n#define \x80\n#define z() Z\n#define two(a,b) a+b\nz(1) two(1) two(1,2,3) two(1,,) z(,)\n").diags,
               "E 1:11 invalid token in macro parameter list | E 2:13 duplicate macro parameter name 'a' | E 3:13 expected comma in macro parameter list | E 4:13 expected identifier in macro parameter list | E 5:16 '#' is not followed by a macro parameter | E 6:23 '#' is not followed by a macro parameter | W 7:19 __has_warning expected option name (e.g. \"-Wundef\") | W 10:5 macro expansion producing 'defined' has undefined behavior | W 16:5 macro expansion producing 'defined' has undefined behavior | E 18:8 macro name must be an identifier | E 20:8 macro name must be an identifier | E 22:8 macro name must be an identifier | E 24:9 macro name must be an identifier | E 26:9 macro name must be an identifier | E 29:3 too many arguments provided to function-like macro invocation | E 29:11 too few arguments provided to function-like macro invocation | E 29:21 too many arguments provided to function-like macro invocation | E 29:30 too many arguments provided to function-like macro invocation | E 29:34 too many arguments provided to function-like macro invocation")
}

[test(description = "a predefined __STDC macro is a language builtin: #define and #undef of it warn redefining or undefining builtin macro in place of macro redefined, and once redefined it is an ordinary macro (clang 22 -E)")]
def test_language_builtin_macros(t : T?) {
    var pp <- started([("main.c", "#define __STDC_VERSION__ 1\n#define __GNUC__ 5\n#undef __GNUC_MINOR__\n#undef __STDC__\n#define __STDC_UTF_16__ 1\n#define __STDC_VERSION__ 2\n#undef __STDC_VERSION__\n")], ["__STDC_VERSION__=201710L", "__STDC__", "__STDC_UTF_16__", "__GNUC__=4", "__GNUC_MINOR__=2"])
    stream(pp)
    t |> equal(diagnostics(pp), "W 1:9 redefining builtin macro | W 2:9 '__GNUC__' macro redefined | W 4:8 undefining builtin macro | W 5:9 redefining builtin macro | W 6:9 '__STDC_VERSION__' macro redefined")
}

[test(description = "push_macro and pop_macro read their tokens expanded and refuse anything but (\"name\") with clang's error at the name, tokens after the ) ignored; system_header in the main file, #pragma once and a redefinition warn at clang's tokens")]
def test_pragma_and_redefinition_places(t : T?) {
    t |> equal(expanded("#pragma push_macro\n#pragma push_macro(\"A\"\n#pragma pop_macro(A)\n#pragma push_macro(\"A\") x\n#define S \"A\"\n#pragma push_macro(S)\n#pragma GCC system_header x\n#pragma clang system_header\n#pragma once x\n#define R 1\n#define R 2\n").diags,
               "E 1:9 pragma push_macro requires a parenthesized string | E 2:9 pragma push_macro requires a parenthesized string | E 3:9 pragma pop_macro requires a parenthesized string | W 7:13 #pragma system_header ignored in main file | W 7:27 extra tokens at end of #pragma directive | W 8:15 #pragma system_header ignored in main file | W 9:14 extra tokens at end of #pragma once directive | W 9:9 #pragma once in main file | W 11:9 'R' macro redefined")
}

[test(description = "an #if query the line's end cuts off is clang's error there and then the missing operand's; __has_include's missing ( stands past its name, __has_feature's at the next token; __has_include_next in the main file warns at its name")]
def test_query_ends_placed_as_clang(t : T?) {
    t |> equal(expanded("#if __has_include\n#endif\n#if __has_include   x\n#endif\n#if __has_feature  /**/ \n#endif\n#if __has_feature   x\n#endif\n#if __has_include( /* */ \n#endif\n#if __has_feature(x\n#endif\n#if __has_include(<a.h\n#endif\n#if __has_include_next(<a.h>)\n#endif\n#if defined(x  \n#endif\n#if (1  \n#endif\n").diags,
               "E 1:18 missing '(' after '__has_include' | E 1:18 expected value in expression | E 3:18 missing '(' after '__has_include' | E 5:25 missing '(' after '__has_feature' | E 5:25 expected value in expression | E 7:21 missing '(' after '__has_feature' | E 9:26 expected \"FILENAME\" or <FILENAME> | E 9:26 expected value in expression | E 11:20 unterminated function-like macro invocation | E 11:20 expected value in expression | E 13:23 expected '>' | E 13:23 expected value in expression | W 15:5 #include_next in primary source file; will search from start of include path | E 17:16 missing ')' after 'defined' | E 19:9 expected ')' in preprocessor expression")
}

[test(description = "an #include operand that is no header name is clang's error at its first token, or at the line's end when the expansion leaves none; an expanded name's extra tokens and its file's absence stand at the macro's use; #include_next in the main file warns before its operand is read")]
def test_include_operands_placed_as_clang(t : T?) {
    t |> equal(expanded("#include foo\n#define E\n#include E\n#include <a.h\n#include_next\n#define H <a.h> x\n#include H\n").diags,
               "E 1:10 expected \"FILENAME\" or <FILENAME> | E 3:11 expected \"FILENAME\" or <FILENAME> | E 4:14 expected '>' | W 5:2 #include_next in primary source file; will search from start of include path | E 5:14 expected \"FILENAME\" or <FILENAME> | W 7:10 extra tokens at end of #include directive | F 7:10 'a.h' file not found")
}

[test(description = "a paste error quotes the pasted text as clang prints source text: an unassigned code point as <U+0378>, a byte that starts no UTF-8 character as <80> (clang 22 -E)")]
def test_paste_error_printed_as_clang(t : T?) {
    let r = expanded("#define C(a,b) a##b\nC(1,\\u0378)\nC(+,\xcd\xb8)\nC(-,\"\x80\")\n")
    t |> equal(r.diags, "E 3:1 pasting formed '+<U+0378>', an invalid preprocessing token | E 4:1 pasting formed '-\"<80>\"', an invalid preprocessing token")
}

[test(description = "__COUNTER__ counts from 0, __INCLUDE_LEVEL__ the files open below the current, __BASE_FILE__ the main file, and __DATE__, __TIME__, __TIMESTAMP__ the start's time in UTC")]
def test_builtins(t : T?) {
    let r = expanded("__COUNTER__ __COUNTER__ __INCLUDE_LEVEL__\n#include \"h.h\"\n__DATE__ __TIME__ __TIMESTAMP__\n", [("h.h", "__INCLUDE_LEVEL__ __BASE_FILE__ __FILE__ __COUNTER__\n")])
    t |> equal(r.out, "0 1 0 | 1 \"main.c\" \"./h.h\" 2 | \"Sep  9 2001\" \"01:46:40\" \"Sun Sep  9 01:46:40 2001\"")
    t |> equal(expanded("#define __LINE__ mine\n__LINE__\n").out, "mine")
    for (epoch, shown in [951782400l, 0l], ["\"Feb 29 2000\" \"00:00:00\" \"Tue Feb 29 00:00:00 2000\"", "\"Jan  1 1970\" \"00:00:00\" \"Thu Jan  1 00:00:00 1970\""]) {
        var mem = new PpMemoryProvider()
        mem->add("main.c", "__DATE__ __TIME__ __TIMESTAMP__\n")
        var pp : Preprocessor
        pp_expand_start(pp, mem, "main.c", array<string>(), array<string>(), epoch)
        t |> equal(stream(pp), shown)
    }
}

[test(description = "a header the search list finds is named by the folder joined as spelled: `__FILE__` in `x.h` found in `./inc` is `./inc/x.h`, as clang -E -I./inc names it")]
def test_search_folder_spelled(t : T?) {
    var mem = new PpMemoryProvider()
    mem->add("main.c", "#include <x.h>\n")
    mem->add("inc/x.h", "__FILE__\n")
    var pp : Preprocessor
    pp_expand_start(pp, mem, "main.c", array<string>(), ["./inc"], 1000000000l)
    t |> equal(stream(pp), "\"./inc/x.h\"")
}

[test(description = "_Pragma's destringized operand is done as a #pragma line (C11 6.10.9): into the ledgers, once marking the file, the next token starting a line")]
def test_pragma_operator(t : T?) {
    let all <- [("main.c", "#define LISTING(x) PRAGMA(listing on #x)\n#define PRAGMA(x) _Pragma(#x)\nLISTING ( ..\\listing.dir ) a _Pragma(\"pack(push, 2)\") b _Pragma(L\"foo \\\"bar\\\" \\\\x\")\n")]
    var pp <- started(all)
    t |> equal(stream(pp), "a | b")
    t |> equal(join([for (p in pp.pragmas); p.text], " / "), "listing on \"..\\listing.dir\" / foo \"bar\" \\x")
    t |> equal(length(pp.packs), 1)
    t |> equal(pp.packs[0].current, 2)
    t |> equal(expanded("_Pragma(once) x\n").diags, "E 1:1 _Pragma takes a parenthesized string literal")
}

[test(description = "the macros of #include and #line are expanded: a string literal, or < ... > rebuilt with a blank where a token had space; #line's number read as clang reads it (5000000000 wraps, a leading 0 warns), its diagnostics at the macro's name as clang's")]
def test_include_and_line_operands(t : T?) {
    let files <- [("a.h", "in_a\n"), ("vers2.h", "in_vers2\n")]
    let r = expanded("#define HDR \"a.h\"\n#include HDR\n#define str(s) #s\n#define xstr(s) str(s)\n#define V(n) vers ## n.h\n#include xstr(V(2))\n#define LN 50\n#line LN\n__LINE__\n#line LN \"n.c\"\n__FILE__\n", files)
    t |> equal(r.out, "in_a | in_vers2 | 50 | \"n.c\"")
    t |> equal(r.diags, "")
    let spaced = expanded("#define LT <\n#include LT a.h >\nnot_reached\n", files)
    t |> equal(spaced.out, "")
    t |> equal(spaced.diags, "F 2:10 ' a.h ' file not found")
    let none = expanded("#define NONE\n#include NONE\nx\n", files)
    t |> equal(none.out, "x")
    t |> equal(none.diags, "E 2:14 expected \"FILENAME\" or <FILENAME>")
    t |> equal(expanded("#define HUGE 4294967296\n#line HUGE\n").diags, "E 2:7 #line directive requires a positive integer argument")
    t |> equal(expanded("#define WRAPS 5000000000\n#line WRAPS\n__LINE__\n#line 9999999999\n__LINE__\n").out, "705032704 | 1410065407")
    let octal = expanded("#define OCT 010\n#line OCT\n__LINE__\n#line 010\n__LINE__\n")
    t |> equal(octal.out, "10 | 10")
    t |> equal(octal.diags, "W 2:7 #line directive interprets number as decimal, not octal | W 4:7 #line directive interprets number as decimal, not octal")
    t |> equal(expanded("#define BIG 4294967295\n#line BIG\n__LINE__\n").out, "4294967295")
}

[test(description = "an #if line is expanded with defined's operand left as written, in both spellings")]
def test_condition_lines(t : T?) {
    t |> equal(expanded("#define ONE 1\n#define EMPTY\n#if ONE\na\n#endif\n#if defined EMPTY\nb\n#endif\n#if defined(EMPTY)\nc\n#endif\n#define D defined(ONE)\n#if D\nd\n#endif\n").out, "a | b | c | d")
}

[test(description = "the predefined entries and the import's defines are macros before the first line")]
def test_predefined(t : T?) {
    let all <- [("main.c", "__GNUC__ SQ(3) X\n")]
    var pp <- started(all, ["__GNUC__=4", "SQ(x)=((x)*(x))", "X"])
    t |> equal(stream(pp), "4 ( ( 3 ) * ( 3 ) ) 1")
}

[test(description = "the call record for PP.5: each token's spelling place and call, each call's macro, name, parent call, presumed end line and argument spans")]
def test_call_record(t : T?) {
    let all <- [("main.c", "#define g(a) [a]\n#define f(x, y) g(x) y\nf(ab,\n  cd e) z\n")]
    var pp <- started(all)
    var toks : array<string>
    while (pp_next_token(pp)) {
        toks |> push("{pp_token_spelling(pp)}@{pp.tok.tok.line}:{pp.tok.tok.col}#{pp.tok.call}/{int64(pp.tok.pline)}")
    }
    t |> equal(join(toks, " "), "[@1:14#1/3 ab@3:3#1/3 ]@1:16#1/3 cd@4:3#0/3 e@4:6#0/3 z@4:9#-1/4")
    let calls & = unsafe(pp.expansion.calls)
    t |> equal(length(calls), 2)
    t |> equal("{pp_name(pp, pp.macros[calls[0].macro].name)} {calls[0].name.line}:{calls[0].name.col} parent {calls[0].parent} end {int64(calls[0].end_pline)} args {calls[0].arg_count}", "f 3:1 parent -1 end 4 args 2")
    t |> equal("{pp_name(pp, pp.macros[calls[1].macro].name)} {calls[1].name.line}:{calls[1].name.col} parent {calls[1].parent} end {int64(calls[1].end_pline)} args {calls[1].arg_count}", "g 2:17 parent 0 end 4 args 1")
    let a0 = pp.expansion.call_args[calls[0].first_arg]
    let a1 = pp.expansion.call_args[calls[0].first_arg + 1]
    t |> equal("{a0.from}-{a0.to} {a1.from}-{a1.to}", "{length("#define g(a) [a]\n#define f(x, y) g(x) y\nf(")}-{length("#define g(a) [a]\n#define f(x, y) g(x) y\nf(ab")} {length("#define g(a) [a]\n#define f(x, y) g(x) y\nf(ab,\n  ")}-{length("#define g(a) [a]\n#define f(x, y) g(x) y\nf(ab,\n  cd e")}")
    t |> equal(pp.expansion.call_args[calls[1].first_arg].from, -1)
}

[test(description = "every spelling place is readable after the token: a source argument kept through a call, a body token, a pasted name by its symbol, a stringified token in the pool until the next read")]
def test_spelling_places(t : T?) {
    var pp <- started([("main.c", "#define F(x) x body a ## b #x\nF(arg)\n")])
    var kept : array<PpOutToken>
    var now : array<string>
    while (pp_next_token(pp)) {
        kept |> push(pp.tok)
        let span = pp_token_span(pp)
        now |> push(build_string() $(var out) {
            for (i in range(span.len)) {
                out |> write_char(int(unsafe(span.data[i])))
            }
        })
    }
    t |> equal(join(now, " "), "arg body ab \"arg\"")
    t |> equal(join([for (k in kept); "{k.spelled}"], " "), "source body symbol scratch")
    t |> equal(join([for (k in kept); k.spelled == PpSpelled.scratch ? "-" : pp_spelling_of(pp, k)], " "), "arg body ab -")
}

// each token handed out for `main.c` holding `text`, spelled, at its line and column
def private token_places(text : string) : string {
    var pp <- started([("main.c", text)])
    var toks : array<string>
    while (pp_next_token(pp)) {
        toks |> push("{pp_token_spelling(pp)}@{pp.tok.tok.line}:{pp.tok.tok.col}")
    }
    return join(toks, " ")
}

[test(description = "an argument is macro-expanded once however often its parameter is used: a __COUNTER__ in it counts once (C11 6.10.3.1, as clang)")]
def test_argument_expanded_once(t : T?) {
    t |> equal(expanded("#define TWICE(x) x x\nTWICE(__COUNTER__) __COUNTER__\n").out, "0 0 1")
}

[test(description = "calls nested in arguments deeper than the invocation slots made at the start grow the slots")]
def test_deep_argument_nesting(t : T?) {
    let text = "#define id(x) x\n" + repeat("id(", 24) + "1" + repeat(")", 24)
    let r = expanded("{text}\n")
    t |> equal(r.out, "1")
    t |> equal(r.diags, "")
}

[test(description = "clang's leading-space rule seen through # of a macro's result: an empty expansion passes its space on, the first token of a replacement takes the name's, an operand of ## the parameter's, an empty argument or __VA_OPT__ passes its space to the next token")]
def test_spacing_through_stringify(t : T?) {
    let defs = "#define str(s) #s\n#define xstr(s) str(s)\n"
    t |> equal(expanded("{defs}#define E\nxstr(x E+y)\n").out, "\"x +y\"")
    t |> equal(expanded("{defs}#define N x\nxstr(+N)\n").out, "\"+x\"")
    t |> equal(expanded("{defs}#define G(x) [ x ## y ]\nxstr(G(a))\n").out, "\"[ ay ]\"")
    t |> equal(expanded("{defs}#define F(x,y) [ x#y]\nxstr(F(,b))\n").out, "\"[ \\\"b\\\"]\"")
    t |> equal(expanded("{defs}#define V(...) [ __VA_OPT__(a)x]\nxstr(V())\n").out, "\"[ x]\"")
    t |> equal(expanded("{defs}#define F(x) [ x]\nxstr(F())\n").out, "\"[ ]\"")
}

[test(description = "a placemarker stands for an empty operand of ##: no paste error comes from the token before it, and the token pasted onto it keeps its own place")]
def test_placemarker_keeps_place(t : T?) {
    let r = expanded("#define C2(a,b) [a##b]\nC2(,z)\n")
    t |> equal(r.out, "[ z ]")
    t |> equal(r.diags, "")
    t |> equal(token_places("#define C2(a,b) [a##b]\nC2(,z)\n"), "[@1:17 z@2:5 ]@1:22")
    t |> equal(token_places("#define P2(a) a ## x\nP2()\n"), "x@1:20")
}

[test(description = "the GNU comma rule is for the variadic parameter only: , ## before a named parameter pastes, with clang's error")]
def test_gnu_comma_named_parameter(t : T?) {
    t |> equal(expanded("#define M(a, ...) [x , ## a]\nM(b,1)\n").diags, "E 2:1 pasting formed ',b', an invalid preprocessing token")
}

[test(description = "the call record: f() of a macro of no parameter has no argument; a replacement's tokens report the call's presumed file; an argument spelled across a file's end, or backwards in one file, has no span")]
def test_call_record_edges(t : T?) {
    var pp <- started([("main.c", "#define z() Z\nz()\n")])
    t |> equal(stream(pp), "Z")
    t |> equal(pp.expansion.calls[0].arg_count, 0)
    var named <- started([("main.c", "#line 5 \"other.c\"\n#define A x\nA\n")])
    t |> success(pp_next_token(named))
    t |> equal(named.names[named.tok.pname], "other.c")
    var crossing <- started([("main.c", "#define f(x) [x]\n#include \"h.h\"\nb)\n"), ("h.h", "f(aaaa\n")])
    t |> equal(stream(crossing), "[ aaaa b ]")
    t |> equal(crossing.expansion.call_args[0].from, -1)
    var reversed <- started([("main.c", "#ifndef ONCE\n#define ONCE\n#define f(x) [x]\n#include \"main.c\"\nb)\n#else\nf(a\n#endif\n")])
    t |> equal(stream(reversed), "[ a b ]")
    t |> equal(reversed.expansion.call_args[0].from, -1)
}

[test(description = "__FILE__ escapes a double quote of the presumed name; with no epoch given, __DATE__ shows the start's time, not 1970")]
def test_builtin_edges(t : T?) {
    t |> equal(expanded("#line 7 \"q\\\"t.c\"\n__FILE__\n").out, "\"q\\\"t.c\"")
    var mem = new PpMemoryProvider()
    mem->add("main.c", "__DATE__\n")
    var pp : Preprocessor
    pp_expand_start(pp, mem, "main.c", array<string>(), array<string>())
    t |> success(pp_next_token(pp))
    let date = pp_token_spelling(pp)
    let year = to_int(slice(date, length(date) - 5, length(date) - 1))
    t |> success(year >= 2025, date)
}

[test(description = "_Pragma's operand keeps a backslash before any character but \\ and \"; malformed, it is clang's error and the token read in place of the (, the string or the ) is handed out, as clang recovers")]
def test_pragma_operator_edges(t : T?) {
    var pp <- started([("main.c", "_Pragma(\"a\\nb\") z\n")])
    t |> equal(stream(pp), "z")
    t |> equal(join([for (p in pp.pragmas); p.text], " / "), "a\\nb")
    let malformed = "E 1:1 _Pragma takes a parenthesized string literal"
    for (text, out in ["_Pragma(\"x\" y) z\n", "_Pragma \"x\" z\n", "_Pragma x \"y\") z\n", "_Pragma(once) x\n", "_Pragma() x\n", "_Pragma(a\nb) x\n", "_Pragma(\"x\"", "_Pragma"],
                      ["y ) z", "\"x\" z", "x \"y\" ) z", "x", "x", "b ) x", "", ""]) {
        let r = expanded(text)
        t |> equal(r.out, out, text)
        t |> equal(r.diags, malformed, text)
    }
}

[test(description = "in an #if line an argument ending with defined does not swallow the replacement's next token: F(defined) X reads as defined X, as clang reads it")]
def test_defined_from_argument(t : T?) {
    t |> equal(expanded("#define X 1\n#define F(x) x\n#if F(defined) X\nyes\n#else\nno\n#endif\n").out, "yes")
}

[test(description = "a pragma's place in the stream counts the tokens handed out: an expansion's tokens, not the call's")]
def test_pragma_place_counts_expanded_tokens(t : T?) {
    var pp <- started([("main.c", "#define F(x) x x x\nF(1)\n#pragma pack(2)\nF(2)\n#pragma foo\n")])
    t |> equal(stream(pp), "1 1 1 | 2 2 2")
    t |> equal(pp.packs[0].emitted, 3)
    t |> equal(pp.pragmas[0].emitted, 6)
}

[test(description = "an #elif line is expanded as an #if line is")]
def test_elif_line(t : T?) {
    t |> equal(expanded("#define ONE 1\n#if 0\n#elif ONE\nel\n#endif\n").out, "el")
}

[test(description = "a macro-built #include or #line refused or warned as clang does: a prefixed literal is no file name, a < with no > expects one, extra tokens warn, #import keeps its once-only reading; a #line number that is no number or no simple digit sequence, a file name that is no plain string and extra tokens, each at its token - one a macro gave at that macro's name - or past the line's last token when the line expands to nothing, as clang places them")]
def test_include_and_line_operand_errors(t : T?) {
    let files <- [("a.h", "in_a\n")]
    t |> equal(expanded("#define LH L\"a.h\"\n#include LH\nx\n", files).diags, "E 2:10 expected \"FILENAME\" or <FILENAME>")
    let open = expanded("#define LT <\n#include LT a.h\nx\n", files)
    t |> equal(open.out, "x")
    t |> equal(open.diags, "E 2:16 expected '>'")
    let extra = expanded("#define H \"a.h\" extra\n#include H\n", files)
    t |> equal(extra.out, "in_a")
    t |> equal(extra.diags, "W 2:10 extra tokens at end of #include directive")
    t |> equal(expanded("#define HDR \"a.h\"\n#import HDR\n#import HDR\n", files).out, "in_a")
    t |> equal(expanded("#define X 0x10\n#line X\n").diags, "E 2:7 #line directive requires a simple digit sequence")
    t |> equal(expanded("#define X abc\n#line X\n").diags, "E 2:7 #line directive requires a positive integer argument")
    t |> equal(expanded("#define X\n#line X\n").diags, "E 2:8 #line directive requires a positive integer argument")
    t |> equal(expanded("#line \"x\"\n").diags, "E 1:7 #line directive requires a positive integer argument")
    t |> equal(expanded("#define X 5 n\n#line X\n").diags, "E 2:7 invalid filename for #line directive")
    let more = expanded("#define X 5 \"a.c\" b\n#line X\n__LINE__ __FILE__\n")
    t |> equal(more.out, "5 \"a.c\"")
    t |> equal(more.diags, "W 2:7 extra tokens at end of #line directive")
    t |> equal(expanded("#define M 5\n#line M \"f\" extra\n").diags, "W 2:13 extra tokens at end of #line directive")
    t |> equal(expanded("#define M 5\n#line M 1 + 2\n").diags, "E 2:9 invalid filename for #line directive")
    t |> equal(expanded("#define M 5\n#define G \"g\" extra\n#line M G\n").diags, "W 3:9 extra tokens at end of #line directive")
}

[test(description = "the spelling pool is emptied between tokens read at the top level: stringified and pasted tokens between source tokens do not grow it with the unit")]
def test_pool_reused(t : T?) {
    let text = "#define str(x) #x\n#define cat(a,b) a##b\n" + repeat("str(abc) ; ; cat(+,=) ; ; ", 200)
    var pp <- started([("main.c", text)])
    var pool = 0
    var count = 0
    while (pp_next_token(pp)) {
        count++
        pool = max(pool, length(pp.expansion.text))
    }
    t |> equal(count, 1200)
    t |> success(pool < 64, "{pool}")
}

[test(description = "the spelling pool stays flat over back-to-back expansions that stringify and paste")]
def test_pool_flat_back_to_back(t : T?) {
    let text = "#define str(x) #x\n#define cat(a,b) a##b\n" + repeat("str(abc) cat(+,=) ", 200)
    var pp <- started([("main.c", text)])
    var pool = 0
    var count = 0
    while (pp_next_token(pp)) {
        count++
        pool = max(pool, length(pp.expansion.text))
    }
    t |> equal(count, 400)
    t |> success(pool < 64, "{pool}")
}

[test(description = "a paste forming a name the unit already spelled allocates no string: a run of letters, digits and _ is classed without the lexer")]
def test_paste_name_allocates_no_string(t : T?) {
    let text = "#define cat(a,b) a##b\nxy\n" + repeat("cat(x,y) ", 200)
    var pp <- started([("main.c", text)])
    t |> success(pp_next_token(pp))
    let before = int(string_heap_allocation_count())
    var count = 0
    while (pp_next_token(pp)) {
        count++
    }
    t |> equal(count, 200)
    t |> equal(int(string_heap_allocation_count()) - before, 0)
}

// the pragma ledger of `main.c` holding `text`: each pragma's text and pack entry's alignment at the
// count of tokens handed out before it, in the order done, then the stream
def private pragma_places(text : string) : string {
    var pp <- started([("main.c", text)])
    let out = stream(pp)
    var places <- [for (p in pp.pragmas); (p.emitted, p.text)]
    places |> push_from([for (p in pp.packs); (p.emitted, "pack {p.current}")])
    sort(places) <| cmp_by(_._0)
    let ledger = join([for (p in places); "{p._1}@{p._0}"], " / ")
    return "{ledger} || {out}"
}

[test(description = "_Pragma's operand is read with macro expansion, as clang reads it: a macro naming the string, or one that stringifies it")]
def test_pragma_operand_expanded(t : T?) {
    t |> equal(pragma_places("#define STRINGIFY(a) #a\n#define DIAG(x) _Pragma(STRINGIFY(GCC diagnostic x))\nDIAG(push) y1\n"), "GCC diagnostic push@0 || y1")
    t |> equal(pragma_places("#define S \"pack(1)\"\na _Pragma(S) z\n"), "pack 1@1 || a | z")
    t |> equal(expanded("#define S \"pack(1)\"\n_Pragma(S) z\n").diags, "")
}

[test(description = "_Pragma in a macro argument is done at the rescan, at its place in the stream (C11 6.10.3.4p3): once per use of the argument, the token after it starting a line, none in an argument # or ## takes as written")]
def test_pragma_in_argument(t : T?) {
    let wrap = "#define WRAP(x) x\nWRAP(struct A\{char c; int i;\}; _Pragma(\"pack(1)\") struct B\{char c; int i;\};)\n"
    t |> equal(pragma_places(wrap), "pack 1@11 || struct A \{ char c ; int i ; \} ; | struct B \{ char c ; int i ; \} ;")
    t |> equal(pragma_places("#define TWICE(x) x x\nTWICE(_Pragma(\"pack(8)\") a) w\n"), "pack 8@0 / pack 8@1 || a | a w")
    t |> equal(pragma_places("#define WRAP(x) x\nWRAP(a _Pragma(\"pack(1)\") b) c\n"), "pack 1@1 || a | b c")
    t |> equal(pragma_places("#define WRAP(x) x\n#define S \"p\"\nWRAP(a _Pragma(S) b) c\n"), "p@1 || a | b c")
    t |> equal(pragma_places("#define F(x) x\n#define G(x) [x]\nG(F(_Pragma(\"p\")) q) r\n"), "p@1 || [ | q ] r")
    t |> equal(pragma_places("#define S(x) #x\n#define C(x) x ## y\nS(_Pragma(\"p\")) C(_Pragma)\n"), " || \"_Pragma(\\\"p\\\")\" _Pragmay")
    let bad = expanded("#define TWICE(x) x x\nTWICE(_Pragma(once) a) w\n")
    t |> equal(bad.out, "a a w")
    t |> equal(bad.diags, "E 2:7 _Pragma takes a parenthesized string literal")
}

[test(description = "_Pragma in an #if line is done and the rest of the line evaluated, as clang does")]
def test_pragma_in_condition(t : T?) {
    let r = expanded("#if _Pragma(\"x\") 1\nyes\n#endif\n")
    t |> equal(r.out, "yes")
    t |> equal(r.diags, "")
    t |> equal(pragma_places("#if _Pragma(\"x\") 1\nyes\n#endif\n"), "x@0 || yes")
}

[test(description = "a name of a macro disabled when a call's arguments read it is painted for good (C11 6.10.3.4p2), though the read leaves that macro's replacement")]
def test_disabled_names_painted_in_arguments(t : T?) {
    let k = expanded("#define k(x) x\n#define kk k(kk\nkk 1);\n")
    t |> equal(k.out, "kk 1 ;")
    t |> equal(k.diags, "")
    t |> equal(expanded("#define k(x) x\n#define m(a) k(m(a)\nm(1)) ;\n").out, "m ( 1 ) ;")
}

[test(description = "the call record grows geometrically: many calls make few heap blocks, not one per call")]
def test_call_record_allocations(t : T?) {
    let text = "#define cat(a,b) a##b\nxy\n" + repeat("cat(x,y) ", 2000)
    var pp <- started([("main.c", text)])
    t |> success(pp_next_token(pp))
    let heap = int(heap_allocation_count())
    var count = 0
    while (pp_next_token(pp)) {
        count++
    }
    let used = int(heap_allocation_count()) - heap
    t |> equal(count, 2000)
    t |> success(used <= 64, "{used} heap blocks over {count} calls")
}

[test(description = "a builtin's value and a paste that is no name are spelled in the pool: no string is made per token")]
def test_builtins_and_pastes_allocate_no_string(t : T?) {
    let line = "__LINE__ __COUNTER__ __FILE__ __FILE_NAME__ __DATE__ __TIME__ __TIMESTAMP__ __INCLUDE_LEVEL__ __BASE_FILE__ cat(+,=) cat(L,\"s\") ;\n"
    let text = "#define cat(a,b) a##b\nfirst\n" + repeat(line, 200)
    var pp <- started([("main.c", text)])
    t |> success(pp_next_token(pp))
    let strings = int(string_heap_allocation_count())
    var count = 0
    while (pp_next_token(pp)) {
        count++
    }
    t |> equal(count, 2400)
    t |> equal(int(string_heap_allocation_count()) - strings, 0)
}

[test(description = "in an #if line the < ... > of __has_include and __has_include_next is left as written, as defined's operand is; other operands, __has_attribute's among them, are expanded as clang does")]
def test_has_include_operand(t : T?) {
    let defs = "#define linux 1\n#define HDR <stddef.h>\n"
    t |> equal(expanded("{defs}#if __has_include(<linux/version.h>) && linux\nyes\n#endif\n").diags, "")
    t |> equal(expanded("{defs}#if __has_include_next( <linux/x.h> )\n#endif\n").diags, "W 3:5 #include_next in primary source file; will search from start of include path")
    t |> equal(expanded("{defs}#if __has_include(HDR) + __has_attribute(linux)\n#endif\n").diags, "E 3:42 builtin feature check macro requires a parenthesized identifier")
    t |> equal(expanded("{defs}#if __has_include linux\n#endif\n").diags, "E 3:18 missing '(' after '__has_include'")
}

[test(description = "the < ... > of __has_include is a header name as written: a macro named like a path part is expanded next to it but not inside it, so the header is still found")]
def test_has_include_angled_operand_unexpanded(t : T?) {
    var mem = new PpMemoryProvider()
    mem->add("main.c", "#define linux 1\n#if __has_include(<linux/x.h>) && linux\nyes\n#endif\n")
    mem->add("inc/linux/x.h", "")
    var pp : Preprocessor
    pp_expand_start(pp, mem, "main.c", array<string>(), array<string>("inc"), 1000000000l)
    t |> equal(stream(pp), "yes")
    t |> equal(diagnostics(pp), "")
}

[test(description = "the operand of __has_feature, __has_builtin, __has_warning and __is_target_os stays as written, as clang reads it unexpanded")]
def test_query_operand_unexpanded(t : T?) {
    let defs = "#define linux 1\n#define c_atomic nope\n#define W \"-Wunused\"\n"
    t |> equal(expanded("{defs}#if __is_target_os(linux)\nos\n#endif\n#if __has_feature(c_atomic)\nfeature\n#endif\n").diags, "")
    t |> equal(expanded("{defs}#if __has_warning(W)\n#endif\n").diags, "E 4:19 expected string literal in '__has_warning'")
    t |> equal(expanded("#define B __builtin_expect\n#if __has_builtin(B) || __has_builtin B\n#endif\n").diags, "E 2:39 missing '(' after '__has_builtin'")
}

[test(description = "an include guard is the #if !defined X a file writes: one a macro produces is no guard, so a second #include reads the file again as clang does")]
def test_guard_from_macro(t : T?) {
    let header = "#if NOT_DEFINED\n#ifdef VAR\nVAR++;\n#endif\n#endif\n"
    let main = "#define NOT_DEFINED ! defined (guard)\n#include \"g.h\"\n#define guard\n#undef NOT_DEFINED\n#define NOT_DEFINED 1\n#define VAR five\n#include \"g.h\"\n"
    t |> equal(expanded(main, [("g.h", header)]).out, "five ++ ;")
}

[test(description = "a #line whose number and name come from macros, a function-like one among them, is expanded first as clang does; the name's escapes are read once")]
def test_line_operands_from_macros(t : T?) {
    let r = expanded("#define LN(n) n\n#define NAME \"d\\\\x.c\"\n#line LN(7) NAME\n__LINE__ __FILE__\n")
    t |> equal(r.out, "7 \"d\\\\x.c\"")
    t |> equal(r.diags, "")
}

[test(description = "an argument in an #if line is pre-expanded before defined reads it, as clang does: F(defined X) of a defined X hands the evaluator defined 1, clang's error there")]
def test_defined_in_argument(t : T?) {
    let r = expanded("#define X 1\n#define F(x) x\n#if F(defined X)\nyes\n#endif\nend\n")
    t |> equal(r.out, "end")
    t |> equal(r.diags, "E 3:15 macro name must be an identifier")
    t |> equal(expanded("#define F(x) x\n#if F(defined X)\nyes\n#else\nno\n#endif\n").out, "no")
}

[test(description = "__VA_OPT__ in a macro that is not variadic is clang's warning at the #define; in a function-like macro it is empty, # of it is \"\"; in an object-like one it stays")]
def test_va_opt_not_variadic(t : T?) {
    let r = expanded("#define V(x) [__VA_OPT__(x) x]\n#define W(x,y) #__VA_OPT__(x) y\n#define O __VA_OPT__(x) z\nV(1) W(1,2) O\n")
    t |> equal(r.out, "[ 1 ] \"\" 2 __VA_OPT__ ( x ) z")
    t |> equal(r.diags, "W 1:15 __VA_OPT__ can only appear in the expansion of a variadic macro | W 2:17 __VA_OPT__ can only appear in the expansion of a variadic macro | W 3:11 __VA_OPT__ can only appear in the expansion of a variadic macro")
}

[test(description = "# drops a final unescaped backslash of its string with clang's warning; an escaped one stays")]
def test_stringify_final_backslash(t : T?) {
    let r = expanded("#define q(x) #x\nq(\\) q(a \\) q('\\\\') r\n")
    t |> equal(r.out, "\"\" \"a \" \"'\\\\\\\\'\" r")
    t |> equal(r.diags, "W 2:3 invalid string literal, ignoring final '\\' | W 2:10 invalid string literal, ignoring final '\\'")
}

[test(description = "a directive line between a function-like macro's name and a ( ends the lookahead: the name is no call, as clang's -E reads it; blank lines do not")]
def test_directive_before_lparen(t : T?) {
    t |> equal(expanded("#define g(x) [x]\ng\n#define Q\n(2)\n").out, "g | ( 2 )")
    t |> equal(expanded("#define g(x) [x]\n#define G g\nG\n#if 1\n#endif\n(2) end\n").out, "g | ( 2 ) end")
    t |> equal(expanded("#define g(x) [x]\ng\n\n(2)\n").out, "[ 2 ]")
}

[test(description = "a #define or #undef of a builtin name no macro defines is clang's warning; an #undef removes the builtin, a #define and #undef of one leave the name")]
def test_builtin_undef(t : T?) {
    let r = expanded("#undef __LINE__\n__LINE__ __FILE__\n#undef _Pragma\n_Pragma(\"x\") z\n")
    t |> equal(r.out, "__LINE__ \"main.c\" | _Pragma ( \"x\" ) z")
    t |> equal(r.diags, "W 1:8 undefining builtin macro | W 3:8 undefining builtin macro")
    let d = expanded("#define __LINE__ 5\n__LINE__\n#undef __LINE__\n__LINE__\n#define __has_include x\n#undef __COUNTER__\n#undef NOT_DEFINED\n")
    t |> equal(d.out, "5 | __LINE__")
    t |> equal(d.diags, "W 1:9 redefining builtin macro | W 5:9 redefining builtin macro | W 6:8 undefining builtin macro")
}


// every diagnostic, `<line>:<col> raised <file>:<offset>:<line>:<col> <what>`, a `|` between them
def private raised(pp : Preprocessor) : string {
    let parts <- [for (d in pp.diags); "{d.line}:{d.col} raised {d.raised.file}:{d.raised.offset}:{d.raised.line}:{d.raised.col} {d.what}"]
    return join(parts, " | ")
}

[test(description = "an unterminated call is placed at its name and raised where the reader gave up: past the last byte of the unit, through a line splice, or at the token after the directive line that ends it; a diagnostic the reader meets at once is raised at the token read, the call's )")]
def test_unterminated_call_raised_at_end(t : T?) {
    var at_end <- started([("main.c", "#define f(x) x\na f(1,\n 2")])
    stream(at_end)
    t |> equal(raised(at_end), "2:3 raised 0:24:3:3 unterminated function-like macro invocation")
    var spliced <- started([("main.c", "#define f(x) x\nf(1\\\n2\n")])
    stream(spliced)
    t |> equal(raised(spliced), "2:1 raised 0:22:4:1 unterminated function-like macro invocation")
    var splice_line <- started([("main.c", "#define f(x) x\nf(1\\\n2")])
    stream(splice_line)
    t |> equal(raised(splice_line), "2:1 raised 0:21:3:2 unterminated function-like macro invocation")
    var in_line <- started([("main.c", "#define f(x) x\n#line f(\n7)\nz\n")])
    stream(in_line)
    t |> equal(raised(in_line), ("2:7 raised 0:24:3:1 unterminated function-like macro invocation | " +
                                 "2:9 raised 0:24:3:1 #line directive requires a positive integer argument"))
    var at_once <- started([("main.c", "#define z() Z\nz(1) after\n")])
    stream(at_once)
    t |> equal(raised(at_once), "2:3 raised 0:17:2:4 too many arguments provided to function-like macro invocation")
}

[test(description = "a poisoned name pasted is clang's error, and an argument's poisoned name is too; a macro defined before the poison expands to the name with none, _Pragma poisons as #pragma does, and poisoning a builtin name warns")]
def test_poison_through_expansion(t : T?) {
    let r = expanded("#define CAT(a,b) a##b\n#define BEFORE foo + 1\n#define F(x) x\n#pragma GCC poison foo __LINE__\nBEFORE CAT(fo,o) F(foo)\n_Pragma(\"GCC poison q\") q\n")
    t |> equal(r.out, "foo + 1 foo foo | q")
    t |> equal(r.diags, ("W 4:24 poisoning existing macro | E 5:8 attempt to use a poisoned identifier | " +
                         "E 5:20 attempt to use a poisoned identifier | E 6:25 attempt to use a poisoned identifier"))
}

[test(description = "a call records the physical line and column of the ) that closes it, past a line break; a call closed by a ) of a replacement takes the end of the call that handed it out; an object-like macro's end is its name")]
def test_call_end_column(t : T?) {
    var pp <- started([("main.c", "#define g(a) [a]\n#define f(x, y) g(x) y\n#define N 1\nf(ab,\n  cd e  ) N\n")])
    t |> equal(stream(pp), "[ ab ] cd e 1")
    let ends <- [for (c in pp.expansion.calls); "{pp_name(pp, pp.macros[c.macro].name)} {c.end_line}:{c.end_col}/{int64(c.end_pline)}"]
    t |> equal(join(ends, " "), "f 5:9/5 g 5:9/5 N 5:11/5")
}

[test(description = "a _Pragma operand naming a poisoned identifier is clang's error at the _Pragma, as a #pragma line's is at the name")]
def test_poison_in_pragma_operand(t : T?) {
    let r = expanded("#pragma GCC poison foo\n_Pragma(\"weird foo\")\nfoo\n")
    t |> equal(r.diags, "E 2:1 attempt to use a poisoned identifier | E 3:1 attempt to use a poisoned identifier")
}

[test(description = "__VA_ARGS__ outside a C99 variadic macro's replacement list (C99 6.10.3p5) is accepted as clang accepts it, with its -pedantic warning at every occurrence clang gives one: a macro's name and its use, a parameter name and its use, a non-variadic body, #undef, #ifdef, defined, #if, an #elifdef or #elif read, a named variadic body, arguments, a paste, #pragma and _Pragma; none in a C99 variadic body, a skipped group or a #warning message")]
def test_va_args_outside_variadic(t : T?) {
    let r = expanded("#define __VA_ARGS__ (x, y, z)\nint a = __VA_ARGS__;\n#define w(a, __VA_ARGS__) (a - __VA_ARGS__)\n" +
                      "int b = w(1, 2);\n#define f(a) a + __VA_ARGS__\n#define o __VA_ARGS__ + 1\nint c = f(1) + o;\n" +
                      "#undef __VA_ARGS__\n#ifdef __VA_ARGS__\n#endif\n#if defined(__VA_ARGS__) || defined __VA_ARGS__\n" +
                      "#endif\n#if __VA_ARGS__ + 1\n#endif\n#if 0\n#define __VA_ARGS__ 1\nint __VA_ARGS__;\n" +
                      "#elifdef __VA_ARGS__\n#endif\n#define v(...) __VA_ARGS__\n#define v2(a, ...) a + __VA_ARGS__\n" +
                      "#define vn(args...) args __VA_ARGS__\n#define pv(__VA_ARGS__, ...) __VA_ARGS__\n#define id(x) x\n" +
                      "#define s(x) #x\n#define cat(x, y) x ## y\n" +
                      "int m = id(__VA_ARGS__) + v(__VA_ARGS__) + v2(1, 2) + pv(1, 2) + vn(3);\nchar *q = s(__VA_ARGS__);\n" +
                      "int cat(__VA_, ARGS__) = 1;\n#pragma foo __VA_ARGS__\n_Pragma(\"foo __VA_ARGS__\")\n" +
                      "#warning __VA_ARGS__\n#if 1\n#elif __VA_ARGS__\n#endif\n#define pv2(...) __VA_ ## ARGS__\n" +
                      "int n = pv2(1);\n")
    t |> equal(r.out, ("int a = ( x , y , z ) ; | int b = ( 1 - 2 ) ; | int c = 1 + ( x , y , z ) + ( x , y , z ) + 1 ; | " +
                       "int m = __VA_ARGS__ + __VA_ARGS__ + 1 + 2 + 1 + 3 __VA_ARGS__ ; | char * q = \"__VA_ARGS__\" ; | " +
                       "int __VA_ARGS__ = 1 ; | int n = __VA_ARGS__ ;"))
    t |> equal(r.diags |> replace("__VA_ARGS__ can only appear in the expansion of a C99 variadic macro", "V"),
               ("W 1:9 V | W 2:9 V | W 3:14 V | W 3:32 V | W 5:18 V | W 6:11 V | W 8:8 V | W 9:8 V | W 11:13 V | W 11:37 V | " +
                "W 13:5 V | W 18:2 use of a '#elifdef' directive is a C23 extension | W 18:10 V | W 22:26 V | W 23:12 V | W 27:12 V | W 27:29 V | W 28:13 V | W 29:5 V | W 30:13 V | " +
                "W 31:1 V | W 32:2 __VA_ARGS__ | W 34:7 V | W 37:9 V"))
    t |> equal(expanded("#define F(..., x) x\n__VA_ARGS__\n").diags,
               "E 1:14 missing ')' in macro parameter list | W 2:1 __VA_ARGS__ can only appear in the expansion of a C99 variadic macro")
}

[test(description = "__VA_OPT__ outside a C99 variadic macro's replacement list is clang's warning at every occurrence: text, every one in a non-variadic body before the body's own error, a named variadic body, where it still works, #ifdef, a paste, #pragma and _Pragma; none in a skipped group")]
def test_va_opt_outside_variadic(t : T?) {
    let text = expanded("int __VA_OPT__;\n#define vo(a) __VA_OPT__(a) __VA_OPT__\n")
    t |> equal(text.out, "int __VA_OPT__ ;")
    t |> equal(text.diags, ("W 1:5 __VA_OPT__ can only appear in the expansion of a variadic macro | " +
                            "W 2:15 __VA_OPT__ can only appear in the expansion of a variadic macro | " +
                            "W 2:29 __VA_OPT__ can only appear in the expansion of a variadic macro | E 2:39 missing '(' following __VA_OPT__"))
    let r = expanded("#define nv(a...) __VA_OPT__(a)\nint x = nv(1);\n#if 0\nint __VA_OPT__;\n#endif\n#ifdef __VA_OPT__\n#endif\n#define c(x, y) x ## y\nint c(__VA_, OPT__);\n_Pragma(\"foo __VA_OPT__\")\n#pragma foo __VA_OPT__\n#define vo(...) __VA_OPT__(__VA_ARGS__) z\nint y = vo(1);\n")
    t |> equal(r.out, "int x = 1 ; | int __VA_OPT__ ; | int y = 1 z ;")
    t |> equal(r.diags |> replace("__VA_OPT__ can only appear in the expansion of a variadic macro", "V"),
               "W 1:18 V | W 6:8 V | W 9:5 V | W 10:1 V | W 11:13 V")
}

[test(description = "a diagnostic placed at a held token is raised where the reader stood: past a #pragma GCC warning line at the next line's first token, and past the last byte at the end of the unit")]
def test_held_diagnostic_raised(t : T?) {
    var next <- started([("main.c", "#pragma GCC warning \"w\"\nz\n")])
    stream(next)
    t |> equal(raised(next), "1:13 raised 0:24:2:1 w")
    var last <- started([("main.c", "#pragma GCC warning \"w\"")])
    stream(last)
    t |> equal(raised(last), "1:13 raised 0:23:1:24 w")
}

// every token handed out for `files`, `spelling@line:col` of its expansion place (the spelling place
// for a token of the source)
def private expansion_places(files : array<tuple<string; string>>) : string {
    var pp <- started(files)
    var toks : array<string>
    while (pp_next_token(pp)) {
        let at = pp_expansion_place(pp, pp.tok)
        toks |> push("{pp_token_spelling(pp)}@{at.line}:{at.col}")
    }
    return join(toks, " ")
}

// the text of argument `k` of call `call` as written, through `pp_call_arg_text`
def private arg_text(var pp : Preprocessor; call, k : int) : string {
    var bytes : array<uint8>
    pp_call_arg_text(pp, call, k, bytes)
    return string(bytes)
}

// each call of `pp`: its macro's name, `parent`/`arg_of`.`arg_k`/`outer`, and its arguments' texts
def private call_tree(var pp : Preprocessor) : string {
    var lines : array<string>
    for (c, i in pp.expansion.calls, count()) {
        var inscope args <- [for (k in range(c.arg_count)); arg_text(pp, i, k)]
        lines |> push("{pp_name(pp, pp.macros[c.macro].name)} {c.parent}/{c.arg_of}.{c.arg_k}/{c.outer}{c.in_line ? " line" : ""} ({join(args, "|")})")
    }
    return join(lines, "; ")
}

[test(description = "the expansion place of a token is the place of the outermost call's name, through the calls a name came from and the arguments it was read in; a token of the source has its own; a call of a directive line is marked")]
def test_expansion_place(t : T?) {
    let text = "#define G(y) <y>\n#define F(x) [x]\n#define H(z) F(z) G(z)\n#define OBJ F\na\n  F(G(b)) H(c)\nOBJ(d)\n#if F(1)\n#endif\n"
    t |> equal(expansion_places([("main.c", text)]), "a@5:1 [@6:3 <@6:3 b@6:3 >@6:3 ]@6:3 [@6:11 c@6:11 ]@6:11 <@6:11 c@6:11 >@6:11 [@7:1 d@7:1 ]@7:1")
    var pp <- started([("main.c", text)])
    stream(pp)
    t |> equal(call_tree(pp), "F -1/-1.-1/0 (G(b)); G -1/0.0/0 (b); H -1/-1.-1/2 (c); F 2/-1.-1/2 (z); G 2/-1.-1/2 (z); OBJ -1/-1.-1/5 (); F 5/-1.-1/5 (d); F -1/-1.-1/7 line (1)")
    let spelled = pp_spelling_place(PpOutToken(tok = PpToken(file = 2, offset = 7, line = 3, col = 4)))
    t |> equal("{spelled.file} {spelled.offset} {spelled.line}:{spelled.col}", "2 7 3:4")
}

[test(description = "an argument's text as written: one stretch of a file as the file spells it, splices removed; written in a #define, its body tokens; split by a directive or not one stretch, its tokens as read, a blank where one had space; empty and elided ones give nothing")]
def test_argument_text(t : T?) {
    var pp <- started([("main.c", "#define F(x, y) x y\n#define V(a, ...) a\n#define B(p) F(p ,  q  + 1)\n#define OPEN F(1\nF(  aa  +\n  b\\\nb , ) B(z) V(w) OPEN, 2)\nF(c\n#define N\nd, e)\n")])
    stream(pp)
    t |> equal(call_tree(pp), "F -1/-1.-1/0 (aa  +\n  bb|); B -1/-1.-1/1 (z); F 1/-1.-1/1 (p|q + 1); V -1/-1.-1/3 (w|); OPEN -1/-1.-1/4 (); F 4/-1.-1/4 (1|2); F -1/-1.-1/6 (c d|e)")
    let kinds <- [for (a in pp.expansion.call_args); "{a.text}"]
    t |> equal(join(kinds, " "), "source empty source body body source empty pooled source pooled source")
    let body = pp_call_arg_view(pp, 2, 1)
    t |> equal("{body.data == null} {body.len}", "true 0")
    let source = pp_call_arg_view(pp, 0, 0)
    t |> equal(source.len, length("aa  +\n  bb"))
    let pooled = pp_call_arg_view(pp, 6, 0)
    t |> equal("{pooled.data == null} {pooled.len} {arg_text(pp, 6, 0)}", "true 0 c d")
}

[test(description = "a call nested in another call's argument is one stretch of a file only when the enclosing argument is: a directive inside the enclosing argument makes both arguments pooled, so the two spell the same tokens alike")]
def test_argument_text_nested_directive(t : T?) {
    var pp <- started([("main.c", "#define A(x) x\n#define B(y) <y>\nA(B(1\n#ifdef Z\n+2\n#endif\n+3))\nA(B(4 + 5))\n")])
    stream(pp)
    t |> equal(call_tree(pp), "A -1/-1.-1/0 (B(1 +3)); B -1/0.0/0 (1 +3); A -1/-1.-1/2 (B(4 + 5)); B -1/2.0/2 (4 + 5)")
    let kinds <- [for (a in pp.expansion.call_args); "{a.text}"]
    t |> equal(join(kinds, " "), "pooled pooled source source")
}

// each token handed out, `spelling` then `:call.k` for each argument copy it is in, innermost first
def private copy_chains(text : string) : string {
    var pp <- started([("main.c", text)])
    var toks : array<string>
    while (pp_next_token(pp)) {
        var chain = pp_token_spelling(pp)
        pp_each_copy(pp, pp.tok.copy) $(call, k) {
            chain += ":{call}.{k}"
        }
        toks |> push(chain)
    }
    return join(toks, " ")
}

[test(description = "a token knows each argument it is a copy of: #define A(x) B(x) makes a token of A(t) a copy of B's argument, then A's; a body token and a pasted or stringified one are none, an operand of ## kept whole is one")]
def test_argument_copies(t : T?) {
    t |> equal(copy_chains("#define B(y) [y y]\n#define A(x) B(x) x\nA(t u)\n"), "[ t:1.0:0.0 u:1.0:0.0 t:1.0:0.0 u:1.0:0.0 ] t:0.0 u:0.0")
    t |> equal(copy_chains("#define P(a, b) a ## b #a b ## 1 a\nP(x, y)\n"), "xy \"x\" y1 x:0.0")
    t |> equal(copy_chains("#define Q(a, b) a ## b\nQ(x z, w)\n"), "x:0.0 zw")
    t |> equal(copy_chains("#define I(x) x\n#define T(x) I(x) + x\nT(1)\n"), "1:1.0:0.0 + 1:0.0")
    t |> equal(copy_chains("#define A(x) x\n#define B(y) y\nA(B(1))\n"), "1:0.0:1.0")
    var pp <- started([("main.c", "#define B(y) [y y]\n#define A(x) B(x) x\nA(t)\n")])
    var copied : array<string>
    while (pp_next_token(pp)) {
        copied |> push("{pp_is_copy_of(pp, pp.tok.copy, 0, 0)}{pp_is_copy_of(pp, pp.tok.copy, 1, 0)}")
    }
    t |> equal(join(copied, " "), "falsefalse truetrue truetrue falsefalse truefalse")
}

// each token handed out, `spelling` then `:name` for each call whose expansion holds it, once each
def private holder_chains(text : string) : string {
    var pp <- started([("main.c", text)])
    var toks : array<string>
    while (pp_next_token(pp)) {
        var chain = pp_token_spelling(pp)
        var inscope seen : array<int>
        pp_each_holder(pp, pp.tok.call, pp.tok.copy) $(h) {
            if (!has_value(seen, h)) {
                seen |> push(h)
                chain += ":{pp_name(pp, pp.macros[pp.expansion.calls[h].macro].name)}"
            }
        }
        toks |> push(chain)
    }
    return join(toks, " ")
}

[test(description = "a token knows every call whose expansion holds it: the call it is handed out under and those it came from, and through each argument copy the call it was handed out under before - a call an argument writes, F(G(b))'s G, holds its tokens once F's replacement takes them; a source token beside it in the argument is F's alone")]
def test_expansion_holders(t : T?) {
    t |> equal(holder_chains("#define F(x) [x]\n#define G(y) y+1\nF(G(b) c)\n"), "[:F b:F:G +:F:G 1:F:G c:F ]:F")
    t |> equal(holder_chains("#define A(x) B(x)\n#define B(y) <y>\nA(t) u\n"), "<:B:A t:B:A >:B:A u")
    t |> equal(holder_chains("#define F(x) x\n#define G(y) y\n#define H(z) z\nF(G(H(1)))\n"), "1:F:G:H")
}

[test(description = "a token of the source carries no argument copy, whatever token was handed out before it: after W(a), b and c are in no copy, and E's arguments read after W(1) are copies of E alone")]
def test_source_token_after_a_copy(t : T?) {
    t |> equal(copy_chains("#define W(x) x\nW(a) b c\n"), "a:0.0 b c")
    t |> equal(copy_chains("#define W(x) x\n#define E(f, y) [f y]\nW(1)\nE(2, 3)\n"), "1:0.0 [ 2:1.0 3:1.1 ]")
    t |> equal(copy_chains("#define W(x) x\n#define O W(7)\nO 8\n"), "7:1.0 8")
}

// the one-line text of each macro of `text`, a `|` between them
def private macro_texts(text : string) : string {
    var pp <- started([("main.c", text)])
    stream(pp)
    var lines : array<string>
    for (m in range(length(pp.macros))) {
        continue if (pp.macros[m].file == 1)
        var inscope bytes : array<uint8>
        pp_macro_text(pp, m, bytes)
        lines |> push(string(bytes))
    }
    return join(lines, " | ")
}

[test(description = "a macro's #define on one line: continuations joined, a comment or a run of blanks one blank where it separated tokens, literals kept, the parameter list as spelled")]
def test_macro_text(t : T?) {
    t |> equal(macro_texts("#define SQ(x) ((x) * (x))\n#  define  F(a,b ,c)\\\n  a/*c*/+b  // end\n#define S \"a  /* b */\" '\\''\n#define E()\n#define O\n"),
               "#define SQ(x) ((x) * (x)) | #define F(a,b ,c) a +b | #define S \"a  /* b */\" '\\'' | #define E() | #define O")
    t |> equal(macro_texts("#define G(x) a\\\n+x\n#define H(x) a \\\n+x\n"), "#define G(x) a+x | #define H(x) a +x")
}

// `NAME=uses,...` of each function-like macro of `text`, and `!` after a name the C-IR never marks
def private macro_uses(text : string) : string {
    var pp <- started([("main.c", text)])
    stream(pp)
    var lines : array<string>
    for (m in range(length(pp.macros))) {
        continue if (!pp.macros[m].function_like)
        var inscope uses <- [for (k in range(length(pp.macros[m].params))); "{pp_macro_uses(pp, m, k)}"]
        lines |> push("{pp_name(pp, pp.macros[m].name)}{pp_macro_markable(pp, m) ? "" : "!"}={join(uses, ",")}")
    }
    return join(lines, " ")
}

[test(description = "a macro's uses of each argument: its parameter's uses in the body through the macros the body calls; -1 for a variadic macro, a parameter under # or ## or called, a callee whose use is unknown or whose name has two definitions; a macro of itself is a name")]
def test_macro_uses(t : T?) {
    let defs = "#define SQ(x) ((x) * (x))\n#define FIRST(a, b) a\n#define TAG(c) (c)->tag\n#define IS(c) (TAG(c) == 3)\n#define FOURTH(x) SQ(SQ(x))\n#define TWO(c) IS(c) || IS(c)\n#define DROP(x) FIRST(1, x)\n"
    t |> equal(macro_uses(defs), "SQ=2 FIRST=1,0 TAG=1 IS=1 FOURTH=4 TWO=2 DROP=0")
    t |> equal(macro_uses("#define APPLY(f, x) f(x) + x\n#define S(x) #x x\n#define C(x) a ## x x\n#define V(x, ...) x __VA_ARGS__\n#define R(x) R(x) x\n#define U(x) V(x, 1)\n"),
               "APPLY=-1,-1 S!=-1 C!=-1 V!=-1,-1 R=2 U=-1")
    t |> equal(macro_uses("#define G(x) x\n#define H(x) G(x)\n#undef G\n#define G(x) x x\n"), "G=1 H=-1 G=2")
    t |> equal(macro_uses("#define G(x) x\n#define H(x) G(x)\n#undef G\n#define G(x) x\n"), "G=1 H=1 G=1")
    t |> equal(macro_uses("#define A(x) B(x)\n#define B(x) A(x) x\n"), "A=-1 B=-1")
}

[test(description = "a parameter inside parentheses a callee's replacement can turn into a call is not counted: a callee ending in a macro's name or a ')' - an object-like alias of a function-like macro, or a parameter whose argument is such a name or a parameter - gives -1; a callee ending in anything else, a plain function's name among them, leaves the parentheses plain")]
def test_macro_uses_through_a_returned_name(t : T?) {
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define F TWICE\n#define M(x) F(x)\n"), "TWICE=2 M=-1")
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define K(a) TWICE\n#define M(x) K(0)(x)\n"), "TWICE=2 K=0 M=-1")
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define L(a) K(a)\n#define K(a) TWICE\n#define M(x) L(0)(x)\n"), "TWICE=2 L=0 K=0 M=-1")
    t |> equal(macro_uses("#define G(a) a+1\n#define Z 0\n#define M(x) G(0)(x) + Z\n#define N(x) Z + (x)\n"), "G=1 M=1 N=1")
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define ID(op) op\n#define FL(x) (ID(floor)(x))\n#define TW(x) ID(TWICE)(x)\n#define P(x, f) ID(f)(x)\n"),
               "TWICE=2 ID=1 FL=1 TW=-1 P=-1,1")
}

// `NAME=uses,...` of the macros `names` of `text`, asked in that order
def private uses_in_order(text : string; names : array<string>) : string {
    var pp <- started([("main.c", text)])
    stream(pp)
    var lines : array<string>
    for (name in names) {
        for (m in range(length(pp.macros))) {
            continue if (pp_name(pp, pp.macros[m].name) != name)
            var inscope uses <- [for (k in range(length(pp.macros[m].params))); "{pp_macro_uses(pp, m, k)}"]
            lines |> push("{name}={join(uses, ",")}")
        }
    }
    return join(lines, " ")
}

[test(description = "a cycle of macros gives -1 for every parameter of every macro on it, whichever is asked first; a macro calling into the cycle without passing it the parameter keeps its count")]
def test_macro_uses_cycle_any_order(t : T?) {
    let text = "#define A(x) B(x, 1)\n#define B(p, q) p + A(q)\n#define C(z) z + B(0, 1)\n"
    t |> equal(uses_in_order(text, ["A", "B", "C"]), "A=-1 B=-1,-1 C=1")
    t |> equal(uses_in_order(text, ["B", "A", "C"]), "B=-1,-1 A=-1 C=1")
    t |> equal(uses_in_order(text, ["C", "B", "A"]), "C=1 B=-1,-1 A=-1")
}

[test(description = "a count asked mid-unit is the count of the definitions made so far, and a #define after it drops it: asked again after the unit, it reads every definition")]
def test_macro_uses_mid_unit(t : T?) {
    var pp <- started([("main.c", "#define G(x) x\n#define H(x) G(x)\n#define J(x) K(x)\nfirst\n#undef G\n#define G(x) x x\n#define K(x) x x x\nlast\n")])
    t |> success(pp_next_token(pp))
    let h = pp_macro_index(pp, "H")
    let j = pp_macro_index(pp, "J")
    t |> equal("{pp_macro_uses(pp, h, 0)} {pp_macro_uses(pp, j, 0)}", "1 1")
    stream(pp)
    t |> equal("{pp_macro_uses(pp, h, 0)} {pp_macro_uses(pp, j, 0)}", "-1 3")
}

[test(description = "the record's readers allocate nothing: a token's expansion place and copies, an argument's text into a buffer with room; a unit of many calls whose arguments are copied grows the record geometrically, under a ceiling measured with slack that linear growth breaks")]
def test_record_readers_allocate_nothing(t : T?) {
    let text = "#define B(y) [y y]\n#define A(x, z) B(x) z\n#define S(p) A(p, q)\nfirst\n" + repeat("A(a  b, c) S(d) ", 1000)
    var pp <- started([("main.c", text)])
    t |> success(pp_next_token(pp))
    let heap = int(heap_allocation_count())
    var count = 0
    while (pp_next_token(pp)) {
        count++
    }
    let record_blocks = int(heap_allocation_count()) - heap
    t |> equal(count, 12000)
    t |> success(record_blocks <= 96, "{record_blocks} heap blocks over {length(pp.expansion.calls)} calls")
    var buffer : array<uint8>
    buffer |> reserve(64)
    let strings = int(string_heap_allocation_count())
    let before = int(heap_allocation_count())
    var lines = 0
    var copies = 0
    for (c in range(length(pp.expansion.calls))) {
        let place = pp_expansion_place(pp, c, pp.expansion.calls[c].name)
        lines += place.line
        for (k in range(pp.expansion.calls[c].arg_count)) {
            buffer |> clear()
            pp_call_arg_text(pp, c, k, buffer)
            copies += length(buffer)
        }
    }
    for (e in range(length(pp.expansion.copies))) {
        pp_each_copy(pp, e) $(call, k) {
            copies += call + k
        }
    }
    t |> equal(lines, 5 * 5000)
    t |> success(copies > 0)
    t |> equal("{int(string_heap_allocation_count()) - strings} strings, {int(heap_allocation_count()) - before} heap blocks", "0 strings, 0 heap blocks")
}

[test(description = "a call after a directive line's call is no call of a directive line: in_line ends with the line")]
def test_in_line_ends_with_the_line(t : T?) {
    var pp <- started([("main.c", "#define F(x) [x]\n#if F(1)\n#endif\nF(2)\n")])
    stream(pp)
    t |> equal(call_tree(pp), "F -1/-1.-1/0 line (1); F -1/-1.-1/1 (2)")
}

[test(description = "a call nested in a later argument of a call is pooled when that argument is, whatever the earlier arguments are")]
def test_argument_text_nested_in_a_later_argument(t : T?) {
    var pp <- started([("main.c", "#define A(x, y) x y\n#define B(z) <z>\nA(B(0), B(1\n#ifdef Z\n#endif\n+2))\n")])
    stream(pp)
    let kinds <- [for (a in pp.expansion.call_args); "{a.text}"]
    t |> equal(call_tree(pp), "A -1/-1.-1/0 (B(0)|B(1 +2)); B -1/0.0/0 (0); B -1/0.1/0 (1 +2)")
    t |> equal(join(kinds, " "), "source pooled source pooled")
}

[test(description = "a pooled argument's text has no blank before its first token, though that token had space")]
def test_pooled_argument_no_leading_blank(t : T?) {
    var pp <- started([("main.c", "#define F(x) x\nF(  c\n#define N\nd)\n")])
    stream(pp)
    t |> equal("{pp.expansion.call_args[0].text} '{arg_text(pp, 0, 0)}'", "pooled 'c d'")
}

[test(description = "a call written in a #define is a body text when it elides the variadic argument or passes the variadic part with commas")]
def test_body_argument_of_a_variadic_call(t : T?) {
    var pp <- started([("main.c", "#define V(a, ...) a\n#define W(q) V(q)\n#define U(q) V(q, 2, 3)\nW(1) U(4)\n")])
    stream(pp)
    let kinds <- [for (a in pp.expansion.call_args); "{a.text}"]
    t |> equal(call_tree(pp), "W -1/-1.-1/0 (1); V 0/-1.-1/0 (q|); U -1/-1.-1/2 (4); V 2/-1.-1/2 (q|2, 3)")
    t |> equal(join(kinds, " "), "source body empty source body body")
}

[test(description = "a substitution makes one copy entry per run of tokens that were in one copy before - a new entry where the run changes, none per token and none for a placemarker")]
def test_copy_entries_per_run(t : T?) {
    t |> equal(copy_chains("#define A(x) x\n#define B(y) y\nA(B(1) 2)\n"), "1:0.0:1.0 2:0.0")
    var pp <- started([("main.c", "#define B(y) [y y]\n#define A(x) B(x) x\nA(t u)\n")])
    stream(pp)
    t |> equal(length(pp.expansion.copies), 5)
    var pm <- started([("main.c", "#define P(a, b) [a ## b] b\nP(, y z)\n")])
    stream(pm)
    t |> equal(length(pm.expansion.copies), 3)
}

[test(description = "pooled arguments grow the record geometrically and read back with no allocation: a unit of many calls whose arguments a directive splits")]
def test_pooled_arguments_allocate_nothing(t : T?) {
    let text = "#define F(x) [x]\nfirst\n" + repeat("F(a\n#define N\nb) ", 1000)
    var pp <- started([("main.c", text)])
    t |> success(pp_next_token(pp))
    let heap = int(heap_allocation_count())
    var count = 0
    while (pp_next_token(pp)) {
        count++
    }
    let record_blocks = int(heap_allocation_count()) - heap
    t |> equal(count, 4000)
    t |> success(record_blocks <= 96, "{record_blocks} heap blocks over {length(pp.expansion.calls)} calls")
    var buffer : array<uint8>
    buffer |> reserve(64)
    let strings = int(string_heap_allocation_count())
    let before = int(heap_allocation_count())
    var total = 0
    for (c in range(length(pp.expansion.calls))) {
        buffer |> clear()
        pp_call_arg_text(pp, c, 0, buffer)
        total += length(buffer)
    }
    t |> equal(total, 3 * 1000)
    t |> equal("{int(string_heap_allocation_count()) - strings} strings, {int(heap_allocation_count()) - before} heap blocks", "0 strings, 0 heap blocks")
}

[test(description = "a macro's one-line text keeps an escaped quote inside a literal: the literal runs past it, its blanks kept")]
def test_macro_text_escaped_quote(t : T?) {
    t |> equal(macro_texts("#define Q \"a\\\"  b\"  x\n"), "#define Q \"a\\\"  b\" x")
}

[test(description = "an object-like macro is never one the C-IR marks")]
def test_object_like_not_markable(t : T?) {
    var pp <- started([("main.c", "#define O 1\n#define F(x) x\n")])
    stream(pp)
    t |> success(!pp_macro_markable(pp, pp_macro_index(pp, "O")))
    t |> success(pp_macro_markable(pp, pp_macro_index(pp, "F")))
}

[test(description = "a macro that calls into a cycle passing one parameter keeps the count of the parameter it does not pass: only the macros on the cycle lose every count")]
def test_macro_uses_below_a_cycle(t : T?) {
    let text = "#define A(x) B(x, 1)\n#define B(p, q) p + A(q)\n#define D(z, w) B(z, 0) + w\n"
    t |> equal(uses_in_order(text, ["D", "A", "B"]), "D=-1,1 A=-1 B=-1,-1")
}

[test(description = "a parameter on the left of ## is -1, as on its right")]
def test_macro_uses_left_of_paste(t : T?) {
    t |> equal(macro_uses("#define L(x) x ## a x\n"), "L!=-1")
}

[test(description = "the use counts through callee shapes clang -E settles: a plain object-like name before parentheses, an unclosed body call, an unknown count in a callee's argument, a callee of two definitions, an empty callee, a variadic or empty tail argument, an argument ending in ), a callee ending in a plain name")]
def test_macro_uses_callee_shapes(t : T?) {
    // clang -E: Z(x) -> 0(t1), one use
    t |> equal(macro_uses("#define Z 0\n#define M(x) Z(x)\n"), "M=1")
    // clang -E: G(x continues outside the body: unknown
    t |> equal(macro_uses("#define G(a) a a\n#define M(x) G(x\n"), "G=2 M=-1")
    // clang -E: SQ(f(x)) -> f and x twice; the call of f makes both unknown
    t |> equal(macro_uses("#define SQ(x) ((x) * (x))\n#define M(f, x) SQ(f(x))\n"), "SQ=2 M=-1,-1")
    // a callee of two definitions followed by parentheses that hold the parameter
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define G(a) a\n#undef G\n#define G(a) TWICE\n#define M(x) G(0)(x)\n"), "TWICE=2 G=1 G=0 M=-1")
    // clang -E: E()(x) -> (t8), one use
    t |> equal(macro_uses("#define E()\n#define M(x) E()(x)\n"), "E= M=1")
    // clang -E: VID(0, TWICE)(x) -> 0, t4+t4
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define VID(...) __VA_ARGS__\n#define M(x) VID(0, TWICE)(x)\n"), "TWICE=2 VID!=-1 M=-1")
    // clang -E: ID(GET())(x) -> t5+t5
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define ID(op) op\n#define GET() TWICE\n#define M(x) ID(GET())(x)\n"), "TWICE=2 ID=1 GET= M=-1")
    // clang -E: K(0, )(x) -> t6+t6
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define K(a, b) TWICE b\n#define M(x) K(0, )(x)\n"), "TWICE=2 K=0,1 M=-1")
    // clang -E: C(0)(x) -> 0 + floor(t7), one use
    t |> equal(macro_uses("#define C(a) a + floor\n#define M(x) C(0)(x)\n"), "C=1 M=1")
    // K(0)(x continues outside the body and K returns TWICE: unknown
    t |> equal(macro_uses("#define TWICE(a) a+a\n#define K(a) TWICE\n#define M(x) K(0)(x\n"), "TWICE=2 K=0 M=-1")
}

[test(description = "a _Pragma written in a macro's replacement is placed at the expansion location, the outermost call's name, as the pinned clang places it: its diagnostic and its ledger entry; one written in a call's argument stays at its own place, as clang's diagnostic shows it")]
def test_pragma_from_a_body_placed_at_the_call(t : T?) {
    let text = ("#define W(x) x _Pragma(\"GCC warning \\\"x\\\"\")\n#define O(y) W(y)\nint a;\n\n  int b = O(1);\n"
        + "#define P(z) _Pragma(\"listing\") z\n  P(2)\n#define T(v) v\nint c = T(1\n+ _Pragma(\"GCC warning \\\"a\\\"\") 2);\n")
    var pp <- started([("main.c", text)])
    stream(pp)
    t |> equal(diagnostics(pp), "W 5:11 x | W 10:3 a")
    t |> equal(join([for (p in pp.pragmas); "{p.line}:{p.col} {p.text}"], " / "), "7:3 listing")
}

// each diagnostic's place and the place its macro's body wrote the token at fault, `-` for none
def private body_places(pp : Preprocessor) : string {
    let parts <- [for (d in pp.diags); d.spelling.line != 0 ? "{d.line}:{d.col}<{d.spelling.line}:{d.spelling.col} {d.what}" : "{d.line}:{d.col}<- {d.what}"]
    return join(parts, " | ")
}

[test(description = "an error at a token a macro's body brings stands at the macro's use, as clang places it: the name at the top of the body's calls, in the source or an argument written there; the body's place is kept as the spelling")]
def test_body_errors_at_the_use(t : T?) {
    var pp <- started([("main.c", ("#define G(x) x ## .\n#define F(y) y\nF(\nG(a))\n#define H(a) F(G(a))\nH(b)\n#define T F(\n#define I(x) x\nI(T) 1)\n" +
                                   "#define two 1 2\n#if two\n#endif\n#define Z() z\n#define Y Z(1)\nY\n"))])
    stream(pp)
    t |> equal(body_places(pp), ("4:1<1:16 pasting formed 'a.', an invalid preprocessing token | 6:1<1:16 pasting formed 'b.', an invalid preprocessing token | " +
                                 "9:3<7:11 unterminated function-like macro invocation | 11:5<10:15 token is not a valid binary operator in a preprocessor subexpression | " +
                                 "15:1<14:13 too many arguments provided to function-like macro invocation"))
}

[test(description = "an #if error at a token a # or a ## made stands at the use of the macro that made it, as clang places it, also when the token reached the line through another macro's argument; its own place is kept as the spelling")]
def test_made_token_errors_at_the_maker(t : T?) {
    var pp <- started([("main.c", ("#define S(x) #x\n#define FF(x) x\n#define CAT(a,b) a##b\n#define G(x) FF(x)\n#if FF(  S(a))\n#endif\n" +
                                   "#if FF(  CAT(1,.))\n#endif\n#if S(a)\n#endif\n#if FF( G( CAT(2,.)))\n#endif\n#if FF( (1) S(b))\n#endif\n"))])
    stream(pp)
    t |> equal(body_places(pp), ("5:10<1:14 invalid token at start of a preprocessor expression | 7:10<7:14 floating point literal in preprocessor expression | " +
                                 "9:5<1:14 invalid token at start of a preprocessor expression | 11:12<11:16 floating point literal in preprocessor expression | " +
                                 "13:13<1:14 token is not a valid binary operator in a preprocessor subexpression"))
}

[test(description = "a name spelled with a UCN is the name in UTF-8 (C11 6.4.3), as clang reads it: a macro defined in one spelling is found in the other, the name is handed out in UTF-8, # keeps the spelling as written and ## forms the UTF-8 name")]
def test_ucn_names(t : T?) {
    let r = expanded(("#define S(x) #x\n#define CAT(a,b) a##b\n#define \\u00c1 two\n\u00c1 \\u00C1 \\U000000c1\nS(\\u00c1) S(\u00c1)\n" +
                      "CAT(\\u00c1,x) CAT(x,\\u00e9)\ncaf\\u00e9 caf\u00e9\n#define caf\u00e9 3\ncaf\\u00e9\n#ifdef caf\\u00e9\nyes\n#endif\n"))
    t |> equal(r.out, "two two two | \"\\u00c1\" \"\u00c1\" | \u00c1x x\u00e9 | caf\u00e9 caf\u00e9 | 3 | yes")
    t |> equal(r.diags, "")
}

[test(description = "a query of the #if evaluator in the text is replaced by its answer, as clang does: the attribute queries' operand expanded, the others' as written, __has_c_attribute's answer with L; __has_include, __has_include_next and __has_embed there are clang's error and stay; a token in place of the ( is an error and gives 0")]
def test_queries_in_text(t : T?) {
    var pp <- started([("main.c", ("#define U unused\n#define D __has_attribute(unused)\n#define F(X) __has_attribute(X)\n" +
                                   "a __has_attribute(unused) __has_attribute(U) __has_builtin(U) D F(U) __has_attribute(\nunused) __has_attribute(nonesuch)\n" +
                                   "b __has_c_attribute(deprecated) __has_c_attribute(foo) __is_identifier(foo)\n" +
                                   "c __has_include(<x.h>) __has_attribute x end\n"))])
    pp.eval.features.answers |> insert("__has_attribute unused", 1l)
    pp.eval.features.answers |> insert("__has_c_attribute deprecated", 201904l)
    t |> equal(stream(pp), "a 1 1 0 1 1 1 0 | b 201904L 0 1 | c __has_include ( < x . h > ) 0 end")
    t |> equal(diagnostics(pp), "E 7:3 '__has_include' must be used within a preprocessing directive | E 7:40 missing '(' after '__has_attribute'")
}

[test(description = "a query in the text reads the token after its name unexpanded, as clang does: a macro bringing the ( is the token in its place, an error, and consumed; a query an argument or the unit ends in before its ( or its ) is clang's error where the reader stands, and hands out nothing")]
def test_query_in_text_ends(t : T?) {
    let r = expanded(("#define F(x) x(unused) end\na F(__has_attribute) b\n#define G(x) [x]\nc G(__has_attribute) d\n#define LP (\n" +
                      "a __has_attribute LP unused) b\ne __has_attribute("))
    t |> equal(r.out, "a ( unused ) end b | c [ ] d | a 0 unused ) b | e")
    t |> equal(r.diags, ("E 2:20 missing '(' after '__has_attribute' | E 4:20 missing '(' after '__has_attribute' | " +
                         "E 6:19 missing '(' after '__has_attribute' | E 7:19 unterminated function-like macro invocation"))
    let at_end = expanded("a __has_attribute")
    t |> equal(at_end.out, "a")
    t |> equal(at_end.diags, "E 1:18 missing '(' after '__has_attribute'")
}

[test(description = "an empty argument in __VA_OPT__'s contents is a placemarker, and the contents keep theirs, so ## beside __VA_OPT__ pastes with it and the token next to it stays apart (C23 6.10.5.1), as clang reads it")]
def test_va_opt_placemarkers(t : T?) {
    let defs = ("#define ab def\n#define bc ghi\n#define abc jkl\n#define F5(x,...) a ## __VA_OPT__(x##x 1) ## a\n#define F6(x,...) a ## __VA_OPT__(1 x##x) ## a\n" +
                "#define F8(x,...) __VA_OPT__(f0 x) ## 1\n#define F14(x,...) a ## __VA_OPT__(x b x) ## c\n#define F22(x,...) 1 ## __VA_OPT__(x 2) ## 3\n")
    t |> equal(expanded("{defs}F5(,1) F6(,1) F8(,1) F14(,1) F22(,1) F5(2,1) F22(4,1) F14(,)\n").out, "a 1a a1 a f0 1 a b c 1 23 a22 1a 14 23 ac")
}

[test(description = "__VA_OPT__'s spacing follows clang's: the first token of its contents keeps its own space, the token after it takes the )'s, or a placemarker's ending the contents, and when the contents are dropped any space inside the parentheses; # shows it")]
def test_va_opt_spacing(t : T?) {
    let defs = ("#define S(x) #x\n#define XS(x) S(x)\n#define I(x,...) [__VA_OPT__( x )] [ __VA_OPT__(x) ]\n#define H(...) <__VA_OPT__(a b)##__VA_OPT__(c d)>\n" +
                "#define J(x,...) [__VA_OPT__(x )##b] [a##__VA_OPT__(x )b] [__VA_OPT__( a x)] [__VA_OPT__ (x)]\n")
    t |> equal(expanded("{defs}XS(I(q,1)) XS(I(,1)) XS(H()) XS(J(q)) XS(J(q,1)) XS(J(,1))\n").out,
               "\"[ q ] [ q ]\" \"[ ] [ ]\" \"< >\" \"[ b] [a b] [ ] []\" \"[qb] [aq b] [ a q] [q]\" \"[ b] [a b] [ a ] []\"")
}

[test(description = "a token pasted onto a placemarker takes the placemarker's space, the parameter's, not its own, as clang spaces it: # shows it")]
def test_paste_onto_placemarker_space(t : T?) {
    let defs = ("#define S(x) #x\n#define XS(x) S(x)\n#define C(x,y) [ x ## y ]\n#define D(x,y) [x ## y]\n#define E(a,x,y) a x ## y\n" +
                "#define T(x,...) #__VA_OPT__( x q)\n#define V(x,...) #__VA_OPT__(a3 x ## b ## x c)\n")
    t |> equal(expanded("{defs}XS(C(,b)) XS(D(, b)) XS(E(q,,b)) XS(E(q,b,)) T(,1) V(,1)\n").out, "\"[ b ]\" \"[b]\" \"q b\" \"q b\" \"q\" \"a3 b c\"")
}

[test(description = "#pragma push_macro of a builtin name saves the builtin, and pop_macro gives it back after an #undef and a #define, as clang saves a builtin's definition; a _Pragma does the same")]
def test_push_pop_builtin(t : T?) {
    let r = expanded(("#pragma push_macro(\"__LINE__\")\n#undef __LINE__\n#define __LINE__ 142\na __LINE__\n#pragma pop_macro(\"__LINE__\")\nb __LINE__\n" +
                      "_Pragma(\"push_macro(\\\"__FILE__\\\")\") \n#undef __FILE__\nc __FILE__\n_Pragma(\"pop_macro(\\\"__FILE__\\\")\") d __FILE__\n"))
    t |> equal(r.out, "a 142 | b 6 | c __FILE__ | d \"main.c\"")
}

[test(description = "an include query's < with no > after it on the line takes the tokens after it with expansion, as clang reads them when it lexes no header name there: a macro can bring the > and the )")]
def test_has_include_operand_closed_by_macro(t : T?) {
    let r = expanded("#define m4 nonesuch.h>)\n#define m5 <nonesuch.h>\n#if __has_include (<m4\nyes\n#else\nno\n#endif\n#if __has_include (m5) || __has_include(<m5>)\nyes2\n#endif\n")
    t |> equal(r.out, "no")
    t |> equal(r.diags, "")
}

[test(description = "an include query's < whose > is the first byte of a >> on the line is a header name, as clang lexes it: clang then wants the ) and reads the second > as an expression (clang 22: E 1:20, E 1:29)")]
def test_closed_ahead_by_shr(t : T?) {
    let r = expanded("#if __has_include(<stddef.h>>0)\nyes\n#endif\n")
    t |> equal(r.out, "")
    t |> equal(r.diags, "E 1:20 missing ')' after '__has_include' | E 1:29 invalid token at start of a preprocessor expression")
}

[test(description = "an include query's header name ends at the first > byte of a >>, >= or >>= as clang lexes it, the rest of that token left after it: <a>> leaves >, <a>=b> leaves =, <a>>=b leaves >= (clang 22: E 1:20, E 1:22 for each)")]
def test_closed_ahead_by_ge_and_shr_assign(t : T?) {
    for (src in ["#if __has_include(<a>>)\nyes\n#endif\n", "#if __has_include(<a>=b>)\nyes\n#endif\n", "#if __has_include(<a>>=b)\nyes\n#endif\n"]) {
        let r = expanded(src)
        t |> equal(r.out, "")
        t |> equal(r.diags, "E 1:20 missing ')' after '__has_include' | E 1:22 invalid token at start of a preprocessor expression")
    }
}

[test(description = "an include query with no ) after its name is clang's error just past the name's first token and gives no value: the expression reads on from the token in the )'s place, so the condition stands (clang 22: 1:20 and 4:24 with no other error, groups taken; 7:28, then 7:30 expected end of line, group taken)")]
def test_include_query_missing_paren_gives_no_value(t : T?) {
    let r = expanded("#if __has_include(<nope.h> 1\nyes\n#endif\n#if 2 + __has_include(<nope.h> 0\nno\n#endif\n#if 2 + __has_include(\"a.h\" 3) \nz\n#endif\n",
                     [("a.h", "")])
    t |> equal(r.out, "yes | no | z")
    t |> equal(r.diags, "E 1:20 missing ')' after '__has_include' | E 4:24 missing ')' after '__has_include' | E 7:28 missing ')' after '__has_include' | E 7:30 expected end of line in preprocessor expression")
}

[test(description = "an include query's < that a macro body brings is no header name, so a >> there closes nothing: #define Q __has_include(<a>>) / #if Q is expected '>' with no 'missing )' and the group not taken (clang 22: E 2:6 expected '>' and E 2:6 expected value at the line's end); #define L < / __has_include(L a.h>>0) the same at 2:28")]
def test_macro_body_shr_closes_no_header_name(t : T?) {
    let r = expanded("#define Q __has_include(<a>>)\n#if Q\nyes\n#endif\n")
    t |> equal(r.out, "")
    t |> equal(r.diags, "E 2:6 expected '>' | E 2:6 expected value in expression")
    let l = expanded("#define L <\n#if __has_include(L a.h>>0)\nyes\n#endif\n")
    t |> equal(l.out, "")
    t |> equal(l.diags, "E 2:28 expected '>' | E 2:28 expected value in expression")
}

[test(description = "an include query's missing ) for a name a macro body brings is placed past the macro's use (PP 2:6, clang 22 none: 'error: missing ')' after '__has_include'' with notes only), then clang's 'expected end of line' at the use 2:5; the group is taken")]
def test_include_query_missing_paren_in_macro_body_place(t : T?) {
    let r = expanded("#define Q2 __has_include(<a.h> 1)\n#if Q2\nyes2\n#endif\n", [("a.h", "")])
    t |> equal(r.out, "yes2")
    t |> equal(r.diags, "E 2:6 missing ')' after '__has_include' | E 2:5 expected end of line in preprocessor expression")
}

[test(description = "a name holding a raw character Annex D does not admit is one name, as clang lexes it: #define a\u00abb defines that name, not a, and its use is replaced (clang 22 -E: 1 a)")]
def test_define_name_with_raw_non_annex_d_character(t : T?) {
    let r = expanded("#define a\u00abb 1\na\u00abb a\n")
    t |> equal(r.out, "1 a")
    t |> equal(r.diags, "")
}

[test(description = "a GNU comma that ## pastes onto the token before it goes with that ## when the call wrote no variadic argument, as clang drops both: x ## , ## __VA_ARGS__ of A(1) is 1, and the paste errors stand when a variadic argument is written")]
def test_pasted_gnu_comma(t : T?) {
    let r = expanded("#define A(x,...) x##,##__VA_ARGS__\n[A(1)] [A(1,2)] [A(1,)] [A()]\n")
    t |> equal(r.out, "[ 1 ] [ 1 , 2 ] [ 1 , ] [ ]")
    t |> equal(r.diags, "E 2:9 pasting formed '1,', an invalid preprocessing token | E 2:18 pasting formed '1,', an invalid preprocessing token")
}

[test(description = "a GNU comma stays when a ## follows __VA_ARGS__ and the variadic argument is empty, written or not: the comma is pasted both ways, with clang's errors, as clang reads it; a written argument is still not pasted onto the comma")]
def test_gnu_comma_pasted_after(t : T?) {
    let r = expanded(("#define B(x,...) [x ## , ## __VA_ARGS__ ## z]\nB(1) B(1,2) B(1,)\n#define C(...) [a , ## __VA_ARGS__ ## z]\nC() C(q)\n" +
                      "#define D(x,...) [x , ## __VA_ARGS__ ## z]\nD(1)\n"))
    t |> equal(r.out, "[ 1 , z ] [ 1 , 2z ] [ 1 , z ] | [ a , z ] [ a , qz ] | [ 1 , z ]")
    t |> equal(r.diags, ("E 2:1 pasting formed '1,', an invalid preprocessing token | E 2:1 pasting formed ',z', an invalid preprocessing token | " +
                         "E 2:6 pasting formed '1,', an invalid preprocessing token | E 2:13 pasting formed '1,', an invalid preprocessing token | " +
                         "E 2:13 pasting formed ',z', an invalid preprocessing token | E 4:1 pasting formed ',z', an invalid preprocessing token | " +
                         "E 6:1 pasting formed ',z', an invalid preprocessing token"))
}

let private STR = "#define S(x) #x\n#define XS(x) S(x)\n"

[test(description = "a diagnostic at an argument token written in the source stands at that token, not at the macro's use: clang reports F(1 2)'s 2 at 2:9")]
def test_source_argument_keeps_its_place(t : T?) {
    t |> equal(expanded("#define F(x) x\n#if F(1 2)\n#endif\n").diags, "E 2:9 token is not a valid binary operator in a preprocessor subexpression")
}

[test(description = "pp_token_span of an identifier spelled with a UCN gives its UTF-8 name, as clang's -E prints it")]
def test_ucn_span_is_utf8(t : T?) {
    var pp <- started([("main.c", "caf\\u00e9 \\U000000c1x\n")])
    var parts : array<string>
    while (pp_next_token(pp)) {
        let span = pp_token_span(pp)
        parts |> push(build_string() $(var out) {
            for (i in range(span.len)) {
                out |> write_char(int(unsafe(span.data[i])))
            }
        })
    }
    t |> equal(join(parts, " "), "caf\u00e9 \u00c1x")
}

[test(description = "a feature query the input ends in is clang's unterminated call and hands nothing out")]
def test_query_the_input_ends_in(t : T?) {
    let r = expanded("a __has_attribute(unused")
    t |> equal(r.out, "a")
    t |> success(find(r.diags, "unterminated function-like macro invocation") >= 0, r.diags)
}

[test(description = "an operand pasted with a __VA_OPT__ whose contents start with a placemarker is the operand as written: # shows caf\\u00e9, not its UTF-8 name (clang)")]
def test_paste_with_leading_placemarker_keeps_spelling(t : T?) {
    t |> equal(expanded("{STR}#define F(a,x,...) a ## __VA_OPT__(x b)\nXS(F(caf\\u00e9,,1)) XS(F(z,,1))\n").out, "\"caf\\u00e9 b\" \"z b\"")
}

[test(description = "__VA_OPT__ contents that are only a placemarker carry the space before __VA_OPT__ to the next token: [a __VA_OPT__(x)b] of F(,1) shows [a b] (clang)")]
def test_va_opt_only_placemarkers_carry_space(t : T?) {
    t |> equal(expanded("{STR}#define F(x,...) [a __VA_OPT__(x)b]\nXS(F(,1))\n").out, "\"[a b]\"")
}

[test(description = "an expanded parameter's placemarker in __VA_OPT__ keeps its space, and a body token pasted onto it takes that space: [__VA_OPT__(z x)##y] of F(,,1) shows [ y] (clang)")]
def test_va_opt_expanded_placemarker_space(t : T?) {
    t |> equal(expanded("{STR}#define F(z,x,...) [__VA_OPT__(z x)##y]\nXS(F(,,1))\n").out, "\"[ y]\"")
}

[test(description = "a name a _Pragma operand spells with a UCN is interned by its UTF-8 name: GCC poison caf\\u00e9 poisons café (clang 1:34)")]
def test_pragma_operand_ucn_name(t : T?) {
    let r = expanded("_Pragma(\"GCC poison caf\\\\u00e9\") caf\\u00e9 x\n")
    t |> equal(r.out, "café x")
    t |> equal(r.diags, "E 1:34 attempt to use a poisoned identifier")
}


[test(description = "a feature query with no ( after one whose evaluation erred reports only its own error: clang 1:27 and 1:46")]
def test_query_without_paren_after_an_erroneous_one(t : T?) {
    t |> equal(expanded("a __has_feature(c_alignas x) __has_attribute y\n").diags,
               "E 1:27 missing ')' after 'c_alignas' | E 1:46 missing '(' after '__has_attribute'")
}

[test(description = "a feature query with no ( after an #if whose query erred reports only its own error: clang 1:28 and 3:19, c 0 z")]
def test_query_without_paren_after_an_erroneous_if(t : T?) {
    let r = expanded("#if __has_attribute(unused x)\n#endif\nc __has_attribute y z\n")
    t |> equal(r.out, "c 0 z")
    t |> equal(r.diags, "E 1:28 missing ')' after 'unused' | E 3:19 missing '(' after '__has_attribute'")
}

[test(description = "a feature query the input ends in: clang reads on to the end, missing ')' at the token after the operand and the unterminated call at the end (4:1, 4:2), b swallowed")]
def test_query_unterminated_at_clangs_place(t : T?) {
    let r = expanded("a __has_attribute(unused\n\n\nb\n")
    t |> equal(r.out, "a")
    t |> equal(r.diags, "E 4:1 missing ')' after 'unused' | E 4:2 unterminated function-like macro invocation")
}

[test(description = "a feature query ending the input with no ( is clang's error just past its name and hands nothing out")]
def test_query_ending_the_input(t : T?) {
    let r = expanded("a __has_attribute\n")
    t |> equal(r.out, "a")
    t |> equal(r.diags, "E 1:18 missing '(' after '__has_attribute'")
}

[test(description = "c-c++-common/cpp/named-universal-char-escape-6.c's shapes: an incomplete `\\N` leaves the macro name before it a call's name, a named UCN clang reads is in the name, which then is no macro, and a name pasted with a named UCN, and one a named UCN spells in `#define`, is the macro of its numeric spelling (clang 22 -E)")]
def test_named_ucn_shapes(t : T?) {
    let r = expanded("#define z(x) 0\n#define a z(\nint b = a\\N\{\});\nint c = a\\N\{);\nint d = a\\N);\nint e = a\\NARG);\nint j = a\\N\{LATIN SMALL LETTER A WITH ACUTE\});\n#define CAT(p, q) p##q\n#define x\\u03B1 pasted\nCAT(x, \\N\{GREEK SMALL LETTER ALPHA\})\n#define M\\N\{GREEK SMALL LETTER ALPHA\} 7\nM\\u03B1 M\\N\{GREEK SMALL LETTER ALPHA\}\n")
    t |> equal(r.out, "int b = 0 ; | int c = 0 ; | int d = 0 ; | int e = 0 ; | int j = a\u00E1 ) ; | pasted | 7 7")
    t |> equal(r.diags, "")
}

[test(description = "a UCN naming $ in a name is clang's error and keeps its bytes, a token of its own: \\u0024y is not the macro $y (clang 22)")]
def test_dollar_ucn_is_not_dollar(t : T?) {
    var pp <- started([("main.c", "#define $y 5\n\\u0024y\n")])
    t |> equal(stream(pp), "\\u0024 y")
    t |> equal(diagnostics(pp), "")
    t |> equal(join([for (d in pp.lx.diags); "{d.line}:{d.col} {d.what}"], " | "), "2:1 character '$' cannot be specified by a universal character name")
}

[test(description = "an #embed line is macro-expanded as clang lexes it: the resource name, a parameter name and the tokens of prefix and limit; the tokens it hands out expand no further, and a macro name in the directive layer alone is left to PP.3 (clang 22 -E -P: probes s2f/i2 macro_name.c, a.c, lay.c)")]
def test_embed_macro_expanded(t : T?) {
    let files <- [("small.bin", "abc")]
    let named = expanded("#define NAME \"small.bin\"\n#define P 5\n#define L limit(1)\nint i[] = \{\n#embed NAME prefix(P,) L\n\};\n", files)
    t |> equal(named.out, "int i [ ] = \{ 5 , 97 \} ;")
    t |> equal(named.diags, "W 5:2 #embed is a C23 extension")
    t |> equal(expanded("#define P 5\nint s[] = \{\n#embed \"small.bin\" prefix(P,) limit(P - 4)\n\};\n", files).out, "int s [ ] = \{ 5 , 97 \} ;")
    t |> equal(expanded("#define F(x) x\n#embed \"small.bin\" limit(1) suffix(F)\n(2)\n", files).out, "97 F ( 2 )")
}

[test(description = "#include, #include_next, #import, #pragma and #embed inside a call's arguments are clang's error at their name and dropped, no file read and no pragma kept; #if and #warning there are done; a directive after a function-like name with no ( is done and the name is no call (clang 22 -E -P: probes s2f/i2/i3 inargs.c, inargs_other.c, lookahead.c)")]
def test_directives_in_macro_arguments(t : T?) {
    let files <- [("inc.h", "q\n"), ("small.bin", "abc")]
    let got = expanded("#define F(x) [x]\nF(\n#pragma foo\n)\nF(\n#import \"inc.h\"\n)\nF(\n#include_next \"inc.h\"\n)\nF(\n#embed \"small.bin\"\n)\nF(1\n#if 1\n2\n#endif\n)\nF(\n#warning w\n)\nF(\n#include \"inc.h\"\n)\nend\n", files)
    t |> equal(got.out, "[ ] | [ ] | [ ] | [ ] | [ 1 2 ] | [ ] | [ ] | end")
    t |> equal(got.diags, "E 3:2 embedding a #pragma directive within macro arguments is not supported | E 6:2 embedding a #import directive within macro arguments is not supported | E 9:2 embedding a #include_next directive within macro arguments is not supported | E 12:2 embedding a #embed directive within macro arguments is not supported | W 20:2 w | E 23:2 embedding a #include directive within macro arguments is not supported")
    let ahead = expanded("#define F(x) [x]\n#define G 1\nF\n#embed \"small.bin\"\nG\n", files)
    t |> equal(ahead.out, "F 97 , 98 , 99 1")
}

[test(description = "a `defined` a macro expansion produces in a condition is clang's warning once its operand is read whole: from an object-like body or any macro argument, not from a function-like body; an error before or in its operand leaves it out (clang 22 -E: probes fixup_b/t12)")]
def test_defined_from_expansion(t : T?) {
    let cases <- [
        ("#define D defined(X)\n#define P(x) x x\n#if P(D)\n#endif\n", "W 3:7 macro expansion producing 'defined' has undefined behavior | E 3:7 token is not a valid binary operator in a preprocessor subexpression"),
        ("#define P(x) x\n#if P(defined X)\n#endif\n", "W 2:7 macro expansion producing 'defined' has undefined behavior"),
        ("#define D defined(X)\n#define P(x) x\n#if P(D)\n#endif\n", "W 3:7 macro expansion producing 'defined' has undefined behavior"),
        ("#define D defined(X)\n#define P(x) x || x\n#if P(D)\n#endif\n", "W 3:7 macro expansion producing 'defined' has undefined behavior | W 3:7 macro expansion producing 'defined' has undefined behavior"),
        ("#define Q() defined X\n#if Q()\n#endif\n", ""),
        ("#define D defined(X) || defined(Y)\n#if D\n#endif\n", "W 2:5 macro expansion producing 'defined' has undefined behavior | W 2:5 macro expansion producing 'defined' has undefined behavior"),
        ("#define D defined(X)\n#define P(x) x\n#if P(D) || P(D)\n#endif\n", "W 3:7 macro expansion producing 'defined' has undefined behavior | W 3:15 macro expansion producing 'defined' has undefined behavior"),
        ("#define P(x) x defined Y\n#if P(defined X ||)\n#endif\n", "W 2:7 macro expansion producing 'defined' has undefined behavior"),
        ("#define D defined(X\n#if D\n#endif\n", "E 2:6 missing ')' after 'defined'"),
        ("#define D defined\n#if D\n#endif\n", "E 2:6 macro name missing"),
        ("#define D defined 1\n#if D\n#endif\n", "E 2:5 macro name must be an identifier"),
        ("#define D defined(X)\n#if 0 && D\n#endif\n", "W 2:10 macro expansion producing 'defined' has undefined behavior"),
        ("#define D defined(X)\n#if 1 ? 1 : D\n#endif\n", "W 2:13 macro expansion producing 'defined' has undefined behavior"),
        ("#define Q() defined X\n#define P(x) x\n#if P(Q())\n#endif\n", "W 3:7 macro expansion producing 'defined' has undefined behavior"),
        ("#define Q() defined X\n#define O Q()\n#if O\n#endif\n", ""),
    ]
    for (c in cases) {
        t |> equal(expanded(c._0).diags, c._1)
    }
}

[test(description = "what a pragma's end cuts off stands where clang puts it: a `_Pragma` operand's end at the operator (its use, for a macro's), a #pragma line's end past its last token, a splice after it included, a #pragma pack's operands macro-expanded first (clang 22 -fsyntax-only: probes fixup_b/t9)")]
def test_pragma_end_places(t : T?) {
    let cases <- [
        ("_Pragma(\"GCC warning(\\\"x\\\"\")   int a;\n", "E 1:1 pragma warning requires parenthesized string"),
        ("int x; _Pragma(\"GCC warning\")   int a;\n", "E 1:8 pragma warning requires parenthesized string"),
        ("_Pragma(\"GCC error(\\\"x\\\" \\\"y\\\"\")\n", "E 1:1 pragma error requires parenthesized string"),
        ("#define P _Pragma(\"GCC warning(\\\"x\\\"\")\n  P int a;\n", "E 2:3 pragma warning requires parenthesized string"),
        ("  _Pragma(\"pack(push,\")\n", "W 1:3 expected integer or identifier in '#pragma pack' - ignored"),
        ("#pragma pack(push,  \\\n\n", "W 1:21 expected integer or identifier in '#pragma pack' - ignored"),
        ("#pragma pack(push \n", "W 1:19 missing ')' after '#pragma pack' - ignoring"),
        ("#define Q(x) _Pragma(#x)\n Q(pack(push,))\n", "W 2:2 expected integer or identifier in '#pragma pack' - ignored"),
        ("#define C ,\n#pragma pack(push C\n", "W 2:20 expected integer or identifier in '#pragma pack' - ignored"),
    ]
    for (c in cases) {
        t |> equal(expanded(c._0).diags, c._1)
    }
}

[test(description = "a #pragma pack its macro-expanded operands make malformed is still a pack entry, ignored, the alignment kept, as clang's -E prints its line and its compile ignores it; a _Pragma that a pack's operands expand to is an entry clang's -E prints no line of (clang 22 -E and -fsyntax-only: probes pragma6)")]
def test_pack_ignored_entries(t : T?) {
    let cases <- [
        ("#define push bar\n#define foo _Pragma (\"pack(push)\")\nfoo\nint i;\n#pragma pack(pop)\n",
         "3:1@0 ignored 0 -> 0 | 5:2@3 pop 0 -> 0", "W 3:1 unknown action for '#pragma pack' - ignored | W 5:9 #pragma pack(pop, ...) failed: stack empty"),
        ("#define foo _Pragma (\"pack(push)\")\nfoo\nint i;\n#pragma pack(pop)\n", "2:1@0 push 0 -> 0 | 4:2@3 pop 0 -> 0", ""),
        ("#pragma pack(4)\n_Pragma(\"pack(foo)\") int b; _Pragma(\"pack(push,)\") int c;\n",
         "1:2@0 set 4 -> 4 | 2:1@0 ignored 0 -> 4 | 2:29@3 ignored 0 -> 4",
         "W 2:1 unknown action for '#pragma pack' - ignored | W 2:29 expected integer or identifier in '#pragma pack' - ignored"),
        ("#define push bar\n#define foo _Pragma (\"pack(push)\")\n#pragma pack(4)\n#pragma pack(foo)\n",
         "3:2@0 set 4 -> 4 | 4:14@0 ignored 0 -> 4 unprinted | 4:2@0 reset 0 -> 0", "W 4:14 unknown action for '#pragma pack' - ignored"),
    ]
    for (c in cases) {
        var pp <- started([("main.c", c._0)])
        while (pp_next_token(pp)) {
            pass
        }
        var inscope rows <- [for (p in pp.packs); "{p.line}:{p.col}@{p.emitted} {p.action} {p.value} -> {p.current}{p.unprinted ? " unprinted" : ""}"]
        t |> equal(join(rows, " | "), c._1, c._0)
        t |> equal(join([for (d in pp.diags); "{d.severity == PpSeverity.error ? "E" : "W"} {d.line}:{d.col} {d.what}"], " | "), c._2, c._0)
    }
}

[test(description = "the compile view pulls a pragma's operands one expanded token at a time: a well-formed pack or STDC _Pragma among them is one annotation token, consumed and never applied, so it makes no entry; any other _Pragma runs, its entry unprinted, as clang's -E prints no line of it; the print view makes the entries clang's -E prints - none for FENV_ROUND's operands, which -E leaves as written, a printed one for push_macro's, pop_macro's and GCC warning's, which -E expands (clang 22 -E and -fsyntax-only: probes pragma6b d1, d2, d4, d5, b2, c2, f1)")]
def test_pragma_operands_unprinted(t : T?) {
    let cases <- [
        ("#define foo _Pragma(\"pack(2)\")\n#pragma STDC FENV_ROUND foo\n", " || 2:2@0 STDC FENV_ROUND foo", " || 2:2@0 STDC FENV_ROUND foo"),
        ("#define foo FE_UPWARD _Pragma(\"pack(2)\")\n#pragma STDC FENV_ROUND foo\n", " || 2:2@0 STDC FENV_ROUND foo", " || 2:2@0 STDC FENV_ROUND foo"),
        ("#define foo _Pragma(\"whatever 1\")\n#pragma STDC FENV_ROUND foo\n", " || 2:25@0 whatever 1 unprinted | 2:2@0 STDC FENV_ROUND foo", " || 2:2@0 STDC FENV_ROUND foo"),
        ("#define bar _Pragma(\"whatever 1\")\n#define foo _Pragma(\"STDC FENV_ROUND bar\")\n#pragma pack(foo)\n",
         "3:2@0 reset 0 -> 0 || 3:14@0 whatever 1 unprinted | 3:14@0 STDC FENV_ROUND bar unprinted", "3:2@0 ignored 0 -> 0 || "),
        ("#define X 1\n#define foo \"X\" _Pragma(\"pack(2)\")\n#pragma push_macro(foo)\n", " || ", "3:20@0 set 2 -> 2 || "),
        ("#define X 1\n#define foo \"X\" _Pragma(\"pack(2)\")\n#pragma pop_macro(foo)\n", " || ", "3:19@0 set 2 -> 2 || "),
        ("#define foo \"w\" _Pragma(\"pack(2)\")\n#pragma GCC warning foo\n", " || ", "2:21@0 set 2 -> 2 || "),
        ("#define foo FE_UPWARD\n#pragma STDC FENV_ROUND foo\n", " || 2:2@0 STDC FENV_ROUND foo", " || 2:2@0 STDC FENV_ROUND foo"),
    ]
    for (c in cases) {
        for (print_view in [false, true]) {
            var pp <- started([("main.c", c._0)])
            pp.print_view = print_view
            stream(pp)
            var inscope packs <- [for (p in pp.packs); "{p.line}:{p.col}@{p.emitted} {p.action} {p.value} -> {p.current}{p.unprinted ? " unprinted" : ""}"]
            var inscope pragmas <- [for (p in pp.pragmas); "{p.line}:{p.col}@{p.emitted} {p.text}{p.unprinted ? " unprinted" : ""}"]
            t |> equal("{join(packs, " | ")} || {join(pragmas, " | ")}", print_view ? c._2 : c._1, "{c._0} print_view={print_view}")
        }
    }
}

[test(description = "the print view reads clang's -E stream: a pack's and a STDC FENV_ROUND's operands stay as written, so a _Pragma, push_macro or poison among them does nothing and makes no entry, and no pack or FENV_ROUND warning is raised, as clang's -E raises none; a message's operands expand, its inner pragma's entry made before its own; a diagnostic pragma that does not act is no entry in either view, one that acts is the line clang's -E prints (clang 22 -E: probes pragma6b a7, a12, f3 k06, k10, k10c, k20, b5 v1-v3, w1, r1, s1, k10, k10d, k10f, k10g)")]
def test_pragma_print_view(t : T?) {
    let cases <- [
        ("#define foo _Pragma(\"GCC poison x\")\n#pragma pack(foo)\nint x;\n", "int x ;", "2:2@0 ignored 0 -> 0 || ", ""),
        ("#define X 1\n#define foo _Pragma(\"push_macro(\\\"X\\\")\")\n#pragma pack(foo)\n#undef X\n#pragma pop_macro(\"X\")\nint f = X;\n",
         "int f = X ;", "3:2@0 ignored 0 -> 0 || ", "W 5:9 pragma pop_macro could not pop 'X', no matching push_macro"),
        ("#define foo _Pragma(\"GCC poison x\") 4\n#pragma pack(foo)\nstruct S \{ char c; int x; \};\n", "struct S \{ char c ; int x ; \} ;", "2:2@0 ignored 0 -> 0 || ", ""),
        ("#pragma pack(bar)\nint x;\n", "int x ;", "1:2@0 ignored 0 -> 0 || ", ""),
        ("#pragma STDC FP_CONTRACT junk\n#pragma STDC FOO\n#pragma STDC FENV_ROUND FE_UPWARD\n#pragma STDC FENV_ROUND bad\n#pragma STDC FP_CONTRACT ON x\nint i;\n", "int i ;",
         " || 1:2@0 STDC FP_CONTRACT junk | 2:2@0 STDC FOO | 3:2@0 STDC FENV_ROUND FE_UPWARD | 4:2@0 STDC FENV_ROUND bad | 5:2@0 STDC FP_CONTRACT ON x", ""),
        ("#define foo _Pragma(\"pack(2)\")\n#pragma STDC FENV_ROUND foo\n", "", " || 2:2@0 STDC FENV_ROUND foo", ""),
        ("#define foo \"m\" _Pragma(\"pack(2)\")\n#pragma message(foo)\nint i;\n", "int i ;", "2:17@0 set 2 -> 2 || 2:2@0 message(\"m\")", "W 2:9 m"),
        ("#define foo ignored \"-Wunused-variable\"\n#pragma clang diagnostic foo\n#pragma GCC diagnostic pop\n#pragma GCC diagnostic push x\n#pragma GCC diagnostic pop\nint i;\n",
         "int i ;", " || 4:2@0 GCC diagnostic push | 5:2@0 GCC diagnostic pop",
         "W 2:29 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 3:27 pragma diagnostic pop could not pop, no matching push | W 4:29 unexpected token in pragma diagnostic"),
        ("#pragma clang diagnostic push x y\n#pragma clang diagnostic pop  z\n#pragma clang   diagnostic   ignored   \"-Rpa\" \"ss\"\n_Pragma(\"GCC diagnostic push   x\")\nint i;\n",
         "int i ;", " || 1:2@0 clang diagnostic push | 2:2@0 clang diagnostic pop | 3:2@0 clang diagnostic ignored \"-Rpass\" | 4:1@0 GCC diagnostic push",
         "W 1:31 unexpected token in pragma diagnostic | W 2:31 unexpected token in pragma diagnostic | W 4:1 unexpected token in pragma diagnostic"),
    ]
    for (c in cases) {
        var pp <- started([("main.c", c._0)])
        pp.print_view = true
        t |> equal(stream(pp), c._1, c._0)
        var inscope packs <- [for (p in pp.packs); "{p.line}:{p.col}@{p.emitted} {p.action} {p.value} -> {p.current}{p.unprinted ? " unprinted" : ""}"]
        var inscope pragmas <- [for (p in pp.pragmas); "{p.line}:{p.col}@{p.emitted} {p.text}{p.unprinted ? " unprinted" : ""}"]
        t |> equal("{join(packs, " | ")} || {join(pragmas, " | ")}", c._2, c._0)
        t |> equal(diagnostics(pp), c._3, c._0)
    }
}

[test(description = "a system header switch placed before one already made on a later line - a _Pragma a call's expansion places at its name, after a line marker inside the call's arguments - replaces the later one, so the header is a system one from the _Pragma's line on and its warnings are hidden as clang hides them (clang 22 -E: probe fixup_b/B17)")]
def test_system_switch_before_a_later_one(t : T?) {
    let files <- [("h.h", "#define M(x) _Pragma(\"GCC system_header\") x\nM(\n# 20 \"h.h\" 3\n1)\n#define X 1\n#define X 2\n")]
    t |> equal(expanded("#include \"h.h\"\nint main;\n", files).diags, "")
}

[test(description = "a place measured past a token's first byte or past a line's last token counts a line splice inside the token as clang does: an escape's byte, a #line name's bad byte, an exponent, a line's end after a spliced token (clang 22 -E and -fsyntax-only: probes fixup_b/D1)")]
def test_places_across_splices(t : T?) {
    let cases <- [
        ("#pragma pack(push, ab\\\ncd\n", "W 2:3 missing ')' after '#pragma pack' - ignoring"),
        ("#define F(x\\\ny\nF\n", "E 2:2 expected comma in macro parameter list"),
        ("#if 'a\\\\\nq' \n#endif\n", "W 1:7 unknown escape sequence '\\q' | W 1:5 multi-character character constant"),
        ("#if '\\\\\n400'\n#endif\n", "E 1:6 octal escape sequence out of range"),
        ("#line 5 \"a\\\n\xff\"\nx\n", "W 2:1 illegal character encoding in string literal"),
        ("#embed <ab\\\ncd\n", "W 1:2 #embed is a C23 extension | E 2:3 expected '>'"),
        ("#if 1 +\\\n\n#endif\n", "E 1:8 expected value in expression"),
        ("#if 0x1\\\np\n#endif\n", "E 2:1 exponent has no digits"),
    ]
    for (c in cases) {
        t |> equal(expanded(c._0).diags, c._1)
    }
}

[test(description = "a _Pragma(\"pack(push, ...)\") still open at the end of the translation unit is clang's compile warning at the operator, or at the use of the macro whose body holds it, the innermost first (clang 22 -fsyntax-only: probe fixup_c/i2/u6.c)")]
def test_pragma_operator_pack_unterminated(t : T?) {
    let what = "unterminated '#pragma pack (push, ...)' at end of file"
    let r = expanded("_Pragma(\"pack(push, 2)\")\n#define M _Pragma(\"pack(push, 4)\")\nM\n")
    t |> equal(r.diags, "W 3:1 {what} | W 1:1 {what}")
}

[test(description = "a _Pragma(\"clang diagnostic ...\") or GCC diagnostic one checks its operands as the #pragma line does, its warning at the operator, or at the use of the macro whose body holds it; the other operands of the line are not macro-expanded (clang 22: probe fixup_c/i1 d2.c)")]
def test_pragma_operator_diagnostic(t : T?) {
    let r = expanded("#define P push\n#define S \"-Wbogus\"\n#define IG ignored\n#pragma clang diagnostic P\n#pragma clang diagnostic ignored S\n#pragma clang diagnostic IG \"-Wbogus5\"\n#pragma GCC diagnostic foo\n#pragma GCC diagnostic ignored \"-Wbogus6\"\n#pragma GCC diagnostic push\n#pragma GCC diagnostic pop\n#pragma GCC diagnostic pop\n#pragma GCC diagnostic\n_Pragma(\"clang diagnostic ignored \\\"-Wbogus7\\\"\")\n#define M _Pragma(\"GCC diagnostic bar\")\nM\n#pragma clang diagnostic ignored \"-W\" \"bogus8\"\n#pragma clang diagnostic ignored u8\"-Wbogus9\"\n#pragma clang diagnostic warning \"-Wno-format\"\n#pragma clang diagnostic ignored \"-Wbogus10\\n\"\n#pragma clang diagnostic ignored \"-Wformat\n")
    t |> equal(r.diags, "W 4:27 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | E 5:34 expected string literal in pragma diagnostic | W 6:29 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 7:27 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 8:32 unknown warning group '-Wbogus6', ignored | W 11:27 pragma diagnostic pop could not pop, no matching push | W 12:23 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 13:1 unknown warning group '-Wbogus7', ignored | W 15:1 pragma diagnostic expected 'error', 'warning', 'ignored', 'fatal', 'push', or 'pop' | W 16:34 unknown warning group '-Wbogus8', ignored | E 17:34 expected string literal in pragma diagnostic | W 18:34 unknown warning group '-Wno-format', ignored | W 19:34 unknown warning group '-Wbogus10\n', ignored | E 20:34 expected string literal in pragma diagnostic")
}

[test(description = "#pragma STDC checks its operands as clang's compile does, each its warning and none of -E: an unknown name or none (case matters); a switch (FP_CONTRACT, FENV_ACCESS, CX_LIMITED_RANGE) without ON, OFF or DEFAULT, unexpanded, or with a token after it; FENV_ROUND's mode, macro-expanded, not a name or not a mode, a token after it, and every mode read unsupported at the line's end; a _Pragma's at the operator (clang 22 -fsyntax-only: probes fixup_c/i4 st.c, fr.c; st.c's parser error after its line 5 is clang's parser's)")]
def test_pragma_stdc_operands(t : T?) {
    t |> equal(stdc_rows("#define ON_ ON\n#pragma STDC FOO bar\n#pragma STDC FP_CONTRACT junk\n#pragma STDC FP_CONTRACT\n#pragma STDC FP_CONTRACT ON x\n#pragma STDC FP_CONTRACT ON_\n#pragma STDC FP_CONTRACT 1\n#pragma STDC FENV_ACCESS OFF\n#pragma STDC FENV_ACCESS DEFAULT y\n#pragma STDC CX_LIMITED_RANGE DEFAULT\n#pragma STDC FENV_ROUND FE_UPWARD\n#pragma STDC FENV_ROUND FE_BOGUS\n#pragma STDC FENV_ROUND\n#pragma STDC FENV_ROUND FE_DYNAMIC z\n#pragma STDC\n#pragma STDC 1\n_Pragma(\"STDC FP_CONTRACT junk\")\n#pragma STDC fp_contract ON\n#pragma STDC FENV_ACCESS ON\n"), "W 2:14 unknown pragma in STDC namespace | W 3:26 expected 'ON' or 'OFF' or 'DEFAULT' in pragma | W 4:25 expected 'ON' or 'OFF' or 'DEFAULT' in pragma | W 5:29 expected end of directive in pragma | W 6:26 expected 'ON' or 'OFF' or 'DEFAULT' in pragma | W 7:26 expected 'ON' or 'OFF' or 'DEFAULT' in pragma | W 9:34 expected end of directive in pragma | W 11:34 pragma STDC FENV_ROUND is not supported | W 12:25 invalid or unsupported rounding mode in '#pragma STDC FENV_ROUND' - ignored | W 13:24 expected identifier in '#pragma FENV_ROUND' - ignored | W 14:36 extra tokens at end of '#pragma STDC FENV_ROUND' - ignored | W 15:13 unknown pragma in STDC namespace | W 16:14 unknown pragma in STDC namespace | W 17:1 expected 'ON' or 'OFF' or 'DEFAULT' in pragma | W 18:14 unknown pragma in STDC namespace")
    t |> equal(stdc_rows("#define M FE_UPWARD\n#define E\n#pragma STDC FENV_ROUND M\n#pragma STDC FENV_ROUND FE_DYNAMIC E\n#pragma STDC FENV_ROUND FE_TOWARDZERO\n#pragma STDC FENV_ROUND FE_TONEAREST\n#pragma STDC FENV_ROUND FE_DOWNWARD\n#pragma STDC FENV_ROUND FE_TONEARESTFROMZERO\n#pragma STDC FENV_ROUND FE_DYNAMIC\n#pragma STDC FENV_ROUND 1\n#pragma STDC FP_CONTRACT ON E\n#pragma STDC CX_LIMITED_RANGE OFF\n#pragma STDC FENV_ACCESS on\n"), "W 3:26 pragma STDC FENV_ROUND is not supported | W 4:37 pragma STDC FENV_ROUND is not supported | W 5:38 pragma STDC FENV_ROUND is not supported | W 6:37 pragma STDC FENV_ROUND is not supported | W 7:36 pragma STDC FENV_ROUND is not supported | W 8:45 pragma STDC FENV_ROUND is not supported | W 9:35 pragma STDC FENV_ROUND is not supported | W 10:25 expected identifier in '#pragma FENV_ROUND' - ignored | W 11:29 expected end of directive in pragma | W 13:26 expected 'ON' or 'OFF' or 'DEFAULT' in pragma")
    t |> equal(stdc_rows("#include \"ss.h\"\n", [("ss.h", "#pragma clang system_header\n#pragma STDC FOO\n#pragma STDC FP_CONTRACT junk\n")]), "")
}

// the diagnostics of `main.c` holding `text`, `<compile>` marking any that is not clang's compile's
def private stdc_rows(text : string; files : array<tuple<string; string>> = array<tuple<string; string>>()) : string {
    var inscope all <- [("main.c", text)]
    all |> push_from(files)
    var pp <- started(all)
    stream(pp)
    let parts <- [for (d in pp.diags); "{d.compile ? "W" : "<not compile>"} {d.line}:{d.col} {d.what}"]
    return join(parts, " | ")
}

[test(description = "a #pragma STDC FENV_ROUND whose mode a macro spells keeps its ledger entry as written, the mode read expanded (clang 22 -fsyntax-only: probe fixup_c/i4 fr.c)")]
def test_pragma_stdc_ledger_unexpanded(t : T?) {
    var pp <- started([("main.c", "#define M FE_UPWARD\n#pragma STDC FENV_ROUND M\n")])
    stream(pp)
    t |> equal(join([for (p in pp.pragmas); p.text], " | "), "STDC FENV_ROUND M")
    t |> equal(diagnostics(pp), "W 2:26 pragma STDC FENV_ROUND is not supported")
}

[test(description = "__FLT_EVAL_METHOD__ is clang's builtin: defined, 0 on the targets the reader takes; after a well-formed `#pragma clang fp eval_method` clang's Sema acted on, its expansion in the pragma's scope - a block up to the token after its `}`, the rest of the file from file scope, float_control pops aside, a #if too - is clang's compile error at it, while -E, which acts on no pragma, prints 0 (clang 22.1.8 -E and -fsyntax-only: probes fp1/e22.c, e23.c, e49.c, e65.c, e82.c)")]
def test_flt_eval_method(t : T?) {
    t |> equal(expanded("int x = __FLT_EVAL_METHOD__;\n#ifdef __FLT_EVAL_METHOD__\nint y;\n#endif\n#if __FLT_EVAL_METHOD__ == 0\nint z;\n#endif\n").out, "int x = 0 ; | int y ; | int z ;")
    // clang refuses each: the error at the use
    t |> equal(expanded("int f(void) \{\n    int x;\n    \{\n#pragma clang fp eval_method(double)\n    \} __FLT_EVAL_METHOD__;\n    x = 0;\n    return x;\n\}\n").diags, "E 5:7 '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'")
    t |> equal(expanded("#pragma float_control(push)\n#pragma clang fp eval_method(double)\n#pragma float_control(pop)\nint main(void) \{ return __FLT_EVAL_METHOD__; \}\n").diags, "E 4:25 '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'")
    t |> equal(expanded("#pragma clang fp eval_method(double)\n#if __FLT_EVAL_METHOD__\nint x;\n#endif\n").diags, "E 2:5 '__FLT_EVAL_METHOD__' cannot be expanded inside a scope containing '#pragma clang fp eval_method'")
    t |> equal(expanded("int f(void) \{\n    \{\n#pragma clang fp eval_method(double)\n    \}\n    return __FLT_EVAL_METHOD__;\n\}\nint main(void) \{ return f(); \}\n").diags, "")
    var pp <- started([("main.c", "int f(void) \{\n#pragma clang fp eval_method(double)\n    return __FLT_EVAL_METHOD__;\n\}\n")])
    pp.print_view = true
    t |> equal(stream(pp), "int f ( void ) \{ | return 0 ; | \}")
    t |> equal(diagnostics(pp), "")
}
