options gen2
options indenting = 4

module c_consts public

require math
require strings
require c_exprs public

//! The constant evaluator's forms beside `c_fold` (`ARCHITECTURE_CONSTS.md`): the `offsetof` node,
//! `_Alignof` and `__alignof__`, `__builtin_types_compatible_p` and `__builtin_constant_p` as
//! Dumper A writes them, a `case` value checked against Dumper C's own 64-bit fold, and the constant
//! check of a static object's initializer. What clang's answer is not certain for is refused.

// what clang's evaluator makes of an expression, as far as the builder can tell
enum private Fold {
    folds       // a value: an arithmetic constant, a null pointer or an integer cast to a pointer
    literal     // a pointer to a string literal's first character
    address     // the address of an object or a function, a constant with no integer value
    fails       // no value: a read of a variable, a call, an effect, a division by zero
    unsure      // a form the builder cannot answer for
}

def private unq(r : CIr; t : int) : int => r.unqualified[t]

def private kind_of(r : CIr; t : int) : string => r.pool[r.unqualified[t]].k

def private is_int(r : CIr; t : int) : bool => kind_of(r, t) == "int" || kind_of(r, t) == "enum"

def private is_float(r : CIr; t : int) : bool => kind_of(r, t) == "float"

def private is_bool(r : CIr; t : int) : bool => kind_of(r, t) == "int" && r.pool[r.unqualified[t]].spell == "_Bool"

def private is_ptr(r : CIr; t : int) : bool => kind_of(r, t) == "ptr"

// whether an object of pool type `t` is const-qualified: its own qualifiers, or an array's element's
def private is_const(r : CIr; t : int) : bool {
    return true if ((r.quals[t] & C_CONST) != 0)
    let u = r.unqualified[t]
    return r.pool[u].k == "array" && is_const(r, r.pool[u].elem)
}


//! The C-IR of an `offsetof`, `_Alignof`, `__alignof__` or `__builtin_types_compatible_p` node, or
//! of a `__builtin_constant_p` call, at parser node `n`; null with the error set.
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-forms")]
def c_constant_expr(var r : CIr; var p : CParser; n : int) : CirExpr? {
    let node = p.ast.nodes[n]
    if (node.kind == CNode.OFFSETOF) {
        return offsetof_node(r, p, node)
    } elif (node.kind == CNode.TYPES_COMPATIBLE) {
        return types_compatible_node(r, p, node)
    } elif (node.kind == CNode.ALIGNOF_TYPE || node.kind == CNode.ALIGNOF_EXPR) {
        return alignof_node(r, p, node)
    }
    return constant_p_node(r, p, node)
}

// `offsetof(T, m)` of node `node`: Dumper A's node, the record and the index of its direct field,
// the byte offset kept for the evaluator until `c_exprs_use`; a member path (`a.b`, `a[i]`, a
// member an anonymous member holds) is the `size_t` literal of clang's offset, as Dumper A writes it
def private offsetof_node(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    let of_t = c_type_name_type(r, p, node.a)
    return null if (of_t < 0 || !c_tag_complete(r, p))
    let rec = unq(r, of_t)
    if (!key_exists(r.layouts, rec)) {
        c_reject(r, p, node.tok, "an offsetof of other than a complete struct or union")
        return null
    } elif (c_defined_later(r, rec, node.tok)) {
        c_reject(r, p, node.tok, "an offsetof of a struct or union defined only after it")
        return null
    }
    let desig = p.ast.nodes[node.b]
    let name = c_symbol_text(p.unit, desig.a)
    let path <- c_member_path(r, rec, name)
    if (empty(path)) {
        no_member(r, p, rec, name, node.tok)
        return null
    } elif (length(path) > 1 || desig.next >= 0) {
        return offsetof_path(r, p, rec, node.b, node.tok)
    } elif (r.pool[rec].fields[path[0]].is_bitfield) {
        c_clang_error(r, c_where(p.unit, desig.tok), "cannot compute offset of bit-field '{name}'")
        return null
    }
    return new CirExpr(e = "offsetof", t = c_size_t(r), of_t = rec, field = path[0], trait_v = uint64(field_bytes(r, rec, path[0])))
}

// the byte offset of field `idx` of laid-out pool record `rec`
def private field_bytes(r : CIr; rec, idx : int) : int64 {
    var bits = 0l
    get(r.layouts, rec) $(l) {
        bits = l.offsets[idx]
    }
    return bits / 8l
}

// the `size_t` literal of the offset member path `d` (the designator list's first node) of the
// `offsetof` at token `tok` names in pool record `rec`, each member through the anonymous members
// that make it visible, each index an integer constant expression; where clang rejects a step, its
// error in its words at its place: a member the record lacks at the builtin, an index of other than
// an array at the `]`, any other at the member's name; an index that is no integer constant
// expression refused at the builtin, where Dumper A refuses it
def private offsetof_path(var r : CIr; var p : CParser; rec, d, tok : int) : CirExpr? {
    var bytes = 0l
    var cur = rec
    var at = d
    while (at >= 0) {
        let dn = p.ast.nodes[at]
        if (dn.kind == CNode.DESIG_FIELD) {
            // a later member's name stands past its `.`
            let place = c_where(p.unit, at == d ? dn.tok : dn.tok + 1)
            let name = c_symbol_text(p.unit, dn.a)
            let k = r.pool[cur].k
            if (k != "struct" && k != "union") {
                c_clang_error(r, place, "offsetof requires struct, union, or class type, '{diag_type(r, cur)}' invalid")
                return null
            }
            var inscope path <- c_member_path(r, cur, name)
            if (empty(path)) {
                no_member(r, p, cur, name, tok)
                return null
            }
            for (idx in path) {
                if (r.pool[cur].fields[idx].is_bitfield) {
                    c_clang_error(r, place, "cannot compute offset of bit-field '{name}'")
                    return null
                }
                bytes += field_bytes(r, cur, idx)
                cur = unq(r, r.pool[cur].fields[idx].t)
            }
        } else {
            if (r.pool[cur].k != "array") {
                c_clang_error(r, c_where(p.unit, closing_bracket(p, dn.tok)), "offsetof requires array type, '{diag_type(r, cur)}' invalid")
                return null
            }
            var v = 0l
            var index_t = -1
            var what, why : string
            if (!folded_index(r, p, dn.a, v, index_t, what, why)) {
                if (empty(r.err)) {
                    c_refuse(r, p, tok, "an offsetof of a member path whose index {what}", why)
                }
                return null
            }
            let elem = r.pool[cur].elem
            bytes += sign_extended(r, v, index_t) * c_size_of(r, elem)
            cur = unq(r, elem)
        }
        at = dn.next
    }
    let t = c_size_t(r)
    return new CirExpr(e = "int_lit", t = t, v = int_lit_text(bytes, r.pool[t].w, false))
}

// the value of `offsetof` index node `n` into `v` and its pool type into `t`, folded as clang's
// evaluator folds the whole `offsetof` (`clang_Cursor_Evaluate`): a `const` integer object with a
// constant initializer read as its value; an index it does not fold names what stops it in `what`
// and the refusal's reason in `why`: a comma (queue row 298) before a `const` object's read (queue
// row 300) before a run-time read, which Dumper A refuses too
def private folded_index(var r : CIr; var p : CParser; n : int; var v : int64&; var t : int&; var what, why : string&) : bool {
    let folds_consts = r.folds_consts
    r.folds_consts = true
    var x = c_expr(r, p, n)
    let folded = x != null && c_fold(r, x, v)
    t = x != null ? r.unqualified[x.t] : -1
    if (folded || x == null) {
        pass
    } elif (holds(x) $(y) => y.e == "comma") {
        what = "holds a comma operator the builder does not fold"
        why = " (queue row 298)"
    } elif (holds(x) $(y) => y.e == "ref" && (r.quals[y.t] & C_CONST) != 0) {
        what = "reads a `const` object whose value the builder does not fold"
        why = " (queue row 300)"
    } else {
        what = "clang's evaluator does not fold (a run-time offset)"
        why = ", which Dumper A does not lower"
    }
    delete_expr(x)
    r.folds_consts = folds_consts
    return folded
}

// whether C-IR `x` or an operand under it is a node `found` takes
def private holds(x : CirExpr?; found : block<(y : CirExpr?) : bool>) : bool {
    return false if (x == null)
    return invoke(found, x) || holds(x.a, found) || holds(x.b, found) || holds(x.c, found)
}

// clang's error that pool record `rec` has no member `name`, at the builtin's token `tok`: a record
// with no name spelled as clang spells it, `struct (unnamed at <file>:<line>:<col>)`, the place of its
// keyword its record declaration keeps; one with no such declaration refused, its place unknown
def private no_member(var r : CIr; p : CParser; rec : int; name : string; tok : int) {
    let k = r.pool[rec].k
    var shown = r.pool[rec].name
    if (empty(shown)) {
        let idx = r.used[rec]
        let decl = idx < 0 ? -1 : find_index_if(r.tu.decls) $(d) => d.k == "record" && d.t == idx
        if (decl < 0) {
            c_refuse(r, p, tok, "a member '{name}' an unnamed {k} lacks, named in an offsetof,", " (clang's error names the record's place, which the builder does not keep for it)")
            return
        }
        let at = r.tu.decls[decl].loc
        shown = "{k} (unnamed at {at.file}:{at.line}:{at.col})"
    }
    c_clang_error(r, c_where(p.unit, tok), "no member named '{name}' in '{shown}'")
}

