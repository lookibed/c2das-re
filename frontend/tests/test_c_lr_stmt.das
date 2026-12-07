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
    "for (_Static_assert(1);;) ;")

// the rows whose forms the statement grammar does not read yet - asm statements, attributes at
// statements and after labels, a computed goto - each asserted to differ
let private PENDING = fixed_array(
    "l: __attribute__((unused)) ;", "\{ __attribute__((fallthrough)); __attribute__((unused)) int z; \}",
    "asm(\"nop\");", "__asm__ __volatile__ (\"\" ::: \"memory\");",
    "asm volatile inline (\"mov %1, %0\" : \"=r\"(x) : [in] \"r\"(y + 1), \"m\"(a[(1)]) : \"cc\", \"memory\");",
    "asm(\"\" : : : );", "asm(\"\" :: \"r\"(x));", "\{ asm(\"\" :: \"r\"(sizeof(enum \{ T \}))); sizeof(T); \}", "goto *p;",
    "asm goto (\"\" :::: l);", "asm(R\"(nop)\");", "asm(\"\" : \"=r\"(x) : \"r\"(y) : R\"(memory)\");",
    "\{ __attribute__((unused)) __attribute__((unused)); \}", "asm(\"\" : \"=r\"(x));")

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
// typedef name before a declaration; labels before `}`
let private SCOPE_ROWS = fixed_array(
    "\{ typedef int U; U y; \}", "\{ \{ typedef int U; \} U y; \}", "\{ if (x) \{ typedef int U; \} U y; \}",
    "\{ if (x) \{ typedef int U; U z; \} else \{ U w; \} \}", "\{ for (T i = 0; i; ) \{ T j; \} T k; \}",
    "\{ for (typedef int U; ; ) \{ U j; \} U k; \}", "\{ T: T x; \}", "\{ T: \}", "\{ a: b: int y; \}", "\{ a: b: \}",
    "\{ case 1: int y; \}", "\{ default: \}", "\{ x ? a : b; T y; \}", "\{ typedef int U, V; V v; \{ U U; U = 1; \} U w; \}",
    "\{ do \{ typedef int U; \} while (0); U y; \}", "\{ while (sizeof(enum \{ T \})) \{ T = 1; \} T y; \}",
    "\{ switch (x) \{ case 1: typedef int U; U u; \} U v; \}", "\{ int T = 1; T; \}", "\{ if (a) l: int y; \}",
    "\{ for (static int i = 0; ; ) ; \}", "\{ for (int i = 0 ; ; \}", "\{ for (int i = 0 @ ; ) ; \}",
    "\{ if (a) if (b) \{ typedef int U; \} else \{ U u; \} \}", "\{ if (a) ; else if (sizeof(enum \{ T \})) ; T y; \}",
    "\{ y = (\{ typedef int U; U z; z; \}); U w; \}")

// `p` over `text` with `T` a typedef name, as `test_c_parse_stmt.das` opens it
def private opened(var p : CParser; text : string) {
    c_parser_open_text(p, text, "t.c")
    c_declare(p, c_symbol(p.unit, "T"), CBinding.TYPEDEF)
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

// the statement `text` read to its end by the RD parser (`lr` false) or the LR grammar: its tree
// with the cursor after it and the table, or the first error; the side tables after either
def private statement_of(text : string; lr : bool) : string {
    var p : CLrParser
    opened(p.lexer.cp, text)
    let s = lr ? c_lr_statement(p) : c_statement(p.lexer.cp)
    let pos = p.lexer.cp.pos
    c_expect_end(p.lexer.cp)
    let side = c_side_dump(p.lexer.cp)
    return p.lexer.cp.failed ? "error: {p.lexer.cp.err}\n{side}" : "pos={pos}\n{c_tree_dump(p.lexer.cp.ast, s)}\ntable={table_of(p.lexer.cp)}\n{side}"
}

[test(description = "every literal statement input of test_c_parse_stmt.das and the jump statements' rows: the LR statement entry's tree, cursor, typedef-name table and error equal the RD parser's, but for the PENDING rows, each asserted to differ and logged with both results")]
def test_lr_stmt_equals_rd(t : T?) {
    var accepted = 0
    var refused = 0
    var inscope waiting <- {for (text in PENDING); text}
    var inscope texts <- [for (text in ROWS); text]
    texts |> push_from(JUMP_ROWS)
    texts |> push_from(SCOPE_ROWS)
    for (text in texts) {
        let rd = statement_of(text, false)
        let lr = statement_of(text, true)
        if (key_exists(waiting, text)) {
            t |> success(lr != rd, "a pending row is read equal now, take it off PENDING: {text}")
        } else {
            t |> equal(lr, rd, text)
        }
        if (rd == lr) {
            accepted += starts_with(rd, "error: ") ? 0 : 1
            refused += starts_with(rd, "error: ") ? 1 : 0
        } else {
            to_log(LOG_INFO, "S5-STMT-DIFF {text}\n  rd: {slice(replace(rd, "\n", " | "), 0, 300)}\n  lr: {slice(replace(lr, "\n", " | "), 0, 300)}\n")
        }
    }
    to_log(LOG_INFO, "S5-COUNT stmt {accepted + refused}/{length(texts)} accepted={accepted} refused={refused} pending={length(PENDING)}\n")
}
