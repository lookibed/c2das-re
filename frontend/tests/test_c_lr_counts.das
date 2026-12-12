options gen2
options stack = 262144
require dastest/testing_boost public
require strings
require daslib/enum_trait
require daslib/fio
require daslib/strings_boost
require daslib/apply
require bison/bison_parser
require ../c_grammar.das
require ../c_dump.das
require ../c_defines.das
require ../pp_eval.das

//! The LR driver's operation counts over one fixture unit of the repository, pinned exactly: the
//! grammar's `counted` twin `c_lr_parse_counted` reads the unit, so a change of the driver or of the
//! grammar that adds work per token changes a total here.

// the fixture: a whole C file of the converter's tests, read through the preprocessor with the own
// headers and the linux predefines
let private FIXTURE = "converter/tests/fixtures/p5_lua_exprs.c"

// one read of the fixture: its tree's dump, and with `counted` the counts the read adds to the
// twin's global context, by counter name
struct private UnitRead {
    tree : string
    counts : table<string; int64>
}

def private read_unit(path : string; counted : bool) : UnitRead {
    var out : UnitRead
    var error = ""
    let predefines <- read_predefined(predefined_path("linux"), error)
    out.tree = error
    return <- out if (!empty(error))
    var provider = new PpFioProvider()
    var p : CLrParser
    p.counted = counted
    c_parser_open_source(p.lexer.cp, provider, path, predefines, [own_include_dir()], false, -1l, features_path("linux"), 0)
    let before = c_lr_parse_counted_counts()
    let u = c_lr_unit(p)
    let after = c_lr_parse_counted_counts()
    out.tree = p.lexer.cp.failed ? "error: {p.lexer.cp.err}" : c_tree_dump(p.lexer.cp.ast, u)
    for (c in each(BisonCount.turns)) {
        break if (c == BisonCount.total)
        out.counts |> insert("{c}", after[int(c)] - before[int(c)])
    }
    return <- out
}

[test(description = "the LR driver's operation counts over one fixture unit (converter/tests/fixtures/p5_lua_exprs.c through the preprocessor), read by the counted twin on a warm context, are pinned exactly - no production test, no stack growth and no refusal among them, every declaration ending before the token after it (ends_before) - and the twin's tree equals the plain parse's")]
def test_c_lr_counts(t : T?) {
    let plain <- read_unit(FIXTURE, false)
    t |> success(!starts_with(plain.tree, "error: "), slice(plain.tree, 0, 300))
    read_unit(FIXTURE, true)
    let got <- read_unit(FIXTURE, true)
    t |> equal(got.tree, plain.tree)
    let want <- {
        "turns" => 12610l, "defred_reads" => 2987l, "defaulted_reads" => 5434l, "lexer_calls" => 2528l,
        "action_reads" => 9704l, "shifts" => 2446l, "reductions" => 10001l, "free_units" => 4806l,
        "action_calls" => 5195l, "goto_reads" => 10001l, "dispatch_tests" => 0l, "state_writes" => 12447l,
        "token_writes" => 2446l, "token_reads" => 1814l, "value_reads" => 4888l, "value_writes" => 5195l,
        "saved_writes" => 2902l, "stack_grows" => 0l, "refusals" => 0l, "accepts" => 82l,
        "ends_before" => 81l, "room_resets" => 0l
    }
    t |> equal(length(got.counts), length(want))
    for (k, v in keys(want), values(want)) {
        t |> equal(got.counts?[k] ?? -1l, v, k)
    }
}

[test(description = "the lexer adapter c_lr.das carries `options solid_context = true`, so every read of its module-level tables (SCAN_CLASS, NEST_GROUP, NODE_ENDS, ...) on the per-token path is a read at the table's fixed offset, not a lookup by name hash")]
def test_c_lr_solid_context(t : T?) {
    let lines <- split(fread("frontend/c_lr.das"), "\n")
    t |> success(find_index(lines, "options solid_context = true") >= 0, "frontend/c_lr.das has no `options solid_context = true` line")
}

// the lines of the body of the frontend/c_lr.das function whose definition starts `head` that contain `text`; -1
// when c_lr.das defines no such function
def private body_lines_with(head, text : string) : int {
    let lines <- split(fread("frontend/c_lr.das"), "\n")
    let at = find_index_if(lines) $(line) => line |> starts_with(head)
    return -1 if (at < 0)
    var found = 0
    for (i in range(at + 1, length(lines))) {
        break if (lines[i] == "}")
        found += find(lines[i], text) >= 0 ? 1 : 0
    }
    return found
}

[test(description = "c_lr_scan, the driver's lexer, does not call itself: it rereads in its own loop, so it is on no call cycle and the inliner splices its private callees (levels_at, statement_token, statement_slot, ...) into it")]
def test_c_lr_scan_not_recursive(t : T?) {
    t |> equal(body_lines_with("def c_lr_scan(", "c_lr_scan("), 0, "lines of c_lr_scan's body that call c_lr_scan")
}

