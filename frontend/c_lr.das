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
    CONST_START = 403
    ASSIGN_START = 404
}

//! A token the driver reads: its kind (a `CLrTok` value, or a kind the grammar does not know), its
//! place, its index in the unit's tokens, for `TYPE_NAME` and `STMT_BODY` the node read whole, and
//! for a `(` the cast level it opened.
struct CLrToken {
    kind : int
    line : int
    col : int
    index : int
    node : int
    casts : int
}

//! A bracket open at the scanned token, as the nesting count reads it (`#c-lr-depth`).
enum CLrNest {
    PAREN
    CALL
    CAST
    SIZE_TYPE
    STMT
    VA_ARG
    OFFSETOF
    TYPES
    INDEX
    DESIGNATOR
    COND
    INIT
}

//! What the next token starts, as the nesting count reads it (`#c-lr-depth`).
enum CLrSlot {
    NONE
    ASSIGN
    ELSE
    CONSTANT
    ITEM
    VALUE
}

//! An initializer list item's part at the scanned token.
enum CLrItem {
    START
    DESIGNATORS
    VALUE
    GNU_NAME
}

//! An open bracket and, for an initializer list, the part of its item at the scanned token.
struct CLrBracket {
    kind : CLrNest
    part : CLrItem
}

//! The lexer adapter: the RD parser's state - unit, tree, typedef-name table - the token held, the
//! terminal returned before the first token, and the nesting count's brackets and slot.
struct CLrLexer {
    cp : CParser
    tok : CLrToken
    line : int
    col : int
    failed : bool
    err : string
    file : string
    lead : int
    nest : array<CLrBracket>
    slot : CLrSlot
    operand : bool
    after_type : bool
    top_comma : bool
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

// `k` starts a unary expression by a prefix operator or keyword, as the RD parser's `is_prefix` decides
def private is_prefix(k : int) : bool {
    return (k == int(CTok.INC) || k == int(CTok.DEC) || k == int(CTok.AMP) || k == int(CTok.STAR) || k == int(CTok.PLUS)
        || k == int(CTok.MINUS) || k == int(CTok.TILDE) || k == int(CTok.EXCLAIM) || k == int(CTok.SIZEOF)
        || k == int(CTok.ALIGNOF) || k == int(CTok.GNU_ALIGNOF) || k == int(CTok.EXTENSION))
}

def private is_size_word(k : int) : bool => k == int(CTok.SIZEOF) || k == int(CTok.ALIGNOF) || k == int(CTok.GNU_ALIGNOF)

def private is_assign_op(k : int) : bool => k == int(CTok.ASSIGN) || (k >= int(CTok.MUL_ASSIGN) && k <= int(CTok.OR_ASSIGN))

def private top_nest(lx : CLrLexer) : CLrNest => empty(lx.nest) ? CLrNest.PAREN : lx.nest[length(lx.nest) - 1].kind

def private kind_at(lx : CLrLexer; t : int) : int => lx.cp.unit.toks[min(t, lx.cp.last)].kind

//! the levels the RD parser enters at token `t` of kind `k`, `prev` the kind before it
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def private levels_at(var lx : CLrLexer; t, k, prev : int) : int {
    var n = 0
    let slot = lx.slot
    lx.slot = CLrSlot.NONE
    if (slot == CLrSlot.ITEM && !empty(lx.nest)) {
        var part = CLrItem.VALUE
        if (k == int(CTok.PERIOD) || k == int(CTok.LBRACKET)) {
            part = CLrItem.DESIGNATORS
        } elif (k == int(CTok.IDENTIFIER) && kind_at(lx, t + 1) == int(CTok.COLON)) {
            part = CLrItem.GNU_NAME
        } elif (k != int(CTok.LBRACE) && k != int(CTok.RBRACE)) {
            n++
        }
        lx.nest[length(lx.nest) - 1].part = part
    } elif (slot == CLrSlot.ASSIGN || slot == CLrSlot.ELSE || slot == CLrSlot.CONSTANT) {
        n++
    } elif (slot == CLrSlot.VALUE && k != int(CTok.LBRACE)) {
        n++
    }
    if (lx.operand && is_prefix(k)) {
        n++
    } elif (lx.operand && k == int(CTok.LPAREN) && !is_size_word(prev) && type_start(lx.cp, t + 1)) {
        n++
    } elif (k == int(CTok.LBRACE) && (lx.after_type || slot == CLrSlot.ITEM || slot == CLrSlot.VALUE)) {
        n++
    }
    return n
}

//! the bracket a `(` opens after a token of kind `prev`
def private paren_kind(lx : CLrLexer; t, prev : int) : CLrNest {
    if (prev == int(CTok.VA_ARG)) {
        return CLrNest.VA_ARG
    } elif (prev == int(CTok.OFFSETOF)) {
        return CLrNest.OFFSETOF
    } elif (prev == int(CTok.TYPES_COMPATIBLE)) {
        return CLrNest.TYPES
    } elif (!lx.operand) {
        return CLrNest.CALL
    } elif (type_start(lx.cp, t + 1)) {
        return is_size_word(prev) ? CLrNest.SIZE_TYPE : CLrNest.CAST
    }
    return kind_at(lx, t + 1) == int(CTok.LBRACE) ? CLrNest.STMT : CLrNest.PAREN
}

//! the slot a `,`, `:`, assignment operator or `...` of kind `k` leaves, the item part it ends
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def private after_separator(var lx : CLrLexer; k : int; top : CLrNest; part : CLrItem) {
    if (k == int(CTok.COMMA) && top == CLrNest.INIT) {
        lx.slot = CLrSlot.ITEM
    } elif (k == int(CTok.COMMA)) {
        let inner = top == CLrNest.PAREN || top == CLrNest.CALL || top == CLrNest.INDEX || top == CLrNest.COND
        lx.slot = (empty(lx.nest) ? lx.top_comma : inner) ? CLrSlot.ASSIGN : CLrSlot.NONE
    } elif (k == int(CTok.COLON) && top == CLrNest.COND && !empty(lx.nest)) {
        lx.nest |> pop()
        lx.slot = CLrSlot.ELSE
    } elif ((k == int(CTok.COLON) && top == CLrNest.INIT && part == CLrItem.GNU_NAME)
            || (k == int(CTok.ASSIGN) && top == CLrNest.INIT && part == CLrItem.DESIGNATORS)) {
        lx.nest[length(lx.nest) - 1].part = CLrItem.VALUE
        lx.slot = CLrSlot.VALUE
    } elif (is_assign_op(k)) {
        lx.slot = CLrSlot.ASSIGN
    } elif (k == int(CTok.ELLIPSIS) && top == CLrNest.DESIGNATOR) {
        lx.slot = CLrSlot.CONSTANT
    }
}

//! the brackets, the slot and the operand position after token `t` of kind `k`
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def private after_token(var lx : CLrLexer; t, k, prev : int) {
    let was_operand = lx.operand
    let top = top_nest(lx)
    let part = empty(lx.nest) ? CLrItem.VALUE : lx.nest[length(lx.nest) - 1].part
    lx.operand = true
    lx.after_type = false
    if (k == int(CTok.LPAREN)) {
        let nest = paren_kind(lx, t, prev)
        lx.nest |> push(CLrBracket(kind = nest))
        if (nest == CLrNest.PAREN || nest == CLrNest.VA_ARG || (nest == CLrNest.CALL && kind_at(lx, t + 1) != int(CTok.RPAREN))) {
            lx.slot = CLrSlot.ASSIGN
        }
    } elif (k == int(CTok.RPAREN) || k == int(CTok.RBRACKET) || k == int(CTok.RBRACE)) {
        if (!empty(lx.nest)) {
            lx.nest |> pop()
        }
        lx.after_type = top == CLrNest.CAST || top == CLrNest.SIZE_TYPE
        lx.operand = k == int(CTok.RPAREN) && top == CLrNest.CAST
    } elif (k == int(CTok.LBRACKET)) {
        let desig = top == CLrNest.OFFSETOF || (top == CLrNest.INIT && part == CLrItem.DESIGNATORS)
        lx.nest |> push(CLrBracket(kind = desig ? CLrNest.DESIGNATOR : CLrNest.INDEX))
        lx.slot = desig ? CLrSlot.CONSTANT : CLrSlot.ASSIGN
    } elif (k == int(CTok.LBRACE)) {
        lx.nest |> push(CLrBracket(kind = CLrNest.INIT))
        lx.slot = CLrSlot.ITEM
    } elif (k == int(CTok.QUESTION)) {
        lx.nest |> push(CLrBracket(kind = CLrNest.COND))
        lx.slot = kind_at(lx, t + 1) == int(CTok.COLON) ? CLrSlot.NONE : CLrSlot.ASSIGN
    } elif (k == int(CTok.COMMA) || k == int(CTok.COLON) || k == int(CTok.ELLIPSIS) || is_assign_op(k)) {
        after_separator(lx, k, top, part)
    } elif (k == int(CTok.INC) || k == int(CTok.DEC)) {
        lx.operand = was_operand
    } else {
        lx.operand = (is_prefix(k) || (k >= int(CTok.SHL) && k <= int(CTok.OR_OR)) || k == int(CTok.SLASH) || k == int(CTok.PERCENT)
            || k == int(CTok.LESS) || k == int(CTok.GREATER) || k == int(CTok.CARET) || k == int(CTok.PIPE))
    }
}

//! the RD parser's refusal past `C_MAX_DEPTH` at token `t`, as its `enter` words it
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def private refuse_depth(var lx : CLrLexer; t : int) {
    lx.cp.failed = true
    lx.cp.err = empty(lx.cp.refusal) ? "{c_where(lx.cp.unit, t)}: nesting deeper than {C_MAX_DEPTH} levels is not parsed" : lx.cp.refusal
    lx.cp.pos = lx.cp.last
    lx.failed = true
    lx.err = lx.cp.err
}

//! The next token for the driver: the entry's lead terminal first; a typedef name by the table now,
//! a type name read whole by `c_type_name` where the brackets ask for one, the compound statement
//! after a statement expression's `(` read whole by `c_statement`; the levels the RD parser enters
//! at the token counted first; false at the end of input, past the nesting bound, or when a
//! read-whole construct failed, its error the RD parser's.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-lexer")]
def c_lr_scan(var lx : CLrLexer) : bool {
    let t = lx.cp.pos
    let tk = lx.cp.unit.toks[t]
    lx.file = c_file_name(lx.cp.unit, tk.file)
    lx.line = tk.line
    lx.col = tk.col
    if (lx.lead != 0) {
        lx.tok = CLrToken(kind = lx.lead, line = tk.line, col = tk.col, index = t, node = -1)
        lx.lead = 0
        return true
    }
    return false if (tk.kind == int(CTok.EOF))
    let prev = t > 0 ? lx.cp.unit.toks[t - 1].kind : int(CTok.EOF)
    let levels = levels_at(lx, t, tk.kind, prev)
    lx.cp.depth += levels
    if (levels > 0 && lx.cp.depth > C_MAX_DEPTH) {
        refuse_depth(lx, t)
        return false
    }
    let top = top_nest(lx)
    let opened = !empty(lx.nest)
    var kind = tk.kind
    var n = -1
    if (tk.kind == int(CTok.LBRACE) && prev == int(CTok.LPAREN) && opened && top == CLrNest.STMT) {
        n = c_statement(lx.cp)
        kind = int(CLrTok.STMT_BODY)
        lx.operand = false
    } elif (opened && ((prev == int(CTok.LPAREN) && (top == CLrNest.CAST || top == CLrNest.SIZE_TYPE || top == CLrNest.OFFSETOF || top == CLrNest.TYPES))
            || (prev == int(CTok.COMMA) && (top == CLrNest.VA_ARG || top == CLrNest.TYPES))) && type_start(lx.cp, t)) {
        n = c_type_name(lx.cp, top == CLrNest.CAST || top == CLrNest.SIZE_TYPE)
        kind = int(CLrTok.TYPE_NAME)
        lx.operand = false
    } else {
        after_token(lx, t, tk.kind, prev)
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
    let casts = kind == int(CTok.LPAREN) && top_nest(lx) == CLrNest.CAST ? 1 : 0
    lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = n, casts = casts)
    return true
}

//! `n` returned, `levels` nesting levels left (`#c-lr-depth`)
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def c_lr_leave(var cp : CParser; n : int; levels : int = 1) : int {
    cp.depth -= levels
    return n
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
