options gen2
options indenting = 4
options solid_context = true

module c_lr public

require math
require strings
require bison/bison_macro public
require c_parser public

//! The terminals of the LR grammar: each C token kind it reads, by its `CTok` value, and those the
//! lexer adapter makes; which constructs the adapter reads whole is `ARCHITECTURE_GRAMMAR.md#c-lr-lexer`.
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
    CONST_START = 403
    ASSIGN_START = 404
    VOID = 300
    CHAR = 301
    SHORT = 302
    INT = 303
    LONG = 304
    FLOAT = 305
    DOUBLE = 306
    SIGNED = 307
    UNSIGNED = 308
    BOOL = 309
    COMPLEX = 310
    CONST = 320
    VOLATILE = 321
    RESTRICT = 322
    ATOMIC = 323
    TYPEDEF = 330
    EXTERN = 331
    STATIC = 332
    AUTO = 333
    REGISTER = 334
    THREAD_LOCAL = 335
    INLINE = 336
    NORETURN = 337
    TYPE_START = 408
    SEMI = 59
    STATIC_ASSERT = 374
    DECL_START = 411
    ASM = 376
    ATTRIBUTE = 375
    PTR_ATTRIBUTE = 413
    ALIGNAS = 373
    TYPEOF = 378
    EMBED = 414
    TAG_ATTRIBUTE = 416
    END_RPAREN = 417
    END_OPERAND = 418
    END_CUT = 419
    STMT_START = 420
    LABEL_NAME = 421
    ITEM_END = 422
    ASM_QUAL = 423
    LABEL_ATTRIBUTE = 424
    LABELS_COLON = 425
    BAD_BODY = 426  //!< a bad byte right after an external declaration's first declarator, where a function body may be due
    END_GROUP = 427 //!< a prefix's end right after a type name's or a parameter's either `(` and its attributes: the group the RD parser reads there, empty
    FOR = 356
    CASE = 351
    DEFAULT = 353
    SWITCH = 360
    GOTO = 357
    CONTINUE = 352
    BREAK = 350
    RETURN = 359
    IF = 358
    ELSE = 355
    WHILE = 361
    DO = 354
    STRUCT = 340
    UNION = 341
    ENUM = 342
}

//! A token the driver reads: its kind (a `CLrTok` value, or a kind the grammar does not know), its
//! place, its index in the unit's tokens, for an attribute the node read whole, and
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
    ARRAY
    DECL
    DECL_PAREN
    PARAMS
    PAREN_DUE
    IDLIST
    ASSERT
    ASM
    ENUM_BODY
    MEMBERS
    BLOCK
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
    DECLARATOR
}

//! An open bracket and, for an initializer list, the part of its item at the scanned token.
struct CLrBracket {
    kind : CLrNest
    part : CLrItem
    typed : bool    //!< among specifiers, a tag read (`c_lr_typed_spec`), whose specifier reduce waits for the token after its name or body
    at : int
    count : int
    specs : bool
    attrs : bool
    ext : bool      //!< a block bracket that is a statement expression's body: its `}` restores the declaration state outside it
    scoped : bool   //!< a parameter list whose prototype scope the grammar's `popen` opened
    leveled : bool  //!< a parameter's `(` whose level the adapter enters, at the attribute right after it
    assert : bool   //!< a declaration bracket reading a `_Static_assert`
    tag : int       //!< among specifiers, the tag specifier being read: 1 after its keyword, 2 after its tag, 3 after its body; 0 none
    tag_kw : int    //!< that specifier's keyword token
    member : bool   //!< a declaration bracket reading a record's member declaration
    outer_index : int   //!< in a record body, the declaration's `decl_index` and `idlist_at` outside it, restored at its `}`
    outer_idlist : int
    passed : bool   //!< among a declaration's or parameter's specifiers, a pragma annotation passed by
    // TEMPORARY - removed in stage 5 (the nest: semantic error state - the pending name moves out of the nest first)
    name : int = -1 //!< in a parameter list or a declaration, the name token the grammar read for the parameter or declarator being read, until its action binds it
    name_typed : bool   //!< in a parameter list, the parameter's specifiers held a type specifier when the grammar read `name`
    // TEMPORARY - removed in stage 5 (the nest: semantic error state - the refused word moves out of the nest first)
    word : int = -1 //!< in a parameter list, the parameter's refused specifier word clang names first (`c_parameter_word_with`), -1 for none
    for_init : bool //!< a declaration bracket reading a `for` statement's first clause
    fp : CFpOptions //!< a block bracket's floating-point options outside it, `fp_state` and `fp_eval` with them, restored at its `}`
    fp_state : int
    fp_eval : bool
    unnamed : bool //!< a type name's bracket, or a nested declarator in one: its declarator is abstract
    parens : bool   //!< a type name a `)` closes - a cast's, `sizeof`'s, `typeof`'s
    fn : bool       //!< a block bracket that is a function definition's body: its `}` closes the parameter scope too
    file : bool     //!< a declaration bracket reading an external declaration (`c_lr_unit`)
    old_style : bool    //!< a declaration bracket reading an old-style definition's declaration list
}

//! A selection or iteration statement open at the scanned token, as the RD parser's scopes read it
//! (`#c-lr-statement-scopes`): its keyword, its state, the bracket count it stands at, and whether
//! its substatement opened a scope of its own.
struct CLrFrame {
    kind : int
    state : CLrFrameState
    level : int
    secondary : bool
}

//! Where a `CLrFrame` stands: before its substatement, in it, after `else`, in the `else` branch, or
//! a `do`'s `while (...);` after its body.
enum CLrFrameState {
    HEAD
    BODY
    ELSE_HEAD
    ELSE_BODY
    TAIL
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
    file_seen : int     //!< one past the id of the file `file` names, 0 before the first scan
    lead : int
    nest : array<CLrBracket>
    slot : CLrSlot
    operand : bool
    after_type : bool
    top_comma : bool
    type_entry : bool
    file_entry : bool   //!< the entry reads an external declaration (`c_lr_unit`), not one of a declaration entry or a block
    in_parens : bool
    // kept by design - semantic state (typedef flag), maintained by grammar actions
    decl_specs : array<int>    //!< per open declaration, innermost last: `DECL_TYPEDEF` when its specifiers hold `typedef`, `DECL_UNTYPED` when no type specifier, from bit `DECL_STORAGE` its storage classes (the grammar's `dspecs`, `untyped_head`)
    decl_index : int
    untyped_name : int  //!< the name node of the innermost untyped declaration's first declarator (`c_lr_untyped_name`)
    idlist_at : int
    ptr_attr : bool
    ptr_qual : int  //!< the last qualifier token the declarator path read in a pointer's qualifier run
    at_end : bool   //!< the scan met the end of input: the driver's lookahead is the EOF token, not `tok`
    unary_end : bool    //!< the scanned token is a unary operator or a cast's `)`: an operand is due, which a prefix's end does not cut (`#c-lr-prefix`)
    entry_at : int      //!< the RD parser's cursor at the entry
    statement : bool    //!< the entry reads a statement (`c_lr_statement`)
    frames : array<CLrFrame>    //!< the selection and iteration statements open (`#c-lr-statement-scopes`)
    label_end : int    //!< the `:` that ends the label read last
    case_level : int   //!< a `case` label's bracket count until its `:`, -1 outside one
    chain_item : bool   //!< the statement starting, past its labels, is an item of a block
    item_end : int //!< the `}` an `ITEM_END` was handed before
    label_attr_at : int //!< the token after a named label's `:` and the attributes read after it
    stmt_attr_at : int  //!< the token after a statement's attributes read so far
    asm_qual_at : int   //!< the token after an asm statement's `asm` and the qualifiers read after it
    asm_level : int     //!< the bracket count inside an asm statement's `(`, -1 outside one
    asm_colons : int    //!< the asm statement's `:`s read so far
    asm_goto : bool     //!< the asm statement carries `goto`
    block_at : int      //!< the last block brace, `{` or `}`, read
    item_due : bool     //!< a function body's block closed at its `}`, its item start still in `items` until the next scan
    body_at : int       //!< the first token of the substatement begun last
    decl_floor : int    //!< the first token of the declaration being read
    // TEMPORARY - removed in stage 5 (the nest: the specifier list bridge, deleted with the spec_token / specs_end fold)
    list_first : int    //!< 1 + the first token of the specifier list the grammar's list actions built last, 0 for none - reset per entry
    // TEMPORARY - removed in stage 5 (the nest: the specifier list bridge, deleted with the spec_token / specs_end fold)
    list_sets : int     //!< that list's sets (`c_lr_spec_word`)
    pass_end : int      //!< the token after the pragma annotations passed at a statement's place last
    pass_prev : int     //!< the token before those annotations
    pass_label : bool   //!< those annotations followed a label
    fp_due : int        //!< a block's `{` whose first item is not scanned yet, -1 otherwise
    kr_f : int          //!< the function declarator of the old-style definition whose declaration list is being read, -1 otherwise
    // TEMPORARY - removed in stage 5 (the nest: an old-style bracket's place before its declarator reduces)
    kr_at : int         //!< the first token of an old-style definition's declaration list, scanned before its declarator's reduction; -1 otherwise
    kr_word : int       //!< the refused specifier word of the old-style declaration being read that clang names first (`c_parameter_word_with`), -1 for none
    kr_name : int       //!< the name token of the old-style declaration list's declarator being read (`c_lr_untyped_name`), -1 before it and once its `decl_head` reduced
}

//! The LR parser: the driver's status over the adapter.
struct CLrParser : ParserStatus {
    lexer : CLrLexer
    counted : bool                  //!< each construct is read by `c_lr_parse_counted`, which counts the driver's operations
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

//! token `t`, right after a `(`, starts a parenthesised type name, as the RD parser decides it: `_Alignas` starts none
def private paren_type_start(cp : CParser; t : int) : bool => cp.unit.toks[min(t, cp.last)].kind != int(CTok.ALIGNAS) && type_start(cp, t)

//! The class bits of a token kind the adapter reads in `SCAN_CLASS` (`#c-lr-lexer`): it starts a
//! unary expression by a prefix operator or keyword, as the RD parser's `is_prefix` decides.
let SCAN_PREFIX = 1
//! An assignment operator.
let SCAN_ASSIGN_OP = 2
//! `sizeof`, `_Alignof` or `__alignof__`, which read their type name in no level of their own.
let SCAN_SIZE_WORD = 4
//! A word or punctuator that starts no expression where a statement starts (`#c-lr-depth`).
let SCAN_STATEMENT_WORD = 8
//! An operand starts after it: a prefix, a binary operator but `,`, `?`, `:` and the assignments,
//! `case`, `return` or `;` (a `for` header's condition and step).
let SCAN_OPERAND_AFTER = 16
//! A type specifier keyword, `void` to `_Complex`.
let SCAN_TYPE_KEYWORD = 32
//! A type qualifier, `const` to `_Atomic`.
let SCAN_QUALIFIER = 64

def private scan_classes() : array<int> {
    var c : array<int>
    c |> resize(int(CTok.IMAG_PART) + 1)
    for (k in [CTok.INC, CTok.DEC, CTok.AMP, CTok.STAR, CTok.PLUS, CTok.MINUS, CTok.TILDE, CTok.EXCLAIM, CTok.SIZEOF, CTok.ALIGNOF, CTok.GNU_ALIGNOF, CTok.EXTENSION]) {
        c[int(k)] |= SCAN_PREFIX | SCAN_OPERAND_AFTER
    }
    for (k in [CTok.SLASH, CTok.PERCENT, CTok.LESS, CTok.GREATER, CTok.CARET, CTok.PIPE, CTok.CASE, CTok.RETURN, CTok.SEMI]) {
        c[int(k)] |= SCAN_OPERAND_AFTER
    }
    for (k in range(int(CTok.SHL), int(CTok.OR_OR) + 1)) {
        c[k] |= SCAN_OPERAND_AFTER
    }
    for (k in range(int(CTok.VOID), int(CTok.COMPLEX) + 1)) {
        c[k] |= SCAN_TYPE_KEYWORD
    }
    for (k in range(int(CTok.CONST), int(CTok.ATOMIC) + 1)) {
        c[k] |= SCAN_QUALIFIER
    }
    c[int(CTok.ASSIGN)] |= SCAN_ASSIGN_OP
    for (k in range(int(CTok.MUL_ASSIGN), int(CTok.OR_ASSIGN) + 1)) {
        c[k] |= SCAN_ASSIGN_OP
    }
    for (k in [CTok.SIZEOF, CTok.ALIGNOF, CTok.GNU_ALIGNOF]) {
        c[int(k)] |= SCAN_SIZE_WORD
    }
    for (k in [CTok.LBRACE, CTok.RBRACE, CTok.IF, CTok.SWITCH, CTok.WHILE, CTok.FOR, CTok.DO, CTok.ASM, CTok.GOTO, CTok.CONTINUE,
            CTok.BREAK, CTok.RETURN, CTok.CASE, CTok.DEFAULT, CTok.SEMI, CTok.ATTRIBUTE, CTok.ELSE, CTok.EOF]) {
        c[int(k)] |= SCAN_STATEMENT_WORD
    }
    return <- c
}

//! The class bits by token kind (`CTok`), `SCAN_PREFIX` to `SCAN_QUALIFIER`.
let SCAN_CLASS <- scan_classes()

//! The group of a bracket kind in `NEST_GROUP` (`#c-lr-lexer`): an expression's or a statement's
//! bracket, which the declaration scan reads nothing in.
let NEST_EXPRESSION = 0
//! A declaration's, a type name's or a tag body's bracket, read by the declaration scan.
let NEST_DECLARATION = 1
//! An array declarator's bracket, whose head the type scan reads.
let NEST_ARRAY = 2

def private nest_groups() : array<int> {
    var g : array<int>
    g |> resize(int(CLrNest.BLOCK) + 1)
    for (n in [CLrNest.DECL, CLrNest.PARAMS, CLrNest.PAREN_DUE, CLrNest.TYPE, CLrNest.DECL_PAREN, CLrNest.MEMBERS]) {
        g[int(n)] = NEST_DECLARATION
    }
    g[int(CLrNest.ARRAY)] = NEST_ARRAY
    return <- g
}

//! The group by bracket kind (`CLrNest`), `NEST_EXPRESSION` to `NEST_ARRAY`.
let NEST_GROUP <- nest_groups()

def private top_nest(lx : CLrLexer) : CLrNest => empty(lx.nest) ? CLrNest.PAREN : lx.nest[length(lx.nest) - 1].kind

def private kind_at(lx : CLrLexer; t : int) : int => lx.cp.unit.toks[min(t, lx.cp.last)].kind

//! the levels the RD parser enters at token `t` of kind `k`, `prev` the kind before it
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
// token `t` is an asm statement's template, the first token after its `(`: a string the RD parser
// reads as no expression, so it opens no level
def private asm_template_at(lx : CLrLexer; t : int) : bool {
    return false if (t < 2 || lx.cp.unit.toks[t - 1].kind != int(CTok.LPAREN))
    var at = t - 2
    while (at > 0 && (lx.cp.unit.toks[at].kind == int(CTok.VOLATILE) || lx.cp.unit.toks[at].kind == int(CTok.INLINE) || lx.cp.unit.toks[at].kind == int(CTok.GOTO))) {
        at--
    }
    return lx.cp.unit.toks[at].kind == int(CTok.ASM)
}

def private levels_at(var lx : CLrLexer; t, k, prev : int) : int {
    var n = 0
    let slot = lx.slot
    lx.slot = CLrSlot.NONE
    if (slot == CLrSlot.ITEM && !empty(lx.nest)) {
        var part = CLrItem.VALUE
        if (k == int(CTok.PERIOD) || k == int(CTok.LBRACKET)) {
            part = CLrItem.DESIGNATORS
        } elif (k == int(CTok.IDENTIFIER) && lx.cp.unit.toks[t + 1].kind == int(CTok.COLON)) {
            part = CLrItem.GNU_NAME
        } elif (k != int(CTok.LBRACE) && k != int(CTok.RBRACE)) {
            n++
        }
        lx.nest[length(lx.nest) - 1].part = part
    } elif ((slot == CLrSlot.ASSIGN && !(k == int(CTok.RPAREN) && prev == int(CTok.LPAREN)) && !asm_template_at(lx, t)) || slot == CLrSlot.ELSE || slot == CLrSlot.CONSTANT) {
        n++
    } elif (slot == CLrSlot.VALUE && k != int(CTok.LBRACE)) {
        n++
    }
    if (lx.operand && (SCAN_CLASS[k] & SCAN_PREFIX) != 0) {
        n++
    } elif (lx.operand && k == int(CTok.LPAREN) && (SCAN_CLASS[prev] & SCAN_SIZE_WORD) == 0 && paren_type_start(lx.cp, t + 1)) {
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
    } elif (paren_type_start(lx.cp, t + 1)) {
        return (SCAN_CLASS[prev] & SCAN_SIZE_WORD) != 0 ? CLrNest.SIZE_TYPE : CLrNest.CAST
    }
    return lx.cp.unit.toks[t + 1].kind == int(CTok.LBRACE) ? CLrNest.STMT : CLrNest.PAREN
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
    } elif ((SCAN_CLASS[k] & SCAN_ASSIGN_OP) != 0) {
        lx.slot = CLrSlot.ASSIGN
    } elif (k == int(CTok.ELLIPSIS) && top == CLrNest.DESIGNATOR) {
        lx.slot = CLrSlot.CONSTANT
    }
}

//! the brackets, the slot and the operand position after token `t` of kind `k`
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def private after_token(var lx : CLrLexer; t, k, prev : int; top : CLrNest) {
    let was_operand = lx.operand
    let cls = SCAN_CLASS[k]
    lx.unary_end = (was_operand && (cls & SCAN_PREFIX) != 0) || (k == int(CTok.RPAREN) && top == CLrNest.CAST)
    let part = empty(lx.nest) ? CLrItem.VALUE : lx.nest[length(lx.nest) - 1].part
    lx.operand = true
    lx.after_type = false
    if (k == int(CTok.LPAREN)) {
        let nest = paren_kind(lx, t, prev)
        lx.nest |> push(CLrBracket(kind = nest, at = t))
        if (nest == CLrNest.PAREN || nest == CLrNest.VA_ARG || (nest == CLrNest.CALL && lx.cp.unit.toks[t + 1].kind != int(CTok.RPAREN))) {
            lx.slot = CLrSlot.ASSIGN
        }
    } elif (k == int(CTok.RPAREN) || k == int(CTok.RBRACKET) || k == int(CTok.RBRACE)) {
        if (!empty(lx.nest) && (top != CLrNest.BLOCK || k == int(CTok.RBRACE)) && top != CLrNest.ENUM_BODY && top != CLrNest.ASM && top != CLrNest.IDLIST) {
            lx.nest |> pop()
        }
        let outer = top_nest(lx)
        let in_specs = !empty(lx.nest) && (outer == CLrNest.DECL || outer == CLrNest.PARAMS || outer == CLrNest.TYPE) && lx.nest[length(lx.nest) - 1].part != CLrItem.VALUE
        lx.after_type = (top == CLrNest.CAST || top == CLrNest.SIZE_TYPE) && !in_specs
        lx.operand = k == int(CTok.RPAREN) && top == CLrNest.CAST
    } elif (k == int(CTok.LBRACKET)) {
        let desig = top == CLrNest.OFFSETOF || (top == CLrNest.INIT && part == CLrItem.DESIGNATORS)
        lx.nest |> push(CLrBracket(kind = desig ? CLrNest.DESIGNATOR : CLrNest.INDEX, at = t))
        lx.slot = desig ? CLrSlot.CONSTANT : CLrSlot.ASSIGN
    } elif (k == int(CTok.LBRACE)) {
        lx.nest |> push(CLrBracket(kind = CLrNest.INIT, at = t))
        lx.slot = CLrSlot.ITEM
    } elif (k == int(CTok.QUESTION)) {
        lx.nest |> push(CLrBracket(kind = CLrNest.COND))
        lx.slot = lx.cp.unit.toks[t + 1].kind == int(CTok.COLON) ? CLrSlot.NONE : CLrSlot.ASSIGN
    } elif (k == int(CTok.COMMA) || k == int(CTok.COLON) || k == int(CTok.ELLIPSIS) || (cls & SCAN_ASSIGN_OP) != 0) {
        after_separator(lx, k, top, part)
    } elif (k == int(CTok.INC) || k == int(CTok.DEC)) {
        lx.operand = was_operand
    } else {
        lx.operand = (cls & SCAN_OPERAND_AFTER) != 0
    }
}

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
    var bit = (SCAN_CLASS[k] & SCAN_TYPE_KEYWORD) != 0 ? 1 << (k - int(CTok.VOID)) : SPEC_OTHER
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

