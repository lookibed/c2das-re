options gen2
options indenting = 4

module c_macros public

require strings
require math
require daslib/strings_boost
require c_types public
require pp_record public

//! The C-IR's macro fields from the expansion record (`ARCHITECTURE_MACROS.md`): `macro` on an
//! expression an object-like macro of the program expands to whole, `fn_macro` on an expression or
//! a statement a function-like one does, `macro_args` on each topmost copy of an argument of such
//! an expansion, and the unit's `macros` table (`docs/c-ir-spec.md` sections 6.2 and 6.3).

// a stretch of tokens `lo` to `hi` as one key
def private span_key(lo, hi : int) : int64 => (int64(lo) << 32l) | int64(uint(hi))

// the call an expansion of call `call` is nested in: the call whose body wrote it, else the call
// whose argument wrote it; -1 for an outermost call
def private enclosing(pp : Preprocessor; call : int) : int {
    let c & = unsafe(pp.expansion.calls[call])
    return c.parent >= 0 ? c.parent : c.arg_of
}

// what the C-IR names of call `call`: a function-like macro it marks, an object-like macro, or
// nothing - a call of a directive's line, of a macro defined outside the program's files or
// written outside them, a function-like call below an outermost object-like one, one of a name
// the unit's end leaves undefined or in an outermost call where such a call is written outside
// every body (Dumper A finds no definition of it)
[arch(at="ARCHITECTURE_MACROS.md#c-macros-runs")]
def private call_kind(var r : CTypes; unit : CUnit; call : int) : int {
    let pp & = unsafe(unit.pp)
    let c & = unsafe(pp.expansion.calls[call])
    return 0 if (c.in_line)
    let mac & = unsafe(pp.macros[c.macro])
    let top & = unsafe(pp.expansion.calls[c.outer].name)
    return 0 if (mac.file < 0 || top.file < 0 || !c_in_program(r, unit, pp.files[mac.file].name) || !c_in_program(r, unit, pp.files[top.file].name))
    return C_MARK_OBJECT if (!mac.function_like)
    return 0 if (!pp.macros[pp.expansion.calls[c.outer].macro].function_like || !pp_defined(pp, mac.name) || key_exists(r.macro_marks.undefined_outer, c.outer))
    return pp_macro_markable(pp, c.macro) ? C_MARK_FN : 0
}

// whether token `h` of a `#define`, followed by `next`, names a function-like macro defined outside
// the program's files called there
def private calls_system(var r : CTypes; unit : CUnit; h, next : PpHeld) : bool {
    let pp & = unsafe(unit.pp)
    let m = h.kind == int(PpTok.IDENTIFIER) && next.kind == int(PpTok.LPAREN) ? (pp.macro_of?[h.sym] ?? -1) : -1
    return m >= 0 && pp.macros[m].function_like && (pp.macros[m].file < 0 || !c_in_program(r, unit, pp.files[pp.macros[m].file].name))
}

// whether Dumper A cannot read the `#define` of macro `m`: a variadic one, or a body holding `#` or
// `##` (`parse_def`), whose name it reads as a plain word
def private define_unread(pp : Preprocessor; m : int) : bool {
    let mac & = unsafe(pp.macros[m])
    return true if (mac.variadic)
    for (j in range(mac.first, mac.first + mac.count)) {
        let kind = pp.macro_body[j].kind
        return true if (kind == int(PpTok.HASH) || kind == int(PpTok.HASHHASH))
    }
    return false
}

// whether token `h` of a `#define`, followed by `next`, names a macro expanded there whose `#define`
// Dumper A cannot read (`define_unread`): no node is spelled at that name
def private names_unread(unit : CUnit; h, next : PpHeld) : bool {
    let pp & = unsafe(unit.pp)
    let m = h.kind == int(PpTok.IDENTIFIER) ? (pp.macro_of?[h.sym] ?? -1) : -1
    return m >= 0 && (!pp.macros[m].function_like || next.kind == int(PpTok.LPAREN)) && define_unread(pp, m)
}

// whether the group the first `(` at or after byte `start` of `text` opens closes at the text's last
// byte other than a blank
def private closes_text(text : array<uint8>; start : int) : bool {
    var end = length(text) - 1
    while (end >= 0 && (text[end] == ' 'u8 || text[end] == '\t'u8 || text[end] == '\n'u8 || text[end] == '\r'u8)) {
        end--
    }
    var nest = 0
    var opened = false
    var at = max(start, 0)
    while (at <= end) {
        let c = int(text[at])
        if (c == '(') {
            nest++
            opened = true
        } elif (c == ')' && opened) {
            nest--
            if (nest == 0) {
                return at == end
            }
        }
        at++
    }
    return false
}

