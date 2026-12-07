options gen2
options indenting = 4

module c_macros public

require strings
require daslib/strings_boost
require c_types public
require pp_record public

//! The C-IR's macro fields from the expansion record (`ARCHITECTURE_MACROS.md`): `fn_macro` on an
//! expression or a statement a function-like macro of the program expands to whole, `macro_args` on
//! each topmost copy of an argument of such an expansion, and the unit's `macros` table
//! (`docs/c-ir-spec.md` section 6.3).

// a stretch of tokens `lo` to `hi` as one key
def private span_key(lo, hi : int) : int64 => (int64(lo) << 32l) | int64(uint(hi))

// the call an expansion of call `call` is nested in: the call whose body wrote it, else the call
// whose argument wrote it; -1 for an outermost call
def private enclosing(pp : Preprocessor; call : int) : int {
    let c & = unsafe(pp.expansion.calls[call])
    return c.parent >= 0 ? c.parent : c.arg_of
}

// whether the C-IR marks call `call` as a function-like expansion: not a call of a directive's
// line, its macro one the C-IR marks, defined in a program file, and its outermost call written in one
[arch(at="ARCHITECTURE_MACROS.md#c-macros-runs")]
def private call_kind(var r : CTypes; unit : CUnit; call : int) : int {
    let pp & = unsafe(unit.pp)
    let c & = unsafe(pp.expansion.calls[call])
    return 0 if (c.in_line || !pp_macro_markable(pp, c.macro))
    let mac & = unsafe(pp.macros[c.macro])
    let top & = unsafe(pp.expansion.calls[c.outer].name)
    return 0 if (mac.file < 0 || top.file < 0 || !c_in_program(r, unit, pp.files[mac.file].name) || !c_in_program(r, unit, pp.files[top.file].name))
    return C_MARK_FN
}

// what the C-IR names of call `call` (`call_kind`), asked once
def private kind_of(var r : CTypes; unit : CUnit; call : int) : int {
    if (r.macro_marks.kinds[call] < 0) {
        r.macro_marks.kinds[call] = call_kind(r, unit, call)
    }
    return r.macro_marks.kinds[call]
}

// whether call `a` is to be listed before call `b` on one node: `a` encloses `b`, or below the
// call enclosing both, `a`'s branch is the body's call and `b`'s an argument's, or both are one
// kind and `a`'s was read first
def private outer_first(pp : Preprocessor; a, b : int) : bool {
    var at = enclosing(pp, b)
    while (at >= 0) {
        return true if (at == a)
        at = enclosing(pp, at)
    }
    at = enclosing(pp, a)
    while (at >= 0) {
        return false if (at == b)
        at = enclosing(pp, at)
    }
    // the branches of the nearest call enclosing both
    var pa = a
    while (pa >= 0) {
        let up = enclosing(pp, pa)
        var pb = b
        while (pb >= 0) {
            let up_b = enclosing(pp, pb)
            if (up_b == up) {
                let body_a = pp.expansion.calls[pa].parent == up && up >= 0
                let body_b = pp.expansion.calls[pb].parent == up && up >= 0
                return body_a if (body_a != body_b)
                return pa < pb
            }
            pb = up_b
        }
        pa = up
    }
    return a < b
}

// the runs of the unit's tokens each call the C-IR marks holds, in token order
def private collect_runs(var r : CTypes; var p : CParser) {
    var mk & = unsafe(r.macro_marks)
    var pp & = unsafe(p.unit.pp)
    var open : array<int>
    open |> resize(length(pp.expansion.calls))
    for (o in open) {
        o = -1
    }
    var holders : array<int>
    holders |> reserve(16)
    for (t in range(length(p.unit.toks))) {
        let tok & = unsafe(p.unit.toks[t])
        continue if (tok.made_by < 0 && tok.copy == 0)
        holders |> clear()
        pp_each_holder(pp, tok.made_by, tok.copy) $(h) {
            if (!has_value(holders, h)) {
                holders |> push(h)
            }
        }
        for (h in holders) {
            continue if (kind_of(r, p.unit, h) == 0)
            let at = open[h]
            if (at >= 0 && mk.runs[at].hi == t - 1) {
                mk.runs[at].hi = t
            } else {
                open[h] = length(mk.runs)
                mk.runs |> push(CMacroRun(call = h, lo = t, hi = t))
            }
        }
    }
}

