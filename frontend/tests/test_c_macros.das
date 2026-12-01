options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! `frontend/c_macros.das`: the C-IR's macro fields Dumper C writes from the expansion record - the
//! function-like expansions a node is whole, outermost first, the topmost copies of their arguments,
//! the object-like names Dumper A's rules give, the `macros` table with its uses, and what the
//! table leaves out.

// expression `x` as a short name: its kind and its operator, name or value
def private node_name(x : CirExpr const?) : string {
    if (x.e == "ref") {
        return x.name
    } elif (x.e == "int_lit") {
        return x.v
    } elif (x.e == "bin" || x.e == "un" || x.e == "assign") {
        return "{x.e}{x.op}"
    }
    return x.e
}

// marks `macro`, `fn_macro` and `macro_args` of a node as text, "" for none
def private marks_text(tu : CirTu; name : string; macro : string; uses : array<CirMacroUse>; args : array<CirMacroArg>) : string {
    return "" if (empty(macro) && empty(uses) && empty(args))
    var parts : array<string>
    parts |> reserve(3 + length(uses) + length(args))
    parts |> push(name)
    if (!empty(macro)) {
        parts |> push("={macro}")
    }
    for (u in uses) {
        parts |> push("{tu.macros[u.m].name}({join(u.args, "|")})#{u.site}")
    }
    for (a in args) {
        parts |> push("@{a.site}.{a.k}")
    }
    return join(parts, " ")
}

// every marked node of unit `tu` in the order of its text, then the `macros` table: `T name(params)
// line uses text`; `|`-joined
def private marks_of_tu(tu : CirTu) : string {
    var out : array<string>
    for (d in tu.decls) {
        each_subexpr(d.init) $(x) {
            let line = marks_text(tu, node_name(x), x.macro, x.fn_macro, x.macro_args)
            if (!empty(line)) {
                out |> push(line)
            }
        }
        each_stmt(d.body) $(st) {
            let line = marks_text(tu, st.s, "", st.fn_macro, array<CirMacroArg>())
            if (!empty(line)) {
                out |> push(line)
            }
            for (e in fixed_array<CirExpr const?>(st.init, st.e, st.cond, st.inc)) {
                each_subexpr(e) $(x) {
                    let shown = marks_text(tu, node_name(x), x.macro, x.fn_macro, x.macro_args)
                    if (!empty(shown)) {
                        out |> push(shown)
                    }
                }
            }
        }
    }
    out |> reserve(length(out) + length(tu.macros))
    for (m in tu.macros) {
        let params = join(m.params, ",")
        let uses = join([for (n in m.uses); string(n)], ",")
        out |> push("T {m.name}({params}) {m.file}:{m.line} [{uses}] {m.text}")
    }
    return join(out, " | ")
}

// the marks of C source `text` named `main.c` read with macro expansion beside `files`, the own
// headers' folder `lib/`; `error: ` and the failure
def private marks_of(text : string; files : array<tuple<string; string>> = array<tuple<string; string>>()) : string {
    var mem = new PpMemoryProvider()
    mem->add("main.c", text)
    for (f in files) {
        mem->add(f._0, f._1)
    }
    var p : CParser
    c_parser_open_source(p, mem, "main.c", array<string>(), ["lib"])
    let u = c_unit(p)
    return "error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, target_lp64_linux(), "lib/")
    let built = c_ir_unit(*r, p, u)
    let listed = built ? marks_of_tu(r.tu) : "error: {r.err}"
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return listed
}

[test(description = "a node a function-like expansion is whole carries it with the arguments' text, each topmost copy of an argument its parameter, and the table the macro with its text and uses")]
def test_whole_and_copies(t : T?) {
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\nint f(int a) \{ return SQ(a + 1); \}"),
               "binmul SQ(a + 1)#0 | binadd @0.0 | binadd @0.0 | T SQ(x) main.c:1 [2] #define SQ(x) ((x) * (x))")
    // the identity's node is its argument's copy too; the operands under that copy are none
    t |> equal(marks_of("#define ID(x) x\nint f(int a, int b) \{ return ID(a + b); \}"),
               "binadd ID(a + b)#0 @0.0 | T ID(x) main.c:1 [1] #define ID(x) x")
}

[test(description = "one node whole for several expansions lists them outermost first: a call the body writes before one an argument writes, a node's own before those of the node under its parentheses; one node is a copy of each argument it went through, the outer call's first")]
def test_order(t : T?) {
    t |> equal(marks_of("#define F(x) H(x)\n#define H(y) y\n#define G(z) z + 1\nint f(int b) \{ return F(G(b)); \}"),
               "binadd F(G(b))#0 H(x)#1 G(b)#2 @0.0 @1.0 | b @2.0 | T F(x) main.c:1 [1] #define F(x) H(x) | T H(y) main.c:2 [1] #define H(y) y | T G(z) main.c:3 [1] #define G(z) z + 1")
    t |> equal(marks_of("#define ADD1(x) ((x) + 1)\n#define OUTP(x) (ADD1(x))\nint f(int b) \{ return OUTP(b); \}"),
               "binadd OUTP(b)#0 ADD1(x)#1 | b @0.0 @1.0 | T OUTP(x) main.c:2 [1] #define OUTP(x) (ADD1(x)) | T ADD1(x) main.c:1 [1] #define ADD1(x) ((x) + 1)")
}