// whether the first (`last` false) or the last token of argument `k` of call `call` is spelled once
// every parameter in the way is followed, as Dumper A's `spelled_end` tells: not for an empty
// argument, one that starts with a parameter called or a call of a macro defined outside the
// program's files, or that ends with the `)` of such a call
[arch(at="ARCHITECTURE_MACROS.md#c-macros-called-parameter")]
def private arg_end_known(var r : CTypes; unit : CUnit; call, k : int; last : bool; depth : int) : bool {
    let pp & = unsafe(unit.pp)
    let c & = unsafe(pp.expansion.calls[call])
    let arg & = unsafe(pp.expansion.call_args[c.first_arg + k])
    return false if (arg.text == PpArgText.empty || arg.len == 0 || depth > 16)
    if (arg.text == PpArgText.source) {
        // a call of a macro defined outside the program's files at the argument's first token, or
        // whose `)` is its last
        var inscope text : array<uint8>
        if (last) {
            pp_call_arg_text(pp, call, k, text)
        }
        for (i in range(length(pp.expansion.calls))) {
            let c2 & = unsafe(pp.expansion.calls[i])
            let mac & = unsafe(pp.macros[c2.macro])
            continue if (c2.parent >= 0 || c2.arg_of != call || c2.arg_k != k || !mac.function_like || !(last ? closes_text(text, c2.name.offset - arg.from) : c2.name.offset == arg.from))
            return false if (mac.file >= 0 && !c_in_program(r, unit, pp.files[mac.file].name))
            // a call of a program's macro is followed into its body, as `spelled_end` follows it
            return mac.count > 0 && !define_unread(pp, c2.macro) && body_end_known(r, unit, i, mac.first, mac.first + mac.count - 1, last, depth + 1)
        }
        return true
    }
    return true if (arg.text != PpArgText.body || c.parent < 0)
    return body_end_known(r, unit, c.parent, arg.at, arg.at + arg.len - 1, last, depth)
}

// whether the first (`last` false) or the last of tokens `lo` to `hi` of the bodies, whose
// parameters are those of call `owner`'s macro, is spelled once every parameter in the way is
// followed: not when it is a parameter called or a call of a macro defined outside the program's
// files, or the `)` of a group such a name opens
[arch(at="ARCHITECTURE_MACROS.md#c-macros-called-parameter")]
def private body_end_known(var r : CTypes; unit : CUnit; owner, lo, hi : int; last : bool; depth : int) : bool {
    let pp & = unsafe(unit.pp)
    let params & = unsafe(pp.macros[pp.expansion.calls[owner].macro].params)
    var at = last ? hi : lo
    if (last && pp.macro_body[hi].kind == int(PpTok.RPAREN)) {
        // the token before the group the last `)` closes
        var nest = 0
        at = -1
        for (j in range(hi - lo + 1)) {
            let kind = pp.macro_body[hi - j].kind
            nest += kind == int(PpTok.RPAREN) ? 1 : kind == int(PpTok.LPAREN) ? -1 : 0
            if (nest == 0) {
                at = hi - j - 1
                break
            }
        }
        return true if (at < lo)
        let h & = unsafe(pp.macro_body[at])
        return !(h.kind == int(PpTok.IDENTIFIER) && (find_index(params, h.sym) >= 0 || calls_system(r, unit, h, pp.macro_body[at + 1]) || names_unread(unit, h, pp.macro_body[at + 1])))
    }
    let h & = unsafe(pp.macro_body[at])
    return true if (h.kind != int(PpTok.IDENTIFIER))
    let p = find_index(params, h.sym)
    let next & = unsafe(pp.macro_body[at < hi ? at + 1 : at])
    let called = at < hi && next.kind == int(PpTok.LPAREN)
    return false if (!last && called && (p >= 0 || calls_system(r, unit, h, next)))
    return p >= 0 ? arg_end_known(r, unit, owner, p, last, depth + 1) : !names_unread(unit, h, next)
}

