options gen2
options indenting = 4

module c_ir public

require strings
require daslib/strings_boost
require daslib/cmp
require daslib/fio
require math
require c_exprs public
require c_records public
require c_inits public
require c_consts public
require c_grammar
require ../converter/bit_units.das

//! A unit's C-IR from the parser's tree as Dumper A writes it (`ARCHITECTURE_TYPES.md`,
//! `ARCHITECTURE_EXPRS.md`): its declarations, the statements of its function bodies, their
//! expressions with every conversion, and the type table in the order Dumper A's walk interns it.

//! The producer Dumper C names in the C-IR it writes (`docs/c-ir-spec.md` section 1).
let C_IR_PRODUCER = "c2das-dumper-c 0.1"

let private FLOW_LABEL = 0 //!< a statement clang's flow graph enters at a switch label
let private FLOW_OTHER = 1 //!< a statement it enters at anything else
let private FLOW_PASSED = 2 //!< a statement it keeps nothing of

//! Open the builder over the dialect `target` with an empty unit; `library_dir` is the own libc
//! headers' folder (`c_types_open`), `program_dir` the program root ("": every other file is the
//! program's), each with `/` last.
def c_ir_open(var r : CIr; target : CirTarget; library_dir : string; program_dir : string = "") {
    c_types_open(r, target, library_dir)
    r.program_dir = program_dir
    r.in_program_of |> clear()
    r.external_names |> clear()
    r.tu.decls |> clear()
    r.ids |> clear()
    r.id_undo |> clear()
    r.id_marks |> clear()
    r.ret = -1
    r.fold = @@c_fold_node
    r.fold_type = @@c_fold_node_type
    r.tag_type = @@c_tag_type
    r.init_count = @@c_init_count
    r.compound_literal = @@placed_compound_literal
    r.constant_expr = @@c_constant_expr
    r.statement_value = @@statement_value
    r.expr_type = @@c_expr_type
    r.tu_prefix = ""
    r.linkage_names |> clear()
    r.file_scope_names |> clear()
    r.defined_names |> clear()
    r.overloadable_at |> clear()
    r.hoisted_names |> clear()
    r.fn_all_locals |> clear()
    r.fn_extern_names |> clear()
    r.fn_name = ""
    r.fn_def = -1
    r.fn_type = -1
}

// the place of token `tok` in the C-IR: where clang's expansion location puts it in the file as
// read, the outermost macro name's for a token an expansion made
[arch(at="ARCHITECTURE_NAMES.md#c-ir-places")]
def private loc_of(p : CParser; tok : int) : CirLoc {
    let t = p.unit.toks[tok]
    return CirLoc(file = c_file_name(p.unit, t.read_file), line = t.read_line, col = t.col)
}

// typed expression `x` interned and handed out, its NaN literals as `-(0.0 / 0.0)`
// (`c_nan_values_built`); null stays null
def private used(var r : CIr; var p : CParser; var x : CirExpr?) : CirExpr? {
    if (x != null && !c_tag_complete(r, p)) {
        delete_expr(x)
        return null
    }
    x = c_nan_values_built(r, x)
    c_exprs_use(r, x)
    return x
}

// the value of parser expression `n` read for its effect, or as a condition: a function, an array
// or an lvalue converted to a value (clang's ignored-value and condition conversions)
def private value_of(var r : CIr; var p : CParser; n : int) : CirExpr? {
    var x = c_expr(r, p, n)
    return x == null ? null : c_rvalue(r, x)
}

// `value_of` node `n` evaluated as a value, with the operands clang's code generation folds there
// folded (`c_fold_conditions`)
def private folded_value_of(var r : CIr; var p : CParser; n : int) : CirExpr? {
    var x = value_of(r, p, n)
    c_fold_conditions(r, x, false)
    return x
}

// whether expression node `n` is a character constant under parentheses, as Dumper A marks a
// `case` label's value
// whether the switch's controlling type is an unsigned one of 64 bits, whose case values compare unsigned
def private unsigned_switch(r : CIr) : bool => !r.pool[r.switch_t].is_signed && r.pool[r.switch_t].w >= 64

// whether `a` is below `b` as the switch's controlling type orders them
def private case_below(r : CIr; a, b : int64) : bool => unsigned_switch(r) ? uint64(a) < uint64(b) : a < b

// the token clang's duplicate case value error stands at when a value from `lo` to `hi`, converted
// to the switch's type, of the label whose value starts at token `tok` (`is_range` a GNU range's) is one
// an earlier label of the innermost switch took, -1 when none did: clang orders the labels by
// value and reports at the later of two singles, at the range of a single and a range, and at the
// higher-starting of two ranges
def private case_taken(r : CIr; lo, hi : int64; tok : int; is_range : bool) : int {
    for (k in keys(r.cases)) {
        return tok if (!case_below(r, k, lo) && !case_below(r, hi, k))
    }
    for (e in r.case_ranges) {
        if (!case_below(r, e.hi, lo) && !case_below(r, hi, e.lo)) {
            return is_range && !case_below(r, lo, e.lo) ? tok : e.tok
        }
    }
    return -1
}

// the GNU range label `n`, its first value `lo` folded, into `into` at `at`: both ends converted to
// the switch's type, as Dumper A writes them; an empty range labels nothing, a range that meets an
// earlier label is invalid C
def private case_range(var r : CIr; var p : CParser; n : CNodeRec; lo : int64; at : CirLoc; var into : array<CirStmt?>) : bool {
    var hi = 0l
    return false if (!c_case_value(r, p, n.b, n.tok, hi))
    let first = c_converted(r, r.switch_t, lo)
    let last = c_converted(r, r.switch_t, hi)
    return true if (case_below(r, last, first))
    let taken = case_taken(r, first, last, n.tok + 1, true)
    if (taken >= 0) {
        c_reject(r, p, taken, "a duplicate case value")
        return false
    }
    r.case_ranges |> push((lo = first, hi = last, tok = n.tok + 1))
    let is_char = is_char_constant(p, n.a) && is_char_constant(p, n.b)
    into |> push(new CirStmt(s = "case", v = first, is_char = is_char, is_range = true, hi = last, loc = at))
    return true
}

def private is_char_constant(p : CParser; n : int) : bool {
    let k = p.ast.nodes[n].kind
    return k == CNode.CHAR || (k == CNode.PAREN && is_char_constant(p, p.ast.nodes[n].a))
}

// the name a declarator declares, as text
def private name_of(var p : CParser; d : int) : string {
    let sym = c_declarator_name(p.ast, d)
    return sym < 0 ? "" : c_symbol_text(p.unit, sym)
}

// whether specifier list `specs` holds storage class `k`
def private has_storage(p : CParser; specs : int; k : CTok) : bool {
    var at = specs
    while (at >= 0) {
        return true if (p.ast.nodes[at].kind == CNode.SPEC_KEYWORD && p.ast.nodes[at].op == int(k))
        at = p.ast.nodes[at].next
    }
    return false
}

// the parameters of function declarator `f` as C-IR parameters, each its adjusted type interned
// again, as Dumper A reads each parameter's declaration after the function's type, and each in scope
// for the ones after it (C11 6.2.1p4); a definition's (`defines`) named as its locals are and bound in
// the open scope, its entry statements typed into `entry`
def private parameters(var r : CIr; var p : CParser; f : int; var into : array<CirParam>; var entry : array<CirExpr?>; defines : bool = false) : bool {
    return true if (p.ast.nodes[f].op == 2 || c_is_void_list(r, p, p.ast.nodes[f].b))
    c_ir_open(r) if (!defines)
    var ok = true
    var param = p.ast.nodes[f].b
    let marked <- c_pend(r, p, -1, param)
    while (ok && param >= 0) {
        ok = parameter(r, p, param, into, entry, defines)
        param = p.ast.nodes[param].next
    }
    c_unpend(r, marked)
    c_ir_close(r) if (!defines)
    return ok
}

// parameter `param` of `parameters` typed, pushed and bound; a definition's size expression typed
// before its own name binds
def private parameter(var r : CIr; var p : CParser; param : int; var into : array<CirParam>; var entry : array<CirExpr?>; defines : bool) : bool {
    let pn = p.ast.nodes[param]
    let pt = c_param_type(r, p, param)
    return false if (pt < 0)
    let pname = name_of(p, pn.b)
    var local = pname
    if (defines) {
        return false if (!entry_size(r, p, pn.b, entry))
        local = entry_safe_name(r, entry, local_name(r, pname))
    }
    into |> push(CirParam(name = local, t = c_types_use(r, pt)))
    let psym = c_declarator_name(p.ast, pn.b)
    return true if (psym < 0)
    var aligned_at = -1
    if (defines) {
        let base = c_specifier_type(r, p, pn.a)
        aligned_at = raised_alignment(r, p, pn.a, pn.c, pn.b, base, pt, name_tok(p, pn.b, pn.tok), true, true)
        return false if (aligned_at == -2)
    }
    c_ir_bind(r, psym, CId(t = pt, old_style = -1, name = local, automatic = true, aligned_at = aligned_at))
    return true
}

// the size expression of parameter declarator `d` that clang evaluates at the definition's entry,
// typed into `entry` when it has an effect; false with the error set for one the builder does not type
[arch(at="ARCHITECTURE_STATEMENTS.md#c-parameter-sizes")]
def private entry_size(var r : CIr; var p : CParser; d : int; var entry : array<CirExpr?>) : bool {
    let size = c_parameter_size(p, d)
    return true if (size < 0)
    var x = value_of(r, p, size)
    return false if (x == null)
    if (has_effect(r, x)) {
        entry |> push(x)
    } else {
        delete_expr(x)
    }
    return true
}

// whether size expression `x` has an effect: anything but a literal, a reference to a non-volatile
// object or an enumerator, a unary operator other than ++ and --, a binary one other than an
// assignment, ?:, a cast and a folded sizeof or _Alignof, over operands of the same
[arch(at="ARCHITECTURE_STATEMENTS.md#c-parameter-sizes")]
def private has_effect(r : CIr; x : CirExpr?) : bool {
    return false if (x == null)
    if (x.e == "int_lit" || x.e == "float_lit" || x.e == "enum_ref" || x.e == "sizeof_v" || x.e == "alignof_v") {
        return false
    } elif (x.e == "ref") {
        return x.vol || r.pool[x.t].k == "func"
    } elif (x.e == "un") {
        return x.vol || x.op == "preinc" || x.op == "predec" || x.op == "postinc" || x.op == "postdec" || has_effect(r, x.a)
    } elif (x.e == "bin" || x.e == "comma") {
        return has_effect(r, x.a) || has_effect(r, x.b)
    } elif (x.e == "cond") {
        return has_effect(r, x.c) || has_effect(r, x.a) || has_effect(r, x.b)
    } elif (x.e == "cast") {
        return has_effect(r, x.a)
    }
    return true
}

// the entry expressions `entry` interned as expression statements at the body's brace `brace` into
// `opened`, while `ok`; each expression is taken
def private entry_statements(var r : CIr; var p : CParser; ok : bool; var entry : array<CirExpr?>; brace : CirLoc; var opened : array<CirStmt?>) : bool {
    var fine = ok
    for (x in entry) {
        var e = fine ? used(r, p, x) : x
        fine = fine && e != null
        if (fine) {
            opened |> push(new CirStmt(s = "expr", loc = brace, e = e))
        } else {
            delete_expr(e)
        }
    }
    entry |> clear()
    return fine
}

// whether expression `x` holds a reference spelling `name`
def private refers_to(x : CirExpr?; name : string) : bool {
    return false if (x == null)
    return true if (x.e == "ref" && x.name == name || refers_to(x.a, name) || refers_to(x.b, name) || refers_to(x.c, name) || refers_to(x.fn, name))
    for (arg in x.args) {
        return true if (refers_to(arg, name))
    }
    return false
}

// parameter local name `local`, or a free one when an entry statement before it refers to a
// file-scope name it spells, which the parameter would shadow in the body the statement opens
[arch(at="ARCHITECTURE_STATEMENTS.md#c-parameter-sizes")]
def private entry_safe_name(var r : CIr; entry : array<CirExpr?>; local : string) : string {
    for (x in entry) {
        if (!empty(local) && refers_to(x, local)) {
            let name = free_fn_name(r, local)
            r.fn_all_locals |> insert(name)
            return name
        }
    }
    return local
}

// the identifier entry of function `sym` declared with pool type `t` by function declarator `f`
// (-1 for one declared through a typedef): a declaration with no prototype keeps the type and
// prototype of one before it, as clang's composite type does
def private function_id(r : CIr; p : CParser; sym, t, f : int) : CId {
    let proto = f < 0 || (p.ast.nodes[f].op != 2 && !(p.ast.nodes[f].op == 0 && p.ast.nodes[f].b < 0))
    let before = r.ids?[sym] ?? CId(t = -1, old_style = -1)
    if (!proto && before.t >= 0 && before.is_function) {
        return before
    }
    return CId(t = t, is_function = true, proto = proto, old_style = -1)
}

