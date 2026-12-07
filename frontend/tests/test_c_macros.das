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

[test(description = "the expansion's outermost object-like macro names each part of it whose enclosing expression starts and ends outside it, as Dumper A names the items of a list it writes")]
def test_object_names_of_parts(t : T?) {
    t |> equal(marks_of("#define LIST 1, 2\nint g(int a, int b);\nint f(void) \{ return g(LIST); \}"), "1 =LIST | 2 =LIST")
}

[test(description = "a function-like call an outermost object-like macro's expansion writes is not marked, as Dumper A marks none below an outermost object-like call: the object-like name stays on the node")]
def test_function_call_in_object_body(t : T?) {
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\n#define NINE SQ(3)\nint f(void) \{ return NINE; \}"), "binmul =NINE")
    t |> equal(marks_of("#define ZERO() 0\n#define AFTER_ZERO (ZERO() + 5)\nint f(void) \{ return AFTER_ZERO; \}"), "binadd =AFTER_ZERO")
}

[test(description = "a node is a copy of an argument only when it spans the whole argument, as Dumper A marks a copy spelled from the argument's first token to its last: a statement argument's expression without its `;` is none")]
def test_copy_spans_argument(t : T?) {
    t |> equal(marks_of("#define TRY(c, a) if (c) \{ a \}\nvoid g(int);\nvoid f(int c) \{ TRY(c, g(c);) \}"),
               "if TRY(c|g(c);)#0 | c @0.0 | T TRY(c,a) main.c:1 [1,1] #define TRY(c, a) if (c) \{ a \}")
}

[test(description = "a static's initializer item written folded keeps the folded node's marks on its literal, as Dumper A marks the node it folds")]
def test_folded_node_keeps_marks(t : T?) {
    t |> equal(marks_of("#define L ((1 - 1) << 40)\nstatic int v = L;"), "0 =L")
    t |> equal(marks_of("#define SH(x) ((x) << 40)\nstatic int v = SH(0);"), "0 SH(0)#0 | T SH(x) main.c:1 [1] #define SH(x) ((x) << 40)")
}

[test(description = "a call written in a body is marked only when the call whose body wrote it is, and a call written in the arguments only when the outermost call is, as Dumper A reaches a nested call from its encloser's node")]
def test_nested_needs_encloser(t : T?) {
    let defs = "#define ADD1(x) ((x) + 1)\n#define S3(x) ADD1(x) + ADD1(0)\n#define S4(x) (ADD1(x) + ADD1(0))\n"
    t |> equal(marks_of(defs + "int f(int i) \{ return S3(i) * 3; \}"), "")
    t |> equal(marks_of(defs + "int g(int i) \{ return S4(i) * 3; \}"),
               "binadd S4(i)#0 | binadd ADD1(x)#1 | i @0.0 @1.0 | binadd ADD1(0)#2 | 0 @2.0 | T S4(x) main.c:3 [1] #define S4(x) (ADD1(x) + ADD1(0)) | T ADD1(x) main.c:1 [1] #define ADD1(x) ((x) + 1)")
    t |> equal(marks_of("#define TW(op) \{ x = (op); \} \{ x = (op); \}\n#define Q(e) ((e) + 1)\nint x;\nvoid h(void) \{ TW(Q(2)) \}"), "")
}

