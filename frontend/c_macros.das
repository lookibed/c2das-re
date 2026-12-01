options gen2
options indenting = 4

module c_macros public

require strings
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

// the call that reads tokens of the source after the name of object-like call `call`: its body
// ends in a function-like macro's name, whose arguments follow (`#define ZERO CLR` in `ZERO(c)`),
// and the first call its expansion holds that ends past its name is that one; -1 for none
def private reader_past_name(pp : Preprocessor; call : int) : int {
    let calls & = unsafe(pp.expansion.calls)
    for (j in range(call + 1, length(calls))) {
        return -1 if (calls[j].outer != call)
        return j if (calls[j].end_line != calls[call].end_line || calls[j].end_col != calls[call].end_col)
    }
    return -1
}

// the body index of the first token of call `reader`'s first argument when the body of object-like
// call `call` writes `reader`'s name and `(` and ends inside that argument (`#define FN2 SQ(1`), so
// the source after `call`'s name goes on with it; -1 for any other reader. Of such places the
// first is `reader`'s: a call the body leaves open is recorded before the calls inside it
def private body_opens_reader(pp : Preprocessor; call, reader : int) : int {
    let mac & = unsafe(pp.macros[pp.expansion.calls[call].macro])
    let name = pp.macros[pp.expansion.calls[reader].macro].name
    let hi = mac.first + mac.count
    for (j in range(mac.first, hi - 1)) {
        let h & = unsafe(pp.macro_body[j])
        continue if (h.kind != int(PpTok.IDENTIFIER) || h.sym != name || pp.macro_body[j + 1].kind != int(PpTok.LPAREN))
        var nest = 0
        var open = true
        for (k in range(j + 2, hi)) {
            let kind = pp.macro_body[k].kind
            if (kind == int(PpTok.LPAREN)) {
                nest++
            } elif (kind == int(PpTok.RPAREN)) {
                nest--
                open = open && nest >= 0
            }
        }
        return j + 2 if (open)
    }
    return -1
}

// what the pooled first argument of call `reader`, opened by the body of object-like call `call`
// from body index `from`, shows of the source after `call`'s name: the argument's text past the
// body's tokens is the source's tokens, a blank before one with space; whether a `(` follows the
// name right after it (`yes`), and whether the text decides it (`known`): a `(` past a blank may
// lie past a newline or a comment
def private paren_in_pooled(pp : Preprocessor; call, reader, from : int) : tuple<known : bool; yes : bool> {
    let arg & = unsafe(pp.expansion.call_args[pp.expansion.calls[reader].first_arg])
    let mac & = unsafe(pp.macros[pp.expansion.calls[call].macro])
    var at = arg.at
    let stop = arg.at + arg.len
    for (j in range(from, mac.first + mac.count)) {
        let h & = unsafe(pp.macro_body[j])
        if (j > from && h.has_space) {
            return (known = false, yes = false) if (at >= stop || pp.expansion.arg_text[at] != ' 'u8)
            at++
        }
        for (b in range(h.at, h.at + h.len)) {
            return (known = false, yes = false) if (at >= stop || pp.expansion.arg_text[at] != pp.macro_text[b])
            at++
        }
    }
    return (known = true, yes = false) if (at >= stop)
    let spaced = pp.expansion.arg_text[at] == ' 'u8
    let next = spaced ? at + 1 : at
    return (known = true, yes = false) if (next >= stop || pp.expansion.arg_text[next] != '('u8)
    return (known = !spaced, yes = true)
}

