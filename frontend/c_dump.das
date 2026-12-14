options gen2
options indenting = 4

module c_dump public

require strings
require daslib/strings_boost
require c_ast public
require c_parser

//! one step of the tree dump: a node to write under `slot` at `depth`
struct private TreeStep {
    node : int
    depth : int
    slot : string
}

//! The field of a node kind whose value is a node index that points across the tree rather than
//! down it: `ident_param`'s `b`, the declarator that types it. It dumps as that node's kind and
//! token, never as its index.
def private is_cross_ref(kind : CNode; field : int) : bool => kind == CNode.IDENT_PARAM && field == 2

//! Field `field` (0 `op`, 1 `a` .. 4 `d`) of a node of `kind` holds a node index: a node, a list's
//! first node or an attribute list, by `NODE_FORMS`.
[arch(at="ARCHITECTURE_TREE_DUMP.md#c-tree-dump")]
def c_dump_is_node_field(kind : CNode; field : int) : bool {
    let role = role_of(kind, field)
    return role == 'n' || role == 'l' || role == 'a'
}


//! the role `NODE_FORMS` gives field `field` of a node of `kind`
[arch(at="ARCHITECTURE_GRAMMAR.md#c-grammar-charters")]
def private role_of(kind : CNode; field : int) : int {
    var role = 0
    peek_data(NODE_FORMS[int(kind)]._1) $(bytes) {
        role = int(bytes[field])
    }
    return role
}

//! the value of field `field` of `node`
def private field_value(node : CNodeRec; field : int) : int {
    if (field == 0) {
        return node.op
    } elif (field == 1) {
        return node.a
    } elif (field == 2) {
        return node.b
    } elif (field == 3) {
        return node.c
    }
    return node.d
}

let private FIELD_NAMES = fixed_array("op", "a", "b", "c", "d")

//! The complete dump of the tree under node `root`: one node per line, its slot, kind, token and
//! every field, a field holding a node index written `*` with the node on the lines after it, a
//! list `[<count>]` with its members after it; the node indices themselves are never written, so two
//! equal trees whose nodes were made in a different order dump alike. A `next` set on a node no list
//! holds is written `next=!`; a node index out of range `!<index>`, a node met twice `cycle`.
[arch(at="ARCHITECTURE_TREE_DUMP.md#c-tree-dump")]
def c_tree_dump(ast : CAst; root : int) : string {
    return build_string() $(var w) {
        var steps : array<TreeStep>
        var seen : array<bool>
        seen |> resize(length(ast.nodes))
        var members : array<int>
        steps |> push(TreeStep(node = root, depth = 0, slot = "root"))
        while (!empty(steps)) {
            let step = steps[length(steps) - 1]
            steps |> pop()
            for (_ in range(step.depth)) {
                w |> write("  ")
            }
            w |> write(step.slot)
            if (step.node < 0) {
                w |> write(" -\n")
                continue
            } elif (step.node >= length(ast.nodes)) {
                w |> write(" !{step.node}\n")
                continue
            } elif (seen[step.node]) {
                w |> write(" cycle\n")
                continue
            }
            seen[step.node] = true
            let node = ast.nodes[step.node]
            w |> write(" {node.kind} tok={node.tok} last={node.last}")
            let in_list = step.slot |> ends_with("]")
            if (!in_list && node.next >= 0) {
                w |> write(" next=!")
            }
            for (field in range(5)) {
                let v = field_value(node, field)
                w |> write(" {FIELD_NAMES[field]}=")
                if (is_cross_ref(node.kind, field)) {
                    w |> write(v >= 0 && v < length(ast.nodes) ? "ref({ast.nodes[v].kind}@{ast.nodes[v].tok})" : "{v}")
                } elif (!c_dump_is_node_field(node.kind, field)) {
                    w |> write(v)
                } elif (v < 0) {
                    w |> write("-")
                } else {
                    w |> write("*")
                }
            }
            w |> write("\n")
            for (back in range(5)) {
                let field = 4 - back
                let v = field_value(node, field)
                continue if (!c_dump_is_node_field(node.kind, field) || v < 0)
                let role = role_of(node.kind, field)
                if (role == 'n') {
                    steps |> push(TreeStep(node = v, depth = step.depth + 1, slot = FIELD_NAMES[field]))
                    continue
                }
                members |> clear()
                var k = v
                while (k >= 0 && k < length(ast.nodes) && length(members) <= length(ast.nodes)) {
                    members |> push(k)
                    k = ast.nodes[k].next
                }
                if (k >= 0) {
                    members |> push(k)
                }
                for (m in range(length(members))) {
                    let i = length(members) - 1 - m
                    steps |> push(TreeStep(node = members[i], depth = step.depth + 1, slot = "{FIELD_NAMES[field]}[{i}]"))
                }
            }
        }
    }
}

