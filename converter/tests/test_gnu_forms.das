options gen2
// the pipeline parses clang's JSON dump below the test's own frames
options stack = 1048576
require dastest/testing_boost public
require strings
require daslib/fio
require daslib/strings_boost
require ../pipeline.das
require ../tiers.das
require ../dumper_a.das

//! The GNU forms P7.6 lowers: a case range is a pair of tests in the condition's type under every
//! switch dispatch, `__alignof__` is clang's value, a `typeof` inside a declarator is the type
//! libclang resolves, `__extension__` is its operand, `__builtin_classify_type`,
//! `__builtin_types_compatible_p` and `__builtin_choose_expr` are what clang folded or chose, the
//! checked arithmetic builtins are calls of `c_runtime/c_builtins`. Each fixture prints what its native build
//! prints; the text carries each form, and what the lowering refuses names the construct.

let FIXTURES = "converter/tests/fixtures"

var work_root : string

def work_dir(name : string) : string {
    if (empty(work_root)) {
        var dir_error : string
        work_root = create_temp_directory("c2das_gnu_forms", dir_error)
    }
    return path_join(work_root, name)
}

def has_text(t : T?; text, needle : string) {
    t |> success(text |> contains(needle), "missing `{needle}` in:\n{text}")
}

// fixture `name` converted under `switch_dispatch` prints what its native build prints: its das text
def same_as_native(t : T?; name, switch_dispatch : string) : string =>
    file_as_native(t, "{FIXTURES}/{name}.c", name, switch_dispatch)

// C file `c_path` converted under `switch_dispatch` in work folder `name` prints what its native
// build prints: its das text
def file_as_native(t : T?; c_path, name, switch_dispatch : string) : string {
    let native = native_run(default_clang(), ["-w", "-funsigned-char"], c_path, work_dir("{name}_native"), 60.0)
    t |> success(native.built && native.rc == 0, native.output)
    let work = work_dir("{name}_{switch_dispatch}")
    let res <- convert(c_path, work, "linux", "", "", "", "", "", switch_dispatch)
    t |> equal(res.ok, true, res.error)
    var out : string
    let rc = run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, native.rc, out)
    t |> equal(out, native.output)
    return res.das_text
}

// `source` as `<name>.c` under the work root, converted for `target`
def converted_source(name, source : string; target : string = "linux") : ConvertResult {
    let dir = work_dir(name)
    mkdir(dir)
    let c_path = path_join(dir, "{name}.c")
    fwrite(c_path, source)
    return <- convert(c_path, dir, target)
}

// `source` as `<name>.c` under the work root runs as its native build does
def typeof_as_native(t : T?; name, source : string) {
    let dir = work_dir(name)
    mkdir(dir)
    let c_path = path_join(dir, "{name}.c")
    fwrite(c_path, source)
    file_as_native(t, c_path, name, "")
}

// `source` converts and exits 0 under the interpreter: its das text
def runs_clean(t : T?; name, source : string) : string {
    let res <- converted_source(name, source)
    t |> equal(res.ok, true, "{name}: {res.error}")
    var out : string
    let rc = run_tier(res.das_path, "interp", work_dir(name), out, CONVERTED_MODULES, 600.0)
    t |> equal(rc, 0, out)
    return res.das_text
}

def rejects(t : T?; name, source, needle : string; target : string = "linux") {
    let res <- converted_source(name, source, target)
    t |> equal(res.ok, false, "{name} converted:\n{res.das_text}")
    t |> success(res.error |> contains(needle), "{name}: `{needle}` not in `{res.error}`")
}

// the text of function `name` in das module `text`
def function_text(text, name : string) : string {
    let head = text |> find("def {name}(")
    return head < 0 ? "" : slice(text, head, text |> find("\n\}\n", head))
}

[test]
def test_case_ranges(t : T?) {
    t |> run("chain: a range is two tests in the condition's type, in the if-chain, the flag loop and the open switch") @(t : T?) {
        let text = same_as_native(t, "p7_case_ranges", "chain")
        // alone it is bare, beside another label of its group it takes parentheses
        has_text(t, text, "    if (_cond >= 1 && _cond <= 5) \{\n        return 10\n    \} elif (_cond == 7 || (_cond >= 9 && _cond <= 11)) \{\n")
        // both ends characters keep their spelling; one a number, both are numbers
        has_text(t, text, "    \} elif (_cond >= 'a' && _cond <= 'f') \{\n")
        has_text(t, text, "    \} elif (_cond >= 48 && _cond <= 57) \{\n")
        // the flag loop: a flag line, default's match-none test, a plain group
        has_text(t, text, "        _flag ||= _cond >= -3 && _cond <= -1\n")
        has_text(t, text, "        _flag ||= !((_cond >= -3 && _cond <= -1) || _cond == 0 || (_cond >= 4 && _cond <= 4) || (_cond >= 20 && _cond <= 29) || _cond == 40)\n")
        has_text(t, text, "        if ((_cond >= 20 && _cond <= 29) || _cond == 40) \{\n")
        // a `uint64` end past `int64` is its decimal digits, a plain case's too
        has_text(t, text, "    \} elif (_cond >= 1000000000000000000ul && _cond <= 9999999999999999999ul) \{\n")
        has_text(t, text, "    \} elif (_cond == 18446744073709551615ul) \{\n")
        has_text(t, text, "    if (_cond >= 2147483648u && _cond <= 4294967295u) \{\n")
        // the ends are held in the controlling type; an empty range is no label
        has_text(t, text, "    if (_cond >= -2147483647 - 1 && _cond <= -2) \{\n")
        has_text(t, text, "    \} elif (_cond >= 4294967293u && _cond <= 4294967294u) \{\n")
        has_text(t, function_text(text, "falls"), "        case(1) \{\n            r += 1\n            r += 10\n            break\n")
        // an enum compares by value
        has_text(t, text, "    if (int(_cond) >= 1 && int(_cond) <= 3) \{\n")
        // the open switch: a goto on the range, the label naming it
        has_text(t, text, "    \} elif (_cond >= 5 && _cond <= 9) \{\n        goto label 3\n")
        has_text(t, text, "    label 3:  // case 5 ... 9\n")
        // a re-dispatch tests its goto variable: no value of the condition is a sentinel
        has_text(t, text, "    let _cond = x\n    var _goto = 0\n")
        has_text(t, text, "        if (_goto == 0 && _cond >= 1 && _cond <= 3) \{\n")
        // no `c_switch` arm spells a range; the switch inside one is its own, and the outer one's
        // ranges are back after it
        t |> success(!(function_text(text, "chain") |> contains("c_switch")) && !(function_text(text, "wide") |> contains("c_switch")), text)
        has_text(t, text, "            c_switch(y) \{\n")
        has_text(t, function_text(text, "nested"), "        _flag ||= _cond >= 3 && _cond <= 4\n")
        // and after an inner switch with ranges of its own
        has_text(t, function_text(text, "nested"), "            if (_cond3 >= 0 && _cond3 <= 1) \{\n")
        has_text(t, function_text(text, "nested"), "        if (_cond >= 5 && _cond <= 6) \{\n")
    }
    t |> run("goto and table: a switch with a range takes no jump table, however dense its other cases") @(t : T?) {
        for (mode in ["goto", "table"]) {
            let text = same_as_native(t, "p7_case_ranges", mode)
            let dense = function_text(text, "dense")
            has_text(t, dense, "    \} elif (_cond >= 8 && _cond <= 9) \{\n        return 108\n")
            t |> success(!(dense |> contains("goto")), dense)
        }
    }
    rmdir_rec(work_root)
    work_root = ""
}