//! the RD parser's first error `text` at token `t`; a refusal (`refused`) gives way to the one the
//! RD parser holds, as its `refuse` does
def private stop_at(var lx : CLrLexer; t : int; text : string; refused : bool) {
    c_lr_failure(lx.cp, t, refused && !empty(lx.cp.refusal) ? lx.cp.refusal : "{c_error_where(lx.cp.unit, t)}: {text}")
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

//! the terminal of token `t` of kind `k` in an array declarator's brackets before its size: a
//! qualifier, `static`, the `*` of `[*]`; -2 for a token the expression path reads, the size's
//! first counted as the RD parser's `c_assignment`
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-types")]
def private array_head_token(var lx : CLrLexer; t, k : int) : int {
    if ((SCAN_CLASS[k] & SCAN_QUALIFIER) != 0 || k == int(CTok.STATIC)) {
        return k
    } elif (k == int(CTok.STAR) && lx.cp.unit.toks[t + 1].kind == int(CTok.RBRACKET)) {
        return k
    } elif (k != int(CTok.RBRACKET)) {
        lx.nest[length(lx.nest) - 1].part = CLrItem.VALUE
        lx.slot = CLrSlot.ASSIGN
    }
    return -2
}

//! the next token of an array declarator's head, the top bracket's, taken: true when `t` was one,
//! its terminal in `lx.tok`, or an error stopped the lexer
def private type_scan(var lx : CLrLexer; t : int; var stopped : bool&) : bool {
    let tk & = unsafe(lx.cp.unit.toks[t])
    let kind = array_head_token(lx, t, tk.kind)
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

//! the RD parser's `fail` at token `t`: `expected <what>, got <token>`, clang's text `clang` at a bad byte
def private fail_at(var lx : CLrLexer; t : int; what, clang : string) {
    let k = kind_at(lx, t)
    if (k == int(CTok.UNKNOWN)) {
        stop_at(lx, t, empty(clang) ? "expected {what}" : clang, false)
        return
    }
    let got = k == int(CTok.EOF) ? "end of input" : "'{c_spelling(lx.cp.unit, t)}'"
    stop_at(lx, t, "expected {what}, got {got}", false)
}

//! the RD parser's first error `text` raised at the cursor's token, its `failure`: the read's held
//! error instead once the cursor reached the token it belongs to; the cursor moves to the end
def private cp_failure(var cp : CParser; at : string; text : string) {
    if (!cp.failed) {
        c_lr_failure(cp, cp.pos, "{at}: {text}")
    }
    cp.pos = cp.last
}

//! the RD parser's `stop`: `text` at the cursor's token
def private cp_stop(var cp : CParser; text : string) {
    cp_failure(cp, c_error_where(cp.unit, cp.pos), text)
}

//! the RD parser's `missing`: `text` where clang places a token missing before the cursor
[cold_path]
def private cp_missing(var cp : CParser; text : string) {
    cp_failure(cp, c_missing_place(cp.unit, cp.pos), text)
}

//! The error `err` the driver words at token `t` with a `;` expected: `expected ';' <words>` from the
//! hook (`semi_words`) is the RD parser's `take_semi` error for those words (`c_semi_missed`), a `for`
//! header's text at the token stands; a declaration's `expected ';'` raised by an action is worded by
//! the declaration's bracket (`decl_semi_words`); a redefinition at a name right after a tag's definition that a
//! word follows is the definition's missing `;` (`c_tag_definition_unended`); `expected ':' <words>` of a label (`label_words`) is the
//! RD parser's `take_ending` error for it (`c_missing_label_colon`); `expected expression` the RD parser's
//! (`c_missing_expression`); `expected ','` in a `_Static_assert`,
//! `__builtin_offsetof` or `__builtin_va_arg` stands where clang places a missing token; else `err` itself.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-missing-semi")]
def c_lr_semi_error(lx : CLrLexer; t : int; err : string) : string {
    return c_missing_expression(lx.cp, t) if (t >= 0 && ends_with(err, ": expected expression"))
    return c_missing_lparen(lx.cp, t, "") if (t >= 0 && ends_with(err, ": expected '('"))
    return c_missing_rbrace(lx.cp, t) if (t >= 0 && ends_with(err, ": expected '\}'"))
    return c_missing_lparen(lx.cp, t, "do/while") if (t >= 0 && ends_with(err, ": expected '(' do/while"))
    return err if (t <= 0)
    let unended = ends_with(err, c_kind_redefinition(c_spelling(lx.cp.unit, t))) ? c_tag_definition_unended(lx.cp, t) : ""
    return unended if (!empty(unended))
    let colon = find(err, "{LABEL_WORDS_LEAD}after '")
    return c_missing_label_colon(lx.cp.unit, t, slice(err, colon + length(LABEL_WORDS_LEAD))) if (colon >= 0)
    let bad = lx.cp.unit.toks[t].kind == int(CTok.UNKNOWN)
    let asserting = bad && !empty(lx.nest) && top_nest(lx) == CLrNest.ASSERT && kind_at(lx, t + 1) != int(CTok.RPAREN)
    let listed = !bad || (!empty(lx.nest) && (top_nest(lx) == CLrNest.OFFSETOF || top_nest(lx) == CLrNest.ASSERT))
    if ((asserting && ends_with(err, ": expected ')'")) || (listed && ends_with(err, ": expected ','"))) {
        return "{c_missing_place(lx.cp.unit, t)}: expected ','"
    }
    return err if (ends_with(err, FOR_SEMI_TEXT))
    let words = find(err, SEMI_WORDS_LEAD)
    return c_semi_missed(lx.cp, t, slice(err, words + length(SEMI_WORDS_LEAD))) if (words >= 0)
    return err if (!ends_with(err, ": expected ';'"))
    let after = decl_semi_words(lx)
    return after == FOR_SEMI_TEXT ? "{c_where(lx.cp.unit, t)}: {after}" : c_semi_missed(lx.cp, t, after)
}

let private FOR_SEMI_TEXT = "expected ';' in 'for' statement specifier"

// what the hook's text for a missing `;` holds before the words it read off the parse stack
let private SEMI_WORDS_LEAD = ": expected ';' "

// what the hook's text for a label's missing `:` holds before the words it read off the parse stack
let private LABEL_WORDS_LEAD = ": expected ':' "

// what a builtin's or `_Static_assert`'s list wants where the refused token stands for its `,`: the innermost
// kernel item on the parse stack `states` with `COMMA` still to read - at the top any, below it one whose next
// symbol, a nonterminal, is being read above it - names its rule: `','` for `_Static_assert`, `__builtin_offsetof`
// and `__builtin_va_arg`, `')'` for `__builtin_types_compatible_p`, as clang words them; empty for any other's
def private builtin_comma(states : array<int>) : string {
    for (d in range(length(states))) {
        for (item in kernel_at(states, d)) {
            let dot = find(item, " . ")
            continue if (dot < 0)
            let rest = "{slice(item, dot + 2)} "
            let next = slice(rest, 1, find(rest, " ", 1))
            continue if (find(rest, " COMMA ") < 0 || (d > 0 && next == to_upper(next)))
            return "')'" if (starts_with(item, "primary ::= TYPES_COMPATIBLE "))
            let listed = starts_with(item, "primary ::= OFFSETOF ") || starts_with(item, "primary ::= VA_ARG ") || starts_with(item, "static_assert ::= ")
            return listed ? "','" : ""
        }
    }
    return ""
}

// the words after `expected ':'` of the `case` or `default` label whose `:` the refused token `t` stands at: right
// after `default`, or at a `case` label's bracket count with no conditional's bracket opened since (`case_level`;
// a `}` the scan took may have closed the block the label stands in); empty where a conditional wants its `:`
def private label_words(lx : CLrLexer; t : int) : string {
    return "after 'default'" if (kind_at(lx, t - 1) == int(CTok.DEFAULT))
    return "" if (lx.case_level < 0)
    for (b in range(lx.case_level, length(lx.nest))) {
        return "" if (lx.nest[b].kind == CLrNest.COND)
    }
    return "after 'case'"
}

// the words after `expected ';'` of the declaration whose `;` is missing, by its bracket - `FOR_SEMI_TEXT` whole in a
// `for` header; a `}` the scan took before the refusal popped that bracket, which stood in a block or the entry's
// statement, else at file scope when the entry reads an external declaration; a `(` or `[` refused there pushed its
// bracket on it, which is passed by
def private decl_semi_words(lx : CLrLexer) : string {
    var last = length(lx.nest) - 1
    if (last > 0 && lx.nest[last].at == lx.tok.index && lx.nest[last - 1].kind == CLrNest.DECL) {
        let k = kind_at(lx, lx.tok.index)
        last -= k == int(CTok.LPAREN) || k == int(CTok.LBRACKET) ? 1 : 0
    }
    if (last < 0 || lx.nest[last].kind != CLrNest.DECL) {
        return last >= 0 || lx.statement || lx.cp.body_at >= 0 || !lx.file_entry ? "at end of declaration" : "after top level declarator"
    }
    let top = lx.nest[last]
    return FOR_SEMI_TEXT if (top.for_init)
    return top.assert ? "after '_Static_assert'" : top.member ? "at end of declaration list" : top.file ? "after top level declarator" : "at end of declaration"
}

// the words after `expected ';'` of the construct whose `;` the refused token stands at, read off the parse stack
// `states` from the top: the innermost kernel item that waits for a statement or a block item ends an expression
// statement; one with `SEMI` after its dot names its rule - a jump, `do` or asm statement, a member declaration, a
// `_Static_assert`, a declaration (`decl_semi_words`); a `for` header's part is `FOR_SEMI_TEXT` whole
def private semi_words(lx : CLrLexer; states : array<int>) : string {
    for (d in range(length(states))) {
        for (item in kernel_at(states, d)) {
            let dot = find(item, " . ")
            continue if (dot < 0)
            let rest = "{slice(item, dot + 2)} "
            if (starts_with(rest, " statement ") || starts_with(rest, " block_items ") || starts_with(rest, " RBRACE ")) {
                return "after expression"
            } elif (starts_with(rest, " for_part ")) {
                return FOR_SEMI_TEXT
            } elif (find(rest, " SEMI ") >= 0) {
                return rule_semi_words(lx, slice(item, 0, dot))
            }
        }
    }
    return "after expression"
}

// the words of the rule `lhs ::= symbols` read up to the dot whose `;` is missing, as the RD parser's `take_semi` gets them
def private rule_semi_words(lx : CLrLexer; rule : string) : string {
    return decl_semi_words(lx) if (starts_with(rule, "decl_body "))
    return FOR_SEMI_TEXT if (starts_with(rule, "for_part "))
    return "at end of declaration list" if (starts_with(rule, "member_item "))
    return "after '_Static_assert'" if (starts_with(rule, "static_assert "))
    return "after expression" if (!starts_with(rule, "statement "))
    for (named in STATEMENT_SEMIS) {
        return named._1 if (starts_with("{rule} ", named._0))
    }
    return "after expression"
}

// the first symbols of a statement rule whose `;` clang names, and its words
let private STATEMENT_SEMIS = fixed_array(("statement ::= GOTO ", "after goto statement"), ("statement ::= CONTINUE ", "after continue statement"),
                                          ("statement ::= BREAK ", "after break statement"), ("statement ::= RETURN ", "after return statement"),
                                          ("statement ::= DO ", "after do/while statement"), ("statement ::= asm_body ", "after asm statement"))

//! the first token from `t` past the `#pragma pack` annotations there
def c_lr_pack_end(cp : CParser; t : int) : int {
    var at = t
    while (at < cp.last && cp.unit.toks[at].kind == int(CTok.UNKNOWN) && cp.unit.toks[at].annot == CAnnot.pack) {
        at++
    }
    return at
}

//! The first token of a declaration or parameter whose first specifier is token `t`: the `pack`
//! pragma annotations right before it, which the RD parser's `specifiers` passed by, are its own -
//! none before `floor`.
def c_lr_pack_start(cp : CParser; t, floor : int) : int {
    var at = t
    while (at > floor && cp.unit.toks[at - 1].kind == int(CTok.UNKNOWN) && cp.unit.toks[at - 1].annot == CAnnot.pack) {
        at--
    }
    return at
}

//! the RD parser's `fail`: `expected <what>, got <token>`, `expected <what>` at a bad byte
def private cp_fail(var cp : CParser; what : string) {
    let k = cp.unit.toks[cp.pos].kind
    if (k == int(CTok.UNKNOWN)) {
        cp_stop(cp, "expected {what}")
        return
    }
    let got = k == int(CTok.EOF) ? "end of input" : "'{c_spelling(cp.unit, cp.pos)}'"
    cp_stop(cp, "expected {what}, got {got}")
}

def private cp_accept(var cp : CParser; k : CTok) : bool {
    return false if (cp.unit.toks[cp.pos].kind != int(k))
    cp.pos++
    return true
}

def private cp_kind(cp : CParser; ahead : int = 0) : int => cp.unit.toks[min(cp.pos + ahead, cp.last)].kind

//! The LR grammar's assignment-expression entry at the RD parser's cursor, set by `c_grammar.das`:
//! an attribute's arguments are read through it (`ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-attributes`).
var c_lr_assignment_at : function<(var cp : CParser) : int>

//! The LR grammar's constant-expression entry at the RD parser's cursor, set by `c_grammar.das`: a
//! loop hint's count is read through it (`ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-pragmas`).
var c_lr_constant_at : function<(var cp : CParser) : int>

//! The LR grammar's type-name entry at the RD parser's cursor, set by `c_grammar.das`: a
//! type-argument attribute's argument is read through it (`ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-attributes`).
var c_lr_type_name_at : function<(var cp : CParser) : int>

//! the kernel items of an LR state in words (`lhs ::= a . b`), from the grammar's `state_items`
//! table; set by c_grammar.das, read on the error path only
var c_lr_state_kernel : function<(state : int) : array<string>>

//! clang 22's generated `CLANG_ATTR_TYPE_ARG_LIST`, as the RD parser holds it
let private ATTR_TYPE_ARGS <- {
    "Owner", "Pointer", "contained_type", "iboutletcollection", "preferred_name", "preferred_type",
    "sycl_kernel_entry_point", "vec_type_hint"
}

//! the `(` at token `first` is balanced before the end of input
def private closes_before_end(cp : CParser; first : int) : bool {
    var depth = 0
    for (t in range(first, length(cp.unit.toks))) {
        let k = cp.unit.toks[t].kind
        return false if (k == int(CTok.EOF))
        depth += k == int(CTok.LPAREN) ? 1 : k == int(CTok.RPAREN) ? -1 : 0
        return true if (depth == 0)
    }
    return false
}

//! one clause of `availability(...)`, as the RD parser's `availability_argument` reads it
def private availability_argument(var cp : CParser; arg : uint) {
    if (arg == 0u && cp_kind(cp) != int(CTok.IDENTIFIER)) {
        cp_stop(cp, "expected a platform name, e.g., 'macos'")
        return
    } elif (arg == 0u) {
        cp.pos++
    } elif (cp_kind(cp) != int(CTok.IDENTIFIER)) {
        cp_stop(cp, "expected 'introduced', 'deprecated', or 'obsoleted'")
        return
    } else {
        let keyword = c_spelling(cp.unit, cp.pos)
        cp.pos++
        let message = keyword == "message" || keyword == "replacement"
        if (cp_accept(cp, CTok.ASSIGN) && cp_kind(cp) == int(CTok.UNKNOWN)) {
            cp_stop(cp, message ? "expected string literal for optional message in 'availability' attribute"
                : "expected a version of the form 'major[.minor[.subminor]]'")
            return
        } elif (cp.unit.toks[cp.pos - 1].kind == int(CTok.ASSIGN)) {
            invoke(c_lr_assignment_at, cp)
        }
    }
    if (!cp.failed && cp_kind(cp) == int(CTok.UNKNOWN) && arg == 0u) {
        cp_missing(cp, "expected ','")
    } elif (!cp.failed && cp_kind(cp) == int(CTok.UNKNOWN)) {
        cp_stop(cp, "expected ')'")
    }
}

//! adjacent string literals at the cursor taken, with the RD parser's concatenation error
def private skip_strings(var cp : CParser) {
    var prefix = 0
    while (cp_kind(cp) == int(CTok.STRING_LITERAL)) {
        let own = c_lr_literal_prefix(cp, cp.pos)
        if (own != 0 && prefix != 0 && own != prefix) {
            cp_stop(cp, "unsupported non-standard concatenation of string literals")
            return
        }
        prefix = own != 0 ? own : prefix
        cp.pos++
    }
}

//! the arguments of attribute `name` (`written` as spelled), as the RD parser's `attribute_arguments`
def private attribute_arguments(var cp : CParser; name, written : string) {
    if (key_exists(ATTR_TYPE_ARGS, name)) {
        invoke(c_lr_type_name_at, cp)
        if (!cp.failed && cp_kind(cp) == int(CTok.UNKNOWN)) {
            cp_stop(cp, "expected ')'")
        }
    } else {
        let strings = ATTR_STRING_ARGS?[name] ?? 0u
        var arg = 0u
        while (!cp.failed && !(arg == 0u && cp_kind(cp) == int(CTok.RPAREN))) {
            let as_string = arg < 32u && (strings & (1u << arg)) != 0u
            if (name == "availability") {
                availability_argument(cp, arg)
            } elif (as_string && cp_kind(cp) == int(CTok.STRING_LITERAL)) {
                skip_strings(cp)
            } elif (as_string) {
                cp_stop(cp, "expected string literal as argument of '{written}' attribute")
            } else {
                invoke(c_lr_assignment_at, cp)
            }
            break if (cp.failed || !cp_accept(cp, CTok.COMMA))
            arg++
        }
    }
    if (!cp.failed && !cp_accept(cp, CTok.RPAREN)) {
        cp_missing(cp, "expected ')'")
    }
}

//! the attribute list of an attribute that holds a bad byte or is not closed before the end of
//! input, the cursor past its `((`, to clang's first error, as the RD parser's `attribute_list`
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-attributes")]
def private attribute_list(var cp : CParser) {
    while (!cp.failed) {
        if (cp_accept(cp, CTok.COMMA)) {
            continue
        }
        break if (cp.unit.toks[cp.pos].sym < 0)
        var name = c_spelling(cp.unit, cp.pos)
        if (length(name) > 4 && starts_with(name, "__") && ends_with(name, "__")) {
            name = slice(name, 2, length(name) - 2)
        }
        let written = c_spelling(cp.unit, cp.pos)
        cp.pos++
        if (cp_accept(cp, CTok.LPAREN)) {
            attribute_arguments(cp, name, written)
        }
        break if (cp_kind(cp) != int(CTok.COMMA))
    }
    for (_ in range(2)) {
        if (!cp.failed && !cp_accept(cp, CTok.RPAREN)) {
            cp_missing(cp, "expected ')'")
        }
    }
    if (!cp.failed) {
        cp_stop(cp, "expected ')'")
    }
}

//! the argument of each `aligned` and `vector_size` of the attribute list of tokens `first` to
//! `last` read as an assignment expression into `attribute_values`, as the RD parser reads it
def private attribute_values_read(var cp : CParser; first, last : int) : bool {
    let resume = cp.pos
    var depth = 0
    for (t in range(first, last)) {
        let k = cp.unit.toks[t].kind
        if (depth == 0 && (c_spells(cp.unit, t, "aligned") || c_spells(cp.unit, t, "__aligned__") || c_spells(cp.unit, t, "vector_size") || c_spells(cp.unit, t, "__vector_size__")) && t + 2 < last && cp.unit.toks[t + 1].kind == int(CTok.LPAREN) && cp.unit.toks[t + 2].kind != int(CTok.RPAREN)) {
            cp.pos = t + 2
            let n = invoke(c_lr_assignment_at, cp)
            return false if (cp.failed)
            cp.attribute_values[t + 2] = n
        }
        depth += k == int(CTok.LPAREN) ? 1 : k == int(CTok.RPAREN) ? -1 : 0
    }
    cp.pos = resume
    return true
}

//! `__attribute__((...))` at the cursor read whole, as the RD parser's `attribute` reads it: its
//! node spanning its tokens to the `)` that balances the first `(`, -1 with the RD parser's error
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-attributes")]
def private read_attribute(var cp : CParser) : int {
    let at = cp.pos
    cp.pos++
    if (cp_kind(cp) == int(CTok.UNKNOWN)) {
        cp_missing(cp, "expected '(' after 'attribute'")
        return -1
    } elif (cp_kind(cp) == int(CTok.LPAREN) && cp_kind(cp, 1) == int(CTok.UNKNOWN)) {
        cp.pos++
        cp_missing(cp, "expected '(' after '('")
        return -1
    } elif (cp_kind(cp) != int(CTok.LPAREN) || cp_kind(cp, 1) != int(CTok.LPAREN)) {
        if (cp_kind(cp) == int(CTok.LPAREN)) {
            cp.pos++
            cp_missing(cp, "expected '(' after '('")
        } else {
            cp_missing(cp, "expected '(' after 'attribute'")
        }
        return -1
    }
    let first = cp.pos
    var last = -1
    var depth = 0
    var bad = false
    if (closes_before_end(cp, first)) {
        for (t in range(first, length(cp.unit.toks))) {
            let k = cp.unit.toks[t].kind
            bad = bad || k == int(CTok.UNKNOWN)
            depth += k == int(CTok.LPAREN) ? 1 : k == int(CTok.RPAREN) ? -1 : 0
            if (depth == 0) {
                last = t
                break
            }
        }
    }
    if (last < 0 || bad) {
        cp.pos = first + 2
        attribute_list(cp)
        return -1
    }
    cp.pos = last + 1
    return -1 if (!attribute_values_read(cp, first + 2, last - 1))
    return c_lr_node(cp, CNode.ATTRIBUTE, at, 0, at, last)
}

//! the terminal of the attribute at token `t` in a declaration, read whole into `lx.tok`: among the
//! specifiers, after a pointer's `*` or qualifiers, or around a declarator; true, `stopped` past an error
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-attributes")]
def private attribute_token(var lx : CLrLexer; t, prev : int; var stopped : bool&) : bool {
    let last = length(lx.nest) - 1
    var kind = int(CLrTok.ATTRIBUTE)
    if (prev == int(CTok.STAR) || ((SCAN_CLASS[prev] & SCAN_QUALIFIER) != 0 && lx.ptr_qual == t - 1)) {
        kind = int(CLrTok.PTR_ATTRIBUTE)
        lx.ptr_attr = true
    } else {
        lx.nest[last].attrs = true
    }
    let tk = lx.cp.unit.toks[t]
    let n = read_attribute(lx.cp)
    if (lx.cp.failed) {
        lx.failed = true
        lx.err = lx.cp.err
        stopped = true
        return true
    }
    lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = n)
    return true
}

//! the set `set` of storage classes with the one of kind `k` added, or -1 when C11 6.7.1p2 forbids
//! the pair, as the RD parser's `with_storage` decides
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def private with_storage(set, k : int) : int {
    let bit = 1 << (k - int(CTok.TYPEDEF))
    let thread = 1 << (int(CTok.THREAD_LOCAL) - int(CTok.TYPEDEF))
    let joined = set | bit
    let others = joined & ~thread
    let static_or_extern = (1 << (int(CTok.STATIC) - int(CTok.TYPEDEF))) | (1 << (int(CTok.EXTERN) - int(CTok.TYPEDEF)))
    let two_classes = (others & (others - 1)) != 0
    let thread_misplaced = (joined & thread) != 0 && (others & ~static_or_extern) != 0
    return two_classes || thread_misplaced ? -1 : joined
}

//! The sets `sets` of a declaration's or parameter's specifier list - the type specifiers' (as
//! `with_specifier` keeps them) in the low 16 bits, the storage classes' above - with specifier
//! keyword token `t` added, as the RD parser's `specifiers` checks it there; -1 with the RD parser's
//! error raised at `t` when it does not combine with them or is an old-style list's first-token `_Noreturn`;
//! an old-style declaration's other refused words are kept (`old_style_word`).
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def c_lr_spec_word(var lx : CLrLexer; sets, t : int) : int {
    let k = lx.cp.unit.toks[t].kind
    var set = sets & 0xffff
    var storage = (sets >> 16) & ~C_SPEC_FACTS
    let top = lx.nest[length(lx.nest) - 1]
    if (k >= int(CTok.TYPEDEF) && k <= int(CTok.NORETURN)) {
        if (k == int(CTok.REGISTER) && storage == 0 && top.kind == CLrNest.PARAMS) {
            storage = 1 << (k - int(CTok.TYPEDEF))
        } elif (k <= int(CTok.THREAD_LOCAL)) {
            storage = with_storage(storage, k)
            if (storage < 0) {
                fail_at(lx, t, "a storage class that combines with those before it", "")
                return -1
            }
        }
        if (top.old_style && k != int(CTok.REGISTER)) {
            return -1 if (!old_style_word(lx, t))
        } elif (k != int(CTok.REGISTER) && top.kind == CLrNest.PARAMS) {
            lx.nest[length(lx.nest) - 1].word = c_parameter_word_with(lx.cp, top.word, t)
        }
    } elif ((SCAN_CLASS[k] & SCAN_TYPE_KEYWORD) != 0) {
        set = with_specifier(set, k)
        if (set < 0) {
            fail_at(lx, t, "a type specifier that combines with those before it", "")
            return -1
        }
    }
    if (lx.nest[length(lx.nest) - 1].word >= 0 && kind_at(lx, t + 1) == int(CTok.UNKNOWN)) {
        param_word_before_bad_byte(lx, t + 1)
        return -1
    }
    return set | (storage << 16) | (sets & (C_SPEC_FACTS << 16))
}

//! The sets `sets` of a specifier list (`c_lr_spec_word`) with specifier node `n` added: a typedef
//! name, `typeof` and a tag count as type specifiers; the lexer adapter refused them where they do not
//! combine.
def c_lr_spec_set(cp : CParser; sets, n : int) : int {
    let k = cp.unit.toks[cp.ast.nodes[n].tok].kind
    let typed = (k == int(CTok.IDENTIFIER) || k == int(CTok.TYPEOF) || (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM))
        || cp.ast.nodes[n].kind == CNode.SPEC_ATOMIC_TYPE)
    let kind = cp.ast.nodes[n].kind
    let facts = kind == CNode.SPEC_TYPEDEF_NAME ? (cp.scopes.word[cp.ast.nodes[n].a] & C_SCOPE_FACTS) << 8 : k == int(CTok.TYPEOF) ? c_typeof_facts(cp, n) : 0
    return typed ? (sets & 0x7fff0000) | max(with_specifier(sets & 0xffff, k), 0) | (facts << 16) : sets
}

//! The specifier list `l` - its node list in x, y, its sets (`c_lr_spec_word`) in z, its first token
//! in w; x < 0 for none yet - with keyword token `t` added; z is -1 with the RD parser's error raised
//! when `t` does not combine with the list.
def c_lr_specs_word(var lx : CLrLexer; l : int4; t : int) : int4 {
    let sets = c_lr_spec_word(lx, l.x < 0 ? 0 : l.z, t)
    return int4(l.x, l.y, -1, l.w) if (sets < 0)
    let at = c_lr_append(lx.cp, l.xy, c_lr_node(lx.cp, CNode.SPEC_KEYWORD, t, lx.cp.unit.toks[t].kind))
    return listed(lx, int4(at.x, at.y, sets, l.x < 0 ? t : l.w))
}

//! The specifier list `l` (`c_lr_specs_word`) with specifier node `n` added.
def c_lr_specs_node(var lx : CLrLexer; l : int4; n : int) : int4 {
    if (!empty(lx.nest) && lx.nest[length(lx.nest) - 1].word >= 0 && word_after_node(lx, n)) {
        return int4(l.x, l.y, -1, l.w)
    }
    let at = c_lr_append(lx.cp, l.xy, n)
    return listed(lx, int4(at.x, at.y, c_lr_spec_set(lx.cp, l.x < 0 ? 0 : l.z, n), l.x < 0 ? lx.cp.ast.nodes[n].tok : l.w))
}

// specifier list `l` returned, kept as the list the grammar built last - the type specifiers the adapter reads
// (`list_set`)
// TEMPORARY - removed in stage 5 (the nest: the specifier list bridge, deleted with the spec_token / specs_end fold)
def private listed(var lx : CLrLexer; l : int4) : int4 {
    lx.list_first = l.w + 1
    lx.list_sets = l.z
    return l
}

//! the construct a keyword names that the RD parser refuses wherever it stands, "" for any other kind
def private refused_word(k : int) : string {
    if (k == int(CTok.GENERIC)) {
        return "a generic selection (_Generic)"
    } elif (k == int(CTok.IMAGINARY)) {
        return "the _Imaginary type"
    } elif (k == int(CTok.INT128)) {
        return "the __int128 type"
    } elif (k == int(CTok.AUTO_TYPE)) {
        return "__auto_type"
    } elif (k == int(CTok.LOCAL_LABEL)) {
        return "a local label declaration (__label__)"
    } elif (k == int(CTok.REAL_PART)) {
        return "__real__"
    } elif (k == int(CTok.IMAG_PART)) {
        return "__imag__"
    }
    return ""
}

//! the terminal of a token of kind `k` that ends a list before any specifier or attribute: `__extension__`
//! and `_Static_assert` in a declaration, `...` in a parameter list; -2 for none
// TEMPORARY - removed in stage 5 (the nest: the bracket a list's lead token is read under)
def private lead_token(var lx : CLrLexer; k : int) : int {
    let last = length(lx.nest) - 1
    return -2 if (lx.nest[last].passed)
    let decl = lx.nest[last].kind == CLrNest.DECL
    if (decl && k == int(CTok.EXTENSION)) {
        return k
    } elif (decl && k == int(CTok.STATIC_ASSERT) && !lx.nest[last].old_style) {
        lx.nest[last].assert = true
        lx.nest[last].part = CLrItem.DECLARATOR
        return k
    } elif (lx.nest[last].kind == CLrNest.PARAMS && k == int(CTok.ELLIPSIS)) {
        lx.nest[last].part = CLrItem.DECLARATOR
        return k
    }
    return -2
}

//! the terminal of token `t` of kind `k` among a declaration's or a parameter's specifiers, with the
//! RD parser's `specifiers` checks at it: a word's class - a typedef name read as a specifier, which the grammar
//! takes as a declarator's name after a type specifier - also where it ends the specifiers; -1 past an error, -3
//! when the specifiers end at `t`
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def private spec_token(var lx : CLrLexer; t, k : int) : int {
    let last = length(lx.nest) - 1
    let decl = lx.nest[last].kind == CLrNest.DECL
    if (k == int(CTok.IDENTIFIER)) {
        let word = c_lr_word(lx, t)
        if (word == int(CLrTok.TYPEDEF_NAME)) {
            lx.nest[last].specs = true
            return word
        }
        let ended = specs_end(lx, t, k, decl)
        return ended == -3 ? word : ended
    }
    if (spec_word(k) && !(lx.nest[last].member && k >= int(CTok.TYPEDEF) && k <= int(CTok.NORETURN))) {
        lx.nest[last].specs = true
        return k
    }
    return specs_end(lx, t, k, decl)
}

//! The `typeof`, `_Atomic(` or tag keyword at token `t` among the top bracket's specifiers, as the grammar's
//! `tof_kw`, `record_kw` or `enum_kw` (right after the keyword) or `atomic_open` (right after its `(`) reduces it,
//! every specifier before it reduced: for a tag the bracket marked typed and set reading its tag specifier
//! (`tag_token`); false past the RD parser's error at it when it does not combine with those before it.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
// TEMPORARY - removed in stage 5 (the nest: the bracket's `typed`, `tag` and `tag_kw` marks)
def c_lr_typed_spec(var lx : CLrLexer; t : int) : bool {
    let last = length(lx.nest) - 1
    let k = kind_at(lx, t)
    return false if (!combines(lx, last, t, k))
    if (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM)) {
        lx.nest[last].typed = true
        lx.nest[last].tag = 1
        lx.nest[last].tag_kw = t
    }
    return true
}

//! The parentheses of a specifier's `typeof`, `_Alignas` or `_Atomic` (keyword `word`) opened at their
//! `(`, token `t`, as the grammar's `tof_open`, `alignas_open` or `atomic_open` reduces them - in the
//! consistent state right after the `(`, before the operand's first token is scanned: a type name's
//! bracket when one starts after it, else an expression's - a full one for `typeof`, a constant one
//! for `_Alignas` - as the RD parser's `typeof_or_alignas` reads it.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
// TEMPORARY - removed in stage 5 (the nest: a specifier's parentheses bracket, slot and operand)
def c_lr_spec_paren(var lx : CLrLexer; word, t : int) {
    let typed = word == int(CTok.ATOMIC) || paren_type_start(lx.cp, t + 1)
    lx.nest |> push(CLrBracket(kind = typed ? CLrNest.SIZE_TYPE : CLrNest.PAREN))
    lx.slot = typed ? CLrSlot.NONE : word == int(CTok.ALIGNAS) ? CLrSlot.CONSTANT : CLrSlot.ASSIGN
    lx.operand = true
}

//! clang's error at a bad byte where a specifier list with no type specifier wants one, by the
//! bracket `top` reading it
def private untyped_text(top : CLrBracket; decl : bool) : string {
    return "expected identifier or '('" if (decl)
    return (top.parens ? "expected ')'" : "expected a type") if (top.kind == CLrNest.TYPE)
    return "type specifier missing, defaults to 'int'; ISO C99 and later do not support implicit int"
}

// the type specifiers of bracket `at`'s list before token `t`: the grammar's list when its actions built it inside
// the bracket, the bit of a tag whose reduce is still due
// TEMPORARY - removed in stage 5 (the nest: the specifier list bridge, deleted with the spec_token / specs_end fold)
def private list_set(lx : CLrLexer; at, t : int) : int {
    let first = lx.list_first - 1
    let sets = lx.list_first > 0 && first >= lx.nest[at].at && first < t ? lx.list_sets & 0xffff : 0
    return lx.nest[at].typed ? sets | SPEC_OTHER : sets
}

// bracket `at`'s list holds a type specifier before token `t`
// TEMPORARY - removed in stage 5 (the nest: the specifier list bridge, deleted with the spec_token / specs_end fold)
def private list_typed(lx : CLrLexer; at, t : int) : bool => list_set(lx, at, t) != 0

// `typeof`, `_Atomic(` or a tag keyword `k` at token `t` combines with bracket `last`'s type specifiers; false past
// the RD parser's error at it
def private combines(var lx : CLrLexer; last, t, k : int) : bool {
    return true if (with_specifier(list_set(lx, last, t), k) >= 0)
    fail_at(lx, t, "a type specifier that combines with those before it", "")
    return false
}

// token `t`, refused or a bad byte, stands right after the top bracket's parameter specifiers, which are attributes
// only: clang's `expected parameter declarator` at the parameter's first token
def private missing_param_at(lx : CLrLexer; t : int) : bool {
    return false if (empty(lx.nest))
    let top = lx.nest[length(lx.nest) - 1]
    return top.kind == CLrNest.PARAMS && top.attrs && !top.specs && past_attributes(lx, c_lr_pack_end(lx.cp, top.at)) == t
}

// the declaration bracket `last`, whose specifiers are attributes alone, is a block item's that starts with them, and
// identifier `t` is bound as an ordinary name: the RD parser's `attributed_name`
[cold_path]
def private attributed_name(lx : CLrLexer; last, t : int) : bool {
    let b = lx.nest[last]
    let sym = lx.cp.unit.toks[t].sym
    return (b.kind == CLrNest.DECL && !b.file && !b.member && !b.old_style && !b.for_init && kind_at(lx, b.at) == int(CTok.ATTRIBUTE)
        && c_binding(lx.cp, sym) == CBinding.ORDINARY)
}

//! the specifiers of the top bracket ended at token `t` of kind `k`: -3 with its declarator part begun, or -1
//! past the RD parser's error there - whether a type specifier stands before `t` is read only where an error
//! depends on it
def private specs_end(var lx : CLrLexer; t, k : int; decl : bool) : int {
    let last = length(lx.nest) - 1
    if (!lx.nest[last].specs && !lx.nest[last].attrs) {
        let lead = lead_token(lx, k)
        return lead if (lead != -2)
        return k == int(CTok.UNKNOWN) || k == int(CTok.EOF) ? k : k + UNKNOWN_KIND
    } elif (!lx.nest[last].specs && k == int(CTok.IDENTIFIER) && decl && attributed_name(lx, last, t)) {
        stop_at(lx, t, "expected identifier or '('", false)
        return -1
    } elif (k == int(CTok.IDENTIFIER) && lx.nest[last].member && !continues_member(kind_at(lx, t + 1)) && !list_typed(lx, last, t)
            && lx.cp.unit.toks[t - 1].kind != int(CTok.TYPEOF)) {
        stop_at(lx, t, "unknown type name '{c_spelling(lx.cp.unit, t)}'", false)
        return -1
    } elif (k == int(CTok.UNKNOWN) && lx.nest[last].member) {
        stop_at(lx, t, "expected member name or ';' after declaration specifiers", false)
        return -1
    } elif (k == int(CTok.IDENTIFIER) && (decl || lx.nest[last].kind == CLrNest.PARAMS) && !lx.nest[last].member
            && !continues_declarator(kind_at(lx, t + 1)) && !list_typed(lx, last, t) && lx.cp.unit.toks[t - 1].kind != int(CTok.TYPEOF)) {
        stop_at(lx, t, "unknown type name '{c_spelling(lx.cp.unit, t)}'", false)
        return -1
    } elif (k == int(CTok.UNKNOWN) && missing_param_at(lx, t)) {
        stop_at(lx, lx.nest[last].at, MISSING_PARAM, false)
        return -1
    } elif (k == int(CTok.UNKNOWN) && !lx.nest[last].member && !list_typed(lx, last, t)) {
        stop_at(lx, t, untyped_text(lx.nest[last], decl), false)
        return -1
    }
    lx.nest[last].part = CLrItem.DECLARATOR
    return -3
}