// a file-scope global `g`, merged into an earlier one of its name as Dumper A merges a tentative
// definition: the initializer and an `extern` declaration's completed type move to the earlier one
def private push_global(var r : CIr; var g : CirDecl?) {
    for (prev in r.tu.decls) {
        if (prev.k == "global" && prev.name == g.name && empty(prev.from_func)) {
            if (g.init != null && prev.init == null) {
                prev.init = g.init
                g.init = null
            }
            if (prev.is_extern && !g.is_extern) {
                prev.t = g.t
            }
            prev.is_extern = prev.is_extern && g.is_extern
            delete_decl(g)
            return
        }
    }
    r.tu.decls |> push(g)
}

// the token of the name declarator `d` declares, `fallback` for an abstract one: a declaration's
// place, as clang places it
def private name_tok(p : CParser; d, fallback : int) : int {
    var at = d
    while (at >= 0) {
        return p.ast.nodes[at].tok if (p.ast.nodes[at].kind == CNode.D_NAME)
        at = p.ast.nodes[at].a
    }
    return fallback
}

// `want` when no hoisted static, file-scope name of the unit or name of the function being read
// takes it, else `want` with the first free number appended
[arch(at="ARCHITECTURE_NAMES.md#c-names-locals")]
def private free_fn_name(r : CIr; want : string) : string {
    var name = want
    var n = 1
    while (key_exists(r.hoisted_names, name) || key_exists(r.file_scope_names, name) || key_exists(r.fn_all_locals, name)) {
        name = "{want}{n}"
        n++
    }
    return name
}

// the C-IR name of a parameter or local `c_name`: its own, or a free one when a block-scope
// `extern` or prototype of the function declares the name, whose references spell the
// program-wide name
[arch(at="ARCHITECTURE_NAMES.md#c-names-locals")]
def private local_name(var r : CIr; c_name : string) : string {
    return c_name if (!key_exists(r.fn_extern_names, c_name))
    let name = free_fn_name(r, c_name)
    r.fn_all_locals |> insert(name)
    return name
}

// the C-IR name of a declaration of `c_name` with linkage at token `tok`: `<stem>__<name>` with
// internal linkage, which a later declaration without `static` keeps (C11 6.2.2p4), else its own;
// "" with the error set where clang rejects the linkage (6.2.2p7): a `static` declaration after one
// with external linkage, or a `plain_object` (a file-scope object with no storage class) after a
// `static` one
[arch(at="ARCHITECTURE_NAMES.md#c-names-statics")]
def private linkage_name(var r : CIr; p : CParser; c_name : string; is_static, plain_object : bool; tok : int) : string {
    if (is_static && key_exists(r.external_names, c_name)) {
        c_reject(r, p, tok, "a static declaration of '{c_name}' after a non-static one")
        return ""
    } elif (plain_object && key_exists(r.linkage_names, c_name)) {
        c_reject(r, p, tok, "a non-static declaration of '{c_name}' after a static one")
        return ""
    }
    if (is_static) {
        r.linkage_names[c_name] = "{r.tu_prefix}__{c_name}"
    } elif (!key_exists(r.linkage_names, c_name)) {
        r.external_names |> insert(c_name)
    }
    return r.linkage_names?[c_name] ?? c_name
}

// the names the declarations of statement `s` and under it declare into `locals` (variables and a
// block prototype's parameters) and `externs` (block-scope `extern` declarations and prototypes)
def private collect_names(var p : CParser; s : int; var locals, externs : table<string>) {
    return if (s < 0)
    let n = p.ast.nodes[s]
    if (n.kind == CNode.DECL && !c_declares_typedef(p, n.a)) {
        let is_extern = has_storage(p, n.a, CTok.EXTERN)
        var id = n.b
        while (id >= 0) {
            let d = p.ast.nodes[id].a
            let name = name_of(p, d)
            let f = c_name_function(p.ast, d)
            if (f >= 0) {
                externs |> insert(name)
                var param = p.ast.nodes[f].op == 2 ? -1 : p.ast.nodes[f].b
                while (param >= 0) {
                    locals |> insert(name_of(p, p.ast.nodes[param].b))
                    param = p.ast.nodes[param].next
                }
            } else {
                locals |> insert(name)
                if (is_extern) {
                    externs |> insert(name)
                }
            }
            id = p.ast.nodes[id].next
        }
        return
    }
    if (n.kind == CNode.COMPOUND) {
        var item = n.a
        while (item >= 0) {
            collect_names(p, item, locals, externs)
            item = p.ast.nodes[item].next
        }
    } elif (n.kind == CNode.IF) {
        collect_names(p, n.b, locals, externs)
        collect_names(p, n.c, locals, externs)
    } elif (n.kind == CNode.SWITCH || n.kind == CNode.WHILE || n.kind == CNode.LABEL) {
        collect_names(p, n.b, locals, externs)
    } elif (n.kind == CNode.DO || n.kind == CNode.DEFAULT) {
        collect_names(p, n.a, locals, externs)
    } elif (n.kind == CNode.CASE) {
        collect_names(p, n.c, locals, externs)
    } elif (n.kind == CNode.FOR) {
        collect_names(p, n.a, locals, externs)
        collect_names(p, n.d, locals, externs)
    } elif (n.kind == CNode.EXPR_STMT && statement_block(p, n.a) >= 0) {
        collect_names(p, statement_block(p, n.a), locals, externs)
    }
}

// the first `overloadable` attribute of specifiers `specs` and of init-declarator `id`, kept for
// its name: the place a redeclaration of another type is refused, as clang takes it for an overload
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private note_overloadable(var r : CIr; p : CParser; specs, id : int) {
    let sym = c_declarator_name(p.ast, p.ast.nodes[id].a)
    return if (sym < 0 || key_exists(r.overloadable_at, sym))
    var first = -1
    c_each_declaration_attribute(p, specs, id) $(t) {
        let word = c_spelling(p.unit, t)
        if (first < 0 && (word == "overloadable" || word == "__overloadable__")) {
            first = t
        }
    }
    if (first >= 0) {
        r.overloadable_at[sym] = first
    }
}

// every name the unit declares at file scope, the own headers' included, and every name a
// block-scope `extern` or prototype declares anywhere: the names a hoisted static must not take
[arch(at="ARCHITECTURE_NAMES.md#c-names-locals")]
def private collect_file_scope_names(var r : CIr; var p : CParser; u : int) {
    var locals : table<string>
    var at = p.ast.nodes[u].a
    while (at >= 0) {
        let n = p.ast.nodes[at]
        if (n.kind == CNode.FUNC_DEF) {
            r.file_scope_names |> insert(name_of(p, p.ast.nodes[n.b].a))
            r.defined_names |> insert(name_of(p, p.ast.nodes[n.b].a))
            note_overloadable(r, p, n.a, n.b)
            collect_names(p, n.d, locals, r.file_scope_names)
        } elif (n.kind == CNode.DECL && !c_declares_typedef(p, n.a)) {
            let is_extern = has_storage(p, n.a, CTok.EXTERN)
            var id = n.b
            while (id >= 0) {
                r.file_scope_names |> insert(name_of(p, p.ast.nodes[id].a))
                note_overloadable(r, p, n.a, id)
                if (c_name_function(p.ast, p.ast.nodes[id].a) < 0 && (!is_extern || p.ast.nodes[id].b >= 0)) {
                    r.defined_names |> insert(name_of(p, p.ast.nodes[id].a))
                }
                id = p.ast.nodes[id].next
            }
        }
        at = n.next
    }
}

// function declaration `sym` of pool type `spelled` by function declarator `f` (-1 through a
// typedef) at token `tok`, `local` in a block: its composite with the declarations of the name
// before it (`c_linked`) bound in its scope, so a block prototype converts the calls there; its
// type, then its parameters, and its declaration, unless a block declaration of a name declared
// before, which adds nothing; a C library function's, not `static`, merged with the library's as
// clang merges it (`c_library_redeclared`), one in a block binding the library's unless it is
// refused as Dumper A refuses it
def private function_declaration(var r : CIr; var p : CParser; sym, spelled, f : int; local, is_static : bool; at : CirLoc; tok : int) : bool {
    if (local && is_static) {
        c_reject(r, p, tok, "a function declared in a block with static storage")
        return false
    }
    let lib = is_static ? -1 : c_library_function(r, p, sym)
    // clang and Dumper A place a library redeclaration at its name
    let lib_tok = name_tok(p, f, tok)
    if (lib >= 0 && local && !c_library_kept(r, spelled, lib, c_has_prototype(p, f))) {
        c_refuse(r, p, lib_tok, "'{c_symbol_text(p.unit, sym)}' redeclared in a block with another type than the C library's", " (C99 6.2.7; Dumper A does not lower it)")
        return false
    }
    return false if (lib >= 0 && !local && !c_library_redeclared(r, p, sym, spelled, lib, c_has_prototype(p, f), lib_tok))
    let t = c_linked(r, p, lib >= 0 && local ? lib : spelled, sym, f, tok)
    return false if (t < 0)
    let name = c_symbol_text(p.unit, sym)
    let linked = linkage_name(r, p, name, is_static, false, tok)
    return false if (empty(linked))
    var fid = function_id(r, p, sym, t, f)
    fid.name = linked
    c_ir_bind(r, sym, fid)
    // a block declaration of a C library function binds clang's implicit one, which writes no declaration
    return true if (local && (lib >= 0 || key_exists(r.declared, sym)))
    var cd = new CirDecl(k = "func", name = linked, c_name = name, t = c_types_use(r, t), is_static = key_exists(r.linkage_names, name), loc = at)
    r.declared[sym] = true
    var unused : array<CirExpr?>
    if (f >= 0 && !parameters(r, p, f, cd.params, unused)) {
        delete_decl(cd)
        return false
    }
    if (empty(cd.params) && !c_has_prototype(p, f)) {
        // a declaration with no prototype lists the composite type's parameters, unnamed, as
        // Dumper A reads them off clang's type
        cd.params |> reserve(length(r.pool[r.unqualified[t]].params))
        for (q in r.pool[r.unqualified[t]].params) {
            cd.params |> push(CirParam(name = "", t = c_types_use(r, q)))
        }
    }
    r.tu.decls |> push(cd)
    return true
}

// the pool type of object declarator `id` of pool type `t`: at file scope or `extern`, the
// composite with the declarations of its name before it, clang's error for a C library function's
// name it declares first unless `is_static` at file scope; a tentative definition's array of
// unknown size completed
def private object_type(var r : CIr; var p : CParser; t, id : int; local, is_static, is_extern : bool) : int {
    let sym = c_declarator_name(p.ast, p.ast.nodes[id].a)
    var typed = t
    if ((!local || is_extern) && !is_static && c_library_function(r, p, sym) >= 0) {
        // clang declares the library function itself before the unit's first declaration of it with linkage, a file-scope `static` one aside
        c_clang_error(r, c_where(p.unit, p.ast.nodes[id].tok), "redefinition of '{c_symbol_text(p.unit, sym)}' as different kind of symbol")
        return -1
    }
    if (!local || is_extern) {
        typed = c_linked(r, p, typed, sym, -1, p.ast.nodes[id].tok)
        return -1 if (typed < 0)
    }
    if (!local && !is_extern && p.ast.nodes[id].b < 0) {
        typed = c_tentative(r, p, typed, sym, id)
    }
    return typed
}

// whether `name`, declared as a function or an object of file scope, is `__builtin_constant_p`,
// which clang rejects; the error set at token `tok`
def private redeclares_constant_p(var r : CIr; p : CParser; name : string; tok : int) : bool {
    return false if (name != CONSTANT_P)
    c_reject(r, p, tok, "a declaration of `__builtin_constant_p` as a function or a file-scope object")
    return true
}

// a `_Static_assert` (C11 6.7.10): its condition folded, as clang checks it; Dumper A's walk adds
// nothing for it. A false one is invalid C; one the builder cannot fold yet is refused
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-constants")]
def private static_assertion(var r : CIr; var p : CParser; n : CNodeRec) : bool {
    var x = c_expr(r, p, n.a)
    return false if (x == null)
    var v = 0l
    let folded = c_fold(r, x, v)
    delete_expr(x)
    if (!folded) {
        c_refuse(r, p, n.tok, "a _Static_assert whose condition the builder cannot fold")
        return false
    } elif (v == 0l) {
        c_reject(r, p, n.tok, "a _Static_assert whose condition is 0")
        return false
    }
    return true
}

