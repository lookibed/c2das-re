options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! The rest of Dumper A's subset in `frontend/` (`ARCHITECTURE_SUBSET.md`): the `__builtin_*`
//! functions with clang's prototypes, `va_list` and `va_arg`, glibc's `jmp_buf`, and every refusal
//! with its place.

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
    } elif (x.e == "va_arg") {
        return "va_arg<{t}:{spelled(types, x.arg_t)}>({shown(types, x.list)})"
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
        let marker = st.is_char ? "c" : ""
        out |> push(st.is_range ? "case {st.v} ... {st.hi}{marker}" : "case {st.v}")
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

[test(description = "the builtins clang checks itself (__builtin_signbit, the overflow builtins) take their arguments as values with no other conversion, a quiet comparison's two the usual arithmetic conversions, a _Bool result among the integers as clang takes it; __builtin_choose_expr is the operand its folded condition chooses; a builtin the table lacks stays refused")]
def test_builtin_forms(t : T?) {
    t |> equal(subset_of("float x; unsigned char c; int f(void) \{ return __builtin_signbit(x) + __builtin_mul_overflow(c, 2, &c); \}"),
               "x:float ; c:unsigned char ; f:fn()() ; return binadd<int>(call<int>(FunctionToPointerDecay<fn()*>(__builtin_signbit); LValueToRValue<float>(x)), IntegralCast<int>(call<_Bool>(FunctionToPointerDecay<fn()*>(__builtin_mul_overflow); LValueToRValue<unsigned char>(c), 2, addr<unsigned char*>(c))))")
    t |> equal(subset_of("int f(int x) \{ _Bool r; return __builtin_add_overflow(x, x, &r); \}"),
               "f:fn(int)(x:int) ; r:_Bool=- ; return IntegralCast<int>(call<_Bool>(FunctionToPointerDecay<fn()*>(__builtin_add_overflow); LValueToRValue<int>(x), LValueToRValue<int>(x), addr<_Bool*>(r)))")
    t |> equal(subset_of("float x; int f(int i) \{ return __builtin_isless(x, i); \}"),
               "x:float ; f:fn(int)(i:int) ; return call<int>(FunctionToPointerDecay<fn()*>(__builtin_isless); LValueToRValue<float>(x), IntegralToFloating<float>(LValueToRValue<int>(i)))")
    t |> equal(subset_of("int f(void) \{ return __builtin_choose_expr(0, 1.0, 2); \}"), "f:fn()() ; return 2")
    t |> equal(subset_of("int f(void) \{ return __builtin_choose_expr(f(), 1, 2); \}"), "error: t.c:1:22: a `__builtin_choose_expr` whose condition the builder cannot fold is not typed yet")
    t |> equal(subset_of("int f(void) \{ return __builtin_ia32_pause(); \}"), "error: t.c:1:22: the identifier '__builtin_ia32_pause', which names no variable or function the builder knows, is not typed yet")
}

[test(description = "the operands clang checks of the builtins it checks itself: __builtin_signbit one floating value, a quiet comparison two whose common type is floating, the overflow builtins two integers and a pointer to a non-const integer")]
def test_builtin_operands(t : T?) {
    t |> equal(subset_of("int f(int x) \{ return __builtin_signbit(x); \}"), "error: t.c:1:23: a call of '__builtin_signbit' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(int x) \{ return __builtin_isless(x, x); \}"), "error: t.c:1:23: a call of '__builtin_isless' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(double *p) \{ return __builtin_isunordered(p, 1.0); \}"), "error: t.c:1:27: a call of '__builtin_isunordered' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(double x) \{ return __builtin_isgreater(x); \}"), "error: t.c:1:26: a call of '__builtin_isgreater' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(int x) \{ return __builtin_add_overflow(x, x); \}"), "error: t.c:1:23: a call of '__builtin_add_overflow' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(int x) \{ return __builtin_add_overflow(x, x, 3); \}"), "error: t.c:1:23: a call of '__builtin_add_overflow' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("const int c; int f(int x) \{ return __builtin_mul_overflow(x, x, &c); \}"), "error: t.c:1:36: a call of '__builtin_mul_overflow' with operands clang rejects is invalid C, which clang rejects")
}

let VA = "typedef __builtin_va_list va_list; "