// index value `v` of pool type `t` sign-extended from the type's width, as clang's evaluator
// reads an `offsetof` index (`getSExtValue`): an unsigned index with its top bit set is negative,
// a `_Bool` one 1 bit wide
def private sign_extended(r : CIr; v : int64; t : int) : int64 {
    let w = is_bool(r, t) ? 1l : c_size_of(r, t) * 8l
    return v if (w >= 64l)
    let low = v & ((1l << w) - 1l)
    return (low >> (w - 1l)) != 0l ? low - (1l << w) : low
}

// pool type `t` as clang's diagnostics print it, a struct or a union by its tag
def private diag_type(r : CIr; t : int) : string {
    let k = r.pool[t].k
    return "{k} {r.pool[t].name}" if (k == "struct" || k == "union")
    return type_text(r, t)
}

// the token of the `]` closing the `[` at token `open`
def private closing_bracket(p : CParser; open : int) : int {
    var depth = 0
    var at = open
    while (at < length(p.unit.toks)) {
        let k = p.unit.toks[at].kind
        if (k == int(CTok.LBRACKET)) {
            depth++
        } elif (k == int(CTok.RBRACKET)) {
            depth--
            return at if (depth == 0)
        }
        at++
    }
    return open
}

// `__builtin_types_compatible_p(T, U)` of node `node`: the `int` literal of clang's answer, the
// two types compatible once their own qualifiers are dropped, an array's element's at every level
// too (clang's getUnqualifiedArrayType: GCC ignores cv-qualifiers on arrays); the operands add no
// table entry
def private types_compatible_node(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    let a = c_type_name_type(r, p, node.a)
    let b = a < 0 ? -1 : c_type_name_type(r, p, node.b)
    return null if (b < 0)
    if (holds_unprototyped(r, a) || holds_unprototyped(r, b)) {
        c_refuse(r, p, node.tok, "a type trait over a function type with no parameter", " (whether it has a prototype is not in its type)")
        return null
    }
    let ua = array_unqualified(r, a)
    let ub = array_unqualified(r, b)
    let same = c_composite(r, ua, ub) >= 0
    return new CirExpr(e = "int_lit", t = c_builtin(r, "int"), v = same ? "1" : "0")
}

// pool type `t` without its own qualifiers, an array's element without its own at every level
def private array_unqualified(var r : CIr; t : int) : int {
    let u = unq(r, t)
    return u if (r.pool[u].k != "array")
    let count = r.pool[u].count
    return c_array(r, array_unqualified(r, r.pool[u].elem), count)
}

// whether pool type `t` holds a function type with no parameter, through pointers, arrays and
// functions' parts: the pool keeps `()` and `(void)` as one type
def private holds_unprototyped(r : CIr; t : int) : bool {
    let u = unq(r, t)
    let k = r.pool[u].k
    if (k == "ptr") {
        return holds_unprototyped(r, r.pool[u].to)
    } elif (k == "array") {
        return holds_unprototyped(r, r.pool[u].elem)
    } elif (k != "func") {
        return false
    }
    return true if (empty(r.pool[u].params) || holds_unprototyped(r, r.pool[u].ret))
    for (q in r.pool[u].params) {
        return true if (holds_unprototyped(r, q))
    }
    return false
}

// whether the unit spells an `aligned` attribute or `_Alignas` anywhere: then a typedef, a
// variable or a member may carry an alignment the pool's types do not hold
def private spells_aligned(var r : CIr; p : CParser) : bool {
    if (r.aligned_spelled < 0) {
        r.aligned_spelled = 0
        for (t in range(length(p.unit.toks))) {
            let word = c_spelling(p.unit, t)
            if (word == "aligned" || word == "__aligned__" || word == "_Alignas" || word == "alignas") {
                r.aligned_spelled = 1
                break
            }
        }
    }
    return r.aligned_spelled == 1
}

// whether type-name node `t`'s specifiers name a typedef or a `typeof`, either of which can carry
// an alignment its pool type does not hold
def private names_alias(p : CParser; t : int) : bool {
    var at = p.ast.nodes[t].a
    while (at >= 0) {
        let k = p.ast.nodes[at].kind
        return true if (k == CNode.SPEC_TYPEDEF_NAME || k == CNode.SPEC_TYPEOF_EXPR || k == CNode.SPEC_TYPEOF_TYPE)
        at = p.ast.nodes[at].next
    }
    return false
}

// `_Alignof` or `__alignof__` (`node.op`) of node `node`: Dumper A's `alignof_v`, the operand type
// kept as `sizeof_v` keeps it. `_Alignof` is the type's alignment, as Dumper A computes it from
// the type; `__alignof__` clang's preferred alignment, and a declaration's own for a function
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-alignof")]
def private alignof_node(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    let gnu = node.op == int(CTok.GNU_ALIGNOF)
    var of_t = -1
    var operand : CirExpr? = null
    var align = -1
    if (node.kind == CNode.ALIGNOF_TYPE) {
        of_t = c_type_name_type(r, p, node.a)
        return null if (of_t < 0)
        if (names_alias(p, node.a) && spells_aligned(r, p)) {
            c_refuse(r, p, node.tok, "an alignment of a type a typedef or `typeof` names in a unit that spells `aligned` or `_Alignas`")
            return null
        }
    } else {
        operand = c_expr(r, p, node.a)
        return null if (operand == null)
        of_t = operand.t
        if (operand.e == "ref" && kind_of(r, of_t) == "func") {
            align = gnu ? function_alignment(r, p, node.a) : -1
            if (align < 0) {
                delete_expr(operand)
                c_refuse(r, p, node.tok, "an alignment of a function other than GNU's of one an `aligned(N)` attribute aligns")
                return null
            }
        } elif (operand.e == "member" || spells_aligned(r, p)) {
            delete_expr(operand)
            c_refuse(r, p, node.tok, "an alignment of a member, or of an expression in a unit that spells `aligned` or `_Alignas`")
            return null
        }
    }
    if (align < 0 && c_holds_jmp(r, of_t)) {
        delete_expr(operand)
        c_refuse(r, p, node.tok, "an alignment of glibc's `jmp_buf`", ", which Dumper A holds as a 4-byte record")
        return null
    } elif (align < 0) {
        align = c_type_align(r, of_t)
        if (align < 0 || kind_of(r, of_t) == "func" || (kind_of(r, of_t) == "array" && r.pool[unq(r, of_t)].count == -1)) {
            delete_expr(operand)
            c_refuse(r, p, node.tok, "an alignment of a type without one")
            return null
        } elif (c_is_x87(r, of_t) && !gnu) {
            delete_expr(operand)
            c_refuse(r, p, node.tok, "`_Alignof` of linux's `long double`", ": clang's 16 is not the 8 Dumper A gives from the C-IR's 64-bit type")
            return null
        }
        align = c_is_x87(r, of_t) ? 16 : align
    }
    return new CirExpr(e = "alignof_v", t = c_size_t(r), trait_v = uint64(align), of_t = of_t, a = operand)
}

// the alignment GNU `__alignof__` gives the function an identifier node `n` names: the largest
// `aligned(N)` its file-scope declarations before `n` spell in their specifiers and attribute
// lists; -1 when none does, when a declaration spells `aligned` where those lists do not show it,
// and when the function definition holding `n` spells `aligned` before it, a block's redeclaration
// clang's answer would take
def private function_alignment(var r : CIr; var p : CParser; n : int) : int {
    var named = n
    while (p.ast.nodes[named].kind == CNode.PAREN) {
        named = p.ast.nodes[named].a
    }
    let target = p.ast.nodes[named]
    return -1 if (target.kind != CNode.IDENT)
    var align = -1
    var at = r.unit_items
    while (at >= 0 && p.ast.nodes[at].tok < target.tok) {
        let item = p.ast.nodes[at]
        let end = item.next >= 0 ? p.ast.nodes[item.next].tok : target.tok
        var seen = 0
        var counted = 0
        var inscope lists : array<int>
        lists |> push(item.a)
        if (item.kind == CNode.FUNC_DEF || item.kind == CNode.DECL) {
            var id = item.b
            while (id >= 0 && p.ast.nodes[id].kind == CNode.INIT_DECL) {
                if (c_declarator_name(p.ast, p.ast.nodes[id].a) == target.a) {
                    lists |> push(p.ast.nodes[id].d)
                    seen++
                }
                id = item.kind == CNode.FUNC_DEF ? -1 : p.ast.nodes[id].next
            }
        }
        if (seen > 0) {
            for (t in range(item.tok, end)) {
                let word = c_spelling(p.unit, t)
                counted += word == "aligned" || word == "__aligned__" ? 1 : 0
            }
            var found = 0
            var packed = false
            for (list in lists) {
                var largest = -1
                return -1 if (!c_layout_attributes(r, p, list, packed, largest, true))
                found += aligned_words(p, list)
                align = max(align, largest)
            }
            return -1 if (found != counted || seen > 1)
        } elif (item.kind == CNode.FUNC_DEF && (item.next < 0 || p.ast.nodes[item.next].tok > target.tok)) {
            // a block of the function holding the operand may redeclare it with an `aligned` of its own
            for (t in range(item.tok, target.tok)) {
                let word = c_spelling(p.unit, t)
                return -1 if (word == "aligned" || word == "__aligned__")
            }
        }
        at = item.next
    }
    return align
}