// typedef declaration `sym` (`name`, token `tok`) of pool type `t` at `at`: clang's error when its
// scope binds the name to another type; else the name bound in its scope, so a record its type reached
// first sees it, with what an `aligned` typedef makes of `t` (`aligns`), then its type, its entry by
// the name and its declaration
def private typedef_declaration(var r : CIr; var p : CParser; sym : int; name : string; t : int; aligns : int2; at : CirLoc; tok : int) : bool {
    return false if (!c_typedef_redefinition(r, p, sym, t, tok))
    c_types_bind(r, sym, t, aligns)
    return false if (!c_tag_complete(r, p))
    var td = CirType(k = "typedef", name = name, to = c_types_use(r, t))
    let entry = c_types_intern_typedef(r, td)
    r.tu.decls |> push(new CirDecl(k = "typedefdecl", name = name, c_name = name, t = entry, loc = at))
    return true
}

// the `dims` of declarator `d` of pool type `t` (`c_dims`), each enumerator's enum its table index
def private table_dims(var r : CIr; var p : CParser; d, t : int) : array<CirDim> {
    var dims <- c_dims(r, p, d, t)
    for (dim in dims) {
        if (!empty(dim.item)) {
            dim.enum_t = c_types_use(r, dim.enum_t)
        }
    }
    return <- dims
}

// variable `g`, declared by `sym`, where it goes: a file-scope one merged into an earlier of its
// name, a block's `static` hoisted with a `null` in its place, a block's `extern` declared at file
// scope once with a `null` in its place, any other local a `decl` statement into `into`
def private variable(var r : CIr; var g : CirDecl?; sym : int; global, is_static, is_extern, no_init : bool; var into : array<CirStmt?>) {
    let at = g.loc
    if (global) {
        g.is_extern = is_extern && no_init
        push_global(r, g)
    } elif (is_static) {
        g.is_static = true
        g.from_func = r.fn_name
        r.tu.decls |> push(g)
        into |> push(new CirStmt(s = "null", loc = at))
    } elif (is_extern) {
        if (!key_exists(r.declared, sym)) {
            // an undeclared name has no internal linkage: linkage_names holds declared names alone
            g.is_extern = true
            r.tu.decls |> push(g)
        } else {
            delete_decl(g)
        }
        into |> push(new CirStmt(s = "null", loc = at))
    } else {
        var st = new CirStmt(s = "decl", name = g.name, t = g.t, init = g.init, loc = at)
        st.dims <- g.dims
        g.init = null
        delete_decl(g)
        into |> push(st)
    }
}

// the struct, union and enum definitions among declaration `decl`'s specifiers, walked
// (`c_tag_definitions`), each named as `c_tag_names` named it, and an own header's record anchored
// at the declaration's place
def private declaration_tags(var r : CIr; var p : CParser; decl : int) : bool {
    let n = p.ast.nodes[decl]
    let first = n.b >= 0 ? p.ast.nodes[n.b].a : -1
    r.anchor_at = loc_of(p, first >= 0 ? name_tok(p, first, n.tok) : n.tok)
    return c_tag_definitions(r, p, n.a, false)
}

// the C-IR name of object `name` declared `global`ly or in a block at token `tok`: a file-scope or
// `extern` one's linkage name ("" with the error set where clang rejects it), a hoisted static's
// `<fn>_<name>` (recorded as hoisted), a local's own
def private object_name(var r : CIr; p : CParser; name : string; global, is_static, is_extern : bool; tok : int) : string {
    if (global || (is_extern && !is_static)) {
        return linkage_name(r, p, name, global && is_static, global && !is_static && !is_extern, tok)
    } elif (!is_static) {
        return local_name(r, name)
    }
    let hoisted = free_fn_name(r, "{r.fn_name}_{name}")
    r.hoisted_names |> insert(hoisted)
    return hoisted
}

// initializer node `init` (-1 for none) of object `sym` of pool type `t` into `value`, built with its
// types used: a static object's (`statics`; `global` at file scope) a constant clang takes, and
// what clang's code generation writes as a constant folded (`c_fold_constants`); false with the
// error set
def private object_initializer(var r : CIr; var p : CParser; init, t, sym : int; global, statics : bool; var value : CirExpr?&) : bool {
    return true if (init < 0)
    r.init_static = statics
    let site = c_size_site(r, statics ? CSizeSite.STATIC_INIT : CSizeSite.TAKES_VLA, p.ast.nodes[init].tok)
    var built = c_initializer(r, p, init, t)
    c_size_site_leave(r, site)
    r.init_static = false
    if (built != null && statics && !c_static_initializer(r, p, built, p.ast.nodes[init].tok, global)) {
        delete_expr(built)
        return false
    }
    var read_value = 0l
    r.folds_automatic = !statics
    let reads_fold = built != null && !statics && c_constant_automatic(r, t, built) && c_reads_fold(r, t, built, read_value)
    if (built != null && !reads_fold && (statics || c_constant_automatic(r, t, built))) {
        c_fold_constants(r, built)
    } elif (!statics) {
        // an array or record copied from a compound literal whose items all fold holds the fold
        var literal = c_aggregate_literal(r, t, built)
        if (literal != null && c_constant_automatic(r, t, literal.init)) {
            c_fold_constants(r, literal.init)
        }
    }
    r.folds_saturated = reads_fold
    c_fold_const_object(r, sym, t, built)
    r.folds_saturated = false
    r.folds_automatic = false
    if (!statics) {
        c_fold_conditions(r, built, false)
    }
    if (reads_fold && key_exists(r.ids, sym) && r.ids[sym].fold_at >= 0) {
        // the storage holds the initializer's run-time value, each direct read the fold
        r.read_folds[r.ids[sym].fold_at] = read_value
    }
    value = used(r, p, built)
    return value != null
}

// the operands of the unit's `__alignof__` and `_Alignof` expressions: the names, and whether any
// is another expression
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private collect_alignof_operands(var r : CIr; p : CParser) {
    for (node in p.ast.nodes) {
        continue if (node.kind != CNode.ALIGNOF_EXPR)
        var operand = node.a
        while (p.ast.nodes[operand].kind == CNode.PAREN) {
            operand = p.ast.nodes[operand].a
        }
        if (p.ast.nodes[operand].kind == CNode.IDENT) {
            r.alignof_read |> insert(p.ast.nodes[operand].a)
        } else {
            r.alignof_expression = true
        }
    }
}

// the names the unit's file-scope declarations carrying `weakref` declare (`r.aliased_names`), and
// per name one carrying `alias` declares the target its string names (`r.alias_targets`)
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private collect_aliases(var r : CIr; var p : CParser; u : int) {
    var at = p.ast.nodes[u].a
    while (at >= 0) {
        let node = p.ast.nodes[at]
        var id = node.kind == CNode.DECL || node.kind == CNode.FUNC_DEF ? node.b : -1
        while (id >= 0) {
            c_each_declaration_attribute(p, node.a, id) $(t) {
                let word = c_spelling(p.unit, t)
                let quoted = p.unit.toks[t + 1].kind == int(CTok.LPAREN) && p.unit.toks[t + 2].kind == int(CTok.STRING_LITERAL) ? c_spelling(p.unit, t + 2) : "\"\""
                if (word == "alias" || word == "__alias__") {
                    r.alias_targets[name_of(p, p.ast.nodes[id].a)] = slice(quoted, 1, length(quoted) - 1)
                } elif (word == "weakref" || word == "__weakref__") {
                    r.aliased_names |> insert(name_of(p, p.ast.nodes[id].a))
                }
            }
            id = node.kind == CNode.DECL ? p.ast.nodes[id].next : -1
        }
        at = node.next
    }
}

// false with the error set at the name of object init-declarator `id` when it carries an `aligned`
// attribute an `__alignof__` of the unit reads: of the name, or of an expression other than a name
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private alignment_unread(var r : CIr; var p : CParser; specs, id : int) : bool {
    var aligned = -1
    c_each_declaration_attribute(p, specs, id) $(t) {
        let word = c_spelling(p.unit, t)
        if (aligned < 0 && (word == "aligned" || word == "__aligned__")) {
            aligned = t
        }
    }
    let sym = c_declarator_name(p.ast, p.ast.nodes[id].a)
    return true if (aligned < 0 || !(r.alignof_expression || key_exists(r.alignof_read, sym)))
    c_refuse(r, p, name_tok(p, p.ast.nodes[id].a, p.ast.nodes[id].tok), "`{c_symbol_text(p.unit, sym)}`: the attribute '{c_spelling(p.unit, aligned)}' on a variable an alignment operator reads")
    return false
}

// the section a `#pragma clang section` of kind `kind` in force at token `tok` names, "" for none
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private pragma_section(p : CParser; kind : string; tok : int) : string {
    var name = ""
    for (e in p.unit.pp.clang_sections) {
        break if (tok < 0 || c_token_index(p.unit, e.emitted) > tok)
        if (e.kind == kind) {
            name = e.name
        }
    }
    return name
}

// whether static initializer `x` is all zero, as clang's code generation reads it: 1 for none or
// zero, 0 for a value or an address, -1 where the builder cannot tell
def private zero_initializer(x : CirExpr?) : int {
    return 1 if (x == null)
    if (x.e == "int_lit") {
        return c_int_lit_value(x.v) == 0l ? 1 : 0
    } elif (x.e == "un" && x.op == "addr") {
        return 0
    } elif (x.e == "cast") {
        return x.cast_kind == "ArrayToPointerDecay" || x.cast_kind == "FunctionToPointerDecay" ? 0 : zero_initializer(x.a)
    } elif (x.e == "init_list") {
        var all = 1
        for (item in x.init_items) {
            let z = zero_initializer(item.v)
            return 0 if (z == 0)
            all = z < 0 ? -1 : all
        }
        return all
    }
    return -1
}

// whether static initializer `x` holds an address, which a `const` object's relocation reads
def private holds_address(x : CirExpr?) : bool {
    return false if (x == null)
    return true if ((x.e == "un" && x.op == "addr") || (x.e == "cast" && (x.cast_kind == "ArrayToPointerDecay" || x.cast_kind == "FunctionToPointerDecay")))
    for (item in x.init_items) {
        return true if (holds_address(item.v))
    }
    return holds_address(x.a)
}

// false with the refusal set when a `#pragma clang section` places object `name` of static storage
// and pool type `t`, initialized by `init`, declared at name token `tok`, in a section the C runtime
// calls through: per kind the first tentative or real definition up to the real definition gives
// the section in force at its name, an `extern` declaration's or a later tentative's not reaching
// it, and an explicit `section` overrides them; the object's kind picks one by the latest
// definition - `rodata` or `relro` for a `const` one, by its relocation, `bss` for a zero one,
// `data` for another. A block's `static` is refused at once, a file-scope name noted for the
// unit's end at the declaration that gave the section
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private object_pragma_section(var r : CIr; p : CParser; name : string; tok, t : int; in_block, declaration_only : bool; init : CirExpr?) : bool {
    return true if (declaration_only || (!in_block && (key_exists(r.explicit_sections, name) || key_exists(r.pragma_defined, name))))
    let zero = zero_initializer(init)
    let constant = (r.quals[t] & C_CONST) != 0 || (r.pool[r.unqualified[t]].k == "array" && (r.quals[r.pool[r.unqualified[t]].elem] & C_CONST) != 0)
    var startup = ""
    var at = tok
    for (kind in ["bss", "data", "rodata", "relro"]) {
        let picked = constant ? kind == (holds_address(init) ? "relro" : "rodata") : kind == "bss" ? zero != 0 : kind == "data" && zero != 1
        let key = "{name}\n{kind}"
        let own = pragma_section(p, kind, tok)
        if (!in_block && !empty(own) && !key_exists(r.pragma_kinds, key)) {
            r.pragma_kinds[key] = (at = tok, section = own)
        }
        let given = in_block ? (at = tok, section = own) : r.pragma_kinds?[key] ?? (at = tok, section = "")
        if (picked && empty(startup) && c_startup_section_name(given.section, is_msvc(r.tu.target))) {
            startup = given.section
            at = given.at
        }
    }
    if (in_block && !empty(startup)) {
        c_refuse(r, p, tok, "`{name}`: the section '{startup}' a `#pragma clang section` gives it, which acts outside the C-IR,")
        return false
    }
    return true if (in_block)
    if (init != null) {
        r.pragma_defined |> insert(name)
    }
    r.startup_sections |> erase(name)
    if (!empty(startup)) {
        r.startup_sections[name] = at
        r.pragma_placed[at] = startup
    }
    return true
}

