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

// `ast` with field `f` of node `n` changed: 0 the kind, 1 to 5 `op` .. `d`, 6 `next`, 7 `tok`; a node
// index set to -1, or from -1 to a new leaf
def private flipped(ast : CAst; n, f : int) : CAst {
    var out := ast
    let leaf = c_node(out, CNode.IDENT, 0)
    var node = out.nodes[n]
    if (f == 0) {
        node.kind = node.kind == CNode.IDENT ? CNode.INT : CNode.IDENT
    } elif (f == 7) {
        node.tok++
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

[test(description = "a change to any field - kind, op, a, b, c, d, next, tok - of any node the dump reaches changes the dump")]
def test_every_field(t : T?) {
    var kinds : table<CNode; bool>
    var flips = 0
    for (text in SAMPLES) {
        var p : CParser
        let e = parsed(p, text)
        let dump = c_tree_dump(p.ast, e)
        var inscope nodes <- reached(p.ast, e)
        for (n in nodes) {
            kinds[p.ast.nodes[n].kind] = true
            for (f in range(8)) {
                var inscope changed <- flipped(p.ast, n, f)
                t |> success(c_tree_dump(changed, e) != dump, "{text}: node {p.ast.nodes[n].kind} field {f}")
                flips++
            }
        }
    }
    to_log(LOG_INFO, "c_tree_dump: {flips} field changes over {length(kinds)} node kinds\n")
    t |> success(length(kinds) >= 40, "{length(kinds)} node kinds")
}