// the `aligned` words attribute list `at` spells
def private aligned_words(p : CParser; at : int) : int {
    var count = 0
    var n = at
    while (n >= 0) {
        let node = p.ast.nodes[n]
        if (node.kind == CNode.ATTRIBUTE) {
            for (t in range(node.a, node.b + 1)) {
                let word = c_spelling(p.unit, t)
                count += word == "aligned" || word == "__aligned__" ? 1 : 0
            }
        }
        n = node.next
    }
    return count
}

// whether expression node `n` holds a comma operator or a `__builtin_constant_p` call, where the
// pinned clang's -O0 answer is its code generator's
def private holds_codegen_answer(var p : CParser; n : int) : bool {
    return false if (n < 0)
    let node = p.ast.nodes[n]
    if (node.kind == CNode.BINARY && node.op == ',') {
        return true
    } elif (node.kind == CNode.CALL) {
        let callee = p.ast.nodes[node.a]
        return true if (callee.kind == CNode.IDENT && c_symbol_text(p.unit, callee.a) == CONSTANT_P)
        var arg = node.b
        while (arg >= 0) {
            return true if (holds_codegen_answer(p, arg))
            arg = p.ast.nodes[arg].next
        }
        return holds_codegen_answer(p, node.a)
    } elif (node.kind == CNode.IDENT || node.kind == CNode.INT || node.kind == CNode.FLOAT || node.kind == CNode.CHAR || node.kind == CNode.STRING
            || node.kind == CNode.FUNC_NAME || node.kind == CNode.SIZEOF_TYPE || node.kind == CNode.ALIGNOF_TYPE || node.kind == CNode.OFFSETOF
            || node.kind == CNode.TYPES_COMPATIBLE || node.kind == CNode.MEMBER) {
        return node.kind == CNode.MEMBER && holds_codegen_answer(p, node.a)
    } elif (node.kind == CNode.CAST || node.kind == CNode.VA_ARG) {
        return holds_codegen_answer(p, node.kind == CNode.CAST ? node.b : node.a)
    } elif (node.kind == CNode.PAREN || node.kind == CNode.EXTENSION || node.kind == CNode.UNARY || node.kind == CNode.POSTFIX
            || node.kind == CNode.SIZEOF_EXPR || node.kind == CNode.ALIGNOF_EXPR) {
        return holds_codegen_answer(p, node.a)
    } elif (node.kind == CNode.BINARY || node.kind == CNode.ASSIGN || node.kind == CNode.INDEX) {
        return holds_codegen_answer(p, node.a) || holds_codegen_answer(p, node.b)
    } elif (node.kind == CNode.COND) {
        return holds_codegen_answer(p, node.a) || holds_codegen_answer(p, node.b) || holds_codegen_answer(p, node.c)
    }
    // a compound literal, a statement expression: the builder does not look inside
    return true
}

// a `__builtin_constant_p(e)` call of node `node`: the `int` literal of clang's answer, 1 when
// its evaluator folds `e`, 0 when it certainly cannot; `e` is typed but never written
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-constant-p")]
def private constant_p_node(var r : CIr; var p : CParser; node : CNodeRec) : CirExpr? {
    let arg = node.b
    if (arg < 0 || p.ast.nodes[arg].next >= 0) {
        c_reject(r, p, node.tok, "a `__builtin_constant_p` call of other than one argument")
        return null
    } elif (holds_codegen_answer(p, arg)) {
        c_refuse(r, p, node.tok, "a `__builtin_constant_p` over a comma operator, another such call, a compound literal or a statement expression", " (the -O0 answer is the code generator's)")
        return null
    }
    var x = c_expr(r, p, arg)
    return null if (x == null)
    x = c_rvalue(r, x)
    let k = kind_of(r, x.t)
    let state = k == "int" || k == "enum" || k == "float" || k == "ptr" ? fold_state(r, x, NO_STATIC) : Fold.fails
    delete_expr(x)
    if (state == Fold.unsure) {
        c_refuse(r, p, node.tok, "a `__builtin_constant_p` whose answer clang's evaluator gives and the builder cannot")
        return null
    }
    let answer = state == Fold.folds || state == Fold.literal
    return new CirExpr(e = "int_lit", t = c_builtin(r, "int"), v = answer ? "1" : "0")
}

// what a constant is evaluated for: `__builtin_constant_p`, a block's static object, a
// file-scope object, whose compound literals are static objects too
let private NO_STATIC = 0
let private BLOCK_STATIC = 1
let private FILE_STATIC = 2
let private AUTOMATIC = 3   //!< an automatic object's initializer clang's code generation writes as a constant: a block static's rules, with `__builtin_expect` its first argument

// the verdict of clang's evaluator on value `x`, evaluated for `statics`: in a static object's
// initializer the address of an automatic object is no constant
def private fold_state(r : CIr; x : CirExpr?; statics : int) : Fold {
    return Fold.unsure if (x == null)
    let e = x.e
    if (e == "int_lit" || e == "float_lit" || e == "enum_ref" || e == "sizeof_v" || e == "alignof_v" || e == "offsetof") {
        return Fold.folds
    } elif (e == "cast") {
        return cast_state(r, x, statics)
    } elif (e == "un") {
        return unary_state(r, x, statics)
    } elif (e == "bin") {
        return binary_state(r, x, statics)
    } elif (e == "cond") {
        let c = fold_state(r, x.c, statics)
        return c if (c == Fold.fails)
        var v = 0l
        var f : CFloatValue
        let known = is_float(r, x.c.t) ? c_fold_float(r, x.c, f) : c_fold(r, x.c, v)
        return Fold.unsure if (c != Fold.folds || !known)
        return fold_state(r, (is_float(r, x.c.t) ? c_float_nonzero(f) : v != 0l) ? x.a : x.b, statics)
    } elif (e == "call" && (statics == NO_STATIC || statics == AUTOMATIC) && c_is_expect(x)) {
        return fold_state(r, x.args[0], statics)
    } elif (e == "call") {
        // a builtin can fold; a function never does
        return x.fn != null && x.fn.e == "cast" && x.fn.a != null && x.fn.a.e == "ref" && starts_with(x.fn.a.name, "__builtin_") ? Fold.unsure : Fold.fails
    } elif (e == "assign") {
        return Fold.fails
    } elif (e == "comma") {
        // probe: `int h = (1, g);` is clang's error at the `,`
        return Fold.fails if (fold_state(r, x.a, statics) == Fold.fails || fold_state(r, x.b, statics) == Fold.fails)
        // an automatic object's: a floating value after a left operand clang discards without a side effect
        var f : CFloatValue
        return statics == AUTOMATIC && c_fold_float(r, x, f) ? Fold.folds : Fold.unsure
    }
    return Fold.unsure
}

def private cast_state(r : CIr; x : CirExpr?; statics : int) : Fold {
    let ck = x.cast_kind
    if (ck == "LValueToRValue") {
        return read_state(r, x.a, statics)
    } elif (ck == "ArrayToPointerDecay") {
        return x.a.e == "str_lit" ? Fold.literal : place_state(r, x.a, statics)
    } elif (ck == "FunctionToPointerDecay") {
        return place_state(r, x.a, statics)
    }
    let a = fold_state(r, x.a, statics)
    if (ck == "NoOp" || ck == "BitCast") {
        return a
    } elif (ck == "NullToPointer" || ck == "IntegralToPointer") {
        return a == Fold.folds || a == Fold.fails ? a : Fold.unsure
    } elif (ck == "PointerToIntegral") {
        // an address as an integer of the pointer's width is a constant clang relocates
        let wide = r.pool[unq(r, x.t)].w == r.tu.target.ptr_w
        return a == Fold.fails ? a : a == Fold.address && wide ? Fold.address : Fold.unsure
    } elif (ck == "FloatingToIntegral") {
        var v = 0l
        // a static object's value the integer type does not hold clang writes clamped (`saturated`)
        return a == Fold.fails ? a : c_fold(r, x, v) || (statics != NO_STATIC && saturated(r, x, v)) ? Fold.folds : Fold.unsure
    } elif (ck == "IntegralCast" || ck == "IntegralToBoolean" || ck == "IntegralToFloating" || ck == "FloatingCast" || ck == "FloatingToBoolean") {
        return a == Fold.folds || a == Fold.fails ? a : Fold.unsure
    }
    return a == Fold.fails ? a : Fold.unsure
}