// object init-declarator `id` of specifiers `specs` (pool type `base`) and pool type `t`, declaring
// `sym` (`name`) in function `fn` ("" at file scope) at `at`, `after_definition` where a definition
// of the name came before: bound, its C-IR declaration built into `into`; false with the error set
def private object_declaration(var r : CIr; var p : CParser; specs, id, base, t, sym : int; name, fn : string; is_static, is_extern, after_definition : bool; at : CirLoc; var into : array<CirStmt?>) : bool {
    let d = p.ast.nodes[id].a
    let local = !empty(fn)
    let automatic = local && !is_static && !is_extern
    let aligned_at = (automatic || !after_definition) ? raised_alignment(r, p, specs, p.ast.nodes[id].d, d, base, t, name_tok(p, d, p.ast.nodes[id].tok), false, automatic) : -1
    return false if (aligned_at == -2)
    let ti = c_types_use(r, t)
    let global = empty(fn)
    let linked = object_name(r, p, name, global, is_static, is_extern, p.ast.nodes[id].tok)
    return false if (empty(linked))
    c_ir_bind(r, sym, CId(t = t, old_style = -1, name = linked, automatic = automatic, thread_local = has_storage(p, specs, CTok.THREAD_LOCAL), aligned_at = aligned_at))
    if (aligned_at >= 0 && !automatic && !key_exists(r.aligned_objects, linked)) {
        // an `aligned` on any declaration before the definition is the object's, read by the references to its C-IR name
        r.aligned_objects[linked] = aligned_at
    }
    let init = p.ast.nodes[id].b
    if (init < 0 && !automatic && c_const_object(r, t)) {
        // a redeclaration reads the value its definition's initializer gave
        get(r.linked_folds, linked) $(defined) {
            r.ids[sym].fold_at = defined.x
            r.ids[sym].init_at = defined.y
        }
    }
    var value : CirExpr? = null
    return false if (!object_initializer(r, p, init, t, sym, global, global || is_static, value))
    if (!static_object_sections(r, p, specs, name, name_tok(p, d, p.ast.nodes[id].tok), t, local, is_static, is_extern, init < 0, value)) {
        delete_expr(value)
        return false
    }
    var dims <- table_dims(r, p, d, t)
    var g = new CirDecl(k = "global", name = linked, c_name = name, t = ti, is_static = key_exists(r.linkage_names, name), init = value, loc = at)
    g.dims <- dims
    variable(r, g, sym, global, is_static, is_extern, init < 0, into)
    if (empty(fn) || is_extern) {
        r.declared[sym] = true
    }
    return true
}

// `object_pragma_section` for an object declared by specifiers `specs` of static storage - at file
// scope, `static` or `extern` - and no thread's own; true for any other
def private static_object_sections(var r : CIr; p : CParser; specs : int; name : string; tok, t : int; local, is_static, is_extern, no_initializer : bool; init : CirExpr?) : bool {
    return true if ((local && !is_static && !is_extern) || has_storage(p, specs, CTok.THREAD_LOCAL))
    return object_pragma_section(r, p, name, tok, t, local && is_static, is_extern && no_initializer, init)
}

// the token an object of pool type `t` is refused at once the unit takes its address, declared by
// specifiers `specs` of pool type `base`, attribute list `after` and declarator `d` named at `name`,
// when the larger of its own largest `aligned` and an `aligned` typedef's places it past what das
// places an `automatic` or static object at (`object_alignment_refusal`): at its own attribute
// where that one does and `at_attribute`, else at `name`; -1 for none, -2 with the error set
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private raised_alignment(var r : CIr; var p : CParser; specs, after, d, base, t, name : int; at_attribute, automatic : bool) : int {
    var own = 0
    var own_at = -1
    var failed = false
    c_each_attribute_of(p, specs, after, d) $(a) {
        let word = c_spelling(p.unit, a)
        if (!failed && (word == "aligned" || word == "__aligned__")) {
            let v = c_aligned_value(r, p, a)
            failed = v < 0
            if (v > own) {
                own = v
                own_at = a
            }
        }
    }
    return -2 if (failed)
    let natural = c_type_align(r, t)
    let spelled = c_typedef_alignment(r, p, specs, base, t, 0).x
    let what = object_alignment_refusal(c_spelling(p.unit, name), max(own, spelled), natural, automatic)
    return -1 if (empty(what))
    let at = !empty(object_alignment_refusal("", own, natural, automatic)) && at_attribute ? own_at : name
    r.aligned_names[at] = what
    return at
}

// `c_compound_literal` of node `n`, its refusal held where das places the literal short of its
// `aligned` typedef's alignment (`object_alignment_refusal`), given where its address escapes
// (`c_literal_escapes`): one outside every function is of static storage, any other one automatic
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private placed_compound_literal(var r : CIr; var p : CParser; n : int) : CirExpr? {
    var x = c_compound_literal(r, p, n)
    return x if (x == null)
    let required = c_written_alignment(r, p, x.t).x
    let what = object_alignment_refusal("", required, c_type_align(r, x.t), !empty(r.id_marks))
    r.literal_refusals |> erase(intptr(x))
    if (!empty(what)) {
        r.literal_refusals[intptr(x)] = (what = what, place = c_where(p.unit, p.ast.nodes[n].tok))
    }
    return x
}

// the name of the first `fallthrough` among attributes `at`, -1 for none
def private fallthrough_name(p : CParser; at : int) : int {
    var found = -1
    c_each_attribute(p, at) $(t) {
        let word = c_spelling(p.unit, t)
        if (found < 0 && (word == "fallthrough" || word == "__fallthrough__")) {
            found = t
        }
    }
    return found
}

// false with clang's error set when the attributes `at` of a null statement hold a `fallthrough`
// outside every switch
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def private fallthrough_placed(var r : CIr; p : CParser; at : int) : bool {
    let misplaced = r.switch_t < 0 ? fallthrough_name(p, at) : -1
    return true if (misplaced < 0)
    c_clang_error(r, c_where(p.unit, misplaced), "fallthrough annotation is outside switch statement")
    return false
}

// how statement `s` meets the flow that enters it in clang's flow graph: FLOW_LABEL at a switch
// label, FLOW_PASSED when the graph keeps nothing of it, FLOW_OTHER at anything else
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def private flow_entry(var p : CParser; s : int) : int {
    let n = p.ast.nodes[s]
    if (n.kind == CNode.CASE || n.kind == CNode.DEFAULT) {
        return FLOW_LABEL
    } elif (n.kind == CNode.COMPOUND) {
        return flow_of_sequence(p, n.a, FLOW_PASSED)
    } elif (n.kind == CNode.NULL_STMT) {
        return fallthrough_name(p, n.d) < 0 ? FLOW_PASSED : FLOW_OTHER
    } elif (n.kind == CNode.STATIC_ASSERT) {
        return FLOW_PASSED
    } elif (n.kind == CNode.DECL) {
        return FLOW_PASSED if (c_declares_typedef(p, n.a))
        var id = n.b
        while (id >= 0) {
            return FLOW_OTHER if (c_name_function(p.ast, p.ast.nodes[id].a) < 0)
            id = p.ast.nodes[id].next
        }
        return FLOW_PASSED
    }
    return FLOW_OTHER
}

// how the statements from `item` on meet the flow, `after` when the graph keeps none of them
def private flow_of_sequence(var p : CParser; item : int; after : int) : int {
    var at = item
    while (at >= 0) {
        let entry = flow_entry(p, at)
        return entry if (entry != FLOW_PASSED)
        at = p.ast.nodes[at].next
    }
    return after
}

// the first `fallthrough` statement under statement `s` whose successor in clang's flow is no switch
// label, -1 for none; `follow` is how the flow after `s` meets its next statement
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def private fallthrough_misplaced(var p : CParser; s : int; follow : int) : int {
    return -1 if (s < 0)
    let n = p.ast.nodes[s]
    if (n.kind == CNode.NULL_STMT) {
        return follow != FLOW_LABEL && fallthrough_name(p, n.d) >= 0 ? n.tok : -1
    } elif (n.kind == CNode.COMPOUND) {
        var item = n.a
        while (item >= 0) {
            let next = p.ast.nodes[item].next
            let found = fallthrough_misplaced(p, item, flow_of_sequence(p, next, follow))
            return found if (found >= 0)
            item = next
        }
        return -1
    } elif (n.kind == CNode.CASE) {
        return fallthrough_misplaced(p, n.c, follow)
    } elif (n.kind == CNode.DEFAULT || n.kind == CNode.DO) {
        return fallthrough_misplaced(p, n.a, n.kind == CNode.DO ? FLOW_OTHER : follow)
    } elif (n.kind == CNode.LABEL || n.kind == CNode.SWITCH) {
        return fallthrough_misplaced(p, n.b, follow)
    } elif (n.kind == CNode.WHILE) {
        return fallthrough_misplaced(p, n.b, FLOW_OTHER)
    } elif (n.kind == CNode.FOR) {
        return fallthrough_misplaced(p, n.d, FLOW_OTHER)
    } elif (n.kind == CNode.IF) {
        let found = fallthrough_misplaced(p, n.b, follow)
        return found >= 0 ? found : fallthrough_misplaced(p, n.c, follow)
    } elif (n.kind == CNode.EXPR_STMT) {
        return fallthrough_misplaced(p, statement_block(p, n.a), FLOW_OTHER)
    }
    return -1
}

// false with clang's error set at the first `fallthrough` statement of function body `body` that
// precedes no switch label
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def private fallthrough_precedes_label(var r : CIr; var p : CParser; body : int) : bool {
    let misplaced = fallthrough_misplaced(p, body, FLOW_OTHER)
    return true if (misplaced < 0)
    c_clang_error(r, c_where(p.unit, misplaced), "fallthrough annotation does not directly precede switch label")
    return false
}

// false with the error set at the name of the first init-declarator from `id` on whose declaration,
// with specifiers `specs` (the first one's only), holds a type-changing attribute: Dumper A refuses
// the type's spelling at the declared name
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private type_attributes_named(var r : CIr; var p : CParser; specs, id : int) : bool {
    var at = id
    while (at >= 0) {
        let node = p.ast.nodes[at]
        let t = c_type_attribute_at(p, at == id ? specs : -1, node.d, node.a)
        if (t.x >= 0) {
            let error = c_type_attribute_error(r, p, t, specs, node.a, c_name_function(p.ast, node.a) >= 0)
            if (error.at >= 0) {
                c_clang_error(r, c_where(p.unit, error.at), error.what)
                return false
            }
            // a `mode` is applied where the declaration is typed (`c_moded`)
            let other = c_type_attribute_at(p, at == id ? specs : -1, node.d, node.a, false)
            if (other.x >= 0) {
                c_refuse(r, p, name_tok(p, node.a, node.tok), "the attribute '{c_spelling(p.unit, other.x)}', which changes a type,")
                return false
            }
        }
        at = node.next
    }
    return true
}

// the kind of declaration an init-declarator of type `t` makes, which its attributes are judged at
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private declaration_site(r : CIr; t : int; typedef_decl, automatic : bool) : CAttrSite {
    if (typedef_decl) {
        return r.pool[t].k == "union" ? CAttrSite.UNION : CAttrSite.TYPEDEF
    }
    return r.pool[t].k == "func" ? CAttrSite.FUNCTION : automatic ? CAttrSite.AUTOMATIC : CAttrSite.STATIC_OBJECT
}

// whether the attributes of specifiers `specs` and of init-declarator `id`, after it and inside its
// declarator, are taken at `site` (in a block when `local`); false with the error set at the first one clang rejects or refused
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private judged(var r : CIr; var p : CParser; specs, id : int; site : CAttrSite; local : bool; t : int = -1; body : bool = false) : bool {
    let name = name_of(p, p.ast.nodes[id].a)
    let internal = has_storage(p, specs, CTok.STATIC) || key_exists(r.linkage_names, name)
    let decl = CAttrDecl(site = site, defined = key_exists(r.defined_names, name), internal = internal, local = local, thread_local = has_storage(p, specs, CTok.THREAD_LOCAL), name = name, t = t,
                         initialized = site == CAttrSite.STATIC_OBJECT && p.ast.nodes[id].b >= 0, body = body, at = name_tok(p, p.ast.nodes[id].a, p.ast.nodes[id].tok),
                         external = has_storage(p, specs, CTok.EXTERN))
    let dropped = !local && (site == CAttrSite.FUNCTION || site == CAttrSite.STATIC_OBJECT) && c_attribute_after_definition(r, name, "unavailable")
    return false if (!c_judged_attributes(r, p, specs, id, decl))
    if (site != CAttrSite.TYPEDEF && !dropped) {
        note_unavailable(r, p, specs, id, site == CAttrSite.AUTOMATIC || (local && has_storage(p, specs, CTok.STATIC)))
    }
    return true
}

// the `unavailable` of a declaration of specifiers `specs` and init-declarator `id` noted for its
// name, with clang's message: `: ` and its string's text, or "" for none; `in_block` for a block's
// automatic or `static` object, whose mark lasts for its function
[arch(at="ARCHITECTURE_TYPES.md#c-types-attribute-errors")]
def private note_unavailable(var r : CIr; var p : CParser; specs, id : int; in_block : bool) {
    var at = -1
    c_each_declaration_attribute(p, specs, id) $(t) {
        let word = c_spelling(p.unit, t)
        if (at < 0 && (word == "unavailable" || word == "__unavailable__")) {
            at = t
        }
    }
    return if (at < 0)
    var last = at + 1
    while (p.unit.toks[at + 1].kind == int(CTok.LPAREN) && p.unit.toks[last + 1].kind == int(CTok.STRING_LITERAL)) {
        last++
    }
    let text = build_string() $(var writer) {
        for (t in range(at + 2, last + 1)) {
            let lit = c_spelling(p.unit, t)
            writer |> write(replace(replace(slice(lit, 1, length(lit) - 1), "\\\"", "\""), "\\\\", "\\"))
        }
    }
    let message = last > at + 1 ? ": {text}" : ""
    let sym = c_declarator_name(p.ast, p.ast.nodes[id].a)
    if (in_block) {
        r.unavailable_locals[sym] = message
    } else {
        r.unavailable[sym] = message
    }
}

