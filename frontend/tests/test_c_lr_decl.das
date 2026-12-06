options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_grammar.das
require ../c_dump.das

//! `frontend/c_grammar.das`'s declaration entry against `frontend/c_parser.das`'s `c_declaration`:
//! every declaration input of `test_c_parse_decl.das` read by both, declaration after declaration,
//! the trees dumped by `c_tree_dump` byte for byte, the cursor after each, the typedef-name table
//! after the last, and each error's text and place.

// the inputs of `test_c_parse_decl.das`'s declaration rows, a generated copy: that file exports no row
// table; then a typedef name and an ordinary one in parentheses in a parameter list, and an
// attribute in each place a declaration holds one, its refusals and its `aligned` argument; a name
// inside its own declarator's attribute argument, and the prototype bindings an error leaves
let private ROWS = fixed_array(
    "static const int x;",
    "extern volatile unsigned long y;",
    "auto int a; register int r;",
    "inline static int f(void);",
    "__inline__ _Noreturn void e(void);",
    "_Alignas(16) int al; _Alignas(T) char c;",
    "__attribute__((unused)) static int u;",
    "__extension__ __extension__ long long ll;",
    "_Complex int ci;",
    "_Thread_local static int t; __thread extern int u; __thread int v;",
    "static static int s;",
    "static extern int x;",
    "typedef static int x;",
    "_Thread_local auto int v;",
    "register _Thread_local int v;",
    "void m(static int x);",
    "void m(inline int x);",
    "void m(register int x);",
    "static x;",
    "const;",
    "x;",
    "int int x;",
    "int *const *volatile p;",
    "int ((x));",
    "int (*(*x)(void))[3];",
    "int x[], y[3][4];",
    "void z(int a[static const 3], int b[*], int c[const]);",
    "extern int f(int, char *, ...);",
    "int g(void), h();",
    "int (*fp)(int x, T (*cb)(T));",
    "char *s __asm__(\"real\" \"_name\") __attribute__((unused));",
    "int a, __attribute__((x)) b __attribute__((y));",
    "void k(int x __attribute__((unused)));",
    "void n(void) __attribute__((noreturn));",
    "static const int *p = 0, a[3] = \{1, [2] = 2\};",
    "T s = \{ .x = 1, .y = \{ 2 \} \};",
    "T s = \{ x: 1, y : \{ 2 \} \};",
    "T s = \{ x: \};",
    "int x = 1, y = x + 1;",
    "int;",
    "_Static_assert(sizeof(int) == 4, \"int\");",
    "_Static_assert(1);",
    "typedef int U; U u; typedef int U; U *v;",
    "typedef int U, *P; P q;",
    "typedef int U = 1;",
    "T a;",
    "T (x);",
    "T * x;",
    "void f6(T T); T after;",
    "void f9(int T, int (*g)(int (T)));",
    "int f12(T);",
    "int T = T;",
    "__builtin_va_list ap;",
    "int f(void) \{ return 0; \}",
    "int h(a, b);",
    "int f(a) int a; \{\}",
    "__int128 x;",
    "__auto_type x = 1;",
    "_Atomic(int) x;",
    "__label__ l;",
    "int x = _Generic(1, int: 2);",
    "int",
    "int x",
    "int x y;",
    "int = 3;",
    "int x = ;",
    "int x = \{1,",
    "int (x;",
    "int *;",
    "int x[3;",
    "int f(int,);",
    "int f(int x",
    "int f(a,);",
    "int x, ;",
    "char *s __asm__(x);",
    "char *s __asm__(\"n\";",
    "int x __attribute__((u);",
    "__attribute__((section(\"x\") int g = 5;",
    "int g __attribute__((cold, unused = 5;",
    "int g __attribute__((aligned(4) = 5;",
    "_Static_assert(1, 2);",
    "_Static_assert(1",
    "_Static_assert(1, \"m\")",
    "long long long x;",
    "__builtin_ms_va_list a; __NSConstantString s;",
    "int n = sizeof(__builtin_ms_va_list);",
    "size_t n;",
    "__int128_t x;",
    "const __uint128_t y;",
    "void f(int a[*], int b[3][*], int c[*][3], int d[const], int e[const *], int (*p)(int q[*]));",
    "void g(int (a)[const 3]);",
    "void f(int a[static const static 3]);",
    "void f(int a[static]);",
    "void f(int a[static *]);",
    "int a[const 3];",
    "int a[static 3];",
    "void f(int a[3][const 3]);",
    "void f(int (*a)[const 3]);",
    "int a[*];",
    "typedef int T[*];",
    "int (*q)[*];",
    "int n = sizeof(int[*]);",
    "int f(...);",
    "int x asm(u8\"y\");",
    "int q asm(L\"w\");",
    "int h asm(u8\"a\" \"b\");",
    "char *s __asm__(\"a\" L\"b\");",
    "int g asm(u\"a\" U\"b\");",
    "int *f(void);",
    "int (f)(int);",
    "int (*fp)(int);",
    "int x;",
    "typedef int U, A[sizeof(U)];",
    "int typedef U; U x;",
    "int *f(a);",
    "_Static_assert 1);",
    "int x __asm__ \"s\");",
    "int a, __attribute__((x)) __attribute__((y)) b __attribute__((z));",
    "int f(a, T);",
    "int (f)(void) \{\}",
    "int x \{\}",
    "int x, f(void) \{\}",
    "void f(int (T));",
    "void f(int (*)(T), int (x));",
    "int * __attribute__((x)) const p;",
    "int * __attribute__((x)) __attribute__((y)) * const __attribute__((z)) p;",
    "int (__attribute__((x)) *p);",
    "void f(int __attribute__((x)) a, __attribute__((y)) int b);",
    "void f(int (__attribute__((x)) *)(int));",
    "void f(int * __attribute__((x)));",
    "__extension__ __attribute__((x));",
    "__attribute__((x));",
    "int x __attribute__((aligned(sizeof(T))));",
    "int x __attribute__((aligned(+)));",
    "int x __attribute__((vector_size(16), aligned));",
    "int x __attribute__((availability(macos, introduced=10.4)));",
    "int x __attribute__((section(1)));",
    "int x __attribute__(x);",
    "int x __attribute__((x)) = 1, y __attribute__((y)) = 2;",
    "typedef int U __attribute__((aligned(8))); U u;",
    "void f(int T __attribute__((aligned(sizeof(T)))));",
    "int __attribute__((x)) T;",
    "T __attribute__((x)) y;",
    "int (x __attribute__((y)));",
    "int x __attribute__((vector_size(sizeof(x))));",
    "void f(int x __attribute__((vector_size(sizeof(x)))));",
    "void f(T __attribute__((aligned(sizeof(T)))));",
    "void f(T T __attribute__((aligned(sizeof(T)))));",
    "void f(int T __attribute__((aligned(sizeof(T)))), T y);",
    "void f(int (T) __attribute__((aligned(sizeof(T)))));",
    "void f(int *T __attribute__((aligned(sizeof(T)))));",
    "void f(int T, int a __attribute__((aligned(sizeof(T)))));",
    "void f(int T __attribute__((x)) __attribute__((aligned(sizeof(T)))));",
    "void f(int x __attribute__((aligned(+))) __attribute__((y);",
    "void f(int x __attribute__((aligned(+))));",
    "void f(int x[sizeof(x)]);",
    "typedef int A __attribute__((aligned(sizeof(A))));",
    "int f(int x, int y",
    "int f(int (*g)(int a",
    "int f(int (x",
    "int f(int x, int x",
    "void f(int (*g)(int T __attribute__((aligned(sizeof(T))))), T z);")