def private unary_state(r : CIr; x : CirExpr?; statics : int) : Fold {
    let op = x.op
    if (op == "addr") {
        return place_state(r, x.a, statics)
    } elif (op == "preinc" || op == "predec" || op == "postinc" || op == "postdec") {
        return Fold.fails
    }
    let a = fold_state(r, x.a, statics)
    return a == Fold.folds && (op == "neg" || op == "plus" || op == "bnot" || op == "not") ? a : a == Fold.fails ? a : Fold.unsure
}

def private binary_state(r : CIr; x : CirExpr?; statics : int) : Fold {
    let op = x.op
    let a = fold_state(r, x.a, statics)
    if (op == "land" || op == "lor") {
        var v = 0l
        var f : CFloatValue
        let floating = x.a != null && is_float(r, x.a.t)
        if (a == Fold.folds && (floating ? c_fold_float(r, x.a, f) : c_fold(r, x.a, v))) {
            // the left operand decides, or the right one is the value
            return Fold.folds if ((floating ? c_float_nonzero(f) : v != 0l) == (op == "lor"))
            let b = fold_state(r, x.b, statics)
            return b == Fold.folds || b == Fold.fails ? b : Fold.unsure
        }
        return a == Fold.fails && fold_state(r, x.b, statics) == Fold.fails ? Fold.fails : Fold.unsure
    }
    let b = fold_state(r, x.b, statics)
    return Fold.fails if (a == Fold.fails || b == Fold.fails)
    if ((op == "add" || op == "sub") && is_ptr(r, x.t)) {
        let pointer = is_ptr(r, x.a.t) ? a : b
        let offset = is_ptr(r, x.a.t) ? b : a
        // a string literal stepped is no first character, which `__builtin_constant_p` asks for
        let addressed = pointer == Fold.address || (pointer == Fold.literal && statics != NO_STATIC)
        return addressed && offset == Fold.folds ? Fold.address : Fold.unsure
    }
    // probe: `long y = &a - &b;` over two objects is clang's error at the `-`; one object's two places fold
    return Fold.fails if (op == "sub" && a == Fold.address && b == Fold.address && distinct_objects(x.a, x.b))
    return Fold.unsure if (a != Fold.folds || b != Fold.folds)
    var d = 0l
    if ((op == "div" || op == "rem") && is_int(r, x.b.t)) {
        return Fold.unsure if (!c_fold(r, x.b, d))
        return d == 0l ? Fold.fails : Fold.folds
    } elif (op == "shl" || op == "shr") {
        return c_fold(r, x.b, d) ? Fold.folds : Fold.unsure
    }
    return Fold.folds
}

// whether pointers `a` and `b` are the addresses of two different named objects
def private distinct_objects(a, b : CirExpr?) : bool {
    let x = a.e == "un" && a.op == "addr" ? a.a : null
    let y = b.e == "un" && b.op == "addr" ? b.a : null
    return x != null && y != null && x.e == "ref" && y.e == "ref" && x.name != y.name
}

// the verdict on reading lvalue `x`'s value
def private read_state(r : CIr; x : CirExpr?; statics : int) : Fold {
    var f : CFloatValue
    if (statics == AUTOMATIC && is_float(r, x.t) && c_literal_read(r, x, f)) {
        // an automatic object's: a compound literal's floating item clang's evaluator folds
        return Fold.folds
    } elif (x.e == "ref") {
        // a const object's initializer clang may fold; any other object's value it does not know
        return Fold.folds if (is_float(r, x.t) && c_reads_folded_const(r, x))
        return is_const(r, x.t) ? Fold.unsure : Fold.fails
    } elif (x.e == "member") {
        let base = x.arrow ? fold_state(r, x.base, statics) : Fold.unsure
        return Fold.fails if (base == Fold.fails)
        return !x.arrow && !is_const(r, x.t) && root_is_mutable(r, x.base) ? Fold.fails : Fold.unsure
    } elif (x.e == "index") {
        let base = fold_state(r, x.base, statics)
        let i = fold_state(r, x.i, statics)
        return Fold.fails if (base == Fold.fails || i == Fold.fails)
        var v = 0l
        if (base == Fold.literal && i == Fold.folds && c_fold(r, x.i, v)) {
            let lit = x.base.a
            return v >= 0l && v < long_length(lit.bytes) ? Fold.folds : Fold.unsure
        }
        let decayed = x.base.e == "cast" && x.base.cast_kind == "ArrayToPointerDecay" && x.base.a.e == "ref"
        return decayed && !is_const(r, x.base.a.t) ? Fold.fails : Fold.unsure
    } elif (x.e == "un" && x.op == "deref") {
        return fold_state(r, x.a, statics) == Fold.fails ? Fold.fails : Fold.unsure
    } elif (x.e == "compound_lit" && statics == FILE_STATIC) {
        return initializer_state(r, x.init, statics)
    }
    return Fold.unsure
}

// whether lvalue `x` is a member chain over a variable no qualifier makes const
def private root_is_mutable(r : CIr; x : CirExpr?) : bool {
    if (x.e == "ref") {
        return !is_const(r, x.t)
    } elif (x.e == "member" && !x.arrow) {
        return !is_const(r, x.t) && root_is_mutable(r, x.base)
    }
    return false
}

// the verdict on the address of lvalue `x` (under `&` or a decay): an object of static storage
// or a function, a member of one, an element at a constant index
def private place_state(r : CIr; x : CirExpr?; statics : int) : Fold {
    if (x.e == "ref") {
        return statics != NO_STATIC && (r.no_address_refs?[intptr(x)] ?? false) ? Fold.fails : Fold.address
    } elif (x.e == "str_lit") {
        return Fold.address
    } elif (x.e == "compound_lit") {
        // a file-scope compound literal is a static object; a block's is automatic
        let items = statics == FILE_STATIC ? initializer_state(r, x.init, statics) : Fold.unsure
        return items == Fold.folds ? Fold.address : items
    } elif (x.e == "member") {
        return x.arrow ? (fold_state(r, x.base, statics) == Fold.address ? Fold.address : Fold.unsure) : place_state(r, x.base, statics)
    } elif (x.e == "index") {
        let base = fold_state(r, x.base, statics)
        let i = fold_state(r, x.i, statics)
        return Fold.fails if (base == Fold.fails || i == Fold.fails)
        var v = 1l
        // a string literal's element 0 is its first character, which `__builtin_constant_p` takes
        return Fold.literal if (base == Fold.literal && i == Fold.folds && c_fold(r, x.i, v) && v == 0l)
        return (base == Fold.address || base == Fold.literal) && i == Fold.folds ? Fold.address : Fold.unsure
    } elif (x.e == "un" && x.op == "deref") {
        return fold_state(r, x.a, statics) == Fold.fails ? Fold.fails : Fold.unsure
    }
    return Fold.unsure
}

//! Whether static object initializer `x` (a list, a string literal, an expression in its slot)
//! is a constant clang takes; false with the error set: clang's error at the element it names
//! where clang's evaluator certainly finds no constant (a variable read, a call, an effect, an
//! automatic object's address), refused at token `tok` where the builder cannot tell.
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-statics")]
def c_static_initializer(var r : CIr; p : CParser; x : CirExpr?; tok : int; file_scope : bool) : bool {
    let state = initializer_state(r, x, file_scope ? FILE_STATIC : BLOCK_STATIC)
    if (state == Fold.fails) {
        // clang refuses: the element clang's constant-initializer walk stops at, at its expression's place
        let at = place_tok(r, culprit(r, x, file_scope ? FILE_STATIC : BLOCK_STATIC), tok)
        c_clang_error(r, c_where(p.unit, at), "initializer element is not a compile-time constant")
        return false
    } elif (state == Fold.unsure) {
        c_refuse(r, p, tok, "a static object's initializer whose constancy clang's evaluator decides and the builder cannot")
        return false
    }
    return true
}

// the part of failing initializer `x` clang names: its walk looks through a list to the first
// failing item, a file-scope compound literal (under `&` too) to its initializer, a conversion that
// keeps the value's type (probe: `(int)g` named at `g`, `(void *)q` at `(`, `long x = g + 1` at `g`)
def private culprit(r : CIr; x : CirExpr?; statics : int) : CirExpr const? {
    if (x.e == "init_list") {
        for (item in x.init_items) {
            return culprit(r, item.v, statics) if (initializer_state(r, item.v, statics) == Fold.fails)
        }
    } elif (statics == FILE_STATIC && x.e == "compound_lit") {
        return culprit(r, x.init, statics)
    } elif (statics == FILE_STATIC && x.e == "un" && x.op == "addr" && x.a.e == "compound_lit") {
        return culprit(r, x.a.init, statics)
    } elif (x.e == "cast" && (x.cast_kind == "NoOp" || x.cast_kind == "LValueToRValue" || x.cast_kind == "NullToPointer")) {
        return culprit(r, x.a, statics)
    }
    return x
}

