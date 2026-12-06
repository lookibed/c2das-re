options gen2
options indenting = 4

module c_lr public

require math
require bison/bison_macro public
require c_parser public

//! The terminals of the LR grammar: each C token kind the expression grammar reads, by its `CTok`
//! value, and the three the lexer adapter makes: a typedef name, a type name read whole, and a
//! statement expression's compound statement read whole.
enum CLrTok {
    IDENTIFIER = 256
    INT_CONSTANT = 257
    FLOAT_CONSTANT = 258
    CHAR_CONSTANT = 259
    STRING_LITERAL = 260
    ELLIPSIS = 262
    ARROW = 263
    INC = 264
    DEC = 265
    SHL = 266
    SHR = 267
    LE = 268
    GE = 269
    EQ = 270
    NE = 271
    AND_AND = 272
    OR_OR = 273
    MUL_ASSIGN = 274
    DIV_ASSIGN = 275
    MOD_ASSIGN = 276
    ADD_ASSIGN = 277
    SUB_ASSIGN = 278
    SHL_ASSIGN = 279
    SHR_ASSIGN = 280
    AND_ASSIGN = 281
    XOR_ASSIGN = 282
    OR_ASSIGN = 283
    EXCLAIM = 33
    PERCENT = 37
    AMP = 38
    LPAREN = 40
    RPAREN = 41
    STAR = 42
    PLUS = 43
    COMMA = 44
    MINUS = 45
    PERIOD = 46
    SLASH = 47
    COLON = 58
    LESS = 60
    ASSIGN = 61
    GREATER = 62
    QUESTION = 63
    LBRACKET = 91
    RBRACKET = 93
    CARET = 94
    LBRACE = 123
    PIPE = 124
    RBRACE = 125
    TILDE = 126
    SIZEOF = 370
    ALIGNOF = 371
    GNU_ALIGNOF = 372
    EXTENSION = 377
    VA_ARG = 379
    OFFSETOF = 380
    TYPES_COMPATIBLE = 381
    FUNC_NAME = 382
    GENERIC = 390
    IMAGINARY = 391
    INT128 = 392
    AUTO_TYPE = 393
    LOCAL_LABEL = 394
    REAL_PART = 395
    IMAG_PART = 396
    TYPEDEF_NAME = 400
    TYPE_NAME = 401
    STMT_BODY = 402
}

//! A token the driver reads: its kind (a `CLrTok` value, or a kind the grammar does not know), its
//! place, its index in the unit's tokens, and for `TYPE_NAME` and `STMT_BODY` the node read whole.
struct CLrToken {
    kind : int
    line : int
    col : int
    index : int
    node : int
}

//! The lexer adapter: the RD parser's state - unit, tree, typedef-name table - and the token held.
struct CLrLexer {
    cp : CParser
    tok : CLrToken
    line : int
    col : int
    failed : bool
    err : string
    file : string
}

//! The LR parser: the driver's status over the adapter.
struct CLrParser : ParserStatus {
    lexer : CLrLexer
}

//! token `t` starts a type name, as the RD parser decides it
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-lexer")]
def private type_start(cp : CParser; t : int) : bool {
    let tok = cp.unit.toks[min(t, cp.last)]
    let k = tok.kind
    return ((k >= int(CTok.VOID) && k <= int(CTok.COMPLEX)) || (k >= int(CTok.CONST) && k <= int(CTok.ATOMIC))
        || (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM)) || k == int(CTok.TYPEOF) || k == int(CTok.ATTRIBUTE)
        || k == int(CTok.ALIGNAS) || k == int(CTok.INT128) || k == int(CTok.AUTO_TYPE) || k == int(CTok.IMAGINARY)
        || (k == int(CTok.IDENTIFIER) && c_is_typedef(cp, tok.sym)))
}