[test(description = "a nested call none of whose used arguments has both ends spelled takes no mark, as Dumper A tells no candidate of it apart: an argument that calls a parameter (`ADD1(f(x))`); one whose ends are spelled keeps its marks (`ADD1((f)(x))`)")]
def test_called_parameter(t : T?) {
    let defs = "#define ADD1(x) ((x) + 1)\nint g(int);\n#define APPLY3(f, x) (ADD1(f(x)) + ADD1(f(0)))\n#define APP(f, x) ADD1((f)(x))\n"
    t |> equal(marks_of(defs + "int h(int i) \{ return APPLY3(g, i); \}"),
               "binadd APPLY3(g|i)#0 | i @0.1 | g @0.0 | g @0.0 | T APPLY3(f,x) main.c:3 [-1,-1] #define APPLY3(f, x) (ADD1(f(x)) + ADD1(f(0)))")
    t |> equal(marks_of(defs + "int h(int i) \{ return APP(g, i); \}"),
               "binadd APP(g|i)#0 ADD1((f)(x))#1 | call @1.0 | i @0.1 | g @0.0 | T APP(f,x) main.c:4 [1,1] #define APP(f, x) ADD1((f)(x)) | T ADD1(x) main.c:1 [1] #define ADD1(x) ((x) + 1)")
    // a parameter alone is followed into the enclosing call's argument
    t |> equal(marks_of(defs + "#define W3(a) ADD1(a)\nint h(int i) \{ return W3(g(i)); \}"), "binadd W3(g(i))#0 ADD1(a)#1 | call @0.0 @1.0 | T W3(a) main.c:5 [1] #define W3(a) ADD1(a) | T ADD1(x) main.c:1 [1] #define ADD1(x) ((x) + 1)")
    // an argument that ends with the `)` of a parameter called
    t |> equal(marks_of(defs + "#define W2(f, a) ADD1(1 + f(a))\nint h(int i) \{ return W2(g, i); \}"), "binadd W2(g|i)#0 | i @0.1 | g @0.0 | T W2(f,a) main.c:5 [-1,-1] #define W2(f, a) ADD1(1 + f(a))")
    // an argument that starts with a call of a macro defined outside the program, in a body and in the source
    let lib <- [("lib/l.h", "#define LC(c) c\n")]
    t |> equal(marks_of("#include <l.h>\n" + defs + "#define W(a) ADD1(LC(a))\nint h(int i) \{ return W(i); \}", lib), "binadd W(i)#0 | i @0.0 | T W(a) main.c:6 [-1] #define W(a) ADD1(LC(a))")
    t |> equal(marks_of("#include <l.h>\n" + defs + "#define OUT(e) (e)\nint h(void) \{ return OUT(ADD1(LC(2))); \}", lib), "binadd OUT(ADD1(LC(2)))#0 @0.0 | T OUT(e) main.c:6 [1] #define OUT(e) (e)")
    // an argument in the source that ends with the `)` of such a call, or starts with its name: no copy
    t |> equal(marks_of("#include <l.h>\n" + defs + "#define W(a) ADD1(a)\nint h(void) \{ return W(1 + LC(3)) + W(LC(3) + 1); \}", lib),
               "binadd W(1 + LC(3))#0 | binadd W(LC(3) + 1)#1 | T W(a) main.c:6 [1] #define W(a) ADD1(a)")
}

[test(description = "a call whose body starts with a parameter called takes no mark, nor does the call its argument names, as Dumper A finds no spelling of the body's first token; a body that starts with `(` keeps its marks")]
def test_body_starts_with_called_parameter(t : T?) {
    let defs = "#define SQ(x) ((x) * (x))\n#define CALL(f, x) f(x)\n#define CALLP(f, x) (f(x))\nint g(int);\n"
    t |> equal(marks_of(defs + "int h(void) \{ return CALL(g, 2) + CALL(SQ, 3); \}"), "")
    t |> equal(marks_of(defs + "int h(void) \{ return CALLP(g, 2); \}"), "call CALLP(g|2)#0 | 2 @0.1 | g @0.0 | T CALLP(f,x) main.c:3 [-1,-1] #define CALLP(f, x) (f(x))")
}

[test(description = "a call takes no node when a number of its expansion is written in a type - a type name, a `typeof`, an array's size - where clang writes no literal node, as Dumper A finds each number of the expansion under the node; a call whose leaves are not known - a body calling a parameter, a macro defined outside the program - is exempt")]
def test_number_in_type(t : T?) {
    t |> equal(marks_of("#define SZ(e) ((int) sizeof(typeof(e)[2]))\nint arr[3];\nint f(void) \{ return SZ(arr[0]); \}"), "")
    t |> equal(marks_of("#define S(T) \{ typedef T U; x = x * 10 + (long) sizeof(typeof((U) -1)); \}\nlong x;\nvoid f(void) \{ S(short) \}"), "")
    t |> equal(marks_of("#define AL(e) ((e) + (int) _Alignof(char[4]))\nint f(int i) \{ return AL(i); \}"), "")
    t |> equal(marks_of("#define CL(e) ((e) + ((int[2]) \{ 7, 8 \})[1])\nint f(int i) \{ return CL(i); \}"), "")
    t |> equal(marks_of("#define DA(e) \{ int v[2]; v[0] = (e); x = v[0]; \}\nint x;\nvoid f(int i) \{ DA(i) \}"), "")
    // the call nested in a call that takes no node takes none either
    t |> equal(marks_of("#define SQ(x) ((x) * (x))\n#define NS(e) (SQ(e) + (int) sizeof(int[2]))\nint f(int i) \{ return NS(i); \}"), "")
    t |> equal(marks_of("#define SN(e) ((int) sizeof(e) + 2)\nint arr[3];\nint f(void) \{ return SN(arr); \}"), "binadd SN(arr)#0 | T SN(e) main.c:1 [1] #define SN(e) ((int) sizeof(e) + 2)")
    t |> equal(marks_of("#define P(x) __builtin_constant_p(x)\nstatic int v = P(3) << 4;"), "1 P(3)#0 | T P(x) main.c:1 [1] #define P(x) __builtin_constant_p(x)")
    t |> equal(marks_of("#define AP(f, e) (f(e) + (int) sizeof(int[2]))\nint g(int);\nint h(void) \{ return AP(g, 1); \}"), "binadd AP(g|1)#0 | 1 @0.1 | g @0.0 | T AP(f,e) main.c:1 [-1,-1] #define AP(f, e) (f(e) + (int) sizeof(int[2]))")
    t |> equal(marks_of("#include <l.h>\n#define SL(e) (LC(e) + (int) sizeof(int[2]))\nint h(int i) \{ return SL(i); \}", [("lib/l.h", "#define LC(c) c\n")]), "binadd SL(i)#0 | i @0.0 | T SL(e) main.c:2 [-1] #define SL(e) (LC(e) + (int) sizeof(int[2]))")
}