// the token clang places a diagnostic about `x` at, `tok` for a node the source spells nowhere:
// an implicit conversion's place is the first token of the expression it converts
def private place_tok(r : CIr; x : CirExpr const?; tok : int) : int {
    var at = x
    var converted = false
    while (at != null && !key_exists(r.expr_toks, intptr(at))) {
        converted = converted || at.e == "cast"
        at = at.e == "cast" ? at.a : null
    }
    return tok if (at == null)
    return converted ? r.expr_starts?[intptr(at)] ?? tok : r.expr_toks?[intptr(at)] ?? tok
}

def private initializer_state(r : CIr; x : CirExpr?; statics : int) : Fold {
    if (x.e == "init_list") {
        var worst = Fold.folds
        for (item in x.init_items) {
            let s = initializer_state(r, item.v, statics)
            worst = s == Fold.fails || worst == Fold.fails ? Fold.fails : s == Fold.unsure ? Fold.unsure : worst
        }
        return worst
    } elif (x.e == "str_lit") {
        return Fold.folds
    }
    let s = fold_state(r, x, statics)
    if (s == Fold.address || s == Fold.literal) {
        // an address fills a pointer, or an integer of the pointer's width
        return is_ptr(r, x.t) || is_int(r, x.t) ? Fold.folds : Fold.unsure
    }
    return s
}

// whether `x` holds a floating operation or conversion clang's code generation folds: any floating
// node but a literal alone, under a `__builtin_expect`'s value too
def private holds_floating_op(r : CIr; x : CirExpr?) : bool {
    return false if (x == null || x.e == "float_lit")
    return true if (is_float(r, x.t) || (x.a != null && x.e == "cast" && is_float(r, x.a.t)))
    return holds_floating_op(r, x.a) || holds_floating_op(r, x.b) || holds_floating_op(r, x.c) || (c_is_expect(x) && holds_floating_op(r, x.args[0]))
}

// scalar item `x` replaced by its value folded in the rounding direction in force, where clang's
// code generation writes that value and das's arithmetic, nearest, would not: under a directed
// rounding - an infinite or NaN value too, one literal (`c_float_node`)
def private fold_item(var r : CIr; var x : CirExpr?&) {
    return if (x == null)
    x = wide_shifts_folded(r, x)
    return if (!holds_floating_op(r, x))
    // a `const` object's value read is written folded in any direction: a hoisted static cannot name a local
    let directed = c_round_mode(r) != C_ROUND_NEAREST || c_reads_folded_const(r, x)
    var folded : CirExpr?
    if (is_float(r, x.t)) {
        var f : CFloatValue
        if (directed && c_fold_float(r, x, f)) {
            folded = c_float_node(r, f, x.t)
        }
    } elif (is_int(r, x.t)) {
        var v = 0l
        let u = unq(r, x.t)
        if ((directed && c_fold(r, x, v)) || saturated(r, x, v)) {
            folded = new CirExpr(e = "int_lit", t = u, v = int_lit_text(v, int(c_size_of(r, u)) * 8, r.pool[u].is_signed))
        }
    }
    if (folded == null) {
        x = c_fp_constrained(r) ? nan_signed_item(r, x) : x
        return
    }
    c_take_marks(folded, x)
    delete_expr(x)
    x = folded
}

// item `x` with each floating operation clang's evaluator folds to a NaN from operands that are none
// negated (`c_nan_signed`), innermost first: under constrained floating point the builder leaves
// them for the item, the one place clang folds them
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-nan-signs")]
def private nan_signed_item(var r : CIr; var x : CirExpr?) : CirExpr? {
    return x if (x == null)
    x.a = nan_signed_item(r, x.a)
    x.b = nan_signed_item(r, x.b)
    return c_nan_signed(r, x)
}

// item `x` with each shift clang's evaluator folds from a count past its left operand's width or below
// 0 replaced by that value's literal of the shift's type, every other node kept: das's run-time shift
// masks the count
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-wide-shifts")]
def private wide_shifts_folded(var r : CIr; var x : CirExpr?) : CirExpr? {
    return x if (x == null)
    var v = 0l
    if (x.e == "bin" && (x.op == "shl" || x.op == "shr") && is_int(r, x.t) && count_outside(r, x) && c_fold(r, x, v)) {
        let u = unq(r, x.t)
        var lit = new CirExpr(e = "int_lit", t = u, v = int_lit_text(v, int(c_size_of(r, u)) * 8, r.pool[u].is_signed))
        c_take_marks(lit, x)
        delete_expr(x)
        return lit
    }
    x.a = wide_shifts_folded(r, x.a)
    x.b = wide_shifts_folded(r, x.b)
    x.c = wide_shifts_folded(r, x.c)
    x.i = wide_shifts_folded(r, x.i)
    for (k in range(length(x.args))) {
        x.args[k] = wide_shifts_folded(r, x.args[k])
    }
    return x
}

// whether shift `x`'s count folds to a value past its left operand's width less one or below 0
def private count_outside(r : CIr; x : CirExpr?) : bool {
    var d = 0l
    return c_fold(r, x.b, d) && (d < 0l || d >= int64(r.pool[x.a.t].w))
}

// the value of conversion `x` of a floating constant to an integer type whose range, as clang has
// it, does not hold it into `v`: clamped to that range, as clang's code generation writes a static
// initializer's
def private saturated(r : CIr; x : CirExpr?; var v : int64&) : bool {
    return false if (x.e != "cast" || x.cast_kind != "FloatingToIntegral" || is_bool(r, x.t))
    var f : CFloatValue
    return false if (!c_fold_float(r, x.a, f))
    return c_float_clamped(r, f, x.t, v)
}

//! Initializer `x` of an object whose value clang's code generation emits as a constant - a static
//! object's, an automatic `const` scalar's, an automatic array's or record's whose items are all
//! constants - with every scalar item clang folds holding its folded value
//! (`ARCHITECTURE_EXPRS.md#c-exprs-fold-floats`).
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-fold-floats")]
def c_fold_constants(var r : CIr; var x : CirExpr?&) {
    return if (x == null)
    if (x.e == "init_list") {
        for (item in x.init_items) {
            c_fold_constants(r, item.v)
        }
    } elif (x.e != "str_lit") {
        fold_item(r, x)
    }
}

//! The value of condition or logical operand `x` into `v` where clang's code generation asks its
//! evaluator for one under a directed rounding (`ConstantFoldsToSimpleInteger`): an integer one folds
//! without a side effect, as the evaluator reads `const` objects, pointers and commas, and under
//! `FENV_ACCESS ON` holds no inexact floating operation (`ARCHITECTURE_CONSTS.md#c-consts-condition-folds`).
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-condition-folds")]
def c_condition_value(var r : CIr; x : CirExpr?; var v : int64&) : bool {
    return false if (x == null || c_round_mode(r) == C_ROUND_NEAREST)
    let consts = r.folds_consts
    let automatic = r.folds_automatic
    // the operations it judges read `const` objects as the fold does
    r.folds_consts = true
    r.folds_automatic = true
    let folds = !(r.fp.fenv_access && inexact_operation(r, x)) && !nan_operation(r, x) && c_fold(r, x, v)
    r.folds_consts = consts
    r.folds_automatic = automatic
    return folds
}

//! Condition or logical operand `x` replaced by the literal of its value `v` of its type where it
//! holds a floating operation, whose fold das's arithmetic to nearest does not compute.
def c_condition_folded(r : CIr; var x : CirExpr?&; v : int64) {
    return if (!holds_floating_op(r, x))
    let u = unq(r, x.t)
    var lit = new CirExpr(e = "int_lit", t = u, v = int_lit_text(v, int(c_size_of(r, u)) * 8, r.pool[u].is_signed))
    c_take_marks(lit, x)
    delete_expr(x)
    x = lit
}

