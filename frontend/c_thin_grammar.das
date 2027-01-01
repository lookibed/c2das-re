options gen2
options indenting = 4

module c_thin_grammar public

require bison/bison_macro public
require c_thin_errors public

//! The thin LR mode's grammar: C's expressions, simple declarations, function bodies and the statements of its class.
[arch(at="ARCHITECTURE_THIN.md#c-thin-class"),
 bison(tokens = CLrTok, lexer = c_thin_scan, on_error = c_thin_on_error, state_items = "c_thin_items", end_before = true, positions = false, default_reduction = "consistent", expected = 1, expected_rr = 0, stack_reserve = 256)]
def c_thin_parse(var p : CThinParser) : int {  // nolint:STYLE038 - a grammar is one rule list by construction
    prec_nonassoc("ATOMIC")
    prec_nonassoc("LPAREN")
    rule("start", "expr") <| $(v : int) => v
    rule("start", "CONST_START level cond") <| $(t : CLrToken; v : int) => c_lr_leave(p.lexer.cp, v)
    rule("start", "ASSIGN_START assign") <| $(t : CLrToken; v : int) => v
    rule("start", "TYPE_START level type_name") <| $(t : CLrToken; v : int) => v
    rule("start", "DECL_START declaration") <| $(t : CLrToken; v : int) => v
    rule("simple", "SEMI") <| $(t : CLrToken) => c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.NULL_STMT, t.index), t)
    rule("simple", "expr SEMI") <| $(e : int; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.EXPR_STMT, c_lr_start(p.lexer.cp, e), 0, e)
    rule("simple", "goto_kw IDENTIFIER SEMI") <| $(k : CLrToken; n : CLrToken; t : CLrToken) => c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.GOTO, k.index, 0, p.lexer.cp.unit.toks[n.index].sym), n.index)
    rule("simple", "goto_kw TYPEDEF_NAME SEMI") <| $(k : CLrToken; n : CLrToken; t : CLrToken) => c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.GOTO, k.index, 0, p.lexer.cp.unit.toks[n.index].sym), n.index)
    rule("simple", "CONTINUE SEMI") <| $(k : CLrToken; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.CONTINUE, k.index)
    rule("simple", "BREAK SEMI") <| $(k : CLrToken; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.BREAK, k.index)
    rule("simple", "RETURN SEMI") <| $(k : CLrToken; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.RETURN, k.index, 0, -1)
    rule("statement", "simple") <| $(s : int) => s
    rule("statement", "if_stmt") <| $(s : int) => s
    rule("if_stmt", "IF LPAREN expr_next RPAREN secondary branch_end") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int) => c_lr_node(p.lexer.cp, CNode.IF, k.index, 0, e, s)
    rule("if_stmt", "IF LPAREN expr_next RPAREN secondary branch_end ELSE else_start if_stmt") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int; x : CLrToken; o : int) => c_lr_node(p.lexer.cp, CNode.IF, k.index, 0, e, s, o)
    rule("if_stmt", "IF LPAREN expr_next RPAREN secondary branch_end ELSE else_start level else_labelled") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int; x : CLrToken; o : int) => c_lr_node(p.lexer.cp, CNode.IF, k.index, 0, e, s, c_lr_leave(p.lexer.cp, o))
    rule("branch_end", "") <| $() {
        c_thin_suspend(p.lexer)
    }
    rule("else_start", "") <| $() {
        c_thin_resume(p.lexer)
    }
    rule("secondary", "level_next labelled") <| $(s : int) => c_lr_leave(p.lexer.cp, s)
    rule("else_labelled", "simple") <| $(s : int) => s
    rule("else_labelled", "label labelled") <| $(l : int2; s : int) => c_thin_labelled(p.lexer.cp, l, s)
    rule("simple", "WHILE LPAREN expr_next RPAREN secondary") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int) => c_lr_node(p.lexer.cp, CNode.WHILE, k.index, 0, e, s)
    rule("simple", "DO secondary do_tail WHILE LPAREN expr_next RPAREN SEMI") <| $(k : CLrToken; s : int; w : CLrToken; l : CLrToken; e : int; r : CLrToken; t : CLrToken) => c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.DO, k.index, 0, s, e), r)
    rule("do_tail", "") <| $() {
        c_thin_do_tail(p.lexer)
    }
    rule("simple", "FOR LPAREN for_part for_part for_step secondary") <| $(k : CLrToken; l : CLrToken; i : int; c : int; e : int; s : int) => c_lr_for(p.lexer.cp, k, i, c, e, s)
    rule("simple", "FOR LPAREN for_decl for_part for_step secondary") <| $(k : CLrToken; l : CLrToken; i : int; c : int; e : int; s : int) => c_thin_statement_close(p.lexer, c_lr_for(p.lexer.cp, k, i, c, e, s))
    rule("goto_kw", "GOTO") <| $(t : CLrToken) => c_thin_keyword(p.lexer, t, "a goto statement")
    rule("switch_kw", "SWITCH") <| $(t : CLrToken) => c_thin_keyword(p.lexer, t, "a switch statement")
    rule("case_kw", "CASE") <| $(t : CLrToken) => c_thin_keyword(p.lexer, t, "a case label")
    rule("default_kw", "DEFAULT") <| $(t : CLrToken) => c_thin_keyword(p.lexer, t, "a default label")
    rule("for_decl", "for_scope unextended") <| $(d : int) => d
    rule("for_decl", "level EXTENSION level for_extended") <| $(e : CLrToken; d : int) => c_thin_outside(p.lexer, e, "a declaration after __extension__ in a for loop")
    rule("for_extended", "for_scope unextended") <| $(d : int) => d
    rule("for_extended", "EXTENSION level for_extended") <| $(e : CLrToken; d : int) => d
    rule("for_scope", "") <| $() {
        c_thin_statement_open(p.lexer)
    }
    rule("simple", "goto_kw STAR expr_next SEMI") <| $(k : CLrToken; star : CLrToken; e : int; t : CLrToken) : int {
        c_lr_refuse(p.lexer.cp, star.index, "a computed goto (goto *) is not parsed")
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("for_part", "SEMI") <| $(t : CLrToken) => -1
    rule("for_part", "expr SEMI") <| $(e : int; t : CLrToken) => e
    rule("for_step", "RPAREN") <| $(t : CLrToken) => -1
    rule("for_step", "expr RPAREN") <| $(e : int; t : CLrToken) => e
    rule("simple", "compound")
    rule("labelled", "statement")
    rule("labelled", "label labelled") <| $(l : int2; s : int) => c_thin_labelled(p.lexer.cp, l, s)
    rule("block_item", "statement")
    rule("block_item", "unextended")
    rule("block_item", "level EXTENSION level ext_decl") <| $(e : CLrToken; d : int) => c_thin_outside(p.lexer, e, "a declaration after __extension__ in a block")
    rule("ext_decl", "unextended")
    rule("ext_decl", "EXTENSION level ext_decl") <| $(e : CLrToken; d : int) => d
    rule("block_item", "label block_item") <| $(l : int2; s : int) => c_thin_labelled(p.lexer.cp, l, s)
    rule("last_labels", "label") <| $(l : int2) => c_thin_labelled(p.lexer.cp, l, -1)
    rule("last_labels", "label last_labels") <| $(l : int2; s : int) => c_thin_labelled(p.lexer.cp, l, s)
    rule("label", "level IDENTIFIER COLON") <| $(n : CLrToken; c : CLrToken) => c_thin_label(p.lexer, n, c, 1)
    rule("label", "TYPEDEF_NAME COLON") <| $(n : CLrToken; c : CLrToken) => c_thin_label(p.lexer, n, c, 0)
    rule("label", "case_kw level_next cond COLON") <| $(k : CLrToken; v : int; c : CLrToken) => int2(c_lr_node(p.lexer.cp, CNode.CASE, k.index, 0, c_lr_leave(p.lexer.cp, v)), c.index)
    rule("label", "case_kw level_next cond ELLIPSIS level_next cond COLON") <| $(k : CLrToken; v : int; e : CLrToken; w : int; c : CLrToken) => int2(c_lr_node(p.lexer.cp, CNode.CASE, k.index, 0, v, c_lr_leave(p.lexer.cp, w, 2)), c.index)
    rule("label", "default_kw COLON") <| $(k : CLrToken; c : CLrToken) => int2(c_lr_node(p.lexer.cp, CNode.DEFAULT, k.index), c.index)
    rule("block_open", "LBRACE") <| $(l : CLrToken) => c_thin_block_open(p.lexer, l.index)
    rule("compound", "block_open block_end") <| $(o : int2; b : int2) => c_thin_block(p.lexer, o, b)
    rule("block_end", "RBRACE") <| $(r : CLrToken) => int2(-1, r.index)
    rule("block_end", "block_items RBRACE") <| $(items : int2; r : CLrToken) => int2(items.x, r.index)
    rule("block_end", "last_labels RBRACE") <| $(n : int; r : CLrToken) => int2(n, r.index)
    rule("block_end", "block_items last_labels RBRACE") <| $(items : int2; n : int; r : CLrToken) => int2(c_lr_append(p.lexer.cp, items, n).x, r.index)
    rule("block_items", "block_item") <| $(n : int) => c_lr_append(p.lexer.cp, int2(-1, -1), n)
    rule("block_items", "block_items block_item") <| $(l : int2; n : int) => c_lr_append(p.lexer.cp, l, n)
    rule("simple", "switch_kw LPAREN expr_next RPAREN labelled") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int) => c_lr_node(p.lexer.cp, CNode.SWITCH, k.index, 0, e, s)
    rule("simple", "RETURN expr SEMI") <| $(k : CLrToken; e : int; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.RETURN, k.index, 0, e)
    rule("expr", "assign")
    rule("expr", "expr COMMA assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_node(p.lexer.cp, CNode.BINARY, c_lr_start(p.lexer.cp, a), int(CTok.COMMA), a, b, t.index)
    }
    rule("expr_next", "assign_next")
    rule("expr_next", "expr_next COMMA assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_node(p.lexer.cp, CNode.BINARY, c_lr_start(p.lexer.cp, a), int(CTok.COMMA), a, b, t.index)
    }
    rule("level", "") <| $() {
        c_thin_enter(p.lexer, p.lexer.tok.index)
    }
    rule("level_next", "") <| $() {
        c_thin_enter(p.lexer, p.lexer.tok.index + 1)
    }
    rule("cast_level", "") <| $() {
        c_thin_enter_cast(p.lexer)
    }
    rule("assign", "level assignment") <| $(v : int) => v
    rule("assign_next", "level_next assignment") <| $(v : int) => v
    rule("assignment", "cond") <| $(v : int) => c_lr_leave(p.lexer.cp, v)
    rule("assignment", "cond ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond MUL_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond DIV_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond MOD_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond ADD_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond SUB_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond SHL_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond SHR_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond AND_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond XOR_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assignment", "cond OR_ASSIGN assign_next") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("cond", "lor")
    rule("cond", "lor QUESTION expr COLON level_next cond") <| $(c : int; q : CLrToken; a : int; k : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.COND, c_lr_start(p.lexer.cp, c), 0, c, a, b))
    }
    rule("cond", "lor QUESTION COLON level_next cond") <| $(c : int; q : CLrToken; k : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.COND, c_lr_start(p.lexer.cp, c), 0, c, -1, b))
    }
    rule("lor", "land")
    rule("lor", "lor OR_OR land") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("land", "bor")
    rule("land", "land AND_AND bor") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("bor", "bxor")
    rule("bor", "bor PIPE bxor") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("bxor", "band")
    rule("bxor", "bxor CARET band") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("band", "eq")
    rule("band", "band AMP eq") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("eq", "rel")
    rule("eq", "eq EQ rel") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("eq", "eq NE rel") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("rel", "shift")
    rule("rel", "rel LESS shift") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("rel", "rel GREATER shift") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("rel", "rel LE shift") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("rel", "rel GE shift") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("shift", "add")
    rule("shift", "shift SHL add") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("shift", "shift SHR add") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("add", "mul")
    rule("add", "add PLUS mul") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("add", "add MINUS mul") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("mul", "cast")
    rule("mul", "mul STAR cast") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("mul", "mul SLASH cast") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("mul", "mul PERCENT cast") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_binary(p.lexer.cp, a, t, b)
    }
    rule("cast", "unary")
    rule("cast", "LPAREN cast_level type_name RPAREN cast") <| $(l : CLrToken; t : int; r : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.CAST, l.index, 0, t, e))
    }
    rule("unary", "postfix") <| $(v : int2) => c_lr_leave(p.lexer.cp, v.x, v.y)
    rule("unary", "prefixed")
    rule("sized", "sized_postfix") <| $(v : int) => v
    rule("sized", "prefixed")
    rule("prefixed", "INC level unary") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("prefixed", "DEC level unary") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("prefixed", "AMP level cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("prefixed", "STAR level cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("prefixed", "PLUS level cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("prefixed", "MINUS level cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("prefixed", "TILDE level cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("prefixed", "EXCLAIM level cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("prefixed", "EXTENSION level cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.EXTENSION, t.index, 0, e))
    }
    rule("prefixed", "SIZEOF level sized") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.SIZEOF_EXPR, t.index, 0, e))
    }
    rule("prefixed", "SIZEOF level LPAREN level type_name RPAREN") <| $(t : CLrToken; l : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.SIZEOF_TYPE, t.index, 0, n), r))
    }
    rule("prefixed", "ALIGNOF level sized") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ALIGNOF_EXPR, t.index, t.kind, e))
    }
    rule("prefixed", "ALIGNOF level LPAREN level type_name RPAREN") <| $(t : CLrToken; l : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ALIGNOF_TYPE, t.index, t.kind, n), r))
    }
    rule("prefixed", "GNU_ALIGNOF level sized") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ALIGNOF_EXPR, t.index, t.kind, e))
    }
    rule("prefixed", "GNU_ALIGNOF level LPAREN level type_name RPAREN") <| $(t : CLrToken; l : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ALIGNOF_TYPE, t.index, t.kind, n), r))
    }
    rule("prefixed", "AND_AND") <| $(t : CLrToken) : int {
        bison_refuse(p, "a label address (&&label) is not parsed")
        return -1
    }
    rule("postfix", "primary") <| $(v : int) => int2(v, 0)
    rule("postfix", "LPAREN cast_level type_name RPAREN init_list") <| $(l : CLrToken; t : int; r : CLrToken; list : int) : int2 {
        return int2(c_lr_node(p.lexer.cp, CNode.COMPOUND_LITERAL, l.index, 0, t, list), 1)
    }
    rule("postfix", "postfix LBRACKET expr_next RBRACKET") <| $(a : int2; l : CLrToken; i : int; r : CLrToken) : int2 {
        return int2(c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.INDEX, c_lr_start(p.lexer.cp, a.x), 0, a.x, i)), a.y)
    }
    rule("postfix", "postfix LPAREN RPAREN") <| $(a : int2; l : CLrToken; r : CLrToken) : int2 {
        return int2(c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.CALL, c_lr_start(p.lexer.cp, a.x), 0, a.x, -1)), a.y)
    }
    rule("postfix", "postfix LPAREN args RPAREN") <| $(a : int2; l : CLrToken; args : int2; r : CLrToken) : int2 {
        return int2(c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.CALL, c_lr_start(p.lexer.cp, a.x), 0, a.x, args.x)), a.y)
    }
    rule("postfix", "postfix PERIOD member_name") <| $(a : int2; t : CLrToken; m : CLrToken) : int2 {
        return int2(c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.MEMBER, c_lr_start(p.lexer.cp, a.x), t.kind, a.x, p.lexer.cp.unit.toks[m.index].sym, m.index), m.index), a.y)
    }
    rule("postfix", "postfix ARROW member_name") <| $(a : int2; t : CLrToken; m : CLrToken) : int2 {
        return int2(c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.MEMBER, c_lr_start(p.lexer.cp, a.x), t.kind, a.x, p.lexer.cp.unit.toks[m.index].sym, m.index), m.index), a.y)
    }
    rule("postfix", "postfix INC") <| $(a : int2; t : CLrToken) : int2 {
        return int2(c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.POSTFIX, c_lr_start(p.lexer.cp, a.x), t.kind, a.x, -1, t.index), t.index), a.y)
    }
    rule("postfix", "postfix DEC") <| $(a : int2; t : CLrToken) : int2 {
        return int2(c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.POSTFIX, c_lr_start(p.lexer.cp, a.x), t.kind, a.x, -1, t.index), t.index), a.y)
    }
    rule("sized_postfix", "primary") <| $(v : int) => v
    rule("sized_postfix", "LPAREN level type_name RPAREN init_list") <| $(l : CLrToken; t : int; r : CLrToken; list : int) : int {
        return c_lr_node(p.lexer.cp, CNode.COMPOUND_LITERAL, l.index, 0, t, list)
    }
    rule("sized_postfix", "sized_postfix LBRACKET expr_next RBRACKET") <| $(a : int; l : CLrToken; i : int; r : CLrToken) : int {
        return c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.INDEX, c_lr_start(p.lexer.cp, a), 0, a, i))
    }
    rule("sized_postfix", "sized_postfix LPAREN RPAREN") <| $(a : int; l : CLrToken; r : CLrToken) : int {
        return c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.CALL, c_lr_start(p.lexer.cp, a), 0, a, -1))
    }
    rule("sized_postfix", "sized_postfix LPAREN args RPAREN") <| $(a : int; l : CLrToken; args : int2; r : CLrToken) : int {
        return c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.CALL, c_lr_start(p.lexer.cp, a), 0, a, args.x))
    }
    rule("sized_postfix", "sized_postfix PERIOD member_name") <| $(a : int; t : CLrToken; m : CLrToken) : int {
        return c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.MEMBER, c_lr_start(p.lexer.cp, a), t.kind, a, p.lexer.cp.unit.toks[m.index].sym, m.index), m.index)
    }
    rule("sized_postfix", "sized_postfix ARROW member_name") <| $(a : int; t : CLrToken; m : CLrToken) : int {
        return c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.MEMBER, c_lr_start(p.lexer.cp, a), t.kind, a, p.lexer.cp.unit.toks[m.index].sym, m.index), m.index)
    }
    rule("sized_postfix", "sized_postfix INC") <| $(a : int; t : CLrToken) : int {
        return c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.POSTFIX, c_lr_start(p.lexer.cp, a), t.kind, a, -1, t.index), t.index)
    }
    rule("sized_postfix", "sized_postfix DEC") <| $(a : int; t : CLrToken) : int {
        return c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.POSTFIX, c_lr_start(p.lexer.cp, a), t.kind, a, -1, t.index), t.index)
    }
    rule("member_name", "IDENTIFIER") <| $(t : CLrToken) => t
    rule("member_name", "TYPEDEF_NAME") <| $(t : CLrToken) => t
    rule("args", "assign") <| $(e : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), e)
    }
    rule("args", "args COMMA assign_next") <| $(l : int2; c : CLrToken; e : int) : int2 {
        return c_lr_append(p.lexer.cp, l, e)
    }
    rule("primary", "IDENTIFIER") <| $(t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.IDENT, t.index, 0, p.lexer.cp.unit.toks[t.index].sym)
    }
    rule("primary", "INT_CONSTANT") <| $(t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.INT, t.index, 0, t.index)
    }
    rule("primary", "FLOAT_CONSTANT") <| $(t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.FLOAT, t.index, 0, t.index)
    }
    rule("primary", "CHAR_CONSTANT") <| $(t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.CHAR, t.index, 0, t.index)
    }
    rule("primary", "FUNC_NAME") <| $(t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.FUNC_NAME, t.index, 0, t.index)
    }
    rule("primary", "strings") <| $(s : int3) : int {
        return c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.STRING, s.x, 0, s.x, s.y), s.x + s.y - 1)
    }
    rule("strings", "STRING_LITERAL") <| $(t : CLrToken) : int3 {
        return int3(t.index, 1, c_lr_literal_prefix(p.lexer.cp, t.index))
    }
    rule("strings", "strings STRING_LITERAL") <| $(s : int3; t : CLrToken) : int3 {
        let own = c_lr_literal_prefix(p.lexer.cp, t.index)
        if (own != 0 && s.z != 0 && own != s.z) {
            bison_refuse(p, "unsupported non-standard concatenation of string literals", 2)
        }
        return int3(s.x, s.y + 1, own != 0 ? own : s.z)
    }
    rule("primary", "LPAREN expr RPAREN") <| $(l : CLrToken; e : int; r : CLrToken) : int {
        return c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.PAREN, l.index, 0, e))
    }
    rule("primary", "LPAREN LBRACE") <| $(l : CLrToken; b : CLrToken) => c_thin_outside(p.lexer, b, "a statement expression")
    rule("primary", "VA_ARG LPAREN assign_next COMMA level_next type_name RPAREN") <| $(k : CLrToken; l : CLrToken; e : int; c : CLrToken; t : int; r : CLrToken) : int {
        return c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.VA_ARG, k.index, 0, e, t), r)
    }
    rule("primary", "TYPES_COMPATIBLE LPAREN level_next type_name COMMA level_next type_name RPAREN") <| $(k : CLrToken; l : CLrToken; a : int; c : CLrToken; b : int; r : CLrToken) : int {
        return c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.TYPES_COMPATIBLE, k.index, 0, a, b), r)
    }
    rule("primary", "OFFSETOF LPAREN level_next type_name COMMA member_name offset_path RPAREN") <| $(k : CLrToken; l : CLrToken; t : int; c : CLrToken; m : CLrToken; path : int2; r : CLrToken) : int {
        let first = c_lr_node(p.lexer.cp, CNode.DESIG_FIELD, m.index, 0, p.lexer.cp.unit.toks[m.index].sym)
        let whole = c_lr_append(p.lexer.cp, c_lr_append(p.lexer.cp, int2(-1, -1), first), path.x)
        return c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.OFFSETOF, k.index, 0, t, whole.x), r)
    }
    rule("offset_path", "") <| $() => int2(-1, -1)
    rule("offset_path", "offset_path designator") <| $(l : int2; d : int) : int2 {
        return c_lr_append(p.lexer.cp, l, d)
    }
    rule("designator", "PERIOD member_name") <| $(d : CLrToken; m : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.DESIG_FIELD, d.index, 0, p.lexer.cp.unit.toks[m.index].sym)
    }
    rule("designator", "LBRACKET level_next cond RBRACKET") <| $(l : CLrToken; e : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.DESIG_INDEX, l.index, 0, e, -1))
    }
    rule("init_list", "LBRACE") <| $(l : CLrToken) => c_thin_outside(p.lexer, l, "an initializer list")
    rule("initializer", "assign") <| $(v : int) => v
    rule("initializer", "init_list") <| $(v : int) => v
    rule("type_name", "type_specs") <| $(s : int4) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.TYPE_NAME, s.w, 0, s.x, -1))
    }
    rule("type_name", "type_specs abstract") <| $(s : int4; d : int) : int {
        if (!c_lr_array_context(p.lexer.cp, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.TYPE_NAME, s.w, 0, s.x, d))
    }
    rule("nots", "qualifier") <| $(t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, int4(-1, -1, 0, -1), t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("nots", "nots qualifier") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("nots", "storage_word") <| $(t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, int4(-1, -1, 0, -1), t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("nots", "nots storage_word") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs", "type_kw") <| $(t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, int4(-1, -1, 0, -1), t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs", "nots type_kw") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs", "spec_tag") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("specs", "nots spec_tag") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("specs", "spec_typedef") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("specs", "nots spec_typedef") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("specs", "specs type_kw") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs", "specs spec_tag") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("specs", "specs qualifier") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs", "specs storage_word") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("nots_na", "qualifier") <| $(t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, int4(-1, -1, 0, -1), t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("nots_na", "nots_na qualifier") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("nots_na", "storage_word") <| $(t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, int4(-1, -1, 0, -1), t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("nots_na", "nots_na storage_word") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs_na", "type_kw") <| $(t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, int4(-1, -1, 0, -1), t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs_na", "nots_na type_kw") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs_na", "spec_tag") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("specs_na", "nots_na spec_tag") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("specs_na", "spec_typedef") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("specs_na", "nots_na spec_typedef") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("specs_na", "specs_na type_kw") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs_na", "specs_na spec_tag") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("specs_na", "specs_na qualifier") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("specs_na", "specs_na storage_word") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("type_nots", "qualifier") <| $(t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, int4(-1, -1, 0, -1), t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("type_nots", "type_nots qualifier") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("type_specs", "type_kw") <| $(t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, int4(-1, -1, 0, -1), t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("type_specs", "type_nots type_kw") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("type_specs", "spec_tag") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("type_specs", "type_nots spec_tag") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("type_specs", "spec_typedef") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("type_specs", "type_nots spec_typedef") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("type_specs", "type_specs type_kw") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("type_specs", "type_specs spec_tag") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
    rule("type_specs", "type_specs qualifier") <| $(l : int4; t : CLrToken) : int4 {
        let s = c_lr_specs_word(p.lexer, l, t.index)
        bison_refuse(p, p.lexer.cp.err) if (s.z < 0)
        return s
    }
    rule("type_kw", "VOID") <| $(t : CLrToken) => t
    rule("type_kw", "CHAR") <| $(t : CLrToken) => t
    rule("type_kw", "SHORT") <| $(t : CLrToken) => t
    rule("type_kw", "INT") <| $(t : CLrToken) => t
    rule("type_kw", "LONG") <| $(t : CLrToken) => t
    rule("type_kw", "FLOAT") <| $(t : CLrToken) => t
    rule("type_kw", "DOUBLE") <| $(t : CLrToken) => t
    rule("type_kw", "SIGNED") <| $(t : CLrToken) => t
    rule("type_kw", "UNSIGNED") <| $(t : CLrToken) => t
    rule("type_kw", "BOOL") <| $(t : CLrToken) => t
    rule("type_kw", "COMPLEX") <| $(t : CLrToken) => t
    rule("storage_word", "TYPEDEF") <| $(t : CLrToken) => t
    rule("storage_word", "EXTERN") <| $(t : CLrToken) => t
    rule("storage_word", "STATIC") <| $(t : CLrToken) => t
    rule("storage_word", "AUTO") <| $(t : CLrToken) => t
    rule("storage_word", "REGISTER") <| $(t : CLrToken) => t
    rule("storage_word", "THREAD_LOCAL") <| $(t : CLrToken) => t
    rule("storage_word", "INLINE") <| $(t : CLrToken) => t
    rule("storage_word", "NORETURN") <| $(t : CLrToken) => t
    rule("qualifier", "CONST") <| $(t : CLrToken) => t
    rule("qualifier", "VOLATILE") <| $(t : CLrToken) => t
    rule("qualifier", "RESTRICT") <| $(t : CLrToken) => t
    rule("qualifier", "ATOMIC") <| $(t : CLrToken) => t
    rule("atomic_open", "ATOMIC LPAREN") <| $(t : CLrToken; l : CLrToken) => t
    rule("tof_open", "TYPEOF LPAREN") <| $(t : CLrToken; l : CLrToken) => t
    rule("spec_tag", "atomic_open level_next type_name RPAREN") <| $(t : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.SPEC_ATOMIC_TYPE, t.index, 0, n)
    }
    rule("spec_tag", "tof_open level_next type_name RPAREN") <| $(t : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.SPEC_TYPEOF_TYPE, t.index, 0, n)
    }
    rule("spec_tag", "tof_open expr_next RPAREN") <| $(t : CLrToken; e : int; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.SPEC_TYPEOF_EXPR, t.index, 0, e)
    }
    rule("spec_tag", "enum_named") <| $(h : int4) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_ENUM, h, int2(-1, -1), int2(-1, -1))
    }
    rule("spec_tag", "enum_named enum_body") <| $(h : int4; b : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_ENUM, h, b, int2(-1, -1))
    }
    rule("spec_tag", "enum_head enum_body") <| $(h : int4; b : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_ENUM, h, b, int2(-1, -1))
    }
    rule("spec_tag", "record_named") <| $(h : int4) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_RECORD, h, int2(-1, -1), int2(-1, -1))
    }
    rule("spec_tag", "record_named record_body") <| $(h : int4; b : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_RECORD, h, b, int2(-1, -1))
    }
    rule("spec_tag", "record_head record_body") <| $(h : int4; b : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_RECORD, h, b, int2(-1, -1))
    }
    rule("record_body", "LBRACE") <| $(l : CLrToken) => int2(c_thin_outside(p.lexer, l, "a struct or union body"), -1)
    rule("record_kw", "STRUCT") <| $(t : CLrToken) => t
    rule("record_kw", "UNION") <| $(t : CLrToken) => t
    rule("record_head", "record_kw") <| $(t : CLrToken) => int4(t.index, -1, -1, -1)
    rule("record_named", "record_head IDENTIFIER") <| $(h : int4; n : CLrToken) : int4 {
        return int4(h.x, h.y, h.z, p.lexer.cp.unit.toks[n.index].sym)
    }
    rule("record_named", "record_head TYPEDEF_NAME") <| $(h : int4; n : CLrToken) : int4 {
        return int4(h.x, h.y, h.z, p.lexer.cp.unit.toks[n.index].sym)
    }
    rule("enum_kw", "ENUM") <| $(t : CLrToken) => t
    rule("enum_head", "enum_kw") <| $(t : CLrToken) => int4(t.index, -1, -1, -1)
    rule("enum_named", "enum_head IDENTIFIER") <| $(h : int4; n : CLrToken) : int4 {
        return int4(h.x, h.y, h.z, p.lexer.cp.unit.toks[n.index].sym)
    }
    rule("enum_named", "enum_head TYPEDEF_NAME") <| $(h : int4; n : CLrToken) : int4 {
        return int4(h.x, h.y, h.z, p.lexer.cp.unit.toks[n.index].sym)
    }
    rule("enum_body", "LBRACE") <| $(l : CLrToken) => int2(c_thin_outside(p.lexer, l, "an enum body"), -1)
    rule("spec_typedef", "TYPEDEF_NAME") <| $(t : CLrToken) : int {
        if (!c_lr_typedef_specifier(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.SPEC_TYPEDEF_NAME, t.index, 0, p.lexer.cp.unit.toks[t.index].sym)
    }
    rule("abstract", "pointer") <| $(s : int3) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.D_POINTER, s.x, 0, -1, s.y))
    }
    rule("abstract", "pointer abstract") <| $(s : int3; d : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.D_POINTER, s.x, 0, d, s.y))
    }
    rule("abstract", "direct") <| $(d : int) => d
    rule("pointer", "STAR") <| $(t : CLrToken) : int3 {
        if (!c_lr_declarator_level(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return int3(t.index, -1, -1)
    }
    rule("pointer", "pointer qualifier") <| $(s : int3; q : CLrToken) : int3 {
        let l = c_lr_append(p.lexer.cp, s.yz, c_lr_node(p.lexer.cp, CNode.SPEC_KEYWORD, q.index, p.lexer.cp.unit.toks[q.index].kind))
        return int3(s.x, l.x, l.y)
    }
    rule("direct", "eopen gmark abstract RPAREN") <| $(l : CLrToken; g : int; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, -1)
    }
    rule("direct", "eopen RPAREN") <| $(l : CLrToken; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, l.index, 0, -1)
    }
    rule("direct", "eopen popen params_na RPAREN") <| $(l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("direct", "eopen popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("direct", "direct xopen RPAREN") <| $(d : int; l : CLrToken; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 0, d)
    }
    rule("direct", "direct xopen popen params RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("direct", "direct xopen popen params pcomma ELLIPSIS RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 1, d, ps.x)
    }
    rule("direct", "array") <| $(a : int4) : int {
        return c_lr_array(p.lexer.cp, a.x, -1, a)
    }
    rule("direct", "direct array") <| $(d : int; a : int4) : int {
        return c_lr_array(p.lexer.cp, c_lr_start(p.lexer.cp, d), d, a)
    }
    rule("array", "array_head RBRACKET") <| $(h : int4; r : CLrToken) : int4 {
        if ((h.y & 1) != 0) {
            c_lr_fail(p.lexer.cp, c_lr_static_at(p.lexer.cp, h.x, r.index), "'static' may not be used without an array size")
            bison_refuse(p, p.lexer.cp.err)
        }
        return int4(h.x, h.y | c_lr_array_end(p.lexer, r), h.z, -1)
    }
    rule("array", "array_head STAR RBRACKET") <| $(h : int4; s : CLrToken; r : CLrToken) : int4 {
        if ((h.y & 1) != 0) {
            c_lr_fail(p.lexer.cp, c_lr_static_at(p.lexer.cp, h.x, s.index), "'static' may not be used with an unspecified variable length array size")
            bison_refuse(p, p.lexer.cp.err)
        }
        return int4(h.x, 2 | c_lr_array_end(p.lexer, r), h.z, -1)
    }
    rule("array", "array_head assignment RBRACKET") <| $(h : int4; e : int; r : CLrToken) => int4(h.x, h.y, h.z, c_thin_sized(p.lexer, e))
    rule("array", "LBRACKET LBRACKET") <| $(t : CLrToken; u : CLrToken) => int4(c_thin_outside(p.lexer, t, "an attribute"), 0, -1, -1)
    rule("array_head", "LBRACKET") <| $(t : CLrToken) : int4 {
        c_lr_array_open(p.lexer)
        return int4(t.index, 0, -1, -1)
    }
    rule("array_head", "array_head qualifier") <| $(h : int4; q : CLrToken) : int4 {
        if (h.y == 5) {
            c_lr_fail(p.lexer.cp, q.index, "expected expression")
            bison_refuse(p, p.lexer.cp.err)
        }
        let l = c_lr_append(p.lexer.cp, h.zw, c_lr_node(p.lexer.cp, CNode.SPEC_KEYWORD, q.index, p.lexer.cp.unit.toks[q.index].kind))
        return int4(h.x, h.y, l.x, l.y)
    }
    rule("array_head", "array_head STATIC") <| $(h : int4; t : CLrToken) : int4 {
        if (h.y != 0) {
            c_lr_fail(p.lexer.cp, t.index, "expected expression")
            bison_refuse(p, p.lexer.cp.err)
        }
        return int4(h.x, h.z >= 0 ? 5 : 1, h.z, h.w)
    }
    rule("unextended", "decl_body") <| $(b : int3) : int {
        return c_lr_node(p.lexer.cp, CNode.DECL, b.z, 0, b.x, b.y)
    }
    rule("declaration", "EXTENSION declaration") <| $(e : CLrToken; d : int) => c_thin_extended(p.lexer.cp, e, d)
    rule("declaration", "unextended")
    rule("declaration", "LBRACKET LBRACKET") <| $(t : CLrToken; u : CLrToken) => c_thin_outside(p.lexer, t, "an attribute")
    rule("unextended", "static_assert") <| $(v : int) => v
    rule("dspecs", "specs") <| $(s : int4) : int4 {
        p.lexer.decl_specs |> push(c_lr_decl_entry(s, false))
        return s
    }
    rule("decl_body", "dspecs SEMI") <| $(s : int4; t : CLrToken) : int3 {
        p.lexer.decl_specs |> pop()
        return int3(s.x, -1, s.w)
    }
    rule("decl_body", "nots SEMI") <| $(s : int4; t : CLrToken) => int3(s.x, -1, s.w)
    rule("decl_body", "dspecs init_decls SEMI") <| $(s : int4; l : int2; t : CLrToken) : int3 {
        p.lexer.decl_specs |> pop()
        return int3(s.x, l.x, s.w)
    }
    rule("init_decls", "init_decl") <| $(n : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), n)
    }
    rule("init_decls", "init_decls COMMA init_decl") <| $(l : int2; c : CLrToken; n : int) : int2 {
        return c_lr_append(p.lexer.cp, l, n)
    }
    rule("init_decl", "decl_head") <| $(n : int) => n
    rule("init_decl", "init_head initializer") <| $(n : int; v : int) : int {
        p.lexer.cp.ast.nodes[n].b = v
        return n
    }
    rule("init_head", "decl_head ASSIGN") <| $(n : int; a : CLrToken) : int {
        if (c_lr_typedef_decl(p.lexer)) {
            bison_refuse(p, "illegal initializer (only variables can be initialized)", 2)
        }
        return n
    }
    rule("fn_head", "dspecs decl_head LBRACE") <| $(s : int4; n : int; l : CLrToken) => c_thin_function(p.lexer, s, n, l)
    rule("declaration", "fn_head block_end") <| $(h : int4; b : int2) : int {
        let body = c_thin_block(p.lexer, int2(h.z, 0), b)
        return c_lr_definition(p.lexer.cp, h.w, 0, h.x, h.y, body)
    }
    rule("dtor", "ndecl") <| $(d : int) : int {
        if (!c_lr_array_context(p.lexer.cp, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return d
    }
    rule("decl_head", "dtor") <| $(d : int) : int {
        let n = c_lr_init_declarator(p.lexer, d, -1)
        if (n < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("ndecl", "ndirect") <| $(d : int) => d
    rule("ndecl", "pointer ndecl") <| $(s : int3; d : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.D_POINTER, s.x, 0, d, s.y))
    }
    rule("ndirect", "IDENTIFIER") <| $(t : CLrToken) => c_thin_name(p.lexer.cp, t)
    rule("ndirect", "TYPEDEF_NAME") <| $(t : CLrToken) => c_thin_name(p.lexer.cp, t)
    rule("gparen", "LPAREN") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_declarator_level(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("ndirect", "gparen ndecl RPAREN") <| $(l : CLrToken; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, -1)
    }
    rule("ndirect", "ndirect array") <| $(d : int; a : int4) : int {
        return c_lr_array(p.lexer.cp, c_lr_start(p.lexer.cp, d), d, a)
    }
    rule("ndirect", "ndirect fopen RPAREN") <| $(d : int; l : CLrToken; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 0, d)
    }
    rule("ndirect", "ndirect fopen popen params RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("ndirect", "ndirect fopen popen params pcomma ELLIPSIS RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 1, d, ps.x)
    }
    rule("ndirect", "ndirect fopen idlist RPAREN") <| $(d : int; l : CLrToken; ids : int2; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 2, d, ids.x)
    }
    rule("fopen", "LPAREN") <| $(t : CLrToken) => t
    rule("xopen", "LPAREN") <| $(t : CLrToken) => t
    rule("eopen", "LPAREN") <| $(t : CLrToken) => t
    rule("gmark", "") <| $() : int {
        if (!c_lr_group_mark(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return 0
    }
    rule("idlist", "IDENTIFIER") <| $(t : CLrToken) => int2(c_thin_outside(p.lexer, t, "an old-style parameter list"), -1)
    rule("popen", "") <| $() : int {
        if (!c_lr_params_scope(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return 0
    }
    rule("params", "param") <| $(n : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), n)
    }
    rule("pcomma", "COMMA") <| $(t : CLrToken) => t
    rule("params", "params pcomma param") <| $(l : int2; c : CLrToken; n : int) : int2 {
        return c_lr_append(p.lexer.cp, l, n)
    }
    rule("param", "specs") <| $(s : int4) => c_thin_param(p.lexer.cp, s, -1)
    rule("param", "specs pdecl") <| $(s : int4; d : int) => c_thin_param(p.lexer.cp, s, d)
    rule("param_na", "specs_na") <| $(s : int4) => c_thin_param(p.lexer.cp, s, -1)
    rule("param_na", "specs_na pdecl") <| $(s : int4; d : int) => c_thin_param(p.lexer.cp, s, d)
    rule("params_na", "param_na") <| $(n : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), n)
    }
    rule("params_na", "params_na pcomma param") <| $(l : int2; c : CLrToken; n : int) : int2 {
        return c_lr_append(p.lexer.cp, l, n)
    }
    rule("pdecl", "pdirect") <| $(d : int) => d
    rule("pdecl", "pointer") <| $(s : int3) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.D_POINTER, s.x, 0, -1, s.y))
    }
    rule("pdecl", "pointer pdecl") <| $(s : int3; d : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.D_POINTER, s.x, 0, d, s.y))
    }
    rule("pdirect", "IDENTIFIER") <| $(t : CLrToken) => c_thin_name(p.lexer.cp, t)
    rule("pdirect", "TYPEDEF_NAME") <| $(t : CLrToken) => c_thin_name(p.lexer.cp, t)
    rule("pdirect", "eopen gmark qdecl RPAREN") <| $(l : CLrToken; g : int; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, -1)
    }
    rule("pdirect", "array") <| $(a : int4) : int {
        return c_lr_array(p.lexer.cp, a.x, -1, a)
    }
    rule("pdirect", "pdirect array") <| $(d : int; a : int4) : int {
        return c_lr_array(p.lexer.cp, c_lr_start(p.lexer.cp, d), d, a)
    }
    rule("pdirect", "eopen RPAREN") <| $(l : CLrToken; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, l.index, 0, -1)
    }
    rule("pdirect", "eopen popen params_na RPAREN") <| $(l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("pdirect", "eopen popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("pdirect", "pdirect xopen RPAREN") <| $(d : int; l : CLrToken; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 0, d)
    }
    rule("pdirect", "pdirect xopen popen params RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("pdirect", "pdirect xopen popen params pcomma ELLIPSIS RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 1, d, ps.x)
    }
    rule("qdecl", "qdirect") <| $(d : int) => d
    rule("qdecl", "pointer") <| $(s : int3) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.D_POINTER, s.x, 0, -1, s.y))
    }
    rule("qdecl", "pointer pdecl") <| $(s : int3; d : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.D_POINTER, s.x, 0, d, s.y))
    }
    rule("qdirect", "IDENTIFIER") <| $(t : CLrToken) => c_thin_name(p.lexer.cp, t)
    rule("qdirect", "eopen gmark qdecl RPAREN") <| $(l : CLrToken; g : int; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, -1)
    }
    rule("qdirect", "array") <| $(a : int4) : int {
        return c_lr_array(p.lexer.cp, a.x, -1, a)
    }
    rule("qdirect", "qdirect array") <| $(d : int; a : int4) : int {
        return c_lr_array(p.lexer.cp, c_lr_start(p.lexer.cp, d), d, a)
    }
    rule("qdirect", "eopen RPAREN") <| $(l : CLrToken; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, l.index, 0, -1)
    }
    rule("qdirect", "eopen popen params_na RPAREN") <| $(l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("qdirect", "eopen popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("qdirect", "qdirect xopen RPAREN") <| $(d : int; l : CLrToken; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 0, d)
    }
    rule("qdirect", "qdirect xopen popen params RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("qdirect", "qdirect xopen popen params pcomma ELLIPSIS RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 1, d, ps.x)
    }
    rule("static_assert", "STATIC_ASSERT LPAREN level_next cond RPAREN SEMI") <| $(k : CLrToken; l : CLrToken; c : int; r : CLrToken; s : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.STATIC_ASSERT, k.index, 0, c_lr_leave(p.lexer.cp, c), -1)
    }
    rule("static_assert", "STATIC_ASSERT LPAREN level_next cond COMMA strings RPAREN SEMI") <| $(k : CLrToken; l : CLrToken; c : int; m : CLrToken; s : int3; r : CLrToken; e : CLrToken) : int {
        let message = c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.STRING, s.x, 0, s.x, s.y), s.x + s.y - 1)
        return c_lr_node(p.lexer.cp, CNode.STATIC_ASSERT, k.index, 0, c_lr_leave(p.lexer.cp, c), message)
    }
    root("start")
}

