options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! `frontend/c_consts.das` with `c_fold` of `c_exprs.das`: the `offsetof` node, `_Alignof` and
//! `__alignof__`, `__builtin_types_compatible_p`, `__builtin_constant_p` with clang's answers, the
//! integer constant expressions' edges, the `case` value checked against Dumper C's own 64-bit fold, the
//! constant check of a static object's initializer, and every refusal with its place.

// a table entry as C spells it, short: a record its kind and name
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
    }
    return ty.k
}

// expression `x` as one line: a constant node its value and operand type, a cast its kind, any
// other node its kind and operands - with `deep`, every operand a call, a member, an index, a
// conditional and a compound literal hold too
def private shown(types : array<CirType>; x : CirExpr?; deep : bool = false) : string {
    return "-" if (x == null)
    let t = spelled(types, x.t)
    if (x.e == "offsetof") {
        return "offsetof<{t}>({spelled(types, x.of_t)}, {x.field})" + (x.trait_v != 0ul ? "={int64(x.trait_v)}" : "")
    } elif (x.e == "alignof_v" || x.e == "sizeof_v") {
        return "{x.e}<{t}>={int64(x.trait_v)}:{spelled(types, x.of_t)}"
    } elif (x.e == "int_lit" || x.e == "float_lit") {
        return "{x.v}<{t}>"
    } elif (x.e == "cast") {
        return "{x.cast_kind}<{t}>({shown(types, x.a, deep)})"
    } elif (x.e == "ref") {
        return x.name
    } elif (x.e == "init_list") {
        return "\{" + join([for (it in x.init_items); shown(types, it.v, deep)], ", ") + "\}"
    }
    let more = !deep ? "" : ", {shown(types, x.c, deep)}, {shown(types, x.fn, deep)}, {shown(types, x.base, deep)}, {shown(types, x.i, deep)}, {shown(types, x.init, deep)}" + join([for (arg in x.args); ", {shown(types, arg, deep)}"], "")
    return "{x.e}{x.op}<{t}>({shown(types, x.a, deep)}, {shown(types, x.b, deep)}{more})"
}