//! Expression `x` of a function's code with each operand clang's code generation folds
//! (`c_condition_value`) replaced by its value: a value's `?:` condition and `&&` or `||` left
//! operand; in a branch (`branch`, an `if`'s condition that does not fold whole) the `&&` or `||`
//! operand folding to the operator's identity, the left one first, and a `!` operand's, a `?:`'s
//! operands' branches (`ARCHITECTURE_CONSTS.md#c-consts-condition-folds`).
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-condition-folds")]
def c_fold_conditions(var r : CIr; var x : CirExpr?&; branch : bool) {
    return if (x == null || c_round_mode(r) == C_ROUND_NEAREST)
    var v = 0l
    if (x.e == "bin" && (x.op == "land" || x.op == "lor")) {
        // a branch drops an operand folding to the identity, 1 for `&&` and 0 for `||`; a value any left one
        let identity = x.op == "land"
        if (c_condition_value(r, x.a, v) && (!branch || (v != 0l) == identity)) {
            c_condition_folded(r, x.a, v)
        } elif (branch && c_condition_value(r, x.b, v) && (v != 0l) == identity) {
            c_condition_folded(r, x.b, v)
        }
        c_fold_conditions(r, x.a, true)
        c_fold_conditions(r, x.b, branch)
        return
    } elif (x.e == "cond") {
        if (!branch && c_condition_value(r, x.c, v)) {
            c_condition_folded(r, x.c, v)
        }
        // a value whose arms are both constants selects on its condition's value, else it branches
        c_fold_conditions(r, x.c, branch || !(evaluated(r, x.a) && evaluated(r, x.b)))
        c_fold_conditions(r, x.a, branch)
        c_fold_conditions(r, x.b, branch)
        return
    } elif (branch && x.e == "un" && x.op == "not") {
        c_fold_conditions(r, x.a, true)
        return
    }
    c_fold_conditions(r, x.a, false)
    c_fold_conditions(r, x.b, false)
    c_fold_conditions(r, x.c, false)
    c_fold_conditions(r, x.fn, false)
    c_fold_conditions(r, x.base, false)
    c_fold_conditions(r, x.i, false)
    c_fold_conditions(r, x.init, false)
    for (arg in x.args) {
        c_fold_conditions(r, arg, false)
    }
    for (item in x.init_items) {
        c_fold_conditions(r, item.v, false)
    }
}

// whether `?:` arm `x` is a constant clang's code generation evaluates unconditionally: an arithmetic
// one its evaluator folds with no NaN made, a pointer one it evaluates - an address of an object of
// static storage, a function, a string literal, a null or integer pointer
def private evaluated(var r : CIr; x : CirExpr?) : bool {
    var v = 0l
    var f : CFloatValue
    return true if (c_condition_value(r, x, v) || (c_fold_float(r, x, f) && !nan_operation(r, x)))
    let state = is_ptr(r, x.t) ? fold_state(r, x, AUTOMATIC) : Fold.unsure
    return state == Fold.folds || state == Fold.address || state == Fold.literal
}

// whether `x` holds a floating operation whose result clang's evaluator makes a NaN, an invalid
// operation it does not fold (`0.0 / 0.0`, `inf - inf`, `0 * inf`)
def private nan_operation(var r : CIr; x : CirExpr?) : bool {
    return false if (x == null)
    return true if (nan_operation(r, x.a) || nan_operation(r, x.b) || nan_operation(r, x.c) || (c_is_expect(x) && nan_operation(r, x.args[0])))
    var f : CFloatValue
    return x.e == "bin" && is_float(r, x.t) && c_fold_float(r, x, f) && f.nan
}

//! The value of `const`, not `volatile`, object `sym` of pool type `t` initialized by `x`, recorded
//! where clang's evaluator reads it, for an expression reading the object (`c_fold_float`, `c_fold`):
//! an arithmetic object's folded value, an aggregate's or a pointer's initializer; an object of
//! static storage's under its C-IR name too, for its redeclarations.
def c_fold_const_object(var r : CIr; sym : int; t : int; x : CirExpr?) {
    // under `FENV_ACCESS ON` the evaluator does not fold an automatic one's inexact initializer
    return if (x == null || !key_exists(r.ids, sym) || !c_const_object(r, t) || (r.ids[sym].automatic && r.fp.fenv_access && inexact_operation(r, x)))
    var f : CFloatValue
    var i = 0l
    let k = kind_of(r, t)
    // it reads no item of an automatic aggregate whose initializer holds an item it does not fold
    return if (r.ids[sym].automatic && (k == "array" || k == "struct" || k == "union") && !c_constant_automatic(r, t, x))
    if (k == "array" || k == "struct" || k == "union" || k == "ptr") {
        r.const_inits |> emplace(c_const_init(r, t, x))
        r.ids[sym].init_at = length(r.const_inits) - 1
    } elif (x.e == "init_list") {
        return
    } elif (is_int(r, t) && c_fold(r, x, i)) {
        r.const_folds |> emplace(c_float_of_int(i, !r.pool[unq(r, t)].is_signed))
        r.ids[sym].fold_at = length(r.const_folds) - 1
    } elif (is_float(r, t) && c_fold_float(r, x, f)) {
        r.const_folds |> emplace(f)
        r.ids[sym].fold_at = length(r.const_folds) - 1
    } else {
        return
    }
    if (!r.ids[sym].automatic) {
        r.linked_folds[r.ids[sym].name] = int2(r.ids[sym].fold_at, r.ids[sym].init_at)
    }
}

//! Whether pool type `t` is `const` and not `volatile`: an array's by its innermost element type.
def c_const_object(r : CIr; t : int) : bool {
    var e = t
    while (kind_of(r, e) == "array") {
        e = r.pool[unq(r, e)].elem
    }
    return (r.quals[e] & C_CONST) != 0 && (r.quals[e] & C_VOLATILE) == 0
}

//! Whether automatic object of pool type `t` initialized by `x` is one clang's code generation
//! writes as a constant: a `const`, not `volatile`, scalar whose initializer folds, an array or a
//! record whose initializer's items all fold; under `FENV_ACCESS ON` none holding an inexact
//! floating operation, which clang's evaluator does not fold there; a `long double` node folds as
//! the `double` it is (`ARCHITECTURE_EXPRS.md#c-exprs-fold-floats`).
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-fold-floats")]
def c_constant_automatic(var r : CIr; t : int; x : CirExpr?) : bool {
    return false if (x == null || (r.fp.fenv_access && inexact_operation(r, x)))
    let k = kind_of(r, t)
    if (k == "array" || k == "struct" || k == "union") {
        return initializer_state(r, x, AUTOMATIC) == Fold.folds
    }
    let constant = (r.quals[t] & C_CONST) != 0 && (r.quals[t] & C_VOLATILE) == 0
    return false if (!constant || x.e == "init_list")
    // clang's evaluator folds a conversion an integer type does not hold clamped
    r.folds_saturated = true
    let folds = fold_state(r, x, AUTOMATIC) == Fold.folds
    r.folds_saturated = false
    return folds
}

//! The compound literal automatic array or record of pool type `t` is copied from where `x`, its
//! initializer, is one (below conversions), null for any other initializer: clang's code generation
//! writes the object as a constant where the literal's items all fold (`c_constant_automatic`).
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-fold-floats")]
def c_aggregate_literal(r : CIr; t : int; var x : CirExpr?) : CirExpr? {
    let k = kind_of(r, t)
    return null if (k != "array" && k != "struct" && k != "union")
    var at = x
    while (at != null && at.e == "cast") {
        at = at.a
    }
    return at != null && at.e == "compound_lit" && at.init != null && at.init.e == "init_list" ? at : null
}

// whether initializer `x` holds a floating operation of exact operands whose value rounding upward
// and downward fold apart: an inexact one
def private inexact_operation(var r : CIr; x : CirExpr?) : bool {
    return false if (x == null)
    for (item in x.init_items) {
        return true if (inexact_operation(r, item.v))
    }
    return true if (inexact_operation(r, x.a) || inexact_operation(r, x.b) || inexact_operation(r, x.c) || inexact_operation(r, x.base) || inexact_operation(r, x.i) || inexact_operation(r, x.init) || (c_is_expect(x) && inexact_operation(r, x.args[0])))
    return false if (!is_float(r, x.t) || x.e == "float_lit")
    let fp = r.fp
    var up, down : CFloatValue
    r.fp.round = PpFpRound.upward
    let folds_up = c_fold_float(r, x, up)
    r.fp.round = PpFpRound.downward
    let folds_down = c_fold_float(r, x, down)
    r.fp = fp
    return folds_up && folds_down && !same_value(up, down)
}

// whether folded values `a` and `b` are one value, the sign of a zero included
def private same_value(a, b : CFloatValue) : bool => a.nan == b.nan && (a.nan || (c_float_compared(a, b) == 0 && a.neg == b.neg))

//! Whether automatic `const` scalar of pool type `t` initialized by `x`, which clang's code
//! generation writes as a constant (`c_constant_automatic`), holds its initializer's run-time value
//! in its storage, each direct read of it the fold (`CTypes.read_folds`): its initializer holds a
//! floating operation whose fold das's arithmetic to nearest does not compute - one under a directed
//! rounding to another value, never a NaN, which keeps its initializer and its reads of the storage
//! (`ARCHITECTURE_EXPRS.md#c-exprs-nan-signs`); `v` an integer one's folded value
//! (`ARCHITECTURE_EXPRS.md#c-exprs-fold-floats`).
[arch(at="ARCHITECTURE_EXPRS.md#c-exprs-fold-floats")]
def c_reads_fold(var r : CIr; t : int; x : CirExpr?; var v : int64&) : bool {
    let k = kind_of(r, t)
    return false if (x == null || k == "array" || k == "struct" || k == "union" || x.e == "init_list" || !holds_floating_op(r, x))
    let fp = r.fp
    if (is_float(r, x.t)) {
        var f, near : CFloatValue
        return false if (!c_fold_float(r, x, f) || f.nan || c_round_mode(r) == C_ROUND_NEAREST)
        r.fp.round = PpFpRound.unset
        let folds = c_fold_float(r, x, near)
        r.fp = fp
        return !folds || !same_value(f, near)
    }
    return false if (!c_fp_constrained(r) || !is_int(r, x.t))
    // clang's evaluator clamps a floating value an integer type does not hold, as undefined behaviour
    // lets it; das's run-time conversion gives another value
    r.folds_saturated = true
    let folds = c_fold(r, x, v)
    r.folds_saturated = false
    return false if (!folds)
    var near = 0l
    r.fp.round = PpFpRound.unset
    let computes = c_fold(r, x, near)
    r.fp = fp
    return !computes || near != v
}

