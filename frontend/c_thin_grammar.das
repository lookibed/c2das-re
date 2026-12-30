options gen2
options indenting = 4

module c_thin_grammar public

require bison/bison_macro public
require c_lr public

//! The C expression grammar (C11 6.5) over the lexer adapter, one rule level per binding level; each
//! action builds the node the RD parser builds, with its fields and token.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-grammar"),
 bison(tokens = CLrTok, lexer = c_lr_scan, on_error = c_lr_on_error, end_before = true, positions = false, default_reduction = "consistent", expected = 5, expected_rr = 0, stack_reserve = 256, counted = "c_thin_parse_counted", state_items = "c_thin_items")]
def c_thin_parse(var p : CLrParser) : int {  // nolint:STYLE038 - a grammar is one rule list by construction
    prec_nonassoc("UNTYPED")
    prec_nonassoc("TYPEDEF_NAME")
    prec_nonassoc("ATOMIC")
    prec_nonassoc("LPAREN")
    rule("start", "expr") <| $(v : int) => v
    rule("start", "CONST_START cond") <| $(t : CLrToken; v : int) => c_lr_leave(p.lexer.cp, v)
    rule("start", "ASSIGN_START assign") <| $(t : CLrToken; v : int) => v
    rule("start", "TYPE_START type_name") <| $(t : CLrToken; v : int) => v
    rule("start", "DECL_START declaration") <| $(t : CLrToken; v : int) => v
    rule("start", "STMT_START statement") <| $(t : CLrToken; v : int) => v
    rule("statement", "SEMI") <| $(t : CLrToken) => c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.NULL_STMT, t.index), t)
    rule("statement", "expr SEMI") <| $(e : int; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.EXPR_STMT, c_lr_start(p.lexer.cp, e), 0, e)
    rule("statement", "GOTO IDENTIFIER SEMI") <| $(k : CLrToken; n : CLrToken; t : CLrToken) => c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.GOTO, k.index, 0, p.lexer.cp.unit.toks[n.index].sym), n.index)
    rule("statement", "GOTO TYPEDEF_NAME SEMI") <| $(k : CLrToken; n : CLrToken; t : CLrToken) => c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.GOTO, k.index, 0, p.lexer.cp.unit.toks[n.index].sym), n.index)
    rule("statement", "CONTINUE SEMI") <| $(k : CLrToken; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.CONTINUE, k.index)
    rule("statement", "BREAK SEMI") <| $(k : CLrToken; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.BREAK, k.index)
    rule("statement", "RETURN SEMI") <| $(k : CLrToken; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.RETURN, k.index, 0, -1)
    rule("statement", "IF LPAREN expr RPAREN statement") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int) => c_lr_node(p.lexer.cp, CNode.IF, k.index, 0, e, s)
    rule("statement", "IF LPAREN expr RPAREN statement ELSE statement") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int; x : CLrToken; o : int) => c_lr_node(p.lexer.cp, CNode.IF, k.index, 0, e, s, o)
    rule("statement", "WHILE LPAREN expr RPAREN statement") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int) : int {
        if (!c_lr_loop_checked(p.lexer, k.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.WHILE, k.index, 0, e, s)
    }
    rule("statement", "DO statement WHILE LPAREN expr RPAREN SEMI") <| $(k : CLrToken; s : int; w : CLrToken; l : CLrToken; e : int; r : CLrToken; t : CLrToken) : int {
        if (!c_lr_loop_checked(p.lexer, k.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.DO, k.index, 0, s, e), r)
    }
    rule("statement", "DO statement END_CUT") <| $(k : CLrToken; s : int; e : CLrToken) : int {
        let n = c_lr_node(p.lexer.cp, CNode.FOR, k.index)
        p.lexer.cp.ast.nodes[n].d = s
        return c_lr_closed(p.lexer.cp, n, e)
    }
    rule("statement", "LABEL_NAME COLON statement") <| $(n : CLrToken; c : CLrToken; s : int) => c_lr_labelled(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.LABEL, n.index, 0, p.lexer.cp.unit.toks[n.index].sym, s), c, s)
    rule("statement", "FOR LPAREN for_part for_part for_step statement") <| $(k : CLrToken; l : CLrToken; i : int; c : int; e : int; s : int) : int {
        if (!c_lr_loop_checked(p.lexer, k.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_for(p.lexer.cp, k, i, c, e, s)
    }
    rule("statement", "FOR LPAREN for_part END_CUT for_step statement") <| $(k : CLrToken; l : CLrToken; i : int; c : CLrToken; e : int; s : int) : int {
        if (!c_lr_loop_checked(p.lexer, k.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_for(p.lexer.cp, k, i, -1, e, s)
    }
    rule("statement", "FOR LPAREN for_decl for_part for_step statement") <| $(k : CLrToken; l : CLrToken; i : int; c : int; e : int; s : int) : int {
        if (!c_lr_loop_checked(p.lexer, k.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_for(p.lexer.cp, k, i, c, e, s)
    }
    rule("statement", "FOR LPAREN for_decl END_CUT for_step statement") <| $(k : CLrToken; l : CLrToken; i : int; c : CLrToken; e : int; s : int) : int {
        if (!c_lr_loop_checked(p.lexer, k.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_for(p.lexer.cp, k, i, -1, e, s)
    }
    rule("for_decl", "DECL_START declaration") <| $(t : CLrToken; d : int) => d
    rule("statement", "DECL_START declaration") <| $(t : CLrToken; d : int) => d
    rule("statement", "ITEM_END") <| $(t : CLrToken) => -1
    rule("statement", "attrs SEMI") <| $(a : int2; t : CLrToken) : int {
        let n = c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.NULL_STMT, c_lr_start(p.lexer.cp, a.x)), t)
        p.lexer.cp.ast.nodes[n].d = a.x
        return n
    }
    rule("statement", "LABEL_NAME COLON label_attrs statement") <| $(n : CLrToken; c : CLrToken; a : int2; s : int) : int {
        let named = c_lr_labelled(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.LABEL, n.index, 0, p.lexer.cp.unit.toks[n.index].sym, s), c, s)
        p.lexer.cp.ast.nodes[named].d = a.x
        return named
    }
    rule("label_attrs", "LABEL_ATTRIBUTE") <| $(t : CLrToken) => c_lr_append(p.lexer.cp, int2(-1, -1), t.node)
    rule("label_attrs", "label_attrs LABEL_ATTRIBUTE") <| $(l : int2; t : CLrToken) => c_lr_append(p.lexer.cp, l, t.node)
    rule("statement", "GOTO STAR expr SEMI") <| $(k : CLrToken; star : CLrToken; e : int; t : CLrToken) : int {
        c_lr_refuse(p.lexer.cp, star.index, "a computed goto (goto *) is not parsed")
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("statement", "asm_body RPAREN SEMI") <| $(n : int; r : CLrToken; t : CLrToken) => c_lr_closed(p.lexer.cp, n, r)
    rule("asm_head", "ASM") <| $(k : CLrToken) => int3(k.index, 0, -1)
    rule("asm_head", "asm_head ASM_QUAL") <| $(h : int3; q : CLrToken) : int3 {
        let r = c_lr_asm_qualifier(p.lexer.cp, h, q.index)
        if (r.y < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return r
    }
    rule("asm_start", "asm_head LPAREN strings") <| $(h : int3; l : CLrToken; s : int3) : int2 {
        let text = c_lr_asm_literal(p.lexer.cp, s)
        if (text < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return int2(c_lr_node(p.lexer.cp, CNode.ASM, h.x, h.y & 3, text), h.z)
    }
    rule("asm_body", "asm_start asm_tail") <| $(h : int2; tail : int4) : int {
        if (!c_lr_asm_sections(p.lexer.cp, h.x, h.y, tail, p.lexer.tok.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return h.x
    }
    rule("asm_tail", "") <| $() => int4(-1, -1, -1, 0)
    rule("asm_tail", "COLON asm_ops") <| $(c : CLrToken; o : int2) => int4(o.x, -1, -1, 1)
    rule("asm_tail", "COLON asm_ops COLON asm_ops") <| $(c : CLrToken; o : int2; d : CLrToken; i : int2) => int4(o.x, i.x, -1, 2)
    rule("asm_tail", "COLON asm_ops COLON asm_ops COLON clobbers") <| $(c : CLrToken; o : int2; d : CLrToken; i : int2; e : CLrToken; k : int2) => int4(o.x, i.x, k.x, 3)
    rule("asm_tail", "COLON asm_ops COLON asm_ops COLON clobbers LABELS_COLON asm_labels") <| $(c : CLrToken; o : int2; d : CLrToken; i : int2; e : CLrToken; k : int2; f : CLrToken; names : int) => int4(o.x, i.x, k.x, 4)
    rule("asm_ops", "") <| $() => int2(-1, -1)
    rule("asm_ops", "asm_op_list") <| $(l : int2) => l
    rule("asm_op_list", "asm_op") <| $(n : int) => c_lr_append(p.lexer.cp, int2(-1, -1), n)
    rule("asm_op_list", "asm_op_list COMMA asm_op") <| $(l : int2; c : CLrToken; n : int) => c_lr_append(p.lexer.cp, l, n)
    rule("asm_op", "strings LPAREN expr RPAREN") <| $(s : int3; l : CLrToken; e : int; r : CLrToken) : int {
        let constraint = c_lr_asm_literal(p.lexer.cp, s)
        if (constraint < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.ASM_OPERAND, s.x, 0, -1, constraint, e)
    }
    rule("asm_op", "LBRACKET member_name RBRACKET strings LPAREN expr RPAREN") <| $(b : CLrToken; m : CLrToken; q : CLrToken; s : int3; l : CLrToken; e : int; r : CLrToken) : int {
        let constraint = c_lr_asm_literal(p.lexer.cp, s)
        if (constraint < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.ASM_OPERAND, b.index, 0, p.lexer.cp.unit.toks[m.index].sym, constraint, e)
    }
    rule("clobbers", "") <| $() => int2(-1, -1)
    rule("clobbers", "clobber_list") <| $(l : int2) => l
    rule("clobber_list", "strings") <| $(s : int3) : int2 {
        let n = c_lr_asm_literal(p.lexer.cp, s)
        if (n < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_append(p.lexer.cp, int2(-1, -1), n)
    }
    rule("clobber_list", "clobber_list COMMA strings") <| $(l : int2; c : CLrToken; s : int3) : int2 {
        let n = c_lr_asm_literal(p.lexer.cp, s)
        if (n < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_append(p.lexer.cp, l, n)
    }
    rule("asm_labels", "member_name") <| $(m : CLrToken) => m.index
    rule("asm_labels", "asm_labels COMMA member_name") <| $(names : int; c : CLrToken; m : CLrToken) => names
    rule("for_part", "SEMI") <| $(t : CLrToken) => -1
    rule("for_part", "expr SEMI") <| $(e : int; t : CLrToken) => e
    rule("for_step", "RPAREN") <| $(t : CLrToken) => -1
    rule("for_step", "expr RPAREN") <| $(e : int; t : CLrToken) => e
    rule("for_step", "END_CUT") <| $(t : CLrToken) => -1
    rule("statement", "compound")
    rule("compound", "LBRACE RBRACE") <| $(l : CLrToken; r : CLrToken) => c_lr_block_closed(p.lexer, c_lr_node(p.lexer.cp, CNode.COMPOUND, l.index, 0, -1), r)
    rule("compound", "LBRACE block_items RBRACE") <| $(l : CLrToken; items : int2; r : CLrToken) => c_lr_block_closed(p.lexer, c_lr_node(p.lexer.cp, CNode.COMPOUND, l.index, 0, items.x), r)
    rule("block_items", "statement") <| $(n : int) => c_lr_append(p.lexer.cp, int2(-1, -1), n)
    rule("block_items", "block_items statement") <| $(l : int2; n : int) => c_lr_append(p.lexer.cp, l, n)
    rule("statement", "SWITCH LPAREN expr RPAREN statement") <| $(k : CLrToken; l : CLrToken; e : int; r : CLrToken; s : int) => c_lr_node(p.lexer.cp, CNode.SWITCH, k.index, 0, e, s)
    rule("statement", "CASE cond COLON statement") <| $(k : CLrToken; v : int; c : CLrToken; s : int) => c_lr_labelled(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.CASE, k.index, 0, v, -1, s), c, s)
    rule("statement", "CASE cond ELLIPSIS cond COLON statement") <| $(k : CLrToken; v : int; e : CLrToken; w : int; c : CLrToken; s : int) => c_lr_labelled(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.CASE, k.index, 0, v, w, s), c, s)
    rule("statement", "DEFAULT COLON statement") <| $(k : CLrToken; c : CLrToken; s : int) => c_lr_labelled(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.DEFAULT, k.index, 0, s), c, s)
    rule("statement", "RETURN expr SEMI") <| $(k : CLrToken; e : int; t : CLrToken) => c_lr_node(p.lexer.cp, CNode.RETURN, k.index, 0, e)
    rule("expr", "assign")
    rule("expr", "expr COMMA assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_node(p.lexer.cp, CNode.BINARY, c_lr_start(p.lexer.cp, a), int(CTok.COMMA), a, b, t.index)
    }
    rule("assign", "cond") <| $(v : int) => c_lr_leave(p.lexer.cp, v)
    rule("assign", "cond ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond MUL_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond DIV_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond MOD_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond ADD_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond SUB_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond SHL_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond SHR_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond AND_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond XOR_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("assign", "cond OR_ASSIGN assign") <| $(a : int; t : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ASSIGN, c_lr_start(p.lexer.cp, a), t.kind, a, b, t.index))
    }
    rule("cond", "lor")
    rule("cond", "lor QUESTION expr COLON cond") <| $(c : int; q : CLrToken; a : int; k : CLrToken; b : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.COND, c_lr_start(p.lexer.cp, c), 0, c, a, b))
    }
    rule("cond", "lor QUESTION END_CUT") <| $(c : int; q : CLrToken; e : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closing(p.lexer.cp, e, c_lr_node(p.lexer.cp, CNode.CALL, e.index, 0, c)))
    }
    rule("cond", "lor QUESTION COLON cond") <| $(c : int; q : CLrToken; k : CLrToken; b : int) : int {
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
    rule("cast", "LPAREN type_name RPAREN cast") <| $(l : CLrToken; t : int; r : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.CAST, l.index, 0, t, e))
    }
    rule("unary", "postfix") <| $(v : int2) => c_lr_leave(p.lexer.cp, v.x, v.y)
    rule("unary", "INC unary") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("unary", "DEC unary") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("unary", "AMP cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("unary", "STAR cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("unary", "PLUS cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("unary", "MINUS cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("unary", "TILDE cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("unary", "EXCLAIM cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.UNARY, t.index, t.kind, e))
    }
    rule("unary", "EXTENSION cast") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.EXTENSION, t.index, 0, e))
    }
    rule("unary", "SIZEOF unary") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.SIZEOF_EXPR, t.index, 0, e))
    }
    rule("unary", "SIZEOF LPAREN type_name RPAREN") <| $(t : CLrToken; l : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.SIZEOF_TYPE, t.index, 0, n), r))
    }
    rule("unary", "ALIGNOF unary") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ALIGNOF_EXPR, t.index, t.kind, e))
    }
    rule("unary", "ALIGNOF LPAREN type_name RPAREN") <| $(t : CLrToken; l : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ALIGNOF_TYPE, t.index, t.kind, n), r))
    }
    rule("unary", "GNU_ALIGNOF unary") <| $(t : CLrToken; e : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ALIGNOF_EXPR, t.index, t.kind, e))
    }
    rule("unary", "GNU_ALIGNOF LPAREN type_name RPAREN") <| $(t : CLrToken; l : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.ALIGNOF_TYPE, t.index, t.kind, n), r))
    }
    rule("unary", "AND_AND") <| $(t : CLrToken) : int {
        bison_refuse(p, "a label address (&&label) is not parsed")
        return -1
    }
    rule("postfix", "primary") <| $(v : int) => int2(v, 0)
    rule("postfix", "LPAREN type_name RPAREN init_list") <| $(l : CLrToken; t : int; r : CLrToken; list : int) : int2 {
        return int2(c_lr_node(p.lexer.cp, CNode.COMPOUND_LITERAL, l.index, 0, t, list), l.casts)
    }
    rule("postfix", "postfix LBRACKET expr RBRACKET") <| $(a : int2; l : CLrToken; i : int; r : CLrToken) : int2 {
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
    rule("member_name", "IDENTIFIER") <| $(t : CLrToken) => t
    rule("member_name", "TYPEDEF_NAME") <| $(t : CLrToken) => t
    rule("args", "assign") <| $(e : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), e)
    }
    rule("args", "args COMMA assign") <| $(l : int2; c : CLrToken; e : int) : int2 {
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
    rule("primary", "END_OPERAND") <| $(t : CLrToken) : int {
        return c_lr_closing(p.lexer.cp, t, c_lr_node(p.lexer.cp, CNode.CALL, t.index))
    }
    rule("primary", "LPAREN compound RPAREN") <| $(l : CLrToken; s : int; r : CLrToken) : int {
        return c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.STMT_EXPR, l.index, 0, s), r)
    }
    rule("primary", "VA_ARG LPAREN assign COMMA type_name RPAREN") <| $(k : CLrToken; l : CLrToken; e : int; c : CLrToken; t : int; r : CLrToken) : int {
        return c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.VA_ARG, k.index, 0, e, t), r)
    }
    rule("primary", "TYPES_COMPATIBLE LPAREN type_name COMMA type_name RPAREN") <| $(k : CLrToken; l : CLrToken; a : int; c : CLrToken; b : int; r : CLrToken) : int {
        return c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.TYPES_COMPATIBLE, k.index, 0, a, b), r)
    }
    rule("primary", "OFFSETOF LPAREN type_name COMMA member_name offset_path RPAREN") <| $(k : CLrToken; l : CLrToken; t : int; c : CLrToken; m : CLrToken; path : int2; r : CLrToken) : int {
        let first = c_lr_node(p.lexer.cp, CNode.DESIG_FIELD, m.index, 0, p.lexer.cp.unit.toks[m.index].sym)
        let whole = c_lr_append(p.lexer.cp, c_lr_append(p.lexer.cp, int2(-1, -1), first), path.x)
        return c_lr_closed(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.OFFSETOF, k.index, 0, t, whole.x), r)
    }
    rule("offset_path", "") <| $() => int2(-1, -1)
    rule("offset_path", "offset_path designator") <| $(l : int2; d : int) : int2 {
        return c_lr_append(p.lexer.cp, l, d)
    }
    rule("primary", "GENERIC") <| $(t : CLrToken) : int {
        bison_refuse(p, "a generic selection (_Generic) is not parsed")
        return -1
    }
    rule("primary", "IMAGINARY") <| $(t : CLrToken) : int {
        bison_refuse(p, "the _Imaginary type is not parsed")
        return -1
    }
    rule("primary", "INT128") <| $(t : CLrToken) : int {
        bison_refuse(p, "the __int128 type is not parsed")
        return -1
    }
    rule("primary", "AUTO_TYPE") <| $(t : CLrToken) : int {
        bison_refuse(p, "__auto_type is not parsed")
        return -1
    }
    rule("primary", "LOCAL_LABEL") <| $(t : CLrToken) : int {
        bison_refuse(p, "a local label declaration (__label__) is not parsed")
        return -1
    }
    rule("primary", "REAL_PART") <| $(t : CLrToken) : int {
        bison_refuse(p, "__real__ is not parsed")
        return -1
    }
    rule("primary", "IMAG_PART") <| $(t : CLrToken) : int {
        bison_refuse(p, "__imag__ is not parsed")
        return -1
    }
    rule("designator", "PERIOD member_name") <| $(d : CLrToken; m : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.DESIG_FIELD, d.index, 0, p.lexer.cp.unit.toks[m.index].sym)
    }
    rule("designator", "LBRACKET cond RBRACKET") <| $(l : CLrToken; e : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.DESIG_INDEX, l.index, 0, e, -1))
    }
    rule("gnu_designator", "designator")
    rule("gnu_designator", "LBRACKET cond ELLIPSIS cond RBRACKET") <| $(l : CLrToken; a : int; e : CLrToken; b : int; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.DESIG_INDEX, l.index, 0, a, b), 2)
    }
    rule("designators", "gnu_designator") <| $(d : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), d)
    }
    rule("designators", "designators gnu_designator") <| $(l : int2; d : int) : int2 {
        return c_lr_append(p.lexer.cp, l, d)
    }
    rule("init_list", "LBRACE RBRACE") <| $(l : CLrToken; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.INIT_LIST, l.index, 0, -1)))
    }
    rule("init_list", "LBRACE items RBRACE") <| $(l : CLrToken; items : int2; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.INIT_LIST, l.index, 0, items.x)))
    }
    rule("init_list", "LBRACE items COMMA RBRACE") <| $(l : CLrToken; items : int2; c : CLrToken; r : CLrToken) : int {
        return c_lr_leave(p.lexer.cp, c_lr_closing(p.lexer.cp, r, c_lr_node(p.lexer.cp, CNode.INIT_LIST, l.index, 0, items.x)))
    }
    rule("items", "item") <| $(i : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), i)
    }
    rule("items", "items COMMA item") <| $(l : int2; c : CLrToken; i : int) : int2 {
        return c_lr_append(p.lexer.cp, l, i)
    }
    rule("item", "EMBED") <| $(t : CLrToken) => t.node
    rule("item", "initializer") <| $(v : int) : int {
        return c_lr_node(p.lexer.cp, CNode.INIT_ITEM, c_lr_start(p.lexer.cp, v), 0, -1, v)
    }
    rule("item", "designators ASSIGN initializer") <| $(d : int2; a : CLrToken; v : int) : int {
        return c_lr_node(p.lexer.cp, CNode.INIT_ITEM, c_lr_start(p.lexer.cp, d.x), 0, d.x, v)
    }
    rule("item", "TYPEDEF_NAME COLON initializer") <| $(m : CLrToken; c : CLrToken; v : int) : int {
        let d = c_lr_node(p.lexer.cp, CNode.DESIG_FIELD, m.index, 0, p.lexer.cp.unit.toks[m.index].sym)
        return c_lr_node(p.lexer.cp, CNode.INIT_ITEM, m.index, 0, d, v)
    }
    rule("item", "IDENTIFIER COLON initializer") <| $(m : CLrToken; c : CLrToken; v : int) : int {
        let d = c_lr_node(p.lexer.cp, CNode.DESIG_FIELD, m.index, 0, p.lexer.cp.unit.toks[m.index].sym)
        return c_lr_node(p.lexer.cp, CNode.INIT_ITEM, m.index, 0, d, v)
    }
    rule("initializer", "assign") <| $(v : int) => v
    rule("initializer", "init_list") <| $(v : int) => v
    rule("untyped_thead", "type_nots %prec UNTYPED") <| $(s : int4) : int4 {
        if (!c_lr_untyped_thead(p.lexer, s.w)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return s
    }
    rule("type_name", "untyped_thead") <| $(s : int4) : int {
        if (!c_lr_untyped_type(p.lexer, -1)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.TYPE_NAME, s.w, 0, s.x, -1))
    }
    rule("type_name", "untyped_thead abstract") <| $(s : int4; d : int) : int {
        if (!c_lr_untyped_type(p.lexer, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.TYPE_NAME, s.w, 0, s.x, d))
    }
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
    rule("nots", "spec_other") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("nots", "nots spec_other") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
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
    rule("specs", "specs spec_other") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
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
    rule("nots_na", "alignas_spec") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("nots_na", "nots_na spec_other") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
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
    rule("specs_na", "specs_na spec_other") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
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
    rule("type_nots", "spec_other") <| $(n : int) => c_lr_specs_node(p.lexer, int4(-1, -1, 0, -1), n)
    rule("type_nots", "type_nots spec_other") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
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
    rule("type_specs", "type_specs spec_other") <| $(l : int4; n : int) => c_lr_specs_node(p.lexer, l, n)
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
    rule("atomic_open", "ATOMIC LPAREN") <| $(t : CLrToken; l : CLrToken) : CLrToken {
        if (!c_lr_typed_spec(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        c_lr_spec_paren(p.lexer, int(CTok.ATOMIC), l.index)
        return t
    }
    rule("tof_kw", "TYPEOF") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_typed_spec(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("tof_open", "tof_kw LPAREN") <| $(t : CLrToken; l : CLrToken) : CLrToken {
        c_lr_spec_paren(p.lexer, int(CTok.TYPEOF), l.index)
        return t
    }
    rule("alignas_open", "ALIGNAS LPAREN") <| $(t : CLrToken; l : CLrToken) : CLrToken {
        c_lr_spec_paren(p.lexer, int(CTok.ALIGNAS), l.index)
        return t
    }
    rule("spec_tag", "atomic_open type_name RPAREN") <| $(t : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.SPEC_ATOMIC_TYPE, t.index, 0, n)
    }
    rule("spec_tag", "tof_open type_name RPAREN") <| $(t : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.SPEC_TYPEOF_TYPE, t.index, 0, n)
    }
    rule("spec_tag", "tof_open expr RPAREN") <| $(t : CLrToken; e : int; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.SPEC_TYPEOF_EXPR, t.index, 0, e)
    }
    rule("alignas_spec", "alignas_open type_name RPAREN") <| $(t : CLrToken; n : int; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.SPEC_ALIGNAS_TYPE, t.index, 0, n)
    }
    rule("alignas_spec", "alignas_open cond RPAREN") <| $(t : CLrToken; e : int; r : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.SPEC_ALIGNAS_EXPR, t.index, 0, c_lr_leave(p.lexer.cp, e))
    }
    rule("spec_tag", "enum_named") <| $(h : int4) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_ENUM, h, int2(-1, -1), int2(-1, -1))
    }
    rule("spec_tag", "enum_named enum_body") <| $(h : int4; b : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_ENUM, h, b, int2(-1, -1))
    }
    rule("spec_tag", "enum_named enum_body tag_attrs") <| $(h : int4; b : int2; a : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_ENUM, h, b, a)
    }
    rule("spec_tag", "enum_head enum_body") <| $(h : int4; b : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_ENUM, h, b, int2(-1, -1))
    }
    rule("spec_tag", "enum_head enum_body tag_attrs") <| $(h : int4; b : int2; a : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_ENUM, h, b, a)
    }
    rule("spec_tag", "record_named") <| $(h : int4) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_RECORD, h, int2(-1, -1), int2(-1, -1))
    }
    rule("spec_tag", "record_named record_body") <| $(h : int4; b : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_RECORD, h, b, int2(-1, -1))
    }
    rule("spec_tag", "record_named record_body tag_attrs") <| $(h : int4; b : int2; a : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_RECORD, h, b, a)
    }
    rule("spec_tag", "record_head record_body") <| $(h : int4; b : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_RECORD, h, b, int2(-1, -1))
    }
    rule("spec_tag", "record_head record_body tag_attrs") <| $(h : int4; b : int2; a : int2) : int {
        return c_lr_tag(p.lexer.cp, CNode.SPEC_RECORD, h, b, a)
    }
    rule("record_open", "LBRACE") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_body_open(p.lexer, t.index, true)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("enum_open", "LBRACE") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_body_open(p.lexer, t.index, false)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("record_body", "record_open RBRACE") <| $(l : CLrToken; r : CLrToken) => int2(1, c_lr_leave(p.lexer.cp, -1))
    rule("record_body", "record_open members RBRACE") <| $(l : CLrToken; m : int2; r : CLrToken) => int2(1, c_lr_leave(p.lexer.cp, m.x))
    rule("record_body", "record_open last_member RBRACE") <| $(l : CLrToken; n : int; r : CLrToken) => int2(1, c_lr_leave(p.lexer.cp, n))
    rule("record_body", "record_open members last_member RBRACE") <| $(l : CLrToken; m : int2; n : int; r : CLrToken) => int2(1, c_lr_leave(p.lexer.cp, c_lr_append(p.lexer.cp, m, n).x))
    // the last member's `;` missing before the `}`, which clang takes with a warning
    rule("last_member", "specs mdecls") <| $(s : int4; l : int2) => c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, s.w, 0, s.x, l.x)
    rule("untyped_mhead", "nots %prec UNTYPED") <| $(s : int4) : int4 {
        p.lexer.decl_specs |> push(c_lr_decl_entry(s, true))
        p.lexer.untyped_name = -1
        return s
    }
    rule("last_member", "untyped_mhead mdecls") <| $(s : int4; l : int2) : int {
        p.lexer.decl_specs |> pop()
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, s.w, 0, s.x, l.x)
    }
    rule("last_member", "extensions untyped_mhead mdecls") <| $(e : CLrToken; s : int4; l : int2) : int {
        p.lexer.decl_specs |> pop()
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, e.index, 1, s.x, l.x)
    }
    rule("member_item", "untyped_mhead mdecls SEMI") <| $(s : int4; l : int2; t : CLrToken) : int {
        p.lexer.decl_specs |> pop()
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, s.w, 0, s.x, l.x)
    }
    rule("member_item", "extensions untyped_mhead mdecls SEMI") <| $(e : CLrToken; s : int4; l : int2; t : CLrToken) : int {
        p.lexer.decl_specs |> pop()
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, e.index, 1, s.x, l.x)
    }
    rule("last_member", "extensions specs mdecls") <| $(e : CLrToken; s : int4; l : int2) => c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, e.index, 1, s.x, l.x)
    rule("members", "member_item") <| $(n : int) => c_lr_append(p.lexer.cp, int2(-1, -1), n)
    rule("members", "members member_item") <| $(l : int2; n : int) => c_lr_append(p.lexer.cp, l, n)
    rule("member_item", "SEMI") <| $(t : CLrToken) => -1
    rule("member_item", "static_assert") <| $(v : int) => v
    rule("member_item", "extensions static_assert") <| $(e : CLrToken; v : int) => v
    rule("member_item", "specs SEMI") <| $(s : int4; t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, s.w, 0, s.x, -1)
    }
    rule("member_item", "nots SEMI") <| $(s : int4; t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, s.w, 0, s.x, -1)
    }
    rule("member_item", "specs mdecls SEMI") <| $(s : int4; l : int2; t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, s.w, 0, s.x, l.x)
    }
    rule("member_item", "extensions specs SEMI") <| $(e : CLrToken; s : int4; t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, e.index, 1, s.x, -1)
    }
    rule("member_item", "extensions nots SEMI") <| $(e : CLrToken; s : int4; t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, e.index, 1, s.x, -1)
    }
    rule("member_item", "extensions specs mdecls SEMI") <| $(e : CLrToken; s : int4; l : int2; t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, e.index, 1, s.x, l.x)
    }
    rule("member_item", "specs mdecls COMMA END_CUT") <| $(s : int4; l : int2; c : CLrToken; t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, s.w, 0, s.x, l.x)
    }
    rule("member_item", "extensions specs mdecls COMMA END_CUT") <| $(e : CLrToken; s : int4; l : int2; c : CLrToken; t : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.MEMBER_DECL, e.index, 1, s.x, l.x)
    }
    rule("mdecls", "mdecl") <| $(n : int) => c_lr_append(p.lexer.cp, int2(-1, -1), n)
    rule("mdecls", "mdecls COMMA mdecl") <| $(l : int2; c : CLrToken; n : int) => c_lr_append(p.lexer.cp, l, n)
    rule("mdecls", "mdecls COMMA attrs mdecl") <| $(l : int2; c : CLrToken; a : int2; n : int) : int2 {
        var attrs = unsafe(CList(uninitialized head = a.x, tail = a.y))  // nolint:STYLE024 - the uninitialized form needs unsafe (error 31031); the rule does not see it
        c_append(p.lexer.cp.ast, attrs, p.lexer.cp.ast.nodes[n].c)
        p.lexer.cp.ast.nodes[n].c = attrs.head
        return c_lr_append(p.lexer.cp, l, n)
    }
    rule("mdecl", "mhead") <| $(h : int3) : int {
        let n = c_lr_member(p.lexer.cp, h.x, h.y, h.z, int2(-1, -1))
        if (n < 0 || !c_lr_untyped_member(p.lexer, h)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("mdecl", "mhead attrs") <| $(h : int3; a : int2) : int {
        let n = c_lr_member(p.lexer.cp, h.x, h.y, h.z, a)
        if (n < 0 || !c_lr_untyped_member(p.lexer, h)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("mhead", "dtor") <| $(d : int) => int3(c_lr_start(p.lexer.cp, d), d, -1)
    rule("mhead", "dtor COLON cond") <| $(d : int; c : CLrToken; w : int) => int3(c_lr_start(p.lexer.cp, d), d, c_lr_leave(p.lexer.cp, w))
    rule("mhead", "COLON cond") <| $(c : CLrToken; w : int) => int3(c.index, -1, c_lr_leave(p.lexer.cp, w))
    rule("record_kw", "STRUCT") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_typed_spec(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("record_kw", "UNION") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_typed_spec(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("record_head", "record_kw") <| $(t : CLrToken) => int4(t.index, -1, -1, -1)
    rule("record_head", "record_kw tag_attrs") <| $(t : CLrToken; a : int2) => int4(t.index, a.x, a.y, -1)
    rule("record_named", "record_head IDENTIFIER") <| $(h : int4; n : CLrToken) : int4 {
        return int4(h.x, h.y, h.z, p.lexer.cp.unit.toks[n.index].sym)
    }
    rule("record_named", "record_head TYPEDEF_NAME") <| $(h : int4; n : CLrToken) : int4 {
        return int4(h.x, h.y, h.z, p.lexer.cp.unit.toks[n.index].sym)
    }
    rule("enum_kw", "ENUM") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_typed_spec(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("enum_head", "enum_kw") <| $(t : CLrToken) => int4(t.index, -1, -1, -1)
    rule("enum_head", "enum_kw tag_attrs") <| $(t : CLrToken; a : int2) => int4(t.index, a.x, a.y, -1)
    rule("enum_named", "enum_head IDENTIFIER") <| $(h : int4; n : CLrToken) : int4 {
        return int4(h.x, h.y, h.z, p.lexer.cp.unit.toks[n.index].sym)
    }
    rule("enum_named", "enum_head TYPEDEF_NAME") <| $(h : int4; n : CLrToken) : int4 {
        return int4(h.x, h.y, h.z, p.lexer.cp.unit.toks[n.index].sym)
    }
    rule("tag_attrs", "TAG_ATTRIBUTE") <| $(t : CLrToken) => c_lr_append(p.lexer.cp, int2(-1, -1), t.node)
    rule("tag_attrs", "tag_attrs TAG_ATTRIBUTE") <| $(l : int2; t : CLrToken) => c_lr_append(p.lexer.cp, l, t.node)
    rule("enum_body", "enum_open enumerators RBRACE") <| $(l : CLrToken; e : int2; r : CLrToken) : int2 {
        c_lr_enum_close(p.lexer)
        return int2(1, c_lr_leave(p.lexer.cp, e.x))
    }
    rule("enum_body", "enum_open enumerators COMMA RBRACE") <| $(l : CLrToken; e : int2; c : CLrToken; r : CLrToken) : int2 {
        c_lr_enum_close(p.lexer)
        return int2(1, c_lr_leave(p.lexer.cp, e.x))
    }
    rule("enumerators", "enumerator") <| $(n : int) => c_lr_append(p.lexer.cp, int2(-1, -1), n)
    rule("enumerators", "enumerators COMMA enumerator") <| $(l : int2; c : CLrToken; n : int) => c_lr_append(p.lexer.cp, l, n)
    rule("enumerator", "IDENTIFIER") <| $(t : CLrToken) : int {
        let n = c_lr_enumerator(p.lexer.cp, t.index, int2(-1, -1), -1)
        if (n < 0) {
            c_lr_cut_at_held(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("enumerator", "IDENTIFIER attrs") <| $(t : CLrToken; a : int2) : int {
        let n = c_lr_enumerator(p.lexer.cp, t.index, a, -1)
        if (n < 0) {
            c_lr_cut_at_held(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("enumerator", "IDENTIFIER ASSIGN cond") <| $(t : CLrToken; e : CLrToken; v : int) : int {
        let n = c_lr_enumerator(p.lexer.cp, t.index, int2(-1, -1), c_lr_leave(p.lexer.cp, v))
        if (n < 0) {
            c_lr_cut_at_held(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("enumerator", "IDENTIFIER attrs ASSIGN cond") <| $(t : CLrToken; a : int2; e : CLrToken; v : int) : int {
        let n = c_lr_enumerator(p.lexer.cp, t.index, a, c_lr_leave(p.lexer.cp, v))
        if (n < 0) {
            c_lr_cut_at_held(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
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
    rule("direct", "eopen attrs gmark abstract RPAREN") <| $(l : CLrToken; a : int2; g : int; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, a.x)
    }
    rule("direct", "eopen END_GROUP") <| $(l : CLrToken; e : CLrToken) : int {
        if (!c_lr_group_mark(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_group(p.lexer, l.index, -1, -1)
    }
    rule("direct", "eopen attrs END_GROUP") <| $(l : CLrToken; a : int2; e : CLrToken) : int {
        if (!c_lr_group_mark(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_group(p.lexer, l.index, -1, a.x)
    }
    rule("direct", "eopen RPAREN") <| $(l : CLrToken; r : CLrToken) : int {
        c_lr_list_close(p.lexer)
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, l.index, 0, -1)
    }
    rule("direct", "eopen popen params_na RPAREN") <| $(l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("direct", "eopen attrs popen params_na RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("direct", "eopen popen params_na pcomma END_RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("direct", "eopen attrs popen params_na pcomma END_RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("direct", "eopen popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("direct", "eopen attrs popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("direct", "direct xopen RPAREN") <| $(d : int; l : CLrToken; r : CLrToken) : int {
        c_lr_list_close(p.lexer)
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 0, d)
    }
    rule("direct", "direct xopen popen params RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("direct", "direct xopen popen params pcomma END_RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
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
    rule("array", "array_head assign RBRACKET") <| $(h : int4; e : int; r : CLrToken) => int4(h.x, h.y | c_lr_array_end(p.lexer, r), h.z, e)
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
    rule("spec_other", "ATTRIBUTE") <| $(t : CLrToken) => t.node
    rule("spec_other", "alignas_spec") <| $(n : int) => n
    rule("attrs", "ATTRIBUTE") <| $(t : CLrToken) => c_lr_append(p.lexer.cp, int2(-1, -1), t.node)
    rule("attrs", "attrs ATTRIBUTE") <| $(l : int2; t : CLrToken) => c_lr_append(p.lexer.cp, l, t.node)
    rule("pointer", "pointer PTR_ATTRIBUTE") <| $(s : int3; q : CLrToken) : int3 {
        let l = c_lr_append(p.lexer.cp, s.yz, q.node)
        return int3(s.x, l.x, l.y)
    }
    rule("declaration", "decl_body") <| $(b : int3) : int {
        return c_lr_node(p.lexer.cp, CNode.DECL, c_lr_pack_start(p.lexer.cp, b.z, p.lexer.decl_floor), 0, b.x, b.y)
    }
    rule("declaration", "extensions decl_body") <| $(e : CLrToken; b : int3) : int {
        return c_lr_node(p.lexer.cp, CNode.DECL, e.index, 1, b.x, b.y)
    }
    rule("declaration", "static_assert") <| $(v : int) => v
    rule("declaration", "extensions static_assert") <| $(e : CLrToken; v : int) => v
    rule("extensions", "EXTENSION") <| $(t : CLrToken) => t
    rule("extensions", "extensions EXTENSION") <| $(e : CLrToken; t : CLrToken) => e
    rule("dspecs", "specs") <| $(s : int4) : int4 {
        p.lexer.decl_specs |> push(c_lr_decl_entry(s, false))
        if (p.lexer.kr_f >= 0 && !empty(p.lexer.nest) && p.lexer.nest[length(p.lexer.nest) - 1].word >= 0 && !c_lr_old_style_specs_end(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return s
    }
    rule("decl_body", "dspecs SEMI") <| $(s : int4; t : CLrToken) : int3 {
        p.lexer.decl_specs |> pop()
        return int3(s.x, -1, s.w)
    }
    rule("decl_body", "nots SEMI") <| $(s : int4; t : CLrToken) => int3(s.x, -1, s.w)
    rule("untyped_head", "nots %prec UNTYPED") <| $(s : int4) : int4 {
        p.lexer.decl_specs |> push(c_lr_decl_entry(s, true))
        p.lexer.untyped_name = -1
        if (p.lexer.kr_f >= 0 && !empty(p.lexer.nest) && p.lexer.nest[length(p.lexer.nest) - 1].word >= 0 && !c_lr_old_style_specs_end(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return s
    }
    rule("declaration", "untyped_head decl_head BAD_BODY") <| $(s : int4; n : int; t : CLrToken) : int {
        p.lexer.decl_specs |> pop()
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("decl_body", "untyped_head init_decls SEMI") <| $(s : int4; l : int2; t : CLrToken) : int3 {
        p.lexer.decl_specs |> pop()
        return int3(s.x, l.x, s.w)
    }
    rule("decl_body", "untyped_head init_decls COMMA END_CUT") <| $(s : int4; l : int2; c : CLrToken; e : CLrToken) : int3 {
        p.lexer.decl_specs |> pop()
        return int3(s.x, l.x, s.w)
    }
    rule("declaration", "untyped_head decl_head compound") <| $(s : int4; n : int; body : int) : int {
        p.lexer.decl_specs |> pop()
        bison_refuse(p, c_lr_untyped_definition(p.lexer))
        return -1
    }
    rule("declaration", "untyped_head decl_head old_decls kr_open compound") <| $(s : int4; n : int; l : int2; k : int; body : int) : int {
        p.lexer.decl_specs |> pop()
        bison_refuse(p, c_lr_untyped_definition(p.lexer))
        return -1
    }
    rule("decl_body", "dspecs init_decls SEMI") <| $(s : int4; l : int2; t : CLrToken) : int3 {
        p.lexer.decl_specs |> pop()
        return int3(s.x, l.x, s.w)
    }
    rule("decl_body", "dspecs init_decls COMMA END_CUT") <| $(s : int4; l : int2; c : CLrToken; e : CLrToken) : int3 {
        p.lexer.decl_specs |> pop()
        return int3(s.x, l.x, s.w)
    }
    rule("init_decls", "init_decl") <| $(n : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), n)
    }
    rule("init_decls", "init_decls COMMA init_decl") <| $(l : int2; c : CLrToken; n : int) : int2 {
        return c_lr_append(p.lexer.cp, l, n)
    }
    rule("init_decls", "init_decls COMMA attrs init_decl") <| $(l : int2; c : CLrToken; a : int2; n : int) : int2 {
        p.lexer.cp.ast.nodes[a.y].next = p.lexer.cp.ast.nodes[n].d
        p.lexer.cp.ast.nodes[n].d = a.x
        return c_lr_append(p.lexer.cp, l, n)
    }
    rule("init_decl", "decl_head") <| $(n : int) => n
    rule("init_decl", "init_head initializer") <| $(n : int; v : int) : int {
        p.lexer.cp.ast.nodes[n].b = v
        return n
    }
    rule("init_head", "decl_head ASSIGN") <| $(n : int; a : CLrToken) : int {
        if (c_lr_typedef_decl(p.lexer)) {
            c_lr_failure(p.lexer.cp, a.index, c_lr_semi_error(p.lexer, a.index, "{c_where(p.lexer.cp.unit, a.index)}: expected ';'"))
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("declaration", "dspecs decl_head compound") <| $(s : int4; n : int; body : int) : int {
        p.lexer.decl_specs |> pop()
        return c_lr_definition(p.lexer.cp, c_lr_pack_start(p.lexer.cp, s.w, p.lexer.decl_floor), 0, s.x, n, body)
    }
    rule("declaration", "dspecs decl_head old_decls kr_open compound") <| $(s : int4; n : int; l : int2; k : int; body : int) : int {
        p.lexer.decl_specs |> pop()
        let d = c_lr_definition(p.lexer.cp, c_lr_pack_start(p.lexer.cp, s.w, p.lexer.decl_floor), 0, s.x, n, body)
        p.lexer.cp.ast.nodes[d].c = l.x
        return d
    }
    rule("declaration", "extensions dspecs decl_head old_decls kr_open compound") <| $(e : CLrToken; s : int4; n : int; l : int2; k : int; body : int) : int {
        p.lexer.decl_specs |> pop()
        let d = c_lr_definition(p.lexer.cp, e.index, 1, s.x, n, body)
        p.lexer.cp.ast.nodes[d].c = l.x
        return d
    }
    rule("declaration", "dspecs decl_head BAD_BODY") <| $(s : int4; n : int; t : CLrToken) : int {
        p.lexer.decl_specs |> pop()
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("declaration", "extensions dspecs decl_head BAD_BODY") <| $(e : CLrToken; s : int4; n : int; t : CLrToken) : int {
        p.lexer.decl_specs |> pop()
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("kr_open", "") <| $() : int {
        if (!c_lr_kr_open(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return 0
    }
    rule("kr_start", "") <| $() : int {
        if (!c_lr_kr_start(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return 0
    }
    rule("old_decls", "kr_start old_decl") <| $(k : int; n : int) => c_lr_append(p.lexer.cp, int2(-1, -1), n)
    rule("kr_mark", "") <| $() : int {
        c_lr_kr_mark(p.lexer)
        return 0
    }
    rule("old_decls", "old_decls kr_mark old_decl") <| $(l : int2; m : int; n : int) => c_lr_append(p.lexer.cp, l, n)
    rule("old_decl", "decl_body") <| $(b : int3) : int {
        if (!c_lr_old_decl(p.lexer, b)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.DECL, c_lr_pack_start(p.lexer.cp, b.z, 0), 0, b.x, b.y)
    }
    rule("declaration", "extensions dspecs decl_head compound") <| $(e : CLrToken; s : int4; n : int; body : int) : int {
        p.lexer.decl_specs |> pop()
        return c_lr_definition(p.lexer.cp, e.index, 1, s.x, n, body)
    }
    rule("dtor", "ndecl") <| $(d : int) : int {
        if (!c_lr_dtor_context(p.lexer, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return d
    }
    rule("asm_label", "ASM LPAREN strings RPAREN") <| $(k : CLrToken; l : CLrToken; s : int3; r : CLrToken) : int {
        c_lr_asm_label_close(p.lexer)
        let prefix = c_lr_asm_prefix(p.lexer.cp, s.x, s.y)
        if (prefix != 0) {
            c_lr_fail(p.lexer.cp, r.index, "cannot use {prefix == 4 ? "wide" : "unicode"} string literal in 'asm'")
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.ASM_LABEL, k.index, 0, c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.STRING, s.x, 0, s.x, s.y), s.x + s.y - 1))
    }
    rule("decl_head", "dtor") <| $(d : int) : int {
        let n = c_lr_init_declarator(p.lexer, d, -1)
        if (n < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("decl_head", "dtor asm_label") <| $(d : int; a : int) : int {
        let n = c_lr_init_declarator(p.lexer, d, a)
        if (n < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("decl_head", "dtor attrs") <| $(d : int; l : int2) : int {
        let n = c_lr_init_declarator(p.lexer, d, -1, l.x)
        if (n < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("decl_head", "dtor asm_label attrs") <| $(d : int; a : int; l : int2) : int {
        let n = c_lr_init_declarator(p.lexer, d, a, l.x)
        if (n < 0) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return n
    }
    rule("ndecl", "ndirect") <| $(d : int) => d
    rule("ndecl", "pointer ndecl") <| $(s : int3; d : int) : int {
        return c_lr_leave(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.D_POINTER, s.x, 0, d, s.y))
    }
    rule("ndirect", "IDENTIFIER") <| $(t : CLrToken) => c_lr_untyped_name(p.lexer, t.index)
    rule("ndirect", "TYPEDEF_NAME") <| $(t : CLrToken) => c_lr_untyped_name(p.lexer, t.index)
    rule("gparen", "LPAREN") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_declarator_level(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("ndirect", "gparen ndecl RPAREN") <| $(l : CLrToken; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, -1)
    }
    rule("ndirect", "gparen attrs ndecl RPAREN") <| $(l : CLrToken; a : int2; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, a.x)
    }
    rule("ndirect", "ndirect array") <| $(d : int; a : int4) : int {
        return c_lr_array(p.lexer.cp, c_lr_start(p.lexer.cp, d), d, a)
    }
    rule("ndirect", "ndirect fopen RPAREN") <| $(d : int; l : CLrToken; r : CLrToken) : int {
        c_lr_list_close(p.lexer)
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 0, d)
    }
    rule("ndirect", "ndirect fopen popen params RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("ndirect", "ndirect fopen popen params pcomma END_RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("ndirect", "ndirect fopen popen params pcomma ELLIPSIS RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 1, d, ps.x)
    }
    rule("ndirect", "ndirect fopen idlist RPAREN") <| $(d : int; l : CLrToken; ids : int2; r : CLrToken) : int {
        c_lr_idlist_close(p.lexer)
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 2, d, ids.x)
    }
    rule("fopen", "LPAREN") <| $(t : CLrToken) : CLrToken {
        c_lr_list_open(p.lexer, t.index, false)
        return t
    }
    rule("xopen", "LPAREN") <| $(t : CLrToken) : CLrToken {
        c_lr_list_open(p.lexer, t.index, true)
        return t
    }
    rule("eopen", "LPAREN") <| $(t : CLrToken) : CLrToken {
        if (!c_lr_paren_open(p.lexer, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return t
    }
    rule("gmark", "") <| $() : int {
        if (!c_lr_group_mark(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return 0
    }
    rule("idlist", "IDENTIFIER") <| $(t : CLrToken) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), c_lr_node(p.lexer.cp, CNode.IDENT_PARAM, t.index, 0, p.lexer.cp.unit.toks[t.index].sym))
    }
    rule("idlist", "idlist COMMA IDENTIFIER") <| $(l : int2; c : CLrToken; t : CLrToken) : int2 {
        if (!c_lr_idlist_redeclared(p.lexer, l.x, t.index)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_append(p.lexer.cp, l, c_lr_node(p.lexer.cp, CNode.IDENT_PARAM, t.index, 0, p.lexer.cp.unit.toks[t.index].sym))
    }
    rule("popen", "") <| $() : int {
        if (!c_lr_params_scope(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return 0
    }
    rule("params", "param") <| $(n : int) : int2 {
        return c_lr_append(p.lexer.cp, int2(-1, -1), n)
    }
    rule("pcomma", "COMMA") <| $(t : CLrToken) : CLrToken {
        c_lr_param_next(p.lexer, t.index)
        return t
    }
    rule("params", "params pcomma param") <| $(l : int2; c : CLrToken; n : int) : int2 {
        return c_lr_append(p.lexer.cp, l, n)
    }
    rule("param", "specs") <| $(s : int4) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.PARAM, c_lr_pack_start(p.lexer.cp, s.w, 0), 0, s.x, -1, -1)
    }
    rule("param", "specs pdecl") <| $(s : int4; d : int) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        if (!c_lr_param_redeclared(p.lexer, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        c_declare(p.lexer.cp, c_declarator_name(p.lexer.cp.ast, d), CBinding.ORDINARY)
        c_lr_param_bound(p.lexer, d)
        if (!c_lr_param_array_context(p.lexer.cp, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.PARAM, c_lr_pack_start(p.lexer.cp, s.w, 0), 0, s.x, d, -1)
    }
    rule("param", "specs pdecl attrs") <| $(s : int4; d : int; a : int2) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        if (!c_lr_param_redeclared(p.lexer, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        c_declare(p.lexer.cp, c_declarator_name(p.lexer.cp.ast, d), CBinding.ORDINARY)
        c_lr_param_bound(p.lexer, d)
        if (!c_lr_param_array_context(p.lexer.cp, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.PARAM, c_lr_pack_start(p.lexer.cp, s.w, 0), 0, s.x, d, a.x)
    }
    rule("untyped_phead", "nots %prec UNTYPED") <| $(s : int4) => s
    rule("param", "untyped_phead") <| $(s : int4) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        c_lr_missing_param(p.lexer, s)
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("param", "untyped_phead pdecl") <| $(s : int4; d : int) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        c_lr_untyped_param(p.lexer, d)
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("param", "untyped_phead pdecl attrs") <| $(s : int4; d : int; a : int2) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        c_lr_untyped_param(p.lexer, d)
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("untyped_phead_na", "nots_na %prec UNTYPED") <| $(s : int4) => s
    rule("param_na", "untyped_phead_na") <| $(s : int4) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        c_lr_untyped_param(p.lexer, -1)
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("param_na", "untyped_phead_na pdecl") <| $(s : int4; d : int) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        c_lr_untyped_param(p.lexer, d)
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("param_na", "untyped_phead_na pdecl attrs") <| $(s : int4; d : int; a : int2) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        c_lr_untyped_param(p.lexer, d)
        bison_refuse(p, p.lexer.cp.err)
        return -1
    }
    rule("param_na", "specs_na") <| $(s : int4) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.PARAM, c_lr_pack_start(p.lexer.cp, s.w, 0), 0, s.x, -1, -1)
    }
    rule("param_na", "specs_na pdecl") <| $(s : int4; d : int) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        if (!c_lr_param_redeclared(p.lexer, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        c_declare(p.lexer.cp, c_declarator_name(p.lexer.cp.ast, d), CBinding.ORDINARY)
        c_lr_param_bound(p.lexer, d)
        if (!c_lr_param_array_context(p.lexer.cp, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.PARAM, c_lr_pack_start(p.lexer.cp, s.w, 0), 0, s.x, d, -1)
    }
    rule("param_na", "specs_na pdecl attrs") <| $(s : int4; d : int; a : int2) : int {
        if (p.lexer.nest[length(p.lexer.nest) - 1].word >= 0) {
            c_lr_param_word_fail(p.lexer)
            bison_refuse(p, p.lexer.cp.err)
        }
        if (!c_lr_param_redeclared(p.lexer, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        c_declare(p.lexer.cp, c_declarator_name(p.lexer.cp.ast, d), CBinding.ORDINARY)
        c_lr_param_bound(p.lexer, d)
        if (!c_lr_param_array_context(p.lexer.cp, d)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_node(p.lexer.cp, CNode.PARAM, c_lr_pack_start(p.lexer.cp, s.w, 0), 0, s.x, d, a.x)
    }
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
    rule("pdirect", "IDENTIFIER") <| $(t : CLrToken) => c_lr_param_named(p.lexer, t.index)
    rule("pdirect", "TYPEDEF_NAME") <| $(t : CLrToken) => c_lr_param_named(p.lexer, t.index)
    rule("pdirect", "eopen gmark qdecl RPAREN") <| $(l : CLrToken; g : int; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, -1)
    }
    rule("pdirect", "eopen attrs gmark qdecl RPAREN") <| $(l : CLrToken; a : int2; g : int; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, a.x)
    }
    rule("pdirect", "eopen END_GROUP") <| $(l : CLrToken; e : CLrToken) : int {
        if (!c_lr_group_mark(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_group(p.lexer, l.index, -1, -1)
    }
    rule("pdirect", "eopen attrs END_GROUP") <| $(l : CLrToken; a : int2; e : CLrToken) : int {
        if (!c_lr_group_mark(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_group(p.lexer, l.index, -1, a.x)
    }
    rule("pdirect", "array") <| $(a : int4) : int {
        return c_lr_array(p.lexer.cp, a.x, -1, a)
    }
    rule("pdirect", "pdirect array") <| $(d : int; a : int4) : int {
        return c_lr_array(p.lexer.cp, c_lr_start(p.lexer.cp, d), d, a)
    }
    rule("pdirect", "eopen RPAREN") <| $(l : CLrToken; r : CLrToken) : int {
        c_lr_list_close(p.lexer)
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, l.index, 0, -1)
    }
    rule("pdirect", "eopen popen params_na RPAREN") <| $(l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("pdirect", "eopen attrs popen params_na RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("pdirect", "eopen popen params_na pcomma END_RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("pdirect", "eopen attrs popen params_na pcomma END_RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("pdirect", "eopen popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("pdirect", "eopen attrs popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("pdirect", "pdirect xopen RPAREN") <| $(d : int; l : CLrToken; r : CLrToken) : int {
        c_lr_list_close(p.lexer)
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 0, d)
    }
    rule("pdirect", "pdirect xopen popen params RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("pdirect", "pdirect xopen popen params pcomma END_RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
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
    rule("qdirect", "IDENTIFIER") <| $(t : CLrToken) => c_lr_param_named(p.lexer, t.index)
    rule("qdirect", "eopen gmark qdecl RPAREN") <| $(l : CLrToken; g : int; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, -1)
    }
    rule("qdirect", "eopen attrs gmark qdecl RPAREN") <| $(l : CLrToken; a : int2; g : int; d : int; r : CLrToken) : int {
        return c_lr_group(p.lexer, l.index, d, a.x)
    }
    rule("qdirect", "eopen END_GROUP") <| $(l : CLrToken; e : CLrToken) : int {
        if (!c_lr_group_mark(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_group(p.lexer, l.index, -1, -1)
    }
    rule("qdirect", "eopen attrs END_GROUP") <| $(l : CLrToken; a : int2; e : CLrToken) : int {
        if (!c_lr_group_mark(p.lexer)) {
            bison_refuse(p, p.lexer.cp.err)
        }
        return c_lr_group(p.lexer, l.index, -1, a.x)
    }
    rule("qdirect", "array") <| $(a : int4) : int {
        return c_lr_array(p.lexer.cp, a.x, -1, a)
    }
    rule("qdirect", "qdirect array") <| $(d : int; a : int4) : int {
        return c_lr_array(p.lexer.cp, c_lr_start(p.lexer.cp, d), d, a)
    }
    rule("qdirect", "eopen RPAREN") <| $(l : CLrToken; r : CLrToken) : int {
        c_lr_list_close(p.lexer)
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, l.index, 0, -1)
    }
    rule("qdirect", "eopen popen params_na RPAREN") <| $(l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("qdirect", "eopen attrs popen params_na RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("qdirect", "eopen popen params_na pcomma END_RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("qdirect", "eopen attrs popen params_na pcomma END_RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 0, -1, ps.x)
    }
    rule("qdirect", "eopen popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("qdirect", "eopen attrs popen params_na pcomma ELLIPSIS RPAREN") <| $(l : CLrToken; a : int2; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        c_lr_params_attributes(p.lexer.cp, ps.x, a)
        return c_lr_function(p.lexer, l.index, 1, -1, ps.x)
    }
    rule("qdirect", "qdirect xopen RPAREN") <| $(d : int; l : CLrToken; r : CLrToken) : int {
        c_lr_list_close(p.lexer)
        return c_lr_node(p.lexer.cp, CNode.D_FUNCTION, c_lr_start(p.lexer.cp, d), 0, d)
    }
    rule("qdirect", "qdirect xopen popen params RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("qdirect", "qdirect xopen popen params pcomma END_RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 0, d, ps.x)
    }
    rule("qdirect", "qdirect xopen popen params pcomma ELLIPSIS RPAREN") <| $(d : int; l : CLrToken; o : int; ps : int2; c : CLrToken; e : CLrToken; r : CLrToken) : int {
        return c_lr_function(p.lexer, c_lr_start(p.lexer.cp, d), 1, d, ps.x)
    }
    rule("static_assert", "STATIC_ASSERT LPAREN cond RPAREN SEMI") <| $(k : CLrToken; l : CLrToken; c : int; r : CLrToken; s : CLrToken) : int {
        return c_lr_node(p.lexer.cp, CNode.STATIC_ASSERT, k.index, 0, c_lr_leave(p.lexer.cp, c), -1)
    }
    rule("static_assert", "STATIC_ASSERT LPAREN cond COMMA strings RPAREN SEMI") <| $(k : CLrToken; l : CLrToken; c : int; m : CLrToken; s : int3; r : CLrToken; e : CLrToken) : int {
        let message = c_lr_ends(p.lexer.cp, c_lr_node(p.lexer.cp, CNode.STRING, s.x, 0, s.x, s.y), s.x + s.y - 1)
        return c_lr_node(p.lexer.cp, CNode.STATIC_ASSERT, k.index, 0, c_lr_leave(p.lexer.cp, c), message)
    }
    root("start")
}

// the construct the entry's `lead` terminal names (none: an expression) at the RD parser's cursor,
// read as the RD parser's matching entry reads it
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-stop")]
def private lr_entry(var p : CLrParser; lead : int; file_place : bool = false) : int {
    p.failed = false
    p.err = ""
    p.pending = false
    p.lexer.failed = false
    p.lexer.err = ""
    p.lexer.lead = lead
    p.lexer.nest |> clear()
    p.lexer.slot = lead == int(CLrTok.CONST_START) ? CLrSlot.CONSTANT : CLrSlot.ASSIGN
    p.lexer.operand = true
    p.lexer.after_type = false
    p.lexer.top_comma = lead == 0 || lead == int(CLrTok.STMT_START)
    p.lexer.statement = lead == int(CLrTok.STMT_START)
    p.lexer.type_entry = lead == int(CLrTok.TYPE_START)
    p.lexer.file_entry = file_place
    p.lexer.decl_specs |> clear()
    p.lexer.untyped_name = -1
    p.lexer.decl_index = 0
    p.lexer.idlist_at = -1
    p.lexer.list_first = 0
    p.lexer.ptr_attr = false
    p.lexer.ptr_qual = -1
    p.lexer.at_end = false
    p.lexer.entry_at = p.lexer.cp.pos
    p.lexer.decl_floor = p.lexer.cp.pos
    p.lexer.frames |> clear()
    p.lexer.label_end = -1
    p.lexer.case_level = -1
    p.lexer.chain_item = false
    p.lexer.item_end = -1
    p.lexer.label_attr_at = -1
    p.lexer.stmt_attr_at = -1
    p.lexer.asm_qual_at = -1
    p.lexer.asm_level = -1
    p.lexer.asm_colons = 0
    p.lexer.asm_goto = false
    p.lexer.block_at = -1
    p.lexer.item_due = false
    p.lexer.body_at = -1
    p.lexer.pass_end = -1
    p.lexer.pass_prev = -1
    p.lexer.pass_label = false
    p.lexer.fp_due = -1
    p.lexer.kr_f = -1
    p.lexer.kr_word = -1
    p.lexer.kr_name = -1
    p.lexer.kr_at = -1
    let marks = length(p.lexer.cp.scopes.marks)
    if (lead == int(CLrTok.DECL_START)) {
        p.lexer.nest |> push(CLrBracket(kind = CLrNest.DECL, part = CLrItem.START, at = p.lexer.cp.pos, file = file_place))
        p.lexer.slot = CLrSlot.NONE
        p.lexer.operand = false
    }
    let depth = p.lexer.cp.depth
    let e = p.counted ? c_thin_parse_counted(p) : c_thin_parse(p)
    if (p.failed) {
        if (!p.lexer.cp.failed) {
            c_lr_refused(p.lexer, p.err)
        }
        c_lr_close_scopes(p.lexer, marks)
        p.lexer.cp.pos = p.lexer.cp.last
        p.lexer.cp.depth = depth
        return -1
    } elif (p.pending) {
        p.lexer.cp.pos = p.lexer.tok.index
        p.pending = false
    }
    c_lr_prefix_closed(p.lexer, marks)
    p.lexer.cp.depth = depth
    return e
}

//! The expression at the RD parser's cursor (`p.lexer.cp`), read by the LR grammar as
//! `c_expression` reads it: its node, the cursor left at the token after it; on an error the RD
//! parser's `failed` and `err` set and the cursor at the end.
def c_lr_expression(var p : CLrParser) : int => lr_entry(p, 0)

//! The constant expression at the RD parser's cursor, read as `c_constant_expression` reads it: a
//! conditional expression, one nesting level; otherwise as `c_lr_expression`.
def c_lr_constant_expression(var p : CLrParser) : int => lr_entry(p, int(CLrTok.CONST_START))

//! The assignment expression at the RD parser's cursor, read as `c_assignment` reads it; otherwise
//! as `c_lr_expression`.
def c_lr_assignment(var p : CLrParser) : int => lr_entry(p, int(CLrTok.ASSIGN_START))

//! The declaration at the RD parser's cursor and its `;`, read as `c_declaration` reads it, each
//! declared name bound in the RD parser's scope table where `c_declaration` binds it; otherwise as
//! `c_lr_expression`.
def c_lr_declaration(var p : CLrParser) : int => lr_entry(p, int(CLrTok.DECL_START))

//! The unit at the RD parser's cursor to its end, read as `c_unit` reads it: each external declaration
//! - a function definition among them - by the declaration entry at file scope, the pragma
//! annotations before one passed (`c_lr_file_pragmas`), the options in force kept for its first token,
//! a `;` alone and a file-scope asm read by the adapter; the first error ends the unit; then the held
//! refusal. A `unit` node over the list.
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-lr-unit")]
def c_lr_unit(var p : CLrParser) : int {
    let at = p.lexer.cp.pos
    var list = int2(-1, -1)
    while (!p.lexer.cp.failed && p.lexer.cp.unit.toks[p.lexer.cp.pos].kind != int(CTok.EOF)) {
        p.lexer.cp.decl_start = p.lexer.cp.pos
        continue if (c_lr_file_pragmas(p.lexer.cp))
        c_lr_fp_mark(p.lexer.cp, p.lexer.cp.pos)
        var t = p.lexer.cp.pos
        while (p.lexer.cp.unit.toks[t].kind == int(CTok.EXTENSION)) {
            t++
        }
        let k = p.lexer.cp.unit.toks[t].kind
        if (k == int(CTok.SEMI)) {
            p.lexer.cp.pos = t + 1
        } elif (k == int(CTok.ASM)) {
            p.lexer.cp.pos = t
            c_lr_file_scope_asm(p.lexer.cp)
        } else {
            let n = lr_entry(p, int(CLrTok.DECL_START), true)
            if (n >= 0) {
                list = c_lr_append(p.lexer.cp, list, n)
            }
        }
    }
    c_expect_end(p.lexer.cp)
    return c_lr_node(p.lexer.cp, CNode.UNIT, at, 0, list.x)
}

//! The unit at RD parser `p`'s cursor read by `c_lr_unit`: `p` moved into an LR parser for the read
//! and back after it, so the tree, the tables, the cursor and the error are `p`'s, as `c_unit`
//! leaves them.
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch")]
def c_lr_unit_of(var p : CParser) : int {
    var lr : CLrParser
    swap(lr.lexer.cp, p)
    let u = c_lr_unit(lr)
    swap(p, lr.lexer.cp)
    p.read_by_lr = true
    unsafe {
        delete lr
    }
    return u
}

//! The statement at the RD parser's cursor, read as `c_statement` reads it, its labels, declarations
//! and substatements included; otherwise as `c_lr_expression`.
[arch(at="ARCHITECTURE_GRAMMAR.md#c-lr-statements")]
def c_lr_statement(var p : CLrParser) : int => lr_entry(p, int(CLrTok.STMT_START))

//! The type name at the RD parser's cursor, read as the RD parser's type-name entry reads it - `in_parens` when a `)`
//! closes it; otherwise as `c_lr_expression`.
def c_lr_type_name(var p : CLrParser; in_parens : bool = false) : int {
    p.lexer.in_parens = in_parens
    return lr_entry(p, int(CLrTok.TYPE_START))
}

//! the assignment expression at the RD parser's cursor in `cp`, read by the LR grammar's own parser
//! over it, as `c_lr_assignment` reads it
def private lr_assignment_at(var cp : CParser) : int {
    var inner : CLrParser
    inner.lexer.cp <- cp
    let n = c_lr_assignment(inner)
    cp <- inner.lexer.cp  // nolint:PERF030 - cp was moved into inner above and holds nothing
    return n
}

//! the constant expression at the RD parser's cursor in `cp`, read by the LR grammar's own parser
//! over it, as `c_lr_constant_expression` reads it
def private lr_constant_at(var cp : CParser) : int {
    var inner : CLrParser
    inner.lexer.cp <- cp
    let n = c_lr_constant_expression(inner)
    cp <- inner.lexer.cp  // nolint:PERF030 - cp was moved into inner above and holds nothing
    return n
}

//! the type name at the RD parser's cursor in `cp`, read by the LR grammar's own parser over it, as
//! `c_lr_type_name` reads it
def private lr_type_name_at(var cp : CParser) : int {
    var inner : CLrParser
    inner.lexer.cp <- cp
    let n = c_lr_type_name(inner)
    cp <- inner.lexer.cp  // nolint:PERF030 - cp was moved into inner above and holds nothing
    return n
}

//! The count of the grammar's LR states: the rows of its `state_items` table, each read by `c_lr_state_kernel`.
def c_lr_state_count() : int => length(c_thin_items)

//! `c_lr_state_kernel`: state `s`'s kernel items in words, from the grammar's `state_items` table
def private lr_state_kernel(s : int) : array<string> => <- clone_to_move(c_thin_items[s])

[init]
def private c_lr_entries_init() {
    c_lr_state_kernel = @@lr_state_kernel
    c_lr_assignment_at = @@lr_assignment_at
    c_lr_type_name_at = @@lr_type_name_at
    c_lr_constant_at = @@lr_constant_at
}