// the construct entry terminal `lead` names (0: an expression) at the cursor of `p.lexer.cp`: its node, the cursor
// after it; past an error or a refusal -1, `cp.failed` and `cp.err` set, the scopes it opened closed, the cursor at the end
[arch(at="ARCHITECTURE_THIN.md#c-thin-entries")]
def private thin_entry(var p : CThinParser; lead : int) : int {
    p.failed = false
    p.pending = false
    p.lexer.failed = false
    p.lexer.lead = lead
    p.lexer.decl_specs |> clear()
    p.lexer.suspended = 0
    let marks = length(p.lexer.cp.scopes.marks)
    let depth = p.lexer.cp.depth
    let n = c_thin_parse(p)
    p.lexer.cp.depth = depth
    if (p.failed && !p.lexer.cp.failed) {
        c_lr_failure(p.lexer.cp, p.lexer.at_end ? p.lexer.cp.last : p.lexer.tok.index, p.err)
    } elif (p.pending) {
        p.lexer.cp.pos = p.lexer.tok.index
    }
    return n if (!p.lexer.cp.failed)
    while (length(p.lexer.cp.scopes.marks) > marks) {
        c_scope_close(p.lexer.cp)
    }
    p.lexer.cp.pos = p.lexer.cp.last
    return -1
}

