options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/strings_boost
require ../c_grammar.das
require ../c_dump.das

//! `frontend/c_grammar.das`'s statement entry against `frontend/c_parser.das`'s `c_statement`: every
//! literal statement input of `test_c_parse_stmt.das` read by both, the trees dumped by
//! `c_tree_dump` byte for byte, the cursor, the typedef-name table and each error's text and place.

// the literal inputs of `test_c_parse_stmt.das`'s `stmt` rows, a generated copy: that file exports
// no row table
let private ROWS = fixed_array(
    "\{ int a = 1; a++; \{ ; \} T b; \}", "\{\}", "\{ static int s; _Static_assert(1, \"m\"); \}", "f(x), y = 2;", ";",
    "\{ goto out; continue; break; return; return a + 1; \}", "\{ x @; \}", "l: x;", "T: x;", "\{ T: x; \}",
    "switch (x) \{ case 1 ... 3: case (T)4 + sizeof(T): break; default: ; \}", "a: b: default: x;",
    "l: __attribute__((unused)) ;", "\{ l: \}", "\{ l: int y; \}", "if (a) x; else y;", "if (a) if (b) x; else y;",
    "if (a) x; else if (b) y; else z;", "while (i < n) i++;", "do x--; while (x);", "for (;;) ;",
    "for (i = 0; i < n; i++) break;", "for (int i = 0, j; ; ) continue;", "for (T x; x; ) ;", "for (auto int i = 0; ; ) ;",
    "for (register int i = 0; ; ) ;", "\{ __extension__ int y; __extension__ y++; \}",
    "\{ __attribute__((fallthrough)); __attribute__((unused)) int z; \}", "y = (\{ int z = 1; z + 1; \});", "asm(\"nop\");",
    "__asm__ __volatile__ (\"\" ::: \"memory\");",
    "asm volatile inline (\"mov %1, %0\" : \"=r\"(x) : [in] \"r\"(y + 1), \"m\"(a[(1)]) : \"cc\", \"memory\");",
    "asm(\"\" : : : );", "asm(\"\" :: \"r\"(x));", "\{ asm(\"\" :: \"r\"(sizeof(enum \{ T \}))); sizeof(T); \}",
    "\{ __extension__ __attribute__((unused)); \}", "\{ for (int T = 0; T < 1; T++) ; T y; \}",
    "\{ for (int T = 0; T < 1; T++) \{ T = 2; \} T z; \}", "\{ \{ int T; T = 1; \} T c; \}",
    "\{ \{ typedef char U; U c; \} U d; \}", "\{ if (1) \{ int T; \} T a; while (1) \{ int T; \} T b; \}",
    "\{ if (sizeof(enum \{ T \})) ; T x; \}", "if (1) sizeof(enum \{ T \}); else (T)1;",
    "\{ while (sizeof(enum \{ T \})) ; T x; \}", "\{ for (; sizeof(enum \{ T \}); ) ; T x; \}",
    "\{ do ; while (sizeof(enum \{ T \})); T x; \}", "\{ switch (sizeof(enum \{ T \})) ; T x; \}", "goto *p;",
    "asm goto (\"\" :::: l);", "\{ __label__ a; \}", "p = &&l;", "\{ int g(void) \{ return 0; \} \}",
    "\{ __attribute__((x)) x++; \}", "asm(R\"(nop)\");", "asm(\"\" : \"=r\"(x) : \"r\"(y) : R\"(memory)\");", "x = (\{ 1; \};",
    "while (1 ;", "do ; while 1);", "do ; while (1;", "for ;;) ;", "for (;;i ;",
    "\{ if (sizeof(enum \{ T \})) ; else if (1) ; T x; \}", "\{ __extension__ __extension__ int x; \}",
    "\{ __attribute__((unused)) __attribute__((unused)); \}", "\{ __attribute__((unused)", "asm(\"\" : \"=r\"(x));",
    "for (_Static_assert(1);;) ;", "do x; while (a);", "while (a) return b;", "for (;;) goto l;", "switch (a) ;",
    "\{ break; \}")

// the jump statements alone, their values, the missing `;` after each statement form at a bad byte,
// and labels - a typedef name as one, a run of them, one in each substatement place
let private JUMP_ROWS = fixed_array(
    "return a + 1;", "return;", "return f(x), y;", "goto out;", "goto T;", "continue;", "break;", "return x @",
    "goto l @", "continue @", "break @", "return @", "do x; while (y) @", "x @", "if (a) return b; else goto c;",
    "while (a) do return; while (b);", "goto 1;", "return a b;", "l: goto l;", "if (a) l: x; else T: y;",
    "l: m: return;", "do l: x; while (y);", "l: @", "x ? l : m;", "for (;; i++) l: x;", "for (i = 0;;) for (;;) ;",
    "for (a, b; c; d, e) ;", "\{ \{ \} if (a) \{ x; \} else \{ l: \{ y; \} \} \}", "while (a) \{ break; \}", "\{ x; @ \}", "\{ x;")

