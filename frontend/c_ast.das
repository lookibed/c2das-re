options gen2
options indenting = 4

module c_ast public

require strings
require daslib/strings_boost
require c_tokens public

//! The kind of a C AST node. `NODE_FORMS` holds, per kind in this order, its dump name and the
//! roles of its fields.
enum CNode {
    IDENT
    INT
    FLOAT
    CHAR
    STRING
    FUNC_NAME
    PAREN
    BINARY
    ASSIGN
    COND
    UNARY
    POSTFIX
    CAST
    SIZEOF_EXPR
    SIZEOF_TYPE
    ALIGNOF_EXPR
    ALIGNOF_TYPE
    CALL
    INDEX
    MEMBER
    COMPOUND_LITERAL
    EXTENSION
    VA_ARG
    OFFSETOF
    TYPES_COMPATIBLE
    INIT_LIST
    INIT_ITEM
    DESIG_FIELD
    DESIG_INDEX
    TYPE_NAME
    SPEC_KEYWORD
    SPEC_TYPEDEF_NAME
    SPEC_RECORD
    SPEC_ENUM
    SPEC_TYPEOF_EXPR
    SPEC_TYPEOF_TYPE
    SPEC_ALIGNAS_EXPR
    SPEC_ALIGNAS_TYPE
    ATTRIBUTE
    D_NAME
    D_POINTER
    D_ARRAY
    D_FUNCTION
    D_PAREN
    PARAM
    IDENT_PARAM
    DECL
    INIT_DECL
    ASM_LABEL
    STATIC_ASSERT
    MEMBER_DECL
    MEMBER_DECLARATOR
    ENUMERATOR
    FUNC_DEF
    UNIT
    COMPOUND
    EXPR_STMT
    NULL_STMT
    LABEL
    CASE
    DEFAULT
    IF
    SWITCH
    WHILE
    DO
    FOR
    GOTO
    CONTINUE
    BREAK
    RETURN
    STMT_EXPR
    ASM
    ASM_OPERAND
    SPEC_ATOMIC_TYPE
}