//! The expression at the cursor, as `c_expression` reads it.
def c_thin_expression(var p : CThinParser) : int => thin_entry(p, 0)

//! The constant expression at the cursor, as `c_constant_expression` reads it.
def c_thin_constant_expression(var p : CThinParser) : int => thin_entry(p, int(CLrTok.CONST_START))

//! The assignment expression at the cursor, as `c_assignment` reads it.
def c_thin_assignment(var p : CThinParser) : int => thin_entry(p, int(CLrTok.ASSIGN_START))

//! The type name at the cursor, as `c_type_name` reads it.
def c_thin_type_name(var p : CThinParser) : int => thin_entry(p, int(CLrTok.TYPE_START))

//! The unit at the cursor to its end, as `c_unit` reads it: one entry per external declaration, a `;` alone passed.
[arch(at="ARCHITECTURE_THIN.md#c-thin-entries")]
def c_thin_unit(var p : CThinParser) : int {
    let at = p.lexer.cp.pos
    var list = int2(-1, -1)
    if (!empty(p.lexer.cp.unit.pp.embed_runs) || !empty(p.lexer.cp.unit.pp.pragmas)) {
        c_thin_refuse(p.lexer.cp, at, empty(p.lexer.cp.unit.pp.pragmas) ? "#embed" : "a pragma")
    }
    while (!p.lexer.cp.failed && p.lexer.cp.pos < p.lexer.cp.last) {
        p.lexer.cp.decl_start = p.lexer.cp.pos
        var t = p.lexer.cp.pos
        while (p.lexer.cp.unit.toks[t].kind == int(CTok.EXTENSION)) {
            t++
        }
        if (p.lexer.cp.unit.toks[t].kind == int(CTok.SEMI)) {
            p.lexer.cp.pos = t + 1
            continue
        }
        let n = thin_entry(p, int(CLrTok.DECL_START))
        list = n < 0 ? list : c_lr_append(p.lexer.cp, list, n)
    }
    c_expect_end(p.lexer.cp)
    return c_lr_node(p.lexer.cp, CNode.UNIT, at, 0, list.x)
}

//! The count of the grammar's states, each read by `c_thin_state_kernel`.
def c_thin_state_count() : int => length(c_thin_items)

def private state_kernel(s : int) : array<string> => <- clone_to_move(c_thin_items[s])

[init]
def private c_thin_kernel_init() {
    c_thin_state_kernel = @@state_kernel
}