// the C-IR of unit `text` (named `t.c`) joined by ` ; `: each global's `name:type=value`, each
// function's returns, expression statements, case values and, with `decls`, its locals'
// `decl name=value`; `error: ` and the builder's error
def private consts_of(text : string; msvc : bool = false; decls : bool = false; deep : bool = false) : string {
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
                out |> push("{d.name}:{spelled(r.tu.types, d.t)}={shown(r.tu.types, d.init, deep)}")
            } elif (d.k == "func" && d.body != null) {
                statements(r.tu.types, d.body, decls, deep, out)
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

// the returns, expression statements, case values and, with `decls`, locals of `st` and under it
// into `out`
def private statements(types : array<CirType>; st : CirStmt?; decls, deep : bool; var out : array<string>) {
    return if (st == null)
    if (st.s == "return" || st.s == "expr") {
        out |> push("{st.s} {shown(types, st.e, deep)}")
    } elif (decls && st.s == "decl") {
        out |> push("decl {st.name}={shown(types, st.init, deep)}")
    } elif (st.s == "case") {
        out |> push(st.is_range ? "case {st.v} ... {st.hi}" : "case {st.v}")
    }
    for (kid in st.body) {
        statements(types, kid, decls, deep, out)
    }
    statements(types, st.body_s, decls, deep, out)
}

// `shown`'s left-leaning sum of `count` int literals `v`
def private sum_of(count : int; v : string) : string => repeat("binadd<int>(", count - 1) + "{v}<int>" + repeat(", {v}<int>)", count - 1)

let RECORD = "struct S \{ char c; int i; double d; int bits : 3; struct \{ int in; \}; \}; typedef struct \{ short s; long l; \} T; union U \{ char c; int i; \}; "

[test(description = "offsetof: Dumper A's node, the record (a typedef's resolved) and its direct field's index typed size_t, the byte offset the evaluator folds in an array size, under both dialects")]
def test_offsetof(t : T?) {
    t |> equal(consts_of(RECORD + "int a[__builtin_offsetof(struct S, d)]; unsigned long g = __builtin_offsetof(T, l); int f(void) \{ return __builtin_offsetof(union U, i); \}"),
               "a:int[8]=- ; g:unsigned long=offsetof<unsigned long>(struct T, 1) ; return IntegralCast<int>(offsetof<unsigned long>(union U, 1))")
    t |> equal(consts_of(RECORD + "char a[__builtin_offsetof(T, l) + 1]; unsigned long long g = __builtin_offsetof(struct S, i);", true),
               "a:char[5]=- ; g:unsigned long long=offsetof<unsigned long long>(struct S, 1)")
}

[test(description = "offsetof invalid C where clang rejects it: other than a complete record, no such member (clang's words at the builtin), a bit-field; a typeof naming no variable is the identifier's error (clang 22.1.8: probes p2/zz.c of the record offsetof-path-a3faa7c9-s1)")]
def test_offsetof_refusals(t : T?) {
    t |> equal(consts_of("unsigned long g = __builtin_offsetof(int, x);"), "error: t.c:1:19: an offsetof of other than a complete struct or union is invalid C, which clang rejects")
    t |> equal(consts_of("struct Z; unsigned long g = __builtin_offsetof(struct Z, x);"), "error: t.c:1:29: an offsetof of other than a complete struct or union is invalid C, which clang rejects")
    t |> equal(consts_of(RECORD + "unsigned long g = __builtin_offsetof(struct S, zz);"), "error: t.c:1:159: no member named 'zz' in 'S'")
    t |> equal(consts_of(RECORD + "unsigned long g = __builtin_offsetof(struct S, bits);"), "error: t.c:1:188: cannot compute offset of bit-field 'bits'")
    t |> equal(consts_of("struct S \{ int a; \}; unsigned long g = __builtin_offsetof(typeof(yy), a);"), "error: t.c:1:66: use of undeclared identifier 'yy'")
}

let PATHS = "struct P \{ char c; struct S s; int arr[4]; int g[2][3]; \}; enum \{ E2 = 2 \}; "

[test(description = "offsetof of a member path - a member's member, an array element, two indices, a member an anonymous member holds, an index an enumerator, a sum or a sizeof makes - is the size_t literal of clang's offset in decimal, folded in an array size, under both dialects (clang 22.1.8 native: probes/ok_paths.c of the record offsetof-path-a3faa7c9-s1)")]
def test_offsetof_paths(t : T?) {
    t |> equal(consts_of(RECORD + PATHS + "unsigned long g1 = __builtin_offsetof(struct P, s.d); unsigned long g2 = __builtin_offsetof(struct P, s.in); unsigned long g3 = __builtin_offsetof(struct S, in); unsigned long g4 = __builtin_offsetof(struct P, g[1][2]);"),
               "g1:unsigned long=16<unsigned long> ; g2:unsigned long=28<unsigned long> ; g3:unsigned long=20<unsigned long> ; g4:unsigned long=68<unsigned long>")
    t |> equal(consts_of(RECORD + PATHS + "int a[__builtin_offsetof(struct P, arr[1])]; int f(void) \{ return __builtin_offsetof(struct P, arr[E2 + sizeof(char)]); \}"),
               "a:int[36]=- ; return IntegralCast<int>(44<unsigned long>)")
    t |> equal(consts_of(RECORD + PATHS + "unsigned long long g = __builtin_offsetof(struct P, g[1]) + __builtin_offsetof(T, l);", true),
               "g:unsigned long long=binadd<unsigned long long>(60<unsigned long long>, offsetof<unsigned long long>(struct T, 1))")
}

[test(description = "offsetof of a member path with an index of a narrow or unsigned type: the index sign-extended from its own width, as clang's evaluator reads it, so a top bit set gives a negative offset wrapped in size_t - unsigned char 200 and 127, unsigned 0x80000000, msvc's 32-bit -1ul, a _Bool 1 bit wide (clang 22.1.8 native and msvc IR: converter/tests/fixtures/offsetof_index.c, queue row 249)")]
def test_offsetof_index_widths(t : T?) {
    t |> equal(consts_of(RECORD + PATHS + "unsigned long g1 = __builtin_offsetof(struct P, arr[(unsigned char)200]); unsigned long g2 = __builtin_offsetof(struct P, arr[(unsigned char)127]); unsigned long g3 = __builtin_offsetof(struct P, arr[0x80000000u]); unsigned long g4 = __builtin_offsetof(struct P, arr[(_Bool)1]);"),
               "g1:unsigned long=18446744073709551424<unsigned long> ; g2:unsigned long=540<unsigned long> ; g3:unsigned long=18446744065119617056<unsigned long> ; g4:unsigned long=28<unsigned long>")
    t |> equal(consts_of(RECORD + PATHS + "unsigned long long g = __builtin_offsetof(struct P, arr[-1ul]);", true), "g:unsigned long long=28<unsigned long long>")
}

[test(description = "offsetof of a member path where clang rejects a step is clang's error at clang's place: a member the record lacks at the builtin, the first or an inner one, an unnamed record spelled with its place, a member of a `double`, a bit-field and a member of other than a record at the member's name, an index of other than an array at its `]`; an index no integer constant expression gives is refused at the builtin, as Dumper A refuses it (clang 22.1.8: probes/e_*.c and p2/*.c of the record offsetof-path-a3faa7c9-s1)")]
def test_offsetof_path_errors(t : T?) {
    t |> equal(consts_of(RECORD + PATHS + "unsigned long g = __builtin_offsetof(struct P, s.zz);"), "error: t.c:1:235: no member named 'zz' in 'S'")
    t |> equal(consts_of(RECORD + "unsigned long g = __builtin_offsetof(struct S, zz.a);"), "error: t.c:1:159: no member named 'zz' in 'S'")
    t |> equal(consts_of(RECORD + "unsigned long g = __builtin_offsetof(struct S, d.x);"), "error: t.c:1:190: offsetof requires struct, union, or class type, 'double' invalid")
    t |> equal(consts_of("struct W \{ struct \{ int a; \} in; \}; unsigned long g = __builtin_offsetof(struct W, in.zz);"), "error: t.c:1:55: no member named 'zz' in 'struct (unnamed at t.c:1:12)'")
    t |> equal(consts_of("struct W \{ int k; union \{ int a; \} in; \}; unsigned long g = __builtin_offsetof(struct W, in.zz);"), "error: t.c:1:61: no member named 'zz' in 'union (unnamed at t.c:1:19)'")
    t |> equal(consts_of(RECORD + PATHS + "unsigned long g = __builtin_offsetof(struct P, s.bits);"), "error: t.c:1:266: cannot compute offset of bit-field 'bits'")
    t |> equal(consts_of(RECORD + PATHS + "unsigned long g = __builtin_offsetof(struct P, c.x);"), "error: t.c:1:266: offsetof requires struct, union, or class type, 'char' invalid")
    t |> equal(consts_of(RECORD + PATHS + "unsigned long g = __builtin_offsetof(struct P, s[1]);"), "error: t.c:1:267: offsetof requires array type, 'struct S' invalid")
    // queue row 249: Dumper A refuses an index clang's evaluator does not fold (converter/dumper_a.das:6863)
    t |> equal(consts_of(RECORD + PATHS + "int f(int i) \{ return __builtin_offsetof(struct P, arr[i]); \}"), "error: t.c:1:239: an offsetof of a member path whose index clang's evaluator does not fold (a run-time offset) is not typed yet, which Dumper A does not lower")
}

[test(description = "offsetof of a member path whose index clang's evaluator folds and no integer constant expression gives: a `const` integer object with a constant initializer, at file scope, a block's static or automatic one, of a wider or a narrower type, a member of a `const` struct object, an element of a `const` array - clang's offset, as Dumper A writes it (clang 22.1.8 native: p/i_*.c of the record row249-auditfix-bada99fd)")]
def test_offsetof_folded_index(t : T?) {
    t |> equal(consts_of(RECORD + PATHS + "static const int k = 2; unsigned long g = __builtin_offsetof(struct P, arr[k]);"),
               "t__k:int=2<int> ; g:unsigned long=40<unsigned long>")
    t |> equal(consts_of(RECORD + PATHS + "int f(void) \{ const int k = 3; static const char n = 1; return __builtin_offsetof(struct P, arr[k]) + __builtin_offsetof(struct P, arr[n]); \}"),
               "f_n:char=IntegralCast<char>(1<int>) ; return IntegralCast<int>(binadd<unsigned long>(44<unsigned long>, 36<unsigned long>))")
    t |> equal(consts_of(RECORD + PATHS + "static const long long k = 2; static const struct \{ int m; \} ks = \{ 1 \}; static const int ka[] = \{ 0, 3 \}; unsigned long g1 = __builtin_offsetof(struct P, arr[k]); unsigned long g2 = __builtin_offsetof(struct P, arr[ks.m]); unsigned long g3 = __builtin_offsetof(struct P, arr[ka[1]]);"),
               "t__k:long long=IntegralCast<long long>(2<int>) ; t__ks:struct =\{1<int>\} ; t__ka:int[2]=\{0<int>, 3<int>\} ; g1:unsigned long=40<unsigned long> ; g2:unsigned long=36<unsigned long> ; g3:unsigned long=44<unsigned long>")
}

[test(description = "offsetof of a member path whose index holds a comma whose left operand does not fold - a parameter's read, a call, an assignment, an increment - is refused at the builtin, as on main: clang's code runs a side effect there (native: f called, gz=5) and errs in a constant context, which the builder does not split yet (queue row 298; p/m_comma*.c, p/s_comma*.c of the record audit-row249-delta-a8a9a110)")]
def test_offsetof_comma_index(t : T?) {
    t |> equal(consts_of(RECORD + PATHS + "int f(int argc) \{ return __builtin_offsetof(struct P, arr[(argc, 2)]); \}"),
               "error: t.c:1:242: an offsetof of a member path whose index holds a comma operator the builder does not fold is not typed yet (queue row 298)")
    for (form in ["int g(void); int f(void) \{ return __builtin_offsetof(struct P, arr[(g(), 1)]); \}",
                  "int gz; int f(void) \{ return __builtin_offsetof(struct P, arr[(gz = 5, 2)]); \}",
                  "int gz; int f(void) \{ return __builtin_offsetof(struct P, arr[(gz++, 2)]); \}",
                  "int g(void); static unsigned long s = __builtin_offsetof(struct P, arr[(g(), 2)]);"]) {
        // queue row 298
        t |> success(find(consts_of(RECORD + PATHS + form), "whose index holds a comma operator the builder does not fold is not typed yet (queue row 298)") >= 0, form)
    }
}

[test(description = "offsetof of a member path whose index reads a `const` object the builder does not fold is refused at the builtin with queue row 300 named: a `const volatile` object, an `extern const` one the unit never defines, a `const` one with a run-time initializer, a `const` parameter (Dumper A refuses these), and two Dumper A folds - a `const` whose initializer reads another `const`, a `const` defined after the use, `extern` or tentative (native 24: p/m_chain.c, p/m_extern.c, p/m_tentative.c of the record audit-row249-delta-a8a9a110); a conditional choosing by a run-time value is refused as Dumper A refuses it (clang 22.1.8: a static initializer of each is not a compile-time constant, p/i_*.c of the record row249-auditfix-bada99fd; queue row 254)")]
def test_offsetof_unfolded_index(t : T?) {
    t |> equal(consts_of(RECORD + PATHS + "int f(void) \{ const int j = 2; const int k = j; return __builtin_offsetof(struct P, arr[k]); \}"),
               "error: t.c:1:272: an offsetof of a member path whose index reads a `const` object whose value the builder does not fold is not typed yet (queue row 300)")
    for (form in ["const volatile int k = 2; int f(void) \{ return __builtin_offsetof(struct P, arr[k]); \}",
                  "extern const int k; int f(void) \{ return __builtin_offsetof(struct P, arr[k]); \}",
                  "int f(int a) \{ const int k = a; return __builtin_offsetof(struct P, arr[k]); \}",
                  "int f(const int k) \{ return __builtin_offsetof(struct P, arr[k]); \}",
                  "extern const int k; int f(void) \{ return __builtin_offsetof(struct P, arr[k]); \} const int k = 2;",
                  "const int k; int f(void) \{ return __builtin_offsetof(struct P, arr[k]); \} const int k = 2;"]) {
        // queue row 300
        t |> success(find(consts_of(RECORD + PATHS + form), "whose index reads a `const` object whose value the builder does not fold is not typed yet (queue row 300)") >= 0, form)
    }
    // queue row 254: Dumper A refuses it
    t |> success(find(consts_of(RECORD + PATHS + "int f(int a) \{ return __builtin_offsetof(struct P, arr[a ? 2 : 1]); \}"), "whose index clang's evaluator does not fold (a run-time offset) is not typed yet, which Dumper A does not lower") >= 0)
}

[test(description = "a static whose `offsetof` member path's offset is 0 is a zero object: under `#pragma clang section bss` naming a startup table it is refused as Dumper A refuses it, where clang places it in that table and the native run crashes (p/s_bss.c of the record row249-auditfix-bada99fd)")]
def test_offsetof_zero_path_section(t : T?) {
    t |> equal(consts_of(RECORD + PATHS + "struct Z \{ struct S s; \};\n#pragma clang section bss=\".init_array\"\nunsigned long g = __builtin_offsetof(struct Z, s.c);"),
               "error: t.c:3:15: `g`: the section '.init_array' a `#pragma clang section` gives it, which acts outside the C-IR, is not typed yet")
}

[test(description = "offsetof of a record defined only after the use is invalid C, as clang rejects an incomplete type there: in an array size, a function body, and after a pointer declaration built the record early")]
def test_offsetof_defined_later(t : T?) {
    let later = "struct L \{ int a, b; \};"
    t |> equal(consts_of("int a[__builtin_offsetof(struct L, b)]; " + later), "error: t.c:1:7: an offsetof of a struct or union defined only after it is invalid C, which clang rejects")
    t |> equal(consts_of("int f(void) \{ return __builtin_offsetof(struct L, b); \} " + later), "error: t.c:1:22: an offsetof of a struct or union defined only after it is invalid C, which clang rejects")
    t |> equal(consts_of("struct L *lp; unsigned long g = __builtin_offsetof(struct L, b); " + later), "error: t.c:1:33: an offsetof of a struct or union defined only after it is invalid C, which clang rejects")
    t |> equal(consts_of("struct L *lp; " + later + " unsigned long g = __builtin_offsetof(struct L, b);"), "lp:struct L*=- ; g:unsigned long=offsetof<unsigned long>(struct L, 1)")
}

[test(description = "__builtin_types_compatible_p: the int literal of clang's answer, the types' own qualifiers dropped, an enum compatible with its integer type but not with another enum, an array of unknown size with a sized one, typedefs and typeof resolved; a function type with no parameter refused")]
def test_types_compatible(t : T?) {
    let enums = "enum E \{ e0 \}; enum F \{ f0 \}; typedef float F1; typedef float F2; int i; double d; "
    t |> equal(consts_of(enums + "int g[__builtin_types_compatible_p(int, const int) + __builtin_types_compatible_p(enum E, unsigned int) + __builtin_types_compatible_p(int[5], int[]) + __builtin_types_compatible_p(F1, F2) + __builtin_types_compatible_p(typeof(i), int)];"),
               "i:int=- ; d:double=- ; g:int[5]=-")
    t |> equal(consts_of(enums + "int f(void) \{ return __builtin_types_compatible_p(int, long) + __builtin_types_compatible_p(enum E, enum F) + __builtin_types_compatible_p(char *, const char *) + __builtin_types_compatible_p(char, signed char) + __builtin_types_compatible_p(typeof(i), typeof(d)); \}"),
               "i:int=- ; d:double=- ; return {sum_of(5, "0")}")
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(long double, double); \}", true), "return 0<int>")
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(int (*)(), int (*)(void)); \}"),
               "error: t.c:1:22: a type trait over a function type with no parameter is not typed yet (whether it has a prototype is not in its type)")
}

