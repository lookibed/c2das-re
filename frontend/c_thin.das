options gen2
options indenting = 4
options solid_context = true

module c_thin public

require bison/bison_macro public
require c_lr public

//! The thin LR mode's lexer adapter and the helpers its grammar's actions call: a word is `IDENTIFIER` or
//! `TYPEDEF_NAME` by the scopes the actions open, close and bind in; nothing here knows which construct is open. An
//! overload named as one of `c_lr.das` over `CLrLexer` does that one's work with no bracket to keep.

//! The adapter: the RD parser's state, the token held, the entry's lead terminal.
struct CThinLexer {
    cp : CParser
    tok : CLrToken
    line : int
    col : int
    failed : bool
    err : string
    file : string
    file_seen : int     //!< one past the id of the file `file` names, 0 before the first scan
    lead : int
    at_end : bool       //!< the scan met the end of input: the driver's lookahead is that, not `tok`
    decl_specs : array<int>     //!< per open declaration, innermost last, its specifiers' entry (`c_lr_decl_entry`)
    statement_scopes : int      //!< the scopes of `for` declarations open above the innermost block's
    suspended : int             //!< the innermost scopes whose bindings a word does not see, 0 or `statement_scopes`
}

//! The parser: the driver's status over the adapter.
struct CThinParser : ParserStatus {
    lexer : CThinLexer
}

//! The refusal of construct `what` at token `t`, in the RD parser's words for one it does not take.
[cold_path]
def c_thin_refuse(var cp : CParser; t : int; what : string) {
    if (!cp.failed) {
        c_lr_refuse(cp, t, "{what} is not parsed")
    }
}

//! `c_thin_refuse` at token `t`, which starts the construct; no node.
def c_thin_outside(var lx : CThinLexer; t : CLrToken; what : string) : int {
    c_thin_refuse(lx.cp, t.index, what)
    return -1
}

//! Token `t`, the keyword a statement or a label outside the class starts with, refused as `what`.
def c_thin_keyword(var lx : CThinLexer; t : CLrToken; what : string) : CLrToken {
    c_thin_refuse(lx.cp, t.index, what)
    return t
}

//! The construct a keyword names that the RD parser refuses wherever it stands, "" for any other kind.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def private thin_refused(k : int) : string {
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

// the construct token `tk` names by its kind alone that the class leaves out or the RD parser refuses, "" for none
[arch(at="ARCHITECTURE_THIN.md#c-thin-class")]
def private outside_word(tk : CToken) : string {
    if (tk.kind == int(CTok.ATTRIBUTE)) {
        return "an attribute"
    } elif (tk.kind == int(CTok.ALIGNAS)) {
        return "an _Alignas specifier"
    } elif (tk.kind == int(CTok.ASM)) {
        return "asm"
    }
    return tk.annot != CAnnot.none ? "a pragma" : thin_refused(tk.kind)
}

// symbol `sym` names a typedef outside the innermost `scopes` scopes: the first binding one of them made of it holds
// what it was before
[arch(at="ARCHITECTURE_THIN.md#c-thin-suspended"), cold_path]
def private typedef_outside(cp : CParser; sym, scopes : int) : bool {
    for (at in range(cp.scopes.marks[length(cp.scopes.marks) - scopes], length(cp.scopes.undo))) {
        return (cp.scopes.undo[at].was & C_SCOPE_KIND) == int(CBinding.TYPEDEF) if (cp.scopes.undo[at].sym == sym)
    }
    return c_is_typedef(cp, sym)
}

