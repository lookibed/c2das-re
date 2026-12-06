options gen2
options indenting = 4

module c_dump public

require strings
require daslib/strings_boost
require c_ast public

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
[arch(at="ARCHITECTURE_GRAMMAR.md#c-tree-dump")]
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
[arch(at="ARCHITECTURE_GRAMMAR.md#c-tree-dump")]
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
            w |> write(" {node.kind} tok={node.tok}")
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