// the scope-sensitive rows: a typedef name declared in a block, a `for`'s first clause, an `if`'s or
// a loop's substatement, used in the next statement and after the scope ends; a label named like a
// typedef name before a declaration; labels before `}`; statement expressions' blocks
let private ASM_ROWS = fixed_array(
    "asm volatile volatile (\"\");", "asm goto goto (\"\");", "asm goto (\"\" : : : );", "asm goto (\"\" : );",
    "asm (\"\" : : : : l);", "asm (L\"x\");", "asm (\"\" : u8\"r\"(x));", "asm(\"\" : [T] \"r\"(x));",
    "asm(\"\" : \"=r\"(x)) @", "asm @", "asm volatile goto (\"\" :::: a, b);", "asm(\"\" : [1] \"r\"(x));",
    "asm(\"\" ::: L\"cc\");", "asm(\"a\" \"b\");", "asm(x);", "asm(\"\" : \"r\" x);", "goto *p @", "goto *;",
    "l: __attribute__((unused)) __attribute__((cold)) x;", "\{ l: __attribute__((unused)) int y; \}",
    "\{ l: __attribute__((unused)) \}", "if (a) __attribute__((fallthrough)); else ;", "__attribute__((x)) x;",
    "\{ case 1: __attribute__((fallthrough)); \}", "T: __attribute__((unused)) T: ;", "l: __attribute__((x(1 +))) ;")

let private SCOPE_ROWS = fixed_array(
    "\{ typedef int U; U y; \}", "\{ \{ typedef int U; \} U y; \}", "\{ if (x) \{ typedef int U; \} U y; \}",
    "\{ if (x) \{ typedef int U; U z; \} else \{ U w; \} \}", "\{ for (T i = 0; i; ) \{ T j; \} T k; \}",
    "\{ for (typedef int U; ; ) \{ U j; \} U k; \}", "\{ T: T x; \}", "\{ T: \}", "\{ a: b: int y; \}", "\{ a: b: \}",
    "\{ case 1: int y; \}", "\{ default: \}", "\{ x ? a : b; T y; \}", "\{ typedef int U, V; V v; \{ U U; U = 1; \} U w; \}",
    "\{ do \{ typedef int U; \} while (0); U y; \}", "\{ while (sizeof(enum \{ T \})) \{ T = 1; \} T y; \}",
    "\{ switch (x) \{ case 1: typedef int U; U u; \} U v; \}", "\{ int T = 1; T; \}", "\{ if (a) l: int y; \}",
    "\{ for (static int i = 0; ; ) ; \}", "\{ for (int i = 0 ; ; \}", "\{ for (int i = 0 @ ; ) ; \}",
    "\{ if (a) if (b) \{ typedef int U; \} else \{ U u; \} \}", "\{ if (a) ; else if (sizeof(enum \{ T \})) ; T y; \}",
    "\{ y = (\{ typedef int U; U z; z; \}); U w; \}", "x = (\{ int T; T = 1; T; \}) + (T)1;",
    "\{ int a = (\{ typedef int U; U u = 1; u; \}), b; U c; \}", "\{ typedef int V = (\{ 1; \}); \}", "x = (\{ l: \});",
    "x = (\{ if (a) \{ typedef int U; \} U y; \});", "x = (\{ for (int T = 0; ; ) ; T; \});",
    "\{ if (a) ; else sizeof(enum \{ T \}); T y; \}", "\{ if (sizeof(enum \{ T \})) ; else (T)1; \}")

// GNU `name:` designators in compound literals and initializers: a compound literal right of `=`, a
// nested brace, a plain initializer, a call argument, after a cast and a parenthesis, mixed with
// `.name =` and `[i] =`, in a substatement after `)`
let private GNU_NAME_ROWS = fixed_array(
    "y = (struct S)\{a:1\};", "y = (struct S)\{a:1, b:2\};", "y = (T)\{ a: \{ b: 1 \}, c: \{ 2 \} \};",
    "\{ struct S s = \{a:1\}; s = (struct S)\{b:2\}; \}", "f((struct S)\{a:1\});", "f(x, (T)\{a:1\}, y);",
    "y = (int)(T)\{a:1\}.a;", "y = ((T)\{a:1\});", "y = (T)\{a:1, .b = 2, [0] = 3, c: 4\};",
    "x = 1, y = (T)\{a:1\};", "if (c) y = (T)\{a:1\};", "while (c) y = (T)\{a:1\};", "y += ((T)\{a:1\}).a;",
    "y = c ? (T)\{a:1\} : (T)\{b:2\};", "return (T)\{a:1\};", "y = (T)\{T:1\};")