[test(description = "_Alignof and __alignof__: Dumper A's alignof_v typed size_t with the type's alignment and the operand's type; an expression's type; linux's long double 8 under both, as the -mlong-double-64 native build prints (clang 22.1.8 native: record row367-fce86e7d probes p01_galign_type.c, p03_c11_alignof.c); a function's own aligned(N) for GNU")]
def test_alignof(t : T?) {
    t |> equal(consts_of("struct S \{ char c; double d; \}; int a[_Alignof(struct S)]; int f(double x) \{ return _Alignof(int) + __alignof__(char[3]) + _Alignof(x + 1) + __alignof__(x); \}"),
               "a:int[8]=- ; return IntegralCast<int>(binadd<unsigned long>(binadd<unsigned long>(binadd<unsigned long>(alignof_v<unsigned long>=4:int, alignof_v<unsigned long>=1:char[3]), alignof_v<unsigned long>=8:double), alignof_v<unsigned long>=8:double))")
    t |> equal(consts_of("unsigned long g = __alignof__(long double);"), "g:unsigned long=alignof_v<unsigned long>=8:long double")
    t |> equal(consts_of("unsigned long g = _Alignof(long double);"), "g:unsigned long=alignof_v<unsigned long>=8:long double")
    t |> equal(consts_of("unsigned long long g = _Alignof(long double[2]);", true), "g:unsigned long long=alignof_v<unsigned long long>=8:long double[2]")
    t |> equal(consts_of("void h(void) __attribute__((aligned(256))); __attribute__((aligned(64))) void h(void); unsigned long g = __alignof__(h);"),
               "g:unsigned long=alignof_v<unsigned long>=256:func")
}

[test(description = "alignments refused: a type without one, a member, a typedef or an expression in a unit that spells aligned, a function with no aligned(N) or under _Alignof")]
def test_alignof_refusals(t : T?) {
    t |> equal(consts_of("unsigned long g = __alignof__(void);"), "error: t.c:1:19: an alignment of a type without one is not typed yet")
    t |> equal(consts_of("extern int e[]; unsigned long g = __alignof__(e);"), "error: t.c:1:35: an alignment of a type without one is not typed yet")
    t |> equal(consts_of("struct S \{ int i; \} s; unsigned long g = __alignof__(s.i);"),
               "error: t.c:1:42: an alignment of a member, or of an expression in a unit that spells `aligned` or `_Alignas` is not typed yet")
    t |> equal(consts_of("typedef int A __attribute__((aligned(16))); unsigned long g = _Alignof(A);"),
               "error: t.c:1:63: an alignment of a type a typedef or `typeof` names in a unit that spells `aligned` or `_Alignas` is not typed yet")
    t |> equal(consts_of("int v __attribute__((aligned(16))); int w; unsigned long g = _Alignof(w);"),
               "error: t.c:1:62: an alignment of a member, or of an expression in a unit that spells `aligned` or `_Alignas` is not typed yet")
    t |> equal(consts_of("void h(void); unsigned long g = __alignof__(h);"),
               "error: t.c:1:33: an alignment of a function other than GNU's of one an `aligned(N)` attribute aligns is not typed yet")
    t |> equal(consts_of("void h(void) __attribute__((aligned(16))); void (__attribute__((aligned(512))) h)(void); unsigned long g = __alignof__(h);"),
               "error: t.c:1:108: an alignment of a function other than GNU's of one an `aligned(N)` attribute aligns is not typed yet")
    t |> equal(consts_of("void h(void) __attribute__((aligned(16))); unsigned long g = _Alignof(h);"),
               "error: t.c:1:62: an alignment of a function other than GNU's of one an `aligned(N)` attribute aligns is not typed yet")
}

[test(description = "__builtin_constant_p: the int literal of the pinned clang's answer - 1 for what its evaluator folds (overflow, a shift past the width, a NaN, a string literal, a null or integer pointer, a short-circuited variable), 0 for a variable read, an effect, a call, a division by zero, an address, an aggregate; the argument never written")]
def test_constant_p(t : T?) {
    let unit = "int g; int arr[4]; struct P \{ int a; \} ps; int f(void); "
    let globals = "g:int=- ; arr:int[4]=- ; ps:struct P=- ; "
    let folds = ["1 && 2", "0 && g", "1 || g", "2147483647 + 1", "1 << 40", "-1 << 2", "1 ? 2 : g", "(int)2.5", "(_Bool)0.5", "sizeof g"]
    t |> equal(consts_of(unit + "int h(void) \{ return " + join([for (e in folds); "__builtin_constant_p({e})"], " + ") + "; \}"), globals + "return {sum_of(length(folds), "1")}")
    t |> equal(consts_of(unit + "int h(void) \{ return __builtin_constant_p(0.0 / 0.0) + __builtin_constant_p(\"hi\") + __builtin_constant_p(\"hi\"[1]) + __builtin_constant_p((void *)0) + __builtin_constant_p((int *)4); \}"),
               globals + "return {sum_of(5, "1")}")
    t |> equal(consts_of(unit + "int h(int x) \{ return __builtin_constant_p(g) + __builtin_constant_p(x++) + __builtin_constant_p(g * 0) + __builtin_constant_p(f()) + __builtin_constant_p(1 / 0) + __builtin_constant_p(&g) + __builtin_constant_p(arr) + __builtin_constant_p(ps) + __builtin_constant_p(f) + __builtin_constant_p(g ? 1 : 1) + __builtin_constant_p(arr[1]) + __builtin_constant_p(g = 1) + __builtin_constant_p((long)&g); \}"),
               globals + "return {sum_of(13, "0")}")
}

[test(description = "__builtin_constant_p refused where the -O0 answer is the code generator's (a comma, a nested call) or the evaluator's alone (a const object), invalid C with other than one argument")]
def test_constant_p_refusals(t : T?) {
    t |> equal(consts_of("const int c = 3; int h(void) \{ return __builtin_constant_p(c); \}"),
               "error: t.c:1:39: a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot is not typed yet")
    t |> equal(consts_of("int h(int x) \{ return __builtin_constant_p((x, 1)); \}"),
               "error: t.c:1:23: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int h(int x) \{ return __builtin_constant_p(__builtin_constant_p(x)); \}"),
               "error: t.c:1:23: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int h(void) \{ return __builtin_constant_p(\"hi\"[7]); \}"),
               "error: t.c:1:22: a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot is not typed yet")
    t |> equal(consts_of("int h(void) \{ return __builtin_constant_p(\"hi\" + 1); \}"),
               "error: t.c:1:22: a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot is not typed yet")
    t |> equal(consts_of("int h(void) \{ return __builtin_constant_p(1, 2); \}"),
               "error: t.c:1:22: a `__builtin_constant_p` call of other than one argument is invalid C, which clang rejects")
    t |> equal(consts_of("long l; int h(void) \{ return __builtin_constant_p((long)&l); \}", true),
               "error: t.c:1:30: a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot is not typed yet")
}

[test(description = "a declaration of __builtin_constant_p as a function, or as a file-scope object, is invalid C as clang rejects it; a parameter or a block's object of that name is bound, and a call through it is an ordinary call")]
def test_constant_p_redeclared(t : T?) {
    t |> equal(consts_of("int __builtin_constant_p(int); int f(void) \{ return __builtin_constant_p(1); \}"), "error: t.c:1:5: a declaration of `__builtin_constant_p` as a function or a file-scope object is invalid C, which clang rejects")
    t |> equal(consts_of("void g(void) \{ int __builtin_constant_p(int); \}"), "error: t.c:1:20: a declaration of `__builtin_constant_p` as a function or a file-scope object is invalid C, which clang rejects")
    t |> equal(consts_of("int __builtin_constant_p(int x) \{ return x; \}"), "error: t.c:1:5: a declaration of `__builtin_constant_p` as a function or a file-scope object is invalid C, which clang rejects")
    t |> equal(consts_of("int __builtin_constant_p;"), "error: t.c:1:5: a declaration of `__builtin_constant_p` as a function or a file-scope object is invalid C, which clang rejects")
    t |> equal(consts_of("void g(void) \{ extern int __builtin_constant_p; \}"), "error: t.c:1:27: a declaration of `__builtin_constant_p` as a function or a file-scope object is invalid C, which clang rejects")
    t |> equal(consts_of("int f(int (*__builtin_constant_p)(int)) \{ return __builtin_constant_p(1); \}"), "return call<int>(-, -)")
    t |> equal(consts_of("int g(void) \{ int __builtin_constant_p = 1; return __builtin_constant_p; \}"), "return LValueToRValue<int>(__builtin_constant_p)")
}

[test(description = "integer constant expressions: LLONG_MIN / -1 wraps and % -1 is 0 with no trap, as clang folds them, another dividend's / -1 its negation; a shift count past the width is the width less one and one below 0 shifts the other way, as clang's evaluator gives them (clang 22.1.8: probes d1d/ar1.c, ar2.c, sh2.c)")]
def test_constant_edges(t : T?) {
    t |> equal(consts_of("_Static_assert((-9223372036854775807L - 1) / -1 < 0, \"w\"); _Static_assert((-9223372036854775807L - 1) % -1 == 0, \"r\"); int a[(-2147483647 - 1) / -1 < 0];"), "a:int[1]=-")
    t |> equal(consts_of("int a[1 << 40];"), "error: t.c:1:7: 'a' declared as an array with a negative size")
    t |> equal(consts_of("int a[4 >> -1];"), "a:int[8]=-")
    t |> equal(consts_of("int a[10 / -1 + 12]; int b[10 % -1 + 3];"), "a:int[2]=- ; b:int[3]=-")
}

[test(description = "a case value is clang's, as Dumper A writes it: a narrowing cast, an int overflow GNU-folded, a literal past 63 bits, unsigned 64-bit arithmetic and an unsigned 64-bit shift")]
def test_case_values(t : T?) {
    t |> equal(consts_of("void g(int x) \{ switch (x) \{ case (char)200: case 1 < 2: case sizeof(int): case 1 ? 5 : 6: ; \} \}"), "case 200 ; case 1 ; case 4 ; case 5")
    t |> equal(consts_of("void g(int x) \{ switch (x) \{ case (signed char)255: ; \} \}"), "case -1")
    t |> equal(consts_of("void g(int x) \{ switch (x) \{ case 1 << 31: ; \} \}"), "case -2147483648")
    t |> equal(consts_of("void g(int x) \{ switch (x) \{ case (int)0xffffffffffffffffu: ; \} \}"), "case -1")
    t |> equal(consts_of("void g(unsigned long x) \{ switch (x) \{ case 9223372036854775808u: ; \} \}"), "case -9223372036854775808")
    t |> equal(consts_of("void g(unsigned long x) \{ switch (x) \{ case 0xffffffffffffffffu >> 60: ; \} \}"), "case 15")
}

