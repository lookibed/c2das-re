options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! The rest of Dumper A's subset in `frontend/` (`ARCHITECTURE_SUBSET.md`): the `__builtin_*`
//! functions with clang's prototypes, and every refusal with its place.

// a table entry as C spells it, short: a record its kind and name, a function `fn`
def private spelled(types : array<CirType>; t : int) : string {
    return "?" if (t < 0)
    assume ty = types[t]
    if (ty.k == "int" || ty.k == "float") {
        return ty.spell
    } elif (ty.k == "ptr") {
        return "{spelled(types, ty.to)}*"
    } elif (ty.k == "array") {
        return "{spelled(types, ty.elem)}[{ty.count}]"
    } elif (ty.k == "struct" || ty.k == "union") {
        return "{ty.k} {ty.name}"
    } elif (ty.k == "func") {
        let params = join([for (q in ty.params); spelled(types, q)], ",")
        return "fn({params}{ty.variadic ? ",..." : ""})"
    }
    return ty.k
}

// expression `x` as one line: each node its kind and type, a cast its kind
def private shown(types : array<CirType>; x : CirExpr?) : string {
    return "-" if (x == null)
    let t = spelled(types, x.t)
    if (x.e == "int_lit" || x.e == "float_lit") {
        return x.v
    } elif (x.e == "str_lit") {
        return "str<{t}>"
    } elif (x.e == "ref") {
        return x.name
    } elif (x.e == "cast") {
        return "{x.cast_kind}<{t}>({shown(types, x.a)})"
    } elif (x.e == "call") {
        return "call<{t}>({shown(types, x.fn)}; " + join([for (a in x.args); shown(types, a)], ", ") + ")"
    } elif (x.e == "sizeof_v") {
        return "sizeof<{t}>={int64(x.trait_v)}"
    } elif (x.e == "un") {
        return "{x.op}<{t}>({shown(types, x.a)})"
    }
    return "{x.e}{x.op}<{t}>({shown(types, x.a)}, {shown(types, x.b)})"
}

// the statements of `st` and under it as lines into `out`
def private statements(types : array<CirType>; st : CirStmt?; var out : array<string>) {
    return if (st == null)
    if (st.s == "decl") {
        out |> push("{st.name}:{spelled(types, st.t)}={shown(types, st.init)}")
    } elif (st.s == "expr" || st.s == "return") {
        out |> push("{st.s} {shown(types, st.e)}")
    } elif (st.s == "case") {
        out |> push("case {st.v}")
    } elif (st.s == "null" || st.s == "default") {
        out |> push(st.s)
    }
    for (kid in st.body) {
        statements(types, kid, out)
    }
    statements(types, st.body_s, out)
    statements(types, st.then_s, out)
}

// the C-IR of unit `text` (named `t.c`) joined by ` ; `: each global's `name:type`, each function's
// `name:type(params)` and statements; `error: ` and the builder's error
def private subset_of(text : string; msvc : bool = false) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", msvc)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, msvc ? target_llp64_msvc() : target_lp64_linux(), "")
    var out : array<string>
    if (c_ir_unit(*r, p, u)) {
        for (d in r.tu.decls) {
            if (d.k == "global") {
                out |> push("{d.name}:{spelled(r.tu.types, d.t)}" + (d.init != null ? "={shown(r.tu.types, d.init)}" : ""))
            } elif (d.k == "func") {
                let params = join([for (q in d.params); "{q.name}:{spelled(r.tu.types, q.t)}"], ",")
                out |> push("{d.name}:{spelled(r.tu.types, d.t)}({params})")
                statements(r.tu.types, d.body, out)
            } else {
                out |> push("{d.k} {d.name}")
            }
        }
    } else {
        out |> push("error: {r.err}")
    }
    let listed = join(out, " ; ")
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return listed
}