//! The next token for the driver: the entry's lead terminal first, a word by the scopes now, any other token as it is.
[arch(at="ARCHITECTURE_THIN.md#c-thin-scan")]
def c_thin_scan(var lx : CThinLexer) : bool {
    let t = lx.cp.pos
    let tk & = unsafe(lx.cp.unit.toks[t])
    if (tk.file + 1 != lx.file_seen) {
        lx.file_seen = tk.file + 1
        lx.file = c_file_name(lx.cp.unit, tk.file)
    }
    lx.line = tk.line
    lx.col = tk.col
    let led = lx.lead != 0
    var kind = led ? lx.lead : tk.kind
    lx.lead = 0
    if (kind == int(CTok.IDENTIFIER)) {
        let named = lx.suspended > 0 ? typedef_outside(lx.cp, tk.sym, lx.suspended) : c_is_typedef(lx.cp, tk.sym)
        kind = int(named ? CLrTok.TYPEDEF_NAME : CLrTok.IDENTIFIER)
    } elif (!led && (kind >= int(CTok.ALIGNAS) || kind == int(CTok.UNKNOWN))) {
        let what = outside_word(tk)
        if (!empty(what)) {
            c_thin_refuse(lx.cp, t, what)
        }
    }
    if (lx.cp.failed) {
        lx.failed = true
        lx.err = lx.cp.err
        return false
    }
    lx.at_end = kind == int(CTok.EOF)
    return false if (lx.at_end)
    lx.cp.pos += led ? 0 : 1
    lx.tok = CLrToken(kind = kind, line = tk.line, col = tk.col, index = t, node = -1)
    return true
}

// the RD parser's refusal of a level past `C_MAX_DEPTH` at token `t`
[cold_path]
def private too_deep(var cp : CParser; t : int) {
    c_thin_refuse(cp, t, "nesting deeper than {C_MAX_DEPTH} levels")
}

//! One level for the operand, the type name or the prefix operator at token `t`.
[arch(at="ARCHITECTURE_THIN.md#c-thin-levels")]
def c_thin_enter(var lx : CThinLexer; t : int) {
    lx.cp.depth++
    if (lx.cp.depth > C_MAX_DEPTH) {
        too_deep(lx.cp, t)
    }
}

//! The level of a cast at its `(` and the one of its type name, whose first token is held.
[arch(at="ARCHITECTURE_THIN.md#c-thin-levels")]
def c_thin_enter_cast(var lx : CThinLexer) {
    lx.cp.depth += 2
    if (lx.cp.depth > C_MAX_DEPTH) {
        too_deep(lx.cp, lx.cp.depth - 1 > C_MAX_DEPTH ? lx.tok.index - 1 : lx.tok.index)
    }
}

//! One level at token `t`, a declarator's `*` or group `(`; false past the bound.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def c_lr_declarator_level(var lx : CThinLexer; t : int) : bool {
    lx.cp.depth++
    if (lx.cp.depth > C_MAX_DEPTH) {
        too_deep(lx.cp, t)
    }
    return !lx.cp.failed
}

//! The level of a parameter's or a type name's group, whose `(` stands before the held token.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def c_lr_group_mark(var lx : CThinLexer) : bool => c_lr_declarator_level(lx, lx.tok.index - 1)

//! A group over declarator `d` at its `(`, token `at`, its level left.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def c_lr_group(var lx : CThinLexer; at, d, attrs : int) : int => c_lr_leave(lx.cp, c_lr_node(lx.cp, CNode.D_PAREN, at, 0, d, attrs))

//! The scope and the level of a parameter list whose first token is held.
[arch(at="ARCHITECTURE_THIN.md#c-thin-scan")]
def c_lr_params_scope(var lx : CThinLexer) : bool {
    c_scope_open(lx.cp)
    return c_lr_declarator_level(lx, lx.tok.index)
}

//! A function declarator over `inner` with the parameters `params`, its scope and its level closed, before the token
//! after its `)` is read.
[arch(at="ARCHITECTURE_THIN.md#c-thin-scan")]
def c_lr_function(var lx : CThinLexer; at, op, inner, params : int) : int {
    let f = c_lr_node(lx.cp, CNode.D_FUNCTION, at, op, inner, params)
    c_lr_close_params(lx.cp, f)
    return c_lr_leave(lx.cp, f)
}

//! The level of an array's size, counted from its `[`; `c_thin_sized` checks it at the size.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def c_lr_array_open(var lx : CThinLexer) {
    lx.cp.depth++
}

//! That level left where the brackets hold no size; no flag for the declarator.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats"), unused_argument(r)]
def c_lr_array_end(var lx : CThinLexer; r : CLrToken) : int => c_lr_leave(lx.cp, 0)