[test(description = "a static object's initializer: an arithmetic constant, an address constant - an object, a member, an element, a string literal, a function, a pointer step, a file-scope compound literal, an address as a pointer-wide integer - taken")]
def test_static_constants(t : T?) {
    let unit = "struct S \{ int a, b; \} s; int arr[4]; int g; int f(void); "
    t |> equal(consts_of(unit + "int *p1 = &s.b; int *p2 = &arr[2]; int *p3 = arr + 1; char *p4 = \"ab\"; int (*p5)(void) = f; double d = 1.0 / 3; long l = (long)&g; struct S *p6 = &(struct S)\{1, 2\}; int n = 0 && g;"),
               "s:struct S=- ; arr:int[4]=- ; g:int=- ; p1:int*=unaddr<int*>(member<int>(-, -), -) ; p2:int*=unaddr<int*>(index<int>(-, -), -) ; p3:int*=binadd<int*>(ArrayToPointerDecay<int*>(arr), 1<int>) ; p4:char*=ArrayToPointerDecay<char*>(str_lit<char[3]>(-, -)) ; p5:func*=FunctionToPointerDecay<func*>(f) ; d:double=bindiv<double>(0x1p+0<double>, IntegralToFloating<double>(3<int>)) ; l:long=PointerToIntegral<long>(unaddr<int*>(g, -)) ; p6:struct S*=unaddr<struct S*>(compound_lit<struct S>(-, -), -) ; n:int=binland<int>(0<int>, LValueToRValue<int>(g))")
    t |> equal(consts_of("int f(void) \{ static int k; static int *p = &k; static const char *q = \"xy\" + 1; return 0; \}"), "f_k:int=- ; f_p:int*=unaddr<int*>(f_k, -) ; f_q:char*=NoOp<char*>(binadd<char*>(ArrayToPointerDecay<char*>(str_lit<char[3]>(-, -)), 1<int>)) ; return 0<int>")
}

[test(description = "a static object's initializer that is no constant is clang's error at the part clang names (an operator at its token, a call at its callee, a cast that changes the type at its parenthesis, a parenthesis or a list looked through) - a variable read, a call, a division by zero, an automatic object's address; refused where clang's evaluator decides - a const object, an address narrowed, a block's compound literal")]
def test_static_refusals(t : T?) {
    t |> equal(consts_of("int g; int h = g;"), "error: t.c:1:16: initializer element is not a compile-time constant")
    t |> equal(consts_of("int f(void); int h = f();"), "error: t.c:1:22: initializer element is not a compile-time constant")
    t |> equal(consts_of("int h = 1 / 0;"), "error: t.c:1:11: initializer element is not a compile-time constant")
    t |> equal(consts_of("void f(int x) \{ static int *p = &x; \}"), "error: t.c:1:33: initializer element is not a compile-time constant")
    t |> equal(consts_of("void f(x) int x; \{ static int *p = &x; \}"), "error: t.c:1:36: initializer element is not a compile-time constant")
    t |> equal(consts_of("void f(void) \{ int y; static int *q = &y; \}"), "error: t.c:1:39: initializer element is not a compile-time constant")
    // probe: each row's text through clang 22 -fsyntax-only, the column clang's caret names
    t |> equal(consts_of("int t(int); int y = 1 + t(1);"), "error: t.c:1:23: initializer element is not a compile-time constant")
    t |> equal(consts_of("int x; int y = x + 1;"), "error: t.c:1:18: initializer element is not a compile-time constant")
    t |> equal(consts_of("int a, b; long y = (long)(&a - &b);"), "error: t.c:1:30: initializer element is not a compile-time constant")
    t |> equal(consts_of("int t(int); int y[2] = \{1, 2 + t(1)\};"), "error: t.c:1:30: initializer element is not a compile-time constant")
    t |> equal(consts_of("int t(int); void f(void) \{ static int y = t(1); \}"), "error: t.c:1:43: initializer element is not a compile-time constant")
    t |> equal(consts_of("int x; void f(void) \{ static int y = 2 * x + 1; \}"), "error: t.c:1:44: initializer element is not a compile-time constant")
    t |> equal(consts_of("int x; struct S \{ int a, b; \} s = \{1, (x)\};"), "error: t.c:1:40: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int h = -g;"), "error: t.c:1:16: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int h = g++;"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int h = (g = 1);"), "error: t.c:1:19: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int h = (1, g);"), "error: t.c:1:18: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; long h = (long)g;"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int h = (int)g;"), "error: t.c:1:21: initializer element is not a compile-time constant")
    t |> equal(consts_of("int *q; void *v = (void *)q;"), "error: t.c:1:19: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int h = g ? 1 : 2;"), "error: t.c:1:16: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g[2]; int h = g[1];"), "error: t.c:1:19: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int h = (g);"), "error: t.c:1:17: initializer element is not a compile-time constant")
    // probe: clang 22 names a conversion that changes the type at the start of the expression it converts
    t |> equal(consts_of("int g; long x = g + 1;"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; char x = g + 1;"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; double x = g * 2;"), "error: t.c:1:19: initializer element is not a compile-time constant")
    t |> equal(consts_of("double g; int x = g * 2;"), "error: t.c:1:19: initializer element is not a compile-time constant")
    t |> equal(consts_of("long g; int x = 1 + g;"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int x = sizeof(g) + g;"), "error: t.c:1:16: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; unsigned x = g + 1;"), "error: t.c:1:21: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; _Bool x = g + 1;"), "error: t.c:1:18: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; long x = 1L + g;"), "error: t.c:1:20: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; long x[2] = \{ 0, g + 1 \};"), "error: t.c:1:25: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; struct S \{ long m; \} x = \{ g + 1 \};"), "error: t.c:1:35: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; struct S \{ long m; \} x = \{ .m = g + 1 \};"), "error: t.c:1:40: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; long x = (long)(g + 1);"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; long x = (unsigned)(g + 1);"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; int x = (int)(g + 1);"), "error: t.c:1:24: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; long x = (g);"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("int g; long x = g ? 1 : 2;"), "error: t.c:1:17: initializer element is not a compile-time constant")
    t |> equal(consts_of("void f(void) \{ int y; static long z = y + 1; \}"), "error: t.c:1:39: initializer element is not a compile-time constant")
    t |> equal(consts_of("const int c = 1; int h = c;"),
               "error: t.c:1:26: a static object's initializer whose constancy clang's evaluator decides and the builder cannot is not typed yet")
    t |> equal(consts_of("int g; int h = (int)&g;"),
               "error: t.c:1:16: a static object's initializer whose constancy clang's evaluator decides and the builder cannot is not typed yet")
    t |> equal(consts_of("void f(void) \{ static int *p = (int[])\{1\}; \}"),
               "error: t.c:1:32: a static object's initializer whose constancy clang's evaluator decides and the builder cannot is not typed yet")
}

[test(description = "__builtin_constant_p of a string literal's element 0 is 1, through a cast and a folded index too, as clang's evaluator takes a string literal at offset 0; element 1 is an address, 0")]
def test_constant_p_first_character(t : T?) {
    t |> equal(consts_of("int h(void) \{ return __builtin_constant_p(&\"abc\"[0]) + __builtin_constant_p((const char *)&\"abc\"[0]) + __builtin_constant_p(&\"abc\"[2 - 2]); \}"), "return binadd<int>(binadd<int>(1<int>, 1<int>), 1<int>)")
    t |> equal(consts_of("int h(void) \{ return __builtin_constant_p(&\"abc\"[1]); \}"), "return 0<int>")
    t |> equal(consts_of("char *p = &\"abc\"[0]; char *q = &\"abc\"[1];"), "p:char*=unaddr<char*>(index<char>(-, -), -) ; q:char*=unaddr<char*>(index<char>(-, -), -)")
}

[test(description = "__builtin_types_compatible_p drops an array's element qualifiers at every level, as clang does for GCC; a pointer to a qualified array keeps them")]
def test_types_compatible_arrays(t : T?) {
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(const int[3], int[3]) + __builtin_types_compatible_p(volatile char[2][3], char[2][3]) + __builtin_types_compatible_p(const volatile int[2][2], int[2][2]); \}"), "return binadd<int>(binadd<int>(1<int>, 1<int>), 1<int>)")
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(int (*)[3], const int (*)[3]); \}"), "return 0<int>")
}

[test(description = "_Alignof and __alignof__ of a record or an array of records holding linux's long double: the layout's 8, its double twin's (clang 22.1.8 -mlong-double-64 native: record row367-fce86e7d probes p07_struct.c, p07b_struct_c11.c)")]
def test_alignof_long_double_records(t : T?) {
    t |> equal(consts_of("struct LD \{ char c; long double x; \}; int a[_Alignof(struct LD)]; typedef struct \{ long double x; \} TLD; TLD arr[2]; int b[__alignof__(arr)];"), "a:int[8]=- ; arr:struct TLD[2]=- ; b:int[8]=-")
}

[test(description = "GNU __alignof__ of a function is refused in a definition that spells aligned before the operand, where a block's redeclaration can give clang another answer")]
def test_function_alignment_block(t : T?) {
    t |> equal(consts_of("int fa(void) __attribute__((aligned(8))); int use(void) \{ int fa(void) __attribute__((aligned(32))); return __alignof__(fa); \}"), "error: t.c:1:109: an alignment of a function other than GNU's of one an `aligned(N)` attribute aligns is not typed yet")
    t |> equal(consts_of("int fa(void) __attribute__((aligned(8))); int use(void) \{ return __alignof__(fa); \}"), "return IntegralCast<int>(alignof_v<unsigned long>=8:func)")
}

[test(description = "the address of a thread-local object is no address constant: invalid C in a static object's initializer, file-scope or block-scope, _Thread_local or __thread")]
def test_thread_local_address(t : T?) {
    t |> equal(consts_of("_Thread_local int tl; int *ptl = &tl;"), "error: t.c:1:34: initializer element is not a compile-time constant")
    t |> equal(consts_of("__thread int t2; int *p2 = &t2;"), "error: t.c:1:28: initializer element is not a compile-time constant")
    t |> equal(consts_of("void f(void) \{ static _Thread_local int t; static int *p = &t; \}"), "error: t.c:1:60: initializer element is not a compile-time constant")
}