// every entry of kind `kind` (a record or a typedef) of the table of unit `text` in table order: a
// record its index, name, size and fields, a typedef its name and the type it names
def private entries_of(text, kind : string; msvc : bool) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", msvc)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, msvc ? target_llp64_msvc() : target_lp64_linux(), "")
    var out : array<string>
    if (c_ir_unit(*r, p, u)) {
        for (ty, idx in r.tu.types, count()) {
            if (ty.k == kind && kind == "typedef") {
                out |> push("{ty.name}={spelled(r.tu.types, ty.to)}")
            } elif (ty.k == kind) {
                let fields = join([for (fl in ty.fields); "{fl.name}:{fl.t}:{spelled(r.tu.types, fl.t)}"], ",")
                out |> push("{idx} {ty.name} {ty.size}/{ty.align} \{{fields}\}")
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

// every record of the table of unit `text` in table order: its index, name, size and fields
def private records_of(text : string; msvc : bool = false) : string => entries_of(text, "struct", msvc)

// every typedef of the table of unit `text` in table order: its name and the type it names
def private typedefs_of(text : string; msvc : bool = false) : string => entries_of(text, "typedef", msvc)

[test(description = "the opaque records enter the table after their field's type, as Dumper A builds them: va_list's unsigned long long[3] under linux and [1] under msvc, jmp_buf's int")]
def test_opaque_records(t : T?) {
    t |> equal(records_of(VA + "va_list a;"), "2 va_list 24/8 \{words:1:unsigned long long[3]\}")
    t |> equal(records_of(VA + "va_list a;", true), "2 va_list 8/8 \{words:1:unsigned long long[1]\}")
    t |> equal(records_of("struct __jmp_buf_tag \{ long a; \}; typedef struct __jmp_buf_tag jmp_buf[1]; jmp_buf e;"), "1 jmp_buf 4/4 \{val:0:int\}")
}

[test(description = "va_list under linux: the opaque record of words[3], a variable of it decayed where it is used, a parameter a pointer to it, va_arg the spec's node, the va builtins taking the decayed list and va_start's parameter as written")]
def test_va_list_linux(t : T?) {
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; __builtin_va_start(ap, n); int x = __builtin_va_arg(ap, int); __builtin_va_end(ap); return x; \} int g(va_list q) \{ return __builtin_va_arg(q, int); \}"),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; expr call<void>(FunctionToPointerDecay<fn(struct va_list*,...)*>(__builtin_va_start); ArrayToPointerDecay<struct va_list*>(ap), n) ; x:int=va_arg<int:int>(ArrayToPointerDecay<struct va_list*>(ap)) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list*)*>(__builtin_va_end); ArrayToPointerDecay<struct va_list*>(ap)) ; return LValueToRValue<int>(x) ; g:fn(struct va_list*)(q:struct va_list*) ; return va_arg<int:int>(LValueToRValue<struct va_list*>(q))")
}

[test(description = "va_list under msvc: the opaque record of words[1], held whole: the va builtins and va_arg take the list as written, a call reads it")]
def test_va_list_msvc(t : T?) {
    t |> equal(subset_of(VA + "int g(va_list q); int f(int n, ...) \{ va_list ap; __builtin_va_start(ap, n); __builtin_va_copy(ap, ap); return g(ap) + __builtin_va_arg(ap, int); \}", true),
               "typedefdecl va_list ; g:fn(struct va_list)(q:struct va_list) ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,...)*>(__builtin_va_start); ap, n) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,struct va_list)*>(__builtin_va_copy); ap, ap) ; return binadd<int>(call<int>(FunctionToPointerDecay<fn(struct va_list)*>(g); LValueToRValue<struct va_list>(ap)), va_arg<int:int>(ap))")
    t |> equal(subset_of(VA + "int f(int n) \{ return __builtin_va_arg(n, int); \}"), "error: t.c:1:58: a `va_arg` of other than a `va_list` is not typed yet")
    // clang refuses it: "non-const lvalue reference to type '__builtin_va_list' cannot bind to a temporary"
    t |> equal(subset_of(VA + "va_list b(void); void f(void) \{ __builtin_va_end(b()); \}", true),
               "error: t.c:1:85: a `va_list` builtin's argument of other than a `va_list` object is invalid C, which clang rejects")
}

// probes v01-v10 of the msvc va_list record: Dumper A's C-IR of each, byte for byte (compare/types)
[test(description = "va_list under msvc is clang's char *: deref, arithmetic, subscript, sizeof, assignment both ways, comparison, typeof of an element and of the list; a node typed va_list is the record in the table, one typed char * or by typeof its canonical type; a subscript's base is the operand the table holds a pointer for")]
def test_va_list_msvc_char_ptr(t : T?) {
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; typeof(ap[0]) x[2]; x[0] = 1; return x[0]; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; x:char[2]=- ; expr assign<char>(index<char>(-, -), IntegralCast<char>(1)) ; return IntegralCast<int>(LValueToRValue<char>(index<char>(-, -)))")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; __builtin_va_start(ap, n); char c = *ap; __builtin_va_end(ap); return c; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,...)*>(__builtin_va_start); ap, n) ; c:char=LValueToRValue<char>(deref<char>(LValueToRValue<struct va_list>(ap))) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list)*>(__builtin_va_end); ap) ; return IntegralCast<int>(LValueToRValue<char>(c))")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; __builtin_va_start(ap, n); char *q = ap + 1; __builtin_va_end(ap); return q != 0; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,...)*>(__builtin_va_start); ap, n) ; q:char*=binadd<struct va_list>(LValueToRValue<struct va_list>(ap), 1) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list)*>(__builtin_va_end); ap) ; return binne<int>(LValueToRValue<char*>(q), NullToPointer<char*>(0))")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; __builtin_va_start(ap, n); char c = ap[0]; __builtin_va_end(ap); return c; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,...)*>(__builtin_va_start); ap, n) ; c:char=LValueToRValue<char>(index<char>(-, -)) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list)*>(__builtin_va_end); ap) ; return IntegralCast<int>(LValueToRValue<char>(c))")
    t |> equal(subset_of(VA + "unsigned long long n = sizeof(va_list); int f(int k, ...) \{ va_list ap; return (int)sizeof(ap); \}", true),
               "typedefdecl va_list ; n:unsigned long long=sizeof<unsigned long long>=8 ; f:fn(int,...)(k:int) ; ap:struct va_list=- ; return IntegralCast<int>(sizeof<unsigned long long>=8)")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; __builtin_va_start(ap, n); char *q = ap; q = ap; __builtin_va_end(ap); return q != 0; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,...)*>(__builtin_va_start); ap, n) ; q:char*=LValueToRValue<struct va_list>(ap) ; expr assign<char*>(q, LValueToRValue<struct va_list>(ap)) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list)*>(__builtin_va_end); ap) ; return binne<int>(LValueToRValue<char*>(q), NullToPointer<char*>(0))")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; char *q = 0; __builtin_va_start(ap, n); int r = ap == q; __builtin_va_end(ap); return r; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; q:char*=NullToPointer<char*>(0) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,...)*>(__builtin_va_start); ap, n) ; r:int=bineq<int>(LValueToRValue<struct va_list>(ap), LValueToRValue<char*>(q)) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list)*>(__builtin_va_end); ap) ; return LValueToRValue<int>(r)")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; typeof(*ap) c = 3; return c; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; c:char=IntegralCast<char>(3) ; return IntegralCast<int>(LValueToRValue<char>(c))")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; char *q = 0; ap = q; return ap != 0; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; q:char*=NullToPointer<char*>(0) ; expr assign<struct va_list>(ap, LValueToRValue<char*>(q)) ; return binne<int>(LValueToRValue<struct va_list>(ap), NullToPointer<struct va_list>(0))")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; __builtin_va_start(ap, n); typeof(ap) q; __builtin_va_copy(q, ap); int r = __builtin_va_arg(q, int); __builtin_va_end(q); __builtin_va_end(ap); return r; \}", true),
               "typedefdecl va_list ; f:fn(int,...)(n:int) ; ap:struct va_list=- ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,...)*>(__builtin_va_start); ap, n) ; q:char*=- ; expr call<void>(FunctionToPointerDecay<fn(struct va_list,struct va_list)*>(__builtin_va_copy); q, ap) ; r:int=va_arg<int:int>(q) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list)*>(__builtin_va_end); q) ; expr call<void>(FunctionToPointerDecay<fn(struct va_list)*>(__builtin_va_end); ap) ; return LValueToRValue<int>(r)")
}