//! Array size `e`, whose level its own action left, refused where that level is past the bound.
def c_thin_sized(var lx : CThinLexer; e : int) : int {
    c_lr_declarator_level(lx, lx.cp.ast.nodes[e].tok)
    return c_lr_leave(lx.cp, e)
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

//! The sets of type specifiers that combine, as `c_lr.das` lists them for the old grammar.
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

//! Set `set` of type specifiers with the one of kind `k` added, -1 where it combines with none of `SPEC_SETS`.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def private thin_specifier(set, k : int) : int {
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

//! Set `set` of storage classes with the one of kind `k` added, -1 where C11 6.7.1p2 forbids the pair.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def private thin_storage(set, k : int) : int {
    let bit = 1 << (k - int(CTok.TYPEDEF))
    let thread = 1 << (int(CTok.THREAD_LOCAL) - int(CTok.TYPEDEF))
    let joined = set | bit
    let others = joined & ~thread
    let static_or_extern = (1 << (int(CTok.STATIC) - int(CTok.TYPEDEF))) | (1 << (int(CTok.EXTERN) - int(CTok.TYPEDEF)))
    let two_classes = (others & (others - 1)) != 0
    let thread_misplaced = (joined & thread) != 0 && (others & ~static_or_extern) != 0
    return two_classes || thread_misplaced ? -1 : joined
}

// specifier list `l` marked refused, as its rules ask: `what` at token `t` does not combine with those before it
[cold_path]
def private clash(var lx : CThinLexer; l : int4; t : int; what : string) : int4 {
    c_lr_fail(lx.cp, t, "expected a {what} that combines with those before it, got '{c_spelling(lx.cp.unit, t)}'")
    return int4(l.x, l.y, -1, l.w)
}

//! Specifier list `l` (its nodes, sets and first token) with keyword token `t` added; z -1 past the RD parser's error.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def c_lr_specs_word(var lx : CThinLexer; l : int4; t : int) : int4 {
    let k = lx.cp.unit.toks[t].kind
    var sets = l.x < 0 ? 0 : l.z
    if (k >= int(CTok.TYPEDEF) && k <= int(CTok.THREAD_LOCAL)) {
        let storage = thin_storage((sets >> 16) & ~C_SPEC_FACTS, k)
        return clash(lx, l, t, "storage class") if (storage < 0)
        sets |= storage << 16
    } elif ((SCAN_CLASS[k] & SCAN_TYPE_KEYWORD) != 0) {
        let set = thin_specifier(sets & 0xffff, k)
        return clash(lx, l, t, "type specifier") if (set < 0)
        sets |= set
    }
    let at = c_lr_append(lx.cp, l.xy, c_lr_node(lx.cp, CNode.SPEC_KEYWORD, t, k))
    return int4(at.x, at.y, sets, l.x < 0 ? t : l.w)
}

//! `c_lr_specs_word` for type specifier node `n`: a typedef name, a tag, `typeof` or `_Atomic(...)`.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def c_lr_specs_node(var lx : CThinLexer; l : int4; n : int) : int4 {
    let t = lx.cp.ast.nodes[n].tok
    let sets = l.x < 0 ? 0 : l.z
    return clash(lx, l, t, "type specifier") if (thin_specifier(sets & 0xffff, lx.cp.unit.toks[t].kind) < 0)
    let at = c_lr_append(lx.cp, l.xy, n)
    return int4(at.x, at.y, c_lr_spec_set(lx.cp, sets, n), l.x < 0 ? t : l.w)
}

//! False with the RD parser's refusal where the typedef name at token `t` is a 128-bit integer's.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def c_lr_typedef_specifier(var lx : CThinLexer; t : int) : bool {
    let sym = lx.cp.unit.toks[t].sym
    if (sym == lx.cp.int128_names.x || sym == lx.cp.int128_names.y) {
        c_thin_refuse(lx.cp, t, "the __int128 type")
    }
    return !lx.cp.failed
}

//! The open declaration's specifiers hold `typedef`.
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def c_lr_typedef_decl(lx : CThinLexer) : bool => (lx.decl_specs[length(lx.decl_specs) - 1] & DECL_TYPEDEF) != 0

