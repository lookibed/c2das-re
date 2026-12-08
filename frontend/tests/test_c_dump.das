options gen2
options stack = 262144
require dastest/testing_boost public
require ../c_parser.das
require ../c_dump.das

//! `frontend/c_dump.das`: a tree's dump does not depend on the order its nodes were made in, and a
//! change to any field of any node it reaches changes it.

// expressions whose trees hold every expression node kind and most type-name kinds
let private SAMPLES = fixed_array("a.b[1]->c(2, x)-- + -y * (T)z", "(T)\{1, .x = 2, [3] = 4, [1 ... 2] = 5, \{6\}, \}",
    "sizeof(int *) ? sizeof x : _Alignof(T)", "a = b += c, \"s\" \"t\"", "__builtin_offsetof(struct S, a.b[2].c) + __builtin_va_arg(ap, int)",
    "__builtin_types_compatible_p(int, T) ?: __extension__ (int (*)[3])p", "(\{ x; \}) + __func__ + 1.5f + 'c' + (x)",
    "(void (*)(char [static const 3], ...))f", "(struct S \{ int a : 3; \} *)p", "(enum \{ A = 1 \})1",
    "(__attribute__((unused)) int)x", "(typeof(x))y", "(_Alignas(8) const int)x")

// the tree of `text` and its root, `T` declared a typedef name
def private parsed(var p : CParser; text : string) : int {
    c_parser_open_text(p, text, "t.c")
    c_declare(p, c_symbol(p.unit, "T"), CBinding.TYPEDEF)
    let e = c_expression(p)
    c_expect_end(p)
    return e
}

// `ast` with its nodes in reverse order and every node index remapped
def private reversed(ast : CAst) : CAst {
    let n = length(ast.nodes)
    var out : CAst
    out.nodes |> reserve(n)
    for (i in range(n)) {
        var node = ast.nodes[n - 1 - i]
        let fields = fixed_array(node.op, node.a, node.b, node.c, node.d)
        var moved : int[5]
        for (f in range(5)) {
            moved[f] = c_dump_is_node_field(node.kind, f) && fields[f] >= 0 ? n - 1 - fields[f] : fields[f]
        }
        node.op = moved[0]
        node.a = moved[1]
        node.b = moved[2]
        node.c = moved[3]
        node.d = moved[4]
        node.next = node.next >= 0 ? n - 1 - node.next : -1
        out.nodes |> push(node)
    }
    return <- out
}

[test(description = "a tree whose nodes are stored in reverse order dumps as the tree itself does, and a dump is the same each time")]
def test_order_free(t : T?) {
    for (text in SAMPLES) {
        var p : CParser
        let e = parsed(p, text)
        t |> success(!p.failed && e >= 0, "{text}: {p.err}")
        let dump = c_tree_dump(p.ast, e)
        t |> equal(c_tree_dump(p.ast, e), dump, text)
        var inscope back <- reversed(p.ast)
        t |> equal(c_tree_dump(back, length(p.ast.nodes) - 1 - e), dump, text)
    }
}

// the nodes the dump of `root` reaches, each once
def private reached(ast : CAst; root : int) : array<int> {
    var out : array<int>
    var seen : array<bool>
    seen |> resize(length(ast.nodes))
    var todo : array<int>
    todo |> push(root)
    while (!empty(todo)) {
        let n = todo[length(todo) - 1]
        todo |> pop()
        continue if (n < 0 || seen[n])
        seen[n] = true
        out |> push(n)
        let node = ast.nodes[n]
        let fields = fixed_array(node.op, node.a, node.b, node.c, node.d)
        for (f in range(5)) {
            if (c_dump_is_node_field(node.kind, f)) {
                todo |> push(fields[f])
            }
        }
        todo |> push(node.next)
    }
    return <- out
}

// `ast` with field `f` of node `n` changed: 0 the kind, 1 to 5 `op` .. `d`, 6 `next`, 7 `tok`, 8 `last`; a node
// index set to -1, or from -1 to a new leaf
def private flipped(ast : CAst; n, f : int) : CAst {
    var out := ast
    let leaf = c_node(out, CNode.IDENT, 0)
    var node = out.nodes[n]
    if (f == 0) {
        node.kind = node.kind == CNode.IDENT ? CNode.INT : CNode.IDENT
    } elif (f == 7) {
        node.tok++
    } elif (f == 8) {
        node.last++
    } else {
        var fields = fixed_array(node.op, node.a, node.b, node.c, node.d, node.next)
        let is_node = f == 6 || c_dump_is_node_field(node.kind, f - 1)
        let v = fields[f - 1]
        fields[f - 1] = !is_node ? v + 1 : (v >= 0 ? -1 : leaf)
        node.op = fields[0]
        node.a = fields[1]
        node.b = fields[2]
        node.c = fields[3]
        node.d = fields[4]
        node.next = fields[5]
    }
    out.nodes[n] = node
    return <- out
}

