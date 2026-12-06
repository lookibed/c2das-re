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
    TYPE_KW = 405
    QUALIFIER = 406
    STATIC_KW = 407
    TYPE_START = 408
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
    TYPE
    TYPE_PAREN
    ARRAY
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
    set : int
    at : int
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
    type_entry : bool
    in_parens : bool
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

def private is_type_keyword(k : int) : bool => k >= int(CTok.VOID) && k <= int(CTok.COMPLEX)

def private is_qualifier(k : int) : bool => k >= int(CTok.CONST) && k <= int(CTok.ATOMIC)

def private spec_set(kinds : CTok[]) : int {
    var set = 0
    for (k in kinds) {
        set |= 1 << (int(k) - int(CTok.VOID))
    }
    return set
}

let private SPEC_LONG = 1 << (int(CTok.LONG) - int(CTok.VOID))

let private SPEC_LONG_LONG = 1 << 12

let private SPEC_OTHER = 1 << 13

//! the sets of type specifiers that combine, as the RD parser's `SPEC_SETS` lists them
let private SPEC_SETS = fixed_array(
    spec_set(fixed_array(CTok.VOID)),
    spec_set(fixed_array(CTok.CHAR, CTok.SIGNED, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.CHAR, CTok.UNSIGNED, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.SHORT, CTok.INT, CTok.SIGNED, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.SHORT, CTok.INT, CTok.UNSIGNED, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.LONG, CTok.INT, CTok.SIGNED, CTok.COMPLEX)) | SPEC_LONG_LONG,
    spec_set(fixed_array(CTok.LONG, CTok.INT, CTok.UNSIGNED, CTok.COMPLEX)) | SPEC_LONG_LONG,
    spec_set(fixed_array(CTok.FLOAT, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.LONG, CTok.DOUBLE, CTok.COMPLEX)),
    spec_set(fixed_array(CTok.BOOL)),
    SPEC_OTHER)

//! the set `set` of type specifiers with the one of kind `k` added, or -1 when it combines with none
//! of `SPEC_SETS`, as the RD parser's `with_specifier` decides
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-types")]
def private with_specifier(set, k : int) : int {
    var bit = is_type_keyword(k) ? 1 << (k - int(CTok.VOID)) : SPEC_OTHER
    if (bit == SPEC_LONG && (set & SPEC_LONG) != 0) {
        bit = SPEC_LONG_LONG
    }
    return -1 if ((set & bit) != 0)
    let joined = set | bit
    for (valid in SPEC_SETS) {
        return joined if ((joined & ~valid) == 0)
    }
    return -1
}

//! the token after the bracket token `t` opens, `close` its closer, or -1 when another closer or
//! the end comes first
def private bracket_end(lx : CLrLexer; t : int) : int {
    var open = 0
    var at = t
    while (at < lx.cp.last) {
        let k = kind_at(lx, at)
        if (k == int(CTok.LPAREN) || k == int(CTok.LBRACKET) || k == int(CTok.LBRACE)) {
            open++
        } elif (k == int(CTok.RPAREN) || k == int(CTok.RBRACKET) || k == int(CTok.RBRACE)) {
            open--
            return -1 if (open < 0)
            return at + 1 if (open == 0 && k == int(CTok.RBRACKET) && kind_at(lx, t) == int(CTok.LBRACKET))
            return -1 if (open == 0)
        }
        at++
    }
    return -1
}