// whether the source after the name of object-like call `call` is, as Dumper A reads it,
// blanks of its line and the `(` of call `reader`: the bytes before `reader`'s first argument as
// the source writes it, past white space and block comments, are that `(`, and past blanks the
// name's last byte; when `call`'s body opens `reader`, its first argument's text past the body;
// with no such argument, whether `reader` ends on the name's line
def private paren_after_name(pp : Preprocessor; call, reader : int) : bool {
    let c & = unsafe(pp.expansion.calls[reader])
    let ends_on_line = c.end_line == pp.expansion.calls[call].name.line
    if (c.arg_count > 0 && pp.expansion.call_args[c.first_arg].text == PpArgText.pooled) {
        let from = body_opens_reader(pp, call, reader)
        if (from >= 0) {
            let seen = paren_in_pooled(pp, call, reader, from)
            return seen.yes if (seen.known)
        }
    }
    return ends_on_line if (c.arg_count == 0 || pp.expansion.call_args[c.first_arg].text != PpArgText.source)
    let arg & = unsafe(pp.expansion.call_args[c.first_arg])
    let data = pp_buffer_data(pp, arg.buffer)
    var i = arg.at - 1
    while (i > 0 && int(unsafe(data[i])) != '(') {
        if (int(unsafe(data[i])) == '/' && int(unsafe(data[i - 1])) == '*') {
            i -= 2
            while (i > 0 && !(int(unsafe(data[i])) == '*' && int(unsafe(data[i - 1])) == '/')) {
                i--
            }
            i--
        }
        i--
    }
    i--
    while (i > 0 && (int(unsafe(data[i])) == ' ' || int(unsafe(data[i])) == '\t')) {
        i--
    }
    let last = int(unsafe(data[i]))
    return is_alnum(last) || last == '_'
}

// what the C-IR names of call `call`: a function-like macro it marks, an object-like macro, or
// nothing - a call of a directive's line, of a macro defined outside the program's files or
// written outside them, an object-like call whose name the `(` of a call reading past it follows on
// its line (a nested one, its name in a body, is named by its spelling, which such a call never
// spells); a function-like call inside an
// object-like macro's expansion, or whose expansion or a call's around it holds a builtin of the
// site, is not marked, unless that call is the outermost one and Dumper A reads its leaves as
// unknown: Dumper A finds the expansions of the function-like calls a function-like body or
// argument writes below an outermost function-like call whose node holds its expansion's leaves
[arch(at="ARCHITECTURE_MACROS.md#c-macros-runs")]
def private call_kind(var r : CTypes; unit : CUnit; call : int) : int {
    let pp & = unsafe(unit.pp)
    let c & = unsafe(pp.expansion.calls[call])
    return 0 if (c.in_line)
    let mac & = unsafe(pp.macros[c.macro])
    let top & = unsafe(pp.expansion.calls[c.outer].name)
    return 0 if (mac.file < 0 || top.file < 0 || !c_in_program(r, unit, pp.files[mac.file].name) || !c_in_program(r, unit, pp.files[top.file].name))
    if (!mac.function_like) {
        let reader = reader_past_name(pp, call)
        return reader >= 0 && paren_after_name(pp, call, reader) ? 0 : C_MARK_OBJECT
    }
    return 0 if (!pp_macro_markable(pp, c.macro))
    var at = call
    while (at >= 0) {
        let reads = r.macro_marks.per_site[at] && !r.macro_marks.leaves_unknown[at]
        return 0 if (!pp.macros[pp.expansion.calls[at].macro].function_like || reads)
        at = enclosing(pp, at)
    }
    return C_MARK_FN
}

// the builtins whose value is the site's place, a count or the clock (`__LINE__`)
let private SITE_BUILTINS <- ["__FILE__", "__LINE__", "__COUNTER__", "__DATE__", "__TIME__", "__TIMESTAMP__", "__INCLUDE_LEVEL__",
                              "__BASE_FILE__", "__FILE_NAME__"]

// whether bytes `lo` to `hi` of `text` spell a builtin of `SITE_BUILTINS`
def private names_site_builtin(text : array<uint8>; lo, hi : int) : bool {
    return false if (hi - lo < 8 || text[lo] != '_'u8)
    var name : array<uint8>
    name |> reserve(hi - lo)
    for (b in range(lo, hi)) {
        name |> push(text[b])
    }
    return has_value(SITE_BUILTINS, string(name))
}

// how many times C text `text` names a builtin of `SITE_BUILTINS` outside its comments and its
// string and character literals
def private site_builtins_in(text : array<uint8>) : int {
    var found = 0
    var i = 0
    let n = length(text)
    while (i < n) {
        let c = int(text[i])
        let next = i + 1 < n ? int(text[i + 1]) : 0
        if (c == '"' || c == '\'') {
            i++
            while (i < n && int(text[i]) != c) {
                i += int(text[i]) == '\\' ? 2 : 1
            }
            i++
        } elif (c == '/' && next == '*') {
            i += 2
            while (i + 1 < n && !(int(text[i]) == '*' && int(text[i + 1]) == '/')) {
                i++
            }
            i += 2
        } elif (c == '/' && next == '/') {
            while (i < n && int(text[i]) != '\n') {
                i++
            }
        } elif (is_alpha(c) || c == '_') {
            let lo = i
            while (i < n && (is_alnum(int(text[i])) || int(text[i]) == '_')) {
                i++
            }
            found += names_site_builtin(text, lo, i) ? 1 : 0
        } else {
            i++
        }
    }
    return found
}