[test(description = "an automatic object is told by the reference's own identifier, not by its C-IR name: a parameter spelled as a file static's C-IR name leaves the static's address a constant")]
def test_automatic_by_reference(t : T?) {
    t |> equal(consts_of("static int x; int f(int t__x) \{ static int *p = &x; return *p + t__x; \}"), "t__x:int=- ; f_p:int*=unaddr<int*>(t__x, -) ; return binadd<int>(LValueToRValue<int>(underef<int>(LValueToRValue<int*>(f_p), -)), LValueToRValue<int>(t__x))")
    t |> equal(consts_of("static int x; int f(int t__x) \{ static int *p = &t__x; return *p; \}"), "error: t.c:1:49: initializer element is not a compile-time constant")
}

[test(description = "typeof of a bit-field is invalid C, through -> too")]
def test_typeof_bitfield(t : T?) {
    t |> equal(consts_of("struct BF \{ int f : 3; \} bs; typeof(bs.f) t7;"), "error: t.c:1:37: typeof of a bit-field is invalid C, which clang rejects")
    t |> equal(consts_of("struct BF \{ int f : 3; \} *bp; typeof(bp->f) t8;"), "error: t.c:1:38: typeof of a bit-field is invalid C, which clang rejects")
    t |> equal(consts_of("struct BF \{ int f : 3; int g; \} bs; typeof(bs.g) t9;"), "bs:struct BF=- ; t9:int=-")
}

[test(description = "case values are compared in the switch's promoted type, as clang converts them, while the C-IR keeps the label's value; a nested switch's type ends with it; a case outside a switch is invalid C")]
def test_case_conversion(t : T?) {
    t |> equal(consts_of("int f(int c) \{ switch (c) \{ case 0: return 1; case 4294967296L: return 2; \} return 0; \}"), "error: t.c:1:52: a duplicate case value is invalid C, which clang rejects")
    t |> equal(consts_of("int f(long c) \{ switch (c) \{ case 0: return 1; case 4294967296L: return 2; \} return 0; \}"), "case 0 ; return 1<int> ; case 4294967296 ; return 2<int> ; return 0<int>")
    t |> equal(consts_of("int f(int c) \{ switch (c) \{ case 0: switch ((long)c) \{ case 4294967296L: ; \} case 4294967296L: ; \} return 0; \}"), "error: t.c:1:83: a duplicate case value is invalid C, which clang rejects")
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 1: ; \} case 2: ; \}"), "error: t.c:1:42: a case label outside a switch is invalid C, which clang rejects")
}

[test(description = "__builtin_types_compatible_p: a function type with no parameter is refused in either operand alone, and inside an array's element, a function's result or a function's parameter; an operand naming no variable is the identifier's error")]
def test_types_compatible_unprototyped(t : T?) {
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(int (*)(void), int); \}"), "error: t.c:1:22: a type trait over a function type with no parameter is not typed yet (whether it has a prototype is not in its type)")
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(int, int (*)(void)); \}"), "error: t.c:1:22: a type trait over a function type with no parameter is not typed yet (whether it has a prototype is not in its type)")
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(int (*[2])(), int); \}"), "error: t.c:1:22: a type trait over a function type with no parameter is not typed yet (whether it has a prototype is not in its type)")
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(int (*(*)(int))(), int); \}"), "error: t.c:1:22: a type trait over a function type with no parameter is not typed yet (whether it has a prototype is not in its type)")
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(void (*)(int (*)()), int); \}"), "error: t.c:1:22: a type trait over a function type with no parameter is not typed yet (whether it has a prototype is not in its type)")
    t |> equal(consts_of("int f(void) \{ return __builtin_types_compatible_p(int, typeof(yy)); \}"), "error: t.c:1:63: use of undeclared identifier 'yy'")
}

[test(description = "alignments: an array of linux's long double (8 under both, as the -mlong-double-64 native build prints: record row367-fce86e7d probes p05_array_gnu.c, p05b_array_c11.c); the __aligned__ and _Alignas spellings and a typeof alias in a unit that spells them refused; a function type refused; a function's aligned(N) spelled __aligned__, two declarators of it refused, a definition holding the use refused whatever item follows; __alignof__ of a function folds in an array size; an operand naming no variable is the identifier's error")]
def test_alignof_arms(t : T?) {
    t |> equal(consts_of("unsigned long g = _Alignof(long double[2]);"), "g:unsigned long=alignof_v<unsigned long>=8:long double[2]")
    t |> equal(consts_of("unsigned long g = __alignof__(long double[2]);"), "g:unsigned long=alignof_v<unsigned long>=8:long double[2]")
    t |> equal(consts_of("int v __attribute__((__aligned__(16))); int w; unsigned long g = _Alignof(w);"), "error: t.c:1:66: an alignment of a member, or of an expression in a unit that spells `aligned` or `_Alignas` is not typed yet")
    t |> equal(consts_of("typedef int A; unsigned long g = _Alignof(A); struct S \{ _Alignas(8) int x; \};"), "error: t.c:1:34: an alignment of a type a typedef or `typeof` names in a unit that spells `aligned` or `_Alignas` is not typed yet")
    t |> equal(consts_of("struct __attribute__((aligned(16))) A16 \{ char c; \}; int z; unsigned long g = _Alignof(typeof(z));"), "error: t.c:1:79: an alignment of a type a typedef or `typeof` names in a unit that spells `aligned` or `_Alignas` is not typed yet")
    t |> equal(consts_of("struct __attribute__((aligned(16))) A16 \{ char c; \}; unsigned long g = _Alignof(typeof(int));"), "error: t.c:1:72: an alignment of a type a typedef or `typeof` names in a unit that spells `aligned` or `_Alignas` is not typed yet")
    t |> equal(consts_of("unsigned long g = __alignof__(int(void));"), "error: t.c:1:19: an alignment of a type without one is not typed yet")
    t |> equal(consts_of("int (*fp)(void); unsigned long g = __alignof__(*fp);"), "error: t.c:1:36: an alignment of a type without one is not typed yet")
    t |> equal(consts_of("unsigned long g = _Alignof(int(void));"), "error: t.c:1:19: an alignment of a type without one is not typed yet")
    t |> equal(consts_of("void h(void) __attribute__((aligned(16))), h(void); unsigned long g = __alignof__(h);"), "error: t.c:1:71: an alignment of a function other than GNU's of one an `aligned(N)` attribute aligns is not typed yet")
    t |> equal(consts_of("int fa(void) __attribute__((aligned(8))); int use(void) \{ int fa(void) __attribute__((aligned(32))); return __alignof__(fa); \} int z;"), "error: t.c:1:109: an alignment of a function other than GNU's of one an `aligned(N)` attribute aligns is not typed yet")
    t |> equal(consts_of("void h(void) __attribute__((__aligned__(32))); unsigned long g = __alignof__(h);"), "g:unsigned long=alignof_v<unsigned long>=32:func")
    t |> equal(consts_of("unsigned long g = _Alignof(typeof(yy));"), "error: t.c:1:35: use of undeclared identifier 'yy'")
    t |> equal(consts_of("unsigned long g = __alignof__(yy);"), "error: t.c:1:31: use of undeclared identifier 'yy'")
    t |> equal(consts_of("void h(void) __attribute__((aligned(64))); int a[__alignof__(h)];"), "a:int[64]=-")
}

[test(description = "__builtin_constant_p is refused over a comma, another such call, a compound literal or a statement expression wherever the argument holds it - a call's argument or callee, a member's base, a cast, a unary operator, sizeof, a binary operand, a conditional; invalid C with no argument; GNU ?: without a middle and a name no variable binds are refused before any answer")]
def test_constant_p_argument_walk(t : T?) {
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(1 ?: 2); \}"), "error: t.c:1:43: GNU's ?: with no middle operand is not typed yet")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(); \}"), "error: t.c:1:22: a `__builtin_constant_p` call of other than one argument is invalid C, which clang rejects")
    t |> equal(consts_of("int k(int); int f(int x) \{ return __builtin_constant_p(0 && k((x, 1))); \}"), "error: t.c:1:35: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int k(int); int f(int x) \{ return __builtin_constant_p(0 && (x, k)(1)); \}"), "error: t.c:1:35: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("struct P \{ int a; \} s; int f(int x) \{ return __builtin_constant_p(0 && (x, s).a); \}"), "error: t.c:1:46: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(int x) \{ return __builtin_constant_p(0 && (long)(x, 1)); \}"), "error: t.c:1:23: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(int x) \{ return __builtin_constant_p(0 && -(x, 1)); \}"), "error: t.c:1:23: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(int x) \{ return __builtin_constant_p(sizeof((x, 1))); \}"), "error: t.c:1:23: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(int x) \{ return __builtin_constant_p(1 + __builtin_constant_p(x)); \}"), "error: t.c:1:23: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(int x) \{ return __builtin_constant_p(0 && (1 ? (x, 1) : 2)); \}"), "error: t.c:1:23: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p((int)\{1\}); \}"), "error: t.c:1:22: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p((\{ 1; \})); \}"), "error: t.c:1:22: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(0 && (int)\{1\}); \}"), "error: t.c:1:22: a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression is not typed yet (the -O0 answer is the code generator's)")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(yy); \}"), "error: t.c:1:43: use of undeclared identifier 'yy'")
}

