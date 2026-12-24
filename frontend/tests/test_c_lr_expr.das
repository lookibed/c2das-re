options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_grammar.das
require ../c_dump.das

//! `frontend/c_grammar.das` against `frontend/c_parser.das`: every expression input of
//! `test_c_parse_expr.das` read by both, the trees dumped by `c_tree_dump` byte for byte, the cursor
//! after the expression, and each error's text and place.

// the inputs of `test_c_parse_expr.das`'s expression rows, a generated copy: that file exports no row table
let private ROWS = fixed_array(
    "x",
    "42u",
    "1.5f",
    "L'a'",
    "\"a\" \"b\" L\"c\"",
    "__func__",
    "__PRETTY_FUNCTION__",
    "(x)",
    "a[i]",
    "f()",
    "f(a, b = 1)",
    "f(a,)",
    "f(a, b,)",
    "f(,)",
    "s.x",
    "p->x",
    "i++",
    "i--",
    "a.b[1]->c(2)--",
    "(T)\{1, .x = 2, [3] = 4, [1 ... 2] = 5, \{6\}, \}",
    "(T)\{x: 1\}",
    "(int[])\{\}",
    "(T)\{.a.b[0] = 1\}.a",
    "++(T)\{1\}",
    "--(T)\{1\}.x",
    "++(int)\{1\}",
    "sizeof ++(T)\{1\}",
    "&(T)\{1\}",
    "++(int)x",
    "(long long int)x",
    "(int long long unsigned)x",
    "(short unsigned int)x",
    "(signed char)x",
    "(long double _Complex)x",
    "(_Complex)x",
    "(const T const)x",
    "(unsigned char)x",
    "(signed short)x",
    "(signed long)x",
    "(long long signed)x",
    "(float _Complex)x",
    "(long T)x",
    "(typeof(x) T)x",
    "(int static)x",
    "(const)x",
    "sizeof(const)",
    "sizeof(const *)",
    "(const [2])x",
    "(const (*)(int))x",
    "(const (int))x",
    "(const * const)x",
    "_Alignof(const)",
    "(const * __attribute__((unused)))x",
    "__builtin_va_arg(ap, const *)",
    "__builtin_offsetof(const, a)",
    "__builtin_types_compatible_p(int, const [2])",
    "(const x)1",
    "(_Alignas(8))x",
    "(_Alignas(8) int)x",
    "(_Alignas(1, 2) int)x",
    "(int)(_Alignas(8))1",
    "(int)(_Alignas)1",
    "(_Alignas(8) int[])\{1\}",
    "sizeof(_Alignas(8) int)",
    "sizeof (_Alignas(8) int) + 1",
    "_Alignof(_Alignas(8) int)",
    "(const _Alignas(8) int)x",
    "(int _Alignas(T))x",
    "sizeof(const _Alignas(8) int)",
    "__builtin_va_arg(ap, _Alignas(8) int)",
    "__builtin_offsetof(_Alignas(8) struct S, a)",
    "__builtin_types_compatible_p(_Alignas(8) int, int)",
    "(void (*)(register x))f",
    "sizeof x",
    "sizeof(x)",
    "sizeof(T)",
    "sizeof(int *)",
    "sizeof (T)\{1\}.a",
    "sizeof sizeof x",
    "_Alignof(int)",
    "__alignof(T)",
    "__alignof__ x",
    "_Alignof(x)",
    "(T)-x",
    "(x)-y",
    "(T)(U)x",
    "(T)*p",
    "(x)*p",
    "(T)\{0\}",
    "(x)\{0\}",
    "(const T)x",
    "(void (*)(T T))f + (T)1",
    "(void (*)(T T, T x))f",
    "-a * b",
    "*p++",
    "!a == b",
    "sizeof a + b",
    "(T)a + b",
    "&a[1]",
    "a || b ? c : d",
    "a = b ? c : d",
    "a ? b = c, d : e",
    "a, b = c",
    "a ? b : c ? d : e",
    "a = b += c",
    "a, b, c",
    "a ?: b",
    "(\{ x; \})",
    "a + (\{ int T = 1; T; \}) * T",
    "__extension__ (a + b)",
    "__extension__ (int)x",
    "-(int)x",
    "__builtin_va_arg(ap, int)",
    "__builtin_offsetof(struct S, a.b[2].c)",
    "__builtin_types_compatible_p(int, T)",
    "__builtin_choose_expr(1, a, b)",
    "(typeof(x))y",
    "(__typeof__(int *))p",
    "(__attribute__((unused)) int)x",
    "(int *__attribute__((aligned(8))) const)p",
    "(int (__attribute__((x)) *))p",
    "(struct __attribute__((packed)) S *)p",
    "(unsigned long long)x",
    "(const char *)p",
    "(int *const *)p",
    "(int (*)[3])p",
    "(int (*)(int, char *))f",
    "(void (*)(void))f",
    "(int (*)(register int x, ...))f",
    "(int (*)())f",
    "(int (*[2])(void))0",
    "(void (*)(char [static const 3]))f",
    "(void (*)(char [*]))f",
    "(int [*p])x",
    "(void (*)(char [const static 3]))f",
    "(int ((*)))x",
    "(int ([3]))x",
    "(T)\{x\}",
    "(struct S *)p",
    "(union U)u",
    "(enum E)1",
    "(struct S \{ int a; \} *)p",
    "(union \{ int a; \})u",
    "(enum \{ A \})1",
    "(_Bool)x",
    "(_Atomic int)x",
    "(_Alignas(8) int)x",
    "(_Alignas(T) int)x",
    "(void (*)(int (x)))f",
    "(void (*)(int (T)))f",
    "(__const __volatile__ T * __restrict)p",
    "&&lab",
    "_Generic(x, int: 1)",
    "(__int128)x",
    "(unsigned __int128)x",
    "(_Atomic(int))x",
    "(_Imaginary)x",
    "(__auto_type)x",
    "__real__ x",
    "__imag__ x",
    "__label__",
    "a +\n  b * c",
    "# 7 \"x.h\"\n  f(\n(T)1)",
    "# 7 \"x.h\"\na +",
    "(x @)",
    "(T int)x",
    "(int int)x",
    "(long long long)x",
    "(short double)x",
    "(unsigned float)x",
    "(signed unsigned)x",
    "(void int)x",
    "(_Bool char)x",
    "(struct S int)x",
    "(int struct S)x",
    "(T typeof(x))y",
    "(_Complex _Bool)x",
    "(_Bool _Complex)x",
    "(_Complex void)x",
    "(_Complex long float)x",
    "",
    "(a",
    "((a",
    "a)",
    "f(g(",
    "f(a, ",
    "a[1",
    "a ? b",
    "a +",
    "a = = b",
    "1 2",
    "(int)",
    "(T)\{1, ",
    "(T)\{.x",
    "(T)\{[1 = 2\}",
    "sizeof(int",
    "sizeof(T)\{",
    "(int [3)x",
    "(int (*)(int,))f",
    "(struct)x",
    "s.",
    "p->1",
    "__builtin_offsetof(T, )",
    "__builtin_offsetof(T, a+)",
    "__builtin_va_arg(ap)",
    "__builtin_va_arg(ap, 1)",
    "(T)\{. = 2\}",
    "(__attribute__((x int)x",
    "(int __attribute__ x)y",
    "T",
    "(static int)x",
    "if",
    "(int __attribute__(x))y",
    "(typeof x)y",
    "(_Alignas(1, 2) int)x",
    "__builtin_offsetof(T, a[1 ... 2])",
    "(T)\{1",
    "__builtin_types_compatible_p(int T)",
    "__builtin_types_compatible_p(int, int",
    "__builtin_offsetof(T a)",
    "(void (*)(int (*, int))f",
    "(int (*)(int, ...[2]))f",
    "++x",
    "--x",
    "&x",
    "*x",
    "+x",
    "-x",
    "~x",
    "!x",
    "a = b",
    "a *= b",
    "a /= b",
    "a %= b",
    "a += b",
    "a -= b",
    "a <<= b",
    "a >>= b",
    "a &= b",
    "a ^= b",
    "a |= b",
    "a * b + c",
    "a + b * c",
    "a - b << c",
    "a << b - c",
    "a >> b < c",
    "a < b >> c",
    "a <= b == c",
    "a == b <= c",
    "a != b & c",
    "a & b != c",
    "a & b ^ c",
    "a ^ b & c",
    "a ^ b | c",
    "a | b ^ c",
    "a | b && c",
    "a && b | c",
    "a && b || c",
    "a || b && c",
    "a / b * c",
    "a * b / c",
    "a % b / c",
    "a / b % c",
    "a - b + c",
    "a + b - c",
    "a << b >> c",
    "a >> b << c",
    "a < b >= c",
    "a >= b < c",
    "a > b <= c",
    "a <= b > c",
    "a == b != c",
    "a != b == c",
    "a & b & c",
    "a || b || c",
    "s.m->n",
    "f(x)[1]++",
    "x = (T)(a) ? b : c")