//! A list `(` after a direct declarator at token `t` as the grammar's `fopen` (named declarator) or `xopen`
//! (a parameter's or a type name's, `either`) reduces it, in the consistent state right after it, before the next
//! token is scanned: an old-style identifier list's bracket in a named declarator, else a parameter list's, with
//! a prototype scope and one nesting level at the token after it unless it is `)`.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
// TEMPORARY - removed in stage 5 (the nest: the PARAMS and IDLIST brackets; `idlist_at`, which `c_lr_kr_start`,
// `old_style_due`, `c_lr_on_error` and `c_lr_error_token` read, moves out of the nest first)
def c_lr_list_open(var lx : CLrLexer; t : int; either : bool) {
    let next = lx.cp.unit.toks[min(t + 1, lx.cp.last)]
    if (!either && next.kind == int(CTok.IDENTIFIER) && !c_is_typedef(lx.cp, next.sym) && names_list(kind_at(lx, t + 2), lx.cp.prefix)) {
        if (lx.idlist_at < 0) {
            lx.idlist_at = t + 1
        }
        lx.nest |> push(CLrBracket(kind = CLrNest.IDLIST))
        return
    }
    lx.nest |> push(CLrBracket(kind = CLrNest.PARAMS, part = CLrItem.START, at = t + 1))
}

//! The attributes `attrs` read after a parameter list's `(` put before the first parameter's
//! specifiers, where the RD parser reads them, the parameter starting at the first of them.
def c_lr_params_attributes(var cp : CParser; first : int; attrs : int2) {
    cp.ast.nodes[attrs.y].next = cp.ast.nodes[first].a
    cp.ast.nodes[first].a = attrs.x
    cp.ast.nodes[first].tok = cp.ast.nodes[attrs.x].tok
}

//! A pointer's `*` or a named declarator's group `(` (the grammar's `gparen`) at token `t`: one level, as the RD
//! parser's `declarator` enters for it; false with its refusal at `t` past the bound.
def c_lr_declarator_level(var lx : CLrLexer; t : int) : bool => enter_at(lx, t)

//! A parameter's or a type name's declarator-starting `(` at token `t` as the grammar's `eopen` reduces it, in
//! the consistent state right after it, before the next token is scanned: its bracket (`CLrNest.PAREN_DUE`), made a
//! group's or a parameter list's by the grammar's deciding action (`c_lr_group_mark`, `c_lr_params_scope`); when an
//! attribute follows, the `(`'s level entered here (`attributed_level`), before the attribute is scanned; false with
//! the refusal past the bound.
// TEMPORARY - removed in stage 5 (the nest: the PAREN_DUE bracket; the `(`'s nesting level it enters, `attributed_level`,
// moves out of the nest first)
def c_lr_paren_open(var lx : CLrLexer; t : int) : bool {
    let last = length(lx.nest) - 1
    let leveled = kind_at(lx, t + 1) == int(CTok.ATTRIBUTE)
    lx.nest |> push(CLrBracket(kind = CLrNest.PAREN_DUE, part = CLrItem.START, at = t, unnamed = lx.nest[last].unnamed, leveled = leveled))
    return !leveled || attributed_level(lx, t)
}

//! The group of a parameter's or a type name's `(` as its `gmark` reduces, with the held token after the `(` and
//! its attributes: the `(`'s undecided bracket (`CLrNest.PAREN_DUE`) made the group's, and the group's level at the
//! `(` unless its `eopen` entered it before an attribute; false with the refusal past the bound.
def c_lr_group_mark(var lx : CLrLexer) : bool {
    let last = length(lx.nest) - 1
    // TEMPORARY - removed in stage 5 (the nest: the DECL_PAREN bracket)
    let due = lx.nest[last]
    lx.nest[last] = CLrBracket(kind = CLrNest.DECL_PAREN, at = due.at, unnamed = due.unnamed)
    return due.leveled || enter_at(lx, due.at)
}

// the undecided bracket on top made the parameter list's, its first specifier, the held token, read
// TEMPORARY - removed in stage 5 (the nest: the PAREN_DUE dispatch)
def private due_params(var lx : CLrLexer) {
    let last = length(lx.nest) - 1
    let due = lx.nest[last]
    return if (due.kind != CLrNest.PAREN_DUE)
    lx.nest[last] = CLrBracket(kind = CLrNest.PARAMS, part = CLrItem.START, at = due.at + 1, attrs = due.attrs, leveled = due.leveled,
        specs = true)
}

//! The prototype scope a parameter list opens, with the RD parser's level at its first token, as the
//! grammar's `popen` opens it after the list's `(` - the `(`'s bracket made the list's when still undecided.
def c_lr_params_scope(var lx : CLrLexer) : bool {
    due_params(lx)
    c_scope_open(lx.cp)
    // TEMPORARY - removed in stage 5 (the nest: the list bracket's scope mark and attribute level flag)
    var at = length(lx.nest) - 1
    while (at > 0 && lx.nest[at].kind != CLrNest.PARAMS) {
        at--
    }
    if (at >= 0 && lx.nest[at].kind == CLrNest.PARAMS) {
        lx.nest[at].scoped = true
        return true if (lx.nest[at].leveled)
    }
    return enter_at(lx, lx.tok.index)
}

//! the terminal of a token of kind `k`, the first past a parameter's or a type name's `(` and its attributes, that
//! no family after the `(` takes, the `(`'s bracket left undecided: a bad byte after the `(`'s level - a group's,
//! as the RD parser enters it; else the token's own kind, which no state after the `(` and its attributes takes (a
//! word the RD parser refuses worded by `c_lr_on_error`); -1 past the RD parser's error
// TEMPORARY - removed in stage 5 (the nest: the PAREN_DUE dispatch; the level it enters, `enter_at`, moves out of the
// nest first)
def private due_refused(var lx : CLrLexer; k : int) : int {
    let due = lx.nest[length(lx.nest) - 1]
    if (k == int(CTok.UNKNOWN)) {
        return due.leveled || enter_at(lx, due.at) ? k : -1
    }
    return k
}

// the token past the run of attributes from token `t`, each read to its closing parenthesis
def private past_attributes(lx : CLrLexer; t : int) : int {
    var at = t
    while (at < lx.cp.last && kind_at(lx, at) == int(CTok.ATTRIBUTE)) {
        at++
        var depth = 0
        while (at < lx.cp.last) {
            let k = kind_at(lx, at)
            at++
            depth += k == int(CTok.LPAREN) ? 1 : k == int(CTok.RPAREN) ? -1 : 0
            break if (depth == 0)
        }
    }
    return at
}

//! the level of a parameter's `(` at token `t` that an attribute follows, entered by its `eopen` action before
//! the attribute is scanned and after the grammar entered the levels of the `(`s before it - the RD
//! parser's group level at the `(`, or its parameter list's at the token after it,
//! the place of the refusal past the bound found by the first token past the attributes
// TEMPORARY - removed in stage 3 (attributes in the grammar)
def private attributed_level(var lx : CLrLexer; t : int) : bool {
    lx.cp.depth++
    return true if (lx.cp.depth <= C_MAX_DEPTH)
    let at = past_attributes(lx, t + 1)
    let k = kind_at(lx, at)
    let group = (k == int(CTok.STAR) || k == int(CTok.LPAREN) || k == int(CTok.LBRACKET) || k == int(CTok.UNKNOWN)
        || (k == int(CTok.IDENTIFIER) && c_lr_word(lx, at) == int(CTok.IDENTIFIER)))
    refuse_depth(lx, group ? t : t + 1)
    return false
}

//! The bracket of an array declarator's head opened at its `[`, as the grammar's `array_head` reduces it
//! - in a consistent state, before the head's first token is scanned (`array_head_token`).
// TEMPORARY - removed in stage 5 (the nest: the ARRAY bracket and its operand)
def c_lr_array_open(var lx : CLrLexer) {
    lx.nest |> push(CLrBracket(kind = CLrNest.ARRAY))
    lx.operand = true
}

//! The body of a record (`members`) or an enum opened at its `{`, token `t`, as the grammar's `record_open` or
//! `enum_open` reduces it - in the consistent state right after the `{`, before the body's first token is
//! scanned: one level, the RD parser's at the `{`, and the body's bracket; false with the refusal past the bound.
def c_lr_body_open(var lx : CLrLexer; t : int; members : bool) : bool {
    return false if (!enter_at(lx, t))
    // TEMPORARY - removed in stage 5 (the nest: the MEMBERS and ENUM_BODY bracket)
    lx.nest |> push(CLrBracket(kind = members ? CLrNest.MEMBERS : CLrNest.ENUM_BODY, part = CLrItem.START,
        outer_index = lx.decl_index, outer_idlist = lx.idlist_at))
    return true
}

//! The typedef name at token `t` taken as a type specifier; false with the RD parser's refusal there for
//! `__int128_t` and `__uint128_t`, the typedef names of a type it does not parse.
def c_lr_typedef_specifier(var lx : CLrLexer; t : int) : bool {
    let sym = lx.cp.unit.toks[t].sym
    return true if (sym != lx.cp.int128_names.x && sym != lx.cp.int128_names.y)
    stop_at(lx, t, "the __int128 type is not parsed", true)
    return false
}

//! The terminal of word token `t` by the scope table: TYPEDEF_NAME where it binds a typedef name,
//! else IDENTIFIER - the one place a word's class is decided.
def c_lr_word(lx : CLrLexer; t : int) : int => int(c_is_typedef(lx.cp, lx.cp.unit.toks[t].sym) ? CLrTok.TYPEDEF_NAME : CLrTok.IDENTIFIER)

//! An empty parameter list closed after its `)`, as the grammar's `fopen )`, `xopen )` or `eopen )` rule reduces
//! it in the consistent state there - after `eopen`, the `(`'s still undecided bracket.
// TEMPORARY - removed in stage 5 (the nest: an empty list's bracket)
def c_lr_list_close(var lx : CLrLexer) {
    let top = empty(lx.nest) ? CLrNest.PAREN : lx.nest[length(lx.nest) - 1].kind
    if (top == CLrNest.PARAMS || top == CLrNest.PAREN_DUE) {
        lx.nest |> pop()
    }
}

//! the terminal of token `t` of kind `k` in a declarator, or after one in its declaration or
//! parameter list, with the RD parser's levels and checks at it: -1 past an error
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def private declarator_token(var lx : CLrLexer; t, k, prev : int) : int {
    let last = length(lx.nest) - 1
    let top = lx.nest[last]
    if (k == int(CTok.UNKNOWN) && top.kind == CLrNest.DECL && top.file && lx.decl_index == 0
            && prev == int(CTok.RPAREN) && lx.cp.unit.toks[t].annot == CAnnot.none) {
        return int(CLrTok.BAD_BODY)
    }
    if (top.kind == CLrNest.DECL && prev == int(CTok.STATIC_ASSERT) && k == int(CTok.LPAREN)) {
        lx.nest |> push(CLrBracket(kind = CLrNest.ASSERT))
        lx.slot = CLrSlot.CONSTANT
        lx.operand = true
        return k
    }
    if (top.kind == CLrNest.DECL && prev == int(CTok.ASM) && k == int(CTok.LPAREN)) {
        lx.nest |> push(CLrBracket(kind = CLrNest.ASM))
        return k
    }
    if (top.member && k == int(CTok.COLON)) {
        lx.nest[last].part = CLrItem.VALUE
        lx.slot = CLrSlot.CONSTANT
        lx.operand = true
        return k
    }
    if (k == int(CTok.IDENTIFIER) && !top.unnamed) {
        return c_lr_word(lx, t)
    } elif (k == int(CTok.STAR) || k == int(CTok.LBRACKET) || k == int(CTok.LPAREN)) {
        return k
    } elif ((SCAN_CLASS[k] & SCAN_QUALIFIER) != 0 && (prev == int(CTok.STAR) || (SCAN_CLASS[prev] & SCAN_QUALIFIER) != 0)) {
        lx.ptr_qual = t
        return k
    } elif (k == int(CTok.RPAREN) && (top.kind == CLrNest.PARAMS || top.kind == CLrNest.DECL_PAREN)) {
        return k
    } elif (k == int(CTok.COMMA) && top.kind == CLrNest.PARAMS) {
        return k
    } elif (k == int(CTok.COMMA) && top.kind == CLrNest.DECL) {
        lx.decl_index++
        lx.idlist_at = -1
        return k
    } elif (k == int(CTok.ASM) && top.kind == CLrNest.DECL) {
        return top.old_style ? k + UNKNOWN_KIND : k
    } elif (k == int(CTok.ASSIGN) && top.kind == CLrNest.DECL && !top.member) {
        lx.nest[last].part = CLrItem.VALUE
        lx.slot = CLrSlot.ASSIGN
        lx.operand = true
        return k
    } elif (top.kind == CLrNest.DECL && declaration_ended(lx, k)) {
        return k
    } elif (top.kind == CLrNest.TYPE) {
        lx.nest |> pop()
        return k == int(CTok.IDENTIFIER) ? k : -2
    }
    return unclassified(k)
}

//! The offset that makes a token kind one no terminal of the grammar has, refused where it stands.
let private UNKNOWN_KIND = 1000

//! a specifier keyword `k` met after a declarator, where no list takes it: a kind no terminal of the
//! grammar has, refused as the RD parser refuses it there
def private unclassified(k : int) : int => k >= int(CTok.VOID) && k <= int(CTok.NORETURN) ? k + UNKNOWN_KIND : k

//! the next token of a declaration or a type name taken: true when `t` was one
//! of its specifiers, declarators or the punctuators between them, or an error stopped the lexer
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def private decl_scan(var lx : CLrLexer; t : int; var stopped : bool&) : bool {  // nolint:STYLE037 - one loop whose second turn reads a member declaration's first token in its new bracket; a split is a call per declaration token
    while (true) {
        let last = length(lx.nest) - 1
        return false if (last < 0)
        let k = lx.cp.unit.toks[t].kind
        if (lx.nest[last].kind == CLrNest.PAREN_DUE && k != int(CTok.ATTRIBUTE)) {
            return due_token(lx, t, due_taken(lx, t) ? -2 : due_refused(lx, k), stopped)
        }
        let prev = lx.ptr_attr ? int(CTok.STAR) : t > 0 ? lx.cp.unit.toks[t - 1].kind : int(CTok.EOF)
        lx.ptr_attr = false
        let top = lx.nest[last].kind
        let part = lx.nest[last].part
        let member = lx.nest[last].member
        let bare = !lx.nest[last].specs && !lx.nest[last].passed && lx.nest[last].count == 0
        let specifiers = top == CLrNest.DECL || top == CLrNest.PARAMS || top == CLrNest.TYPE
        if (k == int(CTok.LPAREN) && specifiers && (prev == int(CTok.TYPEOF) || prev == int(CTok.ALIGNAS) || prev == int(CTok.ATOMIC))) {
            return emit(lx, t, k)
        } elif ((specifiers && lx.nest[last].tag != 0) || top == CLrNest.MEMBERS) {
            let opened = opener_token(lx, t, k, stopped)
            return true if (opened == OPENER_TAKEN)
            continue if (opened == OPENER_AGAIN)
        }
        let type_attr = top == CLrNest.TYPE && (part == CLrItem.START || prev == int(CTok.STAR) || (SCAN_CLASS[prev] & SCAN_QUALIFIER) != 0)
        if (k == int(CTok.ATTRIBUTE) && (type_attr || top == CLrNest.PARAMS || top == CLrNest.PAREN_DUE || top == CLrNest.DECL_PAREN || (top == CLrNest.DECL && (part != CLrItem.VALUE || member)))) {
            return attribute_token(lx, t, prev, stopped)
        }
        var kind = -2
        if (top == CLrNest.DECL && part == CLrItem.VALUE) {
            if (k == int(CTok.COMMA) || k == int(CTok.SEMI)) {
                lx.nest[length(lx.nest) - 1].part = CLrItem.DECLARATOR
                kind = declarator_token(lx, t, k, prev)
            }
        } elif (specifiers && part == CLrItem.START) {
            if (top == CLrNest.PARAMS && bare && k == int(CTok.RPAREN)) {
                kind = k
            } else {
                kind = spec_token(lx, t, k)
                if (kind == -3) {
                    kind = declarator_token(lx, t, k, int(CTok.EOF))
                }
            }
        } elif (specifiers || top == CLrNest.DECL_PAREN) {
            kind = declarator_token(lx, t, k, prev)
        }
        return false if (kind == -2)
        stopped = kind == -1
        return true if (stopped)
        return false if (k == int(CTok.EOF))
        let tk & = unsafe(lx.cp.unit.toks[t])
        lx.cp.pos++
        lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = -1)
        return true
    }
}

// token `t`, the first past a parameter's or a type name's `(`, starts what one of the grammar's families after
// the `(` takes: a group's declarator, a parameter list's specifiers, or the `)` of an empty list
// TEMPORARY - removed in stage 5 (the nest: the PAREN_DUE dispatch)
def private due_taken(lx : CLrLexer; t : int) : bool {
    let k = lx.cp.unit.toks[t].kind
    if (k == int(CTok.STAR) || k == int(CTok.LPAREN) || k == int(CTok.LBRACKET) || k == int(CTok.RPAREN)) {
        return true
    } elif (k == int(CTok.IDENTIFIER)) {
        return c_lr_word(lx, t) == int(CLrTok.TYPEDEF_NAME) || !lx.nest[length(lx.nest) - 1].unnamed
    }
    return spec_word(k)
}

// keyword `k` is a specifier word - a type keyword, a qualifier (`_Atomic` among them), a storage class, a tag
// keyword, `typeof` or `_Alignas`
// TEMPORARY - removed in stage 5 (the nest: the specifier scan's keyword class)
def private spec_word(k : int) : bool {
    return ((SCAN_CLASS[k] & (SCAN_TYPE_KEYWORD | SCAN_QUALIFIER)) != 0 || (k >= int(CTok.TYPEDEF) && k <= int(CTok.NORETURN))
        || k == int(CTok.TYPEOF) || k == int(CTok.ALIGNAS) || (k >= int(CTok.STRUCT) && k <= int(CTok.ENUM)))
}

// token `t` past a parameter's or a type name's `(` handed on - as its word class or itself when a family after the
// `(` takes it (`refused` -2), else as `due_refused` gives it - the `(`'s bracket left for the grammar's deciding
// action (`c_lr_group_mark`, `c_lr_params_scope`, `c_lr_list_close`); true, `stopped` past an error, false at the end
// of input
// TEMPORARY - removed in stage 5 (the nest: a held token handed on under the PAREN_DUE and old-style brackets)
def private due_token(var lx : CLrLexer; t, refused : int; var stopped : bool&) : bool {
    let tk & = unsafe(lx.cp.unit.toks[t])
    stopped = refused == -1
    return true if (stopped)
    return false if (tk.kind == int(CTok.EOF))
    let kind = refused != -2 ? refused : tk.kind == int(CTok.IDENTIFIER) ? c_lr_word(lx, t) : tk.kind
    lx.ptr_attr = false
    lx.cp.pos++
    lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = -1)
    return true
}


//! The binding a declaration's declarator makes: a typedef name under `typedef`, else ordinary.
def c_lr_binding(lx : CLrLexer) : CBinding => c_lr_typedef_decl(lx) ? CBinding.TYPEDEF : CBinding.ORDINARY

//! The type specifiers' and storage classes' set of a specifier list (`c_lr_spec_word`) with `typedef` in it.
let TYPEDEF_SET = 1 << 16

//! The innermost open declaration's specifiers hold `typedef`, as the grammar's `dspecs` pushed it.
def c_lr_typedef_decl(lx : CLrLexer) : bool => !empty(lx.decl_specs) && (lx.decl_specs[length(lx.decl_specs) - 1] & DECL_TYPEDEF) != 0

//! A `decl_specs` entry's bit: the declaration's specifiers hold `typedef`.
let DECL_TYPEDEF = 1

//! A `decl_specs` entry's bit: the declaration's specifiers hold no type specifier.
let DECL_UNTYPED = 2

//! A `decl_specs` entry's first bit of the declaration's storage classes, in `with_storage`'s bits.
let DECL_STORAGE = 2

//! The `decl_specs` entry of a declaration whose specifier list `l` (`c_lr_specs_word`) holds the sets
//! in z; `untyped` when it holds no type specifier.
def c_lr_decl_entry(l : int4; untyped : bool) : int => ((l.z & TYPEDEF_SET) != 0 ? DECL_TYPEDEF : 0) | (untyped ? DECL_UNTYPED : 0) | ((l.z >> 16) << DECL_STORAGE)

// the storage set (`storage_set`) of the innermost open declaration's specifiers, 0 for none
def private decl_storage(lx : CLrLexer) : int => empty(lx.decl_specs) ? 0 : lx.decl_specs[length(lx.decl_specs) - 1] >> DECL_STORAGE

// the type facts (`c_type_facts`) of declarator `d`, whose function declarator `c_name_function` finds is `f`, under the
// innermost open declaration's specifiers
def private decl_facts(lx : CLrLexer; d, f : int) : int =>
    f >= 0 ? C_SPEC_FUNCTION : (decl_storage(lx) & C_SPEC_FACTS) != 0 ? c_type_facts(lx.cp.ast, d, decl_storage(lx)) : 0

// the class the innermost open declaration binds a name with (`c_declaration_class`), its declarator's type facts `facts`
def private decl_class(lx : CLrLexer; facts : int) : CScopeClass =>
    empty(lx.decl_specs) ? CScopeClass.OTHER : c_declaration_class(lx.cp, decl_storage(lx), facts)

//! The bindings the prototype scope of function declarator `f` made, kept in `prototype_bindings`
//! as the RD parser's `keep_prototype_scope` keeps them, then the scope closed.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def c_lr_close_params(var cp : CParser; f : int) {
    cp.ast.nodes[f].c = length(cp.prototype_bindings)
    keep_scope_bindings(cp)
    cp.ast.nodes[f].d = length(cp.prototype_bindings) - cp.ast.nodes[f].c
    c_scope_close(cp)
}

// the bindings the innermost scope made appended to `prototype_bindings`, as `keep_prototype_scope` appends them
def private keep_scope_bindings(var cp : CParser) {
    let mark = cp.scopes.marks[length(cp.scopes.marks) - 1]
    for (at in range(mark, length(cp.scopes.undo))) {
        let sym = cp.scopes.undo[at].sym
        cp.prototype_bindings |> push(int2(sym, c_prototype_binding(cp.scopes.word[sym]))) // nolint:PERF006 - one array for every prototype's run, grown by doubling
    }
}

//! The name token `t` of a parameter's declarator, read by the grammar's name action, kept on the
//! innermost parameter list until the parameter's action binds it: a failed declaration binds it on its
//! way out, as the RD parser's `parameters` has bound it by then (`c_lr_close_scopes`).
// TEMPORARY - removed in stage 5 (the nest: a parameter's pending name on the PARAMS bracket, `CLrBracket.name`)
def c_lr_param_named(var lx : CLrLexer; t : int) : int {
    var at = length(lx.nest) - 1
    while (at > 0 && lx.nest[at].kind != CLrNest.PARAMS) {
        at--
    }
    if (at >= 0 && lx.nest[at].kind == CLrNest.PARAMS) {
        lx.nest[at].name = t
        lx.nest[at].name_typed = list_typed(lx, at, t)
    }
    return c_lr_node(lx.cp, CNode.D_NAME, t, 0, lx.cp.unit.toks[t].sym)
}

//! The parameter whose declarator is `d` bound by its action: the parameter list reading it holds no
//! name left to bind on an error.
// TEMPORARY - removed in stage 5 (the nest: a parameter's pending name on the PARAMS bracket, `CLrBracket.name`)
def c_lr_param_bound(var lx : CLrLexer; d : int) {
    var at = d
    while (at >= 0 && lx.cp.ast.nodes[at].kind != CNode.D_NAME) {
        at = lx.cp.ast.nodes[at].a
    }
    return if (at < 0)
    let tok = lx.cp.ast.nodes[at].tok
    for (b in lx.nest) {
        if (b.kind == CLrNest.PARAMS && b.name == tok) {
            b.name = -1
        }
    }
}

//! The node of the old-style identifier list in declarator `d`, -1 for none.
def c_lr_identifier_list(cp : CParser; d : int) : int {
    var at = d
    while (at >= 0) {
        let n = cp.ast.nodes[at]
        return at if (n.kind == CNode.D_FUNCTION && n.op == 2)
        return -1 if (n.kind == CNode.D_NAME)
        at = n.a
    }
    return -1
}

// declarator `d` ends at its name or with nothing, through parentheses
def private ends_here(cp : CParser; d : int) : bool {
    var at = d
    while (at >= 0 && cp.ast.nodes[at].kind == CNode.D_PAREN) {
        at = cp.ast.nodes[at].a
    }
    return at < 0 || cp.ast.nodes[at].kind == CNode.D_NAME
}

//! false with the RD parser's `array_context` error set for parameter declarator `d`: a qualifier or
//! `static` in an array declarator other than the outermost
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def c_lr_param_array_context(var cp : CParser; d : int) : bool {
    var at = d
    while (at >= 0) {
        let n = cp.ast.nodes[at]
        if (n.kind == CNode.D_ARRAY && ((n.op & 1) != 0 || n.c >= 0) && !ends_here(cp, n.a)) {
            c_lr_failure(cp, n.d, !empty(cp.refusal) ? cp.refusal : "{c_where(cp.unit, n.d)}: a qualifier or 'static' in an array declarator outside a parameter's outermost array is not parsed")
            return false
        }
        at = n.kind == CNode.D_NAME ? -1 : n.a
    }
    return true
}

//! a statement starts at token `t` after token `prev_i` of kind `prev`, the token standing among
//! statements - no bracket open but a block's, which the caller tests: `t` the entry's first token or
//! after `;`, `{`, a block's `}`, `:`, `else`, `do` or a `)` (`#c-lr-statements`) - a compound
//! literal's or a record body's `}` ends no statement
def private statement_due(lx : CLrLexer; t, prev, prev_i : int) : bool {
    let block_end = prev == int(CTok.RBRACE) && lx.block_at == prev_i
    return (t == lx.entry_at || prev == int(CTok.COLON) || prev == int(CTok.ELSE) || prev == int(CTok.DO)
        || prev == int(CTok.RPAREN) || prev == int(CTok.SEMI) || prev == int(CTok.LBRACE) || block_end)
}

// a `{` at token `t` after a token of kind `prev` opens a compound literal: the `)` before it closes
// a type name in parentheses that no `if`, `while`, `for` or `switch` opened
def private literal_brace(lx : CLrLexer; t, prev : int) : bool {
    return false if (prev != int(CTok.RPAREN) || !lx.after_type)
    var depth = 0
    var at = t - 1
    while (at > 0) {
        let k = kind_at(lx, at)
        if (k == int(CTok.RPAREN)) {
            depth++
        } elif (k == int(CTok.LPAREN)) {
            depth--
            break if (depth == 0)
        }
        at--
    }
    let head = kind_at(lx, at - 1)
    return !(head == int(CTok.IF) || head == int(CTok.WHILE) || head == int(CTok.FOR) || head == int(CTok.SWITCH))
}

//! token `t` of kind `k` under the bracket `top`, `due` whether a statement starts there, is a
//! compound statement's brace: a `{` where a statement starts, not a
//! compound literal's after a type name's `)`, opens a block and its scope, a `}` closes the block on top and its scope, as the RD parser's `compound`
def private block_brace(var lx : CLrLexer; t, k, prev : int; top : CLrNest; due : bool) : bool {
    let body = k == int(CTok.LBRACE) && prev == int(CTok.LPAREN) && !empty(lx.nest) && top == CLrNest.STMT
    if (k == int(CTok.LBRACE) && (body || (due && !literal_brace(lx, t, prev)))) {
        return true if (!enter_at(lx, t))
        lx.nest |> push(CLrBracket(kind = CLrNest.BLOCK, ext = body, outer_index = lx.decl_index, outer_idlist = lx.idlist_at,
            at = lx.decl_floor, fp = lx.cp.fp, fp_state = lx.cp.fp_state, fp_eval = lx.cp.fp_eval_set))
        lx.fp_due = t
        c_scope_open(lx.cp)
        lx.block_at = t
        if (lx.cp.body_at >= 0) {
            lx.cp.items |> push(t + 1)
        }
    } elif (k == int(CTok.RBRACE) && !empty(lx.nest) && top == CLrNest.BLOCK) {
        let closed = lx.nest[length(lx.nest) - 1]
        lx.nest |> pop()
        lx.cp.fp = closed.fp
        lx.cp.fp_state = closed.fp_state
        lx.cp.fp_eval_set = closed.fp_eval
        c_scope_close(lx.cp)
        lx.item_due = lx.cp.body_at >= 0 && !empty(lx.cp.items)
        if (closed.fn) {
            lx.cp.body_at = -1
        }
        lx.cp.depth--
        lx.block_at = t
        if (closed.ext) {
            lx.decl_index = closed.outer_index
            lx.idlist_at = closed.outer_idlist
            lx.decl_floor = closed.at
        }
        statement_done(lx, t)
    } else {
        return false
    }
    lx.operand = true
    lx.cp.pos++
    return true
}