// declaration node `decl` in Dumper A's order, per init-declarator its type, then its
// initializer's or its parameters' types; `fn` the function holding a block declaration ("" at file
// scope), `into` the block's statements: a local its `decl`, a hoisted `static` and an `extern` a
// `null`, a block function declaration none
[arch(at="ARCHITECTURE_TYPES.md#c-types-order")]
def private declaration(var r : CIr; var p : CParser; decl : int; fn : string; var into : array<CirStmt?>) : bool {
    let n = p.ast.nodes[decl]
    return static_assertion(r, p, n) if (n.kind == CNode.STATIC_ASSERT)
    return true if (n.kind != CNode.DECL)
    let typedef_decl = c_declares_typedef(p, n.a)
    let is_static = has_storage(p, n.a, CTok.STATIC)
    let is_extern = has_storage(p, n.a, CTok.EXTERN)
    return false if (!declaration_tags(r, p, decl) || !type_attributes_named(r, p, n.a, n.b))
    if (n.b < 0) {
        return c_specifier_type(r, p, n.a) >= 0
    }
    // the specifiers name one type for every declarator, resolved before any of them binds a name
    let local = !empty(fn)
    let site_kind = !local ? typedef_decl ? CSizeSite.FILE_TYPEDEF : CSizeSite.FILE_SCOPE : is_extern ? CSizeSite.EXTERN_BLOCK : is_static ? CSizeSite.STATIC_BLOCK : CSizeSite.TAKES_VLA
    let first = p.ast.nodes[n.b].a
    r.mode_applied = true
    let base = c_declared_specifier_type(r, p, n.a, first, site_kind, name_tok(p, first, p.ast.nodes[n.b].tok))
    r.mode_applied = false
    return false if (base < 0)
    var next = n.b
    while (next >= 0) {
        let id = next
        next = p.ast.nodes[id].next
        let d = p.ast.nodes[id].a
        let sym = c_declarator_name(p.ast, d)
        let name = c_symbol_text(p.unit, sym)
        let f = c_name_function(p.ast, d)
        let at = loc_of(p, name_tok(p, d, p.ast.nodes[id].tok))
        return false if (!c_plain_attributes(r, p, p.ast.nodes[id].d, f < 0, true) || !no_asm_label(r, p, id))
        let init_node = p.ast.nodes[id].b
        // a block's automatic object or typedef takes a variable-length array where its size is no integer constant expression
        r.vla_sizes = !empty(fn) && !is_static && !is_extern
        let site = c_size_site(r, site_kind, name_tok(p, d, p.ast.nodes[id].tok))
        r.mode_applied = true
        let spelled = c_declarator_type(r, p, base, d, false, init_node)
        let declared = c_moded(r, p, n.a, p.ast.nodes[id].d, d, spelled)
        r.mode_applied = false
        c_size_site_leave(r, site)
        r.vla_sizes = false
        var t = c_sized_by_initializer(r, p, declared, d, init_node)
        let after_definition = !local && c_attribute_after_definition(r, name, "aligned")
        return false if (t < 0 || !judged(r, p, n.a, id, declaration_site(r, t, typedef_decl, local && !is_static && !is_extern), local, t))
        r.anchor_at = at
        if (typedef_decl) {
            // an `aligned` the builder refuses has set the unit's error, which ends it
            let own = c_typedef_aligned(r, p, n.a, p.ast.nodes[id].d)
            let name_at = name_tok(p, d, p.ast.nodes[id].tok)
            return false if (!typedef_declaration(r, p, sym, name, t, c_typedef_alignment(r, p, n.a, base, t, own), at, name_at))
            continue
        }
        return false if (!c_tag_complete(r, p))
        let declares_function = r.pool[t].k == "func"
        return false if ((declares_function || !local || is_extern) && redeclares_constant_p(r, p, name, name_tok(p, d, p.ast.nodes[id].tok)))
        if (declares_function) {
            return false if (!function_declaration(r, p, sym, t, f, local, is_static, at, p.ast.nodes[id].tok))
            continue
        }
        t = object_type(r, p, t, id, local, is_static, is_extern)
        return false if (t < 0 || !alignment_unread(r, p, n.a, id) || !object_declaration(r, p, n.a, id, base, t, sym, name, fn, is_static, is_extern, after_definition, at, into))
    }
    return true
}

// the `:` that ends label, `case` or `default` node `n`: the token after a name or `default`, after
// a case value the first `:` that closes no `?` (a constant expression holds no other `:`)
def private label_colon(p : CParser; n : CNodeRec) : int {
    var t = n.tok + 1
    var conds = 0
    while (n.kind == CNode.CASE) {
        let k = p.unit.toks[t].kind
        if (k == int(CTok.QUESTION)) {
            conds++
        } elif (k == int(CTok.COLON)) {
            break if (conds == 0)
            conds--
        }
        t++
    }
    return t
}

// the marker of `case` node `n` into `into`, a range's markers for a GNU range; false with the
// error set at a case outside a switch, a value no constant or one the switch has
def private case_marker(var r : CIr; var p : CParser; n : CNodeRec; at : CirLoc; var into : array<CirStmt?>) : bool {
    var v = 0l
    if (r.switch_t < 0) {
        c_reject(r, p, n.tok, "a case label outside a switch")
        return false
    }
    return false if (!c_case_value(r, p, n.a, n.tok, v))
    return case_range(r, p, n, v, at, into) if (n.b >= 0)
    // clang converts each value to the controlling type before it compares them; the C-IR
    // holds the value as Dumper A writes it (`c_case_value`)
    let converted = c_converted(r, r.switch_t, v)
    let taken = case_taken(r, converted, converted, n.tok + 1, false)
    if (taken >= 0) {
        c_reject(r, p, taken, "a duplicate case value")
        return false
    }
    r.cases[converted] = true
    into |> push(new CirStmt(s = "case", v = v, is_char = is_char_constant(p, n.a), loc = at))
    return true
}

// statement node `s` as C-IR statements into `into`, in Dumper A's order: a block's declarations
// as their statements, `case`, `default` and a label as a marker before the statement under them,
// every expression with its conversions; false with the error set at a statement not built yet
[arch(at="ARCHITECTURE_TYPES.md#c-types-order")]
def private statement(var r : CIr; var p : CParser; s : int; fn : string; var into : array<CirStmt?>) : bool {
    let n = p.ast.nodes[s]
    let at = loc_of(p, n.tok)
    r.anchor_at = at
    if (n.kind == CNode.DECL) {
        return declaration(r, p, s, fn, into)
    } elif (n.kind == CNode.STATIC_ASSERT) {
        return static_assertion(r, p, n)
    } elif (n.kind == CNode.LABEL || n.kind == CNode.CASE || n.kind == CNode.DEFAULT) {
        let markers = length(into)
        if (n.kind == CNode.LABEL) {
            let labelled = fallthrough_name(p, n.d)
            if (labelled >= 0) {
                c_clang_error(r, c_where(p.unit, labelled), "'fallthrough' attribute cannot be applied to a declaration")
                return false
            }
            into |> push(new CirStmt(s = "label", label_name = c_symbol_text(p.unit, n.a), loc = at))
        } elif (n.kind == CNode.DEFAULT) {
            into |> push(new CirStmt(s = "default", loc = at))
        } elif (!case_marker(r, p, n, at, into)) {
            return false
        }
        if (length(into) > markers) {
            c_macros_stmt(r, p, s, into[length(into) - 1])
        }
        let sub = n.kind == CNode.LABEL ? n.b : n.kind == CNode.DEFAULT ? n.a : n.c
        if (sub < 0) {
            // clang puts the missing statement at the label's `:`
            into |> push(new CirStmt(s = "null", loc = loc_of(p, label_colon(p, n))))
            return true
        }
        return statement(r, p, sub, fn, into)
    }
    if (n.kind == CNode.EXPR_STMT && statement_block(p, n.a) >= 0) {
        let built = statement(r, p, statement_block(p, n.a), fn, into)
        if (built) {
            into[length(into) - 1].loc = at
        }
        return built
    }
    var st = new CirStmt(loc = at)
    let hints = (n.kind == CNode.FOR || n.kind == CNode.WHILE || n.kind == CNode.DO) ? p.hinted_loops?[n.tok] ?? int2(-1, -1) : int2(-1, -1)
    if (hints.x >= 0 && !c_loop_hint_values(r, p, hints, false)) {
        delete_stmt(st)
        return false
    }
    var ok = n.kind == CNode.IF || n.kind == CNode.WHILE || n.kind == CNode.DO || n.kind == CNode.SWITCH || n.kind == CNode.FOR ? branch(r, p, n, fn, st) : simple(r, p, n, fn, st)
    ok = ok && (hints.x < 0 || c_loop_hint_values(r, p, hints, true))
    if (!ok) {
        delete_stmt(st)
        return false
    }
    c_macros_stmt(r, p, s, st)
    into |> push(st)
    return true
}

// whether asm statement `n` is a compiler barrier: an empty template, no output and no input,
// clobbers aside (the parser refuses `asm goto`)
[arch(at="ARCHITECTURE_STATEMENTS.md#c-statements")]
def private asm_barrier(p : CParser; n : CNodeRec) : bool {
    return false if (n.a < 0 || n.b >= 0 || n.c >= 0)
    let text = p.ast.nodes[n.a]
    for (t in range(text.a, text.a + text.b)) {
        return false if (p.unit.toks[t].len != 2)
    }
    return true
}

// the `;` that ends the attributed null statement whose attribute lists start at `at`
def private attributed_end(p : CParser; at : int) : int {
    var last = at
    while (p.ast.nodes[last].next >= 0) {
        last = p.ast.nodes[last].next
    }
    var t = p.ast.nodes[last].b
    while (t < p.last && p.unit.toks[t].kind != int(CTok.SEMI)) {
        t++
    }
    return t
}

// false with the refusal set at the asm label of init-declarator `id`, which renames the symbol
// and which Dumper A refuses (`ARCHITECTURE_SUBSET.md` section 130)
[arch(at="ARCHITECTURE_SUBSET.md#c-subset-attributes")]
def private no_asm_label(var r : CIr; p : CParser; id : int) : bool {
    return true if (p.ast.nodes[id].c < 0)
    c_refuse(r, p, p.ast.nodes[p.ast.nodes[id].c].tok, "an asm label", ", which renames the symbol")
    return false
}

// a statement with no statement under it, or a block, into `st`: its kind and expressions; an asm
// compiler barrier the empty statement, as Dumper A writes it
def private simple(var r : CIr; var p : CParser; n : CNodeRec; fn : string; var st : CirStmt?) : bool {
    var ok = true
    if (n.kind == CNode.COMPOUND) {
        st.s = "compound"
        c_types_scope_open(r)
        c_ir_open(r)
        let outer_fp = r.fp
        r.fp = c_fp_at(p, n.tok)
        var item = n.a
        while (ok && item >= 0) {
            ok = statement(r, p, item, fn, st.body)
            item = p.ast.nodes[item].next
        }
        r.fp = outer_fp
        c_ir_close(r)
        c_types_scope_close(r)
    } elif (n.kind == CNode.EXPR_STMT) {
        st.s = "expr"
        st.e = used(r, p, folded_value_of(r, p, n.a))
        ok = st.e != null
    } elif (n.kind == CNode.NULL_STMT || (n.kind == CNode.ASM && asm_barrier(p, n))) {
        st.s = "null"
        ok = n.kind != CNode.NULL_STMT || fallthrough_placed(r, p, n.d)
        if (n.kind == CNode.NULL_STMT && n.d >= 0) {
            // an attributed null statement (`__attribute__((fallthrough));`) stands at its `;`, as clang puts it
            st.loc = loc_of(p, attributed_end(p, n.d))
        }
    } elif (n.kind == CNode.GOTO) {
        st.s = "goto"
        st.label_name = c_symbol_text(p.unit, n.a)
    } elif (n.kind == CNode.CONTINUE || n.kind == CNode.BREAK) {
        st.s = n.kind == CNode.CONTINUE ? "continue" : "break"
    } elif (n.kind == CNode.RETURN) {
        st.s = "return"
        let void_fn = r.pool[r.ret].k == "void"
        if (n.a >= 0) {
            var e = c_expr(r, p, n.a)
            if (e != null && void_fn && r.pool[r.unqualified[e.t]].k != "void") {
                c_reject(r, p, n.tok, "a value returned from a void function")
                delete_expr(e)
                return false
            }
            e = e == null ? null : void_fn ? c_rvalue(r, e) : c_assigned(r, p, e, r.ret, p.ast.nodes[n.a].tok)
            c_fold_conditions(r, e, false)
            st.e = used(r, p, e)
            ok = st.e != null
        } elif (!void_fn) {
            c_reject(r, p, n.tok, "a return with no value from a function that returns one")
            ok = false
        }
    } else {
        // the one kind left, an asm that is no barrier
        c_refuse(r, p, n.tok, "an asm statement with template text or operands")
        ok = false
    }
    return ok
}