// the labels Sema folds above a `__builtin_constant_p`, which libclang folds over the overwritten preprocessed text
def case_labels_sema(t : T?) {
    t |> run("a label whose `__builtin_constant_p` sits under a builtin or an `offsetof` is Sema's fold of the source with each call's text its answer, in the label, a macro's body or a macro naming the builtin alone") @(t : T?) {
        let sema_text = same_as_native(t, "p7_case_constant_p_sema", "chain")
        has_text(t, function_text(sema_text, "builtin"), "_cond == 12")
        has_text(t, function_text(sema_text, "builtin"), "_cond == 102")
        has_text(t, function_text(sema_text, "builtin"), "_cond == 104")
        has_text(t, function_text(sema_text, "builtin"), "_cond == 112")
        has_text(t, function_text(sema_text, "builtin"), "_cond == 122")
        has_text(t, function_text(sema_text, "builtin"), "_cond == 131")
        has_text(t, function_text(sema_text, "builtin"), "_cond == 232")
        has_text(t, function_text(sema_text, "member"), "        case(14) \{\n")
        has_text(t, function_text(sema_text, "member"), "        case(92) \{\n")
    }
    t |> run("a `__builtin_constant_p` of an address into a string literal is 1 at its first character alone, in a label, under a builtin and in ordinary code") @(t : T?) {
        same_as_native(t, "p7_case_constant_p_strings", "chain")
    }
    t |> run("one label expanding one macro body's `__builtin_constant_p` twice under two answers is each expansion's answer") @(t : T?) {
        typeof_as_native(t, "case_body_twice", "#include <stdio.h>\n#define W(x) (__builtin_popcount(__builtin_constant_p(x) + 6))\nint f(int v) \{ switch (v) \{ case W(v) + W(3) * 10: return 1; \} return 0; \}\nint main(void) \{ printf(\"%d %d\\n\", f(32), f(22)); return 0; \}\n")
    }
    t |> run("a label's call in a macro's body the unit expands outside the labels too (an array bound, an attribute, another macro's body) is Sema's fold, and that expansion keeps its own answer") @(t : T?) {
        let switched = "int f(int v, int sel) \{ switch (sel) \{ case __builtin_offsetof(struct S, a[M(v)]) + 10: return 1; \} return -1; \}\nint main(void) \{ printf(\"%d %d %d %d\\n\", f(1, 13), f(1, 15), f(1, 12), (int)sizeof(struct S)); return 0; \}\n"
        let body = "#include <stdio.h>\n#define M(x) (__builtin_constant_p(x) + 1)\n"
        typeof_as_native(t, "case_body_bound", body + "struct S \{ char pad[M(3)]; char a[4]; \};\n" + switched)
        // the attribute's record is marshal-only, which its sidecar lists
        same_as_native(t, "p7_case_cp_attribute", "chain")
        typeof_as_native(t, "case_body_nested", body + "#define N M(3)\nstruct S \{ char pad[N]; char a[4]; \};\n" + switched)
    }
    t |> run("a label's call in a macro's body another macro's body names converts where the unit expands both inside labels alone") @(t : T?) {
        typeof_as_native(t, "case_body_named", "#include <stdio.h>\n#define CPH(x) __builtin_constant_p(x)\n#define POPH(x) __builtin_popcount(CPH(x) + 6)\nint f(int v) \{ switch (v) \{ case POPH(v) + 130: return 1; case POPH(3) + 140: return 2; \} return 0; \}\nint main(void) \{ printf(\"%d %d\\n\", f(132), f(143)); return 0; \}\n")
    }
}