[test(description = "the va_list checks clang makes: va_start in a function taking ... with two operands, no va_arg of void, msvc's va_arg of the record only; a pointer to a va_list or an array of them refused")]
def test_va_checks(t : T?) {
    t |> equal(subset_of(VA + "void f(int n) \{ va_list ap; __builtin_va_start(ap, n); \}"), "error: t.c:1:64: a call of '__builtin_va_start' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "void f(int n, ...) \{ va_list ap; __builtin_va_start(ap); \}"), "error: t.c:1:69: a call of '__builtin_va_start' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "void f(int n, ...) \{ va_list ap; __builtin_va_arg(ap, void); \}"), "error: t.c:1:69: a `va_arg` of `void` is invalid C, which clang rejects")
    // Dumper A fails these shapes the same way (`... is not lowered yet`; probes va_ptr_list.c, va_ptr_global.c, va_array_list.c)
    // clang refuses the second `va_arg` under msvc at its list, 1:112 ("first argument to 'va_arg' is of type
    // 'va_list *' (aka 'char **') and not 'va_list'"), which outranks the refusal of the parameter
    t |> equal(subset_of(VA + "int f(va_list *pap) \{ return __builtin_va_arg(*pap, int) + __builtin_va_arg(pap, int); \}", true),
               "error: t.c:1:112: a `va_arg` of other than a `va_list` is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "int f(va_list *pap) \{ return __builtin_va_arg(*pap, int); \}", true), "error: t.c:1:40: a pointer to a `va_list` or an array of them is not typed yet")
    t |> equal(subset_of(VA + "va_list *pap;"), "error: t.c:1:45: a pointer to a `va_list` or an array of them is not typed yet")
    t |> equal(subset_of(VA + "va_list a[2];", true), "error: t.c:1:44: a pointer to a `va_list` or an array of them is not typed yet")
    // clang refuses a const msvc list at the argument of each builtin and at `va_arg` ("binding reference of type
    // '__builtin_va_list' to value of type 'const va_list' drops 'const' qualifier", "cannot assign to variable")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ const va_list ap; __builtin_va_start(ap, n); return 0; \}", true),
               "error: t.c:1:93: a `va_list` builtin's argument of a const `va_list` is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; const va_list q; __builtin_va_copy(q, ap); __builtin_va_end(q); return 0; \}", true),
               "error: t.c:1:103: a `va_list` builtin's argument of a const `va_list` is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ const va_list ap; __builtin_va_end(ap); return 0; \}", true),
               "error: t.c:1:91: a `va_list` builtin's argument of a const `va_list` is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ const va_list ap; return __builtin_va_arg(ap, int); \}", true),
               "error: t.c:1:81: a `va_arg` of a const `va_list` is invalid C, which clang rejects")
    // clang refuses, at the list, a msvc list of another type ("first argument to 'va_arg' is of type 'char' and not
    // 'va_list'"), and at the `va_arg` one it cannot assign ("expression is not assignable")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; return __builtin_va_arg(*ap, int); \}", true),
               "error: t.c:1:92: a `va_arg` of other than a `va_list` is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "int f(int n, ...) \{ va_list ap; return __builtin_va_arg(&ap, int); \}", true),
               "error: t.c:1:75: a `va_arg` of a list that is not assignable is invalid C, which clang rejects")
}

let JMP = "struct __jmp_buf_tag \{ long a[8]; int m; unsigned long s[16]; \}; typedef struct __jmp_buf_tag jmp_buf[1]; "

[test(description = "glibc's jmp_buf: struct __jmp_buf_tag is the opaque record of one int (4 bytes) and an array of one of it is the record, as Dumper A spells both; every other type holding it is built from its parts; its definition here adds no anchor")]
def test_jmp_buf(t : T?) {
    let unit = JMP + "int _setjmp(jmp_buf); "
    t |> equal(subset_of(unit + "int h(int (*)(jmp_buf)); jmp_buf e;"), "typedefdecl jmp_buf ; _setjmp:fn(struct jmp_buf*)(:struct jmp_buf*) ; h:fn(fn(struct jmp_buf*)*)(:fn(struct jmp_buf*)*) ; e:struct jmp_buf")
    t |> equal(subset_of(unit + "jmp_buf e; int (*fp)(jmp_buf) = _setjmp; int f(void) \{ return _setjmp(e); \}"),
               "typedefdecl jmp_buf ; _setjmp:fn(struct jmp_buf*)(:struct jmp_buf*) ; e:struct jmp_buf ; fp:fn(struct jmp_buf*)*=FunctionToPointerDecay<fn(struct jmp_buf*)*>(_setjmp) ; f:fn()() ; return call<int>(FunctionToPointerDecay<fn(struct jmp_buf*)*>(_setjmp); ArrayToPointerDecay<struct jmp_buf*>(e))")
    t |> equal(subset_of(unit + "jmp_buf e;", true), "typedefdecl jmp_buf ; _setjmp:fn(struct jmp_buf*)(:struct jmp_buf*) ; e:struct jmp_buf")
}