//! The value of `case` label node `n` into `v` as Dumper A writes it: clang's (`c_fold`) held in
//! the switch's promoted type `r.switch_t`, but under an unsigned one a signed label's own value
//! where that type's width holds the held value as that signed value (`case -1:` and `case -2L:`
//! under `unsigned` are -1 and -2); false with the error set when the label is no integer constant
//! expression the builder folds.
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-case")]
def c_case_value(var r : CIr; var p : CParser; n : int; tok : int; var v : int64&) : bool {
    var x = c_expr(r, p, n)
    var own = 0l
    let folded = c_fold(r, x, own)
    let signed_label = folded && is_int(r, x.t) && r.pool[x.t].is_signed
    delete_expr(x)
    if (!folded) {
        c_refuse(r, p, tok, "this case label")
        return false
    }
    let cond = r.switch_t
    v = c_converted(r, cond, own)
    if (is_int(r, cond) && !r.pool[cond].is_signed && signed_label && r.pool[cond].w < 64) {
        let w = int64(r.pool[cond].w)
        let as_signed = (v >> (w - 1l)) != 0l ? v - (1l << w) : v
        v = as_signed == own ? own : v
    }
    return true
}

//! The loop hints before one loop, annotation tokens `run.x` to `run.y`, checked as clang's parser and
//! `Sema::CheckLoopHintExpr` check them once each count the parser read as an expression has its value:
//! a count of no integer type, or of `_Bool` or a character type, no integer constant expression,
//! negative, 0 where the hint takes no 0, or past 31 bits is clang's error at clang's place; then the
//! options' check (`c_loop_hint_conflict`) when `check_options`, an `unroll` count of 0 or 1 a `disable`: the
//! counts are checked at the hints, the options once the loop is built, as clang checks them. False with the error set.
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-loop-hints")]
def c_loop_hint_values(var r : CIr; var p : CParser; run : int2; check_options : bool) : bool {
    var opts : array<CLoopHintOption>
    opts |> reserve(run.y - run.x)
    for (t in range(run.x, run.y)) {
        let tok = p.unit.toks[t]
        continue if (tok.kind != int(CTok.UNKNOWN) || tok.annot != CAnnot.loop)
        let pr = p.unit.pp.pragmas[tok.annot_pragma]
        for (j in range(pr.hint_first, pr.hint_first + pr.hint_count)) {
            var o = p.unit.pp.loop_options[j]
            if (o.expr_first >= 0) {
                var v = 0l
                return false if (!hint_count_value(r, p, p.hint_values?[j] ?? -1, o.allow_zero, v))
                if (o.by_value) {
                    o.numeric = v > 1l
                    o.disable = !o.numeric
                }
                o.shown = o.numeric ? "{o.shown}({o.expr_text})" : o.shown
            }
            opts |> push(CLoopHintOption(annot = t, option = o))
        }
    }
    return true if (!check_options)
    let conflict = c_loop_hint_conflict(opts)
    if (!empty(conflict.text)) {
        c_clang_error(r, c_hint_place(p, conflict.annot, conflict.col), conflict.text)
    }
    return empty(conflict.text)
}

// the value of loop-hint count node `n` into `v`, checked as `Sema::CheckLoopHintExpr` checks it; false
// with clang's error set at clang's place
def private hint_count_value(var r : CIr; var p : CParser; n : int; allow_zero : bool; var v : int64&) : bool {
    r.variable_sizes = true
    let checked = count_checked(r, p, n, allow_zero, v)
    r.variable_sizes = false
    return checked
}

// the check of loop-hint count node `n` (`hint_count_value`), its arrays of variable length typed
def private count_checked(var r : CIr; var p : CParser; n : int; allow_zero : bool; var v : int64&) : bool {
    var x = c_expr(r, p, n)
    return false if (x == null)
    let t = r.unqualified[x.t]
    let spell = r.pool[t].spell
    let char_type = r.pool[t].k == "int" && (spell == "char" || spell == "signed char" || spell == "unsigned char" || spell == "_Bool")
    if (!is_int(r, t) || char_type) {
        c_clang_error(r, c_where(p.unit, expr_place(p, n)), "invalid argument of type '{type_text(r, x.t)}'; expected an integer type")
        delete_expr(x)
        return false
    }
    let ice = ice_kind(r, x)
    let folded = ice == ICE && c_fold(r, x, v)
    delete_expr(x)
    if (!folded) {
        let stop = evaluation_stop(r, p, n)
        c_clang_error(r, c_where(p.unit, stop.x == STOP_AT ? stop.y : p.ast.nodes[n].tok), "expression is not an integer constant expression")
        return false
    }
    let unsigned_value = !r.pool[t].is_signed
    let positive = unsigned_value ? (allow_zero || v != 0l) : (allow_zero ? v >= 0l : v > 0l)
    let too_large = unsigned_value ? uint64(v) > 0x7FFFFFFFul : v > 2147483647l
    let shown = unsigned_value && v < 0l ? "{int64(uint64(v) / 10ul)}{int64(uint64(v) % 10ul)}" : "{v}"
    if (!positive) {
        c_clang_error(r, c_where(p.unit, expr_place(p, n)), "invalid value '{shown}'; must be positive")
        return false
    } elif (too_large) {
        c_clang_error(r, c_where(p.unit, expr_place(p, n)), "value '{shown}' is too large")
        return false
    }
    return true
}

// the token clang's `getExprLoc` places expression node `n` at: a binary operator's or an
// assignment's operator, the first token of any other
def private expr_place(p : CParser; n : int) : int {
    let node = p.ast.nodes[n]
    return node.kind == CNode.BINARY || node.kind == CNode.ASSIGN ? p.ast.nodes[node.b].tok - 1 : node.tok
}

// clang's `CheckICE` verdicts, worst last
let private ICE = 0
let private ICE_IF_UNEVALUATED = 1
let private NOT_ICE = 2

// clang's `CheckICE` verdict on typed expression `x` (C99 rules): an integer constant expression, one
// only where left unevaluated (a comma, a division by zero or `INT_MIN / -1`), or none
[arch(at="ARCHITECTURE_CONSTS.md#c-consts-loop-hints")]
def private ice_kind(r : CIr; x : CirExpr?) : int {
    return NOT_ICE if (x == null)
    let e = x.e
    var v = 0l
    if (e == "int_lit" || e == "enum_ref" || e == "sizeof_v" || e == "alignof_v" || e == "offsetof") {
        return ICE
    } elif (e == "cast" && x.explicit_cast && x.a != null && x.a.e == "float_lit") {
        // a floating constant cast at once is one when its value fits
        return c_fold(r, x, v) ? ICE : NOT_ICE
    } elif (e == "cast") {
        let ck = x.cast_kind
        return ck == "LValueToRValue" || ck == "NoOp" || ck == "IntegralToBoolean" || ck == "IntegralCast" ? ice_kind(r, x.a) : NOT_ICE
    } elif (e == "un") {
        return x.op == "neg" || x.op == "plus" || x.op == "bnot" || x.op == "not" ? ice_kind(r, x.a) : NOT_ICE
    } elif (e == "comma") {
        let a = ice_kind(r, x.a)
        let b = ice_kind(r, x.b)
        return max(max(a, b), ICE_IF_UNEVALUATED)
    } elif (e == "cond") {
        let c = ice_kind(r, x.c)
        let a = ice_kind(r, x.a)
        let b = ice_kind(r, x.b)
        return NOT_ICE if (c == NOT_ICE || a == NOT_ICE || b == NOT_ICE)
        return c if (c == ICE_IF_UNEVALUATED)
        return ICE if (a == ICE && b == ICE)
        return c_fold(r, x.c, v) && v != 0l ? a : b
    } elif (e == "call") {
        // a builtin's call is one when clang's evaluator folds it
        return c_fold(r, x, v) ? ICE : NOT_ICE
    }
    return e == "bin" ? binary_ice(r, x) : NOT_ICE
}