//! The next token for the driver: a typedef name by the table now, a type name after `(` or `,` read
//! whole by `c_type_name`, the compound statement after `(` read whole by `c_statement`; false at
//! the end of input or when a read-whole construct failed, its error the RD parser's.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-lexer")]
def c_lr_scan(var lx : CLrLexer) : bool {
    let t = lx.cp.pos
    let tk = lx.cp.unit.toks[t]
    lx.file = c_file_name(lx.cp.unit, tk.file)
    lx.line = tk.line
    lx.col = tk.col
    return false if (tk.kind == int(CTok.EOF))
    let prev = t > 0 ? lx.cp.unit.toks[t - 1].kind : int(CTok.EOF)
    var kind = tk.kind
    var n = -1
    if (tk.kind == int(CTok.LBRACE) && prev == int(CTok.LPAREN)) {
        n = c_statement(lx.cp)
        kind = int(CLrTok.STMT_BODY)
    } elif ((prev == int(CTok.LPAREN) || prev == int(CTok.COMMA)) && type_start(lx.cp, t)) {
        n = c_type_name(lx.cp, prev == int(CTok.LPAREN))
        kind = int(CLrTok.TYPE_NAME)
    } else {
        if (tk.kind == int(CTok.IDENTIFIER) && c_is_typedef(lx.cp, tk.sym)) {
            kind = int(CLrTok.TYPEDEF_NAME)
        }
        lx.cp.pos++
    }
    if (lx.cp.failed) {
        lx.failed = true
        lx.err = lx.cp.err
        return false
    }
    lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = n)
    return true
}

//! A new node of `kind` at token `tok` with its fields.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-grammar-charters")]
def c_lr_node(var cp : CParser; kind : CNode; tok : int; op : int = 0; a : int = -1; b : int = -1; c : int = -1) : int {
    let n = c_node(cp.ast, kind, tok)
    cp.ast.nodes[n].op = op
    cp.ast.nodes[n].a = a
    cp.ast.nodes[n].b = b
    cp.ast.nodes[n].c = c
    return n
}

//! The token node `n` starts at.
def c_lr_start(cp : CParser; n : int) : int => cp.ast.nodes[n].tok

//! `list` (first, last node) with node `n` appended.
def c_lr_append(var cp : CParser; list : int2; n : int) : int2 {
    var l = CList(head = list.x, tail = list.y)
    c_append(cp.ast, l, n)
    return int2(l.head, l.tail)
}

//! The encoding string literal token `t` names by its prefix: 0 none, 1 `u8`, 2 `u`, 3 `U`, 4 `L`.
def c_lr_literal_prefix(cp : CParser; t : int) : int {
    let first = c_byte(cp.unit, t, 0)
    if (first == 'L') {
        return 4
    } elif (first == 'U') {
        return 3
    } elif (first == 'u') {
        return c_byte(cp.unit, t, 1) == '8' ? 1 : 2
    }
    return 0
}

//! the closers a refusal names when the expected set holds no expression, by priority
let private CLOSERS = fixed_array(("COLON", "':'"), ("RBRACKET", "']'"), ("RBRACE", "'\}'"), ("RPAREN", "')'"), ("ASSIGN", "'='"), ("COMMA", "','"))

//! The `on_error` hook: the end of input in place of a token that ends the expression, as the RD
//! parser stops there; else the RD parser's `expected <what>, got <token>` at the token.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-errors")]
def c_lr_on_error(p : CLrParser; r : BisonRefusal; expected : block<() : array<int>>) : BisonAnswer {
    var inscope want <- invoke(expected)
    var inscope names <- {for (x in want); r.names[x] => true}
    return BisonAnswer(end_input = true) if (key_exists(names, r.names[r.eof]))
    let idx = r.term == r.eof ? p.lexer.cp.last : p.lexer.tok.index
    let tk = p.lexer.cp.unit.toks[idx]
    var what = ""
    var clang = ""
    if (key_exists(names, "IDENTIFIER") && key_exists(names, "INT_CONSTANT")) {
        what = "an expression"
        clang = "expected expression"
    } elif (key_exists(names, "IDENTIFIER")) {
        what = "a member name"
        clang = "expected identifier"
    } elif (key_exists(names, "TYPE_NAME")) {
        what = "a type name"
        clang = "expected a type"
    } elif (length(names) == 1 && key_exists(names, "LBRACE")) {
        what = "'\{' after a parenthesised type name"
    } else {
        for (c in CLOSERS) {
            if (key_exists(names, c._0) && (c._0 != "ASSIGN" || !key_exists(names, "MUL_ASSIGN"))) {
                what = c._1
                break
            }
        }
    }
    let got = tk.kind == int(CTok.EOF) ? "end of input" : "'{c_spelling(p.lexer.cp.unit, idx)}'"
    let text = tk.kind == int(CTok.UNKNOWN) ? (empty(clang) ? "expected {what}" : clang) : "expected {what}, got {got}"
    return BisonAnswer(text = text, line = tk.line, col = tk.col)
}