// an `if`, `while`, `do`, `switch` or `for` into `st`, its expressions where Dumper A dumps them
// among the statements under it
def private branch(var r : CIr; var p : CParser; n : CNodeRec; fn : string; var st : CirStmt?) : bool {
    var ok = true
    if (n.kind == CNode.IF) {
        st.s = "if"
        var c = value_of(r, p, n.a)
        var v = 0l
        if (c_condition_value(r, c, v) && !holds_label(p, v != 0l ? n.c : n.b, false)) {
            c_condition_folded(r, c, v)
        } else {
            c_fold_conditions(r, c, true)
        }
        st.cond = used(r, p, c)
        ok = st.cond != null && one(r, p, n.b, fn, st.then_s) && (n.c < 0 || one(r, p, n.c, fn, st.else_s))
    } elif (n.kind == CNode.WHILE) {
        st.s = "while"
        st.cond = used(r, p, folded_value_of(r, p, n.a))
        ok = st.cond != null && one(r, p, n.b, fn, st.body_s)
    } elif (n.kind == CNode.DO) {
        st.s = "do"
        ok = one(r, p, n.a, fn, st.body_s)
        st.cond = ok ? used(r, p, folded_value_of(r, p, n.b)) : null
        ok = ok && st.cond != null
    } elif (n.kind == CNode.SWITCH) {
        st.s = "switch"
        var c = c_expr(r, p, n.a)
        c = c == null ? null : c_promote(r, c)
        var v = 0l
        if (c_condition_value(r, c, v) && switch_cut(r, p, n.b, c.t, v)) {
            c_condition_folded(r, c, v)
        } else {
            c_fold_conditions(r, c, false)
        }
        let outer_t = r.switch_t
        r.switch_t = c == null ? -1 : c.t
        st.cond = c == null ? null : used(r, p, c)
        var outer <- r.cases
        var outer_ranges <- r.case_ranges
        ok = st.cond != null && one(r, p, n.b, fn, st.body_s)
        r.cases <- outer
        r.case_ranges <- outer_ranges
        r.switch_t = outer_t
    } else {
        st.s = "for"
        c_types_scope_open(r)
        c_ir_open(r)
        if (n.a >= 0 && p.ast.nodes[n.a].kind == CNode.DECL) {
            st.init_s = new CirStmt(s = "compound", loc = loc_of(p, p.ast.nodes[n.a].tok))
            ok = declaration(r, p, n.a, fn, st.init_s.body)
        } elif (n.a >= 0) {
            var e = used(r, p, folded_value_of(r, p, n.a))
            ok = e != null
            st.init_s = new CirStmt(s = "expr", e = e, loc = loc_of(p, p.ast.nodes[n.a].tok))
        }
        st.cond = ok && n.b >= 0 ? used(r, p, folded_value_of(r, p, n.b)) : null
        ok = ok && (n.b < 0 || st.cond != null)
        st.inc = ok && n.c >= 0 ? used(r, p, folded_value_of(r, p, n.c)) : null
        ok = ok && (n.c < 0 || st.inc != null) && one(r, p, n.d, fn, st.body_s)
        c_ir_close(r)
        c_types_scope_close(r)
    }
    return ok
}

// the compound statement of GNU statement expression `e` evaluated for its effect alone, through
// parentheses, `__extension__` and a cast to `void`, as Dumper A takes it for its block; -1 for any
// other expression
def private statement_block(var p : CParser; e : int) : int {
    let n = p.ast.nodes[e]
    if (n.kind == CNode.STMT_EXPR) {
        return n.a
    } elif (n.kind == CNode.PAREN || n.kind == CNode.EXTENSION) {
        return statement_block(p, n.a)
    } elif (n.kind == CNode.CAST && is_void_name(p, n.a)) {
        return statement_block(p, n.b)
    }
    return -1
}

// what `finds` looks for under a node: clang's code generation's checks of the same names
enum private Find {
    target  // a label, or a `case` or `default` label outside a `switch` under the node (`ContainsLabel`)
    exit    // a `break` outside a loop or `switch` the node is or holds (`containsBreak`)
    decl    // a declaration outside a block or a statement that opens one (`mightAddDeclToScope`)
    cases   // the `case` and `default` labels outside a `switch` under the node, gathered into `labels`
}

// whether node `n` or one under it is what `what` names; `in_switch` takes `case` and `default`
// labels as a nested `switch`'s; the walk goes through expressions too, statement expressions' blocks
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-condition-folds")]
def private finds(p : CParser; n : int; what : Find; in_switch : bool; var labels : array<int>) : bool {
    var todo : array<int2>
    todo |> push(int2(n, in_switch ? 1 : 0))
    while (!empty(todo)) {
        let top = todo[length(todo) - 1]
        todo |> pop()
        continue if (top.x < 0)
        let node & = unsafe(p.ast.nodes[top.x])
        let kind = node.kind
        let switch_label = top.y == 0 && (kind == CNode.CASE || kind == CNode.DEFAULT)
        let scope = kind == CNode.SWITCH || kind == CNode.WHILE || kind == CNode.DO || kind == CNode.FOR
        if (what == Find.target) {
            return true if (kind == CNode.LABEL || switch_label)
        } elif (what == Find.exit) {
            continue if (scope)
            return true if (kind == CNode.BREAK)
        } elif (what == Find.decl) {
            continue if (scope || kind == CNode.IF || kind == CNode.COMPOUND)
            return true if (kind == CNode.DECL || kind == CNode.STATIC_ASSERT)
        } elif (switch_label) {
            labels |> push(top.x)
        }
        let nested = kind == CNode.SWITCH ? 1 : top.y
        let roles = NODE_FORMS[int(kind)]._1
        for (f, child in range(1, 5), fixed_array(node.a, node.b, node.c, node.d)) {
            let role = character_at(roles, f)  // nolint:PERF002 - a five-character roles string
            var at = role == 'n' || role == 'l' ? child : -1
            while (at >= 0) {
                todo |> push(int2(at, nested))  // nolint:PERF006 - a work list, its size unknown before the walk
                at = role == 'l' ? p.ast.nodes[at].next : -1
            }
        }
    }
    return false
}

// whether node `n` or one under it holds a label, or unless `in_switch` a `case` or `default` label
// outside a `switch` under it: code clang's code generation keeps where it drops the statement
def private holds_label(p : CParser; n : int; in_switch : bool) : bool {
    var none : array<int>
    return finds(p, n, Find.target, in_switch, none)
}

// what clang's code generation makes of a statement collecting those a folded `switch` reaches
// (`CollectStatementsForCase`)
enum private SwitchCut {
    keeps           // it gives up: the `switch` computes at run time
    ends            // a skipped statement, or reached ones ending at the `switch`'s `break`
    falls_through   // reached statements that run on into the next
}

// whether clang's code generation cuts switch body `s` to the statements controlling value `v` of
// type `t` reaches (`FindCaseStatementsForValue`): no `case` label of `v` and no `default` and no
// label in the body, or the label it jumps to found by `cut_statement`
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-condition-folds")]
def private switch_cut(var r : CIr; var p : CParser; s : int; t : int; v : int64) : bool {
    var labels : array<int>
    finds(p, s, Find.cases, false, labels)
    sort(labels) <| cmp_by(p.ast.nodes[_].tok)
    let target = jump_of_value(r, p, labels, t, v)
    return !holds_label(p, s, true) if (target == -1)
    var found = false
    return target >= 0 && cut_statement(p, s, target, found) != SwitchCut.keeps && found
}

// the `case` or `default` node of switch labels `labels` (source order) clang's code generation
// jumps to for value `v` of type `t`, scanning them last first: -1 for none; -2 where it keeps the
// `switch` at run time on a GNU case range met before the `case` of `v`, or a label that does not fold
def private jump_of_value(var r : CIr; var p : CParser; labels : array<int>; t : int; v : int64) : int {
    let want = c_converted(r, t, v)
    var fallback = -1
    for (i in range(length(labels))) {
        let at = labels[length(labels) - 1 - i]
        let n = p.ast.nodes[at]
        if (n.kind == CNode.DEFAULT) {
            fallback = at
            continue
        }
        return -2 if (n.b >= 0)
        var x = c_expr(r, p, n.a)
        var own = 0l
        let folded = x != null && c_fold(r, x, own)
        delete_expr(x)
        return -2 if (!folded)
        return at if (c_converted(r, t, own) == want)
    }
    return fallback
}

// statement `s` as clang's code generation collects it for a folded `switch` jumping to label node
// `want`: until `want` is met (`found`) a statement is skipped, from it on reached up to a `break`
def private cut_statement(p : CParser; s : int; want : int; var found : bool&) : SwitchCut {
    if (s < 0) {
        return want >= 0 ? SwitchCut.ends : SwitchCut.falls_through
    }
    let n = p.ast.nodes[s]
    if (n.kind == CNode.CASE || n.kind == CNode.DEFAULT) {
        found ||= s == want
        return cut_statement(p, n.kind == CNode.CASE ? n.c : n.a, s == want ? -1 : want, found)
    } elif (n.kind == CNode.COMPOUND) {
        return cut_block(p, s, want, found)
    } elif (want >= 0) {
        return holds_label(p, s, true) ? SwitchCut.keeps : SwitchCut.ends
    } elif (n.kind == CNode.BREAK) {
        return SwitchCut.ends
    }
    var none : array<int>
    return finds(p, s, Find.exit, false, none) ? SwitchCut.keeps : SwitchCut.falls_through
}

// compound statement `s` by `cut_statement`: a declaration skipped before `want` gives up, so does a
// label after the `break`, and one falling out of a block it entered skipping, holding a declaration
def private cut_block(p : CParser; s : int; want : int; var found : bool&) : SwitchCut {
    let live_from_start = found
    var looking = want
    var skipped_decl = false
    var none : array<int>
    var item = p.ast.nodes[s].a
    while (looking >= 0 && item >= 0) {
        skipped_decl ||= finds(p, item, Find.decl, false, none)
        let cut = cut_statement(p, item, looking, found)
        item = p.ast.nodes[item].next
        return SwitchCut.keeps if (cut == SwitchCut.keeps || (found && skipped_decl))
        if (cut == SwitchCut.ends && found) {
            return labels_after(p, item) ? SwitchCut.keeps : SwitchCut.ends
        }
        looking = cut == SwitchCut.falls_through ? -1 : looking
    }
    return SwitchCut.ends if (looking >= 0)
    var decls = false
    while (item >= 0) {
        decls ||= finds(p, item, Find.decl, false, none)
        let cut = cut_statement(p, item, -1, found)
        item = p.ast.nodes[item].next
        return SwitchCut.keeps if (cut == SwitchCut.keeps)
        if (cut == SwitchCut.ends) {
            return labels_after(p, item) ? SwitchCut.keeps : SwitchCut.ends
        }
    }
    return decls && !live_from_start ? SwitchCut.keeps : SwitchCut.falls_through
}

// whether a statement of the list from `item` on holds a label, `case` and `default` labels aside
def private labels_after(p : CParser; item : int) : bool {
    var at = item
    while (at >= 0) {
        return true if (holds_label(p, at, true))
        at = p.ast.nodes[at].next
    }
    return false
}

// the compound statement `body` of a statement expression whose value is taken, built for the
// errors clang raises in it before the builder refuses the value
def private statement_value(var r : CIr; var p : CParser; body : int) : bool {
    var slot : CirStmt?
    return one(r, p, body, r.fn_name, slot)
}

// whether type-name node `t` is `void`: the keyword alone (qualifiers aside), no declarator
def private is_void_name(p : CParser; t : int) : bool {
    var found = false
    var at = p.ast.nodes[t].a
    while (at >= 0) {
        let n = p.ast.nodes[at]
        found ||= n.kind == CNode.SPEC_KEYWORD && n.op == int(CTok.VOID)
        return false if (n.kind != CNode.SPEC_KEYWORD || (n.op != int(CTok.VOID) && (n.op < int(CTok.CONST) || n.op > int(CTok.RESTRICT))))
        at = n.next
    }
    return found && p.ast.nodes[t].b < 0
}

// statement node `s` as one C-IR statement into `slot`: a run of markers or declarations becomes
// a compound statement holding them
def private one(var r : CIr; var p : CParser; s : int; fn : string; var slot : CirStmt?&) : bool {
    var body : array<CirStmt?>
    let ok = statement(r, p, s, fn, body)
    if (length(body) == 1) {
        slot = body[0]
        body |> clear()
    } elif (ok) {
        slot = new CirStmt(s = "compound", loc = loc_of(p, p.ast.nodes[s].tok))
        slot.body <- body
    }
    return ok
}