[test(description = "c_lr_scan binds the token it reads by reference (`let tk & = unsafe(lx.cp.unit.toks[t])`), not as a copy of the whole CToken once per token")]
def test_c_lr_scan_token_by_reference(t : T?) {
    t |> equal(body_lines_with("def c_lr_scan(", "let tk = "), 0, "lines of c_lr_scan's body that copy the token")
    t |> equal(body_lines_with("def c_lr_scan(", "let tk & = unsafe(lx.cp.unit.toks[t])"), 1, "lines of c_lr_scan's body that bind the token by reference")
}

// the parsers' sources that build tree nodes and node lists
let private NODE_BUILDERS = fixed_array("frontend/c_ast.das", "frontend/c_parser.das", "frontend/c_lr.das", "frontend/c_grammar.das")

[test(description = "every CNodeRec and every CList given its head and tail is built in the uninitialized form with each field set (`unsafe(CNodeRec(uninitialized ...))`), which makes no call: the named form calls the struct's initializer first, because `last` and `head` / `tail` carry field defaults - once per node on both parsers' hottest path")]
def test_node_builders_make_no_call(t : T?) {
    for (path in NODE_BUILDERS) {
        for (line in split(fread(path), "\n")) {
            let named = (find(line, "CNodeRec(") >= 0 && find(line, "CNodeRec(uninitialized") < 0) || find(line, "CList(head") >= 0
            t |> success(!named, "{path}: {trim(line)}")
        }
    }
}

// the field names of a value's struct, in declaration order
def private field_names(value) : array<string> {
    var names : array<string>
    apply(value) $(name, field) {
        names |> push(name)
    }
    return <- names
}

// each of `names` is set by builder line `line` of file `path`
def private fields_set(t : T?; path, line : string; names : array<string>) {
    for (name in names) {
        t |> success(find(line, " {name} = ") >= 0, "{path}: field `{name}` not set in {trim(line)}")
    }
}

[test(description = "every uninitialized-form builder of a CNodeRec or a CList in the parsers' sources names each field the struct has (DB-078): a field added to the struct and left out of a builder - whose value would be whatever the memory held - fails here, naming the line")]
def test_node_builders_set_every_field(t : T?) {
    var inscope node_fields <- field_names(CNodeRec())
    var inscope list_fields <- field_names(CList())
    t |> success(!empty(node_fields) && !empty(list_fields), "the structs' fields read: {node_fields} {list_fields}")
    var builders = 0
    for (path in NODE_BUILDERS) {
        for (line in split(fread(path), "\n")) {
            let node = find(line, "CNodeRec(uninitialized") >= 0
            let list = find(line, "CList(uninitialized") >= 0
            continue if (!node && !list)
            builders++
            if (node) {
                fields_set(t, path, line, node_fields)
            } else {
                fields_set(t, path, line, list_fields)
            }
        }
    }
    t |> equal(builders, 6, "the uninitialized-form builder lines of c_ast.das, c_parser.das, c_lr.das and c_grammar.das")
}

// the string literals between double quotes on line `line`
def private quoted(line : string) : array<string> {
    var out : array<string>
    let parts <- split(line, "\"")
    for (i in range(length(parts))) {
        if (i % 2 == 1) {
            out |> push(parts[i])
        }
    }
    return <- out
}

[test(description = "every grammar item string c_lr.das matches - whole, or as a prefix ending in a space - is an item of the grammar's state table, and every symbol it looks for after a kernel item's dot (`kernel_names`) stands after one: renaming a production or a symbol fails here, where the adapter would otherwise word an error otherwise with no compile error (review A-F7)")]
def test_lr_item_literals(t : T?) {
    var items : table<string; bool>
    for (s in range(c_lr_state_count())) {
        var inscope kernel <- invoke(c_lr_state_kernel, s)
        for (item in kernel) {
            items |> insert(item, true)
        }
    }
    t |> success(!empty(items), "the state table is read")
    var checked = 0
    for (line in split(fread("frontend/c_lr.das"), "\n")) {
        var inscope strings <- quoted(line)
        for (q in strings) {
            if (find(q, " ::= ") >= 0) {
                checked++
                let prefix = ends_with(q, " ")
                var found = false
                for (item in keys(items)) {
                    found = found || (prefix ? starts_with(item, q) : item == q)
                }
                t |> success(found, "c_lr.das matches the item `{q}`, which no state holds")
            } elif (find(line, "kernel_names(") >= 0 && find(q, " ") < 0 && !empty(q)) {
                checked++
                var found = false
                for (item in keys(items)) {
                    found = found || find(item, " . {q}") >= 0
                }
                t |> success(found, "c_lr.das looks for `{q}` after a kernel item's dot, which no item holds there")
            }
        }
    }
    t |> success(checked >= 10, "literals checked: {checked}")
}

[test(description = "decl_scan is on no call cycle: members_token answers OPENER_AGAIN after it pushes a member's declaration bracket and decl_scan reads the token again in its own loop, so the inliner considers decl_scan's callees")]
def test_decl_scan_not_on_cycle(t : T?) {
    t |> equal(body_lines_with("def private members_token(", "decl_scan("), 0, "lines of members_token's body that call decl_scan")
    t |> equal(body_lines_with("def private decl_scan(", "decl_scan("), 0, "lines of decl_scan's body that call decl_scan")
}