//! the token `t` and those after it start a declaration in a block, as the RD parser's
//! `declaration_starts` decides it
def private declaration_due(lx : CLrLexer; t : int) : bool {
    var at = t
    while (kind_at(lx, at) == int(CTok.EXTENSION)) {
        at++
    }
    let k = kind_at(lx, at)
    if (k == int(CTok.ATTRIBUTE)) {
        return kind_at(lx, past_attributes(lx, at)) != int(CTok.SEMI) || kind_at(lx, t) == int(CTok.EXTENSION)
    }
    return ((k >= int(CTok.TYPEDEF) && k <= int(CTok.NORETURN)) || k == int(CTok.STATIC_ASSERT)
        || (type_start(lx.cp, at) && !(k == int(CTok.IDENTIFIER) && kind_at(lx, at + 1) == int(CTok.COLON))))
}

//! a statement ended at token `t`: each open selection or iteration statement it ends closes its
//! substatement's scope and its own, an `if` before `else` waits for it, a `do` for its
//! `while (...);` (`#c-lr-statement-scopes`)
[arch(at="ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-scopes")]
def private statement_done(var lx : CLrLexer; t : int) {
    let level = length(lx.nest)
    while (!empty(lx.frames)) {
        let last = length(lx.frames) - 1
        let f = lx.frames[last]
        break if (f.level != level)
        if (f.state == CLrFrameState.BODY || f.state == CLrFrameState.ELSE_BODY) {
            if (f.secondary) {
                c_scope_close(lx.cp)
                lx.cp.depth--
            }
            if (f.kind == int(CTok.DO)) {
                lx.frames[last].state = CLrFrameState.TAIL
                break
            } elif (f.kind == int(CTok.IF) && f.state == CLrFrameState.BODY && kind_at(lx, t + 1) == int(CTok.ELSE)) {
                lx.frames[last].state = CLrFrameState.ELSE_HEAD
                break
            }
        } elif (f.state != CLrFrameState.TAIL) {
            break
        }
        c_scope_close(lx.cp)
        lx.frames |> pop()
    }
}

//! the substatement of the open statement on top starting at token `t` of kind `k`, `prev` the kind
//! before it: its scope opened, as the RD parser's `secondary` opens it - none for an `if` after `else`
def private frame_body(var lx : CLrLexer; t, k, prev : int) {
    return if (empty(lx.frames))
    let last = length(lx.frames) - 1
    let f = lx.frames[last]
    return if (f.level != length(lx.nest))
    let head = f.state == CLrFrameState.HEAD && (f.kind == int(CTok.DO) ? prev == int(CTok.DO) : prev == int(CTok.RPAREN))
    return if (!head && !(f.state == CLrFrameState.ELSE_HEAD && prev == int(CTok.ELSE)))
    lx.frames[last].secondary = head || k != int(CTok.IF)
    lx.frames[last].state = head ? CLrFrameState.BODY : CLrFrameState.ELSE_BODY
    lx.body_at = t
    if (lx.frames[last].secondary) {
        c_scope_open(lx.cp)
        enter_at(lx, t)
    }
}

//! the terminal of token `t` of kind `k` the statement grammar reads beside the expression grammar -
//! an asm statement's qualifier, its fourth `:` under `goto` - and the brackets and slot after it;
//! a `case` label's `:` and a statement's `;` noted (`#c-lr-statement-attributes`)
def private statement_token(var lx : CLrLexer; t, k, prev : int; top : CLrNest; among : bool) : int {
    var kind = k
    if (t == lx.asm_qual_at && (k == int(CTok.VOLATILE) || k == int(CTok.INLINE) || k == int(CTok.GOTO))) {
        kind = int(CLrTok.ASM_QUAL)
        lx.asm_qual_at = t + 1
        lx.asm_goto = lx.asm_goto || k == int(CTok.GOTO)
    } elif (t == lx.asm_qual_at && k == int(CTok.LPAREN)) {
        lx.asm_level = length(lx.nest) + 1
        lx.asm_qual_at = -1
    } elif (k == int(CTok.COLON) && length(lx.nest) == lx.asm_level) {
        lx.asm_colons++
        kind = lx.asm_colons == 4 && lx.asm_goto ? int(CLrTok.LABELS_COLON) : kind
    }
    if (k == int(CTok.COLON) && lx.case_level == length(lx.nest)) {
        lx.label_end = t
        lx.case_level = -1
    }
    after_token(lx, t, k, prev, top)
    if (k == int(CTok.SEMI) && among) {
        statement_done(lx, t)
    }
    return kind
}

//! a statement starts at token `t`, `prev` the kind before it, as the RD parser's `statement` is
//! entered there: the entry's first token, after a statement's `;`, a block brace, `else`, `do`, a
//! label's `:` or attributes, or the `)` of a selection or iteration statement's head
def private statement_begins(lx : CLrLexer; t, prev : int; due : bool) : bool {
    return true if ((t == lx.entry_at && lx.statement) || t == lx.body_at)
    return false if (!due)
    if (prev == int(CTok.RPAREN) && !empty(lx.frames)) {
        let f = lx.frames[length(lx.frames) - 1]
        return true if (f.level == length(lx.nest) && f.state == CLrFrameState.HEAD && f.kind != int(CTok.DO))
    }
    return (prev == int(CTok.SEMI) || prev == int(CTok.ELSE) || prev == int(CTok.DO) || t == lx.label_attr_at
        || ((prev == int(CTok.LBRACE) || prev == int(CTok.RBRACE)) && t - 1 == lx.block_at)
        || (prev == int(CTok.COLON) && t - 1 == lx.label_end))
}

//! the slot of token `t` of kind `k` where the RD parser's statement reads an expression next - a
//! statement's start, a `return`'s value, a `for` clause - as its `c_assignment` enters one level
//! there (`#c-lr-depth`)
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def private statement_slot(var lx : CLrLexer; t, k, prev : int; top : CLrNest; among, due : bool) {
    let ends = k == int(CTok.SEMI) || k == int(CTok.RPAREN)
    if (!empty(lx.frames)) {
        let f = lx.frames[length(lx.frames) - 1]
        if (f.kind == int(CTok.FOR) && f.state == CLrFrameState.HEAD && length(lx.nest) == f.level + 1 && t >= 2
                && (top == CLrNest.CALL || top == CLrNest.PAREN)
                && (prev == int(CTok.SEMI) || (prev == int(CTok.LPAREN) && lx.cp.unit.toks[t - 2].kind == int(CTok.FOR)))) {
            lx.slot = ends ? CLrSlot.NONE : CLrSlot.ASSIGN
            return
        }
    }
    if (prev == int(CTok.RETURN) && t - 1 >= lx.entry_at && among) {
        lx.slot = ends ? CLrSlot.NONE : CLrSlot.ASSIGN
    } elif (statement_begins(lx, t, prev, due)) {
        let keyword = (SCAN_CLASS[k] & SCAN_STATEMENT_WORD) != 0
        let named_label = k == int(CTok.IDENTIFIER) && lx.cp.unit.toks[t + 1].kind == int(CTok.COLON)
        lx.slot = keyword || named_label ? CLrSlot.NONE : CLrSlot.ASSIGN
    }
}

//! the attribute at token `t` read whole into `lx.tok` where a statement starts or after a
//! named label's `:`, as the RD parser's `label_at` and `unlabeled` read them: true when it was one
[arch(at="ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-attributes")]
def private statement_attribute(var lx : CLrLexer; t : int; among, due : bool) : bool {
    return false if (!among)
    let after_label = t == lx.label_attr_at
    return false if (!after_label && t != lx.stmt_attr_at && !due)
    let n = read_attribute(lx.cp)
    if (lx.cp.failed) {
        lx.failed = true
        lx.err = lx.cp.err
        return true
    }
    if (after_label) {
        lx.label_attr_at = lx.cp.pos
    } else {
        lx.stmt_attr_at = lx.cp.pos
    }
    lx.operand = true
    let tk & = unsafe(lx.cp.unit.toks[t])
    lx.tok = CLrToken(kind = int(after_label ? CLrTok.LABEL_ATTRIBUTE : CLrTok.ATTRIBUTE), line = tk.line, col = tk.col, index = t, node = n)
    return true
}

//! The asm statement's or asm operand's string literals `s` (first token, count, prefix): their
//! STRING node, or -1 with the RD parser's `asm_literal` error set at the token after them.
def c_lr_asm_literal(var cp : CParser; s : int3) : int {
    let prefix = c_lr_asm_prefix(cp, s.x, s.y)
    if (prefix != 0) {
        c_lr_fail(cp, s.x + s.y, "cannot use {prefix == 4 ? "wide" : "unicode"} string literal in 'asm'")
        return -1
    }
    return c_lr_ends(cp, c_lr_node(cp, CNode.STRING, s.x, 0, s.x, s.y), s.x + s.y - 1)
}

//! The asm statement head `h` (`asm` token, qualifier flags, first `goto` token) with the qualifier
//! at token `t` added; flags -1 with the RD parser's error set at a qualifier written twice. The
//! first `goto` holds the refusal of `asm goto` for the unit's end, as the RD parser's `refuse_later`.
def c_lr_asm_qualifier(var cp : CParser; h : int3; t : int) : int3 {
    let k = cp.unit.toks[t].kind
    let bit = k == int(CTok.VOLATILE) ? 1 : k == int(CTok.INLINE) ? 2 : 4
    if (bit == 4 && h.z < 0 && empty(cp.refusal)) {
        cp.refusal = "{c_where(cp.unit, t)}: asm goto is not parsed"
    }
    if ((h.y & bit) != 0) {
        cp.pos = t
        c_lr_fail(cp, t, "duplicate asm qualifier '{bit == 1 ? "volatile" : bit == 2 ? "inline" : "goto"}'")
        return int3(h.x, -1, h.z)
    }
    return int3(h.x, h.y | bit, bit == 4 && h.z < 0 ? t : h.z)
}

//! The asm statement `n` with `goto` token `goto_at` (-1 none) given its sections `tail` (outputs,
//! inputs, clobbers, the section count, 4 with `asm goto`'s labels); false with the RD parser's error
//! set at `close` where `asm goto`'s labels are missing.
def c_lr_asm_sections(var cp : CParser; n, goto_at : int; tail : int4; close : int) : bool {
    cp.ast.nodes[n].b = tail.x
    cp.ast.nodes[n].c = tail.y
    cp.ast.nodes[n].d = tail.z
    if (goto_at >= 0 && tail.w > 0 && tail.w < 3) {
        cp.pos = close
        cp_fail(cp, "':'")
        return false
    } elif (goto_at >= 0 && tail.w == 3) {
        cp.pos = close
        cp_fail(cp, "':'")
        return false
    }
    return true
}

//! the declaration bracket of a block item or a `for`'s first clause pushed at token `t`, and the
//! `DECL_START` handed before it
[arch(at="ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-conflicts")]
def private declaration_item(var lx : CLrLexer; t : int; for_init : bool) : bool {
    lx.nest |> push(CLrBracket(kind = CLrNest.DECL, part = CLrItem.START, at = t, for_init = for_init))
    lx.slot = CLrSlot.NONE
    lx.operand = false
    lx.decl_index = 0
    lx.idlist_at = -1
    lx.decl_floor = t
    let tk = lx.cp.unit.toks[t]
    lx.tok = CLrToken(kind = int(CLrTok.DECL_START), line = tk.line, col = tk.col, index = t, node = -1)
    return true
}

//! the token before token `t` as the statement grammar reads it: the one before the pragma
//! annotations passed there
def private prev_index(lx : CLrLexer; t : int) : int => t == lx.pass_end ? lx.pass_prev : t - 1

//! the kind of `prev_index`'s token, `EOF` before the first
def private prev_kind(lx : CLrLexer; t : int) : int {
    let at = prev_index(lx, t)
    return at >= 0 ? kind_at(lx, at) : int(CTok.EOF)
}

//! the annotation token `t` is, `none` for any other token
def private annot_at(lx : CLrLexer; t : int) : CAnnot => kind_at(lx, t) == int(CTok.UNKNOWN) ? lx.cp.unit.toks[min(t, lx.cp.last)].annot : CAnnot.none

//! clang's error at the floating-point pragma's annotation token `t` at a place it cannot stand, as
//! the RD parser's `misplaced_pragma` words it
def private misplaced_pragma(cp : CParser; t : int) : string {
    let entry = cp.unit.toks[t].annot_pragma
    let text = cp.unit.pp.pragmas[entry].text
    let rest = slice(text, find(text, " ") + 1)
    let word = find(rest, " ") < 0 ? rest : slice(rest, 0, find(rest, " "))
    let head = cp.unit.pp.pragmas[entry].head
    let name = head == "float_control" ? head : head != "STDC" ? "clang fp" : word == "FP_CONTRACT" ? "fp_contract" : "STDC {word}"
    return "'#pragma {name}' can only appear at file scope or at the start of a compound statement"
}

// whether options `o` are precise (clang's `isPreciseFPEnabled`), as the RD parser's `fp_precise`
def private fp_precise(o : CFpOptions) : bool => !o.reassociate && !o.no_signed_zeros && !o.reciprocal && !o.approx_func

// `float_control(precise, on|off)` into `o`, as the RD parser's `set_fp_precise`
def private set_fp_precise(var o : CFpOptions; on : bool) {
    o.reassociate = !on
    o.reciprocal = !on
    o.no_signed_zeros = !on
    o.no_nans = !on
    o.no_infs = !on
    o.approx_func = !on
    o.contract = on ? PpFpContract.on : PpFpContract.fast
}

// `#pragma float_control` at a compound statement's start acted on, as the RD parser's
// `float_control_act` acts away from file scope: clang's error text, "" when it is taken
def private float_control_act(var cp : CParser; fp : PpFpPragma; file : bool = false) : string {
    let push = fp.control == PpFloatControl.push || fp.control_push
    if ((push || fp.control == PpFloatControl.pop) && !file) {
        return "'#pragma float_control push/pop' can only appear at file or namespace scope or within a language linkage specification"
    } elif (fp.control == PpFloatControl.precise && !fp.control_on && c_fp_exceptions(cp.fp) == PpFpExceptions.strict) {
        return "'#pragma float_control(precise, off)' is illegal when except is enabled"
    } elif (fp.control == PpFloatControl.precise && !fp.control_on && cp.fp.fenv_access) {
        return "'#pragma float_control(precise, off)' is illegal when fenv_access is enabled"
    } elif (fp.control == PpFloatControl.except && fp.control_on && !fp_precise(cp.fp)) {
        return "'#pragma float_control(except, on)' is illegal when precise is disabled"
    }
    if (push) {
        cp.fp_pushed |> push(cp.fp)
    }
    if (fp.control == PpFloatControl.precise) {
        set_fp_precise(cp.fp, fp.control_on)
    } elif (fp.control == PpFloatControl.except) {
        cp.fp.exceptions = fp.control_on ? PpFpExceptions.strict : PpFpExceptions.ignore
    } elif (fp.control == PpFloatControl.pop && !empty(cp.fp_pushed)) {
        cp.fp = cp.fp_pushed[length(cp.fp_pushed) - 1]
        cp.fp_pushed |> pop()
    }
    return ""
}

// a `#pragma STDC` switch or `FENV_ROUND` acted on, as the RD parser's `stdc_act`: clang's error
// text, "" when it is taken
def private stdc_act(var cp : CParser; fp : PpFpPragma) : string {
    return "'#pragma STDC FENV_ACCESS ON' is illegal when precise is disabled" if (fp.fenv_access == PpFpSwitch.on && !fp_precise(cp.fp))
    if (fp.contract != PpFpContract.unset) {
        cp.fp.contract = fp.contract
    }
    if (fp.fenv_access != PpFpSwitch.unset) {
        cp.fp.fenv_access = fp.fenv_access == PpFpSwitch.on
    }
    if (fp.cx_limited_range != PpFpSwitch.unset) {
        cp.fp.cx_limited_range = fp.cx_limited_range == PpFpSwitch.on
    }
    if (fp.round != PpFpRound.unset) {
        cp.fp.round = fp.round
    }
    return ""
}

// a `#pragma clang fp` acted on, as the RD parser's `clang_fp_act`: clang's error text, "" when it
// is taken
def private clang_fp_act(var cp : CParser; fp : PpFpPragma) : string {
    if (cp.fp_eval_set && (fp.reassociate == PpFpSwitch.on || fp.reciprocal == PpFpSwitch.on)) {
        return "'#pragma clang fp eval_method' cannot be used with '#pragma clang fp {fp.reassociate == PpFpSwitch.on ? "reassociate" : "reciprocal"}'"
    }
    if (fp.reassociate != PpFpSwitch.unset) {
        cp.fp.reassociate = fp.reassociate == PpFpSwitch.on
    }
    if (fp.reciprocal != PpFpSwitch.unset) {
        cp.fp.reciprocal = fp.reciprocal == PpFpSwitch.on
    }
    if (fp.contract != PpFpContract.unset) {
        cp.fp.contract = fp.contract
    }
    if (fp.exceptions != PpFpExceptions.unset) {
        cp.fp.exceptions = fp.exceptions
    }
    if (fp.eval_method != PpFpEval.unset) {
        cp.fp.eval_method = fp.eval_method
        cp.fp_eval_set = true
    }
    return ""
}

//! The run of pragma annotations at a compound statement's start `t` passed and its floating-point
//! ones acted on, as the RD parser's `compound` passes them (`pass_pragmas` and `fp_act`), then the
//! options in force kept for the block's `{` `brace` (`fp_mark`); true when the lexer stopped at
//! clang's error.
[arch(at="ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-pragmas")]
def private compound_pragmas(var lx : CLrLexer; t, brace : int) : bool {
    var at = t
    var err = ""
    while (annot_at(lx, at) == CAnnot.pack || annot_at(lx, at) == CAnnot.fp || annot_at(lx, at) == CAnnot.align || annot_at(lx, at) == CAnnot.ms_struct) {
        if (annot_at(lx, at) == CAnnot.fp) {
            let entry = lx.cp.unit.toks[at].annot_pragma
            let fp = lx.cp.unit.pp.pragmas[entry].fp
            lx.cp.fp_state = -1
            err = (fp.control != PpFloatControl.none ? float_control_act(lx.cp, fp)
                : lx.cp.unit.pp.pragmas[entry].head == "STDC" ? stdc_act(lx.cp, fp) : clang_fp_act(lx.cp, fp))
            break if (!empty(err))
        }
        at++
    }
    if (lx.cp.fp_state < 0) {
        lx.cp.fp_states |> push(lx.cp.fp)
        lx.cp.fp_state = length(lx.cp.fp_states) - 1
    }
    if (lx.cp.fp_state != 0) {
        lx.cp.fp_at[brace] = lx.cp.fp_state
    }
    if (!empty(err)) {
        stop_at(lx, at, err, false)
        return true
    } elif (at != t) {
        lx.pass_label = false
        lx.pass_prev = t - 1
        lx.pass_end = at
        lx.cp.pos = at
    }
    return false
}

// clang's error `what` at column `col` of the line of annotation token `t`, as the RD parser's
// `stop_at_hint` raises it
def private hint_stop(var lx : CLrLexer; t, col : int; what : string) {
    if (!lx.cp.failed) {
        c_lr_failure(lx.cp, t, "{c_hint_place(lx.cp, t, col)}: {what}")
    }
    lx.cp.pos = lx.cp.last
    lx.failed = true
    lx.err = lx.cp.err
}

//! The loop hints at token `first`, a statement's place, read as the RD parser's `loop_hints` reads
//! them: each hint's operand error, each count read by the LR constant-expression entry to the
//! hint's end (`hint_values`), `expected statement` before a `}`, the loop that must follow, and the
//! options' check kept for the loop (`hinted_loops`, `hint_conflicts`); false when the lexer stopped.
[arch(at="ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-pragmas")]
def private loop_hints(var lx : CLrLexer; first : int) : bool {
    lx.cp.pos = first
    var counted = false
    while (annot_at(lx, lx.cp.pos) == CAnnot.loop) {
        let entry = lx.cp.unit.toks[lx.cp.pos].annot_pragma
        if (!empty(lx.cp.unit.pp.pragmas[entry].hint_error)) {
            hint_stop(lx, lx.cp.pos, lx.cp.unit.pp.pragmas[entry].hint_error_col, lx.cp.unit.pp.pragmas[entry].hint_error)
            return false
        }
        lx.cp.pos++
        let from = lx.cp.unit.pp.pragmas[entry].hint_first
        for (j in range(from, from + lx.cp.unit.pp.pragmas[entry].hint_count)) {
            continue if (lx.cp.unit.pp.loop_options[j].expr_first < 0)
            let n = invoke(c_lr_constant_at, lx.cp)
            if (lx.cp.failed) {
                lx.failed = true
                lx.err = lx.cp.err
                return false
            }
            while (annot_at(lx, lx.cp.pos) != CAnnot.hint_end && kind_at(lx, lx.cp.pos) != int(CTok.EOF)) {
                lx.cp.pos++
            }
            if (kind_at(lx, lx.cp.pos) == int(CTok.EOF)) {
                fail_at(lx, lx.cp.pos, "the end of a loop hint's count", "")
                return false
            }
            lx.cp.pos++
            lx.cp.hint_values[j] = n
            counted = true
        }
    }
    let last = lx.cp.pos
    let k = kind_at(lx, last)
    if (k == int(CTok.RBRACE)) {
        stop_at(lx, last, "expected statement", false)
        return false
    } elif (k != int(CTok.FOR) && k != int(CTok.WHILE) && k != int(CTok.DO)) {
        stop_at(lx, last, "expected a for, while, or do-while loop to follow '#pragma {lx.cp.unit.pp.pragmas[lx.cp.unit.toks[first].annot_pragma].hint}'", false)
        return false
    } elif (counted) {
        lx.cp.hinted_loops[last] = int2(first, last)
        return true
    }
    var opts : array<CLoopHintOption>
    opts |> reserve(last - first)
    for (t in range(first, last)) {
        continue if (annot_at(lx, t) != CAnnot.loop)
        let entry = lx.cp.unit.toks[t].annot_pragma
        let from = lx.cp.unit.pp.pragmas[entry].hint_first
        for (j in range(from, from + lx.cp.unit.pp.pragmas[entry].hint_count)) {
            opts |> push(CLoopHintOption(annot = t, option = lx.cp.unit.pp.loop_options[j]))
        }
    }
    let conflict = c_loop_hint_conflict(opts)
    if (!empty(conflict.text)) {
        lx.cp.hint_conflicts[last] = conflict
    }
    return true
}

//! Loop `n` read from its keyword `k`: false at the error its hints' options make, raised once the
//! loop is read as the RD parser's `loop_checked` raises it, the cursor after the loop.
[arch(at="ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-pragmas")]
def c_lr_loop_checked(var lx : CLrLexer; k : int) : bool {
    return true if (lx.cp.failed || lx.cp.prefix || !key_exists(lx.cp.hint_conflicts, k))
    let conflict = lx.cp.hint_conflicts?[k] ?? (annot = 0, col = 0, text = "")
    let pos = lx.cp.pos
    let top = length(lx.cp.items) - 1
    if (top >= 0 && lx.cp.items[top] == k) {
        lx.cp.items[top] = pos
    }
    c_lr_failure(lx.cp, conflict.annot, "{c_hint_place(lx.cp, conflict.annot, conflict.col)}: {conflict.text}")
    lx.cp.cut = int2(lx.cp.cut.x, pos)
    return false
}

//! The pragma annotations at token `t`, a statement's place, passed as the RD parser's
//! `statement_pragmas` passes them (`#c-lr-statement-pragmas`): a pack's, an `align=` one's and an
//! `ms_struct` one's passed, the cursor after them; a floating-point one past a compound statement's
//! first item refused with clang's text. True when the lexer stopped.
[arch(at="ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-pragmas")]
def private statement_pragmas(var lx : CLrLexer; t, prev, prev_i : int; due : bool) : bool {
    return false if (lx.cp.unit.toks[t].kind != int(CTok.UNKNOWN) || !due)
    var at = t
    while (annot_at(lx, at) == CAnnot.pack || annot_at(lx, at) == CAnnot.align || annot_at(lx, at) == CAnnot.ms_struct) {
        at++
    }
    if (annot_at(lx, at) == CAnnot.loop) {
        return true if (!loop_hints(lx, at))
        at = lx.cp.pos
    } elif (annot_at(lx, at) == CAnnot.fp && !(prev == int(CTok.LBRACE) && prev_i == lx.block_at)) {
        stop_at(lx, at, misplaced_pragma(lx.cp, at), false)
        return true
    }
    return false if (at == t)
    lx.pass_label = (prev == int(CTok.COLON) && prev_i == lx.label_end) || t == lx.label_attr_at || (t == lx.pass_end && lx.pass_label)
    lx.pass_prev = prev_i
    lx.pass_end = at
    if (t == lx.entry_at) {
        lx.entry_at = at
    }
    lx.cp.pos = at
    return false
}

//! At token `t` of kind `k` where a statement starts: the label run's block-item state, the
//! substatement's scope, a selection or iteration statement's scope and frame opened; a block item's
//! declaration, or the end of a label run before `}`, handed as a virtual token (true)
[arch(at="ARCHITECTURE_GRAMMAR_STMTS.md#c-lr-statement-scopes")]
def private statement_start(var lx : CLrLexer; t, k, prev, prev_i : int; due : bool) : bool {
    if (!empty(lx.frames)) {
        let f = lx.frames[length(lx.frames) - 1]
        if (f.kind == int(CTok.FOR) && f.state == CLrFrameState.HEAD && prev == int(CTok.LPAREN) && t >= 2 && lx.cp.unit.toks[t - 2].kind == int(CTok.FOR)
                && length(lx.nest) == f.level + 1 && declaration_due(lx, t)) {
            return declaration_item(lx, t, true)
        }
    }
    return false if (!due)
    let after_label = (prev == int(CTok.COLON) && prev_i == lx.label_end) || t == lx.label_attr_at || (t == lx.pass_end && lx.pass_label)
    return false if (t == lx.label_attr_at && k == int(CTok.ATTRIBUTE))
    if (!after_label) {
        lx.chain_item = !empty(lx.nest) && (prev == int(CTok.LBRACE) || prev == int(CTok.SEMI) || prev == int(CTok.RBRACE))
    }
    frame_body(lx, t, k, prev)
    return true if (lx.failed)
    let tail = !empty(lx.frames) && lx.frames[length(lx.frames) - 1].state == CLrFrameState.TAIL && lx.frames[length(lx.frames) - 1].level == length(lx.nest)
    if (k == int(CTok.IF) || k == int(CTok.SWITCH) || (k == int(CTok.WHILE) && !tail) || k == int(CTok.FOR) || k == int(CTok.DO)) {
        c_scope_open(lx.cp)
        lx.frames |> push(CLrFrame(kind = k, state = CLrFrameState.HEAD, level = length(lx.nest)))
    } elif (k == int(CTok.CASE)) {
        lx.case_level = length(lx.nest)
    } elif (k == int(CTok.DEFAULT) && lx.cp.unit.toks[t + 1].kind == int(CTok.COLON)) {
        lx.label_end = t + 1
    } elif (k == int(CTok.IDENTIFIER) && lx.cp.unit.toks[t + 1].kind == int(CTok.COLON)) {
        lx.label_end = t + 1
        lx.label_attr_at = t + 2
    } elif (k == int(CTok.ASM)) {
        lx.asm_qual_at = t + 1
        lx.asm_level = -1
        lx.asm_colons = 0
        lx.asm_goto = false
    }
    if (lx.chain_item && after_label && k == int(CTok.RBRACE) && t == lx.pass_end) {
        stop_at(lx, t, "expected statement", false)
        return true
    } elif (lx.chain_item && after_label && k == int(CTok.RBRACE) && lx.item_end != t) {
        lx.item_end = t
        let tk & = unsafe(lx.cp.unit.toks[t])
        lx.tok = CLrToken(kind = int(CLrTok.ITEM_END), line = tk.line, col = tk.col, index = t, node = -1)
        return true
    }
    return lx.chain_item && k != int(CTok.RBRACE) && declaration_due(lx, t) && declaration_item(lx, t, false)
}