// the label calls the preprocessed text overwrites: the context operators over them, the macros naming them, and
// the macros' bodies other code expands too
def case_labels_arms(t : T?) {
    t |> run("a label's call under `!`, `&&`, a string-conditioned `?:` and `__builtin_expect`, and in a body two macros name and a third names both, is clang's value; a longer word holding the macro's name names it not") @(t : T?) {
        same_as_native(t, "p7_case_constant_p_arms", "chain")
    }
    t |> run("a label's call as the left operand of `&&` or `||` that decides it is the label's value, never the right operand's") @(t : T?) {
        same_as_native(t, "p7_case_constant_p_short", "chain")
    }
    t |> run("a label's call in a macro's body the unit expands in a case's body, in a header whose offsets meet the label's, or under a range whose ends two files spell is Sema's fold, and the other expansion keeps its own answer") @(t : T?) {
        same_as_native(t, "p7_case_body_switch", "chain")
        same_as_native(t, "p7_case_own_file", "chain")
        same_as_native(t, "p7_case_ends_files", "chain")
    }
    t |> run("a label's call in a macro's body an array bound or an enumerator expands through another macro's argument, a paste, a rescan, an alias or an enumerator is Sema's fold, and the other expansion keeps its own answer") @(t : T?) {
        for (name in ["p7_case_cp_apply_arg", "p7_case_cp_paste", "p7_case_cp_rescan", "p7_case_cp_alias", "p7_case_cp_enum_apply", "p7_case_cp_enum_bound"]) {
            same_as_native(t, name, "chain")
        }
    }
    t |> run("a label's call in a file's text a record's bound also includes, through a macro naming the builtin, through a parenthesized callee, or over a record a macro-argument `#pragma pack` lays out is Sema's fold") @(t : T?) {
        for (name in ["p7_case_cp_def_bound", "p7_case_cp_name_macro", "p7_case_cp_paren_callee", "p7_case_cp_pragma_pack"]) {
            same_as_native(t, name, "chain")
        }
    }
}

[test]
def test_case_labels(t : T?) {
    // the fixture prints what its native build prints
    let text = same_as_native(t, "p7_case_labels", "chain")
    t |> run("a cast narrows a case label and the label is converted to the controlling type") @(t : T?) {
        has_text(t, function_text(text, "narrow"), "        case(-1) \{\n")
        has_text(t, function_text(text, "narrow"), "        case(254) \{\n")
        has_text(t, function_text(text, "narrow"), "        case(0) \{\n")
        // an `int` label keeps its own value under `unsigned`, spelled as the source spells it; a
        // wider one is the value the controlling type holds
        has_text(t, function_text(text, "converted"), "        case(-1u) \{\n")
        has_text(t, function_text(text, "converted"), "        case(5u) \{\n")
    }
    t |> run("a label clang folds past its type's range under the GNU extension is the value clang folds, `/` and `%` alike") @(t : T?) {
        has_text(t, function_text(text, "folded"), "        case(-9223372036854775808l) \{\n")
        has_text(t, function_text(text, "folded"), "        case(0l) \{\n")
    }
    t |> run("one label text included in two switches under two macro values is each switch's value") @(t : T?) {
        let dir = work_dir("case_def_twice")
        mkdir(dir)
        fwrite(path_join(dir, "case_list.def"), "case BASE + 1: return 10;\ncase BASE + 2: return 20;\n")
        fwrite(path_join(dir, "case_def_twice.c"), "#include <stdio.h>\n#define BASE 0\nint f(int v) \{ switch (v) \{\n#include \"case_list.def\"\n\} return 0; \}\n#undef BASE\n#define BASE 100\nint g(int v) \{ switch (v) \{\n#include \"case_list.def\"\n\} return 0; \}\nint main(void) \{ printf(\"%d %d %d %d\\n\", f(1), f(2), g(101), g(102)); return 0; \}\n")
        file_as_native(t, path_join(dir, "case_def_twice.c"), "case_def_twice", "")
    }
    t |> run("two labels of one macro expanded inside another macro are each their own value") @(t : T?) {
        let dir = work_dir("case_nested_macro")
        mkdir(dir)
        fwrite(path_join(dir, "case_nested_macro.c"), "#include <stdio.h>\n#define C(x) case x: r += x; break;\n#define TWO C(1) C(2)\nint f(int v) \{ int r = 0; switch (v) \{ TWO default: r = -1; \} return r; \}\nint main(void) \{ printf(\"%d %d %d\\n\", f(1), f(2), f(3)); return 0; \}\n")
        file_as_native(t, path_join(dir, "case_nested_macro.c"), "case_nested_macro", "")
    }
    t |> run("labels written in a file outside the program's folder are clang's values") @(t : T?) {
        let dir = work_dir("case_outside")
        mkdir(dir)
        mkdir(path_join(dir, "prog"))
        mkdir(path_join(dir, "shared"))
        fwrite(path_join(dir, "shared/ops.def"), "case 1: return 10;\ncase 2: return 20;\n")
        fwrite(path_join(dir, "prog/case_outside.c"), "#include <stdio.h>\nint f(int v) \{ switch (v) \{\n#include \"../shared/ops.def\"\n\} return 0; \}\nint main(void) \{ printf(\"%d %d %d\\n\", f(1), f(2), f(3)); return 0; \}\n")
        file_as_native(t, path_join(dir, "prog/case_outside.c"), "case_outside", "")
    }
    t |> run("a label in a `typeof`, which libclang walks and the dump does not write, leaves the function's other labels their values") @(t : T?) {
        let dir = work_dir("case_typeof_walk")
        mkdir(dir)
        fwrite(path_join(dir, "case_typeof_walk.c"), "#include <stdio.h>\nint f(int v) \{\n    typeof((\{ int r = 0; switch (v) \{ case 1: r = 1; break; \} r; \})) x = 0;\n    switch (v) \{ case 7: return 70; \}\n    return x;\n\}\nint main(void) \{ printf(\"%d %d\\n\", f(7), f(1)); return 0; \}\n")
        file_as_native(t, path_join(dir, "case_typeof_walk.c"), "case_typeof_walk", "")
    }
    t |> run("a label holding a `__builtin_constant_p` the evaluator alone cannot fold is the value of the constant context clang folds a label in") @(t : T?) {
        let cp_text = same_as_native(t, "p7_case_constant_p", "chain")
        has_text(t, function_text(cp_text, "plain"), "        case(40) \{\n")
        has_text(t, function_text(cp_text, "plain"), "        case(10) \{\n")
        has_text(t, function_text(cp_text, "plain"), "        case(21) \{\n")
        has_text(t, function_text(cp_text, "other"), "        case(11) \{\n")
        has_text(t, function_text(cp_text, "other"), "        case(41) \{\n")
    }
    case_labels_sema(t)
    case_labels_arms(t)
    t |> run("a label converted from an `__int128`, a type the dumper has none of, is clang's converted value, truncated past the controlling type") @(t : T?) {
        let src_text = same_as_native(t, "p7_case_source_types", "chain")
        has_text(t, function_text(src_text, "i128"), "        case(5) \{\n")
        has_text(t, function_text(src_text, "i128"), "        case(9) \{\n")
        has_text(t, function_text(src_text, "i128u"), "        case(-2u) \{\n")
    }
    t |> run("a signed label wider than its unsigned controlling type keeps its own value where that type's width holds it, as the source spells it") @(t : T?) {
        let src_text = same_as_native(t, "p7_case_source_types", "goto")
        has_text(t, function_text(src_text, "wide"), "-2u")
        has_text(t, function_text(src_text, "wide"), "-3u")
        has_text(t, function_text(src_text, "wide"), "3589934592u")
        has_text(t, function_text(src_text, "wide"), "4294967290u")
        t |> success(!(function_text(src_text, "wide") |> contains("4294967294u")), function_text(src_text, "wide"))
    }
    t |> run("one label text both in a type's `typeof` and in the body is the body's value: libclang's walk leaves the labels of a type's expressions unnumbered, as the dump does not write them") @(t : T?) {
        same_as_native(t, "p7_case_type_operands", "chain")
    }
    rmdir_rec(work_root)
    work_root = ""
}