[test(description = "a call written once in an argument the body uses twice marks each node it expanded to as an expansion of its own, each with its own copies")]
def test_twice_expanded_argument(t : T?) {
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\nint f(int a) \{ return SQ(SQ(a)); \}"),
               "binmul SQ(SQ(a))#0 | binmul SQ(a)#1 @0.0 | a @1.0 | a @1.0 | binmul SQ(a)#2 @0.0 | a @2.0 | a @2.0 | T SQ(x) main.c:1 [2] #define SQ(x) ((x) * (x))")
}

[test(description = "a statement a function-like expansion is whole carries it; an expression statement's marks are its expression's")]
def test_statement_marks(t : T?) {
    t |> equal(marks_of("#define SET(p, v) do \{ *(p) = (v); \} while (0)\n#define INC(a) ++(a)\nvoid f(int *q, int n) \{ SET(q, 1); INC(n); \}"),
               "do SET(q|1)#0 | q @0.0 | 1 @0.1 | unpreinc INC(n)#1 | n @1.0 | T SET(p,v) main.c:1 [1,1] #define SET(p, v) do \{ *(p) = (v); \} while (0) | T INC(a) main.c:2 [1] #define INC(a) ++(a)")
}

[test(description = "an object-like macro names the node it expands to whole, its operand rather than a conversion; inside a named expansion a nested macro names the node its body is; no name where the expression around a part of the expansion starts or ends in it and the body is no single operand")]
def test_object_names(t : T?) {
    t |> equal(marks_of("#define N 5\n#define POS_A 3\n#define POS_B (POS_A + 1)\nlong f(void) \{ return N + POS_B; \}"),
               "5 =N | binadd =POS_B | 3 =POS_A")
    t |> equal(marks_of("#define SUM 1 + 2\nint f(void) \{ return SUM * 3; \}"), "")
    t |> equal(marks_of("#define SUM 1 + 2\nint f(void) \{ int x = SUM; return x; \}"), "binadd =SUM")
}

[test(description = "the expansion's outermost object-like macro names each part of it whose enclosing expression starts and ends outside it, as Dumper A names the items of a list it writes; none whose first token `##` made, the parts under it then named")]
def test_object_names_of_parts(t : T?) {
    t |> equal(marks_of("#define LIST 1, 2\nint g(int a, int b);\nint f(void) \{ return g(LIST); \}"), "1 =LIST | 2 =LIST")
    t |> equal(marks_of("#define CAT(a, b) a ## b\nint f1(int x);\n#define FN(c) CAT(f, c)(4) != 5\n#define R FN(1)\nint f(void) \{ return R; \}"),
               "4 =R | 5 =R")
}

[test(description = "a function-like call an object-like macro's expansion writes is not marked, as Dumper A marks none below an outermost object-like call: the object-like name stays on the node")]
def test_function_call_in_object_body(t : T?) {
    let sq = "#define SQ(x) ((x) * (x))\n"
    t |> equal(marks_of("{sq}#define NINE SQ(3)\nint f(void) \{ return NINE - 9; \}"), "binmul =NINE")
    t |> equal(marks_of("{sq}#define NINE (SQ(3))\nint f(void) \{ return NINE - 9; \}"), "binmul =NINE")
    t |> equal(marks_of("{sq}#define SIZE SQ(4)\nint f(void) \{ int s = 0; for (int i = 0; i < SIZE; i++) s += i; return s; \}"), "binmul =SIZE")
    t |> equal(marks_of("#define ADD(a, b) ((a) + (b))\n#define SEVEN ADD(3, 4)\nint f(void) \{ return SEVEN; \}"), "binadd =SEVEN")
    t |> equal(marks_of("{sq}int x;\n#define NINE SQ(3)\nint f(void) \{ return NINE - 9; \}"), "binmul =NINE")
    t |> equal(marks_of("#include \"h.h\"\nint f(void) \{ return CALLHK; \}", [("h.h", "#define HSQ(x) ((x) * (x))\n#define HK 5\n#define CALLHK HSQ(HK)\n")]),
               "binmul =CALLHK | 5 =HK | 5 =HK")
}