//! an enumerator or a parameter declaration is due at token `t`, the first of its list, where the RD
//! parser's loop wants one and a prefix's end closes nothing (`#c-lr-prefix`)
def private item_due(lx : CLrLexer; t : int) : bool {
    let prev = t > 0 ? lx.cp.unit.toks[t - 1].kind : int(CTok.EOF)
    let top = top_nest(lx)
    return ((top == CLrNest.ENUM_BODY && (prev == int(CTok.COMMA) || prev == int(CTok.LBRACE)))
        || (top == CLrNest.PARAMS && prev == int(CTok.LPAREN) && lx.nest[length(lx.nest) - 1].at == t))
}

//! the entry's lead terminal at token `t`, or under a prefix its end held in `tok`
//! (`#c-lr-prefix`), or the end of input after an old-style name the RD parser refuses first: true
//! when `t` was one, `more` whether it is a token the driver reads
def private lead_or_end(var lx : CLrLexer; t : int; var more : bool&) : bool {
    let tk = lx.cp.unit.toks[t]
    if (lx.lead != 0) {
        lx.tok = CLrToken(kind = lx.lead, line = tk.line, col = tk.col, index = t, node = -1)
        lx.lead = 0
        more = true
        return true
    }
    if (tk.kind != int(CTok.EOF) || !lx.cp.prefix || item_due(lx, t)) {
        lx.unary_end = false
        return false
    }
    let top = length(lx.nest) - 1
    if (top >= 0 && lx.nest[top].kind == CLrNest.DECL && lx.nest[top].part == CLrItem.START && lx.nest[top].specs) {
        specs_end(lx, t, tk.kind, true)
    } elif (top > 0) {
        untyped_at_end(lx, t, tk.kind)
    }
    lx.tok = CLrToken(kind = tk.kind, line = tk.line, col = tk.col, index = t, node = -1)
    lx.at_end = true
    more = false
    return true
}

//! a prefix's end at token `t` of kind `k` inside a specifier's parentheses - `_Alignas(`, `typeof(`
//! - of a declaration, parameter or type name whose specifiers hold no type specifier: the end closes
//! the parentheses and the specifiers end there, refused as the RD parser's `specifiers` refuses them
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def private untyped_at_end(var lx : CLrLexer; t, k : int) {
    var at = length(lx.nest) - 2
    while (at >= 0 && lx.nest[at].kind != CLrNest.DECL && lx.nest[at].kind != CLrNest.PARAMS && lx.nest[at].kind != CLrNest.TYPE) {
        at--
    }
    return if (at < 0 || lx.nest[at].part != CLrItem.START || !lx.nest[at].specs || list_typed(lx, at, t))
    lx.nest |> resize(at + 1)
    specs_end(lx, t, k, lx.nest[at].kind == CLrNest.DECL)
}

//! a type name's bracket opened at its first token `t` and that token taken, `parens` when a `)`
//! closes it; false past an error
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-types")]
def private type_open(var lx : CLrLexer; t : int; parens : bool) : bool {
    lx.nest |> push(CLrBracket(kind = CLrNest.TYPE, part = CLrItem.START, at = t, unnamed = true, parens = parens))
    var stopped = false
    return enter_at(lx, t) && decl_scan(lx, t, stopped) && !stopped
}

//! the pragma annotations at token `t` passed where a compound statement or a statement starts
//! (`#c-lr-statement-pragmas`): 1 when the cursor moved past some, 0 for none, -1 when the lexer stopped
def private scan_pragmas(var lx : CLrLexer; t, prev, prev_i : int; due : bool) : int {
    if (lx.fp_due >= 0) {
        let brace = lx.fp_due
        lx.fp_due = -1
        return -1 if (compound_pragmas(lx, t, brace))
        return 1 if (lx.cp.pos != t)
    }
    return -1 if (statement_pragmas(lx, t, prev, prev_i, due))
    return lx.cp.pos != t ? 1 : 0
}

// the item start of the block whose `}` the scan before took dropped from `items`: the grammar
// shifted that `}`, so an error from here on is past the block (`#c-lr-statement-scopes`)
def private item_closed(var lx : CLrLexer) {
    if (lx.item_due && !empty(lx.cp.items)) {
        lx.cp.items |> pop()
    }
    lx.item_due = false
}

//! The next token for the driver: the entry's lead terminal first; a typedef name by the table now,
//! a type name's bracket opened where the brackets ask for one, the compound statement a statement
//! expression's block read by the statement grammar; the levels the RD parser enters at the token
//! counted first; false at the end of input, past the nesting bound, when a read-whole construct
//! (an attribute) failed, its error the RD parser's, or once an action's node passed the expression
//! depth (`c_expr_too_deep`).
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-lexer")]
def c_lr_scan(var lx : CLrLexer) : bool {  // nolint:STYLE037,STYLE038 - one chain per token whose facts each step hands on; a split is a call per token on the parse's hottest path
    while (true) {
        if (lx.cp.failed) {
            lx.cp.pos = lx.cp.last
            lx.failed = true
            lx.err = lx.cp.err
            return false
        }
        if (lx.item_due) {
            item_closed(lx)
        }
        var depth = length(lx.nest)
        var top = depth == 0 ? CLrNest.PAREN : lx.nest[depth - 1].kind
        if (lx.cp.unit.toks[lx.cp.pos].kind == int(CTok.UNKNOWN) && depth > 0
                && (top == CLrNest.MEMBERS || ((top == CLrNest.DECL || top == CLrNest.PARAMS || top == CLrNest.TYPE) && lx.nest[depth - 1].part == CLrItem.START))) {
            pass_packs(lx)
        }
        let t = lx.cp.pos
        let tk & = unsafe(lx.cp.unit.toks[t])
        if (tk.file + 1 != lx.file_seen) {
            lx.file_seen = tk.file + 1
            lx.file = c_file_name(lx.cp.unit, tk.file)
        }
        lx.line = tk.line
        lx.col = tk.col
        let k = tk.kind
        if (lx.lead != 0 || k == int(CTok.EOF)) {
            var more = false
            return more if (lead_or_end(lx, t, more))
        } else {
            lx.unary_end = false
        }
        let prev_i = t == lx.pass_end ? lx.pass_prev : t - 1
        let prev = prev_i >= 0 ? lx.cp.unit.toks[prev_i].kind : int(CTok.EOF)
        var among = depth == 0 ? lx.statement : top == CLrNest.BLOCK
        var due = among && statement_due(lx, t, prev, prev_i)
        if (lx.cp.body_at >= 0 && depth > 0 && top == CLrNest.BLOCK) {
            body_item(lx, t, prev, due)
        }
        if (lx.fp_due >= 0 || k == int(CTok.UNKNOWN)) {
            let passed = scan_pragmas(lx, t, prev, prev_i, due)
            return false if (passed < 0)
            continue if (passed > 0)
        }
        if ((due || (prev == int(CTok.LPAREN) && !empty(lx.frames))) && statement_start(lx, t, k, prev, prev_i, due)) {
            return !lx.failed
        }
        var stopped = false
        if (lx.kr_f >= 0 && empty(lx.nest) && k == int(CTok.LBRACE)) {
            due_token(lx, t, k, stopped)
            return true
        } elif (lx.kr_f >= 0 && empty(lx.nest) && k != int(CTok.EOF) && k != int(CTok.ATTRIBUTE)) {
            lx.kr_at = t
            due_token(lx, t, old_style_taken(lx, t, k) ? -2 : old_style_refused(lx, t, k), stopped)
            return !stopped
        } elif (lx.kr_f >= 0 && empty(lx.nest) && k == int(CTok.ATTRIBUTE)) {
            old_style_bracket(lx, t)
        } elif (lx.kr_f >= 0 && empty(lx.nest)) {
            lx.kr_at = t
        } elif (lx.kr_f < 0 && lx.idlist_at >= 0 && old_style_due(lx, t, k)) {
            lx.kr_at = t
            if (k != int(CTok.EOF)) {
                due_token(lx, t, old_style_taken(lx, t, k) ? -2 : old_style_refused(lx, t, k), stopped)
                return !stopped
            }
        }
        depth = length(lx.nest)
        if (depth > 0 && NEST_GROUP[int(lx.nest[depth - 1].kind)] == NEST_DECLARATION) {
            return !stopped if (decl_scan(lx, t, stopped))
        }
        if (lx.type_entry) {
            lx.type_entry = false
            return type_open(lx, t, lx.in_parens)
        }
        depth = length(lx.nest)
        if (depth > 0 && lx.nest[depth - 1].kind == CLrNest.ARRAY && lx.nest[depth - 1].part == CLrItem.START && type_scan(lx, t, stopped)) {
            return !stopped
        }
        if (k == int(CTok.EOF)) {
            lx.at_end = true
            return false
        }
        top = depth == 0 ? CLrNest.PAREN : lx.nest[depth - 1].kind
        among = depth == 0 ? lx.statement : top == CLrNest.BLOCK
        due = among && statement_due(lx, t, prev, prev_i)
        if (lx.slot == CLrSlot.ITEM && top == CLrNest.INIT) {
            let count = embed_count(lx.cp, t)
            return embed_token(lx, t, count) if (count > 0)
        }
        if (among || !empty(lx.frames)) {
            statement_slot(lx, t, k, prev, top, among, due)
        }
        let levels = levels_at(lx, t, k, prev)
        lx.cp.depth += levels
        if (levels > 0 && lx.cp.depth > C_MAX_DEPTH) {
            refuse_depth(lx, t)
            return false
        }
        var kind = k
        if (depth > 0 && ((prev == int(CTok.LPAREN) && (top == CLrNest.CAST || top == CLrNest.SIZE_TYPE || top == CLrNest.OFFSETOF || top == CLrNest.TYPES))
                || (prev == int(CTok.COMMA) && (top == CLrNest.VA_ARG || top == CLrNest.TYPES))) && type_start(lx.cp, t)) {
            return type_open(lx, t, top == CLrNest.CAST || top == CLrNest.SIZE_TYPE)
        } elif (k == int(CTok.ALIGNAS) && prev == int(CTok.LPAREN) && depth > 0 && top == CLrNest.PAREN) {
            stop_at(lx, t, "expected expression", false)
            return false
        } elif ((k == int(CTok.LBRACE) || k == int(CTok.RBRACE)) && block_brace(lx, t, k, prev, top, due)) {
            pass
        } elif (k == int(CTok.ATTRIBUTE) && top == CLrNest.ENUM_BODY) {
            return enum_attribute(lx, t)
        } elif (k == int(CTok.ATTRIBUTE) && statement_attribute(lx, t, among, due)) {
            return !lx.failed
        } else {
            kind = statement_token(lx, t, k, prev, top, among)
            if (k == int(CTok.IDENTIFIER) && due && lx.cp.unit.toks[t + 1].kind == int(CTok.COLON)) {
                kind = int(CLrTok.LABEL_NAME)
            } elif (k == int(CTok.IDENTIFIER) && !(top == CLrNest.ENUM_BODY && (prev == int(CTok.COMMA) || prev == int(CTok.LBRACE)))) {
                kind = c_lr_word(lx, t)
            }
            lx.cp.pos++
        }
        if (lx.cp.failed) {
            lx.failed = true
            lx.err = lx.cp.err
            return false
        }
        let n = length(lx.nest)
        let casts = kind == int(CTok.LPAREN) && n > 0 && lx.nest[n - 1].kind == CLrNest.CAST ? 1 : 0
        lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = -1, casts = casts)
        return true
    }
}

//! `n` returned, `levels` nesting levels left (`#c-lr-depth`)
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-depth")]
def c_lr_leave(var cp : CParser; n : int; levels : int = 1) : int {
    cp.depth -= levels
    return n
}

def private node_ends() : array<int> {
    var ends : array<int>
    ends |> reserve(length(NODE_FORMS))
    for (i in range(length(NODE_FORMS))) {
        var bits = c_node_has_last(unsafe(reinterpret<CNode>(i))) ? NODE_HAS_LAST : 0
        peek_data(NODE_FORMS[i]._1) $(roles) {
            for (f in range(1, 4)) {
                bits |= int(roles[f]) == 'n' ? 1 << f : 0
            }
        }
        ends |> push(bits)
    }
    return <- ends
}

//! The bit of `NODE_ENDS` a kind whose nodes carry `last` (`c_node_has_last`) sets.
let NODE_HAS_LAST = 1

//! Per node kind, `NODE_HAS_LAST` and the bits `1 << 1`, `1 << 2`, `1 << 3` of its fields `a`, `b`,
//! `c` that `NODE_FORMS` makes nodes.
let NODE_ENDS <- node_ends()

//! A new node of `kind` at token `tok` with its fields, ending where the later of `tok` and its
//! node fields' ends.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-grammar-charters")]
def c_lr_node(var cp : CParser; kind : CNode; tok : int; op : int = 0; a : int = -1; b : int = -1; c : int = -1) : int {
    let m = NODE_ENDS[int(kind)]
    var last = -1
    if ((m & NODE_HAS_LAST) != 0) {
        last = tok
        if ((m & (1 << 1)) != 0 && a >= 0) {
            last = max(last, cp.ast.nodes[a].last)
        }
        if ((m & (1 << 2)) != 0 && b >= 0) {
            last = max(last, cp.ast.nodes[b].last)
        }
        if ((m & (1 << 3)) != 0 && c >= 0) {
            last = max(last, cp.ast.nodes[c].last)
        }
    }
    let depth = c_expr_depth(cp.ast, kind, a, b, c)
    if (depth > C_MAX_EXPR_DEPTH) {
        c_expr_too_deep(cp, kind, tok, c)
    }
    cp.ast.nodes |> push(unsafe(CNodeRec(uninitialized kind = kind, op = op, a = a, b = b, c = c, d = -1, next = -1, tok = tok, last = last, depth = depth)))  // nolint:STYLE024 - the uninitialized form needs unsafe (error 31031); the rule does not see it
    return length(cp.ast.nodes) - 1
}

//! Node `n` returned ending at token `last` (`CNodeRec.last`), where the token that ends it is
//! none of the nodes under it.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-ends")]
def c_lr_ends(var cp : CParser; n, last : int) : int {
    cp.ast.nodes[n].last = c_node_has_last(cp.ast.nodes[n].kind) ? last : -1
    return n
}

//! The token node `n` starts at: for the open operand list a prefix's end cut (`END_OPERAND`), its
//! first operand's, as the RD parser's constructs over it record their own first token.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def c_lr_start(cp : CParser; n : int) : int {
    let rec = cp.ast.nodes[n]
    let cut = rec.kind == CNode.CALL && rec.a >= 0 && cp.unit.toks[rec.tok].kind == int(CTok.EOF) && key_exists(cp.open_nodes, n)
    return cut ? c_lr_start(cp, rec.a) : rec.tok
}

//! `list` (first, last node) with node `n` appended.
def c_lr_append(var cp : CParser; list : int2; n : int) : int2 {
    var l = unsafe(CList(uninitialized head = list.x, tail = list.y))  // nolint:STYLE024 - the uninitialized form needs unsafe (error 31031); the rule does not see it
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

//! the count of numbers of the `#embed` byte list token `t` starts, as the RD parser's `embed_item`
//! counts it; 0 for any other token
[arch(at="ARCHITECTURE_INITS.md#c-inits-embed")]
def private embed_count(cp : CParser; t : int) : int {
    let first = cp.unit.toks[t]
    return 0 if (first.kind != int(CTok.INT_CONSTANT) || first.spelled != PpSpelled.source)
    for (run in cp.unit.pp.embed_runs) {
        if (run.buffer == first.buffer && run.first == first.at) {
            var at = t
            var count = 1
            while (at < cp.last && cp.unit.toks[at].buffer == run.buffer && cp.unit.toks[at].at + cp.unit.toks[at].len < run.stop) {
                at++
                count += cp.unit.toks[at].kind == int(CTok.INT_CONSTANT) ? 1 : 0
            }
            return count
        }
    }
    return 0
}

//! The `#embed` byte list of `count` numbers at token `t`, an initializer list's item, read whole into
//! one `EMBED` terminal: the RD parser's `embed_items` - an item per number, the first marked with the
//! count - in no nesting level; a token after it other than `,` or `}` is clang's `expected '}'`.
[arch(at="ARCHITECTURE_INITS.md#c-inits-embed")]
def private embed_token(var lx : CLrLexer; t, count : int) : bool {
    lx.slot = CLrSlot.NONE
    lx.nest[length(lx.nest) - 1].part = CLrItem.VALUE
    lx.operand = false
    var items = CList()
    var at = t
    for (k in range(count)) {
        if (k > 0) {
            at++
        }
        let value = c_lr_node(lx.cp, CNode.INT, at, count == 1 ? 1 : 0, at)
        c_append(lx.cp.ast, items, c_lr_node(lx.cp, CNode.INIT_ITEM, at, k == 0 ? count : 0, -1, value))
        at++
    }
    let k = kind_at(lx, at)
    if (k != int(CTok.COMMA) && k != int(CTok.RBRACE)) {
        lx.cp.pos = at
        stop_at(lx, at, "expected '\}'", false)
        return false
    }
    let tk = lx.cp.unit.toks[t]
    lx.cp.pos = at
    lx.tok = CLrToken(kind = int(CLrTok.EMBED), line = tk.line, col = tk.col, index = t, node = items.head)
    return true
}

//! The `pack` pragma annotations at the cursor passed by where the top bracket reads specifiers, as
//! the RD parser's `specifiers` passes them before each specifier (`pass_pragmas` with no other
//! kind taken there); the bracket marks that it passed one. Between a record's member
//! declarations `pack` and `align=` ones are passed, as `member_declarations` passes them.
[arch(at="ARCHITECTURE_PP_PRAGMAS.md#pp-pragma-annotations")]
def private pass_packs(var lx : CLrLexer) {
    let last = length(lx.nest) - 1
    let top = lx.nest[last]
    if (top.kind == CLrNest.MEMBERS) {
        while (lx.cp.pos < lx.cp.last && lx.cp.unit.toks[lx.cp.pos].kind == int(CTok.UNKNOWN)
                && (lx.cp.unit.toks[lx.cp.pos].annot == CAnnot.pack || lx.cp.unit.toks[lx.cp.pos].annot == CAnnot.align)) {
            lx.cp.pos++
        }
        return
    }
    return if ((top.kind != CLrNest.DECL && top.kind != CLrNest.PARAMS && top.kind != CLrNest.TYPE) || top.part != CLrItem.START)
    while (lx.cp.pos < lx.cp.last && lx.cp.unit.toks[lx.cp.pos].kind == int(CTok.UNKNOWN) && lx.cp.unit.toks[lx.cp.pos].annot == CAnnot.pack) {
        lx.cp.pos++
        lx.nest[last].passed = true
    }
}

// whether token kind `k` ends the declaration bracket on top, which is then popped: its `;`, or
// the `}` of the record body a member's bracket stands in, the last member's `;` missing as clang
// takes it with a warning - the body's bracket popped too; after a `;` an operand may start, as a
// `for` header's condition starts after its declaration
// TEMPORARY - removed in stage 5 (the nest: the declaration bracket's end)
def private declaration_ended(var lx : CLrLexer; k : int) : bool {
    return false if (k != int(CTok.SEMI) && k != int(CTok.RBRACE))
    let last = length(lx.nest) - 1
    if (k == int(CTok.RBRACE)) {
        return false if (!lx.nest[last].member || last == 0 || lx.nest[last - 1].kind != CLrNest.MEMBERS)
        lx.decl_index = lx.nest[last - 1].outer_index
        lx.idlist_at = lx.nest[last - 1].outer_idlist
        lx.nest |> pop()
    } else {
        lx.operand = true
    }
    lx.nest |> pop()
    return true
}

// the token `t` of kind `k` read as a terminal into `lx.tok`, the cursor past it - past the
// construct read whole for a node
def private emit(var lx : CLrLexer; t, kind : int; node : int = -1) : bool {
    let tk = lx.cp.unit.toks[t]
    if (node < 0) {
        lx.cp.pos = t + 1
    }
    lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = node)
    return true
}

//! `opener_token`'s answers: the token not taken, taken (or `stopped` at an error), or a member's
//! declaration bracket pushed that decl_scan reads the token in again
let private OPENER_NONE = 0
let private OPENER_TAKEN = 1
let private OPENER_AGAIN = 2

// token `t` of kind `k` read where a tag specifier's own parts or a record body's member declarations stand
def private opener_token(var lx : CLrLexer; t, k : int; var stopped : bool&) : int {
    let last = length(lx.nest) - 1
    let top = lx.nest[last].kind
    if ((top == CLrNest.DECL || top == CLrNest.PARAMS || top == CLrNest.TYPE) && lx.nest[last].tag != 0) {
        return tag_token(lx, t, k, stopped) || stopped ? OPENER_TAKEN : OPENER_NONE
    } elif (top == CLrNest.MEMBERS) {
        return members_token(lx, t, k, stopped)
    }
    return OPENER_NONE
}

//! The token `t` of kind `k` between a record body's member declarations, as the RD parser's
//! `member_declarations` reads it: `}`, a `;` alone, a pragma that cannot stand there refused;
//! any other token starts a member declaration, a declaration bracket of its own (`member`), which
//! decl_scan reads the token in (`OPENER_AGAIN`).
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-tags")]
// TEMPORARY - removed in stage 5 (the nest: a member's declaration bracket)
def private members_token(var lx : CLrLexer; t, k : int; var stopped : bool&) : int {
    let last = length(lx.nest) - 1
    if (k == int(CTok.RBRACE)) {
        lx.decl_index = lx.nest[last].outer_index
        lx.idlist_at = lx.nest[last].outer_idlist
        lx.nest |> pop()
        return emit(lx, t, k) ? OPENER_TAKEN : OPENER_NONE
    } elif (k == int(CTok.SEMI)) {
        return emit(lx, t, k) ? OPENER_TAKEN : OPENER_NONE
    }
    let annot = k == int(CTok.UNKNOWN) ? lx.cp.unit.toks[t].annot : CAnnot.none
    if (annot == CAnnot.fp || annot == CAnnot.ms_struct || annot == CAnnot.loop) {
        stop_at(lx, t, "this pragma cannot appear in struct declaration", false)
        stopped = true
        return OPENER_TAKEN
    }
    lx.decl_index = 0
    lx.idlist_at = -1
    lx.nest |> push(CLrBracket(kind = CLrNest.DECL, part = CLrItem.START, at = t, member = true))
    return OPENER_AGAIN
}

//! The token `t` of kind `k` in the tag specifier the top bracket reads, as the RD parser's
//! `tag_specifier` reads it: attributes after the keyword (`TAG_ATTRIBUTE`), any identifier as the
//! tag (its class by the scope table, the grammar taking either), a body's `{` (its level and bracket
//! the grammar's `c_lr_body_open`), the attributes after the body; false when the
//! specifier ends before `t`, true with `stopped` at the RD parser's error.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-tags")]
// TEMPORARY - removed in stage 5 (the nest: a tag specifier's bracket marks and body bracket)
def private tag_token(var lx : CLrLexer; t, k : int; var stopped : bool&) : bool {
    let last = length(lx.nest) - 1
    let tag = lx.nest[last].tag
    let kw = lx.nest[last].tag_kw
    let word = lx.cp.unit.toks[kw].kind
    if (k == int(CTok.ATTRIBUTE) && (tag == 1 || tag == 3)) {
        let n = read_attribute(lx.cp)
        if (lx.cp.failed) {
            lx.failed = true
            lx.err = lx.cp.err
            stopped = true
            return true
        }
        return emit(lx, t, int(CLrTok.TAG_ATTRIBUTE), n)
    } elif (k == int(CTok.IDENTIFIER) && tag == 1) {
        lx.nest[last].tag = 2
        return emit(lx, t, c_lr_word(lx, t))
    } elif (k == int(CTok.LBRACE) && tag != 3) {
        lx.nest[last].tag = 3
        return emit(lx, t, k)
    } elif (tag == 1 && word != int(CTok.ENUM)) {
        stop_at(lx, kw, "declaration of anonymous {c_kind_name(word)} must be a definition", false)
        stopped = true
        return true
    } elif (tag == 1) {
        fail_at(lx, t, "a tag name or '\{' after '{c_kind_name(word)}'", "expected identifier or '\{'")
        stopped = true
        return true
    } elif (tag == 3 && C_TAG_END_ASKS[k] && tag_end_stopped(lx, t, word)) {
        stopped = true
        return true
    }
    lx.nest[last].tag = 0
    return false
}

// clang's refusal of token `t` right after the body of a tag of keyword `kw` (`c_tag_end_refused`): true with the lexer
// stopped at it
[cold_path]
def private tag_end_stopped(var lx : CLrLexer; t, kw : int) : bool {
    let refused = c_tag_end_refused(lx.cp, t, kw)
    return false if (empty(refused))
    if (!lx.cp.failed) {
        c_lr_failure(lx.cp, t, refused)
    }
    lx.cp.pos = lx.cp.last
    lx.failed = true
    lx.err = lx.cp.err
    return true
}

//! An enumerator's attribute at token `t`, read whole as the RD parser's `enumerators` reads it.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-tags")]
def private enum_attribute(var lx : CLrLexer; t : int) : bool {
    let n = read_attribute(lx.cp)
    if (lx.cp.failed) {
        lx.failed = true
        lx.err = lx.cp.err
        return false
    }
    return emit(lx, t, int(CLrTok.ATTRIBUTE), n)
}

//! A declarator's asm label closed at its `)`, as the grammar's `asm_label` reduces it - in the consistent state
//! right after the `)`, before the next token is scanned: its bracket, which the `)` leaves open, gone.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
// TEMPORARY - removed in stage 5 (the nest: the ASM bracket)
def c_lr_asm_label_close(var lx : CLrLexer) {
    lx.nest |> pop()
}

//! An old-style identifier list closed at its `)`, as the grammar's `ndirect ( idlist )` reduces it - in the
//! consistent state right after the `)`, before the next token is scanned: its bracket, which the `)` leaves
//! open, gone and the declarator under it read as after a direct declarator.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
// TEMPORARY - removed in stage 5 (the nest: the IDLIST bracket)
def c_lr_idlist_close(var lx : CLrLexer) {
    lx.nest |> pop()
}

//! An enum's body closed at its `}`, as the grammar's `enum_body` reduces it - in the consistent state right
//! after the `}`, before the next token is scanned: its bracket, which the `}` leaves open, gone.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-tags")]
// TEMPORARY - removed in stage 5 (the nest: the ENUM_BODY bracket)
def c_lr_enum_close(var lx : CLrLexer) {
    lx.nest |> pop()
}

//! A tag specifier's node, as the RD parser's `tag_specifier` makes it: `head` its keyword token, the
//! attributes after the keyword (`y`, `z`) and the tag (`w`, -1 none), `body` 1 and the members or
//! enumerators when it has one, `after` the attributes after the body, all one attribute list.
def c_lr_tag(var cp : CParser; kind : CNode; head : int4; body : int2; after : int2) : int {
    let k = cp.unit.toks[head.x].kind
    var attrs = unsafe(CList(uninitialized head = head.y, tail = head.z))  // nolint:STYLE024 - the uninitialized form needs unsafe (error 31031); the rule does not see it
    c_append(cp.ast, attrs, after.x)
    let n = c_lr_node(cp, kind, head.x, kind == CNode.SPEC_ENUM ? 0 : k, head.w, body.x > 0 ? 1 : 0, body.x > 0 ? body.y : -1)
    cp.ast.nodes[n].d = attrs.head
    return n
}

//! A member declarator over declarator `d` (-1 for an unnamed bit-field) at token `at`, its width
//! and attributes; -1 with clang's error at an identifier list in `d`, as the RD parser gives it.
def c_lr_member(var cp : CParser; at, d, width : int; attrs : int2) : int {
    let ids = d >= 0 ? c_lr_identifier_list(cp, d) : -1
    if (ids >= 0) {
        c_lr_fail(cp, cp.ast.nodes[cp.ast.nodes[ids].b].tok, PARAM_LIST_WITHOUT_TYPES)
        return -1
    }
    return c_lr_node(cp, CNode.MEMBER_DECLARATOR, at, 0, d, width, attrs.x)
}

//! An enumerator named by token `t` with its attributes and value, bound as an enumerator once its
//! value is read, as the RD parser's `enumerators` binds it; -1 with clang's redefinition error at
//! `t` when the scope binds its name already (`c_redefinition`).
def c_lr_enumerator(var cp : CParser; t : int; attrs : int2; value : int) : int {
    let name = cp.unit.toks[t].sym
    let redefined = c_redefinition(cp, name, CBinding.ORDINARY, true)
    if (!empty(redefined)) {
        c_lr_fail(cp, t, redefined)
        return -1
    }
    c_declare_enumerator(cp, name)
    return c_lr_node(cp, CNode.ENUMERATOR, t, 0, name, value, attrs.x)
}