// per call of the record, whether its expansion holds the value of a builtin of `SITE_BUILTINS`,
// which no file spells, as Dumper A finds an expansion's leaves: named in its body, in a call its
// body writes, or in an argument its expansion uses (`pp_macro_uses`), as written outside the
// calls the argument writes or through one of them that holds it (`FIRST(v, __LINE__)` holds
// none, `G(SQ(__LINE__))` and `G(L)` with `#define L __LINE__` do)
def private site_reads(var mk : CMacroMarks; var pp : Preprocessor) {
    let ncalls = length(pp.expansion.calls)
    var written : array<int>
    var outside : array<array<int>>
    written |> resize(ncalls)
    outside |> resize(ncalls)
    for (i in range(ncalls)) {
        outside[i] |> resize(pp.expansion.calls[i].arg_count)
        for (k in range(pp.expansion.calls[i].arg_count)) {
            var inscope bytes : array<uint8>
            pp_call_arg_text(pp, i, k, bytes)
            outside[i][k] = site_builtins_in(bytes)
            written[i] += outside[i][k]
        }
    }
    mk.per_site |> resize(ncalls)
    for (i in range(ncalls)) {
        mk.per_site[i] = false
    }
    // a call nested in another is recorded after it
    for (back in range(ncalls)) {
        let i = ncalls - 1 - back
        let c = pp.expansion.calls[i]
        let first = pp.macros[c.macro].first
        for (k in range(c.arg_count)) {
            mk.per_site[i] ||= outside[i][k] > 0 && pp_macro_uses(pp, c.macro, k) != 0
        }
        for (j in range(first, first + pp.macros[c.macro].count)) {
            let h & = unsafe(pp.macro_body[j])
            mk.per_site[i] ||= h.kind == int(PpTok.IDENTIFIER) && names_site_builtin(pp.macro_text, h.at, h.at + h.len)
        }
        if (c.parent >= 0) {
            mk.per_site[c.parent] ||= mk.per_site[i]
        } elif (c.arg_of >= 0) {
            outside[c.arg_of][c.arg_k] -= written[i]
            mk.per_site[c.arg_of] ||= mk.per_site[i] && pp_macro_uses(pp, pp.expansion.calls[c.arg_of].macro, c.arg_k) != 0
        }
    }
}

// whether argument `k` of call `call` reaches its expansion, and so on through the calls whose
// arguments wrote `call`
def private arg_reaches(var pp : Preprocessor; call, k : int) : bool {
    var at = call
    var arg = k
    while (at >= 0) {
        return false if (pp_macro_uses(pp, pp.expansion.calls[at].macro, arg) == 0)
        arg = pp.expansion.calls[at].arg_k
        at = pp.expansion.calls[at].arg_of
    }
    return true
}