//! The init-declarator of `d`, its name bound here, before the `,`, `=` or `;` after it is passed; -1 past clang's
//! redefinition error.
[arch(at="ARCHITECTURE_THIN.md#c-thin-scan"), unused_argument(asm_name)]
def c_lr_init_declarator(var lx : CThinLexer; d, asm_name : int) : int {
    let storage = lx.decl_specs[length(lx.decl_specs) - 1] >> DECL_STORAGE
    let facts = c_name_function(lx.cp.ast, d) >= 0 ? C_SPEC_FUNCTION : (storage & C_SPEC_FACTS) != 0 ? c_type_facts(lx.cp.ast, d, storage) : 0
    let cls = c_declaration_class(lx.cp, storage, facts)
    let binding = c_lr_typedef_decl(lx) ? CBinding.TYPEDEF : CBinding.ORDINARY
    let name = c_declarator_name(lx.cp.ast, d)
    let taken = c_redefinition(lx.cp, name, binding, false, cls)
    if (!empty(taken)) {
        c_lr_fail(lx.cp, c_declarator_name_tok(lx.cp.ast, d), taken)
        return -1
    } elif (facts == C_SPEC_FUNCTION) {
        c_declare_function(lx.cp, name, binding)
    } else {
        c_declare(lx.cp, name, binding, cls)
    }
    return c_lr_node(lx.cp, CNode.INIT_DECL, c_lr_start(lx.cp, d), 0, d)
}

//! The name token `t` of a declarator.
def c_thin_name(var cp : CParser; t : CLrToken) : int => c_lr_node(cp, CNode.D_NAME, t.index, 0, cp.unit.toks[t.index].sym)

//! The parameter of specifiers `s` and declarator `d` (-1: none), its name bound here, at its declarator's end.
[arch(at="ARCHITECTURE_THIN.md#c-thin-scan")]
def c_thin_param(var cp : CParser; s : int4; d : int) : int {
    var word = -1
    var at = s.x
    while (at >= 0) {
        let n & = unsafe(cp.ast.nodes[at])
        if (n.kind == CNode.SPEC_KEYWORD && n.op >= int(CTok.TYPEDEF) && n.op <= int(CTok.NORETURN) && n.op != int(CTok.REGISTER)) {
            word = c_parameter_word_with(cp, word, n.tok)
        }
        at = n.next
    }
    let name = c_declarator_name_tok(cp.ast, d)
    let taken = c_parameter_redefinition(cp, name)
    if (word >= 0) {
        c_lr_fail(cp, word, c_parameter_word_text(cp, word))
    } elif (!empty(taken)) {
        c_lr_fail(cp, name, taken)
    }
    c_declare(cp, c_declarator_name(cp.ast, d), CBinding.ORDINARY)
    if (!cp.failed) {
        c_lr_param_array_context(cp, d)
    }
    return c_lr_node(cp, CNode.PARAM, s.w, 0, s.x, d, -1)
}

//! Declaration `d` read after the `__extension__` token `e`: it starts there and is marked, a `_Static_assert` aside.
def c_thin_extended(var cp : CParser; e : CLrToken; d : int) : int {
    if (cp.ast.nodes[d].kind != CNode.STATIC_ASSERT) {
        cp.ast.nodes[d].tok = e.index
        cp.ast.nodes[d].op = 1
    }
    return d
}

//! The label, `case` or `default` node of `l`, whose `:` is token `l.y`, over statement `s`, -1 for none.
def c_thin_labelled(var cp : CParser; l : int2; s : int) : int {
    let kind = cp.ast.nodes[l.x].kind
    if (kind == CNode.LABEL) {
        cp.ast.nodes[l.x].b = s
    } elif (kind == CNode.CASE) {
        cp.ast.nodes[l.x].c = s
    } else {
        cp.ast.nodes[l.x].a = s
    }
    return c_lr_labelled(cp, l.x, CLrToken(index = l.y), s)
}

//! The label of name token `n` and its `:` `c`, refused, `levels` open for the expression the name could have started.
def c_thin_label(var lx : CThinLexer; n, c : CLrToken; levels : int) : int2 {
    c_thin_refuse(lx.cp, n.index, "a label")
    return int2(c_lr_leave(lx.cp, c_lr_node(lx.cp, CNode.LABEL, n.index, 0, lx.cp.unit.toks[n.index].sym), levels), c.index)
}

