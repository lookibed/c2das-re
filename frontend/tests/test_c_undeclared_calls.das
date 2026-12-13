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
    if (empty(library)) {
        c_parser_open_source(p, mem, files[0]._0, array<string>(), array<string>(), msvc, -1l, features_path(msvc ? "msvc" : "linux"))
    } else {
        // a library folder's files come through line markers, read as `types_of` of test_c_types reads them
        c_parser_open_text(p, files[0]._1, files[0]._0, msvc)
    }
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
    // queue row 259: Dumper A converts it (record row259a1-fd838bc4-s1 conv_main a.*.d_gnone_ign.json); Dumper C does not type clang's implicit `int ()` yet
    both(t, "d_gnone_ign.c", "{IGN}int main(void) \{ return g(); \}\n", "error: d_gnone_ign.c:2:25: a call of 'g', which clang declares implicitly as 'int ()' here, is not typed yet")
}

[test(description = "after an own header: where the group is an error the call keeps the own header's refusal (clang 22.1.8 errs there too, probe h_abs_plain), and where it is ignored a C library function clang knows converts as without the header (probe h_abs_ign)")]
def test_after_own_header(t : T?) {
    let lib = "# 1 \"/lib/h.h\" 1\nint puts(const char *);\n# 2 \"t.c\" 2\n"
    // clang refuses: h_abs_plain 2:25 (clang's text there; the own header's refusal names its gap)
    both(t, "t.c", "{lib}{ABS_MAIN}", "error: t.c:2:25: the identifier 'abs', which no own header declares, is not typed yet", "/lib/")
    both(t, "t.c", "{lib}{IGN}{ABS_MAIN}", ABS_CALL, "/lib/")
}