[test(description = "a call whose argument is one object-like expansion its body expands again takes no mark, as Dumper A counts the body's node of that macro a copy of the argument; an argument the body does not name again keeps its marks")]
def test_object_argument_expanded_again(t : T?) {
    // the improvement of both dumpers is queue row 177
    let defs = "#define K 5\n#define ADDK(x) ((x) + K)\n#define KADD(x) (K + (x))\n#define ADD1(x) ((x) + 1)\n"
    t |> equal(marks_of(defs + "int f(void) \{ return ADDK(K) + KADD(K); \}"), "5 =K | 5 =K | 5 =K | 5 =K")
    // the macro expanded again in another argument's copy: that copy is a node of its own
    t |> equal(marks_of(defs + "#define ID(x) (x)\n#define ADD(a, b) ((a) + (b))\nint f(void) \{ return ADD(K, ID(K)); \}"),
               "binadd ADD(K|ID(K))#0 | 5 =K @0.0 | 5 =K ID(K)#1 @1.0 @0.1 | T ADD(a,b) main.c:6 [1,1] #define ADD(a, b) ((a) + (b)) | T ID(x) main.c:5 [1] #define ID(x) (x)")
    t |> equal(marks_of(defs + "int f(void) \{ int y = K; return y + ADD1(K); \}"), "5 =K | binadd ADD1(K)#0 | 5 =K @0.0 | T ADD1(x) main.c:4 [1] #define ADD1(x) ((x) + 1)")
}

[test(description = "a call two of whose arguments are spelled from one place to one place takes no mark, nor do the calls in it, as Dumper A takes no site for it: both arguments calls of one macro, or one object-like name twice")]
def test_arguments_spelled_alike(t : T?) {
    let defs = "#define K 5\n#define ADD(a, b) ((a) + (b))\n"
    t |> equal(marks_of(defs + "int f(int i) \{ return ADD(ADD(i, 1), ADD(1, ADD(i, i))); \}"), "")
    t |> equal(marks_of(defs + "int f(void) \{ return ADD(K, K); \}"), "5 =K | 5 =K")
}

[test(description = "a call whose body names a macro the unit defines at more than one place takes no mark, as Dumper A reads a name in a body only when the unit has one `#define` of it; one defined once, or read twice at one place, keeps its marks")]
def test_body_names_redefined(t : T?) {
    t |> equal(marks_of("#define J 1\n#define F(x) ((x) + J)\nint a(void) \{ return F(10); \}\n#undef J\n#define J 2\n"), "1 =J")
    t |> equal(marks_of("#define J 1\n#define F(x) ((x) + J)\nint a(void) \{ return F(10); \}\n#undef J\n"), "binadd F(10)#0 | 10 @0.0 | 1 =J | T F(x) main.c:2 [1] #define F(x) ((x) + J)")
    // a header with no guard included twice: each `#define` in it is read twice at one place
    t |> equal(marks_of("#include \"q.h\"\n#include \"q.h\"\nint a(void) \{ return HM(3) + HK; \}\n", [("q.h", "#define HM(x) ((x) + HK)\n#define HK 7\n")]),
               "binadd HM(3)#0 | 3 @0.0 | 7 =HK | 7 =HK | T HM(x) ./q.h:1 [1] #define HM(x) ((x) + HK)")
}

[test(description = "a function-like call of a name the unit's end leaves undefined takes no mark, nor does the outermost call where one is written outside every body, as Dumper A finds no definition of it; a name defined again keeps its marks")]
def test_name_undefined_at_end(t : T?) {
    t |> equal(marks_of("#define F(x) ((x) + 1)\nint a(void) \{ return F(10); \}\n#undef F\n"), "")
    t |> equal(marks_of("#define F(x) ((x) + 1)\nint a(void) \{ return F(10); \}\n#undef F\n#define F(x) ((x) + 2)\n"), "binadd F(10)#0 | 10 @0.0 | T F(x) main.c:1 [1] #define F(x) ((x) + 1)")
    // the call is written in another call's argument: neither takes a mark; written in a body: the outer one keeps its marks
    t |> equal(marks_of("#define F(x) ((x) + 1)\n#define G(x) ((x) * 2)\nint a(void) \{ return G(F(1)); \}\n#undef F\n"), "")
    t |> equal(marks_of("#define F(x) ((x) + 1)\n#define G(x) (F(x) * 2)\nint a(void) \{ return G(1); \}\n#undef F\n"), "binmul G(1)#0 | 1 @0.0 | T G(x) main.c:2 [1] #define G(x) (F(x) * 2)")
}