//! Read the unit's expansion record into `r.macro_marks`: each call the C-IR may mark and the runs
//! of the unit's tokens its expansion holds, by stretch, the outermost call first. A unit read
//! with no macro expansion has none.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-runs")]
def c_macros_open(var r : CTypes; var p : CParser) {
    var mk & = unsafe(r.macro_marks)
    mk.on = false
    mk.runs |> clear()
    mk.by_span |> clear()
    mk.of_call |> clear()
    mk.kinds |> clear()
    mk.spans |> clear()
    mk.sites = 0
    return if (p.unit.pp.expansion == null)
    var pp & = unsafe(p.unit.pp)
    mk.on = true
    mk.kinds |> resize(length(pp.expansion.calls))
    for (i in range(length(mk.kinds))) {
        mk.kinds[i] = -1
    }
    collect_runs(r, p)
    for (i in range(length(mk.runs))) {
        let run = mk.runs[i]
        let key = span_key(run.lo, run.hi)
        if (!key_exists(mk.by_span, key)) {
            mk.by_span[key] <- array<int>()
        }
        var list & = unsafe(mk.by_span[key])
        var at = length(list)
        list |> push(i)
        while (at > 0 && outer_first(pp, run.call, mk.runs[list[at - 1]].call)) {
            list[at] = list[at - 1]
            list[at - 1] = i
            at--
        }
        if (!key_exists(mk.of_call, run.call)) {
            mk.of_call[run.call] <- array<int>()
        }
        mk.of_call[run.call] |> push(i)  // nolint:PERF006 - one short list per call, its runs in token order
    }
}

//! Expression node `n` is being built: its stretch is the expressions' under it to look at.
def c_macros_enter(var r : CTypes; p : CParser; n : int) {
    if (r.macro_marks.on) {
        r.macro_marks.spans |> push(int2(p.ast.nodes[n].tok, p.ast.nodes[n].last))
    }
}

//! The expressions under the node being built are built.
def c_macros_leave(var r : CTypes) {
    if (r.macro_marks.on) {
        r.macro_marks.spans |> pop()
    }
}

//! A node with no expression under it built as `x` (a callee's name, an initializer's string or
//! list), as `c_expr` builds one: entered, left and marked.
def c_macros_leaf(var r : CTypes; var p : CParser; n : int; var x : CirExpr?) {
    c_macros_enter(r, p, n)
    c_macros_leave(r)
    c_macros_expr(r, p, n, x)
}

// the site id of run `at`, handed out at its first use
def private site_of(var mk : CMacroMarks; at : int) : int {
    if (mk.runs[at].site < 0) {
        mk.runs[at].site = mk.sites
        mk.sites++
    }
    return mk.runs[at].site
}

// the whole expansion of run `at` on a node: `m` the record's macro until the unit's table numbers it
def private macro_use(var mk : CMacroMarks; pp : Preprocessor; at : int) : CirMacroUse {
    let call = mk.runs[at].call
    var use = CirMacroUse(m = pp.expansion.calls[call].macro, site = site_of(mk, at))
    use.args |> reserve(pp.expansion.calls[call].arg_count)
    for (k in range(pp.expansion.calls[call].arg_count)) {
        var inscope bytes : array<uint8>
        pp_call_arg_text(pp, call, k, bytes)
        use.args |> push(string(bytes))
    }
    return <- use
}

//! The function-like expansions node `n` (a statement, or an expression whose own marks go before
//! its inner node's) is whole, outermost first, into `uses`.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-nodes")]
def private whole_of(var r : CTypes; var p : CParser; n : int; var uses : array<CirMacroUse>) {
    var mk & = unsafe(r.macro_marks)
    let node = p.ast.nodes[n]
    return if (!mk.on || node.last < node.tok)
    var pp & = unsafe(p.unit.pp)
    get(mk.by_span, span_key(node.tok, node.last)) $(list) {
        for (at in list) {
            if (mk.kinds[mk.runs[at].call] == C_MARK_FN) {
                uses |> emplace(macro_use(mk, pp, at))
            }
        }
    }
}

// whether every token `lo` to `hi` is a copy of argument `k` of call `call`
def private all_copies(p : CParser; lo, hi, call, k : int) : bool {
    for (t in range(lo, hi + 1)) {
        return false if (!pp_is_copy_of(p.unit.pp, p.unit.toks[t].copy, call, k))
    }
    return true
}

// the run of call `call` that holds tokens `lo` to `hi`, -1 for none
def private run_holding(mk : CMacroMarks; call, lo, hi : int) : int {
    var found = -1
    get(mk.of_call, call) $(runs) {
        for (at in runs) {
            if (mk.runs[at].lo <= lo && hi <= mk.runs[at].hi) {
                found = at
                break
            }
        }
    }
    return found
}

// the arguments expression node `n` is a topmost copy of - each a copy of every token, its
// enclosing expression not one - as `int3(call, k, run)`, the calls around first
def private copies_of(var r : CTypes; var p : CParser; n : int) : array<int3> {
    var found : array<int3>
    let node = p.ast.nodes[n]
    let first = p.unit.toks[node.tok].copy
    return <- found if (first == 0 || node.last < node.tok)
    let mk & = unsafe(r.macro_marks)
    let parent = empty(mk.spans) ? int2(-1, -1) : mk.spans[length(mk.spans) - 1]
    pp_each_copy(p.unit.pp, first) $(call, k) {
        let not_topmost = parent.x >= 0 && all_copies(p, parent.x, parent.y, call, k)
        return if (call < 0 || kind_of(r, p.unit, call) != C_MARK_FN || !all_copies(p, node.tok, node.last, call, k) || not_topmost)
        let at = run_holding(mk, call, node.tok, node.last)
        return if (at < 0)
        // the copies of the calls around first, as a node's expansions are listed
        var slot = length(found)
        found |> push(int3(call, k, at))
        while (slot > 0 && outer_first(p.unit.pp, call, found[slot - 1].x)) {
            found[slot] = found[slot - 1]
            found[slot - 1] = int3(call, k, at)
            slot--
        }
    }
    return <- found
}