//! the type name at token `t` is one the grammar reads: specifier and qualifier keywords and a
//! typedef name, then an abstract declarator of pointers, their qualifiers, nested parentheses and
//! arrays, ended by `)` or `,`; any other is read whole by `c_type_name` (`#c-lr-types`)
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-types")]
def private grammar_type(lx : CLrLexer; t : int; any_end : bool = false) : bool {
    var at = t
    var typed = false
    while (at < lx.cp.last) {
        let tok = lx.cp.unit.toks[at]
        let k = tok.kind
        if (k == int(CTok.ATOMIC) && kind_at(lx, at + 1) == int(CTok.LPAREN)) {
            return false
        } elif (is_type_keyword(k)) {
            typed = true
        } elif (k == int(CTok.IDENTIFIER) && c_is_typedef(lx.cp, tok.sym)) {
            return false if (typed || tok.sym == lx.cp.int128_names.x || tok.sym == lx.cp.int128_names.y)
            typed = true
        } elif (!is_qualifier(k)) {
            break
        }
        at++
    }
    return false if (type_start(lx.cp, at))
    var open = 0
    var prev = int(CTok.EOF)
    while (at < lx.cp.last) {
        let k = kind_at(lx, at)
        let pointer_side = prev == int(CTok.EOF) || prev == int(CTok.STAR) || prev == int(CTok.LPAREN) || prev == int(CTok.CONST)
        if (k == int(CTok.STAR) && pointer_side) {
            prev = k
        } elif (is_qualifier(k) && (prev == int(CTok.STAR) || prev == int(CTok.CONST))) {
            prev = int(CTok.CONST)
        } elif (k == int(CTok.LPAREN) && pointer_side) {
            let next = kind_at(lx, at + 1)
            return false if (next != int(CTok.STAR) && next != int(CTok.LPAREN) && next != int(CTok.LBRACKET))
            open++
            prev = k
        } elif (k == int(CTok.LBRACKET)) {
            let after = bracket_end(lx, at)
            return false if (after < 0)
            at = after - 1
            prev = int(CTok.RBRACKET)
        } elif (k == int(CTok.RPAREN) && open > 0 && prev != int(CTok.LPAREN)) {
            open--
            prev = k
        } else {
            let ends = k == int(CTok.RPAREN) || k == int(CTok.COMMA) || (any_end && k != int(CTok.LPAREN) && k != int(CTok.STAR) && !is_qualifier(k))
            return open == 0 && ends
        }
        at++
    }
    return any_end && open == 0
}

//! the RD parser's first error `text` at token `t`; a refusal (`refused`) gives way to the one the
//! RD parser holds, as its `refuse` does
def private stop_at(var lx : CLrLexer; t : int; text : string; refused : bool) {
    lx.cp.failed = true
    lx.cp.err = refused && !empty(lx.cp.refusal) ? lx.cp.refusal : "{c_where(lx.cp.unit, t)}: {text}"
    lx.cp.pos = lx.cp.last
    lx.failed = true
    lx.err = lx.cp.err
}

//! one more level at token `t`, false past `C_MAX_DEPTH` with the RD parser's refusal there
def private enter_at(var lx : CLrLexer; t : int) : bool {
    lx.cp.depth++
    return true if (lx.cp.depth <= C_MAX_DEPTH)
    stop_at(lx, t, "nesting deeper than {C_MAX_DEPTH} levels is not parsed", true)
    return false
}

//! the terminal of token `t` of kind `k` inside a type name the grammar reads, with the RD parser's
//! levels and checks at it: -1 past an error, -2 for the `)` or `,` after the type name
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-types")]
def private type_token(var lx : CLrLexer; t, k : int) : int {
    let last = length(lx.nest) - 1
    let top = lx.nest[last]
    if (top.kind == CLrNest.TYPE && top.part == CLrItem.START) {
        let typedef_name = k == int(CTok.IDENTIFIER) && top.set == 0 && c_is_typedef(lx.cp, lx.cp.unit.toks[t].sym)
        if (is_type_keyword(k) || typedef_name) {
            lx.nest[last].set = with_specifier(top.set, k)
            if (lx.nest[last].set < 0) {
                stop_at(lx, t, "expected a type specifier that combines with those before it, got '{c_spelling(lx.cp.unit, t)}'", false)
                return -1
            }
            return int(typedef_name ? CLrTok.TYPEDEF_NAME : CLrTok.TYPE_KW)
        } elif (is_qualifier(k)) {
            return int(CLrTok.QUALIFIER)
        } elif (top.set == 0) {
            stop_at(lx, top.at, "a specifier list with no type specifier is not parsed", true)
            return -1
        }
        lx.nest[last].part = CLrItem.VALUE
    }
    if (k == int(CTok.STAR) || k == int(CTok.LPAREN)) {
        return -1 if (!enter_at(lx, t))
        if (k == int(CTok.LPAREN)) {
            lx.nest |> push(CLrBracket(kind = CLrNest.TYPE_PAREN))
        }
        return k
    } elif (is_qualifier(k)) {
        return int(CLrTok.QUALIFIER)
    } elif (k == int(CTok.LBRACKET)) {
        lx.nest |> push(CLrBracket(kind = CLrNest.ARRAY))
        lx.operand = true
        return k
    } elif (k == int(CTok.RPAREN) && top.kind == CLrNest.TYPE_PAREN) {
        lx.nest |> pop()
        return k
    }
    lx.nest |> pop()
    return -2
}