// labels, `case` and `default` ended with their statement and asm statements at their `)`: nested
// labels, a compound statement, a declaration, a null statement, a label before `}`, a GNU range,
// asm with operands and clobbers; a label, a typedef name's too, after each token a statement starts
// after - `;`, `{`, a block's `}`, a label's and a `case`'s `:`, `else`, `do` and a head's `)`
let private END_ROWS = fixed_array(
    "switch (c) \{ case 1: case 2: x++; \}", "\{ case 3 ... 5: y; default: l1: x; \}", "\{ case 6: \{ x; \} case 8: ; \}",
    "\{ l3: int z = 1; \}", "l2: \{ y; \}", "l4: l5: ;", "\{ l6: \}", "\{ x; l7: \}", "\{ a: b: \}", "\{ l: T y, z[2]; \}",
    "\{ l: struct \{ int a; \} s; \}", "\{ default: l: __attribute__((unused)) x; \}",
    "__asm__ volatile (\"mov %1, %0\" : \"=r\"(x) : \"r\"(y) : \"cc\", \"memory\");", "asm(\"nop\");",
    "l: asm(\"\" ::: \"memory\");", "if (a) l: asm(\"\" : \"=r\"(x)); else ;",
    "\{ x; l8: y; \}", "\{ l9: y; \}", "\{ \{ x; \} l10: y; \}", "\{ l11: l12: y; \}", "switch (c) \{ case 1: l13: y; \}",
    "if (a) x; else l14: y;", "do l15: x; while (a);", "if (a) l16: x;", "while (a) l17: x;", "for (;;) l18: x;",
    "\{ x; T: y; \}", "\{ \{ x; \} T: y; \}", "if (a) x; else T: y;", "do T: x; while (a);", "if (a) T: x;")