//! The marks expression node `n`, built as `x`, takes: the expansions it is whole before those its
//! inner node took through parentheses, and the arguments it is a topmost copy of - each a copy of
//! every token, its enclosing expression not one - after the inner node's. A use's `m` is the
//! record's macro until `c_macros_close`.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-nodes")]
def c_macros_expr(var r : CTypes; var p : CParser; n : int; var x : CirExpr?) {
    return if (!r.macro_marks.on || x == null)
    var own : array<CirMacroUse>
    whole_of(r, p, n, own)
    if (!empty(own)) {
        own |> push_clone_from(x.fn_macro)
        delete x.fn_macro
        x.fn_macro <- own
    }
    let found <- copies_of(r, p, n)
    for (f in found) {
        let site = site_of(r.macro_marks, f.z)
        if (!has_value([for (a in x.macro_args); a.site == site && a.k == f.y], true)) {
            x.macro_args |> push(CirMacroArg(site = site, k = f.y))
        }
    }
}

//! The function-like expansions statement node `s`, built as `st`, is whole: an expression
//! statement's are its expression's.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-nodes")]
def c_macros_stmt(var r : CTypes; var p : CParser; s : int; var st : CirStmt?) {
    return if (!r.macro_marks.on || st == null || st.s == "expr")
    whole_of(r, p, s, st.fn_macro)
}

// each expression and statement of the unit in the order of its text: a declaration's initializer,
// then its body, each statement before its expressions and the statements under it
def private each_node_of(var tu : CirTu; on_expr : block<(var x : CirExpr?) : void>; on_stmt : block<(var st : CirStmt?) : void>) {
    for (d in tu.decls) {
        continue if (d == null)
        var init = d.init
        walk_subexprs(init) $(x) {
            invoke(on_expr, x)
        }
        var body = d.body
        walk_stmts(body) $(st) {
            invoke(on_stmt, st)
            for (e in fixed_array<CirExpr?>(st.init, st.e, st.cond, st.inc)) {
                var root = e
                walk_subexprs(root) $(x) {
                    invoke(on_expr, x)
                }
            }
        }
    }
}

// the `macros` entry of the record's macro `m`
def private table_entry(unit : CUnit; var pp : Preprocessor; m : int) : CirMacro {
    var inscope text : array<uint8>
    pp_macro_text(pp, m, text)
    var entry = CirMacro(name = pp_name(pp, pp.macros[m].name), file = c_file_name(unit, pp.files[pp.macros[m].file].name), line = pp.macros[m].line,
                         text = string(text))
    let params := pp.macros[m].params
    for (k, sym in count(), params) {
        entry.params |> push(pp_name(pp, sym))
        entry.uses |> push(pp_macro_uses(pp, m, k))
    }
    return <- entry
}

// how `c_macros_close` numbers the unit's macros and sites
struct private Numbering {
    macro_of : table<int; int>  //!< the record's macro to its index in the table
    site_of : table<int; int>   //!< a site id handed out to its number in the unit
}

// use `u`'s `m`, the record's macro, as its index in the unit's table, the entry added at its
// first use, and its site as the next number at its first use
def private number_use(var tu : CirTu; var pp : Preprocessor; unit : CUnit; var nb : Numbering; var u : CirMacroUse) {
    if (!key_exists(nb.macro_of, u.m)) {
        nb.macro_of[u.m] = length(tu.macros)
        tu.macros |> emplace(table_entry(unit, pp, u.m))
    }
    u.m = nb.macro_of?[u.m] ?? -1
    if (!key_exists(nb.site_of, u.site)) {
        nb.site_of[u.site] = length(nb.site_of)
    }
    u.site = nb.site_of?[u.site] ?? -1
}

//! The unit's `macros` table, from the expansions its nodes kept (a node the builder dropped, a
//! constant folded or a `sizeof` operand, keeps none): one entry per macro, in the order of the
//! unit's text, each use's `m` its index and its site numbered in that order; a copy whose
//! expansion no node kept is dropped.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-table")]
def c_macros_close(var r : CTypes; var p : CParser) {
    return if (!r.macro_marks.on)
    var nb : Numbering
    r.tu.macros |> clear()
    // a copy lies inside its expansion's node, which the walk numbers first
    each_node_of(r.tu, $(var x : CirExpr?) {
        for (u in x.fn_macro) {
            number_use(r.tu, p.unit.pp, p.unit, nb, u)
        }
        if (!empty(x.macro_args)) {
            var kept <- [for (a in x.macro_args); CirMacroArg(site = nb.site_of?[a.site] ?? -1, k = a.k); where key_exists(nb.site_of, a.site)]
            delete x.macro_args
            x.macro_args <- kept
        }
    }, $(var st : CirStmt?) {
        for (u in st.fn_macro) {
            number_use(r.tu, p.unit.pp, p.unit, nb, u)
        }
    })
}