// clang's `CheckICE` verdict on binary operator node `x`
def private binary_ice(r : CIr; x : CirExpr?) : int {
    var v = 0l
    let a = ice_kind(r, x.a)
    let b = ice_kind(r, x.b)
    if ((x.op == "land" || x.op == "lor") && a == ICE && b == ICE_IF_UNEVALUATED) {
        let evaluated = c_fold(r, x.a, v) && (x.op == "land") == (v != 0l)
        return evaluated ? b : ICE
    } elif ((x.op == "div" || x.op == "rem") && a == ICE && b == ICE && c_fold(r, x.b, v)) {
        var l = 0l
        let w = r.pool[unq(r, x.a.t)].w
        let least = r.pool[unq(r, x.a.t)].is_signed && c_fold(r, x.a, l) && l == -(1l << int64(w - 1))
        return ICE_IF_UNEVALUATED if (v == 0l || (v == -1l && r.pool[unq(r, x.b.t)].is_signed && least))
    }
    return max(a, b)
}

// where clang's evaluator stops on expression node `n`: `(STOP_NONE, -1)` when it reaches a value,
// `(STOP_AT, tok)` at a part it cannot evaluate (a variable, a call, an assignment, a variable's
// size), whose `getExprLoc` is the token, `(STOP_OTHER, -1)` at an operation it rejects with its own
// note (a division by zero, an overflow, pointer arithmetic)
let private STOP_NONE = 0
let private STOP_AT = 1
let private STOP_OTHER = 2

def private evaluation_stop(var r : CIr; var p : CParser; n : int) : int2 {
    let node = p.ast.nodes[n]
    let k = node.kind
    var v = 0l
    if (k == CNode.INT || k == CNode.FLOAT || k == CNode.CHAR || k == CNode.STRING || k == CNode.TYPES_COMPATIBLE || k == CNode.OFFSETOF) {
        return int2(STOP_NONE, -1)
    } elif (k == CNode.CALL && !c_fold_node(r, p, n, v) && expect_call(p, node)) {
        let arg = evaluation_stop(r, p, node.b)
        return arg.x != STOP_NONE ? arg : int2(STOP_AT, node.tok)
    } elif (k == CNode.SIZEOF_TYPE || k == CNode.SIZEOF_EXPR || k == CNode.ALIGNOF_TYPE || k == CNode.ALIGNOF_EXPR || k == CNode.IDENT || k == CNode.CALL) {
        let held = k == CNode.IDENT && (reads_static_const(r, p, n) || node_kind(r, p, n) == "array")
        return c_fold_node(r, p, n, v) || held ? int2(STOP_NONE, -1) : int2(STOP_AT, node.tok)
    } elif (k == CNode.PAREN || k == CNode.EXTENSION) {
        return evaluation_stop(r, p, node.a)
    } elif (k == CNode.CAST) {
        let inner = evaluation_stop(r, p, node.b)
        return inner if (inner.x != STOP_NONE)
        // an address cast to an integer narrower than itself
        let to = node_type(r, p, n)
        let from = node_type(r, p, node.b)
        return inner if (to < 0 || from < 0 || !is_int(r, to))
        let address = r.pool[from].k == "ptr" ? pointer_base(r, p, node.b).x != BASE_NULL : holds_address(r, p, node.b)
        return address && r.pool[to].w < r.pool[from].w ? int2(STOP_AT, node.tok) : inner
    } elif (k == CNode.UNARY && node.op == '&') {
        return int2(STOP_NONE, -1)
    } elif (k == CNode.UNARY && (node.op == '+' || node.op == '-' || node.op == '~' || node.op == '!')) {
        return evaluation_stop(r, p, node.a)
    } elif (k == CNode.COND) {
        let c = evaluation_stop(r, p, node.a)
        return c if (c.x != STOP_NONE)
        return c_fold_node(r, p, node.a, v) ? evaluation_stop(r, p, v != 0l ? node.b : node.c) : int2(STOP_OTHER, -1)
    }
    return k == CNode.BINARY ? binary_stop(r, p, n) : int2(STOP_AT, expr_place(p, n))
}

// where clang's evaluator stops on binary operator node `n`
def private binary_stop(var r : CIr; var p : CParser; n : int) : int2 {
    let node = p.ast.nodes[n]
    var v = 0l
    let a = evaluation_stop(r, p, node.a)
    if (node.op == int(CTok.AND_AND) || node.op == int(CTok.OR_OR)) {
        let lor = node.op == int(CTok.OR_OR)
        if (a.x == STOP_NONE) {
            return int2(STOP_NONE, -1) if (c_fold_node(r, p, node.a, v) && (v != 0l) == lor)
            return evaluation_stop(r, p, node.b)
        }
        return a
    }
    return a if (a.x != STOP_NONE)
    let b = evaluation_stop(r, p, node.b)
    return b if (b.x != STOP_NONE || node.op == ',')
    if (node.op == '/' || node.op == '%') {
        var x = c_expr(r, p, n)
        let traps = x != null && ice_kind(r, x) == ICE_IF_UNEVALUATED
        delete_expr(x)
        return int2(STOP_OTHER, -1) if (traps)
    }
    // a difference of pointers into two objects, which clang's evaluator rejects with a note of its own
    let pointers = node.op == '-' && node_kind(r, p, node.a) == "ptr" && node_kind(r, p, node.b) == "ptr"
    return pointers && pointer_base(r, p, node.a) != pointer_base(r, p, node.b) ? int2(STOP_OTHER, -1) : int2(STOP_NONE, -1)
}

// the base of pointer node `n` as clang's evaluator holds it: `(BASE_NULL, 0)` for an integer cast to
// a pointer, `(BASE_OBJECT, sym)` for an address within the object named `sym`, `(BASE_UNKNOWN, n)` else
let private BASE_NULL = 0
let private BASE_OBJECT = 1
let private BASE_UNKNOWN = 2

def private pointer_base(var r : CIr; var p : CParser; n : int) : int2 {
    let node = p.ast.nodes[n]
    let k = node.kind
    if (k == CNode.PAREN || k == CNode.EXTENSION) {
        return pointer_base(r, p, node.a)
    } elif (k == CNode.CAST) {
        let from = node_type(r, p, node.b)
        return from >= 0 && is_int(r, from) ? int2(BASE_NULL, 0) : pointer_base(r, p, node.b)
    } elif (k == CNode.UNARY && node.op == '&') {
        var o = node.a
        while (p.ast.nodes[o].kind == CNode.PAREN || p.ast.nodes[o].kind == CNode.INDEX || p.ast.nodes[o].kind == CNode.MEMBER) {
            o = p.ast.nodes[o].a
        }
        return p.ast.nodes[o].kind == CNode.IDENT ? int2(BASE_OBJECT, p.ast.nodes[o].a) : int2(BASE_UNKNOWN, n)
    } elif (k == CNode.IDENT && node_kind(r, p, n) == "array") {
        return int2(BASE_OBJECT, node.a)
    } elif (k == CNode.BINARY && (node.op == '+' || node.op == '-')) {
        return pointer_base(r, p, node_kind(r, p, node.a) == "ptr" || node_kind(r, p, node.a) == "array" ? node.a : node.b)
    }
    return int2(BASE_UNKNOWN, n)
}

// whether integer node `n` holds an address cast to an integer as wide as the pointer, which clang's
// evaluator keeps as the address
def private holds_address(var r : CIr; var p : CParser; n : int) : bool {
    let node = p.ast.nodes[n]
    if (node.kind == CNode.PAREN || node.kind == CNode.EXTENSION) {
        return holds_address(r, p, node.a)
    } elif (node.kind != CNode.CAST) {
        return false
    }
    return node_kind(r, p, node.b) == "ptr" ? pointer_base(r, p, node.b).x != BASE_NULL : holds_address(r, p, node.b)
}

// the unqualified pool type of expression node `n`, -1 where it is not typed
def private node_type(var r : CIr; var p : CParser; n : int) : int {
    var x = c_expr(r, p, n)
    let t = x != null ? r.unqualified[x.t] : -1
    delete_expr(x)
    return t
}

// the kind of expression node `n`'s pool type, empty where it is not typed
def private node_kind(var r : CIr; var p : CParser; n : int) : string {
    let t = node_type(r, p, n)
    return t >= 0 ? r.pool[t].k : ""
}

// whether call node `node` calls `__builtin_expect` with two arguments
def private expect_call(var p : CParser; node : CNodeRec) : bool {
    let callee = p.ast.nodes[node.a]
    return callee.kind == CNode.IDENT && c_symbol_text(p.unit, callee.a) == "__builtin_expect" && node.b >= 0 && p.ast.nodes[node.b].next >= 0
}

// whether identifier node `n` reads a const object of static storage, whose initializer clang's
// evaluator reads though no integer constant expression may
def private reads_static_const(var r : CIr; var p : CParser; n : int) : bool {
    var x = c_expr(r, p, n)
    let read = x != null && x.e == "ref" && is_const(r, x.t) && !(r.no_address_refs?[intptr(x)] ?? true)
    delete_expr(x)
    return read
}

// pool type `t` as clang's diagnostics print it: a pointer `T *`, any other type its spelling
def private type_text(r : CIr; t : int) : string {
    let u = r.unqualified[t]
    return "{type_text(r, r.pool[u].to)} *" if (r.pool[u].k == "ptr")
    return r.pool[u].spell
}