// the rows `test_c_parse_stmt.das` builds by interpolation - the long label and `else if` runs, the
// nesting bound at blocks and `if` bodies, each recursive form's long chain - built the same way
def private built_rows() : array<string> {
    return <- [
        "{repeat("l: ", 3000)};", "if (a) x;{repeat(" else if (a) x;", 3000)} else y;", "{repeat("\{", 256)}{repeat("\}", 256)}",
        "{repeat("\{", 257)}{repeat("\}", 257)}", "{repeat("if (a) ", 255)}x;", "{repeat("if (a) ", 256)}x;",
        "{repeat("\{", 3000)}", "{repeat("if (a) ", 3000)}", "{repeat("while (a) ", 3000)}", "{repeat("for (;;) ", 3000)}",
        "{repeat("do ", 3000)}", "{repeat("switch (a) ", 3000)}", "{repeat("(\{", 3000)}", "{repeat("x = (\{ ", 3000)}",
        "{repeat("l: \{ ", 3000)}", "{repeat("if (1) ", 256)};", "{repeat("if (1) ", 257)};",
        "{repeat("do ", 255)};{repeat(" while (a);", 255)}", "{repeat("do ", 256)};{repeat(" while (a);", 256)}",
        "{repeat("if (a) ; else ", 256)};", "{repeat("for (;;) ", 255)}\{ int T; \}", "\{{repeat("if (a) ", 254)}\{ x; \} \}"]
}

// the malformed statements and asm string literal cases of `test_c_parse_stmt.das`, a generated copy
let private CASE_ROWS = fixed_array(
    "asm(L\"nop\");", "asm(\"\" L\"nop\");", "asm(u8\"nop\");", "asm(\"\" : L\"=r\"(x));", "asm(\"\" ::: u\"memory\");",
    "asm(\"\" : [o] U\"=r\"(x));", "asm(\"\" : \"=r\"(x) : u8\"r\"(y));", "asm(LR\"(a)\");", "asm(u8\"a\" L\"b\");",
    "\{ x; ", "if x) ;", "if (x ;", "if (x) int y;", "while (x) ", "switch x;", "do x; (x);", "do x; while (x)", "for (;;",
    "for (int i = 0 i;;) ;", "for (i; i ) ;", "for (i i;;) ;", "goto 1;", "return 1", "case 1 x;", "case 1 ... ;", "default x;", "x",
    "else x;", "asm(x);", "asm \"\";", "asm volatile volatile (\"\");", "asm(\"\" : , );", "asm(\"\" : [1] \"r\"(x));",
    "asm(\"\" : [o \"r\"(x));", "asm(\"\" : \"=r\" x);", "asm(\"\" : \"=r\"(x);", "if (1) l: int x;", "switch (1) case 1: int x;",
    "while (1) l: int x;", "asm(\"\" : \"r\"(x) : : : );", "asm(\"\" : \"r\"(x", "asm(\"nop\")")

// pragma annotations at each place a statement reads them - a compound statement's start, between
// items, after a label, before a block's declaration, a substatement, the entry's first token, inside
// an expression: pack, `align=` and `ms_struct` passed, floating-point ones and loop hints
let private PRAGMA_ROWS = fixed_array(
    "\{ _Pragma(\"pack(1)\") x; \}", "\{ x; _Pragma(\"pack(push, 2)\") y; \}", "\{ l: _Pragma(\"pack(1)\") x; \}",
    "\{ _Pragma(\"pack(1)\") int y; \}", "\{ l: _Pragma(\"pack(1)\") int y; \}", "\{ l: _Pragma(\"pack(1)\") \}",
    "\{ x; _Pragma(\"pack(1)\") \}", "_Pragma(\"pack(1)\") x;", "if (a) _Pragma(\"pack(1)\") x;", "l: _Pragma(\"pack(1)\") x;",
    "x = _Pragma(\"pack(1)\") 1;", "\{\n#pragma options align=packed\nx; \}", "\{ x;\n#pragma options align=reset\ny; \}",
    "\{\n#pragma ms_struct on\nx; \}", "\{ x;\n#pragma ms_struct off\ny; \}", "\{ x; _Pragma(\"STDC FP_CONTRACT ON\") y; \}",
    "\{ x; _Pragma(\"float_control(precise, on)\") y; \}", "\{ x; _Pragma(\"clang fp contract(fast)\") y; \}",
    "\{ x; _Pragma(\"STDC FENV_ACCESS ON\") y; \}", "if (a) _Pragma(\"STDC FP_CONTRACT ON\") x;",
    "\{ l: _Pragma(\"STDC FP_CONTRACT OFF\") x; \}", "_Pragma(\"STDC FP_CONTRACT ON\") x;",
    "\{ _Pragma(\"pack(1)\") _Pragma(\"STDC FP_CONTRACT ON\") x; \}", "\{ _Pragma(\"STDC FP_CONTRACT ON\") x; \}",
    "\{ x; _Pragma(\"unroll 4\") for (;;) break; \}", "\{ _Pragma(\"clang loop unroll(enable)\") while (1) ; \}",
    "\{ x; _Pragma(\"unroll\") y; \}", "do _Pragma(\"pack(1)\") x; while (0);", "\{ a: b: _Pragma(\"pack(1)\") c: x; \}",
    "switch (x) \{ case 1: _Pragma(\"pack(1)\") break; \}", "\{ __attribute__((unused)) _Pragma(\"pack(1)\") ; \}",
    "for (_Pragma(\"pack(1)\") int i = 0;;) ;", "\{ l: __attribute__((unused)) _Pragma(\"pack(1)\") x; \}",
    "\{ int x = (_Pragma(\"pack(1)\") 1); \}", "\{ _Pragma(\"pack(1)\") \{ _Pragma(\"pack(pop)\") \} \}",
    "while (1) _Pragma(\"pack(1)\") \{ x; \}",
    "\{ _Pragma(\"STDC FP_CONTRACT ON\") \{ x; \} \}", "\{ _Pragma(\"float_control(push)\") x; \}", "\{ _Pragma(\"clang fp eval_method(double)\") _Pragma(\"clang fp reassociate(on)\") x; \}",
    "\{ _Pragma(\"float_control(precise, off)\") _Pragma(\"STDC FENV_ACCESS ON\") x; \}", "\{ \{ _Pragma(\"clang fp contract(fast)\") \} x; \}", "y = (\{ _Pragma(\"STDC FP_CONTRACT OFF\") 1; \});",
    "\{ _Pragma(\"STDC FP_CONTRACT ON\") x @ \}", "\{ \{ _Pragma(\"clang fp contract(fast)\") \{ x; \} \} y @ \}",
    "\{ _Pragma(\"unroll 1\") _Pragma(\"unroll 4\") for (;;) break; \}", "\{ _Pragma(\"clang loop unroll(enable) unroll(full)\") while (1) ; \}", "\{ _Pragma(\"unroll 0\") do ; while (0); \}", "\{ _Pragma(\"unroll(4\") for (;;) ; \}",
    "\{ _Pragma(\"unroll 4\") \}", "\{ l: _Pragma(\"unroll 2\") for (;;) ; \}", "\{ _Pragma(\"unroll -1\") for (;;) ; \}", "\{ _Pragma(\"clang loop vectorize(bogus)\") for (;;) ; \}")

// `p` over `text` with `T` a typedef name, as `test_c_parse_stmt.das` opens it
def private opened(var p : CParser; text : string) {
    c_parser_open_text(p, text, "t.c")
    c_declare(p, c_symbol(p.unit, "T"), CBinding.TYPEDEF)
}

// the statement `text` read to its end by the RD parser (`lr` false) or the LR grammar: its tree
// with the cursor after it and the table, or the first error; the side tables after either
def private statement_of(text : string; lr : bool) : string {
    var p : CLrParser
    opened(p.lexer.cp, text)
    let s = lr ? c_lr_statement(p) : c_statement(p.lexer.cp)
    let pos = p.lexer.cp.pos
    c_expect_end(p.lexer.cp)
    let side = c_side_dump(p.lexer.cp)
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}" : "pos={pos}\n{c_tree_dump(p.lexer.cp.ast, s)}\ntable={c_typedef_table(p.lexer.cp)}\n{side}"
}

[test(description = "every literal statement input of test_c_parse_stmt.das, the jump, scope, asm and case rows, the rows it builds by interpolation: the LR statement entry's tree, cursor, typedef-name table and error equal the RD parser's")]
def test_lr_stmt_equals_rd(t : T?) {
    var accepted = 0
    var refused = 0
    var inscope texts <- [for (text in ROWS); text]
    texts |> push_from(JUMP_ROWS)
    texts |> push_from(SCOPE_ROWS)
    texts |> push_from(ASM_ROWS)
    texts |> push_from(CASE_ROWS)
    texts |> push_from(GNU_NAME_ROWS)
    texts |> push_from(END_ROWS)
    var inscope built <- built_rows()
    texts |> push_from(built)
    for (text in texts) {
        let rd = statement_of(text, false)
        let lr = statement_of(text, true)
        t |> equal(lr, rd, text)
        if (rd == lr) {
            accepted += starts_with(rd, "error: ") ? 0 : 1
            refused += starts_with(rd, "error: ") ? 1 : 0
        } else {
            to_log(LOG_INFO, "S6-STMT-DIFF {text}\n  rd: {slice(replace(rd, "\n", " | "), 0, 300)}\n  lr: {slice(replace(lr, "\n", " | "), 0, 300)}\n")
        }
    }
    to_log(LOG_INFO, "S6-COUNT stmt {accepted + refused}/{length(texts)} accepted={accepted} refused={refused}\n")
}

// the statement `text` read through the preprocessor, which makes its pragmas annotation tokens, in
// `statement_of`'s form
def private pragma_statement_of(text : string; lr : bool) : string {
    var mem = new PpMemoryProvider()
    mem->add("t.c", text)
    var p : CLrParser
    c_parser_open_source(p.lexer.cp, mem, "t.c", array<string>(), array<string>())
    c_declare(p.lexer.cp, c_symbol(p.lexer.cp.unit, "T"), CBinding.TYPEDEF)
    let s = lr ? c_lr_statement(p) : c_statement(p.lexer.cp)
    let pos = p.lexer.cp.pos
    c_expect_end(p.lexer.cp)
    let side = c_side_dump(p.lexer.cp)
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}" : "pos={pos}\n{c_tree_dump(p.lexer.cp.ast, s)}\ntable={c_typedef_table(p.lexer.cp)}\n{side}"
}

[test(description = "pragma annotations at every statement place the RD parser's statement_pragmas and compound read them: the LR statement entry's tree, cursor, typedef-name table, side tables and error equal the RD parser's")]
def test_lr_stmt_pragmas(t : T?) {
    var accepted = 0
    var refused = 0
    for (text in PRAGMA_ROWS) {
        let rd = pragma_statement_of(text, false)
        let lr = pragma_statement_of(text, true)
        if (rd == lr) {
            accepted += starts_with(rd, "error: ") ? 0 : 1
            refused += starts_with(rd, "error: ") ? 1 : 0
        } else {
            to_log(LOG_INFO, "S7-PRAGMA-DIFF {text}\n  rd: {slice(replace(rd, "\n", " | "), 0, 300)}\n  lr: {slice(replace(lr, "\n", " | "), 0, 300)}\n")
        }
        t |> equal(lr, rd, text)
    }
    to_log(LOG_INFO, "S7-COUNT pragma {accepted + refused}/{length(PRAGMA_ROWS)} accepted={accepted} refused={refused}\n")
}
