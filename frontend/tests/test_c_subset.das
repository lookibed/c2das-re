options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! The rest of Dumper A's subset in `frontend/` (`ARCHITECTURE_SUBSET.md`): the `__builtin_*`
//! functions with clang's prototypes, `va_list` and `va_arg`, glibc's `jmp_buf`, the `mode`
//! attribute, GNU case ranges, a library function's K&R composite, the attribute lists,
//! `__func__`, and every refusal with its place.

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
    } elif (x.e == "va_arg") {
        return "va_arg<{t}:{spelled(types, x.arg_t)}>({shown(types, x.list)})"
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
        out |> push(st.is_range ? "case {st.v} ... {st.hi}{st.is_char ? "c" : ""}" : "case {st.v}")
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

[test(description = "the builtins clang checks itself (__builtin_signbit, the overflow builtins) take their arguments as values with no other conversion; __builtin_choose_expr is the operand its folded condition chooses; a builtin the table lacks stays refused")]
def test_builtin_forms(t : T?) {
    t |> equal(subset_of("float x; unsigned char c; int f(void) \{ return __builtin_signbit(x) + __builtin_mul_overflow(c, 2, &c); \}"),
               "x:float ; c:unsigned char ; f:fn()() ; return binadd<int>(call<int>(FunctionToPointerDecay<fn()*>(__builtin_signbit); LValueToRValue<float>(x)), IntegralCast<int>(call<_Bool>(FunctionToPointerDecay<fn()*>(__builtin_mul_overflow); LValueToRValue<unsigned char>(c), 2, addr<unsigned char*>(c))))")
    t |> equal(subset_of("int f(void) \{ return __builtin_choose_expr(0, 1.0, 2); \}"), "f:fn()() ; return 2")
    t |> equal(subset_of("int f(void) \{ return __builtin_choose_expr(f(), 1, 2); \}"), "error: t.c:1:22: a `__builtin_choose_expr` whose condition the builder cannot fold is not typed yet")
    t |> equal(subset_of("int f(void) \{ return __builtin_ia32_pause(); \}"), "error: t.c:1:22: the identifier '__builtin_ia32_pause', which names no variable or function the builder knows, is not typed yet")
}

let VA = "typedef __builtin_va_list va_list; "

// every record of the table of unit `text` in table order: its index, name, size and fields
def private records_of(text : string; msvc : bool = false) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c", msvc)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, msvc ? target_llp64_msvc() : target_lp64_linux(), "")
    var out : array<string>
    if (c_ir_unit(*r, p, u)) {
        for (ty, idx in r.tu.types, count()) {
            if (ty.k == "struct") {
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
    t |> equal(subset_of(VA + "va_list b(void); void f(void) \{ __builtin_va_end(b()); \}", true),
               "error: t.c:1:85: a `va_list` builtin's argument of other than a `va_list` object is not typed yet")
}

[test(description = "glibc's jmp_buf: struct __jmp_buf_tag is the opaque record of one int (4 bytes), a type holding it the record or, spelled with * or (*), a pointer to it, as Dumper A reads the spellings; its definition here adds no anchor")]
def test_jmp_buf(t : T?) {
    let unit = "struct __jmp_buf_tag \{ long long a[8]; \}; typedef struct __jmp_buf_tag jmp_buf[1]; int _setjmp(jmp_buf); "
    t |> equal(subset_of(unit + "int h(int (*)(jmp_buf)); jmp_buf e;"), "typedefdecl jmp_buf ; _setjmp:struct jmp_buf(:struct jmp_buf*) ; h:struct jmp_buf*(:struct jmp_buf*) ; e:struct jmp_buf")
    t |> equal(subset_of(unit + "jmp_buf e; int (*fp)(jmp_buf) = _setjmp; int f(void) \{ return _setjmp(e); \}"),
               "typedefdecl jmp_buf ; _setjmp:struct jmp_buf(:struct jmp_buf*) ; e:struct jmp_buf ; fp:struct jmp_buf*=FunctionToPointerDecay<struct jmp_buf*>(_setjmp) ; f:fn()() ; return call<int>(FunctionToPointerDecay<struct jmp_buf*>(_setjmp); ArrayToPointerDecay<struct jmp_buf*>(e))")
}

[test(description = "the mode attribute: an integer or an enum becomes the integer of the mode's width and its own sign, QI and byte a signed or unsigned char, HI a short, SI an int, DI and word the dialect's 64-bit type; a mode after a declarator other than a name, another mode or another type refused")]
def test_mode(t : T?) {
    t |> equal(subset_of("typedef unsigned u8 __attribute__((mode(QI))); u8 a; int __attribute__((__mode__(__HI__))) b; int c __attribute__((mode(byte))); unsigned d __attribute__((mode(SI))); int e __attribute__((mode(word)));"),
               "typedefdecl u8 ; a:unsigned char ; b:short ; c:signed char ; d:unsigned int ; e:long")
    t |> equal(subset_of("int e __attribute__((mode(DI))); typedef enum \{ X \} E; E __attribute__((mode(byte))) f;", true), "e:long long ; enumdef E ; typedefdecl E ; f:signed char")
    t |> equal(subset_of("typedef enum \{ X \} E; E __attribute__((mode(byte))) f;"), "enumdef E ; typedefdecl E ; f:unsigned char")
    t |> equal(subset_of("enum E \{ X \} __attribute__((mode(byte))) f;"), "error: t.c:1:29: the attribute 'mode', which changes a type, is not typed yet")
    t |> equal(subset_of("int *p __attribute__((mode(DI)));"), "error: t.c:1:23: the attribute 'mode', which changes a type, is not typed yet")
    t |> equal(subset_of("int x __attribute__((mode(TI)));"), "error: t.c:1:22: the attribute 'mode(TI)' on this type is not typed yet")
    t |> equal(subset_of("double x __attribute__((mode(DI)));"), "error: t.c:1:25: the attribute 'mode(DI)' on this type is not typed yet")
}

[test(description = "a GNU case range: both ends folded and held in the promoted controlling type, a character range marked, an empty range no marker")]
def test_case_range(t : T?) {
    t |> equal(subset_of("int f(int x) \{ switch (x) \{ case 1 ... 3: return 1; case 'a' ... 'c': case 9 ... 2: return 2; \} return 0; \}"),
               "f:fn(int)(x:int) ; case 1 ... 3 ; return 1 ; case 97 ... 99c ; return 2 ; return 0")
    t |> equal(subset_of("int f(unsigned long long x) \{ switch (x) \{ case 1 ... 9999999999999999999ULL: return 1; \} return 0; \}"),
               "f:fn(unsigned long long)(x:unsigned long long) ; case 1 ... -8446744073709551617 ; return 1 ; return 0")
    t |> equal(subset_of("int f(unsigned x) \{ switch (x) \{ case -1 ... 2: return 1; \} return 0; \}"), "f:fn(unsigned int)(x:unsigned int) ; return 1 ; return 0")
}

[test(description = "a declaration with no prototype lists the composite type's parameters, unnamed: a library function clang knows takes the library's prototype, a redeclaration an earlier prototype's")]
def test_library_composite(t : T?) {
    t |> equal(subset_of("extern void exit(); void f(int i) \{ exit(i); \}"),
               "exit:fn(int)(:int) ; f:fn(int)(i:int) ; expr call<void>(FunctionToPointerDecay<fn(int)*>(exit); LValueToRValue<int>(i))")
    t |> equal(subset_of("int g(int, char *); int g();"), "g:fn(int,char*)(:int,:char*) ; g:fn(int,char*)(:int,:char*)")
    t |> equal(subset_of("static int strcmp() \{ return -1; \}"), "t__strcmp:fn()() ; return neg<int>(1)")
}

[test(description = "the attributes Dumper A drops or reads are taken; any other refused at its place, weak on a name the unit never defines too")]
def test_attributes(t : T?) {
    t |> equal(subset_of("__attribute__((weak)) int w(void); int w(void) \{ return 0; \} __attribute__((noinline, noclone, format(printf, 1, 2))) int lg(const char *f, ...);"),
               "w:fn()() ; w:fn()() ; return 0 ; lg:fn(char*,...)(f:char*)")
    t |> equal(subset_of("extern void g(void) __attribute__((stdcall)); void __attribute__((__cdecl__)) g(void) \{\}"), "g:fn()() ; g:fn()()")
    t |> equal(subset_of("__attribute__((constructor)) static void c(void) \{\}"), "error: t.c:1:16: the attribute 'constructor' is not typed yet, which Dumper A neither drops nor reads")
    t |> equal(subset_of("void f(void) \{ int x __attribute__((__cleanup__(f))); \}"), "error: t.c:1:37: the attribute 'cleanup' is not typed yet, which Dumper A neither drops nor reads")
    t |> equal(subset_of("extern int v __attribute__((weak));"), "error: t.c:1:12: `weak` on 'v', which the unit never defines, is not typed yet")
}

[test(description = "__func__ and __FUNCTION__ are the string literal of the function's name typed const char[N]; __PRETTY_FUNCTION__ and a name outside a function refused")]
def test_function_name(t : T?) {
    t |> equal(subset_of("const char *f(void) \{ return __FUNCTION__; \}"), "f:fn()() ; return ArrayToPointerDecay<char*>(str<char[2]>)")
    t |> equal(subset_of("const char *f(void) \{ return __PRETTY_FUNCTION__; \}"), "error: t.c:1:30: '__PRETTY_FUNCTION__' is not typed yet (its text is clang's spelling of the signature)")
    t |> equal(subset_of("const char *s = __func__;"), "error: t.c:1:17: '__func__' is not typed yet outside a function")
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

[test(description = "a C library function clang knows: a declaration with no prototype compatible with the library's takes its prototype; an incompatible one keeps its own type, the library's interned first; a prototype with another integer result converts the library's result on a call; other parameters refused; a static declaration is no library function")]
def test_library_redeclarations(t : T?) {
    t |> equal(subset_of("extern double sqrt(); double f(void) \{ return sqrt(4); \}"),
               "sqrt:fn(double)(:double) ; f:fn()() ; return call<double>(FunctionToPointerDecay<fn(double)*>(sqrt); IntegralToFloating<double>(4))")
    t |> equal(subset_of("extern float sqrtf(); float f(void) \{ return sqrtf(4); \}"), "sqrtf:fn()() ; f:fn()() ; return call<float>(FunctionToPointerDecay<fn()*>(sqrtf); 4)")
    t |> equal(table_of("int strlen(char *);"), "unsigned long ; char ; char* ; fn(char*) ; int ; fn(char*)")
    t |> equal(table_of("int printf(); int f(void) \{ return printf(\"\"); \}"), "int ; char ; char* ; fn(char*,...) ; fn() ; fn()* ; char[1]")
    t |> equal(subset_of("int strlen(char *); int f(char *s) \{ return strlen(s); \}"),
               "strlen:fn(char*)(:char*) ; f:fn(char*)(s:char*) ; return IntegralCast<int>(call<unsigned long>(FunctionToPointerDecay<fn(char*)*>(strlen); LValueToRValue<char*>(s)))")
    t |> equal(subset_of("int strlen(char *); int (*p)(char *) = strlen;"), "error: t.c:1:40: the C library function 'strlen' redeclared with another result, other than as a callee is not typed yet")
    t |> equal(subset_of("int abs(long);"), "error: t.c:1:5: 'abs' declared with another type than the C library's is not typed yet (C99 6.2.7; Dumper A does not lower it)")
    t |> equal(subset_of("static int strcmp(); int f(void) \{ return strcmp(); \}"), "t__strcmp:fn()() ; f:fn()() ; return call<int>(FunctionToPointerDecay<fn()*>(t__strcmp); )")
}

[test(description = "a block-scope declaration of a C library function with none before it is refused (Dumper A lists none); one after a file-scope declaration and a block-scope prototype of another function are kept")]
def test_library_in_block(t : T?) {
    t |> equal(subset_of("int main(void) \{ extern void abort(void); return 0; \}"),
               "error: t.c:1:30: a block-scope declaration of the C library function 'abort' with none before it is not typed yet (Dumper A lists no declaration for it)")
    t |> equal(subset_of("void abort(void); int main(void) \{ extern void abort(void); return 0; \}"), "abort:fn()() ; main:fn()() ; return 0")
    t |> equal(subset_of("int main(void) \{ extern int g(void); return 0; \}"), "g:fn()() ; main:fn()() ; return 0")
}

[test(description = "a library function clang declares noreturn (_Exit, abort, exit), decayed or its address, takes a BitCast to a slot, a cast, a comparison operand or a conditional arm of the same pool type, as clang drops noreturn; a call of it, another function, a static function or an object of such a name take none")]
def test_noreturn_library(t : T?) {
    let head = "void exit(int); void (*f)(int); void take(void (*)(int)); "
    t |> equal(subset_of("{head}void g(void) \{ f = exit; \}"),
               "exit:fn(int)(:int) ; f:fn(int)* ; take:fn(fn(int)*)(:fn(int)*) ; g:fn()() ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(exit)))")
    t |> equal(subset_of("{head}void g(void) \{ void (*h)(int) = &exit; take(exit); \}"),
               "exit:fn(int)(:int) ; f:fn(int)* ; take:fn(fn(int)*)(:fn(int)*) ; g:fn()() ; h:fn(int)*=BitCast<fn(int)*>(addr<fn(int)*>(exit)) ; expr call<void>(FunctionToPointerDecay<fn(fn(int)*)*>(take); BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(exit)))")
    t |> equal(subset_of("{head}int g(int c) \{ f = (void (*)(int))exit; f = c ? exit : f; f = c ? exit : 0; return f == exit; \}"),
               "exit:fn(int)(:int) ; f:fn(int)* ; take:fn(fn(int)*)(:fn(int)*) ; g:fn(int)(c:int) ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(exit))) ; expr assign<fn(int)*>(f, cond<fn(int)*>(BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(exit)), LValueToRValue<fn(int)*>(f))) ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(cond<fn(int)*>(FunctionToPointerDecay<fn(int)*>(exit), NullToPointer<fn(int)*>(0)))) ; return bineq<int>(LValueToRValue<fn(int)*>(f), BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(exit)))")
    t |> equal(subset_of("{head}void h(int); void g(void) \{ f = h; exit(0); \}"),
               "exit:fn(int)(:int) ; f:fn(int)* ; take:fn(fn(int)*)(:fn(int)*) ; h:fn(int)(:int) ; g:fn()() ; expr assign<fn(int)*>(f, FunctionToPointerDecay<fn(int)*>(h)) ; expr call<void>(FunctionToPointerDecay<fn(int)*>(exit); 0)")
    t |> equal(subset_of("void _Exit(int); void (*f)(int); void g(void) \{ f = (0, _Exit); f = 1 ? _Exit : _Exit; \}"),
               "_Exit:fn(int)(:int) ; f:fn(int)* ; g:fn()() ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(comma<fn(int)*>(0, FunctionToPointerDecay<fn(int)*>(_Exit)))) ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(cond<fn(int)*>(FunctionToPointerDecay<fn(int)*>(_Exit), FunctionToPointerDecay<fn(int)*>(_Exit))))")
    t |> equal(subset_of("void *p; void g(int c) \{ p = c ? (void *)0 : 0; \}"),
               "p:void* ; g:fn(int)(c:int) ; expr assign<void*>(p, cond<void*>(NullToPointer<void*>(0), NullToPointer<void*>(0)))")
    t |> equal(subset_of("int g(void) \{ int exit = 0; int *p = &exit; return *p; \}"),
               "g:fn()() ; exit:int=0 ; p:int*=addr<int*>(exit) ; return LValueToRValue<int>(deref<int>(LValueToRValue<int*>(p)))")
    t |> equal(subset_of("static void abort(void) \{ \} void (*g)(void); void h(void) \{ g = abort; \}"),
               "t__abort:fn()() ; g:fn()* ; h:fn()() ; expr assign<fn()*>(g, FunctionToPointerDecay<fn()*>(t__abort))")
}

[test(description = "clang converts a comparison's right operand to the left's type where one of them points to a noreturn function, a null pointer constant among them; the setjmp library's longjmp, _longjmp, siglongjmp and _exit are noreturn too; a function a declaration gives the noreturn attribute is from that declaration on, a block-scope one too, _Noreturn none; a dereference of a noreturn function is one; abort is one; a conditional with a null first arm or a noreturn second arm is converted, a comparison of two noreturn operands is not")]
def test_noreturn_more(t : T?) {
    let head = "void exit(int); void (*f)(int); "
    t |> equal(subset_of("{head}int g(void) \{ return exit == f; \}"), "exit:fn(int)(:int) ; f:fn(int)* ; g:fn()() ; return bineq<int>(FunctionToPointerDecay<fn(int)*>(exit), BitCast<fn(int)*>(LValueToRValue<fn(int)*>(f)))")
    t |> equal(subset_of("{head}int g(void) \{ return (void (*)(int))0 == exit; \}"), "exit:fn(int)(:int) ; f:fn(int)* ; g:fn()() ; return bineq<int>(NullToPointer<fn(int)*>(0), BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(exit)))")
    t |> equal(subset_of("{head}int g(void) \{ return exit != (void (*)(int))0; \}"), "exit:fn(int)(:int) ; f:fn(int)* ; g:fn()() ; return binne<int>(FunctionToPointerDecay<fn(int)*>(exit), BitCast<fn(int)*>(NullToPointer<fn(int)*>(0)))")
    let jmp = "struct __jmp_buf_tag \{ long a[8]; int m; unsigned long s[16]; \}; typedef struct __jmp_buf_tag jmp_buf[1]; typedef struct __jmp_buf_tag sigjmp_buf[1]; "
    t |> equal(subset_of(jmp + "void longjmp(jmp_buf, int); void _longjmp(jmp_buf, int); void siglongjmp(sigjmp_buf, int); void (*lj)(struct __jmp_buf_tag *, int); void g(int c) \{ lj = longjmp; lj = _longjmp; lj = c ? siglongjmp : lj; \}"), "typedefdecl jmp_buf ; typedefdecl sigjmp_buf ; longjmp:struct jmp_buf(:struct jmp_buf*,:int) ; _longjmp:struct jmp_buf(:struct jmp_buf*,:int) ; siglongjmp:struct jmp_buf(:struct jmp_buf*,:int) ; lj:struct jmp_buf* ; g:fn(int)(c:int) ; expr assign<struct jmp_buf*>(lj, BitCast<struct jmp_buf*>(FunctionToPointerDecay<struct jmp_buf*>(longjmp))) ; expr assign<struct jmp_buf*>(lj, BitCast<struct jmp_buf*>(FunctionToPointerDecay<struct jmp_buf*>(_longjmp))) ; expr assign<struct jmp_buf*>(lj, cond<struct jmp_buf*>(BitCast<struct jmp_buf*>(FunctionToPointerDecay<struct jmp_buf*>(siglongjmp)), LValueToRValue<struct jmp_buf*>(lj)))")
    t |> equal(subset_of("void _exit(int); void (*f)(int); void g(void) \{ f = _exit; \}"), "_exit:fn(int)(:int) ; f:fn(int)* ; g:fn()() ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(_exit)))")
    t |> equal(subset_of("{head}void d1(int); void g1(void) \{ f = d1; \} __attribute__((noreturn)) void d1(int); void g2(void) \{ f = d1; \}"), "exit:fn(int)(:int) ; f:fn(int)* ; d1:fn(int)(:int) ; g1:fn()() ; expr assign<fn(int)*>(f, FunctionToPointerDecay<fn(int)*>(d1)) ; d1:fn(int)(:int) ; g2:fn()() ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(d1)))")
    t |> equal(subset_of("{head}void d2(int) __attribute__((__noreturn__)); _Noreturn void d3(int); static __attribute__((noreturn)) void d4(int x) \{ exit(x); \} void g(int c) \{ f = d2; f = d3; f = c ? d4 : f; \}"), "exit:fn(int)(:int) ; f:fn(int)* ; d2:fn(int)(:int) ; d3:fn(int)(:int) ; t__d4:fn(int)(x:int) ; expr call<void>(FunctionToPointerDecay<fn(int)*>(exit); LValueToRValue<int>(x)) ; g:fn(int)(c:int) ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(d2))) ; expr assign<fn(int)*>(f, FunctionToPointerDecay<fn(int)*>(d3)) ; expr assign<fn(int)*>(f, cond<fn(int)*>(BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(t__d4)), LValueToRValue<fn(int)*>(f)))")
    t |> equal(subset_of("{head}void g(void) \{ f = *exit; f = &*exit; \}"), "exit:fn(int)(:int) ; f:fn(int)* ; g:fn()() ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(deref<fn(int)>(FunctionToPointerDecay<fn(int)*>(exit))))) ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(addr<fn(int)*>(deref<fn(int)>(FunctionToPointerDecay<fn(int)*>(exit)))))")
    // abort is noreturn; a null first arm leaves the conditional a noreturn pointer, a noreturn second arm is
    // converted; two noreturn operands of a comparison take no conversion; a block-scope redeclaration gives noreturn
    t |> equal(subset_of("void abort(void); void (*f)(void); void g(void) \{ f = abort; \}"),
               "abort:fn()() ; f:fn()* ; g:fn()() ; expr assign<fn()*>(f, BitCast<fn()*>(FunctionToPointerDecay<fn()*>(abort)))")
    t |> equal(subset_of("{head}void g(int c) \{ f = c ? 0 : exit; \}"),
               "exit:fn(int)(:int) ; f:fn(int)* ; g:fn(int)(c:int) ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(cond<fn(int)*>(NullToPointer<fn(int)*>(0), FunctionToPointerDecay<fn(int)*>(exit))))")
    t |> equal(subset_of("{head}void g(int c) \{ f = c ? f : exit; \}"),
               "exit:fn(int)(:int) ; f:fn(int)* ; g:fn(int)(c:int) ; expr assign<fn(int)*>(f, cond<fn(int)*>(LValueToRValue<fn(int)*>(f), BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(exit))))")
    t |> equal(subset_of("void exit(int); void _Exit(int); int g(void) \{ return exit == _Exit; \}"),
               "exit:fn(int)(:int) ; _Exit:fn(int)(:int) ; g:fn()() ; return bineq<int>(FunctionToPointerDecay<fn(int)*>(exit), FunctionToPointerDecay<fn(int)*>(_Exit))")
    t |> equal(subset_of("void (*f)(int); void d(int); void g(void) \{ __attribute__((noreturn)) void d(int); f = d; \}"),
               "f:fn(int)* ; d:fn(int)(:int) ; g:fn()() ; expr assign<fn(int)*>(f, BitCast<fn(int)*>(FunctionToPointerDecay<fn(int)*>(d)))")
}

[test(description = "a noreturn attribute anywhere but on a function's own declaration is refused at it, as clang puts it in the type of every function the declared type holds: an object, a field, a parameter, a typedef (of a function type too), a declaration also declaring an object")]
def test_noreturn_elsewhere(t : T?) {
    t |> equal(subset_of("void exit(int); void (*fp)(int) __attribute__((noreturn)); void g(void) \{ fp = exit; \}"), "error: t.c:1:48: a `noreturn` attribute other than on a function's declaration is not typed yet, which clang puts in the type of every function the type holds")
    t |> equal(subset_of("struct S \{ void (*cb)(int) __attribute__((noreturn)); \};"), "error: t.c:1:43: a `noreturn` attribute other than on a function's declaration is not typed yet, which clang puts in the type of every function the type holds")
    t |> equal(subset_of("void k(void (*cb)(int) __attribute__((noreturn)));"), "error: t.c:1:39: a `noreturn` attribute other than on a function's declaration is not typed yet, which clang puts in the type of every function the type holds")
    t |> equal(subset_of("typedef void (*NFP)(int) __attribute__((noreturn));"), "error: t.c:1:41: a `noreturn` attribute other than on a function's declaration is not typed yet, which clang puts in the type of every function the type holds")
    t |> equal(subset_of("__attribute__((noreturn)) void die(int), (*fp)(int);"), "error: t.c:1:16: a `noreturn` attribute other than on a function's declaration is not typed yet, which clang puts in the type of every function the type holds")
    t |> equal(subset_of("int x __attribute__((noreturn));"), "error: t.c:1:22: a `noreturn` attribute other than on a function's declaration is not typed yet, which clang puts in the type of every function the type holds")
    t |> equal(subset_of("typedef void NF(int) __attribute__((noreturn));"), "error: t.c:1:37: a `noreturn` attribute other than on a function's declaration is not typed yet, which clang puts in the type of every function the type holds")
    t |> equal(subset_of("__attribute__((noreturn)) typedef void NG(int);"), "error: t.c:1:16: a `noreturn` attribute other than on a function's declaration is not typed yet, which clang puts in the type of every function the type holds")
}

[test(description = "a record holding glibc's jmp_buf is laid out from the real record, its field written as the opaque record; sizeof, an alignment and a member of jmp_buf refused; a shape whose spelling Dumper A reads by its text refused, a function's pointer to jmp_buf among them (clang spells it `jmp_buf *` or `struct __jmp_buf_tag (*)[1]`, which the pool does not tell apart); a typedef over a type holding the record other than an array of one refused, one over another type kept")]
def test_jmp_buf_shapes(t : T?) {
    let unit = "struct __jmp_buf_tag \{ long a[8]; int m; unsigned long s[16]; \}; typedef struct __jmp_buf_tag jmp_buf[1]; "
    t |> equal(records_of(unit + "struct H \{ jmp_buf b; int x; \} h;"), "1 jmp_buf 4/4 \{val:0:int\} ; 3 H 208/8 \{b:1:struct jmp_buf,x:0:int\}")
    t |> equal(subset_of(unit + "unsigned long n = sizeof(jmp_buf);"), "error: t.c:1:125: sizeof of glibc's `jmp_buf` is not typed yet, which Dumper A holds as a 4-byte record")
    t |> equal(subset_of(unit + "jmp_buf e; int f(void) \{ return e->m; \}"), "error: t.c:1:139: a member of glibc's `jmp_buf` is not typed yet, which Dumper A holds as an opaque record")
    t |> equal(subset_of(unit + "unsigned long n = __alignof__(jmp_buf);"), "error: t.c:1:125: an alignment of glibc's `jmp_buf` is not typed yet, which Dumper A holds as a 4-byte record")
    t |> equal(subset_of(unit + "jmp_buf *x[4];"), "error: t.c:1:116: a type holding glibc's `jmp_buf` in a shape whose spelling Dumper A reads by its text is not typed yet")
    t |> equal(subset_of(unit + "int (*const g)(jmp_buf) = 0;"), "error: t.c:1:119: a type holding glibc's `jmp_buf` in a shape whose spelling Dumper A reads by its text is not typed yet")
    t |> equal(subset_of(unit + "int k(jmp_buf *p);"), "error: t.c:1:111: a type holding glibc's `jmp_buf` in a shape whose spelling Dumper A reads by its text is not typed yet")
    t |> equal(subset_of(unit + "int g(struct __jmp_buf_tag (*p)[1]);"), "error: t.c:1:111: a type holding glibc's `jmp_buf` in a shape whose spelling Dumper A reads by its text is not typed yet")
    t |> equal(subset_of(unit + "int k(jmp_buf b, jmp_buf *p);"), "error: t.c:1:111: a type holding glibc's `jmp_buf` in a shape whose spelling Dumper A reads by its text is not typed yet")
    t |> equal(subset_of(unit + "int (*fp)(jmp_buf *p);"), "error: t.c:1:113: a type holding glibc's `jmp_buf` in a shape whose spelling Dumper A reads by its text is not typed yet")
    t |> equal(subset_of(unit + "jmp_buf *p; int k(struct __jmp_buf_tag *q);"), "typedefdecl jmp_buf ; p:struct jmp_buf* ; k:struct jmp_buf(q:struct jmp_buf*)")
    t |> equal(subset_of(unit + "typedef struct __jmp_buf_tag T;"), "error: t.c:1:136: a typedef name over a type holding glibc's `jmp_buf` other than an array of one record is not typed yet, whose uses clang spells without the record")
    t |> equal(subset_of(unit + "typedef struct __jmp_buf_tag *JP;"), "error: t.c:1:137: a typedef name over a type holding glibc's `jmp_buf` other than an array of one record is not typed yet, whose uses clang spells without the record")
    t |> equal(subset_of(unit + "typedef int F(jmp_buf);"), "error: t.c:1:119: a typedef name over a type holding glibc's `jmp_buf` other than an array of one record is not typed yet, whose uses clang spells without the record")
    t |> equal(subset_of(unit + "typedef int *IP; IP v;"), "typedefdecl jmp_buf ; typedefdecl IP ; v:int*")
    t |> equal(subset_of(unit + "typedef struct __jmp_buf_tag TWO[2];"), "error: t.c:1:136: a typedef name over a type holding glibc's `jmp_buf` other than an array of one record is not typed yet, whose uses clang spells without the record")
    t |> equal(subset_of(unit + "typedef jmp_buf BUFS[3];"), "error: t.c:1:123: a typedef name over a type holding glibc's `jmp_buf` other than an array of one record is not typed yet, whose uses clang spells without the record")
    t |> equal(subset_of(unit + "typedef jmp_buf *JPP;"), "error: t.c:1:124: a typedef name over a type holding glibc's `jmp_buf` other than an array of one record is not typed yet, whose uses clang spells without the record")
    t |> equal(subset_of(unit + "typedef struct __jmp_buf_tag sigjmp_buf[1]; sigjmp_buf s; int k(sigjmp_buf b);"), "typedefdecl jmp_buf ; typedefdecl sigjmp_buf ; s:struct jmp_buf ; k:struct jmp_buf(b:struct jmp_buf*)")
}

[test(description = "clang ignores a mode in a type name; a mode on a pointer, an array or a function declarator is invalid C")]
def test_mode_places(t : T?) {
    t |> equal(subset_of("unsigned long n = sizeof(int __attribute__((mode(QI))));"), "n:unsigned long=sizeof<unsigned long>=4")
    t |> equal(subset_of("int __attribute__((mode(DI))) *p;"), "error: t.c:1:20: a `mode` attribute on a pointer, an array or a function is invalid C, which clang rejects")
    t |> equal(subset_of("unsigned __attribute__((mode(QI))) a[3];"), "error: t.c:1:25: a `mode` attribute on a pointer, an array or a function is invalid C, which clang rejects")
    t |> equal(subset_of("struct S \{ int __attribute__((mode(QI))) *p; \};"), "error: t.c:1:31: a `mode` attribute on a pointer, an array or a function is invalid C, which clang rejects")
    t |> equal(subset_of("__attribute__((mode(DI))) int f(void) \{ return 0; \}"), "error: t.c:1:16: a `mode` attribute on a pointer, an array or a function is invalid C, which clang rejects")
    t |> equal(subset_of("void f(int __attribute__((mode(QI))) *p);"), "error: t.c:1:27: a `mode` attribute on a pointer, an array or a function is invalid C, which clang rejects")
}

[test(description = "the operands clang checks of the builtins it checks itself: __builtin_signbit one floating value, the overflow builtins two integers and a pointer to a non-const integer")]
def test_builtin_operands(t : T?) {
    t |> equal(subset_of("int f(int x) \{ return __builtin_signbit(x); \}"), "error: t.c:1:23: a call of '__builtin_signbit' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(int x) \{ return __builtin_add_overflow(x, x); \}"), "error: t.c:1:23: a call of '__builtin_add_overflow' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("int f(int x) \{ return __builtin_add_overflow(x, x, 3); \}"), "error: t.c:1:23: a call of '__builtin_add_overflow' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of("const int c; int f(int x) \{ return __builtin_mul_overflow(x, x, &c); \}"), "error: t.c:1:36: a call of '__builtin_mul_overflow' with operands clang rejects is invalid C, which clang rejects")
}

[test(description = "GNU case ranges meet no other case value: a range over a single value, a single value in a range, two ranges overlapping, all invalid C")]
def test_case_overlaps(t : T?) {
    t |> equal(subset_of("void f(int x) \{ switch (x) \{ case 1 ... 5: case 3: ; \} \}"), "error: t.c:1:44: a duplicate case value is invalid C, which clang rejects")
    t |> equal(subset_of("void f(int x) \{ switch (x) \{ case 3: case 1 ... 5: ; \} \}"), "error: t.c:1:38: a case range overlapping another case value is invalid C, which clang rejects")
    t |> equal(subset_of("void f(int x) \{ switch (x) \{ case 1 ... 5: case 4 ... 8: ; \} \}"), "error: t.c:1:44: a case range overlapping another case value is invalid C, which clang rejects")
    t |> equal(subset_of("void f(int x) \{ switch (x) \{ case 1 ... 5: case 6 ... 8: ; \} \}"), "f:fn(int)(x:int) ; case 1 ... 5 ; case 6 ... 8 ; null")
}

[test(description = "the va_list checks clang makes: va_start in a function taking ... with two operands, no va_arg of void, msvc's va_arg of the record only; a pointer to a va_list or an array of them refused")]
def test_va_checks(t : T?) {
    t |> equal(subset_of(VA + "void f(int n) \{ va_list ap; __builtin_va_start(ap, n); \}"), "error: t.c:1:64: a call of '__builtin_va_start' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "void f(int n, ...) \{ va_list ap; __builtin_va_start(ap); \}"), "error: t.c:1:69: a call of '__builtin_va_start' with operands clang rejects is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "void f(int n, ...) \{ va_list ap; __builtin_va_arg(ap, void); \}"), "error: t.c:1:69: a `va_arg` of `void` is invalid C, which clang rejects")
    t |> equal(subset_of(VA + "int f(va_list *pap) \{ return __builtin_va_arg(*pap, int) + __builtin_va_arg(pap, int); \}", true), "error: t.c:1:40: a pointer to a `va_list` or an array of them is not typed yet")
    t |> equal(subset_of(VA + "va_list *pap;"), "error: t.c:1:45: a pointer to a `va_list` or an array of them is not typed yet")
    t |> equal(subset_of(VA + "va_list a[2];", true), "error: t.c:1:44: a pointer to a `va_list` or an array of them is not typed yet")
}

[test(description = "an asm label refused; weak counts a definition at file scope only; aligned on an object refused, on a function read; an attributed null statement stands at its ;")]
def test_declaration_attributes(t : T?) {
    t |> equal(subset_of("extern int foo(void) __asm__(\"bar\");"), "error: t.c:1:22: an asm label is not typed yet, which renames the symbol")
    t |> equal(subset_of("extern int w __attribute__((weak)); int f(void) \{ static int w = 1; return w; \}"), "error: t.c:1:12: `weak` on 'w', which the unit never defines, is not typed yet")
    t |> equal(subset_of("void f(void) \{ int v __attribute__((aligned(16))) = 0; \}"), "error: t.c:1:37: an `aligned` attribute on an object is not typed yet, which Dumper A refuses")
    t |> equal(null_col_of("void f(int x) \{ switch (x) \{ case 1: __attribute__((fallthrough)); case 2: ; \} \}"), "66")
}