[test]
def test_typed_expr_scopes(t : T?) {
    t |> run("one included expression under a typedef each function and block reads apart, in a range designator's and an overridden initializer's lists too, is its own scope's type") @(t : T?) {
        same_as_native(t, "p9_typed_expr_scopes", "")
    }
    t |> run("a `typeof` of a typedef-named anonymous record's object in a block naming another typedef by that name is the record, in a declaration, a pointer, an array, an expression and a `sizeof` operand") @(t : T?) {
        same_as_native(t, "p7_typeof_anon_tag", "")
    }
    rmdir_rec(work_root)
    work_root = ""
}

[test]
def test_ms_struct_layout(t : T?) {
    t |> run("an `ms_struct` record, by the attribute or `#pragma ms_struct`, has clang's layout under the linux target and under msvc, where it is the default") @(t : T?) {
        same_as_native(t, "p9_ms_struct", "")
        // msvc's sizes and offsets are clang's -fdump-record-layouts under x86_64-pc-windows-msvc
        let work = work_dir("p9_ms_struct_msvc")
        let res <- convert("{FIXTURES}/p9_ms_struct.c", work, "msvc")
        t |> equal(res.ok, true, res.error)
        var out : string
        t |> equal(run_tier(res.das_path, "interp", work, out, CONVERTED_MODULES, 600.0), 0, out)
        t |> equal(out, "24 3 -7 50 -200 9 16\n12 -2 1 77 8\n6 1 3 5 5\n16 8 1 1 -3 2\n24 4 12 1 2 6 1 -5\n12 8 1 -1 7 12 8 -1\n12 8\n")
    }
    rmdir_rec(work_root)
    work_root = ""
}