[test(description = "a __builtin_* call: the callee clang's <builtin fn type> decayed to its prototype, each argument converted to the pinned clang's parameter type, the dialect's size_t, a variadic one's extra arguments promoted")]
def test_builtins(t : T?) {
    t |> equal(subset_of("char b[4]; short s; void f(void) \{ __builtin_memcpy(b, b, s); __builtin_printf(\"%d\", s); \}"),
               "b:char[4] ; s:short ; f:fn()() ; expr call<void*>(FunctionToPointerDecay<fn(void*,void*,unsigned long)*>(__builtin_memcpy); BitCast<void*>(ArrayToPointerDecay<char*>(b)), BitCast<void*>(ArrayToPointerDecay<char*>(b)), IntegralCast<unsigned long>(LValueToRValue<short>(s))) ; expr call<int>(FunctionToPointerDecay<fn(char*,...)*>(__builtin_printf); NoOp<char*>(ArrayToPointerDecay<char*>(str<char[3]>)), IntegralCast<int>(LValueToRValue<short>(s)))")
    t |> equal(subset_of("long long v; unsigned long long f(void) \{ return __builtin_bswap64(v) + __builtin_strlen(\"a\"); \}", true),
               "v:long long ; f:fn()() ; return binadd<unsigned long long>(call<unsigned long long>(FunctionToPointerDecay<fn(unsigned long long)*>(__builtin_bswap64); IntegralCast<unsigned long long>(LValueToRValue<long long>(v))), call<unsigned long long>(FunctionToPointerDecay<fn(char*)*>(__builtin_strlen); NoOp<char*>(ArrayToPointerDecay<char*>(str<char[2]>))))")
}

[test(description = "the builtins clang checks itself (__builtin_signbit, the overflow builtins) take their arguments as values with no other conversion, a _Bool result among the integers as clang takes it; __builtin_choose_expr is the operand its folded condition chooses; a builtin the table lacks stays refused")]
def test_builtin_forms(t : T?) {
    t |> equal(subset_of("float x; unsigned char c; int f(void) \{ return __builtin_signbit(x) + __builtin_mul_overflow(c, 2, &c); \}"),
               "x:float ; c:unsigned char ; f:fn()() ; return binadd<int>(call<int>(FunctionToPointerDecay<fn()*>(__builtin_signbit); LValueToRValue<float>(x)), IntegralCast<int>(call<_Bool>(FunctionToPointerDecay<fn()*>(__builtin_mul_overflow); LValueToRValue<unsigned char>(c), 2, addr<unsigned char*>(c))))")
    t |> equal(subset_of("int f(int x) \{ _Bool r; return __builtin_add_overflow(x, x, &r); \}"),
               "f:fn(int)(x:int) ; r:_Bool=- ; return IntegralCast<int>(call<_Bool>(FunctionToPointerDecay<fn()*>(__builtin_add_overflow); LValueToRValue<int>(x), LValueToRValue<int>(x), addr<_Bool*>(r)))")
    t |> equal(subset_of("int f(void) \{ return __builtin_choose_expr(0, 1.0, 2); \}"), "f:fn()() ; return 2")
    t |> equal(subset_of("int f(void) \{ return __builtin_choose_expr(f(), 1, 2); \}"), "error: t.c:1:22: a `__builtin_choose_expr` whose condition the builder cannot fold is not typed yet")
    t |> equal(subset_of("int f(void) \{ return __builtin_ia32_pause(); \}"), "error: t.c:1:22: the identifier '__builtin_ia32_pause', which names no variable or function the builder knows, is not typed yet")
}

[test(description = "the operands clang checks of the builtins it checks itself: __builtin_signbit one floating value, the overflow builtins two integers and a pointer to a non-const integer")]
def test_builtin_operands(t : T?) {
    t |> equal(subset_of("int f(int x) \{ return __builtin_signbit(x); \}"), "error: t.c:1:23: a call of '__builtin_signbit' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(int x) \{ return __builtin_add_overflow(x, x); \}"), "error: t.c:1:23: a call of '__builtin_add_overflow' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(int x) \{ return __builtin_add_overflow(x, x, 3); \}"), "error: t.c:1:23: a call of '__builtin_add_overflow' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("const int c; int f(int x) \{ return __builtin_mul_overflow(x, x, &c); \}"), "error: t.c:1:36: a call of '__builtin_mul_overflow' with operands clang rejects is invalid C, which clang rejects")
}
