options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_ir.das
require ../c_diag_state.das

//! `frontend/c_diag_state.das`: clang's state of a warning group at a token, each rule held through
//! the chained comparison, `-Wparentheses` that clang 22.1.8 maps to an error by default, under both
//! dialects and the project's flags (`-w`): every refused arm is clang's error at its place, every
//! converted arm a unit clang accepts with no diagnostic (probes of record a.7a1-39029253-auditfix).

// expression `x` as clang groups it: an operator its operands, a conversion its operand
def private grouped(x : CirExpr?) : string {
    return "-" if (x == null)
    if (x.e == "cast") {
        return grouped(x.a)
    } elif (x.e == "ref") {
        return x.name
    } elif (x.e == "int_lit") {
        return x.v
    } elif (x.e == "call") {
        return "call"
    }
    return "{x.op}({grouped(x.a)}, {grouped(x.b)})"
}

// the files `files` read with the first as the main file, the folders `search` from `system_from`
// on system ones, preprocessed with the dialect's feature table and built: per function, each
// `return` and initialized local's value as clang groups it, ` ; ` between; or `error: ` and the
// builder's error
def private built(files : array<tuple<string; string>>; msvc : bool; search : array<string>; system_from : int) : string {
    var mem = new PpMemoryProvider()
    for (f in files) {
        mem->add(f._0, f._1)
    }
    var p : CParser
    c_parser_open_source(p, mem, files[0]._0, array<string>(), search, msvc, -1l, features_path(msvc ? "msvc" : "linux"), system_from)
    let u = c_unit(p)
    return "parse error: {p.err}" if (p.failed)
    var r = new CIr
    c_ir_open(*r, msvc ? target_llp64_msvc() : target_lp64_linux(), "")
    var out : array<string>
    if (c_ir_unit(*r, p, u)) {
        for (d in r.tu.decls) {
            continue if (d.k != "func" || d.body == null)
            for (st in d.body.body) {
                if (st.s == "return") {
                    out |> push(grouped(st.e))
                } elif (st.s == "decl" && st.init != null) {
                    out |> push("{st.name}={grouped(st.init)}")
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

// `built` under both dialects, each held to `expected`
def private both(t : T?; files : array<tuple<string; string>>; expected : string; search : array<string> = array<string>(); system_from : int = -1) {
    t |> equal(built(files, false, search, system_from), expected)
    t |> equal(built(files, true, search, system_from), expected)
}

let F = "int f(int a, int b, int c) \{ return a < b < c; \}"
let CHAINED = "chained comparison 'X < Y < Z' does not behave the same as a mathematical expression"
let GROUPED = "lt(lt(a, b), c)"

[test(description = "the audit's forms: an `ignored` pragma (clang and GCC namespaces), a `warning` one under -w, `ignored -Weverything`, `_Pragma`, a line marker's flag 3, `#pragma GCC system_header`, an -isystem folder leave the chained comparison a comparison of a comparison; push / ignored / pop restores the error (clang 22.1.8, both triples: probes g01-g09)")]
def test_audit_forms(t : T?) {
    both(t, [("g01_pragma_ign.c", "#pragma clang diagnostic ignored \"-Wparentheses\"\n{F}\n")], GROUPED)
    both(t, [("g02_pragma_gcc.c", "#pragma GCC diagnostic ignored \"-Wparentheses\"\n{F}\n")], GROUPED)
    both(t, [("g03_pragma_warn.c", "#pragma clang diagnostic warning \"-Wparentheses\"\n{F}\n")], GROUPED)
    // clang refuses g at 5:43 only (probe g04): the pop restores the error, f is converted
    both(t, [("g04_pragma_push.c", "#pragma clang diagnostic push\n#pragma clang diagnostic ignored \"-Wparentheses\"\n{F}\n#pragma clang diagnostic pop\nint g(int a, int b, int c) \{ return a < b < c; \}\n")],
         "error: g04_pragma_push.c:5:43: {CHAINED}")
    both(t, [("g05_sysheader.c", "# 1 \"sys.h\" 3\nstatic int f(int a, int b, int c) \{ return a < b < c; \}\n# 3 \"g05.c\"\nint main(void) \{ return f(1,2,3); \}\n")], "{GROUPED} ; call")
    both(t, [("g06_pragma_everything.c", "#pragma clang diagnostic ignored \"-Weverything\"\n{F}\n")], GROUPED)
    both(t, [("g07_pragma_operator.c", "_Pragma(\"clang diagnostic ignored \\\"-Wparentheses\\\"\")\n{F}\n")], GROUPED)
    let sysh = "#pragma GCC system_header\nstatic int hf(int a, int b, int c) \{ return a < b < c; \}\n"
    both(t, [("g08_pragma_syshdr.c", "#include \"inc/sysh.h\"\nint main(void) \{ return hf(1,2,3); \}\n"), ("inc/sysh.h", sysh)], "{GROUPED} ; call")
    both(t, [("g09_isystem.c", "#include <sysh2.h>\nint main(void) \{ return hf(1,2,3); \}\n"), ("isys/sysh2.h", "static int hf(int a, int b, int c) \{ return a < b < c; \}\n")],
         "{GROUPED} ; call", ["isys"], 0)
}

// `F` after the diagnostic pragma `action` of option `option`, as file `name`
def private after_pragma(name, action, option : string) : array<tuple<string; string>> => <- [(name, "#pragma clang diagnostic {action} \"{option}\"\n{F}\n")]

[test(description = "the severities and the groups: `error` and `fatal` keep the error, `warning` silences it under -w; `-Wall` and `-Weverything` hold -Wparentheses, `-Wmost`, `-Wextra` and the subgroup `-Wparentheses-equality` do not; the `-Wno-` and `-Werror=` spellings and an unknown group are no group, a pragma with a token after its option does not act; `error -Weverything` and `error -Wall` after `ignored` restore the error (clang 22.1.8, both triples: probes d01-d13, d26, d32, d35)")]
def test_severities_and_groups(t : T?) {
    // clang refuses: d01 2:43
    both(t, after_pragma("d01_error.c", "error", "-Wparentheses"), "error: d01_error.c:2:43: {CHAINED}")
    // clang refuses: d02 2:43, a fatal error
    both(t, after_pragma("d02_fatal.c", "fatal", "-Wparentheses"), "error: d02_fatal.c:2:43: {CHAINED}")
    both(t, after_pragma("d03_ign_all.c", "ignored", "-Wall"), GROUPED)
    // clang refuses: d04 2:43, -Wmost does not hold -Wparentheses
    both(t, after_pragma("d04_ign_most.c", "ignored", "-Wmost"), "error: d04_ign_most.c:2:43: {CHAINED}")
    // clang refuses: d05 2:43, -Wextra does not hold -Wparentheses
    both(t, after_pragma("d05_ign_extra.c", "ignored", "-Wextra"), "error: d05_ign_extra.c:2:43: {CHAINED}")
    both(t, after_pragma("d06_warn_all.c", "warning", "-Wall"), GROUPED)
    // clang refuses: d07 2:43, a subgroup does not hold its parent
    both(t, after_pragma("d07_ign_subgroup.c", "ignored", "-Wparentheses-equality"), "error: d07_ign_subgroup.c:2:43: {CHAINED}")
    // clang refuses: d08 2:43, `-Wno-parentheses` is no group in a pragma
    both(t, after_pragma("d08_ign_noform.c", "ignored", "-Wno-parentheses"), "error: d08_ign_noform.c:2:43: {CHAINED}")
    // clang refuses: d09 2:43, `-Werror=parentheses` is no group in a pragma
    both(t, after_pragma("d09_ign_errorform.c", "ignored", "-Werror=parentheses"), "error: d09_ign_errorform.c:2:43: {CHAINED}")
    both(t, after_pragma("d10_warn_every.c", "warning", "-Weverything"), GROUPED)
    // clang refuses: d11 2:43
    both(t, after_pragma("d11_error_every.c", "error", "-Weverything"), "error: d11_error_every.c:2:43: {CHAINED}")
    // clang refuses: d12 2:43, an unknown group is ignored
    both(t, after_pragma("d12_unknown.c", "ignored", "-Wnosuchgroup"), "error: d12_unknown.c:2:43: {CHAINED}")
    // clang refuses: d13 3:43, the later pragma wins
    both(t, [("d13_ign_then_error.c", "#pragma clang diagnostic ignored \"-Wparentheses\"\n#pragma clang diagnostic error \"-Wparentheses\"\n{F}\n")],
         "error: d13_ign_then_error.c:3:43: {CHAINED}")
    both(t, [("d26_gcc_warning.c", "#pragma GCC diagnostic warning \"-Wparentheses\"\n{F}\n")], GROUPED)
    // clang refuses: d32 2:43, the pragma with a token after its option does not act
    both(t, [("d32_trailing_token.c", "#pragma clang diagnostic ignored \"-Wparentheses\" junk\n{F}\n")], "error: d32_trailing_token.c:2:43: {CHAINED}")
    // clang refuses: d35 3:43
    both(t, [("d35_error_all.c", "#pragma clang diagnostic ignored \"-Wparentheses\"\n#pragma clang diagnostic error \"-Wall\"\n{F}\n")],
         "error: d35_error_all.c:3:43: {CHAINED}")
}

[test(description = "push and pop: a pop with no push changes nothing, a nested push's pop restores the state its push saw, a pop restores an `ignored` set before the push, an extra pop is no pop; push and pop in two included files act at their places in the unit (clang 22.1.8, both triples: probes d14-d16, d31, d33)")]
def test_push_and_pop(t : T?) {
    // clang refuses: d14 2:43
    both(t, [("d14_pop_no_push.c", "#pragma clang diagnostic pop\n{F}\n")], "error: d14_pop_no_push.c:2:43: {CHAINED}")
    // clang refuses: d15 5:43
    both(t, [("d15_nested_push.c", "#pragma clang diagnostic push\n#pragma clang diagnostic push\n#pragma clang diagnostic ignored \"-Wparentheses\"\n#pragma clang diagnostic pop\n{F}\n#pragma clang diagnostic pop\n")],
         "error: d15_nested_push.c:5:43: {CHAINED}")
    both(t, [("d16_pop_restores_ignored.c", "#pragma clang diagnostic ignored \"-Wparentheses\"\n#pragma clang diagnostic push\n#pragma clang diagnostic error \"-Wparentheses\"\n#pragma clang diagnostic pop\n{F}\n")], GROUPED)
    // clang refuses: d31 5:43
    both(t, [("d31_extra_pop.c", "#pragma clang diagnostic push\n#pragma clang diagnostic ignored \"-Wparentheses\"\n#pragma clang diagnostic pop\n#pragma clang diagnostic pop\n{F}\n")],
         "error: d31_extra_pop.c:5:43: {CHAINED}")
    // clang refuses: d33 4:43, g after the pop; f between the two files is converted
    both(t, [("d33_push_pop_across_files.c", "#include \"inc2/push.h\"\n{F}\n#include \"inc2/pop.h\"\nint g(int a, int b, int c) \{ return a < b < c; \}\n"),
             ("inc2/push.h", "#pragma clang diagnostic push\n#pragma clang diagnostic ignored \"-Wparentheses\"\n"), ("inc2/pop.h", "#pragma clang diagnostic pop\n")],
         "error: d33_push_pop_across_files.c:4:43: {CHAINED}")
}

[test(description = "the place: a `_Pragma` a macro writes, a pragma in an included file for its includer after it, a pragma between two lines of a body, a `_Pragma` before the outer operator or the inner one on the same line silence what follows; after the outer operator it does not (clang 22.1.8, both triples: probes d17-d19b, d20-d22)")]
def test_pragma_places(t : T?) {
    both(t, [("d17_pragma_macro.c", "#define OFF _Pragma(\"clang diagnostic ignored \\\"-Wparentheses\\\"\")\nOFF\n{F}\n")], GROUPED)
    both(t, [("d18_pragma_in_include.c", "#include \"inc/off.h\"\n{F}\n"), ("inc/off.h", "#pragma clang diagnostic ignored \"-Wparentheses\"\n")], GROUPED)
    // clang refuses: d19 2:17, the line before the pragma
    both(t, [("d19_in_body.c", "int f(int a, int b, int c) \{\n  int x = a < b < c;\n#pragma clang diagnostic ignored \"-Wparentheses\"\n  int y = a < b < c;\n  return x + y;\n\}\n")],
         "error: d19_in_body.c:2:17: {CHAINED}")
    both(t, [("d19b_in_body.c", "int f(int a, int b, int c) \{\n#pragma clang diagnostic ignored \"-Wparentheses\"\n  int y = a < b < c;\n  return y;\n\}\n")], "y={GROUPED} ; y")
    let off = "_Pragma(\"clang diagnostic ignored \\\"-Wparentheses\\\"\")"
    both(t, [("d20_same_line_before_op.c", "int f(int a, int b, int c) \{ return a < b {off} < c; \}\n")], GROUPED)
    // clang refuses: d21 1:43, the pragma stands after the outer operator
    both(t, [("d21_same_line_after_op.c", "int f(int a, int b, int c) \{ return a < b < {off} c; \}\n")], "error: d21_same_line_after_op.c:1:43: {CHAINED}")
    both(t, [("d22_same_line_before_inner.c", "int f(int a, int b, int c) \{ return a {off} < b < c; \}\n")], GROUPED)
}

[test(description = "system headers: the state is the expansion place's, so a system header's macro whose body chains the comparison, or whose result is the left operand, errs at its use in a user file; a pragma `error` in a system header does not err there; a line marker back to a user file restores the error; a pragma a system header's lines hold acts after them (clang 22.1.8, both triples: probes d23, d24, d30, d34, d36)")]
def test_system_headers(t : T?) {
    let sysmac = "#pragma GCC system_header\n#define CH(x, y, z) x < y < z\n#define LT(x, y) x < y\n#define ID(x) x\n"
    // clang refuses: d23 2:37, the use of the system header's macro
    both(t, [("d23_sys_macro_body.c", "#include \"inc/sysmac.h\"\nint f(int a, int b, int c) \{ return CH(a, b, c); \}\n"), ("inc/sysmac.h", sysmac)],
         "error: d23_sys_macro_body.c:2:37: {CHAINED}")
    // clang refuses: d24 2:46, the outer operator in the user file
    both(t, [("d24_sys_macro_left.c", "#include \"inc/sysmac.h\"\nint f(int a, int b, int c) \{ return LT(a, b) < c; \}\n"), ("inc/sysmac.h", sysmac)],
         "error: d24_sys_macro_left.c:2:46: {CHAINED}")
    // clang refuses: d30 at the user file's line marker place d30.c:3:43
    both(t, [("d30_sys_then_user.c", "# 1 \"sys.h\" 3\nstatic int h(int a, int b, int c) \{ return a < b < c; \}\n# 3 \"d30.c\"\n{F}\n")], "error: d30.c:3:43: {CHAINED}")
    let syserr = "#pragma GCC system_header\n#pragma clang diagnostic error \"-Wparentheses\"\nstatic int hf(int a, int b, int c) \{ return a < b < c; \}\n"
    both(t, [("d34_sys_pragma_error.c", "#include \"inc/syserr.h\"\nint main(void) \{ return hf(1, 2, 3); \}\n"), ("inc/syserr.h", syserr)], "{GROUPED} ; call")
    both(t, [("d36_sys_pragma_leaks.c", "# 1 \"sys.h\" 3\n#pragma clang diagnostic ignored \"-Wparentheses\"\n# 3 \"d36.c\"\n{F}\n")], GROUPED)
}

[test(description = "the state itself: the group's default where no pragma acts, `warning` and `ignored` apart, a system header's line ignored whatever the default")]
def test_state_values(t : T?) {
    var mem = new PpMemoryProvider()
    mem->add("main.c", "#include \"s.h\"\nint a;\n#pragma clang diagnostic warning \"-Wparentheses\"\nint b;\n#pragma clang diagnostic ignored \"-Wall\"\nint c;\n")
    mem->add("s.h", "#pragma GCC system_header\nint s;\n")
    var p : CParser
    c_parser_open_source(p, mem, "main.c", array<string>(), array<string>(), false, -1l, features_path("linux"))
    t |> success(!p.failed, p.err)
    // the tokens: `int s ;` of the header, then `int a ;`, `int b ;`, `int c ;`
    t |> equal(c_warning_state(p.unit, "parentheses", 1, CDiagState.error), CDiagState.ignored)
    t |> equal(c_warning_state(p.unit, "parentheses", 1, CDiagState.warning), CDiagState.ignored)
    t |> equal(c_warning_state(p.unit, "parentheses", 4, CDiagState.error), CDiagState.error)
    t |> equal(c_warning_state(p.unit, "parentheses", 4, CDiagState.warning), CDiagState.warning)
    t |> equal(c_warning_state(p.unit, "parentheses", 7, CDiagState.error), CDiagState.warning)
    t |> equal(c_warning_state(p.unit, "parentheses", 10, CDiagState.error), CDiagState.ignored)
}

[test(description = "the group tree of clang 22.1.8 (`diagtool tree`): -WCL4 holds -Wall, which holds -Wparentheses; `ignored` or `warning` on -WCL4 silences the chained comparison, and the last acting pragma wins whether it names the parent or the child (clang 22.1.8, both triples: probes m01-m03 of audit a7a1-0b4a36e0, o02)")]
def test_group_tree(t : T?) {
    both(t, [("m01_cl4.c", "#pragma clang diagnostic ignored \"-WCL4\"\n{F}\n")], GROUPED)
    both(t, [("m02_cl4_warning.c", "#pragma clang diagnostic warning \"-WCL4\"\n{F}\n")], GROUPED)
    // clang refuses: m03 3:43, the parent's error after the child's ignored
    both(t, [("m03_cl4_error_after_ign.c", "#pragma clang diagnostic ignored \"-Wparentheses\"\n#pragma clang diagnostic error \"-WCL4\"\n{F}\n")],
         "error: m03_cl4_error_after_ign.c:3:43: {CHAINED}")
    // clang refuses: o02 3:43, the child's error after the parent's ignored
    both(t, [("o02_parent_ign_child_error.c", "#pragma clang diagnostic ignored \"-WCL4\"\n#pragma clang diagnostic error \"-Wparentheses\"\n{F}\n")],
         "error: o02_parent_ign_child_error.c:3:43: {CHAINED}")
}

// the state of `group` at the name declared after each of `parents`' `ignored` pragmas, each in a push and
// pop of its own, then at a name after the last pop: the states joined by blanks
def private states_under(group : string; parents : array<string>) : string {
    var mem = new PpMemoryProvider()
    let blocks = join([for (g in parents); "#pragma clang diagnostic push\n#pragma clang diagnostic ignored \"-W{g}\"\nint x;\n#pragma clang diagnostic pop\n"], "")
    mem->add("main.c", blocks + "int z;\n")
    var p : CParser
    c_parser_open_source(p, mem, "main.c", array<string>(), array<string>(), false, -1l, features_path("linux"))
    return "parse error: {p.err}" if (p.failed)
    return join([for (k in range(length(parents) + 1)); "{c_warning_state(p.unit, group, k * 3 + 1, CDiagState.error)}"], " ")
}

[test(description = "the rows of the next groups: -Wimplicit-function-declaration is held by -WCL4, -Wall, -Wimplicit and -Wmost, -Wint-conversion by -Wconversion, -Wint-conversions and -Wnon-gcc; an `ignored` pragma on each silences it, the state after its pop is the default; -Wall and -Wmost do not hold -Wint-conversion (clang 22.1.8, both triples: probes t_ifd_*, t_ic_*, t_ic_neg_*)")]
def test_next_groups(t : T?) {
    t |> equal(states_under("implicit-function-declaration", ["CL4", "all", "implicit", "most"]), "ignored ignored ignored ignored error")
    t |> equal(states_under("int-conversion", ["conversion", "int-conversions", "non-gcc"]), "ignored ignored ignored error")
    t |> equal(states_under("int-conversion", ["all", "most"]), "error error error")
}