[test]
def test_gnu_keywords(t : T?) {
    t |> run("`__alignof__` is das's alignment where it is clang's value, else the value; `typeof` and `__extension__` leave no trace") @(t : T?) {
        let text = same_as_native(t, "p7_gnu_keywords", "")
        has_text(t, text, "int(uint64(typeinfo alignof(type<uint8>))), int(uint64(typeinfo alignof(type<double>)))")
        // an expression's is its type's
        has_text(t, text, "int(uint64(typeinfo alignof(type<S>))), int(uint64(typeinfo alignof(type<int[3]>)))")
        // a function's own alignment and an `aligned` typedef's are clang's values
        has_text(t, text, "int(uint64(256)), int(uint64(16)), int(uint64(typeinfo alignof(type<int[4]>)))")
        // two in one macro, each spelled by its own token
        has_text(t, text, "uint64(typeinfo alignof(type<int>)) + uint64(typeinfo alignof(type<double>))")
        // a whole `typeof` as the operand of `va_arg`, `sizeof` and `_Alignof`
        has_text(t, text, "double(uint64(typeinfo sizeof(type<double>))) + double(uint64(typeinfo alignof(type<int>)))")
        // `typeof` in a function type, a pointer and a macro's local
        has_text(t, text, "def private p7_gnu_keywords__twice(n : int) : int64 \{\n    let r : int64 = int64(n)\n")
        has_text(t, text, "    var p : int? = addr(arr[1])\n")
        has_text(t, text, "        var _t : S = s\n")
        has_text(t, text, "    let w : int64 = int64(arr[0]) * p7_gnu_keywords__big\n")
        has_text(t, text, "    return 0\n")
    }
    t |> run("`typeof` under a declarator: one spelling naming one type in two functions, an unnamed record, a cast; a name holding the word is no `typeof`") @(t : T?) {
        runs_clean(t, "typeof_same", "int f(void) \{ int x = 1; typeof(x) *p = &x; return *p; \}\nint g(void) \{ int x = 2; typeof(x) *p = &x; return *p; \}\nint main(void) \{ return f() + g() - 3; \}\n")
        runs_clean(t, "typeof_unnamed", "int main(void) \{ struct \{ int a; \} s = \{ 3 \}; typeof(s) *p = &s; return p->a - 3; \}\n")
        let cast_text = runs_clean(t, "typeof_cast", "struct S \{ int a; long b; \};\nint main(void) \{ struct S s = \{ 1, 2 \}; void *v = &s.b; const typeof(((struct S *)0)->b) *m = (typeof(s.b) *)v; return (int)*m - 2; \}\n")
        has_text(t, cast_text, "var m : int64? = reinterpret<int64?>(v)")
        // under a pointer to an array, and under a parameter of a function pointer's type
        runs_clean(t, "typeof_rows", "int main(void) \{ int x = 1; int rows[2] = \{ x, 2 \}; typeof(x) (*pa)[2] = &rows; return (*pa)[0] + (*pa)[1] - 3; \}\n")
        runs_clean(t, "typeof_param", "static long g = 2;\nstatic int take(long *p) \{ return (int) *p; \}\nint main(void) \{ int (*fp)(typeof(g) *) = take; return fp(&g) - 2; \}\n")
        runs_clean(t, "typeof_names", "typedef int _typeof; typedef int my_typeof_t; static int one(void) \{ return 1; \}\nint main(void) \{ _typeof (*fp)(void) = one; my_typeof_t v = 1; my_typeof_t *q = &v; return fp() - *q; \}\n")
    }
    t |> run("a `typeof` in a function type's parameters or result that no parameter list spells, and of an array or a function under a declarator, is the type clang resolves") @(t : T?) {
        same_as_native(t, "p7_typeof_fn_params", "")
        runs_clean(t, "typeof_array", "int main(void) \{ int arr[3] = \{ 1, 2, 3 \}; typeof(arr) *p = &arr; return (*p)[0] - 1; \}\n")
        // a `typeof`'s expression text holding `(unnamed ` is no record's location
        // a `va_arg`'s type is its expression's, libclang's, never another scope's reading of the spelling
        runs_clean(t, "typeof_va_arg", "#include <stdarg.h>\nint f(void) \{ int x = 1; typeof(x) *p = &x; return *p; \}\nstatic double g(int n, ...) \{ double x = 0; va_list ap; va_start(ap, n); x = *va_arg(ap, typeof(x) *); va_end(ap); return x; \}\nint main(void) \{ double d = 2.0; return f() + (int) g(1, &d) - 3; \}\n")
        runs_clean(t, "typeof_unnamed_text", "int main(void) \{ typeof(*\"(unnamed \") *p = 0; return p != 0; \}\n")
        runs_clean(t, "typeof_fn_pointer", "static int one(void) \{ return 1; \}\nint main(void) \{ int (*fp)(void) = one; typeof(fp) *pp = &fp; return (*pp)() - 1; \}\n")
    }
    t |> run("a record a `typeof`, a `sizeof`, a cast or a parameter list defines is a das struct, in a block too, where clang's dump writes no declaration of it") @(t : T?) {
        let text = same_as_native(t, "p7_typeof_records", "")
        // one definition for two variables is one struct
        has_text(t, text, "    var m : anon_16\n    var n : anon_16\n")
    }
    t |> run("a named record a `typeof` or a `sizeof` defines in a block hides a file-scope record of its tag to the end of its block or `for`") @(t : T?) {
        let text = same_as_native(t, "p7_typeof_shadowed_tags", "")
        has_text(t, text, "    var after : T = T(a = 40)\n")
    }
    t |> run("`sizeof` and `_Alignof` of a function type and of `void` are clang's GNU values, never a pointer's") @(t : T?) {
        let text = same_as_native(t, "p7_function_sizes", "")
        has_text(t, text, "cstr(\"sizeof %d %d %d %d %d\\n\"), 1, 1, 1, 1, 1)")
        // a function type's alignment is clang's 4, where das gives a function its pointer's 8
        has_text(t, text, "cstr(\"alignof %d %d %d %d\\n\"), int(uint64(4)), int(uint64(typeinfo alignof(type<void>))), int(uint64(4)),")
    }
    t |> run("a `typeof` of an object a `typeof` under a declarator declares is that object's type once, in a type operand, through a typedef and in every place a type is spelled") @(t : T?) {
        same_as_native(t, "p7_typeof_chains", "")
    }
    t |> run("a `typeof` whose spelling names two types in two scopes is libclang's type of each declaration and each type operand, a header's field and a block's variable included") @(t : T?) {
        let text = same_as_native(t, "p7_typeof_operands", "")
        has_text(t, text, "var p : int[3]? = addr(arr)")
        // the four shapes the lowering refused, each run as its native build
        let split = "int f(void) \{ int x = 1; typeof(x) *p = &x; return *p; \}\nint g(void) \{ char x = 2; typeof(x) *p = &x; return *p; \}\n"
        typeof_as_native(t, "typeof_split", split + "int main(void) \{ return f() + g() - 3; \}\n")
        let other_scope = "int f(void) \{ int x = 1; typeof(x) *p = &x; return *p; \}\n"
        typeof_as_native(t, "typeof_sizeof", other_scope + "int g(void) \{ double x = 0; return (int) sizeof(typeof(x)[3]); \}\nint main(void) \{ return f() + g() - 25; \}\n")
        typeof_as_native(t, "typeof_alignof", other_scope + "int g(void) \{ double x = 0; return (int) _Alignof(typeof(x)[3]); \}\nint main(void) \{ return f() + g() - 9; \}\n")
        // a header outside the program spells the same `typeof` for another type
        mkdir(work_dir("typeof_inc"))
        fwrite(path_join(work_dir("typeof_inc"), "ext.h"), "extern long gx;\nstruct E \{ typeof(gx) *p; \};\n")
        typeof_as_native(t, "typeof_header", "#include \"../typeof_inc/ext.h\"\nlong gx = 5;\nstatic void set(struct E *e) \{ e->p = &gx; \}\nint main(void) \{ struct E e; set(&e); double gx = 1.0; typeof(gx) *q = &gx; return (int) *e.p - 5 + (int) *q - 1; \}\n")
    }
    t |> run("what the lowering refuses, each naming the construct") @(t : T?) {
        // an empty range labels nothing, so its statement stands before the switch's first label
        rejects(t, "empty_range_first", "int main(void) \{ int x = 3; switch (x) \{ case 3 ... 2: return 9; case 3: return 0; default: return 1; \} \}\n", "a statement before the first case label is unreachable; not lowered")
    }
    rmdir_rec(work_root)
    work_root = ""
}