//! the terminal of token `t` of kind `k` in an array declarator's brackets before its size: a
//! qualifier, `static`, the `*` of `[*]`; -2 for a token the expression path reads, the size's
//! first counted as the RD parser's `c_assignment`
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-types")]
def private array_head_token(var lx : CLrLexer; t, k : int) : int {
    if (is_qualifier(k)) {
        return int(CLrTok.QUALIFIER)
    } elif (k == int(CTok.STATIC)) {
        return int(CLrTok.STATIC_KW)
    } elif (k == int(CTok.STAR) && kind_at(lx, t + 1) == int(CTok.RBRACKET)) {
        return k
    } elif (k != int(CTok.RBRACKET)) {
        lx.nest[length(lx.nest) - 1].part = CLrItem.VALUE
        lx.slot = CLrSlot.ASSIGN
    }
    return -2
}

//! the next token of a type name the grammar reads or of an array declarator's head, taken: true
//! when `t` was one, its terminal in `lx.tok`, or an error stopped the lexer
def private type_scan(var lx : CLrLexer; t : int; var stopped : bool&) : bool {
    let top = top_nest(lx)
    let in_array_head = !empty(lx.nest) && top == CLrNest.ARRAY && lx.nest[length(lx.nest) - 1].part == CLrItem.START
    return false if (empty(lx.nest) || (top != CLrNest.TYPE && top != CLrNest.TYPE_PAREN && !in_array_head))
    let tk = lx.cp.unit.toks[t]
    let kind = in_array_head ? array_head_token(lx, t, tk.kind) : type_token(lx, t, tk.kind)
    stopped = kind == -1
    return stopped if (kind < 0)
    lx.cp.pos++
    lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = -1)
    return true
}

//! the RD parser's refusal past `C_MAX_DEPTH` at token `t`, as its `enter` words it
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def private refuse_depth(var lx : CLrLexer; t : int) {
    stop_at(lx, t, "nesting deeper than {C_MAX_DEPTH} levels is not parsed", true)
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
    var stopped = false
    if (lx.type_entry) {
        lx.type_entry = false
        if (grammar_type(lx, t, true) && type_start(lx.cp, t)) {
            lx.nest |> push(CLrBracket(kind = CLrNest.TYPE, at = t))
            return enter_at(lx, t) && type_scan(lx, t, stopped) && !stopped
        }
        let n = c_type_name(lx.cp, lx.in_parens)
        lx.failed = lx.cp.failed
        lx.err = lx.cp.err
        lx.tok = CLrToken(kind = int(CLrTok.TYPE_NAME), line = tk.line, col = tk.col, index = t, node = n)
        return !lx.failed
    }
    if (type_scan(lx, t, stopped)) {
        return !stopped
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
        if (grammar_type(lx, t)) {
            lx.nest |> push(CLrBracket(kind = CLrNest.TYPE, at = t))
            return enter_at(lx, t) && type_scan(lx, t, stopped) && !stopped
        }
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

//! false with the RD parser's `array_context` error set for the declarator `d` of a type name: a
//! qualifier or `static` in an array declarator, or a `[*]`, outside a parameter's
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-types")]
def c_lr_array_context(var cp : CParser; d : int) : bool {
    var at = d
    while (at >= 0) {
        let n = cp.ast.nodes[at]
        if (n.kind == CNode.D_ARRAY && ((n.op & 1) != 0 || n.c >= 0)) {
            cp.failed = true
            cp.err = !empty(cp.refusal) ? cp.refusal : "{c_where(cp.unit, n.d)}: a qualifier or 'static' in an array declarator outside a parameter's outermost array is not parsed"
            return false
        } elif (n.kind == CNode.D_ARRAY && (n.op & 2) != 0) {
            cp.failed = true
            cp.err = "{c_where(cp.unit, n.d)}: star modifier used outside of function prototype"
            return false
        }
        at = n.kind == CNode.D_NAME ? -1 : n.a
    }
    return true
}

//! the RD parser's error `text` at token `t`, the parse's own error then set by the action
def c_lr_fail(var cp : CParser; t : int; text : string) {
    cp.failed = true
    cp.err = "{c_where(cp.unit, t)}: {text}"
}

//! the array declarator `a` (`[` token, flags, qualifiers, size) over `inner`, at token `at`
def c_lr_array(var cp : CParser; at, inner : int; a : int4) : int {
    let n = c_lr_node(cp, CNode.D_ARRAY, at, a.y & 3, inner, a.w, a.z)
    cp.ast.nodes[n].d = a.x
    return n
}