//! the scan stands in a cast's type name, its `)` still to come: the cast's operand follows it; a
//! `for` header's `(` before a declaration, which the scan brackets as a cast's, is no cast
def private in_cast(lx : CLrLexer) : bool {
    var at = length(lx.nest) - 1
    while (at >= 0 && (lx.nest[at].kind == CLrNest.TYPE || lx.nest[at].kind == CLrNest.DECL_PAREN)) {
        at--
    }
    return false if (at < 0 || lx.nest[at].kind != CLrNest.CAST)
    for (f in lx.frames) {
        return false if (f.kind == int(CTok.FOR) && f.state == CLrFrameState.HEAD && f.level == at)
    }
    return true
}

//! the closers a prefix's end stands for, in the order the expected set is searched
let private PREFIX_CLOSERS = fixed_array(("RPAREN", int(CTok.RPAREN)), ("RBRACKET", int(CTok.RBRACKET)), ("RBRACE", int(CTok.RBRACE)), ("SEMI", int(CTok.SEMI)))

//! the kind the end of a prefix is read as where the expected set `names` refuses it, as the RD
//! parser closes the construct there: a parameter list after its `,` (`END_RPAREN`), a conditional
//! after its `?`, a declarator list after its `,` or a `for` header at its condition or step
//! (`END_CUT`), else an operand where one is expected and no unary operator wants it - the empty
//! open call `cut_operands` makes - else the first closer expected (`closes_at_end`); -1
//! when none is expected, and right after an asm statement's output or input `:`, where the RD
//! parser's `asm_operands` wants an operand and closes nothing
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def private prefix_closer(lx : CLrLexer; names : table<string; bool>) : int {
    let operands_due = lx.asm_level >= 0 && length(lx.nest) == lx.asm_level && lx.asm_colons < 3 && prev_kind(lx, lx.tok.index) == int(CTok.COLON)
    return -1 if (operands_due)
    return int(CLrTok.END_RPAREN) if (key_exists(names, "END_RPAREN"))
    return int(CLrTok.END_GROUP) if (key_exists(names, "END_GROUP"))
    return int(CLrTok.END_CUT) if (key_exists(names, "END_CUT"))
    return int(CTok.RBRACE) if (key_exists(names, "RBRACE") && key_exists(names, "RETURN"))
    return int(CTok.SEMI) if (key_exists(names, "RETURN"))
    if (key_exists(names, "IDENTIFIER") && key_exists(names, "INT_CONSTANT")) {
        return lx.unary_end || in_cast(lx) ? -1 : int(CLrTok.END_OPERAND)
    }
    for (c in PREFIX_CLOSERS) {
        return c._1 if (key_exists(names, c._0))
    }
    return -1
}

//! Node `n` returned ending at its closer `r`, or at the token before `r` when `r` is a prefix's end
//! (`#c-lr-ends`), as the RD parser's `take` leaves the cursor there.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-ends")]
def c_lr_closed(var cp : CParser; n : int; r : CLrToken) : int {
    cp.ast.nodes[n].last = !c_node_has_last(cp.ast.nodes[n].kind) ? -1 : c_lr_at_prefix_end(cp, r) ? r.index - 1 : r.index
    return n
}

//! The `for` statement of keyword `k` with first clause `i`, condition `c`, step `e` and statement
//! `s`, ended with its statement.
def c_lr_for(var cp : CParser; k : CLrToken; i, c, e, s : int) : int {
    let n = c_lr_node(cp, CNode.FOR, k.index, 0, i, c, e)
    cp.ast.nodes[n].d = s
    return c_lr_ends(cp, n, s >= 0 ? cp.ast.nodes[s].last : cp.ast.nodes[n].last)
}

//! Label `n` returned, ended where clang ends it: with its statement `s`'s end
//! (`c_statement_end`), or at its `:` `c` when it has none, as the RD parser's `c_labels_end`.
def c_lr_labelled(var cp : CParser; n : int; c : CLrToken; s : int) : int {
    let end = c_statement_end(cp, s)
    return end >= 0 ? c_lr_ends(cp, n, end) : c_lr_closed(cp, n, c)
}

//! Node `n` returned, marked open (`CParser.open_nodes`) when its closer `r` is a prefix's end - not
//! past an error - as the RD parser's `closing` marks it.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def c_lr_closing(var cp : CParser; r : CLrToken; n : int) : int {
    if (c_lr_at_prefix_end(cp, r) && !cp.failed) {
        cp.open_nodes[n] = true
    }
    return c_lr_closed(cp, n, r)
}

//! The binary operation `a` `t` `b`; where `b` is the open operand list a prefix's end cut
//! (`END_OPERAND`), `a` joins it instead (`open_call_joined`).
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def c_lr_binary(var cp : CParser; a : int; t : CLrToken; b : int) : int {
    if (b >= 0 && cp.ast.nodes[b].kind == CNode.CALL && cp.unit.toks[cp.ast.nodes[b].tok].kind == int(CTok.EOF)) {
        return open_call_joined(cp, b, a)
    }
    return c_lr_node(cp, CNode.BINARY, c_lr_start(cp, a), t.kind, a, b, t.index)
}

//! The open call `n` with operand `a` put before those it holds, as the RD parser's `cut_operands`
//! gathers the operands waiting on their operators: its depth counted over them all and bounded, and
//! the call no longer marked open once that refuses it
[cold_path, arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def private open_call_joined(var cp : CParser; n, a : int) : int {
    let first = cp.ast.nodes[n].a
    if (first >= 0) {
        cp.ast.nodes[first].next = cp.ast.nodes[n].b
        cp.ast.nodes[n].b = first
    }
    cp.ast.nodes[n].a = a
    let depth = c_expr_depth(cp.ast, CNode.CALL, a, cp.ast.nodes[n].b, -1)
    cp.ast.nodes[n].depth = depth
    if (depth > C_MAX_EXPR_DEPTH) {
        c_expr_too_deep(cp, CNode.CALL, cp.ast.nodes[n].tok, -1)
        cp.open_nodes |> erase(n)
    }
    return n
}

//! Token `r` is a prefix's end the grammar reads as a closer.
def c_lr_at_prefix_end(cp : CParser; r : CLrToken) : bool => cp.prefix && cp.unit.toks[r.index].kind == int(CTok.EOF)

// the token before `t`, past the qualifiers right before it, is a declarator's `*`
def private pointer_before(lx : CLrLexer; t : int) : bool {
    var at = t - 1
    while (at > 0 && (kind_at(lx, at) == int(CTok.CONST) || kind_at(lx, at) == int(CTok.VOLATILE) || kind_at(lx, at) == int(CTok.RESTRICT))) {
        at--
    }
    return at >= 0 && kind_at(lx, at) == int(CTok.STAR)
}

// the RD parser's words for an identifier wanted at token `idx` where the expected set `names` holds
// no operand and no `)`: what it wanted and clang's text at a bad byte (`#c-lr-errors`)
def private identifier_words(lx : CLrLexer; r : BisonRefusal; names : table<string; bool>; idx : int) : tuple<what : string; clang : string> {
    let before = idx > 0 ? lx.cp.unit.toks[idx - 1].kind : int(CTok.EOF)
    let labels = lx.asm_goto && lx.asm_colons == 4 && lx.asm_level >= 0
    let declarator = key_exists(names, "LPAREN") && key_exists(names, "STAR")
    let what = (before == int(CTok.GOTO) ? "a label name" : before == int(CTok.LBRACKET) ? "an asm operand name"
        : has_value(kernel_at(r.read_states, 0), "idlist ::= idlist COMMA . IDENTIFIER") ? "a parameter name" : labels ? "identifier" : declarator ? "a declarator" : "a member name")
    let clang = (before == int(CTok.PERIOD) && top_nest(lx) == CLrNest.INIT ? "expected a field designator, such as '.field = 4'"
        : declarator ? "expected identifier or '('" : before == int(CTok.LPAREN) ? "expected ')'" : "expected identifier")
    return (what = what, clang = clang)
}

// the kernel items of the state at depth `d` of `states`, 0 the top, in words; empty past the bottom
def private kernel_at(states : array<int>; d : int) : array<string> {
    let i = length(states) - 1 - d
    return <- i >= 0 ? invoke(c_lr_state_kernel, states[i]) : array<string>()
}

// the symbol right after a kernel item's dot; "" at a final dot
def private after_dot(item : string) : string {
    let at = find(item, " . ")
    return "" if (at < 0)
    let rest = slice(item, at + 3)
    let space = find(rest, " ")
    return space < 0 ? rest : slice(rest, 0, space)
}

// a kernel item of the state at depth `d` of `states` has its dot before one of `symbols`
def private kernel_names(states : array<int>; d : int; symbols : array<string>) : bool {
    for (item in kernel_at(states, d)) {
        return true if (has_value(symbols, after_dot(item)))
    }
    return false
}

// the words where a member's named declarator must start - clang's at a bad byte: the top state waits for a
// declarator and the nearest state of the stack that waits for a declarator list waits for a member's, not for a
// declaration's (`init_decl(s)`, `decl_head`) - as in a statement expression inside a member; empty elsewhere, where
// the expected set words it (`#c-lr-errors`)
def private declarator_start_words(r : BisonRefusal) : tuple<what : string; clang : string> {
    return (what = "", clang = "") if (!kernel_names(r.read_states, 0, [ "ndecl", "mdecl" ]))
    for (d in range(length(r.read_states))) {
        return (what = "a declarator", clang = "expected member name or ';' after declaration specifiers") if (kernel_names(r.read_states, d, [ "mdecl", "mdecls" ]))
        break if (kernel_names(r.read_states, d, [ "init_decl", "init_decls", "decl_head" ]))
    }
    return (what = "", clang = "")
}

// the top read state, past the pointer states above it, stands in a type name's group before its declarator - at
// the group's `(` and its attributes or after its `*`s: a name refused there is clang's "type-id cannot have a name"
def private in_type_name_group(r : BisonRefusal) : bool {
    for (d in range(length(r.read_states))) {
        var inscope items <- kernel_at(r.read_states, d)
        var pointer = !empty(items)
        for (item in items) {
            pointer = pointer && (starts_with(item, "abstract ::= pointer ") || starts_with(item, "pointer ::= "))
        }
        continue if (pointer)
        for (group in TYPE_NAME_GROUP_ITEMS) {
            return true if (has_value(items, group))
        }
        return false
    }
    return false
}

// token `t` is a `;` right before the `)`, `]` or initializer list's `}` that `what` names: clang's "unexpected ';'
// before" it - not before an asm statement's `)` or `__builtin_va_arg`'s, as the RD parser's `take_plain` takes them
def private semi_before(lx : CLrLexer; t : int; what : string) : bool {
    return false if (kind_at(lx, t) != int(CTok.SEMI))
    let next = kind_at(lx, t + 1)
    let last = length(lx.nest) - 1
    if (what == "')'" && next == int(CTok.RPAREN)) {
        let va_arg = last >= 0 && (lx.nest[last].kind == CLrNest.VA_ARG || (last > 0 && lx.nest[last].kind == CLrNest.TYPE && lx.nest[last - 1].kind == CLrNest.VA_ARG))
        return !va_arg && length(lx.nest) != lx.asm_level
    }
    return (what == "']'" && next == int(CTok.RBRACKET)) || (what == "'\}'" && next == int(CTok.RBRACE) && last >= 0 && lx.nest[last].kind == CLrNest.INIT)
}

// the kernel items of a type name's group before its declarator (`direct ::= eopen [attrs] gmark abstract RPAREN`)
let private TYPE_NAME_GROUP_ITEMS = fixed_array("direct ::= eopen . gmark abstract RPAREN", "direct ::= eopen attrs . gmark abstract RPAREN",
    "direct ::= eopen gmark . abstract RPAREN", "direct ::= eopen attrs gmark . abstract RPAREN")

// the RD parser's words for a token refused where a declaration's, parameter's, member's or type name's specifier
// list starts and none was read (`specs_end` hands such a token on); empty elsewhere
def private list_start_words(lx : CLrLexer) : tuple<what : string; clang : string> {
    let pending = old_style_pending(lx)
    return (what = "", clang = "") if (empty(lx.nest) && !pending)
    let top = pending ? CLrBracket(kind = CLrNest.DECL, part = CLrItem.START, at = lx.kr_at, old_style = true) : lx.nest[length(lx.nest) - 1]
    let kind = top.kind
    if ((kind != CLrNest.DECL && kind != CLrNest.PARAMS && kind != CLrNest.TYPE) || top.part != CLrItem.START || top.specs || top.attrs) {
        return (what = "", clang = "")
    } elif (top.member) {
        return (what = "a member declaration", clang = "type name requires a specifier or qualifier")
    } elif (kind == CLrNest.TYPE) {
        return (what = "a type name", clang = "expected a type")
    }
    let decl = kind == CLrNest.DECL
    return (what = decl ? "a declaration" : "a parameter declaration", clang = decl ? "expected identifier or '('" : MISSING_PARAM)
}

// the read-time top state ends `sizeof`, `_Alignof` or `__alignof__` of a parenthesised type name, which a `{` would make
// a compound literal's: the token refused there follows the unary expression
def private type_operand_ended(r : BisonRefusal) : bool {
    for (item in kernel_at(r.read_states, 0)) {
        return true if (starts_with(item, "unary ::= ") && ends_with(item, " LPAREN type_name RPAREN ."))
    }
    return false
}

//! The `on_error` hook: in a prefix, the closer its end stands for (`#c-lr-prefix`); else the RD
//! parser's `expected <what>, got <token>` at the token. A token that ends the construct, which the
//! RD parser stops before, never reaches it: `end_before = true` ends the parse there (`#c-lr-stop`).
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-errors"), cold_path]
def c_lr_on_error(p : CLrParser; r : BisonRefusal; expected : block<() : array<int>>) : BisonAnswer {  // nolint:STYLE037,STYLE038 - one flat dispatch from the expected set to the RD parser's words
    var inscope want <- invoke(expected)
    var inscope names <- {for (x in want); r.names[x] => true}
    if (has_value(kernel_at(r.read_states, 0), "primary ::= strings .")) {
        names |> erase("STRING_LITERAL")
    }
    var start = list_start_words(p.lexer)
    if (empty(start.what)) {
        start = declarator_start_words(r)
    }
    if (r.term == r.eof && p.lexer.cp.prefix && !item_due(p.lexer, p.lexer.cp.last)) {
        let closer = prefix_closer(p.lexer, names)
        return BisonAnswer(kind = closer) if (closer >= 0)
    }
    names |> erase("END_CUT")
    let idx = r.term == r.eof ? p.lexer.cp.last : p.lexer.tok.index
    let tk = p.lexer.cp.unit.toks[idx]
    let postfix = type_operand_ended(r) ? c_postfix_after_type_operand(p.lexer.cp.unit, idx) : ""
    if (!empty(postfix)) {
        return BisonAnswer(text = postfix, line = tk.line, col = tk.col, file = c_file_name(p.lexer.cp.unit, tk.file))
    }
    let refused = refused_word(tk.kind)
    if (!empty(refused) && key_exists(names, "INT") && !key_exists(names, "ASSIGN")) {
        return BisonAnswer(text = "{refused} is not parsed", line = tk.line, col = tk.col, file = c_file_name(p.lexer.cp.unit, tk.file))
    }
    if ((r.term != r.eof || !p.lexer.cp.prefix) && old_style_declarator_ended(p.lexer, names)) {
        return BisonAnswer(kind = int(CTok.SEMI))
    }
    if (old_style_bad_due(p.lexer)) {
        let bad = old_style_bad_byte(p.lexer, idx)
        let at = p.lexer.cp.unit.toks[bad.at]
        return BisonAnswer(text = bad.text, line = at.line, col = at.col, file = c_file_name(p.lexer.cp.unit, at.file))
    }
    if (missing_param_at(p.lexer, idx)) {
        let at = p.lexer.cp.unit.toks[p.lexer.nest[length(p.lexer.nest) - 1].at]
        return BisonAnswer(text = MISSING_PARAM, line = at.line, col = at.col, file = c_file_name(p.lexer.cp.unit, at.file))
    }
    var word = key_exists(names, "COMMA") && key_exists(names, "RPAREN") ? param_word(p.lexer) : -1
    if (word < 0 && p.lexer.kr_f >= 0) {
        word = old_style_word_due(p.lexer, names)
    }
    if (word >= 0) {
        let at = p.lexer.cp.unit.toks[word]
        return BisonAnswer(text = c_parameter_word_text(p.lexer.cp, word), line = at.line, col = at.col, file = c_file_name(p.lexer.cp.unit, at.file))
    }
    let param_error = param_declarator_error(p.lexer)
    if (!empty(param_error)) {
        let at = p.lexer.cp.unit.toks[p.lexer.nest[length(p.lexer.nest) - 1].name]
        return BisonAnswer(text = param_error, line = at.line, col = at.col, file = c_file_name(p.lexer.cp.unit, at.file))
    }
    var what = ""
    var clang = ""
    if (key_exists(names, "SEMI") && c_lr_untyped_decl(p.lexer) && p.lexer.untyped_name >= 0 && !untyped_typed_order(p.lexer)) {
        let at = p.lexer.cp.unit.toks[p.lexer.cp.ast.nodes[p.lexer.untyped_name].tok]
        return BisonAnswer(text = IMPLICIT_INT, line = at.line, col = at.col, file = c_file_name(p.lexer.cp.unit, at.file))
    }
    let redefinition = key_exists(names, "SEMI") ? declarator_redefinition(p.lexer) : ""
    if (!empty(redefinition)) {
        let at = p.lexer.cp.unit.toks[p.lexer.nest[length(p.lexer.nest) - 1].name]
        return BisonAnswer(text = redefinition, line = at.line, col = at.col, file = c_file_name(p.lexer.cp.unit, at.file))
    }
    let enum_body = top_nest(p.lexer) == CLrNest.ENUM_BODY
    if (tk.kind == int(CTok.IDENTIFIER) && in_type_name_group(r)) {
        return BisonAnswer(text = "type-id cannot have a name", line = tk.line, col = tk.col, file = c_file_name(p.lexer.cp.unit, tk.file))
    } elif (tk.kind == int(CTok.IDENTIFIER) && has_value(kernel_at(r.read_states, 0), "idlist ::= idlist COMMA . IDENTIFIER")) {
        return BisonAnswer(text = "unexpected type name '{c_spelling(p.lexer.cp.unit, idx)}': expected identifier", line = tk.line, col = tk.col, file = c_file_name(p.lexer.cp.unit, tk.file))
    } elif (kernel_names(r.read_states, 0, [ "gmark" ])) {
        let text = (tk.kind == int(CTok.RPAREN) ? "argument required after attribute"
            : semi_before(p.lexer, idx, "')'") ? "unexpected ';' before ')'" : c_missing_rparen(p.lexer.cp, idx))
        return BisonAnswer(text = text, line = tk.line, col = tk.col, file = c_file_name(p.lexer.cp.unit, tk.file))
    }
    if (tk.kind == int(CTok.ELLIPSIS) && idx > 0 && p.lexer.cp.unit.toks[idx - 1].kind == int(CTok.LPAREN)) {
        return BisonAnswer(text = "ISO C requires a named parameter before '...'", line = tk.line, col = tk.col, file = c_file_name(p.lexer.cp.unit, tk.file))
    } elif (r.term == r.eof && p.lexer.cp.prefix && p.lexer.kr_f >= 0 && top_nest(p.lexer) != CLrNest.PARAMS && top_nest(p.lexer) != CLrNest.ARRAY) {
        let declarator = pointer_before(p.lexer, idx) || p.lexer.kr_word >= 0 || kind_at(p.lexer, idx - 1) == int(CTok.LPAREN)
        what = declarator ? "a declarator" : "a declaration"
    } elif (r.term == r.eof && key_exists(names, "RBRACE") && top_nest(p.lexer) == CLrNest.BLOCK) {
        what = "'\}'"
    } elif (!empty(start.what) && tk.kind == int(CTok.EOF) && start.what == "a member declaration") {
        what = "'\}'"
    } elif (!empty(start.what)) {
        what = start.what
        clang = start.clang
    } elif (key_exists(names, "IDENTIFIER") && key_exists(names, "INT_CONSTANT")) {
        what = "an expression"
        clang = "expected expression"
    } elif (enum_body && key_exists(names, "IDENTIFIER")) {
        what = "an enumerator"
        clang = "expected identifier"
    } elif (key_exists(names, "IDENTIFIER") && key_exists(names, "RPAREN")) {
        what = "')'"
    } elif (key_exists(names, "IDENTIFIER")) {
        let words = identifier_words(p.lexer, r, names, idx)
        what = words.what
        clang = words.clang
    } elif (length(names) == 1 && key_exists(names, "WHILE")) {
        what = "'while'"
        clang = "expected 'while' in do/while loop"
    } elif (key_exists(names, "STRING_LITERAL") && key_exists(names, "LBRACKET")) {
        what = "a string literal"
        clang = "expected string literal in 'asm'"
    } elif (top_nest(p.lexer) == CLrNest.ASSERT && (tk.kind != int(CTok.EOF) || !p.lexer.cp.prefix) && key_exists(names, "COMMA") && key_exists(names, "RPAREN")) {
        what = "','"
        clang = "expected ','"
    } elif (key_exists(names, "RPAREN") && key_exists(names, "COLON") && !key_exists(names, "QUESTION")) {
        what = "')'"
    } elif (key_exists(names, "ASM_QUAL")) {
        what = "'('"
        clang = "expected 'volatile', 'inline', 'goto', or '('"
    } elif (length(names) == 2 && key_exists(names, "LPAREN") && key_exists(names, "STRING_LITERAL")) {
        what = "'('"
        clang = "expected '(' after 'asm operand'"
    } elif (key_exists(names, "INT") && !key_exists(names, "RPAREN") && !key_exists(names, "COMMA") && !key_exists(names, "SEMI")) {
        what = "a type name"
        clang = "expected a type"
    } elif (top_nest(p.lexer) == CLrNest.IDLIST && key_exists(names, "RPAREN") && tk.kind != int(CTok.EOF)) {
        what = "')'"
    } elif (p.lexer.idlist_at >= 0 && !key_exists(names, "RPAREN")) {
        let at = p.lexer.cp.unit.toks[p.lexer.idlist_at]
        return BisonAnswer(text = PARAM_LIST_WITHOUT_TYPES, line = at.line, col = at.col, file = c_file_name(p.lexer.cp.unit, at.file))
    } elif (key_exists(names, "SEMI")) {
        what = "';'"
        let words = semi_words(p.lexer, r.states)
        clang = words == FOR_SEMI_TEXT ? words : "expected ';' {words}"
    } elif (length(names) == 1 && key_exists(names, "STRING_LITERAL")) {
        what = "a string literal"
        let in_asm = p.lexer.asm_level >= 0 || top_nest(p.lexer) == CLrNest.ASM
        clang = in_asm ? "expected string literal in 'asm'" : "expected string literal for diagnostic message in static_assert"
    } elif (length(names) == 1 && key_exists(names, "LPAREN")) {
        what = "'('"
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
    let labelled = what == "':'" ? label_words(p.lexer, idx) : ""
    if (!empty(labelled)) {
        clang = "expected ':' {labelled}"
    }
    let designated = idx > 1 && (p.lexer.cp.unit.toks[idx - 1].kind == int(CTok.RBRACKET) || p.lexer.cp.unit.toks[idx - 2].kind == int(CTok.PERIOD))
    if (designated && key_exists(names, "ASSIGN") && key_exists(names, "PERIOD") && key_exists(names, "LBRACKET") && top_nest(p.lexer) == CLrNest.INIT) {
        clang = "expected '=' or another designator"
    } elif (key_exists(names, "COMMA") && top_nest(p.lexer) == CLrNest.TYPES) {
        clang = "expected ')'"
    } elif (empty(what) && idx > 0 && p.lexer.cp.unit.toks[idx - 1].kind == int(CTok.LPAREN)) {
        clang = "expected ')'"
    }
    let got = tk.kind == int(CTok.EOF) ? "end of input" : "'{c_spelling(p.lexer.cp.unit, idx)}'"
    let comma = what == "','" ? builtin_comma(r.states) : ""
    if (what == "'('" && empty(clang)) {
        clang = has_value(kernel_at(r.states, 0), "statement ::= DO statement WHILE . LPAREN expr RPAREN SEMI") ? "expected '(' do/while" : "expected '('"
    }
    let text = (tk.kind == int(CTok.UNKNOWN) || what == "';'" || what == "an expression" || what == "'('" || what == "'while'" || what == "':'" || what == "'\}'" ? (empty(clang) ? "expected {what}" : clang)
        : semi_before(p.lexer, idx, what) ? "unexpected ';' before {what}" : what == "')'" || comma == "')'" ? c_missing_rparen(p.lexer.cp, idx)
        : what == "']'" ? "expected ']'" : !empty(comma) ? "expected ','" : "expected {what}, got {got}")
    return BisonAnswer(text = text, line = tk.line, col = tk.col, file = c_file_name(p.lexer.cp.unit, tk.file))
}

//! false with the RD parser's `array_context` error set for the declarator `d` of a type name: a
//! qualifier or `static` in an array declarator, or a `[*]`, outside a parameter's
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-types")]
def c_lr_array_context(var cp : CParser; d : int) : bool {
    var at = d
    while (at >= 0) {
        let n = cp.ast.nodes[at]
        if (n.kind == CNode.D_ARRAY && ((n.op & 1) != 0 || n.c >= 0)) {
            c_lr_failure(cp, n.d, !empty(cp.refusal) ? cp.refusal : "{c_where(cp.unit, n.d)}: a qualifier or 'static' in an array declarator outside a parameter's outermost array is not parsed")
            return false
        } elif (n.kind == CNode.D_ARRAY && (n.op & 2) != 0) {
            c_lr_failure(cp, n.d, "{c_where(cp.unit, n.d)}: star modifier used outside of function prototype")
            return false
        }
        at = n.kind == CNode.D_NAME ? -1 : n.a
    }
    return true
}

//! The RD parser's `failure`: the first error `text`, raised with the RD parser's cursor at token
//! `t` - the read's held error instead once `t` reached the token it belongs to - its place
//! `failed_at` and the complete constructs before it in `cut`, which `c_parse_prefix` reads.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-first-error")]
def c_lr_failure(var cp : CParser; t : int; text : string) {
    let held = cp.held_at >= 0 && t >= cp.held_at
    cp.failed = true
    cp.failed_at = held ? -1 : t
    cp.err = held ? cp.unit.err : text
    cp.cut = int2(empty(cp.items) ? cp.decl_start : cp.items[length(cp.items) - 1], t)
}

//! Compound statement `n` ended at its closer `r` (`c_lr_closed`); when `r` is a prefix's end, the block it stands
//! for closed first unless it is a function body - its open statements and brackets popped with their scopes, then
//! its own scope - so a parameter list or declarator reduced after it keeps and binds in the scopes the RD parser's
//! `compound` has returned to (`#c-lr-prefix`).
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def c_lr_block_closed(var lx : CLrLexer; n : int; r : CLrToken) : int {
    if (c_lr_at_prefix_end(lx.cp, r)) {
        prefix_block_closed(lx)
        lx.cp.ast.nodes[n].last = r.index - 1
    } else {
        lx.cp.ast.nodes[n].last = r.index
    }
    return n
}

// the innermost block, not a function body, whose `}` a prefix's end stands for, closed with what is open above it
[cold_path]
def private prefix_block_closed(var lx : CLrLexer) {
    var at = length(lx.nest) - 1
    while (at >= 0 && lx.nest[at].kind != CLrNest.BLOCK) {
        at--
    }
    return if (at < 0 || lx.nest[at].fn)
    while (!empty(lx.frames) && lx.frames[length(lx.frames) - 1].level > at) {
        for (_ in range(frame_scopes(lx.frames[length(lx.frames) - 1]))) {
            c_scope_close(lx.cp)
        }
        lx.frames |> pop()
    }
    let b = lx.nest[at]
    lx.nest |> resize(at)
    lx.cp.fp = b.fp
    lx.cp.fp_state = b.fp_state
    lx.cp.fp_eval_set = b.fp_eval
    if (lx.cp.body_at >= 0 && !empty(lx.cp.items)) {
        lx.cp.items |> pop()
    }
    if (b.ext) {
        lx.decl_index = b.outer_index
        lx.idlist_at = b.outer_idlist
        lx.decl_floor = b.at
    }
    c_scope_close(lx.cp)
}

//! The blocks and scopes a prefix's end left open closed as the closers its end stood for close
//! them (`#c-lr-prefix`): a closer the end stands for is never scanned, so the block-close effects
//! of `block_brace` and the scopes above `marks` run here once the read is complete, innermost
//! first, as the RD parser's `compound` and statements close theirs on the way out.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def c_lr_prefix_closed(var lx : CLrLexer; marks : int) {
    return if (!lx.cp.prefix)
    item_closed(lx)
    while (!empty(lx.nest)) {
        let b = lx.nest[length(lx.nest) - 1]
        lx.nest |> pop()
        continue if (b.kind != CLrNest.BLOCK)
        lx.cp.fp = b.fp
        lx.cp.fp_state = b.fp_state
        lx.cp.fp_eval_set = b.fp_eval
        if (lx.cp.body_at >= 0 && !empty(lx.cp.items)) {
            lx.cp.items |> pop()
        }
        lx.cp.body_at = b.fn ? -1 : lx.cp.body_at
    }
    while (length(lx.cp.scopes.marks) > marks) {
        c_scope_close(lx.cp)
    }
}

//! The RD parser's error `err` the driver's refusal of the lookahead raised, at its token (`c_lr_error_token`);
//! after an untyped declarator's implicit-int error, a parameter's redefinition or refused-word error or a declarator's
//! redefinition error the constructs before it end at the held token, where the RD parser's cursor stands.
def c_lr_refused(var lx : CLrLexer; err : string) {
    let t = c_lr_error_token(lx, err)
    c_lr_failure(lx.cp, t, c_lr_semi_error(lx, t, c_lr_end_placed(lx.cp, t, err)))
    if (t != lx.tok.index && ends_with(err, IMPLICIT_INT)) {
        c_lr_cut_at_held(lx)
    } elif (t >= 0 && (ends_with(err, "redefinition of parameter '{c_spelling(lx.cp.unit, t)}'") || ends_with(err, c_parameter_word_text(lx.cp, t)))) {
        lx.cp.cut.y = held_token(lx)
    } elif (t >= 0 && redefinition_at(lx, t, err)) {
        lx.cp.cut.y = held_token(lx)
    }
}

//! The error `err` at token `t` placed at the end of input where clang places it (`c_where`) when `t` is the end of
//! input and `err` stands at the place the EOF token keeps; else `err` itself.
[cold_path]
def c_lr_end_placed(cp : CParser; t : int; err : string) : string {
    return err if (t != cp.last || cp.unit.toks[t].kind != int(CTok.EOF))
    let at_end = ends_with(err, ": expected a declarator, got end of input") ? c_tag_definition_at_end(cp, t) : ""
    return at_end if (!empty(at_end))
    let tok = cp.unit.toks[t]
    let kept = "{c_file_name(cp.unit, tok.file)}:{tok.line}:{tok.col}: "
    return starts_with(err, kept) ? "{c_error_where(cp.unit, t)}: {slice(err, length(kept))}" : err
}

//! The token the RD parser's error stands at when the driver refuses the lookahead: an untyped declarator's
//! name for clang's implicit-int error, a parameter's name for its implicit-int or redefinition error, the first
//! token of a parameter whose specifiers are attributes only for its missing declarator, the end of
//! input when the scan met it, the identifier list's first name for its refusal, else the lookahead.
def c_lr_error_token(lx : CLrLexer; err : string) : int {
    return lx.cp.ast.nodes[lx.untyped_name].tok if (lx.untyped_name >= 0 && ends_with(err, IMPLICIT_INT))
    let word = param_word(lx)
    return word if (word >= 0 && err == "{c_where(lx.cp.unit, word)}: {c_parameter_word_text(lx.cp, word)}")
    let kr_word = lx.kr_f >= 0 ? old_style_word_at(lx) : -1
    return kr_word if (kr_word >= 0 && err == "{c_where(lx.cp.unit, kr_word)}: {c_parameter_word_text(lx.cp, kr_word)}")
    let param_error = param_declarator_error(lx)
    let name = empty(param_error) ? -1 : lx.nest[length(lx.nest) - 1].name
    return name if (name >= 0 && err == "{c_where(lx.cp.unit, name)}: {param_error}")
    let redefinition = declarator_redefinition(lx)
    let declared = empty(redefinition) ? -1 : lx.nest[length(lx.nest) - 1].name
    return declared if (declared >= 0 && err == "{c_where(lx.cp.unit, declared)}: {redefinition}")
    return old_style_bad_byte(lx, lx.tok.index).at if (old_style_bad_due(lx))
    return lx.nest[length(lx.nest) - 1].at if (ends_with(err, MISSING_PARAM) && missing_param_at(lx, held_token(lx)))
    return lx.cp.last if (lx.at_end)
    return lx.idlist_at if (lx.idlist_at >= 0 && ends_with(err, PARAM_LIST_WITHOUT_TYPES))
    return min(lx.tok.index, lx.cp.last)
}

// the scopes an open selection or iteration statement holds: its own, and its substatement's once begun
def private frame_scopes(f : CLrFrame) : int => f.secondary && (f.state == CLrFrameState.BODY || f.state == CLrFrameState.ELSE_BODY) ? 2 : 1

//! The prototype scopes a failed declaration left open above `marks` closed innermost first, each
//! scope's bindings kept in `prototype_bindings` as the RD parser's `parameters` keeps and closes them
//! on its way out of an error - the statement scopes of a statement expression inside a parameter list
//! closed before that list's, unkept, as the RD parser's `compound` and `secondary` close them first.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def c_lr_close_scopes(var lx : CLrLexer; marks : int) {
    var above = 0
    var closed = 0
    var frame = length(lx.frames) - 1
    for (back in range(length(lx.nest))) {
        let at = length(lx.nest) - 1 - back
        let b = lx.nest[at]
        if (b.kind == CLrNest.BLOCK) {
            above++
        }
        continue if (b.kind != CLrNest.PARAMS || !b.scoped || length(lx.cp.scopes.marks) <= marks)
        while (frame >= 0 && lx.frames[frame].level > at) {
            above += frame_scopes(lx.frames[frame])
            frame--
        }
        for (_ in range(above)) {
            c_scope_close(lx.cp)
        }
        closed += above
        above = 0
        if (b.name >= 0) {
            c_declare(lx.cp, lx.cp.unit.toks[b.name].sym, CBinding.ORDINARY)
        }
        keep_scope_bindings(lx.cp)
        c_scope_close(lx.cp)
    }
    let at_name = lx.untyped_name >= 0 && lx.cp.failed_at == lx.cp.ast.nodes[lx.untyped_name].tok
    if (lx.kr_f >= 0 || (lx.kr_at >= 0 && !at_name)) {
        lx.cp.body_at = lx.cp.last
    }
    var statement_scopes = (lx.kr_f >= 0 ? 1 : 0) - closed
    for (b in lx.nest) {
        statement_scopes += b.kind != CLrNest.BLOCK ? 0 : 1
    }
    for (f in lx.frames) {
        statement_scopes += frame_scopes(f)
    }
    while (length(lx.cp.scopes.marks) > marks + statement_scopes) {
        keep_scope_bindings(lx.cp)
        c_scope_close(lx.cp)
    }
    while (length(lx.cp.scopes.marks) > marks) {
        c_scope_close(lx.cp)
    }
    for (b in lx.nest) {
        lx.cp.body_at = b.fn ? -1 : lx.cp.body_at
    }
    lx.cp.items |> clear()
    lx.item_due = false
    for (b in lx.nest) {
        if (b.kind == CLrNest.BLOCK) {
            lx.cp.fp = b.fp
            lx.cp.fp_state = b.fp_state
            lx.cp.fp_eval_set = b.fp_eval
            break
        }
    }
}

