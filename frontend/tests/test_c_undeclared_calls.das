options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das

//! A call of a function no declaration binds (`frontend/c_exprs.das` `implicit_declaration`): clang's
//! `-Wimplicit-function-declaration`, an error by default, raised only where the group's state at
//! the callee's name is error; elsewhere a C library function clang knows is bound to its library
//! type, as clang's implicit declaration is. Every refused arm is clang 22.1.8's error at its place,
//! every converted arm a unit clang accepts with no diagnostic, under both dialects and the project's
//! flags (`-w`): probes of record row259a1-fd838bc4-s1, clang run natively for both triples.

// expression `x` as the test lists it: a call its callee and arguments, a conversion its operand
def private listed_expr(x : CirExpr?) : string {
    return "-" if (x == null)
    if (x.e == "cast") {
        return listed_expr(x.a)
    } elif (x.e == "ref") {
        return x.name
    } elif (x.e == "int_lit") {
        return x.v
    } elif (x.e == "call") {
        return "{listed_expr(x.fn)}({join([for (a in x.args); listed_expr(a)], ", ")})"
    }
    return "{x.e}({listed_expr(x.a)}, {listed_expr(x.b)})"
}

// the files `files`, the first the main file, preprocessed with the dialect's feature table and
// built: each `return` value of each function, ` ; ` between; or `error: ` and the builder's error
def private built(files : array<tuple<string; string>>; msvc : bool; library : string = "") : string {
    var mem = new PpMemoryProvider()
    for (f in files) {
        mem->add(f._0, f._1)
    }
    var p : CParser
    c_parser_open_source(p, mem, files[0]._0, array<string>(), array<string>(), msvc, -1l, features_path(msvc ? "msvc" : "linux"))
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, msvc ? target_llp64_msvc() : target_lp64_linux(), library)
    var out : array<string>
    if (c_ir_unit(*r, p, u)) {
        for (d in r.tu.decls) {
            continue if (d.k != "func" || d.body == null)
            for (st in d.body.body) {
                if (st.s == "return") {
                    out |> push(listed_expr(st.e))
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

// `built` of the one file `name` holding `text` under both dialects, each held to `expected`
def private both(t : T?; name, text, expected : string; library : string = "") {
    t |> equal(built([(name, text)], false, library), expected, "linux {name}")
    t |> equal(built([(name, text)], true, library), expected, "msvc {name}")
}

let IGN = "#pragma clang diagnostic ignored \"-Wimplicit-function-declaration\"\n"
let ABS_MAIN = "int main(void) \{ return abs(-3) - 3; \}\n"
let ISO = "ISO C99 and later do not support implicit function declarations"
let ABS_ERROR = "call to undeclared library function 'abs' with type 'int (int)'; {ISO}"
let ABS_CALL = "bin(abs(un(3, -)), 3)"

[test(description = "a C library function clang knows called with no declaration: clang's error naming the library type (`abs`, `printf` variadic, `sqrt`), the place the callee's name; an ordinary name keeps clang's text with no type (clang 22.1.8, both triples: probes a_*_plain, d_gnone_plain)")]
def test_error_texts(t : T?) {
    // clang refuses: a_abs_plain 1:25
    both(t, "a_abs_plain.c", ABS_MAIN, "error: a_abs_plain.c:1:25: {ABS_ERROR}")
    // clang refuses: a_printf_plain 1:25
    both(t, "a_printf_plain.c", "int main(void) \{ return printf(\"hi\\n\") - 3; \}\n",
         "error: a_printf_plain.c:1:25: call to undeclared library function 'printf' with type 'int (const char *, ...)'; {ISO}")
    // clang refuses: a_sqrt_plain 1:30
    both(t, "a_sqrt_plain.c", "int main(void) \{ return (int)sqrt(9.0) - 3; \}\n",
         "error: a_sqrt_plain.c:1:30: call to undeclared library function 'sqrt' with type 'double (double)'; {ISO}")
    // clang refuses: d_gnone_plain 1:25
    both(t, "d_gnone_plain.c", "int main(void) \{ return g(); \}\n", "error: d_gnone_plain.c:1:25: call to undeclared function 'g'; {ISO}")
}

[test(description = "the group's state at the callee: `ignored` on -Wimplicit-function-declaration (clang and GCC namespaces), on each group holding it (-Wimplicit, -Wmost, -Wall, -WCL4) and on -Weverything, and `warning` under -w, bind the library function's type and convert the call; `error` after `ignored`, and `error -Wimplicit` after `ignored -Wall`, keep clang's error (clang 22.1.8, both triples: probes a_abs_ign, e_*)")]
def test_severities_and_groups(t : T?) {
    both(t, "a_abs_ign.c", "{IGN}{ABS_MAIN}", ABS_CALL)
    both(t, "e_gcc_ign.c", "#pragma GCC diagnostic ignored \"-Wimplicit-function-declaration\"\n{ABS_MAIN}", ABS_CALL)
    for (g in fixed_array("implicit", "most", "all", "CL4", "everything")) {
        both(t, "e_ign_{g}.c", "#pragma clang diagnostic ignored \"-W{g}\"\n{ABS_MAIN}", ABS_CALL)
    }
    both(t, "e_warn.c", "#pragma clang diagnostic warning \"-Wimplicit-function-declaration\"\n{ABS_MAIN}", ABS_CALL)
    // clang refuses: e_ign_then_error 3:25
    both(t, "e_ign_then_error.c", "{IGN}#pragma clang diagnostic error \"-Wimplicit-function-declaration\"\n{ABS_MAIN}",
         "error: e_ign_then_error.c:3:25: {ABS_ERROR}")
    // clang refuses: e_ign_all_error_implicit 3:25
    both(t, "e_ign_all_error_implicit.c", "#pragma clang diagnostic ignored \"-Wall\"\n#pragma clang diagnostic error \"-Wimplicit\"\n{ABS_MAIN}",
         "error: e_ign_all_error_implicit.c:3:25: {ABS_ERROR}")
}

[test(description = "the place and the scope: a `_Pragma` before the callee silences it, one after does not; a pragma after the call does not reach back; clang's implicit declaration of a library function holds for the rest of the unit, so a call after a `pop` and one after a block that shadows the name need none (clang 22.1.8, both triples: probes e_pragma_op*, e_error_before_ign, e_push_pop, e_ign_twice)")]
def test_places_and_scope(t : T?) {
    let off = "_Pragma(\"clang diagnostic ignored \\\"-Wimplicit-function-declaration\\\"\")"
    both(t, "e_pragma_op.c", "int main(void) \{ {off} return abs(-3) - 3; \}\n", ABS_CALL)
    // clang refuses: e_pragma_op_after 1:25
    both(t, "e_pragma_op_after.c", "int main(void) \{ return abs(-3) - 3 {off}; \}\n", "error: e_pragma_op_after.c:1:25: {ABS_ERROR}")
    // clang refuses: e_error_before_ign 1:29
    both(t, "e_error_before_ign.c", "static int f(void) \{ return abs(-3) - 3; \}\n{IGN}int main(void) \{ return f(); \}\n",
         "error: e_error_before_ign.c:1:29: {ABS_ERROR}")
    let pushed = "#pragma clang diagnostic push\n{IGN}static int f(void) \{ return abs(-3) - 3; \}\n#pragma clang diagnostic pop\n"
    both(t, "e_push_pop.c", "{pushed}int main(void) \{ return f() + abs(0); \}\n", "{ABS_CALL} ; bin(e_push_pop__f(), abs(0))")
    both(t, "e_ign_twice.c", "{IGN}int main(void) \{ int r = abs(-3) - 3; \{ int abs = 1; r += abs - 1; \} return r + abs(0); \}\n", "bin(r, abs(0))")
}

[test(description = "system headers: a call at a system header's line converts, a user macro used there too; a system header's macro used in a user file errs at the use, unless the group is ignored there (clang 22.1.8, both triples: probes a_abs_sys, e_sysmac_abs, e_sysmac_abs_ign, e_usermac_in_sys)")]
def test_system_headers(t : T?) {
    both(t, "a_abs_sys.c", "# 1 \"sys.h\" 3\nstatic int f(void) \{ return abs(-3) - 3; \}\n# 3 \"a_abs_sys.c\"\nint main(void) \{ return f(); \}\n", "{ABS_CALL} ; a_abs_sys__f()")
    both(t, "e_usermac_in_sys.c", "#define ABSX abs\n# 1 \"sys.h\" 3\nstatic int f(void) \{ return ABSX(-3) - 3; \}\n# 4 \"e_usermac_in_sys.c\"\nint main(void) \{ return f(); \}\n",
         "{ABS_CALL} ; e_usermac_in_sys__f()")
    let sysmac = "#pragma GCC system_header\n#define CALLABS(x) abs(x)\n"
    // clang refuses: e_sysmac_abs 2:25, the macro's use in the user file
    let used = "int main(void) \{ return CALLABS(-3) - 3; \}\n"
    t |> equal(built([("e_sysmac_abs.c", "#include \"inc/sysmac_call.h\"\n{used}"), ("inc/sysmac_call.h", sysmac)], false), "error: e_sysmac_abs.c:2:25: {ABS_ERROR}")
    t |> equal(built([("e_sysmac_abs.c", "#include \"inc/sysmac_call.h\"\n{used}"), ("inc/sysmac_call.h", sysmac)], true), "error: e_sysmac_abs.c:2:25: {ABS_ERROR}")
    for (msvc in fixed_array(false, true)) {
        t |> equal(built([("e_sysmac_abs_ign.c", "#include \"inc/sysmac_call.h\"\n{IGN}{used}"), ("inc/sysmac_call.h", sysmac)], msvc), ABS_CALL)
    }
}

[test(description = "an ordinary name called with no declaration where clang is silent: clang declares it implicitly as `int ()` and Dumper A converts the call through that type with no declaration (probes d_gnone_ign, d_gnone_sys); Dumper C refuses it, naming the implicit declaration")]
def test_ordinary_name_silent(t : T?) {
    // queue row 285: Dumper A converts it (record row259a1-fd838bc4-s1 conv_main a.*.d_gnone_ign.json); Dumper C does not type clang's implicit `int ()` yet
    both(t, "d_gnone_ign.c", "{IGN}int main(void) \{ return g(); \}\n", "error: d_gnone_ign.c:2:25: a call of 'g', which clang declares implicitly as 'int ()' here, is not typed yet")
}

[test(description = "after an own header: where the group is an error the call keeps the own header's refusal (clang 22.1.8 errs there too, probe h_abs_plain), and where it is ignored a C library function clang knows converts as without the header (probe h_abs_ign)")]
def test_after_own_header(t : T?) {
    let own = ("/lib/h.h", "int puts(const char *);\n")
    for (msvc in fixed_array(false, true)) {
        // clang refuses: h_abs_plain 2:25 (clang's text there; the own header's refusal names its gap)
        t |> equal(built([("t.c", "#include \"/lib/h.h\"\n{ABS_MAIN}"), own], msvc, "/lib/"), "error: t.c:2:25: the identifier 'abs', which no own header declares, is not typed yet")
        t |> equal(built([("t.c", "#include \"/lib/h.h\"\n{IGN}{ABS_MAIN}"), own], msvc, "/lib/"), ABS_CALL)
    }
}

// clang 22.1.8's type in "call to undeclared library function" for every C library function whose
// type clang prints with `__size_t`, `restrict` or `noreturn`, `msvc` empty where both triples print
// the same (record row259a1-auditfix-3cc7a730 all/clang_types.txt)
let LIBRARY_TYPE_TEXTS = fixed_array(
    (name = "_Exit", linux = "'void (int) __attribute__((noreturn))'", msvc = ""),
    (name = "_exit", linux = "'void (int) __attribute__((noreturn))'", msvc = ""),
    (name = "abort", linux = "'void (void) __attribute__((noreturn))'", msvc = ""),
    (name = "aligned_alloc", linux = "'void *(__size_t, __size_t)' (aka 'void *(unsigned long, unsigned long)')", msvc = "'void *(__size_t, __size_t)' (aka 'void *(unsigned long long, unsigned long long)')"),
    (name = "alloca", linux = "'void *(__size_t)' (aka 'void *(unsigned long)')", msvc = "'void *(__size_t)' (aka 'void *(unsigned long long)')"),
    (name = "bcmp", linux = "'int (const void *, const void *, __size_t)' (aka 'int (const void *, const void *, unsigned long)')", msvc = "'int (const void *, const void *, __size_t)' (aka 'int (const void *, const void *, unsigned long long)')"),
    (name = "bcopy", linux = "'void (const void *, void *, __size_t)' (aka 'void (const void *, void *, unsigned long)')", msvc = "'void (const void *, void *, __size_t)' (aka 'void (const void *, void *, unsigned long long)')"),
    (name = "bzero", linux = "'void (void *, __size_t)' (aka 'void (void *, unsigned long)')", msvc = "'void (void *, __size_t)' (aka 'void (void *, unsigned long long)')"),
    (name = "calloc", linux = "'void *(__size_t, __size_t)' (aka 'void *(unsigned long, unsigned long)')", msvc = "'void *(__size_t, __size_t)' (aka 'void *(unsigned long long, unsigned long long)')"),
    (name = "exit", linux = "'void (int) __attribute__((noreturn))'", msvc = ""),
    (name = "malloc", linux = "'void *(__size_t)' (aka 'void *(unsigned long)')", msvc = "'void *(__size_t)' (aka 'void *(unsigned long long)')"),
    (name = "memalign", linux = "'void *(__size_t, __size_t)' (aka 'void *(unsigned long, unsigned long)')", msvc = "'void *(__size_t, __size_t)' (aka 'void *(unsigned long long, unsigned long long)')"),
    (name = "memccpy", linux = "'void *(void *, const void *, int, __size_t)' (aka 'void *(void *, const void *, int, unsigned long)')", msvc = "'void *(void *, const void *, int, __size_t)' (aka 'void *(void *, const void *, int, unsigned long long)')"),
    (name = "memchr", linux = "'void *(const void *, int, __size_t)' (aka 'void *(const void *, int, unsigned long)')", msvc = "'void *(const void *, int, __size_t)' (aka 'void *(const void *, int, unsigned long long)')"),
    (name = "memcmp", linux = "'int (const void *, const void *, __size_t)' (aka 'int (const void *, const void *, unsigned long)')", msvc = "'int (const void *, const void *, __size_t)' (aka 'int (const void *, const void *, unsigned long long)')"),
    (name = "memcpy", linux = "'void *(void *, const void *, __size_t)' (aka 'void *(void *, const void *, unsigned long)')", msvc = "'void *(void *, const void *, __size_t)' (aka 'void *(void *, const void *, unsigned long long)')"),
    (name = "memmove", linux = "'void *(void *, const void *, __size_t)' (aka 'void *(void *, const void *, unsigned long)')", msvc = "'void *(void *, const void *, __size_t)' (aka 'void *(void *, const void *, unsigned long long)')"),
    (name = "mempcpy", linux = "'void *(void *, const void *, __size_t)' (aka 'void *(void *, const void *, unsigned long)')", msvc = "'void *(void *, const void *, __size_t)' (aka 'void *(void *, const void *, unsigned long long)')"),
    (name = "memset", linux = "'void *(void *, int, __size_t)' (aka 'void *(void *, int, unsigned long)')", msvc = "'void *(void *, int, __size_t)' (aka 'void *(void *, int, unsigned long long)')"),
    (name = "realloc", linux = "'void *(void *, __size_t)' (aka 'void *(void *, unsigned long)')", msvc = "'void *(void *, __size_t)' (aka 'void *(void *, unsigned long long)')"),
    (name = "scanf", linux = "'int (const char *restrict, ...)'", msvc = ""),
    (name = "snprintf", linux = "'int (char *restrict, __size_t, const char *restrict, ...)' (aka 'int (char *restrict, unsigned long, const char *restrict, ...)')", msvc = "'int (char *restrict, __size_t, const char *restrict, ...)' (aka 'int (char *restrict, unsigned long long, const char *restrict, ...)')"),
    (name = "sprintf", linux = "'int (char *restrict, const char *restrict, ...)'", msvc = ""),
    (name = "sscanf", linux = "'int (const char *restrict, const char *restrict, ...)'", msvc = ""),
    (name = "stpncpy", linux = "'char *(char *, const char *, __size_t)' (aka 'char *(char *, const char *, unsigned long)')", msvc = "'char *(char *, const char *, __size_t)' (aka 'char *(char *, const char *, unsigned long long)')"),
    (name = "strcspn", linux = "'__size_t (const char *, const char *)' (aka 'unsigned long (const char *, const char *)')", msvc = "'__size_t (const char *, const char *)' (aka 'unsigned long long (const char *, const char *)')"),
    (name = "strlcat", linux = "'__size_t (char *, const char *, __size_t)' (aka 'unsigned long (char *, const char *, unsigned long)')", msvc = "'__size_t (char *, const char *, __size_t)' (aka 'unsigned long long (char *, const char *, unsigned long long)')"),
    (name = "strlcpy", linux = "'__size_t (char *, const char *, __size_t)' (aka 'unsigned long (char *, const char *, unsigned long)')", msvc = "'__size_t (char *, const char *, __size_t)' (aka 'unsigned long long (char *, const char *, unsigned long long)')"),
    (name = "strlen", linux = "'__size_t (const char *)' (aka 'unsigned long (const char *)')", msvc = "'__size_t (const char *)' (aka 'unsigned long long (const char *)')"),
    (name = "strncasecmp", linux = "'int (const char *, const char *, __size_t)' (aka 'int (const char *, const char *, unsigned long)')", msvc = "'int (const char *, const char *, __size_t)' (aka 'int (const char *, const char *, unsigned long long)')"),
    (name = "strncat", linux = "'char *(char *, const char *, __size_t)' (aka 'char *(char *, const char *, unsigned long)')", msvc = "'char *(char *, const char *, __size_t)' (aka 'char *(char *, const char *, unsigned long long)')"),
    (name = "strncmp", linux = "'int (const char *, const char *, __size_t)' (aka 'int (const char *, const char *, unsigned long)')", msvc = "'int (const char *, const char *, __size_t)' (aka 'int (const char *, const char *, unsigned long long)')"),
    (name = "strncpy", linux = "'char *(char *, const char *, __size_t)' (aka 'char *(char *, const char *, unsigned long)')", msvc = "'char *(char *, const char *, __size_t)' (aka 'char *(char *, const char *, unsigned long long)')"),
    (name = "strndup", linux = "'char *(const char *, __size_t)' (aka 'char *(const char *, unsigned long)')", msvc = "'char *(const char *, __size_t)' (aka 'char *(const char *, unsigned long long)')"),
    (name = "strspn", linux = "'__size_t (const char *, const char *)' (aka 'unsigned long (const char *, const char *)')", msvc = "'__size_t (const char *, const char *)' (aka 'unsigned long long (const char *, const char *)')"),
    (name = "strxfrm", linux = "'__size_t (char *, const char *, __size_t)' (aka 'unsigned long (char *, const char *, unsigned long)')", msvc = "'__size_t (char *, const char *, __size_t)' (aka 'unsigned long long (char *, const char *, unsigned long long)')")
)

[test(description = "the library type in clang's error: `size_t` as `__size_t` with the dialect's type in an `aka`, a pointer's `restrict` after its `*`, `__attribute__((noreturn))` after the parameters of `exit`, `_Exit`, `_exit` and `abort` (clang 22.1.8, both triples, the callee's place 1:18: record row259a1-auditfix-3cc7a730 all/clang_types.txt)")]
def test_library_type_texts(t : T?) {
    for (row in LIBRARY_TYPE_TEXTS) {
        let text = "int main(void) \{ {row.name}(); return 0; \}\n"
        // clang refuses: l_<name> 1:18
        t |> equal(built([("l.c", text)], false), "error: l.c:1:18: call to undeclared library function '{row.name}' with type {row.linux}; {ISO}", "linux {row.name}")
        let msvc = empty(row.msvc) ? row.linux : row.msvc
        t |> equal(built([("l.c", text)], true), "error: l.c:1:18: call to undeclared library function '{row.name}' with type {msvc}; {ISO}", "msvc {row.name}")
    }
}

let ABS_DEF = "int abs(int x) \{ return x < 0 ? -x : x; \}\n"

[test(description = "a C library function called before the unit declares or defines it: where clang is silent its implicit declaration binds the library type at the call and the later declaration merges with it (a prototype, an old-style one, `extern`, a definition, an old-style definition, another integer result), as Dumper A converts it; an incompatible later declaration is refused where Dumper A refuses it, a later `static` one and a later object are clang's errors; where the group is an error clang's library text at the call (clang 22.1.8, both triples: record row259a1-auditfix-3cc7a730 p/ign_*, p/err_*)")]
def test_library_declared_later(t : T?) {
    both(t, "ign_decl_same.c", "{IGN}{ABS_MAIN}int abs(int);\n", ABS_CALL)
    both(t, "ign_extern_decl.c", "{IGN}{ABS_MAIN}extern int abs(int);\n", ABS_CALL)
    both(t, "ign_decl_kr.c", "{IGN}{ABS_MAIN}int abs();\n", ABS_CALL)
    both(t, "ign_decl_long_ret.c", "{IGN}{ABS_MAIN}long abs(int);\n", ABS_CALL)
    both(t, "ign_def.c", "{IGN}{ABS_MAIN}{ABS_DEF}", "{ABS_CALL} ; cond(un(x, -), x)")
    both(t, "ign_def_kr.c", "{IGN}{ABS_MAIN}int abs(x) int x; \{ return x < 0 ? -x : x; \}\n", "{ABS_CALL} ; cond(un(x, -), x)")
    both(t, "ign_two_calls.c", "{IGN}{ABS_MAIN}int f(void) \{ return abs(1); \} int abs(int);\n", "{ABS_CALL} ; abs(1)")
    both(t, "ign_cospi.c", "{IGN}int main(void) \{ return (int)__cospi(0.0) - 1; \}\n", "bin(__cospi(float_lit(-, -)), 1)")
    // spec: docs/c-ir-spec.md:19 - Dumper A fails closed on a library redeclaration with other parameters, at 3:6 (clang only warns, hidden by -w)
    both(t, "ign_decl_conf.c", "{IGN}{ABS_MAIN}long abs(long);\n",
         "error: ign_decl_conf.c:3:6: 'abs' declared with other parameters than the C library's is not typed yet (C99 6.2.7; Dumper A does not lower it)")
    // spec: docs/c-ir-spec.md:19 - Dumper A fails closed on a library redeclaration with another result, at 3:8 (clang only warns, hidden by -w)
    both(t, "ign_dbl_ret.c", "{IGN}{ABS_MAIN}double abs(int);\n",
         "error: ign_dbl_ret.c:3:8: 'abs' declared with another result than the C library's, other than one integer for another, is not typed yet (C99 6.2.7; Dumper A does not lower it)")
    // clang refuses: ign_var 3:5
    both(t, "ign_var.c", "{IGN}{ABS_MAIN}int abs;\n", "error: ign_var.c:3:5: redefinition of 'abs' as different kind of symbol")
    // clang refuses: ign_static_def 3:12 (linux)
    t |> equal(built([("ign_static_def.c", "{IGN}{ABS_MAIN}static {ABS_DEF}")], false), "error: ign_static_def.c:3:12: a static declaration of 'abs' after a non-static one is invalid C, which clang rejects")
    // clang refuses: err_decl_same 1:25
    both(t, "err_decl_same.c", "{ABS_MAIN}int abs(int);\n", "error: err_decl_same.c:1:25: {ABS_ERROR}")
    // clang refuses: err_def 1:25
    both(t, "err_def.c", "{ABS_MAIN}{ABS_DEF}", "error: err_def.c:1:25: {ABS_ERROR}")
    // clang refuses: err_cospi 1:30
    both(t, "err_cospi.c", "int main(void) \{ return (int)__cospi(0.0) - 1; \}\n",
         "error: err_cospi.c:1:30: call to undeclared library function '__cospi' with type 'double (double)'; {ISO}")
}