//! the keys of `tab`, ascending
def private sorted_keys(tab : table<int; auto(V)>) : array<int> {
    var out <- [for (k in keys(tab)); k]
    sort(out)
    return <- out
}

//! The dump of every table and field the parser fills beside the tree, index-free as the tree's: an
//! `aligned`/`vector_size` argument's or a loop count's node dumped as a tree under its token, an open
//! node as `kind@tok`, sorted, the floating-point options a place names written out, and the
//! prototype bindings, the hints' tokens, the refusal and the error places as they are; then the
//! binding of every symbol bound to more than `NONE` - of a reading that completed - and the count of
//! scopes open.
[arch(at="ARCHITECTURE_TREE_DUMP.md#c-tree-dump")]
def c_side_dump(p : CParser) : string {
    return build_string() $(var w) {
        for (t in sorted_keys(p.attribute_values)) {
            w |> write("attribute_value tok={t}\n{c_tree_dump(p.ast, p.attribute_values?[t] ?? -1)}")
        }
        for (t in sorted_keys(p.hint_values)) {
            w |> write("hint_value tok={t}\n{c_tree_dump(p.ast, p.hint_values?[t] ?? -1)}")
        }
        for (t in sorted_keys(p.hint_conflicts)) {
            let c = p.hint_conflicts?[t] ?? (annot = 0, col = 0, text = "")
            w |> write("hint_conflict tok={t} annot={c.annot} col={c.col} {c.text}\n")
        }
        for (t in sorted_keys(p.hinted_loops)) {
            w |> write("hinted_loop tok={t} {p.hinted_loops?[t] ?? int2(-1, -1)}\n")
        }
        var open <- [for (n in keys(p.open_nodes)); n >= 0 && n < length(p.ast.nodes) ? "{p.ast.nodes[n].kind}@{p.ast.nodes[n].tok}" : "!{n}"]
        sort(open)
        for (o in open) {
            w |> write("open {o}\n")
        }
        for (b in p.prototype_bindings) {
            w |> write("prototype_binding {b}\n")
        }
        for (t in sorted_keys(p.fp_at)) {
            w |> write("fp_at tok={t} {c_fp_at(p, t)}\n")
        }
        for (o in p.fp_pushed) {
            w |> write("fp_pushed {o}\n")
        }
        w |> write("fp {p.fp} eval_set={p.fp_eval_set} state={p.fp_state}\n")
        w |> write("refusal={p.refusal} int128={p.int128_names} cut={p.cut} failed_at={p.failed_at} held_at={p.held_at}\n")
        w |> write("decl_start={p.decl_start} body_at={p.body_at} items={p.items} prefix={p.prefix}\n")
        for (sym in range(p.failed ? 0 : length(p.scopes.binding))) {
            let binding = c_binding(p, sym)
            if (binding != CBinding.NONE) {
                w |> write("binding {sym}={binding}\n")
            }
        }
        w |> write("scopes={length(p.scopes.marks)}\n")
    }
}

//! The typedef-name table over every identifier of the unit: `1` where it binds a typedef name.
def c_typedef_table(p : CParser) : string {
    return build_string() $(var w) {
        for (tok in p.unit.toks) {
            if (tok.kind == int(CTok.IDENTIFIER)) {
                w |> write(c_is_typedef(p, tok.sym) ? "1" : "0")
            }
        }
    }
}

//! The whole text of a reading by `read` that left `p` failed or with the unit `u`: the tree or the
//! error, the end cursor, the typedef-name table and the side tables, and after an error the prefix
//! Dumper C re-reads (`c_parse_prefix` under the dialect `msvc` names) by `read`, its tree and its
//! side tables.
[arch(at="ARCHITECTURE_TREE_DUMP.md#c-tree-dump")]
def c_reading_dump(var p : CParser; u : int; msvc : bool; read : block<(var q : CParser) : int>) : string {
    let head = p.failed ? "error: {p.err}" : c_tree_dump(p.ast, u)
    let text = "{head}\nend={p.pos}\ntable={c_typedef_table(p)}\n{c_side_dump(p)}"
    return text if (!p.failed)
    var side = ""
    let prefix = c_parse_prefix(p, msvc) $(var q) {
        let at = invoke(read, q)
        side = q.failed ? "error: {q.err}\n{c_side_dump(q)}" : c_side_dump(q)
        return at
    }
    let tree = prefix >= 0 ? c_tree_dump(p.ast, prefix) : "none\n"
    return "{text}prefix:\n{tree}{side}"
}