//! Per node kind, its dump name and the roles of `op`, `a`, `b`, `c`, `d`: `-` unused, `n` a node
//! (-1 none), `l` a list (its first node, the rest chained by `next`; -1 empty), `a` a list of
//! attributes, written only when it is not empty, `s` a symbol (-1
//! none), `t` a token, `k` a token kind, `i` an integer, `r` a token range (`a` the first token,
//! `b` the last, dumped as the bytes between them).
let NODE_FORMS <- fixed_array(
    ("ident", "-s---"),             // the name
    ("int", "-t---"),
    ("float", "-t---"),
    ("char", "-t---"),
    ("string", "-ti--"),            // the first literal, the count of adjacent literals
    ("func_name", "-t---"),
    ("paren", "-n---"),
    ("binary", "knn--"),            // the operator (`,` included), the operands; its token in `c`
    ("assign", "knn--"),            // the operator, the operands; its token in `c`
    ("cond", "-nnn-"),              // the condition, the value if true (-1 for GNU `?:`), if false
    ("unary", "kn---"),
    ("postfix", "kn---"),           // the operator, the operand; its token in `c`
    ("cast", "-nn--"),              // the type name, the operand
    ("sizeof_expr", "-n---"),
    ("sizeof_type", "-n---"),
    ("alignof_expr", "kn---"),      // `_Alignof` or `__alignof__`, the operand
    ("alignof_type", "kn---"),
    ("call", "-nl--"),              // the callee, the arguments
    ("index", "-nn--"),
    ("member", "kns--"),            // `.` or `->`, the record, the member; its token in `c`
    ("compound_literal", "-nn--"),  // the type name, the initializer list
    ("extension", "-n---"),
    ("va_arg", "-nn--"),            // the `va_list`, the type name
    ("offsetof", "-nl--"),          // the type name, the designators
    ("types_compatible", "-nn--"),
    ("init_list", "-l---"),
    ("init", "-ln--"),              // the designators, the initializer
    ("field", "-s---"),
    ("index_desig", "-nn--"),       // the index, the GNU range's last index
    ("type_name", "-ln--"),         // the specifiers, the abstract declarator
    ("spec", "k----"),
    ("typedef_name", "-s---"),
    ("record", "ksila"),            // `struct` or `union`, the tag, 1 with a body, the members, the attributes
    ("enum", "-sila"),              // the tag, 1 with a body, the enumerators, the attributes
    ("typeof_expr", "-n---"),
    ("typeof_type", "-n---"),
    ("alignas_expr", "-n---"),
    ("alignas_type", "-n---"),
    ("attribute", "-r---"),         // `__attribute__((...))`, its tokens
    ("d_name", "-s---"),
    ("d_pointer", "-nl--"),         // the inner declarator, the qualifiers and attributes
    ("d_array", "innl-"),           // 1 `static`, 2 `[*]`; the inner declarator, the size, the qualifiers
    ("d_function", "inl--"),        // 1 variadic, 2 an identifier list; the inner declarator, the parameters;
    //                                 `c`, `d`, not dumped: its prototype scope's run of `prototype_bindings`
    ("d_paren", "-nl--"),           // the inner declarator, the attributes
    ("param", "-lna-"),             // the specifiers, the declarator, the attributes after it
    ("ident_param", "-s---"),       // a name of an old-style identifier list; `b`, not dumped, the
    //                                 declarator of a definition's declaration list that types it
    ("decl", "ill--"),              // 1 after `__extension__`; the specifiers, the init-declarators
    ("init_decl", "-nnna"),         // the declarator, the initializer, the asm label, the attributes
    ("asm_label", "-n---"),         // the string literal
    ("static_assert", "-nn--"),     // the condition, the message
    ("member_decl", "ill--"),       // 1 after `__extension__`; the specifiers, the members (none: anonymous)
    ("member", "-nna-"),            // the declarator (- for an unnamed bit-field), the width, the attributes
    ("enumerator", "-sna-"),        // the name, the value, the attributes
    ("func_def", "ilnln"),          // 1 after `__extension__`; the specifiers, the init-declarator, the
    //                                 old-style declarations, the body
    ("unit", "-l---"),              // the external declarations
    ("compound", "-l---"),          // the declarations and statements
    ("expr_stmt", "-n---"),
    ("null", "----a"),              // `;`, the attributes before it
    ("label", "-sn-a"),             // the name, the statement (- at a block's end), the attributes after `:`
    ("case", "-nnn-"),              // the value, the GNU range's last value, the statement
    ("default", "-n---"),           // the statement
    ("if", "-nnn-"),                // the condition, the statement, the `else` statement
    ("switch", "-nn--"),            // the controlling expression, the statement
    ("while", "-nn--"),             // the condition, the statement
    ("do", "-nn--"),                // the statement, the condition
    ("for", "-nnnn"),               // the declaration or expression, the condition, the step, the statement
    ("goto", "-s---"),              // the label
    ("continue", "-----"),
    ("break", "-----"),
    ("return", "-n---"),
    ("stmt_expr", "-n---"),         // GNU `({ ... })`, its compound statement
    ("asm", "inlll"),               // 1 `volatile`, 2 `inline`; the template, outputs, inputs, clobbers (strings)
    ("asm_operand", "-snn-"),       // the `[name]` (- for none), the constraint, the expression
    ("atomic_type", "-n---"))       // `_Atomic ( type-name )`, the type name

//! One node: its kind, its fields by `NODE_FORMS`, the next node of the list it is in, `tok`, the
//! token it starts at, which places it, and `last`, the token an expression or a statement ends at
//! as clang's range ends it (a statement's `;` outside it, but the `;` of an empty statement), -1 on
//! every other node (`c_node_has_last`).
struct CNodeRec {
    kind : CNode
    op : int
    a : int
    b : int
    c : int
    d : int
    next : int
    tok : int
    last : int = -1
    depth : int     //!< the depth of the expression it is (`c_expr_depth`), 0 for a node of no expression
}

//! A node of `kind` is an expression or a statement: the nodes `CNodeRec.last` is defined for.
def c_node_has_last(kind : CNode) : bool {
    return (int(kind) <= int(CNode.TYPES_COMPATIBLE) || kind == CNode.INIT_LIST
        || (int(kind) >= int(CNode.COMPOUND) && int(kind) <= int(CNode.ASM)))
}