// per outermost call of the record, whether Dumper A finds its expansion's leaves unknown, so that
// a node spelled over its body holds them whatever it holds: an argument the expansion uses writes
// a call of a function-like macro (its name in the source) whose `#define` Dumper A has not read
// yet - no call of it before this outermost one nor in a body this one writes, and not its own
// macro (`CHECK(SQ(v) - 4)` with `SQ` called here first)
def private leaves_unknown(var mk : CMacroMarks; var pp : Preprocessor) {
    let ncalls = length(pp.expansion.calls)
    mk.leaves_unknown |> resize(ncalls)
    for (i in range(ncalls)) {
        mk.leaves_unknown[i] = false
    }
    var read, in_body : table<int>
    var top = 0
    while (top < ncalls) {
        var end = top + 1
        while (end < ncalls && pp.expansion.calls[end].outer == top) {
            end++
        }
        if (!pp.expansion.calls[top].in_line) {
            in_body |> clear()
            for (j in range(top + 1, end)) {
                if (pp.expansion.calls[j].parent >= 0) {
                    in_body |> insert(pp.expansion.calls[j].macro)
                }
            }
            for (j in range(top + 1, end)) {
                let c = pp.expansion.calls[j]
                let unread = !key_exists(read, c.macro) && !key_exists(in_body, c.macro) && c.macro != pp.expansion.calls[top].macro
                // a call a body writes is of a `#define` read: its macro is among `in_body`
                if (pp.macros[c.macro].function_like && unread) {
                    mk.leaves_unknown[top] ||= arg_reaches(pp, c.arg_of, c.arg_k)
                }
            }
            for (j in range(top, end)) {
                read |> insert(pp.expansion.calls[j].macro)
            }
        }
        top = end
    }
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

//! Read the unit's expansion record into `r.macro_marks`: each call the C-IR may name and the runs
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
    mk.per_site |> clear()
    mk.leaves_unknown |> clear()
    mk.spans |> clear()
    mk.named |> clear()
    mk.named_in |> clear()
    mk.sites = 0
    return if (p.unit.pp.expansion == null)
    var pp & = unsafe(p.unit.pp)
    let ncalls = length(pp.expansion.calls)
    mk.on = true
    site_reads(mk, pp)
    leaves_unknown(mk, pp)
    mk.kinds |> resize(ncalls)
    for (i in range(ncalls)) {
        mk.kinds[i] = -1
    }
    var open : array<int>
    open |> resize(ncalls)
    for (i in range(ncalls)) {
        open[i] = -1
    }
    var holders : array<int>
    holders |> reserve(16)
    for (t in range(length(p.unit.toks))) {
        let tok & = unsafe(p.unit.toks[t])
        continue if (tok.call < 0 && tok.copy == 0)
        holders |> clear()
        pp_each_holder(pp, tok.call, tok.copy) $(h) {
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
    let call = p.unit.toks[t].call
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
// argument nor made by `#` or `##` and spelled in a program file, no expression around it named by that call, and the
// enclosing expression starting and ending outside that expansion unless its body is one operand;
// -1 for none
[arch(at="ARCHITECTURE_MACROS.md#c-macros-names")]
def private outer_name(var r : CTypes; p : CParser; lo, hi, named_in : int) : int {
    let mk & = unsafe(r.macro_marks)
    // a token `#` or `##` made stands where clang reads an argument's expansion
    let head & = unsafe(p.unit.toks[lo])
    return -1 if (hi < lo || head.copy != 0 || (head.expanded && head.spelled == PpSpelled.scratch))
    let top = outermost(p, lo)
    return -1 if (top < 0 || outermost(p, hi) != top || top == named_in || kind_of(r, p.unit, top) != C_MARK_OBJECT)
    let pp & = unsafe(p.unit.pp)
    let spelled_in = pp.macros[pp.expansion.calls[p.unit.toks[lo].call].macro].file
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

//! The function-like expansions node `n` (a statement, or an expression whose own marks go before
//! its inner node's) is whole, outermost first, into `uses`; and the object-like macro an expression
//! is the whole expansion of, its ends spelled by the body's, the outermost such one, into `name`.
[arch(at="ARCHITECTURE_MACROS.md#c-macros-nodes")]
def private whole_of(var r : CTypes; var p : CParser; n : int; var uses : array<CirMacroUse>; var name : string&) {
    var mk & = unsafe(r.macro_marks)
    let node = p.ast.nodes[n]
    return if (!mk.on || node.last < node.tok)
    var pp & = unsafe(p.unit.pp)
    get(mk.by_span, span_key(node.tok, node.last)) $(list) {
        for (at in list) {
            let call = mk.runs[at].call
            if (mk.kinds[call] == C_MARK_FN) {
                uses |> emplace(macro_use(mk, pp, at))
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
    let node = p.ast.nodes[n]
    let first = p.unit.toks[node.tok].copy
    return if (first == 0 || node.last < node.tok)
    var mk & = unsafe(r.macro_marks)
    let parent = empty(mk.spans) ? int2(-1, -1) : mk.spans[length(mk.spans) - 1]
    var found : array<int3>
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
    for (f in found) {
        let site = site_of(mk, f.z)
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