[test(description = "__builtin_constant_p's verdict in each arm of the walk: an enum value, a conditional's false arm, a failing operand under each cast kind, every increment and decrement, the unary operators, && and || after a non-deciding left operand, member, index and dereference reads over a failing base, a member chain, an element's address over a failing index; refused where the evaluator alone answers - a const array's element, a builtin's call, a float out of range, an address compared, a divisor or a shift count the builder cannot fold")]
def test_constant_p_verdicts(t : T?) {
    t |> equal(consts_of("const int ca[2] = \{1, 2\}; int f(void) \{ return __builtin_constant_p(ca[1]); \}"), "error: t.c:1:48: a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot is not typed yet")
    t |> equal(consts_of("enum E \{ e0, e1 \}; int f(void) \{ return __builtin_constant_p((enum E)1); \}"), "return 1<int>")
    t |> equal(consts_of("int g; int f(void) \{ return __builtin_constant_p(0 ? g : 2); \}"), "g:int=- ; return 1<int>")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(__builtin_expect(1, 1)); \}"), "return 1<int>")
    t |> equal(consts_of("int g; int f(void) \{ return __builtin_constant_p((int *)g); \}"), "g:int=- ; return 0<int>")
    t |> equal(consts_of("int *ip; int f(void) \{ return __builtin_constant_p((long)ip); \}"), "ip:int*=- ; return 0<int>")
    t |> equal(consts_of("double d; int f(void) \{ return __builtin_constant_p((int)d); \}"), "d:double=- ; return 0<int>")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p((int)1e30); \}"), "error: t.c:1:22: a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot is not typed yet")
    t |> equal(consts_of("int g; int f(void) \{ return __builtin_constant_p((char)g); \}"), "g:int=- ; return 0<int>")
    t |> equal(consts_of("int *ip; int f(void) \{ return __builtin_constant_p((_Bool)ip); \}"), "ip:int*=- ; return 0<int>")
    t |> equal(consts_of("int f(int x) \{ return __builtin_constant_p(++x) + __builtin_constant_p(--x) + __builtin_constant_p(x--); \}"), "return binadd<int>(binadd<int>(0<int>, 0<int>), 0<int>)")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(+1) + __builtin_constant_p(~1) + __builtin_constant_p(!1); \}"), "return binadd<int>(binadd<int>(1<int>, 1<int>), 1<int>)")
    t |> equal(consts_of("int g; int f(void) \{ return __builtin_constant_p(-g); \}"), "g:int=- ; return 0<int>")
    t |> equal(consts_of("int g; int f(void) \{ return __builtin_constant_p(1 && g) + __builtin_constant_p(0 || g) + __builtin_constant_p(g && g); \}"), "g:int=- ; return binadd<int>(binadd<int>(0<int>, 0<int>), 0<int>)")
    t |> equal(consts_of("int g; int f(void) \{ return __builtin_constant_p(&g == 0); \}"), "error: t.c:1:29: a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot is not typed yet")
    t |> equal(consts_of("int f(int x) \{ return __builtin_constant_p(&x == 0); \}"), "error: t.c:1:23: a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot is not typed yet")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(1 / (1 << 40)); \}"), "return 1<int>")
    // the native run's answers (probes ctl2/cp1.c, cp2.c)
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(1 << -1) + __builtin_constant_p(1u << -1) + __builtin_constant_p(-8 >> -1); \}"), "return binadd<int>(binadd<int>(1<int>, 1<int>), 1<int>)")
    t |> equal(consts_of("int f(void) \{ return __builtin_constant_p(1 / 0) + __builtin_constant_p(2147483647 + 1) + __builtin_constant_p(1 << 40); \}"), "return binadd<int>(binadd<int>(0<int>, 1<int>), 1<int>)")
    t |> equal(consts_of("int g; int f(int n) \{ return __builtin_constant_p(n) + __builtin_constant_p(\"ab\") + __builtin_constant_p(&g) + __builtin_constant_p(n << -1); \}"), "g:int=- ; return binadd<int>(binadd<int>(binadd<int>(0<int>, 1<int>), 0<int>), 0<int>)")
    t |> equal(consts_of("int f(int n) \{ return __builtin_constant_p(__builtin_expect(1, n)) + __builtin_constant_p(__builtin_expect(n, 1)); \}"), "return binadd<int>(1<int>, 0<int>)")
    t |> equal(consts_of("struct P \{ int a; \} *pp; int f(void) \{ return __builtin_constant_p(pp->a); \}"), "pp:struct P*=- ; return 0<int>")
    t |> equal(consts_of("struct P \{ int a; \} ps; int f(void) \{ return __builtin_constant_p(ps.a); \}"), "ps:struct P=- ; return 0<int>")
    t |> equal(consts_of("int *ip; int f(void) \{ return __builtin_constant_p(ip[0]); \}"), "ip:int*=- ; return 0<int>")
    t |> equal(consts_of("int *ip; int f(void) \{ return __builtin_constant_p(*ip); \}"), "ip:int*=- ; return 0<int>")
    t |> equal(consts_of("struct Q \{ struct P \{ int a; \} p; \} q; int f(void) \{ return __builtin_constant_p(q.p.a); \}"), "q:struct Q=- ; return 0<int>")
    t |> equal(consts_of("int g; int arr[4]; int f(void) \{ return __builtin_constant_p(&arr[g]); \}"), "g:int=- ; arr:int[4]=- ; return 0<int>")
    t |> equal(consts_of("int *ip; int f(void) \{ return __builtin_constant_p(&*ip); \}"), "ip:int*=- ; return 0<int>")
}

[test(description = "a static object's initializer in each arm of the walk: a conditional's false arm, unary operators, conversions to _Bool and between floating types, a pointer step from either side, a file-scope compound literal's items, a string literal's address, a member through ->, a block extern's address taken; invalid C for a member read, a non-constant item anywhere in a list, a compound literal with a variable; refused for a builtin's call, a step or an index by an address, a block's compound literal")]
def test_static_initializer_arms(t : T?) {
    t |> equal(consts_of("int g; int a = 0 ? g : 2;"), "g:int=- ; a:int=cond<int>(LValueToRValue<int>(g), 2<int>)")
    // probe: clang 22 folds a compound literal's `const`-sized array (-Wgnu-folding-constant) at file and block scope
    t |> equal(consts_of("const int n = 3; int *p = (int[n])\{1\};"), "n:int=3<int> ; p:int*=ArrayToPointerDecay<int*>(compound_lit<int[3]>(-, -))")
    t |> equal(consts_of("int f(void) \{ const int n = 3; return sizeof((int[n])\{1\}); \}"), "return IntegralCast<int>(sizeof_v<unsigned long>=12:int[3])")
    t |> equal(consts_of("long x = __builtin_expect(1, 1);"), "error: t.c:1:10: a static object's initializer whose constancy clang's evaluator decides and the builder cannot is not typed yet")
    t |> equal(consts_of("_Bool b = 5; float fl = 1.0; double dd = 1.0f; _Bool bf = 0.5;"), "b:_Bool=IntegralToBoolean<_Bool>(5<int>) ; fl:float=FloatingCast<float>(0x1p+0<double>) ; dd:double=FloatingCast<double>(0x1p+0<float>) ; bf:_Bool=FloatingToBoolean<_Bool>(0x1p-1<double>)")
    t |> equal(consts_of("int u1 = +1; int u2 = ~1; int u3 = !1;"), "u1:int=unplus<int>(1<int>, -) ; u2:int=unbnot<int>(1<int>, -) ; u3:int=unnot<int>(1<int>, -)")
    t |> equal(consts_of("int arr[4]; int *p = 1 + arr;"), "arr:int[4]=- ; p:int*=binadd<int*>(1<int>, ArrayToPointerDecay<int*>(arr))")
    t |> equal(consts_of("int g; int arr[4]; int *p = arr + (long)&g;"), "error: t.c:1:29: a static object's initializer whose constancy clang's evaluator decides and the builder cannot is not typed yet")
    t |> equal(consts_of("struct P \{ int a; \} ps; int h = ps.a;"), "error: t.c:1:36: initializer element is not a compile-time constant")
    t |> equal(consts_of("int x = (int)\{1\};"), "x:int=LValueToRValue<int>(compound_lit<int>(-, -))")
    t |> equal(consts_of("struct S \{ int a, b; \}; struct S s2 = (struct S)\{1, 2\};"), "s2:struct S=LValueToRValue<struct S>(compound_lit<struct S>(-, -))")
    t |> equal(consts_of("int g; int x = (int)\{g\};"), "error: t.c:1:22: initializer element is not a compile-time constant")
    t |> equal(consts_of("int f(void) \{ static int x = (int)\{1\}; return x; \}"), "error: t.c:1:30: a static object's initializer whose constancy clang's evaluator decides and the builder cannot is not typed yet")
    t |> equal(consts_of("char (*sp)[4] = &\"abc\";"), "sp:char[4]*=unaddr<char[4]*>(str_lit<char[4]>(-, -), -)")
    t |> equal(consts_of("int g; int *p = &(int)\{g\};"), "error: t.c:1:24: initializer element is not a compile-time constant")
    t |> equal(consts_of("struct S \{ int a, b; \} s; int *q = &((struct S *)&s)->b;"), "s:struct S=- ; q:int*=unaddr<int*>(member<int>(-, -), -)")
    t |> equal(consts_of("int g; int arr[4]; int *p = &arr[(long)&g];"), "error: t.c:1:29: a static object's initializer whose constancy clang's evaluator decides and the builder cannot is not typed yet")
    t |> equal(consts_of("int g; int a[2] = \{g, 1\};"), "error: t.c:1:20: initializer element is not a compile-time constant")
    t |> equal(consts_of("const int c = 1; int g; int a[2] = \{g, c\};"), "error: t.c:1:37: initializer element is not a compile-time constant")
    t |> equal(consts_of("const int c = 1; int g; int a[2] = \{c, g\};"), "error: t.c:1:40: initializer element is not a compile-time constant")
    t |> equal(consts_of("int e; void f(void) \{ extern int e; static int *p = &e; \}"), "e:int=- ; f_p:int*=unaddr<int*>(e, -)")
}