[test]
def test_block_scoped_types(t : T?) {
    t |> run("a record a statement expression's block defines in a `typeof`, an automatic's, a `static` local's, a `sizeof`'s, a cast's, is a das struct") @(t : T?) {
        let text = same_as_native(t, "p7_typeof_stmt_records", "")
        // the variable's type is the statement expression's `struct T`, the later variable's the file's
        has_text(t, text, "    var after : T = T(c = 7u8)\n")
    }
    t |> run("an enum a `typeof`, a `sizeof`, a cast or a parameter list defines in a block, and a block typedef's `typeof`'s record, union or enum, are declared where first used") @(t : T?) {
        same_as_native(t, "p7_block_type_operands", "")
    }
    t |> run("a named record a `sizeof` defines in an `if`, a `switch`, a `while`, a `do`, a `for` or their substatement ends with that statement") @(t : T?) {
        let text = same_as_native(t, "p7_statement_scoped_tags", "")
        has_text(t, text, "    var after : T = T(c = 7u8)\n")
    }
    t |> run("a member of a file-scope tag in an `if`'s arms or condition, a `while`, a `do`, a `for` or a `switch` beside the statement's own record of that tag is the file's record, and a record nested in a block's record is the block's") @(t : T?) {
        same_as_native(t, "p7_statement_scoped_members", "")
    }
    t |> run("a header's record first named in a block whose declaration or `sizeof` operand names a block's record of a tag the header's field names too keeps the header's record in that field") @(t : T?) {
        mkdir(work_dir("header_tags"))
        fwrite(path_join(work_dir("header_tags"), "th.h"), "struct T \{ int a; \};\nstruct A \{ struct T *q; \};\nextern struct T g;\n")
        let head = "#include <stdio.h>\n#include \"../header_tags/th.h\"\nstruct T g = \{ 7 \};\nint main(void) \{\n    struct T \{ double z; char c; \};\n    struct T t1 = \{ 2.5, 'x' \};\n"
        let tail = "    struct A a;\n    a.q = &g;\n    printf(\"%d %d %d\\n\", a.q->a, (int) t1.z, n);\n    return 0;\n\}\n"
        typeof_as_native(t, "header_tag_decl", head + "    void (*fp)(struct A *, struct T *) = 0;\n    int n = fp == 0;\n" + tail)
        typeof_as_native(t, "header_tag_operand", head + "    int n = (int) sizeof(void (*)(struct A *, struct T *));\n" + tail)
    }
    t |> run("a tag a statement defines names its record from the definition on: a `sizeof` or `_Alignof` of the tag earlier in the statement is the outer record's") @(t : T?) {
        same_as_native(t, "p7_tag_scope_start", "")
    }
    t |> run("a file-scope enum tag a block defines again is the block's own numbered enum from its definition to its scope's end, its constants hiding the file's there, and a use earlier in the statement names the outer enum") @(t : T?) {
        let text = same_as_native(t, "p7_block_enum_tags", "")
        has_text(t, text, "        let _c_in : E1 = E1.X\n")
        has_text(t, text, "            let third : E2 = E2.B\n")
        has_text(t, text, "        printf(cstr(\"%d\\n\"), int(E1.B))\n")
        has_text(t, text, "typeinfo sizeof(type<E1>)) + uint64(typeinfo sizeof(type<E4>))")
        has_text(t, text, "            let z : E4 = E4.Q\n")
    }
    t |> run("a block's enum of a file-scope record's tag, and a block's record of a file-scope enum's tag, are das types of their own") @(t : T?) {
        let text = same_as_native(t, "p7_block_enum_struct", "")
        has_text(t, text, "enum E1 \{")
        has_text(t, text, "enum F1 \{")
    }
    t |> run("two anonymous enums one macro expansion defines are two enums") @(t : T?) {
        typeof_as_native(t, "anon_macro_enums", "#define TWO enum \{ A1 = 3 \} x = A1; enum \{ B1 = 5 \} y = B1;\nTWO\nint main(void) \{ return x + y - 8; \}\n")
    }
    rmdir_rec(work_root)
    work_root = ""
}