//! A block's level and scope at its `{`, token `t`, opened before the token after it is read: that token and the
//! statement scopes under the block.
[arch(at="ARCHITECTURE_THIN.md#c-thin-scan")]
def c_thin_block_open(var lx : CThinLexer; t : int) : int2 {
    let under = lx.statement_scopes
    lx.statement_scopes = 0
    c_thin_enter(lx, t)
    c_scope_open(lx.cp)
    return int2(t, under)
}

//! The block `o` opened (`c_thin_block_open`), `b` its first item and its `}`: its scope and level closed before the
//! token after it is read.
[arch(at="ARCHITECTURE_THIN.md#c-thin-scan")]
def c_thin_block(var lx : CThinLexer; o, b : int2) : int {
    c_scope_close(lx.cp)
    lx.statement_scopes = o.y
    return c_lr_leave(lx.cp, c_lr_ends(lx.cp, c_lr_node(lx.cp, CNode.COMPOUND, o.x, 0, b.x), b.y))
}

//! The scope of a `for`'s declaration, opened before a name of it binds.
[arch(at="ARCHITECTURE_THIN.md#c-thin-suspended")]
def c_thin_statement_open(var lx : CThinLexer) {
    c_scope_open(lx.cp)
    lx.statement_scopes++
}

//! `for` statement `n`, the scope of its declaration closed, suspended or not.
[arch(at="ARCHITECTURE_THIN.md#c-thin-suspended")]
def c_thin_statement_close(var lx : CThinLexer; n : int) : int {
    c_scope_close(lx.cp)
    lx.statement_scopes--
    lx.suspended = lx.suspended > 0 ? lx.statement_scopes : 0
    return n
}

//! The end of an `if`'s first branch, before the token after it is read: the statement scopes above the innermost
//! block's suspended.
[arch(at="ARCHITECTURE_THIN.md#c-thin-suspended")]
def c_thin_suspend(var lx : CThinLexer) {
    lx.suspended = lx.statement_scopes
}

//! An `else` read: the statement scopes its `if`'s branch suspended seen again before the next token is read.
[arch(at="ARCHITECTURE_THIN.md#c-thin-suspended")]
def c_thin_resume(var lx : CThinLexer) {
    lx.suspended = 0
}

//! A `do`'s body ended: refused where that left a statement scope around the loop suspended, which its condition reads in.
[arch(at="ARCHITECTURE_THIN.md#c-thin-suspended")]
def c_thin_do_tail(var lx : CThinLexer) {
    if (lx.suspended > 0) {
        c_thin_refuse(lx.cp, lx.tok.index, "a do body that ends in an if inside a for loop with a declaration")
    }
}

// false with clang's error where a parameter of definition declarator `f` holds a `[*]`
[arch(at="ARCHITECTURE_THIN.md#c-thin-repeats")]
def private thin_bound_params(var cp : CParser; f : int) : bool {
    var param = cp.ast.nodes[f].b
    while (param >= 0) {
        var star, first = -1
        var at = cp.ast.nodes[param].b
        while (at >= 0) {
            let n = cp.ast.nodes[at]
            let sized = n.kind == CNode.D_ARRAY
            star = star < 0 && sized && (n.op & 2) != 0 ? n.d : star
            first = n.kind == CNode.D_NAME ? n.tok : sized ? n.d : -1
            at = n.kind == CNode.D_NAME ? -1 : n.a
        }
        if (star >= 0) {
            c_lr_fail(cp, first < 0 ? star : first, "variable length array must be bound in function definition")
            return false
        }
        param = cp.ast.nodes[param].next
    }
    return true
}

//! The head of a function definition of specifiers `s` and init-declarator `id` at its body's `{` `l`, the body's scope
//! open with the parameters bound in it: the first specifier's node, `id`, the `{` and the definition's first token.
[arch(at="ARCHITECTURE_THIN.md#c-thin-scan")]
def c_thin_function(var lx : CThinLexer; s : int4; id : int; l : CLrToken) : int4 {
    let f = c_lr_typedef_decl(lx) ? -1 : c_name_function(lx.cp.ast, lx.cp.ast.nodes[id].a)
    c_thin_block_open(lx, l.index)
    if (f < 0) {
        c_lr_fail(lx.cp, l.index, "expected ';' after top level declarator, got '\{'")
    } elif (thin_bound_params(lx.cp, f)) {
        c_parameters_declare(lx.cp, f)
    }
    return int4(s.x, id, l.index, s.w)
}