[test(description = "case values are clang's: a narrowing cast beside an enumerator, a comparison operand, a division by a cast's zero, LLONG_MIN / -1 GNU-folded, a shift count a cast narrows, a multi-character constant; a GNU case range's ends, an empty range labelling nothing, a range meeting another label invalid; labels converted to the switch's promoted type, char and unsigned char")]
def test_case_value_arms(t : T?) {
    t |> equal(consts_of("enum \{ E0 \}; void f(int c) \{ switch (c) \{ case (signed char)255 + E0: ; \} \}"), "case -1")
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case -(1 < 2): ; \} \}"), "case -1")
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 1 + (1 < 2): ; \} \}"), "case 2")
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 1 / ((signed char)255 - 255): ; \} \}"), "case 0")
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 1 % ((signed char)255 - 255): ; \} \}"), "case 1")
    t |> equal(consts_of("void f(long c) \{ switch (c) \{ case (-9223372036854775807L - 1) / -1: ; \} \}"), "case -9223372036854775808")
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 1 << (char)256: ; \} \}"), "case 1")
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 1 ... 3: case 9 ... 7: case 4 ... 4: ; \} \}"), "case 1 ... 3 ; case 4 ... 4")
    // a multi-character constant is clang's value, 'a' * 256 + 'b'
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 'ab': ; \} \}"), "case 24930")
    // clang refuses: 1:35 duplicate case value '3' (probe audit323b i4 dup1)
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 1 ... 5: case 3: ; \} \}"), "error: t.c:1:35: a duplicate case value is invalid C, which clang rejects")
    // clang refuses: 1:43 duplicate case value '3' (probe audit323b i4 dup2)
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 3: case 1 ... 5: ; \} \}"), "error: t.c:1:43: a duplicate case value is invalid C, which clang rejects")
    // clang refuses: 1:50 duplicate case value '18446744073709551610' (probe audit323b i4 dup6)
    t |> equal(consts_of("void f(unsigned long long c) \{ switch (c) \{ case 18446744073709551600ull ... 18446744073709551615ull: case 5: case 18446744073709551610ull: ; \} \}"),
               "error: t.c:1:50: a duplicate case value is invalid C, which clang rejects")
    // clang refuses: 1:49 and 1:35 duplicate case value, at the higher-starting range (probes audit323b i4 dup3, dup7)
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 1 ... 5: case 4 ... 8: ; \} \}"), "error: t.c:1:49: a duplicate case value is invalid C, which clang rejects")
    t |> equal(consts_of("void f(int c) \{ switch (c) \{ case 4 ... 8: case 1 ... 5: ; \} \}"), "error: t.c:1:35: a duplicate case value is invalid C, which clang rejects")
    t |> equal(consts_of("void f(char c) \{ switch (c) \{ case 0: case 256: ; \} \}"), "case 0 ; case 256")
    t |> equal(consts_of("void f(unsigned char c) \{ switch (c) \{ case -1: case 255: ; \} \}"), "case -1 ; case 255")
}

// the largest finite float, double and x87 long double, exact in any rounding direction
let private FMAX = "0x1.fffffep127f"
let private DMAX = "0x1.fffffffffffffp1023"
let private LMAX = "0xf.fffffffffffffffp16380L"

[test(description = "a shift clang's evaluator folds from a count past its left operand's width or below 0, in an initializer clang's code generation writes as a constant, is its folded value's literal of the shift's type, every other node kept: a static's, an automatic const's and array's (clang 22.1.8 -O0 native: probes d1d/sh2.c, c4fix p3/sh3.c)")]
def test_wide_shifts_folded(t : T?) {
    t |> equal(consts_of("static int s1 = 1 << 40, n1 = -8 >> -1; static unsigned s2 = 1u << 33; static long long s3 = 3ll << 70; static int k = 1 << 3;"),
               "t__s1:int=-2147483648<int> ; t__n1:int=-16<int> ; t__s2:unsigned int=2147483648<unsigned int> ; t__s3:long long=-9223372036854775808<long long> ; t__k:int=binshl<int>(1<int>, 3<int>)")
    t |> equal(consts_of("static int q = 1 + (1 << 40), m = 2 + 40, c = (1 << 64 >> 63) ? 3 : 4;"),
               "t__q:int=binadd<int>(1<int>, -2147483648<int>) ; t__m:int=binadd<int>(2<int>, 40<int>) ; t__c:int=cond<int>(3<int>, 4<int>)")
    t |> equal(consts_of("static unsigned char c = (unsigned char)(1 << 40) + 1;"),
               "t__c:unsigned char=IntegralCast<unsigned char>(binadd<int>(IntegralCast<int>(IntegralCast<unsigned char>(-2147483648<int>)), 1<int>))")
    t |> equal(consts_of("int f(void) \{ const int k = 1 << 40; int arr[2] = \{ 1 << 40, 3 << -1 \}; int j = 1 << 3; return k; \}", decls = true),
               "decl k=-2147483648<int> ; decl arr=\{-2147483648<int>, 1<int>\} ; decl j=binshl<int>(1<int>, 3<int>) ; return LValueToRValue<int>(k)")
}

// a double `0.0 / 0.0` computed at run time, and node `x` negated: a NaN fold is `negated(NAN0)`, not
// the spec's one `nan(0x0)` literal Dumper A writes (waits for fix queue row 307, the NaN sign ruling)
let private NAN0 = "bindiv<double>(0x0p+0<double>, 0x0p+0<double>)"
def private negated(x : string) : string => "unneg<double>({x}, -)"

// the literal of an infinity of type `t`, `-` before a negative one
def private infinity(t : string; negative : bool = false) : string => "{negative ? "-" : ""}inf<{t}>"

[test(description = "an initializer clang folds to an infinity or a NaN: an invalid operation's NaN negated to clang's sign (test_nan_signs) where clang's code generation folds it, a directed fold's infinity the `inf` literal of its type, a unary minus the source writes its node; a static 0.0/0.0, 1.0/0.0, -(0.0/0.0), the largest double doubled under FE_UPWARD, an automatic 0.0/0.0, an overflowing literal's product; a finite neighbour folds to its literal (clang 22.1.8 -O0 native: probes g1b/nan.c, nan2.c, inffix/p2_up.c)")]
def test_infinite_nan_constants(t : T?) {
    t |> equal(consts_of("static double n = 0.0 / 0.0; static double i = 1.0 / 0.0; static double m = -(0.0 / 0.0);"),
               "t__n:double={negated(NAN0)} ; t__i:double=bindiv<double>(0x1p+0<double>, 0x0p+0<double>) ; t__m:double={negated(negated(NAN0))}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic double u = {DMAX} * 2.0; static double g = 0.1 * 3.0;"),
               "t__u:double={infinity("double")} ; t__g:double=0x1.3333333333334p-2<double>")
    t |> equal(consts_of("double f(void) \{ double a = 0.0 / 0.0; const double b = 1.0 / 3.0; return a + b; \}", decls = true),
               "decl a={negated(NAN0)} ; decl b=bindiv<double>(0x1p+0<double>, 0x1.8p+1<double>) ; return binadd<double>(LValueToRValue<double>(a), LValueToRValue<double>(b))")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic double p = 1e308 * 10;"), "t__p:double={infinity("double")}")
}

[test(description = "a floating operation clang folds to a NaN from operands that are none - 0/0, inf - inf, 0 * inf - is clang's positive NaN and das's run-time one on x86-64 negative, so it is handed on negated: every such operation where clang's code generation folds (the default environment, FE_TONEAREST, FE_DYNAMIC), and under a directed rounding, FENV_ACCESS or trapping exceptions only in an initializer clang's evaluator folds (a static's, an automatic const's), the rest computed at run time natively too; a NaN operand's sign is carried as both carry it; a constrained function's const NaN local holds the negated operation and each read reads its storage - natively its storage holds the run-time NaN and a direct read the fold (row274 m1.c-m6.c: direct 7ff8000000000000, ptr fff8000000000000): a NaN result's sign waits for fix queue row 307 (clang 22.1.8 -O0 native: probes c4fix p2/ctx.c, p2/acc.c, close1/nan3.c, g1b/nan2.c)")]
def test_nan_signs(t : T?) {
    let n = negated(NAN0)
    t |> equal(consts_of("double f(void) \{ double a = 0.0 / 0.0; const double c = 0.0 / 0.0; static double s = 0.0 / 0.0; return a; \}", decls = true),
               "f_s:double={n} ; decl a={n} ; decl c={n} ; return LValueToRValue<double>(a)")
    t |> equal(consts_of("double f(void) \{ const double z = 0.0; return z / z; \}", decls = true),
               "decl z=0x0p+0<double> ; return {negated("bindiv<double>(LValueToRValue<double>(z), LValueToRValue<double>(z))")}")
    t |> equal(consts_of("double f(void) \{ return 1e308 * 10.0 - 1e308 * 10.0; \}"),
               "return {negated("binsub<double>(binmul<double>(0x1.1ccf385ebc8ap+1023<double>, 0x1.4p+3<double>), binmul<double>(0x1.1ccf385ebc8ap+1023<double>, 0x1.4p+3<double>))")}")
    t |> equal(consts_of("double f(void) \{ return 0.0 * (1.0 / 0.0); \}"),
               "return {negated("binmul<double>(0x0p+0<double>, bindiv<double>(0x1p+0<double>, 0x0p+0<double>))")}")
    t |> equal(consts_of("double f(void) \{ return -(0.0 / 0.0) * 2.0 + (float)(0.0 / 0.0); \}"),
               "return binadd<double>(binmul<double>(unneg<double>({n}, -), 0x1p+1<double>), FloatingCast<double>(FloatingCast<float>({n})))")
    t |> equal(consts_of("static double n = 0.0 / 0.0, m = -(0.0 / 0.0); static float g = 0.0f / 0.0f;"),
               "t__n:double={n} ; t__m:double=unneg<double>({n}, -) ; t__g:float=unneg<float>(bindiv<float>(0x0p+0<float>, 0x0p+0<float>), -)")
    for (mode in ["STDC FENV_ROUND FE_TONEAREST", "STDC FENV_ROUND FE_DYNAMIC"]) {
        t |> equal(consts_of("double f(void) \{\n#pragma {mode}\n double a = 0.0 / 0.0; return 0.0 / 0.0; \}", decls = true), "decl a={n} ; return {n}", mode)
    }
    t |> equal(consts_of("double f(void) \{ return 2.0 * -(0.0 / 0.0); \}"), "return binmul<double>(0x1p+1<double>, unneg<double>({n}, -))")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_DOWNWARD\nstatic double c = 1.0 + 0.0 / 0.0, d = 0.0 / 0.0 + 1.0;"),
               "t__c:double={n} ; t__d:double={n}")
    for (mode in ["STDC FENV_ROUND FE_UPWARD", "STDC FENV_ACCESS ON\n#pragma clang fp exceptions(ignore)", "STDC FENV_ACCESS ON", "clang fp exceptions(strict)", "clang fp exceptions(maytrap)", "float_control(except, on)"]) {
        t |> equal(consts_of("double f(void) \{\n#pragma {mode}\n double a = 0.0 / 0.0; const double c = 0.0 / 0.0; static double s = 0.0 / 0.0; return 0.0 / 0.0; \}", decls = true),
                   "f_s:double={n} ; decl a={NAN0} ; decl c={n} ; return {NAN0}", mode)
        // differs from native and from Dumper A: waits for fix queue row 307
        t |> equal(consts_of("double f(void) \{\n#pragma {mode}\n const double c = 0.0 / 0.0; return c; \}", decls = true), "decl c={n} ; return LValueToRValue<double>(c)", mode)
    }
}