//! A tree: its nodes in one array, each referring to others by index.
struct CAst {
    nodes : array<CNodeRec>
}

//! A new node of `kind` that starts at token `tok`: every field -1, `op` 0.
def c_node(var ast : CAst; kind : CNode; tok : int) : int {
    ast.nodes |> push(unsafe(CNodeRec(uninitialized kind = kind, op = 0, a = -1, b = -1, c = -1, d = -1, next = -1, tok = tok, last = -1, depth = 0)))  // nolint:STYLE024 - the uninitialized form needs unsafe (error 31031); the rule does not see it
    return length(ast.nodes) - 1
}

//! A list under construction: its first and last node, -1 when empty.
struct CList {
    head : int = -1
    tail : int = -1
}

//! Node `n`, and the nodes chained after it, appended to `list`; -1 appends nothing.
def c_append(var ast : CAst; var list : CList; n : int) {
    return if (n < 0)
    if (list.head < 0) {
        list.head = n
    } else {
        ast.nodes[list.tail].next = n
    }
    var last = n
    while (ast.nodes[last].next >= 0) {
        last = ast.nodes[last].next
    }
    list.tail = last
}

//! one step of a dump: a node to write, or `text` when it is not empty
struct private DumpStep {
    node : int
    text : string
}

//! the text of a scalar field of `node` whose role is `role` and value `v`
def private field_text(var unit : CUnit; node : CNodeRec; role, v : int) : string {
    if (role == 'k') {
        return c_kind_name(v)
    } elif (role == 's') {
        return v < 0 ? "-" : c_symbol_text(unit, v)
    } elif (role == 'i') {
        return "{v}"
    } elif (role == 't') {
        let count = node.kind == CNode.STRING ? node.b : 1
        return join([for (k in range(count)); c_spelling(unit, v + k)], " ")
    }
    return c_range_text(unit, v, node.b)
}

//! The tree under node `n` as one line: `(<name> <fields>)`, a missing node `-`, a list `[...]`;
//! `places` writes `@<line>:<col>` after each name. The walk keeps its own stack, so a tree of any
//! depth costs no recursion.
[arch(at="ARCHITECTURE_PARSER.md#c-ast")]
def c_dump(ast : CAst; var unit : CUnit; n : int; places : bool = false) : string {
    return build_string() $(var w) {
        var steps : array<DumpStep>
        var members : array<int>
        steps |> push(DumpStep(node = n))
        while (!empty(steps)) {
            let step = steps[length(steps) - 1]
            steps |> pop()
            if (!empty(step.text)) {
                w |> write(step.text)
                continue
            } elif (step.node < 0) {
                w |> write("-")
                continue
            }
            let node = ast.nodes[step.node]
            let form = NODE_FORMS[int(node.kind)]
            w |> write("(")
            w |> write(form._0)
            if (places) {
                let tok = unit.toks[node.tok]
                w |> write("@{tok.line}:{tok.col}")
            }
            steps |> push(DumpStep(node = -1, text = ")"))
            var roles : int[5]
            for (role, i in form._1, count()) {
                roles[i] = role
            }
            let fields = fixed_array(node.op, node.a, node.b, node.c, node.d)
            for (back in range(5)) {
                let i = 4 - back
                let role = roles[i]
                let v = fields[i]
                if (role == '-' || (role == 'i' && node.kind == CNode.STRING) || (role == 'a' && v < 0)) {
                    continue
                } elif (role == 'n') {
                    steps |> push(DumpStep(node = v))
                } elif (role == 'l' || role == 'a') {
                    members |> clear()
                    var k = v
                    while (k >= 0) {
                        members |> push(k)
                        k = ast.nodes[k].next
                    }
                    steps |> push(DumpStep(node = -1, text = "]"))
                    for (m in range(length(members))) {
                        steps |> push(DumpStep(node = members[length(members) - 1 - m]))
                        if (m + 1 < length(members)) {
                            steps |> push(DumpStep(node = -1, text = " "))
                        }
                    }
                    steps |> push(DumpStep(node = -1, text = "["))
                } else {
                    steps |> push(DumpStep(node = -1, text = field_text(unit, node, role, v)))
                }
                steps |> push(DumpStep(node = -1, text = " "))
            }
        }
    }
}