//! the RD parser's error `text` at token `t`, the parse's own error then set by the action - unless one is set
//! already, as the RD parser keeps its first error
def c_lr_fail(var cp : CParser; t : int; text : string) {
    return if (cp.failed)
    c_lr_failure(cp, t, "{c_where(cp.unit, t)}: {text}")
}

//! The `static` token of an array declarator's brackets from its `[` at `first` to token `last`.
def c_lr_static_at(cp : CParser; first, last : int) : int {
    for (t in range(first, last)) {
        return t if (cp.unit.toks[t].kind == int(CTok.STATIC))
    }
    return first
}

//! The flag of an array declarator whose `]` is `r`: 8 when `r` is a prefix's end, which stands for the `]` - then
//! the declarator's ARRAY bracket, which no scanned `]` pops, popped here, so the declaration's action after it reads
//! the declaration's bracket (`#c-lr-prefix`); else 0.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-prefix")]
def c_lr_array_end(var lx : CLrLexer; r : CLrToken) : int {
    return 0 if (!c_lr_at_prefix_end(lx.cp, r))
    prefix_array_closed(lx)
    return 8
}

// the ARRAY bracket on top popped, as the scan of its `]` pops it
// TEMPORARY - removed in stage 5 (the nest: the ARRAY bracket)
[cold_path]
def private prefix_array_closed(var lx : CLrLexer) {
    if (!empty(lx.nest) && lx.nest[length(lx.nest) - 1].kind == CLrNest.ARRAY) {
        lx.nest |> pop()
    }
}

//! the array declarator `a` (`[` token, flags, qualifiers, size) over `inner`, at token `at`
def c_lr_array(var cp : CParser; at, inner : int; a : int4) : int {
    let n = c_lr_node(cp, CNode.D_ARRAY, at, a.y & 3, inner, a.w, a.z)
    cp.ast.nodes[n].d = a.x
    if ((a.y & 8) != 0 && !cp.failed) {
        cp.open_nodes[n] = true
    }
    return n
}

//! The next parameter of a list begun after its `,`, token `t`, as the grammar's `pcomma` reduces it - in the
//! consistent state right after the `,`, before the parameter's first token is scanned.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
// TEMPORARY - removed in stage 5 (the nest: the PARAMS bracket's next parameter)
def c_lr_param_next(var lx : CLrLexer; t : int) {
    let last = length(lx.nest) - 1
    return if (last < 0 || lx.nest[last].kind != CLrNest.PARAMS)
    lx.nest[last] = CLrBracket(kind = CLrNest.PARAMS, part = CLrItem.START, at = t + 1, count = lx.nest[last].count + 1, scoped = true)
}

//! A nested declarator's group over `d` at its `(`, token `at`, with the attributes `attrs` after the `(`, as its
//! `)` reduces it - in the consistent state after the `)`: its bracket closed, the declarator under it read as
//! after a direct declarator, its level left.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def c_lr_group(var lx : CLrLexer; at, d, attrs : int) : int {
    // TEMPORARY - removed in stage 5 (the nest: the DECL_PAREN bracket)
    if (!empty(lx.nest) && lx.nest[length(lx.nest) - 1].kind == CLrNest.DECL_PAREN) {
        lx.nest |> pop()
    }
    return c_lr_leave(lx.cp, c_lr_node(lx.cp, CNode.D_PAREN, at, 0, d, attrs))
}

//! A function declarator over `inner` at token `at` with its parameter list `params`, `op` 1 when
//! variadic; its prototype scope kept and closed and its nesting level left, as the RD parser's
//! `parameters` does at the `)`.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def c_lr_function(var lx : CLrLexer; at, op, inner, params : int) : int {
    // TEMPORARY - removed in stage 5 (the nest: the PARAMS bracket's pop, as `c_lr_group`'s DECL_PAREN pop)
    if (!empty(lx.nest) && lx.nest[length(lx.nest) - 1].kind == CLrNest.PARAMS) {
        lx.nest |> pop()
    }
    let f = c_lr_node(lx.cp, CNode.D_FUNCTION, at, op, inner, params)
    c_lr_close_params(lx.cp, f)
    return c_lr_leave(lx.cp, f)
}

//! the RD parser's refusal of a construct at token `t`, `text` its words; a refusal the RD parser
//! holds comes first, as its `refuse` does
def c_lr_refuse(var cp : CParser; t : int; text : string) {
    c_lr_failure(cp, t, !empty(cp.refusal) ? cp.refusal : "{c_where(cp.unit, t)}: {text}")
}

//! The encoding prefix an asm label's `count` literals from token `first` carry, the widest: 0 none.
def c_lr_asm_prefix(cp : CParser; first, count : int) : int {
    var prefix = 0
    for (t in range(first, first + count)) {
        prefix = max(prefix, c_lr_literal_prefix(cp, t))
    }
    return prefix
}

//! The init-declarator of declarator `d` with asm label `asm_name` and the attributes after it,
//! `attrs`, its name bound as the RD parser's `declaration` binds it right after it; -1 with the RD
//! parser's refusal set for a function definition in a block, its `{` held, or an old-style
//! identifier list.
[arch(at="ARCHITECTURE_GRAMMAR_DECLS.md#c-lr-decls")]
def c_lr_init_declarator(var lx : CLrLexer; d, asm_name : int; attrs : int = -1) : int {
    let untyped = c_lr_untyped_decl(lx)
    let kr = lx.kr_at >= 0 && lx.kr_at == lx.tok.index && lx.kr_f < 0
    let top = kr || empty(lx.nest) ? CLrBracket(kind = CLrNest.DECL, file = kr, old_style = !kr && lx.kr_f >= 0) : lx.nest[length(lx.nest) - 1]
    return old_style_declarator(lx, d, attrs, untyped) if (top.old_style && lx.kr_f >= 0)
    let ids = c_lr_identifier_list(lx.cp, d)
    let f = c_name_function(lx.cp.ast, d)
    let k = lx.at_end ? int(CTok.EOF) : lx.cp.unit.toks[lx.tok.index].kind
    let first = lx.decl_index == 0 && f >= 0 && asm_name < 0
    let shape = first && (ids < 0 || ids == f) && !c_lr_typedef_decl(lx)
    let body = k == int(CTok.LBRACE)
    let old_style = kr && shape && ids >= 0
    if (top.file && first && k == int(CTok.UNKNOWN)) {
        c_lr_fail(lx.cp, lx.tok.index, FN_BODY)
        return -1
    } elif (lx.tok.kind == int(CLrTok.BAD_BODY)) {
        if (!lx.cp.failed) {
            c_lr_failure(lx.cp, lx.tok.index, c_lr_semi_error(lx, lx.tok.index, "{c_where(lx.cp.unit, lx.tok.index)}: expected ';'"))
        }
        return -1
    } elif (untyped && !untyped_typed_end(lx, d, k)) {
        return c_lr_implicit_int(lx, d)
    } elif (shape && body && !top.file) {
        c_lr_refuse(lx.cp, lx.tok.index, "a nested function definition is not parsed")
        return -1
    } elif (ids >= 0 && !(shape && top.file && (body || old_style))) {
        c_lr_fail(lx.cp, lx.cp.ast.nodes[lx.cp.ast.nodes[ids].b].tok, PARAM_LIST_WITHOUT_TYPES)
        return -1
    } elif (body && !(shape && top.file)) {
        if (!lx.cp.failed) {
            c_lr_failure(lx.cp, lx.tok.index, c_lr_semi_error(lx, lx.tok.index, "{c_where(lx.cp.unit, lx.tok.index)}: expected ';'"))
        }
        return -1
    }
    if (ids >= 0 && (body || old_style)) {
        c_old_style_bind(lx.cp, c_declarator_name(lx.cp.ast, d))
    } else {
        let facts = decl_facts(lx, d, f)
        let is_function = facts == C_SPEC_FUNCTION
        let cls = decl_class(lx, facts)
        return -1 if (!c_lr_redeclared(lx, d, c_lr_binding(lx), cls))
        if (is_function) {
            c_declare_function(lx.cp, c_declarator_name(lx.cp.ast, d), c_lr_binding(lx))
        } else {
            c_declare(lx.cp, c_declarator_name(lx.cp.ast, d), c_lr_binding(lx), cls)
        }
        if (!empty(lx.nest) && lx.nest[length(lx.nest) - 1].kind == CLrNest.DECL) {
            lx.nest[length(lx.nest) - 1].name = -1
        }
    }
    let n = c_lr_node(lx.cp, CNode.INIT_DECL, c_lr_start(lx.cp, d), 0, d, -1, asm_name)
    lx.cp.ast.nodes[n].d = attrs
    if (body) {
        c_scope_open(lx.cp)
        // TEMPORARY - removed in stage 5 (the nest: the DECL bracket's pop at a body)
        lx.nest |> pop()
        return definition_open(lx, f) ? n : -1
    }
    return old_style_open(lx, f) ? n : -1 if (old_style)
    return n
}

//! False with clang's redefinition error at its name when declarator `d`'s name, declared as `binding` of
//! class `cls`, clashes with its binding in the innermost scope (`c_redefinition`), as the RD parser refuses it.
def c_lr_redeclared(var lx : CLrLexer; d : int; binding : CBinding; cls : CScopeClass) : bool =>
    redefined(lx, d, c_redefinition(lx.cp, c_declarator_name(lx.cp.ast, d), binding, false, cls))

//! The RD parser's error at the refused specifier word of the parameter being read (`CLrBracket.word`, which
//! the caller found set), as its action reduces it; the parameter's name stays due to bind.
[cold_path]
def c_lr_param_word_fail(var lx : CLrLexer) {
    let t = lx.nest[length(lx.nest) - 1].word
    c_lr_fail(lx.cp, t, c_parameter_word_text(lx.cp, t))
    c_lr_cut_at_held(lx)
}

// the refused specifier word of the parameter the top bracket reads once its specifiers ended (`CLrBracket.word`),
// -1 for none
def private param_word(lx : CLrLexer) : int {
    let last = length(lx.nest) - 1
    return -1 if (last < 0 || lx.nest[last].part != CLrItem.DECLARATOR)
    return lx.nest[last].word
}

// true past the error at the refused specifier word of the top bracket after specifier node `n`, an attribute or
// `_Alignas`: a bad byte after it (`param_word_before_bad_byte`), or the end of the attributes right after an
// old-style list's first token `_Noreturn` (`old_style_word`)
[cold_path]
def private word_after_node(var lx : CLrLexer; n : int) : bool {
    let kind = lx.cp.ast.nodes[n].kind
    return false if (kind != CNode.ATTRIBUTE && kind != CNode.SPEC_ALIGNAS_TYPE && kind != CNode.SPEC_ALIGNAS_EXPR)
    var next = lx.cp.ast.nodes[n].b + 1
    if (kind != CNode.ATTRIBUTE) {
        next = lx.cp.ast.nodes[n].tok + 1
        var depth = 0
        while (next < lx.cp.last) {
            depth += kind_at(lx, next) == int(CTok.LPAREN) ? 1 : kind_at(lx, next) == int(CTok.RPAREN) ? -1 : 0
            next++
            break if (depth == 0)
        }
    }
    let top = lx.nest[length(lx.nest) - 1]
    if (kind_at(lx, next) == int(CTok.UNKNOWN)) {
        param_word_before_bad_byte(lx, next)
        return true
    } elif (kind != CNode.ATTRIBUTE || !top.old_style || kind_at(lx, top.word) != int(CTok.NORETURN) || kind_at(lx, next) == int(CTok.ATTRIBUTE)) {
        return false
    }
    fail_at(lx, top.word, "'register' as a parameter's storage class", "")
    return true
}

// the error at the refused specifier word of a parameter whose specifiers a bad byte at token `next` ends, with
// an empty declarator: the word comes first, as the RD parser refuses it before the bad byte
[cold_path]
def private param_word_before_bad_byte(var lx : CLrLexer; next : int) {
    let w = lx.nest[length(lx.nest) - 1].word
    stop_at(lx, w, c_parameter_word_text(lx.cp, w), false)
    lx.cp.cut.y = next
}

//! False with clang's redefinition error at its name when parameter declarator `d`'s name is bound
//! in the prototype scope already, as the RD parser's parameter list refuses it once it has read the
//! attributes after the declarator.
def c_lr_param_redeclared(var lx : CLrLexer; d : int) : bool =>
    redefined(lx, d, c_parameter_redefinition(lx.cp, c_declarator_name_tok(lx.cp.ast, d)))

//! False with clang's redefinition error at name token `t` of an old-style identifier list when the list
//! from node `head` before it names it already, as the RD parser's identifier list refuses it past the name
//! (the reduce may run before the next token is read).
def c_lr_idlist_redeclared(var lx : CLrLexer; head, t : int) : bool {
    let text = c_identifier_list_redefinition(lx.cp, head, lx.cp.unit.toks[t].sym)
    return true if (empty(text))
    c_lr_fail(lx.cp, t, text)
    lx.cp.cut.y = t + 1
    return false
}

// false with redefinition error `text` at declarator `d`'s name unless `text` is empty
def private redefined(var lx : CLrLexer; d : int; text : string) : bool {
    return true if (empty(text))
    redefinition_raised(lx, d, text)
    return false
}

// redefinition error `text` raised at declarator `d`'s name - the missing `;` of a tag's definition before it instead
// (`c_tag_definition_unended`), an error set already kept - and the constructs before it cut at the held token
[cold_path]
def private redefinition_raised(var lx : CLrLexer; d : int; text : string) {
    let at = c_declarator_name_tok(lx.cp.ast, d)
    let unended = c_tag_definition_unended(lx.cp, at)
    if (!lx.cp.failed) {
        c_lr_failure(lx.cp, at, empty(unended) ? "{c_where(lx.cp.unit, at)}: {text}" : unended)
    }
    c_lr_cut_at_held(lx)
}

//! The constructs complete before the error end at the held token, where the RD parser's cursor
//! stands when it raises an error at a name it read before.
def c_lr_cut_at_held(var lx : CLrLexer) {
    lx.cp.cut.y = lx.tok.index
}

// the token the driver holds, the end of input's once the lexer reached it
def private held_token(lx : CLrLexer) : int => lx.at_end ? lx.cp.last : min(lx.tok.index, lx.cp.last)

let private FN_BODY = "expected function body after function declarator"

//! -1 with clang's error at the name of declarator `d`, whose declaration's specifiers hold no type
//! specifier (`IMPLICIT_INT`), the constructs before it cut at the held token.
def c_lr_implicit_int(var lx : CLrLexer; d : int) : int {
    c_lr_fail(lx.cp, c_declarator_name_tok(lx.cp.ast, d), IMPLICIT_INT)
    c_lr_cut_at_held(lx)
    return -1
}

// the untyped declaration's first declarator at file scope is a function declarator - its name's own
// (`c_name_function`), through parentheses - whose following token the grammar refused: clang reports that
// token before the missing type specifier, as for a typed declarator
def private untyped_typed_order(lx : CLrLexer) : bool {
    var at = length(lx.nest) - 1
    while (at >= 0 && lx.nest[at].kind != CLrNest.DECL) {
        at--
    }
    return false if (at < 0 || !lx.nest[at].file || lx.decl_index != 0 || old_style_pending(lx))
    let name = lx.untyped_name
    for (n in range(name + 1, length(lx.cp.ast.nodes))) {
        let node = lx.cp.ast.nodes[n]
        continue if (node.kind != CNode.D_FUNCTION)
        var inner = node.a
        while (inner >= 0 && lx.cp.ast.nodes[inner].kind == CNode.D_PAREN) {
            inner = lx.cp.ast.nodes[inner].a
        }
        return true if (inner == name)
    }
    return false
}

// the untyped declaration's first declarator `d` at file scope keeps a typed one's order (`untyped_typed_order`), its
// name's function declarator holds no identifier list, and token kind `k` after it - a prefix's end among them - is
// none a declarator ends at, as the RD parser's `typed_order` decides: no implicit-int error at its reduce
def private untyped_typed_end(lx : CLrLexer; d, k : int) : bool {
    return false if (k == int(CTok.SEMI) || k == int(CTok.COMMA) || k == int(CTok.ASSIGN) || k == int(CTok.ASM)
        || k == int(CTok.ATTRIBUTE) || k == int(CTok.LBRACE))
    return untyped_typed_order(lx) && c_lr_identifier_list(lx.cp, d) != c_name_function(lx.cp.ast, d)
}

//! The error of an untyped declaration whose function body the grammar read - `decl_head` refuses such a declarator
//! first (`old_style_declarator`, `c_lr_implicit_int`), so only a refusal it missed reaches here: the error already
//! raised, else clang's implicit-int error at the name the grammar recorded (`c_lr_untyped_name`).
[cold_path]
def c_lr_untyped_definition(var lx : CLrLexer) : string {
    if (!lx.cp.failed && lx.untyped_name >= 0) {
        c_lr_implicit_int(lx, lx.untyped_name)
    }
    return lx.cp.err
}

//! The member declarator `h` (`mhead`: start, declarator, width) checked in a member declaration whose
//! specifiers hold no type specifier (`untyped_mhead`): false with clang's implicit-int error at its name when it
//! is the declaration's first, whose name the grammar recorded (`c_lr_untyped_name`), or at the `:` of an unnamed
//! bit-field, which no named declarator comes before.
def c_lr_untyped_member(var lx : CLrLexer; h : int3) : bool {
    return true if (!c_lr_untyped_decl(lx))
    if (h.y < 0) {
        c_lr_fail(lx.cp, h.x, IMPLICIT_INT)
        c_lr_cut_at_held(lx)
        return false
    }
    return true if (lx.untyped_name < 0)
    let at = c_declarator_name_tok(lx.cp.ast, h.y)
    return true if (at != lx.cp.ast.nodes[lx.untyped_name].tok)
    c_lr_implicit_int(lx, h.y)
    return false
}

//! A parameter whose specifiers hold no type specifier (`untyped_phead`), its declarator `d` (-1: none)
//! read and its name bound as the RD parser binds it before it looks: false with clang's implicit-int error
//! at its name, or where an abstract one would hold it.
def c_lr_untyped_param(var lx : CLrLexer; d : int) : bool {
    if (d >= 0) {
        c_declare(lx.cp, c_declarator_name(lx.cp.ast, d), CBinding.ORDINARY)
        c_lr_param_bound(lx, d)
    }
    c_lr_fail(lx.cp, c_declarator_place(lx.cp.ast, d, held_token(lx)), IMPLICIT_INT)
    c_lr_cut_at_held(lx)
    return false
}

//! A parameter whose specifiers `s` (`untyped_phead`) hold no type specifier and no declarator follows, reduced on
//! the token after them: clang's `expected parameter declarator` at the parameter's first token when the
//! specifiers are attributes only, else `c_lr_untyped_param`'s error.
def c_lr_missing_param(var lx : CLrLexer; s : int4) : bool {
    return c_lr_untyped_param(lx, -1) if (!attributes_only(lx.cp.ast, s.x))
    c_lr_fail(lx.cp, c_lr_pack_start(lx.cp, s.w, 0), MISSING_PARAM)
    return false
}

//! A type name whose specifiers hold no type specifier, its abstract declarator `d` (-1: none) reduced on the
//! `)` or `,` after it (`untyped_thead`): false with clang's implicit-int error where `d` would hold a name.
def c_lr_untyped_type(var lx : CLrLexer; d : int) : bool {
    let k = kind_at(lx, held_token(lx))
    return true if (k != int(CTok.RPAREN) && k != int(CTok.COMMA))
    c_lr_fail(lx.cp, c_declarator_place(lx.cp.ast, d, held_token(lx)), IMPLICIT_INT)
    c_lr_cut_at_held(lx)
    return false
}

//! The specifiers of a type name from token `at` that hold no type specifier (`untyped_thead`), reduced on the
//! token past them: false with clang's `expected a type` there where `c_type_expected_at`.
def c_lr_untyped_thead(var lx : CLrLexer; at : int) : bool {
    return true if (!c_type_expected_at(lx.cp, at))
    c_lr_fail(lx.cp, held_token(lx), "expected a type")
    return false
}

//! The innermost open declaration's specifiers hold no type specifier (`untyped_head`).
def c_lr_untyped_decl(lx : CLrLexer) : bool => !empty(lx.decl_specs) && (lx.decl_specs[length(lx.decl_specs) - 1] & DECL_UNTYPED) != 0

//! The name node of the first declarator of the innermost untyped declaration, recorded by the grammar's
//! `ndirect` name actions for `c_lr_on_error`; -1 before it.
// TEMPORARY - removed in stage 5 (the nest: the DECL bracket's name and `kr_name`)
def c_lr_untyped_name(var lx : CLrLexer; t : int) : int {
    var at = length(lx.nest) - 1
    while (at > 0 && lx.nest[at].kind != CLrNest.DECL) {
        at--
    }
    if (at >= 0 && lx.nest[at].kind == CLrNest.DECL && !lx.nest[at].member) {
        if (!lx.nest[at].old_style) {
            lx.nest[at].name = t
        } elif (lx.kr_name < 0) {
            lx.kr_name = t
        }
    }
    let n = c_lr_node(lx.cp, CNode.D_NAME, t, 0, lx.cp.unit.toks[t].sym)
    if (lx.untyped_name < 0 && c_lr_untyped_decl(lx)) {
        lx.untyped_name = n
    }
    return n
}

//! The declaration list of the old-style definition whose function declarator is `f` begun at the
//! held token, its declarator's lookahead and the list's first token (`old_style_due`): the file
//! declaration's bracket replaced by the old-style declaration's with the state that token sets, unless
//! the scan replaced it at the end of input, and the parameter scope opened (`#c-lr-definitions`).
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-definitions")]
def private old_style_open(var lx : CLrLexer; f : int) : bool {
    // TEMPORARY - removed in stage 5 (the nest: the old-style bracket swap)
    let t = lx.tok.index
    if (!lx.nest[length(lx.nest) - 1].old_style) {
        lx.nest |> pop()
        old_style_bracket(lx, t)
    }
    c_scope_open(lx.cp)
    lx.kr_f = f
    return true
}

// token `t` of kind `k` starts an old-style definition's declaration list the list takes: a specifier word or a
// typedef name - never `__extension__`, which no declaration specifier list starts with (`old_style_bad_due`)
// TEMPORARY - removed in stage 5 (the nest: the old-style declaration brackets)
def private old_style_taken(lx : CLrLexer; t, k : int) : bool =>
    spec_word(k) || (k == int(CTok.IDENTIFIER) && c_lr_word(lx, t) == int(CLrTok.TYPEDEF_NAME))