[test(description = "a type holding glibc's jmp_buf as Dumper A writes it: a record holding it laid out from the real record; pointers, arrays, functions and typedefs over it built from their parts (fix queue row 6: a pointer to jmp_buf as a part, a typedef of an array of records); sizeof, an alignment and a member of jmp_buf refused")]
def test_jmp_buf_shapes(t : T?) {
    t |> equal(records_of(JMP + "struct H \{ jmp_buf b; int x; \} h;"), "1 jmp_buf 4/4 \{val:0:int\} ; 3 H 208/8 \{b:1:struct jmp_buf,x:0:int\}")
    t |> equal(subset_of(JMP + "jmp_buf *x[4]; jmp_buf **pp; int (*const g)(jmp_buf) = 0;"), "typedefdecl jmp_buf ; x:struct jmp_buf*[4] ; pp:struct jmp_buf** ; g:fn(struct jmp_buf*)*=NullToPointer<fn(struct jmp_buf*)*>(0)")
    t |> equal(subset_of(JMP + "int k(jmp_buf *p);"), "typedefdecl jmp_buf ; k:fn(struct jmp_buf*)(p:struct jmp_buf*)")
    t |> equal(subset_of(JMP + "int g(struct __jmp_buf_tag (*p)[1]);"), "typedefdecl jmp_buf ; g:fn(struct jmp_buf*)(p:struct jmp_buf*)")
    t |> equal(subset_of(JMP + "int k(jmp_buf b, jmp_buf *p); int (*fp)(jmp_buf *p);"), "typedefdecl jmp_buf ; k:fn(struct jmp_buf*,struct jmp_buf*)(b:struct jmp_buf*,p:struct jmp_buf*) ; fp:fn(struct jmp_buf*)*")
    t |> equal(subset_of(JMP + "jmp_buf *p; int k(struct __jmp_buf_tag *q); jmp_buf *r(void);"), "typedefdecl jmp_buf ; p:struct jmp_buf* ; k:fn(struct jmp_buf*)(q:struct jmp_buf*) ; r:fn()()")
    t |> equal(subset_of(JMP + "typedef struct __jmp_buf_tag T; typedef struct __jmp_buf_tag *JP; typedef int F(jmp_buf); T *a; JP b;"), "typedefdecl jmp_buf ; typedefdecl T ; typedefdecl JP ; typedefdecl F ; a:struct jmp_buf* ; b:struct jmp_buf*")
    t |> equal(subset_of(JMP + "typedef struct __jmp_buf_tag TWO[2]; typedef jmp_buf BUFS[3]; typedef jmp_buf *JPP; TWO two; BUFS bs; JPP q;"), "typedefdecl jmp_buf ; typedefdecl TWO ; typedefdecl BUFS ; typedefdecl JPP ; two:struct jmp_buf[2] ; bs:struct jmp_buf[3] ; q:struct jmp_buf*")
    t |> equal(subset_of(JMP + "typedef int *IP; IP v;"), "typedefdecl jmp_buf ; typedefdecl IP ; v:int*")
    t |> equal(subset_of(JMP + "typedef struct __jmp_buf_tag sigjmp_buf[1]; sigjmp_buf s; int k(sigjmp_buf b);"), "typedefdecl jmp_buf ; typedefdecl sigjmp_buf ; s:struct jmp_buf ; k:fn(struct jmp_buf*)(b:struct jmp_buf*)")
    t |> equal(subset_of(JMP + "unsigned long n = sizeof(jmp_buf *);"), "typedefdecl jmp_buf ; n:unsigned long=sizeof<unsigned long>=8")
    // Dumper A writes sizeof(jmp_buf) and its alignment as 4 where clang has 200 and 8 (probe j12_sizeof.c), and
    // refuses the member ("member `__mask_was_saved` is not a direct field", probe j15_member.c)
    t |> equal(subset_of(JMP + "unsigned long n = sizeof(jmp_buf);"), "error: t.c:1:125: sizeof of glibc's `jmp_buf` is not typed yet, which Dumper A holds as a 4-byte record")
    t |> equal(subset_of(JMP + "unsigned long n = sizeof(struct __jmp_buf_tag[3]);"), "error: t.c:1:125: sizeof of glibc's `jmp_buf` is not typed yet, which Dumper A holds as a 4-byte record")
    t |> equal(subset_of(JMP + "jmp_buf e; int f(void) \{ return e->m; \}"), "error: t.c:1:139: a member of glibc's `jmp_buf` is not typed yet, which Dumper A holds as an opaque record")
    t |> equal(subset_of(JMP + "unsigned long n = __alignof__(jmp_buf);"), "error: t.c:1:125: an alignment of glibc's `jmp_buf` is not typed yet, which Dumper A holds as a 4-byte record")
}

[test(description = "an array of one glibc's record whose element a typedef names (`typedef T B[1]`) is an array of the record, as Dumper A reads the spelling `T[1]`, at the top of a type under its typedef names and as a part; `jmp_buf` itself and a name in a part (`B *`) stay the record (probes r6_c02, r6_c12, k01_jmp_chains)")]
def test_jmp_buf_typedef_names(t : T?) {
    let unit = JMP + "typedef struct __jmp_buf_tag T; typedef T B[1]; typedef B C; typedef const T CT; "
    t |> equal(typedefs_of(unit + "int k(B b);"), "jmp_buf=struct jmp_buf ; T=struct jmp_buf ; B=struct jmp_buf[1] ; C=struct jmp_buf[1] ; CT=struct jmp_buf")
    t |> equal(subset_of(unit + "B v; C w; const B cb; CT ct[1]; T a2[1][1];", true),
               "typedefdecl jmp_buf ; typedefdecl T ; typedefdecl B ; typedefdecl C ; typedefdecl CT ; v:struct jmp_buf[1] ; w:struct jmp_buf[1] ; cb:struct jmp_buf[1] ; ct:struct jmp_buf[1] ; a2:struct jmp_buf[1][1]")
    t |> equal(subset_of(unit + "B *p; T (*q)[1]; jmp_buf *r; int k(B b, C *c);"),
               "typedefdecl jmp_buf ; typedefdecl T ; typedefdecl B ; typedefdecl C ; typedefdecl CT ; p:struct jmp_buf* ; q:struct jmp_buf[1]* ; r:struct jmp_buf* ; k:fn(struct jmp_buf*,struct jmp_buf*)(b:struct jmp_buf*,c:struct jmp_buf*)")
}