// `T`, `U` and `size_t` declared as typedef names in `p`
def private declare_types(var p : CParser) {
    for (name in fixed_array("T", "U", "size_t")) {
        c_declare(p, c_symbol(p.unit, name), CBinding.TYPEDEF)
    }
}

// `text` repeated `count` times, then `inner`, then `closer` repeated `count` times
def private nested(text : string; count : int; inner, closer : string) : string => "{repeat(text, count)}{inner}{repeat(closer, count)}"

// the inputs of `test_c_parse_expr.das`'s rows built by interpolation: the GNU `_Complex` loop, the
// nesting bound and the expression depth, the 5000-term sum; and the inputs of the known differences no row of it covers
def private built_rows() : array<string> {
    var rows <- [for (text in fixed_array("_Complex int", "int _Complex", "_Complex signed char", "unsigned _Complex char", "short int _Complex",
            "_Complex unsigned short", "_Complex signed short", "long _Complex int", "signed long long _Complex", "_Complex long long",
            "unsigned long long _Complex", "_Complex unsigned")); "({text})x"]
    let ladder = "(a||a&&a|a^a&a==a<a<<a+a*"
    rows |> push_from([nested("(", 255, "x", ")"), nested("(", 256, "x", ")"), nested(ladder, 255, "x", ")"), nested(ladder, 256, "x", ")"),
        nested("a[{ladder}", 127, "x", ")]"), nested("f({ladder}", 127, "x", "))"),
        nested("__builtin_offsetof(T, a[", 255, "0", "])"), nested("__builtin_offsetof(T, a[", 256, "0", "])"),
        "- - {repeat("++(T)\{", 3000)}", "{repeat("-(T)", 3000)}x", "(int {repeat("(", 3000)}",
        "{repeat("- ", 3000)}x", "(int {repeat("*", 3000)})x", "(T){repeat("\{", 3000)}",
        "{repeat("a ? b : ", 3000)}c", "{repeat("a ? ", 3000)}c", "{repeat("a = ", 3000)}c", "{repeat("(T)", 3000)}x", "{repeat("f(", 3000)}",
        "(int {repeat("(int ", 3000)})x", "{repeat("sizeof ", 3000)}x", "(typeof({repeat("typeof(", 3000)}", "{repeat("a[", 3000)}",
        "{repeat("++(T)\{", 3000)}", "{repeat("sizeof(typeof(", 3000)}", "{repeat("__builtin_offsetof(T, a[", 3000)}",
        "(int {repeat("(*", 3000)}", "{repeat("a ?: ", 3000)}c",
        "a{repeat(" + a", 4999)}", "a{repeat(" + a", 511)}", "a{repeat(" && a", 512)}", "a{repeat(", a", 512)}", "p{repeat("->n", 512)}",
        "s{repeat(".m", 511)}", "s{repeat(".m", 512)}", "p{repeat("[0]", 512)}", "f{repeat("()", 512)}", "p{repeat("->n", 255)}{repeat(" + a", 257)}",
        "sizeof (a{repeat(" + a", 510)})", "f(b, a{repeat(" + a", 511)}, c)", "q[a{repeat(" + a", 511)}]", "b ? c : a{repeat(" + a", 511)}",
        "a{repeat(" + a", 511)} + {nested("(", 256, "x", ")")}", "a{repeat(" + a", 511)} + 1e", "a{repeat(" + a", 512)} + {nested("(", 256, "x", ")")}",
        "a{repeat(" + a", 512)} + 1e", "sizeof (T)\{1\}{repeat(" + a", 511)}", "(_Alignof (int)){repeat(".m", 511)}", "((T)\{1\}){repeat(".m", 511)}",
        "__extension__ a{repeat(" + a", 511)}", "__builtin_va_arg(v, int){repeat(" + a", 511)}", "(__builtin_offsetof(T, m)){repeat(".m", 511)}",
        "(__builtin_types_compatible_p(int, int)){repeat(".m", 511)}", "-(a{repeat(" + a", 510)})", "(T)(a{repeat(" + a", 510)})",
        "x = a{repeat(" + a", 511)}", "(a{repeat(" + a", 510)})++",
        nested("(a||a&&a|a^a&a==a<a<<a+a*", 46, "x", ")"), nested("(a||a&&a|a^a&a==a<a<<a+a*", 47, "x", ")"), nested("a[(", 127, "x", ")]"), nested("f((", 127, "x", "))"),
        "__builtin_offsetof(T, T)", "__builtin_offsetof(struct S, T.a)", "f(\{ x; \})", "f(a, \{ x; \})", "(T)\{T: 1\}", "(T)\{T: 1, .a = 2, U: 3\}",
        "f(int)", "f(a, int)", "(x)(T)", "a ? b : (T)\{c\}[d = e]", "(T)\{1\}[a, b]", "++(T)\{1\}[x]", "sizeof (T)\{1\}[x]", "a, int[", "f((T)\{1\})", "(T)\{(T)\{1\}\}",
        "(int [static 3])x", "(int [const])x", "(int [static])x", "(int [static *])x", "(int [*])x", "(int *const volatile *)p", "sizeof(int [2][3])",
        "(int [static static 3])x", "(int [const static const 3])x", "(T [3])\{1, 2\}", "__builtin_va_arg(ap, int *)", "__builtin_types_compatible_p(T *, int [])",
        "__builtin_offsetof(T *, a)", "(int ((*))[2])p", "(int (*)[sizeof(int *)])p", "(long long long)x", "(int (*[3]))p", "(int [a ? b : c])x",
        "(const const int)x", "(int *[1 + (T)2])p", "(unsigned)-1", "(T *)0 + (U)1"])
    return <- rows
}

// type names in every place the expression grammar reads one - casts, `sizeof`, compound literals,
// `_Alignof`, `__builtin_va_arg`, `__builtin_offsetof`, `__builtin_types_compatible_p` - in every
// form the declaration specifiers and an abstract declarator take, refused ones too
let private TYPE_FORM_ROWS = fixed_array(
    "(struct S *)p", "sizeof(union U)", "(enum E)1", "sizeof(struct \{ int a; int b : 3; \})", "(enum \{ A, B = 2 \})0",
    "sizeof(struct S \{ int a; \} __attribute__((packed)))", "sizeof(struct)", "(struct)x", "sizeof(struct \{)",
    "sizeof(typeof(int) *)", "(typeof(x + 1))y", "(__typeof__(T))1", "sizeof(_Alignas(8) int)", "(_Alignas(T) int)x",
    "(int __attribute__((aligned(4))))x", "sizeof(__attribute__((unused)) int)", "(int * __attribute__((noderef)))p",
    "(int (__attribute__((unused)) *)(void))f", "(_Atomic(int))x", "sizeof(_Atomic int)", "(int (*)(int a, T))f",
    "(void (*)(int, ...))f", "sizeof(int (void))", "(int (*)(int (*)(char)))g", "(T (*)(T T))f", "(int (*)(x))f",
    "(int (*)(register int))f", "(int (*)(static int))f", "(int (*)(int,))f", "(const T)x", "(T T)x", "(__int128)x",
    "sizeof(_Imaginary float)", "(__auto_type)x", "(int __int128)x", "(static int)x", "(int static)x", "sizeof(typedef int)",
    "(struct S)\{1, 2\}", "(int [])\{1, 2\}", "(struct \{ int a; \})\{ .a = 1 \}", "_Alignof(struct S)",
    "__alignof__(int (*)(void))", "__builtin_va_arg(ap, struct S)", "__builtin_va_arg(ap, int (*)(void))",
    "__builtin_offsetof(struct S, a)", "__builtin_offsetof(struct \{ int a; \}, a)",
    "__builtin_types_compatible_p(struct S, int (*)(void))", "sizeof(enum \{ Q \}) + Q", "(int (*)(int T))f + (T)1",
    "(int (__attribute__((unused)) *))p", "(int @)x", "sizeof(int [)", "(int (*)[2)x", "sizeof(int *const restrict)",
    "(int (*)(void) const)f", "(int[2][3])x", "(int (*)(int x, int x))f", "(struct S \{ int a; \} *)p",
    "sizeof(enum E \{ X = sizeof(struct \{ char c; \}) \})", "(int (*(*)(int))[4])f", "(int (*)(int a[static 3]))f",
    "(int (*)(int [*]))f", "(int [*])x", "(T (*)(void (*)(T)))f", "sizeof(struct S __attribute__((x)) *)")

// the result of an entry: the cursor after the construct and the nesting count back where it was,
// then the tree; or the error
def private result(var p : CParser; e, pos : int) : string {
    c_expect_end(p)
    return p.failed ? "error: {p.err}\n{c_side_dump(p)}" : "pos={pos} depth={p.depth}\n{c_tree_dump(p.ast, e)}\n{c_side_dump(p)}"
}

// the RD parser's result for `text` read by `c_expression`, or by `c_constant_expression` when `constant`
def private rd_result(text : string; constant : bool = false) : string {
    var p : CParser
    c_parser_open_text(p, text, "t.c")
    declare_types(p)
    let e = constant ? c_constant_expression(p) : c_expression(p)
    return result(p, e, p.pos)
}

// the LR grammar's result for `text`, in `rd_result`'s form
def private lr_result(text : string; constant : bool = false) : string {
    var p : CLrParser
    c_parser_open_text(p.lexer.cp, text, "t.c")
    declare_types(p.lexer.cp)
    let e = constant ? c_lr_constant_expression(p) : c_lr_expression(p)
    return result(p.lexer.cp, e, p.lexer.cp.pos)
}

// the rows of `texts` whose LR result differs from the RD result, logged; the equal accepted and refused counts
def private compare(t : T?; texts : array<string>; tag : string; constant : bool = false) {
    var accepted = 0
    var refused = 0
    for (text in texts) {
        let rd = rd_result(text, constant)
        let lr = lr_result(text, constant)
        if (rd == lr) {
            if (starts_with(rd, "error:")) {
                refused++
            } else {
                accepted++
            }
        } else {
            to_log(LOG_INFO, "S2-DIFF {slice(text, 0, 60)}\n  rd: {slice(replace(rd, "\n", " | "), 0, 400)}\n  lr: {slice(replace(lr, "\n", " | "), 0, 400)}\n")
        }
        t |> equal(lr, rd, slice(text, 0, 60))
    }
    to_log(LOG_INFO, "S2-COUNT {tag} {accepted + refused}/{length(texts)} accepted={accepted} refused={refused}\n")
}

[test(description = "every expression input of test_c_parse_expr.das: the LR grammar's tree dump, cursor, nesting count and error equal the RD parser's")]
def test_lr_equals_rd(t : T?) {
    var inscope texts <- [for (text in ROWS); text]
    compare(t, texts, "rows")
}

[test(description = "the inputs test_c_parse_expr.das builds - the GNU `_Complex` combinations, every nesting-bound and expression-depth row, the 5000-term sum - and the known differences: the LR grammar's result equals the RD parser's")]
def test_lr_built_rows(t : T?) {
    var inscope texts <- built_rows()
    compare(t, texts, "built")
}

[test(description = "type names of every form - records, enums and their bodies, typeof, _Alignas, attributes, _Atomic, function declarators with parameter lists, a typedef name after a type specifier, refused words - at each place the expression grammar reads one: the LR result equals the RD parser's")]
def test_lr_type_forms(t : T?) {
    var inscope texts <- [for (text in TYPE_FORM_ROWS); text]
    compare(t, texts, "type-forms")
}

[test(description = "the constant-expression entry stops before an assignment or a comma and counts one nesting level, as c_constant_expression does")]
def test_lr_constant_expression(t : T?) {
    var inscope texts <- ["a ? b : c = d", "a + 1, 2", "a = 1", "a ? b, c : d", "(a = b)", "(T)\{1\}", "f(a, b)", "",
        nested("(", 254, "x", ")"), nested("(", 255, "x", ")"), "{repeat("a ? b : ", 3000)}c", "__builtin_offsetof(T, a[1])"]
    compare(t, texts, "constant", true)
}

[test(description = "an assignment read in an inner scope that shadows the typedef name is a parenthesised operand, and a cast once the scope closes; the cursor stops at the comma")]
def test_lr_scope_shadowing(t : T?) {
    var rd : CParser
    c_parser_open_text(rd, "(T)-x, (T)-x", "t.c")
    declare_types(rd)
    var lr : CLrParser
    c_parser_open_text(lr.lexer.cp, "(T)-x, (T)-x", "t.c")
    declare_types(lr.lexer.cp)
    c_scope_open(rd)
    c_scope_open(lr.lexer.cp)
    c_declare(rd, c_symbol(rd.unit, "T"), CBinding.ORDINARY)
    c_declare(lr.lexer.cp, c_symbol(lr.lexer.cp.unit, "T"), CBinding.ORDINARY)
    let first_rd = c_tree_dump(rd.ast, c_assignment(rd))
    t |> equal(c_tree_dump(lr.lexer.cp.ast, c_lr_assignment(lr)), first_rd)
    t |> equal(lr.lexer.cp.pos, rd.pos)
    c_scope_close(rd)
    c_scope_close(lr.lexer.cp)
    rd.pos++
    lr.lexer.cp.pos++
    let second_rd = c_assignment(rd)
    let second_lr = c_lr_assignment(lr)
    t |> equal(result(lr.lexer.cp, second_lr, lr.lexer.cp.pos), result(rd, second_rd, rd.pos))
}

[test(description = "the cursor stays at the end after an error, as the RD parser leaves it")]
def test_lr_cursor_after_error(t : T?) {
    var p : CLrParser
    c_parser_open_text(p.lexer.cp, "(a b", "t.c")
    declare_types(p.lexer.cp)
    c_lr_expression(p)
    t |> success(p.lexer.cp.failed && p.lexer.cp.pos == p.lexer.cp.last, "the cursor stays at the end after an error")
}

[test(description = "one LR parse of a call of 2001 arguments allocates no string and at most two heap blocks, the RD parser's bound in test_c_parse_expr.das")]
def test_lr_allocations(t : T?) {
    let text = build_string() $(var w) {
        w |> write("f(x")
        for (i in range(2000)) {
            w |> write(", a[{i}] * (T)b->c")
        }
        w |> write(")")
    }
    var p : CLrParser
    c_parser_open_text(p.lexer.cp, text, "t.c")
    declare_types(p.lexer.cp)
    let heap = int(heap_allocation_count())
    let strings = int(string_heap_allocation_count())
    let e = c_lr_expression(p)
    let heap_used = int(heap_allocation_count()) - heap
    let strings_used = int(string_heap_allocation_count()) - strings
    c_expect_end(p.lexer.cp)
    t |> success(!p.lexer.cp.failed && e >= 0, p.lexer.cp.err)
    to_log(LOG_INFO, "S2-ALLOC heap={heap_used} strings={strings_used} nodes={length(p.lexer.cp.ast.nodes)} tokens={length(p.lexer.cp.unit.toks)}\n")
    t |> equal(strings_used, 0, "string allocations")
    t |> success(heap_used <= 2, "heap allocations {heap_used} over {length(p.lexer.cp.ast.nodes)} nodes")
}

// the RD parser's `c_type_name` result for `text`, or the LR grammar's when `lr`, in `result`'s form
def private type_result(text : string; lr : bool) : string {
    var p : CLrParser
    c_parser_open_text(p.lexer.cp, text, "t.c")
    declare_types(p.lexer.cp)
    let n = lr ? c_lr_type_name(p) : c_type_name(p.lexer.cp)
    return result(p.lexer.cp, n, p.lexer.cp.pos)
}

[test(description = "the type-name entry reads what c_type_name reads: every declaration specifier, typedef names, pointers, nested, array and function declarators")]
def test_lr_type_name(t : T?) {
    var equal_rows = 0
    let texts = fixed_array("int (*)(void)", "int", "const T *", "unsigned long long", "int *const *", "int [3]", "int (*)[3]", "int [static 3]",
        "int [*]", "T", "const", "int int", "long T", "char *[]", "int *x", "", "struct S", "T const * volatile *restrict", "int ((*))[2][3]",
        "int [const 3]", "int [static]", "int [static *]", "long long long", "_Complex double", "int *[sizeof(T)]", "int [a = 1]", "double _Complex *",
        "struct S \{ int a; \}", "enum \{ A \}", "typeof(int)", "_Alignas(4) int", "__attribute__((unused)) int", "_Atomic(int)",
        "int (*)(int, char *)", "int (int)", "static int", "T T", "__int128", "int (*)(x)", "struct", "union U *", "int (*)(int T, T)")
    for (text in texts) {
        let rd = type_result(text, false)
        let lr = type_result(text, true)
        if (rd == lr) {
            equal_rows++
        } else {
            to_log(LOG_INFO, "S2-DIFF type {text}\n  rd: {replace(rd, "\n", " | ")}\n  lr: {replace(lr, "\n", " | ")}\n")
        }
        t |> equal(lr, rd, text)
    }
    to_log(LOG_INFO, "S2-COUNT type {equal_rows}/{length(texts)}\n")
}

// compound literals whose initializer lists hold `#embed` byte lists: `hi.bin` holds "hi!", `one.bin` "h"
let private EMBED_ROWS = fixed_array(
    "(unsigned char[])\{\n#embed \"hi.bin\"\n\}",
    "(int[])\{\n#embed \"one.bin\"\n\}[0] + 1",
    "(int[])\{ 1,\n#embed \"hi.bin\"\n, 2 \}",
    "(int[])\{\n#embed \"hi.bin\" suffix(+1)\n\}",
    "f((char[])\{\n#embed \"hi.bin\"\n,\})",
    "(T)\{ .a =\n#embed \"one.bin\"\n\}")

// the expression `text` read with the `#embed` files of `EMBED_ROWS` by the RD parser or the LR grammar,
// in `rd_result`'s form
def private embed_result(text : string; lr : bool) : string {
    var mem = new PpMemoryProvider()
    mem->add("t.c", text)
    mem->add("hi.bin", "hi!")
    mem->add("one.bin", "h")
    var p : CLrParser
    c_parser_open_source(p.lexer.cp, mem, "t.c", array<string>(), array<string>())
    declare_types(p.lexer.cp)
    let e = lr ? c_lr_expression(p) : c_expression(p.lexer.cp)
    return result(p.lexer.cp, e, p.lexer.cp.pos)
}

[test(description = "#embed byte lists in a compound literal's initializer list, read through the preprocessor: the LR expression entry's result equals the RD parser's")]
def test_lr_embed(t : T?) {
    for (text in EMBED_ROWS) {
        t |> equal(embed_result(text, true), embed_result(text, false), text)
    }
}