[test(description = "a change to any field - kind, op, a, b, c, d, next, tok and last - of any node the dump reaches changes the dump; last is -1 on every node but an expression or a statement")]
def test_every_field(t : T?) {
    var kinds : table<CNode; bool>
    var flips = 0
    var lasts = 0
    var decl_lasts = 0
    for (text in SAMPLES) {
        var p : CParser
        let e = parsed(p, text)
        let dump = c_tree_dump(p.ast, e)
        var inscope nodes <- reached(p.ast, e)
        for (n in nodes) {
            kinds[p.ast.nodes[n].kind] = true
            if (!c_node_has_last(p.ast.nodes[n].kind)) {
                t |> equal(p.ast.nodes[n].last, -1, "{text}: node {p.ast.nodes[n].kind} has no end")
                decl_lasts++
            }
            for (f in range(9)) {
                var inscope changed <- flipped(p.ast, n, f)
                t |> success(c_tree_dump(changed, e) != dump, "{text}: node {p.ast.nodes[n].kind} field {f}")
                flips++
                lasts += f == 8 ? 1 : 0
            }
        }
    }
    to_log(LOG_INFO, "c_tree_dump: {flips} field changes over {length(kinds)} node kinds\n")
    t |> success(length(kinds) >= 40, "{length(kinds)} node kinds")
    t |> success(lasts >= 40, "{lasts} ends")
    t |> success(decl_lasts >= 20, "{decl_lasts} declaration-side nodes")
}

// `p` over a declaration whose `aligned` argument fills `attribute_values` and whose prototype
// fills `prototype_bindings`, read by the RD parser; the side dump after it
def private side_parsed(var p : CParser) : string {
    c_parser_open_text(p, "int x __attribute__((aligned(sizeof(T)))), f(int a);", "t.c")
    c_declare(p, c_symbol(p.unit, "T"), CBinding.TYPEDEF)
    c_declaration(p)
    return c_side_dump(p)
}

// `p`'s side tables with change `k` made: one entry added, removed or changed in one table or field
def private side_changed(var p : CParser; k : int) {
    if (k < 11) {
        table_changed(p, k)
    } else {
        field_changed(p, k)
    }
}

// change `k` below 11: an entry of one table added, removed or changed
def private table_changed(var p : CParser; k : int) {
    let leaf = c_node(p.ast, CNode.IDENT, 0)
    let first = !empty(p.attribute_values) ? [for (t in keys(p.attribute_values)); t][0] : 0
    if (k == 0) {
        p.attribute_values |> erase(first)
    } elif (k == 1) {
        let v = p.attribute_values?[first] ?? -1
        p.attribute_values |> erase(first)
        p.attribute_values[first + 1] = v
    } elif (k == 2) {
        p.attribute_values[first] = leaf
    } elif (k == 3) {
        p.hint_values[1] = leaf
    } elif (k == 4) {
        p.hint_conflicts[1] = (annot = 1, col = 2, text = "x")
    } elif (k == 5) {
        p.hinted_loops[1] = int2(1, 2)
    } elif (k == 6) {
        p.open_nodes[leaf] = true
    } elif (k == 7) {
        p.prototype_bindings[0].y++
    } elif (k == 8) {
        p.prototype_bindings |> pop()
    } elif (k == 9) {
        var o = CFpOptions()
        o.reassociate = true
        p.fp_states |> push(o)
        p.fp_at[1] = length(p.fp_states) - 1
    } else {
        p.fp_pushed |> push(CFpOptions())
    }
}

// change `k` from 11: one field of the parser's state, or the tree of an attribute argument
def private field_changed(var p : CParser; k : int) {
    let first = !empty(p.attribute_values) ? [for (t in keys(p.attribute_values)); t][0] : 0
    if (k == 11) {
        p.fp.reciprocal = true
    } elif (k == 12) {
        p.fp_eval_set = true
    } elif (k == 13) {
        p.fp_state = -1
    } elif (k == 14) {
        p.refusal = "r"
    } elif (k == 15) {
        p.int128_names.x++
    } elif (k == 16) {
        p.cut.y++
    } elif (k == 17) {
        p.failed_at++
    } elif (k == 18) {
        p.held_at++
    } elif (k == 19) {
        p.decl_start++
    } elif (k == 20) {
        p.body_at++
    } elif (k == 21) {
        p.items |> push(1)
    } elif (k == 22) {
        p.prefix = true
    } elif (k == 23) {
        c_declare(p, c_symbol(p.unit, "x"), CBinding.NONE)
    } elif (k == 24) {
        c_scope_open(p)
    } else {
        p.ast.nodes[p.attribute_values?[first] ?? 0].tok++
    }
}

[test(description = "a change to any entry of any side table the parser fills, to a binding or to the open scopes, or to a node an attribute argument holds, changes the side dump")]
def test_every_side_entry(t : T?) {
    for (k in range(26)) {
        var p : CParser
        let dump = side_parsed(p)
        t |> success(length(p.attribute_values) == 1 && !empty(p.prototype_bindings), "the sample fills the tables: {dump}")
        side_changed(p, k)
        t |> success(c_side_dump(p) != dump, "change {k}")
    }
}