// the rows whose forms the grammar does not read yet - `_Alignas` - and the built
// `typeof` row: each asserted to differ, so a row the grammar comes to read leaves this list
let private PENDING = fixed_array(
    "_Alignas(16) int al; _Alignas(T) char c;")

// the inputs of `test_c_parse_decl.das`'s rows built by interpolation: the nesting bound
def private built_rows() : array<string> {
    return <- [
        "int {repeat("(", 256)}x{repeat(")", 256)};", "int {repeat("(", 257)}x{repeat(")", 257)};",
        "int {repeat("*", 256)}x;", "int {repeat("*", 257)}x;",
        "int f{repeat("(int (", 128)}x{repeat("))", 128)};",
        "int {repeat("(*", 3000)}x", "int f{repeat("(int (*g)", 3000)}", "int f{repeat("(int (", 3000)}",
        "int x[{repeat("sizeof(int[", 3000)}", "int x = {repeat("\{", 3000)}", "typeof({repeat("typeof(", 3000)}"]
}

// `p` over `text` with `T` a typedef name, as `test_c_parse_decl.das` opens it
def private opened(var p : CParser; text : string; msvc : bool) {
    c_parser_open_text(p, text, "t.c", msvc)
    if (!msvc) {
        c_declare(p, c_symbol(p.unit, "T"), CBinding.TYPEDEF)
    }
}

// the typedef-name table over every identifier of the unit: `1` where it binds a typedef name
def private table_of(p : CParser) : string {
    return build_string() $(var w) {
        for (tok in p.unit.toks) {
            if (tok.kind == int(CTok.IDENTIFIER)) {
                w |> write(c_is_typedef(p, tok.sym) ? "1" : "0")
            }
        }
    }
}

// the declarations of `text` to its end read by the RD parser (`lr` false) or the LR grammar: each
// tree with the cursor after it, then the table; or the first error
def private decls(text : string; lr : bool; msvc : bool = false) : string {
    var p : CLrParser
    opened(p.lexer.cp, text, msvc)
    var parts : array<string>
    while (!p.lexer.cp.failed && p.lexer.cp.unit.toks[p.lexer.cp.pos].kind != int(CTok.EOF)) {
        let d = lr ? c_lr_declaration(p) : c_declaration(p.lexer.cp)
        if (!p.lexer.cp.failed) {
            parts |> push("pos={p.lexer.cp.pos} depth={p.lexer.cp.depth}\n{c_tree_dump(p.lexer.cp.ast, d)}")
        }
    }
    let side = c_side_dump(p.lexer.cp)
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}" : "{join(parts, "\n")}\ntable={table_of(p.lexer.cp)}\n{side}"
}

// the rows of `texts` whose LR result differs from the RD result, logged; the equal accepted and refused counts
def private compare(t : T?; texts : array<string>; tag : string; msvc : bool = false) {
    var accepted = 0
    var refused = 0
    var pending = 0
    var inscope waiting <- {for (text in PENDING); text}
    for (text in texts) {
        let rd = decls(text, false, msvc)
        let lr = decls(text, true, msvc)
        if (key_exists(waiting, text) || starts_with(text, "typeof(")) {
            pending++
            to_log(LOG_INFO, "S3-PENDING {slice(text, 0, 60)}\n")
            t |> success(lr != rd, "a pending row is read equal now, take it off PENDING: {text}")
            continue
        } elif (rd == lr) {
            if (starts_with(rd, "error:")) {
                refused++
            } else {
                accepted++
            }
        } else {
            to_log(LOG_INFO, "S3-DIFF {slice(text, 0, 60)}\n  rd: {slice(replace(rd, "\n", " | "), 0, 300)}\n  lr: {slice(replace(lr, "\n", " | "), 0, 300)}\n")
        }
        t |> equal(lr, rd, slice(text, 0, 60))
    }
    to_log(LOG_INFO, "S3-COUNT {tag} {accepted + refused}/{length(texts)} accepted={accepted} refused={refused} pending={pending}\n")
}

[test(description = "every declaration input of test_c_parse_decl.das: the LR declaration entry's trees, cursors, typedef-name table and error equal the RD parser's")]
def test_lr_decl_equals_rd(t : T?) {
    var inscope texts <- [for (text in ROWS); text]
    compare(t, texts, "rows")
    var inscope msvc <- ["size_t n;"]
    compare(t, msvc, "msvc", true)
}

[test(description = "the nesting-bound inputs test_c_parse_decl.das builds: the LR declaration entry's result equals the RD parser's")]
def test_lr_decl_built_rows(t : T?) {
    var inscope texts <- built_rows()
    compare(t, texts, "built")
}

// the steps of `script` over `text` - `d` a declaration, `e` an expression and its `;`, `(` a scope
// opened, `)` closed - read by the RD parser or, for the declarations, the LR grammar
def private steps(text, script : string; lr : bool) : string {
    var p : CLrParser
    opened(p.lexer.cp, text, false)
    var parts : array<string>
    for (step in script) {
        if (step == '(') {
            c_scope_open(p.lexer.cp)
        } elif (step == ')') {
            c_scope_close(p.lexer.cp)
        } elif (step == 'd') {
            let d = lr ? c_lr_declaration(p) : c_declaration(p.lexer.cp)
            parts |> push(p.lexer.cp.failed ? "error: {p.lexer.cp.err}" : c_tree_dump(p.lexer.cp.ast, d))
        } else {
            let e = c_expression(p.lexer.cp)
            if (!p.lexer.cp.failed && p.lexer.cp.unit.toks[p.lexer.cp.pos].kind == int(CTok.SEMI)) {
                p.lexer.cp.pos++
            }
            parts |> push(p.lexer.cp.failed ? "error: {p.lexer.cp.err}" : c_tree_dump(p.lexer.cp.ast, e))
        }
    }
    parts |> push(c_side_dump(p.lexer.cp))
    return join(parts, "\n")
}

[test(description = "the scope rows of test_c_parse_decl.das: a block-scope object or typedef shadowing `T` until its scope closes, the declared name ordinary from its declarator on - the expressions after each LR declaration read as after the RD parser's")]
def test_lr_decl_scopes(t : T?) {
    let cases = fixed_array(
        ("int T; T = 1; T b;", "(de)d"),
        ("typedef char T; T c; T d;", "(dd)d"),
        ("unsigned T; T = 3;", "(de"),
        ("T T; T = 6;", "(de"),
        ("int x = sizeof(T), T = 1; T = 2;", "(de"),
        ("int T = 1; T * 2;", "(d(e"))
    for (c in cases) {
        t |> equal(steps(c._0, c._1, true), steps(c._0, c._1, false), c._0)
    }
}