// the bytes of every string literal the functions of unit `text` return or evaluate, in order, joined by ` ; `
def private literal_texts(text : string; msvc : bool = false) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", msvc)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, msvc ? target_llp64_msvc() : target_lp64_linux(), "")
    var out : array<string>
    if (c_ir_unit(*r, p, u)) {
        for (d in r.tu.decls) {
            if (d.k == "func") {
                for (st in d.body.body) {
                    var x = st.e
                    while (x != null && x.e == "cast") {
                        x = x.a
                    }
                    if (x != null && x.e == "str_lit") {
                        out |> push(join([for (ch in x.bytes); ch == 0u8 ? "" : to_char(int(ch))], ""))
                    }
                }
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

[test(description = "__func__ and __FUNCTION__ are the string literal of the function's C name typed const char[N], at file scope the empty one as clang has it; __PRETTY_FUNCTION__ the function's signature as clang prints it, refused where that text holds a spelling the pool loses")]
def test_function_name(t : T?) {
    t |> equal(subset_of("const char *f(void) \{ return __FUNCTION__; \}"), "f:fn()() ; return ArrayToPointerDecay<char*>(str<char[2]>)")
    t |> equal(subset_of("const char *s = __func__;"), "s:char*=ArrayToPointerDecay<char*>(str<char[1]>)")
    t |> equal(subset_of("unsigned long f(void) \{ return sizeof(__func__); \}"), "f:fn()() ; return sizeof<unsigned long>=2")
    t |> equal(literal_texts("static const char *gg(void) \{ return __func__; \} const char *f(int a) \{ return __PRETTY_FUNCTION__; \} const char *h() \{ return __PRETTY_FUNCTION__; \}"),
               "gg ; const char *f(int) ; const char *h()")
    t |> equal(literal_texts("const char *g(void) \{ return __PRETTY_FUNCTION__; \} const char *k(int a, ...) \{ return __PRETTY_FUNCTION__; \} const char *o(a) int a; \{ return __PRETTY_FUNCTION__; \}"),
               "const char *g(void) ; const char *k(int, ...) ; const char *o()")
    t |> equal(literal_texts("struct S \{ int x; \}; const char *m(struct S *p, char c[3], const volatile int q, char *const w) \{ return __PRETTY_FUNCTION__; \}"),
               "const char *m(struct S *, char *, const volatile int, char *const)")
    t |> equal(literal_texts("const char *v(int (*fp)[2], long double *q, unsigned char z) \{ return __PRETTY_FUNCTION__; \}"), "const char *v(int (*)[2], long double *, unsigned char)")
    // clang 22.1.8 prints `void` by its keyword wherever it stands (fixture pretty_function_types.c, native)
    t |> equal(literal_texts("void f(void) \{ __PRETTY_FUNCTION__; \} void *g(void *a, const void *b, void **c, volatile void *d) \{ __PRETTY_FUNCTION__; return 0; \} const void *h(_Bool a, signed char b, long long c) \{ __PRETTY_FUNCTION__; return 0; \}"),
               "void f(void) ; void *g(void *, const void *, void **, volatile void *) ; const void *h(_Bool, signed char, long long)")
    // queue row 171 - the pool keeps no prototype flag of a function type the text would spell (Dumper A converts it: s10 probe q07)
    t |> equal(subset_of("const char *v(int (*fp)(void)) \{ return __PRETTY_FUNCTION__; \}"),
               "error: t.c:1:41: '__PRETTY_FUNCTION__' of a function whose signature spells `typeof`, a function type or a record body is not typed yet, the pool keeping no `typeof` text, no prototype flag and no record body's place")
}

[test(description = "__PRETTY_FUNCTION__ prints a typedef name as written, as clang does: after the qualifiers written over it, under a pointer, an array parameter's adjusted pointer and a parenthesised declarator, unnamed, in an old-style or a variadic definition, msvc's `__builtin_va_list` and linux's `struct __va_list_tag` by their names, a typedef of a qualified type without its target's qualifiers, a qualifier written again over it, a typedef of an array under a pointer or a qualifier and as an adjusted parameter, both dialects (clang 22.1.8: s10 probes q01-q21, s14 fixture pretty_function_typedefs.c, probes y2, y7, r08); `typeof` and a function type stay refused")]
def test_pretty_function_typedef_names(t : T?) {
    let names = "typedef int T; typedef char *P; typedef P Q; typedef int *IP; struct S \{ int x; \}; typedef struct S S_t; typedef enum E \{ E0 \} E_t; typedef int F(int); typedef int (*FP)(int); typedef const char *CS; "
    for (msvc in [false, true]) {
        t |> equal(literal_texts(names + "const char *f(T a) \{ return __PRETTY_FUNCTION__; \} CS g(void) \{ return __PRETTY_FUNCTION__; \}", msvc),
                   "const char *f(T) ; CS g(void)")
        t |> equal(literal_texts(names + "const char *f(const T a, volatile T b, T *const c) \{ return __PRETTY_FUNCTION__; \} const char *g(P a, const P b, Q c, P *d) \{ return __PRETTY_FUNCTION__; \}", msvc),
                   "const char *f(const T, volatile T, T *const) ; const char *g(P, const P, Q, P *)")
        t |> equal(literal_texts(names + "const char *f(S_t *a, const S_t *b, E_t c, enum E d) \{ return __PRETTY_FUNCTION__; \} const char *g(F *a, FP b, const FP c, F d) \{ return __PRETTY_FUNCTION__; \}", msvc),
                   "const char *f(S_t *, const S_t *, E_t, enum E) ; const char *g(F *, FP, const FP, F *)")
        t |> equal(literal_texts(names + "const char *f(T, int, const T *) \{ return __PRETTY_FUNCTION__; \} const char *g(a, b) T a; T *b; \{ return __PRETTY_FUNCTION__; \} const char *h(T a, ...) \{ return __PRETTY_FUNCTION__; \}", msvc),
                   "const char *f(T, int, const T *) ; const char *g() ; const char *h(T, ...)")
        t |> equal(literal_texts(names + "const char *f(T (*a)[2], T b[4], const T c[5], T *(*d)[3]) \{ return __PRETTY_FUNCTION__; \} const char *g(IP restrict a, int *restrict b, const volatile IP c) \{ return __PRETTY_FUNCTION__; \}", msvc),
                   "const char *f(T (*)[2], T *, const T *, T *(*)[3]) ; const char *g(restrict IP, int *restrict, const volatile IP)")
        let more = "typedef const T CI; typedef volatile int VI; typedef int *const PC; typedef unsigned char byte; typedef byte buf8[8]; typedef buf8 B2; typedef byte m8[2][8]; typedef int A[3]; "
        t |> equal(literal_texts(names + more + "const char *f(CI a, VI b, PC c, const CI d, volatile CI e, const volatile CI f, CI *g) \{ return __PRETTY_FUNCTION__; \} const CI h(void) \{ return 0; \} CI k(void) \{ __PRETTY_FUNCTION__; return 0; \} const CI m(void) \{ __PRETTY_FUNCTION__; return 0; \}", msvc),
                   "const char *f(CI, VI, PC, const CI, volatile CI, const volatile CI, CI *) ; CI k(void) ; const CI m(void)")
        t |> equal(literal_texts(names + more + "const char *f(buf8 a, const buf8 b, buf8 *c, const buf8 *d, m8 e, B2 g, const B2 *h, volatile buf8 *i, const A *j) \{ return __PRETTY_FUNCTION__; \} const buf8 *k(void) \{ __PRETTY_FUNCTION__; return 0; \} buf8 *m(F f, F *g) \{ __PRETTY_FUNCTION__; return 0; \}", msvc),
                   "const char *f(byte *, const byte *, buf8 *, const buf8 *, byte (*)[8], byte *, const B2 *, volatile buf8 *, const A *) ; const buf8 *k(void) ; buf8 *m(F *, F *)")
    }
    t |> equal(literal_texts("typedef __builtin_va_list VL; const char *f(__builtin_va_list a, VL b) \{ return __PRETTY_FUNCTION__; \}", true),
               "const char *f(__builtin_va_list, VL)")
    t |> equal(literal_texts("const char *f(__builtin_va_list a) \{ return __PRETTY_FUNCTION__; \}"), "const char *f(struct __va_list_tag *)")
    t |> equal(literal_texts("typedef __builtin_va_list va_list; typedef va_list VL; const char *f(va_list a, VL b) \{ return __PRETTY_FUNCTION__; \}"),
               "const char *f(struct __va_list_tag *, struct __va_list_tag *)")
    // queue row 171 - the pool keeps no `typeof` text, no prototype flag of a function type and no record body's place (Dumper A converts these: s10 probes q10, q11, q07, q16; s14 probe r09_kept)
    for (src in ["int gx; const char *f(typeof(gx) a) \{ return __PRETTY_FUNCTION__; \}",
                 "const char *g(int (*fp)(void)) \{ return __PRETTY_FUNCTION__; \}",
                 "struct T2 \{ int x; \} h(void) \{ __PRETTY_FUNCTION__; struct T2 r = \{0\}; return r; \}"]) {
        t |> success(find(subset_of(src), "'__PRETTY_FUNCTION__' of a function whose signature spells `typeof`, a function type or a record body is not typed yet") >= 0, src)
    }
}

[test(description = "a GNU case range: both ends folded and held in the promoted controlling type, a character range marked, an empty range no marker; a range with no statement before the block's `}` has its null statement at its `:` (fix queue row 7)")]
def test_case_range(t : T?) {
    t |> equal(subset_of("int f(int x) \{ switch (x) \{ case 1 ... 3: return 1; case 'a' ... 'c': case 9 ... 2: return 2; \} return 0; \}"),
               "f:fn(int)(x:int) ; case 1 ... 3 ; return 1 ; case 97 ... 99c ; return 2 ; return 0")
    t |> equal(subset_of("int f(unsigned long long x) \{ switch (x) \{ case 1 ... 9999999999999999999ULL: return 1; \} return 0; \}"),
               "f:fn(unsigned long long)(x:unsigned long long) ; case 1 ... -8446744073709551617 ; return 1 ; return 0")
    t |> equal(subset_of("int f(unsigned x) \{ switch (x) \{ case -1 ... 2: return 1; \} return 0; \}"), "f:fn(unsigned int)(x:unsigned int) ; return 1 ; return 0")
    t |> equal(subset_of("enum E \{ A, B, C \}; int f(enum E e) \{ switch (e) \{ case A ... B: return 1; default: return 0; case C ... C: return 2; \} \}"),
               "enumdef E ; f:fn(enum)(e:enum) ; case 0 ... 1 ; return 1 ; default ; return 0 ; case 2 ... 2 ; return 2")
    t |> equal(null_col_of("void f(int x) \{ switch (x) \{ case 1 ... 2: \} \}"), "42")
}

[test(description = "GNU case ranges meet no other case value: a range over a single value, a single value in a range, two ranges overlapping, all clang's duplicate case value at clang's place")]
def test_case_overlaps(t : T?) {
    t |> equal(subset_of("void f(int x) \{ switch (x) \{ case 1 ... 5: case 3: ; \} \}"), "error: t.c:1:35: a duplicate case value is invalid C, which clang rejects")
    t |> equal(subset_of("void f(int x) \{ switch (x) \{ case 3: case 1 ... 5: ; \} \}"), "error: t.c:1:43: a duplicate case value is invalid C, which clang rejects")
    t |> equal(subset_of("void f(int x) \{ switch (x) \{ case 1 ... 5: case 4 ... 8: ; \} \}"), "error: t.c:1:49: a duplicate case value is invalid C, which clang rejects")
    t |> equal(subset_of("void f(int x) \{ switch (x) \{ case 1 ... 5: case 6 ... 8: ; \} \}"), "f:fn(int)(x:int) ; case 1 ... 5 ; case 6 ... 8 ; null")
}

// the column of the first null statement of `st` and under it, "none" for none
def private first_null_col(st : CirStmt?) : string {
    return "none" if (st == null)
    return "{st.loc.col}" if (st.s == "null")
    for (kid in st.body) {
        let col = first_null_col(kid)
        return col if (col != "none")
    }
    return first_null_col(st.body_s)
}

// the column of the first null statement of unit `text`
def private null_col_of(text : string) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", false)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, target_lp64_linux(), "")
    var col = "none"
    if (c_ir_unit(*r, p, u)) {
        for (d in r.tu.decls) {
            if (d.k == "func" && col == "none") {
                col = first_null_col(d.body)
            }
        }
    } else {
        col = "error: {r.err}"
    }
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return col
}

[test(description = "the mode attribute as clang types the declaration: an integer, an enum or _Bool becomes the integer of the mode's width, unsigned for an unsigned one or plain char; a floating type SF's, DF's or linux's XF's; the last mode of the specifiers, the declarator's parentheses and the list past it; variables, typedefs, members, parameters, old-style parameters")]
def test_mode(t : T?) {
    t |> equal(subset_of("typedef unsigned u8 __attribute__((mode(QI))); u8 a; int __attribute__((__mode__(__HI__))) b; int c __attribute__((mode(byte))); unsigned d __attribute__((mode(SI))); int e __attribute__((mode(word)));"),
               "typedefdecl u8 ; a:unsigned char ; b:short ; c:signed char ; d:unsigned int ; e:long")
    t |> equal(subset_of("int e __attribute__((mode(DI))); typedef enum \{ X \} E; E __attribute__((mode(byte))) f;", true), "e:long long ; enumdef E ; typedefdecl E ; f:signed char")
    t |> equal(subset_of("typedef enum \{ X \} E; E __attribute__((mode(byte))) f; long p __attribute__((mode(pointer)));"), "enumdef E ; typedefdecl E ; f:unsigned char ; p:long")
    t |> equal(subset_of("char a __attribute__((mode(HI))); _Bool b __attribute__((mode(QI))); const unsigned c __attribute__((mode(HI)));"), "a:unsigned short ; b:unsigned char ; c:unsigned short")
    t |> equal(subset_of("float a __attribute__((mode(DF))); double b __attribute__((mode(SF))); double c __attribute__((mode(XF)));"), "a:double ; b:float ; c:long double")
    t |> equal(subset_of("__attribute__((mode(SI))) long a, b __attribute__((mode(QI))); int (__attribute__((mode(QI))) x);"), "a:int ; b:signed char ; x:signed char")
    t |> equal(subset_of("struct S \{ int a __attribute__((mode(QI))); unsigned b __attribute__((mode(HI))); \}; unsigned long n = sizeof(struct S);"), "record S ; n:unsigned long=sizeof<unsigned long>=4")
    t |> equal(subset_of("int f(int a __attribute__((mode(QI)))) \{ return a; \} int g(a) int a __attribute__((mode(HI))); \{ return a; \}"),
               "f:fn(signed char)(a:signed char) ; return IntegralCast<int>(LValueToRValue<signed char>(a)) ; g:fn(int)(a:short) ; return IntegralCast<int>(LValueToRValue<short>(a))")
}

[test(description = "a mode clang rejects is clang's error at the attribute: on a declarator other than a name or a type other than an integer, an enum or a floating type, a mode of the other kind, msvc's XF; clang ignores a mode in a type name; a mode whose type Dumper A does not spell refused")]
def test_mode_places(t : T?) {
    t |> equal(subset_of("int __attribute__((mode(DI))) *p;"), "error: t.c:1:20: mode attribute only supported for integer and floating-point types")
    t |> equal(subset_of("int *p __attribute__((mode(DI)));"), "error: t.c:1:23: mode attribute only supported for integer and floating-point types")
    t |> equal(subset_of("unsigned __attribute__((mode(QI))) a[3];"), "error: t.c:1:25: mode attribute only supported for integer and floating-point types")
    t |> equal(subset_of("typedef int *P; P p __attribute__((mode(DI)));"), "error: t.c:1:36: mode attribute only supported for integer and floating-point types")
    t |> equal(subset_of("struct S \{ int __attribute__((mode(QI))) *p; \};"), "error: t.c:1:31: mode attribute only supported for integer and floating-point types")
    t |> equal(subset_of("int a __attribute__((mode(SF)));"), "error: t.c:1:22: type of machine mode does not match type of base type")
    t |> equal(subset_of("double a __attribute__((mode(DI)));"), "error: t.c:1:25: type of machine mode does not match type of base type")
    t |> equal(subset_of("double a __attribute__((mode(XF)));", true), "error: t.c:1:25: unsupported machine mode 'XF'")
    t |> equal(subset_of("unsigned long n = sizeof(int __attribute__((mode(QI))));"), "n:unsigned long=sizeof<unsigned long>=4")
    // spec: docs/c-ir-spec.md:19 - Dumper A fails closed on the spellings `__int128`, `__float128` and `__fp16` these modes give (probes m05_ti, m11_tf, m31_hf)
    t |> equal(subset_of("int x __attribute__((mode(TI)));"), "error: t.c:1:22: the attribute 'mode(TI)', whose type Dumper A does not spell, is not typed yet")
    t |> equal(subset_of("float a __attribute__((mode(HF)));"), "error: t.c:1:24: the attribute 'mode(HF)', whose type Dumper A does not spell, is not typed yet")
}

[test(description = "the attributes Dumper A drops, those clang ignores on x86-64 (the calling conventions) and the hints the builder drops where Dumper A refuses them convert; the ones acting outside the C-IR refused at their name, weak on a name the unit never defines too")]
def test_attributes(t : T?) {
    t |> equal(subset_of("__attribute__((weak)) int w(void); int w(void) \{ return 0; \} __attribute__((noinline, noclone, format(printf, 1, 2))) int lg(const char *f, ...);"),
               "w:fn()() ; w:fn()() ; return 0 ; lg:fn(char*,...)(f:char*)")
    t |> equal(subset_of("extern void g(void) __attribute__((stdcall)); void __attribute__((__cdecl__)) g(void) \{\} int __attribute__((ms_abi)) k(int a) \{ return a; \}"),
               "g:fn()() ; g:fn()() ; k:fn(int)(a:int) ; return LValueToRValue<int>(a)")
    // Dumper A refuses `regparm` (its type spelling) and `sentinel` (probes a01c_regparm, a09c_sentinel): clang ignores both for a run
    t |> equal(subset_of("int __attribute__((regparm(2))) m(int a); __attribute__((sentinel)) void se(int, ...); __attribute__((frobnicate)) int u; int x __attribute__((noreturn));"),
               "m:fn(int)(a:int) ; se:fn(int,...)(:int) ; u:int ; x:int")
    t |> equal(subset_of("__attribute__((constructor)) static void c(void) \{\}"), "error: t.c:1:16: the attribute 'constructor', which acts outside the C-IR, is not typed yet")
    t |> equal(subset_of("extern int v __attribute__((weak)); int f(void) \{ return v; \}"), "error: t.c:1:29: the attribute 'weak', which acts outside the C-IR, is not typed yet")
}

[test(description = "an asm label refused at the label, which renames the symbol, as Dumper A refuses it; an attributed null statement stands at its ;")]
def test_declaration_attributes(t : T?) {
    // spec: docs/c-ir-spec.md:19 - the C-IR carries no symbol name apart from the C name, and Dumper A fails closed on the label (probes a17_asmlabel, a17b_asmlabel_block)
    t |> equal(subset_of("extern int foo(void) __asm__(\"bar\");"), "error: t.c:1:22: an asm label is not typed yet, which renames the symbol")
    t |> equal(subset_of("void f(void) \{ int x __asm__(\"y\"); \}"), "error: t.c:1:22: an asm label is not typed yet, which renames the symbol")
    t |> equal(null_col_of("void f(int x) \{ switch (x) \{ case 1: __attribute__((fallthrough)); case 2: ; \} \}"), "66")
    t |> equal(null_col_of("void f(int x) \{ switch (x) \{ case 1: __attribute__((fallthrough)) __attribute__((fallthrough)) ; case 2: ; \} \}"), "96")
}

// every entry of the table of unit `text` spelled, in table order
def private table_of(text : string; msvc : bool = false) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", msvc)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, msvc ? target_llp64_msvc() : target_lp64_linux(), "")
    let listed = c_ir_unit(*r, p, u) ? join([for (idx in range(length(r.tu.types))); spelled(r.tu.types, idx)], " ; ") : "error: {r.err}"
    delete_tu(r.tu)
    unsafe {
        delete r
    }
    return listed
}

[test(description = "a declaration with no prototype lists the composite type's parameters, unnamed: a library function clang knows takes the library's prototype, a redeclaration an earlier prototype's")]
def test_library_composite(t : T?) {
    t |> equal(subset_of("extern void exit(); void f(int i) \{ exit(i); \}"),
               "exit:fn(int)(:int) ; f:fn(int)(i:int) ; expr call<void>(FunctionToPointerDecay<fn(int)*>(exit); LValueToRValue<int>(i))")
    t |> equal(subset_of("int g(int, char *); int g();"), "g:fn(int,char*)(:int,:char*) ; g:fn(int,char*)(:int,:char*)")
    t |> equal(subset_of("static int strcmp() \{ return -1; \}"), "t__strcmp:fn()() ; return neg<int>(1)")
}

[test(description = "a C library function clang knows: a declaration with no prototype compatible with the library's takes its prototype; an incompatible one keeps its own type, the library's interned first; a prototype with another integer result converts the library's result on a call; other parameters refused as Dumper A refuses them; a static declaration is no library function")]
def test_library_redeclarations(t : T?) {
    t |> equal(subset_of("extern double sqrt(); double f(void) \{ return sqrt(4); \}"),
               "sqrt:fn(double)(:double) ; f:fn()() ; return call<double>(FunctionToPointerDecay<fn(double)*>(sqrt); IntegralToFloating<double>(4))")
    t |> equal(subset_of("extern float sqrtf(); float f(void) \{ return sqrtf(4); \}"), "sqrtf:fn()() ; f:fn()() ; return call<float>(FunctionToPointerDecay<fn()*>(sqrtf); 4)")
    t |> equal(table_of("int strlen(char *);"), "unsigned long ; char ; char* ; fn(char*) ; int ; fn(char*)")
    t |> equal(table_of("int printf(); int f(void) \{ return printf(\"\"); \}"), "int ; char ; char* ; fn(char*,...) ; fn() ; fn()* ; char[1]")
    t |> equal(subset_of("int strlen(char *); int f(char *s) \{ return strlen(s); \}"),
               "strlen:fn(char*)(:char*) ; f:fn(char*)(s:char*) ; return IntegralCast<int>(call<unsigned long>(FunctionToPointerDecay<fn(char*)*>(strlen); LValueToRValue<char*>(s)))")
    // spec: docs/c-ir-spec.md:19 - Dumper A fails closed on these redeclarations (probes l05_abs_long, l18_printf_nonvar, l21_free_fnptr,
    // l22_abs_two, l23_abs_double)
    t |> equal(subset_of("int strlen(char *); int (*p)(char *) = strlen;"), "strlen:fn(char*)(:char*) ; t__strlen__fn:fn(char*)(a0:char*) ; return IntegralCast<int>(call<unsigned long>(strlen; a0)) ; p:fn(char*)*=FunctionToPointerDecay<fn(char*)*>(t__strlen__fn)")
    t |> equal(subset_of("int strlen__fn; int strlen(char *); int (*p)(char *) = strlen; int (*q)(char *) = strlen; int f(void) \{ return strlen(\"x\"); \}"),
               "strlen__fn:int ; strlen:fn(char*)(:char*) ; t__strlen__fn1:fn(char*)(a0:char*) ; return IntegralCast<int>(call<unsigned long>(strlen; a0)) ; p:fn(char*)*=FunctionToPointerDecay<fn(char*)*>(t__strlen__fn1) ; q:fn(char*)*=FunctionToPointerDecay<fn(char*)*>(t__strlen__fn1) ; f:fn()() ; return IntegralCast<int>(call<unsigned long>(FunctionToPointerDecay<fn(char*)*>(strlen); ArrayToPointerDecay<char*>(str<char[2]>)))")
    // spec: docs/c-ir-spec.md:19 - Dumper A fails closed on the value of a library function redeclared without a prototype (probe l32_kr_other_value)
    t |> equal(subset_of("int strlen(); int (*p)() = strlen;"), "error: t.c:1:28: the value of 'strlen', declared without a prototype and with another result than the C library's, is not typed yet")
    t |> equal(subset_of("int abs(long);"), "error: t.c:1:5: 'abs' declared with other parameters than the C library's is not typed yet (C99 6.2.7; Dumper A does not lower it)")
    t |> equal(subset_of("static int strcmp(); int f(void) \{ return strcmp(); \}"), "t__strcmp:fn()() ; f:fn()() ; return call<int>(FunctionToPointerDecay<fn()*>(t__strcmp); )")
}

[test(description = "a C library function as clang and Dumper A take it: a declaration with no prototype and another integer result converts the library's result on a call, another result refused as Dumper A refuses it; the dialect's size_t in the merged prototype; a block declaration of the library's type binds it with no declaration of its own, another type refused as Dumper A refuses it; the name of a file-scope object clang's error, a member's or a local's no library function")]
def test_library_forms(t : T?) {
    t |> equal(subset_of("int strlen(); int f(char *s) \{ return strlen(s); \}"), "strlen:fn()() ; f:fn(char*)(s:char*) ; return IntegralCast<int>(call<unsigned long>(FunctionToPointerDecay<fn()*>(strlen); LValueToRValue<char*>(s)))")
    // spec: docs/c-ir-spec.md:19 - Dumper A fails closed on another result and on a block redeclaration of another type (probes l23_abs_double, l31_block_other)
    t |> equal(subset_of("double abs(int);"), "error: t.c:1:8: 'abs' declared with another result than the C library's, other than one integer for another, is not typed yet (C99 6.2.7; Dumper A does not lower it)")
    t |> equal(subset_of("void *malloc(); void *f(void) \{ return malloc(10); \}", true), "malloc:fn(unsigned long long)(:unsigned long long) ; f:fn()() ; return call<void*>(FunctionToPointerDecay<fn(unsigned long long)*>(malloc); IntegralCast<unsigned long long>(10))")
    t |> equal(subset_of("int f(char *s) \{ unsigned long strlen(const char *); return (int)strlen(s); \}"), "f:fn(char*)(s:char*) ; return IntegralCast<int>(call<unsigned long>(FunctionToPointerDecay<fn(char*)*>(strlen); NoOp<char*>(LValueToRValue<char*>(s))))")
    t |> equal(subset_of("void *memcpy(void *, const void *, unsigned long);", true), "error: t.c:1:7: 'memcpy' declared with other parameters than the C library's is not typed yet (C99 6.2.7; Dumper A does not lower it)")
    t |> equal(subset_of("int f(void) \{ int abs(long); return 0; \}"), "error: t.c:1:19: 'abs' redeclared in a block with another type than the C library's is not typed yet (C99 6.2.7; Dumper A does not lower it)")
    t |> equal(subset_of("int abs = 3;"), "error: t.c:1:5: redefinition of 'abs' as different kind of symbol")
    t |> equal(subset_of("struct S \{ int strlen; \} s; int f(void) \{ int abs = 1; return abs + s.strlen; \}"), "record S ; s:struct S ; f:fn()() ; abs:int=1 ; return binadd<int>(LValueToRValue<int>(abs), LValueToRValue<int>(member<int>(-, -)))")
    t |> equal(subset_of("extern double sqrt(); double (*p)(double) = sqrt;"), "sqrt:fn(double)(:double) ; p:fn(double)*=FunctionToPointerDecay<fn(double)*>(sqrt)")
    // a `static` object declares no library function, as clang's `static int abs;` does not (probe l35_static_var)
    t |> equal(subset_of("static int abs; int f(void) \{ return abs; \}"), "t__abs:int ; f:fn()() ; return LValueToRValue<int>(t__abs)")
    // a definition makes the name the program's function: a call after it converts no library result (probe l37_kr_then_def)
    t |> equal(subset_of("int strlen(); int strlen(char *s) \{ return *s; \} int g(char *s) \{ return strlen(s); \}"), "strlen:fn()() ; strlen:fn(char*)(s:char*) ; return IntegralCast<int>(LValueToRValue<char>(deref<char>(LValueToRValue<char*>(s)))) ; g:fn(char*)(s:char*) ; return call<int>(FunctionToPointerDecay<fn(char*)*>(strlen); LValueToRValue<char*>(s))")
}