[test]
def test_instances(t : T?) {
    t |> run("a block's `typedef T *T` in a `.def` included under int, unsigned, double, short, unsigned short and long long, twice in one function, over one buffer under int and unsigned, and in one macro argument expanded under two types, is each instance's own type") @(t : T?) {
        same_as_native(t, "p9_instance_typedefs", "")
    }
    t |> run("an enum constant a `.def` names, included under two enums defining it in two functions and twice in one function, and one macro argument expanded under two, is each instance's own enum's") @(t : T?) {
        same_as_native(t, "p9_instance_enum_refs", "")
    }
    t |> run("a `sizeof`, an `_Alignof`, an `__alignof__`, a `__builtin_types_compatible_p`, a `__builtin_classify_type` and a `__builtin_offsetof` one macro expansion spells twice from one token, or a `.def` included under two types spells, is each instance's own value") @(t : T?) {
        same_as_native(t, "p9_instance_traits", "")
    }
    t |> run("an enum two inclusions of one `.def` or one macro expansion define at one location, unnamed or named, at file scope, in a block, in two functions, naming an array's bound, a member's or a typedef's, is each instance's own enum") @(t : T?) {
        same_as_native(t, "p9_instance_enums", "")
    }
    t |> run("a `typeof` in the type operand of a `sizeof` or an `_Alignof` that a `.def` included under three types in one function and in another, or one macro argument expanded under two, spells at one location is each instance's own type") @(t : T?) {
        same_as_native(t, "p9_instance_typeof_operands", "")
    }
    t |> run("an enum a `.def` included in two or more blocks of one function defines, unnamed or named, in sibling or nested blocks, as case labels, a typedef, array bounds, `static` initializers, casts and compound literals, and a macro's block defining one expanded twice and nested in itself, is each block's own enum to the end of the block") @(t : T?) {
        same_as_native(t, "p9_instance_enum_blocks", "")
        // a unit whose blocks declare no typedef twice
        typeof_as_native(t, "enum_macro_blocks", "#include <stdio.h>\n#define BLK(v, body) \{ enum \{ K = v, K2 = K + 1 \} kv = K2; r = r * 10 + kv + K; body \}\nint main(void) \{\n    long r = 0;\n    BLK(1, ;)\n    BLK(2, BLK(3, r += K;) r += K;)\n    printf(\"%ld\\n\", r);\n    return 0;\n\}\n")
    }
    t |> run("a record a `.def` included in two functions or in two or more blocks of one function, or a macro expanded twice, defines at one location, unnamed or named, its field's type or its size given by a macro, typedef-named, nested three deep, an unnamed member's, and a macro's block nested in itself, is each instance's own record") @(t : T?) {
        same_as_native(t, "p9_instance_record_blocks", "")
    }
    t |> run("unnamed records one record's members spell from one macro expansion, at the expansion's one location, are each the record its member declares: structs, unions, three members, nested, in two records, arrays of and pointers to them, anonymous members, bit-fields, a macro argument's type, a `.def` in two records, designated initializers, `sizeof`, `offsetof`, copies, `typeof`, blocks, and anonymous members of a record a `.def` included in two blocks defines") @(t : T?) {
        same_as_native(t, "p9_instance_member_records", "")
        typeof_as_native(t, "anon_macro_two", "#include <stdio.h>\n#define REC(n) union \{ int n; \}\n#define TWO REC(a); REC(b)\nstruct S \{ TWO; \};\nint main(void) \{ struct S s; s.a = 1; s.b = 5; printf(\"%d %d %d\\n\", s.a, s.b, (int)sizeof(s)); return s.a - 1; \}\n")
        typeof_as_native(t, "anon_macro_twou", "#include <stdio.h>\n#define TWOU union \{ int a; \} u1; union \{ int b; \} u2\nstruct S \{ TWOU; \};\nint main(void) \{ struct S s; s.u1.a = 1; s.u2.b = 2; printf(\"%d %d %d\\n\", s.u1.a, s.u2.b, (int)sizeof(s)); return s.u1.a - 1; \}\n")
    }
    t |> run("an expression whose first token's expressions name two definitions of one tag, where clang's semantic form of an initializer list holds nodes libclang's walk does not (lists the braces leave out, an item's conversion to its own type, a filler, designated items), in a `.def` included in two blocks and under an index-first subscript, takes each its own record") @(t : T?) {
        same_as_native(t, "p9_instance_list_sites", "")
    }
    t |> run("a subscript spelling the index before the pointer (`1[a]`) indexes the pointer") @(t : T?) {
        typeof_as_native(t, "index_first", "#include <stdio.h>\nint main(void) \{ int a[3] = \{ 1, 2, 3 \}; int *p = a; printf(\"%d %d\\n\", 1[a], 2[p]); return 0; \}\n")
    }
    t |> run("an expression whose first token's expressions name two definitions of one tag, the block's and the outer one, takes each its own record") @(t : T?) {
        typeof_as_native(t, "tag_two_in_one", "#include <stdio.h>\nint main(void) \{\n    struct T \{ int x; int z; \} s1 = \{1, 5\};\n    \{\n        struct T \{ int y; \} s2 = \{2\};\n        printf(\"%d %d %d\\n\", (s2.y, &s1)->x, (s2.y, &s1)->z, (int)sizeof(*(s2.y, &s1)) * 10 + (int)sizeof(s2));\n        return (s2.y, &s1)->x - 1;\n    \}\n\}\n")
    }
    t |> run("a file-scope declaration of a tag a block defined before it, read before any expression, is the file-scope definition") @(t : T?) {
        typeof_as_native(t, "tag_before_any_expr", "int printf(const char *, ...);\nstatic void f(void) \{ struct T \{ int y; char c[12]; \}; \}\nstruct T \{ int x; \};\nstruct T g;\nint main(void) \{ g.x = 3; printf(\"%d %d\\n\", g.x, (int)sizeof(g)); return 0; \}\n")
    }
    t |> run("two `_Alignof` or `__alignof__` one macro expansion spells from one token are each clang's value") @(t : T?) {
        typeof_as_native(t, "alignof_func_split", "#define D(x) (x(void) + x(void(void)))\nint main(void) \{ return (int) D(_Alignof) - 5; \}\n")
        typeof_as_native(t, "alignof_split", "#define D(x) (x(char) + x(double))\nint main(void) \{ return (int)D(__alignof__) - 9; \}\n")
    }
    t |> run("a Microsoft anonymous member a block's tag spells on the msvc target notes no member's record: `fa` stays the file's `struct A`, and the record is refused for its layout") @(t : T?) {
        // queue row 112 converts it; the dump's implicit field, which libclang's field list lacks, would pair `fa` with the block's `struct A`
        let source = "struct A \{ int x; short z; \};\ntypedef struct A FA;\nint main(void) \{\n    struct A \{ char c; \};\n    struct B \{ struct A; FA fa; struct A ba; \} b;\n    b.fa.x = 3;\n    b.ba.c = 1;\n    return b.fa.x + b.ba.c - 4;\n\}\n"
        rejects(t, "ms_anon_tag_member", source, "record `B` is not laid out naturally: a packed record is marshal-only", "msvc")
    }
    rmdir_rec(work_root)
    work_root = ""
}

[test]
def test_enum_ref_counts(t : T?) {
    t |> run("an enumerator a macro body names in an item's designation and in its value, at file and block scope, is counted once, in the value") @(t : T?) {
        typeof_as_native(t, "enum_ref_designation", "#include <stdio.h>\nenum \{ A = 1, B = 2 \};\n#define X(n) [n - 1] = n + 0,\nstatic int t[] = \{ X(A) X(B) \};\nint main(void) \{\n    int u[] = \{ X(B) X(A) \};\n    printf(\"%d %d %d %d\\n\", t[0], t[1], u[0], u[1]);\n    return 0;\n\}\n")
    }
    t |> run("an enumerator a macro body names in an item's designation, inside a type operand of its value and in its value, at file and block scope, is counted once, in the value") @(t : T?) {
        typeof_as_native(t, "enum_ref_type_operand", "#include <stdio.h>\nenum \{ A = 1, B = 2 \};\n#define X(n) [n] = sizeof(char[n]) + n,\nstatic int t[] = \{ X(A) X(B) \};\nint main(void) \{\n    int u[] = \{ X(B) X(A) \};\n    printf(\"%d %d %d %d %d %d\\n\", t[0], t[1], t[2], u[0], u[1], u[2]);\n    return 0;\n\}\n")
    }
    rmdir_rec(work_root)
    work_root = ""
}