// the declaration in list `old` that has declarator `d`
def private declaration_of(p : CParser; old, d : int) : int {
    var at = old
    while (at >= 0) {
        var id = p.ast.nodes[at].b
        while (id >= 0) {
            return at if (p.ast.nodes[id].a == d)
            id = p.ast.nodes[id].next
        }
        at = p.ast.nodes[at].next
    }
    return -1
}

// the names definition `name` of function declarator `f`, body `body` and old-style parameter
// names `old_names` keeps while it is read (`ARCHITECTURE_NAMES.md` section 87)
[arch(at="ARCHITECTURE_NAMES.md#c-names-locals")]
def private function_names(var r : CIr; var p : CParser; name : string; f, body : int; old_names : array<string>) {
    r.fn_name = name
    r.fn_all_locals |> clear()
    r.fn_extern_names |> clear()
    for (pname in old_names) {
        r.fn_all_locals |> insert(pname)
    }
    // a `(void)` list's one parameter names "", which no name spells
    var param = p.ast.nodes[f].op == 2 ? -1 : p.ast.nodes[f].b
    while (param >= 0) {
        r.fn_all_locals |> insert(name_of(p, p.ast.nodes[param].b))
        param = p.ast.nodes[param].next
    }
    collect_names(p, body, r.fn_all_locals, r.fn_extern_names)
}

// function definition `def_node`: its type (an old-style one's parameters promoted, as clang types
// it), each parameter, then its body; the function's declaration after the statics its body hoists
// the parameters of old-style definition `n`'s function declarator `f`, each typed by its
// declaration list, into `typed` and `names`, the token each is refused at once the unit takes its
// address (`raised_alignment`, -1 for none) into `aligned`, and the promoted types its calls convert
// by into `r.old_style`; false with the error set for one the builder does not type
def private old_style_types(var r : CIr; var p : CParser; n : CNodeRec; f : int; var typed : array<int>; var names : array<string>; var aligned : array<int>) : bool {
    var count = 0
    var param = p.ast.nodes[f].b
    while (param >= 0) {
        names |> push(c_symbol_text(p.unit, p.ast.nodes[param].a))
        count++
        param = p.ast.nodes[param].next
    }
    typed |> resize(count)
    aligned |> resize(count)
    var ok = true
    in_old_style_order(r, p, n, f, p.ast.nodes[n.b].a) $(i, listed) {
        ok = ok && old_style_type(r, p, n, listed, typed[i], aligned[i])
    }
    return false if (!ok)
    r.old_style |> reserve(length(typed))
    for (pt in typed) {
        r.old_style |> push(c_promoted(r, pt))
    }
    return true
}

// identifier-list parameter `param` of old-style definition `n` typed by its declaration into `pt`,
// the token it is refused at once the unit takes its address into `aligned_at`, and bound for the
// declarations after it
def private old_style_type(var r : CIr; var p : CParser; n : CNodeRec; param : int; var pt : int&; var aligned_at : int&) : bool {
    let typing = p.ast.nodes[param].b
    let old = declaration_of(p, n.c, typing)
    var typed_by = p.ast.nodes[old].b
    while (typed_by >= 0 && p.ast.nodes[typed_by].a != typing) {
        typed_by = p.ast.nodes[typed_by].next
    }
    return false if (!c_plain_attributes(r, p, p.ast.nodes[typed_by].d, true, true))
    r.mode_applied = true
    let spelled = c_parameter_type(r, p, p.ast.nodes[old].a, typing)
    pt = c_moded(r, p, p.ast.nodes[old].a, p.ast.nodes[typed_by].d, typing, spelled)
    return false if (pt < 0)
    let specs = p.ast.nodes[old].a
    let base = c_specifier_type(r, p, specs)
    r.mode_applied = false
    aligned_at = raised_alignment(r, p, specs, p.ast.nodes[typed_by].d, typing, base, pt, name_tok(p, typing, p.ast.nodes[typed_by].tok), true, true)
    return false if (aligned_at == -2)
    c_ir_bind(r, p.ast.nodes[param].a, CId(t = pt, old_style = -1, name = c_symbol_text(p.unit, p.ast.nodes[param].a), automatic = true))
    return true
}

// the parameters `old_style_types` typed, named and placed into `params`, each bound in the open
// scope; their entry statements typed into `entry` in the identifier list's order, each size in the
// scope of the declarations before its own, as clang reads the declaration list
[arch(at="ARCHITECTURE_STATEMENTS.md#c-parameter-sizes")]
def private old_style_parameters(var r : CIr; var p : CParser; n : CNodeRec; f : int; var params : array<CirParam>; typed : array<int>; names : array<string>; aligned : array<int>; var entry : array<CirExpr?>) : bool {
    var locals <- [for (pname in names); local_name(r, pname)]
    var at_entry : array<array<CirExpr?>>
    at_entry |> resize(length(names))
    var ok = true
    var done : array<int>
    done |> reserve(length(names))
    in_old_style_order(r, p, n, f, -1) $(i, param) {
        ok = ok && entry_size(r, p, p.ast.nodes[param].b, at_entry[i])
        done |> push(i)
        for (j in done) {
            locals[i] = entry_safe_name(r, at_entry[j], locals[i])
        }
        c_ir_bind(r, p.ast.nodes[param].a, CId(t = typed[i], old_style = -1, name = locals[i], automatic = true))
    }
    for (i in range(length(names))) {
        entry |> push_from(at_entry[i])
        at_entry[i] |> clear()
    }
    params |> reserve(length(typed))
    for (pt, pname, local, aligned_at in typed, names, locals, aligned) {
        params |> push(CirParam(name = local, t = c_types_use(r, pt)))
        c_ir_bind(r, c_symbol(p.unit, pname), CId(t = pt, old_style = -1, name = local, automatic = true, aligned_at = aligned_at))
    }
    return ok
}

// `visit` each identifier-list position and parameter of old-style definition `n`'s function
// declarator `f` in the order its declaration list declares them, in a scope of its own with the
// parameter names, and the name declarator `pending` declares (-1 none), marked pending (`c_pend`)
def private in_old_style_order(var r : CIr; p : CParser; n : CNodeRec; f, pending : int; visit : block<(i, param : int) : void>) {
    let marked <- c_pend(r, p, pending, p.ast.nodes[f].b)
    c_ir_open(r)
    for (i in old_style_order(p, n, f)) {
        invoke(visit, i, old_style_param(p, f, i))
    }
    c_ir_close(r)
    c_unpend(r, marked)
}

// the identifier-list positions of old-style definition `n`'s function declarator `f` in the order
// its declaration list declares them
def private old_style_order(p : CParser; n : CNodeRec; f : int) : array<int> {
    var order : array<int>
    var at = n.c
    while (at >= 0) {
        var id = p.ast.nodes[at].b
        while (id >= 0) {
            var i = 0
            var param = p.ast.nodes[f].b
            while (param >= 0 && p.ast.nodes[param].b != p.ast.nodes[id].a) {
                param = p.ast.nodes[param].next
                i++
            }
            if (param >= 0) {
                order |> push(i)
            }
            id = p.ast.nodes[id].next
        }
        at = p.ast.nodes[at].next
    }
    return <- order
}

// the `i`th parameter node of function declarator `f`
def private old_style_param(p : CParser; f, i : int) : int {
    var param = p.ast.nodes[f].b
    for (_ in range(i)) {
        param = p.ast.nodes[param].next
    }
    return param
}

// the pool types the parameters of function declarator `f` are declared with, into `r.fn_params`
def private declared_parameters(var r : CIr; p : CParser; f : int) {
    r.fn_params |> clear()
    var param = p.ast.nodes[f].b
    while (param >= 0) {
        let sym = c_declarator_name(p.ast, p.ast.nodes[param].b)
        r.fn_params |> push(sym >= 0 ? (r.ids?[sym] ?? CId(t = -1, old_style = -1)).t : -1)
        param = p.ast.nodes[param].next
    }
}

// the entry statements `opened` put before the statements of `body`'s block where the body was
// built (`ok`), deleted where it was not
def private entry_spliced(ok : bool; var opened : array<CirStmt?>; var body : array<CirStmt?>) {
    if (ok && !empty(opened)) {
        opened |> push_from(body[0].body)
        body[0].body <- opened
    }
    for (st in opened) {
        delete_stmt(st)
    }
}

[arch(at="ARCHITECTURE_TYPES.md#c-types-order")]
def private definition(var r : CIr; var p : CParser; def_node : int) : bool {
    let n = p.ast.nodes[def_node]
    let d = p.ast.nodes[n.b].a
    let f = c_name_function(p.ast, d)
    let sym = c_declarator_name(p.ast, d)
    let name = c_symbol_text(p.unit, sym)
    let old_style = p.ast.nodes[f].op == 2
    return false if (!judged(r, p, n.a, n.b, CAttrSite.FUNCTION, false, -1, true) || !type_attributes_named(r, p, n.a, n.b) || redeclares_constant_p(r, p, name, name_tok(p, d, n.tok)))
    var typed : array<int>
    var names : array<string>
    var aligned : array<int>
    return false if (old_style && !old_style_types(r, p, n, f, typed, names, aligned))
    r.anchor_at = loc_of(p, name_tok(p, d, n.tok))
    return false if (!c_tag_definitions(r, p, n.a, false))
    let site = c_size_site(r, CSizeSite.FILE_SCOPE, name_tok(p, d, n.tok))
    let spelled = c_declarator_type(r, p, c_specifier_type(r, p, n.a), d, false)
    c_size_site_leave(r, site)
    r.old_style |> clear()
    return false if (!c_tag_complete(r, p))
    let t = spelled < 0 ? spelled : c_linked(r, p, spelled, sym, f, p.ast.nodes[n.b].tok)
    // a definition makes a library function's name the program's function: its calls from here on, its own body's included, take its result
    r.library_results |> erase(sym)
    let ti = c_types_use(r, t)
    let linked = ti < 0 ? "" : linkage_name(r, p, name, has_storage(p, n.a, CTok.STATIC), false, name_tok(p, d, n.tok))
    return false if (empty(linked))
    var cd = new CirDecl(k = "func", name = linked, c_name = name, t = ti, is_static = key_exists(r.linkage_names, name), loc = loc_of(p, name_tok(p, d, n.tok)))
    r.declared[sym] = true
    let text = pragma_section(p, "text", name_tok(p, d, n.tok))
    if (c_startup_section_name(text, is_msvc(r.tu.target)) && !key_exists(r.explicit_sections, name)) {
        // a function definition takes the text section of the pragma in force at its name, an explicit `section` overriding it
        r.startup_sections[name] = name_tok(p, d, n.tok)
        r.pragma_placed[name_tok(p, d, n.tok)] = text
    }
    if (old_style) {
        var none : array<int>
        c_ir_bind(r, sym, CId(t = c_function(r, r.pool[t].ret, none, false), is_function = true, old_style = t, name = linked))
    } else {
        var fid = function_id(r, p, sym, t, f)
        fid.name = linked
        c_ir_bind(r, sym, fid)
    }
    function_names(r, p, name, f, n.d, names)
    r.fn_def = def_node
    r.fn_type = t
    c_ir_open(r)
    c_types_scope_open(r)
    var ok = true
    var entry : array<CirExpr?>
    if (old_style) {
        ok = old_style_parameters(r, p, n, f, cd.params, typed, names, aligned, entry)
    } else {
        ok = parameters(r, p, f, cd.params, entry, true)
        declared_parameters(r, p, f)
    }
    r.ret = r.pool[t].ret
    r.fn_variadic = r.pool[r.unqualified[t]].variadic
    r.unavailable_locals |> clear()
    r.in_unavailable = key_exists(r.unavailable, sym)
    var opened : array<CirStmt?>
    ok = entry_statements(r, p, ok, entry, loc_of(p, p.ast.nodes[n.d].tok), opened)
    var body : array<CirStmt?>
    r.in_body = true
    r.fn_constrained = c_fn_constrained(p, p.ast.nodes[n.d])
    ok = ok && statement(r, p, n.d, name, body) && fallthrough_precedes_label(r, p, n.d)
    r.fn_constrained = false
    r.in_body = false
    entry_spliced(ok, opened, body)
    r.in_unavailable = false
    c_types_scope_close(r)
    c_ir_close(r)
    if (ok) {
        cd.body = body[0]
        r.tu.decls |> push(cd)
    } else {
        delete_decl(cd)
    }
    return ok
}

// whether external declaration `decl` stands in a file that is no file of the program, whose
// declarations are a library's: under the own libc headers' folder, or outside the program root,
// as Dumper A leaves them out
[arch(at="ARCHITECTURE_TYPES.md#c-types-library")]
def private in_library(var r : CIr; p : CParser; decl : int) : bool => !c_in_program(r, p.unit, p.unit.toks[p.ast.nodes[decl].tok].read_file)