// whether both ends of the body of call `call`'s macro are spelled (`body_end_known`), as Dumper A
// finds a call's node by them (`CALL(sq, 2)` of `#define CALL(f, x) f(x)` has none)
[arch(at="ARCHITECTURE_MACROS.md#c-macros-called-parameter")]
def private body_ends_known(var r : CTypes; unit : CUnit; call : int) : bool {
    let mac & = unsafe(unit.pp.macros[unit.pp.expansion.calls[call].macro])
    return false if (mac.count == 0)
    let hi = mac.first + mac.count - 1
    return body_end_known(r, unit, call, mac.first, hi, false, 0) && body_end_known(r, unit, call, mac.first, hi, true, 0)
}

// whether nested call `call` uses an argument and none it uses has both ends spelled, as Dumper A
// takes no site for such a call (`ADD1(f(x))` in `APPLY3(f, x)`'s body)
[arch(at="ARCHITECTURE_MACROS.md#c-macros-called-parameter")]
def private no_known_argument(var r : CTypes; var unit : CUnit; call : int) : bool {
    let c = unit.pp.expansion.calls[call]
    var held = 0
    for (k in range(c.arg_count)) {
        continue if (pp_macro_uses(unit.pp, c.macro, k) == 0)
        held++
        return false if (arg_end_known(r, unit, call, k, false, 0) && arg_end_known(r, unit, call, k, true, 0))
    }
    return held > 0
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
    mk.named |> clear()
    mk.named_in |> clear()
    mk.site_call |> clear()
    mk.unknown |> clear()
    mk.undefined_outer |> clear()
    mk.repeated |> clear()
    mk.sites = 0
    return if (p.unit.pp.expansion == null)
    var pp & = unsafe(p.unit.pp)
    mk.on = true
    for (c in pp.expansion.calls) {
        if (c.parent < 0 && pp.macros[c.macro].function_like && !pp_defined(pp, pp.macros[c.macro].name)) {
            mk.undefined_outer |> insert(c.outer)
        }
    }
    mk.kinds |> resize(length(pp.expansion.calls))
    for (i in range(length(mk.kinds))) {
        mk.kinds[i] = -1
    }
    // a nested call none of whose used arguments has known ends is marked by no node
    for (i in range(length(mk.kinds))) {
        let nested = pp.expansion.calls[i].parent >= 0 || pp.expansion.calls[i].arg_of >= 0
        if (nested && kind_of(r, p.unit, i) == C_MARK_FN && no_known_argument(r, p.unit, i)) {
            mk.kinds[i] = 0
        }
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

// the outermost call whose expansion token `t` stands in, -1 for a token of the source
def private outermost(p : CParser; t : int) : int {
    let call = p.unit.toks[t].made_by
    return call >= 0 ? p.unit.pp.expansion.calls[call].outer : -1
}

// whether the body of macro `m` is one operand as Dumper A reads its `#define` line: one token of
// name, number and character bytes, a parenthesized group, or such a name and a group after it
// with no blank between
def private atomic_body(pp : Preprocessor; m : int) : bool {
    let first = pp.macros[m].first
    let count = pp.macros[m].count
    return false if (count == 0)
    var plain = true
    let h & = unsafe(pp.macro_body[first])
    for (b in range(h.at, h.at + h.len)) {
        let c = int(pp.macro_text[b])
        plain &&= is_alnum(c) || c == '_' || c == '.' || c == '\''
    }
    return plain if (count == 1)
    var open = first
    if (plain && h.kind == int(PpTok.IDENTIFIER) && pp.macro_body[first + 1].kind == int(PpTok.LPAREN) && !pp.macro_body[first + 1].has_space) {
        open = first + 1
    }
    return false if (pp.macro_body[open].kind != int(PpTok.LPAREN))
    var nest = 0
    for (i in range(open, first + count)) {
        let kind = pp.macro_body[i].kind
        nest += kind == int(PpTok.LPAREN) ? 1 : kind == int(PpTok.RPAREN) ? -1 : 0
        return i == first + count - 1 if (nest == 0)
    }
    return false
}

// the object-like call node tokens `lo` to `hi` take the name of as Dumper A names a node by the
// expansion it stands in (`converter/ARCHITECTURE_DUMPER.md#macro-names`): both ends in the
// expansion of one outermost call of an object-like macro of the program, the first no copy of an
// argument nor made by `#` or `##` and spelled in a program file, no expression around it named by
// that call, and the enclosing expression starting and ending outside that expansion unless its
// body is one operand; -1 for none
[arch(at="ARCHITECTURE_MACROS.md#c-macros-names")]
def private outer_name(var r : CTypes; p : CParser; lo, hi, named_in : int) : int {
    let mk & = unsafe(r.macro_marks)
    // a token `#` or `##` made stands where clang reads an argument's expansion
    let head & = unsafe(p.unit.toks[lo])
    return -1 if (hi < lo || head.copy != 0 || (head.expanded && head.spelled == PpSpelled.scratch))
    let top = outermost(p, lo)
    return -1 if (top < 0 || outermost(p, hi) != top || top == named_in || kind_of(r, p.unit, top) != C_MARK_OBJECT)
    let pp & = unsafe(p.unit.pp)
    let spelled_in = pp.macros[pp.expansion.calls[head.made_by].macro].file
    return -1 if (spelled_in < 0 || !c_in_program(r, p.unit, pp.files[spelled_in].name))
    if (!empty(mk.spans)) {
        let parent = mk.spans[length(mk.spans) - 1]
        let shares = outermost(p, parent.x) == top || outermost(p, parent.y) == top
        return -1 if (shares && !atomic_body(pp, pp.expansion.calls[top].macro))
    }
    return top
}

//! Expression node `n` is being built: the name it takes by the expansion it stands in is decided
//! before the expressions under it, and its stretch is theirs to look at.
def c_macros_enter(var r : CTypes; p : CParser; n : int) {
    return if (!r.macro_marks.on)
    var mk & = unsafe(r.macro_marks)
    let inherited = empty(mk.named_in) ? -1 : mk.named_in[length(mk.named_in) - 1]
    let named = outer_name(r, p, p.ast.nodes[n].tok, p.ast.nodes[n].last, inherited)
    mk.spans |> push(int2(p.ast.nodes[n].tok, p.ast.nodes[n].last))
    mk.named |> push(named)
    mk.named_in |> push(named >= 0 ? named : inherited)
}

//! The expressions under the node being built are built.
def c_macros_leave(var r : CTypes) {
    if (r.macro_marks.on) {
        r.macro_marks.spans |> pop()
        r.macro_marks.named_in |> pop()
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
        mk.site_call |> push(mk.runs[at].call)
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

// whether tokens `lo` to `hi` are spelled by the first and the last token of macro `m`'s body, as
// Dumper A finds a nested macro's node by the `#define` its ends are spelled in
def private spells_body(p : CParser; lo, hi, m : int) : bool {
    let mac & = unsafe(p.unit.pp.macros[m])
    return false if (mac.count == 0)
    let first & = unsafe(p.unit.toks[lo])
    let last & = unsafe(p.unit.toks[hi])
    return (first.spelled == PpSpelled.body && first.at == p.unit.pp.macro_body[mac.first].at
        && last.spelled == PpSpelled.body && last.at == p.unit.pp.macro_body[mac.first + mac.count - 1].at)
}

// whether node `n` of the parse, or one under it, is a number written where clang's tree has no
// expression node: under a type name, a `typeof` or an array declarator's size
def private number_hidden(p : CParser; n : int; hidden : bool) : bool {
    return false if (n < 0)
    let node & = unsafe(p.ast.nodes[n])
    let kind = node.kind
    let in_type = hidden || kind == CNode.TYPE_NAME || kind == CNode.SPEC_TYPEOF_EXPR || kind == CNode.SPEC_TYPEOF_TYPE
    return true if (in_type && (kind == CNode.INT || kind == CNode.FLOAT))
    let roles = NODE_FORMS[int(kind)]._1
    for (f, child in range(1, 5), fixed_array(node.a, node.b, node.c, node.d)) {
        let role = character_at(roles, f)  // nolint:PERF002 - a five-character roles string
        continue if (role != 'n' && role != 'l')
        let below = in_type || (kind == CNode.D_ARRAY && f == 2)
        var at = child
        while (at >= 0) {
            return true if (number_hidden(p, at, below))
            at = role == 'l' ? p.ast.nodes[at].next : -1
        }
    }
    return false
}

// whether node `n` or one under it is a name or a literal `#` or `##` made: clang spells it in its
// scratch space, where Dumper A's leaves of an expansion hold none (`holds_leaves`)
[arch(at="ARCHITECTURE_MACROS.md#c-macros-numbers")]
def private made_leaf(p : CParser; n : int) : bool {
    return false if (n < 0)
    let node & = unsafe(p.ast.nodes[n])
    let kind = node.kind
    if (kind == CNode.IDENT || kind == CNode.INT || kind == CNode.FLOAT || kind == CNode.CHAR || kind == CNode.STRING) {
        let tok & = unsafe(p.unit.toks[node.tok])
        return tok.expanded && tok.spelled == PpSpelled.scratch
    }
    let roles = NODE_FORMS[int(kind)]._1
    for (f, child in range(1, 5), fixed_array(node.a, node.b, node.c, node.d)) {
        let role = character_at(roles, f)  // nolint:PERF002 - a five-character roles string
        continue if (role != 'n' && role != 'l')
        var at = child
        while (at >= 0) {
            return true if (made_leaf(p, at))
            at = role == 'l' ? p.ast.nodes[at].next : -1
        }
    }
    return false
}

// whether a call of a function-like macro whose `#define` Dumper A cannot read (`define_unread`), with
// arguments, is written in the source text inside call `call`: Dumper A reads no parameters of it, so
// the leaves of `call` are unknown
def private unread_written_in(unit : CUnit; call : int) : bool {
    let pp & = unsafe(unit.pp)
    for (i in range(length(pp.expansion.calls))) {
        let c & = unsafe(pp.expansion.calls[i])
        continue if (i == call || c.parent >= 0 || c.arg_count == 0 || !pp.macros[c.macro].function_like || !define_unread(pp, c.macro))
        var up = enclosing(pp, i)
        while (up >= 0 && up != call) {
            up = enclosing(pp, up)
        }
        return true if (up == call)
    }
    return false
}

// whether the body of function-like macro `m` calls a parameter (a parameter followed by `(`)
def private calls_parameter(pp : Preprocessor; m : int) : bool {
    let mac & = unsafe(pp.macros[m])
    for (i in range(mac.first, mac.first + mac.count - 1)) {
        let h & = unsafe(pp.macro_body[i])
        return true if (h.kind == int(PpTok.IDENTIFIER) && find_index(mac.params, h.sym) >= 0 && pp.macro_body[i + 1].kind == int(PpTok.LPAREN))
    }
    return false
}

// whether Dumper A knows no leaves of call `call`'s expansion, which passes every candidate: the
// call or one nested in it is of a body that calls a parameter or of a function-like macro defined
// outside the program's files
[arch(at="ARCHITECTURE_MACROS.md#c-macros-numbers")]
def private leaves_unknown(var r : CTypes; unit : CUnit; call : int) : bool {
    if (!key_exists(r.macro_marks.unknown, call)) {
        let pp & = unsafe(unit.pp)
        var found = false
        for (i in range(length(pp.expansion.calls))) {
            var up = i
            while (up >= 0 && up != call) {
                up = enclosing(pp, up)
            }
            let mac & = unsafe(pp.macros[pp.expansion.calls[i].macro])
            continue if (up != call || !mac.function_like)
            if (mac.file < 0 || !c_in_program(r, unit, pp.files[mac.file].name) || calls_parameter(pp, pp.expansion.calls[i].macro)) {
                found = true
                break
            }
        }
        r.macro_marks.unknown[call] = found
    }
    return r.macro_marks.unknown?[call] ?? false
}

// the first token of the first copy of argument `k` of call `call` among tokens `lo` to `hi`, and
// the last token of that copy; `int2(-1, -1)` for none
def private first_copy(p : CParser; call, k, lo, hi : int) : int2 {
    var found = int2(-1, -1)
    for (t in range(lo, hi + 1)) {
        if (pp_is_copy_of(p.unit.pp, p.unit.toks[t].copy, call, k)) {
            found = int2(found.x < 0 ? t : found.x, t)
        } elif (found.x >= 0) {
            break
        }
    }
    return found
}

// the call a token in copy `copy` of argument `k` of call `call` was handed out under before that
// substitution; -1 for one of the source
def private copied_from(pp : Preprocessor; copy, call, k : int) : int {
    var at = copy
    while (at > 0) {
        let c & = unsafe(pp.expansion.copies[at])
        return c.from_call if (c.call == call && c.k == k)
        at = c.outer
    }
    return -1
}

// whether an argument of call `call` is one object-like expansion whole whose macro the call's
// tokens `lo` to `hi` expand again outside every argument's copies, as Dumper A counts every node
// spelled as the argument one of its copies and finds more than the body uses (`ADDK(K)` of
// `#define ADDK(x) ((x) + K)`)
[arch(at="ARCHITECTURE_MACROS.md#c-macros-object-argument")]
def private argument_expanded_again(p : CParser; call, lo, hi : int) : bool {
    let pp & = unsafe(p.unit.pp)
    for (k in range(pp.expansion.calls[call].arg_count)) {
        let copy = first_copy(p, call, k, lo, hi)
        continue if (copy.x < 0)
        let head & = unsafe(p.unit.toks[copy.x])
        let by = copied_from(pp, head.copy, call, k)
        continue if (by < 0 || copied_from(pp, p.unit.toks[copy.y].copy, call, k) != by || head.spelled != PpSpelled.body || pp.macros[pp.expansion.calls[by].macro].function_like)
        for (t in range(lo, hi + 1)) {
            let tok & = unsafe(p.unit.toks[t])
            continue if (tok.spelled != PpSpelled.body || tok.at != head.at)
            // a copy of an argument is that argument's node, which Dumper A does not look into
            var copied = false
            for (j in range(pp.expansion.calls[call].arg_count)) {
                copied ||= pp_is_copy_of(pp, tok.copy, call, j)
            }
            return true if (!copied)
        }
    }
    return false
}

// whether tokens `a` and `b` are spelled at one place
def private spelled_alike(a, b : CToken) : bool => a.spelled == b.spelled && a.buffer == b.buffer && a.at == b.at

// whether two arguments of call `call` have first copies among tokens `lo` to `hi` spelled from one
// place to one place, as Dumper A takes no site for a call two of whose arguments are spelled alike
// (`ADD(ADD(i, 1), ADD(1, i))`: both are spelled by `ADD`'s body)
[arch(at="ARCHITECTURE_MACROS.md#c-macros-object-argument")]
def private arguments_spelled_alike(p : CParser; call, lo, hi : int) : bool {
    let n = p.unit.pp.expansion.calls[call].arg_count
    for (k in range(n)) {
        let a = first_copy(p, call, k, lo, hi)
        continue if (a.x < 0)
        for (j in range(k)) {
            let b = first_copy(p, call, j, lo, hi)
            return true if (b.x >= 0 && spelled_alike(p.unit.toks[a.x], p.unit.toks[b.x]) && spelled_alike(p.unit.toks[a.y], p.unit.toks[b.y]))
        }
    }
    return false
}

// whether a body in the expansion of call `call` names a macro the unit defines at more than one
// place, as Dumper A reads a name in a body only when the unit has one `#define` of it, a
// `#define` read twice at one place (a header included twice) one
[arch(at="ARCHITECTURE_MACROS.md#c-macros-object-argument")]
def private names_redefined(unit : CUnit; call : int) : bool {
    let pp & = unsafe(unit.pp)
    for (i in range(length(pp.expansion.calls))) {
        continue if (pp.expansion.calls[i].parent < 0)
        var up = i
        while (up >= 0 && up != call) {
            up = enclosing(pp, up)
        }
        continue if (up != call)
        let mac & = unsafe(pp.macros[pp.expansion.calls[i].macro])
        for (m in pp.macros) {
            return true if (m.name == mac.name && (m.file != mac.file || m.line != mac.line || m.col != mac.col))
        }
    }
    return false
}

//! The function-like expansions node `n` (a statement, or an expression whose own marks go before
//! its inner node's) is whole, outermost first, into `uses`; and the object-like macro an expression
//! is the whole expansion of, its ends spelled by the body's, the outermost such one, into `name`.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-nodes")]
def private whole_of(var r : CTypes; var p : CParser; n : int; var uses : array<CirMacroUse>; var name : string&) {
    var mk & = unsafe(r.macro_marks)
    let node = p.ast.nodes[n]
    return if (!mk.on || node.last < node.tok)
    var pp & = unsafe(p.unit.pp)
    // -1 not asked yet
    var hidden = -1
    get(mk.by_span, span_key(node.tok, node.last)) $(list) {
        for (at in list) {
            let call = mk.runs[at].call
            if (mk.kinds[call] == C_MARK_FN) {
                if (hidden < 0) {
                    hidden = number_hidden(p, n, false) || made_leaf(p, n) ? 1 : 0
                }
                let unknown = leaves_unknown(r, p.unit, call) || unread_written_in(p.unit, call)
                // a node takes one expansion of a macro, the outermost: Dumper A offers a node it took for
                // a macro to no other call of that macro (`ID(ID(v))`)
                let repeated = has_value([for (u in uses); u.m], pp.expansion.calls[call].macro)
                if (repeated) {
                    mk.repeated |> insert(call)
                } elif ((hidden == 0 || unknown) && (unknown || !names_redefined(p.unit, call)) && !argument_expanded_again(p, call, mk.runs[at].lo, mk.runs[at].hi) && !arguments_spelled_alike(p, call, mk.runs[at].lo, mk.runs[at].hi) && body_ends_known(r, p.unit, call)) {
                    uses |> emplace(macro_use(mk, pp, at))
                }
            } elif (empty(name) && spells_body(p, node.tok, node.last, pp.expansion.calls[call].macro)) {
                name = pp_name(pp, pp.macros[pp.expansion.calls[call].macro].name)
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
        // Dumper A marks a copy only of an argument whose ends are spelled
        let unspelled = call >= 0 && (!arg_end_known(r, p.unit, call, k, false, 0) || !arg_end_known(r, p.unit, call, k, true, 0))
        return if (call < 0 || kind_of(r, p.unit, call) != C_MARK_FN || !all_copies(p, node.tok, node.last, call, k) || not_topmost || unspelled || key_exists(mk.repeated, call))
        // the copy spans the whole argument, as Dumper A matches a copy from the argument's first token to its last
        let wider = (node.tok > 0 && all_copies(p, node.tok - 1, node.tok - 1, call, k)) || (node.last + 1 < length(p.unit.toks) && all_copies(p, node.last + 1, node.last + 1, call, k))
        return if (wider)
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
//! inner node took through parentheses, an object-like macro's name, and the arguments it is a
//! topmost copy of - each a copy of every token, its enclosing expression not one - after the inner
//! node's. A use's `m` is the record's macro until `c_macros_close`.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-nodes")]
def c_macros_expr(var r : CTypes; var p : CParser; n : int; var x : CirExpr?) {
    return if (!r.macro_marks.on)
    let named = r.macro_marks.named[length(r.macro_marks.named) - 1]
    r.macro_marks.named |> pop()
    return if (x == null)
    var own : array<CirMacroUse>
    var name = named >= 0 ? pp_name(p.unit.pp, p.unit.pp.macros[p.unit.pp.expansion.calls[named].macro].name) : ""
    whole_of(r, p, n, own, name)
    if (!empty(own)) {
        own |> push_clone_from(x.fn_macro)
        delete x.fn_macro
        x.fn_macro <- own
    }
    if (!empty(name)) {
        x.macro = name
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
    var name = ""
    whole_of(r, p, s, st.fn_macro, name)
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

// whether the count of parameter `k` of macro `m` meets a call of a function-like macro defined
// outside the program's files, as Dumper A's `occurrences` gives up there: one in the body outside
// a called parameter's group, or one met by an argument naming the parameter of a macro the body calls
[arch(at="ARCHITECTURE_MACROS.md#c-macros-table")]
def private meets_system_call(var r : CTypes; unit : CUnit; m, k, depth : int) : bool {
    let pp & = unsafe(unit.pp)
    let mac & = unsafe(pp.macros[m])
    return false if (depth > 16 || k >= length(mac.params))
    let hi = mac.first + mac.count
    var j = mac.first
    while (j < hi) {
        let h & = unsafe(pp.macro_body[j])
        let called = h.kind == int(PpTok.IDENTIFIER) && j + 1 < hi && pp.macro_body[j + 1].kind == int(PpTok.LPAREN)
        if (!called) {
            j++
            continue
        }
        return true if (calls_system(r, unit, h, pp.macro_body[j + 1]))
        let param = find_index(mac.params, h.sym) >= 0
        let callee = param ? -1 : (pp.macro_of?[h.sym] ?? -1)
        let follows = callee >= 0 && callee != m && pp.macros[callee].function_like
        if (!param && !follows) {
            j++
            continue
        }
        // the group the call opens: its `)` and, per argument, whether it names parameter `k`
        var close = j + 1
        var nest = 0
        var arg = 0
        var named = false
        while (close < hi) {
            let kind = pp.macro_body[close].kind
            nest += kind == int(PpTok.LPAREN) ? 1 : kind == int(PpTok.RPAREN) ? -1 : 0
            let ends = nest == 0 || (nest == 1 && kind == int(PpTok.COMMA))
            named ||= kind == int(PpTok.IDENTIFIER) && pp.macro_body[close].sym == mac.params[k]
            if (ends) {
                return true if (follows && named && meets_system_call(r, unit, callee, arg, depth + 1))
                arg++
                named = false
            }
            break if (nest == 0)
            close++
        }
        // a called parameter's group is not looked into; a called macro's arguments are
        j = param ? close + 1 : j + 1
    }
    return false
}

// the `macros` entry of the record's macro `m`
[arch(at="ARCHITECTURE_MACROS.md#c-macros-table")]
def private table_entry(var r : CTypes; unit : CUnit; var pp : Preprocessor; m : int) : CirMacro {
    var inscope text : array<uint8>
    pp_macro_text(pp, m, text)
    var entry = CirMacro(name = pp_name(pp, pp.macros[m].name), file = c_file_name(unit, pp.files[pp.macros[m].file].name), line = pp.macros[m].line,
                         text = string(text))
    let params := pp.macros[m].params
    for (k, sym in count(), params) {
        entry.params |> push(pp_name(pp, sym))
        entry.uses |> push(meets_system_call(r, unit, m, k, 0) ? -1 : pp_macro_uses(pp, m, k))
    }
    return <- entry
}

// how `c_macros_close` numbers the unit's macros and sites
struct private Numbering {
    macro_of : table<int; int>  //!< the record's macro to its index in the table
    site_of : table<int; int>   //!< a site id handed out to its number in the unit
    placed : table<int>         //!< the calls a node kept
}

// the call a node must have kept before call `call`'s use is kept, as Dumper A reaches a nested
// call only from the node of the call enclosing it: the call whose body wrote it, else for a call
// written in the arguments the outermost call; -1 for an outermost call
def private encloser(pp : Preprocessor; call : int) : int {
    let c & = unsafe(pp.expansion.calls[call])
    return c.parent >= 0 ? c.parent : c.arg_of >= 0 ? c.outer : -1
}

// the uses of `uses` whose encloser a node kept, an encloser on the same node listed first; each
// kept call noted
[arch(at="ARCHITECTURE_MACROS.md#c-macros-encloser")]
def private placed_uses(mk : CMacroMarks; pp : Preprocessor; var nb : Numbering; var uses : array<CirMacroUse>) {
    var kept : array<CirMacroUse>
    for (u in uses) {
        let call = mk.site_call[u.site]
        let up = encloser(pp, call)
        if (up < 0 || key_exists(nb.placed, up)) {
            nb.placed |> insert(call)
            kept |> emplace(u)
        }
    }
    delete uses
    uses <- kept
}

// use `u`'s `m`, the record's macro, as its index in the unit's table, the entry added at its
// first use, and its site as the next number at its first use
def private number_use(var r : CTypes; var pp : Preprocessor; unit : CUnit; var nb : Numbering; var u : CirMacroUse) {
    if (!key_exists(nb.macro_of, u.m)) {
        nb.macro_of[u.m] = length(r.tu.macros)
        r.tu.macros |> emplace(table_entry(r, unit, pp, u.m))
    }
    u.m = nb.macro_of?[u.m] ?? -1
    if (!key_exists(nb.site_of, u.site)) {
        nb.site_of[u.site] = length(nb.site_of)
    }
    u.site = nb.site_of?[u.site] ?? -1
}

//! The unit's `macros` table, from the expansions its nodes kept (a node the builder dropped, a
//! constant folded or a `sizeof` operand, keeps none): one entry per macro, in the order of the
//! unit's text, each use's `m` its index and its site numbered in that order; a use whose encloser
//! no node kept is dropped, and a copy whose expansion no node kept.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-table")]
def c_macros_close(var r : CTypes; var p : CParser) {
    return if (!r.macro_marks.on)
    var nb : Numbering
    r.tu.macros |> clear()
    // a copy lies inside its expansion's node, and a nested call's node inside its encloser's: the
    // walk reaches the outer node first
    each_node_of(r.tu, $(var x : CirExpr?) {
        placed_uses(r.macro_marks, p.unit.pp, nb, x.fn_macro)
        for (u in x.fn_macro) {
            number_use(r, p.unit.pp, p.unit, nb, u)
        }
        if (!empty(x.macro_args)) {
            var kept <- [for (a in x.macro_args); CirMacroArg(site = nb.site_of?[a.site] ?? -1, k = a.k); where key_exists(nb.site_of, a.site)]
            delete x.macro_args
            x.macro_args <- kept
        }
    }, $(var st : CirStmt?) {
        placed_uses(r.macro_marks, p.unit.pp, nb, st.fn_macro)
        for (u in st.fn_macro) {
            number_use(r, p.unit.pp, p.unit, nb, u)
        }
        if (st.s == "case" || st.s == "default" || st.s == "label") {
            delete st.fn_macro
        }
    })
}