[test]
def test_gnu_builtins(t : T?) {
    t |> run("the folded builtins are clang's values, the chosen operand is the expression itself, and no operand left out is evaluated") @(t : T?) {
        let text = same_as_native(t, "p7_folded_builtins", "")
        has_text(t, text, "printf(cstr(\"compatible %d %d %d %d\\n\"), 1, 1, 1, 1)")
        has_text(t, text, "printf(cstr(\"incompatible %d %d %d %d\\n\"), 0, 0, 0, 0)")
        // two calls of one expansion spelled from one token, valued alike
        has_text(t, text, "printf(cstr(\"classify %d %d %d %d %d %d\\n\"), 1, 8, 5, 12, 1, 1 * 100 + 1)")
        has_text(t, text, "printf(cstr(\"choose %d %d %s %s\\n\"), 7, 8, cstr(\"double\"), cstr(\"other\"))")
        has_text(t, text, "    i = 9\n    p7_folded_builtins__step()\n")
        has_text(t, text, "    let classified : bool = 8 != 0\n")
        has_text(t, text, "var private p7_folded_builtins__sized : uint8[2]\n")
        has_text(t, text, "var private p7_folded_builtins__chosen_global : int = 64\n")
    }
    t |> run("a builtin's name the program binds, a parameter or a local, is that declaration: the call is an indirect call through it") @(t : T?) {
        let text = same_as_native(t, "p7_shadowed_builtins", "")
        has_text(t, text, "    return invoke(_c___builtin_constant_p, 1)\n")
        has_text(t, text, "    return invoke(_c___builtin_classify_type, 2)\n")
        has_text(t, text, "    return invoke(_c___builtin_constant_p, 3)\n")
        // the builtin itself, beside them, is still clang's answer
        has_text(t, text, "p7_shadowed_builtins__through_local(), 1)\n")
        // a local of its name called in the builtin's argument is no nested builtin: the outer call is clang's 0
        has_text(t, text, "def private p7_shadowed_builtins__local_in_argument(v : int) : int \{\n    return 0\n\}\n")
    }
    t |> run("the checked arithmetic builtins: operands and result of any integer types, the typed spellings, an operand as the result") @(t : T?) {
        let text = same_as_native(t, "p7_overflow_builtins", "")
        has_text(t, text, "let o : int = int_of(c_mul_overflow(sc, sc, addr(r)))")
        has_text(t, text, "o = int_of(c_sub_overflow(1ul, 2ul, addr(ur)))")
        has_text(t, text, "    n++\n    if (c_add_overflow(a, n, addr(a))) \{\n")
        has_text(t, text, "require c_runtime/c_builtins\n")
    }
    t |> run("two `__builtin_classify_type` or `__builtin_types_compatible_p` one macro expansion spells from one token are each clang's value") @(t : T?) {
        let nested = "#define C(x) __builtin_classify_type(x)\n#define T(a, b) __builtin_types_compatible_p(a, b)\n"
        typeof_as_native(t, "classify_split", nested + "#define BOTH(a, b) (C(a) + C(b))\nint main(void) \{ int i = 0; double d = 0; return BOTH(i, d) - 9; \}\n")
        typeof_as_native(t, "compatible_split", nested + "#define BOTH(a, b, c) (T(a, b) + T(a, c))\nint main(void) \{ return BOTH(int, int, char) - 1; \}\n")
    }
    t |> run("what the lowering refuses, each naming the construct") @(t : T?) {
        // clang's 4 is not GCC's 1: a plain, a qualified and a typedef'd `_Bool`; a pointer to one is clang's value
        let of_bool = "`__builtin_classify_type` of a `_Bool` is not lowered (clang's value is not GCC's)"
        rejects(t, "classify_bool", "int main(void) \{ _Bool b = 1; return __builtin_classify_type(b) - 1; \}\n", of_bool)
        rejects(t, "classify_const_bool", "int main(void) \{ const _Bool b = 1; return __builtin_classify_type(b) - 1; \}\n", of_bool)
        rejects(t, "classify_bool_typedef", "typedef _Bool flag;\nint main(void) \{ flag b = 1; return __builtin_classify_type(b) - 1; \}\n", of_bool)
        runs_clean(t, "classify_bool_pointer", "int main(void) \{ _Bool b = 1; _Bool *p = &b; return __builtin_classify_type(p) - 5; \}\n")
        // a pasted spelling is no token of the file's text: the pass gives the trait no value
        rejects(t, "compatible_pasted", "#define TC(a, b) __builtin_types_##compatible_p(a, b)\nint main(void) \{ return TC(int, int) - 1; \}\n", "`__builtin_types_compatible_p`: libclang gives no value at this location")
        let refused = "over an enum or a `_Bool` is not lowered yet"
        rejects(t, "overflow_enum", "enum E \{ A, B \};\nint main(void) \{ enum E e = B; int r; return __builtin_add_overflow(e, 1, &r); \}\n", "`__builtin_add_overflow` {refused}")
        rejects(t, "overflow_bool", "int main(void) \{ _Bool b = 1; int r; return __builtin_sub_overflow(1, b, &r); \}\n", "`__builtin_sub_overflow` {refused}")
        rejects(t, "overflow_bool_result", "int main(void) \{ _Bool r; return __builtin_mul_overflow(1, 1, &r); \}\n", "`__builtin_mul_overflow` {refused}")
        // a function of the program whose name ends alike is the program's own
        runs_clean(t, "own_overflow", "enum E \{ A, B \};\nstatic int my_overflow(enum E e, _Bool b) \{ return e == B && b; \}\nint main(void) \{ return my_overflow(B, 1) - 1; \}\n")
    }
    rmdir_rec(work_root)
    work_root = ""
}