// the error, at external declaration `decl`, of a C file outside the program root, whose
// definitions would stay external, as Dumper A gives it; false when there is none
def private outside_c_file(var r : CIr; p : CParser; decl : int) : bool {
    let name = c_file_name(p.unit, p.unit.toks[p.ast.nodes[decl].tok].read_file)
    return false if (empty(r.program_dir) || !ends_with(name, ".c"))
    r.err = "{c_where(p.unit, p.ast.nodes[decl].tok)}: {name} is a C file outside the program root {r.program_dir}: its definitions would stay external; the sidecar's `program_root` widens the root"
    return true
}

// the tags specifier list `specs` defines, whose definition the builder refused, each to the
// refusal, which a use in the unit reports
def private library_tags_untyped(var r : CIr; p : CParser; specs : int) {
    var at = specs
    while (at >= 0) {
        let n = p.ast.nodes[at]
        if ((n.kind == CNode.SPEC_RECORD || n.kind == CNode.SPEC_ENUM) && n.b == 1 && n.a >= 0 && !key_exists(r.tag_built, at)) {
            r.untyped_tags[n.a] = r.err
        }
        at = n.next
    }
}

// a library declaration, which adds no type and no declaration: its typedef names bound to their
// pool types, its functions and variables to theirs, each one the builder does not type to the
// refusal, which a use in the unit reports; its function names declared
[arch(at="ARCHITECTURE_TYPES.md#c-types-library")]
def private library_declaration(var r : CIr; var p : CParser; decl : int) {
    let n = p.ast.nodes[decl]
    let is_def = n.kind == CNode.FUNC_DEF
    return if (n.kind != CNode.DECL && !is_def)
    let typedef_decl = !is_def && c_declares_typedef(p, n.a)
    if (!c_tag_definitions(r, p, n.a, true)) {
        library_tags_untyped(r, p, n.a)
        r.err = ""
    }
    var id = n.b
    while (id >= 0) {
        let d = p.ast.nodes[id].a
        let sym = c_declarator_name(p.ast, d)
        let base = c_plain_attributes(r, p, p.ast.nodes[id].d) ? c_specifier_type(r, p, n.a) : -1
        let t = base >= 0 ? c_declarator_type(r, p, base, d, false) : -1
        let own = typedef_decl && t >= 0 ? c_typedef_aligned(r, p, n.a, p.ast.nodes[id].d) : 0
        if (t < 0 || own < 0) {
            if (typedef_decl) {
                r.untyped[sym] = r.err
            } else {
                r.ids |> erase(sym)
            }
            r.err = ""
        } elif (typedef_decl) {
            c_types_bind(r, sym, t, c_typedef_alignment(r, p, n.a, base, t, own))
        } elif (r.pool[t].k == "func") {
            r.declared[sym] = true
            r.library_functions[sym] = int2(decl, is_def ? n.b : id)
            var fid = function_id(r, p, sym, t, c_name_function(p.ast, d))
            fid.name = name_of(p, d)
            c_ir_bind(r, sym, fid)
        } else {
            r.declared[sym] = true
            c_ir_bind(r, sym, CId(t = t, old_style = -1, name = name_of(p, d)))
        }
        id = is_def ? -1 : p.ast.nodes[id].next
    }
}

//! The parser that reads a unit (`ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch`).
enum CParserKind {
    RD  //!< the recursive-descent parser, `c_unit`
    LR  //!< the LR grammar, `c_lr_unit`
}

//! The parser `C2DAS_PARSER` names - unset, empty or `rd` the recursive-descent parser, `lr` the LR
//! grammar - with "", or the RD parser with the error a value naming neither is.
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch")]
def c_parser_named() : tuple<parser : CParserKind; error : string> {
    let value = get_env_variable("C2DAS_PARSER")
    if (value == "lr") {
        return (parser = CParserKind.LR, error = "")
    }
    let named = empty(value) || value == "rd"
    return (parser = CParserKind.RD, error = named ? "" : "C2DAS_PARSER is '{value}': it names a parser, 'rd' (the default) or 'lr'")
}

//! The producer a C-IR built over a unit `parser` read names: `C_IR_PRODUCER`, with ` / lr` after it
//! for the LR grammar; `c_ir_unit_error` passes the parser that ran (`CParser.read_by_lr`).
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch")]
def c_ir_producer(parser : CParserKind) : string => parser == CParserKind.LR ? "{C_IR_PRODUCER} / lr" : C_IR_PRODUCER

//! The unit at `p`'s cursor read by `parser`: `c_unit` or `c_lr_unit` (`c_lr_unit_of`).
[arch(at="ARCHITECTURE_GRAMMAR_UNITS.md#c-parser-switch")]
def c_unit_by(var p : CParser; parser : CParserKind) : int => parser == CParserKind.LR ? c_lr_unit_of(p) : c_unit(p)

//! The unit's C-IR built over the parsed unit `u`, "" then, or its first error as clang's compile
//! raises it, `parser: ` or `builder: ` before it: after a parse error, or a read's error the parse
//! met, the builder's error of a construct complete before it (`c_parse_prefix`) when clang raises
//! that one, as clang's Sema checks each construct once it is read; else the parse's. `parser` read
//! the unit and reads the prefix.
[arch(at="ARCHITECTURE_COMPILE_DIAGS.md#c-first-error")]
def c_ir_unit_error(var r : CIr; var p : CParser; u : int; parser : CParserKind) : string {
    if (!p.failed) {
        let built = c_ir_unit(r, p, u)
        r.tu.producer = c_ir_producer(p.read_by_lr ? CParserKind.LR : CParserKind.RD)
        return built ? "" : "builder: {r.err}"
    }
    let prefix = c_parse_prefix(p, is_msvc(r.tu.target)) $(var q) => c_unit_by(q, parser)
    return prefix >= 0 && !c_ir_unit(r, p, prefix) && r.rejected ? "builder: {r.err}" : "parser: {p.err}"
}

// the earlier of tokens `a` and `b`, -1 for none
def private earliest(a, b : int) : int => a < 0 || (b >= 0 && b < a) ? b : a

// the first token under expression `x` a reference node refuses: the `alias` or `weakref` token of
// `linked` (per C-IR name an `alias` or `weakref` converts on) the node names, a parameter's or a
// block's automatic object's aside, and an object `CId.aligned_at` marks where `address` holds (its
// address taken: under `&`, an array's decay, and the base of a `.` member or an index whose address
// is taken); `at` when it comes first
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private first_reference(r : CIr; linked : table<string; int>; x : CirExpr?; at : int; address : bool = false) : int {
    return at if (x == null)
    var first = at
    if (x.e == "ref") {
        let aligned = (r.automatic_refs?[intptr(x)] ?? false) ? r.aligned_refs?[intptr(x)] ?? -1 : r.aligned_objects?[x.name] ?? -1
        first = earliest(first, (r.automatic_refs?[intptr(x)] ?? false) ? -1 : linked?[x.name] ?? -1)
        first = address ? earliest(first, aligned) : first
    }
    let taken = (x.e == "un" && x.op == "addr") || (x.e == "cast" && x.cast_kind == "ArrayToPointerDecay")
    let through = address && ((x.e == "member" && !x.arrow) || x.e == "index")
    first = first_reference(r, linked, x.a, first_reference(r, linked, x.b, first_reference(r, linked, x.c, first_reference(r, linked, x.fn, first))), taken)
    first = first_reference(r, linked, x.base, first_reference(r, linked, x.i, first_reference(r, linked, x.list, first_reference(r, linked, x.init, first))), through)
    for (arg in x.args) {
        first = first_reference(r, linked, arg, first)
    }
    for (item in x.init_items) {
        first = first_reference(r, linked, item.v, first)
    }
    return first
}

// `first_reference` over every expression of statement `s` and the statements under it
def private first_reference_in(r : CIr; linked : table<string; int>; s : CirStmt?; at : int) : int {
    return at if (s == null)
    var first = at
    first = first_reference(r, linked, s.init, first_reference(r, linked, s.e, first_reference(r, linked, s.cond, first_reference(r, linked, s.inc, first))))
    for (child in s.body) {
        first = first_reference_in(r, linked, child, first)
    }
    return first_reference_in(r, linked, s.then_s, first_reference_in(r, linked, s.else_s, first_reference_in(r, linked, s.body_s, first_reference_in(r, linked, s.init_s, first))))
}

// false with the refusal set at the first `alias` or `weakref` the unit converts on whose name a
// reference anywhere in the unit names, run or not, or that declares `main` with external linkage,
// the name the C runtime calls; at the `section`, or the name a `#pragma clang section` placed, of a
// name in a section the C runtime calls through that clang emits - an external or `used` one, a
// static a reference names; or at an object `CId.aligned_at` marks whose address a reference takes
// or that has external linkage
[arch(at="ARCHITECTURE_TYPES.md#c-types-attributes")]
def private references_unread(var r : CIr; p : CParser) : bool {
    return true if (empty(r.references) && empty(r.startup_sections) && empty(r.aligned_names))
    var linked <- {for (c_name, t in keys(r.references), values(r.references)); r.linkage_names?[c_name] ?? c_name => t}
    var at = key_exists(r.linkage_names, "main") ? -1 : r.references?["main"] ?? -1
    var callee = at >= 0 ? r.alias_targets?["main"] ?? "" : ""
    for (_ in range(length(r.alias_targets))) {
        // the C runtime calls every `alias` of the chain `main` names
        break if (!key_exists(r.references, callee))
        at = earliest(at, r.references?[callee] ?? -1)
        callee = r.alias_targets?[callee] ?? ""
    }
    for (c_name, t in keys(r.startup_sections), values(r.startup_sections)) {
        if (key_exists(r.linkage_names, c_name) && !key_exists(r.used_names, c_name)) {
            // clang emits no file-scope static that nothing names and no `used` marks
            linked[r.linkage_names?[c_name] ?? c_name] = t
        } else {
            at = earliest(at, t)
        }
    }
    for (d in r.tu.decls) {
        if (d.k == "global" && !d.is_static && key_exists(r.aligned_objects, d.name)) {
            // another unit of the program may take the address of an object of external linkage
            at = earliest(at, r.aligned_objects?[d.name] ?? -1)
        }
        at = first_reference(r, linked, d.init, at)
        at = first_reference_in(r, linked, d.body, at)
    }
    return true if (at < 0)
    if (key_exists(r.aligned_names, at)) {
        c_refuse(r, p, at, r.aligned_names?[at] ?? "")
    } elif (key_exists(r.pragma_placed, at)) {
        c_refuse(r, p, at, "`{c_spelling(p.unit, at)}`: the section '{r.pragma_placed?[at] ?? ""}' a `#pragma clang section` gives it, which acts outside the C-IR,")
    } else {
        c_refuse(r, p, at, "the attribute '{c_spelling(p.unit, at)}', which acts outside the C-IR,")
    }
    return false
}

//! The C-IR of unit node `u`, which `c_unit` built, into `r.tu`: its declarations, bodies and
//! expressions, and the type table in the order Dumper A's walk interns it; false with the error
//! set at the first construct not built yet. Under the msvc dialect `size_t`, which clang declares
//! there before the unit, is `unsigned long long`.
[arch(at="ARCHITECTURE_TYPES.md#c-types-order")]
def c_ir_unit(var r : CIr; var p : CParser; u : int) : bool {
    if (is_msvc(r.tu.target)) {
        c_types_bind(r, c_symbol(p.unit, "size_t"), c_builtin(r, "unsigned long long"))
    }
    let slash = max(rfind(c_file_name(p.unit, 0), "/"), rfind(c_file_name(p.unit, 0), "\\"))
    r.tu.cir = CIR_VERSION
    r.tu.producer = C_IR_PRODUCER
    r.tu.tu = slice(c_file_name(p.unit, 0), slash + 1)
    r.tu_prefix = ident_of(slice(r.tu.tu, 0, max(find(r.tu.tu, "."), 0)))
    collect_file_scope_names(r, p, u)
    c_macros_open(r, p)
    collect_alignof_operands(r, p)
    collect_aliases(r, p, u)
    c_tag_lookahead(r, p, u)
    c_tag_names(r, p, u)
    var none : array<CirStmt?>
    var at = p.ast.nodes[u].a
    r.unit_items = at
    while (empty(r.err) && at >= 0) {
        r.fp = c_fp_at(p, p.ast.nodes[at].tok)
        if (in_library(r, p, at)) {
            break if (outside_c_file(r, p, at))
            r.library_read = true
            library_declaration(r, p, at)
        } elif (p.ast.nodes[at].kind == CNode.FUNC_DEF) {
            definition(r, p, at)
        } else {
            declaration(r, p, at, "", none)
        }
        at = p.ast.nodes[at].next
    }
    c_macros_close(r, p)
    return empty(r.err) && references_unread(r, p)
}