// the terminal of token `t` of kind `k` where an old-style definition's declaration list starts and does not take
// it, as the old-style bracket's list start gives it: a word the RD parser refuses stopped at it (-1), else a kind
// no terminal has
// TEMPORARY - removed in stage 5 (the nest: the old-style declaration brackets)
def private old_style_refused(var lx : CLrLexer; t, k : int) : int {
    let what = refused_word(k)
    if (!empty(what)) {
        stop_at(lx, t, "{what} is not parsed", true)
        return -1
    }
    return k + UNKNOWN_KIND
}

// an old-style definition's declaration list, or its next declaration, starts at the held token, which the list
// does not take, before its bracket is pushed: the old-style bracket read in the place of the file declaration's
// bracket or the empty nest
// TEMPORARY - removed in stage 5 (the nest: the old-style declaration brackets)
def private old_style_pending(lx : CLrLexer) : bool =>
    lx.kr_at >= 0 && lx.kr_at == held_token(lx) && (lx.kr_f < 0 ? !empty(lx.nest) && !lx.nest[length(lx.nest) - 1].old_style : empty(lx.nest))

// the old-style declaration's bracket pushed for its first token `t`, a specifier read - or an attribute where the list
// wants its next declaration, pushed before the attribute is read (any other token's is `c_lr_kr_mark`'s)
// TEMPORARY - removed in stage 5 (the nest: the old-style declaration brackets)
def private old_style_bracket(var lx : CLrLexer; t : int) {
    lx.nest |> push(CLrBracket(kind = CLrNest.DECL, part = CLrItem.START, at = t, old_style = true, specs = true))
    lx.kr_name = -1
    lx.decl_index = 0
    lx.idlist_at = -1
    lx.decl_floor = t
}

//! The next declaration of an old-style definition's declaration list begun at the held token, as the grammar's
//! empty `kr_mark` before it reduces, before the token after it is scanned: its bracket pushed
//! (`#c-lr-definitions`).
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-definitions")]
// TEMPORARY - removed in stage 5 (the nest: the old-style declaration brackets)
def c_lr_kr_mark(var lx : CLrLexer) {
    old_style_bracket(lx, lx.tok.index) if (empty(lx.nest))
}

// true once an old-style declaration's specifier word `t`, combined with the storage classes before it by
// `c_lr_spec_word`, is kept as the RD parser's `old_style_word` keeps it: a storage class or `_Thread_local` in the
// declaration's bracket (`CLrBracket.word`) as a parameter's is, refused when its specifiers end; an `inline` or
// `_Noreturn` in `kr_word`, which outlives the bracket's pop at the `;` the first declarator may end at; a
// `_Noreturn` that is the list's first token refused after the attributes right after it, kept in the bracket until
// the last one (`word_after_node`); false with its error
[cold_path]
def private old_style_word(var lx : CLrLexer; t : int) : bool {
    let k = kind_at(lx, t)
    let last = length(lx.nest) - 1
    if (k == int(CTok.NORETURN) && t == lx.nest[last].at && kind_at(lx, t - 1) == int(CTok.RPAREN) && kind_at(lx, t + 1) == int(CTok.ATTRIBUTE)) {
        lx.nest[last].word = t
    } elif (k == int(CTok.NORETURN) && t == lx.nest[last].at && kind_at(lx, t - 1) == int(CTok.RPAREN)) {
        fail_at(lx, t, "'register' as a parameter's storage class", "")
        return false
    } elif (k > int(CTok.THREAD_LOCAL)) {
        lx.kr_word = c_parameter_word_with(lx.cp, lx.kr_word, t)
    } else {
        lx.nest[last].word = c_parameter_word_with(lx.cp, lx.nest[last].word, t)
    }
    return true
}

//! The specifiers of an old-style declaration whose bracket holds a refused storage class or `_Thread_local`
//! (`CLrBracket.word`) ended at the held token, as the grammar's `dspecs` or `untyped_head` reduces them: false with
//! the RD parser's error at it unless a `;` follows, which declares nothing.
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-definitions"), cold_path]
def c_lr_old_style_specs_end(var lx : CLrLexer) : bool {
    return true if (!lx.at_end && kind_at(lx, lx.tok.index) == int(CTok.SEMI))
    c_lr_param_word_fail(lx)
    return false
}

// the refused specifier word of the old-style declaration being read that the RD parser names where the driver
// refuses the held token with terminals `names` expected, -1 for none: the storage class or `_Thread_local` of the
// declaration's bracket, read when its specifiers ended with no reduce (a bad byte, the end of input); else an
// `inline` or `_Noreturn` (`kr_word`) once a declarator could end there
def private old_style_word_due(lx : CLrLexer; names : table<string; bool>) : int {
    let word = old_style_word_at(lx)
    return word if (word < 0 || word != lx.kr_word)
    return key_exists(names, "SEMI") && key_exists(names, "COMMA") ? word : -1
}

// the refused specifier word of the old-style declaration being read: its bracket's storage class or
// `_Thread_local`, else its `inline` or `_Noreturn` (`kr_word`); -1 for none
def private old_style_word_at(lx : CLrLexer) : int {
    let last = length(lx.nest) - 1
    return last >= 0 && lx.nest[last].old_style && lx.nest[last].word >= 0 ? lx.nest[last].word : lx.kr_word
}

// the RD parser's error at the old-style declaration's refused `inline` or `_Noreturn` (`kr_word`), cut where the
// RD parser stops: at the held token
[cold_path]
def private old_style_word_fail(var lx : CLrLexer) {
    c_lr_fail(lx.cp, lx.kr_word, c_parameter_word_text(lx.cp, lx.kr_word))
    lx.cp.cut.y = held_token(lx)
}

//! token `t` of kind `k` after an external declaration's first declarator whose identifier list closed right
//! before it starts an old-style definition's declaration list, as the RD parser's
//! `starts_definition` takes the token after such a declarator: any token but `;`, `,`, `=`, `{`,
//! an asm label, an attribute, a declarator suffix or a bad byte
def private old_style_due(lx : CLrLexer; t, k : int) : bool {
    return false if (empty(lx.nest) || lx.kr_f >= 0 || lx.idlist_at < 0 || lx.decl_index != 0 || c_lr_typedef_decl(lx))
    let top = lx.nest[length(lx.nest) - 1]
    return false if (top.kind != CLrNest.DECL || !top.file || lx.cp.unit.toks[t - 1].kind != int(CTok.RPAREN) || group_open(lx, top.at, t))
    return (k != int(CTok.SEMI) && k != int(CTok.COMMA) && k != int(CTok.ASSIGN) && k != int(CTok.LBRACE) && k != int(CTok.ASM)
        && k != int(CTok.ATTRIBUTE) && k != int(CTok.LPAREN) && k != int(CTok.LBRACKET) && k != int(CTok.UNKNOWN) && k != int(CTok.RPAREN))
}

// a `(` between token `from` and token `t` is not closed before `t`: the declarator a function declarator sits in is
// not complete there
[cold_path]
def private group_open(lx : CLrLexer; from, t : int) : bool {
    var depth = 0
    for (i in range(from, t)) {
        let k = kind_at(lx, i)
        depth += k == int(CTok.LPAREN) ? 1 : k == int(CTok.RPAREN) ? -1 : 0
    }
    return depth > 0
}

// the RD parser's error at a token `t` that ends an old-style definition's declaration list (`old_style_bad_due`),
// refused by the grammar: the body's absence at `t` where the list would start; else the first name of the identifier
// list no declaration typed, else the body's absence at `t` - its token and text
def private old_style_bad_byte(lx : CLrLexer; t : int) : tuple<at : int; text : string> {
    return (at = t, text = FN_BODY) if (lx.kr_f < 0)
    var listed = lx.cp.ast.nodes[lx.kr_f].b
    var untyped = -1
    while (listed >= 0) {
        untyped = lx.cp.ast.nodes[listed].b < 0 ? listed : untyped
        listed = lx.cp.ast.nodes[listed].next
    }
    return (at = t, text = FN_BODY) if (untyped < 0)
    let name = c_spelling(lx.cp.unit, lx.cp.ast.nodes[untyped].tok)
    return (at = lx.cp.ast.nodes[untyped].tok, text = "parameter '{name}' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int")
}

// the held token is a bad byte or `__extension__` where an old-style definition's declaration list wants its next
// declaration, or `__extension__` where the list would start: no declaration specifier list starts with either, so
// the list ends there
def private old_style_bad_due(lx : CLrLexer) : bool {
    return false if (lx.at_end)
    let k = kind_at(lx, lx.tok.index)
    return ((k == int(CTok.UNKNOWN) || k == int(CTok.EXTENSION)) && lx.kr_f >= 0 && empty(lx.nest)) || (k == int(CTok.EXTENSION) && old_style_pending(lx))
}

// every name of function declarator `f`'s identifier list typed by its declaration list; false with the RD
// parser's error at the body's `{`, the held token
// false with clang's redefinition error of an old-style definition's name at it once its declaration list is read
// (`c_old_style_redefinition`), the constructs before it cut at the `{`, as the RD parser's `definition` raises it
[cold_path]
def private old_style_redeclared(var lx : CLrLexer; f : int) : bool {
    let text = c_old_style_redefinition(lx.cp, c_declarator_name(lx.cp.ast, f))
    return true if (empty(text))
    lx.cp.body_at = lx.cp.last
    c_lr_fail(lx.cp, c_declarator_name_tok(lx.cp.ast, f), text)
    c_lr_cut_at_held(lx)
    return false
}

def private listed_typed(var lx : CLrLexer; f : int) : bool {
    var listed = lx.cp.ast.nodes[f].b
    var untyped = -1
    while (listed >= 0) {
        untyped = lx.cp.ast.nodes[listed].b < 0 ? listed : untyped
        listed = lx.cp.ast.nodes[listed].next
    }
    return true if (untyped < 0)
    lx.cp.body_at = lx.cp.last
    let name = c_symbol_text(lx.cp.unit, lx.cp.ast.nodes[untyped].a)
    c_lr_fail(lx.cp, lx.cp.ast.nodes[untyped].tok, "parameter '{name}' was not declared, defaults to 'int'; ISO C99 and later do not support implicit int")
    return false
}

//! An old-style declaration list's declaration `b` (`decl_body`: specifiers, declarators, first specifier) as its
//! `old_decl` reduces: false with the RD parser's error at its first specifier when it declares nothing - its `;`
//! read, not the end of a prefix standing for it.
def c_lr_old_decl(var lx : CLrLexer; b : int3) : bool {
    return true if (b.y >= 0 || lx.at_end)
    c_lr_fail(lx.cp, b.z, "declaration does not declare a parameter")
    return false
}

//! An old-style declaration list begun at the lookahead, as the grammar's `kr_start` reduces it before its first
//! declaration: false with the RD parser's error at the lookahead when the declarator before it ends in no
//! identifier list - a type name there is no declaration list's.
def c_lr_kr_start(var lx : CLrLexer) : bool {
    return true if (lx.kr_f >= 0 || lx.idlist_at >= 0)
    if (!lx.cp.failed) {
        c_lr_failure(lx.cp, lx.tok.index, c_lr_semi_error(lx, lx.tok.index, "{c_where(lx.cp.unit, lx.tok.index)}: expected ';'"))
    }
    return false
}

//! The body of the old-style definition whose declaration list was read, opened at its `{` - the lookahead of
//! the grammar's empty `kr_open` before the body, before the body's first token is scanned (`definition_open`);
//! false with the RD parser's error.
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-definitions")]
def c_lr_kr_open(var lx : CLrLexer) : bool {
    let f = lx.kr_f
    return false if (!listed_typed(lx, f) || !old_style_redeclared(lx, f))
    c_old_style_rescope(lx.cp, f)
    lx.kr_f = -1
    lx.kr_at = -1
    return definition_open(lx, f)
}

// the token the driver refused follows a complete declarator of an old-style declaration list - one whose name
// (`kr_name`) was read, outside any group the declarator opened, where a `;` could follow - the end of input
// outside a prefix included: the RD parser makes the declarator's checks before it looks for the `;`, so the grammar
// takes the token as that `;` and reduces the declarator, whose actions make them (`old_style_declarator_refused`)
def private old_style_declarator_ended(lx : CLrLexer; names : table<string; bool>) : bool {
    return false if (lx.kr_f < 0 || lx.kr_name < 0 || empty(lx.nest) || !key_exists(names, "SEMI"))
    let top = lx.nest[length(lx.nest) - 1]
    return top.kind == CLrNest.DECL && top.old_style
}

// clang's redefinition error of the name of the declarator the top declaration bracket read last, as the RD
// parser's `init_declarator` raises it before it reads the token after the declarator; "" for none
def private declarator_redefinition(lx : CLrLexer) : string {
    let last = length(lx.nest) - 1
    return "" if (last < 0 || lx.nest[last].kind != CLrNest.DECL || lx.nest[last].name < 0)
    let name = lx.nest[last].name
    let d = reduced_declarator(lx.cp.ast, name)
    var opened = name
    while (opened > 0 && kind_at(lx, opened - 1) == int(CTok.LPAREN)) {
        opened--
    }
    let storage = pointer_before(lx, opened) ? decl_storage(lx) & ~C_SPEC_FACTS : decl_storage(lx)
    let cls = decl_class(lx, d >= 0 ? c_type_facts(lx.cp.ast, d, storage) : 0)
    return c_declaration_redefinition(lx.cp, lx.cp.unit.toks[name].sym, c_lr_binding(lx), cls, c_spelling(lx.cp.unit, name))
}

// error `err` at token `t` is a redefinition of its name: another kind's, or the declarator's the top declaration
// bracket read last (`declarator_redefinition`)
def private redefinition_at(lx : CLrLexer; t : int; err : string) : bool {
    let redefinition = declarator_redefinition(lx)
    return ends_with(err, c_kind_redefinition(c_spelling(lx.cp.unit, t))) || (!empty(redefinition) && ends_with(err, ": {redefinition}"))
}

// the outermost declarator the grammar reduced over name token `t`, -1 where it reduced no name there
def private reduced_declarator(ast : CAst; t : int) : int {
    var top = length(ast.nodes) - 1
    while (top >= 0 && !(ast.nodes[top].kind == CNode.D_NAME && ast.nodes[top].tok == t)) {
        top--
    }
    for (at in range(top + 1, length(ast.nodes))) {
        let k = ast.nodes[at].kind
        if (top >= 0 && ast.nodes[at].a == top && (k == CNode.D_POINTER || k == CNode.D_ARRAY || k == CNode.D_FUNCTION || k == CNode.D_PAREN)) {
            top = at
        }
    }
    return top
}

// a named parameter whose declarator the grammar read but did not reduce before it refused the lookahead:
// the RD parser's error at the name, raised before it looks at that token - clang's implicit int when its
// specifiers hold no type specifier, else the redefinition when the prototype scope binds the name already;
// "" otherwise
def private param_declarator_error(lx : CLrLexer) : string {
    let last = length(lx.nest) - 1
    return "" if (last < 0 || lx.nest[last].kind != CLrNest.PARAMS || lx.nest[last].name < 0)
    return IMPLICIT_INT if (!lx.nest[last].name_typed)
    return c_parameter_redefinition(lx.cp, lx.nest[last].name)
}

//! The init-declarator of declarator `d` in an old-style definition's declaration list, as the RD
//! parser's `type_old_style_param` takes it: a refused `inline` or `_Noreturn` of the specifiers first, as
//! the RD parser's `old_style_start_refused` refuses it once the first declarator is read; clang's implicit-int
//! error when the specifiers hold no type specifier (`untyped`); the name typed in the identifier list once
//! (`old_style_param`), then bound; -1 with its error. No asm label stands here: the scan refuses one.
def private old_style_declarator(var lx : CLrLexer; d, attrs : int; untyped : bool) : int {
    if (lx.kr_word >= 0) {
        old_style_word_fail(lx)
        return -1
    }
    return c_lr_implicit_int(lx, d) if (untyped)
    let ids = c_lr_identifier_list(lx.cp, d)
    if (ids >= 0) {
        c_lr_fail(lx.cp, lx.cp.ast.nodes[lx.cp.ast.nodes[ids].b].tok, PARAM_LIST_WITHOUT_TYPES)
        return -1
    }
    let param = old_style_param(lx, c_lr_name_token(lx.cp, d))
    if (param.at >= 0) {
        c_lr_fail(lx.cp, param.at, param.text)
        return -1
    }
    return old_style_declarator_refused(lx) if (lx.at_end ? !lx.cp.prefix : !old_style_declarator_follows(kind_at(lx, lx.tok.index)))
    lx.kr_name = -1
    lx.cp.ast.nodes[param.entry].b = d
    c_declare(lx.cp, c_declarator_name(lx.cp.ast, d), c_lr_binding(lx))
    let n = c_lr_node(lx.cp, CNode.INIT_DECL, c_lr_start(lx.cp, d), 0, d, -1, -1)
    lx.cp.ast.nodes[n].d = attrs
    return n
}

// -1 with the RD parser's missing `;` at the held token - the end of input included - that `c_lr_on_error` took as
// the `;` after an old-style declarator (`old_style_declarator_ended`), once the declarator's checks passed
[cold_path]
def private old_style_declarator_refused(var lx : CLrLexer) : int {
    let t = held_token(lx)
    c_lr_failure(lx.cp, t, c_lr_semi_error(lx, t, "{c_where(lx.cp.unit, t)}: expected ';'"))
    return -1
}

// a token of kind `k` the grammar reduces an old-style declarator before: `;` or `,` - any other is a `=` the grammar
// reads as an initializer's, or one the driver refused and `c_lr_on_error` took as the `;` (`old_style_declarator_ended`)
def private old_style_declarator_follows(k : int) : bool => k == int(CTok.SEMI) || k == int(CTok.COMMA)

// the entry of the old-style definition's identifier list that the declarator named at token `at` types, as the RD
// parser's `type_old_style_param` checks it: else the RD parser's error at the name the list lacks or a
// declaration typed already, its token and text (`at` -1: none)
def private old_style_param(lx : CLrLexer; at : int) : tuple<entry : int; at : int; text : string> {
    let name = lx.cp.unit.toks[at].sym
    var param = lx.cp.ast.nodes[lx.kr_f].b
    while (param >= 0 && lx.cp.ast.nodes[param].a != name) {
        param = lx.cp.ast.nodes[param].next
    }
    let bound = !empty(c_parameter_redefinition(lx.cp, at))
    return (entry = param, at = -1, text = "") if (!bound && param >= 0 && lx.cp.ast.nodes[param].b < 0)
    let what = param < 0 && !bound ? "a name of the identifier list" : "a parameter declared once"
    return (entry = -1, at = at, text = "expected {what}, got '{c_spelling(lx.cp.unit, at)}'")
}

//! the token of the name declarator `d` declares
def c_lr_name_token(cp : CParser; d : int) : int {
    var at = d
    while (at >= 0 && cp.ast.nodes[at].kind != CNode.D_NAME) {
        at = cp.ast.nodes[at].a
    }
    return at >= 0 ? cp.ast.nodes[at].tok : -1
}


//! The body of the function definition whose function declarator is `f` opened at its `{`, the
//! lookahead of its declarator's reduction - before the body's first token is scanned: the
//! parameter scope, every name the prototype scope bound bound again in it (`c_parameters_declare`),
//! the declaration's bracket replaced by the body's block bracket, whose scope is the parameter scope
//! (C11 6.2.1p4), as the RD parser's `definition` and `compound` open them; false with the RD parser's error for an
//! identifier list's name no declaration typed (`#c-lr-definitions`).
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-definitions")]
def private definition_open(var lx : CLrLexer; f : int) : bool {
    let brace = lx.tok.index
    return false if ((lx.cp.ast.nodes[f].op == 2 && (!listed_typed(lx, f) || !old_style_redeclared(lx, f))) || !unbound_stars(lx.cp, f))
    c_parameters_declare(lx.cp, f)
    lx.cp.body_at = brace
    return false if (!enter_at(lx, brace))
    lx.nest |> push(CLrBracket(kind = CLrNest.BLOCK, fn = true, fp = lx.cp.fp, fp_state = lx.cp.fp_state, fp_eval = lx.cp.fp_eval_set))
    lx.fp_due = brace
    lx.block_at = brace
    lx.operand = true
    lx.cp.items |> push(brace + 1)
    return true
}

//! The pragma annotations at the cursor before an external declaration passed by, as the RD parser's
//! `pass_pragmas` passes them at file scope: pack, `align=` and `ms_struct` ones, floating-point ones
//! acted on at file scope (`float_control`'s push and pop taken), clang's error at the first it
//! refuses; true when one was passed or refused.
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-unit")]
def c_lr_file_pragmas(var cp : CParser) : bool {
    let at = cp.pos
    while (true) {
        let a = cp_kind(cp) == int(CTok.UNKNOWN) ? cp.unit.toks[cp.pos].annot : CAnnot.none
        break if (a != CAnnot.pack && a != CAnnot.fp && a != CAnnot.align && a != CAnnot.ms_struct)
        if (a == CAnnot.fp) {
            let entry = cp.unit.toks[cp.pos].annot_pragma
            let fp = cp.unit.pp.pragmas[entry].fp
            cp.fp_state = -1
            let err = (fp.control != PpFloatControl.none ? float_control_act(cp, fp, true)
                : cp.unit.pp.pragmas[entry].head == "STDC" ? stdc_act(cp, fp) : clang_fp_act(cp, fp))
            if (!empty(err)) {
                cp_stop(cp, err)
                return true
            }
        }
        cp.pos++
    }
    return cp.pos != at
}

//! The options in force kept for an external declaration's first token `t`, as the RD parser's
//! `fp_mark` keeps them.
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-unit")]
def c_lr_fp_mark(var cp : CParser; t : int) {
    if (cp.fp_state < 0) {
        cp.fp_states |> push(cp.fp)
        cp.fp_state = length(cp.fp_states) - 1
    }
    if (cp.fp_state != 0) {
        cp.fp_at[t] = cp.fp_state
    }
}

//! The file-scope asm at the cursor read whole to its `;` and refused, as the RD parser's
//! `file_scope_asm` reads it: clang's errors in it first - a qualifier, a missing `(`, a literal
//! that is no string, a wide or Unicode one, a missing `)` or `;`.
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-unit")]
def c_lr_file_scope_asm(var cp : CParser) {
    let at = cp.pos
    cp.pos++
    let k = cp_kind(cp)
    if (k == int(CTok.VOLATILE) || k == int(CTok.INLINE) || k == int(CTok.GOTO)) {
        cp_stop(cp, "meaningless '{c_spelling(cp.unit, cp.pos)}' on asm outside function")
        return
    }
    file_asm_take(cp, CTok.LPAREN, "expected '(' after 'asm'")
    if (!cp.failed) {
        file_asm_literal(cp)
    }
    file_asm_take(cp, CTok.RPAREN, "")
    if (!cp.failed && cp_kind(cp) != int(CTok.SEMI) && (!cp.prefix || cp_kind(cp) != int(CTok.EOF))) {
        c_lr_failure(cp, cp.pos, c_missing_semi(cp.unit, cp.pos, "after top-level asm block"))
        cp.pos = cp.last
    }
    file_asm_take(cp, CTok.SEMI, "")
    if (!cp.failed) {
        cp.pos = at
        cp_failure(cp, c_where(cp.unit, at), "a file-scope asm is not parsed")
        if (!empty(cp.refusal)) {
            cp.err = cp.refusal
        }
    }
}

// the RD parser's `take` of punctuator `k` in a file-scope asm, `clang` its text at a bad byte; a `;` right before
// the `)` is clang's error at the `;`, a prefix's end stands for `k` - a closer, never the `(` after `asm`
def private file_asm_take(var cp : CParser; k : CTok; clang : string) {
    return if (cp.failed || cp_accept(cp, k) || (cp.prefix && cp_kind(cp) == int(CTok.EOF) && k != CTok.LPAREN))
    if (k == CTok.LPAREN || (cp_kind(cp) == int(CTok.UNKNOWN) && !empty(clang))) {
        cp_stop(cp, clang)
        return
    } elif (k == CTok.RPAREN && cp_kind(cp) == int(CTok.SEMI) && cp.unit.toks[min(cp.pos + 1, cp.last)].kind == int(CTok.RPAREN)) {
        cp_stop(cp, "unexpected ';' before ')'")
        return
    } elif (k == CTok.RPAREN) {
        cp_stop(cp, c_missing_rparen(cp, cp.pos))
        return
    }
    cp_fail(cp, "'{c_kind_name(int(k))}'")
}

// the adjacent string literals of a file-scope asm, as the RD parser's `asm_literal` reads them
def private file_asm_literal(var cp : CParser) {
    if (cp_kind(cp) != int(CTok.STRING_LITERAL)) {
        if (cp_kind(cp) == int(CTok.UNKNOWN)) {
            cp_stop(cp, "expected string literal in 'asm'")
        } else {
            cp_fail(cp, "a string literal")
        }
        return
    }
    var prefix = 0
    var widest = 0
    while (cp_kind(cp) == int(CTok.STRING_LITERAL)) {
        let own = c_lr_literal_prefix(cp, cp.pos)
        if (own != 0 && prefix != 0 && own != prefix) {
            cp_stop(cp, "unsupported non-standard concatenation of string literals")
            return
        }
        prefix = own != 0 ? own : prefix
        widest = max(widest, own)
        cp.pos++
    }
    if (widest != 0) {
        cp_stop(cp, "cannot use {widest == 4 ? "wide" : "unicode"} string literal in 'asm'")
    }
}

//! The function definition node of the declaration that starts at token `at` (`extension` 1 after
//! `__extension__`), its specifiers `specs`, init-declarator `id` and body `body`, as the RD parser's
//! `definition` builds it.
def c_lr_definition(var cp : CParser; at, extension, specs, id, body : int) : int {
    let n = c_lr_node(cp, CNode.FUNC_DEF, at, extension, specs, id, -1)
    cp.ast.nodes[n].d = body
    return n
}

// a block item of a function body starts at token `t` after a token of kind `prev`, in a block of
// a function body, `due` whether a statement starts there: the innermost compound statement's item
// start kept in `items`, as the RD parser's `compound` keeps it for the cut at an error
def private body_item(var lx : CLrLexer; t, prev : int; due : bool) {
    return if (empty(lx.cp.items))
    let after_item = prev == int(CTok.LBRACE) || prev == int(CTok.SEMI) || prev == int(CTok.RBRACE)
    let in_frame = !empty(lx.frames) && lx.frames[length(lx.frames) - 1].level == length(lx.nest)
    return if (!due || !after_item || (t == lx.pass_end && lx.pass_label) || in_frame)
    lx.cp.items[length(lx.cp.items) - 1] = t
}

//! false with clang's error at the first `[*]` in a parameter of definition function declarator
//! `f`, as the RD parser's `unbound_star` places it: at the parameter's name, at the first bracket
//! of an abstract declarator, or at the `[*]` itself
def private unbound_stars(var cp : CParser; f : int) : bool {
    return true if (cp.ast.nodes[f].op == 2)
    var param = cp.ast.nodes[f].b
    while (param >= 0) {
        let d = cp.ast.nodes[param].b
        var star = -1
        var at = d
        while (at >= 0) {
            let n = cp.ast.nodes[at]
            star = star < 0 && n.kind == CNode.D_ARRAY && (n.op & 2) != 0 ? n.d : star
            at = n.kind == CNode.D_NAME ? -1 : n.a
        }
        if (star >= 0) {
            var t = c_declarator_name_tok(cp.ast, d)
            at = d
            while (t < 0 && at >= 0) {
                let n = cp.ast.nodes[at]
                t = n.kind == CNode.D_ARRAY && n.a < 0 ? n.d : -1
                at = n.a
            }
            c_lr_fail(cp, t < 0 ? star : t, "variable length array must be bound in function definition")
            cp.body_at = cp.last
            return false
        }
        param = cp.ast.nodes[param].next
    }
    return true
}

//! The RD parser's `array_context` check of declarator `d` where a declaration's declarator is read:
//! a parameter's outermost-array rule in an old-style declaration list, else a declaration's.
def c_lr_dtor_context(var lx : CLrLexer; d : int) : bool {
    let old_style = lx.kr_f >= 0 && (empty(lx.nest) || lx.nest[length(lx.nest) - 1].old_style)
    return c_lr_array_context(lx.cp, d) if (!old_style)
    return true if (lx.kr_word >= 0)
    return false if (!c_lr_param_array_context(lx.cp, d))
    var at = d
    while (at >= 0) {
        let n = lx.cp.ast.nodes[at]
        if (n.kind == CNode.D_ARRAY && (n.op & 2) != 0) {
            c_lr_failure(lx.cp, n.d, "{c_where(lx.cp.unit, n.d)}: star modifier used outside of function prototype")
            return false
        }
        at = n.kind == CNode.D_NAME ? -1 : n.a
    }
    return true
}