[test(description = "an object-like macro whose body names a function-like one, called with arguments written after it, names no node, and the call is not marked, as Dumper A names none and marks none")]
def test_alias_of_function_macro(t : T?) {
    t |> equal(marks_of("#define CLR(p) do \{ p = 0; \} while (0)\n#define ZERO CLR\nvoid f(void) \{ int c = 1; ZERO(c); \}"), "")
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\n#define FN SQ\nint f(void) \{ return FN(3); \}"), "")
    t |> equal(marks_of("#define SQV(...) ((__VA_ARGS__) * (__VA_ARGS__))\n#define FNV SQV\nint f(void) \{ return FNV(3); \}"), "")
    t |> equal(marks_of("#define SUBV(a, b) ((a) - (b))\n#define ALIAS SUBV\nint f(void) \{ return ALIAS(3, 1); \}"), "")
}

[test(description = "a function-like call whose expansion reads a builtin of the site (`__LINE__`, `__FILE__`, `__COUNTER__`) in its body, a call its body writes or its arguments as written outside a function-like call there is not marked, nor a call inside it, as Dumper A marks none")]
def test_site_builtins(t : T?) {
    let here = "#define HERE(x) ((x) + __LINE__)\n"
    t |> equal(marks_of("{here}int f(int a) \{ return HERE(a) + HERE(a); \}"), "")
    t |> equal(marks_of("#define C(x) ((x) + __COUNTER__)\n#define N(x) ((x) ? __FILE__ : \"\")\nint f(int a) \{ return C(a); \}\nconst char *g(int a) \{ return N(a); \}"), "")
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\nint f(void) \{ return SQ(__LINE__); \}"), "")
    t |> equal(marks_of("#define G(y) ((y) * 2)\n#define F(x) (G(x) + __LINE__)\nint f(int a) \{ return F(a); \}"), "")
    t |> equal(marks_of("{here}#define F(x) (HERE(x) + 1)\nint f(int a) \{ return F(a); \}"), "")
    t |> equal(marks_of("#define L __LINE__\n#define G(x) ((x) + L)\nint f(int a) \{ return G(a); \}"), "")
    t |> equal(marks_of("#define L __LINE__\n#define G(y) ((y) + 1)\nint f(void) \{ return G(L); \}"), "")
    // a function-like call an argument writes is its own expansion; a name in a string is no builtin
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\n#define G(y) ((y) + 1)\nint f(void) \{ return G(SQ(__LINE__)); \}"),
               "binadd G(SQ(__LINE__))#0 | binmul @0.0 | T G(y) main.c:2 [1] #define G(y) ((y) + 1)")
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\n{here}int f(int a) \{ return SQ(HERE(a)); \}"),
               "binmul SQ(HERE(a))#0 | binadd @0.0 | binadd @0.0 | T SQ(x) main.c:1 [2] #define SQ(x) ((x) * (x))")
    t |> equal(marks_of("#define S(x) ((x) ? \"__LINE__\" : \"\")\nconst char *f(int a) \{ return S(a); \}"),
               "cond S(a)#0 | a @0.0 | T S(x) main.c:1 [1] #define S(x) ((x) ? \"__LINE__\" : \"\")")
    t |> equal(marks_of("#define G(y) ((y) + 1)\nint f(void) \{ return G(*\"__LINE__\"); \}"),
               "binadd G(*\"__LINE__\")#0 | underef @0.0 | T G(y) main.c:1 [1] #define G(y) ((y) + 1)")
}

[test(description = "a callee's name, an initializer list and a character array's string take their marks as any expression")]
def test_leaf_nodes(t : T?) {
    t |> equal(marks_of("#define G f\nint f(int);\nint h(void) \{ return G(1); \}"), "f =G")
    t |> equal(marks_of("#define L \{1, 2\}\n#define S \"ab\"\nint a[2] = L;\nchar s[] = S;\nchar u[3] = (S);"),
               "init_list =L | str_lit =S | str_lit =S")
}

[test(description = "the own headers' macros and expansions written in them take no mark; a node the builder drops keeps none, so the table leaves its macro out and a copy of it is dropped; a unit read with no macro expansion has no marks")]
def test_left_out(t : T?) {
    t |> equal(marks_of("#include <l.h>\nint f(int a) \{ return LSQ(a) + LN; \}", [("lib/l.h", "#define LSQ(x) ((x) * (x))\n#define LN 7\n")]), "")
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\nunsigned long f(int a) \{ int v[SQ(2)]; return sizeof(SQ(a)) + sizeof(v); \}"), "")
    // a statement expression read for its effect is its block: the expansion has no node, its copy no site
    t |> equal(marks_of("#define M(x) (\{ g(x); \})\nvoid g(int);\nvoid f(int a) \{ M(a); \}"), "")
    var p : CParser
    c_parser_open_text(p, "int f(int a) \{ return a; \}", "t.c")
    let u = c_unit(p)
    var r = new CIr
    c_ir_open(*r, target_lp64_linux(), "")
    t |> success(c_ir_unit(*r, p, u))
    t |> success(!r.macro_marks.on && empty(r.tu.macros))
    delete_tu(r.tu)
    unsafe {
        delete r
    }
}