[test(description = "a floating literal whose value is an infinity - past the largest double to nearest or upward, the x87 largest value (long double is a double in the C-IR), a float past FLT_MAX - is the `inf` literal of its type wherever it stands, a negated one under the source's unary minus; an integer context folds it as clang does; a literal finite in its direction stays its finite literal (clang 22.1.8 -O0 -mlong-double-64 native: probes inffix/p1_plain.c, p3_down.c, nanfix/lit_up_over.c)")]
def test_infinite_literals(t : T?) {
    let d = infinity("double")
    let rows = fixed_array(("static double q = 1e999;", "t__q:double={d}"), ("#pragma STDC FENV_ROUND FE_UPWARD\nstatic double q = 1e999;", "t__q:double={d}"),
                           ("double f(void) \{ return 1e999; \}", "return {d}"), ("double f(void) \{ return -1e999 + 1.0; \}", "return binadd<double>({negated(d)}, 0x1p+0<double>)"),
                           ("static int k = 1e999 > 0;", "t__k:int=bingt<int>({d}, IntegralToFloating<double>(0<int>))"),
                           ("static long double m = {LMAX};", "t__m:long double={infinity("long double")}"),
                           ("static float s = 1e39f;", "t__s:float={infinity("float")}"),
                           ("#pragma STDC FENV_ROUND FE_DOWNWARD\nstatic long double l = {LMAX} + {LMAX} * 1e-19L;", "t__l:long double=0x1.fffffffffffffp+1023<long double>"),
                           ("double f(void) \{ return 1.0 + 1e999; \}", "return binadd<double>(0x1p+0<double>, {d})"),
                           ("int f(void) \{ return 1e999 ? 1 : 2; \}", "return cond<int>(1<int>, 2<int>)"),
                           ("double g(double); double f(void) \{ return g(1e999); \}", "return call<double>(-, -)"),
                           ("double a[2] = \{ 1.0, 1e999 \};", "a:double[2]=\{0x1p+0<double>, {d}\}"),
                           ("double *f(void) \{ return (double[])\{ 1e999 \}; \}", "return ArrayToPointerDecay<double*>(compound_lit<double[1]>(-, -))"),
                           ("struct S \{ double x; \}; double f(void) \{ return ((struct S)\{ 1e999 \}).x; \}", "return LValueToRValue<double>(member<double>(-, -))"),
                           ("int a[2]; int f(void) \{ return a[(int)1e999]; \}", "a:int[2]=- ; return LValueToRValue<int>(index<int>(-, -))"),
                           ("double g(void); double f(void) \{ return (1e999, g)(); \}", "return call<double>(-, -)"),
                           ("#pragma STDC FENV_ROUND FE_DOWNWARD\nstatic double k = 1e999;", "t__k:double=0x1.fffffffffffffp+1023<double>"))
    for (row in rows) {
        t |> equal(consts_of(row._0), row._1, row._0)
    }
    // every operand of a call, a compound literal, a member, an index, a conditional: the infinite literal, no `1.0 / 0.0` built
    let operands = fixed_array("double g(double); double f(void) \{ return g(1e999); \}", "double *f(void) \{ return (double[])\{ 1e999 \}; \}",
                               "struct S \{ double x[2]; \}; double f(void) \{ return ((struct S)\{ \{ 1e999 \} \}).x[(int)(1e999 > 0)]; \}",
                               "double f(int c) \{ return c ? 1e999 : -1e999; \}", "double f(double y) \{ return y < 1e999 ? 1.0 : 2.0; \}", "double (*h(double))(void); double f(void) \{ return h(1e999)(); \}")
    for (text in operands) {
        let deep = consts_of(text, deep = true)
        t |> success(find(deep, "inf<double>") >= 0 && find(deep, "bindiv<") < 0, "{text}: {deep}")
    }
}

[test(description = "an infinite or NaN fold in the rounding direction in force is handed on as the value clang folds - an infinity as the `inf` literal of its type, `-inf` for a negative one - whatever das's arithmetic to nearest gives the source expression: a sum past the largest finite upward, by more or less than half its ulp, its negative mirror downward, for float, double and long double (a double); a directed fold that is finite where the fold to nearest overflows is its finite literal; a literal read as an infinity upward is that infinity, alone or folded (clang 22.1.8 -O0 -mlong-double-64 native: probes inffix/p2_up.c, p3_down.c, p4_zero.c, nanfix/*.c)")]
def test_infinite_constants_by_direction(t : T?) {
    let d = infinity("double")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic double s = {DMAX} + {DMAX} * 1e-16;"), "t__s:double={d}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_DOWNWARD\nstatic double s = -{DMAX} - {DMAX} * 1e-16;"), "t__s:double={infinity("double", true)}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic double s = {DMAX} + {DMAX} * 1e-17;"), "t__s:double={d}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_DOWNWARD\nstatic double s = -{DMAX} - {DMAX} * 1e-17;"), "t__s:double={infinity("double", true)}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic float s = {FMAX} + {FMAX} * 1e-8f;"), "t__s:float={infinity("float")}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic long double s = {LMAX} + {LMAX} * 1e-20L;"), "t__s:long double={infinity("long double")}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic double n = -1e308 * 10;"), "t__n:double=-0x1.fffffffffffffp+1023<double>")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_DOWNWARD\nstatic double s = {DMAX} + {DMAX} * 1e-16; static double l = 1e308 * 10; static double k = 1e999;"),
               "t__s:double=0x1.fffffffffffffp+1023<double> ; t__l:double=0x1.fffffffffffffp+1023<double> ; t__k:double=0x1.fffffffffffffp+1023<double>")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_TOWARDZERO\nstatic double s = {DMAX} + {DMAX} * 1e-16;"), "t__s:double=0x1.fffffffffffffp+1023<double>")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\ndouble f(void) \{ return 1.7976931348623158e308; \}"), "return {d}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic int k = 1.7976931348623158e308 > 0;"), "t__k:int=1<int>")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic float o = 3.40282347e+38f * 2.0f;"), "t__o:float={infinity("float")}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic double e = 1.7976931348623158e308 + 0.0;"), "t__e:double={d}")
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic float s = 3.40282347e+38f;"), "t__s:float={infinity("float")}")
    // a directed NaN fold of a `const` object, its value read by another initializer (probe inffix/nan_const_read.c)
    t |> equal(consts_of("#pragma STDC FENV_ROUND FE_UPWARD\nstatic const double c = 0.0 / 0.0; static double d = c + 1.0, e = -c;"),
               "t__c:double={negated(NAN0)} ; t__d:double={negated(NAN0)} ; t__e:double={negated(negated(NAN0))}")
}

[test(description = "a member read through a pointer into no object - a parameter, a non-const global pointer, a null pointer constant - reads no value where the evaluator reads conditions under FENV_ROUND: an if's condition, a ?: value's condition, an && value's left operand, a condition in a dropped arm; and where it reads constants: __builtin_constant_p, a local's initializer, an && operand clang drops; as natively, nothing folds (__builtin_constant_p 0)")]
def test_union_read_without_object(t : T?) {
    let u = "#pragma STDC FENV_ROUND FE_UPWARD\nunion U \{ double d; long long l; \}; union U *up; int g; "
    t |> equal(consts_of(u + "int f(union U *p) \{ if (1 && (p->d * 3 != 1)) return 1; return 2; \}"), "up:union U*=- ; g:int=- ; return 2<int>")
    t |> equal(consts_of(u + "int f(union U *p) \{ return (p->d * 3 != 1) ? 1 : 2; \}", false, false, true), "up:union U*=- ; g:int=- ; return cond<int>(1<int>, 2<int>, binne<int>(binmul<double>(LValueToRValue<double>(member<double>(-, -, -, -, LValueToRValue<union U*>(p), -, -)), IntegralToFloating<double>(3<int>), -, -, -, -, -), IntegralToFloating<double>(1<int>), -, -, -, -, -), -, -, -, -)")
    t |> equal(consts_of(u + "int f(void) \{ return (up->l == 5) && g; \}"), "up:union U*=- ; g:int=- ; return binland<int>(bineq<int>(LValueToRValue<long long>(member<long long>(-, -)), IntegralCast<long long>(5<int>)), LValueToRValue<int>(g))")
    t |> equal(consts_of(u + "int f(void) \{ return 0 ? ((((union U *)0)->d * 3 != 1) ? 1 : 2) : 3; \}", false, false, true), "up:union U*=- ; g:int=- ; return cond<int>(cond<int>(1<int>, 2<int>, binne<int>(binmul<double>(LValueToRValue<double>(member<double>(-, -, -, -, NullToPointer<union U*>(0<int>), -, -)), IntegralToFloating<double>(3<int>), -, -, -, -, -), IntegralToFloating<double>(1<int>), -, -, -, -, -), -, -, -, -), 3<int>, 0<int>, -, -, -, -)")
    t |> equal(consts_of(u + "int f(union U *p) \{ return __builtin_constant_p(p->d * 3 != 1) + __builtin_constant_p(up->l); \}"), "up:union U*=- ; g:int=- ; return binadd<int>(0<int>, 0<int>)")
    t |> equal(consts_of(u + "int f(union U *p) \{ int r = p->d * 3 != 1; return r + (up->l == 5); \}", false, true), "up:union U*=- ; g:int=- ; decl r=binne<int>(binmul<double>(LValueToRValue<double>(member<double>(-, -)), IntegralToFloating<double>(3<int>)), IntegralToFloating<double>(1<int>)) ; return binadd<int>(LValueToRValue<int>(r), bineq<int>(LValueToRValue<long long>(member<long long>(-, -)), IntegralCast<long long>(5<int>)))")
    t |> equal(consts_of(u + "int f(void) \{ return 0 && ((union U *)0)->d * 3 != 1; \}"), "up:union U*=- ; g:int=- ; return binland<int>(0<int>, binne<int>(binmul<double>(LValueToRValue<double>(member<double>(-, -)), IntegralToFloating<double>(3<int>)), IntegralToFloating<double>(1<int>)))")
}