[test(description = "a call whose body or argument starts or ends with a call of a macro whose `#define` Dumper A cannot read - variadic, or a body holding `#` or `##` - takes no mark, as Dumper A reads that name as a plain word no node is spelled at; or whose expansion holds a name or a literal `#` or `##` made, as no node holds the leaves Dumper A reads; a body that starts and ends with its own parentheses keeps its mark, but the argument no copy, where the call is written in its argument")]
def test_define_unread(t : T?) {
    let defs = "#define STR(x) #x\n#define XSTR(x) STR(x)\n#define CAT(a, b) a##b\n#define XCAT(a, b) CAT(a, b)\n#define ID(x) x\n#define P(x) (x)\nint foo3, ab;\n"
    t |> equal(marks_of(defs + "const char *s(void) \{ return XSTR(3); \}"), "")
    t |> equal(marks_of(defs + "int f(void) \{ return XCAT(foo, 3) + XCAT(foo, 3); \}"), "")
    t |> equal(marks_of(defs + "const char *s(void) \{ return ID(STR(abc)); \}"), "")
    t |> equal(marks_of(defs + "int f(void) \{ return ID(CAT(a, b)); \}"), "")
    t |> equal(marks_of(defs + "int f(void) \{ return ID(XCAT(foo, 3)); \}"), "")
    t |> equal(marks_of(defs + "const char *s(void) \{ return P(STR(abc)); \}"), "str_lit P(STR(abc))#0 | T P(x) main.c:6 [1] #define P(x) (x)")
    // a name or a literal `#` or `##` made inside the body: no node holds the leaves Dumper A reads
    t |> equal(marks_of(defs + "#define MID(a, b) (1 + CAT(a, b))\nint f(void) \{ return MID(a, b); \}"), "")
    t |> equal(marks_of(defs + "#define MS(x) (1 + sizeof(STR(x)))\nint f(void) \{ return MS(3); \}"), "")
}

[test(description = "a node takes one expansion of a macro, the outermost, and no copy of the calls of that macro inside it, as Dumper A offers a node it took for a macro to no other call of that macro; calls of two macros on one node keep their marks")]
def test_one_expansion_per_macro(t : T?) {
    let defs = "#define ID(x) x\n#define ID2(x) x\nint v;\n"
    t |> equal(marks_of(defs + "int f(void) \{ return ID(ID(v)); \}"), "v ID(ID(v))#0 @0.0 | T ID(x) main.c:1 [1] #define ID(x) x")
    t |> equal(marks_of(defs + "int f(void) \{ return ID(ID(ID(ID(7)))); \}"), "7 ID(ID(ID(ID(7))))#0 @0.0 | T ID(x) main.c:1 [1] #define ID(x) x")
    t |> equal(marks_of(defs + "int f(void) \{ return ID(ID2(v)); \}"), "v ID(ID2(v))#0 ID2(v)#1 @0.0 @1.0 | T ID(x) main.c:1 [1] #define ID(x) x | T ID2(x) main.c:2 [1] #define ID2(x) x")
}

[test(description = "a parameter whose count meets a call of a function-like macro defined outside the program's files is not counted, as Dumper A gives up there: in the body, or through a macro the body calls with it")]
def test_uses_meet_system_call(t : T?) {
    let lib = [("lib/l.h", "#define LMAX(a, b) ((a) > (b) ? (a) : (b))\n")]
    t |> equal(marks_of("#include <l.h>\n#define BIG(a, b) (LMAX(a, b) + 0)\n#define BIG2(a, b) (BIG(a, 1) + (b))\nint f(int i, int j) \{ return BIG2(i, j) + BIG(j, i); \}", lib), "binadd BIG2(i|j)#0 | binadd BIG(a|1)#1 | i @0.0 @1.0 | 1 @1.1 | i @0.0 @1.0 | 1 @1.1 | j @0.1 | binadd BIG(j|i)#2 | j @2.0 | i @2.1 | j @2.0 | i @2.1 | T BIG2(a,b) main.c:3 [-1,1] #define BIG2(a, b) (BIG(a, 1) + (b)) | T BIG(a,b) main.c:2 [-1,-1] #define BIG(a, b) (LMAX(a, b) + 0)")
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
